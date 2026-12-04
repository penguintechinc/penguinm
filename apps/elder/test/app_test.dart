import 'dart:convert';

import 'package:elder/features/ai/elder_ai_screen.dart';
import 'package:elder/features/auth/elder_login_screen.dart';
import 'package:elder/features/auth/elder_portal_auth_backend.dart';
import 'package:elder/features/lookup/lookup_screen.dart';
import 'package:elder/features/oncall/oncall_dashboard_screen.dart';
import 'package:elder/features/tickets/tickets_list_screen.dart';
import 'package:elder/main.dart';
import 'package:elder/manifest.dart';
import 'package:flutter/material.dart';
import 'package:flutter_libs/flutter_libs.dart' show ConsoleVersion;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderException;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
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

import 'fixtures/elder_fixtures.dart';

class _InMemorySessionStore extends SessionStore {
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

/// Routes Elder API requests deterministically through a real
/// [ScriptedHttpClient] so concurrent FutureProviders never fail on
/// microtask ordering while still exercising real HTTP serialization and
/// recording every request in [seenRequests].
class _ElderApiScriptedHttpClient extends http.BaseClient {
  _ElderApiScriptedHttpClient()
    : _scripted = ScriptedHttpClient(delayFn: (_) async {});

  final ScriptedHttpClient _scripted;

  List<http.Request> get seenRequests => _scripted.seenRequests;

  ({int statusCode, String body}) _routeResponse(http.BaseRequest request) {
    final path = request.url.path;
    final method = request.method.toUpperCase();
    if (method == 'GET') {
      if (path == '/api/v1/portal-auth/me') {
        return (
          statusCode: 200,
          body: jsonEncode(<String, Object?>{
            'id': '12',
            'username': 'arivera',
            'email': 'alex@penguintech.io',
            'fullName': 'Alex Rivera',
            'tenantId': 'tenant-1',
            'organizationId': '3',
            'organizationName': 'Core Infrastructure',
            'tenantRole': 'admin',
            'mfaEnabled': true,
          }),
        );
      }
      if (path == '/api/v1/modules') {
        return (
          statusCode: 200,
          body: jsonEncode(<String, Object?>{
            'modules': <Map<String, Object?>>[
              for (final module in const <({String name, String title})>[
                (name: 'oncall', title: 'On-Call'),
                (name: 'tickets', title: 'Tickets'),
                (name: 'helpdesk', title: 'Helpdesk'),
                (name: 'ai', title: 'Elder AI'),
                (name: 'lookup', title: 'Lookup'),
                (name: 'access_reviews', title: 'Access Reviews'),
                (name: 'webhooks_alerting', title: 'Webhooks & Alerting'),
              ])
                <String, Object?>{
                  'name': module.name,
                  'title': module.title,
                  'installed': true,
                  'licensed': true,
                  'tenantEnabled': true,
                  'effective': true,
                },
            ],
          }),
        );
      }
      if (path == '/api/v1/licensing/status') {
        return (
          statusCode: 200,
          body: jsonEncode(<String, Object?>{
            'tier': 'enterprise',
            'status': 'active',
            'domainBypass': false,
          }),
        );
      }
      if (path == '/api/v1/issues') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
      }
      if (path == '/api/v1/on-call/rotations') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.rotationsPage()),
        );
      }
      if (path == '/api/v1/on-call/rotations/current/organization/3') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.currentForOrgResponse()),
        );
      }
      if (path == '/api/v1/streams/my-approvals') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.streamApprovalsResponse()),
        );
      }
      if (path == '/api/v1/flows/promotions') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.flowPromotionsPage()),
        );
      }
      if (path == '/api/v1/group-membership/requests/pending') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.pendingAccessRequestsResponse()),
        );
      }
      if (path == '/api/v1/webhooks/alert-configurations') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.alertConfigurationsResponse()),
        );
      }
      if (path == '/api/v1/webhooks/notification-rules') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.notificationRulesResponse()),
        );
      }
      if (path == '/api/v1/helpdesk/tickets') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.helpdeskTicketsPage()),
        );
      }
      if (path == '/api/v1/search/ai-research/config') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.aiResearchConfig()),
        );
      }
      if (path == '/api/v1/ai/resources') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.aiResourcesPage()),
        );
      }
      if (path == '/api/v1/entities') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.entitiesPage()),
        );
      }
      if (path == '/api/v1/services') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.servicesPage()),
        );
      }
      if (path == '/api/v1/search') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.universalSearchResponse()),
        );
      }
    }
    throw StateError('Unexpected Elder API request: $method ${request.url}');
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final response = _routeResponse(request);
    _scripted.queueResponse(
      statusCode: response.statusCode,
      body: response.body,
    );
    return _scripted.send(request);
  }

  @override
  void close() => _scripted.close();
}

