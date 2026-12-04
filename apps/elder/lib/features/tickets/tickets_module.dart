import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'helpdesk_detail_screen.dart';
import 'issue_detail_screen.dart';
import 'tickets_list_screen.dart';

/// Tickets feature module for Elder covering operational Incidents, Issues,
/// and module-gated Helpdesk tickets with offline cache and sync support.
class TicketsModule implements FeatureModule {
  /// Creates a [TicketsModule].
  const TicketsModule();

  /// Server module identifier (`tickets`) matching Elder's `/api/v1/modules` key.
  @override
  String get id => 'tickets';

  /// Ungated at the shell level (`null`); internal Helpdesk sub-features gate
  /// dynamically on `elderEffectiveModulesProvider`.
  @override
  String? get flagKey => null;

  /// Navigation destination registered in `ResponsiveScaffold`.
  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      route: '/tickets',
      label: 'Tickets',
      icon: Icons.confirmation_number_outlined,
      selectedIcon: Icons.confirmation_number,
    ),
  ];

  /// Registers `/tickets`, `/tickets/helpdesk/:id`, and `/tickets/:id` routes,
  /// failing loud with [ErrorView] when a numeric ID parameter is invalid.
  @override
  List<RouteBase> routes(Ref ref) => <RouteBase>[
    GoRoute(
      path: '/tickets',
      name: '/tickets',
      builder: (context, state) => const TicketsListScreen(),
    ),
    GoRoute(
      path: '/tickets/helpdesk/:id',
      name: '/tickets/helpdesk/:id',
      builder: (context, state) {
        final id = int.tryParse(state.pathParameters['id'] ?? '');
        if (id == null || id <= 0) {
          return Scaffold(
            appBar: AppBar(title: const Text('Invalid Helpdesk Ticket')),
            body: const ErrorView(
              failure: ValidationFailure('id', 'Invalid helpdesk ticket ID'),
            ),
          );
        }
        return HelpdeskDetailScreen(ticketId: id);
      },
    ),
    GoRoute(
      path: '/tickets/:id',
      name: '/tickets/:id',
      builder: (context, state) {
        final id = int.tryParse(state.pathParameters['id'] ?? '');
        if (id == null || id <= 0) {
          return Scaffold(
            appBar: AppBar(title: const Text('Invalid Issue')),
            body: const ErrorView(
              failure: ValidationFailure('id', 'Invalid issue ID'),
            ),
          );
        }
        return IssueDetailScreen(issueId: id);
      },
    ),
  ];

  /// No module-specific provider overrides; uses Elder's core providers.
  @override
  List<Override> get providerOverrides => const [];

  /// No async startup work needed for the tickets module.
  @override
  Future<void> init(Ref ref) async {}
}
