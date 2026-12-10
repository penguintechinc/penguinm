import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/api.dart';
import 'package:penguin_core/auth.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';

import 'elder_portal_auth_backend.dart';

/// Authenticated Elder user and tenant profile returned by
/// `GET /api/v1/portal-auth/me`.
class ElderUserProfile {
  /// Creates an [ElderUserProfile] with identity, organization, and role
  /// metadata.
  const ElderUserProfile({
    required this.id,
    required this.username,
    required this.email,
    this.fullName,
    required this.tenantId,
    required this.organizationId,
    this.organizationName,
    this.tenantRole,
    this.globalRole,
    required this.mfaEnabled,
  });

  /// Parses an [ElderUserProfile] from a JSON map, accepting both camelCase and
  /// snake_case field names.
  factory ElderUserProfile.fromJson(Map<String, dynamic> json) {
    final normalized = _normalizeMap(json);
    final rawUser = normalized['user'];
    final source =
        normalized['id'] == null &&
            normalized['user_id'] == null &&
            normalized['userId'] == null &&
            rawUser is Map<Object?, Object?>
        ? _normalizeMap(rawUser)
        : normalized;

    final id = _readIdString(source, <String>[
      'id',
      'userId',
      'user_id',
      'publicId',
      'public_id',
      'sub',
    ]);
    if (id == null) {
      throw const FormatException(
        'ElderUserProfile JSON is missing required id',
      );
    }

    final rawOrg = normalized['organization'];
    final orgMap = rawOrg is Map<Object?, Object?>
        ? _normalizeMap(rawOrg)
        : null;

    final organizationId =
        _readIdString(source, <String>[
          'organizationId',
          'organization_id',
          'orgId',
          'org_id',
        ]) ??
        (orgMap != null
            ? _readIdString(orgMap, <String>['id', 'organizationId'])
            : null) ??
        _readIdString(normalized, <String>[
          'organizationId',
          'organization_id',
        ]) ??
        '';

    final organizationName =
        _readOptionalString(source, <String>[
          'organizationName',
          'organization_name',
          'orgName',
          'org_name',
        ]) ??
        (orgMap != null
            ? _readOptionalString(orgMap, <String>['name', 'title'])
            : null) ??
        _readOptionalString(normalized, <String>[
          'organizationName',
          'organization_name',
        ]);

    final tenantId =
        _readIdString(source, <String>['tenantId', 'tenant_id', 'tenant']) ??
        _readIdString(normalized, <String>[
          'tenantId',
          'tenant_id',
          'tenant',
        ]) ??
        '';

    return ElderUserProfile(
      id: id,
      username:
          _readOptionalString(source, <String>[
            'username',
            'userName',
            'user_name',
          ]) ??
          '',
      email: _readOptionalString(source, <String>['email']) ?? '',
      fullName: _readOptionalString(source, <String>[
        'fullName',
        'full_name',
        'name',
        'displayName',
        'display_name',
      ]),
      tenantId: tenantId,
      organizationId: organizationId,
      organizationName: organizationName,
      tenantRole: _readOptionalString(source, <String>[
        'tenantRole',
        'tenant_role',
      ]),
      globalRole: _readOptionalString(source, <String>[
        'globalRole',
        'global_role',
        'role',
      ]),
      mfaEnabled: _readBool(source, <String>['mfaEnabled', 'mfa_enabled']),
    );
  }

  /// User UUID (`sender_id` for chat/notifications and audit identity).
  final String id;

  /// Account username handle.
  final String username;

  /// Primary email address.
  final String email;

  /// User display name, if set.
  final String? fullName;

  /// Owning tenant UUID.
  final String tenantId;

  /// Active organization UUID within the tenant.
  final String organizationId;

  /// Display name of the active organization, if provided.
  final String? organizationName;

  /// User's role within the current tenant, if provided.
  final String? tenantRole;

  /// User's global operator role, if any.
  final String? globalRole;

  /// Whether MFA is enrolled and enabled for this user.
  final bool mfaEnabled;

