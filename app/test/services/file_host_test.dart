import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pompedin/services/platform/file_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late MobileFileHost host;

  setUp(() {
    root = Directory.systemTemp.createTempSync('pomp_host');
    host = MobileFileHost(
      documentsDir: p.join(root.path, 'Documents'),
      tempDir: p.join(root.path, 'tmp'),
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  File write(String path, String content) => File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  test('is document-based; desktop is not', () {
    expect(host.documentBased, isTrue);
    expect(const DesktopFileHost().documentBased, isFalse);
  });

  test('projectPath cleans the name and adds one extension', () {
    String name(String n) => p.basename(host.projectPath(n, 'pompedin'));
    expect(name('Waves'), 'Waves.pompedin');
    expect(name('  a/b:c  '), 'a-b-c.pompedin');
    expect(name('Walk.pompedin'), 'Walk.pompedin');
    expect(name('   '), 'Untitled.pompedin');
  });

  test('adopt copies into Documents, reusing identical files', () {
    final outside = write(p.join(root.path, 'Inbox', 'Walk.pompedin'), 'one');
    final first = host.adopt(outside.path);
    expect(first, p.join(host.documentsDir, 'Walk.pompedin'));
    expect(File(first).readAsStringSync(), 'one');

    expect(host.adopt(outside.path), first, reason: 'same content is not duplicated');

    outside.writeAsStringSync('two');
    expect(p.basename(host.adopt(outside.path)), 'Walk 2.pompedin');
    expect(host.adopt(first), first, reason: 'files already inside stay put');
  });

  test('relocate finds a project after the container moved', () {
    final now = write(p.join(host.documentsDir, 'Walk.pompedin'), 'x');
    expect(host.relocate(now.path), now.path);
    expect(host.relocate('/old/container/Documents/Walk.pompedin'), now.path);
    expect(host.relocate('/old/container/Documents/Gone.pompedin'), isNull);
  });

  test('exports go to a fresh folder and are shared, folders expanded', () async {
    final shared = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('pompedin/media'),
      (call) async {
        shared.add(call.arguments);
        return call.method == 'share';
      },
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('pompedin/media'), null),
    );

    final gif = (await host.exportPath('Walk.gif', const XTypeGroup()))!;
    expect(p.dirname(gif), p.join(host.tempDir, 'Exports'));
    write(gif, 'gif');
    final frames = (await host.exportDirectory())!;
    expect(File(gif).existsSync(), isFalse, reason: 'each export starts clean');
    write(p.join(frames, 'b.png'), 'b');
    write(p.join(frames, 'a.png'), 'a');

    expect(await host.deliver([frames]), isTrue);
    expect((shared.single! as Map)['paths'], [p.join(frames, 'a.png'), p.join(frames, 'b.png')]);
  });
}
