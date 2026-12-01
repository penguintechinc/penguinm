import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../config/flag_keys.dart';
import '../l10n/app_localizations.dart';
import '../l10n/error_text.dart';
import '../models/gazer_settings.dart';
import '../models/pipeline_state.dart';
import '../models/streaming_destination.dart';
import '../models/validation_issue.dart';
import '../pigeon/pipeline.g.dart';
import '../providers/devices_provider.dart';
import '../providers/license_provider.dart';
import '../providers/pipeline_provider.dart';
import '../providers/selected_device_provider.dart';
import '../providers/settings_provider.dart';
import '../services/feature_flags.dart';
import '../services/permission_gate.dart';
import '../services/pipeline_controller.dart';
import '../services/settings_validation.dart';
import '../services/source_selector.dart';
import '../widgets/output_preview_card.dart';
import '../widgets/source_picker.dart';
import '../widgets/status_chip.dart';
import '../widgets/waddles_destinations_section.dart';
import 'status_panel.dart';

/// Landing screen: source picker, Go Live / Stop controls, and the status
/// chip that opens [showStatusPanel].
///
/// Every value it renders — including the selected video device, which
/// lives in [selectedDeviceProvider] so [StatusPanel] can report the same
/// camera the user picked — is read from Riverpod, so the screen
/// re-renders on every pipeline/settings/selection change.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

