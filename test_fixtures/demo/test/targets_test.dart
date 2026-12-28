/// Runs the build hook for targets other than this Mac.
@TestOn('mac-os')
library;

import 'dart:io';

import 'package:blood_flutter/hook.dart';
import 'package:code_assets/code_assets.dart';
import 'package:test/test.dart';

void main() {
  for (final (os, architecture) in [
    (OS.macOS, Architecture.x64),
    (OS.android, Architecture.arm64),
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
}
