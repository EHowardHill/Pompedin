import '../editor/editor.dart';
import '../editor/tool.dart';
import 'brush_tool.dart';
import 'camera_tool.dart';
import 'lasso_tool.dart';
import 'line_width_tool.dart';
import 'paint_tools.dart';
import 'select_tool.dart';
import 'selection_actions.dart';
import 'transform_tool.dart';
import 'view_tools.dart';

export 'brush_tool.dart';
export 'camera_tool.dart';
export 'lasso_tool.dart';
export 'line_width_tool.dart';
export 'paint_tools.dart';
export 'select_tool.dart';
export 'selection_actions.dart';
export 'transform_tool.dart';
export 'view_tools.dart';

/// Builds one tool instance per [ToolId] (pass as `Editor(tools: buildTools)`).
Map<ToolId, CanvasTool> buildTools(Editor editor) {
  final map = <ToolId, CanvasTool>{
    for (final id in ToolId.values)
      id: switch (id) {
        ToolId.select => SelectTool(editor),
        ToolId.brush => BrushTool(editor),
        ToolId.lasso => LassoTool(editor),
        ToolId.eraser => EraserTool(editor),
        ToolId.fill => FillTool(editor),
        ToolId.hideEdge => HideEdgeTool(editor),
        ToolId.lineWidth => LineWidthTool(editor),
        ToolId.translate || ToolId.rotate || ToolId.scale => TransformTool(editor, id),
        ToolId.camera => CameraTool(editor),
        ToolId.zoom => ZoomTool(editor),
        ToolId.rotateView => RotateViewTool(editor),
        ToolId.pan => PanTool(editor),
      },
  };
  return map;
}

/// The select tool's edit commands (delete, clipboard, path ops, ribbon
/// style) for an editor built with [buildTools].
SelectionActions selectionActions(Editor editor) =>
    (editor.toolFor(ToolId.select) as SelectTool).actions;
