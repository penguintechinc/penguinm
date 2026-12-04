import 'package:flutter/material.dart';
import 'package:flutter_libs/flutter_libs.dart' show ConsoleVersion;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_app_shell/testing.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_flags/penguin_flags.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_telemetry/penguin_telemetry.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_update/penguin_update.dart';
import 'package:penguin_ui/penguin_ui.dart';

/// In-memory [SessionStore] stand-in — the real default touches
/// `flutter_secure_storage`, which has no working platform implementation
/// under `flutter_test`.
class _FakeSessionStore extends SessionStore {
  Session? _stored;

  @override
  Future<Session?> load() async => _stored;

  @override
  Future<void> save(Session session) async {
    _stored = session;
  }

  @override
  Future<void> clear() async {
    _stored = null;
  }
}

final _moduleProvidedText = Provider<String>((ref) => 'default');

class _HomeModule extends FeatureModule {
  _HomeModule({this.onInit});

  final Future<void> Function(Ref ref)? onInit;
  int initCount = 0;

  @override
  String get id => 'home';

  @override
  String? get flagKey => null;

  @override
  List<Override> get providerOverrides => [
    _moduleProvidedText.overrideWithValue('MODULE_OVERRIDE_VALUE'),
  ];

  @override
  Future<void> init(Ref ref) async {
    initCount++;
    if (onInit != null) {
      await onInit!(ref);
    }
  }

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(
      path: '/home',
      builder: (context, state) => Consumer(
        builder: (context, ref, _) =>
            Text('HOME_CONTENT:${ref.watch(_moduleProvidedText)}'),
      ),
    ),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      route: '/home',
      label: 'Home',
      icon: Icons.home,
      selectedIcon: Icons.home,
    ),
  ];
}

Session _session({String? sub}) => Session(
  accessToken: 'fake-token',
  expiresAt: DateTime.now().add(const Duration(hours: 1)),
  claims: JwtClaims.fromJson({'sub': ?sub}),
);

AppConfig _config({String? posthogHost}) => AppConfig(
  productKey: 'product',
  appVersion: '1.0.0',
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('https://api.product.example'),
  posthogHost: posthogHost,
  posthogProjectKey: posthogHost == null ? null : 'phc_test',
  licenseServerUrl: 'https://license.penguintech.io',
);

AppManifest _manifest({
  List<FeatureModule>? features,
  AppBrand brand = const AppBrand(),
  String? posthogHost,
}) => AppManifest(
  productKey: 'product',
  appName: 'Test App',
  appVersion: '1.0.0',
  config: _config(posthogHost: posthogHost),
  auth: AuthConfig.hosted(
    issuer: Uri.parse('https://api.product.example'),
    clientId: 'test',
    redirectUri: 'io.penguintech.test://oauth/callback',
  ),
  features: features ?? [_HomeModule()],
  homeRoute: '/home',
  brand: brand,
);

/// [overrides] plus the underlying [telemetry] instance — callers must
/// `await telemetry.shutdown()` before their test body returns:
/// `Telemetry.start` schedules a periodic export `Timer` that only
/// Bootstrap's real app lifecycle would otherwise cancel, and
/// `flutter_test`'s pending-timer check runs before `addTearDown`
/// callbacks fire, so tearing it down there is too late.
typedef _TestOverrides = ({List<Override> overrides, Telemetry telemetry});