String _buildJwt(DateTime exp) {
  const header = 'eyJhbGciOiJIUzI1NiJ9';
  final payloadMap = <String, Object?>{
    'sub': 'user-uuid-12',
    'iss': 'https://api.elder.example',
    'aud': <String>['io.penguintech.elder'],
    'tenant': 'tenant-1',
    'scope': 'openid profile email',
    'exp': exp.millisecondsSinceEpoch ~/ 1000,
  };
  final payload = base64Url
      .encode(utf8.encode(jsonEncode(payloadMap)))
      .replaceAll('=', '');
  return '$header.$payload.sig';
}

typedef _ElderAppTestEnv = ({
  AppConfig config,
  AppManifest manifest,
  FakeClock clock,
  ScriptedHttpClient authHttp,
  _ElderApiScriptedHttpClient apiHttp,
  ElderPortalAuthBackend authBackend,
  InMemoryTelemetryExporter exporter,
  Telemetry telemetry,
  InMemoryKeyValueStore keyValueStore,
  _InMemorySessionStore sessionStore,
  List<Override> overrides,
});

Future<_ElderAppTestEnv> _createTestEnv({Uri? apiBaseUrl}) async {
  final clock = FakeClock(DateTime.utc(2026, 11, 27, 12, 0));
  final config = AppConfig(
    productKey: 'elder',
    appVersion: appVersion,
    environment: PenguinEnvironment.prealpha,
    apiBaseUrl: apiBaseUrl ?? Uri.parse('https://api.elder.example'),
    licenseServerUrl: 'https://license.penguintech.io',
  );
  final manifest = buildManifestFor(config: config);
  final exporter = InMemoryTelemetryExporter();
  final telemetry = await Telemetry.start(
    TelemetryConfig.fromAppConfig(config),
    exporter: exporter,
  );
  final featureFlags = FeatureFlags(
    config: FlagsConfig.fromAppConfig(config),
    flags: FakeFlagSource(),
    license: FakeLicenseSource(),
    cache: InMemoryFlagCache(),
    log: telemetry.logger,
    clock: clock,
  );
  await featureFlags.initialize(distinctId: 'elder');

  final authHttp = ScriptedHttpClient(delayFn: (_) async {});
  final apiHttp = _ElderApiScriptedHttpClient();
  final authBackend = ElderPortalAuthBackend(
    apiBaseUrl: config.apiBaseUrl,
    client: authHttp,
    clock: clock,
    logger: telemetry.logger,
  );
  final keyValueStore = InMemoryKeyValueStore();
  final sessionStore = _InMemorySessionStore();

  final overrides = <Override>[
    clockProvider.overrideWithValue(clock),
    initialAppConfigProvider.overrideWithValue(config),
    keyValueStoreProvider.overrideWithValue(keyValueStore),
    telemetryProvider.overrideWithValue(telemetry),
    loggerProvider.overrideWithValue(telemetry.logger),
    metricsSinkProvider.overrideWithValue(
      TelemetryMetricsSink(telemetry.meter),
    ),
    traceSinkProvider.overrideWithValue(TelemetryTraceSink(telemetry.tracer)),
    featureFlagsProvider.overrideWith((ref) {
      ref.onDispose(featureFlags.dispose);
      return featureFlags;
    }),
    authBackendProvider.overrideWithValue(authBackend),
    sessionStoreProvider.overrideWithValue(sessionStore),
    apiClientProvider.overrideWith((ref) {
      final client = PenguinApiClient(
        config: ref.read(appConfigProvider),
        tokens: ref.watch(authControllerProvider.notifier),
        metrics: ref.read(metricsSinkProvider),
        traces: ref.read(traceSinkProvider),
        log: telemetry.logger,
        inner: apiHttp,
        retry: const RetryPolicy(maxAttempts: 1, jitter: false),
      );
      ref.listen(
        appConfigProvider,
        (_, next) => client.setBaseUrl(next.apiBaseUrl),
      );
      ref.onDispose(client.close);
      return client;
    }),
    connectivityMonitorProvider.overrideWithValue(
      FakeConnectivityMonitor(ConnectivityStatus.online),
    ),
    updateCheckerProvider.overrideWithValue(FakeUpdateChecker()),
  ];

  return (
    config: config,
    manifest: manifest,
    clock: clock,
    authHttp: authHttp,
    apiHttp: apiHttp,
    authBackend: authBackend,
    exporter: exporter,
    telemetry: telemetry,
    keyValueStore: keyValueStore,
    sessionStore: sessionStore,
    overrides: overrides,
  );
}

