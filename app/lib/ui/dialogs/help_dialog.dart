/// Pompedin documentation sheet (spec §7.2, rewritten for the macOS app).
library;

import '../inspector/widgets.dart' show secondaryLabelColor;

import 'package:flutter/cupertino.dart';
import 'package:macos_ui/macos_ui.dart';

import '../../app/keymap.dart';
import 'getting_started_dialog.dart';

/// One documentation section: a title and paragraphs / bullet lists.
class HelpSection {
  const HelpSection(this.title, this.blocks);
  final String title;

  /// Strings are paragraphs; `List<String>` are bullet lists.
  final List<Object> blocks;
}

const helpSections = <HelpSection>[
  HelpSection('Getting Started', [
    'Pompedin is a frame-by-frame vector animation studio. Every layer holds vector keyframes; '
        'drawing on a frame that has no key creates one automatically, and the drawing holds '
        'until the next key.',
    [
      'The sidebar on the right holds the Inspector above the Layers panel. Layers sizes '
          'itself to its rows; drag the line between them for a height of your own, and drag '
          'it back near the fit (or double-click it) to snap Layers to its rows again. The '
          'sidebar button at the right of the toolbar hides both, leaving the whole window to '
          'the canvas and timeline.',
      'Inspector › Project: canvas size and presets, frame rate, length, film grain and the '
          'soundtrack.',
      'Inspector › Project › Workspace: appearance (System / Light / Dark), canvas background, '
          'tablet smoothing and keyboard shortcuts.',
      'File › Save (⌘S) keeps rolling backups next to your project automatically.',
    ],
  ]),
  HelpSection('Drawing Tools', [
    [
      'Freehand (F) — draws smooth vector strokes. With Pressure on, pen pressure sets the line '
          'width at each point, like Moho; Taper Start / Taper End draw strokes that come to a '
          'point. Size, smoothing and texture brushes live in Inspector › Brush. [ and ] change '
          'the size (hold ⇧ for steps of 5).',
      'Texture brushes stamp their texture as you draw (Inspector › Brush › Live preview); '
          'Show guide adds the thin centre line.',
      'Every point of a stroke keeps its own width, so pressure strokes stay editable paths. '
          'Object › Path › Reset Line Width (⌘⌥L) evens them out.',
      'Eraser (E) — cuts strokes away from the active drawing.',
      'Fill (P) — paint bucket for closed regions.',
      'Line Width (W) — drag a point of a stroke sideways to change the line width there '
          '(right widens, left narrows). With several points selected in Select\'s point mode, '
          'dragging one changes them all. ⌥-click resets a point. Object › Path › Random Line '
          'Width (⌘D) varies the widths of the selected shapes.',
      'Hide Edge (H) — hides or shows individual stroke edges.',
      'Eyedropper (L) — picks a stroke colour. Tap Left ⌥ alone to pick a stroke colour, '
          'Right ⌥ to pick a fill colour.',
      'Stroke and Fill switches decide what new shapes get; turning Fill on also turns Stroke on.',
    ],
  ]),
  HelpSection('Selection & Editing', [
    [
      'Select (G) — click or drag to select shapes. Double-click a shape to edit its points; '
          'Esc leaves point mode. While shapes are selected, Inspector › Brush edits their '
          'colours, width and texture.',
      'Lasso — free-form selection.',
      'Path tools (simplify, smooth, close, reverse), boolean operations on two closed paths, '
          'align / distribute, flip and Select All (⌘A) are in the menu bar.',
      'Transform Layer (M), Rotate Layer and Scale Layer animate whole layers on the transform '
          'track.',
      'Shift+Z switches back to the previous tool. Hold a tool key while you work on the canvas '
          '(or for 2 seconds) and Pompedin returns to the previous tool when you let go.',
      'Inspector › Guides: horizontal / vertical symmetry, grid, safe zones and centre & '
          'thirds guides.',
    ],
  ]),
  HelpSection('Layers & Timeline', [
    [
      'F5 adds a new frame, F6 duplicates the current frame, ⇧F5 deletes it.',
      '← / → step one frame, ⌥← / ⌥→ jump between keyframes, ⇧← / ⇧→ go to the first / last '
          'frame.',
      'Right-click a timeline cell for Toggle Tween, Loop Settings (relative or absolute), '
          'copy / paste and insert / remove frames.',
      'Click, ⇧-click or drag a marquee to select keys; drag them to move. ⌘C, ⌘X and ⌘V '
          'copy, cut and paste keys.',
      'Onion skins (⌘L) show past frames in red and future frames in green: Inspector › Onion, or the bar under the ruler — drag markers to change the '
          'offset and scroll over them to fade.',
      'Layer Settings (double-click a layer or click its gear): name, blend mode, lock, '
          'reference (excluded from export), colour tag and sketch wobble.',
      'Drag layers to reorder them or drop them into folders and switch folders.',
    ],
  ]),
  HelpSection('Camera', [
    'The Camera tool (4) and Inspector › Camera keyframe the position, zoom and rotation of '
        'the output frame. Values between keys are interpolated, and the camera is baked into '
        'every export. Right-click the Camera row in the timeline for key options.',
    'Rotate Workspace (8) only rotates your view of the canvas; it never affects the export.',
  ]),
  HelpSection('Audio Syncing', [
    'Inspector › Project › Soundtrack › Load… imports a track. Its waveform appears under the '
        'ruler, stepping frames plays a short scrub snippet, and playback follows the audio '
        'clock. The volume slider is mixed into MP4 exports.',
    'WAV, MP3 and AAC / M4A are recommended.',
  ]),
  HelpSection('Exporting', [
    [
      'Frame PNG — the current frame at canvas size (transparent if the canvas background is '
          'transparent).',
      'PNG Sequence — one numbered PNG per frame in the chosen range.',
      'Video (MP4) — every frame at canvas size with the soundtrack, encoded with FFmpeg.',
      'Animated GIF — loop, dithering and colour count options.',
      'Spritesheet — frames packed into a grid with configurable columns and padding.',
      'Range & Scale — presets (YouTube 1080p / 4K, Web GIF) compute a scale that fits the '
          'target size; From / To limit the frames.',
    ],
  ]),
  HelpSection('Customizing Shortcuts', [
    'The default shortcuts follow Moho Pro, so Moho users can work from muscle memory. '
        'Open Help › Keyboard Shortcuts…, click a shortcut and press the key or combination you '
        'want. Esc cancels. A combination already used by another command is moved to the new '
        'one. Changes are saved automatically; Reset to Defaults restores the original layout.',
    'Fixed shortcuts that cannot be reassigned: ⌘Z / ⇧⌘Z undo and redo, ⌘C / ⌘X / ⌘V, ⌘S / '
        '⇧⌘S, ⌘A, ⌘0, [ and ], Esc, Return and Delete.',
  ]),
  HelpSection('Keyboard & Mouse', []),
];

