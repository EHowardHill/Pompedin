import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:pompedin/core/io/format.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/editor/tool.dart';
import 'package:pompedin/main.dart';
import 'package:pompedin/services/export/exporter.dart';
import 'package:pompedin/services/preferences.dart';
import 'package:pompedin/ui/canvas/canvas_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// End-to-end: boots the real app shell, draws with the brush through
/// real pointer events, adds frames, saves, and exports.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('pompedin_it'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<PompedinAppState> boot(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'pompedin.onboarded': true});
    final prefs = await Preferences.load();
    await tester.pumpWidget(
      PompedinApp(prefs: prefs, supportDir: tmp.path, withAudio: false, attachWindow: false),
    );
    await tester.pumpAndSettle();
    return tester.state<PompedinAppState>(find.byType(PompedinApp));
  }

  Future<void> stroke(WidgetTester tester, List<Offset> pts) async {
    final g = await tester.startGesture(pts.first, kind: PointerDeviceKind.mouse);
    for (final pt in pts.skip(1)) {
      await g.moveTo(pt);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump();
  }

  testWidgets('draw, key, undo, save and export', (tester) async {
    final app = await boot(tester);
    final editor = app.controller.editor;
    final doc = app.controller.doc;

    // Brush stroke across the middle of the canvas.
    editor.setTool(ToolId.brush);
    await tester.pump();
    final canvas = tester.getRect(find.byType(CanvasView));
    final c = canvas.center;
    await stroke(tester, [
      for (var i = 0; i <= 20; i++) c + Offset(-150 + i * 15.0, (i % 5) * 6.0),
    ]);
    expect(doc.activeDrawing.shapes, hasLength(1));
    expect(doc.activeDrawing.shapes.single, isA<PathShape>());
    expect(doc.dirty, isTrue);

    // New blank frame (F5 equivalent), draw again, then undo it.
    app.commands.runAction('blank-key');
    await tester.pump();
    expect(doc.frame, 1);
    expect(doc.activeDrawing.shapes, isEmpty);
    await stroke(tester, [c, c + const Offset(80, 40), c + const Offset(160, 0)]);
    expect(doc.activeDrawing.shapes, hasLength(1));
    app.commands.undo();
    await tester.pump();
    expect(doc.activeDrawing.shapes, isEmpty);

    // Eraser removes the frame-1 stroke after going back.
    app.commands.prevFrame();
    editor.setTool(ToolId.eraser);
    await tester.pump();
    await stroke(tester, [c + const Offset(-150, 0), c + const Offset(-60, 12)]);
    expect(doc.activeDrawing.shapes, isEmpty);
    app.commands.undo();
    await tester.pump();
    expect(doc.activeDrawing.shapes, hasLength(1));

    // Save and reload through the real store.
    final path = p.join(tmp.path, 'test.pompedin');
    await tester.runAsync(() => app.controller.store.save(doc.project, path));
    final reloaded = ProjectFormat.decode(File(path).readAsStringSync());
    expect(reloaded.drawLayer(doc.activeId)!.frames.keys, [0, 1]);

    // Export a GIF of both frames.
    final gif = p.join(tmp.path, 'out.gif');
    final n = await tester.runAsync(
      () => app.commands.exporter.exportGif(
        doc.project,
        gif,
        ExportRange.fromUi(from1: 1, to1: 2, frameCount: doc.project.length),
        0.5,
      ),
    );
    expect(n, 2);
    expect(File(gif).lengthSync(), greaterThan(100));
  });

  testWidgets('keyboard shortcuts drive tools and playback', (tester) async {
    final app = await boot(tester);
    final editor = app.controller.editor;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(editor.tool, ToolId.brush);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pump();
    expect(editor.tool, ToolId.eraser);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 300));
    expect(editor.playing, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(editor.playing, isFalse);
  });
}
