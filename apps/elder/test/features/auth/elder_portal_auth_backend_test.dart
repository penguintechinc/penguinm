import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:elder/features/auth/elder_portal_auth_backend.dart';
import 'package:flutter_libs/flutter_libs.dart' show LoginResponse;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_testing/penguin_testing.dart';

String _buildJwt({
  String sub = 'user-uuid-1',
  String tenant = 'tenant-uuid-1',
  DateTime? exp,
}) {
  const header = 'eyJhbGciOiJIUzI1NiJ9';
  final payloadMap = <String, Object?>{
    'sub': sub,
    'iss': 'https://elder.example.com',
    'aud': <String>['io.penguintech.elder'],
    'tenant': tenant,
    'scope': 'openid profile email elder.tickets:read',
    'teams': <String>['ops'],
    'roles': <String>['admin'],
    if (exp != null) 'exp': exp.millisecondsSinceEpoch ~/ 1000,
  };
  final payload = base64Url
      .encode(utf8.encode(jsonEncode(payloadMap)))
      .replaceAll('=', '');
  return '$header.$payload.sig';
}

class _CapturingLogger implements PenguinLogger {
  final List<(LogLevel, String, Map<String, Object?>)> records =
      <(LogLevel, String, Map<String, Object?>)>[];

  @override
  void debug(String message, {Map<String, Object?> attributes = const {}}) =>
      log(LogLevel.debug, message, attributes: attributes);

