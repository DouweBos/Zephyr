#!/usr/bin/env bash
# Renders the lobby's route hero stills through the ride engine's viewer into world/assets/generated/route-heroes/:
# each Aeolia route 150 m below the top of its longest climb, among its crowds and seen from a little higher, or 40% round
# a route without one. Usage: scripts/render-route-heroes.sh [route id…]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/world/assets/generated/route-heroes"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"
(cd "$ROOT/ride-engine" && cargo build --release -q -p viewer)
VIEWER="$ROOT/ride-engine/target/release/ride-viewer"
python3 - "$ROOT/engine/catalog/world.json" "$@" > "$TMP/points" <<'PY'
import json, sys
routes = json.load(open(sys.argv[1]))["routes"]
only = set(sys.argv[2:])
for r in routes:
    if r["isClassicClimb"] or (only and r["id"] not in only):
        continue
    climbs = [s for s in r["segments"] if s["kind"] == "climb"]
    if climbs:
        c = max(climbs, key=lambda s: s["endM"] - s["startM"])
        m, raise_m = max(c["startM"], c["endM"] - 150), 1.5
    else:
        m, raise_m = 0.4 * r["lengthM"], 0
    print(r["id"], round(m / 1000, 2), raise_m)
PY
while read -r id km raise; do
  "$VIEWER" --design "$ROOT/Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json" --assets "$ROOT/world/assets" \
    --route "$id" --km "$km" --riders 4 --raise "$raise" --size 960x540 "$TMP/$id.png" > /dev/null
  sips -s format jpeg -s formatOptions 65 "$TMP/$id.png" --out "$OUT/$id.jpg" > /dev/null
  echo "$id at $km km"
done < "$TMP/points"
