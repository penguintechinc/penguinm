import 'package:flutter/foundation.dart';

/// Visual primitive kinds supported by [DiagramShape] and [StaticDiagramCanvas].
///
/// Maps both Elder preview shape names and React Flow node types onto the
/// canonical shape renderers.
enum DiagramShapeType {
  /// Standard sharp-cornered rectangular node.
  rectangle,

  /// Rectangular node rendered with rounded corners.
  rounded,

  /// Circular node fitted inside the shape bounding box.
  circle,

  /// Elliptical node filling the shape bounding box.
  ellipse,

  /// Four-point diamond node touching each edge midpoint.
  diamond,

  /// Borderless text annotation node without background fill.
  text;

  /// Parses a serialized shape type string into a [DiagramShapeType].
  ///
  /// Defaults to [DiagramShapeType.rectangle] when [raw] is `null` or a custom
  /// React Flow node type, and throws a [FormatException] when [raw] is not a
  /// [String].
  static DiagramShapeType fromJson(Object? raw) {
    if (raw == null) {
      return DiagramShapeType.rectangle;
    }
    if (raw is! String) {
      throw const FormatException('Expected shape type to be a String');
    }
    return switch (raw.trim().toLowerCase()) {
      'rectangle' || 'rect' || 'box' || 'square' => DiagramShapeType.rectangle,
      'rounded' ||
      'round' ||
      'rounded_rectangle' ||
      'rounded-rectangle' ||
      'roundedrectangle' ||
      'pill' => DiagramShapeType.rounded,
      'circle' => DiagramShapeType.circle,
      'ellipse' || 'oval' => DiagramShapeType.ellipse,
      'diamond' || 'decision' || 'rhombus' => DiagramShapeType.diamond,
      'text' || 'label' || 'annotation' => DiagramShapeType.text,
      _ => DiagramShapeType.rectangle,
    };
  }
}

/// Visual line styles supported by [DiagramConnector].
///
/// Controls whether a connector draws a directional arrowhead toward its
/// target shape or an undirected line.
enum DiagramConnectorType {
  /// Directed connector rendered with a target arrowhead.
  arrow,

  /// Undirected straight connector line without an arrowhead.
  line;

  /// Parses a serialized connector type string into a [DiagramConnectorType].
  ///
  /// Defaults to [DiagramConnectorType.arrow] when [raw] is `null` or a
  /// React Flow directed edge type, and throws a [FormatException] when [raw]
  /// is not a [String].
  static DiagramConnectorType fromJson(Object? raw) {
    if (raw == null) {
      return DiagramConnectorType.arrow;
    }
    if (raw is! String) {
      throw const FormatException('Expected connector type to be a String');
    }
    return switch (raw.trim().toLowerCase()) {
      'line' || 'undirected' => DiagramConnectorType.line,
      _ => DiagramConnectorType.arrow,
    };
  }
}

/// A single positioned node or text element within a [DiagramPreview].
///
/// Coordinates and dimensions are expressed in diagram canvas units and
/// auto-scaled into the viewport by [StaticDiagramCanvas].
@immutable
class DiagramShape {
  /// Creates a diagram shape with its bounds, [shapeType], and optional text
  /// or color styling.
  const DiagramShape({
    required this.id,
    required this.x,
    required this.y,
    this.width = 140,
    this.height = 60,
    this.shapeType = DiagramShapeType.rectangle,
    this.label = '',
    this.color,
  });

  /// Parses an Elder `preview.shapes[]` item JSON object into a [DiagramShape].
  ///
  /// Throws a [FormatException] if `id` is missing/empty or any typed field
  /// has an invalid JSON value.
  factory DiagramShape.fromPreviewJson(Map<String, dynamic> json) {
    final id = _requireNonEmptyString(json, 'id');
    final x = _optionalDouble(json['x'], 'x') ?? 0.0;
    final y = _optionalDouble(json['y'], 'y') ?? 0.0;
    final width = _optionalNonNegativeDouble(json['width'], 'width') ?? 140.0;
    final height = _optionalNonNegativeDouble(json['height'], 'height') ?? 60.0;
    final shapeType = DiagramShapeType.fromJson(
      json['shape_type'] ?? json['shapeType'] ?? json['type'],
    );
    final label =
        _optionalString(
          json['label'] ?? json['name'] ?? json['text'],
          'label',
        ) ??
        '';
    final color = _optionalTrimmedString(
      json['color'] ?? json['fill'] ?? json['backgroundColor'],
      'color',
    );

    return DiagramShape(
      id: id,
      x: x,
      y: y,
      width: width,
      height: height,
      shapeType: shapeType,
      label: label,
      color: color,
    );
  }

