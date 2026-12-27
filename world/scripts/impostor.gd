class_name Impostor
extends Node
# Far trees as two crossed cards carrying pictures of the tree itself, taken once at startup: its colour and its
# surfaces' normals, so the cards are lit by the hour like the trees they stand in for. A distant forest of leaf cards is
# mostly overdraw; two cards a tree is not.

## Pictures are this many pixels tall.
const HEIGHT := 512
## Frames to wait before the pictures are read back into mipmapped textures.
const SETTLE := 3

var pending: Array = []
var frames := 0


## A mesh of two crossed cards standing where `mesh` stands, its pictures filled in over the next few frames.
func make(mesh: Mesh) -> Mesh:
	var box := mesh.get_aabb()
	var centre := box.get_center()
	var width := maxf(box.size.x, box.size.z) * 1.04
	var tall := box.size.y * 1.02
	var pixels := Vector2i(clampi(ceili(HEIGHT * width / tall), 64, HEIGHT * 2), HEIGHT)
	var out := ArrayMesh.new()
	# The cards standing in for the near trees' shadows never give way to the full models.
	var shade := ArrayMesh.new()
	out.set_meta("shade", shade)
	# From +z the picture's left is -x; from +x its left is +z.
	for view in [[Vector3.BACK, Vector3.RIGHT], [Vector3.RIGHT, Vector3.FORWARD]]:
		var toward: Vector3 = view[0]
		var across: Vector3 = view[1]
		var colour := _viewport(mesh, centre, toward, tall, pixels, 1)
		var normal := _viewport(mesh, centre, toward, tall, pixels, 2)
		var shadow := ShaderMaterial.new()
		shadow.shader = preload("res://shaders/impostor.gdshader")
		shadow.set_shader_parameter("picture", colour.get_texture())
		shadow.set_shader_parameter("normals", normal.get_texture())
		var material: ShaderMaterial = shadow.duplicate()
		material.set_shader_parameter("lod_from", Look.LOD_DISTANCE)
		material.set_shader_parameter("lod_band", Look.LOD_MARGIN)
		pending.append([colour, normal, material, shadow])
		var lo := centre - across * width / 2 - Vector3(0, tall / 2, 0)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var corners := [lo, lo + across * width, lo + across * width + Vector3(0, tall, 0), lo + Vector3(0, tall, 0)]
		var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		for i in [0, 1, 2, 0, 2, 3]:
			st.set_normal(toward)
			st.set_uv(uvs[i])
			st.add_vertex(corners[i])
		st.commit(out)
		out.surface_set_material(out.get_surface_count() - 1, material)
		shade.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out.surface_get_arrays(out.get_surface_count() - 1))
		shade.surface_set_material(shade.get_surface_count() - 1, shadow)
	return out


## A picture of `mesh` from `toward`, in an unlit black world: its colour (`bake` 1) or its normals (2).
func _viewport(mesh: Mesh, centre: Vector3, toward: Vector3, tall: float, pixels: Vector2i, bake: int) -> SubViewport:
	var port := SubViewport.new()
	port.size = pixels
	port.transparent_bg = true
	port.own_world_3d = true
	port.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(port)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.BLACK
	env.ambient_light_energy = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = tall
	camera.environment = env
	port.add_child(camera)
	camera.look_at_from_position(centre + toward * 80.0, centre, Vector3.UP)
	var tree := MeshInstance3D.new()
	tree.mesh = mesh
	# Photographed in full, whatever the distance.
	for i in mesh.get_surface_count():
		var material := mesh.surface_get_material(i) as ShaderMaterial
		if material:
			var full: ShaderMaterial = material.duplicate()
			full.set_shader_parameter("lod_from", 0.0)
			full.set_shader_parameter("lod_to", 0.0)
			full.set_shader_parameter("bake", bake)
			full.set_shader_parameter("sway", 0.0)
			tree.set_surface_override_material(i, full)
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
		var colour := _read(item[0])
		var normal := _read(item[1])
		for material: ShaderMaterial in [item[2], item[3]]:
			material.set_shader_parameter("picture", colour)
			material.set_shader_parameter("normals", normal)
		item[0].queue_free()
		item[1].queue_free()
	pending.clear()


## Edges bled past the cut-out (normals too, so mipmaps don't pull them toward black).
func _read(port: SubViewport) -> ImageTexture:
	var image := port.get_texture().get_image()
	image.fix_alpha_edges()
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
