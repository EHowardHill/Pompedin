import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../core/geometry/bezier.dart';
import '../core/geometry/vec.dart';
import '../core/model/drawing.dart';
import '../core/model/layer.dart';
import '../core/model/project.dart';
import '../core/model/resolve.dart';
import '../core/model/shape.dart';
import '../core/model/tree.dart';
import '../core/util/color.dart';
import '../core/util/random.dart';
import 'assets.dart';
import 'shape_painter.dart';

ui.BlendMode toBlend(BlendMode m) => switch (m) {
  BlendMode.normal => ui.BlendMode.srcOver,
  BlendMode.multiply => ui.BlendMode.multiply,
  BlendMode.screen => ui.BlendMode.screen,
  BlendMode.overlay => ui.BlendMode.overlay,
  BlendMode.darken => ui.BlendMode.darken,
  BlendMode.lighten => ui.BlendMode.lighten,
  BlendMode.colorDodge => ui.BlendMode.colorDodge,
  BlendMode.colorBurn => ui.BlendMode.colorBurn,
  BlendMode.hardLight => ui.BlendMode.hardLight,
  BlendMode.softLight => ui.BlendMode.softLight,
  BlendMode.difference => ui.BlendMode.difference,
  BlendMode.exclusion => ui.BlendMode.exclusion,
  BlendMode.hue => ui.BlendMode.hue,
  BlendMode.saturation => ui.BlendMode.saturation,
  BlendMode.color => ui.BlendMode.color,
  BlendMode.luminosity => ui.BlendMode.luminosity,
  BlendMode.add => ui.BlendMode.plus,
};

/// Inputs that vary between editor and export rendering.
class SceneOptions {
  const SceneOptions({
    this.export = false,
    this.playing = false,
    this.activeLayerId,
    this.background = Rgba.white,
    this.transparent = false,
    this.hideActiveLayer = false,
  });

  final bool export;
  final bool playing;
  final int? activeLayerId;
  final Rgba background;
  final bool transparent;

  /// Skip the active layer (tools draw it live with previews).
  final bool hideActiveLayer;
}

/// Composites a project frame. Works in stage coordinates; callers set up
/// the view (editor) or export matrix first.
class SceneRenderer {
  SceneRenderer({required this.brushes, required this.images})
    : shapes = ShapePainter(brushes: brushes, images: images);

  final BrushLibrary brushes;
  final ImageStore images;
  final ShapePainter shapes;
  final resolver = FrameResolver();

  final _pictures = Expando<ui.Picture>('drawingPicture');
  final _pictureBrushes = Expando<int>('drawingPictureBrushes');
  int _brushGeneration = 0;
  ui.Image? _grain;

  /// Call when brush textures change (invalidates cached pictures).
  void brushesChanged() => _brushGeneration++;

