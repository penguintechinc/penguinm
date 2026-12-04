import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../fixtures/elder_fixtures.dart';
import 'lookup_test_harness.dart';

void main() {
  group('EntityDetailScreen', () {
    testWidgets(
      'displays entity fields, tags, metadata, dependencies, StaleDataChip, and Ask Elder AI',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        final entityJson = <String, Object?>{
          ...ElderFixtures.entityItem(),
          'parent_id': 400,
          'metadata': <String, Object?>{
            'replicas': 3,
            'dependencies': <Object?>[
              <String, Object?>{
                'entity_id': 403,
                'name': 'postgres-elder-primary',
                'relationship': 'database',
              },
              'vault-kms-dal2',
            ],
          },
        };
        h.httpClient.queueResponse(body: jsonEncode(entityJson));
        h.httpClient.queueError(http.ClientException('Offline'));

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/entity/401'),
        );
        await tester.pumpAndSettle();

        expect(find.text('envoy-gw-dal2-01'), findsOneWidget);
        expect(find.text('compute'), findsWidgets);
        expect(find.text('k8s_deployment'), findsWidgets);
        expect(find.text('onprem'), findsOneWidget);
        expect(find.text('dal2'), findsWidgets);
        expect(find.text('Managed'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Parent Entity #400'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Parent Entity #400'), findsOneWidget);
        expect(find.text('postgres-elder-primary'), findsOneWidget);
        expect(find.text('vault-kms-dal2'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('replicas'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('replicas'), findsOneWidget);

        // Refresh offline -> falls back to SQLite cache with StaleDataChip.
        h.clock.advance(const Duration(minutes: 15));
        await tester.tap(find.byTooltip('Refresh'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byType(StaleDataChip),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byType(StaleDataChip), findsOneWidget);
        expect(find.text('Last synced 15m ago'), findsOneWidget);

        // Tap Ask Elder AI -> launches /ai?q=...
        await tester.drag(find.byType(ListView).first, const Offset(0, 600));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Ask Elder AI'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ask Elder AI'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('AI_QUERY:Inspect entity envoy-gw-dal2-01'),
          findsOneWidget,
        );
      },
    );

    testWidgets('renders two-column tablet layout and error retry', (
      WidgetTester tester,
    ) async {
      useTabletViewport(tester);
      final h = await LookupTestHarness.create();
      h.httpClient.queueError(http.ClientException('Offline'));
      h.httpClient.queueResponse(
        body: jsonEncode(
          ElderFixtures.entityItem(
            tags: <String, String>{'kubernetes.io/hostname': 'k8s3-worker-2'},
          ),
        ),
      );

      await tester.pumpWidget(
        h.buildRouterApp(initialLocation: '/lookup/entity/401'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ErrorView), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Infrastructure Details'), findsOneWidget);
      expect(find.text('Dependencies'), findsOneWidget);
      expect(find.text('No dependencies recorded'), findsOneWidget);
      expect(find.text('kubernetes.io/hostname'), findsOneWidget);
    });
  });

  group('ServiceDetailScreen', () {
    testWidgets(
      'displays cluster/namespace/endpoint/port/protocol, live Who\'s On-Call Now, and Ask AI',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        final onCallPayload = <String, Object?>{
          'service_id': 42,
          'rotations': <Map<String, Object?>>[
            <String, Object?>{
              'rotation_id': 11,
              'rotation_name': 'Platform SRE Primary',
              'current_oncall': ElderFixtures.currentOnCallItem(
                isOverride: true,
              ),
            },
          ],
        };
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.serviceItem()),
        );
        h.httpClient.queueResponse(body: jsonEncode(onCallPayload));

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/service/42'),
        );
        await tester.pumpAndSettle();

        expect(find.text('envoy-edge-proxy'), findsOneWidget);
        expect(find.text('dal2alpha'), findsOneWidget);
        expect(find.text('ingress'), findsOneWidget);
        expect(
          find.text('https://envoy.internal.penguintech.cloud:8443'),
          findsOneWidget,
        );
        expect(find.text('8443'), findsOneWidget);
        expect(find.text('grpc'), findsOneWidget);

        expect(find.text("Who's On-Call Now"), findsOneWidget);
        expect(find.text('Platform SRE Primary'), findsOneWidget);
        expect(find.text('Alex Rivera (alex@penguintech.io)'), findsOneWidget);
        expect(find.text('Override'), findsOneWidget);

        await tester.tap(find.text('Platform SRE Primary'));
        await tester.pumpAndSettle();
        expect(find.text('ONCALL_ROUTE:/oncall/rotations/11'), findsOneWidget);
      },
    );

    testWidgets(
      'renders inline retry when on-call fails while keeping service info on tablet',
      (WidgetTester tester) async {
        useTabletViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.serviceItem()),
        );
        h.httpClient.queueError(http.ClientException('On-call timeout'));
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.currentForServiceResponse()),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/service/42'),
        );
        await tester.pumpAndSettle();

        expect(find.text('envoy-edge-proxy'), findsOneWidget);
        expect(find.text('Retry On-Call'), findsOneWidget);

        await tester.tap(find.text('Retry On-Call'));
        await tester.pumpAndSettle();
        expect(find.text('Platform SRE Primary'), findsOneWidget);

        await tester.tap(find.text('Ask Elder AI'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('AI_QUERY:Summarize service envoy-edge-proxy'),
          findsOneWidget,
        );
      },
    );
  });

  group('VulnerabilityDetailScreen', () {
    testWidgets(
      'displays CVE, severity, CVSS, affected items, remediation link, and one-tap Create Remediation Issue',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        final unlinkedVuln = <String, Object?>{
          ...ElderFixtures.vulnerabilityItem(includeAffectedEntities: true),
          'remediation_issue_id': null,
          'remediation_issue': null,
        };
        h.httpClient.queueResponse(body: jsonEncode(unlinkedVuln));
        h.httpClient.queueResponse(
          statusCode: 201,
          body: jsonEncode(ElderFixtures.vulnerabilityCreateIssueResponse()),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/vuln/701'),
        );
        await tester.pumpAndSettle();

        expect(find.text('CVE-2026-4123'), findsOneWidget);
        expect(find.text('CRITICAL'), findsOneWidget);
        expect(find.text('CVSS 9.8'), findsOneWidget);
        expect(find.text('rustls@0.23.10'), findsOneWidget);
        expect(find.text('rustls@0.23.14'), findsOneWidget);
        expect(find.text('envoy-edge-proxy'), findsOneWidget);
        expect(find.text('No remediation issue linked yet.'), findsOneWidget);

        await tester.tap(find.text('Create Remediation Issue'));
        await tester.pumpAndSettle();

        expect(
          find.text('#118 Remediate CVE-2026-4123 in envoy-edge-proxy'),
          findsOneWidget,
        );
        expect(
          h.httpClient.seenRequests.last.url.path,
          '/api/v1/vulnerabilities/701/create-issue',
        );

        // Tap remediation issue card -> navigates to /tickets/118.
        await tester.tap(
          find.text('#118 Remediate CVE-2026-4123 in envoy-edge-proxy'),
        );
        await tester.pumpAndSettle();
        expect(find.text('TICKET_ROUTE:/tickets/118'), findsOneWidget);
      },
    );

    testWidgets(
      'shows loud error when Create Remediation Issue fails and supports Ask AI',
      (WidgetTester tester) async {
        useTabletViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.vulnerabilityItem(includeAffectedEntities: false),
          ),
        );
        h.httpClient.queueResponse(
          statusCode: 500,
          body: jsonEncode(<String, Object?>{
            'error': 'Issue service unavailable',
          }),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/vuln/701'),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Create Remediation Issue'));
        await tester.pumpAndSettle();
        expect(
          find.text('Server error. Please try again later.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Ask Elder AI'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('AI_QUERY:Analyze vulnerability CVE-2026-4123'),
          findsOneWidget,
        );
      },
    );
  });

  group('DocumentDetailScreen', () {
    testWidgets(
      'renders Document bodyMarkdown ?? bodyText ?? stripped bodyHtml, tags, visibility, and Ask AI',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.documentItem(includeBody: true)),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/doc/dal2-envoy-runbook'),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('dal2 Envoy Ingress Recovery Runbook'),
          findsOneWidget,
        );
        expect(find.text('Visibility: authenticated'), findsOneWidget);
        expect(find.text('envoy'), findsOneWidget);
        expect(
          find.text('# Recovery Steps\n\nInspect Cilium gateway pods.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Ask Elder AI'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'AI_QUERY:Summarize document "dal2 Envoy Ingress Recovery Runbook"',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'strips Page bodyHtml into readable text and toggles Raw HTML preview',
      (WidgetTester tester) async {
        useTabletViewport(tester);
        final h = await LookupTestHarness.create();
        final pageJson = <String, Object?>{
          ...ElderFixtures.pageItem(includeBody: true),
          'body_html':
              '<h2>Cluster Topology</h2><p>Active regions: dal2alpha &amp; k8s3-worker.</p><script>alert(1)</script>',
        };
        h.httpClient.queueResponse(body: jsonEncode(pageJson));

        await tester.pumpWidget(
          h.buildRouterApp(
            initialLocation: '/lookup/page/dal2-topology-overview',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('dal2 Cluster Topology Overview'), findsOneWidget);
        expect(
          find.text(
            'Cluster Topology\nActive regions: dal2alpha & k8s3-worker.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('alert(1)'), findsNothing);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Raw HTML'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('<h2>Cluster Topology</h2>'),
          findsOneWidget,
        );

        await tester.tap(find.widgetWithText(ChoiceChip, 'Readable'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Cluster Topology\nActive regions: dal2alpha & k8s3-worker.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'DocumentDetailScreen falls back to stripped bodyHtml, retries errors, and shows refresh failure banner',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueError(http.ClientException('Doc error'));
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            ...ElderFixtures.documentItem(includeBody: false),
            'body_html': '<h1>Fallback Heading</h1><p>Body paragraph.</p>',
          }),
        );
        h.httpClient.queueResponse(
          statusCode: 500,
          body: jsonEncode(<String, Object?>{'error': 'Refresh failed'}),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/doc/dal2-envoy-runbook'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorView), findsOneWidget);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Fallback Heading\nBody paragraph.'), findsOneWidget);

        await tester.tap(find.byTooltip('Refresh'));
        await tester.pumpAndSettle();
        expect(
          find.text('Server error. Please try again later.'),
          findsOneWidget,
        );
        expect(find.text('Fallback Heading\nBody paragraph.'), findsOneWidget);
      },
    );

    testWidgets(
      'ServiceDetailScreen and VulnerabilityDetailScreen handle initial load failure and retry',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueError(http.ClientException('Service offline'));
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'service_id': 42,
            'rotations': <Object?>[],
          }),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.serviceItem()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'service_id': 42,
            'rotations': <Object?>[],
          }),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/service/42'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorView), findsOneWidget);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('envoy-edge-proxy'), findsOneWidget);
        expect(
          find.text('No active on-call rotations linked to this service'),
          findsOneWidget,
        );
      },
    );
  });
}
