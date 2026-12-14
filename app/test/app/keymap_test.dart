import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/app/keymap.dart';

void main() {
  test('defaults follow Moho Pro', () {
    final k = Keymap();
    final expected = {
      'g': 'tool-select',
      'f': 'tool-brush',
      'e': 'tool-eraser',
      'p': 'tool-fill',
      'h': 'tool-hide-edge',
      'm': 'tool-translate',
      'l': 'eyedropper',
      '4': 'tool-camera',
      '8': 'tool-rotate-view',
      'shift+z': 'tool-previous',
      'space': 'play',
      'arrowleft': 'prev-frame',
      'arrowright': 'next-frame',
      'shift+arrowleft': 'first-frame',
      'shift+arrowright': 'last-frame',
      'alt+arrowleft': 'prev-keyframe',
      'alt+arrowright': 'next-keyframe',
      'f5': 'blank-key',
      'f6': 'dup-key',
      'shift+f5': 'del-key',
      'home': 'reset-view',
      'shift+home': 'fit-screen',
      'cmd+g': 'toggle-grid',
      'cmd+l': 'toggle-onion',
      'cmd+shift+v': 'toggle-safe-zone',
      'cmd+alt+l': 'reset-line-width',
    };
    expected.forEach((combo, id) => expect(k.actionFor(combo), id, reason: combo));
    // Keys Moho uses for tools Pompedin doesn't have stay free.
    for (final c in ['t', 'r', 's', 'z']) {
      expect(k.actionFor(c), isNull, reason: c);
    }
    // Every default is unique and none is reserved.
    final combos = [for (final a in Keymap.actions) ?a.defaultCombo];
    expect(combos.toSet().length, combos.length);
    expect(combos.where(Keymap.reserved.contains), isEmpty);
  });

  test('saved 1.x maps move to the Moho layout but keep real choices', () {
    // Old prefs stored every binding, defaults included.
    final k = Keymap({
      'tool-select': 't',
      'tool-lasso': 'g',
      'tool-zoom': 'z',
      'tool-brush': 'b',
      'play': 'space',
    });
    expect(k.comboFor('tool-select'), 'g');
    expect(k.comboFor('tool-lasso'), isNull);
    expect(k.comboFor('tool-zoom'), isNull);
    expect(k.comboFor('tool-brush'), 'b');
    expect(k.overrides, {'tool-brush': 'b'});
  });

  test('a saved binding takes keys from a new default', () {
    final k = Keymap({'tool-zoom': 'shift+z'});
    expect(k.comboFor('tool-zoom'), 'shift+z');
    expect(k.comboFor('tool-previous'), isNull);
    expect(k.actionFor('shift+z'), 'tool-zoom');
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
