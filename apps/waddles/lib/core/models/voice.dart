/// A live voice room returned by `GET /api/v1/community/<id>/interact/voice/rooms`.
class VoiceRoom {
  /// Creates a [VoiceRoom].
  const VoiceRoom({
    required this.roomId,
    required this.communityId,
    required this.maxPublishers,
    required this.publisherIds,
    required this.subscriberCount,
    required this.locked,
    this.label,
    this.createdAt = 0,
  });

  /// Parses a [VoiceRoom] from a JSON map.
  factory VoiceRoom.fromJson(Map<String, Object?> json) {
    final publishers = json['publisher_ids'] as List<Object?>? ?? const [];
    return VoiceRoom(
      roomId: (json['room_id'] as String?) ?? '',
      communityId: (json['community_id'] as String?) ?? '',
      label: json['label'] as String?,
      maxPublishers: (json['max_publishers'] as num?)?.toInt() ?? 0,
      publisherIds: publishers.map((e) => e.toString()).toList(),
      subscriberCount: (json['subscriber_count'] as num?)?.toInt() ?? 0,
      locked: (json['locked'] as bool?) ?? false,
      createdAt: (json['created_at'] as num?)?.toInt() ?? 0,
    );
  }

  /// Unique room identifier.
  final String roomId;

  /// Owning community ID.
  final String communityId;

  /// Human-readable room label.
  final String? label;

  /// Maximum concurrent speakers/publishers.
  final int maxPublishers;

  /// Current active speaker/publisher IDs.
  final List<String> publisherIds;

  /// Current listener/subscriber count.
  final int subscriberCount;

  /// Whether the room is locked.
  final bool locked;

  /// Unix epoch creation timestamp.
  final int createdAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VoiceRoom &&
          runtimeType == other.runtimeType &&
          roomId == other.roomId &&
          communityId == other.communityId &&
          label == other.label &&
          maxPublishers == other.maxPublishers &&
          subscriberCount == other.subscriberCount &&
          locked == other.locked &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(
    roomId,
    communityId,
    label,
    maxPublishers,
    subscriberCount,
    locked,
    createdAt,
  );
}

/// Persistent community Town Hall room returned by `/communities/<id>/town-hall`.
class TownHallRoom {
  /// Creates a [TownHallRoom].
  const TownHallRoom({
    required this.roomId,
    required this.label,
    required this.locked,
    required this.participantCount,
    required this.created,
  });

  /// Parses a [TownHallRoom] from a JSON map.
  factory TownHallRoom.fromJson(Map<String, Object?> json) {
    return TownHallRoom(
      roomId: (json['room_id'] as String?) ?? '',
      label: (json['label'] as String?) ?? 'Town Hall',
      locked: (json['locked'] as bool?) ?? false,
      participantCount: (json['participant_count'] as num?)?.toInt() ?? 0,
      created: (json['created'] as bool?) ?? false,
    );
  }

  /// Room identifier.
  final String roomId;

  /// Room display label.
  final String label;

  /// Whether the Town Hall is locked.
  final bool locked;

  /// Current participant count.
  final int participantCount;

  /// Whether the room has been created.
  final bool created;
}

/// Hand-raise state in a voice room.
class HandRaiseState {
  /// Creates a [HandRaiseState].
  const HandRaiseState({
    required this.participantId,
    required this.displayName,
    required this.raisedAt,
    this.acknowledgedAt,
    this.acknowledgedBy,
  });

  /// Parses a [HandRaiseState] from a JSON map.
  factory HandRaiseState.fromJson(Map<String, Object?> json) {
    return HandRaiseState(
      participantId: (json['participant_id'] as String?) ?? '',
      displayName: (json['display_name'] as String?) ?? '',
      raisedAt: (json['raised_at'] as num?)?.toInt() ?? 0,
      acknowledgedAt: (json['acknowledged_at'] as num?)?.toInt(),
      acknowledgedBy: json['acknowledged_by'] as String?,
    );
  }

  /// Participant ID.
  final String participantId;

  /// Display name.
  final String displayName;

  /// Unix epoch timestamp when hand was raised.
  final int raisedAt;

  /// Unix epoch timestamp when acknowledged by a moderator, if any.
  final int? acknowledgedAt;

  /// Moderator who acknowledged the hand, if any.
  final String? acknowledgedBy;
}
