# Another rider dissolves, bike and all, as the camera comes within 2.5 m of them, gone by 1.5 m, as Zwift's do, so
# one passing between the chase camera and yours never fills the screen. Your own rider gets none.
class_name CameraFade
extends Node

const NEAR := 1.5
const FAR := 2.5
# Measured to the middle of the body, a metre above the road, so the rider fades as one.
const BODY := Vector3(0, 0.9, 0)

var body: Node3D
var camera: Camera3D
var meshes: Array[MeshInstance3D] = []
# The rider's standard materials, copied to dither out by their alpha (the shader ones read rider_opacity).
var standard: Array[BaseMaterial3D] = []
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
					copy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
					copies[material] = copy
					standard.append(copy)
				mi.set_surface_override_material(i, copies[material])


func _process(_delta: float) -> void:
	var distance := (body.global_position + BODY).distance_to(camera.global_position)
	# In the dither's sixteen steps, so the materials change only when the pattern does.
	var shown := roundf(smoothstep(NEAR, FAR, distance) * 16.0) / 16.0
	if shown == opacity:
		return
	opacity = shown
	for mi in meshes:
		mi.set_instance_shader_parameter("rider_opacity", shown)
	for m in standard:
		m.albedo_color.a = shown
