import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../geometry/bezier.dart';
import '../geometry/simplify.dart';
import '../geometry/vec.dart';
import '../model/drawing.dart';
import '../model/layer.dart';
import '../model/project.dart';
import '../model/shape.dart';
import '../util/color.dart';

/// Converts a Pompedin 1.x (format v1, Paper.js JSON) project.
///
/// The caller ([ProjectFormat.decode]) has already checked that [root] is an
/// object with a `layers` list. Everything below that is parsed tolerantly:
/// malformed layers, frames and items are skipped rather than throwing.
///
/// Dropped v1 constructs (no v2 equivalent): `activeId`, `tl.frame`,
/// `tl.playing`, `cfg` keys unknown to [BrushSettings], per-item
/// `blendMode` / `data` / `name`, Paper `Raster` items inside vector frames,
/// clip masks and invisible items, gradient colors, and hidden-edge overlay
/// paths that do not match an edge of a preceding path.
Project importV1(Map<String, dynamic> root) => _V1Importer(root).run();

class _V1Importer {
  _V1Importer(Map<String, dynamic> root)
    : root = (root['state'] is Map && root['layers'] is! List)
          ? Map<String, dynamic>.from(root['state'] as Map)
          : root;

  final Map<String, dynamic> root;

  int width = 640;
  int height = 480;
  BrushSettings brush = const BrushSettings();

  /// The file's `cfg.brushSpacing` (texture strokes don't store spacing).
  double cfgSpacing = 50;

  /// Simplify tolerance from the file's `cfg.smooth` (pressure texture guides).
  double smoothTol = 5;
  final Map<String, Asset> assets = {};

  Project run() {
    final canvas = _map(root['canvas']);
    width = _int(canvas['w'], 640).clamp(1, 16384);
    height = _int(canvas['h'], 480).clamp(1, 16384);
    final tl = _map(root['tl']);
    final fps = _int(tl['fps'], 12).clamp(1, 60);
    final length = _int(tl['max'], 24).clamp(1, 100000);

    _readCfg(_map(root['cfg']));

    final layers = _readLayers(root['layers'] is List ? root['layers'] as List : const []);
    final maxId = layers.fold(0, (m, l) => l.id > m ? l.id : m);
    var nextId = _int(root['nextId'], maxId + 1);
    if (nextId <= maxId) nextId = maxId + 1;

    return Project(
      width: width,
      height: height,
      fps: fps,
      length: length,
      layers: layers,
      nextId: nextId,
      brush: brush,
      onions: _readOnions(root['onions']),
      camera: _readCamera(root['camera']),
      audio: _readAudio(root['audioData'], root['audioFilename']),
      assets: Map.unmodifiable(assets),
    );
  }

  // ─────────────────────────── envelope ───────────────────────────

  void _readCfg(Map c) {
    const d = BrushSettings();
    final smoothRaw = c['smooth'];
    final smoothIdx = smoothRaw is num && smoothRaw == smoothRaw.roundToDouble()
        ? smoothRaw.toInt()
        : -1;
    smoothTol = smoothIdx >= 0 && smoothIdx < BrushSettings.smoothTable.length
        ? BrushSettings.smoothTable[smoothIdx]
        : 5;
    cfgSpacing = _num(c['brushSpacing']) ?? 50;
    final tex = c['tex'];
    brush = BrushSettings(
      autoStroke: _bool(c['autoStroke'], d.autoStroke),
      autoFill: _bool(c['autoFill'], d.autoFill),
      size: (_num(c['brushSize']) ?? d.size).clamp(0.5, 200).toDouble(),
      spacing: (_num(c['brushSpacing']) ?? d.spacing).clamp(5, 200).toDouble(),
      rotation: _num(c['brushRotation']) ?? d.rotation,
      angleJitter: _num(c['brushAngleJitter']) ?? d.angleJitter,
      posJitter: _num(c['brushPosJitter']) ?? d.posJitter,
      showGuide: _bool(c['showBrushGuide'], d.showGuide),
      smooth: smoothIdx >= 0 ? smoothIdx.clamp(1, 5) : d.smooth,
      strokeColor: _cssColor(c['strokeCol']) ?? d.strokeColor,
      fillColor: _cssColor(c['fillCol']) ?? d.fillColor,
      texture: tex is String && tex.isNotEmpty && tex != 'none' ? tex : null,
      pressure: _bool(c['pressure'], d.pressure),
      onion: _bool(c['onion'], d.onion),
      onionIsolate: _bool(c['onionIsolate'], d.onionIsolate),
      grain: _bool(c['grain'], d.grain),
      grainAmount: (_num(c['grainAmt']) ?? d.grainAmount).clamp(1, 100).toDouble(),
      symmetryH: _bool(c['symmetryH'], d.symmetryH),
      symmetryV: _bool(c['symmetryV'], d.symmetryV),
      symmetryHPos: _num(c['symmetryHPos']),
      symmetryVPos: _num(c['symmetryVPos']),
      showGrid: _bool(c['showGrid'], d.showGrid),
      gridSize: _int(c['gridSize'], d.gridSize).clamp(4, 256),
      showSafeZone: _bool(c['showSafeZone'], d.showSafeZone),
      showCenter: _bool(c['showCenter'], d.showCenter),
      guideOpacity: (_num(c['guideOpacity']) ?? d.guideOpacity).clamp(5, 100).toDouble(),
    );
  }

