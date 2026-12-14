import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/app/app_controller.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/editor/editor.dart';
import 'package:path/path.dart' as p;
import 'package:pompedin/services/platform/file_host.dart';
import 'package:pompedin/services/preferences.dart';
import 'package:pompedin/services/project_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SlowAudio implements AudioEngine {
  final gate = Completer<void>();
  bool _loaded = false;
  @override
  bool get loaded => _loaded;
  @override
  double get duration => _loaded ? 2 : 0;
  @override
  List<double> peaks(int fps) => _loaded ? List.filled(2 * fps, 0.5) : const [];
  @override
  Future<void> load(Asset? audio) async {
    _loaded = false;
    await gate.future;
    _loaded = audio != null;
  }

  @override
  Future<void> play(double fromSeconds) async {}
  @override
  Future<void> playSnippet(double fromSeconds, double seconds) async {}
  @override
  Future<void> stop() async {}
  @override
  double? get position => null;
  @override
  set volume(double v) {}
  @override
  void dispose() {}
}

class _Prompts implements AppPrompts {
  int confirms = 0;
  @override
  Future<UnsavedAnswer> askUnsaved({required bool untitled}) async => UnsavedAnswer.cancel;
  @override
  Future<bool> confirm(
    String t,
    String m, {
    String confirmLabel = '',
    bool destructive = false,
  }) async {
    confirms++;
    return false;
  }

  @override
  Future<void> showError(String t, String m) async {}
  @override
  Future<String?> askText(
    String t, {
    String? message,
    String initial = '',
    String confirmLabel = '',
  }) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('editor notifies when a soundtrack finishes loading', () async {
    SharedPreferences.setMockInitialValues({});
    final audio = _SlowAudio();
    final c = AppController(
      prefs: await Preferences.load(),
      store: ProjectStore(Directory.systemTemp.createTempSync('pomp').path),
      prompts: _Prompts(),
      audio: audio,
    );
    var notified = 0;
    c.doc.setAudio(Asset(id: 'audio', bytes: Uint8List(4), name: 'a.wav', mime: 'audio/wav'));
    c.editor.addListener(() => notified++);
    expect(audio.loaded, isFalse);

    audio.gate.complete();
    await pumpEventQueue();
    expect(audio.loaded, isTrue);
    expect(notified, greaterThan(0), reason: 'timeline must repaint with the waveform');
  });

  group('iPad launch', () {
    late Directory root;
    late MobileFileHost host;
    setUp(() {
      root = Directory.systemTemp.createTempSync('pomp');
      Directory(p.join(root.path, 'Documents')).createSync();
      host = MobileFileHost(
        documentsDir: p.join(root.path, 'Documents'),
        tempDir: p.join(root.path, 'tmp'),
      );
    });

    Future<AppController> controller(_Prompts prompts, ProjectStore store) async =>
        AppController(prefs: await Preferences.load(), store: store, prompts: prompts, files: host);

    test('restores autosaved work without asking', () async {
      SharedPreferences.setMockInitialValues({});
      final store = ProjectStore(p.join(root.path, 'support'));
      await store.autosave(Project.blank().copyWith(fps: 8));
      final prompts = _Prompts();
      final c = await controller(prompts, store);
      await c.start();
      expect(prompts.confirms, 0);
      expect(c.doc.project.fps, 8);
      expect(c.doc.dirty, isTrue);
      c.dispose();
    });

    test('restored work keeps the name of its project file', () async {
      SharedPreferences.setMockInitialValues({});
      final path = p.join(host.documentsDir, 'Waves.pompedin');
      final store = ProjectStore(p.join(root.path, 'support'));
      await store.save(Project.blank(), path);
      await store.autosave(Project.blank().copyWith(fps: 9), origin: path);
      final c = await controller(_Prompts(), store);
      await c.start();
      expect(c.doc.filePath, path);
      expect(c.doc.project.fps, 9);
      expect(c.doc.dirty, isTrue);
      c.dispose();
    });

    test('reopens the last project', () async {
      final path = p.join(host.documentsDir, 'Waves.pompedin');
      final store = ProjectStore(p.join(root.path, 'support'));
      await store.save(Project.blank().copyWith(fps: 6), path);
      SharedPreferences.setMockInitialValues({
        'pompedin.recent': [path],
      });
      final c = await controller(_Prompts(), store);
      await c.start();
      expect(c.doc.filePath, path);
      expect(c.doc.project.fps, 6);
      expect(c.doc.dirty, isFalse);
      c.dispose();
    });
  });
}
