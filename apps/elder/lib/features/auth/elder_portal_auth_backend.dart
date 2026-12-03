import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';

import 'altcha_solver.dart';

/// Outcome of `POST /api/v1/portal-auth/login` before or after automatic
/// ALTCHA proof-of-work resolution.
sealed class PortalLoginOutcome {
  /// Creates a portal login outcome.
  const PortalLoginOutcome();
}

/// Portal login succeeded and returned a full authenticated [session].
class PortalLoginAuthenticated extends PortalLoginOutcome {
  /// Creates an authenticated login outcome carrying [session].
  const PortalLoginAuthenticated(this.session);

  /// The issued access/refresh session and decoded JWT claims.
  final Session session;
}

/// Portal login requires a second-factor TOTP challenge verification step via
/// `POST /api/v1/portal-auth/mfa/verify`.
class PortalMfaChallengeRequired extends PortalLoginOutcome {
  /// Creates a pending MFA challenge outcome with [mfaChallenge] and TTL
  /// [expiresIn] seconds.
  const PortalMfaChallengeRequired({
    required this.mfaChallenge,
    required this.expiresIn,
  });

  /// Server-issued challenge identifier bound to the client `User-Agent`.
  final String mfaChallenge;

  /// Challenge validity window in seconds.
  final int expiresIn;
}

/// Portal login is blocked because the user must enroll MFA on the web portal
/// before signing in on mobile.
class PortalMfaEnrollmentRequired extends PortalLoginOutcome {
  /// Creates an enrollment-required outcome with guidance [message].
  const PortalMfaEnrollmentRequired(this.message);

  /// Human-readable instructions explaining web-portal MFA enrollment.
  final String message;
}

/// [AuthFailure] specialization carrying an Elder portal machine-readable
/// [errorCode] (such as `INVALID_CREDENTIALS`, `INVALID_MFA_CODE`,
/// `MFA_LOCKED`, or `MFA_ENROLLMENT_REQUIRED`).
class PortalAuthFailure extends AuthFailure {
  /// Creates a portal auth failure with HTTP [statusCode], user-facing
  /// [message], and optional server [errorCode].
  const PortalAuthFailure(super.statusCode, super.message, {this.errorCode});

  /// Machine-readable portal error code returned by Elder, if any.
  final String? errorCode;
}

/// Function signature for solving an [AltchaChallenge] into a CAPTCHA token.
typedef AltchaSolver = Future<String> Function(AltchaChallenge challenge);

