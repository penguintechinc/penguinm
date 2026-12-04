import 'dart:convert';

import 'package:elder/core/elder_repositories.dart';
import 'package:elder/features/auth/elder_modules_repository.dart';
import 'package:elder/features/oncall/oncall_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_core/penguin_core.dart';

import '../../fixtures/elder_fixtures.dart';
import 'oncall_test_harness.dart';

void main() {
  group('activeIncidentsProvider', () {
    test(
      'filters to active incidents and sorts critical > urgent > high > medium by SLA',
      () async {
        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);

        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'items': <Map<String, Object?>>[
              ElderFixtures.issueItem(
                id: 1,
                title: 'Medium active incident',
                status: 'open',
                priority: 'medium',
                isIncident: true,
              ),
              ElderFixtures.issueItem(
                id: 2,
                title: 'Resolved critical incident (excluded)',
                status: 'resolved',
                priority: 'critical',
                isIncident: true,
              ),
              ElderFixtures.issueItem(
                id: 3,
                title: 'Non-incident high issue (excluded)',
                status: 'open',
                priority: 'high',
                isIncident: false,
              ),
              ElderFixtures.issueItem(
                id: 4,
                title: 'High active incident',
                status: 'open',
                priority: 'high',
                isIncident: true,
              ),
              ElderFixtures.issueItem(
                id: 5,
                title: 'Urgent active incident',
                status: 'in_progress',
                priority: 'urgent',
                isIncident: true,
              ),
              ElderFixtures.issueItem(
                id: 6,
                title: 'Critical active incident',
                status: 'in_progress',
                priority: 'critical',
                isIncident: true,
              ),
            ],
            'total': 6,
            'page': 1,
            'per_page': 50,
            'pages': 1,
          }),
        );

        final container = ProviderContainer(overrides: h.buildOverrides());
        addTearDown(container.dispose);

        final snapshot = await container.read(activeIncidentsProvider.future);
        expect(snapshot.fromCache, isFalse);
        expect(snapshot.data.map((i) => i.id).toList(), <int>[6, 5, 4, 1]);
      },
    );

    test('fails loud on server error when cache is cold', () async {
      final h = await OnCallTestHarness.create();
      addTearDown(h.dispose);
      h.httpClient.queueResponse(
        statusCode: 500,
        body: jsonEncode(<String, Object?>{'error': 'Database offline'}),
      );

      final container = ProviderContainer(overrides: h.buildOverrides());
      addTearDown(container.dispose);

      await expectLater(
        container.read(activeIncidentsProvider.future),
        throwsA(isA<ServerFailure>()),
      );
    });
  });

  group('onCallRotationsProvider', () {
    test(
      'uses fetchCurrentForOrg when numeric organizationId exists and tracks cache status',
      () async {
        final h = await OnCallTestHarness.create(organizationId: '3');
        addTearDown(h.dispose);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.rotationsPage()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.currentForOrgResponse(orgId: 3)),
        );

        final container = ProviderContainer(overrides: h.buildOverrides());
        addTearDown(container.dispose);

        await container.read(activeIncidentsProvider.future);
        final online = await container.read(onCallRotationsProvider.future);
        expect(online.fromCache, isFalse);
        expect(online.data, hasLength(3));
        expect(online.data[0].currentOncall?.identityName, 'Alex Rivera');
        expect(online.data[1].currentOncall?.isOverride, isTrue);
        expect(online.data[2].currentOncall, isNull);
        expect(
          container.read(onCallDashboardCacheStatusProvider).fromCache,
          isFalse,
        );

        // Advance clock and simulate NetworkFailure -> falls back to SQLite.
        h.clock.advance(const Duration(minutes: 20));
        h.httpClient.queueError(http.ClientException('Offline'));
        h.httpClient.queueError(http.ClientException('Offline'));

        container.invalidate(onCallRotationsProvider);
        final cached = await container.read(onCallRotationsProvider.future);
        expect(cached.fromCache, isTrue);
        expect(cached.fetchedAt, DateTime.utc(2026, 11, 27, 10, 0));
        final status = container.read(onCallDashboardCacheStatusProvider);
        expect(status.fromCache, isTrue);
        expect(status.fetchedAt, DateTime.utc(2026, 11, 27, 10, 0));
      },
    );

    test(
      'falls back to fetchRotationDetail per rotation when organizationId is non-numeric',
      () async {
        final h = await OnCallTestHarness.create(
          organizationId: 'org-uuid-non-numeric',
        );
        addTearDown(h.dispose);

        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'items': <Map<String, Object?>>[ElderFixtures.rotationItem(id: 11)],
            'total': 1,
            'page': 1,
            'per_page': 50,
            'pages': 1,
          }),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.rotationDetail()),
        );

        final container = ProviderContainer(overrides: h.buildOverrides());
        addTearDown(container.dispose);

        final result = await container.read(onCallRotationsProvider.future);
        expect(result.data, hasLength(1));
        expect(result.data.single.id, 11);
        expect(result.data.single.currentOncall?.identityName, 'Alex Rivera');
        expect(
          h.httpClient.seenRequests.last.url.path,
          '/api/v1/on-call/rotations/11',
        );
      },
    );
  });

  group('Module gating & approvals providers', () {
    test(
      'skips access_reviews and webhooks_alerting endpoints when modules are not effective',
      () async {
        final h = await OnCallTestHarness.create(
          accessReviewsEffective: false,
          webhooksAlertingEffective: false,
        );
        addTearDown(h.dispose);

        final container = ProviderContainer(overrides: h.buildOverrides());
        addTearDown(container.dispose);

        expect(container.read(accessReviewsEffectiveProvider), isFalse);
        expect(container.read(webhooksAlertingEffectiveProvider), isFalse);
        expect(
          await container.read(groupAccessRequestsProvider.future),
          isEmpty,
        );
        expect(
          await container.read(alertConfigurationsProvider.future),
          isEmpty,
        );
        expect(await container.read(notificationRulesProvider.future), isEmpty);
        expect(h.httpClient.seenRequests, isEmpty);
      },
    );

    test(
      'fetches group access requests, alert configurations, and notification rules when effective',
      () async {
        final h = await OnCallTestHarness.create(
          accessReviewsEffective: true,
          webhooksAlertingEffective: true,
        );
        addTearDown(h.dispose);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.pendingAccessRequestsResponse()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.alertConfigurationsResponse()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.notificationRulesResponse()),
        );

        final container = ProviderContainer(overrides: h.buildOverrides());
        addTearDown(container.dispose);

        final requests = await container.read(
          groupAccessRequestsProvider.future,
        );
        final configs = await container.read(
          alertConfigurationsProvider.future,
        );
        final rules = await container.read(notificationRulesProvider.future);

        expect(requests, hasLength(3));
        expect(configs, hasLength(3));
        expect(rules, hasLength(3));
      },
    );

    test(
      'OnCallActions executes approvals, flow promotions, access requests, and overrides',
      () async {
        final h = await OnCallTestHarness.create();
        addTearDown(h.dispose);

        final container = ProviderContainer(overrides: h.buildOverrides());
        addTearDown(container.dispose);
        final actions = container.read(onCallActionsProvider);

        // Blank rejection comment fails client-side validation with 0 HTTP calls.
        final badReject = await actions.rejectStreamExecution(
          'exec-stream-9901',
          comment: '   ',
        );
        expect(badReject.isOk, isFalse);
        expect(h.httpClient.seenRequests, isEmpty);

        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{'status': 'resumed'}),
        );
        final approvedStream = await actions.approveStreamExecution(
          'exec-stream-9901',
          comment: 'Looks good',
        );
        expect(approvedStream.isOk, isTrue);

        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{'status': 'rejected'}),
        );
        final rejectedStream = await actions.rejectStreamExecution(
          'exec-stream-9901',
          comment: 'Hold deploy',
        );
        expect(rejectedStream.isOk, isTrue);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowPromotionItem(status: 'approved')),
        );
        final approvedPromo = await actions.approveFlowPromotion(51);
        expect(approvedPromo.valueOrNull?.status, 'approved');

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowPromotionItem(status: 'rejected')),
        );
        final rejectedPromo = await actions.rejectFlowPromotion(52);
        expect(rejectedPromo.valueOrNull?.status, 'rejected');

        h.httpClient.queueResponse(
          statusCode: 202,
          body: jsonEncode(<String, Object?>{'status': 'queued'}),
        );
        final execPromo = await actions.executeFlowPromotion(53);
        expect(execPromo.valueOrNull?['status'], 'queued');

        h.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.groupAccessRequestItem(status: 'approved'),
          ),
        );
        final approvedReq = await actions.approveAccessRequest(61);
        expect(approvedReq.valueOrNull?.status, 'approved');

        h.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.groupAccessRequestItem(status: 'denied'),
          ),
        );
        final deniedReq = await actions.denyAccessRequest(62);
        expect(deniedReq.valueOrNull?.status, 'denied');

        h.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(ElderFixtures.overrideItem()),
        );
        final createdOverride = await actions.createOverride(
          11,
          originalIdentityId: 12,
          overrideIdentityId: 19,
          startDatetime: DateTime.utc(2026, 11, 28),
          endDatetime: DateTime.utc(2026, 11, 29),
          reason: 'Weekend swap',
        );
        expect(createdOverride.isOk, isTrue);
      },
    );

    test('aggregateOnCallCacheStatus selects oldest cached timestamp', () {
      final earlier = DateTime.utc(2026, 11, 27, 9, 0);
      final later = DateTime.utc(2026, 11, 27, 9, 30);
      final status = aggregateOnCallCacheStatus(<CachedSnapshot<Object?>?>[
        CachedSnapshot<String>(
          data: 'live',
          fetchedAt: earlier,
          fromCache: false,
        ),
        CachedSnapshot<String>(data: 'c1', fetchedAt: later, fromCache: true),
        CachedSnapshot<String>(data: 'c2', fetchedAt: earlier, fromCache: true),
      ]);
      expect(status.fromCache, isTrue);
      expect(status.fetchedAt, earlier);
    });

    test('toOnCallFailure wraps non-Failure errors in UnknownFailure', () {
      final f1 = toOnCallFailure(
        const ServerFailure(500, 'boom'),
        StackTrace.current,
      );
      expect(f1, isA<ServerFailure>());

      final f2 = toOnCallFailure(
        const FormatException('bad'),
        StackTrace.current,
      );
      expect(f2, isA<UnknownFailure>());

      final elderModules = const <ElderModuleStatus>[];
      expect(elderModules, isEmpty);
    });

    test(
      'sorts same-priority incidents by sooner slaBreachAt and handles extra org rotations',
      () async {
        final h = await OnCallTestHarness.create(organizationId: '3');
        addTearDown(h.dispose);

        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'items': <Map<String, Object?>>[
              <String, Object?>{
                ...ElderFixtures.issueItem(
                  id: 30,
                  priority: 'high',
                  status: 'open',
                  isIncident: true,
                ),
                'sla_breach_at': null,
              },
              <String, Object?>{
                ...ElderFixtures.issueItem(
                  id: 31,
                  priority: 'high',
                  status: 'open',
                  isIncident: true,
                ),
                'sla_breach_at': '2026-11-27T18:00:00Z',
              },
              <String, Object?>{
                ...ElderFixtures.issueItem(
                  id: 32,
                  priority: 'high',
                  status: 'open',
                  isIncident: true,
                ),
                'sla_breach_at': '2026-11-27T12:00:00Z',
              },
              ElderFixtures.issueItem(
                id: 33,
                priority: 'unknown_prio',
                status: 'open',
                isIncident: true,
              ),
            ],
            'total': 4,
            'page': 1,
            'per_page': 50,
            'pages': 1,
          }),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'items': <Map<String, Object?>>[ElderFixtures.rotationItem(id: 11)],
            'total': 1,
            'page': 1,
            'per_page': 50,
            'pages': 1,
          }),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'organization_id': 3,
            'rotations': <Map<String, Object?>>[
              <String, Object?>{
                'rotation_id': 11,
                'rotation_name': 'Platform SRE Primary',
                'current_oncall': ElderFixtures.currentOnCallItem(),
              },
              <String, Object?>{
                'rotation_id': 99,
                'rotation_name': 'Extra Org Rotation',
                'current_oncall': null,
              },
            ],
          }),
        );

        final container = ProviderContainer(overrides: h.buildOverrides());
        addTearDown(container.dispose);

        final incidents = await container.read(activeIncidentsProvider.future);
        expect(incidents.data.map((i) => i.id).toList(), <int>[32, 31, 30, 33]);

        final rotations = await container.read(onCallRotationsProvider.future);
        expect(rotations.data.map((r) => r.id).toList(), <int>[11, 99]);
      },
    );
  });
}
