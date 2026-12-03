import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'elder_ai_screen.dart';

/// Elder AI feature module providing the `/ai` route with AI Research
/// (MCP-backed copilot) and the AI Governance Inventory catalog.
class AiModule implements FeatureModule {
  /// Creates an ungated [AiModule] registration for Elder.
  const AiModule();

  @override
  String get id => 'ai';

  @override
  String? get flagKey => null;

  @override
  List<RouteBase> routes(Ref ref) => <RouteBase>[
    GoRoute(
      path: '/ai',
      builder: (context, state) => ElderAiScreen(
        initialQuery: state.uri.queryParameters['q'],
        initialTab: state.uri.queryParameters['tab'],
      ),
    ),
  ];

  @override
  List<NavigationDestinationSpec> get destinations =>
      const <NavigationDestinationSpec>[
        NavigationDestinationSpec(
          route: '/ai',
          label: 'Elder AI',
          icon: Icons.auto_awesome_outlined,
          selectedIcon: Icons.auto_awesome,
        ),
      ];

  @override
  List<Override> get providerOverrides => const <Override>[];

  @override
  Future<void> init(Ref ref) async {}
}
