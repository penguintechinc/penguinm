import 'dart:convert';

import 'package:elder/features/ai/ai_module.dart';
import 'package:elder/features/ai/elder_ai_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_core/api.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_core/ui.dart';

import '../../fixtures/elder_fixtures.dart';

class _AiTestHarness {
  _AiTestHarness({
    required this.httpClient,
    required this.apiClient,
    required this.db,
    required this.clock,
  });

  final ScriptedHttpClient httpClient;
  final PenguinApiClient apiClient;
  final OfflineDatabase db;
  final FakeClock clock;
  final List<String> pushedLocations = <String>[];

  GoRouter buildRouter({String initialLocation = '/ai'}) {
    late List<RouteBase> aiRoutes;
    final probeContainer = ProviderContainer();
    addTearDown(probeContainer.dispose);
    final probe = Provider<List<RouteBase>>(
      (ref) => const AiModule().routes(ref),
    );
    aiRoutes = probeContainer.read(probe);

    Widget routeEcho(GoRouterState state) {
      final location = state.uri.toString();
      if (!pushedLocations.contains(location)) {
        pushedLocations.add(location);
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Target')),
        body: Center(child: Text('Routed: $location')),
      );
    }

    return GoRouter(
      initialLocation: initialLocation,
      routes: <RouteBase>[
        ...aiRoutes,
        GoRoute(path: '/tickets/:id', builder: (_, state) => routeEcho(state)),
        GoRoute(
          path: '/lookup/vuln/:id',
          builder: (_, state) => routeEcho(state),
        ),
        GoRoute(
          path: '/lookup/service/:id',
          builder: (_, state) => routeEcho(state),
        ),
        GoRoute(
          path: '/lookup/doc/:slug',
          builder: (_, state) => routeEcho(state),
        ),
        GoRoute(path: '/lookup', builder: (_, state) => routeEcho(state)),
        GoRoute(path: '/oncall', builder: (_, state) => routeEcho(state)),
      ],
    );
  }

  Widget buildApp(GoRouter router) {
    return ProviderScope(
      overrides: <Override>[
        apiClientProvider.overrideWithValue(apiClient),
        offlineDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(clock),
      ],
      child: MaterialApp.router(
        theme: PenguinTheme.dark(),
        routerConfig: router,
      ),
    );
  }

  void dispose() {
    apiClient.close();
    db.close();
  }
}

_AiTestHarness _createHarness() {
  final httpClient = ScriptedHttpClient(delayFn: (_) async {});
  final clock = FakeClock(DateTime.utc(2026, 11, 27, 12, 0));
  final db = OfflineDatabase.inMemory();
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
  return _AiTestHarness(
    httpClient: httpClient,
    apiClient: apiClient,
    db: db,
    clock: clock,
  );
}

const Map<String, String> _sseHeaders = <String, String>{
  'content-type': 'text/event-stream',
};

String _sseDoneBody(
  Map<String, Object?> response, {
  List<Map<String, Object?>> steps = const <Map<String, Object?>>[],
}) {
  final buffer = StringBuffer()
    ..writeln('event: status')
    ..writeln('data: {"message":"Thinking with model...","step":1}')
    ..writeln();
  for (final step in steps) {
    buffer
      ..writeln('event: step')
      ..writeln('data: ${jsonEncode(step)}')
      ..writeln();
  }
  final answer = response['answer'] as String?;
  if (answer != null && answer.isNotEmpty) {
    buffer
      ..writeln('event: token')
      ..writeln('data: ${jsonEncode(<String, Object?>{'delta': answer})}')
      ..writeln();
  }
  buffer
    ..writeln('event: done')
    ..writeln('data: ${jsonEncode(response)}')
    ..writeln();
  return buffer.toString();
}

