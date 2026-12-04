import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';

void main() {
  group('SseEvent', () {
    test('supports value equality, hashCode, and toString', () {
      const a = SseEvent(event: 'token', data: '{"delta":"hi"}');
      const b = SseEvent(event: 'token', data: '{"delta":"hi"}');
      const c = SseEvent(event: 'done', data: '{"delta":"hi"}');

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
      expect(a.toString(), 'SseEvent(event: token, data: {"delta":"hi"})');
    });
  });

  group('parseSseStream', () {
    test(
      'decodes multi-frame SSE including ping, CRLF, leading spaces, comments, and multi-line data',
      () async {
        const raw =
            ': keepalive comment\r\n'
            'id: 1\r\n'
            'event: status\r\n'
            'data: {"message":"Thinking...","step":1}\r\n'
            '\r\n'
            'event: ping\r\n'
            'data: {"ts":1.2}\r\n'
            '\r\n'
            'data: first line\n'
            'data:  leading space kept\n'
            'data:without space\n'
            '\n'
            'event:\n'
            'data: {"fallback":true}\n'
            '\n'
            'event: token\n'
            'data: {"delta":"€"}\n'
            '\n'
            'event: done\n'
            'data: {"answer":"ok"}'; // Trailing frame without blank line.

        final allBytes = utf8.encode(raw);
        // Split across arbitrary tiny byte boundaries (including multi-byte UTF-8 '€').
        final chunks = <List<int>>[];
        for (var i = 0; i < allBytes.length; i += 2) {
          final end = (i + 2 <= allBytes.length) ? i + 2 : allBytes.length;
          chunks.add(allBytes.sublist(i, end));
        }

        final events = await parseSseStream(
          Stream<List<int>>.fromIterable(chunks),
        ).toList();

        expect(events, const <SseEvent>[
          SseEvent(event: 'status', data: '{"message":"Thinking...","step":1}'),
          SseEvent(event: 'ping', data: '{"ts":1.2}'),
          SseEvent(
            event: 'message',
            data: 'first line\n leading space kept\nwithout space',
          ),
          SseEvent(event: 'message', data: '{"fallback":true}'),
          SseEvent(event: 'token', data: '{"delta":"€"}'),
          SseEvent(event: 'done', data: '{"answer":"ok"}'),
        ]);
      },
    );

    test(
      'resets idleTimeout when ping chunks arrive and fails when stream stalls',
      () async {
        final okController = StreamController<List<int>>();
        final okFuture = parseSseStream(
          okController.stream,
          idleTimeout: const Duration(milliseconds: 120),
        ).toList();

        okController.add(utf8.encode('event: ping\ndata: {"ts":1}\n\n'));
        await Future<void>.delayed(const Duration(milliseconds: 55));
        okController.add(utf8.encode('event: ping\ndata: {"ts":2}\n\n'));
        await Future<void>.delayed(const Duration(milliseconds: 55));
        okController.add(utf8.encode('event: done\ndata: {"answer":"ok"}\n\n'));
        await okController.close();

        final okEvents = await okFuture;
        expect(okEvents.map((e) => e.event), <String>['ping', 'ping', 'done']);

        final stalledController = StreamController<List<int>>();
        addTearDown(stalledController.close);
        final stalledEvents = parseSseStream(
          stalledController.stream,
          idleTimeout: const Duration(milliseconds: 40),
        );

        await expectLater(
          stalledEvents.toList(),
          throwsA(isA<TimeoutException>()),
        );
      },
    );
  });

  group('PenguinApiClient.postSse', () {
    test(
      'sends POST SSE headers and bearer token and yields incremental events',
      () async {
        final bodyController = StreamController<List<int>>();
        final httpClient = _StreamScriptedHttpClient((request) async {
          return http.StreamedResponse(bodyController.stream, 200);
        });
        final api = _buildApiClient(httpClient);
        addTearDown(api.close);

        final result = await api.postSse(
          '/api/v1/search/ai-research/stream',
          query: const <String, Object?>{'v': '2'},
          body: const <String, Object?>{'query': 'open issues'},
          idleTimeout: const Duration(seconds: 2),
        );

        expect(result.isOk, isTrue);
        final captured = httpClient.seenRequests.single;
        expect(captured.method, 'POST');
        expect(
          captured.url.toString(),
          'https://api.example.test/api/v1/search/ai-research/stream?v=2',
        );
        expect(captured.headers['accept'], 'text/event-stream');
        expect(captured.headers['cache-control'], 'no-cache');
        expect(captured.headers['content-type'], 'application/json');
        expect(captured.headers['authorization'], 'Bearer tok-valid');
        expect(captured.headers.containsKey('idempotency-key'), isFalse);
        expect(jsonDecode(captured.body), <String, Object?>{
          'query': 'open issues',
        });

        final received = <SseEvent>[];
        final done = Completer<void>();
        final sub = result.valueOrNull!.listen(
          received.add,
          onDone: done.complete,
        );
        addTearDown(sub.cancel);

        bodyController.add(
          utf8.encode('event: status\ndata: {"message":"step 1"}\n\n'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(received, const <SseEvent>[
          SseEvent(event: 'status', data: '{"message":"step 1"}'),
        ]);

        bodyController.add(
          utf8.encode('event: done\ndata: {"answer":"ok"}\n\n'),
        );
        await bodyController.close();
        await done.future;
        expect(received, hasLength(2));
      },
    );

    test(
      'preserves caller accept and cache-control headers when supplied',
      () async {
        final httpClient = _StreamScriptedHttpClient((request) async {
          return http.StreamedResponse(
            Stream<List<int>>.value(utf8.encode('data: ok\n\n')),
            200,
          );
        });
        final api = _buildApiClient(httpClient);
        addTearDown(api.close);

        final result = await api.postSse(
          '/custom-stream',
          headers: const <String, String>{
            'Accept': 'application/x-ndjson',
            'Cache-Control': 'no-store',
          },
        );

        expect(result.isOk, isTrue);
        await result.valueOrNull!.drain<void>();
        final captured = httpClient.seenRequests.single;
        expect(captured.headers['Accept'], 'application/x-ndjson');
        expect(captured.headers['Cache-Control'], 'no-store');
      },
    );

    test('refreshes token and replays stream request on 401', () async {
      var callCount = 0;
      final httpClient = _StreamScriptedHttpClient((request) async {
        callCount++;
        if (callCount == 1) {
          return http.StreamedResponse(
            Stream<List<int>>.value(utf8.encode('{"error":"UNAUTHORIZED"}')),
            401,
          );
        }
        return http.StreamedResponse(
          Stream<List<int>>.value(
            utf8.encode('event: done\ndata: {"ok":true}\n\n'),
          ),
          200,
        );
      });
      final tokens = _MutableTokenProvider(
        initialToken: 'tok-expired',
        refreshedToken: 'tok-fresh',
      );
      final api = _buildApiClient(httpClient, tokens: tokens);
      addTearDown(api.close);

      final result = await api.postSse(
        '/api/v1/search/ai-research/stream',
        body: const <String, Object?>{'query': 'status'},
      );

      expect(result.isOk, isTrue);
      final events = await result.valueOrNull!.toList();
      expect(events, const <SseEvent>[
        SseEvent(event: 'done', data: '{"ok":true}'),
      ]);
      expect(httpClient.seenRequests, hasLength(2));
      expect(
        httpClient.seenRequests[0].headers['authorization'],
        'Bearer tok-expired',
      );
      expect(
        httpClient.seenRequests[1].headers['authorization'],
        'Bearer tok-fresh',
      );
    });

    test(
      'maps non-2xx JSON via onErrorResponse and falls back to mapFailure on non-JSON error',
      () async {
        var call = 0;
        final httpClient = _StreamScriptedHttpClient((request) async {
          call++;
          if (call == 1) {
            return http.StreamedResponse(
              Stream<List<int>>.value(
                utf8.encode('{"error":"RATE_LIMITED","message":"Slow down"}'),
              ),
              429,
            );
          }
          return http.StreamedResponse(
            Stream<List<int>>.value(utf8.encode('<html>Not Found</html>')),
            404,
          );
        });
        final api = _buildApiClient(httpClient);
        addTearDown(api.close);

        Failure? customMapper(int statusCode, Object? json) {
          if (json is Map<Object?, Object?> &&
              json['error'] == 'RATE_LIMITED') {
            return ServerFailure(statusCode, json['message']! as String);
          }
          return null;
        }

        final jsonErr = await api.postSse(
          '/stream',
          body: const <String, Object?>{'query': 'x'},
          onErrorResponse: customMapper,
        );
        expect(jsonErr.isOk, isFalse);
        jsonErr.fold((_) => fail('expected failure'), (failure) {
          expect(failure, isA<ServerFailure>());
          expect((failure as ServerFailure).statusCode, 429);
          expect(failure.message, 'Slow down');
        });

        final fallbackErr = await api.postSse(
          '/stream',
          body: const <String, Object?>{'query': 'x'},
          onErrorResponse: customMapper,
        );
        expect(fallbackErr.isOk, isFalse);
        fallbackErr.fold((_) => fail('expected failure'), (failure) {
          expect(failure, isA<ServerFailure>());
          expect((failure as ServerFailure).statusCode, 404);
        });
      },
    );

    test(
      'maps connectTimeout and http.ClientException to NetworkFailure',
      () async {
        final slowCompleter = Completer<http.StreamedResponse>();
        addTearDown(() {
          if (!slowCompleter.isCompleted) {
            slowCompleter.complete(
              http.StreamedResponse(const Stream<List<int>>.empty(), 200),
            );
          }
        });
        var mode = 'timeout';
        final httpClient = _StreamScriptedHttpClient((request) async {
          if (mode == 'timeout') {
            return slowCompleter.future;
          }
          throw http.ClientException('connection reset', request.url);
        });
        final api = _buildApiClient(httpClient);
        addTearDown(api.close);

        final timeoutResult = await api.postSse(
          '/stream',
          body: const <String, Object?>{'query': 'x'},
          connectTimeout: const Duration(milliseconds: 30),
        );
        expect(timeoutResult.isOk, isFalse);
        timeoutResult.fold(
          (_) => fail('expected failure'),
          (failure) => expect(failure, isA<NetworkFailure>()),
        );

        mode = 'client_error';
        final socketResult = await api.postSse(
          '/stream',
          body: const <String, Object?>{'query': 'x'},
        );
        expect(socketResult.isOk, isFalse);
        socketResult.fold(
          (_) => fail('expected failure'),
          (failure) => expect(failure, isA<NetworkFailure>()),
        );
      },
    );
  });
}

PenguinApiClient _buildApiClient(http.Client inner, {TokenProvider? tokens}) {
  return PenguinApiClient(
    config: AppConfig(
      productKey: 'test',
      appVersion: '1.0.0',
      environment: PenguinEnvironment.prealpha,
      apiBaseUrl: Uri.parse('https://api.example.test'),
      licenseServerUrl: 'https://license.penguintech.io',
    ),
    tokens: tokens ?? _MutableTokenProvider(initialToken: 'tok-valid'),
    retry: const RetryPolicy(maxAttempts: 1, jitter: false),
    inner: inner,
  );
}

class _StreamScriptedHttpClient extends http.BaseClient {
  _StreamScriptedHttpClient(this._handler);

  final Future<http.StreamedResponse> Function(http.Request request) _handler;
  final List<http.Request> seenRequests = <http.Request>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final materialized = http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..followRedirects = request.followRedirects
      ..maxRedirects = request.maxRedirects
      ..persistentConnection = request.persistentConnection;
    if (request is http.Request) {
      materialized
        ..encoding = request.encoding
        ..bodyBytes = request.bodyBytes;
    }
    request.finalize();
    seenRequests.add(materialized);
    return _handler(materialized);
  }
}

class _MutableTokenProvider implements TokenProvider {
  _MutableTokenProvider({required String initialToken, this.refreshedToken})
    : _token = initialToken;

  String _token;
  final String? refreshedToken;
  final StreamController<AuthEvent> _events =
      StreamController<AuthEvent>.broadcast();

  @override
  Future<String?> accessToken() async => _token;

  @override
  Future<bool> refresh() async {
    if (refreshedToken == null) {
      _events.add(AuthEvent.unauthenticated);
      return false;
    }
    _token = refreshedToken!;
    _events.add(AuthEvent.refreshed);
    return true;
  }

  @override
  Stream<AuthEvent> get events => _events.stream;
}
