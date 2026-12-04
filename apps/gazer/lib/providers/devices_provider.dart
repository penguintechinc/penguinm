import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/flag_keys.dart';
import '../models/gazer_settings.dart';
import '../pigeon/pipeline.g.dart';
import '../services/feature_flags.dart';
import '../services/native_event_bridge.dart';
import '../services/source_selector.dart';
import '../telemetry/gazer_telemetry.dart';
import 'license_provider.dart';
import 'settings_provider.dart';

/// The [GazerHostApi] the app talks to; overridden in tests with
/// `FakeGazerHostApi` so no real Pigeon channel is ever touched.
final gazerHostApiProvider = Provider<GazerHostApi>((ref) => GazerHostApi());

/// The single [NativeEventBridge] instance shared by
/// `pipelineControllerProvider` (`pipeline_provider.dart`, which registers it
/// against the real Pigeon `GazerFlutterApi` channel — unchanged from M1 other
/// than sourcing the bridge from here) and by [videoDevicesProvider]/
/// [audioDevicesProvider] below, so a hot-plug event pushed on the one real
/// bridge instance reaches every provider that needs it.
///
/// Deliberately does NOT call `GazerFlutterApi.setUp` itself: that
/// registration stays solely in `pipelineControllerProvider`, exactly where M1
/// already puts it — every other provider only ever reads events off the
/// bridge, never registers/unregisters the platform channel, so resolving
/// [videoDevicesProvider]/[audioDevicesProvider] alone (as
/// `devices_provider_test.dart`'s plain, non-widget `test()` blocks already
/// do) never touches the real channel.
final nativeEventBridgeProvider = Provider<NativeEventBridge>((ref) {
  final bridge = NativeEventBridge();
  ref.onDispose(bridge.dispose);
  return bridge;
});

/// Configurable grace window after a USB attach during which
/// [sourceSelectionProvider]/[visibleVideoDevicesProvider] waits for Camera2
/// external (`uvcCamera2`) before falling back to `uvcLibuvc` (defaults to
/// [SourceSelector.defaultCamera2WaitDuration], 3 seconds). Overridable in
/// tests.
final camera2WaitDurationProvider = Provider<Duration>(
  (ref) => SourceSelector.defaultCamera2WaitDuration,
);

/// Enumerable video sources: M1's back/front camera, M2's UVC-via-Camera2
/// (`camera:uvc:*`), and M3's UVC-via-libuvc (`usb:uvc:*`) devices. Re-fetches
/// on every `onUsbAttached`/`onUsbDetached` event.
final videoDevicesProvider = FutureProvider.autoDispose<List<VideoDevice>>((
  ref,
) async {
  final host = ref.watch(gazerHostApiProvider);
  final bridge = ref.watch(nativeEventBridgeProvider);
  final StreamSubscription<VideoDevice> attachSub = bridge.usbAttached.listen((
    VideoDevice device,
  ) {
    GazerTelemetry.counter('gazer.uvc.attach');
    ref.invalidateSelf();
  });
  final StreamSubscription<String> detachSub = bridge.usbDetached.listen(
    (_) => ref.invalidateSelf(),
  );
  ref.onDispose(() {
    attachSub.cancel();
    detachSub.cancel();
  });
  return host.listVideoDevices();
});

/// Enumerable audio sources: M1's mic + silence, plus M2/M3's USB audio (when
/// a capture card exposing USB Audio Class is attached). Re-fetches on the
/// same two hot-plug events as [videoDevicesProvider] — the Pigeon contract
/// has one hot-plug event pair (`onUsbAttached`/`onUsbDetached`), and UVC
/// capture cards exposing USB Audio Class attach/detach physically together.
final audioDevicesProvider = FutureProvider.autoDispose<List<AudioDevice>>((
  ref,
) async {
  final host = ref.watch(gazerHostApiProvider);
  final bridge = ref.watch(nativeEventBridgeProvider);
  final StreamSubscription<VideoDevice> attachSub = bridge.usbAttached.listen(
    (_) => ref.invalidateSelf(),
  );
  final StreamSubscription<String> detachSub = bridge.usbDetached.listen(
    (_) => ref.invalidateSelf(),
  );
  ref.onDispose(() {
    attachSub.cancel();
    detachSub.cancel();
  });
  return host.listAudioDevices();
});

