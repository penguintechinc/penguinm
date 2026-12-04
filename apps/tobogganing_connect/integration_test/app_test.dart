import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_app_shell/testing.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_telemetry/penguin_telemetry.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_update/penguin_update.dart';
import 'package:tobogganing_connect/manifest.dart';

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

AppConfig _testConfig() => AppConfig(
  productKey: 'tobogganing',
  appVersion: appVersion,
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('http://10.0.2.2:5000'),
  licenseServerUrl: 'https://license.penguintech.io',
);

Session _testSession() => Session(
  accessToken: 'integration-test-token',
  expiresAt: DateTime.now().add(const Duration(hours: 1)),
  claims: JwtClaims.fromJson(const <String, Object?>{'roles': <String>[]}),
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Tobogganing Connect integration tests', () {
    testWidgets(
      'boots deterministically, shows login, and navigates to home on sign in',
      (WidgetTester tester) async {
        final config = _testConfig();
        final manifest = buildManifestFor(config: config);
        final exporter = InMemoryTelemetryExporter();
        final authBackend = FakeAuthBackend()
          ..queueLogin(Result.ok(_testSession()));
        final bootstrap = await Bootstrap.run(
          manifest,
          services: ShellServices(
            connectivityMonitor: FakeConnectivityMonitor(),
            authBackend: authBackend,
            telemetryExporter: exporter,
            flagCache: InMemoryFlagCache(),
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
            overrides: bootstrap.overrides,
          );
          await tester.pumpAndSettle();

          expect(find.byType(MaterialApp), findsOneWidget);
          expect(find.text('Continue to sign in'), findsOneWidget);

          await tester.tap(find.text('Continue to sign in'));
          await tester.pumpAndSettle();

          expect(find.text('Home'), findsWidgets);
          expect(find.text('Continue to sign in'), findsNothing);
          expect(authBackend.loginRequests, hasLength(1));

          await telemetry.flush();
          exporter.expectHistogram(StandardMetrics.appStartupDuration);
        } finally {
          await telemetry.shutdown();
        }
      },
    );
  });
}
