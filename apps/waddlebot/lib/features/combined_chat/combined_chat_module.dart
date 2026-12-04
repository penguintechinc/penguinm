import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'combined_chat_screen.dart';

/// Combined multi-stream chat feature module for WaddleBot.
///
/// Registers the `/chat` route and navigation destination, gated behind the
/// `waddlebot.waddlebot.combined_chat` PostHog feature flag.
class CombinedChatModule implements FeatureModule {
  /// Creates a [CombinedChatModule].
  const CombinedChatModule();

  /// Module identifier matching the WaddleBot feature key.
  @override
  String get id => 'combined_chat';

  /// PostHog feature flag key gating this module.
  @override
  String? get flagKey => 'waddlebot.waddlebot.combined_chat';

  /// Routes contributed by this module.
  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(
      path: '/chat',
      builder: (context, state) => const CombinedChatScreen(),
    ),
  ];

  /// Navigation destination for the Multi-Chat tab.
  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      route: '/chat',
      label: 'Multi-Chat',
      icon: Icons.chat_bubble_outline,
      selectedIcon: Icons.chat_bubble,
    ),
  ];

  /// No provider overrides needed for this module.
  @override
  List<Override> get providerOverrides => const [];

  /// No async startup work needed for this module.
  @override
  Future<void> init(Ref ref) async {}
}
