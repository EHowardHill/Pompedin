/// Where files come from and go to: native save panels on the desktop;
/// on iPad, projects live in the app's Documents folder (shown in the Files
/// app) and exports are handed to the share sheet.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;

import 'native_media.dart';

abstract class FileHost {
  const FileHost();

  /// The host for this platform. [documentsDir] is used on iOS.
  factory FileHost.forPlatform({String? documentsDir, String? tempDir}) =>
      Platform.isIOS && documentsDir != null
      ? MobileFileHost(documentsDir: documentsDir, tempDir: tempDir ?? Directory.systemTemp.path)
      : const DesktopFileHost();

  /// Projects are kept in an app-owned folder and named in-app (iPad)
  /// instead of with a save panel.
  bool get documentBased;

  /// App-owned project folder (iPad), else null.
  String? get documentsDir;

  /// Where to write an export called [suggestedName], or null if cancelled.
  Future<String?> exportPath(String suggestedName, XTypeGroup type);

  /// Folder for a PNG sequence, or null if cancelled.
  Future<String?> exportDirectory();

  /// Hands finished export files to the user (share sheet on iPad).
  /// False if the user dismissed it.
  Future<bool> deliver(List<String> paths);
}

class DesktopFileHost extends FileHost {
  const DesktopFileHost();

  @override
  bool get documentBased => false;

  @override
  String? get documentsDir => null;

  @override
  Future<String?> exportPath(String suggestedName, XTypeGroup type) async =>
      (await getSaveLocation(suggestedName: suggestedName, acceptedTypeGroups: [type]))?.path;

  @override
  Future<String?> exportDirectory() => getDirectoryPath(confirmButtonText: 'Export Here');

  @override
  Future<bool> deliver(List<String> paths) async => true;
}

class MobileFileHost extends FileHost {
  MobileFileHost({required this.documentsDir, required this.tempDir, NativeMedia? media})
    : _media = media ?? const NativeMedia();

  @override
  final String documentsDir;
  final String tempDir;
  final NativeMedia _media;

  @override
  bool get documentBased => true;

  Directory _freshExportDir() {
    final d = Directory(p.join(tempDir, 'Exports'));
    if (d.existsSync()) d.deleteSync(recursive: true);
    return d..createSync(recursive: true);
  }

  @override
  Future<String?> exportPath(String suggestedName, XTypeGroup type) async =>
      p.join(_freshExportDir().path, suggestedName);

  @override
  Future<String?> exportDirectory() async {
    final d = Directory(p.join(_freshExportDir().path, 'Frames'))..createSync();
    return d.path;
  }

  @override
  Future<bool> deliver(List<String> paths) {
    final files = <String>[];
    for (final path in paths) {
      if (FileSystemEntity.isDirectorySync(path)) {
        files.addAll(
          Directory(path).listSync().whereType<File>().map((f) => f.path).toList()..sort(),
        );
      } else {
        files.add(path);
      }
    }
    return _media.share(files);
  }

  /// A path in [documentsDir] for a project named [name] (extension added).
  String projectPath(String name, String extension) {
    var n = name.trim().replaceAll(RegExp(r'[/\\:]'), '-');
    if (n.isEmpty) n = 'Untitled';
    if (p.extension(n).toLowerCase() == '.$extension') n = p.basenameWithoutExtension(n);
    return p.join(documentsDir, '$n.$extension');
  }

  /// Copies a file picked from outside the app into [documentsDir] (keeping
  /// its name, adding " 2", " 3"… on clashes) and returns the new path.
  /// Files already inside are returned as-is.
  String adopt(String path) {
    if (p.isWithin(documentsDir, path)) return path;
    final ext = p.extension(path);
    final base = p.basenameWithoutExtension(path);
    var dest = p.join(documentsDir, '$base$ext');
    // The picker hands out copies, even of files that are already ours:
    // reuse an identical file instead of making "Name 2".
    if (_sameContent(path, dest)) return dest;
    for (var i = 2; File(dest).existsSync(); i++) {
      dest = p.join(documentsDir, '$base $i$ext');
    }
    Directory(documentsDir).createSync(recursive: true);
    File(path).copySync(dest);
    return dest;
  }

  static bool _sameContent(String a, String b) {
    final fa = File(a), fb = File(b);
    if (!fb.existsSync() || fa.lengthSync() != fb.lengthSync()) return false;
    final x = fa.readAsBytesSync(), y = fb.readAsBytesSync();
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  /// Re-points [path] into [documentsDir] when the app container moved
  /// (iOS changes it between installs); null if the file is gone.
  String? relocate(String path) {
    if (File(path).existsSync()) return path;
    final moved = p.join(documentsDir, p.basename(path));
    return File(moved).existsSync() ? moved : null;
  }
}
