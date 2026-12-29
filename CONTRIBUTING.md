# Contributing to blood_flutter

Thank you for helping. Bug reports, documentation fixes and code are all
welcome. For a new feature or a change to the generated code, please open an
[issue](https://github.com/iamEtornam/blood_flutter/issues) first, so we can agree on the approach before you spend time on it.

## Report a bug

Please include:

- What you ran, what you expected, and the full output
- The smallest Blood function that shows the problem
- The output of `flutter --version` and `~/.blood/bin/blood --version`
- Your macOS and Xcode versions

If the problem also happens with Blood alone, report it to
[Blood](https://github.com/anomalyco/blood/issues) instead.

## Set up

You need a Mac with Apple silicon, macOS 15.0 or later, Xcode, Flutter with
Dart 3.14 or later, and Blood 0.0.25. The [README](README.md#get-started) shows
how to install Blood. For Android, you also need the Android SDK and NDK.
Without the NDK, the Android tests are skipped.

```bash
dart pub get
```

## Find your way around

| Path | What it does |
|---|---|
| `bin/`, `lib/src/cli.dart` | The `init` and `generate` commands |
| `lib/src/schema.dart` | Reads the public functions and types from Blood code |
| `lib/src/emit_blood.dart` | Writes the Blood side of the bridge |
| `lib/src/emit_dart.dart` | Writes the Dart side |
| `lib/src/codec.dart` | Turns values into bytes and back |
| `lib/src/bridge.dart` | Makes the calls and turns failures into exceptions |
| `lib/src/hook.dart` | Compiles and bundles the Blood code during a build |
| `example/` | The small project linked from the README |
| `test_fixtures/demo/` | A project that uses every supported type, for the tests |
| `blood_spike/` | An earlier experiment with macOS and Android. The package doesn't use it |

## Test your change

```bash
dart format --output=none --set-exit-if-changed bin lib test example
```

```bash
dart analyze
```

```bash
dart test
```

If you change what `generate` writes, update the files that depend on it, then
read the differences before you commit them:

```bash
UPDATE_GOLDEN=1 dart test
```

```bash
(cd example && dart run blood_flutter generate && dart run bin/main.dart)
```

If you change the build hook or `init`, also run the end-to-end check. It
follows the README from an empty Flutter project, and needs a running iOS
simulator:

```bash
tool/e2e.sh
```

To run it on an arm64 Android device too, connect one and pass its ID, which
`adb devices` shows. This also runs the tests for every type on the device:

```bash
tool/e2e.sh booted DEVICE_ID
```

## Open a pull request

- Keep it to one change, and say why it's needed.
- Add a test that fails without your change.
- Add a line to [CHANGELOG.md](CHANGELOG.md) if people using the package will
  notice it.
- Don't edit `.g.dart` files by hand.

By contributing, you agree that your work is released under the
[MIT license](LICENSE).

## Release a new version

For maintainers:

1. Set the version in `pubspec.yaml`, and the version and date in
   `CHANGELOG.md`.
2. Run every check above, including `tool/e2e.sh`.
3. Run `dart pub publish --dry-run`. It must report no warnings.
4. Commit, tag the commit `v` plus the version, and push both.
5. Run `dart pub publish`. A published version can't be deleted, only
   retracted within seven days.
