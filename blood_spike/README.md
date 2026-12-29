# Blood in Flutter: a feasibility spike

A Flutter app that calls functions written in [Blood](https://github.com/anomalyco/blood) through `dart:ffi`. It runs on macOS (Apple Silicon) and on arm64 Android, tested on a Pixel 10 Pro. [FINDINGS.md](FINDINGS.md) has the verdict.

| Folder | What it holds |
|---|---|
| `native/` | The Blood package, and `host.c`, which calls it from C |
| `blood_spike/` | The Dart package: build hook, ffigen bindings and a typed API |
| `example/` | The Flutter app |

## Versions used

| Tool | Version |
|---|---|
| Blood | 0.0.25 (store vintage #e480e909), pinned in `native/package.blood` |
| Flutter | 3.50.4 stable |
| Dart | 3.14.4 |
| ffigen | 20.1.1 |
| Xcode | 27.3 on macOS 27.3.1 |
| Android | SDK 37.0.0, NDK 29.0.14033849, Java 21 |

`flutter doctor` reported no issues.

## Set up

You need an Apple Silicon Mac with macOS 15 or newer, Xcode and Flutter. Android also needs the Android SDK and NDK.

Download the Blood installer, read it, then run it:

```sh
curl -fsSLO https://github.com/anomalyco/blood/raw/HEAD/tools/install/install.sh
sh install.sh --version 0.0.25
```

The build hook expects the compiler at `~/.blood/bin/blood`.

## Run on macOS

```sh
cd example
flutter run -d macos
```

The hook compiles the Blood code, so there is no manual step.

For the benchmark, press "Sum 10 million numbers" in a release build, or print it at startup:

```sh
flutter run -d macos --release --dart-define=BENCH=true
```

## Run on Android

Connect an arm64 device with Android 9 (API 28) or newer:

```sh
cd example
flutter devices
flutter run -d DEVICE_ID --release --dart-define=BENCH=true
```

To build only the app file:

```sh
flutter build apk --release --target-platform android-arm64
```

## Test

```sh
cd native && ~/.blood/bin/blood test
cd ../blood_spike && dart test
cd ../example && flutter test
```

Call the library from C:

```sh
cd native && mkdir -p build
~/.blood/bin/blood build spike --release --emit cdylib --emit-header ../blood_spike/src/spike.h -o build/libspike.dylib
cc -Wall -Wextra host.c build/libspike.dylib -Wl,-rpath,@executable_path -o build/host
./build/host
```

After you change an exported function's signature, run `blood_spike/tool/generate.sh`. It writes a new header with Blood and new bindings with ffigen.
