import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../core/geometry/bezier.dart';
import '../core/geometry/vec.dart';
import '../core/model/shape.dart';
import '../core/util/color.dart';
import '../core/util/random.dart';
import 'assets.dart';

ui.Color toColor(Rgba c, [double opacity = 1]) =>
    ui.Color.from(alpha: (c.a * opacity).clamp(0, 1), red: c.r, green: c.g, blue: c.b);

Float64List affineStorage(Affine m) =>
    Float64List.fromList([m.a, m.b, 0, 0, m.c, m.d, 0, 0, 0, 0, 1, 0, m.tx, m.ty, 0, 1]);

ui.Path bezierToPath(BezierPath p, [ui.Path? into]) {
  final path = into ?? ui.Path();
  final segs = p.segments;
  if (segs.isEmpty) return path;
  path.moveTo(segs.first.point.x, segs.first.point.y);
  final n = p.curveCount;
  for (var i = 0; i < n; i++) {
    final c = p.curveAt(i);
    if (c.isStraight) {
      path.lineTo(c.p3.x, c.p3.y);
    } else {
      path.cubicTo(c.p1.x, c.p1.y, c.p2.x, c.p2.y, c.p3.x, c.p3.y);
    }
  }
  if (p.closed) path.close();
  return path;
}

ui.Path shapeOutline(PathShape s) {
  final path = ui.Path()..fillType = s.evenOdd ? ui.PathFillType.evenOdd : ui.PathFillType.nonZero;
  for (final sp in s.subpaths) {
    bezierToPath(sp, path);
  }
  return path;
}

ui.StrokeCap _cap(StrokeCap c) => switch (c) {
  StrokeCap.butt => ui.StrokeCap.butt,
  StrokeCap.round => ui.StrokeCap.round,
  StrokeCap.square => ui.StrokeCap.square,
};

ui.StrokeJoin _join(StrokeJoin j) => switch (j) {
  StrokeJoin.miter => ui.StrokeJoin.miter,
  StrokeJoin.round => ui.StrokeJoin.round,
  StrokeJoin.bevel => ui.StrokeJoin.bevel,
};

/// Optional color override (onion skins): every stroke uses [stroke],
/// every fill uses [fill], rasters use [rasterOpacity].
class TintStyle {
  const TintStyle(this.stroke, this.fill, this.rasterOpacity);
  final Rgba stroke;
  final Rgba fill;
  final double rasterOpacity;
}

/// Arc-length sampler over a flattened path.
class PathSampler {
  PathSampler(BezierPath path) {
    pts = path.flatten(0.25);
    if (path.closed && pts.length > 1) pts = [...pts, pts.first];
    lengths = List<double>.filled(pts.length, 0);
    for (var i = 1; i < pts.length; i++) {
      lengths[i] = lengths[i - 1] + pts[i].distanceTo(pts[i - 1]);
    }
  }

  late final List<Vec> pts;
  late final List<double> lengths;

  double get length => lengths.isEmpty ? 0 : lengths.last;

  Vec pointAt(double d) {
    if (pts.isEmpty) return Vec.zero;
    if (d <= 0) return pts.first;
    if (d >= length) return pts.last;
    var lo = 0, hi = lengths.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (lengths[mid] <= d) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final seg = lengths[hi] - lengths[lo];
    final t = seg == 0 ? 0.0 : (d - lengths[lo]) / seg;
    return Vec.lerp(pts[lo], pts[hi], t);
  }
}

class _Stamp {
  const _Stamp(this.x, this.y, this.angle, this.width);
  final double x, y, angle, width;
}

