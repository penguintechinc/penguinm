import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:penguin_core/penguin_core.dart';

/// Represents an ALTCHA proof-of-work challenge served by
/// `GET /api/v1/auth/captcha-challenge`.
class AltchaChallenge {
  /// Creates an [AltchaChallenge] with the server-issued PoW parameters.
  ///
  /// [algorithm] specifies the hash algorithm (`SHA-256`) and [maxnumber] sets
  /// the inclusive search upper bound starting from zero.
  const AltchaChallenge({
    required this.algorithm,
    required this.challenge,
    required this.maxnumber,
    required this.salt,
    required this.signature,
  });

  /// Parses an [AltchaChallenge] from a JSON map returned by the server.
  ///
  /// Throws a [ValidationFailure] when any required field is missing, empty,
  /// or has an invalid type.
  factory AltchaChallenge.fromJson(Map<String, dynamic> json) {
    final rawAlgorithm = json['algorithm'];
    final String algorithm;
    if (rawAlgorithm == null) {
      algorithm = 'SHA-256';
    } else if (rawAlgorithm is String && rawAlgorithm.trim().isNotEmpty) {
      algorithm = rawAlgorithm.trim();
    } else {
      throw const ValidationFailure(
        'algorithm',
        'ALTCHA algorithm must be a non-empty string',
      );
    }

    final rawChallenge = json['challenge'];
    if (rawChallenge is! String || rawChallenge.trim().isEmpty) {
      throw const ValidationFailure(
        'challenge',
        'ALTCHA challenge must be a non-empty string',
      );
    }

    final rawSalt = json['salt'];
    if (rawSalt is! String || rawSalt.isEmpty) {
      throw const ValidationFailure(
        'salt',
        'ALTCHA salt must be a non-empty string',
      );
    }

    final rawSignature = json['signature'];
    if (rawSignature is! String) {
      throw const ValidationFailure(
        'signature',
        'ALTCHA signature must be a string',
      );
    }

    final rawMaxNumber = json['maxnumber'] ?? json['maxNumber'];
    final int maxnumber;
    if (rawMaxNumber == null) {
      maxnumber = 1000000;
    } else if (rawMaxNumber is num && rawMaxNumber.isFinite) {
      maxnumber = rawMaxNumber.toInt();
    } else {
      throw const ValidationFailure(
        'maxnumber',
        'ALTCHA maxnumber must be a finite integer',
      );
    }

    if (maxnumber < 0) {
      throw const ValidationFailure(
        'maxnumber',
        'ALTCHA maxnumber must be non-negative',
      );
    }

    return AltchaChallenge(
      algorithm: algorithm,
      challenge: rawChallenge.trim(),
      maxnumber: maxnumber,
      salt: rawSalt,
      signature: rawSignature,
    );
  }

  /// Hashing algorithm name (must be `SHA-256`).
  final String algorithm;

  /// Expected lowercase or uppercase hex-encoded SHA-256 digest.
  final String challenge;

  /// Inclusive upper bound for the brute-force nonce search (`0..maxnumber`).
  final int maxnumber;

  /// Server-provided salt prepended to the candidate integer nonce.
  final String salt;

  /// Server-issued HMAC signature echoed back in the solved payload.
  final String signature;

  /// Serializes this challenge to a JSON-compatible map.
  Map<String, Object?> toJson() => <String, Object?>{
    'algorithm': algorithm,
    'challenge': challenge,
    'maxnumber': maxnumber,
    'salt': salt,
    'signature': signature,
  };
}

/// Solves [challenge] on a background isolate via [Isolate.run] and returns
/// the base64-encoded JSON verification payload expected by Elder.
///
/// Throws a [ValidationFailure] if [challenge.algorithm] is not `SHA-256`,
/// `maxnumber` is negative, or no solution exists in `0..maxnumber`.
Future<String> solveAltchaChallenge(AltchaChallenge challenge) async {
  if (challenge.algorithm.toUpperCase() != 'SHA-256') {
    throw ValidationFailure(
      'algorithm',
      'Unsupported ALTCHA algorithm: ${challenge.algorithm}',
    );
  }
  if (challenge.maxnumber < 0) {
    throw const ValidationFailure(
      'maxnumber',
      'ALTCHA maxnumber must be non-negative',
    );
  }

  final algorithm = challenge.algorithm;
  final expectedHex = challenge.challenge.toLowerCase();
  final salt = challenge.salt;
  final signature = challenge.signature;
  final maxnumber = challenge.maxnumber;
  final originalChallenge = challenge.challenge;

  return Isolate.run<String>(() {
    for (var n = 0; n <= maxnumber; n++) {
      final digest = sha256.convert(utf8.encode('$salt$n'));
      if (digest.toString() == expectedHex) {
        final payload = <String, Object?>{
          'algorithm': algorithm,
          'challenge': originalChallenge,
          'number': n,
          'salt': salt,
          'signature': signature,
        };
        return base64Encode(utf8.encode(jsonEncode(payload)));
      }
    }
    throw ValidationFailure(
      'challenge',
      'ALTCHA challenge unsolved within 0..$maxnumber',
    );
  });
}
