import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'models/models.dart';

/// Repository wrapping Waddles Hub API v1 endpoints via [PenguinApiClient].
class WaddlesRepository {
  /// Creates a [WaddlesRepository] backed by [api].
  const WaddlesRepository(this._api);

  final PenguinApiClient _api;

  /// Lists communities available to the user.
  Future<Result<List<Community>>> fetchCommunities({
    int page = 1,
    int limit = 25,
    String? search,
  }) {
    final query = <String, Object?>{
      'page': '$page',
      'limit': '$limit',
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
    };
    return _api.get<List<Community>>(
      '/api/v1/platform/communities',
      query: query,
      decode: (json) {
        final map = _asMap(json);
        final items = map['communities'] as List<Object?>? ?? const [];
        return items.map((e) => Community.fromJson(_asMap(e))).toList();
      },
    );
  }

  /// Joins the community identified by [communityId].
  Future<Result<void>> joinCommunity(String communityId) {
    return _api.post<void>(
      '/api/v1/communities/$communityId/join',
      decode: (_) {},
    );
  }

  /// Fetches chat channels for [communityId].
  Future<Result<List<ChatChannel>>> fetchChatChannels(String communityId) {
    return _api.get<List<ChatChannel>>(
      '/api/v1/community/$communityId/chat/channels',
      decode: (json) {
        final map = _asMap(json);
        final items = map['channels'] as List<Object?>? ?? const [];
        return items.map((e) => ChatChannel.fromJson(_asMap(e))).toList();
      },
    );
  }

  /// Fetches paginated chat message history for [communityId].
  Future<Result<ChatHistoryPage>> fetchChatHistory(
    String communityId, {
    String? channel,
    int limit = 50,
    int? beforeId,
  }) {
    final query = <String, Object?>{
      'limit': '$limit',
      if (channel != null && channel.isNotEmpty) 'channel': channel,
      if (beforeId != null) 'before_id': '$beforeId',
    };
    return _api.get<ChatHistoryPage>(
      '/api/v1/community/$communityId/chat/history',
      query: query,
      decode: (json) {
        final map = _asMap(json);
        final items = map['messages'] as List<Object?>? ?? const [];
        return ChatHistoryPage(
          messages: items.map((e) => ChatMessage.fromJson(_asMap(e))).toList(),
          hasMore: (map['has_more'] as bool?) ?? false,
        );
      },
    );
  }

  /// Fetches recent live activity events for [communityId].
  Future<Result<List<LiveActivityEvent>>> fetchLiveActivity(
    String communityId, {
    int limit = 50,
  }) {
    return _api.get<List<LiveActivityEvent>>(
      '/api/v1/community/$communityId/live-activity',
      query: <String, Object?>{'limit': '$limit'},
      decode: (json) {
        final map = _asMap(json);
        final items = map['events'] as List<Object?>? ?? const [];
        return items.map((e) => LiveActivityEvent.fromJson(_asMap(e))).toList();
      },
    );
  }

  /// Fetches the signed-in user's Waddles profile.
  Future<Result<UserProfile>> fetchProfile() {
    return _api.get<UserProfile>(
      '/api/v1/user/profile',
      decode: (json) {
        final map = _asMap(json);
        return UserProfile.fromJson(_asMap(map['profile']));
      },
    );
  }

  /// Updates the signed-in user's Waddles profile.
  Future<Result<UserProfile>> updateProfile({
    String? displayName,
    String? bio,
    String? location,
    String? websiteUrl,
    String? visibility,
    bool? showActivity,
    bool? showCommunities,
  }) {
    final body = <String, Object?>{
      'displayName': ?displayName,
      'bio': ?bio,
      'location': ?location,
      'websiteUrl': ?websiteUrl,
      'visibility': ?visibility,
      'showActivity': ?showActivity,
      'showCommunities': ?showCommunities,
    };
    return _api.put<UserProfile>(
      '/api/v1/user/profile',
      body: body,
      decode: (json) {
        final map = _asMap(json);
        if (map.containsKey('profile')) {
          return UserProfile.fromJson(_asMap(map['profile']));
        }
        return UserProfile.fromJson(map);
      },
    );
  }

  /// Fetches interactive channels (including forums) for [communityId].
  Future<Result<List<InteractChannel>>> fetchInteractChannels(
    String communityId,
  ) {
    return _api.get<List<InteractChannel>>(
      '/api/v1/community/$communityId/interact/channels',
      decode: (json) {
        final map = _asMap(json);
        final items = map['channels'] as List<Object?>? ?? const [];
        return items.map((e) => InteractChannel.fromJson(_asMap(e))).toList();
      },
    );
  }

  /// Fetches paginated forum posts for [channelId] in [communityId].
  Future<Result<List<ForumPost>>> fetchForumPosts(
    String communityId,
    int channelId, {
    int page = 1,
    int limit = 20,
  }) {
    return _api.get<List<ForumPost>>(
      '/api/v1/community/$communityId/interact/forum/$channelId/posts',
      query: <String, Object?>{'page': '$page', 'limit': '$limit'},
      decode: (json) {
        final map = _asMap(json);
        final items = map['posts'] as List<Object?>? ?? const [];
        return items.map((e) => ForumPost.fromJson(_asMap(e))).toList();
      },
    );
  }

  /// Fetches a single forum post with its replies.
  Future<Result<ForumPost>> fetchForumPost(
    String communityId,
    int channelId,
    int postId,
  ) {
    return _api.get<ForumPost>(
      '/api/v1/community/$communityId/interact/forum/$channelId/posts/$postId',
      decode: (json) {
        final map = _asMap(json);
        return ForumPost.fromJson(_asMap(map['post'] ?? map));
      },
    );
  }

