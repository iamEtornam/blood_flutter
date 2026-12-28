import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

import 'compiler.dart';
import 'emit_blood.dart';
import 'emit_dart.dart';
import 'schema.dart';

/// Compiles the `blood/` folder and bundles it with the app.
///
/// Call it from `hook/build.dart`:
///
/// ```dart
/// import 'package:blood_flutter/hook.dart';
///
/// void main(List<String> args) => buildBlood(args);
/// ```
Future<void> buildBlood(List<String> args) =>
    build(args, (input, output) async {
      if (!input.config.buildCodeAssets) return;
      final code = input.config.code;
      final target = _target(code);
      if (target == null) {
        stderr.writeln(
          'blood_flutter: no Blood code for ${code.targetOS} '
          '${code.targetArchitecture}. Calls into Blood will throw there.',
        );
        return;
      }
      try {
        await _build(input, output, target);
      } on BloodToolError catch (e) {
        throw BuildError(message: e.message);
      }
    });

typedef _Target = ({String blood, String sdk, String triple});

_Target? _target(CodeConfig code) {
  if (code.targetArchitecture != Architecture.arm64) return null;
  return switch (code.targetOS) {
    OS.macOS => (
      blood: 'macos-arm64',
      sdk: 'macosx',
      triple: 'arm64-apple-macos15.0',
    ),
    OS.iOS when code.iOS.targetSdk == IOSSdk.iPhoneSimulator => (
      blood: 'ios-sim-arm64',
      sdk: 'iphonesimulator',
      triple: 'arm64-apple-ios17.4-simulator',
    ),
    OS.iOS => (
      blood: 'ios-arm64',
      sdk: 'iphoneos',
      triple: 'arm64-apple-ios17.4',
    ),
    _ => null,
  };
}

Future<void> _build(
  BuildInput input,
  BuildOutputBuilder output,
  _Target target,
) async {
  final package = input.packageName;
  final source = Directory.fromUri(input.packageRoot.resolve('blood/'));
  if (!source.existsSync()) {
    throw BloodToolError(
      'There is no blood folder in $package. '
      'Run: dart run blood_flutter init',
    );
  }
  final generated = Directory.fromUri(
    input.packageRoot.resolve('lib/src/blood/'),
  );
  // A folder counts as changed when a file is added or removed directly in it,
  // so every folder has to be listed.
  output.dependencies.addAll([
    source.uri,
    for (final entity in source.listSync(recursive: true)) entity.uri,
    generated.uri,
    if (generated.existsSync())
      for (final entity in generated.listSync()) entity.uri,
  ]);

  final blood = await BloodCompiler.find(
    configuredPath: input.userDefines.path('blood_path')?.toFilePath(),
  );
  final schema = await readSchema(blood, _path(source.uri));
  _checkGenerated(generated, schema, package);

  final out = _path(input.outputDirectory);
  final workspace = '$out/blood';
  final archive = '$out/lib$package.a';
  final library = '$out/lib$package.dylib';
  await writeBuildWorkspace(
    bloodDir: _path(source.uri),
    outDir: workspace,
    schema: schema,
    package: package,
  );
  await blood.run([
    'build',
    bridgePackage,
    '--release',
    '--emit',
    'staticlib',
    '--rt-prefix',
    package,
    '--target',
    target.blood,
    '-o',
    archive,
  ], cwd: workspace);
  // Blood can't make iOS dylibs, and its macOS ones leave no room for the
  // new install name Flutter gives them, so clang wraps a static library.
  await runTool('xcrun', [
    '--sdk',
    target.sdk,
    'clang',
    '-dynamiclib',
    '-target',
    target.triple,
    '-Wl,-force_load,$archive',
    '-Wl,-headerpad_max_install_names',
    '-install_name',
    '@rpath/lib$package.dylib',
    '-o',
    library,
  ]);
  output.assets.code.add(
    CodeAsset(
      package: package,
      name: 'src/blood/bridge',
      linkMode: DynamicLoadingBundled(),
      file: Uri.file(library),
    ),
  );
}

String _path(Uri directory) {
  final path = directory.toFilePath();
  return path.endsWith('/') ? path.substring(0, path.length - 1) : path;
}

/// Stops the build if any Dart file was generated from other Blood code.
void _checkGenerated(Directory generated, Schema schema, String package) {
  String read(String name) {
    final file = File.fromUri(generated.uri.resolve(name));
    return file.existsSync() ? file.readAsStringSync() : '';
  }

  if (emitDart(
        schema,
        package,
      ).keys.every((name) => read(name).contains(schemaHashLine(schema))) &&
      read(bridgeFile).contains("'${assetId(package)}'")) {
    return;
  }
  throw BloodToolError(
    'The Dart code for blood/ is missing or out of date. '
    'Run: dart run blood_flutter generate',
  );
}
