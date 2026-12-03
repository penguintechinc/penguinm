import 'dart:convert';
import 'dart:io';

import 'package:elder/features/auth/elder_modules_repository.dart';
import 'package:elder/features/tickets/helpdesk_detail_screen.dart';
import 'package:elder/features/tickets/issue_detail_screen.dart';
import 'package:elder/features/tickets/tickets_list_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_offline/penguin_offline.dart';

import '../../fixtures/elder_fixtures.dart';
import 'tickets_test_harness.dart';

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void _setTabletViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(840, 1100);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

const List<ElderModuleStatus> _withHelpdeskModules = <ElderModuleStatus>[
  ElderModuleStatus(
    name: 'tickets',
    title: 'Tickets',
    installed: true,
    licensed: true,
    tenantEnabled: true,
    effective: true,
  ),
  ElderModuleStatus(
    name: 'helpdesk',
    title: 'Helpdesk',
    installed: true,
    licensed: true,
    tenantEnabled: true,
    effective: true,
  ),
];

const List<ElderModuleStatus> _withoutHelpdeskModules = <ElderModuleStatus>[
  ElderModuleStatus(
    name: 'tickets',
    title: 'Tickets',
    installed: true,
    licensed: true,
    tenantEnabled: true,
    effective: true,
  ),
  ElderModuleStatus(
    name: 'helpdesk',
    title: 'Helpdesk',
    installed: true,
    licensed: false,
    tenantEnabled: true,
    effective: false,
  ),
];

