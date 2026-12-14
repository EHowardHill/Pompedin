import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/model/drawing.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/core/ops/boolean_ops.dart';
import 'package:pompedin/core/ops/path_ops.dart';
import 'package:pompedin/core/ops/selection_style.dart';
import 'package:pompedin/core/ops/shape_ops.dart';
import 'package:pompedin/core/util/color.dart';

PathShape square(double x, double y, double s, {Rgba fill = Rgba.white}) => PathShape(
  subpaths: [
    BezierPath([
      Segment(Vec(x, y)),
      Segment(Vec(x + s, y)),
      Segment(Vec(x + s, y + s)),
      Segment(Vec(x, y + s)),
    ], closed: true),
  ],
  fillColor: fill,
  strokeColor: Rgba.black,
  strokeWidth: 2,
);

PathShape poly(List<Vec> pts, {bool closed = false}) => PathShape(
  subpaths: [
    BezierPath([for (final p in pts) Segment(p)], closed: closed),
  ],
  strokeColor: Rgba.black,
);

void expectVec(Vec a, Vec b, [double eps = 1e-6]) {
  expect(a.x, closeTo(b.x, eps), reason: '$a vs $b');
  expect(a.y, closeTo(b.y, eps), reason: '$a vs $b');
}

double polyArea(PathShape s) => s.subpaths.fold(0.0, (a, p) => a + p.signedArea.abs());

