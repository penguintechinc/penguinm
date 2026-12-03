import 'package:flutter/foundation.dart';

import 'json_parsers.dart';

/// Immutable internal helpdesk ticket DTO returned by
/// `/api/v1/helpdesk/tickets`.
@immutable
class HelpdeskTicket {
  /// Creates a [HelpdeskTicket] instance.
  const HelpdeskTicket({
    required this.id,
    this.villageId,
    required this.subject,
    required this.status,
    required this.priority,
    required this.channel,
    this.requesterId,
    this.assigneeId,
    this.teamId,
    this.category,
    this.tags = const <String>[],
    this.slaBreachAt,
    this.firstResponseAt,
    this.resolvedAt,
    this.closedAt,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses a [HelpdeskTicket] from an Elder helpdesk JSON object.
  factory HelpdeskTicket.fromJson(Map<String, Object?> json) {
    return HelpdeskTicket(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      subject: JsonParsers.requireNonEmptyString(json, 'subject'),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      priority: JsonParsers.requireLowerEnum(json, 'priority'),
      channel:
          JsonParsers.optionalString(json, 'channel')?.trim().toLowerCase() ??
          'web',
      requesterId: JsonParsers.optionalInt(
        json,
        'requester_id',
        altKey: 'requesterId',
      ),
      assigneeId: JsonParsers.optionalInt(
        json,
        'assignee_id',
        altKey: 'assigneeId',
      ),
      teamId: JsonParsers.optionalInt(json, 'team_id', altKey: 'hd_team_id'),
      category: JsonParsers.optionalString(json, 'category'),
      tags: JsonParsers.stringList(json['tags'], 'tags'),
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
    );
  }

  /// Numeric identifier of the ticket.
  final int id;

  /// Universal Village ID assigned to this ticket, if present.
  final String? villageId;

  /// Short subject line summarizing the ticket.
  final String subject;

  /// Normalized ticket status (`new`, `open`, `pending`, `on_hold`, `resolved`, `closed`).
  final String status;

  /// Normalized ticket priority (`low`, `medium`, `high`, `urgent`, `critical`).
  final String priority;

  /// Intake channel (`web`, `email`, `api`).
  final String channel;

  /// Identity ID of the requester who filed the ticket, if present.
  final int? requesterId;

  /// Identity ID of the assigned agent, if any.
  final int? assigneeId;

  /// Helpdesk team ID owning this ticket, if assigned.
  final int? teamId;

  /// Optional ticket category.
  final String? category;

  /// Classification tags attached to this ticket.
  final List<String> tags;

  /// Timestamp when the ticket SLA target breaches.
  final DateTime? slaBreachAt;

  /// Timestamp of the first agent response.
  final DateTime? firstResponseAt;

  /// Timestamp when the ticket was resolved.
  final DateTime? resolvedAt;

  /// Timestamp when the ticket was closed.
  final DateTime? closedAt;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last modification timestamp.
  final DateTime? updatedAt;
}

/// Immutable message or internal note inside a [HelpdeskTicket] thread.
@immutable
class HelpdeskMessage {
  /// Creates a [HelpdeskMessage] instance.
  const HelpdeskMessage({
    required this.id,
    required this.ticketId,
    this.senderId,
    required this.messageType,
    this.bodyText,
    this.bodyHtml,
    this.isInternal = false,
    this.emailMessageId,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses a [HelpdeskMessage] from an Elder ticket message JSON object.
  factory HelpdeskMessage.fromJson(Map<String, Object?> json) {
    return HelpdeskMessage(
      id: JsonParsers.requireInt(json, 'id'),
      ticketId: JsonParsers.requireInt(
        json,
        'ticket_id',
        altKey: 'hd_ticket_id',
      ),
      senderId: JsonParsers.optionalInt(
        json,
        'sender_id',
        altKey: 'sender_identity_id',
      ),
      messageType: JsonParsers.requireLowerEnum(
        json,
        'message_type',
        altKey: 'messageType',
      ),
      bodyText: JsonParsers.optionalString(
        json,
        'body_text',
        altKey: 'bodyText',
      ),
      bodyHtml: JsonParsers.optionalString(
        json,
        'body_html',
        altKey: 'bodyHtml',
      ),
      isInternal: JsonParsers.flexibleBool(
        json,
        'is_internal',
        altKey: 'isInternal',
        defaultValue: false,
      ),
      emailMessageId: JsonParsers.optionalString(
        json,
        'email_message_id',
        altKey: 'emailMessageId',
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

  /// Numeric identifier of the message.
  final int id;

  /// Identifier of the parent helpdesk ticket.
  final int ticketId;

  /// Identity ID of the sender.
  final int? senderId;

  /// Message kind (`reply`, `note`, `system`).
  final String messageType;

  /// Plain-text message body.
  final String? bodyText;

  /// Optional sanitized HTML message body.
  final String? bodyHtml;

  /// True when the message is an internal staff-only note.
  final bool isInternal;

  /// Optional RFC-2822 Message-ID header for email-linked messages.
  final String? emailMessageId;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last modification timestamp.
  final DateTime? updatedAt;
}

/// Aggregated metrics returned by `/api/v1/helpdesk/dashboard/stats`.
@immutable
class HelpdeskDashboardStats {
  /// Creates a [HelpdeskDashboardStats] snapshot.
  const HelpdeskDashboardStats({
    required this.totalTickets,
    required this.openTickets,
    required this.resolvedTickets,
    required this.newToday,
    this.byStatus = const <String, int>{},
    this.byPriority = const <String, int>{},
    this.avgResolutionHours,
    required this.slaCompliancePercent,
    this.timestamp,
  });

  /// Parses a [HelpdeskDashboardStats] object from Elder dashboard JSON.
  factory HelpdeskDashboardStats.fromJson(Map<String, Object?> json) {
    return HelpdeskDashboardStats(
      totalTickets: JsonParsers.requireInt(
        json,
        'total_tickets',
        altKey: 'totalTickets',
      ),
      openTickets: JsonParsers.requireInt(
        json,
        'open_tickets',
        altKey: 'openTickets',
      ),
      resolvedTickets: JsonParsers.requireInt(
        json,
        'resolved_tickets',
        altKey: 'resolvedTickets',
      ),
      newToday: JsonParsers.requireInt(json, 'new_today', altKey: 'newToday'),
      byStatus: JsonParsers.intCountMap(
        JsonParsers.lookup(json, 'by_status', altKey: 'byStatus'),
        'by_status',
      ),
      byPriority: JsonParsers.intCountMap(
        JsonParsers.lookup(json, 'by_priority', altKey: 'byPriority'),
        'by_priority',
      ),
      avgResolutionHours: JsonParsers.optionalDouble(
        json,
        'avg_resolution_hours',
        altKey: 'avgResolutionHours',
      ),
      slaCompliancePercent:
          JsonParsers.optionalDouble(
            json,
            'sla_compliance_percent',
            altKey: 'slaCompliancePercent',
          ) ??
          0.0,
      timestamp: JsonParsers.optionalDateTime(json, 'timestamp'),
    );
  }

  /// Total helpdesk tickets in the tenant.
  final int totalTickets;

  /// Count of non-resolved, non-closed tickets (`new`, `open`, `pending`, `on_hold`).
  final int openTickets;

  /// Count of tickets currently in `resolved` status.
  final int resolvedTickets;

  /// Count of tickets created since UTC midnight today.
  final int newToday;

  /// Breakdown of ticket counts keyed by status.
  final Map<String, int> byStatus;

  /// Breakdown of ticket counts keyed by priority.
  final Map<String, int> byPriority;

  /// Mean resolution duration in hours across resolved tickets, if any.
  final double? avgResolutionHours;

  /// Percentage (`0.0`–`100.0`) of SLA-tracked tickets resolved on time.
  final double slaCompliancePercent;

  /// Server UTC timestamp when these stats were computed.
  final DateTime? timestamp;
}
