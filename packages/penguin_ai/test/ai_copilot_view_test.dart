import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_ai/penguin_ai.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

void main() {
  group('AiCopilotView', () {
    testWidgets(
      'shows unavailable banner with ollamaError and recovers on retry',
      (tester) async {
        final client = _ScriptedAiResearchClient(
          configResults: <Result<AiResearchConfig>>[
            const Result.ok(
              AiResearchConfig(
                ollamaReachable: false,
                ollamaError: 'Ollama daemon is stopped',
              ),
            ),
            const Result.ok(
              AiResearchConfig(
                defaultModel: 'llama3.2',
                availableModels: <String>['llama3.2', 'qwen2.5'],
                mcpToolCount: 10,
                ollamaReachable: true,
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: AiCopilotView(client: client),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Ollama daemon is stopped'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        final sendButton = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.send),
        );
        expect(sendButton.onPressed, isNull);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Ollama daemon is stopped'), findsNothing);
        expect(find.text('llama3.2'), findsOneWidget);
        expect(find.text('qwen2.5'), findsOneWidget);
        expect(find.text('10 tools'), findsOneWidget);
        expect(client.fetchConfigCallCount, 2);
      },
    );

    testWidgets('shows config failure banner and retries on tap', (
      tester,
    ) async {
      final client = _ScriptedAiResearchClient(
        configResults: <Result<AiResearchConfig>>[
          const Result.err(
            OllamaUnavailableFailure(503, 'Service unavailable'),
          ),
          const Result.ok(
            AiResearchConfig(
              defaultModel: 'llama3.2',
              availableModels: <String>['llama3.2'],
              ollamaReachable: true,
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: PenguinTheme.dark(),
          home: AiCopilotView(client: client),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Service unavailable'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Service unavailable'), findsNothing);
      expect(client.fetchConfigCallCount, 2);
    });

    testWidgets(
      'selects model, submits preset, expands steps, taps citations, and copies answer',
      (tester) async {
        String? copiedText;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                final args = call.arguments as Map<Object?, Object?>;
                copiedText = args['text'] as String?;
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final tappedCitations = <AiCitation>[];
        final client = _ScriptedAiResearchClient(
          configResults: <Result<AiResearchConfig>>[
            const Result.ok(
              AiResearchConfig(
                defaultModel: 'llama3.2',
                availableModels: <String>['llama3.2', 'qwen2.5'],
                maxSteps: 6,
                ollamaReachable: true,
              ),
            ),
          ],
          researchResults: <Result<AiResearchResponse>>[
            const Result.ok(
              AiResearchResponse(
                answer: 'Device web-01 is offline due to heartbeat timeout.',
                model: 'qwen2.5',
                steps: <AiToolStep>[
                  AiToolStep(
                    step: 1,
                    tool: 'list_devices',
                    endpoint: '/api/v1/devices',
                    status: 'ok',
                    resultPreview: '1 device offline',
                  ),
                  AiToolStep(
                    step: 2,
                    tool: 'fetch_logs',
                    status: 'error',
                    error: 'Log store timeout',
                  ),
                ],
                citations: <AiCitation>[
                  AiCitation(
                    resourceType: 'device',
                    id: '42',
                    name: 'web-01',
                    url: '/devices/42',
                  ),
                ],
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: AiCopilotView(
              client: client,
              presets: const <AiPromptPreset>[
                AiPromptPreset(
                  label: 'Offline devices',
                  prompt: 'Which devices are offline?',
                  icon: Icons.devices,
                ),
              ],
              onCitationTap: tappedCitations.add,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch model via ChoiceChip before sending preset.
        await tester.tap(find.text('qwen2.5'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Offline devices'));
        await tester.pumpAndSettle();

        expect(client.recordedQueries, <String>['Which devices are offline?']);
        expect(client.recordedModels, <String?>['qwen2.5']);
        expect(client.recordedMaxSteps, <int?>[6]);

        expect(
          find.text('Device web-01 is offline due to heartbeat timeout.'),
          findsOneWidget,
        );
        expect(find.text('Tool steps (2)'), findsOneWidget);
        expect(find.text('/api/v1/devices'), findsNothing);

        // Expand tool steps.
        await tester.tap(find.text('Tool steps (2)'));
        await tester.pumpAndSettle();

        expect(find.text('#1'), findsOneWidget);
        expect(find.text('list_devices'), findsOneWidget);
        expect(find.text('/api/v1/devices'), findsOneWidget);
        expect(find.text('ok'), findsOneWidget);
        expect(find.text('1 device offline'), findsOneWidget);
        expect(find.text('#2'), findsOneWidget);
        expect(find.text('fetch_logs'), findsOneWidget);
        expect(find.text('error'), findsOneWidget);
        expect(find.text('Log store timeout'), findsOneWidget);

        // Tap citation chip (scroll into view if pushed down by expanded steps).
        await tester.ensureVisible(find.text('web-01'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('web-01'));
        await tester.pumpAndSettle();
        expect(tappedCitations, hasLength(1));
        expect(tappedCitations.single.id, '42');
        expect(tappedCitations.single.resourceType, 'device');

        // Tap copy button.
        await tester.ensureVisible(find.byIcon(Icons.copy));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.copy));
        await tester.pumpAndSettle();
        expect(
          copiedText,
          'Device web-01 is offline due to heartbeat timeout.',
        );
        expect(find.text('Copied to clipboard'), findsOneWidget);
      },
    );

    testWidgets(
      'auto-submits initialQuery when enabled, updates on prop change, and supports manual mode',
      (tester) async {
        final client = _ScriptedAiResearchClient(
          configResults: <Result<AiResearchConfig>>[
            const Result.ok(
              AiResearchConfig(defaultModel: 'llama3.2', ollamaReachable: true),
            ),
            const Result.ok(
              AiResearchConfig(defaultModel: 'llama3.2', ollamaReachable: true),
            ),
          ],
          researchResults: <Result<AiResearchResponse>>[
            const Result.ok(AiResearchResponse(answer: 'First answer')),
            const Result.ok(AiResearchResponse(answer: 'Second answer')),
            const Result.ok(AiResearchResponse(answer: 'Manual answer')),
          ],
        );

        String? queryProp = 'Initial prompt';
        late StateSetter setHostState;

        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return AiCopilotView(client: client, initialQuery: queryProp);
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(client.recordedQueries, <String>['Initial prompt']);
        expect(find.text('First answer'), findsOneWidget);

        setHostState(() {
          queryProp = 'Follow-up prompt';
        });
        await tester.pumpAndSettle();

        expect(client.recordedQueries, <String>[
          'Initial prompt',
          'Follow-up prompt',
        ]);
        expect(find.text('Second answer'), findsOneWidget);

        // Now test autoSubmitInitialQuery: false.
        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: AiCopilotView(
              client: client,
              initialQuery: 'Manual draft',
              autoSubmitInitialQuery: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(client.recordedQueries, hasLength(2));
        expect(find.text('Manual draft'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.send));
        await tester.pumpAndSettle();
        expect(client.recordedQueries, hasLength(3));
        expect(client.recordedQueries.last, 'Manual draft');
        expect(find.text('Manual answer'), findsOneWidget);
      },
    );

    testWidgets(
      'shows loading indicator while research is pending and renders research error',
      (tester) async {
        final pending = Completer<Result<AiResearchResponse>>();
        final client = _ScriptedAiResearchClient(
          configResults: <Result<AiResearchConfig>>[
            const Result.ok(AiResearchConfig(ollamaReachable: true)),
          ],
          pendingResearch: pending.future,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              aiResearchClientProvider.overrideWithValue(client),
            ],
            child: MaterialApp(
              theme: PenguinTheme.dark(),
              home: const AiCopilotView(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Analyze outages');
        await tester.tap(find.byIcon(Icons.send));
        await tester.pump();

        expect(find.byType(CircularProgressIndicator), findsAtLeastNWidgets(1));
        expect(find.text('Researching...'), findsOneWidget);

        pending.complete(
          const Result.err(AiRateLimitedFailure(429, 'Rate limit exceeded')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Researching...'), findsNothing);
        expect(find.text('Rate limit exceeded'), findsOneWidget);
      },
    );

    testWidgets(
      'supports refresh action, showAppBar: false, and rejects empty submission',
      (tester) async {
        final client = _ScriptedAiResearchClient(
          configResults: <Result<AiResearchConfig>>[
            const Result.ok(AiResearchConfig(ollamaReachable: true)),
            const Result.ok(
              AiResearchConfig(
                defaultModel: 'llama3.2',
                availableModels: <String>['llama3.2'],
                ollamaReachable: true,
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: AiCopilotView(client: client, title: 'Elder Copilot'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Elder Copilot'), findsOneWidget);

        // Blank composer submit is ignored without calling research().
        await tester.enterText(find.byType(TextField), '   ');
        await tester.tap(find.byIcon(Icons.send));
        await tester.pumpAndSettle();
        expect(client.recordedQueries, isEmpty);

        // Refresh button reloads config.
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pumpAndSettle();
        expect(client.fetchConfigCallCount, 2);
        expect(find.text('llama3.2'), findsOneWidget);

        // showAppBar: false omits the AppBar.
        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: AiCopilotView(
              client: _ScriptedAiResearchClient(
                configResults: <Result<AiResearchConfig>>[
                  const Result.ok(AiResearchConfig(ollamaReachable: true)),
                ],
              ),
              showAppBar: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AppBar), findsNothing);
      },
    );

    testWidgets(
      'falls back to first available model, preserves selection on refresh, submits via keyboard, and maps non-AiErrorCoded failures',
      (tester) async {
        final pendingConfig = Completer<Result<AiResearchConfig>>();
        final client = _ScriptedAiResearchClient(
          configResults: <Result<AiResearchConfig>>[
            const Result.ok(
              AiResearchConfig(
                defaultModel: 'missing-model',
                availableModels: <String>['alpha-model', 'beta-model'],
                ollamaReachable: true,
              ),
            ),
            const Result.ok(
              AiResearchConfig(
                defaultModel: 'alpha-model',
                availableModels: <String>['alpha-model', 'beta-model'],
                ollamaReachable: true,
              ),
            ),
          ],
          researchResults: <Result<AiResearchResponse>>[
            const Result.err(NetworkFailure('No route to host')),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: AiCopilotView(client: client),
          ),
        );
        await tester.pumpAndSettle();

        // Select beta-model and refresh; selection stays beta-model.
        await tester.tap(find.text('beta-model'));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pumpAndSettle();

        // Submit via keyboard action and verify NetworkFailure message renders.
        await tester.enterText(find.byType(TextField), 'Check host');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();

        expect(client.recordedModels, <String?>['beta-model']);
        expect(
          find.text('Network error. Check your connection and try again.'),
          findsOneWidget,
        );

        // Update initialQuery while config is still loading.
        final slowClient = _SlowConfigClient(pendingConfig.future);
        var queryProp = 'First';
        late StateSetter setHostState;
        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return AiCopilotView(
                  client: slowClient,
                  initialQuery: queryProp,
                );
              },
            ),
          ),
        );
        setHostState(() {
          queryProp = 'Updated while loading';
        });
        await tester.pump();
        pendingConfig.complete(
          const Result.ok(AiResearchConfig(ollamaReachable: true)),
        );
        await tester.pumpAndSettle();

        expect(slowClient.recordedQueries, <String>['Updated while loading']);
      },
    );

    testWidgets(
      'streams live status, tool steps, partial tokens, and finalizes cleanly on done',
      (tester) async {
        final streamController = StreamController<AiResearchStreamEvent>();
        addTearDown(() async {
          if (!streamController.isClosed) {
            await streamController.close();
          }
        });

        final client = _ScriptedAiResearchClient(
          configResults: <Result<AiResearchConfig>>[
            const Result.ok(
              AiResearchConfig(
                defaultModel: 'gemma4:e2b',
                availableModels: <String>['gemma4:e2b'],
                ollamaReachable: true,
              ),
            ),
          ],
          streamHandlers: <Stream<AiResearchStreamEvent>>[
            streamController.stream,
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: AiCopilotView(client: client),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'open issues?');
        await tester.tap(find.byIcon(Icons.send));
        await tester.pump();

        expect(find.text('Researching...'), findsOneWidget);
        expect(find.byIcon(Icons.stop), findsOneWidget);

        streamController.add(
          const AiResearchStatusEvent(
            message: 'Running tool list_issues...',
            step: 1,
          ),
        );
        await tester.pump();
        expect(find.text('Running tool list_issues...'), findsOneWidget);

        const step1 = AiToolStep(
          step: 1,
          tool: 'list_issues',
          endpoint: '/api/v1/issues',
          status: 'ok',
          resultPreview: '1 open issue',
        );
        streamController.add(const AiResearchStepEvent(step1));
        await tester.pump();
        expect(find.text('Tool steps (1)'), findsOneWidget);

        streamController.add(const AiResearchTokenEvent('There is 1 '));
        await tester.pump();
        expect(find.text('There is 1 '), findsOneWidget);

        streamController.add(const AiResearchTokenEvent('open issue.'));
        await tester.pump();
        expect(find.text('There is 1 open issue.'), findsOneWidget);

        streamController.add(
          const AiResearchDoneEvent(
            AiResearchResponse(
              answer: 'There is 1 open issue.',
              model: 'gemma4:e2b',
              steps: <AiToolStep>[step1],
              citations: <AiCitation>[
                AiCitation(
                  resourceType: 'issue',
                  id: '99',
                  name: 'CPU throttle alert',
                ),
              ],
            ),
          ),
        );
        await streamController.close();
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.send), findsOneWidget);
        expect(find.byIcon(Icons.stop), findsNothing);
        expect(find.text('Running tool list_issues...'), findsNothing);
        expect(find.text('There is 1 open issue.'), findsOneWidget);
        expect(find.text('Tool steps (1)'), findsOneWidget);
        expect(find.text('CPU throttle alert'), findsOneWidget);
        expect(find.byIcon(Icons.copy), findsOneWidget);
      },
    );

    testWidgets(
      'Stop button cancels active stream cleanly without showing an error card',
      (tester) async {
        var wasCancelled = false;
        final streamController = StreamController<AiResearchStreamEvent>(
          onCancel: () {
            wasCancelled = true;
          },
        );
        addTearDown(streamController.close);

        final client = _ScriptedAiResearchClient(
          configResults: <Result<AiResearchConfig>>[
            const Result.ok(
              AiResearchConfig(
                defaultModel: 'gemma4:e2b',
                ollamaReachable: true,
              ),
            ),
          ],
          streamHandlers: <Stream<AiResearchStreamEvent>>[
            streamController.stream,
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: AiCopilotView(client: client),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'hang forever');
        await tester.tap(find.byIcon(Icons.send));
        await tester.pump();

        streamController.add(
          const AiResearchStatusEvent(message: 'Thinking...', step: 1),
        );
        await tester.pump();
        expect(find.text('Thinking...'), findsOneWidget);
        expect(find.byIcon(Icons.stop), findsOneWidget);

        await tester.tap(find.byIcon(Icons.stop));
        await tester.pumpAndSettle();

        expect(wasCancelled, isTrue);
        expect(find.text('Thinking...'), findsNothing);
        expect(find.byIcon(Icons.error_outline), findsNothing);
        expect(find.byIcon(Icons.send), findsOneWidget);
      },
    );

    testWidgets(
      'cancels active subscription when disposed and preserves streamed steps on mid-stream error',
      (tester) async {
        var disposedStreamCancelled = false;
        final disposeController = StreamController<AiResearchStreamEvent>(
          onCancel: () {
            disposedStreamCancelled = true;
          },
        );
        addTearDown(() async {
          if (!disposeController.isClosed) {
            await disposeController.close();
          }
        });

        final disposeClient = _ScriptedAiResearchClient(
          configResults: <Result<AiResearchConfig>>[
            const Result.ok(AiResearchConfig(ollamaReachable: true)),
          ],
          streamHandlers: <Stream<AiResearchStreamEvent>>[
            disposeController.stream,
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: PenguinTheme.dark(),
              home: AiCopilotView(client: disposeClient),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'streaming query');
        await tester.tap(find.byIcon(Icons.send));
        await tester.pump();

        // Replace widget tree while stream is still active -> cancels cleanly.
        await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: Scaffold())),
        );
        expect(disposedStreamCancelled, isTrue);

        // Now verify mid-stream error keeps previously emitted steps alongside the error message.
        final errorController = StreamController<AiResearchStreamEvent>();
        addTearDown(() async {
          if (!errorController.isClosed) {
            await errorController.close();
          }
        });
        final errClient = _ScriptedAiResearchClient(
          configResults: <Result<AiResearchConfig>>[
            const Result.ok(AiResearchConfig(ollamaReachable: true)),
          ],
          streamHandlers: <Stream<AiResearchStreamEvent>>[
            errorController.stream,
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: PenguinTheme.dark(),
              home: AiCopilotView(client: errClient),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'partial then fail');
        await tester.tap(find.byIcon(Icons.send));
        await tester.pump();

        errorController.add(
          const AiResearchStepEvent(
            AiToolStep(step: 1, tool: 'list_issues', status: 'ok'),
          ),
        );
        errorController.add(
          const AiResearchErrorEvent(
            OllamaUnavailableFailure(503, 'Ollama timed out on step 2'),
          ),
        );
        await errorController.close();
        await tester.pumpAndSettle();

        expect(find.text('Ollama timed out on step 2'), findsOneWidget);
        expect(find.text('Tool steps (1)'), findsOneWidget);
      },
    );
  });
}

class _SlowConfigClient implements AiResearchClient {
  _SlowConfigClient(this._configFuture);

  final Future<Result<AiResearchConfig>> _configFuture;
  final List<String> recordedQueries = <String>[];

  @override
  Future<Result<AiResearchConfig>> fetchConfig() => _configFuture;

  @override
  Future<Result<AiResearchResponse>> research({
    required String query,
    String? model,
    List<AiChatMessage> history = const <AiChatMessage>[],
    int? maxSteps,
  }) async {
    recordedQueries.add(query);
    return Result.ok(AiResearchResponse(answer: 'Answered $query'));
  }

  @override
  Stream<AiResearchStreamEvent> researchStream({
    required String query,
    String? model,
    List<AiChatMessage> history = const <AiChatMessage>[],
    int? maxSteps,
  }) async* {
    recordedQueries.add(query);
    yield AiResearchDoneEvent(AiResearchResponse(answer: 'Answered $query'));
  }
}

class _ScriptedAiResearchClient implements AiResearchClient {
  _ScriptedAiResearchClient({
    required List<Result<AiResearchConfig>> configResults,
    List<Result<AiResearchResponse>> researchResults =
        const <Result<AiResearchResponse>>[],
    this.pendingResearch,
    List<Stream<AiResearchStreamEvent>> streamHandlers =
        const <Stream<AiResearchStreamEvent>>[],
  }) : _configResults = List<Result<AiResearchConfig>>.from(configResults),
       _researchResults = List<Result<AiResearchResponse>>.from(
         researchResults,
       ),
       _streamHandlers = List<Stream<AiResearchStreamEvent>>.from(
         streamHandlers,
       );

  final List<Result<AiResearchConfig>> _configResults;
  final List<Result<AiResearchResponse>> _researchResults;
  final Future<Result<AiResearchResponse>>? pendingResearch;
  final List<Stream<AiResearchStreamEvent>> _streamHandlers;

  int fetchConfigCallCount = 0;
  final List<String> recordedQueries = <String>[];
  final List<String?> recordedModels = <String?>[];
  final List<int?> recordedMaxSteps = <int?>[];

  @override
  Future<Result<AiResearchConfig>> fetchConfig() async {
    fetchConfigCallCount++;
    if (_configResults.isEmpty) {
      throw StateError('No config result queued');
    }
    return _configResults.removeAt(0);
  }

  @override
  Future<Result<AiResearchResponse>> research({
    required String query,
    String? model,
    List<AiChatMessage> history = const <AiChatMessage>[],
    int? maxSteps,
  }) async {
    recordedQueries.add(query);
    recordedModels.add(model);
    recordedMaxSteps.add(maxSteps);
    final pending = pendingResearch;
    if (pending != null) {
      return pending;
    }
    if (_researchResults.isEmpty) {
      throw StateError('No research result queued for $query');
    }
    return _researchResults.removeAt(0);
  }

  @override
  Stream<AiResearchStreamEvent> researchStream({
    required String query,
    String? model,
    List<AiChatMessage> history = const <AiChatMessage>[],
    int? maxSteps,
  }) {
    if (_streamHandlers.isNotEmpty) {
      recordedQueries.add(query);
      recordedModels.add(model);
      recordedMaxSteps.add(maxSteps);
      return _streamHandlers.removeAt(0);
    }
    return _researchAsStream(
      query: query,
      model: model,
      history: history,
      maxSteps: maxSteps,
    );
  }

  Stream<AiResearchStreamEvent> _researchAsStream({
    required String query,
    String? model,
    required List<AiChatMessage> history,
    int? maxSteps,
  }) async* {
    final result = await research(
      query: query,
      model: model,
      history: history,
      maxSteps: maxSteps,
    );
    yield result.fold(AiResearchDoneEvent.new, AiResearchErrorEvent.new);
  }
}
