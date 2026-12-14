import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/model/drawing.dart';
import 'package:pompedin/core/model/layer.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/core/ops/shape_ops.dart';
import 'package:pompedin/core/util/color.dart';
import 'package:pompedin/editor/tool.dart';
import 'package:pompedin/tools/tools.dart';

import 'tool_harness.dart';

PathShape square(double x, double y, double s, {Rgba? fill, Rgba? stroke = Rgba.black}) =>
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
      strokeWidth: 4,
    );

void main() {
  late Harness h;

  setUp(() => h = Harness());

  void brush(BrushSettings Function(BrushSettings) edit) =>
      h.doc.setBrush(edit(h.doc.project.brush));

  group('brush', () {
    test('a drag creates one fitted PathShape and selects it', () {
      h.use(ToolId.brush);
      final pts = Harness.wave(const Vec(100, 100));
      h.drag(pts);
      final shapes = h.doc.activeDrawing.shapes;
      expect(shapes.length, 1);
      final s = shapes.single as PathShape;
      expect(s.strokeColor, Rgba.black);
      expect(s.fillColor, isNull);
      expect(s.cap, StrokeCap.round);
      expect(s.join, StrokeJoin.round);
      expect(s.strokeWidth, 4);
      expect(s.subpaths.single.closed, isFalse);
      expect(s.segmentCount, inInclusiveRange(2, pts.length ~/ 2));
      expect(s.subpaths.single.segments.first.point, pts.first);
      expect(h.doc.selection, {0});
      expect(h.doc.activeLayer!.frames.keys, [0]);
      // One undo step.
      h.doc.undo();
      expect(h.doc.activeDrawing.shapes, isEmpty);
      expect(h.doc.canUndo, isFalse);
    });

    test('points closer than the minimum distance are dropped', () {
      h.use(ToolId.brush);
      h.drag([const Vec(10, 10), const Vec(10.5, 10), const Vec(11, 10), const Vec(40, 10)]);
      final s = h.doc.activeDrawing.shapes.single as PathShape;
      expect(s.subpaths.single.segments.length, 2);
    });

    test('a click makes a dot', () {
      h.use(ToolId.brush);
      h.click(const Vec(50, 50));
      final s = h.doc.activeDrawing.shapes.single as PathShape;
      expect(s.subpaths.single.segments.length, 2);
    });

    test('auto fill closes the path; stroke off has no stroke colour', () {
      brush((b) => b.copyWith(autoFill: true, autoStroke: false));
      h.use(ToolId.brush);
      h.drag(Harness.wave(const Vec(100, 100)));
      final s = h.doc.activeDrawing.shapes.single as PathShape;
      expect(s.strokeColor, isNull);
      expect(s.fillColor, h.doc.project.brush.fillColor);
      expect(s.subpaths.single.closed, isTrue);
    });

    test('pressure gives an editable path with per-point widths', () {
      brush((b) => b.copyWith(pressure: true, size: 10));
      h.use(ToolId.brush);
      h.drag(
        [const Vec(0, 0), const Vec(10, 0), const Vec(20, 0), const Vec(30, 0)],
        pressures: [0.5, 1.0, 0.25, 0.01],
      );
      final s = h.doc.activeDrawing.shapes.single as PathShape;
      expect(s.strokeWidth, 10);
      expect(s.strokeColor, Rgba.black);
      final segs = s.subpaths.single.segments;
      expect(segs.first.width, 0.5);
      // The lightest touch keeps a hairline (0.5 px of a 10 px brush).
      expect(segs.last.width, closeTo(0.05, 1e-9));
    });

    test('pressure with stroke off draws nothing without fill', () {
      brush((b) => b.copyWith(pressure: true, autoStroke: false));
      h.use(ToolId.brush);
      h.drag(Harness.line(const Vec(0, 0), const Vec(40, 0)));
      expect(h.doc.activeDrawing.shapes, isEmpty);
    });

    test('taper start and end narrow the stroke to points', () {
      brush((b) => b.copyWith(taperStart: true, taperEnd: true, size: 8));
      h.use(ToolId.brush);
      h.drag(Harness.wave(const Vec(100, 100)));
      final s = h.doc.activeDrawing.shapes.single as PathShape;
      final w = [for (final g in s.subpaths.single.segments) g.width];
      expect(w.first, 0);
      expect(w.last, 0);
      expect(w.reduce(math.max), greaterThan(0.8));
      expect(s.maxStrokeWidth, lessThanOrEqualTo(8));
    });

    test('plain strokes keep uniform width', () {
      h.use(ToolId.brush);
      h.drag(Harness.wave(const Vec(100, 100)));
      final s = h.doc.activeDrawing.shapes.single as PathShape;
      expect(s.subpaths.single.segments.every((g) => g.width == 1), isTrue);
    });

    test('texture strokes store the brush parameters; fill goes below', () {
      brush(
        (b) => b.copyWith(
          texture: () => 'Cinemint Brush.png',
          autoFill: true,
          spacing: 70,
          rotation: 15,
          angleJitter: 30,
          posJitter: 20,
          size: 12,
        ),
      );
      h.use(ToolId.brush);
      h.drag(Harness.wave(const Vec(100, 100)));
      final shapes = h.doc.activeDrawing.shapes;
      expect(shapes.length, 2);
      final fill = shapes[0] as PathShape;
      expect(fill.fillColor, h.doc.project.brush.fillColor);
      expect(fill.hasStroke, isFalse);
      expect(fill.subpaths.single.closed, isTrue);
      final t = shapes[1] as TextureStroke;
      expect(t.texture, 'Cinemint Brush.png');
      expect(t.size, 12);
      expect(t.spacing, 70);
      expect(t.rotation, 15);
      expect(t.angleJitter, 30);
      expect(t.posJitter, 20);
      expect(t.pressures, isEmpty);
      expect(t.seed, inInclusiveRange(-0x80000000, 0x7fffffff));
      expect(h.doc.selection, {1});
    });

    test('pressure texture strokes keep widths in pressures', () {
      brush((b) => b.copyWith(texture: () => 'a.png', pressure: true, size: 8));
      h.use(ToolId.brush);
      h.drag([const Vec(0, 0), const Vec(10, 0), const Vec(20, 5)], pressures: [0.5, 1, 0.75]);
      final t = h.doc.activeDrawing.shapes.single as TextureStroke;
      expect(t.pressures, [4, 8, 6]);
      expect(t.guide.segments.length, greaterThanOrEqualTo(2));
    });

    test('symmetry mirrors around the canvas center', () {
      brush((b) => b.copyWith(symmetryH: true));
      h.use(ToolId.brush);
      h.drag(Harness.line(const Vec(100, 100), const Vec(200, 120)));
      final shapes = h.doc.activeDrawing.shapes;
      expect(shapes.length, 2);
      final b0 = geometricBounds(shapes[0]), b1 = geometricBounds(shapes[1]);
      expect(b1.left, closeTo(640 - b0.right, 1e-6));
      expect(b1.top, closeTo(b0.top, 1e-6));
      expect(h.doc.selection, {0});

      brush((b) => b.copyWith(symmetryV: true, symmetryVPos: () => 100));
      h.drag(Harness.line(const Vec(10, 10), const Vec(50, 30)));
      final all = h.doc.activeDrawing.shapes;
      expect(all.length, 6);
      final v = geometricBounds(all[4]); // V mirror of the new stroke
      expect(v.bottom, closeTo(200 - 10, 1e-6));
    });

    test('symmetry axes follow the camera', () {
      h.doc.setCameraKey(0, const CameraKey(x: 420, y: 240));
      brush((b) => b.copyWith(symmetryH: true));
      h.use(ToolId.brush);
      h.drag(Harness.line(const Vec(400, 100), const Vec(410, 100)));
      final b1 = geometricBounds(h.doc.activeDrawing.shapes[1]);
      expect(b1.left, closeTo(430, 1e-6)); // mirrored about x = 420
    });

    test('strokes are stored in layer-local space', () {
      final id = h.doc.activeLayer!.id;
      h.doc.setLayerTransform(id, const LayerTransform(x: 100, y: 50));
      h.use(ToolId.brush);
      h.drag(Harness.line(const Vec(200, 200), const Vec(260, 200)));
      final s = h.doc.activeDrawing.shapes.single as PathShape;
      expect(s.subpaths.single.segments.first.point, const Vec(100, 150));
    });

    test('locked and image layers refuse', () {
      final id = h.doc.activeLayer!.id;
      h.doc.updateNode(id, (n) => n.withBase(locked: true));
      h.use(ToolId.brush);
      h.drag(Harness.line(const Vec(0, 0), const Vec(50, 0)));
      expect(h.doc.activeDrawing.shapes, isEmpty);
      expect(h.notices, contains('Layer is locked'));

      final img = h.doc.addLayer(kind: LayerKind.image, imageId: 'x');
      h.doc.setActive(img.id);
      h.drag(Harness.line(const Vec(0, 0), const Vec(50, 0)));
      expect(h.doc.activeLayer!.frames.values.every((d) => d.shapes.isEmpty), isTrue);
    });

    test('drawing stops playback', () {
      h.editor.play();
      h.use(ToolId.brush);
      h.drag(Harness.line(const Vec(0, 0), const Vec(50, 0)));
      expect(h.editor.playing, isFalse);
      expect(h.doc.activeDrawing.shapes.length, 1);
    });
  });

  group('eraser', () {
    test('removes touched shapes with one undo step per gesture', () {
      h.doc.writeActiveDrawing(
        Drawing([square(0, 0, 50), square(100, 0, 50), square(300, 300, 10)]),
      );
      h.doc.selection = {2};
      h.use(ToolId.eraser);
      h.drag(Harness.line(const Vec(25, -2), const Vec(125, -2)));
      final shapes = h.doc.activeDrawing.shapes;
      expect(shapes.length, 1);
      expect(geometricBounds(shapes.single).left, 300);
      h.doc.undo();
      expect(h.doc.activeDrawing.shapes.length, 3);
    });

    test('missing everything records nothing', () {
      h.doc.writeActiveDrawing(Drawing([square(0, 0, 50)]));
      h.use(ToolId.eraser);
      h.click(const Vec(400, 400));
      expect(h.doc.canUndo, isFalse);
    });
  });

  group('fill', () {
    test('recolours the hit shape', () {
      h.doc.writeActiveDrawing(
        Drawing([
          square(0, 0, 50),
          const PressureStroke(
            points: [PressurePoint(Vec(200, 200), 4), PressurePoint(Vec(250, 200), 4)],
            color: Rgba.black,
          ),
        ]),
      );
      const red = Rgba(1, 0, 0);
      h.doc.setBrush(h.doc.project.brush.copyWith(fillColor: red, strokeColor: Rgba.white));
      h.use(ToolId.fill);
      h.click(const Vec(1, 25));
      final s = h.doc.activeDrawing.shapes[0] as PathShape;
      expect(s.fillColor, red);
      expect(s.strokeColor, Rgba.white);
      h.click(const Vec(225, 201));
      expect((h.doc.activeDrawing.shapes[1] as PressureStroke).color, red);
    });
  });

  group('hide edge', () {
    test('toggles the edge under the pointer and reveals it again', () {
      h.doc.writeActiveDrawing(Drawing([square(100, 100, 100)]));
      h.use(ToolId.hideEdge);
      h.click(const Vec(150, 101));
      var s = h.doc.activeDrawing.shapes.single as PathShape;
      expect(s.hiddenEdges, {const EdgeRef(0, 0)});
      expect(h.notices.last, '1 edge hidden');
      // A gesture that starts on a hidden edge reveals.
      h.drag([const Vec(150, 100), const Vec(199, 150)]);
      s = h.doc.activeDrawing.shapes.single as PathShape;
      expect(s.hiddenEdges, isEmpty);
      expect(h.notices.last, '1 edge revealed');
    });

    test('a hide gesture hides several edges', () {
      h.doc.writeActiveDrawing(Drawing([square(100, 100, 100)]));
      h.use(ToolId.hideEdge);
      h.drag([const Vec(150, 100), const Vec(200, 150), const Vec(150, 200)]);
      final s = h.doc.activeDrawing.shapes.single as PathShape;
      expect(s.hiddenEdges, {const EdgeRef(0, 0), const EdgeRef(0, 1), const EdgeRef(0, 2)});
      h.doc.undo();
      expect((h.doc.activeDrawing.shapes.single as PathShape).hiddenEdges, isEmpty);
    });
  });

  test('buildTools covers every ToolId', () {
    final tools = buildTools(h.editor);
    for (final id in ToolId.values) {
      expect(tools[id]!.id, id);
    }
  });
}
