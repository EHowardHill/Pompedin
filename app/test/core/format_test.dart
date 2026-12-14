import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/io/format.dart';
import 'package:pompedin/core/model/drawing.dart';
import 'package:pompedin/core/model/layer.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/core/util/color.dart';

Project sample() {
  final shapes = <Shape>[
    PathShape(
      subpaths: [
        const BezierPath([
          Segment(Vec(0, 0), Vec.zero, Vec(3, 1)),
          Segment(Vec(10, 5), Vec(-2, -1), Vec.zero, 2.5),
          Segment(Vec(4, 9), Vec.zero, Vec.zero, 0),
        ], closed: true),
      ],
      strokeColor: const Rgba(1, 0, 0, 0.5),
      fillColor: Rgba.parse('#4a6fff'),
      strokeWidth: 3.5,
      cap: StrokeCap.butt,
      evenOdd: true,
      hiddenEdges: {const EdgeRef(0, 1)},
      opacity: 0.7,
    ),
    const PressureStroke(
      color: Rgba.black,
      points: [PressurePoint(Vec(1, 1), 2), PressurePoint(Vec(5, 5), 4, 45)],
    ),
    const TextureStroke(
      guide: BezierPath([Segment(Vec(0, 0)), Segment(Vec(20, 0))]),
      texture: 'Cinemint Brush.png',
      color: Rgba.black,
      size: 6,
      pressures: [1, 2, 3],
      spacing: 40,
      seed: -12345,
    ),
    const RasterShape(imageId: 'img1', width: 10, height: 20, matrix: Affine(1, 0, 0, 1, 5, 5)),
  ];
  return Project(
    width: 800,
    height: 600,
    fps: 24,
    length: 48,
    nextId: 6,
    layers: [
      const FolderNode(
        id: 1,
        name: 'Mouths',
        folderKind: FolderKind.switcher,
        switchKeys: {0: 2, 5: 3},
      ),
      DrawLayer(
        id: 2,
        name: 'A',
        parentId: 1,
        frames: SplayTreeMap.of({0: Drawing(shapes), 4: Drawing.empty}),
        tweens: {0},
        loops: {4: const LoopConfig(mode: LoopMode.absolute, value: 1)},
        transforms: SplayTreeMap.of({0: const LayerTransform(x: 3, rotation: 15)}),
        blendMode: BlendMode.multiply,
        wobble: const WobbleConfig(enabled: true, offset: 5),
        reference: true,
        colorTag: 'red',
        locked: true,
      ),
      DrawLayer(id: 3, name: 'B', parentId: 1, z: 1),
      DrawLayer(
        id: 5,
        name: 'Photo',
        layerKind: LayerKind.image,
        imageId: 'img1',
        frames: SplayTreeMap.of({0: Drawing(const [], imageMatrix: Affine.translation(9, 9))}),
      ),
    ],
    camera: SplayTreeMap.of({0: const CameraKey(x: 400, y: 300, zoom: 2, rotation: 10)}),
    onions: const [OnionRule(relative: false, value: 3, opacity: 40, above: true)],
    brush: const BrushSettings(
      size: 12,
      texture: 'Cinemint Brush.png',
      smooth: 4,
      showGrid: true,
      taperEnd: true,
    ),
    audio: Asset(
      id: 'audio',
      name: 'a.mp3',
      mime: 'audio/mpeg',
      bytes: Uint8List.fromList([1, 2, 3]),
    ),
    audioVolume: 0.5,
    assets: {
      'img1': Asset(id: 'img1', name: 'p.png', mime: 'image/png', bytes: Uint8List.fromList([9])),
    },
  );
}

void main() {
  test('v2 round trip preserves everything', () {
    final p = sample();
    final text = ProjectFormat.encode(p);
    final q = ProjectFormat.decode(text);
    expect(ProjectFormat.encode(q), text);
    expect(q.width, 800);
    expect(q.fps, 24);
    expect(q.layers, hasLength(4));
    final a = q.drawLayer(2)!;
    expect(a.blendMode, BlendMode.multiply);
    expect(a.tweens, {0});
    expect(a.loops[4]!.mode, LoopMode.absolute);
    expect(a.transforms[0]!.rotation, 15);
    expect(a.wobble.offset, 5);
    final path = a.frames[0]!.shapes[0] as PathShape;
    expect(path.subpaths.first.closed, isTrue);
    expect(path.subpaths.first.segments.first.handleOut, const Vec(3, 1));
    expect(path.hiddenEdges, {const EdgeRef(0, 1)});
    expect([for (final g in path.subpaths.first.segments) g.width], [1, 2.5, 0]);
    expect(path.strokeColor!.a, 0.5);
    expect(path.cap, StrokeCap.butt);
    expect((a.frames[0]!.shapes[2] as TextureStroke).seed, -12345);
    expect((q.byId(1) as FolderNode).switchKeys, {0: 2, 5: 3});
    expect(q.audio!.bytes, [1, 2, 3]);
    expect(q.assets['img1']!.bytes, [9]);
    expect(q.drawLayer(5)!.frames[0]!.imageMatrix!.tx, 9);
    expect(q.brush.texture, 'Cinemint Brush.png');
    expect(q.brush.taperEnd, isTrue);
    expect(q.brush.taperStart, isFalse);
    expect(q.onions.single.above, isTrue);
  });

  test('rejects files from newer versions', () {
    expect(
      () => ProjectFormat.decode('{"formatVersion": 99, "layers": []}'),
      throwsA(isA<ProjectFormatException>().having((e) => e.message, 'message', contains('v99'))),
    );
  });

  test('rejects non-projects with helpful messages', () {
    expect(() => ProjectFormat.decode('not json'), throwsA(isA<ProjectFormatException>()));
    expect(() => ProjectFormat.decode('[1,2]'), throwsA(isA<ProjectFormatException>()));
    expect(
      () => ProjectFormat.decode('{"formatVersion": 2}'),
      throwsA(isA<ProjectFormatException>().having((e) => e.message, 'm', contains('layers'))),
    );
  });

  test('tolerates missing optional fields and bad values', () {
    final p = ProjectFormat.decode(
      '{"formatVersion":2,"layers":[{"id":4,"type":"vector","frames":{"x":{},"2":{"shapes":[{"type":"???"}]}}}],'
      '"timeline":{"fps":500}}',
    );
    expect(p.fps, 60);
    expect(p.nextId, 5);
    expect(p.drawLayer(4)!.frames.keys, [2]);
    expect(p.drawLayer(4)!.frames[2]!.shapes, isEmpty);
  });
}
