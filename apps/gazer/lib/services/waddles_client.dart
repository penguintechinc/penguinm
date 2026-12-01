import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/constants.dart';
import '../models/streaming_destination.dart';
import '../telemetry/gazer_telemetry.dart';
import 'destination_filter.dart';
import 'gazer_log.dart';

/// Classification of Waddles authentication and URL validation errors.
enum WaddlesAuthErrorKind {
  invalidServerUrl(1),
  invalidCredentials(2),
  emailVerificationRequired(3),
  sessionExpired(4);

  const WaddlesAuthErrorKind(this.code);

  /// Stable integer code for this auth error category.
  final int code;
}

/// Typed authentication or server-URL validation failure from [WaddlesClient].
///
/// Never embeds raw passwords, email addresses, or JWT tokens.
class WaddlesAuthException implements Exception {
  const WaddlesAuthException(this.kind, this.message);

  /// Structured error category for localized UI rendering.
  final WaddlesAuthErrorKind kind;

  /// Non-secret diagnostic summary.
  final String message;

  @override
  String toString() => 'WaddlesAuthException(${kind.name}): $message';
}

/// Classification of Waddles transport and non-auth API failures.
enum WaddlesApiErrorKind {
  timeout(1),
  tlsError(2),
  networkUnreachable(3),
  accessBlocked(4),
  endpointNotFound(5),
  rateLimited(6),
  serverUnavailable(7),
  unexpectedResponse(8),
  featureNotEnabled(9);

  const WaddlesApiErrorKind(this.code);

  /// Stable integer code for this API error category.
  final int code;

  /// Maps a non-2xx HTTP [statusCode] to its structured [WaddlesApiErrorKind].
  static WaddlesApiErrorKind fromStatusCode(int statusCode) {
    if (statusCode == 402) return WaddlesApiErrorKind.featureNotEnabled;
    if (statusCode == 403) return WaddlesApiErrorKind.accessBlocked;
    if (statusCode == 404) return WaddlesApiErrorKind.endpointNotFound;
    if (statusCode == 429) return WaddlesApiErrorKind.rateLimited;
    if (statusCode >= 500) return WaddlesApiErrorKind.serverUnavailable;
    return WaddlesApiErrorKind.unexpectedResponse;
  }
}

/// Typed transport or server-side API failure from [WaddlesClient].
///
/// Carries a structured [kind] and optional HTTP [statusCode] only — never
/// raw response HTML/bodies or credentials.
class WaddlesApiException implements Exception {
  const WaddlesApiException(
    this.message, {
    this.kind = WaddlesApiErrorKind.unexpectedResponse,
    this.statusCode,
  });

  /// Structured error category for localized UI rendering.
  final WaddlesApiErrorKind kind;

  /// HTTP status code if a server response was received, else `null`.
  final int? statusCode;

  /// Non-secret diagnostic summary.
  final String message;

  @override
  String toString() =>
      'WaddlesApiException(${kind.name}, statusCode: $statusCode): $message';
}

/// HTTP client for Waddles `hub_api` v1 optional account login and
/// `svc-streaming` destination discovery.
///
/// Security & observability contract:
/// - Enforces `https://` for every server URL except explicit dev loopback
///   (`http://10.0.2.2`, `http://127.0.0.1`, `http://localhost`).
/// - Never logs email, password, JWT token, or stream key to [GazerLog] or
///   [GazerTelemetry].
/// - Emits sanitized [GazerLog] entries plus OTel spans, counters, and latency
///   histograms on login, destination fetches, key operations, and logout.
class WaddlesClient {
  WaddlesClient({required this._client, this._timeout = kHttpTimeout});

  final http.Client _client;
  final Duration _timeout;

  static const Set<String> _devLoopbackHosts = <String>{
    '10.0.2.2',
    '127.0.0.1',
    'localhost',
  };

  /// Matches a bare host (optionally with `:port` and `/path`) when the user
  /// omits `https://` — rejects explicit schemes (`ftp://`, `javascript:...`),
  /// userinfo (`user:pass@host`), and empty hosts (`:8443`).
  static final RegExp _bareHostPattern = RegExp(
    r'^[a-zA-Z0-9.-]+(?::\d+)?(?:/.*)?$',
  );

  static const Map<String, String> _jsonHeaders = <String, String>{
    'content-type': 'application/json',
    'accept': 'application/json',
  };