void main() {
  group('smoothContinuous', () {
    test('matches Paper.js continuous smoothing for an open 3-point path', () {
      final p = smoothContinuous(
        const BezierPath([Segment(Vec(0, 0)), Segment(Vec(1, 1)), Segment(Vec(2, 0))]),
      );
      final s = p.segments;
      expectVec(s[0].handleIn, Vec.zero);
      expectVec(s[0].handleOut, const Vec(1 / 3, 0.5));
      expectVec(s[1].handleIn, const Vec(-1 / 3, 0));
      expectVec(s[1].handleOut, const Vec(1 / 3, 0));
      expectVec(s[2].handleIn, const Vec(-1 / 3, 0.5));
      expectVec(s[2].handleOut, Vec.zero);
    });

    test('closed paths get symmetric (C1) handles everywhere', () {
      final p = smoothContinuous(square(0, 0, 10).subpaths.first);
      for (final s in p.segments) {
        expectVec(s.handleIn, -s.handleOut);
        expect(s.handleOut.length, greaterThan(0));
      }
      // Square symmetry (approximate: Paper pads the cyclic system by 4).
      final h = p.segments[0].handleOut;
      expect(h.x, closeTo(-h.y, 0.05));
    });

    test('two-point paths are unchanged', () {
      final b = const BezierPath([Segment(Vec(0, 0)), Segment(Vec(1, 1))]);
      expect(smoothContinuous(b), same(b));
    });
  });

  group('path utilities', () {
    test('simplify reduces anchors of a dense polyline', () {
      final pts = [for (var i = 0; i <= 50; i++) Vec(i * 2.0, math.sin(i / 8) * 20)];
      final d = Drawing([poly(pts)]);
      final r = simplifySelection(d, {0}, 4);
      final out = r.drawing.shapes.first as PathShape;
      expect(out.segmentCount, lessThan(20));
      expect(r.message, startsWith('Simplified — removed'));
      expect(simplifySelection(d, {}, 4).message, 'Select paths first');
    });

    test('close, reverse and smooth', () {
      final d = Drawing([
        poly([const Vec(0, 0), const Vec(10, 0), const Vec(10, 10)]),
      ]);
      final c = closeSelection(d, {0});
      expect((c.drawing.shapes.first as PathShape).isClosed, isTrue);
      expect(closeSelection(c.drawing, {0}).message, 'All paths already closed');

      final r = reverseSelection(d, {0}).drawing.shapes.first as PathShape;
      expect(r.subpaths.first.segments.map((s) => s.point), [
        const Vec(10, 10),
        const Vec(10, 0),
        const Vec(0, 0),
      ]);

      final sm = smoothSelection(d, {0}).drawing.shapes.first as PathShape;
      expect(sm.subpaths.first.segments[1].hasHandles, isTrue);
    });

    test('reverse keeps hidden edges on the same geometry', () {
      final open = poly([const Vec(0, 0), const Vec(10, 0), const Vec(10, 10), const Vec(0, 10)]);
      final s = open.copyWith(hiddenEdges: {const EdgeRef(0, 0)});
      final r = reverseSelection(Drawing([s]), {0}).drawing.shapes.first as PathShape;
      expect(r.hiddenEdges, {const EdgeRef(0, 2)});
      final closed = BezierPath(open.subpaths.first.segments, closed: true);
      // Closed: the closing curve (3 → 0) stays the closing curve.
      expect(reversedCurveIndex(closed, 3), 3);
      expect(reversedCurveIndex(closed, 0), 2);
      final rc = reversePath(closed);
      final orig3 = closed.curveAt(3), rev0 = rc.curveAt(reversedCurveIndex(closed, 3));
      expect({orig3.p0, orig3.p3}, {rev0.p0, rev0.p3});
    });

    test('reverse swaps handles', () {
      final b = const BezierPath([
        Segment(Vec(0, 0), Vec(-1, 0), Vec(1, 0)),
        Segment(Vec(10, 0), Vec(-2, 0), Vec(2, 0)),
      ]);
      final r = reversePath(b);
      expect(r.segments.first, const Segment(Vec(10, 0), Vec(2, 0), Vec(-2, 0)));
    });
  });

  group('arrange', () {
    final d = Drawing([square(0, 0, 10), square(50, 20, 20), square(100, 0, 10)]);

    test('flip around the selection center', () {
      final f = flipSelection(d, {0, 1}, horizontal: true);
      final b = selectionBounds(f, {0, 1})!;
      expect(b.left, closeTo(0, 1e-9));
      expect(b.right, closeTo(70, 1e-9));
      expect(geometricBounds(f.shapes[0]).left, closeTo(60, 1e-9));
      final v = flipSelection(d, {1}, horizontal: false);
      expect(geometricBounds(v.shapes[1]).top, closeTo(20, 1e-9));
      expect(identical(v.shapes[0], d.shapes[0]), isTrue);
    });

    test('align', () {
      final l = alignSelection(d, {0, 1, 2}, AlignMode.left);
      for (final s in l.shapes) {
        expect(geometricBounds(s).left, closeTo(0, 1e-9));
      }
      final b = alignSelection(d, {0, 1}, AlignMode.bottom);
      expect(geometricBounds(b.shapes[0]).bottom, closeTo(40, 1e-9));
      final c = alignSelection(d, {0, 1}, AlignMode.centerV);
      expect(geometricBounds(c.shapes[0]).center.y, closeTo(20, 1e-9));
      expect(identical(alignSelection(d, {0}, AlignMode.left), d), isTrue);
    });

    test('distribute', () {
      final dd = Drawing([square(0, 0, 10), square(10, 0, 10), square(100, 0, 10)]);
      final r = distributeSelection(dd, {0, 1, 2}, horizontal: true);
      expect(geometricBounds(r.shapes[1]).center.x, closeTo(55, 1e-9));
      expect(identical(distributeSelection(dd, {0, 1}, horizontal: true), dd), isTrue);
    });

    test('z-order', () {
      final f = bringToFront(d, {0});
      expect(identical(f.drawing.shapes[2], d.shapes[0]), isTrue);
      expect(f.selection, {2});
      final b = sendToBack(d, {1, 2});
      expect(identical(b.drawing.shapes[0], d.shapes[1]), isTrue);
      expect(identical(b.drawing.shapes[1], d.shapes[2]), isTrue);
      expect(b.selection, {0, 1});
    });

    test('select all, copy, cut, paste', () {
      expect(selectAll(d), {0, 1, 2});
      final clip = copySelection(d, {2, 0});
      expect(clip, [d.shapes[0], d.shapes[2]]);
      final (cut, shapes) = cutSelection(d, {1});
      expect(cut.drawing.shapes.length, 2);
      expect(shapes.single, same(d.shapes[1]));
      final p = pasteShapes(d, clip);
      expect(p.drawing.shapes.length, 5);
      expect(p.selection, {3, 4});
      expect(geometricBounds(p.drawing.shapes[3]).left, closeTo(10, 1e-9));
      expect(geometricBounds(p.drawing.shapes[3]).top, closeTo(10, 1e-9));
    });

    test('translate / rotate / scale selection', () {
      final t = translateSelection(d, {0}, const Vec(5, 5));
      expect(geometricBounds(t.shapes[0]).left, 5);
      final r = rotateSelection(d, {0}, 90);
      final rb = geometricBounds(r.shapes[0]);
      expect(rb.width, closeTo(10, 1e-9));
      expect(rb.center.x, closeTo(5, 1e-9));
      final s = scaleSelection(d, {0}, 2, 3);
      final sb = geometricBounds(s.shapes[0]);
      expect(sb.width, closeTo(20, 1e-9));
      expect(sb.height, closeTo(30, 1e-9));
      expect(sb.center.x, closeTo(5, 1e-9));
      // Path stroke width is kept when scaling.
      expect((s.shapes[0] as PathShape).strokeWidth, 2);
    });
  });

  group('shape ops', () {
    test('transformShape scales pressure widths by the average axis scale', () {
      const s = PressureStroke(points: [PressurePoint(Vec(1, 0), 4, 0)], color: Rgba.black);
      final t = transformShape(s, Affine.scaling(2, 4)) as PressureStroke;
      expect(t.points.first.width, 12);
      expect(t.points.first.point, const Vec(2, 0));
      final f = transformShape(s, Affine.scaling(-1, 1)) as PressureStroke;
      expect(f.points.first.angle.abs(), closeTo(180, 1e-9));
    });

    test('deleteVertices removes points, empty shapes and remaps selection', () {
      final d = Drawing([
        poly([const Vec(0, 0), const Vec(1, 0), const Vec(2, 0)]),
        poly([const Vec(5, 5), const Vec(6, 6)]),
        poly([const Vec(9, 9), const Vec(8, 8)]),
      ]);
      final r = deleteVertices(
        d,
        {0, 1, 2},
        [
          (shape: 0, subpath: 0, segment: 1),
          (shape: 1, subpath: 0, segment: 0),
          (shape: 1, subpath: 0, segment: 1),
        ],
      );
      expect(r.drawing.shapes.length, 2);
      expect((r.drawing.shapes[0] as PathShape).subpaths.first.segments.length, 2);
      expect(r.selection, {0, 1});
      expect(r.message, 'Points deleted');
    });

    test('transformVertices and setVertex', () {
      final d = Drawing([
        poly([const Vec(0, 0), const Vec(1, 0)]),
      ]);
      final m = transformVertices(d, [
        (shape: 0, subpath: 0, segment: 1),
      ], Affine.translation(5, 0));
      expect(vertexAt(m, (shape: 0, subpath: 0, segment: 1))!.point, const Vec(6, 0));
      expect(vertexAt(m, (shape: 0, subpath: 0, segment: 0))!.point, Vec.zero);
      final h = setVertex(d, (
        shape: 0,
        subpath: 0,
        segment: 0,
      ), const Segment(Vec.zero, Vec.zero, Vec(3, 3)));
      expect(vertexAt(h, (shape: 0, subpath: 0, segment: 0))!.handleOut, const Vec(3, 3));
      expect(verticesOf(d, {0}).length, 2);
      expect(verticesCenter(d, verticesOf(d, {0})), const Vec(0.5, 0));
    });

    test('vertex access covers pressure and texture strokes', () {
      const p = PressureStroke(
        points: [PressurePoint(Vec(0, 0), 2), PressurePoint(Vec(4, 0), 3)],
        color: Rgba.black,
      );
      final moved =
          transformVertices(Drawing([p]), [
                (shape: 0, subpath: 0, segment: 1),
              ], Affine.translation(0, 2)).shapes.first
              as PressureStroke;
      expect(moved.points[1].point, const Vec(4, 2));
      expect(moved.points[1].width, 3);
    });

    test('removeShapes remaps selection', () {
      final d = Drawing([square(0, 0, 1), square(1, 1, 1), square(2, 2, 1)]);
      final r = removeShapes(d, {0, 2}, [1]);
      expect(r.selection, {0, 1});
      expect(remapVerticesAfterRemoval([(shape: 2, subpath: 0, segment: 1)], {1}), {
        (shape: 1, subpath: 0, segment: 1),
      });
    });

    test('stageToLocalTransform conjugates by the layer matrix', () {
      final layer = Affine.translation(100, 0) * Affine.scaling(2, 2);
      final stage = Affine.translation(10, 0);
      final local = stageToLocalTransform(stage, layer);
      expectVec(local.apply(Vec.zero), const Vec(5, 0));
    });
  });

  group('booleans', () {
    final a = square(0, 0, 100);
    final b = square(50, 50, 100, fill: Rgba.black);

    test('union / subtract / intersect / exclude areas', () {
      final u = booleanShapes(a, b, BoolOp.union)!;
      expect(polyArea(u), closeTo(17500, 300));
      expect(u.fillColor, Rgba.white);
      final s = booleanShapes(a, b, BoolOp.subtract)!;
      expect(polyArea(s), closeTo(7500, 300));
      final i = booleanShapes(a, b, BoolOp.intersect)!;
      expect(polyArea(i), closeTo(2500, 150));
      final ib = i.bounds;
      expect(ib.left, closeTo(50 - 1, 1.5));
      final x = booleanShapes(a, b, BoolOp.exclude)!;
      expect(x.subpaths.length, greaterThanOrEqualTo(2));
    });

    test('disjoint intersect is empty', () {
      expect(booleanShapes(a, square(500, 500, 10), BoolOp.intersect), isNull);
    });

    test('booleanSelection validates and replaces both shapes', () {
      final d = Drawing([a, b, square(300, 300, 5)]);
      expect(booleanSelection(d, {0}, BoolOp.union).message, 'Select exactly two paths');
      final open = Drawing([
        a,
        poly([const Vec(0, 0), const Vec(1, 1)]),
      ]);
      expect(booleanSelection(open, {0, 1}, BoolOp.union).message, 'Both paths must be closed');
      final r = booleanSelection(d, {0, 1}, BoolOp.union);
      expect(r.drawing.shapes.length, 2);
      expect(r.selection, {0});
      expect(identical(r.drawing.shapes[1], d.shapes[2]), isTrue);
    });
  });

  group('selection style', () {
    final d = Drawing([
      square(0, 0, 10),
      poly([const Vec(0, 0), const Vec(1, 1)]),
      const TextureStroke(
        guide: BezierPath([Segment(Vec(0, 0)), Segment(Vec(5, 0))]),
        texture: 'a.png',
        color: Rgba.black,
        size: 8,
        pressures: [4, 8],
      ),
      const PressureStroke(
        points: [PressurePoint(Vec(0, 0), 2), PressurePoint(Vec(4, 0), 4)],
        color: Rgba.black,
      ),
    ]);

    SelectionStyle? read(Set<int> sel) => readSelectionStyle(
      d,
      sel,
      defaultWidth: 4,
      defaultStroke: Rgba.black,
      defaultFill: Rgba.white,
      defaultStrokeOn: true,
      defaultFillOn: false,
    );

    test('read from the first selected shape', () {
      expect(read({}), isNull);
      final s = read({1, 0})!;
      expect(s.width, 2);
      expect(s.fill, isTrue);
      expect(s.stroke, isTrue);
      final o = read({1})!;
      expect(o.fill, isFalse);
      expect(read({2})!.texture, 'a.png');
      expect(read({2})!.width, 8);
    });

    test('apply width, colors and toggles', () {
      const red = Rgba(1, 0, 0);
      final w = applySelectionStyle(d, {0, 2, 3}, const SetWidth(16));
      expect((w.shapes[0] as PathShape).strokeWidth, 16);
      expect((w.shapes[2] as TextureStroke).size, 16);
      expect((w.shapes[2] as TextureStroke).pressures, [8, 16]);
      expect((w.shapes[3] as PressureStroke).maxWidth, 16);

      final f = applySelectionStyle(d, {0, 1}, const SetFillColor(red));
      expect((f.shapes[0] as PathShape).fillColor, red);
      expect((f.shapes[1] as PathShape).fillColor, isNull); // only if it had fill

      final on = applySelectionStyle(d, {1}, const EnableFill(true, red));
      expect((on.shapes[1] as PathShape).fillColor, red);
      final off = applySelectionStyle(d, {0}, const EnableStroke(false, red));
      expect((off.shapes[0] as PathShape).strokeColor, isNull);

      final tex = applySelectionStyle(d, {2}, const SetTexture('b.png'));
      expect((tex.shapes[2] as TextureStroke).texture, 'b.png');
      expect(identical(applySelectionStyle(d, {2}, const SetTexture(null)), d), isTrue);
      final sc = applySelectionStyle(d, {3}, const SetStrokeColor(red));
      expect((sc.shapes[3] as PressureStroke).color, red);
    });
  });
}
