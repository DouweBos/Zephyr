#!/bin/sh
# Builds the engine for the browser into web/pkg and lays out what the page fetches beside it: design/ (Aeolia's
# design, the climbs' files and climbs.json naming them, and level/ once baked) and assets/ (Zephyr World's world/assets). Then serve web/
# over http, e.g. `python3 -m http.server -d ride-engine/web 8000`, and open /?ride=polder-loop.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
repo=$(cd "$here/.." && pwd)
cd "$here"
cargo build --release -p ride_web --target wasm32-unknown-unknown
wasm-bindgen --target web --no-typescript --out-dir web/pkg target/wasm32-unknown-unknown/release/ride_web.wasm
resources="$repo/Packages/ZephyrKit/Sources/ZephyrKit/Resources"
rm -rf web/design
mkdir -p web/design/climbs
ln -s "$resources/Aeolia/aeolia.json" web/design/aeolia.json
names=""
for f in "$resources"/Climbs/*.json; do
  n=$(basename "$f")
  ln -s "$f" "web/design/climbs/$n"
  names="$names${names:+,}\"$n\""
done
echo "[$names]" > web/design/climbs.json
# The baked level, once `zephyr-island bake` has written it (not in git): the workers draw tiles from it.
[ -f "$repo/world/level/aeolia/level.json" ] && ln -s "$repo/world/level/aeolia" web/design/level
[ -e web/assets ] || ln -s "$repo/world/assets" web/assets
ls -la web/pkg
