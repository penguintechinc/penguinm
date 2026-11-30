import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
    testWidgets('prompts when no community is selected', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: LeaderboardScreen())),
      );
      await tester.pumpAndSettle();

      expect(find.text('No community selected'), findsOneWidget);
    });

    testWidgets('renders reputation summary and leaderboard entries', (
      tester,
    ) async {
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
              (_) async => sampleLeaderboard,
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
      expect(find.text('alice'), findsOneWidget);
    });
  });
}
