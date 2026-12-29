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
const JERSEY := 0
const ACCENT := 1
const BIBS := 3
const SKIN := 4
const WORDS := "res://assets/generated/prints/words.png"
const DESIGNS := 6
const HAIR := 5
## The app's pieces: body, two wheels and the crank, then thigh, shin and shoe for the right leg and the left.

## The bodies (bodies.json: head, its up, its width, female) and skins (skins.json: mean colour, female).
static var bodies: Array = []
static var scenes: Array[PackedScene] = []
static var skins := {}

## The hair styles every body carries (make_rider.py's HAIR_STYLES; the app's RiderLook.HairStyle, in order).
const HAIR_STYLES := ["short02", "short04", "short01", "bob01", "ponytail01"]
## Each body's mesh with only one hair style's cards, by "body:style", made once.
static var styled := {}

## Natural hair colours, picked by rider; the darkest for the darkest skin.
const HAIR_COLOURS := [Color(0.13, 0.08, 0.05), Color(0.42, 0.3, 0.17), Color(0.3, 0.12, 0.06), Color(0.035, 0.03, 0.028),
	Color(0.22, 0.15, 0.09), Color(0.5, 0.42, 0.3), Color(0.07, 0.05, 0.04)]

var skeleton: Skeleton3D
var motion: RiderPose
var hair_cards: ShaderMaterial
var body: Node3D
## The rider's eye looks out from where your head is: the body is drawn on THIRD_PERSON for every other camera and a
## copy without head or neck on FIRST_PERSON for that one, so a still taken meanwhile still has your head on.
const THIRD_PERSON := 2
const FIRST_PERSON := 4
const HEADLESS_BONES := ["head", "neck_01"]
var headless := false


static func available() -> bool:
	return FileAccess.file_exists(DIR + "bodies.json")


static func _load() -> void:
	bodies = JSON.parse_string(FileAccess.get_file_as_string(DIR + "bodies.json"))
	skins = JSON.parse_string(FileAccess.get_file_as_string(DIR + "skins.json"))
	for i in bodies.size():
		scenes.append(load(DIR + "rider_%d.glb" % i))


