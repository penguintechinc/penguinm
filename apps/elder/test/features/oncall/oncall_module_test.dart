import 'package:elder/features/oncall/oncall_dashboard_screen.dart';
import 'package:elder/features/oncall/oncall_module.dart';
import 'package:elder/features/oncall/rotation_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'oncall_test_harness.dart';

void main() {
  group('OnCallModule', () {
    test('exposes expected metadata, destination, and defaults', () {
      const module = OnCallModule();

      expect(module, isA<FeatureModule>());
      expect(module.id, 'oncall');
      expect(module.flagKey, isNull);
      expect(module.providerOverrides, isEmpty);
      expect(module.destinations, hasLength(1));

      final destination = module.destinations.single;
      expect(destination.route, '/oncall');
      expect(destination.label, 'On-Call');
      expect(destination.icon, Icons.notifications_active_outlined);
      expect(destination.selectedIcon, Icons.notifications_active);
    });

    test('init completes cleanly', () async {
      const module = OnCallModule();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final refProbe = Provider<Ref>((ref) => ref);
      final ref = container.read(refProbe);
      await expectLater(module.init(ref), completes);
    });

    test('routes registers /oncall and /oncall/rotations/:id', () {
      const module = OnCallModule();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final probe = Provider<List<RouteBase>>((ref) => module.routes(ref));
      final routes = container.read(probe).whereType<GoRoute>().toList();

      expect(
        routes.map((r) => r.path),
        containsAll(<String>['/oncall', '/oncall/rotations/:id']),
      );
    });

    testWidgets(
      'navigates to OnCallDashboardScreen, RotationDetailScreen, and ErrorView on bad IDs',
      (tester) async {
        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);
        h.queueDashboardSuccess();
        h.queueRotationDetailSuccess();

        const module = OnCallModule();
        late List<RouteBase> moduleRoutes;
        final container = ProviderContainer(overrides: h.buildOverrides());
        addTearDown(container.dispose);
        moduleRoutes = container.read(
          Provider<List<RouteBase>>((ref) => module.routes(ref)),
        );

        final router = GoRouter(
          initialLocation: '/oncall',
          routes: moduleRoutes,
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(h.buildRouterApp(router: router));
        await tester.pumpAndSettle();
        expect(find.byType(OnCallDashboardScreen), findsOneWidget);

        router.go('/oncall/rotations/11');
        await tester.pumpAndSettle();
        expect(find.byType(RotationDetailScreen), findsOneWidget);
        expect(find.text('Platform SRE Primary'), findsOneWidget);

        router.go('/oncall/rotations/not-a-number');
        await tester.pumpAndSettle();
        expect(find.byType(ErrorView), findsOneWidget);
        final errorView = tester.widget<ErrorView>(find.byType(ErrorView));
        expect(errorView.failure, isA<ValidationFailure>());
        expect(
          find.text('Invalid rotation ID. Please check and try again.'),
          findsOneWidget,
        );

        router.go('/oncall/rotations/0');
        await tester.pumpAndSettle();
        expect(find.byType(ErrorView), findsOneWidget);
      },
    );
  });
}
