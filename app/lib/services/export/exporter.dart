/// Renders project frames through [SceneRenderer] and writes PNG, PNG
/// sequence, animated GIF, spritesheet and MP4 exports (spec D-ui §4).
///
/// The exporter never shows UI: the app shell picks paths with save/folder
/// dialogs and turns [ExportException]s into toasts.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show PlatformException;

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as pth;

import '../../core/model/project.dart';
import '../../core/util/color.dart';
import '../../render/scene.dart';
import 'export_options.dart';
import '../platform/native_media.dart';
import 'ffmpeg.dart';
import 'gif_encoder.dart';

export 'export_options.dart';
export 'ffmpeg.dart' show CancelToken, ExportCancelled, ExportException, FfmpegLocator;

/// Progress callback for frame-based exports.
typedef FrameProgress = void Function(int done, int total);

class Exporter {
  Exporter(this.renderer, {FfmpegLocator? ffmpeg, NativeMedia? native})
    : ffmpeg = ffmpeg ?? FfmpegLocator.shared,
      native = native ?? NativeMedia.platform;

  final SceneRenderer renderer;
  final FfmpegLocator ffmpeg;

  /// AVFoundation encoder (iOS); MP4 export uses it instead of FFmpeg.
  final NativeMedia? native;

  /// Background used for sequence/GIF/spritesheet/MP4 frames: the canvas
  /// colour, or white when the canvas is transparent (always opaque).
  static Rgba opaqueBackground(Rgba background, bool transparent) =>
      transparent ? Rgba.white : Rgba(background.r, background.g, background.b);

  /// Renders [frame] at [width]×[height] and returns its RGBA bytes.
  Future<Uint8List> renderRgba(
    Project p,
    int frame, {
    required int width,
    required int height,
    Rgba background = Rgba.white,
    bool transparent = false,
  }) async {
    final image = await renderer.renderFrame(
      p,
      frame,
      width: width,
      height: height,
      background: background,
      transparent: transparent,
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) throw const ExportException('Could not read rendered frame pixels');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  }

