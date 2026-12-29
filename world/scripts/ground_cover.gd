# Ground cover round the rider, streamed in 16 m chunks seeded by their coordinates (the same every ride): grass tufts
# of opaque blades (Blades) out to CARD_RADIUS, thinning with distance into the ground's paint, and shrubs and
# stones out to BIG_RADIUS, and woods and lone trees on the open slopes out to FAR_RADIUS. Placed on the app's level 0
# and 1 ground, off the road, the beach and steep rock; sparse short tufts and stones on alpine tundra.
extends Node3D

const CHUNK := 16.0
const CARD_RADIUS := 72.0
## Past this the tufts' thinning keeps a third at most: chunks beyond draw only that third.
const CARD_NEAR := 36.0
## Chunks whose middle is further than this draw the tufts' lite meshes (half the blades, as single triangles).
const CARD_LITE := 28.0
const BIG_RADIUS := 260.0
const FAR_RADIUS := 720.0
const FAR_CHUNK := 64.0
const FARM_RADIUS := 420.0
const TREE_SHADOW_RADIUS := 150.0
const BIG_SHADOW_RADIUS := 80.0
const BIG_FADE := 160.0
const BUILDS_PER_FRAME := 6
## Hedgerows and scrub frame the road in runs, in a band this far from its centre line (just past the kept verge),
## drawn out to HEDGE_RADIUS; field-edge tree lines stand behind them out to TREE_LINE_RADIUS.
const HEDGE_BAND := Vector2(8.0, 10.8)
const HEDGE_RADIUS := 200.0
const TREE_LINE_BAND := Vector2(10.5, 13.5)
const TREE_LINE_RADIUS := 360.0
## Level 0 and level 1 tiles: their size and the cells Zephyr sends; each tile's own count is read from its mesh.
const LEVELS := [[256.0, 128], [256.0, 16]]
enum Row { MEADOW, TALL, FLOWERS, VERGE, REED }

var ground := [{}, {}]
## Each loaded tile's cells, by level.
var ground_cells := [{}, {}]
## Where the road mesh lies, in 16 m chunks of 0.5 m cells: 1 its tarmac (with kerbs, paths and shoulders), 2 the
## grass verge it carries. The ground's road distance is sampled every 4 m, too coarse for a lane, so plants are kept
## off what the road actually covers; grass grows over its verge, up to and over the tarmac's edge.
const ROAD_CELL := 0.5
const ROAD_CHUNK := 32
var road_cells := {}
## The road mesh's height over each cell, by the same chunks: its verge can stand above the ground beneath it.
var road_heights := {}
## Metres from each cell's centre to the edge of the road's hard surface, negative on it, by the same chunks: the
## cells are coarser than a tuft, so tufts root by this, interpolated, right up to the tarmac.
var road_edges := {}
var centre := Vector3(INF, 0, INF)
enum Layer { CARDS, BIG, FAR, FARM }
const RADII := [CARD_RADIUS, BIG_RADIUS, FAR_RADIUS, FARM_RADIUS]
const BIG_CHUNK := 32.0
const SIZES := [CHUNK, BIG_CHUNK, FAR_CHUNK, FAR_CHUNK]
## Built chunks by layer, and what's queued as [layer, key], nearest first.
var chunks := [{}, {}, {}, {}]
var farm := Farm.new()
## The world's broadleaf, conifer and shrub models, for the far layer.
var trees: Array = []
## Each tree model's impostor, drawn in its place far off.
var far_models := {}
var queue: Array = []
## Chunks built before all their level 0 ground came in, as (layer, key): built again once it does.
var coarse := {}
var blade_material := ShaderMaterial.new()
var shrubs: Array[Mesh] = []
var hedges: Array[Mesh] = []
var stones: Array[Mesh] = []
var patches := FastNoiseLite.new()
var detail := FastNoiseLite.new()
var woods := FastNoiseLite.new()
## Where the roadside runs of hedge and tree line are, tens of metres long with gaps between.
var runs := FastNoiseLite.new()
var polder: PolderEdges


func _ready() -> void:
	blade_material.shader = load("res://shaders/grass_blades.gdshader")
	shrubs = Clumps.shrubs(4, Color(0.75, 0.85, 0.6))
	# Hawthorn, a darker hazel and holly mix, and a yellower field maple: two shapes of each.
	hedges = Clumps.hedges(6, [Color(0.8, 0.9, 0.62), Color(0.68, 0.82, 0.56), Color(0.88, 0.9, 0.56)] as Array[Color])
	polder = PolderEdges.new()
	stones = Look.meshes(Look.PH + "models/rock_moss_set_02/rock_moss_set_02_1k.gltf")
	patches.seed = 31
	patches.frequency = 0.035
	patches.fractal_octaves = 3
	detail.seed = 47
	detail.frequency = 0.18
	woods.seed = 83
	woods.frequency = 0.004
	woods.fractal_octaves = 3
	runs.seed = 59
	runs.frequency = 0.014
	runs.fractal_octaves = 2


func add_ground(level: int, tile: Vector2i, arrays: Array) -> void:
	if level >= LEVELS.size():
		return
	var cells := tile_cells(arrays[Mesh.ARRAY_VERTEX].size())
	if cells == 0:
		push_error("level %d tile %s: %d vertices aren't a square lattice with skirts; its ground cover is skipped" % [level, tile, arrays[Mesh.ARRAY_VERTEX].size()])
		return
	if cells != LEVELS[level][1]:
		push_warning("level %d tile %s has %d cells, not %d: Zephyr and Zephyr World are different builds" % [level, tile, cells, LEVELS[level][1]])
	ground[level][tile] = arrays
	ground_cells[level][tile] = cells


## A tile's cells from its vertex count: an (n x n) lattice of n = cells + 1 plus a skirt of n down each edge, so
## (n + 2)^2 - 4; 0 if the count fits no lattice. Read, not assumed, so a tile from another build of Zephyr is still
## sampled where its vertices are; assuming it once read rows of a finer tile at the wrong places and floated grass.
static func tile_cells(vertices: int) -> int:
	var n := roundi(sqrt(vertices + 4.0)) - 2
	return n - 1 if n > 1 and (n + 2) * (n + 2) - 4 == vertices else 0


