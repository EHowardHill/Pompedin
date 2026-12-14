/// Confirmation and "unsaved changes" alerts.
library;

import 'package:flutter/cupertino.dart';
import 'package:macos_ui/macos_ui.dart';

import 'dialog_panel.dart';

/// Result of [askUnsaved].
enum UnsavedChoice { save, discard, cancel }

/// Shows a macOS alert and resolves true when [confirmLabel] is chosen.
/// Esc / Cancel resolve false. [destructive] colours the confirm button red.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = 'OK',
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async {
  final r = await showPanel<bool>(
    context,
    builder: (ctx) => AlertPanel(
      title: title,
      message: message,
      onEscape: () => Navigator.of(ctx).pop(false),
      onEnter: () => Navigator.of(ctx).pop(true),
      buttons: [
        PushButton(
          key: const Key('confirm.cancel'),
          controlSize: ControlSize.large,
          secondary: true,
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(cancelLabel),
        ),
        PushButton(
          key: const Key('confirm.ok'),
          controlSize: ControlSize.large,
          color: destructive ? MacosColors.systemRedColor.resolveFrom(ctx) : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Asks whether to save before closing (spec §1.6 "Unsaved close").
/// [untitled] uses the "never saved" wording.
Future<UnsavedChoice> askUnsaved(BuildContext context, {bool untitled = false}) async {
  final r = await showPanel<UnsavedChoice>(
    context,
    builder: (ctx) {
      void pop(UnsavedChoice c) => Navigator.of(ctx).pop(c);
      return AlertPanel(
        title: untitled ? 'Unsaved File' : 'Unsaved Changes',
        message: untitled
            ? 'You haven’t saved your file yet. Are you sure you want to close and lose your work?'
            : 'You have unsaved changes. Do you want to save before closing?',
        onEscape: () => pop(UnsavedChoice.cancel),
        onEnter: () => pop(UnsavedChoice.save),
        vertical: true,
        buttons: [
          PushButton(
            key: const Key('unsaved.save'),
            controlSize: ControlSize.large,
            onPressed: () => pop(UnsavedChoice.save),
            child: Text(untitled ? 'Save…' : 'Save'),
          ),
          PushButton(
            key: const Key('unsaved.discard'),
            controlSize: ControlSize.large,
            secondary: true,
            onPressed: () => pop(UnsavedChoice.discard),
            child: const Text('Don’t Save'),
          ),
          PushButton(
            key: const Key('unsaved.cancel'),
            controlSize: ControlSize.large,
            secondary: true,
            onPressed: () => pop(UnsavedChoice.cancel),
            child: const Text('Cancel'),
          ),
        ],
      );
    },
  );
  return r ?? UnsavedChoice.cancel;
}

/// macOS-style alert body: icon, bold title, message and buttons
/// (side by side for two, stacked otherwise or when [vertical]).
class AlertPanel extends StatelessWidget {
  const AlertPanel({
    super.key,
    required this.title,
    this.message,
    required this.buttons,
    this.content,
    this.vertical = false,
    this.onEscape,
    this.onEnter,
  });

  final String title;
  final String? message;
  final List<Widget> buttons;

  /// Extra widget (e.g. a text field) between the message and the buttons.
  final Widget? content;
  final bool vertical;
  final VoidCallback? onEscape;
  final VoidCallback? onEnter;

  @override
  Widget build(BuildContext context) {
    final typo = MacosTheme.of(context).typography;
    final stacked = vertical || buttons.length > 2;
    return DialogPanel(
      width: 280,
      onEscape: onEscape,
      onEnter: onEnter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppIcon(size: 56),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: typo.headline.copyWith(fontWeight: FontWeight.w700),
          ),
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message!, textAlign: TextAlign.center, style: typo.subheadline),
          ],
          if (content != null) ...[const SizedBox(height: 14), content!],
          const SizedBox(height: 18),
          if (stacked)
            for (var i = 0; i < buttons.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: buttons[i]),
            ]
          else
            Row(
              children: [
                for (var i = 0; i < buttons.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: buttons[i]),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

/// Asks for a line of text (e.g. a file name). Resolves null on Cancel/Esc.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String? message,
  String initial = '',
  String confirmLabel = 'OK',
}) async {
  final field = TextEditingController(text: initial);
  final focus = FocusNode(debugLabel: 'askText');
  var focused = false;
  try {
    return await showPanel<String>(
      context,
      builder: (ctx) {
        void submit() {
          final v = field.text.trim();
          if (v.isNotEmpty) Navigator.of(ctx).pop(v);
        }

        // Focus once the panel is on screen rather than with `autofocus`:
        // on iOS an autofocused field inside the alert never gets the
        // keyboard and swallows taps.
        if (!focused) {
          focused = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            focus.requestFocus();
            field.selection = TextSelection(baseOffset: 0, extentOffset: field.text.length);
          });
        }
        return AlertPanel(
          title: title,
          message: message,
          onEscape: () => Navigator.of(ctx).pop(),
          content: MacosTextField(
            key: const Key('askText.field'),
            controller: field,
            focusNode: focus,
            onSubmitted: (_) => submit(),
          ),
          buttons: [
            PushButton(
              key: const Key('askText.cancel'),
              controlSize: ControlSize.large,
              secondary: true,
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            PushButton(
              key: const Key('askText.ok'),
              controlSize: ControlSize.large,
              onPressed: submit,
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    );
  } finally {
    field.dispose();
    focus.dispose();
  }
}
