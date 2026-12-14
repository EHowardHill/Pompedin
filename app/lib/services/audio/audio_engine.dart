/// Desktop soundtrack playback (spec D-ui §5) backed by `audioplayers`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as pth;

import '../../core/model/project.dart';
import '../../editor/editor.dart';
import '../export/ffmpeg.dart';
import 'audio_decode.dart';

export 'audio_decode.dart' show DecodedAudio, computePeaks, decodeAudio;

/// [AudioEngine] for macOS/Windows/Linux. The asset bytes are written to a
/// temp file and played with [DeviceFileSource]; the waveform is decoded
/// separately ([decodeAudio]). If decoding fails, [peaks] is empty but
/// playback still works; if playback fails, the waveform still shows.
class DesktopAudioEngine implements AudioEngine {
  DesktopAudioEngine({FfmpegLocator? ffmpeg, AudioPlayer Function()? playerFactory})
    : _ffmpeg = ffmpeg ?? FfmpegLocator.shared,
      _playerFactory = playerFactory ?? AudioPlayer.new;

  final FfmpegLocator _ffmpeg;
  final AudioPlayer Function() _playerFactory;

  AudioPlayer? _player;
  StreamSubscription<void>? _completeSub;
  Directory? _tmp;
  DecodedAudio? _decoded;
  double _duration = 0;
  bool _loaded = false;
  bool _playable = false;
  double _volume = 0.8;
  final _peakCache = <int, List<double>>{};

  // Playback clock (like the original's ctx.currentTime/startOffset).
  bool _playing = false;
  double _startOffset = 0;
  final _clock = Stopwatch();
  int _gen = 0;
  int _loadGen = 0;
  Timer? _snippetTimer;

  @override
  bool get loaded => _loaded;

  @override
  double get duration => _duration;

  /// Decoded waveform samples, if decoding succeeded.
  DecodedAudio? get decoded => _decoded;

  /// Whether the platform player accepted the file.
  bool get playable => _playable;

  @override
  List<double> peaks(int fps) {
    final d = _decoded;
    if (d == null || fps < 1) return const [];
    return _peakCache.putIfAbsent(fps, () => computePeaks(d.samples, d.sampleRate, fps));
  }

  @override
  Future<void> load(Asset? audio) async {
    final gen = ++_loadGen;
    await stop();
    await _unload();
    if (audio == null || audio.bytes.isEmpty) return;

    final decodeFuture = decodeAudio(
      audio.bytes,
      name: audio.name,
      mime: audio.mime,
      ffmpeg: _ffmpeg,
    ).catchError((Object _) => null);

    var playable = false;
    Duration? playerDuration;
    try {
      final tmp = await Directory.systemTemp.createTemp('pompedin_track_');
      _tmp = tmp;
      final path = pth.join(tmp.path, 'track.${audioExtension(audio.name, audio.mime)}');
      await File(path).writeAsBytes(audio.bytes, flush: true);
      final player = _player ??= _createPlayer();
      await player.setReleaseMode(ReleaseMode.stop);
      await player.setSource(DeviceFileSource(path));
      await player.setVolume(_volume);
      playerDuration = await player.getDuration();
      playable = true;
    } catch (e) {
      debugPrint('Audio playback unavailable: $e');
    }

    final decoded = await decodeFuture;
    if (gen != _loadGen) return; // superseded by a newer load
    _decoded = decoded;
    _playable = playable;
    _duration =
        decoded?.duration ?? (playerDuration == null ? 0 : playerDuration.inMicroseconds / 1e6);
    _loaded = playable || decoded != null;
  }

  AudioPlayer _createPlayer() {
    final p = _playerFactory();
    _completeSub = p.onPlayerComplete.listen((_) {
      _playing = false;
      _clock.stop();
    });
    return p;
  }

  Future<void> _unload() async {
    _decoded = null;
    _duration = 0;
    _loaded = false;
    _playable = false;
    _peakCache.clear();
    final t = _tmp;
    _tmp = null;
    if (t != null) {
      try {
        await t.delete(recursive: true);
      } catch (_) {}
    }
  }

  @override
  Future<void> play(double fromSeconds) async {
    await stop();
    if (!_playable) return;
    var from = math.max(0.0, fromSeconds);
    if (_duration > 0 && from >= _duration) from = 0;
    final gen = _gen;
    await _seekAndResume(from);
    if (gen != _gen) return;
    _startOffset = from;
    _clock
      ..reset()
      ..start();
    _playing = true;
  }

  @override
  Future<void> playSnippet(double fromSeconds, double seconds) async {
    await stop();
    if (!_playable || seconds <= 0) return;
    final from = math.max(0.0, fromSeconds);
    if (_duration > 0 && from >= _duration) return;
    final len = _duration > 0 ? math.min(seconds, _duration - from) : seconds;
    final gen = _gen;
    await _seekAndResume(from);
    if (gen != _gen) return;
    _snippetTimer = Timer(Duration(microseconds: (len * 1e6).round()), () {
      if (gen == _gen) unawaited(_pause());
    });
  }

  Future<void> _seekAndResume(double from) async {
    final p = _player;
    if (p == null) return;
    try {
      await p.seek(Duration(microseconds: (from * 1e6).round()));
      await p.resume();
    } catch (e) {
      debugPrint('Audio play failed: $e');
    }
  }

  Future<void> _pause() async {
    try {
      await _player?.pause();
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    _gen++;
    _snippetTimer?.cancel();
    _snippetTimer = null;
    final wasActive = _playing || _player?.state == PlayerState.playing;
    _playing = false;
    _clock.stop();
    if (wasActive) await _pause();
  }

  @override
  double? get position {
    if (!_playing) return null;
    final pos = _startOffset + _clock.elapsedMicroseconds / 1e6;
    if (_duration > 0 && pos >= _duration) {
      _playing = false;
      _clock.stop();
      return null;
    }
    return pos;
  }

  @override
  set volume(double v) {
    _volume = v.isNaN ? 0 : v.clamp(0.0, 1.0);
    final p = _player;
    if (p != null) unawaited(p.setVolume(_volume).catchError((Object _) {}));
  }

  double get volume => _volume;

  @override
  void dispose() {
    _gen++;
    _loadGen++;
    _snippetTimer?.cancel();
    unawaited(_completeSub?.cancel());
    final p = _player;
    _player = null;
    if (p != null) unawaited(p.dispose().catchError((Object _) {}));
    unawaited(_unload());
  }
}
