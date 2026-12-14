/// What the inspector's Export page asks the app shell to export.
library;

import 'dart:math' as math;

import '../../services/export/export_options.dart';

export '../../services/export/export_options.dart'
    show ExportPreset, GifOptions, SpritesheetOptions, gifColorChoices;

/// The export buttons on the Export page.
enum ExportKind {
  /// Current frame, canvas size, transparent background if so configured.
  framePng('Frame PNG'),

  /// Range at scale, one PNG per frame.
  pngSequence('PNG Sequence'),

  /// Range at scale, GIF89a with [ExportRequest.gif] options.
  gif('Animated GIF'),

  /// Whole animation at canvas size (range and scale are ignored, spec §4.4).
  mp4('Video (MP4)'),

  /// Range at scale packed into a grid with [ExportRequest.sheet] options.
  spritesheet('Spritesheet');

  const ExportKind(this.label);
  final String label;
}

/// One export request emitted by the Export page.
class ExportRequest {
  const ExportRequest({
    required this.kind,
    required this.from,
    required this.to,
    this.scale = 1,
    this.gif = const GifOptions(),
    this.sheet = const SpritesheetOptions(),
    this.preset = ExportPreset.canvas,
  });

  final ExportKind kind;

  /// First frame, 0-based inclusive. For [ExportKind.framePng] this is the
  /// current frame; for [ExportKind.mp4] it is 0.
  final int from;

  /// Last frame, 0-based inclusive (`>= from`).
  final int to;

  /// Output scale relative to the canvas size (1 for frame PNG and MP4).
  final double scale;

  /// GIF options; `delayCs` is already derived from the project fps.
  final GifOptions gif;

  /// Spritesheet columns / padding.
  final SpritesheetOptions sheet;

  /// The preset that was active when the request was made.
  final ExportPreset preset;

  int get frameCount => to - from + 1;

  /// Output size for a canvas of [width]×[height].
  (int, int) outputSize(int width, int height) =>
      (math.max(1, (width * scale).round()), math.max(1, (height * scale).round()));

  @override
  String toString() =>
      'ExportRequest(${kind.name}, $from..$to, ×$scale, gif: loop=${gif.loop} '
      'dither=${gif.dither} colors=${gif.colors}, sheet: ${sheet.cols}/${sheet.pad})';
}