  /// Serializes this profile into a JSON-compatible map for offline caching.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'username': username,
    'email': email,
    'fullName': fullName,
    'tenantId': tenantId,
    'organizationId': organizationId,
    'organizationName': organizationName,
    'tenantRole': tenantRole,
    'globalRole': globalRole,
    'mfaEnabled': mfaEnabled,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ElderUserProfile &&
        other.id == id &&
        other.username == username &&
        other.email == email &&
        other.fullName == fullName &&
        other.tenantId == tenantId &&
        other.organizationId == organizationId &&
        other.organizationName == organizationName &&
        other.tenantRole == tenantRole &&
        other.globalRole == globalRole &&
        other.mfaEnabled == mfaEnabled;
  }

  @override
  int get hashCode => Object.hash(
    id,
    username,
    email,
    fullName,
    tenantId,
    organizationId,
    organizationName,
    tenantRole,
    globalRole,
    mfaEnabled,
  );
}

/// Availability and permission metadata for one Elder module returned by
/// `GET /api/v1/modules`.
class ElderModuleStatus {
  /// Creates an [ElderModuleStatus] describing install, license, and
  /// tenant enablement status.
  const ElderModuleStatus({
    required this.name,
    required this.title,
    required this.installed,
    required this.licensed,
    required this.tenantEnabled,
    required this.effective,
    this.navId,
    this.scopes = const <String>[],
    this.group,
  });

  /// Parses an [ElderModuleStatus] from a JSON map.
  factory ElderModuleStatus.fromJson(Map<String, dynamic> json) {
    final map = _normalizeMap(json);
    final name = _readOptionalString(map, <String>['name', 'id', 'module']);
    if (name == null) {
      throw const FormatException(
        'ElderModuleStatus JSON is missing required name',
      );
    }

    final installed = _readBool(map, <String>['installed']);
    final licensed = _readBool(map, <String>['licensed']);
    final tenantEnabled = _readBool(map, <String>[
      'tenantEnabled',
      'tenant_enabled',
      'enabled',
    ]);
    final effectiveValue = map['effective'];
    final effective = effectiveValue is bool
        ? effectiveValue
        : (installed && licensed && tenantEnabled);

    return ElderModuleStatus(
      name: name,
      title:
          _readOptionalString(map, <String>[
            'title',
            'displayName',
            'display_name',
            'label',
          ]) ??
          name,
      installed: installed,
      licensed: licensed,
      tenantEnabled: tenantEnabled,
      effective: effective,
      navId: _readOptionalString(map, <String>['navId', 'nav_id']),
      scopes: _readStringList(map['scopes']),
      group: _readOptionalString(map, <String>['group', 'category']),
    );
  }

  /// Machine module key (for example `tickets`, `rmm`, `vault`).
  final String name;

  /// Human-readable module title.
  final String title;

  /// Whether the module package is installed on the Elder deployment.
  final bool installed;

  /// Whether the active license permits this module.
  final bool licensed;

  /// Whether the current tenant administrator enabled this module.
  final bool tenantEnabled;

  /// Whether the module is effectively active for the signed-in user.
  final bool effective;

  /// Navigation identifier associated with the module, if any.
  final String? navId;

  /// OIDC/API scopes required or exposed by this module.
  final List<String> scopes;

  /// Logical navigation group name, if any.
  final String? group;

  /// Serializes this module status into a JSON-compatible map.
  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'title': title,
    'installed': installed,
    'licensed': licensed,
    'tenantEnabled': tenantEnabled,
    'effective': effective,
    'navId': navId,
    'scopes': scopes,
    'group': group,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ElderModuleStatus &&
        other.name == name &&
        other.title == title &&
        other.installed == installed &&
        other.licensed == licensed &&
        other.tenantEnabled == tenantEnabled &&
        other.effective == effective &&
        other.navId == navId &&
        _listEquals(other.scopes, scopes) &&
        other.group == group;
  }

  @override
  int get hashCode => Object.hash(
    name,
    title,
    installed,
    licensed,
    tenantEnabled,
    effective,
    navId,
    Object.hashAll(scopes),
    group,
  );
}

/// Deployment license tier, bypass state, limits, and feature entitlements
/// returned by `GET /api/v1/licensing/status`.
class ElderLicenseStatus {
  /// Creates an [ElderLicenseStatus] from server entitlement fields.
  const ElderLicenseStatus({
    required this.tier,
    required this.status,
    required this.domainBypass,
    this.bypassDomain,
    this.limits = const <String, Object?>{},
    this.features = const <String, Object?>{},
  });

