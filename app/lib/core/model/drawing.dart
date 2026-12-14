import '../geometry/bezier.dart';
import '../geometry/vec.dart';
import 'shape.dart';

/// The content of one keyframe on one layer.
///
/// Vector layers use [shapes]; image layers use [imageMatrix] (placement
/// of the layer's image, centered at its local origin).
///
/// Drawings are immutable. Every edit creates a new instance, so object
/// identity doubles as a cheap version stamp for render caches.
class Drawing {
  Drawing(this.shapes, {this.imageMatrix});

  static final empty = Drawing(const []);

  final List<Shape> shapes;
  final Affine? imageMatrix;

  bool get isEmpty => shapes.isEmpty && imageMatrix == null;

  Drawing withShapes(List<Shape> s) => Drawing(List.unmodifiable(s), imageMatrix: imageMatrix);

  Drawing transform(Affine m) => Drawing([
    for (final s in shapes) s.transform(m),
  ], imageMatrix: imageMatrix == null ? null : m * imageMatrix!);

  Rect2? get bounds {
    if (shapes.isEmpty) return null;
    var r = shapes.first.bounds;
    for (final s in shapes.skip(1)) {
      r = r.union(s.bounds);
    }
    return r;
  }
}
