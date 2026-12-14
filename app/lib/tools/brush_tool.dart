import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' hide StrokeCap, StrokeJoin;

import '../core/geometry/bezier.dart';
import '../core/geometry/simplify.dart';
import '../core/geometry/vec.dart';
import '../core/model/project.dart';
import '../core/model/resolve.dart';
import '../core/model/shape.dart';
import '../core/ops/shape_ops.dart';
import '../core/util/color.dart';
import '../editor/tool.dart';
import '../render/shape_painter.dart';
import 'tool_base.dart';

/// Pressure strokes drawn with Stroke off use this colour (original).
const pressureFallbackColor = Rgba(0x1e / 255, 0x1e / 255, 0x24 / 255);

/// Freehand brush: plain vector strokes, pressure strokes and texture
/// strokes, with optional H/V symmetry (spec B §2, §3, §8).
class BrushTool extends BaseTool {
  BrushTool(super.editor);

  @override
  ToolId get id => ToolId.brush;

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;

  bool _drawing = false;
  final _points = <Vec>[];
  final _pressure = <PressurePoint>[];
  late BrushSettings _cfg;
  late bool _legacy;
  int _seed = 0;
  Affine _layer = Affine.identity;

  @override
  bool get busy => _drawing;

  double get _minDist => _legacy ? 3.5 : 1.5;

  bool get _usingTex => _cfg.texture != null;

  double _pressureOf(ToolPointer p) {
    final v = p.pressure;
    return v <= 0 ? 1 : v.clamp(0.0, 1.0);
  }

  @override
  void onDown(ToolPointer p) {
    if (editor.playing) editor.stop();
    final layer = editableVectorLayer(doc);
    if (layer == null) return;
    beginGesture();
    _cfg = project.brush;
    _legacy = editor.prefs.legacyTablet;
    _layer = layerMatrix;
    _seed = DateTime.now().millisecondsSinceEpoch.toSigned(32);
    _points.clear();
    _pressure.clear();
    editor.vertexMode = false;
    editor.selectedVertices = {};
    doc.selection = {};
    final local = _toLocal(p.stage);
    _drawing = true;
    if (_cfg.pressure) {
      _pressure.add(PressurePoint(local, math.max(0.5, _cfg.size * _pressureOf(p)), 0));
    } else {
      _points.add(local);
    }
    editor.repaintOverlay();
  }

  Vec _toLocal(Vec stage) => (_layer.inverted() ?? Affine.identity).apply(stage);

  Vec get _last => _cfg.pressure ? _pressure.last.point : _points.last;

  @override
  void onDrag(ToolPointer p) {
    if (!_drawing) return;
    final local = _toLocal(p.stage);
    if (local.distanceSquaredTo(_last) < _minDist * _minDist) return;
    _add(local, p);
    editor.repaintOverlay();
  }

  void _add(Vec local, ToolPointer p) {
    if (_cfg.pressure) {
      final prev = _pressure.last;
      final delta = local - prev.point;
      final angle = delta.length > 0.5 ? delta.angle * 180 / math.pi : prev.angle;
      _pressure.add(PressurePoint(local, math.max(0.5, _cfg.size * _pressureOf(p)), angle));
    } else {
      _points.add(local);
    }
  }

  @override
  void onUp(ToolPointer p) {
    if (!_drawing) return;
    _drawing = false;
    final local = _toLocal(p.stage);
    if (local.distanceTo(_last) > 0.1) _add(local, p);
    final shapes = _cfg.pressure ? _buildPressure() : _buildNormal();
    _points.clear();
    _pressure.clear();
    editor.repaintOverlay();
    if (shapes.isEmpty) return;
    _commit(shapes);
  }

  @override
  void cancel() {
    if (!_drawing) return;
    _drawing = false;
    _points.clear();
    _pressure.clear();
    editor.repaintOverlay();
  }

  /// Plain/texture stroke from [_points].
  List<Shape> _buildNormal() {
    final cfg = _cfg;
    final tol = cfg.smoothTolerance;
    final strokeColor = cfg.autoStroke ? cfg.strokeColor : null;
    if (_usingTex) {
      final guideSegs = _fit(_points, tol, closed: false);
      if (guideSegs.length < 2) return const [];
      final guide = BezierPath(guideSegs);
      return [
        if (cfg.autoFill) _fillShape(BezierPath(guideSegs, closed: true)),
        _texture(guide, const []),
      ];
    }
    if (strokeColor == null && !cfg.autoFill) {
      doc.notice('Turn on Stroke or Fill to draw');
      return const [];
    }
    final closed = cfg.autoFill;
    final segs = _fit(_points, tol, closed: closed);
    return [
      PathShape(
        subpaths: [BezierPath(segs, closed: closed && segs.length > 2)],
        strokeColor: strokeColor,
        fillColor: cfg.autoFill ? cfg.fillColor : null,
        strokeWidth: cfg.size,
        cap: StrokeCap.round,
        join: StrokeJoin.round,
      ),
    ];
  }

  List<Segment> _fit(List<Vec> pts, double tol, {required bool closed}) {
    if (pts.length == 1) {
      // A click: a tiny segment so the round cap renders a dot.
      return [Segment(pts.first), Segment(pts.first + const Vec(0.01, 0))];
    }
    // Legacy tablet mode: the original ran smooth('continuous') before
    // simplify(), but Paper's simplify refits the anchors only (handles are
    // ignored), so the C2 pass has no visible effect and is skipped.
    final segs = fitCurve(pts, tol, closed: closed && pts.length > 2);
    return segs.length >= 2 ? segs : [Segment(pts.first), Segment(pts.last)];
  }

