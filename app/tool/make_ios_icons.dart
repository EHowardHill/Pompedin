// Regenerates the iOS app icons from assets/icon/app-icon.png.
//   dart run tool/make_ios_icons.dart
// iOS icons must be opaque, so the artwork is composited on white with a
// small margin; iOS applies its own rounded mask.
import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;

void main() {
  final src = img.decodePng(File('assets/icon/app-icon.png').readAsBytesSync())!;
  final dir = Directory('ios/Runner/Assets.xcassets/AppIcon.appiconset');
  final contents = jsonDecode(File('${dir.path}/Contents.json').readAsStringSync()) as Map;
  final done = <String>{};
  for (final e in (contents['images'] as List).cast<Map>()) {
    final name = e['filename'] as String?;
    if (name == null || !done.add(name)) continue;
    final pt = double.parse((e['size'] as String).split('x').first);
    final scale = int.parse((e['scale'] as String).replaceAll('x', ''));
    final px = (pt * scale).round();
    final canvas = img.Image(width: px, height: px, numChannels: 3)
      ..clear(img.ColorRgb8(255, 255, 255));
    final inner = (px * 0.86).round();
    final art = img.copyResize(
      src,
      width: inner,
      height: inner,
      interpolation: img.Interpolation.average,
    );
    img.compositeImage(canvas, art, dstX: (px - inner) ~/ 2, dstY: (px - inner) ~/ 2);
    File('${dir.path}/$name').writeAsBytesSync(img.encodePng(canvas));
  }
  stdout.writeln('wrote ${done.length} icons');
}