  /// Parses an [ElderLicenseStatus] from a JSON map.
  factory ElderLicenseStatus.fromJson(Map<String, dynamic> json) {
    final normalized = _normalizeMap(json);
    final rawLicense = normalized['license'];
    final source =
        normalized['tier'] == null &&
            normalized['status'] == null &&
            rawLicense is Map<Object?, Object?>
        ? _normalizeMap(rawLicense)
        : normalized;

    final rawLimits = source['limits'];
    final limits = rawLimits is Map<Object?, Object?>
        ? _normalizeMap(rawLimits)
        : const <String, Object?>{};

    final rawFeatures = source['features'];
    final Map<String, Object?> features;
    if (rawFeatures is Map<Object?, Object?>) {
      features = _normalizeMap(rawFeatures);
    } else if (rawFeatures is List<Object?>) {
      features = <String, Object?>{
        for (final item in rawFeatures)
          if (item is String && item.isNotEmpty) item: true,
      };
    } else {
      features = const <String, Object?>{};
    }

    return ElderLicenseStatus(
      tier: _readOptionalString(source, <String>['tier']) ?? 'free',
      status: _readOptionalString(source, <String>['status']) ?? 'unknown',
      domainBypass: _readBool(source, <String>[
        'domainBypass',
        'domain_bypass',
      ]),
      bypassDomain: _readOptionalString(source, <String>[
        'bypassDomain',
        'bypass_domain',
      ]),
      limits: limits,
      features: features,
    );
  }

  /// Resolved tier name (`free`, `professional`, or `enterprise`).
  final String tier;

  /// License validation status string (`active`, `bypass`, `grace`, etc.).
  final String status;

  /// Whether license checks are bypassed because the host is a PenguinTech
  /// bypass domain.
  final bool domainBypass;

  /// Matched bypass domain if [domainBypass] is true.
  final String? bypassDomain;

  /// Numeric/structured tier limits enforced for this deployment.
  final Map<String, Object?> limits;

  /// Feature entitlement flags returned by the licensing service.
  final Map<String, Object?> features;

  /// Serializes this license status into a JSON-compatible map.
  Map<String, Object?> toJson() => <String, Object?>{
    'tier': tier,
    'status': status,
    'domainBypass': domainBypass,
    'bypassDomain': bypassDomain,
    'limits': limits,
    'features': features,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ElderLicenseStatus &&
        other.tier == tier &&
        other.status == status &&
        other.domainBypass == domainBypass &&
        other.bypassDomain == bypassDomain &&
        _mapEquals(other.limits, limits) &&
        _mapEquals(other.features, features);
  }

  @override
  int get hashCode => Object.hash(
    tier,
    status,
    domainBypass,
    bypassDomain,
    _deepHash(limits),
    _deepHash(features),
  );
}

/// Combined startup bootstrap payload combining the signed-in user's profile,
/// module visibility list, and license status.
class ElderBootstrapInfo {
  /// Creates an [ElderBootstrapInfo] snapshot from [profile], [modules], and
  /// optional [licenseStatus].
  const ElderBootstrapInfo({
    required this.profile,
    required this.modules,
    this.licenseStatus,
    this.fromCache = false,
  });

  /// Signed-in user identity and organization metadata.
  final ElderUserProfile profile;

  /// Complete module list reported by the Elder server.
  final List<ElderModuleStatus> modules;

  /// Current licensing status, if fetched or cached.
  final ElderLicenseStatus? licenseStatus;

  /// Whether this snapshot originated from offline SQLite cache.
  final bool fromCache;

  /// Active organization identifier from [profile].
  String get organizationId => profile.organizationId;

  /// Current user identifier (`sender_id`) from [profile].
  String get senderId => profile.id;

  /// Subset of [modules] that are effectively enabled for the user.
  List<ElderModuleStatus> get effectiveModules =>
      modules.where((m) => m.effective).toList(growable: false);

  /// Returns whether the module named [moduleName] is effectively enabled.
  bool isModuleEffective(String moduleName) =>
      modules.any((m) => m.name == moduleName && m.effective);
}

/// Repository reading `/api/v1/portal-auth/me`, `/api/v1/modules`, and
/// `/api/v1/licensing/status` with SQLite offline caching via [OfflineStore].
///
/// Online reads refresh the `elder.profile`, `elder.modules`, and
/// `elder.licensing` cache buckets; network failures fall back to cached
/// records when available and fail loud otherwise.
class ElderModulesRepository {
  /// Creates an [ElderModulesRepository] backed by [apiClient] and
  /// [offlineStore].
  const ElderModulesRepository({
    required this._apiClient,
    required this._offlineStore,
    this._logger,
  });

