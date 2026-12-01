import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/waddles_error_text.dart';
import '../models/streaming_destination.dart';
import '../providers/waddles_provider.dart';
import '../services/waddles_client.dart';

/// Opens [WaddlesCreateBridgeDialog] and returns the newly created
/// [StreamingBridge], or `null` if the user cancelled.
Future<StreamingBridge?> showCreateBridgeDialog(
  BuildContext context, {
  required WaddlesSession session,
  required WaddlesDestination destination,
}) {
  return showDialog<StreamingBridge>(
    context: context,
    builder: (BuildContext dialogContext) =>
        WaddlesCreateBridgeDialog(session: session, destination: destination),
  );
}

/// Dialog for adding an outbound RTMP/RTMPS streaming bridge to a Waddles
/// community broadcast destination.
///
/// Destination stream keys are kept transient in memory only for the `POST`
/// submission, masked by default with a reveal toggle, and never logged or
/// persisted to disk.
class WaddlesCreateBridgeDialog extends ConsumerStatefulWidget {
  const WaddlesCreateBridgeDialog({
    super.key,
    required this.session,
    required this.destination,
  });

  /// Active Waddles session used to authenticate the bridge creation request.
  final WaddlesSession session;

  /// Target community broadcast destination receiving the new outbound bridge.
  final WaddlesDestination destination;

  @override
  ConsumerState<WaddlesCreateBridgeDialog> createState() =>
      _WaddlesCreateBridgeDialogState();
}