/// Holds only the Go Live / permission flows; the camera selection itself
/// lives in [selectedDeviceProvider] (a build-phase `setState`-free home
/// that [StatusPanel] can also read).
class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Invokes [PipelineController.goLive] and surfaces the two exceptions
  /// it documents as possible ([StateError] on re-entrancy/wrong-state,
  /// [ArgumentError] on validation) as a [SnackBar] — both are races
  /// against this screen's own enablement check (e.g. the pipeline state
  /// or device list changed between build and tap), not expected in
  /// normal operation, so the controller's own message is not surfaced
  /// verbatim; a single localized fallback covers both.
  Future<void> _handleGoLive({
    required PipelineController controller,
    required GazerSettings settings,
    required List<VideoDevice> devices,
    required List<AudioDevice> audioDevices,
    required FeatureFlags flags,
    required OutputOrientation orientation,
    required String videoDeviceId,
    String? pipVideoDeviceId,
  }) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final AppLocalizations l10n = AppLocalizations.of(context);
    try {
      await controller.goLive(
        settings,
        devices: devices,
        videoDeviceId: videoDeviceId,
        pipVideoDeviceId: pipVideoDeviceId,
        flags: flags,
        orientation: orientation,
        audioDevices: audioDevices,
      );
    } on StateError catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(l10n.goLiveFailedMessage)));
    } on ArgumentError catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(l10n.goLiveFailedMessage)));
    }
  }

  /// Requests camera/microphone/notification permission via
  /// [permissionGateProvider] before ever calling [_handleGoLive].
  ///
  /// Denied shows a retryable [SnackBar]; permanently denied opens a
  /// dialog linking to the system app settings page; granted proceeds
  /// through [_requestUsbPermissionIfNeeded] to Go Live.
  Future<void> _requestGoLivePermissions({
    required PipelineController controller,
    required GazerSettings settings,
    required List<VideoDevice> devices,
    required List<AudioDevice> audioDevices,
    required FeatureFlags flags,
    required String videoDeviceId,
    String? pipVideoDeviceId,
  }) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final PermissionGate gate = ref.read(permissionGateProvider);
    final PermissionOutcome outcome = await gate.ensureLivePermissions();
    if (!mounted) return;

    switch (outcome) {
      case PermissionOutcome.granted:
        await _requestUsbPermissionIfNeeded(
          controller: controller,
          settings: settings,
          devices: devices,
          audioDevices: audioDevices,
          flags: flags,
          videoDeviceId: videoDeviceId,
          pipVideoDeviceId: pipVideoDeviceId,
        );
      case PermissionOutcome.denied:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.permissionDeniedMessage),
            action: SnackBarAction(
              label: l10n.permissionDeniedRetryLabel,
              onPressed: () => _requestGoLivePermissions(
                controller: controller,
                settings: settings,
                devices: devices,
                audioDevices: audioDevices,
                flags: flags,
                videoDeviceId: videoDeviceId,
                pipVideoDeviceId: pipVideoDeviceId,
              ),
            ),
          ),
        );
      case PermissionOutcome.permanentlyDenied:
        await showDialog<void>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            content: Text(l10n.permissionPermanentlyDeniedMessage),
            actions: <Widget>[
              // Explicit dismiss: the dialog previously relied on the
              // barrier/back gesture alone, which is not discoverable and
              // is unreachable for a user driving the app by switch access.
              TextButton(
                key: const Key('permissionDialogDismissButton'),
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.permissionDismissLabel),
              ),
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  openAppSettings();
                },
                child: Text(l10n.permissionOpenSettingsLabel),
              ),
            ],
          ),
        );
    }
  }

  /// Requests USB device permission via [GazerHostApi.requestUsbPermission]
  /// before Go Live when [videoDeviceId] resolves to a UVC device (spec: the
  /// USB permission flow gates Go Live for a capture-card source); a plain
  /// passthrough to [_handleGoLive] for every other device kind.
  ///
  /// UVC sources are always landscape (spec: "UVC always landscape 16:9")
  /// regardless of the phone/tablet's current physical orientation — computed
  /// here rather than left to Kotlin's own defensive rotation-forcing because
  /// Dart owns this decision per the boundary rule; the Kotlin-side force is
  /// a backstop, not the source of truth.
  ///
  /// Denial shows the same retryable [SnackBar] shape as
  /// [_requestGoLivePermissions]'s `denied` case, reusing its l10n strings —
  /// `UsbManager`'s permission dialog has no "don't ask again" / permanently
  /// denied state.
  Future<void> _requestUsbPermissionIfNeeded({
    required PipelineController controller,
    required GazerSettings settings,
    required List<VideoDevice> devices,
    required List<AudioDevice> audioDevices,
    required FeatureFlags flags,
    required String videoDeviceId,
    String? pipVideoDeviceId,
  }) async {
    final bool isUvc = devices
        .where((VideoDevice d) => d.id == videoDeviceId)
        .any((VideoDevice d) => SourceSelector.isUvcKind(d.kind));
    final OutputOrientation orientation = isUvc
        ? OutputOrientation.landscape
        : (MediaQuery.orientationOf(context) == Orientation.portrait
              ? OutputOrientation.portrait
              : OutputOrientation.landscape);

    if (!isUvc) {
      await _handleGoLive(
        controller: controller,
        settings: settings,
        devices: devices,
        audioDevices: audioDevices,
        flags: flags,
        videoDeviceId: videoDeviceId,
        pipVideoDeviceId: null,
        orientation: orientation,
      );
      return;
    }

    final GazerHostApi host = ref.read(gazerHostApiProvider);
    final bool granted = await host.requestUsbPermission(videoDeviceId);
    if (!mounted) return;
    if (!granted) {
      final AppLocalizations l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.errorUsbPermissionDeniedMessage),
          action: SnackBarAction(
            label: l10n.permissionDeniedRetryLabel,
            onPressed: () => _requestUsbPermissionIfNeeded(
              controller: controller,
              settings: settings,
              devices: devices,
              audioDevices: audioDevices,
              flags: flags,
              videoDeviceId: videoDeviceId,
              pipVideoDeviceId: pipVideoDeviceId,
            ),
          ),
        ),
      );
      return;
    }
    await _handleGoLive(
      controller: controller,
      settings: settings,
      devices: devices,
      audioDevices: audioDevices,
      flags: flags,
      videoDeviceId: videoDeviceId,
      pipVideoDeviceId: pipVideoDeviceId,
      orientation: orientation,
    );
  }

  /// Applies a chosen [WaddlesDestination] (plus optional [mintedStreamKey])
  /// to the persisted settings via [settingsProvider] and surfaces a localized
  /// confirmation or key reminder [SnackBar].
  Future<void> _applyWaddlesDestination(
    GazerSettings currentSettings,
    WaddlesDestination destination, {
    String? mintedStreamKey,
  }) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String? effectiveKey =
        mintedStreamKey ?? currentSettings.target.streamKey;
    final GazerSettings updated = currentSettings.copyWith(
      target: currentSettings.target.copyWith(
        url: destination.url,
        streamKey: effectiveKey,
      ),
    );
    try {
      await ref.read(settingsProvider.notifier).save(updated);
    } catch (_) {
      if (!mounted) return;
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text(l10n.waddlesDestinationSaveFailedMessage)),
        );
      return;
    }
    if (!mounted || mintedStreamKey != null) return;
    final bool hasKey = effectiveKey?.trim().isNotEmpty ?? false;
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            hasKey
                ? l10n.waddlesDestinationAppliedMessage(destination.label)
                : l10n.waddlesDestinationAppliedNeedsKeyMessage(
                    destination.label,
                  ),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final List<VideoDevice> devices =
        ref.watch(visibleVideoDevicesProvider).value ?? const <VideoDevice>[];
    final List<AudioDevice> audioDevices =
        ref.watch(audioDevicesProvider).value ?? const <AudioDevice>[];
    final GazerSettings? settings = ref.watch(settingsProvider).value;
    final FeatureFlags flags = ref.watch(featureFlagsProvider);
    final PipelineController controller = ref.watch(pipelineControllerProvider);
    final PipelineState state =
        ref.watch(pipelineStateProvider).value ?? controller.current;
    final String? selectedDeviceId = ref.watch(selectedDeviceProvider);
    final String? rawPipCameraId = ref.watch(selectedPipCameraProvider);
    final bool uvcSelected = devices
        .where((VideoDevice d) => d.id == selectedDeviceId)
        .any((VideoDevice d) => SourceSelector.isUvcKind(d.kind));
    final bool hasFrontCamera = devices.any(
      (VideoDevice d) => d.id == 'camera:front',
    );
    final bool hasBackCamera = devices.any(
      (VideoDevice d) => d.id == 'camera:back',
    );
    final String? effectivePipCameraId =
        (uvcSelected &&
            rawPipCameraId != null &&
            devices.any((VideoDevice d) => d.id == rawPipCameraId))
        ? rawPipCameraId
        : null;

    // `ref.listen`, not an assignment in `build()`: latching the default
    // selection is a state mutation, and doing it inline made `build()`
    // side-effecting. The device list always arrives asynchronously (a
    // Pigeon round trip), so the loading -> data transition this listener
    // fires on is the real first-enumeration event.
    ref.listen<AsyncValue<List<VideoDevice>>>(visibleVideoDevicesProvider, (
      AsyncValue<List<VideoDevice>>? previous,
      AsyncValue<List<VideoDevice>> next,
    ) {
      final List<VideoDevice> enumerated = next.value ?? const <VideoDevice>[];
      if (enumerated.isNotEmpty) {
        ref
            .read(selectedDeviceProvider.notifier)
            .selectDefaultIfUnset(enumerated.first.id);
      }
    });

    final List<ValidationIssue> issues = settings == null
        ? const <ValidationIssue>[]
        : validateGazerSettings(settings, flags);
    final bool canGoLive =
        settings != null &&
        issues.isEmpty &&
        flags.hasFetchedOnce &&
        flags.isEnabled(FlagKeys.cameraStream) &&
        selectedDeviceId != null &&
        (state is IdleState || state is ReadyState || state is ErrorState);
    final bool showStop =
        state is ConnectingState ||
        state is StreamingState ||
        state is ReconnectingState;

    // At the tablet breakpoint the panel is already a persistent pane, so
    // `showStatusPanel` is a no-op there -- passing null keeps the chip
    // from advertising a tap that does nothing.
    final bool chipOpensPanel =
        MediaQuery.of(context).size.width < kTabletBreakpointWidth;

    // On phones (<600dp), add +16dp extra bottom buffer inside SafeArea so
    // the Go Live/Stop CTA clears tall rounded display corners; on tablets
    // the centered CTA is far from display corners and SafeArea clears the
    // system bar while keeping the tablet golden layout unchanged.
    final Widget controls = SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, chipOpensPanel ? 32 : 16),
        child: Column(
          children: <Widget>[
            StatusChip(
              state: state,
              onTap: chipOpensPanel ? () => showStatusPanel(context) : null,
            ),
            const SizedBox(height: 16),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (flags.isEnabled(FlagKeys.preview))
                      const OutputPreviewCard(),
                    SourcePicker(
                      devices: devices,
                      selectedId: selectedDeviceId,
                      onSelected: (String id) =>
                          ref.read(selectedDeviceProvider.notifier).select(id),
                    ),
                    if (uvcSelected && (hasFrontCamera || hasBackCamera))
                      _PipCameraSelector(
                        selectedId: effectivePipCameraId,
                        hasFrontCamera: hasFrontCamera,
                        hasBackCamera: hasBackCamera,
                        onSelected: (String? id) => ref
                            .read(selectedPipCameraProvider.notifier)
                            .select(id),
                      ),
                    if (flags.isEnabled(FlagKeys.waddlesLogin)) ...<Widget>[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          key: const Key('waddlesDestinationsButton'),
                          icon: const Icon(Icons.cloud_outlined),
                          label: Text(l10n.waddlesHomeDestinationsButtonLabel),
                          onPressed: settings == null
                              ? null
                              : () => showWaddlesDestinationsSheet(
                                  context,
                                  currentTargetUrl: settings.target.url,
                                  onDestinationSelected:
                                      (
                                        WaddlesDestination destination, {
                                        String? mintedStreamKey,
                                      }) => _applyWaddlesDestination(
                                        settings,
                                        destination,
                                        mintedStreamKey: mintedStreamKey,
                                      ),
                                ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (state is ErrorState) _ErrorBanner(error: state.error),
            const SizedBox(height: 16),
            if (showStop)
              Semantics(
                label: l10n.stopButtonSemanticsLabel,
                button: true,
                child: FilledButton(
                  key: const Key('stopButton'),
                  onPressed: () => controller.stop(),
                  child: Text(l10n.stopButtonLabel),
                ),
              )
            else
              Semantics(
                label: l10n.goLiveButtonSemanticsLabel,
                button: true,
                child: FilledButton(
                  key: const Key('goLiveButton'),
                  onPressed: canGoLive
                      ? () => _requestGoLivePermissions(
                          controller: controller,
                          settings: settings,
                          devices: devices,
                          audioDevices: audioDevices,
                          flags: flags,
                          // Promoted non-null by `canGoLive`'s own
                          // `selectedDeviceId != null` conjunct.
                          videoDeviceId: selectedDeviceId,
                          pipVideoDeviceId: effectivePipCameraId,
                        )
                      : null,
                  child: Text(l10n.goLiveButtonLabel),
                ),
              ),
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.homeScreenTitle),
        actions: <Widget>[
          Semantics(
            label: l10n.settingsButtonLabel,
            button: true,
            // `tooltip` below already supplies the same accessible name;
            // merging both announces "Settings" twice.
            excludeSemantics: true,
            child: IconButton(
              key: const Key('settingsGearButton'),
              icon: const Icon(Icons.settings),
              tooltip: l10n.settingsButtonLabel,
              onPressed: () => context.push('/settings'),
            ),
          ),
        ],
      ),
      body: MediaQuery.of(context).size.width >= kTabletBreakpointWidth
          ? Row(
              children: <Widget>[
                Expanded(flex: 2, child: controls),
                const VerticalDivider(width: 1),
                const Expanded(flex: 1, child: StatusPanel()),
              ],
            )
          : controls,
    );
  }
}

