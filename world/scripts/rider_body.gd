# A rider's body in Zephyr World: one of the MakeHuman racers from tools/make_rider.py, in a printed kit of the app's
# colours over the photographed skin nearest its skin tone, with the helmet and glasses grown to its head, its legs bent
# each frame to follow the app's thighs, shins and shoes.
class_name RiderBody
extends RefCounted

const DIR := "res://assets/generated/rider/"
## The app's RiderCover, by raw value.
const COVERS := ["jersey", "accent", "gripper", "bibs", "skin", "hair", "glove", "sock", "shoe", "sole", "helmet", "vent",
	"strap"]
## Covers the body wears itself, in place of the app's sculpt; and the app's headgear, which it replaces with its own.
const DRESSED := [0, 1, 2, 3, 4, 5, 6, 7]
const HEADGEAR := [10, 11, 12]
const SHIN_LENGTH := 0.44
const JERSEY := 0
const ACCENT := 1
const BIBS := 3
const SKIN := 4
const WORDS := "res://assets/generated/prints/words.png"
const DESIGNS := 6
const HAIR := 5
## The app's pieces: body, two wheels and the crank, then thigh, shin and shoe for the right leg and the left.
const FIRST_LEG := 4

## The bodies (bodies.json: head, its up, its width, female) and skins (skins.json: mean colour, female).
static var bodies: Array = []
static var scenes: Array[PackedScene] = []
static var skins := {}

var skeleton: Skeleton3D
var bones := {}
var rest := {}
var lengths := {}


static func available() -> bool:
	return FileAccess.file_exists(DIR + "bodies.json")


static func _load() -> void:
	bodies = JSON.parse_string(FileAccess.get_file_as_string(DIR + "bodies.json"))
	skins = JSON.parse_string(FileAccess.get_file_as_string(DIR + "skins.json"))
	for i in bodies.size():
		scenes.append(load(DIR + "rider_%d.glb" % i))


func _init(index: int, parent: Node3D, materials: Dictionary) -> void:
	if bodies.is_empty():
		_load()
	var variant: Dictionary = bodies[index % bodies.size()]
	var extras := {}
	var body: Node3D = scenes[index % bodies.size()].instantiate()
	parent.add_child(body)
	skeleton = body.find_children("*", "Skeleton3D", true, false)[0]
	for name in ["thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r", "head"]:
		bones[name] = skeleton.find_bone(name)
		rest[name] = skeleton.get_bone_global_rest(bones[name])
	for side in ["l", "r"]:
		lengths["thigh_" + side] = rest["thigh_" + side].origin.distance_to(rest["calf_" + side].origin)
		lengths["calf_" + side] = rest["calf_" + side].origin.distance_to(rest["foot_" + side].origin)
	var tone: Color = materials[SKIN].albedo_color if materials.has(SKIN) else Color.BLACK
	if materials.has(SKIN):
		materials[SKIN] = _skin(materials[SKIN], variant.female)
	if materials.has(JERSEY) and materials.has(ACCENT):
		var jersey: Color = materials[JERSEY].albedo_color
		var accent: Color = materials[ACCENT].albedo_color
		# A kit colour near the rider's skin tone reads as bare skin: the accent leads, trimmed in navy.
		if _near(jersey, tone):
			jersey = accent
			accent = Color(0.08, 0.1, 0.16)
		elif _near(accent, tone):
			accent = Color(0.08, 0.1, 0.16)
		materials[JERSEY] = _kit(jersey, accent, index, false)
		if materials.has(BIBS):
			materials[JERSEY].set_shader_parameter("shorts", materials[BIBS].albedo_color)
		var shell := StandardMaterial3D.new()
		shell.albedo_color = helmet_colour(index, jersey, accent)
		shell.roughness = 0.3
		shell.clearcoat_enabled = true
		shell.clearcoat = 1.0
		shell.clearcoat_roughness = 0.1
		extras["helmet"] = shell
		if materials.has(BIBS):
			materials[BIBS] = _kit(materials[BIBS].albedo_color, jersey, index, true)
	var hair: Color = materials[HAIR].albedo_color if materials.has(HAIR) else Color(0.2, 0.15, 0.1)
	extras["vent"] = _plain(Color(0.03, 0.03, 0.035), 0.7, 0.0)
	# Mirrored lenses in the peloton's colours: blue, fire orange, gold, violet, red.
	var mirrors := [Color(0.15, 0.45, 0.95), Color(1.0, 0.45, 0.1), Color(0.95, 0.8, 0.2), Color(0.55, 0.35, 0.9), Color(0.9, 0.2, 0.25)]
	extras["lens"] = _plain(mirrors[(index * 3 + 1) % mirrors.size()], 0.06, 1.0)
	extras["lens"].clearcoat_enabled = true
	extras["strap"] = _plain(Color(0.04, 0.04, 0.045), 0.8, 0.0)
	# Frames in white or black, against the helmet.
	extras["frame"] = _plain(Color(0.92, 0.92, 0.9) if index % 2 == 0 else Color(0.03, 0.03, 0.035), 0.3, 0.0)
	for mi in body.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		for i in mesh.get_surface_count():
			var name: String = mesh.surface_get_material(i).resource_name.trim_prefix("kit_")
			var cover := COVERS.find(name)
			if materials.has(cover):
				mi.set_surface_override_material(i, materials[cover])
			elif name == "brows":
				mi.set_surface_override_material(i, _brows(hair))
			elif extras.has(name):
				mi.set_surface_override_material(i, extras[name])
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## The app's skin colour over the photographed skin closest to it, with its pores: its mean divided out.
static func _skin(app: StandardMaterial3D, female: bool) -> StandardMaterial3D:
	var c := app.albedo_color
	var pick := ""
	var mean := Color.WHITE
	for name in skins:
		var skin: Dictionary = skins[name]
		var m := Color(skin.mean[0], skin.mean[1], skin.mean[2])
		if skin.female == female and (pick == "" or absf(m.get_luminance() - c.get_luminance())
				< absf(mean.get_luminance() - c.get_luminance())):
			pick = name
			mean = m
	var m: StandardMaterial3D = app.duplicate()
	m.albedo_color = Color(c.r / mean.r, c.g / mean.g, c.b / mean.b)
	m.albedo_texture = load(DIR + "skin_%s.jpg" % pick)
	m.normal_enabled = true
	m.normal_texture = load(DIR + "skin_%s_normal.jpg" % pick)
	m.normal_scale = 0.6
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


