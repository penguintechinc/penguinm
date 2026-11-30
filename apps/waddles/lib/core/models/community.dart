/// A Waddles community returned by `/api/v1/platform/communities`.
class Community {
  /// Creates a [Community] value object.
  const Community({
    required this.id,
    required this.publicId,
    required this.name,
    required this.displayName,
    required this.memberCount,
    required this.isActive,
    required this.isPublic,
    required this.communityType,
    this.createdAt,
  });

  /// Parses a [Community] from a JSON map.
  factory Community.fromJson(Map<String, Object?> json) {
    return Community(
      id: (json['id'] as String?) ?? '',
      publicId: (json['publicId'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      displayName: (json['displayName'] as String?) ?? '',
      memberCount: (json['memberCount'] as num?)?.toInt() ?? 0,
      isActive: (json['isActive'] as bool?) ?? true,
      isPublic: (json['isPublic'] as bool?) ?? false,
      communityType: (json['communityType'] as String?) ?? 'community',
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? ''),
    );
  }

  /// Internal identifier.
  final String id;

  /// Public UUID used across API boundaries.
  final String publicId;

  /// Slug/handle of the community.
  final String name;

  /// Human-readable community title.
  final String displayName;

  /// Number of members in the community.
  final int memberCount;

  /// Whether the community is active.
  final bool isActive;

  /// Whether the community is publicly listed.
  final bool isPublic;

  /// Community classification (e.g. `streaming`, `gaming`, `general`).
  final String communityType;

  /// Creation timestamp, if provided.
  final DateTime? createdAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Community &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          publicId == other.publicId &&
          name == other.name &&
          displayName == other.displayName &&
          memberCount == other.memberCount &&
          isActive == other.isActive &&
          isPublic == other.isPublic &&
          communityType == other.communityType &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(
    id,
    publicId,
    name,
    displayName,
    memberCount,
    isActive,
    isPublic,
    communityType,
    createdAt,
  );
}
