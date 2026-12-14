import 'dart:collection';
import 'dart:typed_data';

import '../util/color.dart';
import 'layer.dart';

/// A camera keyframe. `zoom` 1 = 100%, rotation in degrees.
class CameraKey {
  const CameraKey({required this.x, required this.y, this.zoom = 1, this.rotation = 0});

  final double x, y, zoom, rotation;

  CameraKey copyWith({double? x, double? y, double? zoom, double? rotation}) => CameraKey(
    x: x ?? this.x,
    y: y ?? this.y,
    zoom: zoom ?? this.zoom,
    rotation: rotation ?? this.rotation,
  );

  static CameraKey lerp(CameraKey a, CameraKey b, double t) => CameraKey(
    x: a.x + (b.x - a.x) * t,
    y: a.y + (b.y - a.y) * t,
    zoom: a.zoom + (b.zoom - a.zoom) * t,
    rotation: a.rotation + (b.rotation - a.rotation) * t,
  );

  @override
  bool operator ==(Object other) =>
      other is CameraKey &&
      other.x == x &&
      other.y == y &&
      other.zoom == zoom &&
      other.rotation == rotation;
  @override
  int get hashCode => Object.hash(x, y, zoom, rotation);
}

/// One onion-skin rule. Absolute [value]s are 1-based frame numbers.
class OnionRule {
  const OnionRule({this.relative = true, this.value = -1, this.opacity = 20, this.above = false});

  final bool relative;
  final int value;

  /// 1..100
  final int opacity;

  /// Draw above the artwork instead of below it.
  final bool above;

  OnionRule copyWith({bool? relative, int? value, int? opacity, bool? above}) => OnionRule(
    relative: relative ?? this.relative,
    value: value ?? this.value,
    opacity: opacity ?? this.opacity,
    above: above ?? this.above,
  );

  /// The frame this rule shows when the playhead is at [frame].
  int targetFrame(int frame) => relative ? frame + value : value - 1;

  bool isFuture(int frame) => relative ? value > 0 : value - 1 > frame;

  @override
  bool operator ==(Object other) =>
      other is OnionRule &&
      other.relative == relative &&
      other.value == value &&
      other.opacity == opacity &&
      other.above == above;
  @override
  int get hashCode => Object.hash(relative, value, opacity, above);
}

/// Brush defaults for new strokes plus canvas-assist settings. Saved with
/// the project (like the original `cfg`).
class BrushSettings {
  const BrushSettings({
    this.autoStroke = true,
    this.autoFill = false,
    this.size = 4,
    this.spacing = 50,
    this.rotation = 0,
    this.angleJitter = 100,
    this.posJitter = 0,
    this.showGuide = true,
    this.liveTexture = true,
    this.smooth = 3,
    this.strokeColor = const Rgba(0, 0, 0),
    this.fillColor = const Rgba(0x4a / 255, 0x6f / 255, 1),
    this.texture,
    this.pressure = false,
    this.taperStart = false,
    this.taperEnd = false,
    this.onion = false,
    this.onionIsolate = false,
    this.grain = false,
    this.grainAmount = 10,
    this.symmetryH = false,
    this.symmetryV = false,
    this.symmetryHPos,
    this.symmetryVPos,
    this.showGrid = false,
    this.gridSize = 16,
    this.showSafeZone = false,
    this.showCenter = false,
    this.guideOpacity = 50,
  });

  final bool autoStroke;
  final bool autoFill;
  final double size;
  final double spacing;
  final double rotation;
  final double angleJitter;
  final double posJitter;
  final bool showGuide;

  /// Texture brushes stamp their texture while drawing (like Moho), not
  /// just once the stroke is finished.
  final bool liveTexture;

  /// 1..5 → smoothing tolerance (see [smoothTolerance]).
  final int smooth;
  final Rgba strokeColor;
  final Rgba fillColor;

  /// Texture file name, or null for a plain vector brush.
  final String? texture;
  final bool pressure;

  /// Moho's Freehand Taper Start / Taper End: the stroke narrows to a
  /// point over its first / last stretch.
  final bool taperStart;
  final bool taperEnd;
  final bool onion;
  final bool onionIsolate;
  final bool grain;
  final double grainAmount;
  final bool symmetryH;
  final bool symmetryV;

  /// Null = canvas center.
  final double? symmetryHPos;
  final double? symmetryVPos;
  final bool showGrid;
  final int gridSize;
  final bool showSafeZone;
  final bool showCenter;
  final double guideOpacity;

  static const smoothTable = [0.0, 0.5, 2.0, 5.0, 10.0, 22.0];

  double get smoothTolerance => smoothTable[smooth.clamp(1, 5)];

