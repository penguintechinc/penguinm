import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/ui.dart';
import 'features/home/home_module.dart';

/// Semantic version for {{display_name}}, kept in sync with `pubspec.yaml`.
const String appVersion = '0.1.0';

/// Builds the [AppManifest] by resolving [AppConfig] from build-time
/// `--dart-define` values (`AppConfig.fromEnvironment`).
AppManifest buildManifest() => buildManifestFor(
  config: AppConfig.fromEnvironment(
    productKey: '{{product_key}}',
    appVersion: appVersion,
  ),
);

/// Builds the [AppManifest] for {{display_name}} from an explicit [config] so
/// tests can exercise manifest wiring without `--dart-define` environment flags.
AppManifest buildManifestFor({required AppConfig config}) {
  return AppManifest(
    productKey: config.productKey,
    appName: '{{name}}',
    appVersion: appVersion,
    config: config,
    auth: const AuthConfig.password(
      loginPath: '/api/v1/auth/login',
      refreshPath: '/api/v1/auth/refresh',
      logoutPath: '/api/v1/auth/logout',
      profilePath: '/api/v1/auth/me',
      mfa: true,
    ),
    brand: const AppBrand(displayName: '{{display_name}}'),
    features: const [HomeModule()],
    serverPresets: ServerPreset.forProduct(
      domain: '{{product_key}}.app',
      productSlug: '{{product_key}}',
    ),
    applicationId: 'io.penguintech.{{name}}',
  );
}
