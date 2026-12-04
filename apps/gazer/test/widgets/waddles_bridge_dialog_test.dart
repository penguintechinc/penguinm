import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/l10n/app_localizations.dart';
import 'package:gazer/models/streaming_destination.dart';
import 'package:gazer/providers/waddles_provider.dart';
import 'package:gazer/services/waddles_client.dart';
import 'package:gazer/services/waddles_session_store.dart';
import 'package:gazer/widgets/waddles_bridge_dialog.dart';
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

class _FakeBridgeClient extends WaddlesClient {
  _FakeBridgeClient() : super(client: _NoopHttpClient());

  BridgePlatform? lastPlatform;
  String? lastCommunityId;
  String? lastRtmpUrl;
  String? lastStreamKey;
  BridgeResolution? lastResolution;
  bool? lastForceCut;
  StreamingBridge? createResult;
  Object? createError;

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
    lastCommunityId = communityId;
    lastPlatform = platform;
    lastRtmpUrl = rtmpUrl;
    lastStreamKey = streamKey;
    lastResolution = maxResolution;
    lastForceCut = forceCut;
    final Object? error = createError;
    if (error != null) throw error;
    return createResult ??
        StreamingBridge(
          id: '00000000-0000-0000-0000-000000000999',
          platform: platform,
          rtmpUrl: StreamingBridge.redactRtmpUrl(rtmpUrl),
          maxResolution: maxResolution,
          forceCut: forceCut,
        );
  }
}

class _NoopHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    throw UnimplementedError('unexpected HTTP call');
  }
}

