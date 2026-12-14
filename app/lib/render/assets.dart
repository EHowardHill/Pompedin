import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../core/model/project.dart';

Future<ui.Image> decodeImage(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

/// Decoded project images (image layers, rasters), keyed by asset id.
/// Decoding is async; listeners are notified as images become ready.
class ImageStore extends ChangeNotifier {
  final _images = <String, ui.Image>{};
  final _pending = <String, Uint8List>{};

  ui.Image? operator [](String? id) => id == null ? null : _images[id];

  /// Ensures every asset in [assets] is decoded (idempotent).
  void sync(Map<String, Asset> assets) {
    for (final a in assets.values) {
      if (_images.containsKey(a.id) || identical(_pending[a.id], a.bytes)) continue;
      _pending[a.id] = a.bytes;
      decodeImage(a.bytes).then(
        (img) {
          if (!identical(_pending[a.id], a.bytes)) return;
          _pending.remove(a.id);
          _images[a.id]?.dispose();
          _images[a.id] = img;
          notifyListeners();
        },
        onError: (Object e) {
          _pending.remove(a.id);
          debugPrint('Image ${a.id} failed to decode: $e');
        },
      );
    }
  }

  /// Waits until all [assets] are decoded (exports need them).
  Future<void> ready(Map<String, Asset> assets) async {
    sync(assets);
    while (assets.keys.any((k) => !_images.containsKey(k) && _pending.containsKey(k))) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  @override
  void dispose() {
    for (final i in _images.values) {
      i.dispose();
    }
    _images.clear();
    super.dispose();
  }
}

/// Texture brush stamps: the bundled brushes plus PNGs from the user's
/// brush folder (Application Support/brush).
class BrushLibrary extends ChangeNotifier {
  BrushLibrary({this.userFolder});

  static const bundled = ['Cinemint Brush.png'];

  /// User brush folder; created on [load].
  final String? userFolder;
  final _images = <String, ui.Image>{};
  List<String> _names = const [];

  List<String> get names => _names;
  ui.Image? operator [](String? name) => name == null ? null : _images[name];

  static String label(String file) =>
      file.toLowerCase().endsWith('.png') ? file.substring(0, file.length - 4) : file;

  /// Loads bundled + user brushes. Returns the number available.
  Future<int> load() async {
    final found = <String, ui.Image>{};
    for (final name in bundled) {
      try {
        final data = await rootBundle.load('assets/brushes/$name');
        found[name] = await decodeImage(data.buffer.asUint8List());
      } catch (e) {
        debugPrint('Bundled brush $name failed: $e');
      }
    }
    final folder = userFolder;
    if (folder != null) {
      try {
        final dir = Directory(folder);
        if (!dir.existsSync()) dir.createSync(recursive: true);
        final files =
            dir
                .listSync()
                .whereType<File>()
                .where((f) => f.path.toLowerCase().endsWith('.png'))
                .toList()
              ..sort((a, b) => a.path.compareTo(b.path));
        for (final f in files) {
          try {
            found[p.basename(f.path)] = await decodeImage(await f.readAsBytes());
          } catch (e) {
            debugPrint('Brush ${f.path} failed: $e');
          }
        }
      } catch (e) {
        debugPrint('Brush folder unavailable: $e');
      }
    }
    for (final old in _images.values) {
      if (!found.values.contains(old)) old.dispose();
    }
    _images
      ..clear()
      ..addAll(found);
    _names = found.keys.toList();
    notifyListeners();
    return _names.length;
  }

  /// For tests: registers an in-memory stamp.
  @visibleForTesting
  void register(String name, ui.Image image) {
    _images[name] = image;
    _names = [..._names.where((n) => n != name), name];
    notifyListeners();
  }
}
