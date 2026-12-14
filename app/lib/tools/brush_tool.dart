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
import '../editor/tool.dart';
import '../render/shape_painter.dart';
import '../render/variable_stroke.dart';
import 'tool_base.dart';

/// Freehand brush (Moho's Freehand tool, F): fitted Bézier paths whose
/// points carry a line width, so pen pressure and Taper Start / End give
/// a smooth variable-width outline that stays editable. Texture strokes
/// stamp a brush image along the fitted guide. Optional H/V symmetry.
class BrushTool extends BaseTool {
  BrushTool(super.editor);

  @override
  ToolId get id => ToolId.brush;

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;

  bool _drawing = false;

  /// Pointer position while hovering (mouse, Pencil hover), for the brush
  /// size outline.
  Vec? _hover;

  /// Raw samples in layer space with pen pressure (1 for a mouse).
  final _samples = <({Vec point, double pressure})>[];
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
  void onHover(ToolPointer p) {
    _hover = p.stage;
    editor.repaintOverlay();
  }

  @override
  void onExit() => _hover = null;

  @override
  void onDown(ToolPointer p) {
    _hover = null;
    if (editor.playing) editor.stop();
    final layer = editableVectorLayer(doc);
    if (layer == null) return;
    beginGesture();
    _cfg = project.brush;
    _legacy = editor.prefs.legacyTablet;
    _layer = layerMatrix;
    _seed = DateTime.now().millisecondsSinceEpoch.toSigned(32);
    _samples.clear();
    editor.vertexMode = false;
    editor.selectedVertices = {};
    doc.selection = {};
    _drawing = true;
    _samples.add((point: _toLocal(p.stage), pressure: _pressureOf(p)));
    editor.repaintOverlay();
  }

  Vec _toLocal(Vec stage) => (_layer.inverted() ?? Affine.identity).apply(stage);

  @override
  void onDrag(ToolPointer p) {
    if (!_drawing) return;
    final local = _toLocal(p.stage);
    if (local.distanceSquaredTo(_samples.last.point) < _minDist * _minDist) return;
    _samples.add((point: local, pressure: _pressureOf(p)));
    editor.repaintOverlay();
  }

  @override
  void onUp(ToolPointer p) {
    if (!_drawing) return;
    _drawing = false;
    final local = _toLocal(p.stage);
    if (local.distanceTo(_samples.last.point) > 0.1) {
      _samples.add((point: local, pressure: _pressureOf(p)));
    }
    final shapes = _usingTex ? _buildTexture() : _buildPath();
    _samples.clear();
    editor.repaintOverlay();
    if (shapes.isEmpty) return;
    _commit(shapes);
  }

  @override
  void cancel() {
    _hover = null;
    if (!_drawing) return;
    _drawing = false;
    _samples.clear();
    editor.repaintOverlay();
  }

  List<Vec> get _points => [for (final q in _samples) q.point];

  /// Width factor (of the brush size) at each sample: pen pressure when
  /// enabled, times the taper envelope. [live] tapers the start only,
  /// since the end isn't known while drawing.
  List<double> _widthFactors({bool live = false}) {
    final cfg = _cfg;
    final n = _samples.length;
    final minF = math.min(1.0, 0.5 / math.max(cfg.size, 0.5));
    final out = [for (final q in _samples) cfg.pressure ? math.max(minF, q.pressure) : 1.0];
    final taperS = cfg.taperStart, taperE = cfg.taperEnd && !live;
    if ((!taperS && !taperE) || n < 2) return out;
    final cum = List<double>.filled(n, 0);
    for (var i = 1; i < n; i++) {
      cum[i] = cum[i - 1] + _samples[i].point.distanceTo(_samples[i - 1].point);
    }
    final total = cum.last;
    if (total <= 0) return out;
    // Each taper spans up to 40% of the stroke (Moho-like long taper).
    final span = total * (taperS && taperE ? 0.4 : 0.5);
    double ease(double d) => math.sin((d / span).clamp(0.0, 1.0) * math.pi / 2);
    for (var i = 0; i < n; i++) {
      var k = 1.0;
      if (taperS) k *= ease(cum[i]);
      if (taperE) k *= ease(total - cum[i]);
      out[i] *= k;
    }
    return out;
  }

