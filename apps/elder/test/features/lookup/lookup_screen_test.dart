import 'dart:convert';

import 'package:elder/features/lookup/resource_detail_screens.dart';
import 'package:elder/features/lookup/static_views_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../fixtures/elder_fixtures.dart';
import 'lookup_test_harness.dart';

void main() {
  group('LookupScreen universal search & Village ID', () {
    testWidgets(
      'shows suggestions, executes search, and routes to entity/ticket/org',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.searchSuggestResponse()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.universalSearchResponse()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.entityItem()),
        );

        await tester.pumpWidget(h.buildRouterApp());
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('lookupSearchField')),
          'dal2',
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();

        // Suggestion tile from GET /api/v1/search/suggest renders.
        expect(find.text('envoy-gw-dal2-01'), findsOneWidget);
        await tester.tap(find.text('envoy-gw-dal2-01'));
        await tester.pumpAndSettle();

        // Search results grouped into Entities, Organizations, and Issues.
        expect(find.text('Entities (2)'), findsOneWidget);
        expect(find.text('Organizations (1)'), findsOneWidget);
        expect(find.text('Issues (1)'), findsOneWidget);
        expect(find.text('Core Infrastructure'), findsOneWidget);

        // Tapping an entity navigates to /lookup/entity/401.
        await tester.tap(find.widgetWithText(ListTile, 'envoy-gw-dal2-01'));
        await tester.pumpAndSettle();
        expect(find.byType(EntityDetailScreen), findsOneWidget);
        expect(find.text('envoy-gw-dal2-01'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping an issue in search results navigates to /tickets/:id',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.universalSearchResponse()),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup?q=dal2'),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('#201 Edge gateway TLS handshake spike in dal2'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(
          find.text('#201 Edge gateway TLS handshake spike in dal2'),
        );
        await tester.pumpAndSettle();

        expect(find.text('TICKET_ROUTE:/tickets/201'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping an organization opens metadata sheet with Ask AI & Browse Entities',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.universalSearchResponse()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.entitiesPage()),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup?q=dal2'),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Core Infrastructure'));
        await tester.pumpAndSettle();

        expect(
          find.text('Primary production platform engineering org unit.'),
          findsOneWidget,
        );
        expect(find.text('Browse Entities'), findsOneWidget);

        await tester.tap(find.text('Browse Entities'));
        await tester.pumpAndSettle();
        expect(find.text('postgres-elder-primary'), findsOneWidget);
      },
    );

    testWidgets('renders empty state and error retry on failed search', (
      WidgetTester tester,
    ) async {
      usePhoneViewport(tester);
      final h = await LookupTestHarness.create();
      h.httpClient.queueError(http.ClientException('Network down'));
      h.httpClient.queueResponse(
        body: jsonEncode(<String, Object?>{
          'entities': <Object?>[],
          'organizations': <Object?>[],
          'issues': <Object?>[],
          'total_count': 0,
          'query': 'missing',
        }),
      );

      await tester.pumpWidget(h.buildRouterApp());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('lookupSearchField')),
        'missing',
      );
      await tester.tap(find.byKey(const Key('lookupSearchSubmitButton')));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorView), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('No results found for "missing"'), findsOneWidget);
    });

    testWidgets(
      'auto-detects 8-16 hex Village ID, resolves card, and navigates on submit/Open',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        const villageId = 'a1b2c3d4-0123456789abcdef';
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'village_id': villageId,
            'resource_type': 'service',
            'resource_id': 42,
            'title': 'envoy-edge-proxy',
            'module': 'services',
          }),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.serviceItem()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.currentForServiceResponse()),
        );

        await tester.pumpWidget(h.buildRouterApp());
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('lookupSearchField')),
          villageId,
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('villageIdResolvedCard')), findsOneWidget);
        expect(find.text('envoy-edge-proxy'), findsOneWidget);
        expect(find.byKey(const Key('villageIdOpenButton')), findsOneWidget);

        await tester.tap(find.byKey(const Key('villageIdOpenButton')));
        await tester.pumpAndSettle();

        expect(find.byType(ServiceDetailScreen), findsOneWidget);
        expect(find.text("Who's On-Call Now"), findsOneWidget);
      },
    );

    testWidgets(
      'shows unsupported message when Village ID resolves to unknown type and retries errors',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        const villageId = 'deadbeef-0123456789abcdef';
        h.httpClient.queueError(http.ClientException('Timeout'));
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            'village_id': villageId,
            'resource_type': 'legacy_widget',
            'resource_id': 99,
            'title': 'Legacy Resource',
            'module': 'legacy',
          }),
        );

        await tester.pumpWidget(h.buildRouterApp());
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('lookupSearchField')),
          villageId,
        );
        await tester.pumpAndSettle();

        expect(find.text('Retry'), findsOneWidget);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('villageIdResolvedCard')), findsOneWidget);
        expect(
          find.text('No direct mobile screen registered for "legacy_widget"'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('villageIdOpenButton')), findsNothing);
      },
    );
  });

  group('LookupScreen category tabs & offline caching', () {
    Future<void> tapCategoryChip(WidgetTester tester, String label) async {
      final chip = find.widgetWithText(FilterChip, label);
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'Entities, Services, and Vulnerabilities render StaleDataChip on cache fallback',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        // Entities online then offline
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.entitiesPage()),
        );
        h.httpClient.queueError(http.ClientException('Offline'));
        // Services online then offline
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.servicesPage()),
        );
        h.httpClient.queueError(http.ClientException('Offline'));
        // Vulnerabilities online then offline
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.vulnerabilitiesPage()),
        );
        h.httpClient.queueError(http.ClientException('Offline'));

        await tester.pumpWidget(h.buildRouterApp());
        await tester.pumpAndSettle();

        await tapCategoryChip(tester, 'Entities');
        expect(find.text('envoy-gw-dal2-01'), findsOneWidget);
        h.clock.advance(const Duration(minutes: 5));
        await tester.tap(find.byTooltip('Refresh'));
        await tester.pumpAndSettle();
        expect(find.byType(StaleDataChip), findsOneWidget);
        expect(find.text('Last synced 5m ago'), findsOneWidget);

        await tapCategoryChip(tester, 'Services');
        expect(find.text('envoy-edge-proxy'), findsOneWidget);
        h.clock.advance(const Duration(minutes: 10));
        await tester.tap(find.byTooltip('Refresh'));
        await tester.pumpAndSettle();
        expect(find.byType(StaleDataChip), findsOneWidget);
        expect(find.text('Last synced 10m ago'), findsOneWidget);

        await tapCategoryChip(tester, 'Vulnerabilities');
        expect(find.textContaining('CVE-2026-4123'), findsOneWidget);
        h.clock.advance(const Duration(hours: 1));
        await tester.tap(find.byTooltip('Refresh'));
        await tester.pumpAndSettle();
        expect(find.byType(StaleDataChip), findsOneWidget);
        expect(find.text('Last synced 1h ago'), findsOneWidget);
      },
    );

    testWidgets(
      'Runbooks toggles Documents & Pages and opens DocumentDetailScreen',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.documentsPage()),
        );
        h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.pagesPage()));
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.pageItem(includeBody: true)),
        );

        await tester.pumpWidget(h.buildRouterApp());
        await tester.pumpAndSettle();

        await tapCategoryChip(tester, 'Runbooks');
        expect(
          find.text('dal2 Envoy Ingress Recovery Runbook'),
          findsOneWidget,
        );

        await tester.tap(find.widgetWithText(ChoiceChip, 'Pages'));
        await tester.pumpAndSettle();
        expect(find.text('dal2 Cluster Topology Overview'), findsOneWidget);

        await tester.tap(find.text('dal2 Cluster Topology Overview'));
        await tester.pumpAndSettle();
        expect(find.byType(DocumentDetailScreen), findsOneWidget);
        expect(
          find.text('Active regions: dal2alpha, k8s3-worker pool.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Diagrams list shows preview summary and passes DiagramPreview extra to StaticDiagramScreen',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.diagramsPage()),
        );
        // Return empty React Flow nodes on detail so fallback to list preview extra is proven.
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            ...ElderFixtures.diagramDetail(),
            'content': <String, Object?>{
              'nodes': <Object?>[],
              'edges': <Object?>[],
            },
          }),
        );

        await tester.pumpWidget(h.buildRouterApp());
        await tester.pumpAndSettle();

        await tapCategoryChip(tester, 'Diagrams');
        expect(find.text('dal2 Ingress & SPIFFE Service Mesh'), findsOneWidget);
        expect(find.text('2 shapes · 1 connectors'), findsOneWidget);
        expect(find.byType(StaticDiagramCanvas), findsWidgets);

        await tester.tap(find.text('dal2 Ingress & SPIFFE Service Mesh'));
        await tester.pumpAndSettle();

        expect(find.byType(StaticDiagramScreen), findsOneWidget);
        expect(find.text('2 shapes · 1 connectors'), findsOneWidget);
      },
    );

    testWidgets('Flows & Streams and CodeRuns load and open static viewers', (
      WidgetTester tester,
    ) async {
      usePhoneViewport(tester);
      final h = await LookupTestHarness.create();
      h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.flowsPage()));
      h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.streamsPage()));
      h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.flowDetail()));
      h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.runsPage()));
      h.httpClient.queueResponse(
        body: jsonEncode(ElderFixtures.runFunctionItem(includeDetail: true)),
      );
      h.httpClient.queueResponse(
        body: jsonEncode(ElderFixtures.runExecutionsPage()),
      );

      await tester.pumpWidget(h.buildRouterApp());
      await tester.pumpAndSettle();

      await tapCategoryChip(tester, 'Flows & Streams');
      expect(find.text('Elder Release Pipeline'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Quarantine Compromised Workload'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Quarantine Compromised Workload'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Elder Release Pipeline'),
        -200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Elder Release Pipeline'));
      await tester.pumpAndSettle();
      expect(find.byType(StaticFlowScreen), findsOneWidget);
      expect(find.byType(StaticStagePipelineView), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      await tapCategoryChip(tester, 'CodeRuns');
      expect(find.text('prune_expired_tokens'), findsOneWidget);

      await tester.tap(find.text('prune_expired_tokens'));
      await tester.pumpAndSettle();
      expect(find.byType(CodeRunDetailScreen), findsOneWidget);
      expect(find.text('60s'), findsWidgets);
    });

    testWidgets('renders two-pane master-detail layout on tablet viewport', (
      WidgetTester tester,
    ) async {
      useTabletViewport(tester);
      final h = await LookupTestHarness.create();
      h.httpClient.queueResponse(
        body: jsonEncode(ElderFixtures.entitiesPage()),
      );
      h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.entityItem()));
      h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.entityItem()));

      await tester.pumpWidget(
        h.buildRouterApp(initialLocation: '/lookup?category=entities'),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Select a resource from the list to inspect details'),
        findsOneWidget,
      );

      await tester.tap(find.text('envoy-gw-dal2-01'));
      await tester.pumpAndSettle();

      expect(find.byType(EntityDetailBody), findsOneWidget);
      expect(find.text('Open Full View'), findsOneWidget);

      await tester.tap(find.text('Open Full View'));
      await tester.pumpAndSettle();
      expect(find.byType(EntityDetailScreen), findsOneWidget);
    });

    testWidgets(
      'supports tablet (800px) master-detail across Services, Vulnerabilities, Diagrams, Flows, Streams, CodeRuns, and clear/retry',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final h = await LookupTestHarness.create();
        // Services error then retry + detail
        h.httpClient.queueError(http.ClientException('Services offline'));
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.servicesPage()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.serviceItem()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.currentForServiceResponse()),
        );
        // Vulnerabilities + severity filter + detail
        h.httpClient.queueError(http.ClientException('Vulns offline'));
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.vulnerabilitiesPage()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.vulnerabilitiesPage()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(
            ElderFixtures.vulnerabilityItem(includeAffectedEntities: false),
          ),
        );
        // Runbooks docs error + retry + detail
        h.httpClient.queueError(http.ClientException('Docs offline'));
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.documentsPage()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.documentItem(includeBody: true)),
        );
        // Diagrams error + retry + detail
        h.httpClient.queueError(http.ClientException('Diagrams offline'));
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.diagramsPage()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.diagramDetail()),
        );
        // Flows & Streams partial error + retry + stream detail
        h.httpClient.queueError(http.ClientException('Flows offline'));
        h.httpClient.queueError(http.ClientException('Streams offline'));
        h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.flowsPage()));
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.streamsPage()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.streamDetail()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.streamExecutionsPage()),
        );
        // CodeRuns error + retry + detail
        h.httpClient.queueError(http.ClientException('Runs offline'));
        h.httpClient.queueResponse(body: jsonEncode(ElderFixtures.runsPage()));
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.runFunctionItem(includeDetail: true)),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.runExecutionsPage()),
        );

        await tester.pumpWidget(h.buildRouterApp());
        await tester.pumpAndSettle();

        // Enter query then clear using Clear button.
        await tester.enterText(find.byKey(const Key('lookupSearchField')), 'x');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('lookupSearchClearButton')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('lookupSearchClearButton')), findsNothing);

        // Services error -> retry -> select item into right pane
        await tapCategoryChip(tester, 'Services');
        expect(find.byType(ErrorView), findsOneWidget);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('envoy-edge-proxy'));
        await tester.pumpAndSettle();
        expect(find.byType(ServiceDetailBody), findsOneWidget);

        // Vulnerabilities error -> retry -> severity filter -> select item
        await tapCategoryChip(tester, 'Vulnerabilities');
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'CRITICAL'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('CVE-2026-4123').first);
        await tester.pumpAndSettle();
        expect(find.byType(VulnerabilityDetailBody), findsOneWidget);

        // Runbooks error -> retry -> select document
        await tapCategoryChip(tester, 'Runbooks');
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('dal2 Envoy Ingress Recovery Runbook'));
        await tester.pumpAndSettle();
        expect(find.byType(DocumentDetailBody), findsOneWidget);

        // Diagrams error -> retry -> select diagram
        await tapCategoryChip(tester, 'Diagrams');
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('dal2 Ingress & SPIFFE Service Mesh'));
        await tester.pumpAndSettle();
        expect(find.byType(StaticDiagramBody), findsOneWidget);

        // Flows & Streams both error -> retry -> select stream
        await tapCategoryChip(tester, 'Flows & Streams');
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Quarantine Compromised Workload'),
          200,
          scrollable: find
              .ancestor(
                of: find.text('CI/CD Flows'),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(
          find.text('Quarantine Compromised Workload'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Quarantine Compromised Workload'));
        await tester.pumpAndSettle();
        expect(find.byType(StaticStreamBody), findsOneWidget);

        // CodeRuns error -> retry -> select CodeRun
        await tapCategoryChip(tester, 'CodeRuns');
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('prune_expired_tokens'));
        await tester.pumpAndSettle();
        expect(find.byType(CodeRunDetailBody), findsOneWidget);
      },
    );
  });
}