void main() {
  const WaddlesSession sampleSession = WaddlesSession(
    serverUrl: 'https://waddles.app',
    token: 'test-token-0000',
    userId: '00000000-0000-0000-0000-000000000001',
    displayName: 'alice',
  );
  const WaddlesDestination sampleDest = WaddlesDestination(
    id: 'rtmp-1',
    communityId: '00000000-0000-0000-0000-0000000000c1',
    communityName: 'Penguin Community',
    label: 'Main Broadcast',
    protocol: StreamingProtocol.rtmp,
    url: 'rtmp://ingest.waddles.app/live',
    kind: WaddlesEndpointKind.broadcastIngest,
    streamKeySet: true,
    enabled: true,
    canManageKey: true,
  );

  late _MemorySessionStore store;
  late _FakeBridgeClient client;

  setUp(() {
    store = _MemorySessionStore()..stored = sampleSession;
    client = _FakeBridgeClient();
  });

  Future<StreamingBridge?> Function() openDialog(WidgetTester tester) {
    StreamingBridge? result;
    return () async {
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
                  key: const Key('openCreateBridge'),
                  onPressed: () async {
                    result = await showCreateBridgeDialog(
                      context,
                      session: sampleSession,
                      destination: sampleDest,
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('openCreateBridge')));
      await tester.pumpAndSettle();
      return result;
    };
  }

  testWidgets(
    'defaults to Twitch URL, switches presets and custom cleanly, obscures key with reveal toggle, and cancels',
    (WidgetTester tester) async {
      await openDialog(tester)();

      TextField urlField() => tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('waddlesBridgeUrlField')),
          matching: find.byType(TextField),
        ),
      );
      TextField keyField() => tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('waddlesBridgeStreamKeyField')),
          matching: find.byType(TextField),
        ),
      );

      expect(urlField().controller!.text, BridgePlatform.twitch.defaultRtmpUrl);
      expect(keyField().obscureText, isTrue);

      await tester.tap(
        find.byKey(const Key('waddlesBridgeStreamKeyRevealButton')),
      );
      await tester.pump();
      expect(keyField().obscureText, isFalse);

      // Select YouTube -> populates YouTube default URL.
      await tester.tap(find.byKey(const Key('waddlesBridgePlatformField')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('YouTube').last);
      await tester.pumpAndSettle();
      expect(
        urlField().controller!.text,
        BridgePlatform.youtube.defaultRtmpUrl,
      );

      // Select Custom RTMP -> clears preset URL cleanly.
      await tester.tap(find.byKey(const Key('waddlesBridgePlatformField')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom RTMP').last);
      await tester.pumpAndSettle();
      expect(urlField().controller!.text, isEmpty);

      await tester.tap(find.byKey(const Key('waddlesBridgeCancelButton')));
      await tester.pumpAndSettle();
      expect(find.byType(WaddlesCreateBridgeDialog), findsNothing);
    },
  );

  testWidgets('validates rtmp/rtmps URL and required stream key locally', (
    WidgetTester tester,
  ) async {
    await openDialog(tester)();

    await tester.enterText(
      find.byKey(const Key('waddlesBridgeUrlField')),
      'https://not-rtmp.example.com/live',
    );
    await tester.tap(find.byKey(const Key('waddlesBridgeSubmitButton')));
    await tester.pump();
    expect(find.text('Enter a valid rtmp:// or rtmps:// URL.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('waddlesBridgeUrlField')),
      'rtmp://live.twitch.tv/app',
    );
    await tester.tap(find.byKey(const Key('waddlesBridgeSubmitButton')));
    await tester.pump();
    expect(find.text('Enter the destination stream key.'), findsOneWidget);
    expect(client.lastPlatform, isNull);
  });

  testWidgets(
    'submits platform, URL, stream key, max resolution, and force_cut and closes with bridge',
    (WidgetTester tester) async {
      StreamingBridge? result;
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
                  key: const Key('openCreateBridge'),
                  onPressed: () async {
                    result = await showCreateBridgeDialog(
                      context,
                      session: sampleSession,
                      destination: sampleDest,
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('openCreateBridge')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('waddlesBridgePlatformField')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Facebook').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('waddlesBridgeStreamKeyField')),
        'test-key-0000',
      );
      await tester.tap(find.byKey(const Key('waddlesBridgeResolutionField')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1440p (2K)').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('waddlesBridgeForceCutSwitch')));
      await tester.pump();

      await tester.tap(find.byKey(const Key('waddlesBridgeSubmitButton')));
      await tester.pumpAndSettle();

      expect(find.byType(WaddlesCreateBridgeDialog), findsNothing);
      expect(client.lastCommunityId, sampleDest.communityId);
      expect(client.lastPlatform, BridgePlatform.facebook);
      expect(client.lastRtmpUrl, BridgePlatform.facebook.defaultRtmpUrl);
      expect(client.lastStreamKey, 'test-key-0000');
      expect(client.lastResolution, BridgeResolution.p1440);
      expect(client.lastForceCut, isTrue);
      expect(result?.platform, BridgePlatform.facebook);
    },
  );

  testWidgets('maps 402, 409, session expiry, and generic errors cleanly', (
    WidgetTester tester,
  ) async {
    await openDialog(tester)();
    await tester.enterText(
      find.byKey(const Key('waddlesBridgeStreamKeyField')),
      'test-key-0000',
    );

    client.createError = const WaddlesApiException(
      'upgrade required',
      kind: WaddlesApiErrorKind.featureNotEnabled,
      statusCode: 402,
    );
    await tester.tap(find.byKey(const Key('waddlesBridgeSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Streaming bridges require a paid Waddles community plan (HTTP 402).',
      ),
      findsOneWidget,
    );

    client.createError = const WaddlesApiException(
      'duplicate',
      statusCode: 409,
    );
    await tester.tap(find.byKey(const Key('waddlesBridgeSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text('A streaming bridge with those settings already exists.'),
      findsOneWidget,
    );

    client.createError = const WaddlesAuthException(
      WaddlesAuthErrorKind.sessionExpired,
      'expired',
    );
    await tester.tap(find.byKey(const Key('waddlesBridgeSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Your Waddles session expired. Sign in again to refresh endpoints.',
      ),
      findsOneWidget,
    );
    expect(store.stored, isNull);

    client.createError = StateError('boom');
    await tester.tap(find.byKey(const Key('waddlesBridgeSubmitButton')));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not create streaming bridge. Please try again.'),
      findsOneWidget,
    );
  });
}
