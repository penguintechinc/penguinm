import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:penguin_core/penguin_core.dart';
import 'client_version_info.dart';
import 'failure_mapper.dart';
import 'retry_policy.dart';
import 'middleware/auth_client.dart';
import 'middleware/request_replay.dart';
import 'middleware/retry_client.dart';
import 'middleware/sanitized_log_client.dart';
import 'middleware/trace_client.dart';
import 'sse.dart';

/// Shared product-API client for every penguinm app: a `package:http`
/// middleware chain (auth with refresh-and-replay, retry with exponential
/// backoff, tracing, sanitized logging) returning [Result]-typed responses.
/// Observes requests through [MetricsSink] and [TraceSink] without depending
/// on telemetry directly.
class PenguinApiClient {
  /// Creates a client wrapping [inner] (defaults to `http.Client()`) with
  /// middleware layers: [AuthClient] → [RetryClient] → [TraceClient] →
  /// [SanitizedLogClient]. All dependencies are injectable for testing.
  PenguinApiClient({
    required AppConfig config,
    required TokenProvider tokens,
    MetricsSink metrics = const NoopMetricsSink(),
    TraceSink traces = const NoopTraceSink(),
    PenguinLogger? log,
    RetryPolicy retry = const RetryPolicy(),
    http.Client? inner,
    this._timeout = const Duration(seconds: 15),
  }) : _baseUrl = config.apiBaseUrl {
    final effectiveInner = inner ?? http.Client();

    // Build middleware chain (outermost first, per spec §4.4):
    // SanitizedLogClient(TraceClient(RetryClient(AuthClient(inner)))).
    // Auth sits closest to the network so every retry attempt carries a
    // fresh token; retry wraps auth so a whole auth-refresh-replay cycle
    // counts as a single attempt; trace spans (and their traceparent)
    // wrap the full retry sequence; logging is outermost so it always
    // sees the final outcome.
    final authed = AuthClient(inner: effectiveInner, tokens: tokens);
    final retried = RetryClient(inner: authed, policy: retry);
    final traced = TraceClient(
      inner: retried,
      traces: traces,
      metrics: metrics,
    );
    _client = SanitizedLogClient(inner: traced, log: log);
  }

  /// How long to wait for a response before treating the request as a
  /// [NetworkFailure] (via [TimeoutException]).
  final Duration _timeout;
  late Uri _baseUrl;
  late http.Client _client;

  /// The composed middleware chain.
  http.Client get client => _client;

  /// The current API base URL used to resolve relative request paths.
  Uri get baseUrl => _baseUrl;

  /// Updates the API base URL (e.g., for Gazer's domain switcher), affecting
  /// all subsequent requests.
  void setBaseUrl(Uri url) {
    _baseUrl = url;
  }

  /// Closes the underlying HTTP client chain and releases any open resources.
  void close() {
    _client.close();
  }

  /// Sends a `GET` request to [path], decoding the JSON response via [decode].
  ///
  /// [query] parameters are merged with any existing query parameters on
  /// [path], omitting `null` entries and expanding [Iterable] values into
  /// repeated keys. Optional [headers], a per-request [timeout] override, and
  /// an [onErrorResponse] hook for custom non-2xx [Failure] mapping may also
  /// be provided.
  Future<Result<T>> get<T>(
    String path, {
    Map<String, Object?>? query,
    Map<String, String>? headers,
    Duration? timeout,
    Failure? Function(int statusCode, Object? json)? onErrorResponse,
    required T Function(Object? json) decode,
  }) async {
    return _request<T>(
      'GET',
      path,
      query: query,
      headers: headers,
      timeout: timeout,
      onErrorResponse: onErrorResponse,
      decode: decode,
    );
  }

  /// Sends a `POST` request to [path] with [body], decoding the response via
  /// [decode].
  ///
  /// [idempotencyKey] (if provided) enables retry safety. Optional [headers],
  /// a per-request [timeout] override, and an [onErrorResponse] hook for
  /// custom non-2xx [Failure] mapping may also be provided.
  Future<Result<T>> post<T>(
    String path, {
    Object? body,
    String? idempotencyKey,
    Map<String, String>? headers,
    Duration? timeout,
    Failure? Function(int statusCode, Object? json)? onErrorResponse,
    required T Function(Object? json) decode,
  }) async {
    return _request<T>(
      'POST',
      path,
      body: body,
      idempotencyKey: idempotencyKey,
      headers: headers,
      timeout: timeout,
      onErrorResponse: onErrorResponse,
      decode: decode,
    );
  }

