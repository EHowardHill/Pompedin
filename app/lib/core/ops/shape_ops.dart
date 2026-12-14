import 'dart:math' as math;

import '../geometry/bezier.dart';
import '../geometry/vec.dart';
import '../model/drawing.dart';
import '../model/shape.dart';

/// A vertex inside a drawing: shape index → subpath → segment.
///
/// Mirrors `VertexRef` in the editor but keeps the ops layer free of
/// editor dependencies.
typedef SegRef = ({int shape, int subpath, int segment});

/// Result of an edit that changes both the drawing and the selection.
class EditResult {
  const EditResult(this.drawing, this.selection, {this.message});

  final Drawing drawing;
  final Set<int> selection;

  /// Optional user-facing summary (toast).
  final String? message;
}

// ───────────────────────────── bounds ─────────────────────────────

/// Geometric bounds (no stroke width), like Paper's `item.bounds`.
Rect2 geometricBounds(Shape s) => switch (s) {
  PathShape() => _pathsBounds(s.subpaths),
  PressureStroke() => Rect2.fromPoints(s.points.map((p) => p.point)),
  TextureStroke() => s.guide.bounds,
  RasterShape() => s.bounds,
};

Rect2 _pathsBounds(List<BezierPath> paths) {
  final nonEmpty = paths.where((p) => p.segments.isNotEmpty).toList();
  if (nonEmpty.isEmpty) return const Rect2(0, 0, 0, 0);
  var r = nonEmpty.first.bounds;
  for (final p in nonEmpty.skip(1)) {
    r = r.union(p.bounds);
  }
  return r;
}

/// Union of the geometric bounds of [indices] (null if none are valid).
Rect2? selectionBounds(Drawing d, Iterable<int> indices) {
  Rect2? r;
  for (final i in indices) {
    if (i < 0 || i >= d.shapes.length) continue;
    final b = geometricBounds(d.shapes[i]);
    r = r == null ? b : r.union(b);
  }
  return r;
}

/// Axis-aligned bounds of [r]'s four corners mapped through [m].
Rect2 transformRect(Rect2 r, Affine m) => Rect2.fromPoints([
  m.apply(Vec(r.left, r.top)),
  m.apply(Vec(r.right, r.top)),
  m.apply(Vec(r.right, r.bottom)),
  m.apply(Vec(r.left, r.bottom)),
]);

// ───────────────────────────── transforms ─────────────────────────────

/// Average absolute axis scale of [m]: `(|sx| + |sy|) / 2` like the
/// original pressure-width bookkeeping.
double axisScale(Affine m) =>
    (math.sqrt(m.a * m.a + m.b * m.b) + math.sqrt(m.c * m.c + m.d * m.d)) / 2;

/// Transforms a shape's geometry for interactive edits (move/rotate/scale/
/// flip). Unlike [Shape.transform], plain path stroke widths are kept (as
/// Paper.js does when scaling items), pressure widths scale with the
/// average axis scale and pressure angles follow the transform.
Shape transformShape(Shape s, Affine m) {
  if (m.isIdentity) return s;
  switch (s) {
    case PathShape():
      return s.copyWith(subpaths: [for (final p in s.subpaths) p.transform(m)]);
    case PressureStroke():
      final k = axisScale(m);
      return PressureStroke(
        points: [
          for (final p in s.points)
            PressurePoint(m.apply(p.point), p.width * k, _mapAngle(p.angle, m)),
        ],
        color: s.color,
        opacity: s.opacity,
      );
    case TextureStroke():
      final k = axisScale(m);
      return s.copyWith(
        guide: s.guide.transform(m),
        pressures: s.pressures.isEmpty ? null : [for (final w in s.pressures) w * k],
      );
    case RasterShape():
      return s.transform(m);
  }
}

/// Maps a direction angle (degrees) through the linear part of [m].
double _mapAngle(double deg, Affine m) {
  final r = deg * math.pi / 180;
  final v = m.applyVector(Vec(math.cos(r), math.sin(r)));
  if (v.isZero) return deg;
  return v.angle * 180 / math.pi;
}

/// Applies [m] (layer-local) to the shapes at [indices].
Drawing transformShapes(Drawing d, Iterable<int> indices, Affine m) {
  final set = indices.toSet();
  if (set.isEmpty || m.isIdentity) return d;
  return d.withShapes([
    for (var i = 0; i < d.shapes.length; i++)
      set.contains(i) ? transformShape(d.shapes[i], m) : d.shapes[i],
  ]);
}

/// Conjugates a stage-space transform into layer-local space given the
/// layer matrix [layer] (local → stage).
Affine stageToLocalTransform(Affine stageXf, Affine layer) {
  final inv = layer.inverted();
  if (inv == null) return Affine.identity;
  return inv * stageXf * layer;
}

