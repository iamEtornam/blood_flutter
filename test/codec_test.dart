import 'dart:typed_data';

import 'package:blood_flutter/src/codec.dart';
import 'package:test/test.dart';

List<int> w(void Function(BloodWriter) f) {
  final writer = BloodWriter();
  f(writer);
  return writer.takeBytes();
}

/// Writes with [write], reads with [read] and expects [value] back.
void roundTrip<T>(
  T value,
  void Function(BloodWriter, T) write,
  T Function(BloodReader) read,
) {
  final reader = BloodReader(Uint8List.fromList(w((o) => write(o, value))));
  final back = read(reader);
  reader.finish();
  expect(bloodEquals(back, value), isTrue, reason: '$value became $back');
}

void main() {
  test('varint and zigzag bytes', () {
    expect(w((o) => o.u(300, 32)), [0xAC, 0x02]);
    expect(w((o) => o.u(200, 8)), [200]);
    expect(w((o) => o.i(-1, 8)), [1]);
    expect(w((o) => o.i(-0x8000000000000000, 64)), [
      ...List.filled(9, 0xFF),
      1,
    ]);
  });

  test('integers out of range throw', () {
    for (final f in <void Function(BloodWriter)>[
      (o) => o.u(-1, 64),
      (o) => o.u(-1, 8),
      (o) => o.u(256, 8),
      (o) => o.u(0x100000000, 32),
      (o) => o.i(128, 8),
      (o) => o.i(-129, 8),
    ]) {
      expect(() => w(f), throwsRangeError);
    }
  });

  test('u64 of 2^63 or more throws on read', () {
    final bytes = Uint8List.fromList([...List.filled(9, 0x80), 1]);
    expect(() => BloodReader(bytes).u(64), throwsRangeError);
  });

  test('integers round trip at their limits', () {
    for (final bits in [8, 16, 32, 64]) {
      final max = bits == 64 ? 0x7FFFFFFFFFFFFFFF : (1 << bits) - 1;
      for (final v in [0, 1, 127, 128, max]) {
        roundTrip(v, (o, v) => o.u(v, bits), (r) => r.u(bits));
      }
      final low = -1 << (bits - 1);
      for (final v in [low, -1, 0, 1, -(low + 1)]) {
        roundTrip(v, (o, v) => o.i(v, bits), (r) => r.i(bits));
      }
    }
  });

  test('floats and bools round trip', () {
    for (final v in [0.0, -0.0, 1.5, double.nan, double.infinity]) {
      roundTrip(v, (o, v) => o.f64(v), (r) => r.f64());
      roundTrip(v, (o, v) => o.f32(v), (r) => r.f32());
    }
    expect(w((o) => o.f64(1)), [0, 0, 0, 0, 0, 0, 0xF0, 0x3F]);
    for (final v in [true, false]) {
      roundTrip(v, (o, v) => o.boolean(v), (r) => r.boolean());
    }
  });

  test('strings round trip, including a leading byte order mark', () {
    for (final v in ['', 'abc', 'Ama \u{1F600}', '\uFEFFx', 'a\u0000b']) {
      roundTrip(v, (o, v) => o.str(v), (r) => r.str());
    }
  });

  test('lone surrogate throws', () {
    expect(() => w((o) => o.str('a\uD83D')), throwsArgumentError);
    expect(() => w((o) => o.str('\uDE00a')), throwsArgumentError);
  });

  test('collections round trip', () {
    for (final v in [Uint8List(0), Uint8List(1 << 20)..[5] = 9]) {
      roundTrip(v, (o, v) => o.bytes(v), (r) => r.bytes());
    }
    for (final v in [
      <int>[],
      [1, 300],
    ]) {
      roundTrip(
        v,
        (o, v) => o.list(v, (x) => o.u(x, 16)),
        (r) => r.list(() => r.u(16)),
      );
    }
    for (final v in [null, '', 'x']) {
      roundTrip(v, (o, v) => o.option(v, o.str), (r) => r.option(r.str));
    }
    for (final v in [
      <String, bool>{},
      {'b': true, 'a': false},
    ]) {
      roundTrip(
        v,
        (o, v) => o.map(v, o.str, o.boolean),
        (r) => r.map(r.str, r.boolean),
      );
    }
    for (final v in [
      <bool>{},
      {true, false},
    ]) {
      roundTrip(v, (o, v) => o.set(v, o.boolean), (r) => r.set(r.boolean));
    }
  });

  test('decoded bytes are a copy the caller owns', () {
    final source = Uint8List.fromList([1, 7]);
    final value = BloodReader(source).bytes();
    source[1] = 0;
    expect(value, [7]);
  });

  test('map keys sort by UTF-8 bytes', () {
    expect(
      w((o) => o.map({'\u{1F600}': 1, '\uFFFD': 2}, o.str, (v) => o.u(v, 8))),
      [2, 3, 0xEF, 0xBF, 0xBD, 2, 4, 0xF0, 0x9F, 0x98, 0x80, 1],
    );
    expect(w((o) => o.set({'ab', 'a', ''}, o.str)), [3, 0, 1, 97, 2, 97, 98]);
    expect(w((o) => o.set({3, -5}, (k) => o.i(k, 32))), [2, 9, 6]);
    expect(w((o) => o.set({true, false}, o.boolean)), [2, 0, 1]);
  });

  test('truncated, trailing or invalid bytes throw FormatException', () {
    BloodReader r(List<int> b) => BloodReader(Uint8List.fromList(b));
    expect(() => r([5, 1]).str(), throwsFormatException);
    expect(() => r([]).u(8), throwsFormatException);
    expect(() => r([0x80]).u(32), throwsFormatException);
    expect(() => r([0]).f64(), throwsFormatException);
    expect(() => r([2]).boolean(), throwsFormatException);
    expect(() => r([2, 0]).option(() => 0), throwsFormatException);
    expect(() => r([1, 0xFF]).str(), throwsFormatException);
    expect(() => r(List.filled(11, 0x80)).u(64), throwsFormatException);
    expect(() {
      r([1, 2])
        ..u(8)
        ..finish();
    }, throwsFormatException);
  });

  test('deep equality', () {
    Uint8List one() => Uint8List.fromList([1]);
    final a = [
      {'k': (1, one())},
    ];
    final b = [
      {'k': (1, one())},
    ];
    expect(bloodEquals(a, b), isTrue);
    expect(bloodHash(a), bloodHash(b));
    expect(bloodEquals((1, 2, one()), (1, 2, one())), isTrue);
    expect(bloodHash((1, 2, one())), bloodHash((1, 2, one())));
    expect(bloodEquals((1, 2), (1, 2, 3)), isFalse);
    expect(bloodEquals({1, 2}, {2, 1}), isTrue);
    expect(bloodHash({1, 2}), bloodHash({2, 1}));
    expect(bloodEquals([1], [2]), isFalse);
    expect(bloodEquals([1], [1, 2]), isFalse);
    expect(bloodEquals({'a': 1}, {'b': 1}), isFalse);
    expect(bloodEquals({'a': null}, {'b': null}), isFalse);
    expect(bloodEquals(null, 0), isFalse);
  });
}
