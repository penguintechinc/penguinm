import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'moderation_screen.dart';

/// Moderation and reputation management feature module for WaddleBot.
///
/// Surfaces the at-risk queue, active soft-bans, searchable community member
/// roster, and reputation policy configuration behind the
/// `waddlebot.waddlebot.moderation` feature flag.
class ModerationModule extends FeatureModule {
  /// Creates a [ModerationModule].
  ModerationModule();

  @override
  String get id => 'moderation';

  @override
  String? get flagKey => 'waddlebot.waddlebot.moderation';

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(
      path: '/moderation',
      builder: (context, state) => const ModerationScreen(),
    ),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      route: '/moderation',
      label: 'Moderation',
      icon: Icons.shield_outlined,
      selectedIcon: Icons.shield,
    ),
  ];

  @override
  List<Override> get providerOverrides => const [];

  @override
  Future<void> init(Ref ref) async {}
}
