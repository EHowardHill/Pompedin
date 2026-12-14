import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:pompedin/app/touch_menu.dart';

void main() {
  final log = <String>[];
  List<PlatformMenuItem> menus() => [
    PlatformMenu(
      label: 'File',
      menus: [
        PlatformMenuItemGroup(
          members: [
            PlatformMenuItem(
              label: 'Save',
              shortcut: const SingleActivator(LogicalKeyboardKey.keyS, meta: true),
              onSelected: () => log.add('save'),
            ),
            const PlatformMenuItem(label: 'Disabled'),
          ],
        ),
        PlatformMenu(
          label: 'Export',
          menus: [PlatformMenuItem(label: 'GIF', onSelected: () => log.add('gif'))],
        ),
      ],
    ),
    const PlatformMenu(
      label: 'Window',
      menus: [PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.minimizeWindow)],
    ),
  ];

  setUp(log.clear);

  test('shortcuts are collected from nested menus and groups', () {
    final map = menuShortcuts(menus());
    expect(map.length, 1);
    map.values.single();
    expect(log, ['save']);
  });

  test('shortcut labels use the Mac symbols in Mac order', () {
    expect(
      shortcutLabel(const SingleActivator(LogicalKeyboardKey.keyS, meta: true, shift: true)),
      '⇧⌘S',
    );
    expect(
      shortcutLabel(const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true, control: true)),
      '⌃⌥←',
    );
    expect(shortcutLabel(const SingleActivator(LogicalKeyboardKey.space)), 'Space');
    expect(shortcutLabel(null), isNull);
  });

  testWidgets('popover drills down, goes back and runs the item', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MacosApp(
        debugShowCheckedModeBanner: false,
        theme: MacosThemeData.light(),
        themeMode: ThemeMode.light,
        home: MacosScaffold(
          children: [
            ContentArea(
              builder: (context, _) => Align(
                alignment: Alignment.topLeft,
                child: TouchMenuButton(menus: menus),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('touchMenu.button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('touchMenu.popover')), findsOneWidget);
    // Only system-provided items: nothing to drill into.
    await tester.tap(find.byKey(const Key('touchMenu.item.Window')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('touchMenu.back')), findsNothing);

    await tester.tap(find.byKey(const Key('touchMenu.item.File')));
    await tester.pumpAndSettle();
    expect(find.text('⌘S'), findsOneWidget);
    await tester.tap(find.byKey(const Key('touchMenu.item.Disabled')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('touchMenu.popover')), findsOneWidget, reason: 'disabled');

    await tester.tap(find.byKey(const Key('touchMenu.item.Export')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('touchMenu.back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('touchMenu.item.Save')), findsOneWidget);

    await tester.tap(find.byKey(const Key('touchMenu.item.Export')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('touchMenu.item.GIF')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('touchMenu.popover')), findsNothing);
    expect(log, ['gif']);
  });
}
