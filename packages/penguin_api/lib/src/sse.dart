import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// A single decoded Server-Sent Events (SSE) frame containing an [event] name
/// and its joined UTF-8 [data] payload.
@immutable
class SseEvent {
  /// Creates an SSE frame with [event] name and [data] payload.
  const SseEvent({required this.event, required this.data});

  /// Event type declared by `event:` (defaults to `'message'` when omitted).
  final String event;

  /// Joined `data:` payload lines for this frame.
  final String data;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is SseEvent && other.event == event && other.data == data;
  }

  @override
  int get hashCode => Object.hash(event, data);

  @override
  String toString() => 'SseEvent(event: $event, data: $data)';
}

/// Decodes a UTF-8 SSE [byteStream] incrementally into [SseEvent] frames.
///
/// Supports `event:` and multi-line `data:` fields, CRLF and LF line endings,
/// ignores comment lines (`:...`) and unknown fields, and emits any pending
/// frame when the stream ends without a trailing blank line. When [idleTimeout]
/// is supplied, exceeding that interval without incoming bytes emits a
/// [TimeoutException] and closes the stream.
Stream<SseEvent> parseSseStream(
  Stream<List<int>> byteStream, {
  Duration? idleTimeout,
}) async* {
  final guardedBytes = idleTimeout == null
      ? byteStream
      : byteStream.timeout(
          idleTimeout,
          onTimeout: (sink) {
            sink.addError(
              TimeoutException('SSE stream idle timeout', idleTimeout),
            );
            sink.close();
          },
        );

  final lines = guardedBytes
      .transform(utf8.decoder)
      .transform(const LineSplitter());

  var eventName = 'message';
  final dataLines = <String>[];

  await for (final line in lines) {
    if (line.isEmpty) {
      if (dataLines.isNotEmpty) {
        yield SseEvent(event: eventName, data: dataLines.join('\n'));
        eventName = 'message';
        dataLines.clear();
      }
      continue;
    }

    // Comment / heartbeat lines start with ':' and do not dispatch events.
    if (line.startsWith(':')) {
      continue;
    }

    if (line.startsWith('event:')) {
      final raw = line.substring(6).trim();
      eventName = raw.isEmpty ? 'message' : raw;
    } else if (line.startsWith('data:')) {
      // Per SSE spec, strip at most one leading space after 'data:'.
      final value = line.startsWith('data: ')
          ? line.substring(6)
          : line.substring(5);
      dataLines.add(value);
    }
  }

  if (dataLines.isNotEmpty) {
    yield SseEvent(event: eventName, data: dataLines.join('\n'));
  }
}
