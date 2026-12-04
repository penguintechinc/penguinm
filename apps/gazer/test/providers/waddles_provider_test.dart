import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/models/streaming_destination.dart';
import 'package:gazer/providers/waddles_provider.dart';
import 'package:gazer/services/waddles_client.dart';
import 'package:gazer/services/waddles_session_store.dart';
import 'package:gazer/telemetry/gazer_telemetry.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _InMemorySessionStore implements WaddlesSessionStore {
  _InMemorySessionStore([this.session]);

  WaddlesSession? session;
  int clearCount = 0;

  @override
  Future<WaddlesSession?> read() async => session;

  @override
  Future<void> save(WaddlesSession value) async {
    session = value;
  }

  @override
  Future<void> clear() async {
    session = null;
    clearCount += 1;
  }
}

void main() {
  tearDown(GazerTelemetry.resetForTest);

  const savedSession = WaddlesSession(
    serverUrl: 'https://waddles.app',
    token: 'test-token-0000',
    userId: '11111111-1111-1111-1111-111111111111',
    displayName: 'penguin',
  );

  WaddlesClient makeClient({required List<Map<String, dynamic>> endpoints}) {
    return WaddlesClient(
      client: MockClient((http.Request req) async {
        if (req.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'success': true,
              'token': savedSession.token,
              'user': {
                'id': savedSession.userId,
                'username': savedSession.displayName,
              },
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/user/streaming/endpoints') {
          return http.Response(jsonEncode({'endpoints': endpoints}), 200);
        }
        if (req.url.path == '/api/v1/auth/logout') {
          return http.Response('', 200);
        }
        return http.Response('not found', 404);
      }),
    );
  }

  test('waddlesClientProvider builds a WaddlesClient and disposes cleanly', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(waddlesClientProvider), isA<WaddlesClient>());
    expect(
      container.read(waddlesSessionStoreProvider),
      isA<SecureWaddlesSessionStore>(),
    );
  });

  test(
    'signed-out state yields empty destinations without calling the API',
    () async {
      final store = _InMemorySessionStore();
      bool networkCalled = false;
      final client = WaddlesClient(
        client: MockClient((_) async {
          networkCalled = true;
          return http.Response('', 500);
        }),
      );
      final container = ProviderContainer(
        overrides: [
          waddlesSessionStoreProvider.overrideWithValue(store),
          waddlesClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(waddlesAuthProvider.future), isNull);
      expect(await container.read(waddlesDestinationsProvider.future), isEmpty);
      expect(
        await container.read(filteredWaddlesDestinationsProvider.future),
        isEmpty,
      );
      expect(networkCalled, isFalse);
    },
  );

  test(
    'login persists session, fetches destinations, prefilters to supportedPublish (RTMP), and reacts to filter chip changes and logout',
    () async {
      final store = _InMemorySessionStore();
      final client = makeClient(
        endpoints: [
          {
            'id': 'ep-rtmp',
            'community_id': 'c1',
            'community_name': 'HQ',
            'label': 'HQ RTMP',
            'protocol': 'rtmp',
            'url': 'rtmp://ingest.waddles.app/live',
            'stream_key_set': true,
          },
          {
            'id': 'ep-rtmps',
            'community_id': 'c1',
            'community_name': 'HQ',
            'label': 'HQ RTMPS',
            'protocol': 'rtmps',
            'url': 'rtmps://ingest.waddles.app/live',
            'stream_key_set': true,
          },
          {
            'id': 'ep-whip',
            'community_id': 'c1',
            'community_name': 'HQ',
            'label': 'Lounge',
            'protocol': 'whip',
            'url': 'https://waddles.app/rtc/rooms/lounge/whip',
          },
          {
            'id': 'ep-srt',
            'community_id': 'c1',
            'community_name': 'HQ',
            'label': 'HQ SRT',
            'protocol': 'srt',
            'url': 'srt://ingest.waddles.app:9000',
          },
        ],
      );

      final container = ProviderContainer(
        overrides: [
          waddlesSessionStoreProvider.overrideWithValue(store),
          waddlesClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(destinationProtocolFilterProvider),
        DestinationProtocolFilter.supportedPublish,
      );

      final loggedIn = await container
          .read(waddlesAuthProvider.notifier)
          .login(
            serverUrl: 'https://waddles.app',
            email: 'penguin@example.com',
            password: 'secret',
          );
      expect(loggedIn, savedSession);
      expect(store.session, savedSession);

      // Default prefilter (supportedPublish) keeps only RTMP per Ruling R40.
      final prefiltered = await container.read(
        filteredWaddlesDestinationsProvider.future,
      );
      expect(prefiltered.map((d) => d.id), ['ep-rtmp']);

      // Switching filter chip to WHIP or All updates filtered destinations.
      container
          .read(destinationProtocolFilterProvider.notifier)
          .select(DestinationProtocolFilter.whip);
      expect(
        (await container.read(
          filteredWaddlesDestinationsProvider.future,
        )).map((d) => d.id),
        ['ep-whip'],
      );

      container
          .read(destinationProtocolFilterProvider.notifier)
          .select(DestinationProtocolFilter.all);
      expect(
        (await container.read(
          filteredWaddlesDestinationsProvider.future,
        )).map((d) => d.id),
        ['ep-rtmp', 'ep-rtmps', 'ep-whip', 'ep-srt'],
      );

      container.read(destinationProtocolFilterProvider.notifier).reset();
      expect(
        container.read(destinationProtocolFilterProvider),
        DestinationProtocolFilter.supportedPublish,
      );

      // Logout clears store and empties destinations.
      await container.read(waddlesAuthProvider.notifier).logout();
      expect(store.session, isNull);
      expect(await container.read(waddlesAuthProvider.future), isNull);
      expect(await container.read(waddlesDestinationsProvider.future), isEmpty);
    },
  );

  test(
    'clearExpiredSession clears local store and resets auth state to null',
    () async {
      final store = _InMemorySessionStore(savedSession);
      final container = ProviderContainer(
        overrides: [
          waddlesSessionStoreProvider.overrideWithValue(store),
          waddlesClientProvider.overrideWithValue(
            makeClient(endpoints: const []),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(waddlesAuthProvider.future), savedSession);

      await container.read(waddlesAuthProvider.notifier).clearExpiredSession();
      expect(store.session, isNull);
      expect(store.clearCount, 1);
      expect(await container.read(waddlesAuthProvider.future), isNull);
    },
  );
}
