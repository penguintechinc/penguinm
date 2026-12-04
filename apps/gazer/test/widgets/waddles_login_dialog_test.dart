import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/config/constants.dart';
import 'package:gazer/l10n/app_localizations.dart';
import 'package:gazer/models/streaming_destination.dart';
import 'package:gazer/providers/waddles_provider.dart';
import 'package:gazer/services/waddles_client.dart';
import 'package:gazer/services/waddles_session_store.dart';
import 'package:gazer/widgets/waddles_login_dialog.dart';
import 'package:http/http.dart' as http;

class _MemorySessionStore implements WaddlesSessionStore {
  WaddlesSession? stored;

  @override
  Future<WaddlesSession?> read() async => stored;

  @override
  Future<void> save(WaddlesSession session) async {
    stored = session;
  }

  @override
  Future<void> clear() async {
    stored = null;
  }
}

class _FakeWaddlesClient extends WaddlesClient {
  _FakeWaddlesClient() : super(client: _NoopHttpClient());

  String? lastServerUrl;
  String? lastEmail;
  String? lastPassword;
  String? lastTenantSlug;
  WaddlesSession? loginResult;
  Object? loginError;

  @override
  Future<WaddlesSession> login({
    required String serverUrl,
    required String email,
    required String password,
    String? tenantSlug,
  }) async {
    lastServerUrl = serverUrl;
    lastEmail = email;
    lastPassword = password;
    lastTenantSlug = tenantSlug;
    final Object? error = loginError;
    if (error != null) throw error;
    return loginResult ??
        WaddlesSession(
          serverUrl: serverUrl,
          token: 'jwt-test-token',
          userId: 'user-1',
          displayName: 'alice',
          tenantSlug: tenantSlug,
        );
  }
}

class _NoopHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    throw UnimplementedError('unexpected real HTTP call');
  }
}

