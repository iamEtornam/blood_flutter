# blood_flutter milestones 1 and 2: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** From an empty Flutter project, a developer writes a Blood `pub fn`, runs `dart run blood_flutter generate`, and calls it from typed Dart on macOS and the iOS simulator.

**Architecture:** `blood map` and `blood show` JSON become a schema. One emitter turns the schema into Dart files that are committed; another turns it into a Blood bridge that the build hook writes into the build folder, compiles and bundles. A small Dart runtime encodes arguments in Blood's `bind.Pack` format, makes the call, checks for traps and decodes the result.

**Tech Stack:** Dart 3.14, `hooks` 2.2, `code_assets` 2.2, `ffi` 2.2, `test`, Blood 0.0.25, Xcode command line tools.

**Spec:** `docs/superpowers/specs/2026-12-28-blood-flutter-design.md`

**Not in this plan:** Android, the `image` example and benchmarks, the pub.dev release and the physical iPhone run (milestones 3 to 5). They depend on this plan's results and on separate approvals, so each gets its own plan.

## Before Task 1 (needs Etornam's approval)

1. **Install Blood 0.0.25** in `~/.blood`, using Blood's own installer script and the release archive already downloaded and checksum-verified on 2026-12-28, so nothing new is downloaded: `sh install.sh --version 0.0.25 --archive <archive> --checksums <SHA256SUMS.txt>`. The only copies today are in a temporary folder that can be wiped.
2. **Make this folder a git repository** (`git init`, local commits only, no remote). The commit steps and the reviews need it. No attribution lines in commit messages.

## Global Constraints

- Blood version is exactly `0.0.25`, held in one constant, `supportedBloodVersion`.
- Targets in this plan: macOS arm64 (`arm64-apple-macos15.0`), iOS arm64 (`arm64-apple-ios17.4`), iOS simulator arm64 (`arm64-apple-ios17.4-simulator`). Every other target gets no library and a warning.
- The package must not depend on Flutter.
- Messages are limited to 256 MiB (`268435456` bytes) each way.
- Result tags: `0` success, `1..253` the nth `fails` type, `254` result too large, `255` undecodable arguments.
- `<pkg>` is the Dart package name. Library: `lib<pkg>.dylib`. Function symbols: `<pkg>__<namespace with . as _>__<fn>`. Support symbols: `<pkg>_len`, `<pkg>_take`, `<pkg>_schema`, `<pkg>_last_trap_code`, `<pkg>_last_trap_msg`. Asset ID: `package:<pkg>/src/blood/bridge`.
- The hook never writes outside its output directory. Nothing is downloaded automatically.
- Any name that collides with a Dart keyword, a used `dart:core` type or an `Object`/`Enum` member gets a trailing `_`.
- No em-dashes in user-facing copy. Never claim that Blood is faster.

## Compiler facts the code depends on

All observed with 0.0.25.

- `blood map --sig --json api`, run from `blood/`, prints `{"sigs":[{"name","kind","sig",...}]}` with exit 0 and **no `ok` field**. On a load error it exits 1 and prints `{"ok":false,"diagnostics":[...]}`. It succeeds even when function bodies have type errors, so run `blood check api` first.
- With a wrong pin it prints plain text, not JSON: `blood: toolchain 0.0.24 is not installed; run ...`.
- `blood show --sig --docs --json A B` prints `{"ok":true,"items":[...]}`, but **a single name prints one flat object** with the same fields and no `items`.
- `member_docs` entries are `{name, ty, doc}`. Unit variants have no `ty`; tuple variants have `(u8, str)`; record variants have `{ q: i8 }`. Types there are fully qualified: `std.Vec<api.Tree>`, `std.Option<str>`. In function signatures they are not: `Vec<P>`.
- A function returning nothing has no `->`: `pub fn nothing(a: i64)` and `pub fn unitres() fails { P }`. Default arguments appear as `a: u8 = 4`.
- `@derive(bind.Pack)` on `api.P` appears as the symbol `api.Pack_for_P`. A hand-written implementation is named `api.bind_Pack_for_P`.
- Private struct fields are listed like public ones, with nothing to tell them apart.
- Workspace members must be real directories (no symlinks), and a package's path dependencies must be members of the same workspace.
- Blood has no `panic` function. `let mut` is not valid; use `let`.

