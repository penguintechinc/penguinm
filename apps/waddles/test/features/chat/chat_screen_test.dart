import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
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
    testWidgets('prompts when no community is selected and navigates home', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/chat',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('HomeRoute')),
          ),
          GoRoute(path: '/chat', builder: (_, _) => const ChatScreen()),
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
      'renders channels and messages on phone, selects channels, and refreshes',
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

        await tester.tap(find.text('#general (24)'));
        await tester.pumpAndSettle();
        expect(find.text('#general'), findsWidgets);

        await tester.tap(find.text('All'));
        await tester.pumpAndSettle();
        expect(find.text('Chat'), findsOneWidget);

        await tester.tap(find.byTooltip('Refresh chat'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'renders phone channel loading, error, empty, and message states',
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
              chatChannelsProvider.overrideWith(
                (_) => Completer<List<ChatChannel>>().future,
              ),
              chatHistoryProvider.overrideWith(
                (_) => Completer<ChatHistoryPage>().future,
              ),
            ],
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pump();
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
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
              chatChannelsProvider.overrideWith(
                (_) => Future<List<ChatChannel>>.error('channels failed'),
              ),
              chatHistoryProvider.overrideWith((_) async {
                attempts++;
                if (attempts == 1) {
                  throw const NetworkFailure('history failed');
                }
                return const ChatHistoryPage(messages: [], hasMore: false);
              }),
            ],
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Network error. Check your connection and try again.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('No messages yet'), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              chatChannelsProvider.overrideWith((_) async => const []),
              chatHistoryProvider.overrideWith(
                (_) async => const ChatHistoryPage(
                  messages: [
                    ChatMessage(
                      id: 1,
                      communityId: 'comm-uuid-1',
                      content: 'Anonymous hello',
                      messageType: 'text',
                    ),
                  ],
                  hasMore: false,
                ),
              ),
            ],
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Unknown'), findsOneWidget);
        expect(find.text('Anonymous hello'), findsOneWidget);
      },
    );

    testWidgets(
      'renders channel sidebar on tablet including selection, loading, and error',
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
        await tester.tap(find.text('announcements'));
        await tester.pumpAndSettle();
        expect(find.text('#announcements'), findsOneWidget);

        await tester.tap(find.text('All channels'));
        await tester.pumpAndSettle();
        expect(find.text('Chat'), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              chatChannelsProvider.overrideWith(
                (_) => Completer<List<ChatChannel>>().future,
              ),
              chatHistoryProvider.overrideWith(
                (_) async =>
                    const ChatHistoryPage(messages: [], hasMore: false),
              ),
            ],
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            retry: (_, _) => null,
            overrides: [
              selectedCommunityIdProvider.overrideWith(
                _PresetCommunityNotifier.new,
              ),
              chatChannelsProvider.overrideWith(
                (_) => Future<List<ChatChannel>>.error(
                  const NetworkFailure('sidebar err'),
                ),
              ),
              chatHistoryProvider.overrideWith(
                (_) async =>
                    const ChatHistoryPage(messages: [], hasMore: false),
              ),
            ],
            child: const MaterialApp(home: ChatScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Network error. Check your connection and try again.'),
          findsOneWidget,
        );
      },
    );
  });
}
