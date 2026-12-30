#!/bin/sh
# Bakes Aeolia's design into the island level at world/level/aeolia (spec/composites/island-level.md), which the Mac's
# engine and the web then draw their tiles from. Not in git while it's ~370 MB: rerun after changing the design.
set -e
repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo/ride-engine"
cargo build --release -p island --bin zephyr-island
exec "$repo/ride-engine/target/release/zephyr-island" bake --out "$repo/world/level/aeolia" "$@"
