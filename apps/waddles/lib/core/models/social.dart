/// A live stream in a community returned by `GET /api/v1/communities/<id>/streams`.
class LiveStream {
  /// Creates a [LiveStream].
  const LiveStream({
    required this.entityId,
    required this.platform,
    required this.title,
    required this.game,
    required this.thumbnailUrl,
    required this.viewerCount,
    required this.isLive,
    this.channelName,
    this.liveSince,
  });

  /// Parses a [LiveStream] from a JSON map.
  factory LiveStream.fromJson(Map<String, Object?> json) {
    return LiveStream(
      entityId: (json['entityId'] as String?) ?? '',
      platform: (json['platform'] as String?) ?? 'twitch',
      channelName: json['channelName'] as String?,
      title: (json['title'] as String?) ?? '',
      game: (json['game'] as String?) ?? '',
      thumbnailUrl: (json['thumbnailUrl'] as String?) ?? '',
      viewerCount: (json['viewerCount'] as num?)?.toInt() ?? 0,
      isLive: (json['isLive'] as bool?) ?? false,
      liveSince: DateTime.tryParse((json['liveSince'] as String?) ?? ''),
    );
  }

  /// Stream entity ID.
  final String entityId;

  /// Streaming platform (e.g. `twitch`, `youtube`, `kick`).
  final String platform;

  /// Streamer channel name.
  final String? channelName;

  /// Stream title.
  final String title;

  /// Game or category.
  final String game;

  /// Thumbnail URL.
  final String thumbnailUrl;

  /// Current viewer count.
  final int viewerCount;

  /// Whether the stream is currently live.
  final bool isLive;

  /// Start timestamp.
  final DateTime? liveSince;
}

/// Caller's reputation summary returned by `GET /api/v1/community/<id>/reputation/me`.
class ReputationSummary {
  /// Creates a [ReputationSummary].
  const ReputationSummary({
    required this.communityScore,
    required this.tenantScore,
    this.rank,
    this.level,
  });

  /// Parses a [ReputationSummary] from a JSON map.
  factory ReputationSummary.fromJson(Map<String, Object?> json) {
    return ReputationSummary(
      communityScore:
          (json['community_score'] as num?)?.toInt() ??
          (json['communityScore'] as num?)?.toInt() ??
          (json['score'] as num?)?.toInt() ??
          0,
      tenantScore:
          (json['tenant_score'] as num?)?.toInt() ??
          (json['tenantScore'] as num?)?.toInt() ??
          0,
      rank: (json['rank'] as num?)?.toInt(),
      level: json['level']?.toString(),
    );
  }

  /// Score within the selected community.
  final int communityScore;

  /// Global/tenant-wide score.
  final int tenantScore;

  /// Optional community rank.
  final int? rank;

  /// Optional level/tier label.
  final String? level;
}

/// A single row in a community leaderboard.
class LeaderboardEntry {
  /// Creates a [LeaderboardEntry].
  const LeaderboardEntry({
    required this.rank,
    required this.value,
    this.userId,
    this.username,
    this.avatarUrl,
    this.valueFormatted,
  });

  /// Parses a [LeaderboardEntry] from a JSON map.
  factory LeaderboardEntry.fromJson(Map<String, Object?> json) {
    return LeaderboardEntry(
      rank: (json['rank'] as num?)?.toInt() ?? 0,
      userId:
          (json['user_id'] as num?)?.toInt() ??
          (json['userId'] as num?)?.toInt(),
      username:
          (json['username'] as String?) ??
          (json['display_name'] as String?) ??
          (json['name'] as String?),
      avatarUrl: json['avatar_url'] as String?,
      value:
          (json['value'] as num?)?.toInt() ??
          (json['score'] as num?)?.toInt() ??
          0,
      valueFormatted: json['value_formatted'] as String?,
    );
  }

  /// 1-based rank.
  final int rank;

  /// User numeric ID, if present.
  final int? userId;

  /// Username or display name.
  final String? username;

  /// Avatar URL.
  final String? avatarUrl;

  /// Raw numeric score/count.
  final int value;

  /// Formatted score/count string, if provided by server.
  final String? valueFormatted;
}
