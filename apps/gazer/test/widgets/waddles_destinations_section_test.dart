import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/l10n/app_localizations.dart';
import 'package:gazer/models/streaming_destination.dart';
import 'package:gazer/providers/waddles_provider.dart';
import 'package:gazer/services/waddles_client.dart';
import 'package:gazer/services/waddles_session_store.dart';
import 'package:gazer/widgets/waddles_destinations_section.dart';
import 'package:gazer/widgets/waddles_login_dialog.dart';
import 'package:http/http.dart' as http;

class _MemorySessionStore implements WaddlesSessionStore {
  WaddlesSession? stored;

  @override
  Future<WaddlesSession?> read() async => stored;

  @override
  Future<void> save(WaddlesSession session) async {
    stored = session;
  }

  @override
  Future<void> clear() async {
    stored = null;
  }
}

class _FakeWaddlesClient extends WaddlesClient {
  _FakeWaddlesClient() : super(client: _NoopHttpClient());

  List<WaddlesDestination> destinations = <WaddlesDestination>[];
  Object? fetchError;
  int fetchCalls = 0;
  int logoutCalls = 0;
  bool? lastRotateFlag;
  Object? keyActionError;
  WaddlesKeyMintResult? keyActionResult;
  StreamingBridge? createBridgeResult;
  Object? createBridgeError;
  bool? lastForceCutFlag;
  String? lastForceCutBridgeId;
  Object? forceCutError;
  String? lastDeletedBridgeId;
  Object? deleteBridgeError;

  @override
  Future<List<WaddlesDestination>> fetchDestinations(
    WaddlesSession session,
  ) async {
    fetchCalls += 1;
    final Object? error = fetchError;
    if (error != null) throw error;
    return destinations;
  }

  @override
  Future<WaddlesKeyMintResult> createOrRotateStreamKey({
    required WaddlesSession session,
    required WaddlesDestination destination,
    required bool rotate,
  }) async {
    lastRotateFlag = rotate;
    final Object? error = keyActionError;
    if (error != null) throw error;
    return keyActionResult ??
        WaddlesKeyMintResult(
          destination: destination.copyWith(
            streamKeySet: true,
            streamKeyFingerprint: 'fp-new',
          ),
          streamKey: 'test-key-0000',
        );
  }

  @override
  Future<void> logout(WaddlesSession session) async {
    logoutCalls += 1;
  }

  @override
  Future<StreamingBridge> createStreamingBridge({
    required WaddlesSession session,
    required String communityId,
    required BridgePlatform platform,
    required String rtmpUrl,
    required String streamKey,
    BridgeResolution maxResolution = BridgeResolution.p1080,
    bool forceCut = false,
  }) async {
    final Object? error = createBridgeError;
    if (error != null) throw error;
    return createBridgeResult ??
        StreamingBridge(
          id: '00000000-0000-0000-0000-000000000777',
          platform: platform,
          rtmpUrl: StreamingBridge.redactRtmpUrl(rtmpUrl),
          maxResolution: maxResolution,
          forceCut: forceCut,
        );
  }

  @override
  Future<StreamingBridge> setStreamingBridgeForceCut({
    required WaddlesSession session,
    required String communityId,
    required String bridgeId,
    bool? forceCut,
  }) async {
    lastForceCutBridgeId = bridgeId;
    lastForceCutFlag = forceCut;
    final Object? error = forceCutError;
    if (error != null) throw error;
    return StreamingBridge(
      id: bridgeId,
      platform: BridgePlatform.twitch,
      rtmpUrl: 'rtmp://live.twitch.tv',
      forceCut: forceCut ?? false,
    );
  }

  @override
  Future<void> deleteStreamingBridge({
    required WaddlesSession session,
    required String communityId,
    required String bridgeId,
  }) async {
    lastDeletedBridgeId = bridgeId;
    final Object? error = deleteBridgeError;
    if (error != null) throw error;
  }
}

class _NoopHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    throw UnimplementedError('unexpected real HTTP call');
  }
}

