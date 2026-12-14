import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../core/document/document.dart';
import '../core/geometry/vec.dart';
import '../core/model/project.dart';
import '../core/util/color.dart';
import '../render/shape_painter.dart' show ShapePainter;
import 'tool.dart';
import 'view_transform.dart';

/// A vertex reference inside the active drawing: shape → subpath → segment.
@immutable
class VertexRef {
  const VertexRef(this.shape, this.subpath, this.segment);
  final int shape;
  final int subpath;
  final int segment;

  @override
  bool operator ==(Object other) =>
      other is VertexRef &&
      other.shape == shape &&
      other.subpath == subpath &&
      other.segment == segment;
  @override
  int get hashCode => Object.hash(shape, subpath, segment);
}

/// Soundtrack playback abstraction (implemented in `services/audio`).
abstract class AudioEngine {
  bool get loaded;
  double get duration;

  /// Per-frame peak amplitudes (0..1) for the waveform at [fps].
  List<double> peaks(int fps);
  Future<void> load(Asset? audio);
  Future<void> play(double fromSeconds);
  Future<void> playSnippet(double fromSeconds, double seconds);
  Future<void> stop();

  /// Current playback position, or null when not playing.
  double? get position;
  set volume(double v);
  void dispose();
}

/// Workspace preferences that affect rendering/tools (persisted by the app).
class WorkspacePrefs {
  const WorkspacePrefs({
    this.canvasBackground = Rgba.white,
    this.transparentBackground = false,
    this.legacyTablet = false,
  });

  final Rgba canvasBackground;
  final bool transparentBackground;

  /// "Smoothed (legacy tablets)": larger min point distance + C2 smoothing.
  final bool legacyTablet;

  WorkspacePrefs copyWith({
    Rgba? canvasBackground,
    bool? transparentBackground,
    bool? legacyTablet,
  }) => WorkspacePrefs(
    canvasBackground: canvasBackground ?? this.canvasBackground,
    transparentBackground: transparentBackground ?? this.transparentBackground,
    legacyTablet: legacyTablet ?? this.legacyTablet,
  );
}

typedef ToolFactory = Map<ToolId, CanvasTool> Function(Editor editor);

/// UI-session state around a [Document]: tool, viewport, playback,
/// vertex selection and workspace preferences.
class Editor extends ChangeNotifier {
  Editor({Document? doc, ToolFactory? tools, this.audio}) : doc = doc ?? Document() {
    _tools = tools?.call(this) ?? const {};
    this.doc.addListener(_onDoc);
  }

  final Document doc;
  final AudioEngine? audio;
  late Map<ToolId, CanvasTool> _tools;

  ToolId _tool = ToolId.select;
  bool _disposed = false;
  ViewTransform _view = const ViewTransform();
  bool _playing = false;
  WorkspacePrefs _prefs = const WorkspacePrefs();

  /// Paints shapes for tool previews (live texture strokes); set by the
  /// app, null in bare editors.
  ShapePainter? shapePainter;

  /// Vertex (point) editing mode for the select tool.
  bool vertexMode = false;
  Set<VertexRef> selectedVertices = {};

  /// Pending eyedropper: the next canvas click samples a colour into it.
  void Function(Rgba color)? eyedropper;

  /// Last pointer position over the canvas, in stage coordinates.
  Vec? hoverStage;

  void startEyedropper(void Function(Rgba color) onPick) {
    eyedropper = onPick;
    notifyListeners();
  }

  void cancelEyedropper() {
    if (eyedropper == null) return;
    eyedropper = null;
    notifyListeners();
  }

  /// Bumped whenever the canvas must repaint without a document change
  /// (tool previews, hover gizmos).
  final ValueNotifier<int> overlayTick = ValueNotifier(0);

  ToolId get tool => _tool;
  CanvasTool? get activeTool => _tools[_tool];
  CanvasTool? toolFor(ToolId id) => _tools[id];
  ViewTransform get view => _view;
  bool get playing => _playing;
  WorkspacePrefs get prefs => _prefs;
  Project get project => doc.project;

  void _onDoc() => notifyListeners();

