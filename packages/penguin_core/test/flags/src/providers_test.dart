import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/src/flags/config.dart';
import 'package:penguin_core/src/flags/feature_flags.dart';
import 'package:penguin_core/src/flags/flag_cache.dart';
import 'package:penguin_core/src/flags/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';

void main() {
  group('providers', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    FlagsConfig config() => FlagsConfig(
      productKey: 'penguinm',
      posthogHost: 'https://posthog.example.com',
      posthogProjectKey: 'test-key',
      licenseServerUrl: Uri.parse('https://license.example.com'),
    );

    test('featureFlagsProvider throws when not overridden', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Riverpod 3 wraps a provider-creation-time throw in a
      // ProviderException; assert on the message rather than the wrapper
      // type to avoid a direct `package:riverpod` dependency just for a
      // type check.
      expect(
        () => container.read(featureFlagsProvider),
        throwsA(
          predicate<Object>(
            (e) => e.toString().contains('featureFlagsProvider not configured'),
          ),
        ),
      );
    });

    test(
      'flagProvider evaluates the overridden FeatureFlags instance',
      () async {
        final flagSource = FakeFlagSource()
          ..setFlagValue('penguinm.feature', true);
        final flags = FeatureFlags(
          config: config(),
          flags: flagSource,
          license: FakeLicenseSource(),
          cache: FlagCache(),
          log: ConsoleLogger(sink: (_) {}),
        );
        await flags.initialize(distinctId: 'test');
        // initialize()'s refresh runs via unawaited(); flush the microtask
        // queue so the fake source's fetch has resolved before reading.
        await Future<void>.delayed(Duration.zero);
        addTearDown(flags.dispose);

        final container = ProviderContainer(
          overrides: [featureFlagsProvider.overrideWithValue(flags)],
        );
        addTearDown(container.dispose);

        expect(container.read(flagProvider('penguinm.feature')), isTrue);
        expect(container.read(flagProvider('penguinm.other')), isFalse);
      },
    );

    test('flagChangesProvider streams FeatureFlags.changes events', () async {
      final flags = FeatureFlags(
        config: config(),
        flags: FakeFlagSource(),
        license: FakeLicenseSource(),
        cache: FlagCache(),
        log: ConsoleLogger(sink: (_) {}),
      );
      await flags.initialize(distinctId: 'test');
      addTearDown(flags.dispose);

      final container = ProviderContainer(
        overrides: [featureFlagsProvider.overrideWithValue(flags)],
      );
      addTearDown(container.dispose);

      final events = <AsyncValue<void>>[];
      final sub = container.listen<AsyncValue<void>>(flagChangesProvider, (
        _,
        next,
      ) {
        events.add(next);
      }, fireImmediately: true);
      addTearDown(sub.close);

      await flags.refresh();
      await Future<void>.delayed(Duration.zero);

      expect(events.any((e) => e.hasValue), isTrue);
    });

    test(
      'flagRevisionProvider emits incrementing revisions across refreshes',
      () async {
        final flags = FeatureFlags(
          config: config(),
          flags: FakeFlagSource(),
          license: FakeLicenseSource(),
          cache: FlagCache(),
          log: ConsoleLogger(sink: (_) {}),
        );
        await flags.initialize(distinctId: 'test');
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        addTearDown(flags.dispose);

        final container = ProviderContainer(
          overrides: [featureFlagsProvider.overrideWithValue(flags)],
        );
        addTearDown(container.dispose);

        final revisions = <int>[];
        final sub = container.listen<AsyncValue<int>>(flagRevisionProvider, (
          _,
          next,
        ) {
          if (next case AsyncData(:final value)) {
            revisions.add(value);
          }
        }, fireImmediately: true);
        addTearDown(sub.close);

        await flags.refresh();
        await Future<void>.delayed(Duration.zero);
        await flags.refresh();
        await Future<void>.delayed(Duration.zero);
        await flags.refresh();
        await Future<void>.delayed(Duration.zero);

        expect(revisions, [1, 2, 3]);
      },
    );

    test('flagProvider rebuilds when background refresh completes and on '
        'subsequent refresh()', () async {
      final gate = Completer<void>();
      final flagSource = FakeFlagSource()
        ..fetchGate = gate.future
        ..setFlagValue('penguinm.feature', true);
      final flags = FeatureFlags(
        config: config(),
        flags: flagSource,
        license: FakeLicenseSource(),
        cache: FlagCache(),
        log: ConsoleLogger(sink: (_) {}),
      );
      await flags.initialize(distinctId: 'test');
      addTearDown(flags.dispose);

      final container = ProviderContainer(
        overrides: [featureFlagsProvider.overrideWithValue(flags)],
      );
      addTearDown(container.dispose);

      final values = <bool>[];
      final sub = container.listen<bool>(
        flagProvider('penguinm.feature'),
        (_, next) => values.add(next),
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(values, [false]);

      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(values, [false, true]);
      expect(container.read(flagProvider('penguinm.feature')), isTrue);

      flagSource.setFlagValue('penguinm.feature', false);
      await flags.refresh();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(values, [false, true, false]);
      expect(container.read(flagProvider('penguinm.feature')), isFalse);
    });

    test(
      'flagProvider rebuilds across multiple refresh() calls in same container',
      () async {
        final flagSource = FakeFlagSource()
          ..setFlagValue('penguinm.feature', false);
        final flags = FeatureFlags(
          config: config(),
          flags: flagSource,
          license: FakeLicenseSource(),
          cache: FlagCache(),
          log: ConsoleLogger(sink: (_) {}),
        );
        await flags.initialize(distinctId: 'test');
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        addTearDown(flags.dispose);

        final container = ProviderContainer(
          overrides: [featureFlagsProvider.overrideWithValue(flags)],
        );
        addTearDown(container.dispose);

        final values = <bool>[];
        final sub = container.listen<bool>(
          flagProvider('penguinm.feature'),
          (_, next) => values.add(next),
          fireImmediately: true,
        );
        addTearDown(sub.close);

        expect(values, [false]);

        flagSource.setFlagValue('penguinm.feature', true);
        await flags.refresh();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        flagSource.setFlagValue('penguinm.feature', false);
        await flags.refresh();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        flagSource.setFlagValue('penguinm.feature', true);
        await flags.refresh();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(values, [false, true, false, true]);
        expect(container.read(flagProvider('penguinm.feature')), isTrue);
      },
    );

    testWidgets(
      'Consumer widget watching flagProvider rebuilds across multiple '
      'refreshes',
      (tester) async {
        final flagSource = FakeFlagSource()
          ..setFlagValue('penguinm.feature', false);
        final flags = FeatureFlags(
          config: config(),
          flags: flagSource,
          license: FakeLicenseSource(),
          cache: FlagCache(),
          log: ConsoleLogger(sink: (_) {}),
        );
        await flags.initialize(distinctId: 'test');
        await tester.pump(Duration.zero);
        addTearDown(flags.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [featureFlagsProvider.overrideWithValue(flags)],
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    final enabled = ref.watch(flagProvider('penguinm.feature'));
                    return Text(enabled ? 'Flag on' : 'Flag off');
                  },
                ),
              ),
            ),
          ),
        );

        expect(find.text('Flag off'), findsOneWidget);
        expect(find.text('Flag on'), findsNothing);

        flagSource.setFlagValue('penguinm.feature', true);
        await flags.refresh();
        await tester.pump();
        await tester.pump();

        expect(find.text('Flag on'), findsOneWidget);
        expect(find.text('Flag off'), findsNothing);

        flagSource.setFlagValue('penguinm.feature', false);
        await flags.refresh();
        await tester.pump();
        await tester.pump();

        expect(find.text('Flag off'), findsOneWidget);
        expect(find.text('Flag on'), findsNothing);
      },
    );
  });
}
