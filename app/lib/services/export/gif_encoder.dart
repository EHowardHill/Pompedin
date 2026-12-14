/// Pure-Dart animated GIF89a encoder, a faithful port of the original
/// `GifEncoder` (spec D-ui §4.5): global palette sampled across frames,
/// median-cut quantizer, optional ordered Bayer 4×4 dither, LZW with a clear
/// code when the table fills (4096) and a NETSCAPE2.0 loop block.
///
/// Everything here is synchronous and free of Flutter imports, so it can run
/// inside [Isolate.run] (see [GifEncoder.encodeInIsolate]).
library;

import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'export_options.dart';

/// Ordered-dither matrix (Bayer 4×4).
const bayer4 = [
  [0, 8, 2, 10],
  [12, 4, 14, 6],
  [3, 11, 1, 9],
  [15, 7, 13, 5],
];

/// Dither offset added to every channel at pixel (x, y):
/// `(B[y&3][x&3]/16 − 0.5) * 32`, which is always the integer `2B − 16`.
int ditherThreshold(int x, int y) => 2 * bayer4[y & 3][x & 3] - 16;

/// Median-cut quantization of RGBA [pixels] (alpha ignored) to at most
/// [maxColors] (clamped 2–256) colours. Returns a flat RGB palette of exactly
/// `maxColors` entries (`3 * maxColors` bytes), padded with black.
Uint8List quantize(Uint8List pixels, int maxColors) {
  maxColors = maxColors.clamp(2, 256);
  final step = math.max(1, pixels.length ~/ (4 * 50000));
  final n = pixels.isEmpty ? 0 : ((pixels.length ~/ 4) + step - 1) ~/ step;
  // JS iterates `i < pixels.length` in steps of 4*step; pixel counts are whole.
  final colors = Int32List(n);
  var k = 0;
  for (var i = 0; i < pixels.length && k < n; i += 4 * step) {
    colors[k++] = (pixels[i] << 16) | (pixels[i + 1] << 8) | pixels[i + 2];
  }
  final out = Uint8List(maxColors * 3);
  if (k == 0) return out;

  // Boxes are contiguous [start, end) ranges of `colors`, kept in order.
  final starts = <int>[0];
  final ends = <int>[k];
  final ranges = <int>[_boxRange(colors, 0, k)];
  final tmp = Int32List(k);
  final counts = Int32List(256);

  while (starts.length < maxColors) {
    var best = -1, bestRange = -1;
    for (var b = 0; b < starts.length; b++) {
      if (ends[b] - starts[b] < 2) continue;
      final r = ranges[b] >> 2;
      if (r > bestRange) {
        bestRange = r;
        best = b;
      }
    }
    if (best == -1 || bestRange == 0) break;
    final s = starts[best], e = ends[best];
    final dim = ranges[best] & 3;
    final shift = 16 - 8 * dim;
    // Stable counting sort by the split channel (matches JS's stable sort).
    counts.fillRange(0, 256, 0);
    for (var i = s; i < e; i++) {
      counts[(colors[i] >> shift) & 255]++;
    }
    var acc = 0;
    for (var v = 0; v < 256; v++) {
      final c = counts[v];
      counts[v] = acc;
      acc += c;
    }
    for (var i = s; i < e; i++) {
      final c = colors[i];
      tmp[counts[(c >> shift) & 255]++] = c;
    }
    colors.setRange(s, e, tmp);
    final mid = s + (e - s) ~/ 2;
    starts
      ..[best] = s
      ..insert(best + 1, mid);
    ends
      ..[best] = mid
      ..insert(best + 1, e);
    ranges
      ..[best] = _boxRange(colors, s, mid)
      ..insert(best + 1, _boxRange(colors, mid, e));
  }

  for (var b = 0; b < starts.length; b++) {
    var r = 0, g = 0, bl = 0;
    final s = starts[b], e = ends[b], cnt = e - s;
    for (var i = s; i < e; i++) {
      final c = colors[i];
      r += (c >> 16) & 255;
      g += (c >> 8) & 255;
      bl += c & 255;
    }
    out[b * 3] = _jsRound(r / cnt);
    out[b * 3 + 1] = _jsRound(g / cnt);
    out[b * 3 + 2] = _jsRound(bl / cnt);
  }
  return out;
}

