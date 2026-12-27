#!/bin/sh
# Readies the Poly Haven assets for an import or export: leaves out (.gdignore) every model or texture folder that no
# script, scene or shader names, as the ones only the tools cut foliage cards from, and pins the textures' import to
# ASTC (4x4 colour, 8x8 single-channel maps) so a stale local .import can't ship another format.
#
#     world/tools/prepare-assets.sh
set -eu
WORLD="$(cd "$(dirname "$0")/.." && pwd)"
PH="$WORLD/assets/polyhaven"
[ -d "$PH" ] || exit 0

for dir in "$PH"/models/* "$PH"/textures/*; do
	[ -d "$dir" ] || continue
	id="$(basename "$dir")"
	if grep -rqF "$id" "$WORLD/scripts" "$WORLD/scenes" "$WORLD/shaders"; then
		rm -f "$dir/.gdignore"
	else
		[ -e "$dir/.gdignore" ] || : >"$dir/.gdignore"
	fi
done

# Godot reimports a texture whose .import changed; only touch the ones that differ.
find "$PH" -name '*.import' ! -name '*.gltf.import' -print | while read -r file; do
	grep -q '^importer="texture"' "$file" || continue
	if ! grep -q '^compress/high_quality_mode=0$' "$file" || ! grep -q '^compress/mode=2$' "$file" \
		|| ! grep -q '^compress/high_quality=true$' "$file"; then
		sed -i '' -e 's/^compress\/mode=.*/compress\/mode=2/' -e 's/^compress\/high_quality=.*/compress\/high_quality=true/' \
			-e 's/^compress\/high_quality_mode=.*/compress\/high_quality_mode=0/' "$file"
	fi
done
