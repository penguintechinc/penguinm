import 'json_helpers.dart';

/// FICO-style reputation score (300–850) with tier metadata.
class ReputationScore {
  /// Creates a [ReputationScore].
  const ReputationScore({
    required this.score,
    required this.label,
    required this.shortLabel,
    required this.tierMin,
    required this.tierMax,
    this.systemMin = 300,
    this.systemMax = 850,
  });

  /// Computes a [ReputationScore] with FICO 300–850 tier bounds from [rawScore].
  factory ReputationScore.fromScore(int rawScore) {
    final score = rawScore.clamp(300, 850);
    if (score >= 800) {
      return ReputationScore(
        score: score,
        label: 'Exceptional',
        shortLabel: 'Exceptional',
        tierMin: 800,
        tierMax: 850,
      );
    }
    if (score >= 740) {
      return ReputationScore(
        score: score,
        label: 'Very Good',
        shortLabel: 'Very Good',
        tierMin: 740,
        tierMax: 799,
      );
    }
    if (score >= 670) {
      return ReputationScore(
        score: score,
        label: 'Good',
        shortLabel: 'Good',
        tierMin: 670,
        tierMax: 739,
      );
    }
    if (score >= 580) {
      return ReputationScore(
        score: score,
        label: 'Fair',
        shortLabel: 'Fair',
        tierMin: 580,
        tierMax: 669,
      );
    }
    return ReputationScore(
      score: score,
      label: 'Poor',
      shortLabel: 'Poor',
      tierMin: 300,
      tierMax: 579,
    );
  }

  /// Parses a [ReputationScore] from a JSON map.
  factory ReputationScore.fromJson(Map<String, Object?> json) {
    final score = readInt(json, ['score']) ?? 650;
    final derived = ReputationScore.fromScore(score);
    return ReputationScore(
      score: score,
      label: readRequiredString(json, ['label'], fallback: derived.label),
      shortLabel: readRequiredString(json, [
        'shortLabel',
        'short_label',
      ], fallback: derived.shortLabel),
      tierMin: readInt(json, ['tierMin', 'tier_min']) ?? derived.tierMin,
      tierMax: readInt(json, ['tierMax', 'tier_max']) ?? derived.tierMax,
      systemMin: readInt(json, ['systemMin', 'system_min']) ?? 300,
      systemMax: readInt(json, ['systemMax', 'system_max']) ?? 850,
    );
  }

  /// Numeric reputation score (300–850).
  final int score;

  /// Full tier label (e.g., `Very Good`).
  final String label;

  /// Compact tier label.
  final String shortLabel;

  /// Lower bound of this tier.
  final int tierMin;

  /// Upper bound of this tier.
  final int tierMax;

  /// System-wide minimum score (300).
  final int systemMin;

  /// System-wide maximum score (850).
  final int systemMax;
}

/// Community member record returned by the admin members endpoint.
class CommunityMember {
  /// Creates a [CommunityMember].
  const CommunityMember({
    required this.id,
    this.userId,
    this.username,
    this.email,
    this.avatarUrl,
    this.role,
    required this.reputation,
    this.joinedAt,
  });

  /// Parses a [CommunityMember] from a JSON map.
  factory CommunityMember.fromJson(Map<String, Object?> json) {
    final repMap = asJsonMap(json['reputation']);
    final reputation = repMap != null
        ? ReputationScore.fromJson(repMap)
        : ReputationScore.fromScore(650);
    return CommunityMember(
      id: readInt(json, ['id']) ?? 0,
      userId: readString(json, ['userId', 'user_id']),
      username: readString(json, ['username']),
      email: readString(json, ['email']),
      avatarUrl: readString(json, ['avatarUrl', 'avatar_url']),
      role: readString(json, ['role']),
      reputation: reputation,
      joinedAt: readDateTime(json, ['joinedAt', 'joined_at']),
    );
  }

  /// Numeric hub user/member ID.
  final int id;

  /// Public UUID of the user, if available.
  final String? userId;

  /// Display username.
  final String? username;

  /// Email address (when permitted by admin view).
  final String? email;

  /// Avatar URL.
  final String? avatarUrl;

  /// Assigned community role name.
  final String? role;

  /// Current FICO-style reputation score.
  final ReputationScore reputation;

  /// Timestamp when the user joined the community.
  final DateTime? joinedAt;
}

/// Pagination metadata for member queries.
class MemberPagination {
  /// Creates a [MemberPagination].
  const MemberPagination({
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
  });

