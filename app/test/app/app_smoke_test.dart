import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:pompedin/app/touch.dart';
import 'package:pompedin/editor/tool.dart';
import 'package:pompedin/ui/canvas/canvas_view.dart';
import 'package:pompedin/main.dart';
import 'package:pompedin/ui/inspector/inspector.dart';
import 'package:pompedin/ui/layers/layers_panel.dart';
import 'package:pompedin/services/preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('app boots clean', (tester) async {
    SharedPreferences.setMockInitialValues({'pompedin.onboarded': true});
    final prefs = await Preferences.load();
    final dir = Directory.systemTemp.createTempSync('pomp');
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpWidget(
      PompedinApp(prefs: prefs, supportDir: dir.path, withAudio: false, attachWindow: false),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final state = tester.state<PompedinAppState>(find.byType(PompedinApp));
    expect(state.controller.doc.dirty, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bracket keys resize the brush; Alt tap arms the eyedropper', (tester) async {
    SharedPreferences.setMockInitialValues({'pompedin.onboarded': true});
    final prefs = await Preferences.load();
    final dir = Directory.systemTemp.createTempSync('pomp');
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpWidget(
      PompedinApp(prefs: prefs, supportDir: dir.path, withAudio: false, attachWindow: false),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final state = tester.state<PompedinAppState>(find.byType(PompedinApp));
    final doc = state.controller.doc;
    final before = doc.project.brush.size;
    await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    expect(doc.project.brush.size, before + 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
    expect(doc.project.brush.size, before - 1);

    expect(state.controller.editor.eyedropper, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.altLeft);
    expect(state.controller.editor.eyedropper, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(state.controller.editor.eyedropper, isNull);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('Moho keys: tools, Shift+Z, spring-loaded keys, keyframe stepping', (tester) async {
    SharedPreferences.setMockInitialValues({'pompedin.onboarded': true});
    final prefs = await Preferences.load();
    final dir = Directory.systemTemp.createTempSync('pomp');
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpWidget(
      PompedinApp(prefs: prefs, supportDir: dir.path, withAudio: false, attachWindow: false),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final state = tester.state<PompedinAppState>(find.byType(PompedinApp));
    final editor = state.controller.editor;
    final doc = state.controller.doc;

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    expect(editor.tool, ToolId.brush);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    expect(editor.tool, ToolId.eraser, reason: 'a quick tap switches for good');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(editor.tool, ToolId.brush, reason: 'Shift+Z returns to the previous tool');

    // Spring-loaded: use the canvas while holding G, release → back.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyG);
    expect(editor.tool, ToolId.select);
    await tester.tapAt(tester.getCenter(find.byType(CanvasView)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyG);
    expect(editor.tool, ToolId.brush);

    // Alt+→ / Alt+← step between keyframes; Shift+→ / Shift+← jump to the ends.
    doc.goFrame(6);
    doc.addKeyframe(duplicate: false);
    doc.goFrame(0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(doc.frame, 6);
    expect(editor.eyedropper, isNull, reason: 'Alt was a modifier, not a tap');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(doc.frame, doc.project.length - 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(doc.frame, 0);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('iPad layout: touch menu instead of a menu bar', (tester) async {
    debugTouchPlatformOverride = true;
    addTearDown(() => debugTouchPlatformOverride = null);
    SharedPreferences.setMockInitialValues({'pompedin.onboarded': true});
    final prefs = await Preferences.load();
    final dir = Directory.systemTemp.createTempSync('pomp');
    await tester.binding.setSurfaceSize(const Size(1366, 1024));
    await tester.pumpWidget(
      PompedinApp(prefs: prefs, supportDir: dir.path, withAudio: false, attachWindow: false),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(PlatformMenuBar), findsNothing);
    expect(find.byKey(const Key('touchMenu.button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('touchMenu.button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('touchMenu.item.Pompedin')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('touchMenu.item.Quit Pompedin')), findsNothing);
    await tester.tap(find.byKey(const Key('touchMenu.back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('touchMenu.item.Edit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('touchMenu.item.Undo')), findsOneWidget);
    await tester.tapAt(const Offset(1000, 600));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('touchMenu.popover')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
  });

  Future<MacosWindowScope Function()> pumpApp(WidgetTester tester, Size size) async {
    SharedPreferences.setMockInitialValues({'pompedin.onboarded': true});
    final prefs = await Preferences.load();
    await tester.binding.setSurfaceSize(size);
    await tester.pumpWidget(
      PompedinApp(
        prefs: prefs,
        supportDir: Directory.systemTemp.createTempSync('pomp').path,
        withAudio: false,
        attachWindow: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    return () => MacosWindowScope.of(tester.element(find.byType(ContentArea)));
  }

  testWidgets('iPad portrait: one sidebar holds Inspector and Layers', (tester) async {
    debugTouchPlatformOverride = true;
    addTearDown(() => debugTouchPlatformOverride = null);
    final scope = await pumpApp(tester, const Size(952, 1269));
    expect(scope().isSidebarShown, isFalse, reason: 'no left sidebar');
    expect(scope().isEndSidebarShown, isTrue);
    expect(find.byType(LayersPanel), findsOneWidget);
    expect(find.byType(Inspector), findsOneWidget);

    // Hiding the sidebar hides both; a menu that needs the Inspector
    // brings it back.
    final toggle = find.byWidgetPredicate(
      (w) => w is MacosIcon && w.icon == CupertinoIcons.sidebar_right,
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(scope().isEndSidebarShown, isFalse);
    expect(find.byType(LayersPanel).hitTestable(), findsNothing);
    tester
        .state<PompedinAppState>(find.byType(PompedinApp))
        .commands
        .showInspector(InspectorPage.camera);
    await tester.pumpAndSettle();
    expect(scope().isEndSidebarShown, isTrue);
    expect(tester.takeException(), isNull);

    // Rotating keeps the layout.
    await tester.binding.setSurfaceSize(const Size(1269, 952));
    await tester.pumpAndSettle();
    expect(scope().isEndSidebarShown, isTrue);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(const Size(952, 1269));
    await tester.pumpAndSettle();

    // The toolbar has no play controls on iPad (the timeline has them),
    // so nothing overflows into the » menu.
    for (final icon in [CupertinoIcons.square_arrow_up, CupertinoIcons.sidebar_right]) {
      expect(
        find.byWidgetPredicate((w) => w is MacosIcon && w.icon == icon).hitTestable(),
        findsOneWidget,
        reason: '$icon stays in the toolbar',
      );
    }
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('dragging the sidebar divider resizes Layers and is remembered', (tester) async {
    await pumpApp(tester, const Size(1440, 900));
    final layers = find.byType(LayersPanel);
    final before = tester.getSize(layers).height;
    // The 5 px divider sits right above the "LAYERS" header.
    final header = find.text('LAYERS');
    final divider = Offset(tester.getCenter(header).dx, tester.getTopLeft(header).dy - 6.5);
    await tester.dragFrom(divider, const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(tester.getSize(layers).height, greaterThan(before + 40));
    final prefs = tester.state<PompedinAppState>(find.byType(PompedinApp)).controller.prefs;
    expect(prefs.layersHeight, greaterThan(360));
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('the sidebar toolbar button toggles the sidebar', (tester) async {
    final scope = await pumpApp(tester, const Size(1440, 900));
    final before = scope().isEndSidebarShown;
    await tester.tap(
      find.byWidgetPredicate((w) => w is MacosIcon && w.icon == CupertinoIcons.sidebar_right),
    );
    await tester.pumpAndSettle();
    expect(scope().isEndSidebarShown, !before);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
  });
}
