import 'dart:math' as math;

/// Immutable 2D vector used by all geometry code.
///
/// Kept separate from `dart:ui`'s `Offset` so the document model and the
/// geometry algorithms stay pure Dart (testable without a Flutter binding)
/// and so we control equality/hash semantics for serialization.
class Vec {
  const Vec(this.x, this.y);

  static const zero = Vec(0, 0);

  final double x;
  final double y;

  Vec operator +(Vec o) => Vec(x + o.x, y + o.y);
  Vec operator -(Vec o) => Vec(x - o.x, y - o.y);
  Vec operator *(double s) => Vec(x * s, y * s);
  Vec operator /(double s) => Vec(x / s, y / s);
  Vec operator -() => Vec(-x, -y);

  double dot(Vec o) => x * o.x + y * o.y;
  double cross(Vec o) => x * o.y - y * o.x;

  double get length => math.sqrt(x * x + y * y);
  double get lengthSquared => x * x + y * y;
  double get angle => math.atan2(y, x);

  double distanceTo(Vec o) {
    final dx = x - o.x, dy = y - o.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  double distanceSquaredTo(Vec o) {
    final dx = x - o.x, dy = y - o.y;
    return dx * dx + dy * dy;
  }

  /// Scales to [len]. A zero vector stays zero (Paper.js semantics).
  Vec normalize([double len = 1]) {
    final cur = length;
    final s = cur != 0 ? len / cur : 0.0;
    return Vec(x * s, y * s);
  }

  Vec rotate(double radians, [Vec center = Vec.zero]) {
    final c = math.cos(radians), s = math.sin(radians);
    final dx = x - center.x, dy = y - center.y;
    return Vec(center.x + dx * c - dy * s, center.y + dx * s + dy * c);
  }

  Vec perpendicular() => Vec(-y, x);

  static Vec lerp(Vec a, Vec b, double t) => Vec(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);

  bool get isZero => x == 0 && y == 0;

  bool closeTo(Vec o, [double eps = 1e-9]) => (x - o.x).abs() <= eps && (y - o.y).abs() <= eps;

  @override
  bool operator ==(Object other) => other is Vec && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'Vec(${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)})';
}

/// Axis-aligned rectangle.
class Rect2 {
  const Rect2(this.left, this.top, this.right, this.bottom);

  factory Rect2.fromPoints(Iterable<Vec> pts) {
    var l = double.infinity, t = double.infinity;
    var r = double.negativeInfinity, b = double.negativeInfinity;
    for (final p in pts) {
      if (p.x < l) l = p.x;
      if (p.y < t) t = p.y;
      if (p.x > r) r = p.x;
      if (p.y > b) b = p.y;
    }
    if (l == double.infinity) return const Rect2(0, 0, 0, 0);
    return Rect2(l, t, r, b);
  }

  final double left, top, right, bottom;

  double get width => right - left;
  double get height => bottom - top;
  Vec get center => Vec((left + right) / 2, (top + bottom) / 2);
  bool get isEmpty => width <= 0 && height <= 0;

  bool contains(Vec p) => p.x >= left && p.x <= right && p.y >= top && p.y <= bottom;

  Rect2 inflate(double d) => Rect2(left - d, top - d, right + d, bottom + d);

  Rect2 union(Rect2 o) => Rect2(
    math.min(left, o.left),
    math.min(top, o.top),
    math.max(right, o.right),
    math.max(bottom, o.bottom),
  );

  bool intersects(Rect2 o) =>
      left <= o.right && o.left <= right && top <= o.bottom && o.top <= bottom;

  @override
  String toString() => 'Rect2($left, $top, $right, $bottom)';
}
