import 'json_helpers.dart';

/// Installed bot module for a community.
class BotModule {
  /// Creates a [BotModule].
  const BotModule({
    required this.installationId,
    required this.moduleId,
    this.name,
    this.displayName,
    this.description,
    this.category,
    required this.isEnabled,
    this.config = const {},
    this.installedAt,
  });

  /// Parses a [BotModule] from a JSON map.
  factory BotModule.fromJson(Map<String, Object?> json) {
    final name = readString(json, ['name']);
    return BotModule(
      installationId: readInt(json, ['installationId', 'installation_id']) ?? 0,
      moduleId: readRequiredString(json, ['moduleId', 'module_id']),
      name: name,
      displayName: readString(json, [
        'displayName',
        'display_name',
        'name',
      ], fallback: name),
      description: readString(json, ['description']),
      category: readString(json, ['category']),
      isEnabled: readBool(json, ['isEnabled', 'is_enabled']),
      config: asJsonMap(json['config']) ?? const {},
      installedAt: readDateTime(json, ['installedAt', 'installed_at']),
    );
  }

  /// Installation record ID.
  final int installationId;

  /// Module identifier (e.g., `moderation`, `shoutout`, `ai-chatter`).
  final String moduleId;

  /// Machine name of the module.
  final String? name;

  /// Display name of the module.
  final String? displayName;

  /// Module description.
  final String? description;

  /// Module category.
  final String? category;

  /// Whether the module is currently enabled.
  final bool isEnabled;

  /// Module-specific JSON configuration.
  final Map<String, Object?> config;

  /// Timestamp when the module was installed.
  final DateTime? installedAt;

  /// Serializes this [BotModule] to a JSON map for offline caching.
  Map<String, Object?> toJson() => {
    'installationId': installationId,
    'moduleId': moduleId,
    'name': name,
    'displayName': displayName,
    'description': description,
    'category': category,
    'isEnabled': isEnabled,
    'config': config,
    'installedAt': installedAt?.toIso8601String(),
  };
}

/// Command entry from the community commands reference list.
class BotCommand {
  /// Creates a [BotCommand].
  const BotCommand({
    required this.id,
    required this.command,
    this.moduleName,
    this.description,
    this.category,
    this.permissionLevel,
    this.platforms = const [],
    this.isEnabled = true,
  });

  /// Parses a [BotCommand] from a JSON map.
  factory BotCommand.fromJson(Map<String, Object?> json) {
    return BotCommand(
      id: readInt(json, ['id']) ?? 0,
      command: readRequiredString(json, ['command']),
      moduleName: readString(json, ['module_name', 'moduleName']),
      description: readString(json, ['description']),
      category: readString(json, ['category']),
      permissionLevel: readString(json, [
        'permission_level',
        'permissionLevel',
      ]),
      platforms: readStringList(json, ['platforms']),
      isEnabled: readBool(json, ['is_enabled', 'isEnabled'], fallback: true),
    );
  }

  /// Numeric command ID.
  final int id;

  /// Command trigger string (e.g., `!so`, `/ban`).
  final String command;

  /// Owning module name.
  final String? moduleName;

  /// Command description.
  final String? description;

  /// Command category.
  final String? category;

  /// Required permission level (`everyone`, `moderator`, `admin`).
  final String? permissionLevel;

  /// Supported platforms for this command.
  final List<String> platforms;

  /// Whether the command is currently enabled.
  final bool isEnabled;

  /// Serializes this [BotCommand] to a JSON map for offline caching.
  Map<String, Object?> toJson() => {
    'id': id,
    'command': command,
    'module_name': moduleName,
    'description': description,
    'category': category,
    'permission_level': permissionLevel,
    'platforms': platforms,
    'is_enabled': isEnabled,
  };
}

