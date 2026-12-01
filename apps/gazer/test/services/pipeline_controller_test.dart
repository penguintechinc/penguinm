import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/config/flag_keys.dart';
import 'package:gazer/models/gazer_settings.dart';
import 'package:gazer/models/license_state.dart';
import 'package:gazer/models/pipeline_state.dart';
import 'package:gazer/models/quality.dart';
import 'package:gazer/models/stream_stats.dart';
import 'package:gazer/models/stream_target_settings.dart';
import 'package:gazer/pigeon/pipeline.g.dart';
import 'package:gazer/services/feature_flags.dart';
import 'package:gazer/services/native_event_bridge.dart';
import 'package:gazer/services/pipeline_controller.dart';
import 'package:gazer/services/reconnect_policy.dart';
import 'package:gazer/telemetry/gazer_telemetry.dart';
import 'package:gazer/telemetry/telemetry_config.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/fake_host_api.dart';

class _ManualSleeper {
  final List<Completer<void>> _pending = [];

  Future<void> call(Duration duration) {
    final completer = Completer<void>();
    _pending.add(completer);
    return completer.future;
  }

  void resolveNext() => _pending.removeAt(0).complete();

  /// Fails the oldest pending sleep with [error] -- the backoff timer
  /// itself going wrong, the one path into [PipelineController._retryAfter]
  /// that is not already covered by the host-call guards.
  void failNext(Object error) => _pending.removeAt(0).completeError(error);

  int get pendingCount => _pending.length;
}

