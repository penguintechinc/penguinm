import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/flags.dart';
import 'package:penguin_core/offline.dart' show OfflineDatabase;
import 'package:penguin_core/rasp.dart';
import 'package:penguin_core/telemetry.dart';
import 'package:penguin_testing/penguin_testing.dart';

const _productKey = 'penguinm';
const _raspFlagKey = '$_productKey.disable-rasp';

AppConfig _config() => AppConfig(
  productKey: _productKey,
  appVersion: '1.0.0',
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('https://api.penguinm.example'),
  licenseServerUrl: 'https://license.penguintech.io',
);

AppManifest _manifest({RaspPolicy raspPolicy = const RaspPolicy()}) =>
    AppManifest(
      productKey: _productKey,
      appName: 'Penguin Reference',
      appVersion: '1.0.0',
      config: _config(),
      auth: AuthConfig.hosted(
        issuer: Uri.parse('https://api.penguinm.example'),
        clientId: 'penguinm-test',
        redirectUri: 'io.penguintech.penguinm.dev://oauth/callback',
      ),
      features: const [],
      raspPolicy: raspPolicy,
    );

/// A [FlagCache] preloaded so `isEnabled(_raspFlagKey)` (the opt-out
/// `disable-rasp` kill switch) resolves to [raspDisabled] as soon as `FeatureFlags.initialize` loads the cache —
/// no PostHog host is configured in [_config], so the background refresh
/// never overwrites this cached snapshot with a fetch of its own.
InMemoryFlagCache _flagCache({required bool raspDisabled}) => InMemoryFlagCache(
  initial: CachedFlags(
    flags: {_raspFlagKey: raspDisabled},
    tier: 'free',
    lastFetched: DateTime.now(),
  ),
);

