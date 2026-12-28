# The classic climbs' own materials for the app's models: stone masonry, timber, fired clay (brick walls, tiled roofs)
# on their houses and one-offs, dressed stone on the parapets, layered snow on the Stelvio's ploughed walls, ice on its seracs; every other part as Look.part_material makes it.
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

static var _materials := {}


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
			# Glacier ice: clearly bluer and darker than the snow it breaks through, glossier, a little light getting in.
			var ice := Look.pbr("snow_02", "1k", 6.0, true, Color(0.32, 0.52, 0.78))
			ice.roughness = 0.35
			ice.subsurf_scatter_enabled = true
			ice.subsurf_scatter_strength = 0.4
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