/// Community shoutout (`!so` / `!vso`) configuration.
class ShoutoutConfig {
  /// Creates a [ShoutoutConfig].
  const ShoutoutConfig({
    this.soEnabled = true,
    this.soPermission = 'moderator',
    this.vsoEnabled = false,
    this.vsoPermission = 'moderator',
    this.autoShoutoutMode = 'off',
    this.triggerFirstMessage = false,
    this.triggerRaidHost = true,
    this.widgetPosition = 'bottom-right',
    this.widgetDurationSeconds = 10,
    this.cooldownMinutes = 15,
  });

  /// Parses a [ShoutoutConfig] from a JSON map.
  factory ShoutoutConfig.fromJson(Map<String, Object?> json) {
    return ShoutoutConfig(
      soEnabled: readBool(json, ['soEnabled', 'so_enabled'], fallback: true),
      soPermission: readRequiredString(json, [
        'soPermission',
        'so_permission',
      ], fallback: 'moderator'),
      vsoEnabled: readBool(json, ['vsoEnabled', 'vso_enabled']),
      vsoPermission: readRequiredString(json, [
        'vsoPermission',
        'vso_permission',
      ], fallback: 'moderator'),
      autoShoutoutMode: readRequiredString(json, [
        'autoShoutoutMode',
        'auto_shoutout_mode',
      ], fallback: 'off'),
      triggerFirstMessage: readBool(json, [
        'triggerFirstMessage',
        'trigger_first_message',
      ]),
      triggerRaidHost: readBool(json, [
        'triggerRaidHost',
        'trigger_raid_host',
      ], fallback: true),
      widgetPosition: readRequiredString(json, [
        'widgetPosition',
        'widget_position',
      ], fallback: 'bottom-right'),
      widgetDurationSeconds:
          readInt(json, ['widgetDurationSeconds', 'widget_duration_seconds']) ??
          10,
      cooldownMinutes:
          readInt(json, ['cooldownMinutes', 'cooldown_minutes']) ?? 15,
    );
  }

  /// Whether `!so` shoutouts are enabled.
  final bool soEnabled;

  /// Minimum permission level required for `!so`.
  final String soPermission;

  /// Whether `!vso` (visual shoutout) is enabled.
  final bool vsoEnabled;

  /// Minimum permission level required for `!vso`.
  final String vsoPermission;

  /// Auto-shoutout mode (`off`, `creators_only`, `all`).
  final String autoShoutoutMode;

  /// Trigger auto-shoutout on a creator's first chat message.
  final bool triggerFirstMessage;

  /// Trigger auto-shoutout on raid or host events.
  final bool triggerRaidHost;

  /// Overlay widget anchor position.
  final String widgetPosition;

  /// Duration in seconds the overlay widget remains visible.
  final int widgetDurationSeconds;

  /// Cooldown in minutes before repeating a shoutout for the same creator.
  final int cooldownMinutes;

  /// Serializes this [ShoutoutConfig] to the camelCase wire format expected by
  /// `PUT /api/v1/admin/<communityId>/shoutout/config`.
  Map<String, Object?> toJson() => {
    'soEnabled': soEnabled,
    'soPermission': soPermission,
    'vsoEnabled': vsoEnabled,
    'vsoPermission': vsoPermission,
    'autoShoutoutMode': autoShoutoutMode,
    'triggerFirstMessage': triggerFirstMessage,
    'triggerRaidHost': triggerRaidHost,
    'widgetPosition': widgetPosition,
    'widgetDurationSeconds': widgetDurationSeconds,
    'cooldownMinutes': cooldownMinutes,
  };
}

/// Creator on the community's auto-shoutout list.
class ShoutoutCreator {
  /// Creates a [ShoutoutCreator].
  const ShoutoutCreator({
    required this.id,
    required this.platform,
    required this.platformUsername,
    this.addedBy,
    this.createdAt,
  });

  /// Parses a [ShoutoutCreator] from a JSON map.
  factory ShoutoutCreator.fromJson(Map<String, Object?> json) {
    return ShoutoutCreator(
      id: readInt(json, ['id']) ?? 0,
      platform: readRequiredString(json, ['platform']),
      platformUsername: readRequiredString(json, [
        'platformUsername',
        'platform_username',
        'username',
      ]),
      addedBy: readInt(json, ['addedBy', 'added_by']),
      createdAt: readDateTime(json, ['createdAt', 'created_at']),
    );
  }

