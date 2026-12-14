import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/model/layer.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/core/model/tree.dart';

void main() {
  // root: [bg(z0), folder F(z1, 50%) -> [a(z0), switch S(z1) -> [m1(z0), m2(z1)]]]
  final p = Project(
    layers: [
      DrawLayer(id: 1, name: 'bg'),
      const FolderNode(id: 2, name: 'F', z: 1, opacity: 0.5),
      DrawLayer(id: 3, name: 'a', parentId: 2),
      const FolderNode(
        id: 4,
        name: 'S',
        parentId: 2,
        z: 1,
        folderKind: FolderKind.switcher,
        switchKeys: {3: 5, 8: 6},
      ),
      DrawLayer(id: 5, name: 'm1', parentId: 4),
      DrawLayer(id: 6, name: 'm2', parentId: 4, z: 1, opacity: 0.5),
    ],
  );

  test('drawables flatten folders back to front', () {
    expect(p.drawables.map((l) => l.id), [1, 3, 5, 6]);
    expect(p.drawablesTopFirst.map((l) => l.id), [6, 5, 3, 1]);
  });

  test('switch resolution: first key applies before it, holds after', () {
    final s = p.byId(4) as FolderNode;
    expect(p.switchChild(s, 0), 5);
    expect(p.switchChild(s, 3), 5);
    expect(p.switchChild(s, 8), 6);
    expect(p.switchChild(s, 50), 6);
  });

  test('switch with no keys shows the top child', () {
    final s = (p.byId(4) as FolderNode).copyWith(switchKeys: {});
    expect(p.replaceLayer(s).switchChild(s, 0), 6);
  });

  test('renderability considers ancestors and switches', () {
    expect(p.isRenderable(p.byId(5)!, 0), isTrue);
    expect(p.isRenderable(p.byId(6)!, 0), isFalse);
    expect(p.isHiddenBySwitch(p.byId(6)!, 0), isTrue);
    final hidden = p.replaceLayer((p.byId(2) as FolderNode).copyWith(visible: false));
    expect(hidden.isRenderable(hidden.byId(3)!, 0), isFalse);
    expect(p.isRenderable(p.byId(2)!, 0), isFalse, reason: 'folders never render themselves');
  });

  test('ancestor opacity multiplies', () {
    expect(p.ancestorOpacity(p.byId(6)!), 0.5);
    expect(p.ancestorOpacity(p.byId(1)!), 1);
  });

  test('visible tree is top-first with depth and respects collapse', () {
    expect(p.visibleTree().map((r) => (r.node.id, r.depth)), [
      (2, 0),
      (4, 1),
      (6, 2),
      (5, 2),
      (3, 1),
      (1, 0),
    ]);
    final collapsed = p.replaceLayer((p.byId(2) as FolderNode).copyWith(expanded: false));
    expect(collapsed.visibleTree().map((r) => r.node.id), [2, 1]);
  });
}
