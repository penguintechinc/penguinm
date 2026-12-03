import 'dart:convert';
import 'dart:io';

import 'package:elder/features/tickets/helpdesk_detail_screen.dart';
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

void main() {
  group('HelpdeskDetailScreen', () {
    testWidgets(
      'renders SLA stats banner, header, status/priority/assign controls, Ask Elder AI, and reply/internal note thread',
      (tester) async {
        _setPhoneViewport(tester);
        final harness = TicketsTestHarness.create(
          initialTime: DateTime.utc(2026, 11, 27, 10, 0),
        );
        addTearDown(harness.dispose);

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem(id: 301)),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskStats()),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskMessagesPage()),
        );

        await tester.pumpWidget(
          harness.buildRouterApp(initialLocation: '/tickets/helpdesk/301'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(HelpdeskDetailScreen), findsOneWidget);
        expect(find.text('Helpdesk SLA Stats'), findsOneWidget);
        expect(find.text('19'), findsOneWidget);
        expect(find.text('97.2%'), findsOneWidget);
        expect(find.text('3.4h'), findsOneWidget);
        expect(
          find.text('VPN split-tunnel route fails on Ubuntu 24.04 client'),
          findsOneWidget,
        );
        expect(find.text('vlg-hd301'), findsOneWidget);
        expect(find.text('SLA in 8h'), findsOneWidget);

        // Status quick-update -> pending.
        final pendingChip = find.byKey(
          const ValueKey<String>('helpdesk-status-chip-pending'),
        );
        await tester.ensureVisible(pendingChip);
        await tester.pumpAndSettle();
        harness.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.helpdeskTicketItem(id: 301, status: 'pending'),
          ),
        );
        await tester.tap(pendingChip);
        await tester.pumpAndSettle();
        expect(find.text('Updated ticket #301'), findsOneWidget);

        // Assign to me (#12).
        final assignMeBtn = find.byKey(
          const ValueKey<String>('helpdesk-assign-me'),
        );
        await tester.ensureVisible(assignMeBtn);
        await tester.pumpAndSettle();
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem(id: 301)),
        );
        await tester.tap(assignMeBtn);
        await tester.pumpAndSettle();
        expect(find.text('Assigned ticket #301 to #12'), findsOneWidget);

        // Assign dialog -> assign to #42.
        final assignOtherBtn = find.byKey(
          const ValueKey<String>('helpdesk-assign-other'),
        );
        await tester.ensureVisible(assignOtherBtn);
        await tester.pumpAndSettle();
        await tester.tap(assignOtherBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('helpdesk-assign-id-input')),
          '42',
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            ...ElderFixtures.helpdeskTicketItem(id: 301),
            'assignee_id': 42,
          }),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('helpdesk-assign-confirm')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Assigned ticket #301 to #42'), findsOneWidget);

        // Message thread: post a Public Reply, then an Internal Note.
        final msgInput = find.byKey(
          const ValueKey<String>('helpdesk-message-input'),
        );
        await tester.ensureVisible(msgInput);
        await tester.pumpAndSettle();
        expect(find.text('Internal Note'), findsAtLeastNWidgets(1));

        await tester.enterText(msgInput, 'Sending public reply');
        harness.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(<String, Object?>{
            ...ElderFixtures.helpdeskMessageItem(id: 951),
            'body_text': 'Sending public reply',
          }),
        );
        final submitBtn = find.byKey(
          const ValueKey<String>('helpdesk-message-submit'),
        );
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        final replyReqBody =
            jsonDecode(harness.httpClient.seenRequests.last.body)
                as Map<String, Object?>;
        expect(replyReqBody['sender_id'], 12);
        expect(replyReqBody['message_type'], 'reply');
        expect(replyReqBody['is_internal'], isFalse);
        expect(find.text('Sending public reply'), findsOneWidget);
        ScaffoldMessenger.of(
          tester.element(find.byType(HelpdeskDetailBody)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();

        // Switch to Internal Note mode and submit.
        await tester.tap(
          find.byKey(const ValueKey<String>('helpdesk-mode-note')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(msgInput, 'Internal escalation note');
        harness.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(<String, Object?>{
            ...ElderFixtures.helpdeskMessageItem(
              id: 952,
              messageType: 'note',
              isInternal: true,
            ),
            'body_text': 'Internal escalation note',
          }),
        );
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        final noteReqBody =
            jsonDecode(harness.httpClient.seenRequests.last.body)
                as Map<String, Object?>;
        expect(noteReqBody['sender_id'], 12);
        expect(noteReqBody['message_type'], 'note');
        expect(noteReqBody['is_internal'], isTrue);
        expect(find.text('Internal escalation note'), findsOneWidget);

        // Ask Elder AI quick action launches /ai?q=...
        final aiChip = find.text('Ask Elder AI').last;
        await tester.ensureVisible(aiChip);
        await tester.pumpAndSettle();
        await tester.tap(aiChip);
        await tester.pumpAndSettle();
        expect(harness.navigatedUris, hasLength(1));
        final uri = Uri.parse(harness.navigatedUris.single);
        expect(uri.path, '/ai');
        expect(uri.queryParameters['q'], contains('301'));
      },
    );

    testWidgets(
      'displays cached SLA stats & ticket offline with StaleDataChip and fails loud when senderId missing',
      (tester) async {
        _setPhoneViewport(tester);
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem(id: 301)),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskStats()),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskMessagesPage()),
        );

        await tester.pumpWidget(
          harness.buildRouterApp(
            initialLocation: '/tickets/helpdesk/301',
            profile: TicketsTestHarness.defaultProfile(
              id: 'non-numeric-uuid',
              organizationId: '3',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Shows clear missing numeric ID notice and fails loud on submit.
        final submitBtn = find.byKey(
          const ValueKey<String>('helpdesk-message-submit'),
        );
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Numeric user profile ID required to post replies or notes.',
          ),
          findsOneWidget,
        );
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(
          find.text('Numeric user profile ID is required to send messages'),
          findsOneWidget,
        );

        // Refresh offline -> cached ticket + cached SLA stats render with StaleDataChip.
        harness.clock.advance(const Duration(minutes: 12));
        harness.httpClient.queueError(const SocketException('offline'));
        harness.httpClient.queueError(const SocketException('offline'));
        harness.httpClient.queueError(const SocketException('offline'));
        await tester.tap(find.byTooltip('Refresh helpdesk ticket'));
        await tester.pumpAndSettle();

        expect(find.byType(StaleDataChip), findsAtLeastNWidgets(1));
        expect(find.text('Last synced 12m ago'), findsAtLeastNWidgets(1));
      },
    );

    testWidgets(
      'handles error/retry, priority update, assign dialog validation, empty messages, and Public Reply toggle',
      (tester) async {
        _setPhoneViewport(tester);
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        // Main ticket 500 -> ErrorView + Retry.
        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        await tester.pumpWidget(
          harness.buildRouterApp(initialLocation: '/tickets/helpdesk/301'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsOneWidget);

        // Retry ticket succeeds, stats & messages fail inline.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem(id: 301)),
        );
        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsNWidgets(2));

        // Retry stats & messages with empty items.
        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            ...ElderFixtures.helpdeskStats(),
            'avg_resolution_hours': null,
          }),
        );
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
        while (find.text('Retry').evaluate().isNotEmpty) {
          final retryBtn = find.text('Retry').first;
          await tester.ensureVisible(retryBtn);
          await tester.pumpAndSettle();
          await tester.tap(retryBtn);
          await tester.pumpAndSettle();
        }
        expect(find.text('N/A'), findsOneWidget);
        expect(find.text('No messages yet'), findsOneWidget);

        // Priority quick-update -> critical.
        final criticalChip = find.byKey(
          const ValueKey<String>('helpdesk-priority-chip-critical'),
        );
        await tester.ensureVisible(criticalChip);
        await tester.pumpAndSettle();
        harness.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.helpdeskTicketItem(id: 301, priority: 'critical'),
          ),
        );
        await tester.tap(criticalChip);
        await tester.pumpAndSettle();
        expect(find.text('Updated ticket #301'), findsOneWidget);

        // Assign dialog validates invalid ID then cancels cleanly.
        final assignOtherBtn = find.byKey(
          const ValueKey<String>('helpdesk-assign-other'),
        );
        await tester.ensureVisible(assignOtherBtn);
        await tester.pumpAndSettle();
        await tester.tap(assignOtherBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('helpdesk-assign-id-input')),
          '0',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('helpdesk-assign-confirm')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Enter a positive numeric ID'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Toggle Internal Note -> Public Reply mode chips.
        final noteChip = find.byKey(
          const ValueKey<String>('helpdesk-mode-note'),
        );
        await tester.ensureVisible(noteChip);
        await tester.pumpAndSettle();
        await tester.tap(noteChip);
        await tester.pumpAndSettle();
        expect(find.text('Add Note'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('helpdesk-mode-reply')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Send Reply'), findsOneWidget);
      },
    );
  });
}
