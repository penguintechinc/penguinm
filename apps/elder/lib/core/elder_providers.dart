import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/api.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';

import 'elder_repositories.dart';

/// Reactive session scope key derived from [apiClientProvider] and
/// [authControllerProvider] so Elder repositories and downstream feature
/// providers automatically reset on login, logout, account switch, or
/// server URL changes without requiring `initialAppConfigProvider` in
/// isolated unit tests.
final elderSessionScopeProvider = Provider<String>((ref) {
  final client = ref.watch(apiClientProvider);
  final authState = ref.watch(authControllerProvider);
  final sessionKey = switch (authState) {
    Authenticated(:final session) =>
      '${session.claims.tenant ?? ''}:${session.claims.sub ?? session.accessToken.hashCode}',
    _ => 'anon',
  };
  return '${client.baseUrl}|$sessionKey';
});

/// Riverpod provider exposing [ElderIssuesRepository] wired to the active
/// [PenguinApiClient], SQLite [OfflineStore], [SyncQueue], and [Clock].
final elderIssuesRepositoryProvider = Provider<ElderIssuesRepository>((ref) {
  ref.watch(elderSessionScopeProvider);
  return ElderIssuesRepository(
    client: ref.watch(apiClientProvider),
    offlineStore: ref.watch(offlineStoreProvider),
    syncQueue: ref.watch(syncQueueProvider),
    clock: ref.watch(clockProvider),
  );
});

/// Riverpod provider exposing [ElderOnCallRepository] wired to the active
/// [PenguinApiClient], SQLite [OfflineStore], and [Clock].
final elderOnCallRepositoryProvider = Provider<ElderOnCallRepository>((ref) {
  ref.watch(elderSessionScopeProvider);
  return ElderOnCallRepository(
    client: ref.watch(apiClientProvider),
    offlineStore: ref.watch(offlineStoreProvider),
    clock: ref.watch(clockProvider),
  );
});

/// Riverpod provider exposing [ElderApprovalsRepository] wired to [apiClientProvider].
final elderApprovalsRepositoryProvider = Provider<ElderApprovalsRepository>((
  ref,
) {
  ref.watch(elderSessionScopeProvider);
  return ElderApprovalsRepository(client: ref.watch(apiClientProvider));
});

/// Riverpod provider exposing [ElderLookupRepository] wired to the active
/// [PenguinApiClient], SQLite [OfflineStore], and [Clock].
final elderLookupRepositoryProvider = Provider<ElderLookupRepository>((ref) {
  ref.watch(elderSessionScopeProvider);
  return ElderLookupRepository(
    client: ref.watch(apiClientProvider),
    offlineStore: ref.watch(offlineStoreProvider),
    clock: ref.watch(clockProvider),
  );
});
