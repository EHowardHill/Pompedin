import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:macos_ui/macos_ui.dart';

import '../../core/model/project.dart';
import '../../editor/editor.dart';
import 'widgets.dart';

/// Onion-skin master switch, isolation and the rule list.
class OnionPage extends StatelessWidget {
  const OnionPage({super.key, required this.editor});

  final Editor editor;

  /// The rule added by "+ Add Rule".
  static const newRule = OnionRule(relative: true, value: -1, opacity: 20);

  @override
  Widget build(BuildContext context) {
    final doc = editor.doc;
    final b = editor.project.brush;
    final rules = editor.project.onions;

    void setRules(List<OnionRule> r) => doc.setOnions(r);
    void replace(int i, OnionRule r) => setRules([...rules]..[i] = r);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Onion Skin', first: true),
        LabeledRow(
          label: 'Show',
          child: InspectorSwitch(
            key: const Key('onion.enabled'),
            value: b.onion,
            onChanged: (v) => doc.setBrush(b.copyWith(onion: v)),
          ),
        ),
        LabeledRow(
          label: '',
          child: LabeledCheckbox(
            key: const Key('onion.isolate'),
            label: 'Isolate active layer',
            value: b.onionIsolate,
            onChanged: (v) => doc.setBrush(b.copyWith(onionIsolate: v)),
          ),
        ),
        SectionHeader(
          'Rules',
          trailing: InspectorPushButton(
            key: const Key('onion.add'),
            label: 'Add Rule',
            icon: CupertinoIcons.add,
            compact: true,
            onPressed: () => setRules([...rules, newRule]),
          ),
        ),
        if (rules.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No onion rules. Click “Add Rule” to add one.',
              textAlign: TextAlign.center,
              style: inspectorTextStyle(context, color: secondaryLabelColor(context)),
            ),
          ),
        for (var i = 0; i < rules.length; i++)
          _RuleCard(
            key: ValueKey('onion.rule.$i'),
            index: i,
            rule: rules[i],
            frame: doc.frame,
            length: editor.project.length,
            onChanged: (r) => replace(i, r),
            onRemove: () => setRules([...rules]..removeAt(i)),
          ),
      ],
    );
  }
}

class _RuleCard extends StatelessWidget {
  const _RuleCard({
    super.key,
    required this.index,
    required this.rule,
    required this.frame,
    required this.length,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final OnionRule rule;
  final int frame;
  final int length;
  final ValueChanged<OnionRule> onChanged;
  final VoidCallback onRemove;

  void _setRelative(bool rel) {
    if (rel == rule.relative) return;
    // Keep pointing at the same frame where possible.
    final value = rel
        ? (rule.value - 1 - frame == 0 ? -1 : rule.value - 1 - frame)
        : math.max(1, frame + 1 + rule.value);
    onChanged(rule.copyWith(relative: rel, value: value));
  }

  @override
  Widget build(BuildContext context) {
    final dark = MacosTheme.of(context).brightness.isDark;
    final style = inspectorTextStyle(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
      decoration: BoxDecoration(
        color: dark ? const Color(0x14FFFFFF) : const Color(0x0A000000),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        children: [
          Row(
            children: [
              InspectorPopup<bool>(
                key: Key('onion.rule.$index.mode'),
                value: rule.relative,
                options: const [(true, 'Relative'), (false, 'Absolute')],
                onChanged: _setRelative,
              ),
              const SizedBox(width: 6),
              NumberField(
                key: Key('onion.rule.$index.value'),
                value: rule.value.toDouble(),
                min: rule.relative ? -999 : 1,
                max: rule.relative ? 999 : math.max(1, length).toDouble(),
                width: 42,
                onChanged: (v) {
                  var n = v.round();
                  if (rule.relative && n == 0) n = rule.value < 0 ? 1 : -1;
                  onChanged(rule.copyWith(value: n));
                },
              ),
              const SizedBox(width: 6),
              // Most of the free space, so it only shrinks when the
              // sidebar is really narrow.
              Flexible(
                flex: 20,
                child: InspectorPopup<bool>(
                  key: Key('onion.rule.$index.layer'),
                  value: rule.above,
                  options: const [(false, 'Below'), (true, 'Above')],
                  onChanged: (v) => onChanged(rule.copyWith(above: v)),
                ),
              ),
              const Spacer(),
              InspectorIconButton(
                key: Key('onion.rule.$index.remove'),
                icon: CupertinoIcons.xmark,
                size: 11,
                tooltip: 'Remove rule',
                onPressed: onRemove,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text('Opacity', style: style.copyWith(color: secondaryLabelColor(context))),
              const SizedBox(width: 8),
              Expanded(
                child: SliderField(
                  fieldKey: Key('onion.rule.$index.opacity'),
                  value: rule.opacity.toDouble(),
                  min: 1,
                  max: 100,
                  suffix: '%',
                  fieldWidth: 36,
                  onChanged: (v) => onChanged(rule.copyWith(opacity: v.round())),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
