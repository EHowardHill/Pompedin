import '../geometry/bezier.dart';
import '../geometry/vec.dart';
import '../util/color.dart';

enum StrokeCap { butt, round, square }

enum StrokeJoin { miter, round, bevel }

/// Something drawn on a vector layer. Shapes are immutable value objects;
/// edits always produce new instances, which makes undo snapshots cheap
/// (structural sharing) and lets render caches key on identity.
sealed class Shape {
  const Shape({this.opacity = 1});

  final double opacity;

  Rect2 get bounds;
  Shape transform(Affine m);
  Shape withOpacity(double o);
}

/// Identifies one curve (edge) of a [PathShape]: subpath index + curve index.
class EdgeRef {
  const EdgeRef(this.subpath, this.curve);
  final int subpath;
  final int curve;

  @override
  bool operator ==(Object other) =>
      other is EdgeRef && other.subpath == subpath && other.curve == curve;
  @override
  int get hashCode => Object.hash(subpath, curve);
  @override
  String toString() => 'EdgeRef($subpath, $curve)';
}

/// A vector path (or compound path when [subpaths] has more than one entry)
/// with optional stroke and fill.
class PathShape extends Shape {
  const PathShape({
    required this.subpaths,
    this.strokeColor,
    this.fillColor,
    this.strokeWidth = 4,
    this.cap = StrokeCap.round,
    this.join = StrokeJoin.round,
    this.evenOdd = false,
    this.hiddenEdges = const {},
    super.opacity,
  });

  final List<BezierPath> subpaths;
  final Rgba? strokeColor;
  final Rgba? fillColor;
  final double strokeWidth;
  final StrokeCap cap;
  final StrokeJoin join;
  final bool evenOdd;

  /// Edges masked by the Hide Edge tool: not stroked, still filled.
  final Set<EdgeRef> hiddenEdges;

  bool get hasStroke => strokeColor != null && strokeColor!.a > 0 && strokeWidth > 0;
  bool get hasFill => fillColor != null && fillColor!.a > 0;
  bool get isClosed => subpaths.isNotEmpty && subpaths.every((p) => p.closed);
  int get segmentCount => subpaths.fold(0, (n, p) => n + p.segments.length);

  /// The stroke width at its widest point (per-point widths included).
  double get maxStrokeWidth {
    var k = 1.0;
    for (final p in subpaths) {
      for (final g in p.segments) {
        if (g.width > k) k = g.width;
      }
    }
    return strokeWidth * k;
  }

  @override
  Rect2 get bounds {
    if (subpaths.isEmpty) return const Rect2(0, 0, 0, 0);
    var r = subpaths.first.bounds;
    for (final p in subpaths.skip(1)) {
      r = r.union(p.bounds);
    }
    return hasStroke ? r.inflate(maxStrokeWidth / 2) : r;
  }

  @override
  PathShape transform(Affine m) => copyWith(
    subpaths: [for (final p in subpaths) p.transform(m)],
    strokeWidth: strokeWidth * m.scaleFactor,
  );

  @override
  PathShape withOpacity(double o) => copyWith(opacity: o);

  PathShape copyWith({
    List<BezierPath>? subpaths,
    Rgba? Function()? strokeColor,
    Rgba? Function()? fillColor,
    double? strokeWidth,
    StrokeCap? cap,
    StrokeJoin? join,
    bool? evenOdd,
    Set<EdgeRef>? hiddenEdges,
    double? opacity,
  }) => PathShape(
    subpaths: subpaths ?? this.subpaths,
    strokeColor: strokeColor != null ? strokeColor() : this.strokeColor,
    fillColor: fillColor != null ? fillColor() : this.fillColor,
    strokeWidth: strokeWidth ?? this.strokeWidth,
    cap: cap ?? this.cap,
    join: join ?? this.join,
    evenOdd: evenOdd ?? this.evenOdd,
    hiddenEdges: hiddenEdges ?? this.hiddenEdges,
    opacity: opacity ?? this.opacity,
  );
}

/// A textured (stamped) brush stroke: the stamp image is repeated along
/// the guide path. The guide is kept as vector data so the stroke can be
/// edited, transformed and tweened like any path.
class TextureStroke extends Shape {
  const TextureStroke({
    required this.guide,
    required this.texture,
    required this.color,
    required this.size,
    this.pressures = const [],
    this.spacing = 50,
    this.rotation = 0,
    this.angleJitter = 100,
    this.posJitter = 0,
    this.seed = 1,
    super.opacity,
  });

