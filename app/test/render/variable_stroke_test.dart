import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/core/util/color.dart';
import 'package:pompedin/render/assets.dart';
import 'package:pompedin/render/shape_painter.dart';
import 'package:pompedin/render/variable_stroke.dart';

Future<ByteData> render(PathShape s, {int w = 200, int h = 120}) async {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  ShapePainter(brushes: BrushLibrary(), images: ImageStore()).paintShape(c, s);
  final img = await rec.endRecording().toImage(w, h);
  return (await img.toByteData())!;
}

int red(ByteData px, int w, int x, int y) => px.getUint8((y * w + x) * 4);

PathShape wave({double alpha = 1, List<double> widths = const [0.2, 3, 0.2]}) => PathShape(
  subpaths: [
    BezierPath([
      Segment(const Vec(20, 60), Vec.zero, const Vec(30, -60), widths[0]),
      Segment(const Vec(100, 60), const Vec(-30, 60), const Vec(30, -60), widths[1]),
      Segment(const Vec(180, 60), const Vec(-30, 60), Vec.zero, widths[2]),
    ]),
  ],
  strokeColor: Rgba(0, 0, 0, alpha),
  strokeWidth: 8,
);

void main() {
  test('detects per-point widths', () {
    expect(hasVariableWidth(wave()), isTrue);
    expect(hasVariableWidth(wave(widths: [1, 1, 1])), isFalse);
  });

  test('samples taper linearly between points', () {
    final s = sampleStroke(wave().subpaths.first, 8);
    expect(s.first.r, closeTo(0.8, 1e-9));
    expect(s.map((e) => e.r).reduce((a, b) => a > b ? a : b), closeTo(12, 1e-9));
    expect(s.last.r, closeTo(0.8, 1e-9));
  });

  testWidgets('the swept outline has no holes and tapers', (tester) async {
    await tester.runAsync(() async {
      final px = await render(wave());
      // Centre point: wide and solid; along the curve near it too.
      for (var dy = -8; dy <= 8; dy += 4) {
        expect(red(px, 200, 100, 60 + dy), lessThan(20), reason: 'solid at 100,${60 + dy}');
      }
      // Near the thin ends the stroke is narrow: 6 px off the line is paper.
      expect(red(px, 200, 25, 63), greaterThan(235));
    });
  });

  testWidgets('a translucent stroke has even alpha across overlaps', (tester) async {
    await tester.runAsync(() async {
      final px = await render(wave(alpha: 0.5, widths: [3, 3, 3.01]));
      final samples = [for (var x = 96; x <= 104; x++) red(px, 200, x, 60)];
      for (final v in samples) {
        expect(v, inInclusiveRange(120, 135), reason: 'half-grey, not darker: $samples');
      }
    });
  });
}
