import 'dart:collection';
import 'dart:convert';

import '../geometry/bezier.dart';
import '../geometry/vec.dart';
import '../model/drawing.dart';
import '../model/layer.dart';
import '../model/project.dart';
import '../model/shape.dart';
import '../util/color.dart';
import 'v1_import.dart';

/// Pompedin 2 project format (`formatVersion: 2`).
///
/// Plain JSON, no double-encoding: shapes are structured objects. Version 1
/// files (Pompedin 1.x, Paper.js JSON inside) are converted on load by
/// [importV1].
class ProjectFormat {
  static const version = 2;

  static String encode(Project p, {bool pretty = false}) {
    final json = toJson(p);
    return pretty ? const JsonEncoder.withIndent('  ').convert(json) : jsonEncode(json);
  }

  /// Parses a project file of any supported version.
  static Project decode(String text) {
    final Object? raw;
    try {
      raw = jsonDecode(text);
    } on FormatException catch (e) {
      throw ProjectFormatException('The file is not valid JSON (${e.message}).');
    }
    var root = raw;
    if (root is Map && root['state'] is Map) root = root['state'];
    if (root is! Map<String, dynamic>) {
      throw const ProjectFormatException('The file does not contain a project object.');
    }
    final v = (root['formatVersion'] as num?)?.toInt() ?? 1;
    if (v > version) {
      throw ProjectFormatException(
        'This project was saved by a newer version of Pompedin (format v$v). Please update the app first.',
      );
    }
    if (root['layers'] is! List) {
      throw const ProjectFormatException(
        'The file is missing its layers array — it may be corrupt.',
      );
    }
    return v <= 1 ? importV1(root) : fromJson(root);
  }

  // ───────────────────────────── encode ─────────────────────────────

  static Map<String, dynamic> toJson(Project p) => {
    'formatVersion': version,
    'app': 'Pompedin',
    'canvas': {'w': p.width, 'h': p.height},
    'timeline': {'fps': p.fps, 'length': p.length},
    'nextId': p.nextId,
    'layers': [for (final l in p.layers) _layerToJson(l)],
    'brush': _brushToJson(p.brush),
    'onions': [
      for (final o in p.onions)
        {'relative': o.relative, 'value': o.value, 'opacity': o.opacity, 'above': o.above},
    ],
    'camera': {
      for (final e in p.camera.entries)
        '${e.key}': {
          'x': e.value.x,
          'y': e.value.y,
          'zoom': e.value.zoom,
          'rotation': e.value.rotation,
        },
    },
    if (p.audio != null) 'audio': _assetToJson(p.audio!),
    'audioVolume': p.audioVolume,
    'assets': {for (final a in p.assets.values) a.id: _assetToJson(a)},
  };

  static Map<String, dynamic> _assetToJson(Asset a) => {
    'id': a.id,
    'name': a.name,
    'mime': a.mime,
    'data': base64Encode(a.bytes),
  };

  static Map<String, dynamic> _layerToJson(LayerNode l) {
    final base = <String, dynamic>{
      'id': l.id,
      'parentId': l.parentId,
      'name': l.name,
      'visible': l.visible,
      'opacity': l.opacity,
      'z': l.z,
      'colorTag': l.colorTag,
      'locked': l.locked,
    };
    switch (l) {
      case FolderNode():
        return {
          ...base,
          'type': 'folder',
          'kind': l.isSwitch ? 'switch' : 'group',
          'expanded': l.expanded,
          if (l.switchKeys.isNotEmpty)
            'switchKeys': {for (final e in l.switchKeys.entries) '${e.key}': e.value},
        };
      case DrawLayer():
        return {
          ...base,
          'type': l.isImage ? 'image' : 'vector',
          'blendMode': l.blendMode.id,
          'reference': l.reference,
          if (l.imageId != null) 'imageId': l.imageId,
          'wobble': {
            'enabled': l.wobble.enabled,
            'offset': l.wobble.offset,
            'scale': l.wobble.scale,
            'stroke': l.wobble.stroke,
            'fill': l.wobble.fill,
            'perFrame': l.wobble.perFrame,
          },
          'frames': {for (final e in l.frames.entries) '${e.key}': drawingToJson(e.value)},
          if (l.tweens.isNotEmpty) 'tweens': (l.tweens.toList()..sort()),
          if (l.loops.isNotEmpty)
            'loops': {
              for (final e in l.loops.entries)
                '${e.key}': {
                  'active': e.value.active,
                  'mode': e.value.mode.name,
                  'value': e.value.value,
                },
            },
          if (l.transforms.isNotEmpty)
            'transforms': {
              for (final e in l.transforms.entries)
                '${e.key}': {
                  'x': e.value.x,
                  'y': e.value.y,
                  'scaleX': e.value.scaleX,
                  'scaleY': e.value.scaleY,
                  'rotation': e.value.rotation,
                },
            },
        };
    }
  }