  /// The plain stroke: a fitted path, widths sampled at its anchors.
  List<Shape> _buildPath() {
    final cfg = _cfg;
    final strokeColor = cfg.autoStroke ? cfg.strokeColor : null;
    if (strokeColor == null && !cfg.autoFill) {
      doc.notice('Turn on Stroke or Fill to draw');
      return const [];
    }
    final closed = cfg.autoFill;
    final pts = _points;
    var segs = _fit(pts, cfg.smoothTolerance, closed: closed);
    if (strokeColor != null) {
      final f = _widthFactors();
      if (f.any((w) => w != 1)) {
        segs = [for (final g in segs) g.copyWith(width: f[_nearestSample(pts, g.point)])];
      }
    }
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

  /// Index of the raw sample nearest [p] (fitted anchors lie on samples).
  static int _nearestSample(List<Vec> pts, Vec p) {
    var best = 0;
    var bestD = double.infinity;
    for (var i = 0; i < pts.length; i++) {
      final d = pts[i].distanceSquaredTo(p);
      if (d < bestD) {
        bestD = d;
        best = i;
        if (d == 0) break;
      }
    }
    return best;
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

  List<Shape> _buildTexture() {
    final cfg = _cfg;
    final pts = _points;
    if (pts.length < 2) return const [];
    final tol = cfg.smoothTolerance;
    final guide = BezierPath(_fit(pts, tol, closed: false));
    return [
      if (cfg.autoFill) _fillShape(BezierPath(_fit(pts, tol, closed: true), closed: true)),
      _texture(guide),
    ];
  }

  TextureStroke _texture(BezierPath guide, {bool live = false}) {
    final cfg = _cfg;
    final varies = cfg.pressure || cfg.taperStart || cfg.taperEnd;
    final f = varies ? _widthFactors(live: live) : const <double>[];
    return TextureStroke(
      guide: guide,
      texture: cfg.texture!,
      color: cfg.strokeColor,
      size: cfg.size,
      pressures: [for (final k in f) math.max(0.5, cfg.size * k)],
      spacing: cfg.spacing,
      rotation: cfg.rotation,
      angleJitter: cfg.angleJitter,
      posJitter: cfg.posJitter,
      seed: _seed,
    );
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
      final h = _hover;
      if (h != null) {
        // The brush's footprint, in a colour that shows on light and dark.
        final r = math.max(project.brush.size / 2 * zoom * layerMatrix.scaleFactor, 1.5);
        final o = screenOf(h);
        canvas.drawCircle(o, r + 0.5, strokePaint(const Color(0x99FFFFFF), 1));
        canvas.drawCircle(o, r, strokePaint(const Color(0xB3000000), 1));
      }
      return;
    }
    canvas.save();
    canvas.transform(affineStorage(editor.view.matrix * _layer));
    final cfg = _cfg;
    final pts = _points;
    if (cfg.autoFill && pts.length > 2) {
      canvas.drawPath(
        polylinePath(pts)..close(),
        fillPaint(toColor(cfg.fillColor, _usingTex ? 0.6 : 1)),
      );
    }
    if (_usingTex) {
      final painter = editor.shapePainter;
      final live = cfg.liveTexture && painter != null && painter.brushes[cfg.texture!] != null;
      if (live && pts.length >= 2) {
        // Stamp the texture along the raw samples as the stroke grows
        // (stamps are laid out from the start, so they stay put); the
        // committed stroke uses the smoothed fit.
        painter.paintShape(
          canvas,
          _texture(BezierPath([for (final p in pts) Segment(p)]), live: true),
        );
      }
      if (!live || cfg.showGuide) {
        canvas.drawPath(
          polylinePath(pts),
          strokePaint(toColor(cfg.strokeColor, live ? 0.5 : 0.35), live ? 1 / editor.view.zoom : 2)
            ..strokeCap = ui.StrokeCap.round,
        );
      }
    } else if (cfg.autoStroke) {
      // The live stroke is the final outline (start taper included), so
      // it doesn't jump on release apart from the smoothing fit.
      final f = _widthFactors(live: true);
      final path = ui.Path();
      addSweptOutline(path, [
        for (var i = 0; i < pts.length; i++) (p: pts[i], r: cfg.size * f[i] / 2),
      ]);
      canvas.drawPath(path, fillPaint(toColor(cfg.strokeColor)));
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
