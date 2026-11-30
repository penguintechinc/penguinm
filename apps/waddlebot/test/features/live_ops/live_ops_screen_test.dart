import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:waddlebot/core/widgets/user_reputation_sheet.dart';
import 'package:waddlebot/features/live_ops/live_ops_module.dart';
import 'package:waddlebot/features/live_ops/live_ops_screen.dart';

import '../../fixtures/waddlebot_fixtures.dart';

class _FakeAppConfigController extends AppConfigController {
  _FakeAppConfigController(this._config);
  final AppConfig _config;
  @override
  AppConfig build() => _config;
}

class _RecordingUrlLauncher implements UrlLauncher {
  _RecordingUrlLauncher({this.succeedOn});

  final bool Function(Uri uri)? succeedOn;
  final List<Uri> launchedUris = <Uri>[];

  @override
  Future<bool> launch(Uri uri) async {
    launchedUris.add(uri);
    return succeedOn?.call(uri) ?? true;
  }
}

void main() {
  final baseUrl = Uri.parse('https://api.waddles.test');
  final testConfig = AppConfig(
    productKey: 'waddlebot',
    environment: PenguinEnvironment.prealpha,
    apiBaseUrl: baseUrl,
    licenseServerUrl: 'https://license.penguintech.io',
    appVersion: '0.1.0',
  );

  http.Response jsonOk(Object body) => http.Response(
    jsonEncode(body),
    200,
    headers: const {'content-type': 'application/json'},
  );

  Future<http.Response> defaultHandler(
    http.Request request, {
    bool forceCutError = false,
    bool aiChatterUnavailable = false,
    List<String>? recordedPaths,
  }) async {
    final path = request.url.path;
    recordedPaths?.add('${request.method} $path');

    if (path == '/api/v1/platform/communities') {
      return jsonOk({'communities': WaddleBotFixtures.communitiesJson()});
    }
    if (path.endsWith('/connected-platforms')) {
      return jsonOk({'platforms': WaddleBotFixtures.connectedPlatformsJson()});
    }
    if (path.endsWith('/streams/status')) {
      return jsonOk(WaddleBotFixtures.streamStatusJson());
    }
    if (path.endsWith('/streams/destinations')) {
      return jsonOk({
        'destinations': WaddleBotFixtures.streamDestinationsJson(),
      });
    }
    if (path.endsWith('/force-cut') && request.method == 'PUT') {
      if (forceCutError) {
        return jsonOk({'error': 'server_error'}).statusCode == 200
            ? http.Response('{"error":"upstream failed"}', 500)
            : http.Response('{"error":"upstream failed"}', 500);
      }
      final body = jsonDecode(request.body) as Map<String, Object?>;
      return jsonOk({
        'destination': {
          'id': 'dest-twitch-1',
          'platform': 'twitch',
          'rtmp_url': 'rtmps://live.twitch.tv',
          'max_resolution': '1080p',
          'video_codec': 'h264',
          'enabled': true,
          'force_cut': body['force_cut'] ?? true,
        },
      });
    }
    if (path.endsWith('/live-activity')) {
      return jsonOk({'events': WaddleBotFixtures.liveBotEventsJson()});
    }
    if (path.endsWith('/reputation/at-risk')) {
      return jsonOk({'members': WaddleBotFixtures.atRiskMembersJson()});
    }
    if (path.endsWith('/reputation/soft-bans')) {
      return jsonOk({'softBans': WaddleBotFixtures.softBansJson()});
    }
    if (path.endsWith('/ai-chatter/config')) {
      if (aiChatterUnavailable) {
        return http.Response('{"error":"not_found"}', 404);
      }
      if (request.method == 'PUT') {
        final body = jsonDecode(request.body) as Map<String, Object?>;
        return jsonOk({
          'config': {
            'enabled': body['enabled'] ?? true,
            'max_responses_per_window': 10,
            'window_seconds': 600,
            'max_per_user_per_window': 2,
            'response_probability': 0.3,
            'min_message_length': 10,
          },
        });
      }
      return jsonOk({'config': WaddleBotFixtures.aiChatterConfigJson()});
    }
    if (path.endsWith('/announcements') && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      return jsonOk({
        'data': {
          'id': 77,
          'community_id': WaddleBotFixtures.streamerCommunityId,
          'title': body['title'],
          'content': body['content'],
          'announcement_type': body['announcement_type'],
          'status': 'draft',
        },
      });
    }
    if (path.endsWith('/announcements/77/publish') &&
        request.method == 'POST') {
      return jsonOk({
        'data': {
          'id': 77,
          'community_id': WaddleBotFixtures.streamerCommunityId,
          'title': 'Stream Starting',
          'content': 'Live now!',
          'status': 'published',
        },
      });
    }
    if (path.endsWith('/announcements/77/broadcast') &&
        request.method == 'POST') {
      return jsonOk({'ok': true});
    }
    if (path.endsWith('/shoutout/creators') && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      return jsonOk({
        'creator': {
          'id': 91,
          'platform': body['platform'],
          'platformUsername': body['username'],
        },
      });
    }
    if (path.endsWith('/members')) {
      final members = WaddleBotFixtures.membersJson();
      return jsonOk({
        'members': members,
        'pagination': {
          'page': 1,
          'limit': 25,
          'total': members.length,
          'totalPages': 1,
        },
      });
    }
    if (path.endsWith('/reputation/history')) {
      return jsonOk({'history': WaddleBotFixtures.reputationHistoryJson()});
    }
    if (path.endsWith('/reputation/config')) {
      return jsonOk({'config': WaddleBotFixtures.reputationConfigJson()});
    }

    return jsonOk({});
  }

  Widget buildHarness({
    Future<http.Response> Function(http.Request)? handler,
    ConnectivityStatus connectivity = ConnectivityStatus.online,
    UrlLauncher? urlLauncher,
    Size surfaceSize = const Size(430, 900),
  }) {
    final api = PenguinApiClient(
      config: testConfig,
      tokens: FakeTokenProvider(initialToken: 'test-jwt'),
      retry: const RetryPolicy(maxAttempts: 1),
      inner: MockClient(handler ?? defaultHandler),
    );
    final monitor = FakeConnectivityMonitor(connectivity);
    final router = GoRouter(
      initialLocation: '/live',
      routes: [
        GoRoute(
          path: '/live',
          builder: (context, state) => const LiveOpsScreen(),
        ),
        GoRoute(
          path: '/moderation',
          builder: (context, state) =>
              const Scaffold(body: Center(child: Text('Moderation Route'))),
        ),
      ],
    );

    return ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        offlineStoreProvider.overrideWithValue(InMemoryOfflineStore()),
        connectivityMonitorProvider.overrideWithValue(monitor),
        connectivityProvider.overrideWith((_) => Stream.value(connectivity)),
        clockProvider.overrideWithValue(
          FakeClock(DateTime.utc(2026, 11, 30, 13, 0)),
        ),
        appConfigProvider.overrideWith(
          () => _FakeAppConfigController(testConfig),
        ),
        if (urlLauncher != null)
          siblingAppLauncherProvider.overrideWithValue(
            SiblingAppLauncher(launcher: urlLauncher),
          ),
      ],
      child: MediaQuery(
        data: MediaQueryData(size: surfaceSize),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
  }

  group('LiveOpsModule', () {
    test('exposes ungated /live route and Live Ops destination', () {
      final module = LiveOpsModule();
      expect(module.id, 'live_ops');
      expect(module.flagKey, isNull);
      expect(module.destinations, hasLength(1));
      final dest = module.destinations.first;
      expect(dest.route, '/live');
      expect(dest.label, 'Live Ops');
      expect(dest.icon, Icons.bolt_outlined);
      expect(dest.selectedIcon, Icons.bolt);
    });
  });

  group('LiveOpsScreen', () {
    testWidgets('renders phone layout, LIVE status, and streamer badge', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      expect(find.text('Live Ops'), findsOneWidget);
      expect(find.text('PixelPenguin Live'), findsOneWidget);
      expect(find.text('Streamer'), findsOneWidget);
      expect(find.byKey(const Key('stream_status_pill')), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('rtmps://live.twitch.tv'), findsOneWidget);
      expect(find.text('Moderation Attention Needed'), findsOneWidget);
    });

    testWidgets('renders tablet 2-column layout and switches community', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(960, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness(surfaceSize: const Size(960, 800)));
      await tester.pumpAndSettle();

      expect(find.byType(VerticalDivider), findsOneWidget);
      expect(find.text('Streamer'), findsOneWidget);

      await tester.tap(find.byKey(const Key('community_switcher_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PenguinTech Engineering').last);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(Chip),
          matching: find.text('Community'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('confirms and sends Force Cut mutation', (tester) async {
      final recordedPaths = <String>[];
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          handler: (req) => defaultHandler(req, recordedPaths: recordedPaths),
        ),
      );
      await tester.pumpAndSettle();

      final switchFinder = find.byKey(
        const Key('force_cut_switch_dest-twitch-1'),
      );
      await tester.ensureVisible(switchFinder);
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(find.text('Engage Force Cut?'), findsOneWidget);
      await tester.tap(find.text('Engage Force Cut'));
      await tester.pumpAndSettle();

      expect(
        recordedPaths.any((p) => p.contains('PUT') && p.contains('force-cut')),
        isTrue,
      );
      expect(find.text('Force Cut engaged for twitch.'), findsOneWidget);
    });

    testWidgets('Force Cut fails loudly on server error', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          handler: (req) => defaultHandler(req, forceCutError: true),
        ),
      );
      await tester.pumpAndSettle();

      final switchFinder = find.byKey(
        const Key('force_cut_switch_dest-twitch-1'),
      );
      await tester.ensureVisible(switchFinder);
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Engage Force Cut'));
      await tester.pumpAndSettle();

      expect(
        find.text('Server error. Please try again later.'),
        findsOneWidget,
      );
    });

    testWidgets('Force Cut fails loudly when offline', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(connectivity: ConnectivityStatus.offline),
      );
      await tester.pumpAndSettle();

      final switchFinder = find.byKey(
        const Key('force_cut_switch_dest-twitch-1'),
      );
      await tester.ensureVisible(switchFinder);
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Engage Force Cut'));
      await tester.pumpAndSettle();

      expect(
        find.text('Offline: cannot change Force Cut while disconnected.'),
        findsOneWidget,
      );
    });

    testWidgets('tapping misbehavior banner navigates to /moderation', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('misbehavior_alert_banner')));
      await tester.pumpAndSettle();

      expect(find.text('Moderation Route'), findsOneWidget);
    });

    testWidgets('Quick Actions: broadcast, shoutout creator, AI chatter', (
      tester,
    ) async {
      final recordedPaths = <String>[];
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          handler: (req) => defaultHandler(req, recordedPaths: recordedPaths),
        ),
      );
      await tester.pumpAndSettle();

      // Broadcast announcement
      final broadcastBtn = find.byKey(const Key('quick_broadcast_button'));
      await tester.ensureVisible(broadcastBtn);
      await tester.tap(broadcastBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('announcement_title_field')),
        'Stream Starting',
      );
      await tester.enterText(
        find.byKey(const Key('announcement_content_field')),
        'Live now!',
      );
      await tester.tap(find.byKey(const Key('announcement_submit_button')));
      await tester.pumpAndSettle();

      expect(
        recordedPaths.any(
          (p) => p.endsWith('/announcements') && p.startsWith('POST'),
        ),
        isTrue,
      );
      expect(
        recordedPaths.any((p) => p.endsWith('/announcements/77/publish')),
        isTrue,
      );
      expect(
        recordedPaths.any((p) => p.endsWith('/announcements/77/broadcast')),
        isTrue,
      );

      // Shoutout creator
      final shoutoutBtn = find.byKey(const Key('quick_shoutout_button'));
      await tester.ensureVisible(shoutoutBtn);
      await tester.tap(shoutoutBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('shoutout_username_field')),
        'cozy_coder',
      );
      await tester.tap(find.byKey(const Key('shoutout_submit_button')));
      await tester.pumpAndSettle();

      expect(
        recordedPaths.any(
          (p) => p.endsWith('/shoutout/creators') && p.startsWith('POST'),
        ),
        isTrue,
      );

      // AI Chatter toggle
      final aiSwitch = find.byKey(const Key('ai_chatter_switch'));
      await tester.ensureVisible(aiSwitch);
      await tester.tap(aiSwitch);
      await tester.pumpAndSettle();

      expect(
        recordedPaths.any(
          (p) => p.endsWith('/ai-chatter/config') && p.startsWith('PUT'),
        ),
        isTrue,
      );
    });

    testWidgets('shows neutral message when AI Chatter is unavailable', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          handler: (req) => defaultHandler(req, aiChatterUnavailable: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('AI Chatter'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ai_chatter_switch')), findsNothing);
      expect(
        find.text('AI Chatter unavailable for this community.'),
        findsOneWidget,
      );
    });

    testWidgets('sibling app handoff launches Gazer and Waddles via launcher', (
      tester,
    ) async {
      final launcher = _RecordingUrlLauncher(succeedOn: (_) => true);
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness(urlLauncher: launcher));
      await tester.pumpAndSettle();

      final gazerBtn = find.byKey(const Key('handoff_gazer_button'));
      await tester.ensureVisible(gazerBtn);
      await tester.tap(gazerBtn);
      await tester.pumpAndSettle();

      final waddlesBtn = find.byKey(const Key('handoff_waddles_button'));
      await tester.ensureVisible(waddlesBtn);
      await tester.tap(waddlesBtn);
      await tester.pumpAndSettle();

      expect(
        launcher.launchedUris.map((u) => u.scheme),
        containsAll(['io.penguintech.gazer', 'io.penguintech.waddles']),
      );
    });

    testWidgets('filters live activity and opens UserReputationSheet on tap', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(520, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness(surfaceSize: const Size(520, 900)));
      await tester.pumpAndSettle();

      final eventTile = find.byKey(const Key('live_event_101'));
      await tester.ensureVisible(eventTile);
      await tester.tap(eventTile);
      await tester.pumpAndSettle();

      expect(find.byType(UserReputationSheet), findsOneWidget);
      expect(find.text('mod_alex'), findsWidgets);
    });
  });
}
