import 'package:flutter_test/flutter_test.dart';
import 'package:waddles/core/models/models.dart';

void main() {
  group('Community', () {
    test('fromJson parses fields and equality is value-based', () {
      final a = Community.fromJson(const {
        'id': '1',
        'publicId': 'uuid-1',
        'name': 'penguintech',
        'displayName': 'PenguinTech',
        'memberCount': 12,
        'isActive': true,
        'isPublic': true,
        'communityType': 'tech',
        'createdAt': '2026-11-01T00:00:00Z',
      });
      final b = Community.fromJson(const {
        'id': '1',
        'publicId': 'uuid-1',
        'name': 'penguintech',
        'displayName': 'PenguinTech',
        'memberCount': 12,
        'isActive': true,
        'isPublic': true,
        'communityType': 'tech',
        'createdAt': '2026-11-01T00:00:00Z',
      });

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.createdAt, DateTime.utc(2026, 11, 1));
    });
  });

  group('ChatChannel and ChatMessage', () {
    test('fromJson parses channel and message fields', () {
      final ch = ChatChannel.fromJson(const {
        'name': 'general',
        'message_count': 42,
        'last_message_at': '2026-11-30T10:00:00Z',
      });
      expect(ch.name, 'general');
      expect(ch.messageCount, 42);
      expect(ch.lastMessageAt, DateTime.utc(2026, 11, 30, 10));

      final msg = ChatMessage.fromJson(const {
        'id': 7,
        'community_id': 'uuid-1',
        'channel_name': 'general',
        'sender_id': 9,
        'sender_platform': 'discord',
        'sender_username': 'alice',
        'content': 'Hello!',
        'message_type': 'text',
        'created_at': '2026-11-30T10:05:00Z',
      });
      expect(msg.id, 7);
      expect(msg.senderPlatform, 'discord');
      expect(msg.content, 'Hello!');
    });
  });

  group('LiveActivityEvent', () {
    test('fromJson parses fields and defaults occurredAt safely', () {
      final ev = LiveActivityEvent.fromJson(const {
        'id': 3,
        'community_id': 'uuid-1',
        'platform': 'twitch',
        'actor': 'bob',
        'message_in': '!uptime',
        'reply_out': '2h',
        'occurred_at': '2026-11-30T12:00:00Z',
      });
      expect(ev.id, 3);
      expect(ev.platform, 'twitch');
      expect(ev.replyOut, '2h');
      expect(ev.occurredAt, DateTime.utc(2026, 11, 30, 12));
    });
  });

  group('UserProfile', () {
    test('fromJson parses fields and supports value equality', () {
      final p1 = UserProfile.fromJson(const {
        'userId': 42,
        'username': 'alice',
        'displayName': 'Alice',
        'bio': 'Hi',
        'visibility': 'public',
        'showActivity': true,
        'showCommunities': false,
      });
      final p2 = UserProfile.fromJson(const {
        'userId': 42,
        'username': 'alice',
        'displayName': 'Alice',
        'bio': 'Hi',
        'visibility': 'public',
        'showActivity': true,
        'showCommunities': false,
      });
      expect(p1, equals(p2));
      expect(p1.hashCode, equals(p2.hashCode));
      expect(p1.showCommunities, isFalse);
    });
  });

  group('Forum, Voice, and Social models', () {
    test('ForumPost and VoiceRoom and LeaderboardEntry parse JSON', () {
      final post = ForumPost.fromJson(const {
        'id': 11,
        'channel_id': 5,
        'title': 'Thread',
        'body': 'Body',
        'is_pinned': true,
        'replies': [
          {'id': 1, 'post_id': 11, 'body': 'First!'},
        ],
      });
      expect(post.id, 11);
      expect(post.isPinned, isTrue);
      expect(post.replies.single.body, 'First!');

      final room = VoiceRoom.fromJson(const {
        'room_id': 'r1',
        'community_id': 'c1',
        'label': 'Lounge',
        'max_publishers': 4,
        'publisher_ids': ['u1'],
        'subscriber_count': 3,
        'locked': false,
      });
      expect(room.label, 'Lounge');
      expect(room.publisherIds, ['u1']);

      final entry = LeaderboardEntry.fromJson(const {
        'rank': 1,
        'username': 'alice',
        'value': 100,
        'value_formatted': '100 pts',
      });
      expect(entry.rank, 1);
      expect(entry.valueFormatted, '100 pts');
    });
  });
}
