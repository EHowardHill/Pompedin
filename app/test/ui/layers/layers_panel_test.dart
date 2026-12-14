import 'package:flutter/widgets.dart' hide BlendMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/model/layer.dart';
import 'package:pompedin/core/model/tree.dart';
import 'package:pompedin/editor/editor.dart';
import 'package:pompedin/ui/layers/layer_settings_dialog.dart';
import 'package:pompedin/ui/layers/layers_panel.dart';

import '../timeline/harness.dart';

void main() {
  late Editor ed;
  var imported = 0;

  Future<void> pumpPanel(WidgetTester tester) async {
    await setSurface(tester, const Size(1000, 800));
    ed = makeEditor();
    imported = 0;
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 700,
            child: LayersPanel(editor: ed, onImportImage: () => imported++),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Offset rowAt(WidgetTester tester, int id, {double frac = 0.5}) {
    final r = tester.getRect(find.byKey(ValueKey('layer-row-$id')));
    return Offset(r.left + 60, r.top + r.height * frac);
  }

  testWidgets('lists the tree top-first', (tester) async {
    await pumpPanel(tester);
    expect(find.text('Ink'), findsOneWidget);
    expect(find.text('Paper'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Ink')).dy,
      lessThan(tester.getTopLeft(find.text('Paper')).dy),
    );
  });

  testWidgets('clicking a row selects it', (tester) async {
    await pumpPanel(tester);
    await mouseClick(tester, rowAt(tester, 2));
    expect(ed.doc.activeId, 2);
  });

  testWidgets('visibility toggle', (tester) async {
    await pumpPanel(tester);
    await tester.tap(find.byKey(const ValueKey('layer-vis-2')));
    await tester.pump();
    expect(ed.doc.project.byId(2)!.visible, isFalse);
    // The row is not selected by pressing the eye.
    expect(ed.doc.activeId, 1);
  });

  testWidgets('switch children pick the switch child instead of toggling', (tester) async {
    await pumpPanel(tester);
    final doc = ed.doc;
    final sw = doc.addFolder(switcher: true);
    doc.moveNode(1, sw.id, 0);
    doc.moveNode(2, sw.id, 0);
    await tester.pump();
    final pick = doc.project.switchChild(doc.project.byId(sw.id)! as FolderNode, 0);
    final other = pick == 1 ? 2 : 1;
    await tester.tap(find.byKey(ValueKey('layer-vis-$other')));
    await tester.pump();
    expect(doc.project.switchChild(doc.project.byId(sw.id)! as FolderNode, 0), other);
    expect(doc.project.byId(other)!.visible, isTrue);
  });

  testWidgets('toolbar: new layer, folder, duplicate, delete, import', (tester) async {
    await pumpPanel(tester);
    final doc = ed.doc;
    await tester.tap(find.byKey(const ValueKey('layers-new')));
    await tester.pump();
    expect(doc.project.drawables.length, 3);
    expect(find.text('Layer 3'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('layers-duplicate')));
    await tester.pump();
    expect(find.text('Layer 3 copy'), findsOneWidget);
    expect(doc.project.drawables.length, 4);

    await tester.tap(find.byKey(const ValueKey('layers-delete')));
    await tester.pump();
    expect(find.text('Layer 3 copy'), findsNothing);
    expect(doc.project.drawables.length, 3);

    await tester.tap(find.byKey(const ValueKey('layers-folder')));
    await tester.pump();
    expect(doc.activeNode, isA<FolderNode>());

    await tester.tap(find.byKey(const ValueKey('layers-switch')));
    await tester.pump();
    expect((doc.activeNode! as FolderNode).isSwitch, isTrue);
    expect(find.text('SW'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('layers-import')));
    expect(imported, 1);
  });

  testWidgets('drag a row below another reorders', (tester) async {
    await pumpPanel(tester);
    await mouseDrag(tester, rowAt(tester, 1), rowAt(tester, 2, frac: 0.8));
    final order = ed.doc.project.drawablesTopFirst.map((l) => l.id).toList();
    expect(order, [2, 1]);
    expect(ed.doc.activeId, 1);
  });

  testWidgets('drag into a folder reparents', (tester) async {
    await pumpPanel(tester);
    final doc = ed.doc;
    doc.setActive(2);
    final f = doc.addFolder();
    await tester.pump();
    await mouseDrag(tester, rowAt(tester, 1), rowAt(tester, f.id, frac: 0.7));
    expect(doc.project.byId(1)!.parentId, f.id);
  });

  test('drop zones', () {
    final folder = const FolderNode(id: 9, name: 'F');
    final layer = DrawLayer(id: 8, name: 'L');
    expect(dropZoneFor(folder, 0.2), DropZone.above);
    expect(dropZoneFor(folder, 0.5), DropZone.inside);
    expect(dropZoneFor(layer, 0.4), DropZone.above);
    expect(dropZoneFor(layer, 0.6), DropZone.below);
  });

  testWidgets('opacity slider records one undo step per drag', (tester) async {
    await pumpPanel(tester);
    final doc = ed.doc;
    final slider = find.byKey(const ValueKey('layers-opacity-slider'));
    final r = tester.getRect(slider);
    await mouseDrag(tester, r.centerRight - const Offset(2, 0), r.center);
    final op = doc.project.byId(1)!.opacity;
    expect(op, lessThan(0.9));
    doc.undo();
    expect(doc.project.byId(1)!.opacity, 1);
  });

  testWidgets('opacity field applies a percentage', (tester) async {
    await pumpPanel(tester);
    await tester.enterText(find.byKey(const ValueKey('layers-opacity-field')), '40');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(ed.doc.project.byId(1)!.opacity, closeTo(0.4, 1e-9));
  });

  testWidgets('settings dialog applies name and blend in one undo step', (tester) async {
    await pumpPanel(tester);
    await tester.tap(find.byKey(const ValueKey('layer-gear-1')));
    await tester.pumpAndSettle();
    expect(find.byType(LayerSettingsSheet), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('ls-name')), 'Lines');
    await tester.tap(find.byKey(const ValueKey('ls-blend')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Multiply').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ls-tag-red')));
    await tester.tap(find.byKey(const ValueKey('ls-lock')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ls-apply')));
    await tester.pumpAndSettle();
    final l = ed.doc.project.drawLayer(1)!;
    expect(l.name, 'Lines');
    expect(l.blendMode, BlendMode.multiply);
    expect(l.colorTag, 'red');
    expect(l.locked, isTrue);
    expect(find.text('Lines'), findsOneWidget);
    ed.doc.undo();
    final u = ed.doc.project.drawLayer(1)!;
    expect(u.name, 'Ink');
    expect(u.blendMode, BlendMode.normal);
  });

  testWidgets('folder settings show only name and tag', (tester) async {
    await pumpPanel(tester);
    final f = ed.doc.addFolder();
    await tester.pump();
    await tester.tap(find.byKey(ValueKey('layer-gear-${f.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ls-blend')), findsNothing);
    expect(find.byKey(const ValueKey('ls-name')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('ls-name')), '  ');
    await tester.tap(find.byKey(const ValueKey('ls-apply')));
    await tester.pumpAndSettle();
    expect(ed.doc.project.byId(f.id)!.name, f.name); // blank keeps old name
  });
}
