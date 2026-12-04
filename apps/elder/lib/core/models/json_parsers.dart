import 'package:penguin_api/penguin_api.dart';

/// Shared JSON decoding and type-validation helpers for Elder API models
/// and repositories, enforcing strict nullability, integer, float, boolean,
/// and flexible timestamp parsing without dynamic dispatch.
abstract final class JsonParsers {
  /// Converts [raw] to a string-keyed JSON map, throwing [FormatException]
  /// when [raw] is not a JSON object or contains non-string keys.
  static Map<String, dynamic> requireMap(
    Object? raw, [
    String field = 'response',
  ]) {
    if (raw is Map<String, dynamic>) {
      return raw;
    }
    if (raw is Map<Object?, Object?>) {
      final typed = <String, dynamic>{};
      for (final entry in raw.entries) {
        final key = entry.key;
        if (key is! String) {
          throw FormatException('Expected string keys in $field');
        }
        typed[key] = entry.value;
      }
      return typed;
    }
    throw FormatException('Expected $field to be a JSON object');
  }

  /// Converts [raw] to an unmodifiable string-keyed map when non-null, or
  /// returns `null` when [raw] is `null`.
  static Map<String, Object?>? optionalMap(Object? raw, String field) {
    if (raw == null) {
      return null;
    }
    return Map<String, Object?>.unmodifiable(requireMap(raw, field));
  }

  /// Ensures [raw] is a JSON array, throwing [FormatException] otherwise.
  static List<Object?> requireList(Object? raw, String field) {
    if (raw is List<Object?>) {
      return raw;
    }
    throw FormatException('Expected "$field" to be a List');
  }

  /// Converts [raw] to a JSON array when non-null, or returns `null` when
  /// [raw] is `null`.
  static List<Object?>? optionalList(Object? raw, String field) {
    if (raw == null) {
      return null;
    }
    return requireList(raw, field);
  }

  /// Parses an optional JSON list of strings, defaulting to an empty
  /// unmodifiable list when [raw] is `null`.
  static List<String> stringList(Object? raw, String field) {
    if (raw == null) {
      return const <String>[];
    }
    final list = requireList(raw, field);
    final result = <String>[];
    for (var i = 0; i < list.length; i++) {
      final item = list[i];
      if (item is! String) {
        throw FormatException('Expected string at $field[$i]');
      }
      result.add(item);
    }
    return List<String>.unmodifiable(result);
  }

  /// Parses a JSON array of object maps into typed models via [fromJson],
  /// returning an empty list when [raw] is `null`.
  static List<T> objectList<T>(
    Object? raw,
    String field,
    T Function(Map<String, Object?>) fromJson,
  ) {
    if (raw == null) {
      return List<T>.empty();
    }
    final list = requireList(raw, field);
    final items = <T>[];
    for (var i = 0; i < list.length; i++) {
      items.add(fromJson(requireMap(list[i], '$field[$i]')));
    }
    return List<T>.unmodifiable(items);
  }

  /// Looks up [key] or fallback [altKey] in [json], returning `null` if absent.
  static Object? lookup(
    Map<String, Object?> json,
    String key, {
    String? altKey,
  }) {
    if (json.containsKey(key)) {
      return json[key];
    }
    if (altKey != null && json.containsKey(altKey)) {
      return json[altKey];
    }
    return null;
  }

  /// Reads a required integer field from [json], rejecting booleans and
  /// non-integers with [FormatException].
  static int requireInt(
    Map<String, Object?> json,
    String key, {
    String? altKey,
  }) {
    final value = lookup(json, key, altKey: altKey);
    if (value is int) {
      return value;
    }
    throw FormatException('Missing or invalid integer field: $key');
  }

  /// Reads an optional integer field from [json], returning `null` when
  /// missing or `null` and throwing [FormatException] on invalid types.
  static int? optionalInt(
    Map<String, Object?> json,
    String key, {
    String? altKey,
  }) {
    final value = lookup(json, key, altKey: altKey);
    if (value == null) {
      return null;
    }
    if (value is int) {
      return value;
    }
    throw FormatException('Invalid integer field: $key');
  }

