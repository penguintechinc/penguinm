import 'package:waddlebot/core/models/models.dart';

/// Deterministic mock JSON payloads and domain fixtures (>=4 items per feature)
/// for WaddleBot unit, provider, and widget tests.
class WaddleBotFixtures {
  const WaddleBotFixtures._();

  /// Primary streamer community UUID used across fixtures.
  static const String streamerCommunityId =
      '11111111-1111-4111-8111-111111111111';

  /// Secondary corporate community UUID.
  static const String corporateCommunityId =
      '22222222-2222-4222-8222-222222222222';

  /// Raw JSON list for `GET /api/v1/platform/communities`.
  static List<Map<String, Object?>> communitiesJson() => [
    {
      'id': streamerCommunityId,
      'name': 'pixel-penguin-live',
      'displayName': 'PixelPenguin Live',
      'description': 'Main Twitch/YouTube variety stream community',
      'primaryPlatform': 'twitch',
      'memberCount': 1420,
      'isPublic': true,
      'isActive': true,
      'communityType': 'streamer',
    },
    {
      'id': corporateCommunityId,
      'name': 'penguintech-eng',
      'displayName': 'PenguinTech Engineering',
      'description': 'Internal engineering & release coordination',
      'primaryPlatform': 'slack',
      'memberCount': 86,
      'isPublic': false,
      'isActive': true,
      'communityType': 'corporate',
    },
    {
      'id': '33333333-3333-4333-8333-333333333333',
      'name': 'speedrun-guild',
      'displayName': 'Speedrun Guild',
      'description': 'General gaming & tournament community',
      'primaryPlatform': 'discord',
      'memberCount': 530,
      'isPublic': true,
      'isActive': true,
      'communityType': 'general',
    },
    {
      'id': '44444444-4444-4444-8444-444444444444',
      'name': 'kick-afterhours',
      'displayName': 'Kick Afterhours',
      'description': 'Late-night IRL & music stream',
      'primaryPlatform': 'kick',
      'memberCount': 310,
      'isPublic': true,
      'isActive': true,
    },
  ];

  /// Parsed [CommunitySummary] list.
  static List<CommunitySummary> communities() =>
      communitiesJson().map(CommunitySummary.fromJson).toList();

  /// Raw JSON list for `connected-platforms`.
  static List<Map<String, Object?>> connectedPlatformsJson() => [
    {'platform': 'twitch', 'serverCount': 1, 'isActive': true},
    {'platform': 'youtube', 'serverCount': 1, 'isActive': true},
    {'platform': 'discord', 'serverCount': 2, 'isActive': true},
    {'platform': 'kick', 'serverCount': 1, 'isActive': false},
  ];

  /// Raw JSON for `settings`.
  static Map<String, Object?> communitySettingsJson() => {
    'name': 'pixel-penguin-live',
    'displayName': 'PixelPenguin Live',
    'description': 'Main Twitch/YouTube variety stream community',
    'platform': 'twitch',
    'isPublic': true,
    'joinMode': 'open',
    'channelCreationPolicy': 'admin_only',
    'config': {'slow_mode_seconds': 5},
  };

  /// Raw JSON for `streams/status`.
  static Map<String, Object?> streamStatusJson() => {
    'is_streaming': true,
    'started_at': '2026-11-30T12:00:00Z',
    'transcode_applied': true,
    'destinations_enabled': 3,
  };

  /// Raw JSON list for `streams/destinations`.
  static List<Map<String, Object?>> streamDestinationsJson() => [
    {
      'id': 'dest-twitch-1',
      'platform': 'twitch',
      'rtmp_url': 'rtmps://live.twitch.tv',
      'max_resolution': '1080p',
      'video_codec': 'h264',
      'enabled': true,
      'force_cut': false,
      'created_at': '2026-11-01T10:00:00Z',
    },
    {
      'id': 'dest-yt-2',
      'platform': 'youtube',
      'rtmp_url': 'rtmps://a.rtmp.youtube.com',
      'max_resolution': '1440p',
      'video_codec': 'hevc',
      'enabled': true,
      'force_cut': false,
      'created_at': '2026-11-01T10:05:00Z',
    },
    {
      'id': 'dest-kick-3',
      'platform': 'kick',
      'rtmp_url': 'rtmps://fa723fc1b171.global-contribute.live-video.net',
      'max_resolution': '1080p',
      'video_codec': 'h264',
      'enabled': true,
      'force_cut': false,
      'created_at': '2026-11-02T09:00:00Z',
    },
    {
      'id': 'dest-backup-4',
      'platform': 'waddles',
      'rtmp_url': 'rtmp://ingest.waddles.live',
      'max_resolution': '720p',
      'video_codec': 'h264',
      'enabled': false,
      'force_cut': true,
      'created_at': '2026-11-03T09:00:00Z',
    },
  ];

