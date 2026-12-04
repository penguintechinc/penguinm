import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:waddles/core/models/models.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/core/waddles_repository.dart';
import 'package:waddles/features/profile/profile_module.dart';
import 'package:waddles/features/profile/profile_screen.dart';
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

class _FakeTelemetryOptInNotifier extends Notifier<bool>
    implements TelemetryLogsAndTracesOptInNotifier {
  @override
  bool build() => true;

  @override
  void setEnabled(bool enabled) {
    state = enabled;
  }
}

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
    testWidgets(
      'renders user profile details, refreshes, and toggles telemetry',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              userProfileProvider.overrideWith((_) async => sampleProfile),
              telemetryLogsAndTracesOptInProvider.overrideWith(
                _FakeTelemetryOptInNotifier.new,
              ),
            ],
            child: const MaterialApp(home: ProfileScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Alice Penguin'), findsOneWidget);
        expect(find.text('@alice'), findsOneWidget);
        expect(find.text('Building community tools'), findsOneWidget);
        expect(find.text('Austin, TX'), findsOneWidget);
        expect(find.text('https://penguintech.io'), findsOneWidget);
        expect(find.text('public'), findsOneWidget);

        await tester.tap(find.byTooltip('Refresh profile'));
        await tester.pumpAndSettle();

        final toggle = find.byKey(const Key('profile_telemetry_opt_in_switch'));
        expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      },
    );

    testWidgets('renders minimal profile, loading, and error with retry', (
      tester,
    ) async {
      final completer = Completer<UserProfile>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userProfileProvider.overrideWith((_) => completer.future),
          ],
          child: const MaterialApp(home: ProfileScreen()),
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
            userProfileProvider.overrideWith((_) async {
              attempts++;
              if (attempts == 1) {
                throw const NetworkFailure('profile load failed');
              }
              return const UserProfile(
                userId: 1,
                visibility: 'private',
                showActivity: false,
                showCommunities: false,
              );
            }),
          ],
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Network error. Check your connection and try again.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Waddles User'), findsOneWidget);
      expect(find.text('Off'), findsNWidgets(2));
    });

    testWidgets('edit profile dialog handles cancel, success, and failure', (
      tester,
    ) async {
      var statusCode = 200;
      final repo = _repoFor(
        MockClient((_) async {
          if (statusCode == 200) {
            return http.Response(
              jsonEncode({
                'profile': {
                  'userId': 42,
                  'username': 'alice',
                  'displayName': 'Alice Updated',
                  'bio': 'Updated bio',
                  'visibility': 'public',
                  'showActivity': true,
                  'showCommunities': true,
                },
              }),
              200,
            );
          }
          return http.Response('{"error":"fail"}', 500);
        }),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            waddlesRepositoryProvider.overrideWithValue(repo),
            userProfileProvider.overrideWith((_) async => sampleProfile),
          ],
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Cancel
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));

      // Success
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('profile_display_name_field')),
        'Alice Updated',
      );
      await tester.enterText(
        find.byKey(const Key('profile_bio_field')),
        'Updated bio',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Profile updated'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Failure
      statusCode = 500;
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Update failed:'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
    });
  });
}