void main() {
  group('TicketsListScreen', () {
    testWidgets(
      'gates Helpdesk segment on effective module, switches Incidents/Issues/Helpdesk on phone (390x844)',
      (tester) async {
        _setPhoneViewport(tester);
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        // First mount without effective helpdesk module.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.pumpWidget(
          harness.buildRouterApp(effectiveModules: _withoutHelpdeskModules),
        );
        await tester.pumpAndSettle();

        expect(find.text('Incidents'), findsOneWidget);
        expect(find.text('Issues'), findsOneWidget);
        expect(find.text('Helpdesk'), findsNothing);
        // Incidents shows #101.
        expect(
          find.text('Edge gateway TLS handshake spike in dal2'),
          findsOneWidget,
        );
        expect(find.text('Rotate expired staging SPIRE bundle'), findsNothing);

        // Switch to Issues -> shows #102 & #103 without extra HTTP calls.
        await tester.tap(find.text('Issues'));
        await tester.pumpAndSettle();
        expect(
          find.text('Rotate expired staging SPIRE bundle'),
          findsOneWidget,
        );
        expect(
          find.text('Fix webhook retry backoff jitter on timeout'),
          findsOneWidget,
        );
        expect(
          find.text('Edge gateway TLS handshake spike in dal2'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'shows Helpdesk segment when effective, navigates on phone tap for issue and helpdesk',
      (tester) async {
        _setPhoneViewport(tester);
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.pumpWidget(
          harness.buildRouterApp(effectiveModules: _withHelpdeskModules),
        );
        await tester.pumpAndSettle();

        expect(find.text('Helpdesk'), findsOneWidget);

        // Tap incident #101 on phone -> navigates to /tickets/101.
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
        await tester.tap(find.byKey(const ValueKey<String>('issue-card-101')));
        await tester.pumpAndSettle();
        expect(find.byType(IssueDetailScreen), findsOneWidget);

        // Go back to list and switch to Helpdesk segment.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(TicketsListScreen), findsOneWidget);

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketsPage()),
        );
        await tester.tap(find.text('Helpdesk'));
        await tester.pumpAndSettle();
        expect(
          find.text('VPN split-tunnel route fails on Ubuntu 24.04 client'),
          findsOneWidget,
        );

        // Tap helpdesk #301 on phone -> navigates to /tickets/helpdesk/301.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem(id: 301)),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskStats()),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskMessagesPage()),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('helpdesk-card-301')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(HelpdeskDetailScreen), findsOneWidget);
      },
    );

    testWidgets(
      'supports searchIssues (UPPERCASE normalization), status/priority/assignedToMe filters, and offline StaleDataChip',
      (tester) async {
        _setPhoneViewport(tester);
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.pumpWidget(
          harness.buildRouterApp(effectiveModules: _withHelpdeskModules),
        );
        await tester.pumpAndSettle();

        // Filter by Status=open -> issuesListProvider fetches status=open.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('filter-status-open')),
        );
        await tester.pumpAndSettle();
        expect(
          harness.httpClient.seenRequests.last.url.queryParameters['status'],
          'open',
        );

        // Clear status filter then filter by Priority=critical & Assigned to me.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('filter-status-open')),
        );
        await tester.pumpAndSettle();

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('filter-priority-critical')),
        );
        await tester.pumpAndSettle();
        expect(
          harness.httpClient.seenRequests.last.url.queryParameters['priority'],
          'critical',
        );

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('filter-assigned-to-me')),
        );
        await tester.pumpAndSettle();
        expect(
          harness
              .httpClient
              .seenRequests
              .last
              .url
              .queryParameters['assignee_id'],
          '12',
        );

        // Reset priority + assignedToMe and search via /api/v1/search/issues.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('filter-priority-critical')),
        );
        await tester.pumpAndSettle();

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('filter-assigned-to-me')),
        );
        await tester.pumpAndSettle();

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.searchIssuesResponse()),
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('tickets-search-input')),
          'dns',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('tickets-search-submit')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Core DNS UDP packet drops on k8s3-worker'),
          findsOneWidget,
        );
        expect(find.text('Critical'), findsNWidgets(2));
        expect(find.text('Open'), findsAtLeastNWidgets(2));

        // Clear search and test offline cached fallback + StaleDataChip.
        harness.clock.advance(const Duration(minutes: 15));
        harness.httpClient.queueError(const SocketException('offline'));
        await tester.tap(find.byTooltip('Clear search'));
        await tester.pumpAndSettle();

        expect(find.byType(StaleDataChip), findsOneWidget);
        expect(find.text('Last synced 15m ago'), findsOneWidget);
      },
    );

    testWidgets(
      'tablet master-detail (840x1100) embeds IssueDetailBody and HelpdeskDetailBody in right pane',
      (tester) async {
        _setTabletViewport(tester);
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.pumpWidget(
          harness.buildRouterApp(effectiveModules: _withHelpdeskModules),
        );
        await tester.pumpAndSettle();

        expect(find.text('Select a ticket to inspect'), findsOneWidget);

        // Select incident #101 -> loads IssueDetailBody inside right pane.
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
        await tester.tap(find.byKey(const ValueKey<String>('issue-card-101')));
        await tester.pumpAndSettle();

        expect(find.byType(IssueDetailBody), findsOneWidget);
        expect(find.byType(IssueDetailScreen), findsNothing);
        expect(find.text('Summarize & triage'), findsOneWidget);

        // Switch to Helpdesk and select ticket #301 -> HelpdeskDetailBody renders in right pane.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketsPage()),
        );
        await tester.tap(find.text('Helpdesk'));
        await tester.pumpAndSettle();
        expect(
          find.text('Select a helpdesk ticket to inspect'),
          findsOneWidget,
        );

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem(id: 301)),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskStats()),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskMessagesPage()),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('helpdesk-card-301')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(HelpdeskDetailBody), findsOneWidget);
        expect(find.byType(HelpdeskDetailScreen), findsNothing);
        expect(find.text('Helpdesk SLA Stats'), findsOneWidget);
      },
    );

    testWidgets(
      'FAB creates issue auto-populating org_id, prompts when null, and gates Helpdesk FAB on userProfile.id',
      (tester) async {
        _setPhoneViewport(tester);
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        // Case 1: profile has organizationId='3' -> auto-populated.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.pumpWidget(
          harness.buildRouterApp(
            effectiveModules: _withHelpdeskModules,
            profile: TicketsTestHarness.defaultProfile(
              id: '12',
              organizationId: '3',
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('create-ticket-fab')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Organization ID: 3'), findsOneWidget);

        harness.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(
            ElderFixtures.issueItem(
              id: 555,
              title: 'BGP flap in dal2',
              isIncident: true,
            ),
          ),
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('create-issue-title')),
          'BGP flap in dal2',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('create-issue-submit')),
        );
        await tester.pumpAndSettle();

        expect(find.text('BGP flap in dal2'), findsOneWidget);
        final createReqBody =
            jsonDecode(harness.httpClient.seenRequests.last.body)
                as Map<String, Object?>;
        expect(createReqBody['organization_id'], 3);
        expect(createReqBody['is_incident'], 1);

        // Helpdesk FAB creates helpdesk ticket when userProfile.id is numeric.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketsPage()),
        );
        await tester.tap(find.text('Helpdesk'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('create-ticket-fab')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('create-ticket-fab')),
        );
        await tester.pumpAndSettle();
        harness.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(
            ElderFixtures.helpdeskTicketItem(
              id: 777,
              subject: 'Request VPN key rotation',
            ),
          ),
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('create-helpdesk-subject')),
          'Request VPN key rotation',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('create-helpdesk-submit')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Request VPN key rotation'), findsOneWidget);

        // Case 2: profile has non-numeric/empty orgId & userId -> prompts orgId and hides Helpdesk FAB.
        final harness2 = TicketsTestHarness.create();
        addTearDown(harness2.dispose);
        harness2.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.pumpWidget(
          harness2.buildRouterApp(
            effectiveModules: _withHelpdeskModules,
            profile: TicketsTestHarness.defaultProfile(
              id: 'uuid-no-int',
              organizationId: '',
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('create-ticket-fab')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('create-issue-org-id')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('create-issue-title')),
          'Org prompted issue',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('create-issue-org-id')),
          '9',
        );
        harness2.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(
            ElderFixtures.issueItem(
              id: 556,
              title: 'Org prompted issue',
              isIncident: true,
            ),
          ),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('create-issue-submit')),
        );
        await tester.pumpAndSettle();
        final req2 =
            jsonDecode(harness2.httpClient.seenRequests.last.body)
                as Map<String, Object?>;
        expect(req2['organization_id'], 9);

        // Switch to Helpdesk -> FAB hidden because profile.id is not numeric.
        harness2.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketsPage()),
        );
        await tester.tap(find.text('Helpdesk'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('create-ticket-fab')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'handles error/retry, empty state, refresh button, search debounce, and dialog validation',
      (tester) async {
        _setPhoneViewport(tester);
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        // Initial 500 error -> renders ErrorView + Retry button.
        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        await tester.pumpWidget(
          harness.buildRouterApp(
            effectiveModules: _withHelpdeskModules,
            profile: TicketsTestHarness.defaultProfile(
              id: 'non-numeric',
              organizationId: '',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsOneWidget);

        // Retry succeeds -> renders issues.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(
          find.text('Edge gateway TLS handshake spike in dal2'),
          findsOneWidget,
        );

        // Tapping Assigned to me with non-numeric user ID fails loud via SnackBar.
        await tester.tap(
          find.byKey(const ValueKey<String>('filter-assigned-to-me')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Numeric user profile ID required to filter assigned tickets',
          ),
          findsOneWidget,
        );
        ScaffoldMessenger.of(
          tester.element(find.byType(TicketsListScreen)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();

        // Refresh button reloads list.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await tester.tap(find.byTooltip('Refresh tickets'));
        await tester.pumpAndSettle();

        // Debounced search query without pressing submit.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.searchIssuesResponse()),
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('tickets-search-input')),
          'packet',
        );
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(
          find.text('Core DNS UDP packet drops on k8s3-worker'),
          findsOneWidget,
        );

        // Create issue dialog validation (blank title, invalid org ID, server error).
        await tester.tap(
          find.byKey(const ValueKey<String>('create-ticket-fab')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('create-issue-submit')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Title is required'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey<String>('create-issue-title')),
          'Test Validation',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('create-issue-submit')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Enter a positive numeric organization ID'),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Helpdesk error + retry + empty state.
        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        await tester.tap(find.text('Helpdesk'));
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsOneWidget);

        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'items': <Object?>[],
            'pagination': <String, Object?>{
              'page': 1,
              'per_page': 50,
              'total': 0,
              'pages': 1,
            },
          }),
        );
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(
          find.text('No helpdesk tickets match the active filters'),
          findsOneWidget,
        );
      },
    );
  });
}
