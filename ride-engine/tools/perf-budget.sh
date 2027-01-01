#!/bin/sh
# Times fixed views of the built world at 1080p in the ride engine and fails any view whose GPU frame time is over the
# budget (60 fps with headroom: 14.5 ms). Each view is built from aeolia.json by ride-viewer and timed per light by
# its GPU timer, its passes summed: rounds of 20 frames each timed alone, the median of the rounds' medians against the
# budget, as the GPU here is shared and noisy. Passes overlap on the GPU, so "span ms" (first pass's start to last's end)
# is the frame's own time. Stills of each view land in $OUT (a temporary folder) to look at.
#
#   ride-engine/tools/perf-budget.sh ["alpe-dhuez:11.5 harbour-crit:1.5"] ["midday cloudy"]
#
# RIDERS poses that many others round you (the app draws up to 45). BUDGET_MS, ROUNDS (5) and OUT override; run it
# with nothing else rendering, and compare changes back to back.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
repo="$here/.."
budget=${BUDGET_MS:-14.5}
rounds=${ROUNDS:-5}
riders=${RIDERS:-0}
views=${1:-"alpe-dhuez:11.5 harbour-crit:1.5 stelvio-prato:31 ventoux-bedoin:6.5 newland-ring:6.25 north-coast:23.5 beech-hills:6.6 pinewood-gravel:6"}
lights=$(echo "${2:-midday cloudy}" | tr ' ' ',')
out=${OUT:-$(mktemp -d)}
mkdir -p "$out"
cargo build --release -q -p viewer --manifest-path "$here/Cargo.toml" || exit 1
over=0
printf "%-24s %-10s %8s %8s %8s %8s %s\n" view light "med ms" "min ms" "max ms" "span ms" ""
for view in $views; do
  route=${view%%:*}
  km=${view##*:}
  result=$("$here/target/release/ride-viewer" --design "$repo/Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json" \
    --route "$route" --km "$km" --assets "$repo/world/assets" --size 1920x1080 --riders "$riders" --perf "$rounds" --light "$lights" \
    "$out/$route-$km.png" 2>"$out/$route-$km.log")
  if [ -z "$result" ]; then
    printf "%-24s %-10s %s\n" "$route $km" "" "failed: $(tail -1 "$out/$route-$km.log")"
    over=1
    continue
  fi
  echo "$result" | while read -r _ light median fastest slowest span; do
    verdict=$(awk -v m="$median" -v b="$budget" 'BEGIN { print (m > b ? "OVER" : "ok") }')
    printf "%-24s %-10s %8s %8s %8s %8s %s\n" "$route $km" "$light" "$median" "$fastest" "$slowest" "$span" "$verdict"
  done
  echo "$result" | awk -v b="$budget" '$3 > b { bad = 1 } END { exit !bad }' && over=1
done
echo "stills in $out"
exit $over
