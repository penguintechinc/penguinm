import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
    testWidgets('prompts when no community is selected', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: ActivityScreen())),
      );
      await tester.pumpAndSettle();

      expect(find.text('No community selected'), findsOneWidget);
    });

    testWidgets('renders live activity events', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            liveActivityProvider.overrideWith((_) async => sampleEvents),
          ],
          child: const MaterialApp(home: ActivityScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('discord'), findsOneWidget);
      expect(find.text('alice'), findsOneWidget);
      expect(find.text('!ping'), findsOneWidget);
      expect(find.text('Reply: Pong!'), findsOneWidget);
    });
  });
}
