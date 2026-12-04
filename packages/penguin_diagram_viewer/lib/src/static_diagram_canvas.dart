import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'color_parser.dart';
import 'models.dart';

/// Read-only interactive diagram canvas supporting pan and pinch zoom.
///
/// Renders [preview] shapes and connectors auto-fitted inside available layout
/// constraints, or [EmptyView] with [emptyMessage] when [preview] has no shapes.
class StaticDiagramCanvas extends StatelessWidget {
  /// Creates a read-only interactive diagram canvas rendering [preview].
  ///
  /// Clamps zoom scaling between [minScale] and [maxScale], and renders
  /// [emptyMessage] via [EmptyView] when [preview] contains no shapes.
  const StaticDiagramCanvas({
    required this.preview,
    this.emptyMessage = 'No diagram elements to display',
    this.minScale = 0.25,
    this.maxScale = 4.0,
    super.key,
  }) : assert(minScale > 0),
       assert(maxScale >= minScale);

  /// Parsed diagram shapes and connectors to paint.
  final DiagramPreview preview;

  /// Message rendered inside [EmptyView] when [preview] has no shapes.
  final String emptyMessage;

  /// Minimum zoom scale allowed by [InteractiveViewer].
  final double minScale;

  /// Maximum zoom scale allowed by [InteractiveViewer].
  final double maxScale;

  @override
  Widget build(BuildContext context) {
    if (preview.shapes.isEmpty) {
      return EmptyView(message: emptyMessage);
    }

    final theme = Theme.of(context);
    final textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final labelStyle =
        theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12);

