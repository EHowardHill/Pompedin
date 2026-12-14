import 'package:flutter/cupertino.dart';

import '../../editor/editor.dart';
import 'widgets.dart';

/// Symmetry axes and canvas guides (grid, safe zones, centre & thirds).
class GuidesPage extends StatelessWidget {
  const GuidesPage({super.key, required this.editor});

  final Editor editor;

  @override
  Widget build(BuildContext context) {
    final doc = editor.doc;
    final p = editor.project;
    final b = p.brush;
    final style = inspectorTextStyle(context, color: secondaryLabelColor(context));

    Widget axisRow({
      required String id,
      required bool on,
      required ValueChanged<bool> onToggle,
      required String axis,
      required double? pos,
      required double centre,
      required ValueChanged<double?> onPos,
    }) {
      return Row(
        children: [
          InspectorSwitch(key: Key('guides.$id'), value: on, onChanged: onToggle),
          const Spacer(),
          Text(axis, style: style),
          const SizedBox(width: 4),
          NumberField(
            key: Key('guides.$id.pos'),
            value: pos ?? centre,
            min: 0,
            max: 99999,
            decimals: 1,
            width: 56,
            onChanged: onPos,
          ),
          SizedBox(
            width: 24,
            child: pos == null
                ? null
                : InspectorIconButton(
                    icon: CupertinoIcons.scope,
                    size: 12,
                    tooltip: 'Centre on canvas',
                    onPressed: () => onPos(null),
                  ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Symmetry', first: true),
        LabeledRow(
          label: 'Horizontal',
          child: axisRow(
            id: 'symH',
            on: b.symmetryH,
            onToggle: (v) => doc.setBrush(b.copyWith(symmetryH: v)),
            axis: 'X',
            pos: b.symmetryHPos,
            centre: p.cx,
            onPos: (v) => doc.setBrush(b.copyWith(symmetryHPos: () => v)),
          ),
        ),
        LabeledRow(
          label: 'Vertical',
          child: axisRow(
            id: 'symV',
            on: b.symmetryV,
            onToggle: (v) => doc.setBrush(b.copyWith(symmetryV: v)),
            axis: 'Y',
            pos: b.symmetryVPos,
            centre: p.cy,
            onPos: (v) => doc.setBrush(b.copyWith(symmetryVPos: () => v)),
          ),
        ),
        const SectionHeader('Canvas Guides'),
        LabeledRow(
          label: 'Grid',
          child: Row(
            children: [
              InspectorSwitch(
                key: const Key('guides.grid'),
                value: b.showGrid,
                onChanged: (v) => doc.setBrush(b.copyWith(showGrid: v)),
              ),
              const Spacer(),
              Text('Size', style: style),
              const SizedBox(width: 4),
              NumberField(
                key: const Key('guides.gridSize'),
                value: b.gridSize.toDouble(),
                min: 4,
                max: 256,
                width: 44,
                suffix: 'px',
                onChanged: (v) => doc.setBrush(b.copyWith(gridSize: v.round())),
              ),
              const SizedBox(width: 24),
            ],
          ),
        ),
        LabeledRow(
          label: 'Safe zones',
          child: InspectorSwitch(
            value: b.showSafeZone,
            onChanged: (v) => doc.setBrush(b.copyWith(showSafeZone: v)),
          ),
        ),
        LabeledRow(
          label: 'Centre & thirds',
          child: InspectorSwitch(
            value: b.showCenter,
            onChanged: (v) => doc.setBrush(b.copyWith(showCenter: v)),
          ),
        ),
        LabeledRow(
          label: 'Opacity',
          child: SliderField(
            value: b.guideOpacity,
            min: 5,
            max: 100,
            suffix: '%',
            onChanged: (v) => doc.setBrush(b.copyWith(guideOpacity: v)),
          ),
        ),
      ],
    );
  }
}
