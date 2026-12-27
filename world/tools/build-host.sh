#!/bin/sh
# Builds Zephyr World's native extension (world/native) into world/bin, universal, and registers it with the project
# so a renderer run from it (-ZephyrWorldProject) draws into Zephyr's window. Rebuilds only when the source changed.
#
#     world/tools/build-host.sh
set -eu
WORLD="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$WORLD/native/zephyr_world_host.m"
OUT="$WORLD/bin/libzephyr_world_host.dylib"
mkdir -p "$WORLD/bin" "$WORLD/.godot"
if [ ! -f "$OUT" ] || [ "$SRC" -nt "$OUT" ]; then
	xcrun clang -arch arm64 -arch x86_64 -mmacosx-version-min=11.0 -dynamiclib -fobjc-arc -O2 \
		-framework AppKit -framework QuartzCore -install_name @rpath/libzephyr_world_host.dylib -o "$OUT" "$SRC"
fi
LIST="$WORLD/.godot/extension_list.cfg"
grep -qx "res://zephyr_world_host.gdextension" "$LIST" 2>/dev/null || echo "res://zephyr_world_host.gdextension" >>"$LIST"
