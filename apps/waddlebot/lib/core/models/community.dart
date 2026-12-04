import 'json_helpers.dart';

/// Summary of a Waddles community returned by the platform communities endpoint.
class CommunitySummary {
  /// Creates a [CommunitySummary].
  const CommunitySummary({
    required this.id,
    required this.publicId,
    required this.name,
    required this.displayName,
    this.description,
    this.platform,
    this.memberCount = 0,
    this.isActive = true,
    this.isPublic = false,
    this.communityType,
  });

  /// Parses a [CommunitySummary] from a JSON map.
  factory CommunitySummary.fromJson(Map<String, Object?> json) {
    final rawId = readRequiredString(json, ['id', 'publicId', 'public_id']);
    final publicId = readRequiredString(json, [
      'publicId',
      'public_id',
      'id',
    ], fallback: rawId);
    final name = readRequiredString(json, ['name']);
    final displayName = readRequiredString(json, [
      'displayName',
      'display_name',
      'name',
    ], fallback: name);
    return CommunitySummary(
      id: rawId,
      publicId: publicId,
      name: name,
      displayName: displayName,
      description: readString(json, ['description']),
      platform: readString(json, [
        'primaryPlatform',
        'primary_platform',
        'platform',
      ]),
      memberCount: readInt(json, ['memberCount', 'member_count']) ?? 0,
      isActive: readBool(json, ['isActive', 'is_active'], fallback: true),
      isPublic: readBool(json, ['isPublic', 'is_public']),
      communityType: readString(json, ['communityType', 'community_type']),
    );
  }

  /// Primary identifier (UUID string in v1 API).
  final String id;

  /// Public UUID used across boundaries.
  final String publicId;

  /// Internal slug/name of the community.
  final String name;

  /// Human-readable display name.
  final String displayName;

  /// Optional community description.
  final String? description;

  /// Primary platform (e.g., `twitch`, `discord`, `youtube`).
  final String? platform;

  /// Total active member count.
  final int memberCount;

  /// Whether the community is currently active.
  final bool isActive;

  /// Whether the community is publicly listed.
  final bool isPublic;

  /// Optional community classification (`streamer`, `general`, `corporate`).
  final String? communityType;

  /// True when this community is streamer-focused rather than general/corporate.
  bool get isStreamerFocused {
    final type = communityType?.toLowerCase();
    if (type == 'streamer') {
      return true;
    }
    if (type != null && type.isNotEmpty) {
      return false;
    }
    final plat = platform?.toLowerCase();
    return plat == 'twitch' || plat == 'youtube' || plat == 'kick';
  }

  /// Serializes this [CommunitySummary] to a JSON map for offline caching.
  Map<String, Object?> toJson() => {
    'id': id,
    'publicId': publicId,
    'name': name,
    'displayName': displayName,
    'description': description,
    'primaryPlatform': platform,
    'memberCount': memberCount,
    'isActive': isActive,
    'isPublic': isPublic,
    'communityType': communityType,
  };
}

/// Aggregate count of connected servers for a single platform in a community.
class ConnectedPlatform {
  /// Creates a [ConnectedPlatform].
  const ConnectedPlatform({
    required this.platform,
    required this.serverCount,
    required this.isActive,
  });

  /// Parses a [ConnectedPlatform] from a JSON map.
  factory ConnectedPlatform.fromJson(Map<String, Object?> json) {
    return ConnectedPlatform(
      platform: readRequiredString(json, ['platform']),
      serverCount: readInt(json, ['serverCount', 'server_count']) ?? 0,
      isActive: readBool(json, ['isActive', 'is_active']),
    );
  }

  /// Platform identifier (e.g., `twitch`, `discord`, `youtube`).
  final String platform;

  /// Number of connected servers/channels on this platform.
  final int serverCount;

  /// Whether at least one connection on this platform is active.
  final bool isActive;

  /// Serializes this [ConnectedPlatform] to a JSON map.
  Map<String, Object?> toJson() => {
    'platform': platform,
    'serverCount': serverCount,
    'isActive': isActive,
  };
}

/// Editable community configuration returned by the admin settings endpoint.
class CommunitySettings {
  /// Creates a [CommunitySettings].
  const CommunitySettings({
    required this.name,
    required this.displayName,
    this.description,
    this.platform,
    this.isPublic = false,
    this.joinMode = 'open',
    this.channelCreationPolicy = 'admin_only',
    this.config = const {},
  });

  /// Parses [CommunitySettings] from a JSON map.
  factory CommunitySettings.fromJson(Map<String, Object?> json) {
    final name = readRequiredString(json, ['name']);
    return CommunitySettings(
      name: name,
      displayName: readRequiredString(json, [
        'displayName',
        'display_name',
        'name',
      ], fallback: name),
      description: readString(json, ['description']),
      platform: readString(json, ['platform', 'primaryPlatform']),
      isPublic: readBool(json, ['isPublic', 'is_public']),
      joinMode: readRequiredString(json, [
        'joinMode',
        'join_mode',
      ], fallback: 'open'),
      channelCreationPolicy: readRequiredString(json, [
        'channelCreationPolicy',
        'channel_creation_policy',
      ], fallback: 'admin_only'),
      config: asJsonMap(json['config']) ?? const {},
    );
  }

