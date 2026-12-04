import 'dart:convert';

import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';

import 'models.dart';

/// Interface implemented by typed AI research [Failure] classes that carry
/// Elder's machine-readable error code (such as `OLLAMA_UNAVAILABLE`).
abstract interface class AiErrorCoded {
  /// Machine-readable error code parsed from the backend error envelope.
  String get errorCode;
}

/// Server failure indicating the backend's Ollama inference service is
/// unreachable (`OLLAMA_UNAVAILABLE`).
class OllamaUnavailableFailure extends ServerFailure implements AiErrorCoded {
  /// Creates an Ollama-unavailable failure with [statusCode] and [message].
  const OllamaUnavailableFailure(super.statusCode, super.message);

  @override
  String get errorCode => 'OLLAMA_UNAVAILABLE';
}

/// Server failure indicating an upstream MCP tool server is unavailable
/// (`MCP_UNAVAILABLE`).
class McpUnavailableFailure extends ServerFailure implements AiErrorCoded {
  /// Creates an MCP-unavailable failure with [statusCode] and [message].
  const McpUnavailableFailure(super.statusCode, super.message);

  @override
  String get errorCode => 'MCP_UNAVAILABLE';
}

/// Server failure indicating the caller hit the AI research rate limit
/// (`RATE_LIMITED`).
class AiRateLimitedFailure extends ServerFailure implements AiErrorCoded {
  /// Creates a rate-limited failure with [statusCode] and [message].
  const AiRateLimitedFailure(super.statusCode, super.message);

  @override
  String get errorCode => 'RATE_LIMITED';
}

/// Server failure indicating too many concurrent AI research runs are active
/// (`TOO_MANY_CONCURRENT`).
class AiTooManyConcurrentFailure extends ServerFailure implements AiErrorCoded {
  /// Creates a concurrency-limit failure with [statusCode] and [message].
  const AiTooManyConcurrentFailure(super.statusCode, super.message);

  @override
  String get errorCode => 'TOO_MANY_CONCURRENT';
}

/// Authorization failure indicating the authenticated caller lacks permission
/// to run AI research (`FORBIDDEN`).
class AiForbiddenFailure extends AuthFailure implements AiErrorCoded {
  /// Creates a forbidden failure with [statusCode] and [message].
  const AiForbiddenFailure(super.statusCode, super.message);

  @override
  String get errorCode => 'FORBIDDEN';
}

/// Authorization failure indicating an active tenant header/claim is required
/// (`TENANT_REQUIRED`).
class AiTenantRequiredFailure extends AuthFailure implements AiErrorCoded {
  /// Creates a tenant-required failure with [statusCode] and [message].
  const AiTenantRequiredFailure(super.statusCode, super.message);

  @override
  String get errorCode => 'TENANT_REQUIRED';
}

/// Validation failure indicating the AI research request payload was rejected
/// (`INVALID_REQUEST`).
class AiInvalidRequestFailure extends ValidationFailure
    implements AiErrorCoded {
  /// Creates an invalid-request validation failure for [field] and [message].
  const AiInvalidRequestFailure(super.field, super.message);

  @override
  String get errorCode => 'INVALID_REQUEST';
}

/// Auth failure carrying an unrecognized backend `"error"` code on 401/403
/// responses.
class AiAuthErrorFailure extends AuthFailure implements AiErrorCoded {
  /// Creates an AI auth failure preserving [statusCode], [errorCode], and
  /// [message].
  const AiAuthErrorFailure(super.statusCode, this.errorCode, super.message);

  @override
  final String errorCode;
}

/// Server failure carrying an unrecognized backend `"error"` code on non-2xx
/// responses.
class AiServerErrorFailure extends ServerFailure implements AiErrorCoded {
  /// Creates an AI server failure preserving [statusCode], [errorCode], and
  /// [message].
  const AiServerErrorFailure(super.statusCode, this.errorCode, super.message);

  @override
  final String errorCode;
}

/// Contract for querying AI research backend configuration and executing
/// tool-assisted research prompts.
abstract interface class AiResearchClient {
  /// Fetches AI research availability, configured models, and MCP tool counts.
  Future<Result<AiResearchConfig>> fetchConfig();

  /// Submits a research [query] with optional [model] selection, prior
  /// conversation [history], and [maxSteps] cap.
  Future<Result<AiResearchResponse>> research({
    required String query,
    String? model,
    List<AiChatMessage> history = const <AiChatMessage>[],
    int? maxSteps,
  });

  /// Streams incremental status updates, tool steps, partial answer tokens,
  /// and the final [AiResearchResponse] (or terminal [Failure]) for [query].
  Stream<AiResearchStreamEvent> researchStream({
    required String query,
    String? model,
    List<AiChatMessage> history = const <AiChatMessage>[],
    int? maxSteps,
  });
}

