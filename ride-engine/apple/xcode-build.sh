#!/bin/sh
# Xcode's "Build Ride Engine" phase: builds ride_ffi for the build's platform (the Mac, an iPhone or its simulator) and
# each of its architectures (always optimised: the renderer in a debug build can't hold a frame), and lipos it to
# $RIDE_ENGINE_LIB_DIR/libride_ffi.a for the linker.
set -e
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
if ! command -v cargo >/dev/null; then
  echo "error: the ride engine needs Rust: install it from https://rustup.rs"
  exit 1
fi
here=$(cd "$(dirname "$0")/.." && pwd)
out="${RIDE_ENGINE_LIB_DIR:?}"
mkdir -p "$out"
# Xcode's environment points cc at its own SDK settings; cargo's build scripts want the host's.
unset SDKROOT MACOSX_DEPLOYMENT_TARGET IPHONEOS_DEPLOYMENT_TARGET
export MACOSX_DEPLOYMENT_TARGET=15.0 IPHONEOS_DEPLOYMENT_TARGET=18.0
platform="${PLATFORM_NAME:-macosx}"
libs=""
for arch in ${ARCHS:-arm64}; do
  case "$platform/$arch" in
    macosx/arm64) target=aarch64-apple-darwin ;;
    macosx/x86_64) target=x86_64-apple-darwin ;;
    iphoneos/arm64) target=aarch64-apple-ios ;;
    iphonesimulator/arm64) target=aarch64-apple-ios-sim ;;
    iphonesimulator/x86_64) target=x86_64-apple-ios ;;
    *) echo "error: no ride engine target for $platform $arch"; exit 1 ;;
  esac
  rustup target add "$target" >/dev/null 2>&1 || true
  cargo build --release -p ride_ffi --target "$target" --manifest-path "$here/Cargo.toml"
  libs="$libs $here/target/$target/release/libride_ffi.a"
done
# shellcheck disable=SC2086
lipo -create $libs -output "$out/libride_ffi.a.tmp"
if ! cmp -s "$out/libride_ffi.a.tmp" "$out/libride_ffi.a"; then mv "$out/libride_ffi.a.tmp" "$out/libride_ffi.a"; else rm "$out/libride_ffi.a.tmp"; fi
