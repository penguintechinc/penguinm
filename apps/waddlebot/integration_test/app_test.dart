import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_app_shell/testing.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_flags/penguin_flags.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_telemetry/penguin_telemetry.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_update/penguin_update.dart';
import 'package:waddlebot/core/waddlebot_providers.dart';
import 'package:waddlebot/core/waddlebot_repository.dart';
import 'package:waddlebot/manifest.dart';

import '../test/fixtures/waddlebot_fixtures.dart';

/// In-memory [SessionStore] for integration tests, avoiding
/// `flutter_secure_storage` platform channels.
class _InMemorySessionStore extends SessionStore {
  Session? _stored;

  @override
  Future<Session?> load() async => _stored;

  @override
  Future<void> save(Session session) async {
    _stored = session;
  }

  @override
  Future<void> clear() async {
    _stored = null;
  }
}

Session _testSession() => Session(
  accessToken: 'integration-test-jwt',
  expiresAt: DateTime.now().add(const Duration(hours: 1)),
  claims: JwtClaims.fromJson(const {
    'sub': 'user-uuid-1',
    'tenant': 'tenant-uuid-1',
    'scope': 'communities:read communities:write admin:read admin:write',
  }),
);

http.Response _jsonOk(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: const {'content-type': 'application/json'},
);

