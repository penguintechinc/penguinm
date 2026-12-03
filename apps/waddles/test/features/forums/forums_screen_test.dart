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
  group('ForumsModule', () {
    test('exposes waddlebot.forums flagKey', () {
      final module = ForumsModule();
      expect(module.id, 'forums');
      expect(module.flagKey, 'waddlebot.forums');
      expect(module.destinations.single.route, '/forums');
    });
  });

  group('ForumsScreen', () {
    testWidgets('prompts when no community is selected and navigates home', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/forums',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('HomeRoute')),
          ),
          GoRoute(path: '/forums', builder: (_, _) => const ForumsScreen()),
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
      'renders forum channels and posts on phone, supports selection and refresh',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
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

        expect(find.text('Select a forum channel'), findsOneWidget);
        expect(find.text('New Post'), findsNothing);

        await tester.tap(find.text('ideas'));
        await tester.pumpAndSettle();

        expect(find.text('Mobile voice rooms'), findsOneWidget);
        expect(find.text('New Post'), findsOneWidget);

        await tester.tap(find.byTooltip('Refresh forums'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets('renders phone channel loading, error, and empty states', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final completer = Completer<List<InteractChannel>>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            interactChannelsProvider.overrideWith((_) => completer.future),
          ],
          child: const MaterialApp(home: ForumsScreen()),
        ),
      );
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          retry: (_, _) => null,
          overrides: [
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            interactChannelsProvider.overrideWith(
              (_) => Future<List<InteractChannel>>.error('boom'),
            ),
          ],
          child: const MaterialApp(home: ForumsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Select a forum channel'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            selectedCommunityIdProvider.overrideWith(
              _PresetCommunityNotifier.new,
            ),
            interactChannelsProvider.overrideWith((_) async => const []),
          ],
          child: const MaterialApp(home: ForumsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Select a forum channel'), findsOneWidget);
    });

    testWidgets(
      'renders forum sidebar on tablet including loading, error, empty, and selection',
      (tester) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              interactChannelsProvider.overrideWith(
                (_) async => sampleInteractChannels,
              ),
              forumPostsProvider.overrideWith((_) async => const []),
            ],
            child: const MaterialApp(home: ForumsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Feature proposals and discussions'), findsOneWidget);
        await tester.tap(find.text('ideas'));
        await tester.pumpAndSettle();
        expect(find.text('No posts in this forum yet'), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              interactChannelsProvider.overrideWith((_) async => const []),
            ],
            child: const MaterialApp(home: ForumsScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('No forum channels'), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            retry: (_, _) => null,
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              interactChannelsProvider.overrideWith(
                (_) => Future<List<InteractChannel>>.error(
                  const NetworkFailure('offline'),
                ),
              ),
            ],
            child: const MaterialApp(home: ForumsScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Network error. Check your connection and try again.'),
          findsOneWidget,
        );

        final loadingCompleter = Completer<List<InteractChannel>>();
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              interactChannelsProvider.overrideWith(
                (_) => loadingCompleter.future,
              ),
            ],
            child: const MaterialApp(home: ForumsScreen()),
          ),
        );
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
      },
    );

    testWidgets('handles post list loading and error retry', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final postsCompleter = Completer<List<ForumPost>>();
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
            forumPostsProvider.overrideWith((_) => postsCompleter.future),
          ],
          child: const MaterialApp(home: ForumsScreen()),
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
            selectedForumChannelProvider.overrideWith(
              _PresetForumChannelNotifier.new,
            ),
            interactChannelsProvider.overrideWith(
              (_) async => sampleInteractChannels,
            ),
            forumPostsProvider.overrideWith((_) async {
              attempts++;
              if (attempts == 1) {
                throw const NetworkFailure('posts failed');
              }
              return sampleForumPosts;
            }),
          ],
          child: const MaterialApp(home: ForumsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Network error. Check your connection and try again.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Mobile voice rooms'), findsOneWidget);
    });

    testWidgets('create post dialog handles cancel, success, and failure', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      var statusCode = 201;
      final repo = _repoFor(
        MockClient((_) async {
          if (statusCode == 201) {
            return http.Response(
              jsonEncode({
                'post': {
                  'id': 300,
                  'channel_id': 10,
                  'title': 'New Topic',
                  'body': 'Topic body',
                },
              }),
              201,
            );
          }
          return http.Response('{"error":"bad"}', 500);
        }),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            waddlesRepositoryProvider.overrideWithValue(repo),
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

      // Cancel flow
      await tester.tap(find.text('New Post'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));

      // Success flow
      await tester.tap(find.text('New Post'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('forum_post_title_field')),
        'New Topic',
      );
      await tester.enterText(
        find.byKey(const Key('forum_post_body_field')),
        'Topic body',
      );
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(find.text('Post published'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Failure flow
      statusCode = 500;
      await tester.tap(find.text('New Post'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('forum_post_title_field')),
        'Fail Topic',
      );
      await tester.enterText(
        find.byKey(const Key('forum_post_body_field')),
        'Fail body',
      );
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to publish:'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets(
      'post detail sheet handles unlocked replies (empty, success, failure) and locked posts',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        var replyStatus = 201;
        final repo = _repoFor(
          MockClient((_) async {
            if (replyStatus == 201) {
              return http.Response(
                jsonEncode({
                  'reply': {'id': 1, 'post_id': 201, 'body': 'Great idea!'},
                }),
                201,
              );
            }
            return http.Response('{"error":"fail"}', 500);
          }),
        );

        const posts = [
          ForumPost(
            id: 201,
            channelId: 10,
            title: 'Mobile voice rooms',
            body: 'Let us ship low-latency Town Hall rooms.',
            authorUsername: 'alice',
            replyCount: 3,
            isPinned: true,
          ),
          ForumPost(
            id: 202,
            channelId: 10,
            title: 'Archived thread',
            body: 'Closed for replies.',
            isLocked: true,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              waddlesRepositoryProvider.overrideWithValue(repo),
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              selectedForumChannelProvider.overrideWith(
                _PresetForumChannelNotifier.new,
              ),
              interactChannelsProvider.overrideWith(
                (_) async => sampleInteractChannels,
              ),
              forumPostsProvider.overrideWith((_) async => posts),
            ],
            child: const MaterialApp(home: ForumsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.push_pin), findsOneWidget);
        expect(find.byIcon(Icons.lock_outline), findsOneWidget);

        // Tap unlocked post: empty reply does nothing, then valid reply succeeds.
        await tester.tap(find.text('Mobile voice rooms'));
        await tester.pumpAndSettle();
        expect(find.text('@alice'), findsOneWidget);
        await tester.tap(find.text('Reply'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('forum_reply_field')), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('forum_reply_field')),
          'Great idea!',
        );
        await tester.tap(find.text('Reply'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 500));

        // Failure reply shows snackbar
        replyStatus = 500;
        await tester.tap(find.text('Mobile voice rooms'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('forum_reply_field')),
          'Will fail',
        );
        await tester.tap(find.text('Reply'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Reply failed:'), findsOneWidget);
        Navigator.of(tester.element(find.text('Reply'))).pop();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 500));

        // Locked post hides reply input
        await tester.tap(find.text('Archived thread'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('forum_reply_field')), findsNothing);
        Navigator.of(tester.element(find.byType(BottomSheet))).pop();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 500));
      },
    );
  });
}
