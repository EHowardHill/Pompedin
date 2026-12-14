import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/core/ops/selection_style.dart';
import 'package:pompedin/core/util/color.dart';
import 'package:pompedin/editor/editor.dart';
import 'package:pompedin/editor/tool.dart';

import 'tool_harness.dart';

PathShape line() => const PathShape(
  subpaths: [
    BezierPath([Segment(Vec(100, 100)), Segment(Vec(200, 100)), Segment(Vec(300, 100))]),
  ],
  strokeColor: Rgba.black,
  strokeWidth: 10,
);

List<double> widths(Harness h, [int i = 0]) => [
  for (final g in (h.doc.activeDrawing.shapes[i] as PathShape).subpaths.single.segments) g.width,
];

void main() {
  late Harness h;

  setUp(() {
    h = Harness();
    h.doc.writeActiveDrawing(h.doc.activeDrawing.withShapes([line()]));
    h.use(ToolId.lineWidth);
  });

  test('W selects the Line Width tool by default', () {
    expect(ToolId.lineWidth.defaultKey, 'w');
  });

  test('dragging a point right widens it, left narrows it; one undo step', () {
    // 1:1 view, 0.5 px of diameter per px of drag: +20 px → 10 + 10 = 20.
    h.drag([const Vec(200, 101), const Vec(210, 101), const Vec(220, 101)]);
    expect(widths(h), [1, 2, 1]);
    h.drag([const Vec(200, 100), const Vec(140, 100)]);
    expect(widths(h), [1, 0, 1], reason: 'clamped at zero');
    h.doc.undo();
    expect(widths(h), [1, 2, 1]);
    h.doc.undo();
    expect(widths(h), [1, 1, 1]);
  });

  test('a point of a vertex selection moves the whole selection', () {
    h.editor.vertexMode = true;
    h.editor.selectedVertices = {const VertexRef(0, 0, 0), const VertexRef(0, 0, 2)};
    h.drag([const Vec(300, 100), const Vec(310, 100)]);
    expect(widths(h), [1.5, 1, 1.5]);
  });

  test('alt-click resets the width', () {
    h.drag([const Vec(100, 100), const Vec(120, 100)]);
    expect(widths(h).first, 2);
    h.click(const Vec(100, 100), alt: true);
    expect(widths(h).first, 1);
  });

  test('clicking away from points does nothing', () {
    h.drag([const Vec(150, 140), const Vec(190, 140)]);
    expect(widths(h), [1, 1, 1]);
    expect(h.doc.canUndo, isFalse, reason: 'no undo step recorded');
  });

  test('older pressure strokes become editable paths', () {
    h.doc.writeActiveDrawing(
      h.doc.activeDrawing.withShapes([
        const PressureStroke(
          color: Rgba.black,
          points: [
            PressurePoint(Vec(0, 0), 4),
            PressurePoint(Vec(50, 0), 8),
            PressurePoint(Vec(100, 0), 2),
          ],
        ),
      ]),
    );
    h.drag([const Vec(50, 0), const Vec(58, 0)]);
    final s = h.doc.activeDrawing.shapes.single as PathShape;
    expect(s.strokeWidth, 8);
    expect([for (final g in s.subpaths.single.segments) g.width], [0.5, 1.5, 0.25]);
  });

  test('Random Line Width varies widths within range; reset evens them', () {
    final s = applyStyleToShape(line(), const RandomWidths(7)) as PathShape;
    final w = [for (final g in s.subpaths.single.segments) g.width];
    expect(w.every((x) => x >= 0.5 && x <= 1.5), isTrue);
    expect(w.toSet().length, greaterThan(1));
    final r = applyStyleToShape(s, const ResetWidths()) as PathShape;
    expect(r.subpaths.single.segments.every((g) => g.width == 1), isTrue);
  });
}
