import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/features/voice/voice_module.dart';
import 'package:waddles/features/voice/voice_screen.dart';
import '../../fixtures/waddles_fixtures.dart';

class _PresetCommunityNotifier extends SelectedCommunityNotifier {
  @override
  String? build() => 'comm-uuid-1';
}

void main() {
  group('VoiceModule', () {
    test('exposes waddlebot.voice flagKey', () {
      final module = VoiceModule();
      expect(module.id, 'voice');
      expect(module.flagKey, 'waddlebot.voice');
      expect(module.destinations.single.route, '/voice');
    });
  });

  group('VoiceScreen', () {
    testWidgets('prompts when no community is selected', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: VoiceScreen())),
      );
      await tester.pumpAndSettle();

      expect(find.text('No community selected'), findsOneWidget);
    });

    testWidgets('renders Town Hall and active voice rooms', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            townHallProvider.overrideWith((_) async => sampleTownHall),
            voiceRoomsProvider.overrideWith((_) async => sampleVoiceRooms),
          ],
          child: const MaterialApp(home: VoiceScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Community Town Hall'), findsOneWidget);
      expect(find.text('14 participants · Open'), findsOneWidget);
      expect(find.text('Hangout Lounge'), findsOneWidget);
      expect(find.text('2 speakers · 5 listening'), findsOneWidget);
    });
  });
}
