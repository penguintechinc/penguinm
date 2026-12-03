import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'lookup_screen.dart';
import 'resource_detail_screens.dart';
import 'static_views_screens.dart';
import 'widgets/lookup_widgets.dart';

/// Feature module contributing Elder's universal search, `village_id`
/// resolution, infrastructure/SBOM/runbook detail pages, and read-only
/// diagram/flow/stream/CodeRun viewers.
class LookupModule implements FeatureModule {
  /// Creates a [LookupModule].
  const LookupModule();

  @override
  String get id => 'lookup';

  @override
  String? get flagKey => null;

  @override
  List<Override> get providerOverrides => const <Override>[];

  @override
  Future<void> init(Ref ref) async {}

  @override
  List<NavigationDestinationSpec> get destinations =>
      const <NavigationDestinationSpec>[
        NavigationDestinationSpec(
          route: '/lookup',
          label: 'Lookup',
          icon: Icons.search_outlined,
          selectedIcon: Icons.search,
        ),
      ];

  @override
  List<RouteBase> routes(Ref ref) => <RouteBase>[
    GoRoute(
      path: '/lookup',
      builder: (BuildContext context, GoRouterState state) => LookupScreen(
        initialQuery: state.uri.queryParameters['q'],
        initialCategory: state.uri.queryParameters['category'],
      ),
    ),
    GoRoute(
      path: '/lookup/entity/:id',
      builder: (BuildContext context, GoRouterState state) => _parsePositiveId(
        state: state,
        title: 'Entity',
        field: 'entity_id',
        builder: (int id) => EntityDetailScreen(entityId: id),
      ),
    ),
    GoRoute(
      path: '/lookup/service/:id',
      builder: (BuildContext context, GoRouterState state) => _parsePositiveId(
        state: state,
        title: 'Service',
        field: 'service_id',
        builder: (int id) => ServiceDetailScreen(serviceId: id),
      ),
    ),
    GoRoute(
      path: '/lookup/vuln/:id',
      builder: (BuildContext context, GoRouterState state) => _parsePositiveId(
        state: state,
        title: 'Vulnerability',
        field: 'vulnerability_id',
        builder: (int id) => VulnerabilityDetailScreen(vulnerabilityId: id),
      ),
    ),
    GoRoute(
      path: '/lookup/doc/:slug',
      builder: (BuildContext context, GoRouterState state) =>
          DocumentDetailScreen(
            slug: state.pathParameters['slug'] ?? '',
            isPage: false,
          ),
    ),
    GoRoute(
      path: '/lookup/page/:slug',
      builder: (BuildContext context, GoRouterState state) =>
          DocumentDetailScreen(
            slug: state.pathParameters['slug'] ?? '',
            isPage: true,
          ),
    ),
    GoRoute(
      path: '/lookup/diagram/:id',
      builder: (BuildContext context, GoRouterState state) {
        final extra = state.extra;
        final initialPreview = extra is DiagramPreview ? extra : null;
        return _parsePositiveId(
          state: state,
          title: 'Diagram',
          field: 'diagram_id',
          builder: (int id) => StaticDiagramScreen(
            diagramId: id,
            initialPreview: initialPreview,
          ),
        );
      },
    ),
    GoRoute(
      path: '/lookup/flow/:id',
      builder: (BuildContext context, GoRouterState state) => _parsePositiveId(
        state: state,
        title: 'Flow',
        field: 'flow_id',
        builder: (int id) => StaticFlowScreen(flowId: id),
      ),
    ),
    GoRoute(
      path: '/lookup/stream/:id',
      builder: (BuildContext context, GoRouterState state) => _parsePositiveId(
        state: state,
        title: 'Stream',
        field: 'stream_id',
        builder: (int id) => StaticStreamScreen(streamId: id),
      ),
    ),
    GoRoute(
      path: '/lookup/run/:id',
      builder: (BuildContext context, GoRouterState state) => _parsePositiveId(
        state: state,
        title: 'CodeRun',
        field: 'function_id',
        builder: (int id) => CodeRunDetailScreen(functionId: id),
      ),
    ),
    GoRoute(
      path: '/lookup/run-exec/:execId',
      builder: (BuildContext context, GoRouterState state) =>
          CodeRunExecutionScreen(
            executionId: state.pathParameters['execId'] ?? '',
          ),
    ),
  ];

  static Widget _parsePositiveId({
    required GoRouterState state,
    required String title,
    required String field,
    required Widget Function(int id) builder,
  }) {
    final raw = state.pathParameters['id'] ?? '';
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed <= 0) {
      return InvalidRouteIdScreen(title: title, field: field, rawValue: raw);
    }
    return builder(parsed);
  }
}
