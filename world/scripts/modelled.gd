# Zephyr World's modelled scenery (decision 112): glTF files in assets/models/<category>/ (tools/make_buildings.py),
# each with its _mid and _far levels and a sidecar naming the code model it replaced ("house-2"), dressed in the world's
# own materials by their names and drawn near, mid or far by distance. The app places them and no longer sends them.
class_name Modelled
extends RefCounted

const ROOT := "res://assets/models"
## SceneryKind in the app, by raw value (ModelGalleryTests checks the order).
const KINDS := ["broadleaf", "shrub", "conifer", "poplar", "rock", "house", "windmill", "lighthouse", "lampPost", "stoneWall", "railing", "kmMarker", "hairpinSign", "summitTower", "pier", "deck", "pylon", "cable", "belfry", "chapel", "beacon", "fort", "refuge", "marketHall", "sprintBanner", "climbBanner", "boat", "farHouse", "segmentBoard", "startLine", "finishLine", "quay", "parapet", "snowPole", "vineBlock", "tussock", "pool", "fan", "cow", "sheep", "sailboat", "flag", "bunting", "sails", "horse", "digit", "climbHouse", "farClimbHouse", "climbFeature", "snowBank", "serac"]
## The far tiles' kinds, drawn as the near kind's far level.
const FAR_KINDS := {"house": "farHouse", "climbHouse": "farClimbHouse"}
## Painted per placement in the world (Look.FACADES).
const PAINTED := ["house", "farHouse", "climbHouse", "farClimbHouse"]
## Surfaces drawn in another's material: trim is the walls' plaster left white (vertex alpha 0, plaster.gdshader),
## brick the clay's walls (clay.gdshader draws courses on upright faces).
const SHARED := {"trim": "wall", "brick": "roof"}
## Painted woodwork, over plaster's brushed look.
const PAINT := {"door": Color(0.5, 0.15, 0.12), "shutter": Color(0.36, 0.5, 0.4), "red": Color(0.8, 0.17, 0.13)}

static var _all := {}


## Every modelled model by "kind:variant": {"id", "near", "mid", "far"}; a far kind holds the near kind's far level.
static func all() -> Dictionary:
	if _all.is_empty():
		_load()
	return _all


## The "kind:variant" a modelled file (any of its levels) stands in for, from its sidecar; "" for any other file.
static func key_for(path: String) -> String:
	if not path.begins_with(ROOT):
		return ""
	var stem := path.get_basename().trim_suffix("_mid").trim_suffix("_far")
	var sidecar = JSON.parse_string(FileAccess.get_file_as_string(stem + ".json")) if FileAccess.file_exists(stem + ".json") else null
	if not (sidecar is Dictionary and sidecar.has("replaces")):
		return ""
	var replaces: String = sidecar.replaces
	var kind := KINDS.find(replaces.get_slice("-", 0))
	return "" if kind < 0 else "%d:%d" % [kind, int(replaces.get_slice("-", 1))]


static func _load() -> void:
	for category in DirAccess.get_directories_at(ROOT):
		var folder := ROOT.path_join(category)
		for file in DirAccess.get_files_at(folder):
			if file.get_extension() != "json":
				continue
			var sidecar = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(file)))
			if not (sidecar is Dictionary and sidecar.has("replaces")):
				continue
			var replaces: String = sidecar.replaces
			var kind_name := replaces.get_slice("-", 0)
			var kind := KINDS.find(kind_name)
			if kind < 0:
				push_error("Modelled: %s replaces an unknown kind %s" % [file, kind_name])
				continue
			var variant := int(replaces.get_slice("-", 1))
			var key := "%d:%d" % [kind, variant]
			var stem := folder.path_join(file.get_basename())
			var levels := {"id": "%s/%s" % [category, file.get_basename()], "kind": kind_name}
			for level in ["near", "mid", "far"]:
				var path: String = stem + ("" if level == "near" else "_" + level) + ".glb"
				if ResourceLoader.exists(path):
					levels[level] = dress(path, key)
			if not levels.has("near"):
				continue
			_all[key] = levels
			if FAR_KINDS.has(kind_name) and levels.has("far"):
				_all["%d:%d" % [KINDS.find(FAR_KINDS[kind_name]), variant]] = {"id": levels.id, "kind": FAR_KINDS[kind_name],
					"near": levels.far}


