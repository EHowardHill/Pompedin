import 'dart:math' as math;
import 'dart:ui';

import '../core/geometry/bezier.dart';
import '../core/geometry/vec.dart';

/// Editor viewport: maps stage (document) coordinates to widget pixels.
///
///   screen = T(viewport/2) · R(rotation) · S(zoom) · T(-center)
class ViewTransform {
  const ViewTransform({
    this.zoom = 1,
    this.center = const Vec(320, 240),
    this.rotation = 0,
    this.viewport = const Size(800, 600),
  });

  static const minZoom = 0.05;
  static const maxZoom = 16.0;

  final double zoom;

  /// Stage point shown at the viewport center.
  final Vec center;

  /// Degrees.
  final double rotation;
  final Size viewport;

  Affine get matrix =>
      Affine.translation(viewport.width / 2, viewport.height / 2) *
      Affine.rotation(rotation * math.pi / 180) *
      Affine.scaling(zoom, zoom) *
      Affine.translation(-center.x, -center.y);

  Vec toStage(Offset screen) => matrix.inverted()!.apply(Vec(screen.dx, screen.dy));

  Offset toScreen(Vec stage) {
    final p = matrix.apply(stage);
    return Offset(p.x, p.y);
  }

  ViewTransform copyWith({double? zoom, Vec? center, double? rotation, Size? viewport}) =>
      ViewTransform(
        zoom: (zoom ?? this.zoom).clamp(minZoom, maxZoom),
        center: center ?? this.center,
        rotation: rotation ?? this.rotation,
        viewport: viewport ?? this.viewport,
      );

  /// Zooms by [factor] keeping the stage point under [anchor] fixed.
  ViewTransform zoomAt(Offset anchor, double factor) {
    final before = toStage(anchor);
    final z = (zoom * factor).clamp(minZoom, maxZoom);
    final next = copyWith(zoom: z);
    final after = next.toStage(anchor);
    return next.copyWith(center: center + (before - after));
  }

  /// Pans by a screen-space delta (correct under rotation).
  ViewTransform panBy(Offset delta) {
    final a = toStage(Offset.zero), b = toStage(delta);
    return copyWith(center: center - (b - a));
  }

  ViewTransform rotateBy(double degrees) => copyWith(rotation: rotation + degrees);

  /// Two-finger navigation: scales by [scale] and rotates by [degrees], then
  /// moves the stage point that was under [from] to [to] (screen space).
  ViewTransform pinch(Offset from, Offset to, double scale, double degrees) {
    final anchor = toStage(from);
    final next = copyWith(zoom: zoom * scale, rotation: rotation + degrees);
    final drift = next.toStage(to) - anchor;
    return next.copyWith(center: next.center - drift);
  }

  /// Fits a [w]×[h] canvas with a 40 px margin, unrotated.
  ViewTransform fit(int w, int h) {
    final z = math.min((viewport.width - 80) / w, (viewport.height - 80) / h);
    return ViewTransform(
      zoom: z.isFinite && z > 0 ? z.clamp(minZoom, maxZoom) : 1,
      center: Vec(w / 2, h / 2),
      viewport: viewport,
    );
  }

  ViewTransform reset(int w, int h) => ViewTransform(center: Vec(w / 2, h / 2), viewport: viewport);

  String describe(int w, int h) {
    final rot = rotation.abs() > 0.5 ? ' · ${rotation.round()}°' : '';
    return '${(zoom * 100).round()}%$rot · $w×$h';
  }
}
