import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/ui.dart';
import 'features/home/home_module.dart';
import 'features/offline_demo/offline_demo_module.dart';

/// Builds the app manifest with product config, auth, and features.
AppManifest buildManifest() {
  final config = AppConfig.fromEnvironment(
    productKey: 'penguinm',
    appVersion: '0.1.0',
  );

  return AppManifest(
    productKey: 'penguinm',
    appName: 'penguin_reference',
    appVersion: '0.1.0',
    config: config,
    auth: AuthConfig.hosted(
      issuer: config.apiBaseUrl,
      clientId: String.fromEnvironment(
        'OAUTH_CLIENT_ID',
        defaultValue: 'io.penguintech.penguin_reference',
      ),
      redirectUri: String.fromEnvironment(
        'OAUTH_REDIRECT_URI',
        defaultValue: 'io.penguintech.penguin_reference.dev://oauth/callback',
      ),
    ),
    brand: const AppBrand(displayName: 'Penguin Reference'),
    features: const [HomeModule(), OfflineDemoModule()],
    // RASP is always-on by default (minAndroidSdk 24 matches the platform
    // convention's `minSdk = 24`); the `penguin_reference.disable-rasp`
    // PostHog flag is the runtime kill switch — see docs/RASP.md.
    raspPolicy: const RaspPolicy(),
    serverPresets: ServerPreset.forProduct(
      domain: 'penguinm.app',
      productSlug: 'penguinm',
    ),
  );
}
