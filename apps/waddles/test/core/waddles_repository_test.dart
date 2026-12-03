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

    test(
      'covers fetchChatHistory beforeId, flat updateProfile, forum posts/replies, town hall, voice actions, and message leaderboard',
      () async {
        final seenPaths = <String>[];
        final seenQueries = <Map<String, String>>[];
        final repo = WaddlesRepository(
          _clientFor(
            MockClient((request) async {
              final path = request.url.path;
              seenPaths.add('${request.method} $path');
              seenQueries.add(request.url.queryParameters);
              if (path.endsWith('/chat/history')) {
                return http.Response(
                  jsonEncode({'messages': <Object?>[], 'has_more': false}),
                  200,
                );
              }
              if (path == '/api/v1/user/profile' && request.method == 'PUT') {
                return http.Response(
                  jsonEncode({
                    'userId': 42,
                    'username': 'alice',
                    'displayName': 'Alice Flat',
                    'bio': 'New bio',
                    'location': 'NYC',
                    'websiteUrl': 'https://example.com',
                    'visibility': 'private',
                    'showActivity': false,
                    'showCommunities': false,
                  }),
                  200,
                );
              }
              if (path.endsWith('/interact/forum/10/posts') &&
                  request.method == 'GET') {
                return http.Response(
                  jsonEncode({
                    'posts': [
                      {
                        'id': 201,
                        'channel_id': 10,
                        'title': 'Post 1',
                        'body': 'Body 1',
                      },
                    ],
                  }),
                  200,
                );
              }
              if (path.endsWith('/interact/forum/10/posts/201')) {
                return http.Response(
                  jsonEncode({
                    'post': {
                      'id': 201,
                      'channel_id': 10,
                      'title': 'Post 1',
                      'body': 'Body 1',
                    },
                  }),
                  200,
                );
              }
              if (path.endsWith('/posts/201/replies')) {
                return http.Response(
                  jsonEncode({
                    'reply': {'id': 301, 'post_id': 201, 'body': 'Nice!'},
                  }),
                  201,
                );
              }
              if (path.endsWith('/town-hall') && request.method == 'POST') {
                return http.Response(
                  jsonEncode({
                    'room_id': 'th-2',
                    'label': 'Town Hall',
                    'locked': false,
                    'participant_count': 1,
                    'created': true,
                  }),
                  200,
                );
              }
              if (path.endsWith('/voice/rooms') && request.method == 'POST') {
                return http.Response(
                  jsonEncode({
                    'room_id': 'r-2',
                    'community_id': 'c-1',
                    'label': 'Study',
                    'max_publishers': 8,
                    'publisher_ids': <String>[],
                    'subscriber_count': 0,
                    'locked': false,
                  }),
                  201,
                );
              }
              if (path.endsWith('/raise-hand')) {
                return http.Response(
                  jsonEncode({
                    'hand': {
                      'participant_id': 'p1',
                      'display_name': 'Alice',
                      'raised_at': 1000,
                    },
                  }),
                  200,
                );
              }
              if (path.endsWith('/lower-hand')) {
                return http.Response('{}', 200);
              }
              if (path.endsWith('/leaderboard/messages')) {
                return http.Response(
                  jsonEncode({
                    'leaderboard': [
                      {'rank': 1, 'username': 'bob', 'value': 42},
                    ],
                  }),
                  200,
                );
              }
              return http.Response('[]', 200);
            }),
          ),
        );

        final history = await repo.fetchChatHistory(
          'c-1',
          beforeId: 99,
          limit: 10,
        );
        expect(history.isOk, isTrue);
        expect(seenQueries.last['before_id'], '99');

        final updated = await repo.updateProfile(
          displayName: 'Alice Flat',
          bio: 'New bio',
          location: 'NYC',
          websiteUrl: 'https://example.com',
          visibility: 'private',
          showActivity: false,
          showCommunities: false,
        );
        expect(updated.valueOrNull!.displayName, 'Alice Flat');

        final posts = await repo.fetchForumPosts('c-1', 10, page: 2, limit: 15);
        expect(posts.valueOrNull!.single.id, 201);

        final singlePost = await repo.fetchForumPost('c-1', 10, 201);
        expect(singlePost.valueOrNull!.title, 'Post 1');

        final reply = await repo.createForumReply('c-1', 201, body: 'Nice!');
        expect(reply.valueOrNull!.id, 301);

        final th = await repo.ensureTownHall('c-1');
        expect(th.valueOrNull!.roomId, 'th-2');

        final room = await repo.createVoiceRoom('c-1', label: 'Study');
        expect(room.valueOrNull!.label, 'Study');

        final hand = await repo.raiseHand('c-1', 'r-2');
        expect(hand.valueOrNull!.participantId, 'p1');

        final lowered = await repo.lowerHand('c-1', 'r-2');
        expect(lowered.isOk, isTrue);

        final msgLb = await repo.fetchMessageLeaderboard(
          'c-1',
          period: 'month',
        );
        expect(msgLb.valueOrNull!.single.username, 'bob');
        expect(seenQueries.last['period'], 'month');

        // Exercise _asMap fallback when server returns non-Map JSON (e.g. list).
        final emptyFallback = await repo.fetchCommunities();
        expect(emptyFallback.valueOrNull, isEmpty);
      },
    );
  });
}
