import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:elder/features/auth/elder_login_screen.dart';
import 'package:elder/features/auth/elder_portal_auth_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_core/ui.dart';

String _buildJwt(DateTime exp) {
  const header = 'eyJhbGciOiJIUzI1NiJ9';
  final payloadMap = <String, Object?>{
    'sub': 'user-uuid-99',
    'iss': 'https://api.elder.example',
    'aud': <String>['io.penguintech.elder'],
    'tenant': 'tenant-uuid-99',
    'scope': 'openid profile email',
    'exp': exp.millisecondsSinceEpoch ~/ 1000,
  };
  final payload = base64Url
      .encode(utf8.encode(jsonEncode(payloadMap)))
      .replaceAll('=', '');
  return '$header.$payload.sig';
}

class _InMemorySessionStore extends SessionStore {
  Session? stored;

  @override
  Future<Session?> load() async => stored;

  @override
  Future<void> save(Session session) async {
    stored = session;
  }

  @override
  Future<void> clear() async {
    stored = null;
  }
}

class _FakeTimer implements Timer {
  bool cancelled = false;

  @override
  void cancel() {
    cancelled = true;
  }

  @override
  bool get isActive => !cancelled;

  @override
  int get tick => 0;
}

class _TestHarness {
  _TestHarness({
    required this.backend,
    required this.clock,
    required this.keyValueStore,
    required this.sessionStore,
    required this.initialConfig,
  });

  final ElderPortalAuthBackend backend;
  final FakeClock clock;
  final InMemoryKeyValueStore keyValueStore;
  final _InMemorySessionStore sessionStore;
  final AppConfig initialConfig;
  ProviderContainer? container;

  Widget buildApp() {
    return ProviderScope(
      overrides: [
        initialAppConfigProvider.overrideWithValue(initialConfig),
        keyValueStoreProvider.overrideWithValue(keyValueStore),
        clockProvider.overrideWithValue(clock),
        sessionStoreProvider.overrideWithValue(sessionStore),
        timerFactoryProvider.overrideWithValue((_, _) => _FakeTimer()),
        authBackendProvider.overrideWithValue(backend),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          container = ProviderScope.containerOf(context);
          return MaterialApp(
            theme: PenguinTheme.dark(),
            home: const ElderLoginScreen(),
          );
        },
      ),
    );
  }
}

_TestHarness _createHarness({required http.Client client}) {
  final clock = FakeClock(DateTime.utc(2026, 6, 1, 12));
  final initialConfig = AppConfig(
    productKey: 'elder',
    appVersion: '0.1.0',
    environment: PenguinEnvironment.prealpha,
    apiBaseUrl: Uri.parse('https://api.elder.example'),
    licenseServerUrl: 'https://license.penguintech.io',
  );
  final backend = ElderPortalAuthBackend(
    apiBaseUrl: initialConfig.apiBaseUrl,
    client: client,
    clock: clock,
  );
  return _TestHarness(
    backend: backend,
    clock: clock,
    keyValueStore: InMemoryKeyValueStore(),
    sessionStore: _InMemorySessionStore(),
    initialConfig: initialConfig,
  );
}

void _expectElderLogo(WidgetTester tester) {
  expect(find.byIcon(Icons.security_rounded), findsNothing);
  final logoFinder = find.byKey(const Key('elderLoginLogo'));
  expect(logoFinder, findsOneWidget);
  final logoImage = tester.widget<Image>(logoFinder);
  expect(logoImage.image, const AssetImage('assets/images/elder-logo.png'));
}