## Pack format

| Type | Bytes |
|---|---|
| `u8` | one byte |
| `u16` to `u64` | LEB128 varint |
| `i8` to `i64` | zigzag `(v << 1) ^ (v >> 63)`, then varint |
| `bool` | one byte, `0` or `1` |
| `f32`, `f64` | little-endian |
| `str`, `Vec<T>` | varint length, then UTF-8 bytes or items |
| `Option<T>` | `0`, or `1` and the value |
| `Map`, `Set` | varint count, then entries in strictly ascending key order (strings by UTF-8 bytes) |
| tuple, struct | fields in order |
| enum | varint variant index, then its fields |

## File Structure

```text
lib/blood_flutter.dart          public: isBloodSupported, BloodException, BloodTrap
lib/runtime.dart                for generated code: exports codec and bridge
lib/hook.dart                   public: buildBlood
bin/blood_flutter.dart          command line entry
lib/src/codec.dart              BloodWriter, BloodReader, bloodEquals, bloodHash
lib/src/bridge.dart             BloodBridge, errors, platform check
lib/src/compiler.dart           finds and runs blood
lib/src/schema.dart             schema model, signature parser, JSON reader, hash
lib/src/names.dart              Dart naming rules
lib/src/emit_blood.dart         schema to bridge source
lib/src/emit_dart.dart          schema to Dart source
lib/src/hook.dart               buildBlood implementation
lib/src/cli.dart                init and generate
test/...                        one test file per source file
test/fixtures/demo/             plain Dart package with its own hook and Blood code
test/golden/                    expected generated files
```

## Review Focus

Each line has a test in the task named.

- Dart text containing a lone surrogate (half an emoji): throws `ArgumentError`, never a silent `U+FFFD` (Task 1).
- Map keys such as `U+FFFD` and `U+1F600`, where Dart's string order differs from UTF-8 order: accepted by Blood (Tasks 1 and 6).
- A Blood type called `String`, or a field called `hashCode` or a parameter called `w`: valid Dart that refers to the right thing (Tasks 5 and 6).
- Renaming a Blood function after generating: `generate` still works, and a build before it says "run generate" (Tasks 6 and 7).
- Adding a new `.blood` file: the next build picks it up (Task 6).

---

### Task 1: Package and codec

**Files:**
- Create: `pubspec.yaml`, `analysis_options.yaml`, `.gitignore`, `lib/src/codec.dart`, `lib/runtime.dart`
- Test: `test/codec_test.dart`

**Interfaces:**
- Produces:
  - `const maxMessageBytes = 268435456;`
  - `BloodWriter`: `void u(int v, int bits)`, `void i(int v, int bits)`, `void f32(double v)`, `void f64(double v)`, `void boolean(bool v)`, `void str(String v)`, `void bytes(Uint8List v)`, `void list<T>(List<T> v, void Function(T) item)`, `void option<T extends Object>(T? v, void Function(T) item)`, `void map<K extends Object, V>(Map<K, V> v, void Function(K) key, void Function(V) value)`, `void set<K extends Object>(Set<K> v, void Function(K) key)`, `Uint8List takeBytes()`
  - `BloodReader(Uint8List bytes)`: the same names returning values, for example `int u(int bits)`, `List<T> list<T>(T Function() item)`, `T? option<T extends Object>(T Function() item)`, plus `void finish()`
  - `bool bloodEquals(Object? a, Object? b)`, `int bloodHash(Object? v)`

- [ ] **Step 1: Write the failing tests.** `w(f)` runs `f` on a new writer and returns the bytes as a list.

