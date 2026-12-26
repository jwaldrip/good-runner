#!/bin/sh
set -eu

if [ "$#" -ne 1 ]; then
  echo "usage: sh vz/build.sh OUTPUT_DIR" >&2
  exit 2
fi
src=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
out=$1
mkdir -p "$out"
out=$(CDPATH= cd -- "$out" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/gr-vz-build.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
xcrun clang -O2 -Wall -Wextra -Werror -c "$src/gr-vz-support.c" -o "$tmp/support.o"
xcrun swiftc -O -parse-as-library "$src/gr-vz.swift" "$src/gr-vz-build-base.swift" "$src/gr-vz-disk-policy.swift" "$src/gr-stream.swift" "$tmp/support.o" -o "$out/gr-vz"
# Ad-hoc unless a release names a Developer ID, which notarization requires.
if [ -n "${GR_SIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$GR_SIGN_IDENTITY" --entitlements "$src/entitlements.plist" "$out/gr-vz"
else
  codesign --force --sign - --entitlements "$src/entitlements.plist" "$out/gr-vz"
fi
cp "$src/gr-vsock-bridge.swift" "$tmp/main.swift"
xcrun swiftc -O "$tmp/main.swift" "$src/gr-stream.swift" -o "$out/gr-vsock-bridge"
xcrun clang -O2 -Wall -Wextra -Werror "$src/gr-pf-natlook.c" -o "$out/gr-pf-natlook"
