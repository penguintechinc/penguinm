import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';

import 'models/json_helpers.dart';
import 'models/models.dart';

/// Read-only snapshot retrieved from [WaddleBotOfflineCache] with staleness
/// metadata for [StaleDataChip].
class CachedSnapshot<T> {
  /// Creates a [CachedSnapshot].
  const CachedSnapshot({
    required this.value,
    required this.cachedAt,
    required this.isStale,
  });

  /// Cached domain value.
  final T value;

  /// Timestamp when this snapshot was stored.
  final DateTime cachedAt;

  /// Whether this snapshot has exceeded the cache freshness window.
  final bool isStale;
}

/// Offline read-through cache for WaddleBot's read-only views (communities,
/// at-risk queue, soft-bans, bot modules, commands, and staff channels).
///
/// Never caches secrets, stream keys, or credentials.
class WaddleBotOfflineCache {
  /// Creates a [WaddleBotOfflineCache] backed by [store].
  WaddleBotOfflineCache(
    this._store, {
    this.clock = const SystemClock(),
    this.staleAfter = const Duration(minutes: 5),
  });

  final OfflineStore _store;

  /// Clock used to stamp and evaluate cache freshness.
  final Clock clock;

  /// Duration after which a cached snapshot is considered stale.
  final Duration staleAfter;

  static const String _colCommunities = 'wb_communities';
  static const String _colAtRisk = 'wb_at_risk';
  static const String _colSoftBans = 'wb_soft_bans';
  static const String _colModules = 'wb_modules';
  static const String _colCommands = 'wb_commands';
  static const String _colStaffChannels = 'wb_staff_channels';

  /// Stores the communities list snapshot.
  Future<void> cacheCommunities(List<CommunitySummary> communities) {
    return _putList(
      _colCommunities,
      'all',
      communities.map((c) => c.toJson()).toList(),
    );
  }

  /// Reads the cached communities list snapshot, or `null` if absent.
  Future<CachedSnapshot<List<CommunitySummary>>?> readCommunities() {
    return _readList(_colCommunities, 'all', CommunitySummary.fromJson);
  }

  /// Stores the at-risk members snapshot for [communityId].
  Future<void> cacheAtRiskMembers(
    String communityId,
    List<AtRiskMember> members,
  ) {
    return _putList(
      _colAtRisk,
      communityId,
      members.map((m) => m.toJson()).toList(),
    );
  }

  /// Reads the cached at-risk members snapshot for [communityId].
  Future<CachedSnapshot<List<AtRiskMember>>?> readAtRiskMembers(
    String communityId,
  ) {
    return _readList(_colAtRisk, communityId, AtRiskMember.fromJson);
  }

  /// Stores the active soft-bans snapshot for [communityId].
  Future<void> cacheSoftBans(String communityId, List<SoftBanEntry> softBans) {
    return _putList(
      _colSoftBans,
      communityId,
      softBans.map((b) => b.toJson()).toList(),
    );
  }

  /// Reads the cached soft-bans snapshot for [communityId].
  Future<CachedSnapshot<List<SoftBanEntry>>?> readSoftBans(String communityId) {
    return _readList(_colSoftBans, communityId, SoftBanEntry.fromJson);
  }

  /// Stores the bot modules snapshot for [communityId].
  Future<void> cacheBotModules(String communityId, List<BotModule> modules) {
    return _putList(
      _colModules,
      communityId,
      modules.map((m) => m.toJson()).toList(),
    );
  }

  /// Reads the cached bot modules snapshot for [communityId].
  Future<CachedSnapshot<List<BotModule>>?> readBotModules(String communityId) {
    return _readList(_colModules, communityId, BotModule.fromJson);
  }

  /// Stores the bot commands snapshot for [communityId].
  Future<void> cacheBotCommands(String communityId, List<BotCommand> commands) {
    return _putList(
      _colCommands,
      communityId,
      commands.map((c) => c.toJson()).toList(),
    );
  }

  /// Reads the cached bot commands snapshot for [communityId].
  Future<CachedSnapshot<List<BotCommand>>?> readBotCommands(
    String communityId,
  ) {
    return _readList(_colCommands, communityId, BotCommand.fromJson);
  }

  /// Stores the staff channels snapshot for [communityId].
  Future<void> cacheStaffChannels(
    String communityId,
    List<StaffChannelEntry> channels,
  ) {
    return _putList(
      _colStaffChannels,
      communityId,
      channels.map((c) => c.toJson()).toList(),
    );
  }

  /// Reads the cached staff channels snapshot for [communityId].
  Future<CachedSnapshot<List<StaffChannelEntry>>?> readStaffChannels(
    String communityId,
  ) {
    return _readList(
      _colStaffChannels,
      communityId,
      StaffChannelEntry.fromJson,
    );
  }

  /// Clears all cached snapshots for [communityId].
  Future<void> clearCommunity(String communityId) async {
    await Future.wait([
      _store.remove(_colAtRisk, communityId),
      _store.remove(_colSoftBans, communityId),
      _store.remove(_colModules, communityId),
      _store.remove(_colCommands, communityId),
      _store.remove(_colStaffChannels, communityId),
    ]);
  }

  /// Clears all cached WaddleBot collections.
  Future<void> clearAll() async {
    await Future.wait([
      _store.clear(_colCommunities),
      _store.clear(_colAtRisk),
      _store.clear(_colSoftBans),
      _store.clear(_colModules),
      _store.clear(_colCommands),
      _store.clear(_colStaffChannels),
    ]);
  }

  Future<void> _putList(
    String collection,
    String id,
    List<Map<String, Object?>> items,
  ) {
    return _store.put(collection, id, {'items': items}, fetchedAt: clock.now());
  }

  Future<CachedSnapshot<List<T>>?> _readList<T>(
    String collection,
    String id,
    T Function(Map<String, Object?> json) fromJson,
  ) async {
    final entry = await _store.get(collection, id);
    if (entry == null) {
      return null;
    }
    final items = asJsonMapList(entry.data['items']);
    final isStale = entry.age(clock) > staleAfter;
    return CachedSnapshot<List<T>>(
      value: items.map(fromJson).toList(),
      cachedAt: entry.fetchedAt,
      isStale: isStale,
    );
  }
}

/// Riverpod provider for [WaddleBotOfflineCache].
final waddlebotOfflineCacheProvider = Provider<WaddleBotOfflineCache>((ref) {
  final store = ref.watch(offlineStoreProvider);
  final clock = ref.watch(clockProvider);
  return WaddleBotOfflineCache(store, clock: clock);
});
