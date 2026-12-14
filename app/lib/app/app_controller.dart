import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/document/document.dart';
import '../core/io/format.dart';
import '../core/model/layer.dart';
import '../core/model/project.dart';
import '../core/model/drawing.dart';
import '../core/geometry/bezier.dart';
import '../editor/editor.dart';
import '../render/assets.dart';
import '../render/scene.dart';
import '../services/preferences.dart';
import '../services/platform/file_host.dart';
import '../services/project_store.dart';
import 'keymap.dart';
import 'toast.dart';
import 'window_channel.dart';

/// Answers to "save changes?" prompts.
enum UnsavedAnswer { save, discard, cancel }

/// UI hooks the controller needs (implemented by the shell, faked in tests).
abstract class AppPrompts {
  Future<UnsavedAnswer> askUnsaved({required bool untitled});
  Future<bool> confirm(String title, String message, {String confirmLabel, bool destructive});
  Future<void> showError(String title, String message);

  /// Asks for a line of text (e.g. a project name); null if cancelled.
  Future<String?> askText(String title, {String? message, String initial, String confirmLabel});
}

/// Owns the document, editor, renderer and everything around file I/O:
/// new/open/save, autosave + crash recovery, image & audio import.
class AppController extends ChangeNotifier {
  AppController({
    required this.prefs,
    required this.store,
    required this.prompts,
    ToolFactory? tools,
    AudioEngine? audio,
    BrushLibrary? brushes,
    this.window,
    FileHost? files,
  }) : brushes = brushes ?? BrushLibrary(),
       files = files ?? const DesktopFileHost(),
       keymap = Keymap(prefs.keymap) {
    images = ImageStore();
    renderer = SceneRenderer(brushes: this.brushes, images: images);
    editor = Editor(doc: Document(), tools: tools, audio: audio);
    editor.prefs = prefs.workspace;
    editor.shapePainter = renderer.shapes;
    doc.onNotice = toasts.show;
    doc.addListener(_onDoc);
    keymap.addListener(() => prefs.setKeymap(keymap.overrides));
    this.brushes.addListener(renderer.brushesChanged);
  }

  final Preferences prefs;
  final ProjectStore store;
  final AppPrompts prompts;
  final WindowChannel? window;

  /// Save panels (desktop) or the app's Documents folder + share sheet (iPad).
  final FileHost files;
  final BrushLibrary brushes;
  final Keymap keymap;
  final toasts = ToastController();
  late final ImageStore images;
  late final SceneRenderer renderer;
  late final Editor editor;

  Document get doc => editor.doc;
  Timer? _autosave;
  bool _busy = false;
  String? _lastTitle;
  bool? _lastDirty;
  Map<String, Asset>? _syncedAssets;
  Asset? _loadedAudio;

  static const autosaveInterval = Duration(seconds: 60);
  static final projectTypes = [
    const XTypeGroup(
      label: 'Pompedin Project',
      extensions: ['pompedin', 'json'],
      uniformTypeIdentifiers: ['com.cinemint.pompedin.project', 'public.json'],
    ),
  ];

  String get title {
    final path = doc.filePath;
    return path == null ? 'Untitled' : p.basenameWithoutExtension(path);
  }

  void _onDoc() {
    final project = doc.project;
    if (!identical(project.assets, _syncedAssets)) {
      _syncedAssets = project.assets;
      images.sync(project.assets);
    }
    if (!identical(project.audio, _loadedAudio)) {
      _loadedAudio = project.audio;
      final audio = editor.audio;
      if (audio != null) {
        unawaited(
          audio.load(project.audio).then((_) {
            if (identical(doc.project.audio, project.audio)) editor.audioLoaded();
          }),
        );
      }
    }
    if (editor.audio != null) editor.audio!.volume = project.audioVolume;
    if (_lastTitle != doc.filePath || _lastDirty != doc.dirty) {
      _lastTitle = doc.filePath;
      _lastDirty = doc.dirty;
      unawaited(window?.setDocument(doc.filePath, doc.dirty));
      notifyListeners();
    }
  }

