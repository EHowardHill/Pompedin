/// Pure-Dart RGBA color (0..1 channels) used by the document model so the
/// model has no dependency on `dart:ui`.
class Rgba {
  const Rgba(this.r, this.g, this.b, [this.a = 1]);

  static const black = Rgba(0, 0, 0);
  static const white = Rgba(1, 1, 1);
  static const transparent = Rgba(0, 0, 0, 0);

  final double r, g, b, a;

  /// Parses `#rgb`, `#rrggbb`, `#rrggbbaa`, `rgb(...)` and `rgba(...)`.
  static Rgba? tryParse(String? s) {
    if (s == null) return null;
    var v = s.trim().toLowerCase();
    if (v.startsWith('#')) {
      v = v.substring(1);
      if (v.length == 3) v = v.split('').map((c) => '$c$c').join();
      if (v.length != 6 && v.length != 8) return null;
      final n = int.tryParse(v, radix: 16);
      if (n == null) return null;
      if (v.length == 6) {
        return Rgba(((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255);
      }
      return Rgba(
        ((n >> 24) & 255) / 255,
        ((n >> 16) & 255) / 255,
        ((n >> 8) & 255) / 255,
        (n & 255) / 255,
      );
    }
    final m = RegExp(r'^rgba?\(([^)]*)\)$').firstMatch(v);
    if (m != null) {
      final parts = m.group(1)!.split(',').map((e) => double.tryParse(e.trim())).toList();
      if (parts.length < 3 || parts.any((e) => e == null)) return null;
      return Rgba(
        parts[0]! / 255,
        parts[1]! / 255,
        parts[2]! / 255,
        parts.length > 3 ? parts[3]! : 1,
      );
    }
    return null;
  }

  static Rgba parse(String s, [Rgba fallback = black]) => tryParse(s) ?? fallback;

  /// Paper.js serializes colors as `[r,g,b]`, `[r,g,b,a]` (0..1), `['gray', g]`
  /// or `['rgb', r, g, b(, a)]`.
  static Rgba? fromPaper(Object? v) {
    if (v is String) return tryParse(v);
    if (v is! List || v.isEmpty) return null;
    var list = v;
    String? kind;
    if (list.first is String) {
      kind = list.first as String;
      list = list.sublist(1);
    }
    final nums = list.whereType<num>().map((e) => e.toDouble()).toList();
    if (kind == 'gray') {
      if (nums.isEmpty) return null;
      return Rgba(nums[0], nums[0], nums[0], nums.length > 1 ? nums[1] : 1);
    }
    if (nums.length < 3) return null;
    return Rgba(nums[0], nums[1], nums[2], nums.length > 3 ? nums[3] : 1);
  }

  int get _r8 => (r.clamp(0, 1) * 255).round();
  int get _g8 => (g.clamp(0, 1) * 255).round();
  int get _b8 => (b.clamp(0, 1) * 255).round();
  int get _a8 => (a.clamp(0, 1) * 255).round();

  /// ARGB32 for Flutter's `Color(int)`.
  int get argb32 => (_a8 << 24) | (_r8 << 16) | (_g8 << 8) | _b8;

  String toHex({bool withAlpha = false}) {
    String h(int v) => v.toRadixString(16).padLeft(2, '0');
    return '#${h(_r8)}${h(_g8)}${h(_b8)}${withAlpha ? h(_a8) : ''}';
  }

  Rgba withAlpha(double alpha) => Rgba(r, g, b, alpha);

  static Rgba lerp(Rgba x, Rgba y, double t) => Rgba(
    x.r + (y.r - x.r) * t,
    x.g + (y.g - x.g) * t,
    x.b + (y.b - x.b) * t,
    x.a + (y.a - x.a) * t,
  );

  List<double> toJson() => a == 1 ? [r, g, b] : [r, g, b, a];

  static Rgba fromJson(Object? v, [Rgba fallback = black]) => fromPaper(v) ?? fallback;

  @override
  bool operator ==(Object other) =>
      other is Rgba && other.r == r && other.g == g && other.b == b && other.a == a;

  @override
  int get hashCode => Object.hash(r, g, b, a);

  @override
  String toString() => toHex(withAlpha: a != 1);
}
