/// First-launch welcome card (spec §7.3).
library;

import '../inspector/widgets.dart' show secondaryLabelColor;

import 'package:flutter/cupertino.dart';
import 'package:macos_ui/macos_ui.dart';

import '../../app/touch.dart';

import 'dialog_panel.dart';

/// Steps for touch screens (iPad).
const gettingStartedTouchSteps = [
  'Pick the Brush and draw with Apple Pencil or your finger',
  'Tap Duplicate Frame in the timeline, then draw on the copy',
  'Tap ▶ to play your frames',
  'Pinch to zoom, twist to rotate; tap with two fingers to undo, three to redo',
  'Save from the ☰ menu — projects appear in Files › On My iPad › Pompedin',
];

List<String> get _steps => isTouchPlatform ? gettingStartedTouchSteps : gettingStartedSteps;

const gettingStartedSteps = [
  'Pick the Brush (F) and draw on the canvas',
  'Press F6 to duplicate the frame, then edit the copy',
  'Press Space to play your frames',
  'Save with ⌘S — rolling backups are kept next to your project automatically',
];

/// Shows the welcome card. Completes when it is dismissed (Start Drawing,
/// Esc, Enter or a click outside); the caller should then record that the
/// user has been onboarded.
Future<void> showGettingStarted(BuildContext context) => showPanel<void>(
  context,
  barrierDismissible: true,
  builder: (ctx) => const _GettingStartedCard(),
);

class _GettingStartedCard extends StatelessWidget {
  const _GettingStartedCard();

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final typo = theme.typography;
    final muted = secondaryLabelColor(context);
    void close() => Navigator.of(context).pop();
    return DialogPanel(
      width: 400,
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      onEscape: close,
      onEnter: close,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppIcon(size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Welcome to Pompedin',
                  style: typo.title2.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'A frame-by-frame vector animation studio. Here is the 30-second path to your '
            'first animation:',
            style: typo.body,
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < _steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 18,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: theme.primaryColor, shape: BoxShape.circle),
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: MacosColors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_steps[i], style: typo.body)),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Text(
            isTouchPlatform
                ? '☰ › Help › Getting Started re-opens this card. With a keyboard attached, '
                      'Help › Keyboard Shortcuts lists every shortcut.'
                : 'Help › Pompedin Help re-opens this card, and Help › Keyboard Shortcuts lists and '
                      'remaps every shortcut.',
            style: typo.caption1.copyWith(color: muted),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: PushButton(
              key: const Key('gettingStarted.start'),
              controlSize: ControlSize.large,
              onPressed: close,
              child: const Text('Start Drawing'),
            ),
          ),
        ],
      ),
    );
  }
}
