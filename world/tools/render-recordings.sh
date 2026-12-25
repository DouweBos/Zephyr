#!/bin/sh
# Renders the app's Zephyr World recordings (written by WorldLinkTests) to app/Zephyr/build/snapshots/world-godot/.
# Godot needs a window to render, so each one opens briefly on screen.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
godot=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
dir="$here/../app/Zephyr/build/snapshots/world-godot"
"$godot" --headless --path "$here" --import >/dev/null 2>&1
for recording in "$dir"/${1:-*}.zwl; do
  name=$(basename "$recording" .zwl)
  "$godot" --path "$here" --resolution 1600x900 res://scenes/world.tscn -- --replay="$recording" --shot="$dir/$name.png" 2>&1 \
    | grep -E "ERROR|SCRIPT" || true
  echo "$dir/$name.png"
done
