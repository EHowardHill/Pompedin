import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

/// One entry of a [showNativeContextMenu] menu.
class MenuEntry {
  const MenuEntry(this.label, this.onSelected, {this.enabled = true, this.color})
    : isDivider = false;

  const MenuEntry.divider()
    : label = '',
      onSelected = null,
      enabled = false,
      color = null,
      isDivider = true;

  final String label;
  final VoidCallback? onSelected;
  final bool enabled;

  /// Optional text colour (e.g. green for "Toggle Tween", red for destructive).
  final Color? color;
  final bool isDivider;
}

OverlayEntry? _openMenu;

/// Closes the currently open context menu, if any.
void hideNativeContextMenu() {
  _openMenu?.remove();
  _openMenu = null;
}

/// Shows a lightweight macOS-styled context menu at [globalPosition],
/// clamped inside the overlay with 4 px padding. Any click outside closes it.
void showNativeContextMenu(BuildContext context, Offset globalPosition, List<MenuEntry> items) {
  hideNativeContextMenu();
  if (items.where((e) => !e.isDivider).isEmpty) return;
  final overlay = Overlay.of(context, rootOverlay: true);
  final theme = MacosTheme.of(context);
  final box = overlay.context.findRenderObject() as RenderBox?;
  final local = box?.globalToLocal(globalPosition) ?? globalPosition;
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => MacosTheme(
      data: theme,
      child: Stack(
        children: [
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (_) => hideNativeContextMenu(),
            ),
          ),
          CustomSingleChildLayout(
            delegate: _MenuLayout(local),
            child: _MenuBody(
              items: items,
              onPick: (e) {
                hideNativeContextMenu();
                e.onSelected?.call();
              },
            ),
          ),
        ],
      ),
    ),
  );
  _openMenu = entry;
  overlay.insert(entry);
}

class _MenuLayout extends SingleChildLayoutDelegate {
  _MenuLayout(this.at);
  final Offset at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    const pad = 4.0;
    final x = at.dx.clamp(pad, (size.width - child.width - pad).clamp(pad, double.infinity));
    final y = at.dy.clamp(pad, (size.height - child.height - pad).clamp(pad, double.infinity));
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_MenuLayout old) => old.at != at;
}

class _MenuBody extends StatelessWidget {
  const _MenuBody({required this.items, required this.onPick});
  final List<MenuEntry> items;
  final ValueChanged<MenuEntry> onPick;

  @override
  Widget build(BuildContext context) {
    final dark = MacosTheme.brightnessOf(context) == Brightness.dark;
    return IntrinsicWidth(
      child: Container(
        constraints: const BoxConstraints(minWidth: 160),
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 5),
        decoration: BoxDecoration(
          color: dark ? const Color(0xF0323234) : const Color(0xF5F4F4F4),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: dark ? const Color(0x33FFFFFF) : const Color(0x26000000),
            width: 0.5,
          ),
          boxShadow: const [
            BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 6)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final e in items)
              if (e.isDivider)
                Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 6),
                  color: dark ? const Color(0x26FFFFFF) : const Color(0x1F000000),
                )
              else
                _MenuItem(entry: e, onPick: onPick),
          ],
        ),
      ),
    );
  }
}

class _MenuItem extends StatefulWidget {
  const _MenuItem({required this.entry, required this.onPick});
  final MenuEntry entry;
  final ValueChanged<MenuEntry> onPick;

  @override
  State<_MenuItem> createState() => _MenuItemState();
}

class _MenuItemState extends State<_MenuItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final e = widget.entry;
    final base = dark ? const Color(0xFFEDEDED) : const Color(0xFF1D1D1F);
    final color = !e.enabled
        ? base.withValues(alpha: 0.35)
        : _hover
        ? const Color(0xFFFFFFFF)
        : (e.color ?? base);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: e.enabled ? () => widget.onPick(e) : null,
        child: Container(
          height: 22,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: _hover && e.enabled ? theme.primaryColor : null,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            e.label,
            style: TextStyle(fontSize: 13, color: color, decoration: TextDecoration.none),
          ),
        ),
      ),
    );
  }
}
