import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'feature_flags.dart';

/// Provider for the app's single configured [FeatureFlags] instance. Every
/// app shell must override this with the real instance at startup; the
/// default throws so a missing override fails loudly instead of silently
/// gating every feature off.
final featureFlagsProvider = Provider<FeatureFlags>(
  (_) => throw UnimplementedError('featureFlagsProvider not configured'),
);

/// Provider family evaluating a single flag [key] against the app's
/// [featureFlagsProvider] instance; convenient for `ref.watch(flagProvider('x'))`
/// call sites that only need one flag's boolean value. Watches
/// [flagRevisionProvider] so callers rebuild on every [FeatureFlags.refresh].
final flagProvider = Provider.family<bool, String>((ref, key) {
  ref.watch(flagRevisionProvider);
  return ref.watch(featureFlagsProvider).isEnabled(key);
});

/// Monotonically-increasing revision stream over [FeatureFlags.changes].
///
/// Unlike [flagChangesProvider] (`StreamProvider<void>`, where Riverpod's
/// `AsyncData(null) == AsyncData(null)` equality suppresses notifications
/// after the first emission), emitting a distinct integer per refresh
/// guarantees watchers rebuild on every [FeatureFlags.refresh].
final flagRevisionProvider = StreamProvider<int>((ref) {
  var v = 0;
  return ref.watch(featureFlagsProvider).changes.map((_) => ++v);
});

/// Stream provider over [FeatureFlags.changes], retained for backward
/// compatibility; internal watchers ([flagProvider], `FeatureGate`) use
/// [flagRevisionProvider] so 2nd+ refreshes also trigger rebuilds.
final flagChangesProvider = StreamProvider<void>((ref) {
  final flags = ref.watch(featureFlagsProvider);
  return flags.changes;
});