  /// Raw JSON list for `live-activity`.
  static List<Map<String, Object?>> liveBotEventsJson() => [
    {
      'id': 101,
      'community_id': streamerCommunityId,
      'platform': 'twitch',
      'actor': 'mod_alex',
      'message_in': '!so cozy_coder',
      'reply_out': 'Check out cozy_coder over at twitch.tv/cozy_coder!',
      'occurred_at': '2026-11-30T13:10:00Z',
    },
    {
      'id': 102,
      'community_id': streamerCommunityId,
      'platform': 'youtube',
      'actor': 'yt_viewer_9',
      'message_in': '!uptime',
      'reply_out': 'Stream has been live for 1h 12m.',
      'occurred_at': '2026-11-30T13:12:00Z',
    },
    {
      'id': 103,
      'community_id': streamerCommunityId,
      'platform': 'discord',
      'actor': 'helper_bot',
      'message_in': '/poll status',
      'reply_out': 'Next game poll is active (42 votes).',
      'occurred_at': '2026-11-30T13:14:00Z',
    },
    {
      'id': 104,
      'community_id': streamerCommunityId,
      'platform': 'kick',
      'actor': 'kick_raider',
      'message_in': '!clip',
      'reply_out': 'Clip marker saved at 01:15:04.',
      'occurred_at': '2026-11-30T13:15:00Z',
    },
  ];

  /// Raw JSON list for `chat/channels`.
  static List<Map<String, Object?>> chatChannelsJson() => [
    {
      'name': 'live-chat',
      'message_count': 4820,
      'last_message_at': '2026-11-30T13:20:00Z',
    },
    {
      'name': 'mod-log',
      'message_count': 142,
      'last_message_at': '2026-11-30T13:18:00Z',
    },
    {
      'name': 'subscriber-lounge',
      'message_count': 890,
      'last_message_at': '2026-11-30T13:11:00Z',
    },
    {
      'name': 'raid-alerts',
      'message_count': 64,
      'last_message_at': '2026-11-30T12:45:00Z',
    },
  ];

  /// Raw JSON list for `chat/history`.
  static List<Map<String, Object?>> chatMessagesJson() => [
    {
      'id': 501,
      'community_id': streamerCommunityId,
      'channel_name': 'live-chat',
      'sender_id': 11,
      'sender_platform': 'twitch',
      'sender_username': 'cozy_coder',
      'sender_avatar_url': null,
      'content': 'Audio levels sound crisp today!',
      'message_type': 'message',
      'created_at': '2026-11-30T13:16:00Z',
    },
    {
      'id': 502,
      'community_id': streamerCommunityId,
      'channel_name': 'live-chat',
      'sender_id': 12,
      'sender_platform': 'youtube',
      'sender_username': 'yt_viewer_9',
      'sender_avatar_url': null,
      'content': 'Hyped for the boss rush!',
      'message_type': 'message',
      'created_at': '2026-11-30T13:17:00Z',
    },
    {
      'id': 503,
      'community_id': streamerCommunityId,
      'channel_name': 'live-chat',
      'sender_id': 13,
      'sender_platform': 'discord',
      'sender_username': 'mod_alex',
      'sender_avatar_url': null,
      'content': 'Reminder: keep spoilers in #spoilers.',
      'message_type': 'message',
      'created_at': '2026-11-30T13:18:00Z',
    },
    {
      'id': 504,
      'community_id': streamerCommunityId,
      'channel_name': 'mod-log',
      'sender_id': 14,
      'sender_platform': 'waddles',
      'sender_username': 'spam_bot_99',
      'sender_avatar_url': null,
      'content': 'Free nitro link [removed]',
      'message_type': 'system',
      'created_at': '2026-11-30T13:19:00Z',
    },
  ];

