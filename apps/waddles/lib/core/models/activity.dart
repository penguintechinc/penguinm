/// A live activity event returned by `GET /api/v1/community/<id>/live-activity`.
class LiveActivityEvent {
  /// Creates a [LiveActivityEvent].
  const LiveActivityEvent({
    required this.id,
    required this.communityId,
    required this.platform,
    required this.occurredAt,
    this.actor,
    this.messageIn,
    this.replyOut,
  });

  /// Parses a [LiveActivityEvent] from a JSON map.
  factory LiveActivityEvent.fromJson(Map<String, Object?> json) {
    return LiveActivityEvent(
      id: (json['id'] as num?)?.toInt() ?? 0,
      communityId: (json['community_id'] as String?) ?? '',
      platform: (json['platform'] as String?) ?? 'waddles',
      actor: json['actor'] as String?,
      messageIn: json['message_in'] as String?,
      replyOut: json['reply_out'] as String?,
      occurredAt:
          DateTime.tryParse((json['occurred_at'] as String?) ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  /// Event numeric ID.
  final int id;

  /// Owning community ID.
  final String communityId;

  /// Originating platform (e.g. `discord`, `twitch`, `youtube`).
  final String platform;

  /// Actor / trigger username, if present.
  final String? actor;

  /// Inbound message/command that triggered the event.
  final String? messageIn;

  /// Outbound bot reply, if any.
  final String? replyOut;

  /// When the event occurred.
  final DateTime occurredAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LiveActivityEvent &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          communityId == other.communityId &&
          platform == other.platform &&
          actor == other.actor &&
          messageIn == other.messageIn &&
          replyOut == other.replyOut &&
          occurredAt == other.occurredAt;

  @override
  int get hashCode => Object.hash(
    id,
    communityId,
    platform,
    actor,
    messageIn,
    replyOut,
    occurredAt,
  );
}