/// Elder portal authentication backend implementing [AuthBackend] against
/// `/api/v1/portal-auth/*` and `/api/v1/auth/captcha-challenge`.
///
/// Sends a fixed [userAgent] header on every request so `mfa_challenge` tokens
/// remain bound to the same client identity across login and MFA verification.
class ElderPortalAuthBackend implements AuthBackend {
  /// Creates an [ElderPortalAuthBackend] targeting [apiBaseUrl].
  ///
  /// Optional [client], [clock], [captchaSolver], [timeout], and [logger]
  /// allow deterministic testing without altering production defaults.
  ElderPortalAuthBackend({
    required this._apiBaseUrl,
    http.Client? client,
    Clock? clock,
    AltchaSolver? captchaSolver,
    this._timeout = const Duration(seconds: 15),
    this._logger,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _clock = clock ?? const SystemClock(),
       _captchaSolver = captchaSolver ?? solveAltchaChallenge;

  /// Consistent User-Agent sent on every auth request (`mfa_challenge` binding).
  static const String userAgent = 'ElderMobile/0.1.0 (Android)';

  /// Relative path for portal password/MFA login.
  static const String loginPath = '/api/v1/portal-auth/login';

  /// Relative path for portal TOTP verification.
  static const String mfaVerifyPath = '/api/v1/portal-auth/mfa/verify';

  /// Relative path for refresh-token rotation.
  static const String refreshPath = '/api/v1/portal-auth/refresh';

  /// Relative path for session revocation.
  static const String logoutPath = '/api/v1/portal-auth/logout';

  /// Relative path for current authenticated user profile.
  static const String mePath = '/api/v1/portal-auth/me';

  /// Relative path for ALTCHA CAPTCHA challenges.
  static const String captchaChallengePath = '/api/v1/auth/captcha-challenge';

  static const String _defaultEnrollmentMessage =
      'MFA enrollment is required before signing in on mobile. '
      'Please sign in to the Elder web portal to configure your '
      'authenticator app.';

  Uri _apiBaseUrl;
  final http.Client _client;
  final bool _ownsClient;
  final Clock _clock;
  final AltchaSolver _captchaSolver;
  final Duration _timeout;
  final PenguinLogger? _logger;

  /// Current API base URL used to resolve all portal-auth endpoints.
  Uri get apiBaseUrl => _apiBaseUrl;

  /// Updates the base URL (for example when switching servers on the login
  /// screen) for all subsequent requests.
  void setBaseUrl(Uri url) {
    _apiBaseUrl = url;
  }

  /// Releases the underlying HTTP client when created internally by this
  /// backend.
  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  /// Resolves [path] against [apiBaseUrl], preserving any path prefix configured
  /// on [apiBaseUrl] and normalizing boundary slashes.
  Uri resolveEndpoint(String path) {
    final basePath = _apiBaseUrl.path.replaceFirst(RegExp(r'/+$'), '');
    final relativePath = path.replaceFirst(RegExp(r'^/+'), '');
    final joinedPath = relativePath.isEmpty
        ? (basePath.isEmpty ? '/' : basePath)
        : '$basePath/$relativePath';
    return _apiBaseUrl.replace(path: joinedPath);
  }

  /// Starts portal login with [email], [password], optional [tenant] slug,
  /// optional [mfaCode], and optional [captchaToken].
  ///
  /// When the server responds with HTTP `400` and `CAPTCHA_REQUIRED` or
  /// `CAPTCHA_INVALID`, fetches `/api/v1/auth/captcha-challenge`, solves the
  /// ALTCHA PoW challenge, and retries `/login` once automatically.
  Future<Result<PortalLoginOutcome>> startLogin({
    required String email,
    required String password,
    String? tenant,
    String? mfaCode,
    String? captchaToken,
    void Function()? onSolvingCaptcha,
  }) async {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty) {
      return const Result.err(ValidationFailure('email', 'Email is required'));
    }
    if (password.isEmpty) {
      return const Result.err(
        ValidationFailure('password', 'Password is required'),
      );
    }

    return _performLogin(
      email: trimmedEmail,
      password: password,
      tenant: tenant,
      mfaCode: mfaCode,
      captchaToken: captchaToken,
      allowCaptchaRetry: true,
      onSolvingCaptcha: onSolvingCaptcha,
    );
  }

  /// Completes step-2 TOTP authentication against `/api/v1/portal-auth/mfa/verify`
  /// using the identical [userAgent] header bound to [mfaChallenge].
  Future<Result<Session>> verifyMfaChallenge({
    required String mfaChallenge,
    required String totpCode,
  }) async {
    final trimmedChallenge = mfaChallenge.trim();
    final trimmedCode = totpCode.trim();
    if (trimmedChallenge.isEmpty) {
      return const Result.err(
        ValidationFailure('mfaChallenge', 'MFA challenge token is required'),
      );
    }
    if (trimmedCode.isEmpty) {
      return const Result.err(
        ValidationFailure('totpCode', 'Verification code is required'),
      );
    }

    try {
      final response = await _postJson(
        resolveEndpoint(mfaVerifyPath),
        <String, Object?>{
          'mfa_challenge': trimmedChallenge,
          'totp_code': trimmedCode,
        },
      );

      final json = _decodeJsonMap(response.body);
      if (response.statusCode != 200) {
        return Result.err(
          _mapErrorResponse(
            response.statusCode,
            json,
            headers: response.headers,
          ),
        );
      }
      if (json == null) {
        return const Result.err(
          AuthFailure(200, 'Malformed MFA verification response from server'),
        );
      }
      if (json['success'] == false) {
        return Result.err(_mapErrorResponse(200, json));
      }
      return _sessionFromJson(json, statusCode: 200);
    } on ValidationFailure catch (failure) {
      return Result.err(failure);
    } catch (error, stackTrace) {
      return Result.err(_mapException(error, stackTrace));
    }
  }

  @override
  Future<Result<Session>> login(LoginRequest request) async {
    switch (request) {
      case FromLoginResponse(:final response):
        if (!response.success ||
            response.token == null ||
            response.token!.isEmpty) {
          return Result.err(
            PortalAuthFailure(
              null,
              response.error ?? 'Login failed',
              errorCode: response.errorCode,
            ),
          );
        }
        return _sessionFromTokenPair(
          accessToken: response.token!,
          refreshToken: response.refreshToken,
        );
      case Password(:final email, :final password, :final mfaCode):
        final outcomeResult = await startLogin(
          email: email,
          password: password,
          mfaCode: mfaCode,
        );
        return switch (outcomeResult) {
          Ok(:final value) => switch (value) {
            PortalLoginAuthenticated(:final session) => Result.ok(session),
            PortalMfaChallengeRequired() => const Result.err(
              PortalAuthFailure(
                null,
                'Interactive MFA verification is required to complete login',
                errorCode: 'MFA_REQUIRED',
              ),
            ),
            PortalMfaEnrollmentRequired(:final message) => Result.err(
              PortalAuthFailure(
                403,
                message,
                errorCode: 'MFA_ENROLLMENT_REQUIRED',
              ),
            ),
          },
          Err(:final failure) => Result.err(failure),
        };
      case Interactive():
        return const Result.err(
          AuthFailure(
            null,
            'Interactive OIDC browser login is not supported by '
            'ElderPortalAuthBackend',
          ),
        );
    }
  }

  @override
  Future<Result<Session>> refresh(Session session) async {
    final refreshToken = session.refreshToken;
    if (refreshToken == null || refreshToken.isEmpty) {
      return const Result.err(AuthFailure(null, 'No refresh token available'));
    }

    try {
      final response = await _postJson(
        resolveEndpoint(refreshPath),
        <String, Object?>{'refresh_token': refreshToken},
      );

      final json = _decodeJsonMap(response.body);
      if (response.statusCode != 200) {
        return Result.err(
          _mapErrorResponse(
            response.statusCode,
            json,
            headers: response.headers,
          ),
        );
      }
      if (json == null) {
        return const Result.err(
          AuthFailure(200, 'Malformed token refresh response from server'),
        );
      }
      return _sessionFromJson(
        json,
        statusCode: 200,
        fallbackRefreshToken: refreshToken,
      );
    } catch (error, stackTrace) {
      return Result.err(_mapException(error, stackTrace));
    }
  }

  @override
  Future<Result<void>> logout(Session session) async {
    try {
      final response = await _client
          .post(
            resolveEndpoint(logoutPath),
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'User-Agent': userAgent,
              'Authorization': 'Bearer ${session.accessToken}',
            },
          )
          .timeout(_timeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        _logger?.warn(
          'Elder portal logout returned non-2xx status',
          attributes: <String, Object?>{'statusCode': response.statusCode},
        );
        return Result.err(
          ServerFailure(
            response.statusCode,
            'Logout failed with status ${response.statusCode}',
          ),
        );
      }
      return const Result.ok(null);
    } catch (error, stackTrace) {
      final failure = _mapException(error, stackTrace);
      _logger?.warn(
        'Elder portal logout failed best-effort request',
        attributes: <String, Object?>{'reason': failure.message},
      );
      return Result.err(failure);
    }
  }

