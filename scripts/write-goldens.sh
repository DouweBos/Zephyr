#!/bin/sh
# Rewrites engine/test/golden/ from the Swift engine, for the TypeScript engine's parity tests
# (spec/composites/backend.md, Parity). Pass a suite name (e.g. PlannerGoldenTests) to rewrite only its files.
set -e
cd "$(dirname "$0")/.."
TZ=Europe/Amsterdam ZEPHYR_WRITE_GOLDENS=1 swift test --filter "${1:-GoldenTests}"
