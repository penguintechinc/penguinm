import 'dart:convert';

import 'package:elder/features/oncall/oncall_dashboard_screen.dart';
import 'package:elder/features/oncall/oncall_module.dart';
import 'package:elder/features/oncall/oncall_widgets.dart';
import 'package:elder/features/oncall/rotation_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../fixtures/elder_fixtures.dart';
import 'oncall_test_harness.dart';

GoRouter _buildTestRouter({
  required OnCallTestHarness h,
  List<String>? navigatedLocations,
}) {
  return GoRouter(
    initialLocation: '/oncall',
    routes: <RouteBase>[
      GoRoute(
        path: '/oncall',
        builder: (context, state) => const OnCallDashboardScreen(),
      ),
      GoRoute(
        path: '/oncall/rotations/:id',
        builder: (context, state) {
          navigatedLocations?.add(state.uri.toString());
          final id = int.parse(state.pathParameters['id']!);
          return RotationDetailScreen(rotationId: id);
        },
      ),
      GoRoute(
        path: '/tickets/:id',
        builder: (context, state) {
          navigatedLocations?.add(state.uri.toString());
          return Scaffold(
            body: Text('Ticket route ${state.pathParameters['id']}'),
          );
        },
      ),
      GoRoute(
        path: '/ai',
        builder: (context, state) {
          navigatedLocations?.add(state.uri.toString());
          return Scaffold(
            body: Text('AI query: ${state.uri.queryParameters['q']}'),
          );
        },
      ),
    ],
  );
}

