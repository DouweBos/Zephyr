# A rider's body in Zephyr World: the MakeHuman racer from tools/make_rider.py, dressed in the app's kit colours, the
# app's helmet and glasses fitted to its head, its legs bent each frame to follow the app's thighs, shins and shoes.
class_name RiderBody
extends RefCounted

const SCENE := "res://assets/generated/rider/rider.glb"
## The app's RiderCover, by raw value.
const COVERS := ["jersey", "accent", "gripper", "bibs", "skin", "hair", "glove", "sock", "shoe", "sole", "helmet", "vent",
	"strap"]
## Covers the body wears itself, in place of the app's sculpt; and what goes on its head.
const DRESSED := [0, 1, 2, 3, 4, 5, 6, 7]
const HEADGEAR := [10, 11, 12]
const STRAP := 12
const SHIN_LENGTH := 0.44
const SKIN := 4
const HAIR := 5
## The skin photo's mean colour, divided out so each rider keeps the app's skin tone.
const SKIN_MEAN := Color(0.875, 0.668, 0.549)
## The app's head (RiderAvatar.headCenter, RiderBody.face) and the racer's skull, measured by make_rider.py.
const APP_HEAD := Vector3(0, 1.48, -0.36)
const APP_FACE := Vector3(0, -0.25, -1)
const HEAD := Vector3(0, 1.362, -0.278)
const HEAD_UP := Vector3(0, 0.995, -0.103)
const HEAD_SCALE := 1.06
## The app's pieces: body, two wheels and the crank, then thigh, shin and shoe for the right leg and the left.
const FIRST_LEG := 4

static var scene: PackedScene

var skeleton: Skeleton3D
var bones := {}
var rest := {}
var lengths := {}


## Only the triangles of a part within `radius` of `centre`: the helmet's straps without the jersey's zip.
static func near(arrays: Array, centre: Vector3, radius: float) -> Array:
	var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var kept := PackedInt32Array()
	for t in range(0, index.size(), 3):
		if p[index[t]].distance_to(centre) < radius:
			kept.append_array([index[t], index[t + 1], index[t + 2]])
	var out := arrays.duplicate()
	out[Mesh.ARRAY_INDEX] = kept
	return out


static func available() -> bool:
	return ResourceLoader.exists(SCENE)


func _init(parent: Node3D, materials: Dictionary, headgear: ArrayMesh) -> void:
	if scene == null:
		scene = load(SCENE)
	var body: Node3D = scene.instantiate()
	parent.add_child(body)
	skeleton = body.find_children("*", "Skeleton3D", true, false)[0]
	for name in ["thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r", "head"]:
		bones[name] = skeleton.find_bone(name)
		rest[name] = skeleton.get_bone_global_rest(bones[name])
	for side in ["l", "r"]:
		lengths["thigh_" + side] = rest["thigh_" + side].origin.distance_to(rest["calf_" + side].origin)
		lengths["calf_" + side] = rest["calf_" + side].origin.distance_to(rest["foot_" + side].origin)
	if materials.has(SKIN):
		materials[SKIN] = _skin(materials[SKIN])
	var hair: Color = materials[HAIR].albedo_color if materials.has(HAIR) else Color(0.2, 0.15, 0.1)
	for mi in body.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		for i in mesh.get_surface_count():
			var name: String = mesh.surface_get_material(i).resource_name.trim_prefix("kit_")
			var cover := COVERS.find(name)
			if materials.has(cover):
				mi.set_surface_override_material(i, materials[cover])
			elif name == "brows":
				mi.set_surface_override_material(i, _brows(hair))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var attachment := BoneAttachment3D.new()
	attachment.bone_name = "head"
	skeleton.add_child(attachment)
	var gear := MeshInstance3D.new()
	gear.mesh = headgear
	gear.transform = rest["head"].affine_inverse() * _head_fit()
	attachment.add_child(gear)


## The app's skin colour over MakeHuman's photographed skin, with its pores.
static func _skin(app: StandardMaterial3D) -> StandardMaterial3D:
	var m: StandardMaterial3D = app.duplicate()
	var c := app.albedo_color
	m.albedo_color = Color(c.r / SKIN_MEAN.r, c.g / SKIN_MEAN.g, c.b / SKIN_MEAN.b)
	m.albedo_texture = load("res://assets/generated/rider/skin_color.jpg")
	m.normal_enabled = true
	m.normal_texture = load("res://assets/generated/rider/skin_normal.png")
	m.normal_scale = 0.6
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func _brows(hair: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/generated/rider/brows.png")
	m.albedo_color = hair.darkened(0.2)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.4
	m.roughness = 0.8
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Maps the app's head (where its helmet and glasses are modelled) onto the racer's.
static func _head_fit() -> Transform3D:
	var app_up := (Vector3.UP - APP_FACE.normalized() * APP_FACE.normalized().y).normalized()
	var app := Basis(app_up.cross(APP_FACE.normalized()), app_up, APP_FACE.normalized())
	var up := HEAD_UP.normalized()
	var face := (Vector3.FORWARD - up * up.dot(Vector3.FORWARD)).normalized()
	var own := Basis(up.cross(face), up, face)
	var turn := own * app.inverse()
	return Transform3D(Basis.IDENTITY, HEAD) * Transform3D(turn.scaled(Vector3.ONE * HEAD_SCALE), Vector3.ZERO) \
		* Transform3D(Basis.IDENTITY, -APP_HEAD)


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
