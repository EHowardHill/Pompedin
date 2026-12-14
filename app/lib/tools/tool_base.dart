import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../core/document/document.dart';
import '../core/geometry/bezier.dart';
import '../core/geometry/vec.dart';
import '../core/model/drawing.dart';
import '../core/model/layer.dart';
import '../core/model/project.dart';
import '../core/model/resolve.dart';
import '../core/ops/shape_ops.dart';
import '../editor/editor.dart';
import '../editor/tool.dart';
import '../render/shape_painter.dart';

/// Overlay colours (original gizmo palette).
const gizmoBlue = Color(0xFF4A6FFF);
const gizmoOrange = Color(0xFFFF9500);
const gizmoGreen = Color(0xFF34C759);

/// Converts between editor [VertexRef]s and ops [SegRef]s.
SegRef toSeg(VertexRef v) => (shape: v.shape, subpath: v.subpath, segment: v.segment);
VertexRef toVertex(SegRef s) => VertexRef(s.shape, s.subpath, s.segment);

/// Shared plumbing for the canvas tools: coordinate mapping between stage
/// and layer-local space, once-per-gesture history checkpoints and
/// drawing writes.
abstract class BaseTool extends CanvasTool {
  BaseTool(super.editor);

  Document get doc => editor.doc;
  Project get project => editor.project;
  double get zoom => editor.view.zoom;

  /// Layer matrix (local → stage) of the active layer at the playhead.
  Affine get layerMatrix {
    final l = doc.activeLayer;
    return l == null ? Affine.identity : project.layerMatrixAt(l, doc.frame);
  }

  Affine get layerInverse => layerMatrix.inverted() ?? Affine.identity;

  Vec toLocal(Vec stage) => layerInverse.apply(stage);
  Vec toStage(Vec local) => layerMatrix.apply(local);

  /// A stage-space delta expressed in layer-local units.
  Vec localDelta(Vec stageDelta) => layerInverse.applyVector(stageDelta);

  /// Converts a stage-space distance into (approximate) local units.
  double localTol(double stageTol) {
    final k = layerMatrix.scaleFactor;
    return k > 1e-9 ? stageTol / k : stageTol;
  }

  /// Screen-pixel tolerance in stage units.
  double px(double pixels) => pixels / zoom;

  bool _checkpointed = false;

  /// Resets the once-per-gesture history flag (call on pointer down).
  void beginGesture() => _checkpointed = false;

  /// Records one undo step per gesture, before the first mutation.
  void ensureCheckpoint() {
    if (_checkpointed) return;
    doc.checkpoint();
    _checkpointed = true;
  }

  bool get checkpointed => _checkpointed;

  /// Writes [d] to the active layer (checkpointing first).
  void commit(Drawing d) {
    ensureCheckpoint();
    doc.writeActiveDrawing(d);
  }

  /// Current selection as vertex refs.
  Set<SegRef> get selectedSegs => {for (final v in editor.selectedVertices) toSeg(v)};

  set selectedSegs(Set<SegRef> s) => editor.selectedVertices = {for (final r in s) toVertex(r)};

  /// Sets the shape selection (and leaves vertex mode).
  void selectShapes(Set<int> s) {
    doc.selection = s;
    editor.vertexMode = false;
    editor.selectedVertices = {};
    doc.touch();
  }

  /// Canvas transform for painting layer-local geometry in screen space.
  Float64List get localToScreen => affineStorage(editor.view.matrix * layerMatrix);

  Offset screenOf(Vec stage) => editor.view.toScreen(stage);
  Offset screenOfLocal(Vec local) => editor.view.toScreen(toStage(local));
}

/// Stage-space AABB of the selected shapes (geometric bounds mapped
/// through the layer matrix), or null.
Rect2? stageSelectionBounds(Drawing d, Set<int> selection, Affine layer) {
  Rect2? r;
  for (final i in validSelection(d, selection)) {
    final b = transformRect(geometricBounds(d.shapes[i]), layer);
    r = r == null ? b : r.union(b);
  }
  return r;
}