  /// Raw JSON list for `members`.
  static List<Map<String, Object?>> membersJson() => [
    {
      'id': 11,
      'userId': 'user-uuid-11',
      'username': 'cozy_coder',
      'email': 'cozy@example.com',
      'avatarUrl': null,
      'role': 'member',
      'reputation': ReputationScore.fromScore(815).scoreMap(),
      'joinedAt': '2026-06-01T00:00:00Z',
    },
    {
      'id': 12,
      'userId': 'user-uuid-12',
      'username': 'yt_viewer_9',
      'email': null,
      'avatarUrl': null,
      'role': 'member',
      'reputation': ReputationScore.fromScore(690).scoreMap(),
      'joinedAt': '2026-08-12T00:00:00Z',
    },
    {
      'id': 13,
      'userId': 'user-uuid-13',
      'username': 'mod_alex',
      'email': 'alex@example.com',
      'avatarUrl': null,
      'role': 'moderator',
      'reputation': ReputationScore.fromScore(780).scoreMap(),
      'joinedAt': '2026-01-15T00:00:00Z',
    },
    {
      'id': 14,
      'userId': 'user-uuid-14',
      'username': 'spam_bot_99',
      'email': null,
      'avatarUrl': null,
      'role': 'member',
      'reputation': ReputationScore.fromScore(340).scoreMap(),
      'joinedAt': '2026-11-28T00:00:00Z',
    },
  ];

  /// Raw JSON list for `reputation/at-risk`.
  static List<Map<String, Object?>> atRiskMembersJson() => [
    {
      'userId': 'user-uuid-14',
      'displayName': 'spam_bot_99',
      'score': 340,
      'tier': 'Poor',
      'belowSoftBanFloor': true,
      'belowHardBanFloor': true,
    },
    {
      'userId': 'user-uuid-15',
      'displayName': 'backseat_ben',
      'score': 430,
      'tier': 'Poor',
      'belowSoftBanFloor': true,
      'belowHardBanFloor': false,
    },
    {
      'userId': 'user-uuid-16',
      'displayName': 'capslock_carl',
      'score': 510,
      'tier': 'Poor',
      'belowSoftBanFloor': false,
      'belowHardBanFloor': false,
    },
    {
      'userId': 'user-uuid-17',
      'displayName': 'link_larry',
      'score': 565,
      'tier': 'Poor',
      'belowSoftBanFloor': false,
      'belowHardBanFloor': false,
    },
  ];

  /// Raw JSON list for `reputation/history`.
  static List<Map<String, Object?>> reputationHistoryJson() => [
    {
      'id': 1,
      'userUuid': 'user-uuid-14',
      'delta': -50,
      'balanceAfter': 340,
      'kind': 'manual',
      'reasonCode': 401,
      'actorType': 'admin',
      'sourceEvent': 'phishing_link',
      'occurredAt': '2026-11-30T13:05:00Z',
    },
    {
      'id': 2,
      'userUuid': 'user-uuid-14',
      'delta': -25,
      'balanceAfter': 390,
      'kind': 'auto',
      'reasonCode': 202,
      'actorType': 'bot',
      'sourceEvent': 'automod_spam',
      'occurredAt': '2026-11-30T12:40:00Z',
    },
    {
      'id': 3,
      'userUuid': 'user-uuid-11',
      'delta': 15,
      'balanceAfter': 815,
      'kind': 'event',
      'reasonCode': 101,
      'actorType': 'system',
      'sourceEvent': 'helpful_reply',
      'occurredAt': '2026-11-30T11:20:00Z',
    },
    {
      'id': 4,
      'userUuid': 'user-uuid-15',
      'delta': -30,
      'balanceAfter': 430,
      'kind': 'manual',
      'reasonCode': 305,
      'actorType': 'moderator',
      'sourceEvent': 'backseating',
      'occurredAt': '2026-11-29T22:10:00Z',
    },
  ];

