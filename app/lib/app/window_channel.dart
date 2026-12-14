import 'package:flutter/services.dart';
import 'package:macos_window_utils/macos/ns_window_delegate.dart';
import 'package:macos_window_utils/macos_window_utils.dart';

/// Bridge to the native macOS window (close/quit interception, title,
/// edited dot, files opened from Finder). No-ops on other platforms/tests.
class WindowChannel {
  WindowChannel({this.onRequestClose, this.onRequestQuit, this.onOpenFile}) {
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'requestQuit':
          await onRequestQuit?.call();
        case 'openFile':
          await onOpenFile?.call(call.arguments as String);
      }
      return null;
    });
  }

  static const _ch = MethodChannel('pompedin/window');

  Future<void> Function()? onRequestClose;
  Future<void> Function()? onRequestQuit;
  Future<void> Function(String path)? onOpenFile;

  Future<void> _call(String m, [Object? args]) async {
    try {
      await _ch.invokeMethod<void>(m, args);
    } on MissingPluginException {
      // Not running inside the macOS runner (tests).
    } on PlatformException {
      // Ignore: purely cosmetic calls.
    }
  }

  bool _native = false;

  /// Hooks the native window (macOS only): the red close button asks
  /// [onRequestClose] instead of closing immediately.
  Future<void> attach() async {
    try {
      WindowManipulator.addNSWindowDelegate(_CloseDelegate(this));
      await WindowManipulator.preventWindowClosure();
      _native = true;
    } on Object {
      _native = false;
    }
  }

  Future<void> close() async {
    if (_native) {
      await WindowManipulator.closeWindow();
    } else {
      await quit();
    }
  }

  Future<void> quit() => _call('quit');
  Future<void> setDocument(String? path, bool dirty) => _call('setDocument', [path, dirty]);

  Future<List<String>> pendingOpenFiles() async {
    try {
      final r = await _ch.invokeMethod<List<Object?>>('pendingOpenFiles');
      return [
        for (final f in r ?? const [])
          if (f is String) f,
      ];
    } on Object {
      return const [];
    }
  }
}

class _CloseDelegate extends NSWindowDelegate {
  _CloseDelegate(this.owner);
  final WindowChannel owner;

  @override
  void windowShouldClose() {
    owner.onRequestClose?.call();
  }
}
