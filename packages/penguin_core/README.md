# penguin_core

The single penguinm core package. One import surface, one version, one pub
dependency for every app: `package:penguin_core/penguin_core.dart` (barrel) or a
narrow area library `package:penguin_core/<area>.dart`.

| Area library | Contents |
|--------------|----------|
| `contracts.dart` | `AppConfig`, `Result`/`Failure`, `PenguinLogger`, `Clock`, `TokenProvider`, `MetricsSink`/`TraceSink`, `RaspEngine` — no third-party deps beyond Flutter |
| `state.dart` | Riverpod wiring: `AppConfigController`, `KeyValueStore`, shared clock/logger/sink providers |
| `api.dart` | `PenguinApiClient` + middleware |
| `auth.dart` | `AuthController`, sessions, hosted login |
| `flags.dart` | feature flags + license tier |
| `offline.dart` | connectivity, offline store, sync queue |
| `rasp.dart` | RASP guard + freerasp engine (always-on; `{product}.disable-rasp` kill switch) |
| `telemetry.dart` | OTel logs/metrics/traces + OTLP exporter |
| `ui.dart` | theme, adaptive layout, state views |
| `update.dart` | update checker + prompt |
| `widgets.dart` | Elder widgets (forms, login, sidebar, consent) |

Source lives in `lib/src/<area>/`, tests in `test/<area>/`.

## contracts

`AppConfig`, `Result`/`Failure`, `PenguinLogger`/`LogSanitizer`, `Clock`, and
the cross-cutting interfaces implemented elsewhere: `TokenProvider`,
`MetricsSink`, `TraceSink`. No penguin path dependencies — every other
package depends on this one, never the reverse. See spec §4.2.

## api

`PenguinApiClient`: `package:http`-based client with `AuthClient`,
`RetryClient`, `TraceClient` and `SanitizedLogClient` middleware layers,
`RetryPolicy`, and `fetchClientVersion()`. No `dio` (PRC publisher, see
`general.md` Supply Chain). See spec §4.4.

## auth

`AuthController` (implements `TokenProvider`), `Session`, `JwtClaims`,
`HostedLoginBackend` (`flutter_appauth`), `PasswordAuthBackend`, `SessionStore`
(`flutter_secure_storage` only — tokens never touch plaintext), and
`authRedirect` for `go_router`. See spec §4.5.

## flags

`FeatureFlags`: `PostHogFlagSource` + `PenguinLicenseSource` (license tier),
`FlagCache` (offline-safe), `FeatureGate` widget. Bypass is domain-based only
(`AppConfig.isLicenseBypassDomain`); unreachable → cached value, never a
crash. See spec §4.6, `critical-rules.md` Feature Flags & License Tiers.

## License server endpoints used

- `POST <posthogHost>/decide?v=3` — PostHog flag evaluation (`PostHogFlagSource`).
  Body: `{api_key, distinct_id, person_properties}`; reads the response's
  `featureFlags` map.
- `POST <licenseServerUrl>/api/v2/validate` — license tier validation
  (`PenguinLicenseSource`). Body: `{productKey, licenseKey?, installationId}`;
  reads `tier`, `expiresAt`, `features` from the response. See the
  `integrating-license-server` skill for the full endpoint reference.

## Additions beyond spec §4.6

- `flagChangesProvider` (`lib/src/providers.dart`) — a `StreamProvider<void>`
  over `FeatureFlags.changes`, not shown in the spec's class snippet.
  `FeatureGate` needs a Riverpod provider to `ref.watch` (rather than
  `ref.listen`, which does not trigger a widget rebuild) so it reacts to
  `FeatureFlags.refresh()` changing flags or tier.

## offline

`ConnectivityMonitor`, `OfflineStore`/`SqliteOfflineStore` (raw parameterised
`package:sqlite3` SQL — no `drift`, no codegen), `SyncQueue` with dead-letter
surfacing, `ConnectivityBanner`, `StaleDataChip`. See spec §4.7.

## telemetry

`Telemetry`, `Meter`/`Tracer`, and `OtlpHttpJsonExporter` — OpenTelemetry
logs/metrics/traces shipped to an env-configurable OTLP endpoint, never a
hardcoded vendor URL. Implements `MetricsSink`/`TraceSink` from
`penguin_core`. See spec §4.3.

## ui

`PenguinTheme`, `FormFactor`, `ResponsiveScaffold`, `AdaptiveLayout`,
`ErrorView`/`LoadingView`/`EmptyView`. Wraps `widgets`' "Elder" widgets
so they share one theme. Golden tests at phone/tablet/expanded sizes. See
spec §4.9.

## update

`UpdateChecker` (compares `ClientVersionInfo` via `pub_semver`, 5s timeout,
never throws) and `UpdatePrompt` (`url_launcher` to the store or
`market://details`). See spec §4.8.

## widgets

Shared Flutter widgets for Penguin Tech applications, built with the Elder dark theme.

## Scope

This package provides:

