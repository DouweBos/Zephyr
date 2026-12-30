#!/bin/sh
# Bakes Aeolia's design into the island level at world/level/aeolia (spec/composites/island-level.md), which the Mac's
# engine and the web draw their tiles from, then writes the level's routes to engine/catalog/world.json for the
# backend. Design edits through zephyr-island re-bake the tiles they touch; rerun this after changing the generator
# (level_parity.rs fails until it's run) or the route library (island's world_routes test fails until it's run).
set -e
repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo/ride-engine"
cargo build --release -p island --bin zephyr-island
"$repo/ride-engine/target/release/zephyr-island" bake --out "$repo/world/level/aeolia" "$@"
exec "$repo/ride-engine/target/release/zephyr-island" world-routes --out "$repo/engine/catalog/world.json"
