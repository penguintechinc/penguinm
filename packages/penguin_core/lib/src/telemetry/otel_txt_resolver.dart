import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Resolves the default OTLP collector endpoint from DNS TXT records on
/// `penguintech.io` (checking `_otel.penguintech.io` first, then
/// `penguintech.io`).
///
/// Uses DNS-over-HTTPS (`cloudflare-dns.com/dns-query`) so TXT lookups work
/// identically across Android, iOS, and desktop without native plugins.
/// Returns `null` when no valid OTLP TXT record exists or on any network/DNS
/// error so telemetry degrades silently to `NoopExporter`.
class OtelTxtResolver {
  /// Default domain queried for OTLP TXT configuration.
  static const String defaultDomain = 'penguintech.io';

  /// Default subdomain queried first for OTLP TXT configuration.
  static const String defaultSubdomain = '_otel.penguintech.io';

  /// Resolves an OTLP endpoint [Uri] from TXT records, or `null` if none is
  /// published.
  static Future<Uri?> resolve({
    Future<List<String>> Function(String host)? lookupTxt,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final fetcher = lookupTxt ?? ((host) => _dohLookupTxt(host, timeout));
    for (final host in const [defaultSubdomain, defaultDomain]) {
      try {
        final records = await fetcher(host);
        for (final raw in records) {
          final parsed = parseTxtRecord(raw);
          if (parsed != null) return parsed;
        }
      } catch (_) {
        // Fail soft: missing or unreachable DNS records disable export.
      }
    }
    return null;
  }

  /// Parses a single TXT record string into a valid HTTP/HTTPS [Uri], or
  /// returns `null` if the record does not specify an OTLP endpoint.
  ///
  /// Supports bare URLs (e.g. `https://otel.penguintech.cloud:4318`) as well
  /// as key-value tokens (`otel=https://...`, `otlp=https://...`,
  /// `endpoint=https://...`).
  static Uri? parseTxtRecord(String raw) {
    final trimmed = raw.trim().replaceAll('"', '');
    if (trimmed.isEmpty) return null;

    final direct = _validHttpUri(trimmed);
    if (direct != null) return direct;

    for (final token in trimmed.split(RegExp(r'[\s;]+'))) {
      final idx = token.indexOf('=');
      if (idx <= 0) continue;
      final key = token.substring(0, idx).trim().toLowerCase();
      final value = token.substring(idx + 1).trim();
      if (key == 'otel' || key == 'otlp' || key == 'endpoint') {
        final uri = _validHttpUri(value);
        if (uri != null) return uri;
      }
    }
    return null;
  }

  static Uri? _validHttpUri(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) return null;
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;
    return uri;
  }

  static Future<List<String>> _dohLookupTxt(
    String host,
    Duration timeout,
  ) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final uri = Uri.https('cloudflare-dns.com', '/dns-query', {
        'name': host,
        'type': 'TXT',
      });
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return const <String>[];
      }
      final body = await resp.transform(utf8.decoder).join().timeout(timeout);
      final decoded = jsonDecode(body);
      if (decoded is! Map) return const <String>[];
      final answers = decoded['Answer'];
      if (answers is! List) return const <String>[];
      final results = <String>[];
      for (final item in answers) {
        if (item is Map && item['type'] == 16 && item['data'] is String) {
          results.add(item['data'] as String);
        }
      }
      return results;
    } finally {
      client.close(force: true);
    }
  }
}
