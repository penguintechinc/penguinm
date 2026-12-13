import 'package:flutter/material.dart';
import 'package:penguin_core/widgets.dart' show LoginPageBuilder, LoginResponse;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/telemetry.dart';
import 'package:penguin_testing/penguin_testing.dart';
import 'package:penguin_core/ui.dart' show AppBrand;

/// In-memory [SessionStore] stand-in — the real default touches
/// `flutter_secure_storage`, which has no working platform implementation
/// under `flutter_test`.
class _FakeSessionStore extends SessionStore {
  Session? _stored;

  @override
  Future<Session?> load() async => _stored;

  @override
  Future<void> save(Session session) async {
    _stored = session;
  }

  @override
  Future<void> clear() async {
    _stored = null;
  }
}

AppConfig _config({Uri? apiBaseUrl}) => AppConfig(
  productKey: 'product',
  appVersion: '1.0.0',
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: apiBaseUrl ?? Uri.parse('https://api.product.example'),
  licenseServerUrl: 'https://license.penguintech.io',
);

Session _session() => Session(
  accessToken: 'fake-token',
  expiresAt: DateTime.now().add(const Duration(hours: 1)),
  claims: JwtClaims.fromJson(const {}),
);

AppManifest _manifest({
  AuthConfig? auth,
  Widget Function(BuildContext, WidgetRef)? loginBuilder,
  AppBrand brand = const AppBrand(),
  Uri? apiBaseUrl,
  List<ServerPreset> serverPresets = const [],
}) => AppManifest(
  productKey: 'product',
  appName: 'Test App',
  appVersion: '1.0.0',
  config: _config(apiBaseUrl: apiBaseUrl),
  auth:
      auth ??
      AuthConfig.hosted(
        issuer: Uri.parse('https://api.product.example'),
        clientId: 'test',
        redirectUri: 'io.penguintech.test://oauth/callback',
      ),
  features: const [],
  loginBuilder: loginBuilder,
  brand: brand,
  serverPresets: serverPresets,
);

Future<ProviderContainer> _pump(
  WidgetTester tester,
  AppManifest manifest, {
  required FakeAuthBackend authBackend,
  List<Override> extraOverrides = const [],
}) async {
  final overrides = <Override>[
    initialAppConfigProvider.overrideWithValue(manifest.config),
    keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
    authBackendProvider.overrideWithValue(authBackend),
    sessionStoreProvider.overrideWithValue(_FakeSessionStore()),
    ...extraOverrides,
  ];
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return buildLoginScreen(context, ref, manifest);
          },
        ),
      ),
    ),
  );
  return container;
}