  static Map<String, dynamic> _brushToJson(BrushSettings b) => {
    'autoStroke': b.autoStroke,
    'autoFill': b.autoFill,
    'size': b.size,
    'spacing': b.spacing,
    'rotation': b.rotation,
    'angleJitter': b.angleJitter,
    'posJitter': b.posJitter,
    'showGuide': b.showGuide,
    'liveTexture': b.liveTexture,
    'smooth': b.smooth,
    'strokeColor': b.strokeColor.toHex(withAlpha: b.strokeColor.a != 1),
    'fillColor': b.fillColor.toHex(withAlpha: b.fillColor.a != 1),
    'texture': b.texture,
    'pressure': b.pressure,
    'taperStart': b.taperStart,
    'taperEnd': b.taperEnd,
    'onion': b.onion,
    'onionIsolate': b.onionIsolate,
    'grain': b.grain,
    'grainAmount': b.grainAmount,
    'symmetryH': b.symmetryH,
    'symmetryV': b.symmetryV,
    'symmetryHPos': b.symmetryHPos,
    'symmetryVPos': b.symmetryVPos,
    'showGrid': b.showGrid,
    'gridSize': b.gridSize,
    'showSafeZone': b.showSafeZone,
    'showCenter': b.showCenter,
    'guideOpacity': b.guideOpacity,
  };

  static double _r(double v) => (v * 100000).roundToDouble() / 100000;

  static List<double> _vec(Vec v) => [_r(v.x), _r(v.y)];

  /// `[x, y]` for a plain point, `[[p], [in], [out]]` with handles, plus a
  /// fourth element for a per-point width other than 1.
  static Object _segment(Segment s) => s.width != 1
      ? [_vec(s.point), _vec(s.handleIn), _vec(s.handleOut), _r(s.width)]
      : s.hasHandles
      ? [_vec(s.point), _vec(s.handleIn), _vec(s.handleOut)]
      : _vec(s.point);

  static Map<String, dynamic> _path(BezierPath p) => {
    'segments': [for (final s in p.segments) _segment(s)],
    if (p.closed) 'closed': true,
  };

  static Map<String, dynamic> drawingToJson(Drawing d) => {
    if (d.imageMatrix != null) 'imageMatrix': d.imageMatrix!.toList().map(_r).toList(),
    'shapes': [for (final s in d.shapes) shapeToJson(s)],
  };

  static Map<String, dynamic> shapeToJson(Shape s) {
    final op = s.opacity == 1 ? null : s.opacity;
    switch (s) {
      case PathShape():
        return {
          'type': 'path',
          'paths': [for (final p in s.subpaths) _path(p)],
          if (s.strokeColor != null) 'stroke': s.strokeColor!.toJson(),
          if (s.fillColor != null) 'fill': s.fillColor!.toJson(),
          'width': _r(s.strokeWidth),
          if (s.cap != StrokeCap.round) 'cap': s.cap.name,
          if (s.join != StrokeJoin.round) 'join': s.join.name,
          if (s.evenOdd) 'evenOdd': true,
          if (s.hiddenEdges.isNotEmpty)
            'hidden': [
              for (final e in s.hiddenEdges) [e.subpath, e.curve],
            ],
          'opacity': ?op,
        };
      case PressureStroke():
        return {
          'type': 'pressure',
          'color': s.color.toJson(),
          'points': [
            for (final p in s.points) [_r(p.point.x), _r(p.point.y), _r(p.width), _r(p.angle)],
          ],
          'opacity': ?op,
        };
      case TextureStroke():
        return {
          'type': 'texture',
          'guide': _path(s.guide),
          'texture': s.texture,
          'color': s.color.toJson(),
          'size': _r(s.size),
          if (s.pressures.isNotEmpty) 'pressures': s.pressures.map(_r).toList(),
          'spacing': s.spacing,
          'rotation': s.rotation,
          'angleJitter': s.angleJitter,
          'posJitter': s.posJitter,
          'seed': s.seed,
          'opacity': ?op,
        };
      case RasterShape():
        return {
          'type': 'raster',
          'imageId': s.imageId,
          'width': s.width,
          'height': s.height,
          'matrix': s.matrix.toList().map(_r).toList(),
          'opacity': ?op,
        };
    }
  }