  Future<Result<PortalLoginOutcome>> _performLogin({
    required String email,
    required String password,
    required String? tenant,
    required String? mfaCode,
    required String? captchaToken,
    required bool allowCaptchaRetry,
    required void Function()? onSolvingCaptcha,
  }) async {
    try {
      final payload = <String, Object?>{
        'email': email,
        'password': password,
        if (tenant != null && tenant.trim().isNotEmpty) 'tenant': tenant.trim(),
        if (mfaCode != null && mfaCode.trim().isNotEmpty)
          'mfaCode': mfaCode.trim(),
        if (captchaToken != null && captchaToken.isNotEmpty)
          'captchaToken': captchaToken,
      };

      final response = await _postJson(resolveEndpoint(loginPath), payload);
      final json = _decodeJsonMap(response.body);

      if (response.statusCode == 400 && allowCaptchaRetry) {
        final errorCode = _extractErrorCode(json);
        if (errorCode == 'CAPTCHA_REQUIRED' || errorCode == 'CAPTCHA_INVALID') {
          onSolvingCaptcha?.call();
          final solvedResult = await _fetchAndSolveAltcha();
          if (solvedResult case Err(:final failure)) {
            return Result.err(failure);
          }
          final solvedToken = solvedResult.valueOrNull!;
          return _performLogin(
            email: email,
            password: password,
            tenant: tenant,
            mfaCode: mfaCode,
            captchaToken: solvedToken,
            allowCaptchaRetry: false,
            onSolvingCaptcha: onSolvingCaptcha,
          );
        }
      }

      if (response.statusCode != 200) {
        return Result.err(
          _mapErrorResponse(
            response.statusCode,
            json,
            headers: response.headers,
          ),
        );
      }
      if (json == null) {
        return const Result.err(
          AuthFailure(200, 'Malformed login response from server'),
        );
      }

      if (json['mfaEnrollmentRequired'] == true ||
          json['mfa_enrollment_required'] == true) {
        final serverMessage = _firstNonEmptyString(json, <String>[
          'message',
          'error',
          'detail',
        ]);
        return Result.ok(
          PortalMfaEnrollmentRequired(
            serverMessage ?? _defaultEnrollmentMessage,
          ),
        );
      }

      if (json['mfaRequired'] == true || json['mfa_required'] == true) {
        final challenge = _firstNonEmptyString(json, <String>[
          'mfa_challenge',
          'mfaChallenge',
        ]);
        if (challenge == null) {
          return const Result.err(
            AuthFailure(
              200,
              'Server requested MFA without an mfa_challenge token',
            ),
          );
        }
        final expiresIn =
            _firstInt(json, <String>['expires_in', 'expiresIn']) ?? 300;
        return Result.ok(
          PortalMfaChallengeRequired(
            mfaChallenge: challenge,
            expiresIn: expiresIn,
          ),
        );
      }

      if (json['success'] == false) {
        return Result.err(_mapErrorResponse(200, json));
      }

      final sessionResult = _sessionFromJson(json, statusCode: 200);
      return sessionResult.map(PortalLoginAuthenticated.new);
    } on ValidationFailure catch (failure) {
      return Result.err(failure);
    } catch (error, stackTrace) {
      return Result.err(_mapException(error, stackTrace));
    }
  }

