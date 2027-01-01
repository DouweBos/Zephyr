#!/bin/sh
# Times fixed views of the built world at 1080p in the ride engine against a 120 Hz budget. Each view is built from
# aeolia.json by ride-viewer and timed per light by its GPU timer: rounds of 20 frames each timed alone, the median of
# the rounds' medians. Two GPU numbers per view: "span ms", the real frame (the first pass's start to the last pass's
# end), and "sum ms", every pass's time added up, which counts passes overlapping on the GPU more than once. "cpu ms"
# is the CPU's time encoding and submitting a frame. The run fails when any view's span is over SPAN_MS (8.3, one
# 120 Hz refresh), their mean over MEAN_SPAN_MS (6.5), any sum over BUDGET_MS (14.5) or their mean over MEAN_MS (10),
# or any view's CPU over CPU_MS (4). Stills of each view land in $OUT (a temporary folder) to look at.
#
#   ride-engine/tools/perf-budget.sh ["alpe-dhuez:4.13 harbour-crit:1.5:50"] ["midday cloudy"]
#
# A view's third field packs that many others into one race bunch round you with fans along both verges (the crowded
# views: a summit finish and a town). RIDERS poses that many others round you in the rest (the app draws up to 45).
# market-to-the-alpe:9.63 looks into a plaza gate about 20 m off, its window drawn. tunnel-mouth:2.28 looks into the
# test tunnel's portal from about 17 m out (tests/tunnels/ridgeway.json added to a scratch copy of the design).
# The budgets, ROUNDS (5) and OUT override; run it with nothing else rendering, and compare changes back to back.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
repo="$here/.."
span_budget=${SPAN_MS:-8.3}
mean_span_budget=${MEAN_SPAN_MS:-6.5}
budget=${BUDGET_MS:-14.5}
mean_budget=${MEAN_MS:-10}
cpu_budget=${CPU_MS:-4}
rounds=${ROUNDS:-5}
riders=${RIDERS:-0}
views=${1:-"alpe-dhuez:4.13 harbour-crit:1.5 stelvio-prato:25.56 ventoux-bedoin:0.67 newland-ring:6.25 north-coast:23.5 beech-hills:6.6 ventoux-bedoin:8.5 pinewood-gravel:6 alpe-dhuez:4.13:50 harbour-crit:1.5:50 market-to-the-alpe:9.62 market-to-the-alpe:9.63 tunnel-mouth:2.28"}
lights=$(echo "${2:-midday cloudy}" | tr ' ' ',')
out=${OUT:-$(mktemp -d)}
mkdir -p "$out"
rows="$out/rows.txt"
: > "$rows"
cargo build --release -q -p viewer --manifest-path "$here/Cargo.toml" || exit 1
resources="$repo/Packages/ZephyrKit/Sources/ZephyrKit/Resources"
# The tunnel view's design: the shipped one with the test tunnel road, the climbs beside it as the viewer looks for them.
mkdir -p "$out/tunnel/Aeolia"
ln -sfn "$resources/Climbs" "$out/tunnel/Climbs"
python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); d["roads"].append(json.load(open(sys.argv[2]))); json.dump(d, open(sys.argv[3], "w"))' \
  "$resources/Aeolia/aeolia.json" "$here/tests/tunnels/ridgeway.json" "$out/tunnel/Aeolia/aeolia.json" || exit 1
over=0
printf "%-24s %-8s %8s %8s %8s %8s %8s %s\n" view light "span ms" "worst" "sum ms" "sum min" "cpu ms" ""
for view in $views; do
  route=${view%%:*}
  rest=${view#*:}
  km=${rest%%:*}
  bunch=""
  [ "$rest" != "$km" ] && bunch=${rest#*:}
  name="$route $km${bunch:+ +$bunch}"
  file="$route-$km${bunch:+-$bunch}"
  design="$resources/Aeolia/aeolia.json"
  if [ "$route" = tunnel-mouth ]; then
    route="stops:ridge-foot,north-bay"
    design="$out/tunnel/Aeolia/aeolia.json"
  fi
  if [ -n "$bunch" ]; then
    set -- --riders "$bunch" --bunch --crowd
  else
    set -- --riders "$riders"
  fi
  result=$("$here/target/release/ride-viewer" --design "$design" \
    --route "$route" --km "$km" --assets "$repo/world/assets" --size 1920x1080 "$@" --perf "$rounds" --light "$lights" \
    "$out/$file.png" 2>"$out/$file.log")
  if [ -z "$result" ]; then
    printf "%-24s %-8s %s\n" "$name" "" "failed: $(tail -1 "$out/$file.log")"
    over=1
    continue
  fi
  # PERF <light> <sum median> <fastest> <slowest> <span> <cpu> <worst span>
  echo "$result" | while read -r _ light median fastest _ span cpu worst; do
    verdict=$(awk -v s="$span" -v sb="$span_budget" -v m="$median" -v b="$budget" -v c="$cpu" -v cb="$cpu_budget" \
      'BEGIN { v = ""; if (s > sb) v = v " SPAN"; if (m > b) v = v " SUM"; if (c > cb) v = v " CPU"; print (v == "" ? "ok" : "OVER" v) }')
    printf "%-24s %-8s %8s %8s %8s %8s %8s %s\n" "$name" "$light" "$span" "$worst" "$median" "$fastest" "$cpu" "$verdict"
    echo "$span $median $cpu" >> "$rows"
  done
  echo "$result" | awk -v sb="$span_budget" -v b="$budget" -v cb="$cpu_budget" '$6 > sb || $3 > b || $7 > cb { bad = 1 } END { exit !bad }' && over=1
done
summary=$(awk -v sb="$mean_span_budget" -v b="$mean_budget" '{ s += $1; m += $2; c += $3; n++ }
  END { if (!n) exit; s /= n; m /= n; c /= n
    printf "%.2f %.2f %.2f %s", s, m, c, (s > sb || m > b) ? "OVER" : "ok" }' "$rows")
set -- $summary
printf "%-33s %8s %17s %17s %s\n" "mean of $(wc -l < "$rows" | tr -d ' ') views" "$1" "$2" "$3" "$4"
[ "$4" = ok ] || over=1
echo "stills in $out"
exit $over
