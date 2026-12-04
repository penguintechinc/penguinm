import 'dart:convert';

import 'package:elder/features/lookup/static_views_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../fixtures/elder_fixtures.dart';
import 'lookup_test_harness.dart';

void main() {
  group('StaticDiagramScreen', () {
    testWidgets(
      'renders StaticDiagramCanvas from detail content with zero editing controls and Ask AI',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.diagramDetail()),
        );
        h.httpClient.queueError(http.ClientException('Offline'));

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/diagram/88'),
        );
        await tester.pumpAndSettle();

        expect(find.text('dal2 Ingress & SPIFFE Service Mesh'), findsOneWidget);
        expect(find.text('2 shapes · 1 connectors'), findsOneWidget);
        expect(find.byType(StaticDiagramCanvas), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(TextFormField), findsNothing);
        expect(find.text('Save'), findsNothing);
        expect(find.text('Add Node'), findsNothing);

        // Offline cache fallback shows StaleDataChip.
        h.clock.advance(const Duration(hours: 2));
        await tester.tap(find.byTooltip('Refresh'));
        await tester.pumpAndSettle();
        expect(find.byType(StaleDataChip), findsOneWidget);
        expect(find.text('Last synced 2h ago'), findsOneWidget);

        await tester.ensureVisible(find.text('Ask Elder AI'));
        await tester.tap(find.text('Ask Elder AI'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'AI_QUERY:Explain architecture diagram "dal2 Ingress & SPIFFE Service Mesh"',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'falls back to initialPreview on tablet when detail nodes are empty',
      (WidgetTester tester) async {
        useTabletViewport(tester);
        final h = await LookupTestHarness.create();
        final emptyDetail = <String, Object?>{
          ...ElderFixtures.diagramDetail(),
          'content': <String, Object?>{
            'nodes': <Object?>[],
            'edges': <Object?>[],
          },
        };
        h.httpClient.queueResponse(body: jsonEncode(emptyDetail));

        const initialPreview = DiagramPreview(
          shapes: <DiagramShape>[
            DiagramShape(id: 's1', x: 0, y: 0, label: 'Preview Node'),
          ],
        );

        await tester.pumpWidget(
          h.buildRouterApp(
            initialLocation: '/lookup/diagram/88',
            initialExtra: initialPreview,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 shapes · 0 connectors'), findsOneWidget);
        expect(find.byType(StaticDiagramCanvas), findsOneWidget);
      },
    );
  });

  group('StaticFlowScreen', () {
    testWidgets(
      'renders sorted StaticStagePipelineView read-only stages and Ask AI',
      (WidgetTester tester) async {
        useTabletViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowDetail()),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/flow/9'),
        );
        await tester.pumpAndSettle();

        expect(find.text('Elder Release Pipeline'), findsOneWidget);
        expect(find.byType(StaticStagePipelineView), findsOneWidget);
        expect(find.text('dal2 Alpha'), findsOneWidget);
        expect(find.text('Gamma Staging'), findsOneWidget);
        expect(find.text('Production'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('Approve'), findsNothing);

        // Verify stages sorted left-to-right on tablet.
        final alphaX = tester.getTopLeft(find.text('dal2 Alpha')).dx;
        final gammaX = tester.getTopLeft(find.text('Gamma Staging')).dx;
        final prodX = tester.getTopLeft(find.text('Production')).dx;
        expect(alphaX, lessThan(gammaX));
        expect(gammaX, lessThan(prodX));

        await tester.ensureVisible(find.text('Ask Elder AI'));
        await tester.tap(find.text('Ask Elder AI'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'AI_QUERY:Analyze CI/CD flow "Elder Release Pipeline"',
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('StaticStreamScreen', () {
    testWidgets(
      'renders StaticDiagramCanvas, execution stats, recent executions, and Ask AI',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.streamDetail()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.streamExecutionsPage()),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/stream/14'),
        );
        await tester.pumpAndSettle();

        expect(find.text('Quarantine Compromised Workload'), findsOneWidget);
        expect(find.text('Alex Rivera'), findsOneWidget);
        expect(find.byType(StaticDiagramCanvas), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('exec-stream-9901'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('24'), findsOneWidget);
        expect(find.text('22'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        expect(find.text('exec-stream-9901'), findsOneWidget);
        expect(find.text('exec-stream-9899'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);

        await tester.drag(find.byType(ListView).first, const Offset(0, 600));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Ask Elder AI'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ask Elder AI'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'AI_QUERY:Explain automation stream "Quarantine Compromised Workload"',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('retries recent executions independently on tablet layout', (
      WidgetTester tester,
    ) async {
      useTabletViewport(tester);
      final h = await LookupTestHarness.create();
      h.httpClient.queueResponse(
        body: jsonEncode(ElderFixtures.streamDetail()),
      );
      h.httpClient.queueError(http.ClientException('Executions failed'));
      h.httpClient.queueResponse(
        body: jsonEncode(ElderFixtures.streamExecutionsPage()),
      );

      await tester.pumpWidget(
        h.buildRouterApp(initialLocation: '/lookup/stream/14'),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Retry Executions'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Retry Executions'), findsOneWidget);
      await tester.tap(find.text('Retry Executions'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('exec-stream-9901'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('exec-stream-9901'), findsOneWidget);
    });
  });

  group('CodeRunDetailScreen & CodeRunExecutionScreen', () {
    testWidgets(
      'displays CodeRun metadata, hides Invoke when flag OFF, shows/invokes when flag ON, and opens execution logs',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create(
          initialFlags: <String, Object?>{'elder.mobile-beta-actions': false},
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.runFunctionItem(includeDetail: true)),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.runExecutionsPage()),
        );
        h.httpClient.queueResponse(
          statusCode: 202,
          body: jsonEncode(ElderFixtures.runInvokeResponse()),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.runExecutionItem()),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/run/5'),
        );
        await tester.pumpAndSettle();

        expect(find.text('prune_expired_tokens'), findsOneWidget);
        expect(find.text('python'), findsWidgets);
        expect(find.text('60s'), findsWidgets);
        expect(find.text('512 MB'), findsWidgets);
        expect(find.text('run-exec-a1b2c3'), findsOneWidget);
        expect(find.text('Invoke'), findsNothing);

        // Enable elder.mobile-beta-actions dynamically and verify FeatureGate rebuilds.
        h.flagSource.setResult(
          const Result<Map<String, Object?>>.ok(<String, Object?>{
            'elder.mobile-beta-actions': true,
          }),
        );
        await h.featureFlags.refresh(distinctId: 'test-user');
        await tester.pumpAndSettle();

        expect(find.text('Invoke'), findsOneWidget);
        await tester.tap(find.text('Invoke'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('run-exec-new99'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('run-exec-new99'), findsOneWidget);
        expect(
          h.httpClient.seenRequests.last.url.path,
          '/api/v1/runs/5/invoke',
        );

        // Tap execution row -> navigates to CodeRunExecutionScreen.
        await tester.scrollUntilVisible(
          find.text('run-exec-a1b2c3'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('run-exec-a1b2c3'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('run-exec-a1b2c3'));
        await tester.pumpAndSettle();

        expect(find.byType(CodeRunExecutionScreen), findsOneWidget);
        expect(
          find.text(
            'Scanning tenant=1 tokens...\nRevoked 14 expired sessions.\n',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'CodeRunExecutionScreen renders scrollable SelectableText stdout/stderr and refreshes live logs on tablet',
      (WidgetTester tester) async {
        useTabletViewport(tester);
        final h = await LookupTestHarness.create();
        final firstExec = <String, Object?>{
          ...ElderFixtures.runExecutionItem(status: 'running', exitCode: null),
          'stdout_log': 'Step 1 running...\n',
          'stderr_log': 'WARN: minor clock skew\n',
        };
        final refreshedExec = <String, Object?>{
          ...ElderFixtures.runExecutionItem(status: 'succeeded', exitCode: 0),
          'stdout_log': 'Step 1 running...\nStep 2 completed.\n',
          'stderr_log': '',
        };
        h.httpClient.queueResponse(body: jsonEncode(firstExec));
        h.httpClient.queueResponse(body: jsonEncode(refreshedExec));

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/run-exec/run-exec-a1b2c3'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CodeRunExecutionScreen), findsOneWidget);
        expect(find.text('Step 1 running...\n'), findsOneWidget);
        expect(find.text('WARN: minor clock skew\n'), findsOneWidget);

        // Verify logs are SelectableText with monospace font.
        final stdoutSelectable = tester.widget<SelectableText>(
          find.ancestor(
            of: find.text('Step 1 running...\n'),
            matching: find.byType(SelectableText),
          ),
        );
        expect(stdoutSelectable.style?.fontFamily, 'monospace');

        // Tap Refresh -> updates stdout_log and stderr_log.
        await tester.tap(find.widgetWithText(OutlinedButton, 'Refresh'));
        await tester.pumpAndSettle();

        expect(
          find.text('Step 1 running...\nStep 2 completed.\n'),
          findsOneWidget,
        );
        expect(find.text('No stderr output recorded'), findsOneWidget);

        await tester.ensureVisible(find.text('Ask Elder AI'));
        await tester.tap(find.text('Ask Elder AI'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'AI_QUERY:Analyze CodeRun execution run-exec-a1b2c3',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'CodeRunExecutionScreen supports phone layout, copy logs, and error retry',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final copied = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (
              MethodCall call,
            ) async {
              if (call.method == 'Clipboard.setData') {
                final args = call.arguments as Map<Object?, Object?>;
                copied.add('${args['text']}');
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final h = await LookupTestHarness.create();
        h.httpClient.queueError(http.ClientException('Logs unavailable'));
        h.httpClient.queueResponse(
          body: jsonEncode(<String, Object?>{
            ...ElderFixtures.runExecutionItem(),
            'stderr_log': 'warning line\n',
          }),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/run-exec/run-exec-a1b2c3'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorView), findsOneWidget);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byTooltip('Copy stdout'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.byTooltip('Copy stdout'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Copy stdout'));
        await tester.pumpAndSettle();
        expect(find.text('Copied stdout to clipboard'), findsOneWidget);
        expect(
          copied,
          contains(
            'Scanning tenant=1 tokens...\nRevoked 14 expired sessions.\n',
          ),
        );

        // Allow the 4-second SnackBar timer to dismiss before tapping stderr.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byTooltip('Copy stderr'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.byTooltip('Copy stderr'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Copy stderr'));
        await tester.pumpAndSettle();
        expect(find.text('Copied stderr to clipboard'), findsOneWidget);
        expect(copied, contains('warning line\n'));
      },
    );

    testWidgets(
      'CodeRunDetailScreen renders tablet layout and surfaces Invoke failure loudly',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final h = await LookupTestHarness.create(
          initialFlags: <String, Object?>{'elder.mobile-beta-actions': true},
        );
        h.httpClient.queueError(http.ClientException('Function offline'));
        h.httpClient.queueError(http.ClientException('Execs offline'));
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.runFunctionItem(includeDetail: true)),
        );
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.runExecutionsPage()),
        );
        h.httpClient.queueResponse(
          statusCode: 500,
          body: jsonEncode(<String, Object?>{'error': 'Runner busy'}),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/run/5'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorView), findsOneWidget);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Invoke'));
        await tester.pumpAndSettle();
        expect(
          find.text('Server error. Please try again later.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'StaticFlowScreen renders vertical phone layout and retries errors',
      (WidgetTester tester) async {
        usePhoneViewport(tester);
        final h = await LookupTestHarness.create();
        h.httpClient.queueError(http.ClientException('Flow offline'));
        h.httpClient.queueResponse(
          body: jsonEncode(ElderFixtures.flowDetail()),
        );

        await tester.pumpWidget(
          h.buildRouterApp(initialLocation: '/lookup/flow/9'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorView), findsOneWidget);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Elder Release Pipeline'), findsOneWidget);
        expect(find.text('dal2 Alpha'), findsOneWidget);
      },
    );
  });
}
