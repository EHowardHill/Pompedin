import 'dart:math' as math;

import '../geometry/bezier.dart';
import '../geometry/simplify.dart';
import '../geometry/vec.dart';
import '../model/drawing.dart';
import '../model/shape.dart';
import 'shape_ops.dart';

/// Paste offset in layer-local units (original `PASTE_OFFSET`).
const pasteOffset = Vec(10, 10);

// ───────────────────────────── path geometry ─────────────────────────────

/// Paper.js `path.smooth({type: 'continuous'})`: C2-continuous handles
/// through the existing anchors (natural end conditions for open paths,
/// cyclic with 4 points of padding for closed paths). Paths with fewer
/// than 3 anchors (open) are returned unchanged.
BezierPath smoothContinuous(BezierPath path) {
  final segments = path.segments;
  final length = segments.length;
  final closed = path.closed;
  final loop = closed;
  if (length < 2) return path;
  const from = 0;
  final to = length - 1;
  final amount = to - from + 1;
  var n = amount - 1;
  final padding = loop ? math.min(amount, 4) : 1;
  var paddingLeft = padding, paddingRight = padding;
  if (!closed) {
    paddingLeft = math.min(1, from);
    paddingRight = math.min(1, length - to - 1);
  }
  n += paddingLeft + paddingRight;
  if (n <= 1) return path;
  final knots = <Vec>[];
  for (var i = 0, j = from - paddingLeft; i <= n; i++, j++) {
    knots.add(segments[(j < 0 ? j + length : j) % length].point);
  }
  var x = knots[0].x + 2 * knots[1].x;
  var y = knots[0].y + 2 * knots[1].y;
  var f = 2.0;
  final n1 = n - 1;
  final rx = List<double>.filled(n + 1, 0), ry = List<double>.filled(n + 1, 0);
  final rf = List<double>.filled(n + 1, 0);
  final px = List<double>.filled(n + 1, 0), py = List<double>.filled(n + 1, 0);
  rx[0] = x;
  ry[0] = y;
  rf[0] = f;
  for (var i = 1; i < n; i++) {
    final internal = i < n1;
    final a = internal ? 1.0 : 2.0;
    final b = internal ? 4.0 : 7.0;
    final u = internal ? 4.0 : 8.0;
    final v = internal ? 2.0 : 1.0;
    final m = a / f;
    f = rf[i] = b - m;
    x = rx[i] = u * knots[i].x + v * knots[i + 1].x - m * x;
    y = ry[i] = u * knots[i].y + v * knots[i + 1].y - m * y;
  }
  px[n1] = rx[n1] / rf[n1];
  py[n1] = ry[n1] / rf[n1];
  for (var i = n - 2; i >= 0; i--) {
    px[i] = (rx[i] - px[i + 1]) / rf[i];
    py[i] = (ry[i] - py[i + 1]) / rf[i];
  }
  px[n] = (3 * knots[n].x - px[n1]) / 2;
  py[n] = (3 * knots[n].y - py[n1]) / 2;

  final out = List<Segment>.of(segments);
  for (var i = paddingLeft, max = n - paddingRight, j = from; i <= max; i++, j++) {
    final idx = j < 0 ? j + length : j;
    final seg = out[idx];
    final h = Vec(px[i] - seg.point.x, py[i] - seg.point.y);
    var s = seg;
    if (loop || i < max) s = s.copyWith(handleOut: h);
    if (loop || i > paddingLeft) s = s.copyWith(handleIn: -h);
    out[idx] = s;
  }
  return BezierPath(out, closed: closed);
}

/// Paper.js `path.simplify(tolerance)`: refits the anchors (handles are
/// ignored, like Paper's PathFitter).
BezierPath simplifyPath(BezierPath path, double tolerance) {
  if (path.segments.length <= 2) return path;
  final segs = fitCurve([for (final s in path.segments) s.point], tolerance, closed: path.closed);
  if (segs.isEmpty) return path;
  return BezierPath(segs, closed: path.closed);
}

/// Reverses segment order (handles swap in/out).
BezierPath reversePath(BezierPath path) => BezierPath([
  for (final s in path.segments.reversed) Segment(s.point, s.handleOut, s.handleIn, s.width),
], closed: path.closed);

/// Remaps a curve index of [path] after [reversePath].
int reversedCurveIndex(BezierPath path, int curve) {
  final n = path.segments.length;
  if (path.closed) return ((n - 2 - curve) % n + n) % n;
  return path.curveCount - 1 - curve;
}

// ───────────────────────────── selection helpers ─────────────────────────────

