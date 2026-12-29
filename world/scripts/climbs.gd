# The classic climbs' own materials for the app's models, from the painted palette with a palette per island (the
# Ventoux's limestone, the Alps' granite and slate, Flanders' brick): laid stone, timber boards, fired clay, layered
# snow on the Stelvio's ploughed walls, faceted ice for its seracs; every other part as Look.part_material makes it.
class_name Climbs
extends RefCounted

# SceneryKind in the app, by raw value, past world_view.gd's Kind and the life kinds.
const CLIMB_HOUSE := 46
const FAR_CLIMB_HOUSE := 47
const CLIMB_FEATURE := 48
const SNOW_BANK := 49
const LAMP_POST := 8
const PARAPET := 32
const SERAC := 50
const LIGHTHOUSE := 7
const QUAY := 31

static var _materials := {}
## The app's serac heights by variant (Scenery.seracs), about a metre across, placed scaled up 10 to 40 times.
const SERAC_TALL := [1.4, 1.0, 0.7]


## The renderer's own serac in place of the app's leaning cylinders: a cluster of tilted ice blocks split by
## crevasses, sunk into the glacier, each under a domed cap of snow that overhangs its brink, with fallen ice at their
## feet; sized to the app's model so its placements fit. Vertex colour red is how open the ice is (1 out on a broken
## face, 0 down a crevasse), green marks snow.
static func serac(variant: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * (variant + 1)
	var tall: float = SERAC_TALL[variant % SERAC_TALL.size()]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := 2 + variant % 2
	var rows := 2
	var width := 1.2
	var depth := 1.0
	var x := -width / 2.0
	for c in cols:
		var w := width / cols * rng.randf_range(0.8, 1.05)
		var z := -depth / 2.0
		for r in rows:
			var d := depth / rows * rng.randf_range(0.75, 1.05)
			var h := tall * rng.randf_range(0.5, 1.0) * (1.0 if (c + r) % 2 == 0 else 0.78)
			_block(st, rng, Vector3(x, 0, z), w, d, h, [c > 0, c < cols - 1, r > 0, r < rows - 1])
			# The crevasse between this block and the next across the ice.
			z += d + rng.randf_range(0.05, 0.12)
		x += w + rng.randf_range(0.05, 0.11)
	# Fallen blocks and ice rubble at the foot, half buried.
	for k in 10:
		var at := Vector3(rng.randf_range(-0.8, 0.8), 0.0, rng.randf_range(-0.7, 0.7))
		if absf(at.x) < width / 2.0 and absf(at.z) < depth / 2.0:
			at = at.normalized() * Vector3(width * 0.62, 0, depth * 0.62).length()
		var size := rng.randf_range(0.05, 0.16)
		_block(st, rng, at - Vector3(size, 0, size) / 2.0, size * rng.randf_range(0.8, 1.6), size, size * rng.randf_range(0.6, 1.4), [false, false, false, false], 0.75)
	st.generate_normals()
	return st.commit()


## One block from its foot's corner at `o` (sunk a fifth of its height), leaning and cut slanted at its top; `inner`
## says which sides (-x, +x, -z, +z) face a neighbour across a crevasse. `open` caps how open its faces are.
static func _block(st: SurfaceTool, rng: RandomNumberGenerator, o: Vector3, w: float, d: float, h: float, inner: Array, open := 1.0) -> void:
	var sink := h * 0.22
	var foot := [o + Vector3(0, -sink, 0), o + Vector3(w, -sink, 0), o + Vector3(w, -sink, d), o + Vector3(0, -sink, d)]
	var lean := Vector3(rng.randf_range(-0.14, 0.14), 0, rng.randf_range(-0.14, 0.14)) * h
	var tilt := Vector2(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3))
	var mid := o + Vector3(w, 0, d) / 2.0
	var crown: Array[Vector3] = []
	for k in 4:
		var f: Vector3 = foot[k]
		var inward := (mid - f) * Vector3(1, 0, 1) * rng.randf_range(0.06, 0.2)
		var y := h + ((f.x - mid.x) / maxf(w, 0.01) * tilt.x + (f.z - mid.z) / maxf(d, 0.01) * tilt.y) * h + rng.randf_range(-0.06, 0.06) * h
		crown.append(Vector3(f.x, 0, f.z) + inward + lean + Vector3(0, maxf(y, 0.35 * h), 0))
	var waist: Array[Vector3] = []
	var at := rng.randf_range(0.35, 0.6)
	for k in 4:
		var jag := Vector3(rng.randf_range(-0.06, 0.06) * w, rng.randf_range(-0.05, 0.05) * h, rng.randf_range(-0.06, 0.06) * d)
		waist.append((foot[k] as Vector3).lerp(crown[k], at) + jag)
	# Sides in order -z, +x, +z, -x from corners 0-1, 1-2, 2-3, 3-0.
	var side_inner := [inner[2], inner[1], inner[3], inner[0]]
	for k in 4:
		var j := (k + 1) % 4
		var low := 0.1 if side_inner[k] else 0.45 * open
		var high := 0.3 if side_inner[k] else open
		_facets(st, rng, [foot[k], foot[j], waist[j], waist[k]], low, (low + high) / 2.0, sink)
		_facets(st, rng, [waist[k], waist[j], crown[j], crown[k]], (low + high) / 2.0, high, sink)
	if open < 1.0:
		_facets(st, rng, [crown[3], crown[2], crown[1], crown[0]], open, open, sink)
		return
	# The snow cap: wider than the block so it overhangs as a cornice, thick at its middle, its brink drooping.
	var centre := Vector3.ZERO
	for c in crown:
		centre += c / 4.0
	var thick := rng.randf_range(0.06, 0.11) * h + 0.02
	var brink: Array[Vector3] = []
	var rim: Array[Vector3] = []
	for k in 8:
		var a: Vector3 = crown[k / 2] if k % 2 == 0 else (crown[k / 2] + crown[(k / 2 + 1) % 4]) / 2.0
		var out := (a - centre) * Vector3(1, 0, 1) * rng.randf_range(0.05, 0.14)
		brink.append(a + out + Vector3(0, -thick * rng.randf_range(0.2, 0.6), 0))
		rim.append(a + out * 0.6 + Vector3(0, thick * rng.randf_range(0.5, 0.8), 0))
	var dome := centre + Vector3(0, thick * 1.4, 0)
	for k in 8:
		var j := (k + 1) % 8
		_snow(st, [brink[k], brink[j], rim[j]])
		_snow(st, [brink[k], rim[j], rim[k]])
		_snow(st, [rim[j], rim[k], dome])
		# The cornice's underside, back to the block's brink.
		var under_k: Vector3 = crown[k / 2] if k % 2 == 0 else (crown[k / 2] + crown[(k / 2 + 1) % 4]) / 2.0
		var under_j: Vector3 = crown[j / 2] if j % 2 == 0 else (crown[j / 2] + crown[(j / 2 + 1) % 4]) / 2.0
		_snow(st, [brink[j], brink[k], under_k])
		_snow(st, [brink[j], under_k, under_j])


