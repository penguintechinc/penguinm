import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'bot_controls_screen.dart';

/// Bot Controls feature module for WaddleBot.
///
/// Exposes `/bot` behind the `waddlebot.waddlebot.bot_controls` feature flag,
/// providing bot module toggles, shoutout & AI chatter configuration,
/// commands reference, and community announcements/polls/settings.
class BotControlsModule implements FeatureModule {
  /// Creates a [BotControlsModule].
  const BotControlsModule();

  /// Module identifier.
  @override
  String get id => 'bot_controls';

  /// Feature flag key controlling access to the Bot Controls module.
  @override
  String? get flagKey => 'waddlebot.waddlebot.bot_controls';

  /// Routes registered by the Bot Controls module.
  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(
      path: '/bot',
      builder: (context, state) => const BotControlsScreen(),
    ),
  ];

  /// Navigation destination for Bot Controls in the app shell.
  @override
  List<NavigationDestinationSpec> get destinations => [
    const NavigationDestinationSpec(
      route: '/bot',
      label: 'Bot Controls',
      icon: Icons.smart_toy_outlined,
      selectedIcon: Icons.smart_toy,
    ),
  ];

  /// Provider overrides required by this module.
  @override
  List<Override> get providerOverrides => const [];

  /// Async startup initialization for this module.
  @override
  Future<void> init(Ref ref) async {}
}
