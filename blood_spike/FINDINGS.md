# Findings

Checked on 28 and 29 December 2026 with Blood 0.0.25, Flutter 3.50.4 and Dart 3.14.4.

## Verdict: yes, viable on macOS and Android, with workarounds

- **macOS works.** A Flutter release app calls Blood through ffigen bindings, and the build hook compiles the Blood code. It needs a workaround for the library's install name, or tests don't run, and macOS 15 as the app's minimum version.
- **Android works.** The same release app ran on a Pixel 10 Pro on the first try. It needs Android 9 or newer and an arm64 device. One device was tested.
- **The main risk is Blood itself**, which is pre-alpha and changes often.

| Milestone | Status |
|---|---|
| M1: C program calls the library | Passed |
| M2: `dart test` through generated bindings | Passed, 14 tests |
| M3: example app on macOS | Passed in a release build |
| M4: physical arm64 Android device | Passed in a release build on a Pixel 10 Pro |
| M5: benchmark | Passed on macOS and Android |

## Versions

```text
$ blood --version
blood 0.0.25 (store vintage #e480e909)

$ flutter --version
Flutter 3.50.4 • channel stable • https://github.com/flutter/flutter.git
Framework • revision fd84ba6db8 (10 days ago) • 2026-12-18 15:50:26 -0800
Engine • hash 6aa67838bbe1e919781ec2a6ce134be17d726f7e (revision 9cd60c2018) (12 days ago) • 2026-12-15 23:03:13.000Z
Tools • Dart 3.14.4 • DevTools 2.61.0
```

`flutter doctor`, shortened to its result lines:

```text
[✓] Flutter (Channel stable, 3.50.4, on macOS 27.3.1 26C91 darwin-arm64, locale en-US)
[✓] Android toolchain - develop for Android devices (Android SDK version 37.0.0)
[✓] Xcode - develop for iOS and macOS (Xcode 27.3)
[✓] Chrome - develop for the web
[✓] Connected device (2 available)
[✓] Network resources
• No issues found!
```

## Output

M1, `./build/host`:

```text
spike_add(2, 40) = 42
  trap 0 
spike_add(INT64_MAX, 1) = 0
  trap 1 trap: integer_overflow in spike:spike.add at spike.blood:6
spike_sum({1, -2, 4}) = 3
  trap 0 
spike_sum(NULL, 0) = 0
  trap 0 
spike_sum(NULL, 3) = 0
  trap 9 trap: assertion_failed in spike:spike.sum (expr -1)
spike_greet("C") = Hello, C!
free: 1, second free: 0
```

M2, `dart test`:

```text
RSS growth: -8 MB freed, 126 MB with 65535 not freed
+14: All tests passed!
```

M3, `flutter run -d macos --release --dart-define=BENCH=true`:

```text
flutter: BLOOD add(2, 40) = 42
flutter: BLOOD sum([1, -2, 4]) = 3
flutter: BLOOD greet('Ɛtɔnam') = Hello, Ɛtɔnam!
flutter: BLOOD add(9223372036854775807, 1) = BloodTrap(1): trap: integer_overflow in spike:spike.add at spike.blood:6
flutter: BENCH release
flutter: Blood: 3.33 ms median, 3.21 to 3.39
flutter: Dart: 5.24 ms median, 5.16 to 5.63
```

M4, `flutter run -d DEVICE_ID --release --dart-define=BENCH=true` on a Pixel 10 Pro:

```text
✓ Built build/app/outputs/flutter-apk/app-release.apk (15.6MB)
I/flutter (13836): BLOOD add(2, 40) = 42
I/flutter (13836): BLOOD sum([1, -2, 4]) = 3
I/flutter (13836): BLOOD greet('Ɛtɔnam') = Hello, Ɛtɔnam!
I/flutter (13836): BLOOD add(9223372036854775807, 1) = BloodTrap(1): trap: integer_overflow in spike:spike.add at spike.blood:6
I/flutter (13836): BENCH release
I/flutter (13836): Blood: 6.21 ms median, 5.59 to 6.75
I/flutter (13836): Dart: 9.70 ms median, 8.80 to 11.40
```

The screen shows the same results, and the benchmark button works.

The app file contains `lib/arm64-v8a/libspike.so`, 131 KB, with all six `spike_` functions. Its segments are aligned to 16 KB (`0x4000`), which Android devices with 16 KB memory pages need. The Pixel uses 4 KB pages, so that alignment is checked in the file but not on a device. It was built with NDK 29.0.14033849.

## What the docs say

