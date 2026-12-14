import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/geometry/vec.dart';
import '../../core/model/project.dart';
import '../../core/model/resolve.dart';
import '../../core/util/color.dart';
import '../../editor/editor.dart';
import '../../editor/tool.dart';
import '../../editor/view_transform.dart';
import '../../render/scene.dart';
import '../../render/shape_painter.dart';
import 'multi_touch.dart';

/// The drawing surface: renders the scene under the editor view and routes
/// pointer input to the active tool or to view navigation.
class CanvasView extends StatefulWidget {
  const CanvasView({
    super.key,
    required this.editor,
    required this.renderer,
    this.dark = false,
    this.onUndo,
    this.onRedo,
  });

  final Editor editor;
  final SceneRenderer renderer;
  final bool dark;

  /// Two- and three-finger taps (touch screens).
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;

  @override
  State<CanvasView> createState() => _CanvasViewState();
}

enum _Nav { none, pan, zoom, rotate, anchoredZoom }

class _CanvasViewState extends State<CanvasView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  _Nav _nav = _Nav.none;
  int? _toolPointer;
  Offset _lastNav = Offset.zero;
  Offset _anchorScreen = Offset.zero;
  Vec _anchorStage = Vec.zero;
  double _lastPanZoomScale = 1;
  DateTime _lastDown = DateTime.fromMillisecondsSinceEpoch(0);
  Offset _lastDownPos = Offset.zero;
  int _clicks = 1;
  MouseCursor _cursor = SystemMouseCursors.basic;

  /// Finger navigation; once an Apple Pencil has drawn, single fingers
  /// navigate too (palm rejection), as in iPad drawing apps.
  final _touch = MultiTouch();
  bool _pencilSeen = false;
  bool _toolIsTouch = false;

  static bool _isTouch(PointerEvent e) => e.kind == PointerDeviceKind.touch;

  Editor get editor => widget.editor;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(editor.tick);
    editor.addListener(_onEditor);
    editor.overlayTick.addListener(_onEditor);
    widget.renderer.onGrainReady = () => mounted ? setState(() {}) : null;
  }

  @override
  void didUpdateWidget(CanvasView old) {
    super.didUpdateWidget(old);
    if (old.editor != editor) {
      old.editor.removeListener(_onEditor);
      editor.addListener(_onEditor);
    }
  }

  void _onEditor() {
    if (editor.playing && !_ticker.isActive) {
      _ticker.start();
    } else if (!editor.playing && _ticker.isActive) {
      _ticker.stop();
    }
    final c = editor.activeTool?.cursor ?? SystemMouseCursors.basic;
    if (c != _cursor || editor.eyedropper != null) setState(() => _cursor = c);
  }

  @override
  void dispose() {
    editor.removeListener(_onEditor);
    editor.overlayTick.removeListener(_onEditor);
    _ticker.dispose();
    super.dispose();
  }

  ToolPointer _ptr(PointerEvent e, {int clicks = 1}) {
    final k = HardwareKeyboard.instance;
    final isPen = e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus;
    var pressure = 1.0;
    if (isPen) {
      final range = e.pressureMax - e.pressureMin;
      pressure = range > 0 ? ((e.pressure - e.pressureMin) / range).clamp(0.0, 1.0) : e.pressure;
      if (pressure == 0) pressure = 1;
    }
    return ToolPointer(
      stage: editor.view.toStage(e.localPosition),
      screen: e.localPosition,
      pressure: pressure,
      isPen: isPen,
      shift: k.isShiftPressed,
      alt: k.isAltPressed,
      meta: k.isMetaPressed || k.isControlPressed,
      clickCount: clicks,
    );
  }

  bool _isPanButton(PointerEvent e) =>
      e.buttons & kSecondaryMouseButton != 0 || e.buttons & kSecondaryStylusButton != 0;

  _Nav _navFor(PointerEvent e) {
    final k = HardwareKeyboard.instance;
    if (e.buttons & kMiddleMouseButton != 0) return _Nav.anchoredZoom;
    if (_isPanButton(e)) {
      if (k.isShiftPressed) return _Nav.zoom;
      if (k.isControlPressed || k.isMetaPressed) return _Nav.rotate;
      return _Nav.pan;
    }
    if (e.buttons & kPrimaryButton != 0 && (k.isMetaPressed || k.isControlPressed)) {
      // Cmd/Ctrl+left drag zooms — except for tools that use Cmd-click.
      final t = editor.tool;
      if (t != ToolId.select && t != ToolId.lasso) return _Nav.anchoredZoom;
    }
    switch (editor.tool) {
      case ToolId.pan:
        return _Nav.pan;
      case ToolId.rotateView:
        return _Nav.rotate;
      default:
        return _Nav.none;
    }
  }

  /// Samples the rendered canvas colour under [screen] (eyedropper).
  Future<Rgba> _sample(Offset screen) async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.translate(-screen.dx, -screen.dy);
    c.drawColor(widget.dark ? const Color(0xFF1E1E1E) : const Color(0xFFE8E8EA), BlendMode.src);
    _ScenePainter(editor, widget.renderer, widget.dark).paint(c, editor.view.viewport);
    final img = await rec.endRecording().toImage(1, 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    final b = data!.buffer.asUint8List();
    return Rgba(b[0] / 255, b[1] / 255, b[2] / 255);
  }

  /// Routes a finger to navigation; true if it was consumed.
  bool _touchDown(PointerDownEvent e) {
    _touch.add(e.pointer, e.localPosition);
    if (_touch.active) return true;
    if (_touch.count >= 2) {
      // A second finger turns a finger stroke into navigation.
      if (_toolPointer != null && _toolIsTouch) {
        editor.activeTool?.cancel();
        _toolPointer = null;
        editor.repaintOverlay();
      }
      _touch.begin(DateTime.now());
      return true;
    }
    if (_pencilSeen && editor.eyedropper == null) {
      _touch.begin(DateTime.now());
      return true;
    }
    return false;
  }

  void _onDown(PointerDownEvent e) {
    editor.canvasPresses++;
    if (e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus) {
      _pencilSeen = true;
    }
    if (_isTouch(e) && _touchDown(e)) return;
    final pick = editor.eyedropper;
    if (pick != null) {
      editor.cancelEyedropper();
      if (e.buttons & kPrimaryButton != 0) {
        _sample(e.localPosition).then(pick);
      }
      return;
    }
    final nav = _navFor(e);
    if (nav != _Nav.none) {
      _nav = nav;
      _lastNav = e.localPosition;
      _anchorScreen = e.localPosition;
      _anchorStage = editor.view.toStage(e.localPosition);
      return;
    }
    if (e.buttons & kPrimaryButton == 0 || _toolPointer != null) return;
    final now = DateTime.now();
    if (now.difference(_lastDown).inMilliseconds < 400 &&
        (e.localPosition - _lastDownPos).distance < 6) {
      _clicks++;
    } else {
      _clicks = 1;
    }
    _lastDown = now;
    _lastDownPos = e.localPosition;
    _toolPointer = e.pointer;
    _toolIsTouch = _isTouch(e);
    editor.activeTool?.onDown(_ptr(e, clicks: _clicks));
    editor.repaintOverlay();
  }

  void _onMove(PointerMoveEvent e) {
    if (_isTouch(e)) {
      if (_touch.active) {
        final v = _touch.move(e.pointer, e.localPosition, editor.view);
        if (v != null) editor.view = v;
        return;
      }
      _touch.update(e.pointer, e.localPosition);
    }
    editor.hoverStage = editor.view.toStage(e.localPosition);
    if (_nav != _Nav.none) {
      _navigate(e.localPosition);
      return;
    }
    if (e.pointer != _toolPointer) return;
    editor.activeTool?.onDrag(_ptr(e, clicks: _clicks));
    editor.repaintOverlay();
  }

  void _navigate(Offset pos) {
    final v = editor.view;
    final d = pos - _lastNav;
    switch (_nav) {
      case _Nav.pan:
        editor.view = v.panBy(d);
      case _Nav.zoom:
        editor.view = v.zoomAt(
          Offset(v.viewport.width / 2, v.viewport.height / 2),
          1 - d.dy * 0.006,
        );
      case _Nav.anchoredZoom:
        final f = 1 + (d.dx - d.dy) * 0.006;
        final z = v.copyWith(zoom: v.zoom * f);
        // Keep the initial stage point under the initial screen point.
        final drift = z.toStage(_anchorScreen) - _anchorStage;
        editor.view = z.copyWith(center: z.center - drift);
      case _Nav.rotate:
        final c = Offset(v.viewport.width / 2, v.viewport.height / 2);
        final a0 = math.atan2(_lastNav.dy - c.dy, _lastNav.dx - c.dx);
        final a1 = math.atan2(pos.dy - c.dy, pos.dx - c.dx);
        var delta = (a1 - a0) * 180 / math.pi;
        if (delta > 180) delta -= 360;
        if (delta < -180) delta += 360;
        editor.view = v.rotateBy(delta);
      case _Nav.none:
        break;
    }
    _lastNav = pos;
  }

  void _onUp(PointerEvent e) {
    if (_isTouch(e)) {
      final navigating = _touch.active;
      final tap = _touch.remove(e.pointer, DateTime.now());
      if (navigating) {
        switch (tap) {
          case TouchTap.undo:
            widget.onUndo?.call();
          case TouchTap.redo:
            widget.onRedo?.call();
          case TouchTap.none:
            break;
        }
        return;
      }
    }
    if (_nav != _Nav.none) {
      _nav = _Nav.none;
      return;
    }
    if (e.pointer != _toolPointer) return;
    _toolPointer = null;
    if (e is PointerCancelEvent) {
      editor.activeTool?.cancel();
    } else {
      editor.activeTool?.onUp(_ptr(e, clicks: _clicks));
    }
    editor.repaintOverlay();
  }

  void _onHover(PointerHoverEvent e) {
    editor.hoverStage = editor.view.toStage(e.localPosition);
    editor.activeTool?.onHover(_ptr(e));
    editor.repaintOverlay();
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      GestureBinding.instance.pointerSignalResolver.register(e, (ev) {
        final s = ev as PointerScrollEvent;
        final dy = s.scrollDelta.dy;
        if (dy == 0) return;
        // Mouse wheels send large discrete deltas; trackpads small ones.
        final factor = dy.abs() >= 40 ? (dy > 0 ? 0.9 : 1.1) : math.pow(1.0025, -dy).toDouble();
        editor.view = editor.view.zoomAt(s.localPosition, factor);
      });
    } else if (e is PointerScaleEvent) {
      editor.view = editor.view.zoomAt(e.localPosition, e.scale);
    }
  }

  // Trackpad: two-finger pan, pinch zoom, rotate.
  void _onPanZoomStart(PointerPanZoomStartEvent e) {
    _lastPanZoomScale = 1;
  }

  void _onPanZoomUpdate(PointerPanZoomUpdateEvent e) {
    var v = editor.view.panBy(e.localPanDelta);
    if (e.scale != _lastPanZoomScale) {
      v = v.zoomAt(e.localPosition, e.scale / _lastPanZoomScale);
      _lastPanZoomScale = e.scale;
    }
    editor.view = v;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        editor.setViewport(Size(c.maxWidth, c.maxHeight));
        return MouseRegion(
          onExit: (_) {
            editor.activeTool?.onExit();
            editor.repaintOverlay();
          },
          cursor: editor.eyedropper != null
              ? SystemMouseCursors.precise
              : _nav == _Nav.pan
              ? SystemMouseCursors.grabbing
              : _cursor,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _onDown,
            onPointerMove: _onMove,
            onPointerUp: _onUp,
            onPointerCancel: _onUp,
            onPointerHover: _onHover,
            onPointerSignal: _onSignal,
            onPointerPanZoomStart: _onPanZoomStart,
            onPointerPanZoomUpdate: _onPanZoomUpdate,
            child: ClipRect(
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  editor,
                  editor.overlayTick,
                  widget.renderer.images,
                  widget.renderer.brushes,
                ]),
                builder: (context, _) => CustomPaint(
                  size: Size.infinite,
                  painter: _ScenePainter(editor, widget.renderer, widget.dark),
                  foregroundPainter: _OverlayPainter(editor, widget.dark),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.editor, this.renderer, this.dark)
    : project = editor.project,
      frame = editor.doc.frame,
      view = editor.view;

  final Editor editor;
  final SceneRenderer renderer;
  final bool dark;
  final Project project;
  final int frame;
  final ViewTransform view;

  @override
  void paint(Canvas canvas, Size size) {
    final p = project;
    final prefs = editor.prefs;
    canvas.save();
    canvas.transform(affineStorage(view.matrix));
    final camRect = p.cameraRectMatrix(frame);
    final corners =
        [
          Vec.zero,
          Vec(p.width.toDouble(), 0),
          Vec(p.width.toDouble(), p.height.toDouble()),
          Vec(0, p.height.toDouble()),
        ].map((v) {
          final q = camRect.apply(v);
          return Offset(q.x, q.y);
        }).toList();
    final paper = Path()..addPolygon(corners, true);
    // Soft drop shadow under the paper.
    canvas.drawShadow(paper, const Color(0xFF000000), 6 / view.zoom, false);
    if (prefs.transparentBackground) _checker(canvas, paper, p);
    renderer.paint(
      canvas,
      p,
      frame,
      SceneOptions(
        playing: editor.playing,
        activeLayerId: editor.doc.activeId,
        background: prefs.canvasBackground,
        transparent: prefs.transparentBackground,
      ),
    );
    canvas.restore();
  }

  void _checker(Canvas canvas, Path paper, Project p) {
    canvas.save();
    canvas.clipPath(paper);
    canvas.drawPath(paper, Paint()..color = const Color(0xFFFFFFFF));
    final cell = 8 / view.zoom;
    final grey = Paint()..color = const Color(0xFFE3E3E3);
    final b = paper.getBounds();
    for (var y = b.top, row = 0; y < b.bottom; y += cell, row++) {
      for (var x = b.left + (row.isOdd ? cell : 0); x < b.right; x += cell * 2) {
        canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), grey);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) => true;
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter(this.editor, this.dark);

  final Editor editor;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final p = editor.project;
    final f = editor.doc.frame;
    final view = editor.view;
    final z = view.zoom;
    final camRect = p.cameraRectMatrix(f);

    canvas.save();
    canvas.transform(affineStorage(view.matrix));
    // Dashed paper border (screen-constant).
    final border = [
      Vec.zero,
      Vec(p.width.toDouble(), 0),
      Vec(p.width.toDouble(), p.height.toDouble()),
      Vec(0, p.height.toDouble()),
    ].map(camRect.apply).toList();
    _dashedPolygon(
      canvas,
      border,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 / z
        ..color = const Color(0xFFBBBBBB),
      5 / z,
      3 / z,
    );

    if (!editor.playing) {
      canvas.save();
      canvas.transform(affineStorage(camRect));
      _guides(canvas, p, z * p.cameraAt(f).zoom);
      canvas.restore();
    }

    // Camera frame indicator when camera keys exist and another tool is active.
    if (p.camera.isNotEmpty && editor.tool != ToolId.camera) {
      final c = p.cameraAt(f);
      final hw = p.width / c.zoom / 2, hh = p.height / c.zoom / 2;
      final rot = c.rotation * math.pi / 180;
      final center = Vec(c.x, c.y);
      final pts = [
        Vec(-hw, -hh),
        Vec(hw, -hh),
        Vec(hw, hh),
        Vec(-hw, hh),
      ].map((v) => center + v.rotate(rot)).toList();
      _dashedPolygon(
        canvas,
        pts,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2 / z
          ..color = const Color(0xFFFF3366),
        8 / z,
        5 / z,
      );
    }
    canvas.restore();

    editor.activeTool?.paintOverlay(canvas, size);
  }

  void _guides(Canvas canvas, Project p, double z) {
    final b = p.brush;
    final alpha = math.max(0.02, b.guideOpacity / 100);
    final w = p.width.toDouble(), h = p.height.toDouble();
    if (b.showGrid) {
      var gs = math.max(4, b.gridSize).toDouble();
      while (gs * z < 4 && gs < w) {
        gs *= 2;
      }
      final paint = Paint()
        ..strokeWidth = 0.5 / z
        ..color = dark
            ? Color.fromRGBO(255, 255, 255, 0.12 * alpha)
            : Color.fromRGBO(0, 0, 0, 0.15 * alpha);
      for (var x = gs; x < w; x += gs) {
        canvas.drawLine(Offset(x, 0), Offset(x, h), paint);
      }
      for (var y = gs; y < h; y += gs) {
        canvas.drawLine(Offset(0, y), Offset(w, y), paint);
      }
    }
    if (b.showSafeZone) {
      for (final (f, label, color) in [
        (0.93, 'Action Safe', const Color(0xFFE56C00)),
        (0.80, 'Title Safe', const Color(0xFFDA2A00)),
      ]) {
        final r = Rect.fromCenter(center: Offset(w / 2, h / 2), width: w * f, height: h * f);
        _dashedPolygon(
          canvas,
          [Vec(r.left, r.top), Vec(r.right, r.top), Vec(r.right, r.bottom), Vec(r.left, r.bottom)],
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1 / z
            ..color = color.withValues(alpha: alpha * 0.7),
          6 / z,
          4 / z,
        );
        _label(
          canvas,
          label,
          Offset(r.left + 4 / z, r.top + 2 / z),
          9 / z,
          color.withValues(alpha: alpha * 0.8),
        );
      }
    }
    if (b.showCenter) {
      final c = Color.fromRGBO(77, 153, 255, alpha * 0.7);
      final paint = Paint()
        ..strokeWidth = 1 / z
        ..color = c;
      canvas.drawLine(Offset(w / 2 - 20 / z, h / 2), Offset(w / 2 + 20 / z, h / 2), paint);
      canvas.drawLine(Offset(w / 2, h / 2 - 20 / z), Offset(w / 2, h / 2 + 20 / z), paint);
      final thirds = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5 / z
        ..color = Color.fromRGBO(77, 153, 255, alpha * 0.25);
      for (final x in [w / 3, 2 * w / 3]) {
        _dashedPolygon(canvas, [Vec(x, 0), Vec(x, h)], thirds, 8 / z, 6 / z, closed: false);
      }
      for (final y in [h / 3, 2 * h / 3]) {
        _dashedPolygon(canvas, [Vec(0, y), Vec(w, y)], thirds, 8 / z, 6 / z, closed: false);
      }
    }
    final sym = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / z
      ..color = Color.fromRGBO(255, 102, 153, alpha * 0.6);
    if (b.symmetryH) {
      final x = b.symmetryHPos ?? w / 2;
      _dashedPolygon(canvas, [Vec(x, 0), Vec(x, h)], sym, 8 / z, 4 / z, closed: false);
    }
    if (b.symmetryV) {
      final y = b.symmetryVPos ?? h / 2;
      _dashedPolygon(canvas, [Vec(0, y), Vec(w, y)], sym, 8 / z, 4 / z, closed: false);
    }
  }

  void _label(Canvas canvas, String text, Offset at, double size, Color color) {
    final pb = ui.ParagraphBuilder(ui.ParagraphStyle(fontSize: size))
      ..pushStyle(ui.TextStyle(color: color))
      ..addText(text);
    final para = pb.build()..layout(const ui.ParagraphConstraints(width: 400));
    canvas.drawParagraph(para, at);
  }

  static void _dashedPolygon(
    Canvas canvas,
    List<Vec> pts,
    Paint paint,
    double dash,
    double gap, {
    bool closed = true,
  }) {
    final n = closed ? pts.length : pts.length - 1;
    for (var i = 0; i < n; i++) {
      final a = pts[i], b = pts[(i + 1) % pts.length];
      final len = a.distanceTo(b);
      if (len == 0) continue;
      final dir = (b - a) / len;
      for (var d = 0.0; d < len; d += dash + gap) {
        final e = math.min(d + dash, len);
        final p0 = a + dir * d, p1 = a + dir * e;
        canvas.drawLine(Offset(p0.x, p0.y), Offset(p1.x, p1.y), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_OverlayPainter old) => true;
}