  /// Validates and normalizes [raw] into a Waddles server base [Uri].
  ///
  /// Bare hosts without a scheme (e.g. `waddles-alpha.penguintech.cloud:8443`
  /// or `waddles.app`) are normalized by prepending `https://`. Explicit
  /// schemes must be `https://` (or `http://` strictly on dev loopback hosts
  /// `10.0.2.2`, `127.0.0.1`, `localhost`). Rejects embedded whitespace,
  /// empty/malformed hosts, credentials (`userInfo`), queries, and fragments.
  /// Strips trailing slashes. Throws [WaddlesAuthException] with
  /// [WaddlesAuthErrorKind.invalidServerUrl] on any violation.
  static Uri normalizeServerUrl(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty || RegExp(r'\s').hasMatch(trimmed)) {
      throw const WaddlesAuthException(
        WaddlesAuthErrorKind.invalidServerUrl,
        'Server URL is required',
      );
    }
    final String candidate =
        (!trimmed.contains('://') && _bareHostPattern.hasMatch(trimmed))
        ? 'https://$trimmed'
        : trimmed;
    final Uri? parsed = Uri.tryParse(candidate);
    if (parsed == null ||
        parsed.host.isEmpty ||
        parsed.userInfo.isNotEmpty ||
        parsed.hasQuery ||
        parsed.hasFragment ||
        (parsed.hasPort && (parsed.port < 1 || parsed.port > 65535))) {
      throw const WaddlesAuthException(
        WaddlesAuthErrorKind.invalidServerUrl,
        'Invalid Waddles server URL',
      );
    }
    final String scheme = parsed.scheme.toLowerCase();
    final String host = parsed.host.toLowerCase();
    if (host.startsWith('.') || host.endsWith('.') || host.contains('..')) {
      throw const WaddlesAuthException(
        WaddlesAuthErrorKind.invalidServerUrl,
        'Invalid Waddles server URL',
      );
    }
    final bool allowedScheme =
        scheme == 'https' ||
        (scheme == 'http' && _devLoopbackHosts.contains(host));
    if (!allowedScheme) {
      throw const WaddlesAuthException(
        WaddlesAuthErrorKind.invalidServerUrl,
        'Waddles server URL must use https://',
      );
    }
    String cleanPath = parsed.path;
    while (cleanPath.endsWith('/')) {
      cleanPath = cleanPath.substring(0, cleanPath.length - 1);
    }
    return Uri(
      scheme: scheme,
      host: host,
      port: parsed.hasPort ? parsed.port : null,
      path: cleanPath,
    );
  }

  /// Authenticates against `POST /api/v1/auth/login` and returns an immutable
  /// [WaddlesSession].
  Future<WaddlesSession> login({
    required String serverUrl,
    required String email,
    required String password,
    String? tenantSlug,
  }) async {
    final Uri baseUri = normalizeServerUrl(serverUrl);
    final Stopwatch stopwatch = Stopwatch()..start();
    final Span span = GazerTelemetry.startSpan('gazer.waddles.login');
    String outcome = 'error';
    try {
      final String trimmedSlug = tenantSlug?.trim() ?? '';
      final Map<String, Object?> payload = <String, Object?>{
        'email': email.trim(),
        'password': password,
        if (trimmedSlug.isNotEmpty) 'tenantSlug': trimmedSlug,
      };
      final http.Response response = await _client
          .post(
            _endpoint(baseUri, '/api/v1/auth/login'),
            headers: _jsonHeaders,
            body: jsonEncode(payload),
          )
          .timeout(_timeout);

      final Map<String, dynamic>? body = _decodeObject(response.body);
      if (response.statusCode == 401) {
        outcome = 'invalid_credentials';
        throw const WaddlesAuthException(
          WaddlesAuthErrorKind.invalidCredentials,
          'Invalid credentials',
        );
      }
      if (response.statusCode == 403 && body?['requiresVerification'] == true) {
        outcome = 'verification_required';
        throw const WaddlesAuthException(
          WaddlesAuthErrorKind.emailVerificationRequired,
          'Email verification required',
        );
      }
      if (response.statusCode != 200) {
        throw WaddlesApiException(
          'Unexpected login response',
          kind: WaddlesApiErrorKind.fromStatusCode(response.statusCode),
          statusCode: response.statusCode,
        );
      }
      if (body == null) {
        throw const WaddlesApiException(
          'Malformed login response',
          kind: WaddlesApiErrorKind.unexpectedResponse,
          statusCode: 200,
        );
      }

      final String? token = body['token'] as String?;
      final Map<String, dynamic>? user = body['user'] is Map
          ? Map<String, dynamic>.from(body['user'] as Map)
          : null;
      final String? userId = user?['id']?.toString();
      if (token == null || token.isEmpty || userId == null || userId.isEmpty) {
        throw const WaddlesApiException(
          'Malformed login payload',
          kind: WaddlesApiErrorKind.unexpectedResponse,
          statusCode: 200,
        );
      }
      final String displayName = _nonEmptyOr(
        user?['displayName'] as String?,
        _nonEmptyOr(user?['username'] as String?, userId),
      );

      outcome = 'success';
      GazerLog.info('waddles.login', <String, Object?>{
        'host': baseUri.host,
        'outcome': outcome,
      });
      return WaddlesSession(
        serverUrl: baseUri.toString(),
        token: token,
        userId: userId,
        displayName: displayName,
        tenantSlug: trimmedSlug.isEmpty ? null : trimmedSlug,
      );
    } on WaddlesAuthException {
      GazerLog.warn('waddles.login', <String, Object?>{
        'host': baseUri.host,
        'outcome': outcome,
      });
      rethrow;
    } on WaddlesApiException catch (apiError) {
      outcome = apiError.kind.name;
      GazerLog.warn('waddles.login', <String, Object?>{
        'host': baseUri.host,
        'outcome': outcome,
        if (apiError.statusCode != null) 'statusCode': apiError.statusCode,
      });
      rethrow;
    } catch (error) {
      final WaddlesApiException classified = _classifyTransportError(
        'Login request',
        error,
      );
      outcome = classified.kind.name;
      GazerLog.error('waddles.login', <String, Object?>{
        'host': baseUri.host,
        'outcome': outcome,
        'errorType': error.runtimeType.toString(),
      });
      throw classified;
    } finally {
      stopwatch.stop();
      span.setAttribute('outcome', outcome);
      span.end();
      GazerTelemetry.counter('gazer.waddles.login', <String, Object?>{
        'outcome': outcome,
      });
      GazerTelemetry.histogram(
        'gazer.waddles.login_latency_ms',
        stopwatch.elapsedMilliseconds.toDouble(),
      );
    }
  }

  /// Fetches all `svc-streaming` broadcast ingest and voice/call room endpoints
  /// visible to [session] across the user's Waddles communities.
  ///
  /// Attempts the forward-compatible single-call multi-protocol endpoint
  /// `GET /api/v1/user/streaming/endpoints` first; on `404`/`405` falls back
  /// seamlessly to the multi-call v1 routes (`/api/v1/auth/me` ->
  /// `/api/v1/admin/{id}/streams` + `/destinations` +
  /// `/api/v1/community/{id}/interact/voice/rooms`).
  Future<List<WaddlesDestination>> fetchDestinations(
    WaddlesSession session,
  ) async {
    final Uri baseUri = normalizeServerUrl(session.serverUrl);
    final Stopwatch stopwatch = Stopwatch()..start();
    final Span span = GazerTelemetry.startSpan(
      'gazer.waddles.fetch_destinations',
    );
    String outcome = 'error';
    int communityCount = 0;
    int destinationCount = 0;

    try {
      final Map<String, String> authHeaders = _authHeaders(session.token);

      final List<WaddlesDestination>? unified = await _tryUnifiedEndpoints(
        baseUri: baseUri,
        authHeaders: authHeaders,
      );
      if (unified != null) {
        destinationCount = unified.length;
        communityCount = unified
            .map((WaddlesDestination d) => d.communityId)
            .where((String id) => id.isNotEmpty)
            .toSet()
            .length;
        outcome = 'success';
        GazerLog.info('waddles.fetchDestinations', <String, Object?>{
          'host': baseUri.host,
          'source': 'unified',
          'communityCount': communityCount,
          'destinationCount': destinationCount,
        });
        return unified;
      }

      final http.Response meResp = await _client
          .get(_endpoint(baseUri, '/api/v1/auth/me'), headers: authHeaders)
          .timeout(_timeout);

      if (meResp.statusCode == 401) {
        outcome = 'session_expired';
        throw const WaddlesAuthException(
          WaddlesAuthErrorKind.sessionExpired,
          'Waddles session expired',
        );
      }
      if (meResp.statusCode != 200) {
        throw WaddlesApiException(
          'Failed to load Waddles profile',
          kind: WaddlesApiErrorKind.fromStatusCode(meResp.statusCode),
          statusCode: meResp.statusCode,
        );
      }

      final Map<String, dynamic>? meBody = _decodeObject(meResp.body);
      if (meBody == null) {
        throw const WaddlesApiException(
          'Malformed Waddles profile response',
          kind: WaddlesApiErrorKind.unexpectedResponse,
          statusCode: 200,
        );
      }
      final Object? rawUser = meBody['user'];
      if (rawUser == null) {
        outcome = 'session_expired';
        throw const WaddlesAuthException(
          WaddlesAuthErrorKind.sessionExpired,
          'Waddles session expired',
        );
      }
      if (rawUser is! Map) {
        throw const WaddlesApiException(
          'Malformed Waddles profile payload',
          kind: WaddlesApiErrorKind.unexpectedResponse,
          statusCode: 200,
        );
      }
      final Map<String, dynamic> user = Map<String, dynamic>.from(rawUser);
      final bool isSuperAdmin = user['isSuperAdmin'] == true;
      final List<dynamic> rawCommunities = user['communities'] is List
          ? user['communities'] as List<dynamic>
          : const <dynamic>[];

      final List<WaddlesDestination> results = <WaddlesDestination>[];
      for (final dynamic entry in rawCommunities) {
        if (entry is! Map) continue;
        final Map<String, dynamic> community = Map<String, dynamic>.from(entry);
        final String communityId = community['id']?.toString().trim() ?? '';
        if (communityId.isEmpty) continue;
        communityCount += 1;

        final String communityName = _nonEmptyOr(
          community['displayName'] as String?,
          _nonEmptyOr(community['name'] as String?, communityId),
        );
        final String role = (community['role'] as String? ?? '').toLowerCase();
        final bool isAdmin = isSuperAdmin || role == 'owner' || role == 'admin';

        if (isAdmin) {
          final List<WaddlesDestination> broadcastEndpoints =
              await _fetchCommunityBroadcast(
                baseUri: baseUri,
                authHeaders: authHeaders,
                communityId: communityId,
                communityName: communityName,
              );
          results.addAll(broadcastEndpoints);
        }

        final List<WaddlesDestination> roomEndpoints =
            await _fetchCommunityVoiceRooms(
              baseUri: baseUri,
              authHeaders: authHeaders,
              communityId: communityId,
              communityName: communityName,
            );
        results.addAll(roomEndpoints);
      }

      destinationCount = results.length;
      outcome = 'success';
      GazerLog.info('waddles.fetchDestinations', <String, Object?>{
        'host': baseUri.host,
        'source': 'fallback',
        'communityCount': communityCount,
        'destinationCount': destinationCount,
      });
      return results;
    } on WaddlesAuthException catch (error) {
      outcome = error.kind.name;
      GazerLog.warn('waddles.fetchDestinations', <String, Object?>{
        'host': baseUri.host,
        'outcome': outcome,
      });
      rethrow;
    } on WaddlesApiException catch (apiError) {
      outcome = apiError.kind.name;
      GazerLog.warn('waddles.fetchDestinations', <String, Object?>{
        'host': baseUri.host,
        'outcome': outcome,
        if (apiError.statusCode != null) 'statusCode': apiError.statusCode,
      });
      rethrow;
    } catch (error) {
      final WaddlesApiException classified = _classifyTransportError(
        'Fetch Waddles destinations',
        error,
      );
      outcome = classified.kind.name;
      GazerLog.error('waddles.fetchDestinations', <String, Object?>{
        'host': baseUri.host,
        'outcome': outcome,
        'errorType': error.runtimeType.toString(),
      });
      throw classified;
    } finally {
      stopwatch.stop();
      span.setAttribute('outcome', outcome);
      span.setAttribute('destinationCount', destinationCount);
      span.end();
      GazerTelemetry.counter(
        'gazer.waddles.fetch_destinations',
        <String, Object?>{'outcome': outcome},
      );
      GazerTelemetry.histogram(
        'gazer.waddles.fetch_destinations_latency_ms',
        stopwatch.elapsedMilliseconds.toDouble(),
      );
    }
  }

  /// Creates (when [rotate] is `false`) or regenerates (when [rotate] is `true`)
  /// the broadcast stream key for [destination.communityId].
  ///
  /// Must only be invoked after explicit user confirmation.
  Future<WaddlesKeyMintResult> createOrRotateStreamKey({
    required WaddlesSession session,
    required WaddlesDestination destination,
    required bool rotate,
  }) async {
    final Uri baseUri = normalizeServerUrl(session.serverUrl);
    final String action = rotate ? 'rotate' : 'create';
    final Stopwatch stopwatch = Stopwatch()..start();
    final Span span = GazerTelemetry.startSpan('gazer.waddles.stream_key');
    String outcome = 'error';

    try {
      final String path = rotate
          ? '/api/v1/admin/${destination.communityId}/streams/key/regenerate'
          : '/api/v1/admin/${destination.communityId}/streams';
      final http.Response response = await _client
          .post(
            _endpoint(baseUri, path),
            headers: _authHeaders(session.token),
            body: jsonEncode(<String, Object?>{}),
          )
          .timeout(_timeout);

      if (response.statusCode == 401) {
        outcome = 'session_expired';
        throw const WaddlesAuthException(
          WaddlesAuthErrorKind.sessionExpired,
          'Waddles session expired',
        );
      }
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw WaddlesApiException(
          'Stream key $action failed',
          kind: WaddlesApiErrorKind.fromStatusCode(response.statusCode),
          statusCode: response.statusCode,
        );
      }

      final Map<String, dynamic>? body = _decodeObject(response.body);
      final String? streamKey =
          (body?['streamKey'] ?? body?['stream_key']) as String?;
      if (streamKey == null || streamKey.isEmpty) {
        throw WaddlesApiException(
          'Waddles did not return a stream key',
          kind: WaddlesApiErrorKind.unexpectedResponse,
          statusCode: response.statusCode,
        );
      }

      final Map<String, dynamic>? config = body?['config'] is Map
          ? Map<String, dynamic>.from(body!['config'] as Map)
          : null;
      final String? updatedUrl = config?['ingest_url'] as String?;
      final StreamingProtocol updatedProtocol =
          (updatedUrl != null && updatedUrl.trim().isNotEmpty)
          ? (inferProtocolFromUrl(updatedUrl) ?? destination.protocol)
          : destination.protocol;
      final WaddlesDestination updatedDestination = destination.copyWith(
        url: (updatedUrl != null && updatedUrl.trim().isNotEmpty)
            ? updatedUrl.trim()
            : destination.url,
        protocol: updatedProtocol,
        streamKeySet: true,
        streamKeyFingerprint:
            config?['stream_key_fingerprint'] as String? ??
            destination.streamKeyFingerprint,
        videoCodec: config?['video_codec'] as String? ?? destination.videoCodec,
        audioCodec: config?['audio_codec'] as String? ?? destination.audioCodec,
        enabled: config?['enabled'] is bool
            ? config!['enabled'] as bool
            : destination.enabled,
        configExists: true,
      );

      outcome = 'success';
      GazerLog.info('waddles.streamKey', <String, Object?>{
        'host': baseUri.host,
        'communityId': destination.communityId,
        'action': action,
        'outcome': outcome,
      });
      return WaddlesKeyMintResult(
        destination: updatedDestination,
        streamKey: streamKey,
      );
    } on WaddlesAuthException {
      GazerLog.warn('waddles.streamKey', <String, Object?>{
        'host': baseUri.host,
        'communityId': destination.communityId,
        'action': action,
        'outcome': outcome,
      });
      rethrow;
    } on WaddlesApiException catch (apiError) {
      outcome = apiError.kind.name;
      GazerLog.warn('waddles.streamKey', <String, Object?>{
        'host': baseUri.host,
        'communityId': destination.communityId,
        'action': action,
        'outcome': outcome,
        if (apiError.statusCode != null) 'statusCode': apiError.statusCode,
      });
      rethrow;
    } catch (error) {
      final WaddlesApiException classified = _classifyTransportError(
        'Stream key $action',
        error,
      );
      outcome = classified.kind.name;
      GazerLog.error('waddles.streamKey', <String, Object?>{
        'host': baseUri.host,
        'communityId': destination.communityId,
        'action': action,
        'outcome': outcome,
        'errorType': error.runtimeType.toString(),
      });
      throw classified;
    } finally {
      stopwatch.stop();
      span.setAttribute('action', action);
      span.setAttribute('outcome', outcome);
      span.end();
      GazerTelemetry.counter('gazer.waddles.stream_key', <String, Object?>{
        'action': action,
        'outcome': outcome,
      });
      GazerTelemetry.histogram(
        'gazer.waddles.stream_key_latency_ms',
        stopwatch.elapsedMilliseconds.toDouble(),
      );
    }
  }

  /// Best-effort `POST /api/v1/auth/logout`; swallows network/HTTP errors so
  /// local session teardown always completes.
  Future<void> logout(WaddlesSession session) async {
    final Span span = GazerTelemetry.startSpan('gazer.waddles.logout');
    String host = session.serverHost;
    try {
      final Uri baseUri = normalizeServerUrl(session.serverUrl);
      host = baseUri.host;
      await _client
          .post(
            _endpoint(baseUri, '/api/v1/auth/logout'),
            headers: _authHeaders(session.token),
          )
          .timeout(_timeout);
    } catch (_) {
      // Best-effort: local sign-out proceeds even if the server is unreachable.
    } finally {
      span.end();
      GazerLog.info('waddles.logout', <String, Object?>{'host': host});
      GazerTelemetry.counter('gazer.waddles.logout');
    }
  }

  /// Creates an outbound RTMP/RTMPS streaming bridge on Waddles for
  /// [communityId] via `POST /api/v1/admin/{communityId}/streams/destinations`.
  ///
  /// Validates [rtmpUrl] (`rtmp://` or `rtmps://`, `<= 1024` chars) and
  /// [streamKey] (non-empty trimmed, `<= 500` chars) client-side before sending
  /// any request; never logs or persists [streamKey] or unredacted [rtmpUrl].
  Future<StreamingBridge> createStreamingBridge({
    required WaddlesSession session,
    required String communityId,
    required BridgePlatform platform,
    required String rtmpUrl,
    required String streamKey,
    BridgeResolution maxResolution = BridgeResolution.p1080,
    bool forceCut = false,
  }) async {
    final Uri baseUri = normalizeServerUrl(session.serverUrl);
    final Stopwatch stopwatch = Stopwatch()..start();
    final Span span = GazerTelemetry.startSpan('gazer.waddles.bridge_create');
    String outcome = 'error';
    String safeCommunityId = '';
    String? createdBridgeId;

    try {
      safeCommunityId = _validatePathId(communityId, 'community ID');
      final String trimmedUrl = _validateRtmpBridgeUrl(rtmpUrl);
      final String trimmedKey = streamKey.trim();
      if (trimmedKey.isEmpty || trimmedKey.length > 500) {
        throw const WaddlesApiException(
          'Invalid stream key for streaming bridge',
          kind: WaddlesApiErrorKind.unexpectedResponse,
        );
      }

      final http.Response response = await _client
          .post(
            _endpoint(
              baseUri,
              '/api/v1/admin/$safeCommunityId/streams/destinations',
            ),
            headers: _authHeaders(session.token),
            body: jsonEncode(<String, Object?>{
              'platform': platform.wireName,
              'rtmp_url': trimmedUrl,
              'stream_key': trimmedKey,
              'max_resolution': maxResolution.wireName,
              'video_codec': 'h264',
              'enabled': true,
              'force_cut': forceCut,
            }),
          )
          .timeout(_timeout);

      final StreamingBridge bridge = _decodeBridgeMutationResponse(
        response,
        failureMessage: 'Create streaming bridge failed',
        fallbackPlatform: platform,
        fallbackRtmpUrl: trimmedUrl,
        fallbackMaxResolution: maxResolution,
        fallbackForceCut: forceCut,
      );
      createdBridgeId = bridge.id;
      outcome = 'success';
      GazerLog.info('waddles.bridgeCreate', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'platform': platform.wireName,
        'bridgeId': bridge.id,
        'outcome': outcome,
      });
      return bridge;
    } on WaddlesAuthException catch (authError) {
      outcome = authError.kind.name;
      GazerLog.warn('waddles.bridgeCreate', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'platform': platform.wireName,
        'outcome': outcome,
      });
      rethrow;
    } on WaddlesApiException catch (apiError) {
      outcome = apiError.kind.name;
      GazerLog.warn('waddles.bridgeCreate', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'platform': platform.wireName,
        'outcome': outcome,
        if (apiError.statusCode != null) 'statusCode': apiError.statusCode,
      });
      rethrow;
    } catch (error) {
      final WaddlesApiException classified = _classifyTransportError(
        'Create streaming bridge',
        error,
      );
      outcome = classified.kind.name;
      GazerLog.error('waddles.bridgeCreate', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'platform': platform.wireName,
        'outcome': outcome,
        'errorType': error.runtimeType.toString(),
      });
      throw classified;
    } finally {
      stopwatch.stop();
      span.setAttribute('platform', platform.wireName);
      if (createdBridgeId != null) {
        span.setAttribute('bridgeId', createdBridgeId);
      }
      span.setAttribute('outcome', outcome);
      span.end();
      GazerTelemetry.counter('gazer.waddles.bridge_create', <String, Object?>{
        'platform': platform.wireName,
        'outcome': outcome,
      });
      GazerTelemetry.histogram(
        'gazer.waddles.bridge_create_latency_ms',
        stopwatch.elapsedMilliseconds.toDouble(),
      );
    }
  }

  /// Removes an outbound streaming bridge [bridgeId] from [communityId] via
  /// `DELETE /api/v1/admin/{communityId}/streams/destinations/{bridgeId}`.
  Future<void> deleteStreamingBridge({
    required WaddlesSession session,
    required String communityId,
    required String bridgeId,
  }) async {
    final Uri baseUri = normalizeServerUrl(session.serverUrl);
    final Stopwatch stopwatch = Stopwatch()..start();
    final Span span = GazerTelemetry.startSpan('gazer.waddles.bridge_delete');
    String outcome = 'error';
    String safeCommunityId = '';
    String safeBridgeId = '';

    try {
      safeCommunityId = _validatePathId(communityId, 'community ID');
      safeBridgeId = _validatePathId(bridgeId, 'bridge ID');

      final http.Response response = await _client
          .delete(
            _endpoint(
              baseUri,
              '/api/v1/admin/$safeCommunityId/streams/destinations/$safeBridgeId',
            ),
            headers: _authHeaders(session.token),
          )
          .timeout(_timeout);

      if (response.statusCode == 401) {
        throw const WaddlesAuthException(
          WaddlesAuthErrorKind.sessionExpired,
          'Waddles session expired',
        );
      }
      if (response.statusCode != 200 && response.statusCode != 204) {
        throw WaddlesApiException(
          'Delete streaming bridge failed',
          kind: WaddlesApiErrorKind.fromStatusCode(response.statusCode),
          statusCode: response.statusCode,
        );
      }

      outcome = 'success';
      GazerLog.info('waddles.bridgeDelete', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'bridgeId': safeBridgeId,
        'outcome': outcome,
      });
    } on WaddlesAuthException catch (authError) {
      outcome = authError.kind.name;
      GazerLog.warn('waddles.bridgeDelete', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'bridgeId': safeBridgeId,
        'outcome': outcome,
      });
      rethrow;
    } on WaddlesApiException catch (apiError) {
      outcome = apiError.kind.name;
      GazerLog.warn('waddles.bridgeDelete', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'bridgeId': safeBridgeId,
        'outcome': outcome,
        if (apiError.statusCode != null) 'statusCode': apiError.statusCode,
      });
      rethrow;
    } catch (error) {
      final WaddlesApiException classified = _classifyTransportError(
        'Delete streaming bridge',
        error,
      );
      outcome = classified.kind.name;
      GazerLog.error('waddles.bridgeDelete', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'bridgeId': safeBridgeId,
        'outcome': outcome,
        'errorType': error.runtimeType.toString(),
      });
      throw classified;
    } finally {
      stopwatch.stop();
      span.setAttribute('outcome', outcome);
      span.end();
      GazerTelemetry.counter('gazer.waddles.bridge_delete', <String, Object?>{
        'outcome': outcome,
      });
      GazerTelemetry.histogram(
        'gazer.waddles.bridge_delete_latency_ms',
        stopwatch.elapsedMilliseconds.toDouble(),
      );
    }
  }

  /// Updates or triggers force-cut state for [bridgeId] in [communityId] via
  /// `PUT /api/v1/admin/{communityId}/streams/destinations/{bridgeId}/force-cut`.
  Future<StreamingBridge> setStreamingBridgeForceCut({
    required WaddlesSession session,
    required String communityId,
    required String bridgeId,
    bool? forceCut,
  }) async {
    final Uri baseUri = normalizeServerUrl(session.serverUrl);
    final Stopwatch stopwatch = Stopwatch()..start();
    final Span span = GazerTelemetry.startSpan(
      'gazer.waddles.bridge_force_cut',
    );
    String outcome = 'error';
    String safeCommunityId = '';
    String safeBridgeId = '';

    try {
      safeCommunityId = _validatePathId(communityId, 'community ID');
      safeBridgeId = _validatePathId(bridgeId, 'bridge ID');

      final http.Response response = await _client
          .put(
            _endpoint(
              baseUri,
              '/api/v1/admin/$safeCommunityId/streams/destinations/$safeBridgeId/force-cut',
            ),
            headers: _authHeaders(session.token),
            body: jsonEncode(<String, Object?>{'force_cut': ?forceCut}),
          )
          .timeout(_timeout);

      final StreamingBridge bridge = _decodeBridgeMutationResponse(
        response,
        failureMessage: 'Update streaming bridge force-cut failed',
        fallbackForceCut: forceCut ?? false,
      );
      outcome = 'success';
      GazerLog.info('waddles.bridgeForceCut', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'bridgeId': safeBridgeId,
        'platform': bridge.platform.wireName,
        'outcome': outcome,
      });
      return bridge;
    } on WaddlesAuthException catch (authError) {
      outcome = authError.kind.name;
      GazerLog.warn('waddles.bridgeForceCut', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'bridgeId': safeBridgeId,
        'outcome': outcome,
      });
      rethrow;
    } on WaddlesApiException catch (apiError) {
      outcome = apiError.kind.name;
      GazerLog.warn('waddles.bridgeForceCut', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'bridgeId': safeBridgeId,
        'outcome': outcome,
        if (apiError.statusCode != null) 'statusCode': apiError.statusCode,
      });
      rethrow;
    } catch (error) {
      final WaddlesApiException classified = _classifyTransportError(
        'Update streaming bridge force-cut',
        error,
      );
      outcome = classified.kind.name;
      GazerLog.error('waddles.bridgeForceCut', <String, Object?>{
        'host': baseUri.host,
        'communityId': safeCommunityId,
        'bridgeId': safeBridgeId,
        'outcome': outcome,
        'errorType': error.runtimeType.toString(),
      });
      throw classified;
    } finally {
      stopwatch.stop();
      span.setAttribute('outcome', outcome);
      span.end();
      GazerTelemetry.counter(
        'gazer.waddles.bridge_force_cut',
        <String, Object?>{'outcome': outcome},
      );
      GazerTelemetry.histogram(
        'gazer.waddles.bridge_force_cut_latency_ms',
        stopwatch.elapsedMilliseconds.toDouble(),
      );
    }
  }

  /// Tries `GET /api/v1/user/streaming/endpoints` (accepting both snake_case
  /// and camelCase fields). Returns `null` on `404`/`405` so the caller falls
  /// back to the multi-call v1 routes; throws [WaddlesAuthException] on `401`
  /// or [WaddlesApiException] on unexpected status/payload.
  Future<List<WaddlesDestination>?> _tryUnifiedEndpoints({
    required Uri baseUri,
    required Map<String, String> authHeaders,
  }) async {
    final http.Response resp = await _client
        .get(
          _endpoint(baseUri, '/api/v1/user/streaming/endpoints'),
          headers: authHeaders,
        )
        .timeout(_timeout);

    if (resp.statusCode == 404 || resp.statusCode == 405) {
      return null;
    }
    if (resp.statusCode == 401) {
      throw const WaddlesAuthException(
        WaddlesAuthErrorKind.sessionExpired,
        'Waddles session expired',
      );
    }
    if (resp.statusCode != 200) {
      throw WaddlesApiException(
        'Failed to load Waddles streaming endpoints',
        kind: WaddlesApiErrorKind.fromStatusCode(resp.statusCode),
        statusCode: resp.statusCode,
      );
    }

    final Map<String, dynamic>? body = _decodeObject(resp.body);
    final Object? rawEndpoints = body?['endpoints'];
    if (rawEndpoints is! List) {
      throw const WaddlesApiException(
        'Malformed Waddles streaming endpoints payload',
        kind: WaddlesApiErrorKind.unexpectedResponse,
        statusCode: 200,
      );
    }

    final List<WaddlesDestination> out = <WaddlesDestination>[];
    for (int i = 0; i < rawEndpoints.length; i++) {
      final dynamic item = rawEndpoints[i];
      if (item is! Map) continue;
      final Map<String, dynamic> ep = Map<String, dynamic>.from(item);
      final String url = (ep['url'] as String? ?? '').trim();
      if (url.isEmpty) continue;
      final StreamingProtocol? protocol =
          StreamingProtocol.fromWireName(ep['protocol'] as String?) ??
          inferProtocolFromUrl(url);
      if (protocol == null) continue;

      final String communityId =
          (ep['community_id'] ?? ep['communityId'])?.toString().trim() ?? '';
      final String communityName = _nonEmptyOr(
        (ep['community_name'] ?? ep['communityName']) as String?,
        communityId,
      );
      final String id = _nonEmptyOr(
        ep['id']?.toString(),
        'endpoint:$communityId:${protocol.wireName}:$i',
      );
      final String label = _nonEmptyOr(
        ep['label'] as String?,
        '$communityName (${protocol.displayLabel})',
      );
      final String direction = (ep['direction'] as String? ?? '')
          .trim()
          .toLowerCase();
      final WaddlesEndpointKind kind = _endpointKindFor(protocol, direction);
      final bool streamKeySet =
          (ep['stream_key_set'] ?? ep['streamKeySet']) == true;
      final String? fingerprint =
          (ep['stream_key_fingerprint'] ?? ep['streamKeyFingerprint'])
              as String?;
      final String? videoCodec =
          (ep['video_codec'] ?? ep['videoCodec']) as String?;
      final String? audioCodec =
          (ep['audio_codec'] ?? ep['audioCodec']) as String?;
      final bool enabled = ep['enabled'] != false;
      final Object? rawManage = ep['can_manage_key'] ?? ep['canManageKey'];
      final bool canManageKey = rawManage is bool
          ? rawManage
          : protocol.supportedForPublish;
      final Object? rawBridges =
          ep['forwarding_bridges'] ?? ep['forwardingBridges'];
      final List<StreamingBridge> forwardingBridges = rawBridges is List
          ? _parseStreamingBridgeList(rawBridges)
          : const <StreamingBridge>[];
      final Object? rawPlatforms =
          ep['forwarding_platforms'] ?? ep['forwardingPlatforms'];
      final List<String> forwardingPlatforms = rawPlatforms is List
          ? rawPlatforms
                .map((dynamic p) => p.toString().trim().toLowerCase())
                .where((String p) => p.isNotEmpty)
                .toSet()
                .toList()
          : _platformsFromBridges(forwardingBridges);
      if (forwardingPlatforms.length > 1) {
        forwardingPlatforms.sort();
      }

      out.add(
        WaddlesDestination(
          id: id,
          communityId: communityId,
          communityName: communityName,
          label: label,
          protocol: protocol,
          url: url,
          kind: kind,
          streamKeySet: streamKeySet,
          streamKeyFingerprint: fingerprint,
          videoCodec: videoCodec,
          audioCodec: audioCodec,
          enabled: enabled,
          canManageKey: canManageKey,
          forwardingPlatforms: forwardingPlatforms,
          forwardingBridges: forwardingBridges,
        ),
      );
    }
    return out;
  }

  static WaddlesEndpointKind _endpointKindFor(
    StreamingProtocol protocol,
    String direction,
  ) {
    if (protocol == StreamingProtocol.whep ||
        direction == 'playback' ||
        direction == 'subscribe') {
      return WaddlesEndpointKind.callRoomWhep;
    }
    if (protocol == StreamingProtocol.whip) {
      return WaddlesEndpointKind.callRoomWhip;
    }
    return WaddlesEndpointKind.broadcastIngest;
  }

  Future<List<WaddlesDestination>> _fetchCommunityBroadcast({
    required Uri baseUri,
    required Map<String, String> authHeaders,
    required String communityId,
    required String communityName,
  }) async {
    final http.Response streamsResp = await _client
        .get(
          _endpoint(baseUri, '/api/v1/admin/$communityId/streams'),
          headers: authHeaders,
        )
        .timeout(_timeout);

    if (streamsResp.statusCode == 401) {
      throw const WaddlesAuthException(
        WaddlesAuthErrorKind.sessionExpired,
        'Waddles session expired',
      );
    }
    if (streamsResp.statusCode == 402 ||
        streamsResp.statusCode == 403 ||
        streamsResp.statusCode == 404 ||
        streamsResp.statusCode != 200) {
      return const <WaddlesDestination>[];
    }

    final Map<String, dynamic>? body = _decodeObject(streamsResp.body);
    final Object? rawConfig = body?['config'];
    if (rawConfig is! Map) {
      return <WaddlesDestination>[
        WaddlesDestination(
          id: 'ingest:$communityId',
          communityId: communityId,
          communityName: communityName,
          label: '$communityName Broadcast',
          protocol: StreamingProtocol.rtmp,
          url: '',
          kind: WaddlesEndpointKind.broadcastIngest,
          streamKeySet: false,
          enabled: false,
          canManageKey: true,
          configExists: false,
        ),
      ];
    }
    final Map<String, dynamic> config = Map<String, dynamic>.from(rawConfig);

    final List<StreamingBridge> forwardingBridges =
        await _fetchForwardingBridges(
          baseUri: baseUri,
          authHeaders: authHeaders,
          communityId: communityId,
        );
    final List<String> forwardingPlatforms = _platformsFromBridges(
      forwardingBridges,
    );

    final bool enabled = config['enabled'] != false;
    final bool streamKeySet = config['stream_key_set'] == true;
    final String? fingerprint = config['stream_key_fingerprint'] as String?;
    final String? videoCodec = config['video_codec'] as String?;
    final String? audioCodec = config['audio_codec'] as String?;

    final List<WaddlesDestination> out = <WaddlesDestination>[];
    final Set<(StreamingProtocol, String)> seen =
        <(StreamingProtocol, String)>{};

    // Forward-compatible parsing of optional `config.endpoints[]` list
    // (`{protocol, url, label}`).
    final Object? rawEndpoints = config['endpoints'];
    if (rawEndpoints is List) {
      for (int i = 0; i < rawEndpoints.length; i++) {
        final dynamic item = rawEndpoints[i];
        if (item is! Map) continue;
        final Map<String, dynamic> ep = Map<String, dynamic>.from(item);
        final String url = (ep['url'] as String? ?? '').trim();
        if (url.isEmpty) continue;
        final StreamingProtocol? protocol =
            StreamingProtocol.fromWireName(ep['protocol'] as String?) ??
            inferProtocolFromUrl(url);
        if (protocol == null) continue;
        if (!seen.add((protocol, url))) continue;
        final String label = _nonEmptyOr(
          ep['label'] as String?,
          '$communityName (${protocol.displayLabel})',
        );
        out.add(
          WaddlesDestination(
            id: 'endpoint:$communityId:${protocol.wireName}:$i',
            communityId: communityId,
            communityName: communityName,
            label: label,
            protocol: protocol,
            url: url,
            kind: WaddlesEndpointKind.broadcastIngest,
            streamKeySet: streamKeySet,
            streamKeyFingerprint: fingerprint,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            enabled: enabled,
            canManageKey: protocol.supportedForPublish,
            forwardingPlatforms: forwardingPlatforms,
            forwardingBridges: forwardingBridges,
          ),
        );
      }
    }

    final String ingestUrl = (config['ingest_url'] as String? ?? '').trim();
    if (ingestUrl.isNotEmpty) {
      final StreamingProtocol protocol =
          inferProtocolFromUrl(ingestUrl) ?? StreamingProtocol.rtmp;
      if (seen.add((protocol, ingestUrl))) {
        out.add(
          WaddlesDestination(
            id: 'ingest:$communityId',
            communityId: communityId,
            communityName: communityName,
            label: '$communityName Broadcast',
            protocol: protocol,
            url: ingestUrl,
            kind: WaddlesEndpointKind.broadcastIngest,
            streamKeySet: streamKeySet,
            streamKeyFingerprint: fingerprint,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            enabled: enabled,
            canManageKey: true,
            forwardingPlatforms: forwardingPlatforms,
            forwardingBridges: forwardingBridges,
          ),
        );
      }
    }

    return out;
  }

  Future<List<StreamingBridge>> _fetchForwardingBridges({
    required Uri baseUri,
    required Map<String, String> authHeaders,
    required String communityId,
  }) async {
    try {
      final http.Response resp = await _client
          .get(
            _endpoint(
              baseUri,
              '/api/v1/admin/$communityId/streams/destinations',
            ),
            headers: authHeaders,
          )
          .timeout(_timeout);
      if (resp.statusCode != 200) return const <StreamingBridge>[];
      final Map<String, dynamic>? body = _decodeObject(resp.body);
      final Object? rawList = body?['destinations'];
      if (rawList is! List) return const <StreamingBridge>[];
      return _parseStreamingBridgeList(rawList);
    } catch (_) {
      return const <StreamingBridge>[];
    }
  }

  Future<List<WaddlesDestination>> _fetchCommunityVoiceRooms({
    required Uri baseUri,
    required Map<String, String> authHeaders,
    required String communityId,
    required String communityName,
  }) async {
    final http.Response resp = await _client
        .get(
          _endpoint(
            baseUri,
            '/api/v1/community/$communityId/interact/voice/rooms',
          ),
          headers: authHeaders,
        )
        .timeout(_timeout);

    if (resp.statusCode == 401) {
      throw const WaddlesAuthException(
        WaddlesAuthErrorKind.sessionExpired,
        'Waddles session expired',
      );
    }
    if (resp.statusCode != 200) {
      return const <WaddlesDestination>[];
    }

    final Map<String, dynamic>? body = _decodeObject(resp.body);
    final Object? rawRooms = body?['rooms'];
    if (rawRooms is! List) return const <WaddlesDestination>[];

    final List<WaddlesDestination> out = <WaddlesDestination>[];
    for (final dynamic item in rawRooms) {
      if (item is! Map) continue;
      final Map<String, dynamic> room = Map<String, dynamic>.from(item);
      final String roomId =
          (room['room_id'] ?? room['roomId'] ?? room['id'])
              ?.toString()
              .trim() ??
          '';
      if (roomId.isEmpty) continue;
      final String roomLabel = _nonEmptyOr(
        room['label'] as String?,
        _nonEmptyOr(room['name'] as String?, roomId),
      );
      final String whipUrl = _nonEmptyOr(
        (room['whip_url'] ?? room['whipUrl']) as String?,
        '${baseUri.toString()}/rtc/rooms/$roomId/whip',
      );
      final String whepUrl = _nonEmptyOr(
        (room['whep_url'] ?? room['whepUrl']) as String?,
        '${baseUri.toString()}/rtc/rooms/$roomId/whep',
      );

      out.add(
        WaddlesDestination(
          id: 'whip:$communityId:$roomId',
          communityId: communityId,
          communityName: communityName,
          label: roomLabel,
          protocol: StreamingProtocol.whip,
          url: whipUrl,
          kind: WaddlesEndpointKind.callRoomWhip,
          streamKeySet: false,
          enabled: true,
          canManageKey: false,
        ),
      );
      out.add(
        WaddlesDestination(
          id: 'whep:$communityId:$roomId',
          communityId: communityId,
          communityName: communityName,
          label: roomLabel,
          protocol: StreamingProtocol.whep,
          url: whepUrl,
          kind: WaddlesEndpointKind.callRoomWhep,
          streamKeySet: false,
          enabled: true,
          canManageKey: false,
        ),
      );
    }
    return out;
  }

  static StreamingBridge _decodeBridgeMutationResponse(
    http.Response response, {
    required String failureMessage,
    BridgePlatform? fallbackPlatform,
    String? fallbackRtmpUrl,
    BridgeResolution fallbackMaxResolution = BridgeResolution.p1080,
    bool fallbackForceCut = false,
  }) {
    if (response.statusCode == 401) {
      throw const WaddlesAuthException(
        WaddlesAuthErrorKind.sessionExpired,
        'Waddles session expired',
      );
    }
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw WaddlesApiException(
        failureMessage,
        kind: WaddlesApiErrorKind.fromStatusCode(response.statusCode),
        statusCode: response.statusCode,
      );
    }
    final Map<String, dynamic>? body = _decodeObject(response.body);
    final Object? rawDest = body?['destination'];
    if (rawDest is! Map) {
      throw WaddlesApiException(
        'Malformed streaming bridge response',
        kind: WaddlesApiErrorKind.unexpectedResponse,
        statusCode: response.statusCode,
      );
    }
    final StreamingBridge? parsed = _parseStreamingBridge(
      Map<String, dynamic>.from(rawDest),
      fallbackPlatform: fallbackPlatform,
      fallbackRtmpUrl: fallbackRtmpUrl,
      fallbackMaxResolution: fallbackMaxResolution,
      fallbackForceCut: fallbackForceCut,
    );
    if (parsed == null) {
      throw WaddlesApiException(
        'Malformed streaming bridge payload',
        kind: WaddlesApiErrorKind.unexpectedResponse,
        statusCode: response.statusCode,
      );
    }
    return parsed;
  }

  static List<StreamingBridge> _parseStreamingBridgeList(
    List<dynamic> rawList,
  ) {
    final List<StreamingBridge> out = <StreamingBridge>[];
    for (final dynamic item in rawList) {
      if (item is! Map) continue;
      final StreamingBridge? parsed = _parseStreamingBridge(
        Map<String, dynamic>.from(item),
      );
      if (parsed != null) {
        out.add(parsed);
      }
    }
    return out;
  }

  static StreamingBridge? _parseStreamingBridge(
    Map<String, dynamic> raw, {
    BridgePlatform? fallbackPlatform,
    String? fallbackRtmpUrl,
    BridgeResolution fallbackMaxResolution = BridgeResolution.p1080,
    bool fallbackForceCut = false,
  }) {
    final String id =
        (raw['id'] ?? raw['bridge_id'] ?? raw['bridgeId'])?.toString().trim() ??
        '';
    if (id.isEmpty) return null;

    final BridgePlatform platform =
        BridgePlatform.fromWireName(raw['platform']?.toString()) ??
        fallbackPlatform ??
        BridgePlatform.custom;
    final String rawUrl =
        ((raw['rtmp_url'] ?? raw['rtmpUrl'] ?? raw['url']) as String? ??
                fallbackRtmpUrl ??
                '')
            .trim();
    final String redactedUrl = rawUrl.isEmpty
        ? ''
        : StreamingBridge.redactRtmpUrl(rawUrl);
    final BridgeResolution maxResolution =
        BridgeResolution.fromWireName(
          (raw['max_resolution'] ?? raw['maxResolution'])?.toString(),
        ) ??
        fallbackMaxResolution;
    final String videoCodec = _nonEmptyOr(
      (raw['video_codec'] ?? raw['videoCodec']) as String?,
      'h264',
    );
    final bool enabled = raw['enabled'] != false;
    final Object? rawForceCut = raw['force_cut'] ?? raw['forceCut'];
    final bool forceCut = rawForceCut is bool ? rawForceCut : fallbackForceCut;

    return StreamingBridge(
      id: id,
      platform: platform,
      rtmpUrl: redactedUrl,
      maxResolution: maxResolution,
      videoCodec: videoCodec,
      enabled: enabled,
      forceCut: forceCut,
    );
  }

  static List<String> _platformsFromBridges(List<StreamingBridge> bridges) {
    final Set<String> platforms = <String>{};
    for (final StreamingBridge bridge in bridges) {
      if (bridge.enabled) {
        platforms.add(bridge.platform.wireName);
      }
    }
    final List<String> sorted = platforms.toList()..sort();
    return sorted;
  }

  static String _validateRtmpBridgeUrl(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 1024 ||
        RegExp(r'\s').hasMatch(trimmed)) {
      throw const WaddlesApiException(
        'Invalid RTMP URL for streaming bridge',
        kind: WaddlesApiErrorKind.unexpectedResponse,
      );
    }
    final Uri? parsed = Uri.tryParse(trimmed);
    if (parsed == null ||
        parsed.host.isEmpty ||
        parsed.hasFragment ||
        (parsed.hasPort && (parsed.port < 1 || parsed.port > 65535))) {
      throw const WaddlesApiException(
        'Invalid RTMP URL for streaming bridge',
        kind: WaddlesApiErrorKind.unexpectedResponse,
      );
    }
    final String scheme = parsed.scheme.toLowerCase();
    final String host = parsed.host.toLowerCase();
    if ((scheme != 'rtmp' && scheme != 'rtmps') ||
        host.startsWith('.') ||
        host.endsWith('.') ||
        host.contains('..')) {
      throw const WaddlesApiException(
        'Streaming bridge URL must use rtmp:// or rtmps://',
        kind: WaddlesApiErrorKind.unexpectedResponse,
      );
    }
    return trimmed;
  }

  static String _validatePathId(String raw, String label) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.contains('/') ||
        trimmed.contains(r'\') ||
        trimmed.contains('?') ||
        trimmed.contains('#') ||
        trimmed.contains('..') ||
        RegExp(r'\s').hasMatch(trimmed)) {
      throw WaddlesApiException(
        'Invalid $label',
        kind: WaddlesApiErrorKind.unexpectedResponse,
      );
    }
    return trimmed;
  }

  static WaddlesApiException _classifyTransportError(
    String operation,
    Object error,
  ) {
    if (error is TimeoutException) {
      return WaddlesApiException(
        '$operation timed out',
        kind: WaddlesApiErrorKind.timeout,
      );
    }
    if (error is HandshakeException || error is TlsException) {
      return WaddlesApiException(
        '$operation TLS handshake failed',
        kind: WaddlesApiErrorKind.tlsError,
      );
    }
    if (error is SocketException || error is http.ClientException) {
      return WaddlesApiException(
        '$operation network unreachable',
        kind: WaddlesApiErrorKind.networkUnreachable,
      );
    }
    return WaddlesApiException(
      '$operation failed: ${error.runtimeType}',
      kind: WaddlesApiErrorKind.unexpectedResponse,
    );
  }

  static Uri _endpoint(Uri baseUri, String apiPath) {
    final String prefix = baseUri.path;
    return baseUri.replace(path: '$prefix$apiPath');
  }

  static Map<String, String> _authHeaders(String token) => <String, String>{
    ..._jsonHeaders,
    'authorization': 'Bearer $token',
  };

  static Map<String, dynamic>? _decodeObject(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static String _nonEmptyOr(String? candidate, String fallback) {
    final String trimmed = candidate?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed : fallback;
  }
}
