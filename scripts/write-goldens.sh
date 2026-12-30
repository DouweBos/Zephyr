#!/bin/sh
# Rewrites engine/test/golden/ from the Swift that remains (library, metrics, readiness, progress, events), for the
# TypeScript engine's parity tests (spec/composites/backend.md, Parity). The planning goldens are frozen: their Swift is gone. Pass a suite name (e.g. PlannerGoldenTests) to rewrite only its files.
set -e
cd "$(dirname "$0")/.."
TZ=Europe/Amsterdam ZEPHYR_WRITE_GOLDENS=1 swift test --filter "${1:-GoldenTests}"