  List<OnionRule> _readOnions(Object? raw) {
    if (raw is! List) return Project().onions;
    return [
      for (final o in raw)
        if (o is Map)
          OnionRule(
            relative: _bool(o['rel'], true),
            value: _int(o['val'], -1),
            opacity: _int(o['op'], 20).clamp(1, 100),
            above: _bool(o['top'], false),
          ),
    ];
  }

  SplayTreeMap<int, CameraKey> _readCamera(Object? raw) {
    final out = SplayTreeMap<int, CameraKey>();
    final frames = _map(_map(raw)['frames']);
    for (final e in frames.entries) {
      final f = _frameKey(e.key);
      final v = e.value;
      if (f == null || v is! Map) continue;
      out[f] = CameraKey(
        x: _num(v['x']) ?? width / 2,
        y: _num(v['y']) ?? height / 2,
        zoom: _num(v['zoom']) ?? 1,
        rotation: _num(v['rotation']) ?? 0,
      );
    }
    return out;
  }

  Asset? _readAudio(Object? data, Object? filename) {
    if (data is! String || data.isEmpty || filename is! String || filename.isEmpty) return null;
    var payload = data;
    String? prefixMime;
    if (payload.startsWith('data:')) {
      final comma = payload.indexOf(',');
      if (comma < 0) return null;
      final header = payload.substring(5, comma);
      final semi = header.indexOf(';');
      final m = semi < 0 ? header : header.substring(0, semi);
      if (m.isNotEmpty) prefixMime = m;
      payload = payload.substring(comma + 1);
    }
    final bytes = _b64(payload);
    if (bytes == null) return null;
    return Asset(
      id: 'audio',
      name: filename,
      mime: _audioMime(filename) ?? prefixMime ?? 'application/octet-stream',
      bytes: bytes,
    );
  }

  static String? _audioMime(String filename) {
    final dot = filename.lastIndexOf('.');
    if (dot < 0) return null;
    return const {
      'mp3': 'audio/mpeg',
      'wav': 'audio/wav',
      'wave': 'audio/wav',
      'ogg': 'audio/ogg',
      'oga': 'audio/ogg',
      'opus': 'audio/ogg',
      'm4a': 'audio/mp4',
      'mp4': 'audio/mp4',
      'aac': 'audio/aac',
      'flac': 'audio/flac',
      'webm': 'audio/webm',
      'aif': 'audio/aiff',
      'aiff': 'audio/aiff',
    }[filename.substring(dot + 1).toLowerCase()];
  }

  // ─────────────────────────── layers ───────────────────────────

