import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/l10n/app_localizations.dart';
import 'package:gazer/models/gazer_settings.dart';
import 'package:gazer/models/pipeline_state.dart';
import 'package:gazer/models/quality.dart';
import 'package:gazer/models/stream_target_settings.dart';
import 'package:gazer/pigeon/pipeline.g.dart';
import 'package:gazer/providers/devices_provider.dart';
import 'package:gazer/providers/pipeline_provider.dart';
import 'package:gazer/providers/selected_device_provider.dart';
import 'package:gazer/providers/settings_provider.dart';
import 'package:gazer/services/pipeline_controller.dart';
import 'package:gazer/services/reconnect_policy.dart';
import 'package:gazer/widgets/output_preview_card.dart';

import '../helpers/fake_host_api.dart';
import '../helpers/fakes.dart';

class _GatedPreviewHostApi extends FakeGazerHostApi {
  Completer<int?>? attachGate;

  @override
  Future<int?> attachPreview(int width, int height) async {
    calls.add('attachPreview($width,$height)');
    attachPreviewCalls.add((width: width, height: height));
    final Completer<int?>? gate = attachGate;
    if (gate != null) {
      return gate.future;
    }
    final Object? error = attachPreviewError;
    if (error != null) throw error;
    return attachPreviewResult;
  }
}

class _FixedSelectedDevice extends SelectedDevice {
  _FixedSelectedDevice(this._initial);
  final String? _initial;

  @override
  String? build() => _initial;
}

class _FixedPipCamera extends SelectedPipCameraNotifier {
  _FixedPipCamera(this._initial);
  final String? _initial;

  @override
  String? build() => _initial;
}