/// Tracks the 3-second Camera2 external grace window after a `uvcLibuvc` USB
/// attach event.
///
/// Holds a non-null attach timestamp while the grace timer is active, or
/// `null` when idle/expired (cold start, `uvcCamera2` already reported,
/// `forceLibuvc` enabled, `FlagKeys.uvcCapture` off, or after detach). When
/// the timer expires, invalidates [videoDevicesProvider] and
/// [audioDevicesProvider] (so late-enumerating Camera2 HAL and USB Audio Class
/// endpoints are both re-polled) and resets state to `null` before
/// [SourceSelector] falls back to `uvcLibuvc`.
class _UsbCamera2WaitNotifier extends Notifier<DateTime?> {
  Timer? _timer;

  @override
  DateTime? build() {
    final NativeEventBridge bridge = ref.watch(nativeEventBridgeProvider);
    final Duration waitDuration = ref.watch(camera2WaitDurationProvider);

    final StreamSubscription<VideoDevice> attachSub = bridge.usbAttached.listen(
      (VideoDevice device) {
        if (device.kind == VideoDeviceKind.uvcCamera2) {
          _clearWait();
          return;
        }
        final bool forceLibuvc =
            ref.read(settingsProvider).value?.forceLibuvc ?? false;
        final bool uvcEnabled = ref
            .read(featureFlagsProvider)
            .isEnabled(FlagKeys.uvcCapture);
        if (forceLibuvc || !uvcEnabled) {
          _clearWait();
          return;
        }
        _timer?.cancel();
        state = DateTime.now();
        _timer = Timer(waitDuration, () {
          _timer = null;
          ref.invalidate(videoDevicesProvider);
          ref.invalidate(audioDevicesProvider);
          state = null;
        });
      },
    );

    final StreamSubscription<String> detachSub = bridge.usbDetached.listen(
      (_) => _clearWait(),
    );

    ref.listen<AsyncValue<GazerSettings>>(settingsProvider, (
      AsyncValue<GazerSettings>? previous,
      AsyncValue<GazerSettings> next,
    ) {
      if (next.value?.forceLibuvc ?? false) {
        _clearWait();
      }
    });

    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
      attachSub.cancel();
      detachSub.cancel();
    });

    return null;
  }

  void _clearWait() {
    _timer?.cancel();
    _timer = null;
    if (state != null) {
      state = null;
    }
  }
}

final _usbCamera2WaitProvider =
    NotifierProvider.autoDispose<_UsbCamera2WaitNotifier, DateTime?>(
      _UsbCamera2WaitNotifier.new,
    );

/// Full [SourceSelection] computed by [SourceSelector]: applies
/// [FlagKeys.uvcCapture] gating, the 3-second Camera2 wait/re-poll window,
/// `GazerSettings.forceLibuvc` override, and `(vendorId, productId)`
/// deduplication.
final sourceSelectionProvider = FutureProvider.autoDispose<SourceSelection>((
  ref,
) async {
  final FeatureFlags flags = ref.watch(featureFlagsProvider);
  final bool forceLibuvc =
      ref.watch(settingsProvider).value?.forceLibuvc ?? false;
  final DateTime? pendingAttachAt = ref.watch(_usbCamera2WaitProvider);
  final Duration waitDuration = ref.watch(camera2WaitDurationProvider);
  final List<VideoDevice> devices = await ref.watch(
    videoDevicesProvider.future,
  );
  return SourceSelector(camera2WaitDuration: waitDuration).select(
    devices: devices,
    flags: flags,
    forceLibuvc: forceLibuvc,
    lastUsbAttachAt: pendingAttachAt,
    now: pendingAttachAt,
  );
});

/// Visible video sources for `SourcePicker` and `HomeScreen`: delegates to
/// [sourceSelectionProvider] so UVC flag gating, the 3-second Camera2 wait
/// with `libuvc` fallback, `forceLibuvc` override, and `(vendorId, productId)`
/// deduplication all stay in one pure Dart policy ([SourceSelector]).
final visibleVideoDevicesProvider =
    FutureProvider.autoDispose<List<VideoDevice>>((ref) async {
      final SourceSelection selection = await ref.watch(
        sourceSelectionProvider.future,
      );
      return selection.devices;
    });
