import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/l10n/app_localizations_en.dart';
import 'package:gazer/l10n/waddles_error_text.dart';
import 'package:gazer/services/waddles_client.dart';

void main() {
  final AppLocalizationsEn l10n = AppLocalizationsEn();
  const String fallback = 'Fallback message.';

  test('maps every WaddlesApiErrorKind to a non-empty localized message', () {
    for (final WaddlesApiErrorKind kind in WaddlesApiErrorKind.values) {
      final String text = waddlesApiErrorText(
        l10n,
        WaddlesApiException('raw-secret-payload', kind: kind, statusCode: 502),
        fallback: fallback,
      );
      expect(text, isNotEmpty, reason: '$kind');
      expect(text, isNot(contains('raw-secret-payload')));
    }
  });

  test('formats transport errors cleanly without leaking raw details', () {
    expect(
      waddlesApiErrorText(
        l10n,
        const WaddlesApiException(
          'socket detail',
          kind: WaddlesApiErrorKind.timeout,
        ),
        fallback: fallback,
      ),
      'Connection timed out while contacting Waddles. Check the server URL and network.',
    );
    expect(
      waddlesApiErrorText(
        l10n,
        const WaddlesApiException(
          'cert detail',
          kind: WaddlesApiErrorKind.tlsError,
        ),
        fallback: fallback,
      ),
      'Secure connection (TLS) failed. Check the server URL and certificate.',
    );
    expect(
      waddlesApiErrorText(
        l10n,
        const WaddlesApiException(
          'dns detail',
          kind: WaddlesApiErrorKind.networkUnreachable,
        ),
        fallback: fallback,
      ),
      'Could not reach the Waddles server. Check the server URL and internet connection.',
    );
  });

  test('formats HTTP status errors with status code and canonical defaults', () {
    expect(
      waddlesApiErrorText(
        l10n,
        const WaddlesApiException(
          '<html>cf</html>',
          kind: WaddlesApiErrorKind.accessBlocked,
          statusCode: 403,
        ),
        fallback: fallback,
      ),
      'Access blocked by server or firewall (HTTP 403). Check Cloudflare Access or network permissions.',
    );
    expect(
      waddlesApiErrorText(
        l10n,
        const WaddlesApiException(
          'missing',
          kind: WaddlesApiErrorKind.endpointNotFound,
          statusCode: 404,
        ),
        fallback: fallback,
      ),
      'Waddles API was not found at this URL (HTTP 404). Check the server URL.',
    );
    expect(
      waddlesApiErrorText(
        l10n,
        const WaddlesApiException(
          'slow down',
          kind: WaddlesApiErrorKind.rateLimited,
          statusCode: 429,
        ),
        fallback: fallback,
      ),
      'Too many requests (HTTP 429). Wait a moment and try again.',
    );
    expect(
      waddlesApiErrorText(
        l10n,
        const WaddlesApiException(
          '<html>503</html>',
          kind: WaddlesApiErrorKind.serverUnavailable,
          statusCode: 503,
        ),
        fallback: fallback,
      ),
      'Waddles server is temporarily unavailable (HTTP 503). Try again later.',
    );
    expect(
      waddlesApiErrorText(
        l10n,
        const WaddlesApiException(
          'paid feature',
          kind: WaddlesApiErrorKind.featureNotEnabled,
          statusCode: 402,
        ),
        fallback: fallback,
      ),
      'Streaming bridges require a paid Waddles community plan (HTTP 402).',
    );
    expect(
      waddlesApiErrorText(
        l10n,
        const WaddlesApiException(
          '<html>html 200</html>',
          kind: WaddlesApiErrorKind.unexpectedResponse,
          statusCode: 200,
        ),
        fallback: fallback,
      ),
      'Unexpected response from Waddles (HTTP 200). Please try again.',
    );
    expect(
      waddlesApiErrorText(
        l10n,
        const WaddlesApiException('no status'),
        fallback: fallback,
      ),
      fallback,
    );
  });
}
