import 'dart:async' show StreamSubscription, unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/flags.dart';
import 'package:penguin_core/telemetry.dart';
import 'package:penguin_core/ui.dart';

import 'app_manifest.dart';
import 'default_login.dart';
import 'feature_module.dart';

/// go_router `NavigatorObserver` recording `app.route.load.duration` (a
/// histogram keyed by route TEMPLATE, never a concrete id — go_router sets
/// `Route.settings.name` to `GoRouterState.name ?? GoRouterState.path`,
/// which is always the matched pattern, e.g. `/items/:id`) and a span per
/// navigation.
class RouteMetricsObserver extends NavigatorObserver {
  /// Creates an observer emitting through [metrics]/[traces].
  RouteMetricsObserver({required this.metrics, required this.traces});

  /// Sink `app.route.load.duration` histograms are recorded to.
  final MetricsSink metrics;

  /// Sink the per-navigation span is started on.
  final TraceSink traces;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null) _record(newRoute);
  }

  void _record(Route<dynamic> route) {
    final template = route.settings.name ?? 'unknown';
    final span = traces.startSpan(
      'route.load',
      attributes: {'route': template},
    );
    final stopwatch = Stopwatch()..start();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      stopwatch.stop();
      metrics.histogram(
        StandardMetrics.routeLoadDuration,
        stopwatch.elapsedMilliseconds,
        attributes: {'route': template},
      );
      span.end();
    });
  }
}

/// Notifies go_router's `refreshListenable` whenever `AuthController`'s
/// state changes, so a login/logout/expiry re-evaluates `redirect`
/// immediately instead of waiting for the next navigation attempt.
class AuthRefreshListenable extends ChangeNotifier {
  /// Subscribes to [ref]'s `authControllerProvider`.
  AuthRefreshListenable(Ref ref) {
    _subscription = ref.listen<AuthState>(
      authControllerProvider,
      (previous, next) => notifyListeners(),
    );
  }

  late final ProviderSubscription<AuthState> _subscription;

  @override
  void dispose() {
    _subscription.close();
    super.dispose();
  }
}

/// Notifies go_router's `refreshListenable` whenever `FeatureFlags.changes`
/// emits, so flagged route gating re-evaluates `redirect` in place without
/// reconstructing `GoRouter` or resetting the navigation stack.
class FlagRefreshListenable extends ChangeNotifier {
  /// Subscribes to [ref]'s `featureFlagsProvider` `changes` stream.
  FlagRefreshListenable(Ref ref) {
    _subscription = ref.read(featureFlagsProvider).changes.listen((_) {
      notifyListeners();
    });
  }

  late final StreamSubscription<void> _subscription;

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

/// Renders the shared chrome scaffold (`ResponsiveScaffold`) around a
/// `ShellRoute`'s matched child, wiring its visible destinations to
/// `context.go`. When [features] is provided, watches `flagRevisionProvider`
/// so visible destinations update live on flag refresh; highlights the
/// active tab via longest-prefix match so sub-routes such as `/tickets/42`
/// keep `/tickets` selected.
class AppShellScaffold extends ConsumerWidget {
  /// Creates the shell scaffold for [features] (or explicit [destinations]),
  /// highlighting [currentPath] and rendering [child] as the body.
  const AppShellScaffold({
    required this.currentPath,
    required this.child,
    this.features,
    this.destinations = const [],
    super.key,
  });

  /// Feature modules whose currently-enabled destinations are displayed.
  final List<FeatureModule>? features;

  /// Explicit fallback destinations used when [features] is null.
  final List<NavigationDestinationSpec> destinations;

  /// The currently matched route path, used to highlight the active
  /// destination.
  final String currentPath;

  /// The routed content for the current match.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visibleDestinations = _resolveDestinations(ref);
    if (visibleDestinations.isEmpty) return child;
    final selectedIndex = _longestPrefixMatch(visibleDestinations, currentPath);
    return ResponsiveScaffold(
      destinations: visibleDestinations,
      selectedIndex: selectedIndex < 0 ? 0 : selectedIndex,
      onSelect: (index) =>
          GoRouter.of(context).go(visibleDestinations[index].route),
      body: child,
    );
  }

  List<NavigationDestinationSpec> _resolveDestinations(WidgetRef ref) {
    final modules = features;
    if (modules == null) return destinations;
    ref.watch(flagRevisionProvider);
    final flags = ref.watch(featureFlagsProvider);
    return [
      for (final module in modules)
        if (module.flagKey == null || flags.isEnabled(module.flagKey!))
          ...module.destinations,
    ];
  }

