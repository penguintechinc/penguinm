/// A chat channel summary returned by `GET /api/v1/community/<id>/chat/channels`.
class ChatChannel {
  /// Creates a [ChatChannel].
  const ChatChannel({
    required this.name,
    required this.messageCount,
    this.lastMessageAt,
  });

  /// Parses a [ChatChannel] from a JSON map.
  factory ChatChannel.fromJson(Map<String, Object?> json) {
    return ChatChannel(
      name: (json['name'] as String?) ?? '',
      messageCount: (json['message_count'] as num?)?.toInt() ?? 0,
      lastMessageAt: DateTime.tryParse(
        (json['last_message_at'] as String?) ?? '',
      ),
    );
  }

  /// Channel name.
  final String name;

  /// Total messages recorded in this channel.
  final int messageCount;

  /// Timestamp of the most recent message, if any.
  final DateTime? lastMessageAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChatChannel &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          messageCount == other.messageCount &&
          lastMessageAt == other.lastMessageAt;

  @override
  int get hashCode => Object.hash(name, messageCount, lastMessageAt);
}

/// A chat message returned by `GET /api/v1/community/<id>/chat/history`.
class ChatMessage {
  /// Creates a [ChatMessage].
  const ChatMessage({
    required this.id,
    required this.communityId,
    required this.content,
    required this.messageType,
    this.channelName,
    this.senderId,
    this.senderPlatform,
    this.senderUsername,
    this.senderAvatarUrl,
    this.createdAt,
  });

  /// Parses a [ChatMessage] from a JSON map.
  factory ChatMessage.fromJson(Map<String, Object?> json) {
    return ChatMessage(
      id: (json['id'] as num?)?.toInt() ?? 0,
      communityId: (json['community_id'] as String?) ?? '',
      channelName: json['channel_name'] as String?,
      senderId: (json['sender_id'] as num?)?.toInt(),
      senderPlatform: json['sender_platform'] as String?,
      senderUsername: json['sender_username'] as String?,
      senderAvatarUrl: json['sender_avatar_url'] as String?,
      content: (json['content'] as String?) ?? '',
      messageType: (json['message_type'] as String?) ?? 'text',
      createdAt: DateTime.tryParse((json['created_at'] as String?) ?? ''),
    );
  }

  /// Message numeric ID.
  final int id;

  /// Owning community ID.
  final String communityId;

  /// Channel name, if scoped to a channel.
  final String? channelName;

  /// Sender numeric ID, if available.
  final int? senderId;

  /// Originating platform (e.g. `discord`, `twitch`, `slack`, `waddles`).
  final String? senderPlatform;

  /// Display username of the sender.
  final String? senderUsername;

  /// Avatar URL of the sender.
  final String? senderAvatarUrl;

  /// Message text content.
  final String content;

  /// Message type (e.g. `text`, `system`, `command`).
  final String messageType;

  /// Creation timestamp.
  final DateTime? createdAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChatMessage &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          communityId == other.communityId &&
          channelName == other.channelName &&
          senderId == other.senderId &&
          senderPlatform == other.senderPlatform &&
          senderUsername == other.senderUsername &&
          senderAvatarUrl == other.senderAvatarUrl &&
          content == other.content &&
          messageType == other.messageType &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(
    id,
    communityId,
    channelName,
    senderId,
    senderPlatform,
    senderUsername,
    senderAvatarUrl,
    content,
    messageType,
    createdAt,
  );
}

/// Paginated chat history response.
class ChatHistoryPage {
  /// Creates a [ChatHistoryPage].
  const ChatHistoryPage({required this.messages, required this.hasMore});

  /// Messages in this page.
  final List<ChatMessage> messages;

  /// Whether older messages are available.
  final bool hasMore;
}
