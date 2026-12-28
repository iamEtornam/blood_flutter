# blood_flutter

Write functions in [Blood](https://blood-lang.org), call them from Dart and
Flutter as ordinary typed functions.

**Experimental.** Blood itself is pre-alpha and has known memory-safety gaps.
Don't use this in an app people depend on.

```blood
/// Admits an adult.
pub fn admit(move p: Person) -> Person fails { TooYoung } {
    if p.age < 18 { fail TooYoung { age: p.age } }
    p
}
```

```dart
try {
  final p = admit(Person(name: 'Ama', age: 30, email: null));
  final q = await admitAsync(p); // Same call, in another isolate.
} on TooYoung catch (e) {
  print(e.age);
}
```

## What you need

- An arm64 Mac with Xcode, Dart 3.14 or later, and Flutter for Flutter apps
- Blood 0.0.25, in `~/.blood/bin` or on your `PATH`
- An app for macOS 15.0 or later, or iOS 17.4 or later

Android isn't supported yet.

## Set up

The package isn't on pub.dev, so add it by path, then create the files:

```bash
flutter pub add blood_flutter --path /path/to/blood_flutter
```

```bash
dart run blood_flutter init
```

`init` adds a `blood/` folder with the example above, and `hook/build.dart`. If
your Xcode projects allow older systems than Blood does, it prints what to
change.

```bash
dart run blood_flutter generate
```

`generate` writes Dart code to `lib/src/blood/`. Commit those files. Run it
again whenever you change a `pub` function or a type it uses. If you forget,
the next build stops and tells you. Changing only a function's body needs
nothing: the build compiles it.

```dart
import 'src/blood/api.g.dart';
```

Each Blood namespace in the `api` package gets its own file.

### Another Blood compiler

To build with a compiler in another place, add this to `pubspec.yaml`, and pass
the same path to `generate --blood`:

```yaml
hooks:
  user_defines:
    my_app: # Your package's name.
      blood_path: /path/to/blood
```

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

- A type in `fails` is thrown as is. All of them implement `BloodException`.
- `BloodTrap` means Blood code hit a bug, such as an index out of range. The
  app keeps running, but the memory that call used is never freed. Use `fails`
  for anything you expect to happen.
- Arguments and results can be up to 256 MiB each.

## Devices Blood can't run on

Builds for Intel Macs and other unsupported processors still succeed, without
the Blood code. Calling it there throws `UnsupportedError`, so check first:

```dart
import 'package:blood_flutter/blood_flutter.dart';

final result = isBloodSupported ? admit(person) : admitInDart(person);
```

## Limits

- Don't publish packages that contain Blood code made this way. Two copies in
  one app haven't been tested.
- Hot reload and hot restart keep the old Blood code. After changing Blood,
  stop the app and start it again. If you also ran `generate`, calls throw
  until you do.