/// HTTP [AiResearchClient] backed by [PenguinApiClient], handling Elder's
/// `{"error": "<CODE>", "message": "<text>"}` error envelopes, SSE streaming,
/// and long LLM timeouts.
class HttpAiResearchClient implements AiResearchClient {
  /// Creates an HTTP AI research client over [api] with configurable
  /// [configPath], [researchPath], [streamPath], blocking [timeout]
  /// (default 120s), [streamConnectTimeout] (default 30s), and
  /// [streamIdleTimeout] (default 60s).
  const HttpAiResearchClient({
    required this.api,
    this.configPath = defaultConfigPath,
    this.researchPath = defaultResearchPath,
    this.streamPath = defaultStreamPath,
    this.timeout = defaultTimeout,
    this.streamConnectTimeout = defaultStreamConnectTimeout,
    this.streamIdleTimeout = defaultStreamIdleTimeout,
  });

  /// Default endpoint path for fetching AI research configuration.
  static const String defaultConfigPath = '/api/v1/search/ai-research/config';

  /// Default endpoint path for submitting blocking AI research queries.
  static const String defaultResearchPath = '/api/v1/search/ai-research';

  /// Default endpoint path for submitting streamed AI research queries (SSE).
  static const String defaultStreamPath = '/api/v1/search/ai-research/stream';

  /// Default per-request timeout covering multi-step MCP + Ollama runs.
  static const Duration defaultTimeout = Duration(seconds: 120);

  /// Default timeout waiting for the SSE response headers to open.
  static const Duration defaultStreamConnectTimeout = Duration(seconds: 30);

  /// Default max idle gap permitted between SSE frames (15s keepalive pings).
  static const Duration defaultStreamIdleTimeout = Duration(seconds: 60);

  /// Shared API client carrying auth, retry, trace, and sanitized logging
  /// middleware.
  final PenguinApiClient api;

  /// Endpoint path used by [fetchConfig].
  final String configPath;

  /// Endpoint path used by [research].
  final String researchPath;

  /// Endpoint path used by [researchStream].
  final String streamPath;

  /// Maximum duration awaited for blocking requests before timing out.
  final Duration timeout;

  /// Maximum duration awaited for SSE stream headers before timing out.
  final Duration streamConnectTimeout;

  /// Maximum idle duration permitted between SSE chunks before timing out.
  final Duration streamIdleTimeout;

  @override
  Future<Result<AiResearchConfig>> fetchConfig() async {
    final result = await api.get<_DecodedPayload<AiResearchConfig>>(
      configPath,
      timeout: timeout,
      onErrorResponse: parseErrorResponse,
      decode: (json) => _decodeWithErrorEnvelope<AiResearchConfig>(
        json,
        AiResearchConfig.fromJson,
      ),
    );
    return _unwrapDecoded(result);
  }

  @override
  Future<Result<AiResearchResponse>> research({
    required String query,
    String? model,
    List<AiChatMessage> history = const <AiChatMessage>[],
    int? maxSteps,
  }) async {
    final built = _validateAndBuildPayload(
      query: query,
      model: model,
      history: history,
      maxSteps: maxSteps,
    );
    if (built.error != null) {
      return Result.err(built.error!);
    }

    final result = await api.post<_DecodedPayload<AiResearchResponse>>(
      researchPath,
      body: built.payload!,
      timeout: timeout,
      onErrorResponse: parseErrorResponse,
      decode: (json) => _decodeWithErrorEnvelope<AiResearchResponse>(
        json,
        AiResearchResponse.fromJson,
      ),
    );
    return _unwrapDecoded(result);
  }

