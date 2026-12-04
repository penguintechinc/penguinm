import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_core/src/api/pagination.dart';

void main() {
  group('PagedResult', () {
    test('constructor stores fields', () {
      const result = PagedResult<String>(
        items: ['a', 'b'],
        total: 10,
        page: 2,
        perPage: 2,
        pages: 5,
      );

      expect(result.items, equals(['a', 'b']));
      expect(result.total, equals(10));
      expect(result.page, equals(2));
      expect(result.perPage, equals(2));
      expect(result.pages, equals(5));
    });

    test('fromJson parses envelope 1: flat items + pages', () {
      final result = PagedResult<int>.fromJson({
        'items': [
          {'id': 1},
          {'id': 2},
        ],
        'total': 42,
        'page': 1,
        'per_page': 20,
        'pages': 3,
      }, (json) => json['id'] as int);

      expect(result.items, equals([1, 2]));
      expect(result.total, equals(42));
      expect(result.page, equals(1));
      expect(result.perPage, equals(20));
      expect(result.pages, equals(3));
    });

    test('fromJson parses envelope 2: items + nested pagination', () {
      final result = PagedResult<String>.fromJson({
        'items': [
          {'name': 'alpha'},
        ],
        'pagination': {'page': 2, 'per_page': 15, 'total': 31, 'pages': 3},
      }, (json) => json['name'] as String);

      expect(result.items, equals(['alpha']));
      expect(result.total, equals(31));
      expect(result.page, equals(2));
      expect(result.perPage, equals(15));
      expect(result.pages, equals(3));
    });

    test('fromJson parses envelope 3: data + pages', () {
      final result = PagedResult<int>.fromJson({
        'data': [
          {'id': 7},
        ],
        'total': 1,
        'page': 1,
        'per_page': 10,
        'pages': 1,
      }, (json) => json['id'] as int);

      expect(result.items, equals([7]));
      expect(result.total, equals(1));
      expect(result.page, equals(1));
      expect(result.perPage, equals(10));
      expect(result.pages, equals(1));
    });

    test('fromJson parses envelope 4: data + total_pages', () {
      final result = PagedResult<int>.fromJson({
        'data': <Map<String, dynamic>>[],
        'total': 0,
        'page': 1,
        'per_page': 25,
        'total_pages': 0,
      }, (json) => json['id'] as int);

      expect(result.items, isEmpty);
      expect(result.total, equals(0));
      expect(result.page, equals(1));
      expect(result.perPage, equals(25));
      expect(result.pages, equals(0));
    });

    test('fromJson handles Map<Object?, Object?> item entries', () {
      final result = PagedResult<int>.fromJson({
        'items': [
          <Object?, Object?>{'id': 9},
        ],
        'total': 1,
        'page': 1,
        'per_page': 1,
        'pages': 1,
      }, (json) => json['id'] as int);

      expect(result.items, equals([9]));
    });

    test('fromJson throws FormatException on invalid envelopes', () {
      int decodeId(Map<String, dynamic> json) => json['id'] as int;

      // Neither items nor data
      expect(
        () => PagedResult<int>.fromJson({}, decodeId),
        throwsFormatException,
      );
      expect(
        () => PagedResult<int>.fromJson({
          'items': null,
          'data': null,
          'total': 0,
          'page': 1,
          'per_page': 10,
        }, decodeId),
        throwsFormatException,
      );

      // items or data is not a List
      expect(
        () => PagedResult<int>.fromJson({
          'items': 'not-a-list',
          'total': 0,
          'page': 1,
          'per_page': 10,
          'pages': 0,
        }, decodeId),
        throwsFormatException,
      );
      expect(
        () => PagedResult<int>.fromJson({
          'data': 123,
          'total': 0,
          'page': 1,
          'per_page': 10,
          'pages': 0,
        }, decodeId),
        throwsFormatException,
      );

      // Item element is not a Map
      expect(
        () => PagedResult<int>.fromJson({
          'items': ['bad'],
          'total': 1,
          'page': 1,
          'per_page': 10,
          'pages': 1,
        }, decodeId),
        throwsFormatException,
      );

      // Item element has non-string key
      expect(
        () => PagedResult<int>.fromJson({
          'items': [
            <Object?, Object?>{1: 'bad-key'},
          ],
          'total': 1,
          'page': 1,
          'per_page': 10,
          'pages': 1,
        }, decodeId),
        throwsFormatException,
      );

      // pagination is not a Map
      expect(
        () => PagedResult<int>.fromJson({
          'items': <Object?>[],
          'pagination': 'invalid',
        }, decodeId),
        throwsFormatException,
      );

      // Missing or non-int metadata
      expect(
        () => PagedResult<int>.fromJson({
          'items': <Object?>[],
          'total': '5',
          'page': 1,
          'per_page': 10,
          'pages': 1,
        }, decodeId),
        throwsFormatException,
      );
      expect(
        () => PagedResult<int>.fromJson({'items': <Object?>[]}, decodeId),
        throwsFormatException,
      );
    });
  });

  group('parseFlexibleDateTime', () {
    test('parses ISO-8601 timestamps', () {
      expect(
        parseFlexibleDateTime('2026-11-27T16:21:04Z'),
        equals(DateTime.utc(2026, 11, 27, 16, 21, 4)),
      );
      expect(
        parseFlexibleDateTime('2026-11-27T10:21:04.123456-06:00'),
        equals(DateTime.parse('2026-11-27T10:21:04.123456-06:00')),
      );
      expect(
        parseFlexibleDateTime('  2026-11-27  '),
        equals(DateTime(2026, 11, 27)),
      );
    });

    test('parses RFC-1123 HTTP dates', () {
      expect(
        parseFlexibleDateTime('Fri, 27 Nov 2026 16:21:04 GMT'),
        equals(DateTime.utc(2026, 11, 27, 16, 21, 4)),
      );
      expect(
        parseFlexibleDateTime('  Sun, 06 Nov 1994 08:49:37 GMT  '),
        equals(DateTime.utc(1994, 11, 6, 8, 49, 37)),
      );
    });

    test('returns null for null, non-string, empty, or invalid input', () {
      expect(parseFlexibleDateTime(null), isNull);
      expect(parseFlexibleDateTime(''), isNull);
      expect(parseFlexibleDateTime('   '), isNull);
      expect(parseFlexibleDateTime(12345), isNull);
      expect(parseFlexibleDateTime(true), isNull);
      expect(parseFlexibleDateTime({'date': '2026-11-27'}), isNull);
      expect(parseFlexibleDateTime('not-a-date'), isNull);
      expect(parseFlexibleDateTime('Fri, 99 Xyz 2026 99:99:99 GMT'), isNull);
    });
  });
}
