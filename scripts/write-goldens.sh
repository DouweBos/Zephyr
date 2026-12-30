#!/bin/sh
# Rewrites engine/test/golden/ from the Swift that remains (library, load scoring, power curves, rides' facts, compliance, events, FIT), and
# ride-engine/tests/golden/, for the TypeScript engine's and the Rust ride engine's parity tests (spec/composites/backend.md,
# spec/composites/ride-engine.md). The planning, metrics, readiness and progression goldens are frozen: their Swift is gone. So is
# ride-engine/tests/golden/meshes/ (the app's world builders, now the Rust meshes crate's), which `cargo test -p meshes` keeps
# replaying, and ride-engine/tests/golden/island/ (the retired Swift zephyr-island's transcript), which `cargo test -p island` keeps
# replaying. Pass a suite name (e.g. PlannerGoldenTests) to rewrite only its files.
set -e
cd "$(dirname "$0")/.."
TZ=Europe/Amsterdam ZEPHYR_WRITE_GOLDENS=1 swift test --filter "${1:-GoldenTests}"