  ui.Picture _pictureFor(Drawing d) {
    final cached = _pictures[d];
    if (cached != null && _pictureBrushes[d] == _brushGeneration) return cached;
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec);
    shapes.paintShapes(c, d.shapes);
    final pic = rec.endRecording();
    _pictures[d] = pic;
    _pictureBrushes[d] = _brushGeneration;
    return pic;
  }

  /// Full scene in stage space (background, onions, layers, grain).
  void paint(ui.Canvas canvas, Project p, int frame, SceneOptions o) {
    final camRect = p.cameraRectMatrix(frame);
    final canvasRect = ui.Rect.fromLTWH(0, 0, p.width.toDouble(), p.height.toDouble());

    if (!o.transparent) {
      canvas.save();
      canvas.transform(affineStorage(camRect));
      canvas.drawRect(canvasRect, ui.Paint()..color = toColor(o.background));
      canvas.restore();
    }

    final drawables = p.drawables;
    final showOnions = !o.export && !o.playing && p.brush.onion;
    if (showOnions) _paintOnions(canvas, p, frame, drawables, o, above: false);

    for (final l in drawables) {
      if (!p.isRenderable(l, frame)) continue;
      if (o.export && l.reference) continue;
      if (o.hideActiveLayer && l.id == o.activeLayerId) continue;
      paintLayer(canvas, p, l, frame, o);
    }

    if (showOnions) _paintOnions(canvas, p, frame, drawables, o, above: true);
    if (p.brush.grain) _paintGrain(canvas, p, frame, camRect, canvasRect);
  }

  /// One layer with its opacity, blend mode and transform.
  void paintLayer(
    ui.Canvas canvas,
    Project p,
    DrawLayer l,
    int frame,
    SceneOptions o, {
    Drawing? override,
  }) {
    final res = override == null ? resolver.resolve(l, frame) : null;
    final drawing = override ?? res?.drawing;
    if (drawing == null && !l.isImage) return;
    final opacity = l.opacity * p.ancestorOpacity(l);
    if (opacity <= 0) return;
    final m = p.layerMatrixAt(l, frame);
    final needsLayer = opacity < 1 || l.blendMode != BlendMode.normal;
    if (needsLayer) {
      canvas.saveLayer(
        null,
        ui.Paint()
          ..color = ui.Color.fromRGBO(0, 0, 0, opacity)
          ..blendMode = toBlend(l.blendMode),
      );
    }
    canvas.save();
    if (!m.isIdentity) canvas.transform(affineStorage(m));
    if (l.isImage) {
      _paintImageLayer(canvas, p, l, drawing);
    } else if (drawing != null && drawing.shapes.isNotEmpty) {
      final wobble = l.wobble.enabled && (o.export || o.playing || l.id != o.activeLayerId);
      if (wobble) {
        shapes.paintShapes(canvas, wobbled(drawing.shapes, l, frame));
      } else {
        canvas.drawPicture(_pictureFor(drawing));
      }
    }
    canvas.restore();
    if (needsLayer) canvas.restore();
  }

  void _paintImageLayer(ui.Canvas canvas, Project p, DrawLayer l, Drawing? d, {double alpha = 1}) {
    final img = images[l.imageId];
    if (img == null) return;
    final m = d?.imageMatrix ?? Affine.translation(p.cx, p.cy);
    canvas.save();
    canvas.transform(affineStorage(m));
    final w = img.width.toDouble(), h = img.height.toDouble();
    canvas.drawImageRect(
      img,
      ui.Rect.fromLTWH(0, 0, w, h),
      ui.Rect.fromCenter(center: ui.Offset.zero, width: w, height: h),
      ui.Paint()
        ..filterQuality = ui.FilterQuality.medium
        ..color = ui.Color.fromRGBO(0, 0, 0, alpha),
    );
    canvas.restore();
  }

  static List<Shape> wobbled(List<Shape> shapes, DrawLayer l, int frame) {
    final w = l.wobble;
    final seed = w.perFrame ? frame * 7919 + l.id * 104729 : l.id * 104729 + 42;
    final r = SeededRandom(seed);
    final e = (w.offset == 0 ? 3 : w.offset) * (w.scale == 0 ? 1 : w.scale);
    Vec jitter(bool apply) {
      final dx = (r.next() - 0.5) * 2 * e, dy = (r.next() - 0.5) * 2 * e;
      return apply ? Vec(dx, dy) : Vec.zero;
    }

    return [
      for (final s in shapes)
        switch (s) {
          PathShape() => () {
            final apply = (s.hasStroke && w.stroke) || (s.hasFill && w.fill);
            return s.copyWith(
              subpaths: [
                for (final sp in s.subpaths)
                  BezierPath([
                    for (final seg in sp.segments) seg.translate(jitter(apply)),
                  ], closed: sp.closed),
              ],
            );
          }(),
          PressureStroke() => PressureStroke(
            color: s.color,
            opacity: s.opacity,
            points: [
              for (final pt in s.points)
                PressurePoint(pt.point + jitter(w.stroke), pt.width, pt.angle),
            ],
          ),
          _ => s,
        },
    ];
  }

  /// Moho's onion-skin colours: past frames red, future frames green.
  static const pastTint = Rgba(0.9, 0.15, 0.1);
  static const futureTint = Rgba(0.1, 0.7, 0.15);

  void _paintOnions(
    ui.Canvas canvas,
    Project p,
    int frame,
    List<DrawLayer> drawables,
    SceneOptions o, {
    required bool above,
  }) {
    for (final rule in p.onions) {
      if (rule.above != above) continue;
      final target = rule.targetFrame(frame);
      if (target < 0 || target >= p.length || target == frame) continue;
      final op = rule.opacity / 100;
      final tint = rule.isFuture(frame) ? futureTint : pastTint;
      final style = TintStyle(tint.withAlpha(op), tint.withAlpha(op * 0.3), op * 0.6);
      for (final l in drawables) {
        if (!p.isRenderable(l, target)) continue;
        if (p.brush.onionIsolate && l.id != o.activeLayerId) continue;
        final res = resolver.resolve(l, target);
        if (res == null) continue;
        final cur = resolver.resolve(l, frame);
        if (cur != null && identical(cur.drawing, res.drawing)) continue;
        canvas.save();
        final m = p.layerMatrixAt(l, target);
        if (!m.isIdentity) canvas.transform(affineStorage(m));
        if (l.isImage) {
          _paintImageLayer(canvas, p, l, res.drawing, alpha: op * 0.5);
        } else {
          shapes.paintShapes(canvas, res.drawing.shapes, tint: style);
        }
        canvas.restore();
      }
    }
  }

  void _paintGrain(ui.Canvas canvas, Project p, int frame, Affine camRect, ui.Rect canvasRect) {
    final grain = _grain;
    if (grain == null) {
      _makeGrain();
      return;
    }
    final cam = p.cameraAt(frame);
    final clip = ui.Path()
      ..addPolygon([
        for (final c in [
          Vec.zero,
          Vec(p.width.toDouble(), 0),
          Vec(p.width.toDouble(), p.height.toDouble()),
          Vec(0, p.height.toDouble()),
        ])
          () {
            final q = camRect.apply(c);
            return ui.Offset(q.x, q.y);
          }(),
      ], true);
    canvas.save();
    canvas.clipPath(clip);
    final s = math.max(p.width * 1.6 / 1024, p.height * 1.6 / 1024) / cam.zoom;
    final r = SeededRandom(frame * 1234);
    final ox = (r.next() - 0.5) * p.width * 0.5 / cam.zoom;
    final oy = (r.next() - 0.5) * p.height * 0.5 / cam.zoom;
    final rot = cam.rotation * math.pi / 180;
    final off = Vec(ox, oy).rotate(rot);
    final m =
        Affine.translation(cam.x + off.x, cam.y + off.y) *
        Affine.rotation(rot) *
        Affine.scaling(s, s) *
        Affine.translation(-512, -512);
    canvas.transform(affineStorage(m));
    canvas.drawImage(
      grain,
      ui.Offset.zero,
      ui.Paint()
        ..blendMode = ui.BlendMode.multiply
        ..color = ui.Color.fromRGBO(0, 0, 0, p.brush.grainAmount / 100 * 0.5),
    );
    canvas.restore();
  }

  bool _makingGrain = false;
  void _makeGrain() {
    if (_makingGrain) return;
    _makingGrain = true;
    const n = 1024;
    final px = Uint8List(n * n * 4);
    final rnd = math.Random(7);
    for (var i = 0; i < n * n; i++) {
      final v = rnd.nextBool() ? 255 : 0;
      px[i * 4] = v;
      px[i * 4 + 1] = v;
      px[i * 4 + 2] = v;
      px[i * 4 + 3] = rnd.nextInt(256);
    }
    ui.decodeImageFromPixels(px, n, n, ui.PixelFormat.rgba8888, (img) {
      _grain = img;
      onGrainReady?.call();
    });
  }

  /// Notified when the async grain texture finishes (to repaint).
  void Function()? onGrainReady;

  /// Prepares async resources (grain, images) before an export.
  Future<void> prepare(Project p) async {
    await images.ready(p.assets);
    if (p.brush.grain && _grain == null) {
      _makeGrain();
      while (_grain == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }
  }

  /// Renders [frame] through the camera to a [width]×[height] image.
  Future<ui.Image> renderFrame(
    Project p,
    int frame, {
    required int width,
    required int height,
    Rgba background = Rgba.white,
    bool transparent = false,
  }) async {
    await prepare(p);
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec, ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
    if (!transparent) {
      c.drawRect(
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..color = toColor(background),
      );
    }
    c.clipRect(ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
    c.transform(affineStorage(p.exportMatrix(frame, width.toDouble(), height.toDouble())));
    paint(
      c,
      p,
      frame,
      SceneOptions(export: true, background: background, transparent: transparent),
    );
    final pic = rec.endRecording();
    final img = await pic.toImage(width, height);
    pic.dispose();
    return img;
  }
}
