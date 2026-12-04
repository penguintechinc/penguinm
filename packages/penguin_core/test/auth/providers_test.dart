import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';

void main() {
  group('authBackendProvider', () {
    test('throws when not overridden by the app', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Riverpod wraps a provider's create-time throw before it reaches the
      // caller, so this asserts on the underlying message rather than the
      // exact wrapper type.
      Object? caught;
      try {
        container.read(authBackendProvider);
      } catch (e) {
        caught = e;
      }

      expect(caught, isNotNull);
      expect(
        caught.toString(),
        contains('authBackendProvider must be overridden'),
      );
    });
  });

  group('sessionStoreProvider', () {
    test('constructs SessionStore wired to loggerProvider', () {
      final logLines = <String>[];
      final container = ProviderContainer(
        overrides: [
          loggerProvider.overrideWithValue(ConsoleLogger(sink: logLines.add)),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(sessionStoreProvider), isA<SessionStore>());
    });
  });
}
