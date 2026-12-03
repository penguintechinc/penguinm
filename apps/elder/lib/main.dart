import 'package:flutter/widgets.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';

import 'features/auth/elder_portal_auth_backend.dart';
import 'manifest.dart';

/// Builds Elder's [ShellServices] wiring [ElderPortalAuthBackend] against
/// [manifest]'s configured API base URL so `authBackendProvider` and
/// `elderPortalAuthBackendProvider` share the same instance.
ShellServices buildElderShellServices(AppManifest manifest) {
  final authBackend = ElderPortalAuthBackend(
    apiBaseUrl: manifest.config.apiBaseUrl,
  );
  return ShellServices(authBackend: authBackend);
}

/// Entry point — builds Elder's [AppManifest] and wires
/// [ElderPortalAuthBackend] into [runPenguinApp].
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final manifest = buildManifest();
  await runPenguinApp(manifest, services: buildElderShellServices(manifest));
}
