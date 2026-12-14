import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../model/drawing.dart';
import '../model/layer.dart';
import '../model/project.dart';
import '../model/resolve.dart';
import '../model/shape.dart';
import '../model/tree.dart';

enum KeyTrack { draw, transform, camera }

/// A selected key on the timeline. [layerId] is null for the camera track.
@immutable
class TimelineKey {
  const TimelineKey(this.frame, this.layerId, this.track);

  final int frame;
  final int? layerId;
  final KeyTrack track;

  @override
  bool operator ==(Object other) =>
      other is TimelineKey &&
      other.frame == frame &&
      other.layerId == layerId &&
      other.track == track;
  @override
  int get hashCode => Object.hash(frame, layerId, track);
  @override
  String toString() => 'TimelineKey($frame, $layerId, ${track.name})';
}

/// One copied key, positioned relative to the copy origin.
class _ClipNode {
  _ClipNode(this.frameOffset, this.layerOffset, this.track, this.payload);
  final int frameOffset;
  final int layerOffset;
  final KeyTrack track;
  final Object payload; // Drawing | LayerTransform | CameraKey
}

/// User-facing messages (toasts) emitted by document operations.
typedef Notice = void Function(String message);

/// The editing session around a [Project]: playhead, active layer,
/// selection, clipboards and undo history. All mutation goes through here
/// so history and dirty tracking stay correct.
class Document extends ChangeNotifier {
  Document([Project? project]) : _project = project ?? Project.blank() {
    _activeId = _firstDrawableId();
  }

  static const maxHistory = 100;

  Project _project;
  final resolver = FrameResolver();
  final _undo = <Project>[];
  final _redo = <Project>[];
  int _frame = 0;
  int? _activeId;
  bool _dirty = false;
  String? filePath;
  Notice? onNotice;

  /// Selected shapes (indices into the active layer's current drawing).
  Set<int> selection = {};

  /// Timeline key selection.
  Set<TimelineKey> keySelection = {};

  Drawing? _frameClip;
  bool _frameClipSet = false;
  LayerTransform? _transformClip;
  List<_ClipNode>? _multiClip;

  /// Shape clipboard (Cmd+C on canvas items).
  List<Shape> shapeClipboard = const [];

  Project get project => _project;
  int get frame => _frame;
  int? get activeId => _activeId;
  bool get dirty => _dirty;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  LayerNode? get activeNode => _project.byId(_activeId);
  DrawLayer? get activeLayer => _project.drawLayer(_activeId);

  void notice(String m) => onNotice?.call(m);

  int? _firstDrawableId() {
    final d = _project.drawablesTopFirst;
    if (d.isNotEmpty) return d.first.id;
    return _project.layers.isEmpty ? null : _project.layers.first.id;
  }

  // ───────────────────────────── history ─────────────────────────────

  /// Records the current state for undo. Call once at the start of each
  /// user gesture, before the first mutation.
  void checkpoint() {
    if (_undo.isNotEmpty && identical(_undo.last, _project)) return;
    _undo.add(_project);
    if (_undo.length > maxHistory) _undo.removeAt(0);
    _redo.clear();
    _dirty = true;
  }

  /// Replaces the project. With [record], snapshots first (one undo step).
  void apply(Project next, {bool record = true}) {
    if (identical(next, _project)) return;
    if (record) checkpoint();
    _project = next;
    _dirty = true;
    _sanitize();
    notifyListeners();
  }

