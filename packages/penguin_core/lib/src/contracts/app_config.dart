import 'environment.dart';

String? _nonEmpty(Map<String, String> env, String key) {
  final value = env[key]?.trim();
  if (value == null || value.isEmpty) return null;
  return value;
}

/// Immutable runtime configuration for a penguinm app: product identity,
/// API/telemetry/license endpoints, and the deployment [PenguinEnvironment].
/// Built once at startup via [AppConfig.fromEnvironment] from
/// `--dart-define` values baked in at build time (see `env/*.json` per
/// app).
class AppConfig {
  /// Creates a config directly; prefer [AppConfig.fromEnvironment] in apps.
  const AppConfig({
    required this.productKey,
    required this.appVersion,
    required this.environment,
    required this.apiBaseUrl,
    this.otlpEndpoint,
    this.otlpProtocol = _defaultOtlpProtocol,
    this.otlpHeaders = const {},
    this.posthogHost,
    this.posthogProjectKey,
    required this.licenseServerUrl,
    this.extra = const <String, String>{},
  });

  static const String _defaultEnv = 'prealpha';
  static const String _defaultOtlpProtocol = 'http/json';
  static const String _defaultLicenseServerUrl =
      'https://license.penguintech.io';

  static const List<String> _sharedBypassDomains = [
    'penguincloud.io',
    'penguintech.cloud',
  ];

  static const Map<String, List<String>> _productBypassDomains = {
    'waddlebot': ['waddles.app', 'waddlebot.app'],
    'elder': ['elderrms.app', 'elder.app'],
    'nest': ['nestdata.app'],
    'tobogganing': ['tobogganing.app'],
    'squawk': ['squawkmgr.app'],
    'waddleai': ['waddleai.app'],
    'skauswatch': ['skauswatch.app'],
    'current': ['currenturl.app'],
  };

  /// Parses configuration from a map of environment strings; throws
  /// [ArgumentError] when `API_BASE_URL` is missing or empty. All other keys
  /// are optional; missing, empty, or whitespace-only strings for optional
  /// keys collapse to null or default values.
  factory AppConfig.fromMap(
    Map<String, String> env, {
    required String productKey,
    required String appVersion,
  }) {
    final apiBaseUrlValue = _nonEmpty(env, 'API_BASE_URL');
    if (apiBaseUrlValue == null) {
      throw ArgumentError('API_BASE_URL must be provided');
    }

    final envName = _nonEmpty(env, 'PENGUIN_ENV') ?? _defaultEnv;
    final otlpEndpointValue = _nonEmpty(env, 'OTEL_EXPORTER_OTLP_ENDPOINT');
    final otlpProtocolValue =
        _nonEmpty(env, 'OTEL_EXPORTER_OTLP_PROTOCOL') ?? _defaultOtlpProtocol;
    final otlpHeadersValue = _nonEmpty(env, 'OTEL_EXPORTER_OTLP_HEADERS') ?? '';
    final posthogHostValue = _nonEmpty(env, 'POSTHOG_HOST');
    final posthogProjectKeyValue = _nonEmpty(env, 'POSTHOG_PROJECT_KEY');
    final licenseServerUrlValue =
        _nonEmpty(env, 'LICENSE_SERVER_URL') ?? _defaultLicenseServerUrl;

    Uri? apiBaseUrl;
    try {
      apiBaseUrl = Uri.parse(apiBaseUrlValue);
      if (!apiBaseUrl.hasScheme || !apiBaseUrl.hasAuthority) {
        throw ArgumentError('API_BASE_URL must be a valid URL');
      }
    } catch (e) {
      throw ArgumentError('Invalid API_BASE_URL: $e');
    }

    Uri? otlpEndpoint;
    if (otlpEndpointValue != null) {
      try {
        otlpEndpoint = Uri.parse(otlpEndpointValue);
      } catch (e) {
        throw ArgumentError('Invalid OTEL_EXPORTER_OTLP_ENDPOINT: $e');
      }
    }

    return AppConfig(
      productKey: productKey,
      appVersion: appVersion,
      environment: PenguinEnvironment.parse(envName),
      apiBaseUrl: apiBaseUrl,
      otlpEndpoint: otlpEndpoint,
      otlpProtocol: otlpProtocolValue,
      otlpHeaders: parseOtlpHeaders(otlpHeadersValue),
      posthogHost: posthogHostValue,
      posthogProjectKey: posthogProjectKeyValue,
      licenseServerUrl: licenseServerUrlValue,
    );
  }