  /// Startup: brushes, recovery offer, files opened from Finder, autosave.
  Future<void> start() async {
    unawaited(brushes.load().then((_) => renderer.brushesChanged()));
    final pending = await window?.pendingOpenFiles() ?? const [];
    final recovered = await store.recoverable();
    if (files.documentBased && pending.isEmpty) {
      // iPad apps are killed while suspended, so there is no "clean exit":
      // pick up where the user left off without asking.
      if (recovered != null) {
        _load(recovered, store.recoverableOrigin(), dirty: true);
      } else {
        final host = files;
        final recent = prefs.recentFiles.firstOrNull;
        final last = recent == null
            ? null
            : host is MobileFileHost
            ? host.relocate(recent)
            : recent;
        if (last != null && File(last).existsSync()) await openPath(last, confirmed: true);
      }
    } else if (recovered != null &&
        await prompts.confirm(
          'Recover unsaved work?',
          'Pompedin didn’t shut down cleanly last time. Do you want to restore the '
              'autosaved project?',
          confirmLabel: 'Recover',
        )) {
      _load(recovered, null, dirty: true);
      toasts.show('Recovered autosaved project');
    } else {
      await store.clearAutosave();
    }
    if (pending.isNotEmpty) await openPath(pending.last);
    _autosave = Timer.periodic(autosaveInterval, (_) => autosaveNow());
  }

  /// The app is going to the background (iPad): save a named document in
  /// place, as iPad apps do, and autosave an untitled one for recovery.
  Future<void> backgroundSave() async {
    if (!doc.dirty) return;
    final path = doc.filePath;
    if (files.documentBased && path != null && path.endsWith('.${ProjectStore.extension}')) {
      try {
        await store.save(doc.project, path);
        doc.markSaved(path);
        await store.clearAutosave();
        return;
      } on Object catch (e) {
        debugPrint('background save failed: $e');
      }
    }
    await autosaveNow();
  }

  Future<void> autosaveNow() async {
    if (!doc.dirty) return;
    try {
      await store.autosave(doc.project, origin: doc.filePath);
    } on Object catch (e) {
      debugPrint('autosave failed: $e');
    }
  }

  void _load(Project project, String? path, {bool dirty = false}) {
    editor.stop();
    doc.load(project, path: path, dirty: dirty);
    unawaited(renderer.prepare(project));
    editor.fitToScreen();
    if (path != null) unawaited(prefs.addRecent(path));
  }

  // ───────────────────────────── file commands ─────────────────────────────

  /// Resolves unsaved changes. Returns false if the user cancelled.
  Future<bool> _confirmDiscard() async {
    if (!doc.dirty) return true;
    final a = await prompts.askUnsaved(untitled: doc.filePath == null);
    switch (a) {
      case UnsavedAnswer.cancel:
        return false;
      case UnsavedAnswer.discard:
        return true;
      case UnsavedAnswer.save:
        return save();
    }
  }

  Future<void> newProject() async {
    if (!await _confirmDiscard()) return;
    _load(Project.blank(), null);
  }

  Future<void> open() async {
    if (!await _confirmDiscard()) return;
    final f = await openFile(acceptedTypeGroups: projectTypes);
    if (f == null) return;
    final host = files;
    await openPath(host is MobileFileHost ? host.adopt(f.path) : f.path, confirmed: true);
  }

  Future<void> openPath(String path, {bool confirmed = false}) async {
    if (!confirmed && !await _confirmDiscard()) return;
    final host = files;
    if (host is MobileFileHost) path = host.relocate(path) ?? path;
    try {
      final r = await store.open(path);
      if (r.fromBackup != null) {
        final ok = await prompts.confirm(
          'This project is damaged',
          '“${p.basename(path)}” couldn’t be read, but a backup '
              '(${p.basename(r.fromBackup!)}) is available. Open the backup instead?',
          confirmLabel: 'Open Backup',
        );
        if (!ok) return;
        // Keep the original path so the next save repairs the file.
        _load(r.project, path, dirty: true);
        toasts.show('Opened backup — save to repair the file');
        return;
      }
      _load(r.project, path);
      toasts.show('Opened ${p.basename(path)}');
    } on ProjectFormatException catch (e) {
      await prompts.showError('Couldn’t open “${p.basename(path)}”', e.message);
    } on FileSystemException catch (e) {
      await prompts.showError('Couldn’t open “${p.basename(path)}”', e.message);
    }
  }

  /// Saves to the current path (or asks for one). Returns success.
  Future<bool> save() async {
    final path = doc.filePath;
    if (path == null || !path.endsWith('.${ProjectStore.extension}')) return saveAs();
    return _saveTo(path);
  }

