import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_core/penguin_core.dart';

AppConfig _config({String productKey = 'gazer', required Uri apiBaseUrl}) {
  return AppConfig(
    productKey: productKey,
    appVersion: '1.0.0',
    environment: PenguinEnvironment.prealpha,
    apiBaseUrl: apiBaseUrl,
    licenseServerUrl: 'https://license.penguintech.io',
  );
}

void main() {
  test('AppConfig.fromEnvironment throws without API_BASE_URL', () {
    expect(
      () => AppConfig.fromEnvironment(productKey: 'gazer', appVersion: '1.0.0'),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('AppConfig.fromEnvironment parses OTLP headers k=v,k=v', () {
    final headers = AppConfig.parseOtlpHeaders(
      'x-api-key=abc123,x-tenant=waddlebot',
    );
    expect(headers, {'x-api-key': 'abc123', 'x-tenant': 'waddlebot'});
  });

  test('AppConfig.parseOtlpHeaders returns empty map for empty input', () {
    expect(AppConfig.parseOtlpHeaders(''), <String, String>{});
  });

  test('AppConfig.parseOtlpHeaders ignores malformed pairs', () {
    final headers = AppConfig.parseOtlpHeaders('bad,valid=1,=novalue');
    expect(headers, {'valid': '1'});
  });

  test('isLicenseBypassDomain for penguintech.cloud and <product>.app', () {
    final bypassCloud = _config(
      apiBaseUrl: Uri.parse('https://gazer.penguintech.cloud'),
    );
    final bypassProduct = _config(
      productKey: 'waddles',
      apiBaseUrl: Uri.parse('https://waddles.app'),
    );
    final notBypass = _config(apiBaseUrl: Uri.parse('https://example.com'));

    expect(bypassCloud.isLicenseBypassDomain, isTrue);
    expect(bypassProduct.isLicenseBypassDomain, isTrue);
    expect(notBypass.isLicenseBypassDomain, isFalse);
  });

  test('isLicenseBypassDomain matches penguincloud.io and subdomains', () {
    expect(
      _config(
        apiBaseUrl: Uri.parse('https://penguincloud.io'),
      ).isLicenseBypassDomain,
      isTrue,
    );
    expect(
      _config(
        apiBaseUrl: Uri.parse('https://x.penguincloud.io'),
      ).isLicenseBypassDomain,
      isTrue,
    );
    expect(
      _config(
        apiBaseUrl: Uri.parse('https://evilpenguincloud.io'),
      ).isLicenseBypassDomain,
      isFalse,
    );
    expect(
      _config(
        apiBaseUrl: Uri.parse('https://penguincloud.io.evil.com'),
      ).isLicenseBypassDomain,
      isFalse,
    );
  });

  test('isLicenseBypassDomain rejects domain suffix hijacking', () {
    expect(
      _config(
        productKey: 'test',
        apiBaseUrl: Uri.parse('https://eviltest.app'),
      ).isLicenseBypassDomain,
      isFalse,
    );
    expect(
      _config(
        productKey: 'test',
        apiBaseUrl: Uri.parse('https://test.app.evil.com'),
      ).isLicenseBypassDomain,
      isFalse,
    );
  });

  test('copyWith replaces only given fields', () {
    final base = _config(apiBaseUrl: Uri.parse('https://a.example.com'));
    final updated = base.copyWith(
      apiBaseUrl: Uri.parse('https://b.example.com'),
    );

    expect(updated.apiBaseUrl, Uri.parse('https://b.example.com'));
    expect(updated.productKey, base.productKey);
    expect(updated.environment, base.environment);
  });

  test('copyWith without apiBaseUrl keeps the original value', () {
    final base = _config(apiBaseUrl: Uri.parse('https://a.example.com'));
    final updated = base.copyWith(environment: PenguinEnvironment.beta);

    expect(updated.apiBaseUrl, base.apiBaseUrl);
    expect(updated.environment, PenguinEnvironment.beta);
  });

  test(
    'PenguinEnvironment.parse recognizes known values and falls back on unknown',
    () {
      expect(PenguinEnvironment.parse('beta'), PenguinEnvironment.beta);
      expect(
        PenguinEnvironment.parse('not-a-real-tier'),
        PenguinEnvironment.prealpha,
      );
    },
  );

  test('AppConfig.fromMap requires API_BASE_URL', () {
    expect(
      () => AppConfig.fromMap({}, productKey: 'test', appVersion: '1.0.0'),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('AppConfig.fromMap throws on invalid API_BASE_URL', () {
    expect(
      () => AppConfig.fromMap(
        {'API_BASE_URL': 'not a url'},
        productKey: 'test',
        appVersion: '1.0.0',
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('AppConfig.fromMap parses all fields correctly', () {
    final env = <String, String>{
      'API_BASE_URL': 'https://api.example.com',
      'PENGUIN_ENV': 'beta',
      'OTEL_EXPORTER_OTLP_ENDPOINT': 'https://telemetry.example.com',
      'OTEL_EXPORTER_OTLP_PROTOCOL': 'http/protobuf',
      'OTEL_EXPORTER_OTLP_HEADERS': 'x-api-key=secret123,x-tenant=test',
      'POSTHOG_HOST': 'posthog.example.com',
      'POSTHOG_PROJECT_KEY': 'ph-key-123',
      'LICENSE_SERVER_URL': 'https://license.custom.io',
    };

    final config = AppConfig.fromMap(
      env,
      productKey: 'myapp',
      appVersion: '2.1.0',
    );

    expect(config.productKey, 'myapp');
    expect(config.appVersion, '2.1.0');
    expect(config.environment, PenguinEnvironment.beta);
    expect(config.apiBaseUrl, Uri.parse('https://api.example.com'));
    expect(config.otlpEndpoint, Uri.parse('https://telemetry.example.com'));
    expect(config.otlpProtocol, 'http/protobuf');
    expect(config.otlpHeaders, {'x-api-key': 'secret123', 'x-tenant': 'test'});
    expect(config.posthogHost, 'posthog.example.com');
    expect(config.posthogProjectKey, 'ph-key-123');
    expect(config.licenseServerUrl, 'https://license.custom.io');
  });

  test('AppConfig.fromMap uses defaults for optional fields', () {
    final env = <String, String>{'API_BASE_URL': 'https://api.example.com'};

    final config = AppConfig.fromMap(
      env,
      productKey: 'test',
      appVersion: '1.0.0',
    );

    expect(config.environment, PenguinEnvironment.prealpha);
    expect(config.otlpEndpoint, isNull);
    expect(config.otlpProtocol, 'http/json');
    expect(config.otlpHeaders, isEmpty);
    expect(config.posthogHost, isNull);
    expect(config.posthogProjectKey, isNull);
    expect(config.licenseServerUrl, 'https://license.penguintech.io');
  });

  test('AppConfig.fromMap collapses empty optional strings to null', () {
    final env = <String, String>{
      'API_BASE_URL': 'https://api.example.com',
      'POSTHOG_HOST': '',
      'POSTHOG_PROJECT_KEY': '',
    };

    final config = AppConfig.fromMap(
      env,
      productKey: 'test',
      appVersion: '1.0.0',
    );

    expect(config.posthogHost, isNull);
    expect(config.posthogProjectKey, isNull);
  });

  test('AppConfig.fromMap skips invalid OTEL endpoint gracefully', () {
    // Empty OTLP endpoint is acceptable and results in null
    final env = <String, String>{
      'API_BASE_URL': 'https://api.example.com',
      'OTEL_EXPORTER_OTLP_ENDPOINT': '',
    };

    final config = AppConfig.fromMap(
      env,
      productKey: 'test',
      appVersion: '1.0.0',
    );

    expect(config.otlpEndpoint, isNull);
  });

  test('AppConfig.fromMap rejects empty and whitespace-only API_BASE_URL', () {
    for (final blank in ['', '   \t\n ']) {
      expect(
        () => AppConfig.fromMap(
          {'API_BASE_URL': blank},
          productKey: 'test',
          appVersion: '1.0.0',
        ),
        throwsA(isA<ArgumentError>()),
      );
    }
  });

  test(
    'AppConfig.fromMap throws ArgumentError on malformed OTEL_EXPORTER_OTLP_ENDPOINT',
    () {
      expect(
        () => AppConfig.fromMap(
          {
            'API_BASE_URL': 'https://api.example.com',
            'OTEL_EXPORTER_OTLP_ENDPOINT': 'http://[::1',
          },
          productKey: 'test',
          appVersion: '1.0.0',
        ),
        throwsA(isA<ArgumentError>()),
      );
    },
  );

  test('AppConfig.fromMap falls back to defaults for empty and whitespace-only '
      'String.fromEnvironment values', () {
    for (final blank in ['', '   \t ']) {
      final env = <String, String>{
        'API_BASE_URL': 'https://api.example.com',
        'PENGUIN_ENV': blank,
        'OTEL_EXPORTER_OTLP_ENDPOINT': blank,
        'OTEL_EXPORTER_OTLP_PROTOCOL': blank,
        'OTEL_EXPORTER_OTLP_HEADERS': blank,
        'POSTHOG_HOST': blank,
        'POSTHOG_PROJECT_KEY': blank,
        'LICENSE_SERVER_URL': blank,
      };

      final config = AppConfig.fromMap(
        env,
        productKey: 'waddlebot',
        appVersion: '1.0.0',
      );

      expect(config.environment, PenguinEnvironment.prealpha);
      expect(config.otlpEndpoint, isNull);
      expect(config.otlpProtocol, 'http/json');
      expect(config.otlpHeaders, isEmpty);
      expect(config.posthogHost, isNull);
      expect(config.posthogProjectKey, isNull);
      expect(config.licenseServerUrl, 'https://license.penguintech.io');
    }
  });

  test('AppConfig.fromMap trims whitespace on non-empty values', () {
    final config = AppConfig.fromMap(
      {
        'API_BASE_URL': '  https://api.example.com  ',
        'PENGUIN_ENV': '  beta  ',
        'OTEL_EXPORTER_OTLP_ENDPOINT': '  https://otel.example.com  ',
        'OTEL_EXPORTER_OTLP_PROTOCOL': '  http/protobuf  ',
        'OTEL_EXPORTER_OTLP_HEADERS': '  x-api-key=secret123  ',
        'POSTHOG_HOST': '  posthog.example.com  ',
        'POSTHOG_PROJECT_KEY': '  ph-key-123  ',
        'LICENSE_SERVER_URL': '  https://license.custom.io  ',
      },
      productKey: 'elder',
      appVersion: '1.2.3',
    );

    expect(config.apiBaseUrl, Uri.parse('https://api.example.com'));
    expect(config.environment, PenguinEnvironment.beta);
    expect(config.otlpEndpoint, Uri.parse('https://otel.example.com'));
    expect(config.otlpProtocol, 'http/protobuf');
    expect(config.otlpHeaders, {'x-api-key': 'secret123'});
    expect(config.posthogHost, 'posthog.example.com');
    expect(config.posthogProjectKey, 'ph-key-123');
    expect(config.licenseServerUrl, 'https://license.custom.io');
  });

  test(
    'isLicenseBypassDomain matches all canonical product aliases and rejects '
    'hijacked hosts',
    () {
      const productAliases = <String, List<String>>{
        'waddlebot': ['waddles.app', 'waddlebot.app'],
        'elder': ['elderrms.app', 'elder.app'],
        'nest': ['nestdata.app'],
        'tobogganing': ['tobogganing.app'],
        'squawk': ['squawkmgr.app'],
        'waddleai': ['waddleai.app'],
        'skauswatch': ['skauswatch.app'],
        'current': ['currenturl.app'],
      };

      for (final entry in productAliases.entries) {
        final productKey = entry.key;
        for (final domain in entry.value) {
          for (final matchingHost in [
            domain,
            'api.$domain',
            'API.${domain.toUpperCase()}',
          ]) {
            expect(
              _config(
                productKey: productKey,
                apiBaseUrl: Uri.parse('https://$matchingHost'),
              ).isLicenseBypassDomain,
              isTrue,
              reason: '$productKey should bypass on $matchingHost',
            );
            expect(
              _config(
                productKey: productKey.toUpperCase(),
                apiBaseUrl: Uri.parse('https://$matchingHost'),
              ).isLicenseBypassDomain,
              isTrue,
              reason: 'uppercase $productKey should bypass on $matchingHost',
            );
          }

          for (final nonMatchingHost in ['evil$domain', '$domain.evil.com']) {
            expect(
              _config(
                productKey: productKey,
                apiBaseUrl: Uri.parse('https://$nonMatchingHost'),
              ).isLicenseBypassDomain,
              isFalse,
              reason: '$productKey must reject $nonMatchingHost',
            );
          }
        }
      }
    },
  );

  test('isLicenseBypassDomain supports unlisted <productKey>.app fallback and '
      'rejects cross-product or non-canonical matches', () {
    // Unlisted productKey falls back to <productKey>.app.
    for (final host in [
      'custom_app.app',
      'api.custom_app.app',
      'API.CUSTOM_APP.APP',
    ]) {
      expect(
        _config(
          productKey: 'custom_app',
          apiBaseUrl: Uri.parse('https://$host'),
        ).isLicenseBypassDomain,
        isTrue,
      );
    }
    expect(
      _config(
        productKey: 'custom_app',
        apiBaseUrl: Uri.parse('https://evilcustom_app.app'),
      ).isLicenseBypassDomain,
      isFalse,
    );

    // Listed productKeys with non-matching <productKey>.app do not fall back.
    for (final pair in [
      ('nest', 'nest.app'),
      ('squawk', 'squawk.app'),
      ('current', 'current.app'),
    ]) {
      expect(
        _config(
          productKey: pair.$1,
          apiBaseUrl: Uri.parse('https://${pair.$2}'),
        ).isLicenseBypassDomain,
        isFalse,
        reason: '${pair.$1} should not match unlisted fallback ${pair.$2}',
      );
    }

    // Cross-product domains do not match.
    expect(
      _config(
        productKey: 'elder',
        apiBaseUrl: Uri.parse('https://waddles.app'),
      ).isLicenseBypassDomain,
      isFalse,
    );
    expect(
      _config(
        productKey: 'waddlebot',
        apiBaseUrl: Uri.parse('https://elderrms.app'),
      ).isLicenseBypassDomain,
      isFalse,
    );

    // Case-insensitive shared cloud domains and edge cases.
    expect(
      _config(
        productKey: 'elder',
        apiBaseUrl: Uri.parse('https://API.PENGUINTECH.CLOUD'),
      ).isLicenseBypassDomain,
      isTrue,
    );
    expect(
      _config(
        productKey: 'elder',
        apiBaseUrl: Uri.parse('https://evilpenguintech.cloud'),
      ).isLicenseBypassDomain,
      isFalse,
    );
    expect(
      _config(
        productKey: '',
        apiBaseUrl: Uri.parse('https://foo.app'),
      ).isLicenseBypassDomain,
      isFalse,
    );
    expect(
      _config(
        productKey: 'elder',
        apiBaseUrl: Uri.parse('file:///tmp'),
      ).isLicenseBypassDomain,
      isFalse,
    );
  });
}