  /// Parses a React Flow `nodes[]` entry into a [DiagramShape].
  ///
  /// Reads `node['position']['x'|'y']` and `node['data']['label']` first,
  /// falling back to top-level `x`, `y`, `label`, and `name`, and defaulting
  /// dimensions to `140x60`.
  factory DiagramShape.fromReactFlowNodeJson(Map<String, dynamic> json) {
    final id = _requireNonEmptyString(json, 'id');
    final position = _optionalMap(json['position'], 'position');
    final data = _optionalMap(json['data'], 'data');
    final style = _optionalMap(json['style'], 'style');
    final measured = _optionalMap(json['measured'], 'measured');

    final x = _optionalDouble(position?['x'] ?? json['x'], 'x') ?? 0.0;
    final y = _optionalDouble(position?['y'] ?? json['y'], 'y') ?? 0.0;
    final width =
        _optionalNonNegativeDouble(
          json['width'] ?? measured?['width'],
          'width',
        ) ??
        140.0;
    final height =
        _optionalNonNegativeDouble(
          json['height'] ?? measured?['height'],
          'height',
        ) ??
        60.0;

    final shapeType = DiagramShapeType.fromJson(
      data?['shapeType'] ??
          data?['shape_type'] ??
          data?['shape'] ??
          json['shapeType'] ??
          json['shape_type'] ??
          json['type'],
    );
    final label =
        _optionalString(
          data?['label'] ?? json['label'] ?? json['name'] ?? data?['name'],
          'label',
        ) ??
        '';
    final color = _optionalTrimmedString(
      data?['color'] ??
          json['color'] ??
          style?['backgroundColor'] ??
          style?['background'] ??
          style?['borderColor'],
      'color',
    );

    return DiagramShape(
      id: id,
      x: x,
      y: y,
      width: width,
      height: height,
      shapeType: shapeType,
      label: label,
      color: color,
    );
  }

  /// Unique identifier of this shape inside the diagram.
  final String id;

  /// Horizontal top-left coordinate in diagram units.
  final double x;

  /// Vertical top-left coordinate in diagram units.
  final double y;

  /// Width of the shape bounding box in diagram units.
  final double width;

  /// Height of the shape bounding box in diagram units.
  final double height;

  /// Visual primitive used when rendering this shape.
  final DiagramShapeType shapeType;

  /// Text label rendered centered within the shape, or empty when unlabeled.
  final String label;

  /// Optional raw CSS color string (`#RGB`, `#RRGGBB`, `#AARRGGBB`, `rgb`, `rgba`).
  final String? color;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiagramShape &&
          other.id == id &&
          other.x == x &&
          other.y == y &&
          other.width == width &&
          other.height == height &&
          other.shapeType == shapeType &&
          other.label == label &&
          other.color == color;

  @override
  int get hashCode =>
      Object.hash(id, x, y, width, height, shapeType, label, color);
}

/// An edge or connector linking two shapes inside a [DiagramPreview].
///
/// References shapes by [source] and [target] identifiers; connectors pointing
/// to missing shapes are skipped gracefully during painting.
@immutable
class DiagramConnector {
  /// Creates a connector linking [source] to [target].
  const DiagramConnector({
    required this.id,
    required this.source,
    required this.target,
    this.connectorType = DiagramConnectorType.arrow,
    this.color,
  });

  /// Parses an Elder `preview.connectors[]` item JSON object.
  ///
  /// Throws a [FormatException] if `source` or `target` is missing/empty or
  /// any field has an unexpected type.
  factory DiagramConnector.fromPreviewJson(Map<String, dynamic> json) {
    final source = _requireNonEmptyString(json, 'source');
    final target = _requireNonEmptyString(json, 'target');
    final id = _optionalTrimmedString(json['id'], 'id') ?? '$source->$target';
    final connectorType = DiagramConnectorType.fromJson(
      json['connector_type'] ?? json['connectorType'] ?? json['type'],
    );
    final color = _optionalTrimmedString(json['color'], 'color');

    return DiagramConnector(
      id: id,
      source: source,
      target: target,
      connectorType: connectorType,
      color: color,
    );
  }

