#!/bin/sh
# Renders the app's Zephyr World recordings (written by WorldLinkTests) to app/Zephyr/build/snapshots/world-godot/.
# Godot needs a window to render, so each one opens briefly on screen. A second argument lays a time of day or weather
# over each (atmosphere-<name>.zwl, from WorldLinkTests), saved as <view>-<name>.png:
#     world/tools/render-recordings.sh village night
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
godot=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
dir="$here/../app/Zephyr/build/snapshots/world-godot"
"$godot" --headless --path "$here" --import >/dev/null 2>&1
for recording in "$dir"/${1:-*}.zwl.gz; do
  name=$(basename "$recording" .zwl.gz)
  case "$name" in atmosphere-*) continue ;; esac
  extra="" out="$dir/$name.png"
  if [ -n "$2" ]; then extra="--atmosphere=$dir/atmosphere-$2.zwl" out="$dir/$name-$2.png"; fi
  "$godot" --path "$here" --resolution 1600x900 res://scenes/world.tscn -- --replay="$recording" $extra --shot="$out" 2>&1 \
    | grep -E "ERROR|SCRIPT" || true
  echo "$out"
done
