import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';

import 'models/models.dart';
import 'offline_cache.dart';
import 'waddlebot_repository.dart';
import 'widgets/user_reputation_sheet.dart';

/// Riverpod provider for [WaddleBotRepository].
final waddlebotRepositoryProvider = Provider<WaddleBotRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  final logger = ref.watch(loggerProvider);
  final metrics = ref.watch(metricsSinkProvider);
  final traces = ref.watch(traceSinkProvider);
  final config = ref.watch(appConfigProvider);
  return WaddleBotRepository(
    api,
    logger: logger,
    metrics: metrics,
    traces: traces,
    apiBaseUrl: config.apiBaseUrl,
  );
});

// ---------------------------------------------------------------------------
// Community Selection & Overview
// ---------------------------------------------------------------------------

/// Notifier holding the currently selected community public UUID.
class SelectedCommunityIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  /// Selects [communityId] as the active community.
  void select(String? communityId) => state = communityId;
}

/// Currently selected community public UUID (`null` defaults to first loaded
/// community in [activeCommunityProvider]).
final selectedCommunityIdProvider =
    NotifierProvider<SelectedCommunityIdNotifier, String?>(
      SelectedCommunityIdNotifier.new,
    );

/// List of communities accessible to the authenticated user, with offline read
/// cache fallback.
final communitiesProvider = FutureProvider<List<CommunitySummary>>((ref) async {
  final repo = ref.watch(waddlebotRepositoryProvider);
  final cache = ref.watch(waddlebotOfflineCacheProvider);
  final result = await repo.fetchCommunities();
  return switch (result) {
    Ok(:final value) => () async {
      await cache.cacheCommunities(value);
      return value;
    }(),
    Err(:final failure) => () async {
      if (failure is NetworkFailure) {
        final cached = await cache.readCommunities();
        if (cached != null) {
          return cached.value;
        }
      }
      throw failure;
    }(),
  };
});

/// Currently active [CommunitySummary], or `null` if no communities exist.
final activeCommunityProvider = Provider<CommunitySummary?>((ref) {
  final communities = ref.watch(communitiesProvider).value;
  if (communities == null || communities.isEmpty) {
    return null;
  }
  final selectedId = ref.watch(selectedCommunityIdProvider);
  if (selectedId == null) {
    return communities.first;
  }
  for (final c in communities) {
    if (c.id == selectedId || c.publicId == selectedId) {
      return c;
    }
  }
  return communities.first;
});

/// Connected platforms aggregate for the active community.
final connectedPlatformsProvider = FutureProvider<List<ConnectedPlatform>>((
  ref,
) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchConnectedPlatforms(community.id));
});

/// Live streaming status for the active community.
final streamStatusProvider = FutureProvider<StreamStatus?>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return null;
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchStreamStatus(community.id));
});

/// Configured restream destinations for the active community.
final streamDestinationsProvider = FutureProvider<List<StreamDestination>>((
  ref,
) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchStreamDestinations(community.id));
});

/// Recent live bot interaction events for the active community.
final liveBotEventsProvider = FutureProvider<List<LiveBotEvent>>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchLiveActivity(community.id));
});

// ---------------------------------------------------------------------------
// Multi-Stream Chat
// ---------------------------------------------------------------------------

/// Notifier controlling combined multi-stream chat vs single-channel mode.
class CombinedChatModeNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  /// Sets whether combined chat mode is active.
  void setMode(bool combined) => state = combined;

  /// Toggles between combined mode and single-channel mode.
  void toggle() => state = !state;
}

/// Whether multi-stream chat is in combined mode (`true` by default).
final combinedChatModeProvider =
    NotifierProvider<CombinedChatModeNotifier, bool>(
      CombinedChatModeNotifier.new,
    );

/// Notifier holding the selected chat channel name when not in combined mode.
class SelectedChatChannelNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  /// Selects [channelName].
  void select(String? channelName) => state = channelName;
}

/// Selected chat channel name (`null` = all channels).
final selectedChatChannelProvider =
    NotifierProvider<SelectedChatChannelNotifier, String?>(
      SelectedChatChannelNotifier.new,
    );

/// Notifier holding the active [ChatPlatform] filter set (empty = all).
class EnabledChatPlatformsNotifier extends Notifier<Set<ChatPlatform>> {
  @override
  Set<ChatPlatform> build() => const {};