## A tile has gone: its ground, and a level 0 tile's road cells, heights and edges, go with it, so a long ride doesn't keep every one.
func remove_ground(level: int, tile: Vector2i) -> void:
	if level >= LEVELS.size():
		return
	ground[level].erase(tile)
	ground_cells[level].erase(tile)
	if level == 0:
		var per := int(LEVELS[0][0] / (ROAD_CELL * ROAD_CHUNK))
		for i in range(tile.x * per, (tile.x + 1) * per):
			for j in range(-(tile.y + 1) * per, -tile.y * per):
				var key := Vector2i(i, j)
				road_cells.erase(key)
				road_heights.erase(key)
				road_edges.erase(key)


## Marks the cells a level 0 tile's road triangles cover, tarmac or verge by the road shader's packed UV.x.
func add_road(arrays: Array) -> void:
	var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var count := idx.size() if not idx.is_empty() else p.size()
	for t in range(0, count, 3):
		var ia := idx[t] if not idx.is_empty() else t
		var ib := idx[t + 1] if not idx.is_empty() else t + 1
		var ic := idx[t + 2] if not idx.is_empty() else t + 2
		var a := p[ia]
		var b := p[ib]
		var c := p[ic]
		var a2 := Vector2(a.x, a.z)
		var b2 := Vector2(b.x, b.z)
		var c2 := Vector2(c.x, c.z)
		var area := (b2 - a2).cross(c2 - a2)
		if absf(area) < 1e-6:
			continue
		for i in range(floori(minf(a.x, minf(b.x, c.x)) / ROAD_CELL), floori(maxf(a.x, maxf(b.x, c.x)) / ROAD_CELL) + 1):
			for j in range(floori(minf(a.z, minf(b.z, c.z)) / ROAD_CELL), floori(maxf(a.z, maxf(b.z, c.z)) / ROAD_CELL) + 1):
				var q := Vector2((i + 0.5) * ROAD_CELL, (j + 0.5) * ROAD_CELL)
				var u := (b2 - q).cross(c2 - q) / area
				var v := (c2 - q).cross(a2 - q) / area
				# Cells the triangle reaches into by a little count too, so the mask has no gaps between triangles.
				if u < -0.1 or v < -0.1 or 1.0 - u - v < -0.1:
					continue
				var mark := 1
				if not uvs.is_empty():
					mark = 1 if _tarmac(uvs[ia].x, uvs[ia].x * u + uvs[ib].x * v + uvs[ic].x * (1.0 - u - v)) else 2
				var key := Vector2i(floori(float(i) / ROAD_CHUNK), floori(float(j) / ROAD_CHUNK))
				if not road_cells.has(key):
					road_cells[key] = PackedByteArray()
					road_cells[key].resize(ROAD_CHUNK * ROAD_CHUNK)
				if not road_heights.has(key):
					road_heights[key] = PackedFloat32Array()
					road_heights[key].resize(ROAD_CHUNK * ROAD_CHUNK)
				var at := posmod(j, ROAD_CHUNK) * ROAD_CHUNK + posmod(i, ROAD_CHUNK)
				if road_cells[key][at] != 1:
					road_cells[key][at] = mark
				road_heights[key][at] = a.y * u + b.y * v + c.y * (1.0 - u - v)
				if not road_edges.has(key):
					road_edges[key] = PackedFloat32Array()
					road_edges[key].resize(ROAD_CHUNK * ROAD_CHUNK)
					road_edges[key].fill(1.0)
				if not uvs.is_empty():
					var edge := _edge(uvs[ia].x, uvs[ia].x * u + uvs[ib].x * v + uvs[ic].x * (1.0 - u - v))
					road_edges[key][at] = minf(road_edges[key][at], edge) if road_cells[key][at] != 0 else edge


## Whether a road point is hard surface (road.gdshader's packing: metres across plus 20 per surface and 160
## per class): tarmac, a pass's gravel shoulder, kerbs and paths, a gravel track or the boardwalk.
static func _tarmac(packing: float, u: float) -> bool:
	return _edge(packing, u) < 0.0


## Metres from a road point to its hard surface's edge, negative on it (-1 for a road that's hard all across).
static func _edge(packing: float, u: float) -> float:
	var surface := floorf((packing + 10.0) / 20.0)
	var x := u - 20.0 * surface
	var across := absf(x)
	var cls := int(floorf((surface + 0.5) / 8.0))
	var kind := int(fposmod(surface, 8.0) + 0.5)
	var hw: float = [4.6, 3.0, 2.1, 2.9, 3.3, 2.9, 3.0][clampi(cls, 0, 6)]
	if cls == 0 or kind == 5 or ((cls == 1 or cls == 6) and (kind == 2 or kind == 4)):
		return -1.0
	if kind == 3:
		return across - 2.4
	var edge := across - hw - (1.1 if cls == 3 or cls == 4 else 0.04)
	# A polder road's fietspad, 5.5 to 8 m to its right (RoadClass.polderPathM), is hard too.
	if cls == 6 and x > 0.0:
		edge = minf(edge, maxf(5.5 - x, x - 8.0))
	return edge


## Metres from x, z to the road's hard surface edge (negative on it), interpolated between cells; 1 off the road.
func edge_distance(x: float, z: float) -> float:
	var fx := x / ROAD_CELL - 0.5
	var fz := z / ROAD_CELL - 0.5
	var i := floori(fx)
	var j := floori(fz)
	var d := [[0.0, 0.0], [0.0, 0.0]]
	for dj in 2:
		for di in 2:
			var key := Vector2i(floori(float(i + di) / ROAD_CHUNK), floori(float(j + dj) / ROAD_CHUNK))
			var at := posmod(j + dj, ROAD_CHUNK) * ROAD_CHUNK + posmod(i + di, ROAD_CHUNK)
			d[dj][di] = road_edges[key][at] if road_edges.has(key) and road_cells[key][at] != 0 else 1.0
	var tx := fx - i
	var tz := fz - j
	return lerpf(lerpf(d[0][0], d[0][1], tx), lerpf(d[1][0], d[1][1], tx), tz)


