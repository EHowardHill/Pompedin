/// Seeded PRNG, bit-for-bit identical to the original `VF.seededRandom`
/// (a mulberry32 variant whose state is the mixed value itself), so wobble
/// and texture jitter replay deterministically and match Pompedin 1.x.
class SeededRandom {
  SeededRandom(int seed) : _t = (seed.toSigned(32) + 0x6D2B79F5).toSigned(32);

  int _t;

  static int _imul(int a, int b) => (a.toSigned(32) * b.toSigned(32)).toSigned(32);
  static int _ushr(int a, int n) => a.toUnsigned(32) >> n;

  double next() {
    var t = _t;
    t = _imul(t ^ _ushr(t, 15), t | 1);
    t = (t ^ (t + _imul(t ^ _ushr(t, 7), t | 61))).toSigned(32);
    _t = t;
    return (t ^ _ushr(t, 14)).toUnsigned(32) / 4294967296.0;
  }
}
