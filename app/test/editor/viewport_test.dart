import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/editor/editor.dart';

void main() {
  test('first viewport fits the canvas', () {
    final e = Editor()..setViewport(const Size(1000, 800));
    expect(e.view.zoom, closeTo(e.view.fit(640, 480).zoom, 1e-9));
  });

  test('a fitted view refits when the viewport changes (rotation)', () async {
    final e = Editor()..setViewport(const Size(1000, 800));
    var notified = 0;
    e.addListener(() => notified++);
    e.setViewport(const Size(500, 900));
    expect(e.view.zoom, closeTo((500 - 80) / 640, 1e-9));
    await Future<void>.delayed(Duration.zero);
    expect(notified, 1, reason: 'the zoom badge updates');
  });

  test('a zoomed view keeps its zoom when the viewport changes', () {
    final e = Editor()..setViewport(const Size(1000, 800));
    e.view = e.view.copyWith(zoom: 3);
    e.setViewport(const Size(500, 900));
    expect(e.view.zoom, 3);
  });
}