## Marks the cells a paved slab covers (a quay's wall and apron), `lo` to `hi` in its own x and z, as road.
func add_slab(at: Transform3D, lo: Vector2, hi: Vector2) -> void:
	var inverse := at.affine_inverse()
	var corners := [Vector3(lo.x, 0, lo.y), Vector3(hi.x, 0, lo.y), Vector3(lo.x, 0, hi.y), Vector3(hi.x, 0, hi.y)].map(
		func(c: Vector3) -> Vector3: return at * c)
	var x0: float = corners.reduce(func(m: float, c: Vector3) -> float: return minf(m, c.x), INF)
	var x1: float = corners.reduce(func(m: float, c: Vector3) -> float: return maxf(m, c.x), -INF)
	var z0: float = corners.reduce(func(m: float, c: Vector3) -> float: return minf(m, c.z), INF)
	var z1: float = corners.reduce(func(m: float, c: Vector3) -> float: return maxf(m, c.z), -INF)
	for i in range(floori(x0 / ROAD_CELL), floori(x1 / ROAD_CELL) + 1):
		for j in range(floori(z0 / ROAD_CELL), floori(z1 / ROAD_CELL) + 1):
			var local := inverse * Vector3((i + 0.5) * ROAD_CELL, at.origin.y, (j + 0.5) * ROAD_CELL)
			if local.x < lo.x or local.x > hi.x or local.z < lo.y or local.z > hi.y:
				continue
			var key := Vector2i(floori(float(i) / ROAD_CHUNK), floori(float(j) / ROAD_CHUNK))
			if not road_cells.has(key):
				road_cells[key] = PackedByteArray()
				road_cells[key].resize(ROAD_CHUNK * ROAD_CHUNK)
			road_cells[key][posmod(j, ROAD_CHUNK) * ROAD_CHUNK + posmod(i, ROAD_CHUNK)] = 1


## A level 0 tile has come in with its fine ground and road: chunks built over it from the coarse ground before it
## (which can put a shrub in a lane) are built again.
func refresh(tile: Vector2i) -> void:
	var size: float = LEVELS[0][0]
	# Island y runs north as z runs south: the tile spans z from -(y + 1) * size to -y * size.
	var area := Rect2(tile.x * size, -(tile.y + 1) * size, size, size)
	var requeued := false
	for id: Vector3i in coarse.keys():
		var chunk: float = SIZES[id.x]
		var key := Vector2i(id.y, id.z)
		if not area.intersects(Rect2(key.x * chunk, key.y * chunk, chunk, chunk)):
			continue
		coarse.erase(id)
		if chunks[id.x].has(key):
			chunks[id.x][key].queue_free()
			chunks[id.x].erase(key)
			queue.append([id.x, key])
			requeued = true
	if requeued:
		queue.sort_custom(func(a: Array, b: Array) -> bool:
			return _distance(a[1], SIZES[a[0]]) < _distance(b[1], SIZES[b[0]]))


## Whether every level 0 tile under a chunk is in, so its road is known.
func _fine(origin: Vector2, size: float) -> bool:
	var tile: float = LEVELS[0][0]
	var e := size - 0.01
	for corner in [origin, origin + Vector2(e, 0), origin + Vector2(0, e), origin + Vector2(e, e)]:
		if not ground[0].has(Vector2i(floori(corner.x / tile), floori(-corner.y / tile))):
			return false
	return true


## Whether the road covers any point within `reach` metres of x, z (its centre and eight round it).
func on_road(x: float, z: float, reach := 0.0, tarmac_only := false) -> bool:
	for d in [Vector2.ZERO, Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1),
			Vector2(0.7, 0.7), Vector2(-0.7, 0.7), Vector2(0.7, -0.7), Vector2(-0.7, -0.7)]:
		var i := floori((x + d.x * reach) / ROAD_CELL)
		var j := floori((z + d.y * reach) / ROAD_CELL)
		var cells: PackedByteArray = road_cells.get(Vector2i(floori(float(i) / ROAD_CHUNK), floori(float(j) / ROAD_CHUNK)), PackedByteArray())
		var cell := 0 if cells.is_empty() else cells[posmod(j, ROAD_CHUNK) * ROAD_CHUNK + posmod(i, ROAD_CHUNK)]
		if cell == 1 or (cell == 2 and not tarmac_only):
			return true
		if reach == 0.0:
			return false
	return false


## The road mesh's height at x, z, or `ground` where it has none.
func road_height(x: float, z: float, ground: float) -> float:
	var i := floori(x / ROAD_CELL)
	var j := floori(z / ROAD_CELL)
	var key := Vector2i(floori(float(i) / ROAD_CHUNK), floori(float(j) / ROAD_CHUNK))
	var at := posmod(j, ROAD_CHUNK) * ROAD_CHUNK + posmod(i, ROAD_CHUNK)
	if not road_heights.has(key) or road_cells[key][at] == 0:
		return ground
	return maxf(ground, road_heights[key][at])


## Whether the road's hard surface (not its verge) covers any point within `reach` metres of x, z.
func on_tarmac(x: float, z: float, reach := 0.0) -> bool:
	return on_road(x, z, reach, true)


## Height, normal and packed uv under a point (island y = -z), from the finest tile loaded there; [] off them.
func sample(x: float, z: float) -> Array:
	for level in LEVELS.size():
		var size: float = LEVELS[level][0]
		var cells: int = LEVELS[level][1]
		var tile := Vector2i(floori(x / size), floori(-z / size))
		if not ground[level].has(tile):
			continue
		var arrays: Array = ground[level][tile]
		cells = ground_cells[level][tile]
		var fx := (x - tile.x * size) / (size / cells)
		var fy := (-z - tile.y * size) / (size / cells)
		var i := mini(int(fx), cells - 1)
		var j := mini(int(fy), cells - 1)
		fx -= i
		fy -= j
		var n := cells + 1
		var a := j * n + i
		var c := a + n + 1
		# The app's triangles: a-b-c and a-c-d.
		var corner := a + 1 if fx >= fy else a + n
		var wa := 1.0 - maxf(fx, fy)
		var wc := minf(fx, fy)
		var wk := absf(fx - fy)
		var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		return [p[a].y * wa + p[c].y * wc + p[corner].y * wk, normals[a], uv[a] * wa + uv[c] * wc + uv[corner] * wk]
	return []


func follow(at: Vector3) -> void:
	if Vector2(at.x - centre.x, at.z - centre.z).length() < CHUNK:
		return
	centre = at
	queue = []
	for layer in Layer.values():
		if layer == Layer.FAR and trees.is_empty():
			continue
		var size: float = SIZES[layer]
		var here := Vector2i(floori(at.x / size), floori(at.z / size))
		var radius: float = RADII[layer]
		var reach := int(ceil(radius / size))
		var wanted := {}
		for dz in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var key := here + Vector2i(dx, dz)
				if _distance(key, size) <= radius + size:
					wanted[key] = true
		for key in chunks[layer].keys():
			if not wanted.has(key):
				chunks[layer][key].queue_free()
				chunks[layer].erase(key)
				coarse.erase(Vector3i(layer, key.x, key.y))
		for key in wanted:
			if not chunks[layer].has(key):
				queue.append([layer, key])
	queue.sort_custom(func(a: Array, b: Array) -> bool:
		return _distance(a[1], SIZES[a[0]]) < _distance(b[1], SIZES[b[0]]))


