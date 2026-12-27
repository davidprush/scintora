#!/bin/bash
# Builds libghostty-vt from its pinned source with a pinned, checksummed Zig, and packs it as Vendor/GhosttyVt.xcframework.
# Usage: scripts/build_libghostty.sh [work-folder]
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
WORK="${1:-${TMPDIR:-/tmp}/scintora-libghostty}"
TAG="vt-1.1.0"
COMMIT="58deb5fb92503433c9da25047f9e7932b0ef1a2c"
ZIG_VERSION="0.17.0"
ZIG_SHA="b607e9b9234790a008116ae5bdb71c6243b84b9fb42a53a9e70fde41c06c536a"
ZIG_NAME="zig-aarch64-macos-$ZIG_VERSION"

mkdir -p "$WORK"; WORK="$(cd "$WORK" && pwd)"
if [ ! -x "$WORK/$ZIG_NAME/zig" ]; then
  curl -fsSL -o "$WORK/$ZIG_NAME.tar.xz" "https://ziglang.org/download/$ZIG_VERSION/$ZIG_NAME.tar.xz"
  echo "$ZIG_SHA  $WORK/$ZIG_NAME.tar.xz" | shasum -a 256 -c - >/dev/null
  tar -xf "$WORK/$ZIG_NAME.tar.xz" -C "$WORK"
fi
if [ ! -d "$WORK/ghostty-vt/.git" ]; then
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$TAG" https://github.com/ghostty-org/ghostty "$WORK/ghostty-vt"
fi
[ "$(git -C "$WORK/ghostty-vt" rev-parse HEAD)" = "$COMMIT" ] || { echo "The source is not the pinned commit $COMMIT" >&2; exit 1; }

rm -rf "$WORK/out" "$WORK/pack"
( cd "$WORK/ghostty-vt" && "$WORK/$ZIG_NAME/zig" build -Demit-lib-vt -Doptimize=ReleaseFast -Dtarget=aarch64-macos.15.0 -Dcpu=apple_m1 -p "$WORK/out" )

mkdir -p "$WORK/pack/headers"
cp "$WORK/out/lib/libghostty-vt.a" "$WORK/pack/libghostty-vt.a"
strip -S "$WORK/pack/libghostty-vt.a" 2>/dev/null
cp -R "$WORK/out/include/ghostty" "$WORK/pack/headers/ghostty"
cat > "$WORK/pack/headers/module.modulemap" <<'MAP'
module GhosttyVt {
    header "ghostty/vt.h"
    export *
}
MAP
rm -rf "$ROOT/Vendor/GhosttyVt.xcframework"; mkdir -p "$ROOT/Vendor"
xcodebuild -create-xcframework -library "$WORK/pack/libghostty-vt.a" -headers "$WORK/pack/headers" -output "$ROOT/Vendor/GhosttyVt.xcframework" >/dev/null
( cd "$ROOT/Vendor" && find GhosttyVt.xcframework -type f | LC_ALL=C sort | xargs shasum -a 256 > GhosttyVt.sha256 )
cat > "$ROOT/Vendor/GhosttyVt.source" <<SRC
library: libghostty-vt 1.1.0
source: https://github.com/ghostty-org/ghostty tag $TAG commit $COMMIT
compiler: Zig $ZIG_VERSION sha256 $ZIG_SHA
options: ReleaseFast, aarch64-macos.15.0, apple_m1
SRC
echo "Built Vendor/GhosttyVt.xcframework"
