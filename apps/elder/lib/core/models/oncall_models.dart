import 'package:flutter/foundation.dart';

import 'json_parsers.dart';

/// Immutable on-call rotation configuration returned by `/api/v1/on-call/rotations`.
@immutable
class OnCallRotation {
  /// Creates an [OnCallRotation] configuration model.
  const OnCallRotation({
    required this.id,
    this.tenantId,
    this.villageId,
    required this.name,
    this.description,
    this.isActive = true,
    required this.scopeType,
    this.organizationId,
    this.serviceId,
    required this.scheduleType,
    this.rotationLengthDays,
    this.rotationStartDate,
    this.scheduleCron,
    this.handoffTimezone,
    this.shiftSplit = false,
    this.shiftConfig,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [OnCallRotation] from an Elder on-call rotation JSON object.
  factory OnCallRotation.fromJson(Map<String, Object?> json) {
    return OnCallRotation(
      id: JsonParsers.requireInt(json, 'id'),
      tenantId: JsonParsers.optionalInt(json, 'tenant_id', altKey: 'tenantId'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      name: JsonParsers.requireNonEmptyString(json, 'name'),
      description: JsonParsers.optionalString(json, 'description'),
      isActive: JsonParsers.flexibleBool(
        json,
        'is_active',
        altKey: 'isActive',
        defaultValue: true,
      ),
      scopeType: JsonParsers.requireNonEmptyString(
        json,
        'scope_type',
        altKey: 'scopeType',
      ),
      organizationId: JsonParsers.optionalInt(
        json,
        'organization_id',
        altKey: 'organizationId',
      ),
      serviceId: JsonParsers.optionalInt(
        json,
        'service_id',
        altKey: 'serviceId',
      ),
      scheduleType: JsonParsers.requireNonEmptyString(
        json,
        'schedule_type',
        altKey: 'scheduleType',
      ),
      rotationLengthDays: JsonParsers.optionalInt(
        json,
        'rotation_length_days',
        altKey: 'rotationLengthDays',
      ),
      rotationStartDate: JsonParsers.optionalDateTime(
        json,
        'rotation_start_date',
        altKey: 'rotationStartDate',
      ),
      scheduleCron: JsonParsers.optionalString(
        json,
        'schedule_cron',
        altKey: 'scheduleCron',
      ),
      handoffTimezone: JsonParsers.optionalString(
        json,
        'handoff_timezone',
        altKey: 'handoffTimezone',
      ),
      shiftSplit: JsonParsers.flexibleBool(
        json,
        'shift_split',
        altKey: 'shiftSplit',
        defaultValue: false,
      ),
      shiftConfig: JsonParsers.optionalMap(
        JsonParsers.lookup(json, 'shift_config', altKey: 'shiftConfig'),
        'shift_config',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric identifier of the rotation.
  final int id;

  /// Owning tenant identifier, if included.
  final int? tenantId;

  /// Universal Village ID for this rotation.
  final String? villageId;

  /// Human-readable rotation name.
  final String name;

  /// Optional rotation description.
  final String? description;

  /// Whether the rotation is actively scheduling shifts.
  final bool isActive;

  /// Scope target (`organization` or `service`).
  final String scopeType;

  /// Attached organization ID when [scopeType] is `organization`.
  final int? organizationId;

  /// Attached service ID when [scopeType] is `service`.
  final int? serviceId;

  /// Schedule algorithm (`weekly`, `cron`, `manual`, or `follow_the_sun`).
  final String scheduleType;

  /// Shift length in days for `weekly` rotations.
  final int? rotationLengthDays;

  /// Start date for `weekly` rotations.
  final DateTime? rotationStartDate;

  /// Cron expression for `cron` rotations.
  final String? scheduleCron;

  /// IANA timezone name for handoffs.
  final String? handoffTimezone;

  /// Whether follow-the-sun shifts are split across regions.
  final bool shiftSplit;

  /// Follow-the-sun shift configuration map.
  final Map<String, Object?>? shiftConfig;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last modification timestamp.
  final DateTime? updatedAt;
}

/// Active shift responder returned for a rotation's current on-call slot.
@immutable
class CurrentOnCall {
  /// Creates a [CurrentOnCall] shift responder snapshot.
  const CurrentOnCall({
    this.shiftId,
    required this.identityId,
    required this.identityName,
    this.identityEmail,
    this.shiftStart,
    this.shiftEnd,
    this.isOverride = false,
    this.overrideReason,
  });

  /// Parses a [CurrentOnCall] from Elder's `current_oncall` JSON object.
  factory CurrentOnCall.fromJson(Map<String, Object?> json) {
    return CurrentOnCall(
      shiftId: JsonParsers.optionalInt(json, 'shift_id', altKey: 'shiftId'),
      identityId: JsonParsers.requireInt(
        json,
        'identity_id',
        altKey: 'identityId',
      ),
      identityName: JsonParsers.requireNonEmptyString(
        json,
        'identity_name',
        altKey: 'identityName',
      ),
      identityEmail: JsonParsers.optionalString(
        json,
        'identity_email',
        altKey: 'identityEmail',
      ),
      shiftStart: JsonParsers.optionalDateTime(
        json,
        'shift_start',
        altKey: 'shiftStart',
      ),
      shiftEnd: JsonParsers.optionalDateTime(
        json,
        'shift_end',
        altKey: 'shiftEnd',
      ),
      isOverride: JsonParsers.flexibleBool(
        json,
        'is_override',
        altKey: 'isOverride',
        defaultValue: false,
      ),
      overrideReason: JsonParsers.optionalString(
        json,
        'override_reason',
        altKey: 'overrideReason',
      ),
    );
  }

  /// Active shift database ID, if present.
  final int? shiftId;

  /// Identity ID of the person currently on call.
  final int identityId;

  /// Username or display name of the on-call responder.
  final String identityName;

  /// Email address of the on-call responder, if available.
  final String? identityEmail;

  /// Shift start timestamp.
  final DateTime? shiftStart;

  /// Shift end timestamp.
  final DateTime? shiftEnd;

  /// True when an override covers this active shift.
  final bool isOverride;

  /// Optional reason associated with an active override.
  final String? overrideReason;
}

/// Rotation summary paired with its current on-call responder, returned by
/// `/api/v1/on-call/rotations/current/organization/{id}` and
/// `/api/v1/on-call/rotations/current/service/{id}`.
@immutable
class OrgRotationCurrent {
  /// Creates an [OrgRotationCurrent] entry.
  const OrgRotationCurrent({
    required this.rotationId,
    required this.rotationName,
    this.currentOncall,
  });

  /// Parses an [OrgRotationCurrent] from Elder's `rotations[]` element JSON.
  factory OrgRotationCurrent.fromJson(Map<String, Object?> json) {
    final rawCurrent = JsonParsers.lookup(
      json,
      'current_oncall',
      altKey: 'currentOncall',
    );
    return OrgRotationCurrent(
      rotationId: JsonParsers.requireInt(
        json,
        'rotation_id',
        altKey: 'rotationId',
      ),
      rotationName: JsonParsers.requireNonEmptyString(
        json,
        'rotation_name',
        altKey: 'rotationName',
      ),
      currentOncall: rawCurrent == null
          ? null
          : CurrentOnCall.fromJson(
              JsonParsers.requireMap(rawCurrent, 'current_oncall'),
            ),
    );
  }

  /// Identifier of the on-call rotation.
  final int rotationId;

  /// Display name of the on-call rotation.
  final String rotationName;

  /// Active responder for this rotation, or `null` when nobody is scheduled.
  final CurrentOnCall? currentOncall;
}

/// Participant entry inside an [OnCallRotation], enriched with identity
/// contact channels.
@immutable
class OnCallParticipant {
  /// Creates an [OnCallParticipant] entry.
  const OnCallParticipant({
    required this.id,
    required this.rotationId,
    required this.identityId,
    this.identityName,
    this.identityEmail,
    required this.orderIndex,
    this.isActive = true,
    this.notificationEmail,
    this.notificationPhone,
    this.notificationSlack,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [OnCallParticipant] from Elder's participant JSON object.
  factory OnCallParticipant.fromJson(Map<String, Object?> json) {
    return OnCallParticipant(
      id: JsonParsers.requireInt(json, 'id'),
      rotationId: JsonParsers.requireInt(
        json,
        'rotation_id',
        altKey: 'rotationId',
      ),
      identityId: JsonParsers.requireInt(
        json,
        'identity_id',
        altKey: 'identityId',
      ),
      identityName: JsonParsers.optionalString(
        json,
        'identity_name',
        altKey: 'identityName',
      ),
      identityEmail: JsonParsers.optionalString(
        json,
        'identity_email',
        altKey: 'identityEmail',
      ),
      orderIndex: JsonParsers.requireInt(
        json,
        'order_index',
        altKey: 'orderIndex',
      ),
      isActive: JsonParsers.flexibleBool(
        json,
        'is_active',
        altKey: 'isActive',
        defaultValue: true,
      ),
      notificationEmail: JsonParsers.optionalString(
        json,
        'notification_email',
        altKey: 'notificationEmail',
      ),
      notificationPhone: JsonParsers.optionalString(
        json,
        'notification_phone',
        altKey: 'notificationPhone',
      ),
      notificationSlack: JsonParsers.optionalString(
        json,
        'notification_slack',
        altKey: 'notificationSlack',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric identifier of the participant record.
  final int id;

  /// Parent rotation identifier.
  final int rotationId;

  /// Participant identity identifier.
  final int identityId;

  /// Username of the participating identity.
  final String? identityName;

  /// Email address of the participating identity.
  final String? identityEmail;

  /// Zero-based rotation order index.
  final int orderIndex;

  /// Whether this participant is actively included in shift generation.
  final bool isActive;

  /// Optional override email for on-call notifications.
  final String? notificationEmail;

  /// Optional SMS/voice phone number for on-call notifications.
  final String? notificationPhone;

  /// Optional Slack handle or member ID for on-call notifications.
  final String? notificationSlack;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last modification timestamp.
  final DateTime? updatedAt;
}

/// Composite rotation detail payload returned by
/// `/api/v1/on-call/rotations/{id}`.
@immutable
class OnCallRotationDetail {
  /// Creates an [OnCallRotationDetail] bundle.
  const OnCallRotationDetail({
    required this.rotation,
    this.participants = const <OnCallParticipant>[],
    this.currentOncall,
  });

  /// Parses an [OnCallRotationDetail] from `{rotation, participants, current_oncall}`.
  factory OnCallRotationDetail.fromJson(Map<String, Object?> json) {
    final rotationMap = JsonParsers.requireMap(json['rotation'], 'rotation');
    final rawCurrent = JsonParsers.lookup(
      json,
      'current_oncall',
      altKey: 'currentOncall',
    );
    return OnCallRotationDetail(
      rotation: OnCallRotation.fromJson(rotationMap),
      participants: JsonParsers.objectList<OnCallParticipant>(
        json['participants'],
        'participants',
        OnCallParticipant.fromJson,
      ),
      currentOncall: rawCurrent == null
          ? null
          : CurrentOnCall.fromJson(
              JsonParsers.requireMap(rawCurrent, 'current_oncall'),
            ),
    );
  }

  /// Rotation metadata and schedule definition.
  final OnCallRotation rotation;

  /// Ordered list of participants assigned to [rotation].
  final List<OnCallParticipant> participants;

  /// Currently active responder, or `null` if no shift is active.
  final CurrentOnCall? currentOncall;
}

/// Temporary shift override replacing [originalIdentityId] with
/// [overrideIdentityId] between [startDatetime] and [endDatetime].
@immutable
class OnCallOverride {
  /// Creates an [OnCallOverride] instance.
  const OnCallOverride({
    required this.id,
    required this.rotationId,
    required this.originalIdentityId,
    this.originalIdentityName,
    required this.overrideIdentityId,
    this.overrideIdentityName,
    this.startDatetime,
    this.endDatetime,
    this.reason,
    this.createdAt,
  });

  /// Parses an [OnCallOverride] from an Elder override JSON object.
  factory OnCallOverride.fromJson(Map<String, Object?> json) {
    return OnCallOverride(
      id: JsonParsers.requireInt(json, 'id'),
      rotationId: JsonParsers.requireInt(
        json,
        'rotation_id',
        altKey: 'rotationId',
      ),
      originalIdentityId: JsonParsers.requireInt(
        json,
        'original_identity_id',
        altKey: 'originalIdentityId',
      ),
      originalIdentityName: JsonParsers.optionalString(
        json,
        'original_identity_name',
        altKey: 'originalIdentityName',
      ),
      overrideIdentityId: JsonParsers.requireInt(
        json,
        'override_identity_id',
        altKey: 'overrideIdentityId',
      ),
      overrideIdentityName: JsonParsers.optionalString(
        json,
        'override_identity_name',
        altKey: 'overrideIdentityName',
      ),
      startDatetime: JsonParsers.optionalDateTime(
        json,
        'start_datetime',
        altKey: 'startDatetime',
      ),
      endDatetime: JsonParsers.optionalDateTime(
        json,
        'end_datetime',
        altKey: 'endDatetime',
      ),
      reason: JsonParsers.optionalString(json, 'reason'),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
    );
  }

  /// Numeric identifier of the override.
  final int id;

  /// Parent rotation identifier.
  final int rotationId;

  /// Identity ID of the scheduled person being covered.
  final int originalIdentityId;

  /// Username of the covered identity, if resolved.
  final String? originalIdentityName;

  /// Identity ID of the person covering the shift.
  final int overrideIdentityId;

  /// Username of the replacement identity, if resolved.
  final String? overrideIdentityName;

  /// Override window start timestamp.
  final DateTime? startDatetime;

  /// Override window end timestamp.
  final DateTime? endDatetime;

  /// Optional reason for the override.
  final String? reason;

  /// Creation timestamp.
  final DateTime? createdAt;
}

/// Historical or active shift record returned by
/// `/api/v1/on-call/rotations/{id}/history`.
@immutable
class OnCallShift {
  /// Creates an [OnCallShift] record.
  const OnCallShift({
    required this.id,
    required this.rotationId,
    required this.identityId,
    this.identityName,
    this.shiftStart,
    this.shiftEnd,
    this.isOverride = false,
    this.overrideId,
    this.alertsReceived = 0,
    this.incidentsCreated = 0,
    this.createdAt,
  });

  /// Parses an [OnCallShift] from an Elder shift history JSON object.
  factory OnCallShift.fromJson(Map<String, Object?> json) {
    return OnCallShift(
      id: JsonParsers.requireInt(json, 'id'),
      rotationId: JsonParsers.requireInt(
        json,
        'rotation_id',
        altKey: 'rotationId',
      ),
      identityId: JsonParsers.requireInt(
        json,
        'identity_id',
        altKey: 'identityId',
      ),
      identityName: JsonParsers.optionalString(
        json,
        'identity_name',
        altKey: 'identityName',
      ),
      shiftStart: JsonParsers.optionalDateTime(
        json,
        'shift_start',
        altKey: 'shiftStart',
      ),
      shiftEnd: JsonParsers.optionalDateTime(
        json,
        'shift_end',
        altKey: 'shiftEnd',
      ),
      isOverride: JsonParsers.flexibleBool(
        json,
        'is_override',
        altKey: 'isOverride',
        defaultValue: false,
      ),
      overrideId: JsonParsers.optionalInt(
        json,
        'override_id',
        altKey: 'overrideId',
      ),
      alertsReceived:
          JsonParsers.optionalInt(
            json,
            'alerts_received',
            altKey: 'alertsReceived',
          ) ??
          0,
      incidentsCreated:
          JsonParsers.optionalInt(
            json,
            'incidents_created',
            altKey: 'incidentsCreated',
          ) ??
          0,
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
    );
  }

  /// Numeric identifier of the shift.
  final int id;

  /// Parent rotation identifier.
  final int rotationId;

  /// Responder identity identifier.
  final int identityId;

  /// Username of the responder.
  final String? identityName;

  /// Shift start timestamp.
  final DateTime? shiftStart;

  /// Shift end timestamp.
  final DateTime? shiftEnd;

  /// Whether this shift represents an override.
  final bool isOverride;

  /// Associated override ID when [isOverride] is true.
  final int? overrideId;

  /// Number of alerts routed during this shift.
  final int alertsReceived;

  /// Number of incidents opened during this shift.
  final int incidentsCreated;

  /// Creation timestamp.
  final DateTime? createdAt;
}

/// Escalation policy tier configured on an [OnCallRotation].
@immutable
class OnCallEscalation {
  /// Creates an [OnCallEscalation] tier model.
  const OnCallEscalation({
    required this.id,
    required this.rotationId,
    required this.level,
    required this.escalationType,
    this.identityId,
    this.identityName,
    this.groupId,
    this.groupName,
    required this.escalationDelayMinutes,
    this.notificationChannels = const <String>[],
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [OnCallEscalation] from an Elder escalation policy JSON object.
  factory OnCallEscalation.fromJson(Map<String, Object?> json) {
    return OnCallEscalation(
      id: JsonParsers.requireInt(json, 'id'),
      rotationId: JsonParsers.requireInt(
        json,
        'rotation_id',
        altKey: 'rotationId',
      ),
      level: JsonParsers.requireInt(json, 'level'),
      escalationType: JsonParsers.requireNonEmptyString(
        json,
        'escalation_type',
        altKey: 'escalationType',
      ),
      identityId: JsonParsers.optionalInt(
        json,
        'identity_id',
        altKey: 'identityId',
      ),
      identityName: JsonParsers.optionalString(
        json,
        'identity_name',
        altKey: 'identityName',
      ),
      groupId: JsonParsers.optionalInt(json, 'group_id', altKey: 'groupId'),
      groupName: JsonParsers.optionalString(
        json,
        'group_name',
        altKey: 'groupName',
      ),
      escalationDelayMinutes: JsonParsers.requireInt(
        json,
        'escalation_delay_minutes',
        altKey: 'escalationDelayMinutes',
      ),
      notificationChannels: JsonParsers.stringList(
        JsonParsers.lookup(
          json,
          'notification_channels',
          altKey: 'notificationChannels',
        ),
        'notification_channels',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric identifier of the escalation policy row.
  final int id;

  /// Parent rotation identifier.
  final int rotationId;

  /// One-based escalation tier level.
  final int level;

  /// Escalation target kind (`identity`, `group`, or `rotation_participant`).
  final String escalationType;

  /// Target identity ID when [escalationType] is `identity`.
  final int? identityId;

  /// Username of the target identity, if present.
  final String? identityName;

  /// Target identity group ID when [escalationType] is `group`.
  final int? groupId;

  /// Name of the target group, if present.
  final String? groupName;

  /// Minutes to wait before escalating to this tier.
  final int escalationDelayMinutes;

  /// Delivery channels used for this escalation tier (e.g. `email`, `sms`, `slack`).
  final List<String> notificationChannels;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last modification timestamp.
  final DateTime? updatedAt;
}

/// Alert destination configuration returned by
/// `/api/v1/webhooks/alert-configurations`. Accepts `enabled` as either `int`
/// (`0`|`1`) or `bool`.
@immutable
class AlertConfiguration {
  /// Creates an [AlertConfiguration] instance.
  const AlertConfiguration({
    required this.id,
    this.villageId,
    required this.organizationId,
    required this.destinationType,
    required this.name,
    this.enabled = true,
    this.config = const <String, Object?>{},
    this.severityFilter,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [AlertConfiguration] from Elder alert configuration JSON,
  /// normalizing `enabled` from `int` (`0`|`1`) or `bool`.
  factory AlertConfiguration.fromJson(Map<String, Object?> json) {
    final rawFilter = JsonParsers.lookup(
      json,
      'severity_filter',
      altKey: 'severityFilter',
    );
    return AlertConfiguration(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      organizationId: JsonParsers.requireInt(
        json,
        'organization_id',
        altKey: 'organizationId',
      ),
      destinationType: JsonParsers.requireLowerEnum(
        json,
        'destination_type',
        altKey: 'destinationType',
      ),
      name: JsonParsers.requireNonEmptyString(json, 'name'),
      enabled: JsonParsers.flexibleBool(json, 'enabled', defaultValue: true),
      config:
          JsonParsers.optionalMap(json['config'], 'config') ??
          const <String, Object?>{},
      severityFilter: rawFilter == null
          ? null
          : JsonParsers.stringList(rawFilter, 'severity_filter'),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric identifier of the alert configuration.
  final int id;

  /// Universal Village ID for this configuration.
  final String? villageId;

  /// Owning organization identifier.
  final int organizationId;

  /// Alert destination type (e.g. `slack`, `pagerduty`, `email`, `webhook`).
  final String destinationType;

  /// Human-readable alert configuration name.
  final String name;

  /// Whether this alert destination is enabled.
  final bool enabled;

  /// Destination-specific JSON settings.
  final Map<String, Object?> config;

  /// Optional list of alert severities allowed to trigger this destination.
  final List<String>? severityFilter;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last modification timestamp.
  final DateTime? updatedAt;
}

/// Notification routing rule returned by `/api/v1/webhooks/notification-rules`.
/// Reads `config_json` in responses (with fallback to `config`).
@immutable
class NotificationRule {
  /// Creates a [NotificationRule] instance.
  const NotificationRule({
    required this.id,
    this.villageId,
    required this.organizationId,
    required this.name,
    this.channel,
    this.events = const <String>[],
    this.configJson = const <String, Object?>{},
    this.enabled = true,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses a [NotificationRule] from Elder's response JSON, reading
  /// `config_json` (falling back to `config` if absent).
  factory NotificationRule.fromJson(Map<String, Object?> json) {
    final rawConfig = JsonParsers.lookup(json, 'config_json', altKey: 'config');
    return NotificationRule(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      organizationId: JsonParsers.requireInt(
        json,
        'organization_id',
        altKey: 'organizationId',
      ),
      name: JsonParsers.requireNonEmptyString(json, 'name'),
      channel: JsonParsers.optionalString(json, 'channel'),
      events: JsonParsers.stringList(json['events'], 'events'),
      configJson:
          JsonParsers.optionalMap(rawConfig, 'config_json') ??
          const <String, Object?>{},
      enabled: JsonParsers.flexibleBool(json, 'enabled', defaultValue: true),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric identifier of the notification rule.
  final int id;

  /// Universal Village ID for this rule.
  final String? villageId;

  /// Owning organization identifier.
  final int organizationId;

  /// Rule display name.
  final String name;

  /// Delivery channel (`email`, `slack`, `teams`, or `pagerduty`).
  final String? channel;

  /// Event types subscribed by this rule (e.g. `issue.created`).
  final List<String> events;

  /// Channel configuration parsed from Elder's `config_json` response field.
  final Map<String, Object?> configJson;

  /// Whether this notification rule is active.
  final bool enabled;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last modification timestamp.
  final DateTime? updatedAt;
}
