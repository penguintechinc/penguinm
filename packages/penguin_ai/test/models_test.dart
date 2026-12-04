import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_ai/penguin_ai.dart';
import 'package:penguin_core/penguin_core.dart';

void main() {
  group('AiResearchConfig', () {
    test('fromJson parses snake_case config fields and supports equality', () {
      final config = AiResearchConfig.fromJson(const <String, Object?>{
        'default_model': 'llama3.2',
        'available_models': <Object?>['llama3.2', 'qwen2.5'],
        'mcp_tool_count': 14,
        'enabled_modules': <Object?>['devices', 'incidents'],
        'max_steps': 8,
        'ollama_reachable': true,
        'ollama_error': null,
      });

      expect(
        config,
        equals(
          const AiResearchConfig(
            defaultModel: 'llama3.2',
            availableModels: <String>['llama3.2', 'qwen2.5'],
            mcpToolCount: 14,
            enabledModules: <String>['devices', 'incidents'],
            maxSteps: 8,
            ollamaReachable: true,
          ),
        ),
      );
      expect(
        config.hashCode,
        equals(
          const AiResearchConfig(
            defaultModel: 'llama3.2',
            availableModels: <String>['llama3.2', 'qwen2.5'],
            mcpToolCount: 14,
            enabledModules: <String>['devices', 'incidents'],
            maxSteps: 8,
            ollamaReachable: true,
          ).hashCode,
        ),
      );
    });

    test(
      'fromJson handles unreachable Ollama with omitted optional fields',
      () {
        final config = AiResearchConfig.fromJson(const <String, Object?>{
          'default_model': '  ',
          'ollama_reachable': false,
          'ollama_error': 'Connection refused on port 11434',
        });

        expect(config.defaultModel, isNull);
        expect(config.availableModels, isEmpty);
        expect(config.mcpToolCount, 0);
        expect(config.enabledModules, isEmpty);
        expect(config.maxSteps, 5);
        expect(config.ollamaReachable, isFalse);
        expect(config.ollamaError, 'Connection refused on port 11434');
      },
    );

    test('fromJson supports camelCase aliases and rejects invalid types', () {
      final config = AiResearchConfig.fromJson(const <String, Object?>{
        'defaultModel': 'mistral',
        'availableModels': <Object?>['mistral'],
        'mcpToolCount': 3,
        'enabledModules': <Object?>['alerts'],
        'maxSteps': 4,
        'ollamaReachable': true,
      });

      expect(config.defaultModel, 'mistral');
      expect(config.mcpToolCount, 3);
      expect(config.maxSteps, 4);

      expect(
        () => AiResearchConfig.fromJson(const <String, Object?>{}),
        throwsFormatException,
      );
      expect(
        () => AiResearchConfig.fromJson(const <String, Object?>{
          'ollama_reachable': true,
          'available_models': <Object?>[123],
        }),
        throwsFormatException,
      );
      expect(
        () => AiResearchConfig.fromJson(const <String, Object?>{
          'ollama_reachable': true,
          'mcp_tool_count': 'bad',
        }),
        throwsFormatException,
      );
    });
  });

  group('AiToolStep', () {
    test('fromJson parses tool step with arguments and preview', () {
      final step = AiToolStep.fromJson(const <String, Object?>{
        'step': 1,
        'tool': 'list_devices',
        'endpoint': '/api/v1/devices',
        'arguments': <String, Object?>{'status': 'offline', 'limit': 10},
        'status': 'ok',
        'result_preview': '2 offline devices found',
      });

      expect(step.step, 1);
      expect(step.tool, 'list_devices');
      expect(step.endpoint, '/api/v1/devices');
      expect(step.arguments, const <String, Object?>{
        'status': 'offline',
        'limit': 10,
      });
      expect(step.status, 'ok');
      expect(step.resultPreview, '2 offline devices found');
      expect(step.error, isNull);
      expect(step.isError, isFalse);
    });

    test('fromJson handles error step and infers error status if omitted', () {
      final step = AiToolStep.fromJson(const <String, Object?>{
        'step': 2,
        'tool': 'get_metrics',
        'error': 'Upstream timeout',
      });

      expect(step.status, 'error');
      expect(step.error, 'Upstream timeout');
      expect(step.isError, isTrue);
      expect(step.arguments, isEmpty);
    });

    test('fromJson validates required fields and non-string argument keys', () {
      expect(
        () => AiToolStep.fromJson(const <String, Object?>{'tool': 'x'}),
        throwsFormatException,
      );
      expect(
        () =>
            AiToolStep.fromJson(const <String, Object?>{'step': 1, 'tool': ''}),
        throwsFormatException,
      );
      expect(
        () => AiToolStep.fromJson(<String, Object?>{
          'step': 1,
          'tool': 'x',
          'arguments': <Object?, Object?>{1: 'bad-key'},
        }),
        throwsFormatException,
      );
      expect(
        () => AiToolStep.fromJson(const <String, Object?>{
          'step': 1,
          'tool': 'x',
          'arguments': 'not-a-map',
        }),
        throwsFormatException,
      );
    });

    test('supports Map<Object?, Object?> arguments and value equality', () {
      final a = AiToolStep.fromJson(<String, Object?>{
        'step': 1,
        'tool': 'list_devices',
        'endpoint': '/api/v1/devices',
        'arguments': <Object?, Object?>{'status': 'offline'},
        'status': 'ok',
        'result_preview': '1 offline',
      });
      const b = AiToolStep(
        step: 1,
        tool: 'list_devices',
        endpoint: '/api/v1/devices',
        arguments: <String, Object?>{'status': 'offline'},
        status: 'ok',
        resultPreview: '1 offline',
      );
      const c = AiToolStep(step: 2, tool: 'other', status: 'error');

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });

  group('AiCitation', () {
    test('fromJson accepts both int and String ids', () {
      final intId = AiCitation.fromJson(const <String, Object?>{
        'resource_type': 'device',
        'id': 42,
        'name': 'web-01',
        'url': '/devices/42',
      });
      final strId = AiCitation.fromJson(const <String, Object?>{
        'resourceType': 'incident',
        'id': 'inc-900',
        'name': 'High CPU alert',
      });

      expect(intId.resourceType, 'device');
      expect(intId.id, '42');
      expect(intId.name, 'web-01');
      expect(intId.url, '/devices/42');

      expect(strId.resourceType, 'incident');
      expect(strId.id, 'inc-900');
      expect(strId.name, 'High CPU alert');
      expect(strId.url, isNull);
    });

    test('fromJson throws FormatException on invalid id or missing name', () {
      expect(
        () => AiCitation.fromJson(const <String, Object?>{
          'resource_type': 'device',
          'id': 3.14,
          'name': 'web-01',
        }),
        throwsFormatException,
      );
      expect(
        () => AiCitation.fromJson(const <String, Object?>{
          'resource_type': 'device',
          'id': '',
          'name': 'web-01',
        }),
        throwsFormatException,
      );
      expect(
        () => AiCitation.fromJson(const <String, Object?>{
          'resource_type': 'device',
          'id': '1',
        }),
        throwsFormatException,
      );
    });

    test('supports value equality and hashCode', () {
      const a = AiCitation(
        resourceType: 'device',
        id: '42',
        name: 'web-01',
        url: '/devices/42',
      );
      const b = AiCitation(
        resourceType: 'device',
        id: '42',
        name: 'web-01',
        url: '/devices/42',
      );
      const c = AiCitation(resourceType: 'device', id: '43', name: 'web-02');

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });

  group('AiResearchResponse', () {
    test(
      'fromJson parses complete response with nested steps and citations',
      () {
        final response = AiResearchResponse.fromJson(const <String, Object?>{
          'answer': 'Found 1 offline host: web-01.',
          'model': 'llama3.2',
          'tool_count': 12,
          'enabled_modules': <Object?>['devices', 'monitoring'],
          'steps': <Object?>[
            <String, Object?>{
              'step': 1,
              'tool': 'list_devices',
              'endpoint': '/api/v1/devices',
              'status': 'ok',
              'result_preview': '1 offline',
            },
          ],
          'citations': <Object?>[
            <String, Object?>{
              'resource_type': 'device',
              'id': 7,
              'name': 'web-01',
            },
          ],
        });

        expect(response.answer, 'Found 1 offline host: web-01.');
        expect(response.model, 'llama3.2');
        expect(response.toolCount, 12);
        expect(response.enabledModules, const <String>[
          'devices',
          'monitoring',
        ]);
        expect(response.steps, hasLength(1));
        expect(response.steps.single.tool, 'list_devices');
        expect(response.citations, hasLength(1));
        expect(response.citations.single.id, '7');
      },
    );

    test('fromJson throws when answer is missing or steps is not a list', () {
      expect(
        () => AiResearchResponse.fromJson(const <String, Object?>{}),
        throwsFormatException,
      );
      expect(
        () => AiResearchResponse.fromJson(const <String, Object?>{
          'answer': 'ok',
          'steps': 'not-a-list',
        }),
        throwsFormatException,
      );
      expect(
        () => AiResearchConfig.fromJson(const <String, Object?>{
          'ollama_reachable': true,
          'available_models': 'not-a-list',
        }),
        throwsFormatException,
      );
    });

    test('supports value equality and hashCode', () {
      const a = AiResearchResponse(
        answer: 'Done',
        model: 'llama3.2',
        steps: <AiToolStep>[AiToolStep(step: 1, tool: 'ping', status: 'ok')],
        citations: <AiCitation>[
          AiCitation(resourceType: 'device', id: '1', name: 'web-01'),
        ],
        toolCount: 4,
        enabledModules: <String>['devices'],
      );
      const b = AiResearchResponse(
        answer: 'Done',
        model: 'llama3.2',
        steps: <AiToolStep>[AiToolStep(step: 1, tool: 'ping', status: 'ok')],
        citations: <AiCitation>[
          AiCitation(resourceType: 'device', id: '1', name: 'web-01'),
        ],
        toolCount: 4,
        enabledModules: <String>['devices'],
      );
      const c = AiResearchResponse(answer: 'Other');

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });

  group('AiChatMessage and AiPromptPreset', () {
    test('fromJson, toHistoryJson, and role helpers behave as expected', () {
      final parsed = AiChatMessage.fromJson(const <String, Object?>{
        'role': 'assistant',
        'content': 'Summary ready',
        'model': 'qwen2.5',
        'timestamp': '2026-11-27T12:00:00Z',
        'error_message': null,
      });

      expect(parsed.isAssistant, isTrue);
      expect(parsed.isUser, isFalse);
      expect(parsed.hasError, isFalse);
      expect(parsed.timestamp, DateTime.utc(2026, 11, 27, 12));
      expect(
        parsed.toHistoryJson(),
        equals(const <String, Object?>{
          'role': 'assistant',
          'content': 'Summary ready',
        }),
      );

      expect(
        () => AiChatMessage.fromJson(const <String, Object?>{
          'role': 'system',
          'content': 'x',
        }),
        throwsFormatException,
      );
      expect(
        () => AiChatMessage.fromJson(const <String, Object?>{
          'role': 'user',
          'content': 'x',
          'timestamp': 'not-a-date',
        }),
        throwsFormatException,
      );
      expect(
        () => AiChatMessage.fromJson(const <String, Object?>{
          'role': 'user',
          'content': 42,
        }),
        throwsFormatException,
      );
    });

    test('AiChatMessage supports value equality and hashCode', () {
      final ts = DateTime.utc(2026, 11, 27, 12);
      final a = AiChatMessage(
        role: AiChatMessage.roleAssistant,
        content: 'Summary',
        model: 'qwen2.5',
        steps: const <AiToolStep>[
          AiToolStep(step: 1, tool: 'ping', status: 'ok'),
        ],
        citations: const <AiCitation>[
          AiCitation(resourceType: 'device', id: '1', name: 'web-01'),
        ],
        timestamp: ts,
      );
      final b = AiChatMessage(
        role: AiChatMessage.roleAssistant,
        content: 'Summary',
        model: 'qwen2.5',
        steps: const <AiToolStep>[
          AiToolStep(step: 1, tool: 'ping', status: 'ok'),
        ],
        citations: const <AiCitation>[
          AiCitation(resourceType: 'device', id: '1', name: 'web-01'),
        ],
        timestamp: ts,
      );
      const c = AiChatMessage(role: AiChatMessage.roleUser, content: 'Hi');

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('AiPromptPreset preserves label, prompt, icon, and equality', () {
      const a = AiPromptPreset(
        label: 'Offline hosts',
        prompt: 'Show offline hosts',
        icon: Icons.devices,
      );
      const b = AiPromptPreset(
        label: 'Offline hosts',
        prompt: 'Show offline hosts',
        icon: Icons.devices,
      );
      const c = AiPromptPreset(
        label: 'Alerts',
        prompt: 'Show alerts',
        icon: Icons.warning,
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });

  group('AiResearchStreamEvent', () {
    test('supports value equality and hashCode across all sealed variants', () {
      const statusA = AiResearchStatusEvent(message: 'Thinking...', step: 1);
      const statusB = AiResearchStatusEvent(message: 'Thinking...', step: 1);
      const statusC = AiResearchStatusEvent(message: 'Running tool', step: 2);
      expect(statusA, equals(statusB));
      expect(statusA.hashCode, equals(statusB.hashCode));
      expect(statusA, isNot(equals(statusC)));

      const toolStep = AiToolStep(step: 1, tool: 'list_issues', status: 'ok');
      const stepA = AiResearchStepEvent(toolStep);
      const stepB = AiResearchStepEvent(toolStep);
      const stepC = AiResearchStepEvent(
        AiToolStep(step: 2, tool: 'get_issue', status: 'ok'),
      );
      expect(stepA, equals(stepB));
      expect(stepA.hashCode, equals(stepB.hashCode));
      expect(stepA, isNot(equals(stepC)));

      const tokA = AiResearchTokenEvent('hello ');
      const tokB = AiResearchTokenEvent('hello ');
      const tokC = AiResearchTokenEvent('world');
      expect(tokA, equals(tokB));
      expect(tokA.hashCode, equals(tokB.hashCode));
      expect(tokA, isNot(equals(tokC)));

      const resp = AiResearchResponse(answer: 'Open issues: 0');
      const doneA = AiResearchDoneEvent(resp);
      const doneB = AiResearchDoneEvent(resp);
      const doneC = AiResearchDoneEvent(
        AiResearchResponse(answer: 'Open issues: 2'),
      );
      expect(doneA, equals(doneB));
      expect(doneA.hashCode, equals(doneB.hashCode));
      expect(doneA, isNot(equals(doneC)));

      const failure = NetworkFailure('Timed out');
      const errA = AiResearchErrorEvent(failure);
      const errB = AiResearchErrorEvent(failure);
      const errC = AiResearchErrorEvent(ServerFailure(503, 'Down'));
      expect(errA, equals(errB));
      expect(errA.hashCode, equals(errB.hashCode));
      expect(errA, isNot(equals(errC)));
    });
  });
}
