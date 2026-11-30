import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/pipeline_state.dart';
import '../models/stream_stats.dart';
import '../pigeon/pipeline.g.dart';
import '../services/native_event_bridge.dart';
import '../services/permission_gate.dart';
import '../services/pipeline_controller.dart';
import '../services/reconnect_policy.dart';
import 'devices_provider.dart';

/// Owns the [PipelineController] for the app's lifetime; overridden in
/// provider/widget tests with a controller wired to `FakeGazerHostApi`.
///
/// The real controller is built on [gazerHostApiProvider]'s [GazerHostApi]
/// (the Pigeon default messenger) and the shared [nativeEventBridgeProvider].
/// The bridge is registered with [GazerFlutterApi.setUp] so Kotlin -> Dart
/// pushes on the real platform channel actually reach it — constructing a
/// `NativeEventBridge` alone does not wire it to anything. The `setUp`
/// registration and controller are torn down on [Ref.onDispose]; disposing the
/// shared bridge itself is owned by [nativeEventBridgeProvider].
final pipelineControllerProvider = Provider<PipelineController>((ref) {
  final NativeEventBridge events = ref.watch(nativeEventBridgeProvider);
  GazerFlutterApi.setUp(events);
  final controller = PipelineController(
    host: ref.watch(gazerHostApiProvider),
    events: events,
    policy: ReconnectPolicy(),
  );
  ref.onDispose(() {
    GazerFlutterApi.setUp(null);
    controller.dispose();
  });
  return controller;
});

/// Live [PipelineState] stream, seeded with the controller's current
/// value so a new subscriber never waits for the next native event to
/// render — `PipelineController.state` alone does not replay past events.
final pipelineStateProvider = StreamProvider.autoDispose<PipelineState>((
  ref,
) async* {
  final controller = ref.watch(pipelineControllerProvider);
  yield controller.current;
  yield* controller.state;
});

/// Live [StreamStats] stream, seeded with the zero snapshot the same way
/// [pipelineStateProvider] is seeded with the controller's current state.
final streamStatsProvider = StreamProvider.autoDispose<StreamStats>((
  ref,
) async* {
  final controller = ref.watch(pipelineControllerProvider);
  yield StreamStats.zero();
  yield* controller.stats;
});

/// Live [PrepareResult] negotiated-format stream, seeded with the
/// controller's current value the same way [pipelineStateProvider] and
/// [streamStatsProvider] are seeded.
final negotiatedFormatProvider = StreamProvider.autoDispose<PrepareResult?>((
  ref,
) async* {
  final controller = ref.watch(pipelineControllerProvider);
  yield controller.currentNegotiatedFormat;
  yield* controller.negotiatedFormat;
});

/// The [PermissionGate] HomeScreen's Go Live handler consults before ever
/// calling [PipelineController.goLive]; overridden with a fake in widget
/// tests so no real `permission_handler` platform channel is ever hit.
final permissionGateProvider = Provider<PermissionGate>(
  (ref) => PermissionHandlerGate(),
);