  final BezierPath guide;

  /// Brush texture id (file name of the stamp image).
  final String texture;
  final Rgba color;
  final double size;

  /// Pressure strokes: absolute stamp widths sampled evenly along the
  /// stroke (index-proportional, like Pompedin 1.x). Empty = constant [size].
  final List<double> pressures;

  /// Stamp spacing as a percentage of the stamp size.
  final double spacing;
  final double rotation;
  final double angleJitter;
  final double posJitter;
  final int seed;

  @override
  Rect2 get bounds => guide.bounds.inflate(size * (1 + posJitter / 100));

  @override
  TextureStroke transform(Affine m) =>
      copyWith(guide: guide.transform(m), size: size * m.scaleFactor);

  @override
  TextureStroke withOpacity(double o) => copyWith(opacity: o);

  TextureStroke copyWith({
    BezierPath? guide,
    String? texture,
    Rgba? color,
    double? size,
    List<double>? pressures,
    double? spacing,
    double? rotation,
    double? angleJitter,
    double? posJitter,
    int? seed,
    double? opacity,
  }) => TextureStroke(
    guide: guide ?? this.guide,
    texture: texture ?? this.texture,
    color: color ?? this.color,
    size: size ?? this.size,
    pressures: pressures ?? this.pressures,
    spacing: spacing ?? this.spacing,
    rotation: rotation ?? this.rotation,
    angleJitter: angleJitter ?? this.angleJitter,
    posJitter: posJitter ?? this.posJitter,
    seed: seed ?? this.seed,
    opacity: opacity ?? this.opacity,
  );
}

/// One sample of a pressure-sensitive stroke.
class PressurePoint {
  const PressurePoint(this.point, this.width, [this.angle = 0]);

  final Vec point;
  final double width;

  /// Direction of travel in degrees (bookkeeping for flips/rotations).
  final double angle;

  PressurePoint transform(Affine m) => PressurePoint(
    m.apply(point),
    width * m.scaleFactor,
    angle + m.applyVector(const Vec(1, 0)).angle * 180 / 3.141592653589793,
  );

  @override
  bool operator ==(Object other) =>
      other is PressurePoint &&
      other.point == point &&
      other.width == width &&
      other.angle == angle;
  @override
  int get hashCode => Object.hash(point, width, angle);
}

/// A variable-width (pen pressure) vector stroke: round-capped segments
/// between successive samples, each segment as wide as its end sample.
class PressureStroke extends Shape {
  const PressureStroke({required this.points, required this.color, super.opacity});

  final List<PressurePoint> points;
  final Rgba color;

  double get maxWidth => points.fold(0.0, (m, p) => p.width > m ? p.width : m);

  @override
  Rect2 get bounds => Rect2.fromPoints(points.map((p) => p.point)).inflate(maxWidth / 2);

  @override
  PressureStroke transform(Affine m) => PressureStroke(
    points: [for (final p in points) p.transform(m)],
    color: color,
    opacity: opacity,
  );

  @override
  PressureStroke withOpacity(double o) => PressureStroke(points: points, color: color, opacity: o);

  PressureStroke withColor(Rgba c) => PressureStroke(points: points, color: c, opacity: opacity);
}

/// A drawn image placed inside a vector layer (e.g. pasted bitmap).
class RasterShape extends Shape {
  const RasterShape({
    required this.imageId,
    required this.width,
    required this.height,
    this.matrix = Affine.identity,
    super.opacity,
  });

  /// Key into the project's image asset table.
  final String imageId;
  final double width;
  final double height;

  /// Maps image-local coordinates (centered on the image) to canvas space.
  final Affine matrix;

  List<Vec> get corners => [
    matrix.apply(Vec(-width / 2, -height / 2)),
    matrix.apply(Vec(width / 2, -height / 2)),
    matrix.apply(Vec(width / 2, height / 2)),
    matrix.apply(Vec(-width / 2, height / 2)),
  ];

  @override
  Rect2 get bounds => Rect2.fromPoints(corners);

  @override
  RasterShape transform(Affine m) => RasterShape(
    imageId: imageId,
    width: width,
    height: height,
    matrix: m * matrix,
    opacity: opacity,
  );

  @override
  RasterShape withOpacity(double o) =>
      RasterShape(imageId: imageId, width: width, height: height, matrix: matrix, opacity: o);
}
