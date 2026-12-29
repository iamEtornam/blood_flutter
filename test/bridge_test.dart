import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:blood_flutter/src/bridge.dart';
import 'package:ffi/ffi.dart';
import 'package:test/test.dart';

final class First implements BloodException {}

final class Second implements BloodException {
  Second(this.value);
  final int value;
}

/// Stands in for a compiled Blood library.
class FakeLibrary {
  FakeLibrary(this.result);

  List<int> result;
  int hash = 7;

  /// The hash in the Dart code, which hot reload can change.
  int dartHash = 7;
  Object? schemaError;

  /// The trap code each step leaves behind, by step name.
  Map<String, int> traps = {};
  final steps = <String>[];
  List<int>? received;
  int _trap = 0;

  final _message = () {
    final bytes = utf8.encode('boom at lib.blood:3\u0000');
    return malloc<Uint8>(bytes.length)
      ..asTypedList(bytes.length).setAll(0, bytes);
  }();

  void _step(String name) {
    steps.add(name);
    _trap = traps[name] ?? 0;
  }

  int function(Pointer<Uint8> args, int length) {
    _step('fn');
    received = List.of(args.asTypedList(length));
    return 42;
  }

  late final bridge = BloodBridge(
    package: 'demo',
    schemaHash: () => dartHash,
    schema: () {
      _step('schema');
      if (schemaError case final error?) throw error;
      return hash;
    },
    trapCode: () => _trap,
    trapMessage: () => _message,
    length: (handle) {
      expect(handle, 42);
      _step('length');
      return result.length;
    },
    take: (handle, out, length) {
      _step('take');
      out.asTypedList(length).setAll(0, result);
      return true;
    },
    limit: 100,
  );

  int call([int argument = 1]) => bridge.call(
    function,
    (w) => w.u(argument, 8),
    (r) => r.u(8),
    [(r) => First(), (r) => Second(r.u(8))],
  );
}

void main() {
  test('returns the decoded result', () {
    final lib = FakeLibrary([0, 7]);
    expect(lib.call(5), 7);
    expect(lib.received, [5]);
    expect(lib.steps, ['schema', 'fn', 'length', 'take']);
  });

  test('a failure tag throws the matching type', () {
    expect(
      FakeLibrary([2, 9]).call,
      throwsA(isA<Second>().having((e) => e.value, 'value', 9)),
    );
    expect(FakeLibrary([1]).call, throwsA(isA<First>()));
  });

  test('an oversized result is a trap', () {
    expect(
      FakeLibrary([254]).call,
      throwsA(
        isA<BloodTrap>().having((e) => e.message, 'message', contains('MiB')),
      ),
    );
  });

  test('undecodable arguments, unknown tags and bad results are bugs', () {
    for (final result in <List<int>>[
      [255],
      [3, 0],
      [],
      [0],
      [0, 7, 7],
    ]) {
      expect(FakeLibrary(result).call, throwsStateError, reason: '$result');
    }
  });

  test('a trap in any step throws and stops the call', () {
    for (final (step, ran) in [
      ('fn', ['schema', 'fn']),
      ('length', ['schema', 'fn', 'length']),
      ('take', ['schema', 'fn', 'length', 'take']),
    ]) {
      final lib = FakeLibrary([0, 7])..traps = {step: 3};
      expect(
        lib.call,
        throwsA(
          isA<BloodTrap>()
              .having((e) => e.code, 'code', 3)
              .having((e) => e.message, 'message', 'boom at lib.blood:3'),
        ),
      );
      expect(lib.steps, ran);
      lib.traps = {};
      expect(lib.call(), 7, reason: 'works after a trap');
    }
  });

  test('out-of-date bindings throw before calling Blood', () {
    final lib = FakeLibrary([0, 7])..hash = 8;
    for (var i = 0; i < 2; i++) {
      expect(
        lib.call,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('dart run blood_flutter generate'),
          ),
        ),
      );
    }
    expect(lib.steps, isNot(contains('fn')));
  });

  test('checks the schema once', () {
    final lib = FakeLibrary([0, 7]);
    lib
      ..call()
      ..call();
    expect(lib.steps.where((s) => s == 'schema'), hasLength(1));
  });

  test('Dart code replaced by hot reload is checked again', () {
    final lib = FakeLibrary([0, 7])..call();
    lib.dartHash = 8;
    expect(
      lib.call,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('stop the app and start it again'),
        ),
      ),
    );
    lib.dartHash = 7;
    expect(lib.call(), 7);
  });

  test('arguments over the limit throw before calling Blood', () {
    final lib = FakeLibrary([0, 7]);
    expect(
      () => lib.bridge.call(
        lib.function,
        (w) => w.bytes(Uint8List(100)),
        (r) => r.u(8),
      ),
      throwsArgumentError,
    );
    expect(lib.steps, isNot(contains('fn')));
  });

  test('a missing library is unsupported, not a crash', () {
    final lib = FakeLibrary([0, 7])
      ..schemaError = ArgumentError("Couldn't resolve native function");
    expect(
      lib.call,
      throwsA(
        isA<UnsupportedError>().having(
          (e) => e.message,
          'message',
          allOf(contains('hook/build.dart'), contains('macOS 15.0')),
        ),
      ),
    );
  });

  test('knows which systems Blood supports', () {
    String? reason(Abi abi, String os, String version) =>
        unsupportedReason(abi, os, version);
    expect(
      reason(Abi.macosX64, 'macos', 'Version 27.3 (Build X)'),
      contains('macos_x64'),
    );
    // Android reports a build name, not a version. The build makes sure the
    // app can't be installed on versions that are too old.
    expect(reason(Abi.androidArm64, 'android', 'BP2A.250605.031'), isNull);
    expect(reason(Abi.androidArm, 'android', '14'), contains('android_arm'));
    expect(reason(Abi.androidX64, 'android', '14'), contains('android_x64'));
    expect(
      reason(Abi.iosArm64, 'ios', 'Version 17.3 (Build X)'),
      contains('iOS 17.4'),
    );
    expect(reason(Abi.iosArm64, 'ios', 'Version 17.4 (Build X)'), isNull);
    expect(reason(Abi.iosArm64, 'ios', 'Version 18.0.1 (Build X)'), isNull);
    expect(
      reason(Abi.macosArm64, 'macos', 'Version 14.9 (Build X)'),
      contains('macOS 15.0'),
    );
    expect(reason(Abi.macosArm64, 'macos', 'Version 15 (Build X)'), isNull);
    expect(reason(Abi.macosArm64, 'macos', 'unreadable'), isNull);
  });
}