  List<LayerNode> _readLayers(List raw) {
    final nodes = <LayerNode>[];
    final rawZ = <int, double>{};
    final seen = <int>{};
    for (final l in raw) {
      if (l is! Map) continue;
      final id = _intOrNull(l['id']);
      if (id == null || id < 0 || !seen.add(id)) continue;
      try {
        final node = _readLayer(id, l);
        nodes.add(node);
        rawZ[id] = _num(l['z']) ?? 0;
      } catch (_) {
        // Malformed layer: skip it.
        seen.remove(id);
      }
    }

    // Repair the tree: parents must be existing folders and there must be
    // no cycles.
    final folderIds = {
      for (final n in nodes)
        if (n is FolderNode) n.id,
    };
    final parent = <int, int?>{
      for (final n in nodes)
        n.id: folderIds.contains(n.parentId) && n.parentId != n.id ? n.parentId : null,
    };
    for (final n in nodes) {
      final visited = <int>{n.id};
      var p = parent[n.id];
      while (p != null) {
        if (!visited.add(p)) {
          parent[n.id] = null;
          break;
        }
        p = parent[p];
      }
    }

    // Re-rank z per parent to 0..n-1, preserving (z, file order).
    final order = {for (var i = 0; i < nodes.length; i++) nodes[i].id: i};
    final byParent = <int?, List<LayerNode>>{};
    for (final n in nodes) {
      byParent.putIfAbsent(parent[n.id], () => []).add(n);
    }
    final newZ = <int, int>{};
    for (final sibs in byParent.values) {
      sibs.sort((a, b) {
        final c = rawZ[a.id]!.compareTo(rawZ[b.id]!);
        return c != 0 ? c : order[a.id]!.compareTo(order[b.id]!);
      });
      for (var i = 0; i < sibs.length; i++) {
        newZ[sibs[i].id] = i;
      }
    }

    return [
      for (final n in nodes)
        switch (n) {
          FolderNode() => n.copyWith(parentId: () => parent[n.id], z: newZ[n.id]),
          DrawLayer() => n.copyWith(parentId: () => parent[n.id], z: newZ[n.id]),
        },
    ];
  }

  LayerNode _readLayer(int id, Map l) {
    final parentId = _intOrNull(l['parentId']);
    final name = l['name'] is String ? l['name'] as String : 'Layer $id';
    final visible = _bool(l['vis'], true);
    final opacity = (_num(l['opacity']) ?? 1).clamp(0.0, 1.0).toDouble();
    final colorTag = l['colorTag'] is String ? l['colorTag'] as String : 'none';
    final locked = _bool(l['locked'], false);
    final type = l['type'];

    if (type == 'folder') {
      final sw = <int, int>{};
      for (final e in _map(_map(l['switch'])['frames']).entries) {
        final f = _frameKey(e.key);
        final child = _intOrNull(e.value);
        if (f != null && child != null) sw[f] = child;
      }
      return FolderNode(
        id: id,
        parentId: parentId,
        name: name,
        visible: visible,
        opacity: opacity,
        colorTag: colorTag,
        locked: locked,
        folderKind: l['kind'] == 'switch' ? FolderKind.switcher : FolderKind.group,
        switchKeys: sw,
        expanded: !_bool(l['collapsed'], false),
      );
    }

    final isImage = type == 'image';
    String? imageId;
    if (isImage) {
      final asset = _dataUrlAsset('img$id', l['imgData'], name);
      if (asset != null) {
        assets[asset.id] = asset;
        imageId = asset.id;
      }
    }

    final frames = SplayTreeMap<int, Drawing>();
    for (final e in _map(l['frames']).entries) {
      final f = _frameKey(e.key);
      if (f == null) continue;
      try {
        frames[f] = isImage ? _imageFrame(e.value) : _vectorFrame(e.value);
      } catch (_) {
        frames[f] = Drawing(const []);
      }
    }

    final tweens = <int>{};
    final rawTweens = l['tweens'];
    if (rawTweens is Map) {
      for (final e in rawTweens.entries) {
        final f = _frameKey(e.key);
        if (f != null && e.value == true) tweens.add(f);
      }
    } else if (rawTweens is List) {
      for (final t in rawTweens) {
        if (t is num && t >= 0) tweens.add(t.toInt());
      }
    }

    final loops = <int, LoopConfig>{};
    for (final e in _map(l['loops']).entries) {
      final f = _frameKey(e.key);
      final v = e.value;
      if (f == null || v is! Map) continue;
      loops[f] = LoopConfig(
        active: _bool(v['active'], true),
        mode: v['mode'] == 'absolute' ? LoopMode.absolute : LoopMode.relative,
        value: math.max(0, _int(v['val'], 1)),
      );
    }

    final transforms = SplayTreeMap<int, LayerTransform>();
    for (final e in _map(l['transforms']).entries) {
      final f = _frameKey(e.key);
      final v = e.value;
      if (f == null || v is! Map) continue;
      transforms[f] = LayerTransform(
        x: _num(v['x']) ?? 0,
        y: _num(v['y']) ?? 0,
        scaleX: _num(v['scaleX']) ?? 1,
        scaleY: _num(v['scaleY']) ?? 1,
        rotation: _num(v['rotation']) ?? 0,
      );
    }

    final w = _map(l['wobble']);
    return DrawLayer(
      id: id,
      name: name,
      layerKind: isImage ? LayerKind.image : LayerKind.vector,
      parentId: parentId,
      visible: visible,
      opacity: opacity,
      colorTag: colorTag,
      locked: locked,
      frames: frames,
      tweens: tweens,
      loops: loops,
      transforms: transforms,
      imageId: imageId,
      blendMode: BlendMode.fromId(l['blendMode'] is String ? l['blendMode'] as String : null),
      reference: _bool(l['reference'], false),
      wobble: WobbleConfig(
        enabled: _bool(w['enabled'], false),
        offset: _num(w['offset']) ?? 3,
        scale: _num(w['scale']) ?? 1,
        stroke: _bool(w['stroke'], true),
        fill: _bool(w['fill'], true),
        perFrame: _bool(w['perFrame'], true),
      ),
    );
  }