  /// Parses a [MemberPagination] from a JSON map.
  factory MemberPagination.fromJson(Map<String, Object?> json) {
    return MemberPagination(
      page: readInt(json, ['page']) ?? 1,
      limit: readInt(json, ['limit']) ?? 25,
      total: readInt(json, ['total']) ?? 0,
      totalPages: readInt(json, ['totalPages', 'total_pages']) ?? 1,
    );
  }

  /// Current 1-based page number.
  final int page;

  /// Page size limit.
  final int limit;

  /// Total matching members.
  final int total;

  /// Total available pages.
  final int totalPages;
}

/// Paginated list of community members.
class MemberPage {
  /// Creates a [MemberPage].
  const MemberPage({required this.members, required this.pagination});

  /// Parses a [MemberPage] from a JSON map.
  factory MemberPage.fromJson(Map<String, Object?> json) {
    final rawMembers = asJsonMapList(json['members']);
    final paginationMap = asJsonMap(json['pagination']);
    return MemberPage(
      members: rawMembers.map(CommunityMember.fromJson).toList(),
      pagination: paginationMap != null
          ? MemberPagination.fromJson(paginationMap)
          : MemberPagination(
              page: 1,
              limit: rawMembers.length,
              total: rawMembers.length,
              totalPages: 1,
            ),
    );
  }

  /// Members on this page.
  final List<CommunityMember> members;

  /// Pagination metadata.
  final MemberPagination pagination;
}

/// Member whose reputation score has fallen below the community's at-risk threshold.
class AtRiskMember {
  /// Creates an [AtRiskMember].
  const AtRiskMember({
    this.userId,
    required this.displayName,
    required this.score,
    required this.tier,
    this.belowSoftBanFloor = false,
    this.belowHardBanFloor = false,
  });

  /// Parses an [AtRiskMember] from a JSON map.
  factory AtRiskMember.fromJson(Map<String, Object?> json) {
    return AtRiskMember(
      userId: readString(json, ['userId', 'user_id']),
      displayName: readRequiredString(json, ['displayName', 'display_name']),
      score: readInt(json, ['score']) ?? 300,
      tier: readRequiredString(json, ['tier'], fallback: 'Poor'),
      belowSoftBanFloor: readBool(json, [
        'belowSoftBanFloor',
        'below_soft_ban_floor',
      ]),
      belowHardBanFloor: readBool(json, [
        'belowHardBanFloor',
        'below_hard_ban_floor',
      ]),
    );
  }

  /// Public UUID of the member, if available.
  final String? userId;

  /// Display name for the moderation queue.
  final String displayName;

  /// Current reputation score.
  final int score;

  /// Reputation tier label.
  final String tier;

  /// Whether the score is below the community's soft-ban floor.
  final bool belowSoftBanFloor;

  /// Whether the score is below the community's hard-ban floor.
  final bool belowHardBanFloor;

  /// Serializes this [AtRiskMember] to a JSON map for offline caching.
  Map<String, Object?> toJson() => {
    'userId': userId,
    'displayName': displayName,
    'score': score,
    'tier': tier,
    'belowSoftBanFloor': belowSoftBanFloor,
    'belowHardBanFloor': belowHardBanFloor,
  };
}

/// Single entry in a community or member reputation ledger.
class ReputationHistoryEntry {
  /// Creates a [ReputationHistoryEntry].
  const ReputationHistoryEntry({
    required this.id,
    required this.userUuid,
    required this.delta,
    this.balanceAfter,
    required this.kind,
    this.reasonCode,
    required this.actorType,
    this.sourceEvent,
    this.occurredAt,
  });

  /// Parses a [ReputationHistoryEntry] from a JSON map.
  factory ReputationHistoryEntry.fromJson(Map<String, Object?> json) {
    return ReputationHistoryEntry(
      id: readInt(json, ['id']) ?? 0,
      userUuid: readRequiredString(json, ['userUuid', 'user_uuid']),
      delta: readInt(json, ['delta']) ?? 0,
      balanceAfter: readInt(json, ['balanceAfter', 'balance_after']),
      kind: readRequiredString(json, ['kind'], fallback: 'adjustment'),
      reasonCode: readInt(json, ['reasonCode', 'reason_code']),
      actorType: readRequiredString(json, [
        'actorType',
        'actor_type',
      ], fallback: 'system'),
      sourceEvent: readString(json, ['sourceEvent', 'source_event']),
      occurredAt: readDateTime(json, ['occurredAt', 'occurred_at']),
    );
  }

  /// Ledger row ID.
  final int id;

  /// Public UUID of the affected user.
  final String userUuid;