/// Indices of selected [PathShape]s (ribbon path utilities operate on
/// these; Paper's `getSelectedPaths`).
List<int> selectedPaths(Drawing d, Iterable<int> selection) =>
    validSelection(d, selection).where((i) => d.shapes[i] is PathShape).toList();

EditResult _mapPaths(
  Drawing d,
  Set<int> selection,
  PathShape? Function(PathShape s) f,
  String Function(int changed) message,
) {
  final idx = selectedPaths(d, selection);
  if (idx.isEmpty) return EditResult(d, selection, message: 'Select paths first');
  final shapes = List<Shape>.of(d.shapes);
  var changed = 0;
  for (final i in idx) {
    final r = f(shapes[i] as PathShape);
    if (r != null) {
      shapes[i] = r;
      changed++;
    }
  }
  if (changed == 0) return EditResult(d, selection, message: message(0));
  return EditResult(d.withShapes(shapes), selection, message: message(changed));
}

/// Simplify with `tolerance` (callers pass `smoothTolerance * 2` like the
/// original ribbon button). Hidden edges are cleared (curves change).
EditResult simplifySelection(Drawing d, Set<int> selection, double tolerance) {
  var removed = 0;
  final r = _mapPaths(d, selection, (s) {
    final before = s.segmentCount;
    final out = s.copyWith(
      subpaths: [for (final p in s.subpaths) simplifyPath(p, tolerance)],
      hiddenEdges: const {},
    );
    removed += before - out.segmentCount;
    return out;
  }, (_) => '');
  if (r.message == 'Select paths first') return r;
  return EditResult(
    r.drawing,
    r.selection,
    message: 'Simplified — removed ${math.max(0, removed)} points',
  );
}

EditResult smoothSelection(Drawing d, Set<int> selection) => _mapPaths(
  d,
  selection,
  (s) => s.copyWith(subpaths: [for (final p in s.subpaths) smoothContinuous(p)]),
  (n) => 'Smoothed $n path${n == 1 ? '' : 's'}',
);

EditResult closeSelection(Drawing d, Set<int> selection) => _mapPaths(d, selection, (s) {
  if (s.isClosed) return null;
  return s.copyWith(subpaths: [for (final p in s.subpaths) p.copyWith(closed: true)]);
}, (n) => n == 0 ? 'All paths already closed' : 'Closed $n path${n == 1 ? '' : 's'}');

EditResult reverseSelection(Drawing d, Set<int> selection) => _mapPaths(
  d,
  selection,
  (s) => s.copyWith(
    subpaths: [for (final p in s.subpaths) reversePath(p)],
    hiddenEdges: {
      for (final e in s.hiddenEdges)
        if (e.subpath < s.subpaths.length)
          EdgeRef(e.subpath, reversedCurveIndex(s.subpaths[e.subpath], e.curve)),
    },
  ),
  (n) => 'Reversed $n path${n == 1 ? '' : 's'}',
);

// ───────────────────────────── arrange ─────────────────────────────

/// Flips the selection around the center of its bounds.
Drawing flipSelection(Drawing d, Set<int> selection, {required bool horizontal}) {
  final b = selectionBounds(d, selection);
  if (b == null) return d;
  final m = Affine.about(b.center, Affine.scaling(horizontal ? -1 : 1, horizontal ? 1 : -1));
  return transformShapes(d, validSelection(d, selection), m);
}

Drawing translateSelection(Drawing d, Set<int> selection, Vec delta) =>
    transformShapes(d, validSelection(d, selection), Affine.translation(delta.x, delta.y));

/// Rotates by [degrees] around [center] (default: selection bounds center).
Drawing rotateSelection(Drawing d, Set<int> selection, double degrees, {Vec? center}) {
  final c = center ?? selectionBounds(d, selection)?.center;
  if (c == null) return d;
  return transformShapes(
    d,
    validSelection(d, selection),
    Affine.about(c, Affine.rotation(degrees * math.pi / 180)),
  );
}

Drawing scaleSelection(Drawing d, Set<int> selection, double sx, double sy, {Vec? center}) {
  final c = center ?? selectionBounds(d, selection)?.center;
  if (c == null) return d;
  return transformShapes(d, validSelection(d, selection), Affine.about(c, Affine.scaling(sx, sy)));
}

enum AlignMode { left, centerH, right, top, centerV, bottom }