```dart
test('varint and zigzag bytes', () {
  expect(w((o) => o.u(300, 32)), [0xAC, 0x02]);
  expect(w((o) => o.u(200, 8)), [200]);
  expect(w((o) => o.i(-1, 8)), [1]);
  expect(w((o) => o.i(-0x8000000000000000, 64)), [...List.filled(9, 0xFF), 1]);
});
test('integers out of range throw', () {
  for (final f in <void Function(BloodWriter)>[
    (o) => o.u(-1, 64), (o) => o.u(256, 8), (o) => o.i(128, 8), (o) => o.i(-129, 8),
  ]) { expect(() => w(f), throwsRangeError); }
});
test('u64 of 2^63 or more throws on read', () {
  expect(() => BloodReader(Uint8List.fromList([...List.filled(9, 0x80), 1])).u(64), throwsRangeError);
});
test('lone surrogate throws', () {
  expect(() => w((o) => o.str('a\uD83D')), throwsArgumentError);
});
test('map keys sort by UTF-8 bytes', () {
  expect(w((o) => o.map({'\u{1F600}': 1, '\uFFFD': 2}, o.str, (v) => o.u(v, 8))),
      [2, 3, 0xEF, 0xBF, 0xBD, 2, 4, 0xF0, 0x9F, 0x98, 0x80, 1]);
  expect(w((o) => o.set({3, -5}, (k) => o.i(k, 32))), [2, 9, 6]);
});
test('truncated or trailing bytes throw FormatException', () {
  expect(() => BloodReader(Uint8List.fromList([5, 1])).str(), throwsFormatException);
  expect(() => BloodReader(Uint8List.fromList([1, 2]))..u(8)..finish(), throwsFormatException);
});
test('deep equality', () {
  final a = [{'k': (1, Uint8List.fromList([1]))}], b = [{'k': (1, Uint8List.fromList([1]))}];
  expect(bloodEquals(a, b), isTrue);
  expect(bloodHash(a), bloodHash(b));
  expect(bloodEquals({1, 2}, {2, 1}), isTrue);
  expect(bloodHash({1, 2}), bloodHash({2, 1}));
  expect(bloodEquals([1], [2]), isFalse);
});
```

  Add round trips for every method with: empty, minimum, maximum, `NaN`, infinities, `''`, `'Ama \u{1F600}'`, and a 1 MB `Uint8List`.

- [ ] **Step 2: Run `dart test test/codec_test.dart`.** Expected: fails to compile, `BloodWriter` not defined.
- [ ] **Step 3: Implement `codec.dart`.** `pubspec.yaml`: name `blood_flutter`, version `0.1.0-dev`, `sdk: ^3.14.0`, dependencies `hooks`, `code_assets`, `ffi`, dev dependencies `test`, `lints`, and `publish_to: none` until milestone 5. Give `BytesBuilder` whole `Uint8List`s in `bytes`, not one byte at a time. `bloodEquals` recognises tuples with `is (Object?, Object?)` and `is (Object?, Object?, Object?)`. Sort map keys after encoding them only when they are strings; compare integers and booleans directly.
- [ ] **Step 4: Run `dart test` and `dart analyze`.** Expected: all pass, no issues.
- [ ] **Step 5: Commit** `feat: add Pack codec`.

### Task 2: Calls, errors and platform check

**Files:**
- Create: `lib/src/bridge.dart`, `lib/blood_flutter.dart`
- Modify: `lib/runtime.dart`
- Test: `test/bridge_test.dart`

**Interfaces:**
- Consumes: Task 1's reader, writer and `maxMessageBytes`.
- Produces:

```dart
abstract interface class BloodException implements Exception {}
final class BloodTrap extends Error { BloodTrap(this.code, this.message); final int code; final String message; }
bool get isBloodSupported;
String? unsupportedReason(Abi abi, String os, String osVersion); // null when supported

final class BloodBridge {
  BloodBridge({
    required String package, required int schemaHash,
    required int Function() schema, required int Function() trapCode,
    required Pointer<Uint8> Function() trapMessage,
    required int Function(int) length,
    required bool Function(int, Pointer<Uint8>, int) take,
  });
  R call<R>(int Function(Pointer<Uint8>, int) fn, void Function(BloodWriter) encode,
      R Function(BloodReader) decode, [List<BloodException Function(BloodReader)> failures = const []]);
}
```