  /// Toggles [platform] in the active filter set.
  void toggle(ChatPlatform platform) {
    final next = Set<ChatPlatform>.of(state);
    if (!next.add(platform)) {
      next.remove(platform);
    }
    state = Set<ChatPlatform>.unmodifiable(next);
  }

  /// Replaces the active filter set with [platforms].
  void setAll(Set<ChatPlatform> platforms) {
    state = Set<ChatPlatform>.unmodifiable(platforms);
  }

  /// Clears all platform filters (showing all platforms).
  void clear() => state = const {};
}

/// Active [ChatPlatform] filter set for multi-stream chat (empty = all).
final enabledChatPlatformsProvider =
    NotifierProvider<EnabledChatPlatformsNotifier, Set<ChatPlatform>>(
      EnabledChatPlatformsNotifier.new,
    );

/// Distinct chat channels for the active community.
final chatChannelsProvider = FutureProvider<List<ChatChannel>>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchChatChannels(community.id));
});

/// Notifier holding older chat messages appended via pagination (`before`
/// cursor).
class ExtraChatMessagesNotifier extends Notifier<List<MultiStreamMessage>> {
  @override
  List<MultiStreamMessage> build() => const [];

  /// Appends [messages] from an older page.
  void append(List<MultiStreamMessage> messages) {
    state = List<MultiStreamMessage>.unmodifiable([...state, ...messages]);
  }

  /// Clears paginated messages (e.g., on channel/community change).
  void clear() => state = const [];
}

/// Older chat messages appended via cursor pagination.
final extraChatMessagesProvider =
    NotifierProvider<ExtraChatMessagesNotifier, List<MultiStreamMessage>>(
      ExtraChatMessagesNotifier.new,
    );

/// Initial multi-stream chat history page for the active community and
/// channel selection.
final chatHistoryProvider = FutureProvider<ChatHistoryPage>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const ChatHistoryPage(messages: [], hasMore: false);
  }
  final combined = ref.watch(combinedChatModeProvider);
  final selectedChannel = ref.watch(selectedChatChannelProvider);
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(
    await repo.fetchChatHistory(
      community.id,
      channelName: combined ? null : selectedChannel,
    ),
  );
});

// ---------------------------------------------------------------------------
// Moderation & Reputation
// ---------------------------------------------------------------------------

/// At-risk members for the active community, with offline cache fallback.
final atRiskMembersProvider = FutureProvider<List<AtRiskMember>>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  final cache = ref.watch(waddlebotOfflineCacheProvider);
  final result = await repo.fetchAtRiskMembers(community.id);
  return switch (result) {
    Ok(:final value) => () async {
      await cache.cacheAtRiskMembers(community.id, value);
      return value;
    }(),
    Err(:final failure) => () async {
      if (failure is NetworkFailure) {
        final cached = await cache.readAtRiskMembers(community.id);
        if (cached != null) {
          return cached.value;
        }
      }
      throw failure;
    }(),
  };
});

/// Active soft bans for the active community, with offline cache fallback.
final softBansProvider = FutureProvider<List<SoftBanEntry>>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  final cache = ref.watch(waddlebotOfflineCacheProvider);
  final result = await repo.fetchSoftBans(community.id);
  return switch (result) {
    Ok(:final value) => () async {
      await cache.cacheSoftBans(community.id, value);
      return value;
    }(),
    Err(:final failure) => () async {
      if (failure is NetworkFailure) {
        final cached = await cache.readSoftBans(community.id);
        if (cached != null) {
          return cached.value;
        }
      }
      throw failure;
    }(),
  };
});

/// Notifier holding the member search query.
class MembersSearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  /// Updates the member search query.
  void setQuery(String query) => state = query;
}

/// Member search query string.
final membersSearchProvider = NotifierProvider<MembersSearchNotifier, String>(
  MembersSearchNotifier.new,
);

/// Notifier holding the optional member role filter.
class MembersRoleFilterNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  /// Updates the member role filter.
  void setRole(String? role) => state = role;
}

/// Optional role filter for [communityMembersProvider].
final membersRoleFilterProvider =
    NotifierProvider<MembersRoleFilterNotifier, String?>(
      MembersRoleFilterNotifier.new,
    );