  /// Raw JSON list for `reputation/soft-bans`.
  static List<Map<String, Object?>> softBansJson() => [
    {
      'userId': 'user-uuid-14',
      'displayName': 'spam_bot_99',
      'reason': 'Repeated scam links',
      'setByType': 'admin',
      'setAt': '2026-11-30T13:06:00Z',
      'expiresAt': null,
    },
    {
      'userId': 'user-uuid-15',
      'displayName': 'backseat_ben',
      'reason': 'Ignoring spoiler warnings',
      'setByType': 'moderator',
      'setAt': '2026-11-29T22:15:00Z',
      'expiresAt': '2026-12-01T22:15:00Z',
    },
    {
      'userId': 'user-uuid-18',
      'displayName': 'raider_rick',
      'reason': 'Automated floor trigger',
      'setByType': 'auto',
      'setAt': '2026-11-28T19:00:00Z',
      'expiresAt': '2026-12-05T19:00:00Z',
    },
    {
      'userId': 'user-uuid-19',
      'displayName': 'emote_flood',
      'reason': 'Giveaway bot abuse',
      'setByType': 'admin',
      'setAt': '2026-11-27T15:30:00Z',
      'expiresAt': null,
    },
  ];

  /// Raw JSON for `reputation/config`.
  static Map<String, Object?> reputationConfigJson() => {
    'success': true,
    'softBanEnabled': true,
    'softBanFloor': 450,
    'hardBanEnabled': false,
    'hardBanFloor': 350,
    'atRiskThreshold': 580,
    'scoreMin': 300,
    'scoreMax': 850,
    'scoreDefault': 650,
    'updatedAt': '2026-11-25T12:00:00Z',
  };

  /// Raw JSON list for `interaction/channels`.
  static List<Map<String, Object?>> interactionChannelsJson() => [
    {
      'id': 1,
      'community_id': streamerCommunityId,
      'name': 'mod-incidents',
      'description': 'Private moderator escalation forum',
      'channel_type': 'forum',
      'sort_order': 1,
      'is_active': true,
      'has_chat': false,
      'has_voice': false,
      'has_video': false,
      'is_broadcast': false,
      'created_at': '2026-10-01T00:00:00Z',
    },
    {
      'id': 2,
      'community_id': streamerCommunityId,
      'name': 'staff-backstage',
      'description': 'Live show cue & mod coordination chat',
      'channel_type': 'chat',
      'sort_order': 2,
      'is_active': true,
      'has_chat': true,
      'has_voice': true,
      'has_video': false,
      'is_broadcast': false,
      'created_at': '2026-10-01T00:05:00Z',
    },
    {
      'id': 3,
      'community_id': streamerCommunityId,
      'name': 'community-ideas',
      'description': 'Public suggestions forum',
      'channel_type': 'forum',
      'sort_order': 3,
      'is_active': true,
      'has_chat': false,
      'has_voice': false,
      'has_video': false,
      'is_broadcast': false,
      'created_at': '2026-10-02T00:00:00Z',
    },
    {
      'id': 4,
      'community_id': streamerCommunityId,
      'name': 'stream-schedule',
      'description': 'Broadcast announcements',
      'channel_type': 'chat',
      'sort_order': 4,
      'is_active': true,
      'has_chat': true,
      'has_voice': false,
      'has_video': false,
      'is_broadcast': true,
      'created_at': '2026-10-03T00:00:00Z',
    },
  ];

