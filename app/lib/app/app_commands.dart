import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:path/path.dart' as p;

import '../core/document/document.dart';
import '../core/model/project.dart';
import '../core/ops/boolean_ops.dart';
import '../core/ops/path_ops.dart' show AlignMode;
import '../core/ops/selection_style.dart' as ops;
import '../core/util/color.dart';
import '../editor/editor.dart';
import '../editor/tool.dart';
import '../services/export/exporter.dart';
import '../tools/selection_actions.dart';
import '../tools/tools.dart' show selectionActions;
import '../ui/dialogs/about_dialog.dart';
import '../ui/dialogs/confirm.dart';
import '../ui/dialogs/getting_started_dialog.dart';
import '../ui/dialogs/help_dialog.dart';
import '../ui/dialogs/shortcuts_dialog.dart';
import '../ui/inspector/inspector.dart';
import '../ui/inspector/widgets.dart' show secondaryLabelColor;
import '../services/platform/file_host.dart';
import 'app_controller.dart';
import 'keymap.dart';
import 'tool_strip.dart';

const appVersion = '2.0.0';

/// Every user command, shared by the menu bar, keyboard and toolbar.
class AppCommands {
  AppCommands(this.app, this.navigatorKey) : exporter = Exporter(app.renderer) {
    // Any click while Alt is held (e.g. Alt-click zoom) cancels an Alt tap.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  void _onPointer(PointerEvent e) {
    if (e is PointerDownEvent) _altTap = null;
  }