  /// Renders [frame] and encodes it as PNG bytes.
  Future<Uint8List> renderPng(
    Project p,
    int frame, {
    required int width,
    required int height,
    Rgba background = Rgba.white,
    bool transparent = false,
  }) async {
    final image = await renderer.renderFrame(
      p,
      frame,
      width: width,
      height: height,
      background: background,
      transparent: transparent,
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw const ExportException('PNG encoding failed');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  }

  /// Frame PNG (§4.2): canvas size, scale 1; transparent PNG when
  /// [transparent], otherwise filled with [background].
  Future<void> exportPng(
    Project p,
    int frame,
    String path, {
    Rgba background = Rgba.white,
    bool transparent = false,
  }) async {
    final bytes = await renderPng(
      p,
      frame.clamp(0, p.length - 1),
      width: p.width,
      height: p.height,
      background: background,
      transparent: transparent,
    );
    await File(path).writeAsBytes(bytes, flush: true);
  }

  /// PNG sequence (§4.3) into [dir]. Returns the number of frames written.
  /// Throws `ExportException('Failed at frame N: …')` on the first failure.
  Future<int> exportSequence(
    Project p,
    String dir,
    ExportRange r,
    double scale, {
    Rgba background = Rgba.white,
    bool transparent = false,
    FrameProgress? progress,
    CancelToken? cancel,
  }) async {
    final (fw, fh) = exportSize(p.width, p.height, scale);
    final bg = opaqueBackground(background, transparent);
    await Directory(dir).create(recursive: true);
    var done = 0;
    for (final f in r.frames) {
      cancel?.check();
      try {
        final bytes = await renderPng(p, f, width: fw, height: fh, background: bg);
        await File(pth.join(dir, sequenceFileName(f, r))).writeAsBytes(bytes, flush: true);
      } on ExportCancelled {
        rethrow;
      } catch (e) {
        throw ExportException('Failed at frame ${f + 1}: $e');
      }
      done++;
      progress?.call(done, r.count);
    }
    return done;
  }

  /// Renders the opaque RGBA frames of [r] at [scale] (§4.1).
  Future<List<Uint8List>> renderFrames(
    Project p,
    ExportRange r,
    double scale, {
    Rgba background = Rgba.white,
    bool transparent = false,
    FrameProgress? progress,
    CancelToken? cancel,
  }) async {
    final (fw, fh) = exportSize(p.width, p.height, scale);
    final bg = opaqueBackground(background, transparent);
    final frames = <Uint8List>[];
    for (final f in r.frames) {
      cancel?.check();
      frames.add(await renderRgba(p, f, width: fw, height: fh, background: bg));
      progress?.call(frames.length, r.count);
    }
    return frames;
  }

  /// Animated GIF (§4.5). [options] colours/dither/loop come from the UI;
  /// the delay is always derived from the project fps. Encoding runs on a
  /// background isolate. Returns the number of frames encoded.
  Future<int> exportGif(
    Project p,
    String path,
    ExportRange r,
    double scale, {
    GifOptions options = const GifOptions(),
    Rgba background = Rgba.white,
    bool transparent = false,
    FrameProgress? progress,
    void Function()? onEncoding,
    CancelToken? cancel,
  }) async {
    final frames = await renderFrames(
      p,
      r,
      scale,
      background: background,
      transparent: transparent,
      progress: progress,
      cancel: cancel,
    );
    if (frames.isEmpty) throw const ExportException('No frames to export');
    onEncoding?.call();
    final (fw, fh) = exportSize(p.width, p.height, scale);
    final Uint8List bytes;
    try {
      bytes = await GifEncoder.encodeInIsolate(
        frames,
        fw,
        fh,
        options: options.copyWith(delayCs: gifDelayCs(p.fps)),
      );
    } catch (e) {
      throw ExportException('GIF encoding failed: $e');
    }
    cancel?.check();
    await File(path).writeAsBytes(bytes, flush: true);
    return frames.length;
  }

  /// Spritesheet (§4.6): transparent sheet, opaque frames laid out
  /// row-major. Throws when either side exceeds [spritesheetMaxSize]
  /// (checked before rendering). Returns the layout used.
  Future<SpritesheetLayout> exportSpritesheet(
    Project p,
    String path,
    ExportRange r,
    double scale, {
    SpritesheetOptions options = const SpritesheetOptions(),
    Rgba background = Rgba.white,
    bool transparent = false,
    FrameProgress? progress,
    CancelToken? cancel,
  }) async {
    final (fw, fh) = exportSize(p.width, p.height, scale);
    final layout = SpritesheetLayout(
      count: r.count,
      frameWidth: fw,
      frameHeight: fh,
      options: options,
    );
    if (layout.tooLarge) {
      throw ExportException(
        'Spritesheet too large — try fewer columns or smaller scale '
        '(${layout.width}×${layout.height} px, limit $spritesheetMaxSize px)',
      );
    }
    final bg = opaqueBackground(background, transparent);
    final sheet = Uint8List(layout.width * layout.height * 4);
    var i = 0;
    for (final f in r.frames) {
      cancel?.check();
      final px = await renderRgba(p, f, width: fw, height: fh, background: bg);
      blitRgba(sheet, layout.width, px, fw, fh, layout.offsetOf(i));
      i++;
      progress?.call(i, r.count);
    }
    final w = layout.width, h = layout.height;
    final transfer = TransferableTypedData.fromList([sheet]);
    final png = await Isolate.run(() {
      final image = img.Image.fromBytes(
        width: w,
        height: h,
        bytes: transfer.materialize(),
        numChannels: 4,
      );
      return TransferableTypedData.fromList([img.encodePng(image)]);
    }, debugName: 'spritesheet-png');
    cancel?.check();
    await File(path).writeAsBytes(png.materialize().asUint8List(), flush: true);
    return layout;
  }

  /// Copies a [w]×[h] RGBA frame into [sheet] (row stride [sheetWidth]) at [at].
  static void blitRgba(Uint8List sheet, int sheetWidth, Uint8List px, int w, int h, (int, int) at) {
    final (ox, oy) = at;
    for (var y = 0; y < h; y++) {
      final dst = ((oy + y) * sheetWidth + ox) * 4;
      sheet.setRange(dst, dst + w * 4, px, y * w * 4);
    }
  }

  /// MP4 via FFmpeg (§4.4). Honours [range] (default: all frames) and
  /// [scale]. Frames are piped as raw RGBA into ffmpeg's stdin; the project
  /// soundtrack (if any) is muxed at [audioVolume] (default
  /// `p.audioVolume`) and trimmed to the animation length.
  Future<void> exportMp4(
    Project p,
    String outputPath, {
    ExportRange? range,
    double scale = 1,
    required Rgba background,
    bool transparent = false,
    double? audioVolume,
    void Function(double progress, String status)? progress,
    CancelToken? cancel,
  }) async {
    final r = range ?? ExportRange.all(p.length);
    final (fw, fh) = exportSize(p.width, p.height, scale);
    final bg = opaqueBackground(background, transparent);
    progress?.call(0, 'Preparing export...');

    final media = native;
    if (media != null) {
      return _exportMp4Native(
        media,
        p,
        outputPath,
        r,
        fw,
        fh,
        bg,
        audioVolume ?? p.audioVolume,
        progress,
        cancel,
      );
    }

    final exe = await ffmpeg.locate();
    if (exe == null) throw ExportException(FfmpegLocator.notFoundMessage);
    final available = await ffmpeg.encoders(exe);
    final encoder = H264Encoder.pick(available);
    final audioEncoder = AacEncoder.pick(available);
    if (encoder == null) {
      throw ExportException(
        'The FFmpeg at $exe has no H.264 encoder (VideoToolbox, x264 or OpenH264). '
        'Install a full FFmpeg build and try again.',
      );
    }
    cancel?.check();

    Directory? tmp;
    Process? process;
    var success = false;
    try {
      String? audioPath;
      final audio = p.audio;
      if (audio != null && audio.bytes.isNotEmpty) {
        tmp = await Directory.systemTemp.createTemp('pompedin_mp4_');
        audioPath = pth.join(tmp.path, 'track.${audioExtension(audio.name, audio.mime)}');
        await File(audioPath).writeAsBytes(audio.bytes, flush: true);
      }
      final args = buildMp4Args(
        width: fw,
        height: fh,
        fps: p.fps,
        frameCount: r.count,
        outputPath: outputPath,
        encoder: encoder,
        audioEncoder: audioEncoder,
        audioPath: audioPath,
        audioVolume: audioVolume ?? p.audioVolume,
      );
      try {
        process = await Process.start(exe, args);
      } on ProcessException catch (e) {
        throw ExportException('Failed to run FFmpeg ($exe): ${e.message}');
      }
      final proc = process;
      final stderr = StringBuffer();
      final stderrDone = proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen((s) {
        stderr.write(s);
        if (stderr.length > 16000) {
          final t = tail(stderr.toString(), 8000);
          stderr
            ..clear()
            ..write(t);
        }
      }).asFuture<void>();
      unawaited(proc.stdout.drain<void>());
      unawaited(proc.stdin.done.catchError((Object _) {}));
      if (cancel != null) {
        unawaited(cancel.whenCancelled.then((_) => proc.kill()));
      }

      var pipeBroken = false;
      var i = 0;
      for (final f in r.frames) {
        cancel?.check();
        final px = await renderRgba(p, f, width: fw, height: fh, background: bg);
        try {
          proc.stdin.add(px);
          await proc.stdin.flush();
        } catch (_) {
          pipeBroken = true;
          break;
        }
        i++;
        progress?.call(i / r.count * 0.9, 'Rendering frame $i of ${r.count}');
      }
      cancel?.check();
      progress?.call(0.9, 'Encoding video file (FFmpeg)...');
      try {
        await proc.stdin.close();
      } catch (_) {
        pipeBroken = true;
      }
      final code = await proc.exitCode;
      await stderrDone.catchError((Object _) {});
      cancel?.check();
      if (code != 0 || pipeBroken) {
        throw ExportException('FFmpeg encoding failed:\n${tail(stderr.toString().trim())}');
      }
      success = true;
      progress?.call(1, 'Done');
    } finally {
      if (!success) {
        process?.kill();
        try {
          await process?.exitCode.timeout(const Duration(seconds: 5));
        } catch (_) {}
        try {
          final out = File(outputPath);
          if (await out.exists()) await out.delete();
        } catch (_) {}
      }
      try {
        await tmp?.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> _exportMp4Native(
    NativeMedia media,
    Project p,
    String outputPath,
    ExportRange r,
    int fw,
    int fh,
    Rgba bg,
    double volume,
    void Function(double progress, String status)? progress,
    CancelToken? cancel,
  ) async {
    Directory? tmp;
    var started = false;
    var success = false;
    try {
      String? audioPath;
      final audio = p.audio;
      if (audio != null && audio.bytes.isNotEmpty) {
        tmp = await Directory.systemTemp.createTemp('pompedin_mp4_');
        audioPath = pth.join(tmp.path, 'track.${audioExtension(audio.name, audio.mime)}');
        await File(audioPath).writeAsBytes(audio.bytes, flush: true);
      }
      final fps = p.fps < 1 ? 1 : p.fps;
      try {
        await media.mp4Start(
          path: outputPath,
          width: fw,
          height: fh,
          fps: fps,
          bitrate: videoBitrateKbps(fw, fh, fps) * 1000,
          duration: r.count / fps,
          audioPath: audioPath,
          volume: volume.clamp(0.0, 1.0),
        );
      } on PlatformException catch (e) {
        throw ExportException('Couldn’t start the video encoder: ${e.message}');
      }
      started = true;
      var i = 0;
      for (final f in r.frames) {
        cancel?.check();
        final px = await renderRgba(p, f, width: fw, height: fh, background: bg);
        try {
          await media.mp4Frame(px);
        } on PlatformException catch (e) {
          throw ExportException('Video encoding failed: ${e.message}');
        }
        i++;
        progress?.call(i / r.count * 0.95, 'Rendering frame $i of ${r.count}');
      }
      cancel?.check();
      progress?.call(0.95, 'Finishing video file...');
      try {
        await media.mp4Finish();
      } on PlatformException catch (e) {
        throw ExportException('Couldn’t finish the video file: ${e.message}');
      }
      started = false;
      success = true;
      progress?.call(1, 'Done');
    } finally {
      if (started && !success) {
        try {
          await media.mp4Cancel();
        } catch (_) {}
      }
      try {
        await tmp?.delete(recursive: true);
      } catch (_) {}
    }
  }
}
