import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../core/geometry/bezier.dart';
import '../core/geometry/vec.dart';
import '../core/model/drawing.dart';
import '../core/ops/hit_test.dart';
import '../core/ops/shape_ops.dart';
import '../editor/editor.dart';
import '../editor/tool.dart';
import 'selection_actions.dart';
import 'tool_base.dart';

enum _Action {
  none,
  translatePending,
  translate,
  rotate,
  scale,
  marquee,
  vertexDrag,
  vertexMarquee,
}

enum _HandleKind { anchor, handleIn, handleOut }

/// One object-mode gizmo handle (spec B §6.2). Positions are stage space;
/// sizes are screen pixels.
class GizmoHandle {
  const GizmoHandle(
    this.action,
    this.position,
    this.anchor,
    this.w,
    this.h,
    this.cursor, {
    this.round = false,
  });

  /// 'rotate' or 'scale-DIR' with dir in tl,tr,bl,br,t,b,l,r.
  final String action;
  final Vec position;
  final Vec anchor;
  final double w, h;
  final MouseCursor cursor;
  final bool round;
}

/// Gizmo handles for selection bounds [b] at view zoom [z], in the
/// original draw order (hit-testing iterates last → first).
List<GizmoHandle> gizmoHandles(Rect2 b, double z) {
  final cx = b.center.x, cy = b.center.y;
  final tl = Vec(b.left, b.top), tr = Vec(b.right, b.top);
  final bl = Vec(b.left, b.bottom), br = Vec(b.right, b.bottom);
  return [
    GizmoHandle(
      'rotate',
      Vec(cx, b.top - 24 / z),
      b.center,
      11,
      11,
      SystemMouseCursors.precise,
      round: true,
    ),
    GizmoHandle('scale-tl', tl, br, 7, 7, SystemMouseCursors.resizeUpLeftDownRight),
    GizmoHandle('scale-tr', tr, bl, 7, 7, SystemMouseCursors.resizeUpRightDownLeft),
    GizmoHandle('scale-bl', bl, tr, 7, 7, SystemMouseCursors.resizeUpRightDownLeft),
    GizmoHandle('scale-br', br, tl, 7, 7, SystemMouseCursors.resizeUpLeftDownRight),
    if (b.width > 18 / z) ...[
      GizmoHandle(
        'scale-t',
        Vec(cx, b.top),
        Vec(cx, b.bottom),
        9,
        5,
        SystemMouseCursors.resizeUpDown,
      ),
      GizmoHandle(
        'scale-b',
        Vec(cx, b.bottom),
        Vec(cx, b.top),
        9,
        5,
        SystemMouseCursors.resizeUpDown,
      ),
    ],
    if (b.height > 18 / z) ...[
      GizmoHandle(
        'scale-l',
        Vec(b.left, cy),
        Vec(b.right, cy),
        5,
        9,
        SystemMouseCursors.resizeLeftRight,
      ),
      GizmoHandle(
        'scale-r',
        Vec(b.right, cy),
        Vec(b.left, cy),
        5,
        9,
        SystemMouseCursors.resizeLeftRight,
      ),
    ],
  ];
}

/// Select / Edit tool (spec B §6): object mode (click, shift-click,
/// marquee, move, scale/rotate gizmo, arrow nudges) and vertex mode
/// (double-click a shape; drag anchors and handles, marquee vertices).
class SelectTool extends BaseTool {
  SelectTool(super.editor) : actions = SelectionActions(editor);

  /// Edit commands for the shell (delete, clipboard, path ops, style).
  final SelectionActions actions;

  @override
  ToolId get id => ToolId.select;

  MouseCursor _cursor = SystemMouseCursors.basic;

  @override
  MouseCursor get cursor => _cursor;

  _Action _action = _Action.none;
  Vec _start = Vec.zero;
  Vec _current = Vec.zero;
  Offset _startScreen = Offset.zero;
  bool _shift = false;
  bool _dragged = false;
  Drawing _orig = Drawing.empty;
  Rect2 _origBounds = const Rect2(0, 0, 0, 0);
  String _dir = '';
  Vec _anchor = Vec.zero;
  Vec _center = Vec.zero;
  double _startAngle = 0;
  SegRef? _dragVertex;
  _HandleKind _dragKind = _HandleKind.anchor;
  Set<SegRef> _dragSet = {};
  SegRef? _narrowTo;

  /// Deletes the selected shapes (or points in vertex mode). Returns false
  /// if nothing was selected.
  bool deleteSelection() => actions.deleteSelection();

  Rect2? get _bounds => stageSelectionBounds(doc.activeDrawing, doc.selection, layerMatrix);

