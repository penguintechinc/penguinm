import 'dart:math';

import 'package:elder/core/elder_providers.dart';
import 'package:elder/core/elder_repositories.dart';
import 'package:elder/features/auth/elder_modules_repository.dart';
import 'package:elder/features/tickets/tickets_module.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:penguin_core/api.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_core/ui.dart';

/// Captures route navigations to cross-module targets (`/ai`, `/lookup/entity/:id`)
/// during widget tests without mocking `GoRouter`.
class TicketsTestHarness {
  TicketsTestHarness._({
    required this.httpClient,
    required this.apiClient,
    required this.db,
    required this.store,
    required this.syncQueue,
    required this.clock,
    required this.connectivity,
    required this.metrics,
  });

  /// Creates an isolated real-collaborator harness backed by in-memory SQLite,
  /// [ScriptedHttpClient], [SyncQueue], and [FakeClock].
  factory TicketsTestHarness.create({DateTime? initialTime}) {
    final httpClient = ScriptedHttpClient(delayFn: (_) async {});
    final clock = FakeClock(initialTime ?? DateTime.utc(2026, 11, 26, 16, 0));
    final connectivity = FakeConnectivityMonitor(ConnectivityStatus.online);
    final db = OfflineDatabase.inMemory();
    final store = SqliteOfflineStore(db, clock: clock);
    final tokens = FakeTokenProvider(initialToken: 'test-elder-jwt');
    final metrics = RecordingMetricsSink();
    final config = AppConfig(
      productKey: 'elder',
      appVersion: '4.0.0',
      environment: PenguinEnvironment.prealpha,
      apiBaseUrl: Uri.parse('https://elder.test.local'),
      licenseServerUrl: 'https://license.penguintech.io',
    );
    final apiClient = PenguinApiClient(
      config: config,
      tokens: tokens,
      inner: httpClient,
      retry: const RetryPolicy(maxAttempts: 1, jitter: false),
    );
    final syncQueue = SyncQueue(
      db: db,
      api: apiClient,
      connectivity: connectivity,
      log: ConsoleLogger(clock: clock, sink: (_) {}),
      retry: const RetryPolicy(
        maxAttempts: 2,
        baseDelay: Duration.zero,
        jitter: false,
      ),
      clock: clock,
    );
    return TicketsTestHarness._(
      httpClient: httpClient,
      apiClient: apiClient,
      db: db,
      store: store,
      syncQueue: syncQueue,
      clock: clock,
      connectivity: connectivity,
      metrics: metrics,
    );
  }

  final ScriptedHttpClient httpClient;
  final PenguinApiClient apiClient;
  final OfflineDatabase db;
  final SqliteOfflineStore store;
  final SyncQueue syncQueue;
  final FakeClock clock;
  final FakeConnectivityMonitor connectivity;
  final RecordingMetricsSink metrics;
  final List<String> navigatedUris = <String>[];

  /// Releases database, HTTP client, sync queue, and connectivity resources.
  Future<void> dispose() async {
    await syncQueue.dispose();
    await connectivity.dispose();
    apiClient.close();
    db.close();
  }

  /// Builds a standard [ElderUserProfile] fixture for ticket tests.
  static ElderUserProfile defaultProfile({
    String id = '12',
    String organizationId = '3',
  }) {
    return ElderUserProfile(
      id: id,
      username: 'arivera',
      email: 'alex@penguintech.io',
      fullName: 'Alex Rivera',
      tenantId: '1',
      organizationId: organizationId,
      organizationName: 'Platform SRE',
      tenantRole: 'admin',
      mfaEnabled: true,
    );
  }