  // ───────────────────────────── decode ─────────────────────────────

  static double _d(Object? v, double def) => v is num ? v.toDouble() : def;
  static int _i(Object? v, int def) => v is num ? v.toInt() : def;
  static bool _b(Object? v, bool def) => v is bool ? v : def;

  static Project fromJson(Map<String, dynamic> j) {
    final canvas = (j['canvas'] as Map?) ?? const {};
    final tl = (j['timeline'] as Map?) ?? const {};
    final assets = <String, Asset>{};
    final rawAssets = j['assets'];
    if (rawAssets is Map) {
      for (final e in rawAssets.entries) {
        final a = _assetFromJson(e.value);
        if (a != null) assets[a.id] = a;
      }
    }
    final layers = <LayerNode>[];
    for (final l in (j['layers'] as List)) {
      if (l is Map<String, dynamic>) {
        final node = _layerFromJson(l);
        if (node != null) layers.add(node);
      }
    }
    final maxId = layers.fold(0, (m, l) => l.id > m ? l.id : m);
    final camera = SplayTreeMap<int, CameraKey>();
    final rawCam = j['camera'];
    if (rawCam is Map) {
      for (final e in rawCam.entries) {
        final f = int.tryParse('${e.key}');
        final v = e.value;
        if (f == null || v is! Map) continue;
        camera[f] = CameraKey(
          x: _d(v['x'], 0),
          y: _d(v['y'], 0),
          zoom: _d(v['zoom'], 1),
          rotation: _d(v['rotation'], 0),
        );
      }
    }
    final onions = <OnionRule>[];
    if (j['onions'] is List) {
      for (final o in j['onions'] as List) {
        if (o is! Map) continue;
        onions.add(
          OnionRule(
            relative: _b(o['relative'], true),
            value: _i(o['value'], -1),
            opacity: _i(o['opacity'], 20).clamp(1, 100),
            above: _b(o['above'], false),
          ),
        );
      }
    }
    return Project(
      width: _i(canvas['w'], 640).clamp(1, 16384),
      height: _i(canvas['h'], 480).clamp(1, 16384),
      fps: _i(tl['fps'], 12).clamp(1, 60),
      length: _i(tl['length'], 24).clamp(1, 100000),
      layers: layers,
      nextId: _i(j['nextId'], maxId + 1) <= maxId ? maxId + 1 : _i(j['nextId'], maxId + 1),
      brush: j['brush'] is Map ? brushFromJson(j['brush'] as Map) : const BrushSettings(),
      onions: onions,
      camera: camera,
      audio: _assetFromJson(j['audio']),
      audioVolume: _d(j['audioVolume'], 0.8).clamp(0, 1),
      assets: assets,
    );
  }

  static Asset? _assetFromJson(Object? v) {
    if (v is! Map || v['data'] is! String) return null;
    try {
      return Asset(
        id: '${v['id'] ?? 'asset'}',
        name: '${v['name'] ?? ''}',
        mime: '${v['mime'] ?? ''}',
        bytes: base64Decode(v['data'] as String),
      );
    } on FormatException {
      return null;
    }
  }