/// Optional bottom-left device camera PiP overlay selector shown only when a
/// UVC capture card is selected.
///
/// Mutually exclusive (`Off`, `Front camera`, or `Back camera`) so front and
/// back device cameras can never both be active simultaneously.
class _PipCameraSelector extends StatelessWidget {
  const _PipCameraSelector({
    required this.selectedId,
    required this.hasFrontCamera,
    required this.hasBackCamera,
    required this.onSelected,
  });

  final String? selectedId;
  final bool hasFrontCamera;
  final bool hasBackCamera;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    return Card(
      key: const Key('pipCameraSelector'),
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(l10n.pipCameraTitle, style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(
              l10n.pipCameraSubtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                ChoiceChip(
                  key: const Key('pipCameraOff'),
                  label: Text(l10n.pipCameraOffLabel),
                  selected: selectedId == null,
                  onSelected: (_) => onSelected(null),
                ),
                if (hasFrontCamera)
                  ChoiceChip(
                    key: const Key('pipCameraFront'),
                    label: Text(l10n.sourceFrontCameraLabel),
                    selected: selectedId == 'camera:front',
                    onSelected: (_) => onSelected('camera:front'),
                  ),
                if (hasBackCamera)
                  ChoiceChip(
                    key: const Key('pipCameraBack'),
                    label: Text(l10n.sourceBackCameraLabel),
                    selected: selectedId == 'camera:back',
                    onSelected: (_) => onSelected('camera:back'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows the localized message + action text for the current [GazerError].
class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.error});

  final GazerError error;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final (String message, String action) = errorTextFor(l10n, error.code);
    return Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(message),
            const SizedBox(height: 4),
            Text(action, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
