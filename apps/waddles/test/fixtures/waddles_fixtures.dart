import 'package:waddles/core/models/models.dart';

const sampleCommunities = <Community>[
  Community(
    id: '1',
    publicId: 'comm-uuid-1',
    name: 'penguintech',
    displayName: 'PenguinTech',
    memberCount: 142,
    isActive: true,
    isPublic: true,
    communityType: 'tech',
  ),
  Community(
    id: '2',
    publicId: 'comm-uuid-2',
    name: 'gazers',
    displayName: 'Gazers Lounge',
    memberCount: 58,
    isActive: true,
    isPublic: false,
    communityType: 'streaming',
  ),
];

const sampleChannels = <ChatChannel>[
  ChatChannel(name: 'general', messageCount: 24),
  ChatChannel(name: 'announcements', messageCount: 5),
];

const sampleMessages = <ChatMessage>[
  ChatMessage(
    id: 101,
    communityId: 'comm-uuid-1',
    channelName: 'general',
    senderPlatform: 'discord',
    senderUsername: 'alice',
    content: 'Welcome to PenguinTech!',
    messageType: 'text',
  ),
  ChatMessage(
    id: 102,
    communityId: 'comm-uuid-1',
    channelName: 'general',
    senderPlatform: 'waddles',
    senderUsername: 'bob',
    content: 'Glad to be here.',
    messageType: 'text',
  ),
];

final sampleEvents = <LiveActivityEvent>[
  LiveActivityEvent(
    id: 1,
    communityId: 'comm-uuid-1',
    platform: 'discord',
    actor: 'alice',
    messageIn: '!ping',
    replyOut: 'Pong!',
    occurredAt: DateTime.utc(2026, 11, 30, 12, 0),
  ),
];

const sampleProfile = UserProfile(
  userId: 42,
  username: 'alice',
  displayName: 'Alice Penguin',
  bio: 'Building community tools',
  location: 'Austin, TX',
  websiteUrl: 'https://penguintech.io',
  visibility: 'public',
  showActivity: true,
  showCommunities: true,
);

const sampleInteractChannels = <InteractChannel>[
  InteractChannel(
    id: 10,
    name: 'ideas',
    channelType: 'forum',
    description: 'Feature proposals and discussions',
    postCount: 8,
  ),
];

const sampleForumPosts = <ForumPost>[
  ForumPost(
    id: 201,
    channelId: 10,
    title: 'Mobile voice rooms',
    body: 'Let us ship low-latency Town Hall rooms.',
    authorUsername: 'alice',
    replyCount: 3,
    isPinned: true,
  ),
];

const sampleTownHall = TownHallRoom(
  roomId: 'town-hall-1',
  label: 'Community Town Hall',
  locked: false,
  participantCount: 14,
  created: true,
);

const sampleVoiceRooms = <VoiceRoom>[
  VoiceRoom(
    roomId: 'room-lounge',
    communityId: 'comm-uuid-1',
    label: 'Hangout Lounge',
    maxPublishers: 8,
    publisherIds: ['u1', 'u2'],
    subscriberCount: 5,
    locked: false,
  ),
];

const sampleStreams = <LiveStream>[
  LiveStream(
    entityId: 'stream-1',
    platform: 'twitch',
    channelName: 'penguintech_live',
    title: 'Shipping Waddles Mobile',
    game: 'Software & Game Dev',
    thumbnailUrl: '',
    viewerCount: 84,
    isLive: true,
  ),
];

const sampleReputation = ReputationSummary(
  communityScore: 420,
  tenantScore: 1280,
  rank: 2,
);

const sampleLeaderboard = <LeaderboardEntry>[
  LeaderboardEntry(
    rank: 1,
    userId: 1,
    username: 'bob',
    value: 950,
    valueFormatted: '950 pts',
  ),
  LeaderboardEntry(
    rank: 2,
    userId: 42,
    username: 'alice',
    value: 420,
    valueFormatted: '420 pts',
  ),
];