Future<_TestOverrides> _overrides({
  required FakeAuthBackend authBackend,
  InMemoryTelemetryExporter? exporter,
  FlagSource? flagSource,
  String? posthogHost,
}) async {
  final config = _config(posthogHost: posthogHost);
  final telemetry = await Telemetry.start(
    TelemetryConfig.fromAppConfig(config),
    exporter: exporter ?? InMemoryTelemetryExporter(),
  );
  final featureFlags = FeatureFlags(
    config: FlagsConfig.fromAppConfig(config),
    flags: flagSource ?? FakeFlagSource(),
    license: FakeLicenseSource(),
    cache: InMemoryFlagCache(),
    log: telemetry.logger,
  );
  await featureFlags.initialize(distinctId: 'test');

  final overrides = <Override>[
    initialAppConfigProvider.overrideWithValue(config),
    telemetryProvider.overrideWithValue(telemetry),
    loggerProvider.overrideWithValue(telemetry.logger),
    metricsSinkProvider.overrideWithValue(
      TelemetryMetricsSink(telemetry.meter),
    ),
    traceSinkProvider.overrideWithValue(TelemetryTraceSink(telemetry.tracer)),
    featureFlagsProvider.overrideWithValue(featureFlags),
    authBackendProvider.overrideWithValue(authBackend),
    sessionStoreProvider.overrideWithValue(_FakeSessionStore()),
    apiClientProvider.overrideWith(
      (ref) => PenguinApiClient(
        config: config,
        tokens: ref.watch(authControllerProvider.notifier),
      ),
    ),
    connectivityMonitorProvider.overrideWithValue(FakeConnectivityMonitor()),
    updateCheckerProvider.overrideWithValue(FakeUpdateChecker()),
  ];
  return (overrides: overrides, telemetry: telemetry);
}