  /// Called when the soundtrack finishes loading in the background, so
  /// the timeline picks up its waveform and duration.
  void audioLoaded() => notifyListeners();

  ToolId? _previousTool;

  /// The tool before the current one (Moho's Shift+Z).
  ToolId? get previousTool => _previousTool;

  /// Counts canvas presses, so a held tool key can tell whether it was
  /// used (spring-loaded tools).
  int canvasPresses = 0;

  void swapToPreviousTool() {
    final p = _previousTool;
    if (p != null) setTool(p);
  }

  void setTool(ToolId t) {
    if (t == _tool) return;
    activeTool?.cancel();
    _previousTool = _tool;
    _tool = t;
    if (!t.isSelectFamily) {
      doc.selection = {};
      vertexMode = false;
      selectedVertices = {};
    }
    notifyListeners();
  }

  set view(ViewTransform v) {
    _view = v;
    notifyListeners();
  }

  /// Called by the canvas as it lays out. The first size fits the canvas;
  /// later sizes (window resize, iPad rotation) keep a fitted view fitted
  /// and leave a zoomed or panned view alone.
  void setViewport(Size size) {
    if (size == _view.viewport) return;
    final first = _view.viewport == const ViewTransform().viewport;
    final fitted = _view.fit(project.width, project.height);
    final wasFit =
        (_view.zoom - fitted.zoom).abs() < 1e-9 &&
        _view.center == fitted.center &&
        _view.rotation == 0;
    _view = _view.copyWith(viewport: size);
    if (first || wasFit) {
      _view = _view.fit(project.width, project.height);
      // Mid-layout: tell listeners (the zoom badge) after this frame.
      if (!first) {
        scheduleMicrotask(() {
          if (!_disposed) notifyListeners();
        });
      }
    }
  }

  void fitToScreen() => view = _view.fit(project.width, project.height);
  void resetView() => view = _view.reset(project.width, project.height);

  set prefs(WorkspacePrefs p) {
    _prefs = p;
    notifyListeners();
  }

  void repaintOverlay() => overlayTick.value++;

  void clearSelection() {
    doc.selection = {};
    vertexMode = false;
    selectedVertices = {};
    doc.touch();
  }

  // ───────────────────────────── playback ─────────────────────────────

  Duration? _playStart;
  int _playStartFrame = 0;
  int _playLength = 0;

  void togglePlay() => _playing ? stop() : play();

  void play() {
    if (_playing) return;
    activeTool?.cancel();
    _playing = true;
    _playStartFrame = doc.frame;
    _playLength = project.length;
    _playStart = null;
    if (audio?.loaded ?? false) audio!.play(doc.frame / project.fps);
    notifyListeners();
  }

  void stop() {
    if (!_playing) return;
    _playing = false;
    audio?.stop();
    notifyListeners();
  }

  /// Advances playback; called by the canvas ticker with elapsed time.
  /// The audio clock is master while audio is playing.
  void tick(Duration elapsed) {
    if (!_playing) return;
    _playStart ??= elapsed;
    final fps = project.fps;
    if (_playLength != project.length) {
      _playLength = project.length;
    }
    int expected;
    final pos = audio?.position;
    if (pos != null) {
      expected = (pos * fps).floor();
    } else {
      final secs = (elapsed - _playStart!).inMicroseconds / 1e6;
      expected = _playStartFrame + (secs * fps).floor();
    }
    if (expected >= _playLength) {
      expected = 0;
      _playStartFrame = 0;
      _playStart = elapsed;
      if (audio?.loaded ?? false) audio!.play(0);
    }
    if (expected != doc.frame) doc.setPlaybackFrame(expected);
  }

  /// Scrub audio feedback when stepping frames while stopped.
  void scrubAudio() {
    final a = audio;
    if (a == null || !a.loaded || _playing) return;
    final fps = project.fps;
    final at = doc.frame / fps;
    if (at >= a.duration) return;
    a.playSnippet(at, 1.5 / fps);
  }

  @override
  void dispose() {
    _disposed = true;
    doc.removeListener(_onDoc);
    for (final t in _tools.values) {
      t.cancel();
    }
    overlayTick.dispose();
    super.dispose();
  }
}
