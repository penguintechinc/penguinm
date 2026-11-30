/// Typed JSON parsing helpers used by WaddleBot models and repository to
/// avoid `dynamic` and satisfy `penguin_lints` strict-typing rules.
library;

/// Safely casts [value] to a JSON object map, or returns `null` if it is not a
/// `Map`.
Map<String, Object?>? asJsonMap(Object? value) {
  if (value is Map<String, Object?>) {
    return value;
  }
  if (value is Map<Object?, Object?>) {
    final result = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key;
      if (key is String) {
        result[key] = entry.value;
      }
    }
    return result;
  }
  return null;
}

/// Safely casts [value] to a list of JSON objects, or returns an empty list.
List<Object?> asJsonList(Object? value) {
  if (value is List<Object?>) {
    return value;
  }
  if (value is List<Object>) {
    return List<Object?>.of(value);
  }
  return const [];
}

/// Extracts a list of JSON maps from [value], skipping non-map elements.
List<Map<String, Object?>> asJsonMapList(Object? value) {
  final raw = asJsonList(value);
  final result = <Map<String, Object?>>[];
  for (final item in raw) {
    final map = asJsonMap(item);
    if (map != null) {
      result.add(map);
    }
  }
  return result;
}

/// Reads the first non-null value matching any key in [keys] from [json].
Object? readAny(Map<String, Object?> json, List<String> keys) {
  for (final key in keys) {
    if (json.containsKey(key) && json[key] != null) {
      return json[key];
    }
  }
  return null;
}

/// Reads a `String` from [json] trying [keys] in order, or returns [fallback].
String? readString(
  Map<String, Object?> json,
  List<String> keys, {
  String? fallback,
}) {
  final value = readAny(json, keys);
  if (value is String) {
    return value;
  }
  if (value != null) {
    return value.toString();
  }
  return fallback;
}

/// Reads a non-null `String` from [json] trying [keys] in order, defaulting to
/// [fallback] (empty string).
String readRequiredString(
  Map<String, Object?> json,
  List<String> keys, {
  String fallback = '',
}) {
  return readString(json, keys) ?? fallback;
}

/// Reads an `int` from [json] trying [keys] in order, or returns [fallback].
int? readInt(Map<String, Object?> json, List<String> keys, {int? fallback}) {
  final value = readAny(json, keys);
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value) ?? fallback;
  }
  return fallback;
}

/// Reads a `double` from [json] trying [keys] in order, or returns [fallback].
double? readDouble(
  Map<String, Object?> json,
  List<String> keys, {
  double? fallback,
}) {
  final value = readAny(json, keys);
  if (value is double) {
    return value;
  }
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value) ?? fallback;
  }
  return fallback;
}

/// Reads a `bool` from [json] trying [keys] in order, or returns [fallback].
bool readBool(
  Map<String, Object?> json,
  List<String> keys, {
  bool fallback = false,
}) {
  final value = readAny(json, keys);
  if (value is bool) {
    return value;
  }
  if (value is num) {
    return value != 0;
  }
  if (value is String) {
    final lower = value.toLowerCase();
    if (lower == 'true' || lower == '1') {
      return true;
    }
    if (lower == 'false' || lower == '0') {
      return false;
    }
  }
  return fallback;
}

/// Reads an ISO-8601 `DateTime` from [json] trying [keys] in order.
DateTime? readDateTime(Map<String, Object?> json, List<String> keys) {
  final value = readString(json, keys);
  if (value == null || value.isEmpty) {
    return null;
  }
  return DateTime.tryParse(value);
}

/// Reads a `List<String>` from [json] trying [keys] in order.
List<String> readStringList(Map<String, Object?> json, List<String> keys) {
  final value = readAny(json, keys);
  final raw = asJsonList(value);
  final result = <String>[];
  for (final item in raw) {
    if (item is String) {
      result.add(item);
    } else if (item != null) {
      result.add(item.toString());
    }
  }
  return result;
}
