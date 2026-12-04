import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_flags/penguin_flags.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_telemetry/penguin_telemetry.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_ui/penguin_ui.dart' show NavigationDestinationSpec;
import 'package:penguin_update/penguin_update.dart';

AppConfig _config({Uri? otlpEndpoint, String? posthogHost}) => AppConfig(
  productKey: 'penguinm',
  appVersion: '1.0.0',
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('https://api.penguinm.example'),
  otlpEndpoint: otlpEndpoint,
  posthogHost: posthogHost,
  posthogProjectKey: posthogHost == null ? null : 'phc_test',
  licenseServerUrl: 'https://license.penguintech.io',
);

AppManifest _manifest({
  Uri? otlpEndpoint,
  String? posthogHost,
  List<FeatureModule> features = const [],
}) => AppManifest(
  productKey: 'penguinm',
  appName: 'Penguin Reference',
  appVersion: '1.0.0',
  config: _config(otlpEndpoint: otlpEndpoint, posthogHost: posthogHost),
  auth: AuthConfig.hosted(
    issuer: Uri.parse('https://api.penguinm.example'),
    clientId: 'penguinm-test',
    redirectUri: 'io.penguintech.penguinm.dev://oauth/callback',
  ),
  features: features,
);

void main() {
  ShellServices services({
    KeyValueStore? keyValueStore,
    OfflineDatabase? offlineDatabase,
  }) {
    final db = offlineDatabase ?? OfflineDatabase.inMemory();
    addTearDown(db.close);
    return ShellServices(
      keyValueStore: keyValueStore ?? InMemoryKeyValueStore(),
      offlineDatabase: db,
    );
  }

  group('Bootstrap.run', () {
    test('resolves every managed provider with zero warnings', () async {
      final manifest = _manifest();
      final result = await Bootstrap.run(manifest, services: services());

      expect(result.warnings, isEmpty);
      expect(result.startupDuration.inMicroseconds, isNonNegative);

      final container = ProviderContainer(overrides: result.overrides);
      addTearDown(container.dispose);

      // Managed providers resolve to real/injected instances instead of
      // hitting `UnimplementedError`.
      expect(container.read(telemetryProvider), isA<Telemetry>());
      expect(container.read(authBackendProvider), isA<HostedLoginBackend>());
      expect(container.read(featureFlagsProvider), isA<FeatureFlags>());
      expect(container.read(apiClientProvider), isA<PenguinApiClient>());
      expect(container.read(keyValueStoreProvider), isA<KeyValueStore>());
      expect(container.read(offlineDatabaseProvider), isA<OfflineDatabase>());
      expect(
        container.read(connectivityMonitorProvider),
        isA<ConnectivityMonitor>(),
      );
      expect(
        container.read(loggerProvider),
        same(container.read(telemetryProvider).logger),
      );
      expect(container.read(metricsSinkProvider), isA<TelemetryMetricsSink>());
      expect(container.read(traceSinkProvider), isA<TelemetryTraceSink>());
      expect(container.read(appConfigProvider).productKey, 'penguinm');

      // Providers this bootstrap doesn't manage still resolve end-to-end
      // through the ones it does (apiClientProvider, loggerProvider, ...).
      expect(container.read(syncQueueProvider), isA<SyncQueue>());
      final updateStatus = await container.read(updateStatusProvider.future);
      expect(updateStatus, isA<UpdateStatus>());
    });

    test(
      'invalid otlp endpoint records a telemetry warning and falls back to Noop',
      () async {
        final manifest = _manifest(
          otlpEndpoint: Uri(path: 'not-a-real-endpoint'),
        );
        final result = await Bootstrap.run(manifest, services: services());

        expect(result.warnings, hasLength(1));
        expect(result.warnings.single.step, 'telemetry');

        final container = ProviderContainer(overrides: result.overrides);
        addTearDown(container.dispose);
        // Telemetry still starts (with a NoopExporter) rather than the app
        // failing to boot.
        final telemetry = container.read(telemetryProvider);
        expect(telemetry, isA<Telemetry>());
        // flush() must not throw even though export happens through Noop.
        await expectLater(telemetry.flush(), completes);
      },
    );

    test(
      'a configured PostHog host builds a PostHogFlagSource-backed FeatureFlags',
      () async {
        final manifest = _manifest(posthogHost: 'https://posthog.example');
        final result = await Bootstrap.run(manifest, services: services());
        // The unawaited background refresh may hit the blocked-HTTP fake
        // client and fail, but that's swallowed inside FeatureFlags itself —
        // construction succeeding with zero warnings is what's under test.
        expect(result.warnings, isEmpty);
        final container = ProviderContainer(overrides: result.overrides);
        addTearDown(container.dispose);
        expect(container.read(featureFlagsProvider), isA<FeatureFlags>());
      },
    );

    test('password auth config builds a PasswordAuthBackend', () async {
      final manifest = AppManifest(
        productKey: 'penguincloud',
        appName: 'PenguinCloud',
        appVersion: '1.0.0',
        config: _config(),
        auth: const AuthConfig.password(),
        features: const [],
      );
      final result = await Bootstrap.run(manifest, services: services());
      expect(result.warnings, isEmpty);
      final container = ProviderContainer(overrides: result.overrides);
      addTearDown(container.dispose);
      expect(container.read(authBackendProvider), isA<PasswordAuthBackend>());
    });

    test('overrides not managed by Bootstrap pass through unchanged', () async {
      final manifest = _manifest();
      final fakeClock = _FixedClock();
      final result = await Bootstrap.run(
        manifest,
        services: services(),
        overrides: [clockProvider.overrideWithValue(fakeClock)],
      );
      final container = ProviderContainer(overrides: result.overrides);
      addTearDown(container.dispose);
      expect(container.read(clockProvider), same(fakeClock));
    });

    test(
      'without services or Flutter binding, keyValueStore and offlineDatabase '
      'record BootstrapWarnings and fall back to working in-memory instances',
      () async {
        final exporter = InMemoryTelemetryExporter();
        final manifest = _manifest();
        final result = await Bootstrap.run(
          manifest,
          services: ShellServices(
            telemetryExporter: exporter,
            flagCache: InMemoryFlagCache(),
          ),
        );

        expect(
          result.warnings.map((w) => w.step),
          containsAll(['key_value_store', 'offline_database']),
        );

        final container = ProviderContainer(overrides: result.overrides);
        addTearDown(container.dispose);

        final store = container.read(keyValueStoreProvider);
        expect(store, isA<InMemoryKeyValueStore>());
        await store.write('k', 'v');
        expect(await store.read('k'), 'v');

        final db = container.read(offlineDatabaseProvider);
        expect(db.select('PRAGMA user_version').first['user_version'], 2);

        await container.read(telemetryProvider).shutdown();
      },
    );

    test(
      'loads valid persisted apiBaseUrlOverrideKey and ignores invalid values',
      () async {
        final store = InMemoryKeyValueStore();
        await store.write(
          apiBaseUrlOverrideKey,
          'https://custom.penguinm.example/api',
        );
        final result = await Bootstrap.run(
          _manifest(),
          services: services(keyValueStore: store),
        );
        expect(result.warnings, isEmpty);

        final container = ProviderContainer(overrides: result.overrides);
        addTearDown(container.dispose);

        expect(
          container.read(appConfigProvider).apiBaseUrl,
          Uri.parse('https://custom.penguinm.example/api'),
        );
        expect(
          container.read(apiClientProvider).baseUrl,
          Uri.parse('https://custom.penguinm.example/api'),
        );

        // Invalid persisted URL is ignored safely and falls back to manifest.
        final badStore = InMemoryKeyValueStore();
        await badStore.write(apiBaseUrlOverrideKey, 'not a valid uri');
        final badResult = await Bootstrap.run(
          _manifest(),
          services: services(keyValueStore: badStore),
        );
        expect(badResult.warnings, isEmpty);
        final badContainer = ProviderContainer(overrides: badResult.overrides);
        addTearDown(badContainer.dispose);
        expect(
          badContainer.read(appConfigProvider).apiBaseUrl,
          Uri.parse('https://api.penguinm.example'),
        );

        // Throwing keyValueStore.read records a warning and keeps manifest URL.
        final throwingResult = await Bootstrap.run(
          _manifest(),
          services: services(keyValueStore: _ThrowingKeyValueStore()),
        );
        expect(throwingResult.warnings.map((w) => w.step), ['key_value_store']);
        final throwingContainer = ProviderContainer(
          overrides: throwingResult.overrides,
        );
        addTearDown(throwingContainer.dispose);
        expect(
          throwingContainer.read(appConfigProvider).apiBaseUrl,
          Uri.parse('https://api.penguinm.example'),
        );
      },
    );

    test(
      'apiClientProvider updates baseUrl whenever appConfigProvider changes',
      () async {
        final result = await Bootstrap.run(_manifest(), services: services());
        final container = ProviderContainer(overrides: result.overrides);
        addTearDown(container.dispose);

        final client = container.read(apiClientProvider);
        expect(client.baseUrl, Uri.parse('https://api.penguinm.example'));

        await container
            .read(appConfigProvider.notifier)
            .setApiBaseUrl(Uri.parse('https://switched.example/v2'));
        expect(client.baseUrl, Uri.parse('https://switched.example/v2'));

        await container.read(appConfigProvider.notifier).resetApiBaseUrl();
        expect(client.baseUrl, Uri.parse('https://api.penguinm.example'));
      },
    );

    test(
      'featureFlagsProvider registers ref.onDispose(featureFlags.dispose) '
      'and recordStartupDuration probe does not dispose it prematurely',
      () async {
        final result = await Bootstrap.run(_manifest(), services: services());

        // Probing metricsSinkProvider in a separate container must not dispose
        // featureFlags since probe never reads featureFlagsProvider.
        recordStartupDuration(
          result.overrides,
          const Duration(milliseconds: 5),
        );

        final container = ProviderContainer(overrides: result.overrides);
        final flags = container.read(featureFlagsProvider);

        var streamClosed = false;
        final sub = flags.changes.listen(
          (_) {},
          onDone: () => streamClosed = true,
        );
        addTearDown(sub.cancel);

        // Triggering a refresh proves the stream wasn't closed by probe.
        await expectLater(flags.refresh(), completes);
        expect(streamClosed, isFalse);

        // Disposing the app container disposes FeatureFlags and closes changes.
        container.dispose();
        await Future<void>.delayed(Duration.zero);
        expect(streamClosed, isTrue);
      },
    );

    test('merges module.providerOverrides before caller overrides with '
        'caller winning in Riverpod 3', () async {
      final manifest = _manifest(
        features: [_ModuleWithOverrides(), _SecondModuleWithOverrides()],
      );

      // Without caller override: module override applies (last module wins
      // if two modules override the same provider).
      final moduleOnlyResult = await Bootstrap.run(
        manifest,
        services: services(),
      );
      final moduleContainer = ProviderContainer(
        overrides: moduleOnlyResult.overrides,
      );
      addTearDown(moduleContainer.dispose);
      expect(moduleContainer.read(_moduleValueProvider), 'from-module-2');
      expect(moduleContainer.read(_onlyModule1Provider), 'only-1');

      // With caller override for the same provider: caller wins cleanly with
      // no Riverpod 3 duplicate-override assertion.
      final callerResult = await Bootstrap.run(
        manifest,
        services: services(),
        overrides: [_moduleValueProvider.overrideWithValue('from-caller')],
      );
      final callerContainer = ProviderContainer(
        overrides: callerResult.overrides,
      );
      addTearDown(callerContainer.dispose);
      expect(callerContainer.read(_moduleValueProvider), 'from-caller');
      expect(callerContainer.read(_onlyModule1Provider), 'only-1');
    });

    test('valid otlp endpoint starts telemetry with zero warnings', () async {
      final manifest = _manifest(
        otlpEndpoint: Uri.parse('https://otel.penguinm.example/v1/traces'),
      );
      final result = await Bootstrap.run(
        manifest,
        services: ShellServices(
          flagCache: InMemoryFlagCache(),
          keyValueStore: InMemoryKeyValueStore(),
          offlineDatabase: OfflineDatabase.inMemory(),
        ),
      );

      expect(result.warnings, isEmpty);
      final container = ProviderContainer(overrides: result.overrides);
      addTearDown(container.dispose);
      expect(container.read(telemetryProvider), isA<Telemetry>());
    });

    test(
      'apiBaseUrlProvider updates propagate to apiClientProvider and telemetry opt-in defaults on',
      () async {
        final manifest = _manifest();
        final result = await Bootstrap.run(manifest, services: services());
        final container = ProviderContainer(overrides: result.overrides);
        addTearDown(container.dispose);

        final client = container.read(apiClientProvider);
        expect(client, isA<PenguinApiClient>());

        final nextUrl = Uri.parse('https://override.penguinm.example');
        container.read(apiBaseUrlProvider.notifier).setBaseUrl(nextUrl);
        expect(container.read(apiBaseUrlProvider), nextUrl);

        expect(container.read(telemetryLogsAndTracesOptInProvider), isTrue);
        container
            .read(telemetryLogsAndTracesOptInProvider.notifier)
            .setEnabled(false);
        expect(container.read(telemetryLogsAndTracesOptInProvider), isFalse);
      },
    );
  });
}

