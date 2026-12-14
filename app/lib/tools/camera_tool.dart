import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../core/geometry/bezier.dart';
import '../core/geometry/vec.dart';
import '../core/model/project.dart';
import '../core/model/resolve.dart';
import '../editor/tool.dart';
import 'tool_base.dart';

const cameraColor = Color(0xFFFF3366);

/// Camera frame geometry in stage space for a camera key.
class CameraRect {
  CameraRect(this.cam, double w, double h) : hw = w / cam.zoom / 2, hh = h / cam.zoom / 2;

  final CameraKey cam;
  final double hw, hh;

  Vec get center => Vec(cam.x, cam.y);
  double get rad => cam.rotation * math.pi / 180;

  Vec _local(double x, double y) => Vec(x, y).rotate(rad) + center;

  /// TL, TR, BR, BL.
  List<Vec> get corners => [_local(-hw, -hh), _local(hw, -hh), _local(hw, hh), _local(-hw, hh)];

  Vec get topMid => _local(0, -hh);

  /// Rotation handle: [offset] (stage units) beyond the top edge, outward.
  Vec rotateHandle(double offset) {
    final dir = (topMid - center).normalize();
    return topMid + dir * offset;
  }
}

enum _CamAction { none, pan, scale, rotate }

/// Camera tool (spec B §11, C §4.4): edit the camera key at the playhead
/// by dragging the camera frame (pan), its corners (aspect-locked scale
/// anchored at the opposite corner) or its rotation handle (Shift snaps
/// 15°).
class CameraTool extends BaseTool {
  CameraTool(super.editor);

  @override
  ToolId get id => ToolId.camera;

  MouseCursor _cursor = SystemMouseCursors.basic;

  @override
  MouseCursor get cursor => _cursor;

  _CamAction _action = _CamAction.none;
  Vec _start = Vec.zero;
  CameraKey _origCam = const CameraKey(x: 0, y: 0);
  late CameraRect _origRect;
  Vec _anchor = Vec.zero;
  double _origDist = 0;
  double _startAngle = 0;

  CameraRect get _rect =>
      CameraRect(project.cameraAt(doc.frame), project.width.toDouble(), project.height.toDouble());

  /// Hit test: rotate handle, then corners (last → first), then body.
  (_CamAction, int)? _hit(ToolPointer p) {
    final r = _rect;
    final rot = screenOf(r.rotateHandle(28 / zoom));
    if ((p.screen - rot).distance <= 8) return (_CamAction.rotate, -1);
    final cs = r.corners;
    for (var i = cs.length - 1; i >= 0; i--) {
      final c = screenOf(cs[i]);
      if ((p.screen.dx - c.dx).abs() <= 6 && (p.screen.dy - c.dy).abs() <= 6) {
        return (_CamAction.scale, i);
      }
    }
    if (polygonWinding(cs, p.stage) != 0) return (_CamAction.pan, -1);
    return null;
  }

  @override
  void onDown(ToolPointer p) {
    _action = _CamAction.none;
    final h = _hit(p);
    if (h == null) return;
    beginGesture();
    _action = h.$1;
    _start = p.stage;
    _origCam = project.cameraAt(doc.frame);
    _origRect = _rect;
    if (_action == _CamAction.scale) {
      final cs = _origRect.corners;
      final drag = cs[h.$2];
      _anchor = cs[(h.$2 + 2) % 4];
      _origDist = (drag - _anchor).length;
    } else if (_action == _CamAction.rotate) {
      _startAngle = _deg(p.stage - _origRect.center);
    }
  }

  static double _deg(Vec v) => v.angle * 180 / math.pi;

  @override
  void onDrag(ToolPointer p) {
    if (_action == _CamAction.none) return;
    final w = project.width.toDouble();
    final CameraKey next;
    switch (_action) {
      case _CamAction.pan:
        final c = _origRect.center + (p.stage - _start);
        next = _origCam.copyWith(x: c.x, y: c.y);
      case _CamAction.scale:
        final s = _origDist > 0.01
            ? ((p.stage - _anchor).length / _origDist).clamp(0.05, 20.0)
            : 1.0;
        final hw = _origRect.hw * s;
        final c = _anchor + (_origRect.center - _anchor) * s;
        next = _origCam.copyWith(x: c.x, y: c.y, zoom: math.max(0.05, w / (2 * hw)));
      case _CamAction.rotate:
        var delta = _deg(p.stage - _origRect.center) - _startAngle;
        if (p.shift) delta = (delta / 15).round() * 15.0;
        next = _origCam.copyWith(rotation: _origCam.rotation + delta);
      case _CamAction.none:
        return;
    }
    ensureCheckpoint();
    doc.setCameraKey(doc.frame, next, record: false);
    editor.repaintOverlay();
  }

  @override
  void onUp(ToolPointer p) {
    _action = _CamAction.none;
    editor.repaintOverlay();
  }

  @override
  void onHover(ToolPointer p) {
    final h = _hit(p);
    final MouseCursor c = switch (h?.$1) {
      _CamAction.pan => SystemMouseCursors.move,
      _CamAction.rotate => SystemMouseCursors.precise,
      _CamAction.scale =>
        h!.$2.isEven
            ? SystemMouseCursors.resizeUpLeftDownRight
            : SystemMouseCursors.resizeUpRightDownLeft,
      _ => SystemMouseCursors.basic,
    };
    if (c != _cursor) {
      _cursor = c;
      editor.repaintOverlay();
    }
  }

  @override
  void cancel() => _action = _CamAction.none;

  @override
  void paintOverlay(Canvas canvas, Size size) {
    final r = _rect;
    final cs = [for (final c in r.corners) screenOf(c)];
    final path = Path()..addPolygon(cs, true);
    canvas.drawPath(path, fillPaint(cameraColor.withValues(alpha: 0.02)));
    canvas.drawPath(path, strokePaint(cameraColor, 2));
    final ctr = screenOf(r.center);
    final cross = strokePaint(cameraColor.withValues(alpha: 0.6), 1);
    canvas.drawLine(ctr - const Offset(10, 0), ctr + const Offset(10, 0), cross);
    canvas.drawLine(ctr - const Offset(0, 10), ctr + const Offset(0, 10), cross);
    final angle = r.rad + editor.view.rotation * math.pi / 180;
    for (final c in cs) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(angle);
      final sq = Rect.fromCenter(center: Offset.zero, width: 8, height: 8);
      canvas.drawRect(sq, fillPaint(const Color(0xFFFFFFFF)));
      canvas.drawRect(sq, strokePaint(cameraColor, 1.5));
      canvas.restore();
    }
    final top = screenOf(r.topMid);
    final rot = screenOf(r.rotateHandle(28 / zoom));
    canvas.drawLine(top, rot, strokePaint(cameraColor, 1));
    canvas.drawCircle(rot, 6, fillPaint(cameraColor));
    canvas.drawCircle(rot, 6, strokePaint(const Color(0xFFFFFFFF), 1));

    final cam = r.cam;
    final def = project.defaultCamera;
    final nonDefault =
        (cam.x - def.x).abs() > 0.5 ||
        (cam.y - def.y).abs() > 0.5 ||
        (cam.zoom - 1).abs() > 0.01 ||
        cam.rotation.abs() > 0.1;
    if (nonDefault && !editor.playing) {
      final tp = TextPainter(
        text: TextSpan(
          text: '${(cam.zoom * 100).round()}% ${cam.rotation.toStringAsFixed(1)}°',
          style: const TextStyle(color: cameraColor, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, cs[0] + Offset(6, -6 - tp.height));
    }
  }
}
