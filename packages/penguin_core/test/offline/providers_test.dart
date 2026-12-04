import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:penguin_core/api.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/src/offline/connectivity_monitor.dart';
import 'package:penguin_core/src/offline/connectivity_status.dart';
import 'package:penguin_core/src/offline/offline_database.dart';
import 'package:penguin_core/src/offline/offline_store.dart';
import 'package:penguin_core/src/offline/pending_write.dart';
import 'package:penguin_core/src/offline/providers.dart';
import 'package:penguin_core/src/offline/sqlite_offline_store.dart';
import 'package:penguin_core/src/offline/sync_queue.dart';
import 'package:penguin_testing/penguin_testing.dart' show FakeClock;

import 'support/api_test_support.dart';

PenguinApiClient _fakeApi() => PenguinApiClient(
  config: testAppConfig(),
  tokens: FakeTokenProvider(),
  inner: MockClient((_) async => throw StateError('unused in this test')),
);

void main() {
  test('offlineDatabaseProvider defaults to a usable in-memory database', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final db = container.read(offlineDatabaseProvider);
    expect(db, isA<OfflineDatabase>());
    expect(db.select('PRAGMA user_version').first['user_version'], 2);
  });

  test(
    'offlineStoreProvider builds a SqliteOfflineStore over offlineDatabaseProvider',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final store = container.read(offlineStoreProvider);
      expect(store, isA<OfflineStore>());
      expect(store, isA<SqliteOfflineStore>());

      await store.put('users', 'u1', {'name': 'Alice'});
      expect(await store.get('users', 'u1'), isNotNull);
    },
  );

  test('connectivityMonitorProvider does not start the monitor by itself', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final monitor = container.read(connectivityMonitorProvider);
    expect(monitor, isA<ConnectivityMonitor>());
    expect(monitor.current, ConnectivityStatus.unknown);
  });

  test('connectivityProvider exposes the monitor\'s status stream', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final sub = container.listen(connectivityProvider, (previous, next) {});
    expect(sub.read(), isA<AsyncValue<ConnectivityStatus>>());
  });

  test(
    'syncQueueProvider wires db/connectivity/logger/metrics/api into a SyncQueue',
    () {
      final container = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(_fakeApi())],
      );
      addTearDown(container.dispose);

      final queue = container.read(syncQueueProvider);
      expect(queue, isA<SyncQueue>());
    },
  );

  test(
    'reuses penguin_api\'s apiClientProvider rather than declaring a second one',
    () {
      final container = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(_fakeApi())],
      );
      addTearDown(container.dispose);

      // syncQueueProvider must build successfully purely from overriding
      // penguin_api's apiClientProvider — proving there is no shadow
      // "apiClientProvider" declared inside penguin_offline that would need
      // its own, separate override.
      expect(() => container.read(syncQueueProvider), returnsNormally);
    },
  );

  test(
    'offlineStoreProvider injects clockProvider into SqliteOfflineStore',
    () async {
      final fixedTime = DateTime(2026, 6, 15, 9, 0);
      final clock = FakeClock(fixedTime);
      final container = ProviderContainer(
        overrides: [clockProvider.overrideWithValue(clock)],
      );
      addTearDown(container.dispose);

      final store = container.read(offlineStoreProvider);
      await store.put('users', 'u1', {'name': 'Alice'});
      final entry = await store.get('users', 'u1');

      expect(entry, isNotNull);
      expect(entry!.fetchedAt, fixedTime);
    },
  );

  test('syncQueueProvider injects clockProvider into SyncQueue', () async {
    final failedTime = DateTime(2026, 6, 15, 10, 0);
    final retryTime = DateTime(2026, 6, 15, 11, 0);
    final clock = FakeClock(failedTime);
    final scripted = ScriptedResponses([jsonResponse(422)]);
    final api = PenguinApiClient(
      config: testAppConfig(),
      tokens: FakeTokenProvider(),
      inner: MockClient(scripted.handle),
      retry: const RetryPolicy(maxAttempts: 1),
    );
    final container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        clockProvider.overrideWithValue(clock),
      ],
    );
    addTearDown(container.dispose);

    final db = container.read(offlineDatabaseProvider);
    final queue = container.read(syncQueueProvider);

    await queue.enqueue(
      PendingWrite(
        id: 'w1',
        method: 'POST',
        path: '/orders',
        createdAt: DateTime(2026, 6, 15, 8, 0),
      ),
    );
    await queue.drain();

    final deadRows = db.select(
      'SELECT failed_at FROM dead_letters WHERE id = ?',
      ['w1'],
    );
    expect(deadRows.single['failed_at'], failedTime.millisecondsSinceEpoch);

    clock.set(retryTime);
    await queue.retryDeadLetter('w1');

    final pendingRows = db.select(
      'SELECT created_at FROM pending_writes WHERE id = ?',
      ['w1'],
    );
    expect(pendingRows.single['created_at'], retryTime.millisecondsSinceEpoch);
  });
}
