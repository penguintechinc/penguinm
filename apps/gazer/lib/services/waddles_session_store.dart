import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/streaming_destination.dart';

/// Persistence boundary for the optional [WaddlesSession].
///
/// Implementations must store the auth token and server URL only in
/// platform-secure storage (never `SharedPreferences`) and never log the
/// token or email.
abstract class WaddlesSessionStore {
  /// Returns the persisted session, or `null` when signed out or corrupted.
  Future<WaddlesSession?> read();

  /// Persists [session] to secure storage.
  Future<void> save(WaddlesSession session);

  /// Removes any persisted session from secure storage.
  Future<void> clear();
}

/// [WaddlesSessionStore] backed exclusively by [FlutterSecureStorage].
class SecureWaddlesSessionStore implements WaddlesSessionStore {
  SecureWaddlesSessionStore({required this._secure});

  final FlutterSecureStorage _secure;

  static const String _kSessionKey = 'gazer.waddles.session';

  @override
  Future<WaddlesSession?> read() async {
    try {
      final String? raw = await _secure.read(key: _kSessionKey);
      if (raw == null || raw.isEmpty) return null;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final WaddlesSession session = WaddlesSession.fromJson(decoded);
      if (session.serverUrl.isEmpty ||
          session.token.isEmpty ||
          session.userId.isEmpty) {
        return null;
      }
      return session;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(WaddlesSession session) async {
    await _secure.write(key: _kSessionKey, value: jsonEncode(session.toJson()));
  }

  @override
  Future<void> clear() async {
    await _secure.delete(key: _kSessionKey);
  }
}
