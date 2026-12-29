import 'dart:io';

import 'compiler.dart';
import 'emit_blood.dart';
import 'emit_dart.dart';
import 'schema.dart';

const _usage = '''
Run one of these in your project's folder, next to pubspec.yaml:

  dart run blood_flutter init
      Adds a blood/ folder with an example, and hook/build.dart.

  dart run blood_flutter generate [--blood <path>]
      Writes the Dart code for blood/ to lib/src/blood/.
      --blood picks a compiler other than the installed one.
''';

/// Runs one command and returns the exit code: 0 for success, 1 for failure
/// and 64 for wrong usage.
Future<int> runCli(
  List<String> args, {
  required String projectDir,
  required StringSink out,
  required StringSink err,
}) async {
  final command = switch (args) {
    ['init'] => (String package) => _init(projectDir, out),
    ['generate'] => (String package) => _generate(
      projectDir,
      package,
      out,
      err,
    ),
    ['generate', '--blood', final path] => (String package) => _generate(
      projectDir,
      package,
      out,
      err,
      bloodPath: path,
    ),
    _ => null,
  };
  if (command == null) {
    err.write(_usage);
    return 64;
  }
  final pubspec = File('$projectDir/pubspec.yaml');
  final package = pubspec.existsSync()
      ? RegExp(
          r'''^name:\s*["']?(\w+)''',
          multiLine: true,
        ).firstMatch(pubspec.readAsStringSync())?.group(1)
      : null;
  if (package == null) {
    err.write('There is no pubspec.yaml with a name here.\n\n$_usage');
    return 64;
  }
  try {
    await command(package);
    return 0;
  } on BloodToolError catch (e) {
    err.writeln(e.message);
  } on FileSystemException catch (e) {
    err.writeln(e);
  }
  return 1;
}

const _template = {
  'hook/build.dart': '''
import 'package:blood_flutter/hook.dart';

void main(List<String> args) => buildBlood(args);
''',
  'blood/workspace.blood':
      '''
Workspace { toolchain: "$supportedBloodVersion", members: ["api"] }
''',
  'blood/api/package.blood': '''
Package { name: "api", src: ".", caps: [] }
''',
  'blood/api/lib.blood': '''
namespace api

/// A person.
@derive(bind.Pack)
pub struct Person { name: str, age: u32, email: Option<str> }

@derive(bind.Pack)
pub struct TooYoung { age: u32 }

/// Admits an adult.
pub fn admit(move p: Person) -> Person fails { TooYoung } {
    if p.age < 18 { fail TooYoung { age: p.age } }
    p
}
''',
};

Future<void> _init(String dir, StringSink out) async {
  for (final path in ['blood', 'hook/build.dart']) {
    if (FileSystemEntity.typeSync('$dir/$path') !=
        FileSystemEntityType.notFound) {
      throw BloodToolError('$path already exists, so nothing was changed.');
    }
  }
  for (final MapEntry(key: path, value: text) in _template.entries) {
    File('$dir/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    out.writeln('Created $path');
  }
  for (final (path, setting, minimum) in [
    ('ios', 'IPHONEOS_DEPLOYMENT_TARGET', 17.4),
    ('macos', 'MACOSX_DEPLOYMENT_TARGET', 15.0),
  ]) {
    final project = '$path/Runner.xcodeproj/project.pbxproj';
    final file = File('$dir/$project');
    if (!file.existsSync()) continue;
    final versions = RegExp('$setting = (\\d+)(?:\\.(\\d+))?')
        .allMatches(file.readAsStringSync());
    if (versions.any((v) => _isBelow(v, minimum))) {
      out.writeln('Change $project: set $setting to $minimum');
    }
  }
  for (final path in [
    'android/app/build.gradle.kts',
    'android/app/build.gradle',
  ]) {
    final file = File('$dir/$path');
    if (!file.existsSync()) continue;
    final setting = RegExp(r'\bminSdk(?:Version)?\b[ =(]*([\w.]+)')
        .firstMatch(file.readAsStringSync())?[1];
    // Anything but a number is most likely Flutter's default, which is lower.
    if (setting != null && (int.tryParse(setting) ?? 0) < minAndroidSdk) {
      out.writeln('Change $path: set minSdk to $minAndroidSdk');
    }
  }
  out.writeln('Next, run: dart run blood_flutter generate');
}

bool _isBelow(RegExpMatch version, double minimum) {
  final major = int.parse(version[1]!), minor = int.parse(version[2] ?? '0');
  final [minMajor, minMinor] = '$minimum'.split('.').map(int.parse).toList();
  return major < minMajor || (major == minMajor && minor < minMinor);
}

Future<void> _generate(
  String dir,
  String package,
  StringSink out,
  StringSink err, {
  String? bloodPath,
}) async {
  final blood = await BloodCompiler.find(configuredPath: bloodPath);
  final schema = await readSchema(blood, '$dir/blood');
  final files = emitDart(schema, package);

  final target = Directory('$dir/lib/src/blood');
  final old = <String>{};
  if (target.existsSync()) {
    for (final file in target.listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (!name.endsWith('.g.dart')) continue;
      if (file.readAsStringSync().startsWith(generatedHeader)) {
        old.add(name);
      } else if (files.containsKey(name)) {
        throw BloodToolError(
          'lib/src/blood/$name was not written by blood_flutter. '
          'Move it, then run this again.',
        );
      }
    }
  }

  // Everything that can fail happens in a temporary folder first.
  final temp = await Directory.systemTemp.createTemp('blood_flutter_');
  try {
    final workspace = '${temp.path}/blood';
    await writeBuildWorkspace(
      bloodDir: '$dir/blood',
      outDir: workspace,
      schema: schema,
      package: package,
    );
    await blood.run(['check', bridgePackage], cwd: workspace);
    final staged = Directory('${temp.path}/dart')..createSync();
    files.forEach((name, text) {
      File('${staged.path}/$name').writeAsStringSync(text);
    });
    await runTool('${File(Platform.resolvedExecutable).parent.path}/dart', [
      'format',
      staged.path,
    ]);
    target.createSync(recursive: true);
    for (final name in files.keys) {
      File('${staged.path}/$name').copySync('${target.path}/$name');
    }
    for (final name in old.difference(files.keys.toSet())) {
      File('${target.path}/$name').deleteSync();
    }
  } finally {
    temp.deleteSync(recursive: true);
  }

  schema.warnings.forEach(err.writeln);
  final count = schema.functions.length;
  out.writeln(
    'Bridged $count ${count == 1 ? 'function' : 'functions'}, '
    'skipped ${schema.warnings.length}.',
  );
}
