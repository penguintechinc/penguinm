/// Realistic Elder v4.0.X API JSON fixtures covering every domain in Step 6.
///
/// Mirrors the actual PyDAL/Pydantic/dataclass shapes serialized by Elder's API
/// (RFC-1123 & ISO-8601 timestamps, uppercase search issue enums, `enabled`
/// `1|0|bool`, `config_json`, React Flow `preview`/`content`/`canvas_data`,
/// CodeRun logs, and AI research config/responses with steps & citations).
abstract final class ElderFixtures {
  /// Returns a single open P1 incident item for `GET /api/v1/issues`.
  static Map<String, Object?> issueItem({
    int id = 101,
    String villageId = 'vlg-inc101',
    String title = 'Edge gateway TLS handshake spike in dal2',
    String status = 'in_progress',
    String priority = 'critical',
    String issueType = 'incident',
    bool isIncident = true,
    String createdAt = '2026-11-26T14:20:00Z',
    String updatedAt = 'Thu, 26 Nov 2026 15:45:00 GMT',
  }) {
    return <String, Object?>{
      'id': id,
      'village_id': villageId,
      'title': title,
      'description':
          'Elevated 502 responses observed across dal2 Envoy ingress pods.',
      'status': status,
      'priority': priority,
      'issue_type': issueType,
      'reporter_id': 7,
      'assignee_id': 12,
      'assignee_type': 'identity',
      'resource_type': 'service',
      'resource_id': 42,
      'is_incident': isIncident ? 1 : 0,
      'sla_breach_at': '2026-11-26T18:20:00Z',
      'first_response_at': '2026-11-26T14:26:00Z',
      'resolved_at': null,
      'closed_at': null,
      'created_at': createdAt,
      'updated_at': updatedAt,
      'category': 'networking',
      'channel': 'api',
      'organization_id': 3,
      'metadata': <String, Object?>{'region': 'dal2', 'severity_code': 1},
    };
  }

  /// Paginated `GET /api/v1/issues` fixture with 3 realistic items (incident +
  /// bug + security issue).
  static Map<String, Object?> issuesListPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        issueItem(),
        issueItem(
          id: 102,
          villageId: 'vlg-iss102',
          title: 'Rotate expired staging SPIRE bundle',
          status: 'open',
          priority: 'high',
          issueType: 'security',
          isIncident: false,
          createdAt: '2026-11-25T09:10:00Z',
          updatedAt: '2026-11-26T10:00:00Z',
        ),
        issueItem(
          id: 103,
          villageId: 'vlg-iss103',
          title: 'Fix webhook retry backoff jitter on timeout',
          status: 'resolved',
          priority: 'medium',
          issueType: 'bug',
          isIncident: false,
          createdAt: '2026-11-24T11:00:00Z',
          updatedAt: '2026-11-25T16:30:00Z',
        ),
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// `GET /api/v1/search/issues` response emitting UPPERCASE DB enum names.
  static Map<String, Object?> searchIssuesResponse() {
    return <String, Object?>{
      'issues': <Map<String, Object?>>[
        issueItem(
          id: 201,
          villageId: 'vlg-srch201',
          title: 'Core DNS UDP packet drops on k8s3-worker',
          status: 'OPEN',
          priority: 'CRITICAL',
          issueType: 'INCIDENT',
          isIncident: true,
        ),
        issueItem(
          id: 202,
          villageId: 'vlg-srch202',
          title: 'Patch OpenSSL CVE in ingress base container',
          status: 'IN_PROGRESS',
          priority: 'HIGH',
          issueType: 'SECURITY',
          isIncident: false,
        ),
        issueItem(
          id: 203,
          villageId: 'vlg-srch203',
          title: 'Archive stale sandbox tenant quota alerts',
          status: 'CLOSED',
          priority: 'LOW',
          issueType: 'TASK',
          isIncident: false,
        ),
      ],
      'total_count': 3,
      'limit': 50,
      'offset': 0,
    };
  }

  /// Single issue comment fixture from `GET` / `POST` comments endpoints.
  static Map<String, Object?> issueCommentItem({
    int id = 501,
    int issueId = 101,
    String content = 'Draining unhealthy dal2 node k8s3-worker-2 now.',
    int? authorId = 12,
  }) {
    return <String, Object?>{
      'id': id,
      'issue_id': issueId,
      'author_id': authorId,
      'author_name': 'Alex Rivera',
      'content': content,
      'is_internal': false,
      'created_at': '2026-11-26T15:02:00Z',
      'updated_at': '2026-11-26T15:02:00Z',
    };
  }

