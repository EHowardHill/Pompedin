import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

/// Vertical split: [top] fills, [bottom] has a draggable height.
class VerticalSplit extends StatefulWidget {
  const VerticalSplit({
    super.key,
    required this.top,
    required this.bottom,
    required this.initialBottom,
    this.minBottom = 120,
    this.maxBottom = 520,
    this.minTop = 160,
    this.onChanged,
  });

  final Widget top;
  final Widget bottom;
  final double initialBottom;
  final double minBottom;
  final double maxBottom;

  /// Height [top] keeps when the split is dragged up.
  final double minTop;
  final ValueChanged<double>? onChanged;

  @override
  State<VerticalSplit> createState() => _VerticalSplitState();
}

class _VerticalSplitState extends State<VerticalSplit> {
  late double _h = widget.initialBottom;

  @override
  Widget build(BuildContext context) {
    final dark = MacosTheme.brightnessOf(context) == Brightness.dark;
    return LayoutBuilder(
      builder: (context, c) {
        final maxH = (c.maxHeight - widget.minTop).clamp(widget.minBottom, widget.maxBottom);
        final h = _h.clamp(widget.minBottom, maxH);
        return Column(
          children: [
            Expanded(child: widget.top),
            MouseRegion(
              cursor: SystemMouseCursors.resizeRow,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onVerticalDragUpdate: (d) => setState(() => _h = (h - d.delta.dy)),
                onVerticalDragEnd: (_) => widget.onChanged?.call(_h.clamp(widget.minBottom, maxH)),
                child: Container(
                  height: 5,
                  alignment: Alignment.center,
                  child: Container(
                    height: 1,
                    color: dark ? const Color(0xFF000000) : const Color(0xFFD1D1D1),
                  ),
                ),
              ),
            ),
            SizedBox(height: h, child: widget.bottom),
          ],
        );
      },
    );
  }
}
