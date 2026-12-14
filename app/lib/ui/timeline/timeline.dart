import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import '../../core/document/document.dart';
import '../../core/model/layer.dart';
import '../../core/model/project.dart';
import '../../core/model/resolve.dart';
import '../../core/model/tree.dart';
import '../../editor/editor.dart';
import '../layers/tag_colors.dart';
import 'context_menu.dart';
import 'loop_dialog.dart';

/// Timeline geometry (spec §2.1).
const double kCellW = 18;
const double kRowH = 24;
const double kRulerH = 16;
const double kOnionH = 22;
const double kAudioH = 24;
const double kStickyH = kRulerH + kOnionH + kAudioH;
const double kTimelineHeaderH = 30;
const double kHScrollH = 10;

/// Port of the original `wheelNotches` (spec §3.6): large deltas map to
/// whole notches directly, small (trackpad) deltas accumulate per 100 px.
/// [deltaMode] 0 = pixels, 1 = lines (×40), 2 = pages (×800).
({double acc, int notches}) wheelNotches(double acc, double deltaY, {int deltaMode = 0}) {
  final dy = deltaY * (deltaMode == 1 ? 40 : (deltaMode == 2 ? 800 : 1));
  const th = 100.0;
  if (dy.abs() >= th) return (acc: 0, notches: dy.sign.toInt() * (dy.abs() / th).round());
  var a = acc + dy;
  var n = 0;
  while (a >= th) {
    a -= th;
    n++;
  }
  while (a <= -th) {
    a += th;
    n--;
  }
  return (acc: a, notches: n);
}

enum TimelineRowKind { camera, folder, draw, transform }

/// One row of the timeline grid.
class TimelineRow {
  const TimelineRow(this.kind, {this.node, this.depth = 0});
  final TimelineRowKind kind;
  final LayerNode? node;
  final int depth;

  int? get layerId => node?.id;
  bool get isKeyRow => kind != TimelineRowKind.folder;

  KeyTrack? get track => switch (kind) {
    TimelineRowKind.camera => KeyTrack.camera,
    TimelineRowKind.draw => KeyTrack.draw,
    TimelineRowKind.transform => KeyTrack.transform,
    TimelineRowKind.folder => null,
  };
}

/// Builds the grid rows: camera, then the visible tree (layers get a draw
/// row plus a transform sub-row).
List<TimelineRow> buildTimelineRows(Project p) => [
  const TimelineRow(TimelineRowKind.camera),
  for (final r in p.visibleTree())
    if (r.node is FolderNode)
      TimelineRow(TimelineRowKind.folder, node: r.node, depth: r.depth)
    else ...[
      TimelineRow(TimelineRowKind.draw, node: r.node, depth: r.depth),
      TimelineRow(TimelineRowKind.transform, node: r.node, depth: r.depth),
    ],
];

bool _hasKey(Project p, TimelineKey k) {
  switch (k.track) {
    case KeyTrack.camera:
      return p.camera.containsKey(k.frame);
    case KeyTrack.draw:
      return p.drawLayer(k.layerId)?.frames.containsKey(k.frame) ?? false;
    case KeyTrack.transform:
      return p.drawLayer(k.layerId)?.transforms.containsKey(k.frame) ?? false;
  }
}

/// Theme-derived timeline colours (spec §2.1 light/dark values).
class TimelineColors {
  TimelineColors._({
    required this.dark,
    required this.accent,
    required this.success,
    required this.orange,
    required this.warning,
    required this.bg,
    required this.bgDark,
    required this.bgHover,
    required this.bgActive,
    required this.grid,
    required this.text,
    required this.textDim,
  });

  factory TimelineColors.of(BuildContext context) {
    final t = MacosTheme.of(context);
    final dark = t.brightness == Brightness.dark;
    return TimelineColors._(
      dark: dark,
      accent: t.primaryColor,
      success: dark ? const Color(0xFF34D058) : const Color(0xFF1E9938),
      orange: dark ? const Color(0xFFFF9640) : const Color(0xFFE56C00),
      warning: dark ? const Color(0xFFFF5C38) : const Color(0xFFDA2A00),
      bg: dark ? const Color(0xFF242426) : const Color(0xFFFFFFFF),
      bgDark: dark ? const Color(0xFF1A1A1C) : const Color(0xFFFFFFFF),
      bgHover: dark ? const Color(0xFF2C2C2E) : const Color(0xFFF3F3F5),
      bgActive: dark ? const Color(0xFF3A4B66) : const Color(0xFFD5E3F7),
      grid: dark ? const Color(0x1FFFFFFF) : const Color(0x17000000),
      text: dark ? const Color(0xFFE5E5E7) : const Color(0xFF1D1D1F),
      textDim: dark ? const Color(0x99E5E5E7) : const Color(0x991D1D1F),
    );
  }

  final bool dark;
  final Color accent, success, orange, warning;
  final Color bg, bgDark, bgHover, bgActive, grid, text, textDim;
  static const camera = Color(0xFFFF3366);

  /// Match the canvas onion tints (Moho: past red, future green).
  static const onionPast = Color(0xFFFF453A);
  static const onionFuture = Color(0xFF30D158);
}

enum _Gesture { none, keyPending, keyDrag, marqueePending, marquee, scrub, onionPending, onionDrag }

/// The timeline: transport header, sticky ruler / onion / audio rows,
/// camera row and one row per visible tree entry.
class TimelinePanel extends StatefulWidget {
  const TimelinePanel({super.key, required this.editor, this.labelWidth = 150});

  final Editor editor;

  /// Width of the left label column.
  final double labelWidth;

  @override
  State<TimelinePanel> createState() => _TimelinePanelState();
}

class _TimelinePanelState extends State<TimelinePanel> {
  double _h = 0; // horizontal scroll (px)
  double _v = 0; // vertical scroll (px)
  Size _gridSize = Size.zero;
  int _lastFrame = -1;
  double _wheelAcc = 0;

  // Gesture state (grid + sticky header).
  _Gesture _g = _Gesture.none;
  Offset _downPos = Offset.zero; // grid-content coordinates
  Offset _curPos = Offset.zero;
  int _downRow = -1;
  int _downFrame = 0;
  TimelineKey? _downKey;
  Set<TimelineKey> _baseSel = {};
  bool _downShift = false;
  int _onionIndex = -1;
  // Drag-move preview.
  int _dragRow = -1;
  int _dragFrame = 0;
  List<(TimelineKey, TimelineKey)>? _plan;
  bool _dragValid = false;

  // Audio peaks cache.
  List<double> _peaks = const [];
  Object? _peaksKey;

  final _fpsCtl = TextEditingController();
  final _lenCtl = TextEditingController();
  final _fpsFocus = FocusNode();
  final _lenFocus = FocusNode();

  Editor get ed => widget.editor;
  Document get doc => ed.doc;
  Project get project => doc.project;

  @override
  void initState() {
    super.initState();
    ed.addListener(_onEditor);
    _syncFields();
    _lastFrame = doc.frame;
  }

