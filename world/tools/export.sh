#!/bin/sh
# Exports Zephyr World (this Godot project and its native extension) as a macOS app and copies it to <destination>,
# signed with <identity> ("-" for ad hoc; a real identity adds the hardened runtime and a timestamp, for notarizing).
# Exports are cached in world/build/export by a fingerprint of the project's files, so unchanged builds only copy.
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

VERSION="$("$GODOT" --version | head -1)"
FINGERPRINT="$(cd "$WORLD" && {
	echo "$VERSION"
	find . -type f ! -path './.godot/*' ! -path './build/*' ! -name '.DS_Store' -print0 | xargs -0 stat -f '%N %z %m' | sort
} | shasum | cut -c1-16)"
CACHE="$WORLD/build/export/$FINGERPRINT/Zephyr World.app"
STAMP="$DEST/Contents/Resources/zephyr-world.stamp"

if [ "$(cat "$STAMP" 2>/dev/null)" = "$FINGERPRINT $IDENTITY" ]; then
	exit 0
fi

if [ ! -d "$CACHE" ]; then
	echo "Exporting Zephyr World ($FINGERPRINT)"
	rm -rf "$WORLD/build/export"
	mkdir -p "$(dirname "$CACHE")"
	"$GODOT" --headless --path "$WORLD" --import >"$WORLD/build/export-import.log" 2>&1 || true
	"$GODOT" --headless --path "$WORLD" --export-release "macOS" "$CACHE" >"$WORLD/build/export.log" 2>&1 || true
	[ -x "$CACHE/Contents/MacOS/Zephyr World" ] || { cat "$WORLD/build/export.log" >&2; echo "error: Zephyr World didn't export" >&2; rm -rf "$CACHE"; exit 1; }
fi

rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
cp -cR "$CACHE" "$DEST" 2>/dev/null || cp -R "$CACHE" "$DEST"

# Inside out: the extension, then the app sealing it.
if [ "$IDENTITY" = "-" ]; then
	set -- --force --sign -
else
	set -- --force --options runtime --timestamp --sign "$IDENTITY"
fi
for library in "$DEST/Contents/Frameworks/"*.dylib; do
	codesign "$@" "$library"
done
echo "$FINGERPRINT $IDENTITY" >"$STAMP.tmp"
# The stamp goes in before the app is sealed, so the signature covers it.
mv "$STAMP.tmp" "$STAMP"
codesign "$@" "$DEST"
