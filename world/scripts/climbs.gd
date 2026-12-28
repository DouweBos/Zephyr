# The classic climbs' own materials for the app's models: stone masonry, timber, fired clay (brick walls, tiled roofs)
# on their houses and one-offs, dressed stone on the parapets, layered snow on the Stelvio's ploughed walls, faceted ice
# blocks for its seracs; every other part as Look.part_material makes it.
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


## The renderer's own serac in place of the app's leaning cylinders: a few broken ice blocks split by crevasses, each
## face a flat facet, sized to the app's model so its placements fit.
static func serac(variant: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * (variant + 1)
	var tall: float = SERAC_TALL[variant % SERAC_TALL.size()]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var blocks := 2 + variant % 2
	var x := -0.6
	for b in blocks:
		var w := rng.randf_range(0.45, 0.62) * (1.0 if blocks == 2 else 0.68)
		var d := rng.randf_range(0.7, 1.05)
		var h := tall * rng.randf_range(0.55, 1.0) * (1.0 if b == blocks / 2 else 0.8)
		var lean := rng.randf_range(-0.12, 0.12)
		var shift := rng.randf_range(-0.15, 0.15)
		# Foot a little wider than the top, the top cut at a slant where it broke off.
		var foot := [Vector3(x, 0, shift - d / 2), Vector3(x + w, 0, shift - d / 2), Vector3(x + w, 0, shift + d / 2), Vector3(x, 0, shift + d / 2)]
		var crown: Array[Vector3] = []
		var slant := rng.randf_range(-0.25, 0.25) * h
		for k in 4:
			var c: Vector3 = foot[k]
			var inward := Vector3(x + w / 2 - c.x, 0, shift - c.z) * rng.randf_range(0.12, 0.3)
			var y := h + slant * (1.0 if k < 2 else -1.0) * 0.5 + rng.randf_range(-0.08, 0.08) * h
			crown.append(c + inward + Vector3(lean * h, maxf(y, 0.3 * h), 0))
		# A ring part way up, pushed in and out, so each side breaks into two rows of facets and the outline is jagged.
		var waist: Array[Vector3] = []
		var at := rng.randf_range(0.4, 0.6)
		for k in 4:
			var jag := Vector3(rng.randf_range(-0.07, 0.07), rng.randf_range(-0.06, 0.06) * h, rng.randf_range(-0.07, 0.07))
			waist.append((foot[k] as Vector3).lerp(crown[k], at) + jag)
		for k in 4:
			var j := (k + 1) % 4
			# Faces toward a neighbour (x sides between blocks) are crevasse walls: dark ice.
			var between := (k == 1 and b < blocks - 1) or (k == 3 and b > 0)
			var low := 0.15 if between else 0.55
			var high := 0.35 if between else 1.0
			_facets(st, rng, [foot[k], foot[j], waist[j], waist[k]], low, (low + high) / 2.0)
			_facets(st, rng, [waist[k], waist[j], crown[j], crown[k]], (low + high) / 2.0, high)
		_facets(st, rng, [crown[3], crown[2], crown[1], crown[0]], 1.0, 1.0)
		x += w + rng.randf_range(0.04, 0.09)
	st.generate_normals()
	return st.commit()


## A quad as four flat triangles round a centre pushed in or out, so each face breaks into facets; `low` and `high`
## are how open the ice is at its foot and its top (the vertex colour the ice shader deepens).
static func _facets(st: SurfaceTool, rng: RandomNumberGenerator, q: Array, low: float, high: float) -> void:
	var centre: Vector3 = (q[0] + q[1] + q[2] + q[3]) / 4.0
	var normal: Vector3 = (q[1] - q[0]).cross(q[3] - q[0]).normalized()
	centre += normal * rng.randf_range(0.0, 0.045) * (q[0] as Vector3).distance_to(q[2])
	var mid := (low + high) / 2.0
	for k in 4:
		var a: Vector3 = q[k]
		var b: Vector3 = q[(k + 1) % 4]
		for v in [[a, low if a.y < 0.01 else high], [b, low if b.y < 0.01 else high], [centre, mid]]:
			st.set_color(Color(v[1], 0, 0))
			st.set_smooth_group(0xFFFFFFFF)
			st.add_vertex(v[0])


static func material(model: String, part: String) -> Material:
	var kind := int(model.get_slice(":", 0))
	var variant := int(model.get_slice(":", 1))
	var key := ""
	if kind in [CLIMB_HOUSE, FAR_CLIMB_HOUSE, CLIMB_FEATURE] and part in ["rock", "trunk", "roof"]:
		key = part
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
		# Dressed stone blocks: limestone at the Ventoux's top (4), grey granite on the Stelvio (3), weathered elsewhere.
		key = "stone:%d" % variant
	if key == "":
		return Look.part_material(part, kind == LAMP_POST)
	if not _materials.has(key):
		_materials[key] = _make(key)
	return _materials[key]


static func _make(key: String) -> Material:
	if key.begins_with("stone:"):
		var tint: Color = {"4": Color(1.08, 1.06, 1.0), "3": Color(0.72, 0.74, 0.77)}.get(key.get_slice(":", 1), Color(0.86, 0.83, 0.78))
		return Look.pbr("white_sandstone_blocks_02", "1k", 2.0, true, tint)
	match key:
		"ashlar":
			var stone := Look.part_material("rock", false).duplicate() as ShaderMaterial
			stone.set_shader_parameter("coursed", true)
			stone.set_shader_parameter("scale", 1.6)
			stone.set_shader_parameter("facet", 0.0)
			stone.set_shader_parameter("tint", Color(0.92, 0.95, 1.0))
			return stone
		"lighthouse_red":
			# The tower's red band and cap: paint over the masonry, weathered by the salt.
			return Look.pbr("white_plaster_02", "1k", 3.0, true, Color(0.62, 0.1, 0.08))
		"rock":
			return Look.pbr("old_stone_wall", "1k", 2.5, true, Color(1.0, 0.96, 0.9))
		"trunk":
			return Look.pbr("weathered_planks", "2k", 2.5, true, Color(0.72, 0.56, 0.4))
		"snow_wall":
			var wall := ShaderMaterial.new()
			wall.shader = load("res://shaders/snow_wall.gdshader")
			wall.set_shader_parameter("snow_albedo", load(Look.PH + "textures/snow_02/snow_02_diff_1k.jpg"))
			wall.set_shader_parameter("snow_normal", load(Look.PH + "textures/snow_02/snow_02_nor_gl_1k.jpg"))
			return wall
		"ice":
			var ice := ShaderMaterial.new()
			ice.shader = load("res://shaders/ice.gdshader")
			ice.set_shader_parameter("snow_albedo", load(Look.PH + "textures/snow_02/snow_02_diff_1k.jpg"))
			ice.set_shader_parameter("snow_normal", load(Look.PH + "textures/snow_02/snow_02_nor_gl_1k.jpg"))
			ice.set_shader_parameter("crack_albedo", load(Look.PH + "textures/rock_face_03/rock_face_03_diff_2k.jpg"))
			ice.set_shader_parameter("crack_normal", load(Look.PH + "textures/rock_face_03/rock_face_03_nor_gl_2k.jpg"))
			return ice
	var clay := ShaderMaterial.new()
	clay.shader = load("res://shaders/clay.gdshader")
	var tiles := Look.PH + "textures/clay_roof_tiles_02/clay_roof_tiles_02_"
	var brick := Look.PH + "textures/red_brick_floor/red_brick_floor_"
	clay.set_shader_parameter("tiles_albedo", load(tiles + "diff_2k.jpg"))
	clay.set_shader_parameter("tiles_normal", load(tiles + "nor_gl_2k.jpg"))
	clay.set_shader_parameter("brick_albedo", load(brick + "diff_2k.jpg"))
	clay.set_shader_parameter("brick_normal", load(brick + "nor_gl_2k.jpg"))
	return clay
