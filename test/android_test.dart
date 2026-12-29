import 'package:blood_flutter/src/compiler.dart';
import 'package:blood_flutter/src/hook.dart';
import 'package:test/test.dart';

Matcher failsWith(List<String> parts) => throwsA(
  isA<BloodToolError>().having(
    (e) => e.message,
    'message',
    allOf(parts.map(contains).toList()),
  ),
);

void main() {
  final clang = Uri.file(
    '/sdk/ndk/29.0.1/toolchains/llvm/prebuilt/darwin-x86_64/bin/clang',
  );

  test('finds the NDK from its compiler', () {
    expect(androidNdk(api: 28, clang: clang), '/sdk/ndk/29.0.1');
  });

  test('refuses a minSdk Blood does not support', () {
    expect(
      () => androidNdk(api: 27, clang: clang),
      failsWith(['API 27', 'minSdk to 28']),
    );
  });

  test('says when there is no NDK', () {
    expect(() => androidNdk(api: 28, clang: null), failsWith(['NDK']));
  });
}
