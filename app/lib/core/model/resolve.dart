import 'dart:math' as math;

import '../geometry/bezier.dart';
import '../geometry/vec.dart';
import 'drawing.dart';
import 'layer.dart';
import 'project.dart';
import 'shape.dart';

/// What a layer displays at a frame.
class ResolvedFrame {
  const ResolvedFrame({
    required this.keyFrame,
    required this.drawing,
    this.isTween = false,
    this.isLoop = false,
    this.sourceKey,
  });

  /// The frame a non-derived edit writes to.
  final int keyFrame;
  final Drawing drawing;
  final bool isTween;
  final bool isLoop;

  /// The underlying keyframe whose drawing (or tween) is shown; used to
  /// tell onion skins apart from the current exposure.
  final int? sourceKey;

  bool get isDerived => isTween || isLoop;
}

/// Resolves keyframes, tweens and loops. Tween results are memoized on the
/// identity of the two source drawings so repeated renders return the
/// SAME [Drawing] object (keeps render caches hot).
class FrameResolver {
  final _tweenCache = <(int, int), (Drawing, Drawing, Drawing)>{};

  void clear() => _tweenCache.clear();

  ResolvedFrame? resolve(DrawLayer layer, int f, [int depth = 0]) {
    final frames = layer.frames;
    if (frames.isEmpty || depth > 64) return null;
    final prev = frames.lastKeyBefore(f + 1);
    if (prev == null) return null;
    final next = frames.firstKeyAfter(f);

    // Loops take precedence over tweens.
    final loop = layer.loops[prev];
    if (loop != null && loop.active && f > prev) {
      final elapsed = f - prev;
      int? target;
      if (loop.mode == LoopMode.relative) {
        final start = math.max(0, prev - loop.value);
        final len = prev - start + 1;
        if (len > 0) target = start + ((elapsed - 1) % len);
      } else {
        final len = prev - loop.value + 1;
        if (len > 0) target = loop.value + ((elapsed - 1) % len);
      }
      if (target != null && target >= 0 && target != f) {
        final r = resolve(layer, target, depth + 1);
        if (r != null) {
          return ResolvedFrame(
            keyFrame: f,
            drawing: r.drawing,
            isTween: r.isTween,
            isLoop: true,
            sourceKey: r.sourceKey ?? r.keyFrame,
          );
        }
      }
    }

    final a = frames[prev]!;
    if (prev == f || next == null || !layer.tweens.contains(prev)) {
      return ResolvedFrame(keyFrame: prev, drawing: a, sourceKey: prev);
    }
    final b = frames[next]!;
    final t = (f - prev) / (next - prev);
    final key = (layer.id, f);
    final cached = _tweenCache[key];
    if (cached != null && identical(cached.$1, a) && identical(cached.$2, b)) {
      return ResolvedFrame(keyFrame: f, drawing: cached.$3, isTween: true, sourceKey: f);
    }
    final Drawing out;
    if (layer.isImage) {
      if (a.imageMatrix == null || b.imageMatrix == null) {
        return ResolvedFrame(keyFrame: prev, drawing: a, sourceKey: prev);
      }
      out = Drawing(const [], imageMatrix: lerpAffine(a.imageMatrix!, b.imageMatrix!, t));
    } else {
      if (a.shapes.length != b.shapes.length) {
        return ResolvedFrame(keyFrame: prev, drawing: a, sourceKey: prev);
      }
      out = Drawing([
        for (var i = 0; i < a.shapes.length; i++) lerpShape(a.shapes[i], b.shapes[i], t),
      ]);
    }
    if (_tweenCache.length > 512) _tweenCache.clear();
    _tweenCache[key] = (a, b, out);
    return ResolvedFrame(keyFrame: f, drawing: out, isTween: true, sourceKey: f);
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// Interpolates geometry and widths; colors/style come from [a].
/// Incompatible parts (different kind or segment counts) keep [a].
Shape lerpShape(Shape a, Shape b, double t) {
  if (a is PathShape && b is PathShape) {
    var subpaths = a.subpaths;
    if (a.subpaths.length == b.subpaths.length) {
      subpaths = [
        for (var i = 0; i < a.subpaths.length; i++) _lerpPath(a.subpaths[i], b.subpaths[i], t),
      ];
    }
    return a.copyWith(subpaths: subpaths, strokeWidth: _lerp(a.strokeWidth, b.strokeWidth, t));
  }
  if (a is PressureStroke && b is PressureStroke) {
    if (a.points.length != b.points.length) return a;
    return PressureStroke(
      color: a.color,
      opacity: a.opacity,
      points: [
        for (var i = 0; i < a.points.length; i++)
          PressurePoint(
            Vec.lerp(a.points[i].point, b.points[i].point, t),
            _lerp(a.points[i].width, b.points[i].width, t),
            _lerp(a.points[i].angle, b.points[i].angle, t),
          ),
      ],
    );
  }
  if (a is TextureStroke && b is TextureStroke) {
    final pressures = a.pressures.length == b.pressures.length
        ? [for (var i = 0; i < a.pressures.length; i++) _lerp(a.pressures[i], b.pressures[i], t)]
        : a.pressures;
    return a.copyWith(
      guide: _lerpPath(a.guide, b.guide, t),
      size: _lerp(a.size, b.size, t),
      pressures: pressures,
    );
  }
  if (a is RasterShape && b is RasterShape) {
    return RasterShape(
      imageId: a.imageId,
      width: a.width,
      height: a.height,
      matrix: lerpAffine(a.matrix, b.matrix, t),
      opacity: a.opacity,
    );
  }
  return a;
}

BezierPath _lerpPath(BezierPath a, BezierPath b, double t) {
  if (a.segments.length != b.segments.length) return a;
  return BezierPath([
    for (var i = 0; i < a.segments.length; i++) Segment.lerp(a.segments[i], b.segments[i], t),
  ], closed: a.closed);
}

/// Paper.js `Matrix.decompose`.
({Vec translation, double rotation, Vec scaling, Vec skewing}) decompose(Affine m) {
  final a = m.a, b = m.b, c = m.c, d = m.d;
  final det = a * d - b * c;
  double rot;
  Vec scale, skew;
  if (a != 0 || b != 0) {
    final r = math.sqrt(a * a + b * b);
    rot = math.acos(a / r) * (b > 0 ? 1 : -1);
    scale = Vec(r, det / r);
    skew = Vec(math.atan2(a * c + b * d, r * r), 0);
  } else if (c != 0 || d != 0) {
    final s = math.sqrt(c * c + d * d);
    rot = math.asin(c / s) * (d > 0 ? 1 : -1);
    scale = Vec(det / s, s);
    skew = Vec(0, math.atan2(a * c + b * d, s * s));
  } else {
    rot = 0;
    scale = Vec.zero;
    skew = Vec.zero;
  }
  return (translation: Vec(m.tx, m.ty), rotation: rot, scaling: scale, skewing: skew);
}

/// Rebuilds T·R·S·Shear from decomposed parts (radians).
Affine compose(Vec t, double rot, Vec s, Vec skew) {
  final shear = Affine(1, math.tan(skew.y), math.tan(skew.x), 1, 0, 0);
  return Affine.translation(t.x, t.y) * Affine.rotation(rot) * Affine.scaling(s.x, s.y) * shear;
}

Affine lerpAffine(Affine a, Affine b, double t) {
  if (a == b) return a;
  final da = decompose(a), db = decompose(b);
  return compose(
    Vec.lerp(da.translation, db.translation, t),
    _lerp(da.rotation, db.rotation, t),
    Vec.lerp(da.scaling, db.scaling, t),
    Vec.lerp(da.skewing, db.skewing, t),
  );
}

/// Linear keyframe interpolation holding the first/last key outside range.
T interpolateKeys<T>(
  Map<int, T> keys,
  List<int> sorted,
  int f,
  T def,
  T Function(T, T, double) lerp,
) {
  if (sorted.isEmpty) return def;
  if (sorted.length == 1 || f <= sorted.first) return keys[sorted.first] as T;
  if (f >= sorted.last) return keys[sorted.last] as T;
  var lo = 0, hi = sorted.length - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) >> 1;
    if (sorted[mid] <= f) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final k0 = sorted[lo], k1 = sorted[hi];
  return lerp(keys[k0] as T, keys[k1] as T, (f - k0) / (k1 - k0));
}

extension ProjectTimeline on Project {
  CameraKey cameraAt(int f) => camera.isEmpty
      ? defaultCamera
      : interpolateKeys(camera, camera.keys.toList(), f, defaultCamera, CameraKey.lerp);

