import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/models/streaming_destination.dart';
import 'package:gazer/services/gazer_log.dart';
import 'package:gazer/services/waddles_client.dart';
import 'package:gazer/telemetry/gazer_telemetry.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late List<String> logLines;

  setUp(() {
    logLines = <String>[];
    GazerLog.sink = logLines.add;
  });

  tearDown(() {
    GazerLog.resetForTest();
    GazerTelemetry.resetForTest();
  });

  const session = WaddlesSession(
    serverUrl: 'https://waddles.app',
    token: 'jwt-super-secret-token-4321',
    userId: '11111111-1111-1111-1111-111111111111',
    displayName: 'penguin',
  );

  group('WaddlesClient.normalizeServerUrl', () {
    test(
      'accepts https URLs (including dal2alpha :8443) and strips trailing slashes',
      () {
        expect(
          WaddlesClient.normalizeServerUrl('https://Waddles.App///').toString(),
          'https://waddles.app',
        );
        expect(
          WaddlesClient.normalizeServerUrl(
            'https://waddles-alpha.penguintech.cloud:8443/',
          ).toString(),
          'https://waddles-alpha.penguintech.cloud:8443',
        );
        expect(
          WaddlesClient.normalizeServerUrl(
            'https://waddles.penguintech.cloud:8443/sub/',
          ).toString(),
          'https://waddles.penguintech.cloud:8443/sub',
        );
      },
    );

    test('prepends https:// for bare hosts with or without port and path', () {
      expect(
        WaddlesClient.normalizeServerUrl('waddles.app').toString(),
        'https://waddles.app',
      );
      expect(
        WaddlesClient.normalizeServerUrl(
          'waddles-alpha.penguintech.cloud:8443',
        ).toString(),
        'https://waddles-alpha.penguintech.cloud:8443',
      );
      expect(
        WaddlesClient.normalizeServerUrl(
          'Waddles-Alpha.PenguinTech.Cloud:8443/sub///',
        ).toString(),
        'https://waddles-alpha.penguintech.cloud:8443/sub',
      );
    });

    test('accepts http strictly for explicit dev loopback hosts', () {
      expect(
        WaddlesClient.normalizeServerUrl('http://10.0.2.2:5000/').toString(),
        'http://10.0.2.2:5000',
      );
      expect(
        WaddlesClient.normalizeServerUrl('http://127.0.0.1:8000').toString(),
        'http://127.0.0.1:8000',
      );
      expect(
        WaddlesClient.normalizeServerUrl('http://localhost:8000').toString(),
        'http://localhost:8000',
      );
    });

    test(
      'rejects insecure non-loopback http, bad schemes, whitespace, userinfo, queries, fragments, and malformed hosts',
      () {
        for (final bad in <String>[
          '',
          '   ',
          'waddles.app extra',
          'http://waddles.app',
          'http://waddles-alpha.penguintech.cloud:8443',
          'http://192.168.1.10:8080',
          'ftp://waddles.app',
          'rtmp://waddles.app',
          'javascript:alert(1)',
          'mailto:user@waddles.app',
          'file:/etc/passwd',
          'http:waddles.app',
          'https://user:pass@waddles.app',
          'user:pass@waddles.app',
          'https://waddles.app?foo=bar',
          'waddles.app?foo=bar',
          'https://waddles.app#frag',
          'waddles.app#frag',
          'https://',
          ':8443',
          '.waddles.app',
          'waddles..app',
          'waddles.app:99999',
        ]) {
          expect(
            () => WaddlesClient.normalizeServerUrl(bad),
            throwsA(
              isA<WaddlesAuthException>().having(
                (WaddlesAuthException e) => e.kind,
                'kind',
                WaddlesAuthErrorKind.invalidServerUrl,
              ),
            ),
            reason: 'input=$bad',
          );
        }
      },
    );
  });

  group('WaddlesClient.login', () {
    test('succeeds on 200 and never logs email, password, or token', () async {
      late http.Request captured;
      final client = WaddlesClient(
        client: MockClient((http.Request request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'token': 'jwt-very-secret-token-7777',
              'user': {
                'id': '22222222-2222-2222-2222-222222222222',
                'username': 'penguindev',
              },
            }),
            200,
          );
        }),
      );

      final result = await client.login(
        serverUrl: 'https://waddles.app/',
        email: 'secret-user@example.com',
        password: 'SuperSecretPassword!99',
        tenantSlug: ' penguintech ',
      );

      expect(captured.url.toString(), 'https://waddles.app/api/v1/auth/login');
      final sentBody = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(sentBody['email'], 'secret-user@example.com');
      expect(sentBody['password'], 'SuperSecretPassword!99');
      expect(sentBody['tenantSlug'], 'penguintech');

      expect(result.serverUrl, 'https://waddles.app');
      expect(result.token, 'jwt-very-secret-token-7777');
      expect(result.userId, '22222222-2222-2222-2222-222222222222');
      expect(result.displayName, 'penguindev');
      expect(result.tenantSlug, 'penguintech');

      final joinedLogs = logLines.join('\n');
      expect(joinedLogs, isNot(contains('secret-user@example.com')));
      expect(joinedLogs, isNot(contains('SuperSecretPassword!99')));
      expect(joinedLogs, isNot(contains('jwt-very-secret-token-7777')));
    });

    test(
      'maps 401 to invalidCredentials and 403 requiresVerification to emailVerificationRequired',
      () async {
        final invalidClient = WaddlesClient(
          client: MockClient(
            (_) async => http.Response('{"error":"bad"}', 401),
          ),
        );
        await expectLater(
          invalidClient.login(
            serverUrl: 'https://waddles.app',
            email: 'a@b.com',
            password: 'wrong',
          ),
          throwsA(
            isA<WaddlesAuthException>().having(
              (e) => e.kind,
              'kind',
              WaddlesAuthErrorKind.invalidCredentials,
            ),
          ),
        );

        final verifyClient = WaddlesClient(
          client: MockClient(
            (_) async =>
                http.Response(jsonEncode({'requiresVerification': true}), 403),
          ),
        );
        await expectLater(
          verifyClient.login(
            serverUrl: 'https://waddles.app',
            email: 'a@b.com',
            password: 'pw',
          ),
          throwsA(
            isA<WaddlesAuthException>().having(
              (e) => e.kind,
              'kind',
              WaddlesAuthErrorKind.emailVerificationRequired,
            ),
          ),
        );

        final forbiddenJsonClient = WaddlesClient(
          client: MockClient(
            (_) async => http.Response(jsonEncode({'error': 'blocked'}), 403),
          ),
        );
        await expectLater(
          forbiddenJsonClient.login(
            serverUrl: 'https://waddles.app',
            email: 'a@b.com',
            password: 'pw',
          ),
          throwsA(
            isA<WaddlesApiException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  WaddlesApiErrorKind.accessBlocked,
                )
                .having((e) => e.statusCode, 'statusCode', 403),
          ),
        );

        final forbiddenHtmlClient = WaddlesClient(
          client: MockClient(
            (_) async => http.Response(
              '<html><body>Cloudflare Access Denied SECRET-BODY</body></html>',
              403,
            ),
          ),
        );
        try {
          await forbiddenHtmlClient.login(
            serverUrl: 'https://waddles.app',
            email: 'a@b.com',
            password: 'pw',
          );
          fail('expected WaddlesApiException');
        } on WaddlesApiException catch (e) {
          expect(e.kind, WaddlesApiErrorKind.accessBlocked);
          expect(e.statusCode, 403);
          expect(e.message, isNot(contains('SECRET-BODY')));
          expect(logLines.join('\n'), isNot(contains('SECRET-BODY')));
        }
      },
    );

    test(
      'classifies HTTP status codes, malformed payloads, and transport errors into all WaddlesApiErrorKind variants',
      () async {
        final statusCases = <(int, WaddlesApiErrorKind)>[
          (404, WaddlesApiErrorKind.endpointNotFound),
          (429, WaddlesApiErrorKind.rateLimited),
          (500, WaddlesApiErrorKind.serverUnavailable),
          (503, WaddlesApiErrorKind.serverUnavailable),
          (418, WaddlesApiErrorKind.unexpectedResponse),
        ];
        for (final (int code, WaddlesApiErrorKind expectedKind)
            in statusCases) {
          final client = WaddlesClient(
            client: MockClient((_) async => http.Response('err', code)),
          );
          await expectLater(
            client.login(
              serverUrl: 'https://waddles.app',
              email: 'a@b.com',
              password: 'p',
            ),
            throwsA(
              isA<WaddlesApiException>()
                  .having((e) => e.kind, 'kind', expectedKind)
                  .having((e) => e.statusCode, 'statusCode', code),
            ),
            reason: 'status=$code',
          );
        }

        final html200 = WaddlesClient(
          client: MockClient(
            (_) async =>
                http.Response('<html><body>Sign in</body></html>', 200),
          ),
        );
        await expectLater(
          html200.login(
            serverUrl: 'https://waddles.app',
            email: 'a@b.com',
            password: 'p',
          ),
          throwsA(
            isA<WaddlesApiException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  WaddlesApiErrorKind.unexpectedResponse,
                )
                .having((e) => e.statusCode, 'statusCode', 200),
          ),
        );

        final malformed = WaddlesClient(
          client: MockClient(
            (_) async => http.Response(jsonEncode({'success': true}), 200),
          ),
        );
        await expectLater(
          malformed.login(
            serverUrl: 'https://waddles.app',
            email: 'a@b.com',
            password: 'p',
          ),
          throwsA(
            isA<WaddlesApiException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  WaddlesApiErrorKind.unexpectedResponse,
                )
                .having((e) => e.statusCode, 'statusCode', 200),
          ),
        );

        final transportCases = <(Object, WaddlesApiErrorKind)>[
          (TimeoutException('timed out'), WaddlesApiErrorKind.timeout),
          (
            const HandshakeException('cert verify failed'),
            WaddlesApiErrorKind.tlsError,
          ),
          (const TlsException('tls alert'), WaddlesApiErrorKind.tlsError),
          (
            const SocketException('network unreachable'),
            WaddlesApiErrorKind.networkUnreachable,
          ),
          (
            http.ClientException('offline'),
            WaddlesApiErrorKind.networkUnreachable,
          ),
          (
            StateError('unexpected client state'),
            WaddlesApiErrorKind.unexpectedResponse,
          ),
        ];
        for (final (Object thrown, WaddlesApiErrorKind expectedKind)
            in transportCases) {
          final client = WaddlesClient(
            client: MockClient((_) async => throw thrown),
          );
          await expectLater(
            client.login(
              serverUrl: 'https://waddles.app',
              email: 'a@b.com',
              password: 'p',
            ),
            throwsA(
              isA<WaddlesApiException>()
                  .having((e) => e.kind, 'kind', expectedKind)
                  .having((e) => e.statusCode, 'statusCode', isNull),
            ),
            reason: 'thrown=${thrown.runtimeType}',
          );
        }
      },
    );
  });

  group('WaddlesClient.fetchDestinations', () {
    test(
      'uses GET /api/v1/user/streaming/endpoints first and parses both snake_case and camelCase endpoints',
      () async {
        final pathsCalled = <String>[];
        final client = WaddlesClient(
          client: MockClient((http.Request req) async {
            pathsCalled.add(req.url.path);
            expect(req.headers['authorization'], 'Bearer ${session.token}');
            return http.Response(
              jsonEncode({
                'endpoints': [
                  {
                    'id': 'ep-rtmp',
                    'community_id': 'c-1',
                    'community_name': 'Penguin HQ',
                    'label': 'HQ RTMP',
                    'protocol': 'rtmp',
                    'url': 'rtmp://ingest.waddles.app/live',
                    'direction': 'publish',
                    'stream_key_set': true,
                    'stream_key_fingerprint': 'wbsk_****1111',
                    'video_codec': 'h264',
                    'audio_codec': 'aac',
                    'enabled': true,
                    'can_manage_key': true,
                    'forwarding_platforms': ['youtube', 'twitch'],
                    'forwarding_bridges': [
                      {
                        'id': '00000000-0000-0000-0000-000000000001',
                        'platform': 'youtube',
                        'rtmp_url': 'rtmp://a.rtmp.youtube.com/live2',
                        'max_resolution': '1080p',
                        'enabled': true,
                        'force_cut': false,
                      },
                    ],
                  },
                  {
                    'id': 'ep-whip',
                    'communityId': 'c-1',
                    'communityName': 'Penguin HQ',
                    'label': 'Stage WHIP',
                    'protocol': 'whip',
                    'url': 'https://waddles.app/rtc/rooms/stage/whip',
                    'direction': 'publish',
                    'streamKeySet': false,
                    'canManageKey': false,
                    'forwardingPlatforms': <String>[],
                  },
                  {
                    'id': 'ep-whep',
                    'communityId': 'c-1',
                    'communityName': 'Penguin HQ',
                    'label': 'Stage WHEP',
                    'protocol': 'whep',
                    'url': 'https://waddles.app/rtc/rooms/stage/whep',
                    'direction': 'playback',
                  },
                  {
                    'id': 'ep-srt',
                    'community_id': 'c-2',
                    'community_name': 'Studio',
                    'url': 'srt://ingest.waddles.app:9000',
                  },
                ],
              }),
              200,
            );
          }),
        );

        final destinations = await client.fetchDestinations(session);

        expect(pathsCalled, ['/api/v1/user/streaming/endpoints']);
        expect(destinations, hasLength(4));
        expect(destinations[0].protocol, StreamingProtocol.rtmp);
        expect(destinations[0].kind, WaddlesEndpointKind.broadcastIngest);
        expect(destinations[0].forwardingPlatforms, ['twitch', 'youtube']);
        expect(destinations[0].forwardingBridges, hasLength(1));
        expect(
          destinations[0].forwardingBridges.first.platform,
          BridgePlatform.youtube,
        );
        expect(destinations[0].streamKeyFingerprint, 'wbsk_****1111');
        expect(destinations[1].protocol, StreamingProtocol.whip);
        expect(destinations[1].kind, WaddlesEndpointKind.callRoomWhip);
        expect(destinations[2].protocol, StreamingProtocol.whep);
        expect(destinations[2].kind, WaddlesEndpointKind.callRoomWhep);
        expect(destinations[3].protocol, StreamingProtocol.srt);
        expect(destinations[3].label, 'Studio (SRT)');
      },
    );

    test(
      'falls back cleanly on 404/405 to /auth/me + /admin/{id}/streams + /destinations + voice rooms and handles 402/403 gracefully',
      () async {
        final client = WaddlesClient(
          client: MockClient((http.Request req) async {
            switch (req.url.path) {
              case '/api/v1/user/streaming/endpoints':
                return http.Response('not found', 404);
              case '/api/v1/auth/me':
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'user': {
                      'id': session.userId,
                      'username': 'penguin',
                      'isSuperAdmin': false,
                      'communities': [
                        {
                          'id': 'c-admin',
                          'displayName': 'Admin Guild',
                          'role': 'owner',
                        },
                        {'id': 'c-free', 'name': 'Free Guild', 'role': 'admin'},
                        {
                          'id': 'c-member',
                          'displayName': 'Member Guild',
                          'role': 'member',
                        },
                      ],
                    },
                  }),
                  200,
                );
              case '/api/v1/admin/c-admin/streams':
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'config': {
                      'enabled': true,
                      'ingest_url': 'rtmp://ingest.waddles.app/live',
                      'stream_key_set': true,
                      'stream_key_fingerprint': 'wbsk_****aaaa',
                      'video_codec': 'h264',
                      'audio_codec': 'aac',
                      'endpoints': [
                        {
                          'protocol': 'rtmps',
                          'url': 'rtmps://ingest.waddles.app/live',
                          'label': 'Admin Guild RTMPS',
                        },
                        {
                          'protocol': 'srt',
                          'url': 'srt://ingest.waddles.app:9000',
                        },
                      ],
                    },
                  }),
                  200,
                );
              case '/api/v1/admin/c-admin/streams/destinations':
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'destinations': [
                      {
                        'id': '11111111-1111-1111-1111-111111111101',
                        'platform': 'YouTube',
                        'rtmp_url': 'rtmp://a.rtmp.youtube.com/live2/secret123',
                        'max_resolution': '1440p',
                        'video_codec': 'h264',
                        'enabled': true,
                        'force_cut': false,
                      },
                      {
                        'id': '11111111-1111-1111-1111-111111111102',
                        'platform': 'Twitch',
                        'rtmpUrl': 'rtmp://live.twitch.tv/app',
                        'maxResolution': '1080p',
                        'videoCodec': 'h264',
                        'enabled': true,
                        'forceCut': true,
                      },
                      {
                        'id': '11111111-1111-1111-1111-111111111103',
                        'platform': 'Kick',
                        'enabled': false,
                      },
                    ],
                  }),
                  200,
                );
              case '/api/v1/admin/c-free/streams':
                return http.Response('{"error":"upgrade required"}', 402);
              case '/api/v1/community/c-admin/interact/voice/rooms':
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'rooms': [
                      {'room_id': 'room-1', 'name': 'Lounge'},
                    ],
                  }),
                  200,
                );
              case '/api/v1/community/c-free/interact/voice/rooms':
                return http.Response('forbidden', 403);
              case '/api/v1/community/c-member/interact/voice/rooms':
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'rooms': [
                      {
                        'roomId': 'room-2',
                        'label': 'Town Hall',
                        'whipUrl': 'https://rtc.waddles.app/rooms/room-2/whip',
                        'whepUrl': 'https://rtc.waddles.app/rooms/room-2/whep',
                      },
                    ],
                  }),
                  200,
                );
              default:
                return http.Response('unexpected ${req.url.path}', 500);
            }
          }),
        );

        final destinations = await client.fetchDestinations(session);

        expect(destinations.map((d) => (d.id, d.protocol, d.url)).toList(), [
          (
            'endpoint:c-admin:rtmps:0',
            StreamingProtocol.rtmps,
            'rtmps://ingest.waddles.app/live',
          ),
          (
            'endpoint:c-admin:srt:1',
            StreamingProtocol.srt,
            'srt://ingest.waddles.app:9000',
          ),
          (
            'ingest:c-admin',
            StreamingProtocol.rtmp,
            'rtmp://ingest.waddles.app/live',
          ),
          (
            'whip:c-admin:room-1',
            StreamingProtocol.whip,
            'https://waddles.app/rtc/rooms/room-1/whip',
          ),
          (
            'whep:c-admin:room-1',
            StreamingProtocol.whep,
            'https://waddles.app/rtc/rooms/room-1/whep',
          ),
          (
            'whip:c-member:room-2',
            StreamingProtocol.whip,
            'https://rtc.waddles.app/rooms/room-2/whip',
          ),
          (
            'whep:c-member:room-2',
            StreamingProtocol.whep,
            'https://rtc.waddles.app/rooms/room-2/whep',
          ),
        ]);
        final ingest = destinations.firstWhere((d) => d.id == 'ingest:c-admin');
        expect(ingest.forwardingPlatforms, ['twitch', 'youtube']);
        expect(ingest.forwardingBridges, hasLength(3));
        expect(ingest.forwardingBridges[0].platform, BridgePlatform.youtube);
        expect(
          ingest.forwardingBridges[0].rtmpUrl,
          'rtmp://a.rtmp.youtube.com',
        );
        expect(
          ingest.forwardingBridges[0].maxResolution,
          BridgeResolution.p1440,
        );
        expect(ingest.forwardingBridges[1].platform, BridgePlatform.twitch);
        expect(ingest.forwardingBridges[1].forceCut, isTrue);
        expect(ingest.forwardingBridges[2].platform, BridgePlatform.kick);
        expect(ingest.forwardingBridges[2].enabled, isFalse);
        expect(ingest.streamKeySet, isTrue);
        expect(ingest.canManageKey, isTrue);
        expect(ingest.configExists, isTrue);
      },
    );

    test(
      'emits configExists: false placeholder when /admin/{id}/streams returns config: null and promotes to configExists: true on create',
      () async {
        final client = WaddlesClient(
          client: MockClient((http.Request req) async {
            switch (req.url.path) {
              case '/api/v1/user/streaming/endpoints':
                return http.Response('not found', 404);
              case '/api/v1/auth/me':
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'user': {
                      'id': session.userId,
                      'username': 'penguin',
                      'communities': [
                        {
                          'id': 'c-new',
                          'displayName': 'Fresh Guild',
                          'role': 'owner',
                        },
                      ],
                    },
                  }),
                  200,
                );
              case '/api/v1/admin/c-new/streams':
                if (req.method == 'POST') {
                  return http.Response(
                    jsonEncode({
                      'success': true,
                      'streamKey': 'test-new-gateway-key-1234',
                      'config': {
                        'ingest_url': 'rtmp://ingest.waddles.app/live',
                        'stream_key_fingerprint': 'wbsk_****1234',
                        'video_codec': 'h264',
                        'audio_codec': 'aac',
                        'enabled': true,
                      },
                    }),
                    201,
                  );
                }
                return http.Response(
                  jsonEncode({'success': true, 'config': null}),
                  200,
                );
              case '/api/v1/community/c-new/interact/voice/rooms':
                return http.Response(
                  jsonEncode({'success': true, 'rooms': <Object>[]}),
                  200,
                );
              default:
                return http.Response('unexpected ${req.url.path}', 500);
            }
          }),
        );

        final destinations = await client.fetchDestinations(session);
        expect(destinations, hasLength(1));
        final placeholder = destinations.single;
        expect(placeholder.id, 'ingest:c-new');
        expect(placeholder.communityId, 'c-new');
        expect(placeholder.communityName, 'Fresh Guild');
        expect(placeholder.label, 'Fresh Guild Broadcast');
        expect(placeholder.protocol, StreamingProtocol.rtmp);
        expect(placeholder.url, isEmpty);
        expect(placeholder.kind, WaddlesEndpointKind.broadcastIngest);
        expect(placeholder.streamKeySet, isFalse);
        expect(placeholder.enabled, isFalse);
        expect(placeholder.canManageKey, isTrue);
        expect(placeholder.configExists, isFalse);

        final created = await client.createOrRotateStreamKey(
          session: session,
          destination: placeholder,
          rotate: false,
        );
        expect(created.streamKey, 'test-new-gateway-key-1234');
        expect(created.destination.configExists, isTrue);
        expect(created.destination.streamKeySet, isTrue);
        expect(created.destination.enabled, isTrue);
        expect(created.destination.url, 'rtmp://ingest.waddles.app/live');
        expect(created.destination.streamKeyFingerprint, 'wbsk_****1234');
      },
    );

    test(
      'maps 401 or null user from /auth/me or unified endpoint to sessionExpired',
      () async {
        final unified401 = WaddlesClient(
          client: MockClient((_) async => http.Response('unauth', 401)),
        );
        await expectLater(
          unified401.fetchDestinations(session),
          throwsA(
            isA<WaddlesAuthException>().having(
              (e) => e.kind,
              'kind',
              WaddlesAuthErrorKind.sessionExpired,
            ),
          ),
        );

        final meNullUser = WaddlesClient(
          client: MockClient((http.Request req) async {
            if (req.url.path == '/api/v1/user/streaming/endpoints') {
              return http.Response('', 405);
            }
            return http.Response(
              jsonEncode({'success': true, 'user': null}),
              200,
            );
          }),
        );
        await expectLater(
          meNullUser.fetchDestinations(session),
          throwsA(
            isA<WaddlesAuthException>().having(
              (e) => e.kind,
              'kind',
              WaddlesAuthErrorKind.sessionExpired,
            ),
          ),
        );

        final meStatusCases = <(int, WaddlesApiErrorKind)>[
          (403, WaddlesApiErrorKind.accessBlocked),
          (404, WaddlesApiErrorKind.endpointNotFound),
          (429, WaddlesApiErrorKind.rateLimited),
          (500, WaddlesApiErrorKind.serverUnavailable),
        ];
        for (final (int code, WaddlesApiErrorKind expectedKind)
            in meStatusCases) {
          final meErr = WaddlesClient(
            client: MockClient((http.Request req) async {
              if (req.url.path == '/api/v1/user/streaming/endpoints') {
                return http.Response('', 404);
              }
              return http.Response('err', code);
            }),
          );
          await expectLater(
            meErr.fetchDestinations(session),
            throwsA(
              isA<WaddlesApiException>()
                  .having((e) => e.kind, 'kind', expectedKind)
                  .having((e) => e.statusCode, 'statusCode', code),
            ),
            reason: 'me status=$code',
          );
        }

        final meHtml200 = WaddlesClient(
          client: MockClient((http.Request req) async {
            if (req.url.path == '/api/v1/user/streaming/endpoints') {
              return http.Response('', 404);
            }
            return http.Response('<html><body>Blocked</body></html>', 200);
          }),
        );
        await expectLater(
          meHtml200.fetchDestinations(session),
          throwsA(
            isA<WaddlesApiException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  WaddlesApiErrorKind.unexpectedResponse,
                )
                .having((e) => e.statusCode, 'statusCode', 200),
          ),
        );

        final meBadUser = WaddlesClient(
          client: MockClient((http.Request req) async {
            if (req.url.path == '/api/v1/user/streaming/endpoints') {
              return http.Response('', 404);
            }
            return http.Response(jsonEncode({'user': 'not-a-map'}), 200);
          }),
        );
        await expectLater(
          meBadUser.fetchDestinations(session),
          throwsA(
            isA<WaddlesApiException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  WaddlesApiErrorKind.unexpectedResponse,
                )
                .having((e) => e.statusCode, 'statusCode', 200),
          ),
        );

        final unifiedStatusCases = <(int, WaddlesApiErrorKind)>[
          (403, WaddlesApiErrorKind.accessBlocked),
          (429, WaddlesApiErrorKind.rateLimited),
          (503, WaddlesApiErrorKind.serverUnavailable),
        ];
        for (final (int code, WaddlesApiErrorKind expectedKind)
            in unifiedStatusCases) {
          final unifiedErr = WaddlesClient(
            client: MockClient((_) async => http.Response('err', code)),
          );
          await expectLater(
            unifiedErr.fetchDestinations(session),
            throwsA(
              isA<WaddlesApiException>()
                  .having((e) => e.kind, 'kind', expectedKind)
                  .having((e) => e.statusCode, 'statusCode', code),
            ),
            reason: 'unified status=$code',
          );
        }

        final unifiedMalformed = WaddlesClient(
          client: MockClient(
            (_) async => http.Response(jsonEncode({'ok': true}), 200),
          ),
        );
        await expectLater(
          unifiedMalformed.fetchDestinations(session),
          throwsA(
            isA<WaddlesApiException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  WaddlesApiErrorKind.unexpectedResponse,
                )
                .having((e) => e.statusCode, 'statusCode', 200),
          ),
        );

        final transportCases = <(Object, WaddlesApiErrorKind)>[
          (TimeoutException('timed out'), WaddlesApiErrorKind.timeout),
          (
            const HandshakeException('tls failed'),
            WaddlesApiErrorKind.tlsError,
          ),
          (
            const SocketException('unreachable'),
            WaddlesApiErrorKind.networkUnreachable,
          ),
          (
            http.ClientException('timeout'),
            WaddlesApiErrorKind.networkUnreachable,
          ),
        ];
        for (final (Object thrown, WaddlesApiErrorKind expectedKind)
            in transportCases) {
          final transportErr = WaddlesClient(
            client: MockClient((_) async => throw thrown),
          );
          await expectLater(
            transportErr.fetchDestinations(session),
            throwsA(
              isA<WaddlesApiException>()
                  .having((e) => e.kind, 'kind', expectedKind)
                  .having((e) => e.statusCode, 'statusCode', isNull),
            ),
            reason: 'thrown=${thrown.runtimeType}',
          );
        }
      },
    );
  });

  group('WaddlesClient.createOrRotateStreamKey', () {
    const dest = WaddlesDestination(
      id: 'ingest:c1',
      communityId: 'c1',
      communityName: 'HQ',
      label: 'HQ Broadcast',
      protocol: StreamingProtocol.rtmp,
      url: 'rtmp://ingest.waddles.app/live',
      kind: WaddlesEndpointKind.broadcastIngest,
      streamKeySet: false,
      enabled: true,
      canManageKey: true,
    );

    test(
      'POSTs create or regenerate endpoint and never logs the returned streamKey',
      () async {
        final calledPaths = <String>[];
        final client = WaddlesClient(
          client: MockClient((http.Request req) async {
            calledPaths.add(req.url.path);
            return http.Response(
              jsonEncode({
                'success': true,
                'streamKey': 'wbsk_brand_new_secret_key_8888',
                'config': {
                  'ingest_url': 'rtmp://ingest2.waddles.app/live',
                  'stream_key_fingerprint': 'wbsk_****8888',
                  'video_codec': 'h264',
                  'audio_codec': 'aac',
                  'enabled': true,
                },
              }),
              201,
            );
          }),
        );

        final created = await client.createOrRotateStreamKey(
          session: session,
          destination: dest,
          rotate: false,
        );
        expect(calledPaths.last, '/api/v1/admin/c1/streams');
        expect(created.streamKey, 'wbsk_brand_new_secret_key_8888');
        expect(created.destination.streamKeySet, isTrue);
        expect(created.destination.streamKeyFingerprint, 'wbsk_****8888');
        expect(created.destination.url, 'rtmp://ingest2.waddles.app/live');

        await client.createOrRotateStreamKey(
          session: session,
          destination: created.destination,
          rotate: true,
        );
        expect(calledPaths.last, '/api/v1/admin/c1/streams/key/regenerate');

        final joinedLogs = logLines.join('\n');
        expect(joinedLogs, isNot(contains('wbsk_brand_new_secret_key_8888')));
        expect(joinedLogs, isNot(contains(session.token)));
      },
    );

    test(
      'maps 401 to sessionExpired and errors/missing key to WaddlesApiException',
      () async {
        final expired = WaddlesClient(
          client: MockClient((_) async => http.Response('', 401)),
        );
        await expectLater(
          expired.createOrRotateStreamKey(
            session: session,
            destination: dest,
            rotate: true,
          ),
          throwsA(
            isA<WaddlesAuthException>().having(
              (e) => e.kind,
              'kind',
              WaddlesAuthErrorKind.sessionExpired,
            ),
          ),
        );

        final statusCases = <(int, WaddlesApiErrorKind)>[
          (402, WaddlesApiErrorKind.featureNotEnabled),
          (403, WaddlesApiErrorKind.accessBlocked),
          (404, WaddlesApiErrorKind.endpointNotFound),
          (429, WaddlesApiErrorKind.rateLimited),
          (503, WaddlesApiErrorKind.serverUnavailable),
        ];
        for (final (int code, WaddlesApiErrorKind expectedKind)
            in statusCases) {
          final badStatus = WaddlesClient(
            client: MockClient((_) async => http.Response('err', code)),
          );
          await expectLater(
            badStatus.createOrRotateStreamKey(
              session: session,
              destination: dest,
              rotate: false,
            ),
            throwsA(
              isA<WaddlesApiException>()
                  .having((e) => e.kind, 'kind', expectedKind)
                  .having((e) => e.statusCode, 'statusCode', code),
            ),
            reason: 'status=$code',
          );
        }

        final missingKey = WaddlesClient(
          client: MockClient(
            (_) async => http.Response(jsonEncode({'success': true}), 200),
          ),
        );
        await expectLater(
          missingKey.createOrRotateStreamKey(
            session: session,
            destination: dest,
            rotate: false,
          ),
          throwsA(
            isA<WaddlesApiException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  WaddlesApiErrorKind.unexpectedResponse,
                )
                .having((e) => e.statusCode, 'statusCode', 200),
          ),
        );

        final transportCases = <(Object, WaddlesApiErrorKind)>[
          (TimeoutException('timed out'), WaddlesApiErrorKind.timeout),
          (
            const HandshakeException('tls failed'),
            WaddlesApiErrorKind.tlsError,
          ),
          (
            const SocketException('unreachable'),
            WaddlesApiErrorKind.networkUnreachable,
          ),
          (
            http.ClientException('offline'),
            WaddlesApiErrorKind.networkUnreachable,
          ),
        ];
        for (final (Object thrown, WaddlesApiErrorKind expectedKind)
            in transportCases) {
          final netErr = WaddlesClient(
            client: MockClient((_) async => throw thrown),
          );
          await expectLater(
            netErr.createOrRotateStreamKey(
              session: session,
              destination: dest,
              rotate: false,
            ),
            throwsA(
              isA<WaddlesApiException>()
                  .having((e) => e.kind, 'kind', expectedKind)
                  .having((e) => e.statusCode, 'statusCode', isNull),
            ),
            reason: 'thrown=${thrown.runtimeType}',
          );
        }
      },
    );
  });

  group('WaddlesClient.logout', () {
    test('POSTs /api/v1/auth/logout and swallows transport errors', () async {
      bool called = false;
      final okClient = WaddlesClient(
        client: MockClient((http.Request req) async {
          called =
              req.url.path == '/api/v1/auth/logout' &&
              req.headers['authorization'] == 'Bearer ${session.token}';
          return http.Response('', 200);
        }),
      );
      await okClient.logout(session);
      expect(called, isTrue);

      final errClient = WaddlesClient(
        client: MockClient((_) async => throw http.ClientException('offline')),
      );
      await expectLater(errClient.logout(session), completes);
    });
  });

  group('WaddlesClient streaming bridges', () {
    test(
      'createStreamingBridge sends expected payload, redacts URL, and never logs streamKey',
      () async {
        late http.Request captured;
        final client = WaddlesClient(
          client: MockClient((http.Request req) async {
            captured = req;
            return http.Response(
              jsonEncode({
                'success': true,
                'destination': {
                  'id': '77777777-7777-7777-7777-777777777777',
                  'platform': 'twitch',
                  'rtmp_url': 'rtmp://live.twitch.tv/app/ignored-secret',
                  'max_resolution': '1440p',
                  'video_codec': 'h264',
                  'enabled': true,
                  'force_cut': true,
                },
              }),
              201,
            );
          }),
        );

        final bridge = await client.createStreamingBridge(
          session: session,
          communityId: 'c-1',
          platform: BridgePlatform.twitch,
          rtmpUrl: 'rtmp://live.twitch.tv/app',
          streamKey: 'test-bridge-key-0000-4321',
          maxResolution: BridgeResolution.p1440,
          forceCut: true,
        );

        expect(captured.method, 'POST');
        expect(captured.url.path, '/api/v1/admin/c-1/streams/destinations');
        expect(captured.headers['authorization'], 'Bearer ${session.token}');
        final sent = jsonDecode(captured.body) as Map<String, dynamic>;
        expect(sent, {
          'platform': 'twitch',
          'rtmp_url': 'rtmp://live.twitch.tv/app',
          'stream_key': 'test-bridge-key-0000-4321',
          'max_resolution': '1440p',
          'video_codec': 'h264',
          'enabled': true,
          'force_cut': true,
        });

        expect(bridge.id, '77777777-7777-7777-7777-777777777777');
        expect(bridge.platform, BridgePlatform.twitch);
        expect(bridge.rtmpUrl, 'rtmp://live.twitch.tv');
        expect(bridge.maxResolution, BridgeResolution.p1440);
        expect(bridge.videoCodec, 'h264');
        expect(bridge.enabled, isTrue);
        expect(bridge.forceCut, isTrue);

        final joinedLogs = logLines.join('\n');
        expect(joinedLogs, isNot(contains('test-bridge-key-0000-4321')));
        expect(joinedLogs, isNot(contains('rtmp://live.twitch.tv/app')));
        expect(joinedLogs, isNot(contains('ignored-secret')));
      },
    );

    test(
      'createStreamingBridge validates client input before HTTP call',
      () async {
        bool called = false;
        final client = WaddlesClient(
          client: MockClient((_) async {
            called = true;
            return http.Response('{}', 201);
          }),
        );

        final invalidCases = <(String, String, String)>[
          ('c-1', 'https://live.twitch.tv/app', 'test-key-0000'),
          ('c-1', '   ', 'test-key-0000'),
          ('c-1', 'rtmp://live.twitch.tv/app', '   '),
          ('c-1', 'rtmp://live.twitch.tv:99999/app', 'test-key-0000'),
          ('c-1', 'rtmp://${'a' * 1030}', 'test-key-0000'),
          ('c-1', 'rtmp://live.twitch.tv/app', 'k' * 501),
          ('bad/id', 'rtmp://live.twitch.tv/app', 'test-key-0000'),
        ];

        for (final (String comm, String url, String key) in invalidCases) {
          await expectLater(
            client.createStreamingBridge(
              session: session,
              communityId: comm,
              platform: BridgePlatform.custom,
              rtmpUrl: url,
              streamKey: key,
            ),
            throwsA(
              isA<WaddlesApiException>().having(
                (e) => e.kind,
                'kind',
                WaddlesApiErrorKind.unexpectedResponse,
              ),
            ),
            reason: 'comm=$comm urlLen=${url.length} keyLen=${key.length}',
          );
        }
        expect(called, isFalse);
      },
    );

    test(
      'createStreamingBridge maps 401, 400, 402, 409, malformed payloads, and transport errors',
      () async {
        final unauth = WaddlesClient(
          client: MockClient((_) async => http.Response('', 401)),
        );
        await expectLater(
          unauth.createStreamingBridge(
            session: session,
            communityId: 'c-1',
            platform: BridgePlatform.twitch,
            rtmpUrl: 'rtmp://live.twitch.tv/app',
            streamKey: 'test-key-0000',
          ),
          throwsA(
            isA<WaddlesAuthException>().having(
              (e) => e.kind,
              'kind',
              WaddlesAuthErrorKind.sessionExpired,
            ),
          ),
        );

        final statusCases = <(int, WaddlesApiErrorKind)>[
          (400, WaddlesApiErrorKind.unexpectedResponse),
          (402, WaddlesApiErrorKind.featureNotEnabled),
          (409, WaddlesApiErrorKind.unexpectedResponse),
        ];
        for (final (int code, WaddlesApiErrorKind expectedKind)
            in statusCases) {
          final client = WaddlesClient(
            client: MockClient((_) async => http.Response('err', code)),
          );
          await expectLater(
            client.createStreamingBridge(
              session: session,
              communityId: 'c-1',
              platform: BridgePlatform.youtube,
              rtmpUrl: 'rtmp://a.rtmp.youtube.com/live2',
              streamKey: 'test-key-0000',
            ),
            throwsA(
              isA<WaddlesApiException>()
                  .having((e) => e.kind, 'kind', expectedKind)
                  .having((e) => e.statusCode, 'statusCode', code),
            ),
            reason: 'status=$code',
          );
        }

        final malformed = WaddlesClient(
          client: MockClient(
            (_) async => http.Response(jsonEncode({'success': true}), 201),
          ),
        );
        await expectLater(
          malformed.createStreamingBridge(
            session: session,
            communityId: 'c-1',
            platform: BridgePlatform.twitch,
            rtmpUrl: 'rtmp://live.twitch.tv/app',
            streamKey: 'test-key-0000',
          ),
          throwsA(
            isA<WaddlesApiException>().having(
              (e) => e.kind,
              'kind',
              WaddlesApiErrorKind.unexpectedResponse,
            ),
          ),
        );

        final missingId = WaddlesClient(
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'destination': {'platform': 'twitch'},
              }),
              200,
            ),
          ),
        );
        await expectLater(
          missingId.createStreamingBridge(
            session: session,
            communityId: 'c-1',
            platform: BridgePlatform.twitch,
            rtmpUrl: 'rtmp://live.twitch.tv/app',
            streamKey: 'test-key-0000',
          ),
          throwsA(
            isA<WaddlesApiException>().having(
              (e) => e.kind,
              'kind',
              WaddlesApiErrorKind.unexpectedResponse,
            ),
          ),
        );

        final transport = WaddlesClient(
          client: MockClient((_) async => throw TimeoutException('timed out')),
        );
        await expectLater(
          transport.createStreamingBridge(
            session: session,
            communityId: 'c-1',
            platform: BridgePlatform.twitch,
            rtmpUrl: 'rtmp://live.twitch.tv/app',
            streamKey: 'test-key-0000',
          ),
          throwsA(
            isA<WaddlesApiException>().having(
              (e) => e.kind,
              'kind',
              WaddlesApiErrorKind.timeout,
            ),
          ),
        );
      },
    );

    test(
      'deleteStreamingBridge handles 200/204, 401, 404, and transport errors',
      () async {
        late http.Request captured;
        final ok204 = WaddlesClient(
          client: MockClient((http.Request req) async {
            captured = req;
            return http.Response('', 204);
          }),
        );
        await ok204.deleteStreamingBridge(
          session: session,
          communityId: 'c-1',
          bridgeId: '88888888-8888-8888-8888-888888888888',
        );
        expect(captured.method, 'DELETE');
        expect(
          captured.url.path,
          '/api/v1/admin/c-1/streams/destinations/88888888-8888-8888-8888-888888888888',
        );

        final unauth = WaddlesClient(
          client: MockClient((_) async => http.Response('', 401)),
        );
        await expectLater(
          unauth.deleteStreamingBridge(
            session: session,
            communityId: 'c-1',
            bridgeId: 'b-1',
          ),
          throwsA(
            isA<WaddlesAuthException>().having(
              (e) => e.kind,
              'kind',
              WaddlesAuthErrorKind.sessionExpired,
            ),
          ),
        );

        final notFound = WaddlesClient(
          client: MockClient((_) async => http.Response('err', 404)),
        );
        await expectLater(
          notFound.deleteStreamingBridge(
            session: session,
            communityId: 'c-1',
            bridgeId: 'b-1',
          ),
          throwsA(
            isA<WaddlesApiException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  WaddlesApiErrorKind.endpointNotFound,
                )
                .having((e) => e.statusCode, 'statusCode', 404),
          ),
        );

        final socketErr = WaddlesClient(
          client: MockClient(
            (_) async => throw const SocketException('unreachable'),
          ),
        );
        await expectLater(
          socketErr.deleteStreamingBridge(
            session: session,
            communityId: 'c-1',
            bridgeId: 'b-1',
          ),
          throwsA(
            isA<WaddlesApiException>().having(
              (e) => e.kind,
              'kind',
              WaddlesApiErrorKind.networkUnreachable,
            ),
          ),
        );
      },
    );

    test(
      'setStreamingBridgeForceCut PUTs optional force_cut and handles errors',
      () async {
        late http.Request captured;
        final okClient = WaddlesClient(
          client: MockClient((http.Request req) async {
            captured = req;
            return http.Response(
              jsonEncode({
                'success': true,
                'destination': {
                  'id': '99999999-9999-9999-9999-999999999999',
                  'platform': 'kick',
                  'rtmpUrl':
                      'rtmps://fa723fc1b171.global-contribute.live-video.net/app',
                  'maxResolution': '2160p',
                  'enabled': true,
                  'force_cut': true,
                },
              }),
              200,
            );
          }),
        );

        final updated = await okClient.setStreamingBridgeForceCut(
          session: session,
          communityId: 'c-1',
          bridgeId: '99999999-9999-9999-9999-999999999999',
          forceCut: true,
        );
        expect(captured.method, 'PUT');
        expect(
          captured.url.path,
          '/api/v1/admin/c-1/streams/destinations/99999999-9999-9999-9999-999999999999/force-cut',
        );
        expect(jsonDecode(captured.body), {'force_cut': true});
        expect(updated.platform, BridgePlatform.kick);
        expect(updated.maxResolution, BridgeResolution.p2160);
        expect(updated.forceCut, isTrue);

        await okClient.setStreamingBridgeForceCut(
          session: session,
          communityId: 'c-1',
          bridgeId: '99999999-9999-9999-9999-999999999999',
        );
        expect(jsonDecode(captured.body), isEmpty);

        final unauth = WaddlesClient(
          client: MockClient((_) async => http.Response('', 401)),
        );
        await expectLater(
          unauth.setStreamingBridgeForceCut(
            session: session,
            communityId: 'c-1',
            bridgeId: 'b-1',
            forceCut: false,
          ),
          throwsA(
            isA<WaddlesAuthException>().having(
              (e) => e.kind,
              'kind',
              WaddlesAuthErrorKind.sessionExpired,
            ),
          ),
        );

        final unavailable = WaddlesClient(
          client: MockClient((_) async => http.Response('err', 503)),
        );
        await expectLater(
          unavailable.setStreamingBridgeForceCut(
            session: session,
            communityId: 'c-1',
            bridgeId: 'b-1',
            forceCut: false,
          ),
          throwsA(
            isA<WaddlesApiException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  WaddlesApiErrorKind.serverUnavailable,
                )
                .having((e) => e.statusCode, 'statusCode', 503),
          ),
        );

        final tlsErr = WaddlesClient(
          client: MockClient(
            (_) async => throw const HandshakeException('tls failed'),
          ),
        );
        await expectLater(
          tlsErr.setStreamingBridgeForceCut(
            session: session,
            communityId: 'c-1',
            bridgeId: 'b-1',
          ),
          throwsA(
            isA<WaddlesApiException>().having(
              (e) => e.kind,
              'kind',
              WaddlesApiErrorKind.tlsError,
            ),
          ),
        );
      },
    );
  });

  group('WaddlesApiErrorKind & Exception formatting', () {
    test('WaddlesApiErrorKind codes and fromStatusCode mapping', () {
      expect(WaddlesApiErrorKind.values.map((k) => (k.name, k.code)).toList(), [
        ('timeout', 1),
        ('tlsError', 2),
        ('networkUnreachable', 3),
        ('accessBlocked', 4),
        ('endpointNotFound', 5),
        ('rateLimited', 6),
        ('serverUnavailable', 7),
        ('unexpectedResponse', 8),
        ('featureNotEnabled', 9),
      ]);
      expect(
        WaddlesApiErrorKind.fromStatusCode(402),
        WaddlesApiErrorKind.featureNotEnabled,
      );
      expect(
        WaddlesApiErrorKind.fromStatusCode(403),
        WaddlesApiErrorKind.accessBlocked,
      );
      expect(
        WaddlesApiErrorKind.fromStatusCode(404),
        WaddlesApiErrorKind.endpointNotFound,
      );
      expect(
        WaddlesApiErrorKind.fromStatusCode(429),
        WaddlesApiErrorKind.rateLimited,
      );
      expect(
        WaddlesApiErrorKind.fromStatusCode(500),
        WaddlesApiErrorKind.serverUnavailable,
      );
      expect(
        WaddlesApiErrorKind.fromStatusCode(503),
        WaddlesApiErrorKind.serverUnavailable,
      );
      expect(
        WaddlesApiErrorKind.fromStatusCode(400),
        WaddlesApiErrorKind.unexpectedResponse,
      );
      expect(
        WaddlesApiErrorKind.fromStatusCode(409),
        WaddlesApiErrorKind.unexpectedResponse,
      );
    });

    test('toString includes kind/status and message', () {
      const authErr = WaddlesAuthException(
        WaddlesAuthErrorKind.invalidCredentials,
        'Invalid credentials',
      );
      expect(authErr.kind.code, 2);
      expect(authErr.toString(), contains('invalidCredentials'));

      const defaultApiErr = WaddlesApiException(
        'Server error',
        statusCode: 502,
      );
      expect(defaultApiErr.kind, WaddlesApiErrorKind.unexpectedResponse);
      expect(defaultApiErr.toString(), contains('unexpectedResponse'));
      expect(defaultApiErr.toString(), contains('502'));

      const typedApiErr = WaddlesApiException(
        'Unavailable',
        kind: WaddlesApiErrorKind.serverUnavailable,
        statusCode: 503,
      );
      expect(typedApiErr.toString(), contains('serverUnavailable'));
      expect(typedApiErr.toString(), contains('503'));
      expect(typedApiErr.toString(), contains('Unavailable'));
    });
  });
}
