import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../editor/view_transform.dart';

/// What a quick multi-finger tap means (iPad drawing-app conventions).
enum TouchTap { none, undo, redo }

/// Finger navigation on the canvas: pinch to zoom, drag to pan, twist to
/// rotate (after a small dead zone, so zooming doesn't tilt the canvas),
/// two-finger tap to undo, three-finger tap to redo.
class MultiTouch {
  /// Rotation starts only after the fingers twist this far (degrees).
  static const rotationDeadZone = 12.0;

  /// A tap must end within this long and move less than [tapSlop].
  static const tapTime = Duration(milliseconds: 300);
  static const tapSlop = 10.0;

  final _points = <int, Offset>{};
  bool _active = false;
  int _maxTouches = 0;
  DateTime _start = DateTime.fromMillisecondsSinceEpoch(0);
  double _travel = 0;
  bool _rotating = false;
  double _twist = 0;
  Offset _centroid = Offset.zero;
  double _spread = 0;
  double _angle = 0;

  /// Fingers currently down (tracked whether or not navigating).
  int get count => _points.length;

  /// A navigation gesture is running; touches belong to it until all lift.
  bool get active => _active;

  /// Whether the current gesture has started rotating.
  bool get rotating => _rotating;

  void add(int pointer, Offset position) {
    _points[pointer] = position;
    if (_active) {
      _maxTouches = math.max(_maxTouches, count);
      _rebase();
    }
  }

  /// Updates a finger that isn't navigating (keeps positions current).
  void update(int pointer, Offset position) {
    if (_points.containsKey(pointer)) _points[pointer] = position;
  }

  /// Starts navigating with the fingers that are down.
  void begin(DateTime now) {
    _active = true;
    _start = now;
    _maxTouches = count;
    _travel = 0;
    _rotating = false;
    _twist = 0;
    _rebase();
  }

  /// Moves a finger; returns the new view while navigating, else null.
  ViewTransform? move(int pointer, Offset position, ViewTransform view) {
    if (!_points.containsKey(pointer)) return null;
    _points[pointer] = position;
    if (!_active) return null;
    final c = _centroidOf();
    var scale = 1.0, degrees = 0.0;
    if (count >= 2) {
      final d = _spreadOf(), a = _angleOf();
      if (_spread > 0 && d > 0) scale = d / _spread;
      var da = (a - _angle) * 180 / math.pi;
      if (da > 180) da -= 360;
      if (da < -180) da += 360;
      _twist += da;
      if (_rotating) {
        degrees = da;
      } else if (_twist.abs() > rotationDeadZone) {
        _rotating = true;
        degrees = _twist;
      }
      _spread = d;
      _angle = a;
    }
    _travel += (c - _centroid).distance + (scale - 1).abs() * 100;
    final next = view.pinch(_centroid, c, scale, degrees);
    _centroid = c;
    return next;
  }

  /// Lifts a finger. When the last finger of a quick, still gesture lifts,
  /// returns the tap it made.
  TouchTap remove(int pointer, DateTime now) {
    _points.remove(pointer);
    if (!_active) return TouchTap.none;
    if (_points.isNotEmpty) {
      _rebase();
      return TouchTap.none;
    }
    _active = false;
    final quick = now.difference(_start) < tapTime && _travel < tapSlop && !_rotating;
    if (!quick) return TouchTap.none;
    return switch (_maxTouches) {
      2 => TouchTap.undo,
      3 => TouchTap.redo,
      _ => TouchTap.none,
    };
  }

  void _rebase() {
    _centroid = _centroidOf();
    _spread = _spreadOf();
    _angle = _angleOf();
  }

  Offset _centroidOf() {
    if (_points.isEmpty) return Offset.zero;
    var sum = Offset.zero;
    for (final p in _points.values) {
      sum += p;
    }
    return sum / _points.length.toDouble();
  }

  double _spreadOf() {
    if (_points.length < 2) return 0;
    final c = _centroidOf();
    var sum = 0.0;
    for (final p in _points.values) {
      sum += (p - c).distance;
    }
    return sum / _points.length;
  }

  double _angleOf() {
    if (_points.length < 2) return 0;
    final ids = _points.keys.toList()..sort();
    final a = _points[ids[0]]!, b = _points[ids[1]]!;
    return math.atan2(b.dy - a.dy, b.dx - a.dx);
  }
}
