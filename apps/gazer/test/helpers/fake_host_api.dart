import 'dart:async';

import 'package:flutter/services.dart';
import 'package:gazer/pigeon/pipeline.g.dart';
import 'package:gazer/services/native_event_bridge.dart';

/// Test double for [GazerHostApi] that records every call it receives.
///
/// Also owns a paired [bridge] (a [NativeEventBridge]) and `emitState`/
/// `emitStats`/`emitUsbAttached`/`emitUsbDetached` helpers, so widget/provider
/// tests can drive native-side push events (including M2 `camera:uvc:*` and M3
/// `usb:uvc:*` hot-plug) without touching a real Pigeon channel. To wire this
/// up, override `nativeEventBridgeProvider.overrideWithValue(fake.bridge)`
/// (and/or construct the [PipelineController] under test with `events:
/// fake.bridge` and override `pipelineControllerProvider`).
///
/// `GazerHostApi` is a concrete Pigeon-generated class (its methods talk to
/// a real platform channel), not an abstract interface, so `implements`
/// here must re-declare its two instance fields
/// (`pigeonVar_binaryMessenger`, `pigeonVar_messageChannelSuffix`) in
/// addition to its methods — every method on the real class is also
/// `Future<...>`-returning, which this fake mirrors even where the native
/// side would reply synchronously in spirit (e.g. `getState`).
class FakeGazerHostApi implements GazerHostApi {
  // Names below are dictated by the Pigeon-generated GazerHostApi base class
  // this fake overrides.
  @override
  // ignore: non_constant_identifier_names
  final BinaryMessenger? pigeonVar_binaryMessenger = null;

  @override
  // ignore: non_constant_identifier_names
  final String pigeonVar_messageChannelSuffix = '';

  /// Every method name invoked, in call order (e.g. `'prepare'`, `'start'`).
  final List<String> calls = [];

  /// Every [StreamConfig] passed to [prepare], in call order.
  final List<StreamConfig> prepareCalls = [];

  /// Every [StreamTarget] passed to [start], in call order.
  final List<StreamTarget> startCalls = [];

  /// Number of times [stop] has been called.
  int stopCallCount = 0;

  /// Every `(width, height)` passed to [attachPreview], in call order.
  final List<({int width, int height})> attachPreviewCalls =
      <({int width, int height})>[];

  /// Number of times [detachPreview] has been called.
  int detachPreviewCalls = 0;

  /// Value [attachPreview] resolves to; non-null by default so happy-path
  /// preview widget tests get a valid texture id (`42`), overridable to `null`
  /// to simulate preview unavailability.
  int? attachPreviewResult = 42;

  /// When non-null, [attachPreview] throws this instead of resolving.
  Object? attachPreviewError;

  /// When non-null, [detachPreview] throws this instead of resolving.
  Object? detachPreviewError;

  /// Value [prepare] resolves to; tests can override to simulate failure.
  PrepareResult prepareResult = PrepareResult(ok: true);

  /// When non-null, [prepare] throws this instead of resolving — the
  /// *thrown* failure mode, distinct from [prepareResult]`.ok == false`
  /// (the reported one). Pigeon surfaces any Kotlin-side throw as a
  /// [PlatformException], so a test that wants to exercise the real
  /// bridge failure should set a `PlatformException`; any other object
  /// exercises the non-Pigeon path (a torn-down messenger, a plugin that
  /// was never registered).
  Object? prepareError;

  /// When non-null, [start] throws this instead of resolving. See
  /// [prepareError].
  Object? startError;

  /// When non-null, [stop] throws this instead of resolving. See
  /// [prepareError].
  Object? stopError;

  /// When set, [prepare] awaits this before resolving. Lets a test hold a
  /// `prepare()` call in flight -- e.g. to inject native `preparing`/`ready`
  /// events via [bridge] while the real Pigeon round trip is still
  /// outstanding, deterministically instead of relying on microtask
  /// scheduling order between the fake's own (unawaited) return and however
  /// many bridge events a test fires around it.
  Completer<void>? prepareGate;

