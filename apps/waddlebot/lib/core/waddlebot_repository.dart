import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';

import 'models/json_helpers.dart';
import 'models/models.dart';

/// Repository encapsulating all WaddleBot REST API calls against `hub_api`.
///
/// Every mutation emits a structured [PenguinLogger.info] log, increments the
/// `waddlebot.action` counter via [MetricsSink], and wraps the call in a
/// [TraceSink] span using only opaque IDs and counts (never PII).
class WaddleBotRepository {
  /// Creates a [WaddleBotRepository] wrapping [api].
  WaddleBotRepository(
    this._api, {
    PenguinLogger? logger,
    MetricsSink? metrics,
    TraceSink? traces,
    this.apiBaseUrl,
  }) : _logger = logger ?? ConsoleLogger(),
       _metrics = metrics ?? const NoopMetricsSink(),
       _traces = traces ?? const NoopTraceSink();

  final PenguinApiClient _api;
  final PenguinLogger _logger;
  final MetricsSink _metrics;
  final TraceSink _traces;

  /// Base URL used for requests requiring direct [http.Request] construction.
  final Uri? apiBaseUrl;

  // ---------------------------------------------------------------------------
  // Communities, Platforms & Settings
  // ---------------------------------------------------------------------------

  /// Lists communities visible to the authenticated user.
  Future<Result<List<CommunitySummary>>> fetchCommunities({
    int page = 1,
    int limit = 25,
    String? search,
  }) {
    final query = <String, Object?>{
      'page': page,
      'limit': limit,
      if (search != null && search.isNotEmpty) 'search': search,
    };
    return _api.get(
      '/api/v1/platform/communities',
      query: query,
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(
          map['communities'],
        ).map(CommunitySummary.fromJson).toList();
      },
    );
  }

  /// Fetches connected platforms aggregate for [communityId].
  Future<Result<List<ConnectedPlatform>>> fetchConnectedPlatforms(
    String communityId,
  ) {
    return _api.get(
      '/api/v1/admin/$communityId/connected-platforms',
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(
          readAny(map, ['connectedPlatforms', 'connected_platforms']),
        ).map(ConnectedPlatform.fromJson).toList();
      },
    );
  }

  /// Fetches editable settings for [communityId].
  Future<Result<CommunitySettings>> fetchCommunitySettings(String communityId) {
    return _api.get(
      '/api/v1/admin/$communityId/settings',
      decode: (json) {
        final map = _requireMap(json);
        final settings = asJsonMap(map['settings']) ?? map;
        return CommunitySettings.fromJson(settings);
      },
    );
  }

  /// Updates community settings for [communityId].
  Future<Result<void>> updateCommunitySettings(
    String communityId, {
    String? displayName,
    String? description,
    bool? isPublic,
    String? joinMode,
    String? channelCreationPolicy,
  }) {
    final body = <String, Object?>{
      'displayName': ?displayName,
      'description': ?description,
      'isPublic': ?isPublic,
      'joinMode': ?joinMode,
      'channelCreationPolicy': ?channelCreationPolicy,
    };
    return _instrumentMutation(
      action: 'update_community_settings',
      communityId: communityId,
      run: () => _api.put<void>(
        '/api/v1/admin/$communityId/settings',
        body: body,
        decode: (_) {},
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Streaming & Live Activity
  // ---------------------------------------------------------------------------

  /// Fetches live streaming status for [communityId].
  Future<Result<StreamStatus>> fetchStreamStatus(String communityId) {
    return _api.get(
      '/api/v1/admin/$communityId/streams/status',
      decode: (json) {
        final map = _requireMap(json);
        final status = asJsonMap(map['status']) ?? map;
        return StreamStatus.fromJson(status);
      },
    );
  }

  /// Fetches configured restream destinations for [communityId].
  Future<Result<List<StreamDestination>>> fetchStreamDestinations(
    String communityId,
  ) {
    return _api.get(
      '/api/v1/admin/$communityId/streams/destinations',
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(
          map['destinations'],
        ).map(StreamDestination.fromJson).toList();
      },
    );
  }

  /// Toggles or sets the emergency force-cut state on [destinationId].
  Future<Result<StreamDestination>> forceCutDestination(
    String communityId,
    String destinationId, {
    required bool forceCut,
  }) {
    return _instrumentMutation(
      action: 'force_cut_destination',
      communityId: communityId,
      attributes: {'destination_id': destinationId, 'force_cut': forceCut},
      run: () => _api.put(
        '/api/v1/admin/$communityId/streams/destinations/$destinationId/force-cut',
        body: {'force_cut': forceCut},
        decode: (json) {
          final map = _requireMap(json);
          final dest = asJsonMap(map['destination']) ?? map;
          return StreamDestination.fromJson(dest);
        },
      ),
    );
  }

  /// Fetches recent live bot interaction events for [communityId].
  Future<Result<List<LiveBotEvent>>> fetchLiveActivity(
    String communityId, {
    int limit = 50,
  }) {
    return _api.get(
      '/api/v1/community/$communityId/live-activity',
      query: {'limit': limit},
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(map['events']).map(LiveBotEvent.fromJson).toList();
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Multi-Stream Chat
  // ---------------------------------------------------------------------------

  /// Fetches distinct chat channels with activity counts for [communityId].
  Future<Result<List<ChatChannel>>> fetchChatChannels(String communityId) {
    return _api.get(
      '/api/v1/community/$communityId/chat/channels',
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(
          map['channels'],
        ).map(ChatChannel.fromJson).toList();
      },
    );
  }

  /// Fetches paginated multi-stream chat history for [communityId].
  Future<Result<ChatHistoryPage>> fetchChatHistory(
    String communityId, {
    String? channelName,
    int limit = 50,
    String? before,
  }) {
    final query = <String, Object?>{
      'limit': limit,
      if (channelName != null && channelName.isNotEmpty)
        'channelName': channelName,
      if (before != null && before.isNotEmpty) 'before': before,
    };
    return _api.get(
      '/api/v1/community/$communityId/chat/history',
      query: query,
      decode: (json) => ChatHistoryPage.fromJson(_requireMap(json)),
    );
  }

  // ---------------------------------------------------------------------------
  // Members & Moderation / Reputation
  // ---------------------------------------------------------------------------

  /// Fetches paginated members for [communityId].
  Future<Result<MemberPage>> fetchMembers(
    String communityId, {
    int page = 1,
    int limit = 25,
    String? search,
    String? role,
  }) {
    final query = <String, Object?>{
      'page': page,
      'limit': limit,
      if (search != null && search.isNotEmpty) 'search': search,
      if (role != null && role.isNotEmpty) 'role': role,
    };
    return _api.get(
      '/api/v1/admin/$communityId/members',
      query: query,
      decode: (json) => MemberPage.fromJson(_requireMap(json)),
    );
  }

  /// Updates the role of [userId] in [communityId].
  Future<Result<void>> updateMemberRole(
    String communityId,
    int userId, {
    required String role,
  }) {
    return _instrumentMutation(
      action: 'update_member_role',
      communityId: communityId,
      attributes: {'target_user_id': userId, 'role': role},
      run: () => _api.put<void>(
        '/api/v1/admin/$communityId/members/$userId/role',
        body: {'role': role},
        decode: (_) {},
      ),
    );
  }

  /// Adjusts or sets the reputation score for [userId] in [communityId].
  Future<Result<ReputationScore>> adjustReputation(
    String communityId,
    int userId, {
    int? amount,
    int? setTo,
    String? reason,
  }) {
    final body = <String, Object?>{
      'amount': ?amount,
      'setTo': ?setTo,
      if (reason != null && reason.isNotEmpty) 'reason': reason,
    };
    return _instrumentMutation(
      action: 'adjust_reputation',
      communityId: communityId,
      attributes: {'target_user_id': userId},
      run: () => _api.put(
        '/api/v1/admin/$communityId/members/$userId/reputation',
        body: body,
        decode: (json) {
          final map = _requireMap(json);
          final rep = asJsonMap(map['reputation']) ?? map;
          return ReputationScore.fromJson(rep);
        },
      ),
    );
  }

  /// Removes (deactivates) [userId] from [communityId], sending a JSON body
  /// via `http.Request('DELETE', ...)` to satisfy `hub_api`'s
  /// `@validate_request(RemoveMemberRequest)`.
  Future<Result<void>> removeMember(
    String communityId,
    int userId, {
    String? reason,
  }) {
    return _instrumentMutation(
      action: 'remove_member',
      communityId: communityId,
      attributes: {'target_user_id': userId},
      run: () async {
        final base = apiBaseUrl;
        if (base == null) {
          return const Result.err(
            ValidationFailure(
              'apiBaseUrl',
              'apiBaseUrl is required for DELETE requests with a JSON body',
            ),
          );
        }
        final url = base.resolve('/api/v1/admin/$communityId/members/$userId');
        final request = http.Request('DELETE', url)
          ..headers['content-type'] = 'application/json'
          ..body = jsonEncode({
            if (reason != null && reason.isNotEmpty) 'reason': reason,
          });
        try {
          final response = await _api.client
              .send(request)
              .timeout(const Duration(seconds: 15));
          await response.stream.drain<void>();
          if (response.statusCode < 200 || response.statusCode >= 300) {
            return Result.err(
              mapFailure(
                Exception('HTTP ${response.statusCode}'),
                response: response,
              ),
            );
          }
          return const Result.ok(null);
        } catch (e, st) {
          return Result.err(mapFailure(e, stackTrace: st));
        }
      },
    );
  }

  /// Fetches members below the community's at-risk threshold.
  Future<Result<List<AtRiskMember>>> fetchAtRiskMembers(
    String communityId, {
    int limit = 50,
  }) {
    return _api.get(
      '/api/v1/admin/$communityId/reputation/at-risk',
      query: {'limit': limit},
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(
          map['members'],
        ).map(AtRiskMember.fromJson).toList();
      },
    );
  }

  /// Fetches the reputation ledger for [communityId], optionally filtered by
  /// [userId].
  Future<Result<List<ReputationHistoryEntry>>> fetchReputationHistory(
    String communityId, {
    int? userId,
    int limit = 50,
    int offset = 0,
  }) {
    final query = <String, Object?>{
      'limit': limit,
      'offset': offset,
      'userId': ?userId,
    };
    return _api.get(
      '/api/v1/admin/$communityId/reputation/history',
      query: query,
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(
          map['entries'],
        ).map(ReputationHistoryEntry.fromJson).toList();
      },
    );
  }

  /// Fetches active soft bans for [communityId].
  Future<Result<List<SoftBanEntry>>> fetchSoftBans(
    String communityId, {
    int limit = 50,
  }) {
    return _api.get(
      '/api/v1/admin/$communityId/reputation/soft-bans',
      query: {'limit': limit},
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(
          readAny(map, ['softBans', 'soft_bans']),
        ).map(SoftBanEntry.fromJson).toList();
      },
    );
  }

  /// Applies a manual soft ban on [userId] in [communityId].
  Future<Result<void>> setSoftBan(
    String communityId,
    int userId, {
    String? expiresAt,
  }) {
    return _instrumentMutation(
      action: 'set_soft_ban',
      communityId: communityId,
      attributes: {'target_user_id': userId},
      run: () => _api.put<void>(
        '/api/v1/admin/$communityId/reputation/soft-bans/$userId',
        body: {'expiresAt': ?expiresAt},
        decode: (_) {},
      ),
    );
  }

  /// Clears an active soft ban on [userId] in [communityId].
  Future<Result<void>> clearSoftBan(String communityId, int userId) {
    return _instrumentMutation(
      action: 'clear_soft_ban',
      communityId: communityId,
      attributes: {'target_user_id': userId},
      run: () => _api.delete<void>(
        '/api/v1/admin/$communityId/reputation/soft-bans/$userId',
        decode: (_) {},
      ),
    );
  }

  /// Fetches reputation policy thresholds for [communityId].
  Future<Result<ReputationPolicyConfig>> fetchReputationConfig(
    String communityId,
  ) {
    return _api.get(
      '/api/v1/admin/$communityId/reputation/config',
      decode: (json) => ReputationPolicyConfig.fromJson(_requireMap(json)),
    );
  }

  /// Updates reputation policy thresholds for [communityId].
  Future<Result<ReputationPolicyConfig>> updateReputationConfig(
    String communityId, {
    bool? softBanEnabled,
    int? softBanFloor,
    bool? hardBanEnabled,
    int? hardBanFloor,
    int? atRiskThreshold,
  }) {
    final body = <String, Object?>{
      'softBanEnabled': ?softBanEnabled,
      'softBanFloor': ?softBanFloor,
      'hardBanEnabled': ?hardBanEnabled,
      'hardBanFloor': ?hardBanFloor,
      'atRiskThreshold': ?atRiskThreshold,
    };
    return _instrumentMutation(
      action: 'update_reputation_config',
      communityId: communityId,
      run: () => _api.put(
        '/api/v1/admin/$communityId/reputation/config',
        body: body,
        decode: (json) => ReputationPolicyConfig.fromJson(_requireMap(json)),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Staff Channels, Roles, Permissions & Forums
  // ---------------------------------------------------------------------------

  /// Fetches hub interaction channels for [communityId].
  Future<Result<List<HubChannel>>> fetchInteractionChannels(
    String communityId,
  ) {
    return _api.get(
      '/api/v1/admin/$communityId/interaction/channels',
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(map['channels']).map(HubChannel.fromJson).toList();
      },
    );
  }

  /// Creates a new hub interaction channel in [communityId].
  Future<Result<HubChannel>> createInteractionChannel(
    String communityId, {
    required String name,
    String description = '',
    String channelType = 'forum',
  }) {
    return _instrumentMutation(
      action: 'create_interaction_channel',
      communityId: communityId,
      attributes: {'channel_type': channelType},
      run: () => _api.post(
        '/api/v1/admin/$communityId/interaction/channels',
        body: {
          'name': name,
          'description': description,
          'channel_type': channelType,
        },
        decode: (json) {
          final map = _requireMap(json);
          final channel = asJsonMap(map['channel']) ?? map;
          return HubChannel.fromJson(channel);
        },
      ),
    );
  }

  /// Fetches community RBAC roles for [communityId].
  Future<Result<List<CommunityRole>>> fetchCommunityRoles(String communityId) {
    return _api.get(
      '/api/v1/admin/$communityId/interaction/roles',
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(map['roles']).map(CommunityRole.fromJson).toList();
      },
    );
  }

  /// Fetches permission overrides for [channelId] in [communityId].
  Future<Result<List<ChannelPermissionOverride>>> fetchChannelOverrides(
    String communityId,
    int channelId,
  ) {
    return _api.get(
      '/api/v1/admin/$communityId/interaction/channels/$channelId/permissions',
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(
          map['overrides'],
        ).map(ChannelPermissionOverride.fromJson).toList();
      },
    );
  }

  /// Replaces permission overrides for [channelId] in [communityId].
  Future<Result<void>> updateChannelOverrides(
    String communityId,
    int channelId,
    List<Map<String, Object?>> overrides,
  ) {
    return _instrumentMutation(
      action: 'update_channel_overrides',
      communityId: communityId,
      attributes: {'channel_id': channelId, 'override_count': overrides.length},
      run: () => _api.put<void>(
        '/api/v1/admin/$communityId/interaction/channels/$channelId/permissions',
        body: {'overrides': overrides},
        decode: (_) {},
      ),
    );
  }

  /// Fetches paginated forum posts in [channelId] for [communityId].
  Future<Result<List<StaffThreadPost>>> fetchForumPosts(
    String communityId,
    int channelId, {
    int page = 1,
    int limit = 20,
  }) {
    return _api.get(
      '/api/v1/community/$communityId/interact/forum/$channelId/posts',
      query: {'page': page, 'limit': limit},
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(
          map['posts'],
        ).map(StaffThreadPost.fromJson).toList();
      },
    );
  }

  /// Fetches a single forum thread [postId] with replies.
  Future<Result<StaffThreadPost>> fetchForumPost(
    String communityId,
    int channelId,
    int postId,
  ) {
    return _api.get(
      '/api/v1/community/$communityId/interact/forum/$channelId/posts/$postId',
      decode: (json) {
        final map = _requireMap(json);
        final post = asJsonMap(map['post']) ?? map;
        return StaffThreadPost.fromJson(post);
      },
    );
  }

  /// Creates a new forum post in [channelId].
  Future<Result<StaffThreadPost>> createForumPost(
    String communityId,
    int channelId, {
    required String title,
    required String body,
  }) {
    return _instrumentMutation(
      action: 'create_forum_post',
      communityId: communityId,
      attributes: {'channel_id': channelId},
      run: () => _api.post(
        '/api/v1/community/$communityId/interact/forum/$channelId/posts',
        body: {'title': title, 'body': body},
        decode: (json) {
          final map = _requireMap(json);
          final post = asJsonMap(map['post']) ?? map;
          return StaffThreadPost.fromJson(post);
        },
      ),
    );
  }

  /// Creates a reply on forum thread [postId].
  Future<Result<StaffThreadReply>> createForumReply(
    String communityId,
    int postId, {
    required String body,
  }) {
    return _instrumentMutation(
      action: 'create_forum_reply',
      communityId: communityId,
      attributes: {'post_id': postId},
      run: () => _api.post(
        '/api/v1/community/$communityId/interact/forum/posts/$postId/replies',
        body: {'body': body},
        decode: (json) {
          final map = _requireMap(json);
          final reply = asJsonMap(map['reply']) ?? map;
          return StaffThreadReply.fromJson(reply);
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Bot Controls: Modules, Commands, Shoutouts, AI Chatter, Announcements, Polls
  // ---------------------------------------------------------------------------

  /// Fetches installed bot modules for [communityId].
  Future<Result<List<BotModule>>> fetchModules(String communityId) {
    return _api.get(
      '/api/v1/admin/$communityId/modules',
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(map['modules']).map(BotModule.fromJson).toList();
      },
    );
  }

  /// Updates enabled state or configuration for [moduleId] in [communityId].
  Future<Result<void>> updateModuleConfig(
    String communityId,
    int moduleId, {
    bool? isEnabled,
    Map<String, Object?>? config,
  }) {
    final body = <String, Object?>{'isEnabled': ?isEnabled, 'config': ?config};
    return _instrumentMutation(
      action: 'update_module_config',
      communityId: communityId,
      attributes: {'module_id': moduleId},
      run: () => _api.put<void>(
        '/api/v1/admin/$communityId/modules/$moduleId/config',
        body: body,
        decode: (_) {},
      ),
    );
  }

  /// Fetches the commands reference list for [communityId] (`{"commands": [...]}`).
  Future<Result<List<BotCommand>>> fetchCommands(String communityId) {
    return _api.get(
      '/api/v1/admin/$communityId/commands',
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(map['commands']).map(BotCommand.fromJson).toList();
      },
    );
  }

  /// Fetches shoutout configuration for [communityId].
  Future<Result<ShoutoutConfig>> fetchShoutoutConfig(String communityId) {
    return _api.get(
      '/api/v1/admin/$communityId/shoutout/config',
      decode: (json) {
        final map = _requireMap(json);
        final cfg = asJsonMap(map['config']) ?? map;
        return ShoutoutConfig.fromJson(cfg);
      },
    );
  }

  /// Updates shoutout configuration for [communityId].
  Future<Result<ShoutoutConfig>> updateShoutoutConfig(
    String communityId,
    ShoutoutConfig config,
  ) {
    return _instrumentMutation(
      action: 'update_shoutout_config',
      communityId: communityId,
      run: () => _api.put(
        '/api/v1/admin/$communityId/shoutout/config',
        body: config.toJson(),
        decode: (json) {
          final map = _requireMap(json);
          final cfg = asJsonMap(map['config']) ?? map;
          return ShoutoutConfig.fromJson(cfg);
        },
      ),
    );
  }

  /// Fetches the auto-shoutout creators list for [communityId].
  Future<Result<List<ShoutoutCreator>>> fetchShoutoutCreators(
    String communityId,
  ) {
    return _api.get(
      '/api/v1/admin/$communityId/shoutout/creators',
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(
          map['creators'],
        ).map(ShoutoutCreator.fromJson).toList();
      },
    );
  }

  /// Adds a creator to the auto-shoutout list for [communityId].
  Future<Result<ShoutoutCreator>> addShoutoutCreator(
    String communityId, {
    required String platform,
    required String username,
  }) {
    return _instrumentMutation(
      action: 'add_shoutout_creator',
      communityId: communityId,
      attributes: {'platform': platform},
      run: () => _api.post(
        '/api/v1/admin/$communityId/shoutout/creators',
        body: {'platform': platform, 'username': username},
        decode: (json) {
          final map = _requireMap(json);
          final creator = asJsonMap(map['creator']) ?? map;
          return ShoutoutCreator.fromJson(creator);
        },
      ),
    );
  }

  /// Removes [creatorId] from the auto-shoutout list for [communityId].
  Future<Result<void>> removeShoutoutCreator(
    String communityId,
    int creatorId,
  ) {
    return _instrumentMutation(
      action: 'remove_shoutout_creator',
      communityId: communityId,
      attributes: {'creator_id': creatorId},
      run: () => _api.delete<void>(
        '/api/v1/admin/$communityId/shoutout/creators/$creatorId',
        decode: (_) {},
      ),
    );
  }

  /// Fetches shoutout history for [communityId].
  Future<Result<List<ShoutoutHistoryEntry>>> fetchShoutoutHistory(
    String communityId,
  ) {
    return _api.get(
      '/api/v1/admin/$communityId/shoutout/history',
      decode: (json) {
        final map = _requireMap(json);
        return asJsonMapList(
          map['history'],
        ).map(ShoutoutHistoryEntry.fromJson).toList();
      },
    );
  }

  /// Fetches AI Chatter configuration for [communityId].
  Future<Result<AiChatterConfig>> fetchAiChatterConfig(String communityId) {
    return _api.get(
      '/api/v1/admin/$communityId/ai-chatter/config',
      decode: (json) {
        final map = _requireMap(json);
        final cfg = asJsonMap(map['config']) ?? map;
        return AiChatterConfig.fromJson(cfg);
      },
    );
  }

  /// Updates AI Chatter configuration for [communityId].
  Future<Result<AiChatterConfig>> updateAiChatterConfig(
    String communityId, {
    bool? enabled,
    int? maxResponsesPerWindow,
    int? windowSeconds,
    int? maxPerUserPerWindow,
    double? responseProbability,
    int? minMessageLength,
  }) {
    final body = <String, Object?>{
      'enabled': ?enabled,
      'max_responses_per_window': ?maxResponsesPerWindow,
      'window_seconds': ?windowSeconds,
      'max_per_user_per_window': ?maxPerUserPerWindow,
      'response_probability': ?responseProbability,
      'min_message_length': ?minMessageLength,
    };
    return _instrumentMutation(
      action: 'update_ai_chatter_config',
      communityId: communityId,
      run: () => _api.put(
        '/api/v1/admin/$communityId/ai-chatter/config',
        body: body,
        decode: (json) {
          final map = _requireMap(json);
          final cfg = asJsonMap(map['config']) ?? map;
          return AiChatterConfig.fromJson(cfg);
        },
      ),
    );
  }

  /// Fetches announcements for [communityId], reading `data` with fallback to
  /// `announcements`.
  Future<Result<List<CommunityAnnouncement>>> fetchAnnouncements(
    String communityId, {
    int page = 1,
    int limit = 20,
  }) {
    return _api.get(
      '/api/v1/admin/$communityId/announcements',
      query: {'page': page, 'limit': limit},
      decode: (json) {
        final map = _requireMap(json);
        final list = readAny(map, ['data', 'announcements']);
        return asJsonMapList(list).map(CommunityAnnouncement.fromJson).toList();
      },
    );
  }

  /// Creates a new announcement in [communityId].
  Future<Result<CommunityAnnouncement>> createAnnouncement(
    String communityId, {
    required String title,
    required String content,
    String announcementType = 'general',
  }) {
    return _instrumentMutation(
      action: 'create_announcement',
      communityId: communityId,
      attributes: {'announcement_type': announcementType},
      run: () => _api.post(
        '/api/v1/admin/$communityId/announcements',
        body: {
          'title': title,
          'content': content,
          'announcement_type': announcementType,
        },
        decode: (json) {
          final map = _requireMap(json);
          final data = asJsonMap(readAny(map, ['data', 'announcement'])) ?? map;
          return CommunityAnnouncement.fromJson(data);
        },
      ),
    );
  }

  /// Publishes [announcementId] in [communityId].
  Future<Result<CommunityAnnouncement>> publishAnnouncement(
    String communityId,
    int announcementId,
  ) {
    return _instrumentMutation(
      action: 'publish_announcement',
      communityId: communityId,
      attributes: {'announcement_id': announcementId},
      run: () => _api.post(
        '/api/v1/admin/$communityId/announcements/$announcementId/publish',
        decode: (json) {
          final map = _requireMap(json);
          final data = asJsonMap(readAny(map, ['data', 'announcement'])) ?? map;
          return CommunityAnnouncement.fromJson(data);
        },
      ),
    );
  }

  /// Broadcasts a published [announcementId] across connected platforms.
  Future<Result<void>> broadcastAnnouncement(
    String communityId,
    int announcementId, {
    List<String> platforms = const ['discord', 'twitch', 'youtube', 'slack'],
  }) {
    return _instrumentMutation(
      action: 'broadcast_announcement',
      communityId: communityId,
      attributes: {
        'announcement_id': announcementId,
        'platform_count': platforms.length,
      },
      run: () => _api.post<void>(
        '/api/v1/admin/$communityId/announcements/$announcementId/broadcast',
        body: {'platforms': platforms},
        decode: (_) {},
      ),
    );
  }

  /// Fetches polls for [communityId].
  Future<Result<List<CommunityPoll>>> fetchPolls(String communityId) {
    return _api.get(
      '/api/v1/admin/$communityId/polls',
      decode: (json) {
        final map = _requireMap(json);
        final list = readAny(map, ['polls', 'data']);
        return asJsonMapList(list).map(CommunityPoll.fromJson).toList();
      },
    );
  }

  /// Creates a new poll in [communityId].
  Future<Result<CommunityPoll>> createPoll(
    String communityId, {
    required String question,
    required List<String> options,
    int? durationMinutes,
  }) {
    return _instrumentMutation(
      action: 'create_poll',
      communityId: communityId,
      attributes: {'option_count': options.length},
      run: () => _api.post(
        '/api/v1/admin/$communityId/polls',
        body: {
          'question': question,
          'options': options,
          'durationMinutes': ?durationMinutes,
        },
        decode: (json) {
          final map = _requireMap(json);
          final poll = asJsonMap(readAny(map, ['poll', 'data'])) ?? map;
          return CommunityPoll.fromJson(poll);
        },
      ),
    );
  }

  /// Deletes [pollId] in [communityId].
  Future<Result<void>> deletePoll(String communityId, int pollId) {
    return _instrumentMutation(
      action: 'delete_poll',
      communityId: communityId,
      attributes: {'poll_id': pollId},
      run: () => _api.delete<void>(
        '/api/v1/admin/$communityId/polls/$pollId',
        decode: (_) {},
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Map<String, Object?> _requireMap(Object? json) {
    final map = asJsonMap(json);
    if (map == null) {
      throw const FormatException('Expected a JSON object');
    }
    return map;
  }

  Future<Result<T>> _instrumentMutation<T>({
    required String action,
    required String communityId,
    Map<String, Object?> attributes = const {},
    required Future<Result<T>> Function() run,
  }) async {
    final spanAttrs = <String, Object?>{
      'action': action,
      'community_id': communityId,
      ...attributes,
    };
    final span = _traces.startSpan('waddlebot.$action', attributes: spanAttrs);
    try {
      _metrics.counter('waddlebot.action', 1, attributes: {'action': action});
      _logger.info('WaddleBot mutation', attributes: spanAttrs);
      final result = await run();
      if (result case Err<T>(:final failure)) {
        span.setAttribute('error', true);
        span.recordError(failure.message);
      }
      return result;
    } catch (e, st) {
      span.setAttribute('error', true);
      span.recordError(e, st);
      rethrow;
    } finally {
      span.end();
    }
  }
}