  @override
  void error(
    String message, {
    Map<String, Object?> attributes = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    LogLevel.error,
    message,
    attributes: attributes,
    error: error,
    stackTrace: stackTrace,
  );

  @override
  void info(String message, {Map<String, Object?> attributes = const {}}) =>
      log(LogLevel.info, message, attributes: attributes);

  @override
  void log(
    LogLevel level,
    String message, {
    Map<String, Object?> attributes = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    records.add((level, message, attributes));
  }

  @override
  void warn(String message, {Map<String, Object?> attributes = const {}}) =>
      log(LogLevel.warn, message, attributes: attributes);
}

void main() {
  group('ElderPortalAuthBackend', () {
    late FakeClock clock;

    setUp(() {
      clock = FakeClock(DateTime.utc(2026, 6, 1, 12));
    });

    test(
      'resolveEndpoint preserves base URL path prefix and setBaseUrl updates it',
      () {
        final backend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com:8443/portal/v2/'),
          clock: clock,
        );
        addTearDown(backend.close);

        expect(
          backend.resolveEndpoint(ElderPortalAuthBackend.loginPath).toString(),
          'https://elder.example.com:8443/portal/v2/api/v1/portal-auth/login',
        );
        expect(
          backend
              .resolveEndpoint(ElderPortalAuthBackend.mfaVerifyPath)
              .toString(),
          'https://elder.example.com:8443/portal/v2/api/v1/portal-auth/mfa/verify',
        );
        expect(
          backend
              .resolveEndpoint(ElderPortalAuthBackend.refreshPath)
              .toString(),
          'https://elder.example.com:8443/portal/v2/api/v1/portal-auth/refresh',
        );
        expect(
          backend.resolveEndpoint(ElderPortalAuthBackend.logoutPath).toString(),
          'https://elder.example.com:8443/portal/v2/api/v1/portal-auth/logout',
        );
        expect(
          backend.resolveEndpoint(ElderPortalAuthBackend.mePath).toString(),
          'https://elder.example.com:8443/portal/v2/api/v1/portal-auth/me',
        );
        expect(
          backend
              .resolveEndpoint(ElderPortalAuthBackend.captchaChallengePath)
              .toString(),
          'https://elder.example.com:8443/portal/v2/api/v1/auth/captcha-challenge',
        );

        backend.setBaseUrl(Uri.parse('https://other.elder.local/tenant-a'));
        expect(
          backend.apiBaseUrl.toString(),
          'https://other.elder.local/tenant-a',
        );
        expect(
          backend.resolveEndpoint(ElderPortalAuthBackend.loginPath).toString(),
          'https://other.elder.local/tenant-a/api/v1/portal-auth/login',
        );
      },
    );

    test(
      'startLogin succeeds with snake_case tokens and sends User-Agent',
      () async {
        final jwt = _buildJwt(exp: clock.now().add(const Duration(hours: 2)));
        late http.Request captured;

        final client = MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode(<String, Object?>{
              'access_token': jwt,
              'refresh_token': 'rt-initial',
              'expires_in': 1800,
            }),
            200,
          );
        });

        final backend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com/subpath'),
          client: client,
          clock: clock,
        );

        final result = await backend.startLogin(
          email: 'operator@example.com',
          password: 'secret-password',
          tenant: 'acme-msp',
        );

        expect(captured.method, 'POST');
        expect(
          captured.url.toString(),
          'https://elder.example.com/subpath/api/v1/portal-auth/login',
        );
        expect(
          captured.headers['User-Agent'],
          ElderPortalAuthBackend.userAgent,
        );
        final sentBody = jsonDecode(captured.body) as Map<String, dynamic>;
        expect(sentBody['email'], 'operator@example.com');
        expect(sentBody['password'], 'secret-password');
        expect(sentBody['tenant'], 'acme-msp');

        expect(result.isOk, isTrue);
        final outcome = result.valueOrNull!;
        expect(outcome, isA<PortalLoginAuthenticated>());
        final session = (outcome as PortalLoginAuthenticated).session;
        expect(session.accessToken, jwt);
        expect(session.refreshToken, 'rt-initial');
        expect(
          session.expiresAt,
          clock.now().add(const Duration(seconds: 1800)),
        );
        expect(session.claims.sub, 'user-uuid-1');
      },
    );

    test(
      'startLogin supports camelCase token/refreshToken and mfaCode',
      () async {
        final exp = clock.now().add(const Duration(hours: 1));
        final jwt = _buildJwt(exp: exp);
        late http.Request captured;

        final client = MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode(<String, Object?>{
              'success': true,
              'token': jwt,
              'refreshToken': 'rt-camel',
            }),
            200,
          );
        });

        final backend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com'),
          client: client,
          clock: clock,
        );

        final result = await backend.startLogin(
          email: 'operator@example.com',
          password: 'secret-password',
          mfaCode: '654321',
        );

        final sentBody = jsonDecode(captured.body) as Map<String, dynamic>;
        expect(sentBody['mfaCode'], '654321');
        expect(sentBody.containsKey('tenant'), isFalse);

        expect(result.isOk, isTrue);
        final session =
            (result.valueOrNull! as PortalLoginAuthenticated).session;
        expect(session.accessToken, jwt);
        expect(session.refreshToken, 'rt-camel');
        expect(session.expiresAt, exp);
      },
    );

    test(
      'mfaRequired -> verifyMfaChallenge sends identical User-Agent',
      () async {
        final jwt = _buildJwt(exp: clock.now().add(const Duration(hours: 1)));
        final requests = <http.Request>[];

        final client = MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/login')) {
            return http.Response(
              jsonEncode(<String, Object?>{
                'mfaRequired': true,
                'mfa_challenge': 'challenge-tok-99',
                'expires_in': 240,
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/mfa/verify')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['mfa_challenge'], 'challenge-tok-99');
            expect(body['totp_code'], '123456');
            return http.Response(
              jsonEncode(<String, Object?>{
                'access_token': jwt,
                'refresh_token': 'rt-mfa-1',
                'expires_in': 3600,
              }),
              200,
            );
          }
          fail('Unexpected request to ${request.url}');
        });

        final backend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com/elder'),
          client: client,
          clock: clock,
        );

        final step1 = await backend.startLogin(
          email: 'operator@example.com',
          password: 'secret-password',
        );
        expect(step1.isOk, isTrue);
        final mfaOutcome = step1.valueOrNull! as PortalMfaChallengeRequired;
        expect(mfaOutcome.mfaChallenge, 'challenge-tok-99');
        expect(mfaOutcome.expiresIn, 240);

        final step2 = await backend.verifyMfaChallenge(
          mfaChallenge: mfaOutcome.mfaChallenge,
          totpCode: '123456',
        );
        expect(step2.isOk, isTrue);
        expect(step2.valueOrNull!.accessToken, jwt);
        expect(step2.valueOrNull!.refreshToken, 'rt-mfa-1');

        expect(requests, hasLength(2));
        expect(
          requests[0].headers['User-Agent'],
          ElderPortalAuthBackend.userAgent,
        );
        expect(
          requests[1].headers['User-Agent'],
          ElderPortalAuthBackend.userAgent,
        );
        expect(
          requests[0].headers['User-Agent'],
          requests[1].headers['User-Agent'],
        );
      },
    );

    test(
      'startLogin returns PortalMfaEnrollmentRequired on 200 and AuthFailure on 403',
      () async {
        var callCount = 0;
        final client = MockClient((_) async {
          callCount++;
          if (callCount == 1) {
            return http.Response(
              jsonEncode(<String, Object?>{
                'mfaEnrollmentRequired': true,
                'message': 'Enroll TOTP on the web portal first.',
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode(<String, Object?>{
              'mfaEnrollmentRequired': true,
              'errorCode': 'MFA_ENROLLMENT_REQUIRED',
              'error': 'Web portal MFA enrollment required.',
            }),
            403,
          );
        });

        final backend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com'),
          client: client,
          clock: clock,
        );

        final outcome200 = await backend.startLogin(
          email: 'operator@example.com',
          password: 'secret-password',
        );
        expect(outcome200.isOk, isTrue);
        final enrollment =
            outcome200.valueOrNull! as PortalMfaEnrollmentRequired;
        expect(enrollment.message, 'Enroll TOTP on the web portal first.');

        final outcome403 = await backend.startLogin(
          email: 'operator@example.com',
          password: 'secret-password',
        );
        expect(outcome403.isOk, isFalse);
        final failure = (outcome403 as Err<PortalLoginOutcome>).failure;
        expect(failure, isA<PortalAuthFailure>());
        expect((failure as PortalAuthFailure).statusCode, 403);
        expect(failure.errorCode, 'MFA_ENROLLMENT_REQUIRED');
        expect(failure.message, 'Web portal MFA enrollment required.');
      },
    );

    test(
      'CAPTCHA_REQUIRED auto-fetches challenge, solves via real Isolate, and retries once',
      () async {
        final jwt = _buildJwt(exp: clock.now().add(const Duration(hours: 1)));
        const salt = 'portal-altcha-salt?n=';
        const expectedNumber = 7;
        final challengeHash = sha256
            .convert(utf8.encode('$salt$expectedNumber'))
            .toString();

        final requests = <http.Request>[];
        var solvingCallbackCount = 0;

        final client = MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/login')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            if (body['captchaToken'] == null) {
              return http.Response(
                jsonEncode(<String, Object?>{
                  'errorCode': 'CAPTCHA_REQUIRED',
                  'error': 'CAPTCHA verification required',
                }),
                400,
              );
            }
            final decodedToken =
                jsonDecode(
                      utf8.decode(base64Decode(body['captchaToken'] as String)),
                    )
                    as Map<String, dynamic>;
            expect(decodedToken['number'], expectedNumber);
            expect(decodedToken['salt'], salt);
            expect(decodedToken['challenge'], challengeHash);
            expect(decodedToken['signature'], 'server-sig-7');
            return http.Response(
              jsonEncode(<String, Object?>{
                'access_token': jwt,
                'refresh_token': 'rt-after-captcha',
                'expires_in': 3600,
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/auth/captcha-challenge')) {
            return http.Response(
              jsonEncode(<String, Object?>{
                'algorithm': 'SHA-256',
                'challenge': challengeHash,
                'maxnumber': 25,
                'salt': salt,
                'signature': 'server-sig-7',
              }),
              200,
            );
          }
          fail('Unexpected request: ${request.method} ${request.url}');
        });

        final backend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com/api-prefix'),
          client: client,
          clock: clock,
        );

        final result = await backend.startLogin(
          email: 'operator@example.com',
          password: 'secret-password',
          onSolvingCaptcha: () => solvingCallbackCount++,
        );

        expect(solvingCallbackCount, 1);
        expect(result.isOk, isTrue);
        final session =
            (result.valueOrNull! as PortalLoginAuthenticated).session;
        expect(session.accessToken, jwt);
        expect(session.refreshToken, 'rt-after-captcha');

        expect(requests, hasLength(3));
        expect(
          requests[0].url.toString(),
          'https://elder.example.com/api-prefix/api/v1/portal-auth/login',
        );
        expect(
          requests[1].url.toString(),
          'https://elder.example.com/api-prefix/api/v1/auth/captcha-challenge',
        );
        expect(
          requests[2].url.toString(),
          'https://elder.example.com/api-prefix/api/v1/portal-auth/login',
        );
        for (final req in requests) {
          expect(req.headers['User-Agent'], ElderPortalAuthBackend.userAgent);
        }
      },
    );

    test(
      'CAPTCHA_INVALID retries once and fails loud if retry still rejects',
      () async {
        const salt = 'retry-once-salt-';
        final challengeHash = sha256
            .convert(utf8.encode('${salt}3'))
            .toString();
        var loginAttempts = 0;

        final client = MockClient((request) async {
          if (request.url.path.endsWith('/login')) {
            loginAttempts++;
            return http.Response(
              jsonEncode(<String, Object?>{
                'errorCode': 'CAPTCHA_INVALID',
                'error': 'Invalid CAPTCHA token',
              }),
              400,
            );
          }
          if (request.url.path.endsWith('/auth/captcha-challenge')) {
            return http.Response(
              jsonEncode(<String, Object?>{
                'algorithm': 'SHA-256',
                'challenge': challengeHash,
                'maxnumber': 10,
                'salt': salt,
                'signature': 'sig',
              }),
              200,
            );
          }
          fail('Unexpected URL');
        });

        final backend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com'),
          client: client,
          clock: clock,
        );

        final result = await backend.startLogin(
          email: 'operator@example.com',
          password: 'secret-password',
        );

        expect(loginAttempts, 2);
        expect(result.isOk, isFalse);
        final failure = (result as Err<PortalLoginOutcome>).failure;
        expect(failure, isA<PortalAuthFailure>());
        expect((failure as PortalAuthFailure).errorCode, 'CAPTCHA_INVALID');
      },
    );

    test(
      'maps error codes, server errors, network exceptions, and input validation',
      () async {
        final responses = <http.Response>[
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'INVALID_CREDENTIALS'}),
            401,
          ),
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'INVALID_MFA_CODE'}),
            401,
          ),
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'MFA_LOCKED'}),
            429,
          ),
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'INTERNAL_FAIL'}),
            503,
          ),
          http.Response(
            jsonEncode(<String, Object?>{'mfaRequired': true}),
            200,
          ),
        ];

        final client = MockClient((_) async => responses.removeAt(0));
        final backend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com'),
          client: client,
          clock: clock,
        );

        final r1 = await backend.startLogin(email: 'a@b.com', password: 'pw');
        expect(
          (r1 as Err<PortalLoginOutcome>).failure,
          isA<PortalAuthFailure>(),
        );
        expect(
          (r1.failure as PortalAuthFailure).errorCode,
          'INVALID_CREDENTIALS',
        );

        final r2 = await backend.verifyMfaChallenge(
          mfaChallenge: 'c1',
          totpCode: '000000',
        );
        expect((r2 as Err<Session>).failure, isA<PortalAuthFailure>());
        expect((r2.failure as PortalAuthFailure).errorCode, 'INVALID_MFA_CODE');

        final r3 = await backend.verifyMfaChallenge(
          mfaChallenge: 'c1',
          totpCode: '000000',
        );
        expect((r3 as Err<Session>).failure, isA<PortalAuthFailure>());
        expect((r3.failure as PortalAuthFailure).errorCode, 'MFA_LOCKED');

        final r4 = await backend.startLogin(email: 'a@b.com', password: 'pw');
        expect((r4 as Err<PortalLoginOutcome>).failure, isA<ServerFailure>());
        expect((r4.failure as ServerFailure).statusCode, 503);

        final r5 = await backend.startLogin(email: 'a@b.com', password: 'pw');
        expect((r5 as Err<PortalLoginOutcome>).failure, isA<AuthFailure>());

        final blankEmail = await backend.startLogin(email: ' ', password: 'pw');
        expect(
          (blankEmail as Err<PortalLoginOutcome>).failure,
          isA<ValidationFailure>(),
        );

        final blankPass = await backend.startLogin(
          email: 'a@b.com',
          password: '',
        );
        expect(
          (blankPass as Err<PortalLoginOutcome>).failure,
          isA<ValidationFailure>(),
        );

        final blankMfa = await backend.verifyMfaChallenge(
          mfaChallenge: 'c1',
          totpCode: ' ',
        );
        expect((blankMfa as Err<Session>).failure, isA<ValidationFailure>());
      },
    );

    test('network failures map to NetworkFailure', () async {
      final timeoutClient = MockClient(
        (_) async => throw TimeoutException('slow'),
      );
      final socketClient = MockClient(
        (_) async => throw const SocketException('unreachable'),
      );

      final timeoutBackend = ElderPortalAuthBackend(
        apiBaseUrl: Uri.parse('https://elder.example.com'),
        client: timeoutClient,
      );
      final socketBackend = ElderPortalAuthBackend(
        apiBaseUrl: Uri.parse('https://elder.example.com'),
        client: socketClient,
      );

      final r1 = await timeoutBackend.startLogin(
        email: 'a@b.com',
        password: 'pw',
      );
      expect((r1 as Err<PortalLoginOutcome>).failure, isA<NetworkFailure>());

      final r2 = await socketBackend.verifyMfaChallenge(
        mfaChallenge: 'c1',
        totpCode: '123456',
      );
      expect((r2 as Err<Session>).failure, isA<NetworkFailure>());
    });

    test(
      'AuthBackend.login handles FromLoginResponse, Password, and Interactive',
      () async {
        final exp = clock.now().add(const Duration(hours: 1));
        final jwt = _buildJwt(exp: exp);

        final responses = <http.Response>[
          http.Response(
            jsonEncode(<String, Object?>{
              'access_token': jwt,
              'refresh_token': 'rt-pass',
              'expires_in': 3600,
            }),
            200,
          ),
          http.Response(
            jsonEncode(<String, Object?>{
              'mfaRequired': true,
              'mfa_challenge': 'chal-2',
              'expires_in': 300,
            }),
            200,
          ),
          http.Response(
            jsonEncode(<String, Object?>{'mfaEnrollmentRequired': true}),
            200,
          ),
        ];

        final backend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com'),
          client: MockClient((_) async => responses.removeAt(0)),
          clock: clock,
        );

        final fromOk = await backend.login(
          LoginRequest.fromLoginResponse(
            LoginResponse(
              success: true,
              token: jwt,
              refreshToken: 'rt-from-ui',
            ),
          ),
        );
        expect(fromOk.isOk, isTrue);
        expect(fromOk.valueOrNull!.accessToken, jwt);
        expect(fromOk.valueOrNull!.refreshToken, 'rt-from-ui');

        final fromErr = await backend.login(
          const LoginRequest.fromLoginResponse(
            LoginResponse(success: false, error: 'Rejected', errorCode: 'BAD'),
          ),
        );
        expect((fromErr as Err<Session>).failure, isA<PortalAuthFailure>());

        final passOk = await backend.login(
          const LoginRequest.password(email: 'a@b.com', password: 'pw'),
        );
        expect(passOk.isOk, isTrue);

        final passMfa = await backend.login(
          const LoginRequest.password(email: 'a@b.com', password: 'pw'),
        );
        expect((passMfa as Err<Session>).failure, isA<PortalAuthFailure>());
        expect(
          (passMfa.failure as PortalAuthFailure).errorCode,
          'MFA_REQUIRED',
        );

        final passEnroll = await backend.login(
          const LoginRequest.password(email: 'a@b.com', password: 'pw'),
        );
        expect((passEnroll as Err<Session>).failure, isA<PortalAuthFailure>());
        expect(
          (passEnroll.failure as PortalAuthFailure).errorCode,
          'MFA_ENROLLMENT_REQUIRED',
        );

        final interactive = await backend.login(
          const LoginRequest.interactive(),
        );
        expect((interactive as Err<Session>).failure, isA<AuthFailure>());
      },
    );

    test('refresh rotates refresh_token and sends User-Agent', () async {
      final oldJwt = _buildJwt(
        exp: clock.now().subtract(const Duration(minutes: 1)),
      );
      final newJwt = _buildJwt(exp: clock.now().add(const Duration(hours: 1)));
      late http.Request captured;

      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode(<String, Object?>{
            'access_token': newJwt,
            'refresh_token': 'rt-rotated-2',
            'expires_in': 3600,
          }),
          200,
        );
      });

      final backend = ElderPortalAuthBackend(
        apiBaseUrl: Uri.parse('https://elder.example.com/sub'),
        client: client,
        clock: clock,
      );

      final session = Session(
        accessToken: oldJwt,
        refreshToken: 'rt-1',
        expiresAt: clock.now(),
        claims: JwtClaims.decode(oldJwt),
      );

      final refreshed = await backend.refresh(session);
      expect(
        captured.url.toString(),
        'https://elder.example.com/sub/api/v1/portal-auth/refresh',
      );
      expect(captured.headers['User-Agent'], ElderPortalAuthBackend.userAgent);
      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['refresh_token'], 'rt-1');

      expect(refreshed.isOk, isTrue);
      expect(refreshed.valueOrNull!.accessToken, newJwt);
      expect(refreshed.valueOrNull!.refreshToken, 'rt-rotated-2');

      final missingRefresh = await backend.refresh(
        Session(
          accessToken: oldJwt,
          refreshToken: null,
          expiresAt: clock.now(),
          claims: JwtClaims.decode(oldJwt),
        ),
      );
      expect((missingRefresh as Err<Session>).failure, isA<AuthFailure>());
    });

    test(
      'logout sends Authorization Bearer + User-Agent and never throws on network error',
      () async {
        final jwt = _buildJwt(exp: clock.now().add(const Duration(hours: 1)));
        final session = Session(
          accessToken: jwt,
          refreshToken: 'rt-1',
          expiresAt: clock.now().add(const Duration(hours: 1)),
          claims: JwtClaims.decode(jwt),
        );

        late http.Request captured;
        final okClient = MockClient((request) async {
          captured = request;
          return http.Response('{}', 200);
        });

        final okBackend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com'),
          client: okClient,
          clock: clock,
        );
        final okResult = await okBackend.logout(session);
        expect(okResult.isOk, isTrue);
        expect(captured.headers['Authorization'], 'Bearer $jwt');
        expect(
          captured.headers['User-Agent'],
          ElderPortalAuthBackend.userAgent,
        );

        final logger = _CapturingLogger();
        final failingBackend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com'),
          client: MockClient(
            (_) async => throw const SocketException('offline'),
          ),
          clock: clock,
          logger: logger,
        );

        final failResult = await failingBackend.logout(session);
        expect(failResult.isOk, isFalse);
        expect((failResult as Err<void>).failure, isA<NetworkFailure>());
        expect(logger.records.any((r) => r.$1 == LogLevel.warn), isTrue);
      },
    );

    test(
      'handles malformed payloads, captcha fetch failures, refresh errors, and non-2xx logout',
      () async {
        final jwt = _buildJwt(exp: clock.now().add(const Duration(hours: 1)));
        final session = Session(
          accessToken: jwt,
          refreshToken: 'rt-1',
          expiresAt: clock.now().add(const Duration(hours: 1)),
          claims: JwtClaims.decode(jwt),
        );
        final logger = _CapturingLogger();

        final scripted = <Object>[
          // 1. startLogin 200 with success: false
          http.Response(
            jsonEncode(<String, Object?>{'success': false, 'error': 'Denied'}),
            200,
          ),
          // 2. startLogin 200 missing token
          http.Response('{}', 200),
          // 3. startLogin 200 non-JWT token
          http.Response(
            jsonEncode(<String, Object?>{'access_token': 'not-a-jwt'}),
            200,
          ),
          // 4. startLogin 401 empty body
          http.Response('', 401),
          // 5. verifyMfaChallenge 200 success: false
          http.Response(
            jsonEncode(<String, Object?>{
              'success': false,
              'errorCode': 'INVALID_MFA_CODE',
            }),
            200,
          ),
          // 6. CAPTCHA_REQUIRED -> challenge endpoint 500
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'CAPTCHA_REQUIRED'}),
            400,
          ),
          http.Response('{"error": "challenge down"}', 500),
          // 7. CAPTCHA_REQUIRED -> malformed challenge payload
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'CAPTCHA_REQUIRED'}),
            400,
          ),
          http.Response('not-json', 200),
          // 8. CAPTCHA_REQUIRED -> unsupported algorithm ValidationFailure
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'CAPTCHA_REQUIRED'}),
            400,
          ),
          http.Response(
            jsonEncode(<String, Object?>{
              'algorithm': 'SHA-512',
              'challenge': 'abc',
              'maxnumber': 10,
              'salt': 's',
              'signature': 'sig',
            }),
            200,
          ),
          // 9. CAPTCHA_REQUIRED -> challenge throws ClientException
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'CAPTCHA_REQUIRED'}),
            400,
          ),
          http.ClientException('challenge socket closed'),
          // 10. refresh 401 & SocketException
          http.Response(
            jsonEncode(<String, Object?>{'error': 'Expired refresh token'}),
            401,
          ),
          const SocketException('refresh offline'),
          // 11. logout 500
          http.Response('{}', 500),
          // 12. login(Password) error passthrough
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'INVALID_CREDENTIALS'}),
            401,
          ),
          // 13. unexpected non-socket exception
          StateError('unexpected'),
        ];

        final backend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder.example.com'),
          client: MockClient((_) async {
            final next = scripted.removeAt(0);
            if (next is http.Response) return next;
            throw next;
          }),
          clock: clock,
          logger: logger,
        );

        expect(
          ((await backend.startLogin(email: 'a@b.com', password: 'pw'))
                  as Err<PortalLoginOutcome>)
              .failure,
          isA<PortalAuthFailure>(),
        );
        expect(
          ((await backend.startLogin(email: 'a@b.com', password: 'pw'))
                  as Err<PortalLoginOutcome>)
              .failure,
          isA<AuthFailure>(),
        );
        expect(
          ((await backend.startLogin(email: 'a@b.com', password: 'pw'))
                  as Err<PortalLoginOutcome>)
              .failure,
          isA<UnknownFailure>(),
        );
        expect(
          ((await backend.startLogin(email: 'a@b.com', password: 'pw'))
                  as Err<PortalLoginOutcome>)
              .failure,
          isA<PortalAuthFailure>(),
        );
        expect(
          ((await backend.verifyMfaChallenge(
                    mfaChallenge: 'c',
                    totpCode: '123456',
                  ))
                  as Err<Session>)
              .failure,
          isA<PortalAuthFailure>(),
        );
        expect(
          ((await backend.startLogin(email: 'a@b.com', password: 'pw'))
                  as Err<PortalLoginOutcome>)
              .failure,
          isA<ServerFailure>(),
        );
        expect(
          ((await backend.startLogin(email: 'a@b.com', password: 'pw'))
                  as Err<PortalLoginOutcome>)
              .failure,
          isA<ValidationFailure>(),
        );
        expect(
          ((await backend.startLogin(email: 'a@b.com', password: 'pw'))
                  as Err<PortalLoginOutcome>)
              .failure,
          isA<ValidationFailure>(),
        );
        expect(
          ((await backend.startLogin(email: 'a@b.com', password: 'pw'))
                  as Err<PortalLoginOutcome>)
              .failure,
          isA<NetworkFailure>(),
        );
        expect(
          ((await backend.refresh(session)) as Err<Session>).failure,
          isA<PortalAuthFailure>(),
        );
        expect(
          ((await backend.refresh(session)) as Err<Session>).failure,
          isA<NetworkFailure>(),
        );
        final logout500 = await backend.logout(session);
        expect((logout500 as Err<void>).failure, isA<ServerFailure>());
        expect(
          ((await backend.login(
                    const LoginRequest.password(
                      email: 'a@b.com',
                      password: 'pw',
                    ),
                  ))
                  as Err<Session>)
              .failure,
          isA<PortalAuthFailure>(),
        );
        expect(
          ((await backend.startLogin(email: 'a@b.com', password: 'pw'))
                  as Err<PortalLoginOutcome>)
              .failure,
          isA<UnknownFailure>(),
        );
      },
    );

    test(
      'maps HTTP 302 redirects to explicit Cloudflare Access vs generic redirect failures',
      () async {
        var callCount = 0;
        final backend = ElderPortalAuthBackend(
          apiBaseUrl: Uri.parse('https://elder-alpha.penguintech.cloud:8443'),
          client: MockClient((_) async {
            callCount++;
            if (callCount == 1) {
              return http.Response(
                'redirecting to access',
                302,
                headers: const <String, String>{
                  'location':
                      'https://penguintech.cloudflareaccess.com/cdn-cgi/access/login/elder-alpha.penguintech.cloud',
                  'www-authenticate':
                      'Cloudflare-Access resource_metadata="https://elder-alpha.penguintech.cloud/.well-known/cloudflare-access-protected-resource"',
                },
              );
            }
            return http.Response(
              'moved',
              302,
              headers: const <String, String>{
                'Location': 'https://other.example.com/login',
              },
            );
          }),
          clock: clock,
        );

        final cfRes = await backend.startLogin(
          email: 'a@b.com',
          password: 'pw',
        );
        final cfFailure = (cfRes as Err<PortalLoginOutcome>).failure;
        expect(cfFailure, isA<ServerFailure>());
        expect((cfFailure as ServerFailure).statusCode, 302);
        expect(cfFailure.message, contains('Cloudflare Access'));
        expect(cfFailure.message, contains('302'));

        final genericRes = await backend.startLogin(
          email: 'a@b.com',
          password: 'pw',
        );
        final genericFailure = (genericRes as Err<PortalLoginOutcome>).failure;
        expect(genericFailure, isA<ServerFailure>());
        expect((genericFailure as ServerFailure).statusCode, 302);
        expect(genericFailure.message, contains('Unexpected redirect'));
      },
    );
  });
}
