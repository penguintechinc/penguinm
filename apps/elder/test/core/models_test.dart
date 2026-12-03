import 'package:elder/core/models/json_parsers.dart';
import 'package:elder/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_ai/penguin_ai.dart';
import 'package:penguin_api/penguin_api.dart';

import '../fixtures/elder_fixtures.dart';

void main() {
  group('issue_models', () {
    test('parses GET /api/v1/issues list with ISO-8601 and RFC-1123 dates', () {
      final page = PagedResult<ElderIssue>.fromJson(
        ElderFixtures.issuesListPage(),
        ElderIssue.fromJson,
      );

      expect(page.items, hasLength(3));
      final first = page.items.first;
      expect(first.id, 101);
      expect(first.villageId, 'vlg-inc101');
      expect(first.status, 'in_progress');
      expect(first.priority, 'critical');
      expect(first.issueType, 'incident');
      expect(first.isIncident, isTrue);
      expect(first.createdAt, DateTime.utc(2026, 11, 26, 14, 20));
      expect(first.updatedAt, DateTime.utc(2026, 11, 26, 15, 45));
      expect(first.metadata?['region'], 'dal2');
    });

    test(
      'normalizes UPPERCASE enums returned by GET /api/v1/search/issues',
      () {
        final rawIssues =
            ElderFixtures.searchIssuesResponse()['issues']! as List<Object?>;
        final parsed = rawIssues
            .map((e) => ElderIssue.fromJson(e! as Map<String, Object?>))
            .toList();

        expect(parsed[0].status, 'open');
        expect(parsed[0].priority, 'critical');
        expect(parsed[0].issueType, 'incident');
        expect(parsed[1].status, 'in_progress');
        expect(parsed[1].priority, 'high');
        expect(parsed[1].issueType, 'security');
        expect(parsed[2].status, 'closed');
        expect(parsed[2].priority, 'low');
        expect(parsed[2].issueType, 'task');
      },
    );

    test('parses comments, entity links, and resource links', () {
      final comments =
          (ElderFixtures.issueCommentsResponse()['items']! as List<Object?>)
              .map(
                (e) => ElderIssueComment.fromJson(e! as Map<String, Object?>),
              )
              .toList();
      final links =
          (ElderFixtures.issueLinksResponse()['items']! as List<Object?>)
              .map((e) => ElderIssueLink.fromJson(e! as Map<String, Object?>))
              .toList();
      final resources =
          (ElderFixtures.issueResourcesResponse()['resources']!
                  as List<Object?>)
              .map(
                (e) =>
                    ElderIssueResourceLink.fromJson(e! as Map<String, Object?>),
              )
              .toList();

      expect(comments, hasLength(3));
      expect(comments.first.authorId, 12);
      expect(links.first.entityName, 'envoy-gw-dal2-01');
      expect(resources.first.resourceType, 'diagram');
      expect(resources.first.resourceId, 88);
    });

    test('rejects invalid or missing issue fields loudly', () {
      expect(
        () => ElderIssue.fromJson(<String, Object?>{
          'id': 'bad',
          'title': 'Broken',
          'status': 'open',
          'priority': 'high',
          'issue_type': 'bug',
        }),
        throwsFormatException,
      );
      expect(
        () => ElderIssue.fromJson(<String, Object?>{
          'id': 1,
          'title': '   ',
          'status': 'open',
          'priority': 'high',
          'issue_type': 'bug',
        }),
        throwsFormatException,
      );
    });
  });

  group('helpdesk_models', () {
    test(
      'parses HelpdeskTicket, HelpdeskMessage, and HelpdeskDashboardStats',
      () {
        final ticketPage = PagedResult<HelpdeskTicket>.fromJson(
          ElderFixtures.helpdeskTicketsPage(),
          HelpdeskTicket.fromJson,
        );
        expect(ticketPage.items, hasLength(3));
        expect(ticketPage.items.first.villageId, 'vlg-hd301');
        expect(
          ticketPage.items.first.updatedAt,
          DateTime.utc(2026, 11, 26, 12, 15),
        );
        expect(ticketPage.items.first.tags, <String>[
          'vpn',
          'linux',
          'networking',
        ]);

        final msgPage = PagedResult<HelpdeskMessage>.fromJson(
          ElderFixtures.helpdeskMessagesPage(),
          HelpdeskMessage.fromJson,
        );
        expect(msgPage.items, hasLength(3));
        expect(msgPage.items[2].isInternal, isTrue);

        final stats = HelpdeskDashboardStats.fromJson(
          ElderFixtures.helpdeskStats(),
        );
        expect(stats.totalTickets, 148);
        expect(stats.openTickets, 19);
        expect(stats.byStatus['resolved'], 41);
        expect(stats.byPriority['urgent'], 2);
        expect(stats.avgResolutionHours, 3.4);
        expect(stats.slaCompliancePercent, 97.2);
      },
    );
  });

  group('oncall_models', () {
    test(
      'parses rotation detail, current org rotations, overrides, shifts, escalations',
      () {
        final detail = OnCallRotationDetail.fromJson(
          ElderFixtures.rotationDetail(),
        );
        expect(detail.rotation.name, 'Platform SRE Primary');
        expect(detail.participants, hasLength(3));
        expect(detail.currentOncall?.identityName, 'Alex Rivera');

        final orgRotations =
            (ElderFixtures.currentForOrgResponse()['rotations']!
                    as List<Object?>)
                .map(
                  (e) =>
                      OrgRotationCurrent.fromJson(e! as Map<String, Object?>),
                )
                .toList();
        expect(orgRotations[1].currentOncall?.isOverride, isTrue);
        expect(orgRotations[2].currentOncall, isNull);

        final overrides = PagedResult<OnCallOverride>.fromJson(
          ElderFixtures.overridesPage(),
          OnCallOverride.fromJson,
        );
        expect(overrides.items.first.overrideIdentityName, 'Jordan Chen');

        final escalations = PagedResult<OnCallEscalation>.fromJson(
          ElderFixtures.escalationsPage(),
          OnCallEscalation.fromJson,
        );
        expect(escalations.items[1].escalationType, 'identity');
        expect(escalations.items[2].escalationDelayMinutes, 35);

        final shifts = PagedResult<OnCallShift>.fromJson(
          ElderFixtures.shiftsHistoryPage(),
          OnCallShift.fromJson,
        );
        expect(shifts.items, hasLength(3));
        expect(shifts.items.last.identityName, 'Alex Rivera');
      },
    );

    test(
      'AlertConfiguration parses int 0|1 and bool enabled + NotificationRule reads config_json',
      () {
        final configs =
            (ElderFixtures.alertConfigurationsResponse()['alert_configurations']!
                    as List<Object?>)
                .map(
                  (e) =>
                      AlertConfiguration.fromJson(e! as Map<String, Object?>),
                )
                .toList();
        expect(configs[0].enabled, isTrue);
        expect(configs[1].enabled, isFalse);
        expect(configs[2].enabled, isTrue);

        final rules =
            (ElderFixtures.notificationRulesResponse()['rules']!
                    as List<Object?>)
                .map(
                  (e) => NotificationRule.fromJson(e! as Map<String, Object?>),
                )
                .toList();
        expect(rules[0].configJson['target'], '#oncall-dal2');
        expect(rules[0].events, <String>[
          'issue.sla_breached',
          'incident.created',
        ]);
        expect(rules[1].enabled, isFalse);
        expect(rules[2].enabled, isTrue);
      },
    );
  });

  group('approval_models', () {
    test('parses stream approvals, flow promotions, and access requests', () {
      final streamApprovals =
          (ElderFixtures.streamApprovalsResponse()['pending_approvals']!
                  as List<Object?>)
              .map(
                (e) => StreamApprovalItem.fromJson(e! as Map<String, Object?>),
              )
              .toList();
      expect(streamApprovals, hasLength(3));
      expect(streamApprovals.first.executionId, 'exec-stream-9901');

      final promotions = PagedResult<FlowPromotionItem>.fromJson(
        ElderFixtures.flowPromotionsPage(),
        FlowPromotionItem.fromJson,
      );
      expect(promotions.items.first.id, 51);
      expect(promotions.items.first.promotionId, 'prom-51-gamma');
      expect(promotions.items.first.sourceCommit, startsWith('a94f2c1b'));

      final requests =
          (ElderFixtures.pendingAccessRequestsResponse()['requests']!
                  as List<Object?>)
              .map(
                (e) =>
                    GroupAccessRequestItem.fromJson(e! as Map<String, Object?>),
              )
              .toList();
      expect(requests, hasLength(3));
      expect(requests.first.groupName, 'dal2-cluster-maintainers');
      expect(requests.first.requesterEmail, 'taylor@penguintech.io');
    });
  });

  group('lookup_models & AI fixtures', () {
    test(
      'parses search bundle, suggestions, and int/String village_id resolutions',
      () {
        final results = ElderSearchResults.fromJson(
          ElderFixtures.universalSearchResponse(),
        );
        expect(results.entities, hasLength(2));
        expect(results.organizations, hasLength(1));
        expect(results.issues.single.status, 'open');
        expect(results.issues.single.priority, 'critical');
        expect(results.totalCount, 4);

        final suggestions =
            (ElderFixtures.searchSuggestResponse()['suggestions']!
                    as List<Object?>)
                .map(
                  (e) => ElderSearchSuggestion.fromJson(
                    e! as Map<String, Object?>,
                  ),
                )
                .toList();
        expect(suggestions, hasLength(3));

        final intRes = VillageIdResolution.fromJson(
          ElderFixtures.villageIdResolutionIssue(),
        );
        expect(intRes.resourceId, '101');
        expect(intRes.redirectUrl, '/issues/101');

        final strRes = VillageIdResolution.fromJson(
          ElderFixtures.villageIdResolutionDocument(),
        );
        expect(strRes.resourceId, 'dal2-envoy-runbook');
        expect(strRes.module, 'documents');
      },
    );

    test(
      'parses entities w/ list & dict tags, services, vulns, docs, pages',
      () {
        final entities = PagedResult<ElderEntity>.fromJson(
          ElderFixtures.entitiesPage(),
          ElderEntity.fromJson,
        );
        expect(entities.items[0].tags, <String>['ingress', 'dal2', 'tier-0']);
        expect(
          entities.items[1].tagLabels['kubernetes.io/hostname'],
          'k8s3-worker-2',
        );
        expect(entities.items[2].entityType, 'compute');

        final services = PagedResult<ElderService>.fromJson(
          ElderFixtures.servicesPage(),
          ElderService.fromJson,
        );
        expect(services.items.first.port, 8443);

        final vulns = PagedResult<ElderVulnerability>.fromJson(
          ElderFixtures.vulnerabilitiesPage(),
          ElderVulnerability.fromJson,
        );
        expect(vulns.items.first.severity, 'critical');
        expect(vulns.items.first.affectedEntities, hasLength(1));
        expect(vulns.items.first.remediationIssue?.status, 'open');

        final vulnDetail = ElderVulnerability.fromJson(
          ElderFixtures.vulnerabilityItem(includeAffectedEntities: false),
        );
        expect(vulnDetail.affectedEntities, isNull);

        final dash = VulnerabilityDashboard.fromJson(
          ElderFixtures.vulnerabilityDashboard(),
        );
        expect(dash.totalVulnerabilities, 63);
        expect(dash.affectedComponents, 14);

        final doc = ElderDocument.fromJson(
          ElderFixtures.documentItem(includeBody: true),
        );
        expect(doc.bodyMarkdown, contains('Recovery Steps'));

        final page = ElderPage.fromJson(
          ElderFixtures.pageItem(includeBody: true),
        );
        expect(page.bodyHtml, contains('dal2alpha'));
      },
    );

    test(
      'parses diagrams w/ DiagramPreview, sorted flow stages, streams, runs, AI',
      () {
        final diagrams = PagedResult<ElderDiagramSummary>.fromJson(
          ElderFixtures.diagramsPage(),
          ElderDiagramSummary.fromJson,
        );
        expect(diagrams.items[0].preview?.shapes, hasLength(2));
        expect(diagrams.items[0].preview?.connectors, hasLength(1));
        expect(diagrams.items[2].preview, isNull);

        final dgmDetail = ElderDiagramDetail.fromJson(
          ElderFixtures.diagramDetail(),
        );
        expect(dgmDetail.contentPreview.shapes, hasLength(2));
        expect(dgmDetail.contentPreview.connectors, hasLength(1));

        final flowDetail = ElderFlowDetail.fromJson(ElderFixtures.flowDetail());
        expect(flowDetail.stages.map((s) => s.stageOrder), <int>[1, 2, 3]);
        expect(flowDetail.stages.last.isProduction, isTrue);

        final streamDetail = ElderStreamDetail.fromJson(
          ElderFixtures.streamDetail(),
        );
        expect(streamDetail.canvasPreview?.shapes, hasLength(2));
        expect(streamDetail.editorLock?.isHolder, isTrue);

        final runFn = ElderRunFunction.fromJson(
          ElderFixtures.runFunctionItem(includeDetail: true),
        );
        expect(runFn.latestVersion, 4);
        expect(runFn.recentExecutions.single.stdoutLog, contains('Revoked 14'));

        final aiConfig = AiResearchConfig.fromJson(
          ElderFixtures.aiResearchConfig(),
        );
        expect(aiConfig.ollamaReachable, isTrue);
        expect(aiConfig.mcpToolCount, 28);

        final aiResponse = AiResearchResponse.fromJson(
          ElderFixtures.aiResearchResponse(),
        );
        expect(aiResponse.steps, hasLength(3));
        expect(aiResponse.citations, hasLength(3));
        expect(aiResponse.citations.first.id, '101');

        final aiResources = PagedResult<ElderAiResource>.fromJson(
          ElderFixtures.aiResourcesPage(),
          ElderAiResource.fromJson,
        );
        expect(aiResources.items, hasLength(3));
        expect(aiResources.items.first.budgetMonthly, 2500.0);
        expect(aiResources.items.first.costPer10mTokens, 4.5);
      },
    );

    test(
      'parses map-shaped SBOM packages and fails loud in JsonParsers on invalid types',
      () {
        final mapVuln = ElderVulnerability.fromJson(<String, Object?>{
          ...ElderFixtures.vulnerabilityItem(includeAffectedEntities: false),
          'affected_packages': <Map<String, Object?>>[
            <String, Object?>{'name': 'openssl', 'version': '3.0.14'},
            <String, Object?>{'package': 'zlib'},
          ],
        });
        expect(mapVuln.affectedPackages, <String>['openssl@3.0.14', 'zlib']);

        expect(
          () => JsonParsers.requireMap(<Object?, Object?>{1: 'bad'}, 'payload'),
          throwsFormatException,
        );
        expect(
          JsonParsers.requireMap(<Object?, Object?>{'ok': 1}, 'payload')['ok'],
          1,
        );
        expect(
          () => JsonParsers.requireMap('not-a-map'),
          throwsFormatException,
        );
        expect(
          () => JsonParsers.requireList('bad', 'items'),
          throwsFormatException,
        );
        expect(
          () => JsonParsers.stringList(<Object?>[123], 'tags'),
          throwsFormatException,
        );
        expect(
          () => JsonParsers.optionalInt(<String, Object?>{'n': '1'}, 'n'),
          throwsFormatException,
        );
        expect(
          () => JsonParsers.optionalDouble(<String, Object?>{'n': 'x'}, 'n'),
          throwsFormatException,
        );
        expect(
          () => JsonParsers.requireString(<String, Object?>{'s': 9}, 's'),
          throwsFormatException,
        );
        expect(
          () => JsonParsers.optionalString(<String, Object?>{'s': 9}, 's'),
          throwsFormatException,
        );
        expect(
          () => JsonParsers.requireIdString(false, 'resource_id'),
          throwsFormatException,
        );
        expect(
          () => JsonParsers.flexibleBool(<String, Object?>{}, 'flag'),
          throwsFormatException,
        );
        expect(
          () => JsonParsers.flexibleBool(<String, Object?>{'flag': 2}, 'flag'),
          throwsFormatException,
        );
        expect(
          () => JsonParsers.intCountMap(<String, Object?>{
            'open': 'bad',
          }, 'counts'),
          throwsFormatException,
        );
      },
    );
  });
}
