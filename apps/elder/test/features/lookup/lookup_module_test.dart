import 'dart:convert';

import 'package:elder/features/lookup/lookup_module.dart';
import 'package:elder/features/lookup/lookup_screen.dart';
import 'package:elder/features/lookup/static_views_screens.dart';
import 'package:elder/features/lookup/widgets/lookup_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../fixtures/elder_fixtures.dart';
import 'lookup_test_harness.dart';

void main() {
  group('LookupModule metadata', () {
    test(
      'exposes lookup id, null flagKey, Lookup destination, and no overrides',
      () {
        const module = LookupModule();
        expect(module.id, 'lookup');
        expect(module.flagKey, isNull);
        expect(module.providerOverrides, isEmpty);
        expect(module.destinations, hasLength(1));
        expect(module.destinations.first.route, '/lookup');
        expect(module.destinations.first.label, 'Lookup');
        expect(module.destinations.first.icon, Icons.search_outlined);
        expect(module.destinations.first.selectedIcon, Icons.search);
      },
    );

    test(
      'init completes and routes(ref) registers all 11 lookup paths',
      () async {
        const module = LookupModule();
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final routesProvider = Provider<List<RouteBase>>(
          (Ref ref) => module.routes(ref),
        );
        final routes = container.read(routesProvider);

        final paths = routes
            .whereType<GoRoute>()
            .map((GoRoute r) => r.path)
            .toList();
        expect(paths, <String>[
          '/lookup',
          '/lookup/entity/:id',
          '/lookup/service/:id',
          '/lookup/vuln/:id',
          '/lookup/doc/:slug',
          '/lookup/page/:slug',
          '/lookup/diagram/:id',
          '/lookup/flow/:id',
          '/lookup/stream/:id',
          '/lookup/run/:id',
          '/lookup/run-exec/:execId',
        ]);

        final refProbe = Provider<Ref>((Ref ref) => ref);
        await expectLater(module.init(container.read(refProbe)), completes);
      },
    );
  });

  group('LookupModule routing integration', () {
    testWidgets('forwards q and category query params to LookupScreen', (
      WidgetTester tester,
    ) async {
      usePhoneViewport(tester);
      final h = await LookupTestHarness.create();
      h.httpClient.queueResponse(
        body: jsonEncode(ElderFixtures.servicesPage()),
      );

      await tester.pumpWidget(
        h.buildRouterApp(initialLocation: '/lookup?q=envoy&category=services'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LookupScreen), findsOneWidget);
      expect(find.text('envoy-edge-proxy'), findsOneWidget);
      expect(
        h.httpClient.seenRequests.single.url.queryParameters['search'],
        'envoy',
      );
    });

    testWidgets('forwards DiagramPreview extra into StaticDiagramScreen', (
      WidgetTester tester,
    ) async {
      usePhoneViewport(tester);
      final h = await LookupTestHarness.create();
      final emptyDetail = <String, Object?>{
        ...ElderFixtures.diagramDetail(),
        'content': <String, Object?>{
          'nodes': <Object?>[],
          'edges': <Object?>[],
        },
      };
      h.httpClient.queueResponse(body: jsonEncode(emptyDetail));

      const extraPreview = DiagramPreview(
        shapes: <DiagramShape>[
          DiagramShape(
            id: 'extra-shape',
            x: 10,
            y: 10,
            label: 'From List Extra',
          ),
        ],
      );

      await tester.pumpWidget(
        h.buildRouterApp(
          initialLocation: '/lookup/diagram/88',
          initialExtra: extraPreview,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(StaticDiagramScreen), findsOneWidget);
      expect(find.text('1 shapes · 0 connectors'), findsOneWidget);
      expect(find.byType(StaticDiagramCanvas), findsOneWidget);
    });

    testWidgets(
      'fails loudly with InvalidRouteIdScreen on non-numeric route id',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/entity/not-a-number'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(InvalidRouteIdScreen), findsOneWidget);
        expect(find.byType(ErrorView), findsOneWidget);
        expect(
          find.text('Invalid entity_id. Please check and try again.'),
          findsOneWidget,
        );

        // Deep-linked routes where GoRouter cannot pop expose Back to Lookup.
        await tester.tap(find.byTooltip('Back to Lookup'));
        await tester.pumpAndSettle();
        expect(find.byType(LookupScreen), findsOneWidget);
      },
    );
  });

  group('Lookup helpers', () {
    test(
      'LookupCategory.fromQueryParam resolves aliases and defaults to search',
      () {
        expect(LookupCategory.fromQueryParam(null), LookupCategory.search);
        expect(LookupCategory.fromQueryParam(''), LookupCategory.search);
        expect(
          LookupCategory.fromQueryParam('entities'),
          LookupCategory.entities,
        );
        expect(
          LookupCategory.fromQueryParam('services'),
          LookupCategory.services,
        );
        expect(
          LookupCategory.fromQueryParam('vulns'),
          LookupCategory.vulnerabilities,
        );
        expect(
          LookupCategory.fromQueryParam('runbooks'),
          LookupCategory.runbooks,
        );
        expect(
          LookupCategory.fromQueryParam('diagrams'),
          LookupCategory.diagrams,
        );
        expect(
          LookupCategory.fromQueryParam('streams'),
          LookupCategory.flowsAndStreams,
        );
        expect(
          LookupCategory.fromQueryParam('coderuns'),
          LookupCategory.codeRuns,
        );
        expect(LookupCategory.fromQueryParam('other'), LookupCategory.search);
      },
    );

    test('stripHtmlToReadableText handles style/br/li and numeric entities', () {
      const html =
          '<style>.x{color:red}</style>'
          '<ul><li>First&#8217;s item&#x21;</li><li>Second<br/>line</li></ul>';
      expect(
        stripHtmlToReadableText(html),
        '• First\u2019s item!\n• Second\nline',
      );
    });

    testWidgets('SeverityBadge renders medium, low, and unknown colors', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PenguinTheme.dark(),
          home: const Scaffold(
            body: Row(
              children: <Widget>[
                SeverityBadge(severity: 'medium'),
                SeverityBadge(severity: 'low'),
                SeverityBadge(severity: 'informational'),
              ],
            ),
          ),
        ),
      );
      expect(find.text('MEDIUM'), findsOneWidget);
      expect(find.text('LOW'), findsOneWidget);
      expect(find.text('INFORMATIONAL'), findsOneWidget);
    });
  });
}
