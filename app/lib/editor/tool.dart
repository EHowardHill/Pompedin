import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../core/geometry/vec.dart';
import 'editor.dart';

/// Tool identifiers (stable strings used by the keymap and preferences).
enum ToolId {
  select('select', 'Select / Edit', 'g'),
  brush('brush', 'Brush', 'f'),
  lasso('lasso', 'Lasso', ''),
  eraser('eraser', 'Eraser', 'e'),
  fill('fill', 'Fill', 'p'),
  hideEdge('hide-edge', 'Hide Edge', 'h'),
  lineWidth('line-width', 'Line Width', 'w'),
  translate('translate', 'Translate Layer', 'm'),
  rotate('rotate', 'Rotate Layer', ''),
  scale('scale', 'Scale Layer', ''),
  camera('camera', 'Camera', '4'),
  zoom('zoom', 'Zoom', ''),
  rotateView('rotate-view', 'Rotate View', '8'),
  pan('pan', 'Pan', '');

  const ToolId(this.id, this.label, this.defaultKey);
  final String id;
  final String label;
  final String defaultKey;

  /// Tools that keep the canvas selection alive.
  bool get isSelectFamily =>
      this == select || this == lasso || this == translate || this == rotate || this == scale;
}

/// One pointer sample delivered to tools, already mapped to stage space.
class ToolPointer {
  const ToolPointer({
    required this.stage,
    required this.screen,
    this.pressure = 1,
    this.isPen = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
    this.clickCount = 1,
  });

  /// Document (stage) coordinates.
  final Vec stage;

  /// Widget-local pixels.
  final Offset screen;

  /// 0..1; mouse/touch report 1.
  final double pressure;
  final bool isPen;
  final bool shift;
  final bool alt;

  /// Cmd on macOS, Ctrl elsewhere.
  final bool meta;

  /// 2 for a double click.
  final int clickCount;
}

/// Base class for canvas tools. Tools mutate the document through
/// [Editor.doc] and draw transient UI (previews, gizmos) in [paintOverlay],
/// which is called in SCREEN space with [Editor.view] available for mapping.
abstract class CanvasTool {
  CanvasTool(this.editor);

  final Editor editor;

  ToolId get id;

  /// Mouse cursor shown over the canvas.
  MouseCursor get cursor => SystemMouseCursors.basic;

  void onDown(ToolPointer p) {}
  void onDrag(ToolPointer p) {}
  void onUp(ToolPointer p) {}
  void onHover(ToolPointer p) {}

  /// The pointer left the canvas (hide hover previews).
  void onExit() {}

  /// Called when the tool is deactivated or the gesture is cancelled.
  void cancel() {}

  /// Keyboard handling while the canvas has focus. Return true if handled.
  bool onKey(KeyEvent event) => false;

  /// Draws previews/gizmos in screen space.
  void paintOverlay(Canvas canvas, Size size) {}

  /// Whether a stroke preview is in progress (renderer may skip caches).
  bool get busy => false;
}
