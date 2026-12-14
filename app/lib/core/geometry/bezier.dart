import 'dart:math' as math;

import 'vec.dart';

/// A path vertex with Paper.js-style handles: [handleIn] and [handleOut]
/// are RELATIVE to [point]. Zero handles mean a sharp corner.
///
/// [width] scales the shape's stroke width at this point (Moho-style
/// per-point line width); the stroke tapers linearly between points.
class Segment {
  const Segment(this.point, [this.handleIn = Vec.zero, this.handleOut = Vec.zero, this.width = 1]);

  final Vec point;
  final Vec handleIn;
  final Vec handleOut;
  final double width;

  bool get hasHandles => !handleIn.isZero || !handleOut.isZero;

  Segment copyWith({Vec? point, Vec? handleIn, Vec? handleOut, double? width}) => Segment(
    point ?? this.point,
    handleIn ?? this.handleIn,
    handleOut ?? this.handleOut,
    width ?? this.width,
  );

  Segment translate(Vec d) => Segment(point + d, handleIn, handleOut, width);

  /// Applies an affine transform; handles transform as vectors. [width] is
  /// relative to the shape's stroke width, which carries the scale.
  Segment transform(Affine m) =>
      Segment(m.apply(point), m.applyVector(handleIn), m.applyVector(handleOut), width);

  static Segment lerp(Segment a, Segment b, double t) => Segment(
    Vec.lerp(a.point, b.point, t),
    Vec.lerp(a.handleIn, b.handleIn, t),
    Vec.lerp(a.handleOut, b.handleOut, t),
    a.width + (b.width - a.width) * t,
  );

  @override
  bool operator ==(Object other) =>
      other is Segment &&
      other.point == point &&
      other.handleIn == handleIn &&
      other.handleOut == handleOut &&
      other.width == width;

  @override
  int get hashCode => Object.hash(point, handleIn, handleOut, width);

  @override
  String toString() => 'Segment($point, in: $handleIn, out: $handleOut, w: $width)';
}

/// One cubic curve: p0 → p3 with absolute control points p1, p2.
class Cubic {
  const Cubic(this.p0, this.p1, this.p2, this.p3);

  factory Cubic.between(Segment a, Segment b) =>
      Cubic(a.point, a.point + a.handleOut, b.point + b.handleIn, b.point);

  final Vec p0, p1, p2, p3;

  bool get isStraight => p1 == p0 && p2 == p3;

  Vec at(double t) {
    final mt = 1 - t;
    final a = mt * mt * mt, b = 3 * mt * mt * t, c = 3 * mt * t * t, d = t * t * t;
    return Vec(
      a * p0.x + b * p1.x + c * p2.x + d * p3.x,
      a * p0.y + b * p1.y + c * p2.y + d * p3.y,
    );
  }

  Vec tangentAt(double t) {
    final mt = 1 - t;
    final a = 3 * mt * mt, b = 6 * mt * t, c = 3 * t * t;
    final v = Vec(
      a * (p1.x - p0.x) + b * (p2.x - p1.x) + c * (p3.x - p2.x),
      a * (p1.y - p0.y) + b * (p2.y - p1.y) + c * (p3.y - p2.y),
    );
    if (v.isZero) return p3 - p0;
    return v;
  }

  /// Splits at [t] into two cubics (de Casteljau).
  (Cubic, Cubic) split(double t) {
    final a = Vec.lerp(p0, p1, t), b = Vec.lerp(p1, p2, t), c = Vec.lerp(p2, p3, t);
    final d = Vec.lerp(a, b, t), e = Vec.lerp(b, c, t);
    final f = Vec.lerp(d, e, t);
    return (Cubic(p0, a, d, f), Cubic(f, e, c, p3));
  }

  /// Polyline approximation including both endpoints.
  List<Vec> flatten([double tolerance = 0.5]) {
    if (isStraight) return [p0, p3];
    final approxLen = p0.distanceTo(p1) + p1.distanceTo(p2) + p2.distanceTo(p3);
    final n = math.max(2, math.min(200, (approxLen / math.max(tolerance * 4, 0.5)).ceil()));
    return [for (var i = 0; i <= n; i++) at(i / n)];
  }

  double length() {
    final pts = flatten(0.25);
    var len = 0.0;
    for (var i = 1; i < pts.length; i++) {
      len += pts[i - 1].distanceTo(pts[i]);
    }
    return len;
  }

  Rect2 get bounds {
    // Conservative but tight enough: hull of a dense flattening.
    return Rect2.fromPoints(isStraight ? [p0, p3] : flatten(0.5));
  }

