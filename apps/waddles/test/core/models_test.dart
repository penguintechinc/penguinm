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
      final chSame = ChatChannel.fromJson(const {
        'name': 'general',
        'message_count': 42,
        'last_message_at': '2026-11-30T10:00:00Z',
      });
      final chDefault = ChatChannel.fromJson(const {});
      expect(ch.name, 'general');
      expect(ch.messageCount, 42);
      expect(ch.lastMessageAt, DateTime.utc(2026, 11, 30, 10));
      expect(ch, equals(chSame));
      expect(ch.hashCode, equals(chSame.hashCode));
      expect(ch, isNot(equals(chDefault)));
      expect(chDefault.name, '');
      expect(chDefault.messageCount, 0);
      expect(chDefault.lastMessageAt, isNull);

      final msg = ChatMessage.fromJson(const {
        'id': 7,
        'community_id': 'uuid-1',
        'channel_name': 'general',
        'sender_id': 9,
        'sender_platform': 'discord',
        'sender_username': 'alice',
        'sender_avatar_url': 'https://example.com/a.png',
        'content': 'Hello!',
        'message_type': 'text',
        'created_at': '2026-11-30T10:05:00Z',
      });
      final msgSame = ChatMessage.fromJson(const {
        'id': 7,
        'community_id': 'uuid-1',
        'channel_name': 'general',
        'sender_id': 9,
        'sender_platform': 'discord',
        'sender_username': 'alice',
        'sender_avatar_url': 'https://example.com/a.png',
        'content': 'Hello!',
        'message_type': 'text',
        'created_at': '2026-11-30T10:05:00Z',
      });
      final msgDefault = ChatMessage.fromJson(const {});
      expect(msg.id, 7);
      expect(msg.senderPlatform, 'discord');
      expect(msg.content, 'Hello!');
      expect(msg, equals(msgSame));
      expect(msg.hashCode, equals(msgSame.hashCode));
      expect(msg, isNot(equals(msgDefault)));
      expect(msgDefault.messageType, 'text');
    });
  });

  group('LiveActivityEvent', () {
    test(
      'fromJson parses fields, equality, and defaults occurredAt safely',
      () {
        final ev = LiveActivityEvent.fromJson(const {
          'id': 3,
          'community_id': 'uuid-1',
          'platform': 'twitch',
          'actor': 'bob',
          'message_in': '!uptime',
          'reply_out': '2h',
          'occurred_at': '2026-11-30T12:00:00Z',
        });
        final evSame = LiveActivityEvent.fromJson(const {
          'id': 3,
          'community_id': 'uuid-1',
          'platform': 'twitch',
          'actor': 'bob',
          'message_in': '!uptime',
          'reply_out': '2h',
          'occurred_at': '2026-11-30T12:00:00Z',
        });
        final evDefault = LiveActivityEvent.fromJson(const {});
        expect(ev.id, 3);
        expect(ev.platform, 'twitch');
        expect(ev.replyOut, '2h');
        expect(ev.occurredAt, DateTime.utc(2026, 11, 30, 12));
        expect(ev, equals(evSame));
        expect(ev.hashCode, equals(evSame.hashCode));
        expect(ev, isNot(equals(evDefault)));
        expect(evDefault.platform, 'waddles');
        expect(
          evDefault.occurredAt,
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        );
      },
    );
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
    test(
      'InteractChannel, ForumReply, and ForumPost parse JSON and equality',
      () {
        final ch1 = InteractChannel.fromJson(const {
          'id': 10,
          'name': 'ideas',
          'channel_type': 'forum',
          'description': 'Ideas board',
          'post_count': 4,
        });
        final ch2 = InteractChannel.fromJson(const {
          'id': 10,
          'name': 'ideas',
          'channelType': 'forum',
          'description': 'Ideas board',
          'postCount': 4,
        });
        final chDefault = InteractChannel.fromJson(const {});
        expect(ch1, equals(ch2));
        expect(ch1.hashCode, equals(ch2.hashCode));
        expect(ch1, isNot(equals(chDefault)));
        expect(chDefault.channelType, 'forum');
        expect(chDefault.postCount, 0);

        final reply1 = ForumReply.fromJson(const {
          'id': 1,
          'post_id': 11,
          'body': 'First!',
          'author_username': 'alice',
          'created_at': '2026-11-30T10:00:00Z',
        });
        final reply2 = ForumReply.fromJson(const {
          'id': 1,
          'postId': 11,
          'content': 'First!',
          'authorUsername': 'alice',
          'createdAt': '2026-11-30T10:00:00Z',
        });
        final replyDefault = ForumReply.fromJson(const {});
        expect(reply1, equals(reply2));
        expect(reply1.hashCode, equals(reply2.hashCode));
        expect(reply1, isNot(equals(replyDefault)));
        expect(replyDefault.body, '');

        final post1 = ForumPost.fromJson(const {
          'id': 11,
          'channel_id': 5,
          'title': 'Thread',
          'body': 'Body',
          'author_username': 'alice',
          'reply_count': 1,
          'is_pinned': true,
          'is_locked': false,
          'created_at': '2026-11-30T10:00:00Z',
          'replies': [
            {'id': 1, 'post_id': 11, 'body': 'First!'},
          ],
        });
        final post2 = ForumPost.fromJson(const {
          'id': 11,
          'channelId': 5,
          'title': 'Thread',
          'content': 'Body',
          'authorUsername': 'alice',
          'replyCount': 1,
          'isPinned': true,
          'isLocked': false,
          'createdAt': '2026-11-30T10:00:00Z',
        });
        final postDefault = ForumPost.fromJson(const {});
        expect(post1.id, 11);
        expect(post1.isPinned, isTrue);
        expect(post1.replies.single.body, 'First!');
        expect(post1, equals(post2));
        expect(post1.hashCode, equals(post2.hashCode));
        expect(post1, isNot(equals(postDefault)));
        expect(postDefault.replyCount, 0);
      },
    );

    test(
      'VoiceRoom, TownHallRoom, and HandRaiseState parse JSON and equality',
      () {
        final room1 = VoiceRoom.fromJson(const {
          'room_id': 'r1',
          'community_id': 'c1',
          'label': 'Lounge',
          'max_publishers': 4,
          'publisher_ids': ['u1'],
          'subscriber_count': 3,
          'locked': false,
          'created_at': 12345,
        });
        final room2 = VoiceRoom.fromJson(const {
          'room_id': 'r1',
          'community_id': 'c1',
          'label': 'Lounge',
          'max_publishers': 4,
          'publisher_ids': ['u1'],
          'subscriber_count': 3,
          'locked': false,
          'created_at': 12345,
        });
        final roomDefault = VoiceRoom.fromJson(const {});
        expect(room1.label, 'Lounge');
        expect(room1.publisherIds, ['u1']);
        expect(room1, equals(room2));
        expect(room1.hashCode, equals(room2.hashCode));
        expect(room1, isNot(equals(roomDefault)));
        expect(roomDefault.roomId, '');

        final th = TownHallRoom.fromJson(const {
          'room_id': 'th-1',
          'label': 'Main Stage',
          'locked': true,
          'participant_count': 20,
          'created': true,
        });
        final thDefault = TownHallRoom.fromJson(const {});
        expect(th.roomId, 'th-1');
        expect(th.locked, isTrue);
        expect(thDefault.label, 'Town Hall');
        expect(thDefault.created, isFalse);

        final hand = HandRaiseState.fromJson(const {
          'participant_id': 'p1',
          'display_name': 'Alice',
          'raised_at': 1000,
          'acknowledged_at': 1010,
          'acknowledged_by': 'mod',
        });
        final handDefault = HandRaiseState.fromJson(const {});
        expect(hand.participantId, 'p1');
        expect(hand.displayName, 'Alice');
        expect(hand.raisedAt, 1000);
        expect(hand.acknowledgedAt, 1010);
        expect(hand.acknowledgedBy, 'mod');
        expect(handDefault.participantId, '');
        expect(handDefault.acknowledgedAt, isNull);
      },
    );

    test('LiveStream, ReputationSummary, and LeaderboardEntry parse JSON', () {
      final stream = LiveStream.fromJson(const {
        'entityId': 's1',
        'platform': 'youtube',
        'channelName': 'penguin_yt',
        'title': 'Dev Stream',
        'game': 'Coding',
        'thumbnailUrl': 'https://example.com/t.png',
        'viewerCount': 50,
        'isLive': true,
        'liveSince': '2026-11-30T10:00:00Z',
      });
      final streamDefault = LiveStream.fromJson(const {});
      expect(stream.channelName, 'penguin_yt');
      expect(stream.liveSince, DateTime.utc(2026, 11, 30, 10));
      expect(streamDefault.platform, 'twitch');
      expect(streamDefault.isLive, isFalse);

      final repSnake = ReputationSummary.fromJson(const {
        'community_score': 10,
        'tenant_score': 20,
        'rank': 3,
        'level': 'Gold',
      });
      final repCamel = ReputationSummary.fromJson(const {
        'communityScore': 15,
        'tenantScore': 25,
      });
      final repScore = ReputationSummary.fromJson(const {'score': 5});
      final repDefault = ReputationSummary.fromJson(const {});
      expect(repSnake.communityScore, 10);
      expect(repSnake.tenantScore, 20);
      expect(repSnake.rank, 3);
      expect(repSnake.level, 'Gold');
      expect(repCamel.communityScore, 15);
      expect(repCamel.tenantScore, 25);
      expect(repScore.communityScore, 5);
      expect(repDefault.communityScore, 0);

      final entry1 = LeaderboardEntry.fromJson(const {
        'rank': 1,
        'user_id': 7,
        'username': 'alice',
        'avatar_url': 'https://example.com/a.png',
        'value': 100,
        'value_formatted': '100 pts',
      });
      final entry2 = LeaderboardEntry.fromJson(const {
        'rank': 2,
        'userId': 8,
        'display_name': 'Bob',
        'score': 80,
      });
      final entry3 = LeaderboardEntry.fromJson(const {'name': 'Charlie'});
      expect(entry1.rank, 1);
      expect(entry1.userId, 7);
      expect(entry1.valueFormatted, '100 pts');
      expect(entry2.userId, 8);
      expect(entry2.username, 'Bob');
      expect(entry2.value, 80);
      expect(entry3.username, 'Charlie');
      expect(entry3.value, 0);
    });
  });
}
