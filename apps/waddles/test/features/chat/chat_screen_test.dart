import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waddles/core/models/models.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/features/chat/chat_module.dart';
import 'package:waddles/features/chat/chat_screen.dart';
import '../../fixtures/waddles_fixtures.dart';

class _PresetCommunityNotifier extends SelectedCommunityNotifier {
  @override
  String? build() => 'comm-uuid-1';
}

void main() {
  group('ChatModule', () {
    test('exposes waddlebot.chat flagKey', () {
      final module = ChatModule();
      expect(module.id, 'chat');
      expect(module.flagKey, 'waddlebot.chat');
      expect(module.destinations.single.route, '/chat');
    });
  });

  group('ChatScreen', () {
    testWidgets('prompts when no community is selected', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: ChatScreen())),
      );
      await tester.pumpAndSettle();

      expect(find.text('No community selected'), findsOneWidget);
      expect(find.text('Browse Communities'), findsOneWidget);
    });

    testWidgets('renders channels and messages on phone', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            chatChannelsProvider.overrideWith((_) async => sampleChannels),
            chatHistoryProvider.overrideWith(
              (_) async => const ChatHistoryPage(
                messages: sampleMessages,
                hasMore: false,
              ),
            ),
          ],
          child: const MaterialApp(home: ChatScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('#general (24)'), findsOneWidget);
      expect(find.text('Welcome to PenguinTech!'), findsOneWidget);
      expect(find.text('Glad to be here.'), findsOneWidget);
    });

    testWidgets('renders channel sidebar on tablet', (tester) async {
      tester.view.physicalSize = const Size(900, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            chatChannelsProvider.overrideWith((_) async => sampleChannels),
            chatHistoryProvider.overrideWith(
              (_) async => const ChatHistoryPage(
                messages: sampleMessages,
                hasMore: false,
              ),
            ),
          ],
          child: const MaterialApp(home: ChatScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('All channels'), findsOneWidget);
      expect(find.text('general'), findsOneWidget);
      expect(find.text('announcements'), findsOneWidget);
    });
  });
}