  GizmoHandle? _hitGizmo(Offset screen) {
    final b = _bounds;
    if (b == null) return null;
    final hs = gizmoHandles(b, zoom);
    for (var i = hs.length - 1; i >= 0; i--) {
      final h = hs[i];
      final c = screenOf(h.position);
      if (h.round) {
        if ((screen - c).distance <= h.w / 2 + 2) return h;
      } else if ((screen.dx - c.dx).abs() <= h.w / 2 + 2 &&
          (screen.dy - c.dy).abs() <= h.h / 2 + 2) {
        return h;
      }
    }
    return null;
  }

  /// Handle (anchor/in/out) of a selected vertex under [screen].
  (SegRef, _HandleKind)? _hitVertexHandle(Offset screen) {
    final d = doc.activeDrawing;
    final layer = layerMatrix;
    (SegRef, _HandleKind)? found;
    for (final r in selectedSegs) {
      final seg = vertexAt(d, r);
      if (seg == null) continue;
      if (seg.handleIn.length > 0.1 &&
          (screen - screenOf(layer.apply(seg.point + seg.handleIn))).distance <= 5.5) {
        found = (r, _HandleKind.handleIn);
      }
      if (seg.handleOut.length > 0.1 &&
          (screen - screenOf(layer.apply(seg.point + seg.handleOut))).distance <= 5.5) {
        found = (r, _HandleKind.handleOut);
      }
      if ((screen - screenOf(layer.apply(seg.point))).distance <= 6.5) {
        return (r, _HandleKind.anchor);
      }
    }
    return found;
  }

  double get _tol => localTol(px(selectTolerancePx));

  void _syncOwners() {
    doc.selection = {for (final v in editor.selectedVertices) v.shape};
  }

  @override
  void onDown(ToolPointer p) {
    _action = _Action.none;
    _dragged = false;
    _narrowTo = null;
    if (doc.editableLayer() == null) return;
    beginGesture();
    _start = _current = p.stage;
    _startScreen = p.screen;
    _shift = p.shift;
    _orig = doc.activeDrawing;
    final d = _orig;
    final local = toLocal(p.stage);

    if (editor.vertexMode) {
      final vh = _hitVertexHandle(p.screen);
      if (vh != null && !(p.shift && vh.$2 == _HandleKind.anchor)) {
        if (vh.$2 == _HandleKind.anchor) _narrowTo = vh.$1;
        _beginVertexDrag(vh.$1, vh.$2);
        return;
      }
      final v = hitVertex(d, local, _tol);
      if (v != null) {
        final cur = selectedSegs;
        if (p.shift) {
          if (!cur.remove(v)) cur.add(v);
          selectedSegs = cur;
          _syncOwners();
          doc.touch();
          if (cur.contains(v)) _beginVertexDrag(v, _HandleKind.anchor);
          return;
        }
        if (!cur.contains(v)) {
          selectedSegs = {v};
          _syncOwners();
          doc.touch();
        } else {
          // Dragging moves all selected anchors; a plain click narrows the
          // selection to this one (on pointer up).
          _narrowTo = v;
        }
        _beginVertexDrag(v, _HandleKind.anchor);
        return;
      }
      if (hitTest(d, local, _tol) == null) {
        _action = _Action.vertexMarquee;
        return;
      }
      // Clicked a shape body: back to object mode, then object logic.
      editor.vertexMode = false;
      editor.selectedVertices = {};
    }

    final hit = hitTest(d, local, _tol);
    if (p.clickCount >= 2 && hit != null) {
      if (!doc.selection.contains(hit.index)) doc.selection = {hit.index};
      editor.vertexMode = true;
      selectedSegs = verticesOf(d, doc.selection);
      doc.touch();
      return;
    }
    final g = doc.selection.isEmpty ? null : _hitGizmo(p.screen);
    if (g != null) {
      _origBounds = _bounds!;
      _anchor = g.anchor;
      _center = _origBounds.center;
      _startAngle = _angleDeg(p.stage - _center);
      if (g.action == 'rotate') {
        _action = _Action.rotate;
      } else {
        _action = _Action.scale;
        _dir = g.action.substring(6);
      }
      return;
    }
    if (hit != null) {
      final sel = Set<int>.of(doc.selection);
      if (p.shift) {
        if (!sel.remove(hit.index)) sel.add(hit.index);
      } else if (!sel.contains(hit.index)) {
        sel
          ..clear()
          ..add(hit.index);
      }
      doc.selection = sel;
      doc.touch();
      if (sel.contains(hit.index)) _action = _Action.translatePending;
      return;
    }
    final b = _bounds;
    if (b != null && b.contains(p.stage)) {
      _action = _Action.translatePending;
      return;
    }
    if (!p.shift && doc.selection.isNotEmpty) {
      doc.selection = {};
      doc.touch();
    }
    _action = _Action.marquee;
  }

