# Another rider dissolves, bike and all, as the camera comes within 2.5 m of them, gone by 1.5 m, as Zwift's do, so
# one passing between the chase camera and yours never fills the screen. Your own rider gets none. From the rider's
# eye the wheel ahead stays in sight: they fade only within a metre.
class_name CameraFade
extends Node

const NEAR := 1.5
const FAR := 2.5
const EYE_NEAR := 0.5
const EYE_FAR := 1.0
## Set by world_view while the ride is seen through the rider's eye.
static var from_eye := false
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
	var shown := roundf((smoothstep(EYE_NEAR, EYE_FAR, distance) if from_eye else smoothstep(NEAR, FAR, distance)) * 64.0) / 64.0
	if shown == opacity:
		return
	opacity = shown
	for mi in meshes:
		mi.set_instance_shader_parameter("rider_opacity", shown)
	for m in standard:
		m.albedo_color.a = shown
	for swap: Array in swaps:
		swap[0].set_surface_override_material(swap[1], swap[2] if shown >= 1.0 else swap[3])
