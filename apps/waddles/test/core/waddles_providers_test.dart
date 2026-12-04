import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/core/waddles_repository.dart';

class _FakeTokenProvider implements TokenProvider {
  @override
  Future<String?> accessToken() async => 'test-jwt';

  @override
  Future<bool> refresh() async => false;

  @override
  Stream<AuthEvent> get events => const Stream<AuthEvent>.empty();
}

PenguinApiClient _clientFor(MockClient mock) {
  return PenguinApiClient(
    config: AppConfig(
      productKey: 'waddlebot',
      appVersion: '0.1.0',
      environment: PenguinEnvironment.prealpha,
      apiBaseUrl: Uri.parse('https://api.waddles.example'),
      licenseServerUrl: 'https://license.penguintech.io',
    ),
    tokens: _FakeTokenProvider(),
    retry: const RetryPolicy(maxAttempts: 1),
    inner: mock,
  );
}

MockClient _successMock() {
  return MockClient((request) async {
    final path = request.url.path;
    if (path == '/api/v1/platform/communities') {
      return http.Response(
        jsonEncode({
          'communities': [
            {
              'id': '1',
              'publicId': 'comm-1',
              'name': 'penguintech',
              'displayName': 'PenguinTech',
              'memberCount': 10,
              'isActive': true,
              'isPublic': true,
              'communityType': 'tech',
            },
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/chat/channels')) {
      return http.Response(
        jsonEncode({
          'channels': [
            {'name': 'general', 'message_count': 4},
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/chat/history')) {
      return http.Response(
        jsonEncode({
          'has_more': false,
          'messages': [
            {
              'id': 1,
              'community_id': 'comm-1',
              'channel_name': 'general',
              'sender_username': 'alice',
              'content': 'hi',
              'message_type': 'text',
            },
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/live-activity')) {
      return http.Response(
        jsonEncode({
          'events': [
            {
              'id': 1,
              'community_id': 'comm-1',
              'platform': 'discord',
              'actor': 'alice',
              'occurred_at': '2026-11-30T12:00:00Z',
            },
          ],
        }),
        200,
      );
    }
    if (path == '/api/v1/user/profile') {
      return http.Response(
        jsonEncode({
          'profile': {
            'userId': 42,
            'username': 'alice',
            'displayName': 'Alice',
            'visibility': 'public',
            'showActivity': true,
            'showCommunities': true,
          },
        }),
        200,
      );
    }
    if (path.endsWith('/interact/channels')) {
      return http.Response(
        jsonEncode({
          'channels': [
            {'id': 10, 'name': 'ideas', 'channel_type': 'forum'},
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/interact/forum/10/posts')) {
      return http.Response(
        jsonEncode({
          'posts': [
            {'id': 201, 'channel_id': 10, 'title': 'Idea', 'body': 'Details'},
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/voice/rooms')) {
      return http.Response(
        jsonEncode({
          'rooms': [
            {
              'room_id': 'r1',
              'community_id': 'comm-1',
              'label': 'Lounge',
              'max_publishers': 8,
              'publisher_ids': <String>[],
              'subscriber_count': 1,
              'locked': false,
            },
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/town-hall')) {
      return http.Response(
        jsonEncode({
          'room_id': 'th-1',
          'label': 'Town Hall',
          'locked': false,
          'participant_count': 3,
          'created': true,
        }),
        200,
      );
    }
    if (path.endsWith('/streams')) {
      return http.Response(
        jsonEncode({
          'streams': [
            {
              'entityId': 's-1',
              'platform': 'twitch',
              'title': 'Live',
              'game': 'Dev',
              'thumbnailUrl': '',
              'viewerCount': 5,
              'isLive': true,
            },
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/reputation/me')) {
      return http.Response(
        jsonEncode({'community_score': 50, 'tenant_score': 100, 'rank': 1}),
        200,
      );
    }
    if (path.endsWith('/reputation/leaderboard') ||
        path.endsWith('/leaderboard/messages')) {
      return http.Response(
        jsonEncode({
          'leaderboard': [
            {'rank': 1, 'username': 'alice', 'value': 50},
          ],
        }),
        200,
      );
    }
    return http.Response('{}', 200);
  });
}

void main() {
  group('waddles_providers', () {
    test(
      'notifiers update state and empty-selection guards return defaults',
      () async {
        final container = ProviderContainer(
          overrides: [
            apiClientProvider.overrideWithValue(_clientFor(_successMock())),
          ],
        );
        addTearDown(container.dispose);

        expect(
          container.read(waddlesRepositoryProvider),
          isA<WaddlesRepository>(),
        );

        expect(container.read(communitySearchProvider), '');
        container.read(communitySearchProvider.notifier).setQuery('penguin');
        expect(container.read(communitySearchProvider), 'penguin');

        expect(container.read(selectedCommunityIdProvider), isNull);
        expect(container.read(selectedChannelProvider), isNull);
        expect(container.read(selectedForumChannelProvider), isNull);

        expect(await container.read(chatChannelsProvider.future), isEmpty);
        final emptyHistory = await container.read(chatHistoryProvider.future);
        expect(emptyHistory.messages, isEmpty);
        expect(emptyHistory.hasMore, isFalse);
        expect(await container.read(liveActivityProvider.future), isEmpty);
        expect(await container.read(interactChannelsProvider.future), isEmpty);
        expect(await container.read(forumPostsProvider.future), isEmpty);
        expect(await container.read(voiceRoomsProvider.future), isEmpty);
        expect(await container.read(townHallProvider.future), isNull);
        expect(await container.read(myReputationProvider.future), isNull);
        expect(
          await container.read(reputationLeaderboardProvider.future),
          isEmpty,
        );
        expect(
          await container.read(messageLeaderboardProvider.future),
          isEmpty,
        );
      },
    );

    test(
      'future providers resolve repository data when selections are set',
      () async {
        final container = ProviderContainer(
          overrides: [
            apiClientProvider.overrideWithValue(_clientFor(_successMock())),
          ],
        );
        addTearDown(container.dispose);

        container.read(selectedCommunityIdProvider.notifier).select('comm-1');
        container.read(selectedChannelProvider.notifier).select('general');
        container.read(selectedForumChannelProvider.notifier).select(10);

        expect(
          (await container.read(communitiesProvider.future)).single.publicId,
          'comm-1',
        );
        expect(
          (await container.read(chatChannelsProvider.future)).single.name,
          'general',
        );
        expect(
          (await container.read(
            chatHistoryProvider.future,
          )).messages.single.content,
          'hi',
        );
        expect(
          (await container.read(liveActivityProvider.future)).single.actor,
          'alice',
        );
        expect(
          (await container.read(userProfileProvider.future)).username,
          'alice',
        );
        expect(
          (await container.read(interactChannelsProvider.future)).single.id,
          10,
        );
        expect(
          (await container.read(forumPostsProvider.future)).single.id,
          201,
        );
        expect(
          (await container.read(voiceRoomsProvider.future)).single.roomId,
          'r1',
        );
        expect((await container.read(townHallProvider.future))?.roomId, 'th-1');
        expect(
          (await container.read(
            communityStreamsProvider('comm-1').future,
          )).single.entityId,
          's-1',
        );
        expect(
          (await container.read(myReputationProvider.future))?.communityScore,
          50,
        );
        expect(
          (await container.read(
            reputationLeaderboardProvider.future,
          )).single.username,
          'alice',
        );
        expect(
          (await container.read(
            messageLeaderboardProvider.future,
          )).single.username,
          'alice',
        );
      },
    );

    test(
      'future providers surface repository failures and townHall returns null on error',
      () async {
        final errorClient = _clientFor(
          MockClient((_) async => http.Response('{"error":"boom"}', 500)),
        );
        final container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [apiClientProvider.overrideWithValue(errorClient)],
        );
        addTearDown(container.dispose);

        container.read(selectedCommunityIdProvider.notifier).select('comm-1');
        container.read(selectedForumChannelProvider.notifier).select(10);

        await expectLater(
          container.read(communitiesProvider.future),
          throwsA(isA<Failure>()),
        );
        await expectLater(
          container.read(chatChannelsProvider.future),
          throwsA(isA<Failure>()),
        );
        await expectLater(
          container.read(chatHistoryProvider.future),
          throwsA(isA<Failure>()),
        );
        await expectLater(
          container.read(liveActivityProvider.future),
          throwsA(isA<Failure>()),
        );
        await expectLater(
          container.read(userProfileProvider.future),
          throwsA(isA<Failure>()),
        );
        await expectLater(
          container.read(interactChannelsProvider.future),
          throwsA(isA<Failure>()),
        );
        await expectLater(
          container.read(forumPostsProvider.future),
          throwsA(isA<Failure>()),
        );
        await expectLater(
          container.read(voiceRoomsProvider.future),
          throwsA(isA<Failure>()),
        );
        expect(await container.read(townHallProvider.future), isNull);
        await expectLater(
          container.read(communityStreamsProvider('comm-1').future),
          throwsA(isA<Failure>()),
        );
        await expectLater(
          container.read(myReputationProvider.future),
          throwsA(isA<Failure>()),
        );
        await expectLater(
          container.read(reputationLeaderboardProvider.future),
          throwsA(isA<Failure>()),
        );
        await expectLater(
          container.read(messageLeaderboardProvider.future),
          throwsA(isA<Failure>()),
        );
      },
    );
  });
}