  void _beginVertexDrag(SegRef v, _HandleKind kind) {
    _action = _Action.vertexDrag;
    _dragVertex = v;
    _dragKind = kind;
    final sel = selectedSegs;
    _dragSet = kind == _HandleKind.anchor && sel.contains(v) ? sel : {v};
  }

  static double _angleDeg(Vec v) => v.angle * 180 / math.pi;

  @override
  void onDrag(ToolPointer p) {
    _current = p.stage;
    if (!_dragged && (p.screen - _startScreen).distance < 1) return;
    switch (_action) {
      case _Action.none:
        return;
      case _Action.marquee:
      case _Action.vertexMarquee:
        _dragged = true;
        editor.repaintOverlay();
        return;
      case _Action.translatePending:
      case _Action.translate:
        _dragged = true;
        _action = _Action.translate;
        final ld = localDelta(p.stage - _start);
        commit(transformShapes(_orig, doc.selection, Affine.translation(ld.x, ld.y)));
      case _Action.rotate:
        _dragged = true;
        var total = _angleDeg(p.stage - _center) - _startAngle;
        if (p.shift) total = (total / 15).round() * 15.0;
        final xf = Affine.about(_center, Affine.rotation(total * math.pi / 180));
        commit(transformShapes(_orig, doc.selection, stageToLocalTransform(xf, layerMatrix)));
      case _Action.scale:
        _dragged = true;
        final (sx, sy) = gizmoScale(_origBounds, _dir, _anchor, p.stage, uniform: p.shift);
        final xf = Affine.about(_anchor, Affine.scaling(sx, sy));
        commit(transformShapes(_orig, doc.selection, stageToLocalTransform(xf, layerMatrix)));
      case _Action.vertexDrag:
        _dragged = true;
        final ld = localDelta(p.stage - _start);
        final v = _dragVertex!;
        final seg = vertexAt(_orig, v);
        if (seg == null) return;
        final Drawing next = switch (_dragKind) {
          _HandleKind.anchor => transformVertices(_orig, _dragSet, Affine.translation(ld.x, ld.y)),
          _HandleKind.handleIn => setVertex(_orig, v, seg.copyWith(handleIn: seg.handleIn + ld)),
          _HandleKind.handleOut => setVertex(_orig, v, seg.copyWith(handleOut: seg.handleOut + ld)),
        };
        commit(next);
    }
  }

  List<Vec> _marqueeLocal() {
    final a = _start, b = _current;
    return [Vec(a.x, a.y), Vec(b.x, a.y), Vec(b.x, b.y), Vec(a.x, b.y)].map(toLocal).toList();
  }

  @override
  void onUp(ToolPointer p) {
    _current = p.stage;
    final d = doc.activeDrawing;
    switch (_action) {
      case _Action.marquee:
        if (_dragged) {
          final found = shapesInPolygon(d, _marqueeLocal());
          doc.selection = _shift ? {...doc.selection, ...found} : found;
          doc.touch();
        }
      case _Action.vertexMarquee:
        if (_dragged) {
          final found = verticesInPolygon(d, _marqueeLocal());
          selectedSegs = _shift ? {...selectedSegs, ...found} : found;
          _syncOwners();
        } else if (!_shift) {
          editor.clearSelection();
        }
        doc.touch();
      case _Action.vertexDrag:
        if (!_dragged && _narrowTo != null) {
          selectedSegs = {_narrowTo!};
          _syncOwners();
          doc.touch();
        }
      default:
        break;
    }
    _narrowTo = null;
    _action = _Action.none;
    _dragVertex = null;
    editor.repaintOverlay();
  }

  @override
  void onHover(ToolPointer p) {
    MouseCursor c = SystemMouseCursors.basic;
    if (editor.vertexMode) {
      if (_hitVertexHandle(p.screen) != null) c = SystemMouseCursors.click;
    } else if (doc.selection.isNotEmpty) {
      final g = _hitGizmo(p.screen);
      if (g != null) {
        c = g.cursor;
      } else if (_bounds?.contains(p.stage) ?? false) {
        c = SystemMouseCursors.move;
      }
    }
    if (c != _cursor) {
      _cursor = c;
      editor.repaintOverlay();
    }
  }

  @override
  void cancel() {
    _action = _Action.none;
    _dragVertex = null;
  }

