import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/ui.dart';

import 'features/ai/ai_module.dart';
import 'features/auth/elder_login_screen.dart';
import 'features/auth/elder_portal_auth_backend.dart';
import 'features/lookup/lookup_module.dart';
import 'features/oncall/oncall_module.dart';
import 'features/tickets/tickets_module.dart';

/// Semantic version for Elder, kept in sync with `pubspec.yaml`.
const String appVersion = '0.1.0';

/// Builds the [AppManifest] by resolving [AppConfig] from build-time
/// `--dart-define` values (`AppConfig.fromEnvironment`).
AppManifest buildManifest() => buildManifestFor(
  config: AppConfig.fromEnvironment(
    productKey: 'elder',
    appVersion: appVersion,
  ),
);

/// Builds the [AppManifest] for Elder from an explicit [config] so tests
/// can exercise manifest wiring without `--dart-define` environment flags.
AppManifest buildManifestFor({required AppConfig config}) {
  return AppManifest(
    productKey: config.productKey,
    appName: 'Elder',
    appVersion: appVersion,
    config: config,
    auth: const AuthConfig.password(
      loginPath: ElderPortalAuthBackend.loginPath,
      refreshPath: ElderPortalAuthBackend.refreshPath,
      logoutPath: ElderPortalAuthBackend.logoutPath,
      profilePath: ElderPortalAuthBackend.mePath,
      mfa: true,
    ),
    brand: const AppBrand(displayName: 'Elder'),
    homeRoute: '/oncall',
    features: const [
      OnCallModule(),
      TicketsModule(),
      AiModule(),
      LookupModule(),
    ],
    serverPresets: ServerPreset.forProduct(
      domain: 'elderrms.app',
      productSlug: 'elder',
    ),
    applicationId: 'io.penguintech.elder',
    loginBuilder: (context, ref) => const ElderLoginScreen(appName: 'Elder'),
  );
}
