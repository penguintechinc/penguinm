import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_ai/penguin_ai.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_testing/penguin_testing.dart';

void main() {
  group('aiResearchClientProvider', () {
    test('builds HttpAiResearchClient backed by apiClientProvider', () async {
      final httpClient = ScriptedHttpClient()
        ..queueResponse(
          body: '{"ollama_reachable":true,"default_model":"llama3.2"}',
        );
      final api = PenguinApiClient(
        config: AppConfig(
          productKey: 'elder',
          appVersion: '0.1.0',
          environment: PenguinEnvironment.prealpha,
          apiBaseUrl: Uri.parse('https://elder.example.test'),
          licenseServerUrl: 'https://license.penguintech.io',
        ),
        tokens: FakeTokenProvider(initialToken: 'tok-1'),
        inner: httpClient,
        retry: const RetryPolicy(maxAttempts: 1),
      );
      addTearDown(api.close);

      final container = ProviderContainer(
        overrides: <Override>[apiClientProvider.overrideWithValue(api)],
      );
      addTearDown(container.dispose);

      final client = container.read(aiResearchClientProvider);
      expect(client, isA<HttpAiResearchClient>());

      final result = await client.fetchConfig();
      expect(result.isOk, isTrue);
      expect(result.valueOrNull?.defaultModel, 'llama3.2');
      expect(
        httpClient.seenRequests.single.url.path,
        '/api/v1/search/ai-research/config',
      );
    });

    test('supports overriding with a custom AiResearchClient', () {
      final custom = _FakeClient();
      final container = ProviderContainer(
        overrides: <Override>[
          aiResearchClientProvider.overrideWithValue(custom),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(aiResearchClientProvider), same(custom));
    });
  });
}

class _FakeClient implements AiResearchClient {
  @override
  Future<Result<AiResearchConfig>> fetchConfig() async {
    return const Result.ok(AiResearchConfig(ollamaReachable: true));
  }

  @override
  Future<Result<AiResearchResponse>> research({
    required String query,
    String? model,
    List<AiChatMessage> history = const <AiChatMessage>[],
    int? maxSteps,
  }) async {
    return const Result.ok(AiResearchResponse(answer: 'ok'));
  }

  @override
  Stream<AiResearchStreamEvent> researchStream({
    required String query,
    String? model,
    List<AiChatMessage> history = const <AiChatMessage>[],
    int? maxSteps,
  }) async* {
    yield const AiResearchDoneEvent(AiResearchResponse(answer: 'ok'));
  }
}
