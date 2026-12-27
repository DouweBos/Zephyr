#!/bin/sh
# Installs the Godot that exports Zephyr World, and its macOS export template, from the official release, checking
# each download against the release's SHA-512 sums. Skips what's already there. Used by the Release workflow.
#
#     world/tools/install-godot.sh <dir>     # Godot lands in <dir>/Godot.app; the template where Godot looks for it
set -eu
DIR="$1"
RELEASE="https://github.com/godotengine/godot/releases/download/4.8-stable"
EDITOR_ZIP="Godot_v4.8-stable_macos.arm64.zip"
EDITOR_SHA="3df1db4f3b3ecfaf9d759166e3129881a3cf88e3c2ad9190cbd6d7831c42826aa13aa468e71d83c27368c6fabd0f5689b6902ce3ce350e60a04ac081ae8991b5"
TEMPLATES_TPZ="Godot_v4.8-stable_export_templates.tpz"
TEMPLATES_SHA="1a9f118018565249d83751c9278940b08c1c00bf5c02951a55741a122cefed497fe7178832ec3818b3887f7adab03b0e4f07b0526080325292d2a08679f7e307"
TEMPLATES="$HOME/Library/Application Support/Godot/export_templates/4.8.stable"

fetch() {
	curl -fsSL --retry 3 -o "$WORK/$1" "$RELEASE/$1"
	echo "$2  $WORK/$1" | shasum -a 512 -c - >/dev/null || { echo "error: $1 failed its checksum" >&2; exit 1; }
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$DIR"
if [ ! -x "$DIR/Godot.app/Contents/MacOS/Godot" ]; then
	fetch "$EDITOR_ZIP" "$EDITOR_SHA"
	ditto -x -k "$WORK/$EDITOR_ZIP" "$DIR"
fi
if [ ! -f "$TEMPLATES/macos.zip" ]; then
	fetch "$TEMPLATES_TPZ" "$TEMPLATES_SHA"
	mkdir -p "$TEMPLATES"
	unzip -q -j -o "$WORK/$TEMPLATES_TPZ" templates/macos.zip templates/version.txt -d "$TEMPLATES"
fi
"$DIR/Godot.app/Contents/MacOS/Godot" --version