  static BrushSettings brushFromJson(Map b) {
    const d = BrushSettings();
    return BrushSettings(
      autoStroke: _b(b['autoStroke'], d.autoStroke),
      autoFill: _b(b['autoFill'], d.autoFill),
      size: _d(b['size'], d.size).clamp(0.5, 200),
      spacing: _d(b['spacing'], d.spacing).clamp(5, 200),
      rotation: _d(b['rotation'], d.rotation),
      angleJitter: _d(b['angleJitter'], d.angleJitter),
      posJitter: _d(b['posJitter'], d.posJitter),
      showGuide: _b(b['showGuide'], d.showGuide),
      liveTexture: _b(b['liveTexture'], d.liveTexture),
      smooth: _i(b['smooth'], d.smooth).clamp(1, 5),
      strokeColor: Rgba.tryParse(b['strokeColor'] as String?) ?? d.strokeColor,
      fillColor: Rgba.tryParse(b['fillColor'] as String?) ?? d.fillColor,
      texture: b['texture'] is String ? b['texture'] as String : null,
      pressure: _b(b['pressure'], d.pressure),
      taperStart: _b(b['taperStart'], d.taperStart),
      taperEnd: _b(b['taperEnd'], d.taperEnd),
      onion: _b(b['onion'], d.onion),
      onionIsolate: _b(b['onionIsolate'], d.onionIsolate),
      grain: _b(b['grain'], d.grain),
      grainAmount: _d(b['grainAmount'], d.grainAmount).clamp(1, 100),
      symmetryH: _b(b['symmetryH'], d.symmetryH),
      symmetryV: _b(b['symmetryV'], d.symmetryV),
      symmetryHPos: (b['symmetryHPos'] as num?)?.toDouble(),
      symmetryVPos: (b['symmetryVPos'] as num?)?.toDouble(),
      showGrid: _b(b['showGrid'], d.showGrid),
      gridSize: _i(b['gridSize'], d.gridSize).clamp(4, 256),
      showSafeZone: _b(b['showSafeZone'], d.showSafeZone),
      showCenter: _b(b['showCenter'], d.showCenter),
      guideOpacity: _d(b['guideOpacity'], d.guideOpacity).clamp(5, 100),
    );
  }

