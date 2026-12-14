import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A remappable command.
class ShortcutAction {
  const ShortcutAction(this.id, this.label, this.group, this.defaultCombo);
  final String id;
  final String label;
  final String group;

  /// Combo string: lowercase, `+`-joined, modifiers first in the order
  /// `cmd`, `alt`, `shift` (e.g. `shift+f5`, `cmd+g`, `arrowleft`).
  final String? defaultCombo;
}

/// Remappable keyboard shortcuts (same action ids as Pompedin 1.x).
class Keymap extends ChangeNotifier {
  Keymap([Map<String, String?>? overrides]) {
    reset(notify: false);
    if (overrides != null) {
      for (final e in overrides.entries) {
        if (_bindings.containsKey(e.key)) _bindings[e.key] = e.value;
      }
      _rebuild();
    }
  }

  static const groups = ['Tools', 'Playback', 'Layers', 'View', 'Canvas'];

  static const actions = <ShortcutAction>[
    ShortcutAction('tool-select', 'Select / Edit', 'Tools', 't'),
    ShortcutAction('tool-brush', 'Brush', 'Tools', 'f'),
    ShortcutAction('tool-lasso', 'Lasso', 'Tools', 'g'),
    ShortcutAction('tool-eraser', 'Eraser', 'Tools', 'e'),
    ShortcutAction('tool-fill', 'Fill', 'Tools', 'p'),
    ShortcutAction('tool-hide-edge', 'Hide Edge', 'Tools', 'h'),
    ShortcutAction('tool-translate', 'Translate Layer', 'Tools', 'm'),
    ShortcutAction('tool-rotate', 'Rotate Layer', 'Tools', 'r'),
    ShortcutAction('tool-scale', 'Scale Layer', 'Tools', 's'),
    ShortcutAction('tool-camera', 'Camera', 'Tools', '4'),
    ShortcutAction('tool-zoom', 'Zoom Workspace', 'Tools', 'z'),
    ShortcutAction('tool-rotate-view', 'Rotate Workspace', 'Tools', '8'),
    ShortcutAction('eyedropper', 'Eyedropper (Stroke)', 'Tools', 'l'),
    ShortcutAction('play', 'Play / Stop', 'Playback', 'space'),
    ShortcutAction('next-frame', 'Next Frame', 'Playback', 'arrowright'),
    ShortcutAction('prev-frame', 'Previous Frame', 'Playback', 'arrowleft'),
    ShortcutAction('blank-key', 'New Frame', 'Playback', 'f5'),
    ShortcutAction('dup-key', 'Duplicate Frame', 'Playback', 'f6'),
    ShortcutAction('del-key', 'Delete Frame', 'Playback', 'shift+f5'),
    ShortcutAction('layer-up', 'Select Layer Above', 'Layers', 'arrowup'),
    ShortcutAction('layer-down', 'Select Layer Below', 'Layers', 'arrowdown'),
    ShortcutAction('reset-view', 'Reset View', 'View', 'home'),
    ShortcutAction('fit-screen', 'Fit to Screen', 'View', 'shift+home'),
    ShortcutAction('toggle-grid', 'Grid', 'Canvas', 'cmd+g'),
    ShortcutAction('toggle-onion', 'Onion Skins', 'Canvas', 'cmd+l'),
    ShortcutAction('sym-h', 'Horizontal Symmetry', 'Canvas', 'shift+h'),
    ShortcutAction('sym-v', 'Vertical Symmetry', 'Canvas', 'shift+v'),
  ];

  /// Combos owned by fixed commands (menus) that can't be reassigned.
  static const reserved = {
    'escape',
    'enter',
    'delete',
    'backspace',
    'cmd+z',
    'cmd+shift+z',
    'cmd+y',
    'cmd+s',
    'cmd+shift+s',
    'cmd+o',
    'cmd+n',
    'cmd+c',
    'cmd+v',
    'cmd+x',
    'cmd+a',
    'cmd+0',
    'cmd+w',
    'cmd+q',
    'cmd+e',
    'cmd+comma',
    '[',
    ']',
  };

  final _bindings = <String, String?>{};
  final _reverse = <String, String>{};

  Map<String, String?> get bindings => Map.unmodifiable(_bindings);
  String? comboFor(String actionId) => _bindings[actionId];
  String? actionFor(String combo) => _reverse[combo];