/// Aligns ≥2 selected shapes against the union of their bounds.
Drawing alignSelection(Drawing d, Set<int> selection, AlignMode mode) {
  final idx = validSelection(d, selection);
  if (idx.length < 2) return d;
  final u = selectionBounds(d, idx)!;
  final shapes = List<Shape>.of(d.shapes);
  for (final i in idx) {
    final b = geometricBounds(shapes[i]);
    final delta = switch (mode) {
      AlignMode.left => Vec(u.left - b.left, 0),
      AlignMode.centerH => Vec(u.center.x - b.center.x, 0),
      AlignMode.right => Vec(u.right - b.right, 0),
      AlignMode.top => Vec(0, u.top - b.top),
      AlignMode.centerV => Vec(0, u.center.y - b.center.y),
      AlignMode.bottom => Vec(0, u.bottom - b.bottom),
    };
    if (!delta.isZero) shapes[i] = transformShape(shapes[i], Affine.translation(delta.x, delta.y));
  }
  return d.withShapes(shapes);
}

/// Distributes ≥3 shapes so their bounds centers are evenly spaced
/// between the first and last (sorted by center).
Drawing distributeSelection(Drawing d, Set<int> selection, {required bool horizontal}) {
  final idx = validSelection(d, selection);
  if (idx.length < 3) return d;
  double c(int i) {
    final ctr = geometricBounds(d.shapes[i]).center;
    return horizontal ? ctr.x : ctr.y;
  }

  final sorted = List<int>.of(idx)..sort((a, b) => c(a).compareTo(c(b)));
  final first = c(sorted.first), last = c(sorted.last);
  final step = (last - first) / (sorted.length - 1);
  final shapes = List<Shape>.of(d.shapes);
  for (var k = 1; k < sorted.length - 1; k++) {
    final i = sorted[k];
    final delta = first + step * k - c(i);
    if (delta == 0) continue;
    shapes[i] = transformShape(
      shapes[i],
      Affine.translation(horizontal ? delta : 0, horizontal ? 0 : delta),
    );
  }
  return d.withShapes(shapes);
}

/// Moves the selected shapes to the top (keeping their relative order).
EditResult bringToFront(Drawing d, Set<int> selection) {
  final idx = validSelection(d, selection).toSet();
  if (idx.isEmpty) return EditResult(d, selection);
  final rest = [
    for (var i = 0; i < d.shapes.length; i++)
      if (!idx.contains(i)) d.shapes[i],
  ];
  final sel = [
    for (var i = 0; i < d.shapes.length; i++)
      if (idx.contains(i)) d.shapes[i],
  ];
  final sel0 = {for (var k = 0; k < sel.length; k++) rest.length + k};
  if (sel0.containsAll(idx)) return EditResult(d, sel0);
  return EditResult(d.withShapes([...rest, ...sel]), {
    for (var k = 0; k < sel.length; k++) rest.length + k,
  });
}

/// Moves the selected shapes to the bottom (keeping their relative order).
EditResult sendToBack(Drawing d, Set<int> selection) {
  final idx = validSelection(d, selection).toSet();
  if (idx.isEmpty) return EditResult(d, selection);
  final rest = [
    for (var i = 0; i < d.shapes.length; i++)
      if (!idx.contains(i)) d.shapes[i],
  ];
  final sel = [
    for (var i = 0; i < d.shapes.length; i++)
      if (idx.contains(i)) d.shapes[i],
  ];
  final sel0 = {for (var k = 0; k < sel.length; k++) k};
  if (sel0.containsAll(idx)) return EditResult(d, sel0);
  return EditResult(d.withShapes([...sel, ...rest]), sel0);
}

// ───────────────────────────── select / clipboard ─────────────────────────────

Set<int> selectAll(Drawing d) => {for (var i = 0; i < d.shapes.length; i++) i};

/// Shapes to put on the clipboard (bottom-to-top order).
List<Shape> copySelection(Drawing d, Set<int> selection) => [
  for (final i in validSelection(d, selection)) d.shapes[i],
];

/// Removes the selection; returns the cut shapes alongside the result.
(EditResult, List<Shape>) cutSelection(Drawing d, Set<int> selection) {
  final clip = copySelection(d, selection);
  final r = removeShapes(d, selection, selection);
  return (EditResult(r.drawing, const {}), clip);
}

/// Appends [clip] offset by [offset] and selects the pasted shapes.
EditResult pasteShapes(Drawing d, List<Shape> clip, {Vec offset = pasteOffset}) {
  if (clip.isEmpty) return EditResult(d, const {});
  final m = Affine.translation(offset.x, offset.y);
  final base = d.shapes.length;
  return EditResult(d.withShapes([...d.shapes, for (final s in clip) transformShape(s, m)]), {
    for (var k = 0; k < clip.length; k++) base + k,
  }, message: '${clip.length} item${clip.length == 1 ? '' : 's'} pasted');
}
