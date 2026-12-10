import 'package:elder/features/lookup/lookup_module.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/api.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/flags.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_core/ui.dart';

/// Test harness wiring real [PenguinApiClient], [OfflineDatabase.inMemory],
/// [SqliteOfflineStore], [FeatureFlags], and [GoRouter] against
/// [ScriptedHttpClient] for isolated Lookup module tests.
class LookupTestHarness {
  LookupTestHarness._({
    required this.httpClient,
    required this.apiClient,
    required this.db,
    required this.store,
    required this.clock,
    required this.connectivity,
    required this.flagSource,
    required this.licenseSource,
    required this.flagCache,
    required this.featureFlags,
  });

  /// Creates and initializes a [LookupTestHarness] and registers cleanup hooks
  /// on the current Flutter test via `addTearDown`.
  static Future<LookupTestHarness> create({
    Map<String, Object?> initialFlags = const <String, Object?>{},
    LicenseTier initialTier = LicenseTier.enterprise,
  }) async {
    final httpClient = ScriptedHttpClient(delayFn: (_) async {});
    final clock = FakeClock(DateTime.utc(2026, 11, 27, 12, 0));
    final db = OfflineDatabase.inMemory();
    final store = SqliteOfflineStore(db, clock: clock);
    final connectivity = FakeConnectivityMonitor(ConnectivityStatus.online);
    final tokens = FakeTokenProvider(initialToken: 'test-elder-jwt');
    final config = AppConfig(
      productKey: 'elder',
      appVersion: '4.0.0',
      environment: PenguinEnvironment.prealpha,
      apiBaseUrl: Uri.parse('https://elder.test.local'),
      licenseServerUrl: 'https://license.penguintech.io',
      posthogHost: 'https://posthog.test.local',
      posthogProjectKey: 'phc_test',
    );
    final apiClient = PenguinApiClient(
      config: config,
      tokens: tokens,
      inner: httpClient,
      retry: const RetryPolicy(maxAttempts: 1, jitter: false),
    );

    final flagSource = FakeFlagSource(
      initialResult: Result<Map<String, Object?>>.ok(initialFlags),
    );
    final licenseSource = FakeLicenseSource(
      initialResult: Result<LicenseEntitlement>.ok(
        LicenseEntitlement(tier: initialTier),
      ),
    );
    final flagCache = InMemoryFlagCache();
    final featureFlags = FeatureFlags(
      config: FlagsConfig.fromAppConfig(config),
      flags: flagSource,
      license: licenseSource,
      cache: flagCache,
      log: ConsoleLogger(),
      clock: clock,
    );
    await featureFlags.refresh(distinctId: 'test-user');

    final harness = LookupTestHarness._(
      httpClient: httpClient,
      apiClient: apiClient,
      db: db,
      store: store,
      clock: clock,
      connectivity: connectivity,
      flagSource: flagSource,
      licenseSource: licenseSource,
      flagCache: flagCache,
      featureFlags: featureFlags,
    );

    addTearDown(() async {
      await connectivity.dispose();
      featureFlags.dispose();
      apiClient.close();
      db.close();
    });

    return harness;
  }

  /// Scripted HTTP backend intercepting API requests.
  final ScriptedHttpClient httpClient;

  /// Real API client wired to [httpClient].
  final PenguinApiClient apiClient;

  /// In-memory SQLite offline database backing [store].
  final OfflineDatabase db;

  /// Real SQLite offline cache store.
  final SqliteOfflineStore store;

  /// Deterministic fake clock injected via [clockProvider].
  final FakeClock clock;

  /// Fake connectivity monitor injected via [connectivityMonitorProvider].
  final FakeConnectivityMonitor connectivity;

  /// Scripted PostHog flag source backing [featureFlags].
  final FakeFlagSource flagSource;

  /// Scripted license source backing [featureFlags].
  final FakeLicenseSource licenseSource;

  /// In-memory flag cache backing [featureFlags].
  final InMemoryFlagCache flagCache;

  /// Real [FeatureFlags] instance injected via [featureFlagsProvider].
  final FeatureFlags featureFlags;

  /// Builds Riverpod provider overrides backing all Elder repositories,
  /// offline cache, clock, and feature flags.
  List<Override> get overrides => <Override>[
    apiClientProvider.overrideWithValue(apiClient),
    offlineDatabaseProvider.overrideWithValue(db),
    offlineStoreProvider.overrideWithValue(store),
    connectivityMonitorProvider.overrideWithValue(connectivity),
    clockProvider.overrideWithValue(clock),
    featureFlagsProvider.overrideWithValue(featureFlags),
  ];

  /// Builds a [ProviderScope]-wrapped `MaterialApp.router` wired to
  /// [LookupModule] and stub cross-module targets (`/ai`, `/tickets/:id`,
  /// `/tickets/helpdesk/:id`, `/oncall/rotations/:id`) starting at
  /// [initialLocation].
  Widget buildRouterApp({
    String initialLocation = '/lookup',
    Object? initialExtra,
  }) {
    final routerProvider = Provider<GoRouter>((Ref ref) {
      final router = GoRouter(
        initialLocation: initialLocation,
        initialExtra: initialExtra,
        routes: <RouteBase>[
          ...const LookupModule().routes(ref),
          GoRoute(
            path: '/ai',
            builder: (BuildContext context, GoRouterState state) => Scaffold(
              appBar: AppBar(title: const Text('Elder AI')),
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text('AI_ROUTE:${state.uri}'),
                    Text('AI_QUERY:${state.uri.queryParameters['q'] ?? ''}'),
                    Text('AI_TAB:${state.uri.queryParameters['tab'] ?? ''}'),
                  ],
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/tickets/:id',
            builder: (BuildContext context, GoRouterState state) => Scaffold(
              appBar: AppBar(title: const Text('Ticket')),
              body: Center(child: Text('TICKET_ROUTE:${state.uri.path}')),
            ),
          ),
          GoRoute(
            path: '/tickets/helpdesk/:id',
            builder: (BuildContext context, GoRouterState state) => Scaffold(
              appBar: AppBar(title: const Text('Helpdesk')),
              body: Center(child: Text('HELPDESK_ROUTE:${state.uri.path}')),
            ),
          ),
          GoRoute(
            path: '/oncall/rotations/:id',
            builder: (BuildContext context, GoRouterState state) => Scaffold(
              appBar: AppBar(title: const Text('OnCall')),
              body: Center(child: Text('ONCALL_ROUTE:${state.uri.path}')),
            ),
          ),
        ],
      );
      ref.onDispose(router.dispose);
      return router;
    });

    return ProviderScope(
      overrides: overrides,
      child: Consumer(
        builder: (BuildContext context, WidgetRef ref, _) {
          final router = ref.watch(routerProvider);
          return MaterialApp.router(
            theme: PenguinTheme.dark(),
            routerConfig: router,
          );
        },
      ),
    );
  }
}

/// Configures the test window size to a standard phone (`390x844`) and
/// restores the original dimensions after the test completes.
void usePhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// Configures the test window size to a tablet (`1024x768`) and restores
/// the original dimensions after the test completes.
void useTabletViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1024, 768);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
