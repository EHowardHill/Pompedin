/// Bridge to the iOS runner's AVFoundation/UIKit services
/// (`ios/Runner/MediaChannel.swift`): the share sheet, audio decoding and
/// H.264/AAC MP4 encoding. iOS apps can't run FFmpeg as a process, so these
/// replace it there.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

class NativeMedia {
  const NativeMedia();

  static const _ch = MethodChannel('pompedin/media');

  /// True where the native services exist (the iOS runner).
  static bool get available => Platform.isIOS;

  /// The platform instance, or null on desktop.
  static NativeMedia? get platform => available ? const NativeMedia() : null;

  /// Presents the system share sheet for [paths] (Save to Files, Photos,
  /// AirDrop…), anchored at [from] in logical pixels. True if the user
  /// completed an action.
  Future<bool> share(List<String> paths, {Rect? from}) async {
    final r = await _ch.invokeMethod<bool>('share', {
      'paths': paths,
      if (from != null) ...{'x': from.left, 'y': from.top, 'w': from.width, 'h': from.height},
    });
    return r ?? false;
  }

  /// Matches the native window chrome to the app theme
  /// ('light' | 'dark' | 'system').
  Future<void> setAppearance(String mode) =>
      _ch.invokeMethod<void>('setAppearance', {'mode': mode});

  /// Decodes the audio file at [path] to mono float samples at [rate].
  Future<Float32List?> decodeAudio(String path, {int rate = 22050}) async {
    final r = await _ch.invokeMethod<Float32List>('decodeAudio', {'path': path, 'rate': rate});
    return r == null || r.isEmpty ? null : r;
  }

  /// Starts an MP4 (H.264 High + AAC) at [path]; frames are [width]×[height]
  /// RGBA and padded to even sizes. [audioPath] is mixed in at [volume],
  /// trimmed to [duration] seconds.
  Future<void> mp4Start({
    required String path,
    required int width,
    required int height,
    required int fps,
    required int bitrate,
    required double duration,
    String? audioPath,
    double volume = 1,
  }) => _ch.invokeMethod<void>('mp4Start', {
    'path': path,
    'width': width,
    'height': height,
    'fps': fps,
    'bitrate': bitrate,
    'duration': duration,
    'audioPath': audioPath,
    'volume': volume,
  });

  Future<void> mp4Frame(Uint8List rgba) => _ch.invokeMethod<void>('mp4Frame', {'rgba': rgba});

  Future<void> mp4Finish() => _ch.invokeMethod<void>('mp4Finish');

  Future<void> mp4Cancel() => _ch.invokeMethod<void>('mp4Cancel');
}
