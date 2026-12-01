import 'package:flutter/foundation.dart' show listEquals;

import '../services/gazer_log.dart';

/// Transport protocol of a Waddles `svc-streaming` endpoint, with stable
/// integer enum codes for wire/persistence typing.
///
/// Per `TargetValidator` Ruling R40, RootEncoder 2.8.1 leaves `rtmps://` TLS
/// hostname verification off, so only [rtmp] currently has
/// [supportedForPublish] `true`; [rtmps], [whip], [whep], and [srt] are all
/// `false` so [DestinationProtocolFilter.supportedPublish] guarantees every
/// selectable destination passes `TargetValidator`.
enum StreamingProtocol {
  rtmp(1, 'rtmp', 'RTMP', true),
  rtmps(2, 'rtmps', 'RTMPS', false),
  whip(3, 'whip', 'WHIP', false),
  whep(4, 'whep', 'WHEP', false),
  srt(5, 'srt', 'SRT', false);

  const StreamingProtocol(
    this.code,
    this.wireName,
    this.displayLabel,
    this.supportedForPublish,
  );

  /// Stable integer code for this protocol.
  final int code;

  /// Canonical lowercase wire identifier (`'rtmp'`, `'rtmps'`, `'whip'`,
  /// `'whep'`, `'srt'`).
  final String wireName;

  /// Human-readable short badge label (`'RTMP'`, `'RTMPS'`, `'WHIP'`,
  /// `'WHEP'`, `'SRT'`).
  final String displayLabel;

  /// Whether Gazer's current publisher supports ingesting to this protocol.
  final bool supportedForPublish;

  /// Looks up a [StreamingProtocol] by its integer [code], or `null` if unknown.
  static StreamingProtocol? fromCode(int code) {
    for (final StreamingProtocol value in StreamingProtocol.values) {
      if (value.code == code) return value;
    }
    return null;
  }

  /// Looks up a [StreamingProtocol] by case-insensitive [wireName], or `null`
  /// if absent/unrecognized.
  static StreamingProtocol? fromWireName(String? wireName) {
    if (wireName == null) return null;
    final String normalized = wireName.trim().toLowerCase();
    for (final StreamingProtocol value in StreamingProtocol.values) {
      if (value.wireName == normalized) return value;
    }
    return null;
  }
}

/// Filter selection for protocol filter chips in the Waddles destination picker.
///
/// Defaults to [supportedPublish] (prefiltering to endpoints whose protocol
/// Gazer can publish to directly — currently RTMP per Ruling R40).
enum DestinationProtocolFilter {
  supportedPublish,
  rtmp,
  rtmps,
  whip,
  whep,
  srt,
  all,
}

/// Functional category of a Waddles `svc-streaming` endpoint, with stable
/// integer codes.
enum WaddlesEndpointKind {
  broadcastIngest(1),
  callRoomWhip(2),
  callRoomWhep(3);

  const WaddlesEndpointKind(this.code);

  /// Stable integer code for this endpoint kind.
  final int code;
}

/// Supported outbound streaming bridge target platforms, with stable integer
/// enum codes.
enum BridgePlatform {
  twitch(1, 'twitch', 'Twitch', 'rtmp://live.twitch.tv/app'),
  youtube(2, 'youtube', 'YouTube', 'rtmp://a.rtmp.youtube.com/live2'),
  facebook(
    3,
    'facebook',
    'Facebook',
    'rtmps://live-api-s.facebook.com:443/rtmp/',
  ),
  kick(
    4,
    'kick',
    'Kick',
    'rtmps://fa723fc1b171.global-contribute.live-video.net/app',
  ),
  custom(5, 'custom', 'Custom RTMP', '');

  const BridgePlatform(
    this.code,
    this.wireName,
    this.displayLabel,
    this.defaultRtmpUrl,
  );

  /// Stable integer code for this platform.
  final int code;

  /// Canonical lowercase wire identifier (`'twitch'`, `'youtube'`, `'facebook'`,
  /// `'kick'`, `'custom'`).
  final String wireName;

  /// Human-readable display name.
  final String displayLabel;

  /// Default ingest URL for presets, or `''` for [custom].
  final String defaultRtmpUrl;

  /// Looks up a [BridgePlatform] by integer [code], or `null` if unknown.
  static BridgePlatform? fromCode(int code) {
    for (final BridgePlatform value in BridgePlatform.values) {
      if (value.code == code) return value;
    }
    return null;
  }

