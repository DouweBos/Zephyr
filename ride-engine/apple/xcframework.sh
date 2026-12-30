#!/bin/sh
# Builds RideEngine.xcframework (macOS, iOS, iOS simulator) into target/apple for the Zephyr app to link.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
cd "$here"
for target in aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim; do
  cargo build --release -p ride_ffi --target "$target"
done
rm -rf target/apple/RideEngine.xcframework
xcodebuild -create-xcframework \
  -library target/aarch64-apple-darwin/release/libride_ffi.a -headers apple/include \
  -library target/aarch64-apple-ios/release/libride_ffi.a -headers apple/include \
  -library target/aarch64-apple-ios-sim/release/libride_ffi.a -headers apple/include \
  -output target/apple/RideEngine.xcframework
du -sh target/apple/RideEngine.xcframework
