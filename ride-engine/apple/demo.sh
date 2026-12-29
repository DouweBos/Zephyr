#!/bin/sh
# Builds the engine's static library and a tiny AppKit window that hosts it, then draws a recording.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
cd "$here"
cargo build --release -p ride_ffi
mkdir -p target/demo
swiftc -O apple/Demo/main.swift -I apple/include -L target/release -lride_ffi \
  -framework Metal -framework QuartzCore -framework AppKit -o target/demo/ride-demo
target/demo/ride-demo "$@"
