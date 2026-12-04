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
    auth: const AuthConfig.password(
      loginPath: '/api/v1/auth/login',
      refreshPath: '/api/v1/auth/refresh',
      logoutPath: '/api/v1/auth/logout',
      profilePath: '/api/v1/auth/me',
      mfa: true,
    ),
    brand: const AppBrand(displayName: 'Waddles', logoAsset: 'assets/logo.png'),
    features: [
      CommunitiesModule(),
      ChatModule(),
      ForumsModule(),
      VoiceModule(),
      ActivityModule(),
      LeaderboardModule(),
      ProfileModule(),
    ],
    serverPresets: [
      ServerPreset(label: 'Global', url: Uri.parse('https://app.waddles.app')),
      ServerPreset(label: 'EU', url: Uri.parse('https://eu-app.waddles.app')),
      ServerPreset(
        label: 'Beta',
        url: Uri.parse('https://waddles.penguintech.cloud'),
      ),
      ServerPreset(
        label: 'Alpha',
        url: Uri.parse('https://waddles-alpha.penguintech.cloud:8443'),
      ),
    ],
    applicationId: 'io.penguintech.waddles',
  );
}
