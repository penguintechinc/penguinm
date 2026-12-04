import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:waddlebot/core/waddlebot_providers.dart';
import 'package:waddlebot/core/widgets/user_reputation_sheet.dart';
import 'package:waddlebot/features/staff_chat/staff_chat_module.dart';
import 'package:waddlebot/features/staff_chat/staff_chat_screen.dart';

import '../../fixtures/waddlebot_fixtures.dart';

class _FakeAppConfigController extends AppConfigController {
  _FakeAppConfigController(this._config);
  final AppConfig _config;

  @override
  AppConfig build() => _config;
}

class _RecordedRequest {
  _RecordedRequest(this.method, this.path, this.body);
  final String method;
  final String path;
  final Map<String, Object?>? body;
}

void main() {
  const cid = WaddleBotFixtures.streamerCommunityId;
  final baseUrl = Uri.parse('https://api.waddles.test');
  final testConfig = AppConfig(
    productKey: 'waddlebot',
    environment: PenguinEnvironment.prealpha,
    apiBaseUrl: baseUrl,
    licenseServerUrl: 'https://license.penguintech.io',
    appVersion: '0.1.0',
  );

  List<Map<String, Object?>> defaultChannels() =>
      WaddleBotFixtures.interactionChannelsJson();

  List<Map<String, Object?>> defaultOverridesFor(int channelId) {
    if (channelId == 1 || channelId == 2) {
      return [
        {
          'id': channelId * 10,
          'hub_channel_id': channelId,
          'community_role_id': 3,
          'role_name': 'member',
          'role_display_name': 'Member',
          'grant_scopes': <String>[],
          'deny_scopes': [
            'channels:view',
            'channels:send_chat',
            'channels:speak',
          ],
          'scope': 'permanent',
        },
      ];
    }
    return const [];
  }

  Widget buildTestApp({
    required WidgetTester tester,
    required Size size,
    required Future<http.Response> Function(http.Request) handler,
    ConnectivityStatus connectivity = ConnectivityStatus.online,
    OfflineDatabase? db,
  }) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final api = PenguinApiClient(
      config: testConfig,
      tokens: FakeTokenProvider(initialToken: 'test-jwt'),
      retry: const RetryPolicy(maxAttempts: 1),
      inner: MockClient(handler),
    );
    final monitor = FakeConnectivityMonitor(connectivity);

    return ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        if (db != null) offlineDatabaseProvider.overrideWithValue(db),
        offlineStoreProvider.overrideWithValue(InMemoryOfflineStore()),
        connectivityMonitorProvider.overrideWithValue(monitor),
        connectivityProvider.overrideWith((_) => Stream.value(connectivity)),
        clockProvider.overrideWithValue(
          FakeClock(DateTime.utc(2026, 11, 30, 14, 0)),
        ),
        appConfigProvider.overrideWith(
          () => _FakeAppConfigController(testConfig),
        ),
        activeCommunityProvider.overrideWithValue(
          WaddleBotFixtures.communities().first,
        ),
      ],
      child: const MaterialApp(home: StaffChatScreen()),
    );
  }

  Future<http.Response> standardHandler(
    http.Request request, {
    List<_RecordedRequest>? recorded,
    List<Map<String, Object?>>? channels,
    bool omitMemberRole = false,
    bool includeChatHistory = true,
  }) async {
    final path = request.url.path;
    final method = request.method;
    Map<String, Object?>? decodedBody;
    if (request.body.isNotEmpty) {
      decodedBody = jsonDecode(request.body) as Map<String, Object?>;
    }
    recorded?.add(_RecordedRequest(method, path, decodedBody));

    if (method == 'GET' && path == '/api/v1/admin/$cid/interaction/channels') {
      return http.Response(
        jsonEncode({'channels': channels ?? defaultChannels()}),
        200,
      );
    }

    final permMatch = RegExp(
      r'^/api/v1/admin/[^/]+/interaction/channels/(\d+)/permissions$',
    ).firstMatch(path);
    if (permMatch != null) {
      final channelId = int.parse(permMatch.group(1)!);
      if (method == 'GET') {
        return http.Response(
          jsonEncode({'overrides': defaultOverridesFor(channelId)}),
          200,
        );
      }
      if (method == 'PUT') {
        return http.Response(jsonEncode({'ok': true}), 200);
      }
    }

    if (method == 'POST' && path == '/api/v1/admin/$cid/interaction/channels') {
      return http.Response(
        jsonEncode({
          'channel': {
            'id': 99,
            'community_id': cid,
            'name': decodedBody?['name'] ?? 'new-room',
            'description': decodedBody?['description'] ?? '',
            'channel_type': decodedBody?['channel_type'] ?? 'forum',
            'is_active': true,
          },
        }),
        201,
      );
    }

    if (method == 'GET' && path == '/api/v1/admin/$cid/interaction/roles') {
      final roles = WaddleBotFixtures.communityRolesJson();
      final filtered = omitMemberRole
          ? roles.where((r) => r['name'] != 'member').toList()
          : roles;
      return http.Response(jsonEncode({'roles': filtered}), 200);
    }

    if (method == 'GET' &&
        RegExp(
          '^/api/v1/community/$cid/interact/forum/\\d+/posts\$',
        ).hasMatch(path)) {
      final isChannel1 = path.endsWith('/forum/1/posts');
      return http.Response(
        jsonEncode({
          'posts': isChannel1
              ? WaddleBotFixtures.staffForumPostsJson()
              : <Map<String, Object?>>[],
        }),
        200,
      );
    }

    if (method == 'GET' &&
        path == '/api/v1/community/$cid/interact/forum/1/posts/201') {
      return http.Response(
        jsonEncode({'post': WaddleBotFixtures.staffForumPostsJson().first}),
        200,
      );
    }

    if (method == 'POST' &&
        path == '/api/v1/community/$cid/interact/forum/1/posts') {
      return http.Response(
        jsonEncode({
          'post': {
            'id': 250,
            'hub_channel_id': 1,
            'title': decodedBody?['title'] ?? 'Untitled',
            'body': decodedBody?['body'] ?? '',
            'author_hub_user_id': 13,
            'author_platform': 'discord',
            'author_username': 'mod_alex',
            'reply_count': 0,
          },
        }),
        201,
      );
    }

    if (method == 'POST' &&
        path == '/api/v1/community/$cid/interact/forum/posts/201/replies') {
      return http.Response(
        jsonEncode({
          'reply': {
            'id': 350,
            'author_hub_user_id': 13,
            'author_platform': 'discord',
            'author_username': 'mod_alex',
            'content': decodedBody?['body'] ?? '',
          },
        }),
        201,
      );
    }

    if (method == 'GET' && path == '/api/v1/community/$cid/chat/history') {
      return http.Response(
        jsonEncode({
          'messages': includeChatHistory
              ? WaddleBotFixtures.chatMessagesJson()
              : <Map<String, Object?>>[],
          'has_more': false,
        }),
        200,
      );
    }

    if (method == 'GET' && path == '/api/v1/admin/$cid/members') {
      return http.Response(
        jsonEncode({
          'members': WaddleBotFixtures.membersJson(),
          'pagination': {'page': 1, 'limit': 25, 'total': 4, 'totalPages': 1},
        }),
        200,
      );
    }

    if (method == 'GET' && path == '/api/v1/admin/$cid/reputation/history') {
      return http.Response(jsonEncode({'history': <Object?>[]}), 200);
    }

    return http.Response(jsonEncode({'error': 'not_found: $path'}), 404);
  }

  group('StaffChatModule', () {
    testWidgets('exposes expected metadata, flagKey, and route', (
      tester,
    ) async {
      const module = StaffChatModule();
      expect(module.id, 'staff_chat');
      expect(module.flagKey, 'waddlebot.waddlebot.staff_chat');
      expect(module.flagKey, startsWith('waddlebot.'));
      expect(module.destinations, hasLength(1));
      final dest = module.destinations.first;
      expect(dest.route, '/staff-chat');
      expect(dest.label, 'Staff Chat');
      expect(dest.icon, Icons.lock_outline);
      expect(dest.selectedIcon, Icons.lock);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final routesProvider = Provider<List<RouteBase>>(module.routes);
      final registeredRoutes = container.read(routesProvider);
      expect(registeredRoutes, hasLength(1));
      final goRoute = registeredRoutes.first as GoRoute;
      expect(goRoute.path, '/staff-chat');
    });
  });

  group('StaffChatScreen', () {
    testWidgets(
      'discovers private staff channels, toggles all channels, and locks down unlocked channel',
      (tester) async {
        final recorded = <_RecordedRequest>[];
        await tester.pumpWidget(
          buildTestApp(
            tester: tester,
            size: const Size(420, 840),
            handler: (req) => standardHandler(req, recorded: recorded),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Private: Admins & Moderators Only'), findsOneWidget);
        expect(find.text('#mod-incidents'), findsOneWidget);
        expect(find.text('#staff-backstage'), findsOneWidget);
        expect(find.text('#community-ideas'), findsNothing);

        await tester.tap(find.text('Show all channels'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('#community-ideas'),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('#community-ideas'), findsOneWidget);

        await tester.tap(find.text('#community-ideas'));
        await tester.pumpAndSettle();
        expect(find.text('Lock down to Staff'), findsOneWidget);

        await tester.tap(find.text('Lock down to Staff'));
        await tester.pumpAndSettle();

        final putOverride = recorded.where(
          (r) =>
              r.method == 'PUT' &&
              r.path == '/api/v1/admin/$cid/interaction/channels/3/permissions',
        );
        expect(putOverride, hasLength(1));
        final overrides =
            putOverride.first.body!['overrides']! as List<Object?>;
        final firstOverride = overrides.first! as Map<String, Object?>;
        expect(firstOverride['community_role_id'], 3);
        expect(firstOverride['grant_scopes'], isEmpty);
        expect(firstOverride['deny_scopes'], [
          'channels:view',
          'channels:send_chat',
          'channels:speak',
        ]);
      },
    );

    testWidgets(
      'creates a new private staff room and automatically locks down member role',
      (tester) async {
        final recorded = <_RecordedRequest>[];
        await tester.pumpWidget(
          buildTestApp(
            tester: tester,
            size: const Size(420, 840),
            handler: (req) => standardHandler(req, recorded: recorded),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('New Private Staff Room'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Room name'),
          'shift-handoffs',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Description (optional)'),
          'Private mod shift notes',
        );
        await tester.tap(find.text('Create Private Room'));
        await tester.pumpAndSettle();

        final createReq = recorded.firstWhere(
          (r) =>
              r.method == 'POST' &&
              r.path == '/api/v1/admin/$cid/interaction/channels',
        );
        expect(createReq.body?['name'], 'shift-handoffs');
        expect(createReq.body?['channel_type'], 'forum');

        final lockdownReq = recorded.firstWhere(
          (r) =>
              r.method == 'PUT' &&
              r.path ==
                  '/api/v1/admin/$cid/interaction/channels/99/permissions',
        );
        final overrides = lockdownReq.body!['overrides']! as List<Object?>;
        final memberOverride = overrides.first! as Map<String, Object?>;
        expect(memberOverride['community_role_id'], 3);
        expect(memberOverride['deny_scopes'], [
          'channels:view',
          'channels:send_chat',
          'channels:speak',
        ]);
      },
    );

    testWidgets(
      'fails loudly when member role is missing during room lockdown',
      (tester) async {
        await tester.pumpWidget(
          buildTestApp(
            tester: tester,
            size: const Size(420, 840),
            handler: (req) => standardHandler(req, omitMemberRole: true),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('New Private Staff Room'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Room name'),
          'mod-war-room',
        );
        await tester.tap(find.text('Create Private Room'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Manual permission lockdown is required'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'composes a staff thread and posts a reply when online, and inspects author reputation',
      (tester) async {
        final recorded = <_RecordedRequest>[];
        await tester.pumpWidget(
          buildTestApp(
            tester: tester,
            size: const Size(420, 840),
            handler: (req) => standardHandler(req, recorded: recorded),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Raid wave spammer pattern'), findsOneWidget);

        await tester.tap(find.text('New Thread'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Thread title'),
          'Weekend stream prep',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Message'),
          'Mod coverage confirmed for Saturday.',
        );
        await tester.tap(find.text('Post Thread'));
        await tester.pumpAndSettle();

        final postReq = recorded.firstWhere(
          (r) =>
              r.method == 'POST' &&
              r.path == '/api/v1/community/$cid/interact/forum/1/posts',
        );
        expect(postReq.body?['title'], 'Weekend stream prep');
        expect(postReq.body?['body'], 'Mod coverage confirmed for Saturday.');

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Raid wave spammer pattern'));
        await tester.pumpAndSettle();

        expect(find.text('Replies (1)'), findsOneWidget);
        expect(find.text('Added domain pattern to blocklist.'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, 'Write a staff reply...'),
          'Confirmed, blocklist updated.',
        );
        await tester.tap(find.byIcon(Icons.send));
        await tester.pumpAndSettle();

        final replyReq = recorded.firstWhere(
          (r) =>
              r.method == 'POST' &&
              r.path ==
                  '/api/v1/community/$cid/interact/forum/posts/201/replies',
        );
        expect(replyReq.body?['body'], 'Confirmed, blocklist updated.');

        await tester.tap(find.text('mod_alex').first);
        await tester.pumpAndSettle();
        expect(find.byType(UserReputationSheet), findsOneWidget);
      },
    );

    testWidgets('queues thread and reply writes onto SyncQueue when offline', (
      tester,
    ) async {
      final db = OfflineDatabase.inMemory();
      addTearDown(db.close);

      await tester.pumpWidget(
        buildTestApp(
          tester: tester,
          size: const Size(800, 900),
          connectivity: ConnectivityStatus.offline,
          db: db,
          handler: (req) => standardHandler(req),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('New Thread'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Thread title'),
        'Offline handoff note',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Message'),
        'Queued while train in tunnel.',
      );
      await tester.tap(find.text('Post Thread'));
      await tester.pumpAndSettle();

      expect(find.text('Queued for sync when online.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Raid wave spammer pattern'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Write a staff reply...'),
        'Offline reply note.',
      );
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      final rows = db.select('SELECT method, path, body FROM pending_writes');
      expect(rows, hasLength(2));
      expect(rows[0]['path'], '/api/v1/community/$cid/interact/forum/1/posts');
      expect(
        rows[1]['path'],
        '/api/v1/community/$cid/interact/forum/posts/201/replies',
      );
    });

    testWidgets(
      'renders chat-type staff channel with honest realtime banner and switches to Staff Threads',
      (tester) async {
        await tester.pumpWidget(
          buildTestApp(
            tester: tester,
            size: const Size(800, 900),
            handler: (req) => standardHandler(req),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('#staff-backstage'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'Realtime Socket.io chat sending is not yet mounted on hub_api',
          ),
          findsOneWidget,
        );
        expect(find.text('Audio levels sound crisp today!'), findsOneWidget);
        expect(find.byIcon(Icons.send), findsNothing);

        await tester.tap(find.text('Use Staff Threads'));
        await tester.pumpAndSettle();
        expect(find.text('#mod-incidents — Staff Threads'), findsOneWidget);
      },
    );

    testWidgets(
      'renders tablet split-pane layout with sidebar and detail pane',
      (tester) async {
        await tester.pumpWidget(
          buildTestApp(
            tester: tester,
            size: const Size(800, 900),
            handler: (req) => standardHandler(req),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Select a staff thread to view replies.'),
          findsOneWidget,
        );
        expect(find.text('Staff Threads'), findsOneWidget);
        expect(find.text('Chat Log'), findsOneWidget);

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Raid wave spammer pattern'));
        await tester.pumpAndSettle();
        expect(find.text('Replies (1)'), findsOneWidget);
        expect(
          find.widgetWithText(TextField, 'Write a staff reply...'),
          findsOneWidget,
        );
      },
    );
  });
}