## A printed kit in the app's colours: the design by rider, a third colour that stands out from both.
static func _kit(base: Color, accent: Color, index: int, bibs: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/kit.gdshader")
	m.set_shader_parameter("base", base)
	m.set_shader_parameter("accent", accent)
	var third := Color(0.06, 0.06, 0.07) if (base.get_luminance() + accent.get_luminance()) > 0.9 else Color(0.95, 0.95, 0.93)
	m.set_shader_parameter("third", third)
	m.set_shader_parameter("design", (index * 5 + 2) % DESIGNS)
	m.set_shader_parameter("words", load(WORDS))
	m.set_shader_parameter("sponsor", 3 + index % 4)
	m.set_shader_parameter("sponsor_back", 3 + (index + 1) % 4)
	m.set_shader_parameter("bibs", bibs)
	m.set_shader_parameter("debug_rest", OS.get_environment("ZEPHYR_WORLD_DEBUG") == "kit")
	m.set_shader_parameter("roughness", 0.42 if bibs else 0.62)
	var weave := "bi_stretch" if bibs else "cotton_jersey"
	m.set_shader_parameter("weave", load(Look.PH + "textures/%s/%s_nor_gl_1k.jpg" % [weave, weave]))
	m.set_shader_parameter("weave_rough", load(Look.PH + "textures/%s/%s_rough_1k.jpg" % [weave, weave]))
	return m


## Helmets in a bunch vary: white, the kit's colours, black.
static func helmet_colour(index: int, jersey: Color, accent: Color) -> Color:
	return [Color(0.92, 0.92, 0.9), jersey, Color(0.06, 0.06, 0.07), accent][index % 4]


static func _brows(hair: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(DIR + "brows.png")
	m.albedo_color = hair.darkened(0.2)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.4
	m.roughness = 0.8
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _near(a: Color, b: Color) -> bool:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length() < 0.35


static func _plain(colour: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = roughness
	m.metallic = metallic
	return m


## Bends the legs to the app's: each knee solved for the racer's own bones, from its hip to the app's ankle.
func pose(pieces: Array) -> void:
	var to_body := skeleton.global_transform.affine_inverse()
	for leg in 2:
		var side := "r" if leg == 0 else "l"
		var thigh: Node3D = pieces[FIRST_LEG + leg * 3]
		var shin: Node3D = pieces[FIRST_LEG + leg * 3 + 1]
		var shoe: Node3D = pieces[FIRST_LEG + leg * 3 + 2]
		var app_hip := to_body * thigh.global_position
		var app_knee := to_body * shin.global_position
		var ankle := to_body * (shin.global_transform * Vector3(0, 0, -SHIN_LENGTH))
		var hip: Vector3 = rest["thigh_" + side].origin
		var knee := _two_bone(hip, ankle, lengths["thigh_" + side], lengths["calf_" + side], app_knee - app_hip)
		_aim("thigh_" + side, "calf_" + side, hip, knee)
		_aim("calf_" + side, "foot_" + side, knee, ankle)
		var toe := (to_body.basis * shoe.global_transform.basis * Vector3(0, -0.26, -0.966)).normalized()
		_aim("foot_" + side, "ball_" + side, ankle, ankle + toe)


func _aim(bone: String, child: String, from: Vector3, to: Vector3) -> void:
	var r: Transform3D = rest[bone]
	var was: Vector3 = (rest[child].origin - r.origin).normalized()
	var turn := Quaternion(was, (to - from).normalized())
	skeleton.set_bone_global_pose(bones[bone], Transform3D(Basis(turn) * r.basis, from))


static func _two_bone(start: Vector3, end: Vector3, a: float, b: float, bend: Vector3) -> Vector3:
	var d := minf(start.distance_to(end), a + b - 0.002)
	var along := (end - start).normalized()
	var side := (bend - along * bend.dot(along)).normalized()
	var x := (a * a - b * b + d * d) / (2.0 * d)
	return start + along * x + side * sqrt(maxf(0.0, a * a - x * x))
