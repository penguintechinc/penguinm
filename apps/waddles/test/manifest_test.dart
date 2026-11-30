import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:waddles/features/activity/activity_module.dart';
import 'package:waddles/features/chat/chat_module.dart';
import 'package:waddles/features/communities/communities_module.dart';
import 'package:waddles/features/forums/forums_module.dart';
import 'package:waddles/features/leaderboard/leaderboard_module.dart';
import 'package:waddles/features/profile/profile_module.dart';
import 'package:waddles/features/voice/voice_module.dart';
import 'package:waddles/manifest.dart';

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

    test('configures hosted OIDC auth against the API base URL', () {
      final config = _config();
      final manifest = buildManifestFor(config: config);

      expect(manifest.auth, isA<HostedAuthConfig>());
      final hosted = manifest.auth as HostedAuthConfig;
      expect(hosted.issuer, config.apiBaseUrl);
      expect(hosted.clientId, 'io.penguintech.waddles');
      expect(hosted.redirectUri, 'io.penguintech.waddles.dev://oauth/callback');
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
        'waddles.community.forums',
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
    });
  });

  group('buildManifest', () {
    test('is exposed for main.dart, resolving config from the environment', () {
      expect(buildManifest, isA<Function>());
    });
  });
}
