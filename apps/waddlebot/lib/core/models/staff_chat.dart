import 'json_helpers.dart';

/// Hub interaction channel (forum or chat) inside a community.
class HubChannel {
  /// Creates a [HubChannel].
  const HubChannel({
    required this.id,
    required this.communityId,
    required this.name,
    this.description,
    this.channelType = 'forum',
    this.sortOrder = 0,
    this.isActive = true,
    this.hasChat = true,
    this.hasVoice = false,
    this.hasVideo = false,
    this.isBroadcast = false,
    this.createdAt,
  });

  /// Parses a [HubChannel] from a JSON map.
  factory HubChannel.fromJson(Map<String, Object?> json) {
    return HubChannel(
      id: readInt(json, ['id']) ?? 0,
      communityId: readRequiredString(json, ['community_id', 'communityId']),
      name: readRequiredString(json, ['name']),
      description: readString(json, ['description']),
      channelType: readRequiredString(json, [
        'channel_type',
        'channelType',
      ], fallback: 'forum'),
      sortOrder: readInt(json, ['sort_order', 'sortOrder']) ?? 0,
      isActive: readBool(json, ['is_active', 'isActive'], fallback: true),
      hasChat: readBool(json, ['has_chat', 'hasChat'], fallback: true),
      hasVoice: readBool(json, ['has_voice', 'hasVoice']),
      hasVideo: readBool(json, ['has_video', 'hasVideo']),
      isBroadcast: readBool(json, ['is_broadcast', 'isBroadcast']),
      createdAt: readDateTime(json, ['created_at', 'createdAt']),
    );
  }

  /// Numeric channel ID.
  final int id;

  /// Public UUID of the community.
  final String communityId;

  /// Channel name.
  final String name;

  /// Optional channel description.
  final String? description;

  /// Channel type (`forum`, `chat`, `voice`, etc.).
  final String channelType;

  /// Display sort order.
  final int sortOrder;

  /// Whether the channel is active.
  final bool isActive;

  /// Whether text chat is enabled.
  final bool hasChat;

  /// Whether voice is enabled.
  final bool hasVoice;

  /// Whether video is enabled.
  final bool hasVideo;

  /// Whether this is a broadcast channel.
  final bool isBroadcast;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Serializes this [HubChannel] to a JSON map for offline caching.
  Map<String, Object?> toJson() => {
    'id': id,
    'community_id': communityId,
    'name': name,
    'description': description,
    'channel_type': channelType,
    'sort_order': sortOrder,
    'is_active': isActive,
    'has_chat': hasChat,
    'has_voice': hasVoice,
    'has_video': hasVideo,
    'is_broadcast': isBroadcast,
    'created_at': createdAt?.toIso8601String(),
  };
}

/// Role-based permission override on a [HubChannel].
class ChannelPermissionOverride {
  /// Creates a [ChannelPermissionOverride].
  const ChannelPermissionOverride({
    required this.id,
    required this.hubChannelId,
    required this.communityRoleId,
    this.roleName,
    this.roleDisplayName,
    this.grantScopes = const [],
    this.denyScopes = const [],
    this.scope = 'permanent',
    this.createdAt,
  });

  /// Parses a [ChannelPermissionOverride] from a JSON map.
  factory ChannelPermissionOverride.fromJson(Map<String, Object?> json) {
    return ChannelPermissionOverride(
      id: readInt(json, ['id']) ?? 0,
      hubChannelId: readInt(json, ['hub_channel_id', 'hubChannelId']) ?? 0,
      communityRoleId:
          readInt(json, ['community_role_id', 'communityRoleId']) ?? 0,
      roleName: readString(json, ['role_name', 'roleName']),
      roleDisplayName: readString(json, [
        'role_display_name',
        'roleDisplayName',
      ]),
      grantScopes: readStringList(json, ['grant_scopes', 'grantScopes']),
      denyScopes: readStringList(json, ['deny_scopes', 'denyScopes']),
      scope: readRequiredString(json, ['scope'], fallback: 'permanent'),
      createdAt: readDateTime(json, ['created_at', 'createdAt']),
    );
  }

  /// Override record ID.
  final int id;

  /// Target hub channel ID.
  final int hubChannelId;

  /// Target community role ID.
  final int communityRoleId;

  /// Role machine name (e.g., `member`, `moderator`).
  final String? roleName;

