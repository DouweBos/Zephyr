#!/bin/sh
# Rewrites engine/test/golden/ from the Swift that remains (load scoring, power curves, rides' facts, compliance), and
# ride-engine/tests/golden/sim's routes and random numbers, for the TypeScript engine's and the Rust ride engine's parity tests
# (spec/composites/backend.md, spec/composites/ride-engine.md). Frozen, their Swift gone: the planning, metrics, readiness,
# progression, library and workouts/preview goldens (the backend expands workouts now); engine/test/golden/fit/activities.json; engine/test/golden/events/ (the Swift
# calendar, now the backend's, `npm test -w engine`); ride-engine/tests/golden/meshes/ (the app's world builders, now the
# meshes crate's); ride-engine/tests/golden/island/ (the retired Swift zephyr-island's transcript, `cargo test -p island`);
# ride-engine/tests/golden/world/'s import-*.json and free-rides.json (GPX import, tile fetches, the route builder and free rides,
# moved to the world crate in step 3); and the
# rest of ride-engine/tests/golden/sim/ (physics, drafting, the group, events' schedule, layouts and loads, the trainer, sensors,
# fan, feel, power match, workout players and recorders, ride sessions, FIT), the ride's Swift having moved to the ride engine in
# step 2: `cargo test -p sim` keeps replaying them. Pass a suite name (e.g. PlannerGoldenTests) to rewrite only its files.
set -e
cd "$(dirname "$0")/.."
TZ=Europe/Amsterdam ZEPHYR_WRITE_GOLDENS=1 swift test --filter "${1:-GoldenTests}"
