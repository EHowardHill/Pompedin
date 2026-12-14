import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pompedin/services/export/export_options.dart';
import 'package:pompedin/services/export/gif_encoder.dart';

/// Reference GIF LZW decoder (independent of the encoder).
List<int> lzwDecode(Uint8List data, int minCodeSize) {
  final clear = 1 << minCodeSize, eoi = clear + 1;
  var codeSize = minCodeSize + 1;
  var dict = <List<int>>[];
  void reset() {
    dict = [
      for (var i = 0; i < clear; i++) [i],
      <int>[],
      <int>[],
    ];
    codeSize = minCodeSize + 1;
  }

  reset();
  final out = <int>[];
  var bitPos = 0;
  int read() {
    var v = 0;
    for (var i = 0; i < codeSize; i++) {
      final byte = data[(bitPos + i) >> 3];
      if ((byte >> ((bitPos + i) & 7)) & 1 == 1) v |= 1 << i;
    }
    bitPos += codeSize;
    return v;
  }

  List<int>? prev;
  while ((bitPos + codeSize) <= data.length * 8) {
    final code = read();
    if (code == clear) {
      reset();
      prev = null;
      continue;
    }
    if (code == eoi) break;
    List<int> entry;
    if (code < dict.length) {
      entry = dict[code];
      if (prev != null) dict.add([...prev, entry[0]]);
    } else {
      entry = [...prev!, prev[0]];
      dict.add(entry);
    }
    out.addAll(entry);
    prev = entry;
    if (dict.length == (1 << codeSize) && codeSize < 12) codeSize++;
  }
  return out;
}

Uint8List solidFrame(int w, int h, int r, int g, int b) {
  final f = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    f[i * 4] = r;
    f[i * 4 + 1] = g;
    f[i * 4 + 2] = b;
    f[i * 4 + 3] = 255;
  }
  return f;
}

Uint8List rgba(List<List<int>> colors) {
  final f = Uint8List(colors.length * 4);
  for (var i = 0; i < colors.length; i++) {
    f.setRange(i * 4, i * 4 + 3, colors[i]);
    f[i * 4 + 3] = 255;
  }
  return f;
}

List<List<int>> paletteOf(Uint8List p) => [
  for (var i = 0; i < p.length; i += 3) [p[i], p[i + 1], p[i + 2]],
];

bool hasNetscape(Uint8List gif) {
  final s = String.fromCharCodes(gif);
  return s.contains('NETSCAPE2.0');
}

