import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_api/penguin_api.dart';
import 'models/models.dart';
import 'waddles_repository.dart';

/// Provides [WaddlesRepository] wired to [apiClientProvider].
final waddlesRepositoryProvider = Provider<WaddlesRepository>((ref) {
  return WaddlesRepository(ref.watch(apiClientProvider));
});

/// Search query for filtering the communities list.
class CommunitySearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  /// Updates the active community search query.
  void setQuery(String value) {
    state = value;
  }
}

/// Provides the active community search query.
final communitySearchProvider =
    NotifierProvider<CommunitySearchNotifier, String>(
      CommunitySearchNotifier.new,
    );

/// Currently selected community public ID for Chat and Activity views.
class SelectedCommunityNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  /// Selects a community by [communityId].
  void select(String? communityId) {
    state = communityId;
  }
}

/// Provides the currently selected community ID.
final selectedCommunityIdProvider =
    NotifierProvider<SelectedCommunityNotifier, String?>(
      SelectedCommunityNotifier.new,
    );

/// Currently selected chat channel name within the selected community.
class SelectedChannelNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  /// Selects a chat channel by [channelName].
  void select(String? channelName) {
    state = channelName;
  }
}

/// Provides the currently selected chat channel name.
final selectedChannelProvider =
    NotifierProvider<SelectedChannelNotifier, String?>(
      SelectedChannelNotifier.new,
    );

/// Loads communities matching [communitySearchProvider].
final communitiesProvider = FutureProvider<List<Community>>((ref) async {
  final repo = ref.watch(waddlesRepositoryProvider);
  final query = ref.watch(communitySearchProvider);
  final result = await repo.fetchCommunities(search: query);
  return result.fold((communities) => communities, (failure) => throw failure);
});

/// Loads chat channels for [selectedCommunityIdProvider].
final chatChannelsProvider = FutureProvider<List<ChatChannel>>((ref) async {
  final communityId = ref.watch(selectedCommunityIdProvider);
  if (communityId == null || communityId.isEmpty) {
    return const <ChatChannel>[];
  }
  final repo = ref.watch(waddlesRepositoryProvider);
  final result = await repo.fetchChatChannels(communityId);
  return result.fold((channels) => channels, (failure) => throw failure);
});

/// Loads chat message history for the selected community and optional channel.
final chatHistoryProvider = FutureProvider<ChatHistoryPage>((ref) async {
  final communityId = ref.watch(selectedCommunityIdProvider);
  if (communityId == null || communityId.isEmpty) {
    return const ChatHistoryPage(messages: <ChatMessage>[], hasMore: false);
  }
  final channel = ref.watch(selectedChannelProvider);
  final repo = ref.watch(waddlesRepositoryProvider);
  final result = await repo.fetchChatHistory(communityId, channel: channel);
  return result.fold((page) => page, (failure) => throw failure);
});

/// Loads recent live activity events for [selectedCommunityIdProvider].
final liveActivityProvider = FutureProvider<List<LiveActivityEvent>>((
  ref,
) async {
  final communityId = ref.watch(selectedCommunityIdProvider);
  if (communityId == null || communityId.isEmpty) {
    return const <LiveActivityEvent>[];
  }
  final repo = ref.watch(waddlesRepositoryProvider);
  final result = await repo.fetchLiveActivity(communityId);
  return result.fold((events) => events, (failure) => throw failure);
});

/// Loads the signed-in user's Waddles profile.
final userProfileProvider = FutureProvider<UserProfile>((ref) async {
  final repo = ref.watch(waddlesRepositoryProvider);
  final result = await repo.fetchProfile();
  return result.fold((profile) => profile, (failure) => throw failure);
});

/// Currently selected forum channel ID.
class SelectedForumChannelNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  /// Selects a forum channel by [channelId].
  void select(int? channelId) {
    state = channelId;
  }
}

/// Provides the currently selected forum channel ID.
final selectedForumChannelProvider =
    NotifierProvider<SelectedForumChannelNotifier, int?>(
      SelectedForumChannelNotifier.new,
    );