  /// Sends a `PUT` request to [path] with [body], decoding the response via
  /// [decode].
  ///
  /// [idempotencyKey] (if provided) enables retry safety. Optional [headers],
  /// a per-request [timeout] override, and an [onErrorResponse] hook for
  /// custom non-2xx [Failure] mapping may also be provided.
  Future<Result<T>> put<T>(
    String path, {
    Object? body,
    String? idempotencyKey,
    Map<String, String>? headers,
    Duration? timeout,
    Failure? Function(int statusCode, Object? json)? onErrorResponse,
    required T Function(Object? json) decode,
  }) async {
    return _request<T>(
      'PUT',
      path,
      body: body,
      idempotencyKey: idempotencyKey,
      headers: headers,
      timeout: timeout,
      onErrorResponse: onErrorResponse,
      decode: decode,
    );
  }

  /// Sends a `PATCH` request to [path] with [body], decoding the response
  /// via [decode].
  ///
  /// [idempotencyKey] (if provided) enables retry safety — like POST/PUT,
  /// [RetryPolicy] treats PATCH as non-idempotent by default and never retries
  /// it without one. Optional [headers], a per-request [timeout] override, and
  /// an [onErrorResponse] hook for custom non-2xx [Failure] mapping may also
  /// be provided.
  Future<Result<T>> patch<T>(
    String path, {
    Object? body,
    String? idempotencyKey,
    Map<String, String>? headers,
    Duration? timeout,
    Failure? Function(int statusCode, Object? json)? onErrorResponse,
    required T Function(Object? json) decode,
  }) async {
    return _request<T>(
      'PATCH',
      path,
      body: body,
      idempotencyKey: idempotencyKey,
      headers: headers,
      timeout: timeout,
      onErrorResponse: onErrorResponse,
      decode: decode,
    );
  }

  /// Sends a `DELETE` request to [path], decoding the response via [decode].
  ///
  /// [idempotencyKey] (if provided) enables retry safety. Optional [headers],
  /// a per-request [timeout] override, and an [onErrorResponse] hook for
  /// custom non-2xx [Failure] mapping may also be provided.
  Future<Result<T>> delete<T>(
    String path, {
    String? idempotencyKey,
    Map<String, String>? headers,
    Duration? timeout,
    Failure? Function(int statusCode, Object? json)? onErrorResponse,
    required T Function(Object? json) decode,
  }) async {
    return _request<T>(
      'DELETE',
      path,
      idempotencyKey: idempotencyKey,
      headers: headers,
      timeout: timeout,
      onErrorResponse: onErrorResponse,
      decode: decode,
    );
  }

  /// Fetches client version info from `GET /api/v1/client/version`,
  /// typically used for in-app update checks.
  Future<Result<ClientVersionInfo>> fetchClientVersion() async {
    return get(
      '/api/v1/client/version',
      decode: (json) {
        if (json is! Map<String, Object?>) {
          throw FormatException('Expected a JSON object');
        }
        return ClientVersionInfo.fromJson(json);
      },
    );
  }

