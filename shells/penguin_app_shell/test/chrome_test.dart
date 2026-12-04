import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_libs/flutter_libs.dart' show ConsoleVersion;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_api/penguin_api.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_auth/penguin_auth.dart' show AuthConfig;
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_ui/penguin_ui.dart' show AppBrand;
import 'package:penguin_update/penguin_update.dart';

AppConfig _config() => AppConfig(
  productKey: 'product',
  appVersion: '1.0.0',
  environment: PenguinEnvironment.beta,
  apiBaseUrl: Uri.parse('https://api.product.example'),
  licenseServerUrl: 'https://license.penguintech.io',
);

AppManifest _manifest({
  PenguinEnvironment? environment,
  AppBrand brand = const AppBrand(),
}) => AppManifest(
  productKey: 'product',
  appName: 'Test App',
  appVersion: '1.0.0',
  config: environment == null
      ? _config()
      : AppConfig(
          productKey: 'product',
          appVersion: '1.0.0',
          environment: environment,
          apiBaseUrl: Uri.parse('https://api.product.example'),
          licenseServerUrl: 'https://license.penguintech.io',
        ),
  auth: const AuthConfig.password(),
  features: const [],
  brand: brand,
);

(SyncQueue, OfflineDatabase) _queueWithDb(
  ScriptedHttpClient http, {
  ConnectivityStatus initialConnectivity = ConnectivityStatus.online,
}) {
  final db = OfflineDatabase.inMemory();
  addTearDown(db.close);
  final api = PenguinApiClient(
    config: _config(),
    tokens: FakeTokenProvider(initialToken: 'tok'),
    inner: http,
  );
  final connectivity = FakeConnectivityMonitor(initialConnectivity);
  final queue = SyncQueue(
    db: db,
    api: api,
    connectivity: connectivity,
    log: ConsoleLogger(),
  );
  return (queue, db);
}

SyncQueue _queueWithDeadLetter(
  ScriptedHttpClient http, {
  ConnectivityStatus initialConnectivity = ConnectivityStatus.online,
}) => _queueWithDb(http, initialConnectivity: initialConnectivity).$1;

/// [SyncQueue] wrapper allowing tests to delay [deadLetterBacklog] with a
/// [Completer] to deterministically exercise the `initState` backlog vs live
/// stream race.
class _RaceSyncQueue extends SyncQueue {
  _RaceSyncQueue({
    required super.db,
    required super.api,
    required super.connectivity,
    required super.log,
    required this.backlogCompleter,
  });

  final Completer<List<PendingWrite>> backlogCompleter;

  @override
  Future<List<PendingWrite>> deadLetterBacklog() => backlogCompleter.future;
}