## `build` picks the body; `size` is the frame scale the app sized its bike by, which the body piece's transform carries.
## `look` is the rider's Garage choices (world_view's looks); without one the design, helmet, lens and hair go by index.
func _init(index: int, build: int, size: float, parent: Node3D, materials: Dictionary, look: Dictionary = {}) -> void:
	if bodies.is_empty():
		_load()
	var variant: Dictionary = bodies[build % bodies.size()]
	if not is_equal_approx(variant.get("size", 1.0), size):
		push_warning("Rider %d's body was baked on a %.3f frame, the app sized it %.3f" % [index, variant.get("size", 1.0), size])
	var extras := {}
	body = scenes[build % bodies.size()].instantiate()
	parent.add_child(body)
	# Baked in the rider's own space on their sized bike: the body piece's scale is undone so the body keeps its height.
	body.transform = RiderPose.sizing(size).affine_inverse()
	skeleton = body.find_children("*", "Skeleton3D", true, false)[0]
	motion = RiderPose.new(skeleton, size)
	var tone: Color = materials[SKIN].albedo_color if materials.has(SKIN) else Color.BLACK
	if materials.has(SKIN):
		materials[SKIN] = _skin(materials[SKIN], variant.female, build % bodies.size())
	if materials.has(JERSEY) and materials.has(ACCENT):
		var jersey: Color = materials[JERSEY].albedo_color
		var accent: Color = materials[ACCENT].albedo_color
		# A kit colour near the rider's skin tone reads as bare skin: the accent leads, trimmed in navy.
		if not look.is_empty():
			pass
		elif _near(jersey, tone):
			jersey = accent
			accent = Color(0.08, 0.1, 0.16)
		elif _near(accent, tone):
			accent = Color(0.08, 0.1, 0.16)
		materials[JERSEY] = _kit(jersey, accent, index, false, look.get("design", -1), look.get("sponsor", -1))
		if materials.has(BIBS):
			materials[JERSEY].set_shader_parameter("shorts", materials[BIBS].albedo_color)
		var shell := StandardMaterial3D.new()
		shell.albedo_color = look.get("helmet", helmet_colour(index, jersey, accent))
		shell.roughness = 0.3
		shell.clearcoat_enabled = true
		shell.clearcoat = 1.0
		shell.clearcoat_roughness = 0.1
		extras["helmet"] = shell
		if materials.has(BIBS):
			materials[BIBS] = _kit(materials[BIBS].albedo_color, jersey, index, true)
	var hair: Color = HAIR_COLOURS[index % HAIR_COLOURS.size()]
	if look.has("hair"):
		hair = look.hair
	elif tone.get_luminance() < 0.25:
		hair = HAIR_COLOURS[3 if index % 2 == 0 else 6]
	if materials.has(SKIN):
		# Men's stubble from barely there to a few days', in their hair's colour.
		materials[SKIN].set_shader_parameter("stubble", 0.0 if variant.female else [0.35, 0.75, 0.15, 0.55][index % 4])
		materials[SKIN].set_shader_parameter("stubble_colour", hair.darkened(0.6))
	if materials.has(HAIR):
		# The scalp under the cards, darker, so the crop reads thick.
		materials[HAIR] = _plain(hair.darkened(0.35), 0.8, 0.0)
	extras["vent"] = _plain(Color(0.03, 0.03, 0.035), 0.7, 0.0)
	# Mirrored lenses in the peloton's colours: blue, fire orange, gold, violet, red.
	var mirrors := [Color(0.15, 0.45, 0.95), Color(1.0, 0.45, 0.1), Color(0.95, 0.8, 0.2), Color(0.55, 0.35, 0.9), Color(0.9, 0.2, 0.25)]
	extras["lens"] = _plain(look.get("lens", mirrors[(index * 3 + 1) % mirrors.size()]), 0.06, 1.0)
	extras["lens"].clearcoat_enabled = true
	extras["strap"] = _plain(Color(0.04, 0.04, 0.045), 0.8, 0.0)
	# Frames in white or black, against the helmet.
	extras["frame"] = _plain(Color(0.92, 0.92, 0.9) if index % 2 == 0 else Color(0.03, 0.03, 0.035), 0.3, 0.0)
	var style: String = variant.get("hair", "")
	if look.has("hair_style"):
		style = HAIR_STYLES[clampi(look.hair_style, 0, HAIR_STYLES.size() - 1)]
	for mi in body.find_children("*", "MeshInstance3D", true, false):
		mi.mesh = _styled(mi.mesh, build % bodies.size(), style)
		var mesh: Mesh = mi.mesh
		for i in mesh.get_surface_count():
			var name: String = mesh.surface_get_material(i).resource_name.trim_prefix("kit_")
			var cover := COVERS.find(name)
			if materials.has(cover):
				mi.set_surface_override_material(i, materials[cover])
			elif name.begins_with("brows_"):
				mi.set_surface_override_material(i, _brows(name.trim_prefix("brows_"), hair))
			elif name.begins_with("hair_"):
				hair_cards = _hair(name.trim_prefix("hair_"), hair)
				mi.set_surface_override_material(i, hair_cards)
			elif extras.has(name):
				mi.set_surface_override_material(i, extras[name])
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## `mesh` with only `style`'s hair cards of the styles it carries, shared by every rider of that body and style.
static func _styled(mesh: Mesh, build: int, style: String) -> Mesh:
	var names := []
	for i in mesh.get_surface_count():
		names.append(mesh.surface_get_material(i).resource_name.trim_prefix("kit_"))
	if not names.any(func(n: String) -> bool: return n.begins_with("hair_")) or style == "":
		return mesh
	var key := "%d:%s:%d" % [build, style, mesh.get_instance_id()]
	if styled.has(key):
		return styled[key]
	var out := ArrayMesh.new()
	for i in mesh.get_surface_count():
		var name: String = names[i]
		if name.begins_with("hair_") and name != "hair_" + style:
			continue
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(i), [], {},
			mesh.surface_get_format(i) & ~Mesh.ARRAY_FORMAT_BLEND_SHAPE_MASK)
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(i))
	styled[key] = out
	return out


## The app's skin colour over the photographed skin closest to it, its mean divided out, with the body's own face
## and limb maps (skin.gdshader).
static func _skin(app: StandardMaterial3D, female: bool, build: int) -> ShaderMaterial:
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
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/skin.gdshader")
	m.set_shader_parameter("tint", Vector3(c.r / mean.r, c.g / mean.g, c.b / mean.b))
	m.set_shader_parameter("albedo_tex", load(DIR + "skin_%s.jpg" % pick))
	m.set_shader_parameter("normal_tex", load(DIR + "skin_%s_normal.jpg" % pick))
	m.set_shader_parameter("face", load(DIR + "face_%d.png" % build))
	return m


