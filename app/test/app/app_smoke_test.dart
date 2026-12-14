import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:pompedin/app/touch.dart';
import 'package:pompedin/main.dart';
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
    expect(find.byKey(const Key('toolbar.layers')), findsOneWidget);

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
}
