#!/bin/bash
# Follows the README from an empty Flutter project, then builds and runs the
# app on this Mac and in an iOS simulator.
#
#   tool/e2e.sh [simulator id]     Default: the simulator that is running.
set -euo pipefail

package=$(cd "$(dirname "$0")/.." && pwd)
simulator=${1:-booted}
work=$(mktemp -d)
bundle=com.example.bloodE2e
echo "Working in $work"

cleanup() {
  xcrun simctl uninstall "$simulator" "$bundle" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

cd "$work"
flutter create --offline --platforms macos,ios --org com.example blood_e2e >create.log
cd blood_e2e
flutter pub add blood_flutter --path "$package" --offline >/dev/null
dart run blood_flutter init

# What init asks for.
sed -i '' 's/IPHONEOS_DEPLOYMENT_TARGET = .*;/IPHONEOS_DEPLOYMENT_TARGET = 17.4;/' \
  ios/Runner.xcodeproj/project.pbxproj
sed -i '' 's/MACOSX_DEPLOYMENT_TARGET = .*;/MACOSX_DEPLOYMENT_TARGET = 15.0;/' \
  macos/Runner.xcodeproj/project.pbxproj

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
for name in macos simulator device; do cp -R blood_e2e "$name"; done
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
echo 'BLOOD_FLUTTER PASS on macOS and the iOS simulator'
