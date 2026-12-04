import 'dart:convert';

import 'package:elder/features/tickets/helpdesk_detail_screen.dart';
import 'package:elder/features/tickets/issue_detail_screen.dart';
import 'package:elder/features/tickets/tickets_list_screen.dart';
import 'package:elder/features/tickets/tickets_module.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../fixtures/elder_fixtures.dart';
import 'tickets_test_harness.dart';

void main() {
  group('TicketsModule', () {
    test(
      'exposes module id, null flagKey, destination, and empty overrides',
      () {
        const module = TicketsModule();
        expect(module, isA<FeatureModule>());
        expect(module.id, 'tickets');
        expect(module.flagKey, isNull);
        expect(module.providerOverrides, isEmpty);
        expect(module.destinations, hasLength(1));
        expect(module.destinations.first.route, '/tickets');
        expect(module.destinations.first.label, 'Tickets');
        expect(
          module.destinations.first.icon,
          Icons.confirmation_number_outlined,
        );
        expect(
          module.destinations.first.selectedIcon,
          Icons.confirmation_number,
        );
      },
    );

    test('init completes cleanly and routes register /tickets tree', () async {
      const module = TicketsModule();
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final refProbe = Provider<Ref>((ref) => ref);
      final ref = container.read(refProbe);
      await expectLater(module.init(ref), completes);

      final routes = module.routes(ref);
      final paths = routes.whereType<GoRoute>().map((r) => r.path).toList();
      expect(paths, <String>[
        '/tickets',
        '/tickets/helpdesk/:id',
        '/tickets/:id',
      ]);
    });

    testWidgets(
      'navigates to /tickets, /tickets/:id, /tickets/helpdesk/:id and fails loud on non-numeric ids',
      (tester) async {
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.pumpWidget(harness.buildRouterApp());
        await tester.pumpAndSettle();

        expect(find.byType(TicketsListScreen), findsOneWidget);

        final routerContext = tester.element(find.byType(TicketsListScreen));

        // Navigate to /tickets/101
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueItem(id: 101)),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueCommentsResponse()),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueLinksResponse()),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueResourcesResponse()),
        );
        GoRouter.of(routerContext).go('/tickets/101');
        await tester.pumpAndSettle();
        expect(find.byType(IssueDetailScreen), findsOneWidget);
        expect(find.text('Incident #101'), findsOneWidget);

        // Navigate to /tickets/helpdesk/301
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem(id: 301)),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskStats()),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskMessagesPage()),
        );
        GoRouter.of(
          tester.element(find.byType(IssueDetailScreen)),
        ).go('/tickets/helpdesk/301');
        await tester.pumpAndSettle();
        expect(find.byType(HelpdeskDetailScreen), findsOneWidget);
        expect(find.text('Helpdesk #301'), findsOneWidget);

        // Non-numeric /tickets/:id fails loud with ErrorView.
        GoRouter.of(
          tester.element(find.byType(HelpdeskDetailScreen)),
        ).go('/tickets/not-a-number');
        await tester.pumpAndSettle();
        expect(find.byType(ErrorView), findsOneWidget);
        expect(find.textContaining('Invalid id'), findsOneWidget);

        // Non-numeric /tickets/helpdesk/:id fails loud with ErrorView.
        GoRouter.of(
          tester.element(find.byType(ErrorView)),
        ).go('/tickets/helpdesk/0');
        await tester.pumpAndSettle();
        expect(find.byType(ErrorView), findsOneWidget);
        expect(find.textContaining('Invalid id'), findsOneWidget);
      },
    );
  });
}
