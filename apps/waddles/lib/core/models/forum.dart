/// An interactive channel returned by `GET /api/v1/community/<id>/interact/channels`.
class InteractChannel {
  /// Creates an [InteractChannel].
  const InteractChannel({
    required this.id,
    required this.name,
    required this.channelType,
    this.description,
    this.postCount = 0,
  });

  /// Parses an [InteractChannel] from a JSON map.
  factory InteractChannel.fromJson(Map<String, Object?> json) {
    return InteractChannel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?) ?? '',
      channelType:
          (json['channel_type'] as String?) ??
          (json['channelType'] as String?) ??
          'forum',
      description: json['description'] as String?,
      postCount:
          (json['post_count'] as num?)?.toInt() ??
          (json['postCount'] as num?)?.toInt() ??
          0,
    );
  }

  /// Numeric channel ID.
  final int id;

  /// Channel name.
  final String name;

  /// Channel type (`forum`, `chat`, `voice`, etc.).
  final String channelType;

  /// Optional description.
  final String? description;

  /// Number of posts in this channel.
  final int postCount;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InteractChannel &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          channelType == other.channelType &&
          description == other.description &&
          postCount == other.postCount;

  @override
  int get hashCode =>
      Object.hash(id, name, channelType, description, postCount);
}

/// A reply on a [ForumPost].
class ForumReply {
  /// Creates a [ForumReply].
  const ForumReply({
    required this.id,
    required this.postId,
    required this.body,
    this.authorUsername,
    this.createdAt,
  });

  /// Parses a [ForumReply] from a JSON map.
  factory ForumReply.fromJson(Map<String, Object?> json) {
    return ForumReply(
      id: (json['id'] as num?)?.toInt() ?? 0,
      postId:
          (json['post_id'] as num?)?.toInt() ??
          (json['postId'] as num?)?.toInt() ??
          0,
      body: (json['body'] as String?) ?? (json['content'] as String?) ?? '',
      authorUsername:
          (json['author_username'] as String?) ??
          (json['authorUsername'] as String?),
      createdAt: DateTime.tryParse(
        (json['created_at'] as String?) ?? (json['createdAt'] as String?) ?? '',
      ),
    );
  }

  /// Reply numeric ID.
  final int id;

  /// Parent post ID.
  final int postId;

  /// Reply text body.
  final String body;

  /// Author username.
  final String? authorUsername;

  /// Creation timestamp.
  final DateTime? createdAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ForumReply &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          postId == other.postId &&
          body == other.body &&
          authorUsername == other.authorUsername &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(id, postId, body, authorUsername, createdAt);
}

/// A forum thread/post in a community forum channel.
class ForumPost {
  /// Creates a [ForumPost].
  const ForumPost({
    required this.id,
    required this.channelId,
    required this.title,
    required this.body,
    this.authorUsername,
    this.replyCount = 0,
    this.isPinned = false,
    this.isLocked = false,
    this.createdAt,
    this.replies = const <ForumReply>[],
  });

  /// Parses a [ForumPost] from a JSON map.
  factory ForumPost.fromJson(Map<String, Object?> json) {
    final rawReplies = json['replies'] as List<Object?>? ?? const [];
    return ForumPost(
      id: (json['id'] as num?)?.toInt() ?? 0,
      channelId:
          (json['channel_id'] as num?)?.toInt() ??
          (json['channelId'] as num?)?.toInt() ??
          0,
      title: (json['title'] as String?) ?? '',
      body: (json['body'] as String?) ?? (json['content'] as String?) ?? '',
      authorUsername:
          (json['author_username'] as String?) ??
          (json['authorUsername'] as String?),
      replyCount:
          (json['reply_count'] as num?)?.toInt() ??
          (json['replyCount'] as num?)?.toInt() ??
          rawReplies.length,
      isPinned:
          (json['is_pinned'] as bool?) ?? (json['isPinned'] as bool?) ?? false,
      isLocked:
          (json['is_locked'] as bool?) ?? (json['isLocked'] as bool?) ?? false,
      createdAt: DateTime.tryParse(
        (json['created_at'] as String?) ?? (json['createdAt'] as String?) ?? '',
      ),
      replies: rawReplies
          .whereType<Map<Object?, Object?>>()
          .map(
            (e) =>
                ForumReply.fromJson(e.map((k, v) => MapEntry(k.toString(), v))),
          )
          .toList(),
    );
  }

  /// Post numeric ID.
  final int id;

  /// Parent channel ID.
  final int channelId;

  /// Thread title.
  final String title;

  /// Post body text.
  final String body;

  /// Author username.
  final String? authorUsername;

  /// Reply count.
  final int replyCount;

  /// Whether the post is pinned.
  final bool isPinned;

  /// Whether the post is locked.
  final bool isLocked;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Loaded replies (populated on post detail fetch).
  final List<ForumReply> replies;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ForumPost &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          channelId == other.channelId &&
          title == other.title &&
          body == other.body &&
          authorUsername == other.authorUsername &&
          replyCount == other.replyCount &&
          isPinned == other.isPinned &&
          isLocked == other.isLocked &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(
    id,
    channelId,
    title,
    body,
    authorUsername,
    replyCount,
    isPinned,
    isLocked,
    createdAt,
  );
}
