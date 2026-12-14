import 'package:flutter/cupertino.dart';
import 'package:macos_ui/macos_ui.dart';

import '../editor/editor.dart';
import '../editor/tool.dart';
import 'keymap.dart';

/// Icon for each tool (SF Symbols-style Cupertino icons).
IconData toolIcon(ToolId t) => switch (t) {
  ToolId.select => CupertinoIcons.cursor_rays,
  ToolId.brush => CupertinoIcons.paintbrush,
  ToolId.lasso => CupertinoIcons.lasso,
  ToolId.eraser => CupertinoIcons.bandage,
  ToolId.fill => CupertinoIcons.drop,
  ToolId.hideEdge => CupertinoIcons.eye_slash,
  ToolId.lineWidth => CupertinoIcons.signature,
  ToolId.translate => CupertinoIcons.move,
  ToolId.rotate => CupertinoIcons.arrow_clockwise,
  ToolId.scale => CupertinoIcons.arrow_up_left_arrow_down_right,
  ToolId.camera => CupertinoIcons.videocam,
  ToolId.zoom => CupertinoIcons.zoom_in,
  ToolId.rotateView => CupertinoIcons.rotate_right,
  ToolId.pan => CupertinoIcons.hand_raised,
};

/// Groups shown in the strip, separated by dividers.
const toolGroups = [
  [ToolId.select, ToolId.lasso],
  [ToolId.brush, ToolId.eraser, ToolId.fill, ToolId.lineWidth, ToolId.hideEdge],
  [ToolId.translate, ToolId.rotate, ToolId.scale],
  [ToolId.camera],
  [ToolId.zoom, ToolId.rotateView, ToolId.pan],
];

String toolActionId(ToolId t) => switch (t) {
  ToolId.select => 'tool-select',
  ToolId.brush => 'tool-brush',
  ToolId.lasso => 'tool-lasso',
  ToolId.eraser => 'tool-eraser',
  ToolId.fill => 'tool-fill',
  ToolId.hideEdge => 'tool-hide-edge',
  ToolId.lineWidth => 'tool-line-width',
  ToolId.translate => 'tool-translate',
  ToolId.rotate => 'tool-rotate',
  ToolId.scale => 'tool-scale',
  ToolId.camera => 'tool-camera',
  ToolId.zoom => 'tool-zoom',
  ToolId.rotateView => 'tool-rotate-view',
  ToolId.pan => 'tool-pan',
};

/// Floating vertical tool palette over the canvas.
class ToolStrip extends StatelessWidget {
  const ToolStrip({super.key, required this.editor, required this.keymap});

  final Editor editor;
  final Keymap keymap;

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return ListenableBuilder(
      listenable: Listenable.merge([editor, keymap]),
      builder: (context, _) => Container(
        width: 40,
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: dark ? const Color(0xF02A2A2C) : const Color(0xF5FBFBFB),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: dark ? const Color(0x22FFFFFF) : const Color(0x1A000000)),
          boxShadow: const [
            BoxShadow(color: Color(0x22000000), blurRadius: 10, offset: Offset(0, 2)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var g = 0; g < toolGroups.length; g++) ...[
              if (g > 0)
                Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 8),
                  color: dark ? const Color(0x22FFFFFF) : const Color(0x16000000),
                ),
              for (final t in toolGroups[g])
                _ToolButton(
                  tool: t,
                  selected: editor.tool == t,
                  shortcut: keymap.comboFor(toolActionId(t)),
                  onPressed: () => editor.setTool(t),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ToolButton extends StatefulWidget {
  const _ToolButton({
    required this.tool,
    required this.selected,
    required this.shortcut,
    required this.onPressed,
  });

  final ToolId tool;
  final bool selected;
  final String? shortcut;
  final VoidCallback onPressed;

  @override
  State<_ToolButton> createState() => _ToolButtonState();
}

class _ToolButtonState extends State<_ToolButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final accent = theme.primaryColor;
    final label = widget.shortcut == null
        ? widget.tool.label
        : '${widget.tool.label}  (${Keymap.pretty(widget.shortcut)})';
    final bg = widget.selected
        ? accent
        : _hover
        ? (dark ? const Color(0x22FFFFFF) : const Color(0x12000000))
        : const Color(0x00000000);
    final fg = widget.selected
        ? const Color(0xFFFFFFFF)
        : (dark ? const Color(0xFFDDDDDD) : const Color(0xFF3A3A3C));
    return MacosTooltip(
      message: label,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Semantics(
          button: true,
          selected: widget.selected,
          label: widget.tool.label,
          child: GestureDetector(
            onTap: widget.onPressed,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              width: 30,
              height: 28,
              margin: const EdgeInsets.symmetric(vertical: 1),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
              child: Icon(toolIcon(widget.tool), size: 16, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}
