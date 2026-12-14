import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:pompedin/app/keymap.dart';
import 'package:pompedin/ui/dialogs/about_dialog.dart';
import 'package:pompedin/ui/dialogs/confirm.dart';
import 'package:pompedin/ui/dialogs/getting_started_dialog.dart';
import 'package:pompedin/ui/dialogs/help_dialog.dart';
import 'package:pompedin/ui/dialogs/shortcuts_dialog.dart';

/// Pumps an app whose single button runs [open] with a context below the
/// navigator.
Future<void> pumpOpener(WidgetTester tester, Future<void> Function(BuildContext) open) async {
  tester.view.physicalSize = const Size(1200, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MacosApp(
      debugShowCheckedModeBanner: false,
      theme: MacosThemeData.light(),
      themeMode: ThemeMode.light,
      home: Builder(
        builder: (context) => Center(
          child: PushButton(
            key: const Key('open'),
            controlSize: ControlSize.regular,
            onPressed: () => open(context),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('open')));
  await tester.pumpAndSettle();
}

void main() {
  group('confirm', () {
    testWidgets('resolves true / false', (tester) async {
      final results = <bool>[];
      await pumpOpener(tester, (c) async {
        results.add(
          await confirm(
            c,
            title: 'Remove Audio',
            message: 'Remove audio track?',
            confirmLabel: 'Remove',
            destructive: true,
          ),
        );
      });
      expect(find.text('Remove audio track?'), findsOneWidget);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(results, [true]);

      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm.cancel')));
      await tester.pumpAndSettle();
      expect(results, [true, false]);

      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(results, [true, false, false]);

      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(results, [true, false, false, true]);
    });

    testWidgets('askUnsaved returns save / discard / cancel', (tester) async {
      final results = <UnsavedChoice>[];
      var untitled = false;
      await pumpOpener(tester, (c) async => results.add(await askUnsaved(c, untitled: untitled)));
      expect(find.text('Unsaved Changes'), findsOneWidget);
      await tester.tap(find.byKey(const Key('unsaved.save')));
      await tester.pumpAndSettle();

      untitled = true;
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      expect(find.text('Unsaved File'), findsOneWidget);
      await tester.tap(find.byKey(const Key('unsaved.discard')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('unsaved.cancel')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(results, [
        UnsavedChoice.save,
        UnsavedChoice.discard,
        UnsavedChoice.cancel,
        UnsavedChoice.cancel,
      ]);
    });
  });

  group('shortcuts editor', () {
    testWidgets('rebinding, conflicts, reserved rejection, Esc and reset', (tester) async {
      final keymap = Keymap();
      final toasts = <String>[];
      await pumpOpener(tester, (c) => showShortcutsEditor(c, keymap: keymap, toast: toasts.add));
      expect(find.text('Keyboard Shortcuts'), findsOneWidget);

      // Plain rebinding.
      await tester.tap(find.byKey(const Key('shortcut.tool-brush')));
      await tester.pump();
      expect(find.text('Press a key…'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.pump();
      expect(keymap.comboFor('tool-brush'), 'b');
      expect(toasts.last, 'Bound Freehand → B');

      // Conflict: G belongs to Select and is cleared.
      await tester.tap(find.byKey(const Key('shortcut.tool-brush')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await tester.pump();
      expect(keymap.comboFor('tool-brush'), 'g');
      expect(keymap.comboFor('tool-select'), isNull);

      // Modifier combo.
      await tester.ensureVisible(find.byKey(const Key('shortcut.toggle-grid')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shortcut.toggle-grid')));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(keymap.comboFor('toggle-grid'), 'cmd+shift+k');

      // Reserved combos are rejected.
      await tester.ensureVisible(find.byKey(const Key('shortcut.play')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shortcut.play')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(keymap.comboFor('play'), 'space');
      expect(toasts.last, contains('reserved'));
      expect(find.text('Keyboard Shortcuts'), findsOneWidget, reason: 'still open');

      // Esc cancels listening without closing.
      await tester.tap(find.byKey(const Key('shortcut.play')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(keymap.comboFor('play'), 'space');
      expect(find.text('Press a key…'), findsNothing);
      expect(find.text('Keyboard Shortcuts'), findsOneWidget);

      // Reset to defaults, then Done.
      await tester.tap(find.byKey(const Key('shortcuts.reset')));
      await tester.pump();
      expect(keymap.comboFor('tool-brush'), 'f');
      expect(keymap.comboFor('tool-select'), 'g');
      expect(toasts.last, 'Shortcuts reset to defaults');

      await tester.tap(find.byKey(const Key('shortcuts.done')));
      await tester.pumpAndSettle();
      expect(find.text('Keyboard Shortcuts'), findsNothing);
    });
  });

  group('info dialogs', () {
    testWidgets('about shows version and credits', (tester) async {
      var opened = 0;
      await pumpOpener(
        tester,
        (c) => showAboutPompedin(c, version: '2.0.1', openCrashReports: () => opened++),
      );
      expect(find.text('Version 2.0.1'), findsOneWidget);
      expect(find.textContaining('Cinemint'), findsOneWidget);
      expect(find.text('FFmpeg 9.0.2'), findsOneWidget);
      expect(find.textContaining('LGPL 2.1+'), findsOneWidget);
      await tester.tap(find.text('Open Crash Reports Folder'));
      expect(opened, 1);
      await tester.tap(find.byKey(const Key('about.close')));
      await tester.pumpAndSettle();
      expect(find.text('Version 2.0.1'), findsNothing);
    });

    testWidgets('getting started lists the steps and closes', (tester) async {
      await pumpOpener(tester, showGettingStarted);
      expect(find.text('Welcome to Pompedin'), findsOneWidget);
      expect(find.textContaining('⌘S'), findsOneWidget);
      await tester.tap(find.byKey(const Key('gettingStarted.start')));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Pompedin'), findsNothing);
    });

    testWidgets('help has 9 sections and a live shortcuts table', (tester) async {
      final keymap = Keymap()..bind('tool-brush', 'b');
      await pumpOpener(tester, (c) => showHelp(c, keymap: keymap));
      expect(find.text('Pompedin Documentation'), findsOneWidget);
      for (var i = 0; i < 9; i++) {
        expect(find.byKey(Key('help.index.$i')), findsOneWidget);
      }
      await tester.tap(find.byKey(const Key('help.index.8')));
      await tester.pumpAndSettle();
      final row = find.byKey(const Key('help.key.tool-brush'));
      expect(row, findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('B')), findsOneWidget);

      // "Getting Started" closes Help and opens the welcome card.
      await tester.tap(find.byKey(const Key('help.gettingStarted')));
      await tester.pumpAndSettle();
      expect(find.text('Pompedin Documentation'), findsNothing);
      expect(find.text('Welcome to Pompedin'), findsOneWidget);
    });
  });

  group('askText', () {
    testWidgets('focuses the field, trims, and ignores blank names', (tester) async {
      final results = <String?>[];
      await pumpOpener(tester, (c) async {
        results.add(await askText(c, title: 'Save Project', initial: 'Untitled'));
      });
      final field = tester.widget<MacosTextField>(find.byKey(const Key('askText.field')));
      expect(field.focusNode!.hasFocus, isTrue);
      expect(field.controller!.selection.end, 'Untitled'.length, reason: 'name is selected');

      await tester.enterText(find.byKey(const Key('askText.field')), '   ');
      await tester.tap(find.byKey(const Key('askText.ok')));
      await tester.pumpAndSettle();
      expect(results, isEmpty, reason: 'a blank name does not close the panel');

      await tester.enterText(find.byKey(const Key('askText.field')), '  Waves ');
      await tester.tap(find.byKey(const Key('askText.ok')));
      await tester.pumpAndSettle();
      expect(results, ['Waves']);
    });

    testWidgets('cancel returns null', (tester) async {
      final results = <String?>[];
      await pumpOpener(tester, (c) async => results.add(await askText(c, title: 'Name')));
      await tester.tap(find.byKey(const Key('askText.cancel')));
      await tester.pumpAndSettle();
      expect(results, [null]);
    });
  });
}
