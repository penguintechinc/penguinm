import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';
import 'leaderboard_screen.dart';

/// Community reputation and leaderboards module (`/reputation`).
class LeaderboardModule extends FeatureModule {
  /// Creates the [LeaderboardModule].
  LeaderboardModule();

  @override
  String get id => 'reputation';

  @override
  String? get flagKey => 'waddlebot.reputation';

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(path: '/reputation', builder: (_, _) => const LeaderboardScreen()),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      label: 'Ranks',
      icon: Icons.emoji_events_outlined,
      selectedIcon: Icons.emoji_events,
      route: '/reputation',
    ),
  ];
}
