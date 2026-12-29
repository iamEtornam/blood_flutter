#!/bin/bash
# Follows the README from an empty Flutter project, then builds and runs the
# app on this Mac and in an iOS simulator. With an Android device, it also runs
# the app and the demo package's tests there.
#
#   tool/e2e.sh [simulator id] [android device id]
#
# Default: the simulator that is running, and no Android device.
set -euo pipefail

package=$(cd "$(dirname "$0")/.." && pwd)
simulator=${1:-booted}
android=${2:-}
adb=${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb
work=$(mktemp -d)
bundle=com.example.bloodE2e
android_app=com.example.blood_e2e
echo "Working in $work"

cleanup() {
  xcrun simctl uninstall "$simulator" "$bundle" >/dev/null 2>&1 || true
  if [ -n "$android" ]; then
    "$adb" -s "$android" uninstall "$android_app" >/dev/null 2>&1 || true
    "$adb" -s "$android" uninstall com.example.demo >/dev/null 2>&1 || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT

cd "$work"
flutter create --offline --platforms macos,ios,android --org com.example blood_e2e >create.log
cd blood_e2e
flutter pub add blood_flutter --path "$package" --offline >/dev/null
dart run blood_flutter init

# What init asks for.
sed -i '' 's/IPHONEOS_DEPLOYMENT_TARGET = .*;/IPHONEOS_DEPLOYMENT_TARGET = 17.4;/' \
  ios/Runner.xcodeproj/project.pbxproj
sed -i '' 's/MACOSX_DEPLOYMENT_TARGET = .*;/MACOSX_DEPLOYMENT_TARGET = 15.0;/' \
  macos/Runner.xcodeproj/project.pbxproj
sed -i '' 's/minSdk = .*/minSdk = 28/' android/app/build.gradle.kts

dart run blood_flutter generate

cat >lib/main.dart <<'DART'
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'src/blood/api.g.dart';

Future<bool> check() async {
  const ama = Person(name: 'Ama', age: 30, email: null);
  if (admit(ama) != ama || await admitAsync(ama) != ama) return false;
  try {
    admit(const Person(name: 'Kofi', age: 12, email: null));
    return false;
  } on TooYoung catch (e) {
    return e.age == 12;
  }
}

Future<void> main() async {
  runApp(const SizedBox());
  Object result;
  try {
    result = await check() ? 'PASS' : 'FAIL';
  } catch (e) {
    result = 'FAIL $e';
  }
  if (Platform.isAndroid) {
    debugPrint('BLOOD_FLUTTER $result'); // stdout goes nowhere there.
    return;
  }
  stdout.writeln('BLOOD_FLUTTER $result');
  await stdout.flush();
  exit(0);
}
DART
cat >test/widget_test.dart <<'DART'
import 'package:blood_e2e/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('calls Blood', (tester) async {
    expect(await tester.runAsync(check), isTrue);
  });
}
DART

# Each build gets its own copy, so they can run at the same time.
cd "$work"
for name in macos simulator device android; do cp -R blood_e2e "$name"; done
pids=()
start() {
  local name=$1 dir=$2
  shift 2
  (cd "$dir" && "$@") >"$name.log" 2>&1 &
  pids+=("$name:$!")
}
start test blood_e2e flutter test
start macos macos flutter build macos
start simulator simulator flutter build ios --simulator
start device device flutter build ios --release --no-codesign
start android android flutter build apk --release

failed=0
for entry in "${pids[@]}"; do
  if wait "${entry#*:}"; then
    echo "ok: ${entry%%:*}"
  else
    echo "FAILED: ${entry%%:*}"
    tail -40 "$work/${entry%%:*}.log"
    failed=1
  fi
done
[ "$failed" = 0 ] || exit 1

# Runs a command for at most 60 seconds and looks for the app's own verdict.
verdict() {
  local name=$1
  shift
  "$@" >"$name.run" 2>&1 &
  local pid=$!
  for _ in $(seq 60); do
    grep -q 'BLOOD_FLUTTER' "$name.run" && break
    sleep 1
  done
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  if grep -q 'BLOOD_FLUTTER PASS' "$name.run"; then
    echo "ok: $name app ran"
  else
    echo "FAILED: $name app"
    tail -20 "$name.run"
    exit 1
  fi
}
verdict macos \
  macos/build/macos/Build/Products/Release/blood_e2e.app/Contents/MacOS/blood_e2e
xcrun simctl install "$simulator" simulator/build/ios/iphonesimulator/Runner.app
verdict simulator \
  xcrun simctl launch --console-pty --terminate-running-process "$simulator" "$bundle"

if [ -z "$android" ]; then
  echo 'BLOOD_FLUTTER PASS on macOS and the iOS simulator. Android was only built.'
  exit 0
fi
"$adb" -s "$android" install -r \
  android/build/app/outputs/flutter-apk/app-release.apk >/dev/null
"$adb" -s "$android" shell am start -W -n "$android_app/.MainActivity" >/dev/null
verdict android "$adb" -s "$android" logcat \
  "--pid=$("$adb" -s "$android" shell pidof "$android_app")" -s flutter

# The demo package's tests, which cover every type, in an app of the same name.
flutter create --offline --platforms android --org com.example demo >create.log
cd demo
flutter pub add blood_flutter --path "$package" --offline >/dev/null
flutter pub add dev:integration_test --sdk flutter --offline >/dev/null
sed -i '' 's/minSdk = .*/minSdk = 28/' android/app/build.gradle.kts
cp -R "$package/test_fixtures/demo/blood" "$package/test_fixtures/demo/hook" .
mkdir -p lib/src integration_test
cp -R "$package/test_fixtures/demo/lib/src/blood" lib/src/
sed -e '/^@TestOn/d' -e 's#package:test/test.dart#package:flutter_test/flutter_test.dart#' \
  "$package/test_fixtures/demo/test/demo_test.dart" >integration_test/demo_test.dart
flutter test -d "$android" integration_test/demo_test.dart
echo 'BLOOD_FLUTTER PASS on macOS, the iOS simulator and Android'
