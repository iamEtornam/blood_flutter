import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:meta/meta.dart';

import 'codec.dart';

/// Implemented by every generated type that a Blood function `fails` with.
abstract interface class BloodException implements Exception {}

/// Blood stopped a call because of a bug, such as an index out of range.
///
/// The memory that call held is not freed. Use `fails` in Blood for problems
/// you expect.
final class BloodTrap extends Error {
  BloodTrap(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => 'BloodTrap($code): $message';
}

/// Whether Blood code can run on this device.
bool get isBloodSupported => _reasonHere == null;

final _reasonHere = unsupportedReason(
  Abi.current(),
  Platform.operatingSystem,
  Platform.operatingSystemVersion,
);

/// Why Blood can't run on the given system, or null if it can.
String? unsupportedReason(Abi abi, String os, String osVersion) {
  // Android doesn't say its version here. The build hook checks minSdk instead,
  // so the app can't be installed on versions that are too old.
  if (abi == Abi.androidArm64) return null;
  final (name, major, minor) = switch (abi) {
    Abi.macosArm64 => ('macOS', 15, 0),
    Abi.iosArm64 => ('iOS', 17, 4),
    _ => ('', 0, 0),
  };
  if (name.isEmpty) {
    return 'Blood code does not run on $abi. '
        'It needs an arm64 Mac, iPhone, iPad or Android device.';
  }
  final match = RegExp(r'(\d+)(?:\.(\d+))?').firstMatch(osVersion);
  if (match == null) return null; // Unreadable version: let the call decide.
  final gotMajor = int.parse(match[1]!), gotMinor = int.parse(match[2] ?? '0');
  if (gotMajor > major || (gotMajor == major && gotMinor >= minor)) return null;
  return 'Blood code needs $name $major.$minor or later, '
      'and this is $name $gotMajor.$gotMinor.';
}

/// Calls the functions in one compiled Blood library.
final class BloodBridge {
  BloodBridge({
    required this.package,
    required this.schemaHash,
    required this.schema,
    required this.trapCode,
    required this.trapMessage,
    required this.length,
    required this.take,
    @visibleForTesting this.limit = maxMessageBytes,
  });

  final String package;

  /// The hash in the generated Dart code. A function, because hot reload can
  /// replace that code while the compiled library stays the same.
  final int Function() schemaHash;
  final int Function() schema;
  final int Function() trapCode;
  final Pointer<Uint8> Function() trapMessage;
  final int Function(int handle) length;
  final bool Function(int handle, Pointer<Uint8> out, int length) take;
  final int limit;

  int? _libraryHash;

  /// Runs [fn] and decodes its result, or throws what Blood failed with.
  ///
  /// This must stay synchronous: Blood keeps the trap code per thread, and an
  /// `await` could resume on another one.
  R call<R>(
    int Function(Pointer<Uint8>, int) fn,
    void Function(BloodWriter) encode,
    R Function(BloodReader) decode, [
    List<BloodException Function(BloodReader)> failures = const [],
  ]) {
    if (schemaHash() != (_libraryHash ??= _load())) {
      throw StateError(
        'The Dart code for $package does not match its compiled Blood code. '
        'Run: dart run blood_flutter generate. Then stop the app and start it '
        'again, because hot reload and hot restart keep the old Blood code.',
      );
    }
    final writer = BloodWriter();
    encode(writer);
    final args = writer.takeBytes();
    if (args.length > limit) {
      throw ArgumentError(
        'The arguments take ${args.length} bytes. Blood calls are limited to '
        '$limit bytes.',
      );
    }

    final int handle;
    final argsMemory = _allocate(args.length);
    try {
      argsMemory.asTypedList(args.length).setAll(0, args);
      handle = _trapped(fn(argsMemory, args.length));
    } finally {
      malloc.free(argsMemory);
    }

    final size = _trapped(length(handle));
    final result = _allocate(size);
    try {
      if (!_trapped(take(handle, result, size))) {
        throw _bug('the result could not be read');
      }
      return _decode(BloodReader(result.asTypedList(size)), decode, failures);
    } finally {
      malloc.free(result);
    }
  }

  R _decode<R>(
    BloodReader reader,
    R Function(BloodReader) decode,
    List<BloodException Function(BloodReader)> failures,
  ) {
    final BloodException failure;
    try {
      final tag = reader.u(8);
      if (tag == 0) {
        final value = decode(reader);
        reader.finish();
        return value;
      }
      if (tag == 254) {
        throw BloodTrap(0, 'The result is larger than 256 MiB.');
      }
      if (tag == 255) throw _bug('Blood could not read the arguments');
      if (tag > failures.length) throw _bug('unknown result tag $tag');
      failure = failures[tag - 1](reader);
      reader.finish();
    } on FormatException catch (e) {
      throw _bug(e.message);
    }
    throw failure;
  }

  /// Makes the first call into the library, which returns its hash.
  int _load() {
    if (_reasonHere case final reason?) throw UnsupportedError(reason);
    try {
      return schema();
    } on ArgumentError catch (e) {
      throw UnsupportedError(
        'The Blood library for $package did not load. Check that '
        'hook/build.dart calls buildBlood, and that the system is at least '
        'macOS 15.0, iOS 17.4 or Android 9 (this is ${Platform.operatingSystemVersion}). '
        '${e.message}',
      );
    }
  }

  /// Returns [value] unless the call that produced it trapped.
  T _trapped<T>(T value) {
    final code = trapCode();
    if (code == 0) return value;
    throw BloodTrap(code, trapMessage().cast<Utf8>().toDartString());
  }

  StateError _bug(String what) =>
      StateError('Bug in blood_flutter while calling $package: $what.');
}

Pointer<Uint8> _allocate(int bytes) => malloc<Uint8>(bytes == 0 ? 1 : bytes);