int _jsRound(double v) => (v + 0.5).floor();

/// Packs `maxRange << 2 | dim` for colours[s, e).
int _boxRange(Int32List colors, int s, int e) {
  var rMin = 255, rMax = 0, gMin = 255, gMax = 0, bMin = 255, bMax = 0;
  for (var i = s; i < e; i++) {
    final c = colors[i];
    final r = (c >> 16) & 255, g = (c >> 8) & 255, b = c & 255;
    if (r < rMin) rMin = r;
    if (r > rMax) rMax = r;
    if (g < gMin) gMin = g;
    if (g > gMax) gMax = g;
    if (b < bMin) bMin = b;
    if (b > bMax) bMax = b;
  }
  final rr = rMax - rMin, gr = gMax - gMin, br = bMax - bMin;
  final dim = (rr >= gr && rr >= br) ? 0 : (gr >= br ? 1 : 2);
  return (math.max(rr, math.max(gr, br)) << 2) | dim;
}

/// Memoized nearest-palette-entry lookup (squared RGB distance, first
/// minimum wins, early exit on an exact match).
class ColorLookup {
  ColorLookup(Uint8List palette) : _pal = palette, _count = palette.length ~/ 3 {
    _keys = Int32List(_cap)..fillRange(0, _cap, -1);
    _vals = Uint8List(_cap);
  }

  final Uint8List _pal;
  final int _count;
  int _cap = 1 << 12;
  int _size = 0;
  late Int32List _keys;
  late Uint8List _vals;

  int call(int r, int g, int b) {
    final key = (r << 16) | (g << 8) | b;
    var mask = _cap - 1;
    var h = ((key * 0x9E3779B1) >> 7) & mask;
    while (true) {
      final kk = _keys[h];
      if (kk == key) return _vals[h];
      if (kk == -1) break;
      h = (h + 1) & mask;
    }
    final idx = _nearest(r, g, b);
    if ((_size + 1) * 2 > _cap) {
      _grow();
      mask = _cap - 1;
      h = ((key * 0x9E3779B1) >> 7) & mask;
      while (_keys[h] != -1) {
        h = (h + 1) & mask;
      }
    }
    _keys[h] = key;
    _vals[h] = idx;
    _size++;
    return idx;
  }

  int _nearest(int r, int g, int b) {
    var bestDist = 1 << 30, best = 0;
    final p = _pal;
    for (var i = 0, j = 0; i < _count; i++, j += 3) {
      final dr = r - p[j], dg = g - p[j + 1], db = b - p[j + 2];
      final d = dr * dr + dg * dg + db * db;
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
      if (d == 0) break;
    }
    return best;
  }

  void _grow() {
    final oldK = _keys, oldV = _vals;
    _cap <<= 1;
    final mask = _cap - 1;
    _keys = Int32List(_cap)..fillRange(0, _cap, -1);
    _vals = Uint8List(_cap);
    for (var i = 0; i < oldK.length; i++) {
      final k = oldK[i];
      if (k == -1) continue;
      var h = ((k * 0x9E3779B1) >> 7) & mask;
      while (_keys[h] != -1) {
        h = (h + 1) & mask;
      }
      _keys[h] = k;
      _vals[h] = oldV[i];
    }
  }
}

