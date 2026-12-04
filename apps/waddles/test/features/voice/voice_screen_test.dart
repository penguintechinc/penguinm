import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:waddles/core/models/models.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/core/waddles_repository.dart';
import 'package:waddles/features/voice/voice_module.dart';
import 'package:waddles/features/voice/voice_screen.dart';
import '../../fixtures/waddles_fixtures.dart';

class _PresetCommunityNotifier extends SelectedCommunityNotifier {
  @override
  String? build() => 'comm-uuid-1';
}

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
    testWidgets('prompts when no community is selected and navigates home', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/voice',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('HomeRoute')),
          ),
          GoRoute(path: '/voice', builder: (_, _) => const VoiceScreen()),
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
      'renders Town Hall and active voice rooms, supports refresh and raise hand',
      (tester) async {
        var handStatus = 200;
        final repo = _repoFor(
          MockClient((_) async {
            if (handStatus == 200) {
              return http.Response(
                jsonEncode({
                  'hand': {
                    'participant_id': 'u1',
                    'display_name': 'Alice',
                    'raised_at': 1000,
                  },
                }),
                200,
              );
            }
            return http.Response('{"error":"denied"}', 500);
          }),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              waddlesRepositoryProvider.overrideWithValue(repo),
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

        await tester.tap(find.byTooltip('Refresh rooms'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Raise hand'));
        await tester.pumpAndSettle();
        expect(find.text('Hand raised'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        handStatus = 500;
        await tester.tap(find.byTooltip('Raise hand'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Could not raise hand:'), findsOneWidget);
      },
    );

    testWidgets('handles create room dialog cancel, success, and failure', (
      tester,
    ) async {
      var createStatus = 201;
      final repo = _repoFor(
        MockClient((_) async {
          if (createStatus == 201) {
            return http.Response(
              jsonEncode({
                'room_id': 'r-new',
                'community_id': 'comm-uuid-1',
                'label': 'Study',
                'max_publishers': 8,
                'publisher_ids': <String>[],
                'subscriber_count': 0,
                'locked': false,
              }),
              201,
            );
          }
          return http.Response('{"error":"fail"}', 500);
        }),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            waddlesRepositoryProvider.overrideWithValue(repo),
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

      // Cancel
      await tester.tap(find.text('New Room'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));

      // Success
      await tester.tap(find.text('New Room'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('voice_room_label_field')),
        'Study',
      );
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));

      // Failure
      createStatus = 500;
      await tester.tap(find.text('New Room'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('voice_room_label_field')),
        'Broken',
      );
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to create room:'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets(
      'handles Town Hall null/open, locked, loading, error and voice rooms loading, error, empty',
      (tester) async {
        var ensured = false;
        final repo = _repoFor(
          MockClient((_) async {
            ensured = true;
            return http.Response(
              jsonEncode({
                'room_id': 'th-1',
                'label': 'Town Hall',
                'locked': true,
                'participant_count': 1,
                'created': true,
              }),
              200,
            );
          }),
        );

        var attempts = 0;
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            retry: (_, _) => null,
            overrides: [
              waddlesRepositoryProvider.overrideWithValue(repo),
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              townHallProvider.overrideWith((_) async => null),
              voiceRoomsProvider.overrideWith((_) async {
                attempts++;
                if (attempts == 1) {
                  throw const NetworkFailure('rooms failed');
                }
                return const <VoiceRoom>[];
              }),
            ],
            child: const MaterialApp(home: VoiceScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Start the persistent community stage.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(ensured, isTrue);

        expect(
          find.text('Network error. Check your connection and try again.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('No active voice rooms'), findsOneWidget);

        // Locked Town Hall + locked VoiceRoom with null label
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              townHallProvider.overrideWith(
                (_) async => const TownHallRoom(
                  roomId: 'th-locked',
                  label: 'Locked Stage',
                  locked: true,
                  participantCount: 3,
                  created: true,
                ),
              ),
              voiceRoomsProvider.overrideWith(
                (_) async => const [
                  VoiceRoom(
                    roomId: 'room-fallback-id',
                    communityId: 'comm-uuid-1',
                    maxPublishers: 4,
                    publisherIds: [],
                    subscriberCount: 0,
                    locked: true,
                  ),
                ],
              ),
            ],
            child: const MaterialApp(home: VoiceScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Locked'), findsOneWidget);
        expect(find.text('room-fallback-id'), findsOneWidget);
        expect(find.byIcon(Icons.lock_outline), findsOneWidget);

        // Error Town Hall + loading states
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            retry: (_, _) => null,
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              townHallProvider.overrideWith(
                (_) => Future<TownHallRoom?>.error('th err'),
              ),
              voiceRoomsProvider.overrideWith(
                (_) => Completer<List<VoiceRoom>>().future,
              ),
            ],
            child: const MaterialApp(home: VoiceScreen()),
          ),
        );
        await tester.pump();
        expect(find.text('Town Hall unavailable'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        // Loading Town Hall
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              townHallProvider.overrideWith(
                (_) => Completer<TownHallRoom?>().future,
              ),
              voiceRoomsProvider.overrideWith((_) async => const []),
            ],
            child: const MaterialApp(home: VoiceScreen()),
          ),
        );
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
      },
    );
  });
}
