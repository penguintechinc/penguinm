import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_ai/penguin_ai.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_testing/penguin_testing.dart';

AppConfig _testConfig() => AppConfig(
  productKey: 'elder',
  appVersion: '0.1.0',
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('https://elder.example.test'),
  licenseServerUrl: 'https://license.penguintech.io',
);

PenguinApiClient _buildApi(
  ScriptedHttpClient httpClient, {
  FakeTokenProvider? tokens,
  Duration timeout = const Duration(seconds: 15),
  RetryPolicy retry = const RetryPolicy(maxAttempts: 1),
}) {
  return PenguinApiClient(
    config: _testConfig(),
    tokens: tokens ?? FakeTokenProvider(initialToken: 'tok-valid'),
    inner: httpClient,
    timeout: timeout,
    retry: retry,
  );
}

void main() {
  group('HttpAiResearchClient defaults', () {
    test('uses documented default paths and timeouts', () {
      final api = _buildApi(ScriptedHttpClient());
      addTearDown(api.close);

      final client = HttpAiResearchClient(api: api);
      expect(client.configPath, '/api/v1/search/ai-research/config');
      expect(client.researchPath, '/api/v1/search/ai-research');
      expect(client.streamPath, '/api/v1/search/ai-research/stream');
      expect(client.timeout, const Duration(seconds: 120));
      expect(client.streamConnectTimeout, const Duration(seconds: 30));
      expect(client.streamIdleTimeout, const Duration(seconds: 60));
    });
  });

  group('HttpAiResearchClient.fetchConfig', () {
    test('fetches and decodes config from configured path', () async {
      final httpClient = ScriptedHttpClient()
        ..queueResponse(
          body: jsonEncode(const <String, Object?>{
            'default_model': 'llama3.2',
            'available_models': <Object?>['llama3.2', 'qwen2.5'],
            'mcp_tool_count': 18,
            'enabled_modules': <Object?>['devices', 'incidents'],
            'max_steps': 6,
            'ollama_reachable': true,
          }),
        );
      final api = _buildApi(httpClient);
      addTearDown(api.close);
      final client = HttpAiResearchClient(
        api: api,
        configPath: '/custom/ai/config',
      );

      final result = await client.fetchConfig();

      expect(result.isOk, isTrue);
      final config = result.valueOrNull!;
      expect(config.defaultModel, 'llama3.2');
      expect(config.availableModels, const <String>['llama3.2', 'qwen2.5']);
      expect(config.mcpToolCount, 18);
      expect(config.enabledModules, const <String>['devices', 'incidents']);
      expect(config.maxSteps, 6);
      expect(config.ollamaReachable, isTrue);

      final req = httpClient.seenRequests.single;
      expect(req.method, 'GET');
      expect(req.url.path, '/custom/ai/config');
      expect(req.headers['authorization'], 'Bearer tok-valid');
    });

    test('maps non-object JSON payload to UnknownFailure', () async {
      final httpClient = ScriptedHttpClient()..queueResponse(body: '[1, 2, 3]');
      final api = _buildApi(httpClient);
      addTearDown(api.close);
      final client = HttpAiResearchClient(api: api);

      final result = await client.fetchConfig();

      expect(result.isOk, isFalse);
      result.fold(
        (_) => fail('expected failure'),
        (failure) => expect(failure, isA<UnknownFailure>()),
      );
    });
  });

  group('HttpAiResearchClient.research', () {
    test(
      'posts query, model, history (skipping empty errored turns), and maxSteps',
      () async {
        final httpClient = ScriptedHttpClient()
          ..queueResponse(
            body: jsonEncode(const <String, Object?>{
              'answer': 'web-01 is offline.',
              'model': 'qwen2.5',
              'tool_count': 18,
              'enabled_modules': <Object?>['devices'],
              'steps': <Object?>[
                <String, Object?>{
                  'step': 1,
                  'tool': 'list_devices',
                  'endpoint': '/api/v1/devices',
                  'arguments': <String, Object?>{'status': 'offline'},
                  'status': 'ok',
                  'result_preview': '1 host offline',
                },
              ],
              'citations': <Object?>[
                <String, Object?>{
                  'resource_type': 'device',
                  'id': 42,
                  'name': 'web-01',
                  'url': '/devices/42',
                },
              ],
            }),
          );
        final api = _buildApi(httpClient);
        addTearDown(api.close);
        final client = HttpAiResearchClient(
          api: api,
          researchPath: '/custom/ai/research',
        );

        final result = await client.research(
          query: '  Which hosts are offline?  ',
          model: 'qwen2.5',
          maxSteps: 4,
          history: const <AiChatMessage>[
            AiChatMessage(role: AiChatMessage.roleUser, content: 'Hi'),
            AiChatMessage(
              role: AiChatMessage.roleAssistant,
              content: '',
              errorMessage: 'Previous failure',
            ),
            AiChatMessage(
              role: AiChatMessage.roleAssistant,
              content: 'Hello, how can I help?',
            ),
          ],
        );

        expect(result.isOk, isTrue);
        final response = result.valueOrNull!;
        expect(response.answer, 'web-01 is offline.');
        expect(response.model, 'qwen2.5');
        expect(response.steps.single.tool, 'list_devices');
        expect(response.citations.single.id, '42');

        final req = httpClient.seenRequests.single;
        expect(req.method, 'POST');
        expect(req.url.path, '/custom/ai/research');
        final sentBody = jsonDecode(req.body) as Map<String, Object?>;
        expect(sentBody['query'], 'Which hosts are offline?');
        expect(sentBody['model'], 'qwen2.5');
        expect(sentBody['max_steps'], 4);
        expect(
          sentBody['history'],
          equals(const <Map<String, Object?>>[
            <String, Object?>{'role': 'user', 'content': 'Hi'},
            <String, Object?>{
              'role': 'assistant',
              'content': 'Hello, how can I help?',
            },
          ]),
        );
      },
    );

    test(
      'rejects blank query and non-positive maxSteps without HTTP calls',
      () async {
        final httpClient = ScriptedHttpClient();
        final api = _buildApi(httpClient);
        addTearDown(api.close);
        final client = HttpAiResearchClient(api: api);

        final blankResult = await client.research(query: '   ');
        final badStepsResult = await client.research(
          query: 'Check alerts',
          maxSteps: 0,
        );

        blankResult.fold((_) => fail('expected validation failure'), (failure) {
          expect(failure, isA<AiInvalidRequestFailure>());
          expect((failure as ValidationFailure).field, 'query');
        });
        badStepsResult.fold((_) => fail('expected validation failure'), (
          failure,
        ) {
          expect(failure, isA<AiInvalidRequestFailure>());
          expect((failure as ValidationFailure).field, 'max_steps');
        });
        expect(httpClient.seenRequests, isEmpty);
      },
    );

    test(
      'enforces configured timeout and overrides short client default',
      () async {
        // Case 1: stalled response exceeds HttpAiResearchClient timeout -> NetworkFailure.
        final hangingHttp = ScriptedHttpClient(
          delayFn: (_) => Completer<void>().future,
        )..queueResponse(body: '{}', delay: const Duration(seconds: 1));
        final hangingApi = _buildApi(
          hangingHttp,
          timeout: const Duration(seconds: 30),
        );
        addTearDown(hangingApi.close);
        final fastTimeoutClient = HttpAiResearchClient(
          api: hangingApi,
          timeout: const Duration(milliseconds: 20),
        );

        final timedOut = await fastTimeoutClient.research(query: 'hang');
        expect(timedOut.isOk, isFalse);
        timedOut.fold((_) => fail('expected timeout'), (failure) {
          expect(failure, isA<NetworkFailure>());
          expect((failure as NetworkFailure).cause, isA<TimeoutException>());
        });

        // Case 2: PenguinApiClient has short 10ms default, while HttpAiResearchClient
        // uses its 120s default so a 35ms response still succeeds.
        final delayedHttp = ScriptedHttpClient()
          ..queueResponse(
            body: jsonEncode(const <String, Object?>{'answer': 'Completed'}),
            delay: const Duration(milliseconds: 35),
          );
        final shortDefaultApi = _buildApi(
          delayedHttp,
          timeout: const Duration(milliseconds: 10),
        );
        addTearDown(shortDefaultApi.close);
        final longTimeoutClient = HttpAiResearchClient(api: shortDefaultApi);

        final okResult = await longTimeoutClient.research(query: 'slow llm');
        expect(okResult.isOk, isTrue);
        expect(okResult.valueOrNull?.answer, 'Completed');
      },
    );

    test('retries 401 via AuthClient token refresh and replay', () async {
      final httpClient = ScriptedHttpClient()
        ..queueResponse(statusCode: 401, body: '{}')
        ..queueResponse(
          body: jsonEncode(const <String, Object?>{
            'answer': 'Recovered after refresh',
          }),
        );
      final tokens = FakeTokenProvider(initialToken: 'expired');
      final api = _buildApi(httpClient, tokens: tokens);
      addTearDown(api.close);
      final client = HttpAiResearchClient(api: api);

      final result = await client.research(query: 'status');

      expect(result.isOk, isTrue);
      expect(result.valueOrNull?.answer, 'Recovered after refresh');
      expect(tokens.refreshCallCount, 1);
      expect(httpClient.seenRequests, hasLength(2));
    });
  });

  group('Elder error envelope mapping', () {
    test('maps every documented Elder error code to a typed Failure', () async {
      final cases =
          <({int status, String code, String message, Matcher matcher})>[
            (
              status: 503,
              code: 'OLLAMA_UNAVAILABLE',
              message: 'Ollama unreachable at 11434',
              matcher: isA<OllamaUnavailableFailure>(),
            ),
            (
              status: 503,
              code: 'MCP_UNAVAILABLE',
              message: 'MCP sidecar offline',
              matcher: isA<McpUnavailableFailure>(),
            ),
            (
              status: 429,
              code: 'RATE_LIMITED',
              message: 'Rate limit exceeded; retry in 30s',
              matcher: isA<AiRateLimitedFailure>(),
            ),
            (
              status: 429,
              code: 'TOO_MANY_CONCURRENT',
              message: 'Max concurrent runs reached',
              matcher: isA<AiTooManyConcurrentFailure>(),
            ),
            (
              status: 403,
              code: 'FORBIDDEN',
              message: 'Missing search:ai scope',
              matcher: isA<AiForbiddenFailure>(),
            ),
            (
              status: 403,
              code: 'TENANT_REQUIRED',
              message: 'X-Tenant-Id header required',
              matcher: isA<AiTenantRequiredFailure>(),
            ),
            (
              status: 400,
              code: 'INVALID_REQUEST',
              message: 'Query exceeds maximum length',
              matcher: isA<AiInvalidRequestFailure>(),
            ),
          ];

      for (final testCase in cases) {
        final httpClient = ScriptedHttpClient()
          ..queueResponse(
            statusCode: testCase.status,
            body: jsonEncode(<String, Object?>{
              'error': testCase.code,
              'message': testCase.message,
            }),
          );
        final api = _buildApi(httpClient);
        addTearDown(api.close);
        final client = HttpAiResearchClient(api: api);

        final result = await client.research(query: 'Check cluster');
        expect(result.isOk, isFalse, reason: testCase.code);
        result.fold((_) => fail('expected failure for ${testCase.code}'), (
          failure,
        ) {
          expect(failure, testCase.matcher, reason: testCase.code);
          expect(failure.message, testCase.message, reason: testCase.code);
          expect((failure as AiErrorCoded).errorCode, testCase.code);
        });
      }
    });

    test(
      'handles unrecognized codes, 200 error envelopes, and non-JSON fallbacks',
      () async {
        final httpClient = ScriptedHttpClient()
          ..queueResponse(
            statusCode: 403,
            body: jsonEncode(const <String, Object?>{
              'error': 'CUSTOM_AUTH_DENIED',
              'message': 'Policy denied',
            }),
          )
          ..queueResponse(
            statusCode: 500,
            body: jsonEncode(const <String, Object?>{
              'error': 'UPSTREAM_PANIC',
            }),
          )
          ..queueResponse(
            statusCode: 200,
            body: jsonEncode(const <String, Object?>{
              'error': 'OLLAMA_UNAVAILABLE',
              'message': 'Model runner offline',
            }),
          )
          ..queueResponse(statusCode: 502, body: 'Bad Gateway');

        final api = _buildApi(httpClient);
        addTearDown(api.close);
        final client = HttpAiResearchClient(api: api);

        final unknownAuth = await client.research(query: 'a');
        unknownAuth.fold((_) => fail('expected failure'), (failure) {
          expect(failure, isA<AiAuthErrorFailure>());
          expect(
            (failure as AiAuthErrorFailure).errorCode,
            'CUSTOM_AUTH_DENIED',
          );
          expect(failure.statusCode, 403);
        });

        final unknownServer = await client.research(query: 'b');
        unknownServer.fold((_) => fail('expected failure'), (failure) {
          expect(failure, isA<AiServerErrorFailure>());
          expect((failure as AiServerErrorFailure).errorCode, 'UPSTREAM_PANIC');
          expect(failure.message, 'UPSTREAM_PANIC');
        });

        final okEnvelopeErr = await client.research(query: 'c');
        okEnvelopeErr.fold((_) => fail('expected failure'), (failure) {
          expect(failure, isA<OllamaUnavailableFailure>());
          expect(failure.message, 'Model runner offline');
        });

        final plainTextErr = await client.research(query: 'd');
        plainTextErr.fold((_) => fail('expected failure'), (failure) {
          expect(failure, isA<ServerFailure>());
          expect((failure as ServerFailure).statusCode, 502);
        });

        final authNoCode = HttpAiResearchClient.parseErrorResponse(
          403,
          const <String, Object?>{'error': ' ', 'message': 'Denied'},
        );
        expect(authNoCode, isA<AuthFailure>());
        expect(authNoCode?.message, 'Denied');

        final serverNoCode = HttpAiResearchClient.parseErrorResponse(
          500,
          const <String, Object?>{'message': 'Crash'},
        );
        expect(serverNoCode, isA<ServerFailure>());
        expect(serverNoCode?.message, 'Crash');

        final invalidWithField = HttpAiResearchClient.parseErrorResponse(
          400,
          const <String, Object?>{
            'error': 'INVALID_REQUEST',
            'field': 'max_steps',
            'message': 'Too many steps',
          },
        );
        expect(invalidWithField, isA<AiInvalidRequestFailure>());
        expect(
          (invalidWithField as AiInvalidRequestFailure).field,
          'max_steps',
        );
      },
    );
  });

  group('HttpAiResearchClient.researchStream', () {
    test(
      'streams status, step, token, and done frames while skipping ping frames',
      () async {
        final sseBody = <String>[
          'event: status\ndata: {"message":"Connecting to Elder MCP...","step":0}\n\n',
          'event: ping\ndata: {"ts":1732820000.1}\n\n',
          'event: status\ndata: {"message":"Running tool list_issues...","step":1}\n\n',
          'event: step\ndata: {"step":1,"tool":"list_issues","endpoint":"/api/v1/issues","arguments":{"status":"open"},"status":"ok","result_preview":"2 open"}\n\n',
          'event: token\ndata: {"delta":"Found 2 "}\n\n',
          'event: token\ndata: {"delta":"open issues."}\n\n',
          'event: done\ndata: ${jsonEncode(const <String, Object?>{
            'answer': 'Found 2 open issues.',
            'model': 'gemma4:e2b',
            'tool_count': 91,
            'enabled_modules': <Object?>['issues'],
            'steps': <Object?>[
              <String, Object?>{
                'step': 1,
                'tool': 'list_issues',
                'endpoint': '/api/v1/issues',
                'arguments': <String, Object?>{'status': 'open'},
                'status': 'ok',
                'result_preview': '2 open',
              },
            ],
            'citations': <Object?>[
              <String, Object?>{'resource_type': 'issue', 'id': 12, 'name': 'Envoy 503'},
            ],
          })}\n\n',
        ].join();

        final httpClient = ScriptedHttpClient()
          ..queueResponse(
            headers: const <String, String>{
              'content-type': 'text/event-stream',
            },
            body: sseBody,
          );
        final api = _buildApi(httpClient);
        addTearDown(api.close);
        final client = HttpAiResearchClient(api: api);

        final events = await client
            .researchStream(
              query: '  open issues?  ',
              model: 'gemma4:e2b',
              maxSteps: 6,
              history: const <AiChatMessage>[
                AiChatMessage(role: AiChatMessage.roleUser, content: 'Hi'),
                AiChatMessage(
                  role: AiChatMessage.roleAssistant,
                  content: '',
                  errorMessage: 'ignored error turn',
                ),
                AiChatMessage(
                  role: AiChatMessage.roleAssistant,
                  content: 'Hello',
                ),
              ],
            )
            .toList();

        final req = httpClient.seenRequests.single;
        expect(req.method, 'POST');
        expect(req.url.path, '/api/v1/search/ai-research/stream');
        expect(req.headers['accept'], 'text/event-stream');
        expect(req.headers['authorization'], 'Bearer tok-valid');
        final payload = jsonDecode(req.body) as Map<String, Object?>;
        expect(payload['query'], 'open issues?');
        expect(payload['model'], 'gemma4:e2b');
        expect(payload['max_steps'], 6);
        expect(payload['history'], hasLength(2));

        expect(events, hasLength(6));
        expect(
          events[0],
          const AiResearchStatusEvent(
            message: 'Connecting to Elder MCP...',
            step: 0,
          ),
        );
        expect(
          events[1],
          const AiResearchStatusEvent(
            message: 'Running tool list_issues...',
            step: 1,
          ),
        );
        expect(events[2], isA<AiResearchStepEvent>());
        expect((events[2] as AiResearchStepEvent).step.tool, 'list_issues');
        expect(events[3], const AiResearchTokenEvent('Found 2 '));
        expect(events[4], const AiResearchTokenEvent('open issues.'));
        expect(events[5], isA<AiResearchDoneEvent>());
        final done = (events[5] as AiResearchDoneEvent).response;
        expect(done.answer, 'Found 2 open issues.');
        expect(done.toolCount, 91);
        expect(done.citations.single.id, '12');
      },
    );

    test(
      'falls back to blocking endpoint on 404 or 405 and propagates fallback outcome',
      () async {
        final httpClient = ScriptedHttpClient()
          ..queueResponse(statusCode: 404, body: '{"error":"Not found"}')
          ..queueResponse(
            body: jsonEncode(const <String, Object?>{
              'answer': 'Fallback answer from blocking endpoint',
              'model': 'gemma4:e2b',
            }),
          )
          ..queueResponse(statusCode: 405, body: 'Method Not Allowed')
          ..queueResponse(
            statusCode: 503,
            body: jsonEncode(const <String, Object?>{
              'error': 'OLLAMA_UNAVAILABLE',
              'message': 'Ollama timed out on fallback',
            }),
          );
        final api = _buildApi(httpClient);
        addTearDown(api.close);
        final client = HttpAiResearchClient(api: api);

        final okEvents = await client
            .researchStream(query: 'open issues?')
            .toList();
        expect(okEvents, hasLength(1));
        expect(okEvents.single, isA<AiResearchDoneEvent>());
        expect(
          (okEvents.single as AiResearchDoneEvent).response.answer,
          'Fallback answer from blocking endpoint',
        );
        expect(
          httpClient.seenRequests.map((r) => r.url.path).toList(),
          <String>[
            '/api/v1/search/ai-research/stream',
            '/api/v1/search/ai-research',
          ],
        );

        final errEvents = await client.researchStream(query: 'retry').toList();
        expect(errEvents, hasLength(1));
        expect(errEvents.single, isA<AiResearchErrorEvent>());
        final failure = (errEvents.single as AiResearchErrorEvent).failure;
        expect(failure, isA<OllamaUnavailableFailure>());
        expect(failure.message, 'Ollama timed out on fallback');
      },
    );

    test(
      'fails loudly without fallback on 401, 403, 429, 503, and validation errors',
      () async {
        final httpClient = ScriptedHttpClient()
          ..queueResponse(statusCode: 401, body: '{}')
          ..queueResponse(
            statusCode: 403,
            body: jsonEncode(const <String, Object?>{
              'error': 'FORBIDDEN',
              'message': 'Missing ai:read',
            }),
          )
          ..queueResponse(
            statusCode: 429,
            body: jsonEncode(const <String, Object?>{
              'error': 'RATE_LIMITED',
              'message': 'Too many requests',
            }),
          )
          ..queueResponse(
            statusCode: 503,
            body: jsonEncode(const <String, Object?>{
              'error': 'OLLAMA_UNAVAILABLE',
              'message': 'Ollama down',
            }),
          );
        final tokens = FakeTokenProvider(
          initialToken: 'bad',
          refreshSucceeds: false,
        );
        final api = _buildApi(httpClient, tokens: tokens);
        addTearDown(api.close);
        final client = HttpAiResearchClient(api: api);

        final blank = await client.researchStream(query: '   ').toList();
        expect(
          (blank.single as AiResearchErrorEvent).failure,
          isA<AiInvalidRequestFailure>(),
        );
        final badSteps = await client
            .researchStream(query: 'ok', maxSteps: -1)
            .toList();
        expect(
          (badSteps.single as AiResearchErrorEvent).failure,
          isA<AiInvalidRequestFailure>(),
        );
        expect(httpClient.seenRequests, isEmpty);

        // 401 with failing refresh -> AuthFailure, no fallback.
        final authEvents = await client.researchStream(query: 'q1').toList();
        expect(
          (authEvents.single as AiResearchErrorEvent).failure,
          isA<AuthFailure>(),
        );

        // 403 -> AiForbiddenFailure, no fallback.
        final forbiddenEvents = await client
            .researchStream(query: 'q2')
            .toList();
        expect(
          (forbiddenEvents.single as AiResearchErrorEvent).failure,
          isA<AiForbiddenFailure>(),
        );

        // 429 -> AiRateLimitedFailure, no fallback.
        final rateEvents = await client.researchStream(query: 'q3').toList();
        expect(
          (rateEvents.single as AiResearchErrorEvent).failure,
          isA<AiRateLimitedFailure>(),
        );

        // 503 -> OllamaUnavailableFailure, no fallback.
        final svcEvents = await client.researchStream(query: 'q4').toList();
        expect(
          (svcEvents.single as AiResearchErrorEvent).failure,
          isA<OllamaUnavailableFailure>(),
        );
        expect(
          httpClient.seenRequests.every(
            (r) => r.url.path == '/api/v1/search/ai-research/stream',
          ),
          isTrue,
        );
      },
    );

    test('maps mid-stream error events across JSON and plain-text payloads', () async {
      final httpClient = ScriptedHttpClient()
        ..queueResponse(
          headers: const <String, String>{'content-type': 'text/event-stream'},
          body:
              'event: status\ndata: {"message":"Starting...","step":0}\n\n'
              'event: error\ndata: {"error":"OLLAMA_UNAVAILABLE","message":"Ollama timed out"}\n\n',
        )
        ..queueResponse(
          headers: const <String, String>{'content-type': 'text/event-stream'},
          body:
              'event: error\ndata: {"error":"MCP_UNAVAILABLE","message":"MCP down"}\n\n',
        )
        ..queueResponse(
          headers: const <String, String>{'content-type': 'text/event-stream'},
          body:
              'event: error\ndata: {"error":"FORBIDDEN","message":"No scope"}\n\n',
        )
        ..queueResponse(
          headers: const <String, String>{'content-type': 'text/event-stream'},
          body:
              'event: error\ndata: {"error":"RATE_LIMITED","message":"Burst"}\n\n',
        )
        ..queueResponse(
          headers: const <String, String>{'content-type': 'text/event-stream'},
          body:
              'event: error\ndata: {"error":"INVALID_REQUEST","field":"query","message":"Bad"}\n\n',
        )
        ..queueResponse(
          headers: const <String, String>{'content-type': 'text/event-stream'},
          body: 'event: error\ndata: plain stream crash\n\n',
        )
        ..queueResponse(
          headers: const <String, String>{'content-type': 'text/event-stream'},
          body: 'event: error\ndata: {}\n\n',
        );
      final api = _buildApi(httpClient);
      addTearDown(api.close);
      final client = HttpAiResearchClient(api: api);

      final ollamaErr = await client.researchStream(query: '1').toList();
      expect(ollamaErr, hasLength(2));
      expect(ollamaErr[0], isA<AiResearchStatusEvent>());
      expect(
        (ollamaErr[1] as AiResearchErrorEvent).failure,
        isA<OllamaUnavailableFailure>(),
      );

      final mcpErr = await client.researchStream(query: '2').toList();
      expect(
        (mcpErr.single as AiResearchErrorEvent).failure,
        isA<McpUnavailableFailure>(),
      );

      final forbiddenErr = await client.researchStream(query: '3').toList();
      expect(
        (forbiddenErr.single as AiResearchErrorEvent).failure,
        isA<AiForbiddenFailure>(),
      );

      final rateErr = await client.researchStream(query: '4').toList();
      expect(
        (rateErr.single as AiResearchErrorEvent).failure,
        isA<AiRateLimitedFailure>(),
      );

      final invalidErr = await client.researchStream(query: '5').toList();
      expect(
        (invalidErr.single as AiResearchErrorEvent).failure,
        isA<AiInvalidRequestFailure>(),
      );

      final plainErr = await client.researchStream(query: '6').toList();
      final plainFailure =
          (plainErr.single as AiResearchErrorEvent).failure
              as AiServerErrorFailure;
      expect(plainFailure.errorCode, 'STREAM_ERROR');
      expect(plainFailure.message, 'plain stream crash');

      final emptyObjErr = await client.researchStream(query: '7').toList();
      final emptyFailure =
          (emptyObjErr.single as AiResearchErrorEvent).failure
              as AiServerErrorFailure;
      expect(emptyFailure.errorCode, 'STREAM_ERROR');
    });

    test(
      'handles premature EOF, malformed done JSON, and non-terminal malformed frames',
      () async {
        final httpClient = ScriptedHttpClient()
          ..queueResponse(
            headers: const <String, String>{
              'content-type': 'text/event-stream',
            },
            body: 'event: status\ndata: {"message":"Working..."}\n\n',
          )
          ..queueResponse(
            headers: const <String, String>{
              'content-type': 'text/event-stream',
            },
            body: 'event: done\ndata: {not-valid-json\n\n',
          )
          ..queueResponse(
            headers: const <String, String>{
              'content-type': 'text/event-stream',
            },
            body: 'event: done\ndata: {"missing_answer":true}\n\n',
          )
          ..queueResponse(
            headers: const <String, String>{
              'content-type': 'text/event-stream',
            },
            body:
                'event: ping\ndata: {}\n\n'
                'event: status\ndata: {bad}\n\n'
                'event: status\ndata: {"message":"   "}\n\n'
                'event: step\ndata: {"step":"bad"}\n\n'
                'event: token\ndata: {"delta":""}\n\n'
                'event: unknown\ndata: {"x":1}\n\n'
                'event: done\ndata: {"answer":"Recovered cleanly"}\n\n',
          );
        final api = _buildApi(httpClient);
        addTearDown(api.close);
        final client = HttpAiResearchClient(api: api);

        final incomplete = await client.researchStream(query: 'eof').toList();
        expect(incomplete, hasLength(2));
        final eofErr =
            (incomplete[1] as AiResearchErrorEvent).failure
                as AiServerErrorFailure;
        expect(eofErr.errorCode, 'STREAM_INCOMPLETE');

        final invalidJsonDone = await client
            .researchStream(query: 'bad-json')
            .toList();
        expect(
          ((invalidJsonDone.single as AiResearchErrorEvent).failure
                  as AiServerErrorFailure)
              .errorCode,
          'STREAM_DECODE_ERROR',
        );

        final badSchemaDone = await client
            .researchStream(query: 'bad-schema')
            .toList();
        expect(
          ((badSchemaDone.single as AiResearchErrorEvent).failure
                  as AiServerErrorFailure)
              .errorCode,
          'STREAM_DECODE_ERROR',
        );

        final tolerant = await client
            .researchStream(query: 'tolerant')
            .toList();
        expect(tolerant, hasLength(1));
        expect(
          (tolerant.single as AiResearchDoneEvent).response.answer,
          'Recovered cleanly',
        );
      },
    );

    test(
      'maps streamConnectTimeout and mid-stream idleTimeout to NetworkFailure',
      () async {
        final hangingHttp = ScriptedHttpClient(
          delayFn: (_) => Completer<void>().future,
        )..queueResponse(body: '{}', delay: const Duration(seconds: 1));
        final hangingApi = _buildApi(hangingHttp);
        addTearDown(hangingApi.close);
        final fastConnectClient = HttpAiResearchClient(
          api: hangingApi,
          streamConnectTimeout: const Duration(milliseconds: 20),
        );

        final connectTimedOut = await fastConnectClient
            .researchStream(query: 'connect stall')
            .toList();
        expect(connectTimedOut, hasLength(1));
        final connectFailure =
            (connectTimedOut.single as AiResearchErrorEvent).failure;
        expect(connectFailure, isA<NetworkFailure>());
        expect(
          (connectFailure as NetworkFailure).cause,
          isA<TimeoutException>(),
        );

        final chunkController = StreamController<List<int>>();
        addTearDown(chunkController.close);
        final idleApi = _IdleStreamApiClient(chunkController);
        addTearDown(idleApi.close);

        final client = HttpAiResearchClient(
          api: idleApi,
          streamIdleTimeout: const Duration(milliseconds: 40),
        );

        final eventsFuture = client.researchStream(query: 'stall').toList();
        chunkController.add(
          utf8.encode('event: status\ndata: {"message":"Started"}\n\n'),
        );

        final events = await eventsFuture;
        expect(events, hasLength(2));
        expect(events[0], isA<AiResearchStatusEvent>());
        final failure = (events[1] as AiResearchErrorEvent).failure;
        expect(failure, isA<NetworkFailure>());
        expect((failure as NetworkFailure).cause, isA<TimeoutException>());
      },
    );
  });
}

class _IdleStreamApiClient extends PenguinApiClient {
  _IdleStreamApiClient(this._chunkController)
    : super(
        config: _testConfig(),
        tokens: FakeTokenProvider(initialToken: 'tok-valid'),
        inner: ScriptedHttpClient(),
        retry: const RetryPolicy(maxAttempts: 1, jitter: false),
      );

  final StreamController<List<int>> _chunkController;

  @override
  Future<Result<Stream<SseEvent>>> postSse(
    String path, {
    Map<String, Object?>? query,
    Object? body,
    Map<String, String>? headers,
    Duration? connectTimeout,
    Duration? idleTimeout,
    Failure? Function(int statusCode, Object? json)? onErrorResponse,
  }) async {
    return Result.ok(
      parseSseStream(_chunkController.stream, idleTimeout: idleTimeout),
    );
  }
}