void main() {
  const WaddlesSession sampleSession = WaddlesSession(
    serverUrl: 'https://waddles.app',
    token: 'jwt-secret-token',
    userId: 'user-1',
    displayName: 'alice',
  );

  const WaddlesDestination rtmpDest = WaddlesDestination(
    id: 'rtmp-1',
    communityId: 'comm-1',
    communityName: 'Penguin Community',
    label: 'Penguin Broadcast',
    protocol: StreamingProtocol.rtmp,
    url: 'rtmp://ingest.waddles.app/live',
    kind: WaddlesEndpointKind.broadcastIngest,
    streamKeySet: true,
    streamKeyFingerprint: 'abcd1234',
    enabled: true,
    canManageKey: true,
    forwardingPlatforms: <String>['twitch', 'youtube'],
  );

  const WaddlesDestination rtmpNoKeyDest = WaddlesDestination(
    id: 'rtmp-2',
    communityId: 'comm-2',
    communityName: 'New Community',
    label: 'New Broadcast',
    protocol: StreamingProtocol.rtmp,
    url: 'rtmp://ingest2.waddles.app/live',
    kind: WaddlesEndpointKind.broadcastIngest,
    streamKeySet: false,
    enabled: true,
    canManageKey: true,
  );

  const WaddlesDestination rtmpsDest = WaddlesDestination(
    id: 'rtmps-1',
    communityId: 'comm-1',
    communityName: 'Penguin Community',
    label: 'Secure Ingest',
    protocol: StreamingProtocol.rtmps,
    url: 'rtmps://ingest.waddles.app/live',
    kind: WaddlesEndpointKind.broadcastIngest,
    streamKeySet: true,
    enabled: true,
    canManageKey: false,
  );

  const WaddlesDestination whipDest = WaddlesDestination(
    id: 'whip-1',
    communityId: 'comm-1',
    communityName: 'Penguin Community',
    label: 'Stage Room WHIP',
    protocol: StreamingProtocol.whip,
    url: 'https://waddles.app/rtc/rooms/r1/whip',
    kind: WaddlesEndpointKind.callRoomWhip,
    streamKeySet: false,
    enabled: true,
    canManageKey: false,
  );

  const WaddlesDestination whepDest = WaddlesDestination(
    id: 'whep-1',
    communityId: 'comm-1',
    communityName: 'Penguin Community',
    label: 'Stage Room WHEP',
    protocol: StreamingProtocol.whep,
    url: 'https://waddles.app/rtc/rooms/r1/whep',
    kind: WaddlesEndpointKind.callRoomWhep,
    streamKeySet: false,
    enabled: true,
    canManageKey: false,
  );

  late _MemorySessionStore store;
  late _FakeWaddlesClient client;

  setUp(() {
    store = _MemorySessionStore();
    client = _FakeWaddlesClient();
  });

  Future<void> pumpSection(
    WidgetTester tester, {
    String? currentTargetUrl,
    WaddlesDestinationSelected? onSelected,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          waddlesSessionStoreProvider.overrideWithValue(store),
          waddlesClientProvider.overrideWithValue(client),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: WaddlesDestinationsSection(
                currentTargetUrl: currentTargetUrl,
                onDestinationSelected:
                    onSelected ??
                    (WaddlesDestination _, {String? mintedStreamKey}) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'signed-out state shows optional Login to Waddles card and opens dialog',
    (WidgetTester tester) async {
      await pumpSection(tester);

      expect(find.byKey(const Key('waddlesSignedOutCard')), findsOneWidget);
      expect(find.text('Login to Waddles'), findsOneWidget);

      await tester.tap(find.byKey(const Key('waddlesLoginButton')));
      await tester.pumpAndSettle();
      expect(find.byType(WaddlesLoginDialog), findsOneWidget);
    },
  );

  testWidgets(
    'signed-in state prefilters to supported RTMP endpoints, shows metadata, and switches protocol chips',
    (WidgetTester tester) async {
      store.stored = sampleSession;
      client.destinations = <WaddlesDestination>[
        rtmpDest,
        rtmpsDest,
        whipDest,
        whepDest,
      ];
      WaddlesDestination? picked;

      await pumpSection(
        tester,
        currentTargetUrl: rtmpDest.url,
        onSelected: (WaddlesDestination d, {String? mintedStreamKey}) {
          picked = d;
        },
      );

      expect(find.text('alice · waddles.app'), findsOneWidget);
      expect(find.text('Supported (RTMP) (1)'), findsOneWidget);
      expect(find.text('Penguin Broadcast'), findsOneWidget);
      expect(find.text('Forwards to: twitch, youtube'), findsOneWidget);
      expect(find.text('Stream key set (abcd1234)'), findsOneWidget);
      expect(
        find.byKey(const Key('waddlesSelectedBadge_rtmp-1')),
        findsOneWidget,
      );
      // Non-RTMP protocols are prefiltered out by default.
      expect(find.text('Secure Ingest'), findsNothing);
      expect(find.text('Stage Room WHIP'), findsNothing);
      expect(find.text('Stage Room WHEP'), findsNothing);

      // Select supported RTMP destination.
      await tester.tap(find.byKey(const Key('waddlesSelect_rtmp-1')));
      await tester.pump();
      expect(picked, rtmpDest);

      // Switch to All filter chip to inspect disabled protocol badges.
      await tester.ensureVisible(find.byKey(const Key('waddlesFilter_all')));
      await tester.tap(find.byKey(const Key('waddlesFilter_all')));
      await tester.pumpAndSettle();

      expect(find.text('Secure Ingest'), findsOneWidget);
      expect(find.text('TLS check pending'), findsOneWidget);
      expect(find.text('Stage Room WHIP'), findsOneWidget);
      expect(find.text('Not yet supported'), findsOneWidget);
      expect(find.text('Stage Room WHEP'), findsOneWidget);
      expect(find.text('Playback only'), findsOneWidget);

      // Switch to SRT filter (0 matches) -> filtered empty message.
      await tester.ensureVisible(find.byKey(const Key('waddlesFilter_srt')));
      await tester.tap(find.byKey(const Key('waddlesFilter_srt')));
      await tester.pumpAndSettle();
      expect(
        find.text('No endpoints match this protocol filter.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Create Key mints directly; Rotate Key requires destructive confirmation',
    (WidgetTester tester) async {
      store.stored = sampleSession;
      client.destinations = <WaddlesDestination>[rtmpNoKeyDest, rtmpDest];
      String? appliedKey;

      await pumpSection(
        tester,
        onSelected: (WaddlesDestination _, {String? mintedStreamKey}) {
          appliedKey = mintedStreamKey;
        },
      );

      // Create Key on destination with no key yet -> no destructive confirmation dialog.
      await tester.tap(find.byKey(const Key('waddlesKeyAction_rtmp-2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('waddlesRotateKeyDialog')), findsNothing);
      expect(client.lastRotateFlag, isFalse);
      expect(appliedKey, 'test-key-0000');
      expect(find.text('Stream key updated and applied.'), findsOneWidget);

      // Rotate Key on destination with existing key -> cancel leaves rotate uncalled.
      appliedKey = null;
      client.lastRotateFlag = null;
      await tester.tap(find.byKey(const Key('waddlesKeyAction_rtmp-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('waddlesRotateKeyDialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('waddlesRotateKeyCancelButton')));
      await tester.pumpAndSettle();
      expect(client.lastRotateFlag, isNull);

      // Confirm rotation -> calls rotate=true and applies key.
      await tester.tap(find.byKey(const Key('waddlesKeyAction_rtmp-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('waddlesRotateKeyConfirmButton')));
      await tester.pumpAndSettle();
      expect(client.lastRotateFlag, isTrue);
      expect(appliedKey, 'test-key-0000');
    },
  );

  testWidgets(
    'handles refresh, sign out, load errors, session expiry, and empty list',
    (WidgetTester tester) async {
      store.stored = sampleSession;
      client.fetchError = const WaddlesApiException(
        'boom',
        kind: WaddlesApiErrorKind.serverUnavailable,
        statusCode: 503,
      );

      await pumpSection(tester);
      expect(
        find.text(
          'Waddles server is temporarily unavailable (HTTP 503). Try again later.',
        ),
        findsOneWidget,
      );

      // Non-API error falls back to the generic destinations load error label.
      client.fetchError = StateError('unexpected');
      await tester.tap(find.byKey(const Key('waddlesDestinationsRetryButton')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not load Waddles destinations. Check your connection and retry.',
        ),
        findsOneWidget,
      );

      // Retry succeeds with empty list.
      client.fetchError = null;
      client.destinations = <WaddlesDestination>[];
      await tester.tap(find.byKey(const Key('waddlesDestinationsRetryButton')));
      await tester.pumpAndSettle();
      expect(
        find.text('No streaming endpoints found for your Waddles communities.'),
        findsOneWidget,
      );

      // Refresh increments fetchCalls.
      final int beforeRefresh = client.fetchCalls;
      await tester.tap(find.byKey(const Key('waddlesRefreshButton')));
      await tester.pumpAndSettle();
      expect(client.fetchCalls, greaterThan(beforeRefresh));

      // Session expired prompts re-auth and clears stored session.
      client.fetchError = const WaddlesAuthException(
        WaddlesAuthErrorKind.sessionExpired,
        'expired',
      );
      await tester.tap(find.byKey(const Key('waddlesRefreshButton')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Your Waddles session expired. Sign in again to refresh endpoints.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('waddlesReauthButton')));
      await tester.pumpAndSettle();
      expect(store.stored, isNull);
      expect(find.byType(WaddlesLoginDialog), findsOneWidget);
      await tester.tap(find.byKey(const Key('waddlesLoginCancelButton')));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('sign out clears session and falls back to signed-out card', (
    WidgetTester tester,
  ) async {
    store.stored = const WaddlesSession(
      serverUrl: 'https://waddles.app',
      token: 'jwt',
      userId: 'u2',
      displayName: '',
    );
    client.destinations = <WaddlesDestination>[rtmpDest];

    await pumpSection(tester);
    expect(find.text('Connected to waddles.app'), findsOneWidget);
    await tester.tap(find.byKey(const Key('waddlesSignOutButton')));
    await tester.pumpAndSettle();
    expect(client.logoutCalls, 1);
    expect(find.byKey(const Key('waddlesSignedOutCard')), findsOneWidget);
  });

  testWidgets('key action failure shows localized error SnackBar', (
    WidgetTester tester,
  ) async {
    store.stored = sampleSession;
    client.destinations = <WaddlesDestination>[rtmpNoKeyDest];
    client.keyActionError = const WaddlesApiException(
      'failed',
      kind: WaddlesApiErrorKind.rateLimited,
      statusCode: 429,
    );

    await pumpSection(tester);
    await tester.tap(find.byKey(const Key('waddlesKeyAction_rtmp-2')));
    await tester.pumpAndSettle();

    expect(
      find.text('Too many requests (HTTP 429). Wait a moment and try again.'),
      findsOneWidget,
    );

    client.keyActionError = StateError('unexpected');
    await tester.tap(find.byKey(const Key('waddlesKeyAction_rtmp-2')));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not update the stream key. Please try again.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'showWaddlesDestinationsSheet opens sheet and closes after picking',
    (WidgetTester tester) async {
      store.stored = sampleSession;
      client.destinations = <WaddlesDestination>[rtmpDest];
      WaddlesDestination? picked;

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            waddlesSessionStoreProvider.overrideWithValue(store),
            waddlesClientProvider.overrideWithValue(client),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: ElevatedButton(
                  key: const Key('openSheet'),
                  onPressed: () => showWaddlesDestinationsSheet(
                    context,
                    onDestinationSelected:
                        (WaddlesDestination d, {String? mintedStreamKey}) {
                          picked = d;
                        },
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('openSheet')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('waddlesSheetCloseButton')), findsOneWidget);

      await tester.tap(find.byKey(const Key('waddlesSelect_rtmp-1')));
      await tester.pumpAndSettle();
      expect(picked, rtmpDest);
      expect(find.byKey(const Key('waddlesSheetCloseButton')), findsNothing);
    },
  );

  testWidgets(
    'displays streaming bridges, creates a bridge via Add Bridge, toggles force cut, and confirms deletion',
    (WidgetTester tester) async {
      const StreamingBridge bridge = StreamingBridge(
        id: '00000000-0000-0000-0000-000000000b01',
        platform: BridgePlatform.twitch,
        rtmpUrl: 'rtmp://live.twitch.tv',
        maxResolution: BridgeResolution.p1080,
        enabled: false,
        forceCut: false,
      );
      store.stored = sampleSession;
      client.destinations = <WaddlesDestination>[
        rtmpDest.copyWith(forwardingBridges: const <StreamingBridge>[bridge]),
      ];

      await pumpSection(tester);
      expect(find.text('Streaming bridges'), findsOneWidget);
      expect(find.text('Twitch · 1080p'), findsOneWidget);
      expect(find.text('Disabled'), findsOneWidget);
      expect(find.text('rtmp://live.twitch.tv'), findsOneWidget);

      // Toggle force cut -> calls API, updates, shows confirmation SnackBar.
      await tester.tap(
        find.byKey(
          const Key(
            'waddlesBridgeForceCut_00000000-0000-0000-0000-000000000b01',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        client.lastForceCutBridgeId,
        '00000000-0000-0000-0000-000000000b01',
      );
      expect(client.lastForceCutFlag, isTrue);
      expect(find.text('Force cut updated (Twitch).'), findsOneWidget);

      // Cancel delete -> does not call deleteStreamingBridge.
      await tester.tap(
        find.byKey(
          const Key('waddlesBridgeDelete_00000000-0000-0000-0000-000000000b01'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('waddlesBridgeDeleteDialog')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('waddlesBridgeDeleteCancelButton')),
      );
      await tester.pumpAndSettle();
      expect(client.lastDeletedBridgeId, isNull);

      // Confirm delete -> calls deleteStreamingBridge and notifies user.
      await tester.tap(
        find.byKey(
          const Key('waddlesBridgeDelete_00000000-0000-0000-0000-000000000b01'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('waddlesBridgeDeleteConfirmButton')),
      );
      await tester.pumpAndSettle();
      expect(
        client.lastDeletedBridgeId,
        '00000000-0000-0000-0000-000000000b01',
      );
      expect(find.text('Streaming bridge removed.'), findsOneWidget);

      // Add Bridge dialog creates a bridge and shows confirmation SnackBar.
      await tester.tap(find.byKey(const Key('waddlesAddBridge_rtmp-1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('waddlesBridgeStreamKeyField')),
        'test-key-0000',
      );
      await tester.tap(find.byKey(const Key('waddlesBridgeSubmitButton')));
      await tester.pumpAndSettle();
      expect(find.text('Streaming bridge created (Twitch).'), findsOneWidget);
    },
  );

  testWidgets(
    'handles streaming bridge force-cut/delete API errors and expired sessions',
    (WidgetTester tester) async {
      const StreamingBridge bridge = StreamingBridge(
        id: '00000000-0000-0000-0000-000000000b02',
        platform: BridgePlatform.youtube,
        rtmpUrl: 'rtmp://a.rtmp.youtube.com',
      );
      store.stored = sampleSession;
      client.destinations = <WaddlesDestination>[
        rtmpDest.copyWith(forwardingBridges: const <StreamingBridge>[bridge]),
      ];
      client.forceCutError = StateError('unexpected');
      client.deleteBridgeError = const WaddlesApiException(
        'blocked',
        kind: WaddlesApiErrorKind.accessBlocked,
        statusCode: 403,
      );

      await pumpSection(tester);
      await tester.tap(
        find.byKey(
          const Key(
            'waddlesBridgeForceCut_00000000-0000-0000-0000-000000000b02',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Could not update force cut. Please try again.'),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(
          const Key('waddlesBridgeDelete_00000000-0000-0000-0000-000000000b02'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('waddlesBridgeDeleteConfirmButton')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Access blocked by server or firewall (HTTP 403). Check Cloudflare Access or network permissions.',
        ),
        findsOneWidget,
      );

      client.forceCutError = const WaddlesAuthException(
        WaddlesAuthErrorKind.sessionExpired,
        'expired',
      );
      await tester.tap(
        find.byKey(
          const Key(
            'waddlesBridgeForceCut_00000000-0000-0000-0000-000000000b02',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(store.stored, isNull);
    },
  );

  testWidgets(
    'unconfigured community renders + Create Gateway, avoids false Selected badge, and provisions gateway + stream key',
    (WidgetTester tester) async {
      const WaddlesDestination unconfiguredDest = WaddlesDestination(
        id: 'ingest:c9',
        communityId: 'c9',
        communityName: 'New Community',
        label: 'New Community Broadcast',
        protocol: StreamingProtocol.rtmp,
        url: '',
        kind: WaddlesEndpointKind.broadcastIngest,
        streamKeySet: false,
        enabled: false,
        canManageKey: true,
        configExists: false,
      );
      store.stored = sampleSession;
      client.destinations = <WaddlesDestination>[unconfiguredDest];
      client.keyActionResult = WaddlesKeyMintResult(
        destination: unconfiguredDest.copyWith(
          url: 'rtmp://ingest.waddles.app/live',
          streamKeySet: true,
          streamKeyFingerprint: 'fp-gateway',
          enabled: true,
          configExists: true,
        ),
        streamKey: 'test-key-gateway',
      );

      WaddlesDestination? selected;
      String? appliedKey;

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            waddlesSessionStoreProvider.overrideWithValue(store),
            waddlesClientProvider.overrideWithValue(client),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: WaddlesDestinationsSection(
                  currentTargetUrl: '',
                  onDestinationSelected:
                      (WaddlesDestination d, {String? mintedStreamKey}) {
                        selected = d;
                        appliedKey = mintedStreamKey;
                      },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('No streaming gateway configured for this community yet.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('waddlesSelectedBadge_ingest:c9')),
        findsNothing,
      );
      expect(find.byKey(const Key('waddlesSelect_ingest:c9')), findsNothing);
      expect(find.byKey(const Key('waddlesAddBridge_ingest:c9')), findsNothing);
      expect(find.text('Create Gateway'), findsOneWidget);

      await tester.tap(find.byKey(const Key('waddlesKeyAction_ingest:c9')));
      await tester.pumpAndSettle();

      expect(client.lastRotateFlag, isFalse);
      expect(selected?.configExists, isTrue);
      expect(selected?.url, 'rtmp://ingest.waddles.app/live');
      expect(appliedKey, 'test-key-gateway');
      expect(
        find.text('Streaming gateway created and applied.'),
        findsOneWidget,
      );
    },
  );
}
