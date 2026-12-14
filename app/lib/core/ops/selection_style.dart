import 'dart:math' as math;

import '../geometry/bezier.dart';
import '../model/drawing.dart';
import '../model/shape.dart';
import '../util/color.dart';
import 'shape_ops.dart';

/// Live ribbon state for a selection (original `VF.selStyle`). Read from
/// the FIRST selected shape, seeded with the brush defaults.
class SelectionStyle {
  const SelectionStyle({
    required this.width,
    required this.strokeColor,
    required this.stroke,
    required this.fillColor,
    required this.fill,
    this.texture,
  });

  final double width;
  final Rgba strokeColor;

  /// Stroke toggle (shape has a stroke colour).
  final bool stroke;
  final Rgba fillColor;

  /// Fill toggle (shape has a fill colour).
  final bool fill;

  /// Texture of a texture stroke, else null.
  final String? texture;
}

/// Reads the ribbon state for [selection]; null when nothing is selected.
/// Defaults for missing properties come from the brush settings.
SelectionStyle? readSelectionStyle(
  Drawing d,
  Set<int> selection, {
  required double defaultWidth,
  required Rgba defaultStroke,
  required Rgba defaultFill,
  required bool defaultStrokeOn,
  required bool defaultFillOn,
}) {
  final idx = validSelection(d, selection);
  if (idx.isEmpty) return null;
  final s = d.shapes[idx.first];
  switch (s) {
    case TextureStroke():
      return SelectionStyle(
        width: s.size.roundToDouble(),
        strokeColor: s.color,
        stroke: true,
        fillColor: defaultFill,
        fill: defaultFillOn,
        texture: s.texture,
      );
    case PressureStroke():
      return SelectionStyle(
        width: s.maxWidth.roundToDouble(),
        strokeColor: s.color,
        stroke: true,
        fillColor: defaultFill,
        fill: false,
      );
    case PathShape():
      return SelectionStyle(
        width: s.strokeWidth > 0 ? s.strokeWidth.roundToDouble() : defaultWidth,
        strokeColor: s.strokeColor ?? defaultStroke,
        stroke: s.strokeColor != null,
        fillColor: s.fillColor ?? defaultFill,
        fill: s.fillColor != null,
      );
    case RasterShape():
      return SelectionStyle(
        width: defaultWidth,
        strokeColor: defaultStroke,
        stroke: defaultStrokeOn,
        fillColor: defaultFill,
        fill: defaultFillOn,
      );
  }
}

/// A ribbon property applied to the selection.
sealed class StyleChange {
  const StyleChange();
}

class SetWidth extends StyleChange {
  const SetWidth(this.width);
  final double width;
}

class SetStrokeColor extends StyleChange {
  const SetStrokeColor(this.color);
  final Rgba color;
}

class SetFillColor extends StyleChange {
  const SetFillColor(this.color);
  final Rgba color;
}

/// Turns the stroke on (using [color] when the shape had none) or off.
class EnableStroke extends StyleChange {
  const EnableStroke(this.enabled, this.color);
  final bool enabled;
  final Rgba color;
}

/// Turns the fill on (using [color] when the shape had none) or off.
class EnableFill extends StyleChange {
  const EnableFill(this.enabled, this.color);
  final bool enabled;
  final Rgba color;
}

/// Moho's Reset Line Width: every point back to the shape's base width.
class ResetWidths extends StyleChange {
  const ResetWidths();
}

/// Moho's Random Line Width: each point gets a random width between
/// [min] and [max] times the base width (seeded, so it can be repeated).
class RandomWidths extends StyleChange {
  const RandomWidths(this.seed, {this.min = 0.5, this.max = 1.5});
  final int seed;
  final double min, max;
}

/// Changes the stamp texture of texture strokes (null: no-op, like the
/// original's "N/A", which kept the old raster).
class SetTexture extends StyleChange {
  const SetTexture(this.texture);
  final String? texture;
}

/// Applies [change] to the selected shapes (original
/// `applyPropertyToSelection`). Returns [d] unchanged (identical) when
/// nothing changes.
Drawing applySelectionStyle(Drawing d, Set<int> selection, StyleChange change) {
  final idx = validSelection(d, selection);
  if (idx.isEmpty) return d;
  final shapes = List<Shape>.of(d.shapes);
  var changed = false;
  for (final i in idx) {
    final next = applyStyleToShape(shapes[i], change);
    if (!identical(next, shapes[i])) {
      shapes[i] = next;
      changed = true;
    }
  }
  return changed ? d.withShapes(shapes) : d;
}

Shape applyStyleToShape(Shape s, StyleChange c) {
  switch (s) {
    case PathShape():
      switch (c) {
        case SetWidth(:final width):
          return s.strokeWidth == width ? s : s.copyWith(strokeWidth: width);
        case SetStrokeColor(:final color):
          return s.strokeColor == null || s.strokeColor == color
              ? s
              : s.copyWith(strokeColor: () => color);
        case SetFillColor(:final color):
          return s.fillColor == null || s.fillColor == color
              ? s
              : s.copyWith(fillColor: () => color);
        case EnableStroke(:final enabled, :final color):
          if (enabled) return s.strokeColor != null ? s : s.copyWith(strokeColor: () => color);
          return s.strokeColor == null ? s : s.copyWith(strokeColor: () => null);
        case EnableFill(:final enabled, :final color):
          if (enabled) return s.fillColor != null ? s : s.copyWith(fillColor: () => color);
          return s.fillColor == null ? s : s.copyWith(fillColor: () => null);
        case SetTexture():
          return s;
        case RandomWidths(:final seed, :final min, :final max):
          if (!s.hasStroke) return s;
          final rnd = math.Random(seed);
          return s.copyWith(
            subpaths: [
              for (final p in s.subpaths)
                BezierPath([
                  for (final g in p.segments)
                    g.copyWith(width: min + rnd.nextDouble() * (max - min)),
                ], closed: p.closed),
            ],
          );
        case ResetWidths():
          if (!s.subpaths.any((p) => p.segments.any((g) => g.width != 1))) return s;
          return s.copyWith(
            subpaths: [
              for (final p in s.subpaths)
                BezierPath([for (final g in p.segments) g.copyWith(width: 1)], closed: p.closed),
            ],
          );
      }
    case PressureStroke():
      switch (c) {
        case SetWidth(:final width):
          final old = s.maxWidth;
          if (old <= 0 || old == width) return s;
          final k = width / old;
          return PressureStroke(
            points: [for (final p in s.points) PressurePoint(p.point, p.width * k, p.angle)],
            color: s.color,
            opacity: s.opacity,
          );
        case SetStrokeColor(:final color):
          return s.color == color ? s : s.withColor(color);
        default:
          return s;
      }
    case TextureStroke():
      switch (c) {
        case SetWidth(:final width):
          final old = s.size > 0 ? s.size : 4.0;
          if (old == width) return s;
          final k = width / old;
          return s.copyWith(size: width, pressures: [for (final w in s.pressures) w * k]);
        case SetStrokeColor(:final color):
          return s.color == color ? s : s.copyWith(color: color);
        case SetTexture(:final texture):
          return texture == null || texture == s.texture ? s : s.copyWith(texture: texture);
        default:
          return s;
      }
    case RasterShape():
      return s;
  }
}
