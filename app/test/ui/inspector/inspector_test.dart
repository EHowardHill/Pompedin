import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:pompedin/core/document/document.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/core/util/color.dart';
import 'package:pompedin/editor/editor.dart';
import 'package:pompedin/render/assets.dart';
import 'package:pompedin/ui/inspector/export_page.dart';
import 'package:pompedin/ui/inspector/inspector.dart';
import 'package:pompedin/ui/inspector/widgets.dart';

Widget host(Widget child) => MacosApp(
  debugShowCheckedModeBanner: false,
  theme: MacosThemeData.light(),
  themeMode: ThemeMode.light,
  home: Center(child: SizedBox(width: 300, height: 1400, child: child)),
);

Future<void> pumpInspector(
  WidgetTester tester,
  Editor editor, {
  InspectorCallbacks callbacks = const InspectorCallbacks(),
  InspectorPage page = InspectorPage.brush,
}) async {
  tester.view.physicalSize = const Size(800, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    host(
      Inspector(editor: editor, brushes: BrushLibrary(), callbacks: callbacks, initialPage: page),
    ),
  );
  await tester.pumpAndSettle();
}

Finder fieldIn(Key key) =>
    find.descendant(of: find.byKey(key), matching: find.byType(EditableText));

Future<void> typeInto(WidgetTester tester, Key key, String text) async {
  await tester.tap(fieldIn(key));
  await tester.pump();
  await tester.enterText(fieldIn(key), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  late Editor editor;
  Document doc() => editor.doc;
  BrushSettings brush() => editor.project.brush;

  setUp(() => editor = Editor(doc: Document()));

  group('Brush page', () {
    testWidgets('size field and stroke/fill toggles edit BrushSettings', (tester) async {
      await pumpInspector(tester, editor);
      expect(brush().size, 4);

      await typeInto(tester, const Key('brush.size'), '12');
      expect(brush().size, 12);

      await typeInto(tester, const Key('brush.size'), '500');
      expect(brush().size, 60, reason: 'clamped to 1–60');

      // Stroke off, then Fill on forces Stroke back on.
      await tester.tap(find.byKey(const Key('brush.stroke')));
      await tester.pumpAndSettle();
      expect(brush().autoStroke, isFalse);
      expect(brush().autoFill, isFalse);

      await tester.tap(find.byKey(const Key('brush.fill')));
      await tester.pumpAndSettle();
      expect(brush().autoFill, isTrue);
      expect(brush().autoStroke, isTrue);
    });

    testWidgets('eyedropper buttons call pickColor', (tester) async {
      final picks = <bool>[];
      await pumpInspector(tester, editor, callbacks: InspectorCallbacks(pickColor: picks.add));
      await tester.tap(find.byKey(const Key('brush.stroke.pick')));
      await tester.tap(find.byKey(const Key('brush.fill.pick')));
      expect(picks, [false, true]);
    });

    testWidgets('edits the selection style when a selection exists', (tester) async {
      final changes = <SelectionStyleChange>[];
      await pumpInspector(
        tester,
        editor,
        callbacks: InspectorCallbacks(
          selectionStyle: () => const SelectionStyle(
            count: 2,
            width: 3,
            autoStroke: true,
            autoFill: false,
            strokeColor: Rgba(1, 0, 0),
          ),
          applySelectionStyle: changes.add,
        ),
      );
      expect(find.text('Editing 2 selected items'), findsOneWidget);
      expect(find.text('#FF0000'), findsOneWidget);

      await typeInto(tester, const Key('brush.size'), '7');
      expect(changes.single.width, 7);
      expect(brush().size, 4, reason: 'brush defaults untouched');

      await tester.tap(find.byKey(const Key('brush.fill')));
      await tester.pumpAndSettle();
      expect(changes.last.fill, isTrue);
      expect(changes.last.fillColor, brush().fillColor);
      expect(brush().autoFill, isFalse);
    });
  });

  group('Onion page', () {
    testWidgets('adds and removes rules', (tester) async {
      await pumpInspector(tester, editor, page: InspectorPage.onion);
      expect(editor.project.onions, hasLength(2));

      await tester.tap(find.byKey(const Key('onion.add')));
      await tester.pumpAndSettle();
      expect(editor.project.onions, hasLength(3));
      expect(editor.project.onions.last, const OnionRule(relative: true, value: -1, opacity: 20));

      await tester.tap(find.byKey(const Key('onion.rule.0.remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('onion.rule.0.remove')));
      await tester.pumpAndSettle();
      expect(editor.project.onions, hasLength(1));
      expect(editor.project.onions.single.opacity, 20);

      await typeInto(tester, const Key('onion.rule.0.opacity'), '55');
      expect(editor.project.onions.single.opacity, 55);

      await tester.tap(find.byKey(const Key('onion.rule.0.remove')));
      await tester.pumpAndSettle();
      expect(editor.project.onions, isEmpty);
      expect(find.textContaining('No onion rules'), findsOneWidget);
    });

    testWidgets('master switch toggles onion skins', (tester) async {
      await pumpInspector(tester, editor, page: InspectorPage.onion);
      await tester.tap(find.byKey(const Key('onion.enabled')));
      await tester.pumpAndSettle();
      expect(brush().onion, isTrue);
    });
  });

  group('Camera page', () {
    testWidgets('editing a field writes a key at the current frame (one undo step)', (
      tester,
    ) async {
      doc().goFrame(3);
      await pumpInspector(tester, editor, page: InspectorPage.camera);
      expect(find.text('No camera keys — default framing'), findsOneWidget);

      await typeInto(tester, const Key('camera.x'), '100.25');
      final key = editor.project.camera[3];
      expect(key, isNotNull);
      expect(key!.x, 100.3, reason: '0.1 precision');
      expect(key.y, 240);
      expect(find.text('Keyframe at frame 4'), findsOneWidget);

      await typeInto(tester, const Key('camera.zoom'), '250');
      expect(editor.project.camera[3]!.zoom, 2.5);

      doc().undo();
      expect(editor.project.camera[3]!.zoom, 1);
      doc().undo();
      expect(editor.project.camera, isEmpty);
    });

    testWidgets('Set Key / Delete Key / Clear All', (tester) async {
      await pumpInspector(tester, editor, page: InspectorPage.camera);
      await tester.tap(find.byKey(const Key('camera.setKey')));
      await tester.pumpAndSettle();
      expect(editor.project.camera.keys, [0]);
      expect(find.text('Update Key'), findsOneWidget);

      await tester.tap(find.byKey(const Key('camera.deleteKey')));
      await tester.pumpAndSettle();
      expect(editor.project.camera, isEmpty);
    });
  });

  group('Project page', () {
    testWidgets('canvas size and timing fields', (tester) async {
      await pumpInspector(tester, editor, page: InspectorPage.project);
      await typeInto(tester, const Key('project.width'), '1280');
      await typeInto(tester, const Key('project.height'), '720');
      expect((editor.project.width, editor.project.height), (1280, 720));
      expect(find.text('1280 × 720 (HD)'), findsOneWidget);

      await typeInto(tester, const Key('project.fps'), '90');
      expect(editor.project.fps, 60);
      await typeInto(tester, const Key('project.length'), '48');
      expect(editor.project.length, 48);
    });

    testWidgets('transparent background updates prefs and persists', (tester) async {
      final saved = <WorkspacePrefs>[];
      await pumpInspector(
        tester,
        editor,
        page: InspectorPage.project,
        callbacks: InspectorCallbacks(onPrefsChanged: saved.add),
      );
      await tester.tap(find.byKey(const Key('project.transparent')));
      await tester.pumpAndSettle();
      expect(editor.prefs.transparentBackground, isTrue);
      expect(saved.single.transparentBackground, isTrue);
    });
  });

  group('Export page', () {
    test('preset maths: 640×480 → YouTube 1080p = 225% → 1440×1080', () {
      final m = ExportPageModel();
      m.applyPreset(ExportPreset.yt1080, 640, 480, 24);
      expect(m.scale, 2.25);
      expect(m.scaleOptions.last, 2.25);
      final r = m.request(ExportKind.gif, frame: 0, length: 24);
      expect(r.outputSize(640, 480), (1440, 1080));

      m.applyPreset(ExportPreset.webgif, 640, 480, 24);
      expect(m.scale, 1.13); // min(960/640, 540/480) = 1.125 → 1.13
      expect(m.gifColors, 128);
      expect(m.gifDither, isTrue);

      m.applyPreset(ExportPreset.canvas, 640, 480, 24);
      expect(m.scale, 1);
      expect(m.scaleOptions, exportScaleChoices);
    });

    test('range is clamped, swapped and 0-based', () {
      final m = ExportPageModel()
        ..from1 = 10
        ..to1 = 3;
      expect(m.range(24), (2, 9));
      m.sync(5);
      expect((m.from1, m.to1), (1, 3), reason: 'From past the end resets to 1');
      m
        ..to1 = 5
        ..sync(5);
      m.sync(8);
      expect(m.to1, 8, reason: 'a range ending on the last frame follows the length');
      m.sync(4);
      expect(m.to1, 4);
    });

    testWidgets('preset popup updates the readout and buttons emit requests', (tester) async {
      final requests = <ExportRequest>[];
      final toasts = <String>[];
      doc().goFrame(5);
      await pumpInspector(
        tester,
        editor,
        page: InspectorPage.export,
        callbacks: InspectorCallbacks(export: requests.add, toast: toasts.add),
      );
      expect(find.text('640 × 480 px · 24 frames'), findsOneWidget);

      await tester.tap(find.byKey(const Key('export.preset')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('YouTube 1080p').last);
      await tester.pumpAndSettle();
      expect(find.text('1440 × 1080 px · 24 frames'), findsOneWidget);
      expect(find.text('225%'), findsOneWidget);
      expect(toasts.single, 'Preset applied: YouTube 1080p (1440×1080)');

      await tester.tap(find.byKey(const Key('export.gif')));
      var r = requests.last;
      expect(r.kind, ExportKind.gif);
      expect((r.from, r.to, r.scale), (0, 23, 2.25));
      expect(r.gif.loop, isTrue);
      expect(r.gif.colors, 256);
      expect(r.gif.delayCs, 8);

      await typeInto(tester, const Key('export.from'), '2');
      await typeInto(tester, const Key('export.to'), '5');
      await typeInto(tester, const Key('export.sheetCols'), '3');
      await typeInto(tester, const Key('export.sheetPad'), '99');
      await tester.tap(find.byKey(const Key('export.spritesheet')));
      r = requests.last;
      expect(r.kind, ExportKind.spritesheet);
      expect((r.from, r.to), (1, 4));
      expect((r.sheet.cols, r.sheet.pad), (3, 32));

      await tester.tap(find.byKey(const Key('export.framePng')));
      r = requests.last;
      expect((r.kind, r.from, r.to, r.scale), (ExportKind.framePng, 5, 5, 1.0));

      await tester.tap(find.byKey(const Key('export.mp4')));
      r = requests.last;
      expect((r.kind, r.from, r.to, r.scale), (ExportKind.mp4, 0, 23, 1.0));
    });

    testWidgets('export settings survive tab switches', (tester) async {
      await pumpInspector(tester, editor, page: InspectorPage.export);
      await typeInto(tester, const Key('export.sheetCols'), '5');
      await tester.tap(find.text('Brush'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('export.sheetCols')), findsOneWidget);
      final field = tester.widget<EditableText>(fieldIn(const Key('export.sheetCols')));
      expect(field.controller.text, '5');
    });
  });

  group('NumberField', () {
    testWidgets('scroll wheel nudges, Shift doubles', (tester) async {
      var value = 10.0;
      await tester.pumpWidget(
        host(
          StatefulBuilder(
            builder: (context, setState) => Center(
              child: NumberField(
                key: const Key('n'),
                value: value,
                min: 0,
                max: 20,
                onChanged: (v) => setState(() => value = v),
              ),
            ),
          ),
        ),
      );
      final at = tester.getCenter(fieldIn(const Key('n')));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(at));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -40)));
      await tester.pump();
      expect(value, 11);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 40)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(value, 9);

      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -400)));
      await tester.pump();
      expect(value, 19);
    });

    test('formatNumber trims zeros', () {
      expect(formatNumber(2.50, 2), '2.5');
      expect(formatNumber(3, 1), '3');
      expect(formatNumber(4.6, 0), '5');
    });
  });
}