  @override
  void didUpdateWidget(TimelinePanel old) {
    super.didUpdateWidget(old);
    if (old.editor != widget.editor) {
      old.editor.removeListener(_onEditor);
      ed.addListener(_onEditor);
    }
  }

  @override
  void dispose() {
    ed.removeListener(_onEditor);
    _fpsCtl.dispose();
    _lenCtl.dispose();
    _fpsFocus.dispose();
    _lenFocus.dispose();
    super.dispose();
  }

  void _syncFields() {
    if (!_fpsFocus.hasFocus) _fpsCtl.text = '${project.fps}';
    if (!_lenFocus.hasFocus) _lenCtl.text = '${project.length}';
  }

  Object? _sig;

  void _onEditor() {
    if (!mounted) return;
    // The editor also notifies for canvas view / tool changes; only rebuild
    // when something the timeline shows has changed.
    final sig = (
      project,
      doc.frame,
      doc.activeId,
      doc.keySelection,
      doc.keySelection.length,
      ed.playing,
      ed.audio?.loaded,
    );
    if (sig == _sig) return;
    _sig = sig;
    _syncFields();
    if (doc.frame != _lastFrame) {
      _lastFrame = doc.frame;
      _autoScroll();
    }
    setState(() {});
  }

  /// Spec §2.1 auto-scroll rule.
  void _autoScroll() {
    final w = _gridSize.width;
    if (w <= 0) return;
    final x = doc.frame * kCellW;
    if (x + kCellW > _h + w) {
      _h = x - 36;
    } else if (x < _h) {
      _h = math.max(0, x - 36);
    }
    _clampScroll();
  }

  // ───────────────────────────── geometry ─────────────────────────────

  List<double> get _audioPeaks {
    final a = ed.audio;
    if (a == null || !a.loaded) return const [];
    final key = (project.fps, project.audio, a.duration);
    if (key != _peaksKey) {
      _peaksKey = key;
      _peaks = a.peaks(project.fps);
    }
    return _peaks;
  }

  int get _displayMax => math.max(project.length, _audioPeaks.length);

  double get _contentW => _displayMax * kCellW + kCellW * 4;

  void _clampScroll([List<TimelineRow>? rows]) {
    final r = rows ?? buildTimelineRows(project);
    final maxH = math.max(0.0, _contentW - _gridSize.width);
    final maxV = math.max(0.0, r.length * kRowH - (_gridSize.height - kStickyH - kHScrollH));
    _h = _h.clamp(0.0, maxH);
    _v = _v.clamp(0.0, maxV);
  }

  int _frameAtX(double contentX) => (contentX / kCellW).floor();

  // ───────────────────────────── actions ─────────────────────────────

  void _go(int f) {
    doc.goFrame(f);
    ed.scrubAudio();
  }

  TimelineKey? _keyAt(List<TimelineRow> rows, int r, int f) {
    if (r < 0 || r >= rows.length || f < 0 || f >= project.length) return null;
    final row = rows[r];
    final track = row.track;
    if (track == null) return null;
    final k = TimelineKey(f, track == KeyTrack.camera ? null : row.layerId, track);
    return _hasKey(project, k) ? k : null;
  }

  int _rowOfKey(List<TimelineRow> rows, TimelineKey k) => rows.indexWhere(
    (r) => r.track == k.track && (k.track == KeyTrack.camera || r.layerId == k.layerId),
  );

  Set<TimelineKey> _keysIn(List<TimelineRow> rows, int r0, int r1, int f0, int f1) {
    final out = <TimelineKey>{};
    final lo = math.max(0, math.min(r0, r1)), hi = math.min(rows.length - 1, math.max(r0, r1));
    final a = math.max(0, math.min(f0, f1));
    final b = math.min(project.length - 1, math.max(f0, f1));
    for (var r = lo; r <= hi; r++) {
      final row = rows[r];
      Iterable<int> keys;
      switch (row.kind) {
        case TimelineRowKind.folder:
          continue;
        case TimelineRowKind.camera:
          keys = project.camera.keys;
        case TimelineRowKind.draw:
          keys = (row.node as DrawLayer).frames.keys;
        case TimelineRowKind.transform:
          keys = (row.node as DrawLayer).transforms.keys;
      }
      for (final f in keys) {
        if (f >= a && f <= b) {
          out.add(
            TimelineKey(f, row.kind == TimelineRowKind.camera ? null : row.layerId, row.track!),
          );
        }
      }
    }
    return out;
  }

  void _setSelection(Set<TimelineKey> s) {
    doc.keySelection = s;
    doc.touch();
  }

  void _rangeSelect(List<TimelineRow> rows, int r, int f) {
    final anchor = doc.keySelection.last;
    final ar = _rowOfKey(rows, anchor);
    if (ar < 0) return;
    _setSelection({...doc.keySelection, ..._keysIn(rows, ar, r, anchor.frame, f)});
  }

  // ───────────────────────────── grid pointer handling ─────────────────────────────

  bool get _cmd =>
      HardwareKeyboard.instance.isMetaPressed || HardwareKeyboard.instance.isControlPressed;
  bool get _shift => HardwareKeyboard.instance.isShiftPressed;

  Offset _toContent(Offset local) => Offset(local.dx + _h, local.dy + _v);

  void _gridDown(PointerDownEvent e, List<TimelineRow> rows) {
    final c = _toContent(e.localPosition);
    final r = (c.dy / kRowH).floor();
    final f = _frameAtX(c.dx);
    if (e.buttons & kSecondaryMouseButton != 0) {
      _gridContextMenu(e.position, rows, r, f);
      return;
    }
    if (e.buttons & kPrimaryMouseButton == 0) return;
    if (r < 0 || r >= rows.length) {
      _g = _Gesture.marqueePending;
      _downPos = c;
      _curPos = c;
      _downRow = r;
      _downFrame = f;
      _downKey = null;
      _downShift = _shift;
      _baseSel = (_shift || _cmd) ? {...doc.keySelection} : {};
      if (!_shift && !_cmd && doc.keySelection.isNotEmpty) _setSelection({});
      return;
    }
    final row = rows[r];
    final key = _keyAt(rows, r, f);
    _downPos = c;
    _curPos = c;
    _downRow = r;
    _downFrame = f;
    _downKey = key;
    _downShift = _shift;
    if (row.kind == TimelineRowKind.folder) {
      final folder = row.node as FolderNode;
      if (folder.isSwitch && folder.switchKeys.containsKey(f)) {
        _go(f);
        _g = _Gesture.none;
        return;
      }
    }
    if (key != null) {
      if (_cmd) {
        final s = {...doc.keySelection};
        if (!s.remove(key)) s.add(key);
        _setSelection(s);
        _g = _Gesture.none;
        return;
      }
      if (_shift && doc.keySelection.isNotEmpty) {
        _rangeSelect(rows, r, f);
        _g = _Gesture.none;
        return;
      }
      if (!doc.keySelection.contains(key)) _setSelection({key});
      _g = _Gesture.keyPending;
      return;
    }
    _baseSel = (_shift || _cmd) ? {...doc.keySelection} : {};
    if (!_shift && !_cmd && doc.keySelection.isNotEmpty) _setSelection({});
    _g = _Gesture.marqueePending;
  }

