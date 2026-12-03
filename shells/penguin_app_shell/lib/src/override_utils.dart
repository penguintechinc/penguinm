import 'package:flutter_riverpod/misc.dart' show Override;

/// Deduplicates [overrides] by Riverpod override origin, keeping the last
/// override per provider/family.
///
/// Riverpod 3 asserts in debug mode that a single `ProviderContainer` or
/// `ProviderScope` never receives two overrides targeting the same provider.
/// Using this helper lets module defaults precede caller overrides (and test
/// shell defaults precede explicit caller overrides) with last-wins semantics.
List<Override> mergeOverrides(Iterable<Override> overrides) {
  final byOrigin = <Object, Override>{};
  for (final override in overrides) {
    // Riverpod 3 exposes `Override.origin` as `@visibleForTesting`, and it is
    // the exact identity key `ProviderContainer` checks in debug mode.
    // ignore: invalid_use_of_visible_for_testing_member
    final origin = override.origin;
    byOrigin.remove(origin);
    byOrigin[origin] = override;
  }
  return byOrigin.values.toList();
}