  /// Offline cache collection for the authenticated user profile.
  static const String profileCollection = 'elder.profile';

  /// Offline cache collection for module availability metadata.
  static const String modulesCollection = 'elder.modules';

  /// Offline cache collection for licensing status metadata.
  static const String licensingCollection = 'elder.licensing';

  /// Record key used within each cache collection.
  static const String cacheRecordId = 'current';

  /// Relative API path for current user profile.
  static const String mePath = ElderPortalAuthBackend.mePath;

  /// Relative API path for module visibility.
  static const String modulesPath = '/api/v1/modules';

  /// Relative API path for licensing status.
  static const String licensingStatusPath = '/api/v1/licensing/status';

  static const Map<String, String> _defaultHeaders = <String, String>{
    'User-Agent': ElderPortalAuthBackend.userAgent,
  };

  final PenguinApiClient _apiClient;
  final OfflineStore _offlineStore;
  final PenguinLogger? _logger;

  /// Fetches the authenticated user's profile from `/api/v1/portal-auth/me`,
  /// caching to `elder.profile` and falling back on network failures.
  Future<Result<ElderUserProfile>> fetchMe() async {
    final response = await _apiClient.get<ElderUserProfile>(
      mePath,
      headers: _defaultHeaders,
      decode: (json) {
        if (json is! Map<Object?, Object?>) {
          throw const FormatException('Expected JSON object from /me');
        }
        return ElderUserProfile.fromJson(_normalizeMap(json));
      },
    );

    if (response case Ok(:final value)) {
      await _safePut(profileCollection, value.toJson());
      return Result.ok(value);
    }

    final failure = (response as Err<ElderUserProfile>).failure;
    if (failure is NetworkFailure) {
      final cached = await readCachedMe();
      if (cached != null) {
        return Result.ok(cached);
      }
    }
    return Result.err(failure);
  }

  /// Fetches module statuses from `/api/v1/modules`, caching to
  /// `elder.modules` and falling back on network failures.
  Future<Result<List<ElderModuleStatus>>> fetchModules() async {
    final response = await _apiClient.get<List<ElderModuleStatus>>(
      modulesPath,
      headers: _defaultHeaders,
      decode: _decodeModulesResponse,
    );

    if (response case Ok(:final value)) {
      await _safePut(modulesCollection, <String, Object?>{
        'modules': <Map<String, Object?>>[
          for (final module in value) module.toJson(),
        ],
      });
      return Result.ok(value);
    }

    final failure = (response as Err<List<ElderModuleStatus>>).failure;
    if (failure is NetworkFailure) {
      final cached = await readCachedModules();
      if (cached != null) {
        return Result.ok(cached);
      }
    }
    return Result.err(failure);
  }

  /// Fetches licensing status from `/api/v1/licensing/status`, caching to
  /// `elder.licensing` and falling back on network failures.
  Future<Result<ElderLicenseStatus>> fetchLicenseStatus() async {
    final response = await _apiClient.get<ElderLicenseStatus>(
      licensingStatusPath,
      headers: _defaultHeaders,
      decode: (json) {
        if (json is! Map<Object?, Object?>) {
          throw const FormatException(
            'Expected JSON object from /licensing/status',
          );
        }
        return ElderLicenseStatus.fromJson(_normalizeMap(json));
      },
    );

    if (response case Ok(:final value)) {
      await _safePut(licensingCollection, value.toJson());
      return Result.ok(value);
    }

    final failure = (response as Err<ElderLicenseStatus>).failure;
    if (failure is NetworkFailure) {
      final cached = await readCachedLicenseStatus();
      if (cached != null) {
        return Result.ok(cached);
      }
    }
    return Result.err(failure);
  }

  /// Reads the cached [ElderUserProfile] from `elder.profile`, or returns
  /// `null` if none exists or the cached payload is invalid.
  Future<ElderUserProfile?> readCachedMe() async {
    try {
      final entry = await _offlineStore.get(profileCollection, cacheRecordId);
      if (entry == null) return null;
      return ElderUserProfile.fromJson(entry.data);
    } catch (error) {
      _logger?.warn(
        'Failed to read cached Elder profile',
        attributes: <String, Object?>{'error': error.toString()},
      );
      return null;
    }
  }

