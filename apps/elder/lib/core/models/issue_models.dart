import 'package:flutter/foundation.dart';

import 'json_parsers.dart';

/// Immutable Elder issue or incident DTO parsed from `/api/v1/issues` or
/// `/api/v1/search/issues`. Normalizes `status`, `priority`, and `issueType`
/// to lowercase because search responses emit uppercase DB enum names.
@immutable
class ElderIssue {
  /// Creates an [ElderIssue] model instance with normalized enum fields.
  const ElderIssue({
    required this.id,
    this.villageId,
    required this.title,
    this.description,
    required this.status,
    required this.priority,
    required this.issueType,
    this.reporterId,
    this.assigneeId,
    this.assigneeType,
    this.resourceType,
    this.resourceId,
    this.isIncident = false,
    this.slaBreachAt,
    this.firstResponseAt,
    this.resolvedAt,
    this.closedAt,
    this.createdAt,
    this.updatedAt,
    this.category,
    this.channel,
    this.organizationId,
    this.metadata,
  });

  /// Decodes an [ElderIssue] from an Elder API JSON map, normalizing
  /// `status`, `priority`, and `issue_type` to lowercase and parsing dates
  /// with `parseFlexibleDateTime`.
  factory ElderIssue.fromJson(Map<String, Object?> json) {
    return ElderIssue(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      title: JsonParsers.requireNonEmptyString(json, 'title'),
      description: JsonParsers.optionalString(json, 'description'),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      priority: JsonParsers.requireLowerEnum(json, 'priority'),
      issueType: JsonParsers.requireLowerEnum(
        json,
        'issue_type',
        altKey: 'issueType',
      ),
      reporterId: JsonParsers.optionalInt(
        json,
        'reporter_id',
        altKey: 'reporterId',
      ),
      assigneeId: JsonParsers.optionalInt(
        json,
        'assignee_id',
        altKey: 'assigneeId',
      ),
      assigneeType: JsonParsers.optionalString(
        json,
        'assignee_type',
        altKey: 'assigneeType',
      ),
      resourceType: JsonParsers.optionalString(
        json,
        'resource_type',
        altKey: 'resourceType',
      ),
      resourceId: JsonParsers.optionalInt(
        json,
        'resource_id',
        altKey: 'resourceId',
      ),
      isIncident: JsonParsers.flexibleBool(
        json,
        'is_incident',
        altKey: 'isIncident',
        defaultValue: false,
      ),
      slaBreachAt: JsonParsers.optionalDateTime(
        json,
        'sla_breach_at',
        altKey: 'slaBreachAt',
      ),
      firstResponseAt: JsonParsers.optionalDateTime(
        json,
        'first_response_at',
        altKey: 'firstResponseAt',
      ),
      resolvedAt: JsonParsers.optionalDateTime(
        json,
        'resolved_at',
        altKey: 'resolvedAt',
      ),
      closedAt: JsonParsers.optionalDateTime(
        json,
        'closed_at',
        altKey: 'closedAt',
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
      category: JsonParsers.optionalString(json, 'category'),
      channel: JsonParsers.optionalString(json, 'channel'),
      organizationId: JsonParsers.optionalInt(
        json,
        'organization_id',
        altKey: 'organizationId',
      ),
      metadata: JsonParsers.optionalMap(json['metadata'], 'metadata'),
    );
  }

  /// Numeric database identifier of the issue.
  final int id;

  /// Universal cross-reference Village ID for this issue, if assigned.
  final String? villageId;

  /// Short summary title of the issue.
  final String title;

  /// Optional Markdown description body.
  final String? description;

  /// Normalized lowercase status (e.g. `open`, `in_progress`, `resolved`, `closed`).
  final String status;

  /// Normalized lowercase priority (e.g. `low`, `medium`, `high`, `urgent`, `critical`).
  final String priority;

  /// Normalized lowercase issue type (e.g. `operations`, `bug`, `security`, `support`).
  final String issueType;

  /// Identity ID of the user who reported this issue, if present.
  final int? reporterId;

  /// Polymorphic assignee ID (identity or org unit depending on [assigneeType]).
  final int? assigneeId;

  /// Disambiguates [assigneeId] as `'identity'` or `'org_unit'`.
  final String? assigneeType;

  /// Resource family the issue attaches to (typically `'organization'` or `'entity'`).
  final String? resourceType;

  /// Numeric identifier of the attached resource.
  final int? resourceId;

  /// Whether this issue is flagged as an operational incident.
  final bool isIncident;

  /// Timestamp when the SLA target breaches if unresolved.
  final DateTime? slaBreachAt;

  /// Timestamp when the first response was recorded.
  final DateTime? firstResponseAt;

  /// Timestamp when the issue moved to resolved.
  final DateTime? resolvedAt;

  /// Timestamp when the issue was closed.
  final DateTime? closedAt;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last modification timestamp.
  final DateTime? updatedAt;

  /// Optional support category or topic.
  final String? category;

  /// Optional intake channel (e.g. `email`, `chat`, `phone`).
  final String? channel;

  /// Optional owning organization ID returned on search or metadata payloads.
  final int? organizationId;

  /// Optional free-form JSON metadata attached to the issue.
  final Map<String, Object?>? metadata;
}

/// Immutable comment posted on an [ElderIssue], returned by
/// `/api/v1/issues/{id}/comments`.
@immutable
class ElderIssueComment {
  /// Creates an [ElderIssueComment] instance.
  const ElderIssueComment({
    required this.id,
    required this.issueId,
    this.authorId,
    required this.content,
    this.villageId,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderIssueComment] from an Elder comment JSON object.
  factory ElderIssueComment.fromJson(Map<String, Object?> json) {
    return ElderIssueComment(
      id: JsonParsers.requireInt(json, 'id'),
      issueId: JsonParsers.requireInt(json, 'issue_id', altKey: 'issueId'),
      authorId: JsonParsers.optionalInt(json, 'author_id', altKey: 'authorId'),
      content: JsonParsers.requireString(json, 'content'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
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

  /// Numeric identifier of the comment.
  final int id;

  /// Identifier of the parent issue.
  final int issueId;

  /// Identity ID of the comment author, or `null` if deleted.
  final int? authorId;

  /// Markdown content of the comment.
  final String content;

  /// Optional Village ID minted for this comment.
  final String? villageId;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last modification timestamp.
  final DateTime? updatedAt;
}

/// Immutable entity-to-issue link returned by `/api/v1/issues/{id}/links`.
@immutable
class ElderIssueLink {
  /// Creates an [ElderIssueLink] associating an issue with an entity.
  const ElderIssueLink({
    required this.id,
    required this.entityId,
    this.entityName,
    this.issueId,
    this.createdAt,
  });

  /// Parses an [ElderIssueLink] from an Elder entity link JSON object.
  factory ElderIssueLink.fromJson(Map<String, Object?> json) {
    return ElderIssueLink(
      id: JsonParsers.requireInt(json, 'id'),
      entityId: JsonParsers.requireInt(json, 'entity_id', altKey: 'entityId'),
      entityName: JsonParsers.optionalString(
        json,
        'entity_name',
        altKey: 'entityName',
      ),
      issueId: JsonParsers.optionalInt(json, 'issue_id', altKey: 'issueId'),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
    );
  }

  /// Numeric identifier of the link record.
  final int id;

  /// Identifier of the linked entity.
  final int entityId;

  /// Display name of the linked entity, if available.
  final String? entityName;

  /// Identifier of the parent issue when included in the payload.
  final int? issueId;

  /// Creation timestamp of the link.
  final DateTime? createdAt;
}

/// Immutable generic resource link returned by `/api/v1/issues/{id}/resources`.
@immutable
class ElderIssueResourceLink {
  /// Creates an [ElderIssueResourceLink] linking an issue to a generic resource.
  const ElderIssueResourceLink({
    required this.id,
    required this.issueId,
    required this.resourceType,
    required this.resourceId,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderIssueResourceLink] from an Elder resource link JSON map.
  factory ElderIssueResourceLink.fromJson(Map<String, Object?> json) {
    return ElderIssueResourceLink(
      id: JsonParsers.requireInt(json, 'id'),
      issueId: JsonParsers.requireInt(json, 'issue_id', altKey: 'issueId'),
      resourceType: JsonParsers.requireNonEmptyString(
        json,
        'resource_type',
        altKey: 'resourceType',
      ),
      resourceId: JsonParsers.requireInt(
        json,
        'resource_id',
        altKey: 'resourceId',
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

  /// Numeric identifier of the resource link.
  final int id;

  /// Identifier of the parent issue.
  final int issueId;

  /// Resource type slug (e.g. `device`, `service`, `vulnerability`).
  final String resourceType;

  /// Numeric identifier of the linked resource.
  final int resourceId;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last modification timestamp.
  final DateTime? updatedAt;
}
