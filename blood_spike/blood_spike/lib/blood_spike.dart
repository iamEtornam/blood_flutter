/// Functions written in Blood, called through dart:ffi.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'src/bindings.g.dart';

/// Blood stopped a call, for example because a number overflowed.
class BloodTrap implements Exception {
  BloodTrap(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => 'BloodTrap($code): $message';
}

/// Adds two numbers. Throws a [BloodTrap] if the result doesn't fit in 64 bits.
int add(int a, int b) => _checked(spike_add(a, b));

/// Adds up [xs] without copying it. Throws a [BloodTrap] on overflow.
///
/// Garbage collection waits until the call ends, in every isolate of the app.
int sum(Int64List xs) => _checked(spike_sum(xs.address, xs.length));

/// Returns "Hello, [name]!".
String greet(String name) {
  final bytes = utf8.encode(name);
  final handle = _checked(spike_greet(bytes.address, bytes.length));
  if (handle == 0) throw StateError('Blood could not store the string.');
  try {
    final text = Uint8List(_checked(spike_string_len(handle)));
    _checked(spike_string_copy(handle, text.address, text.length));
    return utf8.decode(text);
  } finally {
    spike_string_free(handle);
  }
}

/// A trapped call returns 0, so the trap code has to be read right after it.
T _checked<T>(T result) {
  final code = blood_last_trap_code();
  if (code == 0) return result;
  throw BloodTrap(code, blood_last_trap_msg().cast<Utf8>().toDartString());
}
