import 'dart:async';

import 'package:flutter/cupertino.dart';

import '../../core/document/document.dart';
import '../../core/model/project.dart';
import '../../core/util/color.dart';
import '../../editor/editor.dart';
import '../../render/assets.dart';
import 'inspector.dart';
import 'widgets.dart';

/// Stroke/fill, brush size, smoothing, pressure, taper and texture brush settings.
/// Selection-aware: with a canvas selection, colours, toggles, width and
/// texture edit the selected items instead of the brush defaults.
class BrushPage extends StatelessWidget {
  const BrushPage({
    super.key,
    required this.editor,
    required this.brushes,
    required this.callbacks,
  });

  final Editor editor;
  final BrushLibrary brushes;
  final InspectorCallbacks callbacks;

  Document get _doc => editor.doc;
  BrushSettings get _brush => editor.project.brush;

  void _set(BrushSettings b) => _doc.setBrush(b);

  @override
  Widget build(BuildContext context) {
    final b = _brush;
    final sel = callbacks.applySelectionStyle == null ? null : callbacks.selectionStyle?.call();
    void apply(SelectionStyleChange c) => callbacks.applySelectionStyle!(c);

    final strokeOn = sel != null ? (sel.autoStroke ?? true) : b.autoStroke;
    final fillOn = sel != null ? (sel.autoFill ?? true) : b.autoFill;
    final strokeColor = sel?.strokeColor ?? b.strokeColor;
    final fillColor = sel?.fillColor ?? b.fillColor;

    void setStroke(bool v) {
      if (sel != null) {
        apply(SelectionStyleChange(stroke: v, strokeColor: v ? strokeColor : null));
      } else {
        _set(b.copyWith(autoStroke: v));
      }
    }

    void setFill(bool v) {
      if (sel != null) {
        apply(
          SelectionStyleChange(
            fill: v,
            fillColor: v ? fillColor : null,
            stroke: v && !strokeOn ? true : null,
            strokeColor: v && !strokeOn ? strokeColor : null,
          ),
        );
      } else {
        _set(b.copyWith(autoFill: v, autoStroke: v ? true : null));
      }
    }

    void setStrokeColor(Rgba c) => sel != null
        ? apply(SelectionStyleChange(strokeColor: c))
        : _set(b.copyWith(strokeColor: c));
    void setFillColor(Rgba c) =>
        sel != null ? apply(SelectionStyleChange(fillColor: c)) : _set(b.copyWith(fillColor: c));
    void setSize(double v) =>
        sel != null ? apply(SelectionStyleChange(width: v)) : _set(b.copyWith(size: v));

    final texture = sel != null ? sel.texture : b.texture;
    void setTexture(String? t) => sel != null
        ? apply(SelectionStyleChange(setTexture: true, texture: t))
        : _set(b.copyWith(texture: () => t));

    final textureOptions = <(String, String)>[
      ('', 'None'),
      for (final n in brushes.names) (n, BrushLibrary.label(n)),
      if (texture != null && !brushes.names.contains(texture))
        (texture, '${BrushLibrary.label(texture)} (missing)'),
      if (sel != null && sel.textureMixed) ('\u0000mixed', 'Mixed'),
    ];
    final textureValue = sel != null && sel.textureMixed ? '\u0000mixed' : (texture ?? '');

    Widget colorRow({
      required String id,
      required bool on,
      required ValueChanged<bool> onToggle,
      required Rgba color,
      required ValueChanged<Rgba> onColor,
      required bool isFill,
    }) {
      return Row(
        children: [
          InspectorSwitch(key: Key(id), value: on, onChanged: onToggle),
          const SizedBox(width: 10),
          ColorWell(key: Key('$id.color'), color: color, onChanged: onColor),
          const SizedBox(width: 4),
          InspectorIconButton(
            key: Key('$id.pick'),
            icon: CupertinoIcons.eyedropper,
            tooltip: isFill ? 'Pick fill colour' : 'Pick stroke colour',
            onPressed: callbacks.pickColor == null ? null : () => callbacks.pickColor!(isFill),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              color.toHex().toUpperCase(),
              overflow: TextOverflow.fade,
              softWrap: false,
              style: inspectorTextStyle(context, color: secondaryLabelColor(context)),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sel != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              'Editing ${sel.count} selected item${sel.count == 1 ? '' : 's'}',
              key: const Key('brush.selectionBanner'),
              style: inspectorTextStyle(context, color: secondaryLabelColor(context)),
            ),
          ),
        const SectionHeader('Stroke & Fill', first: true),
        LabeledRow(
          label: 'Stroke',
          child: colorRow(
            id: 'brush.stroke',
            on: strokeOn,
            onToggle: setStroke,
            color: strokeColor,
            onColor: setStrokeColor,
            isFill: false,
          ),
        ),
        LabeledRow(
          label: 'Fill',
          child: colorRow(
            id: 'brush.fill',
            on: fillOn,
            onToggle: setFill,
            color: fillColor,
            onColor: setFillColor,
            isFill: true,
          ),
        ),
        const SectionHeader('Brush'),
        LabeledRow(
          label: 'Size',
          child: SliderField(
            fieldKey: const Key('brush.size'),
            value: sel != null ? (sel.width ?? b.size) : b.size,
            min: 1,
            max: 60,
            step: 1,
            decimals: 1,
            onChanged: setSize,
          ),
        ),
        LabeledRow(
          label: 'Smoothing',
          child: SliderField(
            fieldKey: const Key('brush.smooth'),
            value: b.smooth.toDouble(),
            min: 1,
            max: 5,
            onChanged: (v) => _set(b.copyWith(smooth: v.round())),
          ),
        ),
        LabeledRow(
          label: 'Pressure',
          child: InspectorSwitch(
            key: const Key('brush.pressure'),
            value: b.pressure,
            onChanged: (v) => _set(b.copyWith(pressure: v)),
          ),
        ),
        LabeledRow(
          label: 'Taper Start',
          child: InspectorSwitch(
            key: const Key('brush.taperStart'),
            value: b.taperStart,
            onChanged: (v) => _set(b.copyWith(taperStart: v)),
          ),
        ),
        LabeledRow(
          label: 'Taper End',
          child: InspectorSwitch(
            key: const Key('brush.taperEnd'),
            value: b.taperEnd,
            onChanged: (v) => _set(b.copyWith(taperEnd: v)),
          ),
        ),
        const SectionHeader('Texture'),
        LabeledRow(
          label: 'Texture',
          child: Row(
            children: [
              Flexible(
                child: InspectorPopup<String>(
                  key: const Key('brush.texture'),
                  value: textureValue,
                  options: textureOptions,
                  onChanged: (v) {
                    if (v == '\u0000mixed') return;
                    setTexture(v.isEmpty ? null : v);
                  },
                ),
              ),
              const SizedBox(width: 2),
              InspectorIconButton(
                icon: CupertinoIcons.arrow_clockwise,
                tooltip: 'Refresh brushes',
                onPressed: () =>
                    unawaited((callbacks.refreshBrushes ?? () => brushes.load().then((_) {}))()),
              ),
              InspectorIconButton(
                icon: CupertinoIcons.folder,
                tooltip: 'Open brush folder',
                onPressed: callbacks.openBrushFolder,
              ),
            ],
          ),
        ),
        LabeledRow(
          label: 'Spacing',
          child: SliderField(
            value: b.spacing,
            min: 5,
            max: 200,
            suffix: '%',
            onChanged: (v) => _set(b.copyWith(spacing: v)),
          ),
        ),
        LabeledRow(
          label: 'Angle',
          child: SliderField(
            value: b.rotation,
            min: -180,
            max: 180,
            suffix: '°',
            onChanged: (v) => _set(b.copyWith(rotation: v)),
          ),
        ),
        LabeledRow(
          label: 'Rotation jitter',
          child: SliderField(
            value: b.angleJitter,
            min: 0,
            max: 100,
            onChanged: (v) => _set(b.copyWith(angleJitter: v)),
          ),
        ),
        LabeledRow(
          label: 'Position jitter',
          child: SliderField(
            value: b.posJitter,
            min: 0,
            max: 200,
            onChanged: (v) => _set(b.copyWith(posJitter: v)),
          ),
        ),
        LabeledRow(
          label: 'Live preview',
          child: InspectorSwitch(
            key: const Key('brush.liveTexture'),
            value: b.liveTexture,
            onChanged: (v) => _set(b.copyWith(liveTexture: v)),
          ),
        ),
        LabeledRow(
          label: 'Show guide',
          child: InspectorSwitch(
            key: const Key('brush.showGuide'),
            value: b.showGuide,
            onChanged: (v) => _set(b.copyWith(showGuide: v)),
          ),
        ),
      ],
    );
  }
}