  /// Nearest parameter and distance from [p] to the curve.
  ({double t, double distance, Vec point}) nearest(Vec p) {
    if (isStraight) {
      final d = p3 - p0;
      final len2 = d.lengthSquared;
      final t = len2 == 0 ? 0.0 : ((p - p0).dot(d) / len2).clamp(0.0, 1.0);
      final q = p0 + d * t;
      return (t: t, distance: q.distanceTo(p), point: q);
    }
    const steps = 48;
    var bestT = 0.0, bestD = double.infinity;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final d = at(t).distanceSquaredTo(p);
      if (d < bestD) {
        bestD = d;
        bestT = t;
      }
    }
    // Refine by bisection-style local search.
    var step = 1 / steps;
    for (var k = 0; k < 12; k++) {
      step /= 2;
      for (final cand in [bestT - step, bestT + step]) {
        if (cand < 0 || cand > 1) continue;
        final d = at(cand).distanceSquaredTo(p);
        if (d < bestD) {
          bestD = d;
          bestT = cand;
        }
      }
    }
    final q = at(bestT);
    return (t: bestT, distance: math.sqrt(bestD), point: q);
  }
}

/// A 2D affine matrix [a b c d tx ty] (Paper.js / canvas order):
///   x' = a*x + c*y + tx
///   y' = b*x + d*y + ty
class Affine {
  const Affine(this.a, this.b, this.c, this.d, this.tx, this.ty);

  static const identity = Affine(1, 0, 0, 1, 0, 0);

  factory Affine.translation(double x, double y) => Affine(1, 0, 0, 1, x, y);
  factory Affine.scaling(double sx, double sy) => Affine(sx, 0, 0, sy, 0, 0);
  factory Affine.rotation(double radians) {
    final c = math.cos(radians), s = math.sin(radians);
    return Affine(c, s, -s, c, 0, 0);
  }

  /// Builds a transform that applies [ops] about [pivot].
  factory Affine.about(Vec pivot, Affine m) =>
      Affine.translation(pivot.x, pivot.y) * m * Affine.translation(-pivot.x, -pivot.y);

  factory Affine.fromList(List<num> l) => Affine(
    l[0].toDouble(),
    l[1].toDouble(),
    l[2].toDouble(),
    l[3].toDouble(),
    l[4].toDouble(),
    l[5].toDouble(),
  );

  final double a, b, c, d, tx, ty;

  bool get isIdentity => a == 1 && b == 0 && c == 0 && d == 1 && tx == 0 && ty == 0;

  /// Composition: (this * o).apply(p) == this.apply(o.apply(p)).
  Affine operator *(Affine o) => Affine(
    a * o.a + c * o.b,
    b * o.a + d * o.b,
    a * o.c + c * o.d,
    b * o.c + d * o.d,
    a * o.tx + c * o.ty + tx,
    b * o.tx + d * o.ty + ty,
  );

  Vec apply(Vec p) => Vec(a * p.x + c * p.y + tx, b * p.x + d * p.y + ty);
  Vec applyVector(Vec v) => Vec(a * v.x + c * v.y, b * v.x + d * v.y);

  double get determinant => a * d - b * c;

  /// Average linear scale factor (used to scale stroke widths).
  double get scaleFactor => math.sqrt(determinant.abs());

  Affine? inverted() {
    final det = determinant;
    if (det.abs() < 1e-12) return null;
    return Affine(
      d / det,
      -b / det,
      -c / det,
      a / det,
      (c * ty - d * tx) / det,
      (b * tx - a * ty) / det,
    );
  }

  List<double> toList() => [a, b, c, d, tx, ty];

  @override
  bool operator ==(Object other) =>
      other is Affine &&
      other.a == a &&
      other.b == b &&
      other.c == c &&
      other.d == d &&
      other.tx == tx &&
      other.ty == ty;

  @override
  int get hashCode => Object.hash(a, b, c, d, tx, ty);

  @override
  String toString() => 'Affine($a, $b, $c, $d, $tx, $ty)';
}

/// An open or closed sequence of segments (one Paper.js `Path`).
class BezierPath {
  const BezierPath(this.segments, {this.closed = false});

  final List<Segment> segments;
  final bool closed;

  bool get isEmpty => segments.isEmpty;
  int get curveCount => segments.length < 2 ? 0 : (closed ? segments.length : segments.length - 1);

  Iterable<Cubic> get curves sync* {
    final n = segments.length;
    for (var i = 0; i < curveCount; i++) {
      yield Cubic.between(segments[i], segments[(i + 1) % n]);
    }
  }

  Cubic curveAt(int i) => Cubic.between(segments[i], segments[(i + 1) % segments.length]);