/// Filtered member page for the active community.
final communityMembersProvider = FutureProvider<MemberPage>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const MemberPage(
      members: [],
      pagination: MemberPagination(page: 1, limit: 25, total: 0, totalPages: 1),
    );
  }
  final search = ref.watch(membersSearchProvider);
  final role = ref.watch(membersRoleFilterProvider);
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(
    await repo.fetchMembers(
      community.id,
      search: search.isEmpty ? null : search,
      role: role,
    ),
  );
});

/// Reputation policy configuration for the active community.
final reputationConfigProvider = FutureProvider<ReputationPolicyConfig?>((
  ref,
) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return null;
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchReputationConfig(community.id));
});

/// Reputation ledger history for a specific hub [userId] in the active
/// community.
final memberHistoryProvider =
    FutureProvider.family<List<ReputationHistoryEntry>, int>((
      ref,
      userId,
    ) async {
      final community = ref.watch(activeCommunityProvider);
      if (community == null) {
        return const [];
      }
      final repo = ref.watch(waddlebotRepositoryProvider);
      return _unwrap(
        await repo.fetchReputationHistory(community.id, userId: userId),
      );
    });

/// Notifier holding the currently inspected [ReputationSubject] for tablet
/// split-pane moderation views.
class InspectedSubjectNotifier extends Notifier<ReputationSubject?> {
  @override
  ReputationSubject? build() => null;

  /// Selects [subject] for inspection, or clears with `null`.
  void select(ReputationSubject? subject) => state = subject;
}

/// Currently inspected [ReputationSubject] in the tablet detail pane.
final inspectedSubjectProvider =
    NotifierProvider<InspectedSubjectNotifier, ReputationSubject?>(
      InspectedSubjectNotifier.new,
    );

// ---------------------------------------------------------------------------
// Staff Channels, Roles & Forums
// ---------------------------------------------------------------------------

/// Staff-usable interaction channels for the active community, annotated with
/// [StaffChannelEntry.isPrivateToStaff] based on `member` role permission
/// overrides.
final staffChannelsProvider = FutureProvider<List<StaffChannelEntry>>((
  ref,
) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  final cache = ref.watch(waddlebotOfflineCacheProvider);

  final channelsResult = await repo.fetchInteractionChannels(community.id);
  if (channelsResult case Err(:final failure)) {
    if (failure is NetworkFailure) {
      final cached = await cache.readStaffChannels(community.id);
      if (cached != null) {
        return cached.value;
      }
    }
    throw failure;
  }

  final channels = (channelsResult as Ok<List<HubChannel>>).value;
  final entries = <StaffChannelEntry>[];
  for (final channel in channels) {
    final overridesResult = await repo.fetchChannelOverrides(
      community.id,
      channel.id,
    );
    final overrides = switch (overridesResult) {
      Ok(:final value) => value,
      Err() => const <ChannelPermissionOverride>[],
    };
    final isPrivate = overrides.any((o) => o.deniesMemberView);
    entries.add(
      StaffChannelEntry(
        channel: channel,
        overrides: overrides,
        isPrivateToStaff: isPrivate,
      ),
    );
  }
  await cache.cacheStaffChannels(community.id, entries);
  return entries;
});

/// Notifier holding the selected staff channel ID.
class SelectedStaffChannelIdNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  /// Selects [channelId].
  void select(int? channelId) => state = channelId;
}

/// Selected staff channel ID.
final selectedStaffChannelIdProvider =
    NotifierProvider<SelectedStaffChannelIdNotifier, int?>(
      SelectedStaffChannelIdNotifier.new,
    );

/// Forum posts for the currently selected staff channel.
final staffForumPostsProvider = FutureProvider<List<StaffThreadPost>>((
  ref,
) async {
  final community = ref.watch(activeCommunityProvider);
  final channelId = ref.watch(selectedStaffChannelIdProvider);
  if (community == null || channelId == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchForumPosts(community.id, channelId));
});

/// Notifier holding the selected staff forum post ID.
class SelectedStaffPostIdNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  /// Selects [postId].
  void select(int? postId) => state = postId;
}

/// Selected staff forum post ID.
final selectedStaffPostIdProvider =
    NotifierProvider<SelectedStaffPostIdNotifier, int?>(
      SelectedStaffPostIdNotifier.new,
    );