  /// `GET /api/v1/issues/{id}/comments` envelope with 3 comments.
  static Map<String, Object?> issueCommentsResponse() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        issueCommentItem(),
        issueCommentItem(
          id: 502,
          content: 'Confirmed TLS ALPN handshake errors cleared after drain.',
          authorId: 19,
        ),
        issueCommentItem(
          id: 503,
          content: 'Post-incident review scheduled for 14:00 UTC.',
          authorId: 7,
        ),
      ],
      'total': 3,
    };
  }

  /// `GET /api/v1/issues/{id}/links` fixture with 3 entity links.
  static Map<String, Object?> issueLinksResponse() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        <String, Object?>{
          'id': 1,
          'entity_id': 401,
          'entity_name': 'envoy-gw-dal2-01',
          'created_at': '2026-11-26T14:21:00Z',
        },
        <String, Object?>{
          'id': 2,
          'entity_id': 402,
          'entity_name': 'k8s3-worker-2',
          'created_at': '2026-11-26T14:22:00Z',
        },
        <String, Object?>{
          'id': 3,
          'entity_id': 403,
          'entity_name': 'cilium-lb-pool-dal2',
          'created_at': '2026-11-26T14:25:00Z',
        },
      ],
      'total': 3,
    };
  }

  /// `GET /api/v1/issues/{id}/resources` fixture with 3 resource attachments.
  static Map<String, Object?> issueResourcesResponse() {
    return <String, Object?>{
      'resources': <Map<String, Object?>>[
        <String, Object?>{
          'id': 11,
          'issue_id': 101,
          'resource_type': 'diagram',
          'resource_id': 88,
          'created_at': '2026-11-26T14:30:00Z',
          'updated_at': '2026-11-26T14:30:00Z',
        },
        <String, Object?>{
          'id': 12,
          'issue_id': 101,
          'resource_type': 'document',
          'resource_id': 19,
          'created_at': '2026-11-26T14:32:00Z',
          'updated_at': '2026-11-26T14:32:00Z',
        },
        <String, Object?>{
          'id': 13,
          'issue_id': 101,
          'resource_type': 'service',
          'resource_id': 42,
          'created_at': '2026-11-26T14:35:00Z',
          'updated_at': '2026-11-26T14:35:00Z',
        },
      ],
    };
  }

  /// Single helpdesk ticket JSON matching `HelpdeskTicket`.
  static Map<String, Object?> helpdeskTicketItem({
    int id = 301,
    String villageId = 'vlg-hd301',
    String subject = 'VPN split-tunnel route fails on Ubuntu 24.04 client',
    String status = 'open',
    String priority = 'high',
    String channel = 'email',
  }) {
    return <String, Object?>{
      'id': id,
      'village_id': villageId,
      'subject': subject,
      'status': status,
      'priority': priority,
      'channel': channel,
      'requester_id': 25,
      'assignee_id': 12,
      'team_id': 4,
      'category': 'access',
      'tags': <String>['vpn', 'linux', 'networking'],
      'sla_breach_at': '2026-11-27T18:00:00Z',
      'first_response_at': '2026-11-26T12:15:00Z',
      'resolved_at': null,
      'closed_at': null,
      'created_at': '2026-11-26T12:00:00Z',
      'updated_at': 'Thu, 26 Nov 2026 12:15:00 GMT',
    };
  }

  /// `GET /api/v1/helpdesk/tickets` nested pagination envelope with 3 tickets.
  static Map<String, Object?> helpdeskTicketsPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        helpdeskTicketItem(),
        helpdeskTicketItem(
          id: 302,
          villageId: 'vlg-hd302',
          subject: 'Grant prod read-only scope for SOC contractor',
          status: 'pending',
          priority: 'medium',
          channel: 'web',
        ),
        helpdeskTicketItem(
          id: 303,
          villageId: 'vlg-hd303',
          subject: 'Hardware YubiKey PIN locked on macOS workstation',
          status: 'resolved',
          priority: 'urgent',
          channel: 'slack',
        ),
      ],
      'pagination': <String, Object?>{
        'page': 1,
        'per_page': 50,
        'total': 3,
        'pages': 1,
      },
    };
  }

  /// Single helpdesk thread message JSON matching `HelpdeskMessage`.
  static Map<String, Object?> helpdeskMessageItem({
    int id = 901,
    int ticketId = 301,
    int senderId = 12,
    String messageType = 'reply',
    bool isInternal = false,
  }) {
    return <String, Object?>{
      'id': id,
      'ticket_id': ticketId,
      'sender_id': senderId,
      'message_type': messageType,
      'body_text': 'Please share `ip route get 10.42.0.10` output.',
      'body_html':
          '<p>Please share <code>ip route get 10.42.0.10</code> output.</p>',
      'is_internal': isInternal,
      'created_at': '2026-11-26T12:15:00Z',
    };
  }

  /// `GET /api/v1/helpdesk/tickets/{id}/messages` envelope with 3 messages.
  static Map<String, Object?> helpdeskMessagesPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        helpdeskMessageItem(id: 901, senderId: 25, messageType: 'initial'),
        helpdeskMessageItem(id: 902, senderId: 12, messageType: 'reply'),
        helpdeskMessageItem(
          id: 903,
          senderId: 12,
          messageType: 'note',
          isInternal: true,
        ),
      ],
      'pagination': <String, Object?>{
        'page': 1,
        'per_page': 50,
        'total': 3,
        'pages': 1,
      },
    };
  }

  /// `GET /api/v1/helpdesk/dashboard/stats` response.
  static Map<String, Object?> helpdeskStats() {
    return <String, Object?>{
      'total_tickets': 148,
      'open_tickets': 19,
      'resolved_tickets': 129,
      'new_today': 6,
      'by_status': <String, int>{
        'open': 12,
        'pending': 7,
        'resolved': 41,
        'closed': 88,
      },
      'by_priority': <String, int>{
        'urgent': 2,
        'high': 15,
        'medium': 79,
        'low': 52,
      },
      'avg_resolution_hours': 3.4,
      'sla_compliance_percent': 97.2,
    };
  }

  /// Single on-call rotation item.
  static Map<String, Object?> rotationItem({
    int id = 11,
    String villageId = 'vlg-rot11',
    String name = 'Platform SRE Primary',
    int organizationId = 3,
    int? serviceId = 42,
  }) {
    return <String, Object?>{
      'id': id,
      'tenant_id': 1,
      'village_id': villageId,
      'name': name,
      'description':
          '24x7 primary paging rotation for cluster ingress & storage.',
      'scope_type': serviceId == null ? 'organization' : 'service',
      'organization_id': organizationId,
      'service_id': serviceId,
      'schedule_type': 'weekly',
      'rotation_length_days': 7,
      'rotation_start_date': '2026-01-15T10:00:00Z',
      'handoff_timezone': 'America/Chicago',
      'shift_split': false,
      'is_active': true,
      'created_at': '2026-01-15T10:00:00Z',
      'updated_at': '2026-11-26T08:00:00Z',
    };
  }

  /// `GET /api/v1/on-call/rotations` response with 3 rotations.
  static Map<String, Object?> rotationsPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        rotationItem(),
        rotationItem(
          id: 12,
          villageId: 'vlg-rot12',
          name: 'Security Incident Response',
          serviceId: null,
        ),
        rotationItem(
          id: 13,
          villageId: 'vlg-rot13',
          name: 'Database & Galera Duty',
          serviceId: 44,
        ),
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// Active shift snapshot matching `CurrentOnCall`.
  static Map<String, Object?> currentOnCallItem({
    int shiftId = 801,
    int identityId = 12,
    String identityName = 'Alex Rivera',
    String identityEmail = 'alex@penguintech.io',
    bool isOverride = false,
  }) {
    return <String, Object?>{
      'shift_id': shiftId,
      'identity_id': identityId,
      'identity_name': identityName,
      'identity_email': identityEmail,
      'shift_start': '2026-11-23T15:00:00Z',
      'shift_end': '2026-11-30T15:00:00Z',
      'is_override': isOverride,
    };
  }

  /// Single rotation participant item.
  static Map<String, Object?> participantItem({
    int id = 1,
    int rotationId = 11,
    int identityId = 12,
    String identityName = 'Alex Rivera',
    int orderIndex = 0,
  }) {
    return <String, Object?>{
      'id': id,
      'rotation_id': rotationId,
      'identity_id': identityId,
      'identity_name': identityName,
      'identity_email': 'alex@penguintech.io',
      'order_index': orderIndex,
      'is_active': true,
      'notification_email': 'alex@penguintech.io',
      'notification_phone': '+15550101234',
      'notification_slack': '@arivera',
    };
  }

  /// `GET /api/v1/on-call/rotations/{id}` detail payload.
  static Map<String, Object?> rotationDetail() {
    return <String, Object?>{
      'rotation': rotationItem(),
      'participants': <Map<String, Object?>>[
        participantItem(),
        participantItem(
          id: 2,
          identityId: 19,
          identityName: 'Jordan Chen',
          orderIndex: 1,
        ),
        participantItem(
          id: 3,
          identityId: 24,
          identityName: 'Sam Patel',
          orderIndex: 2,
        ),
      ],
      'current_oncall': currentOnCallItem(),
    };
  }

  /// Single on-call override record.
  static Map<String, Object?> overrideItem({int id = 71, int rotationId = 11}) {
    return <String, Object?>{
      'id': id,
      'rotation_id': rotationId,
      'original_identity_id': 12,
      'original_identity_name': 'Alex Rivera',
      'override_identity_id': 19,
      'override_identity_name': 'Jordan Chen',
      'start_datetime': '2026-11-28T00:00:00Z',
      'end_datetime': '2026-11-29T00:00:00Z',
      'reason': 'Swapping weekend shift for KubeCon travel',
      'created_at': '2026-11-26T10:00:00Z',
    };
  }

  /// `GET /api/v1/on-call/rotations/{id}/overrides` response with 3 items.
  static Map<String, Object?> overridesPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        overrideItem(id: 71),
        overrideItem(id: 72),
        overrideItem(id: 73),
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// `GET /api/v1/on-call/rotations/{id}/escalations` response with 3 tiers.
  static Map<String, Object?> escalationsPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        <String, Object?>{
          'id': 31,
          'rotation_id': 11,
          'level': 1,
          'escalation_type': 'rotation_participant',
          'escalation_delay_minutes': 10,
          'notification_channels': <String>['slack', 'sms'],
          'created_at': '2026-10-01T00:00:00Z',
        },
        <String, Object?>{
          'id': 32,
          'rotation_id': 11,
          'level': 2,
          'escalation_type': 'identity',
          'identity_id': 7,
          'identity_name': 'Engineering Duty Lead',
          'escalation_delay_minutes': 20,
          'notification_channels': <String>['email', 'slack'],
          'created_at': '2026-10-01T00:00:00Z',
        },
        <String, Object?>{
          'id': 33,
          'rotation_id': 11,
          'level': 3,
          'escalation_type': 'group',
          'group_id': 8,
          'group_name': 'dal2-cluster-maintainers',
          'escalation_delay_minutes': 35,
          'notification_channels': <String>['pagerduty', 'email'],
          'created_at': '2026-10-01T00:00:00Z',
        },
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// `GET /api/v1/on-call/rotations/{id}/history` shift list with 3 shifts.
  static Map<String, Object?> shiftsHistoryPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        <String, Object?>{
          'id': 799,
          'rotation_id': 11,
          'identity_id': 24,
          'identity_name': 'Sam Patel',
          'shift_start': '2026-11-09T15:00:00Z',
          'shift_end': '2026-11-16T15:00:00Z',
          'is_override': false,
          'status': 'completed',
        },
        <String, Object?>{
          'id': 800,
          'rotation_id': 11,
          'identity_id': 19,
          'identity_name': 'Jordan Chen',
          'shift_start': '2026-11-16T15:00:00Z',
          'shift_end': '2026-11-23T15:00:00Z',
          'is_override': false,
          'status': 'completed',
        },
        <String, Object?>{
          'id': 801,
          'rotation_id': 11,
          'identity_id': 12,
          'identity_name': 'Alex Rivera',
          'shift_start': '2026-11-23T15:00:00Z',
          'shift_end': '2026-11-30T15:00:00Z',
          'is_override': false,
          'status': 'active',
        },
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// `GET /api/v1/on-call/rotations/current/organization/{org_id}` response.
  static Map<String, Object?> currentForOrgResponse({int orgId = 3}) {
    return <String, Object?>{
      'organization_id': orgId,
      'rotations': <Map<String, Object?>>[
        <String, Object?>{
          'rotation_id': 11,
          'rotation_name': 'Platform SRE Primary',
          'current_oncall': currentOnCallItem(),
        },
        <String, Object?>{
          'rotation_id': 12,
          'rotation_name': 'Security Incident Response',
          'current_oncall': currentOnCallItem(
            shiftId: 802,
            identityId: 19,
            identityName: 'Jordan Chen',
            identityEmail: 'jordan@penguintech.io',
            isOverride: true,
          ),
        },
        <String, Object?>{
          'rotation_id': 13,
          'rotation_name': 'Database & Galera Duty',
          'current_oncall': null,
        },
      ],
    };
  }

  /// `GET /api/v1/on-call/rotations/current/service/{service_id}` response.
  static Map<String, Object?> currentForServiceResponse({int serviceId = 42}) {
    return <String, Object?>{
      'service_id': serviceId,
      'rotations': <Map<String, Object?>>[
        <String, Object?>{
          'rotation_id': 11,
          'rotation_name': 'Platform SRE Primary',
          'current_oncall': currentOnCallItem(),
        },
      ],
    };
  }

  /// `GET /api/v1/webhooks/alert-configurations` w/ `enabled` as `1|0|bool`.
  static Map<String, Object?> alertConfigurationsResponse() {
    return <String, Object?>{
      'alert_configurations': <Map<String, Object?>>[
        <String, Object?>{
          'id': 1,
          'name': 'Slack #prod-alerts',
          'destination_type': 'slack',
          'enabled': 1,
          'organization_id': 3,
          'severity_threshold': 'HIGH',
          'config': <String, Object?>{'channel': '#prod-alerts'},
          'created_at': '2026-10-01T00:00:00Z',
        },
        <String, Object?>{
          'id': 2,
          'name': 'PagerDuty Critical Escalations',
          'destination_type': 'pagerduty',
          'enabled': 0,
          'organization_id': 3,
          'severity_threshold': 'CRITICAL',
          'config': <String, Object?>{'service_key': 'masked'},
          'created_at': '2026-10-02T00:00:00Z',
        },
        <String, Object?>{
          'id': 3,
          'name': 'Discord NOC Operations',
          'destination_type': 'discord',
          'enabled': true,
          'organization_id': 3,
          'severity_threshold': 'MEDIUM',
          'config': <String, Object?>{'guild_id': '9981'},
          'created_at': '2026-10-03T00:00:00Z',
        },
      ],
      'count': 3,
    };
  }

  /// `GET /api/v1/webhooks/notification-rules` w/ `config_json` & `enabled`.
  static Map<String, Object?> notificationRulesResponse() {
    return <String, Object?>{
      'rules': <Map<String, Object?>>[
        <String, Object?>{
          'id': 201,
          'name': 'Page primary on-call on P1 breach',
          'organization_id': 3,
          'channel': 'slack',
          'events': <String>['issue.sla_breached', 'incident.created'],
          'enabled': 1,
          'config_json': <String, Object?>{
            'target': '#oncall-dal2',
            'mention_group': '@sre-oncall',
          },
          'created_at': '2026-11-01T12:00:00Z',
        },
        <String, Object?>{
          'id': 202,
          'name': 'Email security officer on critical CVE',
          'organization_id': 3,
          'channel': 'email',
          'events': <String>['vulnerability.critical'],
          'enabled': false,
          'config_json': <String, Object?>{
            'recipients': <String>['security@penguintech.io'],
          },
          'created_at': '2026-11-02T12:00:00Z',
        },
        <String, Object?>{
          'id': 203,
          'name': 'Matrix room notice on deploy failure',
          'organization_id': 3,
          'channel': 'webhook',
          'events': <String>['flow.failed'],
          'enabled': 1,
          'config_json': <String, Object?>{
            'url': 'https://hooks.penguintech.io/matrix/ops',
          },
          'created_at': '2026-11-03T12:00:00Z',
        },
      ],
      'count': 3,
    };
  }

  /// `GET /api/v1/streams/my-approvals` fixture with 3 paused executions.
  static Map<String, Object?> streamApprovalsResponse() {
    return <String, Object?>{
      'pending_approvals': <Map<String, Object?>>[
        <String, Object?>{
          'execution_id': 'exec-stream-9901',
          'playbook_id': 14,
          'playbook_name': 'Quarantine Compromised Workload',
          'requested_by': 'alex@penguintech.io',
          'requested_at': '2026-11-26T16:00:00Z',
          'paused_at': '2026-11-26T16:00:12Z',
        },
        <String, Object?>{
          'execution_id': 'exec-stream-9902',
          'playbook_id': 15,
          'playbook_name': 'Drain Node & Cordon Pool',
          'requested_by': 'jordan@penguintech.io',
          'requested_at': '2026-11-26T16:15:00Z',
          'paused_at': '2026-11-26T16:15:05Z',
        },
        <String, Object?>{
          'execution_id': 'exec-stream-9903',
          'playbook_id': 16,
          'playbook_name': 'Rotate OIDC Machine Signing Key',
          'requested_by': 'automation-bot',
          'requested_at': '2026-11-26T16:30:00Z',
          'paused_at': '2026-11-26T16:30:01Z',
        },
      ],
      'count': 3,
    };
  }

  /// Single flow promotion item JSON.
  static Map<String, Object?> flowPromotionItem({
    int id = 51,
    String promotionId = 'prom-51-gamma',
    String status = 'pending',
  }) {
    return <String, Object?>{
      'id': id,
      'promotion_id': promotionId,
      'flow_id': 9,
      'source_stage_id': 2,
      'target_stage_id': 3,
      'status': status,
      'source_commit': 'a94f2c1b0e4471d0e8f1a11c3f6a77e12d849a10',
      'created_at': '2026-11-26T15:40:00Z',
    };
  }

  /// `GET /api/v1/flows/promotions` `data`-keyed fixture with 3 promotions.
  static Map<String, Object?> flowPromotionsPage() {
    return <String, Object?>{
      'data': <Map<String, Object?>>[
        flowPromotionItem(),
        flowPromotionItem(
          id: 52,
          promotionId: 'prom-52-prod',
          status: 'pending',
        ),
        flowPromotionItem(
          id: 53,
          promotionId: 'prom-53-beta',
          status: 'approved',
        ),
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// Single group membership access request JSON.
  static Map<String, Object?> groupAccessRequestItem({
    int id = 61,
    String status = 'pending',
  }) {
    return <String, Object?>{
      'id': id,
      'village_id': 'vlg-gar$id',
      'group_id': 8,
      'group_name': 'dal2-cluster-maintainers',
      'requester_id': 34,
      'requester_name': 'Taylor Morgan',
      'requester_email': 'taylor@penguintech.io',
      'status': status,
      'reason': 'Investigating Cilium policy drop metrics on dal2alpha.',
      'expires_at': '2026-11-28T16:00:00Z',
      'created_at': '2026-11-26T15:50:00Z',
    };
  }

  /// `GET /api/v1/group-membership/requests/pending` fixture with 3 requests.
  static Map<String, Object?> pendingAccessRequestsResponse() {
    return <String, Object?>{
      'requests': <Map<String, Object?>>[
        groupAccessRequestItem(),
        groupAccessRequestItem(id: 62),
        groupAccessRequestItem(id: 63),
      ],
      'total': 3,
      'limit': 50,
      'offset': 0,
    };
  }

  /// Infrastructure entity JSON (supports both list `tags` and K8s dict `tags`).
  static Map<String, Object?> entityItem({
    int id = 401,
    String villageId = 'vlg-ent401',
    String name = 'envoy-gw-dal2-01',
    String typeKey = 'entity_type',
    Object? tags = const <String>['ingress', 'dal2', 'tier-0'],
  }) {
    return <String, Object?>{
      'id': id,
      'village_id': villageId,
      'organization_id': 3,
      'parent_id': null,
      'name': name,
      typeKey: 'compute',
      'sub_type': 'k8s_deployment',
      'external_id': 'deployment/envoy-gateway/envoy-gw-dal2-01',
      'cloud_provider': 'onprem',
      'region': 'dal2',
      'status': 'active',
      'is_managed': true,
      'tags': tags,
      'metadata': <String, Object?>{'replicas': 3},
      'last_seen_at': '2026-11-26T16:00:00Z',
      'created_at': '2026-09-01T10:00:00Z',
      'updated_at': '2026-11-26T16:00:00Z',
    };
  }

  /// `GET /api/v1/entities` paginated fixture with 3 entities.
  static Map<String, Object?> entitiesPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        entityItem(),
        entityItem(
          id: 402,
          villageId: 'vlg-ent402',
          name: 'k8s3-worker-2',
          tags: <String, String>{
            'kubernetes.io/hostname': 'k8s3-worker-2',
            'node-role': 'worker',
          },
        ),
        entityItem(
          id: 403,
          villageId: 'vlg-ent403',
          name: 'postgres-elder-primary',
          typeKey: 'type',
          tags: const <String>['database', 'galera'],
        ),
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// Organization summary JSON for search responses.
  static Map<String, Object?> organizationItem({
    int id = 3,
    String name = 'Core Infrastructure',
  }) {
    return <String, Object?>{
      'id': id,
      'village_id': 'vlg-org$id',
      'tenant_id': 1,
      'parent_id': null,
      'name': name,
      'slug': 'core-infrastructure',
      'display_name': name,
      'description': 'Primary production platform engineering org unit.',
      'organization_type': 'department',
      'cloud_provider': 'onprem',
      'region': 'dal2',
      'is_active': true,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-11-20T00:00:00Z',
    };
  }

  /// `GET /api/v1/search` universal search response with UPPERCASE issue enums
  /// alongside entity `type` column dicts.
  static Map<String, Object?> universalSearchResponse({String query = 'dal2'}) {
    return <String, Object?>{
      'entities': <Map<String, Object?>>[
        entityItem(typeKey: 'type'),
        entityItem(id: 402, name: 'k8s3-worker-2', typeKey: 'type'),
      ],
      'entities_count': 2,
      'organizations': <Map<String, Object?>>[organizationItem()],
      'organizations_count': 1,
      'issues': <Map<String, Object?>>[
        issueItem(
          id: 201,
          status: 'OPEN',
          priority: 'CRITICAL',
          issueType: 'INCIDENT',
        ),
      ],
      'issues_count': 1,
      'total_count': 4,
      'query': query,
      'resource_types': <String>['entity', 'organization', 'issue'],
    };
  }

  /// `GET /api/v1/search/suggest` fixture with 3 suggestions.
  static Map<String, Object?> searchSuggestResponse() {
    return <String, Object?>{
      'suggestions': <Map<String, Object?>>[
        <String, Object?>{
          'text': 'envoy-gw-dal2-01',
          'type': 'entity',
          'category': 'name',
        },
        <String, Object?>{
          'text': 'Edge gateway TLS handshake spike in dal2',
          'type': 'issue',
          'category': 'title',
        },
        <String, Object?>{
          'text': 'Core Infrastructure',
          'type': 'organization',
          'category': 'name',
        },
      ],
      'count': 3,
    };
  }

  /// `GET /api/v1/id/{village_id}` resolution for numeric resource ID.
  static Map<String, Object?> villageIdResolutionIssue() {
    return <String, Object?>{
      'village_id': 'vlg-inc101',
      'resource_type': 'issue',
      'resource_id': 101,
      'title': 'Edge gateway TLS handshake spike in dal2',
      'module': 'issues',
      'redirect_url': '/issues/101',
      'short_link': '/id/vlg-inc101',
    };
  }

  /// `GET /api/v1/id/{village_id}` resolution for string slug resource ID.
  static Map<String, Object?> villageIdResolutionDocument() {
    return <String, Object?>{
      'village_id': 'vlg-doc19',
      'resource_type': 'document',
      'resource_id': 'dal2-envoy-runbook',
      'title': 'dal2 Envoy Ingress Recovery Runbook',
      'module': 'documents',
      'redirect_url': '/documents/dal2-envoy-runbook',
      'short_link': '/id/vlg-doc19',
    };
  }

  /// Single Elder service JSON.
  static Map<String, Object?> serviceItem({
    int id = 42,
    String name = 'envoy-edge-proxy',
  }) {
    return <String, Object?>{
      'id': id,
      'village_id': 'vlg-svc$id',
      'tenant_id': 1,
      'organization_id': 3,
      'identity_id': 12,
      'name': name,
      'type': 'gateway',
      'sub_type': 'rust_grpc',
      'external_id': 'svc/envoy-edge-proxy',
      'namespace': 'ingress',
      'cluster': 'dal2alpha',
      'endpoint': 'https://envoy.internal.penguintech.cloud:8443',
      'port': 8443,
      'protocol': 'grpc',
      'status': 'active',
      'tags': <String>['prod', 'spiffe-enabled'],
      'metadata': <String, Object?>{'tier': 'tier-0'},
      'last_seen_at': '2026-11-26T16:10:00Z',
      'created_at': '2026-08-10T09:00:00Z',
      'updated_at': '2026-11-26T16:10:00Z',
    };
  }

  /// `GET /api/v1/services` fixture with 3 services.
  static Map<String, Object?> servicesPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        serviceItem(),
        serviceItem(id: 43, name: 'elder-control-api'),
        serviceItem(id: 44, name: 'license-server'),
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// Single SBOM vulnerability JSON (list item with `affected_entities`).
  static Map<String, Object?> vulnerabilityItem({
    int id = 701,
    String cveId = 'CVE-2026-4123',
    String severity = 'CRITICAL',
    bool includeAffectedEntities = true,
  }) {
    return <String, Object?>{
      'id': id,
      'tenant_id': 1,
      'village_id': 'vlg-cve$id',
      'cve_id': cveId,
      'aliases': <String>['GHSA-9x2v-qw1m-7r5p'],
      'severity': severity,
      'cvss_score': 9.8,
      'cvss_vector': 'CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H',
      'title': 'HTTP/2 header frame heap overflow in envoy-rustls',
      'description':
          'Remote unauthenticated heap corruption via malformed HPACK header.',
      'affected_packages': <String>['rustls@0.23.10', 'hyper@1.4.0'],
      'fixed_versions': <String>['rustls@0.23.14'],
      'references': <String>['https://nvd.nist.gov/vuln/detail/$cveId'],
      'source': 'nvd',
      'is_active': true,
      'owner_organization_id': 3,
      'owner_organization_name': 'Core Infrastructure',
      'owner_entity_id': 401,
      'owner_entity_name': 'envoy-gw-dal2-01',
      'remediation_issue_id': 102,
      'remediation_issue': <String, Object?>{
        'id': 102,
        'title': 'Patch OpenSSL & rustls CVE in ingress base container',
        'status': 'OPEN',
        'priority': 'HIGH',
        'village_id': 'vlg-iss102',
      },
      'affected_entities': includeAffectedEntities
          ? <Map<String, Object?>>[
              <String, Object?>{
                'parent_type': 'service',
                'parent_name': 'envoy-edge-proxy',
                'source_file': 'Cargo.lock',
              },
            ]
          : null,
      'published_at': '2026-11-20T00:00:00Z',
      'modified_at': '2026-11-25T00:00:00Z',
      'created_at': '2026-11-20T01:00:00Z',
      'updated_at': '2026-11-25T12:00:00Z',
    };
  }

  /// `GET /api/v1/vulnerabilities` fixture with 3 CVEs.
  static Map<String, Object?> vulnerabilitiesPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        vulnerabilityItem(),
        vulnerabilityItem(id: 702, cveId: 'CVE-2026-3890', severity: 'HIGH'),
        vulnerabilityItem(id: 703, cveId: 'CVE-2026-2911', severity: 'MEDIUM'),
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// `GET /api/v1/vulnerabilities/dashboard` fixture.
  static Map<String, Object?> vulnerabilityDashboard() {
    return <String, Object?>{
      'vulnerabilities_by_severity': <String, int>{
        'CRITICAL': 2,
        'HIGH': 8,
        'MEDIUM': 19,
        'LOW': 34,
      },
      'component_vulnerabilities_by_status': <String, int>{
        'open': 24,
        'in_progress': 11,
        'remediated': 28,
      },
      'total_vulnerabilities': 63,
      'affected_components': 14,
    };
  }

  /// `POST /api/v1/vulnerabilities/{id}/create-issue` response fixture.
  static Map<String, Object?> vulnerabilityCreateIssueResponse() {
    return <String, Object?>{
      'issue': <String, Object?>{
        'id': 118,
        'title': 'Remediate CVE-2026-4123 in envoy-edge-proxy',
        'status': 'OPEN',
        'priority': 'CRITICAL',
        'village_id': 'vlg-iss118',
      },
      'vulnerability': vulnerabilityItem(includeAffectedEntities: false),
    };
  }

  /// Single Elder knowledge document item (`includeBody` toggles detail fields).
  static Map<String, Object?> documentItem({
    int id = 19,
    String slug = 'dal2-envoy-runbook',
    String title = 'dal2 Envoy Ingress Recovery Runbook',
    bool includeBody = false,
  }) {
    return <String, Object?>{
      'id': id,
      'village_id': 'vlg-doc$id',
      'title': title,
      'slug': slug,
      'category': 'runbooks',
      'status': 'published',
      'is_public': false,
      'visibility': 'authenticated',
      'tags': <String>['envoy', 'dal2', 'sre'],
      if (includeBody) ...<String, Object?>{
        'body_html':
            '<h1>Recovery Steps</h1><p>Inspect Cilium gateway pods.</p>',
        'body_text': 'Recovery Steps Inspect Cilium gateway pods.',
        'body_markdown': '# Recovery Steps\n\nInspect Cilium gateway pods.',
      },
      'published_at': '2026-11-10T10:00:00Z',
      'created_at': '2026-11-01T10:00:00Z',
      'updated_at': '2026-11-26T09:00:00Z',
    };
  }

  /// `GET /api/v1/documents` fixture with 3 documents.
  static Map<String, Object?> documentsPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        documentItem(),
        documentItem(
          id: 20,
          slug: 'spire-rotation-guide',
          title: 'SPIRE Trust Bundle Rotation Procedure',
        ),
        documentItem(
          id: 21,
          slug: 'galera-quorum-bootstrap',
          title: 'MariaDB Galera Split-Brain Recovery',
        ),
      ],
      'pagination': <String, Object?>{
        'page': 1,
        'per_page': 20,
        'total': 3,
        'pages': 1,
      },
    };
  }

  /// Single Elder wiki/portal page item.
  static Map<String, Object?> pageItem({
    int id = 31,
    String slug = 'dal2-topology-overview',
    String title = 'dal2 Cluster Topology Overview',
    bool includeBody = false,
  }) {
    return <String, Object?>{
      'id': id,
      'village_id': 'vlg-pg$id',
      'title': title,
      'slug': slug,
      'status': 'published',
      'visibility': 'authenticated',
      'is_public': false,
      'author_id': 7,
      if (includeBody)
        'body_html': '<p>Active regions: dal2alpha, k8s3-worker pool.</p>',
      'published_at': '2026-11-05T14:00:00Z',
      'created_at': '2026-11-01T14:00:00Z',
      'updated_at': '2026-11-26T08:30:00Z',
    };
  }

  /// `GET /api/v1/pages` fixture with 3 pages.
  static Map<String, Object?> pagesPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        pageItem(),
        pageItem(
          id: 32,
          slug: 'oncall-escalation-policy',
          title: 'On-Call Escalation Matrix',
        ),
        pageItem(
          id: 33,
          slug: 'security-incident-checklist',
          title: 'Security Incident Triage Checklist',
        ),
      ],
      'pagination': <String, Object?>{
        'page': 1,
        'per_page': 20,
        'total': 3,
        'pages': 1,
      },
    };
  }

  /// `GET /api/v1/diagrams` fixture with `preview: {shapes, connectors}` items.
  static Map<String, Object?> diagramsPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        <String, Object?>{
          'id': 88,
          'village_id': 'vlg-dgm88',
          'title': 'dal2 Ingress & SPIFFE Service Mesh',
          'description':
              'Zero-trust mTLS topology across edge Envoy and API pods.',
          'status': 'active',
          'is_public': false,
          'is_template': false,
          'tags': <String>['architecture', 'networking'],
          'thumbnail_url': null,
          'owner_identity_id': 7,
          'preview': <String, Object?>{
            'shapes': <Map<String, Object?>>[
              <String, Object?>{
                'id': 'edge',
                'x': 20,
                'y': 40,
                'width': 140,
                'height': 60,
                'shape_type': 'rounded',
                'label': 'Envoy Gateway',
                'color': '#1e40af',
              },
              <String, Object?>{
                'id': 'api',
                'x': 240,
                'y': 40,
                'width': 140,
                'height': 60,
                'shape_type': 'rectangle',
                'label': 'Elder API',
                'color': '#0f766e',
              },
            ],
            'connectors': <Map<String, Object?>>[
              <String, Object?>{
                'id': 'edge->api',
                'source': 'edge',
                'target': 'api',
                'connector_type': 'arrow',
              },
            ],
          },
          'created_at': '2026-10-12T10:00:00Z',
          'updated_at': '2026-11-26T11:00:00Z',
        },
        <String, Object?>{
          'id': 89,
          'village_id': 'vlg-dgm89',
          'title': 'Galera Multi-Master Replication',
          'description': '3-node MariaDB synchronous replication ring.',
          'status': 'active',
          'is_public': false,
          'is_template': true,
          'tags': <String>['database'],
          'preview': <String, Object?>{
            'shapes': <Map<String, Object?>>[
              <String, Object?>{'id': 'db1', 'x': 10, 'y': 10, 'label': 'DB 1'},
              <String, Object?>{
                'id': 'db2',
                'x': 180,
                'y': 10,
                'label': 'DB 2',
              },
            ],
            'connectors': <Map<String, Object?>>[],
          },
          'created_at': '2026-10-15T10:00:00Z',
          'updated_at': '2026-11-22T10:00:00Z',
        },
        <String, Object?>{
          'id': 90,
          'village_id': 'vlg-dgm90',
          'title': 'Disaster Recovery Failover Sequence',
          'description': 'Regional DNS and read-replica promotion diagram.',
          'status': 'draft',
          'is_public': false,
          'is_template': false,
          'tags': <String>['dr'],
          'preview': null,
          'created_at': '2026-11-01T10:00:00Z',
          'updated_at': '2026-11-24T10:00:00Z',
        },
      ],
      'pagination': <String, Object?>{
        'page': 1,
        'per_page': 20,
        'total': 3,
        'pages': 1,
      },
    };
  }

  /// `GET /api/v1/diagrams/{id}` fixture with React Flow `content: {nodes, edges}`.
  static Map<String, Object?> diagramDetail({int id = 88}) {
    return <String, Object?>{
      'id': id,
      'village_id': 'vlg-dgm$id',
      'title': 'dal2 Ingress & SPIFFE Service Mesh',
      'description': 'Zero-trust mTLS topology across edge Envoy and API pods.',
      'status': 'active',
      'is_public': false,
      'is_template': false,
      'tags': <String>['architecture', 'networking'],
      'thumbnail_url': null,
      'owner_identity_id': 7,
      'content': <String, Object?>{
        'nodes': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'node-envoy',
            'type': 'rounded',
            'position': <String, Object?>{'x': 40, 'y': 80},
            'width': 160,
            'height': 64,
            'data': <String, Object?>{'label': 'Envoy Gateway'},
          },
          <String, Object?>{
            'id': 'node-elder',
            'type': 'rectangle',
            'position': <String, Object?>{'x': 280, 'y': 80},
            'width': 160,
            'height': 64,
            'data': <String, Object?>{'label': 'Elder API'},
          },
        ],
        'edges': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'e1',
            'source': 'node-envoy',
            'target': 'node-elder',
            'type': 'arrow',
          },
        ],
      },
      'created_at': '2026-10-12T10:00:00Z',
      'updated_at': '2026-11-26T11:00:00Z',
    };
  }

  /// Single CI/CD flow summary item.
  static Map<String, Object?> flowSummaryItem({
    int id = 9,
    String flowId = 'flow-elder-release',
    String name = 'Elder Release Pipeline',
  }) {
    return <String, Object?>{
      'id': id,
      'flow_id': flowId,
      'village_id': 'vlg-flw$id',
      'name': name,
      'description': 'Multi-stage promotion from alpha to gamma and prod.',
      'repository_url': 'https://github.com/penguintechinc/elder',
      'repository_provider': 'github',
      'repository_name': 'penguintechinc/elder',
      'default_branch': 'release/v4.0.X',
      'gitops_enabled': true,
      'status': 'active',
      'is_enabled': true,
      'tags': <String>['release', 'gitops'],
      'created_at': '2026-06-01T00:00:00Z',
      'updated_at': '2026-11-26T14:00:00Z',
    };
  }

  /// `GET /api/v1/flows` fixture with 3 flows (`data` envelope).
  static Map<String, Object?> flowsPage() {
    return <String, Object?>{
      'data': <Map<String, Object?>>[
        flowSummaryItem(),
        flowSummaryItem(
          id: 10,
          flowId: 'flow-license-server',
          name: 'License Server Delivery',
        ),
        flowSummaryItem(
          id: 11,
          flowId: 'flow-penguinm-mobile',
          name: 'PenguinM Android Pipeline',
        ),
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// `GET /api/v1/flows/{id}` detail fixture with deliberately out-of-order
  /// `stages` to exercise [FlowStageNode.listFromJson] sorting.
  static Map<String, Object?> flowDetail({int id = 9}) {
    return <String, Object?>{
      ...flowSummaryItem(id: id),
      'stages': <Map<String, Object?>>[
        <String, Object?>{
          'id': 3,
          'stage_id': 'stage-prod',
          'flow_id': id,
          'stage_order': 3,
          'branch_name': 'main',
          'display_name': 'Production',
          'is_production': true,
          'auto_promote': false,
          'require_approval': true,
          'is_enabled': true,
        },
        <String, Object?>{
          'id': 1,
          'stage_id': 'stage-alpha',
          'flow_id': id,
          'stage_order': 1,
          'branch_name': 'release/v4.0.X',
          'display_name': 'dal2 Alpha',
          'is_production': false,
          'auto_promote': true,
          'require_approval': false,
          'is_enabled': true,
        },
        <String, Object?>{
          'id': 2,
          'stage_id': 'stage-gamma',
          'flow_id': id,
          'stage_order': 2,
          'branch_name': 'gamma',
          'display_name': 'Gamma Staging',
          'is_production': false,
          'auto_promote': false,
          'require_approval': true,
          'is_enabled': true,
        },
      ],
      'stage_count': 3,
    };
  }

  /// Single stream playbook summary JSON.
  static Map<String, Object?> streamSummaryItem({
    int id = 14,
    String name = 'Quarantine Compromised Workload',
  }) {
    return <String, Object?>{
      'id': id,
      'village_id': 'vlg-stm$id',
      'name': name,
      'description': 'Applies Cilium isolation policy and snapshots pod logs.',
      'owner_identity_id': 7,
      'created_by_identity_id': 7,
      'trigger_type': 'webhook',
      'is_public': false,
      'is_template': false,
      'is_enabled': true,
      'status': 'active',
      'tags': <String>['soar', 'tetragon'],
      'execution_count': 24,
      'success_count': 22,
      'failure_count': 2,
      'last_execution_at': '2026-11-26T16:00:00Z',
      'created_at': '2026-09-10T09:00:00Z',
      'updated_at': '2026-11-26T16:00:00Z',
    };
  }

  /// `GET /api/v1/streams` fixture (`data` + `total_pages` envelope).
  static Map<String, Object?> streamsPage() {
    return <String, Object?>{
      'data': <Map<String, Object?>>[
        streamSummaryItem(),
        streamSummaryItem(id: 15, name: 'Drain Node & Cordon Pool'),
        streamSummaryItem(id: 16, name: 'Rotate OIDC Machine Signing Key'),
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'total_pages': 1,
    };
  }

  /// `GET /api/v1/streams/{id}` detail fixture with `canvas_data` & `editor_lock`.
  static Map<String, Object?> streamDetail({int id = 14}) {
    return <String, Object?>{
      ...streamSummaryItem(id: id),
      'version': 7,
      'canvas_data': <String, Object?>{
        'nodes': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'trigger',
            'type': 'rounded',
            'position': <String, Object?>{'x': 20, 'y': 20},
            'data': <String, Object?>{'label': 'Tetragon Alert'},
          },
          <String, Object?>{
            'id': 'approve',
            'type': 'diamond',
            'position': <String, Object?>{'x': 220, 'y': 20},
            'data': <String, Object?>{'label': 'Human Approval'},
          },
        ],
        'edges': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'edge-1',
            'source': 'trigger',
            'target': 'approve',
          },
        ],
      },
      'editor_lock': <String, Object?>{
        'playbook_id': id,
        'locked_by_identity_id': 12,
        'locked_by_name': 'Alex Rivera',
        'locked_at': '2026-11-26T15:55:00Z',
        'expires_at': '2026-11-26T16:25:00Z',
        'is_holder': true,
      },
    };
  }

  /// `GET /api/v1/streams/executions` fixture with 3 execution records.
  static Map<String, Object?> streamExecutionsPage() {
    return <String, Object?>{
      'data': <Map<String, Object?>>[
        <String, Object?>{
          'id': 401,
          'execution_id': 'exec-stream-9901',
          'playbook_id': 14,
          'stream_id': 14,
          'stream_name': 'Quarantine Compromised Workload',
          'status': 'paused',
          'trigger_type': 'webhook',
          'input_data': <String, Object?>{'pod': 'worker-7f8d'},
          'output_data': null,
          'error_message': null,
          'started_at': '2026-11-26T16:00:00Z',
          'completed_at': null,
          'created_at': '2026-11-26T16:00:00Z',
          'duration_ms': 1240,
        },
        <String, Object?>{
          'id': 400,
          'execution_id': 'exec-stream-9899',
          'playbook_id': 15,
          'stream_id': 15,
          'stream_name': 'Drain Node & Cordon Pool',
          'status': 'completed',
          'trigger_type': 'manual',
          'input_data': <String, Object?>{'node': 'k8s3-worker-2'},
          'output_data': <String, Object?>{'drained': true},
          'started_at': '2026-11-26T14:25:00Z',
          'completed_at': '2026-11-26T14:25:18Z',
          'created_at': '2026-11-26T14:25:00Z',
          'duration_ms': 18200,
        },
        <String, Object?>{
          'id': 399,
          'execution_id': 'exec-stream-9898',
          'playbook_id': 16,
          'stream_id': 16,
          'stream_name': 'Rotate OIDC Machine Signing Key',
          'status': 'failed',
          'trigger_type': 'cron',
          'error_message': 'Vault lease renewal timed out',
          'started_at': '2026-11-26T06:00:00Z',
          'completed_at': '2026-11-26T06:00:31Z',
          'created_at': '2026-11-26T06:00:00Z',
          'duration_ms': 31000,
        },
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// Single CodeRun execution record w/ stdout/stderr logs.
  static Map<String, Object?> runExecutionItem({
    int id = 810,
    String executionId = 'run-exec-a1b2c3',
    int functionId = 5,
    String status = 'succeeded',
    int? exitCode = 0,
  }) {
    return <String, Object?>{
      'id': id,
      'execution_id': executionId,
      'function_id': functionId,
      'function_name': 'prune_expired_tokens',
      'runtime': 'python',
      'status': status,
      'trigger_type': 'manual',
      'triggered_by_identity_id': 12,
      'worker_id': 'dal2-coderun-01',
      'input_data': <String, Object?>{'dry_run': false},
      'output_data': <String, Object?>{'revoked_count': 14},
      'stdout_log':
          'Scanning tenant=1 tokens...\nRevoked 14 expired sessions.\n',
      'stderr_log': '',
      'exit_code': exitCode,
      'error_message': null,
      'started_at': '2026-11-26T15:10:00Z',
      'completed_at': '2026-11-26T15:10:02Z',
      'duration_ms': 1940,
      'created_at': '2026-11-26T15:10:00Z',
    };
  }

  /// Single CodeRun function definition JSON (`includeDetail` adds version/runs).
  static Map<String, Object?> runFunctionItem({
    int id = 5,
    String name = 'prune_expired_tokens',
    bool includeDetail = false,
  }) {
    return <String, Object?>{
      'id': id,
      'tenant_id': 1,
      'village_id': 'vlg-run$id',
      'name': name,
      'description': 'Purges stale OAuth machine refresh tokens.',
      'runtime': 'python',
      'code': 'def handler(ctx):\n    return {"revoked_count": 14}\n',
      'storage_backend': 'database',
      'timeout_seconds': 60,
      'memory_mb': 512,
      'env_vars': <String, Object?>{'LOG_LEVEL': 'INFO'},
      'granted_scopes': <String>['keys:write', 'audit:read'],
      'allowed_egress_domains': <String>['license.penguintech.io'],
      'schedule_cron': '0 */6 * * *',
      'execution_namespace': 'coderun-prod',
      'worker_cluster': 'dal2alpha',
      'is_enabled': true,
      if (includeDetail) ...<String, Object?>{
        'latest_version': 4,
        'recent_executions': <Map<String, Object?>>[runExecutionItem()],
      },
      'created_at': '2026-07-01T10:00:00Z',
      'updated_at': '2026-11-26T15:10:02Z',
    };
  }

  /// `GET /api/v1/runs` fixture with 3 serverless functions.
  static Map<String, Object?> runsPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        runFunctionItem(),
        runFunctionItem(id: 6, name: 'sync_nvd_feeds'),
        runFunctionItem(id: 7, name: 'verify_galera_checksums'),
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// `GET /api/v1/runs/executions` fixture with 3 execution entries.
  static Map<String, Object?> runExecutionsPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        runExecutionItem(),
        runExecutionItem(
          id: 811,
          executionId: 'run-exec-d4e5f6',
          functionId: 6,
          status: 'running',
          exitCode: null,
        ),
        runExecutionItem(
          id: 812,
          executionId: 'run-exec-g7h8i9',
          functionId: 7,
          status: 'failed',
          exitCode: 1,
        ),
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// `POST /api/v1/runs/{id}/invoke` 202 response fixture.
  static Map<String, Object?> runInvokeResponse() {
    return <String, Object?>{
      'execution_id': 'run-exec-new99',
      'execution': runExecutionItem(
        id: 815,
        executionId: 'run-exec-new99',
        status: 'pending',
        exitCode: null,
      ),
    };
  }

  /// AI research config fixture matching `AiResearchConfig` in `penguin_ai`.
  static Map<String, Object?> aiResearchConfig() {
    return <String, Object?>{
      'default_model': 'qwen2.5-coder:32b',
      'available_models': <String>[
        'qwen2.5-coder:32b',
        'llama3.3:70b',
        'deepseek-r1:32b',
      ],
      'mcp_tool_count': 28,
      'enabled_modules': <String>['issues', 'infrastructure', 'sbom', 'oncall'],
      'max_steps': 8,
      'ollama_reachable': true,
      'ollama_error': null,
    };
  }

  /// AI research response fixture matching `AiResearchResponse` w/ tool steps & citations.
  static Map<String, Object?> aiResearchResponse() {
    return <String, Object?>{
      'answer':
          'Service envoy-edge-proxy is currently experiencing incident #101 with 1 open critical CVE (CVE-2026-4123). Alex Rivera is primary on-call.',
      'model': 'qwen2.5-coder:32b',
      'steps': <Map<String, Object?>>[
        <String, Object?>{
          'step': 1,
          'tool': 'search_issues',
          'endpoint': '/api/v1/search/issues',
          'arguments': <String, Object?>{'q': 'envoy', 'status': 'OPEN'},
          'status': 'ok',
          'result_preview': 'Found 1 critical incident (#101).',
        },
        <String, Object?>{
          'step': 2,
          'tool': 'get_service_vulnerabilities',
          'endpoint': '/api/v1/vulnerabilities',
          'arguments': <String, Object?>{'search': 'envoy'},
          'status': 'ok',
          'result_preview': 'CVE-2026-4123 CVSS 9.8 affects rustls@0.23.10.',
        },
        <String, Object?>{
          'step': 3,
          'tool': 'get_current_oncall',
          'endpoint': '/api/v1/on-call/rotations/current/service/42',
          'arguments': <String, Object?>{'service_id': 42},
          'status': 'ok',
          'result_preview': 'Primary responder: Alex Rivera.',
        },
      ],
      'citations': <Map<String, Object?>>[
        <String, Object?>{
          'resource_type': 'issue',
          'id': 101,
          'name': 'Edge gateway TLS handshake spike in dal2',
          'url': '/issues/101',
        },
        <String, Object?>{
          'resource_type': 'vulnerability',
          'id': 701,
          'name': 'CVE-2026-4123',
          'url': '/vulnerabilities/701',
        },
        <String, Object?>{
          'resource_type': 'service',
          'id': 42,
          'name': 'envoy-edge-proxy',
          'url': '/services/42',
        },
      ],
      'tool_count': 28,
      'enabled_modules': <String>['issues', 'sbom', 'oncall'],
    };
  }

  /// `GET /api/v1/ai/resources` fixture with 3 governed AI entries.
  static Map<String, Object?> aiResourcesPage() {
    return <String, Object?>{
      'items': <Map<String, Object?>>[
        <String, Object?>{
          'id': 1,
          'tenant_id': 1,
          'village_id': 'vlg-ai1',
          'organization_id': 3,
          'name': 'WaddleAI Gateway',
          'description': 'Primary internal LLM proxy with PII redaction.',
          'resource_type': 'ai_gateway',
          'provider': 'penguintech',
          'model_name': 'qwen2.5-coder:32b',
          'endpoint_url': 'https://waddleai.internal.penguintech.cloud',
          'status': 'allowed',
          'agreement_level': 'enterprise',
          'plan_info': 'On-prem GPU cluster',
          'budget_monthly': 2500.0,
          'cost_per_10m_tokens': 4.5,
          'seats': 120,
          'is_active': true,
          'tags': <String>['internal', 'tier-1'],
          'created_at': '2026-09-01T00:00:00Z',
          'updated_at': '2026-11-26T12:00:00Z',
        },
        <String, Object?>{
          'id': 2,
          'tenant_id': 1,
          'village_id': 'vlg-ai2',
          'organization_id': 3,
          'name': 'Elder MCP Server',
          'description': 'Read/triage MCP endpoint for SRE copilot.',
          'resource_type': 'mcp_server',
          'provider': 'penguintech',
          'endpoint_url': 'https://elder.penguintech.cloud/mcp',
          'status': 'allowed',
          'agreement_level': 'team',
          'budget_monthly': 500.0,
          'cost_per_10m_tokens': 0.0,
          'seats': 45,
          'is_active': true,
          'tags': <String>['mcp'],
        },
        <String, Object?>{
          'id': 3,
          'tenant_id': 1,
          'village_id': 'vlg-ai3',
          'organization_id': 3,
          'name': 'Public Unvetted Endpoint',
          'description': 'Blocked third-party model without BAA/DPA.',
          'resource_type': 'llm',
          'provider': 'external-vendor',
          'model_name': 'unvetted-chat-v1',
          'status': 'not_allowed',
          'agreement_level': 'user',
          'budget_monthly': 0.0,
          'seats': 0,
          'is_active': false,
          'tags': <String>['blocked'],
        },
      ],
      'total': 3,
      'page': 1,
      'per_page': 50,
      'pages': 1,
    };
  }

  /// Elder 403/401 auth error fixture.
  static Map<String, Object?> elderAuthError() {
    return <String, Object?>{
      'error': 'Insufficient scope',
      'message': "Missing required scope: 'issues:write'",
    };
  }

  /// Elder 422 / validation details list error fixture.
  static Map<String, Object?> elderValidationDetailsError() {
    return <String, Object?>{
      'error': 'Validation failed',
      'details': <Map<String, Object?>>[
        <String, Object?>{
          'field': 'end_datetime',
          'message': 'end_datetime must be strictly after start_datetime',
        },
        <String, Object?>{
          'field': 'override_identity_id',
          'message': 'Target identity is not active in tenant',
        },
      ],
    };
  }
}