// ───────────────────────────── vertices ─────────────────────────────

/// Editable vertices of a shape, grouped by subpath. Pressure strokes
/// expose their samples (no handles), texture strokes their guide path.
List<List<Segment>> shapeVertices(Shape s) => switch (s) {
  PathShape() => [for (final p in s.subpaths) p.segments],
  PressureStroke() => [
    [for (final p in s.points) Segment(p.point)],
  ],
  TextureStroke() => [s.guide.segments],
  RasterShape() => const [],
};

/// Whether the subpath of [s] at [subpath] is closed.
bool subpathClosed(Shape s, int subpath) => switch (s) {
  PathShape() => subpath < s.subpaths.length && s.subpaths[subpath].closed,
  TextureStroke() => s.guide.closed,
  _ => false,
};

/// All vertex refs of the shapes at [indices].
Set<SegRef> verticesOf(Drawing d, Iterable<int> indices) {
  final out = <SegRef>{};
  for (final i in indices) {
    if (i < 0 || i >= d.shapes.length) continue;
    final v = shapeVertices(d.shapes[i]);
    for (var sp = 0; sp < v.length; sp++) {
      for (var sg = 0; sg < v[sp].length; sg++) {
        out.add((shape: i, subpath: sp, segment: sg));
      }
    }
  }
  return out;
}

Segment? vertexAt(Drawing d, SegRef r) {
  if (r.shape < 0 || r.shape >= d.shapes.length) return null;
  final v = shapeVertices(d.shapes[r.shape]);
  if (r.subpath < 0 || r.subpath >= v.length) return null;
  final sp = v[r.subpath];
  if (r.segment < 0 || r.segment >= sp.length) return null;
  return sp[r.segment];
}

/// Rebuilds [s] with new vertex lists (same structure as [shapeVertices]).
Shape withVertices(Shape s, List<List<Segment>> v) {
  switch (s) {
    case PathShape():
      return s.copyWith(
        subpaths: [
          for (var i = 0; i < v.length; i++)
            BezierPath(v[i], closed: i < s.subpaths.length && s.subpaths[i].closed),
        ],
      );
    case PressureStroke():
      final pts = v.isEmpty ? const <Segment>[] : v.first;
      return PressureStroke(
        points: [
          for (var i = 0; i < pts.length && i < s.points.length; i++)
            PressurePoint(pts[i].point, s.points[i].width, s.points[i].angle),
        ],
        color: s.color,
        opacity: s.opacity,
      );
    case TextureStroke():
      return s.copyWith(guide: BezierPath(v.isEmpty ? const [] : v.first, closed: s.guide.closed));
    case RasterShape():
      return s;
  }
}

/// Maps the vertices in [refs] through [m]: anchors move, handles of moved
/// anchors transform as vectors.
Drawing transformVertices(Drawing d, Iterable<SegRef> refs, Affine m) {
  return _editVertices(d, refs, (seg) => seg.transform(m));
}

/// Replaces one vertex (any of point/handleIn/handleOut).
Drawing setVertex(Drawing d, SegRef r, Segment seg) => _editVertices(d, [r], (_) => seg);

Drawing _editVertices(Drawing d, Iterable<SegRef> refs, Segment Function(Segment) f) {
  final byShape = <int, List<SegRef>>{};
  for (final r in refs) {
    if (r.shape < 0 || r.shape >= d.shapes.length) continue;
    byShape.putIfAbsent(r.shape, () => []).add(r);
  }
  if (byShape.isEmpty) return d;
  final shapes = List<Shape>.of(d.shapes);
  byShape.forEach((i, rs) {
    final v = [for (final sp in shapeVertices(shapes[i])) List<Segment>.of(sp)];
    var changed = false;
    for (final r in rs) {
      if (r.subpath >= v.length || r.segment >= v[r.subpath].length) continue;
      v[r.subpath][r.segment] = f(v[r.subpath][r.segment]);
      changed = true;
    }
    if (changed) shapes[i] = withVertices(shapes[i], v);
  });
  return d.withShapes(shapes);
}

/// Center of the axis-aligned bounds of the anchors in [refs].
Vec? verticesCenter(Drawing d, Iterable<SegRef> refs) {
  final pts = [for (final r in refs) ?vertexAt(d, r)?.point];
  if (pts.isEmpty) return null;
  return Rect2.fromPoints(pts).center;
}

