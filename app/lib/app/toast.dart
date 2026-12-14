import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

/// Transient HUD-style messages at the bottom of the canvas.
class ToastController extends ChangeNotifier {
  final List<(int, String)> _items = [];
  int _seq = 0;

  List<(int, String)> get items => List.unmodifiable(_items);

  void show(String message) {
    // Collapse immediate duplicates.
    if (_items.isNotEmpty && _items.last.$2 == message) return;
    final id = ++_seq;
    _items.add((id, message));
    if (_items.length > 3) _items.removeAt(0);
    notifyListeners();
    Timer(const Duration(milliseconds: 2400), () {
      _items.removeWhere((e) => e.$1 == id);
      notifyListeners();
    });
  }
}

class ToastOverlay extends StatelessWidget {
  const ToastOverlay({super.key, required this.controller});

  final ToastController controller;

  @override
  Widget build(BuildContext context) {
    final dark = MacosTheme.brightnessOf(context) == Brightness.dark;
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (id, msg) in controller.items)
                  TweenAnimationBuilder<double>(
                    key: ValueKey(id),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 160),
                    builder: (context, t, child) => Opacity(
                      opacity: t,
                      child: Transform.translate(offset: Offset(0, (1 - t) * 8), child: child),
                    ),
                    child: Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: (dark ? const Color(0xFF2C2C2E) : const Color(0xFF1C1C1E))
                            .withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: const [
                          BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4)),
                        ],
                      ),
                      child: Text(
                        msg,
                        style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 12.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
