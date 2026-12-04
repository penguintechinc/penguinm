import 'package:flutter/material.dart';

final RegExp _hexColorPattern = RegExp(
  r'^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$',
);

final RegExp _rgbColorPattern = RegExp(
  r'^rgb\(\s*([+-]?\d+)\s*,\s*([+-]?\d+)\s*,\s*([+-]?\d+)\s*\)$',
  caseSensitive: false,
);

final RegExp _rgbaColorPattern = RegExp(
  r'^rgba\(\s*([+-]?\d+)\s*,\s*([+-]?\d+)\s*,\s*([+-]?\d+)\s*,\s*([+-]?(?:\d+\.?\d*|\.\d+))\s*\)$',
  caseSensitive: false,
);

/// Parses a CSS color string into a Flutter [Color].
///
/// Supports `#RGB`, `#RRGGBB`, `#AARRGGBB`, `rgb(r, g, b)`, and
/// `rgba(r, g, b, a)` formats, returning `null` when [raw] is `null`,
/// malformed, or contains out-of-range channel values so callers can fall back
/// to theme colors.
Color? parseDiagramColor(String? raw) {
  if (raw == null) {
    return null;
  }
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return null;
  }

  final hexMatch = _hexColorPattern.firstMatch(trimmed);
  if (hexMatch != null) {
    final hex = hexMatch.group(1)!;
    if (hex.length == 3) {
      final r = _parseHexNibblePair(hex[0]);
      final g = _parseHexNibblePair(hex[1]);
      final b = _parseHexNibblePair(hex[2]);
      return Color.fromARGB(0xFF, r, g, b);
    }
    if (hex.length == 6) {
      final value = int.parse('FF$hex', radix: 16);
      return Color(value);
    }
    final value = int.parse(hex, radix: 16);
    return Color(value);
  }

  final rgbMatch = _rgbColorPattern.firstMatch(trimmed);
  if (rgbMatch != null) {
    final r = _parseChannel(rgbMatch.group(1)!);
    final g = _parseChannel(rgbMatch.group(2)!);
    final b = _parseChannel(rgbMatch.group(3)!);
    if (r == null || g == null || b == null) {
      return null;
    }
    return Color.fromARGB(0xFF, r, g, b);
  }

  final rgbaMatch = _rgbaColorPattern.firstMatch(trimmed);
  if (rgbaMatch != null) {
    final r = _parseChannel(rgbaMatch.group(1)!);
    final g = _parseChannel(rgbaMatch.group(2)!);
    final b = _parseChannel(rgbaMatch.group(3)!);
    final a = double.tryParse(rgbaMatch.group(4)!);
    if (r == null ||
        g == null ||
        b == null ||
        a == null ||
        !a.isFinite ||
        a < 0.0 ||
        a > 1.0) {
      return null;
    }
    final alpha = (a * 255).round().clamp(0, 255);
    return Color.fromARGB(alpha, r, g, b);
  }

  return null;
}

int _parseHexNibblePair(String hexDigit) {
  final nibble = int.parse(hexDigit, radix: 16);
  return (nibble << 4) | nibble;
}

int? _parseChannel(String raw) {
  final value = int.tryParse(raw);
  if (value == null || value < 0 || value > 255) {
    return null;
  }
  return value;
}
