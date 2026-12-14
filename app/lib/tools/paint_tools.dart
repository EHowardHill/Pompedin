import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' hide StrokeCap, StrokeJoin;

import '../core/geometry/bezier.dart';
import '../core/geometry/vec.dart';
import '../core/model/shape.dart';
import '../core/ops/hit_test.dart';
import '../core/ops/shape_ops.dart';
import '../editor/tool.dart';
import 'tool_base.dart';

/// Whole-shape eraser (spec B §5): removes every shape touched while
/// dragging. Tolerance `max(brushSize, 6)` stage units; one undo step per
/// gesture, recorded only when something is erased.
class EraserTool extends BaseTool {
  EraserTool(super.editor);

  @override
  ToolId get id => ToolId.eraser;

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;

  bool _active = false;
  Vec? _hover;

  @override
  void onDown(ToolPointer p) {
    _active = false;
    if (editableVectorLayer(doc) == null) return;
    beginGesture();
    _active = true;
    _eraseAt(p.stage);
  }

  @override
  void onDrag(ToolPointer p) {
    _hover = p.stage;
    if (_active) _eraseAt(p.stage);
    editor.repaintOverlay();
  }

  @override
  void onUp(ToolPointer p) => _active = false;

  @override
  void onHover(ToolPointer p) {
    _hover = p.stage;
    editor.repaintOverlay();
  }

  @override
  void cancel() {
    _active = false;
    _hover = null;
  }

  @override
  void onExit() => _hover = null;

  double get _tol => math.max(project.brush.size, 6);

  void _eraseAt(Vec stage) {
    final d = doc.activeDrawing;
    final hit = hitTest(d, toLocal(stage), localTol(_tol));
    if (hit == null) return;
    final r = removeShapes(d, doc.selection, [hit.index]);
    final removed = {hit.index};
    selectedSegs = remapVerticesAfterRemoval(selectedSegs, removed);
    doc.selection = r.selection;
    commit(r.drawing);
  }

  @override
  void paintOverlay(Canvas canvas, Size size) {
    final h = _hover;
    if (h == null) return;
    canvas.drawCircle(screenOf(h), _tol * zoom, strokePaint(const Color(0x99FF3366), 1));
  }
}

/// Paint bucket (spec B §4): recolours the shape under the pointer. Path
/// shapes get the brush fill colour (and stroke colour when Stroke is on);
/// pressure and texture strokes take the fill colour as their colour.
class FillTool extends BaseTool {
  FillTool(super.editor);

  @override
  ToolId get id => ToolId.fill;

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;

  @override
  void onDown(ToolPointer p) {
    if (doc.editableLayer() == null) return;
    beginGesture();
    final d = doc.activeDrawing;
    final hit = hitTest(d, toLocal(p.stage), localTol(5));
    if (hit == null) return;
    final cfg = project.brush;
    final s = d.shapes[hit.index];
    final Shape next = switch (s) {
      PathShape() => s.copyWith(
        fillColor: () => cfg.fillColor,
        strokeColor: cfg.autoStroke ? () => cfg.strokeColor : null,
      ),
      PressureStroke() => s.withColor(cfg.fillColor),
      TextureStroke() => s.copyWith(color: cfg.fillColor),
      RasterShape() => s,
    };
    if (identical(next, s)) return;
    commit(replaceShape(d, hit.index, next));
  }
}

/// Hide Edge (spec B §7): toggles the hidden flag of the curve under the
/// pointer. The first edge touched decides whether the gesture hides or
/// reveals. Hidden edges are model flags (not painted overlays), so this
/// also works on transparent backgrounds and follows later edits.
class HideEdgeTool extends BaseTool {
  HideEdgeTool(super.editor);

  @override
  ToolId get id => ToolId.hideEdge;

  @override
  MouseCursor get cursor => SystemMouseCursors.click;

  bool _active = false;
  bool? _reveal;
  final _touched = <(int, EdgeRef)>{};
  int _hidden = 0, _revealed = 0;
  ({int shape, EdgeRef edge})? _hover;