Future<http.Response> _happyHandler(http.Request req) async {
  const cid = WaddleBotFixtures.streamerCommunityId;
  return switch ((req.method, req.url.path)) {
    ('GET', '/api/v1/platform/communities') => _jsonOk({
      'communities': WaddleBotFixtures.communitiesJson(),
    }),
    ('GET', '/api/v1/admin/$cid/connected-platforms') => _jsonOk({
      'connectedPlatforms': WaddleBotFixtures.connectedPlatformsJson(),
    }),
    ('GET', '/api/v1/admin/$cid/streams/status') => _jsonOk({
      'status': WaddleBotFixtures.streamStatusJson(),
    }),
    ('GET', '/api/v1/admin/$cid/streams/destinations') => _jsonOk({
      'destinations': WaddleBotFixtures.streamDestinationsJson(),
    }),
    ('GET', '/api/v1/community/$cid/live-activity') => _jsonOk({
      'events': WaddleBotFixtures.liveBotEventsJson(),
    }),
    ('GET', '/api/v1/community/$cid/chat/channels') => _jsonOk({
      'channels': WaddleBotFixtures.chatChannelsJson(),
    }),
    ('GET', '/api/v1/community/$cid/chat/history') => _jsonOk({
      'messages': WaddleBotFixtures.chatMessagesJson(),
      'has_more': false,
    }),
    ('GET', '/api/v1/admin/$cid/reputation/at-risk') => _jsonOk({
      'members': WaddleBotFixtures.atRiskMembersJson(),
    }),
    ('GET', '/api/v1/admin/$cid/reputation/soft-bans') => _jsonOk({
      'softBans': WaddleBotFixtures.softBansJson(),
    }),
    ('GET', '/api/v1/admin/$cid/members') => _jsonOk({
      'members': WaddleBotFixtures.membersJson(),
      'pagination': {'page': 1, 'limit': 25, 'total': 4, 'totalPages': 1},
    }),
    ('GET', '/api/v1/admin/$cid/reputation/config') => _jsonOk(
      WaddleBotFixtures.reputationConfigJson(),
    ),
    ('GET', '/api/v1/admin/$cid/reputation/history') => _jsonOk({
      'entries': WaddleBotFixtures.reputationHistoryJson(),
    }),
    ('GET', '/api/v1/admin/$cid/interaction/channels') => _jsonOk({
      'channels': WaddleBotFixtures.interactionChannelsJson(),
    }),
    ('GET', final p)
        when p.startsWith('/api/v1/admin/$cid/interaction/channels/') &&
            p.endsWith('/permissions') =>
      _jsonOk({
        'overrides': [
          {
            'id': 1,
            'hub_channel_id': 1,
            'community_role_id': 3,
            'role_name': 'member',
            'deny_scopes': ['channels:view'],
            'grant_scopes': <String>[],
          },
        ],
      }),
    ('GET', '/api/v1/community/$cid/interact/forum/1/posts') => _jsonOk({
      'posts': WaddleBotFixtures.staffForumPostsJson(),
    }),
    ('GET', '/api/v1/community/$cid/interact/forum/1/posts/201') => _jsonOk({
      'post': WaddleBotFixtures.staffForumPostsJson().first,
    }),
    ('GET', '/api/v1/admin/$cid/interaction/roles') => _jsonOk({
      'roles': WaddleBotFixtures.communityRolesJson(),
    }),
    ('GET', '/api/v1/admin/$cid/modules') => _jsonOk({
      'modules': WaddleBotFixtures.botModulesJson(),
    }),
    ('GET', '/api/v1/admin/$cid/commands') => _jsonOk({
      'commands': WaddleBotFixtures.botCommandsJson(),
    }),
    ('GET', '/api/v1/admin/$cid/shoutout/config') => _jsonOk({
      'config': WaddleBotFixtures.shoutoutConfigJson(),
    }),
    ('GET', '/api/v1/admin/$cid/shoutout/creators') => _jsonOk({
      'creators': WaddleBotFixtures.shoutoutCreatorsJson(),
    }),
    ('GET', '/api/v1/admin/$cid/shoutout/history') => _jsonOk({
      'history': WaddleBotFixtures.shoutoutHistoryJson(),
    }),
    ('GET', '/api/v1/admin/$cid/ai-chatter/config') => _jsonOk({
      'config': WaddleBotFixtures.aiChatterConfigJson(),
    }),
    ('GET', '/api/v1/admin/$cid/settings') => _jsonOk({
      'settings': WaddleBotFixtures.communitySettingsJson(),
    }),
    ('GET', '/api/v1/admin/$cid/announcements') => _jsonOk({
      'data': WaddleBotFixtures.announcementsJson(),
    }),
    ('GET', '/api/v1/admin/$cid/polls') => _jsonOk({
      'polls': WaddleBotFixtures.pollsJson(),
    }),
    _ => http.Response('Not found', 404),
  };
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('WaddleBot integration tests', () {
    testWidgets(
      'signs in, loads Live Ops, navigates all 5 modules, and records startup histogram',
      semanticsEnabled: false,
      (WidgetTester tester) async {
        final config = AppConfig(
          productKey: 'waddlebot',
          appVersion: appVersion,
          environment: PenguinEnvironment.prealpha,
          apiBaseUrl: Uri.parse('https://api.waddles.test'),
          licenseServerUrl: 'https://license.penguintech.io',
        );
        final manifest = buildManifestFor(config: config);

        final authBackend = FakeAuthBackend()
          ..queueLogin(Result.ok(_testSession()));
        final exporter = InMemoryTelemetryExporter();
        const enabledFlags = <String, Object?>{
          'waddlebot.waddlebot.combined_chat': true,
          'waddlebot.waddlebot.moderation': true,
          'waddlebot.waddlebot.staff_chat': true,
          'waddlebot.waddlebot.bot_controls': true,
        };
        final flagCache = InMemoryFlagCache(
          initial: CachedFlags(
            flags: enabledFlags,
            tier: 'enterprise',
            lastFetched: DateTime.utc(2026, 11, 30, 12, 0),
          ),
        );
        // Also verify FakeFlagSource contract alongside the seeded cache.
        final flagSource = FakeFlagSource(
          initialResult: const Result.ok(enabledFlags),
        );
        final sourceFetch = await flagSource.fetch(distinctId: 'waddlebot');
        expect(sourceFetch.isOk, isTrue);

        final boot = await Bootstrap.run(
          manifest,
          services: ShellServices(
            authBackend: authBackend,
            connectivityMonitor: FakeConnectivityMonitor(),
            telemetryExporter: exporter,
            flagCache: flagCache,
          ),
          overrides: [
            sessionStoreProvider.overrideWithValue(_InMemorySessionStore()),
            updateCheckerProvider.overrideWithValue(FakeUpdateChecker()),
            offlineStoreProvider.overrideWithValue(InMemoryOfflineStore()),
            waddlebotRepositoryProvider.overrideWith((ref) {
              final api = PenguinApiClient(
                config: config,
                tokens: ref.watch(authControllerProvider.notifier),
                retry: const RetryPolicy(maxAttempts: 1),
                inner: MockClient(_happyHandler),
              );
              return WaddleBotRepository(
                api,
                logger: ref.watch(loggerProvider),
                metrics: ref.watch(metricsSinkProvider),
                traces: ref.watch(traceSinkProvider),
                apiBaseUrl: config.apiBaseUrl,
              );
            }),
          ],
        );

        await pumpPenguinApp(tester, manifest, overrides: boot.overrides);
        await tester.pumpAndSettle();

        // Unauthenticated initially -> hosted login screen.
        expect(find.text('Continue to sign in'), findsOneWidget);
        await tester.tap(find.text('Continue to sign in'));
        await tester.pumpAndSettle();

        // Redirects to /live (Live Ops).
        expect(find.text('Live Ops'), findsWidgets);
        expect(find.text('PixelPenguin Live'), findsWidgets);

        // Navigate across Multi-Chat, Moderation, Staff Chat, Bot Controls.
        for (final label in const [
          'Multi-Chat',
          'Moderation',
          'Staff Chat',
          'Bot Controls',
        ]) {
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
          expect(find.text(label), findsWidgets);
        }

        // Flush and shut down telemetry before test exits (cancels export timer).
        final probe = tester.element(find.byType(PenguinApp));
        final container = ProviderScope.containerOf(probe);
        final telemetry = container.read(telemetryProvider);
        await telemetry.flush();
        await telemetry.shutdown();

        exporter.expectHistogram(StandardMetrics.appStartupDuration);
      },
    );
  });
}