void main() {
  group('ElderLoginScreen responsive layout', () {
    testWidgets('renders single-column form without side pane on phone width', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = _createHarness(
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      await tester.pumpWidget(harness.buildApp());
      await tester.pumpAndSettle();

      expect(find.text('Sign in to Elder'), findsOneWidget);
      expect(find.text('Remote Management & Security'), findsOneWidget);
      _expectElderLogo(tester);
      expect(find.byKey(const Key('tenantField')), findsOneWidget);
      expect(find.byKey(const Key('emailField')), findsOneWidget);
      expect(find.byKey(const Key('passwordField')), findsOneWidget);
      expect(find.byKey(const Key('signInButton')), findsOneWidget);
    });

    testWidgets('renders two-pane layout with branding pane on tablet width', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = _createHarness(
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      await tester.pumpWidget(harness.buildApp());
      await tester.pumpAndSettle();

      expect(find.text('Elder'), findsOneWidget);
      expect(find.text('Remote Management & Security'), findsOneWidget);
      expect(find.text('Sign in to Elder'), findsOneWidget);
      _expectElderLogo(tester);
    });
  });

  group('ElderLoginScreen validation and interactions', () {
    testWidgets(
      'validates empty/invalid email and empty password and toggles password visibility',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var httpCalled = false;
        final harness = _createHarness(
          client: MockClient((_) async {
            httpCalled = true;
            return http.Response('{}', 200);
          }),
        );
        await tester.pumpWidget(harness.buildApp());
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('signInButton')));
        await tester.pump();
        expect(find.text('Email is required'), findsOneWidget);
        expect(find.text('Password is required'), findsOneWidget);
        expect(httpCalled, isFalse);

        await tester.enterText(
          find.byKey(const Key('emailField')),
          'bad-email',
        );
        await tester.tap(find.byKey(const Key('signInButton')));
        await tester.pump();
        expect(find.text('Enter a valid email address'), findsOneWidget);
        expect(httpCalled, isFalse);

        // Toggle password visibility.
        final passwordFieldBefore = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(const Key('passwordField')),
            matching: find.byType(TextField),
          ),
        );
        expect(passwordFieldBefore.obscureText, isTrue);

        await tester.tap(find.byKey(const Key('passwordVisibilityToggle')));
        await tester.pump();

        final passwordFieldAfter = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(const Key('passwordField')),
            matching: find.byType(TextField),
          ),
        );
        expect(passwordFieldAfter.obscureText, isFalse);
      },
    );

    testWidgets(
      'direct login success authenticates AuthController and passes tenant',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        late Map<String, dynamic> sentBody;
        final harness = _createHarness(
          client: MockClient((request) async {
            sentBody = jsonDecode(request.body) as Map<String, dynamic>;
            final jwt = _buildJwt(DateTime.utc(2026, 6, 1, 13));
            return http.Response(
              jsonEncode(<String, Object?>{
                'access_token': jwt,
                'refresh_token': 'rt-direct',
                'expires_in': 3600,
              }),
              200,
            );
          }),
        );

        await tester.pumpWidget(harness.buildApp());
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('tenantField')),
          'acme-msp',
        );
        await tester.enterText(
          find.byKey(const Key('emailField')),
          'admin@acme.test',
        );
        await tester.enterText(
          find.byKey(const Key('passwordField')),
          'correct-horse-battery',
        );
        await tester.tap(find.byKey(const Key('signInButton')));
        await tester.pumpAndSettle();

        expect(sentBody['tenant'], 'acme-msp');
        expect(sentBody['email'], 'admin@acme.test');
        expect(sentBody['password'], 'correct-horse-battery');

        final authState = harness.container!.read(authControllerProvider);
        expect(authState, isA<Authenticated>());
        expect((authState as Authenticated).session.refreshToken, 'rt-direct');
        expect(harness.sessionStore.stored, isNotNull);
      },
    );

    testWidgets(
      '2-step MFA flow prompts inline TOTP, verifies with identical User-Agent, and authenticates',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final requests = <http.Request>[];
        final harness = _createHarness(
          client: MockClient((request) async {
            requests.add(request);
            if (request.url.path.endsWith('/login')) {
              return http.Response(
                jsonEncode(<String, Object?>{
                  'mfaRequired': true,
                  'mfa_challenge': 'chal-xyz',
                  'expires_in': 180,
                }),
                200,
              );
            }
            if (request.url.path.endsWith('/mfa/verify')) {
              final jwt = _buildJwt(DateTime.utc(2026, 6, 1, 13));
              return http.Response(
                jsonEncode(<String, Object?>{
                  'access_token': jwt,
                  'refresh_token': 'rt-mfa',
                  'expires_in': 3600,
                }),
                200,
              );
            }
            fail('Unexpected endpoint ${request.url}');
          }),
        );

        await tester.pumpWidget(harness.buildApp());
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('emailField')),
          'mfa@acme.test',
        );
        await tester.enterText(
          find.byKey(const Key('passwordField')),
          'pass123',
        );
        await tester.tap(find.byKey(const Key('signInButton')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('mfaChallengeSection')), findsOneWidget);
        expect(find.text('Two-Factor Authentication'), findsOneWidget);
        expect(find.text('Challenge expires in 180s.'), findsOneWidget);

        // Invalid short TOTP code fails validation locally.
        await tester.enterText(find.byKey(const Key('mfaCodeField')), '123');
        await tester.tap(find.byKey(const Key('verifyMfaButton')));
        await tester.pump();
        expect(find.text('Enter a 6-digit verification code'), findsOneWidget);
        expect(requests, hasLength(1));

        // Valid 6-digit code completes step 2.
        await tester.enterText(find.byKey(const Key('mfaCodeField')), '482910');
        await tester.tap(find.byKey(const Key('verifyMfaButton')));
        await tester.pumpAndSettle();

        expect(requests, hasLength(2));
        expect(
          requests[0].headers['User-Agent'],
          ElderPortalAuthBackend.userAgent,
        );
        expect(
          requests[1].headers['User-Agent'],
          ElderPortalAuthBackend.userAgent,
        );
        final verifyBody = jsonDecode(requests[1].body) as Map<String, dynamic>;
        expect(verifyBody['mfa_challenge'], 'chal-xyz');
        expect(verifyBody['totp_code'], '482910');

        expect(
          harness.container!.read(authControllerProvider),
          isA<Authenticated>(),
        );
      },
    );

    testWidgets('MFA back button returns to credentials form', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = _createHarness(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode(<String, Object?>{
              'mfaRequired': true,
              'mfa_challenge': 'chal-back',
              'expires_in': 120,
            }),
            200,
          ),
        ),
      );

      await tester.pumpWidget(harness.buildApp());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('emailField')),
        'mfa@acme.test',
      );
      await tester.enterText(find.byKey(const Key('passwordField')), 'pass123');
      await tester.tap(find.byKey(const Key('signInButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mfaChallengeSection')), findsOneWidget);

      await tester.tap(find.byKey(const Key('mfaBackButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mfaChallengeSection')), findsNothing);
      expect(find.byKey(const Key('emailField')), findsOneWidget);
    });

    testWidgets(
      'CAPTCHA_REQUIRED shows solving-security-check progress and auto-retries via real Isolate',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const salt = 'widget-altcha-salt-';
        const targetNumber = 5;
        final digestHex = sha256
            .convert(utf8.encode('$salt$targetNumber'))
            .toString();
        final challengeGate = Completer<void>();

        final harness = _createHarness(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/login')) {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              if (body['captchaToken'] == null) {
                return http.Response(
                  jsonEncode(<String, Object?>{
                    'errorCode': 'CAPTCHA_REQUIRED',
                  }),
                  400,
                );
              }
              return http.Response(
                jsonEncode(<String, Object?>{
                  'access_token': _buildJwt(DateTime.utc(2026, 6, 1, 13)),
                  'refresh_token': 'rt-captcha',
                  'expires_in': 3600,
                }),
                200,
              );
            }
            if (request.url.path.endsWith('/auth/captcha-challenge')) {
              await challengeGate.future;
              return http.Response(
                jsonEncode(<String, Object?>{
                  'algorithm': 'SHA-256',
                  'challenge': digestHex,
                  'maxnumber': 20,
                  'salt': salt,
                  'signature': 'sig-widget',
                }),
                200,
              );
            }
            fail('Unexpected endpoint ${request.url}');
          }),
        );

        await tester.pumpWidget(harness.buildApp());
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('emailField')),
          'cap@acme.test',
        );
        await tester.enterText(
          find.byKey(const Key('passwordField')),
          'pass123',
        );
        await tester.tap(find.byKey(const Key('signInButton')));
        await tester.pump();
        await tester.pump();

        expect(
          find.byKey(const Key('captchaProgressIndicator')),
          findsOneWidget,
        );
        expect(find.text('Solving security check...'), findsOneWidget);

        await tester.runAsync(() async {
          challengeGate.complete();
          final deadline = DateTime.now().add(const Duration(seconds: 5));
          while (harness.container!.read(authControllerProvider)
                  is! Authenticated &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        });
        await tester.pumpAndSettle();

        expect(
          harness.container!.read(authControllerProvider),
          isA<Authenticated>(),
        );
        expect(find.byKey(const Key('captchaProgressIndicator')), findsNothing);
      },
    );

    testWidgets(
      'displays loud error banners for INVALID_CREDENTIALS, INVALID_MFA_CODE, MFA_LOCKED, and mfaEnrollmentRequired',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final scripted = <http.Response>[
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'INVALID_CREDENTIALS'}),
            401,
          ),
          http.Response(
            jsonEncode(<String, Object?>{'mfaEnrollmentRequired': true}),
            200,
          ),
          http.Response(
            jsonEncode(<String, Object?>{
              'mfaRequired': true,
              'mfa_challenge': 'chal-err',
              'expires_in': 300,
            }),
            200,
          ),
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'INVALID_MFA_CODE'}),
            401,
          ),
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'MFA_LOCKED'}),
            429,
          ),
        ];

        final harness = _createHarness(
          client: MockClient((_) async => scripted.removeAt(0)),
        );

        await tester.pumpWidget(harness.buildApp());
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('emailField')),
          'user@acme.test',
        );
        await tester.enterText(find.byKey(const Key('passwordField')), 'wrong');

        // 1. INVALID_CREDENTIALS
        await tester.tap(find.byKey(const Key('signInButton')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('loginErrorBanner')), findsOneWidget);
        expect(find.text('INVALID_CREDENTIALS'), findsOneWidget);
        expect(
          find.textContaining('Invalid email or password'),
          findsOneWidget,
        );

        // 2. mfaEnrollmentRequired
        await tester.ensureVisible(find.byKey(const Key('signInButton')));
        await tester.tap(find.byKey(const Key('signInButton')));
        await tester.pumpAndSettle();
        expect(find.text('MFA_ENROLLMENT_REQUIRED'), findsOneWidget);
        expect(find.textContaining('Elder web portal'), findsOneWidget);

        // 3. Move into MFA step, then INVALID_MFA_CODE and MFA_LOCKED
        await tester.ensureVisible(find.byKey(const Key('signInButton')));
        await tester.tap(find.byKey(const Key('signInButton')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('mfaChallengeSection')), findsOneWidget);

        await tester.enterText(find.byKey(const Key('mfaCodeField')), '111111');
        await tester.tap(find.byKey(const Key('verifyMfaButton')));
        await tester.pumpAndSettle();
        expect(find.text('INVALID_MFA_CODE'), findsOneWidget);
        expect(
          find.textContaining('Invalid verification code'),
          findsOneWidget,
        );

        await tester.enterText(find.byKey(const Key('mfaCodeField')), '222222');
        await tester.tap(find.byKey(const Key('verifyMfaButton')));
        await tester.pumpAndSettle();
        expect(find.text('MFA_LOCKED'), findsOneWidget);
        expect(find.textContaining('temporarily locked'), findsOneWidget);
      },
    );

    testWidgets(
      'expandable server URL field updates AppConfigController and syncs ElderPortalAuthBackend.setBaseUrl',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        late Uri capturedUrl;
        final harness = _createHarness(
          client: MockClient((request) async {
            capturedUrl = request.url;
            return http.Response(
              jsonEncode(<String, Object?>{
                'access_token': _buildJwt(DateTime.utc(2026, 6, 1, 13)),
                'refresh_token': 'rt-url',
                'expires_in': 3600,
              }),
              200,
            );
          }),
        );

        await tester.pumpWidget(harness.buildApp());
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('serverUrlField')), findsNothing);
        await tester.tap(find.byKey(const Key('serverUrlToggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('serverUrlField')), findsOneWidget);

        // Invalid URL shows inline error without changing config.
        await tester.enterText(
          find.byKey(const Key('serverUrlField')),
          'not-a-valid-url',
        );
        await tester.tap(find.byKey(const Key('applyServerUrlButton')));
        await tester.pump();
        expect(
          find.textContaining('valid http:// or https:// server URL'),
          findsOneWidget,
        );
        expect(
          harness.container!.read(appConfigProvider).apiBaseUrl.toString(),
          'https://api.elder.example',
        );

        // Valid URL with path prefix persists and syncs backend.
        await tester.enterText(
          find.byKey(const Key('serverUrlField')),
          'https://custom.elder.local:8443/msp',
        );
        await tester.tap(find.byKey(const Key('applyServerUrlButton')));
        await tester.pumpAndSettle();

        expect(
          harness.container!.read(appConfigProvider).apiBaseUrl.toString(),
          'https://custom.elder.local:8443/msp',
        );
        expect(
          harness.backend.apiBaseUrl.toString(),
          'https://custom.elder.local:8443/msp',
        );
        expect(
          await harness.keyValueStore.read(apiBaseUrlOverrideKey),
          'https://custom.elder.local:8443/msp',
        );

        await tester.enterText(
          find.byKey(const Key('emailField')),
          'op@custom.test',
        );
        await tester.enterText(
          find.byKey(const Key('passwordField')),
          'pass123',
        );
        await tester.ensureVisible(find.byKey(const Key('signInButton')));
        await tester.tap(find.byKey(const Key('signInButton')));
        await tester.pumpAndSettle();

        expect(
          capturedUrl.toString(),
          'https://custom.elder.local:8443/msp/api/v1/portal-auth/login',
        );
        expect(
          harness.container!.read(authControllerProvider),
          isA<Authenticated>(),
        );
      },
    );

    testWidgets(
      'handles MFA_CHALLENGE_EXPIRED returning to credentials and 500 server failure banner',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final responses = <http.Response>[
          http.Response(
            jsonEncode(<String, Object?>{
              'mfaRequired': true,
              'mfa_challenge': 'chal-exp',
              'expires_in': 60,
            }),
            200,
          ),
          http.Response(
            jsonEncode(<String, Object?>{'errorCode': 'MFA_CHALLENGE_EXPIRED'}),
            401,
          ),
          http.Response('{"error": "down"}', 502),
        ];

        final harness = _createHarness(
          client: MockClient((_) async => responses.removeAt(0)),
        );

        await tester.pumpWidget(harness.buildApp());
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('emailField')),
          'op@acme.test',
        );
        await tester.enterText(
          find.byKey(const Key('passwordField')),
          'pass123',
        );
        await tester.tap(find.byKey(const Key('signInButton')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('mfaChallengeSection')), findsOneWidget);

        await tester.enterText(find.byKey(const Key('mfaCodeField')), '123456');
        await tester.tap(find.byKey(const Key('verifyMfaButton')));
        await tester.pumpAndSettle();

        // Expired MFA challenge returns user to credentials with banner.
        expect(find.byKey(const Key('mfaChallengeSection')), findsNothing);
        expect(find.text('MFA_CHALLENGE_EXPIRED'), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('signInButton')));
        await tester.tap(find.byKey(const Key('signInButton')));
        await tester.pumpAndSettle();
        expect(find.textContaining('HTTP 502'), findsOneWidget);
      },
    );

    testWidgets('selecting a server preset chip updates server URL', (
      tester,
    ) async {
      final harness = _createHarness(
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      await tester.pumpWidget(harness.buildApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('serverUrlToggle')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('serverPreset_Global')), findsOneWidget);
      expect(find.byKey(const Key('serverPreset_EU')), findsOneWidget);
      expect(find.byKey(const Key('serverPreset_Beta')), findsOneWidget);
      expect(find.byKey(const Key('serverPreset_Alpha')), findsOneWidget);

      await tester.tap(find.byKey(const Key('serverPreset_EU')));
      await tester.pumpAndSettle();
      expect(
        harness.container!.read(appConfigProvider).apiBaseUrl,
        Uri.parse('https://eu-app.elderrms.app'),
      );

      await tester.tap(find.byKey(const Key('serverPreset_Beta')));
      await tester.pumpAndSettle();
      expect(
        harness.container!.read(appConfigProvider).apiBaseUrl,
        Uri.parse('https://elder.penguintech.cloud'),
      );
    });
  });
}