  /// Recently toggled edges, highlighted briefly (local geometry).
  final _feedback = <(Cubic, bool)>[];
  Timer? _feedbackTimer;

  double get _tol => px(math.max(8, project.brush.size));

  @override
  void onDown(ToolPointer p) {
    _active = false;
    if (doc.editableLayer() == null) return;
    beginGesture();
    _active = true;
    _reveal = null;
    _touched.clear();
    _hidden = _revealed = 0;
    _process(p.stage);
  }

  @override
  void onDrag(ToolPointer p) {
    if (_active) _process(p.stage);
    _updateHover(p.stage);
  }

  @override
  void onUp(ToolPointer p) {
    if (!_active) return;
    _active = false;
    final total = _hidden + _revealed;
    if (total > 0) {
      doc.notice(
        _revealed == 0
            ? '$_hidden edge${_hidden == 1 ? '' : 's'} hidden'
            : _hidden == 0
            ? '$_revealed edge${_revealed == 1 ? '' : 's'} revealed'
            : '$_hidden hidden, $_revealed revealed',
      );
    }
    _feedbackTimer?.cancel();
    _feedbackTimer = Timer(const Duration(milliseconds: 350), () {
      _feedback.clear();
      editor.repaintOverlay();
    });
  }

  @override
  void onHover(ToolPointer p) => _updateHover(p.stage);

  @override
  void cancel() {
    _active = false;
    _hover = null;
    _feedback.clear();
    _feedbackTimer?.cancel();
  }

  void _updateHover(Vec stage) {
    _hover = hitEdge(doc.activeDrawing, toLocal(stage), localTol(_tol));
    editor.repaintOverlay();
  }

  void _process(Vec stage) {
    final d = doc.activeDrawing;
    final hit = hitEdge(d, toLocal(stage), localTol(_tol));
    if (hit == null) return;
    final s = d.shapes[hit.shape] as PathShape;
    final isHidden = s.hiddenEdges.contains(hit.edge);
    _reveal ??= isHidden;
    if (_reveal! != isHidden) return;
    if (!_touched.add((hit.shape, hit.edge))) return;
    final edges = Set<EdgeRef>.of(s.hiddenEdges);
    if (isHidden) {
      edges.remove(hit.edge);
      _revealed++;
    } else {
      edges.add(hit.edge);
      _hidden++;
    }
    _feedback.add((s.subpaths[hit.edge.subpath].curveAt(hit.edge.curve), !isHidden));
    commit(replaceShape(d, hit.shape, s.copyWith(hiddenEdges: edges)));
  }

  @override
  void paintOverlay(Canvas canvas, Size size) {
    canvas.save();
    canvas.transform(localToScreen);
    final k = zoom * layerMatrix.scaleFactor;
    for (final (c, hidden) in _feedback) {
      _drawCubic(
        canvas,
        c,
        strokePaint(hidden ? const Color(0x99FF8033) : const Color(0xB233CC66), 6 / k),
      );
    }
    final h = _hover;
    final d = doc.activeDrawing;
    if (h != null && h.shape < d.shapes.length && d.shapes[h.shape] is PathShape) {
      final s = d.shapes[h.shape] as PathShape;
      if (h.edge.subpath < s.subpaths.length &&
          h.edge.curve < s.subpaths[h.edge.subpath].curveCount) {
        final hidden = s.hiddenEdges.contains(h.edge);
        final w = (s.hasStroke ? s.maxStrokeWidth : 0) + 4 / k;
        _drawCubic(
          canvas,
          s.subpaths[h.edge.subpath].curveAt(h.edge.curve),
          strokePaint(hidden ? const Color(0x8033CC66) : const Color(0x80FF8033), w)
            ..strokeCap = ui.StrokeCap.round,
        );
      }
    }
    canvas.restore();
  }

  void _drawCubic(Canvas canvas, Cubic c, Paint paint) {
    final path = Path()
      ..moveTo(c.p0.x, c.p0.y)
      ..cubicTo(c.p1.x, c.p1.y, c.p2.x, c.p2.y, c.p3.x, c.p3.y);
    canvas.drawPath(path, paint);
  }
}
