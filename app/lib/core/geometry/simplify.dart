import 'dart:math' as math;

import 'bezier.dart';
import 'vec.dart';

/// Fits a smooth cubic Bézier path through raw input points.
///
/// A faithful port of Paper.js's `PathFitter` (Philip J. Schneider's
/// "An Algorithm for Automatically Fitting Digitized Curves", Graphics
/// Gems 1990), so strokes smoothed by Pompedin 2 match the curves the
/// original app produced for the same tolerance.
List<Segment> fitCurve(List<Vec> input, double tolerance, {bool closed = false}) {
  final points = <Vec>[];
  Vec? prev;
  for (final p in input) {
    if (prev == null || prev != p) {
      points.add(p);
      prev = p;
    }
  }
  if (points.isEmpty) return const [];
  if (closed && points.length > 1) {
    points.insert(0, points.last);
    points.add(points[1]);
  }
  final fitter = _PathFitter(points);
  final segments = <_MutSeg>[_MutSeg(points.first)];
  if (points.length > 1) {
    fitter.fitCubic(
      segments,
      tolerance,
      0,
      points.length - 1,
      points[1] - points[0],
      points[points.length - 2] - points[points.length - 1],
    );
    if (closed) {
      segments.removeAt(0);
      segments.removeLast();
    }
  }
  return [for (final s in segments) Segment(s.point, s.handleIn, s.handleOut)];
}

class _MutSeg {
  _MutSeg(this.point, [this.handleIn = Vec.zero]);
  final Vec point;
  Vec handleIn;
  Vec handleOut = Vec.zero;
}

class _PathFitter {
  _PathFitter(this.points);

  final List<Vec> points;
  static const double _epsilon = 1e-12;
  static const double _machineEpsilon = 1.12e-16;

  void fitCubic(List<_MutSeg> segments, double error, int first, int last, Vec tan1, Vec tan2) {
    if (last - first == 1) {
      final pt1 = points[first], pt2 = points[last];
      final dist = pt1.distanceTo(pt2) / 3;
      _addCurve(segments, [pt1, pt1 + tan1.normalize(dist), pt2 + tan2.normalize(dist), pt2]);
      return;
    }
    final uPrime = _chordLengthParameterize(first, last);
    var maxError = math.max(error, error * error);
    var split = 0;
    var parametersInOrder = true;
    for (var i = 0; i <= 4; i++) {
      final curve = _generateBezier(first, last, uPrime, tan1, tan2);
      final max = _findMaxError(first, last, curve, uPrime);
      if (max.$1 < error && parametersInOrder) {
        _addCurve(segments, curve);
        return;
      }
      split = max.$2;
      if (max.$1 >= maxError) break;
      parametersInOrder = _reparameterize(first, last, uPrime, curve);
      maxError = max.$1;
    }
    final tanCenter = points[split - 1] - points[split + 1];
    fitCubic(segments, error, first, split, tan1, tanCenter);
    fitCubic(segments, error, split, last, -tanCenter, tan2);
  }

  void _addCurve(List<_MutSeg> segments, List<Vec> curve) {
    segments.last.handleOut = curve[1] - curve[0];
    segments.add(_MutSeg(curve[3], curve[2] - curve[3]));
  }