  PathShape _fillShape(BezierPath outline) => PathShape(
    subpaths: [outline],
    fillColor: _cfg.fillColor,
    strokeWidth: 0,
    cap: StrokeCap.round,
    join: StrokeJoin.round,
  );

  TextureStroke _texture(BezierPath guide, List<double> pressures) => TextureStroke(
    guide: guide,
    texture: _cfg.texture!,
    color: _cfg.strokeColor,
    size: _cfg.size,
    pressures: pressures,
    spacing: _cfg.spacing,
    rotation: _cfg.rotation,
    angleJitter: _cfg.angleJitter,
    posJitter: _cfg.posJitter,
    seed: _seed,
  );

  List<Shape> _buildPressure() {
    final cfg = _cfg;
    if (_usingTex) {
      if (_pressure.length < 2) return const [];
      final pts = [for (final q in _pressure) q.point];
      final tol = cfg.smoothTolerance;
      final guide = BezierPath(_fit(pts, tol, closed: false));
      return [
        if (cfg.autoFill) _fillShape(BezierPath(_fit(pts, tol, closed: true), closed: true)),
        _texture(guide, [for (final q in _pressure) q.width]),
      ];
    }
    return [
      PressureStroke(
        points: List.of(_pressure),
        color: cfg.autoStroke ? cfg.strokeColor : pressureFallbackColor,
      ),
    ];
  }

  void _commit(List<Shape> created) {
    final d = doc.activeDrawing;
    final base = d.shapes.length;
    final mirrors = _mirrors(created);
    final next = d.withShapes([...d.shapes, ...created, ...mirrors]);
    commit(next);
    // Select the new stroke (the stroke itself, not its fill companion or
    // mirrors), like the original.
    final sel = <int>{};
    for (var k = 0; k < created.length; k++) {
      final s = created[k];
      if (created.length > 1 && s is PathShape && !s.hasStroke) continue;
      sel.add(base + k);
    }
    doc.selection = sel;
    doc.touch();
  }

  /// Symmetry copies (spec §8): mirror axes are canvas positions mapped
  /// through the camera, mirrored in layer-local space around the camera
  /// rotation.
  List<Shape> _mirrors(List<Shape> originals) {
    final cfg = _cfg;
    if (!cfg.symmetryH && !cfg.symmetryV) return const [];
    final m = symmetryMatrices(project, doc.frame, _layer, cfg);
    return [
      for (final mm in m)
        for (final s in originals) transformShape(s, mm),
    ];
  }

  @override
  void paintOverlay(Canvas canvas, Size size) {
    if (!_drawing) {
      paintSelection(canvas, this);
      return;
    }
    canvas.save();
    canvas.transform(affineStorage(editor.view.matrix * _layer));
    final cfg = _cfg;
    if (cfg.pressure) {
      final color = toColor(
        cfg.autoStroke || _usingTex ? cfg.strokeColor : pressureFallbackColor,
        _usingTex ? 0.35 : 1,
      );
      if (_usingTex) {
        canvas.drawPath(
          polylinePath([for (final q in _pressure) q.point]),
          strokePaint(color, 2)..strokeCap = ui.StrokeCap.round,
        );
      } else {
        final first = _pressure.first;
        canvas.drawCircle(Offset(first.point.x, first.point.y), first.width / 2, fillPaint(color));
        final paint = strokePaint(color, 1)..strokeCap = ui.StrokeCap.round;
        for (var i = 1; i < _pressure.length; i++) {
          final a = _pressure[i - 1], b = _pressure[i];
          paint.strokeWidth = b.width;
          canvas.drawLine(Offset(a.point.x, a.point.y), Offset(b.point.x, b.point.y), paint);
        }
      }
    } else if (_points.isNotEmpty) {
      final path = polylinePath(_points);
      if (cfg.autoFill) {
        canvas.drawPath(
          polylinePath(_points)..close(),
          fillPaint(toColor(cfg.fillColor, _usingTex ? 0.6 : 1)),
        );
      }
      if (cfg.autoStroke || _usingTex) {
        canvas.drawPath(
          path,
          strokePaint(toColor(cfg.strokeColor, _usingTex ? 0.35 : 1), cfg.size)
            ..strokeCap = ui.StrokeCap.round
            ..strokeJoin = ui.StrokeJoin.round,
        );
      }
    }
    canvas.restore();
  }
}

/// Layer-local mirror transforms for the enabled symmetry axes, in the
/// original order (H, V, then both → 4-way).
List<Affine> symmetryMatrices(Project project, int frame, Affine layer, BrushSettings cfg) {
  if (!cfg.symmetryH && !cfg.symmetryV) return const [];
  final cam = project.cameraAt(frame);
  final canvasPt = Vec(cfg.symmetryHPos ?? project.cx, cfg.symmetryVPos ?? project.cy);
  final center = project.cameraRectMatrix(frame).apply(canvasPt);
  final c = (layer.inverted() ?? Affine.identity).apply(center);
  final r = cam.rotation * math.pi / 180;
  Affine mirror(double sx, double sy) =>
      Affine.about(c, Affine.rotation(r) * Affine.scaling(sx, sy) * Affine.rotation(-r));
  return [
    if (cfg.symmetryH) mirror(-1, 1),
    if (cfg.symmetryV) mirror(1, -1),
    if (cfg.symmetryH && cfg.symmetryV) mirror(-1, -1),
  ];
}
