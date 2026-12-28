import 'dart:convert';
import 'dart:typed_data';

/// The largest message that can cross the bridge in either direction.
const maxMessageBytes = 256 * 1024 * 1024;

/// Encodes values in Blood's `bind.Pack` format.
final class BloodWriter {
  final _out = BytesBuilder();

  Uint8List takeBytes() => _out.takeBytes();

  /// Writes an unsigned integer of [bits] bits.
  void u(int v, int bits) {
    if (v < 0 || (bits < 64 && v >= 1 << bits)) {
      throw RangeError('$v does not fit a Blood u$bits');
    }
    bits == 8 ? _out.addByte(v) : _varint(v);
  }

  /// Writes a signed integer of [bits] bits.
  void i(int v, int bits) {
    if (bits < 64 && (v < -1 << (bits - 1) || v >= 1 << (bits - 1))) {
      throw RangeError('$v does not fit a Blood i$bits');
    }
    _varint((v << 1) ^ (v >> 63));
  }

  void f32(double v) => _out.add(
    (ByteData(4)..setFloat32(0, v, Endian.little)).buffer.asUint8List(),
  );

  void f64(double v) => _out.add(
    (ByteData(8)..setFloat64(0, v, Endian.little)).buffer.asUint8List(),
  );

  void boolean(bool v) => _out.addByte(v ? 1 : 0);

  void str(String v) {
    final encoded = utf8.encode(v);
    // utf8.encode silently replaces lone surrogates, which would change the
    // text. ASCII text has none, so only longer encodings need the scan.
    if (encoded.length != v.length && _hasLoneSurrogate(v)) {
      throw ArgumentError.value(v, 'text', 'contains half a surrogate pair');
    }
    bytes(encoded);
  }

  void bytes(Uint8List v) {
    _varint(v.length);
    _out.add(v);
  }

  void list<T>(List<T> v, void Function(T) item) {
    _varint(v.length);
    v.forEach(item);
  }

  void option<T extends Object>(T? v, void Function(T) item) {
    boolean(v != null);
    if (v != null) item(v);
  }

  void map<K extends Object, V>(
    Map<K, V> v,
    void Function(K) key,
    void Function(V) value,
  ) {
    _varint(v.length);
    for (final k in _sorted(v.keys)) {
      key(k);
      value(v[k] as V);
    }
  }

  void set<K extends Object>(Set<K> v, void Function(K) key) {
    _varint(v.length);
    _sorted(v).forEach(key);
  }

  void _varint(int v) {
    // `>>>` treats v as unsigned, so negative zigzag results work too.
    while (v < 0 || v > 127) {
      _out.addByte(v & 127 | 128);
      v >>>= 7;
    }
    _out.addByte(v);
  }
}

/// Decodes values in Blood's `bind.Pack` format.
final class BloodReader {
  BloodReader(this._bytes);

  final Uint8List _bytes;
  int _at = 0;

  /// Throws unless every byte was read.
  void finish() {
    if (_at != _bytes.length) {
      throw FormatException('${_bytes.length - _at} unread bytes from Blood');
    }
  }

  int u(int bits) {
    if (bits == 8) return _byte();
    final v = _varint();
    if (v < 0 || (bits < 64 && v >= 1 << bits)) {
      throw RangeError('Blood u$bits ${v.toUnsignedString()} is out of range');
    }
    return v;
  }

  int i(int bits) {
    final raw = _varint();
    final v = (raw >>> 1) ^ -(raw & 1);
    if (bits < 64 && (v < -1 << (bits - 1) || v >= 1 << (bits - 1))) {
      throw RangeError('Blood i$bits $v is out of range');
    }
    return v;
  }

  double f32() => ByteData.sublistView(_take(4)).getFloat32(0, Endian.little);

  double f64() => ByteData.sublistView(_take(8)).getFloat64(0, Endian.little);

  bool boolean() => switch (_byte()) {
    0 => false,
    1 => true,
    final b => throw FormatException('$b is not a bool or Option tag'),
  };