  /// Parses a React Flow `edges[]` item JSON object.
  ///
  /// Reads `edge['source']` and `edge['target']`, synthesizing `source->target`
  /// when `id` is omitted, and throws a [FormatException] on invalid types.
  factory DiagramConnector.fromReactFlowEdgeJson(Map<String, dynamic> json) {
    final source = _requireNonEmptyString(json, 'source');
    final target = _requireNonEmptyString(json, 'target');
    final id = _optionalTrimmedString(json['id'], 'id') ?? '$source->$target';
    final style = _optionalMap(json['style'], 'style');
    final connectorType = DiagramConnectorType.fromJson(
      json['connector_type'] ?? json['connectorType'] ?? json['type'],
    );
    final color = _optionalTrimmedString(
      json['color'] ?? style?['stroke'],
      'color',
    );

    return DiagramConnector(
      id: id,
      source: source,
      target: target,
      connectorType: connectorType,
      color: color,
    );
  }

  /// Unique identifier of this connector.
  final String id;

  /// Identifier of the originating [DiagramShape].
  final String source;

  /// Identifier of the destination [DiagramShape].
  final String target;

  /// Visual line style rendered for this connector.
  final DiagramConnectorType connectorType;

  /// Optional raw CSS color string for the connector stroke.
  final String? color;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiagramConnector &&
          other.id == id &&
          other.source == source &&
          other.target == target &&
          other.connectorType == connectorType &&
          other.color == color;

  @override
  int get hashCode => Object.hash(id, source, target, connectorType, color);
}

/// Complete diagram geometry parsed from Elder preview or React Flow JSON.
///
/// Consumed directly by [StaticDiagramCanvas] for read-only pan/zoom display.
@immutable
class DiagramPreview {
  /// Creates a diagram preview from [shapes] and optional [connectors].
  const DiagramPreview({required this.shapes, this.connectors = const []});

  /// Parses Elder `GET /api/v1/diagrams` `preview: {shapes, connectors}` JSON.
  ///
  /// Accepts either the `{shapes, connectors}` map directly or an enclosing
  /// diagram summary containing a `preview` object, throwing a [FormatException]
  /// when `shapes` is missing or malformed.
  factory DiagramPreview.fromPreviewJson(Map<String, dynamic> json) {
    final Map<String, dynamic> previewMap;
    if (json.containsKey('preview') && json['preview'] != null) {
      previewMap = _requireMap(json['preview'], 'preview');
    } else {
      previewMap = json;
    }

    final rawShapes = _requireList(previewMap['shapes'], 'shapes');
    final rawConnectors =
        _optionalList(previewMap['connectors'], 'connectors') ??
        const <Object?>[];

    final shapes = <DiagramShape>[];
    for (var i = 0; i < rawShapes.length; i++) {
      final item = _asStringKeyedMap(rawShapes[i], 'shapes[$i]');
      shapes.add(DiagramShape.fromPreviewJson(item));
    }

    final connectors = <DiagramConnector>[];
    for (var i = 0; i < rawConnectors.length; i++) {
      final item = _asStringKeyedMap(rawConnectors[i], 'connectors[$i]');
      connectors.add(DiagramConnector.fromPreviewJson(item));
    }

    return DiagramPreview(
      shapes: List<DiagramShape>.unmodifiable(shapes),
      connectors: List<DiagramConnector>.unmodifiable(connectors),
    );
  }

  /// Parses React Flow `{nodes, edges}` JSON from Elder diagram `content` or
  /// stream `canvas_data` payloads.
  ///
  /// Accepts `{nodes, edges}` directly or wrapped under `content` or
  /// `canvas_data`, throwing a [FormatException] when `nodes` is missing or
  /// malformed.
  factory DiagramPreview.fromReactFlowJson(Map<String, dynamic> json) {
    final Map<String, dynamic> flowMap;
    if (json.containsKey('nodes')) {
      flowMap = json;
    } else if (json['content'] != null) {
      flowMap = _requireMap(json['content'], 'content');
    } else if (json['canvas_data'] != null) {
      flowMap = _requireMap(json['canvas_data'], 'canvas_data');
    } else {
      throw const FormatException('Missing "nodes" list in React Flow JSON');
    }

    final rawNodes = _requireList(flowMap['nodes'], 'nodes');
    final rawEdges =
        _optionalList(flowMap['edges'], 'edges') ?? const <Object?>[];

    final shapes = <DiagramShape>[];
    for (var i = 0; i < rawNodes.length; i++) {
      final item = _asStringKeyedMap(rawNodes[i], 'nodes[$i]');
      shapes.add(DiagramShape.fromReactFlowNodeJson(item));
    }

    final connectors = <DiagramConnector>[];
    for (var i = 0; i < rawEdges.length; i++) {
      final item = _asStringKeyedMap(rawEdges[i], 'edges[$i]');
      connectors.add(DiagramConnector.fromReactFlowEdgeJson(item));
    }

    return DiagramPreview(
      shapes: List<DiagramShape>.unmodifiable(shapes),
      connectors: List<DiagramConnector>.unmodifiable(connectors),
    );
  }

