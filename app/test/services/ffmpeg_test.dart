import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/services/export/ffmpeg.dart';

void main() {
  group('buildMp4Args', () {
    test('video only', () {
      final a = buildMp4Args(
        width: 640,
        height: 480,
        fps: 12,
        frameCount: 24,
        outputPath: '/out/a.mp4',
      );
      expect(
        a.join(' '),
        [
          '-y -hide_banner -f rawvideo -pix_fmt rgba -s 640x480 -r 12 -i -',
          '-c:v libx264 -pix_fmt yuv420p -preset medium -crf 18',
          '-vf pad=ceil(iw/2)*2:ceil(ih/2)*2 -t 2.0000 -movflags +faststart /out/a.mp4',
        ].join(' '),
      );
      expect(a, isNot(contains('-c:a')));
    });

    test('with audio, odd size, fps clamp', () {
      final a = buildMp4Args(
        width: 333,
        height: 101,
        fps: 0,
        frameCount: 7,
        outputPath: '/o.mp4',
        audioPath: '/tmp/track.wav',
        audioVolume: 0.8,
      );
      expect(a.sublist(a.indexOf('-s'), a.indexOf('-s') + 4), ['-s', '333x101', '-r', '1']);
      expect(a.sublist(a.lastIndexOf('-i'), a.lastIndexOf('-i') + 2), ['-i', '/tmp/track.wav']);
      final s = a.join(' ');
      expect(s, contains('-map 0:v:0 -map 1:a:0?'));
      expect(s, contains('-vf pad=ceil(iw/2)*2:ceil(ih/2)*2'));
      expect(s, contains('-c:a aac -b:a 192k -filter:a volume=0.80'));
      expect(s, contains('-t 7.0000'));
      expect(a.last, '/o.mp4');
    });

    test('duration formatting', () {
      final a = buildMp4Args(width: 2, height: 2, fps: 24, frameCount: 10, outputPath: 'x');
      expect(a[a.indexOf('-t') + 1], '0.4167');
    });
  });

  group('FfmpegLocator', () {
    test('bundled path', () {
      expect(
        FfmpegLocator.bundledPath('/A/Pompedin.app/Contents/MacOS/Pompedin', macOS: true),
        '/A/Pompedin.app/Contents/Resources/ffmpeg',
      );
      expect(
        FfmpegLocator.bundledPath('/opt/pompedin/pompedin', macOS: false, windows: false),
        '/opt/pompedin/ffmpeg',
      );
    });

    test('search order: bundled, common paths, PATH', () async {
      final checked = <String>[];
      final l = FfmpegLocator(
        resolvedExecutable: '/A/X.app/Contents/MacOS/X',
        commonPaths: ['/c1', '/c2'],
        exists: (p) async {
          checked.add(p);
          return p == '/c2';
        },
        searchPath: () async => '/path/ffmpeg',
      );
      expect(await l.locate(), '/c2');
      expect(checked.length, 3);
      expect(checked.sublist(1), ['/c1', '/c2']);

      final l2 = FfmpegLocator(
        resolvedExecutable: '/x/y',
        commonPaths: const [],
        exists: (_) async => false,
        searchPath: () async => '/path/ffmpeg',
      );
      expect(await l2.locate(), '/path/ffmpeg');

      final l3 = FfmpegLocator(
        resolvedExecutable: '/x/y',
        commonPaths: const [],
        exists: (_) async => false,
        searchPath: () async => null,
      );
      expect(await l3.locate(), isNull);
      expect(FfmpegLocator.notFoundMessage, startsWith('FFmpeg was not found'));
    });
  });

  test('audioExtension', () {
    expect(audioExtension('song.WAV', ''), 'wav');
    expect(audioExtension('', 'audio/mpeg'), 'mp3');
    expect(audioExtension('noext', 'audio/mp4'), 'm4a');
    expect(audioExtension('', ''), 'mp3');
  });

  test('tail', () {
    expect(tail('abc', 2), 'bc');
    expect(tail('x' * 2000).length, 1500);
  });

  test('CancelToken', () async {
    final t = CancelToken();
    expect(t.isCancelled, isFalse);
    t.check();
    t.cancel();
    await t.whenCancelled;
    expect(t.check, throwsA(isA<ExportCancelled>()));
  });
}