void main() {
  group('HostedLoginScreen', () {
    testWidgets(
      'shows app name, logo, and a single Continue to sign in button',
      (tester) async {
        final manifest = _manifest();
        await _pump(
          tester,
          manifest,
          authBackend: FakeAuthBackend()..queueLogin(Result.ok(_session())),
        );

        expect(find.text('Test App'), findsOneWidget);
        expect(find.text('Continue to sign in'), findsOneWidget);
        // No credential fields are ever rendered (spec §4.5).
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(TextFormField), findsNothing);
      },
    );

    testWidgets('uses brand.displayName when provided', (tester) async {
      final manifest = _manifest(
        brand: const AppBrand(displayName: 'Branded Display'),
      );
      await _pump(
        tester,
        manifest,
        authBackend: FakeAuthBackend()..queueLogin(Result.ok(_session())),
      );

      expect(find.text('Branded Display'), findsOneWidget);
      expect(find.text('Test App'), findsNothing);
    });

    testWidgets('renders a logo image when the brand specifies one', (
      tester,
    ) async {
      final manifest = _manifest(
        brand: const AppBrand(logoAsset: 'assets/logo.png'),
      );
      await _pump(
        tester,
        manifest,
        authBackend: FakeAuthBackend()..queueLogin(Result.ok(_session())),
      );
      // The asset isn't bundled in this test, so loading it errors — that's
      // expected and irrelevant to what's under test (that the brand's logo
      // is wired into an Image.asset at all).
      expect(find.byType(Image), findsOneWidget);
      tester.takeException();
    });

    testWidgets('tapping the button logs in via LoginRequest.interactive()', (
      tester,
    ) async {
      final authBackend = FakeAuthBackend()..queueLogin(Result.ok(_session()));
      await _pump(tester, _manifest(), authBackend: authBackend);

      await tester.tap(find.text('Continue to sign in'));
      await tester.pumpAndSettle();

      expect(authBackend.loginRequests, hasLength(1));
      expect(authBackend.loginRequests.single, isA<Interactive>());
    });

    testWidgets('a failed login shows an inline error with a retry action', (
      tester,
    ) async {
      final authBackend = FakeAuthBackend()
        ..queueLogin(
          const Result.err(AuthFailure(null, 'Login was cancelled')),
        );
      await _pump(tester, _manifest(), authBackend: authBackend);

      await tester.tap(find.text('Continue to sign in'));
      await tester.pumpAndSettle();

      expect(
        find.text('Authentication failed. Please sign in again.'),
        findsOneWidget,
      );
      expect(find.text('Retry sign in'), findsOneWidget);

      // Retry issues a second interactive login attempt.
      authBackend.queueLogin(Result.ok(_session()));
      await tester.tap(find.text('Retry sign in'));
      await tester.pumpAndSettle();
      expect(authBackend.loginRequests, hasLength(2));
    });
  });

  group('buildLoginScreen', () {
    testWidgets('a manifest loginBuilder override wins over every default', (
      tester,
    ) async {
      final manifest = _manifest(
        loginBuilder: (context, ref) => const Text('CUSTOM_LOGIN'),
      );
      await _pump(tester, manifest, authBackend: FakeAuthBackend());

      expect(find.text('CUSTOM_LOGIN'), findsOneWidget);
      expect(find.text('Continue to sign in'), findsNothing);
    });

    testWidgets(
      'AuthConfig.password renders the transitional LoginPageBuilder',
      (tester) async {
        final manifest = _manifest(auth: const AuthConfig.password());
        await _pump(tester, manifest, authBackend: FakeAuthBackend());

        // LoginPageBuilder renders credential fields; HostedLoginScreen never
        // does — presence of any text field confirms the password path was
        // used instead of the hosted default.
        expect(find.text('Continue to sign in'), findsNothing);
        expect(find.byType(TextFormField), findsWidgets);
      },
    );

    testWidgets(
      'password login screen preserves base URL path prefix and updates when appConfigProvider changes',
      (tester) async {
        final manifest = _manifest(
          auth: const AuthConfig.password(loginPath: '/api/v1/auth/login'),
          apiBaseUrl: Uri.parse('https://api.example.com/cloud/v2/'),
          brand: const AppBrand(displayName: 'Cloud Brand'),
        );
        final container = await _pump(
          tester,
          manifest,
          authBackend: FakeAuthBackend(),
        );

        var builder = tester.widget<LoginPageBuilder>(
          find.byType(LoginPageBuilder),
        );
        expect(
          builder.apiConfig.loginUrl,
          'https://api.example.com/cloud/v2/api/v1/auth/login',
        );
        expect(builder.branding.appName, 'Cloud Brand');

        await container
            .read(appConfigProvider.notifier)
            .setApiBaseUrl(Uri.parse('https://other.example.com/tenant'));
        await tester.pump();

        builder = tester.widget<LoginPageBuilder>(
          find.byType(LoginPageBuilder),
        );
        expect(
          builder.apiConfig.loginUrl,
          'https://other.example.com/tenant/api/v1/auth/login',
        );
      },
    );

    testWidgets(
      'a successful password-form login completes AuthController.login',
      (tester) async {
        final manifest = _manifest(auth: const AuthConfig.password());
        final authBackend = FakeAuthBackend()
          ..queueLogin(Result.ok(_session()));
        await _pump(tester, manifest, authBackend: authBackend);

        // Drive the transitional path's onLoginSuccess directly rather than
        // filling in and submitting the real form — LoginPageBuilder's own
        // submission flow is flutter_libs' concern, not this shell's.
        final builder = tester.widget<LoginPageBuilder>(
          find.byType(LoginPageBuilder),
        );
        builder.onLoginSuccess!(
          const LoginResponse(
            success: true,
            token: 'abc.def.ghi',
            refreshToken: 'r1',
          ),
        );
        await tester.pump();

        expect(authBackend.loginRequests, hasLength(1));
        expect(authBackend.loginRequests.single, isA<FromLoginResponse>());
      },
    );

    testWidgets(
      'AuthConfig.password renders a logo image when the brand specifies one',
      (tester) async {
        final manifest = _manifest(
          auth: const AuthConfig.password(),
          brand: const AppBrand(logoAsset: 'assets/logo.png'),
        );
        await _pump(tester, manifest, authBackend: FakeAuthBackend());

        expect(find.byType(Image), findsOneWidget);
        tester.takeException();
      },
    );
  });

  group('Server URL footer and modals', () {
    testWidgets('shows host with explicit port in footer label', (
      tester,
    ) async {
      final urlWithPort = Uri.parse('https://api.product.example:8443');
      final manifest = _manifest(apiBaseUrl: urlWithPort);
      await _pump(
        tester,
        manifest,
        authBackend: FakeAuthBackend(),
        extraOverrides: [
          apiBaseUrlProvider.overrideWith(
            () => ApiBaseUrlNotifier(urlWithPort),
          ),
        ],
      );

      expect(find.text('Server: api.product.example:8443'), findsOneWidget);
    });

    testWidgets(
      'override modal validates custom URL, applies, cancels, and resets when no presets exist',
      (tester) async {
        final defaultUrl = Uri.parse('https://api.product.example');
        final manifest = _manifest(apiBaseUrl: defaultUrl);
        await _pump(
          tester,
          manifest,
          authBackend: FakeAuthBackend(),
          extraOverrides: [
            apiBaseUrlProvider.overrideWith(
              () => ApiBaseUrlNotifier(defaultUrl),
            ),
          ],
        );

        // Open override dialog.
        await tester.tap(find.byKey(const Key('login_server_url_button')));
        await tester.pumpAndSettle();
        expect(find.text('Server URL Override'), findsOneWidget);
        expect(
          find.byKey(const Key('server_url_override_field')),
          findsOneWidget,
        );

        // Invalid URL shows validation error and keeps dialog open.
        await tester.enterText(
          find.byKey(const Key('server_url_override_field')),
          'not-a-valid-url',
        );
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(
          find.text('Enter a valid http:// or https:// URL'),
          findsOneWidget,
        );

        // Valid URL applies and updates footer label.
        await tester.enterText(
          find.byKey(const Key('server_url_override_field')),
          'https://selfhosted.example',
        );
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(find.text('Server URL Override'), findsNothing);
        expect(find.text('Server: selfhosted.example'), findsOneWidget);

        // Cancel leaves the current URL unchanged.
        await tester.tap(find.byKey(const Key('login_server_url_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('server_url_override_field')),
          'https://ignored.example',
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Server: selfhosted.example'), findsOneWidget);

        // Reset restores the manifest default URL.
        await tester.tap(find.byKey(const Key('login_server_url_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        expect(find.text('Server: api.product.example'), findsOneWidget);
      },
    );

    testWidgets(
      'override modal supports named server presets and switching to Other',
      (tester) async {
        final globalUrl = Uri.parse('https://global.product.example');
        final euUrl = Uri.parse('https://eu.product.example');
        final presets = [
          ServerPreset(label: 'Global', url: globalUrl),
          ServerPreset(label: 'EU', url: euUrl),
        ];
        final manifest = _manifest(
          apiBaseUrl: globalUrl,
          serverPresets: presets,
        );
        await _pump(
          tester,
          manifest,
          authBackend: FakeAuthBackend(),
          extraOverrides: [
            apiBaseUrlProvider.overrideWith(
              () => ApiBaseUrlNotifier(globalUrl),
            ),
          ],
        );

        // Open dialog — Global preset is matched, so TextField is hidden.
        await tester.tap(find.byKey(const Key('login_server_url_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('server_preset_global')), findsOneWidget);
        expect(find.byKey(const Key('server_preset_eu')), findsOneWidget);
        expect(find.byKey(const Key('server_preset_other')), findsOneWidget);
        expect(
          find.byKey(const Key('server_url_override_field')),
          findsNothing,
        );
        expect(find.text(globalUrl.toString()), findsOneWidget);

        // Select EU preset and apply.
        await tester.tap(find.byKey(const Key('server_preset_eu')));
        await tester.pumpAndSettle();
        expect(find.text(euUrl.toString()), findsOneWidget);
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(find.text('Server: eu.product.example'), findsOneWidget);

        // Reopen, switch to Other, enter custom URL, and apply.
        await tester.tap(find.byKey(const Key('login_server_url_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('server_preset_other')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('server_url_override_field')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('server_url_override_field')),
          'https://custom.product.example',
        );
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(find.text('Server: custom.product.example'), findsOneWidget);
      },
    );

    testWidgets(
      'Telemetry & Privacy modal toggles opt-in when provider is available',
      (tester) async {
        final telemetry = await Telemetry.start(
          const TelemetryConfig(serviceName: 'test', serviceVersion: '1.0.0'),
          exporter: const NoopExporter(),
        );
        try {
          await _pump(
            tester,
            _manifest(),
            authBackend: FakeAuthBackend(),
            extraOverrides: [
              telemetryLogsAndTracesOptInProvider.overrideWith(
                () => TelemetryLogsAndTracesOptInNotifier(telemetry),
              ),
            ],
          );

          await tester.tap(
            find.byKey(const Key('login_telemetry_privacy_button')),
          );
          await tester.pumpAndSettle();
          expect(find.text('Share anonymized logs & traces'), findsOneWidget);

          var tile = tester.widget<SwitchListTile>(
            find.byKey(const Key('telemetry_opt_in_switch')),
          );
          expect(tile.value, isTrue);

          await tester.tap(find.byKey(const Key('telemetry_opt_in_switch')));
          await tester.pumpAndSettle();
          tile = tester.widget<SwitchListTile>(
            find.byKey(const Key('telemetry_opt_in_switch')),
          );
          expect(tile.value, isFalse);
          expect(telemetry.exportLogsAndTraces, isFalse);

          await tester.tap(find.text('Done'));
          await tester.pumpAndSettle();
          expect(find.text('Share anonymized logs & traces'), findsNothing);
        } finally {
          await telemetry.shutdown();
        }
      },
    );

    testWidgets(
      'Telemetry & Privacy modal degrades gracefully without opt-in provider',
      (tester) async {
        await _pump(tester, _manifest(), authBackend: FakeAuthBackend());

        await tester.tap(
          find.byKey(const Key('login_telemetry_privacy_button')),
        );
        await tester.pumpAndSettle();

        final tile = tester.widget<SwitchListTile>(
          find.byKey(const Key('telemetry_opt_in_switch')),
        );
        expect(tile.value, isTrue);
        expect(tile.onChanged, isNull);

        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(find.text('Share anonymized logs & traces'), findsNothing);
      },
    );

    test(
      'ServerPreset.forProduct builds Global, EU, Beta, and Alpha presets',
      () {
        final presets = ServerPreset.forProduct(
          domain: 'elderrms.app',
          productSlug: 'elder',
        );
        expect(presets.map((p) => p.label).toList(), [
          'Global',
          'EU',
          'Beta',
          'Alpha',
        ]);
        expect(presets.map((p) => p.url.toString()).toList(), [
          'https://app.elderrms.app',
          'https://eu-app.elderrms.app',
          'https://elder.penguintech.cloud',
          'https://elder-alpha.penguintech.cloud:8443',
        ]);
      },
    );
  });
}
