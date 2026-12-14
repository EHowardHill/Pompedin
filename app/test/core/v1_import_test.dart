import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/geometry/bezier.dart';
import 'package:pompedin/core/geometry/vec.dart';
import 'package:pompedin/core/io/format.dart';
import 'package:pompedin/core/io/v1_import.dart';
import 'package:pompedin/core/model/drawing.dart';
import 'package:pompedin/core/model/layer.dart';
import 'package:pompedin/core/model/project.dart';
import 'package:pompedin/core/model/shape.dart';
import 'package:pompedin/core/util/color.dart';

// ───────────────────────────── helpers ─────────────────────────────

Map<String, dynamic> vectorLayer(
  int id, {
  Map<String, dynamic>? frames,
  Object? z = 0,
  Object? parentId,
  Map<String, dynamic> extra = const {},
}) => {
  'id': id,
  'name': 'Layer $id',
  'type': 'vector',
  'vis': true,
  'opacity': 1,
  'z': z,
  'frames': frames ?? {'0': <String>[]},
  'tweens': <String, dynamic>{},
  'transforms': <String, dynamic>{},
  'loops': <String, dynamic>{},
  'imgData': null,
  'cache': <String, dynamic>{},
  'parentId': parentId,
  ...extra,
};

Map<String, dynamic> envelope(List<Object?> layers, {Map<String, dynamic> extra = const {}}) => {
  'formatVersion': 1,
  'canvas': {'w': 800, 'h': 600},
  'tl': {'frame': 0, 'max': 24, 'fps': 12, 'playing': false},
  'layers': layers,
  'activeId': 1,
  'nextId': 10,
  'cfg': <String, dynamic>{},
  'onions': [
    {'rel': true, 'val': -1, 'op': 16, 'top': false},
  ],
  'audioData': null,
  'audioFilename': null,
  'camera': {'frames': <String, dynamic>{}},
  ...extra,
};

Project load(Map<String, dynamic> root) => ProjectFormat.decode(jsonEncode(root));

/// Imports a single vector frame made of [elements] (each a Paper JSON
/// value or a ready-made string) and returns its shapes.
List<Shape> frameShapes(List<Object> elements, {Map<String, dynamic> cfg = const {}}) {
  final p = load(
    envelope(
      [
        vectorLayer(
          1,
          frames: {
            '0': [for (final e in elements) e is String ? e : jsonEncode(e)],
          },
        ),
      ],
      extra: {'cfg': cfg},
    ),
  );
  return p.drawLayer(1)!.frames[0]!.shapes;
}

Matcher closeVec(double x, double y, [double eps = 1e-6]) =>
    predicate<Vec>((v) => (v.x - x).abs() <= eps && (v.y - y).abs() <= eps, 'close to ($x, $y)');

Rgba rgb8(int r, int g, int b, [int a = 255]) => Rgba(r / 255, g / 255, b / 255, a / 255);

// Spec §2.2 examples, verbatim.
const exA =
    '["Path",{"applyMatrix":true,"segments":[[[10,10],[0,0],[13.37449,3.33333]],[[50.12346,20],[-13.37449,-3.33333],[13.37449,3.33333]],[[30,40],[16.74897,-8.33333],[0,0]]],"strokeColor":[0,0,0],"strokeWidth":4,"strokeCap":"round","strokeJoin":"round"}]';
const exB =
    '["Path",{"applyMatrix":true,"blendMode":"multiply","opacity":0.5,"data":{"foo":"x"},"segments":[[0,0],[10,0],[10,10]],"closed":true,"fillColor":[0.2902,0.43529,1],"strokeColor":[1,0,0,0.50196]}]';
const exC =
    '["Path",{"applyMatrix":true,"segments":[[0,0],[1,1],[2,0]],"closed":true,"fillColor":[0.2902,0.43529,1],"strokeWidth":0}]';
const exD =
    '["Group",{"applyMatrix":true,"children":['
    '["Path",{"applyMatrix":true,"segments":[[[8,10],[0,1.10457],[0,-1.10457]],[[10,8],[-1.10457,0],[1.10457,0]],[[12,10],[0,-1.10457],[0,1.10457]],[[10,12],[1.10457,0],[-1.10457,0]]],"closed":true,"fillColor":[0.11765,0.11765,0.14118]}],'
    '["Path",{"applyMatrix":true,"segments":[[0,0],[5,5]],"strokeColor":[0.11765,0.11765,0.14118],"strokeWidth":2.5,"strokeCap":"round"}]'
    ']}]';
const exE =
    '["CompoundPath",{"applyMatrix":true,"children":[["Path",{"applyMatrix":true,"segments":[[0,20],[0,0],[20,0],[20,20]],"closed":true}],["Path",{"applyMatrix":true,"segments":[[5,10],[5,5],[10,5],[10,10]],"closed":true}]],"fillColor":[1,0,0],"fillRule":"evenodd"}]';
const exG =
    '["Path",{"applyMatrix":true,"blendMode":"destination-out","data":{"isHiddenEdge":true},"segments":[[[0,0],[0,0],[3,0]],[[10,0],[-3,1],[0,0]]],"strokeColor":[0,0,0],"strokeWidth":7,"strokeCap":"round"}]';
const exH =
    '["Shape",{"applyMatrix":false,"matrix":[1,0,0,1,10,10],"type":"circle","size":[10,10],"radius":5,"fillColor":[0,0,1]}]';
const exI =
    '["Raster",{"applyMatrix":false,"matrix":[1,0,0,1,5,5],"crossOrigin":null,"source":"data:image/png;base64,iVBORw0KGgo="}]';

const texPath =
    '{"__texStroke":true,"tex":"Cinemint Brush.png","col":"#000000","size":4,"seed":-1923847,"rot":0,"angJit":100,"posJit":0,'
    '"pathJSON":"[\\"Path\\",{\\"applyMatrix\\":true,\\"data\\":{\\"isGuide\\":true},\\"segments\\":[[10,10],[[50,20],[-13.4,-3.3],[13.4,3.3]],[30,40]],\\"strokeColor\\":[0,0,0],\\"strokeWidth\\":4,\\"strokeCap\\":\\"round\\",\\"strokeJoin\\":\\"round\\"}]"}';
const texPressure =
    '{"__texStroke":true,"tex":"Cinemint Brush.png","col":"#000000","size":4,"seed":171234,"rot":0,"angJit":100,"posJit":0,'
    '"pressurePoints":[{"x":10,"y":10,"angle":0,"width":2},{"x":14.2,"y":11.5,"angle":19.6,"width":3.1}]}';

/// The square [[0,0],[10,0],[10,10],[0,10]] closed, black stroke.
List<Object> square({double dx = 0}) => [
  'Path',
  {
    'applyMatrix': true,
    'segments': [
      [0 + dx, 0],
      [10 + dx, 0],
      [10 + dx, 10],
      [0 + dx, 10],
    ],
    'closed': true,
    'strokeColor': [0, 0, 0],
    'strokeWidth': 2,
  },
];

