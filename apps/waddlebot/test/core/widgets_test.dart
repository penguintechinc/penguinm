import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:waddlebot/core/models/models.dart';
import 'package:waddlebot/core/waddlebot_providers.dart';
import 'package:waddlebot/core/widgets/platform_badge.dart';
import 'package:waddlebot/core/widgets/reputation_badge.dart';
import 'package:waddlebot/core/widgets/user_reputation_sheet.dart';

import '../fixtures/waddlebot_fixtures.dart';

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

  Widget wrapWithProviders({
    required Widget child,
    required Future<http.Response> Function(http.Request) handler,
    ConnectivityStatus connectivity = ConnectivityStatus.online,
  }) {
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
        offlineStoreProvider.overrideWithValue(InMemoryOfflineStore()),
        connectivityMonitorProvider.overrideWithValue(monitor),
        connectivityProvider.overrideWith((_) => Stream.value(connectivity)),
        clockProvider.overrideWithValue(
          FakeClock(DateTime.utc(2026, 11, 30, 13, 0)),
        ),
        appConfigProvider.overrideWith(
          () => _FakeAppConfigController(testConfig),
        ),
        activeCommunityProvider.overrideWithValue(
          WaddleBotFixtures.communities().first,
        ),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    );
  }

  group('PlatformBadge', () {
    testWidgets('renders compact and full badges for all platforms', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  for (final p in ChatPlatform.values) ...[
                    PlatformBadge(platform: p),
                    PlatformBadge(platform: p, compact: true),
                  ],
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Twitch'), findsOneWidget);
      expect(find.text('YouTube'), findsOneWidget);
      expect(find.text('Discord'), findsOneWidget);
      expect(find.text('Kick'), findsOneWidget);
      expect(find.text('Waddles'), findsOneWidget);
      expect(find.text('Slack'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
    });
  });

  group('ReputationBadge', () {
    testWidgets('renders score, tier, and floor warning icons', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ReputationBadge(score: 820),
                ReputationBadge(score: 760),
                ReputationBadge(score: 700),
                ReputationBadge(score: 600, belowSoftBanFloor: true),
                ReputationBadge(score: 340, belowHardBanFloor: true),
              ],
            ),
          ),
        ),
      );

      expect(find.text('820'), findsOneWidget);
      expect(find.text('Exceptional'), findsOneWidget);
      expect(find.text('340'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(find.byIcon(Icons.gpp_bad_rounded), findsOneWidget);
    });
  });

  group('UserReputationSheet', () {
    testWidgets(
      'adjusts score, clears soft ban, and removes member with confirmation',
      (tester) async {
        final calls = <String>[];
        var closed = false;

        await tester.pumpWidget(
          wrapWithProviders(
            handler: (req) async {
              calls.add('${req.method} ${req.url.path}');
              return switch ((req.method, req.url.path)) {
                ('GET', '/api/v1/admin/$cid/reputation/history') =>
                  http.Response(
                    jsonEncode({
                      'entries': WaddleBotFixtures.reputationHistoryJson(),
                    }),
                    200,
                  ),
                ('PUT', '/api/v1/admin/$cid/members/14/reputation') =>
                  http.Response(
                    jsonEncode({
                      'reputation': ReputationScore.fromScore(315),
                      'score': 315,
                    }),
                    200,
                  ),
                ('DELETE', '/api/v1/admin/$cid/reputation/soft-bans/14') =>
                  http.Response(jsonEncode({'success': true}), 200),
                ('DELETE', '/api/v1/admin/$cid/members/14') => http.Response(
                  jsonEncode({'success': true}),
                  200,
                ),
                _ => http.Response('Not found', 404),
              };
            },
            child: UserReputationSheet(
              communityId: cid,
              subject: const ReputationSubject(
                userId: 14,
                displayName: 'spam_bot_99',
                platform: ChatPlatform.twitch,
                score: 340,
                tier: 'Poor',
                role: 'member',
                isSoftBanned: true,
                belowSoftBanFloor: true,
                belowHardBanFloor: true,
              ),
              onClose: () => closed = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('spam_bot_99'), findsOneWidget);
        expect(find.text('Soft-banned'), findsOneWidget);
        expect(find.text('Score is below the hard-ban floor.'), findsOneWidget);

        await tester.tap(find.text('-25'));
        await tester.pumpAndSettle();
        expect(calls, contains('PUT /api/v1/admin/$cid/members/14/reputation'));

        await tester.tap(find.text('Clear Soft-Ban'));
        await tester.pumpAndSettle();
        expect(
          calls,
          contains('DELETE /api/v1/admin/$cid/reputation/soft-bans/14'),
        );

        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();
        expect(find.text('Remove spam_bot_99?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
        await tester.pumpAndSettle();
        expect(calls, contains('DELETE /api/v1/admin/$cid/members/14'));
        expect(closed, isTrue);
      },
    );

    testWidgets('fails loudly when offline on destructive actions', (
      tester,
    ) async {
      final calls = <String>[];

      await tester.pumpWidget(
        wrapWithProviders(
          connectivity: ConnectivityStatus.offline,
          handler: (req) async {
            calls.add('${req.method} ${req.url.path}');
            return http.Response(jsonEncode({'entries': <Object?>[]}), 200);
          },
          child: const UserReputationSheet(
            communityId: cid,
            subject: ReputationSubject(
              userId: 14,
              displayName: 'spam_bot_99',
              score: 340,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('-50'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'You are offline. Moderation actions require an active connection.',
        ),
        findsWidgets,
      );
      expect(calls.where((c) => c.startsWith('PUT ')), isEmpty);
    });

    testWidgets(
      'resolves member by username, applies soft-ban, changes role, and sets custom score via showUserReputationSheet',
      (tester) async {
        final calls = <String>[];
        final member = CommunityMember.fromJson(
          WaddleBotFixtures.membersJson().first,
        );
        final subjectFromMember = ReputationSubject.fromMember(
          member,
          policy: ReputationPolicyConfig.fromJson(
            WaddleBotFixtures.reputationConfigJson(),
          ),
        );
        expect(subjectFromMember.userId, 11);

        await tester.pumpWidget(
          wrapWithProviders(
            handler: (req) async {
              calls.add('${req.method} ${req.url.path}');
              return switch ((req.method, req.url.path)) {
                ('GET', '/api/v1/admin/$cid/members') => http.Response(
                  jsonEncode({
                    'members': [WaddleBotFixtures.membersJson().first],
                    'pagination': {
                      'page': 1,
                      'limit': 25,
                      'total': 1,
                      'totalPages': 1,
                    },
                  }),
                  200,
                ),
                ('GET', '/api/v1/admin/$cid/reputation/history') =>
                  http.Response(
                    jsonEncode({
                      'entries': WaddleBotFixtures.reputationHistoryJson(),
                    }),
                    200,
                  ),
                ('PUT', '/api/v1/admin/$cid/reputation/soft-bans/11') =>
                  http.Response(jsonEncode({'success': true}), 200),
                ('PUT', '/api/v1/admin/$cid/members/11/role') => http.Response(
                  jsonEncode({'success': true}),
                  200,
                ),
                ('PUT', '/api/v1/admin/$cid/members/11/reputation') =>
                  http.Response(
                    jsonEncode({
                      'reputation': {
                        'score': 720,
                        'label': 'Good',
                        'shortLabel': 'Good',
                        'tierMin': 670,
                        'tierMax': 739,
                      },
                    }),
                    200,
                  ),
                _ => http.Response('Not found', 404),
              };
            },
            child: Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () => showUserReputationSheet(
                  context,
                  ref,
                  communityId: cid,
                  subject: const ReputationSubject(
                    displayName: 'cozy_coder',
                    platform: ChatPlatform.twitch,
                  ),
                ),
                child: const Text('Open Sheet'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Sheet'));
        await tester.pumpAndSettle();

        expect(find.text('cozy_coder'), findsOneWidget);
        expect(calls, contains('GET /api/v1/admin/$cid/members'));

        await tester.tap(find.text('Soft-Ban'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Soft-Ban 1 hour'));
        await tester.pumpAndSettle();
        expect(
          calls,
          contains('PUT /api/v1/admin/$cid/reputation/soft-bans/11'),
        );

        await tester.tap(find.text('Change Role'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Role: Moderator'));
        await tester.pumpAndSettle();
        expect(calls, contains('PUT /api/v1/admin/$cid/members/11/role'));

        await tester.tap(find.text('Custom Score'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Score (300–850)'),
          '720',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
        await tester.pumpAndSettle();
        expect(calls, contains('PUT /api/v1/admin/$cid/members/11/reputation'));

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Custom Score'), findsNothing);
      },
    );
  });
}
