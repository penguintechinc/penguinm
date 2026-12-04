import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'oncall_dashboard_screen.dart';
import 'rotation_detail_screen.dart';

/// On-Call feature module for Elder providing active incident visibility,
/// responder schedules, operational approval queues, and shift overrides.
class OnCallModule implements FeatureModule {
  /// Creates an [OnCallModule] instance.
  const OnCallModule();

  /// Module identifier matching the Elder server `oncall` module key.
  @override
  String get id => 'oncall';

  /// Ungated module (`null`) so on-call triage stays reachable without a
  /// separate PostHog module gate.
  @override
  String? get flagKey => null;

  /// Navigation destination contributed to [ResponsiveScaffold].
  @override
  List<NavigationDestinationSpec> get destinations =>
      const <NavigationDestinationSpec>[
        NavigationDestinationSpec(
          route: '/oncall',
          label: 'On-Call',
          icon: Icons.notifications_active_outlined,
          selectedIcon: Icons.notifications_active,
        ),
      ];

  /// Registers `/oncall` ([OnCallDashboardScreen]) and `/oncall/rotations/:id`
  /// ([RotationDetailScreen]), failing loudly with [ErrorView] on non-numeric IDs.
  @override
  List<RouteBase> routes(Ref ref) => <RouteBase>[
    GoRoute(
      path: '/oncall',
      builder: (context, state) => const OnCallDashboardScreen(),
    ),
    GoRoute(
      path: '/oncall/rotations/:id',
      builder: (context, state) {
        final rawId = state.pathParameters['id'];
        final rotationId = rawId == null ? null : int.tryParse(rawId.trim());
        if (rotationId == null || rotationId <= 0) {
          return Scaffold(
            appBar: AppBar(title: const Text('Rotation Detail')),
            body: const ErrorView(
              failure: ValidationFailure(
                'rotation ID',
                'Rotation ID must be a positive integer.',
              ),
            ),
          );
        }
        return RotationDetailScreen(rotationId: rotationId);
      },
    ),
  ];

  /// No extra Riverpod overrides required; reads shared Elder providers.
  @override
  List<Override> get providerOverrides => const <Override>[];

  /// No async startup work needed for the On-Call module.
  @override
  Future<void> init(Ref ref) async {}
}