  @override
  bool onKey(KeyEvent event) {
    if (event is KeyUpEvent) return false;
    final k = event.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      if (event is KeyRepeatEvent) return true;
      actions.escape();
      return true;
    }
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final step = shift ? 10.0 : 1.0;
    final Vec? delta = switch (k) {
      LogicalKeyboardKey.arrowLeft => Vec(-step, 0),
      LogicalKeyboardKey.arrowRight => Vec(step, 0),
      LogicalKeyboardKey.arrowUp => Vec(0, -step),
      LogicalKeyboardKey.arrowDown => Vec(0, step),
      _ => null,
    };
    if (delta == null) return false;
    return nudge(delta);
  }

  /// Moves the selection (or selected vertices) by a stage-space [delta]
  /// as one undo step. Returns false if nothing is selected.
  bool nudge(Vec delta) {
    final d = doc.activeDrawing;
    final vertices = editor.vertexMode && editor.selectedVertices.isNotEmpty;
    if (!vertices && doc.selection.isEmpty) return false;
    if (doc.editableLayer() == null) return true;
    final ld = localDelta(delta);
    final m = Affine.translation(ld.x, ld.y);
    doc.checkpoint();
    doc.writeActiveDrawing(
      vertices ? transformVertices(d, selectedSegs, m) : transformShapes(d, doc.selection, m),
    );
    return true;
  }

  @override
  void paintOverlay(Canvas canvas, Size size) {
    if (editor.vertexMode) {
      paintSelection(canvas, this);
    } else {
      final b = _bounds;
      if (b != null) paintGizmo(canvas, b);
    }
    if ((_action == _Action.marquee || _action == _Action.vertexMarquee) && _dragged) {
      final a = _start, c = _current;
      drawDashed(
        canvas,
        [screenOf(a), screenOf(Vec(c.x, a.y)), screenOf(c), screenOf(Vec(a.x, c.y))],
        strokePaint(gizmoBlue, 1),
        close: true,
        dash: 4,
        gap: 4,
      );
    }
  }

  /// Object-mode gizmo in screen space (spec B §6.2 sizes).
  void paintGizmo(Canvas canvas, Rect2 b) {
    final blue = strokePaint(gizmoBlue, 1);
    final corners = [
      screenOf(Vec(b.left, b.top)),
      screenOf(Vec(b.right, b.top)),
      screenOf(Vec(b.right, b.bottom)),
      screenOf(Vec(b.left, b.bottom)),
    ];
    drawDashed(canvas, corners, blue, close: true);
    final hs = gizmoHandles(b, zoom);
    final top = screenOf(Vec(b.center.x, b.top));
    for (final h in hs) {
      final c = screenOf(h.position);
      if (h.round) {
        canvas.drawLine(top, c, blue);
        canvas.drawCircle(c, 5.5, fillPaint(gizmoBlue));
        canvas.drawCircle(c, 5.5, strokePaint(const Color(0xFFFFFFFF), 1.2));
      } else {
        final r = Rect.fromCenter(center: c, width: h.w, height: h.h);
        canvas.drawRect(r, fillPaint(const Color(0xFFFFFFFF)));
        canvas.drawRect(r, blue);
      }
    }
    final ctr = screenOf(b.center);
    final orange = strokePaint(gizmoOrange, 1.2);
    canvas.drawLine(ctr - const Offset(4, 0), ctr + const Offset(4, 0), orange);
    canvas.drawLine(ctr - const Offset(0, 4), ctr + const Offset(0, 4), orange);
  }
}

/// Scale factors for a gizmo drag (spec B §6.5): [dir] is one of
/// tl,tr,bl,br,t,b,l,r; Shift (uniform) averages the magnitudes; factors
/// are clamped away from zero (|s| ≥ 0.02, sign kept → flips allowed).
(double, double) gizmoScale(Rect2 orig, String dir, Vec anchor, Vec pt, {bool uniform = false}) {
  final handle = switch (dir) {
    'tl' => Vec(orig.left, orig.top),
    'tr' => Vec(orig.right, orig.top),
    'bl' => Vec(orig.left, orig.bottom),
    'br' => Vec(orig.right, orig.bottom),
    't' => Vec(orig.center.x, orig.top),
    'b' => Vec(orig.center.x, orig.bottom),
    'l' => Vec(orig.left, orig.center.y),
    _ => Vec(orig.right, orig.center.y),
  };
  final dx = handle.x - anchor.x, dy = handle.y - anchor.y;
  final scaleX = dir != 't' && dir != 'b';
  final scaleY = dir != 'l' && dir != 'r';
  var sx = scaleX && dx.abs() > 0.001 ? (pt.x - anchor.x) / dx : 1.0;
  var sy = scaleY && dy.abs() > 0.001 ? (pt.y - anchor.y) / dy : 1.0;
  if (uniform && scaleX && scaleY) {
    final u = (sx.abs() + sy.abs()) / 2;
    sx = sy = u;
  }
  double clampS(double s) => s.abs() < 0.02 ? (s < 0 ? -0.02 : 0.02) : s;
  if (scaleX) sx = clampS(sx);
  if (scaleY) sy = clampS(sy);
  return (sx, sy);
}

/// Helper for tests/shell: the select tool instance in an editor.
SelectTool? selectToolOf(Editor editor) => editor.toolFor(ToolId.select) as SelectTool?;