/// Loads interactive/forum channels for [selectedCommunityIdProvider].
final interactChannelsProvider = FutureProvider<List<InteractChannel>>((
  ref,
) async {
  final communityId = ref.watch(selectedCommunityIdProvider);
  if (communityId == null || communityId.isEmpty) {
    return const <InteractChannel>[];
  }
  final repo = ref.watch(waddlesRepositoryProvider);
  final result = await repo.fetchInteractChannels(communityId);
  return result.fold((channels) => channels, (failure) => throw failure);
});

/// Loads forum posts for the selected community and forum channel.
final forumPostsProvider = FutureProvider<List<ForumPost>>((ref) async {
  final communityId = ref.watch(selectedCommunityIdProvider);
  final channelId = ref.watch(selectedForumChannelProvider);
  if (communityId == null || communityId.isEmpty || channelId == null) {
    return const <ForumPost>[];
  }
  final repo = ref.watch(waddlesRepositoryProvider);
  final result = await repo.fetchForumPosts(communityId, channelId);
  return result.fold((posts) => posts, (failure) => throw failure);
});

/// Loads active voice rooms for [selectedCommunityIdProvider].
final voiceRoomsProvider = FutureProvider<List<VoiceRoom>>((ref) async {
  final communityId = ref.watch(selectedCommunityIdProvider);
  if (communityId == null || communityId.isEmpty) {
    return const <VoiceRoom>[];
  }
  final repo = ref.watch(waddlesRepositoryProvider);
  final result = await repo.fetchVoiceRooms(communityId);
  return result.fold((rooms) => rooms, (failure) => throw failure);
});

/// Loads the persistent Town Hall room for [selectedCommunityIdProvider].
final townHallProvider = FutureProvider<TownHallRoom?>((ref) async {
  final communityId = ref.watch(selectedCommunityIdProvider);
  if (communityId == null || communityId.isEmpty) return null;
  final repo = ref.watch(waddlesRepositoryProvider);
  final result = await repo.fetchTownHall(communityId);
  return result.fold((room) => room, (_) => null);
});

/// Loads live streams for a given community ID.
final communityStreamsProvider =
    FutureProvider.family<List<LiveStream>, String>((ref, communityId) async {
      final repo = ref.watch(waddlesRepositoryProvider);
      final result = await repo.fetchCommunityStreams(communityId);
      return result.fold((streams) => streams, (failure) => throw failure);
    });

/// Loads caller's reputation summary for [selectedCommunityIdProvider].
final myReputationProvider = FutureProvider<ReputationSummary?>((ref) async {
  final communityId = ref.watch(selectedCommunityIdProvider);
  if (communityId == null || communityId.isEmpty) return null;
  final repo = ref.watch(waddlesRepositoryProvider);
  final result = await repo.fetchMyReputation(communityId);
  return result.fold((summary) => summary, (failure) => throw failure);
});

/// Loads reputation leaderboard for [selectedCommunityIdProvider].
final reputationLeaderboardProvider = FutureProvider<List<LeaderboardEntry>>((
  ref,
) async {
  final communityId = ref.watch(selectedCommunityIdProvider);
  if (communityId == null || communityId.isEmpty) {
    return const <LeaderboardEntry>[];
  }
  final repo = ref.watch(waddlesRepositoryProvider);
  final result = await repo.fetchReputationLeaderboard(communityId);
  return result.fold((entries) => entries, (failure) => throw failure);
});

/// Loads message leaderboard for [selectedCommunityIdProvider].
final messageLeaderboardProvider = FutureProvider<List<LeaderboardEntry>>((
  ref,
) async {
  final communityId = ref.watch(selectedCommunityIdProvider);
  if (communityId == null || communityId.isEmpty) {
    return const <LeaderboardEntry>[];
  }
  final repo = ref.watch(waddlesRepositoryProvider);
  final result = await repo.fetchMessageLeaderboard(communityId);
  return result.fold((entries) => entries, (failure) => throw failure);
});