/// Removes the vertices in [refs]. Subpaths left empty are dropped; shapes
/// left without vertices are removed. Hidden edges of touched subpaths are
/// cleared (curve indices change).
EditResult deleteVertices(Drawing d, Set<int> selection, Iterable<SegRef> refs) {
  final byShape = <int, Set<(int, int)>>{};
  for (final r in refs) {
    if (r.shape < 0 || r.shape >= d.shapes.length) continue;
    byShape.putIfAbsent(r.shape, () => {}).add((r.subpath, r.segment));
  }
  if (byShape.isEmpty) return EditResult(d, selection);
  final removed = <int>{};
  final shapes = List<Shape>.of(d.shapes);
  byShape.forEach((i, del) {
    final s = shapes[i];
    if (s is RasterShape) return;
    final v = shapeVertices(s);
    final kept = <List<Segment>>[];
    final keptIdx = <int>[];
    final touched = <int>{};
    for (var sp = 0; sp < v.length; sp++) {
      final segs = [
        for (var sg = 0; sg < v[sp].length; sg++)
          if (!del.contains((sp, sg))) v[sp][sg],
      ];
      if (segs.length != v[sp].length) touched.add(sp);
      if (segs.isNotEmpty) {
        kept.add(segs);
        keptIdx.add(sp);
      }
    }
    if (kept.isEmpty) {
      removed.add(i);
      return;
    }
    switch (s) {
      case PathShape():
        final closed = [for (final sp in keptIdx) s.subpaths[sp].closed];
        final hidden = <EdgeRef>{};
        for (final e in s.hiddenEdges) {
          if (touched.contains(e.subpath)) continue;
          final ni = keptIdx.indexOf(e.subpath);
          if (ni >= 0) hidden.add(EdgeRef(ni, e.curve));
        }
        shapes[i] = s.copyWith(
          subpaths: [for (var k = 0; k < kept.length; k++) BezierPath(kept[k], closed: closed[k])],
          hiddenEdges: hidden,
        );
      case PressureStroke():
        final del0 = del.where((e) => e.$1 == 0).map((e) => e.$2).toSet();
        shapes[i] = PressureStroke(
          points: [
            for (var k = 0; k < s.points.length; k++)
              if (!del0.contains(k)) s.points[k],
          ],
          color: s.color,
          opacity: s.opacity,
        );
      case TextureStroke():
        shapes[i] = s.copyWith(guide: BezierPath(kept.first, closed: s.guide.closed));
      case RasterShape():
        break;
    }
  });
  final res = removeShapes(d.withShapes(shapes), selection, removed);
  return EditResult(res.drawing, res.selection, message: 'Points deleted');
}

// ───────────────────────────── shape lists ─────────────────────────────

/// Maps an old shape index to its index after removing [removed]
/// (null if it was removed).
int? indexAfterRemoval(int i, Set<int> removed) {
  if (removed.contains(i)) return null;
  var shift = 0;
  for (final r in removed) {
    if (r < i) shift++;
  }
  return i - shift;
}

/// Removes shapes and remaps [selection].
EditResult removeShapes(Drawing d, Set<int> selection, Iterable<int> indices) {
  final rm = indices.where((i) => i >= 0 && i < d.shapes.length).toSet();
  if (rm.isEmpty) return EditResult(d, selection);
  final shapes = [
    for (var i = 0; i < d.shapes.length; i++)
      if (!rm.contains(i)) d.shapes[i],
  ];
  return EditResult(d.withShapes(shapes), {for (final s in selection) ?indexAfterRemoval(s, rm)});
}

/// Remaps vertex refs after removing shapes.
Set<SegRef> remapVerticesAfterRemoval(Iterable<SegRef> refs, Set<int> removed) => {
  for (final r in refs)
    if (indexAfterRemoval(r.shape, removed) case final ni?)
      (shape: ni, subpath: r.subpath, segment: r.segment),
};

/// Replaces shape [i] (no-op if out of range).
Drawing replaceShape(Drawing d, int i, Shape s) {
  if (i < 0 || i >= d.shapes.length) return d;
  final shapes = List<Shape>.of(d.shapes);
  shapes[i] = s;
  return d.withShapes(shapes);
}

/// Valid, sorted selection indices.
List<int> validSelection(Drawing d, Iterable<int> selection) =>
    selection.where((i) => i >= 0 && i < d.shapes.length).toList()..sort();

/// An older pressure stroke as an editable path: one sharp point per
/// sample, stroke width = its widest sample, per-point widths relative to
/// that. Renders the same (both are swept round-brush outlines).
PathShape pressureToPath(PressureStroke s) {
  final w = s.maxWidth > 0 ? s.maxWidth : 1.0;
  return PathShape(
    subpaths: [
      BezierPath([for (final q in s.points) Segment(q.point, Vec.zero, Vec.zero, q.width / w)]),
    ],
    strokeColor: s.color,
    strokeWidth: w,
    opacity: s.opacity,
  );
}
