import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/model/drawing.dart';
import 'package:pompedin/core/model/layer.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/core/model/resolve.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/core/util/color.dart';

Drawing line(double x0, double y0, double x1, double y1, {double width = 4}) => Drawing([
  PathShape(
    subpaths: [
      BezierPath([Segment(Vec(x0, y0)), Segment(Vec(x1, y1))]),
    ],
    strokeColor: Rgba.black,
    strokeWidth: width,
  ),
]);

DrawLayer layerWith(
  Map<int, Drawing> frames, {
  Set<int> tweens = const {},
  Map<int, LoopConfig> loops = const {},
}) => DrawLayer(id: 1, name: 'L', frames: SplayTreeMap.of(frames), tweens: tweens, loops: loops);

Vec firstPoint(Drawing d) => (d.shapes.first as PathShape).subpaths.first.segments.first.point;

void main() {
  late FrameResolver r;
  setUp(() => r = FrameResolver());

  group('hold / exposure', () {
    test('nothing before the first key', () {
      final l = layerWith({3: line(0, 0, 1, 1)});
      expect(r.resolve(l, 2), isNull);
    });

    test('held frames return the identical key drawing and write back to the key', () {
      final d = line(0, 0, 1, 1);
      final l = layerWith({2: d});
      final res = r.resolve(l, 7)!;
      expect(identical(res.drawing, d), isTrue);
      expect(res.keyFrame, 2);
      expect(res.isDerived, isFalse);
    });

    test('empty layer resolves to null', () {
      expect(r.resolve(layerWith({}), 0), isNull);
    });
  });

  group('tweens', () {
    test('linear interpolation between compatible keys', () {
      final l = layerWith({0: line(0, 0, 10, 0), 10: line(100, 0, 110, 0, width: 8)}, tweens: {0});
      final res = r.resolve(l, 5)!;
      expect(res.isTween, isTrue);
      expect(res.keyFrame, 5);
      expect(firstPoint(res.drawing).x, closeTo(50, 1e-9));
      expect((res.drawing.shapes.first as PathShape).strokeWidth, closeTo(6, 1e-9));
    });

    test('memoizes the same Drawing object for unchanged keys', () {
      final l = layerWith({0: line(0, 0, 10, 0), 10: line(100, 0, 110, 0)}, tweens: {0});
      expect(identical(r.resolve(l, 3)!.drawing, r.resolve(l, 3)!.drawing), isTrue);
    });

    test('incompatible shape counts hold the earlier key', () {
      final b = Drawing([...line(0, 0, 1, 1).shapes, ...line(2, 2, 3, 3).shapes]);
      final a = line(0, 0, 10, 0);
      final l = layerWith({0: a, 10: b}, tweens: {0});
      final res = r.resolve(l, 5)!;
      expect(identical(res.drawing, a), isTrue);
      expect(res.isTween, isFalse);
    });

    test('mismatched segment counts keep A geometry but lerp width', () {
      final a = line(0, 0, 10, 0);
      final b = Drawing([
        PathShape(
          subpaths: [
            BezierPath(const [Segment(Vec(0, 0)), Segment(Vec(5, 5)), Segment(Vec(9, 9))]),
          ],
          strokeWidth: 8,
        ),
      ]);
      final res = r.resolve(layerWith({0: a, 4: b}, tweens: {0}), 2)!;
      expect(firstPoint(res.drawing), const Vec(0, 0));
      expect((res.drawing.shapes.first as PathShape).strokeWidth, 6);
    });

    test('no tween flag means hold', () {
      final a = line(0, 0, 10, 0);
      final l = layerWith({0: a, 10: line(100, 0, 110, 0)});
      expect(identical(r.resolve(l, 5)!.drawing, a), isTrue);
    });

    test('image layers interpolate placement matrices', () {
      final l = DrawLayer(
        id: 2,
        name: 'img',
        layerKind: LayerKind.image,
        tweens: {0},
        frames: SplayTreeMap.of({
          0: Drawing(const [], imageMatrix: Affine.translation(0, 0)),
          4: Drawing(const [], imageMatrix: Affine.translation(40, 8)),
        }),
      );
      final m = r.resolve(l, 1)!.drawing.imageMatrix!;
      expect(m.tx, closeTo(10, 1e-9));
      expect(m.ty, closeTo(2, 1e-9));
    });
  });

  group('loops', () {
    // keys at 0,1,2 with a relative loop of 2 on key 2:
    // frames 3,4,5,6... show 0,1,2,0,1,2...
    final k0 = line(0, 0, 1, 0), k1 = line(1, 0, 2, 0), k2 = line(2, 0, 3, 0);

    test('relative loop cycles back through the span', () {
      final l = layerWith(
        {0: k0, 1: k1, 2: k2},
        loops: {2: const LoopConfig(mode: LoopMode.relative, value: 2)},
      );
      final seq = [for (var f = 3; f <= 8; f++) r.resolve(l, f)!.drawing];
      expect(
        seq.map(
          (d) => identical(d, k0)
              ? 0
              : identical(d, k1)
              ? 1
              : 2,
        ),
        [0, 1, 2, 0, 1, 2],
      );
      expect(r.resolve(l, 4)!.isLoop, isTrue);
      expect(r.resolve(l, 4)!.keyFrame, 4);
    });

    test('absolute loop starts at the given frame', () {
      final l = layerWith(
        {0: k0, 1: k1, 2: k2},
        loops: {2: const LoopConfig(mode: LoopMode.absolute, value: 1)},
      );
      final seq = [for (var f = 3; f <= 6; f++) r.resolve(l, f)!.drawing];
      expect(seq.map((d) => identical(d, k1) ? 1 : 2), [1, 2, 1, 2]);
    });

    test('inactive loop holds', () {
      final l = layerWith(
        {0: k0, 2: k2},
        loops: {2: const LoopConfig(active: false, mode: LoopMode.relative, value: 2)},
      );
      expect(identical(r.resolve(l, 5)!.drawing, k2), isTrue);
    });

    test('absolute value beyond the key disables the loop', () {
      final l = layerWith(
        {0: k0, 2: k2},
        loops: {2: const LoopConfig(mode: LoopMode.absolute, value: 5)},
      );
      expect(identical(r.resolve(l, 4)!.drawing, k2), isTrue);
    });

    test('loop stops at the next key', () {
      final k9 = line(9, 9, 9, 9);
      final l = layerWith(
        {0: k0, 1: k1, 9: k9},
        loops: {1: const LoopConfig(mode: LoopMode.relative, value: 1)},
      );
      expect(identical(r.resolve(l, 9)!.drawing, k9), isTrue);
    });
  });

  group('interpolateKeys / camera / layer transforms', () {
    test('holds outside the key range and lerps inside', () {
      final p = Project(
        camera: SplayTreeMap.of({
          2: const CameraKey(x: 0, y: 0, zoom: 1),
          6: const CameraKey(x: 40, y: 0, zoom: 3, rotation: 90),
        }),
      );
      expect(p.cameraAt(0).x, 0);
      expect(p.cameraAt(4).x, 20);
      expect(p.cameraAt(4).zoom, 2);
      expect(p.cameraAt(4).rotation, 45);
      expect(p.cameraAt(100).x, 40);
    });

    test('default camera is the canvas center', () {
      final p = Project(width: 800, height: 600);
      expect(p.cameraAt(3), const CameraKey(x: 400, y: 300));
      expect(p.cameraRectMatrix(3).isIdentity, isTrue);
    });

    test('layer matrix pivots on the canvas center', () {
      final p = Project(width: 100, height: 100);
      final m = p.layerMatrix(const LayerTransform(rotation: 180));
      final q = m.apply(const Vec(50, 50));
      expect(q.closeTo(const Vec(50, 50), 1e-9), isTrue);
      final q2 = m.apply(const Vec(60, 50));
      expect(q2.closeTo(const Vec(40, 50), 1e-9), isTrue);
    });

    test('export matrix with default camera maps canvas to output', () {
      final p = Project(width: 200, height: 100);
      final m = p.exportMatrix(0, 400, 200);
      expect(m.apply(const Vec(200, 100)).closeTo(const Vec(400, 200), 1e-9), isTrue);
      expect(m.apply(const Vec(0, 0)).closeTo(Vec.zero, 1e-9), isTrue);
    });
  });

  test('decompose/compose round-trips (Paper.js reference values)', () {
    const m = Affine(2, .5, -.3, 1.5, 10, 20);
    final d = decompose(m);
    expect(d.rotation * 180 / 3.141592653589793, closeTo(14.0362, 1e-4));
    expect(d.scaling.x, closeTo(2.06155, 1e-5));
    expect(d.scaling.y, closeTo(1.52797, 1e-5));
    final back = compose(d.translation, d.rotation, d.scaling, d.skewing);
    for (var i = 0; i < 6; i++) {
      expect(back.toList()[i], closeTo(m.toList()[i], 1e-9));
    }
  });
}
