import '../services/waddles_client.dart';
import 'app_localizations.dart';

/// Maps a typed [WaddlesApiException] to its localized user-facing message
/// using only the structured [WaddlesApiErrorKind] and optional HTTP status
/// code — never surfacing raw server payloads, HTML bodies, or credentials.
///
/// Centralized so [WaddlesLoginDialog] and [WaddlesDestinationsSection] render
/// identical, actionable diagnostics for transport and HTTP failures.
String waddlesApiErrorText(
  AppLocalizations l10n,
  WaddlesApiException error, {
  required String fallback,
}) {
  final int? code = error.statusCode;
  return switch (error.kind) {
    WaddlesApiErrorKind.timeout => l10n.waddlesErrorTimeout,
    WaddlesApiErrorKind.tlsError => l10n.waddlesErrorTls,
    WaddlesApiErrorKind.networkUnreachable => l10n.waddlesErrorNetwork,
    WaddlesApiErrorKind.accessBlocked => l10n.waddlesErrorAccessBlocked(
      code ?? 403,
    ),
    WaddlesApiErrorKind.endpointNotFound => l10n.waddlesErrorNotFound(
      code ?? 404,
    ),
    WaddlesApiErrorKind.rateLimited => l10n.waddlesErrorRateLimited(
      code ?? 429,
    ),
    WaddlesApiErrorKind.serverUnavailable => l10n.waddlesErrorServerUnavailable(
      code ?? 503,
    ),
    WaddlesApiErrorKind.featureNotEnabled => l10n.waddlesErrorFeatureNotEnabled(
      code ?? 402,
    ),
    WaddlesApiErrorKind.unexpectedResponse =>
      code != null ? l10n.waddlesErrorUnexpectedStatus(code) : fallback,
  };
}
