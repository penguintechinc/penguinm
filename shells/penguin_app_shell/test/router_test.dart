import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_flags/penguin_flags.dart';
import 'package:penguin_telemetry/penguin_telemetry.dart' show StandardMetrics;
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_ui/penguin_ui.dart';

class _HomeModule extends FeatureModule {
  _HomeModule({this.flagKeyOverride});

  final String? flagKeyOverride;

  @override
  String get id => 'home';

  @override
  String? get flagKey => flagKeyOverride;

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(
      path: '/home',
      builder: (context, state) => Column(
        children: [
          const Text('HOME_CONTENT'),
          TextButton(
            onPressed: () => context.push('/home/detail'),
            child: const Text('Push detail'),
          ),
        ],
      ),
      routes: [
        GoRoute(
          path: 'detail',
          builder: (context, state) => const Text('HOME_DETAIL'),
        ),
      ],
    ),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      route: '/home',
      label: 'Home',
      icon: Icons.home,
      selectedIcon: Icons.home,
    ),
  ];
}

class _TicketsModule extends FeatureModule {
  @override
  String get id => 'tickets';

  @override
  String? get flagKey => 'product.tickets';

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(
      path: '/tickets',
      builder: (context, state) => const Text('TICKETS_LIST'),
      routes: [
        GoRoute(
          path: ':id',
          builder: (context, state) =>
              Text('TICKET_${state.pathParameters['id']}'),
        ),
      ],
    ),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      route: '/tickets',
      label: 'Tickets',
      icon: Icons.confirmation_number,
      selectedIcon: Icons.confirmation_number,
    ),
  ];
}

AppConfig _config() => AppConfig(
  productKey: 'product',
  appVersion: '1.0.0',
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('https://api.product.example'),
  licenseServerUrl: 'https://license.penguintech.io',
);

Session _session() => Session(
  accessToken: 'fake-token',
  expiresAt: DateTime.now().add(const Duration(hours: 1)),
  claims: JwtClaims.fromJson(const {}),
);

/// In-memory [SessionStore] stand-in — the real default touches
/// `flutter_secure_storage`, which has no working platform implementation
/// under `flutter_test`.
class _FakeSessionStore extends SessionStore {
  _FakeSessionStore([this._stored]);

  Session? _stored;

  @override
  Future<Session?> load() async => _stored;

  @override
  Future<void> save(Session session) async {
    _stored = session;
  }

  @override
  Future<void> clear() async {
    _stored = null;
  }
}

class _Harness extends StatelessWidget {
  const _Harness({required this.manifest});

  final AppManifest manifest;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        goRouterProvider.overrideWith((ref) => buildGoRouter(ref, manifest)),
      ],
      child: Consumer(
        builder: (context, ref, _) =>
            MaterialApp.router(routerConfig: ref.watch(goRouterProvider)),
      ),
    );
  }
}

Future<(ProviderContainer, FakeFlagSource, FeatureFlags)>
_pumpAuthenticatedHarness(
  WidgetTester tester,
  AppManifest manifest, {
  required Map<String, Object?> initialFlags,
}) async {
  final flagSource = FakeFlagSource(initialResult: Result.ok(initialFlags));
  final featureFlags = FeatureFlags(
    config: FlagsConfig(
      productKey: 'product',
      // FeatureFlags only calls FlagSource.fetch when both are set.
      posthogHost: 'https://posthog.example',
      posthogProjectKey: 'phc_test',
      licenseServerUrl: Uri.parse('https://license.penguintech.io'),
    ),
    flags: flagSource,
    license: FakeLicenseSource(),
    cache: InMemoryFlagCache(),
    log: ConsoleLogger(),
  );
  await featureFlags.initialize(distinctId: 'test');
  await featureFlags.refresh(distinctId: 'test');

  final authBackend = FakeAuthBackend()..queueLogin(Result.ok(_session()));

  final overrides = <Override>[
    featureFlagsProvider.overrideWithValue(featureFlags),
    authBackendProvider.overrideWithValue(authBackend),
    sessionStoreProvider.overrideWithValue(_FakeSessionStore()),
    apiClientProvider.overrideWith(
      (ref) => PenguinApiClient(
        config: _config(),
        tokens: ref.watch(authControllerProvider.notifier),
      ),
    ),
  ];

  late final ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: Consumer(
        builder: (context, ref, _) {
          container = ProviderScope.containerOf(context);
          return _Harness(manifest: manifest);
        },
      ),
    ),
  );
  await container
      .read(authControllerProvider.notifier)
      .login(const LoginRequest.interactive());
  await tester.pumpAndSettle();
  return (container, flagSource, featureFlags);
}

