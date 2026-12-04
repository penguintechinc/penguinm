import 'dart:convert';

import 'package:elder/features/oncall/rotation_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../fixtures/elder_fixtures.dart';
import 'oncall_test_harness.dart';

void main() {
  group('RotationDetailScreen', () {
    testWidgets(
      'loads detail, participants, overrides, escalations, and shift history on phone (390x844)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);
        h.queueRotationDetailSuccess(
          detailJson: <String, Object?>{
            ...ElderFixtures.rotationDetail(),
            'current_oncall': <String, Object?>{
              ...ElderFixtures.currentOnCallItem(isOverride: true),
              'override_reason': 'Covering KubeCon week',
            },
          },
          historyJson: <String, Object?>{
            'items': <Map<String, Object?>>[
              <String, Object?>{
                'id': 801,
                'rotation_id': 11,
                'identity_id': 12,
                'identity_name': 'Alex Rivera',
                'shift_start': '2026-11-23T15:00:00Z',
                'shift_end': '2026-11-30T15:00:00Z',
                'is_override': true,
                'alerts_received': 7,
                'incidents_created': 2,
              },
            ],
            'total': 1,
            'page': 1,
            'per_page': 50,
            'pages': 1,
          },
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: h.buildOverrides(),
            child: MaterialApp(
              theme: PenguinTheme.dark(),
              home: const RotationDetailScreen(rotationId: 11),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('rotationPhoneColumn')), findsOneWidget);
        expect(find.byKey(const Key('rotationTabletColumns')), findsNothing);

        // Current On-Call Responder banner.
        expect(find.text('Platform SRE Primary'), findsOneWidget);
        expect(find.text('Current On-Call Responder'), findsOneWidget);
        expect(
          find.text('Override reason: Covering KubeCon week'),
          findsOneWidget,
        );
        expect(find.widgetWithText(Chip, 'Override'), findsWidgets);

        // Ordered Participants + contact channels.
        expect(find.text('#1'), findsOneWidget);
        expect(find.text('#2'), findsOneWidget);
        expect(find.text('#3'), findsOneWidget);
        expect(find.text('+15550101234'), findsWidgets);
        expect(find.text('@arivera'), findsWidgets);

        // Active Overrides.
        expect(
          find.text('Swapping weekend shift for KubeCon travel'),
          findsWidgets,
        );

        // Escalation Policy tiers.
        expect(find.text('Level 1'), findsOneWidget);
        expect(find.text('After 10 min'), findsOneWidget);
        expect(find.text('Engineering Duty Lead'), findsOneWidget);
        expect(find.text('dal2-cluster-maintainers'), findsOneWidget);
        expect(find.text('PAGERDUTY'), findsOneWidget);

        // Shift History with alertsReceived & incidentsCreated.
        expect(find.text('7 alerts'), findsOneWidget);
        expect(find.text('2 incidents'), findsOneWidget);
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
        h.queueRotationDetailSuccess();

        await tester.pumpWidget(
          ProviderScope(
            overrides: h.buildOverrides(),
            child: MaterialApp(
              theme: PenguinTheme.dark(),
              home: const RotationDetailScreen(rotationId: 11),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('rotationTabletColumns')), findsOneWidget);
        expect(find.byKey(const Key('rotationPhoneColumn')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Add Override dialog validates dates, handles 409 overlap conflict in UI, and creates override cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(840, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);
        h.queueRotationDetailSuccess();

        await tester.pumpWidget(
          ProviderScope(
            overrides: h.buildOverrides(),
            child: MaterialApp(
              theme: PenguinTheme.dark(),
              home: const RotationDetailScreen(rotationId: 11),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final initialCount = h.httpClient.seenRequests.length;

        await tester.ensureVisible(find.byKey(const Key('addOverrideButton')));
        await tester.tap(find.byKey(const Key('addOverrideButton')));
        await tester.pumpAndSettle();

        expect(find.text('Add Shift Override'), findsOneWidget);

        // 1. Client-side guard rejects end <= start with zero HTTP requests.
        await tester.enterText(
          find.byKey(const Key('overrideStartField')),
          '2026-11-29T12:00:00Z',
        );
        await tester.enterText(
          find.byKey(const Key('overrideEndField')),
          '2026-11-28T12:00:00Z',
        );
        await tester.tap(find.byKey(const Key('submitOverrideButton')));
        await tester.pump();

        expect(find.text('End time must be after start time'), findsOneWidget);
        expect(h.httpClient.seenRequests, hasLength(initialCount));

        // 2. Enter valid window, server returns 409 overlap -> dialog stays open with conflict banner.
        await tester.enterText(
          find.byKey(const Key('overrideStartField')),
          '2026-11-28T00:00:00Z',
        );
        await tester.enterText(
          find.byKey(const Key('overrideEndField')),
          '2026-11-29T00:00:00Z',
        );
        await tester.enterText(
          find.byKey(const Key('overrideReasonField')),
          'On-site maintenance swap',
        );

        h.httpClient.queueResponse(
          statusCode: 409,
          body: jsonEncode(<String, Object?>{
            'error': 'Override conflict',
            'message': 'Override window overlaps an existing shift override',
          }),
        );

        await tester.tap(find.byKey(const Key('submitOverrideButton')));
        await tester.pumpAndSettle();

        expect(find.text('Add Shift Override'), findsOneWidget);
        expect(find.byKey(const Key('overrideErrorBanner')), findsOneWidget);
        expect(find.textContaining('409'), findsOneWidget);
        expect(find.textContaining('overlaps'), findsOneWidget);

        // 3. Adjust window and succeed with 201 Created -> closes dialog and refreshes overrides & detail.
        await tester.enterText(
          find.byKey(const Key('overrideStartField')),
          '2026-12-01T00:00:00Z',
        );
        await tester.enterText(
          find.byKey(const Key('overrideEndField')),
          '2026-12-02T00:00:00Z',
        );

        h.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(<String, Object?>{
            ...ElderFixtures.overrideItem(id: 74),
            'reason': 'On-site maintenance swap',
          }),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.rotationDetail()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'items': <Map<String, Object?>>[
              <String, Object?>{
                ...ElderFixtures.overrideItem(id: 74),
                'reason': 'On-site maintenance swap',
              },
            ],
            'total': 1,
            'page': 1,
            'per_page': 50,
            'pages': 1,
          }),
        );

        await tester.tap(find.byKey(const Key('submitOverrideButton')));
        await tester.pumpAndSettle();

        expect(find.text('Add Shift Override'), findsNothing);
        expect(find.text('Shift override created'), findsOneWidget);
        expect(find.text('On-site maintenance swap'), findsOneWidget);

        final postReq = h.httpClient.seenRequests.firstWhere(
          (r) =>
              r.method == 'POST' &&
              r.url.path == '/api/v1/on-call/rotations/11/overrides',
        );
        final sentBody = jsonDecode(postReq.body) as Map<String, Object?>;
        expect(sentBody['original_identity_id'], 12);
        expect(sentBody['override_identity_id'], 19);
        expect(sentBody['reason'], 'On-site maintenance swap');
      },
    );

    testWidgets(
      'serves cached rotation detail with StaleDataChip when offline and renders ErrorView on cold failure',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);

        // Cold failure -> full ErrorView with Retry.
        h.httpClient.queueResponse(statusCode: 500, body: '{"error":"down"}');
        h.httpClient.queueResponse(statusCode: 500, body: '{"error":"down"}');
        h.httpClient.queueResponse(statusCode: 500, body: '{"error":"down"}');
        h.httpClient.queueResponse(statusCode: 500, body: '{"error":"down"}');

        await tester.pumpWidget(
          ProviderScope(
            overrides: h.buildOverrides(),
            child: MaterialApp(
              theme: PenguinTheme.dark(),
              home: const RotationDetailScreen(rotationId: 11),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorView), findsOneWidget);

        // Retry online -> caches detail in SQLite.
        h.queueRotationDetailSuccess();
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.byType(ErrorView), findsNothing);
        expect(find.byType(StaleDataChip), findsNothing);

        // Advance clock 30m and go offline -> cached detail renders + StaleDataChip + inline errors on uncached panels.
        h.clock.advance(const Duration(minutes: 30));
        h.httpClient.queueError(http.ClientException('Offline'));
        h.httpClient.queueError(http.ClientException('Offline'));
        h.httpClient.queueError(http.ClientException('Offline'));
        h.httpClient.queueError(http.ClientException('Offline'));

        await tester.tap(find.byKey(const Key('rotationRefreshButton')));
        await tester.pumpAndSettle();

        expect(find.byType(StaleDataChip), findsOneWidget);
        expect(find.text('Last synced 30m ago'), findsOneWidget);
        expect(find.text('Platform SRE Primary'), findsOneWidget);
        expect(
          find.text('Network error. Check your connection and try again.'),
          findsNWidgets(3),
        );

        // Recover inline errors via section Retry buttons.
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.overridesPage()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.escalationsPage()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.shiftsHistoryPage()),
        );
        final retryButtons = find.widgetWithText(TextButton, 'Retry');
        expect(retryButtons, findsNWidgets(3));
        await tester.ensureVisible(retryButtons.at(0));
        await tester.tap(retryButtons.at(0));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.widgetWithText(TextButton, 'Retry').first,
        );
        await tester.tap(find.widgetWithText(TextButton, 'Retry').first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.widgetWithText(TextButton, 'Retry').first,
        );
        await tester.tap(find.widgetWithText(TextButton, 'Retry').first);
        await tester.pumpAndSettle();

        expect(find.widgetWithText(TextButton, 'Retry'), findsNothing);
      },
    );

    testWidgets(
      'handles empty rotation, picker buttons, dropdown changes, and non-409 error in override dialog',
      (tester) async {
        tester.view.physicalSize = const Size(840, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);
        h.queueRotationDetailSuccess(
          detailJson: <String, Object?>{
            'rotation': ElderFixtures.rotationItem(id: 13),
            'participants': <Map<String, Object?>>[],
            'current_oncall': null,
          },
          overridesJson: <String, Object?>{
            'items': <Map<String, Object?>>[],
            'total': 0,
            'page': 1,
            'per_page': 50,
            'pages': 1,
          },
          escalationsJson: <String, Object?>{
            'items': <Map<String, Object?>>[],
            'total': 0,
            'page': 1,
            'per_page': 50,
            'pages': 1,
          },
          historyJson: <String, Object?>{
            'items': <Map<String, Object?>>[],
            'total': 0,
            'page': 1,
            'per_page': 50,
            'pages': 1,
          },
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: h.buildOverrides(),
            child: MaterialApp(
              theme: PenguinTheme.dark(),
              home: const RotationDetailScreen(rotationId: 13),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('No active shift responder currently scheduled.'),
          findsOneWidget,
        );
        expect(find.text('No participants assigned'), findsOneWidget);
        expect(find.text('No active or upcoming overrides.'), findsOneWidget);
        expect(
          find.text('No escalation policy tiers configured.'),
          findsOneWidget,
        );
        expect(find.text('No shift history recorded.'), findsOneWidget);

        // Now test pickers, dropdowns, invalid timestamp, and 422 error on rotation 11.
        h.queueRotationDetailSuccess();
        await tester.pumpWidget(
          ProviderScope(
            overrides: h.buildOverrides(),
            child: MaterialApp(
              theme: PenguinTheme.dark(),
              home: const RotationDetailScreen(rotationId: 11),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('addOverrideButton')));
        await tester.pumpAndSettle();

        // Pick start date & time via calendar icon.
        await tester.tap(find.byTooltip('Pick start date and time'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        // Invalid start/end ISO strings fail form validation.
        await tester.enterText(
          find.byKey(const Key('overrideStartField')),
          'bad-date',
        );
        await tester.enterText(
          find.byKey(const Key('overrideEndField')),
          'bad-date',
        );
        await tester.tap(find.byKey(const Key('submitOverrideButton')));
        await tester.pump();
        expect(
          find.text('Enter a valid ISO-8601 start timestamp'),
          findsOneWidget,
        );
        expect(
          find.text('Enter a valid ISO-8601 end timestamp'),
          findsOneWidget,
        );

        // Change participant dropdowns and submit -> server 500 error shows inline error.
        await tester.tap(find.byKey(const Key('overrideOriginalDropdown')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sam Patel').last);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('overrideReplacementDropdown')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Alex Rivera').last);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('overrideStartField')),
          '2026-12-01T00:00:00Z',
        );
        await tester.enterText(
          find.byKey(const Key('overrideEndField')),
          '2026-12-02T00:00:00Z',
        );

        h.httpClient.queueResponse(
          statusCode: 500,
          body: jsonEncode(<String, Object?>{'error': 'DB write error'}),
        );
        await tester.tap(find.byKey(const Key('submitOverrideButton')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('overrideErrorBanner')), findsOneWidget);
        expect(find.textContaining('DB write error'), findsOneWidget);
      },
    );
  });
}
