/// PenguinApiClient over package:http with AuthClient/RetryClient/TraceClient
/// middleware; observes requests through penguin_core's MetricsSink/TraceSink.
library;

export 'src/api/client.dart' show PenguinApiClient;
export 'src/api/client_version_info.dart' show ClientVersionInfo;
export 'src/api/failure_mapper.dart' show mapFailure;
export 'src/api/pagination.dart' show PagedResult, parseFlexibleDateTime;
export 'src/api/retry_policy.dart' show RetryPolicy;
export 'src/api/middleware/auth_client.dart' show AuthClient;
export 'src/api/middleware/retry_client.dart' show RetryClient;
export 'src/api/middleware/trace_client.dart' show TraceClient;
export 'src/api/middleware/sanitized_log_client.dart' show SanitizedLogClient;
export 'src/api/providers.dart' show apiClientProvider;
export 'src/api/sse.dart' show SseEvent, parseSseStream;
