import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/models/streaming_destination.dart';

void main() {
  group('StreamingProtocol', () {
    test(
      'assigns unique integer codes, wire names, display labels, and Ruling R40 publish support',
      () {
        expect(StreamingProtocol.rtmp.code, 1);
        expect(StreamingProtocol.rtmps.code, 2);
        expect(StreamingProtocol.whip.code, 3);
        expect(StreamingProtocol.whep.code, 4);
        expect(StreamingProtocol.srt.code, 5);

        expect(StreamingProtocol.rtmp.supportedForPublish, isTrue);
        // Ruling R40: RootEncoder 2.8.1 lacks TLS hostname verification.
        expect(StreamingProtocol.rtmps.supportedForPublish, isFalse);
        expect(StreamingProtocol.whip.supportedForPublish, isFalse);
        expect(StreamingProtocol.whep.supportedForPublish, isFalse);
        expect(StreamingProtocol.srt.supportedForPublish, isFalse);

        expect(StreamingProtocol.rtmp.displayLabel, 'RTMP');
        expect(StreamingProtocol.rtmps.displayLabel, 'RTMPS');
        expect(StreamingProtocol.whip.displayLabel, 'WHIP');
        expect(StreamingProtocol.whep.displayLabel, 'WHEP');
        expect(StreamingProtocol.srt.displayLabel, 'SRT');
      },
    );

    test('fromCode resolves known codes and returns null for unknown', () {
      for (final p in StreamingProtocol.values) {
        expect(StreamingProtocol.fromCode(p.code), p);
      }
      expect(StreamingProtocol.fromCode(0), isNull);
      expect(StreamingProtocol.fromCode(99), isNull);
    });

    test(
      'fromWireName parses case-insensitively and returns null for bad input',
      () {
        expect(StreamingProtocol.fromWireName('RTMP'), StreamingProtocol.rtmp);
        expect(
          StreamingProtocol.fromWireName(' rtmps '),
          StreamingProtocol.rtmps,
        );
        expect(StreamingProtocol.fromWireName('WhIp'), StreamingProtocol.whip);
        expect(StreamingProtocol.fromWireName('whep'), StreamingProtocol.whep);
        expect(StreamingProtocol.fromWireName('srt'), StreamingProtocol.srt);
        expect(StreamingProtocol.fromWireName(null), isNull);
        expect(StreamingProtocol.fromWireName('hls'), isNull);
      },
    );
  });

  group('WaddlesEndpointKind', () {
    test('has distinct integer codes', () {
      expect(WaddlesEndpointKind.broadcastIngest.code, 1);
      expect(WaddlesEndpointKind.callRoomWhip.code, 2);
      expect(WaddlesEndpointKind.callRoomWhep.code, 3);
    });
  });

  group('BridgePlatform & BridgeResolution', () {
    test('BridgePlatform has stable codes, labels, URLs, and lookups', () {
      expect(BridgePlatform.values.map((p) => (p.code, p.wireName)).toList(), [
        (1, 'twitch'),
        (2, 'youtube'),
        (3, 'facebook'),
        (4, 'kick'),
        (5, 'custom'),
      ]);
      expect(BridgePlatform.twitch.defaultRtmpUrl, 'rtmp://live.twitch.tv/app');
      expect(
        BridgePlatform.youtube.defaultRtmpUrl,
        'rtmp://a.rtmp.youtube.com/live2',
      );
      expect(
        BridgePlatform.facebook.defaultRtmpUrl,
        'rtmps://live-api-s.facebook.com:443/rtmp/',
      );
      expect(
        BridgePlatform.kick.defaultRtmpUrl,
        'rtmps://fa723fc1b171.global-contribute.live-video.net/app',
      );
      expect(BridgePlatform.custom.defaultRtmpUrl, isEmpty);
      expect(BridgePlatform.twitch.displayLabel, 'Twitch');
      expect(BridgePlatform.custom.displayLabel, 'Custom RTMP');

      for (final p in BridgePlatform.values) {
        expect(BridgePlatform.fromCode(p.code), p);
        expect(BridgePlatform.fromWireName(' ${p.wireName.toUpperCase()} '), p);
      }
      expect(BridgePlatform.fromCode(0), isNull);
      expect(BridgePlatform.fromWireName(null), isNull);
      expect(BridgePlatform.fromWireName('unknown'), isNull);
    });

    test('BridgeResolution has stable codes, labels, and lookups', () {
      expect(
        BridgeResolution.values.map((r) => (r.code, r.wireName)).toList(),
        [(1, '720p'), (2, '1080p'), (3, '1440p'), (4, '2160p')],
      );
      expect(BridgeResolution.p1440.displayLabel, '1440p (2K)');
      expect(BridgeResolution.p2160.displayLabel, '2160p (4K)');

      for (final r in BridgeResolution.values) {
        expect(BridgeResolution.fromCode(r.code), r);
        expect(
          BridgeResolution.fromWireName(' ${r.wireName.toUpperCase()} '),
          r,
        );
      }
      expect(BridgeResolution.fromCode(99), isNull);
      expect(BridgeResolution.fromWireName(null), isNull);
      expect(BridgeResolution.fromWireName('480p'), isNull);
    });
  });

  group('StreamingBridge', () {
    const bridge = StreamingBridge(
      id: '33333333-3333-3333-3333-333333333333',
      platform: BridgePlatform.twitch,
      rtmpUrl: 'rtmp://live.twitch.tv',
      maxResolution: BridgeResolution.p1080,
      videoCodec: 'h264',
      enabled: true,
      forceCut: false,
    );

    test('supports equality, hashCode, copyWith, and URL redaction', () {
      final copy = bridge.copyWith();
      expect(copy, bridge);
      expect(copy.hashCode, bridge.hashCode);

      final updated = bridge.copyWith(
        id: '44444444-4444-4444-4444-444444444444',
        platform: BridgePlatform.facebook,
        rtmpUrl: 'rtmps://live-api-s.facebook.com:443',
        maxResolution: BridgeResolution.p1440,
        videoCodec: 'hevc',
        enabled: false,
        forceCut: true,
      );
      expect(updated, isNot(bridge));
      expect(updated.platform, BridgePlatform.facebook);
      expect(updated.maxResolution, BridgeResolution.p1440);
      expect(updated.forceCut, isTrue);

      expect(
        StreamingBridge.redactRtmpUrl(
          'rtmp://user:pass@live.twitch.tv:1935/app/live_secret?token=abc#f',
        ),
        'rtmp://live.twitch.tv:1935',
      );
      expect(
        StreamingBridge.redactRtmpUrl(
          'rtmps://live-api-s.facebook.com:443/rtmp/',
        ),
        'rtmps://live-api-s.facebook.com:443',
      );
      expect(StreamingBridge.redactRtmpUrl('   '), '');
      expect(StreamingBridge.redactRtmpUrl('not a uri'), '');
    });

    test('toString never exposes secret path/query fragments', () {
      const leaky = StreamingBridge(
        id: '55555555-5555-5555-5555-555555555555',
        platform: BridgePlatform.custom,
        rtmpUrl: 'rtmp://relay.example.com/app/test-secret-0000?auth=xyz',
      );
      final text = leaky.toString();
      expect(text, contains('rtmp://relay.example.com'));
      expect(text, isNot(contains('test-secret-0000')));
      expect(text, isNot(contains('auth=xyz')));
    });
  });

  group('WaddlesDestination', () {
    const base = WaddlesDestination(
      id: 'ingest:comm-1',
      communityId: '11111111-1111-1111-1111-111111111111',
      communityName: 'Penguin HQ',
      label: 'Penguin HQ Broadcast',
      protocol: StreamingProtocol.rtmp,
      url: 'rtmp://ingest.waddles.app/live/secret-segment',
      kind: WaddlesEndpointKind.broadcastIngest,
      streamKeySet: true,
      streamKeyFingerprint: 'wbsk_****1234',
      videoCodec: 'h264',
      audioCodec: 'aac',
      enabled: true,
      canManageKey: true,
      forwardingPlatforms: <String>['twitch', 'youtube'],
    );

    test(
      'supports value equality, hashCode, copyWith, and isSupportedForPublish',
      () {
        final copy = base.copyWith();
        expect(copy, base);
        expect(copy.hashCode, base.hashCode);
        expect(base.isSupportedForPublish, isTrue);

        final updated = base.copyWith(
          id: 'ingest:comm-2',
          communityId: '22222222-2222-2222-2222-222222222222',
          communityName: 'Other',
          label: 'Other Broadcast',
          protocol: StreamingProtocol.srt,
          url: 'srt://ingest.waddles.app:9000',
          kind: WaddlesEndpointKind.callRoomWhip,
          streamKeySet: false,
          streamKeyFingerprint: 'wbsk_****9999',
          videoCodec: 'hevc',
          audioCodec: 'opus',
          enabled: false,
          canManageKey: false,
          configExists: false,
          forwardingPlatforms: const <String>['kick'],
          forwardingBridges: const <StreamingBridge>[
            StreamingBridge(
              id: '66666666-6666-6666-6666-666666666666',
              platform: BridgePlatform.kick,
              rtmpUrl: 'rtmps://fa723fc1b171.global-contribute.live-video.net',
            ),
          ],
        );
        expect(updated, isNot(base));
        expect(updated.isSupportedForPublish, isFalse);
        expect(base.configExists, isTrue);
        expect(updated.configExists, isFalse);
        expect(updated.forwardingPlatforms, const <String>['kick']);
        expect(updated.forwardingBridges, hasLength(1));
      },
    );

    test('toString masks the trailing URL path segment', () {
      final text = base.toString();
      expect(text, contains('ingest:comm-1'));
      expect(text, isNot(contains('secret-segment')));
    });
  });

  group('WaddlesSession', () {
    const session = WaddlesSession(
      serverUrl: 'https://waddles.app',
      token: 'eyJhbGciOiJIUzI1NiJ9.super-secret-jwt-payload.sig9876',
      userId: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
      displayName: 'penguin_dev',
      tenantSlug: 'penguintech',
    );

    test(
      'round-trips through JSON, supports equality/copyWith, and extracts serverHost',
      () {
        final decoded = WaddlesSession.fromJson(session.toJson());
        expect(decoded, session);
        expect(decoded.hashCode, session.hashCode);
        expect(session.serverHost, 'waddles.app');

        final localSession = session.copyWith(
          serverUrl: 'http://10.0.2.2:8080',
          token: 'tok_other_5555',
          userId: 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
          displayName: 'tester',
          tenantSlug: 'beta',
        );
        expect(localSession.serverHost, '10.0.2.2:8080');
        expect(localSession, isNot(session));

        const malformedUrlSession = WaddlesSession(
          serverUrl: 'not a uri',
          token: 'abc',
          userId: 'u1',
          displayName: 'u1',
        );
        expect(malformedUrlSession.serverHost, 'not a uri');
      },
    );

    test('toString masks the JWT token', () {
      final text = session.toString();
      expect(text, contains('****9876'));
      expect(text, isNot(contains('super-secret-jwt-payload')));
    });
  });

  group('WaddlesKeyMintResult', () {
    const dest = WaddlesDestination(
      id: 'ingest:c1',
      communityId: 'c1',
      communityName: 'HQ',
      label: 'HQ Broadcast',
      protocol: StreamingProtocol.rtmp,
      url: 'rtmp://ingest.waddles.app/live',
      kind: WaddlesEndpointKind.broadcastIngest,
      streamKeySet: true,
      enabled: true,
      canManageKey: true,
    );

    test('supports equality, hashCode, and masks streamKey in toString', () {
      const a = WaddlesKeyMintResult(
        destination: dest,
        streamKey: 'test-key-0000-4321',
      );
      const b = WaddlesKeyMintResult(
        destination: dest,
        streamKey: 'test-key-0000-4321',
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.toString(), contains('****4321'));
      expect(a.toString(), isNot(contains('test-key-0000')));
    });
  });
}
