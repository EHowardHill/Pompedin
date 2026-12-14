import '../core/document/document.dart';
import '../core/geometry/vec.dart';
import '../core/model/drawing.dart';
import '../core/ops/boolean_ops.dart';
import '../core/ops/path_ops.dart' hide bringToFront, sendToBack;
import '../core/ops/path_ops.dart' as ops show bringToFront, sendToBack;
import '../core/ops/selection_style.dart';
import '../core/ops/shape_ops.dart';
import '../editor/editor.dart';
import '../editor/tool.dart';
import 'tool_base.dart';

/// Edit commands on the canvas selection for the app shell (menus,
/// ribbon, keyboard). Every mutating command records one undo step and
/// writes through keyframe semantics; messages are shown via
/// [Document.notice].
class SelectionActions {
  SelectionActions(this.editor);

  final Editor editor;
  Document get doc => editor.doc;

  /// Whether the canvas has a shape selection the ribbon should edit
  /// (original `hasSelection`: selection AND a select-family tool).
  bool get hasSelection => doc.selection.isNotEmpty && editor.tool.isSelectFamily;

  bool get _anySelection =>
      doc.selection.isNotEmpty || (editor.vertexMode && editor.selectedVertices.isNotEmpty);

  Set<SegRef> get _segs => {for (final v in editor.selectedVertices) toSeg(v)};

  /// Applies [r] as one undo step; returns false if nothing changed.
  bool _apply(EditResult r, {bool keepVertices = false}) {
    if (r.message != null && r.message!.isNotEmpty) doc.notice(r.message!);
    final cur = doc.activeDrawing;
    if (identical(r.drawing, cur)) return false;
    if (doc.editableLayer() == null) return false;
    doc.checkpoint();
    doc.selection = r.selection;
    if (!keepVertices) {
      editor.vertexMode = false;
      editor.selectedVertices = {};
    }
    doc.writeActiveDrawing(r.drawing);
    doc.touch();
    return true;
  }

  bool _applyDrawing(Drawing next) =>
      _apply(EditResult(next, doc.selection), keepVertices: editor.vertexMode);

  // ───────────────────────────── delete / select ─────────────────────────────

  /// Delete/Backspace. Vertex mode removes the selected points (shapes left
  /// empty are removed); object mode removes the selected shapes. Returns
  /// false when there is no canvas selection (the shell may then delete
  /// timeline keys instead).
  bool deleteSelection() {
    if (!_anySelection) return false;
    if (doc.editableLayer() == null) return true;
    final d = doc.activeDrawing;
    if (editor.vertexMode && editor.selectedVertices.isNotEmpty) {
      final r = deleteVertices(d, doc.selection, _segs);
      _apply(EditResult(r.drawing, const {}, message: r.message));
    } else {
      final r = removeShapes(d, doc.selection, doc.selection);
      _apply(EditResult(r.drawing, const {}));
    }
    editor.clearSelection();
    return true;
  }

  /// Cmd+A: selects every shape on the active layer's current drawing and
  /// switches to the select tool.
  void selectAllShapes() {
    final all = selectAll(doc.activeDrawing);
    if (all.isEmpty) {
      doc.notice('Nothing on this frame');
      return;
    }
    if (!editor.tool.isSelectFamily) editor.setTool(ToolId.select);
    editor.vertexMode = false;
    editor.selectedVertices = {};
    doc.selection = all;
    doc.notice('${all.length} item${all.length == 1 ? '' : 's'} selected');
    doc.touch();
  }

  /// Escape: leaves vertex mode (keeping the shape selection), else
  /// clears the selection.
  void escape() {
    if (editor.vertexMode) {
      editor.vertexMode = false;
      editor.selectedVertices = {};
      doc.touch();
    } else {
      editor.clearSelection();
    }
  }

  // ───────────────────────────── clipboard ─────────────────────────────

  /// Cmd+C. Returns false when nothing is selected (shell may copy keys).
  bool copy() {
    final clip = copySelection(doc.activeDrawing, doc.selection);
    if (clip.isEmpty) return false;
    doc.shapeClipboard = clip;
    doc.notice('${clip.length} item${clip.length == 1 ? '' : 's'} copied');
    return true;
  }

