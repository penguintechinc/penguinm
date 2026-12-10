import 'package:elder/features/ai/ai_module.dart';
import 'package:elder/features/auth/elder_login_screen.dart';
import 'package:elder/features/lookup/lookup_module.dart';
import 'package:elder/features/oncall/oncall_module.dart';
import 'package:elder/features/tickets/tickets_module.dart';
import 'package:elder/manifest.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';

AppConfig _config() => AppConfig(
  productKey: 'elder',
  appVersion: appVersion,
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('https://api.elder.example'),
  licenseServerUrl: 'https://license.penguintech.io',
);

void main() {
  group('buildManifestFor', () {
    test('sets productKey, appName, appVersion, brand, and applicationId', () {
      final manifest = buildManifestFor(config: _config());

      expect(manifest.productKey, 'elder');
      expect(manifest.appName, 'Elder');
      expect(manifest.appVersion, appVersion);
      expect(manifest.applicationId, 'io.penguintech.elder');
      expect(manifest.brand.displayName, 'Elder');
    });

    test('configures password portal auth with MFA enabled', () {
      final config = _config();
      final manifest = buildManifestFor(config: config);

      expect(manifest.auth, isA<PasswordAuthConfig>());
      final password = manifest.auth as PasswordAuthConfig;
      expect(password.loginPath, '/api/v1/portal-auth/login');
      expect(password.refreshPath, '/api/v1/portal-auth/refresh');
      expect(password.logoutPath, '/api/v1/portal-auth/logout');
      expect(password.profilePath, '/api/v1/portal-auth/me');
      expect(password.mfa, isTrue);
    });

    test(
      'registers OnCall, Tickets, Ai, and Lookup feature modules in order',
      () {
        final manifest = buildManifestFor(config: _config());

        expect(manifest.features, hasLength(4));
        expect(manifest.features[0], isA<OnCallModule>());
        expect(manifest.features[1], isA<TicketsModule>());
        expect(manifest.features[2], isA<AiModule>());
        expect(manifest.features[3], isA<LookupModule>());
        expect(manifest.features.map((m) => m.id).toList(), <String>[
          'oncall',
          'tickets',
          'ai',
          'lookup',
        ]);
        expect(manifest.features.every((m) => m.flagKey == null), isTrue);
      },
    );

    test('carries config and routes with homeRoute /oncall', () {
      final config = _config();
      final manifest = buildManifestFor(config: config);

      expect(manifest.config, same(config));
      expect(manifest.homeRoute, '/oncall');
      expect(manifest.loginRoute, '/login');
    });

    testWidgets('sets loginBuilder rendering ElderLoginScreen', (tester) async {
      final config = _config();
      final manifest = buildManifestFor(config: config);

      expect(manifest.loginBuilder, isNotNull);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialAppConfigProvider.overrideWithValue(config),
            keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                final widget = manifest.loginBuilder!(context, ref);
                expect(widget, isA<ElderLoginScreen>());
                final screen = widget as ElderLoginScreen;
                expect(screen.appName, 'Elder');
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
    });
  });

  group('buildManifest', () {
    test('is exposed for main.dart, resolving config from the environment', () {
      expect(buildManifest, isA<Function>());
    });
  });
}