AppManifest _twoModuleManifest({String? homeFlagKey}) => AppManifest(
  productKey: 'product',
  appName: 'Test App',
  appVersion: '1.0.0',
  config: _config(),
  auth: AuthConfig.hosted(
    issuer: Uri.parse('https://api.product.example'),
    clientId: 'test',
    redirectUri: 'io.penguintech.test://oauth/callback',
  ),
  features: [
    _HomeModule(flagKeyOverride: homeFlagKey),
    _TicketsModule(),
  ],
  homeRoute: '/home',
);

void main() {
  testWidgets(
    'flag ON with >=2 destinations: module routes and navigation destinations are present',
    (tester) async {
      await _pumpAuthenticatedHarness(
        tester,
        _twoModuleManifest(),
        initialFlags: {'product.tickets': true},
      );

      expect(find.text('HOME_CONTENT'), findsOneWidget);
      expect(find.byIcon(Icons.home), findsOneWidget);
      expect(find.byIcon(Icons.confirmation_number), findsOneWidget);

      await tester.tap(find.byIcon(Icons.confirmation_number));
      await tester.pumpAndSettle();
      expect(find.text('TICKETS_LIST'), findsOneWidget);
    },
  );

  testWidgets(
    'flag OFF: flagged route redirects to manifest.homeRoute and hides its destination',
    (tester) async {
      final (container, _, _) = await _pumpAuthenticatedHarness(
        tester,
        _twoModuleManifest(),
        initialFlags: {'product.tickets': false},
      );

      // Only 1 destination is enabled (<2), so ResponsiveScaffold hides the
      // nav bar altogether, and navigating to /tickets redirects back to /home.
      expect(find.text('HOME_CONTENT'), findsOneWidget);
      expect(find.byIcon(Icons.confirmation_number), findsNothing);

      final router = ProviderScope.containerOf(
        tester.element(find.text('HOME_CONTENT')),
      ).read(goRouterProvider);
      router.go('/tickets');
      await tester.pumpAndSettle();
      expect(find.text('HOME_CONTENT'), findsOneWidget);
      expect(find.text('TICKETS_LIST'), findsNothing);

      // Nested flagged sub-route also redirects to /home when flag is OFF.
      router.go('/tickets/42');
      await tester.pumpAndSettle();
      expect(find.text('HOME_CONTENT'), findsOneWidget);
      expect(find.text('TICKET_42'), findsNothing);

      // Unknown routes still hit errorBuilder's Page not found screen.
      router.go('/does-not-exist');
      await tester.pumpAndSettle();
      expect(find.text('Page not found: /does-not-exist'), findsOneWidget);

      // Suppress unused local warning while ensuring container stays valid.
      expect(container.read(authControllerProvider), isA<Authenticated>());
    },
  );

  testWidgets(
    'redirect loop guard: flagged homeRoute OFF does not loop when already at homeRoute',
    (tester) async {
      await _pumpAuthenticatedHarness(
        tester,
        _twoModuleManifest(homeFlagKey: 'product.home'),
        initialFlags: {'product.home': false, 'product.tickets': true},
      );

      expect(tester.takeException(), isNull);
      expect(find.text('HOME_CONTENT'), findsOneWidget);
    },
  );

  testWidgets(
    'GoRouter does not reset navigation stack when FeatureFlags.refresh completes',
    (tester) async {
      final (_, flagSource, featureFlags) = await _pumpAuthenticatedHarness(
        tester,
        _twoModuleManifest(),
        initialFlags: {'product.tickets': false},
      );

      final router = ProviderScope.containerOf(
        tester.element(find.text('HOME_CONTENT')),
      ).read(goRouterProvider);

      // Push a detail route onto the navigation stack.
      await tester.tap(find.text('Push detail'));
      await tester.pumpAndSettle();
      expect(find.text('HOME_DETAIL'), findsOneWidget);
      expect(find.byIcon(Icons.confirmation_number), findsNothing);

      // Now refresh flags so product.tickets flips ON.
      flagSource.setResult(const Result.ok({'product.tickets': true}));
      await featureFlags.refresh(distinctId: 'test');
      await tester.pumpAndSettle();

      // Router instance is preserved (stack still on /home/detail, not reset
      // back to /home), while AppShellScaffold live-updates destinations!
      expect(find.text('HOME_DETAIL'), findsOneWidget);
      expect(find.byIcon(Icons.confirmation_number), findsOneWidget);
      expect(router.canPop(), isTrue);

      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('HOME_CONTENT'), findsOneWidget);
    },
  );

  testWidgets(
    'AppShellScaffold uses longest-prefix match so sub-routes keep parent tab selected',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final destinations = const [
        NavigationDestinationSpec(
          route: '/',
          label: 'Root',
          icon: Icons.home,
          selectedIcon: Icons.home,
        ),
        NavigationDestinationSpec(
          route: '/tickets',
          label: 'Tickets',
          icon: Icons.confirmation_number,
          selectedIcon: Icons.confirmation_number,
        ),
        NavigationDestinationSpec(
          route: '/tickets/archive',
          label: 'Archive',
          icon: Icons.archive,
          selectedIcon: Icons.archive,
        ),
      ];

      Future<int> selectedFor(String path) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: AppShellScaffold(
                destinations: destinations,
                currentPath: path,
                child: const Text('BODY'),
              ),
            ),
          ),
        );
        return tester
            .widget<NavigationBar>(find.byType(NavigationBar))
            .selectedIndex;
      }

      // Root matches only exact '/'.
      expect(await selectedFor('/'), 0);
      // Detail sub-route '/tickets/42' keeps '/tickets' selected.
      expect(await selectedFor('/tickets/42'), 1);
      // More specific '/tickets/archive/9' picks '/tickets/archive' over '/tickets'.
      expect(await selectedFor('/tickets/archive/9'), 2);
      // Sibling '/tickets-other' must NOT prefix-match '/tickets'.
      expect(await selectedFor('/tickets-other'), 0);
    },
  );

  testWidgets(
    'authRedirect settles from Unknown without losing deep link before Unauthenticated/Authenticated',
    (tester) async {
      final flagSource = FakeFlagSource(
        initialResult: const Result.ok({'product.tickets': true}),
      );
      final featureFlags = FeatureFlags(
        config: FlagsConfig(
          productKey: 'product',
          posthogHost: 'https://posthog.example',
          posthogProjectKey: 'phc_test',
          licenseServerUrl: Uri.parse('https://license.penguintech.io'),
        ),
        flags: flagSource,
        license: FakeLicenseSource(),
        cache: InMemoryFlagCache(),
        log: ConsoleLogger(),
      );
      await featureFlags.initialize(distinctId: 'test');
      await featureFlags.refresh(distinctId: 'test');

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            featureFlagsProvider.overrideWithValue(featureFlags),
            authBackendProvider.overrideWithValue(FakeAuthBackend()),
            sessionStoreProvider.overrideWithValue(
              _FakeSessionStore(_session()),
            ),
            apiClientProvider.overrideWith(
              (ref) => PenguinApiClient(
                config: _config(),
                tokens: ref.watch(authControllerProvider.notifier),
              ),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return _Harness(manifest: _twoModuleManifest());
            },
          ),
        ),
      );
      await tester.pump();

      // Still AuthState.unknown -> ShellRoute renders LoadingView instead of
      // mounting HOME_CONTENT or flickering to /login.
      expect(container.read(authControllerProvider), isA<Unknown>());
      expect(find.text('Continue to sign in'), findsNothing);
      expect(find.text('HOME_CONTENT'), findsNothing);
      expect(find.byType(LoadingView), findsOneWidget);

      // Once initialize() settles to Authenticated, it stays authenticated
      // and mounts HOME_CONTENT.
      await container.read(authControllerProvider.notifier).initialize();
      await tester.pumpAndSettle();
      expect(container.read(authControllerProvider), isA<Authenticated>());
      expect(find.text('HOME_CONTENT'), findsOneWidget);
    },
  );

  testWidgets(
    'ShellRoute does not mount home child initState while Unknown or Unauthenticated',
    (tester) async {
      var initCount = 0;

      final probeModule = _CallbackHomeModule(
        onInit: () {
          initCount++;
        },
      );
      final manifest = AppManifest(
        productKey: 'product',
        appName: 'Test App',
        appVersion: '1.0.0',
        config: _config(),
        auth: AuthConfig.hosted(
          issuer: Uri.parse('https://api.product.example'),
          clientId: 'test',
          redirectUri: 'io.penguintech.test://oauth/callback',
        ),
        features: [probeModule],
        homeRoute: '/home',
      );

      final flagSource = FakeFlagSource(initialResult: const Result.ok({}));
      final featureFlags = FeatureFlags(
        config: FlagsConfig(
          productKey: 'product',
          posthogHost: 'https://posthog.example',
          posthogProjectKey: 'phc_test',
          licenseServerUrl: Uri.parse('https://license.penguintech.io'),
        ),
        flags: flagSource,
        license: FakeLicenseSource(),
        cache: InMemoryFlagCache(),
        log: ConsoleLogger(),
      );
      await featureFlags.initialize(distinctId: 'test');

      final authBackend = FakeAuthBackend()..queueLogin(Result.ok(_session()));
      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            featureFlagsProvider.overrideWithValue(featureFlags),
            authBackendProvider.overrideWithValue(authBackend),
            sessionStoreProvider.overrideWithValue(_FakeSessionStore()),
            apiClientProvider.overrideWith(
              (ref) => PenguinApiClient(
                config: _config(),
                tokens: ref.watch(authControllerProvider.notifier),
              ),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return _Harness(manifest: manifest);
            },
          ),
        ),
      );
      await tester.pump();

      // Pre-auth (Unknown): LoadingView shown, home child initState not called.
      expect(container.read(authControllerProvider), isA<Unknown>());
      expect(initCount, 0);
      expect(find.byType(LoadingView), findsOneWidget);

      // Settles to Unauthenticated -> redirects to login, still never mounts home.
      await container.read(authControllerProvider.notifier).initialize();
      await tester.pumpAndSettle();
      expect(container.read(authControllerProvider), isA<Unauthenticated>());
      expect(initCount, 0);

      // Login -> Authenticated: home child finally mounts once.
      await container
          .read(authControllerProvider.notifier)
          .login(const LoginRequest.interactive());
      await tester.pumpAndSettle();
      expect(container.read(authControllerProvider), isA<Authenticated>());
      expect(initCount, 1);
      expect(find.text('PROBE_HOME'), findsOneWidget);
    },
  );

  testWidgets(
    'RouteMetricsObserver records a histogram and a span per navigation',
    (tester) async {
      final metrics = _RecordingMetricsSink();
      final traces = _RecordingTraceSink();
      final observer = RouteMetricsObserver(metrics: metrics, traces: traces);

      await tester.pumpWidget(
        MaterialApp(navigatorObservers: [observer], home: const Text('root')),
      );
      await tester.pumpAndSettle();

      expect(traces.spans, isNotEmpty);
      expect(metrics.histograms, isNotEmpty);
      expect(metrics.histograms.single.$1, StandardMetrics.routeLoadDuration);
    },
  );

  testWidgets('RouteMetricsObserver also records on didReplace', (
    tester,
  ) async {
    final metrics = _RecordingMetricsSink();
    final traces = _RecordingTraceSink();
    final observer = RouteMetricsObserver(metrics: metrics, traces: traces);

    // A pumped widget tree is needed for the scheduler to actually run a
    // post-frame callback when `pump()` is called below.
    await tester.pumpWidget(const MaterialApp(home: Text('root')));

    final route = MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/replaced'),
      builder: (context) => const Text('replaced'),
    );
    observer.didReplace(newRoute: route, oldRoute: null);
    await tester.pump(const Duration(milliseconds: 20));

    expect(metrics.histograms.single.$1, StandardMetrics.routeLoadDuration);
    expect((traces.spans.single as _RecordingSpan).ended, isTrue);

    // didReplace with no newRoute is a deliberate no-op.
    observer.didReplace(newRoute: null, oldRoute: null);
    expect(metrics.histograms, hasLength(1));
  });
}