  /// Looks up a [BridgePlatform] by case-insensitive [wireName], or `null` if
  /// absent/unrecognized.
  static BridgePlatform? fromWireName(String? wireName) {
    if (wireName == null) return null;
    final String normalized = wireName.trim().toLowerCase();
    for (final BridgePlatform value in BridgePlatform.values) {
      if (value.wireName == normalized) return value;
    }
    return null;
  }
}

/// Maximum output resolution cap for an outbound Waddles streaming bridge,
/// with stable integer enum codes.
enum BridgeResolution {
  p720(1, '720p', '720p'),
  p1080(2, '1080p', '1080p'),
  p1440(3, '1440p', '1440p (2K)'),
  p2160(4, '2160p', '2160p (4K)');

  const BridgeResolution(this.code, this.wireName, this.displayLabel);

  /// Stable integer code for this resolution cap.
  final int code;

  /// Wire identifier expected by Waddles (`'720p'`, `'1080p'`, `'1440p'`,
  /// `'2160p'`).
  final String wireName;

  /// Human-readable display label.
  final String displayLabel;

  /// Looks up a [BridgeResolution] by integer [code], or `null` if unknown.
  static BridgeResolution? fromCode(int code) {
    for (final BridgeResolution value in BridgeResolution.values) {
      if (value.code == code) return value;
    }
    return null;
  }

  /// Looks up a [BridgeResolution] by case-insensitive [wireName], or `null`
  /// if absent/unrecognized.
  static BridgeResolution? fromWireName(String? wireName) {
    if (wireName == null) return null;
    final String normalized = wireName.trim().toLowerCase();
    for (final BridgeResolution value in BridgeResolution.values) {
      if (value.wireName == normalized) return value;
    }
    return null;
  }
}

/// One outbound RTMP/RTMPS streaming bridge configured on a Waddles community
/// broadcast.
///
/// Outbound stream keys are never stored on [StreamingBridge]; [rtmpUrl] is
/// redacted to `scheme://host[:port]` so secrets in paths/queries never enter
/// model state or logs.
class StreamingBridge {
  const StreamingBridge({
    required this.id,
    required this.platform,
    required this.rtmpUrl,
    this.maxResolution = BridgeResolution.p1080,
    this.videoCodec = 'h264',
    this.enabled = true,
    this.forceCut = false,
  });

  /// UUID (`public_id`) of this streaming bridge.
  final String id;

  /// Target platform preset or [BridgePlatform.custom].
  final BridgePlatform platform;

  /// Redacted server endpoint (`scheme://host[:port]`) without stream key path.
  final String rtmpUrl;

  /// Maximum output resolution cap sent to Waddles.
  final BridgeResolution maxResolution;

  /// Outbound video codec identifier (e.g. `'h264'`).
  final String videoCodec;

  /// Whether this outbound bridge is enabled.
  final bool enabled;

  /// Whether an active bridge cut-over / force-cut is set.
  final bool forceCut;

  /// Redacts [raw] to `scheme://host[:port]`, dropping userinfo, path, query,
  /// and fragment so secrets cannot survive in UI state or logs.
  static String redactRtmpUrl(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final Uri? parsed = Uri.tryParse(trimmed);
    if (parsed == null || parsed.scheme.isEmpty || parsed.host.isEmpty) {
      return '';
    }
    return Uri(
      scheme: parsed.scheme.toLowerCase(),
      host: parsed.host.toLowerCase(),
      port: parsed.hasPort ? parsed.port : null,
    ).toString();
  }

  /// Returns a copy with the specified fields replaced.
  StreamingBridge copyWith({
    String? id,
    BridgePlatform? platform,
    String? rtmpUrl,
    BridgeResolution? maxResolution,
    String? videoCodec,
    bool? enabled,
    bool? forceCut,
  }) => StreamingBridge(
    id: id ?? this.id,
    platform: platform ?? this.platform,
    rtmpUrl: rtmpUrl ?? this.rtmpUrl,
    maxResolution: maxResolution ?? this.maxResolution,
    videoCodec: videoCodec ?? this.videoCodec,
    enabled: enabled ?? this.enabled,
    forceCut: forceCut ?? this.forceCut,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StreamingBridge &&
          other.id == id &&
          other.platform == platform &&
          other.rtmpUrl == rtmpUrl &&
          other.maxResolution == maxResolution &&
          other.videoCodec == videoCodec &&
          other.enabled == enabled &&
          other.forceCut == forceCut);

  @override
  int get hashCode => Object.hash(
    id,
    platform,
    rtmpUrl,
    maxResolution,
    videoCodec,
    enabled,
    forceCut,
  );

