import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_telemetry/penguin_telemetry.dart';

void main() {
  test('goRouterProvider throws until PenguinApp overrides it', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    // Riverpod wraps a provider body's thrown error in a ProviderException.
    expect(
      () => container.read(goRouterProvider),
      throwsA(
        isA<ProviderException>().having(
          (e) => e.exception,
          'exception',
          isA<UnimplementedError>(),
        ),
      ),
    );
  });

  test('apiBaseUrlProvider throws until Bootstrap.run overrides it', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      () => container.read(apiBaseUrlProvider),
      throwsA(
        isA<ProviderException>().having(
          (e) => e.exception,
          'exception',
          isA<UnimplementedError>(),
        ),
      ),
    );
  });

  test('ApiBaseUrlNotifier updates and resets the active API base URL', () {
    final initial = Uri.parse('https://api.example.com');
    final override = Uri.parse('https://custom.example.com:8443');
    final container = ProviderContainer(
      overrides: [
        apiBaseUrlProvider.overrideWith(() => ApiBaseUrlNotifier(initial)),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(apiBaseUrlProvider), initial);

    container.read(apiBaseUrlProvider.notifier).setBaseUrl(override);
    expect(container.read(apiBaseUrlProvider), override);

    container.read(apiBaseUrlProvider.notifier).reset();
    expect(container.read(apiBaseUrlProvider), initial);
  });

  test(
    'telemetryLogsAndTracesOptInProvider throws until Bootstrap.run overrides it',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        () => container.read(telemetryLogsAndTracesOptInProvider),
        throwsA(
          isA<ProviderException>().having(
            (e) => e.exception,
            'exception',
            isA<UnimplementedError>(),
          ),
        ),
      );
    },
  );

  test(
    'TelemetryLogsAndTracesOptInNotifier syncs state with Telemetry.exportLogsAndTraces',
    () async {
      final telemetry = await Telemetry.start(
        const TelemetryConfig(serviceName: 'test', serviceVersion: '1.0.0'),
        exporter: const NoopExporter(),
      );
      addTearDown(telemetry.shutdown);

      final container = ProviderContainer(
        overrides: [
          telemetryLogsAndTracesOptInProvider.overrideWith(
            () => TelemetryLogsAndTracesOptInNotifier(telemetry),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(telemetryLogsAndTracesOptInProvider), isTrue);
      expect(telemetry.exportLogsAndTraces, isTrue);

      container
          .read(telemetryLogsAndTracesOptInProvider.notifier)
          .setEnabled(false);
      expect(container.read(telemetryLogsAndTracesOptInProvider), isFalse);
      expect(telemetry.exportLogsAndTraces, isFalse);

      container
          .read(telemetryLogsAndTracesOptInProvider.notifier)
          .setEnabled(true);
      expect(container.read(telemetryLogsAndTracesOptInProvider), isTrue);
      expect(telemetry.exportLogsAndTraces, isTrue);
    },
  );
}