  /// Builds standard module overrides including [ElderIssuesRepository],
  /// [SqliteOfflineStore], [SyncQueue], [FakeClock], and optional profile / modules.
  List<Override> baseOverrides({
    ElderUserProfile? profile,
    bool includeProfile = true,
    List<ElderModuleStatus> effectiveModules = const <ElderModuleStatus>[
      ElderModuleStatus(
        name: 'tickets',
        title: 'Tickets',
        installed: true,
        licensed: true,
        tenantEnabled: true,
        effective: true,
      ),
    ],
    List<Override> extraOverrides = const <Override>[],
  }) {
    final resolvedProfile = includeProfile
        ? (profile ?? defaultProfile())
        : null;
    return <Override>[
      clockProvider.overrideWithValue(clock),
      apiClientProvider.overrideWithValue(apiClient),
      offlineDatabaseProvider.overrideWithValue(db),
      offlineStoreProvider.overrideWithValue(store),
      syncQueueProvider.overrideWithValue(syncQueue),
      connectivityMonitorProvider.overrideWithValue(connectivity),
      loggerProvider.overrideWithValue(
        ConsoleLogger(clock: clock, sink: (_) {}),
      ),
      metricsSinkProvider.overrideWithValue(metrics),
      elderIssuesRepositoryProvider.overrideWithValue(
        ElderIssuesRepository(
          client: apiClient,
          offlineStore: store,
          syncQueue: syncQueue,
          clock: clock,
          random: Random(42),
        ),
      ),
      elderUserProfileProvider.overrideWithValue(resolvedProfile),
      elderEffectiveModulesProvider.overrideWithValue(effectiveModules),
      ...extraOverrides,
    ];
  }

  /// Builds a real [GoRouter] + [ProviderScope] hosting [TicketsModule] routes
  /// plus `/ai` and `/lookup/entity/:id` target routes to verify navigation.
  Widget buildRouterApp({
    String initialLocation = '/tickets',
    ElderUserProfile? profile,
    bool includeProfile = true,
    List<ElderModuleStatus> effectiveModules = const <ElderModuleStatus>[
      ElderModuleStatus(
        name: 'tickets',
        title: 'Tickets',
        installed: true,
        licensed: true,
        tenantEnabled: true,
        effective: true,
      ),
    ],
    List<Override> extraOverrides = const <Override>[],
  }) {
    const module = TicketsModule();
    final routerProvider = Provider<GoRouter>((ref) {
      final router = GoRouter(
        initialLocation: initialLocation,
        routes: <RouteBase>[
          ...module.routes(ref),
          GoRoute(
            path: '/ai',
            builder: (context, state) {
              navigatedUris.add(state.uri.toString());
              final q = state.uri.queryParameters['q'] ?? '';
              return Scaffold(
                appBar: AppBar(title: const Text('Elder AI')),
                body: Text('AI_PROMPT:$q'),
              );
            },
          ),
          GoRoute(
            path: '/lookup/entity/:id',
            builder: (context, state) {
              navigatedUris.add(state.uri.toString());
              final id = state.pathParameters['id'] ?? '';
              return Scaffold(
                appBar: AppBar(title: const Text('Entity Lookup')),
                body: Text('ENTITY_LOOKUP:$id'),
              );
            },
          ),
        ],
      );
      ref.onDispose(router.dispose);
      return router;
    });
    return ProviderScope(
      key: ObjectKey(this),
      overrides: baseOverrides(
        profile: profile,
        includeProfile: includeProfile,
        effectiveModules: effectiveModules,
        extraOverrides: extraOverrides,
      ),
      child: Consumer(
        builder: (context, ref, _) {
          return MaterialApp.router(
            theme: PenguinTheme.dark(),
            routerConfig: ref.watch(routerProvider),
          );
        },
      ),
    );
  }
}

/// Recording [MetricsSink] used in ticket tests to verify non-PII metrics.
class RecordingMetricsSink implements MetricsSink {
  final List<({String name, num value, Map<String, Object?> attributes})>
  counters = <({String name, num value, Map<String, Object?> attributes})>[];

  @override
  void counter(
    String name,
    num value, {
    Map<String, Object?> attributes = const {},
  }) {
    counters.add((name: name, value: value, attributes: attributes));
  }

  @override
  void gauge(
    String name,
    num value, {
    Map<String, Object?> attributes = const {},
  }) {}

  @override
  void histogram(
    String name,
    num value, {
    Map<String, Object?> attributes = const {},
  }) {}
}
