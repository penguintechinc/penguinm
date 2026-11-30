import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/config/constants.dart';
import 'package:gazer/models/license_state.dart';
import 'package:gazer/services/device_id.dart';
import 'package:gazer/services/license_client.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _MockClient extends Mock implements http.Client {}

class _FakeDeviceIdProvider implements DeviceIdProvider {
  @override
  Future<String> deviceId() async => 'device-abc';
}

class _ThrowingDeviceIdProvider implements DeviceIdProvider {
  @override
  Future<String> deviceId() => throw Exception('device id unavailable');
}

void main() {
  setUpAll(() {
    registerFallbackValue(Uri.parse('https://example.com'));
  });

  late _MockClient client;
  late LicenseCache cache;
  late DateTime fakeNow;

  setUp(() {
    client = _MockClient();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    cache = LicenseCache(SharedPreferencesAsync());
    fakeNow = DateTime.utc(2026, 9, 7, 12);
  });

  LicenseClient buildClient() => LicenseClient(
    client: client,
    cache: cache,
    deviceIdProvider: _FakeDeviceIdProvider(),
    now: () => fakeNow,
  );

  group('LicenseCache round trip', () {
    test('read() returns null when nothing was ever written', () async {
      expect(await cache.read(), isNull);
    });

    test('write() then read() returns the same LicenseState', () async {
      final state = LicenseState(
        status: LicenseStatus.valid,
        flags: const {'waddlebot.gazer.camera-stream': true},
        lastFetched: fakeNow,
        deviceId: 'device-abc',
      );
      await cache.write(state);
      expect(await cache.read(), state);
    });
  });

  group('validateAndFetchFlags success', () {
    test(
      'returns valid status, server flags, and lastFetched = now()',
      () async {
        when(
          () => client.post(
            any(),
            headers: any(named: 'headers'),
            body: any(named: 'body'),
          ),
        ).thenAnswer((invocation) async {
          final path = (invocation.positionalArguments.first as Uri).path;
          if (path.endsWith('/validate')) {
            return http.Response(jsonEncode({'valid': true}), 200);
          }
          return http.Response(
            jsonEncode({
              'features': {'waddlebot.gazer.camera-stream': true},
            }),
            200,
          );
        });

        final state = await buildClient().validateAndFetchFlags();

        expect(state.status, LicenseStatus.valid);
        expect(state.flags['waddlebot.gazer.camera-stream'], isTrue);
        expect(state.lastFetched, fakeNow);
      },
    );

    test(
      'ignores non-boolean feature values without discarding valid boolean flags',
      () async {
        when(
          () => client.post(
            any(),
            headers: any(named: 'headers'),
            body: any(named: 'body'),
          ),
        ).thenAnswer((invocation) async {
          final path = (invocation.positionalArguments.first as Uri).path;
          if (path.endsWith('/validate')) {
            return http.Response(jsonEncode({'valid': true}), 200);
          }
          return http.Response(
            jsonEncode({
              'features': {
                'waddlebot.gazer.camera-stream': true,
                'waddlebot.gazer.uvc-capture': true,
                'multivariate.flag': 'variant-a',
                'null.flag': null,
              },
            }),
            200,
          );
        });

        final state = await buildClient().validateAndFetchFlags();

        expect(state.status, LicenseStatus.valid);
        expect(state.flags['waddlebot.gazer.camera-stream'], isTrue);
        expect(state.flags['waddlebot.gazer.uvc-capture'], isTrue);
        expect(state.flags.containsKey('multivariate.flag'), isFalse);
      },
    );
  });

  group('validateAndFetchFlags network error with fresh cache', () {
    test('within 7 days -> gracePeriod with cached flags', () async {
      await cache.write(
        LicenseState(
          status: LicenseStatus.valid,
          flags: const {'waddlebot.gazer.camera-stream': true},
          lastFetched: fakeNow.subtract(const Duration(days: 3)),
          deviceId: 'device-abc',
        ),
      );
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenThrow(http.ClientException('connection timed out'));

      final state = await buildClient().validateAndFetchFlags();

      expect(state.status, LicenseStatus.gracePeriod);
      expect(state.flags['waddlebot.gazer.camera-stream'], isTrue);
    });

    test(
      'exactly at the grace boundary (== 7 days) -> unknown, not gracePeriod',
      () async {
        await cache.write(
          LicenseState(
            status: LicenseStatus.valid,
            flags: const {'waddlebot.gazer.camera-stream': true},
            lastFetched: fakeNow.subtract(kLicenseGracePeriod),
            deviceId: 'device-abc',
          ),
        );
        when(
          () => client.post(
            any(),
            headers: any(named: 'headers'),
            body: any(named: 'body'),
          ),
        ).thenThrow(http.ClientException('connection timed out'));

        final state = await buildClient().validateAndFetchFlags();

        expect(state.status, LicenseStatus.unknown);
      },
    );
  });

  group('validateAndFetchFlags network error with stale cache', () {
    test('older than 7 days -> unknown', () async {
      await cache.write(
        LicenseState(
          status: LicenseStatus.valid,
          flags: const {'waddlebot.gazer.camera-stream': true},
          lastFetched: fakeNow.subtract(const Duration(days: 10)),
          deviceId: 'device-abc',
        ),
      );
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenThrow(http.ClientException('connection timed out'));

      final state = await buildClient().validateAndFetchFlags();

      expect(state.status, LicenseStatus.unknown);
    });

    test('no cache at all -> unknown with empty flags', () async {
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenThrow(http.ClientException('connection timed out'));

      final state = await buildClient().validateAndFetchFlags();

      expect(state.status, LicenseStatus.unknown);
      expect(state.flags, isEmpty);
    });
  });

  group('validateAndFetchFlags device id provider throws', () {
    test('-> unknown, does not throw, and never calls the server', () async {
      final licenseClient = LicenseClient(
        client: client,
        cache: cache,
        deviceIdProvider: _ThrowingDeviceIdProvider(),
        now: () => fakeNow,
      );

      final state = await licenseClient.validateAndFetchFlags();

      expect(state.status, LicenseStatus.unknown);
      expect(state.flags, isEmpty);
      verifyNever(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      );
    });
  });

  group('validateAndFetchFlags cache.read() throws', () {
    test(
      'corrupted cached JSON is treated as no cache -> unknown, not rethrown',
      () async {
        await SharedPreferencesAsync().setString(
          'gazer.license.state',
          'not-valid-json',
        );
        when(
          () => client.post(
            any(),
            headers: any(named: 'headers'),
            body: any(named: 'body'),
          ),
        ).thenThrow(http.ClientException('connection timed out'));

        final state = await buildClient().validateAndFetchFlags();

        expect(state.status, LicenseStatus.unknown);
        expect(state.flags, isEmpty);
      },
    );
  });

  group('validateAndFetchFlags 4xx response', () {
    test('-> invalid', () async {
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response('', 401));

      final state = await buildClient().validateAndFetchFlags();

      expect(state.status, LicenseStatus.invalid);
    });
  });

  group('validateAndFetchFlags /validate body', () {
    test(
      'an explicit valid:false grades invalid and never fetches features',
      () async {
        final calledPaths = <String>[];
        when(
          () => client.post(
            any(),
            headers: any(named: 'headers'),
            body: any(named: 'body'),
          ),
        ).thenAnswer((invocation) async {
          final path = (invocation.positionalArguments.first as Uri).path;
          calledPaths.add(path);
          return http.Response(
            jsonEncode({'valid': false, 'reason': 'expired'}),
            200,
          );
        });

        final state = await buildClient().validateAndFetchFlags();

        // Previously the body was discarded entirely, so a server saying
        // "not valid" over a 200 was graded fully valid.
        expect(state.status, LicenseStatus.invalid);
        expect(calledPaths.where((p) => p.endsWith('/features')), isEmpty);
      },
    );

    test(
      'an unparseable body is not evidence of entitlement -> invalid',
      () async {
        when(
          () => client.post(
            any(),
            headers: any(named: 'headers'),
            body: any(named: 'body'),
          ),
        ).thenAnswer((_) async => http.Response('not json at all', 200));

        final state = await buildClient().validateAndFetchFlags();

        expect(state.status, LicenseStatus.invalid);
      },
    );

    test(
      'a network error still degrades to the cached result, not invalid',
      () async {
        await cache.write(
          LicenseState(
            status: LicenseStatus.valid,
            flags: const {'waddlebot.gazer.camera-stream': true},
            lastFetched: fakeNow.subtract(const Duration(days: 1)),
            deviceId: 'device-abc',
          ),
        );
        when(
          () => client.post(
            any(),
            headers: any(named: 'headers'),
            body: any(named: 'body'),
          ),
        ).thenThrow(http.ClientException('connection timed out'));

        final state = await buildClient().validateAndFetchFlags();

        // Graceful degradation is for transport failure only -- an answer
        // that says "not valid" is an answer.
        expect(state.status, LicenseStatus.gracePeriod);
      },
    );
  });

  group('validateAndFetchFlags never throws', () {
    test(
      'an unexpected exception (malformed features shape) is swallowed, not rethrown',
      () async {
        when(
          () => client.post(
            any(),
            headers: any(named: 'headers'),
            body: any(named: 'body'),
          ),
        ).thenAnswer((_) async {
          // /validate affirms; /features answers with no `features`
          // key, so the cast below it throws.
          return http.Response(jsonEncode({'valid': true}), 200);
        });

        expect(buildClient().validateAndFetchFlags(), completes);
      },
    );
  });

  group('keepalive', () {
    test('is fire-and-forget: completes even when the POST throws', () async {
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenThrow(http.ClientException('connection timed out'));

      await expectLater(buildClient().keepalive(), completes);
    });
  });

  group('keepalive device id provider throws', () {
    test('completes normally and never calls the server', () async {
      final licenseClient = LicenseClient(
        client: client,
        cache: cache,
        deviceIdProvider: _ThrowingDeviceIdProvider(),
        now: () => fakeNow,
      );

      await expectLater(licenseClient.keepalive(), completes);
      verifyNever(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      );
    });
  });
}
