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
import 'package:waddlebot/core/widgets/user_reputation_sheet.dart';
import 'package:waddlebot/features/moderation/moderation_module.dart';
import 'package:waddlebot/features/moderation/moderation_screen.dart';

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

  http.Response jsonResponse(Object body, {int statusCode = 200}) {
    return http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json'},
    );
  }

  Future<http.Response> defaultHandler(http.Request request) async {
    final path = request.url.path;
    if (path == '/api/v1/platform/communities') {
      return jsonResponse({'communities': WaddleBotFixtures.communitiesJson()});
    }
    if (path == '/api/v1/admin/$cid/reputation/at-risk') {
      return jsonResponse({'members': WaddleBotFixtures.atRiskMembersJson()});
    }
    if (path == '/api/v1/admin/$cid/reputation/soft-bans') {
      return jsonResponse({'softBans': WaddleBotFixtures.softBansJson()});
    }
    if (path == '/api/v1/admin/$cid/members') {
      final search = request.url.queryParameters['search']?.toLowerCase();
      final role = request.url.queryParameters['role'];
      var members = WaddleBotFixtures.membersJson();
      if (search != null && search.isNotEmpty) {
        members = members
            .where(
              (m) => (m['username'] as String).toLowerCase().contains(search),
            )
            .toList();
      }
      if (role != null && role.isNotEmpty) {
        members = members.where((m) => m['role'] == role).toList();
      }
      return jsonResponse({
        'members': members,
        'pagination': {
          'page': 1,
          'limit': 25,
          'total': members.length,
          'totalPages': 1,
        },
      });
    }
    if (path == '/api/v1/admin/$cid/reputation/config') {
      return jsonResponse(WaddleBotFixtures.reputationConfigJson());
    }
    if (path == '/api/v1/admin/$cid/reputation/history') {
      return jsonResponse({
        'entries': WaddleBotFixtures.reputationHistoryJson(),
      });
    }
    if (path == '/api/v1/admin/$cid/interaction/roles') {
      return jsonResponse({'roles': WaddleBotFixtures.communityRolesJson()});
    }
    return jsonResponse({'error': 'not found: $path'}, statusCode: 404);
  }

  Widget wrapModeration({
    Future<http.Response> Function(http.Request)? handler,
    CommunitySummary? activeCommunity,
    bool overrideActiveCommunity = false,
    List<CommunitySummary>? communitiesOverride,
    Size size = const Size(430, 860),
    GoRouter? router,
  }) {
    final api = PenguinApiClient(
      config: testConfig,
      tokens: FakeTokenProvider(initialToken: 'test-jwt'),
      retry: const RetryPolicy(maxAttempts: 1),
      inner: MockClient(handler ?? defaultHandler),
    );
    final monitor = FakeConnectivityMonitor(ConnectivityStatus.online);

    return ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        offlineStoreProvider.overrideWithValue(InMemoryOfflineStore()),
        connectivityMonitorProvider.overrideWithValue(monitor),
        connectivityProvider.overrideWith(
          (_) => Stream.value(ConnectivityStatus.online),
        ),
        clockProvider.overrideWithValue(
          FakeClock(DateTime.utc(2026, 11, 30, 13, 0)),
        ),
        appConfigProvider.overrideWith(
          () => _FakeAppConfigController(testConfig),
        ),
        if (communitiesOverride != null)
          communitiesProvider.overrideWith((_) async => communitiesOverride),
        if (overrideActiveCommunity)
          activeCommunityProvider.overrideWithValue(activeCommunity)
        else if (communitiesOverride == null)
          activeCommunityProvider.overrideWithValue(
            WaddleBotFixtures.communities().first,
          ),
      ],
      child: MediaQuery(
        data: MediaQueryData(size: size),
        child: router != null
            ? MaterialApp.router(routerConfig: router)
            : const MaterialApp(home: ModerationScreen()),
      ),
    );
  }

  group('ModerationModule', () {
    test('exposes required id, flagKey, route, and destination metadata', () {
      final module = ModerationModule();
      expect(module.id, 'moderation');
      expect(module.flagKey, 'waddlebot.waddlebot.moderation');
      expect(module.destinations, hasLength(1));
      final dest = module.destinations.first;
      expect(dest.route, '/moderation');
      expect(dest.label, 'Moderation');
      expect(dest.icon, Icons.shield_outlined);
      expect(dest.selectedIcon, Icons.shield);
      expect(module.providerOverrides, isEmpty);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final routeProbe = Provider<List<RouteBase>>((ref) => module.routes(ref));
      final routes = container.read(routeProbe);
      expect(routes, hasLength(1));
      final goRoute = routes.first as GoRoute;
      expect(goRoute.path, '/moderation');
    });

    test('init completes cleanly', () async {
      final module = ModerationModule();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final refProbe = Provider<Ref>((ref) => ref);
      await expectLater(module.init(container.read(refProbe)), completes);
    });
  });

  group('ModerationScreen empty & error community guards', () {
    testWidgets('shows empty community guard with Go to Live navigation', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/moderation',
        routes: [
          GoRoute(
            path: '/moderation',
            builder: (_, _) => const ModerationScreen(),
          ),
          GoRoute(
            path: '/live',
            builder: (_, _) => const Scaffold(body: Text('Live Destination')),
          ),
        ],
      );

      await tester.pumpWidget(
        wrapModeration(
          communitiesOverride: const [],
          overrideActiveCommunity: true,
          activeCommunity: null,
          router: router,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'No active community selected. Connect or select a community on Live first.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Go to Live'));
      await tester.pumpAndSettle();
      expect(find.text('Live Destination'), findsOneWidget);
    });

    testWidgets('shows error view when communities fail to load', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapModeration(
          handler: (req) async =>
              jsonResponse({'error': 'down'}, statusCode: 500),
          overrideActiveCommunity: true,
          activeCommunity: null,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  group('ModerationScreen tabs on phone', () {
    testWidgets(
      'At-Risk tab sorts lowest score first, shows floor pills, and quick soft-bans',
      (tester) async {
        final requests = <String>[];
        // Reverse order in response to verify client-side ascending score sort.
        final reversedAtRisk = WaddleBotFixtures.atRiskMembersJson().reversed
            .toList();

        await tester.pumpWidget(
          wrapModeration(
            handler: (req) async {
              requests.add('${req.method} ${req.url.path}');
              if (req.url.path == '/api/v1/admin/$cid/reputation/at-risk') {
                return jsonResponse({'members': reversedAtRisk});
              }
              if (req.method == 'PUT' &&
                  req.url.path ==
                      '/api/v1/admin/$cid/reputation/soft-bans/14') {
                return jsonResponse({'success': true});
              }
              return defaultHandler(req);
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('spam_bot_99'), findsOneWidget);
        expect(find.text('backseat_ben'), findsOneWidget);
        expect(find.text('Below Hard-Ban Floor'), findsOneWidget);
        expect(find.text('Below Soft-Ban Floor'), findsNWidgets(2));

        final firstTop = tester.getTopLeft(find.text('spam_bot_99')).dy;
        final secondTop = tester.getTopLeft(find.text('backseat_ben')).dy;
        final thirdTop = tester.getTopLeft(find.text('capslock_carl')).dy;
        expect(firstTop, lessThan(secondTop));
        expect(secondTop, lessThan(thirdTop));

        // Tap quick Soft-Ban on the first card (spam_bot_99 -> member id 14).
        await tester.tap(find.text('Soft-Ban').first);
        await tester.pumpAndSettle();

        expect(
          requests,
          contains('PUT /api/v1/admin/$cid/reputation/soft-bans/14'),
        );
        expect(find.text('Soft-banned spam_bot_99.'), findsOneWidget);
      },
    );

    testWidgets(
      'Soft-Bans tab displays entries and clears after confirmation',
      (tester) async {
        final requests = <String>[];
        var cleared = false;

        await tester.pumpWidget(
          wrapModeration(
            handler: (req) async {
              requests.add('${req.method} ${req.url.path}');
              if (req.url.path == '/api/v1/admin/$cid/reputation/soft-bans') {
                final list = cleared
                    ? WaddleBotFixtures.softBansJson().skip(1).toList()
                    : WaddleBotFixtures.softBansJson();
                return jsonResponse({'softBans': list});
              }
              if (req.method == 'DELETE' &&
                  req.url.path ==
                      '/api/v1/admin/$cid/reputation/soft-bans/14') {
                cleared = true;
                return jsonResponse({'success': true});
              }
              return defaultHandler(req);
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Soft-Bans'));
        await tester.pumpAndSettle();

        expect(find.text('spam_bot_99'), findsOneWidget);
        expect(find.text('Reason: Repeated scam links'), findsOneWidget);
        expect(find.text('By: admin'), findsWidgets);
        expect(find.text('Expires: Indefinite'), findsWidgets);

        await tester.tap(find.text('Clear Soft-Ban').first);
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text('Confirm Clear'));
        await tester.pumpAndSettle();

        expect(
          requests,
          contains('DELETE /api/v1/admin/$cid/reputation/soft-bans/14'),
        );
        expect(find.text('Soft-ban cleared for spam_bot_99.'), findsOneWidget);
      },
    );

    testWidgets(
      'Members & Reports tab supports search, role filter, and opens UserReputationSheet on phone',
      (tester) async {
        final memberQueries = <Map<String, String>>[];

        await tester.pumpWidget(
          wrapModeration(
            handler: (req) async {
              if (req.url.path == '/api/v1/admin/$cid/members') {
                memberQueries.add(req.url.queryParameters);
              }
              return defaultHandler(req);
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Members & Reports'));
        await tester.pumpAndSettle();

        expect(find.text('cozy_coder'), findsOneWidget);
        expect(find.text('mod_alex'), findsOneWidget);

        // Filter by moderator role.
        await tester.tap(find.widgetWithText(ChoiceChip, 'moderator'));
        await tester.pumpAndSettle();

        expect(find.text('mod_alex'), findsOneWidget);
        expect(find.text('cozy_coder'), findsNothing);
        expect(memberQueries.last['role'], 'moderator');

        // Search within role filter and clear back to All.
        await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'cozy');
        await tester.pumpAndSettle();

        expect(find.text('cozy_coder'), findsOneWidget);
        expect(find.text('mod_alex'), findsNothing);
        expect(memberQueries.last['search'], 'cozy');

        // Tap member to open modal UserReputationSheet on phone.
        await tester.tap(find.text('cozy_coder'));
        await tester.pumpAndSettle();

        expect(find.byType(UserReputationSheet), findsOneWidget);
      },
    );

    testWidgets('renders empty and error states for moderation tabs', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapModeration(
          handler: (req) async {
            if (req.url.path == '/api/v1/admin/$cid/reputation/at-risk') {
              return jsonResponse({'error': 'server error'}, statusCode: 500);
            }
            if (req.url.path == '/api/v1/admin/$cid/reputation/soft-bans') {
              return jsonResponse({'softBans': const <Object>[]});
            }
            return defaultHandler(req);
          },
        ),
      );
      await tester.pumpAndSettle();

      // Tab 1 error state.
      expect(find.byType(ErrorView), findsOneWidget);

      // Tab 2 empty state.
      await tester.tap(find.text('Soft-Bans'));
      await tester.pumpAndSettle();
      expect(find.text('No active soft-bans.'), findsOneWidget);
    });
  });

  group('ModerationScreen tablet split pane', () {
    testWidgets(
      'shows empty inspector prompt initially and populates right pane on selection',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(wrapModeration(size: const Size(1024, 768)));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Select a member to inspect their reputation and moderation report.',
          ),
          findsOneWidget,
        );
        expect(find.byType(UserReputationSheet), findsNothing);

        await tester.tap(find.text('Inspect Report').first);
        await tester.pumpAndSettle();

        expect(find.byType(UserReputationSheet), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
      },
    );
  });

  group('ReputationPolicySheet', () {
    testWidgets(
      'validates 300 <= hardBanFloor < softBanFloor < atRiskThreshold <= 850 and saves valid config',
      (tester) async {
        Map<String, Object?>? savedPayload;

        await tester.pumpWidget(
          wrapModeration(
            handler: (req) async {
              if (req.method == 'PUT' &&
                  req.url.path == '/api/v1/admin/$cid/reputation/config') {
                savedPayload = jsonDecode(req.body) as Map<String, Object?>;
                return jsonResponse({
                  ...WaddleBotFixtures.reputationConfigJson(),
                  ...savedPayload!,
                });
              }
              return defaultHandler(req);
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Policy'));
        await tester.pumpAndSettle();

        expect(find.text('Reputation Policy'), findsOneWidget);

        // Invalid order: hardBanFloor (500) >= softBanFloor (450).
        await tester.enterText(
          find.widgetWithText(TextField, 'Hard-Ban Floor (300–850)'),
          '500',
        );
        await tester.tap(find.text('Save Policy'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Thresholds must satisfy: 300 <= hard-ban floor < soft-ban floor < at-risk threshold <= 850.',
          ),
          findsOneWidget,
        );
        expect(savedPayload, isNull);

        // Valid order: 360 < 460 < 590 and toggle Auto Hard-Ban on.
        await tester.enterText(
          find.widgetWithText(TextField, 'Hard-Ban Floor (300–850)'),
          '360',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Soft-Ban Floor (300–850)'),
          '460',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'At-Risk Threshold (300–850)'),
          '590',
        );
        await tester.tap(find.text('Auto Hard-Ban'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Save Policy'));
        await tester.pumpAndSettle();

        expect(savedPayload, isNotNull);
        expect(savedPayload!['hardBanFloor'], 360);
        expect(savedPayload!['softBanFloor'], 460);
        expect(savedPayload!['atRiskThreshold'], 590);
        expect(savedPayload!['hardBanEnabled'], true);
        expect(savedPayload!['softBanEnabled'], true);
        expect(find.text('Reputation policy updated.'), findsOneWidget);
      },
    );
  });
}
