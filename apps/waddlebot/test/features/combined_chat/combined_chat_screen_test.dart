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
import 'package:waddlebot/core/models/models.dart';
import 'package:waddlebot/core/waddlebot_providers.dart';
import 'package:waddlebot/core/widgets/user_reputation_sheet.dart';
import 'package:waddlebot/features/combined_chat/combined_chat_module.dart';
import 'package:waddlebot/features/combined_chat/combined_chat_screen.dart';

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

  Widget wrapChatScreen({
    required Future<http.Response> Function(http.Request) handler,
    CommunitySummary? community,
    bool includeCommunity = true,
    Size viewportSize = const Size(400, 800),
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
      initialLocation: '/chat',
      routes: [
        GoRoute(
          path: '/chat',
          builder: (_, _) => const Scaffold(body: CombinedChatScreen()),
        ),
        GoRoute(
          path: '/live',
          builder: (_, _) => const Scaffold(body: Text('Live Picker')),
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
          FakeClock(DateTime.utc(2026, 11, 30, 13, 30)),
        ),
        appConfigProvider.overrideWith(
          () => _FakeAppConfigController(testConfig),
        ),
        activeCommunityProvider.overrideWithValue(activeCommunity),
      ],
      child: MediaQuery(
        data: MediaQueryData(size: viewportSize),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
  }

  Future<http.Response> defaultHandler(http.Request req) async {
    return switch ((req.method, req.url.path)) {
      ('GET', '/api/v1/community/$cid/chat/channels') => http.Response(
        jsonEncode({'channels': WaddleBotFixtures.chatChannelsJson()}),
        200,
      ),
      ('GET', '/api/v1/community/$cid/chat/history') => http.Response(
        jsonEncode({
          'messages': WaddleBotFixtures.chatMessagesJson(),
          'has_more': false,
        }),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/members') => http.Response(
        jsonEncode({
          'members': WaddleBotFixtures.membersJson(),
          'pagination': {'page': 1, 'limit': 25, 'total': 4, 'totalPages': 1},
        }),
        200,
      ),
      ('GET', '/api/v1/admin/$cid/reputation/history') => http.Response(
        jsonEncode({'entries': WaddleBotFixtures.reputationHistoryJson()}),
        200,
      ),
      _ => http.Response(jsonEncode({'error': 'not found'}), 404),
    };
  }

  group('CombinedChatModule', () {
    test('exposes expected metadata, flagKey, route, and destination', () {
      const module = CombinedChatModule();
      expect(module.id, 'combined_chat');
      expect(module.flagKey, 'waddlebot.waddlebot.combined_chat');
      expect(module.destinations, hasLength(1));
      final dest = module.destinations.first;
      expect(dest.route, '/chat');
      expect(dest.label, 'Multi-Chat');
      expect(dest.icon, Icons.chat_bubble_outline);
      expect(dest.selectedIcon, Icons.chat_bubble);
    });
  });

  group('CombinedChatScreen', () {
    testWidgets('shows empty community prompt and navigates to /live', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapChatScreen(handler: defaultHandler, includeCommunity: false),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('No community selected'), findsOneWidget);
      await tester.tap(find.text('Pick Community'));
      await tester.pumpAndSettle();

      expect(find.text('Live Picker'), findsOneWidget);
    });

    testWidgets(
      'toggles between Combined and Channels mode and passes channelName',
      (tester) async {
        final historyQueries = <Map<String, String>>[];

        await tester.pumpWidget(
          wrapChatScreen(
            handler: (req) async {
              if (req.url.path == '/api/v1/community/$cid/chat/history') {
                historyQueries.add(req.url.queryParameters);
              }
              return defaultHandler(req);
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(historyQueries, isNotEmpty);
        expect(historyQueries.first.containsKey('channelName'), isFalse);
        expect(find.text('Audio levels sound crisp today!'), findsOneWidget);

        await tester.tap(find.text('Channels'));
        await tester.pumpAndSettle();

        expect(historyQueries.last['channelName'], 'live-chat');

        await tester.tap(find.text('#mod-log'));
        await tester.pumpAndSettle();

        expect(historyQueries.last['channelName'], 'mod-log');
      },
    );

    testWidgets('filters combined messages with platform FilterChips', (
      tester,
    ) async {
      await tester.pumpWidget(wrapChatScreen(handler: defaultHandler));
      await tester.pumpAndSettle();

      expect(find.text('Audio levels sound crisp today!'), findsOneWidget);
      expect(find.text('Hyped for the boss rush!'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilterChip, 'Twitch'));
      await tester.pumpAndSettle();

      expect(find.text('Audio levels sound crisp today!'), findsOneWidget);
      expect(find.text('Hyped for the boss rush!'), findsNothing);

      await tester.tap(find.widgetWithText(FilterChip, 'All'));
      await tester.pumpAndSettle();

      expect(find.text('Hyped for the boss rush!'), findsOneWidget);
    });

    testWidgets(
      'paginates older messages with before cursor without duplicates',
      (tester) async {
        final beforeParams = <String?>[];

        await tester.pumpWidget(
          wrapChatScreen(
            handler: (req) async {
              if (req.url.path == '/api/v1/community/$cid/chat/history') {
                final before = req.url.queryParameters['before'];
                beforeParams.add(before);
                if (before == null) {
                  return http.Response(
                    jsonEncode({
                      'messages': WaddleBotFixtures.chatMessagesJson(),
                      'has_more': true,
                    }),
                    200,
                  );
                }
                return http.Response(
                  jsonEncode({
                    'messages': [
                      {
                        'id': 500,
                        'community_id': cid,
                        'channel_name': 'live-chat',
                        'sender_id': 11,
                        'sender_platform': 'twitch',
                        'sender_username': 'cozy_coder',
                        'content': 'Earlier pre-show message!',
                        'message_type': 'message',
                        'created_at': '2026-11-30T13:10:00Z',
                      },
                      // Duplicate of 501 should be ignored.
                      WaddleBotFixtures.chatMessagesJson().first,
                    ],
                    'has_more': false,
                  }),
                  200,
                );
              }
              return defaultHandler(req);
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Load older messages'), findsOneWidget);
        await tester.tap(find.text('Load older messages'));
        await tester.pumpAndSettle();

        expect(beforeParams, [null, '2026-11-30T13:16:00.000Z']);
        expect(find.text('Earlier pre-show message!'), findsOneWidget);
        expect(find.text('Audio levels sound crisp today!'), findsOneWidget);
        expect(find.text('Load older messages'), findsNothing);
      },
    );

    testWidgets('tapping a sender opens UserReputationSheet on phone', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapChatScreen(
          handler: defaultHandler,
          viewportSize: const Size(400, 800),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Audio levels sound crisp today!'));
      await tester.pumpAndSettle();

      expect(find.byType(UserReputationSheet), findsOneWidget);
      expect(find.text('cozy_coder'), findsWidgets);
    });

    testWidgets('tapping a sender populates right inspector pane on tablet', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        wrapChatScreen(
          handler: defaultHandler,
          viewportSize: const Size(1100, 800),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Tap any message or sender to inspect'),
        findsOneWidget,
      );
      expect(find.byType(UserReputationSheet), findsNothing);

      await tester.tap(find.text('Audio levels sound crisp today!'));
      await tester.pumpAndSettle();

      expect(find.byType(UserReputationSheet), findsOneWidget);
    });

    testWidgets('renders ErrorView on failure and retries successfully', (
      tester,
    ) async {
      var shouldFail = true;

      await tester.pumpWidget(
        wrapChatScreen(
          handler: (req) async {
            if (req.url.path == '/api/v1/community/$cid/chat/history' &&
                shouldFail) {
              return http.Response(
                jsonEncode({'error': 'server failure'}),
                500,
              );
            }
            return defaultHandler(req);
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
      shouldFail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Audio levels sound crisp today!'), findsOneWidget);
    });
  });
}
