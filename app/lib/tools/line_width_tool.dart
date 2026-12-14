import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter/rendering.dart' show MouseCursor, SystemMouseCursors;

import '../core/geometry/vec.dart';
import '../core/model/drawing.dart';
import '../core/model/shape.dart';
import '../core/ops/hit_test.dart';
import '../core/ops/shape_ops.dart';
import '../editor/tool.dart';
import 'tool_base.dart';

/// Moho's Line Width tool (W): drag a stroke's point sideways to change
/// the line width there (right widens, left narrows). Dragging a point of
/// a vertex selection changes every selected point by the same amount;
/// ⌥-click resets the width. Older pressure strokes turn into editable
/// paths on first touch.
class LineWidthTool extends BaseTool {
  LineWidthTool(super.editor);

  @override
  ToolId get id => ToolId.lineWidth;

  @override
  MouseCursor get cursor => SystemMouseCursors.resizeLeftRight;

  /// Screen pixels within which a point can be grabbed.
  static const grabPx = 12.0;

  /// Stroke diameter change (screen pixels) per pixel of drag.
  static const sensitivity = 0.5;

  SegRef? _hover;
  int? _hoverShape;

  // Active drag.
  SegRef? _grab;
  double _startX = 0;
  Drawing? _base;
  Set<SegRef> _targets = const {};

  @override
  bool get busy => _grab != null;

  /// The nearest stroked point to [stage] within [grabPx], if any.
  SegRef? pointAt(Vec stage) {
    final d = doc.activeDrawing;
    final local = toLocal(stage);
    final tol = localTol(px(grabPx));
    SegRef? best;
    var bestD = tol;
    for (var i = d.shapes.length - 1; i >= 0; i--) {
      final s = d.shapes[i];
      final ok = switch (s) {
        PathShape() => s.hasStroke,
        PressureStroke() => true,
        _ => false,
      };
      if (!ok) continue;
      final v = shapeVertices(s);
      for (var sp = 0; sp < v.length; sp++) {
        for (var k = 0; k < v[sp].length; k++) {
          final dist = v[sp][k].point.distanceTo(local);
          if (dist < bestD) {
            bestD = dist;
            best = (shape: i, subpath: sp, segment: k);
          }
        }
      }
    }
    return best;
  }

  @override
  void onHover(ToolPointer p) {
    final h = pointAt(p.stage);
    final shape =
        h?.shape ??
        hitTest(doc.activeDrawing, toLocal(p.stage), localTol(px(selectTolerancePx)))?.index;
    if (h != _hover || shape != _hoverShape) {
      _hover = h;
      _hoverShape = shape;
      editor.repaintOverlay();
    }
  }

  @override
  void onExit() {
    if (_grab != null) return;
    _hover = null;
    _hoverShape = null;
  }

  @override
  void onDown(ToolPointer p) {
    _grab = null;
    if (editableVectorLayer(doc) == null) return;
    final hit = pointAt(p.stage);
    if (hit == null) return;
    beginGesture();
    var d = doc.activeDrawing;
    // Points of the vertex selection move together (same shape kinds).
    final selected = selectedSegs;
    var targets = selected.contains(hit) ? selected : {hit};
    targets = {
      for (final r in targets)
        if (r.shape < d.shapes.length && d.shapes[r.shape] is! RasterShape) r,
    };
    // Pressure strokes from older files become paths first.
    for (final i in {for (final r in targets) r.shape}) {
      final s = d.shapes[i];
      if (s is PressureStroke) d = replaceShape(d, i, pressureToPath(s));
    }
    if (!identical(d, doc.activeDrawing)) commit(d);
    targets = {
      for (final r in targets)
        if (d.shapes[r.shape] is PathShape) r,
    };
    if (p.alt) {
      commit(_withWidths(d, targets, (_, _) => 1));
      editor.repaintOverlay();
      return;
    }
    _grab = hit;
    _hoverShape = hit.shape;
    _startX = p.screen.dx;
    _base = d;
    _targets = targets;
    editor.repaintOverlay();
  }

