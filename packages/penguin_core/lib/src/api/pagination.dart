import 'dart:io';

/// A single page of decoded items and pagination metadata returned by an API
/// list endpoint.
class PagedResult<T> {
  /// Creates a paginated result containing [items] and paging metadata.
  const PagedResult({
    required this.items,
    required this.total,
    required this.page,
    required this.perPage,
    required this.pages,
  });

  /// Parses any of the four Elder pagination JSON envelopes into a
  /// [PagedResult].
  ///
  /// Supported envelope shapes:
  /// 1. Flat `items`: `{"items": [...], "total", "page", "per_page", "pages"}`
  /// 2. Nested `pagination`:
  ///    `{"items": [...], "pagination": {"page", "per_page", "total", "pages"}}`
  /// 3. `data` + `pages`: `{"data": [...], "total", "page", "per_page", "pages"}`
  /// 4. `data` + `total_pages`:
  ///    `{"data": [...], "total", "page", "per_page", "total_pages"}`
  ///
  /// Throws a [FormatException] if neither `items` nor `data` is a `List`, if
  /// any element is not a JSON object, or if required pagination metadata
  /// fields are missing or non-integer.
  factory PagedResult.fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic>) fromItem,
  ) {
    final Object? rawItems = json['items'] ?? json['data'];
    if (rawItems is! List<Object?>) {
      throw const FormatException(
        'Expected "items" or "data" to be a List in paginated response',
      );
    }

    final items = <T>[];
    for (var i = 0; i < rawItems.length; i++) {
      final element = rawItems[i];
      if (element is Map<String, dynamic>) {
        items.add(fromItem(element));
      } else if (element is Map<Object?, Object?>) {
        final typed = <String, dynamic>{};
        for (final entry in element.entries) {
          final key = entry.key;
          if (key is! String) {
            throw FormatException(
              'Expected string keys in paginated item at index $i',
            );
          }
          typed[key] = entry.value;
        }
        items.add(fromItem(typed));
      } else {
        throw FormatException(
          'Expected paginated item at index $i to be a JSON object',
        );
      }
    }

    final Object? rawPagination = json['pagination'];
    final Map<Object?, Object?> meta;
    if (rawPagination == null) {
      meta = json;
    } else if (rawPagination is Map<Object?, Object?>) {
      meta = rawPagination;
    } else {
      throw const FormatException('Expected "pagination" to be a JSON object');
    }

    final total = _requireInt(meta, 'total');
    final page = _requireInt(meta, 'page');
    final perPage = _requireInt(meta, 'per_page');
    final Object? rawPages = meta['pages'] ?? meta['total_pages'];
    final pagesField = meta['pages'] != null ? 'pages' : 'total_pages';
    final pages = _asInt(rawPages, pagesField);

    return PagedResult<T>(
      items: items,
      total: total,
      page: page,
      perPage: perPage,
      pages: pages,
    );
  }

  /// The decoded items on this page.
  final List<T> items;

  /// Total number of matching items across all pages.
  final int total;

  /// One-based index of the current page.
  final int page;

  /// Maximum number of items per page.
  final int perPage;

  /// Total number of available pages.
  final int pages;
}

int _requireInt(Map<Object?, Object?> map, String key) {
  return _asInt(map[key], key);
}

int _asInt(Object? value, String field) {
  if (value is int) {
    return value;
  }
  throw FormatException('Missing or invalid integer field: $field');
}

/// Parses [raw] as either an ISO-8601 timestamp or an RFC-1123 HTTP date.
///
/// Returns `null` if [raw] is `null`, not a [String], empty, or unparseable
/// under both formats.
DateTime? parseFlexibleDateTime(Object? raw) {
  if (raw is! String) {
    return null;
  }
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final iso = DateTime.tryParse(trimmed);
  if (iso != null) {
    return iso;
  }
  try {
    return HttpDate.parse(trimmed);
  } on Exception {
    return null;
  }
}
