import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart' as testing;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_api/penguin_api.dart';
import 'support/scripted_client.dart';

void main() {
  group('PenguinApiClient', () {
    test('get returns decoded result on success', () async {
      final builder = ScriptedClientBuilder();
      builder.respond(
        method: 'GET',
        pathPattern: '/api/items',
        statusCode: 200,
        body: '{"name":"test"}',
      );

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: builder.build(),
      );

      final result = await client.get(
        '/api/items',
        decode: (json) => (json as Map)['name'],
      );

      expect(result.isOk, isTrue);
      expect(result.valueOrNull, equals('test'));
    });

    test('post returns decoded result on success', () async {
      final builder = ScriptedClientBuilder();
      builder.respondWhen(
        predicate: (req) => req.method == 'POST',
        statusCode: 201,
        body: '{"id":42}',
      );

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: builder.build(),
      );

      final result = await client.post(
        '/items',
        body: {'name': 'new'},
        decode: (json) => (json as Map)['id'],
      );

      expect(result.isOk, isTrue);
      expect(result.valueOrNull, equals(42));
    });

    test('setBaseUrl only affects requests issued after the call', () async {
      final builder = ScriptedClientBuilder();
      builder
          .respondWhen(
            predicate: (req) => req.url.host == 'api.example.com',
            statusCode: 200,
            body: '{"ok":true}',
            description: 'GET on original host',
          )
          .respondWhen(
            predicate: (req) => req.url.host == 'new-host.com',
            statusCode: 200,
            body: '{"ok":true}',
            description: 'GET on new-host.com',
          );

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final inner = builder.build();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: inner,
      );

      final first = await client.get('/test', decode: (json) => true);
      expect(first.isOk, isTrue);
      expect(inner.seenRequests[0].url.host, equals('api.example.com'));

      client.setBaseUrl(Uri.parse('https://new-host.com'));

      final second = await client.get('/test', decode: (json) => true);
      expect(second.isOk, isTrue);
      expect(inner.seenRequests[1].url.host, equals('new-host.com'));
    });

    test('query parameters are included in URL', () async {
      final builder = ScriptedClientBuilder();
      builder.respondWhen(
        predicate: (req) =>
            req.url.path.contains('/items') &&
            req.url.queryParameters['page'] == '2',
        statusCode: 200,
        body: '[]',
      );

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: builder.build(),
      );

      final result = await client.get(
        '/items',
        query: {'page': '2'},
        decode: (json) => (json as List).length,
      );

      expect(result.isOk, isTrue);
    });

    test('put sends request correctly', () async {
      final builder = ScriptedClientBuilder();
      builder.respondWhen(
        predicate: (req) => req.method == 'PUT',
        statusCode: 200,
        body: '{"updated":true}',
      );

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: builder.build(),
      );

      final result = await client.put(
        '/items/1',
        body: {'name': 'updated'},
        decode: (json) => true,
      );

      expect(result.isOk, isTrue);
    });

    test('patch sends request correctly', () async {
      final builder = ScriptedClientBuilder();
      builder.respondWhen(
        predicate: (req) => req.method == 'PATCH',
        statusCode: 200,
        body: '{"patched":true}',
      );

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: builder.build(),
      );

      final result = await client.patch(
        '/items/1',
        body: {'name': 'patched'},
        decode: (json) => true,
      );

      expect(result.isOk, isTrue);
    });

    test('patch without Idempotency-Key is not retried on 503', () async {
      final builder = ScriptedClientBuilder();
      builder.respond(method: 'PATCH', pathPattern: '/items', statusCode: 503);

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final inner = builder.build();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: inner,
        retry: const RetryPolicy(
          baseDelay: Duration(milliseconds: 1),
          jitter: false,
        ),
      );

      final result = await client.patch(
        '/items',
        body: {'name': 'new'},
        decode: (json) => null,
      );

      expect(result.isOk, isFalse);
      expect(result.fold((ok) => null, (err) => err), isA<ServerFailure>());
      expect(inner.seenRequests.length, equals(1));
    });

    test('delete sends request correctly', () async {
      final builder = ScriptedClientBuilder();
      builder.respondWhen(
        predicate: (req) => req.method == 'DELETE',
        statusCode: 204,
      );

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: builder.build(),
      );

      final result = await client.delete('/items/1', decode: (json) => null);

      expect(result.isOk, isTrue);
    });

    test('fetchClientVersion parses response', () async {
      final builder = ScriptedClientBuilder();
      builder.respond(
        method: 'GET',
        pathPattern: '/api/v1/client/version',
        statusCode: 200,
        body:
            '{"latestVersion":"2.0.0","minimumVersion":"1.5.0","storeUrl":"https://play.google.com/store"}',
      );

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: builder.build(),
      );

      final result = await client.fetchClientVersion();

      expect(result.isOk, isTrue);
      expect(result.valueOrNull?.latestVersion, equals('2.0.0'));
      expect(result.valueOrNull?.minimumVersion, equals('1.5.0'));
    });

    test('handles 401 error as AuthFailure when refresh fails', () async {
      final builder = ScriptedClientBuilder();
      builder.respond(method: 'GET', pathPattern: '/api', statusCode: 401);

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider(refreshSucceeds: false);
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: builder.build(),
      );

      final result = await client.get('/api/test', decode: (json) => null);

      expect(result.isOk, isFalse);
      expect(result.fold((ok) => null, (err) => err), isA<AuthFailure>());
    });

    test('handles network error as NetworkFailure', () async {
      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final innerClient = testing.MockClient((request) async {
        throw http.ClientException('Network error');
      });

      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: innerClient,
        retry: const RetryPolicy(
          maxAttempts: 2,
          baseDelay: Duration(milliseconds: 1),
          jitter: false,
        ),
      );

      final result = await client.get('/test', decode: (json) => null);

      expect(result.isOk, isFalse);
      expect(result.fold((ok) => null, (err) => err), isA<NetworkFailure>());
    });

    test('timeout maps to NetworkFailure', () async {
      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: testing.MockClient(
          (request) => Completer<http.Response>().future,
        ),
        timeout: const Duration(milliseconds: 30),
      );

      final result = await client.get('/test', decode: (json) => null);

      expect(result.isOk, isFalse);
      expect(result.fold((ok) => null, (err) => err), isA<NetworkFailure>());
    });

    test(
      '401 then refresh then replay succeeds and re-sends the body intact',
      () async {
        final builder = ScriptedClientBuilder();
        builder
            .respondWhen(
              predicate: (req) => req.method == 'POST',
              statusCode: 401,
              description: 'POST first attempt -> 401',
            )
            .respondWhen(
              predicate: (req) => req.method == 'POST',
              statusCode: 200,
              body: '{"ok":true}',
              description: 'POST replay -> 200',
            );

        final config = _FakeConfig();
        final tokens = _FakeTokenProvider(
          initialToken: 'old-token',
          refreshedToken: 'new-token',
        );
        final inner = builder.build();
        final client = PenguinApiClient(
          config: config,
          tokens: tokens,
          inner: inner,
        );

        final result = await client.post(
          '/items',
          body: {'name': 'widget'},
          decode: (json) => (json as Map)['ok'],
        );

        expect(result.isOk, isTrue);
        expect(result.valueOrNull, isTrue);

        // Exactly two real network requests: the original 401 and the replay.
        expect(inner.seenRequests.length, equals(2));
        final first = inner.seenRequests[0];
        final second = inner.seenRequests[1];
        expect(first.body, equals(jsonEncode({'name': 'widget'})));
        expect(second.body, equals(first.body));
        expect(first.headers['authorization'], equals('Bearer old-token'));
        expect(second.headers['authorization'], equals('Bearer new-token'));
      },
    );

    test(
      'refresh failure emits AuthEvent.unauthenticated and returns AuthFailure',
      () async {
        final builder = ScriptedClientBuilder();
        builder.respond(method: 'GET', pathPattern: '/api', statusCode: 401);

        final config = _FakeConfig();
        final tokens = _FakeTokenProvider(refreshSucceeds: false);
        final inner = builder.build();
        final client = PenguinApiClient(
          config: config,
          tokens: tokens,
          inner: inner,
        );

        final events = <AuthEvent>[];
        tokens.events.listen(events.add);

        final result = await client.get('/api/test', decode: (json) => null);

        expect(result.isOk, isFalse);
        expect(result.fold((ok) => null, (err) => err), isA<AuthFailure>());
        expect(events, contains(AuthEvent.unauthenticated));
        // Refresh failure means no replay attempt: one real request only.
        expect(inner.seenRequests.length, equals(1));
      },
    );

    test('retries 503 then succeeds, sending exactly two requests', () async {
      final builder = ScriptedClientBuilder();
      builder
          .respond(method: 'GET', pathPattern: '/items', statusCode: 503)
          .respond(
            method: 'GET',
            pathPattern: '/items',
            statusCode: 200,
            body: '{"name":"ok"}',
          );

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final inner = builder.build();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: inner,
        retry: const RetryPolicy(
          baseDelay: Duration(milliseconds: 1),
          jitter: false,
        ),
      );

      final result = await client.get(
        '/items',
        decode: (json) => (json as Map)['name'],
      );

      expect(result.isOk, isTrue);
      expect(result.valueOrNull, equals('ok'));
      expect(inner.seenRequests.length, equals(2));
    });

    test('POST without Idempotency-Key is not retried on 503', () async {
      final builder = ScriptedClientBuilder();
      builder.respond(method: 'POST', pathPattern: '/items', statusCode: 503);

      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final inner = builder.build();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: inner,
        retry: const RetryPolicy(
          baseDelay: Duration(milliseconds: 1),
          jitter: false,
        ),
      );

      final result = await client.post(
        '/items',
        body: {'name': 'new'},
        decode: (json) => null,
      );

      expect(result.isOk, isFalse);
      expect(result.fold((ok) => null, (err) => err), isA<ServerFailure>());
      expect(inner.seenRequests.length, equals(1));
    });

    test('uses a default http.Client when none is injected', () async {
      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      // No `inner:` passed — exercises the `inner ??= http.Client()`
      // fallback. flutter_test's binding intercepts real HTTP with a fake
      // 400 response, so this stays fast and offline.
      final client = PenguinApiClient(config: config, tokens: tokens);

      final result = await client.get('/test', decode: (json) => null);

      expect(result.isOk, isFalse);
    });

    test('exposes the composed middleware chain via the client getter', () {
      final config = _FakeConfig();
      final tokens = _FakeTokenProvider();
      final client = PenguinApiClient(
        config: config,
        tokens: tokens,
        inner: ScriptedClientBuilder().build(),
      );

      expect(client.client, isA<http.Client>());
    });

    test(
      'fetchClientVersion maps a non-object JSON response to UnknownFailure',
      () async {
        final builder = ScriptedClientBuilder();
        builder.respond(
          method: 'GET',
          pathPattern: '/api/v1/client/version',
          statusCode: 200,
          body: '[1,2,3]',
        );

        final config = _FakeConfig();
        final tokens = _FakeTokenProvider();
        final client = PenguinApiClient(
          config: config,
          tokens: tokens,
          inner: builder.build(),
        );

        final result = await client.fetchClientVersion();

        expect(result.isOk, isFalse);
        expect(result.fold((ok) => null, (err) => err), isA<UnknownFailure>());
      },
    );

    test(
      'a decode failure never leaks raw exception text (e.g. secrets) into the failure message',
      () async {
        // Non-JSON body containing something secret-shaped; the decoder
        // below throws a real FormatException whose own message embeds the
        // exact source text ("...at character 1\ntoken=abc123\n^..."). The
        // resulting Failure.message must never repeat that text.
        final builder = ScriptedClientBuilder();
        builder.respond(
          method: 'GET',
          pathPattern: '/api',
          statusCode: 200,
          body: 'token=abc123',
        );

        final config = _FakeConfig();
        final tokens = _FakeTokenProvider();
        final client = PenguinApiClient(
          config: config,
          tokens: tokens,
          inner: builder.build(),
        );

        final result = await client.get(
          '/api/test',
          decode: (json) => int.parse(json as String),
        );

        expect(result.isOk, isFalse);
        final failure = result.fold((ok) => null, (err) => err);
        expect(failure, isA<UnknownFailure>());
        expect(failure!.message, isNot(contains('abc123')));
        expect(failure.message, contains('FormatException'));
      },
    );

    test('bodyless GET and DELETE omit content-type header', () async {
      final inner = ScriptedClientBuilder()
          .respond(
            method: 'GET',
            pathPattern: '/items',
            statusCode: 200,
            body: '[]',
          )
          .respond(method: 'DELETE', pathPattern: '/items/1', statusCode: 204)
          .build();
      final client = PenguinApiClient(
        config: _FakeConfig(),
        tokens: _FakeTokenProvider(),
        inner: inner,
      );

      final getResult = await client.get('/items', decode: (json) => json);
      final deleteResult = await client.delete(
        '/items/1',
        decode: (json) => json,
      );

      expect(getResult.isOk, isTrue);
      expect(deleteResult.isOk, isTrue);
      expect(
        inner.seenRequests[0].headers.containsKey('content-type'),
        isFalse,
      );
      expect(
        inner.seenRequests[1].headers.containsKey('content-type'),
        isFalse,
      );
    });

    test('POST with body sets content-type: application/json', () async {
      final inner = ScriptedClientBuilder()
          .respond(
            method: 'POST',
            pathPattern: '/items',
            statusCode: 201,
            body: '{"ok":true}',
          )
          .build();
      final client = PenguinApiClient(
        config: _FakeConfig(),
        tokens: _FakeTokenProvider(),
        inner: inner,
      );

      final result = await client.post(
        '/items',
        body: {'name': 'widget'},
        decode: (json) => true,
      );

      expect(result.isOk, isTrue);
      expect(
        inner.seenRequests.single.headers['content-type'],
        equals('application/json'),
      );
    });

    test(
      'query serialization omits nulls, preserves path params, and expands Iterables',
      () async {
        final inner = ScriptedClientBuilder()
            .respond(
              method: 'GET',
              pathPattern: '/items',
              statusCode: 200,
              body: '[]',
            )
            .respond(
              method: 'GET',
              pathPattern: '/items',
              statusCode: 200,
              body: '[]',
            )
            .build();
        final client = PenguinApiClient(
          config: _FakeConfig(),
          tokens: _FakeTokenProvider(),
          inner: inner,
          retry: const RetryPolicy(maxAttempts: 1),
        );

        await client.get(
          '/items?active=true&tag=existing',
          query: {
            'page': 2,
            'search': null,
            'labels': ['alpha', null, 'beta'],
            'ids': <int>[10, 20],
            'empty': <String>[],
          },
          decode: (json) => json,
        );

        final firstUrl = inner.seenRequests[0].url;
        expect(
          firstUrl.queryParametersAll,
          equals({
            'active': ['true'],
            'tag': ['existing'],
            'page': ['2'],
            'labels': ['alpha', 'beta'],
            'ids': ['10', '20'],
          }),
        );
        expect(firstUrl.queryParameters.containsKey('search'), isFalse);
        expect(firstUrl.queryParameters.containsKey('empty'), isFalse);
        expect(firstUrl.toString(), isNot(contains('%5B')));

        await client.get(
          '/items',
          query: {'search': null},
          decode: (json) => json,
        );

        final secondUrl = inner.seenRequests[1].url;
        expect(secondUrl.hasQuery, isFalse);
        expect(secondUrl.toString(), equals('http://api.example.com/items'));
      },
    );

    test(
      'forwards custom headers on get, post, put, patch, and delete',
      () async {
        final inner = ScriptedClientBuilder()
            .respond(method: 'GET', pathPattern: '/r', statusCode: 200)
            .respond(method: 'POST', pathPattern: '/r', statusCode: 200)
            .respond(method: 'PUT', pathPattern: '/r', statusCode: 200)
            .respond(method: 'PATCH', pathPattern: '/r', statusCode: 200)
            .respond(method: 'DELETE', pathPattern: '/r', statusCode: 204)
            .build();
        final client = PenguinApiClient(
          config: _FakeConfig(),
          tokens: _FakeTokenProvider(),
          inner: inner,
          retry: const RetryPolicy(maxAttempts: 1),
        );

        await client.get(
          '/r',
          headers: {'x-trace': 'get-1'},
          decode: (_) => null,
        );
        await client.post(
          '/r',
          body: {'a': 1},
          headers: {'x-trace': 'post-2'},
          decode: (_) => null,
        );
        await client.put(
          '/r',
          body: {'a': 2},
          headers: {'x-trace': 'put-3'},
          decode: (_) => null,
        );
        await client.patch(
          '/r',
          body: {'a': 3},
          headers: {
            'x-trace': 'patch-4',
            'content-type': 'application/merge-patch+json',
          },
          decode: (_) => null,
        );
        await client.delete(
          '/r',
          headers: {'x-trace': 'del-5'},
          decode: (_) => null,
        );

        expect(inner.seenRequests[0].headers['x-trace'], equals('get-1'));
        expect(inner.seenRequests[1].headers['x-trace'], equals('post-2'));
        expect(inner.seenRequests[2].headers['x-trace'], equals('put-3'));
        expect(inner.seenRequests[3].headers['x-trace'], equals('patch-4'));
        expect(
          inner.seenRequests[3].headers['content-type'],
          equals('application/merge-patch+json'),
        );
        expect(inner.seenRequests[4].headers['x-trace'], equals('del-5'));
        expect(
          inner.seenRequests[4].headers.containsKey('content-type'),
          isFalse,
        );
      },
    );

    test(
      'per-request timeout overrides default timeout in both directions',
      () async {
        // Short override against a long default timeout fails promptly.
        final slowInner = testing.MockClient(
          (_) => Completer<http.Response>().future,
        );
        final slowDefaultClient = PenguinApiClient(
          config: _FakeConfig(),
          tokens: _FakeTokenProvider(),
          inner: slowInner,
          timeout: const Duration(seconds: 30),
        );

        final watch = Stopwatch()..start();
        final timedOut = await slowDefaultClient.get(
          '/slow',
          timeout: const Duration(milliseconds: 25),
          decode: (_) => null,
        );
        watch.stop();

        expect(timedOut.isOk, isFalse);
        expect(
          timedOut.fold((ok) => null, (err) => err),
          isA<NetworkFailure>(),
        );
        expect(watch.elapsedMilliseconds, lessThan(500));

        // Longer override against a short default timeout succeeds.
        final delayedInner = testing.MockClient((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return http.Response('{"ok":true}', 200);
        });
        final shortDefaultClient = PenguinApiClient(
          config: _FakeConfig(),
          tokens: _FakeTokenProvider(),
          inner: delayedInner,
          timeout: const Duration(milliseconds: 15),
        );

        final okResult = await shortDefaultClient.post(
          '/delayed',
          body: {'x': 1},
          timeout: const Duration(seconds: 2),
          decode: (json) => (json as Map)['ok'],
        );

        expect(okResult.isOk, isTrue);
        expect(okResult.valueOrNull, isTrue);
      },
    );

    test(
      'effective timeout covers response stream reading and cancels stalled streams',
      () async {
        var streamCancelled = false;
        final controller = StreamController<List<int>>(
          onCancel: () => streamCancelled = true,
        );
        addTearDown(controller.close);

        // Send headers quickly (~15ms), emit partial JSON, then hang forever.
        final inner = _RawStreamClient((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          controller.add(utf8.encode('{"partial":'));
          return http.StreamedResponse(controller.stream, 200);
        });

        final client = PenguinApiClient(
          config: _FakeConfig(),
          tokens: _FakeTokenProvider(),
          inner: inner,
          timeout: const Duration(seconds: 10),
        );

        final watch = Stopwatch()..start();
        final result = await client.get(
          '/stream-hang',
          timeout: const Duration(milliseconds: 40),
          decode: (json) => json,
        );
        watch.stop();

        expect(result.isOk, isFalse);
        final failure = result.fold((ok) => null, (err) => err);
        expect(failure, isA<NetworkFailure>());
        expect((failure as NetworkFailure).cause, isA<TimeoutException>());
        expect(streamCancelled, isTrue);
        expect(watch.elapsedMilliseconds, lessThan(500));
      },
    );

    test(
      'discards late StreamedResponse if send completes after timeout',
      () async {
        var lateCancelled = false;
        final lateController = StreamController<List<int>>(
          onCancel: () => lateCancelled = true,
        );
        addTearDown(lateController.close);

        final inner = _RawStreamClient((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return http.StreamedResponse(lateController.stream, 200);
        });

        final client = PenguinApiClient(
          config: _FakeConfig(),
          tokens: _FakeTokenProvider(),
          inner: inner,
          timeout: const Duration(milliseconds: 15),
        );

        final result = await client.get('/late', decode: (_) => null);
        expect(result.isOk, isFalse);

        // Allow the delayed send() future to settle and trigger late cleanup.
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(lateCancelled, isTrue);
      },
    );

    test(
      'maps stream error during body read to NetworkFailure without hanging',
      () async {
        final controller = StreamController<List<int>>();
        controller.addError(http.ClientException('stream reset'));
        unawaited(controller.close());

        final inner = _RawStreamClient(
          (_) async => http.StreamedResponse(controller.stream, 200),
        );

        final client = PenguinApiClient(
          config: _FakeConfig(),
          tokens: _FakeTokenProvider(),
          inner: inner,
          retry: const RetryPolicy(maxAttempts: 1),
        );

        final result = await client.get('/broken-stream', decode: (_) => null);
        expect(result.isOk, isFalse);
        expect(result.fold((ok) => null, (err) => err), isA<NetworkFailure>());
      },
    );

    test('maps invalid UTF-8 response bytes to UnknownFailure cleanly', () async {
      final inner = _RawStreamClient(
        (_) async => http.StreamedResponse(
          Stream<List<int>>.value(const [0xFF, 0xFE]),
          200,
        ),
      );

      final client = PenguinApiClient(
        config: _FakeConfig(),
        tokens: _FakeTokenProvider(),
        inner: inner,
      );

      final result = await client.get('/bad-utf8', decode: (_) => null);
      expect(result.isOk, isFalse);
      expect(result.fold((ok) => null, (err) => err), isA<UnknownFailure>());

      // Truncated multi-byte UTF-8 sequence fails at stream close (byteSink.close).
      final truncatedInner = _RawStreamClient(
        (_) async =>
            http.StreamedResponse(Stream<List<int>>.value(const [0xC3]), 200),
      );
      final truncatedClient = PenguinApiClient(
        config: _FakeConfig(),
        tokens: _FakeTokenProvider(),
        inner: truncatedInner,
      );

      final truncatedResult = await truncatedClient.get(
        '/truncated-utf8',
        decode: (_) => null,
      );
      expect(truncatedResult.isOk, isFalse);
      expect(
        truncatedResult.fold((ok) => null, (err) => err),
        isA<UnknownFailure>(),
      );
    });

    test(
      'zero timeout cancels immediate response stream before reading body',
      () async {
        var cancelled = false;
        final controller = StreamController<List<int>>(
          onCancel: () => cancelled = true,
        );
        addTearDown(controller.close);

        final inner = _RawStreamClient(
          (_) async => http.StreamedResponse(controller.stream, 200),
        );
        final client = PenguinApiClient(
          config: _FakeConfig(),
          tokens: _FakeTokenProvider(),
          inner: inner,
          retry: const RetryPolicy(maxAttempts: 1),
        );

        final result = await client.get(
          '/zero-timeout',
          timeout: Duration.zero,
          decode: (_) => null,
        );

        expect(result.isOk, isFalse);
        expect(result.fold((ok) => null, (err) => err), isA<NetworkFailure>());
        expect(cancelled, isTrue);
      },
    );

    test('POST with idempotencyKey sends header and retries 503', () async {
      final inner = ScriptedClientBuilder()
          .respond(method: 'POST', pathPattern: '/items', statusCode: 503)
          .respond(
            method: 'POST',
            pathPattern: '/items',
            statusCode: 201,
            body: '{"id":7}',
          )
          .build();
      final client = PenguinApiClient(
        config: _FakeConfig(),
        tokens: _FakeTokenProvider(),
        inner: inner,
        retry: const RetryPolicy(
          baseDelay: Duration(milliseconds: 1),
          jitter: false,
        ),
      );

      final result = await client.post(
        '/items',
        body: {'name': 'widget'},
        idempotencyKey: 'idem-123',
        decode: (json) => (json as Map)['id'],
      );

      expect(result.isOk, isTrue);
      expect(result.valueOrNull, equals(7));
      expect(inner.seenRequests.length, equals(2));
      expect(
        inner.seenRequests[0].headers['idempotency-key'],
        equals('idem-123'),
      );
      expect(
        inner.seenRequests[1].headers['idempotency-key'],
        equals('idem-123'),
      );
    });

    test('close closes the inner HTTP client chain', () async {
      final inner = ScriptedClientBuilder().build();
      final client = PenguinApiClient(
        config: _FakeConfig(),
        tokens: _FakeTokenProvider(),
        inner: inner,
      );

      expect(inner.closed, isFalse);
      client.close();
      expect(inner.closed, isTrue);

      // Also verify against a real IOClient + HttpServer that closing
      // PenguinApiClient genuinely closes the underlying IOClient.
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      unawaited(
        server.forEach((req) async {
          req.response.statusCode = 200;
          req.response.write('{"ok":true}');
          await req.response.close();
        }),
      );

      await HttpOverrides.runWithHttpOverrides(() async {
        final ioApiClient = PenguinApiClient(
          config: AppConfig(
            productKey: 'test',
            appVersion: '1.0.0',
            environment: PenguinEnvironment.prealpha,
            apiBaseUrl: Uri.parse(
              'http://${server.address.address}:${server.port}',
            ),
            licenseServerUrl: 'https://license.example.com',
          ),
          tokens: _FakeTokenProvider(),
          inner: IOClient(),
        );

        final beforeClose = await ioApiClient.get(
          '/ping',
          decode: (json) => (json as Map)['ok'],
        );
        expect(beforeClose.isOk, isTrue);

        ioApiClient.close();

        final afterClose = await ioApiClient.get(
          '/ping',
          decode: (json) => json,
        );
        expect(afterClose.isOk, isFalse);
        expect(
          afterClose.fold((ok) => null, (err) => err),
          isA<NetworkFailure>(),
        );
      }, _RealHttp());
    });

    test('baseUrl getter reflects initial value and setBaseUrl updates', () {
      final client = PenguinApiClient(
        config: _FakeConfig(),
        tokens: _FakeTokenProvider(),
        inner: ScriptedClientBuilder().build(),
      );

      expect(client.baseUrl, equals(Uri.parse('http://api.example.com')));

      final updated = Uri.parse('https://tenant.example.com/v2');
      client.setBaseUrl(updated);
      expect(client.baseUrl, equals(updated));
    });

    test(
      'onErrorResponse returns custom Failure or falls back to mapFailure on null',
      () async {
        final inner = ScriptedClientBuilder()
            .respond(
              method: 'POST',
              pathPattern: '/users',
              statusCode: 422,
              body: '{"field":"email","detail":"invalid email"}',
            )
            .respond(
              method: 'GET',
              pathPattern: '/users',
              statusCode: 500,
              body: '{"error":"internal"}',
            )
            .respond(
              method: 'PUT',
              pathPattern: '/users/1',
              statusCode: 409,
              body: '{"error":"conflict"}',
            )
            .respond(
              method: 'PATCH',
              pathPattern: '/users/1',
              statusCode: 400,
              body: '{"error":"bad patch"}',
            )
            .respond(
              method: 'DELETE',
              pathPattern: '/users/1',
              statusCode: 404,
              body: '{"error":"missing"}',
            )
            .respond(
              method: 'GET',
              pathPattern: '/ok',
              statusCode: 200,
              body: '{"ok":true}',
            )
            .build();
        final client = PenguinApiClient(
          config: _FakeConfig(),
          tokens: _FakeTokenProvider(),
          inner: inner,
          retry: const RetryPolicy(maxAttempts: 1),
        );

        // Non-null custom Failure returned directly.
        final postResult = await client.post(
          '/users',
          body: {'email': 'bad'},
          onErrorResponse: (status, json) {
            if (status == 422 && json is Map<String, Object?>) {
              return ValidationFailure(
                json['field'] as String,
                json['detail'] as String,
              );
            }
            return null;
          },
          decode: (_) => null,
        );
        final postFailure = postResult.fold((ok) => null, (err) => err);
        expect(postFailure, isA<ValidationFailure>());
        expect((postFailure as ValidationFailure).field, equals('email'));
        expect(postFailure.message, equals('invalid email'));

        // Returning null falls back to mapFailure.
        int? seenGetStatus;
        Object? seenGetJson;
        final getResult = await client.get(
          '/users',
          onErrorResponse: (status, json) {
            seenGetStatus = status;
            seenGetJson = json;
            return null;
          },
          decode: (_) => null,
        );
        expect(seenGetStatus, equals(500));
        expect(seenGetJson, equals({'error': 'internal'}));
        final getFailure = getResult.fold((ok) => null, (err) => err);
        expect(getFailure, isA<ServerFailure>());
        expect((getFailure as ServerFailure).statusCode, equals(500));

        // PUT, PATCH, DELETE also forward onErrorResponse.
        final putResult = await client.put(
          '/users/1',
          body: {'name': 'a'},
          onErrorResponse: (status, _) =>
              ServerFailure(status, 'custom put $status'),
          decode: (_) => null,
        );
        expect(
          putResult.fold((ok) => null, (err) => err)?.message,
          equals('custom put 409'),
        );

        final patchResult = await client.patch(
          '/users/1',
          body: {'name': 'b'},
          onErrorResponse: (status, _) =>
              ServerFailure(status, 'custom patch $status'),
          decode: (_) => null,
        );
        expect(
          patchResult.fold((ok) => null, (err) => err)?.message,
          equals('custom patch 400'),
        );

        final deleteResult = await client.delete(
          '/users/1',
          onErrorResponse: (status, _) =>
              ServerFailure(status, 'custom delete $status'),
          decode: (_) => null,
        );
        expect(
          deleteResult.fold((ok) => null, (err) => err)?.message,
          equals('custom delete 404'),
        );

        // 2xx does not invoke onErrorResponse.
        var hookCalledOn2xx = false;
        final okResult = await client.get(
          '/ok',
          onErrorResponse: (_, _) {
            hookCalledOn2xx = true;
            return null;
          },
          decode: (json) => (json as Map)['ok'],
        );
        expect(okResult.isOk, isTrue);
        expect(hookCalledOn2xx, isFalse);
      },
    );
  });

  group('apiClientProvider', () {
    test('throws UnimplementedError until an app overrides it', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () => container.read(apiClientProvider),
        throwsA(
          isA<ProviderException>().having(
            (e) => e.exception,
            'exception',
            isA<UnimplementedError>(),
          ),
        ),
      );
    });
  });
}

