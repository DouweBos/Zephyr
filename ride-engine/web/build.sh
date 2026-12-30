#!/bin/sh
# Builds the engine for the browser into web/pkg. Serve web/ (with recordings/ beside index.html, and assets/ linked
# to Zephyr World's world/assets to dress the world) over http.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
cd "$here"
cargo build --release -p ride_web --target wasm32-unknown-unknown
wasm-bindgen --target web --no-typescript --out-dir web/pkg target/wasm32-unknown-unknown/release/ride_web.wasm
ls -la web/pkg
