import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/simplify.dart';
import 'package:pompedin/core/geometry/vec.dart';

void main() {
  group('Vec', () {
    test('normalize keeps zero vectors zero', () {
      expect(Vec.zero.normalize(5), Vec.zero);
      expect(const Vec(3, 4).normalize(10).length, closeTo(10, 1e-9));
    });

    test('rotate about a center', () {
      final r = const Vec(2, 1).rotate(math.pi / 2, const Vec(1, 1));
      expect(r.x, closeTo(1, 1e-9));
      expect(r.y, closeTo(2, 1e-9));
    });
  });

  group('Affine', () {
    test('composition applies right-to-left', () {
      final m = Affine.translation(10, 0) * Affine.scaling(2, 2);
      expect(m.apply(const Vec(1, 1)), const Vec(12, 2));
    });

    test('inverse round-trips', () {
      final m = Affine.translation(5, -3) * Affine.rotation(0.7) * Affine.scaling(2, 3);
      final inv = m.inverted()!;
      final p = inv.apply(m.apply(const Vec(4, 9)));
      expect(p.closeTo(const Vec(4, 9), 1e-9), isTrue);
    });

    test('singular matrix has no inverse', () {
      expect(Affine.scaling(0, 1).inverted(), isNull);
    });
  });

  group('Cubic', () {
    const c = Cubic(Vec(0, 0), Vec(0, 10), Vec(10, 10), Vec(10, 0));

    test('evaluates endpoints and midpoint', () {
      expect(c.at(0), const Vec(0, 0));
      expect(c.at(1), const Vec(10, 0));
      expect(c.at(0.5).x, closeTo(5, 1e-9));
      expect(c.at(0.5).y, closeTo(7.5, 1e-9));
    });

    test('split halves join at the split point', () {
      final (a, b) = c.split(0.3);
      expect(a.p3.closeTo(c.at(0.3), 1e-9), isTrue);
      expect(b.p0, a.p3);
      expect(a.at(0.5).closeTo(c.at(0.15), 1e-9), isTrue);
    });

    test('nearest finds the closest point', () {
      final n = c.nearest(const Vec(5, 20));
      expect(n.t, closeTo(0.5, 1e-3));
      expect(n.distance, closeTo(12.5, 1e-3));
    });
  });

  group('BezierPath', () {
    final square = BezierPath(const [
      Segment(Vec(0, 0)),
      Segment(Vec(10, 0)),
      Segment(Vec(10, 10)),
      Segment(Vec(0, 10)),
    ], closed: true);

    test('curve count respects closed flag', () {
      expect(square.curveCount, 4);
      expect(square.copyWith(closed: false).curveCount, 3);
    });

    test('bounds, length and area', () {
      final b = square.bounds;
      expect([b.left, b.top, b.right, b.bottom], [0, 0, 10, 10]);
      expect(square.length, closeTo(40, 1e-9));
      expect(square.signedArea.abs(), closeTo(100, 1e-9));
    });

    test('point containment', () {
      expect(square.containsPoint(const Vec(5, 5)), isTrue);
      expect(square.containsPoint(const Vec(15, 5)), isFalse);
    });

    test('transform moves every segment', () {
      final t = square.transform(Affine.translation(1, 2));
      expect(t.segments.first.point, const Vec(1, 2));
    });
  });

  group('fitCurve (Paper.js PathFitter port)', () {
    test('collinear points collapse to a single curve', () {
      final pts = [for (var i = 0; i <= 20; i++) Vec(i.toDouble(), 0)];
      final segs = fitCurve(pts, 2.5);
      expect(segs.length, 2);
      expect(segs.first.point, const Vec(0, 0));
      expect(segs.last.point, const Vec(20, 0));
    });

    test('fitted curve stays within tolerance of the input', () {
      final pts = [for (var i = 0; i <= 60; i++) Vec(i * 2.0, 30 * math.sin(i / 60 * math.pi * 2))];
      final segs = fitCurve(pts, 2.5);
      final path = BezierPath(segs);
      expect(segs.length, lessThan(pts.length ~/ 3));
      for (final p in pts) {
        expect(path.nearest(p)!.distance, lessThan(4.0));
      }
    });

    test('duplicate consecutive points are ignored', () {
      final segs = fitCurve(const [Vec(0, 0), Vec(0, 0), Vec(5, 5), Vec(5, 5)], 1);
      expect(segs.length, 2);
    });

    test('empty and single-point input', () {
      expect(fitCurve(const [], 1), isEmpty);
      expect(fitCurve(const [Vec(1, 1)], 1).single.point, const Vec(1, 1));
    });
  });

  test('rdp keeps endpoints and corners', () {
    final pts = [const Vec(0, 0), const Vec(5, 0.1), const Vec(10, 0), const Vec(10, 10)];
    final out = rdp(pts, 1);
    expect(out, [const Vec(0, 0), const Vec(10, 0), const Vec(10, 10)]);
  });
}