/// Maps RGBA [px] (w×h) to palette indices, optionally with Bayer dither.
Uint8List indexFrame(
  Uint8List px,
  int w,
  int h,
  Uint8List palette, {
  bool dither = false,
  ColorLookup? lookup,
}) {
  final lk = lookup ?? ColorLookup(palette);
  final out = Uint8List(w * h);
  if (dither) {
    for (var y = 0; y < h; y++) {
      final row = bayer4[y & 3];
      for (var x = 0; x < w; x++) {
        final i = y * w + x, j = i * 4;
        final t = 2 * row[x & 3] - 16;
        out[i] = lk(
          (px[j] + t).clamp(0, 255),
          (px[j + 1] + t).clamp(0, 255),
          (px[j + 2] + t).clamp(0, 255),
        );
      }
    }
  } else {
    var lastKey = -1, lastIdx = 0;
    final n = w * h;
    for (var i = 0, j = 0; i < n; i++, j += 4) {
      final key = (px[j] << 16) | (px[j + 1] << 8) | px[j + 2];
      if (key != lastKey) {
        lastKey = key;
        lastIdx = lk(px[j], px[j + 1], px[j + 2]);
      }
      out[i] = lastIdx;
    }
  }
  return out;
}

class _BitWriter {
  Uint8List _buf = Uint8List(1 << 14);
  int _len = 0;
  int _bits = 0;
  int _count = 0;

  void write(int code, int size) {
    _bits |= code << _count;
    _count += size;
    while (_count >= 8) {
      _push(_bits & 0xFF);
      _bits >>= 8;
      _count -= 8;
    }
  }

  void flush() {
    if (_count > 0) _push(_bits & 0xFF);
    _bits = 0;
    _count = 0;
  }

  void _push(int b) {
    if (_len == _buf.length) {
      final n = Uint8List(_buf.length * 2)..setRange(0, _len, _buf);
      _buf = n;
    }
    _buf[_len++] = b;
  }

  Uint8List takeBytes() => Uint8List.sublistView(_buf, 0, _len);
}

/// GIF LZW compression of [indices] (each < `1 << minCodeSize`). Returns the
/// raw code stream (not yet split into sub-blocks).
Uint8List lzwEncode(Uint8List indices, int minCodeSize) {
  final clear = 1 << minCodeSize;
  final eoi = clear + 1;
  var codeSize = minCodeSize + 1;
  var next = eoi + 1;
  var limit = 1 << codeSize;
  final w = _BitWriter();

  w.write(clear, codeSize);
  if (indices.isEmpty) {
    w.write(eoi, codeSize);
    w.flush();
    return w.takeBytes();
  }

  // Dictionary (prefix code, symbol) → code, invalidated by generation.
  final codes = Int16List(4096 << 8);
  final stamps = Int32List(4096 << 8);
  var gen = 1;

  var current = indices[0];
  for (var p = 1; p < indices.length; p++) {
    final k = indices[p];
    final key = (current << 8) | k;
    if (stamps[key] == gen) {
      current = codes[key];
      continue;
    }
    w.write(current, codeSize);
    if (next < 4096) {
      stamps[key] = gen;
      codes[key] = next++;
      if (next > limit && codeSize < 12) {
        codeSize++;
        limit = 1 << codeSize;
      }
    } else {
      w.write(clear, codeSize);
      gen++;
      codeSize = minCodeSize + 1;
      next = eoi + 1;
      limit = 1 << codeSize;
    }
    current = k;
  }
  w.write(current, codeSize);
  w.write(eoi, codeSize);
  w.flush();
  return w.takeBytes();
}

/// Animated GIF89a encoder.
class GifEncoder {
  GifEncoder._();

  /// Samples every frame (step = `max(1, floor(len/(4*20000)))` pixels) into
  /// an RGBA buffer with alpha 255, as the original did before quantizing.
  static Uint8List samplePixels(List<Uint8List> frames) {
    final b = BytesBuilder(copy: false);
    for (final f in frames) {
      final step = math.max(1, f.length ~/ (4 * 20000));
      final n = ((f.length ~/ 4) + step - 1) ~/ step;
      final s = Uint8List(n * 4);
      var k = 0;
      for (var i = 0; i < f.length && k < s.length; i += 4 * step) {
        s[k] = f[i];
        s[k + 1] = f[i + 1];
        s[k + 2] = f[i + 2];
        s[k + 3] = 255;
        k += 4;
      }
      b.add(s);
    }
    return b.takeBytes();
  }

