import 'dart:convert';
import 'dart:math';

import 'package:elder/core/elder_repositories.dart';
import 'package:elder/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_testing/penguin_testing.dart';

import '../fixtures/elder_fixtures.dart';

({
  ScriptedHttpClient httpClient,
  PenguinApiClient apiClient,
  OfflineDatabase db,
  SqliteOfflineStore store,
  SyncQueue syncQueue,
  FakeClock clock,
  FakeConnectivityMonitor connectivity,
})
_createHarness() {
  final httpClient = ScriptedHttpClient(delayFn: (_) async {});
  final clock = FakeClock(DateTime.utc(2026, 11, 27, 10, 0));
  final connectivity = FakeConnectivityMonitor(ConnectivityStatus.online);
  final db = OfflineDatabase.inMemory();
  final store = SqliteOfflineStore(db, clock: clock);
  final tokens = FakeTokenProvider(initialToken: 'test-elder-jwt');
  final config = AppConfig(
    productKey: 'elder',
    appVersion: '4.0.0',
    environment: PenguinEnvironment.prealpha,
    apiBaseUrl: Uri.parse('https://elder.test.local'),
    licenseServerUrl: 'https://license.penguintech.io',
  );
  final apiClient = PenguinApiClient(
    config: config,
    tokens: tokens,
    inner: httpClient,
    retry: const RetryPolicy(maxAttempts: 1, jitter: false),
  );
  final syncQueue = SyncQueue(
    db: db,
    api: apiClient,
    connectivity: connectivity,
    log: ConsoleLogger(clock: clock, sink: (_) {}),
    retry: const RetryPolicy(
      maxAttempts: 2,
      baseDelay: Duration.zero,
      jitter: false,
    ),
    clock: clock,
  );
  return (
    httpClient: httpClient,
    apiClient: apiClient,
    db: db,
    store: store,
    syncQueue: syncQueue,
    clock: clock,
    connectivity: connectivity,
  );
}

