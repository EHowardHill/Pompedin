import 'dart:collection';

import '../geometry/bezier.dart';
import 'drawing.dart';

/// Blend modes supported for layer compositing (Paper.js names).
enum BlendMode {
  normal('normal', 'Normal'),
  multiply('multiply', 'Multiply'),
  screen('screen', 'Screen'),
  overlay('overlay', 'Overlay'),
  darken('darken', 'Darken'),
  lighten('lighten', 'Lighten'),
  colorDodge('color-dodge', 'Color Dodge'),
  colorBurn('color-burn', 'Color Burn'),
  hardLight('hard-light', 'Hard Light'),
  softLight('soft-light', 'Soft Light'),
  difference('difference', 'Difference'),
  exclusion('exclusion', 'Exclusion'),
  hue('hue', 'Hue'),
  saturation('saturation', 'Saturation'),
  color('color', 'Color'),
  luminosity('luminosity', 'Luminosity'),
  add('add', 'Add');

  const BlendMode(this.id, this.label);
  final String id;
  final String label;

  static BlendMode fromId(String? id) =>
      values.firstWhere((b) => b.id == id, orElse: () => BlendMode.normal);
}

enum LoopMode { relative, absolute }

class LoopConfig {
  const LoopConfig({this.active = true, this.mode = LoopMode.relative, this.value = 4});

  final bool active;
  final LoopMode mode;

  /// relative: span length counted back from the key;
  /// absolute: first frame of the span.
  final int value;

  LoopConfig copyWith({bool? active, LoopMode? mode, int? value}) => LoopConfig(
    active: active ?? this.active,
    mode: mode ?? this.mode,
    value: value ?? this.value,
  );

  @override
  bool operator ==(Object other) =>
      other is LoopConfig && other.active == active && other.mode == mode && other.value == value;
  @override
  int get hashCode => Object.hash(active, mode, value);
}

/// A keyframed per-layer transform (separate from the camera).
class LayerTransform {
  const LayerTransform({
    this.x = 0,
    this.y = 0,
    this.scaleX = 1,
    this.scaleY = 1,
    this.rotation = 0,
  });

  static const identity = LayerTransform();

  final double x, y, scaleX, scaleY;

  /// Degrees.
  final double rotation;

  bool get isIdentity => x == 0 && y == 0 && scaleX == 1 && scaleY == 1 && rotation == 0;

  LayerTransform copyWith({
    double? x,
    double? y,
    double? scaleX,
    double? scaleY,
    double? rotation,
  }) => LayerTransform(
    x: x ?? this.x,
    y: y ?? this.y,
    scaleX: scaleX ?? this.scaleX,
    scaleY: scaleY ?? this.scaleY,
    rotation: rotation ?? this.rotation,
  );

  static LayerTransform lerp(LayerTransform a, LayerTransform b, double t) => LayerTransform(
    x: a.x + (b.x - a.x) * t,
    y: a.y + (b.y - a.y) * t,
    scaleX: a.scaleX + (b.scaleX - a.scaleX) * t,
    scaleY: a.scaleY + (b.scaleY - a.scaleY) * t,
    rotation: a.rotation + (b.rotation - a.rotation) * t,
  );

  @override
  bool operator ==(Object other) =>
      other is LayerTransform &&
      other.x == x &&
      other.y == y &&
      other.scaleX == scaleX &&
      other.scaleY == scaleY &&
      other.rotation == rotation;
  @override
  int get hashCode => Object.hash(x, y, scaleX, scaleY, rotation);
}

class WobbleConfig {
  const WobbleConfig({
    this.enabled = false,
    this.offset = 3,
    this.scale = 1,
    this.stroke = true,
    this.fill = true,
    this.perFrame = true,
  });

  final bool enabled;
  final double offset;
  final double scale;
  final bool stroke;
  final bool fill;
  final bool perFrame;

  WobbleConfig copyWith({
    bool? enabled,
    double? offset,
    double? scale,
    bool? stroke,
    bool? fill,
    bool? perFrame,
  }) => WobbleConfig(
    enabled: enabled ?? this.enabled,
    offset: offset ?? this.offset,
    scale: scale ?? this.scale,
    stroke: stroke ?? this.stroke,
    fill: fill ?? this.fill,
    perFrame: perFrame ?? this.perFrame,
  );

  @override
  bool operator ==(Object other) =>
      other is WobbleConfig &&
      other.enabled == enabled &&
      other.offset == offset &&
      other.scale == scale &&
      other.stroke == stroke &&
      other.fill == fill &&
      other.perFrame == perFrame;
  @override
  int get hashCode => Object.hash(enabled, offset, scale, stroke, fill, perFrame);
}

enum LayerKind { vector, image, folder }

enum FolderKind { group, switcher }

/// A node in the layer tree. The tree is stored flat (parentId links +
/// per-sibling z order), like the original format.
sealed class LayerNode {
  const LayerNode({
    required this.id,
    required this.name,
    this.parentId,
    this.visible = true,
    this.opacity = 1,
    this.z = 0,
    this.colorTag = 'none',
    this.locked = false,
  });

  final int id;
  final int? parentId;
  final String name;
  final bool visible;
  final double opacity;
  final int z;
  final String colorTag;
  final bool locked;

  LayerKind get kind;
  bool get isFolder => kind == LayerKind.folder;

