import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide BlendMode;
import 'package:macos_ui/macos_ui.dart';

import '../../core/document/document.dart';
import '../../core/model/layer.dart';
import '../timeline/loop_dialog.dart' show sheetInsets;
import 'tag_colors.dart';

/// Opens the Layer / Folder Settings sheet for node [id] (spec §6.4).
Future<void> showLayerSettingsDialog(BuildContext context, Document doc, int id) async {
  if (doc.project.byId(id) == null) return;
  await showMacosSheet<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => LayerSettingsSheet(doc: doc, nodeId: id),
  );
}

class LayerSettingsSheet extends StatefulWidget {
  const LayerSettingsSheet({super.key, required this.doc, required this.nodeId});

  final Document doc;
  final int nodeId;

  @override
  State<LayerSettingsSheet> createState() => _LayerSettingsSheetState();
}

class _LayerSettingsSheetState extends State<LayerSettingsSheet> {
  late final LayerNode _node;
  late final TextEditingController _name;
  late final TextEditingController _offset;
  final _nameFocus = FocusNode();
  late String _tag;
  late BlendMode _blend;
  late bool _locked;
  late bool _reference;
  late bool _wobbleOn;
  late double _scale;
  late bool _wStroke;
  late bool _wFill;
  late bool _perFrame;

