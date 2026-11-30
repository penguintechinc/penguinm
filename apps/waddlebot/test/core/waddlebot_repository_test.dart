import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:waddlebot/core/models/models.dart';
import 'package:waddlebot/core/waddlebot_repository.dart';

import '../fixtures/waddlebot_fixtures.dart';

class _RecordingLogger implements PenguinLogger {
  final List<(LogLevel, String, Map<String, Object?>)> records = [];

  @override
  void debug(String message, {Map<String, Object?> attributes = const {}}) =>
      log(LogLevel.debug, message, attributes: attributes);

  @override
  void error(
    String message, {
    Map<String, Object?> attributes = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => log(LogLevel.error, message, attributes: attributes, error: error);

  @override
  void info(String message, {Map<String, Object?> attributes = const {}}) =>
      log(LogLevel.info, message, attributes: attributes);

  @override
  void log(
    LogLevel level,
    String message, {
    Map<String, Object?> attributes = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    records.add((level, message, attributes));
  }

  @override
  void warn(String message, {Map<String, Object?> attributes = const {}}) =>
      log(LogLevel.warn, message, attributes: attributes);
}

class _RecordingMetrics implements MetricsSink {
  final List<(String, num, Map<String, Object?>)> counters = [];

  @override
  void counter(
    String name,
    num value, {
    Map<String, Object?> attributes = const {},
  }) {
    counters.add((name, value, attributes));
  }

  @override
  void gauge(
    String name,
    num value, {
    Map<String, Object?> attributes = const {},
  }) {}

  @override
  void histogram(
    String name,
    num value, {
    Map<String, Object?> attributes = const {},
  }) {}
}

class _RecordingSpan implements SpanHandle {
  _RecordingSpan(this.name, this.attributes);

  final String name;
  final Map<String, Object?> attributes;
  bool ended = false;
  Object? recordedError;

  @override
  void end() {
    ended = true;
  }

  @override
  void recordError(Object error, [StackTrace? stack]) {
    recordedError = error;
  }

  @override
  void setAttribute(String key, Object? value) {
    attributes[key] = value;
  }

  @override
  String get traceparent =>
      '00-00000000000000000000000000000001-0000000000000001-01';
}

class _RecordingTraces implements TraceSink {
  final List<_RecordingSpan> spans = [];

  @override
  SpanHandle startSpan(
    String name, {
    SpanHandle? parent,
    Map<String, Object?> attributes = const {},
  }) {
    final span = _RecordingSpan(name, Map<String, Object?>.of(attributes));
    spans.add(span);
    return span;
  }
}

void main() {
  const cid = WaddleBotFixtures.streamerCommunityId;
  final baseUrl = Uri.parse('https://api.waddles.test');

  late List<http.Request> capturedRequests;
  late _RecordingLogger logger;
  late _RecordingMetrics metrics;
  late _RecordingTraces traces;

  WaddleBotRepository buildRepo(
    Future<http.Response> Function(http.Request) handler, {
    Uri? overrideBaseUrl,
  }) {
    capturedRequests = [];
    logger = _RecordingLogger();
    metrics = _RecordingMetrics();
    traces = _RecordingTraces();

    final mock = MockClient((req) async {
      capturedRequests.add(req);
      return handler(req);
    });
    final api = PenguinApiClient(
      config: AppConfig(
        productKey: 'waddlebot',
        environment: PenguinEnvironment.prealpha,
        apiBaseUrl: baseUrl,
        licenseServerUrl: 'https://license.penguintech.io',
        appVersion: '0.1.0',
      ),
      tokens: FakeTokenProvider(initialToken: 'test-jwt'),
      retry: const RetryPolicy(maxAttempts: 1),
      inner: mock,
    );
    return WaddleBotRepository(
      api,
      logger: logger,
      metrics: metrics,
      traces: traces,
      apiBaseUrl: overrideBaseUrl ?? baseUrl,
    );
  }

  group('WaddleBotRepository reads & mutations', () {
    test('communities, connected platforms, and settings', () async {
      final repo = buildRepo((req) async {
        return switch ((req.method, req.url.path)) {
          ('GET', '/api/v1/platform/communities') => http.Response(
            jsonEncode({'communities': WaddleBotFixtures.communitiesJson()}),
            200,
          ),
          ('GET', '/api/v1/admin/$cid/connected-platforms') => http.Response(
            jsonEncode({
              'connectedPlatforms': WaddleBotFixtures.connectedPlatformsJson(),
            }),
            200,
          ),
          ('GET', '/api/v1/admin/$cid/settings') => http.Response(
            jsonEncode({'settings': WaddleBotFixtures.communitySettingsJson()}),
            200,
          ),
          ('PUT', '/api/v1/admin/$cid/settings') => http.Response(
            jsonEncode({'success': true}),
            200,
          ),
          _ => http.Response('Not found', 404),
        };
      });

      final communities = await repo.fetchCommunities(search: 'pixel');
      expect(communities.isOk, isTrue);
      expect(communities.valueOrNull, hasLength(4));
      expect(capturedRequests.last.url.queryParameters['search'], 'pixel');

      final platforms = await repo.fetchConnectedPlatforms(cid);
      expect(platforms.valueOrNull, hasLength(4));

      final settings = await repo.fetchCommunitySettings(cid);
      expect(settings.valueOrNull?.displayName, 'PixelPenguin Live');

      final updated = await repo.updateCommunitySettings(
        cid,
        displayName: 'Updated',
        isPublic: true,
      );
      expect(updated.isOk, isTrue);
      expect(metrics.counters.last.$1, 'waddlebot.action');
      expect(traces.spans.last.ended, isTrue);
      expect(logger.records.last.$1, LogLevel.info);
    });

    test(
      'streaming status, destinations, forceCut, and live activity',
      () async {
        final repo = buildRepo((req) async {
          return switch ((req.method, req.url.path)) {
            ('GET', '/api/v1/admin/$cid/streams/status') => http.Response(
              jsonEncode({'status': WaddleBotFixtures.streamStatusJson()}),
              200,
            ),
            ('GET', '/api/v1/admin/$cid/streams/destinations') => http.Response(
              jsonEncode({
                'destinations': WaddleBotFixtures.streamDestinationsJson(),
              }),
              200,
            ),
            (
              'PUT',
              '/api/v1/admin/$cid/streams/destinations/dest-twitch-1/force-cut',
            ) =>
              http.Response(
                jsonEncode({
                  'destination': {
                    ...WaddleBotFixtures.streamDestinationsJson().first,
                    'force_cut': true,
                  },
                }),
                200,
              ),
            ('GET', '/api/v1/community/$cid/live-activity') => http.Response(
              jsonEncode({'events': WaddleBotFixtures.liveBotEventsJson()}),
              200,
            ),
            _ => http.Response('Not found', 404),
          };
        });

        expect(
          (await repo.fetchStreamStatus(cid)).valueOrNull?.isStreaming,
          isTrue,
        );
        expect(
          (await repo.fetchStreamDestinations(cid)).valueOrNull,
          hasLength(4),
        );

        final cut = await repo.forceCutDestination(
          cid,
          'dest-twitch-1',
          forceCut: true,
        );
        expect(cut.valueOrNull?.forceCut, isTrue);
        expect(jsonDecode(capturedRequests.last.body), {'force_cut': true});

        final activity = await repo.fetchLiveActivity(cid, limit: 25);
        expect(activity.valueOrNull, hasLength(4));
        expect(capturedRequests.last.url.queryParameters['limit'], '25');
      },
    );

    test(
      'chat channels and history use literal channelName/before/limit query params',
      () async {
        final repo = buildRepo((req) async {
          return switch ((req.method, req.url.path)) {
            ('GET', '/api/v1/community/$cid/chat/channels') => http.Response(
              jsonEncode({'channels': WaddleBotFixtures.chatChannelsJson()}),
              200,
            ),
            ('GET', '/api/v1/community/$cid/chat/history') => http.Response(
              jsonEncode({
                'messages': WaddleBotFixtures.chatMessagesJson(),
                'has_more': true,
              }),
              200,
            ),
            _ => http.Response('Not found', 404),
          };
        });

        expect((await repo.fetchChatChannels(cid)).valueOrNull, hasLength(4));

        final history = await repo.fetchChatHistory(
          cid,
          channelName: 'live-chat',
          limit: 30,
          before: '2026-11-30T13:20:00Z',
        );
        expect(history.valueOrNull?.hasMore, isTrue);
        final qp = capturedRequests.last.url.queryParameters;
        expect(qp['channelName'], 'live-chat');
        expect(qp['before'], '2026-11-30T13:20:00Z');
        expect(qp['limit'], '30');
      },
    );

    test(
      'members, reputation, soft-bans, and DELETE JSON body for removeMember',
      () async {
        final repo = buildRepo((req) async {
          return switch ((req.method, req.url.path)) {
            ('GET', '/api/v1/admin/$cid/members') => http.Response(
              jsonEncode({
                'members': WaddleBotFixtures.membersJson(),
                'pagination': {
                  'page': 1,
                  'limit': 25,
                  'total': 4,
                  'totalPages': 1,
                },
              }),
              200,
            ),
            ('PUT', '/api/v1/admin/$cid/members/14/role') => http.Response(
              jsonEncode({'success': true}),
              200,
            ),
            ('PUT', '/api/v1/admin/$cid/members/14/reputation') =>
              http.Response(
                jsonEncode({
                  'reputation': {
                    'score': 315,
                    'label': 'Poor',
                    'shortLabel': 'Poor',
                    'tierMin': 300,
                    'tierMax': 579,
                  },
                }),
                200,
              ),
            ('DELETE', '/api/v1/admin/$cid/members/14') => http.Response(
              jsonEncode({'success': true}),
              200,
            ),
            ('GET', '/api/v1/admin/$cid/reputation/at-risk') => http.Response(
              jsonEncode({'members': WaddleBotFixtures.atRiskMembersJson()}),
              200,
            ),
            ('GET', '/api/v1/admin/$cid/reputation/history') => http.Response(
              jsonEncode({
                'entries': WaddleBotFixtures.reputationHistoryJson(),
              }),
              200,
            ),
            ('GET', '/api/v1/admin/$cid/reputation/soft-bans') => http.Response(
              jsonEncode({'softBans': WaddleBotFixtures.softBansJson()}),
              200,
            ),
            ('PUT', '/api/v1/admin/$cid/reputation/soft-bans/14') =>
              http.Response(jsonEncode({'success': true}), 200),
            ('DELETE', '/api/v1/admin/$cid/reputation/soft-bans/14') =>
              http.Response(jsonEncode({'success': true}), 200),
            ('GET', '/api/v1/admin/$cid/reputation/config') => http.Response(
              jsonEncode(WaddleBotFixtures.reputationConfigJson()),
              200,
            ),
            ('PUT', '/api/v1/admin/$cid/reputation/config') => http.Response(
              jsonEncode(WaddleBotFixtures.reputationConfigJson()),
              200,
            ),
            _ => http.Response('Not found', 404),
          };
        });

        expect(
          (await repo.fetchMembers(cid, search: 'spam')).valueOrNull?.members,
          hasLength(4),
        );
        expect(
          (await repo.updateMemberRole(cid, 14, role: 'member')).isOk,
          isTrue,
        );
        expect(
          (await repo.adjustReputation(
            cid,
            14,
            amount: -25,
            reason: 'spam',
          )).valueOrNull?.score,
          315,
        );

        final removeRes = await repo.removeMember(cid, 14, reason: 'Phishing');
        expect(removeRes.isOk, isTrue);
        expect(capturedRequests.last.method, 'DELETE');
        expect(jsonDecode(capturedRequests.last.body), {'reason': 'Phishing'});

        expect((await repo.fetchAtRiskMembers(cid)).valueOrNull, hasLength(4));
        expect(
          (await repo.fetchReputationHistory(cid, userId: 14)).valueOrNull,
          hasLength(4),
        );
        expect((await repo.fetchSoftBans(cid)).valueOrNull, hasLength(4));
        expect(
          (await repo.setSoftBan(
            cid,
            14,
            expiresAt: '2026-12-01T00:00:00Z',
          )).isOk,
          isTrue,
        );
        expect((await repo.clearSoftBan(cid, 14)).isOk, isTrue);
        expect(
          (await repo.fetchReputationConfig(cid)).valueOrNull?.softBanFloor,
          450,
        );
        expect(
          (await repo.updateReputationConfig(cid, softBanFloor: 460)).isOk,
          isTrue,
        );
      },
    );

    test('staff channels, roles, overrides, and forum posts/replies', () async {
      final repo = buildRepo((req) async {
        return switch ((req.method, req.url.path)) {
          ('GET', '/api/v1/admin/$cid/interaction/channels') => http.Response(
            jsonEncode({
              'channels': WaddleBotFixtures.interactionChannelsJson(),
            }),
            200,
          ),
          ('POST', '/api/v1/admin/$cid/interaction/channels') => http.Response(
            jsonEncode({
              'channel': WaddleBotFixtures.interactionChannelsJson().first,
            }),
            201,
          ),
          ('GET', '/api/v1/admin/$cid/interaction/roles') => http.Response(
            jsonEncode({'roles': WaddleBotFixtures.communityRolesJson()}),
            200,
          ),
          ('GET', '/api/v1/admin/$cid/interaction/channels/1/permissions') =>
            http.Response(
              jsonEncode({
                'overrides': [
                  {
                    'id': 1,
                    'hub_channel_id': 1,
                    'community_role_id': 3,
                    'role_name': 'member',
                    'deny_scopes': ['channels:view'],
                    'grant_scopes': <String>[],
                  },
                ],
              }),
              200,
            ),
          ('PUT', '/api/v1/admin/$cid/interaction/channels/1/permissions') =>
            http.Response(jsonEncode({'success': true}), 200),
          ('GET', '/api/v1/community/$cid/interact/forum/1/posts') =>
            http.Response(
              jsonEncode({'posts': WaddleBotFixtures.staffForumPostsJson()}),
              200,
            ),
          ('GET', '/api/v1/community/$cid/interact/forum/1/posts/201') =>
            http.Response(
              jsonEncode({
                'post': WaddleBotFixtures.staffForumPostsJson().first,
              }),
              200,
            ),
          ('POST', '/api/v1/community/$cid/interact/forum/1/posts') =>
            http.Response(
              jsonEncode({
                'post': WaddleBotFixtures.staffForumPostsJson().first,
              }),
              201,
            ),
          ('POST', '/api/v1/community/$cid/interact/forum/posts/201/replies') =>
            http.Response(
              jsonEncode({
                'reply': {
                  'id': 302,
                  'author_username': 'mod_alex',
                  'content': 'Acknowledged.',
                },
              }),
              201,
            ),
          _ => http.Response('Not found', 404),
        };
      });

      expect(
        (await repo.fetchInteractionChannels(cid)).valueOrNull,
        hasLength(4),
      );
      expect(
        (await repo.createInteractionChannel(cid, name: 'mod-incidents')).isOk,
        isTrue,
      );
      expect((await repo.fetchCommunityRoles(cid)).valueOrNull, hasLength(4));
      expect(
        (await repo.fetchChannelOverrides(
          cid,
          1,
        )).valueOrNull?.first.deniesMemberView,
        isTrue,
      );
      expect((await repo.updateChannelOverrides(cid, 1, [])).isOk, isTrue);
      final postsRes = await repo.fetchForumPosts(cid, 1);
      expect(
        postsRes.isOk,
        isTrue,
        reason: postsRes.fold((_) => '', (f) => f.message),
      );
      expect(postsRes.valueOrNull, hasLength(4));
      expect(
        (await repo.fetchForumPost(cid, 1, 201)).valueOrNull?.replies,
        hasLength(1),
      );
      expect(
        (await repo.createForumPost(cid, 1, title: 'T', body: 'B')).isOk,
        isTrue,
      );
      expect(
        (await repo.createForumReply(cid, 201, body: 'Acknowledged.')).isOk,
        isTrue,
      );
    });

    test(
      'modules, commands (no success wrapper), shoutouts, AI chatter, announcements, polls',
      () async {
        final repo = buildRepo((req) async {
          return switch ((req.method, req.url.path)) {
            ('GET', '/api/v1/admin/$cid/modules') => http.Response(
              jsonEncode({'modules': WaddleBotFixtures.botModulesJson()}),
              200,
            ),
            ('PUT', '/api/v1/admin/$cid/modules/1/config') => http.Response(
              jsonEncode({'success': true}),
              200,
            ),
            ('GET', '/api/v1/admin/$cid/commands') => http.Response(
              jsonEncode({'commands': WaddleBotFixtures.botCommandsJson()}),
              200,
            ),
            ('GET', '/api/v1/admin/$cid/shoutout/config') => http.Response(
              jsonEncode({'config': WaddleBotFixtures.shoutoutConfigJson()}),
              200,
            ),
            ('PUT', '/api/v1/admin/$cid/shoutout/config') => http.Response(
              jsonEncode({'config': WaddleBotFixtures.shoutoutConfigJson()}),
              200,
            ),
            ('GET', '/api/v1/admin/$cid/shoutout/creators') => http.Response(
              jsonEncode({
                'creators': WaddleBotFixtures.shoutoutCreatorsJson(),
              }),
              200,
            ),
            ('POST', '/api/v1/admin/$cid/shoutout/creators') => http.Response(
              jsonEncode({
                'creator': WaddleBotFixtures.shoutoutCreatorsJson().first,
              }),
              201,
            ),
            ('DELETE', '/api/v1/admin/$cid/shoutout/creators/1') =>
              http.Response(jsonEncode({'success': true}), 200),
            ('GET', '/api/v1/admin/$cid/shoutout/history') => http.Response(
              jsonEncode({'history': WaddleBotFixtures.shoutoutHistoryJson()}),
              200,
            ),
            ('GET', '/api/v1/admin/$cid/ai-chatter/config') => http.Response(
              jsonEncode({'config': WaddleBotFixtures.aiChatterConfigJson()}),
              200,
            ),
            ('PUT', '/api/v1/admin/$cid/ai-chatter/config') => http.Response(
              jsonEncode({'config': WaddleBotFixtures.aiChatterConfigJson()}),
              200,
            ),
            ('GET', '/api/v1/admin/$cid/announcements') => http.Response(
              jsonEncode({'data': WaddleBotFixtures.announcementsJson()}),
              200,
            ),
            ('POST', '/api/v1/admin/$cid/announcements') => http.Response(
              jsonEncode({'data': WaddleBotFixtures.announcementsJson().first}),
              201,
            ),
            ('POST', '/api/v1/admin/$cid/announcements/1/publish') =>
              http.Response(
                jsonEncode({
                  'data': WaddleBotFixtures.announcementsJson().first,
                }),
                200,
              ),
            ('POST', '/api/v1/admin/$cid/announcements/1/broadcast') =>
              http.Response(jsonEncode({'success': true}), 200),
            ('GET', '/api/v1/admin/$cid/polls') => http.Response(
              jsonEncode({'polls': WaddleBotFixtures.pollsJson()}),
              200,
            ),
            ('POST', '/api/v1/admin/$cid/polls') => http.Response(
              jsonEncode({'poll': WaddleBotFixtures.pollsJson().first}),
              201,
            ),
            ('DELETE', '/api/v1/admin/$cid/polls/1') => http.Response(
              jsonEncode({'success': true}),
              200,
            ),
            _ => http.Response('Not found', 404),
          };
        });

        expect((await repo.fetchModules(cid)).valueOrNull, hasLength(4));
        expect(
          (await repo.updateModuleConfig(cid, 1, isEnabled: false)).isOk,
          isTrue,
        );
        expect((await repo.fetchCommands(cid)).valueOrNull, hasLength(4));
        expect(
          (await repo.fetchShoutoutConfig(cid)).valueOrNull?.soEnabled,
          isTrue,
        );
        expect(
          (await repo.updateShoutoutConfig(cid, const ShoutoutConfig())).isOk,
          isTrue,
        );
        expect(
          (await repo.fetchShoutoutCreators(cid)).valueOrNull,
          hasLength(4),
        );
        expect(
          (await repo.addShoutoutCreator(
            cid,
            platform: 'twitch',
            username: 'cozy_coder',
          )).isOk,
          isTrue,
        );
        expect((await repo.removeShoutoutCreator(cid, 1)).isOk, isTrue);
        expect(
          (await repo.fetchShoutoutHistory(cid)).valueOrNull,
          hasLength(4),
        );
        expect(
          (await repo.fetchAiChatterConfig(cid)).valueOrNull?.enabled,
          isTrue,
        );
        expect(
          (await repo.updateAiChatterConfig(cid, enabled: false)).isOk,
          isTrue,
        );
        expect((await repo.fetchAnnouncements(cid)).valueOrNull, hasLength(4));
        expect(
          (await repo.createAnnouncement(cid, title: 'T', content: 'C')).isOk,
          isTrue,
        );
        expect((await repo.publishAnnouncement(cid, 1)).isOk, isTrue);
        expect((await repo.broadcastAnnouncement(cid, 1)).isOk, isTrue);
        expect((await repo.fetchPolls(cid)).valueOrNull, hasLength(4));
        expect(
          (await repo.createPoll(
            cid,
            question: 'Q?',
            options: ['A', 'B'],
            durationMinutes: 10,
          )).isOk,
          isTrue,
        );
        expect((await repo.deletePoll(cid, 1)).isOk, isTrue);
      },
    );

    test(
      'handles 503 AI_CHATTER_UNAVAILABLE, 403 DELETE, and records span errors',
      () async {
        final repo = buildRepo((req) async {
          if (req.url.path.endsWith('/ai-chatter/config')) {
            return http.Response(
              jsonEncode({
                'success': false,
                'error': {
                  'code': 'AI_CHATTER_UNAVAILABLE',
                  'message':
                      'AI Chatter is not available on this deployment yet',
                },
              }),
              503,
            );
          }
          return http.Response('Forbidden', 403);
        });

        final aiRes = await repo.fetchAiChatterConfig(cid);
        expect(aiRes.isOk, isFalse);
        expect((aiRes as Err<AiChatterConfig>).failure, isA<ServerFailure>());
        expect((aiRes.failure as ServerFailure).statusCode, 503);

        final delRes = await repo.removeMember(cid, 14, reason: 'spam');
        expect(delRes.isOk, isFalse);
        expect((delRes as Err<void>).failure, isA<AuthFailure>());
        expect(traces.spans.last.recordedError, isNotNull);
      },
    );
  });
}