  /// Value [listVideoDevices] returns; empty by default, tests populate it
  /// to exercise device-dependent UI (e.g. `SourcePicker`, "Go Live"
  /// enablement).
  List<VideoDevice> videoDevices = <VideoDevice>[];

  /// Value [listAudioDevices] returns; empty by default.
  List<AudioDevice> audioDevices = <AudioDevice>[];

  /// Value [requestUsbPermission] returns; `true` by default so a widget test
  /// exercising a UVC Go Live flow does not have to opt in to the happy path.
  bool requestUsbPermissionResult = true;

  /// Paired event bridge — see the class doc for how tests wire this to
  /// the `PipelineController` under test.
  final NativeEventBridge bridge = NativeEventBridge();

  /// Pushes a [StateEvent] into [bridge] as if the native side reported
  /// [state] (optionally with [error]/[detail]), then yields one
  /// microtask so listeners observe it before the caller continues.
  Future<void> emitState(
    NativePipelineState state, {
    GazerErrorCode? error,
    String? detail,
  }) async {
    bridge.onStateChanged(
      StateEvent(state: state, error: error, detail: detail),
    );
    await Future<void>.delayed(Duration.zero);
  }

  /// Pushes a [StatsSample] into [bridge], then yields one microtask so
  /// listeners observe it before the caller continues.
  Future<void> emitStats(StatsSample sample) async {
    bridge.onStats(sample);
    await Future<void>.delayed(Duration.zero);
  }

  /// Pushes a UVC device attach event into [bridge], then yields one
  /// microtask so listeners observe it before the caller continues.
  Future<void> emitUsbAttached(VideoDevice device) async {
    bridge.onUsbAttached(device);
    await Future<void>.delayed(Duration.zero);
  }

  /// Pushes a UVC device detach event into [bridge], then yields one
  /// microtask so listeners observe it before the caller continues.
  Future<void> emitUsbDetached(String deviceId) async {
    bridge.onUsbDetached(deviceId);
    await Future<void>.delayed(Duration.zero);
  }

  @override
  Future<List<VideoDevice>> listVideoDevices() async {
    calls.add('listVideoDevices');
    return videoDevices;
  }

  @override
  Future<List<AudioDevice>> listAudioDevices() async {
    calls.add('listAudioDevices');
    return audioDevices;
  }

  @override
  Future<bool> requestUsbPermission(String deviceId) async {
    calls.add('requestUsbPermission($deviceId)');
    return requestUsbPermissionResult;
  }

  @override
  Future<PrepareResult> prepare(StreamConfig config) async {
    calls.add('prepare');
    prepareCalls.add(config);
    final gate = prepareGate;
    if (gate != null) await gate.future;
    // Thrown *after* the gate so a test can hold a failing prepare in
    // flight exactly as it can hold a succeeding one.
    final Object? error = prepareError;
    if (error != null) throw error;
    return prepareResult;
  }

  @override
  Future<void> start(StreamTarget target) async {
    calls.add('start');
    startCalls.add(target);
    final Object? error = startError;
    if (error != null) throw error;
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    stopCallCount += 1;
    final Object? error = stopError;
    if (error != null) throw error;
  }

  @override
  Future<void> setVideoBitrate(int kbps) async {
    calls.add('setVideoBitrate($kbps)');
  }

  @override
  Future<NativePipelineState> getState() async {
    calls.add('getState');
    return NativePipelineState.idle;
  }

  @override
  Future<int?> attachPreview(int width, int height) async {
    calls.add('attachPreview($width,$height)');
    attachPreviewCalls.add((width: width, height: height));
    final Object? error = attachPreviewError;
    if (error != null) throw error;
    return attachPreviewResult;
  }

  @override
  Future<void> detachPreview() async {
    calls.add('detachPreview');
    detachPreviewCalls += 1;
    final Object? error = detachPreviewError;
    if (error != null) throw error;
  }
}
