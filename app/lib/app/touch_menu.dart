/// The menu bar for touch platforms: the same [PlatformMenuItem] tree that
/// drives the macOS menu bar, shown as a drill-down popover from a toolbar
/// button, plus hardware-keyboard shortcuts for every item that has one.
library;

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:macos_ui/macos_ui.dart';

/// Keyboard bindings for every menu item with a shortcut.
Map<ShortcutActivator, VoidCallback> menuShortcuts(List<PlatformMenuItem> menus) {
  final out = <ShortcutActivator, VoidCallback>{};
  void walk(PlatformMenuItem m) {
    if (m is PlatformMenu) {
      m.menus.forEach(walk);
    } else if (m is PlatformMenuItemGroup) {
      m.members.forEach(walk);
    } else if (m is! PlatformProvidedMenuItem) {
      final s = m.shortcut, f = m.onSelected;
      if (s is ShortcutActivator && f != null) out[s as ShortcutActivator] = f;
    }
  }

  menus.forEach(walk);
  return out;
}

/// "⇧⌘S"-style label for a menu shortcut, or null.
String? shortcutLabel(MenuSerializableShortcut? s) {
  if (s is! SingleActivator) return null;
  final key = switch (s.trigger) {
    LogicalKeyboardKey.arrowLeft => '←',
    LogicalKeyboardKey.arrowRight => '→',
    LogicalKeyboardKey.arrowUp => '↑',
    LogicalKeyboardKey.arrowDown => '↓',
    LogicalKeyboardKey.space => 'Space',
    LogicalKeyboardKey.home => 'Home',
    LogicalKeyboardKey.end => 'End',
    LogicalKeyboardKey.comma => ',',
    LogicalKeyboardKey.slash => '/',
    final k => k.keyLabel.toUpperCase(),
  };
  return '${s.control ? '⌃' : ''}${s.alt ? '⌥' : ''}${s.shift ? '⇧' : ''}${s.meta ? '⌘' : ''}$key';
}

/// Toolbar button that opens the menu popover.
class TouchMenuButton extends StatelessWidget {
  const TouchMenuButton({super.key, required this.menus});

  /// Built fresh on every open so recent files and enabled states are
  /// current.
  final List<PlatformMenuItem> Function() menus;

  @override
  Widget build(BuildContext context) {
    return MacosIconButton(
      key: const Key('touchMenu.button'),
      semanticLabel: 'Menu',
      icon: const MacosIcon(CupertinoIcons.line_horizontal_3, size: 20),
      boxConstraints: const BoxConstraints(minWidth: 36, minHeight: 32),
      onPressed: () => showTouchMenu(context, menus()),
    );
  }
}

/// Shows [menus] as a popover under the top-left toolbar.
Future<void> showTouchMenu(BuildContext context, List<PlatformMenuItem> menus) async {
  final action = await Navigator.of(context).push<VoidCallback>(
    PageRouteBuilder<VoidCallback>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: const Color(0x14000000),
      barrierLabel: 'Close menu',
      transitionDuration: const Duration(milliseconds: 140),
      reverseTransitionDuration: const Duration(milliseconds: 100),
      pageBuilder: (context, _, _) => _MenuPopover(root: menus),
      transitionsBuilder: (context, anim, _, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          alignment: Alignment.topLeft,
          scale: Tween(begin: 0.96, end: 1.0).animate(anim),
          child: child,
        ),
      ),
    ),
  );
  // Run after the popover is gone so dialogs open on a clean stack.
  if (action != null) scheduleMicrotask(action);
}

class _Level {
  _Level(this.title, this.items);
  final String title;
  final List<PlatformMenuItem> items;
}

class _MenuPopover extends StatefulWidget {
  const _MenuPopover({required this.root});

  final List<PlatformMenuItem> root;

  @override
  State<_MenuPopover> createState() => _MenuPopoverState();
}

class _MenuPopoverState extends State<_MenuPopover> {
  late final _stack = [_Level('Menu', widget.root)];

