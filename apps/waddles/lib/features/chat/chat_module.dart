import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';
import 'chat_screen.dart';

/// Chat channels and message history module (`/chat`).
class ChatModule extends FeatureModule {
  /// Creates the [ChatModule].
  ChatModule();

  @override
  String get id => 'chat';

  @override
  String? get flagKey => 'waddlebot.chat';

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(path: '/chat', builder: (_, _) => const ChatScreen()),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      label: 'Chat',
      icon: Icons.chat_bubble_outline,
      selectedIcon: Icons.chat_bubble,
      route: '/chat',
    ),
  ];
}
