import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/features/forums/forums_module.dart';
import 'package:waddles/features/forums/forums_screen.dart';
import '../../fixtures/waddles_fixtures.dart';

class _PresetCommunityNotifier extends SelectedCommunityNotifier {
  @override
  String? build() => 'comm-uuid-1';
}

class _PresetForumChannelNotifier extends SelectedForumChannelNotifier {
  @override
  int? build() => 10;
}

void main() {
  group('ForumsModule', () {
    test('exposes waddles.community.forums flagKey', () {
      final module = ForumsModule();
      expect(module.id, 'forums');
      expect(module.flagKey, 'waddles.community.forums');
      expect(module.destinations.single.route, '/forums');
    });
  });

  group('ForumsScreen', () {
    testWidgets('prompts when no community is selected', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: ForumsScreen())),
      );
      await tester.pumpAndSettle();

      expect(find.text('No community selected'), findsOneWidget);
    });

    testWidgets('renders forum channels and posts on phone', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            selectedForumChannelProvider.overrideWith(
              _PresetForumChannelNotifier.new,
            ),
            interactChannelsProvider.overrideWith(
              (_) async => sampleInteractChannels,
            ),
            forumPostsProvider.overrideWith((_) async => sampleForumPosts),
          ],
          child: const MaterialApp(home: ForumsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ideas'), findsOneWidget);
      expect(find.text('Mobile voice rooms'), findsOneWidget);
      expect(find.text('New Post'), findsOneWidget);
    });

    testWidgets('renders forum sidebar on tablet', (tester) async {
      tester.view.physicalSize = const Size(900, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            selectedForumChannelProvider.overrideWith(
              _PresetForumChannelNotifier.new,
            ),
            interactChannelsProvider.overrideWith(
              (_) async => sampleInteractChannels,
            ),
            forumPostsProvider.overrideWith((_) async => sampleForumPosts),
          ],
          child: const MaterialApp(home: ForumsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Feature proposals and discussions'), findsOneWidget);
      expect(find.text('Mobile voice rooms'), findsOneWidget);
    });
  });
}
