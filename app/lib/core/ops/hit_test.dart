import 'dart:math' as math;

import '../geometry/bezier.dart';
import '../geometry/vec.dart';
import '../model/drawing.dart';
import '../model/shape.dart';
import 'shape_ops.dart';

/// Default select tolerance in screen pixels (divide by the view zoom).
const double selectTolerancePx = 8;

/// What part of a shape was hit.
enum HitKind { stroke, fill, raster }

class ShapeHit {
  const ShapeHit(this.index, this.kind, {this.edge, this.distance = 0});

  final int index;
  final HitKind kind;

  /// Nearest curve for stroke hits on [PathShape]s.
  final EdgeRef? edge;

  /// Distance from the point to the stroke centerline (stroke hits).
  final double distance;
}

/// Winding-rule containment over all subpaths of a compound path.
bool pathShapeContains(PathShape s, Vec p) {
  if (s.subpaths.isEmpty) return false;
  if (s.evenOdd) {
    var inside = false;
    for (final sp in s.subpaths) {
      final pts = sp.flatten(0.75);
      if (pts.length >= 3 && polygonContainsEvenOdd(pts, p)) inside = !inside;
    }
    return inside;
  }
  var w = 0;
  for (final sp in s.subpaths) {
    final pts = sp.flatten(0.75);
    if (pts.length >= 3) w += polygonWinding(pts, p);
  }
  return w != 0;
}

/// Nearest point on any subpath: (subpath, curve, distance).
({int subpath, int curve, double distance})? nearestOnPaths(List<BezierPath> paths, Vec p) {
  ({int subpath, int curve, double distance})? best;
  for (var i = 0; i < paths.length; i++) {
    final n = paths[i].nearest(p);
    if (n == null) continue;
    if (best == null || n.distance < best.distance) {
      best = (subpath: i, curve: n.curve, distance: n.distance);
    }
  }
  return best;
}

/// Distance from [p] to a pressure stroke's outline, i.e. centerline
/// distance minus the local half width (negative when inside).
double _pressureEdgeDistance(PressureStroke s, Vec p) {
  if (s.points.isEmpty) return double.infinity;
  var best = p.distanceTo(s.points.first.point) - s.points.first.width / 2;
  for (var i = 1; i < s.points.length; i++) {
    final a = s.points[i - 1], b = s.points[i];
    final d = distanceToSegment(p, a.point, b.point) - b.width / 2;
    if (d < best) best = d;
  }
  return best;
}

/// Hit-tests one shape at [p] (same space as the shape) with [tol].
///
/// Strokes hit within `width / 2 + tol`; fills hit when the point is
/// inside a filled outline; texture strokes hit by distance to their guide
/// (`size / 2 + tol`, ignoring the transparent stamp area); pressure
/// strokes by distance to their variable-width outline. Shapes with
/// neither stroke nor fill still hit within [tol] of their centerline so
/// they remain selectable.
ShapeHit? hitShape(Shape s, int index, Vec p, double tol, {bool fill = true, bool stroke = true}) {
  final quick = geometricBounds(s);
  final pad = tol + _maxHalfWidth(s) + 1;
  if (!quick.inflate(pad).contains(p)) return null;
  switch (s) {
    case PathShape():
      if (stroke) {
        final n = nearestOnPaths(s.subpaths, p);
        if (n != null) {
          final reach = (s.hasStroke ? s.maxStrokeWidth / 2 : 0) + tol;
          if ((s.hasStroke || !s.hasFill) && n.distance <= reach) {
            return ShapeHit(
              index,
              HitKind.stroke,
              edge: EdgeRef(n.subpath, n.curve),
              distance: n.distance,
            );
          }
        }
      }
      if (fill && s.hasFill && quick.contains(p) && pathShapeContains(s, p)) {
        return ShapeHit(index, HitKind.fill);
      }
      return null;
    case PressureStroke():
      if (!stroke && !fill) return null;
      final d = _pressureEdgeDistance(s, p);
      return d <= tol ? ShapeHit(index, HitKind.stroke, distance: math.max(0, d)) : null;
    case TextureStroke():
      if (!stroke && !fill) return null;
      final n = s.guide.nearest(p);
      if (n == null) return null;
      final half = (s.pressures.isEmpty ? s.size : s.pressures.reduce(math.max)) / 2;
      return n.distance <= half + tol
          ? ShapeHit(index, HitKind.stroke, distance: n.distance)
          : null;
    case RasterShape():
      if (!fill) return null;
      final c = s.corners;
      return polygonWinding(c, p) != 0 ? ShapeHit(index, HitKind.raster) : null;
  }
}

double _maxHalfWidth(Shape s) => switch (s) {
  PathShape() => s.hasStroke ? s.maxStrokeWidth / 2 : 0,
  PressureStroke() => s.maxWidth / 2,
  TextureStroke() => (s.pressures.isEmpty ? s.size : s.pressures.fold(s.size, math.max)) / 2,
  RasterShape() => 0,
};

