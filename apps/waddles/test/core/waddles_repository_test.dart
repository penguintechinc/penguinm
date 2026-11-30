import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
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

void main() {
  group('WaddlesRepository', () {
    test('fetchCommunities sends search query and decodes list', () async {
      late Uri requestedUri;
      final repo = WaddlesRepository(
        _clientFor(
          MockClient((request) async {
            requestedUri = request.url;
            return http.Response(
              jsonEncode({
                'success': true,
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
              headers: {'content-type': 'application/json'},
            );
          }),
        ),
      );

      final result = await repo.fetchCommunities(search: 'penguin');
      expect(requestedUri.path, '/api/v1/platform/communities');
      expect(requestedUri.queryParameters['search'], 'penguin');
      expect(result.isOk, isTrue);
      expect(result.valueOrNull, hasLength(1));
      expect(result.valueOrNull!.first.displayName, 'PenguinTech');
    });

    test('joinCommunity posts to join endpoint', () async {
      late String method;
      late String path;
      final repo = WaddlesRepository(
        _clientFor(
          MockClient((request) async {
            method = request.method;
            path = request.url.path;
            return http.Response('{}', 200);
          }),
        ),
      );

      final result = await repo.joinCommunity('comm-1');
      expect(method, 'POST');
      expect(path, '/api/v1/communities/comm-1/join');
      expect(result.isOk, isTrue);
    });

    test('fetchChatChannels and fetchChatHistory decode responses', () async {
      final repo = WaddlesRepository(
        _clientFor(
          MockClient((request) async {
            if (request.url.path.endsWith('/chat/channels')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'channels': [
                    {'name': 'general', 'message_count': 3},
                  ],
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'success': true,
                'has_more': true,
                'messages': [
                  {
                    'id': 1,
                    'community_id': 'comm-1',
                    'channel_name': 'general',
                    'sender_username': 'alice',
                    'content': 'hello',
                    'message_type': 'text',
                  },
                ],
              }),
              200,
            );
          }),
        ),
      );

      final channels = await repo.fetchChatChannels('comm-1');
      expect(channels.valueOrNull, hasLength(1));
      expect(channels.valueOrNull!.first.name, 'general');

      final history = await repo.fetchChatHistory('comm-1', channel: 'general');
      expect(history.valueOrNull!.hasMore, isTrue);
      expect(history.valueOrNull!.messages.single.content, 'hello');
    });

    test('fetchLiveActivity decodes events', () async {
      final repo = WaddlesRepository(
        _clientFor(
          MockClient((request) async {
            return http.Response(
              jsonEncode({
                'success': true,
                'events': [
                  {
                    'id': 5,
                    'community_id': 'comm-1',
                    'platform': 'discord',
                    'actor': 'alice',
                    'message_in': '!ping',
                    'reply_out': 'Pong!',
                    'occurred_at': '2026-11-30T12:00:00Z',
                  },
                ],
              }),
              200,
            );
          }),
        ),
      );

      final result = await repo.fetchLiveActivity('comm-1');
      expect(result.valueOrNull, hasLength(1));
      expect(result.valueOrNull!.single.replyOut, 'Pong!');
    });

    test('fetchProfile and updateProfile decode UserProfile', () async {
      final repo = WaddlesRepository(
        _clientFor(
          MockClient((request) async {
            return http.Response(
              jsonEncode({
                'success': true,
                'profile': {
                  'userId': 42,
                  'username': 'alice',
                  'displayName': request.method == 'PUT' ? 'Alice 2' : 'Alice',
                  'visibility': 'public',
                  'showActivity': true,
                  'showCommunities': true,
                },
              }),
              200,
            );
          }),
        ),
      );

      final fetched = await repo.fetchProfile();
      expect(fetched.valueOrNull!.displayName, 'Alice');

      final updated = await repo.updateProfile(displayName: 'Alice 2');
      expect(updated.valueOrNull!.displayName, 'Alice 2');
    });

    test('returns Err on server error', () async {
      final repo = WaddlesRepository(
        _clientFor(
          MockClient((_) async => http.Response('{"error":"boom"}', 500)),
        ),
      );

      final result = await repo.fetchCommunities();
      expect(result.isOk, isFalse);
    });

    test(
      'fetches forums, voice rooms, town hall, streams, and leaderboards',
      () async {
        final repo = WaddlesRepository(
          _clientFor(
            MockClient((request) async {
              final path = request.url.path;
              if (path.endsWith('/interact/channels')) {
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'channels': [
                      {'id': 10, 'name': 'ideas', 'channel_type': 'forum'},
                    ],
                  }),
                  200,
                );
              }
              if (path.endsWith('/posts') && request.method == 'POST') {
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'post': {
                      'id': 99,
                      'channel_id': 10,
                      'title': 'New',
                      'body': 'Body',
                    },
                  }),
                  201,
                );
              }
              if (path.endsWith('/town-hall')) {
                return http.Response(
                  jsonEncode({
                    'room_id': 'th-1',
                    'label': 'Town Hall',
                    'locked': false,
                    'participant_count': 5,
                    'created': true,
                  }),
                  200,
                );
              }
              if (path.endsWith('/voice/rooms')) {
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'rooms': [
                      {
                        'room_id': 'r-1',
                        'community_id': 'c-1',
                        'label': 'Lounge',
                        'max_publishers': 8,
                        'publisher_ids': <String>[],
                        'subscriber_count': 2,
                        'locked': false,
                      },
                    ],
                  }),
                  200,
                );
              }
              if (path.endsWith('/streams')) {
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'streams': [
                      {
                        'entityId': 's-1',
                        'platform': 'twitch',
                        'title': 'Live Dev',
                        'game': 'Coding',
                        'thumbnailUrl': '',
                        'viewerCount': 12,
                        'isLive': true,
                      },
                    ],
                  }),
                  200,
                );
              }
              return http.Response(
                jsonEncode({
                  'success': true,
                  'community_score': 50,
                  'tenant_score': 100,
                  'leaderboard': [
                    {'rank': 1, 'username': 'alice', 'value': 50},
                  ],
                }),
                200,
              );
            }),
          ),
        );

        final channels = await repo.fetchInteractChannels('c-1');
        expect(channels.valueOrNull!.single.name, 'ideas');

        final created = await repo.createForumPost(
          'c-1',
          10,
          title: 'New',
          body: 'Body',
        );
        expect(created.valueOrNull!.id, 99);

        final th = await repo.fetchTownHall('c-1');
        expect(th.valueOrNull!.participantCount, 5);

        final rooms = await repo.fetchVoiceRooms('c-1');
        expect(rooms.valueOrNull!.single.label, 'Lounge');

        final streams = await repo.fetchCommunityStreams('c-1');
        expect(streams.valueOrNull!.single.viewerCount, 12);

        final rep = await repo.fetchMyReputation('c-1');
        expect(rep.valueOrNull!.communityScore, 50);

        final lb = await repo.fetchReputationLeaderboard('c-1');
        expect(lb.valueOrNull!.single.username, 'alice');
      },
    );
  });
}