void main() {
  ShellServices services({
    required FakeRaspEngine raspEngine,
    required bool raspDisabled,
  }) {
    final db = OfflineDatabase.inMemory();
    addTearDown(db.close);
    return ShellServices(
      raspEngine: raspEngine,
      flagCache: _flagCache(raspDisabled: raspDisabled),
      keyValueStore: InMemoryKeyValueStore(),
      offlineDatabase: db,
    );
  }

  group('Bootstrap.run RASP phase', () {
    test(
      'kill switch OFF + policy enabled starts the injected engine',
      () async {
        final fake = FakeRaspEngine();
        final manifest = _manifest(raspPolicy: const RaspPolicy(enabled: true));
        final result = await Bootstrap.run(
          manifest,
          services: services(raspEngine: fake, raspDisabled: false),
        );

        expect(fake.started, isTrue);
        expect(fake.startedWith, isNotNull);
        expect(result.warnings, isEmpty);
        // The guard must be retained beyond `run` returning, or its
        // subscription to `fake.threats` would be eligible for GC.
        expect(Bootstrap.activeRaspGuardForTest, isNotNull);

        final container = ProviderContainer(overrides: result.overrides);
        addTearDown(container.dispose);
        expect(container.read(raspEngineProvider), same(fake));
      },
    );

    test('kill switch ON leaves the engine unstarted', () async {
      final fake = FakeRaspEngine();
      final manifest = _manifest(raspPolicy: const RaspPolicy(enabled: true));
      final result = await Bootstrap.run(
        manifest,
        services: services(raspEngine: fake, raspDisabled: true),
      );

      expect(fake.started, isFalse);
      expect(result.warnings, isEmpty);

      final container = ProviderContainer(overrides: result.overrides);
      addTearDown(container.dispose);
      // No override was appended, so the provider still resolves its
      // package default rather than the injected fake.
      expect(container.read(raspEngineProvider), isA<NoopRaspEngine>());
    });

    test(
      'policy disabled leaves the engine unstarted even with the kill switch OFF',
      () async {
        final fake = FakeRaspEngine();
        final manifest = _manifest(
          raspPolicy: const RaspPolicy(enabled: false),
        );
        final result = await Bootstrap.run(
          manifest,
          services: services(raspEngine: fake, raspDisabled: false),
        );

        expect(fake.started, isFalse);
        expect(result.warnings, isEmpty);
      },
    );

    test(
      'an engine that throws on start never crashes Bootstrap.run',
      () async {
        // FakeRaspEngine.start() throws; RaspGuard.start() (packages/
        // penguin_rasp, already covered by its own test suite) catches
        // that internally, records a `rasp.failure` metric + error log,
        // and returns normally rather than rethrowing — so this never
        // reaches Bootstrap's own try/catch, and no `BootstrapWarning`
        // with step `'rasp'` is produced for an engine-start failure.
        // Bootstrap's surrounding try/catch instead guards the
        // construction steps around the engine (building `RaspGuard`
        // itself, `detectAndroidSdk()`) — exactly like every other
        // fail-soft phase in this file wraps calls that are not expected
        // to throw in practice. What matters here is that Bootstrap.run
        // still completes normally and every other managed provider is
        // still present in the result.
        final fake = FakeRaspEngine(throwOnStart: true);
        final manifest = _manifest(raspPolicy: const RaspPolicy(enabled: true));

        final result = await Bootstrap.run(
          manifest,
          services: services(raspEngine: fake, raspDisabled: false),
        );

        expect(fake.started, isTrue);
        expect(result.warnings.where((w) => w.step == 'rasp'), isEmpty);

        final container = ProviderContainer(overrides: result.overrides);
        addTearDown(container.dispose);
        expect(container.read(telemetryProvider), isA<Telemetry>());
        expect(container.read(featureFlagsProvider), isA<FeatureFlags>());
        expect(container.read(authBackendProvider), isA<AuthBackend>());
        // The engine object itself is still handed to the provider even
        // though its `start()` failed internally — `RaspGuard` treats a
        // failed start as "detection didn't come up", not "the engine
        // reference is unusable", matching the exact bootstrap snippet
        // (`raspEngine = engine;` runs unconditionally once `guard.start()`
        // returns, since that call itself never throws).
        expect(container.read(raspEngineProvider), same(fake));
      },
    );
  });

  group('Bootstrap.run RASP always-on policy', () {
    InMemoryFlagCache unseen() => InMemoryFlagCache(
      initial: CachedFlags(
        flags: const {},
        tier: 'free',
        lastFetched: DateTime.now(),
      ),
    );

    Future<(BootstrapResult, InMemoryTelemetryExporter)> run({
      required FakeRaspEngine fake,
      InMemoryFlagCache? cache,
      bool? isIos,
      bool? isRelease,
      void Function()? onBlock,
    }) async {
      final exporter = InMemoryTelemetryExporter();
      final db = OfflineDatabase.inMemory();
      addTearDown(db.close);
      final result = await Bootstrap.run(
        _manifest(),
        services: ShellServices(
          raspEngine: fake,
          flagCache: cache ?? unseen(),
          telemetryExporter: exporter,
          onRaspBlock: onBlock,
          raspIsIos: isIos,
          raspIsRelease: isRelease,
          raspAndroidSdkDetector: () async => null,
          raspIosVersionDetector: () async => null,
          keyValueStore: InMemoryKeyValueStore(),
          offlineDatabase: db,
        ),
      );
      return (result, exporter);
    }

    Future<void> flush(BootstrapResult r) async {
      final c = ProviderContainer(overrides: r.overrides);
      addTearDown(c.dispose);
      await c.read(telemetryProvider).flush();
    }

    test('rasp starts when disable flag unseen', () async {
      final fake = FakeRaspEngine();
      final (result, _) = await run(fake: fake, isIos: false);
      expect(fake.started, isTrue);
      expect(result.warnings, isEmpty);
    });

    test('rasp skipped when disable-rasp ON', () async {
      final fake = FakeRaspEngine();
      final (result, exporter) = await run(
        fake: fake,
        cache: _flagCache(raspDisabled: true),
        isIos: false,
      );
      await flush(result);
      expect(fake.started, isFalse);
      final warns = exporter.logs.where(
        (l) => l.level == LogLevel.warn && l.message.contains('RASP disabled'),
      );
      expect(warns, hasLength(1));
      final disabled = exporter.metrics.where((m) => m.name == 'rasp.disabled');
      expect(disabled, isNotEmpty);
      expect(
        disabled
            .expand((m) => m.sumPoints)
            .fold<double>(0, (a, p) => a + p.value),
        1,
      );
    });

    test('ios release with empty bundleIds throws RaspConfigError', () async {
      final fake = FakeRaspEngine();
      final exporter = InMemoryTelemetryExporter();
      await expectLater(
        Bootstrap.run(
          _manifest(),
          services: ShellServices(
            raspEngine: fake,
            flagCache: unseen(),
            telemetryExporter: exporter,
            raspIsIos: true,
            raspIsRelease: true,
          ),
        ),
        throwsA(isA<RaspConfigError>()),
      );
      expect(fake.started, isFalse);
      expect(exporter.logs.where((l) => l.level == LogLevel.error), isNotEmpty);
    });

    test('ios debug with empty bundleIds warns and starts android-only '
        'config', () async {
      final fake = FakeRaspEngine();
      final (result, exporter) = await run(
        fake: fake,
        isIos: true,
        isRelease: false,
      );
      expect(fake.started, isTrue);
      expect(fake.startedWith!.bundleIds, isEmpty);
      expect(result.warnings, isEmpty);
      final c = ProviderContainer(overrides: result.overrides);
      addTearDown(c.dispose);
      await c.read(telemetryProvider).flush();
      expect(
        exporter.logs.where(
          (l) => l.level == LogLevel.warn && l.message.contains('bundle'),
        ),
        isNotEmpty,
      );
    });

    test('debug build reports threat without terminating', () async {
      final fake = FakeRaspEngine();
      var terminated = 0;
      final (result, exporter) = await run(
        fake: fake,
        isIos: false,
        isRelease: false,
        onBlock: () => terminated++,
      );
      fake.emit(RaspThreatType.emulator);
      await Future<void>.delayed(Duration.zero);
      await flush(result);
      expect(terminated, 0);
      expect(
        exporter.metrics.where((m) => m.name == 'rasp.threat'),
        isNotEmpty,
      );
    });

    test('release build terminates on a blocking threat', () async {
      final fake = FakeRaspEngine();
      var terminated = 0;
      await run(
        fake: fake,
        isIos: false,
        isRelease: true,
        onBlock: () => terminated++,
      );
      fake.emit(RaspThreatType.hooking);
      await Future<void>.delayed(Duration.zero);
      expect(terminated, 1);
    });
  });
}
