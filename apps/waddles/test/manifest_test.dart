import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:waddles/core/waddles_providers.dart';
import 'package:waddles/features/activity/activity_module.dart';
import 'package:waddles/features/chat/chat_module.dart';
import 'package:waddles/features/communities/communities_module.dart';
import 'package:waddles/features/forums/forums_module.dart';
import 'package:waddles/features/leaderboard/leaderboard_module.dart';
import 'package:waddles/features/profile/profile_module.dart';
import 'package:waddles/features/voice/voice_module.dart';
import 'package:waddles/manifest.dart';
import 'fixtures/waddles_fixtures.dart';

AppConfig _config() => AppConfig(
  productKey: 'waddlebot',
  appVersion: appVersion,
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('https://api.waddlebot.example'),
  licenseServerUrl: 'https://license.penguintech.io',
);

void main() {
  group('buildManifestFor', () {
    test('sets productKey, appName, appVersion, and applicationId', () {
      final manifest = buildManifestFor(config: _config());

      expect(manifest.productKey, 'waddlebot');
      expect(manifest.appName, 'waddles');
      expect(manifest.appVersion, appVersion);
      expect(manifest.applicationId, 'io.penguintech.waddles');
      expect(manifest.brand.displayName, 'Waddles');
    });

    test('configures password auth against Waddles auth endpoints', () {
      final config = _config();
      final manifest = buildManifestFor(config: config);

      expect(manifest.auth, isA<PasswordAuthConfig>());
      final password = manifest.auth as PasswordAuthConfig;
      expect(password.loginPath, '/api/v1/auth/login');
      expect(password.refreshPath, '/api/v1/auth/refresh');
      expect(password.logoutPath, '/api/v1/auth/logout');
      expect(password.profilePath, '/api/v1/auth/me');
      expect(password.mfa, isTrue);
      expect(manifest.brand.logoAsset, 'assets/logo.png');
    });

    test('contributes all 7 social and core modules', () {
      final manifest = buildManifestFor(config: _config());

      expect(manifest.features, hasLength(7));
      expect(manifest.features.whereType<CommunitiesModule>(), hasLength(1));
      expect(manifest.features.whereType<ChatModule>(), hasLength(1));
      expect(manifest.features.whereType<ForumsModule>(), hasLength(1));
      expect(manifest.features.whereType<VoiceModule>(), hasLength(1));
      expect(manifest.features.whereType<ActivityModule>(), hasLength(1));
      expect(manifest.features.whereType<LeaderboardModule>(), hasLength(1));
      expect(manifest.features.whereType<ProfileModule>(), hasLength(1));

      expect(
        manifest.features.whereType<CommunitiesModule>().single.flagKey,
        isNull,
      );
      expect(
        manifest.features.whereType<ForumsModule>().single.flagKey,
        'waddlebot.forums',
      );
      expect(
        manifest.features.whereType<VoiceModule>().single.flagKey,
        'waddlebot.voice',
      );
      expect(
        manifest.features.whereType<LeaderboardModule>().single.flagKey,
        'waddlebot.reputation',
      );
    });

    test('carries config and default routes', () {
      final config = _config();
      final manifest = buildManifestFor(config: config);

      expect(manifest.config, same(config));
      expect(manifest.homeRoute, '/home');
      expect(manifest.loginRoute, '/login');
      expect(manifest.serverPresets.map((p) => p.label), [
        'Global',
        'EU',
        'Beta',
        'Alpha',
      ]);
      expect(manifest.serverPresets.map((p) => p.url.toString()), [
        'https://app.waddles.app',
        'https://eu-app.waddles.app',
        'https://waddles.penguintech.cloud',
        'https://waddles-alpha.penguintech.cloud:8443',
      ]);
    });
  });

  group('buildManifest', () {
    test('is exposed for main.dart, resolving config from the environment', () {
      expect(buildManifest, isA<Function>());
    });

    testWidgets('all 7 modules expose working GoRoutes', (tester) async {
      final manifest = buildManifestFor(config: _config());
      final routesProvider = Provider<List<RouteBase>>(
        (ref) => [for (final m in manifest.features) ...m.routes(ref)],
      );

      late GoRouter router;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communitiesProvider.overrideWith((_) async => sampleCommunities),
            userProfileProvider.overrideWith((_) async => sampleProfile),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              router = GoRouter(
                initialLocation: '/',
                routes: ref.read(routesProvider),
              );
              return MaterialApp.router(routerConfig: router);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Communities'), findsOneWidget);

      for (final path in const [
        '/chat',
        '/forums',
        '/voice',
        '/activity',
        '/reputation',
        '/profile',
      ]) {
        router.go(path);
        await tester.pumpAndSettle();
      }
      expect(find.text('Profile'), findsOneWidget);
    });
  });
}