void main() {
  group('dither', () {
    test('Bayer 4×4 thresholds', () {
      expect(ditherThreshold(0, 0), -16);
      expect(ditherThreshold(1, 0), 0); // 8/16-0.5 = 0
      expect(ditherThreshold(2, 1), 12); // B=14
      expect(ditherThreshold(4, 4), -16); // wraps
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 4; x++) {
          expect(ditherThreshold(x, y), (bayer4[y][x] / 16 - 0.5) * 32);
        }
      }
    });

    test('dithered flat grey alternates between neighbouring entries', () {
      final pal = Uint8List.fromList([0, 0, 0, 100, 100, 100, 120, 120, 120]);
      final px = solidFrame(4, 4, 110, 110, 110);
      final plain = indexFrame(px, 4, 4, pal);
      expect(plain.toSet(), {1}); // tie → first entry
      final d = indexFrame(px, 4, 4, pal, dither: true);
      expect(d.toSet(), {1, 2});
      expect(d[0], 1); // 110-16 = 94 → 100
      expect(d[2 * 4 + 1], 2); // B[2][1]=11 → +6 → 116 → 120
    });
  });

  group('median cut', () {
    test('deterministic split order and means', () {
      final px = rgba([
        [10, 0, 0],
        [200, 0, 0],
        [20, 0, 0],
        [250, 0, 0],
      ]);
      expect(paletteOf(quantize(px, 2)), [
        [15, 0, 0],
        [225, 0, 0],
      ]);
      expect(paletteOf(quantize(px, 3)), [
        [15, 0, 0],
        [200, 0, 0],
        [250, 0, 0],
      ]);
      // Padded with black; stops when every box is a single colour.
      expect(paletteOf(quantize(px, 8)), [
        [10, 0, 0],
        [20, 0, 0],
        [200, 0, 0],
        [250, 0, 0],
        for (var i = 0; i < 4; i++) [0, 0, 0],
      ]);
    });

    test('splits along the widest channel', () {
      final px = rgba([
        [0, 0, 0],
        [5, 200, 0],
        [10, 100, 0],
        [0, 255, 0],
      ]);
      expect(paletteOf(quantize(px, 2)), [
        [5, 50, 0], // round(0+10)/2, (0+100)/2
        [3, 228, 0], // round(2.5)=3, round(227.5)=228
      ]);
    });

    test('empty input → black palette; colours clamped 2–256', () {
      expect(quantize(Uint8List(0), 4), Uint8List(12));
      expect(quantize(Uint8List(0), 1).length, 6);
      expect(quantize(Uint8List(0), 1000).length, 768);
    });

    test('same input gives same palette', () {
      final rnd = math.Random(7);
      final px = Uint8List.fromList(List.generate(4 * 5000, (_) => rnd.nextInt(256)));
      expect(quantize(px, 64), quantize(Uint8List.fromList(px), 64));
    });
  });

  group('LZW', () {
    test('round-trips random data across table resets', () {
      final rnd = math.Random(42);
      for (final (minCode, alphabet, n) in [(2, 4, 50000), (8, 256, 70000), (4, 3, 100000)]) {
        final data = Uint8List.fromList(List.generate(n, (_) => rnd.nextInt(alphabet)));
        final enc = lzwEncode(data, minCode);
        expect(lzwDecode(enc, minCode), data, reason: 'minCode $minCode');
      }
    });

    test('round-trips runs and empty input', () {
      final runs = Uint8List(30000);
      expect(lzwDecode(lzwEncode(runs, 2), 2), runs);
      expect(lzwDecode(lzwEncode(Uint8List(0), 2), 2), isEmpty);
      // clear(4)=100, eoi(5)=101 at 3 bits → 0b101100 → 0x2C
      expect(lzwEncode(Uint8List(0), 2), [0x2C]);
    });
  });

  group('GifEncoder.encode', () {
    test('decodes with package:image: size, frames, delay, loop, colours', () {
      const w = 7, h = 5;
      final frames = [
        solidFrame(w, h, 255, 0, 0),
        solidFrame(w, h, 0, 255, 0),
        solidFrame(w, h, 0, 0, 255),
      ];
      final gif = GifEncoder.encode(frames, w, h, options: const GifOptions(colors: 8, delayCs: 8));
      expect(String.fromCharCodes(gif, 0, 6), 'GIF89a');
      expect(gif.last, 0x3B);
      // Packed: global table, palBits 3 → 0x80 | 2 | 2<<4.
      expect(gif[10], 0xA2);
      expect(hasNetscape(gif), isTrue);

      final decoded = img.decodeGif(gif)!;
      expect(decoded.width, w);
      expect(decoded.height, h);
      expect(decoded.numFrames, 3);
      expect(decoded.frames[0].frameDuration, 80);
      expect(decoded.loopCount, 0);
      final colors = [for (final f in decoded.frames) f.getPixel(3, 2)]
          .map((p) => [p.r.toInt(), p.g.toInt(), p.b.toInt()])
          .toList();
      expect(colors, [
        [255, 0, 0],
        [0, 255, 0],
        [0, 0, 255],
      ]);
    });

    test('no NETSCAPE block when not looping', () {
      final gif = GifEncoder.encode(
        [solidFrame(2, 2, 1, 2, 3)],
        2,
        2,
        options: const GifOptions(loop: false),
      );
      expect(hasNetscape(gif), isFalse);
      expect(img.decodeGif(gif)!.numFrames, 1);
    });

    test('palette size follows colour option', () {
      final rnd = math.Random(1);
      const w = 40, h = 30;
      final f = Uint8List.fromList(List.generate(w * h * 4, (_) => rnd.nextInt(256)));
      for (final c in gifColorChoices) {
        final gif = GifEncoder.encode([f], w, h, options: GifOptions(colors: c));
        final palBits = (gif[10] & 7) + 1;
        expect(1 << palBits, c);
        final decoded = img.decodeGif(gif)!;
        expect(decoded.width, w);
        // Every pixel maps to its nearest palette entry.
        final distinct = <int>{};
        for (final p in decoded) {
          distinct.add((p.r.toInt() << 16) | (p.g.toInt() << 8) | p.b.toInt());
        }
        expect(distinct.length, lessThanOrEqualTo(c));
        expect(distinct.length, greaterThan(c ~/ 2));
      }
    });

    test('large random frame decodes identically to its indices', () {
      final rnd = math.Random(3);
      const w = 300, h = 200;
      final f = Uint8List.fromList(List.generate(w * h * 4, (_) => rnd.nextInt(256)));
      final gif = GifEncoder.encode([f], w, h, options: const GifOptions(dither: true));
      final (pal, _) = GifEncoder.buildPalette([f], 256);
      final idx = indexFrame(f, w, h, pal, dither: true);
      final decoded = img.decodeGif(gif)!;
      for (final (x, y) in [(0, 0), (299, 199), (150, 77), (13, 190)]) {
        final p = decoded.getPixel(x, y);
        final i = idx[y * w + x];
        expect([p.r, p.g, p.b], [pal[i * 3], pal[i * 3 + 1], pal[i * 3 + 2]]);
      }
    });

    test('runs in an isolate', () async {
      final gif = await GifEncoder.encodeInIsolate(
        [solidFrame(4, 4, 9, 9, 9), solidFrame(4, 4, 200, 9, 9)],
        4,
        4,
      );
      expect(img.decodeGif(gif)!.numFrames, 2);
    });
  });
}