void main() {
  group('ElderAiScreen - AI Research', () {
    testWidgets(
      'wires real HttpAiResearchClient + ScriptedHttpClient, renders presets, tool steps, and routes citations',
      (tester) async {
        final h = _createHarness();
        addTearDown(h.dispose);
        final router = h.buildRouter(initialLocation: '/ai');
        addTearDown(router.dispose);

        final responseWithExtraCitations =
            Map<String, Object?>.from(ElderFixtures.aiResearchResponse())
              ..['citations'] = <Map<String, Object?>>[
                <String, Object?>{
                  'resource_type': 'issue',
                  'id': 101,
                  'name': 'Edge gateway TLS handshake spike in dal2',
                  'url': '/issues/101',
                },
                <String, Object?>{
                  'resource_type': 'vulnerability',
                  'id': 701,
                  'name': 'CVE-2026-4123',
                  'url': '/vulnerabilities/701',
                },
                <String, Object?>{
                  'resource_type': 'document',
                  'id': 19,
                  'name': 'dal2 Envoy Ingress Recovery Runbook',
                  'url': '/documents/dal2-envoy-runbook',
                },
                <String, Object?>{
                  'resource_type': 'ai_resource',
                  'id': 1,
                  'name': 'WaddleAI Gateway',
                  'url': '/ai/resources/1',
                },
                <String, Object?>{
                  'resource_type': 'unsupported_custom_type',
                  'id': 999,
                  'name': 'Mystery Resource',
                },
              ];

        h.httpClient
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResearchConfig()))
          ..queueResponse(
            headers: _sseHeaders,
            body: _sseDoneBody(responseWithExtraCitations),
          )
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResourcesPage()));

        await tester.pumpWidget(h.buildApp(router));
        await tester.pumpAndSettle();

        expect(find.text('Elder AI'), findsOneWidget);
        expect(find.text('AI Research'), findsOneWidget);
        expect(find.text('AI Inventory'), findsOneWidget);
        expect(find.text('qwen2.5-coder:32b'), findsOneWidget);
        expect(find.text('28 tools'), findsOneWidget);
        expect(find.text('Open critical incidents'), findsOneWidget);
        expect(find.text('Who is on call right now?'), findsOneWidget);

        // Tap preset to execute real HttpAiResearchClient.researchStream().
        await tester.tap(find.text('Open critical incidents'));
        await tester.pumpAndSettle();

        expect(h.httpClient.seenRequests, hasLength(2));
        expect(
          h.httpClient.seenRequests[0].url.path,
          '/api/v1/search/ai-research/config',
        );
        final researchReq = h.httpClient.seenRequests[1];
        expect(researchReq.method, 'POST');
        expect(researchReq.url.path, '/api/v1/search/ai-research/stream');
        expect(researchReq.headers['accept'], 'text/event-stream');
        final sentBody = jsonDecode(researchReq.body) as Map<String, Object?>;
        expect(
          sentBody['query'],
          'List all open critical incidents, their assigned responders, and affected services.',
        );
        expect(sentBody['model'], 'qwen2.5-coder:32b');
        expect(sentBody['max_steps'], 8);

        expect(
          find.textContaining(
            'Service envoy-edge-proxy is currently experiencing',
          ),
          findsOneWidget,
        );
        expect(find.text('Tool steps (3)'), findsOneWidget);

        // Expand tool steps and verify details.
        await tester.ensureVisible(find.text('Tool steps (3)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tool steps (3)'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('search_issues'));
        await tester.pumpAndSettle();
        expect(find.text('search_issues'), findsOneWidget);
        expect(find.text('/api/v1/search/issues'), findsOneWidget);
        expect(find.text('Found 1 critical incident (#101).'), findsOneWidget);

        // Tap issue citation -> pushes /tickets/101.
        await tester.ensureVisible(
          find.text('Edge gateway TLS handshake spike in dal2'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edge gateway TLS handshake spike in dal2'));
        await tester.pumpAndSettle();
        expect(find.text('Routed: /tickets/101'), findsOneWidget);

        // Pop back and tap vulnerability citation -> pushes /lookup/vuln/701.
        router.pop();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('CVE-2026-4123'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('CVE-2026-4123'));
        await tester.pumpAndSettle();
        expect(find.text('Routed: /lookup/vuln/701'), findsOneWidget);

        // Pop back and tap document citation -> pushes /lookup/doc/dal2-envoy-runbook.
        router.pop();
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.text('dal2 Envoy Ingress Recovery Runbook'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('dal2 Envoy Ingress Recovery Runbook'));
        await tester.pumpAndSettle();
        expect(
          find.text('Routed: /lookup/doc/dal2-envoy-runbook'),
          findsOneWidget,
        );

        // Pop back and tap unknown citation -> shows SnackBar instead of crashing.
        router.pop();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Mystery Resource'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mystery Resource'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Unsupported citation type "unsupported_custom_type"',
          ),
          findsOneWidget,
        );

        // Tap ai_resource citation -> switches to Inventory tab and loads /api/v1/ai/resources.
        await tester.ensureVisible(find.text('WaddleAI Gateway'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('WaddleAI Gateway'));
        await tester.pumpAndSettle();

        expect(h.httpClient.seenRequests, hasLength(3));
        expect(h.httpClient.seenRequests[2].url.path, '/api/v1/ai/resources');
        expect(find.text('WaddleAI Gateway'), findsOneWidget);
        expect(find.text('Elder MCP Server'), findsOneWidget);
      },
    );

    testWidgets('auto-submits prefilled ?q= parameter on initial load', (
      tester,
    ) async {
      final h = _createHarness();
      addTearDown(h.dispose);
      final router = h.buildRouter(
        initialLocation: '/ai?q=Who+is+on+call+for+envoy',
      );
      addTearDown(router.dispose);

      h.httpClient
        ..queueResponse(body: jsonEncode(ElderFixtures.aiResearchConfig()))
        ..queueResponse(
          headers: _sseHeaders,
          body: _sseDoneBody(ElderFixtures.aiResearchResponse()),
        );

      await tester.pumpWidget(h.buildApp(router));
      await tester.pumpAndSettle();

      expect(h.httpClient.seenRequests, hasLength(2));
      final researchBody =
          jsonDecode(h.httpClient.seenRequests[1].body) as Map<String, Object?>;
      expect(researchBody['query'], 'Who is on call for envoy');
      expect(
        find.textContaining('Alex Rivera is primary on-call.'),
        findsOneWidget,
      );
      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(find.text('Who is on call for envoy'), findsOneWidget);
    });

    testWidgets(
      'switches tabs via SegmentedButton between AI Research and AI Inventory',
      (tester) async {
        final h = _createHarness();
        addTearDown(h.dispose);
        final router = h.buildRouter(initialLocation: '/ai');
        addTearDown(router.dispose);

        h.httpClient
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResearchConfig()))
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResourcesPage()));

        await tester.pumpWidget(h.buildApp(router));
        await tester.pumpAndSettle();

        expect(
          find.text('Ask a question to start researching'),
          findsOneWidget,
        );

        // Switch to AI Inventory via SegmentedButton.
        await tester.tap(find.text('AI Inventory'));
        await tester.pumpAndSettle();
        expect(find.text('WaddleAI Gateway'), findsOneWidget);

        // Switch back to AI Research via SegmentedButton (preserves mounted state without re-fetching config).
        await tester.tap(find.text('AI Research'));
        await tester.pumpAndSettle();
        expect(
          find.text('Ask a question to start researching'),
          findsOneWidget,
        );
        expect(h.httpClient.seenRequests, hasLength(2));
      },
    );

    testWidgets(
      'displays Ollama unavailable fail-loud banner for both config flag and 503 error envelope',
      (tester) async {
        final h = _createHarness();
        addTearDown(h.dispose);
        final router = h.buildRouter(initialLocation: '/ai');
        addTearDown(router.dispose);

        h.httpClient
          ..queueResponse(
            body: jsonEncode(const <String, Object?>{
              'default_model': 'qwen2.5-coder:32b',
              'available_models': <String>[],
              'ollama_reachable': false,
              'ollama_error': 'Ollama daemon unreachable on 11434',
            }),
          )
          ..queueResponse(
            statusCode: 503,
            body: jsonEncode(const <String, Object?>{
              'error': 'OLLAMA_UNAVAILABLE',
              'message': 'Inference backend down for maintenance',
            }),
          )
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResearchConfig()));

        await tester.pumpWidget(h.buildApp(router));
        await tester.pumpAndSettle();

        expect(find.text('Ollama daemon unreachable on 11434'), findsOneWidget);
        final disabledSend = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.send),
        );
        expect(disabledSend.onPressed, isNull);

        // Retry -> hits 503 OLLAMA_UNAVAILABLE envelope -> loud error banner updates.
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(
          find.text('Inference backend down for maintenance'),
          findsOneWidget,
        );

        // Second Retry -> succeeds and enables send.
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(
          find.text('Inference backend down for maintenance'),
          findsNothing,
        );
        expect(find.text('qwen2.5-coder:32b'), findsOneWidget);
      },
    );

    testWidgets(
      'handles non-GoRouter fallback loudly when tapping non-inventory citation',
      (tester) async {
        final h = _createHarness();
        addTearDown(h.dispose);

        h.httpClient
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResearchConfig()))
          ..queueResponse(
            headers: _sseHeaders,
            body: _sseDoneBody(ElderFixtures.aiResearchResponse()),
          );

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              apiClientProvider.overrideWithValue(h.apiClient),
              offlineDatabaseProvider.overrideWithValue(h.db),
              clockProvider.overrideWithValue(h.clock),
            ],
            child: MaterialApp(
              theme: PenguinTheme.dark(),
              home: const ElderAiScreen(initialQuery: 'Check envoy'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.text('Edge gateway TLS handshake spike in dal2'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edge gateway TLS handshake spike in dal2'));
        await tester.pumpAndSettle();

        expect(
          find.text('Navigation unavailable for /tickets/101.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'falls back cleanly to /api/v1/search/ai-research when /stream returns 404',
      (tester) async {
        final h = _createHarness();
        addTearDown(h.dispose);
        final router = h.buildRouter(initialLocation: '/ai');
        addTearDown(router.dispose);

        h.httpClient
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResearchConfig()))
          ..queueResponse(statusCode: 404, body: '{"error":"Not found"}')
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResearchResponse()));

        await tester.pumpWidget(h.buildApp(router));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open critical incidents'));
        await tester.pumpAndSettle();

        expect(
          h.httpClient.seenRequests.map((r) => r.url.path).toList(),
          <String>[
            '/api/v1/search/ai-research/config',
            '/api/v1/search/ai-research/stream',
            '/api/v1/search/ai-research',
          ],
        );
        expect(
          find.textContaining(
            'Service envoy-edge-proxy is currently experiencing',
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('ElderAiScreen - AI Inventory', () {
    testWidgets(
      'renders cards, status badges, metadata, search, resource_type filter chips, and pagination',
      (tester) async {
        final h = _createHarness();
        addTearDown(h.dispose);
        final router = h.buildRouter(initialLocation: '/ai?tab=inventory');
        addTearDown(router.dispose);

        final page1 = Map<String, Object?>.from(ElderFixtures.aiResourcesPage())
          ..['pages'] = 2;
        final page2 = <String, Object?>{
          'items': <Map<String, Object?>>[
            <String, Object?>{
              'id': 4,
              'name': 'Pending Code Mode Sandbox',
              'description': 'Awaiting security review.',
              'resource_type': 'code_mode_server',
              'provider': 'internal',
              'model_name': 'coder-exec-v2',
              'status': 'pending_review',
              'agreement_level': 'team',
              'budget_monthly': 49.5,
            },
            <String, Object?>{
              'id': 5,
              'name': 'Restricted UTCP Bridge',
              'resource_type': 'utcp_server',
              'provider': 'partner-api',
              'status': 'restricted',
              'agreement_level': 'enterprise',
              'budget_monthly': 125.0,
            },
          ],
          'total': 5,
          'page': 2,
          'per_page': 50,
          'pages': 2,
        };
        final filteredByGateway = <String, Object?>{
          'items': <Map<String, Object?>>[
            (ElderFixtures.aiResourcesPage()['items'] as List<Object?>).first
                as Map<String, Object?>,
          ],
          'total': 1,
          'page': 1,
          'per_page': 50,
          'pages': 1,
        };
        final emptySearch = <String, Object?>{
          'items': <Map<String, Object?>>[],
          'total': 0,
          'page': 1,
          'per_page': 50,
          'pages': 1,
        };

        h.httpClient
          ..queueResponse(body: jsonEncode(page1))
          ..queueResponse(body: jsonEncode(page2))
          ..queueResponse(body: jsonEncode(filteredByGateway))
          ..queueResponse(body: jsonEncode(filteredByGateway))
          ..queueResponse(body: jsonEncode(emptySearch))
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResourcesPage()));

        await tester.pumpWidget(h.buildApp(router));
        await tester.pumpAndSettle();

        // Page 1 cards & required metadata fields.
        expect(find.text('WaddleAI Gateway'), findsOneWidget);
        expect(find.text('Elder MCP Server'), findsOneWidget);
        expect(find.text('Public Unvetted Endpoint'), findsOneWidget);
        expect(find.text('Allowed'), findsNWidgets(2));
        expect(find.text('Not allowed'), findsOneWidget);
        expect(find.text('Model: qwen2.5-coder:32b'), findsOneWidget);
        expect(find.text('Provider: penguintech'), findsNWidgets(2));
        expect(find.text('Agreement: enterprise'), findsOneWidget);
        expect(find.text('Budget: \$2,500/mo'), findsOneWidget);
        expect(find.text('Budget: \$500/mo'), findsOneWidget);
        expect(find.text('Budget: \$0/mo'), findsOneWidget);

        // Load page 2 via Load more.
        final inventoryList = find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('Load more'),
          200,
          scrollable: inventoryList,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Load more'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Restricted UTCP Bridge'),
          200,
          scrollable: inventoryList,
        );
        await tester.pumpAndSettle();
        expect(find.text('Pending Code Mode Sandbox'), findsOneWidget);
        expect(find.text('Pending review'), findsOneWidget);
        expect(find.text('Budget: \$49.50/mo'), findsOneWidget);
        expect(find.text('Restricted UTCP Bridge'), findsOneWidget);
        expect(find.text('Restricted'), findsOneWidget);

        // Verify all 5 resource_type filter chips are rendered.
        expect(
          find.byKey(const ValueKey<String>('ai-type-chip-llm')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('ai-type-chip-ai_gateway')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('ai-type-chip-mcp_server')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('ai-type-chip-code_mode_server')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('ai-type-chip-utcp_server')),
          findsOneWidget,
        );

        // Filter by ai_gateway.
        await tester.tap(
          find.byKey(const ValueKey<String>('ai-type-chip-ai_gateway')),
        );
        await tester.pumpAndSettle();

        expect(
          h.httpClient.seenRequests[2].url.queryParameters['resource_type'],
          'ai_gateway',
        );
        expect(find.text('WaddleAI Gateway'), findsOneWidget);
        expect(find.text('Elder MCP Server'), findsNothing);

        // Search while filtered.
        await tester.enterText(find.byType(TextField), 'WaddleAI');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        final searchReq = h.httpClient.seenRequests[3];
        expect(searchReq.url.queryParameters['search'], 'WaddleAI');
        expect(searchReq.url.queryParameters['resource_type'], 'ai_gateway');

        // Tap All chip to reset resource_type filter while keeping search -> empty state.
        await tester.tap(find.text('All'));
        await tester.pumpAndSettle();
        expect(
          find.text('No AI resources match your filters.'),
          findsOneWidget,
        );

        // Clear search button -> reloads full list.
        await tester.tap(find.byIcon(Icons.clear));
        await tester.pumpAndSettle();
        expect(find.text('WaddleAI Gateway'), findsOneWidget);
        expect(find.text('Elder MCP Server'), findsOneWidget);
      },
    );

    testWidgets(
      'falls back to SqliteOfflineStore with StaleDataChip on NetworkFailure and supports offline filtering',
      (tester) async {
        final h = _createHarness();
        addTearDown(h.dispose);
        final router = h.buildRouter(initialLocation: '/ai?tab=inventory');
        addTearDown(router.dispose);

        h.httpClient
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResourcesPage()))
          ..queueError(http.ClientException('Network unreachable'))
          ..queueError(http.ClientException('Network unreachable'))
          ..queueError(http.ClientException('Network unreachable'))
          ..queueError(http.ClientException('Network unreachable'))
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResourcesPage()));

        await tester.pumpWidget(h.buildApp(router));
        await tester.pumpAndSettle();

        expect(find.byType(StaleDataChip), findsNothing);
        expect(find.text('WaddleAI Gateway'), findsOneWidget);

        // Advance FakeClock by 15 minutes and cut network -> offline cache + StaleDataChip.
        h.clock.advance(const Duration(minutes: 15));
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pumpAndSettle();

        expect(find.byType(StaleDataChip), findsOneWidget);
        expect(find.text('Last synced 15m ago'), findsOneWidget);
        expect(find.text('Showing cached AI inventory'), findsOneWidget);
        expect(find.text('WaddleAI Gateway'), findsOneWidget);
        expect(find.text('Elder MCP Server'), findsOneWidget);

        // Filter by mcp_server while still offline -> local fallback filters cached items.
        await tester.tap(
          find.byKey(const ValueKey<String>('ai-type-chip-mcp_server')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(StaleDataChip), findsOneWidget);
        expect(find.text('Elder MCP Server'), findsOneWidget);
        expect(find.text('WaddleAI Gateway'), findsNothing);

        // Search while offline -> local search fallback matches provider/name/model.
        await tester.tap(find.text('All'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'unvetted');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.byType(StaleDataChip), findsOneWidget);
        expect(find.text('Public Unvetted Endpoint'), findsOneWidget);
        expect(find.text('WaddleAI Gateway'), findsNothing);

        // Restore network and clear search -> StaleDataChip disappears.
        await tester.tap(find.byIcon(Icons.clear));
        await tester.pumpAndSettle();
        expect(find.byType(StaleDataChip), findsNothing);
      },
    );

    testWidgets(
      'fails loudly with ErrorView on uncached network failure and non-network server error',
      (tester) async {
        final h = _createHarness();
        addTearDown(h.dispose);
        final router = h.buildRouter(initialLocation: '/ai?tab=inventory');
        addTearDown(router.dispose);

        h.httpClient
          ..queueError(http.ClientException('No connection'))
          ..queueResponse(body: jsonEncode(ElderFixtures.aiResourcesPage()))
          ..queueResponse(
            statusCode: 500,
            body: jsonEncode(const <String, Object?>{'error': 'DB down'}),
          );

        await tester.pumpWidget(h.buildApp(router));
        await tester.pumpAndSettle();

        // Uncached NetworkFailure -> loud ErrorView.
        expect(find.byType(ErrorView), findsOneWidget);
        expect(
          find.text('Network error. Check your connection and try again.'),
          findsOneWidget,
        );

        // Retry -> succeeds and populates cache.
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('WaddleAI Gateway'), findsOneWidget);

        // 500 ServerFailure does NOT silently serve stale cache -> fails loudly.
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pumpAndSettle();
        expect(find.byType(ErrorView), findsOneWidget);
        expect(find.byType(StaleDataChip), findsNothing);
        expect(
          find.text('Server error. Please try again later.'),
          findsOneWidget,
        );
      },
    );
  });
}