  bool cut() {
    final clip = copySelection(doc.activeDrawing, doc.selection);
    if (clip.isEmpty) return false;
    if (doc.editableLayer() == null) return true;
    final (r, shapes) = cutSelection(doc.activeDrawing, doc.selection);
    doc.shapeClipboard = shapes;
    _apply(r);
    doc.notice('${shapes.length} item${shapes.length == 1 ? '' : 's'} cut');
    return true;
  }

  /// Cmd+V on the canvas: only with shapes on the clipboard and a
  /// select-family tool (else the shell pastes keys). Returns whether it
  /// handled the paste.
  bool paste() {
    if (doc.shapeClipboard.isEmpty || !editor.tool.isSelectFamily) return false;
    if (doc.editableLayer() == null) return true;
    _apply(pasteShapes(doc.activeDrawing, doc.shapeClipboard));
    return true;
  }

  // ───────────────────────────── path utilities ─────────────────────────────

  bool simplify() => _apply(
    simplifySelection(doc.activeDrawing, doc.selection, doc.project.brush.smoothTolerance * 2),
  );
  bool smooth() => _apply(smoothSelection(doc.activeDrawing, doc.selection));
  bool close() => _apply(closeSelection(doc.activeDrawing, doc.selection));
  bool reverse() => _apply(reverseSelection(doc.activeDrawing, doc.selection));
  bool boolean(BoolOp op) => _apply(booleanSelection(doc.activeDrawing, doc.selection, op));

  bool flip({required bool horizontal}) =>
      _applyDrawing(flipSelection(doc.activeDrawing, doc.selection, horizontal: horizontal));

  bool align(AlignMode mode) {
    if (validSelection(doc.activeDrawing, doc.selection).length < 2) {
      doc.notice('Select at least 2 items');
      return false;
    }
    return _applyDrawing(alignSelection(doc.activeDrawing, doc.selection, mode));
  }

  bool distribute({required bool horizontal}) {
    if (validSelection(doc.activeDrawing, doc.selection).length < 3) {
      doc.notice('Select at least 3 items');
      return false;
    }
    return _applyDrawing(
      distributeSelection(doc.activeDrawing, doc.selection, horizontal: horizontal),
    );
  }

  bool bringToFront() => _apply(ops.bringToFront(doc.activeDrawing, doc.selection));
  bool sendToBack() => _apply(ops.sendToBack(doc.activeDrawing, doc.selection));

  /// Moves the selection by a layer-local [delta].
  bool translate(Vec delta) =>
      _applyDrawing(translateSelection(doc.activeDrawing, doc.selection, delta));
  bool rotate(double degrees) =>
      _applyDrawing(rotateSelection(doc.activeDrawing, doc.selection, degrees));
  bool scale(double sx, double sy) =>
      _applyDrawing(scaleSelection(doc.activeDrawing, doc.selection, sx, sy));

  // ───────────────────────────── ribbon style ─────────────────────────────

  /// Current ribbon state for the selection, or null (ribbon shows the
  /// brush defaults).
  SelectionStyle? readStyle() {
    if (!hasSelection) return null;
    final b = doc.project.brush;
    return readSelectionStyle(
      doc.activeDrawing,
      doc.selection,
      defaultWidth: b.size,
      defaultStroke: b.strokeColor,
      defaultFill: b.fillColor,
      defaultStrokeOn: b.autoStroke,
      defaultFillOn: b.autoFill,
    );
  }

  Object? _styleProject;

  /// Applies a ribbon change to the selection. Returns false when there is
  /// no selection (the shell should then write the brush settings).
  ///
  /// With [merge] (e.g. continuous slider drags) consecutive style edits
  /// with no other change in between share one undo step.
  bool applyStyle(StyleChange change, {bool merge = false}) {
    if (!hasSelection) return false;
    final cur = doc.activeDrawing;
    final next = applySelectionStyle(cur, doc.selection, change);
    if (identical(next, cur)) return true;
    if (doc.editableLayer() == null) return true;
    if (!(merge && identical(_styleProject, doc.project))) doc.checkpoint();
    doc.writeActiveDrawing(next);
    _styleProject = doc.project;
    return true;
  }
}
