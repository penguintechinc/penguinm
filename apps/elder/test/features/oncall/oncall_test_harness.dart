import 'dart:convert';

import 'package:elder/features/auth/elder_modules_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_core/api.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/flags.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_core/ui.dart';

import '../../fixtures/elder_fixtures.dart';

/// Test harness wiring real [PenguinApiClient], [ScriptedHttpClient],
/// [OfflineDatabase.inMemory], [SqliteOfflineStore], [FakeClock], and
/// [FeatureFlags] for Elder On-Call tests.
class OnCallTestHarness {
  OnCallTestHarness._({
    required this.httpClient,
    required this.apiClient,
    required this.db,
    required this.store,
    required this.clock,
    required this.connectivity,
    required this.tokens,
    required this.flagSource,
    required this.featureFlags,
    required this.profile,
    required this.modules,
  });

  /// Creates an initialized [OnCallTestHarness] ready for Riverpod or widget
  /// testing.
  static Future<OnCallTestHarness> create({
    DateTime? now,
    String organizationId = '3',
    bool accessReviewsEffective = true,
    bool webhooksAlertingEffective = true,
    bool enableBetaActions = false,
  }) async {
    final clock = FakeClock(now ?? DateTime.utc(2026, 11, 27, 10, 0));
    final httpClient = ScriptedHttpClient(delayFn: (_) async {});
    final connectivity = FakeConnectivityMonitor(ConnectivityStatus.online);
    final db = OfflineDatabase.inMemory();
    final store = SqliteOfflineStore(db, clock: clock);
    final tokens = FakeTokenProvider(initialToken: 'test-elder-jwt');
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
    final logger = ConsoleLogger(clock: clock, sink: (_) {});
    final flagSource = FakeFlagSource(
      initialResult: Result.ok(<String, Object?>{
        'elder.mobile-beta-actions': enableBetaActions,
      }),
    );
    final featureFlags = FeatureFlags(
      config: FlagsConfig(
        productKey: 'elder',
        posthogHost: 'https://posthog.test.local',
        posthogProjectKey: 'phc_test_key',
        licenseServerUrl: Uri.parse('https://license.penguintech.io'),
      ),
      flags: flagSource,
      license: FakeLicenseSource(),
      cache: InMemoryFlagCache(),
      log: logger,
      clock: clock,
    );
    await featureFlags.initialize(distinctId: 'user-12');
    await featureFlags.refresh(distinctId: 'user-12');

    final profile = ElderUserProfile(
      id: 'user-uuid-12',
      username: 'arivera',
      email: 'alex@penguintech.io',
      fullName: 'Alex Rivera',
      tenantId: 'tenant-1',
      organizationId: organizationId,
      organizationName: 'Core Infrastructure',
      tenantRole: 'admin',
      mfaEnabled: true,
    );

    final modules = <ElderModuleStatus>[
      const ElderModuleStatus(
        name: 'oncall',
        title: 'On-Call',
        installed: true,
        licensed: true,
        tenantEnabled: true,
        effective: true,
      ),
      ElderModuleStatus(
        name: 'access_reviews',
        title: 'Access Reviews',
        installed: true,
        licensed: true,
        tenantEnabled: accessReviewsEffective,
        effective: accessReviewsEffective,
      ),
      ElderModuleStatus(
        name: 'webhooks_alerting',
        title: 'Webhooks & Alerting',
        installed: true,
        licensed: true,
        tenantEnabled: webhooksAlertingEffective,
        effective: webhooksAlertingEffective,
      ),
    ];

    return OnCallTestHarness._(
      httpClient: httpClient,
      apiClient: apiClient,
      db: db,
      store: store,
      clock: clock,
      connectivity: connectivity,
      tokens: tokens,
      flagSource: flagSource,
      featureFlags: featureFlags,
      profile: profile,
      modules: List<ElderModuleStatus>.unmodifiable(modules),
    );
  }

  /// Scripted HTTP client recording requests and returning queued fixtures.
  final ScriptedHttpClient httpClient;

  /// Real API client wired to [httpClient].
  final PenguinApiClient apiClient;

  /// In-memory SQLite database backing [store].
  final OfflineDatabase db;

  /// Real SQLite offline cache store.
  final SqliteOfflineStore store;

  /// Controllable test clock for deterministic cache ages and SLA labels.
  final FakeClock clock;

  /// Fake connectivity monitor.
  final FakeConnectivityMonitor connectivity;

  /// Fake OIDC token provider.
  final FakeTokenProvider tokens;

  /// Controllable PostHog flag source backing [featureFlags].
  final FakeFlagSource flagSource;

  /// Real [FeatureFlags] instance used by [FeatureGate].
  final FeatureFlags featureFlags;

  /// Signed-in profile fixture.
  final ElderUserProfile profile;

  /// Module visibility fixture list.
  final List<ElderModuleStatus> modules;

  /// Riverpod overrides for testing providers and screens directly.
  List<Override> buildOverrides({
    ElderUserProfile? overrideProfile,
    List<ElderModuleStatus>? overrideModules,
    bool omitProfile = false,
  }) {
    final effectiveProfile = omitProfile ? null : (overrideProfile ?? profile);
    final effectiveModules = overrideModules ?? modules;
    final bootstrapInfo = effectiveProfile == null
        ? null
        : ElderBootstrapInfo(
            profile: effectiveProfile,
            modules: effectiveModules,
          );
    return <Override>[
      apiClientProvider.overrideWithValue(apiClient),
      offlineDatabaseProvider.overrideWithValue(db),
      offlineStoreProvider.overrideWithValue(store),
      connectivityMonitorProvider.overrideWithValue(connectivity),
      clockProvider.overrideWithValue(clock),
      featureFlagsProvider.overrideWithValue(featureFlags),
      elderBootstrapInfoProvider.overrideWith((ref) async => bootstrapInfo),
      elderUserProfileProvider.overrideWithValue(effectiveProfile),
      elderEffectiveModulesProvider.overrideWithValue(
        effectiveModules.where((m) => m.effective).toList(growable: false),
      ),
    ];
  }