  String str() {
    final b = _take(_varint());
    final text = utf8.decode(b);
    // utf8.decode drops a leading byte order mark. Put it back.
    final bom = b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF;
    return bom ? '\uFEFF$text' : text;
  }

  Uint8List bytes() => Uint8List.fromList(_take(_varint()));

  List<T> list<T>(T Function() item) {
    final n = _varint();
    return [for (var k = 0; k < n; k++) item()];
  }

  T? option<T extends Object>(T Function() item) => boolean() ? item() : null;

  Map<K, V> map<K extends Object, V>(K Function() key, V Function() value) {
    final n = _varint();
    return {for (var k = 0; k < n; k++) key(): value()};
  }

  Set<K> set<K extends Object>(K Function() key) {
    final n = _varint();
    return {for (var k = 0; k < n; k++) key()};
  }

  int _byte() => _take(1)[0];

  Uint8List _take(int n) {
    if (n < 0 || n > _bytes.length - _at) {
      throw const FormatException('Blood returned too few bytes');
    }
    return Uint8List.sublistView(_bytes, _at, _at += n);
  }

  int _varint() {
    var v = 0;
    for (var shift = 0; shift < 64; shift += 7) {
      final b = _byte();
      v |= (b & 127) << shift;
      if (b < 128) return v;
    }
    throw const FormatException('Blood returned an integer over 64 bits');
  }
}

extension on int {
  String toUnsignedString() => BigInt.from(this).toUnsigned(64).toString();
}

bool _hasLoneSurrogate(String s) =>
    s.runes.any((r) => r >= 0xD800 && r <= 0xDFFF);

/// Blood refuses maps and sets whose keys are not in ascending order.
List<K> _sorted<K extends Object>(Iterable<K> keys) {
  if (keys is Iterable<String>) {
    // Blood orders text by UTF-8 bytes, which differs from String.compareTo.
    final encoded = [for (final k in keys) (utf8.encode(k as String), k)]
      ..sort((a, b) => _compareBytes(a.$1, b.$1));
    return [for (final (_, k) in encoded) k];
  }
  int rank(K k) => k is bool ? (k ? 1 : 0) : k as int;
  return keys.toList()..sort((a, b) => rank(a).compareTo(rank(b)));
}

int _compareBytes(Uint8List a, Uint8List b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    if (a[i] != b[i]) return a[i] - b[i];
  }
  return a.length - b.length;
}

/// Compares bridged values by content, including nested collections.
bool bloodEquals(Object? a, Object? b) => switch ((a, b)) {
  _ when identical(a, b) => true,
  (final double a, final double b) => a == b || (a.isNaN && b.isNaN),
  (final List<Object?> a, final List<Object?> b) =>
    a.length == b.length &&
        Iterable<int>.generate(a.length).every((i) => bloodEquals(a[i], b[i])),
  (final Set<Object?> a, final Set<Object?> b) =>
    a.length == b.length && a.containsAll(b),
  (final Map<Object?, Object?> a, final Map<Object?, Object?> b) =>
    a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && bloodEquals(a[k], b[k])),
  ((final a1, final a2), (final b1, final b2)) =>
    bloodEquals(a1, b1) && bloodEquals(a2, b2),
  ((final a1, final a2, final a3), (final b1, final b2, final b3)) =>
    bloodEquals(a1, b1) && bloodEquals(a2, b2) && bloodEquals(a3, b3),
  _ => a == b,
};

/// A hash that agrees with [bloodEquals].
int bloodHash(Object? v) => switch (v) {
  List<Object?>() => Object.hashAll(v.map(bloodHash)),
  Set<Object?>() => Object.hashAllUnordered(v),
  Map<Object?, Object?>() => Object.hashAllUnordered(
    v.entries.map((e) => Object.hash(e.key, bloodHash(e.value))),
  ),
  (final a, final b) => Object.hash(bloodHash(a), bloodHash(b)),
  (final a, final b, final c) => Object.hash(
    bloodHash(a),
    bloodHash(b),
    bloodHash(c),
  ),
  double() when v.isNaN => 0,
  _ => v.hashCode,
};