  @override
  String toString() =>
      'StreamingBridge(id: $id, platform: ${platform.wireName}, '
      'rtmpUrl: ${redactRtmpUrl(rtmpUrl)}, '
      'maxResolution: ${maxResolution.wireName}, '
      'videoCodec: $videoCodec, enabled: $enabled, forceCut: $forceCut)';
}

/// One Waddles streaming endpoint pulled from `hub_api` v1 for the signed-in
/// user (community broadcast ingest or voice/call room WHIP/WHEP endpoint).
class WaddlesDestination {
  const WaddlesDestination({
    required this.id,
    required this.communityId,
    required this.communityName,
    required this.label,
    required this.protocol,
    required this.url,
    required this.kind,
    required this.streamKeySet,
    this.streamKeyFingerprint,
    this.videoCodec,
    this.audioCodec,
    required this.enabled,
    required this.canManageKey,
    this.configExists = true,
    this.forwardingPlatforms = const <String>[],
    this.forwardingBridges = const <StreamingBridge>[],
  });

  /// Stable client-side identifier for this destination entry.
  final String id;

  /// UUID of the owning Waddles community.
  final String communityId;

  /// Display name of the owning Waddles community.
  final String communityName;

  /// Human-readable label for this endpoint (e.g. community broadcast or room).
  final String label;

  /// Endpoint transport protocol.
  final StreamingProtocol protocol;

  /// Endpoint URL (base ingest URL without stream key, or WHIP/WHEP room URL).
  final String url;

  /// Functional endpoint category.
  final WaddlesEndpointKind kind;

  /// Whether a broadcast stream key is already provisioned on the server.
  final bool streamKeySet;

  /// Masked/fingerprint representation of the server's stream key, if present.
  final String? streamKeyFingerprint;

  /// Configured video codec reported by the server, if any (e.g. `'h264'`).
  final String? videoCodec;

  /// Configured audio codec reported by the server, if any (e.g. `'aac'`).
  final String? audioCodec;

  /// Whether this endpoint is currently enabled on the server.
  final bool enabled;

  /// Whether the signed-in user can create or rotate the stream key for this
  /// endpoint.
  final bool canManageKey;

  /// Whether a Waddles streaming gateway config already exists for this
  /// community (`false` emits a setup placeholder so admins can create one).
  final bool configExists;

  /// Enabled external forwarding platform names configured for this broadcast
  /// (e.g. `['twitch', 'youtube']`), informational only.
  final List<String> forwardingPlatforms;

  /// Full outbound [StreamingBridge] entries configured for this broadcast.
  final List<StreamingBridge> forwardingBridges;

  /// Convenience mirror of [StreamingProtocol.supportedForPublish].
  bool get isSupportedForPublish => protocol.supportedForPublish;

  /// Returns a copy with the specified fields replaced.
  WaddlesDestination copyWith({
    String? id,
    String? communityId,
    String? communityName,
    String? label,
    StreamingProtocol? protocol,
    String? url,
    WaddlesEndpointKind? kind,
    bool? streamKeySet,
    String? streamKeyFingerprint,
    String? videoCodec,
    String? audioCodec,
    bool? enabled,
    bool? canManageKey,
    bool? configExists,
    List<String>? forwardingPlatforms,
    List<StreamingBridge>? forwardingBridges,
  }) => WaddlesDestination(
    id: id ?? this.id,
    communityId: communityId ?? this.communityId,
    communityName: communityName ?? this.communityName,
    label: label ?? this.label,
    protocol: protocol ?? this.protocol,
    url: url ?? this.url,
    kind: kind ?? this.kind,
    streamKeySet: streamKeySet ?? this.streamKeySet,
    streamKeyFingerprint: streamKeyFingerprint ?? this.streamKeyFingerprint,
    videoCodec: videoCodec ?? this.videoCodec,
    audioCodec: audioCodec ?? this.audioCodec,
    enabled: enabled ?? this.enabled,
    canManageKey: canManageKey ?? this.canManageKey,
    configExists: configExists ?? this.configExists,
    forwardingPlatforms: forwardingPlatforms ?? this.forwardingPlatforms,
    forwardingBridges: forwardingBridges ?? this.forwardingBridges,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WaddlesDestination &&
          other.id == id &&
          other.communityId == communityId &&
          other.communityName == communityName &&
          other.label == label &&
          other.protocol == protocol &&
          other.url == url &&
          other.kind == kind &&
          other.streamKeySet == streamKeySet &&
          other.streamKeyFingerprint == streamKeyFingerprint &&
          other.videoCodec == videoCodec &&
          other.audioCodec == audioCodec &&
          other.enabled == enabled &&
          other.canManageKey == canManageKey &&
          other.configExists == configExists &&
          listEquals(other.forwardingPlatforms, forwardingPlatforms) &&
          listEquals(other.forwardingBridges, forwardingBridges));

