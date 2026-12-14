/// Export settings shared by the PNG sequence, GIF, spritesheet and MP4
/// exporters (spec D-ui §4.1, §4.5–4.7).
library;

import 'dart:math' as math;

/// A clamped, 0-based, inclusive frame range.
class ExportRange {
  const ExportRange._(this.from, this.to);

  /// Builds a range from the UI's 1-based From/To fields (spec §4.1):
  /// `from = max(0, (from1 || 1) − 1)`, `to = min(max−1, (to1 || max) − 1)`,
  /// swapped when reversed. Null/zero fields mean "first"/"last".
  factory ExportRange.fromUi({int? from1, int? to1, required int frameCount}) {
    final max = math.max(1, frameCount);
    var from = math.max(0, ((from1 == null || from1 == 0) ? 1 : from1) - 1);
    var to = math.min(max - 1, ((to1 == null || to1 == 0) ? max : to1) - 1);
    if (from > to) {
      final t = from;
      from = to;
      to = t;
    }
    // A reversed range can push `from` past the end or `to` below zero.
    from = from.clamp(0, max - 1);
    to = to.clamp(0, max - 1);
    return ExportRange._(from, to);
  }

  /// Every frame of a [frameCount]-frame animation.
  factory ExportRange.all(int frameCount) => ExportRange._(0, math.max(1, frameCount) - 1);

  /// First exported frame (0-based, inclusive).
  final int from;

  /// Last exported frame (0-based, inclusive).
  final int to;

  int get count => to - from + 1;

  Iterable<int> get frames sync* {
    for (var i = from; i <= to; i++) {
      yield i;
    }
  }

  @override
  bool operator ==(Object other) => other is ExportRange && other.from == from && other.to == to;
  @override
  int get hashCode => Object.hash(from, to);
  @override
  String toString() => 'ExportRange($from..$to)';
}

/// `syncExportRange` (spec §4.1): returns corrected 1-based (from, to) UI
/// fields after a load or End Frame change.
(int, int) syncExportRangeFields(int from1, int to1, int frameCount) {
  var f = from1, t = to1;
  if (t > frameCount || t < 1) t = frameCount;
  if (f > frameCount) f = 1;
  return (f, t);
}

/// Output pixel size for a canvas of [width]×[height] at [scale]
/// (`fw = round(w*scale)`), never below 1×1.
(int, int) exportSize(int width, int height, double scale) =>
    (math.max(1, (width * scale).round()), math.max(1, (height * scale).round()));

/// Parses the scale field (`float(exportScale) || 1`).
double parseScale(String? s) {
  final v = double.tryParse(s ?? '');
  return (v == null || v == 0 || v.isNaN || v.isInfinite) ? 1 : v.abs();
}

/// Export presets (spec §4.7).
enum ExportPreset {
  canvas('Canvas', null, null),
  yt1080('YouTube 1080p', 1920, 1080),
  yt4k('YouTube 4K', 3840, 2160),
  webgif('Web GIF', 960, 540);

  const ExportPreset(this.label, this.targetWidth, this.targetHeight);

  final String label;
  final int? targetWidth;
  final int? targetHeight;

  /// `scale = max(0.1, round(min(tw/w, th/h)*100)/100)`; canvas → 1.
  double scaleFor(int width, int height) {
    final tw = targetWidth, th = targetHeight;
    if (tw == null || th == null) return 1;
    final s = math.min(tw / width, th / height);
    return math.max(0.1, (s * 100).round() / 100);
  }

  /// Output size for a [width]×[height] canvas.
  (int, int) outputSize(int width, int height) =>
      exportSize(width, height, scaleFor(width, height));

  /// GIF colour count forced by this preset (web GIF → 128).
  int? get gifColors => this == webgif ? 128 : null;

  /// Dither forced on by this preset (web GIF).
  bool? get gifDither => this == webgif ? true : null;

  /// Toast text (`Preset applied: {name} ({w}×{h})`, or the canvas toast).
  String toast(int width, int height) {
    if (this == canvas) return 'Export preset: canvas resolution';
    final (w, h) = outputSize(width, height);
    return 'Preset applied: $label ($w×$h)';
  }

  /// Label used for an injected scale option (`round(scale*100)%`).
  static String scaleLabel(double scale) => '${(scale * 100).round()}%';
}

/// GIF colour counts offered by the UI.
const gifColorChoices = [32, 64, 128, 256];

/// Options for the animated GIF encoder (spec §4.5).
class GifOptions {
  const GifOptions({this.loop = true, this.dither = false, this.colors = 256, this.delayCs = 8});

  /// Builds options for an animation at [fps] (`delay = round(100/fps)`).
  factory GifOptions.forFps(int fps, {bool loop = true, bool dither = false, int colors = 256}) =>
      GifOptions(loop: loop, dither: dither, colors: colors, delayCs: gifDelayCs(fps));

  final bool loop;
  final bool dither;

  /// Palette size before rounding up to a power of two (clamped 2–256).
  final int colors;

  /// Per-frame delay in centiseconds.
  final int delayCs;

  GifOptions copyWith({bool? loop, bool? dither, int? colors, int? delayCs}) => GifOptions(
    loop: loop ?? this.loop,
    dither: dither ?? this.dither,
    colors: colors ?? this.colors,
    delayCs: delayCs ?? this.delayCs,
  );
}

/// GIF frame delay in centiseconds for [fps].
int gifDelayCs(int fps) => (100 / math.max(1, fps)).round();

/// Maximum spritesheet edge in pixels.
const spritesheetMaxSize = 16384;

/// Spritesheet options (spec §4.6): `cols = max(1, int || 8)`, `pad = max(0, int || 0)`.
class SpritesheetOptions {
  const SpritesheetOptions({int cols = 8, int pad = 0})
    : cols = cols < 1 ? 1 : cols,
      pad = pad < 0 ? 0 : pad;

  /// From raw UI field values (`0`/null → defaults).
  factory SpritesheetOptions.fromUi({int? cols, int? pad}) =>
      SpritesheetOptions(cols: (cols == null || cols == 0) ? 8 : cols, pad: pad ?? 0);

  final int cols;
  final int pad;
}

/// Spritesheet geometry for [count] frames of [frameWidth]×[frameHeight].
class SpritesheetLayout {
  SpritesheetLayout({
    required this.count,
    required this.frameWidth,
    required this.frameHeight,
    required SpritesheetOptions options,
  }) : cols = options.cols,
       pad = options.pad,
       rows = (count / options.cols).ceil() {
    width = cols * (frameWidth + pad) - pad;
    height = math.max(1, rows) * (frameHeight + pad) - pad;
  }

  final int count;
  final int frameWidth;
  final int frameHeight;
  final int cols;
  final int rows;
  final int pad;
  late final int width;
  late final int height;

  bool get tooLarge => width > spritesheetMaxSize || height > spritesheetMaxSize;

  /// Top-left of frame [i] (row-major).
  (int, int) offsetOf(int i) =>
      ((i % cols) * (frameWidth + pad), (i ~/ cols) * (frameHeight + pad));

  /// Default file name (`spritesheet_{cols}x{rows}.png`).
  String get fileName => 'spritesheet_${cols}x$rows.png';
}

/// PNG sequence file name for 0-based [frame] in [range]
/// (`frame_{N}.png`, N 1-based, padded to the digits of `to+1`).
String sequenceFileName(int frame, ExportRange range) {
  final digits = '${range.to + 1}'.length;
  return 'frame_${'${frame + 1}'.padLeft(digits, '0')}.png';
}
