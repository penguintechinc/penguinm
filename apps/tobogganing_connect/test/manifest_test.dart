import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:tobogganing_connect/features/home/home_module.dart';
import 'package:tobogganing_connect/manifest.dart';

AppConfig _config() => AppConfig(
  productKey: 'tobogganing',
  appVersion: appVersion,
  environment: PenguinEnvironment.prealpha,
  apiBaseUrl: Uri.parse('https://api.tobogganing.example'),
  licenseServerUrl: 'https://license.penguintech.io',
);

void main() {
  group('buildManifestFor', () {
    test('sets productKey, appName, appVersion, and applicationId', () {
      final manifest = buildManifestFor(config: _config());

      expect(manifest.productKey, 'tobogganing');
      expect(manifest.appName, 'tobogganing_connect');
      expect(manifest.appVersion, appVersion);
      expect(manifest.applicationId, 'io.penguintech.tobogganing_connect');
      expect(manifest.brand.displayName, 'Tobogganing Connect');
    });

    test('configures hosted OIDC auth against the API base URL', () {
      final config = _config();
      final manifest = buildManifestFor(config: config);

      expect(manifest.auth, isA<HostedAuthConfig>());
      final hosted = manifest.auth as HostedAuthConfig;
      expect(hosted.issuer, config.apiBaseUrl);
      expect(hosted.clientId, 'io.penguintech.tobogganing_connect');
      expect(
        hosted.redirectUri,
        'io.penguintech.tobogganing_connect.dev://oauth/callback',
      );
    });

    test('contributes the HomeModule feature', () {
      final manifest = buildManifestFor(config: _config());

      expect(manifest.features, hasLength(1));
      expect(manifest.features.whereType<HomeModule>(), hasLength(1));
    });

    test('carries config and default routes', () {
      final config = _config();
      final manifest = buildManifestFor(config: config);

      expect(manifest.config, same(config));
      expect(manifest.homeRoute, '/home');
      expect(manifest.loginRoute, '/login');
    });
  });

  group('buildManifest', () {
    test('is exposed for main.dart, resolving config from the environment', () {
      expect(buildManifest, isA<Function>());
    });
  });
}