## Builds everything queued, for a still frame.
func finish() -> void:
	while not queue.is_empty():
		var next: Array = queue.pop_front()
		_build(next[0], next[1])


func _process(_delta: float) -> void:
	for k in mini(BUILDS_PER_FRAME, queue.size()):
		var next: Array = queue.pop_front()
		_build(next[0], next[1])


func _distance(key: Vector2i, size := CHUNK) -> float:
	return Vector2((key.x + 0.5) * size - centre.x, (key.y + 0.5) * size - centre.z).length()


func _build(layer: int, key: Vector2i) -> void:
	if chunks[layer].has(key):
		return
	var node := Node3D.new()
	chunks[layer][key] = node
	add_child(node)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([layer, key])
	var size: float = SIZES[layer]
	var origin := Vector2(key.x * size, key.y * size)
	if not _fine(origin, size):
		coarse[Vector3i(layer, key.x, key.y)] = true
	match layer:
		Layer.CARDS:
			_cards(node, origin, rng)
		Layer.BIG:
			_big(node, origin, rng, _distance(key, size))
		Layer.FAR:
			_far(node, origin, rng, _distance(key, size))
		Layer.FARM:
			farm.build(node, origin, FAR_CHUNK, self, _distance(key, size) < TREE_SHADOW_RADIUS)


func _cards(node: Node3D, origin: Vector2, rng: RandomNumberGenerator) -> void:
	var cards: Array = []
	# Grass grows on the road's own verge once the chunk's road is known.
	var edge := _fine(origin, CHUNK)
	for i in int(CHUNK * CHUNK * 2.6):
		var x := origin.x + rng.randf() * CHUNK
		var z := origin.y + rng.randf() * CHUNK
		var raw := sample(x, z)
		# Down a polder road's ditch: reeds (or open water) in place of the verge.
		var reed: Variant = polder.reed(self, x, z, raw, rng) if edge else null
		if reed != null:
			if not (reed as Array).is_empty():
				cards.append(reed)
			continue
		var s := _ground(x, z, rng, edge, raw)
		if s.is_empty():
			continue
		var roadside: float = s[3]
		# A bank's face turns to the camera, so its tufts crowd more to the pixel than on flat ground: fewer there.
		var tilt: float = (s[1] as Vector3).y
		if tilt < 0.95 and rng.randf() > remap(tilt, 0.66, 0.95, 0.5, 1.0):
			continue
		var patch := patches.get_noise_2d(x, z)
		var row := Row.MEADOW
		var size := rng.randf_range(0.9, 1.5)
		# The road's own mown verge: one grass mass whatever the land beyond, short tufts in runs at the
		# tarmac's edge leaning over it.
		var strip := edge and on_road(x, z)
		var lip := strip and edge_distance(x, z) < 0.9
		# Verges by lanes and tracks come right up to the eye: a little thinner there keeps the vertex work down.
		if roadside < 10.5 and rng.randf() < (0.05 if strip else 0.25):
			continue
		if lip and detail.get_noise_2d(x * 0.5, z * 0.5) < -0.4:
			continue
		if lip:
			row = Row.FLOWERS if patch < -0.25 else Row.MEADOW
			size = rng.randf_range(0.75, 1.2)
		elif strip:
			row = Row.FLOWERS if patch < -0.3 else (Row.VERGE if detail.get_noise_2d(x, z) > 0.1 else Row.MEADOW)
			size = rng.randf_range(0.9, 1.4)
		elif roadside < 10.5 and detail.get_noise_2d(x, z) > -0.2:
			row = Row.VERGE if rng.randf() < 0.55 else Row.TALL
			size = rng.randf_range(1.1, 1.8)
		elif patch > 0.28:
			row = Row.TALL
			size = rng.randf_range(1.3, 2.1)
		elif patch < -0.32:
			row = Row.FLOWERS
		var dryness := clampf(0.5 + patch + rng.randf_range(-0.3, 0.3), 0.0, 1.0)
		if strip:
			dryness = clampf(0.25 + 0.5 * patch + rng.randf_range(-0.15, 0.15), 0.0, 0.6)
		# Sand, peat, heather and tilled soil show through: their grass is sparse, tall and straw-coloured.
		var region := Look.region_at(x, z)
		var bare := maxf(maxf(region.r, region.b), region.a) * (0.2 if strip else 0.75)
		if rng.randf() < bare:
			continue
		if maxf(region.r, region.g) > 0.4 and not strip:
			row = Row.TALL
			dryness = clampf(dryness + 0.35, 0.0, 1.0)
		# The open lakeshore is grazed short, so the water shows over it from the road.
		var shore := Look.lakeshore_at(x, z)
		if shore > 0.3:
			row = Row.FLOWERS if row == Row.FLOWERS else Row.MEADOW
			size *= lerpf(1.0, 0.6, shore)
			dryness *= 1.0 - shore
		var lush := shore
		if s[4] > 0.5 and not strip:
			var crop := _parcel(x, z)
			if crop.is_empty():
				continue
			row = crop[0]
			size = rng.randf_range(crop[1], crop[2])
			dryness = crop[3]
			lush = crop[4] if crop.size() > 4 else 0.0
		size *= 1.1
		# Alpine tundra: a few short, browned tufts.
		if _tundra(s[2]):
			if rng.randf() < 0.75:
				continue
			row = Row.MEADOW
			size = rng.randf_range(0.45, 0.75)
			dryness = rng.randf_range(0.6, 0.9)
		# A card spreads half its size each way: until the chunk's road is known its blades stop well short of the
		# tarmac; then they root just off it.
		if (not edge and (roadside - 0.5 * size < 7.3 or on_road(x, z, 0.3 * size))) or (edge and edge_distance(x, z) < 0.02):
			continue
		# Pastures grow a closer sward: a second tuft beside each.
		var root: float = road_height(x, z, s[0]) if strip else s[0]
		var is_crop: bool = s[4] > 0.5 and not strip and parcel_pick(floori(x / 70.0), floori(z / 210.0)) < 0.35
		var tone := _tone(x, z, s, strip, row, dryness, lush, is_crop)
		var flowers := _region_index(x, z, s)
		for k in 2 if lush > 0.0 else 1:
			var at := Vector3(x, root - 0.04, z) + Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4)) * k
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * rng.randf_range(0.8, 1.2), size))
			cards.append([Transform3D(basis, at), tone, Color(flowers, dryness, rng.randf(), 1.0 if is_crop else 0.0), row])
	if not cards.is_empty():
		_card_instances(node, cards)


