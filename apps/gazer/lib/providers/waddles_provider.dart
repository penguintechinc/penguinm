import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../models/streaming_destination.dart';
import '../services/destination_filter.dart';
import '../services/waddles_client.dart';
import '../services/waddles_session_store.dart';

/// Secure storage boundary for the optional [WaddlesSession]; overridden with
/// an in-memory fake in tests so no platform keystore channel is hit.
final waddlesSessionStoreProvider = Provider<WaddlesSessionStore>(
  (ref) => SecureWaddlesSessionStore(secure: const FlutterSecureStorage()),
);

/// HTTP client talking to Waddles `hub_api` v1; closes its underlying
/// [http.Client] on dispose.
final waddlesClientProvider = Provider<WaddlesClient>((ref) {
  final http.Client client = http.Client();
  ref.onDispose(client.close);
  return WaddlesClient(client: client);
});

/// Owns the optional Waddles authentication session for the app lifetime.
///
/// Not autoDispose: login state must survive navigating between HomeScreen and
/// SettingsScreen without re-reading secure storage on every transition.
class WaddlesAuthNotifier extends AsyncNotifier<WaddlesSession?> {
  @override
  Future<WaddlesSession?> build() async {
    return ref.watch(waddlesSessionStoreProvider).read();
  }

  /// Signs into Waddles, persists the returned [WaddlesSession] to
  /// `FlutterSecureStorage`, and updates provider state.
  Future<WaddlesSession> login({
    required String serverUrl,
    required String email,
    required String password,
    String? tenantSlug,
  }) async {
    final WaddlesClient client = ref.read(waddlesClientProvider);
    final WaddlesSession session = await client.login(
      serverUrl: serverUrl,
      email: email,
      password: password,
      tenantSlug: tenantSlug,
    );
    await ref.read(waddlesSessionStoreProvider).save(session);
    state = AsyncData<WaddlesSession?>(session);
    return session;
  }

  /// Best-effort server logout followed by unconditional local secure-storage
  /// clear and signed-out state transition.
  Future<void> logout() async {
    final WaddlesSession? current = state.value;
    if (current != null) {
      await ref.read(waddlesClientProvider).logout(current);
    }
    await ref.read(waddlesSessionStoreProvider).clear();
    state = const AsyncData<WaddlesSession?>(null);
  }

  /// Clears a locally persisted session after a `sessionExpired` API response
  /// without issuing a redundant server logout call.
  Future<void> clearExpiredSession() async {
    await ref.read(waddlesSessionStoreProvider).clear();
    state = const AsyncData<WaddlesSession?>(null);
  }
}

/// Riverpod entry point for [WaddlesAuthNotifier].
final waddlesAuthProvider =
    AsyncNotifierProvider<WaddlesAuthNotifier, WaddlesSession?>(
      WaddlesAuthNotifier.new,
    );

/// All `svc-streaming` destinations fetched for the signed-in [WaddlesSession],
/// or an empty list when signed out.
final waddlesDestinationsProvider =
    FutureProvider.autoDispose<List<WaddlesDestination>>((ref) async {
      final WaddlesSession? session = await ref.watch(
        waddlesAuthProvider.future,
      );
      if (session == null) {
        return const <WaddlesDestination>[];
      }
      return ref.watch(waddlesClientProvider).fetchDestinations(session);
    });

/// Holds the active protocol filter chip selection in the Waddles destination
/// picker, defaulting to [DestinationProtocolFilter.supportedPublish]
/// (supported publish protocols prefiltered — currently RTMP per Ruling R40).
class DestinationProtocolFilterNotifier
    extends Notifier<DestinationProtocolFilter> {
  @override
  DestinationProtocolFilter build() =>
      DestinationProtocolFilter.supportedPublish;

  /// Switches the active protocol filter chip.
  void select(DestinationProtocolFilter filter) {
    state = filter;
  }

  /// Restores the default supported-publish prefilter.
  void reset() {
    state = DestinationProtocolFilter.supportedPublish;
  }
}

/// Riverpod entry point for [DestinationProtocolFilterNotifier].
final destinationProtocolFilterProvider =
    NotifierProvider<
      DestinationProtocolFilterNotifier,
      DestinationProtocolFilter
    >(DestinationProtocolFilterNotifier.new);

/// [waddlesDestinationsProvider] filtered by [destinationProtocolFilterProvider]
/// via [DestinationFilter.filter].
final filteredWaddlesDestinationsProvider =
    FutureProvider.autoDispose<List<WaddlesDestination>>((ref) async {
      final DestinationProtocolFilter activeFilter = ref.watch(
        destinationProtocolFilterProvider,
      );
      final List<WaddlesDestination> all = await ref.watch(
        waddlesDestinationsProvider.future,
      );
      return DestinationFilter.filter(all, activeFilter);
    });