  @override
  Stream<AiResearchStreamEvent> researchStream({
    required String query,
    String? model,
    List<AiChatMessage> history = const <AiChatMessage>[],
    int? maxSteps,
  }) async* {
    final built = _validateAndBuildPayload(
      query: query,
      model: model,
      history: history,
      maxSteps: maxSteps,
    );
    if (built.error != null) {
      yield AiResearchErrorEvent(built.error!);
      return;
    }

    final opened = await api.postSse(
      streamPath,
      body: built.payload!,
      connectTimeout: streamConnectTimeout,
      idleTimeout: streamIdleTimeout,
      onErrorResponse: parseErrorResponse,
    );

    Stream<SseEvent>? sseStream;
    Failure? openFailure;
    opened.fold(
      (stream) => sseStream = stream,
      (failure) => openFailure = failure,
    );

    if (openFailure != null) {
      final failure = openFailure!;
      if (failure is ServerFailure &&
          (failure.statusCode == 404 || failure.statusCode == 405)) {
        final fallback = await research(
          query: query,
          model: model,
          history: history,
          maxSteps: maxSteps,
        );
        yield fallback.fold(AiResearchDoneEvent.new, AiResearchErrorEvent.new);
        return;
      }
      yield AiResearchErrorEvent(failure);
      return;
    }

    var completed = false;
    try {
      await for (final frame in sseStream!) {
        if (frame.event == 'ping') {
          continue;
        }
        final rawData = frame.data.trim();
        if (rawData.isEmpty) {
          continue;
        }
        Object? decoded;
        try {
          decoded = jsonDecode(rawData);
        } on FormatException {
          if (frame.event == 'error') {
            completed = true;
            yield AiResearchErrorEvent(
              AiServerErrorFailure(500, 'STREAM_ERROR', rawData),
            );
            return;
          }
          if (frame.event == 'done') {
            completed = true;
            yield const AiResearchErrorEvent(
              AiServerErrorFailure(
                502,
                'STREAM_DECODE_ERROR',
                'AI research stream returned malformed completion payload.',
              ),
            );
            return;
          }
          continue;
        }

        switch (frame.event) {
          case 'status':
            final event = _parseStatusEvent(decoded);
            if (event != null) {
              yield event;
            }
          case 'step':
            final event = _parseStepEvent(decoded);
            if (event != null) {
              yield event;
            }
          case 'token':
            final event = _parseTokenEvent(decoded);
            if (event != null) {
              yield event;
            }
          case 'done':
            completed = true;
            yield _parseDoneEvent(decoded);
            return;
          case 'error':
            completed = true;
            yield AiResearchErrorEvent(_parseStreamErrorPayload(decoded));
            return;
          default:
            continue;
        }
      }
    } catch (e, st) {
      completed = true;
      yield AiResearchErrorEvent(mapFailure(e, stackTrace: st));
      return;
    }

    if (!completed) {
      yield const AiResearchErrorEvent(
        AiServerErrorFailure(
          502,
          'STREAM_INCOMPLETE',
          'AI research stream ended unexpectedly before completion.',
        ),
      );
    }
  }

  static ({Map<String, Object?>? payload, Failure? error})
  _validateAndBuildPayload({
    required String query,
    String? model,
    required List<AiChatMessage> history,
    int? maxSteps,
  }) {
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty) {
      return (
        payload: null,
        error: const AiInvalidRequestFailure(
          'query',
          'Query must not be empty.',
        ),
      );
    }
    if (maxSteps != null && maxSteps <= 0) {
      return (
        payload: null,
        error: const AiInvalidRequestFailure(
          'max_steps',
          'maxSteps must be positive.',
        ),
      );
    }

    final historyEntries = <Map<String, Object?>>[
      for (final message in history)
        if (!message.hasError || message.content.trim().isNotEmpty)
          message.toHistoryJson(),
    ];

