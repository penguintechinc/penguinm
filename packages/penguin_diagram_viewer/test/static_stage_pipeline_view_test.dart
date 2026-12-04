import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';
import 'package:penguin_ui/penguin_ui.dart';

void main() {
  group('StaticStagePipelineView', () {
    const sampleStages = [
      FlowStageNode(
        id: 'stage-3',
        stageOrder: 3,
        displayName: 'Production',
        branchName: 'main',
        isProduction: true,
        requireApproval: true,
        autoPromote: false,
        isEnabled: true,
      ),
      FlowStageNode(
        id: 'stage-1',
        stageOrder: 1,
        displayName: 'Alpha',
        branchName: 'release/v1.0.X',
        isProduction: false,
        requireApproval: false,
        autoPromote: true,
        isEnabled: true,
      ),
      FlowStageNode(
        id: 'stage-2',
        stageOrder: 2,
        displayName: 'Staging',
        branchName: '',
        isProduction: false,
        requireApproval: true,
        autoPromote: false,
        isEnabled: false,
      ),
    ];

    testWidgets('shows EmptyView when stages list is empty', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PenguinTheme.dark(),
          home: const Scaffold(body: StaticStagePipelineView(stages: [])),
        ),
      );

      expect(find.byType(EmptyView), findsOneWidget);
      expect(find.text('No pipeline stages configured'), findsOneWidget);
    });

    testWidgets('shows custom emptyMessage when empty', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PenguinTheme.dark(),
          home: const Scaffold(
            body: StaticStagePipelineView(
              stages: [],
              emptyMessage: 'No stages defined yet',
            ),
          ),
        ),
      );

      expect(find.byType(EmptyView), findsOneWidget);
      expect(find.text('No stages defined yet'), findsOneWidget);
    });

    testWidgets(
      'renders stages sorted horizontally with chips on wide layouts',
      (tester) async {
        tester.view.physicalSize = const Size(960, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: const Scaffold(
              body: StaticStagePipelineView(stages: sampleStages),
            ),
          ),
        );

        expect(find.byType(EmptyView), findsNothing);
        expect(find.byIcon(Icons.arrow_forward), findsNWidgets(2));
        expect(find.byIcon(Icons.arrow_downward), findsNothing);

        expect(find.text('Alpha'), findsOneWidget);
        expect(find.text('Staging'), findsOneWidget);
        expect(find.text('Production'), findsOneWidget);
        expect(find.text('release/v1.0.X'), findsOneWidget);
        expect(find.text('main'), findsOneWidget);

        expect(find.text('Prod'), findsOneWidget);
        expect(find.text('Approval'), findsNWidgets(2));
        expect(find.text('Auto'), findsOneWidget);
        expect(find.text('Disabled'), findsOneWidget);
        expect(find.byType(Chip), findsNWidgets(5));

        final alphaX = tester.getTopLeft(find.text('Alpha')).dx;
        final stagingX = tester.getTopLeft(find.text('Staging')).dx;
        final prodX = tester.getTopLeft(find.text('Production')).dx;
        expect(alphaX, lessThan(stagingX));
        expect(stagingX, lessThan(prodX));
      },
    );

    testWidgets(
      'renders stages sorted vertically on narrow layouts in light theme',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.light(),
            home: const Scaffold(
              body: StaticStagePipelineView(stages: sampleStages),
            ),
          ),
        );

        expect(find.byIcon(Icons.arrow_downward), findsNWidgets(2));
        expect(find.byIcon(Icons.arrow_forward), findsNothing);

        final alphaY = tester.getTopLeft(find.text('Alpha')).dy;
        final stagingY = tester.getTopLeft(find.text('Staging')).dy;
        final prodY = tester.getTopLeft(find.text('Production')).dy;
        expect(alphaY, lessThan(stagingY));
        expect(stagingY, lessThan(prodY));
      },
    );

    testWidgets('handles unbounded horizontal constraints cleanly', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: PenguinTheme.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: StaticStagePipelineView(stages: sampleStages),
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.arrow_forward), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });
}
