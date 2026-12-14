import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import '../../core/document/document.dart';
import '../../core/model/layer.dart';

/// Valid target-value range for a loop hosted at key [frame] (spec §2.5).
/// Frame 0 can only loop onto itself (value forced to 0).
({int min, int max}) loopValueRange(int frame, LoopMode mode) {
  if (frame <= 0) return (min: 0, max: 0);
  return mode == LoopMode.relative ? (min: 1, max: frame) : (min: 0, max: frame - 1);
}

/// Clamps [v] into the valid range. Unlike the original, an absolute target
/// of 0 (the first frame) is kept rather than turned into 1.
int clampLoopValue(int frame, LoopMode mode, int? v) {
  final r = loopValueRange(frame, mode);
  return (v ?? r.min).clamp(r.min, r.max);
}

/// Insets that centre a sheet of roughly [content] size in the window,
/// leaving at least 16 px around it.
EdgeInsets sheetInsets(BuildContext context, Size content) {
  final s = MediaQuery.sizeOf(context);
  return EdgeInsets.symmetric(
    horizontal: ((s.width - content.width) / 2).clamp(16.0, double.infinity),
    vertical: ((s.height - content.height) / 2).clamp(16.0, double.infinity),
  );
}

/// Opens the Loop Settings sheet for the draw key at [frame] on [layerId].
/// Shows a notice instead when the layer is locked or there is no key.
Future<void> showLoopSettingsDialog(
  BuildContext context,
  Document doc,
  int layerId,
  int frame,
) async {
  final l = doc.project.drawLayer(layerId);
  if (l == null) return;
  if (l.locked) {
    doc.notice('Layer is locked');
    return;
  }
  if (!l.frames.containsKey(frame)) {
    doc.notice('Loops can only be set on keyframes');
    return;
  }
  await showMacosSheet<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => LoopSettingsSheet(doc: doc, layerId: layerId, frame: frame),
  );
}

class LoopSettingsSheet extends StatefulWidget {
  const LoopSettingsSheet({
    super.key,
    required this.doc,
    required this.layerId,
    required this.frame,
  });

  final Document doc;
  final int layerId;
  final int frame;

  @override
  State<LoopSettingsSheet> createState() => _LoopSettingsSheetState();
}

class _LoopSettingsSheetState extends State<LoopSettingsSheet> {
  late bool _active;
  late LoopMode _mode;
  late final TextEditingController _value;

  @override
  void initState() {
    super.initState();
    final l = widget.doc.project.drawLayer(widget.layerId);
    final cur = l?.loops[widget.frame] ?? const LoopConfig(active: false, value: 1);
    _active = cur.active;
    _mode = cur.mode;
    _value = TextEditingController(text: '${clampLoopValue(widget.frame, _mode, cur.value)}');
  }

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  int get _clamped => clampLoopValue(widget.frame, _mode, int.tryParse(_value.text.trim()));

  void _revalidate() {
    final v = '$_clamped';
    if (_value.text != v) _value.text = v;
  }

  void _apply() {
    final doc = widget.doc;
    final l = doc.project.drawLayer(widget.layerId);
    if (l != null && l.frames.containsKey(widget.frame)) {
      doc.setLoop(
        widget.layerId,
        widget.frame,
        LoopConfig(active: _active, mode: _mode, value: _clamped),
      );
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final r = loopValueRange(widget.frame, _mode);
    final locked = widget.frame == 0;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(),
      },
      child: MacosSheet(
        insetPadding: sheetInsets(context, const Size(500, 300)),
        child: Center(
          child: SingleChildScrollView(
            child: SizedBox(
              width: 480,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Loop Settings — Frame ${widget.frame + 1}',
                      style: theme.typography.headline.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 16),
                    _row(
                      'Enable Loop',
                      MacosSwitch(
                        key: const ValueKey('loop-enable'),
                        value: _active,
                        onChanged: (v) => setState(() => _active = v),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _row(
                      'Loop Mode',
                      MacosPopupButton<LoopMode>(
                        key: const ValueKey('loop-mode'),
                        value: _mode,
                        items: const [
                          MacosPopupMenuItem(
                            value: LoopMode.relative,
                            child: Text('Relative (Frames back)'),
                          ),
                          MacosPopupMenuItem(
                            value: LoopMode.absolute,
                            child: Text('Absolute (Frame #)'),
                          ),
                        ],
                        onChanged: (m) {
                          if (m == null) return;
                          setState(() {
                            _mode = m;
                            _revalidate();
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    _row(
                      'Target Value',
                      SizedBox(
                        width: 70,
                        child: Focus(
                          onFocusChange: (f) {
                            if (!f) setState(_revalidate);
                          },
                          child: MacosTextField(
                            key: const ValueKey('loop-value'),
                            controller: _value,
                            enabled: !locked,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            onSubmitted: (_) {
                              _revalidate();
                              _apply();
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      locked
                          ? 'The first frame can only loop onto itself.'
                          : _mode == LoopMode.relative
                          ? 'Frames back from this key (${r.min}–${r.max}).'
                          : 'First frame of the loop, 0-based (${r.min}–${r.max}).',
                      style: theme.typography.caption1.copyWith(
                        color: theme.typography.caption1.color?.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        PushButton(
                          controlSize: ControlSize.regular,
                          secondary: true,
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
                        PushButton(
                          key: const ValueKey('loop-apply'),
                          controlSize: ControlSize.regular,
                          onPressed: _apply,
                          child: const Text('Apply'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(String label, Widget control) => Row(
    children: [
      SizedBox(width: 90, child: Text(label)),
      const SizedBox(width: 8),
      Flexible(child: control),
    ],
  );
}
