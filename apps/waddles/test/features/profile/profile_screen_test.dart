import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/features/profile/profile_module.dart';
import 'package:waddles/features/profile/profile_screen.dart';
import '../../fixtures/waddles_fixtures.dart';

void main() {
  group('ProfileModule', () {
    test('exposes waddlebot.profile flagKey', () {
      final module = ProfileModule();
      expect(module.id, 'profile');
      expect(module.flagKey, 'waddlebot.profile');
      expect(module.destinations.single.route, '/profile');
    });
  });

  group('ProfileScreen', () {
    testWidgets('renders user profile details', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userProfileProvider.overrideWith((_) async => sampleProfile),
          ],
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Alice Penguin'), findsOneWidget);
      expect(find.text('@alice'), findsOneWidget);
      expect(find.text('Building community tools'), findsOneWidget);
      expect(find.text('Austin, TX'), findsOneWidget);
      expect(find.text('public'), findsOneWidget);
    });
  });
}