- [ ] **Step 1: Write the failing tests** using fake closures that return canned results, so no native library is needed.

| Test | Expected |
|---|---|
| result `[0, 7]` | returns `7` |
| result `[2, 9]` with two failures | throws the second type |
| result `[254]` | `BloodTrap` whose message contains `256 MiB` |
| result `[255]` | `StateError` |
| trap code 3 after the call | `BloodTrap(3, message)`; `length` and `take` never called |
| trap code set by `length`, then by `take` | `BloodTrap` each time |
| schema returns another hash | `StateError` naming `dart run blood_flutter generate`; `fn` never called |
| two good calls | `schema` called once |
| arguments over the limit | `ArgumentError`; `fn` never called |
| `schema` throws `ArgumentError` (asset missing) | `UnsupportedError` mentioning the system version and `hook/build.dart` |
| `unsupportedReason(Abi.macosX64, 'macos', 'Version 27.3 (Build X)')` | names `macos_x64` |
| `unsupportedReason(Abi.iosArm64, 'ios', 'Version 17.3 (Build X)')` | mentions `iOS 17.4` |
| `unsupportedReason(Abi.iosArm64, 'ios', 'Version 17.4 (Build X)')` | `null` |
| `unsupportedReason(Abi.macosArm64, 'macos', 'unreadable')` | `null` |

- [ ] **Step 2: Run them.** Expected: fails to compile.
- [ ] **Step 3: Implement.** Order inside `call`: platform check and hash check (first call only), encode, size check, `fn`, trap check, `length`, trap check, `take`, trap check, decode, `finish`. No `await` anywhere in `call`: the trap code belongs to the current thread. Allocate with `malloc` and free in `finally`. The size check uses an injectable limit only in tests (`@visibleForTesting int limit`).
- [ ] **Step 4: Run `dart test` and `dart analyze`.** Expected: pass.
- [ ] **Step 5: Commit** `feat: add bridge calls and errors`.

### Task 3: Compiler and schema

**Files:**
- Create: `lib/src/compiler.dart`, `lib/src/schema.dart`, `test/fixtures/demo/blood/workspace.blood`, `test/fixtures/demo/blood/api/{package,lib,other}.blood`
- Test: `test/schema_test.dart`, `test/compiler_test.dart`

**Interfaces:**
- Produces:

```dart
const supportedBloodVersion = '0.0.25';
class BloodToolError implements Exception { BloodToolError(this.message); final String message; }
class BloodCompiler {
  static Future<BloodCompiler> find({String? configuredPath, Map<String, String>? environment});
  Future<String> run(List<String> args, {required String cwd}); // stdout; throws BloodToolError
}

sealed class BloodType {}  // IntType(bits, signed), FloatType(bits), BoolType, StrType, BytesType,
                           // ListType(item), OptionType(item), MapType(key, value), SetType(key),
                           // TupleType(items), NamedType(name), UnitType
class Field { String name; BloodType type; String doc; }
sealed class TypeDef { String name; String doc; }  // StructDef(fields), EnumDef(variants)
class Variant { String name; List<Field> fields; bool named; String doc; }
class FunctionDef { String name; List<({String name, BloodType type, bool move})> params;
                    BloodType result; List<String> fails; String doc; }
class Schema { List<FunctionDef> functions; Map<String, TypeDef> types; List<String> warnings; int get hash; }

Schema parseSchema(Map<String, Object?> map, Map<String, Object?> show);  // pure
Future<Schema> readSchema(BloodCompiler blood, String bloodDir);
```

