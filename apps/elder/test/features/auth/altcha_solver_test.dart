import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:elder/features/auth/altcha_solver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_core/penguin_core.dart';

String _sha256Hex(String input) =>
    sha256.convert(utf8.encode(input)).toString();

void main() {
  group('AltchaChallenge', () {
    test(
      'fromJson parses complete challenge payload and round-trips toJson',
      () {
        final json = <String, dynamic>{
          'algorithm': 'SHA-256',
          'challenge': _sha256Hex('salt-abc42'),
          'maxnumber': 500,
          'salt': 'salt-abc',
          'signature': 'sig-xyz',
        };

        final challenge = AltchaChallenge.fromJson(json);

        expect(challenge.algorithm, 'SHA-256');
        expect(challenge.challenge, json['challenge']);
        expect(challenge.maxnumber, 500);
        expect(challenge.salt, 'salt-abc');
        expect(challenge.signature, 'sig-xyz');
        expect(challenge.toJson(), equals(json));
      },
    );

    test('fromJson defaults algorithm and maxnumber when omitted', () {
      final challenge = AltchaChallenge.fromJson(<String, dynamic>{
        'challenge': _sha256Hex('s0'),
        'salt': 's',
        'signature': 'sig',
      });

      expect(challenge.algorithm, 'SHA-256');
      expect(challenge.maxnumber, 1000000);
    });

    test('fromJson fails loud with ValidationFailure on invalid fields', () {
      expect(
        () => AltchaChallenge.fromJson(<String, dynamic>{
          'algorithm': 'SHA-256',
          'salt': 's',
          'signature': 'sig',
        }),
        throwsA(
          isA<ValidationFailure>().having((f) => f.field, 'field', 'challenge'),
        ),
      );

      expect(
        () => AltchaChallenge.fromJson(<String, dynamic>{
          'algorithm': '',
          'challenge': 'abc',
          'salt': 's',
          'signature': 'sig',
        }),
        throwsA(
          isA<ValidationFailure>().having((f) => f.field, 'field', 'algorithm'),
        ),
      );

      expect(
        () => AltchaChallenge.fromJson(<String, dynamic>{
          'algorithm': 'SHA-256',
          'challenge': 'abc',
          'salt': '',
          'signature': 'sig',
        }),
        throwsA(
          isA<ValidationFailure>().having((f) => f.field, 'field', 'salt'),
        ),
      );

      expect(
        () => AltchaChallenge.fromJson(<String, dynamic>{
          'algorithm': 'SHA-256',
          'challenge': 'abc',
          'salt': 's',
        }),
        throwsA(
          isA<ValidationFailure>().having((f) => f.field, 'field', 'signature'),
        ),
      );

      expect(
        () => AltchaChallenge.fromJson(<String, dynamic>{
          'algorithm': 'SHA-256',
          'challenge': 'abc',
          'salt': 's',
          'signature': 'sig',
          'maxnumber': -1,
        }),
        throwsA(
          isA<ValidationFailure>().having((f) => f.field, 'field', 'maxnumber'),
        ),
      );

      expect(
        () => AltchaChallenge.fromJson(<String, dynamic>{
          'algorithm': 'SHA-256',
          'challenge': 'abc',
          'salt': 's',
          'signature': 'sig',
          'maxnumber': 'not-an-int',
        }),
        throwsA(
          isA<ValidationFailure>().having((f) => f.field, 'field', 'maxnumber'),
        ),
      );
    });
  });

  group('solveAltchaChallenge', () {
    test(
      'solves valid SHA-256 PoW in Isolate.run and encodes payload',
      () async {
        const salt = 'elder-test-salt?nonce=1&';
        const targetNumber = 37;
        final digestHex = _sha256Hex('$salt$targetNumber').toUpperCase();

        final challenge = AltchaChallenge(
          algorithm: 'SHA-256',
          challenge: digestHex,
          maxnumber: 100,
          salt: salt,
          signature: 'hmac-signature-1',
        );

        final encoded = await solveAltchaChallenge(challenge);
        final decodedJson =
            jsonDecode(utf8.decode(base64Decode(encoded)))
                as Map<String, dynamic>;

        expect(decodedJson['algorithm'], 'SHA-256');
        expect(decodedJson['challenge'], digestHex);
        expect(decodedJson['number'], targetNumber);
        expect(decodedJson['salt'], salt);
        expect(decodedJson['signature'], 'hmac-signature-1');
      },
    );

    test('solves boundary number n = 0 and n = maxnumber', () async {
      const salt = 'boundary-salt-';
      final zeroChallenge = AltchaChallenge(
        algorithm: 'sha-256',
        challenge: _sha256Hex('${salt}0'),
        maxnumber: 0,
        salt: salt,
        signature: 'sig0',
      );
      final zeroPayload =
          jsonDecode(
                utf8.decode(
                  base64Decode(await solveAltchaChallenge(zeroChallenge)),
                ),
              )
              as Map<String, dynamic>;
      expect(zeroPayload['number'], 0);

      final maxChallenge = AltchaChallenge(
        algorithm: 'SHA-256',
        challenge: _sha256Hex('${salt}15'),
        maxnumber: 15,
        salt: salt,
        signature: 'sig15',
      );
      final maxPayload =
          jsonDecode(
                utf8.decode(
                  base64Decode(await solveAltchaChallenge(maxChallenge)),
                ),
              )
              as Map<String, dynamic>;
      expect(maxPayload['number'], 15);
    });

    test(
      'fails loud with ValidationFailure for non-SHA-256 algorithms',
      () async {
        for (final algorithm in const <String>['SHA-1', 'SHA-512', 'MD5']) {
          final challenge = AltchaChallenge(
            algorithm: algorithm,
            challenge: _sha256Hex('salt0'),
            maxnumber: 10,
            salt: 'salt',
            signature: 'sig',
          );

          await expectLater(
            solveAltchaChallenge(challenge),
            throwsA(
              isA<ValidationFailure>()
                  .having((f) => f.field, 'field', 'algorithm')
                  .having((f) => f.message, 'message', contains(algorithm)),
            ),
          );
        }
      },
    );

    test(
      'fails loud with ValidationFailure when negative maxnumber given',
      () async {
        final challenge = AltchaChallenge(
          algorithm: 'SHA-256',
          challenge: _sha256Hex('salt0'),
          maxnumber: -5,
          salt: 'salt',
          signature: 'sig',
        );

        await expectLater(
          solveAltchaChallenge(challenge),
          throwsA(
            isA<ValidationFailure>().having(
              (f) => f.field,
              'field',
              'maxnumber',
            ),
          ),
        );
      },
    );

    test(
      'fails loud with ValidationFailure when unsolved within 0..maxnumber',
      () async {
        const salt = 'unsolved-salt-';
        final challenge = AltchaChallenge(
          algorithm: 'SHA-256',
          challenge: _sha256Hex('${salt}50'),
          maxnumber: 10,
          salt: salt,
          signature: 'sig',
        );

        await expectLater(
          solveAltchaChallenge(challenge),
          throwsA(
            isA<ValidationFailure>()
                .having((f) => f.field, 'field', 'challenge')
                .having((f) => f.message, 'message', contains('0..10')),
          ),
        );
      },
    );
  });
}
