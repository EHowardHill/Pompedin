import 'dart:io';

import 'package:flutter/widgets.dart';

/// Touch-first platform (iPad). Tests can override it.
bool get isTouchPlatform => debugTouchPlatformOverride ?? Platform.isIOS;

/// Forces [isTouchPlatform] in tests; null uses the real platform.
bool? debugTouchPlatformOverride;

/// Scales the whole (desktop-density) UI up on touch screens so controls
/// reach comfortable finger sizes, keeping text and layout proportions.
class TouchScale extends StatelessWidget {
  const TouchScale({super.key, required this.child, this.scale});

  final Widget child;

  /// Defaults to 1.18 on touch platforms (about iPadOS text sizes) and 1
  /// elsewhere.
  final double? scale;

  @override
  Widget build(BuildContext context) {
    final s = scale ?? (isTouchPlatform ? 1.18 : 1.0);
    if (s == 1) return child;
    final mq = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth / s, box.maxHeight / s);
        return FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: size,
            child: MediaQuery(
              data: mq.copyWith(
                size: size,
                padding: mq.padding / s,
                viewPadding: mq.viewPadding / s,
                viewInsets: mq.viewInsets / s,
                devicePixelRatio: mq.devicePixelRatio * s,
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