  BrushSettings copyWith({
    bool? autoStroke,
    bool? autoFill,
    double? size,
    double? spacing,
    double? rotation,
    double? angleJitter,
    double? posJitter,
    bool? showGuide,
    bool? liveTexture,
    int? smooth,
    Rgba? strokeColor,
    Rgba? fillColor,
    String? Function()? texture,
    bool? pressure,
    bool? taperStart,
    bool? taperEnd,
    bool? onion,
    bool? onionIsolate,
    bool? grain,
    double? grainAmount,
    bool? symmetryH,
    bool? symmetryV,
    double? Function()? symmetryHPos,
    double? Function()? symmetryVPos,
    bool? showGrid,
    int? gridSize,
    bool? showSafeZone,
    bool? showCenter,
    double? guideOpacity,
  }) => BrushSettings(
    autoStroke: autoStroke ?? this.autoStroke,
    autoFill: autoFill ?? this.autoFill,
    size: size ?? this.size,
    spacing: spacing ?? this.spacing,
    rotation: rotation ?? this.rotation,
    angleJitter: angleJitter ?? this.angleJitter,
    posJitter: posJitter ?? this.posJitter,
    showGuide: showGuide ?? this.showGuide,
    liveTexture: liveTexture ?? this.liveTexture,
    smooth: smooth ?? this.smooth,
    strokeColor: strokeColor ?? this.strokeColor,
    fillColor: fillColor ?? this.fillColor,
    texture: texture != null ? texture() : this.texture,
    pressure: pressure ?? this.pressure,
    taperStart: taperStart ?? this.taperStart,
    taperEnd: taperEnd ?? this.taperEnd,
    onion: onion ?? this.onion,
    onionIsolate: onionIsolate ?? this.onionIsolate,
    grain: grain ?? this.grain,
    grainAmount: grainAmount ?? this.grainAmount,
    symmetryH: symmetryH ?? this.symmetryH,
    symmetryV: symmetryV ?? this.symmetryV,
    symmetryHPos: symmetryHPos != null ? symmetryHPos() : this.symmetryHPos,
    symmetryVPos: symmetryVPos != null ? symmetryVPos() : this.symmetryVPos,
    showGrid: showGrid ?? this.showGrid,
    gridSize: gridSize ?? this.gridSize,
    showSafeZone: showSafeZone ?? this.showSafeZone,
    showCenter: showCenter ?? this.showCenter,
    guideOpacity: guideOpacity ?? this.guideOpacity,
  );
}

/// An embedded binary asset (image or audio), stored base64 in the file.
class Asset {
  const Asset({required this.id, required this.bytes, this.name = '', this.mime = ''});

  final String id;
  final Uint8List bytes;
  final String name;
  final String mime;
}

/// The whole document. Immutable; edits produce new instances that share
/// unchanged layers/frames with the previous version (cheap undo).
class Project {
  Project({
    this.width = 640,
    this.height = 480,
    this.fps = 12,
    this.length = 24,
    List<LayerNode>? layers,
    this.nextId = 1,
    this.brush = const BrushSettings(),
    this.onions = const [
      OnionRule(relative: true, value: -1, opacity: 16),
      OnionRule(relative: true, value: 1, opacity: 10),
    ],
    SplayTreeMap<int, CameraKey>? camera,
    this.audio,
    this.audioVolume = 0.8,
    this.assets = const {},
  }) : layers = List.unmodifiable(layers ?? const []),
       camera = camera ?? SplayTreeMap();

  /// A fresh project with a single empty vector layer.
  factory Project.blank({int width = 640, int height = 480}) => Project(
    width: width,
    height: height,
    layers: [DrawLayer(id: 1, name: 'Layer 1')],
    nextId: 2,
  );

  final int width;
  final int height;
  final int fps;

  /// Number of frames (frames are 0-based internally, 1-based in the UI).
  final int length;
  final List<LayerNode> layers;
  final int nextId;
  final BrushSettings brush;
  final List<OnionRule> onions;
  final SplayTreeMap<int, CameraKey> camera;

  /// Embedded soundtrack, if any.
  final Asset? audio;
  final double audioVolume;

  /// Embedded images keyed by asset id.
  final Map<String, Asset> assets;

  double get cx => width / 2;
  double get cy => height / 2;

  CameraKey get defaultCamera => CameraKey(x: cx, y: cy);

  LayerNode? byId(int? id) {
    if (id == null) return null;
    for (final l in layers) {
      if (l.id == id) return l;
    }
    return null;
  }

  DrawLayer? drawLayer(int? id) {
    final l = byId(id);
    return l is DrawLayer ? l : null;
  }

  Project copyWith({
    int? width,
    int? height,
    int? fps,
    int? length,
    List<LayerNode>? layers,
    int? nextId,
    BrushSettings? brush,
    List<OnionRule>? onions,
    SplayTreeMap<int, CameraKey>? camera,
    Asset? Function()? audio,
    double? audioVolume,
    Map<String, Asset>? assets,
  }) => Project(
    width: width ?? this.width,
    height: height ?? this.height,
    fps: fps ?? this.fps,
    length: length ?? this.length,
    layers: layers ?? this.layers,
    nextId: nextId ?? this.nextId,
    brush: brush ?? this.brush,
    onions: onions ?? this.onions,
    camera: camera ?? this.camera,
    audio: audio != null ? audio() : this.audio,
    audioVolume: audioVolume ?? this.audioVolume,
    assets: assets ?? this.assets,
  );

  /// Replaces one node (matched by id).
  Project replaceLayer(LayerNode node) =>
      copyWith(layers: [for (final l in layers) l.id == node.id ? node : l]);

  Project updateLayer(int id, LayerNode Function(LayerNode) f) =>
      copyWith(layers: [for (final l in layers) l.id == id ? f(l) : l]);
}
