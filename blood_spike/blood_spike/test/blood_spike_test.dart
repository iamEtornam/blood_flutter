import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:blood_spike/blood_spike.dart';
import 'package:blood_spike/src/bindings.g.dart' as raw;
import 'package:test/test.dart';

const maxInt = 0x7fffffffffffffff;
const minInt = -0x8000000000000000;

Matcher throwsTrap(int code, String message) => throwsA(
  isA<BloodTrap>()
      .having((t) => t.code, 'code', code)
      .having((t) => t.message, 'message', contains(message)),
);

void main() {
  group('add', () {
    test('adds zero and negative numbers', () {
      expect(add(0, 0), 0);
      expect(add(-2, -40), -42);
      expect(add(-5, 5), 0);
      expect(add(maxInt, minInt), -1);
      expect(add(maxInt - 1, 1), maxInt);
    });

    test('traps on overflow, where Dart wraps', () {
      expect(maxInt + 1, minInt);
      expect(() => add(maxInt, 1), throwsTrap(1, 'integer_overflow'));
      expect(() => add(minInt, -1), throwsTrap(1, 'integer_overflow'));
    });

    test('works again after a trap', () {
      expect(() => add(maxInt, 1), throwsA(isA<BloodTrap>()));
      expect(add(1, 1), 2);
    });
  });

  group('sum', () {
    test('sums zero and negative numbers', () {
      expect(sum(Int64List.fromList([0])), 0);
      expect(sum(Int64List.fromList([-1, -2, 10])), 7);
    });

    test('is 0 for an empty list', () => expect(sum(Int64List(0)), 0));

    test('reads a view from its own start', () {
      final list = Int64List.fromList([100, 1, 2, 100]);
      expect(sum(Int64List.sublistView(list, 1, 3)), 3);
    });

    test('traps on overflow', () {
      expect(
        () => sum(Int64List.fromList([maxInt, 1])),
        throwsTrap(1, 'integer_overflow'),
      );
    });

    test('accepts a null pointer only with length 0', () {
      expect(raw.spike_sum(nullptr, 0), 0);
      expect(raw.blood_last_trap_code(), 0);
      expect(raw.spike_sum(nullptr, 3), 0);
      expect(raw.blood_last_trap_code(), 9);
    });
  });

  group('greet', () {
    test('returns an empty name', () => expect(greet(''), 'Hello, !'));

    test('returns text that is not ASCII', () {
      expect(greet('Ɛtɔnam 👋🏾 世界'), 'Hello, Ɛtɔnam 👋🏾 世界!');
    });

    test('returns text with a zero byte', () {
      expect(greet('a\u0000b'), 'Hello, a\u0000b!');
    });

    test('works from other isolates', () async {
      final all = await Future.wait([
        for (var i = 0; i < 8; i++) Isolate.run(() => greet('$i')),
      ]);
      expect(all, [for (var i = 0; i < 8; i++) 'Hello, $i!']);
    });

    test('frees a handle once', () {
      final name = Uint8List(1);
      final handle = raw.spike_greet(name.address, name.length);
      expect(raw.spike_string_free(handle), isTrue);
      expect(raw.spike_string_free(handle), isFalse);
      expect(raw.spike_string_len(handle), 0);
      expect(raw.spike_string_free(0), isFalse);
    });
  });

  // Each string is 1 KB, so 100,000 leaked ones would take about 100 MB.
  test('100,000 strings do not grow memory, unless they are not freed', () {
    final name = 'x' * 1024;
    final bytes = Uint8List(1024);
    void warmUp() {
      for (var i = 0; i < 20000; i++) {
        greet(name);
      }
    }

    int growth(void Function() call) {
      final before = ProcessInfo.currentRss;
      for (var i = 0; i < 100000; i++) {
        call();
      }
      return (ProcessInfo.currentRss - before) ~/ (1024 * 1024);
    }

    warmUp();
    final freed = growth(() => greet(name));
    final handles = <int>[];
    final leaked = growth(
      () => handles.add(raw.spike_greet(bytes.address, bytes.length)),
    );
    final stored = handles.where((h) => h != 0).length;
    // Blood has no room for another string until some are freed.
    expect(() => greet(name), throwsStateError);
    handles.forEach(raw.spike_string_free);
    expect(greet(name), 'Hello, $name!');
    // ignore: avoid_print
    print('RSS growth: $freed MB freed, $leaked MB with $stored not freed');
    expect(leaked, greaterThan(50));
    expect(freed, lessThan(20));
  });
}
