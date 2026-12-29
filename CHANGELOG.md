# Changelog

This project follows [semantic versioning](https://semver.org). Before 1.0.0,
a new minor version (0.1 to 0.2) can break your code.

## 0.2.0 - 2026-12-29

### Added

- Android 9 or later on arm64. The app's `minSdk` must be 28 or higher, and
  `init` tells you if it isn't.

### Changed

- Android builds for arm64 now include the Blood code, so they stop if `minSdk`
  is below 28. Before, they succeeded without the Blood code.

## 0.1.0 - 2026-12-29

First release, for macOS 15.0 and iOS 17.4 or later on arm64. Needs Blood
0.0.25.

### Added

- `dart run blood_flutter init` creates a `blood/` folder with an example, and
  the build hook.
- `dart run blood_flutter generate` writes typed Dart code for your public
  Blood functions. Each one also gets an `Async` version that runs in another
  isolate.
- Support for numbers, `bool`, strings, bytes, lists, maps, sets, options,
  tuples, structs and enums.
- Blood errors listed in `fails` arrive as Dart exceptions. Bugs in Blood code
  arrive as `BloodTrap`.
- The build compiles your Blood code and stops if the generated Dart code is
  out of date.
- `isBloodSupported` tells you whether Blood code can run on this device.
