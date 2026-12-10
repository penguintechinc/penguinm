import 'dart:io';

import 'package:elder/features/auth/elder_portal_auth_backend.dart';
import 'package:elder/manifest.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/telemetry.dart';
import 'package:penguin_testing/penguin_testing.dart';

/// Allows this test's `OtlpHttpJsonExporter`/`OtlpSinkClient` calls to use
/// real sockets — `flutter_test` blocks real HTTP with a fake client once
/// the test binding initialises (agent-rules.md); the base
/// [HttpOverrides] implementation is the real, unmodified client.
class _RealHttp extends HttpOverrides {}

void main() {
  group('Telemetry smoke test', () {
    // A plain `test()`, not `testWidgets()`: this body does real async I/O
    // (Bootstrap.run's license fetch, the OTLP exporter's HTTP POSTs, and
    // an explicit `Future.delayed`) and never pumps a widget tree.
    // `testWidgets()` runs its callback inside
    // `AutomatedTestWidgetsFlutterBinding`'s `FakeAsync` zone, which replaces
    // every `Timer` with a `FakeTimer` that only elapses when `tester.pump()`
    // runs. `test()` runs in the real zone so network timeouts and delays
    // elapse in real wall-clock time.
    test('emits logs, metrics, and traces', () async {
      // Runtime env var, not a `--dart-define`: `telemetry-validate.sh`
      // sets `OTLP_SINK` as a process environment variable
      // (`OTLP_SINK="$SINK_URL" flutter test ...`), and reading it via
      // `Platform.environment` avoids cached kernel reuse across runs.
      final sinkEndpoint = Platform.environment['OTLP_SINK'] ?? '';
      if (sinkEndpoint.isEmpty) {
        markTestSkipped('OTLP_SINK not set');
        return;
      }

      await HttpOverrides.runWithHttpOverrides(() async {
        final config = AppConfig(
          productKey: 'elder',
          appVersion: appVersion,
          environment: PenguinEnvironment.prealpha,
          apiBaseUrl: Uri.parse('http://10.0.2.2:5000'),
          licenseServerUrl: 'https://license.penguintech.io',
        );
        final manifest = buildManifestFor(config: config);
        final exporter = OtlpHttpJsonExporter(
          endpoint: Uri.parse(sinkEndpoint),
          serviceName: config.productKey,
          serviceVersion: config.appVersion,
        );

        final result = await Bootstrap.run(
          manifest,
          services: ShellServices(
            telemetryExporter: exporter,
            connectivityMonitor: FakeConnectivityMonitor(),
            flagCache: InMemoryFlagCache(),
            keyValueStore: InMemoryKeyValueStore(),
            authBackend: ElderPortalAuthBackend(apiBaseUrl: config.apiBaseUrl),
          ),
        );

        final container = ProviderContainer(overrides: result.overrides);
        final telemetry = container.read(telemetryProvider);
        addTearDown(() async {
          await telemetry.shutdown();
          container.dispose();
        });

        final logger = container.read(loggerProvider);
        final metrics = container.read(metricsSinkProvider);
        final traces = container.read(traceSinkProvider);

        // Log one message
        logger.info('Telemetry smoke test started');

        // Record one histogram
        metrics.histogram(
          'app.startup.duration',
          result.startupDuration.inMilliseconds,
        );

        // Record one span
        final span = traces.startSpan(
          'telemetry_test',
          attributes: {'test': true},
        );
        span.end();

        // Flush
        await telemetry.flush();
        await Future<void>.delayed(const Duration(milliseconds: 100));

        // Verify counts via OTLP sink (all four: logs, metrics, histograms,
        // spans)
        final client = OtlpSinkClient(baseUrl: Uri.parse(sinkEndpoint));
        final summary = await client.summary();
        client.close();

        expect(
          summary.logRecords,
          greaterThanOrEqualTo(1),
          reason: 'Must emit at least 1 log record',
        );
        expect(
          summary.metricDataPoints,
          greaterThanOrEqualTo(1),
          reason: 'Must emit at least 1 metric data point',
        );
        expect(
          summary.histograms,
          greaterThanOrEqualTo(1),
          reason: 'Must emit at least 1 histogram metric',
        );
        expect(
          summary.spans,
          greaterThanOrEqualTo(1),
          reason: 'Must emit at least 1 span',
        );
      }, _RealHttp());
    });
  });
}
