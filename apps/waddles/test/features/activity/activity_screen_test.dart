import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:waddles/core/models/models.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/features/activity/activity_module.dart';
import 'package:waddles/features/activity/activity_screen.dart';
import '../../fixtures/waddles_fixtures.dart';

class _PresetCommunityNotifier extends SelectedCommunityNotifier {
  @override
  String? build() => 'comm-uuid-1';
}

void main() {
  group('ActivityModule', () {
    test('exposes waddlebot.activity flagKey', () {
      final module = ActivityModule();
      expect(module.id, 'activity');
      expect(module.flagKey, 'waddlebot.activity');
      expect(module.destinations.single.route, '/activity');
    });
  });

  group('ActivityScreen', () {
    testWidgets('prompts when no community is selected and navigates home', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/activity',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('HomeRoute')),
          ),
          GoRoute(path: '/activity', builder: (_, _) => const ActivityScreen()),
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

    testWidgets('renders live activity events and refreshes', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            liveActivityProvider.overrideWith(
              (_) async => [
                ...sampleEvents,
                LiveActivityEvent(
                  id: 2,
                  communityId: 'comm-uuid-1',
                  platform: 'twitch',
                  occurredAt: DateTime.utc(2026, 11, 30, 13, 0),
                ),
              ],
            ),
          ],
          child: const MaterialApp(home: ActivityScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('discord'), findsOneWidget);
      expect(find.text('alice'), findsOneWidget);
      expect(find.text('!ping'), findsOneWidget);
      expect(find.text('Reply: Pong!'), findsOneWidget);
      expect(find.text('System'), findsOneWidget);

      await tester.tap(find.byTooltip('Refresh activity'));
      await tester.pumpAndSettle();
    });

    testWidgets('handles loading, error with retry, and empty state', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            liveActivityProvider.overrideWith(
              (_) => Completer<List<LiveActivityEvent>>().future,
            ),
          ],
          child: const MaterialApp(home: ActivityScreen()),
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
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            liveActivityProvider.overrideWith((_) async {
              attempts++;
              if (attempts == 1) {
                throw const NetworkFailure('activity failed');
              }
              return const <LiveActivityEvent>[];
            }),
          ],
          child: const MaterialApp(home: ActivityScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Network error. Check your connection and try again.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('No recent activity'), findsOneWidget);
    });
  });
}
