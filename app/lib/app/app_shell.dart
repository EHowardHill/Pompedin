import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:macos_ui/macos_ui.dart';

import '../editor/tool.dart';
import '../ui/canvas/canvas_view.dart';
import '../ui/inspector/inspector.dart';
import '../ui/layers/layers_panel.dart';
import '../ui/timeline/timeline.dart';
import 'app_commands.dart';
import 'app_controller.dart';
import 'app_menus.dart';
import 'split.dart';
import 'toast.dart';
import 'touch.dart';
import 'touch_menu.dart';
import 'tool_strip.dart';

/// The main window: layers sidebar, canvas + tool strip, timeline, and the
/// inspector on the right, under a native unified toolbar and menu bar.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.controller, required this.commands});

  final AppController controller;
  final AppCommands commands;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _focus = FocusNode(debugLabel: 'shell');

  AppController get app => widget.controller;
  AppCommands get cmd => widget.commands;

  @override
  void initState() {
    super.initState();
    cmd.revealInspector = _revealInspector;
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    if (cmd.revealInspector == _revealInspector) cmd.revealInspector = null;
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) {
      return cmd.handleKeyUp(e) ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (AppCommands.textEditingFocused()) return KeyEventResult.ignored;
    return cmd.handleKey(e) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  /// Inside the window, so toolbar buttons (built from the shell's
  /// context, above the window) can reach its sidebars.
  final _content = GlobalKey();

  MacosWindowScope? get _window {
    final c = _content.currentContext;
    return c == null ? null : MacosWindowScope.maybeOf(c);
  }

  /// iPad portrait: room for one sidebar, so opening one closes the other.
  bool get _oneSidebar =>
      isTouchPlatform && MediaQuery.sizeOf(context).width < _SidebarFollower.narrowBelow;

  void _toggleLayers() {
    final w = _window;
    if (w == null) return;
    if (!w.isSidebarShown && _oneSidebar && w.isEndSidebarShown) w.toggleEndSidebar();
    w.toggleSidebar();
  }

  void _toggleInspector() {
    final w = _window;
    if (w == null) return;
    if (!w.isEndSidebarShown && _oneSidebar && w.isSidebarShown) w.toggleSidebar();
    w.toggleEndSidebar();
  }

  void _revealInspector() {
    if (_window?.isEndSidebarShown == false) _toggleInspector();
  }

  @override
  Widget build(BuildContext context) {
    final editor = app.editor;
    final panels = app.prefs.panels;
    final dark = MacosTheme.brightnessOf(context) == Brightness.dark;
    // iPad has no window vibrancy: paint the panels in system colours.
    final touch = isTouchPlatform;
    final panel = touch
        ? BoxDecoration(color: dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7))
        : null;
    return AppMenus(
      commands: cmd,
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: MacosWindow(
          sidebar: Sidebar(
            decoration: panel,
            shownByDefault: !touch || MediaQuery.sizeOf(context).width > 1000,
            minWidth: 210,
            startWidth: 230,
            maxWidth: 360,
            builder: (context, scroll) => LayersPanel(
              editor: editor,
              onImportImage: app.importImage,
              backgroundColor: const Color(0x00000000),
            ),
          ),
          endSidebar: Sidebar(
            decoration: panel,
            minWidth: 250,
            startWidth: panels.right,
            maxWidth: 420,
            shownByDefault: true,
            builder: (context, scroll) => Inspector(
              key: cmd.inspectorKey,
              editor: editor,
              brushes: app.brushes,
              callbacks: cmd.inspectorCallbacks(context),
            ),
          ),
          child: MacosScaffold(
            toolBar: _toolbar(context),
            children: [
              ContentArea(
                builder: (context, _) => _SidebarFollower(
                  key: _content,
                  enabled: touch,
                  child: VerticalSplit(
                    initialBottom: panels.bottom,
                    onChanged: (h) => app.prefs.setPanels(panels.right, h),
                    top: Container(
                      color: dark ? const Color(0xFF1E1E1E) : const Color(0xFFE8E8EA),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: CanvasView(
                              editor: editor,
                              renderer: app.renderer,
                              dark: dark,
                              onUndo: cmd.undo,
                              onRedo: cmd.redo,
                            ),
                          ),
                          Positioned(
                            left: 10,
                            top: 10,
                            child: ToolStrip(editor: editor, keymap: app.keymap),
                          ),
                          Positioned(right: 10, bottom: 10, child: _ZoomBadge(controller: app)),
                          Positioned.fill(child: ToastOverlay(controller: app.toasts)),
                        ],
                      ),
                    ),
                    bottom: TimelinePanel(editor: editor),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  ToolBar _toolbar(BuildContext context) {
    final editor = app.editor;
    final touch = isTouchPlatform;
    final dark = MacosTheme.brightnessOf(context) == Brightness.dark;
    final title = ListenableBuilder(
      listenable: app,
      builder: (context, _) => Text(
        // iPad saves on its own (in place or for recovery): no "Edited".
        app.doc.dirty && !touch ? '${app.title} — Edited' : app.title,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
      ),
    );
    return ToolBar(
      decoration: touch
          ? BoxDecoration(color: dark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF))
          : null,
      leading: touch
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TouchMenuButton(
                  menus: () => AppMenus(commands: cmd, child: const SizedBox()).menus(),
                ),
                MacosIconButton(
                  key: const Key('toolbar.layers'),
                  semanticLabel: 'Show/Hide Layers',
                  icon: const MacosIcon(CupertinoIcons.sidebar_left, size: 20),
                  boxConstraints: const BoxConstraints(minWidth: 36, minHeight: 32),
                  onPressed: _toggleLayers,
                ),
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: DefaultTextStyle(
                    style: MacosTheme.of(context).typography.title3
                        .copyWith(fontSize: 15, fontWeight: MacosFontWeight.w590),
                    child: title,
                  ),
                ),
              ],
            )
          : null,
      // On iPad the title sits in the leading row: macos_ui's overflow
      // handler counts the title width twice, pushing actions into » early.
      title: touch ? null : title,
      titleWidth: 260,
      actions: [
        ToolBarIconButton(
          label: 'Undo',
          icon: const MacosIcon(CupertinoIcons.arrow_uturn_left),
          showLabel: false,
          tooltipMessage: 'Undo (⌘Z)',
          onPressed: cmd.undo,
        ),
        ToolBarIconButton(
          label: 'Redo',
          icon: const MacosIcon(CupertinoIcons.arrow_uturn_right),
          showLabel: false,
          tooltipMessage: 'Redo (⇧⌘Z)',
          onPressed: cmd.redo,
        ),
        // The timeline's transport row has these on iPad.
        if (!touch) ...[
          const ToolBarDivider(),
          ToolBarIconButton(
            label: 'Previous Frame',
            icon: const MacosIcon(CupertinoIcons.backward_end),
            showLabel: false,
            tooltipMessage: 'Previous Frame (←)',
            onPressed: cmd.prevFrame,
          ),
          CustomToolbarItem(
            inToolbarBuilder: (context) => ListenableBuilder(
              listenable: editor,
              builder: (context, _) => MacosIconButton(
                semanticLabel: editor.playing ? 'Pause' : 'Play',
                icon: MacosIcon(
                  editor.playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                  size: 18,
                ),
                boxConstraints: const BoxConstraints(minWidth: 30, minHeight: 28),
                onPressed: editor.togglePlay,
              ),
            ),
          ),
          ToolBarIconButton(
            label: 'Next Frame',
            icon: const MacosIcon(CupertinoIcons.forward_end),
            showLabel: false,
            tooltipMessage: 'Next Frame (→)',
            onPressed: cmd.nextFrame,
          ),
        ],
        if (!touch) const ToolBarSpacer(),
        ToolBarIconButton(
          label: 'Onion Skins',
          icon: const MacosIcon(CupertinoIcons.square_stack_3d_up),
          showLabel: false,
          tooltipMessage: 'Toggle Onion Skins (⌘L)',
          onPressed: cmd.toggleOnion,
        ),
        // On iPad, pinching and the zoom badge cover this; keep room for
        // Export and the Inspector toggle.
        if (!isTouchPlatform)
          ToolBarIconButton(
            label: 'Fit to Screen',
            icon: const MacosIcon(CupertinoIcons.viewfinder),
            showLabel: false,
            tooltipMessage: 'Fit to Screen (⇧Home)',
            onPressed: editor.fitToScreen,
          ),
        ToolBarIconButton(
          label: 'Export',
          icon: const MacosIcon(CupertinoIcons.square_arrow_up),
          showLabel: false,
          tooltipMessage: 'Export Video (⌘E)',
          onPressed: () => unawaited(cmd.exportVideo(context)),
        ),
        ToolBarIconButton(
          label: 'Inspector',
          icon: const MacosIcon(CupertinoIcons.sidebar_right),
          showLabel: false,
          tooltipMessage: 'Show/Hide Inspector',
          onPressed: _toggleInspector,
        ),
      ],
    );
  }
}