  /// Creates a new forum post in [channelId].
  Future<Result<ForumPost>> createForumPost(
    String communityId,
    int channelId, {
    required String title,
    required String body,
  }) {
    return _api.post<ForumPost>(
      '/api/v1/community/$communityId/interact/forum/$channelId/posts',
      body: <String, Object?>{'title': title, 'body': body},
      decode: (json) {
        final map = _asMap(json);
        return ForumPost.fromJson(_asMap(map['post'] ?? map));
      },
    );
  }

  /// Replies to an existing forum post [postId].
  Future<Result<ForumReply>> createForumReply(
    String communityId,
    int postId, {
    required String body,
  }) {
    return _api.post<ForumReply>(
      '/api/v1/community/$communityId/interact/forum/posts/$postId/replies',
      body: <String, Object?>{'body': body},
      decode: (json) {
        final map = _asMap(json);
        return ForumReply.fromJson(_asMap(map['reply'] ?? map));
      },
    );
  }

  /// Fetches the community's persistent Town Hall room.
  Future<Result<TownHallRoom>> fetchTownHall(String communityId) {
    return _api.get<TownHallRoom>(
      '/api/v1/communities/$communityId/town-hall',
      decode: (json) => TownHallRoom.fromJson(_asMap(json)),
    );
  }

  /// Ensures the community's Town Hall room exists and returns it.
  Future<Result<TownHallRoom>> ensureTownHall(String communityId) {
    return _api.post<TownHallRoom>(
      '/api/v1/communities/$communityId/town-hall',
      decode: (json) => TownHallRoom.fromJson(_asMap(json)),
    );
  }

  /// Fetches active voice rooms for [communityId].
  Future<Result<List<VoiceRoom>>> fetchVoiceRooms(String communityId) {
    return _api.get<List<VoiceRoom>>(
      '/api/v1/community/$communityId/interact/voice/rooms',
      decode: (json) {
        final map = _asMap(json);
        final items = map['rooms'] as List<Object?>? ?? const [];
        return items.map((e) => VoiceRoom.fromJson(_asMap(e))).toList();
      },
    );
  }

  /// Creates an ad-hoc voice room in [communityId].
  Future<Result<VoiceRoom>> createVoiceRoom(
    String communityId, {
    required String label,
  }) {
    return _api.post<VoiceRoom>(
      '/api/v1/community/$communityId/interact/voice/rooms',
      body: <String, Object?>{'label': label},
      decode: (json) => VoiceRoom.fromJson(_asMap(json)),
    );
  }

  /// Raises the caller's hand in [roomName].
  Future<Result<HandRaiseState>> raiseHand(
    String communityId,
    String roomName,
  ) {
    return _api.post<HandRaiseState>(
      '/api/v1/community/$communityId/interact/voice/rooms/$roomName/raise-hand',
      decode: (json) {
        final map = _asMap(json);
        return HandRaiseState.fromJson(_asMap(map['hand'] ?? map));
      },
    );
  }

  /// Lowers the caller's hand in [roomName].
  Future<Result<void>> lowerHand(String communityId, String roomName) {
    return _api.post<void>(
      '/api/v1/community/$communityId/interact/voice/rooms/$roomName/lower-hand',
      decode: (_) {},
    );
  }

  /// Fetches live streams for [communityId].
  Future<Result<List<LiveStream>>> fetchCommunityStreams(String communityId) {
    return _api.get<List<LiveStream>>(
      '/api/v1/communities/$communityId/streams',
      decode: (json) {
        final map = _asMap(json);
        final items = map['streams'] as List<Object?>? ?? const [];
        return items.map((e) => LiveStream.fromJson(_asMap(e))).toList();
      },
    );
  }

  /// Fetches the caller's reputation summary for [communityId].
  Future<Result<ReputationSummary>> fetchMyReputation(String communityId) {
    return _api.get<ReputationSummary>(
      '/api/v1/community/$communityId/reputation/me',
      decode: (json) => ReputationSummary.fromJson(_asMap(json)),
    );
  }

  /// Fetches the reputation leaderboard for [communityId].
  Future<Result<List<LeaderboardEntry>>> fetchReputationLeaderboard(
    String communityId, {
    int limit = 25,
  }) {
    return _api.get<List<LeaderboardEntry>>(
      '/api/v1/community/$communityId/reputation/leaderboard',
      query: <String, Object?>{'limit': '$limit'},
      decode: (json) {
        final map = _asMap(json);
        final items = map['leaderboard'] as List<Object?>? ?? const [];
        return items.map((e) => LeaderboardEntry.fromJson(_asMap(e))).toList();
      },
    );
  }

  /// Fetches the top chatters leaderboard for [communityId].
  Future<Result<List<LeaderboardEntry>>> fetchMessageLeaderboard(
    String communityId, {
    String period = 'week',
  }) {
    return _api.get<List<LeaderboardEntry>>(
      '/api/v1/community/$communityId/leaderboard/messages',
      query: <String, Object?>{'period': period},
      decode: (json) {
        final map = _asMap(json);
        final items = map['leaderboard'] as List<Object?>? ?? const [];
        return items.map((e) => LeaderboardEntry.fromJson(_asMap(e))).toList();
      },
    );
  }

  static Map<String, Object?> _asMap(Object? value) {
    if (value is Map<String, Object?>) return value;
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    return const <String, Object?>{};
  }
}
