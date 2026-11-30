/// User profile returned by `GET /api/v1/user/profile`.
class UserProfile {
  /// Creates a [UserProfile].
  const UserProfile({
    required this.userId,
    required this.visibility,
    required this.showActivity,
    required this.showCommunities,
    this.username,
    this.displayName,
    this.avatarUrl,
    this.bannerUrl,
    this.bio,
    this.location,
    this.websiteUrl,
    this.memberSince,
  });

  /// Parses a [UserProfile] from a JSON map.
  factory UserProfile.fromJson(Map<String, Object?> json) {
    return UserProfile(
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      username: json['username'] as String?,
      displayName: json['displayName'] as String?,
      avatarUrl: json['avatarUrl'] as String?,
      bannerUrl: json['bannerUrl'] as String?,
      bio: json['bio'] as String?,
      location: json['location'] as String?,
      websiteUrl: json['websiteUrl'] as String?,
      visibility: (json['visibility'] as String?) ?? 'public',
      showActivity: (json['showActivity'] as bool?) ?? true,
      showCommunities: (json['showCommunities'] as bool?) ?? true,
      memberSince: DateTime.tryParse((json['memberSince'] as String?) ?? ''),
    );
  }

  /// Numeric user ID.
  final int userId;

  /// Handle / username.
  final String? username;

  /// Display name.
  final String? displayName;

  /// Avatar URL.
  final String? avatarUrl;

  /// Banner URL.
  final String? bannerUrl;

  /// Profile bio.
  final String? bio;

  /// Location string.
  final String? location;

  /// Website URL.
  final String? websiteUrl;

  /// Profile visibility (`public`, `private`, etc.).
  final String visibility;

  /// Whether activity is shown on profile.
  final bool showActivity;

  /// Whether communities are shown on profile.
  final bool showCommunities;

  /// Membership start date.
  final DateTime? memberSince;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserProfile &&
          runtimeType == other.runtimeType &&
          userId == other.userId &&
          username == other.username &&
          displayName == other.displayName &&
          avatarUrl == other.avatarUrl &&
          bannerUrl == other.bannerUrl &&
          bio == other.bio &&
          location == other.location &&
          websiteUrl == other.websiteUrl &&
          visibility == other.visibility &&
          showActivity == other.showActivity &&
          showCommunities == other.showCommunities &&
          memberSince == other.memberSince;

  @override
  int get hashCode => Object.hash(
    userId,
    username,
    displayName,
    avatarUrl,
    bannerUrl,
    bio,
    location,
    websiteUrl,
    visibility,
    showActivity,
    showCommunities,
    memberSince,
  );
}
