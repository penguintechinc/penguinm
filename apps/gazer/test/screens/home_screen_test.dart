import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` (the type `ProviderScope.overrides` needs) is not part of
// flutter_riverpod 3.4.3's main barrel export — it moved to `misc.dart` in
// this pin, so it must be imported explicitly (see helpers/pump_app.dart).
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/models/gazer_settings.dart';
import 'package:gazer/models/license_state.dart';
import 'package:gazer/models/stream_target_settings.dart';
import 'package:gazer/models/streaming_destination.dart';
import 'package:gazer/pigeon/pipeline.g.dart';
import 'package:gazer/providers/connectivity_provider.dart';
import 'package:gazer/providers/devices_provider.dart';
import 'package:gazer/providers/license_provider.dart';
import 'package:gazer/providers/pipeline_provider.dart';
import 'package:gazer/providers/settings_provider.dart';
import 'package:gazer/providers/telemetry_provider.dart';
import 'package:gazer/providers/update_provider.dart';
import 'package:gazer/providers/waddles_provider.dart';
import 'package:gazer/services/permission_gate.dart';
import 'package:gazer/services/pipeline_controller.dart';
import 'package:gazer/services/reconnect_policy.dart';
import 'package:gazer/services/waddles_client.dart';
import 'package:gazer/services/waddles_session_store.dart';
import 'package:gazer/telemetry/telemetry_config.dart';
import 'package:http/http.dart' as http;

import '../helpers/fake_host_api.dart';
import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

void main() {
  late FakeGazerHostApi hostApi;
  late FakeSettingsRepository settingsRepo;

  LicenseState license({
    required bool flagsSet,
    bool waddlesLogin = false,
    bool preview = false,
  }) => LicenseState(
    status: LicenseStatus.valid,
    flags: <String, bool>{
      'waddlebot.gazer.camera-stream': flagsSet,
      'waddlebot.gazer.uvc-capture': flagsSet,
      'waddlebot.gazer.adaptive-bitrate': flagsSet,
      'waddlebot.gazer.rtmp-auth': flagsSet,
      'waddlebot.gazer.waddles-login': waddlesLogin,
      'waddlebot.gazer.preview': preview,
    },
    lastFetched: flagsSet ? DateTime.utc(2026, 9, 7) : null,
    deviceId: 'test-device',
  );

  setUp(() {
    hostApi = FakeGazerHostApi()
      ..videoDevices = <VideoDevice>[
        VideoDevice(
          id: 'camera:back',
          kind: VideoDeviceKind.backCamera,
          name: 'Back Camera',
        ),
        VideoDevice(
          id: 'camera:front',
          kind: VideoDeviceKind.frontCamera,
          name: 'Front Camera',
        ),
      ];
    settingsRepo = FakeSettingsRepository(
      GazerSettings.defaults().copyWith(
        target: const StreamTargetSettings(
          url: 'rtmp://example.com/live/mystream',
        ),
      ),
    );
  });

  List<Override> overrides({
    required LicenseState license,
    PermissionGate? permissionGate,
    WaddlesSessionStore? waddlesStore,
    WaddlesClient? waddlesClient,
  }) => <Override>[
    settingsRepositoryProvider.overrideWithValue(settingsRepo),
    gazerHostApiProvider.overrideWithValue(hostApi),
    if (waddlesStore != null)
      waddlesSessionStoreProvider.overrideWithValue(waddlesStore),
    if (waddlesClient != null)
      waddlesClientProvider.overrideWithValue(waddlesClient),
    // Wires hostApi.bridge into the controller under test so
    // hostApi.emitState(...) below actually reaches pipelineStateProvider
    // — see Task 11's FakeGazerHostApi doc (overriding gazerHostApiProvider
    // alone does not connect the two).
    pipelineControllerProvider.overrideWithValue(
      PipelineController(
        host: hostApi,
        events: hostApi.bridge,
        policy: ReconnectPolicy(),
      ),
    ),
    nativeEventBridgeProvider.overrideWithValue(hostApi.bridge),
    licenseClientProvider.overrideWith(
      (Ref ref) async => FakeLicenseClient(license),
    ),
    isOnlineProvider.overrideWith((Ref ref) => Stream<bool>.value(true)),
    updateCheckerProvider.overrideWith(
      (Ref ref) async => FakeUpdateChecker(null),
    ),
    permissionGateProvider.overrideWithValue(
      permissionGate ?? FakePermissionGate(),
    ),
    telemetryConfigProvider.overrideWith(
      (Ref ref) async => const TelemetryConfig(
        endpoint: '',
        protocol: 'http/json',
        headers: <String, String>{},
        serviceName: 'gazer',
        serviceVersion: '0.0.0',
        deploymentEnvironment: 'test',
      ),
    ),
  ];

  testWidgets('source picker lists the fake devices', (
    WidgetTester tester,
  ) async {
    await pumpGazerApp(
      tester,
      overrides: overrides(license: license(flagsSet: true)),
    );
    expect(find.text('Back camera'), findsOneWidget);
    expect(find.text('Front camera'), findsOneWidget);
  });

  testWidgets('Go Live is disabled when flags have not been fetched', (
    WidgetTester tester,
  ) async {
    await pumpGazerApp(
      tester,
      overrides: overrides(license: LicenseState.initial('test-device')),
    );
    final FilledButton button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Go Live'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('Go Live is enabled once settings and flags are valid', (
    WidgetTester tester,
  ) async {
    await pumpGazerApp(
      tester,
      overrides: overrides(license: license(flagsSet: true)),
    );
    final FilledButton button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Go Live'),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets(
    'tapping Go Live calls prepare then start with the effective URL',
    (WidgetTester tester) async {
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
      await tester.pumpAndSettle();
      expect(hostApi.prepareCalls, hasLength(1));
      expect(hostApi.startCalls, hasLength(1));
      expect(hostApi.startCalls.single.url, 'rtmp://example.com/live/mystream');
    },
  );

  testWidgets('Stop appears while streaming', (WidgetTester tester) async {
    await pumpGazerApp(
      tester,
      overrides: overrides(license: license(flagsSet: true)),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
    await tester.pumpAndSettle();
    // `emitState` awaits a real Future.delayed internally; testWidgets runs
    // inside a FakeAsync zone where a bare await never elapses on its own,
    // so real async work must run via `runAsync` (see fake_host_api.dart's
    // emitState doc — it targets both plain `test()` bodies, which run in a
    // real zone already, and `testWidgets`, which does not).
    await tester.runAsync(
      () => hostApi.emitState(NativePipelineState.streaming),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Stop'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Go Live'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Stop'));
    await tester.pumpAndSettle();
    expect(hostApi.stopCallCount, 1);
  });

  testWidgets(
    'a retryable error enters ReconnectingState; Stop cancels back to Idle',
    (WidgetTester tester) async {
      // Pinned to phone width: Flutter's default test viewport (800dp) is
      // >=600dp, which would otherwise trigger HomeScreen's two-pane tablet
      // layout (Task 16) and render the "Reconnecting" label twice — once
      // in the StatusChip, once in StatusPanel's persistent side pane —
      // making the single-match assertion below ambiguous. Pre-existing
      // gap from Task 16, surfaced and fixed here since this file is
      // already in scope for Task 22.
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
        size: const Size(390, 844),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
      await tester.pumpAndSettle();
      // rtmpConnectFailed is retryable (reconnect_policy.dart's shouldRetry
      // table), so the controller emits a transient ReconnectingState and
      // schedules a retry after ReconnectPolicy's backoff delay. A single
      // `pump()` — not `pumpAndSettle()` — rebuilds the tree from that
      // synchronous state push without elapsing the fake clock far enough
      // to fire the pending retry timer, so the assertions below observe
      // ReconnectingState itself rather than whatever it retries into.
      await tester.runAsync(
        () => hostApi.emitState(
          NativePipelineState.error,
          error: GazerErrorCode.rtmpConnectFailed,
        ),
      );
      // Several zero-duration pumps (never advancing the fake clock) drain
      // every microtask hop between the bridge event and the rebuilt
      // widget tree: NativeEventBridge -> PipelineController._emit ->
      // pipelineStateProvider's `async*` forwarding -> Riverpod's
      // AsyncValue notification -> ConsumerState.markNeedsBuild.
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.widgetWithText(FilledButton, 'Stop'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Go Live'), findsNothing);
      expect(find.text('Reconnecting'), findsOneWidget);
      final Chip chip = tester.widget<Chip>(find.byType(Chip));
      expect(chip.backgroundColor, Colors.orange);

      // Stop sets the controller's `_cancelled` flag synchronously, so the
      // pending retry (whose timer this settle does elapse) sees it and
      // no-ops instead of re-emitting Connecting — see
      // PipelineController._retryAfter.
      await tester.tap(find.widgetWithText(FilledButton, 'Stop'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Go Live'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Stop'), findsNothing);
      expect(find.text('Idle'), findsOneWidget);

      // `pumpAndSettle` only drains scheduled frames, not timers — Stop
      // produces no further frame once Idle renders, so the ~1s retry
      // timer from the earlier reconnect attempt is still pending. Elapse
      // the fake clock past it so it fires (a no-op, since `_cancelled` is
      // now true) before teardown; otherwise flutter_test's end-of-test
      // invariant check flags it as a leaked pending Timer.
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('selecting a different source is used by the next Go Live', (
    WidgetTester tester,
  ) async {
    await pumpGazerApp(
      tester,
      overrides: overrides(license: license(flagsSet: true)),
    );
    await tester.tap(find.text('Front camera'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
    await tester.pumpAndSettle();
    expect(hostApi.prepareCalls.single.videoDeviceId, 'camera:front');
  });

  testWidgets('re-entrant Go Live taps show a SnackBar and only prepare once', (
    WidgetTester tester,
  ) async {
    await pumpGazerApp(
      tester,
      overrides: overrides(license: license(flagsSet: true)),
    );
    // `tester.tap` alone never rebuilds the tree, so tapping twice with no
    // intervening pump fires the same still-enabled "Go Live" button's
    // onPressed a second time while the first call's `goLive()` is
    // suspended at its first await (inside `_host.prepare`) — a
    // deterministic (not flaky) race against PipelineController's
    // `_goingLive` re-entrancy guard, which throws StateError.
    await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
    await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
    await tester.pumpAndSettle();
    expect(hostApi.prepareCalls, hasLength(1));
    expect(
      find.text('Could not start the stream. Please try again.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a selected device that vanished before Go Live shows a SnackBar',
    (WidgetTester tester) async {
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
      );
      // The selection settles to 'camera:back' during the first build and
      // is never cleared by HomeScreen if the device list later changes
      // (M1 has no hot-plug refresh) — `canGoLive`'s `_selectedDeviceId !=
      // null` check does not re-verify the id is still in `devices`, so
      // this is exactly the gap PipelineController.goLive's own
      // `devices.any(...)` check (surfaced here as ArgumentError) defends.
      final BuildContext context = tester.element(find.byType(Scaffold));
      hostApi.videoDevices = <VideoDevice>[];
      ProviderScope.containerOf(
        context,
        listen: false,
      ).refresh(videoDevicesProvider);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
      await tester.pumpAndSettle();
      expect(hostApi.prepareCalls, isEmpty);
      expect(
        find.text('Could not start the stream. Please try again.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('error state shows the localized message and action text', (
    WidgetTester tester,
  ) async {
    await pumpGazerApp(
      tester,
      overrides: overrides(license: license(flagsSet: true)),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
    await tester.pumpAndSettle();
    // cameraUnavailable is not in ReconnectPolicy's retryable set, so the
    // controller emits ErrorState directly instead of a transient
    // ReconnectingState — see reconnect_policy.dart's shouldRetry table.
    await tester.runAsync(
      () => hostApi.emitState(
        NativePipelineState.error,
        error: GazerErrorCode.cameraUnavailable,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('The camera is unavailable.'), findsOneWidget);
    expect(
      find.text('Check camera permission in system settings.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'denied permission shows a SnackBar with a retry action, and does not prepare',
    (WidgetTester tester) async {
      final gate = FakePermissionGate(PermissionOutcome.denied);
      await pumpGazerApp(
        tester,
        overrides: overrides(
          license: license(flagsSet: true),
          permissionGate: gate,
        ),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
      await tester.pumpAndSettle();
      expect(
        find.text('Camera and microphone permission are needed to go live.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(hostApi.prepareCalls, isEmpty);
    },
  );

  testWidgets(
    'permanentlyDenied permission shows a dialog with an Open settings button, and does not prepare',
    (WidgetTester tester) async {
      final gate = FakePermissionGate(PermissionOutcome.permanentlyDenied);
      await pumpGazerApp(
        tester,
        overrides: overrides(
          license: license(flagsSet: true),
          permissionGate: gate,
        ),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
      await tester.pumpAndSettle();
      expect(
        find.text('Camera or microphone permission was permanently denied.'),
        findsOneWidget,
      );
      expect(find.text('Open settings'), findsOneWidget);
      expect(hostApi.prepareCalls, isEmpty);
    },
  );

  testWidgets('granted permission proceeds to call prepare', (
    WidgetTester tester,
  ) async {
    final gate = FakePermissionGate(PermissionOutcome.granted);
    await pumpGazerApp(
      tester,
      overrides: overrides(
        license: license(flagsSet: true),
        permissionGate: gate,
      ),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
    await tester.pumpAndSettle();
    expect(gate.callCount, 1);
    expect(hostApi.prepareCalls, hasLength(1));
  });

  testWidgets(
    'the permanently-denied dialog can be dismissed without opening settings',
    (WidgetTester tester) async {
      await pumpGazerApp(
        tester,
        overrides: overrides(
          license: license(flagsSet: true),
          permissionGate: FakePermissionGate(
            PermissionOutcome.permanentlyDenied,
          ),
        ),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
      await tester.pumpAndSettle();
      // The dialog previously relied on the barrier/back gesture alone.
      expect(
        find.byKey(const Key('permissionDialogDismissButton')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('permissionDialogDismissButton')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    },
  );

  testWidgets('the settings gear is announced once, not twice', (
    WidgetTester tester,
  ) async {
    await pumpGazerApp(
      tester,
      overrides: overrides(license: license(flagsSet: true)),
    );
    // The IconButton's own `tooltip` already carries the accessible name.
    final Semantics wrapper = tester.widget<Semantics>(
      find
          .ancestor(
            of: find.byKey(const Key('settingsGearButton')),
            matching: find.byType(Semantics),
          )
          .first,
    );
    expect(wrapper.excludeSemantics, isTrue);
  });

  group('orientation', () {
    testWidgets('portrait viewport goes live with portrait output', (
      WidgetTester tester,
    ) async {
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
        size: const Size(390, 844),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
      await tester.pumpAndSettle();
      expect(
        hostApi.prepareCalls.single.orientation,
        OutputOrientation.portrait,
      );
    });

    testWidgets('landscape viewport goes live with landscape output', (
      WidgetTester tester,
    ) async {
      // Only the controller-level mapping was covered before; HomeScreen's
      // own MediaQuery.orientationOf -> OutputOrientation wiring was not.
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
        size: const Size(844, 390),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
      await tester.pumpAndSettle();
      expect(
        hostApi.prepareCalls.single.orientation,
        OutputOrientation.landscape,
      );
    });
  });

  testWidgets('the source picker selection is what Go Live and the status '
      'panel both read', (WidgetTester tester) async {
    await pumpGazerApp(
      tester,
      overrides: overrides(license: license(flagsSet: true)),
      size: const Size(1280, 800),
    );
    // Tablet width renders the persistent status pane, so one tap has to
    // move both the prepare call and the panel's camera row.
    await tester.tap(find.text('Front camera'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
    await tester.pumpAndSettle();
    expect(hostApi.prepareCalls.single.videoDeviceId, 'camera:front');
    expect(find.text('On (Front Camera)'), findsOneWidget);
  });

  testWidgets('source picker hides a UVC device when uvc-capture flag is off', (
    WidgetTester tester,
  ) async {
    hostApi.videoDevices = <VideoDevice>[
      VideoDevice(
        id: 'camera:back',
        kind: VideoDeviceKind.backCamera,
        name: 'Back Camera',
      ),
      VideoDevice(
        id: 'camera:uvc:2',
        kind: VideoDeviceKind.uvcCamera2,
        name: 'USB capture card',
      ),
    ];
    await pumpGazerApp(
      tester,
      overrides: overrides(
        license: LicenseState(
          status: LicenseStatus.valid,
          flags: const <String, bool>{
            'waddlebot.gazer.camera-stream': true,
            'waddlebot.gazer.uvc-capture': false,
            'waddlebot.gazer.adaptive-bitrate': true,
            'waddlebot.gazer.rtmp-auth': true,
          },
          lastFetched: DateTime.utc(2026, 9, 14),
          deviceId: 'test-device',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('USB capture card'), findsNothing);
  });

  testWidgets('source picker shows a UVC device when uvc-capture flag is on', (
    WidgetTester tester,
  ) async {
    hostApi.videoDevices = <VideoDevice>[
      VideoDevice(
        id: 'camera:back',
        kind: VideoDeviceKind.backCamera,
        name: 'Back Camera',
      ),
      VideoDevice(
        id: 'camera:uvc:2',
        kind: VideoDeviceKind.uvcCamera2,
        name: 'USB capture card',
      ),
    ];
    await pumpGazerApp(
      tester,
      overrides: overrides(license: license(flagsSet: true)),
    );
    await tester.pumpAndSettle();

    expect(find.text('USB capture card'), findsOneWidget);
  });

  testWidgets(
    'Go Live with a UVC device selected requests USB permission and proceeds when granted',
    (WidgetTester tester) async {
      hostApi.videoDevices = <VideoDevice>[
        VideoDevice(
          id: 'camera:uvc:2',
          kind: VideoDeviceKind.uvcCamera2,
          name: 'USB capture card',
        ),
      ];
      hostApi.requestUsbPermissionResult = true;
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('USB capture card'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goLiveButton')));
      await tester.pumpAndSettle();

      expect(hostApi.calls, contains('requestUsbPermission(camera:uvc:2)'));
      expect(hostApi.prepareCalls, isNotEmpty);
    },
  );

  testWidgets(
    'Go Live with a UVC device selected shows a retry SnackBar when USB permission is denied, and Retry re-prompts',
    (WidgetTester tester) async {
      hostApi.videoDevices = <VideoDevice>[
        VideoDevice(
          id: 'camera:uvc:2',
          kind: VideoDeviceKind.uvcCamera2,
          name: 'USB capture card',
        ),
      ];
      hostApi.requestUsbPermissionResult = false;
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('USB capture card'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goLiveButton')));
      await tester.pumpAndSettle();

      expect(hostApi.prepareCalls, isEmpty);
      expect(find.text('USB permission was denied.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      hostApi.requestUsbPermissionResult = true;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(
        hostApi.calls
            .where((String c) => c == 'requestUsbPermission(camera:uvc:2)')
            .length,
        2,
      );
      expect(hostApi.prepareCalls, hasLength(1));
    },
  );

  testWidgets(
    'Go Live with a UVC device selected forces landscape orientation regardless of device orientation',
    (WidgetTester tester) async {
      hostApi.videoDevices = <VideoDevice>[
        VideoDevice(
          id: 'camera:uvc:2',
          kind: VideoDeviceKind.uvcCamera2,
          name: 'USB capture card',
        ),
      ];
      hostApi.requestUsbPermissionResult = true;
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
        size: const Size(800, 1600),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('USB capture card'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goLiveButton')));
      await tester.pumpAndSettle();

      expect(
        hostApi.prepareCalls.single.orientation,
        OutputOrientation.landscape,
      );
    },
  );

  testWidgets(
    'Go Live forwards audioDevicesProvider so UVC auto audio selects audio:usb',
    (WidgetTester tester) async {
      hostApi
        ..videoDevices = <VideoDevice>[
          VideoDevice(
            id: 'camera:uvc:2',
            kind: VideoDeviceKind.uvcCamera2,
            name: 'USB capture card',
          ),
        ]
        ..audioDevices = <AudioDevice>[
          AudioDevice(
            id: 'audio:usb',
            kind: AudioDeviceKind.usbAudio,
            name: 'USB audio',
          ),
        ]
        ..requestUsbPermissionResult = true;
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('USB capture card'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goLiveButton')));
      await tester.pumpAndSettle();

      expect(hostApi.prepareCalls.single.audioDeviceId, 'audio:usb');
    },
  );

  testWidgets(
    'hot-plugged UVC device appears in source picker when uvc-capture flag is on',
    (WidgetTester tester) async {
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
      );
      await tester.pumpAndSettle();
      expect(find.text('USB capture card'), findsNothing);

      final VideoDevice uvcDevice = VideoDevice(
        id: 'camera:uvc:2',
        kind: VideoDeviceKind.uvcCamera2,
        name: 'USB capture card',
      );
      hostApi.videoDevices = <VideoDevice>[...hostApi.videoDevices, uvcDevice];
      await tester.runAsync(() => hostApi.emitUsbAttached(uvcDevice));
      await tester.pumpAndSettle();

      expect(find.text('USB capture card'), findsOneWidget);
    },
  );

  testWidgets(
    'source picker hides a libuvc device when uvc-capture flag is off',
    (WidgetTester tester) async {
      hostApi.videoDevices = <VideoDevice>[
        VideoDevice(
          id: 'camera:back',
          kind: VideoDeviceKind.backCamera,
          name: 'Back Camera',
        ),
        VideoDevice(
          id: 'usb:uvc:42',
          kind: VideoDeviceKind.uvcLibuvc,
          name: 'UGREEN HDMI',
          vendorId: 0x534d,
          productId: 0x2109,
        ),
      ];
      await pumpGazerApp(
        tester,
        overrides: overrides(
          license: LicenseState(
            status: LicenseStatus.valid,
            flags: const <String, bool>{
              'waddlebot.gazer.camera-stream': true,
              'waddlebot.gazer.uvc-capture': false,
              'waddlebot.gazer.adaptive-bitrate': true,
              'waddlebot.gazer.rtmp-auth': true,
            },
            lastFetched: DateTime.utc(2026, 9, 14),
            deviceId: 'test-device',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('UGREEN HDMI'), findsNothing);
    },
  );

  testWidgets(
    'Go Live with a libuvc device requests USB permission, forces landscape, and forwards USB audio',
    (WidgetTester tester) async {
      hostApi
        ..videoDevices = <VideoDevice>[
          VideoDevice(
            id: 'usb:uvc:42',
            kind: VideoDeviceKind.uvcLibuvc,
            name: 'UGREEN HDMI',
            vendorId: 0x534d,
            productId: 0x2109,
          ),
        ]
        ..audioDevices = <AudioDevice>[
          AudioDevice(
            id: 'audio:usb',
            kind: AudioDeviceKind.usbAudio,
            name: 'USB audio',
          ),
        ]
        ..requestUsbPermissionResult = true;
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
        size: const Size(800, 1600),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('UGREEN HDMI'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goLiveButton')));
      await tester.pumpAndSettle();

      expect(hostApi.calls, contains('requestUsbPermission(usb:uvc:42)'));
      expect(hostApi.prepareCalls, hasLength(1));
      expect(hostApi.prepareCalls.single.videoDeviceId, 'usb:uvc:42');
      expect(
        hostApi.prepareCalls.single.orientation,
        OutputOrientation.landscape,
      );
      expect(hostApi.prepareCalls.single.audioDeviceId, 'audio:usb');
    },
  );

  testWidgets(
    'Go Live with a libuvc device shows a retry SnackBar when USB permission is denied, and Retry re-prompts',
    (WidgetTester tester) async {
      hostApi.videoDevices = <VideoDevice>[
        VideoDevice(
          id: 'usb:uvc:42',
          kind: VideoDeviceKind.uvcLibuvc,
          name: 'UGREEN HDMI',
        ),
      ];
      hostApi.requestUsbPermissionResult = false;
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('UGREEN HDMI'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goLiveButton')));
      await tester.pumpAndSettle();

      expect(hostApi.prepareCalls, isEmpty);
      expect(find.text('USB permission was denied.'), findsOneWidget);

      hostApi.requestUsbPermissionResult = true;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(
        hostApi.calls
            .where((String c) => c == 'requestUsbPermission(usb:uvc:42)')
            .length,
        2,
      );
      expect(hostApi.prepareCalls, hasLength(1));
    },
  );

  testWidgets(
    'hot-plugged libuvc device appears after the 3s Camera2 fallback wait',
    (WidgetTester tester) async {
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
      );
      await tester.pumpAndSettle();
      expect(find.text('UGREEN HDMI'), findsNothing);

      final VideoDevice libuvcDevice = VideoDevice(
        id: 'usb:uvc:42',
        kind: VideoDeviceKind.uvcLibuvc,
        name: 'UGREEN HDMI',
        vendorId: 0x534d,
        productId: 0x2109,
      );
      hostApi.videoDevices = <VideoDevice>[
        ...hostApi.videoDevices,
        libuvcDevice,
      ];
      await tester.runAsync(() => hostApi.emitUsbAttached(libuvcDevice));
      await tester.pump();
      await tester.pump();
      expect(find.text('UGREEN HDMI'), findsNothing);

      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('UGREEN HDMI'), findsOneWidget);
    },
  );

  testWidgets(
    'forceLibuvc skips the 3s Camera2 wait and shows the libuvc device immediately on attach',
    (WidgetTester tester) async {
      settingsRepo = FakeSettingsRepository(
        GazerSettings.defaults().copyWith(
          target: const StreamTargetSettings(
            url: 'rtmp://example.com/live/mystream',
          ),
          forceLibuvc: true,
        ),
      );
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true)),
      );
      await tester.pumpAndSettle();

      final VideoDevice libuvcDevice = VideoDevice(
        id: 'usb:uvc:42',
        kind: VideoDeviceKind.uvcLibuvc,
        name: 'UGREEN HDMI',
        vendorId: 0x534d,
        productId: 0x2109,
      );
      hostApi.videoDevices = <VideoDevice>[
        ...hostApi.videoDevices,
        libuvcDevice,
      ];
      await tester.runAsync(() => hostApi.emitUsbAttached(libuvcDevice));
      await tester.pumpAndSettle();

      expect(find.text('UGREEN HDMI'), findsOneWidget);
    },
  );

  testWidgets(
    'Waddles Destinations button is hidden when waddles-login flag is off',
    (WidgetTester tester) async {
      await pumpGazerApp(
        tester,
        overrides: overrides(
          license: license(flagsSet: true, waddlesLogin: false),
        ),
      );
      expect(find.byKey(const Key('waddlesDestinationsButton')), findsNothing);
    },
  );

  testWidgets(
    'Waddles Destinations button opens sheet, saves target, and reminds to set key when empty',
    (WidgetTester tester) async {
      final _HomeWaddlesStore store = _HomeWaddlesStore(
        const WaddlesSession(
          serverUrl: 'https://waddles.app',
          token: 'jwt',
          userId: 'u1',
          displayName: 'alice',
        ),
      );
      final _HomeWaddlesClient client =
          _HomeWaddlesClient(const <WaddlesDestination>[
            WaddlesDestination(
              id: 'dest-1',
              communityId: 'c1',
              communityName: 'Penguin Community',
              label: 'Main Broadcast',
              protocol: StreamingProtocol.rtmp,
              url: 'rtmp://ingest.waddles.app/live',
              kind: WaddlesEndpointKind.broadcastIngest,
              streamKeySet: true,
              enabled: true,
              canManageKey: false,
            ),
          ]);

      await pumpGazerApp(
        tester,
        overrides: overrides(
          license: license(flagsSet: true, waddlesLogin: true),
          waddlesStore: store,
          waddlesClient: client,
        ),
      );
      expect(
        find.byKey(const Key('waddlesDestinationsButton')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('waddlesDestinationsButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('waddlesSelect_dest-1')));
      await tester.pumpAndSettle();

      expect(
        settingsRepo.saved.last.target.url,
        'rtmp://ingest.waddles.app/live',
      );
      expect(
        find.text(
          'Target set to Main Broadcast. Set or create a stream key in Settings before going live.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Waddles Destinations saves cleanly with confirmation when stream key already set, and surfaces save errors',
    (WidgetTester tester) async {
      settingsRepo = FakeSettingsRepository(
        GazerSettings.defaults().copyWith(
          target: const StreamTargetSettings(
            url: 'rtmp://example.com/live',
            streamKey: 'existing-key',
          ),
        ),
      );
      final _HomeWaddlesStore store = _HomeWaddlesStore(
        const WaddlesSession(
          serverUrl: 'https://waddles.app',
          token: 'jwt',
          userId: 'u1',
          displayName: 'alice',
        ),
      );
      final _HomeWaddlesClient client =
          _HomeWaddlesClient(const <WaddlesDestination>[
            WaddlesDestination(
              id: 'dest-1',
              communityId: 'c1',
              communityName: 'Penguin Community',
              label: 'Main Broadcast',
              protocol: StreamingProtocol.rtmp,
              url: 'rtmp://ingest.waddles.app/live',
              kind: WaddlesEndpointKind.broadcastIngest,
              streamKeySet: true,
              enabled: true,
              canManageKey: false,
            ),
          ]);

      await pumpGazerApp(
        tester,
        overrides: overrides(
          license: license(flagsSet: true, waddlesLogin: true),
          waddlesStore: store,
          waddlesClient: client,
        ),
      );
      await tester.tap(find.byKey(const Key('waddlesDestinationsButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('waddlesSelect_dest-1')));
      await tester.pumpAndSettle();

      expect(find.text('Target set to Main Broadcast.'), findsOneWidget);

      settingsRepo.saveError = StateError('disk full');
      await tester.tap(find.byKey(const Key('waddlesDestinationsButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('waddlesSelect_dest-1')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not apply the selected destination. Please try again.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('OutputPreviewCard is hidden when preview flag is off', (
    WidgetTester tester,
  ) async {
    await pumpGazerApp(
      tester,
      overrides: overrides(license: license(flagsSet: true, preview: false)),
    );
    expect(find.byKey(const Key('outputPreviewCard')), findsNothing);
    expect(hostApi.attachPreviewCalls, isEmpty);
  });

  testWidgets(
    'OutputPreviewCard shows idle placeholder before Go Live and attaches texture while streaming when preview flag is on',
    (WidgetTester tester) async {
      hostApi.attachPreviewResult = 73;
      await pumpGazerApp(
        tester,
        overrides: overrides(license: license(flagsSet: true, preview: true)),
      );
      expect(find.byKey(const Key('outputPreviewCard')), findsOneWidget);
      expect(
        find.byKey(const Key('outputPreviewIdlePlaceholder')),
        findsOneWidget,
      );
      expect(hostApi.attachPreviewCalls, isEmpty);

      await tester.tap(find.widgetWithText(FilledButton, 'Go Live'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => hostApi.emitState(NativePipelineState.streaming),
      );
      await tester.pumpAndSettle();

      expect(hostApi.attachPreviewCalls, isNotEmpty);
      final Texture texture = tester.widget<Texture>(
        find.byKey(const Key('outputPreviewTexture')),
      );
      expect(texture.textureId, 73);

      await tester.tap(find.widgetWithText(FilledButton, 'Stop'));
      await tester.pumpAndSettle();
      expect(hostApi.detachPreviewCalls, greaterThanOrEqualTo(1));
      expect(
        find.byKey(const Key('outputPreviewIdlePlaceholder')),
        findsOneWidget,
      );
    },
  );

  group('PiP camera overlay', () {
    testWidgets(
      'PiP selector hides for phone cameras, shows for UVC, and forwards selected front/back PiP + device mic on Go Live',
      (WidgetTester tester) async {
        hostApi
          ..videoDevices = <VideoDevice>[
            VideoDevice(
              id: 'camera:back',
              kind: VideoDeviceKind.backCamera,
              name: 'Back Camera',
            ),
            VideoDevice(
              id: 'camera:front',
              kind: VideoDeviceKind.frontCamera,
              name: 'Front Camera',
            ),
            VideoDevice(
              id: 'usb:uvc:42',
              kind: VideoDeviceKind.uvcLibuvc,
              name: 'UGREEN HDMI',
              vendorId: 0x534d,
              productId: 0x2130,
            ),
          ]
          ..audioDevices = <AudioDevice>[
            AudioDevice(
              id: 'audio:usb',
              kind: AudioDeviceKind.usbAudio,
              name: 'USB audio',
            ),
            AudioDevice(
              id: 'audio:mic',
              kind: AudioDeviceKind.mic,
              name: 'Phone mic',
            ),
          ]
          ..requestUsbPermissionResult = true;
        settingsRepo = FakeSettingsRepository(
          GazerSettings.defaults().copyWith(
            target: const StreamTargetSettings(
              url: 'rtmp://example.com/live/mystream',
            ),
            audio: AudioSourceChoice.mic,
          ),
        );

        await pumpGazerApp(
          tester,
          overrides: overrides(license: license(flagsSet: true)),
        );
        await tester.pumpAndSettle();

        // Phone camera selected by default -> full screen, no PiP selector.
        expect(find.byKey(const Key('pipCameraSelector')), findsNothing);

        // Select UVC capture card -> PiP selector appears with Off, Front, Back.
        await tester.tap(find.text('UGREEN HDMI'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pipCameraSelector')), findsOneWidget);
        expect(find.byKey(const Key('pipCameraOff')), findsOneWidget);
        expect(find.byKey(const Key('pipCameraFront')), findsOneWidget);
        expect(find.byKey(const Key('pipCameraBack')), findsOneWidget);

        // Pick Front camera PiP and go live -> sends UVC + front PiP + device mic.
        await tester.tap(find.byKey(const Key('pipCameraFront')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('goLiveButton')));
        await tester.pumpAndSettle();

        expect(hostApi.prepareCalls, hasLength(1));
        expect(hostApi.prepareCalls.last.videoDeviceId, 'usb:uvc:42');
        expect(hostApi.prepareCalls.last.pipVideoDeviceId, 'camera:front');
        expect(hostApi.prepareCalls.last.audioDeviceId, 'audio:mic');

        // Switching to Back camera PiP replaces Front (never both) on next Go Live.
        await tester.tap(find.byKey(const Key('stopButton')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pipCameraBack')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('goLiveButton')));
        await tester.pumpAndSettle();
        expect(hostApi.prepareCalls, hasLength(2));
        expect(hostApi.prepareCalls.last.pipVideoDeviceId, 'camera:back');

        // Turning PiP Off sends null.
        await tester.tap(find.byKey(const Key('stopButton')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pipCameraOff')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('goLiveButton')));
        await tester.pumpAndSettle();
        expect(hostApi.prepareCalls.last.pipVideoDeviceId, isNull);

        // Switching back to built-in Back Camera hides PiP selector and strips PiP.
        await tester.tap(find.byKey(const Key('stopButton')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pipCameraFront')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('backCameraOption')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pipCameraSelector')), findsNothing);
        await tester.tap(find.byKey(const Key('goLiveButton')));
        await tester.pumpAndSettle();
        expect(hostApi.prepareCalls.last.videoDeviceId, 'camera:back');
        expect(hostApi.prepareCalls.last.pipVideoDeviceId, isNull);
      },
    );
  });
}

class _HomeWaddlesStore implements WaddlesSessionStore {
  _HomeWaddlesStore(this.session);
  WaddlesSession? session;

  @override
  Future<WaddlesSession?> read() async => session;

  @override
  Future<void> save(WaddlesSession value) async {
    session = value;
  }

  @override
  Future<void> clear() async {
    session = null;
  }
}

class _HomeWaddlesClient extends WaddlesClient {
  _HomeWaddlesClient(this.destinations) : super(client: _HomeNoopHttpClient());

  final List<WaddlesDestination> destinations;

  @override
  Future<List<WaddlesDestination>> fetchDestinations(
    WaddlesSession session,
  ) async => destinations;
}

class _HomeNoopHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    throw UnimplementedError('unexpected HTTP call');
  }
}
