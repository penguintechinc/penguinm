import 'json_helpers.dart';

/// Supported chat and streaming platforms in Waddles multi-stream chat.
enum ChatPlatform {
  /// Twitch chat.
  twitch('twitch', 'Twitch'),

  /// YouTube Live chat.
  youtube('youtube', 'YouTube'),

  /// Discord server channels.
  discord('discord', 'Discord'),

  /// Kick chat.
  kick('kick', 'Kick'),

  /// Native Waddles hub chat.
  waddles('waddles', 'Waddles'),

  /// Slack workspace channels.
  slack('slack', 'Slack'),

  /// Fallback for any other or custom platform.
  other('other', 'Other');

  const ChatPlatform(this.wireValue, this.label);

  /// Wire string sent/received by the Waddles API.
  final String wireValue;

  /// Human-readable display label.
  final String label;

  /// Parses a platform string (case-insensitive) into a [ChatPlatform].
  static ChatPlatform parse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    return switch (normalized) {
      'twitch' => ChatPlatform.twitch,
      'youtube' || 'yt' => ChatPlatform.youtube,
      'discord' => ChatPlatform.discord,
      'kick' => ChatPlatform.kick,
      'waddles' || 'hub' => ChatPlatform.waddles,
      'slack' => ChatPlatform.slack,
      _ => ChatPlatform.other,
    };
  }
}

/// Summary of a chat channel with aggregate message activity.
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
      name: readRequiredString(json, ['name']),
      messageCount: readInt(json, ['message_count', 'messageCount']) ?? 0,
      lastMessageAt: readDateTime(json, ['last_message_at', 'lastMessageAt']),
    );
  }

  /// Channel name.
  final String name;

  /// Total messages recorded in this channel.
  final int messageCount;

  /// Timestamp of the most recent message, if any.
  final DateTime? lastMessageAt;
}

/// Single message from the multi-stream chat history.
class MultiStreamMessage {
  /// Creates a [MultiStreamMessage].
  const MultiStreamMessage({
    required this.id,
    required this.communityId,
    this.channelName,
    this.senderId,
    this.senderPlatform,
    this.senderUsername,
    this.senderAvatarUrl,
    required this.content,
    this.messageType = 'message',
    this.createdAt,
  });

  /// Parses a [MultiStreamMessage] from a JSON map.
  factory MultiStreamMessage.fromJson(Map<String, Object?> json) {
    return MultiStreamMessage(
      id: readInt(json, ['id']) ?? 0,
      communityId: readRequiredString(json, ['community_id', 'communityId']),
      channelName: readString(json, ['channel_name', 'channelName']),
      senderId: readInt(json, ['sender_id', 'senderId']),
      senderPlatform: readString(json, ['sender_platform', 'senderPlatform']),
      senderUsername: readString(json, ['sender_username', 'senderUsername']),
      senderAvatarUrl: readString(json, [
        'sender_avatar_url',
        'senderAvatarUrl',
      ]),
      content: readRequiredString(json, ['content']),
      messageType: readRequiredString(json, [
        'message_type',
        'messageType',
      ], fallback: 'message'),
      createdAt: readDateTime(json, ['created_at', 'createdAt']),
    );
  }

  /// Numeric message ID.
  final int id;

  /// Public UUID of the community.
  final String communityId;

  /// Channel name where the message was posted.
  final String? channelName;

  /// Hub user ID of the sender, if linked.
  final int? senderId;

  /// Raw platform string of the sender.
  final String? senderPlatform;

  /// Display username of the sender.
  final String? senderUsername;

  /// Optional avatar URL for the sender.
  final String? senderAvatarUrl;

  /// Message body text.
  final String content;

  /// Message type (e.g., `message`, `system`, `bot`).
  final String messageType;

  /// Timestamp when the message was created.
  final DateTime? createdAt;

  /// Parsed [ChatPlatform] for [senderPlatform].
  ChatPlatform get platform => ChatPlatform.parse(senderPlatform);
}

/// Paginated response for multi-stream chat history.
class ChatHistoryPage {
  /// Creates a [ChatHistoryPage].
  const ChatHistoryPage({required this.messages, required this.hasMore});

  /// Parses a [ChatHistoryPage] from a JSON map.
  factory ChatHistoryPage.fromJson(Map<String, Object?> json) {
    final rawMessages = asJsonMapList(json['messages']);
    return ChatHistoryPage(
      messages: rawMessages.map(MultiStreamMessage.fromJson).toList(),
      hasMore: readBool(json, ['has_more', 'hasMore']),
    );
  }

  /// Messages in this page.
  final List<MultiStreamMessage> messages;

  /// Whether older messages are available via the `before` cursor.
  final bool hasMore;
}