const fixedShortcuts = <(String, String)>[
  ('Undo / Redo', '⌘Z / ⇧⌘Z'),
  ('Copy / Cut / Paste', '⌘C / ⌘X / ⌘V'),
  ('Save / Save As', '⌘S / ⇧⌘S'),
  ('Select All', '⌘A'),
  ('Fit to Screen', '⌘0'),
  ('Brush size − / +', '[ / ]  (⇧ for 5)'),
  ('Exit point mode / Deselect', 'Esc'),
  ('Delete selection or keys', '⌫'),
  ('Eyedropper stroke / fill', 'Left ⌥ / Right ⌥ (tap)'),
];

const mouseGestures = <(String, String)>[
  ('Pan', 'Right-drag or pen barrel button'),
  ('Zoom', 'Scroll, ⇧ right-drag, or middle-drag'),
  ('Rotate view', '⌃ right-drag'),
  ('Edit points', 'Double-click a shape'),
  ('Nudge a number field', 'Scroll over it (⇧ doubles the step)'),
];

/// Opens the documentation sheet. The shortcuts table reflects [keymap].
Future<void> showHelp(BuildContext context, {required Keymap keymap}) async {
  final openGettingStarted = await showMacosSheet<bool>(
    context: context,
    barrierDismissible: true,
    builder: (_) => HelpSheet(keymap: keymap),
  );
  if (openGettingStarted == true && context.mounted) await showGettingStarted(context);
}

