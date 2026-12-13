import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/ui.dart';
import 'features/home/home_module.dart';

/// Semantic version for Tobogganing Connect, kept in sync with `pubspec.yaml`.
const String appVersion = '0.1.0';

/// Builds the [AppManifest] by resolving [AppConfig] from build-time
/// `--dart-define` values (`AppConfig.fromEnvironment`).
AppManifest buildManifest() => buildManifestFor(
  config: AppConfig.fromEnvironment(
    productKey: 'tobogganing',
    appVersion: appVersion,
  ),
);

/// Builds the [AppManifest] for Tobogganing Connect from an explicit [config] so tests
/// can exercise manifest wiring without `--dart-define` environment flags.
AppManifest buildManifestFor({required AppConfig config}) {
  return AppManifest(
    productKey: config.productKey,
    appName: 'tobogganing_connect',
    appVersion: appVersion,
    config: config,
    auth: AuthConfig.hosted(
      issuer: config.apiBaseUrl,
      clientId: const String.fromEnvironment(
        'OAUTH_CLIENT_ID',
        defaultValue: 'io.penguintech.tobogganing_connect',
      ),
      redirectUri: const String.fromEnvironment(
        'OAUTH_REDIRECT_URI',
        defaultValue: 'io.penguintech.tobogganing_connect.dev://oauth/callback',
      ),
    ),
    brand: const AppBrand(displayName: 'Tobogganing Connect'),
    features: const [HomeModule()],
    serverPresets: ServerPreset.forProduct(
      domain: 'tobogganing.app',
      productSlug: 'tobogganing',
    ),
    applicationId: 'io.penguintech.tobogganing_connect',
  );
}