  @override
  Widget build(BuildContext context) {
    final dark = MacosTheme.brightnessOf(context) == Brightness.dark;
    final level = _stack.last;
    final mq = MediaQuery.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
        Positioned(
          left: 8,
          top: mq.padding.top + 46,
          width: 300,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: mq.size.height - mq.padding.top - 70),
            child: Container(
              key: const Key('touchMenu.popover'),
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF2C2C2E) : const Color(0xFFFFFFFF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: dark ? const Color(0x33FFFFFF) : const Color(0x1A000000)),
                boxShadow: const [
                  BoxShadow(color: Color(0x33000000), blurRadius: 30, offset: Offset(0, 10)),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_stack.length > 1) _header(level.title, dark),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _rows(level.items, dark),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(String title, bool dark) => GestureDetector(
    key: const Key('touchMenu.back'),
    behavior: HitTestBehavior.opaque,
    onTap: () => setState(_stack.removeLast),
    child: Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: dark ? const Color(0x22FFFFFF) : const Color(0x14000000)),
        ),
      ),
      child: Row(
        children: [
          const MacosIcon(
            CupertinoIcons.chevron_left,
            size: 16,
            color: MacosColors.systemBlueColor,
          ),
          const SizedBox(width: 4),
          Text(
            _stack[_stack.length - 2].title,
            style: const TextStyle(fontSize: 14, color: MacosColors.systemBlueColor),
          ),
          const Spacer(),
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const Spacer(),
          const SizedBox(width: 60),
        ],
      ),
    ),
  );

  List<Widget> _rows(List<PlatformMenuItem> items, bool dark) {
    final groups = <List<PlatformMenuItem>>[[]];
    for (final m in items) {
      if (m is PlatformMenuItemGroup) {
        final members = m.members.where((e) => e is! PlatformProvidedMenuItem).toList();
        if (members.isEmpty) continue;
        if (groups.last.isNotEmpty) groups.add([]);
        groups.last.addAll(members);
        groups.add([]);
      } else if (m is! PlatformProvidedMenuItem) {
        groups.last.add(m);
      }
    }
    groups.removeWhere((g) => g.isEmpty);
    final rows = <Widget>[];
    for (var g = 0; g < groups.length; g++) {
      if (g > 0) {
        rows.add(
          Container(
            height: 1,
            margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 14),
            color: dark ? const Color(0x22FFFFFF) : const Color(0x14000000),
          ),
        );
      }
      for (final m in groups[g]) {
        rows.add(_row(m, dark));
      }
    }
    return rows;
  }

  /// Whether [items] has anything to show here (system-provided items
  /// like Minimize have no touch equivalent).
  static bool _usable(List<PlatformMenuItem> items) => items.any(
    (m) => switch (m) {
      PlatformProvidedMenuItem() => false,
      PlatformMenuItemGroup() => _usable(m.members),
      _ => true,
    },
  );

  Widget _row(PlatformMenuItem m, bool dark) {
    final sub = m is PlatformMenu;
    final enabled = sub ? _usable(m.menus) : m.onSelected != null;
    final hint = sub ? null : shortcutLabel(m.shortcut);
    final fg = enabled
        ? (dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000))
        : (dark ? const Color(0x55FFFFFF) : const Color(0x44000000));
    return _PressableRow(
      key: Key('touchMenu.item.${m.label}'),
      enabled: enabled,
      dark: dark,
      onTap: () {
        if (sub) {
          setState(() => _stack.add(_Level(m.label, m.menus)));
        } else {
          Navigator.of(context).pop(m.onSelected);
        }
      },
      child: Row(
        children: [
          Expanded(
            child: Text(
              m.label,
              style: TextStyle(fontSize: 15, color: fg),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (hint != null)
            Text(
              hint,
              style: TextStyle(
                fontSize: 13,
                color: dark ? const Color(0x88FFFFFF) : const Color(0x77000000),
              ),
            ),
          if (sub)
            MacosIcon(
              CupertinoIcons.chevron_right,
              size: 14,
              color: dark ? const Color(0x88FFFFFF) : const Color(0x66000000),
            ),
        ],
      ),
    );
  }
}

class _PressableRow extends StatefulWidget {
  const _PressableRow({
    super.key,
    required this.child,
    required this.onTap,
    required this.enabled,
    required this.dark,
  });

  final Widget child;
  final VoidCallback onTap;
  final bool enabled;
  final bool dark;

  @override
  State<_PressableRow> createState() => _PressableRowState();
}

class _PressableRowState extends State<_PressableRow> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.enabled ? widget.onTap : null,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        color: _down
            ? (widget.dark ? const Color(0x22FFFFFF) : const Color(0x14000000))
            : const Color(0x00000000),
        child: widget.child,
      ),
    );
  }
}
