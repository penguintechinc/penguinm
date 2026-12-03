import 'dart:convert';

import 'package:elder/features/ai/elder_ai_screen.dart';
import 'package:elder/features/auth/elder_login_screen.dart';
import 'package:elder/features/auth/elder_portal_auth_backend.dart';
import 'package:elder/features/lookup/lookup_screen.dart';
import 'package:elder/features/oncall/oncall_dashboard_screen.dart';
import 'package:elder/features/tickets/tickets_list_screen.dart';
import 'package:elder/manifest.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_app_shell/testing.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_telemetry/penguin_telemetry.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_update/penguin_update.dart';

import '../test/fixtures/elder_fixtures.dart';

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

class _ElderIntegrationApiClient extends http.BaseClient {
  _ElderIntegrationApiClient()
    : _scripted = ScriptedHttpClient(delayFn: (_) async {});

  final ScriptedHttpClient _scripted;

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
      if (path == '/api/v1/search/ai-research/config') {
        return (
          statusCode: 200,
          body: jsonEncode(ElderFixtures.aiResearchConfig()),
        );
      }
    }
    throw StateError(
      'Unexpected Elder integration request: $method ${request.url}',
    );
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

AppConfig _testConfig() => AppConfig(
  productKey: 'elder',
  appVersion: appVersion,
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('http://10.0.2.2:5000'),
  licenseServerUrl: 'https://license.penguintech.io',
);

String _buildJwt(DateTime exp) {
  const header = 'eyJhbGciOiJIUzI1NiJ9';
  final payloadMap = <String, Object?>{
    'sub': 'user-uuid-12',
    'iss': 'http://10.0.2.2:5000',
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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Elder integration tests', () {
    testWidgets(
      'boots via Bootstrap + ShellServices, logs in via ElderLoginScreen, navigates all 4 modules, and emits telemetry',
      (WidgetTester tester) async {
        final clock = FakeClock(DateTime.utc(2026, 11, 27, 12, 0));
        final config = _testConfig();
        final manifest = buildManifestFor(config: config);
        final exporter = InMemoryTelemetryExporter();
        final authHttp = ScriptedHttpClient(delayFn: (_) async {});
        final apiHttp = _ElderIntegrationApiClient();
        final authBackend = ElderPortalAuthBackend(
          apiBaseUrl: config.apiBaseUrl,
          client: authHttp,
          clock: clock,
        );
        final db = OfflineDatabase.inMemory();

        final bootstrap = await Bootstrap.run(
          manifest,
          services: ShellServices(
            connectivityMonitor: FakeConnectivityMonitor(
              ConnectivityStatus.online,
            ),
            authBackend: authBackend,
            telemetryExporter: exporter,
            flagCache: InMemoryFlagCache(),
            keyValueStore: InMemoryKeyValueStore(),
            offlineDatabase: db,
          ),
          overrides: [
            sessionStoreProvider.overrideWithValue(_InMemorySessionStore()),
            updateCheckerProvider.overrideWithValue(FakeUpdateChecker()),
          ],
        );

        final probe = ProviderContainer(overrides: bootstrap.overrides);
        final telemetry = probe.read(telemetryProvider);
        probe.dispose();

        try {
          await pumpPenguinApp(
            tester,
            manifest,
            overrides: [
              ...bootstrap.overrides,
              clockProvider.overrideWithValue(clock),
              apiClientProvider.overrideWith((ref) {
                final client = PenguinApiClient(
                  config: ref.read(appConfigProvider),
                  tokens: ref.watch(authControllerProvider.notifier),
                  metrics: ref.read(metricsSinkProvider),
                  traces: ref.read(traceSinkProvider),
                  log: ref.read(loggerProvider),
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
            ],
          );
          await tester.pumpAndSettle();

          // Unauthenticated -> ElderLoginScreen
          expect(find.byType(MaterialApp), findsOneWidget);
          expect(find.byType(ElderLoginScreen), findsOneWidget);
          expect(find.text('Sign in to Elder'), findsOneWidget);

          final jwt = _buildJwt(clock.now().add(const Duration(hours: 1)));
          authHttp.queueResponse(
            statusCode: 200,
            body: jsonEncode(<String, Object?>{
              'access_token': jwt,
              'refresh_token': 'rt-int-1',
              'expires_in': 3600,
            }),
          );

          await tester.enterText(
            find.byKey(const Key('emailField')),
            'alex@penguintech.io',
          );
          await tester.enterText(
            find.byKey(const Key('passwordField')),
            'integration-pass',
          );
          await tester.ensureVisible(find.byKey(const Key('signInButton')));
          await tester.tap(find.byKey(const Key('signInButton')));
          await tester.pumpAndSettle();

          // Authenticated -> /oncall
          expect(find.byType(ElderLoginScreen), findsNothing);
          expect(find.byType(OnCallDashboardScreen), findsOneWidget);
          expect(
            find.text('#101 Edge gateway TLS handshake spike in dal2'),
            findsOneWidget,
          );
          expect(authHttp.seenRequests, hasLength(1));

          final navFinder = find.byType(NavigationBar).evaluate().isNotEmpty
              ? find.byType(NavigationBar)
              : find.byType(NavigationRail);
          expect(navFinder, findsOneWidget);

          // /oncall -> /tickets
          await tester.tap(
            find.descendant(of: navFinder, matching: find.text('Tickets')),
          );
          await tester.pumpAndSettle();
          expect(find.byType(TicketsListScreen), findsOneWidget);
          expect(
            find.text('Edge gateway TLS handshake spike in dal2'),
            findsOneWidget,
          );

          // /tickets -> /ai
          await tester.tap(
            find.descendant(of: navFinder, matching: find.text('Elder AI')),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ElderAiScreen), findsOneWidget);
          expect(find.text('AI Research'), findsOneWidget);

          // /ai -> /lookup
          await tester.tap(
            find.descendant(of: navFinder, matching: find.text('Lookup')),
          );
          await tester.pumpAndSettle();
          expect(find.byType(LookupScreen), findsOneWidget);
          expect(find.byKey(const Key('lookupSearchField')), findsOneWidget);

          await telemetry.flush();
          exporter.expectHistogram(StandardMetrics.appStartupDuration);
          exporter.expectHistogram(StandardMetrics.routeLoadDuration);
        } finally {
          await telemetry.shutdown();
        }
      },
    );
  });
}
