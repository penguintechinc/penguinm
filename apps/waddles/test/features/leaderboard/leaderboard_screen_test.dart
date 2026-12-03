import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:waddles/core/models/models.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/features/leaderboard/leaderboard_module.dart';
import 'package:waddles/features/leaderboard/leaderboard_screen.dart';
import '../../fixtures/waddles_fixtures.dart';

class _PresetCommunityNotifier extends SelectedCommunityNotifier {
  @override
  String? build() => 'comm-uuid-1';
}

void main() {
  group('LeaderboardModule', () {
    test('exposes waddlebot.reputation flagKey', () {
      final module = LeaderboardModule();
      expect(module.id, 'reputation');
      expect(module.flagKey, 'waddlebot.reputation');
      expect(module.destinations.single.route, '/reputation');
    });
  });

  group('LeaderboardScreen', () {
    testWidgets('prompts when no community is selected and navigates home', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/reputation',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('HomeRoute')),
          ),
          GoRoute(
            path: '/reputation',
            builder: (_, _) => const LeaderboardScreen(),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await tester.pumpAndSettle();

      expect(find.text('No community selected'), findsOneWidget);
      await tester.tap(find.text('Browse Communities'));
      await tester.pumpAndSettle();
      expect(find.text('HomeRoute'), findsOneWidget);
    });

    testWidgets(
      'renders reputation summary, switches to Top Chatters, and refreshes',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              myReputationProvider.overrideWith((_) async => sampleReputation),
              reputationLeaderboardProvider.overrideWith(
                (_) async => sampleLeaderboard,
              ),
              messageLeaderboardProvider.overrideWith(
                (_) async => const [LeaderboardEntry(rank: 1, value: 77)],
              ),
            ],
            child: const MaterialApp(home: LeaderboardScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('420'), findsOneWidget);
        expect(find.text('1280'), findsOneWidget);
        expect(find.text('bob'), findsOneWidget);
        expect(find.text('950 pts'), findsOneWidget);

        await tester.tap(find.text('Top Chatters'));
        await tester.pumpAndSettle();
        expect(find.text('Member'), findsOneWidget);
        expect(find.text('77'), findsOneWidget);

        await tester.tap(find.byTooltip('Refresh leaderboard'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'handles loading, error with retry, empty leaderboard, and null/error reputation',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              myReputationProvider.overrideWith(
                (_) => Completer<ReputationSummary?>().future,
              ),
              reputationLeaderboardProvider.overrideWith(
                (_) => Completer<List<LeaderboardEntry>>().future,
              ),
            ],
            child: const MaterialApp(home: LeaderboardScreen()),
          ),
        );
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsNWidgets(2));

        var attempts = 0;
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            retry: (_, _) => null,
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              myReputationProvider.overrideWith((_) async => null),
              reputationLeaderboardProvider.overrideWith((_) async {
                attempts++;
                if (attempts == 1) {
                  throw const NetworkFailure('lb failed');
                }
                return const <LeaderboardEntry>[];
              }),
            ],
            child: const MaterialApp(home: LeaderboardScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('No reputation recorded yet'), findsOneWidget);
        expect(
          find.text('Network error. Check your connection and try again.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('No leaderboard entries yet'), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            retry: (_, _) => null,
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              myReputationProvider.overrideWith(
                (_) => Future<ReputationSummary?>.error('rep err'),
              ),
              reputationLeaderboardProvider.overrideWith((_) async => const []),
            ],
            child: const MaterialApp(home: LeaderboardScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Reputation unavailable'), findsOneWidget);
      },
    );
  });
}