  /// Positioned shapes displayed on the canvas.
  final List<DiagramShape> shapes;

  /// Edges connecting pairs of [shapes].
  final List<DiagramConnector> connectors;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiagramPreview &&
          listEquals(other.shapes, shapes) &&
          listEquals(other.connectors, connectors);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(shapes), Object.hashAll(connectors));
}

/// Release stream stage metadata rendered by [StaticStagePipelineView].
///
/// Implements [Comparable] so stage collections sort deterministically by
/// [stageOrder] (with [id] as a tie-breaker).
@immutable
class FlowStageNode implements Comparable<FlowStageNode> {
  /// Creates a pipeline stage node with ordering, branch, and policy flags.
  const FlowStageNode({
    required this.id,
    required this.stageOrder,
    required this.displayName,
    this.branchName = '',
    this.isProduction = false,
    this.requireApproval = false,
    this.autoPromote = false,
    this.isEnabled = true,
  });

  /// Parses an Elder stream stage JSON object into a [FlowStageNode].
  ///
  /// Accepts both `snake_case` and `camelCase` keys and throws a
  /// [FormatException] when required fields (`id`, `stage_order`,
  /// `display_name`) are missing or have invalid types.
  factory FlowStageNode.fromJson(Map<String, dynamic> json) {
    final id = _requireIdString(json['public_id'] ?? json['id'], 'id');
    final stageOrder = _requireInt(
      json['stage_order'] ?? json['stageOrder'] ?? json['order'],
      'stage_order',
    );
    final displayName = _requireNonEmptyStringFromKeys(json, const [
      'display_name',
      'displayName',
      'name',
    ], 'display_name');
    final branchName =
        _optionalString(
          json['branch_name'] ?? json['branchName'] ?? json['branch'],
          'branch_name',
        ) ??
        '';
    final isProduction =
        _optionalBool(
          json['is_production'] ?? json['isProduction'],
          'is_production',
        ) ??
        false;
    final requireApproval =
        _optionalBool(
          json['require_approval'] ?? json['requireApproval'],
          'require_approval',
        ) ??
        false;
    final autoPromote =
        _optionalBool(
          json['auto_promote'] ?? json['autoPromote'],
          'auto_promote',
        ) ??
        false;
    final isEnabled =
        _optionalBool(json['is_enabled'] ?? json['isEnabled'], 'is_enabled') ??
        true;

    return FlowStageNode(
      id: id,
      stageOrder: stageOrder,
      displayName: displayName,
      branchName: branchName,
      isProduction: isProduction,
      requireApproval: requireApproval,
      autoPromote: autoPromote,
      isEnabled: isEnabled,
    );
  }

  /// Parses a JSON array of stage objects and returns them stably sorted by
  /// [stageOrder].
  ///
  /// Throws a [FormatException] if any element is not a valid JSON object or
  /// fails [FlowStageNode.fromJson] validation.
  static List<FlowStageNode> listFromJson(List<Object?> rawStages) {
    final parsed = <FlowStageNode>[];
    for (var i = 0; i < rawStages.length; i++) {
      final item = _asStringKeyedMap(rawStages[i], 'stages[$i]');
      parsed.add(FlowStageNode.fromJson(item));
    }
    return sortStages(parsed);
  }

  /// Returns a new unmodifiable list of [stages] stably sorted by [stageOrder].
  ///
  /// Preserves input order when two stages share the same [stageOrder] without
  /// mutating the caller's iterable.
  static List<FlowStageNode> sortStages(Iterable<FlowStageNode> stages) {
    final indexed = stages.indexed.toList()
      ..sort((a, b) {
        final orderCompare = a.$2.stageOrder.compareTo(b.$2.stageOrder);
        if (orderCompare != 0) {
          return orderCompare;
        }
        return a.$1.compareTo(b.$1);
      });
    return List<FlowStageNode>.unmodifiable([
      for (final entry in indexed) entry.$2,
    ]);
  }

  /// Unique identifier of this stage node.
  final String id;

