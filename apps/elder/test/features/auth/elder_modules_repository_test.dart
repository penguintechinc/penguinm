import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:elder/features/auth/elder_modules_repository.dart';
import 'package:elder/features/auth/elder_portal_auth_backend.dart';
import 'package:penguin_core/widgets.dart' show LoginResponse;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_core/api.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_testing/penguin_testing.dart';

String _buildJwt(DateTime exp) {
  const header = 'eyJhbGciOiJIUzI1NiJ9';
  final payloadMap = <String, Object?>{
    'sub': 'user-uuid-10',
    'iss': 'https://elder.example.com',
    'aud': <String>['io.penguintech.elder'],
    'tenant': 'tenant-uuid-10',
    'scope': 'openid profile email',
    'exp': exp.millisecondsSinceEpoch ~/ 1000,
  };
  final payload = base64Url
      .encode(utf8.encode(jsonEncode(payloadMap)))
      .replaceAll('=', '');
  return '$header.$payload.sig';
}

class _InMemorySessionStore extends SessionStore {
  _InMemorySessionStore(this._session);

  Session? _session;

  @override
  Future<Session?> load() async => _session;

  @override
  Future<void> save(Session session) async {
    _session = session;
  }

  @override
  Future<void> clear() async {
    _session = null;
  }
}

class _FakeTimer implements Timer {
  bool cancelled = false;

  @override
  void cancel() {
    cancelled = true;
  }

  @override
  bool get isActive => !cancelled;

  @override
  int get tick => 0;
}

