/// Keyboard-shortcut remapping panel (spec §3.4).
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:macos_ui/macos_ui.dart';

import '../../app/keymap.dart';
import 'dialog_panel.dart';

/// Opens the shortcuts editor. Bindings change [keymap] immediately (the
/// shell persists them by listening to it); [toast] reports results.
Future<void> showShortcutsEditor(
  BuildContext context, {
  required Keymap keymap,
  required void Function(String message) toast,
}) => showPanel<void>(
  context,
  barrierDismissible: true,
  builder: (_) => ShortcutsEditor(keymap: keymap, toast: toast),
);

class ShortcutsEditor extends StatefulWidget {
  const ShortcutsEditor({super.key, required this.keymap, required this.toast});

  final Keymap keymap;
  final void Function(String message) toast;

  @override
  State<ShortcutsEditor> createState() => _ShortcutsEditorState();
}

class _ShortcutsEditorState extends State<ShortcutsEditor> {
  final FocusNode _keys = FocusNode(debugLabel: 'shortcuts-capture');
  String? _listening;

  Keymap get _map => widget.keymap;

  @override
  void dispose() {
    _keys.dispose();
    super.dispose();
  }

  void _listen(String actionId) {
    setState(() => _listening = _listening == actionId ? null : actionId);
    _keys.requestFocus();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final id = _listening;
    if (id == null) return KeyEventResult.ignored;
    if (e is! KeyDownEvent) return KeyEventResult.handled;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      setState(() => _listening = null);
      return KeyEventResult.handled;
    }
    final combo = Keymap.comboOfEvent(e);
    if (combo == null) return KeyEventResult.handled; // bare modifier: keep listening
    final error = _map.bind(id, combo);
    setState(() => _listening = null);
    if (error != null) {
      widget.toast(error);
    } else {
      final label = Keymap.actions.firstWhere((a) => a.id == id).label;
      widget.toast('Bound $label → ${Keymap.pretty(combo)}');
    }
    return KeyEventResult.handled;
  }

  void _reset() {
    _map.reset();
    setState(() => _listening = null);
    widget.toast('Shortcuts reset to defaults');
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final typo = MacosTheme.of(context).typography;
    final muted = MacosDynamicColor.resolve(MacosColors.secondaryLabelColor, context);
    final height = MediaQuery.sizeOf(context).height;
    return DialogPanel(
      width: 460,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      onEscape: _close,
      child: Focus(
        focusNode: _keys,
        autofocus: true,
        onKeyEvent: _onKey,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: (height * 0.82).clamp(260, 760).toDouble()),
          child: ListenableBuilder(
            listenable: _map,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Keyboard Shortcuts',
                  style: typo.title3.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'Click a shortcut, then press the key or combination you want. Press Esc to '
                  'cancel. Conflicting bindings are cleared automatically.',
                  style: typo.caption1.copyWith(color: muted),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [for (final group in Keymap.groups) ..._group(context, group)],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    PushButton(
                      key: const Key('shortcuts.reset'),
                      controlSize: ControlSize.regular,
                      secondary: true,
                      onPressed: _reset,
                      child: const Text('Reset to Defaults'),
                    ),
                    const Spacer(),
                    PushButton(
                      key: const Key('shortcuts.done'),
                      controlSize: ControlSize.regular,
                      onPressed: _close,
                      child: const Text('Done'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _group(BuildContext context, String group) {
    final muted = MacosDynamicColor.resolve(MacosColors.secondaryLabelColor, context);
    final body = MacosTheme.of(context).typography.body.copyWith(fontSize: 12);
    final divider = MacosTheme.of(context).dividerColor;
    final actions = Keymap.actions.where((a) => a.group == group).toList();
    return [
      Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Text(
          group.toUpperCase(),
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
            color: muted,
          ),
        ),
      ),
      for (final a in actions)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 3),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: divider.withValues(alpha: 0.4), width: 0.5)),
          ),
          child: Row(
            children: [
              Expanded(child: Text(a.label, style: body)),
              SizedBox(
                width: 130,
                child: PushButton(
                  key: Key('shortcut.${a.id}'),
                  controlSize: ControlSize.small,
                  secondary: _listening != a.id,
                  onPressed: () => _listen(a.id),
                  child: Text(
                    _listening == a.id ? 'Press a key…' : Keymap.pretty(_map.comboFor(a.id)),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              SizedBox(
                width: 24,
                child: _map.comboFor(a.id) == null
                    ? null
                    : MacosIconButton(
                        key: Key('shortcut.${a.id}.clear'),
                        icon: MacosIcon(CupertinoIcons.xmark_circle_fill, size: 12, color: muted),
                        padding: const EdgeInsets.all(2),
                        semanticLabel: 'Clear shortcut',
                        onPressed: () {
                          _map.unbind(a.id);
                          setState(() => _listening = null);
                        },
                      ),
              ),
            ],
          ),
        ),
    ];
  }
}
