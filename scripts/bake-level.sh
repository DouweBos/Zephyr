#!/bin/sh
# Bakes Aeolia's design into the island level at world/level/aeolia (spec/composites/island-level.md), which the Mac's
# engine and the web draw their tiles from. Design edits through zephyr-island re-bake the tiles they touch; rerun this
# after changing the generator (level_parity.rs fails until it's run).
set -e
repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo/ride-engine"
cargo build --release -p island --bin zephyr-island
exec "$repo/ride-engine/target/release/zephyr-island" bake --out "$repo/world/level/aeolia" "$@"
