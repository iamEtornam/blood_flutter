#!/bin/sh
# Writes src/spike.h with Blood, then lib/src/bindings.g.dart with ffigen.
set -eu
cd "$(dirname "$0")/.."
PATH="$HOME/.blood/bin:$PATH"
mkdir -p ../native/build
(cd ../native && blood build spike --release --emit cdylib \
  --emit-header ../blood_spike/src/spike.h -o build/libspike.dylib)
dart run ffigen --config ffigen.yaml