void main() {
  testWidgets(
    'auth redirect end-to-end: unauthenticated shows login, login navigates home',
    (tester) async {
      final authBackend = FakeAuthBackend()..queueLogin(Result.ok(_session()));
      final (:overrides, :telemetry) = await _overrides(
        authBackend: authBackend,
      );

      await pumpPenguinApp(tester, _manifest(), overrides: overrides);
      await tester.pumpAndSettle();

      // No stored session and no queued backend session yet consumed →
      // AuthController.initialize() lands on unauthenticated → redirected
      // to the hosted login screen, never the module content.
      expect(find.text('Continue to sign in'), findsOneWidget);
      expect(find.textContaining('HOME_CONTENT'), findsNothing);

      await tester.tap(find.text('Continue to sign in'));
      await tester.pumpAndSettle();

      // A successful interactive login flips AuthController to
      // authenticated; refreshListenable re-runs the redirect and lands on
      // the home route, with module.providerOverrides active.
      expect(find.text('HOME_CONTENT:MODULE_OVERRIDE_VALUE'), findsOneWidget);
      expect(find.text('Continue to sign in'), findsNothing);

      await telemetry.shutdown();
    },
  );

  testWidgets(
    'app.startup.duration histogram is recorded via InMemoryTelemetryExporter',
    (tester) async {
      final exporter = InMemoryTelemetryExporter();
      final authBackend = FakeAuthBackend()..queueLogin(Result.ok(_session()));
      final (:overrides, :telemetry) = await _overrides(
        authBackend: authBackend,
        exporter: exporter,
      );

      await pumpPenguinApp(tester, _manifest(), overrides: overrides);
      await tester.pumpAndSettle();

      await telemetry.flush();
      exporter.expectHistogram(StandardMetrics.appStartupDuration);

      await telemetry.shutdown();
    },
  );

  testWidgets('renders the console version overlay below prod', (tester) async {
    final authBackend = FakeAuthBackend()..queueLogin(Result.ok(_session()));
    final (:overrides, :telemetry) = await _overrides(authBackend: authBackend);

    await pumpPenguinApp(tester, _manifest(), overrides: overrides);
    await tester.pumpAndSettle();

    // ConsoleVersion renders nothing visible but must be mounted (non-prod
    // environment) — its presence proves the chrome wiring, not appearance.
    expect(find.byType(ConsoleVersion), findsOneWidget);

    await telemetry.shutdown();
  });

  testWidgets(
    'uses manifest.brand.displayName ?? manifest.appName across MaterialApp, '
    'HostedLoginScreen, and ConsoleVersion',
    (tester) async {
      final authBackend = FakeAuthBackend();
      final (:overrides, :telemetry) = await _overrides(
        authBackend: authBackend,
      );
      final manifest = _manifest(
        brand: const AppBrand(displayName: 'Brand Title'),
      );

      await pumpPenguinApp(tester, manifest, overrides: overrides);
      await tester.pumpAndSettle();

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.title, 'Brand Title');
      expect(find.text('Brand Title'), findsOneWidget);
      final console = tester.widget<ConsoleVersion>(
        find.byType(ConsoleVersion),
      );
      expect(console.appName, 'Brand Title');

      await telemetry.shutdown();
    },
  );

  testWidgets(
    'calls FeatureModule.init(Ref) once on startup and logs errors via loggerProvider',
    (tester) async {
      final exporter = InMemoryTelemetryExporter();
      final authBackend = FakeAuthBackend();
      final (:overrides, :telemetry) = await _overrides(
        authBackend: authBackend,
        exporter: exporter,
      );

      Ref? capturedRef;
      final okModule = _HomeModule(
        onInit: (ref) async {
          capturedRef = ref;
          // Verify Ref can read module.providerOverrides.
          expect(ref.read(_moduleProvidedText), 'MODULE_OVERRIDE_VALUE');
        },
      );
      final failingModule = _FailingInitModule();
      final manifest = _manifest(features: [okModule, failingModule]);

      await pumpPenguinApp(tester, manifest, overrides: overrides);
      await tester.pumpAndSettle();

      expect(okModule.initCount, 1);
      expect(capturedRef, isNotNull);
      expect(failingModule.initCount, 1);

      // Rebuild widget tree — init must not run a second time.
      await tester.pump();
      expect(okModule.initCount, 1);
      expect(failingModule.initCount, 1);

      await telemetry.flush();
      expect(
        exporter.logs.any(
          (l) => l.message.contains('Feature module initialization failed'),
        ),
        isTrue,
      );

      await telemetry.shutdown();
    },
  );

  testWidgets(
    'refreshes feature flags with session.claims.sub when transitioning to Authenticated',
    (tester) async {
      final flagSource = FakeFlagSource(
        initialResult: const Result.ok({'product.extra': true}),
      );
      final authBackend = FakeAuthBackend()
        ..queueLogin(Result.ok(_session(sub: 'user-42')));
      final (:overrides, :telemetry) = await _overrides(
        authBackend: authBackend,
        flagSource: flagSource,
        posthogHost: 'https://posthog.example',
      );

      await pumpPenguinApp(
        tester,
        _manifest(posthogHost: 'https://posthog.example'),
        overrides: overrides,
      );
      await tester.pumpAndSettle();

      // Clear the startup distinctId ('test') so we isolate the post-login call.
      flagSource.distinctIds.clear();

      await tester.tap(find.text('Continue to sign in'));
      await tester.pumpAndSettle();

      expect(flagSource.distinctIds, ['user-42']);

      await telemetry.shutdown();
    },
  );

  testWidgets(
    'does not trigger flag refresh on login when session.claims.sub is null',
    (tester) async {
      final flagSource = FakeFlagSource();
      final authBackend = FakeAuthBackend()..queueLogin(Result.ok(_session()));
      final (:overrides, :telemetry) = await _overrides(
        authBackend: authBackend,
        flagSource: flagSource,
        posthogHost: 'https://posthog.example',
      );

      await pumpPenguinApp(
        tester,
        _manifest(posthogHost: 'https://posthog.example'),
        overrides: overrides,
      );
      await tester.pumpAndSettle();
      flagSource.distinctIds.clear();

      await tester.tap(find.text('Continue to sign in'));
      await tester.pumpAndSettle();

      expect(flagSource.distinctIds, isEmpty);

      await telemetry.shutdown();
    },
  );
}

class _FailingInitModule extends FeatureModule {
  int initCount = 0;

  @override
  String get id => 'failing';

  @override
  String? get flagKey => null;

  @override
  Future<void> init(Ref ref) async {
    initCount++;
    throw StateError('init boom');
  }

  @override
  List<RouteBase> routes(Ref ref) => const [];

  @override
  List<NavigationDestinationSpec> get destinations => const [];
}
