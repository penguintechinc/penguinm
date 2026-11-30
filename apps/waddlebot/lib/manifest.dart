import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'features/bot_controls/bot_controls_module.dart';
import 'features/combined_chat/combined_chat_module.dart';
import 'features/live_ops/live_ops_module.dart';
import 'features/moderation/moderation_module.dart';
import 'features/staff_chat/staff_chat_module.dart';

/// Semantic version of the WaddleBot mobile application.
const String appVersion = '0.1.0';

/// Builds the app manifest from compile-time `--dart-define` environment
/// configuration.
AppManifest buildManifest() {
  return buildManifestFor(
    config: AppConfig.fromEnvironment(
      productKey: 'waddlebot',
      appVersion: appVersion,
    ),
  );
}

/// Builds the app manifest for an explicit [config] (used by tests and
/// non-standard entry points).
AppManifest buildManifestFor({required AppConfig config}) {
  return AppManifest(
    productKey: config.productKey,
    appName: 'waddlebot',
    appVersion: appVersion,
    config: config,
    auth: AuthConfig.hosted(
      issuer: config.apiBaseUrl,
      clientId: const String.fromEnvironment(
        'OAUTH_CLIENT_ID',
        defaultValue: 'io.penguintech.waddlebot',
      ),
      redirectUri: const String.fromEnvironment(
        'OAUTH_REDIRECT_URI',
        defaultValue: 'io.penguintech.waddlebot.dev://oauth/callback',
      ),
    ),
    brand: const AppBrand(displayName: 'WaddleBot'),
    homeRoute: '/live',
    applicationId: 'io.penguintech.waddlebot',
    features: [
      LiveOpsModule(),
      const CombinedChatModule(),
      ModerationModule(),
      const StaffChatModule(),
      const BotControlsModule(),
    ],
    siblings: const [
      SiblingApp(
        id: 'gazer',
        displayName: 'Gazer',
        applicationId: 'io.penguintech.gazer',
        scheme: 'io.penguintech.gazer',
      ),
      SiblingApp(
        id: 'waddles',
        displayName: 'Waddles',
        applicationId: 'io.penguintech.waddles',
        scheme: 'io.penguintech.waddles',
      ),
      SiblingApp(
        id: 'ruffled',
        displayName: 'Ruffled',
        applicationId: 'io.penguintech.ruffled',
        scheme: 'io.penguintech.ruffled',
      ),
    ],
  );
}
