@TestOn('mac-os')
library;

import 'dart:io';

import 'package:blood_flutter/src/compiler.dart';
import 'package:blood_flutter/src/schema.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('blood_flutter_'));
  tearDown(() => temp.deleteSync(recursive: true));

  /// Writes a script that stands in for the compiler and returns its path.
  String script(String path, String body) {
    final file = File('${temp.path}/$path')..createSync(recursive: true);
    file.writeAsStringSync('#!/bin/sh\n$body\n');
    Process.runSync('chmod', ['+x', file.path]);
    return file.path;
  }

  Future<String> which({String? configured, String? home, String? path}) async {
    final blood = await BloodCompiler.find(
      configuredPath: configured,
      environment: {'HOME': ?home, 'PATH': ?path},
    );
    return (await blood.run([], cwd: temp.path)).trim();
  }

  Matcher toolError(Object message) =>
      isA<BloodToolError>().having((e) => e.message, 'message', message);

  test('looks at the configured path, then HOME, then PATH', () async {
    final configured = script('mine/blood', 'echo configured');
    script('home/.blood/bin/blood', 'echo home');
    script('bin/blood', 'echo path');
    final home = '${temp.path}/home';
    final path = '${temp.path}/nothing:${temp.path}/bin';
    expect(
      await which(configured: configured, home: home, path: path),
      'configured',
    );
    expect(await which(home: home, path: path), 'home');
    expect(await which(home: temp.path, path: path), 'path');
    expect(await which(path: path), 'path');
  });

  test('a missing compiler says how to install it', () {
    expect(
      which(home: temp.path, path: temp.path),
      throwsA(
        toolError(
          allOf(contains('0.0.25'), contains('https://blood-lang.org')),
        ),
      ),
    );
  });

  test('a wrong configured path is an error, not a fallback', () {
    script('bin/blood', 'echo path');
    expect(
      which(configured: '${temp.path}/no', path: '${temp.path}/bin'),
      throwsA(toolError(contains('${temp.path}/no'))),
    );
  });

  test('a failing command reports stdout and stderr', () async {
    final path = script('blood', 'echo on-stdout; echo on-stderr >&2; exit 3');
    final blood = await BloodCompiler.find(configuredPath: path);
    expect(
      blood.run(['check'], cwd: temp.path),
      throwsA(toolError(allOf(contains('on-stdout'), contains('on-stderr')))),
    );
  });

  test('BLOOD_TOOLCHAIN cannot pick another version', () async {
    final path = script('blood', r'echo "uses $BLOOD_TOOLCHAIN"');
    final blood = await BloodCompiler.find(configuredPath: path);
    expect(await blood.run([], cwd: temp.path), contains('uses 0.0.25'));
  });

  test('refuses a workspace pinned to another version', () async {
    final path = script('blood', 'echo unused');
    final blood = await BloodCompiler.find(configuredPath: path);
    for (final (pin, message) in [
      ('toolchain: "0.0.24", ', allOf(contains('0.0.24'), contains('0.0.25'))),
      ('', contains('toolchain: "0.0.25"')),
    ]) {
      File('${temp.path}/workspace.blood')
          .writeAsStringSync('Workspace { ${pin}members: ["api"] }');
      await expectLater(
        readSchema(blood, temp.path),
        throwsA(toolError(message)),
      );
    }
  });

  test('reads the fixture with the real compiler', () async {
    final schema = await readSchema(
      await BloodCompiler.find(),
      'test_fixtures/demo/blood',
    );
    expect(schema.functions.map((f) => f.name), [
      'api.admit',
      'api.defaulted',
      'api.first',
      'api.odd',
      'api.rename',
      'api.scale',
      'api.shadow',
      'api.tree',
      'api.verify',
      'other.big',
      'other.echo',
      'other.flip',
      'other.nothing',
      'other.sum',
      'other.swap',
    ]);
    expect(schema.types.keys, {
      'api.BadName',
      'api.Future',
      'api.Person',
      'api.Shape',
      'api.TooYoung',
      'api.Tree',
      'other.Item',
      'other.Mode',
      'other.Wide',
    });
    for (final (name, reason) in [
      ('api.np', '@derive(bind.Pack)'),
      ('api.clock', 'uses services'),
      ('api.generic', 'generic'),
      ('api.TooYoung.show', 'method'),
      ('api.poke', 'mut'),
      ('api.floats', '[f64]'),
      ('api.nested', 'nested Option'),
      ('other.count', 'Vec<u8>'),
    ]) {
      expect(
        schema.warnings,
        contains(allOf(startsWith('$name:'), contains(reason))),
      );
    }
    expect(schema.warnings, hasLength(8));
  });

  test('a type error in Blood code is shown with its line', () async {
    Process.runSync('cp', ['-R', 'test_fixtures/demo/blood', temp.path]);
    File('${temp.path}/blood/api/broken.blood').writeAsStringSync(
      'namespace broken\npub fn broken() -> i64 { "text" }\n',
    );
    await expectLater(
      readSchema(await BloodCompiler.find(), '${temp.path}/blood'),
      throwsA(toolError(contains('api/broken.blood:2'))),
    );
  });
}
