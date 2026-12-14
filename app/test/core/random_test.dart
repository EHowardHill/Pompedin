import 'package:flutter_test/flutter_test.dart';
import 'package:pompedin/core/util/random.dart';

void main() {
  // Reference values produced by the original JavaScript VF.seededRandom.
  const expected = <int, List<double>>{
    0: [0.26642920868471265, 0.24474394996650517, 0.07561870058998466, 0.3935792436823249],
    1: [0.6270739405881613, 0.9623229901771992, 0.20461428072303534, 0.8641951757017523],
    42: [0.6011037519201636, 0.7222282357979566, 0.23807398579083383, 0.2276245215907693],
    123456789: [0.2577907438389957, 0.14892843319103122, 0.6469616524409503, 0.036516410764306784],
    -5: [0.48384718922898173, 0.9986138024833053, 0.9428050820715725, 0.0866365535184741],
  };

  expected.forEach((seed, values) {
    test('seed $seed matches the JS implementation bit-for-bit', () {
      final r = SeededRandom(seed);
      for (final v in values) {
        expect(r.next(), v);
      }
    });
  });
}