  /// Reads an optional finite floating-point field from [json], converting
  /// integer JSON values to `double` and returning `null` when absent.
  static double? optionalDouble(
    Map<String, Object?> json,
    String key, {
    String? altKey,
  }) {
    final value = lookup(json, key, altKey: altKey);
    if (value == null) {
      return null;
    }
    if (value is num && value.isFinite) {
      return value.toDouble();
    }
    throw FormatException('Invalid numeric field: $key');
  }

  /// Reads a required string field (allowing empty strings) from [json],
  /// throwing [FormatException] if missing or not a [String].
  static String requireString(
    Map<String, Object?> json,
    String key, {
    String? altKey,
  }) {
    final value = lookup(json, key, altKey: altKey);
    if (value is String) {
      return value;
    }
    throw FormatException('Missing or invalid string field: $key');
  }

  /// Reads a required non-empty string field from [json], throwing
  /// [FormatException] if missing, blank, or not a [String].
  static String requireNonEmptyString(
    Map<String, Object?> json,
    String key, {
    String? altKey,
  }) {
    final value = lookup(json, key, altKey: altKey);
    if (value is String && value.trim().isNotEmpty) {
      return value;
    }
    throw FormatException('Missing or invalid non-empty string field: $key');
  }

  /// Reads an optional string field from [json], returning `null` when missing
  /// or `null` and throwing [FormatException] on non-string values.
  static String? optionalString(
    Map<String, Object?> json,
    String key, {
    String? altKey,
  }) {
    final value = lookup(json, key, altKey: altKey);
    if (value == null) {
      return null;
    }
    if (value is String) {
      return value;
    }
    throw FormatException('Invalid string field: $key');
  }

  /// Reads a required enum string and normalizes it with `.trim().toLowerCase()`.
  static String requireLowerEnum(
    Map<String, Object?> json,
    String key, {
    String? altKey,
  }) {
    return requireNonEmptyString(
      json,
      key,
      altKey: altKey,
    ).trim().toLowerCase();
  }

  /// Normalizes an integer or non-empty string identifier into a [String],
  /// throwing [FormatException] when missing or invalid.
  static String requireIdString(Object? raw, String field) {
    if (raw is String && raw.trim().isNotEmpty) {
      return raw;
    }
    if (raw is int) {
      return raw.toString();
    }
    throw FormatException('Missing or invalid id field: $field');
  }

  /// Reads a boolean field that may arrive as either a JSON `bool` or an
  /// integer `0`/`1`, falling back to [defaultValue] when `null`.
  static bool flexibleBool(
    Map<String, Object?> json,
    String key, {
    String? altKey,
    bool? defaultValue,
  }) {
    final value = lookup(json, key, altKey: altKey);
    if (value == null) {
      if (defaultValue != null) {
        return defaultValue;
      }
      throw FormatException('Missing boolean field: $key');
    }
    if (value is bool) {
      return value;
    }
    if (value is int && (value == 0 || value == 1)) {
      return value == 1;
    }
    throw FormatException('Invalid boolean field: $key');
  }

  /// Parses an optional ISO-8601 or RFC-1123 timestamp using
  /// [parseFlexibleDateTime], returning `null` when absent or unparseable.
  static DateTime? optionalDateTime(
    Map<String, Object?> json,
    String key, {
    String? altKey,
  }) {
    return parseFlexibleDateTime(lookup(json, key, altKey: altKey));
  }

  /// Parses a required `Map<String, int>` count dictionary (such as
  /// dashboard `by_status` or `by_priority` maps), defaulting to empty on null.
  static Map<String, int> intCountMap(Object? raw, String field) {
    if (raw == null) {
      return const <String, int>{};
    }
    final map = requireMap(raw, field);
    final result = <String, int>{};
    for (final entry in map.entries) {
      final value = entry.value;
      if (value is! int) {
        throw FormatException('Expected int value for $field.${entry.key}');
      }
      result[entry.key] = value;
    }
    return Map<String, int>.unmodifiable(result);
  }
}