Future<void> _signInViaElderLoginScreen(
  WidgetTester tester,
  _ElderAppTestEnv env,
) async {
  final jwt = _buildJwt(env.clock.now().add(const Duration(hours: 1)));
  env.authHttp.queueResponse(
    statusCode: 200,
    body: jsonEncode(<String, Object?>{
      'access_token': jwt,
      'refresh_token': 'rt-elder-e2e',
      'expires_in': 3600,
    }),
  );

  await tester.enterText(
    find.byKey(const Key('emailField')),
    'alex@penguintech.io',
  );
  await tester.enterText(
    find.byKey(const Key('passwordField')),
    'correct-horse-battery',
  );
  await tester.ensureVisible(find.byKey(const Key('signInButton')));
  await tester.tap(find.byKey(const Key('signInButton')));
  await tester.pumpAndSettle();
}

Future<void> _exerciseAllTabs(
  WidgetTester tester, {
  required bool isTablet,
}) async {
  final navContainer = isTablet
      ? find.byType(NavigationRail)
      : find.byType(NavigationBar);
  expect(navContainer, findsOneWidget);

  // Landed on /oncall
  expect(find.byType(OnCallDashboardScreen), findsOneWidget);
  expect(
    find.text('#101 Edge gateway TLS handshake spike in dal2'),
    findsOneWidget,
  );
  expect(find.text('Platform SRE Primary'), findsOneWidget);
  if (isTablet) {
    expect(find.byKey(const Key('oncallTabletColumns')), findsOneWidget);
  } else {
    expect(find.byKey(const Key('oncallPhoneColumn')), findsOneWidget);
  }
  expect(tester.takeException(), isNull);

  // Switch to /tickets
  await tester.tap(
    find.descendant(of: navContainer, matching: find.text('Tickets')),
  );
  await tester.pumpAndSettle();
  expect(find.byType(TicketsListScreen), findsOneWidget);
  expect(find.text('Edge gateway TLS handshake spike in dal2'), findsOneWidget);
  expect(find.text('Helpdesk'), findsOneWidget);
  if (isTablet) {
    expect(find.text('Select a ticket to inspect'), findsOneWidget);
  }
  expect(tester.takeException(), isNull);

  // Switch to /ai
  await tester.tap(
    find.descendant(of: navContainer, matching: find.text('Elder AI')),
  );
  await tester.pumpAndSettle();
  expect(find.byType(ElderAiScreen), findsOneWidget);
  expect(find.text('AI Research'), findsOneWidget);
  expect(find.text('AI Inventory'), findsOneWidget);
  expect(tester.takeException(), isNull);

  // Switch to /lookup
  await tester.tap(
    find.descendant(of: navContainer, matching: find.text('Lookup')),
  );
  await tester.pumpAndSettle();
  expect(find.byType(LookupScreen), findsOneWidget);
  expect(find.byKey(const Key('lookupSearchField')), findsOneWidget);
  if (isTablet) {
    expect(
      find.text('Select a resource from the list to inspect details'),
      findsOneWidget,
    );
  }
  expect(tester.takeException(), isNull);

  // Switch back to /oncall
  await tester.tap(
    find.descendant(of: navContainer, matching: find.text('On-Call')),
  );
  await tester.pumpAndSettle();
  expect(find.byType(OnCallDashboardScreen), findsOneWidget);
  expect(tester.takeException(), isNull);
}

