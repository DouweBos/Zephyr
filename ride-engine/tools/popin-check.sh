#!/bin/sh
# Rides stretches of a town, two woods, a climb and Summit Isle in real time through the engine's own world stream
# (ride-popin, the app's path) and fails if any large piece of scenery (2.5 m or more) comes into view nearer than
# 100 m, or leaves it, or if a tile's placement overhangs the box its scenery is culled by. About 90 s a stretch.
#
#   ride-engine/tools/popin-check.sh ["harbour-crit:0:1.6 beech-hills:5.5:7.1"]
#
# SPEED (16 m/s), MIN_M (100) and LARGE_M (2.5) override.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
stretches=${1:-"harbour-crit:0:1.6 pinewood-gravel:5:6.6 beech-hills:5.5:7.1 ventoux-bedoin:7.5:9.1 alpe-dhuez:3:4.6 market-to-the-alpe:8.6:10.2"}
cargo build --release -q -p viewer --manifest-path "$here/Cargo.toml" || exit 1
bad=0
for s in $stretches; do
  route=${s%%:*}; rest=${s#*:}; from=${rest%%:*}; to=${rest#*:}
  "$here/target/release/ride-popin" --route "$route" --from "$from" --to "$to" --speed "${SPEED:-16}" --min "${MIN_M:-100}" --large "${LARGE_M:-2.5}" 2>/dev/null || bad=1
done
exit $bad