  /// Sends a `POST` request expecting an incremental Server-Sent Events (SSE)
  /// response stream from [path].
  ///
  /// Uses [connectTimeout] (defaulting to the client timeout) only while
  /// opening the response headers and reading any non-2xx error body; once a
  /// 2xx response opens, returns a decoded `Stream<SseEvent>` bounded per chunk
  /// by [idleTimeout]. Non-2xx JSON payloads are forwarded to
  /// [onErrorResponse] before falling back to [mapFailure].
  Future<Result<Stream<SseEvent>>> postSse(
    String path, {
    Map<String, Object?>? query,
    Object? body,
    Map<String, String>? headers,
    Duration? connectTimeout,
    Duration? idleTimeout,
    Failure? Function(int statusCode, Object? json)? onErrorResponse,
  }) async {
    try {
      final request = _buildHttpRequest(
        'POST',
        path,
        query: query,
        body: body,
        headers: headers,
      );
      if (!_hasHeaderIgnoreCase(request.headers, 'accept')) {
        request.headers['accept'] = 'text/event-stream';
      }
      if (!_hasHeaderIgnoreCase(request.headers, 'cache-control')) {
        request.headers['cache-control'] = 'no-cache';
      }

      final effectiveConnectTimeout = connectTimeout ?? _timeout;
      final deadline = Stopwatch()..start();
      final response = await _sendWithTimeout(request, effectiveConnectTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final remaining = effectiveConnectTimeout - deadline.elapsed;
        final responseBody = await _readBodyWithTimeout(
          response,
          remaining,
          effectiveConnectTimeout,
        );
        return _buildErrorResult<Stream<SseEvent>>(
          response,
          responseBody,
          onErrorResponse,
        );
      }

      return Result.ok(
        parseSseStream(response.stream, idleTimeout: idleTimeout),
      );
    } catch (e, st) {
      return Result.err(mapFailure(e, stackTrace: st));
    }
  }

