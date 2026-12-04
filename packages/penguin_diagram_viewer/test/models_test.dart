import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';

void main() {
  group('DiagramPreview.fromPreviewJson', () {
    test('parses direct preview {shapes, connectors} payload', () {
      final preview = DiagramPreview.fromPreviewJson({
        'shapes': [
          {
            'id': 's1',
            'x': 10,
            'y': 20,
            'width': 160,
            'height': 80,
            'shape_type': 'rounded',
            'label': 'API Gateway',
            'color': '#F59E0B',
          },
          {
            'id': 's2',
            'x': 240.5,
            'y': 30.5,
            'width': 100,
            'height': 100,
            'shapeType': 'circle',
            'name': 'Cache',
          },
          {'id': 's3', 'x': 400, 'y': 20, 'type': 'diamond', 'text': 'Check?'},
          {
            'id': 's4',
            'x': 400,
            'y': 140,
            'shape_type': 'ellipse',
            'label': 'DB',
          },
          {
            'id': 's5',
            'x': 580,
            'y': 140,
            'shape_type': 'text',
            'label': 'Note',
          },
          {'id': 's6', 'x': 10, 'y': 140},
        ],
        'connectors': [
          {
            'id': 'c1',
            'source': 's1',
            'target': 's2',
            'connector_type': 'arrow',
            'color': '#94A3B8',
          },
          {'source': 's2', 'target': 's3', 'connectorType': 'line'},
        ],
      });

      expect(preview.shapes, hasLength(6));
      expect(preview.shapes[0].id, 's1');
      expect(preview.shapes[0].x, 10.0);
      expect(preview.shapes[0].y, 20.0);
      expect(preview.shapes[0].width, 160.0);
      expect(preview.shapes[0].height, 80.0);
      expect(preview.shapes[0].shapeType, DiagramShapeType.rounded);
      expect(preview.shapes[0].label, 'API Gateway');
      expect(preview.shapes[0].color, '#F59E0B');

      expect(preview.shapes[1].shapeType, DiagramShapeType.circle);
      expect(preview.shapes[1].label, 'Cache');
      expect(preview.shapes[2].shapeType, DiagramShapeType.diamond);
      expect(preview.shapes[2].label, 'Check?');
      expect(preview.shapes[2].width, 140.0);
      expect(preview.shapes[2].height, 60.0);
      expect(preview.shapes[3].shapeType, DiagramShapeType.ellipse);
      expect(preview.shapes[4].shapeType, DiagramShapeType.text);
      expect(preview.shapes[5].shapeType, DiagramShapeType.rectangle);
      expect(preview.shapes[5].label, isEmpty);

      expect(preview.connectors, hasLength(2));
      expect(preview.connectors[0].id, 'c1');
      expect(preview.connectors[0].connectorType, DiagramConnectorType.arrow);
      expect(preview.connectors[0].color, '#94A3B8');
      expect(preview.connectors[1].id, 's2->s3');
      expect(preview.connectors[1].connectorType, DiagramConnectorType.line);
    });

    test('parses outer diagram object with nested preview key', () {
      final preview = DiagramPreview.fromPreviewJson({
        'id': 'diag-1',
        'name': 'Architecture',
        'preview': {
          'shapes': [
            <Object?, Object?>{
              'id': 'n1',
              'x': 0,
              'y': 0,
              'shape_type': 'rect',
              'label': 'Ingress',
            },
          ],
        },
      });

      expect(preview.shapes, hasLength(1));
      expect(preview.shapes.first.shapeType, DiagramShapeType.rectangle);
      expect(preview.connectors, isEmpty);
    });

    test('supports value equality and hashCode across distinct instances', () {
      final xCoord = 1.0;
      final a = DiagramPreview(
        shapes: [
          DiagramShape(
            id: '1',
            x: xCoord,
            y: 2,
            width: 100,
            height: 50,
            shapeType: DiagramShapeType.rounded,
            label: 'A',
            color: '#FFF',
          ),
        ],
        connectors: [
          DiagramConnector(
            id: 'c1',
            source: '1',
            target: '2',
            connectorType: DiagramConnectorType.line,
            color: '#000',
          ),
        ],
      );
      final b = DiagramPreview(
        shapes: [
          DiagramShape(
            id: '1',
            x: xCoord,
            y: 2,
            width: 100,
            height: 50,
            shapeType: DiagramShapeType.rounded,
            label: 'A',
            color: '#FFF',
          ),
        ],
        connectors: [
          DiagramConnector(
            id: 'c1',
            source: '1',
            target: '2',
            connectorType: DiagramConnectorType.line,
            color: '#000',
          ),
        ],
      );
      final different = DiagramPreview(
        shapes: [DiagramShape(id: '2', x: xCoord, y: 2)],
        connectors: [DiagramConnector(id: 'c2', source: '2', target: '1')],
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(different)));
      expect(a.shapes.single, isNot(equals(different.shapes.single)));
      expect(a.connectors.single, isNot(equals(different.connectors.single)));
    });

    test('throws FormatException on invalid preview payloads', () {
      expect(() => DiagramPreview.fromPreviewJson({}), throwsFormatException);
      expect(
        () => DiagramPreview.fromPreviewJson({'preview': 'invalid'}),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromPreviewJson({'shapes': 'invalid'}),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromPreviewJson({
          'shapes': ['not-a-map'],
        }),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromPreviewJson({
          'shapes': [
            <Object?, Object?>{1: 'bad-key'},
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromPreviewJson({
          'shapes': [
            {'x': 0, 'y': 0},
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromPreviewJson({
          'shapes': [
            {'id': 's1', 'x': 'bad'},
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromPreviewJson({
          'shapes': [
            {'id': 's1', 'width': -10},
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromPreviewJson({
          'shapes': [
            {'id': 's1', 'shape_type': 42},
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromPreviewJson({
          'shapes': <Object?>[],
          'connectors': 'not-a-list',
        }),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromPreviewJson({
          'shapes': <Object?>[],
          'connectors': [
            {'id': 'c1', 'source': 'a'},
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromPreviewJson({
          'shapes': <Object?>[],
          'connectors': [
            {'source': 'a', 'target': 'b', 'connector_type': 99},
          ],
        }),
        throwsFormatException,
      );
    });
  });

  group('DiagramPreview.fromReactFlowJson', () {
    test('parses nested React Flow position/data and measured dimensions', () {
      final preview = DiagramPreview.fromReactFlowJson({
        'nodes': [
          {
            'id': 'node-1',
            'type': 'customService',
            'position': {'x': 120, 'y': 80},
            'data': {
              'label': 'Auth Service',
              'shapeType': 'rounded',
              'color': '#3B82F6',
            },
            'width': 180,
            'height': 70,
          },
          {
            'id': 'node-2',
            'type': 'diamond',
            'position': {'x': 360, 'y': 90},
            'data': {'label': 'Valid Token?'},
            'measured': {'width': 160, 'height': 90},
            'style': {'backgroundColor': 'rgb(245, 158, 11)'},
          },
        ],
        'edges': [
          {
            'id': 'edge-1',
            'source': 'node-1',
            'target': 'node-2',
            'type': 'smoothstep',
            'style': {'stroke': '#22C55E'},
          },
          {'source': 'node-2', 'target': 'node-1', 'type': 'line'},
        ],
      });

      expect(preview.shapes, hasLength(2));
      expect(preview.shapes[0].id, 'node-1');
      expect(preview.shapes[0].x, 120.0);
      expect(preview.shapes[0].y, 80.0);
      expect(preview.shapes[0].width, 180.0);
      expect(preview.shapes[0].height, 70.0);
      expect(preview.shapes[0].shapeType, DiagramShapeType.rounded);
      expect(preview.shapes[0].label, 'Auth Service');
      expect(preview.shapes[0].color, '#3B82F6');

      expect(preview.shapes[1].width, 160.0);
      expect(preview.shapes[1].height, 90.0);
      expect(preview.shapes[1].shapeType, DiagramShapeType.diamond);
      expect(preview.shapes[1].label, 'Valid Token?');
      expect(preview.shapes[1].color, 'rgb(245, 158, 11)');

      expect(preview.connectors, hasLength(2));
      expect(preview.connectors[0].id, 'edge-1');
      expect(preview.connectors[0].connectorType, DiagramConnectorType.arrow);
      expect(preview.connectors[0].color, '#22C55E');
      expect(preview.connectors[1].id, 'node-2->node-1');
      expect(preview.connectors[1].connectorType, DiagramConnectorType.line);
    });

    test('falls back to top-level x/y/label/name and 140x60 defaults', () {
      final preview = DiagramPreview.fromReactFlowJson({
        'nodes': [
          {
            'id': 'flat-1',
            'x': 25,
            'y': 45,
            'label': 'Top Label',
            'type': 'oval',
          },
          {
            'id': 'flat-2',
            'position': <String, Object?>{},
            'x': 200,
            'y': 45,
            'name': 'Named Fallback',
            'style': {'borderColor': '#F59E0B'},
          },
          {
            'id': 'flat-3',
            'x': 350,
            'y': 45,
            'style': {'background': '#10B981'},
          },
        ],
      });

      expect(preview.shapes, hasLength(3));
      expect(preview.shapes[0].x, 25.0);
      expect(preview.shapes[0].y, 45.0);
      expect(preview.shapes[0].width, 140.0);
      expect(preview.shapes[0].height, 60.0);
      expect(preview.shapes[0].label, 'Top Label');
      expect(preview.shapes[0].shapeType, DiagramShapeType.ellipse);

      expect(preview.shapes[1].x, 200.0);
      expect(preview.shapes[1].y, 45.0);
      expect(preview.shapes[1].label, 'Named Fallback');
      expect(preview.shapes[1].shapeType, DiagramShapeType.rectangle);
      expect(preview.shapes[1].color, '#F59E0B');
      expect(preview.shapes[2].color, '#10B981');
      expect(preview.connectors, isEmpty);
    });

    test('unwraps content and canvas_data wrappers', () {
      final fromContent = DiagramPreview.fromReactFlowJson({
        'id': 'd1',
        'content': {
          'nodes': [
            {
              'id': 'a',
              'position': {'x': 1, 'y': 2},
              'data': {'label': 'From Content'},
            },
          ],
          'edges': <Object?>[],
        },
      });
      final fromCanvasData = DiagramPreview.fromReactFlowJson({
        'id': 's1',
        'canvas_data': {
          'nodes': [
            {
              'id': 'b',
              'position': {'x': 3, 'y': 4},
              'data': {'label': 'From Canvas Data'},
            },
          ],
          'edges': <Object?>[],
        },
      });

      expect(fromContent.shapes.single.label, 'From Content');
      expect(fromCanvasData.shapes.single.label, 'From Canvas Data');
    });

    test('throws FormatException on invalid React Flow payloads', () {
      expect(() => DiagramPreview.fromReactFlowJson({}), throwsFormatException);
      expect(
        () => DiagramPreview.fromReactFlowJson({'content': 'bad'}),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromReactFlowJson({'canvas_data': 123}),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromReactFlowJson({'nodes': 'bad'}),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromReactFlowJson({
          'nodes': [
            {'id': 'n1', 'position': 'bad'},
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromReactFlowJson({
          'nodes': [
            {'id': 'n1', 'data': 'bad'},
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => DiagramPreview.fromReactFlowJson({
          'nodes': [
            {
              'id': 'n1',
              'data': {'label': 123},
            },
          ],
        }),
        throwsFormatException,
      );
    });
  });

  group('FlowStageNode', () {
    test('fromJson parses snake_case and camelCase stage fields', () {
      final snakeStage = FlowStageNode.fromJson({
        'id': 'stage-prod',
        'stage_order': 3,
        'display_name': 'Production',
        'branch_name': 'main',
        'is_production': true,
        'require_approval': true,
        'auto_promote': false,
        'is_enabled': true,
      });

      expect(snakeStage.id, 'stage-prod');
      expect(snakeStage.stageOrder, 3);
      expect(snakeStage.displayName, 'Production');
      expect(snakeStage.branchName, 'main');
      expect(snakeStage.isProduction, isTrue);
      expect(snakeStage.requireApproval, isTrue);
      expect(snakeStage.autoPromote, isFalse);
      expect(snakeStage.isEnabled, isTrue);

      final camelStage = FlowStageNode.fromJson({
        'id': 42,
        'stageOrder': 1,
        'displayName': 'Alpha',
        'branchName': 'release/v1.0.X',
        'isProduction': false,
        'requireApproval': false,
        'autoPromote': true,
        'isEnabled': false,
      });

      expect(camelStage.id, '42');
      expect(camelStage.stageOrder, 1);
      expect(camelStage.displayName, 'Alpha');
      expect(camelStage.branchName, 'release/v1.0.X');
      expect(camelStage.autoPromote, isTrue);
      expect(camelStage.isEnabled, isFalse);
    });

    test('fromJson applies defaults for optional flags and branch', () {
      final stage = FlowStageNode.fromJson({
        'public_id': 'uuid-1',
        'order': 0,
        'name': 'Dev',
      });

      expect(stage.id, 'uuid-1');
      expect(stage.stageOrder, 0);
      expect(stage.displayName, 'Dev');
      expect(stage.branchName, isEmpty);
      expect(stage.isProduction, isFalse);
      expect(stage.requireApproval, isFalse);
      expect(stage.autoPromote, isFalse);
      expect(stage.isEnabled, isTrue);
    });

    test('sorts cleanly by stageOrder while preserving tie order', () {
      final stages = FlowStageNode.listFromJson([
        {
          'id': 's3',
          'stage_order': 3,
          'display_name': 'Prod',
          'is_production': true,
        },
        {'id': 's2b', 'stage_order': 2, 'display_name': 'Beta B'},
        {'id': 's1', 'stage_order': 1, 'display_name': 'Alpha'},
        {'id': 's2a', 'stage_order': 2, 'display_name': 'Beta A'},
      ]);

      expect(
        stages.map((s) => s.id).toList(),
        equals(['s1', 's2b', 's2a', 's3']),
      );

      final comparableSorted = List<FlowStageNode>.of(stages.reversed)..sort();
      expect(
        comparableSorted.map((s) => s.id).toList(),
        equals(['s1', 's2a', 's2b', 's3']),
      );
      final stageCopy = FlowStageNode(
        id: stages.first.id,
        stageOrder: stages.first.stageOrder,
        displayName: stages.first.displayName,
        branchName: stages.first.branchName,
        isProduction: stages.first.isProduction,
        requireApproval: stages.first.requireApproval,
        autoPromote: stages.first.autoPromote,
        isEnabled: stages.first.isEnabled,
      );
      expect(stages.first, equals(stageCopy));
      expect(stages.first, isNot(equals(stages.last)));
      expect(stages.first.hashCode, equals(stageCopy.hashCode));
    });

    test('throws FormatException on missing or invalid stage fields', () {
      expect(() => FlowStageNode.fromJson({}), throwsFormatException);
      expect(
        () => FlowStageNode.fromJson({'id': 's1', 'stage_order': 1}),
        throwsFormatException,
      );
      expect(
        () => FlowStageNode.fromJson({
          'id': 's1',
          'stage_order': 'one',
          'display_name': 'Alpha',
        }),
        throwsFormatException,
      );
      expect(
        () => FlowStageNode.fromJson({
          'id': 's1',
          'stage_order': 1,
          'display_name': '',
        }),
        throwsFormatException,
      );
      expect(
        () => FlowStageNode.fromJson({
          'id': 's1',
          'stage_order': 1,
          'display_name': 'Alpha',
          'is_production': 'yes',
        }),
        throwsFormatException,
      );
      expect(
        () => FlowStageNode.listFromJson(['invalid-entry']),
        throwsFormatException,
      );
    });
  });
}