  void _gridMove(PointerMoveEvent e, List<TimelineRow> rows) {
    final c = _toContent(e.localPosition);
    _curPos = c;
    final d = c - _downPos;
    switch (_g) {
      case _Gesture.keyPending:
        if (d.dx.abs() + d.dy.abs() > 4) {
          _g = _Gesture.keyDrag;
          _updateDrag(rows);
        }
      case _Gesture.keyDrag:
        _updateDrag(rows);
      case _Gesture.marqueePending:
        if (d.dx.abs() > 4 || d.dy.abs() > 4) {
          _g = _Gesture.marquee;
          _updateMarquee(rows);
        }
      case _Gesture.marquee:
        _updateMarquee(rows);
      default:
        return;
    }
    setState(() {});
  }

  void _updateMarquee(List<TimelineRow> rows) {
    final top = math.min(_downPos.dy, _curPos.dy), bottom = math.max(_downPos.dy, _curPos.dy);
    final r0 = (top / kRowH).floor(), r1 = ((bottom - 0.001) / kRowH).floor();
    final f0 = _frameAtX(math.min(_downPos.dx, _curPos.dx));
    final f1 = _frameAtX(math.max(_downPos.dx, _curPos.dx));
    final next = {..._baseSel, ..._keysIn(rows, r0, r1, f0, f1)};
    if (next.length != doc.keySelection.length || !next.containsAll(doc.keySelection)) {
      _setSelection(next);
    }
  }

  /// Computes the drag-move target and validity (spec §2.10).
  void _updateDrag(List<TimelineRow> rows) {
    final k = _downKey!;
    final r = (_curPos.dy / kRowH).floor();
    final f = _frameAtX(_curPos.dx);
    _dragRow = r;
    _dragFrame = f;
    _plan = null;
    _dragValid = false;
    if (r < 0 || r >= rows.length) return;
    final row = rows[r];
    if (row.track != k.track) return;
    final df = f - k.frame;
    var dl = 0;
    if (k.track != KeyTrack.camera) {
      final order = project.drawablesTopFirst.map((l) => l.id).toList();
      final si = order.indexOf(k.layerId!), ti = order.indexOf(row.layerId!);
      if (si < 0 || ti < 0) return;
      dl = ti - si;
    }
    _plan = doc.planKeyMove(df, dl);
    _dragValid = _plan != null;
  }

  void _gridUp(PointerUpEvent e, List<TimelineRow> rows) {
    switch (_g) {
      case _Gesture.keyPending:
        _setSelection({_downKey!});
        _go(_downFrame);
      case _Gesture.keyDrag:
        final k = _downKey!;
        if (_dragValid && _dragRow >= 0) {
          final row = rows[_dragRow];
          final df = _dragFrame - k.frame;
          var dl = 0;
          if (k.track != KeyTrack.camera) {
            final order = project.drawablesTopFirst.map((l) => l.id).toList();
            dl = order.indexOf(row.layerId!) - order.indexOf(k.layerId!);
          }
          if ((df != 0 || dl != 0) && doc.moveSelectedKeys(df, dl)) {
            doc.goFrame(_dragFrame);
          }
        }
      case _Gesture.marqueePending:
        if (_downShift && doc.keySelection.isNotEmpty && _downRow >= 0 && _downRow < rows.length) {
          _rangeSelect(rows, _downRow, _downFrame);
        } else if (!_downShift && !_cmd) {
          if (doc.keySelection.isNotEmpty) _setSelection({});
          if (_downFrame >= 0) _go(_downFrame);
        }
      default:
        break;
    }
    _g = _Gesture.none;
    _plan = null;
    _downKey = null;
    setState(() {});
  }

  void _gridCancel() {
    _g = _Gesture.none;
    _plan = null;
    setState(() {});
  }

  void _onSignal(PointerSignalEvent e, {bool overOnion = false, double localX = 0}) {
    if (e is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (ev) {
      final s = ev as PointerScrollEvent;
      if (overOnion) {
        final i = _onionAt(localX);
        if (i >= 0) {
          _fadeOnion(i, s.scrollDelta.dy < 0 ? 5 : -5);
          return;
        }
      }
      if (_shift) {
        setState(() {
          // Shift+wheel: vertical scroll (some mice report it as dx).
          _v += s.scrollDelta.dy != 0 ? s.scrollDelta.dy : s.scrollDelta.dx;
          _clampScroll();
        });
        return;
      }
      if (s.scrollDelta.dx.abs() > s.scrollDelta.dy.abs()) {
        setState(() {
          _h += s.scrollDelta.dx;
          _clampScroll();
        });
        return;
      }
      if (ed.playing) return;
      final dy = s.scrollDelta.dy;
      int n;
      if (dy.abs() >= 10) {
        // A discrete mouse-wheel tick: one notch = one frame.
        n = dy.sign.toInt();
        _wheelAcc = 0;
      } else {
        final w = wheelNotches(_wheelAcc, dy);
        _wheelAcc = w.acc;
        n = w.notches;
      }
      if (n != 0) _go(doc.frame + n);
    });
  }

  void _onPanZoom(PointerPanZoomUpdateEvent e) {
    // Trackpad: horizontal pan scrolls, vertical pan scrubs (per 100 px).
    final d = e.panDelta;
    if (_shift) {
      setState(() {
        _v -= d.dy;
        _clampScroll();
      });
      return;
    }
    if (d.dx.abs() > d.dy.abs()) {
      setState(() {
        _h -= d.dx;
        _clampScroll();
      });
      return;
    }
    if (ed.playing) return;
    final w = wheelNotches(_wheelAcc, -d.dy);
    _wheelAcc = w.acc;
    if (w.notches != 0) _go(doc.frame + w.notches);
  }

  // ───────────────────────────── context menus ─────────────────────────────

  void _gridContextMenu(Offset global, List<TimelineRow> rows, int r, int f) {
    if (r < 0 || r >= rows.length || f < 0 || f >= project.length) return;
    final row = rows[r];
    switch (row.kind) {
      case TimelineRowKind.camera:
        doc.goFrame(f);
        _cameraMenu(global, f);
      case TimelineRowKind.folder:
        final folder = row.node as FolderNode;
        if (folder.isSwitch && folder.switchKeys.containsKey(f)) {
          doc.deleteSwitchKey(folder.id, f);
        }
      case TimelineRowKind.draw:
      case TimelineRowKind.transform:
        doc.goFrame(f);
        _frameMenu(global, row, f);
    }
  }