## terrain.gdshader's palette (sRGB), for the ground colour under a tuft.
const MEADOW := Color(0.45, 0.585, 0.19)
const MEADOW_DRY := Color(0.66, 0.68, 0.3)
const SWARD := Color(0.33, 0.5, 0.15)
const WHEAT := Color(0.83, 0.7, 0.33)
const POTATO := Color(0.3, 0.48, 0.15)
const HAY := Color(0.6, 0.68, 0.27)
const WOODS := Color(0.2, 0.32, 0.12)
const MARRAM := Color(0.62, 0.68, 0.43)
const REED := Color(0.56, 0.6, 0.28)
const MOOR := Color(0.5, 0.5, 0.3)
const ALPINE := Color(0.54, 0.65, 0.29)
const VERGE := Color(0.36, 0.48, 0.16)


## The ground's colour under a tuft (linear), as the terrain paints it before its turf: the kept verge near the road
## giving way to the land cover, polder crops, the regions' grasses and the alpine turf.
func _tone(x: float, z: float, s: Array, strip: bool, row: int, dryness: float, lush: float, crop: bool) -> Color:
	var c := MEADOW.lerp(MEADOW_DRY, clampf(dryness - 0.35, 0.0, 1.0) * 0.6)
	var uv: Vector2 = s[2]
	if s[4] > 0.5 and not strip:
		var pick := parcel_pick(floori(x / 70.0), floori(z / 210.0))
		c = WHEAT if pick < 0.15 else (POTATO if pick < 0.27 else (SWARD if pick < 0.75 else HAY))
		if not crop and absf(fposmod(x / 70.0, 1.0) - 0.5) * 70.0 > 32.0:
			c = MEADOW * 0.85
	elif lush > 0.0:
		c = SWARD
	var region := Look.region_at(x, z)
	c = c.lerp(MARRAM, clampf((region.r - 0.25) / 0.4, 0.0, 1.0))
	c = c.lerp(REED, clampf((region.g - 0.25) / 0.4, 0.0, 1.0))
	c = c.lerp(MOOR, clampf((region.b - 0.25) / 0.4, 0.0, 1.0))
	if s[4] < 0.0:
		c = c.lerp(ALPINE, fposmod(-float(s[4]) - 1.0, 1.0))
	c = c.lerp(WOODS, floorf(uv.x / 100.0) / 9.0 * 0.6)
	var roadside: float = s[3]
	var kept := 1.0 if strip else 1.0 - smoothstep(0.0, 1.0, maxf(roadside - 8.0, 0.0) / 13.0)
	if not crop:
		c = c.lerp(VERGE, kept)
	c = c.srgb_to_linear()
	return c if crop else _drift(Vector2(x, z), c)


## stylized_paint's turf drifts (dry and lush shifts at 8.5 and 29 m, value at 15 m) at a tuft's root, worked out once
## per tuft rather than per blade vertex.
static func _drift(p: Vector2, c: Color) -> Color:
	var d := _value_noise(p / 8.5) * 0.55 + _value_noise(p / 29.0 + Vector2(3, 3)) * 0.45
	var dry := 0.5 * smoothstep(0.5, 0.8, d)
	var lush := 0.5 * smoothstep(0.5, 0.2, d)
	var v := 1.0 + 0.22 * (_value_noise(p / 15.0 + Vector2(4, 4)) - 0.5) \
		+ 0.12 * (_value_noise(p / 15.0 * Vector2(1, 3) + Vector2(9, 9)) - 0.5)
	return Color(c.r * lerpf(1.0, 1.16, dry) * lerpf(1.0, 0.86, lush) * v, c.g * lerpf(1.0, 1.05, dry) * lerpf(1.0, 0.95, lush) * v,
		c.b * lerpf(1.0, 0.8, dry) * lerpf(1.0, 0.88, lush) * v)


## The shaders' value noise (smoothed lattice of hashed values), 0 to 1.
static func _value_noise(p: Vector2) -> float:
	var i := p.floor()
	var f := p - i
	var u := f * f * (Vector2(3, 3) - 2.0 * f)
	var a := _hash(i)
	var b := _hash(i + Vector2(1, 0))
	var c := _hash(i + Vector2(0, 1))
	var d := _hash(i + Vector2(1, 1))
	return lerpf(lerpf(a, b, u.x), lerpf(c, d, u.x), u.y)


static func _hash(p: Vector2) -> float:
	var h := sin(p.dot(Vector2(127.1, 311.7))) * 43758.5453
	return h - floorf(h)


## Which flowers a tuft grows: 0 lowland, 1 dunes, 2 heath, 3 alpine.
func _region_index(x: float, z: float, s: Array) -> int:
	if s[4] < 0.0 and fposmod(-float(s[4]) - 1.0, 1.0) > 0.5:
		return 3
	var region := Look.region_at(x, z)
	if region.r > 0.4:
		return 1
	if region.b > 0.4:
		return 2
	return 0


## The ditches round each parcel, as the terrain shader draws them (with a little margin).
func _in_ditch(x: float, z: float) -> bool:
	var ex := absf(fposmod(x / 70.0, 1.0) - 0.5) * 70.0
	var ez := absf(fposmod(z / 210.0, 1.0) - 0.5) * 210.0
	return maxf(ex, ez - 70.0) > 32.7


## The terrain shader's parcel_pick for a parcel cell: under 0.35 crop (wheat, potatoes, plough), under 0.75 pasture, else hay.
static func parcel_pick(cx: int, cz: int) -> float:
	var h := ((cx & 0xffffffff) * 73856093 ^ (cz & 0xffffffff) * 19349663) & 0xffffffff
	h ^= h >> 13
	h = (h * 1274126177) & 0xffffffff
	h ^= h >> 16
	return float(h & 65535) / 65535.0