List<Object> overlay(List<num> a, List<num> b) => [
  'Path',
  {
    'applyMatrix': true,
    'data': {'isHiddenEdge': true},
    'segments': [a, b],
    'strokeColor': [1, 1, 1],
    'strokeWidth': 5,
    'strokeCap': 'round',
  },
];

List<Object> line(
  List<num> a,
  List<num> b, {
  Object? color,
  Map<String, dynamic> extra = const {},
}) => [
  'Path',
  {
    'applyMatrix': true,
    'segments': [a, b],
    'strokeColor': color ?? [0, 0, 0],
    ...extra,
  },
];

void main() {
  group('spec §2.2 examples', () {
    test('(a) normal brush stroke', () {
      final shapes = frameShapes([exA]);
      expect(shapes, hasLength(1));
      final s = shapes.single as PathShape;
      expect(s.subpaths, hasLength(1));
      final p = s.subpaths.single;
      expect(p.closed, isFalse);
      expect(p.segments, hasLength(3));
      expect(p.segments[0].point, const Vec(10, 10));
      expect(p.segments[0].handleIn, Vec.zero);
      expect(p.segments[0].handleOut, const Vec(13.37449, 3.33333));
      expect(p.segments[1].point, const Vec(50.12346, 20));
      expect(p.segments[1].handleIn, const Vec(-13.37449, -3.33333));
      expect(p.segments[2].handleIn, const Vec(16.74897, -8.33333));
      expect(s.strokeColor, Rgba.black);
      expect(s.fillColor, isNull);
      expect(s.strokeWidth, 4);
      expect(s.cap, StrokeCap.round);
      expect(s.join, StrokeJoin.round);
      expect(s.opacity, 1);
      expect(s.hiddenEdges, isEmpty);
    });

    test('(b) closed filled path with stroke alpha, opacity and Paper defaults', () {
      final s = frameShapes([exB]).single as PathShape;
      expect(s.isClosed, isTrue);
      expect(s.subpaths.single.segments.map((e) => e.point).toList(), const [
        Vec(0, 0),
        Vec(10, 0),
        Vec(10, 10),
      ]);
      expect(s.fillColor, const BrushSettings().fillColor);
      expect(s.fillColor!.toHex(), '#4a6fff');
      expect(s.strokeColor, rgb8(255, 0, 0, 128));
      expect(s.opacity, 0.5);
      // Paper defaults for absent style keys.
      expect(s.strokeWidth, 1);
      expect(s.cap, StrokeCap.butt);
      expect(s.join, StrokeJoin.miter);
      expect(s.evenOdd, isFalse);
    });

    test('(c) texture companion fill', () {
      final s = frameShapes([exC]).single as PathShape;
      expect(s.strokeColor, isNull);
      expect(s.strokeWidth, 0);
      expect(s.hasStroke, isFalse);
      expect(s.hasFill, isTrue);
      expect(s.isClosed, isTrue);
    });

    test('(d) pressure stroke group becomes a PressureStroke', () {
      final s = frameShapes([exD]).single as PressureStroke;
      expect(s.points, hasLength(2));
      expect(s.points[0].point, closeVec(10, 10));
      expect(s.points[0].width, closeTo(4, 1e-9));
      expect(s.points[1].point, const Vec(5, 5));
      expect(s.points[1].width, 2.5);
      expect(s.points[1].angle, closeTo(45, 1e-9));
      expect(s.color, rgb8(30, 30, 36));
      expect(s.color.toHex(), '#1e1e24');
    });

    test('(e) CompoundPath keeps all subpaths and the compound style', () {
      final s = frameShapes([exE]).single as PathShape;
      expect(s.subpaths, hasLength(2));
      expect(s.subpaths.every((p) => p.closed), isTrue);
      expect(s.subpaths[1].segments.first.point, const Vec(5, 10));
      expect(s.fillColor, const Rgba(1, 0, 0));
      expect(s.strokeColor, isNull);
      expect(s.evenOdd, isTrue);
    });

    test('(f) group with a non-baked matrix is applied to its children', () {
      final group = [
        'Group',
        {
          'applyMatrix': false,
          'matrix': [0.86603, 0.5, -0.5, 0.86603, 21.85271, -7.89517],
          'opacity': 0.5,
          'children': [
            line([0, 0], [10, 0], extra: {'strokeWidth': 2, 'opacity': 0.5}),
            line([0, 0], [0, 10]),
          ],
        },
      ];
      final shapes = frameShapes([group]);
      expect(shapes, hasLength(2));
      final a = shapes[0] as PathShape;
      final m = Affine.fromList([0.86603, 0.5, -0.5, 0.86603, 21.85271, -7.89517]);
      expect(
        a.subpaths.single.segments[1].point,
        closeVec(m.apply(const Vec(10, 0)).x, m.apply(const Vec(10, 0)).y),
      );
      expect(a.subpaths.single.segments[0].point, closeVec(21.85271, -7.89517));
      expect(a.strokeWidth, closeTo(2, 1e-4)); // rotation: det ≈ 1
      expect(a.opacity, closeTo(0.25, 1e-12));
      expect(shapes[1].opacity, closeTo(0.5, 1e-12));
    });

    test('(g) hidden-edge overlay becomes a hidden edge of the source path', () {
      final shapes = frameShapes([square(), exG]);
      expect(shapes, hasLength(1));
      final s = shapes.single as PathShape;
      expect(s.hiddenEdges, {const EdgeRef(0, 0)});
    });

    test('(h) Shape circle is converted to beziers with its matrix applied', () {
      final s = frameShapes([exH]).single as PathShape;
      final p = s.subpaths.single;
      expect(p.closed, isTrue);
      expect(p.segments, hasLength(4));
      final b = p.bounds;
      expect(b.left, closeTo(5, 0.05));
      expect(b.top, closeTo(5, 0.05));
      expect(b.right, closeTo(15, 0.05));
      expect(b.bottom, closeTo(15, 0.05));
      expect(p.segments[0].handleOut.length, closeTo(5 * 0.5522847498, 1e-9));
      expect(s.fillColor, const Rgba(0, 0, 1));
      // A point on the curve lies on the circle.
      expect(p.curveAt(0).at(0.5).distanceTo(const Vec(10, 10)), closeTo(5, 0.01));
    });

    test('(i) Raster items in vector frames are skipped', () {
      final shapes = frameShapes([exI, exA]);
      expect(shapes, hasLength(1));
      expect(shapes.single, isA<PathShape>());
    });
  });

  group('Shape primitives', () {
    test('rectangle and ellipse', () {
      final shapes = frameShapes([
        [
          'Shape',
          {
            'applyMatrix': false,
            'matrix': [2, 0, 0, 2, 100, 50],
            'type': 'rectangle',
            'size': [20, 10],
            'radius': 0,
            'strokeColor': [0, 0, 0],
            'strokeWidth': 3,
          },
        ],
        [
          'Shape',
          {
            'applyMatrix': true,
            'type': 'ellipse',
            'size': [40, 20],
            'radius': [20, 10],
            'fillColor': [0, 1, 0],
          },
        ],
        [
          'Shape',
          {
            'type': 'rectangle',
            'size': [20, 20],
            'radius': [5, 5],
            'fillColor': [0, 1, 0],
          },
        ],
      ]);
      expect(shapes, hasLength(3));
      final rect = shapes[0] as PathShape;
      final rb = rect.subpaths.single.bounds;
      expect([rb.left, rb.top, rb.right, rb.bottom], [80, 40, 120, 60]);
      expect(rect.strokeWidth, closeTo(6, 1e-9));
      final ell = (shapes[1] as PathShape).subpaths.single.bounds;
      expect(ell.left, closeTo(-20, 0.05));
      expect(ell.bottom, closeTo(10, 0.05));
      final rounded = (shapes[2] as PathShape).subpaths.single;
      expect(rounded.segments, hasLength(8));
      expect(rounded.bounds.right, closeTo(10, 0.05));
    });
  });

  group('spec §2.3 texture strokes', () {
    test('pathJSON variant', () {
      final s = frameShapes([texPath], cfg: {'brushSpacing': 30}).single as TextureStroke;
      expect(s.texture, 'Cinemint Brush.png');
      expect(s.color, Rgba.black);
      expect(s.size, 4);
      expect(s.seed, -1923847);
      expect(s.rotation, 0);
      expect(s.angleJitter, 100);
      expect(s.posJitter, 0);
      expect(s.spacing, 30);
      expect(s.pressures, isEmpty);
      expect(s.guide.segments, hasLength(3));
      expect(s.guide.segments[1].point, const Vec(50, 20));
      expect(s.guide.segments[1].handleOut, const Vec(13.4, 3.3));
    });

    test('pressure variant', () {
      final s = frameShapes([texPressure]).single as TextureStroke;
      expect(s.seed, 171234);
      expect(s.spacing, 50); // cfg.brushSpacing default
      expect(s.pressures, [2, 3.1]);
      expect(s.guide.segments.first.point, const Vec(10, 10));
      expect(s.guide.segments.last.point, const Vec(14.2, 11.5));
    });

    test('defaults, seed wrapping, and dropped variants', () {
      final shapes = frameShapes(
        [
          jsonEncode({
            '__texStroke': true,
            'tex': 'a.png',
            'col': '#ff0000',
            'size': 6,
            'seed': 4294967295 + 10, // wraps to int32
            'pressurePoints': [
              {'x': 0, 'y': 0, 'width': 1},
              {'x': 10, 'y': 0, 'width': 2},
              {'x': 20, 'y': 0, 'width': 3},
            ],
          }),
          jsonEncode({'__texStroke': true, 'tex': 'a.png', 'col': '#000000', 'size': 4}),
          jsonEncode({
            '__texStroke': true,
            'col': '#000000',
            'pressurePoints': [
              {'x': 1, 'y': 1, 'width': 1},
            ],
          }),
          jsonEncode({
            '__texStroke': true,
            'tex': 'b.png',
            'pressurePoints': [],
            'pathJSON': 'not json',
          }),
        ],
        cfg: {'smooth': 0},
      );
      expect(shapes, hasLength(1));
      final s = shapes.single as TextureStroke;
      expect(s.seed, 9);
      expect(s.angleJitter, 100);
      expect(s.posJitter, 0);
      expect(s.rotation, 0);
      expect(s.color, const Rgba(1, 0, 0));
      expect(s.pressures, [1, 2, 3]);
      expect(s.guide.segments.first.point, Vec.zero);
      expect(s.guide.segments.last.point, const Vec(20, 0));
    });
  });

  group('colors', () {
    Rgba? strokeOf(Object color) =>
        (frameShapes([
                  line([0, 0], [1, 1], color: color),
                ]).single
                as PathShape)
            .strokeColor;

    test('rgb / rgba / gray / gray+alpha', () {
      expect(strokeOf([0.2902, 0.43529, 1]), rgb8(0x4a, 0x6f, 0xff));
      expect(strokeOf([1, 0, 0, 0.50196]), rgb8(255, 0, 0, 128));
      expect(strokeOf([0.50196]), rgb8(128, 128, 128));
      expect(strokeOf([0.50196, 0.25098]), rgb8(128, 128, 128, 64));
      expect(strokeOf(['gray', 1]), Rgba.white);
      expect(strokeOf(['rgb', 0, 1, 0]), const Rgba(0, 1, 0));
    });

    test('hsb / hsl / css strings', () {
      final red = strokeOf(['hsb', 0, 1, 1])!;
      expect([red.r, red.g, red.b, red.a], [1, 0, 0, 1]);
      final blue = strokeOf(['hsb', 240, 1, 0.5, 0.25])!;
      expect(blue.r, closeTo(0, 1e-9));
      expect(blue.b, closeTo(0.5, 1e-9));
      expect(blue.a, 0.25);
      final green = strokeOf(['hsl', 120, 1, 0.5])!;
      expect(green.r, closeTo(0, 1e-9));
      expect(green.g, closeTo(1, 1e-9));
      expect(green.b, closeTo(0, 1e-9));
      final pink = strokeOf(['hsl', 0, 1, 0.75])!;
      expect(pink.r, closeTo(1, 1e-9));
      expect(pink.g, closeTo(0.5, 1e-9));
      expect(strokeOf('#00ff00'), const Rgba(0, 1, 0));
    });

    test('gradients and garbage become null', () {
      expect(
        strokeOf([
          'gradient',
          [],
          [0, 0],
          [1, 1],
        ]),
        isNull,
      );
      expect(strokeOf([1, 'x', 0]), isNull);
      expect(strokeOf([]), isNull);
    });
  });

  group('segments', () {
    test('plain, handled, selection flag, and malformed', () {
      final s =
          frameShapes([
                [
                  'Path',
                  {
                    'segments': [
                      [1, 2],
                      [
                        [3, 4],
                        [0, 0],
                        [1, 1],
                      ],
                      [
                        [5, 6],
                        [-1, -1],
                        [0, 0],
                        3,
                      ],
                      'junk',
                      [7],
                      [
                        [8, 9],
                      ],
                    ],
                    'strokeColor': [0, 0, 0],
                  },
                ],
              ]).single
              as PathShape;
      final segs = s.subpaths.single.segments;
      expect(segs, hasLength(4));
      expect(segs[0], const Segment(Vec(1, 2)));
      expect(segs[1], const Segment(Vec(3, 4), Vec.zero, Vec(1, 1)));
      expect(segs[2], const Segment(Vec(5, 6), Vec(-1, -1)));
      expect(segs[3], const Segment(Vec(8, 9)));
    });

    test('item matrix on a Path scales stroke width by sqrt(|det|)', () {
      final s =
          frameShapes([
                [
                  'Path',
                  {
                    'applyMatrix': false,
                    'matrix': [2, 0, 0, 8, 0, 0],
                    'segments': [
                      [1, 1],
                      [2, 2],
                    ],
                    'strokeColor': [0, 0, 0],
                    'strokeWidth': 3,
                  },
                ],
              ]).single
              as PathShape;
      expect(s.subpaths.single.segments[1].point, const Vec(4, 16));
      expect(s.strokeWidth, closeTo(12, 1e-9));
    });

    test('empty paths, invisible items and clip masks are skipped', () {
      final shapes = frameShapes([
        [
          'Path',
          {'segments': []},
        ],
        line([0, 0], [1, 1], extra: {'visible': false}),
        line([0, 0], [1, 1], extra: {'clipMask': true}),
        line([0, 0], [2, 2]),
      ]);
      expect(shapes, hasLength(1));
    });
  });

  group('groups', () {
    test('generic group flattens recursively and multiplies opacity', () {
      final shapes = frameShapes([
        [
          'Group',
          {
            'opacity': 0.5,
            'children': [
              line([0, 0], [1, 1]),
              [
                'Group',
                {
                  'applyMatrix': false,
                  'matrix': [1, 0, 0, 1, 10, 0],
                  'opacity': 0.5,
                  'children': [
                    line([0, 0], [1, 1]),
                    jsonDecode(exE),
                  ],
                },
              ],
            ],
          },
        ],
      ]);
      expect(shapes, hasLength(3));
      expect(shapes[0].opacity, 0.5);
      expect(shapes[1].opacity, 0.25);
      expect((shapes[1] as PathShape).subpaths.single.segments.first.point, const Vec(10, 0));
      final compound = shapes[2] as PathShape;
      expect(compound.subpaths, hasLength(2));
      expect(compound.subpaths.first.segments.first.point, const Vec(10, 20));
    });

    test('lone pressure dot (a click) is a single-point PressureStroke', () {
      final d = jsonDecode(exD) as List;
      final children = (d[1] as Map)['children'] as List;
      final s =
          frameShapes([
                [
                  'Group',
                  {
                    'applyMatrix': true,
                    'children': [children.first],
                  },
                ],
              ]).single
              as PressureStroke;
      expect(s.points, hasLength(1));
      expect(s.color, rgb8(30, 30, 36));
    });

    test('pressure group with a matrix is transformed', () {
      final d = jsonDecode(exD) as List;
      (d[1] as Map)['applyMatrix'] = false;
      (d[1] as Map)['matrix'] = [2, 0, 0, 2, 0, 0];
      final s = frameShapes([d]).single as PressureStroke;
      expect(s.points[0].point, closeVec(20, 20));
      expect(s.points[0].width, closeTo(8, 1e-9));
      expect(s.points[1].width, closeTo(5, 1e-9));
    });

    test('lookalike groups are not converted to pressure strokes', () {
      final d = jsonDecode(exD) as List;
      final children = (d[1] as Map)['children'] as List;
      // Second child without round cap.
      final butt = [
        'Group',
        {
          'children': [
            children[0],
            line([0, 0], [5, 5], extra: {'strokeWidth': 2}),
          ],
        },
      ];
      // First child is not a circle (stroked).
      final stroked = [
        'Group',
        {
          'children': [square(), children[1]],
        },
      ];
      final shapes = frameShapes([butt, stroked]);
      expect(shapes, hasLength(4));
      expect(shapes.whereType<PressureStroke>(), isEmpty);
    });
  });

  group('hidden edges', () {
    test('reversed overlay direction matches', () {
      final s =
          frameShapes([
                square(),
                overlay([10, 10], [10, 0]),
              ]).single
              as PathShape;
      expect(s.hiddenEdges, {const EdgeRef(0, 1)});
    });

    test('closing curve and tolerance', () {
      final s =
          frameShapes([
                square(),
                overlay([0.3, 10.2], [0, 0.4]),
              ]).single
              as PathShape;
      expect(s.hiddenEdges, {const EdgeRef(0, 3)});
    });

    test('unmatched overlay is dropped', () {
      final shapes = frameShapes([
        square(),
        overlay([0, 0], [10, 10]),
      ]);
      expect(shapes, hasLength(1));
      expect((shapes.single as PathShape).hiddenEdges, isEmpty);
      expect(
        frameShapes([
          overlay([0, 0], [10, 0]),
        ]),
        isEmpty,
      );
    });

    test('goes to the nearest preceding matching path', () {
      final shapes = frameShapes([
        square(),
        square(dx: 50),
        overlay([0, 0], [10, 0]), // only the first square matches
        overlay([50, 0], [60, 0]),
        overlay([60, 0], [60, 10]),
      ]);
      expect(shapes, hasLength(2));
      expect((shapes[0] as PathShape).hiddenEdges, {const EdgeRef(0, 0)});
      expect((shapes[1] as PathShape).hiddenEdges, {const EdgeRef(0, 0), const EdgeRef(0, 1)});
    });

    test('matches edges of compound subpaths', () {
      final s =
          frameShapes([
                exE,
                overlay([5, 5], [10, 5]),
              ]).single
              as PathShape;
      expect(s.hiddenEdges, {const EdgeRef(1, 1)});
    });

    test('later shape that does not match does not steal the edge', () {
      final shapes = frameShapes([
        square(),
        line([100, 100], [200, 200]),
        overlay([0, 10], [10, 10]),
      ]);
      expect(shapes, hasLength(2));
      expect((shapes[0] as PathShape).hiddenEdges, {const EdgeRef(0, 2)});
    });
  });

  group('envelope', () {
    test('canvas, timeline, nextId, onions, camera', () {
      final p = load(
        envelope(
          [vectorLayer(3), vectorLayer(25)],
          extra: {
            'canvas': {'w': 1920, 'h': 1080},
            'tl': {'frame': 5, 'max': 120, 'fps': 24, 'playing': true},
            'nextId': 7,
            'onions': [
              {'rel': true, 'val': -2, 'op': 30, 'top': true},
              {'rel': false, 'val': 5, 'op': 0, 'top': false},
            ],
            'camera': {
              'frames': {
                '0': {'x': 960, 'y': 540, 'zoom': 1, 'rotation': 0},
                '12': {'x': 100, 'y': 200, 'zoom': 2.5, 'rotation': 45},
                'bad': {'x': 1},
                '3': 'nope',
              },
            },
          },
        ),
      );
      expect(p.width, 1920);
      expect(p.height, 1080);
      expect(p.length, 120);
      expect(p.fps, 24);
      expect(p.nextId, 26);
      expect(p.onions, const [
        OnionRule(relative: true, value: -2, opacity: 30, above: true),
        OnionRule(relative: false, value: 5, opacity: 1, above: false),
      ]);
      expect(p.camera.keys.toList(), [0, 12]);
      expect(p.camera[12], const CameraKey(x: 100, y: 200, zoom: 2.5, rotation: 45));
    });

    test('fps and length are clamped; missing fields default', () {
      var p = load(
        envelope(
          [vectorLayer(1)],
          extra: {
            'tl': {'max': 0, 'fps': 0},
          },
        ),
      );
      expect(p.fps, 1);
      expect(p.length, 1);
      p = load(
        envelope(
          [vectorLayer(1)],
          extra: {
            'tl': {'max': 10, 'fps': 240},
          },
        ),
      );
      expect(p.fps, 60);
      p = load({
        'layers': [vectorLayer(4)],
      });
      expect(p.width, 640);
      expect(p.height, 480);
      expect(p.fps, 12);
      expect(p.length, 24);
      expect(p.nextId, 5);
      expect(p.onions, Project().onions);
      expect(p.camera, isEmpty);
      expect(p.audio, isNull);
    });

    test('state wrapper is accepted', () {
      final p = ProjectFormat.decode(
        jsonEncode({
          'state': envelope([vectorLayer(1)]),
        }),
      );
      expect(p.width, 800);
      expect(p.layers, hasLength(1));
      // Directly, too.
      expect(
        importV1({
          'state': envelope([vectorLayer(2)]),
        }).layers.single.id,
        2,
      );
    });

    test('structural problems surface as ProjectFormatException', () {
      expect(
        () => ProjectFormat.decode('{"formatVersion":1}'),
        throwsA(isA<ProjectFormatException>()),
      );
      expect(() => ProjectFormat.decode('[1,2]'), throwsA(isA<ProjectFormatException>()));
      expect(() => ProjectFormat.decode('{"layers":'), throwsA(isA<ProjectFormatException>()));
    });

    test('audio: raw base64, data URL prefix, missing filename', () {
      final bytes = [1, 2, 3, 4, 250];
      var p = load(
        envelope(
          [vectorLayer(1)],
          extra: {'audioData': base64Encode(bytes), 'audioFilename': 'track.mp3'},
        ),
      );
      expect(p.audio!.id, 'audio');
      expect(p.audio!.name, 'track.mp3');
      expect(p.audio!.mime, 'audio/mpeg');
      expect(p.audio!.bytes, bytes);

      p = load(
        envelope(
          [vectorLayer(1)],
          extra: {
            'audioData': 'data:audio/wav;base64,${base64Encode(bytes)}',
            'audioFilename': 'Song.WAV',
          },
        ),
      );
      expect(p.audio!.mime, 'audio/wav');
      expect(p.audio!.bytes, bytes);

      p = load(
        envelope(
          [vectorLayer(1)],
          extra: {
            'audioData': 'data:audio/x-thing;base64,${base64Encode(bytes)}',
            'audioFilename': 'noext',
          },
        ),
      );
      expect(p.audio!.mime, 'audio/x-thing');

      p = load(
        envelope(
          [vectorLayer(1)],
          extra: {'audioData': base64Encode(bytes), 'audioFilename': null},
        ),
      );
      expect(p.audio, isNull);

      p = load(
        envelope(
          [vectorLayer(1)],
          extra: {'audioData': '!!!not base64!!!', 'audioFilename': 'a.mp3'},
        ),
      );
      expect(p.audio, isNull);
    });
  });

  group('cfg', () {
    test('maps every key', () {
      final p = load(
        envelope(
          [vectorLayer(1)],
          extra: {
            'cfg': {
              'autoStroke': false,
              'autoFill': true,
              'brushSize': 12,
              'brushSpacing': 80,
              'brushRotation': 30,
              'brushAngleJitter': 40,
              'brushPosJitter': 15,
              'showBrushGuide': false,
              'smooth': 5,
              'strokeCol': '#112233',
              'fillCol': '#ffeedd',
              'tex': 'Cinemint Brush.png',
              'onion': true,
              'onionIsolate': true,
              'pressure': true,
              'grain': true,
              'grainAmt': 33,
              'symmetryH': true,
              'symmetryV': true,
              'symmetryHPos': 100,
              'symmetryVPos': 200,
              'showGrid': true,
              'gridSize': 32,
              'showSafeZone': true,
              'showCenter': true,
              'guideOpacity': 70,
              'someUnknownKey': 1,
            },
          },
        ),
      );
      final b = p.brush;
      expect(b.autoStroke, isFalse);
      expect(b.autoFill, isTrue);
      expect(b.size, 12);
      expect(b.spacing, 80);
      expect(b.rotation, 30);
      expect(b.angleJitter, 40);
      expect(b.posJitter, 15);
      expect(b.showGuide, isFalse);
      expect(b.smooth, 5);
      expect(b.strokeColor.toHex(), '#112233');
      expect(b.fillColor.toHex(), '#ffeedd');
      expect(b.texture, 'Cinemint Brush.png');
      expect(b.onion, isTrue);
      expect(b.onionIsolate, isTrue);
      expect(b.pressure, isTrue);
      expect(b.grain, isTrue);
      expect(b.grainAmount, 33);
      expect(b.symmetryH, isTrue);
      expect(b.symmetryV, isTrue);
      expect(b.symmetryHPos, 100);
      expect(b.symmetryVPos, 200);
      expect(b.showGrid, isTrue);
      expect(b.gridSize, 32);
      expect(b.showSafeZone, isTrue);
      expect(b.showCenter, isTrue);
      expect(b.guideOpacity, 70);
    });

    test('missing keys and tex none fall back to defaults', () {
      const d = BrushSettings();
      for (final cfg in <Object?>[
        {'tex': 'none'},
        <String, dynamic>{},
        null,
        [1, 2],
        'cfg',
      ]) {
        final b = load(envelope([vectorLayer(1)], extra: {'cfg': cfg})).brush;
        expect(b.texture, isNull);
        expect(b.size, d.size);
        expect(b.spacing, d.spacing);
        expect(b.smooth, d.smooth);
        expect(b.strokeColor, d.strokeColor);
        expect(b.fillColor, d.fillColor);
        expect(b.angleJitter, d.angleJitter);
        expect(b.gridSize, d.gridSize);
        expect(b.guideOpacity, d.guideOpacity);
        expect(b.symmetryHPos, isNull);
        expect(b.showGuide, d.showGuide);
      }
    });

    test('bad values are ignored', () {
      final b = load(
        envelope(
          [vectorLayer(1)],
          extra: {
            'cfg': {'brushSize': 'big', 'strokeCol': 42, 'fillCol': '#zzz', 'smooth': 99},
          },
        ),
      ).brush;
      expect(b.size, 4);
      expect(b.strokeColor, Rgba.black);
      expect(b.fillColor, const BrushSettings().fillColor);
      expect(b.smooth, 5);
    });
  });

  group('layers', () {
    test('properties, tweens, loops, transforms, wobble', () {
      final p = load(
        envelope([
          vectorLayer(
            1,
            extra: {
              'name': 'Ink',
              'vis': false,
              'opacity': 0.4,
              'colorTag': 'red',
              'locked': true,
              'blendMode': 'multiply',
              'reference': true,
              'wobble': {'enabled': true, 'offset': 5, 'scale': 2, 'stroke': false},
              'frames': {'0': [], '4': [], '9': [], 'x': [], '-1': []},
              'tweens': {'0': true, '4': false, '9': true},
              'loops': {
                '9': {'active': true, 'mode': 'absolute', 'val': 2},
                '4': {'active': false, 'mode': 'relative', 'val': 3},
              },
              'transforms': {
                '0': {'x': 5, 'y': -5, 'scaleX': 2, 'scaleY': 0.5, 'rotation': 90},
              },
            },
          ),
        ]),
      );
      final l = p.drawLayer(1)!;
      expect(l.name, 'Ink');
      expect(l.visible, isFalse);
      expect(l.opacity, 0.4);
      expect(l.colorTag, 'red');
      expect(l.locked, isTrue);
      expect(l.blendMode, BlendMode.multiply);
      expect(l.reference, isTrue);
      expect(l.layerKind, LayerKind.vector);
      expect(l.wobble, const WobbleConfig(enabled: true, offset: 5, scale: 2, stroke: false));
      expect(l.frames.keys.toList(), [0, 4, 9]);
      expect(l.tweens, {0, 9});
      expect(l.loops[9], const LoopConfig(active: true, mode: LoopMode.absolute, value: 2));
      expect(l.loops[4], const LoopConfig(active: false, mode: LoopMode.relative, value: 3));
      expect(
        l.transforms[0],
        const LayerTransform(x: 5, y: -5, scaleX: 2, scaleY: 0.5, rotation: 90),
      );
    });

    test('old files: missing settings default', () {
      final p = load(
        envelope([
          {
            'id': 1,
            'name': 'Old',
            'type': 'vector',
            'vis': true,
            'z': 0,
            'frames': {'0': []},
          },
          {'id': 2, 'name': 'No frames', 'type': 'vector'},
        ]),
      );
      final l = p.drawLayer(1)!;
      expect(l.parentId, isNull);
      expect(l.blendMode, BlendMode.normal);
      expect(l.locked, isFalse);
      expect(l.reference, isFalse);
      expect(l.colorTag, 'none');
      expect(l.wobble, const WobbleConfig());
      expect(l.tweens, isEmpty);
      expect(l.loops, isEmpty);
      expect(l.transforms, isEmpty);
      expect(p.drawLayer(2)!.frames, isEmpty);
    });

    test('fractional z is re-ranked per parent', () {
      final p = load(
        envelope([
          vectorLayer(1, z: 0),
          vectorLayer(2, z: 2),
          vectorLayer(3, z: 0.5),
          {'id': 7, 'type': 'folder', 'kind': 'normal', 'name': 'F', 'vis': true, 'z': 1},
          vectorLayer(4, z: 3, parentId: 7),
          vectorLayer(5, z: -1, parentId: 7),
          vectorLayer(6, z: 3, parentId: 7), // tie: file order
          vectorLayer(8, parentId: 99), // dangling parent → root
          vectorLayer(9, z: 'x', parentId: 1), // parent is not a folder → root
        ]),
      );
      int z(int id) => p.byId(id)!.z;
      expect(p.byId(8)!.parentId, isNull);
      expect(p.byId(9)!.parentId, isNull);
      // Root: 1(0), 8(0), 9(0 by default), 3(0.5), 7(1), 2(2)
      expect([z(1), z(8), z(9), z(3), z(7), z(2)], [0, 1, 2, 3, 4, 5]);
      expect([z(5), z(4), z(6)], [0, 1, 2]);
      expect(p.byId(4)!.parentId, 7);
    });

    test('parent cycles are broken', () {
      final p = load(
        envelope([
          {'id': 1, 'type': 'folder', 'name': 'A', 'parentId': 2},
          {'id': 2, 'type': 'folder', 'name': 'B', 'parentId': 1},
          vectorLayer(3, parentId: 2),
        ]),
      );
      expect(p.layers, hasLength(3));
      final roots = p.layers.where((l) => l.parentId == null);
      expect(roots, isNotEmpty);
    });

    test('folders and switch folders', () {
      final p = load(
        envelope([
          {
            'id': 7,
            'type': 'folder',
            'kind': 'switch',
            'name': 'Mouth',
            'vis': true,
            'z': 0,
            'parentId': null,
            'collapsed': true,
            'colorTag': 'blue',
            'opacity': 0.5,
            'cache': {},
            'switch': {
              'frames': {'0': 8, '6': 9, 'x': 1},
            },
          },
          {
            'id': 10,
            'type': 'folder',
            'kind': 'normal',
            'name': 'Group',
            'vis': false,
            'z': 1,
            'collapsed': false,
          },
          {'id': 11, 'type': 'folder', 'kind': 'group', 'name': 'G2', 'z': 2},
          vectorLayer(8, parentId: 7),
          vectorLayer(9, parentId: 7, z: 1),
        ]),
      );
      final sw = p.byId(7) as FolderNode;
      expect(sw.isSwitch, isTrue);
      expect(sw.expanded, isFalse);
      expect(sw.colorTag, 'blue');
      expect(sw.opacity, 0.5);
      expect(sw.switchKeys, {0: 8, 6: 9});
      final g = p.byId(10) as FolderNode;
      expect(g.folderKind, FolderKind.group);
      expect(g.expanded, isTrue);
      expect(g.visible, isFalse);
      expect(g.opacity, 1);
      expect((p.byId(11) as FolderNode).folderKind, FolderKind.group);
    });

    test('image layers extract their bitmap into an asset', () {
      final png = [137, 80, 78, 71, 13, 10, 26, 10];
      final p = load(
        envelope([
          {
            ...vectorLayer(5),
            'type': 'image',
            'name': 'Ref',
            'imgData': 'data:image/jpeg;base64,${base64Encode(png)}',
            'frames': {
              '0': [],
              '3': {
                'matrix': [2, 0, 0, 2, 100, 50],
              },
              '6': {
                'matrix': [1, 0, 0, 1, 0, 0],
              },
            },
          },
          {...vectorLayer(6), 'type': 'image', 'imgData': null},
          {...vectorLayer(7), 'type': 'image', 'imgData': 'data:image/svg+xml,%3Csvg%2F%3E'},
        ]),
      );
      final l = p.drawLayer(5)!;
      expect(l.isImage, isTrue);
      expect(l.imageId, 'img5');
      final a = p.assets['img5']!;
      expect(a.mime, 'image/jpeg');
      expect(a.bytes, png);
      expect(l.frames[0]!.imageMatrix, isNull);
      expect(l.frames[0]!.shapes, isEmpty);
      expect(l.frames[3]!.imageMatrix, const Affine(2, 0, 0, 2, 100, 50));
      // An explicit identity is NOT the same as "no transform" (centered).
      expect(l.frames[6]!.imageMatrix, Affine.identity);
      expect(p.drawLayer(6)!.imageId, isNull);
      expect(p.assets['img7']!.mime, 'image/svg+xml');
      expect(utf8.decode(p.assets['img7']!.bytes), '<svg/>');
      expect(p.assets, hasLength(2));
    });
  });

  group('robustness', () {
    test('malformed input never throws', () {
      final p = load(
        envelope(
          [
            'not a layer',
            42,
            null,
            {'name': 'no id'},
            {'id': 'abc'},
            vectorLayer(
              1,
              frames: {
                '0': [
                  'not json',
                  '42',
                  '"string"',
                  'null',
                  '[]',
                  '["Path"]',
                  '["Path", 5]',
                  '["Path", {"segments": "nope"}]',
                  '["Path", {"segments": [[1,2],[3,4]], "strokeColor": "garbage", "strokeWidth": "x"}]',
                  '["Unknown", {}]',
                  '["Group", {"children": 5}]',
                  '["Group", {"children": [1, "x", null, ["Path", {"segments": [[0,0],[1,1]]}]]}]',
                  '["CompoundPath", {"children": [["Path", {}]]}]',
                  '["Shape", {"type": "star"}]',
                  '["Shape", {"type": "circle"}]',
                  '{"__texStroke": true, "tex": "a", "pressurePoints": "x", "pathJSON": 7}',
                  '{"__texStroke": true, "tex": "a", "pressurePoints": [{"x": "a"}, 5]}',
                  '{"other": 1}',
                  '["Path", {"matrix": [1,2,3], "segments": [[0,0],[1,1]]}]',
                  '["Path", {"matrix": [0,0,0,0,0,0], "segments": [[0,0],[1,1]], "strokeColor": [0,0,0]}]',
                  123,
                  null,
                  ['Path', 'x'],
                ],
                '1': 'not a list',
                '2': {
                  'matrix': [1],
                },
              },
            ),
            vectorLayer(1, frames: {'5': []}), // duplicate id: ignored
            {
              'id': 2,
              'type': 'vector',
              'frames': 'oops',
              'tweens': 'x',
              'loops': [1],
              'transforms': 3,
              'wobble': 'w',
              'vis': 'yes',
              'opacity': 'half',
              'blendMode': 7,
              'name': 9,
            },
            {'id': 3, 'type': 'folder', 'switch': 'x', 'collapsed': 'no'},
            {
              'id': 4,
              'type': 'image',
              'imgData': 'data:image/png;base64',
              'frames': {'0': 'x'},
            },
            {'id': 5, 'type': 'image', 'imgData': 'data:image/png;base64,@@@@', 'frames': {}},
          ],
          extra: {
            'canvas': 'big',
            'tl': [1],
            'nextId': 'n',
            'onions': {'a': 1},
            'camera': {'frames': 5},
            'audioData': 7,
            'audioFilename': [],
          },
        ),
      );
      expect(p.layers.map((l) => l.id).toList(), [1, 2, 3, 4, 5]);
      final f0 = p.drawLayer(1)!.frames[0]!.shapes;
      // Survivors: 2-point path with defaults, group child path, the 2nd
      // texture stroke is dropped (no valid points), matrix-garbage path, and
      // the degenerate zero-matrix path.
      expect(f0.whereType<PathShape>().length, greaterThanOrEqualTo(3));
      final garbageStyled = f0.first as PathShape;
      expect(garbageStyled.strokeColor, isNull);
      expect(garbageStyled.strokeWidth, 1);
      expect(p.drawLayer(1)!.frames[1]!.shapes, isEmpty);
      expect(p.drawLayer(1)!.frames.containsKey(5), isFalse);
      final l2 = p.drawLayer(2)!;
      expect(l2.frames, isEmpty);
      expect(l2.name, 'Layer 2');
      expect(l2.visible, isTrue);
      expect(l2.opacity, 1);
      expect(l2.blendMode, BlendMode.normal);
      expect((p.byId(3) as FolderNode).expanded, isTrue);
      expect(p.drawLayer(4)!.imageId, isNull);
      expect(p.drawLayer(4)!.frames[0]!.imageMatrix, isNull);
      expect(p.drawLayer(5)!.imageId, isNull);
      expect(p.width, 640);
      expect(p.nextId, 6);
      expect(p.onions, Project().onions);
      expect(p.audio, isNull);
    });

    test('Paper dictionary wrapper is unwrapped', () {
      final shapes = frameShapes([
        [
          ['dictionary', {}],
          jsonDecode(exA),
        ],
      ]);
      expect(shapes.single, isA<PathShape>());
    });
  });

  group('round trip', () {
    test('v1 → v2 → v2 preserves key fields', () {
      final png = List<int>.generate(32, (i) => i * 7 % 256);
      final audio = List<int>.generate(64, (i) => 255 - i);
      final v1 = envelope(
        [
          {
            'id': 7,
            'type': 'folder',
            'kind': 'switch',
            'name': 'Mouth',
            'vis': true,
            'z': 1,
            'parentId': null,
            'collapsed': true,
            'colorTag': 'green',
            'opacity': 0.8,
            'cache': {},
            'switch': {
              'frames': {'0': 2, '5': 3},
            },
          },
          vectorLayer(
            1,
            z: 0,
            frames: {
              '0': [
                exA,
                exB,
                square(),
                exD,
                exE,
                exH,
                texPath,
                texPressure,
                exI,
              ].map((e) => e is String ? e : jsonEncode(e)).toList(),
              '3': [exC, jsonEncode(square()), exG],
              '8': <String>[],
            },
            extra: {
              'tweens': {'0': true, '3': false},
              'loops': {
                '8': {'active': true, 'mode': 'relative', 'val': 3},
              },
              'transforms': {
                '0': {'x': 1, 'y': 2, 'scaleX': 1.5, 'scaleY': 1.5, 'rotation': 10},
              },
              'blendMode': 'screen',
              'wobble': {
                'enabled': true,
                'offset': 2,
                'scale': 1.0,
                'stroke': true,
                'fill': false,
                'perFrame': true,
              },
            },
          ),
          vectorLayer(2, z: 0.5, parentId: 7),
          vectorLayer(3, z: 0.25, parentId: 7),
          {
            ...vectorLayer(4, z: 2),
            'type': 'image',
            'imgData': 'data:image/png;base64,${base64Encode(png)}',
            'frames': {
              '0': [],
              '2': {
                'matrix': [0.5, 0, 0, 0.5, 320, 240],
              },
            },
          },
        ],
        extra: {
          'canvas': {'w': 1280, 'h': 720},
          'tl': {'frame': 3, 'max': 48, 'fps': 24, 'playing': false},
          'nextId': 12,
          'cfg': {
            'brushSize': 9,
            'brushSpacing': 40,
            'smooth': 2,
            'strokeCol': '#123456',
            'tex': 'Cinemint Brush.png',
            'pressure': true,
          },
          'onions': [
            {'rel': true, 'val': -1, 'op': 16, 'top': false},
            {'rel': true, 'val': 2, 'op': 10, 'top': true},
          ],
          'camera': {
            'frames': {
              '0': {'x': 640, 'y': 360, 'zoom': 1, 'rotation': 0},
              '24': {'x': 700, 'y': 300, 'zoom': 1.5, 'rotation': -15},
            },
          },
          'audioData': base64Encode(audio),
          'audioFilename': 'voice.ogg',
        },
      );

      final a = ProjectFormat.decode(const JsonEncoder.withIndent('  ').convert(v1));
      final encoded = ProjectFormat.encode(a);
      expect((jsonDecode(encoded) as Map)['formatVersion'], 2);
      final b = ProjectFormat.decode(encoded);

      for (final p in [a, b]) {
        expect(p.width, 1280);
        expect(p.height, 720);
        expect(p.fps, 24);
        expect(p.length, 48);
        expect(p.nextId, 12);
        expect(p.brush.size, 9);
        expect(p.brush.spacing, 40);
        expect(p.brush.smooth, 2);
        expect(p.brush.strokeColor.toHex(), '#123456');
        expect(p.brush.texture, 'Cinemint Brush.png');
        expect(p.brush.pressure, isTrue);
        expect(p.onions, a.onions);
        expect(p.camera.keys.toList(), [0, 24]);
        expect(p.camera[24], const CameraKey(x: 700, y: 300, zoom: 1.5, rotation: -15));
        expect(p.audio!.name, 'voice.ogg');
        expect(p.audio!.mime, 'audio/ogg');
        expect(p.audio!.bytes, audio);
        expect(p.assets['img4']!.bytes, png);
        expect(p.assets['img4']!.mime, 'image/png');
        expect(p.layers.map((l) => l.id).toList(), [7, 1, 2, 3, 4]);
        expect(p.layers.map((l) => l.z).toList(), [1, 0, 1, 0, 2]);
        expect(p.layers.map((l) => l.parentId).toList(), [null, null, 7, 7, null]);

        final sw = p.byId(7) as FolderNode;
        expect(sw.isSwitch, isTrue);
        expect(sw.expanded, isFalse);
        expect(sw.switchKeys, {0: 2, 5: 3});
        expect(sw.opacity, 0.8);

        final l1 = p.drawLayer(1)!;
        expect(l1.blendMode, BlendMode.screen);
        expect(l1.wobble, const WobbleConfig(enabled: true, offset: 2, fill: false));
        expect(l1.tweens, {0});
        expect(l1.loops, {8: const LoopConfig(value: 3)});
        expect(l1.transforms[0]!.rotation, 10);
        expect(l1.frames.keys.toList(), [0, 3, 8]);

        final img = p.drawLayer(4)!;
        expect(img.imageId, 'img4');
        expect(img.frames[0]!.imageMatrix, isNull);
        expect(img.frames[2]!.imageMatrix, const Affine(0.5, 0, 0, 0.5, 320, 240));
      }

      // Frame contents survive the v2 round trip.
      final fa = a.drawLayer(1)!.frames, fb = b.drawLayer(1)!.frames;
      expect(fa[0]!.shapes.map((s) => s.runtimeType).toList(), [
        PathShape,
        PathShape,
        PathShape,
        PressureStroke,
        PathShape,
        PathShape,
        TextureStroke,
        TextureStroke,
      ]);
      expect(
        fb[0]!.shapes.map((s) => s.runtimeType).toList(),
        fa[0]!.shapes.map((s) => s.runtimeType).toList(),
      );
      _expectShapesClose(fa[0]!, fb[0]!);
      _expectShapesClose(fa[3]!, fb[3]!);
      expect((fb[3]!.shapes[1] as PathShape).hiddenEdges, {const EdgeRef(0, 0)});
      expect(fb[3]!.shapes, hasLength(2));
      expect(fb[8]!.shapes, isEmpty);

      // Encoding again is stable.
      expect(ProjectFormat.encode(b), encoded);
    });
  });
}

