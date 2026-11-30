import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/models/streaming_destination.dart';
import 'package:gazer/services/waddles_session_store.dart';
import 'package:mocktail/mocktail.dart';

class _MockSecureStorage extends Mock implements FlutterSecureStorage {}

void main() {
  late Map<String, String> backing;
  late _MockSecureStorage secure;
  late SecureWaddlesSessionStore store;

  setUp(() {
    backing = <String, String>{};
    secure = _MockSecureStorage();
    when(
      () => secure.write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((invocation) async {
      final key = invocation.namedArguments[#key] as String;
      final value = invocation.namedArguments[#value] as String?;
      if (value == null) {
        backing.remove(key);
      } else {
        backing[key] = value;
      }
    });
    when(() => secure.read(key: any(named: 'key'))).thenAnswer(
      (invocation) async => backing[invocation.namedArguments[#key] as String],
    );
    when(() => secure.delete(key: any(named: 'key'))).thenAnswer((
      invocation,
    ) async {
      backing.remove(invocation.namedArguments[#key] as String);
    });

    store = SecureWaddlesSessionStore(secure: secure);
  });

  const sample = WaddlesSession(
    serverUrl: 'https://waddles.app',
    token: 'jwt-token-secret-9999',
    userId: '11111111-1111-1111-1111-111111111111',
    displayName: 'penguin',
    tenantSlug: 'penguintech',
  );

  test('read returns null when nothing is persisted', () async {
    expect(await store.read(), isNull);
  });

  test(
    'save -> read -> clear round-trips strictly through FlutterSecureStorage',
    () async {
      await store.save(sample);
      expect(backing.containsKey('gazer.waddles.session'), isTrue);
      expect(await store.read(), sample);

      await store.clear();
      expect(backing, isEmpty);
      expect(await store.read(), isNull);
    },
  );

  test(
    'read degrades to null on corrupt JSON, non-object JSON, missing required fields, or storage error',
    () async {
      backing['gazer.waddles.session'] = '{not-valid-json';
      expect(await store.read(), isNull);

      backing['gazer.waddles.session'] = jsonEncode(['not-a-map']);
      expect(await store.read(), isNull);

      backing['gazer.waddles.session'] = jsonEncode({
        'serverUrl': '',
        'token': 'tok',
        'userId': 'u1',
        'displayName': 'u1',
      });
      expect(await store.read(), isNull);

      when(
        () => secure.read(key: any(named: 'key')),
      ).thenThrow(Exception('keystore locked'));
      expect(await store.read(), isNull);
    },
  );
}
