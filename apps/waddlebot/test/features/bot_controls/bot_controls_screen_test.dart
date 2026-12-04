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
import 'package:penguin_ui/penguin_ui.dart';
import 'package:waddlebot/core/models/models.dart';
import 'package:waddlebot/core/waddlebot_providers.dart';
import 'package:waddlebot/features/bot_controls/bot_controls_module.dart';
import 'package:waddlebot/features/bot_controls/bot_controls_screen.dart';

import '../../fixtures/waddlebot_fixtures.dart';

class _FakeAppConfigController extends AppConfigController {
  _FakeAppConfigController(this._config);
  final AppConfig _config;

  @override
  AppConfig build() => _config;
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

  http.Response jsonOk(Object body, {int status = 200}) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  Future<http.Response> defaultHandler(
    http.Request request, {
    bool aiChatterUnavailable = false,
    List<Map<String, Object?>>? modulesOverride,
    List<Map<String, Object?>>? creatorsOverride,
    List<Map<String, Object?>>? pollsOverride,
    void Function(http.Request)? onRequest,
  }) async {
    onRequest?.call(request);
    final path = request.url.path;
    final method = request.method;

    if (method == 'GET' && path == '/api/v1/admin/$cid/modules') {
      return jsonOk({
        'modules': modulesOverride ?? WaddleBotFixtures.botModulesJson(),
      });
    }
    if (method == 'PUT' && path.startsWith('/api/v1/admin/$cid/modules/')) {
      return jsonOk({'ok': true});
    }
    if (method == 'GET' && path == '/api/v1/admin/$cid/commands') {
      return jsonOk({'commands': WaddleBotFixtures.botCommandsJson()});
    }
    if (method == 'GET' && path == '/api/v1/admin/$cid/shoutout/config') {
      return jsonOk({'config': WaddleBotFixtures.shoutoutConfigJson()});
    }
    if (method == 'PUT' && path == '/api/v1/admin/$cid/shoutout/config') {
      return jsonOk({'config': jsonDecode(request.body)});
    }
    if (method == 'GET' && path == '/api/v1/admin/$cid/shoutout/creators') {
      return jsonOk({
        'creators':
            creatorsOverride ?? WaddleBotFixtures.shoutoutCreatorsJson(),
      });
    }
    if (method == 'POST' && path == '/api/v1/admin/$cid/shoutout/creators') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      return jsonOk({
        'creator': {
          'id': 99,
          'platform': body['platform'],
          'platformUsername': body['username'],
          'addedBy': 13,
          'createdAt': '2026-11-30T14:00:00Z',
        },
      }, status: 201);
    }
    if (method == 'DELETE' &&
        path.startsWith('/api/v1/admin/$cid/shoutout/creators/')) {
      return jsonOk({'ok': true});
    }
    if (method == 'GET' && path == '/api/v1/admin/$cid/shoutout/history') {
      return jsonOk({'history': WaddleBotFixtures.shoutoutHistoryJson()});
    }
    if (method == 'GET' && path == '/api/v1/admin/$cid/ai-chatter/config') {
      if (aiChatterUnavailable) {
        return jsonOk({
          'error': 'AI_CHATTER_UNAVAILABLE',
          'message': 'AI Chatter service is not deployed',
        }, status: 503);
      }
      return jsonOk({'config': WaddleBotFixtures.aiChatterConfigJson()});
    }
    if (method == 'PUT' && path == '/api/v1/admin/$cid/ai-chatter/config') {
      return jsonOk({'config': WaddleBotFixtures.aiChatterConfigJson()});
    }
    if (method == 'GET' && path == '/api/v1/admin/$cid/settings') {
      return jsonOk({'settings': WaddleBotFixtures.communitySettingsJson()});
    }
    if (method == 'PUT' && path == '/api/v1/admin/$cid/settings') {
      return jsonOk({'ok': true});
    }
    if (method == 'GET' && path == '/api/v1/admin/$cid/announcements') {
      return jsonOk({'data': WaddleBotFixtures.announcementsJson()});
    }
    if (method == 'POST' && path == '/api/v1/admin/$cid/announcements') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      return jsonOk({
        'data': {
          'id': 55,
          'community_id': cid,
          'title': body['title'],
          'content': body['content'],
          'announcement_type': body['announcement_type'],
          'status': 'draft',
        },
      }, status: 201);
    }
    if (method == 'POST' &&
        path.endsWith('/publish') &&
        path.contains('/announcements/')) {
      return jsonOk({
        'data': {
          'id': 55,
          'community_id': cid,
          'title': 'Launch Update',
          'content': 'New release',
          'status': 'published',
        },
      });
    }
    if (method == 'POST' &&
        path.endsWith('/broadcast') &&
        path.contains('/announcements/')) {
      return jsonOk({'ok': true});
    }
    if (method == 'GET' && path == '/api/v1/admin/$cid/polls') {
      return jsonOk({'polls': pollsOverride ?? WaddleBotFixtures.pollsJson()});
    }
    if (method == 'POST' && path == '/api/v1/admin/$cid/polls') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      return jsonOk({
        'poll': {
          'id': 77,
          'question': body['question'],
          'options': body['options'],
          'status': 'active',
          'totalVotes': 0,
        },
      }, status: 201);
    }
    if (method == 'DELETE' && path.startsWith('/api/v1/admin/$cid/polls/')) {
      return jsonOk({'ok': true});
    }

    return jsonOk({'error': 'not found'}, status: 404);
  }

  Widget buildHarness({
    required Future<http.Response> Function(http.Request) handler,
    CommunitySummary? community,
    bool includeCommunity = true,
    Size surfaceSize = const Size(420, 820),
  }) {
    final api = PenguinApiClient(
      config: testConfig,
      tokens: FakeTokenProvider(initialToken: 'test-jwt'),
      retry: const RetryPolicy(maxAttempts: 1),
      inner: MockClient(handler),
    );
    final monitor = FakeConnectivityMonitor(ConnectivityStatus.online);
    final activeCommunity = includeCommunity
        ? (community ?? WaddleBotFixtures.communities().first)
        : null;

    final router = GoRouter(
      initialLocation: '/bot',
      routes: [
        GoRoute(
          path: '/bot',
          builder: (context, state) => const BotControlsScreen(),
        ),
        GoRoute(
          path: '/live',
          builder: (context, state) =>
              const Scaffold(body: Center(child: Text('Live Route'))),
        ),
      ],
    );

    return ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        offlineStoreProvider.overrideWithValue(InMemoryOfflineStore()),
        connectivityMonitorProvider.overrideWithValue(monitor),
        connectivityProvider.overrideWith(
          (_) => Stream.value(ConnectivityStatus.online),
        ),
        clockProvider.overrideWithValue(
          FakeClock(DateTime.utc(2026, 11, 30, 14, 0)),
        ),
        appConfigProvider.overrideWith(
          () => _FakeAppConfigController(testConfig),
        ),
        activeCommunityProvider.overrideWithValue(activeCommunity),
      ],
      child: MediaQuery(
        data: MediaQueryData(size: surfaceSize),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
  }

  group('BotControlsModule', () {
    test('exposes required metadata and destination', () {
      const module = BotControlsModule();
      expect(module.id, 'bot_controls');
      expect(module.flagKey, 'waddlebot.waddlebot.bot_controls');
      expect(module.destinations, hasLength(1));
      final dest = module.destinations.first;
      expect(dest.route, '/bot');
      expect(dest.label, 'Bot Controls');
      expect(dest.icon, Icons.smart_toy_outlined);
      expect(dest.selectedIcon, Icons.smart_toy);
      expect(module.providerOverrides, isEmpty);
    });
  });

  group('BotControlsScreen guards & layouts', () {
    testWidgets('empty community guard navigates to /live', (tester) async {
      await tester.pumpWidget(
        buildHarness(handler: defaultHandler, includeCommunity: false),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Select a community on Live to manage bot controls.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Go to Live'));
      await tester.pumpAndSettle();

      expect(find.text('Live Route'), findsOneWidget);
    });

    testWidgets('phone layout uses SegmentedButton and switches sections', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(420, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          handler: defaultHandler,
          surfaceSize: const Size(420, 820),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SegmentedButton<BotControlsSection>), findsOneWidget);
      expect(find.text('AutoMod Shield'), findsOneWidget);

      await tester.ensureVisible(find.text('Commands'));
      await tester.tap(find.text('Commands'));
      await tester.pumpAndSettle();
      expect(find.text('!so'), findsOneWidget);
    });

    testWidgets('tablet layout uses left section list and detail panel', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(900, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          handler: defaultHandler,
          surfaceSize: const Size(900, 800),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SegmentedButton<BotControlsSection>), findsNothing);
      expect(find.text('Bot Modules'), findsOneWidget);
      expect(find.text('Shoutouts & AI Chatter'), findsOneWidget);
      expect(find.text('Commands Reference'), findsOneWidget);
      expect(find.text('Broadcasts, Polls & Settings'), findsOneWidget);

      await tester.tap(find.text('Commands Reference'));
      await tester.pumpAndSettle();
      expect(find.text('!uptime'), findsOneWidget);
    });

    testWidgets('shows ErrorView when modules fetch fails', (tester) async {
      await tester.pumpWidget(
        buildHarness(
          handler: (req) async {
            if (req.url.path.endsWith('/modules')) {
              return jsonOk({'error': 'boom'}, status: 500);
            }
            return defaultHandler(req);
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  group('Section 1: Bot Modules', () {
    testWidgets('toggles module switch and handles error loudly', (
      tester,
    ) async {
      final recorded = <String>[];
      var failPut = false;

      await tester.pumpWidget(
        buildHarness(
          handler: (req) async {
            recorded.add('${req.method} ${req.url.path}');
            if (req.method == 'PUT' && req.url.path.contains('/modules/')) {
              if (failPut) {
                return jsonOk({'error': 'failed'}, status: 500);
              }
              return jsonOk({'ok': true});
            }
            return defaultHandler(req);
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AutoMod Shield'), findsOneWidget);
      expect(find.text('MODERATION'), findsOneWidget);

      final firstSwitch = find.byType(Switch).first;
      await tester.tap(firstSwitch);
      await tester.pumpAndSettle();

      expect(
        recorded.any((r) => r == 'PUT /api/v1/admin/$cid/modules/3/config'),
        isTrue,
      );
      expect(find.textContaining('enabled.'), findsOneWidget);

      failPut = true;
      await tester.tap(firstSwitch);
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to update module'), findsOneWidget);
    });
  });

  group('Section 2: Shoutouts & AI Chatter', () {
    testWidgets(
      'saves shoutout config, adds/removes creator, and saves AI chatter',
      (tester) async {
        final recorded = <String>[];

        await tester.binding.setSurfaceSize(const Size(900, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(
            surfaceSize: const Size(900, 900),
            handler: (req) => defaultHandler(
              req,
              onRequest: (r) => recorded.add('${r.method} ${r.url.path}'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Shoutouts & AI Chatter'));
        await tester.pumpAndSettle();

        final saveShoutoutBtn = find.text('Save Shoutout Settings');
        await tester.ensureVisible(saveShoutoutBtn);
        await tester.tap(saveShoutoutBtn);
        await tester.pumpAndSettle();
        expect(
          recorded.contains('PUT /api/v1/admin/$cid/shoutout/config'),
          isTrue,
        );

        final addCreatorBtn = find.text('Add Creator');
        await tester.ensureVisible(addCreatorBtn);
        await tester.tap(addCreatorBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Username'),
          'new_vip',
        );
        await tester.tap(find.text('Add'));
        await tester.pumpAndSettle();
        expect(
          recorded.contains('POST /api/v1/admin/$cid/shoutout/creators'),
          isTrue,
        );

        final deleteCreatorIcon = find.byIcon(Icons.delete_outline).first;
        await tester.ensureVisible(deleteCreatorIcon);
        await tester.tap(deleteCreatorIcon);
        await tester.pumpAndSettle();
        expect(
          recorded.any(
            (r) => r.startsWith('DELETE /api/v1/admin/$cid/shoutout/creators/'),
          ),
          isTrue,
        );

        final saveAiBtn = find.text('Save AI Chatter');
        await tester.ensureVisible(saveAiBtn);
        await tester.tap(saveAiBtn);
        await tester.pumpAndSettle();
        expect(
          recorded.contains('PUT /api/v1/admin/$cid/ai-chatter/config'),
          isTrue,
        );
      },
    );

    testWidgets('renders neutral status card when AI Chatter returns 503', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          surfaceSize: const Size(900, 900),
          handler: (req) => defaultHandler(req, aiChatterUnavailable: true),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Shoutouts & AI Chatter'));
      await tester.pumpAndSettle();

      final unavailableText = find.text(
        'AI Chatter is not deployed on this environment',
      );
      await tester.ensureVisible(unavailableText);
      expect(unavailableText, findsOneWidget);
      expect(find.byType(ErrorView), findsNothing);
    });
  });

  group('Section 3: Commands Reference', () {
    testWidgets('filters commands by search query', (tester) async {
      await tester.pumpWidget(buildHarness(handler: defaultHandler));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Commands'));
      await tester.tap(find.text('Commands'));
      await tester.pumpAndSettle();

      expect(find.text('!so'), findsOneWidget);
      expect(find.text('!vso'), findsOneWidget);
      expect(find.text('!uptime'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'uptime');
      await tester.pumpAndSettle();

      expect(find.text('!uptime'), findsOneWidget);
      expect(find.text('!so'), findsNothing);
      expect(find.text('!vso'), findsNothing);
    });
  });

  group('Section 4: Broadcasts, Polls & Settings', () {
    testWidgets(
      'saves community settings, creates/publishes/broadcasts announcement, and creates/deletes poll',
      (tester) async {
        final recorded = <String>[];

        await tester.binding.setSurfaceSize(const Size(900, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(
            surfaceSize: const Size(900, 1000),
            handler: (req) => defaultHandler(
              req,
              onRequest: (r) => recorded.add('${r.method} ${r.url.path}'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Broadcasts, Polls & Settings'));
        await tester.pumpAndSettle();

        final saveSettingsBtn = find.text('Save Settings');
        await tester.ensureVisible(saveSettingsBtn);
        await tester.tap(saveSettingsBtn);
        await tester.pumpAndSettle();
        expect(recorded.contains('PUT /api/v1/admin/$cid/settings'), isTrue);

        final newAnnouncementBtn = find.text('New Announcement');
        await tester.ensureVisible(newAnnouncementBtn);
        await tester.tap(newAnnouncementBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Title'),
          'Launch Update',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Content'),
          'New release is live!',
        );
        await tester.tap(find.text('Broadcast to platforms'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Submit'));
        await tester.pumpAndSettle();

        expect(
          recorded.contains('POST /api/v1/admin/$cid/announcements'),
          isTrue,
        );
        expect(
          recorded.contains('POST /api/v1/admin/$cid/announcements/55/publish'),
          isTrue,
        );
        expect(
          recorded.contains(
            'POST /api/v1/admin/$cid/announcements/55/broadcast',
          ),
          isTrue,
        );

        final createPollBtn = find.text('+ Create Poll');
        await tester.ensureVisible(createPollBtn);
        await tester.tap(createPollBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Question'),
          'Next stream?',
        );
        await tester.enterText(
          find.widgetWithText(
            TextField,
            'Options (comma or newline separated)',
          ),
          'RPG, FPS',
        );
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();
        expect(recorded.contains('POST /api/v1/admin/$cid/polls'), isTrue);

        final deletePollBtn = find.byIcon(Icons.delete_outline).first;
        await tester.ensureVisible(deletePollBtn);
        await tester.tap(deletePollBtn);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(
          recorded.any((r) => r.startsWith('DELETE /api/v1/admin/$cid/polls/')),
          isTrue,
        );
      },
    );
  });
}
