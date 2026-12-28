# blood_flutter: design

Status: approved by Etornam on 2026-12-28. Date: 2026-12-28.

## Intent

`blood_flutter` lets a Flutter or Dart developer write ordinary [Blood](https://github.com/anomalyco/blood) functions and call them from Dart as typed Dart functions. They never write FFI, C headers or native build files.

Etornam chose a usable package over a talk demo, and a full bridge over a smaller tool. The reasons on record are open-source impact in the Flutter community and being early: no Dart or Flutter bridge for Blood was found on GitHub or pub.dev on 2026-12-28.

## Goals

- Write a normal `pub fn` in Blood, run one command, and call it from Dart.
- Strings, lists, structs, enums, optional values and typed errors work without manual conversion.
- Blood failures become Dart exceptions you can catch by type. Blood crashes (traps) never look like a valid result.
- `flutter run`, `flutter build` and `flutter test` compile the Blood code automatically.
- Android arm64, iOS arm64 (device and simulator) and Apple silicon macOS.
- Blood code that lives inside the developer's own app. Published plugins come later (see Published plugins).

## Non-goals for version 1

- Linux, Windows, web, Intel Macs, x86 emulators and 32-bit Android.
- Functions that use Blood services (`needs { ... }`: files, network, clock).
- Blood objects that stay alive between calls (opaque handles), streams, and Dart callbacks.
- Generic functions, methods and closures.
- Publishing plugins that contain Blood code, and prebuilt libraries. Everyone who builds the app needs Blood installed.

## Anti-goals

- Silent wrong answers. Out-of-date bindings, crashes and bad data must fail loudly.
- Claims that Blood is faster than Dart or Rust without published benchmarks.
- Presenting this as production-ready while Blood is pre-alpha.

## Approaches considered

| Approach | Trade-off |
|---|---|
| Build hook only | Smallest, but every user rewrites crash checks and memory handling |
| Header-based: hook plus wrappers generated from Blood's C header | Little to break, but users write C-shaped `@export` functions and text arrives as bytes |
| **Full bridge: ordinary Blood in, typed Dart out** | Best to use, most work, most exposed to compiler changes |

**Chosen by Etornam: full bridge.** Claude had recommended header-based, believing a full bridge must parse Blood source. A later experiment showed it doesn't: the compiler reports signatures, field types and docs as JSON. That lowers the main risk, but the JSON format isn't documented as stable, so the compiler version is pinned.

## What it looks like

```blood
namespace api

/// A person.
@derive(bind.Pack)
pub struct Person { name: str, age: u32, email: Option<str> }

@derive(bind.Pack)
pub struct TooYoung { age: u32 }

/// Admits an adult.
pub fn admit(move p: Person) -> Person fails { TooYoung } {
    if p.age < 18 { fail TooYoung { age: p.age } }
    p
}
```

```dart
try {
  final p = admit(Person(name: 'Ama', age: 30, email: null));
  final q = await admitAsync(p);      // same call, in another isolate
} on TooYoung catch (e) {
  print(e.age);
}
```

## How it works

```text
blood/api/*.blood --(blood map/show --json)--> schema
schema --> lib/src/blood/*.g.dart     generated Dart, committed
hook/build.dart: check schema, generate the Blood bridge in the build folder,
                 compile bridge + api, bundle the library
```

### Package

One pub package, `blood_flutter`, with three parts:

- Runtime (`blood_flutter.dart`): encoder, decoder, call helper, error types.
- Hook (`hook.dart`): `buildBlood(args)`, called from the user's `hook/build.dart`.
- Command line: `dart run blood_flutter init` and `dart run blood_flutter generate`.

It uses `hooks` and `code_assets` and doesn't depend on Flutter itself, so plain Dart programs on macOS can use it.

### Project layout

```text
my_app/
  hook/build.dart               written by init, 3 lines
  blood/workspace.blood         pins the compiler, lists api
  blood/api/                    the user's Blood package
  lib/src/blood/<namespace>.g.dart   generated, committed
  lib/src/blood/blood_bridge.g.dart  generated, committed: shared native declarations
```

This layout is fixed. `init` refuses to run if `blood/` exists. The bridge is a separate Blood package so the user's own package needs no FFI permission. The hook generates it inside a copy of the workspace in the build folder and never writes it to `blood/` (changed while planning: a bridge that calls a renamed function stops Blood loading the whole workspace, which would also break `blood check`, `blood test` and `generate`). Existing Blood code comes in as a dependency of `api`.

### Reading the Blood API

1. `blood map --sig --json api` lists symbols.
2. Keep functions, structs and enums whose signature starts with `pub `. Unmarked items are ignored: Blood treats them as public "for now", and the JSON `visibility` field reports them as `pub` too.
3. `blood show --sig --docs --json <names>` gives signatures, field types and docs.
4. A small parser handles the signature line only, never function bodies or files.
5. A bare type name in a signature means the function's own namespace first, then a built-in. Names from other namespaces are already qualified.

A `pub` function that can't be bridged is skipped with a warning naming the function and the reason. `generate` fails if two Dart names collide or nothing can be bridged. Making a function `priv` or unmarked silences the warning.

### Types

| Blood | Dart |
|---|---|
| `i8`-`i64`, `u8`-`u64` | `int`, range-checked both ways (`RangeError`) |
| `f32`, `f64` | `double` |
| `bool`, `str` | `bool`, `String` |
| `[u8]`, `Vec<u8>` | `Uint8List` |
| `Vec<T>` | `List<T>` |
| `Option<T>` | `T?`; nested `Option` is refused |
| `Map<K, V>`, `Set<K>` | `Map`, `Set`; keys must be `str`, `bool` or an integer |
| `(A, B)`, `(A, B, C)` | records |
| struct | immutable class with `==` and `hashCode` |
| enum with no data | Dart `enum` |
| enum with data | `sealed class` with one subclass per variant |

- `u64` values of 2^63 or more don't fit a Dart `int` and throw `RangeError` instead of wrapping.
- Structs and enums must have `@derive(bind.Pack)`; the warning says to add it. Hand-written `Pack` implementations are refused, because their byte format is unknown.
- Anything else, such as other slices, refined types, `mut` parameters or types from other Blood packages, is refused.
- `snake_case` becomes `camelCase`, Dart keywords get a trailing `_`, and Blood doc comments carry over.

### Calls

Blood's own `bind.Pack` format carries arguments and results. It is compact and positional, with no field names.

1. Dart encodes the arguments into native memory and calls `<prefix>__<namespace>__<fn>(ptr, len)`.
2. The export decodes, calls the user's function, and stores the result bytes behind a `std.hot` shared handle.
3. Dart checks the trap code right after the call, on the same thread and before any other Blood call.
4. Dart reads the length, copies the bytes out and frees the handle, with the same trap check on each call.

The first result byte is a tag: `0` success, `1..n` the nth type in `fails`, `254` a result over the size limit, `255` undecodable arguments. `fails` can list at most 253 types. Blood requires map and set entries in ascending key order, so the Dart encoder sorts them, with strings ordered by UTF-8 bytes.

`fooAsync` exists for every function and runs the call through `Isolate.run`.

### Errors

- Types listed in `fails` implement `BloodException` (a Dart `Exception`).
- A trap throws `BloodTrap`, a Dart `Error`, with Blood's message and source line. It means a bug: Blood leaks the memory that call held, so expected failures should use `fails`.
- Messages are limited to 256 MiB each way. Dart checks arguments before calling, and the bridge uses `bind.reader_with_limit` because Blood's default is 16 MiB. Too large throws `ArgumentError`; a too-large result throws `BloodTrap`.
- Tag `255` throws `StateError`, since it means a bug in this package.

### Out-of-date bindings

Because the format has no field names, old Dart code against a new struct could decode nonsense. Two checks prevent that:

- **Build:** the hook rebuilds the schema from the compiler and compares its hash with the one in `blood_bridge.g.dart`. If they differ, the build fails and says to run `generate`. The hook never edits source files.
- **Run:** the library exports the hash and Dart compares it on every call. Checking only the first call gave a wrong answer when a developer ran `generate` and hot reloaded, because Flutter keeps the old library.

The hash covers every bridged signature and type plus the generator version, but not doc comments.

### Building

| Target | Steps |
|---|---|
| macOS, iOS, iOS simulator | Build a Blood `staticlib`, then wrap it with `xcrun clang -dynamiclib`, `-force_load` and `-headerpad_max_install_names` |
| Android arm64 | Build a Blood `cdylib` with the NDK from the hook's Android configuration |

- Apple needs the wrapping because Blood has no iOS `cdylib`, Dart can't link static assets yet, and Flutter can't rename Blood's macOS `cdylib` (no spare header space).
- Minimums come from Blood: iOS 17.4, macOS 15.0, Android API 28.
- **Library names:** symbols, library name and `--rt-prefix` all use the Dart package name. This costs nothing now and lets several Blood packages share an app later; without it the trap code can be wrong for one of them.

### Processors and systems Blood doesn't support

Flutter also builds for x86_64 (Mac, simulator, Android) and 32-bit ARM (Android) by default. The hook adds no Blood library for those and prints a warning, so ordinary builds succeed and the app keeps its reach. On such a device the first Blood call throws `UnsupportedError` naming the processor. `isBloodSupported` lets the app check first and offer a fallback.

Raising an app's minimum system version drops users, so the tool never does it:

- **Android:** the hook sees the app's `minSdk`. Below 28, the build fails and shows the line to change.
- **iOS and macOS:** Flutter doesn't pass the app's real minimum to the hook (it reported iOS 15 for an app set to 17.4). `init` reads the Xcode project instead and prints what to change if it is below iOS 17.4 or macOS 15.0. On an older system the first call throws `UnsupportedError`.

### Finding and pinning Blood

- Each `blood_flutter` release supports exactly one Blood version, starting with 0.0.25. `init` writes it as `toolchain` in `workspace.blood`.
- Look for `blood` in this order: the `blood_path` user-define, `~/.blood/bin/blood`, then `PATH`. Hooks receive `HOME` and `PATH` but not `BLOOD_*` variables.
- A missing or different version stops the build with the install command. Nothing is downloaded automatically.

### Published plugins

Version 1 doesn't support them. Each `blood_flutter` release works with one Blood version, and an app can contain only one `blood_flutter` version, so two plugins made with different releases couldn't be combined. Anyone installing such a plugin would also need the right Blood compiler. Version 2 would solve both with prebuilt libraries and a separately versioned bridge format. Until then the README says not to publish plugins built this way.

## Evidence so far

Throwaway experiments on 2026-12-28 with Blood 0.0.25, Flutter 3.50.4 and Xcode SDK 27.3:

| Claim | Status |
|---|---|
| Hook builds and calls Blood on macOS and the iOS simulator | Ran, all checks passed |
| iPhone release build | Builds; not run on a device |
| Default macOS, simulator and Android builds succeed when unsupported processors are skipped | All three built; macOS app also ran |
| Android arm64 release APK, 16 KB aligned | Builds; not run |
| Trap code stays correct with 8 isolates and 400,000 calls | Ran on macOS and the simulator |
| Exports generated only from compiler JSON | Ran on macOS for 8 functions in 2 namespaces |
| Strings, structs, enums, bytes, maps, sets, tuples, typed errors, a 2 MB message | Ran on macOS with a hand-written Dart encoder |
| Two Blood libraries with their own `--rt-prefix` keep separate trap codes | Ran on macOS |
| No memory growth over 200,000 calls | Observed on macOS |
| The 256 MiB result limit returns its own tag | Ran on macOS |
| 2,000 short-lived isolates without steady memory growth | Ran on macOS |

| From an empty Flutter project with only the README's commands: `flutter test`, macOS release, simulator, and iPhone release builds | `tool/e2e.sh` passed. The macOS and simulator apps ran; the iPhone build didn't |
| Generated Dart code: every type at its limits, typed errors, traps, 8 isolates with 160,000 calls | Ran on macOS |
| Hot reload and hot restart | Ran on macOS. Both keep the old Blood code. Mismatched calls throw |

Not tried: a physical iPhone, Android with generated code, and any speed comparison.

## Milestones

1. **Runtime and Apple builds.** Encoder, decoder, call helper, hook. Done when a hand-written bridge passes on macOS and the iOS simulator.
2. **Generator.** `init`, `generate` and the schema checks. Done when the example above works from an empty Flutter project using only documented commands.
3. **Android.** Done when the same tests pass on an arm64 emulator or phone. Downloading an emulator image needs Etornam's approval.
4. **Example and benchmarks.** Wrap Blood's `image` package, and publish timings against Dart and Rust whatever they show.
5. **First pub.dev release**, marked experimental. First, the tests must pass in release mode on a physical iPhone, which needs Etornam's device and signing. Publishing needs Etornam's approval.

## Tests that must pass

- Every supported type survives a round trip, with edge values: empty, maximum, minimum, non-ASCII text, unsorted maps.
- Each `fails` type arrives as its own Dart type.
- A trap throws, and the next call works.
- 8 isolates mixing good and trapping calls never get a wrong result.
- Changing a struct without running `generate` fails the build.
- Each unsupported construct produces its named warning.
- Generated output matches checked-in expected files.
- Default `flutter build` commands succeed, and a Blood call on an unsupported processor throws `UnsupportedError`.
- A wrong Blood version and a missing Blood each give the right message.

## Risks

- **Blood changes every few days.** One pinned version per release contains this but means regular upkeep. The project doesn't take outside pull requests, so compiler bugs need workarounds.
- **The JSON format may change.** All reading goes through one file, covered by the expected-output tests.
- **Copying cost.** Data is copied into and out of Blood on each call, so many tiny calls or very large buffers may be slower than plain Dart. The benchmarks will show where it pays off.
- **Memory safety.** Blood's ownership checker has known gaps, and a bug there can crash the whole app. The README must say so.

## Left to the builder

File structure inside the package, helper names, exact message wording, the hash function, and the test framework setup.
