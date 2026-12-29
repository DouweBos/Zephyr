# Another rider dissolves, bike and all, as the camera comes within 2.5 m of them, gone by 1.5 m, as Zwift's do, so
# one passing between the chase camera and yours never fills the screen. Your own rider gets none. From the rider's
# eye the wheel ahead stays in sight: they fade only within a metre. From the chase camera, a rider standing in the line
# between it and yours (riding your wheel) fades too, so you're never hidden.
class_name CameraFade
extends Node

const NEAR := 1.5
const FAR := 2.5
const EYE_NEAR := 0.5
const EYE_FAR := 1.0
## Set by world_view while the ride is seen through the rider's eye.
static var from_eye := false
## Set by world_view while the ride is seen through the chase camera, with your rider's body each frame.
static var from_chase := true
static var you := Vector3.INF
## How close to the line from the chase camera to your body a rider fades out, and is gone.
const LINE_FAR := 0.95
const LINE_NEAR := 0.55
# Measured to the middle of the body, a metre above the road, so the rider fades as one.
const BODY := Vector3(0, 0.9, 0)

var body: Node3D
var camera: Camera3D
var meshes: Array[MeshInstance3D] = []
# The rider's standard materials, copied to blend out by their alpha (the shader ones read rider_opacity), and where
# each copy goes: [mesh, surface, original, copy]. Alpha hashing them would sparkle; blending only while fading keeps
# the opaque rider in the opaque pass.
var standard: Array[BaseMaterial3D] = []
var swaps: Array = []
var opacity := 1.0


func _init(pieces: Array[MeshInstance3D], eye: Camera3D) -> void:
	body = pieces[0]
	camera = eye
	var copies := {}
	for piece in pieces:
		meshes.append(piece)
		for mi: MeshInstance3D in piece.find_children("*", "MeshInstance3D", true, false):
			meshes.append(mi)
	for mi in meshes:
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var material := mi.get_active_material(i)
			if material is BaseMaterial3D:
				if not copies.has(material):
					var copy: BaseMaterial3D = material.duplicate()
					copy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
					copies[material] = copy
					standard.append(copy)
				swaps.append([mi, i, mi.get_surface_override_material(i), copies[material]])


func _process(_delta: float) -> void:
	var distance := (body.global_position + BODY).distance_to(camera.global_position)
	# In 1/64 steps: finer than the eye sees through TAA, coarse enough not to touch every mesh every frame.
	var near := smoothstep(EYE_NEAR, EYE_FAR, distance) if from_eye else smoothstep(NEAR, FAR, distance)
	if from_chase and you.is_finite():
		near = minf(near, _off_line(body.global_position + BODY))
	var shown := roundf(near * 64.0) / 64.0
	if shown == opacity:
		return
	opacity = shown
	for mi in meshes:
		mi.set_instance_shader_parameter("rider_opacity", shown)
	for m in standard:
		m.albedo_color.a = shown
	for swap: Array in swaps:
		swap[0].set_surface_override_material(swap[1], swap[2] if shown >= 1.0 else swap[3])


## 1 well off the chase camera's line to your rider, 0 standing in it between the two.
func _off_line(p: Vector3) -> float:
	var a := camera.global_position
	var ab := you + BODY - a
	var t := (p - a).dot(ab) / maxf(ab.length_squared(), 1e-4)
	if t <= 0.0 or t >= 0.95:
		return 1.0
	return smoothstep(LINE_NEAR, LINE_FAR, (a + ab * t).distance_to(p))
