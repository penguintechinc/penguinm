import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:waddlebot/core/models/models.dart';
import 'package:waddlebot/core/offline_cache.dart';

import '../fixtures/waddlebot_fixtures.dart';

void main() {
  group('WaddleBotOfflineCache', () {
    late InMemoryOfflineStore store;
    late FakeClock clock;
    late WaddleBotOfflineCache cache;

    setUp(() {
      store = InMemoryOfflineStore();
      clock = FakeClock(DateTime.utc(2026, 11, 30, 12, 0));
      cache = WaddleBotOfflineCache(
        store,
        clock: clock,
        staleAfter: const Duration(minutes: 5),
      );
    });

    test('caches and reads communities with freshness tracking', () async {
      expect(await cache.readCommunities(), isNull);

      final communities = WaddleBotFixtures.communities();
      await cache.cacheCommunities(communities);

      final fresh = await cache.readCommunities();
      expect(fresh, isNotNull);
      expect(fresh!.value, hasLength(4));
      expect(fresh.isStale, isFalse);

      clock.advance(const Duration(minutes: 6));
      final stale = await cache.readCommunities();
      expect(stale!.isStale, isTrue);
    });

    test(
      'caches and reads at-risk, soft-bans, modules, commands, and staff channels',
      () async {
        const cid = WaddleBotFixtures.streamerCommunityId;

        final atRisk = WaddleBotFixtures.atRiskMembersJson()
            .map(AtRiskMember.fromJson)
            .toList();
        await cache.cacheAtRiskMembers(cid, atRisk);
        expect((await cache.readAtRiskMembers(cid))?.value, hasLength(4));

        final bans = WaddleBotFixtures.softBansJson()
            .map(SoftBanEntry.fromJson)
            .toList();
        await cache.cacheSoftBans(cid, bans);
        expect((await cache.readSoftBans(cid))?.value, hasLength(4));

        final modules = WaddleBotFixtures.botModulesJson()
            .map(BotModule.fromJson)
            .toList();
        await cache.cacheBotModules(cid, modules);
        expect((await cache.readBotModules(cid))?.value, hasLength(4));

        final commands = WaddleBotFixtures.botCommandsJson()
            .map(BotCommand.fromJson)
            .toList();
        await cache.cacheBotCommands(cid, commands);
        expect((await cache.readBotCommands(cid))?.value, hasLength(4));

        final channels = WaddleBotFixtures.interactionChannelsJson()
            .map((j) => StaffChannelEntry(channel: HubChannel.fromJson(j)))
            .toList();
        await cache.cacheStaffChannels(cid, channels);
        expect((await cache.readStaffChannels(cid))?.value, hasLength(4));

        await cache.clearCommunity(cid);
        expect(await cache.readAtRiskMembers(cid), isNull);
        expect(await cache.readSoftBans(cid), isNull);
        expect(await cache.readBotModules(cid), isNull);
        expect(await cache.readBotCommands(cid), isNull);
        expect(await cache.readStaffChannels(cid), isNull);

        await cache.cacheCommunities(WaddleBotFixtures.communities());
        await cache.clearAll();
        expect(await cache.readCommunities(), isNull);
      },
    );
  });
}