  Future<Result<String>> _fetchAndSolveAltcha() async {
    try {
      final response = await _client
          .get(
            resolveEndpoint(captchaChallengePath),
            headers: const <String, String>{
              'Accept': 'application/json',
              'User-Agent': userAgent,
            },
          )
          .timeout(_timeout);

      final json = _decodeJsonMap(response.body);
      if (response.statusCode != 200) {
        return Result.err(
          _mapErrorResponse(
            response.statusCode,
            json,
            headers: response.headers,
          ),
        );
      }
      if (json == null) {
        return const Result.err(
          ValidationFailure('challenge', 'Malformed ALTCHA challenge response'),
        );
      }
      final challenge = AltchaChallenge.fromJson(json);
      final solved = await _captchaSolver(challenge);
      return Result.ok(solved);
    } on ValidationFailure catch (failure) {
      return Result.err(failure);
    } catch (error, stackTrace) {
      return Result.err(_mapException(error, stackTrace));
    }
  }

  Future<http.Response> _postJson(Uri url, Map<String, Object?> body) {
    return _client
        .post(
          url,
          headers: const <String, String>{
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'User-Agent': userAgent,
          },
          body: jsonEncode(body),
        )
        .timeout(_timeout);
  }

  Result<Session> _sessionFromJson(
    Map<String, Object?> json, {
    required int statusCode,
    String? fallbackRefreshToken,
  }) {
    final accessToken = _firstNonEmptyString(json, <String>[
      'access_token',
      'token',
      'accessToken',
    ]);
    if (accessToken == null) {
      return Result.err(
        AuthFailure(
          statusCode,
          'Unexpected portal auth response: missing token',
        ),
      );
    }

    final refreshToken =
        _firstNonEmptyString(json, <String>['refresh_token', 'refreshToken']) ??
        fallbackRefreshToken;
    final expiresIn = _firstInt(json, <String>['expires_in', 'expiresIn']);

    return _sessionFromTokenPair(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresInSeconds: expiresIn,
    );
  }

  Result<Session> _sessionFromTokenPair({
    required String accessToken,
    String? refreshToken,
    int? expiresInSeconds,
  }) {
    try {
      final claims = JwtClaims.decode(accessToken);
      final expiresAt = expiresInSeconds != null
          ? _clock.now().add(Duration(seconds: expiresInSeconds))
          : (claims.exp ?? _clock.now().add(const Duration(hours: 1)));
      return Result.ok(
        Session(
          accessToken: accessToken,
          refreshToken: refreshToken,
          expiresAt: expiresAt,
          claims: claims,
        ),
      );
    } catch (error, stackTrace) {
      return Result.err(UnknownFailure(error, stackTrace));
    }
  }

