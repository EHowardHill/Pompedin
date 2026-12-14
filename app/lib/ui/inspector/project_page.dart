import 'package:flutter/cupertino.dart';

import '../../editor/editor.dart';
import 'inspector.dart';
import 'widgets.dart';

/// Canvas size presets offered by the Project page (`null` = Custom).
const canvasPresets = <(String?, String)>[
  (null, 'Custom'),
  ('320x240', '320 × 240 (QVGA)'),
  ('640x480', '640 × 480 (VGA)'),
  ('800x600', '800 × 600 (SVGA)'),
  ('1280x720', '1280 × 720 (HD)'),
  ('1920x1080', '1920 × 1080 (Full HD)'),
];

/// Canvas, timing, grain, soundtrack and workspace preferences.
class ProjectPage extends StatelessWidget {
  const ProjectPage({
    super.key,
    required this.editor,
    required this.callbacks,
    required this.theme,
    required this.onTheme,
  });

  final Editor editor;
  final InspectorCallbacks callbacks;
  final String theme;
  final ValueChanged<String> onTheme;

  void _setPrefs(WorkspacePrefs p) {
    editor.prefs = p;
    callbacks.onPrefsChanged?.call(p);
  }

  String _audioLabel() {
    final asset = editor.project.audio;
    if (asset == null) return 'No audio';
    final name = asset.name.isEmpty ? 'Soundtrack' : asset.name;
    final a = editor.audio;
    if (a != null && a.loaded) return '$name (${a.duration.toStringAsFixed(1)}s)';
    return name;
  }

  @override
  Widget build(BuildContext context) {
    final doc = editor.doc;
    final p = editor.project;
    final b = p.brush;
    final prefs = editor.prefs;
    final muted = inspectorTextStyle(context, color: secondaryLabelColor(context));
    final presetKey = '${p.width}x${p.height}';
    final preset = canvasPresets.any((e) => e.$1 == presetKey) ? presetKey : null;
    final hasAudio = p.audio != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Canvas', first: true),
        LabeledRow(
          label: 'Size',
          child: Row(
            children: [
              NumberField(
                key: const Key('project.width'),
                value: p.width.toDouble(),
                min: 1,
                max: 16384,
                width: 54,
                onChanged: (v) => doc.setCanvasSize(v.round(), p.height),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text('×', style: muted),
              ),
              NumberField(
                key: const Key('project.height'),
                value: p.height.toDouble(),
                min: 1,
                max: 16384,
                width: 54,
                onChanged: (v) => doc.setCanvasSize(p.width, v.round()),
              ),
            ],
          ),
        ),
        LabeledRow(
          label: 'Preset',
          child: InspectorPopup<String?>(
            key: const Key('project.preset'),
            value: preset,
            options: canvasPresets,
            onChanged: (v) {
              if (v == null) return;
              final parts = v.split('x');
              doc.setCanvasSize(int.parse(parts[0]), int.parse(parts[1]));
            },
          ),
        ),
        const SectionHeader('Timing'),
        LabeledRow(
          label: 'Frame rate',
          child: NumberField(
            key: const Key('project.fps'),
            value: p.fps.toDouble(),
            min: 1,
            max: 60,
            width: 54,
            suffix: 'fps',
            onChanged: (v) => doc.setTiming(fps: v.round()),
          ),
        ),
        LabeledRow(
          label: 'Length',
          child: NumberField(
            key: const Key('project.length'),
            value: p.length.toDouble(),
            min: 1,
            max: 9999,
            width: 54,
            suffix: 'frames',
            onChanged: (v) => doc.setTiming(length: v.round()),
          ),
        ),
        const SectionHeader('Effects'),
        LabeledRow(
          label: 'Film grain',
          child: InspectorSwitch(
            key: const Key('project.grain'),
            value: b.grain,
            onChanged: (v) => doc.setBrush(b.copyWith(grain: v)),
          ),
        ),
        LabeledRow(
          label: 'Amount',
          enabled: b.grain,
          child: SliderField(
            value: b.grainAmount,
            min: 1,
            max: 100,
            enabled: b.grain,
            onChanged: (v) => doc.setBrush(b.copyWith(grainAmount: v)),
          ),
        ),
        const SectionHeader('Soundtrack'),
        LabeledRow(
          label: 'Track',
          child: Text(
            _audioLabel(),
            key: const Key('project.audioLabel'),
            overflow: TextOverflow.ellipsis,
            style: hasAudio ? inspectorTextStyle(context) : muted,
          ),
        ),
        LabeledRow(
          label: '',
          child: Wrap(
            spacing: 6,
            children: [
              InspectorPushButton(label: 'Load…', onPressed: callbacks.loadAudio),
              InspectorPushButton(
                label: 'Remove',
                onPressed: hasAudio ? callbacks.removeAudio : null,
              ),
            ],
          ),
        ),
        LabeledRow(
          label: 'Volume',
          child: SliderField(
            key: const Key('project.volume'),
            value: (p.audioVolume * 100).roundToDouble(),
            min: 0,
            max: 100,
            suffix: '%',
            onChanged: (v) {
              doc.setAudioVolume(v / 100);
              editor.audio?.volume = v / 100;
            },
          ),
        ),
        const SectionHeader('Workspace'),
        LabeledRow(
          label: 'Background',
          child: Row(
            children: [
              ColorWell(
                key: const Key('project.background'),
                color: prefs.canvasBackground,
                enabled: !prefs.transparentBackground,
                onChanged: (c) => _setPrefs(prefs.copyWith(canvasBackground: c)),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: LabeledCheckbox(
                  key: const Key('project.transparent'),
                  label: 'Transparent',
                  value: prefs.transparentBackground,
                  onChanged: (v) => _setPrefs(prefs.copyWith(transparentBackground: v)),
                ),
              ),
            ],
          ),
        ),
        LabeledRow(
          label: 'Tablet',
          child: InspectorPopup<bool>(
            key: const Key('project.tablet'),
            value: prefs.legacyTablet,
            options: const [(false, 'Standard'), (true, 'Smoothed (legacy tablets)')],
            onChanged: (v) {
              _setPrefs(prefs.copyWith(legacyTablet: v));
              callbacks.toast?.call('Tablet mode set to ${v ? 'Smoothed' : 'Standard'}');
            },
          ),
        ),
        LabeledRow(
          label: 'Appearance',
          child: InspectorPopup<String>(
            key: const Key('project.theme'),
            value: theme,
            options: const [('system', 'System'), ('light', 'Light'), ('dark', 'Dark')],
            onChanged: onTheme,
          ),
        ),
        if (callbacks.editShortcuts != null)
          LabeledRow(
            label: 'Keyboard',
            child: InspectorPushButton(label: 'Shortcuts…', onPressed: callbacks.editShortcuts),
          ),
      ],
    );
  }
}
