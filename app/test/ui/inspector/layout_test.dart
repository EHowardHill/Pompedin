import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:pompedin/ui/inspector/widgets.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MacosApp(
      home: MacosWindow(
        child: Center(child: SizedBox(width: 280, child: child)),
      ),
    ),
  );

  testWidgets('slider rows line up with and without a unit', (tester) async {
    await pump(
      tester,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LabeledRow(
            label: 'Size',
            child: SliderField(key: const Key('a'), value: 4, min: 1, max: 100, onChanged: (_) {}),
          ),
          LabeledRow(
            label: 'Spacing',
            child: SliderField(
              key: const Key('b'),
              value: 50,
              min: 1,
              max: 100,
              suffix: '%',
              onChanged: (_) {},
            ),
          ),
        ],
      ),
    );
    Rect slider(String k) =>
        tester.getRect(find.descendant(of: find.byKey(Key(k)), matching: find.byType(MacosSlider)));
    Rect field(String k) => tester.getRect(
      find.descendant(of: find.byKey(Key(k)), matching: find.byType(MacosTextField)),
    );
    expect(slider('a').right, slider('b').right);
    expect(field('a').left, field('b').left);
    expect(field('a').right, field('b').right);
  });

  testWidgets('a button grid gives every button the same width', (tester) async {
    await pump(
      tester,
      ButtonGrid(
        children: [
          InspectorPushButton(key: const Key('1'), label: 'Set Key', onPressed: () {}),
          InspectorPushButton(key: const Key('2'), label: 'Delete Key', onPressed: () {}),
          InspectorPushButton(key: const Key('3'), label: 'Reset', onPressed: () {}),
        ],
      ),
    );
    final w = [
      for (final k in ['1', '2', '3']) tester.getSize(find.byKey(Key(k))).width,
    ];
    expect(w[0], w[1]);
    expect(w[0], w[2]);
    expect(
      tester.getTopLeft(find.byKey(const Key('3'))).dx,
      tester.getTopLeft(find.byKey(const Key('1'))).dx,
    );
  });
}