void main() {
  group('AppChrome', () {
    testWidgets(
      'wraps the router outlet with ConnectivityBanner and non-prod ConsoleVersion',
      (tester) async {
        final http = ScriptedHttpClient();
        final queue = _queueWithDeadLetter(http);
        addTearDown(queue.dispose);
        final overrides = <Override>[
          connectivityMonitorProvider.overrideWithValue(
            FakeConnectivityMonitor(),
          ),
          syncQueueProvider.overrideWithValue(queue),
          updateStatusProvider.overrideWith(
            (ref) async => const UpdateStatus.upToDate(),
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: overrides,
            child: MaterialApp(
              home: AppChrome(
                manifest: _manifest(
                  brand: const AppBrand(displayName: 'Branded App'),
                ),
                child: const Text('BODY'),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('BODY'), findsOneWidget);
        final console = tester.widget<ConsoleVersion>(
          find.byType(ConsoleVersion),
        );
        expect(console.appName, 'Branded App');
      },
    );

    testWidgets('omits the console version overlay in prod', (tester) async {
      final http = ScriptedHttpClient();
      final queue = _queueWithDeadLetter(http);
      addTearDown(queue.dispose);
      final overrides = <Override>[
        connectivityMonitorProvider.overrideWithValue(
          FakeConnectivityMonitor(),
        ),
        syncQueueProvider.overrideWithValue(queue),
        updateStatusProvider.overrideWith(
          (ref) async => const UpdateStatus.upToDate(),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides,
          child: MaterialApp(
            home: AppChrome(
              manifest: _manifest(environment: PenguinEnvironment.prod),
              child: const Text('BODY'),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('BODY'), findsOneWidget);
      expect(find.byType(ConsoleVersion), findsNothing);
    });
  });

  group('DeadLetterNotice', () {
    testWidgets(
      'shows the startup backlog count and lets the user dismiss it',
      (tester) async {
        final http = ScriptedHttpClient()
          ..queueResponse(statusCode: 422, body: '{}');
        final queue = _queueWithDeadLetter(http);
        addTearDown(queue.dispose);
        await queue.enqueue(
          PendingWrite(
            id: 'w1',
            method: 'POST',
            path: '/x',
            createdAt: DateTime.now(),
          ),
        );
        await queue.drain();
        expect(await queue.deadLetterBacklog(), hasLength(1));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [syncQueueProvider.overrideWithValue(queue)],
            child: const MaterialApp(home: DeadLetterNotice()),
          ),
        );
        await tester.pump();

        expect(find.text("A change couldn't be saved"), findsOneWidget);

        await tester.tap(find.text('Dismiss'));
        await tester.pump();

        expect(find.text("A change couldn't be saved"), findsNothing);
        expect(await queue.deadLetterBacklog(), isEmpty);
      },
    );

    testWidgets('retry moves the write back onto the pending queue', (
      tester,
    ) async {
      final http = ScriptedHttpClient()
        ..queueResponse(statusCode: 422, body: '{}');
      // Start offline after the initial manual drain so retryDeadLetter moves
      // the row back onto pending_writes without immediately launching a
      // background drain HTTP attempt.
      final db = OfflineDatabase.inMemory();
      addTearDown(db.close);
      final api = PenguinApiClient(
        config: _config(),
        tokens: FakeTokenProvider(initialToken: 'tok'),
        inner: http,
      );
      final connectivity = FakeConnectivityMonitor();
      final queue = SyncQueue(
        db: db,
        api: api,
        connectivity: connectivity,
        log: ConsoleLogger(),
      );
      addTearDown(queue.dispose);
      await queue.enqueue(
        PendingWrite(
          id: 'w1',
          method: 'POST',
          path: '/x',
          createdAt: DateTime.now(),
        ),
      );
      await queue.drain();
      connectivity.setStatus(ConnectivityStatus.offline);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [syncQueueProvider.overrideWithValue(queue)],
          child: const MaterialApp(home: DeadLetterNotice()),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Retry'));
      await tester.pump();

      expect(find.text("A change couldn't be saved"), findsNothing);
      expect(await queue.deadLetterBacklog(), isEmpty);
      expect(
        db.select('SELECT COUNT(*) AS c FROM pending_writes').first['c'],
        1,
      );
    });

    testWidgets('a new dead letter arriving via the stream is surfaced live', (
      tester,
    ) async {
      final http = ScriptedHttpClient();
      final queue = _queueWithDeadLetter(http);
      addTearDown(queue.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [syncQueueProvider.overrideWithValue(queue)],
          child: const MaterialApp(home: DeadLetterNotice()),
        ),
      );
      await tester.pump();
      expect(find.text("A change couldn't be saved"), findsNothing);

      http.queueResponse(statusCode: 422, body: '{}');
      await queue.enqueue(
        PendingWrite(
          id: 'w2',
          method: 'POST',
          path: '/y',
          createdAt: DateTime.now(),
        ),
      );
      await queue.drain();
      await tester.pumpAndSettle();

      expect(find.text("A change couldn't be saved"), findsOneWidget);
    });

    testWidgets(
      'merges backlog and live deadLetters stream by id without overwriting or duplicating',
      (tester) async {
        final db = OfflineDatabase.inMemory();
        addTearDown(db.close);
        final http = ScriptedHttpClient()
          ..queueResponse(statusCode: 422, body: '{}');
        final api = PenguinApiClient(
          config: _config(),
          tokens: FakeTokenProvider(initialToken: 'tok'),
          inner: http,
        );
        final connectivity = FakeConnectivityMonitor();
        final backlogCompleter = Completer<List<PendingWrite>>();
        final queue = _RaceSyncQueue(
          db: db,
          api: api,
          connectivity: connectivity,
          log: ConsoleLogger(),
          backlogCompleter: backlogCompleter,
        );
        addTearDown(queue.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [syncQueueProvider.overrideWithValue(queue)],
            child: const MaterialApp(home: DeadLetterNotice()),
          ),
        );
        await tester.pump();

        // While deadLetterBacklog() is still in flight, a new item (w2)
        // arrives on deadLetters stream.
        await queue.enqueue(
          PendingWrite(
            id: 'w2',
            method: 'POST',
            path: '/y',
            createdAt: DateTime.now(),
          ),
        );
        await queue.drain();
        await tester.pumpAndSettle();
        expect(find.text("A change couldn't be saved"), findsOneWidget);

        // Now deadLetterBacklog() completes with both startup item w1 and the
        // already-streamed w2 — merging by id keeps both without duplicating w2.
        backlogCompleter.complete([
          PendingWrite(
            id: 'w1',
            method: 'POST',
            path: '/x',
            createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
          ),
          PendingWrite(
            id: 'w2',
            method: 'POST',
            path: '/y',
            createdAt: DateTime.now(),
          ),
        ]);
        await tester.pumpAndSettle();

        expect(find.text("2 changes couldn't be saved"), findsOneWidget);
      },
    );

    testWidgets(
      'deduplicates when a dead letter already in backlog is also emitted on stream',
      (tester) async {
        final db = OfflineDatabase.inMemory();
        addTearDown(db.close);
        final http = ScriptedHttpClient()
          ..queueResponse(statusCode: 422, body: '{}');
        final api = PenguinApiClient(
          config: _config(),
          tokens: FakeTokenProvider(initialToken: 'tok'),
          inner: http,
        );
        final connectivity = FakeConnectivityMonitor();
        final write = PendingWrite(
          id: 'w2',
          method: 'POST',
          path: '/y',
          createdAt: DateTime.now(),
        );
        final backlogCompleter = Completer<List<PendingWrite>>()
          ..complete([write]);
        final queue = _RaceSyncQueue(
          db: db,
          api: api,
          connectivity: connectivity,
          log: ConsoleLogger(),
          backlogCompleter: backlogCompleter,
        );
        addTearDown(queue.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [syncQueueProvider.overrideWithValue(queue)],
            child: const MaterialApp(home: DeadLetterNotice()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text("A change couldn't be saved"), findsOneWidget);

        // Stream emits the same id w2 -> replaces in place without duplicating.
        await queue.enqueue(write);
        await queue.drain();
        await tester.pumpAndSettle();
        expect(find.text("A change couldn't be saved"), findsOneWidget);
      },
    );

    testWidgets('renders nothing when the backlog is empty', (tester) async {
      final http = ScriptedHttpClient();
      final queue = _queueWithDeadLetter(http);
      addTearDown(queue.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [syncQueueProvider.overrideWithValue(queue)],
          child: const MaterialApp(home: DeadLetterNotice()),
        ),
      );
      await tester.pump();

      expect(find.text("A change couldn't be saved"), findsNothing);
    });

    testWidgets('shows a pluralized count when more than one write is queued', (
      tester,
    ) async {
      final http = ScriptedHttpClient()
        ..queueResponse(statusCode: 422, body: '{}')
        ..queueResponse(statusCode: 422, body: '{}');
      final queue = _queueWithDeadLetter(http);
      addTearDown(queue.dispose);
      await queue.enqueue(
        PendingWrite(
          id: 'w1',
          method: 'POST',
          path: '/x',
          createdAt: DateTime.now(),
        ),
      );
      await queue.enqueue(
        PendingWrite(
          id: 'w2',
          method: 'POST',
          path: '/y',
          createdAt: DateTime.now(),
        ),
      );
      await queue.drain();
      expect(await queue.deadLetterBacklog(), hasLength(2));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [syncQueueProvider.overrideWithValue(queue)],
          child: const MaterialApp(home: DeadLetterNotice()),
        ),
      );
      await tester.pump();

      expect(find.text("2 changes couldn't be saved"), findsOneWidget);
    });
  });
}
