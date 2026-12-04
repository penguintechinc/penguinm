import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';
import 'activity_screen.dart';

/// Community live activity feed module (`/activity`).
class ActivityModule extends FeatureModule {
  /// Creates the [ActivityModule].
  ActivityModule();

  @override
  String get id => 'activity';

  @override
  String? get flagKey => 'waddlebot.activity';

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(path: '/activity', builder: (_, _) => const ActivityScreen()),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      label: 'Activity',
      icon: Icons.bolt_outlined,
      selectedIcon: Icons.bolt,
      route: '/activity',
    ),
  ];
}
