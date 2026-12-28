#!/bin/sh
# Replays Zephyr World's recordings at 1080p and prints each view's GPU frame time against the budget (60 fps with
# headroom: 14.5 ms), exiting 1 if any view is over. Record the views first (about 100 MB each), for example:
#     TEST_RUNNER_ZEPHYR_WORLD_RECORD=1 TEST_RUNNER_ZEPHYR_WORLD_VIEWS=hills,fort-street,ventoux-forest \
#       xcodebuild ... test '-only-testing:ZephyrTests/WorldLinkTests/chosenRecordings()' \
#       '-only-testing:ZephyrTests/WorldLinkTests/atmosphereRecordings()'
# then, from the repository root (views default to every recording, atmospheres to midday and cloudy; SKIP_IMPORT=1
# skips the import when nothing changed):
#     world/tools/perf-budget.sh "hills fort-street" "midday cloudy"
# Godot needs a window to render, so each view opens on screen for about half a minute. Other GPU work skews the
# numbers: run it with nothing else rendering (`pgrep -fl "Godot|xcodebuild"`), and compare changes back to back.
# ZEPHYR_WORLD_LOOK=stylized measures the stylized look's prototype instead.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
godot=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
dir=${ZEPHYR_WORLD_RECORDINGS:-"$here/../app/Zephyr/build/snapshots/world-godot"}
budget=${BUDGET_MS:-14.5}
views=${1:-$(cd "$dir" && ls *.zwl.gz | grep -v '^atmosphere-' | sed 's/\.zwl\.gz$//')}
atmospheres=${2:-"midday cloudy"}
[ -n "${SKIP_IMPORT:-}" ] || "$godot" --headless --path "$here" --import >/dev/null 2>&1
over=0
printf "%-24s %-10s %8s %8s\n" view weather "min ms" "med ms"
for view in $views; do
  for weather in $atmospheres; do
    film=$(mktemp -d)
    # 1200 frames: the first 240 (tiles streaming in, the sky's lighting settling) are left out.
    ZEPHYR_WORLD_FILM="$film" ZEPHYR_WORLD_FILM_STILLS=0 "$godot" --path "$here" --resolution 1920x1080 \
      res://scenes/world.tscn -- --replay="$dir/$view.zwl.gz" --atmosphere="$dir/atmosphere-$weather.zwl" \
      --shot="$film/shot.png" --frames=1200 >/dev/null 2>&1
    line=$(awk 'NR > 2 { print $7 }' "$film/fps.txt" 2>/dev/null | sort -n | awk -v b="$budget" '
      { t[NR] = $1 } END { if (NR == 0) exit 1; m = t[int((NR + 1) / 2)]; printf "%8.1f %8.1f %s", t[1], m, (m > b ? "OVER" : "ok") }')
    rm -rf "$film"
    [ -z "$line" ] && line="  failed"
    printf "%-24s %-10s %s\n" "$view" "$weather" "$line"
    case "$line" in *OVER*|*failed*) over=1 ;; esac
  done
done
exit $over