void _expectShapesClose(Drawing a, Drawing b) {
  expect(b.shapes.length, a.shapes.length);
  for (var i = 0; i < a.shapes.length; i++) {
    final x = a.shapes[i], y = b.shapes[i];
    expect(y.opacity, closeTo(x.opacity, 1e-9));
    switch ((x, y)) {
      case (final PathShape x, final PathShape y):
        expect(y.strokeColor, x.strokeColor);
        expect(y.fillColor, x.fillColor);
        expect(y.strokeWidth, closeTo(x.strokeWidth, 1e-5));
        expect(y.cap, x.cap);
        expect(y.join, x.join);
        expect(y.evenOdd, x.evenOdd);
        expect(y.hiddenEdges, x.hiddenEdges);
        expect(y.subpaths.length, x.subpaths.length);
        for (var k = 0; k < x.subpaths.length; k++) {
          _expectPathClose(x.subpaths[k], y.subpaths[k]);
        }
      case (final PressureStroke x, final PressureStroke y):
        expect(y.color, x.color);
        expect(y.points.length, x.points.length);
        for (var k = 0; k < x.points.length; k++) {
          expect(y.points[k].point.distanceTo(x.points[k].point), lessThan(1e-4));
          expect(y.points[k].width, closeTo(x.points[k].width, 1e-5));
        }
      case (final TextureStroke x, final TextureStroke y):
        expect(y.texture, x.texture);
        expect(y.color, x.color);
        expect(y.size, x.size);
        expect(y.seed, x.seed);
        expect(y.spacing, x.spacing);
        expect(y.angleJitter, x.angleJitter);
        expect(y.pressures.length, x.pressures.length);
        _expectPathClose(x.guide, y.guide);
      default:
        fail('shape type mismatch at $i: ${x.runtimeType} vs ${y.runtimeType}');
    }
  }
}

void _expectPathClose(BezierPath x, BezierPath y) {
  expect(y.closed, x.closed);
  expect(y.segments.length, x.segments.length);
  for (var i = 0; i < x.segments.length; i++) {
    final s = x.segments[i], t = y.segments[i];
    expect(t.point.distanceTo(s.point), lessThan(1e-4));
    expect(t.handleIn.distanceTo(s.handleIn), lessThan(1e-4));
    expect(t.handleOut.distanceTo(s.handleOut), lessThan(1e-4));
  }
}
