# Photoscanned grass clumps and flowers round the rider, on the ground of the nearest tiles: off the road and its
# verge, out of the woods' shade, thinning on steep ground. Rebuilt when the rider has moved on.
extends Node3D

const TILE := 256.0
const CELLS := 64
const RADIUS := 70.0
const PER_SQUARE_METRE := 2.2
# Placements are bucketed into cells this wide, so the renderer can cull what's off screen.
const CHUNK := 16.0

## Level 0 ground by tile: the grid's positions, normals and uvs (the skirt vertices follow and are ignored).
var ground := {}
var centre := Vector3(INF, 0, INF)
var clumps: Array[Mesh] = []
var flowers: Array[Mesh] = []
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	for m in Look.meshes(Look.PH + "models/grass_medium_02/grass_medium_02_1k.gltf").slice(2):
		clumps.append(Look.foliage(m, Color(0.62, 0.78, 0.4), 0.06, 0.4))
	for m in Look.meshes(Look.PH + "models/celandine_01/celandine_01_1k.gltf"):
		flowers.append(Look.foliage(m, Color(1, 1, 1), 0.04, 0.25))


func add_ground(tile: Vector2i, arrays: Array) -> void:
	ground[tile] = arrays


## The ground's height, normal and packed uv under a point (island y = -z), or [] off the loaded tiles.
func sample(x: float, z: float) -> Array:
	var y := -z
	var tile := Vector2i(floori(x / TILE), floori(y / TILE))
	if not ground.has(tile):
		return []
	var arrays: Array = ground[tile]
	var fx := (x - tile.x * TILE) / (TILE / CELLS)
	var fy := (y - tile.y * TILE) / (TILE / CELLS)
	var i := mini(int(fx), CELLS - 1)
	var j := mini(int(fy), CELLS - 1)
	fx -= i
	fy -= j
	var n := CELLS + 1
	var a := j * n + i
	var b := a + 1
	var c := a + n + 1
	var d := a + n
	var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	# The same split as the app's triangles: a-b-c and a-c-d.
	var corner := b if fx >= fy else d
	var wa := 1.0 - maxf(fx, fy)
	var wc := minf(fx, fy)
	var wk := absf(fx - fy)
	var h := p[a].y * wa + p[c].y * wc + p[corner].y * wk
	var u := uv[a] * wa + uv[c] * wc + uv[corner] * wk
	return [h, normals[a], u]


func follow(at: Vector3) -> void:
	if Vector2(at.x - centre.x, at.z - centre.z).length() < 25.0:
		return
	centre = at
	for child in get_children():
		child.queue_free()
	rng.seed = hash(Vector2i(int(at.x / 25.0), int(at.z / 25.0)))
	var count := int(PI * RADIUS * RADIUS * PER_SQUARE_METRE)
	for set in [[clumps, count, 2.0, 3.2], [flowers, count / 14, 1.4, 2.0]]:
		var meshes: Array = set[0]
		for m in meshes:
			var chunks := {}
			for k in int(set[1]) / meshes.size():
				var r := RADIUS * sqrt(rng.randf())
				var a := rng.randf() * TAU
				var x := at.x + cos(a) * r
				var z := at.z + sin(a) * r
				var s := sample(x, z)
				if s.is_empty():
					continue
				var uv: Vector2 = s[2]
				var roadside := fmod(uv.x, 100.0)
				var normal: Vector3 = s[1]
				if roadside < 7.4 + rng.randf() * 1.2 or normal.y < 0.8 or s[0] < 3.0:
					continue
				var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(set[2], set[3]))
				var chunk := Vector2i(floori(x / CHUNK), floori(z / CHUNK))
				if not chunks.has(chunk):
					chunks[chunk] = []
				chunks[chunk].append(Transform3D(basis, Vector3(x, s[0] - 0.03, z)))
			for chunk in chunks:
				var placed: Array = chunks[chunk]
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = m
				mm.instance_count = placed.size()
				for k in placed.size():
					mm.set_instance_transform(k, placed[k])
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				add_child(mmi)