/// Detailed staff forum post including replies for [selectedStaffPostIdProvider].
final staffForumPostDetailProvider = FutureProvider<StaffThreadPost?>((
  ref,
) async {
  final community = ref.watch(activeCommunityProvider);
  final channelId = ref.watch(selectedStaffChannelIdProvider);
  final postId = ref.watch(selectedStaffPostIdProvider);
  if (community == null || channelId == null || postId == null) {
    return null;
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchForumPost(community.id, channelId, postId));
});

/// Chat history for the currently selected staff channel.
final staffChatHistoryProvider = FutureProvider<List<MultiStreamMessage>>((
  ref,
) async {
  final community = ref.watch(activeCommunityProvider);
  final channelId = ref.watch(selectedStaffChannelIdProvider);
  final channels = ref.watch(staffChannelsProvider).value;
  if (community == null || channelId == null || channels == null) {
    return const [];
  }
  String? channelName;
  for (final entry in channels) {
    if (entry.channel.id == channelId) {
      channelName = entry.channel.name;
      break;
    }
  }
  if (channelName == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  final page = _unwrap(
    await repo.fetchChatHistory(community.id, channelName: channelName),
  );
  return page.messages;
});

/// RBAC roles for the active community.
final communityRolesProvider = FutureProvider<List<CommunityRole>>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchCommunityRoles(community.id));
});

// ---------------------------------------------------------------------------
// Bot Controls, Commands, Shoutouts, AI Chatter, Announcements & Polls
// ---------------------------------------------------------------------------

/// Installed bot modules for the active community, with offline cache fallback.
final botModulesProvider = FutureProvider<List<BotModule>>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  final cache = ref.watch(waddlebotOfflineCacheProvider);
  final result = await repo.fetchModules(community.id);
  return switch (result) {
    Ok(:final value) => () async {
      await cache.cacheBotModules(community.id, value);
      return value;
    }(),
    Err(:final failure) => () async {
      if (failure is NetworkFailure) {
        final cached = await cache.readBotModules(community.id);
        if (cached != null) {
          return cached.value;
        }
      }
      throw failure;
    }(),
  };
});

/// Commands reference list for the active community, with offline cache
/// fallback.
final botCommandsProvider = FutureProvider<List<BotCommand>>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  final cache = ref.watch(waddlebotOfflineCacheProvider);
  final result = await repo.fetchCommands(community.id);
  return switch (result) {
    Ok(:final value) => () async {
      await cache.cacheBotCommands(community.id, value);
      return value;
    }(),
    Err(:final failure) => () async {
      if (failure is NetworkFailure) {
        final cached = await cache.readBotCommands(community.id);
        if (cached != null) {
          return cached.value;
        }
      }
      throw failure;
    }(),
  };
});

/// Notifier holding the commands search filter string.
class CommandsSearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  /// Updates the commands search query.
  void setQuery(String query) => state = query;
}

/// Commands search query string.
final commandsSearchProvider = NotifierProvider<CommandsSearchNotifier, String>(
  CommandsSearchNotifier.new,
);

/// Shoutout configuration for the active community.
final shoutoutConfigProvider = FutureProvider<ShoutoutConfig?>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return null;
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchShoutoutConfig(community.id));
});

/// Auto-shoutout creators list for the active community.
final shoutoutCreatorsProvider = FutureProvider<List<ShoutoutCreator>>((
  ref,
) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchShoutoutCreators(community.id));
});

/// Shoutout execution history for the active community.
final shoutoutHistoryProvider = FutureProvider<List<ShoutoutHistoryEntry>>((
  ref,
) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchShoutoutHistory(community.id));
});

/// AI Chatter configuration for the active community.
final aiChatterConfigProvider = FutureProvider<AiChatterConfig?>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return null;
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchAiChatterConfig(community.id));
});

/// Editable community settings for the active community.
final communitySettingsProvider = FutureProvider<CommunitySettings?>((
  ref,
) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return null;
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchCommunitySettings(community.id));
});

/// Announcements for the active community.
final announcementsProvider = FutureProvider<List<CommunityAnnouncement>>((
  ref,
) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchAnnouncements(community.id));
});

/// Polls for the active community.
final pollsProvider = FutureProvider<List<CommunityPoll>>((ref) async {
  final community = ref.watch(activeCommunityProvider);
  if (community == null) {
    return const [];
  }
  final repo = ref.watch(waddlebotRepositoryProvider);
  return _unwrap(await repo.fetchPolls(community.id));
});

T _unwrap<T>(Result<T> result) {
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
}
