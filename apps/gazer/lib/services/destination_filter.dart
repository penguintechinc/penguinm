import '../models/streaming_destination.dart';

/// Infers a [StreamingProtocol] from an endpoint [url], or `null` if the URL
/// does not match any supported scheme or WHIP/WHEP path convention.
///
/// Recognizes:
/// - `rtmp://...` -> [StreamingProtocol.rtmp]
/// - `rtmps://...` -> [StreamingProtocol.rtmps]
/// - `srt://...` -> [StreamingProtocol.srt]
/// - `http(s)://.../whip` -> [StreamingProtocol.whip]
/// - `http(s)://.../whep` -> [StreamingProtocol.whep]
StreamingProtocol? inferProtocolFromUrl(String url) {
  final String trimmed = url.trim();
  if (trimmed.isEmpty) return null;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null || uri.scheme.isEmpty) return null;

  switch (uri.scheme.toLowerCase()) {
    case 'rtmp':
      return StreamingProtocol.rtmp;
    case 'rtmps':
      return StreamingProtocol.rtmps;
    case 'srt':
      return StreamingProtocol.srt;
    case 'http':
    case 'https':
      final List<String> segments = uri.pathSegments
          .where((String s) => s.isNotEmpty)
          .toList();
      if (segments.isEmpty) return null;
      final String last = segments.last.toLowerCase();
      if (last == 'whip') return StreamingProtocol.whip;
      if (last == 'whep') return StreamingProtocol.whep;
      return null;
    default:
      return null;
  }
}

/// Pure protocol filtering and chip-badge counting for [WaddlesDestination]
/// lists.
class DestinationFilter {
  /// Returns every destination in [all] matching [filter], preserving input
  /// order.
  ///
  /// [DestinationProtocolFilter.supportedPublish] (the default filter) keeps
  /// only endpoints whose protocol Gazer can publish to directly (`rtmp` per
  /// Ruling R40).
  static List<WaddlesDestination> filter(
    List<WaddlesDestination> all,
    DestinationProtocolFilter filter,
  ) {
    switch (filter) {
      case DestinationProtocolFilter.supportedPublish:
        return all
            .where((WaddlesDestination d) => d.protocol.supportedForPublish)
            .toList();
      case DestinationProtocolFilter.rtmp:
        return all
            .where(
              (WaddlesDestination d) => d.protocol == StreamingProtocol.rtmp,
            )
            .toList();
      case DestinationProtocolFilter.rtmps:
        return all
            .where(
              (WaddlesDestination d) => d.protocol == StreamingProtocol.rtmps,
            )
            .toList();
      case DestinationProtocolFilter.whip:
        return all
            .where(
              (WaddlesDestination d) => d.protocol == StreamingProtocol.whip,
            )
            .toList();
      case DestinationProtocolFilter.whep:
        return all
            .where(
              (WaddlesDestination d) => d.protocol == StreamingProtocol.whep,
            )
            .toList();
      case DestinationProtocolFilter.srt:
        return all
            .where(
              (WaddlesDestination d) => d.protocol == StreamingProtocol.srt,
            )
            .toList();
      case DestinationProtocolFilter.all:
        return List<WaddlesDestination>.of(all);
    }
  }

  /// Counts how many entries in [all] match each [DestinationProtocolFilter],
  /// for rendering counts on protocol filter chips.
  static Map<DestinationProtocolFilter, int> countsByFilter(
    List<WaddlesDestination> all,
  ) {
    int supportedPublish = 0;
    int rtmp = 0;
    int rtmps = 0;
    int whip = 0;
    int whep = 0;
    int srt = 0;

    for (final WaddlesDestination d in all) {
      if (d.protocol.supportedForPublish) supportedPublish += 1;
      switch (d.protocol) {
        case StreamingProtocol.rtmp:
          rtmp += 1;
        case StreamingProtocol.rtmps:
          rtmps += 1;
        case StreamingProtocol.whip:
          whip += 1;
        case StreamingProtocol.whep:
          whep += 1;
        case StreamingProtocol.srt:
          srt += 1;
      }
    }

    return <DestinationProtocolFilter, int>{
      DestinationProtocolFilter.supportedPublish: supportedPublish,
      DestinationProtocolFilter.rtmp: rtmp,
      DestinationProtocolFilter.rtmps: rtmps,
      DestinationProtocolFilter.whip: whip,
      DestinationProtocolFilter.whep: whep,
      DestinationProtocolFilter.srt: srt,
      DestinationProtocolFilter.all: all.length,
    };
  }
}
