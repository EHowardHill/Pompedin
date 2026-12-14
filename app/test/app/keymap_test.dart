import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/app/keymap.dart';

void main() {
  test('defaults match Pompedin 1.x', () {
    final k = Keymap();
    expect(k.comboFor('tool-brush'), 'f');
    expect(k.comboFor('del-key'), 'shift+f5');
    expect(k.actionFor('space'), 'play');
    expect(k.actionFor('cmd+g'), 'toggle-grid');
  });

  test('binding clears conflicts and rejects reserved combos', () {
    final k = Keymap();
    expect(k.bind('tool-brush', 'e'), isNull);
    expect(k.comboFor('tool-brush'), 'e');
    expect(k.comboFor('tool-eraser'), isNull);
    expect(k.actionFor('e'), 'tool-brush');
    expect(k.bind('tool-brush', 'cmd+z'), contains('reserved'));
    expect(k.comboFor('tool-brush'), 'e');
  });

  test('overrides load and reset restores defaults', () {
    final k = Keymap({'play': 'k', 'unknown': 'x'});
    expect(k.comboFor('play'), 'k');
    expect(k.actionFor('space'), isNull);
    k.reset();
    expect(k.comboFor('play'), 'space');
  });

  test('combo strings and pretty labels', () {
    expect(Keymap.comboOf(LogicalKeyboardKey.keyF), 'f');
    expect(Keymap.comboOf(LogicalKeyboardKey.f5, shift: true), 'shift+f5');
    expect(Keymap.comboOf(LogicalKeyboardKey.keyG, cmd: true), 'cmd+g');
    expect(Keymap.comboOf(LogicalKeyboardKey.shiftLeft, shift: true), isNull);
    expect(Keymap.comboOf(LogicalKeyboardKey.arrowLeft), 'arrowleft');
    expect(Keymap.pretty('cmd+shift+s'), '⌘⇧S');
    expect(Keymap.pretty('arrowleft'), '←');
    expect(Keymap.pretty(null), '—');
  });
}
