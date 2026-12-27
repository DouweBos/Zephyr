#!/bin/sh
# Exports Zephyr World (this Godot project and its native extension) as a macOS app and copies it to <destination>,
# signed with <identity> ("-" for ad hoc; a real identity adds the hardened runtime and a timestamp, for notarizing).
# Exports are cached in world/build/export by a fingerprint of the project's files, so unchanged builds only copy.
# The Poly Haven assets go in a pack of their own (scripts/asset_pack.gd mounts it), cached by a fingerprint of just
# them, so a release that doesn't change them ships that file unchanged and Sparkle's delta update skips it.
#
#     world/tools/export.sh "<Zephyr.app>/Contents/Helpers/Zephyr World.app" [identity]
#
# Needs Godot (GODOT, default /Applications/Godot.app) with its export templates, and the Poly Haven assets
# (python3 -I world/tools/fetch_assets.py).
set -eu
WORLD="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$1"
IDENTITY="${2:--}"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"

[ -x "$GODOT" ] || { echo "error: Godot not found at $GODOT (brew install --cask godot)" >&2; exit 1; }
[ -d "$WORLD/assets/polyhaven" ] || { echo "error: Poly Haven assets missing: python3 -I world/tools/fetch_assets.py" >&2; exit 1; }
"$WORLD/tools/build-host.sh"
"$WORLD/tools/prepare-assets.sh"

VERSION="$("$GODOT" --version | head -1)"
FINGERPRINT="$(cd "$WORLD" && {
	echo "$VERSION"
	find . -type f ! -path './.godot/*' ! -path './build/*' ! -name '.DS_Store' -print0 | xargs -0 stat -f '%N %z %m' | sort
} | shasum | cut -c1-16)"
ASSETS_FINGERPRINT="$(cd "$WORLD" && {
	echo "$VERSION"
	sed -n '/^\[preset.1\]/,$p' export_presets.cfg
	find assets/polyhaven -type f ! -name '*.import' ! -name '.DS_Store' -print0 | xargs -0 stat -f '%N %z' | sort
	find assets/polyhaven -type f -name '*.import' -print0 | xargs -0 shasum | sort
} | shasum | cut -c1-16)"
CACHE="$WORLD/build/export/$FINGERPRINT/Zephyr World.app"
PACK="$WORLD/build/assets/$ASSETS_FINGERPRINT/Zephyr World Assets.pck"
STAMP="$DEST/Contents/Resources/zephyr-world.stamp"

if [ "$(cat "$STAMP" 2>/dev/null)" = "$FINGERPRINT $ASSETS_FINGERPRINT $IDENTITY" ]; then
	exit 0
fi

if [ ! -d "$CACHE" ] || [ ! -f "$PACK" ]; then
	mkdir -p "$WORLD/build"
	"$GODOT" --headless --path "$WORLD" --import >"$WORLD/build/export-import.log" 2>&1 || true
fi
if [ ! -d "$CACHE" ]; then
	echo "Exporting Zephyr World ($FINGERPRINT)"
	rm -rf "$WORLD/build/export"
	mkdir -p "$(dirname "$CACHE")"
	"$GODOT" --headless --path "$WORLD" --export-release "macOS" "$CACHE" >"$WORLD/build/export.log" 2>&1 || true
	[ -x "$CACHE/Contents/MacOS/Zephyr World" ] || { cat "$WORLD/build/export.log" >&2; echo "error: Zephyr World didn't export" >&2; rm -rf "$CACHE"; exit 1; }
fi
if [ ! -f "$PACK" ]; then
	echo "Exporting Zephyr World's assets ($ASSETS_FINGERPRINT)"
	rm -rf "$WORLD/build/assets"
	mkdir -p "$(dirname "$PACK")"
	"$GODOT" --headless --path "$WORLD" --export-pack "macOS Assets" "$PACK" >"$WORLD/build/export-assets.log" 2>&1 || true
	[ -s "$PACK" ] || { cat "$WORLD/build/export-assets.log" >&2; echo "error: Zephyr World's assets didn't export" >&2; exit 1; }
fi

rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
cp -cR "$CACHE" "$DEST" 2>/dev/null || cp -R "$CACHE" "$DEST"
cp -c "$PACK" "$DEST/Contents/Resources/" 2>/dev/null || cp "$PACK" "$DEST/Contents/Resources/"

# Inside out: the extension, then the app sealing it.
if [ "$IDENTITY" = "-" ]; then
	set -- --force --sign -
else
	set -- --force --options runtime --timestamp --sign "$IDENTITY"
fi
for library in "$DEST/Contents/Frameworks/"*.dylib; do
	codesign "$@" "$library"
done
echo "$FINGERPRINT $ASSETS_FINGERPRINT $IDENTITY" >"$STAMP.tmp"
# The stamp goes in before the app is sealed, so the signature covers it.
mv "$STAMP.tmp" "$STAMP"
codesign "$@" "$DEST"