## A model file as the world draws it for `key` ("kind:variant"): its surfaces by material name, those drawn alike
## merged into one, each in the world's material.
static func dress(path: String, key: String) -> ArrayMesh:
	var source: Mesh = Look.meshes(path)[0]
	var groups := {}
	for i in source.get_surface_count():
		var name := source.surface_get_material(i).resource_name
		var arrays := source.surface_get_arrays(i)
		var count: int = arrays[Mesh.ARRAY_VERTEX].size()
		var colours := PackedColorArray()
		colours.resize(count)
		colours.fill(Color(1, 1, 1, 0) if name == "trim" else Color.WHITE)
		arrays[Mesh.ARRAY_COLOR] = colours
		var shared: String = SHARED.get(name, name)
		groups[shared] = _join(groups[shared], arrays) if groups.has(shared) else arrays
	var mesh := ArrayMesh.new()
	for name: String in groups:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, groups[name])
		mesh.surface_set_material(mesh.get_surface_count() - 1, material(key, name))
	return mesh


static func _join(a: Array, b: Array) -> Array:
	var out := a.duplicate()
	var offset: int = a[Mesh.ARRAY_VERTEX].size()
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR]:
		if a[slot] != null and b[slot] != null:
			out[slot] = a[slot] + b[slot]
		else:
			out[slot] = null
	var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX].duplicate()
	for i: int in b[Mesh.ARRAY_INDEX]:
		indices.append(i + offset)
	out[Mesh.ARRAY_INDEX] = indices
	return out


## A modelled surface's material by its name: the parts the code models had (wall, rock, roof, glass, iron, paint), as
## Climbs gives them for the kind (so a climb's stone and tiles are its island's), timber as boards or bark, thatch as
## reed, painted doors and shutters, the lighthouse's lit lantern and red paint, a lamp's glowing globe.
static func material(key: String, name: String) -> Material:
	match name:
		"timber":
			return Climbs.material(key, "trunk")
		"thatch":
			return Look.pbr("bark_willow", "2k", 1.1, true, Color(0.78, 0.72, 0.62))
		"lantern", "lamp":
			return Atmos.glass(true)
	if PAINT.has(name):
		return Stylized.plaster(PAINT[name])
	var made := Climbs.material(key, name)
	if made is ShaderMaterial and (made as ShaderMaterial).shader.resource_path.ends_with("clay.gdshader"):
		made = made.duplicate()
		made.set_shader_parameter("per_building", true)
	return made


## A modelled model's placements in a tile: each level in the same cells (so one gives way to the next exactly), the
## near model out to a few times its size, the mid to some twenty, the far beyond.
static func place(parent: Node3D, levels: Dictionary, placed: Array, painted: bool) -> void:
	var radius := (levels.near as Mesh).get_aabb().size.length() / 2.0
	var near_end := clampf(radius * 6.0, 45.0, 150.0)
	var mid_end := clampf(radius * 22.0, 160.0, 700.0)
	var names: Array = ["near", "mid", "far"].filter(func(n: String) -> bool: return levels.has(n))
	var bounds: Array = {3: [near_end, mid_end], 2: [mid_end if levels.has("far") else near_end]}.get(names.size(), [])
	for cell in Look._cells(placed, Look.LOD_CELL).values():
		for k in names.size():
			var mmi := Look._multimesh(levels[names[k]], cell, true, painted)
			# Ranges go by the cell's centre, each crossover pushed out by the cell's reach so its farthest model keeps
			# its level to there; neighbouring levels share the crossover, so one gives way to the next exactly.
			var reach := mmi.multimesh.get_aabb().size.length() / 2.0
			if k > 0:
				mmi.visibility_range_begin = bounds[k - 1] + reach
				mmi.visibility_range_begin_margin = 8.0
			if k < bounds.size():
				mmi.visibility_range_end = bounds[k] + reach
				mmi.visibility_range_end_margin = 8.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			parent.add_child(mmi)
