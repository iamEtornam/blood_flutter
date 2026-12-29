import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

/// Builds ../native with Blood and bundles the library with the app.
void main(List<String> args) => build(args, (input, output) async {
  if (!input.config.buildCodeAssets) return;
  final code = input.config.code;
  if (code.targetArchitecture != Architecture.arm64) {
    // A macOS release build also asks for x64, and Blood has no static
    // library for it.
    stderr.writeln(
      'blood_spike: no library for ${code.targetOS} '
      '${code.targetArchitecture}. Calls into Blood will throw there.',
    );
    return;
  }

  final native = input.packageRoot.resolve('../native/');
  String out(String name) => input.outputDirectory.resolve(name).toFilePath();
  Future<void> blood(
    String emit,
    String target,
    String file, [
    Map<String, String>? environment,
  ]) => _run(
    '${Platform.environment['HOME']}/.blood/bin/blood',
    [
      'build',
      'spike',
      '--release',
      '--emit',
      emit,
      '--target',
      target,
      '-o',
      file,
    ],
    directory: native.toFilePath(),
    environment: environment,
  );

  final String library;
  switch (code.targetOS) {
    case OS.macOS:
      library = out('libspike.dylib');
      final archive = out('libspike.a');
      // Blood's own dylib has no room for the long install name it gets when
      // tests run, so clang makes one from a static library.
      await blood('staticlib', 'macos-arm64', archive);
      await _run('xcrun', [
        ...['clang', '-dynamiclib', '-target', 'arm64-apple-macos15.0'],
        '-Wl,-force_load,$archive',
        '-Wl,-headerpad_max_install_names',
        ...['-install_name', '@rpath/libspike.dylib', '-o', library],
      ]);
    case OS.android:
      if (code.android.targetNdkApi < 28) {
        throw BuildError(message: 'Blood needs minSdk 28 or higher.');
      }
      library = out('libspike.so');
      // <ndk>/toolchains/llvm/prebuilt/<host>/bin/clang
      final ndk = code.cCompiler!.compiler.resolve('../../../../../');
      await blood('cdylib', 'android-arm64', library, {
        'ANDROID_NDK_HOME': ndk.toFilePath(),
      });
    default:
      throw BuildError(message: 'blood_spike does not support this system.');
  }

  output.assets.code.add(
    CodeAsset(
      package: input.packageName,
      name: 'src/bindings.g.dart',
      linkMode: DynamicLoadingBundled(),
      file: Uri.file(library),
    ),
  );
  output.dependencies.addAll([
    native.resolve('spike.blood'),
    native.resolve('package.blood'),
  ]);
});

Future<void> _run(
  String program,
  List<String> args, {
  String? directory,
  Map<String, String>? environment,
}) async {
  final result = await Process.run(
    program,
    args,
    workingDirectory: directory,
    environment: environment,
  );
  if (result.exitCode != 0) {
    throw BuildError(
      message:
          '$program ${args.join(' ')} failed:\n'
          '${result.stderr}${result.stdout}',
    );
  }
}
