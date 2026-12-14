import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pompedin/core/io/format.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/services/project_store.dart';

void main() {
  late Directory tmp;
  late ProjectStore store;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('pompedin_store');
    store = ProjectStore(tmp.path);
  });
  tearDown(() => tmp.delete(recursive: true));

  test('save then open round-trips', () async {
    final path = p.join(tmp.path, 'a.pompedin');
    await store.save(Project.blank().copyWith(fps: 24), path);
    final r = await store.open(path);
    expect(r.project.fps, 24);
    expect(r.fromBackup, isNull);
  });

  test('rotates three backups and never leaves temp files', () async {
    final path = p.join(tmp.path, 'a.pompedin');
    for (var fps = 1; fps <= 5; fps++) {
      await store.save(Project.blank().copyWith(fps: fps), path);
    }
    int fpsOf(String f) => ProjectFormat.decode(File(f).readAsStringSync()).fps;
    expect(fpsOf(path), 5);
    expect(fpsOf('$path.bak1'), 4);
    expect(fpsOf('$path.bak2'), 3);
    expect(fpsOf('$path.bak3'), 2);
    expect(File('$path.bak4').existsSync(), isFalse);
    expect(tmp.listSync().where((e) => e.path.contains('.tmp-')), isEmpty);
  });

  test('falls back to the newest readable backup', () async {
    final path = p.join(tmp.path, 'a.pompedin');
    await store.save(Project.blank().copyWith(fps: 7), path);
    await store.save(Project.blank().copyWith(fps: 8), path);
    File(path).writeAsStringSync('{ broken');
    final r = await store.open(path);
    expect(r.project.fps, 7);
    expect(r.fromBackup, '$path.bak1');
  });

  test('throws a format error when nothing is readable', () async {
    final path = p.join(tmp.path, 'bad.pompedin');
    File(path).writeAsStringSync('nope');
    expect(() => store.open(path), throwsA(isA<ProjectFormatException>()));
  });

  test('autosave, recover and clear', () async {
    expect(await store.recoverable(), isNull);
    await store.autosave(Project.blank().copyWith(length: 99));
    expect((await store.recoverable())!.length, 99);
    await store.clearAutosave();
    expect(await store.recoverable(), isNull);
  });
}