class _WaddlesCreateBridgeDialogState
    extends ConsumerState<WaddlesCreateBridgeDialog> {
  BridgePlatform _platform = BridgePlatform.twitch;
  BridgeResolution _maxResolution = BridgeResolution.p1080;
  late final TextEditingController _rtmpUrl;
  final TextEditingController _streamKey = TextEditingController();
  bool _streamKeyObscured = true;
  bool _forceCut = false;
  bool _submitting = false;
  String? _urlError;
  String? _keyError;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _rtmpUrl = TextEditingController(text: _platform.defaultRtmpUrl);
  }

  @override
  void dispose() {
    _rtmpUrl.dispose();
    _streamKey.dispose();
    super.dispose();
  }

  /// Updates [_platform] and populates its preset `defaultRtmpUrl` (or clears a
  /// previous preset URL when switching to [BridgePlatform.custom]).
  void _onPlatformChanged(BridgePlatform? next) {
    if (next == null) return;
    final String current = _rtmpUrl.text.trim();
    final bool wasPresetDefault = BridgePlatform.values.any(
      (BridgePlatform p) =>
          p.defaultRtmpUrl.isNotEmpty && p.defaultRtmpUrl == current,
    );
    final String? replacement = next.defaultRtmpUrl.isNotEmpty
        ? next.defaultRtmpUrl
        : (wasPresetDefault ? '' : null);
    if (replacement != null) {
      _rtmpUrl.value = TextEditingValue(
        text: replacement,
        selection: TextSelection.collapsed(offset: replacement.length),
      );
    }
    setState(() {
      _platform = next;
      _urlError = null;
      _errorMessage = null;
    });
  }

  /// Validates [rawUrl] against Waddles' RTMP/RTMPS URL constraints before
  /// issuing the network call.
  bool _isValidBridgeUrl(String rawUrl) {
    if (rawUrl.isEmpty ||
        rawUrl.length > 1024 ||
        RegExp(r'\s').hasMatch(rawUrl)) {
      return false;
    }
    final Uri? parsed = Uri.tryParse(rawUrl);
    if (parsed == null) return false;
    final String scheme = parsed.scheme.toLowerCase();
    return (scheme == 'rtmp' || scheme == 'rtmps') && parsed.host.isNotEmpty;
  }

  /// Validates inputs locally, calls [WaddlesClient.createStreamingBridge], and
  /// pops with the created [StreamingBridge] on success.
  Future<void> _submit() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String rawUrl = _rtmpUrl.text.trim();
    final String rawKey = _streamKey.text.trim();

    if (!_isValidBridgeUrl(rawUrl)) {
      setState(() {
        _urlError = l10n.waddlesBridgeInvalidUrlError;
        _keyError = null;
        _errorMessage = null;
      });
      return;
    }
    if (rawKey.isEmpty || rawKey.length > 500) {
      setState(() {
        _urlError = null;
        _keyError = l10n.waddlesBridgeMissingStreamKeyError;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _urlError = null;
      _keyError = null;
      _errorMessage = null;
    });

    try {
      final WaddlesClient client = ref.read(waddlesClientProvider);
      final StreamingBridge created = await client.createStreamingBridge(
        session: widget.session,
        communityId: widget.destination.communityId,
        platform: _platform,
        rtmpUrl: rawUrl,
        streamKey: rawKey,
        maxResolution: _maxResolution,
        forceCut: _forceCut,
      );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } on WaddlesAuthException catch (e) {
      if (!mounted) return;
      if (e.kind == WaddlesAuthErrorKind.sessionExpired) {
        await ref.read(waddlesAuthProvider.notifier).clearExpiredSession();
        if (!mounted) return;
      }
      setState(() {
        _submitting = false;
        _errorMessage = e.kind == WaddlesAuthErrorKind.sessionExpired
            ? l10n.waddlesDestinationsSessionExpiredLabel
            : l10n.waddlesBridgeCreateErrorMessage;
      });
    } on WaddlesApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = e.statusCode == 409
            ? l10n.waddlesBridgeConflictError
            : waddlesApiErrorText(
                l10n,
                e,
                fallback: l10n.waddlesBridgeCreateErrorMessage,
              );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = l10n.waddlesBridgeCreateErrorMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);

    return AlertDialog(
      title: Text(l10n.waddlesAddBridgeDialogTitle),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.waddlesAddBridgeDialogSubtitle,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<BridgePlatform>(
                key: const Key('waddlesBridgePlatformField'),
                initialValue: _platform,
                decoration: InputDecoration(
                  labelText: l10n.waddlesBridgePlatformLabel,
                ),
                items: <DropdownMenuItem<BridgePlatform>>[
                  for (final BridgePlatform p in BridgePlatform.values)
                    DropdownMenuItem<BridgePlatform>(
                      value: p,
                      child: Text(p.displayLabel),
                    ),
                ],
                onChanged: _submitting ? null : _onPlatformChanged,
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('waddlesBridgeUrlField'),
                controller: _rtmpUrl,
                enabled: !_submitting,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: l10n.waddlesBridgeUrlLabel,
                  hintText: l10n.waddlesBridgeUrlHint,
                  errorText: _urlError,
                ),
                onChanged: (_) => setState(() {
                  _urlError = null;
                  _errorMessage = null;
                }),
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('waddlesBridgeStreamKeyField'),
                controller: _streamKey,
                enabled: !_submitting,
                obscureText: _streamKeyObscured,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: l10n.waddlesBridgeStreamKeyLabel,
                  hintText: l10n.waddlesBridgeStreamKeyHint,
                  errorText: _keyError,
                  suffixIcon: Semantics(
                    label: l10n.revealStreamKeyLabel,
                    button: true,
                    excludeSemantics: true,
                    child: IconButton(
                      key: const Key('waddlesBridgeStreamKeyRevealButton'),
                      icon: Icon(
                        _streamKeyObscured
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                      onPressed: () => setState(
                        () => _streamKeyObscured = !_streamKeyObscured,
                      ),
                    ),
                  ),
                ),
                onChanged: (_) => setState(() {
                  _keyError = null;
                  _errorMessage = null;
                }),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<BridgeResolution>(
                key: const Key('waddlesBridgeResolutionField'),
                initialValue: _maxResolution,
                decoration: InputDecoration(
                  labelText: l10n.waddlesBridgeMaxResolutionLabel,
                ),
                items: <DropdownMenuItem<BridgeResolution>>[
                  for (final BridgeResolution res in BridgeResolution.values)
                    DropdownMenuItem<BridgeResolution>(
                      value: res,
                      child: Text(res.displayLabel),
                    ),
                ],
                onChanged: _submitting
                    ? null
                    : (BridgeResolution? next) {
                        if (next != null) {
                          setState(() => _maxResolution = next);
                        }
                      },
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                key: const Key('waddlesBridgeForceCutSwitch'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.waddlesBridgeForceCutLabel),
                subtitle: Text(l10n.waddlesBridgeForceCutSubtitle),
                value: _forceCut,
                onChanged: _submitting
                    ? null
                    : (bool value) => setState(() => _forceCut = value),
              ),
              if (_errorMessage != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _errorMessage!,
                  key: const Key('waddlesBridgeErrorText'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('waddlesBridgeCancelButton'),
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.waddlesLoginCancelLabel),
        ),
        FilledButton(
          key: const Key('waddlesBridgeSubmitButton'),
          onPressed: _submitting ? null : _submit,
          child: Text(
            _submitting
                ? l10n.waddlesBridgeCreatingLabel
                : l10n.waddlesBridgeCreateSubmitLabel,
          ),
        ),
      ],
    );
  }
}