## A printed kit in the app's colours: the design and sponsor chosen, or by rider; a third colour that stands out from both.
static func _kit(base: Color, accent: Color, index: int, bibs: bool, design := -1, sponsor := -1) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/kit.gdshader")
	m.set_shader_parameter("base", base)
	m.set_shader_parameter("accent", accent)
	var third := Color(0.06, 0.06, 0.07) if (base.get_luminance() + accent.get_luminance()) > 0.9 else Color(0.95, 0.95, 0.93)
	m.set_shader_parameter("third", third)
	m.set_shader_parameter("design", design if design >= 0 else (index * 5 + 2) % DESIGNS)
	m.set_shader_parameter("words", load(WORDS))
	var brand := sponsor if sponsor >= 0 else index % 4
	m.set_shader_parameter("sponsor", 3 + brand)
	# A chosen sponsor goes on the back too; the bunch's kits carry a second sponsor there.
	m.set_shader_parameter("sponsor_back", 3 + (brand if sponsor >= 0 else (brand + 1) % 4))
	m.set_shader_parameter("bibs", bibs)
	m.set_shader_parameter("debug_rest", OS.get_environment("ZEPHYR_WORLD_DEBUG") == "kit")
	# Bib lycra is matte up close: its sheen comes at grazing angles (RIM), not as highlights.
	m.set_shader_parameter("roughness", 0.68 if bibs else 0.62)
	var weave := "bi_stretch" if bibs else "cotton_jersey"
	m.set_shader_parameter("weave", load(Look.PH + "textures/%s/%s_nor_gl_1k.jpg" % [weave, weave]))
	m.set_shader_parameter("weave_rough", load(Look.PH + "textures/%s/%s_rough_1k.jpg" % [weave, weave]))
	return m


## Helmets in a bunch vary: white, the kit's colours, black.
static func helmet_colour(index: int, jersey: Color, accent: Color) -> Color:
	return [Color(0.92, 0.92, 0.9), jersey, Color(0.06, 0.06, 0.07), accent][index % 4]


static func _hair(style: String, colour: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/hair.gdshader")
	m.set_shader_parameter("cards", load(DIR + "hair_%s.png" % style))
	m.set_shader_parameter("colour", colour)
	return m


static func _brows(style: String, hair: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(DIR + "brows_%s.png" % style)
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


## Moves the body for this frame: legs to the app's pedals, out of the saddle by `standing` (0 to 1), `sprint` of
## it sprinting.
func pose(pieces: Array, standing := 0.0, sprint := 0.0) -> void:
	motion.pose(pieces, standing, sprint)
	if hair_cards:
		hair_cards.set_shader_parameter("crank", motion.last_crank)
		hair_cards.set_shader_parameter("swing", 0.03 * (1.0 + standing))


## Puts your own body on THIRD_PERSON and beside it a copy without its head and neck on FIRST_PERSON, which casts no
## shadow (the whole body's still does). Once, as your rider arrives under the opening cover.
func split_head() -> void:
	if headless:
		return
	headless = true
	var hidden := {}
	for bone in skeleton.get_bone_count():
		var at := bone
		while at >= 0:
			if skeleton.get_bone_name(at) in HEADLESS_BONES:
				hidden[bone] = true
				break
			at = skeleton.get_bone_parent(at)
	for mi: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		mi.layers = THIRD_PERSON
		var copy := _without(mi, hidden)
		if copy:
			mi.add_sibling(copy)


## `mi` without the triangles hung mostly on `hidden` bones, or null when nothing is left (the hair, the helmet).
func _without(mi: MeshInstance3D, hidden: Dictionary) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	var materials := []
	# The skin's binds by the skeleton's bones they move: by name from glTF, else by index.
	var hidden_binds := {}
	var binds := mi.skin.get_bind_count() if mi.skin else skeleton.get_bone_count()
	for bind in binds:
		var bone := bind
		if mi.skin:
			var name := mi.skin.get_bind_name(bind)
			bone = skeleton.find_bone(name) if name != &"" else mi.skin.get_bind_bone(bind)
		if hidden.has(bone):
			hidden_binds[bind] = true
	for i in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(i)
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var count: int = arrays[Mesh.ARRAY_VERTEX].size()
		if bones.is_empty() or indices.is_empty() or count == 0:
			continue
		var per := bones.size() / count
		var off := PackedByteArray()
		off.resize(count)
		for v in count:
			var share := 0.0
			for k in per:
				if hidden_binds.has(bones[v * per + k]):
					share += weights[v * per + k]
			off[v] = 1 if share > 0.4 else 0
		var kept := PackedInt32Array()
		for t in range(0, indices.size(), 3):
			if off[indices[t]] == 0 and off[indices[t + 1]] == 0 and off[indices[t + 2]] == 0:
				kept.append_array([indices[t], indices[t + 1], indices[t + 2]])
		if kept.is_empty():
			continue
		arrays[Mesh.ARRAY_INDEX] = kept
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, mi.mesh.surface_get_format(i) & ~Mesh.ARRAY_FORMAT_BLEND_SHAPE_MASK)
		materials.append(mi.get_active_material(i))
	if mesh.get_surface_count() == 0:
		return null
	var copy := MeshInstance3D.new()
	copy.mesh = mesh
	copy.skin = mi.skin
	copy.transform = mi.transform
	copy.layers = FIRST_PERSON
	copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in materials.size():
		copy.set_surface_override_material(i, materials[i])
	# Beside the original, so the same path finds the skeleton.
	copy.skeleton = mi.skeleton
	return copy
