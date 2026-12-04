import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:waddlebot/features/bot_controls/bot_controls_module.dart';
import 'package:waddlebot/features/combined_chat/combined_chat_module.dart';
import 'package:waddlebot/features/live_ops/live_ops_module.dart';
import 'package:waddlebot/features/moderation/moderation_module.dart';
import 'package:waddlebot/features/staff_chat/staff_chat_module.dart';
import 'package:waddlebot/manifest.dart';

void main() {
  group('buildManifestFor', () {
    final config = AppConfig(
      productKey: 'waddlebot',
      appVersion: appVersion,
      environment: PenguinEnvironment.prealpha,
      apiBaseUrl: Uri.parse('http://10.0.2.2:5000'),
      licenseServerUrl: 'https://license.penguintech.io',
    );

    test('buildManifest throws ArgumentError when API_BASE_URL is unset', () {
      expect(buildManifest, throwsArgumentError);
    });

    test('exposes WaddleBot identity, routes, and hosted auth', () {
      final manifest = buildManifestFor(config: config);

      expect(manifest.productKey, 'waddlebot');
      expect(manifest.appName, 'waddlebot');
      expect(manifest.appVersion, '0.1.0');
      expect(manifest.applicationId, 'io.penguintech.waddlebot');
      expect(manifest.brand.displayName, 'WaddleBot');
      expect(manifest.homeRoute, '/live');
      expect(manifest.loginRoute, '/login');
      expect(manifest.auth, isA<HostedAuthConfig>());
    });

    test('registers all 5 feature modules with expected flag keys', () {
      final manifest = buildManifestFor(config: config);

      expect(manifest.features, hasLength(5));
      expect(manifest.features[0], isA<LiveOpsModule>());
      expect(manifest.features[1], isA<CombinedChatModule>());
      expect(manifest.features[2], isA<ModerationModule>());
      expect(manifest.features[3], isA<StaffChatModule>());
      expect(manifest.features[4], isA<BotControlsModule>());

      expect(manifest.features.first.flagKey, isNull);
      for (final module in manifest.features.skip(1)) {
        expect(
          module.flagKey,
          startsWith('waddlebot.'),
          reason: '${module.id} must be gated behind a waddlebot.* flag',
        );
      }
    });

    test('registers gazer, waddles, and ruffled siblings', () {
      final manifest = buildManifestFor(config: config);

      expect(manifest.siblings, hasLength(3));
      expect(
        manifest.siblings.map((s) => s.id).toList(),
        equals(['gazer', 'waddles', 'ruffled']),
      );
      expect(
        manifest.siblings.map((s) => s.applicationId).toList(),
        equals([
          'io.penguintech.gazer',
          'io.penguintech.waddles',
          'io.penguintech.ruffled',
        ]),
      );
    });
  });
}