  /// Raw JSON list for `interaction/roles`.
  static List<Map<String, Object?>> communityRolesJson() => [
    {
      'id': 1,
      'community_id': streamerCommunityId,
      'name': 'admin',
      'display_name': 'Admin',
      'description': 'Full community control',
      'is_system': true,
      'role_kind': 1,
      'priority': 100,
      'scopes': ['*:admin', '*:write', '*:read'],
      'scopes_editable': false,
      'deletable': false,
    },
    {
      'id': 2,
      'community_id': streamerCommunityId,
      'name': 'moderator',
      'display_name': 'Moderator',
      'description': 'Chat and reputation moderation',
      'is_system': true,
      'role_kind': 2,
      'priority': 50,
      'scopes': ['channels:view', 'channels:send_chat', 'reputation:manage'],
      'scopes_editable': true,
      'deletable': false,
    },
    {
      'id': 3,
      'community_id': streamerCommunityId,
      'name': 'member',
      'display_name': 'Member',
      'description': 'Standard community member',
      'is_system': true,
      'role_kind': 3,
      'priority': 10,
      'scopes': ['channels:view', 'channels:send_chat'],
      'scopes_editable': false,
      'deletable': false,
    },
    {
      'id': 4,
      'community_id': streamerCommunityId,
      'name': 'vip',
      'display_name': 'VIP',
      'description': 'Recognized regular',
      'is_system': false,
      'role_kind': 0,
      'priority': 20,
      'scopes': ['channels:view', 'channels:send_chat'],
      'scopes_editable': true,
      'deletable': true,
    },
  ];

  /// Raw JSON list for `forum/<channelId>/posts`.
  static List<Map<String, Object?>> staffForumPostsJson() => [
    {
      'id': 201,
      'hub_channel_id': 1,
      'title': 'Raid wave spammer pattern',
      'body': 'Seeing coordinated accounts posting shortened URLs.',
      'tags': ['security', 'automod'],
      'author_hub_user_id': 13,
      'author_platform': 'discord',
      'author_username': 'mod_alex',
      'is_pinned': true,
      'is_locked': false,
      'reply_count': 2,
      'last_reply_at': '2026-11-30T13:00:00Z',
      'created_at': '2026-11-30T12:30:00Z',
      'replies': [
        {
          'id': 301,
          'author_hub_user_id': 11,
          'author_platform': 'twitch',
          'author_username': 'cozy_coder',
          'content': 'Added domain pattern to blocklist.',
          'created_at': '2026-11-30T12:45:00Z',
        },
      ],
    },
    {
      'id': 202,
      'hub_channel_id': 1,
      'title': 'Subathon mod shift handoff',
      'body': 'Covering 14:00-18:00 UTC.',
      'tags': ['schedule'],
      'author_hub_user_id': 13,
      'author_platform': 'twitch',
      'author_username': 'mod_alex',
      'is_pinned': false,
      'is_locked': false,
      'reply_count': 0,
      'created_at': '2026-11-30T11:00:00Z',
    },
    {
      'id': 203,
      'hub_channel_id': 1,
      'title': 'Shoutout list additions for charity stream',
      'body': 'Please verify handles before Friday.',
      'tags': ['charity', 'shoutouts'],
      'author_hub_user_id': 11,
      'author_platform': 'twitch',
      'author_username': 'cozy_coder',
      'is_pinned': false,
      'is_locked': false,
      'reply_count': 1,
      'created_at': '2026-11-29T18:00:00Z',
    },
    {
      'id': 204,
      'hub_channel_id': 1,
      'title': 'Archive: October policy review',
      'body': 'Updated soft-ban floor to 450.',
      'tags': ['policy'],
      'author_hub_user_id': 13,
      'author_platform': 'discord',
      'author_username': 'mod_alex',
      'is_pinned': false,
      'is_locked': true,
      'reply_count': 4,
      'created_at': '2026-11-01T10:00:00Z',
    },
  ];

  /// Raw JSON list for `modules`.
  static List<Map<String, Object?>> botModulesJson() => [
    {
      'installationId': 1,
      'moduleId': 'automod',
      'name': 'automod',
      'displayName': 'AutoMod Shield',
      'description': 'Link & spam filtering across platforms',
      'category': 'moderation',
      'isEnabled': true,
      'config': {'block_links': true},
    },
    {
      'installationId': 2,
      'moduleId': 'shoutout',
      'name': 'shoutout',
      'displayName': 'Creator Shoutouts',
      'description': 'Manual and auto shoutouts with overlay',
      'category': 'streaming',
      'isEnabled': true,
      'config': {},
    },
    {
      'installationId': 3,
      'moduleId': 'ai-chatter',
      'name': 'ai-chatter',
      'displayName': 'AI Chatter',
      'description': 'Context-aware chat companion',
      'category': 'engagement',
      'isEnabled': false,
      'config': {},
    },
    {
      'installationId': 4,
      'moduleId': 'loyalty',
      'name': 'loyalty',
      'displayName': 'Loyalty & Points',
      'description': 'Watch-time points and redemptions',
      'category': 'engagement',
      'isEnabled': true,
      'config': {},
    },
  ];