  /// Mutates without a history entry (for continuous drags after a
  /// [checkpoint]).
  void update(Project next) => apply(next, record: false);

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(_project);
    _project = _undo.removeLast();
    _afterHistoryJump();
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(_project);
    _project = _redo.removeLast();
    _afterHistoryJump();
  }

  void _afterHistoryJump() {
    selection = {};
    keySelection = {};
    _dirty = true;
    _sanitize();
    notifyListeners();
  }

  void _sanitize() {
    if (_frame >= _project.length) _frame = _project.length - 1;
    if (_frame < 0) _frame = 0;
    if (_project.byId(_activeId) == null) _activeId = _firstDrawableId();
  }

  /// Loads a different project (new / open / recover); clears history.
  void load(Project p, {String? path, bool dirty = false}) {
    _project = p;
    filePath = path;
    _undo.clear();
    _redo.clear();
    resolver.clear();
    _frame = 0;
    _activeId = _firstDrawableId();
    selection = {};
    keySelection = {};
    _dirty = dirty;
    notifyListeners();
  }

  void markSaved(String path) {
    filePath = path;
    _dirty = false;
    notifyListeners();
  }

  // ───────────────────────────── navigation ─────────────────────────────

  void goFrame(int f) {
    final nf = f.clamp(0, _project.length - 1);
    if (nf == _frame) return;
    _frame = nf;
    selection = {};
    _followSwitch();
    notifyListeners();
  }

  void nextFrame() => goFrame(_frame + 1);
  void prevFrame() => goFrame(_frame - 1);
  void firstFrame() => goFrame(0);
  void lastFrame() => goFrame(_project.length - 1);

  /// Moves to the active layer's next keyframe after the current frame
  /// (Moho's Alt+→); stays put when there is none.
  void nextKeyframe() {
    final keys = activeLayer?.frames.keys.where((f) => f < _project.length);
    final next = keys?.where((f) => f > _frame).firstOrNull;
    if (next != null) goFrame(next);
  }

  /// Moves to the active layer's keyframe before the current frame.
  void prevKeyframe() {
    final keys = activeLayer?.frames.keys.where((f) => f < _project.length);
    final prev = keys?.where((f) => f < _frame).lastOrNull;
    if (prev != null) goFrame(prev);
  }

  /// Playback advances without clearing state that matters for editing.
  void setPlaybackFrame(int f) {
    _frame = f.clamp(0, _project.length - 1);
    notifyListeners();
  }

  void setActive(int id, {bool syncSwitch = true}) {
    if (_project.byId(id) == null) return;
    if (_activeId != id) selection = {};
    _activeId = id;
    if (syncSwitch) _syncSwitchPick(id);
    notifyListeners();
  }

  /// Arrow up/down through the visible tree.
  void navLayer(int dir) {
    final rows = _project.visibleTree();
    final i = rows.indexWhere((r) => r.node.id == _activeId);
    final j = i + dir;
    if (i < 0 || j < 0 || j >= rows.length) return;
    setActive(rows[j].node.id);
  }

  void _syncSwitchPick(int id) {
    final node = _project.byId(id);
    if (node == null) return;
    final parent = _project.parentOf(node);
    if (parent == null || !parent.isSwitch) return;
    if (_project.switchChild(parent, _frame) == id) return;
    setSwitch(parent.id, _frame, id);
  }

  void _followSwitch() {
    final node = activeNode;
    if (node == null) return;
    final parent = _project.parentOf(node);
    if (parent == null || !parent.isSwitch) return;
    final pick = _project.switchChild(parent, _frame);
    if (pick != null && pick != node.id) _activeId = pick;
  }

  // ───────────────────────────── frame content ─────────────────────────────

  ResolvedFrame? resolved(DrawLayer l, [int? f]) => resolver.resolve(l, f ?? _frame);

  /// The drawing shown for the active layer at the playhead.
  Drawing get activeDrawing {
    final l = activeLayer;
    if (l == null) return Drawing.empty;
    return resolved(l)?.drawing ?? Drawing.empty;
  }

  bool get activeLocked {
    final l = activeNode;
    return l == null || l.locked;
  }

  /// Guards an edit on the active layer; returns it, or null (with a
  /// toast) if it cannot be edited.
  DrawLayer? editableLayer({bool vectorOnly = true}) {
    final l = activeLayer;
    if (l == null) return null;
    if (l.locked) {
      notice('Layer is locked');
      return null;
    }
    if (vectorOnly && l.isImage) return null;
    if (_project.isHiddenBySwitch(l, _frame)) {
      notice('Layer hidden by switch — click its visibility dot to show it on this frame');
      return null;
    }
    return l;
  }

  /// Writes the active layer's drawing following keyframe semantics:
  /// editing a held frame edits its source key; editing a tween/loop
  /// frame creates a new key; no key yet creates one here.
  /// Does not record history — call [checkpoint] first.
  void writeActiveDrawing(Drawing d, {int? layerId}) {
    final l = _project.drawLayer(layerId ?? _activeId);
    if (l == null) return;
    final res = resolved(l);
    final target = (res != null && !res.isDerived) ? res.keyFrame : _frame;
    if (res != null &&
        res.isDerived &&
        !l.frames.containsKey(_frame) &&
        identical(d, res.drawing)) {
      return;
    }
    _project = _project.replaceLayer(l.withFrame(target, d));
    _dirty = true;
    notifyListeners();
  }

  /// Convenience: checkpoint + transform the active drawing.
  bool editActiveDrawing(Drawing Function(Drawing d) f, {bool record = true}) {
    final l = editableLayer();
    if (l == null) return false;
    final cur = activeDrawing;
    final next = f(cur);
    if (identical(next, cur)) return false;
    if (record) checkpoint();
    writeActiveDrawing(next);
    return true;
  }

  // ───────────────────────────── keyframe ops ─────────────────────────────

  SplayTreeMap<int, V> _shift<V>(Map<int, V> m, int from, int to, int by) {
    // Moves keys in [from, to] by `by`, keeping others.
    final out = SplayTreeMap<int, V>();
    m.forEach((k, v) {
      if (k >= from && k <= to) {
        out[k + by] = v;
      } else {
        out[k] = v;
      }
    });
    return out;
  }

  Set<int> _shiftSet(Set<int> s, int from, int to, int by) => {
    for (final k in s) (k >= from && k <= to) ? k + by : k,
  };

  /// F5 (blank) / F6 (duplicate).
  void addKeyframe({required bool duplicate}) {
    final l = editableLayer(vectorOnly: false);
    if (l == null) return;
    checkpoint();
    final data = duplicate ? (resolved(l)?.drawing ?? Drawing.empty) : Drawing.empty;
    var layer = l;
    var length = _project.length;
    var target = _frame;
    if (layer.frames.containsKey(_frame)) {
      target = _frame + 1;
      if (layer.frames.containsKey(target)) {
        var e = target;
        while (layer.frames.containsKey(e)) {
          e++;
        }
        if (e >= length) length = e + 1;
        layer = layer.copyWith(
          frames: _shift(layer.frames, target, e - 1, 1),
          loops: _shift(layer.loops, target, e - 1, 1),
          tweens: _shiftSet(layer.tweens, target, e - 1, 1),
        );
      } else if (target >= length) {
        length = target + 1;
      }
      final loops = Map<int, LoopConfig>.of(layer.loops)..remove(target);
      final tweens = Set<int>.of(layer.tweens)..remove(target);
      layer = layer.copyWith(loops: loops, tweens: tweens);
    }
    layer = layer.withFrame(target, data);
    _project = _project.replaceLayer(layer).copyWith(length: length);
    _frame = target;
    selection = {};
    notifyListeners();
  }

  /// Shift+F5 / Delete keyframe at the playhead (draw track).
  void deleteKeyframe({int? frame, int? layerId}) {
    final l = _project.drawLayer(layerId ?? _activeId);
    final f = frame ?? _frame;
    if (l == null) return;
    if (l.locked) {
      notice('Layer is locked');
      return;
    }
    if (!l.frames.containsKey(f)) return;
    checkpoint();
    final loops = Map<int, LoopConfig>.of(l.loops)..remove(f);
    final tweens = Set<int>.of(l.tweens)..remove(f);
    _project = _project.replaceLayer(l.withFrame(f, null).copyWith(loops: loops, tweens: tweens));
    selection = {};
    notifyListeners();
  }

  void deleteTransformKey(int layerId, int f) {
    final l = _project.drawLayer(layerId);
    if (l == null || !l.transforms.containsKey(f)) return;
    if (l.locked) return notice('Layer is locked');
    checkpoint();
    final t = SplayTreeMap<int, LayerTransform>.of(l.transforms)..remove(f);
    apply(_project.replaceLayer(l.copyWith(transforms: t)), record: false);
  }

  /// Replaces the frame's content with an empty key.
  void clearFrame(int layerId, int f) {
    final l = _project.drawLayer(layerId);
    if (l == null) return;
    if (l.locked) return notice('Layer is locked');
    checkpoint();
    apply(_project.replaceLayer(l.withFrame(f, Drawing.empty)), record: false);
  }

  /// Insert a frame at [f] on the layer, pushing later keys right.
  void insertFrame(int layerId, int f) => _pushPull(layerId, f, 1);

  /// Remove the frame at [f], pulling later keys left.
  void removeFrame(int layerId, int f) => _pushPull(layerId, f, -1);

  void _pushPull(int layerId, int f, int dir) {
    final l = _project.drawLayer(layerId);
    if (l == null) return;
    if (l.locked) return notice('Layer is locked');
    checkpoint();
    var layer = l;
    var length = _project.length;
    if (dir > 0) {
      final last = layer.frames.isEmpty ? f : layer.frames.lastKey()!;
      if (last + 1 >= length && layer.frames.keys.any((k) => k >= f)) length = last + 2;
      layer = layer.copyWith(
        frames: _shift(layer.frames, f, 1 << 30, 1),
        loops: _shift(layer.loops, f, 1 << 30, 1),
        tweens: _shiftSet(layer.tweens, f, 1 << 30, 1),
        transforms: _shift(layer.transforms, f, 1 << 30, 1),
      );
    } else {
      final frames = SplayTreeMap<int, Drawing>.of(layer.frames)..remove(f);
      final loops = Map<int, LoopConfig>.of(layer.loops)..remove(f);
      final tweens = Set<int>.of(layer.tweens)..remove(f);
      final transforms = SplayTreeMap<int, LayerTransform>.of(layer.transforms)..remove(f);
      layer = layer.copyWith(
        frames: _shift(frames, f + 1, 1 << 30, -1),
        loops: _shift(loops, f + 1, 1 << 30, -1),
        tweens: _shiftSet(tweens, f + 1, 1 << 30, -1),
        transforms: _shift(transforms, f + 1, 1 << 30, -1),
      );
    }
    apply(_project.replaceLayer(layer).copyWith(length: length), record: false);
  }

  void toggleTween(int layerId, int f) {
    final l = _project.drawLayer(layerId);
    if (l == null || !l.frames.containsKey(f)) return;
    if (l.locked) return notice('Layer is locked');
    checkpoint();
    final t = Set<int>.of(l.tweens);
    final on = t.add(f);
    if (!on) t.remove(f);
    apply(_project.replaceLayer(l.copyWith(tweens: t)), record: false);
    notice(on ? 'Tweening enabled' : 'Tweening disabled');
  }

  void setLoop(int layerId, int f, LoopConfig? loop) {
    final l = _project.drawLayer(layerId);
    if (l == null) return;
    if (l.locked) return notice('Layer is locked');
    checkpoint();
    final loops = Map<int, LoopConfig>.of(l.loops);
    if (loop == null) {
      loops.remove(f);
    } else {
      loops[f] = loop;
    }
    apply(_project.replaceLayer(l.copyWith(loops: loops)), record: false);
  }

  // ───────────────────────────── clipboard (keys) ─────────────────────────────

  void copyFrame(int layerId, int f, {KeyTrack track = KeyTrack.draw}) {
    final l = _project.drawLayer(layerId);
    if (l == null) return;
    if (track == KeyTrack.transform) {
      _transformClip = _project.layerTransformAt(l, f);
      notice('Transform keyframe copied');
      return;
    }
    _frameClip = resolved(l, f)?.drawing;
    _frameClipSet = true;
    _multiClip = null;
    notice(_frameClip == null || _frameClip!.isEmpty ? 'Blank frame copied' : 'Keyframe copied');
  }

  void pasteFrame(int layerId, int f, {KeyTrack track = KeyTrack.draw}) {
    final l = _project.drawLayer(layerId);
    if (l == null) return;
    if (l.locked) return notice('Layer is locked');
    if (track == KeyTrack.transform) {
      if (_transformClip == null) return;
      checkpoint();
      final t = SplayTreeMap<int, LayerTransform>.of(l.transforms)..[f] = _transformClip!;
      apply(_project.replaceLayer(l.copyWith(transforms: t)), record: false);
      return;
    }
    checkpoint();
    apply(_project.replaceLayer(l.withFrame(f, _frameClip ?? Drawing.empty)), record: false);
    notice('Frame pasted');
  }

  bool get hasKeyClipboard => _multiClip != null || _frameClipSet;

  Object? _keyPayload(TimelineKey k) {
    if (k.track == KeyTrack.camera) return _project.camera[k.frame];
    final l = _project.drawLayer(k.layerId);
    if (l == null) return null;
    return k.track == KeyTrack.transform ? l.transforms[k.frame] : l.frames[k.frame];
  }

  /// Cmd+C with no canvas selection.
  void copyKeys() {
    if (keySelection.isEmpty) {
      final l = activeLayer;
      if (l != null) copyFrame(l.id, _frame);
      return;
    }
    final order = _project.drawablesTopFirst.map((l) => l.id).toList();
    final activeIdx = math.max(0, order.indexOf(_activeId ?? -1));
    final minF = keySelection.map((k) => k.frame).reduce(math.min);
    final nodes = <_ClipNode>[];
    for (final k in keySelection) {
      final p = _keyPayload(k);
      if (p == null) continue;
      final li = k.layerId == null ? 0 : order.indexOf(k.layerId!) - activeIdx;
      nodes.add(_ClipNode(k.frame - minF, li, k.track, p));
    }
    _multiClip = nodes;
    _frameClipSet = false;
    notice('${nodes.length} keyframe${nodes.length == 1 ? '' : 's'} copied');
  }

  void cutKeys() {
    if (keySelection.isEmpty) return;
    copyKeys();
    deleteSelectedKeys(quiet: true);
    notice('${_multiClip?.length ?? 0} keyframes cut');
  }

  void pasteKeys() {
    if (_multiClip == null) {
      final l = activeLayer;
      if (l != null && _frameClipSet) pasteFrame(l.id, _frame);
      return;
    }
    final order = _project.drawablesTopFirst;
    final activeIdx = math.max(0, order.indexWhere((l) => l.id == _activeId));
    checkpoint();
    var p = _project;
    var count = 0;
    for (final n in _multiClip!) {
      final f = _frame + n.frameOffset;
      if (f >= p.length) p = p.copyWith(length: f + 1);
      if (n.track == KeyTrack.camera) {
        p = p.copyWith(camera: SplayTreeMap.of(p.camera)..[f] = n.payload as CameraKey);
        count++;
        continue;
      }
      final idx = activeIdx + n.layerOffset;
      if (idx < 0 || idx >= order.length) continue;
      final l = p.drawLayer(order[idx].id)!;
      if (l.locked) continue;
      if (n.track == KeyTrack.transform) {
        p = p.replaceLayer(
          l.copyWith(transforms: SplayTreeMap.of(l.transforms)..[f] = n.payload as LayerTransform),
        );
      } else {
        p = p.replaceLayer(l.withFrame(f, n.payload as Drawing));
      }
      count++;
    }
    apply(p, record: false);
    if (count > 0) notice('$count keyframe${count == 1 ? '' : 's'} pasted');
  }

  void deleteSelectedKeys({bool quiet = false}) {
    if (keySelection.isEmpty) return;
    checkpoint();
    var p = _project;
    var n = 0;
    for (final k in keySelection) {
      if (k.track == KeyTrack.camera) {
        if (p.camera.containsKey(k.frame)) {
          p = p.copyWith(camera: SplayTreeMap.of(p.camera)..remove(k.frame));
          n++;
        }
        continue;
      }
      final l = p.drawLayer(k.layerId);
      if (l == null || l.locked) continue;
      if (k.track == KeyTrack.transform) {
        if (!l.transforms.containsKey(k.frame)) continue;
        p = p.replaceLayer(l.copyWith(transforms: SplayTreeMap.of(l.transforms)..remove(k.frame)));
      } else {
        if (!l.frames.containsKey(k.frame)) continue;
        p = p.replaceLayer(
          l
              .withFrame(k.frame, null)
              .copyWith(
                loops: Map.of(l.loops)..remove(k.frame),
                tweens: Set.of(l.tweens)..remove(k.frame),
              ),
        );
      }
      n++;
    }
    keySelection = {};
    apply(p, record: false);
    if (!quiet) {
      notice(n > 0 ? '$n keyframe${n == 1 ? '' : 's'} deleted' : 'Target layers are locked');
    }
  }

  /// Validates moving the selected keys by [df] frames and [dl] layer rows
  /// (top-first drawables). Returns null if invalid.
  List<(TimelineKey, TimelineKey)>? planKeyMove(int df, int dl) {
    final order = _project.drawablesTopFirst.map((l) => l.id).toList();
    final moves = <(TimelineKey, TimelineKey)>[];
    final destSet = <TimelineKey>{};
    for (final k in keySelection) {
      final nf = k.frame + df;
      if (nf < 0 || nf >= _project.length) return null;
      int? nl = k.layerId;
      if (k.track == KeyTrack.camera) {
        if (dl != 0) return null;
      } else {
        final i = order.indexOf(k.layerId!) + dl;
        if (i < 0 || i >= order.length) return null;
        nl = order[i];
        final dest = _project.drawLayer(nl)!;
        if (dest.locked || _project.drawLayer(k.layerId)!.locked) return null;
      }
      final to = TimelineKey(nf, nl, k.track);
      if (!keySelection.contains(to) && _keyPayload(to) != null) return null;
      destSet.add(to);
      moves.add((k, to));
    }
    return moves;
  }

  bool moveSelectedKeys(int df, int dl) {
    if (df == 0 && dl == 0) return false;
    final plan = planKeyMove(df, dl);
    if (plan == null) return false;
    checkpoint();
    var p = _project;
    final extracted = <(TimelineKey, Object, LoopConfig?, bool)>[];
    for (final (from, to) in plan) {
      Object? payload;
      LoopConfig? loop;
      var tween = false;
      if (from.track == KeyTrack.camera) {
        payload = p.camera[from.frame];
        p = p.copyWith(camera: SplayTreeMap.of(p.camera)..remove(from.frame));
      } else {
        final l = p.drawLayer(from.layerId)!;
        if (from.track == KeyTrack.transform) {
          payload = l.transforms[from.frame];
          p = p.replaceLayer(
            l.copyWith(transforms: SplayTreeMap.of(l.transforms)..remove(from.frame)),
          );
        } else {
          payload = l.frames[from.frame];
          loop = l.loops[from.frame];
          tween = l.tweens.contains(from.frame);
          p = p.replaceLayer(
            l
                .withFrame(from.frame, null)
                .copyWith(
                  loops: Map.of(l.loops)..remove(from.frame),
                  tweens: Set.of(l.tweens)..remove(from.frame),
                ),
          );
        }
      }
      if (payload != null) extracted.add((to, payload, loop, tween));
    }
    for (final (to, payload, loop, tween) in extracted) {
      if (to.track == KeyTrack.camera) {
        p = p.copyWith(camera: SplayTreeMap.of(p.camera)..[to.frame] = payload as CameraKey);
      } else {
        final l = p.drawLayer(to.layerId)!;
        if (to.track == KeyTrack.transform) {
          p = p.replaceLayer(
            l.copyWith(
              transforms: SplayTreeMap.of(l.transforms)..[to.frame] = payload as LayerTransform,
            ),
          );
        } else {
          final loops = Map<int, LoopConfig>.of(l.loops);
          if (loop != null) loops[to.frame] = loop;
          final tweens = Set<int>.of(l.tweens);
          if (tween) tweens.add(to.frame);
          p = p.replaceLayer(
            l.withFrame(to.frame, payload as Drawing).copyWith(loops: loops, tweens: tweens),
          );
        }
      }
    }
    keySelection = {for (final m in plan) m.$2};
    _frame = (_frame + df).clamp(0, p.length - 1);
    apply(p, record: false);
    return true;
  }

  // ───────────────────────────── layer transform keys ─────────────────────────────

  /// Writes the layer transform key at the playhead (no history).
  void setLayerTransform(int layerId, LayerTransform xf) {
    final l = _project.drawLayer(layerId);
    if (l == null) return;
    update(
      _project.replaceLayer(l.copyWith(transforms: SplayTreeMap.of(l.transforms)..[_frame] = xf)),
    );
  }

  // ───────────────────────────── camera ─────────────────────────────

  void setCameraKey(int f, CameraKey c, {bool record = true}) {
    apply(_project.copyWith(camera: SplayTreeMap.of(_project.camera)..[f] = c), record: record);
  }

  void deleteCameraKey(int f) {
    if (!_project.camera.containsKey(f)) return;
    apply(_project.copyWith(camera: SplayTreeMap.of(_project.camera)..remove(f)));
    notice('Camera key removed');
  }

  void clearCamera() {
    if (_project.camera.isEmpty) return;
    apply(_project.copyWith(camera: SplayTreeMap()));
    notice('All camera keys cleared');
  }

  // ───────────────────────────── layers ─────────────────────────────

  int? _insertParent() {
    final a = activeNode;
    if (a == null) return null;
    return a is FolderNode ? a.id : a.parentId;
  }

  DrawLayer addLayer({String? name, LayerKind kind = LayerKind.vector, String? imageId}) {
    final id = _project.nextId;
    final parent = _insertParent();
    final layer = DrawLayer(
      id: id,
      name: name ?? 'Layer $id',
      layerKind: kind,
      parentId: parent,
      z: _project.nextZ(parent),
      imageId: imageId,
      frames: kind == LayerKind.image ? (SplayTreeMap()..[0] = Drawing.empty) : null,
    );
    apply(_project.copyWith(layers: [..._project.layers, layer], nextId: id + 1));
    _activeId = id;
    selection = {};
    notifyListeners();
    return layer;
  }

  FolderNode addFolder({bool switcher = false}) {
    final id = _project.nextId;
    final parent = _insertParent();
    final f = FolderNode(
      id: id,
      name: switcher ? 'Switch $id' : 'Folder $id',
      parentId: parent,
      z: _project.nextZ(parent),
      folderKind: switcher ? FolderKind.switcher : FolderKind.group,
    );
    apply(_project.copyWith(layers: [..._project.layers, f], nextId: id + 1));
    _activeId = id;
    notifyListeners();
    return f;
  }

  void deleteNode(int id) {
    final node = _project.byId(id);
    if (node == null) return;
    if (node is DrawLayer && _project.drawables.length <= 1) {
      notice('Need at least one layer');
      return;
    }
    var layers = <LayerNode>[];
    if (node is FolderNode) {
      // Children move up to the folder's parent, keeping their order.
      final siblings = _project.childrenOf(node.parentId);
      final kids = _project.childrenOf(node.id);
      final ordered = <LayerNode>[];
      for (final s in siblings) {
        if (s.id == node.id) {
          ordered.addAll(kids);
        } else {
          ordered.add(s);
        }
      }
      final newZ = {for (var i = 0; i < ordered.length; i++) ordered[i].id: i};
      for (final l in _project.layers) {
        if (l.id == id) continue;
        if (newZ.containsKey(l.id)) {
          layers.add(l.withBase(parentId: () => node.parentId, z: newZ[l.id]));
        } else {
          layers.add(l);
        }
      }
    } else {
      layers = [
        for (final l in _project.layers)
          if (l.id != id) l,
      ];
    }
    apply(_project.copyWith(layers: layers));
    if (_activeId == id) {
      _activeId = _firstDrawableId();
      notifyListeners();
    }
  }

  void duplicateNode(int id) {
    final node = _project.byId(id);
    if (node == null) return;
    var nextId = _project.nextId;
    final idMap = <int, int>{};
    final added = <LayerNode>[];
    void dup(LayerNode n, int? parent, bool top) {
      final nid = nextId++;
      idMap[n.id] = nid;
      final name = top ? '${n.name} copy' : n.name;
      if (n is FolderNode) {
        added.add(
          FolderNode(
            id: nid,
            name: name,
            parentId: parent,
            visible: n.visible,
            opacity: n.opacity,
            z: n.z,
            colorTag: n.colorTag,
            locked: n.locked,
            folderKind: n.folderKind,
            switchKeys: n.switchKeys,
            expanded: n.expanded,
          ),
        );
        for (final c in _project.childrenOf(n.id)) {
          dup(c, nid, false);
        }
      } else if (n is DrawLayer) {
        added.add(n.copyWith(id: nid, name: name, parentId: () => parent));
      }
    }

    dup(node, node.parentId, true);
    // Remap switch keys inside the copied subtree.
    final fixed = [
      for (final n in added)
        n is FolderNode && n.switchKeys.isNotEmpty
            ? n.copyWith(
                switchKeys: {
                  for (final e in n.switchKeys.entries) e.key: idMap[e.value] ?? e.value,
                },
              )
            : n,
    ];
    // Place the copy directly above the original.
    final siblings = _project.childrenOf(node.parentId);
    final ordered = <int>[];
    for (final s in siblings) {
      ordered.add(s.id);
      if (s.id == id) ordered.add(idMap[id]!);
    }
    final z = {for (var i = 0; i < ordered.length; i++) ordered[i]: i};
    final layers = [
      for (final l in [..._project.layers, ...fixed])
        z.containsKey(l.id) ? l.withBase(z: z[l.id]) : l,
    ];
    apply(_project.copyWith(layers: layers, nextId: nextId));
    _activeId = idMap[id];
    notifyListeners();
  }

  void updateNode(int id, LayerNode Function(LayerNode n) f, {bool record = true}) {
    final n = _project.byId(id);
    if (n == null) return;
    apply(_project.replaceLayer(f(n)), record: record);
  }

  void toggleVisibility(int id) {
    final n = _project.byId(id);
    if (n == null) return;
    final parent = _project.parentOf(n);
    if (n is DrawLayer && parent != null && parent.isSwitch) {
      setSwitch(parent.id, _frame, id);
      _activeId = id;
      notifyListeners();
      return;
    }
    updateNode(id, (n) => n.withBase(visible: !n.visible));
  }

  void setSwitch(int folderId, int frame, int childId) {
    final f = _project.byId(folderId);
    if (f is! FolderNode) return;
    apply(_project.replaceLayer(f.copyWith(switchKeys: {...f.switchKeys, frame: childId})));
  }

  void deleteSwitchKey(int folderId, int frame) {
    final f = _project.byId(folderId);
    if (f is! FolderNode || !f.switchKeys.containsKey(frame)) return;
    apply(_project.replaceLayer(f.copyWith(switchKeys: Map.of(f.switchKeys)..remove(frame))));
  }

  /// Drag-and-drop reorder in the layers panel.
  /// [position]: -1 = above target, 0 = inside folder, 1 = below target.
  bool moveNode(int dragId, int targetId, int position) {
    final drag = _project.byId(dragId);
    final target = _project.byId(targetId);
    if (drag == null || target == null || dragId == targetId) return false;
    if (position == 0 && target is! FolderNode) position = 1;
    if (_project.isDescendant(target, dragId)) return false;
    final newParent = position == 0 ? target.id : target.parentId;
    final siblings = _project.childrenOf(newParent).reversed.where((s) => s.id != dragId).toList();
    var insertAt = 0;
    if (position != 0) {
      final ti = siblings.indexWhere((s) => s.id == targetId);
      insertAt = position < 0 ? ti : ti + 1;
    }
    siblings.insert(insertAt.clamp(0, siblings.length), drag);
    final n = siblings.length;
    final z = {for (var i = 0; i < n; i++) siblings[i].id: n - 1 - i};
    final layers = [
      for (final l in _project.layers)
        if (l.id == dragId)
          l.withBase(parentId: () => newParent, z: z[l.id])
        else if (z.containsKey(l.id))
          l.withBase(z: z[l.id])
        else
          l,
    ];
    apply(_project.copyWith(layers: layers));
    _activeId = dragId;
    notifyListeners();
    return true;
  }

  // ───────────────────────────── project settings ─────────────────────────────

  void setTiming({int? fps, int? length}) {
    final nf = (fps ?? _project.fps).clamp(1, 60);
    final nl = math.max(1, length ?? _project.length);
    if (nf == _project.fps && nl == _project.length) return;
    apply(_project.copyWith(fps: nf, length: nl));
  }

  void setCanvasSize(int w, int h) {
    w = w.clamp(1, 16384);
    h = h.clamp(1, 16384);
    if (w == _project.width && h == _project.height) return;
    apply(
      _project.copyWith(
        width: w,
        height: h,
        brush: _project.brush.copyWith(symmetryHPos: () => null, symmetryVPos: () => null),
      ),
    );
  }

  /// Brush/assist settings are document state but not worth an undo step
  /// each (sliders); they still mark the document dirty.
  void setBrush(BrushSettings b) {
    _project = _project.copyWith(brush: b);
    _dirty = true;
    notifyListeners();
  }

  void setOnions(List<OnionRule> rules) {
    _project = _project.copyWith(onions: List.unmodifiable(rules));
    _dirty = true;
    notifyListeners();
  }

  void setAudio(Asset? audio) => apply(_project.copyWith(audio: () => audio));

  void setAudioVolume(double v) {
    _project = _project.copyWith(audioVolume: v.clamp(0, 1));
    _dirty = true;
    notifyListeners();
  }

  void addAsset(Asset a) {
    _project = _project.copyWith(assets: {..._project.assets, a.id: a});
    notifyListeners();
  }

  /// Generic notify for transient UI state (selection etc.).
  void touch() => notifyListeners();
}