class HelpSheet extends StatefulWidget {
  const HelpSheet({super.key, required this.keymap});

  final Keymap keymap;

  @override
  State<HelpSheet> createState() => _HelpSheetState();
}

class _HelpSheetState extends State<HelpSheet> {
  final _keys = List.generate(helpSections.length, (_) => GlobalKey());
  final _scroll = ScrollController();
  int _selected = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _jump(int i) {
    setState(() => _selected = i);
    final ctx = _keys[i].currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final theme = MacosTheme.of(context);
    final typo = theme.typography;
    final divider = theme.dividerColor;
    final muted = secondaryLabelColor(context);
    final w = size.width.clamp(0, 900).toDouble();
    final h = size.height * 0.82;
    return MacosSheet(
      insetPadding: EdgeInsets.symmetric(
        horizontal: ((size.width - w) / 2).clamp(16, double.infinity).toDouble(),
        vertical: ((size.height - h) / 2).clamp(16, double.infinity).toDouble(),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 14, 12),
            child: Row(
              children: [
                Text(
                  'Pompedin Documentation',
                  style: typo.title3.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                PushButton(
                  key: const Key('help.gettingStarted'),
                  controlSize: ControlSize.regular,
                  secondary: true,
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Getting Started'),
                ),
                const SizedBox(width: 8),
                PushButton(
                  key: const Key('help.done'),
                  controlSize: ControlSize.regular,
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
          Container(height: 1, color: divider),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 200,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                    children: [
                      for (var i = 0; i < helpSections.length; i++)
                        _IndexItem(
                          key: Key('help.index.$i'),
                          label: '${i + 1}. ${helpSections[i].title}',
                          selected: i == _selected,
                          onTap: () => _jump(i),
                        ),
                    ],
                  ),
                ),
                Container(width: 1, color: divider),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < helpSections.length; i++)
                          _SectionView(
                            key: _keys[i],
                            number: i + 1,
                            section: helpSections[i],
                            extra: i == helpSections.length - 1
                                ? ListenableBuilder(
                                    listenable: widget.keymap,
                                    builder: (context, _) =>
                                        _ShortcutTables(keymap: widget.keymap, muted: muted),
                                  )
                                : null,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IndexItem extends StatelessWidget {
  const _IndexItem({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        margin: const EdgeInsets.only(bottom: 2),
        decoration: BoxDecoration(
          color: selected ? theme.primaryColor : null,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: theme.typography.body.copyWith(
            fontSize: 12.5,
            color: selected ? MacosColors.white : null,
          ),
        ),
      ),
    );
  }
}

class _SectionView extends StatelessWidget {
  const _SectionView({super.key, required this.number, required this.section, this.extra});

  final int number;
  final HelpSection section;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final typo = MacosTheme.of(context).typography;
    final body = typo.body.copyWith(fontSize: 13, height: 1.4);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$number. ${section.title}',
            style: typo.title3.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          for (final block in section.blocks)
            if (block is String)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(block, style: body),
              )
            else if (block is List<String>)
              for (final item in block)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5, left: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('•  ', style: body),
                      Expanded(child: Text(item, style: body)),
                    ],
                  ),
                ),
          ?extra,
        ],
      ),
    );
  }
}

class _ShortcutTables extends StatelessWidget {
  const _ShortcutTables({required this.keymap, required this.muted});

  final Keymap keymap;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final typo = MacosTheme.of(context).typography;
    final divider = MacosTheme.of(context).dividerColor;
    Widget header(String t) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Text(
        t.toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
          color: muted,
        ),
      ),
    );
    Widget row(String label, String keys, {Key? key}) => Container(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: divider.withValues(alpha: 0.4), width: 0.5)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: typo.body)),
          Text(keys, style: typo.body.copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final g in Keymap.groups) ...[
          header(g),
          for (final a in Keymap.actions.where((a) => a.group == g))
            row(a.label, Keymap.pretty(keymap.comboFor(a.id)), key: Key('help.key.${a.id}')),
        ],
        header('Fixed'),
        for (final (label, keys) in fixedShortcuts) row(label, keys),
        header('Mouse & Pen'),
        for (final (label, keys) in mouseGestures) row(label, keys),
      ],
    );
  }
}
