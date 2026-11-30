import 'package:flutter_test/flutter_test.dart';
import 'package:waddlebot/core/models/json_helpers.dart';
import 'package:waddlebot/core/models/models.dart';

import '../fixtures/waddlebot_fixtures.dart';

void main() {
  group('json_helpers', () {
    test('asJsonMap and asJsonList handle typed and untyped collections', () {
      expect(asJsonMap({'a': 1}), {'a': 1});
      expect(asJsonMap(<Object?, Object?>{'a': 1, 2: 'ignored'}), {'a': 1});
      expect(asJsonMap('not-a-map'), isNull);

      expect(asJsonList(<Object>['x', 'y']), ['x', 'y']);
      expect(asJsonList('not-a-list'), isEmpty);
      expect(
        asJsonMapList([
          {'k': 'v'},
          'skip',
        ]),
        [
          {'k': 'v'},
        ],
      );
    });

    test('primitive readers handle coercions and fallbacks', () {
      final json = <String, Object?>{
        'numInt': 42,
        'numDouble': 3.5,
        'strInt': '19',
        'strDouble': '0.75',
        'boolTrue': 'true',
        'boolOne': 1,
        'boolFalse': '0',
        'iso': '2026-11-30T12:00:00Z',
        'badIso': 'not-a-date',
        'tags': ['a', 2],
      };

      expect(readInt(json, ['missing', 'numInt']), 42);
      expect(readInt(json, ['numDouble']), 3);
      expect(readInt(json, ['strInt']), 19);
      expect(readDouble(json, ['strDouble']), 0.75);
      expect(readDouble(json, ['numInt']), 42.0);
      expect(readBool(json, ['boolTrue']), isTrue);
      expect(readBool(json, ['boolOne']), isTrue);
      expect(readBool(json, ['boolFalse'], fallback: true), isFalse);
      expect(readDateTime(json, ['iso'])?.year, 2026);
      expect(readDateTime(json, ['badIso']), isNull);
      expect(readStringList(json, ['tags']), ['a', '2']);
      expect(readString(json, ['numInt']), '42');
    });
  });

  group('Community models', () {
    test(
      'CommunitySummary parses streamer/general/corporate and serializes',
      () {
        final list = WaddleBotFixtures.communities();
        expect(list, hasLength(4));
        expect(list[0].isStreamerFocused, isTrue);
        expect(list[1].isStreamerFocused, isFalse);
        expect(list[2].isStreamerFocused, isFalse);
        expect(list[3].isStreamerFocused, isTrue); // kick without communityType

        final roundTrip = CommunitySummary.fromJson(list[0].toJson());
        expect(roundTrip.id, list[0].id);
        expect(roundTrip.displayName, 'PixelPenguin Live');
      },
    );

    test(
      'ConnectedPlatform, CommunitySettings, StreamStatus, StreamDestination, LiveBotEvent',
      () {
        final platforms = WaddleBotFixtures.connectedPlatformsJson()
            .map(ConnectedPlatform.fromJson)
            .toList();
        expect(platforms.first.platform, 'twitch');
        expect(platforms.first.toJson()['serverCount'], 1);

        final settings = CommunitySettings.fromJson(
          WaddleBotFixtures.communitySettingsJson(),
        );
        expect(settings.joinMode, 'open');
        expect(settings.channelCreationPolicy, 'admin_only');

        final status = StreamStatus.fromJson(
          WaddleBotFixtures.streamStatusJson(),
        );
        expect(status.isStreaming, isTrue);
        expect(status.destinationsEnabled, 3);

        final dests = WaddleBotFixtures.streamDestinationsJson()
            .map(StreamDestination.fromJson)
            .toList();
        expect(dests[0].rtmpUrl, 'rtmps://live.twitch.tv');
        expect(dests[3].forceCut, isTrue);

        final events = WaddleBotFixtures.liveBotEventsJson()
            .map(LiveBotEvent.fromJson)
            .toList();
        expect(events[0].actor, 'mod_alex');
        expect(events[0].occurredAt, isNotNull);
      },
    );
  });

  group('Chat models', () {
    test('ChatPlatform.parse handles all platforms and aliases', () {
      expect(ChatPlatform.parse('Twitch'), ChatPlatform.twitch);
      expect(ChatPlatform.parse('yt'), ChatPlatform.youtube);
      expect(ChatPlatform.parse('discord'), ChatPlatform.discord);
      expect(ChatPlatform.parse('kick'), ChatPlatform.kick);
      expect(ChatPlatform.parse('hub'), ChatPlatform.waddles);
      expect(ChatPlatform.parse('slack'), ChatPlatform.slack);
      expect(ChatPlatform.parse(null), ChatPlatform.other);
      expect(ChatPlatform.twitch.label, 'Twitch');
      expect(ChatPlatform.twitch.wireValue, 'twitch');
    });

    test('ChatChannel and ChatHistoryPage parse correctly', () {
      final channels = WaddleBotFixtures.chatChannelsJson()
          .map(ChatChannel.fromJson)
          .toList();
      expect(channels, hasLength(4));
      expect(channels.first.name, 'live-chat');

      final page = ChatHistoryPage.fromJson({
        'messages': WaddleBotFixtures.chatMessagesJson(),
        'has_more': true,
      });
      expect(page.hasMore, isTrue);
      expect(page.messages, hasLength(4));
      expect(page.messages.first.platform, ChatPlatform.twitch);
    });
  });

  group('Reputation models', () {
    test('ReputationScore.fromScore maps all FICO 300-850 tiers', () {
      expect(ReputationScore.fromScore(900).score, 850);
      expect(ReputationScore.fromScore(820).label, 'Exceptional');
      expect(ReputationScore.fromScore(760).label, 'Very Good');
      expect(ReputationScore.fromScore(700).label, 'Good');
      expect(ReputationScore.fromScore(600).label, 'Fair');
      expect(ReputationScore.fromScore(400).label, 'Poor');
      expect(ReputationScore.fromScore(100).score, 300);
    });

    test(
      'MemberPage, AtRiskMember, ReputationHistoryEntry, SoftBanEntry, Policy',
      () {
        final page = MemberPage.fromJson({
          'members': WaddleBotFixtures.membersJson(),
          'pagination': {'page': 1, 'limit': 25, 'total': 4, 'totalPages': 1},
        });
        expect(page.members, hasLength(4));
        expect(page.pagination.total, 4);

        final atRisk = WaddleBotFixtures.atRiskMembersJson()
            .map(AtRiskMember.fromJson)
            .toList();
        expect(atRisk[0].belowHardBanFloor, isTrue);
        expect(
          AtRiskMember.fromJson(atRisk[0].toJson()).displayName,
          'spam_bot_99',
        );

        final history = WaddleBotFixtures.reputationHistoryJson()
            .map(ReputationHistoryEntry.fromJson)
            .toList();
        expect(history[0].delta, -50);

        final bans = WaddleBotFixtures.softBansJson()
            .map(SoftBanEntry.fromJson)
            .toList();
        expect(bans[0].expiresAt, isNull);
        expect(SoftBanEntry.fromJson(bans[1].toJson()).expiresAt, isNotNull);

        final cfg = ReputationPolicyConfig.fromJson(
          WaddleBotFixtures.reputationConfigJson(),
        );
        expect(cfg.softBanFloor, 450);
        expect(cfg.atRiskThreshold, 580);
      },
    );
  });

  group('Staff chat models', () {
    test(
      'HubChannel, ChannelPermissionOverride.deniesMemberView, StaffChannelEntry',
      () {
        final overrideDeny = ChannelPermissionOverride.fromJson({
          'id': 1,
          'hub_channel_id': 1,
          'community_role_id': 3,
          'role_name': 'member',
          'deny_scopes': ['channels:view'],
          'grant_scopes': <String>[],
        });
        expect(overrideDeny.deniesMemberView, isTrue);

        final overrideMod = ChannelPermissionOverride.fromJson({
          'id': 2,
          'hub_channel_id': 1,
          'community_role_id': 2,
          'role_name': 'moderator',
          'deny_scopes': ['channels:view'],
        });
        expect(overrideMod.deniesMemberView, isFalse);

        final channel = HubChannel.fromJson(
          WaddleBotFixtures.interactionChannelsJson().first,
        );
        final entry = StaffChannelEntry(
          channel: channel,
          overrides: [overrideDeny],
          isPrivateToStaff: true,
        );
        final roundTrip = StaffChannelEntry.fromJson(entry.toJson());
        expect(roundTrip.isPrivateToStaff, isTrue);
        expect(roundTrip.channel.name, 'mod-incidents');
      },
    );

    test('CommunityRole and StaffThreadPost parse replies', () {
      final roles = WaddleBotFixtures.communityRolesJson()
          .map(CommunityRole.fromJson)
          .toList();
      expect(roles, hasLength(4));
      expect(roles[0].name, 'admin');

      final posts = WaddleBotFixtures.staffForumPostsJson()
          .map(StaffThreadPost.fromJson)
          .toList();
      expect(posts[0].replies, hasLength(1));
      expect(posts[0].replies.first.authorUsername, 'cozy_coder');
    });
  });

  group('Bot control models', () {
    test(
      'BotModule, BotCommand, ShoutoutConfig, Creators, History, AiChatter, Announcements, Polls',
      () {
        final modules = WaddleBotFixtures.botModulesJson()
            .map(BotModule.fromJson)
            .toList();
        expect(BotModule.fromJson(modules[0].toJson()).moduleId, 'automod');

        final commands = WaddleBotFixtures.botCommandsJson()
            .map(BotCommand.fromJson)
            .toList();
        expect(BotCommand.fromJson(commands[0].toJson()).command, '!so');

        final soCfg = ShoutoutConfig.fromJson(
          WaddleBotFixtures.shoutoutConfigJson(),
        );
        expect(soCfg.toJson()['cooldownMinutes'], 15);

        final creators = WaddleBotFixtures.shoutoutCreatorsJson()
            .map(ShoutoutCreator.fromJson)
            .toList();
        expect(creators[0].platformUsername, 'cozy_coder');

        final history = WaddleBotFixtures.shoutoutHistoryJson()
            .map(ShoutoutHistoryEntry.fromJson)
            .toList();
        expect(history[1].shoutoutType, 'vso');

        final ai = AiChatterConfig.fromJson(
          WaddleBotFixtures.aiChatterConfigJson(),
        );
        expect(ai.responseProbability, 0.25);

        final announcements = WaddleBotFixtures.announcementsJson()
            .map(CommunityAnnouncement.fromJson)
            .toList();
        expect(announcements[0].isPinned, isTrue);

        final polls = WaddleBotFixtures.pollsJson()
            .map(CommunityPoll.fromJson)
            .toList();
        expect(polls[0].totalVotes, 42);
        expect(polls[1].options, hasLength(3));
        expect(polls[2].totalVotes, 80); // computed from vote_count
        expect(polls[3].totalVotes, 74); // computed from choices + count
      },
    );
  });
}
