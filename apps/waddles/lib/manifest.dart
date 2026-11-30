import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';
import 'features/activity/activity_module.dart';
import 'features/chat/chat_module.dart';
import 'features/communities/communities_module.dart';
import 'features/forums/forums_module.dart';
import 'features/leaderboard/leaderboard_module.dart';
import 'features/profile/profile_module.dart';
import 'features/voice/voice_module.dart';

/// Semantic version for Waddles, kept in sync with `pubspec.yaml`.
const String appVersion = '0.1.0';

/// Builds the [AppManifest] by resolving [AppConfig] from build-time
/// `--dart-define` values (`AppConfig.fromEnvironment`).
AppManifest buildManifest() => buildManifestFor(
  config: AppConfig.fromEnvironment(
    productKey: 'waddlebot',
    appVersion: appVersion,
  ),
);

/// Builds the [AppManifest] for Waddles from an explicit [config] so tests
/// can exercise manifest wiring without `--dart-define` environment flags.
AppManifest buildManifestFor({required AppConfig config}) {
  return AppManifest(
    productKey: config.productKey,
    appName: 'waddles',
    appVersion: appVersion,
    config: config,
    auth: AuthConfig.hosted(
      issuer: config.apiBaseUrl,
      clientId: const String.fromEnvironment(
        'OAUTH_CLIENT_ID',
        defaultValue: 'io.penguintech.waddles',
      ),
      redirectUri: const String.fromEnvironment(
        'OAUTH_REDIRECT_URI',
        defaultValue: 'io.penguintech.waddles.dev://oauth/callback',
      ),
    ),
    brand: const AppBrand(displayName: 'Waddles'),
    features: [
      CommunitiesModule(),
      ChatModule(),
      ForumsModule(),
      VoiceModule(),
      ActivityModule(),
      LeaderboardModule(),
      ProfileModule(),
    ],
    applicationId: 'io.penguintech.waddles',
  );
}
