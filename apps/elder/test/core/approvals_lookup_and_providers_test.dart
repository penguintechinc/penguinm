import 'dart:async';
import 'dart:convert';

import 'package:elder/core/elder_providers.dart';
import 'package:elder/core/elder_repositories.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_core/api.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_testing/penguin_testing.dart';

import '../fixtures/elder_fixtures.dart';

({
  ScriptedHttpClient httpClient,
  PenguinApiClient apiClient,
  OfflineDatabase db,
  SqliteOfflineStore store,
  FakeClock clock,
})
_createLookupHarness() {
  final httpClient = ScriptedHttpClient(delayFn: (_) async {});
  final clock = FakeClock(DateTime.utc(2026, 11, 27, 11, 0));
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
  return (
    httpClient: httpClient,
    apiClient: apiClient,
    db: db,
    store: store,
    clock: clock,
  );
}

void main() {
  group('ElderApprovalsRepository', () {
    test(
      'handles stream approvals, flow promotions (numeric id & comments), and group access requests',
      () async {
        final h = _createLookupHarness();
        addTearDown(() {
          h.apiClient.close();
          h.db.close();
        });
        final repo = ElderApprovalsRepository(client: h.apiClient);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.streamApprovalsResponse()),
        );
        final approvals = await repo.fetchStreamApprovals();
        expect(approvals.valueOrNull!, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{'status': 'resumed'}),
        );
        final approvedExec = await repo.approveStreamExecution(
          'exec-stream-9901',
          comment: 'Verified canary metrics',
        );
        expect(approvedExec.valueOrNull!['status'], 'resumed');

        // Client-side guard blocks empty reject comment without hitting HTTP.
        final emptyReject = await repo.rejectStreamExecution(
          'exec-stream-9901',
          comment: '   ',
        );
        expect(
          (emptyReject as Err<Map<String, Object?>>).failure,
          isA<ValidationFailure>().having((f) => f.field, 'field', 'comment'),
        );

        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{'status': 'rejected'}),
        );
        final rejectedExec = await repo.rejectStreamExecution(
          'exec-stream-9901',
          comment: 'Hold deploy until CVE patched',
        );
        expect(rejectedExec.valueOrNull!['status'], 'rejected');

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowPromotionsPage()),
        );
        final promotions = await repo.fetchFlowPromotions();
        expect(promotions.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowPromotionItem(status: 'approved')),
        );
        final approvedPromo = await repo.approveFlowPromotion(
          51,
          comments: 'Looks healthy',
        );
        expect(approvedPromo.valueOrNull!.status, 'approved');
        final approveBody =
            jsonDecode(h.httpClient.seenRequests.last.body)
                as Map<String, Object?>;
        expect(approveBody.containsKey('comments'), isTrue);
        expect(
          h.httpClient.seenRequests.last.url.path,
          '/api/v1/flows/promotions/51/approve',
        );

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowPromotionItem(status: 'rejected')),
        );
        final rejectedPromo = await repo.rejectFlowPromotion(
          51,
          comments: 'Failing smoke check',
        );
        expect(rejectedPromo.valueOrNull!.status, 'rejected');

        h.httpClient.queueResponse(
          statusCode: 202,
          body: jsonEncode(<String, Object?>{
            'promotion_id': 'prom-51-gamma',
            'execution_id': 'flow-exec-1',
            'status': 'queued',
          }),
        );
        final execPromo = await repo.executeFlowPromotion(51);
        expect(execPromo.valueOrNull!['status'], 'queued');

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.pendingAccessRequestsResponse()),
        );
        final pendingReqs = await repo.fetchPendingAccessRequests();
        expect(pendingReqs.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.groupAccessRequestItem(status: 'approved'),
          ),
        );
        final approvedReq = await repo.approveAccessRequest(
          61,
          comment: 'Approved for incident window',
        );
        expect(approvedReq.valueOrNull!.status, 'approved');

        h.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.groupAccessRequestItem(status: 'denied'),
          ),
        );
        final deniedReq = await repo.denyAccessRequest(
          61,
          comment: 'Use read-only viewer role instead',
        );
        expect(deniedReq.valueOrNull!.status, 'denied');
      },
    );
  });

  group('ElderLookupRepository', () {
    test(
      'handles universal search, suggestions, village_id lookup, entities, services, and vulns',
      () async {
        final h = _createLookupHarness();
        addTearDown(() {
          h.apiClient.close();
          h.db.close();
        });
        final repo = ElderLookupRepository(
          client: h.apiClient,
          offlineStore: h.store,
          clock: h.clock,
        );

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.universalSearchResponse()),
        );
        final searchRes = await repo.search('dal2');
        expect(searchRes.valueOrNull!.entities, hasLength(2));
        expect(searchRes.valueOrNull!.issues.single.priority, 'critical');

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.searchSuggestResponse()),
        );
        final suggestions = await repo.suggest('envoy');
        expect(suggestions.valueOrNull!, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.villageIdResolutionIssue()),
        );
        final resolved = await repo.resolveVillageId('vlg-inc101');
        expect(resolved.valueOrNull!.resourceId, '101');

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.entitiesPage()),
        );
        h.httpClient.queueError(http.ClientException('Offline'));
        final entities = await repo.fetchEntities();
        final entitiesCached = await repo.fetchEntities();
        expect(entities.valueOrNull!.data.items, hasLength(3));
        expect(entitiesCached.valueOrNull!.fromCache, isTrue);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.entityItem()),
        );
        final entityDetail = await repo.fetchEntityDetail(401);
        expect(entityDetail.valueOrNull!.data.name, 'envoy-gw-dal2-01');

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.servicesPage()),
        );
        final services = await repo.fetchServices();
        expect(services.valueOrNull!.data.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.serviceItem()),
        );
        final svcDetail = await repo.fetchServiceDetail(42);
        expect(svcDetail.valueOrNull!.data.protocol, 'grpc');

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.vulnerabilitiesPage()),
        );
        final vulns = await repo.fetchVulnerabilities(severity: 'critical');
        expect(vulns.valueOrNull!.data.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.vulnerabilityItem(includeAffectedEntities: false),
          ),
        );
        final vulnDetail = await repo.fetchVulnerabilityDetail(701);
        expect(vulnDetail.valueOrNull!.data.affectedEntities, isNull);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.vulnerabilityDashboard()),
        );
        final dash = await repo.fetchVulnerabilityDashboard();
        expect(dash.valueOrNull!.data.totalVulnerabilities, 63);

        h.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(ElderFixtures.vulnerabilityCreateIssueResponse()),
        );
        final linked = await repo.createVulnerabilityIssue(
          701,
          organizationId: 3,
        );
        expect(linked.valueOrNull!.issue.id, 118);
      },
    );

    test(
      'handles documents, pages, diagrams, flows, streams, runs, and AI resources',
      () async {
        final h = _createLookupHarness();
        addTearDown(() {
          h.apiClient.close();
          h.db.close();
        });
        final repo = ElderLookupRepository(
          client: h.apiClient,
          offlineStore: h.store,
          clock: h.clock,
        );

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.documentsPage()),
        );
        final docs = await repo.fetchDocuments();
        expect(docs.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.documentItem(includeBody: true)),
        );
        final docDetail = await repo.fetchDocumentDetail('dal2-envoy-runbook');
        expect(
          docDetail.valueOrNull!.data.bodyHtml,
          contains('Recovery Steps'),
        );

        h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.pagesPage()));
        final pages = await repo.fetchPages();
        expect(pages.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.pageItem(includeBody: true)),
        );
        final pageDetail = await repo.fetchPageDetail('dal2-topology-overview');
        expect(pageDetail.valueOrNull!.data.bodyHtml, contains('dal2alpha'));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.diagramsPage()),
        );
        final diagrams = await repo.fetchDiagrams();
        expect(diagrams.valueOrNull!.items.first.preview?.shapes, hasLength(2));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.diagramDetail()),
        );
        final dgmDetail = await repo.fetchDiagramDetail(88);
        expect(dgmDetail.valueOrNull!.data.contentPreview.shapes, hasLength(2));

        h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.flowsPage()));
        final flows = await repo.fetchFlows();
        expect(flows.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowDetail()),
        );
        final flowDetail = await repo.fetchFlowDetail(9);
        expect(
          flowDetail.valueOrNull!.data.stages.first.branchName,
          'release/v4.0.X',
        );

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.streamsPage()),
        );
        final streams = await repo.fetchStreams();
        expect(streams.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.streamDetail()),
        );
        final streamDetail = await repo.fetchStreamDetail(14);
        expect(
          streamDetail.valueOrNull!.data.canvasPreview?.connectors,
          hasLength(1),
        );

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.streamExecutionsPage()),
        );
        final streamExecs = await repo.fetchStreamExecutions(streamId: 14);
        expect(streamExecs.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.runsPage()));
        final runs = await repo.fetchRuns();
        expect(runs.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.runFunctionItem(includeDetail: true)),
        );
        final runDetail = await repo.fetchRunDetail(5);
        expect(runDetail.valueOrNull!.data.latestVersion, 4);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.runExecutionsPage()),
        );
        final runExecs = await repo.fetchRunExecutions(functionId: 5);
        expect(runExecs.valueOrNull!.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.runExecutionItem()),
        );
        final runExecDetail = await repo.fetchRunExecutionDetail(
          'run-exec-a1b2c3',
        );
        expect(runExecDetail.valueOrNull!.exitCode, 0);

        h.httpClient.queueResponse(
          statusCode: 202,
          body: jsonEncode(ElderFixtures.runInvokeResponse()),
        );
        final invoked = await repo.invokeRunFunction(
          5,
          inputData: <String, Object?>{'dry_run': false},
        );
        expect(invoked.valueOrNull!.status, 'pending');

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.aiResourcesPage()),
        );
        final aiResources = await repo.fetchAiResources(status: 'allowed');
        expect(aiResources.valueOrNull!.items, hasLength(3));
      },
    );
  });

  group('elder_providers', () {
    test(
      'wires all 4 repositories through Riverpod overrides and executes requests',
      () async {
        final h = _createLookupHarness();
        final connectivity = FakeConnectivityMonitor(ConnectivityStatus.online);
        final container = ProviderContainer(
          overrides: [
            apiClientProvider.overrideWithValue(h.apiClient),
            offlineDatabaseProvider.overrideWithValue(h.db),
            connectivityMonitorProvider.overrideWithValue(connectivity),
            clockProvider.overrideWithValue(h.clock),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await connectivity.dispose();
          h.apiClient.close();
        });

        final issuesRepo = container.read(elderIssuesRepositoryProvider);
        final oncallRepo = container.read(elderOnCallRepositoryProvider);
        final approvalsRepo = container.read(elderApprovalsRepositoryProvider);
        final lookupRepo = container.read(elderLookupRepositoryProvider);

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.issuesListPage()),
        );
        final issues = await issuesRepo.fetchIssues();
        expect(issues.valueOrNull!.data.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.rotationsPage()),
        );
        final rotations = await oncallRepo.fetchRotations();
        expect(rotations.valueOrNull!.data.items, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.streamApprovalsResponse()),
        );
        final approvals = await approvalsRepo.fetchStreamApprovals();
        expect(approvals.valueOrNull!, hasLength(3));

        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.villageIdResolutionIssue()),
        );
        final resolved = await lookupRepo.resolveVillageId('vlg-inc101');
        expect(resolved.valueOrNull!.resourceId, '101');
      },
    );

    test(
      'elderSessionScopeProvider and repositories rebuild on login and logout transitions',
      () async {
        final h = _createLookupHarness();
        final connectivity = FakeConnectivityMonitor(ConnectivityStatus.online);
        final sessionStore = _InMemorySessionStore();
        final authBackend = FakeAuthBackend();
        final exp = h.clock.now().add(const Duration(hours: 1));
        final jwt = _buildScopedJwt(sub: 'user-42', tenant: 'acme', exp: exp);
        authBackend.queueLogin(
          Result.ok(
            Session(
              accessToken: jwt,
              expiresAt: exp,
              claims: JwtClaims.decode(jwt),
            ),
          ),
        );

        final container = ProviderContainer(
          overrides: [
            apiClientProvider.overrideWithValue(h.apiClient),
            offlineDatabaseProvider.overrideWithValue(h.db),
            connectivityMonitorProvider.overrideWithValue(connectivity),
            clockProvider.overrideWithValue(h.clock),
            authBackendProvider.overrideWithValue(authBackend),
            sessionStoreProvider.overrideWithValue(sessionStore),
            timerFactoryProvider.overrideWithValue((_, _) => _NoopTimer()),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await connectivity.dispose();
          h.apiClient.close();
        });

        expect(container.read(authControllerProvider), isA<Unknown>());
        expect(
          container.read(elderSessionScopeProvider),
          'https://elder.test.local|anon',
        );
        final preLoginRepo = container.read(elderIssuesRepositoryProvider);

        await container
            .read(authControllerProvider.notifier)
            .login(const LoginRequest.interactive());
        expect(container.read(authControllerProvider), isA<Authenticated>());
        expect(
          container.read(elderSessionScopeProvider),
          'https://elder.test.local|acme:user-42',
        );
        final postLoginRepo = container.read(elderIssuesRepositoryProvider);
        expect(identical(preLoginRepo, postLoginRepo), isFalse);

        await container.read(authControllerProvider.notifier).logout();
        expect(container.read(authControllerProvider), isA<Unauthenticated>());
        expect(
          container.read(elderSessionScopeProvider),
          'https://elder.test.local|anon',
        );
        final postLogoutRepo = container.read(elderIssuesRepositoryProvider);
        expect(identical(postLoginRepo, postLogoutRepo), isFalse);
      },
    );
  });
}

String _buildScopedJwt({
  required String sub,
  required String tenant,
  required DateTime exp,
}) {
  const header = 'eyJhbGciOiJIUzI1NiJ9';
  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'sub': sub,
            'tenant': tenant,
            'exp': exp.millisecondsSinceEpoch ~/ 1000,
          }),
        ),
      )
      .replaceAll('=', '');
  return '$header.$payload.sig';
}

class _InMemorySessionStore extends SessionStore {
  Session? _stored;

  @override
  Future<Session?> load() async => _stored;

  @override
  Future<void> save(Session session) async {
    _stored = session;
  }

  @override
  Future<void> clear() async {
    _stored = null;
  }
}

class _NoopTimer implements Timer {
  @override
  void cancel() {}

  @override
  bool get isActive => false;

  @override
  int get tick => 0;
}