  /// Reads the cached module list from `elder.modules`, or returns `null` if
  /// not yet cached.
  Future<List<ElderModuleStatus>?> readCachedModules() async {
    try {
      final entry = await _offlineStore.get(modulesCollection, cacheRecordId);
      if (entry == null) return null;
      return _decodeModulesResponse(entry.data);
    } catch (error) {
      _logger?.warn(
        'Failed to read cached Elder modules',
        attributes: <String, Object?>{'error': error.toString()},
      );
      return null;
    }
  }

  /// Reads the cached [ElderLicenseStatus] from `elder.licensing`, or returns
  /// `null` if not yet cached.
  Future<ElderLicenseStatus?> readCachedLicenseStatus() async {
    try {
      final entry = await _offlineStore.get(licensingCollection, cacheRecordId);
      if (entry == null) return null;
      return ElderLicenseStatus.fromJson(entry.data);
    } catch (error) {
      _logger?.warn(
        'Failed to read cached Elder licensing status',
        attributes: <String, Object?>{'error': error.toString()},
      );
      return null;
    }
  }

  /// Reads cached startup bootstrap metadata directly from SQLite without
  /// issuing network requests, returning `null` when profile or modules are
  /// absent.
  Future<ElderBootstrapInfo?> readCachedBootstrapInfo() async {
    final profile = await readCachedMe();
    final modules = await readCachedModules();
    if (profile == null || modules == null) {
      return null;
    }
    final licenseStatus = await readCachedLicenseStatus();
    return ElderBootstrapInfo(
      profile: profile,
      modules: modules,
      licenseStatus: licenseStatus,
      fromCache: true,
    );
  }

  /// Loads profile, modules, and licensing status in parallel, failing loud if
  /// any call fails with no cached offline fallback.
  Future<Result<ElderBootstrapInfo>> loadBootstrapInfo() async {
    final meFuture = fetchMe();
    final modulesFuture = fetchModules();
    final licenseFuture = fetchLicenseStatus();

    final meResult = await meFuture;
    if (meResult case Err(:final failure)) {
      return Result.err(failure);
    }

    final modulesResult = await modulesFuture;
    if (modulesResult case Err(:final failure)) {
      return Result.err(failure);
    }

    final licenseResult = await licenseFuture;
    if (licenseResult case Err(:final failure)) {
      return Result.err(failure);
    }

    return Result.ok(
      ElderBootstrapInfo(
        profile: meResult.valueOrNull!,
        modules: modulesResult.valueOrNull!,
        licenseStatus: licenseResult.valueOrNull,
      ),
    );
  }

  /// Clears cached profile, module, and license records (for example on logout
  /// or server URL change).
  Future<void> clearCache() async {
    await _offlineStore.clear(profileCollection);
    await _offlineStore.clear(modulesCollection);
    await _offlineStore.clear(licensingCollection);
  }

  Future<void> _safePut(String collection, Map<String, Object?> data) async {
    try {
      await _offlineStore.put(collection, cacheRecordId, data);
    } catch (error) {
      _logger?.warn(
        'Failed to persist Elder bootstrap cache',
        attributes: <String, Object?>{
          'collection': collection,
          'error': error.toString(),
        },
      );
    }
  }

  List<ElderModuleStatus> _decodeModulesResponse(Object? json) {
    final List<Object?> rawList;
    if (json is List<Object?>) {
      rawList = json;
    } else if (json is Map<Object?, Object?>) {
      final normalized = _normalizeMap(json);
      final candidate =
          normalized['modules'] ?? normalized['items'] ?? normalized['data'];
      if (candidate is! List<Object?>) {
        throw const FormatException(
          'Expected modules list in /api/v1/modules response',
        );
      }
      rawList = candidate;
    } else {
      throw const FormatException(
        'Expected JSON array or object from /api/v1/modules',
      );
    }

    final modules = <ElderModuleStatus>[];
    for (final item in rawList) {
      if (item is! Map<Object?, Object?>) {
        throw const FormatException('Module entry must be a JSON object');
      }
      modules.add(ElderModuleStatus.fromJson(_normalizeMap(item)));
    }
    return List<ElderModuleStatus>.unmodifiable(modules);
  }
}