  /// Numeric creator entry ID.
  final int id;

  /// Creator's streaming platform.
  final String platform;

  /// Creator's username on [platform].
  final String platformUsername;

  /// Hub user ID of the admin/mod who added the creator.
  final int? addedBy;

  /// Creation timestamp.
  final DateTime? createdAt;
}

/// Historical shoutout execution log entry.
class ShoutoutHistoryEntry {
  /// Creates a [ShoutoutHistoryEntry].
  const ShoutoutHistoryEntry({
    required this.id,
    required this.platform,
    required this.targetUsername,
    required this.shoutoutType,
    required this.triggerType,
    this.triggeredBy,
    this.createdAt,
  });

  /// Parses a [ShoutoutHistoryEntry] from a JSON map.
  factory ShoutoutHistoryEntry.fromJson(Map<String, Object?> json) {
    return ShoutoutHistoryEntry(
      id: readInt(json, ['id']) ?? 0,
      platform: readRequiredString(json, ['platform']),
      targetUsername: readRequiredString(json, [
        'targetUsername',
        'target_username',
      ]),
      shoutoutType: readRequiredString(json, [
        'shoutoutType',
        'shoutout_type',
      ], fallback: 'so'),
      triggerType: readRequiredString(json, [
        'triggerType',
        'trigger_type',
      ], fallback: 'manual'),
      triggeredBy: readString(json, ['triggeredBy', 'triggered_by']),
      createdAt: readDateTime(json, ['createdAt', 'created_at']),
    );
  }

  /// Numeric history entry ID.
  final int id;

  /// Platform where the shoutout occurred.
  final String platform;

  /// Username of the creator who received the shoutout.
  final String targetUsername;

  /// Shoutout type (`so`, `vso`).
  final String shoutoutType;

  /// Trigger type (`manual`, `first_message`, `raid_host`).
  final String triggerType;

  /// Actor who triggered the shoutout, if manual.
  final String? triggeredBy;

  /// Execution timestamp.
  final DateTime? createdAt;
}

/// AI Chatter rate-limiting and probability configuration.
class AiChatterConfig {
  /// Creates an [AiChatterConfig].
  const AiChatterConfig({
    this.enabled = false,
    this.maxResponsesPerWindow = 10,
    this.windowSeconds = 600,
    this.maxPerUserPerWindow = 2,
    this.responseProbability = 0.30,
    this.minMessageLength = 10,
  });

  /// Parses an [AiChatterConfig] from a JSON map.
  factory AiChatterConfig.fromJson(Map<String, Object?> json) {
    return AiChatterConfig(
      enabled: readBool(json, ['enabled']),
      maxResponsesPerWindow:
          readInt(json, [
            'max_responses_per_window',
            'maxResponsesPerWindow',
          ]) ??
          10,
      windowSeconds: readInt(json, ['window_seconds', 'windowSeconds']) ?? 600,
      maxPerUserPerWindow:
          readInt(json, ['max_per_user_per_window', 'maxPerUserPerWindow']) ??
          2,
      responseProbability:
          readDouble(json, ['response_probability', 'responseProbability']) ??
          0.30,
      minMessageLength:
          readInt(json, ['min_message_length', 'minMessageLength']) ?? 10,
    );
  }

  /// Whether AI Chatter is enabled for the community.
  final bool enabled;

  /// Maximum AI responses allowed per rate-limit window.
  final int maxResponsesPerWindow;

  /// Rate-limit window duration in seconds.
  final int windowSeconds;

  /// Maximum AI responses per individual user per window.
  final int maxPerUserPerWindow;

  /// Probability (0.0–1.0) of responding to eligible messages.
  final double responseProbability;

  /// Minimum character length for a message to be eligible.
  final int minMessageLength;
}

/// Community announcement record.
class CommunityAnnouncement {
  /// Creates a [CommunityAnnouncement].
  const CommunityAnnouncement({
    required this.id,
    required this.communityId,
    required this.title,
    required this.content,
    this.announcementType = 'general',
    this.status = 'draft',
    this.isPinned = false,
    this.createdByName,
    this.createdAt,
    this.publishedAt,
  });

