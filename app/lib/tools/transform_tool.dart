import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../core/geometry/bezier.dart';
import '../core/geometry/vec.dart';
import '../core/model/drawing.dart';
import '../core/model/layer.dart';
import '../core/model/resolve.dart';
import '../core/ops/shape_ops.dart';
import '../editor/tool.dart';
import 'tool_base.dart';

/// Translate / Rotate / Scale layer tools (spec B §10, C §5).
///
/// Without a canvas selection they edit the active layer's transform key
/// at the playhead (seeded with the interpolated value; Shift snaps 15° /
/// 0.1). With a selection they transform the selected shapes — or the
/// selected vertices in vertex mode — around their bounds center.
class TransformTool extends BaseTool {
  TransformTool(super.editor, this.id);

  @override
  final ToolId id;

  @override
  MouseCursor get cursor => switch (id) {
    ToolId.translate => SystemMouseCursors.move,
    ToolId.rotate => SystemMouseCursors.grab,
    _ => SystemMouseCursors.resizeUpLeftDownRight,
  };

  bool _active = false;
  bool _selectionMode = false;
  bool _vertices = false;
  Vec _start = Vec.zero;
  Drawing _orig = Drawing.empty;

  /// Stage-space pivot (selection mode).
  Vec _pivot = Vec.zero;
  double _startAngle = 0;
  double _startDist = 0;
  LayerTransform _origXf = LayerTransform.identity;
  int? _layerId;

  static double _deg(Vec v) => v.angle * 180 / math.pi;

  @override
  void onDown(ToolPointer p) {
    _active = false;
    final l = doc.activeLayer;
    if (l == null) return;
    if (l.locked) {
      doc.notice('Layer is locked');
      return;
    }
    beginGesture();
    _active = true;
    _start = p.stage;
    _layerId = l.id;
    _orig = doc.activeDrawing;
    _vertices = editor.vertexMode && editor.selectedVertices.isNotEmpty;
    _selectionMode = !l.isImage && (_vertices || doc.selection.isNotEmpty);
    if (_selectionMode) {
      if (doc.editableLayer() == null) {
        _active = false;
        return;
      }
      final Vec? localCenter = _vertices
          ? verticesCenter(_orig, selectedSegs)
          : selectionBounds(_orig, doc.selection)?.center;
      if (localCenter == null) {
        _active = false;
        return;
      }
      _pivot = toStage(localCenter);
    } else {
      _origXf = project.layerTransformAt(l, doc.frame);
      _pivot = Vec(project.cx + _origXf.x, project.cy + _origXf.y);
    }
    _startAngle = _deg(p.stage - _pivot);
    _startDist = (p.stage - _pivot).length;
  }

  double _scaleFactor(Vec pt, bool shift) {
    var fac = _startDist > 0.1 ? (pt - _pivot).length / _startDist : 1.0;
    if (shift) fac = (fac * 10).round() / 10;
    return fac;
  }

  double _rotation(Vec pt, Vec pivot, bool shift) {
    var d = _deg(pt - pivot) - _startAngle;
    if (shift) d = (d / 15).round() * 15.0;
    return d;
  }

  @override
  void onDrag(ToolPointer p) {
    if (!_active) return;
    if (_selectionMode) {
      final Affine stageXf;
      switch (id) {
        case ToolId.translate:
          final d = p.stage - _start;
          stageXf = Affine.translation(d.x, d.y);
        case ToolId.rotate:
          stageXf = Affine.about(
            _pivot,
            Affine.rotation(_rotation(p.stage, _pivot, p.shift) * math.pi / 180),
          );
        default:
          final f = _scaleFactor(p.stage, p.shift);
          stageXf = Affine.about(_pivot, Affine.scaling(f, f));
      }
      final m = stageToLocalTransform(stageXf, layerMatrix);
      commit(
        _vertices
            ? transformVertices(_orig, selectedSegs, m)
            : transformShapes(_orig, doc.selection, m),
      );
      return;
    }
    final LayerTransform xf;
    switch (id) {
      case ToolId.translate:
        final d = p.stage - _start;
        xf = _origXf.copyWith(x: _origXf.x + d.x, y: _origXf.y + d.y);
      case ToolId.rotate:
        xf = _origXf.copyWith(rotation: _origXf.rotation + _rotation(p.stage, _pivot, p.shift));
      default:
        final f = _scaleFactor(p.stage, p.shift);
        xf = _origXf.copyWith(scaleX: _origXf.scaleX * f, scaleY: _origXf.scaleY * f);
    }
    ensureCheckpoint();
    doc.setLayerTransform(_layerId!, xf);
  }

  @override
  void onUp(ToolPointer p) {
    _active = false;
    editor.repaintOverlay();
  }

  @override
  void cancel() => _active = false;

  @override
  void paintOverlay(Canvas canvas, Size size) {
    paintSelection(canvas, this);
    if (_active && id != ToolId.translate) {
      final c = screenOf(_pivot);
      final paint = strokePaint(gizmoOrange, 1.2);
      canvas.drawLine(c - const Offset(5, 0), c + const Offset(5, 0), paint);
      canvas.drawLine(c - const Offset(0, 5), c + const Offset(0, 5), paint);
    }
  }
}
