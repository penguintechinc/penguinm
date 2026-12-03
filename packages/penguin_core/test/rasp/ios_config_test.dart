import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/rasp.dart';

void main() {
  group('validateRaspConfig', () {
    test('ios release with empty bundleIds throws RaspConfigError', () {
      expect(
        () => validateRaspConfig(
          const RaspConfig(),
          isIos: true,
          isRelease: true,
        ),
        throwsA(isA<RaspConfigError>()),
      );
    });

    test('ios debug with empty bundleIds reports android-only', () {
      expect(
        validateRaspConfig(const RaspConfig(), isIos: true, isRelease: false),
        isTrue,
      );
    });

    test('ios release with bundleIds is valid and not android-only', () {
      expect(
        validateRaspConfig(
          const RaspConfig(bundleIds: ['io.penguintech.x']),
          isIos: true,
          isRelease: true,
        ),
        isFalse,
      );
    });

    test('non-ios never throws', () {
      expect(
        validateRaspConfig(const RaspConfig(), isIos: false, isRelease: true),
        isFalse,
      );
    });

    test('RaspConfigError has a readable toString', () {
      expect(const RaspConfigError('boom').toString(), contains('boom'));
    });
  });

  group('buildTalsecConfig platform guard', () {
    test('throws on ios release without bundleIds', () {
      expect(
        () =>
            buildTalsecConfig(const RaspConfig(), isIos: true, isRelease: true),
        throwsA(isA<RaspConfigError>()),
      );
    });
  });
}