void main() {
  group('Elder app end-to-end flows', () {
    testWidgets(
      'unauthenticated boot redirects to ElderLoginScreen, logs in with MFA, switches all 4 tabs on phone (390x844), and emits telemetry',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final env = await _createTestEnv();
        try {
          await pumpPenguinApp(tester, env.manifest, overrides: env.overrides);
          await tester.pumpAndSettle();

          // Unauthenticated boot redirects to ElderLoginScreen.
          expect(find.byType(ElderLoginScreen), findsOneWidget);
          expect(find.text('Sign in to Elder'), findsOneWidget);
          expect(find.byType(OnCallDashboardScreen), findsNothing);
          expect(find.byType(ConsoleVersion), findsOneWidget);

          // Exercise 2-step MFA login via real ElderPortalAuthBackend.
          final jwt = _buildJwt(env.clock.now().add(const Duration(hours: 1)));
          env.authHttp.queueResponse(
            statusCode: 200,
            body: jsonEncode(<String, Object?>{
              'mfaRequired': true,
              'mfa_challenge': 'chal-app-e2e',
              'expires_in': 300,
            }),
          );
          env.authHttp.queueResponse(
            statusCode: 200,
            body: jsonEncode(<String, Object?>{
              'access_token': jwt,
              'refresh_token': 'rt-mfa-e2e',
              'expires_in': 3600,
            }),
          );

          await tester.enterText(
            find.byKey(const Key('emailField')),
            'alex@penguintech.io',
          );
          await tester.enterText(
            find.byKey(const Key('passwordField')),
            'hunter2-elder',
          );
          await tester.ensureVisible(find.byKey(const Key('signInButton')));
          await tester.tap(find.byKey(const Key('signInButton')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('mfaChallengeSection')), findsOneWidget);
          await tester.enterText(
            find.byKey(const Key('mfaCodeField')),
            '654321',
          );
          await tester.ensureVisible(find.byKey(const Key('verifyMfaButton')));
          await tester.tap(find.byKey(const Key('verifyMfaButton')));
          await tester.pumpAndSettle();

          expect(find.byType(ElderLoginScreen), findsNothing);
          expect(env.authHttp.seenRequests, hasLength(2));
          expect(
            env.authHttp.seenRequests[0].url.path,
            '/api/v1/portal-auth/login',
          );
          expect(
            env.authHttp.seenRequests[1].url.path,
            '/api/v1/portal-auth/mfa/verify',
          );

          await _exerciseAllTabs(tester, isTablet: false);

          await env.telemetry.flush();
          env.exporter.expectHistogram(StandardMetrics.appStartupDuration);
          env.exporter.expectHistogram(StandardMetrics.routeLoadDuration);
          expect(env.exporter.spans.any((s) => s.name == 'route.load'), isTrue);
        } finally {
          await env.telemetry.shutdown();
        }
      },
    );

    testWidgets(
      'logs in directly and switches all 4 tabs on tablet (840x1100) without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(840, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final env = await _createTestEnv();
        try {
          await pumpPenguinApp(tester, env.manifest, overrides: env.overrides);
          await tester.pumpAndSettle();

          expect(find.byType(ElderLoginScreen), findsOneWidget);
          await _signInViaElderLoginScreen(tester, env);

          expect(find.byType(ElderLoginScreen), findsNothing);
          await _exerciseAllTabs(tester, isTablet: true);

          await env.telemetry.flush();
          env.exporter.expectHistogram(StandardMetrics.appStartupDuration);
          env.exporter.expectHistogram(StandardMetrics.routeLoadDuration);
        } finally {
          await env.telemetry.shutdown();
        }
      },
    );

    testWidgets(
      'main buildElderShellServices shares ElderPortalAuthBackend and syncs with AppConfigController.setApiBaseUrl',
      (tester) async {
        final env = await _createTestEnv();
        try {
          // Verify main.dart helper constructs ElderPortalAuthBackend wired to config.
          final services = buildElderShellServices(env.manifest);
          expect(services.authBackend, isA<ElderPortalAuthBackend>());
          final constructedBackend =
              services.authBackend! as ElderPortalAuthBackend;
          expect(constructedBackend.apiBaseUrl, env.config.apiBaseUrl);
          constructedBackend.close();

          // Verify elderPortalAuthBackendProvider throws loudly if overridden with non-Elder backend.
          final badContainer = ProviderContainer(
            overrides: [
              initialAppConfigProvider.overrideWithValue(env.config),
              keyValueStoreProvider.overrideWithValue(env.keyValueStore),
              authBackendProvider.overrideWithValue(FakeAuthBackend()),
            ],
          );
          addTearDown(badContainer.dispose);
          expect(
            () => badContainer.read(elderPortalAuthBackendProvider),
            throwsA(
              isA<ProviderException>().having(
                (e) => e.exception,
                'exception',
                isA<StateError>(),
              ),
            ),
          );

          // Verify initial persisted URL mismatch syncs ElderPortalAuthBackend on mount,
          // and runtime AppConfigController.setApiBaseUrl keeps it synced.
          final persistedUrl = Uri.parse('https://persisted.elder.local');
          final staleBackend = ElderPortalAuthBackend(
            apiBaseUrl: Uri.parse('https://buildtime.elder.local'),
            client: env.authHttp,
            clock: env.clock,
            logger: env.telemetry.logger,
          );
          final syncedEnv = await _createTestEnv(apiBaseUrl: persistedUrl);
          try {
            final overrides = <Override>[
              ...syncedEnv.overrides.where(
                // ignore: invalid_use_of_visible_for_testing_member
                (o) => o.origin != authBackendProvider,
              ),
              authBackendProvider.overrideWithValue(staleBackend),
            ];
            await pumpPenguinApp(
              tester,
              syncedEnv.manifest,
              overrides: overrides,
            );
            await tester.pumpAndSettle();

            expect(staleBackend.apiBaseUrl, persistedUrl);

            final container = ProviderScope.containerOf(
              tester.element(find.byType(ElderLoginScreen)),
              listen: false,
            );
            expect(
              container.read(elderPortalAuthBackendProvider),
              same(staleBackend),
            );

            final switchedUrl = Uri.parse(
              'https://switched.elder.local/portal',
            );
            await container
                .read(appConfigProvider.notifier)
                .setApiBaseUrl(switchedUrl);
            await tester.pumpAndSettle();

            expect(staleBackend.apiBaseUrl, switchedUrl);
          } finally {
            await syncedEnv.telemetry.shutdown();
          }
        } finally {
          await env.telemetry.shutdown();
        }
      },
    );
  });
}
