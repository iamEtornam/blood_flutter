/// Calls real Blood code through the generated bridge.
@TestOn('mac-os')
library;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:blood_flutter/blood_flutter.dart';
import 'package:demo/src/blood/api.g.dart';
import 'package:demo/src/blood/other.g.dart';
import 'package:test/test.dart';

const ama = Person(name: 'Ama', age: 30, email: null);
const kofi = Person(name: 'Kofi', age: 12, email: 'kofi@example.com');

Wide wide({
  int low = 0,
  int high = 0,
  double real = 0,
  String text = '',
  Uint8List? raw,
  List<Item> items = const [],
  Uint8List? maybe,
  Map<String, int> byName = const {},
  Map<int, List<String>> byId = const {},
  Set<String> tags = const {},
  Set<bool> flags = const {},
  int? optional,
}) => Wide(
  a8: low.toSigned(8),
  a16: low.toSigned(16),
  a32: low.toSigned(32),
  a64: low,
  u8: high.toUnsigned(8),
  u16: high.toUnsigned(16),
  u32: high.toUnsigned(32),
  u64: high,
  f: real,
  d: real,
  b: high != 0,
  s: text,
  raw: raw ?? Uint8List(0),
  items: items,
  maybe: maybe,
  byName: byName,
  byId: byId,
  tags: tags,
  flags: flags,
  pair: (high.toUnsigned(8), text),
  triple: (high != 0, Item(z: high.toUnsigned(8)), optional),
  person: ama,
);

/// Makes 20,000 calls, half of them trapping, and counts wrong results.
int hammer(int seed) {
  var wrong = 0;
  for (var i = 0; i < 10000; i++) {
    final text = '$seed-$i';
    if (first([text, 'x']) != text) wrong++;
    try {
      first([]);
      wrong++;
    } on BloodTrap {
      // Expected.
    }
  }
  return wrong;
}

void main() {
  test('this device is supported', () => expect(isBloodSupported, isTrue));

  test('returns values and throws typed failures', () {
    expect(admit(ama), ama);
    expect(() => admit(kofi), throwsA(const TooYoung(age: 12)));
    try {
      admit(kofi);
      fail('should have thrown');
    } on TooYoung catch (e) {
      expect(e.age, 12);
    }
    expect(rename(ama, 'Efua').name, 'Efua');
    expect(() => rename(kofi, 'x'), throwsA(isA<TooYoung>()));
    expect(() => rename(ama, ''), throwsA(const BadNameEmpty()));
    expect(
      () => rename(ama, 'a' * 21),
      throwsA(isA<BadName>().having((e) => e, 'e', BadNameTooLong(max: 20))),
    );
    verify(true);
    expect(() => verify(false), throwsA(isA<BloodException>()));
  });

  test('carries every type at its limits', () {
    final values = [
      wide(),
      wide(
        low: -0x8000000000000000,
        high: 0xFFFFFFFF,
        real: double.negativeInfinity,
        optional: -0x8000000000000000,
      ),
      wide(
        low: 0x7FFFFFFFFFFFFFFF,
        high: 0x7FFFFFFFFFFFFFFF,
        real: 1.5,
        text: 'héllo, wɔrld \u{1F600} \uFFFD \x00 end',
        raw: Uint8List.fromList([0, 255, 7]),
        items: const [Item(z: 1), Item(z: 255)],
        maybe: Uint8List(0),
        byName: {'z': 1, '\u{1F600}': 2, '\uFFFD': 3, '': 4, 'a': 0xFFFFFFFF},
        byId: {
          5: ['x', ''],
          -5: [],
        },
        tags: {'\u{1F600}', 'b', '\uFFFD', 'a'},
        flags: {true, false},
        optional: 0x7FFFFFFFFFFFFFFF,
      ),
    ];
    for (final value in values) {
      expect(echo(value), value);
    }
    expect(echo(wide(real: double.nan)).d, isNaN);
    expect(() => echo(wide(high: -1)), throwsRangeError);
    expect(() => defaulted(256), throwsRangeError);
  });

  test('carries enums, tuples, trees and awkward names', () {
    expect(flip(Mode.fast), Mode.slow);
    expect(flip(Mode.slow), Mode.fast);
    expect(scale(const ShapeCircle(value: 2), 3), const ShapeCircle(value: 6));
    expect(scale(const ShapeRect(w: 1, h: 2), 2), const ShapeRect(w: 2, h: 4));
    expect(scale(const ShapeEmpty(), 2), const ShapeEmpty());
    expect(
      scale(const ShapeLabel(value1: 'hi', value2: 9), 2),
      const ShapeLabel(value1: 'hi', value2: 9),
    );
    const family = Tree(
      v: 1,
      kids: [
        Tree(v: 2, kids: [Tree(v: 3, kids: [])]),
        Tree(v: 4, kids: []),
      ],
    );
    expect(tree(family), family);
    const named = Future_(hashCode_: 3, class_: 'c');
    expect(odd(named), named);
    expect(shadow(1, 2, 3), 6);
    expect(defaulted(4), 4);
    nothing(1);
    expect(swap(7, 'x'), ('x', 7));
  });

  test('carries bytes both ways', () {
    expect(sum(Uint8List(0)), 0);
    final bytes = Uint8List(2 * 1024 * 1024)..fillRange(0, 2 * 1024 * 1024, 3);
    expect(sum(bytes), bytes.length * 3);
    final result = big(1000000);
    expect(result, hasLength(1000000));
    expect(result.every((b) => b == 7), isTrue);
  });

  test('a trap is an exception, and later calls still work', () {
    expect(() => first([]), throwsA(isA<BloodTrap>()));
    expect(first(['a']), 'a');
    expect(() => big(268435456), throwsA(isA<BloodTrap>()));
    expect(big(1), [7]);
  });

  test('Async versions behave the same', () async {
    expect(await admitAsync(ama), ama);
    await expectLater(admitAsync(kofi), throwsA(const TooYoung(age: 12)));
    await expectLater(firstAsync([]), throwsA(isA<BloodTrap>()));
    expect(await shadowAsync(1, 2, 3), 6);
    await nothingAsync(1);
  });

  test('isolates never see each other\'s results or traps', () async {
    final wrong = await Future.wait([
      for (var i = 0; i < 8; i++) Isolate.run(() => hammer(i)),
    ]);
    expect(wrong, everyElement(0));
  });
}
