import 'dart:convert';
import 'dart:io';

import 'package:elder/features/tickets/issue_detail_screen.dart';
import 'package:elder/features/tickets/tickets_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_offline/penguin_offline.dart';

import '../../fixtures/elder_fixtures.dart';
import 'tickets_test_harness.dart';

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  group('IssueDetailScreen', () {
    testWidgets(
      'renders header, SLA countdown, village_id, links, resources, comments, and online updates/comments',
      (tester) async {
        _setPhoneViewport(tester);
        // Clock is 16:00 UTC, slaBreachAt in fixture is 18:20 UTC -> SLA in 2h 20m.
        final harness = TicketsTestHarness.create(
          initialTime: DateTime.utc(2026, 11, 26, 16, 0),
        );
        addTearDown(harness.dispose);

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

        await tester.pumpWidget(
          harness.buildRouterApp(initialLocation: '/tickets/101'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(IssueDetailScreen), findsOneWidget);
        expect(
          find.text('Edge gateway TLS handshake spike in dal2'),
          findsOneWidget,
        );
        expect(find.text('Incident'), findsOneWidget);
        expect(find.text('vlg-inc101'), findsOneWidget);
        expect(find.text('SLA in 2h 20m'), findsOneWidget);

        // Quick-update status -> resolved.
        final resolvedChip = find.byKey(
          const ValueKey<String>('issue-status-chip-resolved'),
        );
        await tester.ensureVisible(resolvedChip);
        await tester.pumpAndSettle();
        harness.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.issueItem(id: 101, status: 'resolved'),
          ),
        );
        await tester.tap(resolvedChip);
        await tester.pumpAndSettle();
        expect(find.text('Updated issue #101'), findsOneWidget);
        expect(find.text('SLA Closed'), findsOneWidget);

        // Quick-update priority -> high.
        final highChip = find.byKey(
          const ValueKey<String>('issue-priority-chip-high'),
        );
        await tester.ensureVisible(highChip);
        await tester.pumpAndSettle();
        harness.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.issueItem(
              id: 101,
              status: 'resolved',
              priority: 'high',
            ),
          ),
        );
        await tester.tap(highChip);
        await tester.pumpAndSettle();
        final patchBody =
            jsonDecode(harness.httpClient.seenRequests.last.body)
                as Map<String, Object?>;
        expect(patchBody['priority'], 'high');

        // Linked entities & resources render and entity tap navigates to /lookup/entity/401.
        await tester.ensureVisible(find.text('envoy-gw-dal2-01'));
        await tester.pumpAndSettle();
        expect(find.text('envoy-gw-dal2-01'), findsOneWidget);
        expect(find.text('Diagram #88'), findsOneWidget);
        expect(find.text('Document #19'), findsOneWidget);
        expect(find.text('Service #42'), findsOneWidget);

        // Scroll down to comments and add a comment online.
        final commentInput = find.byKey(
          const ValueKey<String>('issue-comment-input'),
        );
        await tester.ensureVisible(commentInput);
        await tester.pumpAndSettle();
        expect(
          find.text('Draining unhealthy dal2 node k8s3-worker-2 now.'),
          findsOneWidget,
        );

        await tester.enterText(commentInput, 'Verified canary pods healthy.');
        harness.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(
            ElderFixtures.issueCommentItem(
              id: 504,
              content: 'Verified canary pods healthy.',
            ),
          ),
        );
        final submitBtn = find.byKey(
          const ValueKey<String>('issue-comment-submit'),
        );
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(find.text('Verified canary pods healthy.'), findsOneWidget);
        expect(find.text('Comment posted'), findsOneWidget);

        // Tap linked entity -> navigates to /lookup/entity/401.
        final entityTile = find.text('envoy-gw-dal2-01');
        await tester.ensureVisible(entityTile);
        await tester.pumpAndSettle();
        await tester.tap(entityTile);
        await tester.pumpAndSettle();
        expect(find.text('ENTITY_LOOKUP:401'), findsOneWidget);
      },
    );

    testWidgets(
      'Ask Elder AI bar launches /ai with prefilled q for all 3 chips',
      (tester) async {
        _setPhoneViewport(tester);
        final cases = <String>[
          'Summarize & triage',
          'Blast radius & on-call',
          'Related vulns',
        ];

        for (final label in cases) {
          final harness = TicketsTestHarness.create();
          addTearDown(harness.dispose);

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

          await tester.pumpWidget(
            harness.buildRouterApp(initialLocation: '/tickets/101'),
          );
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.text(label));
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();

          expect(harness.navigatedUris, hasLength(1));
          final uri = Uri.parse(harness.navigatedUris.single);
          expect(uri.path, '/ai');
          expect(uri.queryParameters['q'], isNotEmpty);
          expect(uri.queryParameters['q'], contains('101'));
        }
      },
    );

    testWidgets(
      'shows StaleDataChip when cached offline and displays queued-offline SnackBar on offline PATCH & comment',
      (tester) async {
        _setPhoneViewport(tester);
        // Set clock past slaBreachAt (18:20 UTC) -> shows SLA Breached badge too.
        final harness = TicketsTestHarness.create(
          initialTime: DateTime.utc(2026, 11, 26, 19, 0),
        );
        addTearDown(harness.dispose);

        // Prime SQLite offline cache via online responses, then go offline.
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

        await tester.pumpWidget(
          harness.buildRouterApp(initialLocation: '/tickets/101'),
        );
        await tester.pumpAndSettle();

        expect(find.text('SLA Breached (40m ago)'), findsOneWidget);

        // Advance clock and refresh offline -> serves cached issue & comments with StaleDataChip.
        harness.clock.advance(const Duration(minutes: 10));
        harness.httpClient.queueError(const SocketException('offline'));
        harness.httpClient.queueError(const SocketException('offline'));
        harness.httpClient.queueError(const SocketException('offline'));
        harness.httpClient.queueError(const SocketException('offline'));
        await tester.tap(find.byTooltip('Refresh issue'));
        await tester.pumpAndSettle();

        expect(find.byType(StaleDataChip), findsAtLeastNWidgets(1));
        expect(find.text('Last synced 10m ago'), findsAtLeastNWidgets(1));
        expect(
          find.text('Edge gateway TLS handshake spike in dal2'),
          findsOneWidget,
        );

        // Offline PATCH queues in SyncQueue and displays exact SnackBar.
        harness.httpClient.queueError(http.ClientException('Offline'));
        final resolvedChip = find.byKey(
          const ValueKey<String>('issue-status-chip-resolved'),
        );
        await tester.ensureVisible(resolvedChip);
        await tester.pumpAndSettle();
        await tester.tap(resolvedChip);
        await tester.pumpAndSettle();
        expect(find.text(queuedOfflineSnackMessage), findsOneWidget);
        ScaffoldMessenger.of(
          tester.element(find.byType(IssueDetailBody)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();

        // Offline comment queues in SyncQueue and displays exact SnackBar.
        final commentInput = find.byKey(
          const ValueKey<String>('issue-comment-input'),
        );
        await tester.ensureVisible(commentInput);
        await tester.pumpAndSettle();
        await tester.enterText(commentInput, 'Offline triage update');
        harness.httpClient.queueError(http.ClientException('Offline'));
        final submitBtn = find.byKey(
          const ValueKey<String>('issue-comment-submit'),
        );
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(find.text(queuedOfflineSnackMessage), findsOneWidget);

        // Verify both writes are durable in SyncQueue.
        final pendingRows = harness.db.select(
          'SELECT method, path FROM pending_writes ORDER BY created_at ASC',
        );
        expect(pendingRows, hasLength(2));
        expect(pendingRows[0]['method'], 'PATCH');
        expect(pendingRows[0]['path'], '/api/v1/issues/101');
        expect(pendingRows[1]['method'], 'POST');
        expect(pendingRows[1]['path'], '/api/v1/issues/101/comments');
      },
    );

    testWidgets(
      'handles main error/retry, empty sub-sections, inline retries, and blank comment validation',
      (tester) async {
        _setPhoneViewport(tester);
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        // Main issue fails 500 -> ErrorView + Retry.
        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        await tester.pumpWidget(
          harness.buildRouterApp(initialLocation: '/tickets/101'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsOneWidget);

        // Retry loads issue, but comments/links/resources fail 500 inline.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueItem(id: 101)),
        );
        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Retry'), findsNWidgets(3));

        // Retry links -> empty, retry resources -> empty, retry comments -> empty.
        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{'items': <Object?>[], 'total': 0}),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{'resources': <Object?>[]}),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{'items': <Object?>[], 'total': 0}),
        );
        while (find.text('Retry').evaluate().isNotEmpty) {
          final retryBtn = find.text('Retry').first;
          await tester.ensureVisible(retryBtn);
          await tester.pumpAndSettle();
          await tester.tap(retryBtn);
          await tester.pumpAndSettle();
        }

        expect(find.text('No linked entities'), findsOneWidget);
        expect(find.text('No attached resources'), findsOneWidget);
        expect(find.text('No comments yet'), findsOneWidget);

        // Blank comment fails loud with ValidationFailure SnackBar.
        final submitBtn = find.byKey(
          const ValueKey<String>('issue-comment-submit'),
        );
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(find.text('Comment content cannot be empty'), findsOneWidget);
      },
    );
  });
}