/// Paints a dashed polyline (screen space).
void drawDashed(
  Canvas canvas,
  List<Offset> pts,
  Paint paint, {
  bool close = false,
  double dash = 5,
  double gap = 3,
}) {
  if (pts.length < 2) return;
  final all = close ? [...pts, pts.first] : pts;
  var on = true;
  var remaining = dash;
  for (var i = 1; i < all.length; i++) {
    var a = all[i - 1];
    final b = all[i];
    var segLen = (b - a).distance;
    if (segLen == 0) continue;
    final dir = (b - a) / segLen;
    while (segLen > 0) {
      final step = math.min(remaining, segLen);
      final next = a + dir * step;
      if (on) canvas.drawLine(a, next, paint);
      a = next;
      segLen -= step;
      remaining -= step;
      if (remaining <= 1e-9) {
        on = !on;
        remaining = on ? dash : gap;
      }
    }
  }
}

Paint strokePaint(Color c, double w) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..color = c
  ..isAntiAlias = true;

Paint fillPaint(Color c) => Paint()
  ..style = PaintingStyle.fill
  ..color = c
  ..isAntiAlias = true;

/// Paints the current shape/vertex selection (dashed bounds in object
/// mode, anchor and handle dots in vertex mode). Shared by the select
/// family and the brush (which auto-selects its new stroke).
void paintSelection(Canvas canvas, BaseTool t, {bool showBounds = true}) {
  final editor = t.editor;
  final d = t.doc.activeDrawing;
  final layer = t.layerMatrix;
  if (editor.vertexMode && editor.selectedVertices.isNotEmpty) {
    final segs = t.selectedSegs;
    final anchors = <Offset>[];
    for (final r in segs) {
      final seg = vertexAt(d, r);
      if (seg == null) continue;
      final a = t.screenOf(layer.apply(seg.point));
      anchors.add(a);
      if (seg.handleIn.length > 0.1) {
        final h = t.screenOf(layer.apply(seg.point + seg.handleIn));
        canvas.drawLine(a, h, strokePaint(gizmoOrange, 1));
        canvas.drawCircle(h, 3.5, fillPaint(gizmoOrange));
        canvas.drawCircle(h, 3.5, strokePaint(const Color(0xFFFFFFFF), 0.6));
      }
      if (seg.handleOut.length > 0.1) {
        final h = t.screenOf(layer.apply(seg.point + seg.handleOut));
        canvas.drawLine(a, h, strokePaint(gizmoGreen, 1));
        canvas.drawCircle(h, 3.5, fillPaint(gizmoGreen));
        canvas.drawCircle(h, 3.5, strokePaint(const Color(0xFFFFFFFF), 0.6));
      }
    }
    for (final a in anchors) {
      canvas.drawCircle(a, 4.5, fillPaint(gizmoBlue));
      canvas.drawCircle(a, 4.5, strokePaint(const Color(0xFFFFFFFF), 1));
    }
    if (anchors.length > 1) {
      var l = double.infinity, tp = double.infinity;
      var r = double.negativeInfinity, b = double.negativeInfinity;
      for (final a in anchors) {
        l = math.min(l, a.dx);
        tp = math.min(tp, a.dy);
        r = math.max(r, a.dx);
        b = math.max(b, a.dy);
      }
      final rect = Rect.fromLTRB(l, tp, r, b).inflate(6);
      drawDashed(
        canvas,
        [rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft],
        strokePaint(const Color(0x664A6FFF), 1),
        close: true,
        dash: 4,
        gap: 4,
      );
    }
    return;
  }
  if (!showBounds) return;
  final b = stageSelectionBounds(d, t.doc.selection, layer);
  if (b == null) return;
  final corners = [
    t.screenOf(Vec(b.left, b.top)),
    t.screenOf(Vec(b.right, b.top)),
    t.screenOf(Vec(b.right, b.bottom)),
    t.screenOf(Vec(b.left, b.bottom)),
  ];
  drawDashed(canvas, corners, strokePaint(gizmoBlue, 1), close: true);
}

/// Path of a layer-local polyline for overlay previews.
ui.Path polylinePath(List<Vec> pts) {
  final p = ui.Path();
  if (pts.isEmpty) return p;
  p.moveTo(pts.first.x, pts.first.y);
  for (final q in pts.skip(1)) {
    p.lineTo(q.x, q.y);
  }
  return p;
}

/// Whether the active layer is a vector layer that can be edited, with a
/// toast otherwise.
DrawLayer? editableVectorLayer(Document doc) {
  final l = doc.activeLayer;
  if (l != null && l.isImage && !l.locked) {
    doc.notice('Select a vector layer to draw');
    return null;
  }
  return doc.editableLayer();
}