  /// Parses a [CommunityAnnouncement] from a JSON map.
  factory CommunityAnnouncement.fromJson(Map<String, Object?> json) {
    return CommunityAnnouncement(
      id: readInt(json, ['id']) ?? 0,
      communityId: readRequiredString(json, ['community_id', 'communityId']),
      title: readRequiredString(json, ['title']),
      content: readRequiredString(json, ['content']),
      announcementType: readRequiredString(json, [
        'announcement_type',
        'announcementType',
      ], fallback: 'general'),
      status: readRequiredString(json, ['status'], fallback: 'draft'),
      isPinned: readBool(json, ['is_pinned', 'isPinned']),
      createdByName: readString(json, ['created_by_name', 'createdByName']),
      createdAt: readDateTime(json, ['created_at', 'createdAt']),
      publishedAt: readDateTime(json, ['published_at', 'publishedAt']),
    );
  }

  /// Numeric announcement ID.
  final int id;

  /// Public UUID of the community.
  final String communityId;

  /// Announcement title.
  final String title;

  /// Announcement body content.
  final String content;

  /// Category (`general`, `important`, `event`, `update`).
  final String announcementType;

  /// Lifecycle status (`draft`, `published`, `archived`).
  final String status;

  /// Whether the announcement is pinned.
  final bool isPinned;

  /// Display name of the creator.
  final String? createdByName;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Publication timestamp, if published.
  final DateTime? publishedAt;
}

/// Community poll record with flexible option parsing.
class CommunityPoll {
  /// Creates a [CommunityPoll].
  const CommunityPoll({
    required this.id,
    required this.question,
    this.options = const [],
    this.status = 'active',
    this.createdAt,
    this.expiresAt,
    this.totalVotes = 0,
  });

  /// Parses a [CommunityPoll] from a JSON map, handling flexible option shapes.
  factory CommunityPoll.fromJson(Map<String, Object?> json) {
    final rawOptions = asJsonList(readAny(json, ['options', 'choices']));
    final parsedOptions = <Map<String, Object?>>[];
    var computedVotes = 0;

    for (var i = 0; i < rawOptions.length; i++) {
      final item = rawOptions[i];
      if (item is String) {
        parsedOptions.add({'id': i + 1, 'label': item, 'votes': 0});
      } else {
        final map = asJsonMap(item);
        if (map != null) {
          final votes =
              readInt(map, ['votes', 'vote_count', 'voteCount', 'count']) ?? 0;
          computedVotes += votes;
          parsedOptions.add({
            'id': readAny(map, ['id', 'option_id', 'optionId']) ?? (i + 1),
            'label': readRequiredString(map, [
              'label',
              'text',
              'title',
              'name',
              'option',
            ]),
            'votes': votes,
          });
        }
      }
    }

    final explicitTotal = readInt(json, [
      'totalVotes',
      'total_votes',
      'votes_total',
    ]);

    return CommunityPoll(
      id: readInt(json, ['id', 'poll_id', 'pollId']) ?? 0,
      question: readRequiredString(json, ['question', 'title', 'prompt']),
      options: parsedOptions,
      status: readRequiredString(json, ['status', 'state'], fallback: 'active'),
      createdAt: readDateTime(json, ['createdAt', 'created_at']),
      expiresAt: readDateTime(json, [
        'expiresAt',
        'expires_at',
        'ends_at',
        'endsAt',
      ]),
      totalVotes: explicitTotal ?? computedVotes,
    );
  }

  /// Numeric poll ID.
  final int id;

  /// Poll question text.
  final String question;

  /// Normalized poll options (`id`, `label`, `votes`).
  final List<Map<String, Object?>> options;

  /// Poll status (`active`, `closed`, `ended`).
  final String status;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Expiration timestamp, if scheduled.
  final DateTime? expiresAt;

  /// Total vote count across all options.
  final int totalVotes;
}