  /// Maps the canvas rect onto the camera rect (used for bg, border, guides).
  Affine cameraRectMatrix(int f) {
    final c = cameraAt(f);
    return Affine.translation(c.x, c.y) *
        Affine.rotation(c.rotation * math.pi / 180) *
        Affine.scaling(1 / c.zoom, 1 / c.zoom) *
        Affine.translation(-cx, -cy);
  }

  /// Stage → output pixels for an export of size [dw]×[dh].
  Affine exportMatrix(int f, double dw, double dh) {
    final c = cameraAt(f);
    return Affine.translation(dw / 2, dh / 2) *
        Affine.rotation(-c.rotation * math.pi / 180) *
        Affine.scaling(c.zoom * dw / width, c.zoom * dh / height) *
        Affine.translation(-c.x, -c.y);
  }

  LayerTransform layerTransformAt(DrawLayer l, int f) => l.transforms.isEmpty
      ? LayerTransform.identity
      : interpolateKeys(
          l.transforms,
          l.transforms.keys.toList(),
          f,
          LayerTransform.identity,
          LayerTransform.lerp,
        );

  /// T(c+xy)·R·S·T(-c): pivots on the canvas center.
  Affine layerMatrix(LayerTransform xf) {
    if (xf.isIdentity) return Affine.identity;
    return Affine.translation(cx + xf.x, cy + xf.y) *
        Affine.rotation(xf.rotation * math.pi / 180) *
        Affine.scaling(xf.scaleX, xf.scaleY) *
        Affine.translation(-cx, -cy);
  }

  Affine layerMatrixAt(DrawLayer l, int f) => layerMatrix(layerTransformAt(l, f));
}
