import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';

void main() {
  group('penguin_diagram_viewer barrel', () {
    test('exports all public models, parser, painter, and widgets', () {
      expect(DiagramShapeType.values, hasLength(6));
      expect(DiagramConnectorType.values, hasLength(2));
      expect(DiagramShape, isA<Type>());
      expect(DiagramConnector, isA<Type>());
      expect(DiagramPreview, isA<Type>());
      expect(FlowStageNode, isA<Type>());
      expect(parseDiagramColor('#FFF'), equals(const Color(0xFFFFFFFF)));
      expect(DiagramPainter, isA<Type>());
      expect(StaticDiagramCanvas, isA<Type>());
      expect(StaticStagePipelineView, isA<Type>());
    });
  });
}