  /// Queues the standard dashboard initial load responses in the exact order
  /// `OnCallDashboardScreen` initiates them.
  void queueDashboardSuccess({
    bool withOrgId = true,
    bool accessReviewsEffective = true,
    bool webhooksAlertingEffective = true,
    Map<String, Object?>? issuesJson,
    Map<String, Object?>? rotationsJson,
    Map<String, Object?>? currentOrgJson,
    Map<String, Object?>? streamApprovalsJson,
    Map<String, Object?>? flowPromotionsJson,
    Map<String, Object?>? accessRequestsJson,
    Map<String, Object?>? alertConfigsJson,
    Map<String, Object?>? notificationRulesJson,
  }) {
    httpClient.queueResponse(
      body: jsonEncode(issuesJson ?? ElderFixtures.issuesListPage()),
    );
    httpClient.queueResponse(
      body: jsonEncode(rotationsJson ?? ElderFixtures.rotationsPage()),
    );
    httpClient.queueResponse(
      body: jsonEncode(
        streamApprovalsJson ?? ElderFixtures.streamApprovalsResponse(),
      ),
    );
    httpClient.queueResponse(
      body: jsonEncode(
        flowPromotionsJson ?? ElderFixtures.flowPromotionsPage(),
      ),
    );
    if (accessReviewsEffective) {
      httpClient.queueResponse(
        body: jsonEncode(
          accessRequestsJson ?? ElderFixtures.pendingAccessRequestsResponse(),
        ),
      );
    }
    if (webhooksAlertingEffective) {
      httpClient.queueResponse(
        body: jsonEncode(
          alertConfigsJson ?? ElderFixtures.alertConfigurationsResponse(),
        ),
      );
      httpClient.queueResponse(
        body: jsonEncode(
          notificationRulesJson ?? ElderFixtures.notificationRulesResponse(),
        ),
      );
    }
    if (withOrgId) {
      httpClient.queueResponse(
        body: jsonEncode(
          currentOrgJson ?? ElderFixtures.currentForOrgResponse(),
        ),
      );
    } else {
      httpClient.queueResponse(
        body: jsonEncode(ElderFixtures.rotationDetail()),
      );
      httpClient.queueResponse(
        body: jsonEncode(ElderFixtures.rotationDetail()),
      );
      httpClient.queueResponse(
        body: jsonEncode(ElderFixtures.rotationDetail()),
      );
    }
  }

  /// Queues `NetworkFailure` errors for all dashboard requests to simulate
  /// offline mode.
  void queueDashboardNetworkErrors({
    bool withOrgId = true,
    bool accessReviewsEffective = true,
    bool webhooksAlertingEffective = true,
  }) {
    httpClient.queueError(http.ClientException('Offline'));
    httpClient.queueError(http.ClientException('Offline'));
    httpClient.queueError(http.ClientException('Offline'));
    httpClient.queueError(http.ClientException('Offline'));
    if (accessReviewsEffective) {
      httpClient.queueError(http.ClientException('Offline'));
    }
    if (webhooksAlertingEffective) {
      httpClient.queueError(http.ClientException('Offline'));
      httpClient.queueError(http.ClientException('Offline'));
    }
    if (withOrgId) {
      httpClient.queueError(http.ClientException('Offline'));
    } else {
      httpClient.queueError(http.ClientException('Offline'));
      httpClient.queueError(http.ClientException('Offline'));
      httpClient.queueError(http.ClientException('Offline'));
    }
  }

  /// Queues standard `RotationDetailScreen` responses in initiation order.
  void queueRotationDetailSuccess({
    Map<String, Object?>? detailJson,
    Map<String, Object?>? overridesJson,
    Map<String, Object?>? escalationsJson,
    Map<String, Object?>? historyJson,
  }) {
    httpClient.queueResponse(
      body: jsonEncode(detailJson ?? ElderFixtures.rotationDetail()),
    );
    httpClient.queueResponse(
      body: jsonEncode(overridesJson ?? ElderFixtures.overridesPage()),
    );
    httpClient.queueResponse(
      body: jsonEncode(escalationsJson ?? ElderFixtures.escalationsPage()),
    );
    httpClient.queueResponse(
      body: jsonEncode(historyJson ?? ElderFixtures.shiftsHistoryPage()),
    );
  }

  /// Wraps a `GoRouter` inside [ProviderScope] with [PenguinTheme.dark].
  Widget buildRouterApp({
    required GoRouter router,
    List<Override> extraOverrides = const <Override>[],
  }) {
    return ProviderScope(
      overrides: <Override>[...buildOverrides(), ...extraOverrides],
      child: MaterialApp.router(
        theme: PenguinTheme.dark(),
        routerConfig: router,
      ),
    );
  }

  /// Disposes all resources held by this harness.
  Future<void> dispose() async {
    featureFlags.dispose();
    await connectivity.dispose();
    await tokens.dispose();
    apiClient.close();
    db.close();
  }
}
