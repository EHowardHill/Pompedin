import 'dart:ui';

import 'package:pompedin/core/document/document.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/editor/editor.dart';
import 'package:pompedin/editor/tool.dart';
import 'package:pompedin/editor/view_transform.dart';
import 'package:pompedin/tools/tools.dart';

/// A real [Editor] with all tools and a 1:1 view (stage == screen).
class Harness {
  Harness([Document? doc]) : editor = Editor(doc: doc ?? Document(), tools: buildTools) {
    editor.view = const ViewTransform(center: Vec(320, 240), viewport: Size(640, 480));
    editor.doc.onNotice = notices.add;
  }

  final Editor editor;
  final notices = <String>[];

  Document get doc => editor.doc;
  CanvasTool get tool => editor.activeTool!;

  void use(ToolId id) => editor.setTool(id);

  ToolPointer ptr(
    Vec stage, {
    double pressure = 1,
    bool shift = false,
    bool alt = false,
    int clicks = 1,
  }) => ToolPointer(
    stage: stage,
    screen: editor.view.toScreen(stage),
    pressure: pressure,
    isPen: pressure != 1,
    shift: shift,
    alt: alt,
    clickCount: clicks,
  );

  /// Pointer down at the first point, drags through the rest, up at the last.
  void drag(List<Vec> pts, {bool shift = false, List<double>? pressures, int clicks = 1}) {
    double pr(int i) => pressures == null ? 1 : pressures[i];
    tool.onDown(ptr(pts.first, shift: shift, pressure: pr(0), clicks: clicks));
    for (var i = 1; i < pts.length; i++) {
      tool.onDrag(ptr(pts[i], shift: shift, pressure: pr(i)));
    }
    tool.onUp(ptr(pts.last, shift: shift, pressure: pr(pts.length - 1)));
  }

  void click(Vec p, {bool shift = false, bool alt = false, int clicks = 1}) {
    tool.onDown(ptr(p, shift: shift, alt: alt, clicks: clicks));
    tool.onUp(ptr(p, shift: shift, alt: alt, clicks: clicks));
  }

  /// Straight drag sampled every [step] units.
  static List<Vec> line(Vec a, Vec b, {double step = 4}) {
    final n = ((b - a).length / step).ceil().clamp(1, 10000);
    return [for (var i = 0; i <= n; i++) Vec.lerp(a, b, i / n)];
  }

  /// A wavy stroke.
  static List<Vec> wave(Vec start, {int n = 60}) => [
    for (var i = 0; i < n; i++)
      Vec(start.x + i * 3.0, start.y + (i % 20 < 10 ? i % 10 : 10 - i % 10) * 3.0),
  ];
}
