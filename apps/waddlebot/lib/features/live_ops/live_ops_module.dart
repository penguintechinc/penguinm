import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'live_ops_screen.dart';

/// Feature module for the Live Ops command deck (`/live`).
///
/// Serves as WaddleBot's ungated home route (`flagKey == null`, per ruling R35)
/// so active streamers, moderators, and community admins always have an
/// accessible operational deck.
class LiveOpsModule extends FeatureModule {
  /// Creates a [LiveOpsModule].
  LiveOpsModule();

  /// Server module identifier (`live_ops`).
  @override
  String get id => 'live_ops';

  /// Ungated home route (`null` per ruling R35).
  @override
  String? get flagKey => null;

  /// Route contributed by this module (`/live`).
  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(path: '/live', builder: (context, state) => const LiveOpsScreen()),
  ];

  /// Navigation destination for the Live Ops tab.
  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      route: '/live',
      label: 'Live Ops',
      icon: Icons.bolt_outlined,
      selectedIcon: Icons.bolt,
    ),
  ];

  /// No module-level provider overrides required.
  @override
  List<Override> get providerOverrides => const [];
}