  LayerNode withBase({
    int? Function()? parentId,
    String? name,
    bool? visible,
    double? opacity,
    int? z,
    String? colorTag,
    bool? locked,
  });
}

class FolderNode extends LayerNode {
  const FolderNode({
    required super.id,
    required super.name,
    super.parentId,
    super.visible,
    super.opacity,
    super.z,
    super.colorTag,
    super.locked,
    this.folderKind = FolderKind.group,
    this.switchKeys = const {},
    this.expanded = true,
  });

  final FolderKind folderKind;

  /// Switch folders: frame → id of the child shown from that frame on.
  final Map<int, int> switchKeys;

  /// UI-only (persisted for convenience).
  final bool expanded;

  bool get isSwitch => folderKind == FolderKind.switcher;

  @override
  LayerKind get kind => LayerKind.folder;

  @override
  FolderNode withBase({
    int? Function()? parentId,
    String? name,
    bool? visible,
    double? opacity,
    int? z,
    String? colorTag,
    bool? locked,
  }) => copyWith(
    parentId: parentId,
    name: name,
    visible: visible,
    opacity: opacity,
    z: z,
    colorTag: colorTag,
    locked: locked,
  );

  FolderNode copyWith({
    int? Function()? parentId,
    String? name,
    bool? visible,
    double? opacity,
    int? z,
    String? colorTag,
    bool? locked,
    FolderKind? folderKind,
    Map<int, int>? switchKeys,
    bool? expanded,
  }) => FolderNode(
    id: id,
    parentId: parentId != null ? parentId() : this.parentId,
    name: name ?? this.name,
    visible: visible ?? this.visible,
    opacity: opacity ?? this.opacity,
    z: z ?? this.z,
    colorTag: colorTag ?? this.colorTag,
    locked: locked ?? this.locked,
    folderKind: folderKind ?? this.folderKind,
    switchKeys: switchKeys ?? this.switchKeys,
    expanded: expanded ?? this.expanded,
  );
}

/// A drawable layer: vector drawings or a single placed image, keyframed.
class DrawLayer extends LayerNode {
  DrawLayer({
    required super.id,
    required super.name,
    this.layerKind = LayerKind.vector,
    super.parentId,
    super.visible,
    super.opacity,
    super.z,
    super.colorTag,
    super.locked,
    SplayTreeMap<int, Drawing>? frames,
    this.tweens = const {},
    this.loops = const {},
    SplayTreeMap<int, LayerTransform>? transforms,
    this.imageId,
    this.blendMode = BlendMode.normal,
    this.reference = false,
    this.wobble = const WobbleConfig(),
  }) : frames = frames ?? SplayTreeMap(),
       transforms = transforms ?? SplayTreeMap();

  final LayerKind layerKind;

  /// Keyframes. NEVER mutate: replace the whole map (copy-on-write).
  final SplayTreeMap<int, Drawing> frames;
  final Set<int> tweens;
  final Map<int, LoopConfig> loops;
  final SplayTreeMap<int, LayerTransform> transforms;

  /// Image layers: key into the project's image assets.
  final String? imageId;
  final BlendMode blendMode;
  final bool reference;
  final WobbleConfig wobble;

  bool get isImage => layerKind == LayerKind.image;

  @override
  LayerKind get kind => layerKind;

  @override
  DrawLayer withBase({
    int? Function()? parentId,
    String? name,
    bool? visible,
    double? opacity,
    int? z,
    String? colorTag,
    bool? locked,
  }) => copyWith(
    parentId: parentId,
    name: name,
    visible: visible,
    opacity: opacity,
    z: z,
    colorTag: colorTag,
    locked: locked,
  );

  DrawLayer copyWith({
    int? id,
    int? Function()? parentId,
    String? name,
    bool? visible,
    double? opacity,
    int? z,
    String? colorTag,
    bool? locked,
    SplayTreeMap<int, Drawing>? frames,
    Set<int>? tweens,
    Map<int, LoopConfig>? loops,
    SplayTreeMap<int, LayerTransform>? transforms,
    String? Function()? imageId,
    BlendMode? blendMode,
    bool? reference,
    WobbleConfig? wobble,
  }) => DrawLayer(
    id: id ?? this.id,
    name: name ?? this.name,
    layerKind: layerKind,
    parentId: parentId != null ? parentId() : this.parentId,
    visible: visible ?? this.visible,
    opacity: opacity ?? this.opacity,
    z: z ?? this.z,
    colorTag: colorTag ?? this.colorTag,
    locked: locked ?? this.locked,
    frames: frames ?? this.frames,
    tweens: tweens ?? this.tweens,
    loops: loops ?? this.loops,
    transforms: transforms ?? this.transforms,
    imageId: imageId != null ? imageId() : this.imageId,
    blendMode: blendMode ?? this.blendMode,
    reference: reference ?? this.reference,
    wobble: wobble ?? this.wobble,
  );

  /// Copy-on-write helper for frame edits.
  DrawLayer withFrame(int frame, Drawing? drawing) {
    final f = SplayTreeMap<int, Drawing>.of(frames);
    if (drawing == null) {
      f.remove(frame);
    } else {
      f[frame] = drawing;
    }
    return copyWith(frames: f);
  }

  /// The image placement matrix at a frame (image layers).
  Affine imageMatrixAt(int frame) {
    final key = frames.lastKeyBefore(frame + 1);
    return key == null ? Affine.identity : (frames[key]!.imageMatrix ?? Affine.identity);
  }
}
