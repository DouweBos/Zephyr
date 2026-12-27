# A rider's bike drawn from make_bike.py's models in place of the app's: the frame on the rider's body piece, the
# wheels on their axles, the chainset on the bottom bracket and a pedal under each shoe, so they move as the app's do.
class_name BikeModel
extends RefCounted

const DIR := "res://assets/generated/bike/"
# The rider's pieces (RiderAvatar.pieces): body, rear wheel, front wheel, crank, then thigh, shin and shoe per leg.
const PARTS := {0: ["frame"], 1: ["wheel_rear"], 2: ["wheel_front"], 3: ["crank"], 6: ["shoe", "pedal"], 9: ["shoe", "pedal"]}
# The pedal sits under the cleat, below the ball of the foot.
const PEDAL := Vector3(0, -0.053, -0.08)
# The app's shoe parts, which the generated shoe replaces (RiderCover shoe, sole, strap).
const SHOE_COVERS := [8, 9, 12]
# Second colours the paint fades into toward the back, by rider.
const FADES := [Color(0.02, 0.02, 0.025), Color(0.95, 0.95, 0.94), Color(0.06, 0.08, 0.14)]

static var meshes := {}


static func available() -> bool:
	return ResourceLoader.exists(DIR + "frame.glb")


## `look` is the rider's Garage choices (world_view's looks): the fade, rim depth and tan walls; else by index.
func _init(index: int, pieces: Array[MeshInstance3D], paint: Color, bottle: Color, shoe: Color, accent: Color,
		look: Dictionary = {}) -> void:
	var materials := _materials(index, paint, bottle, shoe, accent, look)
	var rims: int = look.get("rims", 50)
	for piece in PARTS:
		if piece >= pieces.size():
			continue
		for part in PARTS[piece]:
			var mi := MeshInstance3D.new()
			# Wheels come in three rim depths; the 50 mm pair is the bunch's.
			var variant: String = part + ("_%d" % rims if part.begins_with("wheel") and rims != 50 else "")
			mi.mesh = _merged(variant if ResourceLoader.exists(DIR + variant + ".glb") else part)
			if part == "pedal":
				mi.position = PEDAL
			pieces[piece].add_child(mi)
			for i in mi.mesh.get_surface_count():
				var name: String = mi.mesh.surface_get_material(i).resource_name
				if materials.has(name):
					mi.set_surface_override_material(i, materials[name])


## A part's meshes merged into one, a surface per material: a frame's dozens of meshes are a draw each otherwise,
## and in every shadow split too.
static func _merged(name: String) -> Mesh:
	if meshes.has(name):
		return meshes[name]
	var root: Node3D = load(DIR + name + ".glb").instantiate()
	var tools := {}
	var materials := {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var to_root := mi.transform
		var n: Node = mi.get_parent()
		while n != null:
			to_root = (n as Node3D).transform * to_root
			n = n.get_parent()
		for i in mi.mesh.get_surface_count():
			var material := mi.mesh.surface_get_material(i)
			var key: String = material.resource_name if material else ""
			if not tools.has(key):
				tools[key] = SurfaceTool.new()
				materials[key] = material
			tools[key].append_from(mi.mesh, i, to_root)
	var importer := ImporterMesh.new()
	for key in tools:
		importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, (tools[key] as SurfaceTool).commit_to_arrays(), [], {}, materials[key], key)
	# Levels of detail: a bike is some 260k triangles, drawn again in each of the sun's shadow splits.
	importer.generate_lods(25.0, 60.0, [])
	var mesh := importer.get_mesh()
	root.free()
	meshes[name] = mesh
	return mesh


static func _materials(index: int, paint: Color, bottle: Color, shoe: Color, accent: Color, look := {}) -> Dictionary:
	var upper := ShaderMaterial.new()
	upper.shader = load("res://shaders/shoe.gdshader")
	upper.set_shader_parameter("colour", shoe)
	var frame := ShaderMaterial.new()
	frame.shader = load("res://shaders/bike_paint.gdshader")
	var fade: Color = look.get("fade", FADES[index % FADES.size()])
	# A fade too close to the paint gives no second tone: black instead, unless the rider chose it.
	if not look.has("fade") and Vector3(fade.r - paint.r, fade.g - paint.g, fade.b - paint.b).length() < 0.4:
		fade = Color(0.02, 0.02, 0.025)
	frame.set_shader_parameter("paint", paint)
	frame.set_shader_parameter("fade", fade)
	frame.set_shader_parameter("ink", Color(0.95, 0.95, 0.94) if paint.get_luminance() < 0.6 else Color(0.03, 0.03, 0.035))
	frame.set_shader_parameter("metallic_flake", 0.35 if index % 3 == 1 else 0.0)
	var carbon := ShaderMaterial.new()
	carbon.shader = load("res://shaders/carbon.gdshader")
	var words: Texture2D = load("res://assets/generated/prints/words.png")
	frame.set_shader_parameter("words", words)
	var rim := ShaderMaterial.new()
	rim.shader = load("res://shaders/bike_rim.gdshader")
	rim.set_shader_parameter("ink", Color(0.95, 0.95, 0.94) if index % 2 == 0 else paint)
	var tyre := ShaderMaterial.new()
	tyre.shader = load("res://shaders/bike_tyre.gdshader")
	tyre.set_shader_parameter("tan_wall", look.get("tan_walls", index % 3 == 2))
	# The rim's wordmark sits mid-rim at its depth and names it only on the 50 mm (the lettering sheet's one rim word).
	var depth: int = look.get("rims", 50)
	rim.set_shader_parameter("mid", 0.3155 - 0.029 * depth / 50.0)
	rim.set_shader_parameter("row", 1 if depth == 50 else 0)
	rim.set_shader_parameter("words", words)
	tyre.set_shader_parameter("words", words)
	return {
		"bike_paint": frame,
		"bike_carbon": carbon,
		"bike_rim": rim,
		"bike_tyre": tyre,
		"bike_tape": _plain(Color(0.03, 0.03, 0.032), 0.85, 0.0),
		"bike_rubber": _plain(Color(0.035, 0.035, 0.038), 0.7, 0.0),
		"bike_saddle": _plain(Color(0.03, 0.03, 0.033), 0.5, 0.0),
		"bike_metal": _plain(Color(0.6, 0.6, 0.62), 0.3, 1.0),
		"bike_chain": _plain(Color(0.35, 0.35, 0.36), 0.45, 1.0),
		"bike_ring": _plain(Color(0.06, 0.06, 0.065), 0.35, 0.8),
		"bike_rotor": _plain(Color(0.7, 0.7, 0.72), 0.25, 1.0),
		"bike_bottle": _plain(bottle, 0.35, 0.0),
		"shoe_upper": upper,
		"shoe_sole": carbon,
		"shoe_dial": _plain(Color(0.05, 0.05, 0.055), 0.3, 0.9),
		"shoe_accent": _plain(accent, 0.45, 0.0),
	}


static func _plain(colour: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = roughness
	m.metallic = metallic
	return m
