![blood_flutter: a Blood function and the Dart function it becomes](assets/banner.png)

Write functions in [Blood](https://blood-lang.org) and call them from Dart and
Flutter as ordinary typed functions. You never touch a pointer.

> **Experimental.** Blood is pre-alpha and has known memory-safety gaps. Don't
> use this in an app people depend on.

You write this in Blood:

```rust
/// Admits an adult.
pub fn admit(move p: Person) -> Person fails { TooYoung } {
    if p.age < 18 { fail TooYoung { age: p.age } }
    p
}
```

And call it from Dart:

```dart
try {
  final p = admit(Person(name: 'Ama', age: 30, email: null));
  final q = await admitAsync(p); // Same call, in another isolate.
} on TooYoung catch (e) {
  print(e.age);
}
```

`Person` and `TooYoung` are Dart classes, generated from the Blood code.

- **Typed both ways.** Structs become immutable classes, enums become sealed
  classes, and `Option<T>` becomes `T?`.
- **Errors you can catch.** What a Blood function can fail with arrives as a
  Dart exception of its own type.
- **An async version of every function**, so long work doesn't block the UI.
- **No separate build step.** `flutter run` compiles the Blood code, and stops
  if the Dart code is out of date.

## Where it runs

| Platform | Status |
|---|---|
| macOS 15.0 or later, Apple silicon | Works |
| iOS 17.4 or later | Works. Tested on an iPhone 13 Pro with iOS 27.2 |
| Android 9 or later, arm64 | Works. Tested on a Pixel 10 Pro with Android 17 |
| Windows, Linux | Not supported yet |
| Web | Not supported |

You need a Mac with Apple silicon, Xcode, Dart 3.14 or later, and Flutter if
you're building a Flutter app. Android also needs the Android SDK and NDK.

## Get started

**1. Install Blood 0.0.25.** Other versions don't work with this release.
Download the installer, read it, then run it:

```bash
curl -fsSLO https://github.com/anomalyco/blood/raw/HEAD/tools/install/install.sh
```

```bash
sh install.sh --version 0.0.25
```

**2. Add the package** to your app:

```bash
flutter pub add blood_flutter
```

**3. Create the Blood folder.** This adds `blood/`, with the example above, and
`hook/build.dart`. If your app allows systems older than Blood does, it prints
what to change. On Android, the build stops until `minSdk` is 28 or higher.

```bash
dart run blood_flutter init
```

**4. Generate the Dart code**, and commit what it writes to `lib/src/blood/`:

```bash
dart run blood_flutter generate
```

**5. Call it.** Each Blood namespace in the `api` package gets its own file:

```dart
import 'src/blood/api.g.dart';
```

The [example](example) folder has a small, complete project.

## When you change Blood code

| You changed | Do this |
|---|---|
| Only the body of a function | Stop the app and start it again |
| A `pub` function's signature, or a type it uses | Run `generate`, then stop the app and start it again |

Hot reload and hot restart keep the old Blood code.

## Types

| Blood | Dart |
|---|---|
| `i8` to `i64`, `u8` to `u64` | `int` |
| `f32`, `f64` | `double` |
| `bool`, `str` | `bool`, `String` |
| `Vec<u8>`, and `[u8]` as a parameter | `Uint8List` |
| `Vec<T>` | `List<T>` |
| `Option<T>` | `T?` |
| `Map<K, V>`, `Set<K>` | `Map<K, V>`, `Set<K>`, in key order |
| `(A, B)`, `(A, B, C)` | records |
| struct | an immutable class with `==` |
| enum without data | an `enum` |
| enum with data | a `sealed` class, with one subclass for each variant |

- Structs and enums need `@derive(bind.Pack)`.
- Map keys and set items must be `str`, `bool` or an integer.
- An integer that doesn't fit throws `RangeError`. That includes a `u64` of
  2^63 or more, which a Dart `int` can't hold.
- Functions that use anything else are skipped. `generate` names each one and
  says why.
- Private struct fields become visible in Dart.

## Errors

| In Blood | In Dart |
|---|---|
| A type listed in `fails` | That type is thrown. All of them implement `BloodException` |
| A bug, such as an index out of range | `BloodTrap` is thrown |

The app keeps running after a `BloodTrap`, but the memory that call used is
never freed. Use `fails` for anything you expect to happen.

## Devices Blood can't run on

Builds for other systems and processors still succeed, but without the Blood
code. That includes Intel Macs, 32-bit Android phones and x64 Android
emulators. Calling it there throws `UnsupportedError`, so check first:

```dart
import 'package:blood_flutter/blood_flutter.dart';

final result = isBloodSupported ? admit(person) : admitInDart(person);
```

## Limits

- Arguments and results can be up to 256 MiB each.
- The build fails if the path to your project contains a comma.
- Don't publish packages that contain Blood code made this way. Two copies in
  one app haven't been tested.

## Use another Blood compiler

To build with a compiler in another place, add this to `pubspec.yaml`, and pass
the same path to `generate --blood`:

```yaml
hooks:
  user_defines:
    my_app: # Your package's name.
      blood_path: /path/to/blood
```

It still has to be Blood 0.0.25.

## Contributing

Bug reports and pull requests are welcome. Start with
[CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE). Blood is a separate project with its own license.
