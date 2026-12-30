# --check-scatter: how far the near ground cover's tufts stand off the terrain Zephyr sent, measured against the tile
# meshes' own triangles rather than the lattice ground cover samples, so a misread tile shows as tufts in the air.
extends RefCounted


## The largest gap in metres between a tuft's base and the terrain under it, over up to `limit` tufts off the road.
static func worst(cover: Node3D, limit := 120) -> float:
	var worst := 0.0
	var checked := 0
	for key in cover.chunks[0]:
		var node: Node3D = cover.chunks[0][key]
		for mmi in node.get_children():
			if not mmi is MultiMeshInstance3D or not mmi.multimesh.use_custom_data:
				continue
			var mm: MultiMesh = mmi.multimesh
			for i in range(0, mm.instance_count, maxi(1, mm.instance_count / 8)):
				var p: Vector3 = mmi.global_transform * mm.get_instance_transform(i).origin
				if cover.on_road(p.x, p.z, 1.0):
					continue
				var ground := terrain(cover, p.x, p.z)
				if is_nan(ground):
					continue
				worst = maxf(worst, absf(p.y - ground))
				checked += 1
				if checked >= limit:
					return worst
	return worst


## The level 0 terrain's height straight down through x, z, from its triangles; NAN off the loaded tiles.
static func terrain(cover: Node3D, x: float, z: float) -> float:
	var size: float = cover.LEVELS[0][0]
	var tile := Vector2i(floori(x / size), floori(-z / size))
	if not cover.ground[0].has(tile):
		return NAN
	var arrays: Array = cover.ground[0][tile]
	var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var best := NAN
	for t in range(0, index.size(), 3):
		var a := p[index[t]]
		if absf(a.x - x) > 10.0 or absf(a.z - z) > 10.0:
			continue
		var b := p[index[t + 1]]
		var c := p[index[t + 2]]
		var d := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
		if absf(d) < 1e-9:
			continue
		var u := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
		var v := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
		if u >= -1e-4 and v >= -1e-4 and u + v <= 1.0001:
			var y := u * a.y + v * b.y + (1.0 - u - v) * c.y
			best = y if is_nan(best) else maxf(best, y)
	return best
