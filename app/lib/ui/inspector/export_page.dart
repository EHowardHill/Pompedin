import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../editor/editor.dart';
import 'inspector.dart';
import 'widgets.dart';

/// Standard scale choices (a preset-computed scale is appended when it is
/// not one of these).
const exportScaleChoices = [0.25, 0.5, 0.75, 1.0, 1.5, 2.0];

/// Export page settings. Held by the inspector so they survive tab
/// switches; deliberately not saved in the project.
class ExportPageModel {
  ExportPreset preset = ExportPreset.canvas;

  /// 1-based UI range; [to1] null = last frame.
  int from1 = 1;
  int? to1;
  double scale = 1;
  bool gifLoop = true;
  bool gifDither = false;
  int gifColors = 256;
  int sheetCols = 8;
  int sheetPad = 0;
  int? _lastLength;

  /// `syncExportRange` (spec §4.1) plus "follow the end while it was the
  /// last frame" when the project length changes.
  void sync(int length) {
    final t = to1;
    if (t != null && _lastLength != null && t == _lastLength && length != _lastLength) {
      to1 = length;
    }
    if (to1 != null && (to1! > length || to1! < 1)) to1 = length;
    if (from1 > length || from1 < 1) from1 = 1;
    _lastLength = length;
  }

  /// Applies a preset (spec §4.7): resets the range and computes the scale.
  void applyPreset(ExportPreset p, int width, int height, int length) {
    preset = p;
    from1 = 1;
    to1 = length;
    scale = p.scaleFor(width, height);
    if (p.gifColors != null) gifColors = p.gifColors!;
    if (p.gifDither != null) gifDither = p.gifDither!;
  }

  /// 0-based inclusive range, swapped when reversed.
  (int, int) range(int length) {
    final max = math.max(1, length);
    var from = (from1 - 1).clamp(0, max - 1);
    var to = ((to1 ?? max) - 1).clamp(0, max - 1);
    if (from > to) (from, to) = (to, from);
    return (from, to);
  }

  List<double> get scaleOptions => [
    ...exportScaleChoices,
    if (!exportScaleChoices.contains(scale)) scale,
  ];

  ExportRequest request(ExportKind kind, {required int frame, required int length, int fps = 12}) {
    final gif = GifOptions.forFps(fps, loop: gifLoop, dither: gifDither, colors: gifColors);
    final sheet = SpritesheetOptions(cols: sheetCols, pad: sheetPad);
    switch (kind) {
      case ExportKind.framePng:
        return ExportRequest(
          kind: kind,
          from: frame,
          to: frame,
          gif: gif,
          sheet: sheet,
          preset: preset,
        );
      case ExportKind.mp4:
        return ExportRequest(
          kind: kind,
          from: 0,
          to: math.max(1, length) - 1,
          gif: gif,
          sheet: sheet,
          preset: preset,
        );
      case ExportKind.pngSequence || ExportKind.gif || ExportKind.spritesheet:
        final (from, to) = range(length);
        return ExportRequest(
          kind: kind,
          from: from,
          to: to,
          scale: scale,
          gif: gif,
          sheet: sheet,
          preset: preset,
        );
    }
  }
}

/// Range & scale presets, GIF and spritesheet options, and export buttons.
class ExportPage extends StatefulWidget {
  const ExportPage({super.key, required this.editor, required this.callbacks, required this.model});

  final Editor editor;
  final InspectorCallbacks callbacks;
  final ExportPageModel model;