/// Topmost shape hit at [p] (layer-local), or null.
ShapeHit? hitTest(Drawing d, Vec p, double tol, {bool fill = true, bool stroke = true}) {
  for (var i = d.shapes.length - 1; i >= 0; i--) {
    final h = hitShape(d.shapes[i], i, p, tol, fill: fill, stroke: stroke);
    if (h != null) return h;
  }
  return null;
}

/// All shapes hit at [p], topmost first.
List<ShapeHit> hitTestAll(Drawing d, Vec p, double tol, {bool fill = true, bool stroke = true}) => [
  for (var i = d.shapes.length - 1; i >= 0; i--)
    ?hitShape(d.shapes[i], i, p, tol, fill: fill, stroke: stroke),
];

/// Topmost stroked [PathShape] edge within `strokeWidth / 2 + tol` of [p].
({int shape, EdgeRef edge})? hitEdge(Drawing d, Vec p, double tol) {
  for (var i = d.shapes.length - 1; i >= 0; i--) {
    final s = d.shapes[i];
    if (s is! PathShape || s.subpaths.isEmpty) continue;
    final n = nearestOnPaths(s.subpaths, p);
    if (n == null) continue;
    final reach = (s.hasStroke ? s.maxStrokeWidth / 2 : 0) + tol;
    if (n.distance <= reach && s.subpaths[n.subpath].curveCount > 0) {
      return (shape: i, edge: EdgeRef(n.subpath, n.curve));
    }
    // A filled shape above occludes strokes below it.
    if (s.hasFill && pathShapeContains(s, p)) return null;
  }
  return null;
}

/// Nearest vertex anchor within [tol] of [p]; restricted to [shapes] when
/// given. Topmost shapes win ties.
SegRef? hitVertex(Drawing d, Vec p, double tol, {Iterable<int>? shapes}) {
  final order = shapes != null
      ? (shapes.toList()..sort((a, b) => b.compareTo(a)))
      : [for (var i = d.shapes.length - 1; i >= 0; i--) i];
  SegRef? best;
  var bestD = tol;
  for (final i in order) {
    if (i < 0 || i >= d.shapes.length) continue;
    final v = shapeVertices(d.shapes[i]);
    for (var sp = 0; sp < v.length; sp++) {
      for (var sg = 0; sg < v[sp].length; sg++) {
        final dist = v[sp][sg].point.distanceTo(p);
        if (dist <= bestD) {
          if (best == null || dist < bestD) {
            best = (shape: i, subpath: sp, segment: sg);
            bestD = dist;
          }
        }
      }
    }
  }
  return best;
}

/// Polygon containment helper (nonzero) usable for lasso/marquee polygons.
bool polygonContains(List<Vec> poly, Vec p) => poly.length >= 3 && polygonWinding(poly, p) != 0;

/// Vertices whose anchor lies inside [poly] (layer-local).
Set<SegRef> verticesInPolygon(Drawing d, List<Vec> poly) {
  final out = <SegRef>{};
  if (poly.length < 3) return out;
  final pb = Rect2.fromPoints(poly);
  for (var i = 0; i < d.shapes.length; i++) {
    final v = shapeVertices(d.shapes[i]);
    for (var sp = 0; sp < v.length; sp++) {
      for (var sg = 0; sg < v[sp].length; sg++) {
        final pt = v[sp][sg].point;
        if (pb.contains(pt) && polygonContains(poly, pt)) {
          out.add((shape: i, subpath: sp, segment: sg));
        }
      }
    }
  }
  return out;
}

/// Shapes touched by [poly] (layer-local): any outline sample inside the
/// polygon, or a polygon corner inside the shape's fill.
Set<int> shapesInPolygon(Drawing d, List<Vec> poly) {
  final out = <int>{};
  if (poly.length < 3) return out;
  final pb = Rect2.fromPoints(poly);
  for (var i = 0; i < d.shapes.length; i++) {
    final s = d.shapes[i];
    final b = geometricBounds(s);
    if (!b.intersects(pb)) continue;
    if (_samples(s).any((pt) => pb.contains(pt) && polygonContains(poly, pt))) {
      out.add(i);
      continue;
    }
    if (s is PathShape && s.hasFill && poly.any((c) => pathShapeContains(s, c))) out.add(i);
    if (s is RasterShape && poly.any((c) => polygonWinding(s.corners, c) != 0)) out.add(i);
  }
  return out;
}

Iterable<Vec> _samples(Shape s) sync* {
  switch (s) {
    case PathShape():
      for (final p in s.subpaths) {
        yield* p.flatten(1);
      }
    case PressureStroke():
      for (final p in s.points) {
        yield p.point;
      }
    case TextureStroke():
      yield* s.guide.flatten(1);
    case RasterShape():
      yield* s.corners;
  }
}