    return Semantics(
      label:
          'Diagram canvas with ${preview.shapes.length} '
          '${preview.shapes.length == 1 ? 'shape' : 'shapes'}',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.hasBoundedWidth
              ? constraints.maxWidth
              : 320.0;
          final height = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : 240.0;

          return ClipRect(
            child: InteractiveViewer(
              minScale: minScale,
              maxScale: maxScale,
              boundaryMargin: const EdgeInsets.all(64),
              child: SizedBox(
                width: width,
                height: height,
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size(width, height),
                    painter: DiagramPainter(
                      preview: preview,
                      colorScheme: theme.colorScheme,
                      labelStyle: labelStyle,
                      textDirection: textDirection,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Custom painter that scales, centers, and paints [DiagramPreview] elements.
///
/// Draws connectors and directional arrowheads underneath shapes, renders all
/// six [DiagramShapeType] primitives, and centers ellipsis-clipped labels.
class DiagramPainter extends CustomPainter {
  /// Creates a painter for [preview] using [colorScheme] and [labelStyle].
  const DiagramPainter({
    required this.preview,
    required this.colorScheme,
    required this.labelStyle,
    this.textDirection = TextDirection.ltr,
    this.padding = 24.0,
  });

  /// Diagram geometry to render.
  final DiagramPreview preview;

  /// Theme color scheme used for default shape fills, borders, and connectors.
  final ColorScheme colorScheme;

  /// Base text style applied to shape labels.
  final TextStyle labelStyle;

  /// Text direction used when laying out centered shape labels.
  final TextDirection textDirection;

  /// Viewport padding around the fitted diagram bounding box.
  final double padding;

  @override
  void paint(Canvas canvas, Size size) {
    if (preview.shapes.isEmpty || size.width <= 0 || size.height <= 0) {
      return;
    }

    final shapeRects = _layoutShapeRects(size);
    final shapeById = <String, DiagramShape>{
      for (final shape in preview.shapes) shape.id: shape,
    };

    for (final connector in preview.connectors) {
      final sourceRect = shapeRects[connector.source];
      final targetRect = shapeRects[connector.target];
      final targetShape = shapeById[connector.target];
      if (sourceRect == null || targetRect == null || targetShape == null) {
        continue;
      }
      _drawConnector(canvas, connector, sourceRect, targetRect, targetShape);
    }

    for (final shape in preview.shapes) {
      final rect = shapeRects[shape.id];
      if (rect != null) {
        _drawShape(canvas, shape, rect);
      }
    }
  }

  Map<String, Rect> _layoutShapeRects(Size size) {
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;

    for (final shape in preview.shapes) {
      final w = math.max(shape.width, 1.0);
      final h = math.max(shape.height, 1.0);
      minX = math.min(minX, shape.x);
      minY = math.min(minY, shape.y);
      maxX = math.max(maxX, shape.x + w);
      maxY = math.max(maxY, shape.y + h);
    }

    final contentW = math.max(maxX - minX, 1.0);
    final contentH = math.max(maxY - minY, 1.0);
    final effectivePadding = math.min(
      padding,
      math.min(size.width, size.height) * 0.1,
    );
    final availW = math.max(size.width - effectivePadding * 2.0, 1.0);
    final availH = math.max(size.height - effectivePadding * 2.0, 1.0);
    final scale = math.min(math.min(availW / contentW, availH / contentH), 2.0);

    final drawnW = contentW * scale;
    final drawnH = contentH * scale;
    final offsetX = (size.width - drawnW) / 2.0;
    final offsetY = (size.height - drawnH) / 2.0;

    return <String, Rect>{
      for (final shape in preview.shapes)
        shape.id: Rect.fromLTWH(
          offsetX + (shape.x - minX) * scale,
          offsetY + (shape.y - minY) * scale,
          math.max(shape.width, 1.0) * scale,
          math.max(shape.height, 1.0) * scale,
        ),
    };
  }

  void _drawConnector(
    Canvas canvas,
    DiagramConnector connector,
    Rect sourceRect,
    Rect targetRect,
    DiagramShape targetShape,
  ) {
    final start = sourceRect.center;
    final end = targetRect.center;
    final delta = end - start;
    final distance = delta.distance;
    if (distance < 1e-3) {
      return;
    }

    final strokeColor =
        parseDiagramColor(connector.color) ?? colorScheme.outline;
    final linePaint = Paint()
      ..color = strokeColor
      ..strokeWidth = 1.75
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(start, end, linePaint);

    if (connector.connectorType == DiagramConnectorType.arrow) {
      final tip = _targetEntryPoint(
        start,
        end,
        targetRect,
        targetShape.shapeType,
      );
      final angle = math.atan2(delta.dy, delta.dx);
      final arrowLength = math.min(10.0, math.max(4.0, distance * 0.35));
      const arrowSpread = 0.45;

      final p1 = Offset(
        tip.dx - arrowLength * math.cos(angle - arrowSpread),
        tip.dy - arrowLength * math.sin(angle - arrowSpread),
      );
      final p2 = Offset(
        tip.dx - arrowLength * math.cos(angle + arrowSpread),
        tip.dy - arrowLength * math.sin(angle + arrowSpread),
      );

      final arrowPath = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..close();

      final arrowPaint = Paint()
        ..color = strokeColor
        ..style = PaintingStyle.fill;
      canvas.drawPath(arrowPath, arrowPaint);
    }
  }

  Offset _targetEntryPoint(
    Offset start,
    Offset end,
    Rect targetRect,
    DiagramShapeType shapeType,
  ) {
    if (targetRect.contains(start)) {
      return Offset.lerp(start, end, 0.5) ?? end;
    }
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final rx = targetRect.width / 2.0;
    final ry = targetRect.height / 2.0;

    switch (shapeType) {
      case DiagramShapeType.circle:
        final radius = math.min(rx, ry);
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist > radius && dist > 1e-6) {
          final scale = (dist - radius) / dist;
          return Offset(start.dx + dx * scale, start.dy + dy * scale);
        }
        return end;
      case DiagramShapeType.ellipse:
        if (rx > 0 && ry > 0) {
          final norm = math.sqrt((dx / rx) * (dx / rx) + (dy / ry) * (dy / ry));
          if (norm > 1.0) {
            final t = 1.0 - (1.0 / norm);
            return Offset(start.dx + dx * t, start.dy + dy * t);
          }
        }
        return end;
      case DiagramShapeType.diamond:
        if (rx > 0 && ry > 0) {
          final l1 = (dx.abs() / rx) + (dy.abs() / ry);
          if (l1 > 1.0) {
            final t = 1.0 - (1.0 / l1);
            return Offset(start.dx + dx * t, start.dy + dy * t);
          }
        }
        return end;
      case DiagramShapeType.rectangle:
      case DiagramShapeType.rounded:
      case DiagramShapeType.text:
        return _rectEntryPoint(start, end, targetRect);
    }
  }

  Offset _rectEntryPoint(Offset start, Offset end, Rect targetRect) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    var bestT = 1.0;

    void checkVerticalEdge(double edgeX) {
      if (dx.abs() < 1e-6) {
        return;
      }
      final t = (edgeX - start.dx) / dx;
      if (t >= 0.0 && t <= 1.0 && t < bestT) {
        final y = start.dy + t * dy;
        if (y >= targetRect.top - 0.5 && y <= targetRect.bottom + 0.5) {
          bestT = t;
        }
      }
    }

    void checkHorizontalEdge(double edgeY) {
      if (dy.abs() < 1e-6) {
        return;
      }
      final t = (edgeY - start.dy) / dy;
      if (t >= 0.0 && t <= 1.0 && t < bestT) {
        final x = start.dx + t * dx;
        if (x >= targetRect.left - 0.5 && x <= targetRect.right + 0.5) {
          bestT = t;
        }
      }
    }

    checkVerticalEdge(targetRect.left);
    checkVerticalEdge(targetRect.right);
    checkHorizontalEdge(targetRect.top);
    checkHorizontalEdge(targetRect.bottom);

    return Offset(start.dx + bestT * dx, start.dy + bestT * dy);
  }

  void _drawShape(Canvas canvas, DiagramShape shape, Rect rect) {
    final parsedColor = parseDiagramColor(shape.color);

    if (shape.shapeType == DiagramShapeType.text) {
      final textColor = parsedColor ?? colorScheme.onSurface;
      _drawCenteredLabel(
        canvas,
        shape.label,
        rect,
        textColor: textColor,
        maxWidth: math.max(rect.width, 0.0),
      );
      return;
    }

    final fillColor = parsedColor ?? colorScheme.surfaceContainerHigh;
    final borderColor = parsedColor == null
        ? colorScheme.primary
        : colorScheme.outline;
    final textColor = _contrastTextColor(parsedColor, fillColor);

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = borderColor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    switch (shape.shapeType) {
      case DiagramShapeType.rectangle:
        canvas.drawRect(rect, fillPaint);
        canvas.drawRect(rect, strokePaint);
      case DiagramShapeType.rounded:
        final cornerRadius = math.min(
          12.0,
          math.min(rect.width, rect.height) * 0.25,
        );
        final rrect = RRect.fromRectAndRadius(
          rect,
          Radius.circular(cornerRadius),
        );
        canvas.drawRRect(rrect, fillPaint);
        canvas.drawRRect(rrect, strokePaint);
      case DiagramShapeType.circle:
        final radius = math.min(rect.width, rect.height) / 2.0;
        canvas.drawCircle(rect.center, radius, fillPaint);
        canvas.drawCircle(rect.center, radius, strokePaint);
      case DiagramShapeType.ellipse:
        canvas.drawOval(rect, fillPaint);
        canvas.drawOval(rect, strokePaint);
      case DiagramShapeType.diamond:
        final path = Path()
          ..moveTo(rect.center.dx, rect.top)
          ..lineTo(rect.right, rect.center.dy)
          ..lineTo(rect.center.dx, rect.bottom)
          ..lineTo(rect.left, rect.center.dy)
          ..close();
        canvas.drawPath(path, fillPaint);
        canvas.drawPath(path, strokePaint);
      case DiagramShapeType.text:
        break;
    }

    final maxLabelWidth = switch (shape.shapeType) {
      DiagramShapeType.diamond => rect.width * 0.62,
      DiagramShapeType.circle => math.min(rect.width, rect.height) * 0.78,
      _ => math.max(rect.width - 12.0, rect.width * 0.75),
    };
    _drawCenteredLabel(
      canvas,
      shape.label,
      rect,
      textColor: textColor,
      maxWidth: maxLabelWidth,
    );
  }

  Color _contrastTextColor(Color? parsedColor, Color fillColor) {
    if (parsedColor == null || parsedColor.a < 0.35) {
      return colorScheme.onSurface;
    }
    return ThemeData.estimateBrightnessForColor(fillColor) == Brightness.dark
        ? Colors.white
        : Colors.black;
  }

  void _drawCenteredLabel(
    Canvas canvas,
    String label,
    Rect rect, {
    required Color textColor,
    required double maxWidth,
  }) {
    if (label.isEmpty || maxWidth <= 2.0) {
      return;
    }

    final baseFontSize = labelStyle.fontSize ?? 12.0;
    final scaledFontSize = math.min(
      baseFontSize,
      math.max(8.0, rect.height * 0.4),
    );
    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: labelStyle.copyWith(color: textColor, fontSize: scaledFontSize),
      ),
      textAlign: TextAlign.center,
      textDirection: textDirection,
      maxLines: 2,
      ellipsis: '...',
    )..layout(maxWidth: maxWidth);

    final offset = Offset(
      rect.center.dx - textPainter.width / 2.0,
      rect.center.dy - textPainter.height / 2.0,
    );
    textPainter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant DiagramPainter oldDelegate) =>
      preview != oldDelegate.preview ||
      colorScheme != oldDelegate.colorScheme ||
      labelStyle != oldDelegate.labelStyle ||
      textDirection != oldDelegate.textDirection ||
      padding != oldDelegate.padding;
}