  List<Vec> _generateBezier(int first, int last, List<double> uPrime, Vec tan1, Vec tan2) {
    final pt1 = points[first], pt2 = points[last];
    var c00 = 0.0, c01 = 0.0, c11 = 0.0, x0 = 0.0, x1 = 0.0;
    for (var i = 0, l = last - first + 1; i < l; i++) {
      final u = uPrime[i];
      final t = 1 - u;
      final b = 3 * u * t;
      final b0 = t * t * t, b1 = b * t, b2 = b * u, b3 = u * u * u;
      final a1 = tan1.normalize(b1), a2 = tan2.normalize(b2);
      final tmp = points[first + i] - pt1 * (b0 + b1) - pt2 * (b2 + b3);
      c00 += a1.dot(a1);
      c01 += a1.dot(a2);
      c11 += a2.dot(a2);
      x0 += a1.dot(tmp);
      x1 += a2.dot(tmp);
    }
    final c10 = c01;
    final detC0C1 = c00 * c11 - c10 * c01;
    double alpha1, alpha2;
    if (detC0C1.abs() > _epsilon) {
      final detC0X = c00 * x1 - c10 * x0;
      final detXC1 = x0 * c11 - x1 * c01;
      alpha1 = detXC1 / detC0C1;
      alpha2 = detC0X / detC0C1;
    } else {
      final c0 = c00 + c01, c1 = c10 + c11;
      alpha1 = alpha2 = c0.abs() > _epsilon
          ? x0 / c0
          : c1.abs() > _epsilon
          ? x1 / c1
          : 0;
    }
    final segLength = pt2.distanceTo(pt1);
    final eps = _epsilon * segLength;
    Vec? handle1, handle2;
    if (alpha1 < eps || alpha2 < eps) {
      alpha1 = alpha2 = segLength / 3;
    } else {
      final line = pt2 - pt1;
      handle1 = tan1.normalize(alpha1);
      handle2 = tan2.normalize(alpha2);
      if (handle1.dot(line) - handle2.dot(line) > segLength * segLength) {
        alpha1 = alpha2 = segLength / 3;
        handle1 = handle2 = null;
      }
    }
    return [
      pt1,
      pt1 + (handle1 ?? tan1.normalize(alpha1)),
      pt2 + (handle2 ?? tan2.normalize(alpha2)),
      pt2,
    ];
  }

  bool _reparameterize(int first, int last, List<double> u, List<Vec> curve) {
    for (var i = first; i <= last; i++) {
      u[i - first] = _findRoot(curve, points[i], u[i - first]);
    }
    for (var i = 1; i < u.length; i++) {
      if (u[i] <= u[i - 1]) return false;
    }
    return true;
  }

  double _findRoot(List<Vec> curve, Vec point, double u) {
    final curve1 = [for (var i = 0; i <= 2; i++) (curve[i + 1] - curve[i]) * 3];
    final curve2 = [for (var i = 0; i <= 1; i++) (curve1[i + 1] - curve1[i]) * 2];
    final pt = _evaluate(3, curve, u);
    final pt1 = _evaluate(2, curve1, u);
    final pt2 = _evaluate(1, curve2, u);
    final diff = pt - point;
    final df = pt1.dot(pt1) + diff.dot(pt2);
    return df.abs() < _machineEpsilon ? u : u - diff.dot(pt1) / df;
  }

  static Vec _evaluate(int degree, List<Vec> curve, double t) {
    final tmp = List<Vec>.of(curve);
    for (var i = 1; i <= degree; i++) {
      for (var j = 0; j <= degree - i; j++) {
        tmp[j] = tmp[j] * (1 - t) + tmp[j + 1] * t;
      }
    }
    return tmp[0];
  }

  List<double> _chordLengthParameterize(int first, int last) {
    final u = List<double>.filled(last - first + 1, 0);
    for (var i = first + 1; i <= last; i++) {
      u[i - first] = u[i - first - 1] + points[i].distanceTo(points[i - 1]);
    }
    final m = last - first;
    for (var i = 1; i <= m; i++) {
      u[i] /= u[m];
    }
    return u;
  }

  (double, int) _findMaxError(int first, int last, List<Vec> curve, List<double> u) {
    var index = ((last - first + 1) / 2).floor();
    var maxDist = 0.0;
    for (var i = first + 1; i < last; i++) {
      final p = _evaluate(3, curve, u[i - first]);
      final dist = (p - points[i]).lengthSquared;
      if (dist >= maxDist) {
        maxDist = dist;
        index = i;
      }
    }
    return (maxDist, index);
  }
}
