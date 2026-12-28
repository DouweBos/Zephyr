#!/bin/sh
# Renders a few of the app's models in Zephyr World's gallery from three-quarters and compares each with its reference
# in world/tests/gallery/, failing on drift; --update takes the new pictures as the references. Reads the models
# recording ModelGalleryTests writes (app/Zephyr/build/snapshots/models/models.zwl.gz); opens a small window briefly.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
godot=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
out="$here/../app/Zephyr/build/snapshots/models/gallery"
refs="$here/tests/gallery"
mkdir -p "$out"
"$godot" --headless --path "$here" --import >/dev/null 2>&1
status=0
for model in house-2 climbHouse-1 chapel-0 windmill-0 lighthouse-0; do
  png="$out/$model.png"
  if [ "$1" = "--update" ]; then
    "$godot" --path "$here" --resolution 512x320 res://scenes/gallery.tscn -- --model="$model" --angle=three-quarter --shot="$png" \
      2>&1 | grep -E "ERROR|SCRIPT" | grep -v leaked || true
    mkdir -p "$refs" && cp "$png" "$refs/"
    echo "updated $refs/$model.png"
  else
    result=$("$godot" --path "$here" --resolution 512x320 res://scenes/gallery.tscn -- --model="$model" --angle=three-quarter \
      --shot="$png" --compare="$refs" 2>&1 || true)
    echo "$result" | grep -E "ERROR|SCRIPT|DRIFT|NEW|same" | grep -v leaked || true
    case "$result" in *DRIFT*|*SCRIPT\ ERROR*) status=1 ;; esac
  fi
done
exit $status