- [ ] **Step 1: Write the fixture.** `workspace.blood` is `Workspace { toolchain: "0.0.25", members: ["api"] }`. `lib.blood` (namespace `api`) and `other.blood` (namespace `other`) must contain:
  - `Person`, `TooYoung` and `admit` from the spec, plus `BadName { Empty, TooLong { max: u32 } }`, `rename(...) fails { TooYoung, BadName }`, `Shape { Circle(f64), Rect { w: f64, h: f64 }, Empty }` and `scale`
  - `first(move v: Vec<str>) -> str` returning `v[0].clone()`, which traps on an empty list
  - `other.Wide` with a field of every supported type, and `other.echo`; `sum(b: [u8]) -> u64`; `nothing(a: i64)`; `big(n: u64) -> Vec<u8>`; `Mode { Fast, Slow }` and `flip`
  - `Tree { v: i64, kids: Vec<Tree> }` and `tree`
  - `String { hash_code: u8, class: str }` and `odd(move s: String) -> String`
  - `shadow(bridge: i64, w: i64, shadow: i64) -> i64`, whose names clash with likely generated ones
  - one function for each refusal in Step 2, except the other-package one, which stays JSON-only
- [ ] **Step 2: Write the failing tests** for `parseSchema`, with JSON literals in the test file. Each refused function produces one warning containing its full name and the quoted text:

| Signature | Warning contains |
|---|---|
| `clock() -> u64 needs { std.sys.Clock }` | `uses services` |
| `generic<T: Copy>(x: T) -> T` | `generic` |
| `P.show(p: P) -> str` | `method` |
| `poke(mut p: P)` | `mut` |
| `floats(v: [f64]) -> f64` | `[f64]` |
| `nested(o: Option<Option<u8>>)` | `nested Option` |
| `fkey(m: Map<f64, u8>)` | `map key` |
| `np(p: NoPack) -> u8` | `@derive(bind.Pack)` |
| a type from another package | that type's name |

  Also test:
  - unmarked functions are ignored without a warning
  - a bare name resolves to its own namespace first
  - `a: u8 = 4` becomes a required parameter
  - a missing `->` gives `UnitType`, with and without `fails`
  - `bind_Pack_for_P` counts as not derived
  - an unsupported type inside a struct field refuses the functions that use it
  - only types reachable from bridged functions are kept
  - recursive types terminate
  - more than 253 `fails` types is refused
  - no bridged functions throws `BloodToolError`
  - a single-name `show` object parses
  - the hash changes when a field is renamed, retyped or reordered, does not change with docs, and is below 2^63
- [ ] **Step 3: Write `compiler_test.dart`.** With temporary shell scripts standing in for `blood`: configured path wins over `$HOME/.blood/bin/blood`, which wins over `PATH`; a missing compiler names Blood 0.0.25 and `https://blood-lang.org`; a different version names both versions; a failing command's stderr and stdout are both in the error. One test runs the real compiler on the fixture and expects the bridged functions and warnings above.
- [ ] **Step 4: Run both.** Expected: fail to compile.
- [ ] **Step 5: Implement.** `find` checks `blood --version` for the prefix `blood 0.0.25 `. `readSchema` runs `check api`, then `map`, then `show` for every `pub ` function, struct and enum. Write the parser as one small recursive-descent parser over the signature text; anything it doesn't recognise is a refusal, never a guess. The hash is 64-bit FNV-1a over a canonical text form plus a `const generatorVersion = 1`, masked with `0x7FFFFFFFFFFFFFFF`.
- [ ] **Step 6: Run `dart test`.** Expected: pass.
- [ ] **Step 7: Commit** `feat: read the Blood API as a schema`.

### Task 4: Blood bridge emitter

**Files:**
- Create: `lib/src/emit_blood.dart`
- Test: `test/emit_blood_test.dart`, `test/golden/bridge.blood`

**Interfaces:**
- Consumes: `Schema`, `BloodCompiler`.
- Produces: `String emitBridge(Schema schema, String package)`, `Future<void> writeBuildWorkspace({required String bloodDir, required String outDir, required Schema schema, required String package})`

- [ ] **Step 1: Write the failing tests.** The bridge for the fixture equals `test/golden/bridge.blood` (`UPDATE_GOLDEN=1` rewrites it). `writeBuildWorkspace` followed by `blood check bridge` succeeds. A user package directory named `bridge` throws `BloodToolError`.
- [ ] **Step 2: Run.** Expected: fails to compile.
- [ ] **Step 3: Implement.** `writeBuildWorkspace` deletes `outDir`, copies `bloodDir` into it, adds `"bridge"` to `members`, and writes `bridge/package.blood` and `bridge/lib.blood`. Prefix argument locals with `a_` so names like `args`, `out` and `r` can't clash. This pattern is proven; keep its shape:

```blood
priv fn api__admit_inner(args: [u8], mut out: buf<u8>) fails { std.Malformed, bind.TooLarge } {
    let r = bind.reader_with_limit(args, 268435456u64)?
    let a_p: api.Person = bind.Pack.unpack(args, mut r)?
    bind.finished(args, r)?
    try { let v: api.Person = api.admit(move a_p)?; out.push(0); v.pack(mut out) } catch {
        api.TooYoung { age } => { out.push(1); api.TooYoung { age }.pack(mut out) }
    }
}
@export("demo__api__admit")
pub fn c_api__admit(args: [u8]) -> u64 {
    let out: buf<u8> = std.buf.new<u8>()
    try { api__admit_inner(args, mut out)? } catch { _ => { out = std.buf.new<u8>(); out.push(255) } }
    if out.len() > 268435456u64 { out = std.buf.new<u8>(); out.push(254) }
    std.hot.box_new_shared(bind.derive.vec_from_buf(move out))
}
@export("demo_len") pub fn c_len(h: u64) -> u64 { std.hot.try_with_box<Vec<u8>, u64>(h) { v => v.len() } ?? 0 }
@export("demo_take") pub fn c_take(h: u64, mut out: [u8]) -> bool {
    if std.hot.try_box_into_inner<Vec<u8>>(h) is .Some(v) { std.slice.copy_bytes(mut out, v) == v.len() } else { false }
}
@export("demo_schema") pub fn c_schema() -> u64 { 0x1234u64 }
```

  Without `fails`, the body is `let v: T = f(...)`, `out.push(0)`, `v.pack(mut out)`. With no result it is `f(...)` and `out.push(0)`. Enum failures need one `catch` arm per variant, all pushing the same tag. `package.blood` for the bridge:

```blood
Package {
    name: "bridge"
    src: "."
    caps: []
    deps: [Dep { name: "api", source: .Path { path: "../api" } }]
    ffi: Ffi { symbols: ["demo_*"] }
}
```

- [ ] **Step 4: Run `dart test`.** Expected: pass.
- [ ] **Step 5: Commit** `feat: generate the Blood bridge`.

### Task 5: Dart emitter

**Files:**
- Create: `lib/src/names.dart`, `lib/src/emit_dart.dart`
- Test: `test/names_test.dart`, `test/emit_dart_test.dart`, `test/golden/{api,other,blood_bridge}.g.dart`

**Interfaces:**
- Consumes: `Schema`; Tasks 1 and 2 through `package:blood_flutter/runtime.dart`.
- Produces: `Map<String, String> emitDart(Schema schema, String package)` (file name to content); `const generatedHeader = '// Generated by blood_flutter. Do not edit.'`

- [ ] **Step 1: Write the failing tests.**

```dart
expect(memberName('first_tag'), 'firstTag');
expect(memberName('class'), 'class_');
expect(memberName('hash_code'), 'hashCode_');
expect(enumValueName('Values'), 'values_');
expect(typeName('String'), 'String_');
```

  Golden comparison for the fixture; `dart analyze` on the generated files reports nothing; and `BloodToolError` naming both sources when two Dart names collide (`foo_async` beside `foo`, type `ShapeCircle` beside `Shape.Circle`, namespaces `a.b` and `a_b`, a namespace called `blood_bridge`).
- [ ] **Step 2: Run.** Expected: fails to compile.
- [ ] **Step 3: Implement.** One file per namespace (`a.b` becomes `a_b.g.dart`). Everything the generator adds starts with `$`, which Blood names can't contain, so no parameter, field or type can shadow it: import prefixes, the bridge, closure parameters, and the `$encode` and `$decode` members. Every import has a prefix; only `dart:core` is unprefixed. A parameter with the same Dart name as its function gets a trailing `_`, so the `Async` version can call it. `blood_bridge.g.dart` holds the `@Native` support declarations, `const schemaHash = 0x...;` on its own line, and the `BloodBridge` instance. Shape of the output:

