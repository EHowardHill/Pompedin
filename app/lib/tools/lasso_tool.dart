import 'package:flutter/rendering.dart';

import '../core/geometry/vec.dart';
import '../core/ops/hit_test.dart';
import '../editor/tool.dart';
import 'tool_base.dart';

/// Lasso (spec B §6.7): selects the vertices whose anchors fall inside a
/// freehand polygon; Shift adds to the selection. The selection enters
/// vertex mode so the points can be dragged with the select tool or
/// transformed with the layer tools.
///
/// Fixes the original's coordinate bug: the polygon (stage space) is
/// mapped into layer-local space before testing anchors.
class LassoTool extends BaseTool {
  LassoTool(super.editor);

  @override
  ToolId get id => ToolId.lasso;

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;

  final _poly = <Vec>[];
  bool _active = false;
  bool _shift = false;

  @override
  void onDown(ToolPointer p) {
    _poly
      ..clear()
      ..add(p.stage);
    _active = true;
    _shift = p.shift;
    if (!p.shift) {
      editor.vertexMode = false;
      editor.selectedVertices = {};
      doc.selection = {};
      doc.touch();
    }
    editor.repaintOverlay();
  }

  @override
  void onDrag(ToolPointer p) {
    if (!_active) return;
    _poly.add(p.stage);
    editor.repaintOverlay();
  }

  @override
  void onUp(ToolPointer p) {
    if (!_active) return;
    _active = false;
    _poly.add(p.stage);
    final local = [for (final q in _poly) toLocal(q)];
    _poly.clear();
    final found = verticesInPolygon(doc.activeDrawing, local);
    final next = _shift ? {...selectedSegs, ...found} : found;
    selectedSegs = next;
    editor.vertexMode = next.isNotEmpty;
    doc.selection = {for (final r in next) r.shape};
    doc.touch();
    editor.repaintOverlay();
  }

  @override
  void cancel() {
    _active = false;
    _poly.clear();
  }

  @override
  void paintOverlay(Canvas canvas, Size size) {
    paintSelection(canvas, this);
    if (_poly.length < 2) return;
    drawDashed(
      canvas,
      [for (final q in _poly) screenOf(q)],
      strokePaint(gizmoBlue, 1),
      dash: 4,
      gap: 4,
    );
  }
}