void main() {
  group('parseElderErrorResponse', () {
    test(
      'maps 401/403 to AuthFailure, 422/details to ValidationFailure, others to ServerFailure',
      () {
        final f401 = parseElderErrorResponse(401, <String, Object?>{
          'error': 'Unauthorized',
        });
        expect(f401, isA<AuthFailure>());

        final f403 = parseElderErrorResponse(
          403,
          ElderFixtures.elderAuthError(),
        );
        expect(
          f403,
          isA<AuthFailure>().having(
            (f) => f.message,
            'message',
            "Missing required scope: 'issues:write'",
          ),
        );

        final f422 = parseElderErrorResponse(
          422,
          ElderFixtures.elderValidationDetailsError(),
        );
        expect(
          f422,
          isA<ValidationFailure>()
              .having((f) => f.field, 'field', 'end_datetime')
              .having(
                (f) => f.message,
                'message',
                contains('override_identity_id'),
              ),
        );

        final fPydantic = parseElderErrorResponse(400, <String, Object?>{
          'error': 'Validation failed',
          'validation_errors': <Map<String, Object?>>[
            <String, Object?>{
              'loc': <String>['body', 'title'],
              'msg': 'Field required',
            },
          ],
        });
        expect(
          fPydantic,
          isA<ValidationFailure>().having(
            (f) => f.field,
            'field',
            'body.title',
          ),
        );

        final f404 = parseElderErrorResponse(404, <String, Object?>{
          'error': 'Not found',
          'message': 'Issue 999 does not exist',
        });
        expect(
          f404,
          isA<ServerFailure>()
              .having((f) => f.statusCode, 'statusCode', 404)
              .having((f) => f.message, 'message', contains('Not found'))
              .having((f) => f.message, 'message', contains('Issue 999')),
        );

        final fNull = parseElderErrorResponse(503, null);
        expect(
          fNull,
          isA<ServerFailure>().having((f) => f.statusCode, 'statusCode', 503),
        );
      },
    );
  });

  group('ElderIssuesRepository', () {
    test(
      'caches fetchIssues online and falls back to SQLite on NetworkFailure only',
      () async {
        final h = _createHarness();
        addTearDown(() async {
          await h.syncQueue.dispose();
          await h.connectivity.dispose();
          h.apiClient.close();
          h.db.close();
        });
        final repo = ElderIssuesRepository(
          client: h.apiClient,
          offlineStore: h.store,
          syncQueue: h.syncQueue,
          clock: h.clock,
          random: Random(42),
        );

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        final online = await repo.fetchIssues(status: 'open', page: 1);
        expect(online.isOk, isTrue);
        final onlineSnap = online.valueOrNull!;
        expect(onlineSnap.fromCache, isFalse);
        expect(onlineSnap.fetchedAt, DateTime.utc(2026, 11, 27, 10, 0));
        expect(onlineSnap.data.items, hasLength(3));
        expect(
          h.httpClient.seenRequests.single.url.queryParameters['status'],
          'open',
        );

        h.clock.advance(const Duration(minutes: 15));
        h.httpClient.queueError(http.ClientException('Network unreachable'));
        final offlineCached = await repo.fetchIssues(status: 'open', page: 1);
        expect(offlineCached.isOk, isTrue);
        final cachedSnap = offlineCached.valueOrNull!;
        expect(cachedSnap.fromCache, isTrue);
        expect(cachedSnap.fetchedAt, DateTime.utc(2026, 11, 27, 10, 0));
        expect(cachedSnap.data.items.first.id, 101);

        // Cold cache misses fail loudly instead of returning fake empty data.
        h.httpClient.queueError(http.ClientException('Offline'));
        final coldMiss = await repo.fetchIssues(status: 'closed');
        expect(coldMiss.isOk, isFalse);

        // Non-network server/auth failures must NOT be masked by cached data.
        h.httpClient.queueResponse(
          statusCode: 403,
          body: jsonEncode(ElderFixtures.elderAuthError()),
        );
        final forbidden = await repo.fetchIssues(status: 'open', page: 1);
        expect(forbidden.isOk, isFalse);
        expect(
          (forbidden as Err<CachedSnapshot<PagedResult<ElderIssue>>>).failure,
          isA<AuthFailure>(),
        );
      },
    );

    test(
      'searchIssues normalizes UPPERCASE enums and fetch detail/comments/links/resources work',
      () async {
        final h = _createHarness();
        addTearDown(() async {
          await h.syncQueue.dispose();
          await h.connectivity.dispose();
          h.apiClient.close();
          h.db.close();
        });
        final repo = ElderIssuesRepository(
          client: h.apiClient,
          offlineStore: h.store,
          syncQueue: h.syncQueue,
          clock: h.clock,
        );

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.searchIssuesResponse()),
        );
        final searchRes = await repo.searchIssues(q: 'dns', status: 'OPEN');
        expect(searchRes.isOk, isTrue);
        expect(searchRes.valueOrNull!.items.first.status, 'open');
        expect(searchRes.valueOrNull!.items.first.priority, 'critical');

        h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.issueItem()));
        h.httpClient.queueError(http.ClientException('Offline'));
        final detailOnline = await repo.fetchIssue(101);
        final detailOffline = await repo.fetchIssue(101);
        expect(detailOnline.valueOrNull!.fromCache, isFalse);
        expect(detailOffline.valueOrNull!.fromCache, isTrue);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueCommentsResponse()),
        );
        h.httpClient.queueError(http.ClientException('Offline'));
        final commentsOnline = await repo.fetchComments(101);
        final commentsOffline = await repo.fetchComments(101);
        expect(commentsOnline.valueOrNull!.data, hasLength(3));
        expect(commentsOffline.valueOrNull!.fromCache, isTrue);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueLinksResponse()),
        );
        final links = await repo.fetchIssueLinks(101);
        expect(links.valueOrNull!, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueResourcesResponse()),
        );
        final resources = await repo.fetchIssueResources(101);
        expect(resources.valueOrNull!, hasLength(3));
      },
    );

    test(
      'createIssue validates inputs and updateIssue / addComment queue via SyncQueue on NetworkFailure',
      () async {
        final h = _createHarness();
        addTearDown(() async {
          await h.syncQueue.dispose();
          await h.connectivity.dispose();
          h.apiClient.close();
          h.db.close();
        });
        final repo = ElderIssuesRepository(
          client: h.apiClient,
          offlineStore: h.store,
          syncQueue: h.syncQueue,
          clock: h.clock,
          random: Random(7),
        );

        final invalidCreate = await repo.createIssue(
          title: '   ',
          organizationId: 3,
        );
        expect(
          (invalidCreate as Err<ElderIssue>).failure,
          isA<ValidationFailure>(),
        );

        h.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(ElderFixtures.issueItem()),
        );
        final created = await repo.createIssue(
          title: 'Edge gateway TLS spike',
          organizationId: 3,
          priority: 'critical',
          isIncident: true,
        );
        expect(created.isOk, isTrue);
        final createBody =
            jsonDecode(h.httpClient.seenRequests.last.body)
                as Map<String, Object?>;
        expect(createBody['is_incident'], 1);

        // Offline PATCH queues in SyncQueue with UUID Idempotency-Key.
        h.httpClient.queueError(http.ClientException('Offline'));
        final queuedPatch = await repo.updateIssue(101, status: 'resolved');
        expect(queuedPatch.isOk, isTrue);
        expect(queuedPatch.valueOrNull!.status, WriteSyncStatus.queuedOffline);
        final patchKey = queuedPatch.valueOrNull!.idempotencyKey;
        expect(patchKey, isNotNull);

        // Offline comment POST also queues in SyncQueue.
        final blankComment = await repo.addComment(101, '   ');
        expect(
          (blankComment as Err<WriteResult<ElderIssueComment>>).failure,
          isA<ValidationFailure>(),
        );

        h.httpClient.queueError(http.ClientException('Offline'));
        final queuedComment = await repo.addComment(
          101,
          'Queued offline remediation note',
        );
        expect(queuedComment.valueOrNull!.isQueued, isTrue);
        final commentKey = queuedComment.valueOrNull!.idempotencyKey;

        // Draining SyncQueue replays both writes with the exact preserved Idempotency-Keys.
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueItem(status: 'resolved')),
        );
        h.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(ElderFixtures.issueCommentItem()),
        );
        final report = await h.syncQueue.drain();
        expect(report.sent, 2);
        expect(report.failed, 0);

        final replayed = h.httpClient.seenRequests.sublist(
          h.httpClient.seenRequests.length - 2,
        );
        expect(replayed[0].method, 'PATCH');
        expect(replayed[0].url.path, '/api/v1/issues/101');
        expect(replayed[0].headers['idempotency-key'], patchKey);
        expect(replayed[1].method, 'POST');
        expect(replayed[1].url.path, '/api/v1/issues/101/comments');
        expect(replayed[1].headers['idempotency-key'], commentKey);
      },
    );

    test(
      'helpdesk endpoints cache reads and send sender_id on addHelpdeskMessage',
      () async {
        final h = _createHarness();
        addTearDown(() async {
          await h.syncQueue.dispose();
          await h.connectivity.dispose();
          h.apiClient.close();
          h.db.close();
        });
        final repo = ElderIssuesRepository(
          client: h.apiClient,
          offlineStore: h.store,
          syncQueue: h.syncQueue,
          clock: h.clock,
        );

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketsPage()),
        );
        h.httpClient.queueError(http.ClientException('Offline'));
        final ticketsOnline = await repo.fetchHelpdeskTickets(teamId: 4);
        final ticketsOffline = await repo.fetchHelpdeskTickets(teamId: 4);
        expect(ticketsOnline.valueOrNull!.data.items, hasLength(3));
        expect(ticketsOffline.valueOrNull!.fromCache, isTrue);
        expect(
          h.httpClient.seenRequests.first.url.queryParameters['hd_team_id'],
          '4',
        );

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem()),
        );
        final ticket = await repo.fetchHelpdeskTicket(301);
        expect(ticket.valueOrNull!.data.id, 301);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskMessagesPage()),
        );
        final msgs = await repo.fetchHelpdeskMessages(301);
        expect(msgs.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskStats()),
        );
        h.httpClient.queueError(http.ClientException('Offline'));
        final statsOnline = await repo.fetchHelpdeskStats();
        final statsOffline = await repo.fetchHelpdeskStats();
        expect(statsOnline.valueOrNull!.data.slaCompliancePercent, 97.2);
        expect(statsOffline.valueOrNull!.fromCache, isTrue);

        h.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(ElderFixtures.helpdeskTicketItem()),
        );
        final createdTicket = await repo.createHelpdeskTicket(
          subject: 'New VPN issue',
          requesterId: 25,
        );
        expect(createdTicket.isOk, isTrue);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem(status: 'pending')),
        );
        final updatedTicket = await repo.updateHelpdeskTicket(
          301,
          status: 'pending',
        );
        expect(updatedTicket.valueOrNull!.status, 'pending');

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem()),
        );
        final assignedTicket = await repo.assignHelpdeskTicket(
          301,
          assigneeId: 12,
        );
        expect(assignedTicket.valueOrNull!.assigneeId, 12);

        h.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(ElderFixtures.helpdeskMessageItem()),
        );
        final msg = await repo.addHelpdeskMessage(
          301,
          senderId: 12,
          bodyText: 'Sharing kernel logs.',
          isInternal: false,
        );
        expect(msg.isOk, isTrue);
        final sentBody =
            jsonDecode(h.httpClient.seenRequests.last.body)
                as Map<String, Object?>;
        expect(sentBody['sender_id'], 12);
      },
    );
  });

  group('ElderOnCallRepository', () {
    test(
      'handles rotations, overrides validation, escalations, history, current, and alerting',
      () async {
        final h = _createHarness();
        addTearDown(() async {
          await h.syncQueue.dispose();
          await h.connectivity.dispose();
          h.apiClient.close();
          h.db.close();
        });
        final repo = ElderOnCallRepository(
          client: h.apiClient,
          offlineStore: h.store,
          clock: h.clock,
        );

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.rotationsPage()),
        );
        h.httpClient.queueError(http.ClientException('Offline'));
        final rotOnline = await repo.fetchRotations(orgId: 3);
        final rotOffline = await repo.fetchRotations(orgId: 3);
        expect(rotOnline.valueOrNull!.data.items, hasLength(3));
        expect(rotOffline.valueOrNull!.fromCache, isTrue);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.rotationDetail()),
        );
        final detail = await repo.fetchRotationDetail(11);
        expect(detail.valueOrNull!.data.participants, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.overridesPage()),
        );
        final overrides = await repo.fetchOverrides(11);
        expect(overrides.valueOrNull!.items, hasLength(3));

        final invalidOverride = await repo.createOverride(
          11,
          originalIdentityId: 12,
          overrideIdentityId: 19,
          startDatetime: DateTime.utc(2026, 11, 29),
          endDatetime: DateTime.utc(2026, 11, 28),
        );
        expect(
          (invalidOverride as Err<OnCallOverride>).failure,
          isA<ValidationFailure>(),
        );

        h.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(ElderFixtures.overrideItem()),
        );
        final createdOverride = await repo.createOverride(
          11,
          originalIdentityId: 12,
          overrideIdentityId: 19,
          startDatetime: DateTime.utc(2026, 11, 28),
          endDatetime: DateTime.utc(2026, 11, 29),
          reason: 'KubeCon travel',
        );
        expect(createdOverride.valueOrNull!.overrideIdentityId, 19);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.escalationsPage()),
        );
        final escalations = await repo.fetchEscalations(11);
        expect(escalations.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.shiftsHistoryPage()),
        );
        final history = await repo.fetchHistory(11);
        expect(history.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.currentForOrgResponse()),
        );
        h.httpClient.queueError(http.ClientException('Offline'));
        final currentOrg = await repo.fetchCurrentForOrg(3);
        final currentOrgCached = await repo.fetchCurrentForOrg(3);
        expect(currentOrg.valueOrNull!.data, hasLength(3));
        expect(currentOrgCached.valueOrNull!.fromCache, isTrue);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.currentForServiceResponse()),
        );
        final currentSvc = await repo.fetchCurrentForService(42);
        expect(currentSvc.valueOrNull!.data.single.rotationId, 11);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.alertConfigurationsResponse()),
        );
        final alerts = await repo.fetchAlertConfigurations(organizationId: 3);
        expect(alerts.valueOrNull![0].enabled, isTrue);
        expect(alerts.valueOrNull![1].enabled, isFalse);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.notificationRulesResponse()),
        );
        final rules = await repo.fetchNotificationRules(organizationId: 3);
        expect(rules.valueOrNull![0].configJson['target'], '#oncall-dal2');
      },
    );
  });
}