  void reset({bool notify = true}) {
    _bindings
      ..clear()
      ..addEntries(actions.map((a) => MapEntry(a.id, a.defaultCombo)));
    _rebuild();
    if (notify) notifyListeners();
  }

  void _rebuild() {
    _reverse.clear();
    _bindings.forEach((id, combo) {
      if (combo != null) _reverse[combo] = id;
    });
  }

  /// Binds [combo] to [actionId]. Conflicting bindings are cleared.
  /// Returns an error message for reserved combos, else null.
  String? bind(String actionId, String combo) {
    if (reserved.contains(combo)) return '"${pretty(combo)}" is reserved and can’t be reassigned';
    for (final e in _bindings.entries.toList()) {
      if (e.value == combo && e.key != actionId) _bindings[e.key] = null;
    }
    _bindings[actionId] = combo;
    _rebuild();
    notifyListeners();
    return null;
  }

  void unbind(String actionId) {
    _bindings[actionId] = null;
    _rebuild();
    notifyListeners();
  }

  static final _keyNames = <LogicalKeyboardKey, String>{
    LogicalKeyboardKey.space: 'space',
    LogicalKeyboardKey.arrowLeft: 'arrowleft',
    LogicalKeyboardKey.arrowRight: 'arrowright',
    LogicalKeyboardKey.arrowUp: 'arrowup',
    LogicalKeyboardKey.arrowDown: 'arrowdown',
    LogicalKeyboardKey.home: 'home',
    LogicalKeyboardKey.end: 'end',
    LogicalKeyboardKey.pageUp: 'pageup',
    LogicalKeyboardKey.pageDown: 'pagedown',
    LogicalKeyboardKey.escape: 'escape',
    LogicalKeyboardKey.enter: 'enter',
    LogicalKeyboardKey.numpadEnter: 'enter',
    LogicalKeyboardKey.delete: 'delete',
    LogicalKeyboardKey.backspace: 'backspace',
    LogicalKeyboardKey.tab: 'tab',
    LogicalKeyboardKey.comma: 'comma',
    LogicalKeyboardKey.bracketLeft: '[',
    LogicalKeyboardKey.bracketRight: ']',
    LogicalKeyboardKey.braceLeft: '[',
    LogicalKeyboardKey.braceRight: ']',
  };

  static final _modifierKeys = {
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.meta,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.capsLock,
    LogicalKeyboardKey.fn,
  };

  /// Canonical combo for a key press, or null for bare modifiers.
  static String? comboOf(
    LogicalKeyboardKey key, {
    bool cmd = false,
    bool alt = false,
    bool shift = false,
  }) {
    if (_modifierKeys.contains(key)) return null;
    var name = _keyNames[key];
    if (name == null) {
      final label = key.keyLabel;
      if (label.isEmpty) return null;
      name = label.toLowerCase();
    }
    return [if (cmd) 'cmd', if (alt) 'alt', if (shift) 'shift', name].join('+');
  }

  static String? comboOfEvent(KeyEvent e) {
    final k = HardwareKeyboard.instance;
    return comboOf(
      e.logicalKey,
      cmd: k.isMetaPressed || k.isControlPressed,
      alt: k.isAltPressed,
      shift: k.isShiftPressed,
    );
  }

  /// Human-readable combo using macOS glyphs.
  static String pretty(String? combo) {
    if (combo == null || combo.isEmpty) return '—';
    return combo
        .split('+')
        .map((part) {
          return switch (part) {
            'cmd' => '⌘',
            'alt' => '⌥',
            'shift' => '⇧',
            'arrowleft' => '←',
            'arrowright' => '→',
            'arrowup' => '↑',
            'arrowdown' => '↓',
            'space' => 'Space',
            'enter' => '↩',
            'escape' => 'Esc',
            'delete' => '⌦',
            'backspace' => '⌫',
            'home' => 'Home',
            'end' => 'End',
            'comma' => ',',
            _ => part.length == 1 ? part.toUpperCase() : part[0].toUpperCase() + part.substring(1),
          };
        })
        .join(combo.contains('cmd') || combo.contains('alt') || combo.contains('shift') ? '' : '+');
  }
}
