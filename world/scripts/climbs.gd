# The classic climbs' own materials for the app's models: stone masonry, timber, fired clay (brick walls, tiled roofs)
# on their houses and one-offs, snow on the Stelvio's banks; every other part as Look.part_material makes it.
class_name Climbs
extends RefCounted

# SceneryKind in the app, by raw value, past world_view.gd's Kind and the life kinds.
const CLIMB_HOUSE := 46
const FAR_CLIMB_HOUSE := 47
const CLIMB_FEATURE := 48
const SNOW_BANK := 49

static var _materials := {}


static func material(kind: int, part: String, lamp: bool) -> Material:
	var key := ""
	if kind in [CLIMB_HOUSE, FAR_CLIMB_HOUSE, CLIMB_FEATURE] and part in ["rock", "trunk", "roof"]:
		key = part
	elif kind == SNOW_BANK and part == "paint":
		key = "snow"
	if key == "":
		return Look.part_material(part, lamp)
	if not _materials.has(key):
		_materials[key] = _make(key)
	return _materials[key]


static func _make(key: String) -> Material:
	match key:
		"rock":
			return Look.pbr("old_stone_wall", "1k", 2.5, true, Color(1.0, 0.96, 0.9))
		"trunk":
			return Look.pbr("weathered_planks", "2k", 2.5, true, Color(0.72, 0.56, 0.4))
		"snow":
			var snow := Look.pbr("snow_02", "1k", 3.0, true, Color(1.04, 1.04, 1.08))
			snow.roughness = 0.8
			return snow
	var clay := ShaderMaterial.new()
	clay.shader = load("res://shaders/clay.gdshader")
	var tiles := Look.PH + "textures/clay_roof_tiles_02/clay_roof_tiles_02_"
	var brick := Look.PH + "textures/red_brick_floor/red_brick_floor_"
	clay.set_shader_parameter("tiles_albedo", load(tiles + "diff_2k.jpg"))
	clay.set_shader_parameter("tiles_normal", load(tiles + "nor_gl_2k.jpg"))
	clay.set_shader_parameter("brick_albedo", load(brick + "diff_2k.jpg"))
	clay.set_shader_parameter("brick_normal", load(brick + "nor_gl_2k.jpg"))
	return clay