  static Map<int, V> _intKeyed<V>(Object? raw, V? Function(Object?) f) {
    final out = <int, V>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        final k = int.tryParse('${e.key}');
        if (k == null || k < 0) continue;
        final v = f(e.value);
        if (v != null) out[k] = v;
      }
    }
    return out;
  }

  static LayerNode? _layerFromJson(Map<String, dynamic> j) {
    final id = _i(j['id'], -1);
    if (id < 0) return null;
    final parentId = j['parentId'] is num ? (j['parentId'] as num).toInt() : null;
    final name = '${j['name'] ?? 'Layer $id'}';
    final visible = _b(j['visible'], true);
    final opacity = _d(j['opacity'], 1).clamp(0.0, 1.0);
    final z = _i(j['z'], 0);
    final colorTag = '${j['colorTag'] ?? 'none'}';
    final locked = _b(j['locked'], false);
    final type = j['type'];
    if (type == 'folder') {
      return FolderNode(
        id: id,
        parentId: parentId,
        name: name,
        visible: visible,
        opacity: opacity,
        z: z,
        colorTag: colorTag,
        locked: locked,
        folderKind: j['kind'] == 'switch' ? FolderKind.switcher : FolderKind.group,
        expanded: _b(j['expanded'], true),
        switchKeys: _intKeyed(j['switchKeys'], (v) => v is num ? v.toInt() : null),
      );
    }
    final w = (j['wobble'] as Map?) ?? const {};
    final loops = _intKeyed(j['loops'], (v) {
      if (v is! Map) return null;
      return LoopConfig(
        active: _b(v['active'], true),
        mode: v['mode'] == 'absolute' ? LoopMode.absolute : LoopMode.relative,
        value: _i(v['value'], 1),
      );
    });
    final transforms = _intKeyed(j['transforms'], (v) {
      if (v is! Map) return null;
      return LayerTransform(
        x: _d(v['x'], 0),
        y: _d(v['y'], 0),
        scaleX: _d(v['scaleX'], 1),
        scaleY: _d(v['scaleY'], 1),
        rotation: _d(v['rotation'], 0),
      );
    });
    return DrawLayer(
      id: id,
      parentId: parentId,
      name: name,
      layerKind: type == 'image' ? LayerKind.image : LayerKind.vector,
      visible: visible,
      opacity: opacity,
      z: z,
      colorTag: colorTag,
      locked: locked,
      blendMode: BlendMode.fromId(j['blendMode'] as String?),
      reference: _b(j['reference'], false),
      imageId: j['imageId'] as String?,
      wobble: WobbleConfig(
        enabled: _b(w['enabled'], false),
        offset: _d(w['offset'], 3),
        scale: _d(w['scale'], 1),
        stroke: _b(w['stroke'], true),
        fill: _b(w['fill'], true),
        perFrame: _b(w['perFrame'], true),
      ),
      frames: SplayTreeMap.of(_intKeyed(j['frames'], (v) => v is Map ? drawingFromJson(v) : null)),
      tweens: {
        if (j['tweens'] is List)
          for (final t in j['tweens'] as List)
            if (t is num) t.toInt(),
      },
      loops: loops,
      transforms: SplayTreeMap.of(transforms),
    );
  }

  static Vec _toVec(Object? v) =>
      v is List && v.length >= 2 ? Vec(_d(v[0], 0), _d(v[1], 0)) : Vec.zero;

  static Segment _toSegment(Object? v) {
    if (v is List && v.isNotEmpty && v.first is List) {
      return Segment(
        _toVec(v[0]),
        v.length > 1 ? _toVec(v[1]) : Vec.zero,
        v.length > 2 ? _toVec(v[2]) : Vec.zero,
        v.length > 3 ? _d(v[3], 1).clamp(0.0, 100.0) : 1,
      );
    }
    return Segment(_toVec(v));
  }

  static BezierPath _toPath(Object? v) {
    if (v is! Map) return const BezierPath([]);
    final segs = v['segments'];
    return BezierPath([
      if (segs is List)
        for (final s in segs) _toSegment(s),
    ], closed: _b(v['closed'], false));
  }

  static Drawing drawingFromJson(Map v) {
    final shapes = <Shape>[];
    if (v['shapes'] is List) {
      for (final s in v['shapes'] as List) {
        if (s is Map) {
          final shape = shapeFromJson(s);
          if (shape != null) shapes.add(shape);
        }
      }
    }
    final m = v['imageMatrix'];
    return Drawing(
      List.unmodifiable(shapes),
      imageMatrix: m is List && m.length == 6 ? Affine.fromList(m.cast<num>()) : null,
    );
  }

  static Shape? shapeFromJson(Map s) {
    final opacity = _d(s['opacity'], 1);
    switch (s['type']) {
      case 'path':
        final hidden = <EdgeRef>{};
        if (s['hidden'] is List) {
          for (final h in s['hidden'] as List) {
            if (h is List && h.length == 2) hidden.add(EdgeRef(_i(h[0], 0), _i(h[1], 0)));
          }
        }
        return PathShape(
          subpaths: [
            if (s['paths'] is List)
              for (final p in s['paths'] as List) _toPath(p),
          ],
          strokeColor: Rgba.fromPaper(s['stroke']),
          fillColor: Rgba.fromPaper(s['fill']),
          strokeWidth: _d(s['width'], 1),
          cap: StrokeCap.values.asNameMap()[s['cap']] ?? StrokeCap.round,
          join: StrokeJoin.values.asNameMap()[s['join']] ?? StrokeJoin.round,
          evenOdd: _b(s['evenOdd'], false),
          hiddenEdges: hidden,
          opacity: opacity,
        );
      case 'pressure':
        return PressureStroke(
          color: Rgba.fromJson(s['color']),
          opacity: opacity,
          points: [
            if (s['points'] is List)
              for (final p in s['points'] as List)
                if (p is List && p.length >= 3)
                  PressurePoint(
                    Vec(_d(p[0], 0), _d(p[1], 0)),
                    _d(p[2], 1),
                    p.length > 3 ? _d(p[3], 0) : 0,
                  ),
          ],
        );
      case 'texture':
        return TextureStroke(
          guide: _toPath(s['guide']),
          texture: '${s['texture'] ?? ''}',
          color: Rgba.fromJson(s['color']),
          size: _d(s['size'], 4),
          pressures: [
            if (s['pressures'] is List)
              for (final p in s['pressures'] as List)
                if (p is num) p.toDouble(),
          ],
          spacing: _d(s['spacing'], 50),
          rotation: _d(s['rotation'], 0),
          angleJitter: _d(s['angleJitter'], 100),
          posJitter: _d(s['posJitter'], 0),
          seed: _i(s['seed'], 0),
          opacity: opacity,
        );
      case 'raster':
        final m = s['matrix'];
        return RasterShape(
          imageId: '${s['imageId']}',
          width: _d(s['width'], 0),
          height: _d(s['height'], 0),
          matrix: m is List && m.length == 6 ? Affine.fromList(m.cast<num>()) : Affine.identity,
          opacity: opacity,
        );
    }
    return null;
  }
}

class ProjectFormatException implements Exception {
  const ProjectFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}
