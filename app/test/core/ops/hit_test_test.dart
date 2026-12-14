import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/model/drawing.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/core/ops/hit_test.dart';
import 'package:pompedin/core/util/color.dart';

PathShape line(Vec a, Vec b, {double width = 4, Rgba? stroke = Rgba.black}) => PathShape(
  subpaths: [
    BezierPath([Segment(a), Segment(b)]),
  ],
  strokeColor: stroke,
  strokeWidth: width,
);

PathShape square(double x, double y, double s, {Rgba? fill = Rgba.white, Rgba? stroke}) =>
    PathShape(
      subpaths: [
        BezierPath([
          Segment(Vec(x, y)),
          Segment(Vec(x + s, y)),
          Segment(Vec(x + s, y + s)),
          Segment(Vec(x, y + s)),
        ], closed: true),
      ],
      fillColor: fill,
      strokeColor: stroke,
      strokeWidth: stroke == null ? 0 : 2,
    );

void main() {
  group('hitShape', () {
    test('stroke hits within width/2 + tol and misses beyond', () {
      final s = line(const Vec(0, 0), const Vec(100, 0), width: 10);
      expect(hitShape(s, 0, const Vec(50, 12.9), 8), isNotNull);
      expect(hitShape(s, 0, const Vec(50, 13.1), 8), isNull);
      final h = hitShape(s, 0, const Vec(50, 3), 8)!;
      expect(h.kind, HitKind.stroke);
      expect(h.edge, const EdgeRef(0, 0));
      expect(h.distance, closeTo(3, 1e-6));
    });

    test('fill hits only inside filled shapes', () {
      final filled = square(0, 0, 100);
      expect(hitShape(filled, 0, const Vec(50, 50), 1)!.kind, HitKind.fill);
      expect(hitShape(filled, 0, const Vec(150, 50), 1), isNull);
      final hollow = square(0, 0, 100, fill: null, stroke: Rgba.black);
      expect(hitShape(hollow, 0, const Vec(50, 50), 1), isNull);
      expect(hitShape(hollow, 0, const Vec(1, 50), 1)!.kind, HitKind.stroke);
      expect(hitShape(filled, 0, const Vec(50, 50), 1, fill: false), isNull);
    });

    test('even-odd compound path has a hole', () {
      final outer = square(0, 0, 100).subpaths.first;
      final inner = square(25, 25, 50).subpaths.first;
      final s = PathShape(subpaths: [outer, inner], fillColor: Rgba.black, evenOdd: true);
      expect(hitShape(s, 0, const Vec(10, 10), 0), isNotNull);
      expect(hitShape(s, 0, const Vec(50, 50), 0), isNull);
      expect(pathShapeContains(s, const Vec(50, 50)), isFalse);
    });

    test('texture strokes hit by guide distance, not stamp bbox', () {
      final t = const TextureStroke(
        guide: BezierPath([Segment(Vec(0, 0)), Segment(Vec(100, 0))]),
        texture: 'x.png',
        color: Rgba.black,
        size: 10,
      );
      expect(hitShape(t, 0, const Vec(50, 12), 8), isNotNull);
      expect(hitShape(t, 0, const Vec(50, 14), 8), isNull);
    });

    test('pressure strokes use the local width', () {
      const s = PressureStroke(
        points: [PressurePoint(Vec(0, 0), 2), PressurePoint(Vec(100, 0), 20)],
        color: Rgba.black,
      );
      expect(hitShape(s, 0, const Vec(50, 10), 1), isNotNull);
      expect(hitShape(s, 0, const Vec(50, 12), 1), isNull);
    });

    test('raster hits inside its quad', () {
      const r = RasterShape(imageId: 'a', width: 20, height: 10);
      expect(hitShape(r, 0, const Vec(9, 4), 0)!.kind, HitKind.raster);
      expect(hitShape(r, 0, const Vec(11, 0), 0), isNull);
    });

    test('shapes without stroke or fill hit near the centerline', () {
      final s = line(const Vec(0, 0), const Vec(10, 0), stroke: null);
      expect(hitShape(s, 0, const Vec(5, 2), 3), isNotNull);
    });
  });

  group('drawing hit tests', () {
    final d = Drawing([
      square(0, 0, 100), // 0 bottom
      line(const Vec(0, 50), const Vec(100, 50)), // 1
      square(200, 0, 50), // 2
    ]);

    test('topmost wins', () {
      expect(hitTest(d, const Vec(50, 50), 4)!.index, 1);
      expect(hitTest(d, const Vec(50, 20), 4)!.index, 0);
      expect(hitTest(d, const Vec(150, 20), 4), isNull);
      expect(hitTestAll(d, const Vec(50, 50), 4).map((h) => h.index), [1, 0]);
    });

    test('hitEdge finds the nearest curve of the top stroked path', () {
      final tri = const PathShape(
        subpaths: [
          BezierPath([
            Segment(Vec(0, 0)),
            Segment(Vec(100, 0)),
            Segment(Vec(100, 100)),
          ], closed: true),
        ],
        strokeColor: Rgba.black,
      );
      final dd = Drawing([tri]);
      expect(hitEdge(dd, const Vec(50, 1), 4)!.edge, const EdgeRef(0, 0));
      expect(hitEdge(dd, const Vec(99, 50), 4)!.edge, const EdgeRef(0, 1));
      expect(hitEdge(dd, const Vec(50, 50), 4)!.edge, const EdgeRef(0, 2));
      expect(hitEdge(dd, const Vec(300, 300), 4), isNull);
    });

    test('filled shapes occlude edges below', () {
      final dd = Drawing([line(const Vec(0, 50), const Vec(100, 50)), square(0, 0, 100)]);
      expect(hitEdge(dd, const Vec(50, 50), 4), isNull);
    });

    test('hitVertex returns the nearest anchor', () {
      final v = hitVertex(d, const Vec(201, 49), 5)!;
      expect(v, (shape: 2, subpath: 0, segment: 3));
      expect(hitVertex(d, const Vec(150, 150), 5), isNull);
      expect(hitVertex(d, const Vec(1, 1), 5, shapes: [2]), isNull);
    });

    test('verticesInPolygon and shapesInPolygon', () {
      const poly = [Vec(-10, -10), Vec(60, -10), Vec(60, 60), Vec(-10, 60)];
      final vs = verticesInPolygon(d, poly);
      expect(
        vs,
        containsAll([(shape: 0, subpath: 0, segment: 0), (shape: 1, subpath: 0, segment: 0)]),
      );
      expect(vs.length, 2);
      expect(shapesInPolygon(d, poly), {0, 1});
      // Marquee entirely inside a filled square still selects it.
      expect(shapesInPolygon(d, const [Vec(210, 10), Vec(220, 10), Vec(220, 20), Vec(210, 20)]), {
        2,
      });
    });
  });
}
