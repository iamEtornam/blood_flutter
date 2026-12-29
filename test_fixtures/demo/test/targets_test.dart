/// Runs the build hook for targets other than this Mac.
@TestOn('mac-os')
library;

import 'dart:io';

import 'package:blood_flutter/hook.dart';
import 'package:code_assets/code_assets.dart';
import 'package:test/test.dart';

/// The newest Android NDK on this Mac, or null.
final Directory? ndk = () {
  final sdk =
      Platform.environment['ANDROID_HOME'] ??
      '${Platform.environment['HOME']}/Library/Android/sdk';
  final folder = Directory('$sdk/ndk');
  if (!folder.existsSync()) return null;
  final versions = folder.listSync().whereType<Directory>().toList()
    ..sort((a, b) => _major(a).compareTo(_major(b)));
  return versions.lastOrNull;
}();

int _major(Directory ndk) =>
    int.tryParse(ndk.path.split('/').last.split('.').first) ?? 0;

String tool(String name) =>
    '${ndk!.path}/toolchains/llvm/prebuilt/darwin-x86_64/bin/$name';

void main() {
  for (final (os, architecture) in [
    (OS.macOS, Architecture.x64),
    (OS.android, Architecture.arm),
    (OS.android, Architecture.x64),
    (OS.linux, Architecture.x64),
    (OS.iOS, Architecture.x64),
  ]) {
    test('$os $architecture builds without Blood', () async {
      await testCodeBuildHook(
        mainMethod: buildBlood,
        targetOS: os,
        targetArchitecture: architecture,
        targetIOSSdk: IOSSdk.iPhoneSimulator,
        check: (input, output) => expect(output.assets.code, isEmpty),
      );
    });
  }

  for (final (os, sdk, platform, minimum) in [
    (OS.macOS, IOSSdk.iPhoneOS, 'MACOS', '15.0'),
    (OS.iOS, IOSSdk.iPhoneOS, 'IOS', '17.4'),
    (OS.iOS, IOSSdk.iPhoneSimulator, 'IOSSIMULATOR', '17.4'),
  ]) {
    test('$platform arm64 gets a library for $minimum', () async {
      await testCodeBuildHook(
        mainMethod: buildBlood,
        targetOS: os,
        targetArchitecture: Architecture.arm64,
        targetIOSSdk: sdk,
        check: (input, output) async {
          final asset = output.assets.code.single;
          expect(asset.id, 'package:demo/src/blood/bridge');
          final result = await Process.run('xcrun', [
            'vtool',
            '-show-build',
            asset.file!.toFilePath(),
          ]);
          expect(result.stdout, contains('platform $platform\n'));
          expect(result.stdout, contains('minos $minimum\n'));
        },
      );
    });
  }

  group('Android arm64', () {
    test('gets a library', () async {
      late final String library;
      await testCodeBuildHook(
        mainMethod: buildBlood,
        targetOS: OS.android,
        targetArchitecture: Architecture.arm64,
        targetAndroidNdkApi: 28,
        cCompiler: CCompilerConfig(
          archiver: Uri.file(tool('llvm-ar')),
          compiler: Uri.file(tool('clang')),
          linker: Uri.file(tool('ld.lld')),
        ),
        check: (input, output) {
          final asset = output.assets.code.single;
          expect(asset.id, 'package:demo/src/blood/bridge');
          library = asset.file!.toFilePath();
          expect(library, endsWith('/libdemo.so'));
          final elf =
              Process.runSync(tool('llvm-readelf'), [
                    ...[
                      '--file-header',
                      '--program-headers',
                      '--dyn-syms',
                      library,
                    ],
                  ]).stdout
                  as String;
          expect(elf, contains('AArch64'));
          expect(elf, contains(' demo__api__admit\n'));
          // Phones with 16 KB memory pages refuse smaller alignments.
          final segments = RegExp(r'^ +LOAD .* (0x\w+)$', multiLine: true);
          final alignments = segments.allMatches(elf).map((m) => m[1]);
          expect(alignments, isNotEmpty);
          expect(alignments, everyElement('0x4000'));
        },
      );
    });
  }, skip: ndk == null ? 'The Android NDK is not installed.' : false);
}
