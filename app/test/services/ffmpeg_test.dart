import 'dart:io';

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
          '-c:v h264_videotoolbox -pix_fmt yuv420p',
          '-b:v 2000k -maxrate 3000k -bufsize 4000k -profile:v high -allow_sw 1',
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
      expect(
        s,
        contains('-c:a aac_at -ar 48000 -ac 2 -b:a 192k -aac_at_mode cvbr -filter:a volume=0.80'),
      );
      final native = buildMp4Args(
        width: 2,
        height: 2,
        fps: 1,
        frameCount: 1,
        outputPath: 'o.mp4',
        audioPath: 'a.wav',
        audioEncoder: AacEncoder.native,
      ).join(' ');
      expect(native, contains('-c:a aac -ar 48000 -ac 2 -b:a 192k -filter:a'));
      expect(native, isNot(contains('aac_at_mode')));
      expect(s, contains('-t 7.0000'));
      expect(a.last, '/o.mp4');
    });

    test('per-encoder quality settings', () {
      String args(H264Encoder e) => buildMp4Args(
        width: 1920,
        height: 1080,
        fps: 24,
        frameCount: 24,
        outputPath: 'o.mp4',
        encoder: e,
      ).join(' ');
      expect(
        args(H264Encoder.videotoolbox),
        contains('-c:v h264_videotoolbox -pix_fmt yuv420p -b:v 12442k'),
      );
      expect(
        args(H264Encoder.x264),
        contains('-c:v libx264 -pix_fmt yuv420p -preset medium -crf 18'),
      );
      expect(args(H264Encoder.openh264), contains('-c:v libopenh264 -pix_fmt yuv420p -b:v 12442k'));
    });

    test('bitrate scales with size and is clamped', () {
      expect(videoBitrateKbps(1920, 1080, 24), 12442);
      expect(videoBitrateKbps(320, 240, 12), 2000);
      expect(videoBitrateKbps(3840, 2160, 60), 60000);
    });

    test('duration formatting', () {
      final a = buildMp4Args(width: 2, height: 2, fps: 24, frameCount: 10, outputPath: 'x');
      expect(a[a.indexOf('-t') + 1], '0.4167');
    });
  });

  group('encoder detection', () {
    const sample = '''
Encoders:
 V..... = Video
 A..... = Audio
 ------
 V....D h264_videotoolbox    VideoToolbox H.264 Encoder (codec h264)
 V....D libx264              libx264 H.264 / AVC (codec h264)
 A....D aac                  AAC (Advanced Audio Coding)
''';

    test('parses encoder names', () {
      expect(parseEncoders(sample), {'h264_videotoolbox', 'libx264', 'aac'});
    });

    test('prefers VideoToolbox, then x264, then OpenH264', () {
      expect(H264Encoder.pick({'libx264', 'h264_videotoolbox'}), H264Encoder.videotoolbox);
      expect(H264Encoder.pick({'libx264', 'libopenh264'}), H264Encoder.x264);
      expect(H264Encoder.pick({'libopenh264'}), H264Encoder.openh264);
      expect(H264Encoder.pick({'aac', 'mpeg4'}), isNull);
    });

    test('prefers Apple AAC, falls back to the native encoder', () {
      expect(AacEncoder.pick({'aac', 'aac_at'}), AacEncoder.audiotoolbox);
      expect(AacEncoder.pick({'aac'}), AacEncoder.native);
      expect(AacEncoder.pick({}), AacEncoder.native);
    });

    test('the bundled binary is LGPL with VideoToolbox', () async {
      final bin = File('macos/ffmpeg/ffmpeg-arm64');
      if (!Platform.isMacOS || !bin.existsSync()) return;
      final l = await Process.run(bin.path, ['-hide_banner', '-L']);
      expect('${l.stdout}', contains('GNU Lesser General Public'));
      expect('${l.stdout}', isNot(contains('GNU General Public License as published')));
      final enc = await FfmpegLocator().encoders(bin.path);
      expect(H264Encoder.pick(enc), H264Encoder.videotoolbox);
      expect(AacEncoder.pick(enc), AacEncoder.audiotoolbox);
      expect(enc, isNot(contains('aac')), reason: 'only Apple\'s AAC encoder is bundled');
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
