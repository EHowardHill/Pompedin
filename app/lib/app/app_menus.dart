import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/ops/boolean_ops.dart';
import '../core/ops/path_ops.dart' show AlignMode;
import '../editor/tool.dart';
import '../ui/inspector/inspector.dart' show InspectorPage;
import 'app_commands.dart';
import 'tool_strip.dart';
import 'touch.dart';
import 'touch_menu.dart';

/// Native macOS menu bar. Cmd-shortcuts live here (they become real menu
/// key equivalents); single-key tool shortcuts are dispatched by the shell
/// so they can be remapped and stay out of the way of text fields.
class AppMenus extends StatelessWidget {
  const AppMenus({super.key, required this.commands, required this.child});

  final AppCommands commands;
  final Widget child;

  static SingleActivator? _activator(String? combo) {
    if (combo == null) return null;
    final parts = combo.split('+');
    final key = _logical(parts.last);
    if (key == null) return null;
    return SingleActivator(
      key,
      meta: parts.contains('cmd'),
      alt: parts.contains('alt'),
      shift: parts.contains('shift'),
    );
  }

  static LogicalKeyboardKey? _logical(String name) {
    switch (name) {
      case 'cmd':
        return null;
      case 'space':
        return LogicalKeyboardKey.space;
      case 'arrowleft':
        return LogicalKeyboardKey.arrowLeft;
      case 'arrowright':
        return LogicalKeyboardKey.arrowRight;
      case 'arrowup':
        return LogicalKeyboardKey.arrowUp;
      case 'arrowdown':
        return LogicalKeyboardKey.arrowDown;
      case 'home':
        return LogicalKeyboardKey.home;
      case 'end':
        return LogicalKeyboardKey.end;
      case 'comma':
        return LogicalKeyboardKey.comma;
    }
    final f = RegExp(r'^f(\d{1,2})$').firstMatch(name);
    if (f != null) {
      return const [
        LogicalKeyboardKey.f1, LogicalKeyboardKey.f2, LogicalKeyboardKey.f3, //
        LogicalKeyboardKey.f4, LogicalKeyboardKey.f5, LogicalKeyboardKey.f6,
        LogicalKeyboardKey.f7, LogicalKeyboardKey.f8, LogicalKeyboardKey.f9,
        LogicalKeyboardKey.f10, LogicalKeyboardKey.f11, LogicalKeyboardKey.f12,
      ][int.parse(f.group(1)!) - 1];
    }
    if (name.length == 1) {
      final c = name.codeUnitAt(0);
      if (c >= 0x61 && c <= 0x7a) return LogicalKeyboardKey(0x61 + (c - 0x61));
      if (c >= 0x30 && c <= 0x39) return LogicalKeyboardKey(c);
    }
    return null;
  }

  PlatformMenuItem _item(String label, VoidCallback? onSelected, {MenuSerializableShortcut? key}) =>
      PlatformMenuItem(label: label, onSelected: onSelected, shortcut: key);

  /// Menu item mirroring a remappable action. Only Cmd combos become menu
  /// key equivalents; bare and ⌥ keys (⌥← moves by word) are dispatched
  /// by the shell so that they never fire while typing in a text field.
  PlatformMenuItem _action(String label, String actionId) {
    final combo = commands.app.keymap.comboFor(actionId);
    final hasMod = combo != null && combo.contains('cmd');
    return PlatformMenuItem(
      label: label,
      shortcut: hasMod ? _activator(combo) : null,
      onSelected: () => commands.runAction(actionId),
    );
  }

  static const _cmd = true;
  SingleActivator _k(LogicalKeyboardKey k, {bool shift = false, bool alt = false}) =>
      SingleActivator(k, meta: _cmd, shift: shift, alt: alt);

  /// The menu tree (also shown by the touch menu on iPad).
  List<PlatformMenuItem> menus() => _menus();

