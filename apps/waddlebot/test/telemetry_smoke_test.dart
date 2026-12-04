import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_telemetry/penguin_telemetry.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:waddlebot/manifest.dart';

/// Allows this test's `OtlpHttpJsonExporter`/`OtlpSinkClient` calls to use
/// real sockets — `flutter_test` blocks real HTTP with a fake client once
/// the test binding initialises; the base [HttpOverrides] implementation is
/// the real, unmodified client.
class _RealHttp extends HttpOverrides {}

AppConfig _smokeConfig() => AppConfig(
  productKey: 'waddlebot',
  appVersion: appVersion,
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('http://10.0.2.2:5000'),
  licenseServerUrl: 'https://license.penguintech.io',
);

Future<void> _emitSmokeSignals(
  AppManifest manifest,
  TelemetryExporter exporter,
) async {
  final result = await Bootstrap.run(
    manifest,
    services: ShellServices(
      telemetryExporter: exporter,
      connectivityMonitor: FakeConnectivityMonitor(),
      flagCache: InMemoryFlagCache(),
      authBackend: FakeAuthBackend(),
    ),
  );

  final container = ProviderContainer(overrides: result.overrides);
  try {
    final telemetry = container.read(telemetryProvider);
    final logger = container.read(loggerProvider);
    final metrics = container.read(metricsSinkProvider);
    final traces = container.read(traceSinkProvider);

    logger.info('Telemetry smoke test started');
    metrics.histogram(
      StandardMetrics.appStartupDuration,
      result.startupDuration.inMilliseconds,
    );
    final span = traces.startSpan('telemetry_test', attributes: {'test': true});
    span.end();

    await telemetry.flush();
    await telemetry.shutdown();
  } finally {
    container.dispose();
  }
}

void main() {
  group('Telemetry smoke test', () {
    test('emits logs, metrics, and traces', () async {
      final config = _smokeConfig();
      final manifest = buildManifestFor(config: config);
      final sinkEndpoint = Platform.environment['OTLP_SINK'] ?? '';

      if (sinkEndpoint.isEmpty) {
        final exporter = InMemoryTelemetryExporter();
        await _emitSmokeSignals(manifest, exporter);

        expect(
          exporter.logs.length,
          greaterThanOrEqualTo(1),
          reason: 'Must emit at least 1 log record',
        );
        expect(
          exporter.metrics.length,
          greaterThanOrEqualTo(1),
          reason: 'Must emit at least 1 metric data point',
        );
        exporter.expectHistogram(StandardMetrics.appStartupDuration);
        expect(
          exporter.spans.length,
          greaterThanOrEqualTo(1),
          reason: 'Must emit at least 1 span',
        );
        return;
      }

      await HttpOverrides.runWithHttpOverrides(() async {
        final exporter = OtlpHttpJsonExporter(
          endpoint: Uri.parse(sinkEndpoint),
          serviceName: config.productKey,
          serviceVersion: config.appVersion,
        );
        await _emitSmokeSignals(manifest, exporter);
        await Future<void>.delayed(const Duration(milliseconds: 100));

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
