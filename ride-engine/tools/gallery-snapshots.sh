#!/bin/sh
# Renders a few of the world's models alone through the ride engine (`zephyr-island assets snapshot`, from three
# quarters at midday) and compares each with its reference in ride-engine/tests/gallery/, failing on drift (a mean
# colour difference over $TOLERANCE of 255, 1.5 by default); --update takes the new pictures as the references.
#
#   ride-engine/tools/gallery-snapshots.sh [--update]
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
refs="$here/tests/gallery"
out=${OUT:-$(mktemp -d)}
mkdir -p "$out" "$refs"
cargo build --release -q -p island --manifest-path "$here/Cargo.toml"
cd "$here/.."
status=0
for model in house-2 climbHouse-1 chapel-0 windmill-0 lighthouse-0; do
  png="$out/$model.png"
  "$here/target/release/zephyr-island" assets snapshot id="$model" levels=near size=512x320 out="$png" >/dev/null
  if [ "${1:-}" = "--update" ]; then
    cp "$png" "$refs/"
    echo "updated $refs/$model.png"
  elif [ ! -f "$refs/$model.png" ]; then
    echo "$model: NEW, no reference (rerun with --update)"
    status=1
  else
    python3 - "$refs/$model.png" "$png" "${TOLERANCE:-1.5}" <<'PY' || status=1
import sys
from PIL import Image, ImageChops, ImageStat
ref, new = (Image.open(p).convert("RGB") for p in sys.argv[1:3])
diff = sum(ImageStat.Stat(ImageChops.difference(ref, new)).mean) / 3 if ref.size == new.size else 255
name = sys.argv[2].rsplit("/", 1)[-1]
print(f"{name}: {'DRIFT' if diff > float(sys.argv[3]) else 'same'} (mean difference {diff:.2f}/255)")
sys.exit(diff > float(sys.argv[3]))
PY
  fi
done
echo "stills in $out"
exit $status