  /// Raw JSON list for `commands`.
  static List<Map<String, Object?>> botCommandsJson() => [
    {
      'id': 1,
      'command': '!so',
      'module_name': 'shoutout',
      'description': 'Shout out a creator in chat',
      'category': 'streaming',
      'permission_level': 'moderator',
      'platforms': ['twitch', 'youtube', 'kick'],
      'is_enabled': true,
    },
    {
      'id': 2,
      'command': '!vso',
      'module_name': 'shoutout',
      'description': 'Trigger visual clip shoutout overlay',
      'category': 'streaming',
      'permission_level': 'moderator',
      'platforms': ['twitch'],
      'is_enabled': true,
    },
    {
      'id': 3,
      'command': '!uptime',
      'module_name': 'core',
      'description': 'Show current stream uptime',
      'category': 'info',
      'permission_level': 'everyone',
      'platforms': ['twitch', 'youtube', 'kick'],
      'is_enabled': true,
    },
    {
      'id': 4,
      'command': '!rep',
      'module_name': 'reputation',
      'description': 'Check reputation score',
      'category': 'moderation',
      'permission_level': 'everyone',
      'platforms': ['twitch', 'discord'],
      'is_enabled': true,
    },
  ];

  /// Raw JSON for `shoutout/config`.
  static Map<String, Object?> shoutoutConfigJson() => {
    'soEnabled': true,
    'soPermission': 'moderator',
    'vsoEnabled': true,
    'vsoPermission': 'moderator',
    'autoShoutoutMode': 'creators_only',
    'triggerFirstMessage': true,
    'triggerRaidHost': true,
    'widgetPosition': 'bottom-right',
    'widgetDurationSeconds': 12,
    'cooldownMinutes': 15,
  };

  /// Raw JSON list for `shoutout/creators`.
  static List<Map<String, Object?>> shoutoutCreatorsJson() => [
    {
      'id': 1,
      'platform': 'twitch',
      'platformUsername': 'cozy_coder',
      'addedBy': 13,
      'createdAt': '2026-11-01T12:00:00Z',
    },
    {
      'id': 2,
      'platform': 'youtube',
      'platformUsername': 'pixel_art_daily',
      'addedBy': 13,
      'createdAt': '2026-11-05T12:00:00Z',
    },
    {
      'id': 3,
      'platform': 'kick',
      'platformUsername': 'speedrun_sam',
      'addedBy': 13,
      'createdAt': '2026-11-10T12:00:00Z',
    },
    {
      'id': 4,
      'platform': 'twitch',
      'platformUsername': 'retro_beats',
      'addedBy': 13,
      'createdAt': '2026-11-15T12:00:00Z',
    },
  ];

  /// Raw JSON list for `shoutout/history`.
  static List<Map<String, Object?>> shoutoutHistoryJson() => [
    {
      'id': 1,
      'platform': 'twitch',
      'targetUsername': 'cozy_coder',
      'shoutoutType': 'so',
      'triggerType': 'manual',
      'triggeredBy': 'mod_alex',
      'createdAt': '2026-11-30T13:10:00Z',
    },
    {
      'id': 2,
      'platform': 'twitch',
      'targetUsername': 'retro_beats',
      'shoutoutType': 'vso',
      'triggerType': 'raid_host',
      'triggeredBy': null,
      'createdAt': '2026-11-30T12:20:00Z',
    },
    {
      'id': 3,
      'platform': 'youtube',
      'targetUsername': 'pixel_art_daily',
      'shoutoutType': 'so',
      'triggerType': 'first_message',
      'triggeredBy': null,
      'createdAt': '2026-11-29T20:05:00Z',
    },
    {
      'id': 4,
      'platform': 'kick',
      'targetUsername': 'speedrun_sam',
      'shoutoutType': 'so',
      'triggerType': 'manual',
      'triggeredBy': 'mod_alex',
      'createdAt': '2026-11-28T19:00:00Z',
    },
  ];

