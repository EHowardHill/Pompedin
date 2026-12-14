import 'package:macos_ui/macos_ui.dart';
import 'package:flutter/widgets.dart';

void main() => runApp(
  const MacosApp(
    home: MacosWindow(child: Center(child: Text('ok'))),
  ),
);