  Failure _mapErrorResponse(
    int statusCode,
    Map<String, Object?>? json, {
    Map<String, String>? headers,
  }) {
    if (statusCode >= 300 && statusCode < 400) {
      final wwwAuth =
          _headerIgnoreCase(headers, 'www-authenticate')?.toLowerCase() ?? '';
      final location =
          _headerIgnoreCase(headers, 'location')?.toLowerCase() ?? '';
      if (wwwAuth.contains('cloudflare-access') ||
          location.contains('cloudflareaccess.com')) {
        return ServerFailure(
          statusCode,
          'Server is behind Cloudflare Access (HTTP $statusCode). '
          'Allowlist/bypass Access or connect via port-forward.',
        );
      }
      return ServerFailure(
        statusCode,
        'Unexpected redirect from Elder server (HTTP $statusCode).',
      );
    }

    final errorCode = _extractErrorCode(json);
    final serverMessage = json == null
        ? null
        : _firstNonEmptyString(json, <String>['error', 'message', 'detail']);
    final enrollmentFlag =
        json != null &&
        (json['mfaEnrollmentRequired'] == true ||
            json['mfa_enrollment_required'] == true);

    if (enrollmentFlag || errorCode == 'MFA_ENROLLMENT_REQUIRED') {
      return PortalAuthFailure(
        statusCode,
        serverMessage ?? _defaultEnrollmentMessage,
        errorCode: errorCode ?? 'MFA_ENROLLMENT_REQUIRED',
      );
    }

    final friendlyMessage = switch (errorCode) {
      'INVALID_CREDENTIALS' =>
        serverMessage ??
            'Invalid email or password. Please check your credentials and try again.',
      'INVALID_MFA_CODE' =>
        serverMessage ??
            'Invalid verification code. Enter the 6-digit code from your authenticator app.',
      'MFA_LOCKED' =>
        serverMessage ??
            'Too many failed MFA attempts. Your account is temporarily locked.',
      'MFA_CHALLENGE_EXPIRED' =>
        serverMessage ??
            'Your MFA verification challenge expired. Please sign in again.',
      'CAPTCHA_REQUIRED' || 'CAPTCHA_INVALID' =>
        serverMessage ?? 'Security verification failed. Please try again.',
      _ => serverMessage,
    };

    if (statusCode == 200 ||
        statusCode == 401 ||
        statusCode == 403 ||
        statusCode == 429 ||
        (statusCode < 500 && errorCode != null)) {
      return PortalAuthFailure(
        statusCode,
        friendlyMessage ?? 'Authentication failed (HTTP $statusCode)',
        errorCode: errorCode,
      );
    }

    return ServerFailure(
      statusCode,
      friendlyMessage ?? 'Elder auth server error (HTTP $statusCode)',
    );
  }

  Failure _mapException(Object error, StackTrace stackTrace) {
    if (error is TimeoutException) {
      return NetworkFailure('Authentication request timed out', cause: error);
    }
    if (error is SocketException) {
      return NetworkFailure(error.message, cause: error);
    }
    if (error is http.ClientException) {
      return NetworkFailure(error.message, cause: error);
    }
    return UnknownFailure(error, stackTrace);
  }
}

Map<String, Object?>? _decodeJsonMap(String body) {
  if (body.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map<Object?, Object?>) {
      return <String, Object?>{
        for (final entry in decoded.entries)
          if (entry.key is String) entry.key! as String: entry.value,
      };
    }
    return null;
  } catch (_) {
    return null;
  }
}

String? _extractErrorCode(Map<String, Object?>? json) {
  if (json == null) return null;
  return _firstNonEmptyString(json, <String>[
    'errorCode',
    'error_code',
    'code',
  ]);
}

String? _firstNonEmptyString(Map<String, Object?> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
  }
  return null;
}

String? _headerIgnoreCase(Map<String, String>? headers, String name) {
  if (headers == null || headers.isEmpty) return null;
  final target = name.toLowerCase();
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == target) {
      return entry.value;
    }
  }
  return null;
}

int? _firstInt(Map<String, Object?> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key];
    if (value is num && value.isFinite) {
      return value.toInt();
    }
  }
  return null;
}
