import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/ui.dart';

import 'feature_module.dart';
import 'sibling_apps.dart';

/// Named server environment preset shown in the login screen's Server URL
/// override modal alongside the "Other" self-hosted option.
class ServerPreset {
  /// Creates a [ServerPreset] with a short [label] and [url].
  const ServerPreset({required this.label, required this.url});

  /// Standard PenguinTech server presets for a product hosted at [domain]
  /// (e.g. `waddles.app`) with internal slug [productSlug] (e.g. `waddles`):
  /// Global (`https://app.<domain>`), EU (`https://eu-app.<domain>`),
  /// Beta (`https://<productSlug>.penguintech.cloud`), and
  /// Alpha (`https://<productSlug>-alpha.penguintech.cloud:8443`).
  static List<ServerPreset> forProduct({
    required String domain,
    required String productSlug,
  }) => [
    ServerPreset(label: 'Global', url: Uri.parse('https://app.$domain')),
    ServerPreset(label: 'EU', url: Uri.parse('https://eu-app.$domain')),
    ServerPreset(
      label: 'Beta',
      url: Uri.parse('https://$productSlug.penguintech.cloud'),
    ),
    ServerPreset(
      label: 'Alpha',
      url: Uri.parse('https://$productSlug-alpha.penguintech.cloud:8443'),
    ),
  ];

  /// Short button label (e.g. `Global`, `EU`, `Beta`, `Alpha`).
  final String label;

  /// Target API base URL for this preset.
  final Uri url;
}

/// Declarative description of one penguinm app: product identity,
/// build-time config, auth mode, feature modules, and branding — the
/// single input `runPenguinApp` needs to bootstrap and render the app.
class AppManifest {
  /// Creates an app manifest. [applicationId] is optional (falls back to
  /// [productKey] wherever an Android application id is needed, e.g. the
  /// store-URL fallback in `UpdatePrompt`) — set it explicitly whenever an
  /// app's applicationId differs from its product key (see
  /// `penguin_core`'s `KnownApps` for the canonical id per app).
  const AppManifest({
    required this.productKey,
    required this.appName,
    required this.appVersion,
    required this.config,
    required this.auth,
    required this.features,
    this.brand = const AppBrand(),
    this.homeRoute = '/home',
    this.loginRoute = '/login',
    this.loginBuilder,
    this.extraRoutes = const [],
    this.siblings = const [],
    this.applicationId,
    this.raspPolicy = const RaspPolicy(),
    this.serverPresets = const [],
  });

  /// Backend product this app talks to; scopes feature-flag keys.
  final String productKey;

  /// Human-readable app name, shown on the login screen and console
  /// version overlay.
  final String appName;

  /// The app's own semantic version.
  final String appVersion;

  /// Build-time configuration (API base URL, telemetry/flag endpoints,
  /// deployment environment) — typically `AppConfig.fromEnvironment(...)`.
  final AppConfig config;

  /// How this app authenticates — hosted browser login (default) or the
  /// transitional in-app password form.
  final AuthConfig auth;

  /// The feature modules this app is composed of.
  final List<FeatureModule> features;

  /// Name/logo/optional seed colour only — every app uses `PenguinTheme`
  /// unchanged (one UX across the roster).
  final AppBrand brand;

  /// Route path the router lands authenticated users on.
  final String homeRoute;

  /// Route path the router lands unauthenticated users on.
  final String loginRoute;

  /// Overrides the login screen; defaults to `HostedLoginScreen` unless
  /// [auth] is `AuthConfig.password`, in which case the default wraps
  /// flutter_libs `LoginPageBuilder` instead.
  final Widget Function(BuildContext, WidgetRef)? loginBuilder;

  /// Additional top-level routes outside the authenticated shell (e.g. a
  /// public page that needs neither auth nor chrome).
  final List<RouteBase> extraRoutes;

  /// Sibling apps this app can hand off to via `SiblingAppLauncher`.
  final List<SiblingApp> siblings;

  /// Android application id (`io.penguintech.<app>`); falls back to
  /// [productKey] when omitted.
  final String? applicationId;

  /// RASP (runtime application self-protection) policy for this app;
  /// always-on by default — see `docs/RASP.md`. Runtime opt-out via the
  /// `${productKey}.disable-rasp` kill-switch flag.
  final RaspPolicy raspPolicy;

  /// Optional named server URL presets (e.g. Global, EU, Beta, Alpha)
  /// offered as toggles in the login screen's server URL override modal.
  final List<ServerPreset> serverPresets;
}