  /// Internal slug/name of the community.
  final String name;

  /// Human-readable display name.
  final String displayName;

  /// Optional community description.
  final String? description;

  /// Primary platform name.
  final String? platform;

  /// Whether the community is publicly discoverable.
  final bool isPublic;

  /// Join mode (`open`, `approval`, `invite_only`).
  final String joinMode;

  /// Policy controlling who may create hub channels.
  final String channelCreationPolicy;

  /// Raw community config dictionary.
  final Map<String, Object?> config;
}

/// Live streaming session status for a community.
class StreamStatus {
  /// Creates a [StreamStatus].
  const StreamStatus({
    required this.isStreaming,
    this.startedAt,
    this.transcodeApplied = false,
    this.destinationsEnabled = 0,
  });

  /// Parses [StreamStatus] from a JSON map.
  factory StreamStatus.fromJson(Map<String, Object?> json) {
    return StreamStatus(
      isStreaming: readBool(json, ['is_streaming', 'isStreaming']),
      startedAt: readDateTime(json, ['started_at', 'startedAt']),
      transcodeApplied: readBool(json, [
        'transcode_applied',
        'transcodeApplied',
      ]),
      destinationsEnabled:
          readInt(json, ['destinations_enabled', 'destinationsEnabled']) ?? 0,
    );
  }

  /// Whether the community is currently live-streaming.
  final bool isStreaming;

  /// Timestamp when the current stream session started, if live.
  final DateTime? startedAt;

  /// Whether server-side transcoding is active for this stream.
  final bool transcodeApplied;

  /// Count of enabled restream destinations.
  final int destinationsEnabled;
}

/// Configured RTMP restream destination for a community.
class StreamDestination {
  /// Creates a [StreamDestination].
  const StreamDestination({
    required this.id,
    required this.platform,
    required this.rtmpUrl,
    this.maxResolution = '1080p',
    this.videoCodec = 'h264',
    this.enabled = true,
    this.forceCut = false,
    this.createdAt,
  });

  /// Parses a [StreamDestination] from a JSON map.
  factory StreamDestination.fromJson(Map<String, Object?> json) {
    return StreamDestination(
      id: readRequiredString(json, ['id', 'public_id', 'publicId']),
      platform: readRequiredString(json, ['platform']),
      rtmpUrl: readRequiredString(json, ['rtmp_url', 'rtmpUrl', 'display_url']),
      maxResolution: readRequiredString(json, [
        'max_resolution',
        'maxResolution',
      ], fallback: '1080p'),
      videoCodec: readRequiredString(json, [
        'video_codec',
        'videoCodec',
      ], fallback: 'h264'),
      enabled: readBool(json, ['enabled'], fallback: true),
      forceCut: readBool(json, ['force_cut', 'forceCut']),
      createdAt: readDateTime(json, ['created_at', 'createdAt']),
    );
  }

  /// Public identifier of the restream destination.
  final String id;

  /// Target streaming platform (`twitch`, `youtube`, `kick`, etc.).
  final String platform;

  /// Redacted RTMP destination URL (`scheme://host`).
  final String rtmpUrl;

  /// Maximum output resolution.
  final String maxResolution;

  /// Video codec configured for the destination.
  final String videoCodec;

  /// Whether the destination is enabled.
  final bool enabled;

  /// Whether the emergency force-cut kill switch is engaged.
  final bool forceCut;

  /// Creation timestamp.
  final DateTime? createdAt;
}

/// Real-time bot interaction event shown in the live activity feed.
class LiveBotEvent {
  /// Creates a [LiveBotEvent].
  const LiveBotEvent({
    required this.id,
    required this.communityId,
    required this.platform,
    this.actor,
    this.messageIn,
    this.replyOut,
    this.occurredAt,
  });

  /// Parses a [LiveBotEvent] from a JSON map.
  factory LiveBotEvent.fromJson(Map<String, Object?> json) {
    return LiveBotEvent(
      id: readInt(json, ['id']) ?? 0,
      communityId: readRequiredString(json, ['community_id', 'communityId']),
      platform: readRequiredString(json, ['platform']),
      actor: readString(json, ['actor']),
      messageIn: readString(json, ['message_in', 'messageIn']),
      replyOut: readString(json, ['reply_out', 'replyOut']),
      occurredAt: readDateTime(json, ['occurred_at', 'occurredAt']),
    );
  }

  /// Numeric event identifier.
  final int id;

  /// Public UUID of the community.
  final String communityId;

  /// Source platform where the bot interaction occurred.
  final String platform;

  /// Triggering user handle or actor label.
  final String? actor;

  /// Incoming command or message that triggered the bot.
  final String? messageIn;

  /// Bot response text, if any.
  final String? replyOut;

  /// Timestamp when the interaction occurred.
  final DateTime? occurredAt;
}