## A polder parcel's crop by its cell (the terrain shader's parcel_pick): [row, size range, dryness]; [] in a ditch.
func _parcel(x: float, z: float) -> Array:
	var cx := floori(x / 70.0)
	var cz := floori(z / 210.0)
	var edge := absf(fposmod(x / 70.0, 1.0) - 0.5) * 70.0
	if _in_ditch(x, z):
		return []
	if edge > 32.0:
		return [Row.VERGE, 1.0, 1.6, 0.3]
	var pick := parcel_pick(cx, cz)
	# Wheat stands tall; potatoes are low and leafy; ploughed land is bare (the terrain shader's three crops).
	if pick < 0.15:
		return [Row.TALL, 1.4, 1.8, 1.0]
	if pick < 0.27:
		return [Row.MEADOW, 0.5, 0.7, 0.0, 1.0] if fposmod(x, 0.75) < 0.4 else []
	if pick < 0.35:
		return []
	if pick < 0.75:
		if Farm.worn(x - cx * 70.0, z - cz * 210.0, detail.get_noise_2d(x, z)):
			return []
		return [Row.MEADOW, 0.7, 1.0, 0.0, 1.0]
	return [Row.MEADOW, 0.6, 0.9, 0.5]


## Shrubs in clumps along the field edges and the road, and the odd mossy stone.
func _big(node: Node3D, origin: Vector2, rng: RandomNumberGenerator, near: float) -> void:
	var groups := {}
	for i in 40:
		var x := origin.x + rng.randf() * BIG_CHUNK
		var z := origin.y + rng.randf() * BIG_CHUNK
		var s := _ground(x, z, rng)
		if s.is_empty():
			continue
		var roadside: float = s[3]
		if s[4] > 0.5 and _in_ditch(x, z):
			continue
		if Look.lakeshore_at(x, z) > 0.3:
			continue
		if _tundra(s[2]):
			# Tundra: stones lying about the turf and scree, no shrubs.
			var lump := rng.randf_range(0.3, 1.0)
			if rng.randf() < 0.35 and roadside - lump > 7.5 and not on_road(x, z, lump):
				_add(groups, stones[rng.randi() % stones.size()],
					Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * lump), Vector3(x, s[0] - 0.15 * lump, z)))
			continue
		var hedge := detail.get_noise_2d(x * 0.3, z * 0.3)
		var size := rng.randf_range(0.8, 1.5)
		# A shrub spreads about 1.3 m at size 1: it stays half a metre off a lane (Scenery.clearM).
		var clear := roadside - 1.3 * size > 7.5 and not on_road(x, z, 1.3 * size)
		var by_road := clear and roadside < 16.0 and hedge > 0.05
		# A grassy bank grows thick with scrub along its slope and crest, so it frames the road.
		var on_bank: bool = clear and roadside > 10.5 and roadside < 22.0 and s[4] >= 0.0 and s[4] < 0.5 and rng.randf() < 0.75 and _bank_rise(x, z, s) > 1.0
		if by_road or on_bank or (clear and patches.get_noise_2d(x + 500, z) > 0.45 and rng.randf() < 0.5):
			_add(groups, shrubs[rng.randi() % shrubs.size()],
				Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size), Vector3(x, s[0] - 0.1, z)))
		elif rng.randf() < 0.06 and not on_road(x, z, 0.8):
			var stone := rng.randf_range(0.3, 0.8)
			_add(groups, stones[rng.randi() % stones.size()],
				Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * stone), Vector3(x, s[0] - 0.15 * stone, z)))
	if near < HEDGE_RADIUS:
		_hedges(groups, origin, rng)
		polder.rows(self, groups, origin, BIG_CHUNK, rng)
	# Past BIG_SHADOW_RADIUS a shrub's shadow is a few pixels; past BIG_FADE it is gone into the field's own texture.
	for m in groups:
		_instances(node, m, groups[m], near < BIG_SHADOW_RADIUS, BIG_FADE)


## How thick the roadside framing grows at a point (0 none, 1 a full hedge), by region: hedgerows on the Downs and in
## the hills, gorse scrub on the heath, thin runs in the polder, none on the dunes, marsh or among the vines, nor on the
## climb islands, whose woods and walls frame them already.
func _framing(x: float, z: float, s: Array) -> float:
	if s[4] < 0.0:
		return 0.0
	var region := Look.region_at(x, z)
	if region.r > 0.4 or region.g > 0.4 or region.a > 0.4 or Look.lakeshore_at(x, z) > 0.3:
		return 0.0
	if s[4] > 0.5:
		return 0.0 if _in_ditch(x, z) else 0.35
	return 0.7 if region.b > 0.4 else 1.0


## Hedgerows along the road in runs, in a band just past the kept verge, found from a 4 m grid of the ground's road
## distance so only the band is searched: clipped hedges where the region is hedged (bar some overgrown stretches),
## wild scrub of packed shrubs elsewhere.
func _hedges(groups: Dictionary, origin: Vector2, rng: RandomNumberGenerator) -> void:
	for gj in int(BIG_CHUNK / 4.0):
		for gi in int(BIG_CHUNK / 4.0):
			var cx := origin.x + (gi + 0.5) * 4.0
			var cz := origin.y + (gj + 0.5) * 4.0
			var c := sample(cx, cz)
			if c.is_empty() or absf(fmod((c[2] as Vector2).x, 100.0) - (HEDGE_BAND.x + HEDGE_BAND.y) * 0.5) > 4.5:
				continue
			var run := runs.get_noise_2d(cx, cz)
			var g0 := _ground(cx, cz, rng, true)
			if not g0.is_empty() and _framing(cx, cz, g0) >= 0.9 and detail.get_noise_2d(cx * 0.04, cz * 0.04) > -0.3:
				_hedge_row(groups, cx, cz, rng)
				continue
			for k in 4:
				var x := cx + rng.randf_range(-2.0, 2.0)
				var z := cz + rng.randf_range(-2.0, 2.0)
				var g := _ground(x, z, rng, true)
				if g.is_empty() or g[3] < HEDGE_BAND.x or g[3] > HEDGE_BAND.y:
					continue
				var thick := _framing(x, z, g)
				if thick <= 0.0 or run < 0.35 - 0.5 * thick or rng.randf() > thick:
					continue
				var size := rng.randf_range(1.0, 1.45) * lerpf(0.75, 1.0, thick)
				# On the outer part of the road mesh's verge strip too, but two metres or so off the tarmac.
				if on_tarmac(x, z, 1.1 * size + 1.0):
					continue
				var tall := rng.randf_range(1.25, 1.7) * lerpf(0.7, 1.0, thick)
				var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size * 1.25, size * tall, size * 1.25))
				_add(groups, shrubs[rng.randi() % shrubs.size()], Transform3D(basis, Vector3(x, road_height(x, z, g[0]) - 0.15, z)))