  Future<bool> saveAs() async {
    final host = files;
    if (host is MobileFileHost) {
      final name = await prompts.askText(
        doc.filePath == null ? 'Save Project' : 'Save a Copy',
        message: 'Projects are saved in Files › On My iPad › Pompedin.',
        initial: doc.filePath == null ? 'Untitled' : title,
        confirmLabel: 'Save',
      );
      if (name == null) return false;
      final path = host.projectPath(name, ProjectStore.extension);
      if (path != doc.filePath &&
          File(path).existsSync() &&
          !await prompts.confirm(
            '“${p.basename(path)}” already exists',
            'Do you want to replace it?',
            confirmLabel: 'Replace',
            destructive: true,
          )) {
        return false;
      }
      return _saveTo(path);
    }
    final suggested = '${doc.filePath == null ? 'Untitled' : title}.${ProjectStore.extension}';
    final loc = await getSaveLocation(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'Pompedin Project', extensions: [ProjectStore.extension]),
      ],
      suggestedName: suggested,
      initialDirectory: doc.filePath == null ? null : p.dirname(doc.filePath!),
    );
    if (loc == null) return false;
    var path = loc.path;
    if (p.extension(path).isEmpty) path = '$path.${ProjectStore.extension}';
    return _saveTo(path);
  }

  Future<bool> _saveTo(String path) async {
    if (_busy) return false;
    _busy = true;
    try {
      await store.save(doc.project, path);
      doc.markSaved(path);
      await store.clearAutosave();
      unawaited(prefs.addRecent(path));
      toasts.show('Saved ${p.basename(path)}');
      return true;
    } on Object catch (e) {
      await prompts.showError('Couldn’t save', '$e');
      return false;
    } finally {
      _busy = false;
    }
  }

  /// Window close / Cmd+Q: offer to save first. Returns true if allowed.
  Future<bool> canClose() async {
    editor.stop();
    if (!await _confirmDiscard()) return false;
    await store.clearAutosave();
    return true;
  }

  // ───────────────────────────── import ─────────────────────────────

  static const imageTypes = [
    XTypeGroup(
      label: 'Images',
      extensions: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'],
      uniformTypeIdentifiers: ['public.image'],
    ),
  ];

  /// Imports an image as a new image layer above the active one.
  Future<void> importImage() async {
    final f = await openFile(acceptedTypeGroups: imageTypes);
    if (f == null) return;
    await importImageBytes(await f.readAsBytes(), f.name);
  }

  Future<void> importImageBytes(Uint8List bytes, String name) async {
    try {
      final img = await decodeImage(bytes);
      final project = doc.project;
      final id = 'img${project.nextId}_${DateTime.now().millisecondsSinceEpoch}';
      final ext = p.extension(name).toLowerCase().replaceFirst('.', '');
      final asset = Asset(
        id: id,
        bytes: bytes,
        name: name,
        mime: 'image/${ext == 'jpg' ? 'jpeg' : ext}',
      );
      doc.checkpoint();
      doc.update(project.copyWith(assets: {...project.assets, id: asset}));
      final layer = doc.addLayer(
        name: p.basenameWithoutExtension(name),
        kind: LayerKind.image,
        imageId: id,
      );
      // Fit the image inside the canvas, centred.
      final s = [
        1.0,
        project.width / img.width,
        project.height / img.height,
      ].reduce((a, b) => a < b ? a : b);
      final m = Affine.translation(project.width / 2, project.height / 2) * Affine.scaling(s, s);
      final l = doc.project.drawLayer(layer.id)!;
      doc.update(doc.project.replaceLayer(l.withFrame(0, Drawing(const [], imageMatrix: m))));
      toasts.show('Imported ${p.basename(name)}');
    } on Object catch (e) {
      await prompts.showError('Couldn’t import image', '$e');
    }
  }

  static const audioTypes = [
    XTypeGroup(
      label: 'Audio',
      extensions: ['wav', 'mp3', 'ogg', 'm4a', 'aac', 'flac'],
      uniformTypeIdentifiers: ['public.audio'],
    ),
  ];

  Future<void> loadAudio() async {
    final f = await openFile(acceptedTypeGroups: audioTypes);
    if (f == null) return;
    final bytes = await f.readAsBytes();
    final ext = p.extension(f.name).toLowerCase().replaceFirst('.', '');
    final mime = switch (ext) {
      'mp3' => 'audio/mpeg',
      'm4a' || 'aac' => 'audio/mp4',
      _ => 'audio/$ext',
    };
    doc.setAudio(Asset(id: 'audio', bytes: bytes, name: f.name, mime: mime));
    toasts.show('Loaded ${f.name}');
  }

  void removeAudio() {
    if (doc.project.audio == null) return;
    doc.setAudio(null);
  }

  Future<void> savePrefs() => prefs.setWorkspace(editor.prefs);

  @override
  void dispose() {
    _autosave?.cancel();
    doc.removeListener(_onDoc);
    editor.audio?.dispose();
    editor.dispose();
    images.dispose();
    super.dispose();
  }
}