```dart
@$ffi.Native<$ffi.Uint64 Function($ffi.Pointer<$ffi.Uint8>, $ffi.Size)>(
    symbol: 'demo__api__admit', assetId: $b.assetId)
external int $admit($ffi.Pointer<$ffi.Uint8> args, int length);

/// Admits an adult.
Person admit(Person p) =>
    $b.bridge.call($admit, ($w) => p.$encode($w), Person.$decode, [TooYoung.$decode]);

/// Runs [admit] in another isolate.
Future<Person> admitAsync(Person p) => $isolate.Isolate.run(() => admit(p));
```

  Structs are `final class` with a `const` constructor of `required` named parameters, `$decode`, `$encode`, `==`, `hashCode` and `toString`; optional fields stay `required`. Types listed in `fails` also implement `BloodException`. A unit enum is a Dart `enum` (which can implement it too). A data enum is a `sealed class` with subclasses named `ShapeCircle`; a single tuple field is `value`, several are `value1`, `value2`.
- [ ] **Step 4: Run `dart test` and `dart analyze`.** Expected: pass.
- [ ] **Step 5: Commit** `feat: generate typed Dart`.

### Task 6: Build hook and end-to-end tests

**Files:**
- Create: `lib/src/hook.dart`, `lib/hook.dart`, `test/fixtures/demo/{pubspec.yaml,hook/build.dart}`, `test/fixtures/demo/lib/src/blood/*.g.dart` (from the emitter), `test/fixtures/demo/test/demo_test.dart`
- Test: `test/hook_test.dart`

**Interfaces:**
- Consumes: everything above.
- Produces: `Future<void> buildBlood(List<String> args)`. The user's `hook/build.dart` is exactly:

```dart
import 'package:blood_flutter/hook.dart';

void main(List<String> args) => buildBlood(args);
```

- [ ] **Step 1: Write `demo_test.dart`**, which runs inside the fixture against real Blood:
  - every spec example call, including `on TooYoung catch (e)` and `on BadName`
  - `echo` with `Wide` at minimum, maximum and empty values, non-ASCII text, unsorted maps, and the keys `'\uFFFD'` and `'\u{1F600}'`
  - `nothing`, `flip`, `tree` three levels deep, `odd`, `shadow` and `shadowAsync`, and `sum` of an empty and a 2 MB list
  - `first([])` throws `BloodTrap`, and the next call works
  - `big(268435456)` throws `BloodTrap`; `big(1000000)` returns that many bytes
  - `admitAsync` returns the same value as `admit`, and passes `TooYoung` through
  - 8 isolates each making 20,000 calls, half of them trapping, with zero wrong results
- [ ] **Step 2: Write `hook_test.dart`** using `testCodeBuildHook` where it works, otherwise by running `dart test` in a temporary copy of the fixture:
  - macOS x64, Android arm64 and Linux add no asset and don't fail
  - iOS arm64 and simulator arm64 each produce a library whose `vtool -show-build` reports `minos 17.4` and the right platform
  - renaming a struct field without regenerating fails, and the output contains `dart run blood_flutter generate`
  - renaming a function without regenerating gives the same message, not `unbound_name`
  - a new `.blood` file with a `pub fn` triggers the hook again, which then fails as out of date
  - a missing `blood_bridge.g.dart` names the same command
- [ ] **Step 3: Run `dart test`.** Expected: `buildBlood` not defined.
- [ ] **Step 4: Implement.** Steps: return if code assets aren't wanted or the target is unsupported (warn on stderr); find Blood, passing the `blood_path` user-define; `readSchema`; compare its hash with the `schemaHash = 0x...` line; `writeBuildWorkspace` in the output directory; then:

```text
blood build bridge --release --emit staticlib --rt-prefix <pkg> --target <target> -o <out>/lib<pkg>.a
xcrun --sdk <sdk> clang -dynamiclib -target <triple> -Wl,-force_load,<a> \
  -Wl,-headerpad_max_install_names -install_name @rpath/lib<pkg>.dylib -o <out>/lib<pkg>.dylib
```

  | Target | `--target` | SDK |
  |---|---|---|
  | macOS | `macos-arm64` | `macosx` |
  | iOS | `ios-arm64` | `iphoneos` |
  | iOS simulator | `ios-sim-arm64` | `iphonesimulator` |

  Declare `blood_bridge.g.dart`, every file under `blood/` and **every directory** under it as dependencies: the hook runner hashes a directory's direct children only.
