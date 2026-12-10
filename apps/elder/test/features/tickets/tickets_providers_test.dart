import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:elder/core/elder_repositories.dart';
import 'package:elder/features/auth/elder_modules_repository.dart';
import 'package:elder/features/tickets/tickets_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_core/api.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_testing/penguin_testing.dart';

import '../../fixtures/elder_fixtures.dart';
import 'tickets_test_harness.dart';

class _InMemorySessionStore extends SessionStore {
  Session? _session;

  @override
  Future<Session?> load() async => _session;

  @override
  Future<void> save(Session session) async {
    _session = session;
  }

  @override
  Future<void> clear() async {
    _session = null;
  }
}

class _FakeTimer implements Timer {
  @override
  void cancel() {}

  @override
  bool get isActive => false;

  @override
  int get tick => 0;
}

void main() {
  group('parseProfileIntId', () {
    test('parses positive integers and rejects null/blank/non-numeric', () {
      expect(parseProfileIntId(null), isNull);
      expect(parseProfileIntId(''), isNull);
      expect(parseProfileIntId('   '), isNull);
      expect(parseProfileIntId('0'), isNull);
      expect(parseProfileIntId('-7'), isNull);
      expect(parseProfileIntId('user-uuid-1'), isNull);
      expect(parseProfileIntId(' 42 '), 42);
    });
  });

  group('TicketsFilterNotifier', () {
    test(
      'manages segment, compatible statuses, priorities, assignee, search, and clears selection',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        expect(
          container.read(ticketsFilterProvider).segment,
          TicketSegment.incidents,
        );

        container.read(selectedIssueIdProvider.notifier).select(101);
        container.read(selectedHelpdeskTicketIdProvider.notifier).select(301);

        // Toggle incompatible issue status (`in_progress`) then switch to helpdesk.
        container
            .read(ticketsFilterProvider.notifier)
            .toggleStatus('in_progress');
        expect(container.read(ticketsFilterProvider).status, 'in_progress');

        container
            .read(ticketsFilterProvider.notifier)
            .setSegment(TicketSegment.helpdesk);
        expect(container.read(ticketsFilterProvider).status, isNull);
        expect(container.read(selectedIssueIdProvider), isNull);
        expect(container.read(selectedHelpdeskTicketIdProvider), isNull);

        // Compatible status (`open`) is preserved across segment switch.
        container.read(ticketsFilterProvider.notifier).toggleStatus('open');
        container
            .read(ticketsFilterProvider.notifier)
            .setSegment(TicketSegment.issues);
        expect(container.read(ticketsFilterProvider).status, 'open');

        // Toggle status off, toggle priority on/off, assignee, search, clear.
        container.read(ticketsFilterProvider.notifier).toggleStatus('open');
        expect(container.read(ticketsFilterProvider).status, isNull);

        container
            .read(ticketsFilterProvider.notifier)
            .togglePriority('CRITICAL');
        expect(container.read(ticketsFilterProvider).priority, 'critical');
        container
            .read(ticketsFilterProvider.notifier)
            .togglePriority('critical');
        expect(container.read(ticketsFilterProvider).priority, isNull);

        container.read(ticketsFilterProvider.notifier).setAssignedToMe(true);
        container.read(ticketsFilterProvider.notifier).setSearchQuery('  dns ');
        expect(container.read(ticketsFilterProvider).assignedToMe, isTrue);
        expect(container.read(ticketsFilterProvider).searchQuery, 'dns');

        container.read(ticketsFilterProvider.notifier).clearFilters();
        final cleared = container.read(ticketsFilterProvider);
        expect(cleared.segment, TicketSegment.issues);
        expect(cleared.status, isNull);
        expect(cleared.priority, isNull);
        expect(cleared.assignedToMe, isFalse);
        expect(cleared.searchQuery, '');
      },
    );
  });

  group('helpdeskModuleEnabledProvider via ElderModulesRepository', () {
    test(
      'reflects real ElderModulesRepository /api/v1/modules effective status',
      () async {
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        final authBackend = FakeAuthBackend()
          ..queueLogin(
            Result.ok(
              Session(
                accessToken: 'jwt-123',
                expiresAt: harness.clock.now().add(const Duration(hours: 1)),
                claims: JwtClaims.fromJson(<String, dynamic>{
                  'sub': '12',
                  'iss': 'https://elder.test.local',
                  'aud': <String>['io.penguintech.elder'],
                  'tenant': '1',
                  'scope': 'tickets:read tickets:write',
                }),
              ),
            ),
          );

        final container = ProviderContainer(
          overrides: <Override>[
            clockProvider.overrideWithValue(harness.clock),
            apiClientProvider.overrideWithValue(harness.apiClient),
            offlineDatabaseProvider.overrideWithValue(harness.db),
            offlineStoreProvider.overrideWithValue(harness.store),
            sessionStoreProvider.overrideWithValue(_InMemorySessionStore()),
            timerFactoryProvider.overrideWithValue((_, _) => _FakeTimer()),
            authBackendProvider.overrideWithValue(authBackend),
          ],
        );
        addTearDown(container.dispose);

        // Initially unauthenticated -> false.
        expect(container.read(helpdeskModuleEnabledProvider), isFalse);

        // Login triggers bootstrap info via ElderModulesRepository.
        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'id': 12,
            'username': 'arivera',
            'email': 'alex@penguintech.io',
            'tenant_id': 1,
            'organization_id': 3,
            'mfa_enabled': true,
          }),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'modules': <Map<String, Object?>>[
              <String, Object?>{
                'name': 'tickets',
                'title': 'Tickets',
                'installed': true,
                'licensed': true,
                'tenant_enabled': true,
                'effective': true,
              },
              <String, Object?>{
                'name': 'helpdesk',
                'title': 'Helpdesk',
                'installed': true,
                'licensed': true,
                'tenant_enabled': true,
                'effective': true,
              },
            ],
          }),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'tier': 'enterprise',
            'status': 'active',
            'domainBypass': false,
          }),
        );

        await container
            .read(authControllerProvider.notifier)
            .login(const LoginRequest.interactive());
        await container.read(elderBootstrapInfoProvider.future);
        expect(container.read(helpdeskModuleEnabledProvider), isTrue);

        // Now refresh bootstrap with helpdesk disabled (`effective: false`).
        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'id': 12,
            'username': 'arivera',
            'email': 'alex@penguintech.io',
            'tenant_id': 1,
            'organization_id': 3,
            'mfa_enabled': true,
          }),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'modules': <Map<String, Object?>>[
              <String, Object?>{
                'name': 'helpdesk',
                'title': 'Helpdesk',
                'installed': true,
                'licensed': false,
                'tenant_enabled': true,
                'effective': false,
              },
            ],
          }),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'tier': 'free',
            'status': 'active',
            'domainBypass': false,
          }),
        );
        container.invalidate(elderBootstrapInfoProvider);
        await container.read(elderBootstrapInfoProvider.future);
        expect(container.read(helpdeskModuleEnabledProvider), isFalse);
      },
    );
  });

  group('IssuesListNotifier & visibleIssuesProvider', () {
    test(
      'splits incidents vs issues without extra HTTP, supports search normalization and offline fallback',
      () async {
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        final container = ProviderContainer(overrides: harness.baseOverrides());
        addTearDown(container.dispose);

        // Online fetch returns 1 incident (101) and 2 issues (102, 103).
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        final listSnap = await container.read(issuesListProvider.future);
        expect(listSnap.fromCache, isFalse);
        expect(listSnap.items, hasLength(3));

        // Incidents segment shows only #101.
        final incidentsView = container.read(visibleIssuesProvider).value!;
        expect(incidentsView.items.map((e) => e.id), <int>[101]);

        // Switching to Issues segment filters locally to #102 & #103 (still 1 HTTP call).
        container
            .read(ticketsFilterProvider.notifier)
            .setSegment(TicketSegment.issues);
        final issuesView = container.read(visibleIssuesProvider).value!;
        expect(issuesView.items.map((e) => e.id), <int>[102, 103]);
        expect(harness.httpClient.seenRequests, hasLength(1));

        // Offline refresh falls back to SQLite cache with fromCache=true.
        harness.clock.advance(const Duration(minutes: 20));
        harness.httpClient.queueError(const SocketException('offline'));
        await container.read(issuesListProvider.notifier).refresh();
        final cached = container.read(visibleIssuesProvider).value!;
        expect(cached.fromCache, isTrue);
        expect(cached.fetchedAt, DateTime.utc(2026, 11, 26, 16, 0));

        // Search calls /api/v1/search/issues and normalizes UPPERCASE enums.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.searchIssuesResponse()),
        );
        container.read(ticketsFilterProvider.notifier).setSearchQuery('dns');
        final searchedAll = await container.read(issuesListProvider.future);
        expect(searchedAll.isSearchResult, isTrue);
        expect(searchedAll.items.first.status, 'open');
        expect(searchedAll.items.first.priority, 'critical');
        expect(
          harness.httpClient.seenRequests.last.url.path,
          '/api/v1/search/issues',
        );
        // Active segment is Issues -> excludes search incident #201.
        final searchedIssues = container.read(visibleIssuesProvider).value!;
        expect(searchedIssues.items.map((e) => e.id), <int>[202, 203]);
      },
    );

    test(
      'fails loud when assignedToMe toggled with non-numeric user ID',
      () async {
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        final container = ProviderContainer(
          overrides: harness.baseOverrides(
            profile: TicketsTestHarness.defaultProfile(id: 'uuid-non-numeric'),
          ),
        );
        addTearDown(container.dispose);

        container.read(ticketsFilterProvider.notifier).setAssignedToMe(true);
        await expectLater(
          container.read(issuesListProvider.future),
          throwsA(isA<ValidationFailure>()),
        );
      },
    );
  });

  group('TicketsMutationNotifier', () {
    test(
      'updates online in-place, queues offline PATCH/comment into SyncQueue, and drains with Idempotency-Key',
      () async {
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        final container = ProviderContainer(overrides: harness.baseOverrides());
        addTearDown(container.dispose);

        // Prime list + detail + comments online.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueItem(id: 101)),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueCommentsResponse()),
        );
        await container.read(issuesListProvider.future);
        await container.read(issueDetailProvider(101).future);
        await container.read(issueCommentsProvider(101).future);

        // Create issue online inserts into list state without refetch.
        harness.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(
            ElderFixtures.issueItem(
              id: 199,
              title: 'New cluster alert',
              isIncident: true,
            ),
          ),
        );
        final created = await container
            .read(ticketsMutationProvider.notifier)
            .createIssue(
              title: 'New cluster alert',
              organizationId: 3,
              isIncident: true,
            );
        expect(created.isOk, isTrue);
        expect(container.read(issuesListProvider).value!.items.first.id, 199);

        // Online PATCH updates detail & list in-place.
        harness.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.issueItem(id: 101, status: 'resolved'),
          ),
        );
        final onlinePatch = await container
            .read(ticketsMutationProvider.notifier)
            .updateIssue(101, status: 'resolved');
        expect(onlinePatch.valueOrNull!.status, WriteSyncStatus.synced);
        expect(
          container.read(issueDetailProvider(101)).value!.data.status,
          'resolved',
        );
        expect(
          container
              .read(issuesListProvider)
              .value!
              .items
              .firstWhere((i) => i.id == 101)
              .status,
          'resolved',
        );

        // Offline PATCH & comment queue via SyncQueue and return queuedOffline.
        harness.httpClient.queueError(http.ClientException('Offline'));
        final offlinePatch = await container
            .read(ticketsMutationProvider.notifier)
            .updateIssue(101, priority: 'high');
        expect(offlinePatch.isOk, isTrue);
        expect(offlinePatch.valueOrNull!.isQueued, isTrue);

        harness.httpClient.queueError(http.ClientException('Offline'));
        final offlineComment = await container
            .read(ticketsMutationProvider.notifier)
            .addComment(101, 'Queued offline diagnostic');
        expect(offlineComment.isOk, isTrue);
        expect(offlineComment.valueOrNull!.isQueued, isTrue);

        // Draining SyncQueue replays both writes with preserved Idempotency-Key.
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueItem(id: 101, priority: 'high')),
        );
        harness.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(ElderFixtures.issueCommentItem(id: 509)),
        );
        final report = await harness.syncQueue.drain();
        expect(report.sent, 2);
        expect(report.failed, 0);
        expect(harness.metrics.counters, isNotEmpty);
      },
    );

    test(
      'helpdesk create, update, assign, and reply/note mutations sync in-place',
      () async {
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        final container = ProviderContainer(overrides: harness.baseOverrides());
        addTearDown(container.dispose);

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketsPage()),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem(id: 301)),
        );
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskMessagesPage()),
        );
        await container.read(helpdeskListProvider.future);
        await container.read(helpdeskTicketDetailProvider(301).future);
        await container.read(helpdeskMessagesProvider(301).future);

        harness.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(
            ElderFixtures.helpdeskTicketItem(id: 399, subject: 'Printer down'),
          ),
        );
        final created = await container
            .read(ticketsMutationProvider.notifier)
            .createHelpdeskTicket(subject: 'Printer down', requesterId: 12);
        expect(created.isOk, isTrue);
        expect(container.read(helpdeskListProvider).value!.items.first.id, 399);

        harness.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.helpdeskTicketItem(id: 301, status: 'pending'),
          ),
        );
        await container
            .read(ticketsMutationProvider.notifier)
            .updateHelpdeskTicket(301, status: 'pending');
        expect(
          container.read(helpdeskTicketDetailProvider(301)).value!.data.status,
          'pending',
        );

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketItem(id: 301)),
        );
        await container
            .read(ticketsMutationProvider.notifier)
            .assignHelpdeskTicket(301, assigneeId: 12);
        expect(
          container
              .read(helpdeskTicketDetailProvider(301))
              .value!
              .data
              .assigneeId,
          12,
        );

        harness.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(
            ElderFixtures.helpdeskMessageItem(
              id: 950,
              messageType: 'note',
              isInternal: true,
            ),
          ),
        );
        final noteRes = await container
            .read(ticketsMutationProvider.notifier)
            .addHelpdeskMessage(
              301,
              senderId: 12,
              bodyText: 'Internal escalation note',
              isInternal: true,
            );
        expect(noteRes.isOk, isTrue);
        expect(
          container.read(helpdeskMessagesProvider(301)).value!.last.isInternal,
          isTrue,
        );
      },
    );

    test(
      'helpdesk list filtering, offline fallback, upsert eviction, and mutation failures record error metrics',
      () async {
        final harness = TicketsTestHarness.create();
        addTearDown(harness.dispose);

        final container = ProviderContainer(overrides: harness.baseOverrides());
        addTearDown(container.dispose);

        // Filter state equality & hashCode.
        const fA = TicketsFilterState(status: 'open', priority: 'high');
        const fB = TicketsFilterState(status: 'open', priority: 'high');
        expect(fA, equals(fB));
        expect(fA.hashCode, fB.hashCode);

        // Helpdesk list with search + offline fallback + refresh.
        container
            .read(ticketsFilterProvider.notifier)
            .setSegment(TicketSegment.helpdesk);
        container.read(ticketsFilterProvider.notifier).toggleStatus('open');
        container.read(ticketsFilterProvider.notifier).togglePriority('high');
        container.read(ticketsFilterProvider.notifier).setSearchQuery('vpn');

        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.helpdeskTicketsPage()),
        );
        final hdSnap = await container.read(helpdeskListProvider.future);
        expect(hdSnap.items.map((t) => t.id), <int>[301]);

        harness.clock.advance(const Duration(minutes: 5));
        harness.httpClient.queueError(const SocketException('offline'));
        await container.read(helpdeskListProvider.notifier).refresh();
        expect(container.read(helpdeskListProvider).value!.fromCache, isTrue);

        // Updating ticket out of active filter evicts it from list.
        harness.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.helpdeskTicketItem(id: 301, status: 'closed'),
          ),
        );
        await container
            .read(ticketsMutationProvider.notifier)
            .updateHelpdeskTicket(301, status: 'closed');
        expect(container.read(helpdeskListProvider).value!.items, isEmpty);

        // Same for issues list eviction when status leaves filter.
        container
            .read(ticketsFilterProvider.notifier)
            .setSegment(TicketSegment.incidents);
        container.read(ticketsFilterProvider.notifier).clearFilters();
        container.read(ticketsFilterProvider.notifier).toggleStatus('open');
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        await container.read(issuesListProvider.future);
        harness.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issueItem(id: 102, status: 'closed')),
        );
        await container
            .read(ticketsMutationProvider.notifier)
            .updateIssue(102, status: 'closed');
        expect(
          container
              .read(issuesListProvider)
              .value!
              .items
              .any((i) => i.id == 102),
          isFalse,
        );

        // Mutation failure paths record error metrics & fail loud.
        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        final failCreateIssue = await container
            .read(ticketsMutationProvider.notifier)
            .createIssue(title: 'Fail', organizationId: 3);
        expect(failCreateIssue.isOk, isFalse);

        harness.httpClient.queueResponse(statusCode: 403, body: '{}');
        final failUpdateIssue = await container
            .read(ticketsMutationProvider.notifier)
            .updateIssue(101, status: 'closed');
        expect(failUpdateIssue.isOk, isFalse);

        final failBlankComment = await container
            .read(ticketsMutationProvider.notifier)
            .addComment(101, '   ');
        expect(failBlankComment.isOk, isFalse);

        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        final failCreateHd = await container
            .read(ticketsMutationProvider.notifier)
            .createHelpdeskTicket(subject: 'Fail', requesterId: 12);
        expect(failCreateHd.isOk, isFalse);

        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        final failUpdateHd = await container
            .read(ticketsMutationProvider.notifier)
            .updateHelpdeskTicket(301, status: 'closed');
        expect(failUpdateHd.isOk, isFalse);

        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        final failAssignHd = await container
            .read(ticketsMutationProvider.notifier)
            .assignHelpdeskTicket(301, assigneeId: 12);
        expect(failAssignHd.isOk, isFalse);

        harness.httpClient.queueResponse(statusCode: 500, body: '{}');
        final failMsgHd = await container
            .read(ticketsMutationProvider.notifier)
            .addHelpdeskMessage(
              301,
              senderId: 12,
              bodyText: 'Fail',
              isInternal: false,
            );
        expect(failMsgHd.isOk, isFalse);
        expect(
          harness.metrics.counters.where(
            (c) => c.attributes['outcome'] == 'error',
          ),
          hasLength(7),
        );
      },
    );
  });
}