static func _snow(st: SurfaceTool, tri: Array) -> void:
	for v in tri:
		st.set_color(Color(1, 1, 0))
		st.set_smooth_group(0xFFFFFFFF)
		st.add_vertex(v)


## A quad as four flat triangles round a centre pushed in or out, so each face breaks into facets; `low` and `high`
## are how open the ice is at its foot and its top (the vertex colour the ice shader deepens).
static func _facets(st: SurfaceTool, rng: RandomNumberGenerator, q: Array, low: float, high: float, sink := 0.0) -> void:
	var centre: Vector3 = (q[0] + q[1] + q[2] + q[3]) / 4.0
	var normal: Vector3 = (q[1] - q[0]).cross(q[3] - q[0]).normalized()
	centre += normal * rng.randf_range(0.0, 0.05) * (q[0] as Vector3).distance_to(q[2])
	var mid := (low + high) / 2.0
	for k in 4:
		var a: Vector3 = q[k]
		var b: Vector3 = q[(k + 1) % 4]
		for v in [[a, low if a.y < 0.01 - sink else high], [b, low if b.y < 0.01 - sink else high], [centre, mid]]:
			st.set_color(Color(v[1], 0, 0))
			st.set_smooth_group(0xFFFFFFFF)
			st.add_vertex(v[0])


## Which island's palette a climb model takes: the Ventoux's limestone, the Alps' granite or Flanders' brick, by the
## app's ClimbHouse and ClimbFeature variants.
static func _island(kind: int, variant: int) -> String:
	if kind == CLIMB_FEATURE:
		return "ventoux" if variant == 1 else "alps"
	return "ventoux" if variant <= 2 else ("alps" if variant <= 5 else "flanders")


