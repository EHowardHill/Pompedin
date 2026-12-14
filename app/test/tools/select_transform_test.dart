import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/model/drawing.dart';
import 'package:pompedin/core/model/layer.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/core/model/resolve.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/core/ops/boolean_ops.dart';
import 'package:pompedin/core/ops/path_ops.dart';
import 'package:pompedin/core/ops/selection_style.dart';
import 'package:pompedin/core/ops/shape_ops.dart';
import 'package:pompedin/core/util/color.dart';
import 'package:pompedin/editor/editor.dart';
import 'package:pompedin/editor/tool.dart';
import 'package:pompedin/tools/tools.dart';

import 'tool_harness.dart';

PathShape square(double x, double y, double s) => PathShape(
  subpaths: [
    BezierPath([
      Segment(Vec(x, y)),
      Segment(Vec(x + s, y)),
      Segment(Vec(x + s, y + s)),
      Segment(Vec(x, y + s)),
    ], closed: true),
  ],
  fillColor: Rgba.white,
  strokeColor: Rgba.black,
  strokeWidth: 2,
);

void expectBounds(Shape s, double l, double t, double r, double b, [double eps = 1e-6]) {
  final g = geometricBounds(s);
  expect(g.left, closeTo(l, eps), reason: 'left');
  expect(g.top, closeTo(t, eps), reason: 'top');
  expect(g.right, closeTo(r, eps), reason: 'right');
  expect(g.bottom, closeTo(b, eps), reason: 'bottom');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Harness h;

  setUp(() {
    h = Harness();
    // 0: (100,100)-(200,200), 1: (300,100)-(350,150)
    h.doc.writeActiveDrawing(Drawing([square(100, 100, 100), square(300, 100, 50)]));
  });

  Drawing d() => h.doc.activeDrawing;
  SelectTool select() => h.editor.toolFor(ToolId.select) as SelectTool;

  group('select tool — object mode', () {
    test('click, shift-click and click on empty', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150));
      expect(h.doc.selection, {0});
      h.click(const Vec(320, 120), shift: true);
      expect(h.doc.selection, {0, 1});
      h.click(const Vec(320, 120), shift: true);
      expect(h.doc.selection, {0});
      h.click(const Vec(500, 400));
      expect(h.doc.selection, isEmpty);
    });

    test('drag moves the shape as one undo step', () {
      h.use(ToolId.select);
      h.drag([const Vec(150, 150), const Vec(160, 155), const Vec(170, 160)]);
      expect(h.doc.selection, {0});
      expectBounds(d().shapes[0], 120, 110, 220, 210);
      expectBounds(d().shapes[1], 300, 100, 350, 150);
      h.doc.undo();
      expectBounds(d().shapes[0], 100, 100, 200, 200);
    });

    test('marquee selects touched shapes', () {
      h.use(ToolId.select);
      h.drag([const Vec(90, 90), const Vec(310, 130)]);
      expect(h.doc.selection, {0, 1});
      h.drag([const Vec(500, 300), const Vec(340, 140)]);
      expect(h.doc.selection, {1});
      h.drag([const Vec(500, 300), const Vec(110, 190)], shift: true);
      expect(h.doc.selection, {0, 1});
    });

    test('corner handle scales from the opposite corner; Shift is uniform', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150));
      h.drag([const Vec(200, 200), const Vec(250, 250), const Vec(300, 250)]);
      expectBounds(d().shapes[0], 100, 100, 300, 250);
      h.doc.undo();
      h.doc.selection = {0};
      h.drag([const Vec(200, 200), const Vec(300, 250)], shift: true);
      expectBounds(d().shapes[0], 100, 100, 275, 275);
    });

    test('edge handle scales one axis', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150));
      h.drag([const Vec(200, 150), const Vec(250, 170)]);
      expectBounds(d().shapes[0], 100, 100, 250, 200);
    });

    test('rotate handle rotates around the bounds center with Shift snapping', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150));
      // Rotate handle at (150, 100 - 24).
      h.drag([const Vec(150, 76), const Vec(230, 160)], shift: true);
      final s = d().shapes[0] as PathShape;
      // 90° (snapped) clockwise: TL corner (100,100) → (200,100).
      expect(s.subpaths.first.segments.first.point.x, closeTo(200, 1e-6));
      expect(s.subpaths.first.segments.first.point.y, closeTo(100, 1e-6));
    });

    test('moves in layer-local space on transformed layers', () {
      final id = h.doc.activeLayer!.id;
      h.doc.setLayerTransform(id, const LayerTransform(scaleX: 2, scaleY: 2));
      // Layer scales 2x about the canvas center (320,240): local (150,150) → stage (-20,60).
      h.use(ToolId.select);
      h.drag([const Vec(-20, 60), const Vec(0, 60)]);
      expect(h.doc.selection, {0});
      expectBounds(d().shapes[0], 110, 100, 210, 200);
    });

    test('arrow keys nudge the selection', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150));
      final handled = select().onKey(
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.arrowRight,
          logicalKey: LogicalKeyboardKey.arrowRight,
          timeStamp: Duration.zero,
        ),
      );
      expect(handled, isTrue);
      expectBounds(d().shapes[0], 101, 100, 201, 200);
      expect(select().nudge(const Vec(0, 10)), isTrue);
      expectBounds(d().shapes[0], 101, 110, 201, 210);
    });

    test('deleteSelection removes the selected shapes', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150));
      expect(select().deleteSelection(), isTrue);
      expect(d().shapes.length, 1);
      expect(h.doc.selection, isEmpty);
      expect(select().deleteSelection(), isFalse);
    });

    test('locked layer refuses', () {
      h.doc.updateNode(h.doc.activeLayer!.id, (n) => n.withBase(locked: true));
      h.use(ToolId.select);
      h.drag([const Vec(150, 150), const Vec(180, 150)]);
      expectBounds(d().shapes[0], 100, 100, 200, 200);
      expect(h.notices, contains('Layer is locked'));
    });
  });

  group('select tool — vertex mode', () {
    test('double-click enters vertex mode and anchors drag', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150));
      h.click(const Vec(150, 150), clicks: 2);
      expect(h.editor.vertexMode, isTrue);
      expect(h.editor.selectedVertices.length, 4);
      // Clicking an anchor selects just it; dragging moves it.
      h.click(const Vec(200, 200));
      expect(h.editor.selectedVertices, {const VertexRef(0, 0, 2)});
      h.drag([const Vec(200, 200), const Vec(220, 230)]);
      final seg = vertexAt(d(), (shape: 0, subpath: 0, segment: 2))!;
      expect(seg.point, const Vec(220, 230));
      expect(vertexAt(d(), (shape: 0, subpath: 0, segment: 0))!.point, const Vec(100, 100));
    });

    test('dragging a selected anchor moves all selected anchors', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150), clicks: 2);
      h.drag([const Vec(100, 100), const Vec(110, 100)]);
      expectBounds(d().shapes[0], 110, 100, 210, 200);
    });

    test('handles of selected vertices drag independently', () {
      h.doc.writeActiveDrawing(
        Drawing([
          const PathShape(
            subpaths: [
              BezierPath([Segment(Vec(100, 100), Vec.zero, Vec(30, 0)), Segment(Vec(200, 100))]),
            ],
            strokeColor: Rgba.black,
          ),
        ]),
      );
      h.use(ToolId.select);
      h.click(const Vec(150, 100), clicks: 2);
      expect(h.editor.vertexMode, isTrue);
      h.drag([const Vec(130, 100), const Vec(130, 120)]);
      final seg = vertexAt(d(), (shape: 0, subpath: 0, segment: 0))!;
      expect(seg.handleOut, const Vec(30, 20));
      expect(seg.point, const Vec(100, 100));
    });

    test('vertex marquee and Escape', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150), clicks: 2);
      h.drag([const Vec(90, 90), const Vec(210, 150)]);
      expect(h.editor.selectedVertices, {const VertexRef(0, 0, 0), const VertexRef(0, 0, 1)});
      select().onKey(
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.escape,
          logicalKey: LogicalKeyboardKey.escape,
          timeStamp: Duration.zero,
        ),
      );
      expect(h.editor.vertexMode, isFalse);
      expect(h.doc.selection, {0});
    });

    test('delete in vertex mode removes points', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150), clicks: 2);
      h.click(const Vec(100, 100));
      expect(select().deleteSelection(), isTrue);
      expect((d().shapes[0] as PathShape).segmentCount, 3);
      expect(h.notices.last, 'Points deleted');
    });

    test('clicking empty canvas leaves vertex mode', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150), clicks: 2);
      h.click(const Vec(500, 400));
      expect(h.editor.vertexMode, isFalse);
      expect(h.doc.selection, isEmpty);
    });
  });

  group('lasso', () {
    test('selects vertices inside the polygon on a transformed layer', () {
      final id = h.doc.activeLayer!.id;
      h.doc.setLayerTransform(id, const LayerTransform(x: 100));
      h.use(ToolId.lasso);
      // Local (100,100),(200,100) → stage (200,100),(300,100).
      h.drag([const Vec(190, 90), const Vec(310, 90), const Vec(310, 110), const Vec(190, 110)]);
      expect(h.editor.selectedVertices, {const VertexRef(0, 0, 0), const VertexRef(0, 0, 1)});
      expect(h.editor.vertexMode, isTrue);
      expect(h.doc.selection, {0});
    });
  });

  group('layer transform tools', () {
    test('translate without selection writes a transform key', () {
      h.doc.goFrame(3);
      h.use(ToolId.translate);
      h.drag([const Vec(10, 10), const Vec(30, 15), const Vec(40, 30)]);
      final l = h.doc.activeLayer!;
      expect(l.transforms.keys, [3]);
      expect(l.transforms[3], const LayerTransform(x: 30, y: 20));
      h.doc.undo();
      expect(h.doc.activeLayer!.transforms, isEmpty);
    });

    test('translate seeds the interpolated value', () {
      final id = h.doc.activeLayer!.id;
      h.doc.setLayerTransform(id, const LayerTransform(x: 0));
      h.doc.goFrame(10);
      h.doc.setLayerTransform(id, const LayerTransform(x: 100));
      h.doc.goFrame(5);
      h.use(ToolId.translate);
      h.drag([const Vec(0, 0), const Vec(10, 0)]);
      expect(h.doc.activeLayer!.transforms[5]!.x, closeTo(60, 1e-9));
    });

    test('rotate snaps to 15° with Shift; scale snaps to 0.1', () {
      h.use(ToolId.rotate);
      // Pivot = canvas center (320, 240).
      h.drag([const Vec(420, 240), const Vec(420, 262)], shift: true);
      expect(h.doc.activeLayer!.transforms[0]!.rotation, 15);
      h.use(ToolId.scale);
      h.drag([const Vec(420, 240), const Vec(474, 240)], shift: true);
      final xf = h.doc.activeLayer!.transforms[0]!;
      expect(xf.scaleX, closeTo(1.5, 1e-9));
      expect(xf.scaleY, closeTo(1.5, 1e-9));
      expect(xf.rotation, 15);
    });

    test('with a selection, shapes are transformed instead', () {
      h.doc.selection = {0};
      h.use(ToolId.translate);
      h.drag([const Vec(0, 0), const Vec(5, 7)]);
      expectBounds(d().shapes[0], 105, 107, 205, 207);
      expect(h.doc.activeLayer!.transforms, isEmpty);

      h.use(ToolId.scale);
      h.doc.selection = {1};
      // Pivot = center of shape 1 = (325, 125).
      h.drag([const Vec(335, 125), const Vec(345, 125)]);
      expectBounds(d().shapes[1], 275, 75, 375, 175);

      h.use(ToolId.rotate);
      h.doc.selection = {1};
      h.drag([const Vec(425, 125), const Vec(325, 225)]);
      final b = geometricBounds(d().shapes[1]);
      expect(b.center.x, closeTo(325, 1e-6));
      expect(b.width, closeTo(100, 1e-6));
    });

    test('with selected vertices, only those move', () {
      h.use(ToolId.select);
      h.click(const Vec(150, 150), clicks: 2);
      h.click(const Vec(100, 100));
      h.use(ToolId.translate);
      h.drag([const Vec(0, 0), const Vec(-10, 0)]);
      expect(vertexAt(d(), (shape: 0, subpath: 0, segment: 0))!.point, const Vec(90, 100));
      expect(vertexAt(d(), (shape: 0, subpath: 0, segment: 1))!.point, const Vec(200, 100));
    });

    test('locked layer refuses', () {
      h.doc.updateNode(h.doc.activeLayer!.id, (n) => n.withBase(locked: true));
      h.use(ToolId.translate);
      h.drag([const Vec(0, 0), const Vec(10, 0)]);
      expect(h.doc.activeLayer!.transforms, isEmpty);
      expect(h.notices, contains('Layer is locked'));
    });
  });

  group('camera tool', () {
    test('dragging the frame body writes a camera key', () {
      h.doc.goFrame(2);
      h.use(ToolId.camera);
      h.drag([const Vec(320, 240), const Vec(340, 250)]);
      expect(h.doc.project.camera.keys, [2]);
      expect(h.doc.project.camera[2], const CameraKey(x: 340, y: 250));
      h.doc.undo();
      expect(h.doc.project.camera, isEmpty);
    });

    test('corner scale is aspect locked and anchored at the opposite corner', () {
      h.use(ToolId.camera);
      // BR corner (640,480) → halfway to the TL anchor (0,0).
      h.drag([const Vec(640, 480), const Vec(320, 240)]);
      final c = h.doc.project.camera[0]!;
      expect(c.zoom, closeTo(2, 1e-9));
      expect(c.x, closeTo(160, 1e-9));
      expect(c.y, closeTo(120, 1e-9));
    });

    test('rotate handle with Shift snaps to 15°', () {
      h.use(ToolId.camera);
      // Rotate handle 28 px above the top edge mid (320, 0).
      h.drag([const Vec(320, -28), const Vec(400, -20)], shift: true);
      final r = h.doc.project.camera[0]!.rotation;
      expect(r % 15, 0);
      expect(r, greaterThan(0));
    });

    test('clicking outside does nothing', () {
      h.use(ToolId.camera);
      h.drag([const Vec(900, 900), const Vec(950, 950)]);
      expect(h.doc.project.camera, isEmpty);
      expect(h.doc.project.cameraAt(0), h.doc.project.defaultCamera);
    });
  });

  group('view tools', () {
    test('zoom drag up zooms in; click ×2, alt-click out', () {
      h.use(ToolId.zoom);
      h.drag([const Vec(320, 240), const Vec(320, 230), const Vec(320, 200)]);
      expect(h.editor.view.zoom, greaterThan(1));
      final z = h.editor.view.zoom;
      h.click(const Vec(320, 240));
      expect(h.editor.view.zoom, closeTo(z * 2, 1e-9));
      h.click(const Vec(320, 240), alt: true);
      expect(h.editor.view.zoom, closeTo(z, 1e-9));
    });

    test('pan follows the pointer', () {
      h.use(ToolId.pan);
      final t = h.tool;
      t.onDown(const ToolPointer(stage: Vec.zero, screen: Offset(100, 100)));
      t.onDrag(const ToolPointer(stage: Vec.zero, screen: Offset(130, 110)));
      t.onUp(const ToolPointer(stage: Vec.zero, screen: Offset(130, 110)));
      expect(h.editor.view.center, const Vec(290, 230));
    });

    test('rotate view accumulates the angle around the viewport center', () {
      h.use(ToolId.rotateView);
      final t = h.tool;
      t.onDown(const ToolPointer(stage: Vec.zero, screen: Offset(420, 240)));
      t.onDrag(const ToolPointer(stage: Vec.zero, screen: Offset(320, 340)));
      expect(h.editor.view.rotation, closeTo(90, 1e-9));
    });
  });

  group('selection actions', () {
    late SelectionActions a;
    setUp(() {
      a = selectionActions(h.editor);
      h.use(ToolId.select);
    });

    test('select all, copy, paste, cut', () {
      a.selectAllShapes();
      expect(h.doc.selection, {0, 1});
      expect(a.copy(), isTrue);
      expect(a.paste(), isTrue);
      expect(d().shapes.length, 4);
      expect(h.doc.selection, {2, 3});
      expectBounds(d().shapes[2], 110, 110, 210, 210);
      expect(a.cut(), isTrue);
      expect(d().shapes.length, 2);
      expect(h.doc.shapeClipboard.length, 2);
    });

    test('path ops, booleans and z-order go through history', () {
      h.doc.selection = {0, 1};
      expect(a.bringToFront(), isFalse); // already on top: identical order
      h.doc.selection = {0};
      expect(a.bringToFront(), isTrue);
      expect(h.doc.selection, {1});
      h.doc.selection = {0, 1};
      expect(a.align(AlignMode.top), isTrue);
      expect(geometricBounds(d().shapes[0]).top, 100);
      expect(a.flip(horizontal: true), isTrue);
      expect(a.boolean(BoolOp.union), isTrue);
      expect(d().shapes.length, 1);
      h.doc.undo();
      expect(d().shapes.length, 2);
    });

    test('ribbon style read/apply', () {
      expect(a.readStyle(), isNull);
      h.doc.selection = {1};
      final st = a.readStyle()!;
      expect(st.width, 2);
      expect(st.fill, isTrue);
      expect(a.applyStyle(const SetWidth(9)), isTrue);
      expect((d().shapes[1] as PathShape).strokeWidth, 9);
      expect(a.applyStyle(const SetWidth(10), merge: true), isTrue);
      h.doc.undo();
      expect((d().shapes[1] as PathShape).strokeWidth, 2);
      h.doc.selection = {};
      expect(a.applyStyle(const SetWidth(3)), isFalse);
    });
  });
}