/// Precomputed stamp layout of a texture stroke (deterministic per seed).
class TextureLayout {
  TextureLayout(TextureStroke s, ui.Image tex) {
    final sampler = PathSampler(s.guide);
    final L = sampler.length;
    texW = tex.width.toDouble();
    texH = tex.height.toDouble();
    if (L < 0.5) return;
    final rand = SeededRandom(s.seed);
    final base = s.rotation * math.pi / 180;
    final widths = s.pressures;
    final pressure = widths.length >= 2;
    double widthAt(double d) {
      if (!pressure) return s.size;
      final t = (d / L) * (widths.length - 1);
      final i = t.floor();
      final f = t - i;
      final w0 = widths[math.min(i, widths.length - 1)];
      final w1 = widths[math.min(i + 1, widths.length - 1)];
      return w0 + (w1 - w0) * f;
    }

    final avgW = pressure ? widths.reduce((a, b) => a + b) / widths.length : s.size;
    final step = math.max(1.0, avgW * s.spacing / 100);
    for (var d = 0.0; d <= L; d += step) {
      final pt = sampler.pointAt(math.min(d, L));
      final w = widthAt(d);
      final a = base + (rand.next() - 0.5) * 2 * (s.angleJitter / 100) * math.pi;
      final lim = w * s.posJitter / 100;
      final ox = (rand.next() - 0.5) * 2 * lim;
      final oy = (rand.next() - 0.5) * 2 * lim;
      stamps.add(_Stamp(pt.x + ox, pt.y + oy, a, w));
    }
    usesCircles = pressure || s.posJitter != 0;
    if (!usesCircles) {
      final mstep = math.max(2.0, L / 250);
      final m = ui.Path();
      var first = true;
      for (var d = 0.0; d <= L; d += mstep) {
        final pt = sampler.pointAt(d);
        if (first) {
          m.moveTo(pt.x, pt.y);
          first = false;
        } else {
          m.lineTo(pt.x, pt.y);
        }
      }
      maskPath = m;
    }
    final b = s.bounds;
    bounds = ui.Rect.fromLTRB(b.left, b.top, b.right, b.bottom).inflate(4);
  }

  final stamps = <_Stamp>[];
  bool usesCircles = true;
  ui.Path? maskPath;
  late double texW, texH;
  ui.Rect bounds = ui.Rect.zero;
}

final _layouts = Expando<TextureLayout>('textureLayout');
final _layoutTex = Expando<ui.Image>('textureLayoutImage');

TextureLayout textureLayout(TextureStroke s, ui.Image tex) {
  final cached = _layouts[s];
  if (cached != null && identical(_layoutTex[s], tex)) return cached;
  final l = TextureLayout(s, tex);
  _layouts[s] = l;
  _layoutTex[s] = tex;
  return l;
}

/// Paints shapes onto a canvas in stage space.
class ShapePainter {
  ShapePainter({required this.brushes, required this.images});

  final BrushLibrary brushes;
  final ImageStore images;

  void paintShapes(ui.Canvas canvas, List<Shape> shapes, {TintStyle? tint, double opacity = 1}) {
    for (final s in shapes) {
      paintShape(canvas, s, tint: tint, opacity: opacity);
    }
  }

  void paintShape(ui.Canvas canvas, Shape s, {TintStyle? tint, double opacity = 1}) {
    final op = s.opacity * opacity;
    if (op <= 0) return;
    switch (s) {
      case PathShape():
        _paintPath(canvas, s, tint, op);
      case PressureStroke():
        _paintPressure(canvas, s, tint, op);
      case TextureStroke():
        _paintTexture(canvas, s, tint, op);
      case RasterShape():
        final img = images[s.imageId];
        if (img == null) return;
        canvas.save();
        canvas.transform(affineStorage(s.matrix));
        canvas.drawImageRect(
          img,
          ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          ui.Rect.fromCenter(center: ui.Offset.zero, width: s.width, height: s.height),
          ui.Paint()
            ..color = ui.Color.fromRGBO(0, 0, 0, tint != null ? tint.rasterOpacity : op)
            ..filterQuality = ui.FilterQuality.medium,
        );
        canvas.restore();
    }
  }

  void _paintPath(ui.Canvas canvas, PathShape s, TintStyle? tint, double op) {
    if (s.subpaths.isEmpty) return;
    final outline = shapeOutline(s);
    if (s.hasFill) {
      canvas.drawPath(
        outline,
        ui.Paint()
          ..isAntiAlias = true
          ..color = tint != null ? toColor(tint.fill) : toColor(s.fillColor!, op),
      );
    }
    if (!s.hasStroke) return;
    final paint = ui.Paint()
      ..isAntiAlias = true
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = s.strokeWidth
      ..strokeCap = _cap(s.cap)
      ..strokeJoin = _join(s.join)
      ..color = tint != null ? toColor(tint.stroke) : toColor(s.strokeColor!, op);
    if (s.hiddenEdges.isEmpty) {
      canvas.drawPath(outline, paint);
      return;
    }
    // Stroke visible runs of curves, skipping hidden edges.
    for (var si = 0; si < s.subpaths.length; si++) {
      final sp = s.subpaths[si];
      ui.Path? run;
      for (var ci = 0; ci < sp.curveCount; ci++) {
        if (s.hiddenEdges.contains(EdgeRef(si, ci))) {
          if (run != null) canvas.drawPath(run, paint);
          run = null;
          continue;
        }
        final c = sp.curveAt(ci);
        run ??= ui.Path()..moveTo(c.p0.x, c.p0.y);
        run.cubicTo(c.p1.x, c.p1.y, c.p2.x, c.p2.y, c.p3.x, c.p3.y);
      }
      if (run != null) canvas.drawPath(run, paint);
    }
  }

