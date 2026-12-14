import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/model/drawing.dart';
import 'package:pompedin/core/model/layer.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/core/util/color.dart';
import 'package:pompedin/render/assets.dart';
import 'package:pompedin/render/scene.dart';
import 'package:pompedin/services/export/exporter.dart';
import 'package:pompedin/services/platform/native_media.dart';

/// 40×30 project: a red filled square at (10,10)-(20,20) on frame 0, moved
/// to (20,10)-(30,20) on frame 2.
Project testProject({Asset? audio}) {
  Drawing square(double x) => Drawing([
    PathShape(
      subpaths: [
        BezierPath([
          Segment(Vec(x, 10)),
          Segment(Vec(x + 10, 10)),
          Segment(Vec(x + 10, 20)),
          Segment(Vec(x, 20)),
        ], closed: true),
      ],
      fillColor: const Rgba(1, 0, 0),
    ),
  ]);
  return Project(
    width: 40,
    height: 30,
    fps: 10,
    length: 4,
    audio: audio,
    layers: [
      DrawLayer(id: 1, name: 'L', frames: SplayTreeMap.of({0: square(10), 2: square(20)})),
    ],
    nextId: 2,
  );
}

Uint8List sineWav({int sampleRate = 8000, double seconds = 1}) {
  final n = (sampleRate * seconds).round();
  final data = ByteData(44 + n * 2);
  void s(int o, String t) {
    for (var i = 0; i < 4; i++) {
      data.setUint8(o + i, t.codeUnitAt(i));
    }
  }

  s(0, 'RIFF');
  data.setUint32(4, 36 + n * 2, Endian.little);
  s(8, 'WAVE');
  s(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  s(36, 'data');
  data.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    data.setInt16(
      44 + i * 2,
      (math.sin(i / sampleRate * 2 * math.pi * 440) * 12000).round(),
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}

void main() {
  late Directory dir;
  late Exporter exporter;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('pompedin_export_test_');
    exporter = Exporter(SceneRenderer(brushes: BrushLibrary(), images: ImageStore()));
  });
  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  bool isRed(img.Pixel p) => p.r > 200 && p.g < 50 && p.b < 50;

  testWidgets('frame PNG: opaque and transparent', (tester) async {
    await tester.runAsync(() async {
      final p = testProject();
      final path = '${dir.path}/frame_1.png';
      await exporter.exportPng(p, 0, path, background: const Rgba(0, 0, 1));
      final im = img.decodePng(await File(path).readAsBytes())!;
      expect((im.width, im.height), (40, 30));
      expect(isRed(im.getPixel(15, 15)), isTrue);
      final bg = im.getPixel(2, 2);
      expect((bg.r, bg.g, bg.b), (0, 0, 255));

      await exporter.exportPng(p, 0, path, transparent: true);
      final t = img.decodePng(await File(path).readAsBytes())!;
      expect(t.getPixel(2, 2).a, 0);
      expect(t.getPixel(15, 15).a, 255);
    });
  });

  testWidgets('PNG sequence: range, scale, padding, opaque white for transparent', (tester) async {
    await tester.runAsync(() async {
      final p = testProject();
      final r = ExportRange.fromUi(from1: 2, to1: 4, frameCount: p.length);
      final done = <int>[];
      final n = await exporter.exportSequence(
        p,
        dir.path,
        r,
        0.5,
        transparent: true,
        progress: (d, t) => done.add(d),
      );
      expect(n, 3);
      expect(done, [1, 2, 3]);
      final names = dir.listSync().map((e) => e.uri.pathSegments.last).toList()..sort();
      expect(names, ['frame_2.png', 'frame_3.png', 'frame_4.png']);
      final im = img.decodePng(await File('${dir.path}/frame_3.png').readAsBytes())!;
      expect((im.width, im.height), (20, 15));
      final bg = im.getPixel(1, 1);
      expect((bg.r, bg.g, bg.b, bg.a), (255, 255, 255, 255));
      // Frame index 2 has the square moved right: x 20..30 → 10..15 at 0.5.
      expect(isRed(im.getPixel(12, 7)), isTrue);
      expect(isRed(im.getPixel(7, 7)), isFalse);
    });
  });

  testWidgets('animated GIF', (tester) async {
    await tester.runAsync(() async {
      final p = testProject();
      final path = '${dir.path}/animation.gif';
      final n = await exporter.exportGif(
        p,
        path,
        ExportRange.all(p.length),
        2,
        options: const GifOptions(colors: 32, loop: true),
      );
      expect(n, 4);
      final gif = img.decodeGif(await File(path).readAsBytes())!;
      expect((gif.width, gif.height), (80, 60));
      expect(gif.numFrames, 4);
      expect(gif.frames.first.frameDuration, 100); // round(100/10) cs
      expect(isRed(gif.frames[0].getPixel(30, 30)), isTrue);
      expect(isRed(gif.frames[2].getPixel(30, 30)), isFalse);
      expect(isRed(gif.frames[2].getPixel(50, 30)), isTrue);
      final w = gif.frames[0].getPixel(2, 2);
      expect((w.r, w.g, w.b), (255, 255, 255));
    });
  });

  testWidgets('spritesheet layout and size limit', (tester) async {
    await tester.runAsync(() async {
      final p = testProject();
      final path = '${dir.path}/sheet.png';
      final layout = await exporter.exportSpritesheet(
        p,
        path,
        ExportRange.all(p.length),
        1,
        options: const SpritesheetOptions(cols: 3, pad: 2),
      );
      expect((layout.cols, layout.rows), (3, 2));
      final im = img.decodePng(await File(path).readAsBytes())!;
      expect((im.width, im.height), (3 * 42 - 2, 2 * 32 - 2));
      expect(isRed(im.getPixel(15, 15)), isTrue); // frame 0
      expect(im.getPixel(41, 5).a, 0); // padding column is transparent
      expect(isRed(im.getPixel(84 + 25, 15)), isTrue); // frame 2 (moved)
      expect(isRed(im.getPixel(15, 32 + 15)), isFalse); // frame 3 holds frame 2
      expect(im.getPixel(42 + 5, 32 + 5).a, 0); // empty cell

      expect(
        () => exporter.exportSpritesheet(
          p,
          path,
          ExportRange.all(p.length),
          200,
          options: const SpritesheetOptions(cols: 4),
        ),
        throwsA(isA<ExportException>().having((e) => e.message, 'message', contains('too large'))),
      );
    });
  });

  testWidgets('MP4 with the bundled LGPL ffmpeg (VideoToolbox)', (tester) async {
    final bin = File('macos/ffmpeg/ffmpeg-arm64').absolute.path;
    if (!Platform.isMacOS || !File(bin).existsSync()) {
      markTestSkipped('bundled ffmpeg is macOS-only');
      return;
    }
    await tester.runAsync(() async {
      final e = Exporter(
        exporter.renderer,
        ffmpeg: FfmpegLocator(
          resolvedExecutable: '/nonexistent/Pompedin',
          commonPaths: [bin],
          searchPath: () async => null,
        ),
      );
      final out = '${dir.path}/bundled.mp4';
      await e.exportMp4(
        testProject(
          audio: Asset(id: 'a', bytes: sineWav(seconds: 2), name: 'tone.wav'),
        ),
        out,
        background: Rgba.white,
      );
      final info = (await Process.run(bin, ['-hide_banner', '-i', out])).stderr as String;
      expect(info, contains('h264 (High)'));
      expect(info, contains('aac (LC)'));
      expect(info, contains('48000 Hz, stereo'));
    });
  });

  testWidgets('MP4 via ffmpeg (skipped without ffmpeg)', (tester) async {
    await tester.runAsync(() async {
      final exe = await FfmpegLocator().locate();
      if (exe == null) {
        markTestSkipped('ffmpeg not installed');
        return;
      }
      final p = testProject(
        audio: Asset(id: 'a', bytes: sineWav(seconds: 2), name: 'tone.wav'),
      );
      final out = '${dir.path}/anim.mp4';
      final statuses = <String>[];
      await exporter.exportMp4(
        p,
        out,
        scale: 0.75, // 30×23 → padded to even
        background: Rgba.white,
        progress: (v, s) => statuses.add(s),
      );
      expect(await File(out).length(), greaterThan(500));
      expect(statuses.first, 'Preparing export...');
      expect(statuses, contains('Rendering frame 4 of 4'));
      final probe = await Process.run(exe, ['-hide_banner', '-i', out]);
      final info = probe.stderr as String;
      expect(info, contains('h264'));
      expect(info, contains('30x24'));
      expect(info, contains('aac'));
      expect(info, contains('Duration: 00:00:00.4'));

      // Cancelling mid-render kills ffmpeg and deletes the partial output.
      final cancel = CancelToken();
      await expectLater(
        exporter.exportMp4(
          p,
          out,
          background: Rgba.white,
          cancel: cancel,
          progress: (v, s) {
            if (s == 'Rendering frame 2 of 4') cancel.cancel();
          },
        ),
        throwsA(isA<ExportCancelled>()),
      );
      expect(File(out).existsSync(), isFalse);
    });
  });

  testWidgets('MP4 without ffmpeg reports a clear error', (tester) async {
    await tester.runAsync(() async {
      final e = Exporter(
        exporter.renderer,
        ffmpeg: FfmpegLocator(
          resolvedExecutable: '/none/x',
          commonPaths: const [],
          exists: (_) async => false,
          searchPath: () async => null,
        ),
      );
      await expectLater(
        e.exportMp4(testProject(), '${dir.path}/x.mp4', background: Rgba.white),
        throwsA(
          isA<ExportException>().having((e) => e.message, 'message', startsWith('FFmpeg was not')),
        ),
      );
    });
  });

  test('blitRgba copies rows at offset', () {
    final sheet = Uint8List(4 * 3 * 4);
    final px = Uint8List.fromList(List.generate(2 * 2 * 4, (i) => i + 1));
    Exporter.blitRgba(sheet, 4, px, 2, 2, (1, 1));
    expect(sheet.sublist((1 * 4 + 1) * 4, (1 * 4 + 3) * 4), px.sublist(0, 8));
    expect(sheet.sublist((2 * 4 + 1) * 4, (2 * 4 + 3) * 4), px.sublist(8, 16));
    expect(sheet.sublist(0, 16), Uint8List(16));
  });

  test('opaque background', () {
    expect(Exporter.opaqueBackground(const Rgba(0, 0, 1, 0.5), false), const Rgba(0, 0, 1));
    expect(Exporter.opaqueBackground(const Rgba(0, 0, 1), true), Rgba.white);
  });

  group('MP4 through the iPad media channel', () {
    const channel = MethodChannel('pompedin/media');
    final calls = <MethodCall>[];
    String? failOn;
    setUp(() {
      calls.clear();
      failOn = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          calls.add(call);
          if (call.method == failOn) throw PlatformException(code: 'x', message: 'disk full');
          return null;
        },
      );
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    testWidgets('streams frames and passes the soundtrack', (tester) async {
      await tester.runAsync(() async {
        final e = Exporter(exporter.renderer, native: const NativeMedia());
        final p = testProject(
          audio: Asset(id: 'a', bytes: sineWav(seconds: 1), name: 'tone.wav'),
        );
        await e.exportMp4(p, '${dir.path}/out.mp4', background: Rgba.white, audioVolume: 2);
        final names = calls.map((c) => c.method).toList();
        expect(names.first, 'mp4Start');
        expect(names.last, 'mp4Finish');
        expect(names.where((n) => n == 'mp4Frame').length, p.length);
        final start = calls.first.arguments as Map;
        expect(start['path'], '${dir.path}/out.mp4');
        expect(start['fps'], p.fps);
        expect(start['duration'], closeTo(p.length / p.fps, 1e-9));
        expect(start['volume'], 1.0, reason: 'clamped');
        expect(start['audioPath'] as String, endsWith('.wav'));
        expect(File(start['audioPath'] as String).existsSync(), isFalse, reason: 'temp removed');
        final rgba = (calls[1].arguments as Map)['rgba'] as Uint8List;
        expect(rgba.length, start['width'] * start['height'] * 4);
      });
    });

    testWidgets('a failing frame cancels the writer with a clear error', (tester) async {
      await tester.runAsync(() async {
        failOn = 'mp4Frame';
        final e = Exporter(exporter.renderer, native: const NativeMedia());
        await expectLater(
          e.exportMp4(testProject(), '${dir.path}/out.mp4', background: Rgba.white),
          throwsA(
            isA<ExportException>().having((x) => x.message, 'message', contains('disk full')),
          ),
        );
        expect(calls.last.method, 'mp4Cancel');
      });
    });
  });
}