    return (
      payload: <String, Object?>{
        'query': trimmedQuery,
        if (model != null && model.trim().isNotEmpty) 'model': model.trim(),
        if (historyEntries.isNotEmpty) 'history': historyEntries,
        'max_steps': ?maxSteps,
      },
      error: null,
    );
  }

  static AiResearchStatusEvent? _parseStatusEvent(Object? decoded) {
    if (decoded is! Map<Object?, Object?>) {
      return null;
    }
    final rawMessage = decoded['message'];
    if (rawMessage is! String || rawMessage.trim().isEmpty) {
      return null;
    }
    final rawStep = decoded['step'];
    final step = rawStep is int ? rawStep : 0;
    return AiResearchStatusEvent(message: rawMessage.trim(), step: step);
  }

  static AiResearchStepEvent? _parseStepEvent(Object? decoded) {
    try {
      return AiResearchStepEvent(AiToolStep.fromJson(_asJsonObject(decoded)));
    } on FormatException {
      return null;
    }
  }

  static AiResearchTokenEvent? _parseTokenEvent(Object? decoded) {
    if (decoded is! Map<Object?, Object?>) {
      return null;
    }
    final delta = decoded['delta'];
    if (delta is String && delta.isNotEmpty) {
      return AiResearchTokenEvent(delta);
    }
    return null;
  }

  static AiResearchStreamEvent _parseDoneEvent(Object? decoded) {
    try {
      return AiResearchDoneEvent(
        AiResearchResponse.fromJson(_asJsonObject(decoded)),
      );
    } on FormatException {
      return const AiResearchErrorEvent(
        AiServerErrorFailure(
          502,
          'STREAM_DECODE_ERROR',
          'AI research stream returned malformed completion payload.',
        ),
      );
    }
  }

  static Failure _parseStreamErrorPayload(Object? decoded) {
    var statusCode = 503;
    if (decoded is Map<Object?, Object?>) {
      final rawErr = decoded['error'];
      final code = rawErr is String ? rawErr.trim().toUpperCase() : '';
      statusCode = switch (code) {
        'FORBIDDEN' || 'TENANT_REQUIRED' => 403,
        'RATE_LIMITED' || 'TOO_MANY_CONCURRENT' => 429,
        'INVALID_REQUEST' => 400,
        'OLLAMA_UNAVAILABLE' || 'MCP_UNAVAILABLE' => 503,
        _ => 500,
      };
    }
    return parseErrorResponse(statusCode, decoded) ??
        const AiServerErrorFailure(
          500,
          'STREAM_ERROR',
          'AI research stream failed.',
        );
  }

  /// Parses Elder's `{"error": "<CODE>", "message": "<text>"}` error payload
  /// into a typed [Failure], returning `null` if [json] does not carry an
  /// error envelope so [PenguinApiClient] falls back to `mapFailure`.
  static Failure? parseErrorResponse(int statusCode, Object? json) {
    if (json is! Map<Object?, Object?>) {
      return null;
    }
    final rawError = json['error'];
    final rawMessage = json['message'];
    final errorCode = rawError is String ? rawError.trim().toUpperCase() : '';
    final detail = rawMessage is String ? rawMessage.trim() : '';

    if (errorCode.isEmpty && detail.isEmpty) {
      return null;
    }

    if (errorCode.isEmpty) {
      if (statusCode == 401 || statusCode == 403) {
        return AuthFailure(statusCode, detail);
      }
      return ServerFailure(statusCode, detail);
    }

    return switch (errorCode) {
      'OLLAMA_UNAVAILABLE' => OllamaUnavailableFailure(
        statusCode,
        detail.isNotEmpty ? detail : 'Ollama service is unavailable.',
      ),
      'MCP_UNAVAILABLE' => McpUnavailableFailure(
        statusCode,
        detail.isNotEmpty ? detail : 'MCP tool service is unavailable.',
      ),
      'RATE_LIMITED' => AiRateLimitedFailure(
        statusCode,
        detail.isNotEmpty ? detail : 'AI research rate limit exceeded.',
      ),
      'TOO_MANY_CONCURRENT' => AiTooManyConcurrentFailure(
        statusCode,
        detail.isNotEmpty
            ? detail
            : 'Too many concurrent AI research requests.',
      ),
      'FORBIDDEN' => AiForbiddenFailure(
        statusCode,
        detail.isNotEmpty
            ? detail
            : 'You do not have permission to run AI research.',
      ),
      'TENANT_REQUIRED' => AiTenantRequiredFailure(
        statusCode,
        detail.isNotEmpty
            ? detail
            : 'An active tenant is required for AI research.',
      ),
      'INVALID_REQUEST' => AiInvalidRequestFailure(
        _extractField(json),
        detail.isNotEmpty ? detail : 'Invalid AI research request.',
      ),
      _ when statusCode == 401 || statusCode == 403 => AiAuthErrorFailure(
        statusCode,
        errorCode,
        detail.isNotEmpty ? detail : errorCode,
      ),
      _ => AiServerErrorFailure(
        statusCode,
        errorCode,
        detail.isNotEmpty ? detail : errorCode,
      ),
    };
  }

  static String _extractField(Map<Object?, Object?> json) {
    final field = json['field'];
    if (field is String && field.trim().isNotEmpty) {
      return field.trim();
    }
    return 'query';
  }

  static _DecodedPayload<T> _decodeWithErrorEnvelope<T>(
    Object? json,
    T Function(Map<String, Object?>) fromJson,
  ) {
    final map = _asJsonObject(json);
    final rawError = map['error'];
    if (rawError is String && rawError.trim().isNotEmpty) {
      final failure = parseErrorResponse(200, map);
      if (failure != null) {
        return _DecodedError<T>(failure);
      }
    }
    return _DecodedOk<T>(fromJson(map));
  }

  static Result<T> _unwrapDecoded<T>(Result<_DecodedPayload<T>> result) {
    return result.fold(
      (decoded) => switch (decoded) {
        _DecodedOk<T>(:final value) => Result.ok(value),
        _DecodedError<T>(:final failure) => Result.err(failure),
      },
      Result.err,
    );
  }

  static Map<String, Object?> _asJsonObject(Object? json) {
    if (json is Map<String, Object?>) {
      return json;
    }
    if (json is Map<Object?, Object?>) {
      final typed = <String, Object?>{};
      for (final entry in json.entries) {
        final key = entry.key;
        if (key is! String) {
          throw const FormatException('Expected string keys in JSON object');
        }
        typed[key] = entry.value;
      }
      return typed;
    }
    throw const FormatException('Expected a JSON object');
  }
}

sealed class _DecodedPayload<T> {
  const _DecodedPayload();
}

final class _DecodedOk<T> extends _DecodedPayload<T> {
  const _DecodedOk(this.value);

  final T value;
}

final class _DecodedError<T> extends _DecodedPayload<T> {
  const _DecodedError(this.failure);

  final Failure failure;
}
