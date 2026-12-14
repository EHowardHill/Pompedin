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

  final _encoders = <String, Future<Set<String>>>{};

  /// Encoders compiled into the ffmpeg at [exe] (cached per path).
  Future<Set<String>> encoders(String exe) => _encoders.putIfAbsent(exe, () async {
    try {
      final r = await Process.run(exe, ['-hide_banner', '-encoders']);
      return parseEncoders('${r.stdout}');
    } on Object {
      return <String>{};
    }
  });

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

/// H.264 encoders Pompedin can drive, in order of preference.
enum H264Encoder {
  /// Apple VideoToolbox (hardware; part of LGPL builds on macOS).
  videotoolbox('h264_videotoolbox'),

  /// x264 (GPL builds, e.g. Homebrew or Linux distributions).
  x264('libx264'),

  /// Cisco OpenH264 (BSD; some LGPL builds on Linux/Windows).
  openh264('libopenh264');

  const H264Encoder(this.ffmpegName);
  final String ffmpegName;

  /// Best encoder among [available] (names from `ffmpeg -encoders`).
  static H264Encoder? pick(Set<String> available) {
    for (final e in values) {
      if (available.contains(e.ffmpegName)) return e;
    }
    return null;
  }
}

/// AAC encoders, in order of preference.
enum AacEncoder {
  /// Apple AudioToolbox (system encoder; patent licensing via Apple).
  audiotoolbox('aac_at'),

  /// FFmpeg's built-in encoder (fallback for non-Apple builds).
  native('aac');

  const AacEncoder(this.ffmpegName);
  final String ffmpegName;

  /// Best encoder among [available]; falls back to [native].
  static AacEncoder pick(Set<String> available) =>
      available.contains(audiotoolbox.ffmpegName) ? audiotoolbox : native;
}

/// Parses `ffmpeg -hide_banner -encoders` output into encoder names.
Set<String> parseEncoders(String output) {
  final names = <String>{};
  final line = RegExp(r'^\s*[VAS][F.][S.][X.][B.][D.]\s+(\S+)');
  for (final l in output.split(RegExp(r'\r?\n'))) {
    final m = line.firstMatch(l);
    if (m != null && m.group(1) != '=') names.add(m.group(1)!);
  }
  return names;
}

/// Target video bitrate (kbit/s) for hardware encoders that don't offer a
/// constant-quality mode everywhere: ~0.25 bits per pixel per frame, which
/// keeps flat-colour animation crisp, clamped to 2–60 Mbit/s.
int videoBitrateKbps(int width, int height, int fps) {
  final bits = width * height * (fps < 1 ? 1 : fps) * 0.25;
  return (bits / 1000).round().clamp(2000, 60000);
}

/// FFmpeg arguments for encoding raw RGBA frames piped on stdin into an
/// H.264 MP4 (spec §4.4, with range/scale support and stdin piping).
List<String> buildMp4Args({
  required int width,
  required int height,
  required int fps,
  required int frameCount,
  required String outputPath,
  H264Encoder encoder = H264Encoder.videotoolbox,
  AacEncoder audioEncoder = AacEncoder.audiotoolbox,
  String? audioPath,
  double audioVolume = 1,
}) {
  final rate = fps < 1 ? 1 : fps;
  final duration = frameCount / rate;
  final kbps = videoBitrateKbps(width, height, rate);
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
    encoder.ffmpegName,
    '-pix_fmt',
    'yuv420p',
    ...switch (encoder) {
      // allow_sw: fall back to Apple's software encoder when no hardware
      // session is available (VMs, CI runners).
      H264Encoder.videotoolbox => [
        '-b:v',
        '${kbps}k',
        '-maxrate',
        '${kbps * 3 ~/ 2}k',
        '-bufsize',
        '${kbps * 2}k',
        '-profile:v',
        'high',
        '-allow_sw',
        '1',
      ],
      H264Encoder.x264 => ['-preset', 'medium', '-crf', '18'],
      H264Encoder.openh264 => ['-b:v', '${kbps}k'],
    },
    '-vf',
    'pad=ceil(iw/2)*2:ceil(ih/2)*2',
    if (audioPath != null) ...[
      '-c:a',
      audioEncoder.ffmpegName,
      // Normalise to 48 kHz stereo: the video standard, and Apple's encoder
      // rejects low-rate sources (e.g. 8 kHz mono) at 192 kbit/s.
      '-ar',
      '48000',
      '-ac',
      '2',
      '-b:a',
      '192k',
      // Constrained VBR: Apple's highest-quality mode at a target bitrate.
      if (audioEncoder == AacEncoder.audiotoolbox) ...['-aac_at_mode', 'cvbr'],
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