  /// Raw JSON for `ai-chatter/config`.
  static Map<String, Object?> aiChatterConfigJson() => {
    'enabled': true,
    'max_responses_per_window': 8,
    'window_seconds': 300,
    'max_per_user_per_window': 2,
    'response_probability': 0.25,
    'min_message_length': 12,
  };

  /// Raw JSON list for `announcements`.
  static List<Map<String, Object?>> announcementsJson() => [
    {
      'id': 1,
      'community_id': streamerCommunityId,
      'title': 'Charity Subathon This Friday',
      'content': 'Starting at 18:00 UTC with guest creators!',
      'announcement_type': 'event',
      'status': 'published',
      'is_pinned': true,
      'created_by_name': 'mod_alex',
      'created_at': '2026-11-28T10:00:00Z',
      'published_at': '2026-11-28T10:05:00Z',
    },
    {
      'id': 2,
      'community_id': streamerCommunityId,
      'title': 'New AutoMod Link Rules',
      'content': 'Only VIPs and mods can post external clips.',
      'announcement_type': 'important',
      'status': 'published',
      'is_pinned': false,
      'created_by_name': 'mod_alex',
      'created_at': '2026-11-26T10:00:00Z',
      'published_at': '2026-11-26T10:05:00Z',
    },
    {
      'id': 3,
      'community_id': streamerCommunityId,
      'title': 'Holiday Merch Drop Draft',
      'content': 'Previewing hoodies next week.',
      'announcement_type': 'update',
      'status': 'draft',
      'is_pinned': false,
      'created_by_name': 'cozy_coder',
      'created_at': '2026-11-29T14:00:00Z',
    },
    {
      'id': 4,
      'community_id': streamerCommunityId,
      'title': 'October Stream Recap',
      'content': 'Thanks for 10k hours watched!',
      'announcement_type': 'general',
      'status': 'archived',
      'is_pinned': false,
      'created_by_name': 'mod_alex',
      'created_at': '2026-11-01T10:00:00Z',
    },
  ];

  /// Raw JSON list for `polls`.
  static List<Map<String, Object?>> pollsJson() => [
    {
      'id': 1,
      'question': 'Next boss rush game?',
      'options': [
        {'id': 1, 'label': 'Hollow Knight', 'votes': 24},
        {'id': 2, 'label': 'Celeste', 'votes': 18},
      ],
      'status': 'active',
      'createdAt': '2026-11-30T13:00:00Z',
      'expiresAt': '2026-11-30T14:00:00Z',
      'totalVotes': 42,
    },
    {
      'id': 2,
      'question': 'Preferred weekend stream start time?',
      'options': ['16:00 UTC', '18:00 UTC', '20:00 UTC'],
      'status': 'active',
      'created_at': '2026-11-29T12:00:00Z',
      'total_votes': 0,
    },
    {
      'id': 3,
      'question': 'Enable AI Chatter during Q&A?',
      'options': [
        {'option_id': 10, 'text': 'Yes', 'vote_count': 61},
        {'option_id': 11, 'text': 'No', 'vote_count': 19},
      ],
      'status': 'closed',
      'created_at': '2026-11-20T12:00:00Z',
    },
    {
      'id': 4,
      'question': 'Community movie night pick',
      'choices': [
        {'id': 1, 'title': 'Spirited Away', 'count': 33},
        {'id': 2, 'title': 'Spider-Verse', 'count': 41},
      ],
      'state': 'ended',
      'created_at': '2026-11-10T12:00:00Z',
    },
  ];
}

extension on ReputationScore {
  Map<String, Object?> scoreMap() => {
    'score': score,
    'label': label,
    'shortLabel': shortLabel,
    'tierMin': tierMin,
    'tierMax': tierMax,
    'systemMin': systemMin,
    'systemMax': systemMax,
  };
}
