import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/config/flag_keys.dart';
import 'package:gazer/models/gazer_settings.dart';
import 'package:gazer/models/license_state.dart';
import 'package:gazer/models/pipeline_state.dart';
import 'package:gazer/models/quality.dart';
import 'package:gazer/models/stream_stats.dart';
import 'package:gazer/models/stream_target_settings.dart';
import 'package:gazer/pigeon/pipeline.g.dart';
import 'package:gazer/providers/devices_provider.dart';
import 'package:gazer/providers/pipeline_provider.dart';
import 'package:gazer/services/feature_flags.dart';
import 'package:gazer/services/native_event_bridge.dart';
import 'package:gazer/services/pipeline_controller.dart';
import 'package:gazer/services/reconnect_policy.dart';
import 'package:gazer/telemetry/gazer_telemetry.dart';

import '../helpers/fake_host_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(GazerTelemetry.resetForTest);

  test(
    'pipelineControllerProvider wires the shared nativeEventBridgeProvider without disposing it prematurely',
    () async {
      final host = FakeGazerHostApi();
      final container = ProviderContainer(
        overrides: [
          gazerHostApiProvider.overrideWithValue(host),
          nativeEventBridgeProvider.overrideWithValue(host.bridge),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(pipelineControllerProvider);
      await host.emitState(NativePipelineState.preparing);

      expect(controller.current, const PreparingState());
    },
  );

  test(
    'pipelineStateProvider emits the controller current state, then follows its stream',
    () async {
      final host = FakeGazerHostApi();
      final bridge = NativeEventBridge();
      final controller = PipelineController(
        host: host,
        events: bridge,
        policy: ReconnectPolicy(),
      );
      final container = ProviderContainer(
        overrides: [
          gazerHostApiProvider.overrideWithValue(host),
          pipelineControllerProvider.overrideWithValue(controller),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(controller.dispose);
      addTearDown(bridge.dispose);

      final seen = <PipelineState>[];
      final sub = container.listen(
        pipelineStateProvider,
        (previous, next) => next.whenData(seen.add),
        fireImmediately: true,
      );
      await Future<void>.delayed(Duration.zero);

      bridge.onStateChanged(StateEvent(state: NativePipelineState.preparing));
      await Future<void>.delayed(Duration.zero);

      expect(seen.first, const IdleState());
      expect(seen.last, const PreparingState());
      sub.close();
    },
  );

  test(
    'streamStatsProvider emits the zero snapshot, then follows the controller\'s aggregated stats',
    () async {
      final host = FakeGazerHostApi();
      final bridge = NativeEventBridge();
      final controller = PipelineController(
        host: host,
        events: bridge,
        policy: ReconnectPolicy(),
      );
      final container = ProviderContainer(
        overrides: [
          gazerHostApiProvider.overrideWithValue(host),
          pipelineControllerProvider.overrideWithValue(controller),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(controller.dispose);
      addTearDown(bridge.dispose);

      final seen = <StreamStats>[];
      final sub = container.listen(
        streamStatsProvider,
        (previous, next) => next.whenData(seen.add),
        fireImmediately: true,
      );
      await Future<void>.delayed(Duration.zero);

      bridge.onStats(
        StatsSample(
          bitrateKbps: 2500,
          fps: 30,
          droppedVideoFrames: 2,
          sentBytes: 123456,
          congestionPercent: 5,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(seen.first, StreamStats.zero());
      expect(
        seen.last,
        StreamStats.zero().copyWith(
          currentBitrateKbps: 2500,
          averageBitrateKbps: 2500,
          fps: 30,
          droppedFrames: 2,
          sentBytes: 123456,
          congestionPercent: 5,
        ),
      );
      sub.close();
    },
  );

  test(
    'negotiatedFormatProvider emits the current negotiated format, follows prepare updates, and clears on stop',
    () async {
      final host = FakeGazerHostApi()
        ..prepareResult = PrepareResult(
          ok: true,
          negotiatedWidth: 1280,
          negotiatedHeight: 720,
          negotiatedFps: 30,
          negotiatedFormat: 'H264/AAC',
        );
      final bridge = NativeEventBridge();
      final controller = PipelineController(
        host: host,
        events: bridge,
        policy: ReconnectPolicy(),
      );
      final container = ProviderContainer(
        overrides: [
          gazerHostApiProvider.overrideWithValue(host),
          pipelineControllerProvider.overrideWithValue(controller),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(controller.dispose);
      addTearDown(bridge.dispose);

      final seen = <PrepareResult?>[];
      final sub = container.listen(
        negotiatedFormatProvider,
        (previous, next) => next.whenData(seen.add),
        fireImmediately: true,
      );
      await Future<void>.delayed(Duration.zero);

      expect(seen, [isNull]);

      final backCamera = VideoDevice(
        id: 'camera:back',
        kind: VideoDeviceKind.backCamera,
        name: 'Back Camera',
      );
      await controller.goLive(
        GazerSettings(
          target: const StreamTargetSettings(
            url: 'rtmp://ingest-a.example.com/live',
            streamKey: 'demo-key-0001',
          ),
          quality: QualitySettings.defaults(),
          audio: AudioSourceChoice.auto,
          forceLibuvc: false,
          debugLogs: false,
        ),
        devices: [backCamera],
        videoDeviceId: 'camera:back',
        flags: FeatureFlags(
          LicenseState(
            status: LicenseStatus.valid,
            flags: const {
              FlagKeys.cameraStream: true,
              FlagKeys.adaptiveBitrate: true,
              FlagKeys.rtmpAuth: true,
              FlagKeys.uvcCapture: true,
            },
            lastFetched: DateTime.utc(2026, 9, 14),
            deviceId: 'device-abc',
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(seen.last?.negotiatedWidth, 1280);
      expect(seen.last?.negotiatedHeight, 720);
      expect(seen.last?.negotiatedFps, 30);

      await controller.stop();
      await Future<void>.delayed(Duration.zero);

      expect(seen.last, isNull);
      sub.close();
    },
  );
}
