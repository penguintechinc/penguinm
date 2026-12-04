import 'dart:convert';

import 'package:elder/features/ai/ai_module.dart';
import 'package:elder/features/ai/elder_ai_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_testing/penguin_testing.dart';

import '../../fixtures/elder_fixtures.dart';

void main() {
  group('AiModule', () {
    test('implements FeatureModule with ungated ai metadata', () {
      const module = AiModule();
      expect(module, isA<FeatureModule>());
      expect(module.id, 'ai');
      expect(module.flagKey, isNull);
      expect(module.providerOverrides, isEmpty);
    });

    test('exposes Elder AI navigation destination at /ai', () {
      const module = AiModule();
      expect(module.destinations, hasLength(1));
      final destination = module.destinations.single;
      expect(destination.route, '/ai');
      expect(destination.label, 'Elder AI');
      expect(destination.icon, Icons.auto_awesome_outlined);
      expect(destination.selectedIcon, Icons.auto_awesome);
    });

    test('registers /ai GoRoute and init completes cleanly', () async {
      const module = AiModule();
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final routesProbe = Provider<List<RouteBase>>(
        (ref) => module.routes(ref),
      );
      final routes = container.read(routesProbe);
      expect(routes, hasLength(1));
      final aiRoute = routes.single as GoRoute;
      expect(aiRoute.path, '/ai');

      final refProbe = Provider<Ref>((ref) => ref);
      final ref = container.read(refProbe);
      await expectLater(module.init(ref), completes);
    });

    testWidgets('wires query params q and tab into ElderAiScreen', (
      tester,
    ) async {
      const module = AiModule();
      final httpClient = ScriptedHttpClient(delayFn: (_) async {})
        ..queueResponse(body: jsonEncode(ElderFixtures.aiResourcesPage()));
      final apiClient = PenguinApiClient(
        config: AppConfig(
          productKey: 'elder',
          appVersion: '4.0.0',
          environment: PenguinEnvironment.prealpha,
          apiBaseUrl: Uri.parse('https://elder.test.local'),
          licenseServerUrl: 'https://license.penguintech.io',
        ),
        tokens: FakeTokenProvider(initialToken: 'test-elder-jwt'),
        inner: httpClient,
        retry: const RetryPolicy(maxAttempts: 1, jitter: false),
      );
      final db = OfflineDatabase.inMemory();
      final container = ProviderContainer(
        overrides: <Override>[
          apiClientProvider.overrideWithValue(apiClient),
          offlineDatabaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(() {
        container.dispose();
        apiClient.close();
        db.close();
      });

      final probe = Provider<List<RouteBase>>((ref) => module.routes(ref));
      final goRoute = container.read(probe).single as GoRoute;
      final router = GoRouter(
        initialLocation: '/ai?q=Check+Envoy&tab=inventory',
        routes: <RouteBase>[goRoute],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      final screen = tester.widget<ElderAiScreen>(find.byType(ElderAiScreen));
      expect(screen.initialQuery, 'Check Envoy');
      expect(screen.initialTab, 'inventory');
    });
  });
}
