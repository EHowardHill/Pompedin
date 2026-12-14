/// Audio decoding for the timeline waveform: a pure-Dart WAV parser plus an
/// FFmpeg fallback for compressed formats, and the per-frame peak
/// computation of spec D-ui §5.3.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as pth;

import '../export/ffmpeg.dart';
import '../platform/native_media.dart';

/// Mono (channel 0 or mixdown) samples in -1..1.
class DecodedAudio {
  const DecodedAudio(this.samples, this.sampleRate);

  final Float32List samples;
  final int sampleRate;

  double get duration => sampleRate <= 0 ? 0 : samples.length / sampleRate;
}

/// Thrown by [WavDecoder.decode] for malformed or unsupported files.
class WavFormatException implements Exception {
  const WavFormatException(this.message);
  final String message;
  @override
  String toString() => 'WavFormatException: $message';
}

/// RIFF/WAVE parser: PCM 8/16/24/32-bit integer and 32/64-bit float,
/// including WAVE_FORMAT_EXTENSIBLE. Returns channel 0.
class WavDecoder {
  WavDecoder._();

  static bool looksLikeWav(Uint8List b) =>
      b.length >= 12 && _tag(b, 0) == 'RIFF' && _tag(b, 8) == 'WAVE';

  static String _tag(Uint8List b, int o) => String.fromCharCodes(b, o, o + 4);

  static DecodedAudio decode(Uint8List bytes) {
    if (!looksLikeWav(bytes)) throw const WavFormatException('Not a RIFF/WAVE file');
    final bd = ByteData.sublistView(bytes);
    int? format, channels, sampleRate, bits, blockAlign;
    int? dataOffset, dataLength;
    var o = 12;
    while (o + 8 <= bytes.length) {
      final id = _tag(bytes, o);
      final size = bd.getUint32(o + 4, Endian.little);
      final body = o + 8;
      if (id == 'fmt ') {
        if (size < 16 || body + 16 > bytes.length) {
          throw const WavFormatException('Truncated fmt chunk');
        }
        format = bd.getUint16(body, Endian.little);
        channels = bd.getUint16(body + 2, Endian.little);
        sampleRate = bd.getUint32(body + 4, Endian.little);
        blockAlign = bd.getUint16(body + 12, Endian.little);
        bits = bd.getUint16(body + 14, Endian.little);
        if (format == 0xFFFE && size >= 40 && body + 26 <= bytes.length) {
          format = bd.getUint16(body + 24, Endian.little); // SubFormat GUID head
        }
      } else if (id == 'data') {
        dataOffset = body;
        // Streamed/odd files may declare more data than present.
        dataLength = math.min(size, bytes.length - body);
        if (format != null) break;
      }
      final next = body + size + (size & 1);
      if (next <= o) break;
      o = next;
    }
    if (format == null || channels == null || sampleRate == null || bits == null) {
      throw const WavFormatException('Missing fmt chunk');
    }
    if (dataOffset == null || dataLength == null) {
      throw const WavFormatException('Missing data chunk');
    }
    if (channels < 1 || sampleRate < 1) throw const WavFormatException('Invalid format');
    final bytesPerSample = (bits + 7) ~/ 8;
    final frameSize = math.max(blockAlign ?? 0, bytesPerSample * channels);
    if (frameSize <= 0) throw const WavFormatException('Invalid block size');
    final n = dataLength ~/ frameSize;
    final out = Float32List(n);

    double Function(int off) read;
    if (format == 1) {
      switch (bits) {
        case 8:
          read = (off) => (bytes[off] - 128) / 128;
        case 16:
          read = (off) => bd.getInt16(off, Endian.little) / 32768;
        case 24:
          read = (off) {
            var v = bytes[off] | (bytes[off + 1] << 8) | (bytes[off + 2] << 16);
            if (v & 0x800000 != 0) v -= 0x1000000;
            return v / 8388608;
          };
        case 32:
          read = (off) => bd.getInt32(off, Endian.little) / 2147483648;
        default:
          throw WavFormatException('Unsupported PCM bit depth: $bits');
      }
    } else if (format == 3) {
      switch (bits) {
        case 32:
          read = (off) => bd.getFloat32(off, Endian.little);
        case 64:
          read = (off) => bd.getFloat64(off, Endian.little);
        default:
          throw WavFormatException('Unsupported float bit depth: $bits');
      }
    } else {
      throw WavFormatException('Unsupported WAV format: $format');
    }
    for (var i = 0, off = dataOffset; i < n; i++, off += frameSize) {
      out[i] = read(off);
    }
    return DecodedAudio(out, sampleRate);
  }
}