  Asset? _dataUrlAsset(String id, Object? url, String name) {
    if (url is! String || url.isEmpty) return null;
    String mime = 'image/png';
    Uint8List? bytes;
    if (url.startsWith('data:')) {
      final comma = url.indexOf(',');
      if (comma < 0) return null;
      final header = url.substring(5, comma);
      final parts = header.split(';');
      if (parts.first.isNotEmpty) mime = parts.first;
      final payload = url.substring(comma + 1);
      if (parts.contains('base64')) {
        bytes = _b64(payload);
      } else {
        try {
          bytes = Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload)));
        } catch (_) {
          bytes = null;
        }
      }
    } else {
      bytes = _b64(url);
    }
    if (bytes == null) return null;
    return Asset(id: id, bytes: bytes, name: name, mime: mime);
  }

  Drawing _imageFrame(Object? v) {
    if (v is Map) {
      final m = _affine(v['matrix'], keepIdentity: true);
      if (m != null) return Drawing(const [], imageMatrix: m);
    }
    return Drawing(const []);
  }

  // ─────────────────────────── vector frames ───────────────────────────

  Drawing _vectorFrame(Object? v) {
    if (v is! List) return Drawing(const []);
    final out = <Shape>[];
    for (final el in v) {
      try {
        _element(el, out);
      } catch (_) {
        // Malformed element: skip.
      }
    }
    return Drawing(List.unmodifiable(out));
  }

  void _element(Object? el, List<Shape> out) {
    Object? parsed = el;
    if (el is String) {
      try {
        parsed = jsonDecode(el);
      } on FormatException {
        return;
      }
    }
    if (parsed is Map) {
      if (parsed['__texStroke'] == true) {
        final t = _texStroke(parsed);
        if (t != null) out.add(t);
      }
      return;
    }
    _item(_unwrapDictionary(parsed), Affine.identity, 1, out);
  }

  /// Paper wraps exports that share definitions as
  /// `[["dictionary", {...}], item]`.
  static Object? _unwrapDictionary(Object? v) {
    if (v is List && v.length == 2 && v[0] is List) {
      final head = v[0] as List;
      if (head.isNotEmpty && head[0] == 'dictionary') return v[1];
    }
    return v;
  }

  void _item(Object? node, Affine parentM, double parentOpacity, List<Shape> out) {
    if (node is! List || node.length < 2 || node[0] is! String || node[1] is! Map) return;
    final cls = node[0] as String;
    final p = node[1] as Map;
    if (p['visible'] == false || p['clipMask'] == true) return;
    final own = _affine(p['matrix']);
    final m = own == null ? parentM : parentM * own;
    final opacity = parentOpacity * (_num(p['opacity']) ?? 1).clamp(0.0, 1.0);

    switch (cls) {
      case 'Path':
        final path = _bezier(p);
        if (path.segments.isEmpty) return;
        if (_map(p['data'])['isHiddenEdge'] == true) {
          _hideEdge(path.transform(m), out);
          return;
        }
        _emit(_pathShape([path], p, opacity), m, out);
      case 'CompoundPath':
        final subs = <BezierPath>[];
        _collectSubpaths(p['children'], Affine.identity, subs);
        if (subs.isEmpty) return;
        _emit(_pathShape(subs, p, opacity), m, out);
      case 'Group':
        final children = p['children'] is List ? p['children'] as List : const [];
        final pressure = _pressureGroup(children, opacity);
        if (pressure != null) {
          _emit(pressure, m, out);
          return;
        }
        for (final c in children) {
          try {
            _item(c, m, opacity, out);
          } catch (_) {
            // skip malformed child
          }
        }
      case 'Shape':
        final path = _primitive(p);
        if (path == null) return;
        _emit(_pathShape([path], p, opacity), m, out);
      default:
        // Raster (never stored in vector frames by the app), Layer, etc.
        return;
    }
  }

  static void _emit(Shape s, Affine m, List<Shape> out) =>
      out.add(m.isIdentity ? s : s.transform(m));

  void _collectSubpaths(Object? children, Affine m, List<BezierPath> out) {
    if (children is! List) return;
    for (final c in children) {
      if (c is! List || c.length < 2 || c[1] is! Map) continue;
      final p = c[1] as Map;
      final own = _affine(p['matrix']);
      final cm = own == null ? m : m * own;
      if (c[0] == 'Path') {
        final path = _bezier(p);
        if (path.segments.isNotEmpty) out.add(path.transform(cm));
      } else if (c[0] == 'CompoundPath') {
        _collectSubpaths(p['children'], cm, out);
      }
    }
  }

  PathShape _pathShape(List<BezierPath> subs, Map p, double opacity) => PathShape(
    subpaths: List.unmodifiable(subs),
    strokeColor: _paperColor(p['strokeColor']),
    fillColor: _paperColor(p['fillColor']),
    strokeWidth: math.max(0, _num(p['strokeWidth']) ?? 1),
    cap: switch (p['strokeCap']) {
      'round' => StrokeCap.round,
      'square' => StrokeCap.square,
      _ => StrokeCap.butt,
    },
    join: switch (p['strokeJoin']) {
      'round' => StrokeJoin.round,
      'bevel' => StrokeJoin.bevel,
      _ => StrokeJoin.miter,
    },
    evenOdd: p['fillRule'] == 'evenodd',
    opacity: opacity,
  );

  /// Converts a hidden-edge overlay into a hidden edge on the nearest
  /// preceding path that has a curve with the same endpoints.
  static void _hideEdge(BezierPath overlay, List<Shape> out) {
    if (overlay.segments.length < 2) return;
    final a = overlay.segments.first.point, b = overlay.segments.last.point;
    bool near(Vec p, Vec q) => p.distanceTo(q) <= 0.5;
    for (var i = out.length - 1; i >= 0; i--) {
      final s = out[i];
      if (s is! PathShape) continue;
      for (var sp = 0; sp < s.subpaths.length; sp++) {
        final path = s.subpaths[sp];
        for (var c = 0; c < path.curveCount; c++) {
          final cu = path.curveAt(c);
          if ((near(cu.p0, a) && near(cu.p3, b)) || (near(cu.p0, b) && near(cu.p3, a))) {
            out[i] = s.copyWith(hiddenEdges: {...s.hiddenEdges, EdgeRef(sp, c)});
            return;
          }
        }
      }
    }
  }

  /// Detects the 1.x pressure-stroke group: a filled start dot followed by
  /// round-capped 2-point lines, each with its own width.
  PressureStroke? _pressureGroup(List children, double opacity) {
    if (children.isEmpty) return null;
    final first = children.first;
    if (first is! List || first.length < 2 || first[0] != 'Path' || first[1] is! Map) return null;
    final dotP = first[1] as Map;
    if (_affine(dotP['matrix']) != null) return null;
    final dot = _bezier(dotP);
    final dotFill = _paperColor(dotP['fillColor']);
    if (!dot.closed || dot.segments.length != 4 || dotFill == null) return null;
    if (_paperColor(dotP['strokeColor']) != null) return null;
    final box = Rect2.fromPoints(dot.segments.map((s) => s.point));
    if ((box.width - box.height).abs() > 0.01 + 0.02 * math.max(box.width, box.height)) {
      return null;
    }
    final points = <PressurePoint>[PressurePoint(box.center, box.width)];
    Rgba? color;
    var lastAngle = 0.0;
    for (final c in children.skip(1)) {
      if (c is! List || c.length < 2 || c[0] != 'Path' || c[1] is! Map) return null;
      final lp = c[1] as Map;
      final line = _bezier(lp);
      final col = _paperColor(lp['strokeColor']);
      if (line.segments.length != 2 || col == null || lp['strokeCap'] != 'round') return null;
      if (_affine(lp['matrix']) != null) return null;
      color ??= col;
      final end = line.segments[1].point;
      final delta = end - line.segments[0].point;
      if (delta.length > 0.5) lastAngle = delta.angle * 180 / math.pi;
      points.add(PressurePoint(end, math.max(0, _num(lp['strokeWidth']) ?? 1), lastAngle));
    }
    return PressureStroke(
      points: List.unmodifiable(points),
      color: color ?? dotFill,
      opacity: opacity,
    );
  }

  /// Paper `Shape` items (rectangle / circle / ellipse), centered on (0,0).
  static BezierPath? _primitive(Map p) {
    final type = p['type'];
    final size = p['size'];
    double? sw, sh;
    if (size is List && size.length >= 2) {
      sw = _num(size[0]);
      sh = _num(size[1]);
    }
    final r = p['radius'];
    double rx = 0, ry = 0;
    if (r is num) {
      rx = ry = r.toDouble();
    } else if (r is List && r.length >= 2) {
      rx = _num(r[0]) ?? 0;
      ry = _num(r[1]) ?? 0;
    }
    switch (type) {
      case 'circle':
        final rr = r is num ? rx : (sw != null ? sw / 2 : 0.0);
        if (rr <= 0) return null;
        return _ellipse(rr, rr);
      case 'ellipse':
        final ex = rx > 0 ? rx : (sw ?? 0) / 2, ey = ry > 0 ? ry : (sh ?? 0) / 2;
        if (ex <= 0 || ey <= 0) return null;
        return _ellipse(ex, ey);
      case 'rectangle':
        if (sw == null || sh == null || sw <= 0 || sh <= 0) return null;
        return _rect(sw, sh, math.min(rx, sw / 2), math.min(ry, sh / 2));
    }
    return null;
  }

  static const _kappa = 0.5522847498;

  static BezierPath _ellipse(double rx, double ry) {
    final kx = rx * _kappa, ky = ry * _kappa;
    // Same segment order as Paper's Path.Ellipse: left, top, right, bottom.
    return BezierPath([
      Segment(Vec(-rx, 0), Vec(0, ky), Vec(0, -ky)),
      Segment(Vec(0, -ry), Vec(-kx, 0), Vec(kx, 0)),
      Segment(Vec(rx, 0), Vec(0, -ky), Vec(0, ky)),
      Segment(Vec(0, ry), Vec(kx, 0), Vec(-kx, 0)),
    ], closed: true);
  }

  static BezierPath _rect(double w, double h, double rx, double ry) {
    final l = -w / 2, t = -h / 2, r = w / 2, b = h / 2;
    if (rx <= 0 || ry <= 0) {
      return BezierPath([
        Segment(Vec(l, b)),
        Segment(Vec(l, t)),
        Segment(Vec(r, t)),
        Segment(Vec(r, b)),
      ], closed: true);
    }
    final kx = rx * _kappa, ky = ry * _kappa;
    return BezierPath([
      Segment(Vec(l, b - ry), Vec(0, ky)),
      Segment(Vec(l, t + ry), Vec.zero, Vec(0, -ky)),
      Segment(Vec(l + rx, t), Vec(-kx, 0)),
      Segment(Vec(r - rx, t), Vec.zero, Vec(kx, 0)),
      Segment(Vec(r, t + ry), Vec(0, -ky)),
      Segment(Vec(r, b - ry), Vec.zero, Vec(0, ky)),
      Segment(Vec(r - rx, b), Vec(kx, 0)),
      Segment(Vec(l + rx, b), Vec.zero, Vec(-kx, 0)),
    ], closed: true);
  }

  // ─────────────────────────── texture strokes ───────────────────────────

  TextureStroke? _texStroke(Map o) {
    final tex = o['tex'];
    if (tex is! String || tex.isEmpty) return null;
    final color = _cssColor(o['col']) ?? _paperColor(o['col']) ?? brush.strokeColor;
    final size = _num(o['size']) ?? brush.size;
    final seedRaw = _num(o['seed']) ?? 0;
    final seed = seedRaw.isFinite ? seedRaw.toInt().toSigned(32) : 0;
    final rotation = _num(o['rot']) ?? 0;
    final angleJitter = _num(o['angJit']) ?? 100;
    final posJitter = _num(o['posJit']) ?? 0;

    final pts = <Vec>[];
    final widths = <double>[];
    final rawPts = o['pressurePoints'];
    if (rawPts is List) {
      for (final pp in rawPts) {
        if (pp is! Map) continue;
        final x = _num(pp['x']), y = _num(pp['y']);
        if (x == null || y == null) continue;
        pts.add(Vec(x, y));
        widths.add(math.max(0, _num(pp['width']) ?? size));
      }
    }

    BezierPath? guide;
    if (pts.isNotEmpty) {
      final segs = fitCurve(pts, smoothTol);
      guide = BezierPath(List.unmodifiable(segs.isEmpty ? [Segment(pts.first)] : segs));
    } else {
      var pj = o['pathJSON'];
      if (pj is String) {
        try {
          pj = jsonDecode(pj);
        } on FormatException {
          pj = null;
        }
      }
      guide = _guideFrom(_unwrapDictionary(pj), Affine.identity);
      widths.clear();
    }
    if (guide == null || guide.segments.isEmpty) return null;

    return TextureStroke(
      guide: guide,
      texture: tex,
      color: color,
      size: size,
      pressures: List.unmodifiable(widths),
      spacing: cfgSpacing,
      rotation: rotation,
      angleJitter: angleJitter,
      posJitter: posJitter,
      seed: seed,
    );
  }

  /// First Path found in a guide item (Path, or a Group/CompoundPath of them).
  BezierPath? _guideFrom(Object? node, Affine m) {
    if (node is! List || node.length < 2 || node[1] is! Map) return null;
    final p = node[1] as Map;
    final own = _affine(p['matrix']);
    final cm = own == null ? m : m * own;
    if (node[0] == 'Path') {
      final path = _bezier(p);
      return path.segments.isEmpty ? null : path.transform(cm);
    }
    if (node[0] == 'CompoundPath' || node[0] == 'Group') {
      final children = p['children'];
      if (children is List) {
        for (final c in children) {
          final g = _guideFrom(c, cm);
          if (g != null) return g;
        }
      }
    }
    return null;
  }

  // ─────────────────────────── primitives ───────────────────────────

  static BezierPath _bezier(Map p) {
    final segs = p['segments'];
    final out = <Segment>[];
    if (segs is List) {
      for (final s in segs) {
        final seg = _segment(s);
        if (seg != null) out.add(seg);
      }
    }
    return BezierPath(List.unmodifiable(out), closed: p['closed'] == true);
  }

  static Segment? _segment(Object? s) {
    if (s is! List || s.isEmpty) return null;
    if (s[0] is num) {
      final v = _vec(s);
      return v == null ? null : Segment(v);
    }
    final pt = _vec(s[0]);
    if (pt == null) return null;
    return Segment(
      pt,
      s.length > 1 ? _vec(s[1]) ?? Vec.zero : Vec.zero,
      s.length > 2 ? _vec(s[2]) ?? Vec.zero : Vec.zero,
    );
  }

  static Vec? _vec(Object? v) {
    if (v is! List || v.length < 2) return null;
    final x = _num(v[0]), y = _num(v[1]);
    return x == null || y == null ? null : Vec(x, y);
  }

  /// A 6-number Paper matrix; identity becomes null unless [keepIdentity].
  static Affine? _affine(Object? v, {bool keepIdentity = false}) {
    if (v is! List || v.length != 6) return null;
    final n = <double>[];
    for (final e in v) {
      final d = _num(e);
      if (d == null) return null;
      n.add(d);
    }
    final m = Affine.fromList(n);
    return m.isIdentity && !keepIdentity ? null : m;
  }

  /// Paper color: `[r,g,b(,a)]`, `[g(,a)]`, `['rgb'|'gray'|'hsb'|'hsl', ...]`,
  /// or a CSS string. Gradients are unsupported (null).
  static Rgba? _paperColor(Object? v) {
    if (v is String) return _cssColor(v);
    if (v is! List || v.isEmpty) return null;
    String? kind;
    var list = v;
    if (list.first is String) {
      kind = list.first as String;
      list = list.sublist(1);
    }
    final n = <double>[];
    for (final e in list) {
      if (e is! num) return null;
      n.add(e.toDouble());
    }
    double alpha(int i) => n.length > i ? n[i].clamp(0.0, 1.0) : 1;
    switch (kind) {
      case null:
      case 'rgb':
        if (n.length == 1 || n.length == 2) {
          final g = _q(n[0]);
          return Rgba(g, g, g, _q(alpha(1)));
        }
        if (n.length < 3) return null;
        return Rgba(_q(n[0]), _q(n[1]), _q(n[2]), _q(alpha(3)));
      case 'gray':
        if (n.isEmpty) return null;
        final g = _q(n[0]);
        return Rgba(g, g, g, _q(alpha(1)));
      case 'hsb':
        if (n.length < 3) return null;
        return _hsb(n[0], n[1], n[2], alpha(3));
      case 'hsl':
        if (n.length < 3) return null;
        final l = n[2].clamp(0.0, 1.0), s = n[1].clamp(0.0, 1.0);
        final b = l + s * math.min(l, 1 - l);
        final sb = b == 0 ? 0.0 : 2 * (1 - l / b);
        return _hsb(n[0], sb, b, alpha(3));
    }
    return null;
  }

  /// Snaps an 8-bit-originated channel back to its exact value
  /// (Paper writes `#4a6fff` as `[0.2902, 0.43529, 1]`).
  static double _q(double c) => (c.clamp(0.0, 1.0) * 255).round() / 255;

  static Rgba _hsb(double h, double s, double v, double a) {
    s = s.clamp(0.0, 1.0);
    v = v.clamp(0.0, 1.0);
    final hh = ((h % 360) + 360) % 360 / 60;
    final i = hh.floor() % 6;
    final f = hh - hh.floor();
    final p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f));
    final (r, g, b) = switch (i) {
      0 => (v, t, p),
      1 => (q, v, p),
      2 => (p, v, t),
      3 => (p, q, v),
      4 => (t, p, v),
      _ => (v, p, q),
    };
    return Rgba(r, g, b, a);
  }

  static Rgba? _cssColor(Object? v) => v is String ? Rgba.tryParse(v) : null;

  // ─────────────────────────── scalars ───────────────────────────

  static Map _map(Object? v) => v is Map ? v : const {};

  static double? _num(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

  static int _int(Object? v, int def) => _intOrNull(v) ?? def;

  static int? _intOrNull(Object? v) {
    if (v is num && v.isFinite) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  static bool _bool(Object? v, bool def) => v is bool ? v : def;

  static int? _frameKey(Object? k) {
    final f = int.tryParse('$k');
    return f == null || f < 0 ? null : f;
  }

  static Uint8List? _b64(String s) {
    try {
      return base64.decode(base64.normalize(s.replaceAll(RegExp(r'\s'), '')));
    } on FormatException {
      return null;
    }
  }
}
