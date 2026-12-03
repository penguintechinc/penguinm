import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:waddles/core/models/models.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/core/waddles_repository.dart';
import 'package:waddles/features/communities/communities_module.dart';
import 'package:waddles/features/communities/communities_screen.dart';
import '../../fixtures/waddles_fixtures.dart';

class _FakeTokenProvider implements TokenProvider {
  @override
  Future<String?> accessToken() async => 'test-jwt';

  @override
  Future<bool> refresh() async => false;

  @override
  Stream<AuthEvent> get events => const Stream<AuthEvent>.empty();
}

WaddlesRepository _repoFor(MockClient mock) {
  return WaddlesRepository(
    PenguinApiClient(
      config: AppConfig(
        productKey: 'waddlebot',
        appVersion: '0.1.0',
        environment: PenguinEnvironment.prealpha,
        apiBaseUrl: Uri.parse('https://api.waddles.example'),
        licenseServerUrl: 'https://license.penguintech.io',
      ),
      tokens: _FakeTokenProvider(),
      retry: const RetryPolicy(maxAttempts: 1),
      inner: mock,
    ),
  );
}

GoRouter _routerForCommunities() {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (_, _) => const CommunitiesScreen()),
      GoRoute(
        path: '/chat',
        builder: (_, _) => const Scaffold(body: Text('ChatRoute')),
      ),
      GoRoute(
        path: '/forums',
        builder: (_, _) => const Scaffold(body: Text('ForumsRoute')),
      ),
      GoRoute(
        path: '/voice',
        builder: (_, _) => const Scaffold(body: Text('VoiceRoute')),
      ),
      GoRoute(
        path: '/reputation',
        builder: (_, _) => const Scaffold(body: Text('RanksRoute')),
      ),
      GoRoute(
        path: '/activity',
        builder: (_, _) => const Scaffold(body: Text('ActivityRoute')),
      ),
    ],
  );
}

void main() {
  group('CommunitiesModule', () {
    test('exposes ungated communities module metadata', () {
      final module = CommunitiesModule();
      expect(module.id, 'communities');
      expect(module.flagKey, isNull);
      expect(module.destinations.single.route, '/');
    });
  });

  group('CommunitiesScreen', () {
    testWidgets(
      'renders community list on phone, searches, refreshes, and navigates to chat on tap',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final router = _routerForCommunities();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              communitiesProvider.overrideWith((_) async => sampleCommunities),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PenguinTech'), findsOneWidget);
        expect(find.text('Gazers Lounge'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('communities_search_field')),
          'penguin',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Refresh communities'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('PenguinTech'));
        await tester.pumpAndSettle();
        expect(find.text('ChatRoute'), findsOneWidget);
      },
    );

    testWidgets(
      'renders master-detail on tablet, switches selection, navigates actions, and joins',
      (tester) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        var joinStatus = 200;
        final repo = _repoFor(
          MockClient((_) async => http.Response('{}', joinStatus)),
        );

        final router = _routerForCommunities();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              waddlesRepositoryProvider.overrideWithValue(repo),
              communitiesProvider.overrideWith((_) async => sampleCommunities),
              communityStreamsProvider(
                'comm-uuid-1',
              ).overrideWith((_) async => sampleStreams),
              communityStreamsProvider('comm-uuid-2').overrideWith(
                (_) async => const [
                  LiveStream(
                    entityId: 'stream-2',
                    platform: 'youtube',
                    title: 'Offline VOD',
                    game: 'Dev',
                    thumbnailUrl: '',
                    viewerCount: 0,
                    isLive: false,
                  ),
                ],
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Open Chat'), findsOneWidget);
        expect(find.text('Live Streams'), findsOneWidget);
        expect(find.text('Shipping Waddles Mobile'), findsOneWidget);

        // Select second community in tablet master list (does not navigate away).
        await tester.tap(find.text('Gazers Lounge'));
        await tester.pumpAndSettle();
        expect(find.text('Private'), findsOneWidget);
        expect(find.text('Offline VOD'), findsOneWidget);

        // Join success & failure
        await tester.tap(find.text('Join'));
        await tester.pumpAndSettle();
        expect(find.text('Joined Gazers Lounge'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        joinStatus = 500;
        await tester.tap(find.text('Join'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Join failed:'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Exercise all 5 detail navigation buttons.
        for (final entry in const [
          ('Open Chat', 'ChatRoute'),
          ('Forums', 'ForumsRoute'),
          ('Voice & Stage', 'VoiceRoute'),
          ('Ranks', 'RanksRoute'),
          ('Live Activity', 'ActivityRoute'),
        ]) {
          await tester.tap(find.text(entry.$1));
          await tester.pumpAndSettle();
          expect(find.text(entry.$2), findsOneWidget);
          router.go('/');
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets('renders loading, error with retry, and EmptyView states', (
      tester,
    ) async {
      final completer = Completer<List<Community>>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communitiesProvider.overrideWith((_) => completer.future),
          ],
          child: const MaterialApp(home: CommunitiesScreen()),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      var attempts = 0;
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          retry: (_, _) => null,
          overrides: [
            communitiesProvider.overrideWith((_) async {
              attempts++;
              if (attempts == 1) {
                throw const NetworkFailure('no network');
              }
              return const <Community>[];
            }),
          ],
          child: const MaterialApp(home: CommunitiesScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Network error. Check your connection and try again.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('No communities found'), findsOneWidget);
    });

    testWidgets('handles live streams loading, error, and empty gracefully', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final streamCompleter = Completer<List<LiveStream>>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communitiesProvider.overrideWith((_) async => sampleCommunities),
            communityStreamsProvider(
              'comm-uuid-1',
            ).overrideWith((_) => streamCompleter.future),
          ],
          child: const MaterialApp(home: CommunitiesScreen()),
        ),
      );
      await tester.pump();
      expect(find.text('Live Streams'), findsNothing);

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          retry: (_, _) => null,
          overrides: [
            communitiesProvider.overrideWith((_) async => sampleCommunities),
            communityStreamsProvider(
              'comm-uuid-1',
            ).overrideWith((_) => Future<List<LiveStream>>.error('err')),
          ],
          child: const MaterialApp(home: CommunitiesScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Live Streams'), findsNothing);

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            communitiesProvider.overrideWith((_) async => sampleCommunities),
            communityStreamsProvider(
              'comm-uuid-1',
            ).overrideWith((_) async => const []),
          ],
          child: const MaterialApp(home: CommunitiesScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Live Streams'), findsNothing);
    });
  });
}