/// Per-frame peaks (spec §5.3): `audioFrames = ceil(duration*fps)`; frame f
/// covers samples `[floor(f/fps*sr), min(floor((f+1)/fps*sr), len))`;
/// peak = max |s| (clamped to 1).
List<double> computePeaks(Float32List samples, int sampleRate, int fps) {
  if (fps < 1 || sampleRate < 1 || samples.isEmpty) return const [];
  final duration = samples.length / sampleRate;
  final frames = (duration * fps).ceil();
  final out = List<double>.filled(frames, 0);
  for (var f = 0; f < frames; f++) {
    final s = (f / fps * sampleRate).floor();
    final e = math.min(((f + 1) / fps * sampleRate).floor(), samples.length);
    var peak = 0.0;
    for (var i = s; i < e; i++) {
      final v = samples[i].abs();
      if (v > peak) peak = v;
    }
    out[f] = peak > 1 ? 1 : peak;
  }
  return out;
}

/// Decodes [bytes] for the waveform: WAV in pure Dart (on an isolate),
/// anything else via `ffmpeg -f f32le -ac 1 -ar 22050`. Returns null when
/// decoding is impossible (no ffmpeg, corrupt data).
Future<DecodedAudio?> decodeAudio(
  Uint8List bytes, {
  String name = '',
  String mime = '',
  FfmpegLocator? ffmpeg,
  NativeMedia? native,
}) async {
  if (WavDecoder.looksLikeWav(bytes)) {
    try {
      final transfer = TransferableTypedData.fromList([bytes]);
      final r = await Isolate.run(() {
        final d = WavDecoder.decode(transfer.materialize().asUint8List());
        return (TransferableTypedData.fromList([d.samples]), d.sampleRate);
      }, debugName: 'wav-decode');
      return DecodedAudio(r.$1.materialize().asFloat32List(), r.$2);
    } catch (_) {
      // Fall through to ffmpeg (e.g. ADPCM/µ-law WAVs).
    }
  }
  final media = native ?? NativeMedia.platform;
  if (media != null) return _decodeNative(media, bytes, name, mime);
  final exe = await (ffmpeg ?? FfmpegLocator.shared).locate();
  if (exe == null) return null;
  Directory? tmp;
  try {
    tmp = await Directory.systemTemp.createTemp('pompedin_audio_');
    final path = pth.join(tmp.path, 'in.${audioExtension(name, mime)}');
    await File(path).writeAsBytes(bytes, flush: true);
    return await decodeWithFfmpeg(exe, path);
  } catch (_) {
    return null;
  } finally {
    try {
      await tmp?.delete(recursive: true);
    } catch (_) {}
  }
}

Future<DecodedAudio?> _decodeNative(
  NativeMedia media,
  Uint8List bytes,
  String name,
  String mime,
) async {
  Directory? tmp;
  try {
    tmp = await Directory.systemTemp.createTemp('pompedin_audio_');
    final path = pth.join(tmp.path, 'in.${audioExtension(name, mime)}');
    await File(path).writeAsBytes(bytes, flush: true);
    final samples = await media.decodeAudio(path, rate: ffmpegDecodeRate);
    return samples == null ? null : DecodedAudio(samples, ffmpegDecodeRate);
  } catch (_) {
    return null;
  } finally {
    try {
      await tmp?.delete(recursive: true);
    } catch (_) {}
  }
}

/// Sample rate used for FFmpeg-decoded waveforms.
const ffmpegDecodeRate = 22050;

/// Decodes the file at [path] with [ffmpegExe] to mono float samples.
Future<DecodedAudio?> decodeWithFfmpeg(String ffmpegExe, String path) async {
  final proc = await Process.start(ffmpegExe, [
    '-hide_banner',
    '-loglevel',
    'error',
    '-i',
    path,
    '-f',
    'f32le',
    '-ac',
    '1',
    '-ar',
    '$ffmpegDecodeRate',
    '-',
  ]);
  unawaited(proc.stderr.drain<void>());
  unawaited(proc.stdin.close());
  final b = BytesBuilder(copy: false);
  await proc.stdout.forEach(b.add);
  if (await proc.exitCode != 0) return null;
  final raw = b.takeBytes();
  final n = raw.length ~/ 4;
  if (n == 0) return null;
  final bd = ByteData.sublistView(raw);
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = bd.getFloat32(i * 4, Endian.little);
  }
  return DecodedAudio(out, ffmpegDecodeRate);
}