  void _paintPressure(ui.Canvas canvas, PressureStroke s, TintStyle? tint, double op) {
    if (s.points.isEmpty) return;
    final color = tint != null ? toColor(tint.stroke) : toColor(s.color, op);
    // Composite as one layer so overlapping round caps don't darken
    // semi-transparent strokes.
    final needsLayer = color.a < 1;
    if (needsLayer) {
      final b = s.bounds;
      canvas.saveLayer(
        ui.Rect.fromLTRB(b.left, b.top, b.right, b.bottom),
        ui.Paint()..color = ui.Color.fromRGBO(0, 0, 0, color.a),
      );
    }
    final solid = color.withValues(alpha: 1);
    final first = s.points.first;
    canvas.drawCircle(
      ui.Offset(first.point.x, first.point.y),
      first.width / 2,
      ui.Paint()..color = solid,
    );
    final paint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round
      ..color = solid;
    for (var i = 1; i < s.points.length; i++) {
      final a = s.points[i - 1], b = s.points[i];
      paint.strokeWidth = b.width;
      canvas.drawLine(ui.Offset(a.point.x, a.point.y), ui.Offset(b.point.x, b.point.y), paint);
    }
    if (needsLayer) canvas.restore();
  }

  void _paintTexture(ui.Canvas canvas, TextureStroke s, TintStyle? tint, double op) {
    final tex = brushes[s.texture];
    if (tex == null || tint != null) {
      // Missing texture or onion skin: draw the guide as a soft line.
      final color = tint != null ? toColor(tint.stroke) : toColor(s.color, op * 0.8);
      canvas.drawPath(
        bezierToPath(s.guide),
        ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = s.size
          ..strokeCap = ui.StrokeCap.round
          ..strokeJoin = ui.StrokeJoin.round
          ..color = color,
      );
      return;
    }
    final layout = textureLayout(s, tex);
    if (layout.stamps.isEmpty) return;
    final color = toColor(s.color);
    canvas.saveLayer(layout.bounds, ui.Paint()..color = ui.Color.fromRGBO(0, 0, 0, op));
    // 1) mask
    final white = ui.Paint()..color = const ui.Color(0xFFFFFFFF);
    if (layout.usesCircles) {
      for (final st in layout.stamps) {
        canvas.drawCircle(ui.Offset(st.x, st.y), st.width / 2, white);
      }
    } else {
      canvas.drawPath(
        layout.maskPath!,
        ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = s.size
          ..strokeCap = ui.StrokeCap.round
          ..strokeJoin = ui.StrokeJoin.round
          ..color = const ui.Color(0xFFFFFFFF),
      );
    }
    // 2) stamps, kept only where the mask is (srcIn), tinted.
    canvas.saveLayer(layout.bounds, ui.Paint()..blendMode = ui.BlendMode.srcIn);
    final transforms = Float32List(layout.stamps.length * 4);
    final rects = Float32List(layout.stamps.length * 4);
    for (var i = 0; i < layout.stamps.length; i++) {
      final st = layout.stamps[i];
      final scale = st.width / layout.texH;
      final sw = layout.texW * scale;
      // RSTransform: scos, ssin, tx, ty with anchor at stamp center.
      final scos = math.cos(st.angle) * scale, ssin = math.sin(st.angle) * scale;
      final ax = sw / 2 / scale, ay = layout.texH / 2;
      transforms[i * 4] = scos;
      transforms[i * 4 + 1] = ssin;
      transforms[i * 4 + 2] = st.x - scos * ax + ssin * ay;
      transforms[i * 4 + 3] = st.y - ssin * ax - scos * ay;
      rects[i * 4] = 0;
      rects[i * 4 + 1] = 0;
      rects[i * 4 + 2] = layout.texW;
      rects[i * 4 + 3] = layout.texH;
    }
    canvas.drawRawAtlas(
      tex,
      transforms,
      rects,
      null,
      null,
      null,
      ui.Paint()
        ..colorFilter = ui.ColorFilter.mode(color, ui.BlendMode.srcIn)
        ..filterQuality = ui.FilterQuality.medium,
    );
    canvas.restore();
    canvas.restore();
  }
}