static func material(model: String, part: String) -> Material:
	var kind := int(model.get_slice(":", 0))
	var variant := int(model.get_slice(":", 1))
	var key := ""
	if kind in [CLIMB_HOUSE, FAR_CLIMB_HOUSE, CLIMB_FEATURE] and part in ["rock", "trunk", "roof"]:
		key = "%s:%s" % [part, _island(kind, variant)]
	elif kind == SNOW_BANK and part == "paint":
		key = "snow_wall"
	elif kind == SERAC and part == "paint":
		key = "ice"
	elif kind == QUAY and part == "rock":
		# The harbour's quays: cut granite in courses, flagged on top, not the dry-stone walls' split rock.
		key = "ashlar"
	elif kind == LIGHTHOUSE and part == "rock":
		# The lantern: glazed, lit at night.
		return Atmos.glass(true)
	elif kind == LIGHTHOUSE and part == "roof":
		key = "lighthouse_red"
	elif kind == PARAPET and (part == "rock" or (part == "wall" and variant == 0)):
		# Hand-laid stone: limestone at the Ventoux's top (4), grey granite on the Stelvio (3), weathered elsewhere.
		key = "stone:%d" % variant
	if key == "":
		return Look.part_material(part, kind == LAMP_POST)
	if not _materials.has(key):
		_materials[key] = _make(key)
	return _materials[key]


## Each island's stone tint over the palette's weathered grey (sRGB, so a tint over 1 grows in linear: the Ventoux's
## is kept near neutral, a pale grey limestone about #A8A399, not cream).
const STONE := {"ventoux": Color(1.1, 1.08, 1.08), "alps": Color(0.78, 0.82, 0.88), "flanders": Color(0.98, 0.92, 0.84)}
## Each island's roof tiles: new, old and the odd slate or dark roof.
const TILES := {
	"ventoux": [Color(0.72, 0.4, 0.24), Color(0.56, 0.3, 0.2), Color(0.5, 0.36, 0.28)],
	"alps": [Color(0.3, 0.3, 0.32), Color(0.22, 0.22, 0.24), Color(0.36, 0.26, 0.2)],
	"flanders": [Color(0.6, 0.26, 0.17), Color(0.44, 0.2, 0.15), Color(0.22, 0.22, 0.24)],
}


static func _stone(tint: Color) -> ShaderMaterial:
	var stone := Stylized.stone().duplicate() as ShaderMaterial
	stone.set_shader_parameter("facet", 0.0)
	stone.set_shader_parameter("tint", tint)
	return stone


static func _make(key: String) -> Material:
	var island := key.get_slice(":", 1)
	match key.get_slice(":", 0):
		"stone":
			# Laid by hand: every stone its own size and shade, so a kilometre of wall never repeats.
			var stone := _stone({"4": STONE["ventoux"], "3": STONE["alps"]}.get(island, STONE["flanders"]))
			stone.set_shader_parameter("rubble", true)
			return stone
		"ashlar":
			var stone := _stone(Color(0.92, 0.95, 1.0))
			stone.set_shader_parameter("coursed", true)
			stone.set_shader_parameter("scale", 1.6)
			return stone
		"lighthouse_red":
			# The tower's red band and cap: paint over the masonry.
			return Stylized.plaster(Color(0.8, 0.17, 0.13))
		"rock":
			var stone := _stone(STONE[island])
			stone.set_shader_parameter("rubble", true)
			return stone
		"trunk":
			# Timber: weathered boards in long courses, each its own brown, dark in the gaps between.
			var boards := _stone(Color.WHITE)
			boards.set_shader_parameter("stone", Color(0.44, 0.34, 0.25) if island == "alps" else Color(0.52, 0.4, 0.29))
			boards.set_shader_parameter("coursed", true)
			boards.set_shader_parameter("block", Vector2(5.0, 0.2))
			return boards
		"snow_wall":
			var wall := ShaderMaterial.new()
			wall.shader = load("res://shaders/snow_wall.gdshader")
			return wall
		"ice":
			var ice := ShaderMaterial.new()
			ice.shader = load("res://shaders/ice.gdshader")
			return ice
	var clay := ShaderMaterial.new()
	clay.shader = load("res://shaders/clay.gdshader")
	var tiles: Array = TILES[island]
	clay.set_shader_parameter("tile", tiles[0])
	clay.set_shader_parameter("tile_dark", tiles[1])
	clay.set_shader_parameter("slate", tiles[2])
	return clay