void main() {
  late _MemorySessionStore store;
  late _FakeWaddlesClient client;

  setUp(() {
    store = _MemorySessionStore();
    client = _FakeWaddlesClient();
  });

  Future<WaddlesSession?> openDialog(
    WidgetTester tester, {
    String? initialServerUrl,
  }) async {
    WaddlesSession? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          waddlesSessionStoreProvider.overrideWithValue(store),
          waddlesClientProvider.overrideWithValue(client),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (BuildContext context) => Scaffold(
              body: ElevatedButton(
                key: const Key('openLogin'),
                onPressed: () async {
                  result = await showWaddlesLoginDialog(
                    context,
                    initialServerUrl: initialServerUrl,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('openLogin')));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('defaults to Prod preset, obscures password, and reveals it', (
    WidgetTester tester,
  ) async {
    await openDialog(tester);

    final TextField urlField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('waddlesServerUrlField')),
        matching: find.byType(TextField),
      ),
    );
    expect(urlField.controller!.text, kWaddlesDefaultUrl);

    TextField passwordField() => tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('waddlesPasswordField')),
        matching: find.byType(TextField),
      ),
    );
    expect(passwordField().obscureText, isTrue);

    await tester.tap(find.byKey(const Key('waddlesPasswordRevealButton')));
    await tester.pump();
    expect(passwordField().obscureText, isFalse);

    await tester.tap(find.byKey(const Key('waddlesPresetBeta')));
    await tester.pump();
    expect(urlField.controller!.text, kWaddlesBetaUrl);
    expect(
      urlField.controller!.selection,
      const TextSelection.collapsed(offset: kWaddlesBetaUrl.length),
    );

    await tester.tap(find.byKey(const Key('waddlesPresetAlpha')));
    await tester.pump();
    expect(urlField.controller!.text, kWaddlesAlphaUrl);
    expect(kWaddlesAlphaUrl, 'https://waddles-alpha.penguintech.cloud:8443');
    expect(
      urlField.controller!.selection,
      const TextSelection.collapsed(offset: kWaddlesAlphaUrl.length),
    );

    await tester.tap(find.byKey(const Key('waddlesLoginCancelButton')));
    await tester.pumpAndSettle();
    expect(find.byType(WaddlesLoginDialog), findsNothing);
  });

  testWidgets(
    'validates https server URL inline and required credentials locally',
    (WidgetTester tester) async {
      await openDialog(tester);

      await tester.enterText(
        find.byKey(const Key('waddlesServerUrlField')),
        'http://insecure.example.com',
      );
      await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
      await tester.pump();
      final TextField invalidField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('waddlesServerUrlField')),
          matching: find.byType(TextField),
        ),
      );
      expect(
        invalidField.decoration?.errorText,
        'Enter a valid https:// server URL.',
      );
      expect(find.text('Enter a valid https:// server URL.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('waddlesPresetProd')));
      await tester.pump();
      final TextField clearedField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('waddlesServerUrlField')),
          matching: find.byType(TextField),
        ),
      );
      expect(clearedField.decoration?.errorText, isNull);
      await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
      await tester.pump();
      expect(find.text('Enter both email and password.'), findsOneWidget);
    },
  );

  testWidgets('bare host without scheme submits normalized https:// URL', (
    WidgetTester tester,
  ) async {
    await openDialog(tester);

    await tester.enterText(
      find.byKey(const Key('waddlesServerUrlField')),
      'waddles-alpha.penguintech.cloud:8443',
    );
    await tester.enterText(
      find.byKey(const Key('waddlesEmailField')),
      'alice@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('waddlesPasswordField')),
      'hunter2',
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();

    expect(find.byType(WaddlesLoginDialog), findsNothing);
    expect(
      client.lastServerUrl,
      'https://waddles-alpha.penguintech.cloud:8443',
    );
  });

  testWidgets(
    'submits credentials with optional tenant slug and saves session',
    (WidgetTester tester) async {
      await openDialog(tester);

      await tester.enterText(
        find.byKey(const Key('waddlesEmailField')),
        'alice@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('waddlesPasswordField')),
        'hunter2',
      );
      await tester.enterText(
        find.byKey(const Key('waddlesTenantSlugField')),
        'acme',
      );
      await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
      await tester.pumpAndSettle();

      expect(find.byType(WaddlesLoginDialog), findsNothing);
      expect(client.lastServerUrl, kWaddlesDefaultUrl);
      expect(client.lastEmail, 'alice@example.com');
      expect(client.lastPassword, 'hunter2');
      expect(client.lastTenantSlug, 'acme');
      expect(store.stored?.userId, 'user-1');
    },
  );

  testWidgets('maps auth, verification, network, and generic errors cleanly', (
    WidgetTester tester,
  ) async {
    await openDialog(tester);

    await tester.enterText(
      find.byKey(const Key('waddlesEmailField')),
      'alice@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('waddlesPasswordField')),
      'wrong',
    );

    client.loginError = const WaddlesAuthException(
      WaddlesAuthErrorKind.invalidServerUrl,
      'bad server',
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid https:// server URL.'), findsOneWidget);

    client.loginError = const WaddlesAuthException(
      WaddlesAuthErrorKind.invalidCredentials,
      'secret raw server message',
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(find.text('Invalid email or password.'), findsOneWidget);
    expect(find.textContaining('secret raw'), findsNothing);

    client.loginError = const WaddlesAuthException(
      WaddlesAuthErrorKind.emailVerificationRequired,
      'verify',
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text('Verify your Waddles email address before signing in.'),
      findsOneWidget,
    );

    client.loginError = const WaddlesApiException(
      'timed out',
      kind: WaddlesApiErrorKind.timeout,
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Connection timed out while contacting Waddles. Check the server URL and network.',
      ),
      findsOneWidget,
    );

    client.loginError = const WaddlesApiException(
      'bad cert',
      kind: WaddlesApiErrorKind.tlsError,
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Secure connection (TLS) failed. Check the server URL and certificate.',
      ),
      findsOneWidget,
    );

    client.loginError = const WaddlesApiException(
      'offline',
      kind: WaddlesApiErrorKind.networkUnreachable,
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Could not reach the Waddles server. Check the server URL and internet connection.',
      ),
      findsOneWidget,
    );

    client.loginError = const WaddlesApiException(
      '<html>cf</html>',
      kind: WaddlesApiErrorKind.accessBlocked,
      statusCode: 403,
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Access blocked by server or firewall (HTTP 403). Check Cloudflare Access or network permissions.',
      ),
      findsOneWidget,
    );

    client.loginError = const WaddlesApiException(
      'missing',
      kind: WaddlesApiErrorKind.endpointNotFound,
      statusCode: 404,
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Waddles API was not found at this URL (HTTP 404). Check the server URL.',
      ),
      findsOneWidget,
    );

    client.loginError = const WaddlesApiException(
      'slow down',
      kind: WaddlesApiErrorKind.rateLimited,
      statusCode: 429,
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text('Too many requests (HTTP 429). Wait a moment and try again.'),
      findsOneWidget,
    );

    client.loginError = const WaddlesApiException(
      'server boom',
      kind: WaddlesApiErrorKind.serverUnavailable,
      statusCode: 503,
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Waddles server is temporarily unavailable (HTTP 503). Try again later.',
      ),
      findsOneWidget,
    );

    client.loginError = const WaddlesApiException(
      'bad payload',
      statusCode: 418,
    );
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Unexpected response from Waddles (HTTP 418). Please try again.',
      ),
      findsOneWidget,
    );

    client.loginError = StateError('unexpected');
    await tester.tap(find.byKey(const Key('waddlesLoginSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not sign in to Waddles. Please try again.'),
      findsOneWidget,
    );
  });
}
