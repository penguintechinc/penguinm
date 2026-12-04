import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';
import 'package:penguin_ui/penguin_ui.dart';

void main() {
  group('StaticDiagramCanvas', () {
    testWidgets('shows EmptyView when preview has no shapes', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PenguinTheme.dark(),
          home: const Scaffold(
            body: StaticDiagramCanvas(preview: DiagramPreview(shapes: [])),
          ),
        ),
      );

      expect(find.byType(EmptyView), findsOneWidget);
      expect(find.text('No diagram elements to display'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsNothing);
    });

    testWidgets('shows custom emptyMessage when empty', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PenguinTheme.dark(),
          home: const Scaffold(
            body: StaticDiagramCanvas(
              preview: DiagramPreview(shapes: []),
              emptyMessage: 'Nothing to render',
            ),
          ),
        ),
      );

      expect(find.byType(EmptyView), findsOneWidget);
      expect(find.text('Nothing to render'), findsOneWidget);
    });

    testWidgets(
      'renders InteractiveViewer and DiagramPainter for all 6 shape types '
      'and connectors',
      (tester) async {
        const preview = DiagramPreview(
          shapes: [
            DiagramShape(
              id: 'rect',
              x: -50,
              y: -20,
              width: 140,
              height: 60,
              shapeType: DiagramShapeType.rectangle,
              label: 'Rectangle Node',
              color: '#0F172A',
            ),
            DiagramShape(
              id: 'rounded',
              x: 160,
              y: -20,
              width: 140,
              height: 60,
              shapeType: DiagramShapeType.rounded,
              label:
                  'Rounded Node With Very Long Label That Clips With Ellipsis',
              color: '#F59E0B',
            ),
            DiagramShape(
              id: 'circle',
              x: 360,
              y: -20,
              width: 90,
              height: 90,
              shapeType: DiagramShapeType.circle,
              label: 'Circle',
              color: 'rgb(59, 130, 246)',
            ),
            DiagramShape(
              id: 'ellipse',
              x: -50,
              y: 120,
              width: 150,
              height: 70,
              shapeType: DiagramShapeType.ellipse,
              label: 'Ellipse',
              color: 'rgba(34, 197, 94, 0.25)',
            ),
            DiagramShape(
              id: 'diamond',
              x: 160,
              y: 120,
              width: 140,
              height: 80,
              shapeType: DiagramShapeType.diamond,
              label: 'Decision',
              color: 'invalid-color',
            ),
            DiagramShape(
              id: 'text',
              x: 360,
              y: 120,
              width: 120,
              height: 40,
              shapeType: DiagramShapeType.text,
              label: 'Annotation',
              color: '#E2E8F0',
            ),
          ],
          connectors: [
            DiagramConnector(
              id: 'c1',
              source: 'rect',
              target: 'rounded',
              connectorType: DiagramConnectorType.arrow,
              color: '#F59E0B',
            ),
            DiagramConnector(
              id: 'c2',
              source: 'rounded',
              target: 'circle',
              connectorType: DiagramConnectorType.arrow,
            ),
            DiagramConnector(
              id: 'c3',
              source: 'rect',
              target: 'ellipse',
              connectorType: DiagramConnectorType.arrow,
            ),
            DiagramConnector(
              id: 'c4',
              source: 'ellipse',
              target: 'diamond',
              connectorType: DiagramConnectorType.arrow,
            ),
            DiagramConnector(
              id: 'c5',
              source: 'diamond',
              target: 'text',
              connectorType: DiagramConnectorType.line,
              color: '#94A3B8',
            ),
            // Missing endpoints must be skipped gracefully.
            DiagramConnector(
              id: 'missing-target',
              source: 'rect',
              target: 'does-not-exist',
            ),
            DiagramConnector(
              id: 'missing-source',
              source: 'does-not-exist',
              target: 'rounded',
            ),
            // Self-loop must not divide by zero.
            DiagramConnector(id: 'self-loop', source: 'rect', target: 'rect'),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.dark(),
            home: Scaffold(
              body: SizedBox(
                width: 600,
                height: 400,
                child: StaticDiagramCanvas(
                  preview: preview,
                  minScale: 0.5,
                  maxScale: 3.0,
                ),
              ),
            ),
          ),
        );

        expect(find.byType(EmptyView), findsNothing);
        final viewer = tester.widget<InteractiveViewer>(
          find.byType(InteractiveViewer),
        );
        expect(viewer.minScale, 0.5);
        expect(viewer.maxScale, 3.0);

        final customPaintFinder = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is DiagramPainter,
        );
        expect(customPaintFinder, findsOneWidget);

        // Pan gesture should work without throwing.
        await tester.drag(find.byType(InteractiveViewer), const Offset(40, 20));
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'handles unbounded constraints and overlapping shapes cleanly',
      (tester) async {
        const preview = DiagramPreview(
          shapes: [
            DiagramShape(
              id: 'outer',
              x: 0,
              y: 0,
              width: 200,
              height: 120,
              label: 'Outer',
            ),
            DiagramShape(
              id: 'inner',
              x: 20,
              y: 20,
              width: 80,
              height: 40,
              label: '',
            ),
          ],
          connectors: [
            DiagramConnector(
              id: 'overlap-edge',
              source: 'inner',
              target: 'outer',
              connectorType: DiagramConnectorType.arrow,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: PenguinTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: StaticDiagramCanvas(preview: preview),
              ),
            ),
          ),
        );

        expect(find.byType(InteractiveViewer), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    test('DiagramPainter paints directly and evaluates shouldRepaint', () {
      const preview = DiagramPreview(
        shapes: [
          DiagramShape(
            id: 'a',
            x: 0,
            y: 0,
            width: 100,
            height: 50,
            shapeType: DiagramShapeType.rectangle,
            label: 'A',
          ),
          DiagramShape(
            id: 'b',
            x: 0,
            y: 120,
            width: 100,
            height: 50,
            shapeType: DiagramShapeType.diamond,
            label: 'B',
          ),
        ],
        connectors: [
          DiagramConnector(
            id: 'ab',
            source: 'a',
            target: 'b',
            connectorType: DiagramConnectorType.arrow,
          ),
        ],
      );
      final colorScheme = PenguinTheme.dark().colorScheme;
      const textStyle = TextStyle(fontSize: 12);

      final painter = DiagramPainter(
        preview: preview,
        colorScheme: colorScheme,
        labelStyle: textStyle,
      );

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      painter.paint(canvas, const Size(300, 300));
      painter.paint(canvas, Size.zero);
      final picture = recorder.endRecording();
      picture.dispose();

      final samePainter = DiagramPainter(
        preview: preview,
        colorScheme: colorScheme,
        labelStyle: textStyle,
      );
      expect(painter.shouldRepaint(samePainter), isFalse);

      final changedPreviewPainter = DiagramPainter(
        preview: const DiagramPreview(shapes: []),
        colorScheme: colorScheme,
        labelStyle: textStyle,
      );
      expect(painter.shouldRepaint(changedPreviewPainter), isTrue);
    });
  });
}
