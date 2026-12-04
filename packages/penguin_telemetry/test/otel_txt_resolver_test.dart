import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_telemetry/penguin_telemetry.dart';

void main() {
  group('OtelTxtResolver.parseTxtRecord', () {
    test('parses bare https URL and strips quotes', () {
      final uri = OtelTxtResolver.parseTxtRecord(
        '"https://otel.penguintech.cloud:4318"',
      );
      expect(uri, Uri.parse('https://otel.penguintech.cloud:4318'));
    });

    test('parses key=value TXT formats', () {
      expect(
        OtelTxtResolver.parseTxtRecord('v=1; otel=https://otel.penguintech.io'),
        Uri.parse('https://otel.penguintech.io'),
      );
      expect(
        OtelTxtResolver.parseTxtRecord('otlp=https://otlp.penguintech.io:4318'),
        Uri.parse('https://otlp.penguintech.io:4318'),
      );
    });

    test('returns null for non-OTel TXT records', () {
      expect(
        OtelTxtResolver.parseTxtRecord('v=spf1 include:_spf.google.com'),
        isNull,
      );
      expect(OtelTxtResolver.parseTxtRecord(''), isNull);
    });
  });

  group('OtelTxtResolver.resolve', () {
    test('checks _otel.penguintech.io first then penguintech.io', () async {
      final queried = <String>[];
      final uri = await OtelTxtResolver.resolve(
        lookupTxt: (host) async {
          queried.add(host);
          if (host == 'penguintech.io') {
            return ['otel=https://otel.penguintech.io:4318'];
          }
          return const [];
        },
      );

      expect(queried, ['_otel.penguintech.io', 'penguintech.io']);
      expect(uri, Uri.parse('https://otel.penguintech.io:4318'));
    });

    test('returns null when no TXT record exists or lookup throws', () async {
      final uri = await OtelTxtResolver.resolve(
        lookupTxt: (_) async => throw Exception('dns unavailable'),
      );
      expect(uri, isNull);
    });
  });
}