- Shared UI components (forms, login page, sidebar, version logging)
- Auth flows: email/password, OAuth2 (with PKCE), OIDC (with discovery),
  SAML, MFA, CAPTCHA (ALTCHA proof-of-work)
- Secure token storage via `TokenStorage` (Keychain/Keystore-backed,
  wraps `flutter_secure_storage`)

This package does **not** (yet) provide:

- A license entitlement client (`license.penguintech.io` integration)
- An analytics client

Both are tracked as follow-up work — do not assume they exist based on
descriptions elsewhere; only what's documented here and exported from
`flutter_libs.dart` is implemented.

## Platform Support

**Supported: mobile (iOS, Android) and desktop (macOS, Windows, Linux)** —
the PenguinTech Flutter house targets (see `client-flutter.md`).

**Not supported: Flutter web.** `saml_utils.dart` uses `dart:io`'s
`ZLibCodec` to DEFLATE-compress the SAML `AuthnRequest` per the HTTP-Redirect
binding spec, and `dart:io` does not compile for the web target. Because
`saml_utils.dart` is re-exported from the top-level `flutter_libs.dart`
barrel, **importing `package:penguin_core/widgets.dart` at all breaks
web builds**, not just apps that use the SAML login flow. If web support
becomes a requirement, `saml_utils.dart`'s DEFLATE step needs a
conditional-import split (`dart:io` vs. a pure-Dart implementation, e.g. via
the `archive` package) before this package can be used from a web target.

## Components

### FormModalBuilder

Modal form dialogs with tabbed layouts, 18 field types, validation, and file upload.

```dart
FormModalBuilder.show(
  context: context,
  title: 'Create User',
  fields: [
    FormFieldConfig(name: 'name', label: 'Name', type: FormFieldType.text, required: true),
    FormFieldConfig(name: 'email', label: 'Email', type: FormFieldType.email, required: true),
    FormFieldConfig(name: 'role', label: 'Role', type: FormFieldType.select, options: [
      FormFieldOption(label: 'Admin', value: 'admin'),
      FormFieldOption(label: 'User', value: 'user'),
    ]),
  ],
  onSubmit: (values) async {
    await api.createUser(values);
  },
);
```

### FormBuilder

Inline and modal forms with controller-based state management.

### LoginPageBuilder

Full-featured login page with social login, MFA, CAPTCHA, and GDPR consent.

```dart
LoginPageBuilder(
  apiConfig: LoginApiConfig(loginUrl: 'https://api.example.com/auth/login'),
  branding: BrandingConfig(appName: 'My App', tagline: 'Welcome back'),
  socialProviders: [
    BuiltInOAuth2Provider(
      provider: BuiltInProviderType.google,
      clientId: 'your-client-id',
      redirectUri: 'https://example.com/callback',
    ),
  ],
  onLoginSuccess: (response) => Navigator.pushReplacementNamed(context, '/home'),
);
```

Pass `tokenStorage: TokenStorage()` to persist the access/refresh tokens to
platform-secure storage automatically on a successful login. This widget has
no logout UI — call `tokenStorage.clear()` yourself wherever your app
implements logout.

For social/SSO login, `buildOAuth2Url`/`buildCustomOAuth2Url`/`buildOIDCUrl`
return an `OAuth2AuthorizationRequest` (`url`, `state`, `codeVerifier`), and
`initiateSAMLLogin` returns a `SAMLLoginRequest` (`url`, `relayState`).
Retain `state`/`relayState`/`codeVerifier` (e.g. via
`LoginPageBuilder.onSocialLoginInitiated`) and validate the callback's
returned `state`/`RelayState` with `isValidCallbackState` before exchanging
the authorization code or accepting a SAML response.

### SidebarMenu

Collapsible navigation sidebar with role-based item filtering.

```dart
SidebarMenu(
  categories: [
    MenuCategory(header: 'Main', items: [
      MenuItem(name: 'Dashboard', href: '/dashboard', icon: Icons.dashboard),
      MenuItem(name: 'Settings', href: '/settings', icon: Icons.settings),
    ]),
  ],
  activePath: '/dashboard',
  onNavigate: (href) => Navigator.pushNamed(context, href),
);
```

### ConsoleVersion

Version logging widget that logs build info to the developer console.

```dart
ConsoleVersion(
  version: 'v1.2.3.1234567890',
  appName: 'My App',
);
```

## Installation

`widgets` is a workspace member of the `penguinm` pub workspace — apps
depend on it via a relative path dependency, resolved as part of the
workspace's single pub resolution:

```yaml
dependencies:
  flutter_libs:
    path: ../../packages/penguin_core
```

## Elder Theme

All components use the Elder dark theme by default, featuring slate and amber colors. Customize via color config classes:

- `FormColorConfig` — Form modal colors (30+ properties)
- `LoginColorConfig` — Login page colors (30+ properties)
- `SidebarColorConfig` — Sidebar colors (13 properties)
- `ElderThemeData` — Global theme extension

## License

MIT — See [LICENSE](LICENSE) for details.
