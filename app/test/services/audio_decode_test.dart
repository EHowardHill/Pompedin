import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/services/audio/audio_decode.dart';
import 'package:pompedin/services/export/ffmpeg.dart';

/// Builds a WAV file. [frames] are per-frame channel values in -1..1.
Uint8List buildWav(
  List<List<double>> frames, {
  int sampleRate = 8000,
  int bits = 16,
  bool float = false,
  bool extensible = false,
  bool extraChunk = false,
}) {
  final channels = frames.isEmpty ? 1 : frames.first.length;
  final bps = bits ~/ 8;
  final data = ByteData(frames.length * channels * bps);
  var o = 0;
  for (final f in frames) {
    for (final v in f) {
      if (float) {
        if (bits == 32) {
          data.setFloat32(o, v, Endian.little);
        } else {
          data.setFloat64(o, v, Endian.little);
        }
      } else {
        switch (bits) {
          case 8:
            data.setUint8(o, (v * 128 + 128).round().clamp(0, 255));
          case 16:
            data.setInt16(o, (v * 32768).round().clamp(-32768, 32767), Endian.little);
          case 24:
            final i = (v * 8388608).round().clamp(-8388608, 8388607);
            data.setUint8(o, i & 255);
            data.setUint8(o + 1, (i >> 8) & 255);
            data.setUint8(o + 2, (i >> 16) & 255);
          case 32:
            data.setInt32(
              o,
              (v * 2147483648).round().clamp(-2147483648, 2147483647),
              Endian.little,
            );
        }
      }
      o += bps;
    }
  }
  final fmtSize = extensible ? 40 : 16;
  final b = BytesBuilder();
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u16(int v) => b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  final extra = extraChunk ? 8 + 3 + 1 : 0;
  b.add('RIFF'.codeUnits);
  u32(4 + 8 + fmtSize + extra + 8 + data.lengthInBytes);
  b.add('WAVE'.codeUnits);
  b.add('fmt '.codeUnits);
  u32(fmtSize);
  final fmt = float ? 3 : 1;
  u16(extensible ? 0xFFFE : fmt);
  u16(channels);
  u32(sampleRate);
  u32(sampleRate * channels * bps);
  u16(channels * bps);
  u16(bits);
  if (extensible) {
    u16(22);
    u16(bits);
    u32(0);
    u16(fmt);
    b.add(List.filled(14, 0));
  }
  if (extraChunk) {
    b.add('LIST'.codeUnits);
    u32(3);
    b.add([1, 2, 3, 0]); // odd size + pad byte
  }
  b.add('data'.codeUnits);
  u32(data.lengthInBytes);
  b.add(data.buffer.asUint8List());
  return b.takeBytes();
}

void main() {
  final samples = [0.0, 0.5, -0.5, 0.25, -1.0, 0.75];
  // Stereo: channel 1 differs to prove we read channel 0.
  final frames = [
    for (final s in samples) [s, -s / 2],
  ];

  group('WavDecoder', () {
    for (final (bits, float, tol) in [
      (8, false, 1 / 127),
      (16, false, 1e-4),
      (24, false, 1e-6),
      (32, false, 1e-8),
      (32, true, 1e-7),
      (64, true, 1e-7),
    ]) {
      test('${float ? 'float' : 'PCM'} $bits-bit', () {
        final wav = buildWav(frames, bits: bits, float: float, sampleRate: 11025);
        final d = WavDecoder.decode(wav);
        expect(d.sampleRate, 11025);
        expect(d.samples.length, samples.length);
        for (var i = 0; i < samples.length; i++) {
          expect(d.samples[i], closeTo(samples[i], tol), reason: 'sample $i');
        }
      });
    }

    test('extensible format and odd-sized extra chunk', () {
      final wav = buildWav(frames, bits: 24, extensible: true, extraChunk: true);
      final d = WavDecoder.decode(wav);
      expect(d.samples.length, samples.length);
      expect(d.samples[1], closeTo(0.5, 1e-6));
      expect(d.duration, samples.length / 8000);
    });

    test('rejects non-WAV and unsupported formats', () {
      expect(WavDecoder.looksLikeWav(Uint8List(4)), isFalse);
      expect(() => WavDecoder.decode(Uint8List(20)), throwsA(isA<WavFormatException>()));
      final wav = buildWav(frames);
      wav[20] = 2; // ADPCM
      expect(() => WavDecoder.decode(wav), throwsA(isA<WavFormatException>()));
    });

    test('truncated data chunk uses available bytes', () {
      final wav = buildWav(frames);
      final cut = Uint8List.sublistView(wav, 0, wav.length - 4); // drop last frame
      expect(WavDecoder.decode(cut).samples.length, samples.length - 1);
    });
  });

  group('computePeaks', () {
    test('frame boundaries and trailing partial frame', () {
      final s = Float32List.fromList([0.1, -0.3, 0.2, 0.9, -0.4, 0.0, 0.05, -0.06, 0.5, 2.0, 0.2]);
      final p = computePeaks(s, 10, 4);
      // duration 1.1 s → ceil(4.4) = 5 frames.
      expect(p.length, 5);
      expect(p[0], closeTo(0.3, 1e-6)); // samples 0..1
      expect(p[1], closeTo(0.9, 1e-6)); // samples 2..4
      expect(p[2], closeTo(0.05, 1e-6)); // samples 5..6 (floor(5)=5, floor(7.5)=7 exclusive)
      expect(p[3], 1.0); // samples 7..9 → 2.0 clamped
      expect(p[4], closeTo(0.2, 1e-6)); // sample 10
    });

    test('empty / invalid', () {
      expect(computePeaks(Float32List(0), 44100, 12), isEmpty);
      expect(computePeaks(Float32List(10), 44100, 0), isEmpty);
    });
  });

  group('decodeAudio', () {
    test('WAV via isolate', () async {
      final d = await decodeAudio(buildWav(frames), ffmpeg: _noFfmpeg());
      expect(d, isNotNull);
      expect(d!.samples.length, samples.length);
    });

    test('unknown data without ffmpeg → null', () async {
      expect(await decodeAudio(Uint8List(100), name: 'x.mp3', ffmpeg: _noFfmpeg()), isNull);
    });

    test('ffmpeg fallback decodes compressed audio when available', () async {
      final exe = await FfmpegLocator().locate();
      if (exe == null) {
        markTestSkipped('ffmpeg not installed');
        return;
      }
      final wav = buildWav([
        for (var i = 0; i < 8000; i++) [i.isEven ? 0.5 : -0.5],
      ]);
      final dir = await Directory.systemTemp.createTemp('pompedin_test_');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/in.wav';
      await File(path).writeAsBytes(wav);
      final d = await decodeWithFfmpeg(exe, path);
      expect(d!.sampleRate, ffmpegDecodeRate);
      expect(d.duration, closeTo(1.0, 0.01));
    });
  });
}

FfmpegLocator _noFfmpeg() => FfmpegLocator(
  resolvedExecutable: '/nonexistent/x',
  commonPaths: const [],
  exists: (_) async => false,
  searchPath: () async => null,
);
