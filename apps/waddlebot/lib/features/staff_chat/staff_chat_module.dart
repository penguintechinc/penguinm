import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'staff_chat_screen.dart';

/// Private Admin and Moderator backstage communication feature module.
///
/// Gated behind the `waddlebot.waddlebot.staff_chat` PostHog feature flag.
class StaffChatModule implements FeatureModule {
  /// Creates a [StaffChatModule].
  const StaffChatModule();

  /// Unique feature module identifier.
  @override
  String get id => 'staff_chat';

  /// PostHog feature flag key controlling access to Staff Chat.
  @override
  String? get flagKey => 'waddlebot.waddlebot.staff_chat';

  /// Routes registered by the Staff Chat feature.
  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(
      path: '/staff-chat',
      builder: (context, state) => const StaffChatScreen(),
    ),
  ];

  /// Navigation destination displayed in the adaptive app shell.
  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      route: '/staff-chat',
      label: 'Staff Chat',
      icon: Icons.lock_outline,
      selectedIcon: Icons.lock,
    ),
  ];

  /// No module-specific provider overrides required.
  @override
  List<Override> get providerOverrides => const [];

  /// No async initialization required at app startup.
  @override
  Future<void> init(Ref ref) async {}
}
