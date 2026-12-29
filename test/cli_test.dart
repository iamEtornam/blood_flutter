@TestOn('mac-os')
library;

import 'dart:io';

import 'package:blood_flutter/src/cli.dart';
import 'package:blood_flutter/src/emit_dart.dart';
import 'package:test/test.dart';

void main() {
  late String dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('blood_flutter_').path;
    File('$dir/pubspec.yaml').writeAsStringSync('name: my_app\n');
  });
  tearDown(() => Directory(dir).deleteSync(recursive: true));

  Future<(int, String, String)> cli(List<String> args) async {
    final out = StringBuffer(), err = StringBuffer();
    final code = await runCli(args, projectDir: dir, out: out, err: err);
    return (code, '$out', '$err');
  }

  File file(String path) => File('$dir/$path');
  void write(String path, String text) => file(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  /// Every generated file by name.
  Map<String, String> generated() => {
    for (final f in Directory('$dir/lib/src/blood').listSync().cast<File>())
      f.uri.pathSegments.last: f.readAsStringSync(),
  };

  test('init then generate works without edits', () async {
    final (code, out, err) = await cli(['init']);
    expect((code, err), (0, ''));
    expect(out, contains('dart run blood_flutter generate'));
    expect(
      file('hook/build.dart').readAsStringSync(),
      contains('buildBlood(args)'),
    );
    expect(
      file('blood/api/lib.blood').readAsStringSync(),
      contains('pub fn admit(move p: Person) -> Person fails { TooYoung }'),
    );

    final (code2, out2, err2) = await cli(['generate']);
    expect((code2, err2), (0, ''));
    expect(out2, contains('Bridged 1 function, skipped 0.'));
    expect(generated().keys, {'api.g.dart', 'blood_bridge.g.dart'});
    expect(generated()['api.g.dart'], contains('Person admit(Person p)'));
    // Formatted, so it doesn't show up in a project's format check.
    final format = Process.runSync('dart', [
      'format',
      '--output=none',
      '--set-exit-if-changed',
      '$dir/lib',
    ]);
    expect(format.exitCode, 0);
  });

  test('init never touches an existing setup', () async {
    for (final path in ['blood/keep.txt', 'hook/build.dart']) {
      write(path, 'mine');
      final before = Directory(dir).listSync(recursive: true).length;
      final (code, _, err) = await cli(['init']);
      expect(code, 1);
      expect(err, contains(path.startsWith('blood') ? 'blood' : path));
      expect(Directory(dir).listSync(recursive: true), hasLength(before));
      expect(file(path).readAsStringSync(), 'mine');
      Directory(file(path).parent.path).deleteSync(recursive: true);
    }
  });

  test('init says which minimum OS versions to raise', () async {
    const ios = 'ios/Runner.xcodeproj/project.pbxproj';
    const macos = 'macos/Runner.xcodeproj/project.pbxproj';
    write(ios, 'IPHONEOS_DEPLOYMENT_TARGET = 15.0;\n' * 3);
    write(macos, 'MACOSX_DEPLOYMENT_TARGET = 13.0;\n');
    final (code, out, _) = await cli(['init']);
    expect(code, 0);
    expect(out, contains('$ios: set IPHONEOS_DEPLOYMENT_TARGET to 17.4'));
    expect(out, contains('$macos: set MACOSX_DEPLOYMENT_TARGET to 15.0'));
    expect(
      file(ios).readAsStringSync(),
      startsWith('IPHONEOS_DEPLOYMENT_TARGET = 15.0;'),
    );

    Directory('$dir/blood').deleteSync(recursive: true);
    Directory('$dir/hook').deleteSync(recursive: true);
    write(ios, 'IPHONEOS_DEPLOYMENT_TARGET = 17.10;\n');
    write(macos, 'MACOSX_DEPLOYMENT_TARGET = 26;\n');
    expect((await cli(['init'])).$2, isNot(contains('DEPLOYMENT_TARGET')));
  });

  test('init says when to raise minSdk', () async {
    const kotlin = 'android/app/build.gradle.kts';
    const groovy = 'android/app/build.gradle';
    for (final (path, setting, isLow) in [
      (kotlin, 'minSdk = flutter.minSdkVersion', true),
      (kotlin, 'minSdk = 27', true),
      (kotlin, 'minSdk = 28', false),
      (kotlin, 'minSdk = 100', false),
      (groovy, 'minSdkVersion 21', true),
      (groovy, 'minSdkVersion 30', false),
    ]) {
      write(path, 'defaultConfig {\n    $setting\n}\n');
      final (code, out, _) = await cli(['init']);
      expect(code, 0);
      expect(
        out,
        isLow
            ? contains('Change $path: set minSdk to 28')
            : isNot(contains('minSdk')),
        reason: setting,
      );
      for (final folder in ['android', 'blood', 'hook']) {
        Directory('$dir/$folder').deleteSync(recursive: true);
      }
    }
  });

  test('generate reports skipped functions and follows renames', () async {
    await cli(['init']);
    await cli(['generate']);
    final lib = file('blood/api/lib.blood');
    lib.writeAsStringSync(
      '${lib.readAsStringSync().replaceFirst('pub fn admit', 'pub fn enter')}\n'
      'pub fn floats(v: [f64]) -> f64 { v[0] }\n',
    );
    final (code, out, err) = await cli(['generate']);
    expect(code, 0);
    expect(err, contains('api.floats: '));
    expect(out, contains('Bridged 1 function, skipped 1.'));
    expect(generated()['api.g.dart'], contains('Person enter('));
  });

  test('generate removes only its own old files', () async {
    await cli(['init']);
    write('blood/api/more.blood', 'namespace more\npub fn one() -> u8 { 1 }\n');
    await cli(['generate']);
    expect(generated().keys, contains('more.g.dart'));
    write('lib/src/blood/mine.g.dart', '// Mine.');
    write('lib/src/blood/notes.txt', 'Notes.');
    file('blood/api/more.blood').deleteSync();
    expect((await cli(['generate'])).$1, 0);
    expect(generated().keys, {
      'api.g.dart',
      'blood_bridge.g.dart',
      'mine.g.dart',
      'notes.txt',
    });
  });

  test('generate never overwrites a file it did not write', () async {
    await cli(['init']);
    write('lib/src/blood/api.g.dart', '// Mine.');
    final (code, _, err) = await cli(['generate']);
    expect(code, 1);
    expect(err, contains('lib/src/blood/api.g.dart'));
    expect(generated(), {'api.g.dart': '// Mine.'});
  });

  test('errors leave the generated files alone', () async {
    await cli(['init']);
    await cli(['generate']);
    final before = generated();
    final lib = file('blood/api/lib.blood');
    final source = lib.readAsStringSync();
    for (final (added, message) in [
      ('pub fn bad() -> i64 { "text" }', 'api/lib.blood:'),
      ('pub fn admit_async() { }', 'admit_async'),
      // Blood lists private fields like public ones, so only the check of
      // the finished bridge can find this.
      (
        '@derive(bind.Pack)\npub struct Hidden { priv n: u8 }\n'
            'pub fn hide() fails { Hidden } { }',
        'Hidden',
      ),
    ]) {
      lib.writeAsStringSync('$source\n$added\n');
      final (code, _, err) = await cli(['generate']);
      expect(code, 1, reason: added);
      expect(err, contains(message));
      expect(generated(), before);
    }
  });

  test('wrong usage prints help', () async {
    for (final args in [
      <String>[],
      ['nope'],
      ['init', 'extra'],
      ['generate', '--blood'],
    ]) {
      final (code, _, err) = await cli(args);
      expect(code, 64, reason: '$args');
      expect(err, contains('dart run blood_flutter generate'));
    }
    file('pubspec.yaml').deleteSync();
    final (code, _, err) = await cli(['init']);
    expect(code, 64);
    expect(err, contains('pubspec.yaml'));
  });

  test('--blood picks the compiler', () async {
    await cli(['init']);
    final (code, _, err) = await cli(['generate', '--blood', '$dir/no']);
    expect(code, 1);
    expect(err, contains('$dir/no'));
  });

  test('every generated file starts with the header', () async {
    await cli(['init']);
    await cli(['generate']);
    expect(generated().values, everyElement(startsWith(generatedHeader)));
  });
}
