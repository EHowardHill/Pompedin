import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/util/color.dart';
import 'package:pompedin/editor/tool.dart';
import 'package:pompedin/render/assets.dart';
import 'package:pompedin/render/shape_painter.dart';

import 'tool_harness.dart';

/// A solid 16×16 stamp.
Future<ui.Image> stamp() async {
  final rec = ui.PictureRecorder();
  ui.Canvas(
    rec,
  ).drawRect(const ui.Rect.fromLTWH(0, 0, 16, 16), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  return rec.endRecording().toImage(16, 16);
}

/// Renders the brush overlay mid-stroke and counts dark pixels on the
/// stroke's row (the guide alone is 1 px at 50 %, so it stays light).
Future<int> darkPixelsMidStroke(Harness h) async {
  final pts = Harness.line(const Vec(100, 240), const Vec(400, 240));
  h.tool.onDown(h.ptr(pts.first));
  for (final p in pts.skip(1)) {
    h.tool.onDrag(h.ptr(p));
  }
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(
    const ui.Rect.fromLTWH(0, 0, 640, 480),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  h.tool.paintOverlay(c, const ui.Size(640, 480));
  final img = await rec.endRecording().toImage(640, 480);
  final px = (await img.toByteData())!;
  var dark = 0;
  for (var x = 0; x < 640; x++) {
    for (final y in [236, 240, 244]) {
      if (px.getUint8((y * 640 + x) * 4) < 80) dark++;
    }
  }
  h.tool.cancel();
  return dark;
}

void main() {
  testWidgets('texture brushes stamp while drawing; Live preview off shows the guide', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final brushes = BrushLibrary()..register('t.png', await stamp());
      final h = Harness();
      h.editor.shapePainter = ShapePainter(brushes: brushes, images: ImageStore());
      h.doc.setBrush(
        h.doc.project.brush.copyWith(
          texture: () => 't.png',
          size: 12,
          strokeColor: Rgba.black,
          showGuide: false,
        ),
      );
      h.use(ToolId.brush);
      expect(h.doc.project.brush.liveTexture, isTrue, reason: 'on by default');
      expect(await darkPixelsMidStroke(h), greaterThan(600));

      h.doc.setBrush(h.doc.project.brush.copyWith(liveTexture: false));
      expect(await darkPixelsMidStroke(h), lessThan(50));
    });
  });
}
