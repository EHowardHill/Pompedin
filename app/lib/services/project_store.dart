import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/io/format.dart';
import '../core/model/project.dart';

/// Result of opening a file: the project, plus whether it came from a
/// backup because the main file was unreadable.
class OpenResult {
  const OpenResult(this.project, this.path, {this.fromBackup});
  final Project project;
  final String path;

  /// The backup file actually read, when the main file was corrupt.
  final String? fromBackup;
}

/// Disk persistence for projects: atomic writes with three rolling
/// backups (`name.pomp.bak1..3`), autosave and crash recovery.
class ProjectStore {
  ProjectStore(this.supportDir);

  /// Application Support directory (autosave lives in `projects/`).
  final String supportDir;

  static const extension = 'pompedin';
  static const backups = 3;

  String get autosavePath => p.join(supportDir, 'projects', 'autosave.json');

  static List<String> backupPaths(String path) => [
    for (var i = 1; i <= backups; i++) '$path.bak$i',
  ];

  /// Writes [project] to [path] atomically, rotating `.bak1..3` first.
  /// A crash mid-write can never leave a truncated project behind.
  static Future<void> writeAtomic(String path, String contents) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final tmp = File('$path.tmp-${DateTime.now().microsecondsSinceEpoch}');
    await tmp.writeAsString(contents, flush: true);
    // Rotate backups only after the new content is safely on disk.
    if (await file.exists()) {
      final b = backupPaths(path);
      for (var i = b.length - 1; i > 0; i--) {
        final src = File(b[i - 1]);
        if (await src.exists()) await src.rename(b[i]);
      }
      await file.copy(b.first);
    }
    await tmp.rename(path);
  }

  Future<void> save(Project project, String path) =>
      writeAtomic(path, ProjectFormat.encode(project, pretty: false));

  /// Opens [path]; if it is unreadable, the newest readable backup is
  /// returned with [OpenResult.fromBackup] set (callers should ask).
  Future<OpenResult> open(String path) async {
    try {
      return OpenResult(await _read(path), path);
    } on Object catch (primary) {
      for (final b in backupPaths(path)) {
        if (!File(b).existsSync()) continue;
        try {
          return OpenResult(await _read(b), path, fromBackup: b);
        } on Object {
          continue;
        }
      }
      if (primary is ProjectFormatException) rethrow;
      throw ProjectFormatException('Could not read the project: $primary');
    }
  }

  Future<Project> _read(String path) async {
    final text = await File(path).readAsString();
    final project = ProjectFormat.decode(text);
    if (project.layers.isEmpty) {
      throw const ProjectFormatException('The project has no layers.');
    }
    return project;
  }

  /// Writes the crash-recovery copy. [origin] is the project file it
  /// belongs to, if saved, so recovery can keep the document's name.
  Future<void> autosave(Project project, {String? origin}) async {
    await writeAtomic(autosavePath, ProjectFormat.encode(project));
    final o = File(_originPath);
    if (origin != null) {
      await o.writeAsString(origin, flush: true);
    } else if (o.existsSync()) {
      await o.delete();
    }
  }

  String get _originPath => '$autosavePath.origin';

  /// The project file the autosave belongs to, if it was saved and exists.
  String? recoverableOrigin() {
    final o = File(_originPath);
    if (!o.existsSync()) return null;
    final path = o.readAsStringSync().trim();
    return path.isNotEmpty && File(path).existsSync() ? path : null;
  }

  /// The autosave left by a session that didn't exit cleanly, if any.
  Future<Project?> recoverable() async {
    for (final path in [autosavePath, ...backupPaths(autosavePath)]) {
      if (!File(path).existsSync()) continue;
      try {
        return await _read(path);
      } on Object {
        continue;
      }
    }
    return null;
  }

  /// Called on clean exit / after recovery is declined.
  Future<void> clearAutosave() async {
    for (final path in [autosavePath, _originPath, ...backupPaths(autosavePath)]) {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    }
  }
}
