import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';

void main() {
  group('parseDiagramColor', () {
    test('parses #RGB shorthand hex colors', () {
      expect(parseDiagramColor('#f80'), equals(const Color(0xFFFF8800)));
      expect(parseDiagramColor(' #0aC '), equals(const Color(0xFF00AACC)));
    });

    test('parses #RRGGBB hex colors', () {
      expect(parseDiagramColor('#F59E0B'), equals(const Color(0xFFF59E0B)));
      expect(parseDiagramColor('#1e293b'), equals(const Color(0xFF1E293B)));
    });

    test('parses #AARRGGBB hex colors', () {
      expect(parseDiagramColor('#80F59E0B'), equals(const Color(0x80F59E0B)));
      expect(parseDiagramColor('#00ffffff'), equals(const Color(0x00FFFFFF)));
    });

    test('parses rgb(r, g, b) colors', () {
      expect(
        parseDiagramColor('rgb(255, 128, 0)'),
        equals(const Color(0xFFFF8000)),
      );
      expect(
        parseDiagramColor('RGB( 0 , 255 , 16 )'),
        equals(const Color(0xFF00FF10)),
      );
    });

    test('parses rgba(r, g, b, a) colors', () {
      expect(
        parseDiagramColor('rgba(255, 128, 0, 1.0)'),
        equals(const Color(0xFFFF8000)),
      );
      expect(
        parseDiagramColor('rgba(16, 32, 48, 0)'),
        equals(const Color(0x00102030)),
      );
      expect(
        parseDiagramColor('RGBA(10, 20, 30, .5)'),
        equals(const Color(0x800A141E)),
      );
    });

    test('returns null on null, empty, or invalid color strings', () {
      expect(parseDiagramColor(null), isNull);
      expect(parseDiagramColor(''), isNull);
      expect(parseDiagramColor('   '), isNull);
      expect(parseDiagramColor('F59E0B'), isNull);
      expect(parseDiagramColor('#12'), isNull);
      expect(parseDiagramColor('#1234'), isNull);
      expect(parseDiagramColor('#12345'), isNull);
      expect(parseDiagramColor('#1234567'), isNull);
      expect(parseDiagramColor('#123456789'), isNull);
      expect(parseDiagramColor('#GGGGGG'), isNull);
      expect(parseDiagramColor('red'), isNull);
      expect(parseDiagramColor('hsl(120, 100%, 50%)'), isNull);
      expect(parseDiagramColor('rgb(256, 0, 0)'), isNull);
      expect(parseDiagramColor('rgb(-1, 0, 0)'), isNull);
      expect(parseDiagramColor('rgb(10, 20)'), isNull);
      expect(parseDiagramColor('rgb(a, 0, 0)'), isNull);
      expect(parseDiagramColor('rgba(256, 0, 0, 0.5)'), isNull);
      expect(parseDiagramColor('rgba(0, 0, 0, 1.1)'), isNull);
      expect(parseDiagramColor('rgba(0, 0, 0, -0.1)'), isNull);
      expect(parseDiagramColor('rgba(0, 0, 0, abc)'), isNull);
    });
  });
}