  /// Role display name.
  final String? roleDisplayName;

  /// Scopes explicitly granted by this override.
  final List<String> grantScopes;

  /// Scopes explicitly denied by this override.
  final List<String> denyScopes;

  /// Override persistence scope (`permanent`, `temporary`, `both`).
  final String scope;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// True when this override denies the `member` role from viewing or chatting.
  bool get deniesMemberView {
    if (roleName?.toLowerCase() != 'member') {
      return false;
    }
    return denyScopes.contains('channels:view') ||
        denyScopes.contains('channels:send_chat');
  }

  /// Serializes this [ChannelPermissionOverride] to a JSON map.
  Map<String, Object?> toJson() => {
    'id': id,
    'hub_channel_id': hubChannelId,
    'community_role_id': communityRoleId,
    'role_name': roleName,
    'role_display_name': roleDisplayName,
    'grant_scopes': grantScopes,
    'deny_scopes': denyScopes,
    'scope': scope,
    'created_at': createdAt?.toIso8601String(),
  };
}

/// A [HubChannel] paired with its permission overrides and staff-only status.
class StaffChannelEntry {
  /// Creates a [StaffChannelEntry].
  const StaffChannelEntry({
    required this.channel,
    this.overrides = const [],
    this.isPrivateToStaff = false,
  });

  /// Parses a [StaffChannelEntry] from a JSON map.
  factory StaffChannelEntry.fromJson(Map<String, Object?> json) {
    final channelMap = asJsonMap(json['channel']) ?? json;
    final overrideMaps = asJsonMapList(json['overrides']);
    return StaffChannelEntry(
      channel: HubChannel.fromJson(channelMap),
      overrides: overrideMaps.map(ChannelPermissionOverride.fromJson).toList(),
      isPrivateToStaff: readBool(json, [
        'isPrivateToStaff',
        'is_private_to_staff',
      ]),
    );
  }

  /// Underlying hub channel.
  final HubChannel channel;

  /// Permission overrides configured on [channel].
  final List<ChannelPermissionOverride> overrides;

  /// True if `member` is denied view/chat access on this channel.
  final bool isPrivateToStaff;

  /// Serializes this [StaffChannelEntry] to a JSON map for offline caching.
  Map<String, Object?> toJson() => {
    'channel': channel.toJson(),
    'overrides': overrides.map((o) => o.toJson()).toList(),
    'isPrivateToStaff': isPrivateToStaff,
  };
}

/// Role definition in a community's RBAC hierarchy.
class CommunityRole {
  /// Creates a [CommunityRole].
  const CommunityRole({
    required this.id,
    required this.communityId,
    required this.name,
    required this.displayName,
    this.description,
    this.isSystem = false,
    this.roleKind = 0,
    this.priority = 0,
    this.scopes = const [],
    this.scopesEditable = false,
    this.deletable = false,
  });

  /// Parses a [CommunityRole] from a JSON map.
  factory CommunityRole.fromJson(Map<String, Object?> json) {
    final name = readRequiredString(json, ['name']);
    return CommunityRole(
      id: readInt(json, ['id']) ?? 0,
      communityId: readRequiredString(json, ['community_id', 'communityId']),
      name: name,
      displayName: readRequiredString(json, [
        'display_name',
        'displayName',
        'name',
      ], fallback: name),
      description: readString(json, ['description']),
      isSystem: readBool(json, ['is_system', 'isSystem']),
      roleKind: readInt(json, ['role_kind', 'roleKind']) ?? 0,
      priority: readInt(json, ['priority']) ?? 0,
      scopes: readStringList(json, ['scopes']),
      scopesEditable: readBool(json, ['scopes_editable', 'scopesEditable']),
      deletable: readBool(json, ['deletable']),
    );
  }

  /// Numeric role ID.
  final int id;

  /// Public UUID of the community.
  final String communityId;

  /// Machine role name (e.g., `admin`, `moderator`, `member`).
  final String name;

  /// Human-readable display name.
  final String displayName;

  /// Optional role description.
  final String? description;

  /// Whether this is a built-in system role.
  final bool isSystem;

  /// Numeric role kind classification.
  final int roleKind;

  /// Role priority (higher = stronger authority).
  final int priority;

  /// Effective scopes granted to this role.
  final List<String> scopes;

  /// Whether scopes on this role can be edited.
  final bool scopesEditable;

