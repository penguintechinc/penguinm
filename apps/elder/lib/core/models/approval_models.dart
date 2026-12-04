import 'package:flutter/foundation.dart';

import 'json_parsers.dart';

/// Paused stream playbook execution awaiting approval from `/api/v1/streams/my-approvals`.
@immutable
class StreamApprovalItem {
  /// Creates a [StreamApprovalItem] instance.
  const StreamApprovalItem({
    required this.executionId,
    required this.playbookId,
    required this.playbookName,
    required this.requestedBy,
    this.requestedAt,
    this.pausedAt,
  });

  /// Parses a [StreamApprovalItem] from an Elder pending stream approval JSON map.
  factory StreamApprovalItem.fromJson(Map<String, Object?> json) {
    return StreamApprovalItem(
      executionId: JsonParsers.requireNonEmptyString(
        json,
        'execution_id',
        altKey: 'executionId',
      ),
      playbookId: JsonParsers.requireInt(
        json,
        'playbook_id',
        altKey: 'playbookId',
      ),
      playbookName: JsonParsers.requireNonEmptyString(
        json,
        'playbook_name',
        altKey: 'playbookName',
      ),
      requestedBy:
          JsonParsers.optionalString(
            json,
            'requested_by',
            altKey: 'requestedBy',
          ) ??
          'Unknown',
      requestedAt: JsonParsers.optionalDateTime(
        json,
        'requested_at',
        altKey: 'requestedAt',
      ),
      pausedAt: JsonParsers.optionalDateTime(
        json,
        'paused_at',
        altKey: 'pausedAt',
      ),
    );
  }

  /// UUID string identifying the paused stream execution.
  final String executionId;

  /// Numeric identifier of the parent stream playbook.
  final int playbookId;

  /// Display name of the parent stream playbook.
  final String playbookName;

  /// Username or trigger source that initiated the execution.
  final String requestedBy;

  /// Timestamp when the execution was requested.
  final DateTime? requestedAt;

  /// Timestamp when the execution paused at the approval gate.
  final DateTime? pausedAt;
}

/// CI/CD release stage promotion request returned by `/api/v1/flows/promotions`.
@immutable
class FlowPromotionItem {
  /// Creates a [FlowPromotionItem] instance.
  const FlowPromotionItem({
    required this.id,
    required this.promotionId,
    required this.flowId,
    required this.sourceStageId,
    required this.targetStageId,
    required this.status,
    this.sourceCommit,
    this.createdAt,
  });

  /// Parses a [FlowPromotionItem] from an Elder promotion JSON map.
  factory FlowPromotionItem.fromJson(Map<String, Object?> json) {
    return FlowPromotionItem(
      id: JsonParsers.requireInt(json, 'id'),
      promotionId: JsonParsers.requireNonEmptyString(
        json,
        'promotion_id',
        altKey: 'promotionId',
      ),
      flowId: JsonParsers.requireInt(json, 'flow_id', altKey: 'flowId'),
      sourceStageId: JsonParsers.requireInt(
        json,
        'source_stage_id',
        altKey: 'sourceStageId',
      ),
      targetStageId: JsonParsers.requireInt(
        json,
        'target_stage_id',
        altKey: 'targetStageId',
      ),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      sourceCommit: JsonParsers.optionalString(
        json,
        'source_commit',
        altKey: 'sourceCommit',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
    );
  }

  /// Numeric database ID used in `/api/v1/flows/promotions/{id}/approve|reject|execute`.
  final int id;

  /// UUID identifier of the promotion record.
  final String promotionId;

  /// Numeric identifier of the owning flow pipeline.
  final int flowId;

  /// Stage ID promoting from.
  final int sourceStageId;

  /// Target approval-gate stage ID promoting into.
  final int targetStageId;

  /// Normalized status (`pending`, `approved`, `rejected`, `merged`).
  final String status;

  /// Optional Git commit SHA being promoted.
  final String? sourceCommit;

  /// Timestamp when the promotion request was created.
  final DateTime? createdAt;
}

/// Group membership access request returned by
/// `/api/v1/group-membership/requests/pending`.
@immutable
class GroupAccessRequestItem {
  /// Creates a [GroupAccessRequestItem] instance.
  const GroupAccessRequestItem({
    required this.id,
    this.villageId,
    required this.groupId,
    this.groupName,
    required this.requesterId,
    this.requesterName,
    this.requesterEmail,
    required this.status,
    this.reason,
    this.expiresAt,
    this.createdAt,
  });

  /// Parses a [GroupAccessRequestItem] from Elder JSON, supporting both nested
  /// `group`/`requester` objects and flat `group_name`/`requester_name` keys.
  factory GroupAccessRequestItem.fromJson(Map<String, Object?> json) {
    final groupMap = JsonParsers.optionalMap(json['group'], 'group');
    final requesterMap = JsonParsers.optionalMap(
      json['requester'],
      'requester',
    );
    final groupName =
        JsonParsers.optionalString(json, 'group_name', altKey: 'groupName') ??
        (groupMap == null
            ? null
            : JsonParsers.optionalString(groupMap, 'name'));
    final requesterName =
        JsonParsers.optionalString(
          json,
          'requester_name',
          altKey: 'requesterName',
        ) ??
        (requesterMap == null
            ? null
            : JsonParsers.optionalString(
                    requesterMap,
                    'display_name',
                    altKey: 'username',
                  ) ??
                  JsonParsers.optionalString(requesterMap, 'name'));
    final requesterEmail =
        JsonParsers.optionalString(
          json,
          'requester_email',
          altKey: 'requesterEmail',
        ) ??
        (requesterMap == null
            ? null
            : JsonParsers.optionalString(requesterMap, 'email'));

    return GroupAccessRequestItem(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      groupId: JsonParsers.requireInt(json, 'group_id', altKey: 'groupId'),
      groupName: groupName,
      requesterId: JsonParsers.requireInt(
        json,
        'requester_id',
        altKey: 'requesterId',
      ),
      requesterName: requesterName,
      requesterEmail: requesterEmail,
      status: JsonParsers.requireLowerEnum(json, 'status'),
      reason: JsonParsers.optionalString(json, 'reason'),
      expiresAt: JsonParsers.optionalDateTime(
        json,
        'expires_at',
        altKey: 'expiresAt',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
    );
  }

  /// Numeric identifier of the access request.
  final int id;

  /// Universal Village ID for this request.
  final String? villageId;

  /// Target identity group identifier.
  final int groupId;

  /// Display name of the target group, if resolved.
  final String? groupName;

  /// Identity ID of the user requesting group access.
  final int requesterId;

  /// Display name of the requester, if resolved.
  final String? requesterName;

  /// Email address of the requester, if resolved.
  final String? requesterEmail;

  /// Normalized status (`pending`, `approved`, `denied`, `cancelled`, `expired`).
  final String status;

  /// Optional business justification entered by the requester.
  final String? reason;

  /// Optional expiration timestamp for time-boxed membership requests.
  final DateTime? expiresAt;

  /// Timestamp when the request was created.
  final DateTime? createdAt;
}