void main() {
  group('Elder models', () {
    test('ElderUserProfile parses snake_case and nested organization JSON', () {
      final profile = ElderUserProfile.fromJson(<String, dynamic>{
        'user': <String, dynamic>{
          'id': 'user-uuid-1',
          'username': 'jdoe',
          'email': 'jdoe@example.com',
          'full_name': 'Jane Doe',
          'tenant_id': 'tenant-1',
          'tenant_role': 'admin',
          'global_role': 'operator',
          'mfa_enabled': true,
        },
        'organization': <String, dynamic>{
          'id': 'org-uuid-7',
          'name': 'Acme MSP',
        },
      });

      expect(profile.id, 'user-uuid-1');
      expect(profile.username, 'jdoe');
      expect(profile.email, 'jdoe@example.com');
      expect(profile.fullName, 'Jane Doe');
      expect(profile.tenantId, 'tenant-1');
      expect(profile.organizationId, 'org-uuid-7');
      expect(profile.organizationName, 'Acme MSP');
      expect(profile.tenantRole, 'admin');
      expect(profile.globalRole, 'operator');
      expect(profile.mfaEnabled, isTrue);

      final roundTrip = ElderUserProfile.fromJson(profile.toJson());
      expect(roundTrip, equals(profile));
      expect(roundTrip.hashCode, profile.hashCode);
    });

    test('ElderUserProfile throws FormatException when id missing', () {
      expect(
        () => ElderUserProfile.fromJson(<String, dynamic>{'email': 'a@b.com'}),
        throwsFormatException,
      );
    });

    test(
      'ElderModuleStatus parses camelCase/snake_case and derives effective when omitted',
      () {
        final explicit = ElderModuleStatus.fromJson(<String, dynamic>{
          'name': 'tickets',
          'title': 'Ticketing',
          'installed': true,
          'licensed': true,
          'tenantEnabled': false,
          'effective': false,
          'navId': 'nav-tickets',
          'scopes': <String>['tickets:read', 'tickets:write'],
          'group': 'PSA',
        });
        expect(explicit.name, 'tickets');
        expect(explicit.title, 'Ticketing');
        expect(explicit.effective, isFalse);
        expect(explicit.navId, 'nav-tickets');
        expect(explicit.scopes, <String>['tickets:read', 'tickets:write']);
        expect(explicit.group, 'PSA');
        expect(ElderModuleStatus.fromJson(explicit.toJson()), equals(explicit));

        final derived = ElderModuleStatus.fromJson(<String, dynamic>{
          'name': 'rmm',
          'installed': true,
          'licensed': true,
          'tenant_enabled': true,
        });
        expect(derived.title, 'rmm');
        expect(derived.effective, isTrue);

        expect(
          () =>
              ElderModuleStatus.fromJson(<String, dynamic>{'title': 'Broken'}),
          throwsFormatException,
        );
      },
    );

    test(
      'ElderLicenseStatus parses map and list features and equality works',
      () {
        final fromMap = ElderLicenseStatus.fromJson(<String, dynamic>{
          'license': <String, dynamic>{
            'tier': 'enterprise',
            'status': 'active',
            'domain_bypass': true,
            'bypass_domain': 'elderrms.app',
            'limits': <String, dynamic>{'nodes': 500, 'seats': 25},
            'features': <String, dynamic>{'sso': true, 'ai': true},
          },
        });
        expect(fromMap.tier, 'enterprise');
        expect(fromMap.status, 'active');
        expect(fromMap.domainBypass, isTrue);
        expect(fromMap.bypassDomain, 'elderrms.app');
        expect(fromMap.limits, <String, Object?>{'nodes': 500, 'seats': 25});
        expect(fromMap.features, <String, Object?>{'sso': true, 'ai': true});
        expect(ElderLicenseStatus.fromJson(fromMap.toJson()), equals(fromMap));

        final fromList = ElderLicenseStatus.fromJson(<String, dynamic>{
          'tier': 'professional',
          'status': 'active',
          'domainBypass': false,
          'features': <String>['rmm', 'alerts'],
        });
        expect(fromList.features, <String, Object?>{
          'rmm': true,
          'alerts': true,
        });
      },
    );
  });

  group('ElderModulesRepository', () {
    late FakeClock clock;
    late OfflineDatabase db;
    late SqliteOfflineStore store;
    late ScriptedHttpClient httpClient;
    late FakeTokenProvider tokenProvider;
    late PenguinApiClient apiClient;
    late ElderModulesRepository repository;

    setUp(() {
      clock = FakeClock(DateTime.utc(2026, 6, 1, 12));
      db = OfflineDatabase.inMemory();
      store = SqliteOfflineStore(db, clock: clock);
      httpClient = ScriptedHttpClient(delayFn: (_) async {});
      tokenProvider = FakeTokenProvider(initialToken: 'access-tok-1');
      apiClient = PenguinApiClient(
        config: AppConfig(
          productKey: 'elder',
          appVersion: '0.1.0',
          environment: PenguinEnvironment.prealpha,
          apiBaseUrl: Uri.parse('https://elder.example.com/portal'),
          licenseServerUrl: 'https://license.penguintech.io',
        ),
        tokens: tokenProvider,
        retry: const RetryPolicy(maxAttempts: 1),
        inner: httpClient,
      );
      repository = ElderModulesRepository(
        apiClient: apiClient,
        offlineStore: store,
      );
    });

    tearDown(() async {
      apiClient.close();
      db.close();
      await tokenProvider.dispose();
    });

    test(
      'online reads fetch endpoints with auth + User-Agent and persist to SQLite',
      () async {
        httpClient.queueResponse(
          statusCode: 200,
          body: jsonEncode(<String, Object?>{
            'id': 'sender-uuid-42',
            'username': 'alex',
            'email': 'alex@elder.test',
            'fullName': 'Alex Admin',
            'tenantId': 'tenant-uuid-9',
            'organizationId': 'org-uuid-77',
            'organizationName': 'Northwind IT',
            'tenantRole': 'owner',
            'globalRole': null,
            'mfaEnabled': true,
          }),
        );
        httpClient.queueResponse(
          statusCode: 200,
          body: jsonEncode(<String, Object?>{
            'modules': <Map<String, Object?>>[
              <String, Object?>{
                'name': 'tickets',
                'title': 'Service Desk',
                'installed': true,
                'licensed': true,
                'tenantEnabled': true,
                'effective': true,
                'navId': 'tickets',
                'scopes': <String>['elder.tickets:read'],
                'group': 'operations',
              },
              <String, Object?>{
                'name': 'billing',
                'title': 'Billing',
                'installed': true,
                'licensed': false,
                'tenantEnabled': true,
                'effective': false,
              },
            ],
          }),
        );
        httpClient.queueResponse(
          statusCode: 200,
          body: jsonEncode(<String, Object?>{
            'tier': 'enterprise',
            'status': 'active',
            'domainBypass': false,
            'bypassDomain': null,
            'limits': <String, Object?>{'nodes': 200},
            'features': <String, Object?>{'audit': true},
          }),
        );

        final bootstrap = await repository.loadBootstrapInfo();
        expect(bootstrap.isOk, isTrue);
        final info = bootstrap.valueOrNull!;
        expect(info.fromCache, isFalse);
        expect(info.senderId, 'sender-uuid-42');
        expect(info.organizationId, 'org-uuid-77');
        expect(info.effectiveModules.map((m) => m.name), <String>['tickets']);
        expect(info.isModuleEffective('tickets'), isTrue);
        expect(info.isModuleEffective('billing'), isFalse);
        expect(info.licenseStatus?.tier, 'enterprise');

        expect(httpClient.seenRequests, hasLength(3));
        for (final req in httpClient.seenRequests) {
          expect(
            req.headers['authorization'] ?? req.headers['Authorization'],
            'Bearer access-tok-1',
          );
          expect(req.headers['User-Agent'], ElderPortalAuthBackend.userAgent);
        }

        // Verify real SQLite cache buckets were populated.
        expect(
          await store.get(
            ElderModulesRepository.profileCollection,
            ElderModulesRepository.cacheRecordId,
          ),
          isNotNull,
        );
        expect(
          await store.get(
            ElderModulesRepository.modulesCollection,
            ElderModulesRepository.cacheRecordId,
          ),
          isNotNull,
        );
        expect(
          await store.get(
            ElderModulesRepository.licensingCollection,
            ElderModulesRepository.cacheRecordId,
          ),
          isNotNull,
        );
      },
    );

    test(
      'offline network failure falls back to SqliteOfflineStore cache',
      () async {
        await store.put(
          ElderModulesRepository.profileCollection,
          ElderModulesRepository.cacheRecordId,
          <String, Object?>{
            'id': 'cached-sender-99',
            'username': 'offline-op',
            'email': 'offline@elder.test',
            'tenantId': 'tenant-cached',
            'organizationId': 'org-cached-55',
            'mfaEnabled': true,
          },
        );
        await store.put(
          ElderModulesRepository.modulesCollection,
          ElderModulesRepository.cacheRecordId,
          <String, Object?>{
            'modules': <Map<String, Object?>>[
              <String, Object?>{
                'name': 'rmm',
                'title': 'RMM',
                'installed': true,
                'licensed': true,
                'tenantEnabled': true,
                'effective': true,
              },
              <String, Object?>{
                'name': 'vault',
                'title': 'Vault',
                'installed': true,
                'licensed': true,
                'tenantEnabled': false,
                'effective': false,
              },
            ],
          },
        );
        await store.put(
          ElderModulesRepository.licensingCollection,
          ElderModulesRepository.cacheRecordId,
          <String, Object?>{
            'tier': 'professional',
            'status': 'cached',
            'domainBypass': false,
          },
        );

        // Direct offline startup read (zero HTTP calls).
        final directCached = await repository.readCachedBootstrapInfo();
        expect(directCached, isNotNull);
        expect(directCached!.fromCache, isTrue);
        expect(directCached.organizationId, 'org-cached-55');
        expect(directCached.senderId, 'cached-sender-99');
        expect(directCached.effectiveModules.map((m) => m.name), <String>[
          'rmm',
        ]);
        expect(httpClient.seenRequests, isEmpty);

        // Network failures during fetchMe/fetchModules/fetchLicenseStatus fall back.
        httpClient.queueError(const SocketException('offline'));
        httpClient.queueError(const SocketException('offline'));
        httpClient.queueError(const SocketException('offline'));

        final offlineResult = await repository.loadBootstrapInfo();
        expect(offlineResult.isOk, isTrue);
        final info = offlineResult.valueOrNull!;
        expect(info.organizationId, 'org-cached-55');
        expect(info.senderId, 'cached-sender-99');
        expect(info.effectiveModules.map((m) => m.name), <String>['rmm']);
        expect(info.licenseStatus?.tier, 'professional');
      },
    );

    test(
      'fails loud when offline with empty cache or on server 500/401',
      () async {
        httpClient.queueError(const SocketException('offline'));
        final emptyOffline = await repository.fetchMe();
        expect(emptyOffline.isOk, isFalse);
        expect(
          (emptyOffline as Err<ElderUserProfile>).failure,
          isA<NetworkFailure>(),
        );

        // Populate cache, then ensure 500 does NOT silently serve stale cache.
        await store.put(
          ElderModulesRepository.profileCollection,
          ElderModulesRepository.cacheRecordId,
          <String, Object?>{
            'id': 'cached-id',
            'username': 'u',
            'email': 'u@e.test',
            'tenantId': 't',
            'organizationId': 'o',
            'mfaEnabled': false,
          },
        );
        httpClient.queueResponse(statusCode: 500, body: '{"error":"boom"}');
        final serverErr = await repository.fetchMe();
        expect(serverErr.isOk, isFalse);
        expect(
          (serverErr as Err<ElderUserProfile>).failure,
          isA<ServerFailure>(),
        );

        await repository.clearCache();
        expect(await repository.readCachedMe(), isNull);
        expect(await repository.readCachedBootstrapInfo(), isNull);
      },
    );

    test(
      'Riverpod providers gate on Authenticated and expose bootstrap models',
      () async {
        final jwt = _buildJwt(clock.now().add(const Duration(hours: 1)));
        final sessionStore = _InMemorySessionStore(null);

        final container = ProviderContainer(
          overrides: [
            clockProvider.overrideWithValue(clock),
            apiClientProvider.overrideWithValue(apiClient),
            offlineStoreProvider.overrideWithValue(store),
            sessionStoreProvider.overrideWithValue(sessionStore),
            timerFactoryProvider.overrideWithValue((_, _) => _FakeTimer()),
            authBackendProvider.overrideWithValue(
              ElderPortalAuthBackend(
                apiBaseUrl: Uri.parse('https://elder.example.com'),
                clock: clock,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        // Unauthenticated -> null bootstrap info, zero HTTP calls.
        await container.read(authControllerProvider.notifier).initialize();
        final unauthInfo = await container.read(
          elderBootstrapInfoProvider.future,
        );
        expect(unauthInfo, isNull);
        expect(httpClient.seenRequests, isEmpty);

        // Log in -> Authenticated triggers bootstrap fetch.
        httpClient.queueResponse(
          statusCode: 200,
          body: jsonEncode(<String, Object?>{
            'id': 'provider-user-1',
            'username': 'op',
            'email': 'op@elder.test',
            'tenantId': 't1',
            'organizationId': 'org-provider-1',
            'mfaEnabled': true,
          }),
        );
        httpClient.queueResponse(
          statusCode: 200,
          body: jsonEncode(<Map<String, Object?>>[
            <String, Object?>{
              'name': 'alerts',
              'title': 'Alerts',
              'installed': true,
              'licensed': true,
              'tenantEnabled': true,
              'effective': true,
            },
          ]),
        );
        httpClient.queueResponse(
          statusCode: 200,
          body: jsonEncode(<String, Object?>{
            'tier': 'enterprise',
            'status': 'bypass',
            'domainBypass': true,
            'bypassDomain': 'elderrms.app',
          }),
        );

        final loginResult = await container
            .read(authControllerProvider.notifier)
            .login(
              LoginRequest.fromLoginResponse(
                LoginResponse(success: true, token: jwt, refreshToken: 'rt-1'),
              ),
            );
        expect(loginResult.isOk, isTrue);

        container.invalidate(elderBootstrapInfoProvider);
        final authInfo = await container.read(
          elderBootstrapInfoProvider.future,
        );
        expect(authInfo, isNotNull);
        expect(authInfo!.organizationId, 'org-provider-1');
        expect(authInfo.senderId, 'provider-user-1');
        expect(container.read(elderUserProfileProvider)?.id, 'provider-user-1');
        expect(
          container.read(elderEffectiveModulesProvider).map((m) => m.name),
          <String>['alerts'],
        );
        expect(
          container.read(elderLicenseStatusProvider)?.domainBypass,
          isTrue,
        );

        final cachedProviderValue = await container.read(
          elderCachedBootstrapInfoProvider.future,
        );
        expect(cachedProviderValue?.organizationId, 'org-provider-1');
      },
    );

    test(
      'handles corrupt cache records, storage write failures, and partial load failures',
      () async {
        final warnings = <String>[];
        final loggingRepo = ElderModulesRepository(
          apiClient: apiClient,
          offlineStore: _FailingPutOfflineStore(store),
          logger: _RecordingLogger(warnings),
        );

        // Online fetch succeeds even if OfflineStore.put fails (logged as warn).
        httpClient.queueResponse(
          statusCode: 200,
          body: jsonEncode(<String, Object?>{
            'id': 42,
            'username': 'int-id-user',
            'email': 'int@elder.test',
            'tenantId': 't-int',
            'organizationId': 'org-int',
            'mfaEnabled': false,
          }),
        );
        final meRes = await loggingRepo.fetchMe();
        expect(meRes.isOk, isTrue);
        expect(meRes.valueOrNull!.id, '42');
        expect(warnings, isNotEmpty);

        // Corrupt SQLite entries return null safely instead of crashing.
        await store.put(
          ElderModulesRepository.profileCollection,
          ElderModulesRepository.cacheRecordId,
          <String, Object?>{'invalid': true},
        );
        await store.put(
          ElderModulesRepository.modulesCollection,
          ElderModulesRepository.cacheRecordId,
          <String, Object?>{'modules': 'not-a-list'},
        );
        await store.put(
          ElderModulesRepository.licensingCollection,
          ElderModulesRepository.cacheRecordId,
          <String, Object?>{'limits': 'bad', 'features': 'bad'},
        );
        db.execute(
          'UPDATE cache_entries SET json = ? WHERE collection = ?',
          <Object?>['[]', ElderModulesRepository.licensingCollection],
        );

        expect(await loggingRepo.readCachedMe(), isNull);
        expect(await loggingRepo.readCachedModules(), isNull);
        expect(await loggingRepo.readCachedLicenseStatus(), isNull);

        // Empty cache + NetworkFailure fails loud for modules & licensing.
        await store.clear(ElderModulesRepository.profileCollection);
        await store.clear(ElderModulesRepository.modulesCollection);
        await store.clear(ElderModulesRepository.licensingCollection);

        httpClient.queueError(const SocketException('offline'));
        expect(
          ((await repository.fetchModules()) as Err<List<ElderModuleStatus>>)
              .failure,
          isA<NetworkFailure>(),
        );
        httpClient.queueError(const SocketException('offline'));
        expect(
          ((await repository.fetchLicenseStatus()) as Err<ElderLicenseStatus>)
              .failure,
          isA<NetworkFailure>(),
        );

        // loadBootstrapInfo fails loud when modules or licensing fails.
        httpClient.queueResponse(
          statusCode: 200,
          body: jsonEncode(<String, Object?>{
            'id': 'u1',
            'organizationId': 'o1',
          }),
        );
        httpClient.queueResponse(statusCode: 500, body: '{}');
        httpClient.queueResponse(
          statusCode: 200,
          body: jsonEncode(<String, Object?>{'tier': 'free', 'status': 'ok'}),
        );
        expect(
          ((await repository.loadBootstrapInfo()) as Err<ElderBootstrapInfo>)
              .failure,
          isA<ServerFailure>(),
        );

        httpClient.queueResponse(
          statusCode: 200,
          body: jsonEncode(<String, Object?>{
            'id': 'u1',
            'organizationId': 'o1',
          }),
        );
        httpClient.queueResponse(statusCode: 200, body: '[]');
        httpClient.queueResponse(statusCode: 500, body: '{}');
        expect(
          ((await repository.loadBootstrapInfo()) as Err<ElderBootstrapInfo>)
              .failure,
          isA<ServerFailure>(),
        );

        // Deep equality on ElderLicenseStatus with nested maps & lists.
        final licA = ElderLicenseStatus.fromJson(<String, dynamic>{
          'tier': 'enterprise',
          'status': 'active',
          'domainBypass': false,
          'limits': <String, Object?>{
            'nested': <String, Object?>{'a': 1},
            'items': <Object?>[1, 2],
          },
        });
        final licB = ElderLicenseStatus.fromJson(licA.toJson());
        expect(licA, equals(licB));
        expect(licA.hashCode, licB.hashCode);
      },
    );
  });
}

class _FailingPutOfflineStore implements OfflineStore {
  _FailingPutOfflineStore(this._delegate);

  final OfflineStore _delegate;

  @override
  Future<void> clear(String collection) => _delegate.clear(collection);

  @override
  Future<CachedEntry?> get(String collection, String id) =>
      _delegate.get(collection, id);

  @override
  Future<List<CachedEntry>> list(String collection) =>
      _delegate.list(collection);

  @override
  Future<void> put(
    String collection,
    String id,
    Map<String, Object?> data, {
    DateTime? fetchedAt,
  }) async {
    throw const StorageFailure('disk full');
  }

  @override
  Future<void> remove(String collection, String id) =>
      _delegate.remove(collection, id);
}

class _RecordingLogger implements PenguinLogger {
  _RecordingLogger(this.messages);

  final List<String> messages;

  @override
  void debug(String message, {Map<String, Object?> attributes = const {}}) {}

  @override
  void error(
    String message, {
    Map<String, Object?> attributes = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {}

  @override
  void info(String message, {Map<String, Object?> attributes = const {}}) {}

  @override
  void log(
    LogLevel level,
    String message, {
    Map<String, Object?> attributes = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {}

  @override
  void warn(String message, {Map<String, Object?> attributes = const {}}) {
    messages.add(message);
  }
}
