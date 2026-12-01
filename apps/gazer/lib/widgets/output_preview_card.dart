import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../models/gazer_settings.dart';
import '../models/pipeline_state.dart';
import '../models/quality.dart';
import '../pigeon/pipeline.g.dart';
import '../providers/devices_provider.dart';
import '../providers/pipeline_provider.dart';
import '../providers/selected_device_provider.dart';
import '../providers/settings_provider.dart';
import '../services/pipeline_controller.dart';
import '../services/source_selector.dart';

/// Additive live output preview card ("Exact feed sent to destination") shown
/// on [HomeScreen] behind `FlagKeys.preview`.
///
/// Never opens a competing camera while idle and never uses `PlatformView`:
/// attaches a Flutter [Texture] surface directly onto the active encoder GL
/// output via [GazerHostApi.attachPreview] only while the pipeline has a live
/// native engine (`Ready`, `Connecting`, or `Streaming`), and detaches via
/// [GazerHostApi.detachPreview] whenever toggled off, unmounted, reconnecting,
/// or returned to idle/error/stopping. Every native preview call is guarded so
/// a preview error can never affect the live RTMP stream.
class OutputPreviewCard extends ConsumerStatefulWidget {
  const OutputPreviewCard({super.key});

  @override
  ConsumerState<OutputPreviewCard> createState() => _OutputPreviewCardState();
}

class _OutputPreviewCardState extends ConsumerState<OutputPreviewCard> {
  bool _previewVisible = true;
  int? _textureId;
  bool _attaching = false;
  bool _unavailable = false;
  int? _requestedWidth;
  int? _requestedHeight;
  int _requestGeneration = 0;
  bool _syncScheduled = false;
  GazerHostApi? _lastHost;
  bool _desiredShouldAttach = false;
  int _desiredWidth = 0;
  int _desiredHeight = 0;

  /// Returns whether [state] has a live native encoder engine capable of
  /// feeding the additive preview texture — matching native
  /// `GazerPipeline.isPreviewAttachableState` (`Ready | Connecting | Streaming`).
  ///
  /// Excludes [ReconnectingState] so a reconnect cycle cleanly detaches the
  /// destroyed engine's texture and re-attaches a fresh texture ID once the
  /// replacement engine reaches `Ready`/`Connecting`/`Streaming`.
  bool _isActiveState(PipelineState state) {
    return state is ReadyState ||
        state is ConnectingState ||
        state is StreamingState;
  }

  /// Resolves the preview aspect/surface dimensions from the active negotiated
  /// prepare result when available, falling back to the configured settings
  /// resolution (or 540p defaults).
  (int, int) _resolveDimensions(
    PrepareResult? negotiated,
    GazerSettings? settings,
  ) {
    final int? negW = negotiated?.negotiatedWidth;
    final int? negH = negotiated?.negotiatedHeight;
    if (negW != null && negW > 0 && negH != null && negH > 0) {
      return (negW, negH);
    }
    final Resolution res = settings?.quality.resolution ?? Resolution.p540;
    return (res.width, res.height);
  }

  /// Localized label for an active [PipelineState] shown in the overlay pill.
  String _activeStateLabel(AppLocalizations l10n, PipelineState state) {
    return switch (state) {
      ReadyState() => l10n.statusChipReadyLabel,
      ConnectingState() => l10n.statusChipConnectingLabel,
      StreamingState() => l10n.statusChipStreamingLabel,
      _ => l10n.statusChipIdleLabel,
    };
  }

  /// Human-readable source label for the selected video device and optional
  /// PiP camera overlay.
  String? _sourceLabel(
    AppLocalizations l10n,
    List<VideoDevice> devices,
    String? selectedId,
    String? pipCameraId,
  ) {
    if (selectedId == null) return null;
    for (final VideoDevice d in devices) {
      if (d.id == selectedId) {
        final String primary = switch (d.kind) {
          VideoDeviceKind.backCamera => l10n.sourceBackCameraLabel,
          VideoDeviceKind.frontCamera => l10n.sourceFrontCameraLabel,
          VideoDeviceKind.uvcCamera2 || VideoDeviceKind.uvcLibuvc => d.name,
        };
        if (!SourceSelector.isUvcKind(d.kind)) return primary;
        final String? pipLabel = switch (pipCameraId) {
          'camera:front' => l10n.sourceFrontCameraLabel,
          'camera:back' => l10n.sourceBackCameraLabel,
          _ => null,
        };
        return pipLabel == null ? primary : '$primary + $pipLabel';
      }
    }
    return null;
  }