void main() {
  late FakeGazerHostApi host;
  late NativeEventBridge bridge;
  late _ManualSleeper sleeper;
  late PipelineController controller;

  final backCamera = VideoDevice(
    id: 'camera:back',
    kind: VideoDeviceKind.backCamera,
    name: 'Back Camera',
  );

  GazerSettings settingsWith({String? username, String? password}) =>
      GazerSettings(
        target: StreamTargetSettings(
          url: 'rtmp://ingest-a.example.com/live',
          streamKey: 'demo-key-0001',
          username: username,
          password: password,
        ),
        quality: QualitySettings.defaults(),
        audio: AudioSourceChoice.auto,
        forceLibuvc: false,
        debugLogs: false,
      );

  FeatureFlags flagsWith({bool adaptiveBitrate = true, bool rtmpAuth = true}) =>
      FeatureFlags(
        LicenseState(
          status: LicenseStatus.valid,
          flags: {
            FlagKeys.cameraStream: true,
            FlagKeys.adaptiveBitrate: adaptiveBitrate,
            FlagKeys.rtmpAuth: rtmpAuth,
            FlagKeys.uvcCapture: false,
          },
          lastFetched: DateTime.utc(2026, 9, 7),
          deviceId: 'device-abc',
        ),
      );

  setUp(() {
    host = FakeGazerHostApi();
    bridge = NativeEventBridge();
    sleeper = _ManualSleeper();
    controller = PipelineController(
      host: host,
      events: bridge,
      policy: ReconnectPolicy(),
      sleeper: sleeper.call,
    );
  });

  tearDown(() {
    controller.dispose();
    bridge.dispose();
    // The controller emits spans/metrics through GazerTelemetry's statics;
    // without this they accumulate across every test in the isolate.
    GazerTelemetry.resetForTest();
  });

  group('goLive validation', () {
    test('throws ArgumentError when the target url is invalid', () async {
      final settings = settingsWith().copyWith(
        target: const StreamTargetSettings(url: 'http://bad.example.com'),
      );
      expect(
        () => controller.goLive(
          settings,
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        ),
        throwsArgumentError,
      );
    });

    test('rtmpAuth flag off with credentials throws ArgumentError', () async {
      final settings = settingsWith(username: 'demo', password: 'secret');
      expect(
        () => controller.goLive(
          settings,
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(rtmpAuth: false),
        ),
        throwsArgumentError,
      );
    });
  });

  group('goLive happy path', () {
    test(
      'transitions Idle -> Preparing -> Ready -> Connecting -> Streaming',
      () async {
        final seen = <PipelineState>[];
        final sub = controller.state.listen(seen.add);

        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );
        bridge.onStateChanged(StateEvent(state: NativePipelineState.streaming));
        await Future<void>.delayed(Duration.zero);

        expect(seen, [
          const PreparingState(),
          const ReadyState(),
          const ConnectingState(),
          const StreamingState(),
        ]);
        expect(controller.current, const StreamingState());
        await sub.cancel();
      },
    );

    test(
      'adaptive flag off forces StreamConfig.adaptiveBitrate to false',
      () async {
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(adaptiveBitrate: false),
        );
        expect(host.prepareCalls.single.adaptiveBitrate, isFalse);
      },
    );

    test('orientation param is passed through to StreamConfig', () async {
      await controller.goLive(
        settingsWith(),
        devices: [backCamera],
        videoDeviceId: 'camera:back',
        flags: flagsWith(),
        orientation: OutputOrientation.portrait,
      );
      expect(host.prepareCalls.single.orientation, OutputOrientation.portrait);
    });
  });

  group('reconnect on rtmpConnectFailed', () {
    test(
      'emits ReconnectingState(1, delay) then retries start after the sleeper resolves',
      () async {
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );
        final startCallsBefore = host.startCalls.length;
        final prepareCallsBefore = host.prepareCalls.length;

        bridge.onStateChanged(
          StateEvent(
            state: NativePipelineState.error,
            error: GazerErrorCode.rtmpConnectFailed,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(controller.current, isA<ReconnectingState>());
        expect((controller.current as ReconnectingState).attempt, 1);
        expect(sleeper.pendingCount, 1);
        expect(host.startCalls.length, startCallsBefore);

        sleeper.resolveNext();
        await Future<void>.delayed(Duration.zero);

        expect(host.startCalls.length, startCallsBefore + 1);
        // The retry must re-prepare first: GazerPipeline.onConnectionFailed
        // releases the native engine, so a bare start() is rejected from a
        // non-READY state with GazerErrorCode.unknown -- which ReconnectPolicy
        // treats as non-retryable, ending the reconnect loop on its first
        // attempt.
        expect(host.prepareCalls.length, prepareCallsBefore + 1);
      },
    );

    test('holds ReconnectingState across the retry re-prepare, suppressing '
        'native Preparing/Ready', () async {
      await controller.goLive(
        settingsWith(),
        devices: [backCamera],
        videoDeviceId: 'camera:back',
        flags: flagsWith(),
      );

      final seen = <PipelineState>[];
      final sub = controller.state.listen(seen.add);

      bridge.onStateChanged(
        StateEvent(
          state: NativePipelineState.error,
          error: GazerErrorCode.rtmpConnectFailed,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.current, isA<ReconnectingState>());

      // Gate the retry's re-prepare Pigeon call so it stays in flight while
      // this test injects the native PREPARING/READY events
      // GazerPipeline.prepare fires unconditionally (GazerPipeline.kt:74,
      // :133) during that same window on a real device.
      final prepareGate = Completer<void>();
      host.prepareGate = prepareGate;
      sleeper.resolveNext();
      await Future<void>.delayed(Duration.zero);

      bridge.onStateChanged(StateEvent(state: NativePipelineState.preparing));
      bridge.onStateChanged(StateEvent(state: NativePipelineState.ready));
      await Future<void>.delayed(Duration.zero);

      expect(controller.current, isA<ReconnectingState>());
      expect(seen, isNot(contains(const PreparingState())));
      expect(seen, isNot(contains(const ReadyState())));

      prepareGate.complete();
      await Future<void>.delayed(Duration.zero);

      expect(controller.current, isA<ConnectingState>());

      await sub.cancel();
    });

    test('a stale retry after stop() then goLive() again does not issue a '
        'duplicate prepare() into the fresh session', () async {
      await controller.goLive(
        settingsWith(),
        devices: [backCamera],
        videoDeviceId: 'camera:back',
        flags: flagsWith(),
      );

      bridge.onStateChanged(
        StateEvent(
          state: NativePipelineState.error,
          error: GazerErrorCode.rtmpConnectFailed,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.current, isA<ReconnectingState>());
      expect(sleeper.pendingCount, 1);

      await controller.stop();
      await controller.goLive(
        settingsWith(),
        devices: [backCamera],
        videoDeviceId: 'camera:back',
        flags: flagsWith(),
      );
      final prepareCallsAfterFreshGoLive = host.prepareCalls.length;

      // The stale retry's sleeper resolves after the new session is
      // already under way -- it must not call prepare() again into the
      // fresh session (which would orphan an engine behind the new
      // session's back).
      sleeper.resolveNext();
      await Future<void>.delayed(Duration.zero);

      expect(host.prepareCalls.length, prepareCallsAfterFreshGoLive);
    });

    test(
      'a failed re-prepare on retry is terminal, not another retry',
      () async {
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );

        bridge.onStateChanged(
          StateEvent(
            state: NativePipelineState.error,
            error: GazerErrorCode.rtmpConnectFailed,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        host.prepareResult = PrepareResult(
          ok: false,
          error: GazerErrorCode.encoderFailed,
          detail: 'encoder gone',
        );
        final startCalls = host.startCalls.length;
        sleeper.resolveNext();
        await Future<void>.delayed(Duration.zero);

        expect(controller.current, isA<ErrorState>());
        expect(
          (controller.current as ErrorState).error.code,
          GazerErrorCode.encoderFailed,
        );
        expect(host.startCalls.length, startCalls);
        expect(sleeper.pendingCount, 0);
      },
    );
  });

  group('rtmpAuthFailed', () {
    test('goes to ErrorState with no retry scheduled', () async {
      await controller.goLive(
        settingsWith(),
        devices: [backCamera],
        videoDeviceId: 'camera:back',
        flags: flagsWith(),
      );

      bridge.onStateChanged(
        StateEvent(
          state: NativePipelineState.error,
          error: GazerErrorCode.rtmpAuthFailed,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.current, isA<ErrorState>());
      expect(
        (controller.current as ErrorState).error.code,
        GazerErrorCode.rtmpAuthFailed,
      );
      expect(sleeper.pendingCount, 0);
    });
  });

  group('reconnect exhaustion', () {
    test(
      'after 10 retried attempts, the 11th failure is a terminal ErrorState',
      () async {
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );

        for (var attempt = 1; attempt <= 10; attempt++) {
          bridge.onStateChanged(
            StateEvent(
              state: NativePipelineState.error,
              error: GazerErrorCode.rtmpConnectFailed,
            ),
          );
          await Future<void>.delayed(Duration.zero);
          expect(
            controller.current,
            isA<ReconnectingState>(),
            reason: 'attempt $attempt',
          );
          sleeper.resolveNext();
          await Future<void>.delayed(Duration.zero);
        }

        bridge.onStateChanged(
          StateEvent(
            state: NativePipelineState.error,
            error: GazerErrorCode.rtmpConnectFailed,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(controller.current, isA<ErrorState>());
      },
    );
  });

  group('stop during reconnect', () {
    test('cancels the pending retry: start is not called again', () async {
      await controller.goLive(
        settingsWith(),
        devices: [backCamera],
        videoDeviceId: 'camera:back',
        flags: flagsWith(),
      );
      final startCallsBefore = host.startCalls.length;

      bridge.onStateChanged(
        StateEvent(
          state: NativePipelineState.error,
          error: GazerErrorCode.rtmpConnectFailed,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      await controller.stop();
      sleeper.resolveNext();
      await Future<void>.delayed(Duration.zero);

      expect(host.startCalls.length, startCallsBefore);
      expect(controller.current, const IdleState());
    });

    test(
      "a trailing native Stopping event does not drag Stop's Idle backwards",
      () async {
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );
        await controller.stop();
        expect(controller.current, const IdleState());

        // GazerPipeline.stop() publishes STOPPING and then IDLE, and both are
        // queued behind the Pigeon method's own reply -- so they arrive after
        // stop() has already settled on Idle. Applying that trailing STOPPING
        // would leave the status chip on "Stopping" for good and keep Go Live
        // disabled, since canGoLive only accepts Idle/Ready/Error.
        bridge.onStateChanged(StateEvent(state: NativePipelineState.stopping));
        await Future<void>.delayed(Duration.zero);
        expect(controller.current, const IdleState());

        bridge.onStateChanged(StateEvent(state: NativePipelineState.idle));
        await Future<void>.delayed(Duration.zero);
        expect(controller.current, const IdleState());
      },
    );
  });

  group('stats aggregation', () {
    test(
      'averages bitrate, tracks reconnectCount, and reports uptime while streaming',
      () async {
        final seen = <StreamStats>[];
        final sub = controller.stats.listen(seen.add);

        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );
        bridge.onStateChanged(StateEvent(state: NativePipelineState.streaming));
        await Future<void>.delayed(Duration.zero);

        bridge.onStats(
          StatsSample(
            bitrateKbps: 2000,
            fps: 30,
            droppedVideoFrames: 0,
            sentBytes: 1000,
            congestionPercent: 0,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        bridge.onStats(
          StatsSample(
            bitrateKbps: 1000,
            fps: 29,
            droppedVideoFrames: 1,
            sentBytes: 2000,
            congestionPercent: 10,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final latest = seen.last;
        expect(latest.currentBitrateKbps, 1000);
        expect(latest.averageBitrateKbps, 1500);
        expect(latest.droppedFrames, 1);
        expect(latest.sentBytes, 2000);
        expect(latest.uptime, greaterThanOrEqualTo(Duration.zero));

        bridge.onStateChanged(
          StateEvent(
            state: NativePipelineState.error,
            error: GazerErrorCode.rtmpConnectFailed,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(seen.last.reconnectCount, 1);
        await sub.cancel();
      },
    );
  });

  group('dispose during reconnect', () {
    test(
      'resolving the sleeper after dispose does not throw and does not call start again',
      () async {
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );
        final startCallsBefore = host.startCalls.length;

        bridge.onStateChanged(
          StateEvent(
            state: NativePipelineState.error,
            error: GazerErrorCode.rtmpConnectFailed,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(controller.current, isA<ReconnectingState>());

        controller.dispose();

        expect(() => sleeper.resolveNext(), returnsNormally);
        await Future<void>.delayed(Duration.zero);

        expect(host.startCalls.length, startCallsBefore);
      },
    );
  });

  group('reconnect attempt resets after recovery', () {
    test(
      'two recovered outages each retry at attempt 1; a later outage still gets 10 attempts',
      () async {
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );

        Future<void> failAndRecoverOnce() async {
          bridge.onStateChanged(
            StateEvent(
              state: NativePipelineState.error,
              error: GazerErrorCode.rtmpConnectFailed,
            ),
          );
          await Future<void>.delayed(Duration.zero);
          expect((controller.current as ReconnectingState).attempt, 1);
          sleeper.resolveNext();
          await Future<void>.delayed(Duration.zero);
          bridge.onStateChanged(
            StateEvent(state: NativePipelineState.streaming),
          );
          await Future<void>.delayed(Duration.zero);
          expect(controller.current, const StreamingState());
        }

        // First outage: recovers after one retry at attempt 1.
        await failAndRecoverOnce();
        // Second outage: budget must have reset -- still attempt 1, not 2.
        await failAndRecoverOnce();

        // Third outage: exhausts the full 10-attempt budget from scratch.
        for (var attempt = 1; attempt <= 10; attempt++) {
          bridge.onStateChanged(
            StateEvent(
              state: NativePipelineState.error,
              error: GazerErrorCode.rtmpConnectFailed,
            ),
          );
          await Future<void>.delayed(Duration.zero);
          expect(
            (controller.current as ReconnectingState).attempt,
            attempt,
            reason: 'attempt $attempt',
          );
          sleeper.resolveNext();
          await Future<void>.delayed(Duration.zero);
        }

        bridge.onStateChanged(
          StateEvent(
            state: NativePipelineState.error,
            error: GazerErrorCode.rtmpConnectFailed,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(controller.current, isA<ErrorState>());
      },
    );
  });

  group('goLive re-entrancy guard', () {
    test(
      'an overlapping call throws StateError and only one prepare reaches the host',
      () async {
        final first = controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );

        expect(
          () => controller.goLive(
            settingsWith(),
            devices: [backCamera],
            videoDeviceId: 'camera:back',
            flags: flagsWith(),
          ),
          throwsStateError,
        );

        await first;
        expect(host.prepareCalls.length, 1);
      },
    );

    test('calling goLive while Streaming throws StateError', () async {
      await controller.goLive(
        settingsWith(),
        devices: [backCamera],
        videoDeviceId: 'camera:back',
        flags: flagsWith(),
      );
      bridge.onStateChanged(StateEvent(state: NativePipelineState.streaming));
      await Future<void>.delayed(Duration.zero);

      expect(
        () => controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        ),
        throwsStateError,
      );
    });
  });

  group('prepare failure', () {
    test(
      'PrepareResult(ok: false) emits ErrorState with the reported code/detail and never calls start',
      () async {
        host.prepareResult = PrepareResult(
          ok: false,
          error: GazerErrorCode.cameraUnavailable,
          detail: 'x',
        );

        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );

        expect(controller.current, isA<ErrorState>());
        expect(
          (controller.current as ErrorState).error.code,
          GazerErrorCode.cameraUnavailable,
        );
        expect((controller.current as ErrorState).error.detail, 'x');
        expect(host.startCalls, isEmpty);
      },
    );
  });

  group('stats aggregation at scale', () {
    test(
      'averages 200 samples via a running sum, without unbounded memory growth',
      () async {
        final seen = <StreamStats>[];
        final sub = controller.stats.listen(seen.add);

        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );
        bridge.onStateChanged(StateEvent(state: NativePipelineState.streaming));
        await Future<void>.delayed(Duration.zero);

        for (var i = 1; i <= 200; i++) {
          bridge.onStats(
            StatsSample(
              bitrateKbps: i,
              fps: 30,
              droppedVideoFrames: 0,
              sentBytes: 0,
              congestionPercent: 0,
            ),
          );
          await Future<void>.delayed(Duration.zero);
        }

        // sum(1..200) == 20100; average == 100.5, which rounds to 101.
        final latest = seen.last;
        expect(latest.currentBitrateKbps, 200);
        expect(latest.averageBitrateKbps, 101);
        await sub.cancel();
      },
    );
  });

  group('host call throws (never-throw contract)', () {
    test(
      'a throwing prepare ends in ErrorState(serviceStartDenied), never an unhandled error',
      () async {
        host.prepareError = PlatformException(code: 'SERVICE_START_DENIED');

        // The call itself must complete normally: on the unguarded code
        // the PlatformException escapes as an unhandled async error and
        // the controller is stranded in PreparingState, where the UI
        // renders neither Go Live nor Stop.
        await expectLater(
          controller.goLive(
            settingsWith(),
            devices: [backCamera],
            videoDeviceId: 'camera:back',
            flags: flagsWith(),
          ),
          completes,
        );

        expect(controller.current, isA<ErrorState>());
        expect(
          (controller.current as ErrorState).error.code,
          GazerErrorCode.serviceStartDenied,
        );
        expect(host.startCalls, isEmpty);
      },
    );

    test('a throwing start ends in ErrorState(unknown)', () async {
      host.startError = PlatformException(code: 'CHANNEL_ERROR');

      await expectLater(
        controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        ),
        completes,
      );

      expect(controller.current, isA<ErrorState>());
      expect(
        (controller.current as ErrorState).error.code,
        GazerErrorCode.unknown,
      );
    });

    test('a non-PlatformException throw is guarded too', () async {
      host.prepareError = MissingPluginException('no GazerHostApi registered');

      await expectLater(
        controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        ),
        completes,
      );

      expect(controller.current, isA<ErrorState>());
      expect(
        (controller.current as ErrorState).error.code,
        GazerErrorCode.serviceStartDenied,
      );
    });

    test(
      'a throwing stop still reaches IdleState so the UI stays usable',
      () async {
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );
        host.stopError = PlatformException(code: 'NOT_BOUND');

        await expectLater(controller.stop(), completes);

        // Without the `finally`, a failed native stop pins the controller
        // in StoppingState -- Go Live is disabled there and Stop is the
        // only button rendered, so the app can only be force-quit.
        expect(controller.current, isA<IdleState>());
      },
    );

    test(
      'the mapped detail carries the platform code, never the exception message',
      () async {
        // A Kotlin-side message can quote the target URL, and with it the
        // stream key -- the mapped detail must never echo it.
        host.prepareError = PlatformException(
          code: 'SERVICE_START_DENIED',
          message:
              'startForegroundService refused for rtmp://ingest-a.example.com/live/demo-key-0001',
        );

        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );

        final String detail = (controller.current as ErrorState).error.detail!;
        expect(detail, contains('SERVICE_START_DENIED'));
        expect(detail, isNot(contains('demo-key-0001')));
        expect(detail, isNot(contains('ingest-a.example.com')));
      },
    );
  });

  group('reconnect retry never strands the pipeline', () {
    Future<void> reachReconnecting() async {
      await controller.goLive(
        settingsWith(),
        devices: [backCamera],
        videoDeviceId: 'camera:back',
        flags: flagsWith(),
      );
      bridge.onStateChanged(StateEvent(state: NativePipelineState.streaming));
      await Future<void>.delayed(Duration.zero);
      bridge.onStateChanged(
        StateEvent(
          state: NativePipelineState.error,
          error: GazerErrorCode.rtmpConnectFailed,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.current, isA<ReconnectingState>());
      expect(sleeper.pendingCount, 1);
    }

    test(
      'a throwing re-prepare ends in ErrorState and stops suppressing native events',
      () async {
        await reachReconnecting();
        host.prepareError = PlatformException(code: 'SERVICE_START_DENIED');

        sleeper.resolveNext();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(controller.current, isA<ErrorState>());
        expect(
          (controller.current as ErrorState).error.code,
          GazerErrorCode.serviceStartDenied,
        );

        // _reconnecting must be clear again: while it is set, every native
        // preparing/ready event is swallowed, so a later Go Live would
        // render no progress at all.
        bridge.onStateChanged(StateEvent(state: NativePipelineState.ready));
        await Future<void>.delayed(Duration.zero);
        expect(controller.current, isA<ReadyState>());
      },
    );

    test(
      'a throwing backoff sleep ends in ErrorState and clears the reconnect suppression',
      () async {
        await reachReconnecting();

        sleeper.failNext(StateError('backoff timer torn down'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        // Previously this escaped _retryAfter as an unhandled async error
        // and left _reconnecting true for the process lifetime.
        expect(controller.current, isA<ErrorState>());
        expect(
          (controller.current as ErrorState).error.code,
          GazerErrorCode.unknown,
        );

        bridge.onStateChanged(StateEvent(state: NativePipelineState.ready));
        await Future<void>.delayed(Duration.zero);
        expect(controller.current, isA<ReadyState>());
      },
    );

    test(
      'a stale retry unwinding after a fresh goLive leaves the new session reconnecting',
      () async {
        await reachReconnecting();

        // Stop + Go Live again while the old backoff is still pending:
        // the stale retry must not clear the *new* session's suppression.
        await controller.stop();
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );
        bridge.onStateChanged(StateEvent(state: NativePipelineState.streaming));
        await Future<void>.delayed(Duration.zero);
        bridge.onStateChanged(
          StateEvent(
            state: NativePipelineState.error,
            error: GazerErrorCode.rtmpConnectFailed,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(controller.current, isA<ReconnectingState>());

        // Resolve the *stale* backoff (index 0) -- it returns early on the
        // epoch guard and must leave the fresh session's ReconnectingState
        // intact.
        sleeper.resolveNext();
        await Future<void>.delayed(Duration.zero);
        bridge.onStateChanged(StateEvent(state: NativePipelineState.ready));
        await Future<void>.delayed(Duration.zero);
        expect(controller.current, isA<ReconnectingState>());
      },
    );

    test(
      'a stale retry that THROWS as it unwinds leaves the fresh session alone',
      () async {
        await reachReconnecting();

        await controller.stop();
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );
        bridge.onStateChanged(StateEvent(state: NativePipelineState.streaming));
        await Future<void>.delayed(Duration.zero);
        bridge.onStateChanged(
          StateEvent(
            state: NativePipelineState.error,
            error: GazerErrorCode.rtmpConnectFailed,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(controller.current, isA<ReconnectingState>());
        expect(sleeper.pendingCount, 2);

        // Fail the *stale* backoff (index 0). Its catch arm must respect the
        // epoch the way the finally already does -- unguarded it repaints the
        // live session as ErrorState, cancelling a reconnect that is still
        // legitimately counting down.
        sleeper.failNext(StateError('backoff timer torn down'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(controller.current, isA<ReconnectingState>());

        // The fresh session's own suppression is still intact and still
        // clears normally when its retry runs.
        sleeper.resolveNext();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        bridge.onStateChanged(StateEvent(state: NativePipelineState.ready));
        await Future<void>.delayed(Duration.zero);
        expect(controller.current, isA<ReadyState>());
      },
    );
  });

  group('audio source selection (M2)', () {
    // Not `const`: the Pigeon-generated VideoDevice/AudioDevice classes have
    // plain (non-const) constructors, so neither these instances nor a list
    // literal containing them can be `const`.
    final uvcDevice = VideoDevice(
      id: 'camera:uvc:2',
      kind: VideoDeviceKind.uvcCamera2,
      name: 'USB capture card',
    );
    final usbAudio = AudioDevice(
      id: 'audio:usb',
      kind: AudioDeviceKind.usbAudio,
      name: 'USB audio',
    );

    test(
      'goLive resolves audio:usb when audio is auto, a UVC device is selected, and USB audio is present',
      () async {
        await controller.goLive(
          settingsWith().copyWith(audio: AudioSourceChoice.auto),
          devices: [uvcDevice],
          videoDeviceId: 'camera:uvc:2',
          flags: flagsWith(),
          audioDevices: [usbAudio],
        );

        expect(host.prepareCalls.single.audioDeviceId, 'audio:usb');
      },
    );

    test(
      'goLive falls back to audio:mic when USB audio is explicitly chosen but absent',
      () async {
        await controller.goLive(
          settingsWith().copyWith(audio: AudioSourceChoice.usbAudio),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
          // audioDevices omitted -- defaults to empty, no USB audio present.
        );

        expect(host.prepareCalls.single.audioDeviceId, 'audio:mic');
      },
    );

    test(
      'goLive keeps audio:mic for auto when the selected device is the phone camera, even with USB audio present',
      () async {
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
          audioDevices: [usbAudio],
        );

        expect(host.prepareCalls.single.audioDeviceId, 'audio:mic');
      },
    );

    test(
      'state_change counter carries videoSource attribute during an active session and omits it after stop',
      () async {
        final List<Map<String, String>> stateChangeAttrs =
            <Map<String, String>>[];
        GazerTelemetry.init(
          const TelemetryConfig(
            endpoint: 'http://127.0.0.1:4318',
            protocol: 'http/json',
            headers: <String, String>{},
            serviceName: 'gazer-test',
            serviceVersion: '0.0.0',
            deploymentEnvironment: 'test',
          ),
          client: MockClient((http.Request request) async {
            if (request.url.path == '/v1/metrics') {
              final Map<String, dynamic> decoded =
                  jsonDecode(request.body) as Map<String, dynamic>;
              for (final dynamic rm in decoded['resourceMetrics'] as List) {
                for (final dynamic sm
                    in (rm as Map<String, dynamic>)['scopeMetrics'] as List) {
                  for (final dynamic metric
                      in (sm as Map<String, dynamic>)['metrics'] as List) {
                    final Map<String, dynamic> m =
                        metric as Map<String, dynamic>;
                    if (m['name'] == 'gazer.pipeline.state_change') {
                      final Map<String, dynamic> sum =
                          m['sum'] as Map<String, dynamic>;
                      for (final dynamic dp in sum['dataPoints'] as List) {
                        final Map<String, String> attrs = <String, String>{};
                        for (final dynamic a
                            in (dp as Map<String, dynamic>)['attributes']
                                as List) {
                          final Map<String, dynamic> attr =
                              a as Map<String, dynamic>;
                          final Map<String, dynamic> val =
                              attr['value'] as Map<String, dynamic>;
                          attrs[attr['key'] as String] =
                              val['stringValue'] as String;
                        }
                        stateChangeAttrs.add(attrs);
                      }
                    }
                  }
                }
              }
            }
            return http.Response('', 200);
          }),
        );

        await controller.goLive(
          settingsWith(),
          devices: [uvcDevice],
          videoDeviceId: 'camera:uvc:2',
          flags: flagsWith(),
          audioDevices: [usbAudio],
        );
        await controller.stop();
        await GazerTelemetry.flush();

        final preparingEvent = stateChangeAttrs.firstWhere(
          (a) => a['to'] == 'PreparingState',
        );
        expect(preparingEvent['videoSource'], 'uvcCamera2');

        final stoppingEvent = stateChangeAttrs.firstWhere(
          (a) => a['to'] == 'StoppingState',
        );
        expect(stoppingEvent.containsKey('videoSource'), isFalse);
      },
    );
  });

  group('negotiated format (M2)', () {
    test(
      'currentNegotiatedFormat is populated after a successful prepare and cleared on stop',
      () async {
        host.prepareResult = PrepareResult(
          ok: true,
          negotiatedWidth: 1280,
          negotiatedHeight: 720,
          negotiatedFps: 30,
          negotiatedFormat: 'H264/AAC',
        );
        expect(controller.currentNegotiatedFormat, isNull);

        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );

        expect(controller.currentNegotiatedFormat?.negotiatedWidth, 1280);
        expect(controller.currentNegotiatedFormat?.negotiatedHeight, 720);
        expect(controller.currentNegotiatedFormat?.negotiatedFps, 30);

        await controller.stop();
        expect(controller.currentNegotiatedFormat, isNull);
      },
    );

    test('negotiatedFormat stream emits the prepared result', () async {
      host.prepareResult = PrepareResult(
        ok: true,
        negotiatedWidth: 640,
        negotiatedHeight: 480,
        negotiatedFps: 24,
        negotiatedFormat: 'H264/AAC',
      );
      final events = <PrepareResult?>[];
      final sub = controller.negotiatedFormat.listen(events.add);

      await controller.goLive(
        settingsWith(),
        devices: [backCamera],
        videoDeviceId: 'camera:back',
        flags: flagsWith(),
      );
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
      expect(events.single?.negotiatedWidth, 640);
      await sub.cancel();
    });

    test(
      'reconnect re-prepare updates currentNegotiatedFormat and emits on negotiatedFormat',
      () async {
        host.prepareResult = PrepareResult(
          ok: true,
          negotiatedWidth: 1920,
          negotiatedHeight: 1080,
          negotiatedFps: 60,
          negotiatedFormat: 'H264/AAC',
        );
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );
        expect(controller.currentNegotiatedFormat?.negotiatedWidth, 1920);

        final events = <PrepareResult?>[];
        final sub = controller.negotiatedFormat.listen(events.add);

        bridge.onStateChanged(
          StateEvent(
            state: NativePipelineState.error,
            error: GazerErrorCode.rtmpConnectFailed,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        host.prepareResult = PrepareResult(
          ok: true,
          negotiatedWidth: 1280,
          negotiatedHeight: 720,
          negotiatedFps: 30,
          negotiatedFormat: 'H264/AAC',
        );
        sleeper.resolveNext();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(controller.currentNegotiatedFormat?.negotiatedWidth, 1280);
        expect(controller.currentNegotiatedFormat?.negotiatedFps, 30);
        expect(events, hasLength(1));
        expect(events.single?.negotiatedWidth, 1280);
        await sub.cancel();
      },
    );

    test(
      'a fresh goLive after a prior error clears stale negotiated format before re-preparing',
      () async {
        host.prepareResult = PrepareResult(
          ok: true,
          negotiatedWidth: 1280,
          negotiatedHeight: 720,
          negotiatedFps: 30,
          negotiatedFormat: 'H264/AAC',
        );
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );
        expect(controller.currentNegotiatedFormat?.negotiatedWidth, 1280);

        bridge.onStateChanged(
          StateEvent(
            state: NativePipelineState.error,
            error: GazerErrorCode.usbDetached,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        host.prepareResult = PrepareResult(
          ok: false,
          error: GazerErrorCode.uvcNoUsableFormat,
        );
        await controller.goLive(
          settingsWith(),
          devices: [backCamera],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
        );

        expect(controller.currentNegotiatedFormat, isNull);
      },
    );
  });

  group('uvcLibuvc path (M3)', () {
    final libuvcDevice = VideoDevice(
      id: 'usb:uvc:1002',
      kind: VideoDeviceKind.uvcLibuvc,
      name: 'UGREEN HDMI Capture',
      vendorId: 0x3188,
      productId: 0x1000,
    );
    final usbAudio = AudioDevice(
      id: 'audio:usb',
      kind: AudioDeviceKind.usbAudio,
      name: 'USB audio',
    );

    test(
      'goLive with uvcLibuvc follows USB audio, forces landscape, emits videoSource=uvcLibuvc, and exposes MJPEG negotiatedFormat',
      () async {
        final List<Map<String, String>> stateChangeAttrs =
            <Map<String, String>>[];
        GazerTelemetry.init(
          const TelemetryConfig(
            endpoint: 'http://127.0.0.1:4318',
            protocol: 'http/json',
            headers: <String, String>{},
            serviceName: 'gazer-test',
            serviceVersion: '0.0.0',
            deploymentEnvironment: 'test',
          ),
          client: MockClient((http.Request request) async {
            if (request.url.path == '/v1/metrics') {
              final Map<String, dynamic> decoded =
                  jsonDecode(request.body) as Map<String, dynamic>;
              for (final dynamic rm in decoded['resourceMetrics'] as List) {
                for (final dynamic sm
                    in (rm as Map<String, dynamic>)['scopeMetrics'] as List) {
                  for (final dynamic metric
                      in (sm as Map<String, dynamic>)['metrics'] as List) {
                    final Map<String, dynamic> m =
                        metric as Map<String, dynamic>;
                    if (m['name'] == 'gazer.pipeline.state_change') {
                      final Map<String, dynamic> sum =
                          m['sum'] as Map<String, dynamic>;
                      for (final dynamic dp in sum['dataPoints'] as List) {
                        final Map<String, String> attrs = <String, String>{};
                        for (final dynamic a
                            in (dp as Map<String, dynamic>)['attributes']
                                as List) {
                          final Map<String, dynamic> attr =
                              a as Map<String, dynamic>;
                          final Map<String, dynamic> val =
                              attr['value'] as Map<String, dynamic>;
                          attrs[attr['key'] as String] =
                              val['stringValue'] as String;
                        }
                        stateChangeAttrs.add(attrs);
                      }
                    }
                  }
                }
              }
            }
            return http.Response('', 200);
          }),
        );

        host.prepareResult = PrepareResult(
          ok: true,
          negotiatedWidth: 1280,
          negotiatedHeight: 720,
          negotiatedFps: 30,
          negotiatedFormat: 'MJPEG',
        );
        final formats = <PrepareResult?>[];
        final sub = controller.negotiatedFormat.listen(formats.add);

        await controller.goLive(
          settingsWith().copyWith(audio: AudioSourceChoice.auto),
          devices: [libuvcDevice],
          videoDeviceId: 'usb:uvc:1002',
          flags: flagsWith(),
          orientation: OutputOrientation.portrait,
          audioDevices: [usbAudio],
        );
        await Future<void>.delayed(Duration.zero);

        expect(host.prepareCalls.single.videoDeviceId, 'usb:uvc:1002');
        expect(host.prepareCalls.single.audioDeviceId, 'audio:usb');
        expect(
          host.prepareCalls.single.orientation,
          OutputOrientation.landscape,
        );
        expect(controller.currentNegotiatedFormat?.negotiatedFormat, 'MJPEG');
        expect(controller.currentNegotiatedFormat?.negotiatedWidth, 1280);
        expect(controller.currentNegotiatedFormat?.negotiatedHeight, 720);
        expect(controller.currentNegotiatedFormat?.negotiatedFps, 30);
        expect(formats, hasLength(1));
        expect(formats.single?.negotiatedFormat, 'MJPEG');

        await controller.stop();
        await GazerTelemetry.flush();
        await sub.cancel();

        final preparingEvent = stateChangeAttrs.firstWhere(
          (a) => a['to'] == 'PreparingState',
        );
        expect(preparingEvent['videoSource'], 'uvcLibuvc');
        expect(controller.currentNegotiatedFormat, isNull);
      },
    );

    test(
      'goLive with uvcLibuvc falls back to audio:mic when USB audio is absent',
      () async {
        await controller.goLive(
          settingsWith().copyWith(audio: AudioSourceChoice.auto),
          devices: [libuvcDevice],
          videoDeviceId: 'usb:uvc:1002',
          flags: flagsWith(),
        );

        expect(host.prepareCalls.single.audioDeviceId, 'audio:mic');
      },
    );
  });

  group('UVC + device camera PiP + mic composition', () {
    final uvcCamera2Device = VideoDevice(
      id: 'camera:uvc:2',
      kind: VideoDeviceKind.uvcCamera2,
      name: 'HDMI Capture Card',
    );
    final uvcLibuvcDevice = VideoDevice(
      id: 'usb:uvc:1002',
      kind: VideoDeviceKind.uvcLibuvc,
      name: 'UGREEN HDMI Capture',
      vendorId: 0x3188,
      productId: 0x1000,
    );
    final usbAudio = AudioDevice(
      id: 'audio:usb',
      kind: AudioDeviceKind.usbAudio,
      name: 'USB audio',
    );

    test(
      'UVC + pipVideoDeviceId=camera:front + AudioSourceChoice.mic forwards PiP and device mic',
      () async {
        await controller.goLive(
          settingsWith().copyWith(audio: AudioSourceChoice.mic),
          devices: [backCamera, uvcCamera2Device],
          videoDeviceId: 'camera:uvc:2',
          flags: flagsWith(),
          audioDevices: [usbAudio],
          pipVideoDeviceId: 'camera:front',
        );

        final cfg = host.prepareCalls.single;
        expect(cfg.videoDeviceId, 'camera:uvc:2');
        expect(cfg.pipVideoDeviceId, 'camera:front');
        expect(cfg.audioDeviceId, 'audio:mic');
      },
    );

    test(
      'UVC (uvcLibuvc) + pipVideoDeviceId=camera:back forwards camera:back PiP',
      () async {
        await controller.goLive(
          settingsWith().copyWith(audio: AudioSourceChoice.mic),
          devices: [backCamera, uvcLibuvcDevice],
          videoDeviceId: 'usb:uvc:1002',
          flags: flagsWith(),
          audioDevices: [usbAudio],
          pipVideoDeviceId: 'camera:back',
        );

        final cfg = host.prepareCalls.single;
        expect(cfg.videoDeviceId, 'usb:uvc:1002');
        expect(cfg.pipVideoDeviceId, 'camera:back');
        expect(cfg.audioDeviceId, 'audio:mic');
      },
    );

    test(
      'built-in phone camera strips pipVideoDeviceId to null so camera stays full screen',
      () async {
        await controller.goLive(
          settingsWith(),
          devices: [backCamera, uvcCamera2Device],
          videoDeviceId: 'camera:back',
          flags: flagsWith(),
          pipVideoDeviceId: 'camera:front',
        );

        expect(host.prepareCalls.single.pipVideoDeviceId, isNull);
      },
    );

    test(
      'invalid pipVideoDeviceId is stripped to null even when UVC is selected',
      () async {
        for (final badPip in <String>[
          'camera:uvc:2',
          'camera:front,camera:back',
          'unknown',
          '',
        ]) {
          await controller.goLive(
            settingsWith(),
            devices: [uvcCamera2Device],
            videoDeviceId: 'camera:uvc:2',
            flags: flagsWith(),
            pipVideoDeviceId: badPip,
          );
          expect(
            host.prepareCalls.last.pipVideoDeviceId,
            isNull,
            reason: 'badPip=$badPip',
          );
          await controller.stop();
        }
      },
    );
  });
}