  void dispose() => GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);

  /// Alt key pressed alone (tap Left ⌥ = stroke eyedropper, Right ⌥ = fill).
  LogicalKeyboardKey? _altTap;

  final AppController app;
  final GlobalKey<NavigatorState> navigatorKey;
  final Exporter exporter;

  final inspectorKey = GlobalKey<InspectorState>();

  /// Notified when menu enablement may have changed.
  final menuState = ValueNotifier<int>(0);

  Editor get editor => app.editor;
  Document get doc => app.doc;
  SelectionActions get sel => selectionActions(editor);
  BuildContext? get _ctx => navigatorKey.currentContext;

  // ───────────────────────────── keyboard ─────────────────────────────

  /// True while a text field (or other editable) has keyboard focus.
  static bool textEditingFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorStateOfType<EditableTextState>() != null;
  }

  /// True while a modal route (dialog/sheet) sits above the main window.
  bool get _modalOpen {
    final nav = navigatorKey.currentState;
    return nav != null && nav.canPop();
  }

  /// Spring-loaded tool key: holding a tool's key for 2 s, or using the
  /// canvas while it's held, returns to the previous tool on release.
  ({LogicalKeyboardKey key, ToolId back, int presses})? _held;

  static const springDelay = Duration(seconds: 2);

  bool handleKeyUp(KeyEvent e) {
    final held = _held;
    if (held != null && e.logicalKey == held.key) {
      _held = null;
      final used = editor.canvasPresses != held.presses;
      if (used || e.timeStamp - _heldStamp >= springDelay) {
        editor.setTool(held.back);
        return true;
      }
    }
    final tap = _altTap;
    _altTap = null;
    if (tap != null && e.logicalKey == tap && !_modalOpen && !textEditingFocused()) {
      pickColor(tap == LogicalKeyboardKey.altRight);
      return true;
    }
    return editor.activeTool?.onKey(e) ?? false;
  }

  bool handleKey(KeyEvent e) {
    if (_modalOpen) return false;
    final k = e.logicalKey;
    if (e is KeyDownEvent) {
      _altTap = (k == LogicalKeyboardKey.altLeft || k == LogicalKeyboardKey.altRight) ? k : null;
    }
    final combo = Keymap.comboOfEvent(e);
    if (combo == null) return false;

    // Fixed keys first.
    switch (combo) {
      case 'escape':
        if (editor.eyedropper != null) {
          editor.cancelEyedropper();
          return true;
        }
        if (editor.activeTool?.onKey(e) ?? false) return true;
        sel.escape();
        doc.keySelection = {};
        doc.touch();
        return true;
      case 'delete' || 'backspace':
        deleteSelection();
        return true;
      case '[' || ']' || 'shift+[' || 'shift+]':
        final step = (combo.startsWith('shift') ? 5 : 1) * (combo.endsWith(']') ? 1 : -1);
        nudgeBrushSize(step.toDouble());
        return true;
    }
    // Tools get a chance (arrow nudges, Enter to commit, etc.).
    if (editor.activeTool?.onKey(e) ?? false) return true;
    if (e is KeyRepeatEvent && !_repeatable.contains(combo)) return true;

    final action = app.keymap.actionFor(combo);
    if (action == null) return false;
    final before = editor.tool;
    runAction(action);
    if (e is KeyDownEvent && editor.tool != before) {
      _held = (key: k, back: before, presses: editor.canvasPresses);
      _heldStamp = e.timeStamp;
    }
    return true;
  }

  Duration _heldStamp = Duration.zero;

  static const _repeatable = {'arrowleft', 'arrowright', 'arrowup', 'arrowdown'};

  void runAction(String id) {
    for (final t in ToolId.values) {
      if (toolActionId(t) == id) {
        editor.setTool(t);
        return;
      }
    }
    switch (id) {
      case 'tool-previous':
        editor.swapToPreviousTool();
      case 'eyedropper':
        pickColor(false);
      case 'first-frame':
        editor.stop();
        doc.firstFrame();
      case 'last-frame':
        editor.stop();
        doc.lastFrame();
      case 'next-keyframe':
        editor.stop();
        doc.nextKeyframe();
      case 'prev-keyframe':
        editor.stop();
        doc.prevKeyframe();
      case 'reset-line-width':
        resetLineWidth();
      case 'random-line-width':
        randomLineWidth();
      case 'toggle-safe-zone':
        _brush((b) => b.copyWith(showSafeZone: !b.showSafeZone), 'Safe zones');
      case 'play':
        editor.togglePlay();
      case 'next-frame':
        nextFrame();
      case 'prev-frame':
        prevFrame();
      case 'blank-key':
        _stopThen(() => doc.addKeyframe(duplicate: false));
      case 'dup-key':
        _stopThen(() => doc.addKeyframe(duplicate: true));
      case 'del-key':
        _stopThen(doc.deleteKeyframe);
      case 'layer-up':
        doc.navLayer(1);
      case 'layer-down':
        doc.navLayer(-1);
      case 'reset-view':
        editor.resetView();
      case 'fit-screen':
        editor.fitToScreen();
      case 'toggle-grid':
        _brush((b) => b.copyWith(showGrid: !b.showGrid), 'Grid');
      case 'toggle-onion':
        toggleOnion();
      case 'sym-h':
        _brush((b) => b.copyWith(symmetryH: !b.symmetryH), 'Horizontal symmetry');
      case 'sym-v':
        _brush((b) => b.copyWith(symmetryV: !b.symmetryV), 'Vertical symmetry');
    }
  }

  /// Moho's Reset Line Width (⌘⌥L) on the selected shapes.
  void resetLineWidth() {
    if (!sel.hasSelection) {
      app.toasts.show('Select shapes to reset their line width');
      return;
    }
    sel.applyStyle(const ops.ResetWidths());
  }

  /// Moho's Random Line Width (⌘D) on the selected shapes.
  void randomLineWidth() {
    if (!sel.hasSelection) {
      app.toasts.show('Select shapes to randomize their line width');
      return;
    }
    sel.applyStyle(ops.RandomWidths(DateTime.now().microsecondsSinceEpoch & 0x7fffffff));
  }

  void _stopThen(VoidCallback f) {
    editor.stop();
    f();
  }

  void _brush(BrushSettings Function(BrushSettings b) f, String label) {
    final before = doc.project.brush;
    final next = f(before);
    doc.setBrush(next);
    final on = switch (label) {
      'Grid' => next.showGrid,
      'Horizontal symmetry' => next.symmetryH,
      _ => next.symmetryV,
    };
    app.toasts.show('$label ${on ? 'on' : 'off'}');
  }

  /// `[` / `]`: brush size (or the selection's stroke width).
  void nudgeBrushSize(double delta) {
    final style = sel.readStyle();
    if (style != null) {
      final w = (style.width + delta).clamp(1, 60).toDouble();
      final now = DateTime.now();
      final merge = now.difference(_lastStyleEdit).inMilliseconds < 600;
      _lastStyleEdit = now;
      sel.applyStyle(ops.SetWidth(w), merge: merge);
      app.toasts.show('Width ${w.round()}');
      return;
    }
    final b = doc.project.brush;
    final size = (b.size + delta).clamp(1, 60).toDouble();
    doc.setBrush(b.copyWith(size: size));
    app.toasts.show('Brush size ${size.round()}');
  }

  void toggleOnion() {
    final b = doc.project.brush;
    doc.setBrush(b.copyWith(onion: !b.onion));
    app.toasts.show('Onion skins ${!b.onion ? 'on' : 'off'}');
  }

  void nextFrame() {
    editor.stop();
    doc.nextFrame();
    editor.scrubAudio();
  }

  void prevFrame() {
    editor.stop();
    doc.prevFrame();
    editor.scrubAudio();
  }

  // ───────────────────────────── edit menu ─────────────────────────────

  /// Runs [textAction] when a text field is focused, else [docAction].
  void _textOr(Intent textIntent, VoidCallback docAction) {
    if (textEditingFocused()) {
      final ctx = FocusManager.instance.primaryFocus?.context;
      if (ctx != null) Actions.maybeInvoke(ctx, textIntent);
      return;
    }
    docAction();
  }

  void undo() => _textOr(const UndoTextIntent(SelectionChangedCause.keyboard), () {
    editor.activeTool?.cancel();
    editor.stop();
    doc.undo();
    editor.clearSelection();
  });

  void redo() => _textOr(const RedoTextIntent(SelectionChangedCause.keyboard), () {
    editor.activeTool?.cancel();
    editor.stop();
    doc.redo();
    editor.clearSelection();
  });

  void copy() => _textOr(CopySelectionTextIntent.copy, () {
    if (sel.copy()) return;
    if (doc.keySelection.isNotEmpty) {
      doc.copyKeys();
    } else {
      final id = doc.activeId;
      if (id != null) doc.copyFrame(id, doc.frame);
    }
  });

  void cut() => _textOr(const CopySelectionTextIntent.cut(SelectionChangedCause.keyboard), () {
    if (sel.cut()) return;
    if (doc.keySelection.isNotEmpty) doc.cutKeys();
  });

  void paste() => _textOr(const PasteTextIntent(SelectionChangedCause.keyboard), () {
    if (sel.paste()) return;
    if (doc.hasKeyClipboard) {
      if (doc.keySelection.isNotEmpty || doc.activeId == null) {
        doc.pasteKeys();
      } else {
        doc.pasteFrame(doc.activeId!, doc.frame);
      }
    }
  });

  void selectAll() => _textOr(const SelectAllTextIntent(SelectionChangedCause.keyboard), () {
    if (!editor.tool.isSelectFamily) editor.setTool(ToolId.select);
    sel.selectAllShapes();
  });

  void deleteSelection() {
    if (sel.deleteSelection()) return;
    if (doc.keySelection.isNotEmpty) doc.deleteSelectedKeys();
  }

  void pathOp(bool Function(SelectionActions a) op) {
    if (!sel.hasSelection) {
      app.toasts.show('Select items first');
      return;
    }
    op(sel);
  }

  void boolean(BoolOp op) => pathOp((a) => a.boolean(op));
  void align(AlignMode m) => pathOp((a) => a.align(m));

  // ───────────────────────────── colours ─────────────────────────────

  void pickColor(bool isFill) {
    app.toasts.show('Click the canvas to sample a ${isFill ? 'fill' : 'stroke'} colour');
    editor.startEyedropper((c) {
      final hex = c.toHex();
      if (sel.hasSelection) {
        sel.applyStyle(isFill ? ops.SetFillColor(c) : ops.SetStrokeColor(c));
      } else {
        final b = doc.project.brush;
        doc.setBrush(isFill ? b.copyWith(fillColor: c) : b.copyWith(strokeColor: c));
      }
      app.toasts.show('${isFill ? 'Fill' : 'Stroke'} colour $hex');
    });
  }

  SelectionStyle? _readStyle() {
    final s = sel.readStyle();
    if (s == null) return null;
    return SelectionStyle(
      count: doc.selection.length,
      strokeColor: s.strokeColor,
      fillColor: s.fillColor,
      width: s.width,
      autoStroke: s.stroke,
      autoFill: s.fill,
      texture: s.texture,
    );
  }

  DateTime _lastStyleEdit = DateTime.fromMillisecondsSinceEpoch(0);

  void _applyStyle(SelectionStyleChange c) {
    // Rapid successive edits (slider drags) merge into one undo step.
    final now = DateTime.now();
    var merge = now.difference(_lastStyleEdit).inMilliseconds < 600;
    _lastStyleEdit = now;
    void apply(ops.StyleChange change) {
      sel.applyStyle(change, merge: merge);
      merge = true;
    }

    if (c.stroke != null) {
      apply(ops.EnableStroke(c.stroke!, c.strokeColor ?? doc.project.brush.strokeColor));
    } else if (c.strokeColor != null) {
      apply(ops.SetStrokeColor(c.strokeColor!));
    }
    if (c.fill != null) {
      apply(ops.EnableFill(c.fill!, c.fillColor ?? doc.project.brush.fillColor));
    } else if (c.fillColor != null) {
      apply(ops.SetFillColor(c.fillColor!));
    }
    if (c.width != null) apply(ops.SetWidth(c.width!));
    if (c.setTexture) apply(ops.SetTexture(c.texture));
  }

  InspectorCallbacks inspectorCallbacks(BuildContext context) => InspectorCallbacks(
    pickColor: pickColor,
    refreshBrushes: () async {
      final n = await app.brushes.load();
      app.renderer.brushesChanged();
      app.toasts.show('$n brush${n == 1 ? '' : 'es'} loaded');
    },
    openBrushFolder: openBrushFolder,
    selectionStyle: _readStyle,
    applySelectionStyle: _applyStyle,
    loadAudio: app.loadAudio,
    removeAudio: () => unawaited(removeAudio()),
    onPrefsChanged: (prefs) {
      editor.prefs = prefs;
      unawaited(app.savePrefs());
    },
    theme: () => app.prefs.theme,
    setTheme: (t) {
      unawaited(app.prefs.setTheme(t));
      themeMode.value = t;
    },
    editShortcuts: () => unawaited(editShortcuts()),
    export: (r) => unawaited(export(r)),
    toast: app.toasts.show,
  );

  /// 'system' | 'light' | 'dark' (listened to by the app root).
  late final themeMode = ValueNotifier<String>(app.prefs.theme);

  Future<void> openBrushFolder() async {
    final dir = app.brushes.userFolder;
    if (dir == null) return;
    await Directory(dir).create(recursive: true);
    if (app.files.documentBased) {
      app.toasts.show('Add brush PNGs in Files › On My iPad › Pompedin › Brushes');
      return;
    }
    if (Platform.isMacOS) {
      await Process.run('open', [dir]);
    } else if (Platform.isWindows) {
      await Process.run('explorer', [dir]);
    } else {
      await Process.run('xdg-open', [dir]);
    }
  }

  Future<void> removeAudio() async {
    final ctx = _ctx;
    if (ctx == null || doc.project.audio == null) return;
    final ok = await confirm(
      ctx,
      title: 'Remove Audio',
      message: 'Remove the soundtrack from this project?',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!ok) return;
    editor.stop();
    app.removeAudio();
    app.toasts.show('Audio removed');
  }

  // ───────────────────────────── dialogs ─────────────────────────────

  Future<void> about() async {
    final ctx = _ctx;
    if (ctx != null) await showAboutPompedin(ctx, version: appVersion);
  }

  Future<void> help() async {
    final ctx = _ctx;
    if (ctx != null) await showHelp(ctx, keymap: app.keymap);
  }

  Future<void> gettingStarted() async {
    final ctx = _ctx;
    if (ctx == null) return;
    await showGettingStarted(ctx);
    await app.prefs.setOnboarded();
  }

  Future<void> editShortcuts() async {
    final ctx = _ctx;
    if (ctx != null) await showShortcutsEditor(ctx, keymap: app.keymap, toast: app.toasts.show);
  }

  /// Shows an inspector page (and the inspector if hidden).
  /// Opens the inspector sidebar if hidden (set by the shell).
  VoidCallback? revealInspector;

  void showInspector(InspectorPage page) {
    revealInspector?.call();
    inspectorKey.currentState?.showPage(page);
  }

  // ───────────────────────────── export ─────────────────────────────

  Rgba get _bg => editor.prefs.canvasBackground;
  bool get _transparent => editor.prefs.transparentBackground;

  /// Toolbar / ⌘E shortcut: full-length MP4 at canvas size.
  Future<void> exportVideo([BuildContext? _]) => export(
    ExportRequest(
      kind: ExportKind.mp4,
      from: 0,
      to: doc.project.length - 1,
      scale: 1,
      gif: GifOptions.forFps(doc.project.fps),
      sheet: const SpritesheetOptions(),
      preset: ExportPreset.canvas,
    ),
  );

  bool _exporting = false;

  Future<void> export(ExportRequest r) async {
    if (_exporting) {
      app.toasts.show('An export is already running');
      return;
    }
    editor.stop();
    final project = doc.project;
    final range = ExportRange.fromUi(from1: r.from + 1, to1: r.to + 1, frameCount: project.length);
    final base = doc.filePath == null ? 'animation' : p.basenameWithoutExtension(doc.filePath!);
    _exporting = true;
    try {
      switch (r.kind) {
        case ExportKind.framePng:
          final loc = await files.exportPath('frame_${doc.frame + 1}.png', _png);
          if (loc == null) return;
          final path = _withExt(loc, 'png');
          await exporter.exportPng(
            project,
            doc.frame,
            path,
            background: _bg,
            transparent: _transparent,
          );
          if (await files.deliver([path])) app.toasts.show('Frame saved');
        case ExportKind.pngSequence:
          final dir = await files.exportDirectory();
          if (dir == null) return;
          final n = await _withProgress(
            'Exporting PNG sequence…',
            (progress, cancel) => exporter.exportSequence(
              project,
              dir,
              range,
              r.scale,
              background: _bg,
              transparent: _transparent,
              progress: (d, t) => progress(d / t, 'Frame $d of $t'),
              cancel: cancel,
            ),
          );
          if (n != null && await files.deliver([dir])) {
            app.toasts.show('Sequence exported ($n frames)');
          }
        case ExportKind.gif:
          final loc = await files.exportPath('$base.gif', _gif);
          if (loc == null) return;
          final path = _withExt(loc, 'gif');
          final n = await _withProgress(
            'Exporting animated GIF…',
            (progress, cancel) => exporter.exportGif(
              project,
              path,
              range,
              r.scale,
              options: r.gif,
              background: _bg,
              transparent: _transparent,
              progress: (d, t) => progress(d / t * 0.8, 'Rendering frame $d of $t'),
              onEncoding: () => progress(0.85, 'Encoding GIF…'),
              cancel: cancel,
            ),
          );
          if (n != null && await files.deliver([path])) app.toasts.show('GIF exported ($n frames)');
        case ExportKind.spritesheet:
          final (fw, fh) = exportSize(project.width, project.height, r.scale);
          final layout = SpritesheetLayout(
            count: range.count,
            frameWidth: fw,
            frameHeight: fh,
            options: r.sheet,
          );
          if (layout.tooLarge) {
            await _error(
              'Spritesheet too large',
              'The sheet would be ${layout.width}×${layout.height} px (limit '
                  '$spritesheetMaxSize px). Try fewer columns or a smaller scale.',
            );
            return;
          }
          final loc = await files.exportPath(layout.fileName, _png);
          if (loc == null) return;
          final path = _withExt(loc, 'png');
          final out = await _withProgress(
            'Exporting spritesheet…',
            (progress, cancel) => exporter.exportSpritesheet(
              project,
              path,
              range,
              r.scale,
              options: r.sheet,
              background: _bg,
              transparent: _transparent,
              progress: (d, t) => progress(d / t, 'Frame $d of $t'),
              cancel: cancel,
            ),
          );
          if (out != null && await files.deliver([path])) {
            app.toasts.show('Spritesheet saved (${out.cols}×${out.rows}, ${out.count} frames)');
          }
        case ExportKind.mp4:
          final loc = await files.exportPath('$base.mp4', _mp4);
          if (loc == null) return;
          final path = _withExt(loc, 'mp4');
          final ok = await _withProgress('Exporting video…', (progress, cancel) async {
            await exporter.exportMp4(
              project,
              path,
              range: range,
              scale: r.scale,
              background: _bg,
              transparent: _transparent,
              progress: progress,
              cancel: cancel,
            );
            return true;
          });
          if (ok == true && await files.deliver([path])) {
            app.toasts.show('Video exported — ${p.basename(path)}');
          }
      }
    } on ExportCancelled {
      app.toasts.show('Export cancelled');
    } on ExportException catch (e) {
      await _error('Export failed', e.message);
    } on Object catch (e) {
      await _error('Export failed', '$e');
    } finally {
      _exporting = false;
    }
  }

  FileHost get files => app.files;

  static const _png = XTypeGroup(
    label: 'PNG',
    extensions: ['png'],
    uniformTypeIdentifiers: ['public.png'],
  );
  static const _gif = XTypeGroup(
    label: 'GIF',
    extensions: ['gif'],
    uniformTypeIdentifiers: ['com.compuserve.gif'],
  );
  static const _mp4 = XTypeGroup(
    label: 'MPEG-4 Video',
    extensions: ['mp4'],
    uniformTypeIdentifiers: ['public.mpeg-4'],
  );

  static String _withExt(String path, String ext) =>
      p.extension(path).toLowerCase() == '.$ext' ? path : '$path.$ext';

  Future<void> _error(String title, String message) => app.prompts.showError(title, message);

  /// Shows a native progress sheet with Cancel while [job] runs.
  Future<T?> _withProgress<T>(
    String title,
    Future<T> Function(void Function(double, String) progress, CancelToken cancel) job,
  ) async {
    final ctx = _ctx;
    final cancel = CancelToken();
    final value = ValueNotifier<(double, String)>((0, 'Preparing…'));
    if (ctx == null) {
      return job((v, s) {}, cancel);
    }
    final nav = Navigator.of(ctx);
    unawaited(
      showMacosSheet<void>(
        context: ctx,
        barrierDismissible: false,
        builder: (context) => _ProgressSheet(title: title, value: value, onCancel: cancel.cancel),
      ),
    );
    try {
      return await job((v, s) => value.value = (v.clamp(0, 1), s), cancel);
    } finally {
      nav.pop();
      value.dispose();
    }
  }
}

class _ProgressSheet extends StatelessWidget {
  const _ProgressSheet({required this.title, required this.value, required this.onCancel});

  final String title;
  final ValueNotifier<(double, String)> value;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final typo = MacosTheme.of(context).typography;
    // Size the sheet to its content (about 480×164) on any screen.
    final size = MediaQuery.sizeOf(context);
    return MacosSheet(
      insetPadding: EdgeInsets.symmetric(
        horizontal: ((size.width - 480) / 2).clamp(24, double.infinity),
        vertical: ((size.height - 164) / 2).clamp(24, double.infinity),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ValueListenableBuilder(
          valueListenable: value,
          builder: (context, v, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: typo.headline),
              const SizedBox(height: 16),
              ProgressBar(value: v.$1 * 100),
              const SizedBox(height: 8),
              Text(v.$2, style: typo.caption1.copyWith(color: secondaryLabelColor(context))),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerRight,
                child: PushButton(
                  controlSize: ControlSize.regular,
                  secondary: true,
                  onPressed: onCancel,
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