  /// Whether this role can be deleted.
  final bool deletable;
}

/// Reply on a staff forum thread.
class StaffThreadReply {
  /// Creates a [StaffThreadReply].
  const StaffThreadReply({
    required this.id,
    this.authorHubUserId,
    this.authorPlatform,
    this.authorUsername,
    this.authorAvatarUrl,
    required this.content,
    this.createdAt,
  });

  /// Parses a [StaffThreadReply] from a JSON map.
  factory StaffThreadReply.fromJson(Map<String, Object?> json) {
    return StaffThreadReply(
      id: readInt(json, ['id']) ?? 0,
      authorHubUserId: readInt(json, ['author_hub_user_id', 'authorHubUserId']),
      authorPlatform: readString(json, ['author_platform', 'authorPlatform']),
      authorUsername: readString(json, ['author_username', 'authorUsername']),
      authorAvatarUrl: readString(json, [
        'author_avatar_url',
        'authorAvatarUrl',
      ]),
      content: readRequiredString(json, ['content']),
      createdAt: readDateTime(json, ['created_at', 'createdAt']),
    );
  }

  /// Numeric reply ID.
  final int id;

  /// Hub user ID of the reply author.
  final int? authorHubUserId;

  /// Platform of the reply author.
  final String? authorPlatform;

  /// Username of the reply author.
  final String? authorUsername;

  /// Avatar URL of the reply author.
  final String? authorAvatarUrl;

  /// Reply body content.
  final String content;

  /// Creation timestamp.
  final DateTime? createdAt;
}

/// Staff forum thread post with optional replies.
class StaffThreadPost {
  /// Creates a [StaffThreadPost].
  const StaffThreadPost({
    required this.id,
    required this.hubChannelId,
    required this.title,
    required this.body,
    this.tags = const [],
    this.authorHubUserId,
    this.authorPlatform,
    this.authorUsername,
    this.authorAvatarUrl,
    this.isPinned = false,
    this.isLocked = false,
    this.replyCount = 0,
    this.lastReplyAt,
    this.createdAt,
    this.replies = const [],
  });

  /// Parses a [StaffThreadPost] from a JSON map.
  factory StaffThreadPost.fromJson(Map<String, Object?> json) {
    final replyMaps = asJsonMapList(json['replies']);
    return StaffThreadPost(
      id: readInt(json, ['id']) ?? 0,
      hubChannelId: readInt(json, ['hub_channel_id', 'hubChannelId']) ?? 0,
      title: readRequiredString(json, ['title']),
      body: readRequiredString(json, ['body']),
      tags: readStringList(json, ['tags']),
      authorHubUserId: readInt(json, ['author_hub_user_id', 'authorHubUserId']),
      authorPlatform: readString(json, ['author_platform', 'authorPlatform']),
      authorUsername: readString(json, ['author_username', 'authorUsername']),
      authorAvatarUrl: readString(json, [
        'author_avatar_url',
        'authorAvatarUrl',
      ]),
      isPinned: readBool(json, ['is_pinned', 'isPinned']),
      isLocked: readBool(json, ['is_locked', 'isLocked']),
      replyCount: readInt(json, ['reply_count', 'replyCount']) ?? 0,
      lastReplyAt: readDateTime(json, ['last_reply_at', 'lastReplyAt']),
      createdAt: readDateTime(json, ['created_at', 'createdAt']),
      replies: replyMaps.map(StaffThreadReply.fromJson).toList(),
    );
  }

  /// Numeric post ID.
  final int id;

  /// Parent hub channel ID.
  final int hubChannelId;

  /// Thread title.
  final String title;

  /// Thread body text.
  final String body;

  /// Optional topic tags.
  final List<String> tags;

  /// Hub user ID of the post author.
  final int? authorHubUserId;

  /// Platform of the post author.
  final String? authorPlatform;

  /// Username of the post author.
  final String? authorUsername;

  /// Avatar URL of the post author.
  final String? authorAvatarUrl;

  /// Whether the thread is pinned.
  final bool isPinned;

  /// Whether the thread is locked for new replies.
  final bool isLocked;

  /// Total number of replies.
  final int replyCount;

  /// Timestamp of the latest reply.
  final DateTime? lastReplyAt;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Loaded replies (populated on thread detail fetch).
  final List<StaffThreadReply> replies;
}
