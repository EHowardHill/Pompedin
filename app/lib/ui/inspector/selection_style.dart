/// Selection-aware styling for the Brush page: when the select tool has
/// items selected the page shows and edits their common style instead of
/// the brush defaults.
library;

import '../../core/util/color.dart';

/// The common style of the current canvas selection. Null fields mean the
/// selected items disagree ("mixed").
class SelectionStyle {
  const SelectionStyle({
    this.count = 1,
    this.strokeColor,
    this.fillColor,
    this.width,
    this.autoStroke,
    this.autoFill,
    this.texture,
    this.textureMixed = false,
  });

  /// Number of selected items (for the "Editing N items" banner).
  final int count;
  final Rgba? strokeColor;
  final Rgba? fillColor;

  /// Stroke width, or null when mixed.
  final double? width;

  /// Whether the items are stroked / filled (null = mixed).
  final bool? autoStroke;
  final bool? autoFill;

  /// Common texture brush file name (null = plain vector) unless
  /// [textureMixed].
  final String? texture;
  final bool textureMixed;
}

/// A style edit to apply to every selected item. Only non-null fields (and
/// the texture when [setTexture]) change.
class SelectionStyleChange {
  const SelectionStyleChange({
    this.stroke,
    this.fill,
    this.strokeColor,
    this.fillColor,
    this.width,
    this.setTexture = false,
    this.texture,
  });

  /// Enable/disable the stroke. When enabling, [strokeColor] carries the
  /// colour shown in the inspector.
  final bool? stroke;

  /// Enable/disable the fill. When enabling, [fillColor] carries the colour
  /// shown in the inspector (enabling fill also sends `stroke: true`).
  final bool? fill;
  final Rgba? strokeColor;
  final Rgba? fillColor;
  final double? width;

  /// Whether [texture] should be applied (null texture = plain vector).
  final bool setTexture;
  final String? texture;

  @override
  String toString() =>
      'SelectionStyleChange(stroke: $stroke, fill: $fill, strokeColor: $strokeColor, '
      'fillColor: $fillColor, width: $width, texture: ${setTexture ? texture : '—'})';
}

/// Returns the selection's common style, or null when nothing is selected
/// (the Brush page then edits the brush defaults).
typedef SelectionStyleGetter = SelectionStyle? Function();

/// Applies a style change to the current selection (one undo step).
typedef SelectionStyleApplier = void Function(SelectionStyleChange change);