## Metres from the road's centre line a clipped hedge runs at, and how often a run breaks for a gate.
const HEDGE_LINE := 9.7
const GATE_CHANCE := 0.06


## The clipped hedge segments whose middles fall in the 4 m cell round cx, cz: set along the road at HEDGE_LINE, at
## whole multiples of a segment's length along its direction, so neighbouring cells continue one unbroken run.
func _hedge_row(groups: Dictionary, cx: float, cz: float, rng: RandomNumberGenerator) -> void:
	var r0 := _roadside(cx, cz)
	var grad := Vector2(_roadside(cx + 1.5, cz) - _roadside(cx - 1.5, cz), _roadside(cx, cz + 1.5) - _roadside(cx, cz - 1.5)) / 3.0
	# Where two roads' distances meet (a junction, a fork) the field has no clean direction: no hedge.
	if grad.length() < 0.6:
		return
	var n := grad.normalized()
	var t := Vector2(-n.y, n.x)
	var p0 := Vector2(cx, cz) + n * (HEDGE_LINE - r0)
	var length := Clumps.HEDGE.x
	var s0 := p0.dot(t)
	for k in range(floori((s0 - 4.0) / length), ceili((s0 + 4.0) / length) + 1):
		var p := p0 + t * (k * length - s0)
		if absf(p.x - cx) > 2.0 or absf(p.y - cz) > 2.0 or p.x - cx == 2.0 or p.y - cz == 2.0:
			continue
		var lane := floorf(p0.dot(n) / 40.0)
		if runs.get_noise_2d(p.x, p.y) < -0.15 or _hash(Vector2(k, lane)) < GATE_CHANCE:
			continue
		var g := _ground(p.x, p.y, rng, true)
		if g.is_empty() or g[3] < HEDGE_BAND.x or g[3] > HEDGE_BAND.y or on_tarmac(p.x, p.y, 1.6):
			continue
		# Where the app's ground rises into a grassy bank behind it, the bank encloses the road instead.
		var behind := sample(p.x + n.x * 4.5, p.y + n.y * 4.5)
		if not behind.is_empty() and float(behind[0]) - float(g[0]) > 0.9:
			continue
		var tall := 1.0 + 0.18 * detail.get_noise_2d(p.x * 0.05, p.y * 0.05)
		var basis := Basis(Vector3.UP, atan2(-t.y, t.x)).scaled(Vector3(1.0, tall, 1.0))
		# One species along a run of about 17 m, its two shapes alternating segment by segment.
		var species := int(_hash(Vector2(floorf(k / 7.0), lane + 0.5)) * 3.0) % 3
		var mesh := hedges[species + 3 * (posmod(k, 2))]
		_add(groups, mesh, Transform3D(basis, Vector3(p.x, road_height(p.x, p.y, g[0]) - 0.25, p.y)))


func _roadside(x: float, z: float) -> float:
	var s := sample(x, z)
	return 99.0 if s.is_empty() else fmod((s[2] as Vector2).x, 100.0)


## Woods where the noise rises, lone trees and thickets elsewhere; conifers take over with height.
func _far(node: Node3D, origin: Vector2, rng: RandomNumberGenerator, near: float) -> void:
	var groups := {}
	for i in 90:
		var x := origin.x + rng.randf() * FAR_CHUNK
		var z := origin.y + rng.randf() * FAR_CHUNK
		var wood := woods.get_noise_2d(x, z)
		if wood < 0.12 and rng.randf() > 0.07:
			continue
		var s := _ground(x, z, rng)
		if s.is_empty() or s[3] < 14.0 or s[4] > 0.5 or s[1].y < 0.78 or Look.lakeshore_at(x, z) > 0.3 or on_road(x, z, 3.0):
			continue
		var height: float = s[0]
		# A climb island packs uv.y as -(1 + rock ninths + 10 x snow ninths + alpine): woods only where its map has forest.
		if s[4] < 0.0:
			var packed: float = -float(s[4]) - 1.0
			var uv: Vector2 = s[2]
			var forest := floorf(uv.x / 100.0) / 9.0
			if packed >= 1.0 or rng.randf() < fposmod(packed, 1.0) or rng.randf() > forest + 0.04:
				continue
		var kind := 1 if rng.randf() < clampf((height - 35.0) / 90.0, 0.0, 0.92) else 0
		if wood < 0.12 and rng.randf() < 0.5:
			kind = 2
		var models: Array = trees[kind]
		var size := rng.randf_range(0.75, 1.3) * (1.6 if kind == 2 else 1.0)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * rng.randf_range(0.85, 1.2), size))
		_add(groups, models[rng.randi() % models.size()], Transform3D(basis, Vector3(x, height - 0.3, z)))
	if near < TREE_LINE_RADIUS:
		_tree_lines(groups, origin, rng)
		_bank_trees(groups, origin, rng)
	for m in groups:
		Look.lod_instances(node, m, far_models.get(m), groups[m], near < TREE_SHADOW_RADIUS)


## Field-edge tree lines behind the hedges, where the runs are strongest: a broadleaf every 7 to 14 m (conifers up
## high), so the road runs between banks of green rather than open fields.
func _tree_lines(groups: Dictionary, origin: Vector2, rng: RandomNumberGenerator) -> void:
	for gj in int(FAR_CHUNK / 6.0):
		for gi in int(FAR_CHUNK / 6.0):
			var x := origin.x + (gi + rng.randf()) * 6.0
			var z := origin.y + (gj + rng.randf()) * 6.0
			if runs.get_noise_2d(x, z) < 0.12 or rng.randf() < 0.35:
				continue
			var g := _ground(x, z, rng, true)
			if g.is_empty() or g[3] < TREE_LINE_BAND.x or g[3] > TREE_LINE_BAND.y or (g[1] as Vector3).y < 0.8:
				continue
			# Hedged land only: the polder keeps its poplars, the heath stays open, the climbs' woods frame them already.
			if g[4] < 0.0:
				continue
			var thick := _framing(x, z, g)
			if thick < 0.9 or Look.region_at(x, z).b > 0.4 or on_tarmac(x, z, 4.0):
				continue
			var height: float = g[0]
			var kind := 1 if rng.randf() < clampf((height - 35.0) / 90.0, 0.0, 0.92) else 0
			var models: Array = trees[kind]
			var size := rng.randf_range(0.8, 1.2)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * rng.randf_range(0.9, 1.15), size))
			_add(groups, models[rng.randi() % models.size()], Transform3D(basis, Vector3(x, height - 0.3, z)))


