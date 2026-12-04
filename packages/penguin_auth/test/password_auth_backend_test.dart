import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_libs/flutter_libs.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'support/fake_clock.dart';
import 'support/jwt_test_utils.dart';

void main() {
  group('PasswordAuthBackend', () {
    late FakeClock clock;

    setUp(() {
      clock = FakeClock(startTime: DateTime(2024, 1, 1));
    });

    testWidgets('login: password flow posts to login endpoint', (tester) async {
      final header =
          'eyJhbGciOiJIUzI1NiJ9'; // {"alg":"HS256"} (hardcoded, no padding)
      final claimsJson = jsonEncode({
        'sub': 'user-123',
        'iss': 'https://api.example.com',
        'aud': 'app',
        'exp':
            clock.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
            1000,
      });
      final payload = base64Url.encode(utf8.encode(claimsJson));
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';

      final mockClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/auth/login');

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['email'], 'user@example.com');
        expect(body['password'], 'password123');

        return http.Response(
          jsonEncode({
            'access_token': jwt,
            'refresh_token': 'refresh-token-123',
            'expires_in': 3600,
          }),
          200,
        );
      });

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final request = LoginRequest.password(
        email: 'user@example.com',
        password: 'password123',
      );

      final result = await backend.login(request);

      expect(result.isOk, isTrue);
      final session = result.valueOrNull!;
      expect(session.accessToken, jwt);
      expect(session.refreshToken, 'refresh-token-123');
    });

    testWidgets('login: handles LoginResponse format', (tester) async {
      final header = 'eyJhbGciOiJIUzI1NiJ9';
      final claimsJson = jsonEncode({
        'sub': 'user-123',
        'iss': 'https://api.example.com',
        'aud': 'app',
        'exp': 9999999999,
      });
      final payload = base64Url.encode(utf8.encode(claimsJson));
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';

      final response = LoginResponse(
        success: true,
        token: jwt,
        refreshToken: 'refresh-token',
        user: LoginUser(id: 'user-123', email: 'user@example.com'),
      );

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        clock: clock,
      );

      final request = LoginRequest.fromLoginResponse(response);
      final result = await backend.login(request);

      expect(result.isOk, isTrue);
      final session = result.valueOrNull!;
      expect(session.accessToken, jwt);
    });

    testWidgets('login: handles failed LoginResponse', (tester) async {
      final response = LoginResponse(
        success: false,
        error: 'Invalid credentials',
      );

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        clock: clock,
      );

      final request = LoginRequest.fromLoginResponse(response);
      final result = await backend.login(request);

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<AuthFailure>());
      }
    });

    testWidgets('login: includes mfa_code when provided', (tester) async {
      final header = 'eyJhbGciOiJIUzI1NiJ9';
      final claimsJson = jsonEncode({
        'sub': 'user-123',
        'iss': 'https://api.example.com',
        'aud': 'app',
        'exp': 9999999999,
      });
      final payload = base64Url.encode(utf8.encode(claimsJson));
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';

      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['mfa_code'], '123456');

        return http.Response(
          jsonEncode({
            'access_token': jwt,
            'refresh_token': 'refresh-token-123',
            'expires_in': 3600,
          }),
          200,
        );
      });

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final request = LoginRequest.password(
        email: 'user@example.com',
        password: 'password123',
        mfaCode: '123456',
      );

      final result = await backend.login(request);
      expect(result.isOk, isTrue);
    });

    testWidgets('login: handles server errors', (tester) async {
      final mockClient = MockClient(
        (_) async => http.Response(jsonEncode({'error': 'Server error'}), 500),
      );

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final request = LoginRequest.password(
        email: 'user@example.com',
        password: 'password123',
      );

      final result = await backend.login(request);

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<ServerFailure>());
      }
    });

    testWidgets('refresh: posts refresh_token to refresh endpoint', (
      tester,
    ) async {
      final header = 'eyJhbGciOiJIUzI1NiJ9';
      final claimsJson = jsonEncode({
        'sub': 'user-123',
        'iss': 'https://api.example.com',
        'aud': 'app',
        'exp': 9999999999,
      });
      final payload = base64Url.encode(utf8.encode(claimsJson));
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';

      final claims = JwtClaims.decode(jwt);
      final session = Session(
        accessToken: 'old-token',
        refreshToken: 'refresh-token-123',
        expiresAt: clock.now().add(const Duration(hours: 1)),
        claims: claims,
      );

      final mockClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/auth/refresh');

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['refresh_token'], 'refresh-token-123');

        return http.Response(
          jsonEncode({
            'access_token': jwt,
            'refresh_token': 'new-refresh-token',
            'expires_in': 3600,
          }),
          200,
        );
      });

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final result = await backend.refresh(session);

      expect(result.isOk, isTrue);
      final newSession = result.valueOrNull!;
      expect(newSession.refreshToken, 'new-refresh-token');
    });

    testWidgets('refresh: returns error when no refresh token', (tester) async {
      final header = 'eyJhbGciOiJIUzI1NiJ9';
      final claimsJson = jsonEncode({
        'sub': 'user-123',
        'iss': 'https://api.example.com',
        'aud': 'app',
        'exp': 9999999999,
      });
      final payload = base64Url.encode(utf8.encode(claimsJson));
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';

      final claims = JwtClaims.decode(jwt);
      final session = Session(
        accessToken: jwt,
        refreshToken: null,
        expiresAt: clock.now().add(const Duration(hours: 1)),
        claims: claims,
      );

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        clock: clock,
      );

      final result = await backend.refresh(session);

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<AuthFailure>());
      }
    });

    testWidgets('logout: posts access_token to logout endpoint', (
      tester,
    ) async {
      final header = 'eyJhbGciOiJIUzI1NiJ9';
      final claimsJson = jsonEncode({
        'sub': 'user-123',
        'iss': 'https://api.example.com',
        'aud': 'app',
        'exp': 9999999999,
      });
      final payload = base64Url.encode(utf8.encode(claimsJson));
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';

      final claims = JwtClaims.decode(jwt);
      final session = Session(
        accessToken: jwt,
        refreshToken: null,
        expiresAt: clock.now().add(const Duration(hours: 1)),
        claims: claims,
      );

      bool logoutCalled = false;
      final mockClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/auth/logout');

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['access_token'], jwt);

        logoutCalled = true;
        return http.Response(jsonEncode({'success': true}), 200);
      });

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final result = await backend.logout(session);

      expect(result.isOk, isTrue);
      expect(logoutCalled, isTrue);
    });

    testWidgets('constructor throws for a non-password config', (tester) async {
      expect(
        () => PasswordAuthBackend(
          AuthConfig.hosted(
            issuer: Uri.parse('https://auth.example.com'),
            clientId: 'client',
            redirectUri: 'io.test://callback',
          ),
          apiBaseUrl: Uri.parse('https://api.example.com'),
        ),
        throwsArgumentError,
      );
    });

    testWidgets('login: rejects an interactive request', (tester) async {
      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        clock: clock,
      );

      final result = await backend.login(const LoginRequest.interactive());

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<AuthFailure>());
      }
    });

    testWidgets('login: server replies with LoginResponse-shaped JSON', (
      tester,
    ) async {
      final mockClient = MockClient(
        (_) async => http.Response(
          jsonEncode({'success': false, 'error': 'Invalid credentials'}),
          200,
        ),
      );

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final result = await backend.login(
        const LoginRequest.password(
          email: 'user@example.com',
          password: 'password123',
        ),
      );

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<AuthFailure>());
      }
    });

    testWidgets('login: malformed LoginResponse JSON is an UnknownFailure', (
      tester,
    ) async {
      final mockClient = MockClient(
        (_) async => http.Response(jsonEncode({'success': 'not-a-bool'}), 200),
      );

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final result = await backend.login(
        const LoginRequest.password(
          email: 'user@example.com',
          password: 'password123',
        ),
      );

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<UnknownFailure>());
      }
    });

    testWidgets('login: unrecognized response shape is a failure', (
      tester,
    ) async {
      final mockClient = MockClient(
        (_) async => http.Response(jsonEncode({'unexpected': true}), 200),
      );

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final result = await backend.login(
        const LoginRequest.password(
          email: 'user@example.com',
          password: 'password123',
        ),
      );

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<AuthFailure>());
      }
    });

    testWidgets('login: a thrown client exception is an UnknownFailure', (
      tester,
    ) async {
      final mockClient = MockClient((_) async => throw Exception('offline'));

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final result = await backend.login(
        const LoginRequest.password(
          email: 'user@example.com',
          password: 'password123',
        ),
      );

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<UnknownFailure>());
      }
    });

    testWidgets('login: a non-JWT access token is an UnknownFailure', (
      tester,
    ) async {
      final mockClient = MockClient(
        (_) async => http.Response(
          jsonEncode({'access_token': 'not-a-jwt', 'expires_in': 3600}),
          200,
        ),
      );

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final result = await backend.login(
        const LoginRequest.password(
          email: 'user@example.com',
          password: 'password123',
        ),
      );

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<UnknownFailure>());
      }
    });

    testWidgets(
      'login: a LoginResponse with a non-JWT token is an UnknownFailure',
      (tester) async {
        final response = LoginResponse(success: true, token: 'not-a-jwt');

        final config = AuthConfig.password();
        final backend = PasswordAuthBackend(
          config,
          apiBaseUrl: Uri.parse('https://api.example.com'),
          clock: clock,
        );

        final result = await backend.login(
          LoginRequest.fromLoginResponse(response),
        );

        expect(result.isOk, isFalse);
        if (result case Err(:final failure)) {
          expect(failure, isA<UnknownFailure>());
        }
      },
    );

    testWidgets('refresh: server error is a ServerFailure', (tester) async {
      final header = 'eyJhbGciOiJIUzI1NiJ9';
      final claimsJson = jsonEncode({'sub': 'user-123', 'exp': 9999999999});
      final payload = base64Url.encode(utf8.encode(claimsJson));
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';
      final claims = JwtClaims.decode(jwt);
      final session = Session(
        accessToken: jwt,
        refreshToken: 'refresh-token-123',
        expiresAt: clock.now().add(const Duration(hours: 1)),
        claims: claims,
      );

      final mockClient = MockClient(
        (_) async => http.Response(jsonEncode({'error': 'down'}), 503),
      );

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final result = await backend.refresh(session);

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<ServerFailure>());
      }
    });

    testWidgets(
      'refresh: missing access token in a 200 response is a failure',
      (tester) async {
        final header = 'eyJhbGciOiJIUzI1NiJ9';
        final claimsJson = jsonEncode({'sub': 'user-123', 'exp': 9999999999});
        final payload = base64Url.encode(utf8.encode(claimsJson));
        const sig = 'dummy';
        final jwt = '$header.$payload.$sig';
        final claims = JwtClaims.decode(jwt);
        final session = Session(
          accessToken: jwt,
          refreshToken: 'refresh-token-123',
          expiresAt: clock.now().add(const Duration(hours: 1)),
          claims: claims,
        );

        final mockClient = MockClient((_) async => http.Response('{}', 200));

        final config = AuthConfig.password();
        final backend = PasswordAuthBackend(
          config,
          apiBaseUrl: Uri.parse('https://api.example.com'),
          client: mockClient,
          clock: clock,
        );

        final result = await backend.refresh(session);

        expect(result.isOk, isFalse);
        if (result case Err(:final failure)) {
          expect(failure, isA<AuthFailure>());
        }
      },
    );

    testWidgets('refresh: a thrown client exception is an UnknownFailure', (
      tester,
    ) async {
      final header = 'eyJhbGciOiJIUzI1NiJ9';
      final claimsJson = jsonEncode({'sub': 'user-123', 'exp': 9999999999});
      final payload = base64Url.encode(utf8.encode(claimsJson));
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';
      final claims = JwtClaims.decode(jwt);
      final session = Session(
        accessToken: jwt,
        refreshToken: 'refresh-token-123',
        expiresAt: clock.now().add(const Duration(hours: 1)),
        claims: claims,
      );

      final mockClient = MockClient((_) async => throw Exception('offline'));

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final result = await backend.refresh(session);

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<UnknownFailure>());
      }
    });

    testWidgets('logout: a thrown client exception is an UnknownFailure', (
      tester,
    ) async {
      final header = 'eyJhbGciOiJIUzI1NiJ9';
      final claimsJson = jsonEncode({'sub': 'user-123', 'exp': 9999999999});
      final payload = base64Url.encode(utf8.encode(claimsJson));
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';
      final claims = JwtClaims.decode(jwt);
      final session = Session(
        accessToken: jwt,
        refreshToken: null,
        expiresAt: clock.now().add(const Duration(hours: 1)),
        claims: claims,
      );

      final mockClient = MockClient((_) async => throw Exception('offline'));

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final result = await backend.logout(session);

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<UnknownFailure>());
      }
    });

    testWidgets('logout: a non-2xx status is a ServerFailure', (tester) async {
      final header = 'eyJhbGciOiJIUzI1NiJ9';
      final claimsJson = jsonEncode({'sub': 'user-123', 'exp': 9999999999});
      final payload = base64Url.encode(utf8.encode(claimsJson));
      const sig = 'dummy';
      final jwt = '$header.$payload.$sig';
      final claims = JwtClaims.decode(jwt);
      final session = Session(
        accessToken: jwt,
        refreshToken: null,
        expiresAt: clock.now().add(const Duration(hours: 1)),
        claims: claims,
      );

      final mockClient = MockClient(
        (_) async => http.Response(jsonEncode({'error': 'nope'}), 401),
      );

      final config = AuthConfig.password();
      final backend = PasswordAuthBackend(
        config,
        apiBaseUrl: Uri.parse('https://api.example.com'),
        client: mockClient,
        clock: clock,
      );

      final result = await backend.logout(session);

      expect(result.isOk, isFalse);
      if (result case Err(:final failure)) {
        expect(failure, isA<ServerFailure>());
        expect((failure as ServerFailure).statusCode, 401);
      }
    });

    testWidgets(
      'resolveEndpoint preserves base URL path prefix and normalizes slashes',
      (tester) async {
        const config = PasswordAuthConfig(
          loginPath: '/api/v1/auth/login',
          refreshPath: 'api/v1/auth/refresh',
          logoutPath: '//api/v1/auth/logout',
          profilePath: '/api/v1/auth/profile',
        );

        final prefixedNoTrailing = PasswordAuthBackend(
          config,
          apiBaseUrl: Uri.parse('https://api.example.com:8443/cloud/v2'),
          clock: clock,
        );
        expect(
          prefixedNoTrailing.resolveEndpoint(config.loginPath).toString(),
          'https://api.example.com:8443/cloud/v2/api/v1/auth/login',
        );
        expect(
          prefixedNoTrailing.resolveEndpoint(config.refreshPath).toString(),
          'https://api.example.com:8443/cloud/v2/api/v1/auth/refresh',
        );
        expect(
          prefixedNoTrailing.resolveEndpoint(config.logoutPath).toString(),
          'https://api.example.com:8443/cloud/v2/api/v1/auth/logout',
        );
        expect(
          prefixedNoTrailing.resolveEndpoint(config.profilePath).toString(),
          'https://api.example.com:8443/cloud/v2/api/v1/auth/profile',
        );
        expect(
          prefixedNoTrailing.resolveEndpoint('/').toString(),
          'https://api.example.com:8443/cloud/v2',
        );

        final prefixedWithTrailing = PasswordAuthBackend(
          config,
          apiBaseUrl: Uri.parse('https://api.example.com/cloud/'),
          clock: clock,
        );
        expect(
          prefixedWithTrailing.resolveEndpoint(config.loginPath).toString(),
          'https://api.example.com/cloud/api/v1/auth/login',
        );

        final rootWithTrailing = PasswordAuthBackend(
          config,
          apiBaseUrl: Uri.parse('https://api.example.com/'),
          clock: clock,
        );
        expect(
          rootWithTrailing.resolveEndpoint(config.loginPath).toString(),
          'https://api.example.com/api/v1/auth/login',
        );
        expect(
          rootWithTrailing.resolveEndpoint('').toString(),
          'https://api.example.com/',
        );
      },
    );

    testWidgets(
      'login, refresh, and logout preserve apiBaseUrl path prefix in HTTP requests',
      (tester) async {
        final requestedUrls = <Uri>[];
        final jwt = buildTestJwt({'sub': 'user-123', 'exp': 9999999999});

        final mockClient = MockClient((request) async {
          requestedUrls.add(request.url);
          if (request.url.path.endsWith('/logout')) {
            return http.Response(jsonEncode({'success': true}), 200);
          }
          return http.Response(
            jsonEncode({
              'access_token': jwt,
              'refresh_token': 'refresh-123',
              'expires_in': 3600,
            }),
            200,
          );
        });

        final backend = PasswordAuthBackend(
          const AuthConfig.password() as PasswordAuthConfig,
          apiBaseUrl: Uri.parse('https://api.example.com/tenant/prefix/'),
          client: mockClient,
          clock: clock,
        );

        final loginResult = await backend.login(
          const LoginRequest.password(
            email: 'user@example.com',
            password: 'password123',
          ),
        );
        expect(loginResult.isOk, isTrue);

        final session = loginResult.valueOrNull!;
        final refreshResult = await backend.refresh(session);
        expect(refreshResult.isOk, isTrue);

        final logoutResult = await backend.logout(session);
        expect(logoutResult.isOk, isTrue);

        expect(requestedUrls.map((u) => u.toString()), [
          'https://api.example.com/tenant/prefix/api/v1/auth/login',
          'https://api.example.com/tenant/prefix/api/v1/auth/refresh',
          'https://api.example.com/tenant/prefix/api/v1/auth/logout',
        ]);
      },
    );

    testWidgets(
      'refresh: preserves prior refreshToken when server omits refresh_token',
      (tester) async {
        final jwt = buildTestJwt({'sub': 'user-123', 'exp': 9999999999});
        final session = Session(
          accessToken: 'old-token',
          refreshToken: 'original-refresh-token',
          expiresAt: clock.now().add(const Duration(hours: 1)),
          claims: JwtClaims.decode(jwt),
        );

        final mockClient = MockClient(
          (_) async => http.Response(
            jsonEncode({'access_token': jwt, 'expires_in': 3600}),
            200,
          ),
        );

        final backend = PasswordAuthBackend(
          AuthConfig.password(),
          apiBaseUrl: Uri.parse('https://api.example.com'),
          client: mockClient,
          clock: clock,
        );

        final result = await backend.refresh(session);

        expect(result.isOk, isTrue);
        expect(result.valueOrNull!.refreshToken, 'original-refresh-token');
      },
    );

    testWidgets(
      'refresh: preserves prior refreshToken when server sends empty refresh_token',
      (tester) async {
        final jwt = buildTestJwt({'sub': 'user-123', 'exp': 9999999999});
        final session = Session(
          accessToken: 'old-token',
          refreshToken: 'original-refresh-token',
          expiresAt: clock.now().add(const Duration(hours: 1)),
          claims: JwtClaims.decode(jwt),
        );

        final mockClient = MockClient(
          (_) async => http.Response(
            jsonEncode({
              'access_token': jwt,
              'refresh_token': '',
              'expires_in': 3600,
            }),
            200,
          ),
        );

        final backend = PasswordAuthBackend(
          AuthConfig.password(),
          apiBaseUrl: Uri.parse('https://api.example.com'),
          client: mockClient,
          clock: clock,
        );

        final result = await backend.refresh(session);

        expect(result.isOk, isTrue);
        expect(result.valueOrNull!.refreshToken, 'original-refresh-token');
      },
    );

    testWidgets(
      'login (FromLoginResponse): prefers JWT claims.exp over 1 hour default',
      (tester) async {
        final expTime = DateTime.utc(2024, 1, 1, 5, 30);
        final jwt = buildTestJwt({
          'sub': 'user-123',
          'exp': expTime.millisecondsSinceEpoch ~/ 1000,
        });

        final backend = PasswordAuthBackend(
          AuthConfig.password(),
          apiBaseUrl: Uri.parse('https://api.example.com'),
          clock: clock,
        );

        final result = await backend.login(
          LoginRequest.fromLoginResponse(
            LoginResponse(
              success: true,
              token: jwt,
              refreshToken: 'refresh-123',
            ),
          ),
        );

        expect(result.isOk, isTrue);
        expect(result.valueOrNull!.expiresAt, expTime);
      },
    );

    testWidgets(
      'login (LoginResponse JSON): uses expires_in when JWT has no exp claim',
      (tester) async {
        final jwtWithoutExp = buildTestJwt({'sub': 'user-123'});
        final mockClient = MockClient(
          (_) async => http.Response(
            jsonEncode({
              'success': true,
              'token': jwtWithoutExp,
              'refreshToken': 'refresh-123',
              'expires_in': 1800,
            }),
            200,
          ),
        );

        final backend = PasswordAuthBackend(
          AuthConfig.password(),
          apiBaseUrl: Uri.parse('https://api.example.com'),
          client: mockClient,
          clock: clock,
        );

        final result = await backend.login(
          const LoginRequest.password(
            email: 'user@example.com',
            password: 'password123',
          ),
        );

        expect(result.isOk, isTrue);
        expect(
          result.valueOrNull!.expiresAt,
          clock.now().add(const Duration(seconds: 1800)),
        );
      },
    );

    testWidgets(
      'login (FromLoginResponse): falls back to 1 hour when JWT has no exp claim',
      (tester) async {
        final jwtWithoutExp = buildTestJwt({'sub': 'user-123'});

        final backend = PasswordAuthBackend(
          AuthConfig.password(),
          apiBaseUrl: Uri.parse('https://api.example.com'),
          clock: clock,
        );

        final result = await backend.login(
          LoginRequest.fromLoginResponse(
            LoginResponse(success: true, token: jwtWithoutExp),
          ),
        );

        expect(result.isOk, isTrue);
        expect(
          result.valueOrNull!.expiresAt,
          clock.now().add(const Duration(hours: 1)),
        );
      },
    );

    testWidgets(
      'login (standard response): uses claims.exp when expires_in is omitted',
      (tester) async {
        final expTime = DateTime.utc(2024, 1, 1, 4, 0);
        final jwt = buildTestJwt({
          'sub': 'user-123',
          'exp': expTime.millisecondsSinceEpoch ~/ 1000,
        });
        final mockClient = MockClient(
          (_) async => http.Response(jsonEncode({'access_token': jwt}), 200),
        );

        final backend = PasswordAuthBackend(
          AuthConfig.password(),
          apiBaseUrl: Uri.parse('https://api.example.com'),
          client: mockClient,
          clock: clock,
        );

        final result = await backend.login(
          const LoginRequest.password(
            email: 'user@example.com',
            password: 'password123',
          ),
        );

        expect(result.isOk, isTrue);
        expect(result.valueOrNull!.expiresAt, expTime);
      },
    );
  });
}