  /// One-based or zero-based ordinal position along the release pipeline.
  final int stageOrder;

  /// Human-readable name shown on the stage card.
  final String displayName;

  /// Git branch associated with this stage, or empty when unassigned.
  final String branchName;

  /// Whether this stage represents a production deployment target.
  final bool isProduction;

  /// Whether promotion into this stage requires explicit human approval.
  final bool requireApproval;

  /// Whether eligible builds promote automatically into this stage.
  final bool autoPromote;

  /// Whether this stage is currently active in the stream pipeline.
  final bool isEnabled;

  @override
  int compareTo(FlowStageNode other) {
    final orderCompare = stageOrder.compareTo(other.stageOrder);
    if (orderCompare != 0) {
      return orderCompare;
    }
    return id.compareTo(other.id);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FlowStageNode &&
          other.id == id &&
          other.stageOrder == stageOrder &&
          other.displayName == displayName &&
          other.branchName == branchName &&
          other.isProduction == isProduction &&
          other.requireApproval == requireApproval &&
          other.autoPromote == autoPromote &&
          other.isEnabled == isEnabled;

  @override
  int get hashCode => Object.hash(
    id,
    stageOrder,
    displayName,
    branchName,
    isProduction,
    requireApproval,
    autoPromote,
    isEnabled,
  );
}

Map<String, dynamic> _asStringKeyedMap(Object? raw, String field) {
  if (raw is Map<String, dynamic>) {
    return raw;
  }
  if (raw is Map<Object?, Object?>) {
    final typed = <String, dynamic>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) {
        throw FormatException('Expected string keys in $field');
      }
      typed[key] = entry.value;
    }
    return typed;
  }
  throw FormatException('Expected $field to be a JSON object');
}

Map<String, dynamic> _requireMap(Object? raw, String field) =>
    _asStringKeyedMap(raw, field);

Map<String, dynamic>? _optionalMap(Object? raw, String field) {
  if (raw == null) {
    return null;
  }
  return _asStringKeyedMap(raw, field);
}

List<Object?> _requireList(Object? raw, String field) {
  if (raw is List<Object?>) {
    return raw;
  }
  throw FormatException('Expected "$field" to be a List');
}

List<Object?>? _optionalList(Object? raw, String field) {
  if (raw == null) {
    return null;
  }
  return _requireList(raw, field);
}

String _requireNonEmptyString(Map<String, dynamic> json, String key) {
  final Object? raw = json[key];
  if (raw is String && raw.trim().isNotEmpty) {
    return raw;
  }
  throw FormatException('Missing or invalid non-empty string field: $key');
}

String _requireNonEmptyStringFromKeys(
  Map<String, dynamic> json,
  List<String> keys,
  String fieldLabel,
) {
  for (final key in keys) {
    final Object? raw = json[key];
    if (raw != null) {
      if (raw is String && raw.trim().isNotEmpty) {
        return raw;
      }
      throw FormatException('Invalid non-empty string field: $fieldLabel');
    }
  }
  throw FormatException('Missing required string field: $fieldLabel');
}

String _requireIdString(Object? raw, String field) {
  if (raw is String && raw.trim().isNotEmpty) {
    return raw;
  }
  if (raw is int) {
    return raw.toString();
  }
  throw FormatException('Missing or invalid id field: $field');
}

String? _optionalString(Object? raw, String field) {
  if (raw == null) {
    return null;
  }
  if (raw is String) {
    return raw;
  }
  throw FormatException('Expected "$field" to be a String');
}

String? _optionalTrimmedString(Object? raw, String field) {
  final value = _optionalString(raw, field);
  if (value == null) {
    return null;
  }
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int _requireInt(Object? raw, String field) {
  if (raw is int) {
    return raw;
  }
  throw FormatException('Missing or invalid integer field: $field');
}

double? _optionalDouble(Object? raw, String field) {
  if (raw == null) {
    return null;
  }
  if (raw is num && raw.isFinite) {
    return raw.toDouble();
  }
  throw FormatException('Expected "$field" to be a finite number');
}

double? _optionalNonNegativeDouble(Object? raw, String field) {
  final value = _optionalDouble(raw, field);
  if (value == null) {
    return null;
  }
  if (value < 0) {
    throw FormatException('Expected "$field" to be non-negative');
  }
  return value;
}

bool? _optionalBool(Object? raw, String field) {
  if (raw == null) {
    return null;
  }
  if (raw is bool) {
    return raw;
  }
  throw FormatException('Expected "$field" to be a boolean');
}
