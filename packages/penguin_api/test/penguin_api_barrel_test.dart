/// Verifies the `penguin_api` barrel actually exports the package's public
/// surface (not just that it imports cleanly) — a regression test for a
/// barrel that silently stops re-exporting a symbol.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_api/penguin_api.dart';

void main() {
  test('barrel exports RetryPolicy with its documented defaults', () {
    const policy = RetryPolicy();

    expect(policy.maxAttempts, equals(3));
    expect(policy, isNotNull);
  });

  test('barrel exports PagedResult and parseFlexibleDateTime', () {
    final page = PagedResult<int>.fromJson({
      'items': [
        {'value': 1},
      ],
      'total': 1,
      'page': 1,
      'per_page': 10,
      'pages': 1,
    }, (json) => json['value'] as int);

    expect(page.items, equals([1]));
    expect(
      parseFlexibleDateTime('2026-11-27T16:21:04Z'),
      equals(DateTime.utc(2026, 11, 27, 16, 21, 4)),
    );
  });

  test('barrel exports SseEvent and parseSseStream', () async {
    const event = SseEvent(event: 'ping', data: '{}');
    expect(event.event, equals('ping'));
    expect(event.data, equals('{}'));

    final decoded = await parseSseStream(
      Stream<List<int>>.value('event: ping\ndata: {}\n\n'.codeUnits),
    ).toList();
    expect(decoded, equals(const <SseEvent>[event]));
  });
}