  /// Schedules a post-frame preview attach/detach synchronization so `build`
  /// itself stays pure and never invokes platform channels synchronously.
  ///
  /// Latest desired target fields are stored on the state before checking
  /// [_syncScheduled] so multiple rebuilds within one frame reconcile against
  /// the newest state rather than a stale closure capture.
  void _scheduleSync({
    required GazerHostApi host,
    required bool shouldAttach,
    required int width,
    required int height,
  }) {
    _lastHost = host;
    _desiredShouldAttach = shouldAttach;
    _desiredWidth = width;
    _desiredHeight = height;
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted) return;
      final GazerHostApi? targetHost = _lastHost;
      if (targetHost == null) return;
      unawaited(
        _syncPreview(
          host: targetHost,
          shouldAttach: _desiredShouldAttach,
          width: _desiredWidth,
          height: _desiredHeight,
        ),
      );
    });
  }

  /// Reconciles native preview texture attachment with [shouldAttach] and the
  /// desired ([width], [height]).
  Future<void> _syncPreview({
    required GazerHostApi host,
    required bool shouldAttach,
    required int width,
    required int height,
  }) async {
    if (!shouldAttach) {
      final bool needsDetach = _textureId != null || _attaching;
      final bool hasStateToClear =
          needsDetach || _unavailable || _requestedWidth != null;
      _requestGeneration += 1;
      if (hasStateToClear) {
        setState(() {
          _textureId = null;
          _attaching = false;
          _unavailable = false;
          _requestedWidth = null;
          _requestedHeight = null;
        });
      }
      if (needsDetach) {
        await _safeDetach(host);
      }
      return;
    }

    final bool sameSize =
        _requestedWidth == width && _requestedHeight == height;
    if (sameSize && (_textureId != null || _attaching || _unavailable)) {
      return;
    }

    final int generation = ++_requestGeneration;
    setState(() {
      _attaching = true;
      _unavailable = false;
      _requestedWidth = width;
      _requestedHeight = height;
    });

    int? textureId;
    try {
      textureId = await host.attachPreview(width, height);
    } catch (_) {
      textureId = null;
    }

    if (!mounted || generation != _requestGeneration) {
      // Only tear down if preview is no longer wanted; if a newer attach for
      // updated dimensions superseded this one, detaching would clobber the
      // newer surface.
      if ((!mounted || !_desiredShouldAttach) && textureId != null) {
        unawaited(_safeDetach(host));
      }
      return;
    }

    setState(() {
      _attaching = false;
      if (textureId == null) {
        _textureId = null;
        _unavailable = true;
      } else {
        _textureId = textureId;
        _unavailable = false;
      }
    });
  }

  /// Defensive detach helper that swallows any bridge error so preview cleanup
  /// can never crash the UI or interrupt an active stream.
  Future<void> _safeDetach(GazerHostApi host) async {
    try {
      await host.detachPreview();
    } catch (_) {
      // Defensive: preview teardown must never fail the stream.
    }
  }

  /// Toggles preview visibility without touching the live stream pipeline.
  void _toggleVisibility() {
    setState(() {
      _previewVisible = !_previewVisible;
      _unavailable = false;
      if (_previewVisible) {
        _requestedWidth = null;
        _requestedHeight = null;
      }
    });
  }

  /// Builds the concise overlay pill string (state, negotiated resolution/fps,
  /// source label, and destination host — never credentials or stream keys).
  String _buildPillText({
    required AppLocalizations l10n,
    required PipelineState state,
    required PrepareResult? negotiated,
    required GazerSettings? settings,
    required List<VideoDevice> devices,
    required String? selectedDeviceId,
    required String? pipCameraId,
  }) {
    final List<String> pillParts = <String>[_activeStateLabel(l10n, state)];
    if (negotiated?.negotiatedWidth != null &&
        negotiated?.negotiatedHeight != null &&
        negotiated?.negotiatedFps != null) {
      pillParts.add(
        '${negotiated!.negotiatedWidth}x${negotiated.negotiatedHeight}@${negotiated.negotiatedFps}',
      );
    }
    final String? sourceName = _sourceLabel(
      l10n,
      devices,
      selectedDeviceId,
      pipCameraId,
    );
    if (sourceName != null && sourceName.isNotEmpty) {
      pillParts.add(sourceName);
    }
    final String? hostLabel = settings == null
        ? null
        : Uri.tryParse(settings.target.url)?.host;
    if (hostLabel != null && hostLabel.isNotEmpty) {
      pillParts.add(hostLabel);
    }
    return pillParts.join(' · ');
  }

  /// Opens a larger modal dialog rendering the same active [Texture] surface
  /// without re-attaching or interrupting the stream.
  Future<void> _openExpandedDialog({
    required int textureId,
    required double aspectRatio,
    required String pillText,
  }) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => Dialog(
        key: const Key('outputPreviewExpandedDialog'),
        insetPadding: const EdgeInsets.all(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      l10n.outputPreviewTitle,
                      style: Theme.of(dialogContext).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    key: const Key('outputPreviewExpandedCloseButton'),
                    tooltip: l10n.outputPreviewCloseTooltip,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(dialogContext).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: AspectRatio(
                      aspectRatio: aspectRatio,
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          Texture(textureId: textureId),
                          Positioned(
                            left: 8,
                            top: 8,
                            right: 8,
                            child: _PreviewOverlayPill(text: pillText),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    final bool shouldDetach = _textureId != null || _attaching;
    _requestGeneration += 1;
    final GazerHostApi? host = _lastHost;
    if (shouldDetach && host != null) {
      unawaited(_safeDetach(host));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final GazerHostApi host = ref.watch(gazerHostApiProvider);
    final PipelineController controller = ref.watch(pipelineControllerProvider);
    final PipelineState state =
        ref.watch(pipelineStateProvider).value ?? controller.current;
    final PrepareResult? negotiated = ref.watch(negotiatedFormatProvider).value;
    final GazerSettings? settings = ref.watch(settingsProvider).value;
    final List<VideoDevice> devices =
        ref.watch(visibleVideoDevicesProvider).value ?? const <VideoDevice>[];
    final String? selectedDeviceId = ref.watch(selectedDeviceProvider);
    final String? pipCameraId = ref.watch(selectedPipCameraProvider);

    final bool active = _isActiveState(state);
    final (int width, int height) = _resolveDimensions(negotiated, settings);
    final double aspectRatio = width / height;

    _scheduleSync(
      host: host,
      shouldAttach: active && _previewVisible,
      width: width,
      height: height,
    );

    final ThemeData theme = Theme.of(context);
    final int? activeTextureId = active && _previewVisible ? _textureId : null;
    final String? pillText = activeTextureId == null
        ? null
        : _buildPillText(
            l10n: l10n,
            state: state,
            negotiated: negotiated,
            settings: settings,
            devices: devices,
            selectedDeviceId: selectedDeviceId,
            pipCameraId: pipCameraId,
          );

    return Card(
      key: const Key('outputPreviewCard'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.outputPreviewTitle,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        l10n.outputPreviewSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (activeTextureId != null && pillText != null)
                  IconButton(
                    key: const Key('outputPreviewExpandButton'),
                    tooltip: l10n.outputPreviewExpandTooltip,
                    icon: const Icon(Icons.open_in_full),
                    onPressed: () => _openExpandedDialog(
                      textureId: activeTextureId,
                      aspectRatio: aspectRatio,
                      pillText: pillText,
                    ),
                  ),
                TextButton.icon(
                  key: const Key('outputPreviewToggleButton'),
                  icon: Icon(
                    _previewVisible
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  label: Text(
                    _previewVisible
                        ? l10n.outputPreviewHideLabel
                        : l10n.outputPreviewShowLabel,
                  ),
                  onPressed: _toggleVisibility,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!_previewVisible)
              _PlaceholderBox(
                key: const Key('outputPreviewHiddenPlaceholder'),
                icon: Icons.visibility_off_outlined,
                message: l10n.outputPreviewHiddenPlaceholder,
              )
            else if (!active)
              _PlaceholderBox(
                key: const Key('outputPreviewIdlePlaceholder'),
                icon: Icons.videocam_outlined,
                message: l10n.outputPreviewIdlePlaceholder,
              )
            else if (_unavailable)
              _PlaceholderBox(
                key: const Key('outputPreviewUnavailable'),
                icon: Icons.info_outline,
                message: l10n.outputPreviewUnavailableLabel,
              )
            else if (activeTextureId == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Text(l10n.outputPreviewAttachingLabel),
                  ],
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: AspectRatio(
                      aspectRatio: aspectRatio,
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          Texture(
                            key: const Key('outputPreviewTexture'),
                            textureId: activeTextureId,
                          ),
                          Positioned(
                            left: 8,
                            top: 8,
                            right: 8,
                            child: _PreviewOverlayPill(
                              key: const Key('outputPreviewOverlayPill'),
                              text: pillText!,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Calm status placeholder box rendered when preview is idle, hidden, or
/// unavailable.
class _PlaceholderBox extends StatelessWidget {
  const _PlaceholderBox({super.key, required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Translucent status pill rendered over the active live output texture.
class _PreviewOverlayPill extends StatelessWidget {
  const _PreviewOverlayPill({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: Colors.white),
        ),
      ),
    );
  }
}
