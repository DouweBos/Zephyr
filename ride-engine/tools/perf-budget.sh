#!/bin/sh
# Times fixed views of the built world at 1080p in the ride engine and fails any view whose GPU frame time is over the
# budget (60 fps with headroom: 14.5 ms), and fails the run when the mean over every view and light is over 10 ms
# (MEAN_MS). Each view is built from aeolia.json by ride-viewer and timed per light by
# its GPU timer, its passes summed: rounds of 20 frames each timed alone, the median of the rounds' medians against the
# budget, as the GPU here is shared and noisy. Passes overlap on the GPU, so "span ms" (first pass's start to last's end)
# is the frame's own time. Stills of each view land in $OUT (a temporary folder) to look at.
#
#   ride-engine/tools/perf-budget.sh ["alpe-dhuez:4.13 harbour-crit:1.5:50"] ["midday cloudy"]
#
# A view's third field packs that many others into one race bunch round you with fans along both verges (the crowded
# views: a summit finish and a town). RIDERS poses that many others round you in the rest (the app draws up to 45).
# market-to-the-alpe:9.63 looks into a plaza gate about 20 m off, its window drawn.
# BUDGET_MS, MEAN_MS, ROUNDS (5) and OUT override; run it with nothing else rendering, and compare changes back to back.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
repo="$here/.."
budget=${BUDGET_MS:-14.5}
mean_budget=${MEAN_MS:-10}
rounds=${ROUNDS:-5}
riders=${RIDERS:-0}
views=${1:-"alpe-dhuez:4.13 harbour-crit:1.5 stelvio-prato:25.56 ventoux-bedoin:0.67 newland-ring:6.25 north-coast:23.5 beech-hills:6.6 ventoux-bedoin:8.5 pinewood-gravel:6 alpe-dhuez:4.13:50 harbour-crit:1.5:50 market-to-the-alpe:9.62 market-to-the-alpe:9.63"}
lights=$(echo "${2:-midday cloudy}" | tr ' ' ',')
out=${OUT:-$(mktemp -d)}
mkdir -p "$out"
medians="$out/medians.txt"
: > "$medians"
cargo build --release -q -p viewer --manifest-path "$here/Cargo.toml" || exit 1
over=0
printf "%-24s %-10s %8s %8s %8s %8s %s\n" view light "med ms" "min ms" "max ms" "span ms" ""
for view in $views; do
  route=${view%%:*}
  rest=${view#*:}
  km=${rest%%:*}
  bunch=""
  [ "$rest" != "$km" ] && bunch=${rest#*:}
  name="$route $km${bunch:+ +$bunch}"
  file="$route-$km${bunch:+-$bunch}"
  if [ -n "$bunch" ]; then
    set -- --riders "$bunch" --bunch --crowd
  else
    set -- --riders "$riders"
  fi
  result=$("$here/target/release/ride-viewer" --design "$repo/Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json" \
    --route "$route" --km "$km" --assets "$repo/world/assets" --size 1920x1080 "$@" --perf "$rounds" --light "$lights" \
    "$out/$file.png" 2>"$out/$file.log")
  if [ -z "$result" ]; then
    printf "%-24s %-10s %s\n" "$name" "" "failed: $(tail -1 "$out/$file.log")"
    over=1
    continue
  fi
  echo "$result" | while read -r _ light median fastest slowest span; do
    verdict=$(awk -v m="$median" -v b="$budget" 'BEGIN { print (m > b ? "OVER" : "ok") }')
    printf "%-24s %-10s %8s %8s %8s %8s %s\n" "$name" "$light" "$median" "$fastest" "$slowest" "$span" "$verdict"
  done
  echo "$result" | awk -v b="$budget" '$3 > b { bad = 1 } END { exit !bad }' && over=1
  echo "$result" | awk '{ print $3 }' >> "$medians"
done
mean=$(awk '{ s += $1; n++ } END { if (n) printf "%.2f", s / n }' "$medians")
verdict=$(awk -v m="$mean" -v b="$mean_budget" 'BEGIN { print (m > b ? "OVER" : "ok") }')
printf "%-35s %8s %s\n" "mean of $(wc -l < "$medians" | tr -d ' ') medians" "$mean" "$verdict"
[ "$verdict" = ok ] || over=1
echo "stills in $out"
exit $over
