/// Shared chrome for Pompedin's modal panels (alerts, About, Getting
/// Started), styled like macOS alerts / `MacosAlertDialog`.
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Dialog;
import 'package:flutter/services.dart';
import 'package:macos_ui/macos_ui.dart';

/// Asset path of the application icon.
const appIconAsset = 'assets/icon/app-icon.png';

/// The app icon, falling back to a symbol when the asset is unavailable.
class AppIcon extends StatelessWidget {
  const AppIcon({super.key, this.size = 64});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    appIconAsset,
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
    errorBuilder: (context, _, _) => SizedBox(
      width: size,
      height: size,
      child: MacosIcon(CupertinoIcons.paintbrush_fill, size: size * 0.7),
    ),
  );
}

/// A rounded, bordered alert-style panel. [onEscape] / [onEnter] are bound
/// while the panel has focus.
class DialogPanel extends StatelessWidget {
  const DialogPanel({
    super.key,
    required this.child,
    this.width = 300,
    this.padding = const EdgeInsets.fromLTRB(18, 20, 18, 16),
    this.onEscape,
    this.onEnter,
  });

  final Widget child;
  final double width;
  final EdgeInsets padding;
  final VoidCallback? onEscape;
  final VoidCallback? onEnter;

  @override
  Widget build(BuildContext context) {
    final brightness = MacosTheme.brightnessOf(context);
    final radius = BorderRadius.circular(12);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): ?onEscape,
        const SingleActivator(LogicalKeyboardKey.enter): ?onEnter,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): ?onEnter,
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: brightness.resolve(
            CupertinoColors.systemGrey6.color,
            MacosColors.controlBackgroundColor.darkColor,
          ),
          shape: RoundedRectangleBorder(borderRadius: radius),
          child: Container(
            width: width,
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                width: 1,
                color: brightness.resolve(const Color(0x3D000000), const Color(0x26FFFFFF)),
              ),
            ),
            child: DefaultTextStyle(style: MacosTheme.of(context).typography.body, child: child),
          ),
        ),
      ),
    );
  }
}

/// Shows [builder] as a modal panel (alert-style animation, dimmed barrier).
Future<T?> showPanel<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = false,
}) => showMacosAlertDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  builder: builder,
);