/// Provides [ElderModulesRepository] wired to [apiClientProvider] and
/// [offlineStoreProvider].
final elderModulesRepositoryProvider = Provider<ElderModulesRepository>((ref) {
  return ElderModulesRepository(
    apiClient: ref.watch(apiClientProvider),
    offlineStore: ref.watch(offlineStoreProvider),
    logger: ref.watch(loggerProvider),
  );
});

/// Loads [ElderBootstrapInfo] whenever [authControllerProvider] holds an
/// [Authenticated] session, returning `null` while unauthenticated.
final elderBootstrapInfoProvider = FutureProvider<ElderBootstrapInfo?>((
  ref,
) async {
  final authState = ref.watch(authControllerProvider);
  if (authState is! Authenticated) {
    return null;
  }
  final repository = ref.watch(elderModulesRepositoryProvider);
  final result = await repository.loadBootstrapInfo();
  return result.fold((info) => info, (failure) => throw failure);
});

/// Reads previously cached [ElderBootstrapInfo] from [OfflineStore] without
/// network I/O for immediate offline startup checks.
final elderCachedBootstrapInfoProvider = FutureProvider<ElderBootstrapInfo?>((
  ref,
) async {
  final repository = ref.watch(elderModulesRepositoryProvider);
  return repository.readCachedBootstrapInfo();
});

/// Exposes the signed-in [ElderUserProfile] resolved from
/// [elderBootstrapInfoProvider], or `null` when unavailable.
final elderUserProfileProvider = Provider<ElderUserProfile?>((ref) {
  return ref.watch(elderBootstrapInfoProvider).asData?.value?.profile;
});

/// Exposes the list of effectively enabled [ElderModuleStatus] entries from
/// [elderBootstrapInfoProvider].
final elderEffectiveModulesProvider = Provider<List<ElderModuleStatus>>((ref) {
  return ref
          .watch(elderBootstrapInfoProvider)
          .asData
          ?.value
          ?.effectiveModules ??
      const <ElderModuleStatus>[];
});

/// Exposes the current [ElderLicenseStatus] resolved from
/// [elderBootstrapInfoProvider], or `null` when unavailable.
final elderLicenseStatusProvider = Provider<ElderLicenseStatus?>((ref) {
  return ref.watch(elderBootstrapInfoProvider).asData?.value?.licenseStatus;
});

Map<String, Object?> _normalizeMap(Map<Object?, Object?> raw) {
  return <String, Object?>{
    for (final entry in raw.entries)
      if (entry.key is String)
        entry.key! as String: _normalizeValue(entry.value),
  };
}

Object? _normalizeValue(Object? value) {
  if (value is Map<Object?, Object?>) {
    return _normalizeMap(value);
  }
  if (value is List<Object?>) {
    return <Object?>[for (final item in value) _normalizeValue(item)];
  }
  return value;
}

String? _readIdString(Map<String, Object?> map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    if (value is int) {
      return value.toString();
    }
  }
  return null;
}

String? _readOptionalString(Map<String, Object?> map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
  }
  return null;
}

bool _readBool(Map<String, Object?> map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value is bool) {
      return value;
    }
  }
  return false;
}

List<String> _readStringList(Object? value) {
  if (value is! List<Object?>) {
    return const <String>[];
  }
  return List<String>.unmodifiable(<String>[
    for (final item in value)
      if (item is String && item.isNotEmpty) item,
  ]);
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _mapEquals(Map<String, Object?> a, Map<String, Object?> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key)) return false;
    final otherValue = b[entry.key];
    if (!_deepEquals(entry.value, otherValue)) return false;
  }
  return true;
}

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map<String, Object?> && b is Map<String, Object?>) {
    return _mapEquals(a, b);
  }
  if (a is List<Object?> && b is List<Object?>) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

int _deepHash(Object? value) {
  if (value is Map<String, Object?>) {
    final sortedKeys = value.keys.toList()..sort();
    return Object.hashAll(<Object?>[
      for (final key in sortedKeys) Object.hash(key, _deepHash(value[key])),
    ]);
  }
  if (value is List<Object?>) {
    return Object.hashAll(<Object?>[for (final item in value) _deepHash(item)]);
  }
  return value.hashCode;
}
