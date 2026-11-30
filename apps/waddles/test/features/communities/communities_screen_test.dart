import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/features/communities/communities_module.dart';
import 'package:waddles/features/communities/communities_screen.dart';
import '../../fixtures/waddles_fixtures.dart';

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
    testWidgets('renders community list on phone', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communitiesProvider.overrideWith((_) async => sampleCommunities),
          ],
          child: const MaterialApp(home: CommunitiesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PenguinTech'), findsOneWidget);
      expect(find.text('Gazers Lounge'), findsOneWidget);
    });

    testWidgets('renders master-detail on tablet', (tester) async {
      tester.view.physicalSize = const Size(900, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communitiesProvider.overrideWith((_) async => sampleCommunities),
            communityStreamsProvider(
              'comm-uuid-1',
            ).overrideWith((_) async => sampleStreams),
          ],
          child: const MaterialApp(home: CommunitiesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Open Chat'), findsOneWidget);
      expect(find.text('Forums'), findsOneWidget);
      expect(find.text('Voice & Stage'), findsOneWidget);
      expect(find.text('Ranks'), findsOneWidget);
      expect(find.text('Live Activity'), findsOneWidget);
      expect(find.text('Live Streams'), findsOneWidget);
      expect(find.text('Shipping Waddles Mobile'), findsOneWidget);
    });

    testWidgets('renders EmptyView when no communities match', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [communitiesProvider.overrideWith((_) async => const [])],
          child: const MaterialApp(home: CommunitiesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No communities found'), findsOneWidget);
    });
  });
}