  void _cameraMenu(Offset global, int f) {
    showNativeContextMenu(context, global, [
      MenuEntry('Set Camera Key', () {
        doc.setCameraKey(f, project.cameraAt(f));
        doc.notice('Camera key set at frame ${f + 1}');
      }),
      MenuEntry(
        'Delete Camera Key',
        () => doc.deleteCameraKey(f),
        enabled: project.camera.containsKey(f),
      ),
      const MenuEntry.divider(),
      MenuEntry('Reset to Default', () {
        doc.setCameraKey(f, project.defaultCamera);
        doc.notice('Camera reset at frame ${f + 1}');
      }),
      MenuEntry(
        'Clear All Camera Keys',
        doc.clearCamera,
        enabled: project.camera.isNotEmpty,
        color: TimelineColors.of(context).warning,
      ),
    ]);
  }

  void _frameMenu(Offset global, TimelineRow row, int f) {
    final layer = row.node as DrawLayer;
    final id = layer.id;
    final isDraw = row.kind == TimelineRowKind.draw;
    final hasKey = layer.frames.containsKey(f);
    final track = isDraw ? KeyTrack.draw : KeyTrack.transform;
    final c = TimelineColors.of(context);
    showNativeContextMenu(context, global, [
      MenuEntry('Copy Keyframe', () => doc.copyFrame(id, f, track: track)),
      MenuEntry('Paste Keyframe', () => doc.pasteFrame(id, f, track: track)),
      if (!isDraw || hasKey)
        MenuEntry('Loop Settings…', () => showLoopSettingsDialog(context, doc, id, f)),
      if (isDraw && hasKey)
        MenuEntry('Toggle Tween ⤍', () => doc.toggleTween(id, f), color: c.success),
      const MenuEntry.divider(),
      MenuEntry('Delete Keyframe', () {
        if (layer.locked) return doc.notice('Layer is locked');
        if (isDraw) {
          doc.deleteKeyframe(frame: f, layerId: id);
        } else {
          doc.deleteTransformKey(id, f);
        }
      }),
      if (isDraw) MenuEntry('Clear Frame Content', () => doc.clearFrame(id, f)),
      if (isDraw) ...[
        const MenuEntry.divider(),
        MenuEntry('Insert Frame (Push Right)', () => doc.insertFrame(id, f)),
        MenuEntry('Remove Frame (Pull Left)', () => doc.removeFrame(id, f)),
      ],
    ]);
  }

  // ───────────────────────────── sticky header (ruler/onion/audio) ─────────────────────────────

  List<double> _onionMarkerXs() {
    final len = project.length;
    return [
      for (final o in project.onions)
        (o.targetFrame(doc.frame).clamp(0, math.max(0, len - 1))) * kCellW + kCellW / 2 - _h,
    ];
  }

  int _onionAt(double localX) {
    final xs = _onionMarkerXs();
    for (var i = xs.length - 1; i >= 0; i--) {
      if ((xs[i] - localX).abs() <= 7) return i;
    }
    return -1;
  }

  void _fadeOnion(int i, int by) {
    final rules = [...project.onions];
    rules[i] = rules[i].copyWith(opacity: (rules[i].opacity + by).clamp(1, 100));
    doc.setOnions(rules);
  }

  void _headerDown(PointerDownEvent e) {
    final y = e.localPosition.dy;
    final f = _frameAtX(e.localPosition.dx + _h);
    if (y >= kRulerH && y < kRulerH + kOnionH) {
      final i = _onionAt(e.localPosition.dx);
      if (e.buttons & kSecondaryMouseButton != 0) {
        if (i >= 0) _onionMenu(e.position, i);
        return;
      }
      if (e.buttons & kPrimaryMouseButton == 0) return;
      _g = _Gesture.onionPending;
      _onionIndex = i;
      _downPos = e.localPosition;
      return;
    }
    if (e.buttons & kPrimaryMouseButton == 0) return;
    // Ruler / audio row: click or drag to scrub.
    _g = _Gesture.scrub;
    if (f < _displayMax) _go(f);
  }

  void _headerMove(PointerMoveEvent e) {
    final f = _frameAtX(e.localPosition.dx + _h);
    switch (_g) {
      case _Gesture.scrub:
        if (f != doc.frame) _go(f);
      case _Gesture.onionPending:
        if (_onionIndex >= 0 && (e.localPosition.dx - _downPos.dx).abs() > 3) {
          _g = _Gesture.onionDrag;
          _dragOnion(f);
        }
      case _Gesture.onionDrag:
        _dragOnion(f);
      default:
        break;
    }
  }

  void _dragOnion(int f) {
    final int ff = f.clamp(0, math.max(0, project.length - 1)).toInt();
    final rules = [...project.onions];
    final o = rules[_onionIndex];
    final v = o.relative ? ff - doc.frame : ff + 1;
    if (o.relative && v == 0) return;
    if (v == o.value) return;
    rules[_onionIndex] = o.copyWith(value: v);
    doc.setOnions(rules);
  }

  void _headerUp(PointerUpEvent e) {
    if (_g == _Gesture.onionPending && _onionIndex < 0) {
      final int f = _frameAtX(e.localPosition.dx + _h)
          .clamp(0, math.max(0, project.length - 1))
          .toInt();
      if (f == doc.frame) {
        doc.notice('Onion must target a different frame');
      } else if (project.onions.any((o) => o.relative && o.value == f - doc.frame)) {
        doc.notice('Onion skin already exists for that offset');
      } else {
        doc.setOnions([
          ...project.onions,
          OnionRule(relative: true, value: f - doc.frame, opacity: 20),
        ]);
        doc.notice('Onion skin added');
      }
    }
    _g = _Gesture.none;
    _onionIndex = -1;
  }

  void _onionMenu(Offset global, int i) {
    final o = project.onions[i];
    void put(OnionRule n) {
      final rules = [...project.onions];
      rules[i] = n;
      doc.setOnions(rules);
    }

    showNativeContextMenu(context, global, [
      MenuEntry(
        o.above ? 'Show Below Art' : 'Show Above Art',
        () => put(o.copyWith(above: !o.above)),
      ),
      MenuEntry(
        o.relative ? 'Make Absolute' : 'Make Relative',
        () => put(
          o.relative
              ? o.copyWith(relative: false, value: doc.frame + o.value + 1)
              : o.copyWith(relative: true, value: o.value - 1 - doc.frame),
        ),
      ),
      const MenuEntry.divider(),
      MenuEntry('Remove Onion Skin', () => doc.setOnions([...project.onions]..removeAt(i))),
    ]);
  }

  void _toggleOnion() => doc.setBrush(project.brush.copyWith(onion: !project.brush.onion));

  // ───────────────────────────── build ─────────────────────────────