  static int _longestPrefixMatch(
    List<NavigationDestinationSpec> destinations,
    String currentPath,
  ) {
    var bestIndex = -1;
    var bestLength = -1;
    for (var i = 0; i < destinations.length; i++) {
      final route = destinations[i].route;
      final matches =
          currentPath == route ||
          (route != '/' && currentPath.startsWith('$route/'));
      if (matches && route.length > bestLength) {
        bestLength = route.length;
        bestIndex = i;
      }
    }
    return bestIndex;
  }
}

void _collectRouteFlagKeys(
  Iterable<RouteBase> routes,
  String flagKey,
  Map<RouteBase, String> out,
) {
  for (final route in routes) {
    out[route] = flagKey;
    _collectRouteFlagKeys(route.routes, flagKey, out);
    if (route is StatefulShellRoute) {
      for (final branch in route.branches) {
        _collectRouteFlagKeys(branch.routes, flagKey, out);
      }
    }
  }
}

/// Builds the `GoRouter` for [manifest] once: a top-level login route outside
/// the shell, and a `ShellRoute` registering every module route once.
/// Flagged module routes (`flagKey != null`) are gated in `redirect` (sending
/// disabled routes to `manifest.homeRoute`, guarded against redirect loops),
/// and `AuthRefreshListenable` + `FlagRefreshListenable` trigger redirect
/// re-evaluation in place without rebuilding the `GoRouter` instance.
GoRouter buildGoRouter(Ref ref, AppManifest manifest) {
  final routeFlagKeys = <RouteBase, String>{};
  final moduleRoutes = <RouteBase>[];
  for (final module in manifest.features) {
    final routes = module.routes(ref);
    moduleRoutes.addAll(routes);
    final key = module.flagKey;
    if (key != null) {
      _collectRouteFlagKeys(routes, key, routeFlagKeys);
    }
  }

  final metrics = ref.watch(metricsSinkProvider);
  final traces = ref.watch(traceSinkProvider);
  final authListenable = AuthRefreshListenable(ref);
  final flagListenable = FlagRefreshListenable(ref);
  final refreshListenable = Listenable.merge([authListenable, flagListenable]);

  final router = GoRouter(
    initialLocation: manifest.homeRoute,
    refreshListenable: refreshListenable,
    observers: [RouteMetricsObserver(metrics: metrics, traces: traces)],
    redirect: (context, state) {
      final authState = ref.read(authControllerProvider);
      final authTarget = authRedirect(
        authState,
        state,
        loginPath: manifest.loginRoute,
        homePath: manifest.homeRoute,
      );
      if (authTarget != null) return authTarget;

      if (authState is Unknown) return null;

      final matchedRoute = state.topRoute;
      final flagKey = matchedRoute == null ? null : routeFlagKeys[matchedRoute];
      if (flagKey != null &&
          !ref.read(featureFlagsProvider).isEnabled(flagKey)) {
        if (state.uri.path != manifest.homeRoute) {
          return manifest.homeRoute;
        }
      }
      return null;
    },
    // A dedicated not-found body rather than `ErrorView` — that widget's
    // `messageForFailure` renders a fixed, generic message per `Failure`
    // subtype (never the concrete text passed in), which would misrepresent
    // a gated-off/unknown route as some other kind of application failure.
    errorBuilder: (context, state) => Scaffold(
      body: Center(child: Text('Page not found: ${state.uri.path}')),
    ),
    routes: [
      GoRoute(
        path: manifest.loginRoute,
        builder: (context, state) => Consumer(
          builder: (context, ref, _) =>
              buildLoginScreen(context, ref, manifest),
        ),
      ),
      // `ShellRoute` asserts its `routes` are non-empty, so when the
      // manifest registers no module routes there is no shell route at all.
      // Gate mounting on Authenticated so pre-auth frames (Unknown/
      // Unauthenticated) never instantiate module screens or fire API fetches.
      if (moduleRoutes.isNotEmpty)
        ShellRoute(
          builder: (context, state, child) => Consumer(
            builder: (context, ref, _) {
              final authState = ref.watch(authControllerProvider);
              if (authState is! Authenticated) {
                return const Scaffold(body: LoadingView());
              }
              return AppShellScaffold(
                features: manifest.features,
                currentPath: state.uri.path,
                child: child,
              );
            },
          ),
          routes: moduleRoutes,
        ),
      ...manifest.extraRoutes,
    ],
  );
  ref.onDispose(() {
    router.dispose();
    authListenable.dispose();
    flagListenable.dispose();
  });
  return router;
}