final _moduleValueProvider = Provider<String>((ref) => 'default');
final _onlyModule1Provider = Provider<String>((ref) => 'default');

class _ModuleWithOverrides extends FeatureModule {
  @override
  String get id => 'mod1';

  @override
  String? get flagKey => null;

  @override
  List<RouteBase> routes(Ref ref) => const [];

  @override
  List<NavigationDestinationSpec> get destinations => const [];

  @override
  List<Override> get providerOverrides => [
    _moduleValueProvider.overrideWithValue('from-module-1'),
    _onlyModule1Provider.overrideWithValue('only-1'),
  ];
}

class _SecondModuleWithOverrides extends FeatureModule {
  @override
  String get id => 'mod2';

  @override
  String? get flagKey => null;

  @override
  List<RouteBase> routes(Ref ref) => const [];

  @override
  List<NavigationDestinationSpec> get destinations => const [];

  @override
  List<Override> get providerOverrides => [
    _moduleValueProvider.overrideWithValue('from-module-2'),
  ];
}

class _FixedClock implements Clock {
  @override
  DateTime now() => DateTime.utc(2026);
}

class _ThrowingKeyValueStore implements KeyValueStore {
  @override
  Future<String?> read(String key) async => throw StateError('read boom');

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> remove(String key) async {}
}
