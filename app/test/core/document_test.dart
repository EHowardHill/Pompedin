import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/document/document.dart';
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/model/drawing.dart';
import 'package:pompedin/core/model/layer.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/core/model/tree.dart';

Drawing dot(double x) => Drawing([
  PathShape(
    subpaths: [
      BezierPath([Segment(Vec(x, 0)), Segment(Vec(x + 1, 0))]),
    ],
  ),
]);

void main() {
  late Document doc;
  late List<String> notices;

  setUp(() {
    doc = Document();
    notices = [];
    doc.onNotice = notices.add;
  });

  DrawLayer active() => doc.activeLayer!;

  group('drawing writes', () {
    test('drawing on an empty layer creates a key at the playhead', () {
      doc.goFrame(3);
      doc.checkpoint();
      doc.writeActiveDrawing(dot(1));
      expect(active().frames.keys, [3]);
    });

    test('editing a held frame edits the source key', () {
      doc.writeActiveDrawing(dot(1));
      doc.goFrame(5);
      doc.writeActiveDrawing(dot(2));
      expect(active().frames.keys, [0]);
    });

    test('editing a tweened frame creates a new key; untouched does not', () {
      doc.writeActiveDrawing(dot(0));
      doc.goFrame(10);
      doc.addKeyframe(duplicate: false);
      doc.writeActiveDrawing(dot(10));
      doc.toggleTween(active().id, 0);
      doc.goFrame(5);
      doc.writeActiveDrawing(doc.activeDrawing); // identical → no key
      expect(active().frames.keys, [0, 10]);
      doc.writeActiveDrawing(dot(99));
      expect(active().frames.keys, [0, 5, 10]);
    });

    test('locked layers refuse edits with a notice', () {
      doc.updateNode(active().id, (n) => n.withBase(locked: true));
      expect(doc.editActiveDrawing((d) => dot(1)), isFalse);
      expect(notices, contains('Layer is locked'));
    });
  });

  group('undo / redo', () {
    test('restores previous states and clears redo on new edits', () {
      doc.editActiveDrawing((_) => dot(1));
      doc.editActiveDrawing((_) => dot(2));
      doc.undo();
      expect(
        (active().frames[0]!.shapes.first as PathShape).subpaths.first.segments.first.point.x,
        1,
      );
      doc.redo();
      expect(
        (active().frames[0]!.shapes.first as PathShape).subpaths.first.segments.first.point.x,
        2,
      );
      doc.undo();
      doc.editActiveDrawing((_) => dot(3));
      expect(doc.canRedo, isFalse);
    });

    test('undo covers camera and timing (whole-project snapshots)', () {
      doc.setTiming(length: 48);
      doc.setCameraKey(0, const CameraKey(x: 1, y: 1));
      doc.undo();
      expect(doc.project.camera, isEmpty);
      doc.undo();
      expect(doc.project.length, 24);
    });

    test('history is capped', () {
      for (var i = 0; i < Document.maxHistory + 20; i++) {
        doc.editActiveDrawing((_) => dot(i.toDouble()));
      }
      var n = 0;
      while (doc.canUndo) {
        doc.undo();
        n++;
      }
      expect(n, Document.maxHistory);
    });
  });

  group('F5 / F6 ripple', () {
    test('blank key on an empty frame stays put', () {
      doc.goFrame(2);
      doc.addKeyframe(duplicate: false);
      expect(active().frames.keys, [2]);
      expect(doc.frame, 2);
    });

    test('duplicate on a key inserts after it and pushes the block right', () {
      doc.writeActiveDrawing(dot(0));
      doc.goFrame(1);
      doc.addKeyframe(duplicate: false);
      doc.writeActiveDrawing(dot(1));
      doc.goFrame(2);
      doc.addKeyframe(duplicate: false);
      doc.goFrame(0);
      doc.addKeyframe(duplicate: true);
      expect(active().frames.keys, [0, 1, 2, 3]);
      expect(doc.frame, 1);
      expect(identical(active().frames[1], active().frames[0]), isTrue);
    });

    test('extends the timeline when needed', () {
      doc.goFrame(23);
      doc.addKeyframe(duplicate: false);
      doc.addKeyframe(duplicate: false);
      expect(doc.project.length, 25);
      expect(doc.frame, 24);
    });

    test('insert / remove frame shift later keys', () {
      doc.writeActiveDrawing(dot(0));
      doc.goFrame(4);
      doc.addKeyframe(duplicate: false);
      doc.insertFrame(active().id, 2);
      expect(active().frames.keys, [0, 5]);
      doc.removeFrame(active().id, 1);
      expect(active().frames.keys, [0, 4]);
    });
  });

  group('timeline key selection', () {
    setUp(() {
      doc.writeActiveDrawing(dot(0));
      doc.goFrame(3);
      doc.addKeyframe(duplicate: false);
      doc.writeActiveDrawing(dot(3));
    });

    test('move keys with collision detection', () {
      final id = active().id;
      doc.keySelection = {TimelineKey(0, id, KeyTrack.draw)};
      expect(doc.planKeyMove(3, 0), isNull, reason: 'collides with key at 3');
      expect(doc.moveSelectedKeys(1, 0), isTrue);
      expect(active().frames.keys, [1, 3]);
    });

    test('copy / paste keys relative to the playhead', () {
      final id = active().id;
      doc.keySelection = {TimelineKey(0, id, KeyTrack.draw), TimelineKey(3, id, KeyTrack.draw)};
      doc.copyKeys();
      doc.goFrame(10);
      doc.pasteKeys();
      expect(active().frames.keys, [0, 3, 10, 13]);
    });

    test('delete selected keys', () {
      final id = active().id;
      doc.keySelection = {TimelineKey(3, id, KeyTrack.draw)};
      doc.deleteSelectedKeys();
      expect(active().frames.keys, [0]);
      expect(notices.last, '1 keyframe deleted');
    });
  });

  group('layers', () {
    test('add layer goes on top of siblings and becomes active', () {
      final l = doc.addLayer();
      expect(doc.activeId, l.id);
      expect(doc.project.drawablesTopFirst.first.id, l.id);
    });

    test('cannot delete the last drawable', () {
      doc.deleteNode(active().id);
      expect(doc.project.drawables, hasLength(1));
      expect(notices.last, 'Need at least one layer');
    });

    test('deleting a folder keeps its children', () {
      final f = doc.addFolder();
      final child = doc.addLayer();
      expect(child.parentId, f.id);
      doc.deleteNode(f.id);
      expect(doc.project.byId(child.id)!.parentId, isNull);
      expect(doc.project.byId(f.id), isNull);
    });

    test('duplicate places the copy above and remaps switch keys', () {
      final sw = doc.addFolder(switcher: true);
      final a = doc.addLayer();
      doc.setActive(sw.id);
      final b = doc.addLayer();
      doc.setSwitch(sw.id, 0, a.id);
      doc.duplicateNode(sw.id);
      final copy = doc.activeNode as FolderNode;
      expect(copy.name, '${sw.name} copy');
      final kids = doc.project.childrenOf(copy.id);
      expect(kids.map((k) => k.name), [a.name, b.name]);
      expect(copy.switchKeys[0], kids.first.id);
      final top = doc.project.childrenOf(null).last;
      expect(top.id, copy.id);
    });

    test('moveNode into a folder and refuses cycles', () {
      final f = doc.addFolder();
      final base = doc.project.drawables.first;
      expect(doc.moveNode(base.id, f.id, 0), isTrue);
      expect(doc.project.byId(base.id)!.parentId, f.id);
      expect(doc.moveNode(f.id, base.id, -1), isFalse);
    });

    test('switch visibility click picks the child', () {
      final sw = doc.addFolder(switcher: true);
      final a = doc.addLayer();
      doc.setActive(sw.id);
      doc.addLayer();
      doc.toggleVisibility(a.id);
      final folder = doc.project.byId(sw.id) as FolderNode;
      expect(doc.project.switchChild(folder, 0), a.id);
    });
  });

  test('load resets history and playhead', () {
    doc.editActiveDrawing((_) => dot(1));
    doc.goFrame(4);
    doc.load(Project.blank(width: 320, height: 240));
    expect(doc.canUndo, isFalse);
    expect(doc.frame, 0);
    expect(doc.dirty, isFalse);
  });
}
