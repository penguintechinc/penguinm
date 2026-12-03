import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_api/penguin_api.dart';

import 'ai_research_client.dart';

/// Riverpod provider supplying the shared [AiResearchClient], defaulting to an
/// [HttpAiResearchClient] backed by [apiClientProvider]. Tests and apps can
/// override this provider with a custom implementation or fake.
final Provider<AiResearchClient> aiResearchClientProvider =
    Provider<AiResearchClient>(
      (ref) => HttpAiResearchClient(api: ref.watch(apiClientProvider)),
    );