  @override
  int get hashCode => Object.hash(
    id,
    communityId,
    communityName,
    label,
    protocol,
    url,
    kind,
    streamKeySet,
    streamKeyFingerprint,
    videoCodec,
    audioCodec,
    enabled,
    canManageKey,
    configExists,
    Object.hashAll(forwardingPlatforms),
    Object.hashAll(forwardingBridges),
  );

  @override
  String toString() =>
      'WaddlesDestination(id: $id, communityId: $communityId, '
      'protocol: ${protocol.wireName}, kind: ${kind.name}, '
      'url: ${GazerLog.maskUrlLastSegment(url)}, enabled: $enabled)';
}

/// Persisted optional Waddles authentication session.
///
/// Stored exclusively in `FlutterSecureStorage` via `WaddlesSessionStore`
/// (never in `SharedPreferences`); [toString] masks [token] so credentials
/// cannot leak through debug prints or exception strings.
class WaddlesSession {
  const WaddlesSession({
    required this.serverUrl,
    required this.token,
    required this.userId,
    required this.displayName,
    this.tenantSlug,
  });

  /// Deserializes a [WaddlesSession] from secure-storage JSON.
  factory WaddlesSession.fromJson(Map<String, dynamic> json) => WaddlesSession(
    serverUrl: json['serverUrl'] as String,
    token: json['token'] as String,
    userId: json['userId'] as String,
    displayName: json['displayName'] as String,
    tenantSlug: json['tenantSlug'] as String?,
  );

  /// Normalized Waddles base server URL (e.g. `'https://waddles.app'`).
  final String serverUrl;

  /// Bearer JWT issued by `POST /api/v1/auth/login`.
  final String token;

  /// Authenticated user's UUID.
  final String userId;

  /// Non-secret user display label (username or displayName, never raw email).
  final String displayName;

  /// Optional tenant slug supplied at login time.
  final String? tenantSlug;

  /// Host component of [serverUrl] for UI headers and sanitized logs.
  String get serverHost {
    final Uri? parsed = Uri.tryParse(serverUrl);
    if (parsed == null || parsed.host.isEmpty) return serverUrl;
    return parsed.hasPort ? '${parsed.host}:${parsed.port}' : parsed.host;
  }

  /// Serializes this session for `FlutterSecureStorage` persistence only.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'serverUrl': serverUrl,
    'token': token,
    'userId': userId,
    'displayName': displayName,
    if (tenantSlug != null) 'tenantSlug': tenantSlug,
  };

  /// Returns a copy with the specified fields replaced.
  WaddlesSession copyWith({
    String? serverUrl,
    String? token,
    String? userId,
    String? displayName,
    String? tenantSlug,
  }) => WaddlesSession(
    serverUrl: serverUrl ?? this.serverUrl,
    token: token ?? this.token,
    userId: userId ?? this.userId,
    displayName: displayName ?? this.displayName,
    tenantSlug: tenantSlug ?? this.tenantSlug,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WaddlesSession &&
          other.serverUrl == serverUrl &&
          other.token == token &&
          other.userId == userId &&
          other.displayName == displayName &&
          other.tenantSlug == tenantSlug);

  @override
  int get hashCode =>
      Object.hash(serverUrl, token, userId, displayName, tenantSlug);

  @override
  String toString() =>
      'WaddlesSession(serverUrl: $serverUrl, userId: $userId, '
      'token: ${GazerLog.maskSecret(token)}, tenantSlug: $tenantSlug)';
}

/// Result of a user-confirmed stream key creation or rotation on Waddles.
class WaddlesKeyMintResult {
  const WaddlesKeyMintResult({
    required this.destination,
    required this.streamKey,
  });

  /// Updated [WaddlesDestination] reflecting the newly provisioned key metadata.
  final WaddlesDestination destination;

  /// Newly minted plaintext stream key (shown once by Waddles; persisted only
  /// via `SecureSettingsRepository` in `FlutterSecureStorage`).
  final String streamKey;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WaddlesKeyMintResult &&
          other.destination == destination &&
          other.streamKey == streamKey);

  @override
  int get hashCode => Object.hash(destination, streamKey);

  @override
  String toString() =>
      'WaddlesKeyMintResult(destination: $destination, '
      'streamKey: ${GazerLog.maskSecret(streamKey)})';
}