  @override
  Widget build(BuildContext context) {
    final colors = TimelineColors.of(context);
    final rows = buildTimelineRows(project);
    return ColoredBox(
      color: colors.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TimelineHeaderBar(
            editor: ed,
            fpsCtl: _fpsCtl,
            lenCtl: _lenCtl,
            fpsFocus: _fpsFocus,
            lenFocus: _lenFocus,
            onTiming: (fps, len) => doc.setTiming(fps: fps, length: len),
            onStep: (d) => _go(doc.frame + d),
          ),
          Container(height: 1, color: MacosTheme.of(context).dividerColor),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: widget.labelWidth, child: _buildLabels(rows, colors)),
                Container(width: 1, color: MacosTheme.of(context).dividerColor),
                Expanded(child: _buildGrid(rows, colors)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGrid(List<TimelineRow> rows, TimelineColors colors) {
    return LayoutBuilder(
      builder: (context, cons) {
        final size = Size(cons.maxWidth, cons.maxHeight);
        if (size != _gridSize) {
          final first = _gridSize == Size.zero;
          _gridSize = size;
          if (first) _autoScroll();
        }
        _clampScroll(rows);
        final bodyH = math.max(0.0, size.height - kStickyH - kHScrollH);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: kStickyH,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _headerDown,
                onPointerMove: _headerMove,
                onPointerUp: _headerUp,
                onPointerCancel: (_) => _g = _Gesture.none,
                onPointerSignal: (e) => _onSignal(
                  e,
                  overOnion:
                      e.localPosition.dy >= kRulerH && e.localPosition.dy < kRulerH + kOnionH,
                  localX: e.localPosition.dx,
                ),
                child: CustomPaint(
                  key: const ValueKey('timeline-sticky'),
                  painter: _StickyPainter(
                    colors: colors,
                    project: project,
                    frame: doc.frame,
                    h: _h,
                    displayMax: _displayMax,
                    peaks: _audioPeaks,
                  ),
                ),
              ),
            ),
            SizedBox(
              height: bodyH,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => _gridDown(e, rows),
                onPointerMove: (e) => _gridMove(e, rows),
                onPointerUp: (e) => _gridUp(e, rows),
                onPointerCancel: (_) => _gridCancel(),
                onPointerSignal: _onSignal,
                onPointerPanZoomUpdate: _onPanZoom,
                child: ClipRect(
                  child: CustomPaint(
                    key: const ValueKey('timeline-grid'),
                    size: Size.infinite,
                    painter: _GridPainter(
                      colors: colors,
                      project: project,
                      rows: rows,
                      frame: doc.frame,
                      h: _h,
                      v: _v,
                      selection: doc.keySelection,
                      activeId: doc.activeId,
                      dragging: _g == _Gesture.keyDrag,
                      dragPos: _curPos,
                      plan: _plan,
                      dragValid: _dragValid,
                      dragRow: _dragRow,
                      dragFrame: _dragFrame,
                      dragTrack: _downKey?.track,
                      marquee: _g == _Gesture.marquee ? Rect.fromPoints(_downPos, _curPos) : null,
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: kHScrollH, child: _buildHScrollbar(size.width, colors)),
          ],
        );
      },
    );
  }

  Widget _buildHScrollbar(double viewW, TimelineColors colors) {
    final total = _contentW;
    if (total <= viewW || viewW <= 0) return const SizedBox.shrink();
    final thumbW = math.max(24.0, viewW * viewW / total);
    final maxH = total - viewW;
    final x = (viewW - thumbW) * (_h / maxH);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (d) => setState(() {
        _h += d.delta.dx * maxH / math.max(1, viewW - thumbW);
        _clampScroll();
      }),
      onTapDown: (d) => setState(() {
        _h = ((d.localPosition.dx - thumbW / 2) / math.max(1, viewW - thumbW)) * maxH;
        _clampScroll();
      }),
      child: Stack(
        children: [
          Positioned(
            left: x,
            width: thumbW,
            top: 2,
            bottom: 2,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.dark ? const Color(0x55FFFFFF) : const Color(0x44000000),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLabels(List<TimelineRow> rows, TimelineColors colors) {
    final theme = MacosTheme.of(context);
    final small = TextStyle(fontSize: 11, color: colors.text);
    final onionOn = project.brush.onion;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: kRulerH),
        GestureDetector(
          key: const ValueKey('timeline-onion-label'),
          behavior: HitTestBehavior.opaque,
          onTap: _toggleOnion,
          child: SizedBox(
            height: kOnionH,
            child: Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Row(
                children: [
                  Icon(
                    CupertinoIcons.eye,
                    size: 12,
                    color: onionOn ? theme.primaryColor : colors.textDim,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Onion',
                    style: small.copyWith(color: onionOn ? theme.primaryColor : colors.textDim),
                  ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(
          height: kAudioH,
          child: Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Row(
              children: [
                Icon(CupertinoIcons.music_note, size: 12, color: colors.textDim),
                const SizedBox(width: 4),
                Text('Audio', style: small.copyWith(color: colors.textDim)),
              ],
            ),
          ),
        ),
        Expanded(
          child: Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) {
                GestureBinding.instance.pointerSignalResolver.register(e, (ev) {
                  setState(() {
                    _v += (ev as PointerScrollEvent).scrollDelta.dy;
                    _clampScroll(rows);
                  });
                });
              }
            },
            onPointerPanZoomUpdate: (e) => setState(() {
              _v -= e.panDelta.dy;
              _clampScroll(rows);
            }),
            child: ClipRect(
              child: LayoutBuilder(
                builder: (context, cons) {
                  final first = math.max(0, (_v / kRowH).floor());
                  final last = math.min(rows.length - 1, ((_v + cons.maxHeight) / kRowH).ceil());
                  return Stack(
                    children: [
                      for (var i = first; i <= last; i++)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: i * kRowH - _v,
                          height: kRowH,
                          child: _label(rows[i], colors, small),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: kHScrollH),
      ],
    );
  }

  Widget _label(TimelineRow row, TimelineColors colors, TextStyle style) {
    final node = row.node;
    final active = node != null && node.id == doc.activeId && row.kind != TimelineRowKind.transform;
    final tag = tagColor(node?.colorTag);
    Widget content;
    var bg = const Color(0x00000000);
    switch (row.kind) {
      case TimelineRowKind.camera:
        content = Row(
          children: [
            const Icon(CupertinoIcons.videocam, size: 13, color: TimelineColors.camera),
            const SizedBox(width: 4),
            Text('Camera', style: style),
          ],
        );
      case TimelineRowKind.folder:
        final f = node as FolderNode;
        content = Row(
          children: [
            Icon(
              f.isSwitch ? CupertinoIcons.arrow_right_arrow_left : CupertinoIcons.folder,
              size: 12,
              color: colors.textDim,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                f.name,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
      case TimelineRowKind.draw:
        final l = node as DrawLayer;
        content = Row(
          children: [
            if (l.isImage) ...[
              Icon(CupertinoIcons.photo, size: 12, color: colors.textDim),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text(l.name, overflow: TextOverflow.ellipsis, style: style),
            ),
            if (l.locked) Icon(CupertinoIcons.lock_fill, size: 10, color: colors.textDim),
          ],
        );
      case TimelineRowKind.transform:
        bg = colors.bgHover;
        content = Text('↳ Transform', style: style.copyWith(fontSize: 9, color: colors.textDim));
    }
    final indent = row.kind == TimelineRowKind.transform
        ? 20.0 + row.depth * 12
        : 6.0 + row.depth * 12;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: node == null ? null : () => doc.setActive(node.id),
      child: Container(
        decoration: BoxDecoration(
          color: active ? colors.accent.withValues(alpha: 0.18) : bg,
          border: Border(
            left: BorderSide(
              color: row.kind == TimelineRowKind.draw && tag != null
                  ? tag
                  : const Color(0x00000000),
              width: 3,
            ),
            bottom: BorderSide(color: colors.grid, width: 1),
          ),
        ),
        padding: EdgeInsets.only(left: indent, right: 4),
        alignment: Alignment.centerLeft,
        child: content,
      ),
    );
  }
}

// ───────────────────────────── header bar ─────────────────────────────

class _TimelineHeaderBar extends StatelessWidget {
  const _TimelineHeaderBar({
    required this.editor,
    required this.fpsCtl,
    required this.lenCtl,
    required this.fpsFocus,
    required this.lenFocus,
    required this.onTiming,
    required this.onStep,
  });

  final Editor editor;
  final TextEditingController fpsCtl, lenCtl;
  final FocusNode fpsFocus, lenFocus;
  final void Function(int? fps, int? length) onTiming;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final doc = editor.doc;
    final theme = MacosTheme.of(context);
    final textStyle = theme.typography.body.copyWith(fontSize: 12);
    Widget btn(IconData icon, String tip, VoidCallback onTap, {Key? key, Color? color}) =>
        MacosTooltip(
          message: tip,
          child: MacosIconButton(
            key: key,
            icon: MacosIcon(icon, size: 15, color: color ?? theme.typography.body.color),
            boxConstraints: const BoxConstraints(
              minWidth: 26,
              minHeight: 22,
              maxWidth: 30,
              maxHeight: 24,
            ),
            padding: const EdgeInsets.all(3),
            onPressed: onTap,
          ),
        );
    Widget numField(String label, TextEditingController c, FocusNode fn, Key key, bool isFps) =>
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: textStyle),
            const SizedBox(width: 4),
            SizedBox(
              width: 46,
              height: 22,
              child: Focus(
                onFocusChange: (f) {
                  if (!f) _commit(c, isFps);
                },
                child: MacosTextField(
                  key: key,
                  controller: c,
                  focusNode: fn,
                  style: textStyle,
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onSubmitted: (_) => _commit(c, isFps),
                ),
              ),
            ),
          ],
        );
    // Scrolls sideways instead of overflowing when the panel is narrow
    // (iPad portrait with both sidebars open).
    return SizedBox(
      height: kTimelineHeaderH,
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: box.maxWidth),
            child: IntrinsicWidth(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    btn(CupertinoIcons.backward_end_fill, 'Previous Frame (←)', () => onStep(-1)),
                    btn(
                      editor.playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                      editor.playing ? 'Pause (Space)' : 'Play (Space)',
                      editor.togglePlay,
                      key: const ValueKey('timeline-play'),
                    ),
                    btn(CupertinoIcons.forward_end_fill, 'Next Frame (→)', () => onStep(1)),
                    const SizedBox(width: 8),
                    Text(
                      '${doc.frame + 1} / ${doc.project.length}',
                      key: const ValueKey('timeline-frame-display'),
                      style: textStyle.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                    const SizedBox(width: 12),
                    btn(
                      CupertinoIcons.plus_square,
                      'New Frame (F5)',
                      () => doc.addKeyframe(duplicate: false),
                      key: const ValueKey('timeline-new-frame'),
                    ),
                    btn(
                      CupertinoIcons.plus_square_on_square,
                      'Duplicate Frame (F6)',
                      () => doc.addKeyframe(duplicate: true),
                      key: const ValueKey('timeline-dup-frame'),
                    ),
                    btn(
                      CupertinoIcons.minus_square,
                      'Delete Frame (Shift+F5)',
                      () => doc.deleteKeyframe(),
                      key: const ValueKey('timeline-del-frame'),
                    ),
                    const Spacer(),
                    numField('FPS', fpsCtl, fpsFocus, const ValueKey('timeline-fps'), true),
                    const SizedBox(width: 10),
                    numField('Length', lenCtl, lenFocus, const ValueKey('timeline-length'), false),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _commit(TextEditingController c, bool isFps) {
    final v = int.tryParse(c.text.trim());
    final p = editor.doc.project;
    if (isFps) {
      onTiming((v ?? 12).clamp(1, 60), null);
      c.text = '${editor.doc.project.fps}';
    } else {
      onTiming(null, math.max(1, v ?? 24));
      c.text = '${editor.doc.project.length}';
    }
    if (editor.playing &&
        (p.fps != editor.doc.project.fps || p.length != editor.doc.project.length)) {
      editor.stop();
      editor.play();
    }
  }
}

// ───────────────────────────── painters ─────────────────────────────

void _diamond(Canvas c, Offset center, double size, Paint fill, Paint stroke) {
  final r = size / 2 * math.sqrt2;
  final path = Path()
    ..moveTo(center.dx, center.dy - r)
    ..lineTo(center.dx + r, center.dy)
    ..lineTo(center.dx, center.dy + r)
    ..lineTo(center.dx - r, center.dy)
    ..close();
  c.drawPath(path, fill);
  c.drawPath(path, stroke);
}

class _StickyPainter extends CustomPainter {
  _StickyPainter({
    required this.colors,
    required this.project,
    required this.frame,
    required this.h,
    required this.displayMax,
    required this.peaks,
  });

  final TimelineColors colors;
  final Project project;
  final int frame;
  final double h;
  final int displayMax;
  final List<double> peaks;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final len = project.length;
    final f0 = math.max(0, (h / kCellW).floor());
    final f1 = math.min(displayMax - 1, ((h + size.width) / kCellW).ceil());
    final grid = Paint()..color = colors.grid;
    final bgPaint = Paint()..color = colors.bgHover;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, kRulerH), bgPaint);

    // Ruler.
    for (var i = f0; i <= f1; i++) {
      final x = i * kCellW - h;
      canvas.drawRect(Rect.fromLTWH(x + kCellW - 1, 0, 1, kRulerH), grid);
      final dim = i >= len;
      final tc = dim ? colors.textDim.withValues(alpha: 0.4) : colors.textDim;
      if (i % 5 == 0) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${i + 1}',
            style: TextStyle(fontSize: 8, color: tc),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + (kCellW - tp.width) / 2, (kRulerH - tp.height) / 2));
      } else if ((i + 1) % 2 == 0) {
        canvas.drawCircle(Offset(x + kCellW / 2, kRulerH / 2), 1, Paint()..color = tc);
      }
    }
    canvas.drawRect(Rect.fromLTWH(0, kRulerH - 1, size.width, 1), grid);

    // Onion bar.
    final onionTop = kRulerH;
    final onionOn = project.brush.onion;
    canvas.saveLayer(
      Rect.fromLTWH(0, onionTop, size.width, kOnionH),
      Paint()..color = Color.fromRGBO(0, 0, 0, onionOn ? 1 : 0.45),
    );
    canvas.drawRect(
      Rect.fromLTWH(frame * kCellW - h, onionTop, kCellW, kOnionH),
      Paint()..color = const Color.fromRGBO(74, 111, 255, .18),
    );
    for (final o in project.onions) {
      final t = o.targetFrame(frame);
      final oob = t < 0 || t >= len || t == frame;
      final cf = t.clamp(0, math.max(0, len - 1));
      final cx = cf * kCellW + kCellW / 2 - h;
      final opacity = oob ? 0.3 : 0.45 + (o.opacity.clamp(1, 100) / 100) * 0.55;
      final col = (o.isFuture(frame) ? TimelineColors.onionFuture : TimelineColors.onionPast)
          .withValues(alpha: opacity);
      final rect = Rect.fromCenter(
        center: Offset(cx, onionTop + kOnionH / 2),
        width: 14,
        height: 14,
      );
      final rr = o.relative
          ? RRect.fromRectAndRadius(rect, const Radius.circular(4))
          : RRect.fromRectAndRadius(rect, const Radius.circular(7));
      canvas.drawRRect(rr, Paint()..color = col);
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Color.fromRGBO(255, 255, 255, opacity),
      );
      if (o.above) {
        canvas.drawRect(
          Rect.fromLTWH(rect.left + 2, rect.top - 1, rect.width - 4, 3),
          Paint()..color = Color.fromRGBO(255, 255, 255, opacity),
        );
      }
    }
    canvas.restore();
    canvas.drawRect(Rect.fromLTWH(0, kRulerH + kOnionH - 1, size.width, 1), grid);

    // Audio row.
    final aTop = kRulerH + kOnionH;
    canvas.drawRect(
      Rect.fromLTWH(frame * kCellW - h, aTop, kCellW, kAudioH),
      Paint()..color = const Color.fromRGBO(74, 111, 255, .25),
    );
    if (peaks.isNotEmpty) {
      final wave = Paint()..color = colors.accent.withValues(alpha: 0.7);
      final mid = aTop + kAudioH / 2;
      for (var i = f0; i <= math.min(f1, peaks.length - 1); i++) {
        final amp = peaks[i].clamp(0.0, 1.0) * (kAudioH / 2 - 2);
        final x = i * kCellW - h;
        canvas.drawRect(
          Rect.fromLTRB(x + 2, mid - math.max(0.5, amp), x + kCellW - 2, mid + math.max(0.5, amp)),
          wave,
        );
      }
      final endX = peaks.length * kCellW - h;
      canvas.drawRect(Rect.fromLTWH(endX - 1, aTop, 2, kAudioH), Paint()..color = colors.warning);
    }
    canvas.drawRect(Rect.fromLTWH(0, size.height - 1, size.width, 1), grid);

    // Playhead.
    canvas.drawRect(
      Rect.fromLTWH(frame * kCellW + kCellW / 2 - 1 - h, 0, 2, size.height),
      Paint()..color = colors.warning,
    );
  }

  @override
  bool shouldRepaint(_StickyPainter o) =>
      o.project != project ||
      o.frame != frame ||
      o.h != h ||
      o.displayMax != displayMax ||
      o.peaks != peaks ||
      o.colors.dark != colors.dark ||
      o.colors.accent != colors.accent;
}

class _GridPainter extends CustomPainter {
  _GridPainter({
    required this.colors,
    required this.project,
    required this.rows,
    required this.frame,
    required this.h,
    required this.v,
    required this.selection,
    required this.activeId,
    required this.dragging,
    required this.dragPos,
    required this.plan,
    required this.dragValid,
    required this.dragRow,
    required this.dragFrame,
    required this.dragTrack,
    required this.marquee,
  });

  final TimelineColors colors;
  final Project project;
  final List<TimelineRow> rows;
  final int frame;
  final double h, v;
  final Set<TimelineKey> selection;
  final int? activeId;
  final bool dragging;
  final Offset dragPos;
  final List<(TimelineKey, TimelineKey)>? plan;
  final bool dragValid;
  final int dragRow, dragFrame;
  final KeyTrack? dragTrack;
  final Rect? marquee;

  @override
  void paint(Canvas canvas, Size size) {
    final len = project.length;
    final f0 = math.max(0, (h / kCellW).floor());
    final f1 = math.min(len - 1, ((h + size.width) / kCellW).ceil());
    final r0 = math.max(0, (v / kRowH).floor());
    final r1 = math.min(rows.length - 1, ((v + size.height) / kRowH).ceil());
    final grid = Paint()..color = colors.grid;
    final dimBg = Paint()..color = colors.dark ? const Color(0x22000000) : const Color(0x0A000000);

    // Area beyond the timeline length is dimmed.
    final endX = len * kCellW - h;
    if (endX < size.width) {
      canvas.drawRect(Rect.fromLTRB(math.max(0, endX), 0, size.width, size.height), dimBg);
    }

    // Index rows by (layer, track) for drag destination highlight.
    final rowIndex = <(int?, KeyTrack), int>{};
    for (var i = 0; i < rows.length; i++) {
      final t = rows[i].track;
      if (t != null) rowIndex[(rows[i].layerId, t)] = i;
    }

    for (var r = r0; r <= r1; r++) {
      final row = rows[r];
      final top = r * kRowH - v;
      final rowRect = Rect.fromLTWH(0, top, math.max(0, endX), kRowH);
      if (row.kind == TimelineRowKind.transform) {
        canvas.drawRect(rowRect, Paint()..color = colors.bgHover);
      } else if (row.node != null && row.node!.id == activeId && row.kind == TimelineRowKind.draw) {
        canvas.drawRect(rowRect, Paint()..color = colors.accent.withValues(alpha: 0.05));
      }
      // Current frame column.
      if (frame >= f0 && frame <= f1) {
        canvas.drawRect(
          Rect.fromLTWH(frame * kCellW - h, top, kCellW, kRowH - 1),
          Paint()..color = const Color.fromRGBO(74, 111, 255, .15),
        );
      }
      // Grid lines.
      for (var f = f0; f <= f1; f++) {
        canvas.drawRect(Rect.fromLTWH(f * kCellW - h + kCellW - 1, top, 1, kRowH - 1), grid);
      }
      canvas.drawRect(Rect.fromLTWH(0, top + kRowH - 1, size.width, 1), grid);

      switch (row.kind) {
        case TimelineRowKind.camera:
          _paintCamera(canvas, top, f0, f1);
        case TimelineRowKind.folder:
          _paintFolder(canvas, row.node as FolderNode, top, f0, f1);
        case TimelineRowKind.draw:
          _paintDraw(canvas, row.node as DrawLayer, top, f0, f1);
        case TimelineRowKind.transform:
          _paintTransform(canvas, row.node as DrawLayer, top, f0, f1);
      }
    }

    // Drag-move destination highlight.
    if (dragging) {
      if (plan != null) {
        for (final (_, to) in plan!) {
          final ri = rowIndex[(to.track == KeyTrack.camera ? null : to.layerId, to.track)];
          if (ri == null) continue;
          canvas.drawRect(
            Rect.fromLTWH(to.frame * kCellW - h, ri * kRowH - v, kCellW - 1, kRowH - 1),
            Paint()..color = colors.bgActive.withValues(alpha: 0.8),
          );
        }
      } else if (dragRow >= 0 && dragRow < rows.length) {
        canvas.drawRect(
          Rect.fromLTWH(dragFrame * kCellW - h, dragRow * kRowH - v, kCellW - 1, kRowH - 1),
          Paint()..color = const Color.fromRGBO(218, 42, 0, 0.2),
        );
      }
      // Ghost.
      final g = Offset(dragPos.dx - h, dragPos.dy - v);
      _diamond(
        canvas,
        g,
        8 * 1.3,
        Paint()..color = colors.bgDark.withValues(alpha: 0.85),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = (dragValid ? colors.accent : colors.warning),
      );
    }

    // Playhead.
    canvas.drawRect(
      Rect.fromLTWH(frame * kCellW + kCellW / 2 - 1 - h, 0, 2, size.height),
      Paint()..color = colors.warning,
    );

    // Marquee.
    if (marquee != null) {
      final m = marquee!.shift(Offset(-h, -v));
      canvas.drawRect(m, Paint()..color = const Color.fromRGBO(74, 144, 226, .25));
      canvas.drawRect(
        m,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color.fromRGBO(74, 144, 226, .8),
      );
    }
  }

  double _alphaFor(TimelineKey k) => dragging && selection.contains(k) ? 0.2 : 1;

  void _selRing(Canvas canvas, Offset c, double size, {bool square = false}) {
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = colors.accent;
    if (square) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: size + 6, height: size + 6),
          const Radius.circular(2),
        ),
        ring,
      );
    } else {
      _diamond(canvas, c, size + 4, Paint()..color = const Color(0x00000000), ring);
    }
  }

  void _paintCamera(Canvas canvas, double top, int f0, int f1) {
    for (final f in project.camera.keys) {
      if (f < f0 || f > f1) continue;
      final k = TimelineKey(f, null, KeyTrack.camera);
      final a = _alphaFor(k);
      final c = Offset(f * kCellW + kCellW / 2 - h, top + kRowH / 2);
      if (selection.contains(k)) _selRing(canvas, c, 8);
      _diamond(
        canvas,
        c,
        8,
        Paint()..color = colors.bgDark.withValues(alpha: a),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = TimelineColors.camera.withValues(alpha: a),
      );
    }
  }

  void _paintFolder(Canvas canvas, FolderNode f, double top, int f0, int f1) {
    if (!f.isSwitch) return;
    for (final e in f.switchKeys.entries) {
      if (e.key < f0 || e.key > f1) continue;
      final rect = Rect.fromLTWH(e.key * kCellW - h + 5, top + 5, 8, 8);
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(2));
      canvas.drawRRect(rr, Paint()..color = colors.accent);
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xFFFFFFFF),
      );
    }
  }

  void _paintDraw(Canvas canvas, DrawLayer l, double top, int f0, int f1) {
    if (f1 < f0) return;
    // Loop brackets (behind cells).
    final bracket = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = colors.orange;
    l.loops.forEach((k, loop) {
      if (!loop.active || !l.frames.containsKey(k)) return;
      final start = math.max(0, loop.mode == LoopMode.relative ? k - loop.value : loop.value);
      if (k <= start) return;
      final left = start * kCellW + 2 - h;
      final w = (k - start + 1) * kCellW - 4;
      final y = top + 2;
      final path = Path()
        ..moveTo(left, y + 6)
        ..lineTo(left, y + 3)
        ..arcToPoint(Offset(left + 3, y), radius: const Radius.circular(3))
        ..lineTo(left + w - 3, y)
        ..arcToPoint(Offset(left + w, y + 3), radius: const Radius.circular(3))
        ..lineTo(left + w, y + 6);
      canvas.drawPath(path, bracket);
    });

    // Exposure bars.
    int? active = l.frames.lastKeyBefore(f0);
    final bar = Paint()..color = colors.accent.withValues(alpha: 0.35);
    final stripe = Paint()..color = colors.orange.withValues(alpha: 0.6);
    final keys = <int>[];
    for (var f = f0; f <= f1; f++) {
      if (l.frames.containsKey(f)) {
        active = f;
        keys.add(f);
        continue;
      }
      if (active == null) continue;
      final x = f * kCellW - h - kCellW / 2;
      final r = Rect.fromLTWH(x, top + 10, kCellW, 4);
      if (l.loops[active]?.active ?? false) {
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(f * kCellW - h, top, kCellW, kRowH));
        canvas.clipRect(r);
        for (var sx = r.left - 8; sx < r.right + 8; sx += 6) {
          canvas.drawPath(
            Path()
              ..moveTo(sx, r.bottom)
              ..lineTo(sx + 3, r.bottom)
              ..lineTo(sx + 3 + r.height, r.top)
              ..lineTo(sx + r.height, r.top)
              ..close(),
            stripe,
          );
        }
        canvas.restore();
      } else {
        canvas.drawRect(r, bar);
      }
    }

    // Key diamonds.
    for (final f in keys) {
      final k = TimelineKey(f, l.id, KeyTrack.draw);
      final a = _alphaFor(k);
      final tween = l.tweens.contains(f);
      final loop = l.loops[f]?.active ?? false;
      final c = Offset(f * kCellW + kCellW / 2 - h, top + kRowH / 2);
      if (selection.contains(k)) _selRing(canvas, c, 8);
      final stroke = (tween ? colors.success : colors.accent).withValues(alpha: a);
      final fill = (loop ? colors.orange : (tween ? colors.success : colors.bgDark)).withValues(
        alpha: a,
      );
      _diamond(
        canvas,
        c,
        8,
        Paint()..color = fill,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = stroke,
      );
    }
  }

  void _paintTransform(Canvas canvas, DrawLayer l, double top, int f0, int f1) {
    for (final f in l.transforms.keys) {
      if (f < f0 || f > f1) continue;
      final k = TimelineKey(f, l.id, KeyTrack.transform);
      final a = _alphaFor(k);
      final c = Offset(f * kCellW + kCellW / 2 - h, top + kRowH / 2);
      if (selection.contains(k)) _selRing(canvas, c, 6, square: true);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: 6, height: 6),
          const Radius.circular(1),
        ),
        Paint()..color = colors.success.withValues(alpha: a),
      );
    }
  }

  @override
  bool shouldRepaint(_GridPainter o) => true;
}