  /// Builds the global palette for [frames]; returns (palette padded to
  /// `2^palBits` entries, palBits).
  static (Uint8List, int) buildPalette(List<Uint8List> frames, int colors) {
    final pal = quantize(samplePixels(frames), colors);
    final count = pal.length ~/ 3;
    var palBits = 1;
    while ((1 << palBits) < count) {
      palBits++;
    }
    final padded = Uint8List((1 << palBits) * 3)..setRange(0, pal.length, pal);
    return (padded, palBits);
  }

  /// Encodes RGBA [frames] (each `width*height*4` bytes) into a GIF file.
  static Uint8List encode(
    List<Uint8List> frames,
    int width,
    int height, {
    GifOptions options = const GifOptions(),
    void Function(int done, int total)? onFrame,
  }) {
    if (frames.isEmpty) throw ArgumentError('No frames to export');
    for (final f in frames) {
      if (f.length < width * height * 4) {
        throw ArgumentError('Frame buffer smaller than ${width}x$height RGBA');
      }
    }
    final (palette, palBits) = buildPalette(frames, options.colors);
    final minCodeSize = math.max(2, palBits);

    final out = BytesBuilder(copy: false);
    final head = BytesBuilder();
    head.add('GIF89a'.codeUnits);
    _short(head, width);
    _short(head, height);
    head.addByte(0x80 | ((palBits - 1) & 7) | (((palBits - 1) & 7) << 4));
    head.addByte(0);
    head.addByte(0);
    head.add(palette);
    if (options.loop) {
      head.add([0x21, 0xFF, 11]);
      head.add('NETSCAPE2.0'.codeUnits);
      head.add([3, 1, 0, 0, 0]);
    }
    out.add(head.takeBytes());

    final lookup = ColorLookup(palette);
    for (var f = 0; f < frames.length; f++) {
      final fh = BytesBuilder();
      fh.add([0x21, 0xF9, 4, 0x00]);
      _short(fh, options.delayCs);
      fh.add([0, 0]);
      fh.addByte(0x2C);
      _short(fh, 0);
      _short(fh, 0);
      _short(fh, width);
      _short(fh, height);
      fh.addByte(0);
      fh.addByte(minCodeSize);
      out.add(fh.takeBytes());

      final idx = indexFrame(
        frames[f],
        width,
        height,
        palette,
        dither: options.dither,
        lookup: lookup,
      );
      out.add(_subBlocks(lzwEncode(idx, minCodeSize)));
      onFrame?.call(f + 1, frames.length);
    }
    out.addByte(0x3B);
    return out.takeBytes();
  }

  /// Runs [encode] on a background isolate, transferring the frame buffers.
  static Future<Uint8List> encodeInIsolate(
    List<Uint8List> frames,
    int width,
    int height, {
    GifOptions options = const GifOptions(),
  }) async {
    final transfer = [
      for (final f in frames) TransferableTypedData.fromList([f]),
    ];
    final result = await Isolate.run(() {
      final fs = [for (final t in transfer) t.materialize().asUint8List()];
      return TransferableTypedData.fromList([encode(fs, width, height, options: options)]);
    }, debugName: 'gif-encode');
    return result.materialize().asUint8List();
  }

  static void _short(BytesBuilder b, int v) {
    b.addByte(v & 0xFF);
    b.addByte((v >> 8) & 0xFF);
  }

  static Uint8List _subBlocks(Uint8List data) {
    final blocks = (data.length + 254) ~/ 255;
    final out = Uint8List(data.length + blocks + 1);
    var o = 0;
    for (var p = 0; p < data.length; p += 255) {
      final n = math.min(255, data.length - p);
      out[o++] = n;
      out.setRange(o, o + n, data, p);
      o += n;
    }
    out[o] = 0;
    return out;
  }
}