  List<PlatformMenuItem> _menus() {
    final c = commands;
    final app = c.app;
    return [
      PlatformMenu(
        label: 'Pompedin',
        menus: [
          PlatformMenuItemGroup(members: [_item('About Pompedin', () => unawaited(c.about()))]),
          PlatformMenuItemGroup(
            members: [
              _item(
                'Settings…',
                () => c.showInspector(InspectorPage.project),
                key: _k(LogicalKeyboardKey.comma),
              ),
              _item('Keyboard Shortcuts…', () => unawaited(c.editShortcuts())),
            ],
          ),
          ..._provided([PlatformProvidedMenuItemType.servicesSubmenu]),
          ..._provided([
            PlatformProvidedMenuItemType.hide,
            PlatformProvidedMenuItemType.hideOtherApplications,
            PlatformProvidedMenuItemType.showAllApplications,
          ]),
          if (!isTouchPlatform)
            _item(
              'Quit Pompedin',
              () => unawaited(app.window?.onRequestQuit?.call()),
              key: _k(LogicalKeyboardKey.keyQ),
            ),
        ],
      ),
      PlatformMenu(
        label: 'File',
        menus: [
          PlatformMenuItemGroup(
            members: [
              _item('New', () => unawaited(app.newProject()), key: _k(LogicalKeyboardKey.keyN)),
              _item('Open…', () => unawaited(app.open()), key: _k(LogicalKeyboardKey.keyO)),
              if (app.prefs.recentFiles.isNotEmpty)
                PlatformMenu(
                  label: 'Open Recent',
                  menus: [
                    PlatformMenuItemGroup(
                      members: [
                        for (final f in app.prefs.recentFiles)
                          _item(f.split('/').last, () => unawaited(app.openPath(f))),
                      ],
                    ),
                    _item('Clear Menu', () => unawaited(app.prefs.clearRecent())),
                  ],
                ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              if (!isTouchPlatform)
                _item(
                  'Close',
                  () => unawaited(app.window?.onRequestClose?.call()),
                  key: _k(LogicalKeyboardKey.keyW),
                ),
              _item('Save', () => unawaited(app.save()), key: _k(LogicalKeyboardKey.keyS)),
              _item(
                'Save As…',
                () => unawaited(app.saveAs()),
                key: _k(LogicalKeyboardKey.keyS, shift: true),
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              _item(
                'Import Image…',
                () => unawaited(app.importImage()),
                key: _k(LogicalKeyboardKey.keyI, shift: true),
              ),
              _item('Load Soundtrack…', () => unawaited(app.loadAudio())),
            ],
          ),
          PlatformMenu(
            label: 'Export',
            menus: [
              _item(
                'Video (MP4)…',
                () => unawaited(c.exportVideo()),
                key: _k(LogicalKeyboardKey.keyE),
              ),
              _item(
                'More Export Options…',
                () => c.showInspector(InspectorPage.export),
                key: _k(LogicalKeyboardKey.keyE, shift: true),
              ),
            ],
          ),
        ],
      ),
      PlatformMenu(
        label: 'Edit',
        menus: [
          PlatformMenuItemGroup(
            members: [
              _item('Undo', c.undo, key: _k(LogicalKeyboardKey.keyZ)),
              _item('Redo', c.redo, key: _k(LogicalKeyboardKey.keyZ, shift: true)),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              _item('Cut', c.cut, key: _k(LogicalKeyboardKey.keyX)),
              _item('Copy', c.copy, key: _k(LogicalKeyboardKey.keyC)),
              _item('Paste', c.paste, key: _k(LogicalKeyboardKey.keyV)),
              _item('Delete', c.deleteSelection),
              _item('Select All', c.selectAll, key: _k(LogicalKeyboardKey.keyA)),
            ],
          ),
          PlatformMenuItemGroup(members: [_action('Eyedropper', 'eyedropper')]),
        ],
      ),
      PlatformMenu(
        label: 'Object',
        menus: [
          PlatformMenuItemGroup(
            members: [
              _item(
                'Bring to Front',
                () => c.pathOp((a) => a.bringToFront()),
                key: _k(LogicalKeyboardKey.bracketRight, shift: true),
              ),
              _item(
                'Send to Back',
                () => c.pathOp((a) => a.sendToBack()),
                key: _k(LogicalKeyboardKey.bracketLeft, shift: true),
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              _item('Flip Horizontal', () => c.pathOp((a) => a.flip(horizontal: true))),
              _item('Flip Vertical', () => c.pathOp((a) => a.flip(horizontal: false))),
            ],
          ),
          PlatformMenu(
            label: 'Align',
            menus: [
              _item('Left Edges', () => c.align(AlignMode.left)),
              _item('Horizontal Centers', () => c.align(AlignMode.centerH)),
              _item('Right Edges', () => c.align(AlignMode.right)),
              _item('Top Edges', () => c.align(AlignMode.top)),
              _item('Vertical Centers', () => c.align(AlignMode.centerV)),
              _item('Bottom Edges', () => c.align(AlignMode.bottom)),
            ],
          ),
          PlatformMenu(
            label: 'Distribute',
            menus: [
              _item('Horizontally', () => c.pathOp((a) => a.distribute(horizontal: true))),
              _item('Vertically', () => c.pathOp((a) => a.distribute(horizontal: false))),
            ],
          ),
          PlatformMenu(
            label: 'Path',
            menus: [
              _item('Simplify', () => c.pathOp((a) => a.simplify())),
              _item('Smooth', () => c.pathOp((a) => a.smooth())),
              _item('Close Path', () => c.pathOp((a) => a.close())),
              _item('Reverse Direction', () => c.pathOp((a) => a.reverse())),
              _action('Random Line Width', 'random-line-width'),
              _action('Reset Line Width', 'reset-line-width'),
            ],
          ),
          PlatformMenu(
            label: 'Combine',
            menus: [
              _item('Union', () => c.boolean(BoolOp.union)),
              _item('Subtract', () => c.boolean(BoolOp.subtract)),
              _item('Intersect', () => c.boolean(BoolOp.intersect)),
              _item('Exclude', () => c.boolean(BoolOp.exclude)),
            ],
          ),
        ],
      ),
      PlatformMenu(
        label: 'Animation',
        menus: [
          PlatformMenuItemGroup(
            members: [
              _action('Play / Stop', 'play'),
              _action('Next Frame', 'next-frame'),
              _action('Previous Frame', 'prev-frame'),
              _action('Next Keyframe', 'next-keyframe'),
              _action('Previous Keyframe', 'prev-keyframe'),
              _action('Rewind', 'first-frame'),
              _action('Go to End', 'last-frame'),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              _action('New Frame', 'blank-key'),
              _action('Duplicate Frame', 'dup-key'),
              _action('Delete Frame', 'del-key'),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              _item('New Layer', () => c.doc.addLayer()),
              _item('New Folder', () => c.doc.addFolder()),
              _item('New Switch Folder', () => c.doc.addFolder(switcher: true)),
              _action('Select Layer Above', 'layer-up'),
              _action('Select Layer Below', 'layer-down'),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              _item('Onion Skin Settings…', () => c.showInspector(InspectorPage.onion)),
              _item('Camera Settings…', () => c.showInspector(InspectorPage.camera)),
            ],
          ),
        ],
      ),
      PlatformMenu(
        label: 'Tools',
        menus: [
          for (final g in toolGroups)
            PlatformMenuItemGroup(members: [for (final t in g) _action(t.label, toolActionId(t))]),
        ],
      ),
      PlatformMenu(
        label: 'View',
        menus: [
          PlatformMenuItemGroup(
            members: [
              _item('Zoom In', () => _zoom(1.25), key: _k(LogicalKeyboardKey.equal)),
              _item('Zoom Out', () => _zoom(0.8), key: _k(LogicalKeyboardKey.minus)),
              _item('Actual Size', c.editor.resetView, key: _k(LogicalKeyboardKey.digit0)),
              _action('Fit to Screen', 'fit-screen'),
              _action('Reset View', 'reset-view'),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              _action('Grid', 'toggle-grid'),
              _action('Onion Skins', 'toggle-onion'),
              _action('Safe Zones', 'toggle-safe-zone'),
              _action('Horizontal Symmetry', 'sym-h'),
              _action('Vertical Symmetry', 'sym-v'),
              _item('Guides…', () => c.showInspector(InspectorPage.guides)),
            ],
          ),
          ..._provided([PlatformProvidedMenuItemType.toggleFullScreen]),
        ],
      ),
      PlatformMenu(
        label: 'Window',
        menus: [
          ..._provided([
            PlatformProvidedMenuItemType.minimizeWindow,
            PlatformProvidedMenuItemType.zoomWindow,
          ]),
          PlatformMenuItemGroup(
            members: [
              for (final page in InspectorPage.values)
                _item(
                  '${page.name[0].toUpperCase()}${page.name.substring(1)}',
                  () => c.showInspector(page),
                ),
            ],
          ),
        ],
      ),
      PlatformMenu(
        label: 'Help',
        menus: [
          _item(
            'Pompedin Help',
            () => unawaited(c.help()),
            key: const SingleActivator(LogicalKeyboardKey.slash, meta: true, shift: true),
          ),
          _item('Getting Started', () => unawaited(c.gettingStarted())),
          _item('Keyboard Shortcuts…', () => unawaited(c.editShortcuts())),
        ],
      ),
    ];
  }

  /// Native-provided items (only where the platform has them, e.g. macOS).
  static List<PlatformMenuItem> _provided(List<PlatformProvidedMenuItemType> types) {
    final members = [
      for (final t in types)
        if (PlatformProvidedMenuItem.hasMenu(t)) PlatformProvidedMenuItem(type: t),
    ];
    return members.isEmpty ? const [] : [PlatformMenuItemGroup(members: members)];
  }

  void _zoom(double f) {
    final e = commands.editor;
    final v = e.view;
    e.view = v.zoomAt(Offset(v.viewport.width / 2, v.viewport.height / 2), f);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([commands.app.keymap, commands.app]),
      builder: (context, _) {
        final menus = _menus();
        if (!isTouchPlatform) return PlatformMenuBar(menus: menus, child: child);
        // No system menu bar: keep the shortcuts for hardware keyboards; the
        // toolbar's TouchMenuButton shows the menus themselves.
        return CallbackShortcuts(bindings: menuShortcuts(menus), child: child);
      },
    );
  }
}

/// Keeps [ToolId] referenced for readers.
const menuTools = ToolId.values;
