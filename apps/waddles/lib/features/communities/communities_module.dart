import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';
import 'communities_screen.dart';

/// Communities discovery and selection module (`/`).
///
/// Kept ungated (`flagKey == null`) so Waddles always has a reachable home
/// route regardless of feature flag state.
class CommunitiesModule extends FeatureModule {
  /// Creates the [CommunitiesModule].
  CommunitiesModule();

  @override
  String get id => 'communities';

  @override
  String? get flagKey => null;

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(path: '/', builder: (_, _) => const CommunitiesScreen()),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      label: 'Communities',
      icon: Icons.groups_outlined,
      selectedIcon: Icons.groups,
      route: '/',
    ),
  ];
}
