import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/editor/view_transform.dart';
import 'package:pompedin/ui/canvas/multi_touch.dart';

void main() {
  final t0 = DateTime(2026);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));
  const view = ViewTransform(viewport: Size(1000, 800));

  MultiTouch twoFingers({Offset a = const Offset(400, 400), Offset b = const Offset(600, 400)}) =>
      MultiTouch()
        ..add(1, a)
        ..add(2, b)
        ..begin(t0);

  test('quick two-finger tap undoes, three-finger tap redoes', () {
    final two = twoFingers();
    expect(two.remove(1, at(80)), TouchTap.none);
    expect(two.remove(2, at(90)), TouchTap.undo);

    final three = twoFingers()..add(3, const Offset(500, 500));
    three.remove(1, at(60));
    three.remove(2, at(70));
    expect(three.remove(3, at(80)), TouchTap.redo);
  });

  test('slow or moving gestures are not taps', () {
    final slow = twoFingers();
    slow.remove(1, at(500));
    expect(slow.remove(2, at(510)), TouchTap.none);

    final moved = twoFingers();
    moved.move(1, const Offset(450, 430), view);
    moved.remove(1, at(50));
    expect(moved.remove(2, at(60)), TouchTap.none);
  });

  test('spreading the fingers zooms about their centre', () {
    final g = twoFingers();
    var v = view;
    final anchor = v.toStage(const Offset(500, 400));
    v = g.move(1, const Offset(300, 400), v)!;
    v = g.move(2, const Offset(700, 400), v)!;
    expect(v.zoom, closeTo(2, 1e-9));
    final after = v.toStage(const Offset(500, 400));
    expect(after.x, closeTo(anchor.x, 1e-6));
    expect(after.y, closeTo(anchor.y, 1e-6));
    expect(v.rotation, 0);
  });

  test('rotation waits for the dead zone, then follows the twist', () {
    final g = twoFingers();
    // ~5.7°: within the dead zone.
    var v = g.move(2, const Offset(600, 420), view)!;
    expect(g.rotating, isFalse);
    expect(v.rotation, 0);
    // ~26.6° in total: rotates by the whole twist.
    v = g.move(2, const Offset(600, 500), v)!;
    expect(g.rotating, isTrue);
    expect(v.rotation, closeTo(26.565, 0.01));
  });

  test('fingers that are not navigating do not move the view', () {
    final g = MultiTouch()..add(1, const Offset(10, 10));
    expect(g.move(1, const Offset(50, 50), view), isNull);
    expect(g.remove(1, at(10)), TouchTap.none);
    expect(g.count, 0);
  });
}