  BezierPath copyWith({List<Segment>? segments, bool? closed}) =>
      BezierPath(segments ?? this.segments, closed: closed ?? this.closed);

  BezierPath transform(Affine m) =>
      m.isIdentity ? this : BezierPath([for (final s in segments) s.transform(m)], closed: closed);

  BezierPath translate(Vec d) =>
      BezierPath([for (final s in segments) s.translate(d)], closed: closed);

  Rect2 get bounds {
    if (segments.isEmpty) return const Rect2(0, 0, 0, 0);
    if (segments.length == 1) return Rect2.fromPoints([segments.first.point]);
    var r = curveAt(0).bounds;
    for (var i = 1; i < curveCount; i++) {
      r = r.union(curveAt(i).bounds);
    }
    return r;
  }

  /// Flattened polygon (closed paths do not repeat the first point).
  List<Vec> flatten([double tolerance = 0.5]) {
    if (segments.isEmpty) return const [];
    if (segments.length == 1) return [segments.first.point];
    final out = <Vec>[];
    for (final c in curves) {
      final pts = c.flatten(tolerance);
      if (out.isEmpty) {
        out.addAll(pts);
      } else {
        out.addAll(pts.skip(1));
      }
    }
    if (closed && out.length > 1 && out.first.closeTo(out.last, 1e-9)) out.removeLast();
    return out;
  }

  double get length {
    var l = 0.0;
    for (final c in curves) {
      l += c.length();
    }
    return l;
  }

  /// Signed area of the flattened polygon (positive = clockwise in
  /// screen coordinates, y down).
  double get signedArea {
    final pts = flatten(1);
    var s = 0.0;
    for (var i = 0; i < pts.length; i++) {
      final p = pts[i], q = pts[(i + 1) % pts.length];
      s += p.x * q.y - q.x * p.y;
    }
    return s / 2;
  }

  /// Nearest curve location to [p].
  ({int curve, double t, double distance, Vec point})? nearest(Vec p) {
    if (segments.isEmpty) return null;
    if (segments.length == 1) {
      final q = segments.first.point;
      return (curve: 0, t: 0, distance: q.distanceTo(p), point: q);
    }
    ({int curve, double t, double distance, Vec point})? best;
    for (var i = 0; i < curveCount; i++) {
      final n = curveAt(i).nearest(p);
      if (best == null || n.distance < best.distance) {
        best = (curve: i, t: n.t, distance: n.distance, point: n.point);
      }
    }
    return best;
  }

  /// Even-odd point-in-polygon test against the flattened outline.
  bool containsPoint(Vec p, {bool evenOdd = false}) {
    final pts = flatten(0.75);
    if (pts.length < 3) return false;
    if (evenOdd) return polygonContainsEvenOdd(pts, p);
    return polygonWinding(pts, p) != 0;
  }

  @override
  bool operator ==(Object other) =>
      other is BezierPath && other.closed == closed && _listEq(other.segments, segments);

  @override
  int get hashCode => Object.hash(closed, Object.hashAll(segments));
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool polygonContainsEvenOdd(List<Vec> poly, Vec p) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i], b = poly[j];
    if ((a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) {
      inside = !inside;
    }
  }
  return inside;
}

int polygonWinding(List<Vec> poly, Vec p) {
  var wn = 0;
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i], b = poly[(i + 1) % poly.length];
    if (a.y <= p.y) {
      if (b.y > p.y && (b - a).cross(p - a) > 0) wn++;
    } else {
      if (b.y <= p.y && (b - a).cross(p - a) < 0) wn--;
    }
  }
  return wn;
}

/// Distance from [p] to segment [a]–[b].
double distanceToSegment(Vec p, Vec a, Vec b) {
  final d = b - a;
  final len2 = d.lengthSquared;
  if (len2 == 0) return p.distanceTo(a);
  final t = ((p - a).dot(d) / len2).clamp(0.0, 1.0);
  return p.distanceTo(a + d * t);
}

/// Ramer–Douglas–Peucker polyline reduction.
List<Vec> rdp(List<Vec> pts, double epsilon) {
  if (pts.length < 3) return List.of(pts);
  var maxD = 0.0;
  var idx = 0;
  for (var i = 1; i < pts.length - 1; i++) {
    final d = distanceToSegment(pts[i], pts.first, pts.last);
    if (d > maxD) {
      maxD = d;
      idx = i;
    }
  }
  if (maxD > epsilon) {
    final left = rdp(pts.sublist(0, idx + 1), epsilon);
    final right = rdp(pts.sublist(idx), epsilon);
    return [...left.sublist(0, left.length - 1), ...right];
  }
  return [pts.first, pts.last];
}
