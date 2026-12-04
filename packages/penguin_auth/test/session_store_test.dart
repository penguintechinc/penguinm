import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';

class _FailingSecureStorage extends Fake implements FlutterSecureStorage {
  _FailingSecureStorage({
    this.failRead = false,
    this.failWrite = false,
    this.failDelete = false,
    this.corruptReadValue,
  });

  final bool failRead;
  final bool failWrite;
  final bool failDelete;
  final String? corruptReadValue;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failRead) {
      throw PlatformException(code: 'read_error', message: 'keychain locked');
    }
    return corruptReadValue;
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failWrite) {
      throw PlatformException(code: 'write_error', message: 'disk full');
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failDelete) {
      throw PlatformException(code: 'delete_error', message: 'delete denied');
    }
  }
}

Session _buildTestSession() {
  const header = 'eyJhbGciOiJIUzI1NiJ9';
  const payload =
      'eyJzdWIiOiJ1c2VyLTEyMyIsImlzcyI6Imh0dHBzOi8vYXV0aC5leGFtcGxlLmNvbSIsImV4cCI6OTk5OTk5OTk5OX0';
  const sig = 'dummy';
  const jwt = '$header.$payload.$sig';

  final claims = JwtClaims.decode(jwt);
  return Session(
    accessToken: jwt,
    refreshToken: 'refresh-token-123',
    expiresAt: DateTime(2099, 12, 31),
    claims: claims,
  );
}

void main() {
  group('SessionStore', () {
    test('saves and loads a session', () async {
      // Use setMockInitialValues to mock flutter_secure_storage.
      FlutterSecureStorage.setMockInitialValues({});

      final store = SessionStore();

      // Create a session
      final header =
          'eyJhbGciOiJIUzI1NiJ9'; // {"alg":"HS256"} (no padding for simplicity)
      final payload =
          'eyJzdWIiOiJ1c2VyLTEyMyIsImlzcyI6Imh0dHBzOi8vYXV0aC5leGFtcGxlLmNvbSIsImV4cCI6OTk5OTk5OTk5OX0'; // no padding
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';

      final claims = JwtClaims.decode(jwt);
      final session = Session(
        accessToken: jwt,
        refreshToken: 'refresh-token-123',
        expiresAt: DateTime(2099, 12, 31),
        claims: claims,
      );

      // Save session
      await store.save(session);

      // Load session
      final loaded = await store.load();

      expect(loaded, isNotNull);
      expect(loaded!.accessToken, session.accessToken);
      expect(loaded.refreshToken, session.refreshToken);
      expect(loaded.expiresAt, session.expiresAt);
      expect(loaded.claims.sub, session.claims.sub);
    });

    test('returns null when no session is saved', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final store = SessionStore();

      final loaded = await store.load();
      expect(loaded, isNull);
    });

    test('clears a saved session', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final store = SessionStore();

      // Create and save a session
      final header = 'eyJhbGciOiJIUzI1NiJ9';
      final payload =
          'eyJzdWIiOiJ1c2VyLTEyMyIsImlzcyI6Imh0dHBzOi8vYXV0aC5leGFtcGxlLmNvbSIsImV4cCI6OTk5OTk5OTk5OX0';
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';
      final claims = JwtClaims.decode(jwt);
      final session = Session(
        accessToken: jwt,
        refreshToken: 'refresh-token-123',
        expiresAt: DateTime(2099, 12, 31),
        claims: claims,
      );

      await store.save(session);
      var loaded = await store.load();
      expect(loaded, isNotNull);

      // Clear the session
      await store.clear();
      loaded = await store.load();
      expect(loaded, isNull);
    });

    test(
      'save throws StorageFailure and logs error when storage fails',
      () async {
        final logLines = <String>[];
        final store = SessionStore(
          storage: _FailingSecureStorage(failWrite: true),
          log: ConsoleLogger(sink: logLines.add),
        );
        final session = _buildTestSession();

        await expectLater(
          store.save(session),
          throwsA(
            isA<StorageFailure>().having(
              (f) => f.message,
              'message',
              contains('Failed to persist session:'),
            ),
          ),
        );

        expect(logLines.any((l) => l.contains('"level":"error"')), isTrue);
        for (final line in logLines) {
          expect(line, isNot(contains(session.accessToken)));
          expect(line, isNot(contains(session.refreshToken!)));
        }
      },
    );

    test('save throws StorageFailure even when logger is omitted', () async {
      final store = SessionStore(
        storage: _FailingSecureStorage(failWrite: true),
      );

      await expectLater(
        store.save(_buildTestSession()),
        throwsA(isA<StorageFailure>()),
      );
    });

    test(
      'load logs warning and returns null when storage fails or is corrupt',
      () async {
        final logLines = <String>[];
        final logger = ConsoleLogger(sink: logLines.add);

        final failingStore = SessionStore(
          storage: _FailingSecureStorage(failRead: true),
          log: logger,
        );
        expect(await failingStore.load(), isNull);
        expect(logLines.any((l) => l.contains('"level":"warn"')), isTrue);

        logLines.clear();
        final corruptStore = SessionStore(
          storage: _FailingSecureStorage(corruptReadValue: '{not-valid-json'),
          log: logger,
        );
        expect(await corruptStore.load(), isNull);
        expect(logLines.any((l) => l.contains('"level":"warn"')), isTrue);
      },
    );

    test('clear logs warning when storage delete fails', () async {
      final logLines = <String>[];
      final store = SessionStore(
        storage: _FailingSecureStorage(failDelete: true),
        log: ConsoleLogger(sink: logLines.add),
      );

      await store.clear();
      expect(logLines.any((l) => l.contains('"level":"warn"')), isTrue);
    });
  });
}
