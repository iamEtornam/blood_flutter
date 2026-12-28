@TestOn('mac-os')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:blood_flutter/src/compiler.dart';
import 'package:test/test.dart';

const fixture = 'test_fixtures/demo';
const command = 'dart run blood_flutter generate';

Matcher failsWith(Object message) =>
    throwsA(isA<BloodToolError>().having((e) => e.message, 'message', message));

void main() {
  test('out-of-date Dart code stops the build', () async {
    final temp = Directory.systemTemp.createTempSync('blood_flutter_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final demo = '${temp.path}/demo';
    for (final part in ['bin', 'blood', 'hook', 'lib', 'pubspec.yaml']) {
      Directory(demo).createSync();
      await runTool('cp', ['-R', '$fixture/$part', '$demo/$part']);
    }
    final pubspec = File('$demo/pubspec.yaml');
    pubspec.writeAsStringSync(
      pubspec.readAsStringSync().replaceFirst('../..', Directory.current.path),
    );
    await runTool('dart', ['pub', 'get', '--offline'], cwd: demo);
    Future<String> run() => runTool('dart', ['run', 'bin/sum.dart'], cwd: demo);

    expect(await run(), contains('sum 6'));

    // A new file, in a folder the first build already saw.
    final added = File('$demo/blood/api/added.blood')
      ..writeAsStringSync('namespace added\npub fn one() -> u8 { 1 }\n');
    await expectLater(run(), failsWith(contains(command)));
    added.deleteSync();
    expect(await run(), contains('sum 6'));

    final lib = File('$demo/blood/api/lib.blood');
    final source = lib.readAsStringSync();
    for (final (from, to) in [
      ('kids', 'children'),
      ('pub fn scale(', 'pub fn resize('),
    ]) {
      lib.writeAsStringSync(source.replaceAll(from, to));
      await expectLater(
        run(),
        failsWith(allOf(contains(command), isNot(contains('unbound_name')))),
      );
    }

    // A generated file left over from other Blood code, as after a partial
    // revert, even though the shared bridge file is current.
    final other = File('$demo/lib/src/blood/other.g.dart');
    final current = other.readAsStringSync();
    other.writeAsStringSync(
      current.replaceAll(RegExp('0x[0-9a-f]{8,}'), '0x1234'),
    );
    lib.writeAsStringSync(source);
    await expectLater(run(), failsWith(contains(command)));
    other.writeAsStringSync(current);
    expect(await run(), contains('sum 6'));

    // Changing only a function body needs no new Dart code.
    lib.writeAsStringSync(source.replaceFirst('p.age < 18', 'p.age < 21'));
    expect(await run(), contains('sum 6'));

    File('$demo/lib/src/blood/blood_bridge.g.dart').deleteSync();
    await expectLater(run(), failsWith(contains(command)));
  });
}