  @override
  State<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends State<ExportPage> {
  ExportPageModel get m => widget.model;

  void _edit(VoidCallback f) => setState(f);

  void _export(ExportKind kind) {
    final p = widget.editor.project;
    widget.callbacks.export?.call(
      m.request(kind, frame: widget.editor.doc.frame, length: p.length, fps: p.fps),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.editor.project;
    m.sync(p.length);
    final muted = inspectorTextStyle(context, color: secondaryLabelColor(context));
    final (from, to) = m.range(p.length);
    final outW = math.max(1, (p.width * m.scale).round());
    final outH = math.max(1, (p.height * m.scale).round());
    final enabled = widget.callbacks.export != null;

    Widget exportButton(ExportKind kind, {bool primary = false}) => InspectorPushButton(
      key: Key('export.${kind.name}'),
      label: kind.label,
      primary: primary,
      onPressed: enabled ? () => _export(kind) : null,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Range & Scale', first: true),
        LabeledRow(
          label: 'Preset',
          child: InspectorPopup<ExportPreset>(
            key: const Key('export.preset'),
            value: m.preset,
            options: [for (final e in ExportPreset.values) (e, e.label)],
            onChanged: (v) {
              _edit(() => m.applyPreset(v, p.width, p.height, p.length));
              widget.callbacks.toast?.call(v.toast(p.width, p.height));
            },
          ),
        ),
        LabeledRow(
          label: 'Frames',
          child: Row(
            children: [
              NumberField(
                key: const Key('export.from'),
                value: m.from1.toDouble(),
                min: 1,
                max: p.length.toDouble(),
                width: 46,
                onChanged: (v) => _edit(() => m.from1 = v.round()),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text('to', style: muted),
              ),
              NumberField(
                key: const Key('export.to'),
                value: (m.to1 ?? p.length).toDouble(),
                min: 1,
                max: p.length.toDouble(),
                width: 46,
                onChanged: (v) => _edit(() => m.to1 = v.round()),
              ),
            ],
          ),
        ),
        LabeledRow(
          label: 'Scale',
          child: InspectorPopup<double>(
            key: const Key('export.scale'),
            value: m.scale,
            options: [for (final s in m.scaleOptions) (s, ExportPreset.scaleLabel(s))],
            onChanged: (v) => _edit(() => m.scale = v),
          ),
        ),
        LabeledRow(
          label: 'Output',
          child: Text(
            '$outW × $outH px · ${to - from + 1} frame${to == from ? '' : 's'}',
            key: const Key('export.output'),
            style: muted,
          ),
        ),
        const SectionHeader('Export'),
        ButtonGrid(columns: 1, children: [exportButton(ExportKind.mp4, primary: true)]),
        const SizedBox(height: 6),
        ButtonGrid(
          children: [exportButton(ExportKind.framePng), exportButton(ExportKind.pngSequence)],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Frame PNG uses the current frame at canvas size; video always renders every '
            'frame at canvas size with the soundtrack.',
            style: muted.copyWith(fontSize: 10.5),
          ),
        ),
        const SectionHeader('Animated GIF'),
        LabeledRow(
          label: 'Loop',
          child: InspectorSwitch(
            key: const Key('export.gifLoop'),
            value: m.gifLoop,
            onChanged: (v) => _edit(() => m.gifLoop = v),
          ),
        ),
        LabeledRow(
          label: 'Dither',
          child: InspectorSwitch(
            key: const Key('export.gifDither'),
            value: m.gifDither,
            onChanged: (v) => _edit(() => m.gifDither = v),
          ),
        ),
        LabeledRow(
          label: 'Colours',
          child: InspectorPopup<int>(
            key: const Key('export.gifColors'),
            value: m.gifColors,
            options: [for (final c in gifColorChoices) (c, '$c')],
            onChanged: (v) => _edit(() => m.gifColors = v),
          ),
        ),
        LabeledRow(
          label: '',
          child: ButtonGrid(columns: 1, children: [exportButton(ExportKind.gif)]),
        ),
        const SectionHeader('Spritesheet'),
        LabeledRow(
          label: 'Columns',
          child: NumberField(
            key: const Key('export.sheetCols'),
            value: m.sheetCols.toDouble(),
            min: 1,
            max: 100,
            width: 46,
            onChanged: (v) => _edit(() => m.sheetCols = v.round()),
          ),
        ),
        LabeledRow(
          label: 'Padding',
          child: NumberField(
            key: const Key('export.sheetPad'),
            value: m.sheetPad.toDouble(),
            min: 0,
            max: 32,
            width: 46,
            suffix: 'px',
            onChanged: (v) => _edit(() => m.sheetPad = v.round()),
          ),
        ),
        LabeledRow(
          label: '',
          child: ButtonGrid(columns: 1, children: [exportButton(ExportKind.spritesheet)]),
        ),
      ],
    );
  }
}
