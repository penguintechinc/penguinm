import 'package:elder/features/ai/citation_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_ai/penguin_ai.dart';

void main() {
  group('routeForAiCitation', () {
    test('routes issue citations to ticket detail or tickets list', () {
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'issue',
            id: '101',
            name: 'Edge gateway TLS handshake spike',
            url: '/issues/101',
          ),
        ),
        '/tickets/101',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'issue',
            id: 'vlg-inc101',
            name: 'Non-numeric issue',
          ),
        ),
        '/tickets',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'issue',
            id: '-5',
            name: 'Signed integer rejected',
          ),
        ),
        '/tickets',
      );
    });

    test('routes helpdesk_ticket citations to helpdesk detail or fallback', () {
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'helpdesk_ticket',
            id: '301',
            name: 'VPN split-tunnel route fails',
          ),
        ),
        '/tickets/helpdesk/301',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'helpdesk_ticket',
            id: 'hd-alpha',
            name: 'Non-numeric ticket',
          ),
        ),
        '/tickets',
      );
    });

    test(
      'routes oncall_rotation citations to rotation detail or oncall hub',
      () {
        expect(
          routeForAiCitation(
            const AiCitation(
              resourceType: 'oncall_rotation',
              id: '11',
              name: 'Platform SRE Primary',
            ),
          ),
          '/oncall/rotations/11',
        );
        expect(
          routeForAiCitation(
            const AiCitation(
              resourceType: 'oncall_rotation',
              id: 'rot-primary',
              name: 'Named rotation',
            ),
          ),
          '/oncall',
        );
      },
    );

    test('routes direct lookup detail resource types', () {
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'entity',
            id: '401',
            name: 'envoy-gw-dal2-01',
          ),
        ),
        '/lookup/entity/401',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'service',
            id: '42',
            name: 'envoy-edge-proxy',
          ),
        ),
        '/lookup/service/42',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'vulnerability',
            id: '701',
            name: 'CVE-2026-4123',
          ),
        ),
        '/lookup/vuln/701',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'diagram',
            id: '88',
            name: 'dal2 Ingress Mesh',
          ),
        ),
        '/lookup/diagram/88',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'flow',
            id: '9',
            name: 'Elder Release Pipeline',
          ),
        ),
        '/lookup/flow/9',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'stream',
            id: '14',
            name: 'Quarantine Compromised Workload',
          ),
        ),
        '/lookup/stream/14',
      );
    });

    test('extracts document slug from url and falls back to citation id', () {
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'document',
            id: '19',
            name: 'dal2 Envoy Ingress Recovery Runbook',
            url: '/documents/dal2-envoy-runbook',
          ),
        ),
        '/lookup/doc/dal2-envoy-runbook',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'document',
            id: '19',
            name: 'SPIRE Rotation',
            url:
                'https://elder.penguintech.cloud/documents/spire-rotation?tab=raw#top',
          ),
        ),
        '/lookup/doc/spire-rotation',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'document',
            id: '19',
            name: 'Encoded Runbook',
            url: '/documents/dal2%20runbook',
          ),
        ),
        '/lookup/doc/dal2%20runbook',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'document',
            id: '19',
            name: 'Trailing slash only',
            url: '/documents/',
          ),
        ),
        '/lookup/doc/19',
      );
      expect(
        routeForAiCitation(
          const AiCitation(resourceType: 'document', id: '19', name: 'No url'),
        ),
        '/lookup/doc/19',
      );
    });

    test('extracts page slug from url and falls back to citation id', () {
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'page',
            id: '31',
            name: 'dal2 Cluster Topology Overview',
            url: '/pages/dal2-topology-overview',
          ),
        ),
        '/lookup/page/dal2-topology-overview',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'page',
            id: '31',
            name: 'On-Call Matrix',
            url: 'https://elder.penguintech.cloud/pages/oncall-matrix?v=2#t1',
          ),
        ),
        '/lookup/page/oncall-matrix',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'page',
            id: '31',
            name: 'Fallback Page',
            url: '/wiki/31',
          ),
        ),
        '/lookup/page/31',
      );
    });

    test('routes ai_resource, access_review, and webhook citations', () {
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'ai_resource',
            id: '1',
            name: 'WaddleAI Gateway',
          ),
        ),
        '/ai?tab=inventory',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'access_review',
            id: '61',
            name: 'dal2-cluster-maintainers',
          ),
        ),
        '/oncall',
      );
      expect(
        routeForAiCitation(
          const AiCitation(
            resourceType: 'webhook',
            id: '201',
            name: 'Slack #prod-alerts',
          ),
        ),
        '/oncall',
      );
    });

    test(
      'routes all 16 lookup-search resource types with name or id query',
      () {
        const lookupTypes = <String>[
          'data_store',
          'network',
          'organization',
          'project',
          'milestone',
          'sbom_component',
          'software',
          'certificate',
          'secret',
          'kms_key',
          'ipam_prefix',
          'ipam_address',
          'ipam_vlan',
          'discovery_job',
          'sync_config',
          'identity',
        ];

        expect(lookupTypes, hasLength(16));

        for (final type in lookupTypes) {
          final namedRoute = routeForAiCitation(
            AiCitation(resourceType: type, id: '55', name: '$type alpha'),
          );
          expect(
            namedRoute,
            '/lookup?q=$type+alpha',
            reason: 'Expected /lookup?q=... for $type with name',
          );

          final unnamedRoute = routeForAiCitation(
            AiCitation(resourceType: type, id: '55', name: ''),
          );
          expect(
            unnamedRoute,
            '/lookup?q=55',
            reason: 'Expected /lookup?q=<id> fallback for $type',
          );
        }
      },
    );

    test(
      'normalizes resourceType casing/whitespace and returns null for unknown types',
      () {
        expect(
          routeForAiCitation(
            const AiCitation(
              resourceType: '  ISSUE ',
              id: '101',
              name: 'Normalized issue',
            ),
          ),
          '/tickets/101',
        );
        expect(
          routeForAiCitation(
            const AiCitation(
              resourceType: 'Vulnerability',
              id: '701',
              name: 'CVE-2026-4123',
            ),
          ),
          '/lookup/vuln/701',
        );
        expect(
          routeForAiCitation(
            const AiCitation(
              resourceType: 'unknown_widget',
              id: '1',
              name: 'Unmapped',
            ),
          ),
          isNull,
        );
        expect(
          routeForAiCitation(
            const AiCitation(resourceType: '', id: '1', name: 'Empty type'),
          ),
          isNull,
        );
      },
    );

    test('covers every single one of the 30 known Elder resource types', () {
      const allKnownTypes = <String>[
        'issue',
        'helpdesk_ticket',
        'oncall_rotation',
        'entity',
        'service',
        'vulnerability',
        'document',
        'page',
        'diagram',
        'flow',
        'stream',
        'ai_resource',
        'access_review',
        'webhook',
        'data_store',
        'network',
        'organization',
        'project',
        'milestone',
        'sbom_component',
        'software',
        'certificate',
        'secret',
        'kms_key',
        'ipam_prefix',
        'ipam_address',
        'ipam_vlan',
        'discovery_job',
        'sync_config',
        'identity',
      ];

      expect(allKnownTypes.toSet(), hasLength(30));

      for (final type in allKnownTypes) {
        final route = routeForAiCitation(
          AiCitation(resourceType: type, id: '123', name: 'Sample $type'),
        );
        expect(route, isNotNull, reason: 'Missing route mapping for $type');
      }
    });
  });

  group('elderOnCallPresets', () {
    test('exports 4 practical on-call prompt presets', () {
      expect(elderOnCallPresets, hasLength(4));
      expect(
        elderOnCallPresets.map((preset) => preset.label).toList(),
        <String>[
          'Open critical incidents',
          'Who is on call right now?',
          'Unremediated critical vulns',
          'Pending approvals & recent failures',
        ],
      );
      for (final preset in elderOnCallPresets) {
        expect(preset.prompt.trim(), isNotEmpty);
        expect(preset.icon, isNotNull);
      }
    });
  });
}
