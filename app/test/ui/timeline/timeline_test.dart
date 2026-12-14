import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/document/document.dart';
import 'package:pompedin/core/model/drawing.dart';
import 'package:pompedin/core/model/layer.dart';
import 'package:pompedin/editor/editor.dart';
import 'package:pompedin/ui/timeline/loop_dialog.dart';
import 'package:pompedin/ui/timeline/timeline.dart';

import 'harness.dart';

void main() {
  late Editor ed;
  Document doc() => ed.doc;

  Future<void> pumpTimeline(WidgetTester tester) async {
    await setSurface(tester, const Size(1200, 400));
    ed = makeEditor();
    await tester.pumpWidget(host(TimelinePanel(editor: ed)));
    await tester.pump();
  }

  Offset cell(WidgetTester tester, int row, int frame) {
    final tl = tester.getTopLeft(find.byKey(const ValueKey('timeline-grid')));
    return tl + Offset(frame * kCellW + kCellW / 2, row * kRowH + kRowH / 2);
  }

  RenderObject gridRender(WidgetTester tester) =>
      tester.renderObject(find.byKey(const ValueKey('timeline-grid')));

  testWidgets('renders camera, layer and transform rows', (tester) async {
    await pumpTimeline(tester);
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Ink'), findsOneWidget);
    expect(find.text('Paper'), findsOneWidget);
    expect(find.text('↳ Transform'), findsNWidgets(2));
    expect(find.text('Onion'), findsOneWidget);
    expect(find.text('1 / 24'), findsOneWidget);
  });

  testWidgets('renders in dark mode', (tester) async {
    await setSurface(tester, const Size(1200, 400));
    ed = makeEditor();
    await tester.pumpWidget(host(TimelinePanel(editor: ed), brightness: Brightness.dark));
    await tester.pump();
    expect(find.text('Ink'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a narrow panel scrolls its transport row instead of overflowing', (tester) async {
    await setSurface(tester, const Size(300, 400));
    ed = makeEditor();
    await tester.pumpWidget(host(TimelinePanel(editor: ed)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('timeline-length')), findsOneWidget);
  });

  testWidgets('clicking a cell moves the playhead', (tester) async {
    await pumpTimeline(tester);
    await mouseClick(tester, cell(tester, 1, 5));
    expect(doc().frame, 5);
    expect(find.text('6 / 24'), findsOneWidget);
    // Clicking a key selects it.
    await mouseClick(tester, cell(tester, 1, 3));
    expect(doc().frame, 3);
    expect(doc().keySelection, {const TimelineKey(3, 1, KeyTrack.draw)});
  });

  testWidgets('clicking a label selects the layer', (tester) async {
    await pumpTimeline(tester);
    await tester.tap(find.text('Paper'));
    await tester.pump();
    expect(doc().activeId, 2);
  });

  testWidgets('key diamonds are painted for each key', (tester) async {
    await pumpTimeline(tester);
    // 3 draw keys × (fill + stroke) paths.
    expect(gridRender(tester), paintsExactlyCountTimes(#drawPath, 6));
    doc().goFrame(6);
    doc().addKeyframe(duplicate: false); // Ink key at 6
    await tester.pump();
    expect(gridRender(tester), paintsExactlyCountTimes(#drawPath, 8));
  });

  testWidgets('context menu Toggle Tween toggles the tween', (tester) async {
    await pumpTimeline(tester);
    await mouseClick(tester, cell(tester, 1, 0), buttons: kSecondaryMouseButton);
    expect(find.text('Toggle Tween ⤍'), findsOneWidget);
    await tester.tap(find.text('Toggle Tween ⤍'));
    await tester.pump();
    expect(doc().project.drawLayer(1)!.tweens, contains(0));
  });

  testWidgets('draw-row menu hides tween/loop on empty cells; transform row trims items', (
    tester,
  ) async {
    await pumpTimeline(tester);
    await mouseClick(tester, cell(tester, 1, 1), buttons: kSecondaryMouseButton);
    expect(find.text('Toggle Tween ⤍'), findsNothing);
    expect(find.text('Insert Frame (Push Right)'), findsOneWidget);
    await mouseClick(tester, const Offset(1, 1)); // dismiss
    await mouseClick(tester, cell(tester, 2, 1), buttons: kSecondaryMouseButton);
    expect(find.text('Clear Frame Content'), findsNothing);
    expect(find.text('Delete Keyframe'), findsOneWidget);
  });

  testWidgets('Delete Keyframe works on the draw row', (tester) async {
    await pumpTimeline(tester);
    await mouseClick(tester, cell(tester, 1, 3), buttons: kSecondaryMouseButton);
    await tester.tap(find.text('Delete Keyframe'));
    await tester.pump();
    expect(doc().project.drawLayer(1)!.frames.containsKey(3), isFalse);
  });

  testWidgets('Delete Keyframe on the transform row deletes only the transform key', (
    tester,
  ) async {
    await pumpTimeline(tester);
    doc().goFrame(3);
    doc().setLayerTransform(1, const LayerTransform(x: 5));
    await tester.pump();
    await mouseClick(tester, cell(tester, 2, 3), buttons: kSecondaryMouseButton);
    await tester.tap(find.text('Delete Keyframe'));
    await tester.pump();
    final l = doc().project.drawLayer(1)!;
    expect(l.transforms.containsKey(3), isFalse);
    expect(l.frames.containsKey(3), isTrue);
  });

  testWidgets('marquee selects keys inside the box', (tester) async {
    await pumpTimeline(tester);
    // From an empty cell on the Ink row across frames 1..4, down to Paper draw.
    await mouseDrag(tester, cell(tester, 1, 1), cell(tester, 3, 4));
    expect(doc().keySelection, {const TimelineKey(3, 1, KeyTrack.draw)});
    // A wider box also catches Paper's key at 10.
    await mouseDrag(tester, cell(tester, 1, 1), cell(tester, 3, 11));
    expect(doc().keySelection, {
      const TimelineKey(3, 1, KeyTrack.draw),
      const TimelineKey(10, 2, KeyTrack.draw),
    });
  });

  testWidgets('drag-move moves a key', (tester) async {
    await pumpTimeline(tester);
    await mouseDrag(tester, cell(tester, 1, 3), cell(tester, 1, 6));
    final l = doc().project.drawLayer(1)!;
    expect(l.frames.containsKey(3), isFalse);
    expect(l.frames.containsKey(6), isTrue);
    expect(doc().frame, 6);
    expect(doc().keySelection, {const TimelineKey(6, 1, KeyTrack.draw)});
  });

  testWidgets('drag-move onto another layer row moves across layers', (tester) async {
    await pumpTimeline(tester);
    await mouseDrag(tester, cell(tester, 1, 3), cell(tester, 3, 5));
    expect(doc().project.drawLayer(1)!.frames.containsKey(3), isFalse);
    expect(doc().project.drawLayer(2)!.frames.containsKey(5), isTrue);
  });

  testWidgets('drag-move onto an occupied cell is rejected', (tester) async {
    await pumpTimeline(tester);
    await mouseDrag(tester, cell(tester, 1, 3), cell(tester, 1, 0));
    final l = doc().project.drawLayer(1)!;
    expect(l.frames.keys, [0, 3]);
  });

  testWidgets('Cmd-click toggles and Shift-click range-selects', (tester) async {
    await pumpTimeline(tester);
    await mouseClick(tester, cell(tester, 1, 0));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await mouseClick(tester, cell(tester, 3, 12));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(doc().keySelection, {
      const TimelineKey(0, 1, KeyTrack.draw),
      const TimelineKey(3, 1, KeyTrack.draw),
      const TimelineKey(10, 2, KeyTrack.draw),
    });
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await mouseClick(tester, cell(tester, 1, 3));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    expect(doc().keySelection.contains(const TimelineKey(3, 1, KeyTrack.draw)), isFalse);
  });

  testWidgets('wheel over the grid scrubs one frame per notch', (tester) async {
    await pumpTimeline(tester);
    final p = cell(tester, 1, 8);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(p));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 40)));
    await tester.pump();
    expect(doc().frame, 1);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 40)));
    await tester.pump();
    expect(doc().frame, 2);
  });

  testWidgets('header buttons add and delete keyframes', (tester) async {
    await pumpTimeline(tester);
    doc().goFrame(5);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('timeline-new-frame')));
    await tester.pump();
    expect(doc().project.drawLayer(1)!.frames.containsKey(5), isTrue);
    await tester.tap(find.byKey(const ValueKey('timeline-del-frame')));
    await tester.pump();
    expect(doc().project.drawLayer(1)!.frames.containsKey(5), isFalse);
  });

  testWidgets('clicking the onion bar adds a rule', (tester) async {
    await pumpTimeline(tester);
    final tl = tester.getTopLeft(find.byKey(const ValueKey('timeline-sticky')));
    final before = doc().project.onions.length;
    await mouseClick(tester, tl + const Offset(5 * kCellW + 9, kRulerH + kOnionH / 2));
    expect(doc().project.onions.length, before + 1);
    expect(doc().project.onions.last.value, 5);
  });

  testWidgets('loop settings sheet applies an absolute target of 0', (tester) async {
    await pumpTimeline(tester);
    final ctx = tester.element(find.byType(TimelinePanel));
    // ignore: unawaited_futures
    showLoopSettingsDialog(ctx, doc(), 1, 3);
    await tester.pumpAndSettle();
    expect(find.byType(LoopSettingsSheet), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('loop-enable')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('loop-mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Absolute (Frame #)').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('loop-value')), '0');
    await tester.tap(find.byKey(const ValueKey('loop-apply')));
    await tester.pumpAndSettle();
    final loop = doc().project.drawLayer(1)!.loops[3]!;
    expect(loop.active, isTrue);
    expect(loop.mode, LoopMode.absolute);
    expect(loop.value, 0);
  });

  test('loop value validation keeps absolute 0', () {
    expect(clampLoopValue(3, LoopMode.absolute, 0), 0);
    expect(clampLoopValue(3, LoopMode.absolute, 9), 2);
    expect(clampLoopValue(3, LoopMode.relative, 0), 1);
    expect(clampLoopValue(3, LoopMode.relative, 9), 3);
    expect(clampLoopValue(0, LoopMode.relative, 5), 0);
  });

  test('wheelNotches', () {
    expect(wheelNotches(0, 120).notches, 1);
    expect(wheelNotches(0, 250).notches, 3);
    expect(wheelNotches(0, 3, deltaMode: 1).notches, 1);
    var acc = 0.0;
    var n = 0;
    for (var i = 0; i < 10; i++) {
      final w = wheelNotches(acc, 25);
      acc = w.acc;
      n += w.notches;
    }
    expect(n, 2);
    expect(wheelNotches(0, -60).notches, 0);
  });

  test('buildTimelineRows', () {
    final e = makeEditor();
    final rows = buildTimelineRows(e.doc.project);
    expect(rows.map((r) => r.kind).toList(), [
      TimelineRowKind.camera,
      TimelineRowKind.draw,
      TimelineRowKind.transform,
      TimelineRowKind.draw,
      TimelineRowKind.transform,
    ]);
    expect(Drawing.empty.isEmpty, isTrue);
  });
}
