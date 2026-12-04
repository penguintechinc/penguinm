import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:penguin_core/penguin_core.dart';
import 'session.dart';

/// Persists authenticated sessions in flutter_secure_storage (encrypted on device).
/// Tokens are NEVER stored in plaintext (SharedPreferences, etc.).
class SessionStore {
  /// Creates a session store, optionally using a custom storage backend
  /// (for testing via [FlutterSecureStorage.setMockInitialValues]) and [log].
  SessionStore({FlutterSecureStorage? storage, this._log})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  final PenguinLogger? _log;
  static const String _storageKey = 'penguin_auth_session';

  /// Loads the saved session, if any.
  Future<Session?> load() async {
    try {
      final json = await _storage.read(key: _storageKey);
      if (json == null) return null;

      final data = jsonDecode(json) as Map<String, dynamic>;
      return Session.fromJson(data);
    } catch (error, stackTrace) {
      // Storage error or corrupt data; treat as no session.
      _log?.log(
        LogLevel.warn,
        'Failed to load session from secure storage; treating as empty',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Saves a session to secure storage.
  ///
  /// Throws [StorageFailure] if persistence fails.
  Future<void> save(Session session) async {
    try {
      final json = jsonEncode(session.toJson());
      await _storage.write(key: _storageKey, value: json);
    } catch (error, stackTrace) {
      _log?.error(
        'Failed to persist session to secure storage',
        error: error,
        stackTrace: stackTrace,
      );
      throw StorageFailure('Failed to persist session: $error');
    }
  }

  /// Clears the saved session from secure storage.
  Future<void> clear() async {
    try {
      await _storage.delete(key: _storageKey);
    } catch (error, stackTrace) {
      // Best-effort delete; nothing more to do if the platform rejects it.
      _log?.log(
        LogLevel.warn,
        'Failed to clear session from secure storage',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