/// Bottom-right zoom readout; click to fit.
class _ZoomBadge extends StatelessWidget {
  const _ZoomBadge({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final dark = MacosTheme.brightnessOf(context) == Brightness.dark;
    final editor = controller.editor;
    return ListenableBuilder(
      listenable: editor,
      builder: (context, _) => GestureDetector(
        onTap: editor.fitToScreen,
        onDoubleTap: editor.resetView,
        child: MacosTooltip(
          message: 'Click to fit, double-click for 100%',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: dark ? const Color(0xCC2A2A2C) : const Color(0xE6FFFFFF),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: dark ? const Color(0x22FFFFFF) : const Color(0x14000000)),
            ),
            child: Text(
              editor.view.describe(editor.project.width, editor.project.height),
              style: TextStyle(
                fontSize: 11,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: dark ? const Color(0xFFCCCCCC) : const Color(0xFF555555),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Kept for discoverability of tool ids in the shell.
const shellTools = ToolId.values;

/// On iPad, collapses the Layers sidebar when the screen turns narrow
/// (portrait) and brings it back when it turns wide again. Only the turn
/// itself changes it, so the Layers button works in either orientation.
class _SidebarFollower extends StatefulWidget {
  const _SidebarFollower({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  /// Logical width (after touch scaling) below which the screen is narrow.
  static const narrowBelow = 1000.0;

  @override
  State<_SidebarFollower> createState() => _SidebarFollowerState();
}

class _SidebarFollowerState extends State<_SidebarFollower> {
  bool? _narrow;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.enabled) return;
    final narrow = MediaQuery.sizeOf(context).width < _SidebarFollower.narrowBelow;
    final before = _narrow;
    _narrow = narrow;
    if (before == null || before == narrow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _narrow != narrow) return;
      final scope = MacosWindowScope.maybeOf(context);
      if (scope != null && scope.isSidebarShown == narrow) scope.toggleSidebar();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
