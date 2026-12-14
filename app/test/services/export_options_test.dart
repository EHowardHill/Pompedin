import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/services/export/export_options.dart';

void main() {
  group('ExportRange', () {
    test('1-based fields → clamped 0-based', () {
      final r = ExportRange.fromUi(from1: 3, to1: 10, frameCount: 24);
      expect((r.from, r.to, r.count), (2, 9, 8));
    });

    test('blank fields mean whole animation', () {
      final r = ExportRange.fromUi(frameCount: 24);
      expect((r.from, r.to), (0, 23));
      expect(ExportRange.all(24), r);
    });

    test('clamps to the animation and swaps reversed ranges', () {
      expect(ExportRange.fromUi(from1: -5, to1: 99, frameCount: 10), ExportRange.all(10));
      final r = ExportRange.fromUi(from1: 8, to1: 3, frameCount: 10);
      expect((r.from, r.to), (2, 7));
      expect(r.frames.toList(), [2, 3, 4, 5, 6, 7]);
    });

    test('syncExportRangeFields', () {
      expect(syncExportRangeFields(1, 30, 24), (1, 24));
      expect(syncExportRangeFields(30, 0, 24), (1, 24));
      expect(syncExportRangeFields(5, 10, 24), (5, 10));
    });
  });

  group('scale & presets', () {
    test('output size rounds', () {
      expect(exportSize(640, 480, 0.5), (320, 240));
      expect(exportSize(333, 101, 1.5), (500, 152));
      expect(parseScale('2'), 2);
      expect(parseScale(''), 1);
      expect(parseScale('0'), 1);
    });

    test('640×480 → yt1080 scale 2.25 → 1440×1080', () {
      expect(ExportPreset.yt1080.scaleFor(640, 480), 2.25);
      expect(ExportPreset.yt1080.outputSize(640, 480), (1440, 1080));
      expect(ExportPreset.yt1080.toast(640, 480), 'Preset applied: YouTube 1080p (1440×1080)');
    });

    test('other presets', () {
      expect(ExportPreset.canvas.scaleFor(640, 480), 1);
      expect(ExportPreset.yt4k.scaleFor(1920, 1080), 2);
      expect(ExportPreset.webgif.scaleFor(1920, 1080), 0.5);
      expect(ExportPreset.webgif.gifColors, 128);
      expect(ExportPreset.webgif.gifDither, isTrue);
      expect(ExportPreset.yt1080.gifColors, isNull);
      // Rounded to 2 decimals, floored at 0.1.
      expect(ExportPreset.yt1080.scaleFor(700, 500), 2.16);
      expect(ExportPreset.webgif.scaleFor(20000, 20000), 0.1);
      expect(ExportPreset.scaleLabel(2.25), '225%');
    });

    test('gif delay', () {
      expect(gifDelayCs(12), 8);
      expect(gifDelayCs(24), 4);
      expect(gifDelayCs(30), 3);
      expect(GifOptions.forFps(10).delayCs, 10);
    });
  });

  group('sequence names', () {
    test('padded to digits of last frame', () {
      final r = ExportRange.fromUi(frameCount: 24);
      expect(sequenceFileName(0, r), 'frame_01.png');
      expect(sequenceFileName(23, r), 'frame_24.png');
      final r2 = ExportRange.fromUi(from1: 1, to1: 9, frameCount: 200);
      expect(sequenceFileName(0, r2), 'frame_1.png');
      final r3 = ExportRange.fromUi(from1: 5, to1: 120, frameCount: 200);
      expect(sequenceFileName(4, r3), 'frame_005.png');
    });
  });

  group('spritesheet', () {
    test('layout math', () {
      final l = SpritesheetLayout(
        count: 10,
        frameWidth: 100,
        frameHeight: 50,
        options: const SpritesheetOptions(cols: 4, pad: 2),
      );
      expect((l.cols, l.rows), (4, 3));
      expect(l.width, 4 * 102 - 2);
      expect(l.height, 3 * 52 - 2);
      expect(l.offsetOf(0), (0, 0));
      expect(l.offsetOf(5), (102, 52));
      expect(l.fileName, 'spritesheet_4x3.png');
      expect(l.tooLarge, isFalse);
    });

    test('options defaults and clamping', () {
      final o = SpritesheetOptions.fromUi(cols: 0, pad: -3);
      expect((o.cols, o.pad), (8, 0));
      expect(const SpritesheetOptions(cols: -1).cols, 1);
    });

    test('size limit', () {
      SpritesheetLayout make(int cols) => SpritesheetLayout(
        count: 100,
        frameWidth: 1920,
        frameHeight: 1080,
        options: SpritesheetOptions(cols: cols),
      );
      expect(make(8).width, 15360);
      expect(make(8).tooLarge, isFalse); // 13 rows × 1080 = 14040
      expect(make(9).tooLarge, isTrue);
      expect(make(2).tooLarge, isTrue); // 50 rows
    });
  });
}