  @override
  void onDrag(ToolPointer p) {
    final base = _base;
    if (_grab == null || base == null) return;
    // Screen pixels → layer-local stroke units.
    final k = zoom * layerMatrix.scaleFactor;
    final delta = (p.screen.dx - _startX) * sensitivity / (k > 1e-9 ? k : 1);
    commit(
      _withWidths(base, _targets, (shape, w) {
        final sw = shape.strokeWidth;
        if (sw <= 0) return w;
        return ((sw * w + delta) / sw).clamp(0.0, 100.0);
      }),
    );
    editor.repaintOverlay();
  }

  @override
  void onUp(ToolPointer p) {
    _grab = null;
    _base = null;
    _targets = const {};
    editor.repaintOverlay();
  }

  @override
  void cancel() {
    _grab = null;
    _base = null;
    _hover = null;
    _hoverShape = null;
  }

  static Drawing _withWidths(
    Drawing d,
    Set<SegRef> refs,
    double Function(PathShape shape, double width) f,
  ) {
    final byShape = <int, Set<SegRef>>{};
    for (final r in refs) {
      byShape.putIfAbsent(r.shape, () => {}).add(r);
    }
    final shapes = List<Shape>.of(d.shapes);
    byShape.forEach((i, rs) {
      final s = shapes[i];
      if (s is! PathShape) return;
      final v = [for (final sp in s.subpaths) List.of(sp.segments)];
      for (final r in rs) {
        if (r.subpath >= v.length || r.segment >= v[r.subpath].length) continue;
        final g = v[r.subpath][r.segment];
        v[r.subpath][r.segment] = g.copyWith(width: f(s, g.width));
      }
      shapes[i] = withVertices(s, v);
    });
    return d.withShapes(shapes);
  }

  @override
  void paintOverlay(Canvas canvas, Size size) {
    paintSelection(canvas, this, showBounds: false);
    final d = doc.activeDrawing;
    final layer = layerMatrix;
    final shapeIndex = _hoverShape;
    if (shapeIndex != null && shapeIndex < d.shapes.length) {
      // The points of the shape under the pointer, so they can be found.
      for (final sp in shapeVertices(d.shapes[shapeIndex])) {
        for (final g in sp) {
          final o = screenOf(layer.apply(g.point));
          canvas.drawCircle(o, 3, fillPaint(const Color(0xFFFFFFFF)));
          canvas.drawCircle(o, 3, strokePaint(gizmoBlue, 1));
        }
      }
    }
    final r = _grab ?? _hover;
    if (r == null) return;
    final seg = vertexAt(d, r);
    if (seg == null) return;
    final s = d.shapes[r.shape];
    final diameter = switch (s) {
      PathShape() => s.strokeWidth * seg.width,
      PressureStroke() => r.segment < s.points.length ? s.points[r.segment].width : 0.0,
      _ => 0.0,
    };
    final o = screenOf(layer.apply(seg.point));
    final radius = math.max(diameter / 2 * zoom * layer.scaleFactor, 2.0);
    canvas.drawCircle(o, radius, strokePaint(const Color(0xFFFF3B30), 1.5));
    canvas.drawCircle(o, 4, fillPaint(const Color(0xFFFF3B30)));
    if (_grab != null) {
      final label = TextPainter(
        text: TextSpan(
          text: '${diameter.toStringAsFixed(diameter < 10 ? 1 : 0)} px',
          style: const TextStyle(
            fontSize: 11,
            color: Color(0xFFFFFFFF),
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final at = o + Offset(radius + 8, -label.height / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(at.dx - 4, at.dy - 2, label.width + 8, label.height + 4),
          const Radius.circular(4),
        ),
        fillPaint(const Color(0xCC000000)),
      );
      label.paint(canvas, at);
    }
  }
}