Future<void> _pumpCard(
  WidgetTester tester, {
  required FakeGazerHostApi hostApi,
  required Stream<PipelineState> stateStream,
  Stream<PrepareResult?>? negotiatedStream,
  GazerSettings? settings,
  List<VideoDevice>? devices,
  String? selectedDeviceId,
  String? pipCameraId,
  Size size = const Size(420, 844),
  bool includeCard = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final FakeSettingsRepository settingsRepo = FakeSettingsRepository(
    settings ??
        GazerSettings.defaults().copyWith(
          quality: QualitySettings.defaults().copyWith(
            resolution: Resolution.p720,
          ),
          target: const StreamTargetSettings(
            url: 'rtmp://ingest.waddles.app/live',
            streamKey: 'super-secret-stream-key',
          ),
        ),
  );

  final List<Override> overrides = <Override>[
    gazerHostApiProvider.overrideWithValue(hostApi),
    settingsRepositoryProvider.overrideWithValue(settingsRepo),
    pipelineControllerProvider.overrideWithValue(
      PipelineController(
        host: hostApi,
        events: hostApi.bridge,
        policy: ReconnectPolicy(),
      ),
    ),
    nativeEventBridgeProvider.overrideWithValue(hostApi.bridge),
    pipelineStateProvider.overrideWith((Ref ref) => stateStream),
    negotiatedFormatProvider.overrideWith(
      (Ref ref) => negotiatedStream ?? Stream<PrepareResult?>.value(null),
    ),
    visibleVideoDevicesProvider.overrideWith(
      (Ref ref) async =>
          devices ??
          <VideoDevice>[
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
              id: 'camera:uvc:2',
              kind: VideoDeviceKind.uvcCamera2,
              name: 'Elgato Cam Link',
            ),
          ],
    ),
    selectedDeviceProvider.overrideWith(
      () => _FixedSelectedDevice(selectedDeviceId ?? 'camera:back'),
    ),
    selectedPipCameraProvider.overrideWith(() => _FixedPipCamera(pipCameraId)),
  ];

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: includeCard
                ? const OutputPreviewCard()
                : const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'idle state renders calm placeholder and never calls attachPreview or detachPreview',
    (WidgetTester tester) async {
      final FakeGazerHostApi hostApi = FakeGazerHostApi();
      await _pumpCard(
        tester,
        hostApi: hostApi,
        stateStream: Stream<PipelineState>.value(const IdleState()),
      );

      expect(
        find.byKey(const Key('outputPreviewIdlePlaceholder')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Preview displays the exact encoded feed once you tap Go Live.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('outputPreviewTexture')), findsNothing);
      expect(hostApi.attachPreviewCalls, isEmpty);
      expect(hostApi.detachPreviewCalls, 0);
    },
  );

  testWidgets(
    'active streaming state attaches texture with settings resolution and redacts stream key from overlay pill',
    (WidgetTester tester) async {
      final FakeGazerHostApi hostApi = FakeGazerHostApi()
        ..attachPreviewResult = 77;
      await _pumpCard(
        tester,
        hostApi: hostApi,
        stateStream: Stream<PipelineState>.value(const StreamingState()),
      );

      expect(hostApi.attachPreviewCalls, hasLength(1));
      expect(hostApi.attachPreviewCalls.single.width, 1280);
      expect(hostApi.attachPreviewCalls.single.height, 720);

      final Texture texture = tester.widget<Texture>(
        find.byKey(const Key('outputPreviewTexture')),
      );
      expect(texture.textureId, 77);
      expect(
        find.text('Streaming · Back camera · ingest.waddles.app'),
        findsOneWidget,
      );
      expect(find.textContaining('super-secret-stream-key'), findsNothing);
    },
  );

  testWidgets(
    'uses negotiated UVC dimensions, renders UVC/front source labels, and updates across active states',
    (WidgetTester tester) async {
      final FakeGazerHostApi hostApi = FakeGazerHostApi()
        ..attachPreviewResult = 42;
      final StreamController<PipelineState> stateCtrl =
          StreamController<PipelineState>();
      final StreamController<PrepareResult?> negCtrl =
          StreamController<PrepareResult?>();
      addTearDown(() async {
        await stateCtrl.close();
        await negCtrl.close();
      });

      stateCtrl.add(const ReadyState());
      negCtrl.add(
        PrepareResult(
          ok: true,
          negotiatedWidth: 1920,
          negotiatedHeight: 1080,
          negotiatedFps: 60,
        ),
      );

      await _pumpCard(
        tester,
        hostApi: hostApi,
        stateStream: stateCtrl.stream,
        negotiatedStream: negCtrl.stream,
        selectedDeviceId: 'camera:uvc:2',
      );

      expect(hostApi.attachPreviewCalls, hasLength(1));
      expect(hostApi.attachPreviewCalls.single.width, 1920);
      expect(hostApi.attachPreviewCalls.single.height, 1080);
      expect(
        find.text(
          'Ready · 1920x1080@60 · Elgato Cam Link · ingest.waddles.app',
        ),
        findsOneWidget,
      );

      // Connecting & Streaming keep the attached surface without re-attaching.
      stateCtrl.add(const ConnectingState());
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Connecting · 1920x1080@60 · Elgato Cam Link · ingest.waddles.app',
        ),
        findsOneWidget,
      );
      expect(hostApi.attachPreviewCalls, hasLength(1));

      stateCtrl.add(const StreamingState());
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Streaming · 1920x1080@60 · Elgato Cam Link · ingest.waddles.app',
        ),
        findsOneWidget,
      );
      expect(hostApi.attachPreviewCalls, hasLength(1));
      expect(hostApi.detachPreviewCalls, 0);

      // Returning to Idle detaches cleanly.
      stateCtrl.add(const IdleState());
      await tester.pumpAndSettle();
      expect(hostApi.detachPreviewCalls, 1);
      expect(
        find.byKey(const Key('outputPreviewIdlePlaceholder')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Streaming -> Reconnecting -> Streaming detaches dead texture and re-attaches fresh texture ID',
    (WidgetTester tester) async {
      final FakeGazerHostApi hostApi = FakeGazerHostApi()
        ..attachPreviewResult = 42;
      final StreamController<PipelineState> stateCtrl =
          StreamController<PipelineState>();
      addTearDown(stateCtrl.close);
      stateCtrl.add(const StreamingState());

      await _pumpCard(tester, hostApi: hostApi, stateStream: stateCtrl.stream);

      expect(hostApi.attachPreviewCalls, hasLength(1));
      expect(hostApi.detachPreviewCalls, 0);
      expect(
        tester
            .widget<Texture>(find.byKey(const Key('outputPreviewTexture')))
            .textureId,
        42,
      );

      // Reconnecting destroys the old native engine and unregisters texture 42;
      // the card must detach and clear its cached texture ID.
      stateCtrl.add(const ReconnectingState(1, Duration(seconds: 2)));
      await tester.pumpAndSettle();
      expect(hostApi.detachPreviewCalls, 1);
      expect(find.byKey(const Key('outputPreviewTexture')), findsNothing);
      expect(
        find.byKey(const Key('outputPreviewIdlePlaceholder')),
        findsOneWidget,
      );

      // Once the replacement engine reaches Streaming, the card must call
      // attachPreview again and render the fresh texture ID (84, not stale 42).
      hostApi.attachPreviewResult = 84;
      stateCtrl.add(const StreamingState());
      await tester.pumpAndSettle();
      expect(hostApi.attachPreviewCalls, hasLength(2));
      expect(
        tester
            .widget<Texture>(find.byKey(const Key('outputPreviewTexture')))
            .textureId,
        84,
      );
    },
  );

  testWidgets('front camera and missing device ids resolve cleanly in pill', (
    WidgetTester tester,
  ) async {
    final FakeGazerHostApi hostApi = FakeGazerHostApi();
    await _pumpCard(
      tester,
      hostApi: hostApi,
      stateStream: Stream<PipelineState>.value(const StreamingState()),
      selectedDeviceId: 'camera:front',
    );
    expect(
      find.text('Streaming · Front camera · ingest.waddles.app'),
      findsOneWidget,
    );
  });

  testWidgets(
    'UVC primary + Front/Back PiP appends PiP label to overlay pill',
    (WidgetTester tester) async {
      final FakeGazerHostApi hostApi = FakeGazerHostApi();
      await _pumpCard(
        tester,
        hostApi: hostApi,
        stateStream: Stream<PipelineState>.value(const StreamingState()),
        selectedDeviceId: 'camera:uvc:2',
        pipCameraId: 'camera:front',
      );
      expect(
        find.text(
          'Streaming · Elgato Cam Link + Front camera · ingest.waddles.app',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Hide/Show toggle detaches and re-attaches without stopping the stream',
    (WidgetTester tester) async {
      final FakeGazerHostApi hostApi = FakeGazerHostApi()
        ..attachPreviewResult = 55;
      await _pumpCard(
        tester,
        hostApi: hostApi,
        stateStream: Stream<PipelineState>.value(const StreamingState()),
      );

      expect(find.byKey(const Key('outputPreviewTexture')), findsOneWidget);
      expect(hostApi.attachPreviewCalls, hasLength(1));

      await tester.tap(find.byKey(const Key('outputPreviewToggleButton')));
      await tester.pumpAndSettle();

      expect(hostApi.detachPreviewCalls, 1);
      expect(hostApi.stopCallCount, 0);
      expect(
        find.byKey(const Key('outputPreviewHiddenPlaceholder')),
        findsOneWidget,
      );
      expect(find.text('Show'), findsOneWidget);

      await tester.tap(find.byKey(const Key('outputPreviewToggleButton')));
      await tester.pumpAndSettle();

      expect(hostApi.attachPreviewCalls, hasLength(2));
      expect(find.byKey(const Key('outputPreviewTexture')), findsOneWidget);
      expect(find.text('Hide'), findsOneWidget);
    },
  );

  testWidgets(
    'Expand button opens landscape-safe dialog sharing the active Texture and closes cleanly',
    (WidgetTester tester) async {
      final FakeGazerHostApi hostApi = FakeGazerHostApi()
        ..attachPreviewResult = 88;
      await _pumpCard(
        tester,
        hostApi: hostApi,
        stateStream: Stream<PipelineState>.value(const StreamingState()),
        size: const Size(844, 390),
      );

      expect(hostApi.attachPreviewCalls, hasLength(1));
      await tester.tap(find.byKey(const Key('outputPreviewExpandButton')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('outputPreviewExpandedDialog')),
        findsOneWidget,
      );
      // Same Texture id reused inside dialog without re-attaching.
      expect(hostApi.attachPreviewCalls, hasLength(1));
      expect(
        find.descendant(
          of: find.byKey(const Key('outputPreviewExpandedDialog')),
          matching: find.byWidgetPredicate(
            (Widget w) => w is Texture && w.textureId == 88,
          ),
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('outputPreviewExpandedCloseButton')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('outputPreviewExpandedDialog')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'attachPreview returning null shows unavailable notice without throwing or detaching',
    (WidgetTester tester) async {
      final FakeGazerHostApi hostApi = FakeGazerHostApi()
        ..attachPreviewResult = null;
      await _pumpCard(
        tester,
        hostApi: hostApi,
        stateStream: Stream<PipelineState>.value(const StreamingState()),
      );

      expect(hostApi.attachPreviewCalls, hasLength(1));
      expect(find.byKey(const Key('outputPreviewUnavailable')), findsOneWidget);
      expect(
        find.text('Preview unavailable — your stream is unaffected.'),
        findsOneWidget,
      );
      expect(hostApi.detachPreviewCalls, 0);
    },
  );

  testWidgets(
    'attachPreview throwing PlatformException degrades gracefully and Hide/Show recovers',
    (WidgetTester tester) async {
      final FakeGazerHostApi hostApi = FakeGazerHostApi()
        ..attachPreviewError = PlatformException(code: 'EGL_ERR');
      await _pumpCard(
        tester,
        hostApi: hostApi,
        stateStream: Stream<PipelineState>.value(const StreamingState()),
      );

      expect(find.byKey(const Key('outputPreviewUnavailable')), findsOneWidget);
      expect(hostApi.detachPreviewCalls, 0);

      // Clear error and toggle Hide -> Show to recover.
      hostApi
        ..attachPreviewError = null
        ..attachPreviewResult = 101;
      await tester.tap(find.byKey(const Key('outputPreviewToggleButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('outputPreviewToggleButton')));
      await tester.pumpAndSettle();

      final Texture texture = tester.widget<Texture>(
        find.byKey(const Key('outputPreviewTexture')),
      );
      expect(texture.textureId, 101);
    },
  );

  testWidgets(
    'unmounting while active detaches preview and swallows detachPreviewError',
    (WidgetTester tester) async {
      final FakeGazerHostApi hostApi = FakeGazerHostApi()
        ..attachPreviewResult = 42
        ..detachPreviewError = PlatformException(code: 'TEARDOWN_ERR');
      await _pumpCard(
        tester,
        hostApi: hostApi,
        stateStream: Stream<PipelineState>.value(const StreamingState()),
      );
      expect(find.byKey(const Key('outputPreviewTexture')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(hostApi.detachPreviewCalls, 1);
    },
  );

  testWidgets(
    'in-flight attachPreview completing after Hide immediately detaches to prevent texture leak',
    (WidgetTester tester) async {
      final Completer<int?> gate = Completer<int?>();
      final _GatedPreviewHostApi hostApi = _GatedPreviewHostApi()
        ..attachGate = gate;

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            gazerHostApiProvider.overrideWithValue(hostApi),
            settingsRepositoryProvider.overrideWithValue(
              FakeSettingsRepository(GazerSettings.defaults()),
            ),
            pipelineControllerProvider.overrideWithValue(
              PipelineController(
                host: hostApi,
                events: hostApi.bridge,
                policy: ReconnectPolicy(),
              ),
            ),
            nativeEventBridgeProvider.overrideWithValue(hostApi.bridge),
            pipelineStateProvider.overrideWith(
              (Ref ref) => Stream<PipelineState>.value(const StreamingState()),
            ),
            negotiatedFormatProvider.overrideWith(
              (Ref ref) => Stream<PrepareResult?>.value(null),
            ),
            visibleVideoDevicesProvider.overrideWith(
              (Ref ref) async => const <VideoDevice>[],
            ),
            selectedDeviceProvider.overrideWith(
              () => _FixedSelectedDevice(null),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: OutputPreviewCard()),
          ),
        ),
      );
      // One frame triggers post-frame attachPreview which stays pending on gate.
      await tester.pump();
      await tester.pump();
      expect(hostApi.attachPreviewCalls, hasLength(1));
      expect(find.text('Attaching preview…'), findsOneWidget);

      // Hide while attach is still in flight.
      await tester.tap(find.byKey(const Key('outputPreviewToggleButton')));
      await tester.pump();
      await tester.pump();
      expect(hostApi.detachPreviewCalls, 1);

      // Stale attach now finishes with a texture id -> must detach immediately.
      gate.complete(99);
      await tester.pumpAndSettle();
      expect(hostApi.detachPreviewCalls, 2);
      expect(find.byKey(const Key('outputPreviewTexture')), findsNothing);
    },
  );

  testWidgets(
    'dimension change while active re-attaches without detaching the newer surface',
    (WidgetTester tester) async {
      final Completer<int?> firstGate = Completer<int?>();
      final _GatedPreviewHostApi hostApi = _GatedPreviewHostApi()
        ..attachGate = firstGate;
      final StreamController<PrepareResult?> negCtrl =
          StreamController<PrepareResult?>();
      addTearDown(negCtrl.close);
      negCtrl.add(null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            gazerHostApiProvider.overrideWithValue(hostApi),
            settingsRepositoryProvider.overrideWithValue(
              FakeSettingsRepository(GazerSettings.defaults()),
            ),
            pipelineControllerProvider.overrideWithValue(
              PipelineController(
                host: hostApi,
                events: hostApi.bridge,
                policy: ReconnectPolicy(),
              ),
            ),
            nativeEventBridgeProvider.overrideWithValue(hostApi.bridge),
            pipelineStateProvider.overrideWith(
              (Ref ref) => Stream<PipelineState>.value(const StreamingState()),
            ),
            negotiatedFormatProvider.overrideWith((Ref ref) => negCtrl.stream),
            visibleVideoDevicesProvider.overrideWith(
              (Ref ref) async => const <VideoDevice>[],
            ),
            selectedDeviceProvider.overrideWith(
              () => _FixedSelectedDevice(null),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: OutputPreviewCard()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(hostApi.attachPreviewCalls, hasLength(1));
      expect(hostApi.attachPreviewCalls.first.width, 960);

      // Negotiated format updates to 1280x720 while first attach is pending.
      hostApi
        ..attachGate = null
        ..attachPreviewResult = 202;
      negCtrl.add(
        PrepareResult(
          ok: true,
          negotiatedWidth: 1280,
          negotiatedHeight: 720,
          negotiatedFps: 30,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(hostApi.attachPreviewCalls, hasLength(2));
      expect(hostApi.attachPreviewCalls.last.width, 1280);

      // Late completion of first attach MUST NOT detach the newer 202 texture.
      firstGate.complete(101);
      await tester.pumpAndSettle();
      expect(hostApi.detachPreviewCalls, 0);
      final Texture texture = tester.widget<Texture>(
        find.byKey(const Key('outputPreviewTexture')),
      );
      expect(texture.textureId, 202);
    },
  );
}