- **Exports** (`docs/guide/ffi.md`): `@export("name")` on a non-generic `pub fn` that can't fail. A slice becomes a pointer and a length. Functions can't return slices. A trap ends the call, returns 0 and sets `blood_last_trap_code()`, which you read on the same thread right away.
- **Library builds** (`docs/guide/ffi.md`): `--emit cdylib` or `--emit staticlib`, with `--emit-header` for C.
- **Targets** (`docs/targets.md`): `macos-arm64` has both library kinds, with macOS 15.0 as the minimum. `android-arm64` has only `cdylib`, from API 28. iOS has only `staticlib`.
- **Packages** (`docs/guide/packages.md`): `toolchain` in `package.blood` pins the compiler. `caps: []` denies all host access.
- **No Dart or Flutter example** turned up in the repository. `site/llms.txt` exists. The closest example is `examples/c-host`.

The `docs/` folder on GitHub is already ahead of the 0.0.25 release. `blood guide ffi` prints the guide that matches your compiler.

## The hints, checked

| Hint | Result |
|---|---|
| `package.blood` with `ffi: Ffi { symbols: ["prefix_*"] }` | Right |
| `@export("prefix_name")` on a `pub fn` | Right |
| `blood build PKG --emit cdylib --emit-header out.h -o libfoo.dylib` | Right, but tests can't load the dylib from a build hook (failure 1) |
| `--target android-arm64 --emit cdylib` | Right. It needs the NDK and API 28 |
| A Blood `fn` value can't be a parameter of an `@export` | Right for a plain `fn`, which the compiler refuses. `std.ffi.CFn<fn(...)>` works: C passed a callback and got 42 back |
| An `@export` in a dependency may fail to link | Outdated. [Issue 346](https://github.com/anomalyco/blood/issues/346) is closed, and its example, reported on Linux, now builds on macOS. The dependency's own exports are left out of the finished library, without a warning, so C can't call them |

## How Blood behaves

- **Overflow:** `spike_add` traps. C gets 0 and trap code 1. Dart's own `+` wraps instead. The Dart API turns the trap into a `BloodTrap` exception.
- **Null pointers:** `spike_sum(NULL, 0)` is 0. `spike_sum(NULL, 3)` traps with code 9.
- **Strings:** Blood frees a call's memory when the call ends, so it can't return a plain pointer. The guide on GitHub documents an owned value behind a number, a handle, that the caller frees with `try_box_drop`. That takes four functions: create, length, copy and free. **The guide inside 0.0.25 doesn't describe this yet**, although the release has the functions.
- **Handle limit:** 65,535 strings could be held at once in the test. After that `spike_greet` returned 0, and it worked again once strings were freed.
- **Memory:** 100,000 strings of 1 KB, each freed, grew memory by 0 MB and -8 MB in two runs. Without freeing, it grew by 126 MB.

## Failures and workarounds

### 1. Tests can't rename Blood's dylib

The hook first bundled the library straight from Blood:

```sh
blood build spike --release --emit cdylib -o libspike.dylib
```

A Flutter release app built and ran with it. `dart test` and `flutter test` failed. Both rename the library to its full path, and Blood's dylib has no room for that. In a quick check, 56 characters fitted and 64 didn't. The app's name for it, `@rpath/spike.framework/spike`, has 28.

```text
$ dart test
Exception: Failed to set install names for dylib .../lib/libspike.dylib
install_name_tool: changing install names or rpaths can't be redone for: .../lib/libspike.dylib
(for architecture arm64) because larger updated load commands do not fit (the program must
be relinked, and you may need to use -headerpad or -headerpad_max_install_names)
```

Passing the flag through `macos: Link { ld_flags: [...] }` in `package.blood` is refused by the same `blood build` command:

```text
error: package.blood: 1:104: '-Wl,-headerpad_max_install_names' is not allowed in 'ld_flags': a path stays inside
its package, and a flag is a language, macro, warning, optimisation or system-dir flag
```

**Workaround:** the hook builds a static library, and `clang -dynamiclib` turns it into a dylib with that flag.

### 2. A closure can't write to the caller's buffer

`std.hot.try_with_box(handle) { text => std.slice.copy_bytes(mut out, text) }` is refused by `blood check`:

```text
[access] rejected block_expand: a block that changes the caller's locals is blocked from
expanding by the callee's callback escape ceiling (`from { ... }`)
```

**Workaround:** `spike_string_copy` takes the text out with `try_box_take` and puts it back with `try_box_put`.

### 3. The C program didn't find the library

After `cc host.c build/libspike.dylib -o build/host`, `./build/host` stopped with `Library not loaded: @rpath/libspike.dylib ... no LC_RPATH's found`. Linking with `-Wl,-rpath,@executable_path` fixes it.

### 4. A test can't share a name with a function

`blood check` refused `test "sum"` next to `fn sum`. The test is now called "sums a slice".

```text
[load] rejected duplicate_definition: spike.sum (first declared at spike.blood:10:1, duplicate at spike.blood:57:1)
```

### 5. The app needs macOS 15

Blood builds for macOS 15.0 or newer, and Flutter's template starts at 12.0. The example's deployment target is now 15.0.

### Limits that need no fix here

- Intel Macs get no Blood code. Flutter's release build also asks for x64, and the hook prints a notice and skips it.
- The hook refuses an Android `minSdk` below 28. Only arm64 is supported.
- ffigen had no problem with Blood's header.

## Benchmark

Adding up 10 million `i64` values, 10 runs each, after 3 warm-up runs.

### macOS, four app starts

| App start | Blood through FFI, median (range) | Dart loop, median (range) |
|---|---|---|
| 1 | 3.46 ms (3.34 to 8.91) | 5.61 ms (5.34 to 8.98) |
| 2 | 3.29 ms (3.15 to 3.45) | 5.20 ms (5.07 to 5.36) |
| 3 | 3.22 ms (3.15 to 3.28) | 5.33 ms (5.12 to 5.77) |
| 4 | 3.33 ms (3.21 to 3.39) | 5.24 ms (5.16 to 5.63) |

Blood took 36% to 40% less time.

### Android, four app starts and one button press

| Run | Blood through FFI, median (range) | Dart loop, median (range) |
|---|---|---|
| Start 1 | 6.21 ms (5.59 to 6.75) | 9.70 ms (8.80 to 11.40) |
| Start 2 | 6.07 ms (3.98 to 24.05) | 6.74 ms (5.90 to 9.70) |
| Start 3 | 5.29 ms (3.58 to 6.31) | 7.66 ms (6.24 to 8.97) |
| Start 4 | 5.21 ms (3.54 to 6.54) | 6.97 ms (5.53 to 8.26) |
| Button | 4.39 ms (4.28 to 4.69) | 7.10 ms (7.01 to 7.20) |

Blood's median was lower every time, by 10% to 38%. The four starts are noisy, probably because the benchmark runs while the app is still opening. The button press, with the app already open, is the steadiest run, but it is only one.

### How it was measured

- **Android hardware:** Pixel 10 Pro, Tensor G5, Android 17 (API 37), charging, battery at 35 to 37 °C.
- **Mac hardware:** MacBook with an Apple M1 Pro and 16 GB of memory, on mains power, macOS 27.3.1.
- **Method:** Flutter release build, in a background isolate. Both sides read the same `Int64List`, take turns, and must reach the same total. The code is in `example/lib/benchmark.dart`.
- **Not the same work:** Blood checks every addition for overflow. Dart doesn't.
- **No copying:** the call is an FFI leaf call that reads Dart's memory directly. Garbage collection in the app waits until it ends, so long calls should copy the data first.
- This is one simple loop. It says nothing about other code.

## What a real bridge needs next, riskiest first

1. **Blood itself settling down.** It is pre-alpha and had five releases between 23 and 27 December 2026. A bridge has to support one exact version at a time.
2. **More of Android.** Only one device was tested. Devices with 16 KB memory pages are untested. 32-bit and x64 devices get no Blood code, and neither do versions before Android 9.
3. **Async and long calls.** Calls block their isolate. Callbacks from Blood threads into Dart are untested.
4. **Richer types.** Every struct, list or error needs an agreed byte format on both sides.
5. **iOS.** Blood only makes static libraries there, so the clang step from failure 1 is required. The `blood_flutter` package at the root of this repository already does this and has run in the simulator, but not on a phone.

## Draft for an upstream issue

Searching the Blood issues for `headerpad` and `install_name_tool` found nothing on this subject. Not filed.

> **[compiler] macOS: `--emit cdylib` leaves no room to change the install name**
>
> `install_name_tool` can't set an install name of 64 characters or more on this dylib from `blood build --emit cdylib`. `dart test` and `flutter test` set it to the library's full path, so they fail with a Blood dylib from a Dart build hook.
>
> Blood 0.0.25, macOS 27.3.1, Xcode 27.3, arm64.
>
> ```sh
> blood build spike --release --emit cdylib -o libspike.dylib
> install_name_tool -id /a/long/path/of/about/one/hundred/and/fifty/characters/libspike.dylib libspike.dylib
> ```
>
> The error is "larger updated load commands do not fit (the program must be relinked, and you may need to use -headerpad or -headerpad_max_install_names)".
>
> `-Wl,-headerpad_max_install_names` is refused in `ld_flags`. The way around it is `--emit staticlib` and then `clang -dynamiclib -Wl,-force_load,libspike.a -Wl,-headerpad_max_install_names`.
>
> Could Blood pass `-headerpad_max_install_names` when it links a macOS cdylib, or allow it in `ld_flags`?