  /// Reads `--dart-define` values baked in at build time: `PENGUIN_ENV`,
  /// `API_BASE_URL`, `OTEL_EXPORTER_OTLP_ENDPOINT`,
  /// `OTEL_EXPORTER_OTLP_PROTOCOL`, `OTEL_EXPORTER_OTLP_HEADERS`
  /// (`k=v,k=v`), `POSTHOG_HOST`, `POSTHOG_PROJECT_KEY`,
  /// `LICENSE_SERVER_URL` (default `https://license.penguintech.io`).
  /// Throws [ArgumentError] when `API_BASE_URL` is missing since every app
  /// needs a backend to talk to.
  factory AppConfig.fromEnvironment({
    required String productKey,
    required String appVersion,
  }) {
    final env = <String, String>{
      'API_BASE_URL': const String.fromEnvironment('API_BASE_URL'),
      'PENGUIN_ENV': const String.fromEnvironment(
        'PENGUIN_ENV',
        defaultValue: _defaultEnv,
      ),
      'OTEL_EXPORTER_OTLP_ENDPOINT': const String.fromEnvironment(
        'OTEL_EXPORTER_OTLP_ENDPOINT',
      ),
      'OTEL_EXPORTER_OTLP_PROTOCOL': const String.fromEnvironment(
        'OTEL_EXPORTER_OTLP_PROTOCOL',
        defaultValue: _defaultOtlpProtocol,
      ),
      'OTEL_EXPORTER_OTLP_HEADERS': const String.fromEnvironment(
        'OTEL_EXPORTER_OTLP_HEADERS',
      ),
      'POSTHOG_HOST': const String.fromEnvironment('POSTHOG_HOST'),
      'POSTHOG_PROJECT_KEY': const String.fromEnvironment(
        'POSTHOG_PROJECT_KEY',
      ),
      'LICENSE_SERVER_URL': const String.fromEnvironment(
        'LICENSE_SERVER_URL',
        defaultValue: _defaultLicenseServerUrl,
      ),
    };
    return AppConfig.fromMap(
      env,
      productKey: productKey,
      appVersion: appVersion,
    );
  }

  /// The product this app belongs to (`waddlebot`, `elder`, ...); scopes
  /// feature-flag keys and license entitlement lookups.
  final String productKey;

  /// The app's own semantic version, reported to the client-version
  /// endpoint.
  final String appVersion;

  /// Deployment tier this build targets.
  final PenguinEnvironment environment;

  /// Base URL for the product's backend API; user-overridable at runtime
  /// via `AppConfigController` (e.g. Gazer's domain switcher).
  final Uri apiBaseUrl;

  /// OTLP collector endpoint; null disables telemetry export (falls back
  /// to a no-op exporter in `penguin_telemetry`).
  final Uri? otlpEndpoint;

  /// OTLP wire protocol name (`http/json` default).
  final String otlpProtocol;

  /// Extra headers sent with every OTLP export request.
  final Map<String, String> otlpHeaders;

  /// PostHog host for feature flag evaluation, if configured.
  final String? posthogHost;

  /// Public PostHog project write-only key, if configured.
  final String? posthogProjectKey;

  /// License entitlement server base URL.
  final String licenseServerUrl;

  /// Product-specific extension values not covered by the standard fields.
  final Map<String, String> extra;

  /// True when [apiBaseUrl]'s host is a license-bypass domain
  /// (`penguincloud.io`, `penguintech.cloud`, or a canonical product domain /
  /// `<productKey>.app` fallback) — these builds skip license entitlement
  /// checks entirely.
  bool get isLicenseBypassDomain {
    final host = apiBaseUrl.host.toLowerCase();
    if (host.isEmpty) return false;
    final normalizedKey = productKey.trim().toLowerCase();
    final productDomains =
        _productBypassDomains[normalizedKey] ??
        (normalizedKey.isEmpty ? const <String>[] : ['$normalizedKey.app']);
    for (final domain in [..._sharedBypassDomains, ...productDomains]) {
      if (host == domain || host.endsWith('.$domain')) {
        return true;
      }
    }
    return false;
  }

  /// Returns a copy with the given fields replaced; used to apply a
  /// runtime API base-URL override without losing the rest of the config.
  AppConfig copyWith({
    Uri? apiBaseUrl,
    PenguinEnvironment? environment,
    Map<String, String>? extra,
  }) {
    return AppConfig(
      productKey: productKey,
      appVersion: appVersion,
      environment: environment ?? this.environment,
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      otlpEndpoint: otlpEndpoint,
      otlpProtocol: otlpProtocol,
      otlpHeaders: otlpHeaders,
      posthogHost: posthogHost,
      posthogProjectKey: posthogProjectKey,
      licenseServerUrl: licenseServerUrl,
      extra: extra ?? this.extra,
    );
  }

  /// Parses the `OTEL_EXPORTER_OTLP_HEADERS` `k=v,k=v` format into a
  /// header map; malformed pairs (no `=`, or an empty key) are skipped
  /// rather than throwing, so one bad entry never blocks startup.
  static Map<String, String> parseOtlpHeaders(String raw) {
    if (raw.isEmpty) return const {};
    final headers = <String, String>{};
    for (final pair in raw.split(',')) {
      final idx = pair.indexOf('=');
      if (idx <= 0) continue;
      final key = pair.substring(0, idx).trim();
      final value = pair.substring(idx + 1).trim();
      if (key.isEmpty) continue;
      headers[key] = value;
    }
    return headers;
  }
}
