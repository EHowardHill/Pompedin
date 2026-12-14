import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/main.dart';
import 'package:pompedin/services/preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('app boots clean', (tester) async {
    SharedPreferences.setMockInitialValues({'pompedin.onboarded': true});
    final prefs = await Preferences.load();
    final dir = Directory.systemTemp.createTempSync('pomp');
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpWidget(
      PompedinApp(prefs: prefs, supportDir: dir.path, withAudio: false, attachWindow: false),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final state = tester.state<PompedinAppState>(find.byType(PompedinApp));
    expect(state.controller.doc.dirty, isFalse);
    expect(tester.takeException(), isNull);
  });
}
