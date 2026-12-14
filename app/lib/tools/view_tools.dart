import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../editor/tool.dart';
import 'tool_base.dart';

/// Zoom tool (spec B §12.4): drag up zooms in (`f = 1 − dy·0.006` per
/// move, about the viewport center); a click zooms in ×2 at the pointer,
/// Alt-click zooms out.
class ZoomTool extends BaseTool {
  ZoomTool(super.editor);

  static const clickFactor = 2.0;

  @override
  ToolId get id => ToolId.zoom;

  @override
  MouseCursor get cursor => SystemMouseCursors.zoomIn;

  Offset _last = Offset.zero;
  Offset _start = Offset.zero;
  bool _moved = false;

  @override
  void onDown(ToolPointer p) {
    _last = _start = p.screen;
    _moved = false;
  }

  @override
  void onDrag(ToolPointer p) {
    if (!_moved && (p.screen - _start).distance < 3) return;
    _moved = true;
    final dy = p.screen.dy - _last.dy;
    _last = p.screen;
    final f = 1 - dy * 0.006;
    final v = editor.view;
    final c = Offset(v.viewport.width / 2, v.viewport.height / 2);
    editor.view = v.zoomAt(c, f);
  }

  @override
  void onUp(ToolPointer p) {
    if (_moved) return;
    editor.view = editor.view.zoomAt(p.screen, p.alt ? 1 / clickFactor : clickFactor);
  }
}

/// Rotate-view tool: rotates the workspace view by the pointer's angle
/// change around the viewport center (wrapped to ±180° per move).
class RotateViewTool extends BaseTool {
  RotateViewTool(super.editor);

  @override
  ToolId get id => ToolId.rotateView;

  @override
  MouseCursor get cursor => SystemMouseCursors.alias;

  Offset _last = Offset.zero;

  @override
  void onDown(ToolPointer p) => _last = p.screen;

  @override
  void onDrag(ToolPointer p) {
    final v = editor.view;
    final c = Offset(v.viewport.width / 2, v.viewport.height / 2);
    final a0 = (_last - c).direction, a1 = (p.screen - c).direction;
    _last = p.screen;
    var d = (a1 - a0) * 180 / math.pi;
    if (d > 180) d -= 360;
    if (d < -180) d += 360;
    if (d != 0) editor.view = v.rotateBy(d);
  }
}

/// Pan tool: drags the view so the canvas follows the pointer.
class PanTool extends BaseTool {
  PanTool(super.editor);

  @override
  ToolId get id => ToolId.pan;

  @override
  MouseCursor get cursor => SystemMouseCursors.grab;

  Offset _last = Offset.zero;

  @override
  void onDown(ToolPointer p) => _last = p.screen;

  @override
  void onDrag(ToolPointer p) {
    final d = p.screen - _last;
    _last = p.screen;
    if (d != Offset.zero) editor.view = editor.view.panBy(d);
  }
}
