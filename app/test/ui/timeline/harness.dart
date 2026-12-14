import 'dart:collection';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:pompedin/core/document/document.dart';
import 'package:pompedin/core/model/drawing.dart';
import 'package:pompedin/core/model/layer.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/editor/editor.dart';

/// Two layers: "Ink" (top, keys at 0 and 3) and "Paper" (keys at 10).
/// Timeline rows: 0 camera, 1 Ink draw, 2 Ink transform, 3 Paper draw,
/// 4 Paper transform.
Editor makeEditor() {
  final ink = DrawLayer(
    id: 1,
    name: 'Ink',
    z: 1,
    frames: SplayTreeMap.of({0: Drawing.empty, 3: Drawing.empty}),
  );
  final paper = DrawLayer(id: 2, name: 'Paper', z: 0, frames: SplayTreeMap.of({10: Drawing.empty}));
  final doc = Document(Project(layers: [ink, paper], nextId: 3));
  doc.setActive(1);
  return Editor(doc: doc);
}

Widget host(Widget child, {Brightness brightness = Brightness.light}) => MacosApp(
  debugShowCheckedModeBanner: false,
  theme: brightness == Brightness.light ? MacosThemeData.light() : MacosThemeData.dark(),
  darkTheme: MacosThemeData.dark(),
  themeMode: brightness == Brightness.light ? ThemeMode.light : ThemeMode.dark,
  home: child,
);

Future<void> setSurface(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> mouseClick(WidgetTester tester, Offset at, {int buttons = kPrimaryMouseButton}) async {
  final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse, buttons: buttons);
  await g.up();
  await tester.pump();
}

Future<void> mouseDrag(WidgetTester tester, Offset from, Offset to) async {
  final g = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump();
  const steps = 6;
  for (var i = 1; i <= steps; i++) {
    await g.moveTo(Offset.lerp(from, to, i / steps)!);
    await tester.pump();
  }
  await g.up();
  await tester.pump();
}