## Trees along the crests of the roadside banks, a few metres apart in loose runs, so a banked road reads as a sunken
## lane between them; not in the polder, whose banks are low berms in open land, nor on the climb islands, whose woods
## frame them already.
func _bank_trees(groups: Dictionary, origin: Vector2, rng: RandomNumberGenerator) -> void:
	for gj in int(FAR_CHUNK / 7.0):
		for gi in int(FAR_CHUNK / 7.0):
			var x := origin.x + (gi + rng.randf()) * 7.0
			var z := origin.y + (gj + rng.randf()) * 7.0
			if runs.get_noise_2d(x * 1.7, z * 1.7) < -0.2 or rng.randf() < 0.3:
				continue
			var g := _ground(x, z, rng, true)
			if g.is_empty() or g[3] < BANK_TREES.x or g[3] > BANK_TREES.y or g[4] > 0.5 or g[4] < 0.0 or on_tarmac(x, z, 4.0):
				continue
			if _bank_rise(x, z, g) < 1.6:
				continue
			var height: float = g[0]
			var kind := 1 if rng.randf() < clampf((height - 35.0) / 90.0, 0.0, 0.92) else 0
			var models: Array = trees[kind]
			var size := rng.randf_range(0.75, 1.15)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * rng.randf_range(0.9, 1.2), size))
			_add(groups, models[rng.randi() % models.size()], Transform3D(basis, Vector3(x, height - 0.3, z)))


## Metres from the centre line the bank trees stand between: on the bank's upper slope and crest.
const BANK_TREES := Vector2(13.0, 24.0)


## How far the ground at a roadside point stands above the road's level shoulder (9 m out) across from it: the height
## of the bank it is on, 0 at a junction where the road has no clean direction.
func _bank_rise(x: float, z: float, g: Array) -> float:
	var r0: float = g[3]
	var grad := Vector2(_roadside(x + 1.5, z) - _roadside(x - 1.5, z), _roadside(x, z + 1.5) - _roadside(x, z - 1.5)) / 3.0
	if grad.length() < 0.6:
		return 0.0
	var q := Vector2(x, z) - grad.normalized() * (r0 - 9.0)
	var shoulder := sample(q.x, q.y)
	return 0.0 if shoulder.is_empty() else float(g[0]) - float(shoulder[0])


## The ground under a point, if ground cover may grow there: [height, normal, uv, metres to road, polder share]. With
## `edge`, right up to the road, for the caller to keep off its tarmac.
func _ground(x: float, z: float, rng: RandomNumberGenerator, edge := false, sampled := []) -> Array:
	var s := sampled if not sampled.is_empty() else sample(x, z)
	if s.is_empty():
		return []
	var uv: Vector2 = s[2]
	var normal: Vector3 = s[1]
	var roadside := fmod(uv.x, 100.0)
	# Beaches lie below 3 m, but polders are fields down to their ditches. A roadside bank is grassed up its steeper face,
	# and up a sunken lane's close wall to about 63 degrees.
	var steepest := (0.45 if roadside < 16.0 else 0.66) if roadside < 26.0 and uv.y >= 0.0 else 0.8
	if (not edge and roadside < 7.35 + rng.randf() * 0.5) or normal.y < steepest or s[0] < (1.0 if uv.y > 0.5 else 3.0):
		return []
	# A sea cliff's face is bare rock (the terrain shader's sea_cliff), only its brink turfed.
	if normal.y < 0.93 and uv.y >= 0.0 and Look.sea_cliff_at(x, z) > 0.4:
		return []
	# A climb island's rock (the Ventoux's moonscape) grows next to nothing, its snow nothing.
	if uv.y < 0.0:
		var zones := floorf(-uv.y - 1.0 + 0.001)
		if rng.randf() < fposmod(zones, 10.0) / 9.0 * 0.96 + floorf(zones / 10.0) / 9.0:
			return []
	return [s[0], normal, uv, roadside, uv.y]


## Above a climb island's pastures (alpine share full) with part of its ground scree: the Alps' tundra.
static func _tundra(uv: Vector2) -> bool:
	if uv.y >= 0.0:
		return false
	var packed := -uv.y - 1.0
	var rock := fposmod(floorf(packed + 0.001), 10.0)
	return fposmod(packed, 1.0) > 0.9 and rock >= 1.0 and rock <= 8.0


func _add(groups: Dictionary, mesh: Mesh, at: Transform3D) -> void:
	if not groups.has(mesh):
		groups[mesh] = []
	groups[mesh].append(at)


## A chunk's tufts by kind: all of them in full near, their lite meshes from CARD_LITE, and past CARD_NEAR only the
## third the thinning keeps (phase under 0.34), drawn by the same shader so the rings hand over without a seam.
func _card_instances(node: Node3D, cards: Array) -> void:
	var kinds := {}
	for card in cards:
		if not kinds.has(card[3]):
			kinds[card[3]] = []
		kinds[card[3]].append(card)
	for kind in kinds:
		var all: Array = kinds[kind]
		var far := all.filter(func(c: Array) -> bool: return (c[2] as Color).b < 0.34)
		_tuft_instances(node, Blades.mesh(kind, blade_material), all, 0.0, CARD_LITE)
		_tuft_instances(node, Blades.mesh(kind, blade_material, true), all, CARD_LITE, CARD_NEAR + 12.0)
		if not far.is_empty():
			_tuft_instances(node, Blades.mesh(kind, blade_material, true), far, CARD_NEAR + 12.0, CARD_RADIUS + CHUNK)


## Tufts cast no shadow (they take the sun's): blades in every shadow split cost more than the darker root shows.
func _tuft_instances(node: Node3D, mesh: Mesh, tufts: Array, begin: float, end: float) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = tufts.size()
	for i in tufts.size():
		mm.set_instance_transform(i, tufts[i][0])
		mm.set_instance_color(i, tufts[i][1])
		mm.set_instance_custom_data(i, tufts[i][2])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_begin = begin
	mmi.visibility_range_end = end
	node.add_child(mmi)


func _instances(node: Node3D, mesh: Mesh, placed: Array, shadows: bool, range_end: float) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = placed.size()
	for i in placed.size():
		mm.set_instance_transform(i, placed[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if range_end > 0.0:
		mmi.visibility_range_end = range_end
		mmi.visibility_range_end_margin = 6.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	node.add_child(mmi)