  @override
  void initState() {
    super.initState();
    _node = widget.doc.project.byId(widget.nodeId)!;
    _name = TextEditingController(text: _node.name);
    _tag = tagColorIds.contains(_node.colorTag) ? _node.colorTag : 'none';
    final n = _node;
    final w = n is DrawLayer ? n.wobble : const WobbleConfig();
    _blend = n is DrawLayer ? n.blendMode : BlendMode.normal;
    _locked = n.locked;
    _reference = n is DrawLayer && n.reference;
    _wobbleOn = w.enabled;
    _offset = TextEditingController(text: _fmt(w.offset));
    _scale = w.scale.clamp(0.1, 5.0);
    _wStroke = w.stroke;
    _wFill = w.fill;
    _perFrame = w.perFrame;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _nameFocus.requestFocus();
      _name.selection = TextSelection(baseOffset: 0, extentOffset: _name.text.length);
    });
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : '$v';

  @override
  void dispose() {
    _name.dispose();
    _offset.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  bool get _isFolder => _node is FolderNode;

  String get _title {
    final n = _node;
    final kind = n is FolderNode
        ? (n.isSwitch ? 'Switch Folder Settings' : 'Folder Settings')
        : 'Layer Settings';
    return '$kind — ${n.name}';
  }

  void _apply() {
    final trimmed = _name.text.trim();
    final name = trimmed.isEmpty ? _node.name : trimmed;
    final offset = double.tryParse(_offset.text.trim());
    widget.doc.updateNode(widget.nodeId, (n) {
      if (n is DrawLayer) {
        return n.copyWith(
          name: name,
          colorTag: _tag,
          blendMode: _blend,
          locked: _locked,
          reference: _reference,
          wobble: WobbleConfig(
            enabled: _wobbleOn,
            offset: (offset ?? 3).clamp(0, 50).toDouble(),
            scale: _scale.clamp(0.1, 5.0),
            stroke: _wStroke,
            fill: _wFill,
            perFrame: _perFrame,
          ),
        );
      }
      return n.withBase(name: name, colorTag: _tag);
    });
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final dim = theme.typography.body.color?.withValues(alpha: 0.6);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(),
      },
      child: MacosSheet(
        insetPadding: sheetInsets(context, Size(440, _isFolder ? 220 : 520)),
        child: Center(
          child: SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _title,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.headline.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 16),
                    _row(
                      'Name',
                      MacosTextField(
                        key: const ValueKey('ls-name'),
                        controller: _name,
                        focusNode: _nameFocus,
                        onSubmitted: (_) => _apply(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _row('Color Tag', _swatches(theme)),
                    if (_isFolder) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Folders only have a name and a colour tag.',
                        style: theme.typography.caption1.copyWith(color: dim),
                      ),
                    ] else ...[
                      const SizedBox(height: 10),
                      _row(
                        'Blend Mode',
                        MacosPopupButton<BlendMode>(
                          key: const ValueKey('ls-blend'),
                          value: _blend,
                          items: [
                            for (final b in BlendMode.values)
                              MacosPopupMenuItem(value: b, child: Text(b.label)),
                          ],
                          onChanged: (b) => setState(() => _blend = b ?? _blend),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _check(
                        'Lock Layer — prevents drawing & erasing',
                        _locked,
                        (v) => setState(() => _locked = v),
                        const ValueKey('ls-lock'),
                      ),
                      const SizedBox(height: 6),
                      _check(
                        'Reference Only — excluded from PNG & MP4 export',
                        _reference,
                        (v) => setState(() => _reference = v),
                        const ValueKey('ls-reference'),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Sketch Wobble',
                        style: theme.typography.body.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      _check(
                        'Enable',
                        _wobbleOn,
                        (v) => setState(() => _wobbleOn = v),
                        const ValueKey('ls-wobble'),
                      ),
                      const SizedBox(height: 8),
                      Opacity(
                        opacity: _wobbleOn ? 1 : 0.35,
                        child: IgnorePointer(ignoring: !_wobbleOn, child: _wobbleDetails(theme)),
                      ),
                    ],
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
                          key: const ValueKey('ls-apply'),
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

  Widget _wobbleDetails(MacosThemeData theme) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _row(
        'Offset (px)',
        SizedBox(
          width: 70,
          child: MacosTextField(
            key: const ValueKey('ls-wobble-offset'),
            controller: _offset,
            enabled: _wobbleOn,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            onSubmitted: (_) => _apply(),
          ),
        ),
      ),
      const SizedBox(height: 8),
      _row(
        'Scale',
        Row(
          children: [
            Expanded(
              child: MacosSlider(
                value: _scale,
                min: 0.1,
                max: 5,
                color: theme.primaryColor,
                onChanged: (v) => setState(() => _scale = (v * 10).round() / 10),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(width: 36, child: Text('${_scale.toStringAsFixed(1)}×')),
          ],
        ),
      ),
      const SizedBox(height: 8),
      _check('Apply to Stroked', _wStroke, (v) => setState(() => _wStroke = v), null),
      const SizedBox(height: 6),
      _check('Apply to Filled', _wFill, (v) => setState(() => _wFill = v), null),
      const SizedBox(height: 8),
      _row(
        'Seed',
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MacosRadioButton<bool>(
                  value: true,
                  groupValue: _perFrame,
                  onChanged: (v) => setState(() => _perFrame = v ?? true),
                ),
                const SizedBox(width: 4),
                const Flexible(child: Text('Per frame (boiling)')),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MacosRadioButton<bool>(
                  value: false,
                  groupValue: _perFrame,
                  onChanged: (v) => setState(() => _perFrame = v ?? false),
                ),
                const SizedBox(width: 4),
                const Text('Fixed'),
              ],
            ),
          ],
        ),
      ),
    ],
  );

  Widget _swatches(MacosThemeData theme) => Wrap(
    spacing: 6,
    children: [
      for (final id in tagColorIds)
        GestureDetector(
          key: ValueKey('ls-tag-$id'),
          onTap: () => setState(() => _tag = id),
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: tagColor(id),
              shape: BoxShape.circle,
              border: Border.all(
                color: _tag == id
                    ? theme.primaryColor
                    : (theme.brightness == Brightness.dark
                          ? const Color(0x55FFFFFF)
                          : const Color(0x33000000)),
                width: _tag == id ? 2.5 : 1,
              ),
            ),
            child: id == 'none'
                ? Icon(
                    CupertinoIcons.nosign,
                    size: 12,
                    color: theme.typography.body.color?.withValues(alpha: 0.5),
                  )
                : null,
          ),
        ),
    ],
  );

  Widget _row(String label, Widget control) => Row(
    children: [
      SizedBox(width: 90, child: Text(label)),
      const SizedBox(width: 8),
      Expanded(
        child: Align(alignment: Alignment.centerLeft, child: control),
      ),
    ],
  );

  Widget _check(String label, bool value, ValueChanged<bool> onChanged, Key? key) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: Row(
          children: [
            MacosCheckbox(key: key, value: value, onChanged: onChanged),
            const SizedBox(width: 6),
            Flexible(child: Text(label)),
          ],
        ),
      );
}
