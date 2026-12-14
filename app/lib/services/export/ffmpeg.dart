/// FFmpeg discovery, MP4 argument building and shared export errors.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as pth;

/// A user-facing export failure (message is shown as-is in a toast/dialog).
class ExportException implements Exception {
  const ExportException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Thrown when an export is cancelled through its [CancelToken].
class ExportCancelled implements Exception {
  const ExportCancelled();
  @override
  String toString() => 'Export cancelled';
}

/// Cooperative cancellation for long exports.
class CancelToken {
  final _completer = Completer<void>();

  bool get isCancelled => _completer.isCompleted;

  /// Completes when [cancel] is called.
  Future<void> get whenCancelled => _completer.future;

  void cancel() {
    if (!_completer.isCompleted) _completer.complete();
  }

  /// Throws [ExportCancelled] if cancelled.
  void check() {
    if (isCancelled) throw const ExportCancelled();
  }
}

/// Finds an `ffmpeg` executable: (1) a binary bundled with the app,
/// (2) common install locations, (3) `which`/`where` on the PATH.
class FfmpegLocator {
  FfmpegLocator({
    this.resolvedExecutable,
    this.commonPaths,
    Future<bool> Function(String path)? exists,
    Future<String?> Function()? searchPath,
  }) : _exists = exists ?? ((path) => File(path).exists()),
       _searchPath = searchPath ?? _whichFfmpeg;

  /// Overrides [Platform.resolvedExecutable] (tests).
  final String? resolvedExecutable;

  /// Overrides [defaultCommonPaths] (tests).
  final List<String>? commonPaths;
  final Future<bool> Function(String path) _exists;
  final Future<String?> Function() _searchPath;
  Future<String?>? _cached;

  static final shared = FfmpegLocator();

  static const defaultCommonPaths = [
    '/opt/homebrew/bin/ffmpeg',
    '/usr/local/bin/ffmpeg',
    '/usr/bin/ffmpeg',
  ];

  /// Where a bundled binary lives next to [executable]: on macOS
  /// `<exe dir>/../Resources/ffmpeg`, elsewhere `<exe dir>/ffmpeg[.exe]`.
  static String bundledPath(String executable, {bool? macOS, bool? windows}) {
    final dir = pth.dirname(executable);
    if (macOS ?? Platform.isMacOS) {
      return pth.normalize(pth.join(dir, '..', 'Resources', 'ffmpeg'));
    }
    return pth.join(dir, (windows ?? Platform.isWindows) ? 'ffmpeg.exe' : 'ffmpeg');
  }

  /// Candidate paths in search order (excluding the PATH lookup).
  List<String> get candidates => [
    bundledPath(resolvedExecutable ?? Platform.resolvedExecutable),
    ...(commonPaths ?? (Platform.isWindows ? const <String>[] : defaultCommonPaths)),
  ];

  /// The ffmpeg path, or null when none is found. Cached after the first
  /// successful lookup.
  Future<String?> locate() {
    final c = _cached;
    if (c != null) return c;
    final f = _locate();
    _cached = f;
    f.then((v) {
      if (v == null && identical(_cached, f)) _cached = null;
    });
    return f;
  }

  Future<String?> _locate() async {
    for (final c in candidates) {
      try {
        if (await _exists(c)) return c;
      } catch (_) {}
    }
    try {
      final w = await _searchPath();
      if (w != null && w.isNotEmpty) return w;
    } catch (_) {}
    return null;
  }

  static Future<String?> _whichFfmpeg() async {
    final r = await Process.run(Platform.isWindows ? 'where' : 'which', ['ffmpeg']);
    if (r.exitCode != 0) return null;
    final line = (r.stdout as String)
        .split(RegExp(r'\r?\n'))
        .map((s) => s.trim())
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    return line.isEmpty ? null : line;
  }

  /// Message shown when ffmpeg cannot be found.
  static String get notFoundMessage {
    final hint = Platform.isMacOS
        ? 'Install it with Homebrew (`brew install ffmpeg`)'
        : Platform.isWindows
        ? 'Install it (e.g. `winget install ffmpeg`) and make sure it is on your PATH'
        : 'Install it via your package manager (e.g. `sudo apt install ffmpeg` or '
              '`sudo dnf install ffmpeg`)';
    return 'FFmpeg was not found. MP4 export needs FFmpeg. $hint, then try again. '
        'PNG, PNG-sequence, GIF and spritesheet exports work without it.';
  }
}

/// FFmpeg arguments for encoding raw RGBA frames piped on stdin into an
/// H.264 MP4 (spec §4.4, with range/scale support and stdin piping).
List<String> buildMp4Args({
  required int width,
  required int height,
  required int fps,
  required int frameCount,
  required String outputPath,
  String? audioPath,
  double audioVolume = 1,
}) {
  final rate = fps < 1 ? 1 : fps;
  final duration = frameCount / rate;
  return [
    '-y',
    '-hide_banner',
    '-f',
    'rawvideo',
    '-pix_fmt',
    'rgba',
    '-s',
    '${width}x$height',
    '-r',
    '$rate',
    '-i',
    '-',
    if (audioPath != null) ...['-i', audioPath],
    if (audioPath != null) ...['-map', '0:v:0', '-map', '1:a:0?'],
    '-c:v',
    'libx264',
    '-pix_fmt',
    'yuv420p',
    '-preset',
    'medium',
    '-crf',
    '18',
    '-vf',
    'pad=ceil(iw/2)*2:ceil(ih/2)*2',
    if (audioPath != null) ...[
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-filter:a',
      'volume=${audioVolume.clamp(0.0, 1.0).toStringAsFixed(2)}',
    ],
    '-t',
    duration.toStringAsFixed(4),
    '-movflags',
    '+faststart',
    outputPath,
  ];
}

/// File extension for an audio asset: from its name, else its MIME type,
/// else `mp3`.
String audioExtension(String name, String mime) {
  final ext = pth.extension(name).replaceFirst('.', '').toLowerCase();
  if (ext.isNotEmpty && RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext)) return ext;
  final m = mime.toLowerCase();
  for (final (k, v) in const [
    ('wav', 'wav'),
    ('wave', 'wav'),
    ('mpeg', 'mp3'),
    ('mp3', 'mp3'),
    ('ogg', 'ogg'),
    ('flac', 'flac'),
    ('aac', 'aac'),
    ('mp4', 'm4a'),
    ('m4a', 'm4a'),
    ('webm', 'webm'),
  ]) {
    if (m.contains(k)) return v;
  }
  return 'mp3';
}

/// Last [n] characters of [s].
String tail(String s, [int n = 1500]) => s.length <= n ? s : s.substring(s.length - n);