- [ ] **Step 5: Run `dart test`, then `dart test` inside `test/fixtures/demo`.** Expected: all pass.
- [ ] **Step 6: Commit** `feat: build and bundle Blood code`.

### Task 7: `init` and `generate`

**Files:**
- Create: `bin/blood_flutter.dart`, `lib/src/cli.dart`
- Test: `test/cli_test.dart`

**Interfaces:**
- Consumes: Tasks 3 to 5.
- Produces: `Future<int> runCli(List<String> args, {required String projectDir, required StringSink out, required StringSink err})`. Commands: `init`, `generate [--blood <path>]`. Exit codes: 0 success, 1 failure, 64 wrong usage.

- [ ] **Step 1: Write the failing tests** in temporary directories:
  - `init` writes `hook/build.dart`, `blood/workspace.blood`, `blood/api/package.blood` and a `blood/api/lib.blood` holding the spec's `Person` example; `generate` then succeeds without edits
  - `init` changes nothing and exits 1 if `blood/` or `hook/build.dart` exists, naming which one
  - `init` with an Xcode project set to iOS 15.0 or macOS 13.0 prints the file and the value to set, and leaves the project file unchanged
  - `generate` prints each warning and `Bridged N functions, skipped M.`
  - `generate` after renaming a function succeeds
  - `generate` deletes files it generated for a removed namespace, but never a file without `generatedHeader`
  - on any error, existing generated files are untouched
  - a Blood type error exits 1 and shows Blood's message with its line number
  - an unknown command, and a directory with no `pubspec.yaml`, print usage
- [ ] **Step 2: Run.** Expected: fails to compile.
- [ ] **Step 3: Implement.** `generate`: find Blood, `readSchema`, `emitDart`, then `writeBuildWorkspace` in a temporary directory and `blood check bridge` there before writing anything. That last check catches what the JSON can't show, such as a `fails` type with private fields. Write the files, then run `dart format` on them. Read the package name from the `name:` line of `pubspec.yaml`. Read deployment targets with a regular expression over `project.pbxproj`.
- [ ] **Step 4: Run `dart test` and `dart analyze`.** Expected: pass.
- [ ] **Step 5: Commit** `feat: add init and generate commands`.

### Task 8: From an empty Flutter project

**Files:**
- Create: `README.md`, `CHANGELOG.md`, `LICENSE` (MIT; Etornam to confirm), `tool/e2e.sh`

**Interfaces:**
- Consumes: the finished package.

- [ ] **Step 1: Write `README.md`:** what it is, experimental status, requirements, the exact commands, the type table, errors, unsupported processors, `isBloodSupported`, and these limits: Blood is pre-alpha with known memory-safety gaps, private struct fields become visible in Dart, and packages made this way shouldn't be published as plugins yet.
- [ ] **Step 2: Write `tool/e2e.sh`** that uses only the README's commands in a temporary directory: `flutter create`, add the package by path, `init`, `generate`, a widget test that calls `admit`, `flutter test`, `flutter build macos`, `flutter build ios --simulator`, `flutter build ios --release --no-codesign`. It runs the macOS app and the simulator app with a `main.dart` that prints `BLOOD_FLUTTER PASS` or `FAIL`, and exits non-zero unless both print `PASS`.
- [ ] **Step 3: Run `tool/e2e.sh`.** Expected: every build succeeds and both apps print `BLOOD_FLUTTER PASS`. Run the independent builds in parallel.
- [ ] **Step 4: Check hot reload and hot restart once by hand** with `flutter run -d macos`: change a Blood function body, note what each does, and write the result in the README.
- [ ] **Step 5: Update the spec's evidence table** with what ran, then commit `docs: add README and end-to-end check`.
