import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';
import 'profile_screen.dart';

/// User profile and preferences module (`/profile`).
class ProfileModule extends FeatureModule {
  /// Creates the [ProfileModule].
  ProfileModule();

  @override
  String get id => 'profile';

  @override
  String? get flagKey => 'waddlebot.profile';

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen()),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      label: 'Profile',
      icon: Icons.person_outline,
      selectedIcon: Icons.person,
      route: '/profile',
    ),
  ];
}
