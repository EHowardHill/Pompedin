/// Variable-width strokes (Moho-style per-point line widths).
///
/// The stroke is the area swept by a round brush whose diameter changes
/// linearly between path points: the union of a circle at every sample
/// and the tangent trapezoid joining each pair of neighbours. Everything
/// goes into one non-zero path with a single winding direction, so the
/// pieces union cleanly and a translucent stroke stays even.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import '../core/geometry/bezier.dart';
import '../core/geometry/vec.dart';
import '../core/model/shape.dart';

/// Whether [s] needs [variableStrokePath] (some point width isn't 1).
bool hasVariableWidth(PathShape s) =>
    s.subpaths.any((p) => p.segments.any((seg) => seg.width != 1));

/// A sample along a stroke: centre and radius.
typedef StrokeSample = ({Vec p, double r});

/// Samples a run of curves of [path] (curve indices [from] until [to],
/// exclusive), with radii from [baseWidth] times each point's width.
List<StrokeSample> sampleStroke(
  BezierPath path,
  double baseWidth, {
  int from = 0,
  int? to,
  double tolerance = 0.1,
}) {
  final out = <StrokeSample>[];
  final segs = path.segments;
  final end = to ?? path.curveCount;
  for (var i = from; i < end; i++) {
    final a = segs[i], b = segs[(i + 1) % segs.length];
    final c = Cubic.between(a, b);
    final ra = math.max(0.0, baseWidth * a.width / 2);
    final rb = math.max(0.0, baseWidth * b.width / 2);
    final n = c.isStraight
        ? math.max(1, (c.p0.distanceTo(c.p3) / 4).ceil().clamp(1, 64))
        : c.flatten(tolerance).length - 1;
    for (var k = (i == from ? 0 : 1); k <= n; k++) {
      final t = k / n;
      out.add((p: c.at(t), r: ra + (rb - ra) * t));
    }
  }
  if (segs.length == 1) {
    out.add((p: segs.first.point, r: math.max(0.0, baseWidth * segs.first.width / 2)));
  }
  return out;
}

/// Adds the swept outline of [samples] to [into] (round ends).
void addSweptOutline(ui.Path into, List<StrokeSample> samples) {
  if (samples.isEmpty) return;
  StrokeSample? prev;
  for (final s in samples) {
    if (s.r > 0.01) into.addOval(ui.Rect.fromCircle(center: ui.Offset(s.p.x, s.p.y), radius: s.r));
    if (prev != null) _addBridge(into, prev, s);
    prev = s;
  }
}

/// The trapezoid between two circles along their outer tangents, wound
/// the same way as [ui.Path.addOval] (clockwise on screen).
void _addBridge(ui.Path into, StrokeSample a, StrokeSample b) {
  final d = b.p - a.p;
  final len = d.length;
  if (len < 1e-6 || len <= (a.r - b.r).abs()) return; // one circle holds the other
  final u = d / len;
  final perp = Vec(-u.y, u.x);
  final sin = (a.r - b.r) / len;
  final cos = math.sqrt(math.max(0, 1 - sin * sin));
  final n1 = u * sin + perp * cos;
  final n2 = u * sin - perp * cos;
  final pts = [a.p + n1 * a.r, b.p + n1 * b.r, b.p + n2 * b.r, a.p + n2 * a.r];
  // Shoelace in y-down space: positive = clockwise on screen.
  var area = 0.0;
  for (var i = 0; i < 4; i++) {
    final p = pts[i], q = pts[(i + 1) % 4];
    area += p.x * q.y - q.x * p.y;
  }
  final ordered = area >= 0 ? pts : pts.reversed.toList();
  into.addPolygon([for (final p in ordered) ui.Offset(p.x, p.y)], true);
}

/// The filled outline of [s]'s stroke, skipping hidden edges.
ui.Path variableStrokePath(PathShape s, {double tolerance = 0.1}) {
  final path = ui.Path()..fillType = ui.PathFillType.nonZero;
  for (var si = 0; si < s.subpaths.length; si++) {
    final sp = s.subpaths[si];
    var start = 0;
    for (var ci = 0; ci <= sp.curveCount; ci++) {
      final hidden = ci < sp.curveCount && s.hiddenEdges.contains(EdgeRef(si, ci));
      if (ci == sp.curveCount || hidden) {
        if (ci > start || sp.curveCount == 0) {
          addSweptOutline(
            path,
            sampleStroke(sp, s.strokeWidth, from: start, to: ci, tolerance: tolerance),
          );
        }
        start = ci + 1;
      }
    }
  }
  return path;
}
