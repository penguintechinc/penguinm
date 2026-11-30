import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:waddlebot/core/models/models.dart';
import 'package:waddlebot/core/waddlebot_providers.dart';
import 'package:waddlebot/core/widgets/user_reputation_sheet.dart';

import '../fixtures/waddlebot_fixtures.dart';

class _FakeAppConfigController extends AppConfigController {
  _FakeAppConfigController(this._config);
  final AppConfig _config;
  @override
  AppConfig build() => _config;
}

void main() {
  const cid = WaddleBotFixtures.streamerCommunityId;
  final baseUrl = Uri.parse('https://api.waddles.test');
  final testConfig = AppConfig(
    productKey: 'waddlebot',
    environment: PenguinEnvironment.prealpha,
    apiBaseUrl: baseUrl,
    licenseServerUrl: 'https://license.penguintech.io',
    appVersion: '0.1.0',
  );

  ProviderContainer createContainer({
    required Future<http.Response> Function(http.Request) handler,
    InMemoryOfflineStore? store,
  }) {
    final api = PenguinApiClient(
      config: testConfig,
      tokens: FakeTokenProvider(initialToken: 'test-jwt'),
      retry: const RetryPolicy(maxAttempts: 1),
      inner: MockClient(handler),
    );
    final offlineStore = store ?? InMemoryOfflineStore();

    return ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        offlineStoreProvider.overrideWithValue(offlineStore),
        clockProvider.overrideWithValue(
          FakeClock(DateTime.utc(2026, 11, 30, 13, 0)),
        ),
        appConfigProvider.overrideWith(
          () => _FakeAppConfigController(testConfig),
        ),
      ],
    );
  }

  Future<http.Response> happyHandler(http.Request req) async {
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
      ('GET', '/api/v1/community/$cid/live-activity') => http.Response(
        jsonEncode({'events': WaddleBotFixtures.liveBotEventsJson()}),
        200,
      ),
      ('GET', '/api/v1/community/$cid/chat/channels') => http.Response(
        jsonEncode({'channels': WaddleBotFixtures.chatChannelsJson()}),
        200,
      ),
      ('GET', '/api/v1/community/$cid/chat/history') => http.Response(
        jsonEncode({
          'messages': WaddleBotFixtures.chatMessagesJson(),
          'has_more': false,
        }),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/reputation/at-risk') => http.Response(
        jsonEncode({'members': WaddleBotFixtures.atRiskMembersJson()}),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/reputation/soft-bans') => http.Response(
        jsonEncode({'softBans': WaddleBotFixtures.softBansJson()}),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/members') => http.Response(
        jsonEncode({
          'members': WaddleBotFixtures.membersJson(),
          'pagination': {'page': 1, 'limit': 25, 'total': 4, 'totalPages': 1},
        }),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/reputation/config') => http.Response(
        jsonEncode(WaddleBotFixtures.reputationConfigJson()),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/reputation/history') => http.Response(
        jsonEncode({'entries': WaddleBotFixtures.reputationHistoryJson()}),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/interaction/channels') => http.Response(
        jsonEncode({'channels': WaddleBotFixtures.interactionChannelsJson()}),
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
      ('GET', final p)
          when p.startsWith('/api/v1/admin/$cid/interaction/channels/') &&
              p.endsWith('/permissions') =>
        http.Response(jsonEncode({'overrides': <Object?>[]}), 200),
      ('GET', '/api/v1/community/$cid/interact/forum/1/posts') => http.Response(
        jsonEncode({'posts': WaddleBotFixtures.staffForumPostsJson()}),
        200,
      ),
      ('GET', '/api/v1/community/$cid/interact/forum/1/posts/201') =>
        http.Response(
          jsonEncode({'post': WaddleBotFixtures.staffForumPostsJson().first}),
          200,
        ),
      ('GET', '/api/v1/admin/$cid/interaction/roles') => http.Response(
        jsonEncode({'roles': WaddleBotFixtures.communityRolesJson()}),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/modules') => http.Response(
        jsonEncode({'modules': WaddleBotFixtures.botModulesJson()}),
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
      ('GET', '/api/v1/admin/$cid/shoutout/creators') => http.Response(
        jsonEncode({'creators': WaddleBotFixtures.shoutoutCreatorsJson()}),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/shoutout/history') => http.Response(
        jsonEncode({'history': WaddleBotFixtures.shoutoutHistoryJson()}),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/ai-chatter/config') => http.Response(
        jsonEncode({'config': WaddleBotFixtures.aiChatterConfigJson()}),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/settings') => http.Response(
        jsonEncode({'settings': WaddleBotFixtures.communitySettingsJson()}),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/announcements') => http.Response(
        jsonEncode({'data': WaddleBotFixtures.announcementsJson()}),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/polls') => http.Response(
        jsonEncode({'polls': WaddleBotFixtures.pollsJson()}),
        200,
      ),
      _ => http.Response('Not found', 404),
    };
  }

  group('WaddleBot Riverpod providers', () {
    test(
      'loads community, streaming, chat, moderation, staff, and bot providers',
      () async {
        final container = createContainer(handler: happyHandler);
        addTearDown(container.dispose);

        final communities = await container.read(communitiesProvider.future);
        expect(communities, hasLength(4));
        expect(container.read(activeCommunityProvider)?.id, cid);

        container
            .read(selectedCommunityIdProvider.notifier)
            .select(WaddleBotFixtures.corporateCommunityId);
        expect(
          container.read(activeCommunityProvider)?.id,
          WaddleBotFixtures.corporateCommunityId,
        );

        container.read(selectedCommunityIdProvider.notifier).select(cid);

        expect(
          await container.read(connectedPlatformsProvider.future),
          hasLength(4),
        );
        expect(
          (await container.read(streamStatusProvider.future))?.isStreaming,
          isTrue,
        );
        expect(
          await container.read(streamDestinationsProvider.future),
          hasLength(4),
        );
        expect(
          await container.read(liveBotEventsProvider.future),
          hasLength(4),
        );

        // Chat
        expect(container.read(combinedChatModeProvider), isTrue);
        container.read(combinedChatModeProvider.notifier).toggle();
        expect(container.read(combinedChatModeProvider), isFalse);
        container
            .read(selectedChatChannelProvider.notifier)
            .select('live-chat');
        container
            .read(enabledChatPlatformsProvider.notifier)
            .toggle(ChatPlatform.twitch);
        expect(container.read(enabledChatPlatformsProvider), {
          ChatPlatform.twitch,
        });
        container.read(enabledChatPlatformsProvider.notifier).clear();
        expect(await container.read(chatChannelsProvider.future), hasLength(4));
        expect(
          (await container.read(chatHistoryProvider.future)).messages,
          hasLength(4),
        );

        container.read(extraChatMessagesProvider.notifier).append([
          MultiStreamMessage.fromJson(
            WaddleBotFixtures.chatMessagesJson().first,
          ),
        ]);
        expect(container.read(extraChatMessagesProvider), hasLength(1));
        container.read(extraChatMessagesProvider.notifier).clear();
        expect(container.read(extraChatMessagesProvider), isEmpty);

        // Moderation & Reputation
        expect(
          await container.read(atRiskMembersProvider.future),
          hasLength(4),
        );
        expect(await container.read(softBansProvider.future), hasLength(4));
        container.read(membersSearchProvider.notifier).setQuery('spam');
        container.read(membersRoleFilterProvider.notifier).setRole('member');
        expect(
          (await container.read(communityMembersProvider.future)).members,
          hasLength(4),
        );
        expect(
          (await container.read(reputationConfigProvider.future))?.softBanFloor,
          450,
        );
        expect(
          await container.read(memberHistoryProvider(14).future),
          hasLength(4),
        );

        container
            .read(inspectedSubjectProvider.notifier)
            .select(
              const ReputationSubject(userId: 14, displayName: 'spam_bot_99'),
            );
        expect(container.read(inspectedSubjectProvider)?.userId, 14);

        // Staff channels & forums
        final staffChannels = await container.read(
          staffChannelsProvider.future,
        );
        expect(staffChannels, hasLength(4));
        expect(staffChannels.first.isPrivateToStaff, isTrue);
        expect(staffChannels[1].isPrivateToStaff, isFalse);

        container.read(selectedStaffChannelIdProvider.notifier).select(1);
        expect(
          await container.read(staffForumPostsProvider.future),
          hasLength(4),
        );
        container.read(selectedStaffPostIdProvider.notifier).select(201);
        expect(
          (await container.read(staffForumPostDetailProvider.future))?.id,
          201,
        );
        expect(
          await container.read(staffChatHistoryProvider.future),
          hasLength(4),
        );
        expect(
          await container.read(communityRolesProvider.future),
          hasLength(4),
        );

        // Bot controls
        expect(await container.read(botModulesProvider.future), hasLength(4));
        expect(await container.read(botCommandsProvider.future), hasLength(4));
        container.read(commandsSearchProvider.notifier).setQuery('!so');
        expect(container.read(commandsSearchProvider), '!so');
        expect(
          (await container.read(shoutoutConfigProvider.future))?.soEnabled,
          isTrue,
        );
        expect(
          await container.read(shoutoutCreatorsProvider.future),
          hasLength(4),
        );
        expect(
          await container.read(shoutoutHistoryProvider.future),
          hasLength(4),
        );
        expect(
          (await container.read(aiChatterConfigProvider.future))?.enabled,
          isTrue,
        );
        expect(
          (await container.read(communitySettingsProvider.future))?.joinMode,
          'open',
        );
        expect(
          await container.read(announcementsProvider.future),
          hasLength(4),
        );
        expect(await container.read(pollsProvider.future), hasLength(4));
      },
    );

    test('falls back to offline cache on NetworkFailure', () async {
      final store = InMemoryOfflineStore();
      final onlineContainer = createContainer(
        handler: happyHandler,
        store: store,
      );
      await onlineContainer.read(communitiesProvider.future);
      await onlineContainer.read(atRiskMembersProvider.future);
      onlineContainer.dispose();

      final offlineContainer = createContainer(
        handler: (_) => throw http.ClientException('Offline'),
        store: store,
      );
      addTearDown(offlineContainer.dispose);

      final cachedCommunities = await offlineContainer.read(
        communitiesProvider.future,
      );
      expect(cachedCommunities, hasLength(4));
      final cachedAtRisk = await offlineContainer.read(
        atRiskMembersProvider.future,
      );
      expect(cachedAtRisk, hasLength(4));
    });
  });
}