  /// Internal request handler for all HTTP methods.
  Future<Result<T>> _request<T>(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? body,
    String? idempotencyKey,
    Map<String, String>? headers,
    Duration? timeout,
    Failure? Function(int statusCode, Object? json)? onErrorResponse,
    required T Function(Object? json) decode,
  }) async {
    try {
      final request = _buildHttpRequest(
        method,
        path,
        query: query,
        body: body,
        idempotencyKey: idempotencyKey,
        headers: headers,
      );

      // Apply effective timeout across both send() and reading the body stream.
      final effectiveTimeout = timeout ?? _timeout;
      final deadline = Stopwatch()..start();
      final response = await _sendWithTimeout(request, effectiveTimeout);

      final remaining = effectiveTimeout - deadline.elapsed;
      final responseBody = await _readBodyWithTimeout(
        response,
        remaining,
        effectiveTimeout,
      );

      // Non-2xx responses are errors
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return _buildErrorResult<T>(response, responseBody, onErrorResponse);
      }

      final json = _tryDecodeJson(responseBody);

      // Decode the response with the user's decoder
      try {
        final decoded = decode(json);
        return Result.ok(decoded);
      } catch (e, st) {
        // Never interpolate the raw exception into the failure: a decode
        // error (e.g. FormatException) commonly echoes a snippet of the
        // response body, which can carry PII or secrets. Surface only a
        // fixed message plus the exception's type; the original exception
        // stays reachable via `cause.original` for callers that need it
        // (never through `cause.toString()`/`Failure.message`, both of
        // which stay safe).
        return Result.err(UnknownFailure(_UndecodableResponse(e), st));
      }
    } catch (e, st) {
      final failure = mapFailure(e, stackTrace: st);
      return Result.err(failure);
    }
  }

  http.Request _buildHttpRequest(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? body,
    String? idempotencyKey,
    Map<String, String>? headers,
  }) {
    final url = _buildUrl(path, query);
    final request = http.Request(method, url);

    if (headers != null) {
      request.headers.addAll(headers);
    }
    if (idempotencyKey != null) {
      request.headers['idempotency-key'] = idempotencyKey;
    }

    // Add body (JSON-encoded); only set content-type when sending a body.
    if (body != null) {
      if (!_hasHeaderIgnoreCase(request.headers, 'content-type')) {
        request.headers['content-type'] = 'application/json';
      }
      request.body = jsonEncode(body);
    }

    return request;
  }

  bool _hasHeaderIgnoreCase(Map<String, String> headers, String name) {
    final target = name.toLowerCase();
    return headers.keys.any((key) => key.toLowerCase() == target);
  }

  Future<http.StreamedResponse> _sendWithTimeout(
    http.Request request,
    Duration effectiveTimeout,
  ) {
    var timedOut = false;
    final sendFuture = _client.send(request);
    unawaited(
      sendFuture.then<void>((lateResponse) {
        if (timedOut) {
          return discardResponseStream(lateResponse);
        }
      }, onError: (Object _, StackTrace _) {}),
    );

    return sendFuture.timeout(
      effectiveTimeout,
      onTimeout: () {
        timedOut = true;
        throw TimeoutException('Request timeout', effectiveTimeout);
      },
    );
  }

  Object? _tryDecodeJson(String responseBody) {
    if (responseBody.isEmpty) {
      return null;
    }
    try {
      return jsonDecode(responseBody);
    } catch (_) {
      // If body is not JSON, just use the raw string
      return responseBody;
    }
  }

  Result<T> _buildErrorResult<T>(
    http.StreamedResponse response,
    String responseBody,
    Failure? Function(int statusCode, Object? json)? onErrorResponse,
  ) {
    final json = _tryDecodeJson(responseBody);
    final customFailure = onErrorResponse?.call(response.statusCode, json);
    if (customFailure != null) {
      return Result.err(customFailure);
    }
    final failure = mapFailure(
      Exception('HTTP ${response.statusCode}'),
      response: response,
    );
    return Result.err(failure);
  }

  /// Resolves [path] against [_baseUrl] and merges [query], omitting `null`
  /// entries and expanding [Iterable] values into repeated query parameters.
  Uri _buildUrl(String path, Map<String, Object?>? query) {
    final url = _baseUrl.resolve(path);
    if (query == null || query.isEmpty) {
      return url;
    }

    final merged = <String, dynamic>{
      for (final entry in url.queryParametersAll.entries)
        entry.key: entry.value,
    };

    for (final entry in query.entries) {
      final value = entry.value;
      if (value == null) {
        continue;
      }
      if (value is Iterable<Object?>) {
        final values = <String>[
          for (final item in value)
            if (item != null) item.toString(),
        ];
        if (values.isNotEmpty) {
          merged[entry.key] = values;
        }
      } else {
        merged[entry.key] = value.toString();
      }
    }

    if (merged.isEmpty) {
      return url;
    }
    return url.replace(queryParameters: merged);
  }

  /// Reads and UTF-8 decodes [response.stream] within [remaining], cancelling
  /// the stream subscription if the deadline elapses first.
  Future<String> _readBodyWithTimeout(
    http.StreamedResponse response,
    Duration remaining,
    Duration effectiveTimeout,
  ) {
    if (remaining <= Duration.zero) {
      unawaited(discardResponseStream(response));
      return Future<String>.error(
        TimeoutException('Request timeout', effectiveTimeout),
      );
    }

    final completer = Completer<String>();
    final buffer = StringBuffer();
    final stringSink = StringConversionSink.fromStringSink(buffer);
    final byteSink = utf8.decoder.startChunkedConversion(stringSink);

    late final StreamSubscription<List<int>> subscription;
    final timer = Timer(remaining, () {
      unawaited(_cancelQuietly(subscription));
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('Request timeout', effectiveTimeout),
        );
      }
    });

    subscription = response.stream.listen(
      (chunk) {
        try {
          byteSink.add(chunk);
        } catch (e, st) {
          timer.cancel();
          unawaited(_cancelQuietly(subscription));
          if (!completer.isCompleted) {
            completer.completeError(e, st);
          }
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        timer.cancel();
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
      onDone: () {
        timer.cancel();
        try {
          byteSink.close();
          if (!completer.isCompleted) {
            completer.complete(buffer.toString());
          }
        } catch (e, st) {
          if (!completer.isCompleted) {
            completer.completeError(e, st);
          }
        }
      },
      cancelOnError: true,
    );

    return completer.future;
  }

  Future<void> _cancelQuietly(
    StreamSubscription<List<int>> subscription,
  ) async {
    try {
      await subscription.cancel();
    } catch (_) {
      // Ignore cleanup errors after timeout/decode failure.
    }
  }
}

/// Wraps a `decode` callback failure so [UnknownFailure.message] (derived
/// from `cause.toString()` in `penguin_core`) never embeds the original
/// exception's text — only its type. The real exception is kept on
/// [original] for callers that explicitly want it, but is never surfaced
/// through [toString].
class _UndecodableResponse {
  const _UndecodableResponse(this.original);

  /// The original exception thrown by the `decode` callback.
  final Object original;

  @override
  String toString() =>
      'Response could not be decoded (${original.runtimeType})';
}
