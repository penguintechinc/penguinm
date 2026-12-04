/// Verifies the `penguin_ai` barrel exports every public model, client,
/// provider, and widget symbol.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_ai/penguin_ai.dart';
import 'package:penguin_core/penguin_core.dart';

void main() {
  test('barrel exports all models, client types, provider, and widget', () {
    const config = AiResearchConfig(ollamaReachable: true);
    const step = AiToolStep(step: 1, tool: 'list_devices', status: 'ok');
    const citation = AiCitation(
      resourceType: 'device',
      id: '42',
      name: 'edge-01',
    );
    const response = AiResearchResponse(
      answer: 'All devices online.',
      model: 'llama3.2',
      steps: <AiToolStep>[step],
      citations: <AiCitation>[citation],
      toolCount: 1,
      enabledModules: <String>['devices'],
    );
    const message = AiChatMessage(
      role: AiChatMessage.roleAssistant,
      content: 'All devices online.',
    );
    const preset = AiPromptPreset(label: 'Health', prompt: 'Check health');
    const statusEvent = AiResearchStatusEvent(message: 'Searching...', step: 1);
    const stepEvent = AiResearchStepEvent(step);
    const tokenEvent = AiResearchTokenEvent('All ');
    const doneEvent = AiResearchDoneEvent(response);
    const errorEvent = AiResearchErrorEvent(NetworkFailure('offline'));

    expect(config.ollamaReachable, isTrue);
    expect(response.steps.single, step);
    expect(message.isAssistant, isTrue);
    expect(preset.label, 'Health');
    expect(statusEvent, isA<AiResearchStreamEvent>());
    expect(stepEvent, isA<AiResearchStreamEvent>());
    expect(tokenEvent, isA<AiResearchStreamEvent>());
    expect(doneEvent, isA<AiResearchStreamEvent>());
    expect(errorEvent, isA<AiResearchStreamEvent>());
    expect(AiResearchClient, isA<Type>());
    expect(HttpAiResearchClient, isA<Type>());
    expect(AiCopilotView, isA<Type>());
    expect(aiResearchClientProvider, isNotNull);
  });
}