class _RecordingMetricsSink implements MetricsSink {
  final List<(String, num)> histograms = [];

  @override
  void counter(
    String name,
    num value, {
    Map<String, Object?> attributes = const {},
  }) {}

  @override
  void histogram(
    String name,
    num value, {
    Map<String, Object?> attributes = const {},
  }) {
    histograms.add((name, value));
  }

  @override
  void gauge(
    String name,
    num value, {
    Map<String, Object?> attributes = const {},
  }) {}
}

class _RecordingTraceSink implements TraceSink {
  final List<SpanHandle> spans = [];

  @override
  SpanHandle startSpan(
    String name, {
    SpanHandle? parent,
    Map<String, Object?> attributes = const {},
  }) {
    final span = _RecordingSpan();
    spans.add(span);
    return span;
  }
}

class _RecordingSpan implements SpanHandle {
  bool ended = false;

  @override
  void setAttribute(String key, Object? value) {}

  @override
  void recordError(Object error, [StackTrace? stack]) {}

  @override
  void end() {
    ended = true;
  }

  @override
  String get traceparent => '';
}

class _CallbackHomeModule extends FeatureModule {
  _CallbackHomeModule({required this.onInit});

  final VoidCallback onInit;

  @override
  String get id => 'probe-home';

  @override
  String? get flagKey => null;

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(
      path: '/home',
      builder: (context, state) => _ProbeWidget(onInit: onInit),
    ),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      route: '/home',
      label: 'Home',
      icon: Icons.home,
      selectedIcon: Icons.home,
    ),
  ];
}

class _ProbeWidget extends StatefulWidget {
  const _ProbeWidget({required this.onInit});

  final VoidCallback onInit;

  @override
  State<_ProbeWidget> createState() => _ProbeWidgetState();
}

class _ProbeWidgetState extends State<_ProbeWidget> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const Text('PROBE_HOME');
}
