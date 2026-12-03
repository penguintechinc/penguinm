import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';
import 'forums_screen.dart';

/// Threaded community forums module (`/forums`).
class ForumsModule extends FeatureModule {
  /// Creates the [ForumsModule].
  ForumsModule();

  @override
  String get id => 'forums';

  @override
  String? get flagKey => 'waddlebot.forums';

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(path: '/forums', builder: (_, _) => const ForumsScreen()),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      label: 'Forums',
      icon: Icons.forum_outlined,
      selectedIcon: Icons.forum,
      route: '/forums',
    ),
  ];
}
