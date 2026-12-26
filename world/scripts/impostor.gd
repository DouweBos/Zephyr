class_name Impostor
extends Node
# Far trees as two crossed cards carrying pictures of the tree itself, taken once at startup in the world's own sun
# and sky: a distant forest of leaf cards is mostly overdraw, two cards a tree is not.

## Pictures are this many pixels tall; the bake's exposure keeps the sunlit leaves under white, undone when drawn.
const HEIGHT := 512
const EXPOSURE := 0.5
## Frames to wait before the pictures are read back into mipmapped textures.
const SETTLE := 3

var sun: DirectionalLight3D
var sky: Sky
var pending: Array = []
var frames := 0


func _init(light: DirectionalLight3D, from_sky: Sky) -> void:
	sun = light
	sky = from_sky


## A mesh of two crossed cards standing where `mesh` stands, its pictures filled in over the next few frames.
func make(mesh: Mesh) -> Mesh:
	var box := mesh.get_aabb()
	var centre := box.get_center()
	var width := maxf(box.size.x, box.size.z) * 1.04
	var tall := box.size.y * 1.02
	var pixels := Vector2i(clampi(ceili(HEIGHT * width / tall), 64, HEIGHT * 2), HEIGHT)
	var out := ArrayMesh.new()
	# From +z the picture's left is -x; from +x its left is +z.
	for view in [[Vector3.BACK, Vector3.RIGHT], [Vector3.RIGHT, Vector3.FORWARD]]:
		var toward: Vector3 = view[0]
		var across: Vector3 = view[1]
		var port := _viewport(mesh, centre, toward, tall, pixels)
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/impostor.gdshader")
		material.set_shader_parameter("picture", port.get_texture())
		material.set_shader_parameter("gain", 1.0 / EXPOSURE)
		pending.append([port, material])
		var lo := centre - across * width / 2 - Vector3(0, tall / 2, 0)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var corners := [lo, lo + across * width, lo + across * width + Vector3(0, tall, 0), lo + Vector3(0, tall, 0)]
		var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		for i in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_uv(uvs[i])
			st.add_vertex(corners[i])
		st.commit(out)
		out.surface_set_material(out.get_surface_count() - 1, material)
	return out


func _viewport(mesh: Mesh, centre: Vector3, toward: Vector3, tall: float, pixels: Vector2i) -> SubViewport:
	var port := SubViewport.new()
	port.size = pixels
	port.transparent_bg = true
	port.own_world_3d = true
	port.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(port)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = EXPOSURE
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = tall
	camera.environment = env
	port.add_child(camera)
	camera.look_at_from_position(centre + toward * 80.0, centre, Vector3.UP)
	var light := DirectionalLight3D.new()
	light.light_color = sun.light_color
	light.light_energy = sun.light_energy
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 120.0
	port.add_child(light)
	light.global_transform = sun.global_transform
	var tree := MeshInstance3D.new()
	tree.mesh = mesh
	port.add_child(tree)
	return port


## Once drawn, each picture is read back with its edges bled and mipmaps made, so far trees don't shimmer.
func _process(_delta: float) -> void:
	if pending.is_empty():
		return
	frames += 1
	if frames < SETTLE:
		return
	for item in pending:
		var port: SubViewport = item[0]
		var image := port.get_texture().get_image()
		image.fix_alpha_edges()
		image.generate_mipmaps()
		item[1].set_shader_parameter("picture", ImageTexture.create_from_image(image))
		port.queue_free()
	pending.clear()
