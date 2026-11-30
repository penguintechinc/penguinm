import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/models/streaming_destination.dart';
import 'package:gazer/services/destination_filter.dart';

void main() {
  WaddlesDestination makeDest(String id, StreamingProtocol protocol) =>
      WaddlesDestination(
        id: id,
        communityId: 'comm-1',
        communityName: 'HQ',
        label: id,
        protocol: protocol,
        url: 'rtmp://ingest.waddles.app/live',
        kind: WaddlesEndpointKind.broadcastIngest,
        streamKeySet: true,
        enabled: true,
        canManageKey: protocol.supportedForPublish,
      );

  group('inferProtocolFromUrl', () {
    test('infers RTMP, RTMPS, SRT, WHIP, and WHEP URLs', () {
      expect(
        inferProtocolFromUrl('rtmp://ingest.waddles.app/live'),
        StreamingProtocol.rtmp,
      );
      expect(
        inferProtocolFromUrl('RTMPS://ingest.waddles.app/live'),
        StreamingProtocol.rtmps,
      );
      expect(
        inferProtocolFromUrl('srt://ingest.waddles.app:9000?streamid=abc'),
        StreamingProtocol.srt,
      );
      expect(
        inferProtocolFromUrl('https://waddles.app/rtc/rooms/abc/whip'),
        StreamingProtocol.whip,
      );
      expect(
        inferProtocolFromUrl('http://10.0.2.2:8080/rtc/rooms/abc/whip/'),
        StreamingProtocol.whip,
      );
      expect(
        inferProtocolFromUrl('https://waddles.app/rtc/rooms/abc/whep'),
        StreamingProtocol.whep,
      );
    });

    test('returns null for empty, unsupported, or ambiguous URLs', () {
      expect(inferProtocolFromUrl(''), isNull);
      expect(inferProtocolFromUrl('   '), isNull);
      expect(inferProtocolFromUrl('https://waddles.app'), isNull);
      expect(inferProtocolFromUrl('https://waddles.app/live/stream'), isNull);
      expect(inferProtocolFromUrl('ftp://waddles.app/live'), isNull);
      expect(inferProtocolFromUrl('not-a-url'), isNull);
    });
  });

  group('DestinationFilter', () {
    final all = <WaddlesDestination>[
      makeDest('rtmp-1', StreamingProtocol.rtmp),
      makeDest('rtmps-1', StreamingProtocol.rtmps),
      makeDest('whip-1', StreamingProtocol.whip),
      makeDest('whep-1', StreamingProtocol.whep),
      makeDest('srt-1', StreamingProtocol.srt),
      makeDest('rtmp-2', StreamingProtocol.rtmp),
    ];

    test(
      'supportedPublish keeps only Ruling-R40 publishable endpoints (RTMP)',
      () {
        final filtered = DestinationFilter.filter(
          all,
          DestinationProtocolFilter.supportedPublish,
        );
        expect(filtered.map((d) => d.id), ['rtmp-1', 'rtmp-2']);
      },
    );

    test('individual protocol filters and all return exact matches', () {
      expect(
        DestinationFilter.filter(
          all,
          DestinationProtocolFilter.rtmp,
        ).map((d) => d.id),
        ['rtmp-1', 'rtmp-2'],
      );
      expect(
        DestinationFilter.filter(
          all,
          DestinationProtocolFilter.rtmps,
        ).map((d) => d.id),
        ['rtmps-1'],
      );
      expect(
        DestinationFilter.filter(
          all,
          DestinationProtocolFilter.whip,
        ).map((d) => d.id),
        ['whip-1'],
      );
      expect(
        DestinationFilter.filter(
          all,
          DestinationProtocolFilter.whep,
        ).map((d) => d.id),
        ['whep-1'],
      );
      expect(
        DestinationFilter.filter(
          all,
          DestinationProtocolFilter.srt,
        ).map((d) => d.id),
        ['srt-1'],
      );
      expect(
        DestinationFilter.filter(
          all,
          DestinationProtocolFilter.all,
        ).map((d) => d.id),
        ['rtmp-1', 'rtmps-1', 'whip-1', 'whep-1', 'srt-1', 'rtmp-2'],
      );
    });

    test(
      'countsByFilter reports accurate badge counts for every filter value',
      () {
        final counts = DestinationFilter.countsByFilter(all);
        expect(counts, <DestinationProtocolFilter, int>{
          DestinationProtocolFilter.supportedPublish: 2,
          DestinationProtocolFilter.rtmp: 2,
          DestinationProtocolFilter.rtmps: 1,
          DestinationProtocolFilter.whip: 1,
          DestinationProtocolFilter.whep: 1,
          DestinationProtocolFilter.srt: 1,
          DestinationProtocolFilter.all: 6,
        });

        final emptyCounts = DestinationFilter.countsByFilter(const []);
        for (final f in DestinationProtocolFilter.values) {
          expect(emptyCounts[f], 0);
        }
      },
    );
  });
}
