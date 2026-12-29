#!/bin/sh
# Renders recordings in Zephyr World (Godot) and the ride engine, and lays each pair out Godot over Rust, with the
# mean colour difference, so a port can be checked against the look it replaces.
#
#   tools/compare.sh <out dir> <recording.zwl[.gz]>...      (GODOT=<binary> for another Godot, RUST_ARGS for the viewer)
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
world="$here/../world"
godot=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
out=$1; shift
mkdir -p "$out"
cargo build --release -q -p viewer --manifest-path "$here/Cargo.toml"
"$godot" --headless --path "$world" --import >/dev/null 2>&1 || true
for recording in "$@"; do
  name=$(basename "$recording" | sed 's/\.zwl.*//')
  "$godot" --path "$world" --resolution 1600x900 res://scenes/world.tscn -- --replay="$recording" \
    --shot="$out/$name-godot.png" >/dev/null 2>&1
  "$here/target/release/ride-viewer" "$recording" "$out/$name-rust.png" --size 1600x900 $RUST_ARGS 2>/dev/null
  python3 - "$out/$name-godot.png" "$out/$name-rust.png" "$out/$name.png" <<'PY'
import sys
from PIL import Image, ImageChops, ImageStat
a, b = (Image.open(p).convert("RGB").resize((1600, 900)) for p in sys.argv[1:3])
sheet = Image.new("RGB", (1600, 1800))
sheet.paste(a, (0, 0)); sheet.paste(b, (0, 900))
sheet.save(sys.argv[3])
diff = sum(ImageStat.Stat(ImageChops.difference(a, b)).mean) / 3
print(f"{sys.argv[3]}: mean difference {diff:.1f}/255")
PY
done
