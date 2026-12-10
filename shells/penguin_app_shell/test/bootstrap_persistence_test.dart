import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_core/api.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_core/telemetry.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppConfig _config() => AppConfig(
  productKey: 'persist_test',
  appVersion: '1.0.0',
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('https://api.penguinm.example'),
  licenseServerUrl: 'https://license.penguintech.io',
);

AppManifest _manifest() => AppManifest(
  productKey: 'persist_test',
  appName: 'Persist Test',
  appVersion: '1.0.0',
  config: _config(),
  auth: const AuthConfig.password(),
  features: const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
  });

  test(
    'wires real SharedPreferencesStore and persistent openAppDatabase on disk',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'penguin_app_shell_bootstrap_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      SharedPreferences.setMockInitialValues({
        apiBaseUrlOverrideKey: 'https://persisted.example/prefix',
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProviderChannel, (call) async {
            if (call.method == 'getApplicationSupportDirectory') {
              return tempDir.path;
            }
            return null;
          });

      final exporter = InMemoryTelemetryExporter();
      final result = await Bootstrap.run(
        _manifest(),
        services: ShellServices(
          telemetryExporter: exporter,
          flagCache: InMemoryFlagCache(),
          connectivityMonitor: FakeConnectivityMonitor(),
        ),
      );

      expect(result.warnings, isEmpty);

      final container = ProviderContainer(overrides: result.overrides);
      expect(
        container.read(keyValueStoreProvider),
        isA<SharedPreferencesStore>(),
      );
      expect(
        container.read(appConfigProvider).apiBaseUrl,
        Uri.parse('https://persisted.example/prefix'),
      );
      expect(
        container.read(apiClientProvider).baseUrl,
        Uri.parse('https://persisted.example/prefix'),
      );

      // Write to the real persistent SQLite database via offlineStoreProvider.
      final db = container.read(offlineDatabaseProvider);
      expect(db, isA<OfflineDatabase>());
      final store = container.read(offlineStoreProvider);
      await store.put('notes', 'n1', {'text': 'persisted across restart'});

      // Disposing closes the file-backed SQLite connection cleanly.
      final telemetry = container.read(telemetryProvider);
      container.dispose();
      await telemetry.shutdown();

      final dbFile = File(
        '${tempDir.path}/penguin_offline/persist_test.sqlite',
      );
      expect(await dbFile.exists(), isTrue);

      // Reopening the database file confirms persistence across restarts.
      final reopened = OfflineDatabase.open(dbFile.path);
      addTearDown(reopened.close);
      final reopenedStore = SqliteOfflineStore(reopened);
      final loaded = await reopenedStore.get('notes', 'n1');
      expect(loaded?.data['text'], 'persisted across restart');
    },
  );

  test(
    'falls back gracefully with BootstrapWarning when openAppDatabase fails',
    () async {
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProviderChannel, (call) async {
            throw PlatformException(
              code: 'UNAVAILABLE',
              message: 'no support dir',
            );
          });

      final exporter = InMemoryTelemetryExporter();
      final result = await Bootstrap.run(
        _manifest(),
        services: ShellServices(
          telemetryExporter: exporter,
          flagCache: InMemoryFlagCache(),
          connectivityMonitor: FakeConnectivityMonitor(),
        ),
      );

      expect(result.warnings.map((w) => w.step), ['offline_database']);

      final container = ProviderContainer(overrides: result.overrides);
      final telemetry = container.read(telemetryProvider);
      addTearDown(() async {
        container.dispose();
        await telemetry.shutdown();
      });

      final store = container.read(offlineStoreProvider);
      await store.put('notes', 'n1', {'text': 'in-memory fallback'});
      expect(
        (await store.get('notes', 'n1'))?.data['text'],
        'in-memory fallback',
      );
    },
  );
}
