#!/bin/bash
# Builds rust/pmd-ffi as Frameworks/PmdFFI.xcframework.
#
# Builds every Apple slice whose Rust target is installed. With rustup:
#   rustup target add aarch64-apple-darwin x86_64-apple-darwin \
#     aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
# Homebrew's Rust has only the host target, which gives a macOS-only framework.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CRATE="$ROOT/rust/pmd-ffi"
TARGET_DIR="${CARGO_TARGET_DIR:-$ROOT/rust/target}"
OUT="$ROOT/Frameworks"
LIB=libpmd_ffi.a
export CARGO_TARGET_DIR="$TARGET_DIR"
export MACOSX_DEPLOYMENT_TARGET=14.0
export IPHONEOS_DEPLOYMENT_TARGET=17.0

# Xcode's build phase runs with a minimal PATH.
export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

installed() {
  if command -v rustup >/dev/null 2>&1; then
    rustup target list --installed
  else
    rustc -vV | sed -n 's/^host: //p'
  fi
}
TARGETS="$(installed)"
has() { grep -qx "$1" <<<"$TARGETS"; }

build() {
  echo "building $1"
  cargo build --manifest-path "$CRATE/Cargo.toml" --release --target "$1"
}

# Joins the slices of one platform that were built into one library.
fat() {
  local name="$1"; shift
  local libs=()
  for target in "$@"; do
    if has "$target"; then
      build "$target"
      libs+=("$TARGET_DIR/$target/release/$LIB")
    fi
  done
  [ ${#libs[@]} -eq 0 ] && return 1
  mkdir -p "$OUT/build/$name"
  lipo -create "${libs[@]}" -output "$OUT/build/$name/$LIB"
  echo "$OUT/build/$name/$LIB"
}

ARGS=()
if lib=$(fat macos aarch64-apple-darwin x86_64-apple-darwin | tail -1); then ARGS+=(-library "$lib" -headers "$CRATE/include"); fi
if lib=$(fat ios aarch64-apple-ios | tail -1); then ARGS+=(-library "$lib" -headers "$CRATE/include"); fi
if lib=$(fat ios-sim aarch64-apple-ios-sim x86_64-apple-ios | tail -1); then ARGS+=(-library "$lib" -headers "$CRATE/include"); fi

if [ ${#ARGS[@]} -eq 0 ]; then
  echo "error: no Apple Rust target is installed" >&2
  exit 1
fi

rm -rf "$OUT/PmdFFI.xcframework"
xcodebuild -create-xcframework "${ARGS[@]}" -output "$OUT/PmdFFI.xcframework"
echo "wrote $OUT/PmdFFI.xcframework"
