import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/config/constants.dart';

/// `constants.dart` is a `const`-only library: it declares no executable
/// statement, so it can never appear in an lcov report no matter what is
/// tested. These assertions pin network- and licensing-relevant constants so
/// a silent edit never changes where Gazer connects.
void main() {
  test('the licence server base URL is the documented v2 endpoint', () {
    expect(kLicenseBaseUrl, 'https://license.penguintech.io/api/v2');
  });

  test('the update checker polls the penguinm repository releases', () {
    expect(
      kGithubReleasesUrl,
      'https://api.github.com/repos/penguintechinc/penguinm/releases',
    );
  });

  test('Waddles server URL presets match production, beta, and alpha', () {
    expect(kWaddlesDefaultUrl, 'https://waddles.app');
    expect(kWaddlesBetaUrl, 'https://waddles.penguintech.cloud');
    expect(kWaddlesAlphaUrl, 'https://waddles-alpha.penguintech.cloud:8443');
  });

  test('keepalive runs every 5 minutes, well inside the staleness window', () {
    expect(kLicenseKeepaliveInterval, const Duration(minutes: 5));
  });

  test('the offline grace period is 7 days', () {
    expect(kLicenseGracePeriod, const Duration(days: 7));
  });

  test('outbound HTTP is bounded well under the OS TCP timeout', () {
    expect(kHttpTimeout, const Duration(seconds: 10));
    expect(kHttpTimeout, lessThan(const Duration(seconds: 30)));
  });
}