void main() {
  group('OnCallDashboardScreen loading and responsive layouts', () {
    testWidgets(
      'loads dashboard sections and renders single-column phone layout (390x844)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);
        h.queueDashboardSuccess();

        final router = _buildTestRouter(h: h);
        addTearDown(router.dispose);

        await tester.pumpWidget(h.buildRouterApp(router: router));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('oncallPhoneColumn')), findsOneWidget);
        expect(find.byKey(const Key('oncallTabletColumns')), findsNothing);

        // Active Incidents strip (only incident #101, not #102 or #103).
        expect(
          find.text('#101 Edge gateway TLS handshake spike in dal2'),
          findsOneWidget,
        );
        expect(
          find.text('#102 Rotate expired staging SPIRE bundle'),
          findsNothing,
        );
        expect(find.text('CRITICAL'), findsOneWidget);
        expect(find.text('SLA breached'), findsOneWidget);

        // Who's On-Call Now + Override chip.
        expect(find.text('Platform SRE Primary'), findsOneWidget);
        expect(find.text('Alex Rivera (alex@penguintech.io)'), findsOneWidget);
        expect(find.text('Security Incident Response'), findsOneWidget);
        expect(
          find.text('Jordan Chen (jordan@penguintech.io)'),
          findsOneWidget,
        );
        expect(find.widgetWithText(Chip, 'Override'), findsOneWidget);
        expect(find.text('No active responder scheduled'), findsOneWidget);

        // Approvals & Alerting + KillKrill notice.
        expect(find.text('Quarantine Compromised Workload'), findsOneWidget);
        expect(find.text('prom-51-gamma (#51)'), findsOneWidget);
        expect(find.text('dal2-cluster-maintainers'), findsNWidgets(3));
        expect(find.byKey(const Key('killKrillNoticeBanner')), findsOneWidget);
        expect(find.textContaining('KillKrill'), findsOneWidget);
        expect(find.text('Slack #prod-alerts'), findsOneWidget);
        expect(find.text('Page primary on-call on P1 breach'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders two-column tablet layout (840x1100) without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(840, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);
        h.queueDashboardSuccess();

        final router = _buildTestRouter(h: h);
        addTearDown(router.dispose);

        await tester.pumpWidget(h.buildRouterApp(router: router));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('oncallTabletColumns')), findsOneWidget);
        expect(find.byKey(const Key('oncallPhoneColumn')), findsNothing);
        expect(find.text('Platform SRE Primary'), findsOneWidget);
        expect(find.text('Pending Approvals'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'hides group access requests when access_reviews is not effective and hides webhook lists when disabled',
      (tester) async {
        tester.view.physicalSize = const Size(840, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create(
          accessReviewsEffective: false,
          webhooksAlertingEffective: false,
        );
        addTearDown(h.dispose);
        h.queueDashboardSuccess(
          accessReviewsEffective: false,
          webhooksAlertingEffective: false,
        );

        final router = _buildTestRouter(h: h);
        addTearDown(router.dispose);

        await tester.pumpWidget(h.buildRouterApp(router: router));
        await tester.pumpAndSettle();

        expect(find.text('Group Access Requests'), findsNothing);
        expect(find.text('Slack #prod-alerts'), findsNothing);
        expect(find.byKey(const Key('killKrillNoticeBanner')), findsOneWidget);
        expect(
          find.text('Webhook alerting module is not enabled for this tenant.'),
          findsOneWidget,
        );
      },
    );
  });

  group('OnCallDashboardScreen navigation and interactions', () {
    testWidgets(
      'incident tap navigates to /tickets/101 and Ask AI button navigates to /ai with triage query',
      (tester) async {
        tester.view.physicalSize = const Size(840, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);
        h.queueDashboardSuccess();

        final visited = <String>[];
        final router = _buildTestRouter(h: h, navigatedLocations: visited);
        addTearDown(router.dispose);

        await tester.pumpWidget(h.buildRouterApp(router: router));
        await tester.pumpAndSettle();

        // Tap incident tile -> pushes /tickets/101.
        await tester.tap(find.byKey(const Key('incidentTile_101')));
        await tester.pumpAndSettle();
        expect(visited, contains('/tickets/101'));
        expect(find.text('Ticket route 101'), findsOneWidget);

        // Return to /oncall and tap Ask AI -> goes to /ai?q=...
        router.pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('askAiIncident_101')));
        await tester.pumpAndSettle();

        expect(
          visited.last,
          Uri(
            path: '/ai',
            queryParameters: <String, String>{
              'q':
                  'Triage incident #101: Edge gateway TLS handshake spike in dal2',
            },
          ).toString(),
        );
        expect(
          find.text(
            'AI query: Triage incident #101: Edge gateway TLS handshake spike in dal2',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'rotation tap navigates to /oncall/rotations/11 using OnCallModule routes',
      (tester) async {
        tester.view.physicalSize = const Size(840, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);
        h.queueDashboardSuccess();
        h.queueRotationDetailSuccess();

        const module = OnCallModule();
        final probeContainer = ProviderContainer(overrides: h.buildOverrides());
        addTearDown(probeContainer.dispose);
        final routes = probeContainer.read(
          Provider<List<RouteBase>>((ref) => module.routes(ref)),
        );

        final router = GoRouter(initialLocation: '/oncall', routes: routes);
        addTearDown(router.dispose);

        await tester.pumpWidget(h.buildRouterApp(router: router));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.byKey(const Key('rotationRow_11')));
        await tester.tap(find.byKey(const Key('rotationRow_11')));
        await tester.pumpAndSettle();

        expect(find.byType(RotationDetailScreen), findsOneWidget);
        expect(find.text('Escalation Policy'), findsOneWidget);
      },
    );

    testWidgets(
      'playbook reject enforces non-empty comment and playbook approve submits optional comment',
      (tester) async {
        tester.view.physicalSize = const Size(840, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);
        h.queueDashboardSuccess();

        final router = _buildTestRouter(h: h);
        addTearDown(router.dispose);

        await tester.pumpWidget(h.buildRouterApp(router: router));
        await tester.pumpAndSettle();

        final initialRequestCount = h.httpClient.seenRequests.length;

        // 1. Open Reject dialog for exec-stream-9901 and verify blank comment fails.
        final rejectBtn = find.byKey(
          const Key('rejectStream_exec-stream-9901'),
        );
        await tester.ensureVisible(rejectBtn);
        await tester.tap(rejectBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('playbookRejectCommentField')),
          '   ',
        );
        await tester.tap(find.byKey(const Key('confirmPlaybookRejectButton')));
        await tester.pump();

        expect(find.text('Rejection comment is required'), findsOneWidget);
        expect(h.httpClient.seenRequests, hasLength(initialRequestCount));

        // 2. Provide valid comment -> POST reject + refresh stream approvals.
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{'status': 'rejected'}),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'pending_approvals': <Map<String, Object?>>[
              (ElderFixtures.streamApprovalsResponse()['pending_approvals']!
                  as List<Map<String, Object?>>)[1],
            ],
            'count': 1,
          }),
        );

        await tester.enterText(
          find.byKey(const Key('playbookRejectCommentField')),
          'Wait for canary metrics',
        );
        await tester.tap(find.byKey(const Key('confirmPlaybookRejectButton')));
        await tester.pumpAndSettle();

        final rejectReq = h.httpClient.seenRequests[initialRequestCount];
        expect(rejectReq.method, 'POST');
        expect(
          rejectReq.url.path,
          '/api/v1/streams/executions/exec-stream-9901/reject',
        );
        expect(
          (jsonDecode(rejectReq.body) as Map<String, Object?>)['comment'],
          'Wait for canary metrics',
        );
        expect(find.text('Quarantine Compromised Workload'), findsNothing);

        // 3. Approve remaining playbook with optional comment.
        final approveBtn = find.byKey(
          const Key('approveStream_exec-stream-9902'),
        );
        await tester.ensureVisible(approveBtn);
        await tester.tap(approveBtn);
        await tester.pumpAndSettle();

        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{'status': 'resumed'}),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'pending_approvals': <Map<String, Object?>>[],
            'count': 0,
          }),
        );

        await tester.enterText(
          find.byKey(const Key('playbookApproveCommentField')),
          'Proceed with drain',
        );
        await tester.tap(find.byKey(const Key('confirmPlaybookApproveButton')));
        await tester.pumpAndSettle();

        final approveReq = h.httpClient.seenRequests[initialRequestCount + 2];
        expect(
          approveReq.url.path,
          '/api/v1/streams/executions/exec-stream-9902/approve',
        );
        expect(find.text('No pending playbook approvals.'), findsOneWidget);
      },
    );

    testWidgets(
      'flow promotion approve/reject use numeric ids and Execute respects FeatureGate flag',
      (tester) async {
        tester.view.physicalSize = const Size(840, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // Start with elder.mobile-beta-actions = false -> Execute hidden.
        final h = await OnCallTestHarness.create(enableBetaActions: false);
        addTearDown(h.dispose);
        h.queueDashboardSuccess();

        final router = _buildTestRouter(h: h);
        addTearDown(router.dispose);

        await tester.pumpWidget(h.buildRouterApp(router: router));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('executeFlow_53')), findsNothing);

        // Approve promotion #51.
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowPromotionItem(status: 'approved')),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowPromotionsPage()),
        );
        final approve51 = find.byKey(const Key('approveFlow_51'));
        await tester.ensureVisible(approve51);
        await tester.tap(approve51);
        await tester.pumpAndSettle();

        final approveReq = h.httpClient.seenRequests.firstWhere(
          (r) => r.url.path == '/api/v1/flows/promotions/51/approve',
        );
        expect(approveReq.method, 'POST');
        expect(
          (jsonDecode(approveReq.body) as Map<String, Object?>).containsKey(
            'comments',
          ),
          isTrue,
        );

        // Reject promotion #52.
        h.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.flowPromotionItem(id: 52, status: 'rejected'),
          ),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowPromotionsPage()),
        );
        final reject52 = find.byKey(const Key('rejectFlow_52'));
        await tester.ensureVisible(reject52);
        await tester.tap(reject52);
        await tester.pumpAndSettle();

        expect(
          h.httpClient.seenRequests.any(
            (r) => r.url.path == '/api/v1/flows/promotions/52/reject',
          ),
          isTrue,
        );

        // Enable elder.mobile-beta-actions dynamically -> FeatureGate reveals Execute button.
        h.flagSource.setResult(
          const Result.ok(<String, Object?>{'elder.mobile-beta-actions': true}),
        );
        await h.featureFlags.refresh(distinctId: 'user-12');
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('executeFlow_53')), findsOneWidget);
      },
    );

    testWidgets(
      'FeatureGate shows Execute when elder.mobile-beta-actions is enabled and triggers execute',
      (tester) async {
        tester.view.physicalSize = const Size(840, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create(enableBetaActions: true);
        addTearDown(h.dispose);
        h.queueDashboardSuccess();

        final router = _buildTestRouter(h: h);
        addTearDown(router.dispose);

        await tester.pumpWidget(h.buildRouterApp(router: router));
        await tester.pumpAndSettle();

        final exec53 = find.byKey(const Key('executeFlow_53'));
        expect(exec53, findsOneWidget);

        h.httpClient.queueResponse(
          statusCode: 202,
          body: jsonEncode(<String, Object?>{
            'promotion_id': 'prom-53-beta',
            'status': 'queued',
          }),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowPromotionsPage()),
        );

        await tester.ensureVisible(exec53);
        await tester.tap(exec53);
        await tester.pumpAndSettle();

        expect(
          h.httpClient.seenRequests.any(
            (r) => r.url.path == '/api/v1/flows/promotions/53/execute',
          ),
          isTrue,
        );

        // Also verify Group Access Request Approve & Deny.
        h.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.groupAccessRequestItem(status: 'approved'),
          ),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.pendingAccessRequestsResponse()),
        );
        final approveAccess = find.byKey(const Key('approveAccess_61'));
        await tester.ensureVisible(approveAccess);
        await tester.tap(approveAccess);
        await tester.pumpAndSettle();
        expect(
          h.httpClient.seenRequests.any(
            (r) => r.url.path == '/api/v1/group-membership/requests/61/approve',
          ),
          isTrue,
        );

        h.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.groupAccessRequestItem(id: 62, status: 'denied'),
          ),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.pendingAccessRequestsResponse()),
        );
        final denyAccess = find.byKey(const Key('denyAccess_62'));
        await tester.ensureVisible(denyAccess);
        await tester.tap(denyAccess);
        await tester.pumpAndSettle();
        expect(
          h.httpClient.seenRequests.any(
            (r) => r.url.path == '/api/v1/group-membership/requests/62/deny',
          ),
          isTrue,
        );
      },
    );
  });

  group('OnCallDashboardScreen offline cache & error handling', () {
    testWidgets(
      'displays StaleDataChip with FakeClock age when offline cache serves incidents & rotations',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);
        h.queueDashboardSuccess();

        final router = _buildTestRouter(h: h);
        addTearDown(router.dispose);

        await tester.pumpWidget(h.buildRouterApp(router: router));
        await tester.pumpAndSettle();

        expect(find.byType(StaleDataChip), findsNothing);

        // Advance clock by 15 minutes and simulate offline network failures.
        h.clock.advance(const Duration(minutes: 15));
        h.queueDashboardNetworkErrors();

        await tester.tap(find.byKey(const Key('oncallRefreshButton')));
        await tester.pumpAndSettle();

        expect(find.byType(StaleDataChip), findsOneWidget);
        expect(find.text('Last synced 15m ago'), findsOneWidget);
        expect(
          find.text('#101 Edge gateway TLS handshake spike in dal2'),
          findsOneWidget,
        );
        expect(find.text('Platform SRE Primary'), findsOneWidget);
      },
    );

    testWidgets('renders ErrorView on total failure and recovers on Retry', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final h = await OnCallTestHarness.create(
        accessReviewsEffective: false,
        webhooksAlertingEffective: false,
      );
      addTearDown(h.dispose);

      // Fail all 4 core requests with HTTP 500.
      h.httpClient.queueResponse(statusCode: 500, body: '{"error":"down"}');
      h.httpClient.queueResponse(statusCode: 500, body: '{"error":"down"}');
      h.httpClient.queueResponse(statusCode: 500, body: '{"error":"down"}');
      h.httpClient.queueResponse(statusCode: 500, body: '{"error":"down"}');

      final router = _buildTestRouter(h: h);
      addTearDown(router.dispose);

      await tester.pumpWidget(h.buildRouterApp(router: router));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorView), findsOneWidget);

      // Queue recovery responses and tap Retry.
      h.queueDashboardSuccess(
        accessReviewsEffective: false,
        webhooksAlertingEffective: false,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorView), findsNothing);
      expect(
        find.text('#101 Edge gateway TLS handshake spike in dal2'),
        findsOneWidget,
      );
    });

    testWidgets(
      'renders empty states, future SLA badges, inline section retries, and mutation error snackbar',
      (tester) async {
        tester.view.physicalSize = const Size(840, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);

        // Future SLA formatting & urgent/high badges + empty lists for other panels.
        h.queueDashboardSuccess(
          issuesJson: <String, Object?>{
            'items': <Map<String, Object?>>[
              <String, Object?>{
                ...ElderFixtures.issueItem(
                  id: 201,
                  title: 'Urgent 30m incident',
                  priority: 'urgent',
                  status: 'open',
                  isIncident: true,
                ),
                'sla_breach_at': '2026-11-27T10:30:00Z',
              },
              <String, Object?>{
                ...ElderFixtures.issueItem(
                  id: 202,
                  title: 'High 3h incident',
                  priority: 'high',
                  status: 'in_progress',
                  isIncident: true,
                ),
                'sla_breach_at': '2026-11-27T13:15:00Z',
              },
              <String, Object?>{
                ...ElderFixtures.issueItem(
                  id: 203,
                  title: 'Low 2d incident',
                  priority: 'low',
                  status: 'open',
                  isIncident: true,
                ),
                'sla_breach_at': '2026-11-29T12:00:00Z',
              },
            ],
            'total': 3,
            'page': 1,
            'per_page': 50,
            'pages': 1,
          },
          rotationsJson: <String, Object?>{
            'items': <Map<String, Object?>>[],
            'total': 0,
            'page': 1,
            'per_page': 50,
            'pages': 1,
          },
          currentOrgJson: <String, Object?>{
            'organization_id': 3,
            'rotations': <Map<String, Object?>>[],
          },
          streamApprovalsJson: <String, Object?>{
            'pending_approvals': <Map<String, Object?>>[],
            'count': 0,
          },
          accessRequestsJson: <String, Object?>{
            'requests': <Map<String, Object?>>[],
            'total': 0,
            'limit': 50,
            'offset': 0,
          },
          alertConfigsJson: <String, Object?>{
            'alert_configurations': <Map<String, Object?>>[],
            'count': 0,
          },
          notificationRulesJson: <String, Object?>{
            'rules': <Map<String, Object?>>[],
            'count': 0,
          },
        );

        final router = _buildTestRouter(h: h);
        addTearDown(router.dispose);

        await tester.pumpWidget(h.buildRouterApp(router: router));
        await tester.pumpAndSettle();

        expect(find.text('SLA in 30m'), findsOneWidget);
        expect(find.text('SLA in 3h 15m'), findsOneWidget);
        expect(find.text('SLA in 2d'), findsOneWidget);
        expect(find.text('URGENT'), findsOneWidget);
        expect(find.text('HIGH'), findsOneWidget);
        expect(find.text('No active rotations'), findsOneWidget);
        expect(find.text('No pending playbook approvals.'), findsOneWidget);
        expect(find.text('No pending group access requests.'), findsOneWidget);
        expect(find.text('No alert destinations configured.'), findsOneWidget);
        expect(find.text('No notification rules configured.'), findsOneWidget);
        expect(OnCallFormatting.humanizeSlug('a_b'), 'A B');

        // Flow approve fails with 500 -> shows error snackbar without silent success.
        h.httpClient.queueResponse(
          statusCode: 500,
          body: jsonEncode(<String, Object?>{'error': 'Promotion locked'}),
        );
        final approve51 = find.byKey(const Key('approveFlow_51'));
        await tester.ensureVisible(approve51);
        await tester.tap(approve51);
        await tester.pumpAndSettle();

        expect(find.textContaining('Promotion locked'), findsOneWidget);
      },
    );
  });
}
