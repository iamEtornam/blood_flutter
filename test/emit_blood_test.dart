@TestOn('mac-os')
library;

import 'dart:io';

import 'package:blood_flutter/src/compiler.dart';
import 'package:blood_flutter/src/emit_blood.dart';
import 'package:blood_flutter/src/schema.dart';
import 'package:test/test.dart';

import 'golden.dart';

const fixture = 'test/fixtures/demo/blood';

void main() {
  late Directory temp;
  late BloodCompiler blood;
  setUpAll(() async => blood = await BloodCompiler.find());
  setUp(() => temp = Directory.systemTemp.createTempSync('blood_flutter_'));
  tearDown(() => temp.deleteSync(recursive: true));

  /// Generates the bridge for [bloodDir] and has Blood check it.
  Future<void> check(String bloodDir) async {
    final out = '${temp.path}/workspace';
    await writeBuildWorkspace(
      bloodDir: bloodDir,
      outDir: out,
      schema: await readSchema(blood, bloodDir),
      package: 'demo',
    );
    await blood.run(['check', bridgePackage], cwd: out);
  }

  test('matches the expected bridge', () async {
    final schema = await readSchema(blood, fixture);
    expectGolden('test/golden/bridge.blood', emitBridge(schema, 'demo'));
  });

  test('the fixture bridge passes Blood checks, twice in a row', () async {
    await check(fixture);
    await check(fixture);
  });

  test('user names cannot clash with the bridge', () async {
    final dir = '${temp.path}/blood';
    Process.runSync('cp', ['-R', fixture, dir]);
    for (final name in ['bridge', 'r', 'v', 'out', 'args', 'h']) {
      File('$dir/api/$name.blood').writeAsStringSync('''
namespace $name
@derive(bind.Pack)
pub struct Bad { $name: u8, second: u8 }
@derive(bind.Pack)
pub enum Worse { A { $name: u8 }, B($name.Bad) }
pub fn f($name: u8, second: u8) -> u8 fails { Bad, Worse } { $name }
''');
    }
    await check(dir);
  });

  test('refuses a folder with the bridge name', () async {
    final dir = '${temp.path}/blood';
    Process.runSync('cp', ['-R', fixture, dir]);
    Directory('$dir/$bridgePackage').createSync();
    expect(check(dir), throwsA(isA<BloodToolError>()));
  });
}