class _FakeConfig extends AppConfig {
  _FakeConfig()
    : super(
        productKey: 'test',
        appVersion: '1.0.0',
        environment: PenguinEnvironment.prealpha,
        apiBaseUrl: Uri.parse('http://api.example.com'),
        licenseServerUrl: 'https://license.example.com',
      );
}

/// Configurable [TokenProvider] fake: reports [initialToken], and on
/// [refresh] either swaps to [refreshedToken] and emits
/// [AuthEvent.refreshed], or (when [refreshSucceeds] is false) fails and
/// emits [AuthEvent.unauthenticated].
class _FakeTokenProvider implements TokenProvider {
  _FakeTokenProvider({
    String initialToken = 'test-token',
    this.refreshedToken,
    this.refreshSucceeds = true,
  }) : _token = initialToken;

  String _token;
  final String? refreshedToken;
  final bool refreshSucceeds;
  final _events = StreamController<AuthEvent>.broadcast();

  @override
  Future<String?> accessToken() async => _token;

  @override
  Future<bool> refresh() async {
    if (!refreshSucceeds) {
      _events.add(AuthEvent.unauthenticated);
      return false;
    }
    if (refreshedToken != null) {
      _token = refreshedToken!;
    }
    _events.add(AuthEvent.refreshed);
    return true;
  }

  @override
  Stream<AuthEvent> get events => _events.stream;
}

class _RawStreamClient extends http.BaseClient {
  _RawStreamClient(this._handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.finalize();
    return _handler(request);
  }
}

class _RealHttp extends HttpOverrides {}
