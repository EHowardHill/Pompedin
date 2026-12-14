import 'dart:math' as math;
import 'dart:ui' as ui;

import '../geometry/bezier.dart';
import '../geometry/simplify.dart';
import '../geometry/vec.dart';
import '../model/drawing.dart';
import '../model/shape.dart';
import 'shape_ops.dart';

enum BoolOp { union, subtract, intersect, exclude }

ui.PathOperation _op(BoolOp op) => switch (op) {
  BoolOp.union => ui.PathOperation.union,
  BoolOp.subtract => ui.PathOperation.difference,
  BoolOp.intersect => ui.PathOperation.intersect,
  BoolOp.exclude => ui.PathOperation.xor,
};

ui.Path _toUiPath(PathShape s) {
  final path = ui.Path()..fillType = s.evenOdd ? ui.PathFillType.evenOdd : ui.PathFillType.nonZero;
  for (final sp in s.subpaths) {
    final segs = sp.segments;
    if (segs.isEmpty) continue;
    path.moveTo(segs.first.point.x, segs.first.point.y);
    for (var i = 0; i < sp.curveCount; i++) {
      final c = sp.curveAt(i);
      if (c.isStraight) {
        path.lineTo(c.p3.x, c.p3.y);
      } else {
        path.cubicTo(c.p1.x, c.p1.y, c.p2.x, c.p2.y, c.p3.x, c.p3.y);
      }
    }
    path.close();
  }
  return path;
}

/// Converts a `dart:ui` path back to closed Bézier subpaths by sampling
/// each contour and refitting it ([fitCurve]). [spacing] is the sample
/// distance; [tolerance] the fit error.
List<BezierPath> uiPathToBeziers(ui.Path path, {double spacing = 1, double tolerance = 0.5}) {
  final out = <BezierPath>[];
  for (final metric in path.computeMetrics()) {
    final len = metric.length;
    if (len < 0.5) continue;
    final step = math.max(spacing, len / 600);
    final pts = <Vec>[];
    for (var d = 0.0; d < len; d += step) {
      final t = metric.getTangentForOffset(d);
      if (t != null) pts.add(Vec(t.position.dx, t.position.dy));
    }
    if (pts.length < 3) continue;
    final closed = metric.isClosed;
    final segs = fitCurve(pts, tolerance, closed: closed);
    if (segs.length < 2) continue;
    out.add(BezierPath(segs, closed: true));
  }
  return out;
}

/// Boolean operation between two closed path shapes. [a] is the back
/// (bottom) shape and keeps its style; subtract = a − b. Returns null when
/// the result is empty.
PathShape? booleanShapes(PathShape a, PathShape b, BoolOp op) {
  final res = ui.Path.combine(_op(op), _toUiPath(a), _toUiPath(b));
  final paths = uiPathToBeziers(res);
  if (paths.isEmpty) return null;
  return a.copyWith(subpaths: paths, hiddenEdges: const {}, evenOdd: false);
}

/// Ribbon boolean: exactly two selected, closed [PathShape]s. The lower
/// shape is the base (subtract = lower − upper). The result replaces both
/// at the lower shape's index and is selected.
EditResult booleanSelection(Drawing d, Set<int> selection, BoolOp op) {
  final idx = validSelection(d, selection);
  if (idx.length != 2 || idx.any((i) => d.shapes[i] is! PathShape)) {
    return EditResult(d, selection, message: 'Select exactly two paths');
  }
  final a = d.shapes[idx[0]] as PathShape, b = d.shapes[idx[1]] as PathShape;
  if (!a.isClosed || !b.isClosed) {
    return EditResult(d, selection, message: 'Both paths must be closed');
  }
  PathShape? result;
  try {
    result = booleanShapes(a, b, op);
  } catch (_) {
    return EditResult(d, selection, message: 'Boolean operation failed');
  }
  final shapes = List<Shape>.of(d.shapes)..removeAt(idx[1]);
  if (result == null) {
    shapes.removeAt(idx[0]);
    return EditResult(d.withShapes(shapes), const {}, message: 'Result is empty');
  }
  shapes[idx[0]] = result;
  return EditResult(d.withShapes(shapes), {idx[0]});
}