  /// Signed score change.
  final int delta;

  /// Resulting score after this entry, if recorded.
  final int? balanceAfter;

  /// Entry kind (e.g., `manual`, `decay`, `event`).
  final String kind;

  /// Numeric reason code, if any.
  final int? reasonCode;

  /// Category of actor that caused the change (`admin`, `bot`, `system`).
  final String actorType;

  /// Source event identifier, if any.
  final String? sourceEvent;

  /// Timestamp when the ledger entry occurred.
  final DateTime? occurredAt;
}

/// Active soft-ban record preventing a member from winning giveaways/events.
class SoftBanEntry {
  /// Creates a [SoftBanEntry].
  const SoftBanEntry({
    this.userId,
    required this.displayName,
    required this.reason,
    required this.setByType,
    this.setAt,
    this.expiresAt,
  });

  /// Parses a [SoftBanEntry] from a JSON map.
  factory SoftBanEntry.fromJson(Map<String, Object?> json) {
    return SoftBanEntry(
      userId: readString(json, ['userId', 'user_id']),
      displayName: readRequiredString(json, ['displayName', 'display_name']),
      reason: readRequiredString(json, ['reason']),
      setByType: readRequiredString(json, [
        'setByType',
        'set_by_type',
      ], fallback: 'admin'),
      setAt: readDateTime(json, ['setAt', 'set_at']),
      expiresAt: readDateTime(json, ['expiresAt', 'expires_at']),
    );
  }

  /// Public UUID of the soft-banned user.
  final String? userId;

  /// Display name of the soft-banned user.
  final String displayName;

  /// Reason recorded for the soft ban.
  final String reason;

  /// Actor type that applied the soft ban (`admin`, `auto`).
  final String setByType;

  /// Timestamp when the soft ban was applied.
  final DateTime? setAt;

  /// Expiration timestamp, or `null` if indefinite until cleared.
  final DateTime? expiresAt;

  /// Serializes this [SoftBanEntry] to a JSON map for offline caching.
  Map<String, Object?> toJson() => {
    'userId': userId,
    'displayName': displayName,
    'reason': reason,
    'setByType': setByType,
    'setAt': setAt?.toIso8601String(),
    'expiresAt': expiresAt?.toIso8601String(),
  };
}

/// Community reputation thresholds and auto-ban policy configuration.
class ReputationPolicyConfig {
  /// Creates a [ReputationPolicyConfig].
  const ReputationPolicyConfig({
    required this.softBanEnabled,
    required this.softBanFloor,
    required this.hardBanEnabled,
    required this.hardBanFloor,
    required this.atRiskThreshold,
    this.scoreMin = 300,
    this.scoreMax = 850,
    this.scoreDefault = 650,
    this.updatedAt,
  });

  /// Parses a [ReputationPolicyConfig] from a JSON map.
  factory ReputationPolicyConfig.fromJson(Map<String, Object?> json) {
    return ReputationPolicyConfig(
      softBanEnabled: readBool(json, ['softBanEnabled', 'soft_ban_enabled']),
      softBanFloor: readInt(json, ['softBanFloor', 'soft_ban_floor']) ?? 450,
      hardBanEnabled: readBool(json, ['hardBanEnabled', 'hard_ban_enabled']),
      hardBanFloor: readInt(json, ['hardBanFloor', 'hard_ban_floor']) ?? 350,
      atRiskThreshold:
          readInt(json, ['atRiskThreshold', 'at_risk_threshold']) ?? 580,
      scoreMin: readInt(json, ['scoreMin', 'score_min']) ?? 300,
      scoreMax: readInt(json, ['scoreMax', 'score_max']) ?? 850,
      scoreDefault: readInt(json, ['scoreDefault', 'score_default']) ?? 650,
      updatedAt: readDateTime(json, ['updatedAt', 'updated_at']),
    );
  }

  /// Whether automatic soft-banning below [softBanFloor] is enabled.
  final bool softBanEnabled;

  /// Score threshold below which members are soft-banned.
  final int softBanFloor;

  /// Whether automatic hard-banning below [hardBanFloor] is enabled.
  final bool hardBanEnabled;

  /// Score threshold below which members are hard-banned.
  final int hardBanFloor;

  /// Score threshold below which members appear in the at-risk queue.
  final int atRiskThreshold;

  /// System minimum score (300).
  final int scoreMin;

  /// System maximum score (850).
  final int scoreMax;

  /// Default starting score (650).
  final int scoreDefault;

  /// Timestamp of the last policy update.
  final DateTime? updatedAt;
}
