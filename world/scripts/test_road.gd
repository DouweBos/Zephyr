# A stretch of Aeolia's road built in place, to judge the look before the ride link feeds real tiles.
# Run: Godot --path world res://scenes/test_road.tscn -- --shot=<png>
extends Node3D

const PH := "res://assets/polyhaven/"
const SUN_U := 0.6002
const SUN_ELEVATION := 19.12
# Turns the sky (and the sun with it) so the light comes from behind the rider's left shoulder.
const SKY_TURN := 0.5

var shot_path := ""
var frames := 0
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	rng.seed = 7
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shot_path = arg.substr(7)
	_environment()
	_sun()
	add_child(_road())
	add_child(_terrain())
	_trees()
	_grass()
	_camera()


# The road's centreline: a gentle S through rolling ground.
func centre_x(z: float) -> float:
	return 18.0 * sin(z / 140.0)


func road_height(z: float) -> float:
	return 3.0 * sin(z / 90.0)


func _environment() -> void:
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load("res://shaders/sky.gdshader")
	sky_material.set_shader_parameter("panorama", load(PH + "hdri/qwantani_late_afternoon_puresky_4k.hdr"))
	sky_material.set_shader_parameter("exposure", 0.7)
	sky_material.set_shader_parameter("turn", SKY_TURN)
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_512
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.0
	env.ssil_enabled = true
	env.sdfgi_enabled = true
	env.sdfgi_use_occlusion = true
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.05
	env.fog_enabled = true
	env.fog_density = 0.0005
	env.fog_sky_affect = 0.3
	env.fog_aerial_perspective = 0.5
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.05
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)


func sun_direction() -> Vector3:
	var a := (SUN_U - 0.5 - SKY_TURN) * TAU
	var e := deg_to_rad(SUN_ELEVATION)
	return Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))


func _sun() -> void:
	var sun := DirectionalLight3D.new()
	sun.light_energy = 2.6
	sun.light_color = Color(1.0, 0.9, 0.78)
	sun.light_angular_distance = 0.6
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 220.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, -sun_direction(), Vector3.UP)


func _textured(shader_path: String, maps: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(shader_path)
	for key in maps:
		m.set_shader_parameter(key, load(PH + "textures/" + maps[key]))
	return m


func _road() -> MeshInstance3D:
	# Half the cross-section, centre to verge: (metres across, height).
	var profile := [Vector2(0, 0), Vector2(4.5, 0), Vector2(4.52, 0.12), Vector2(4.9, 0.12), Vector2(4.92, 0.1),
		Vector2(6.95, 0.1), Vector2(7.8, -0.2)]
	var section: Array[Vector2] = []
	for i in range(profile.size() - 1, 0, -1):
		section.append(Vector2(-profile[i].x, profile[i].y))
	section.append_array(profile)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var along := 0.0
	var rows := 0
	for zi in range(-400, 401):
		var z := float(zi)
		var tangent := Vector3(centre_x(z + 0.5) - centre_x(z - 0.5), 0, 1).normalized()
		var side := Vector3(tangent.z, 0, -tangent.x)
		if zi > -400:
			along += Vector2(centre_x(z) - centre_x(z - 1), 1).length()
		for s in section:
			var p := Vector3(centre_x(z), road_height(z), z) + side * s.x + Vector3(0, s.y, 0)
			st.set_uv(Vector2(s.x, along))
			st.add_vertex(p)
		rows += 1
	var n := section.size()
	for r in range(rows - 1):
		for k in range(n - 1):
			var a := r * n + k
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + n)
			st.add_index(a + 1)
			st.add_index(a + n + 1)
			st.add_index(a + n)
	st.generate_normals()
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _textured("res://shaders/road.gdshader", {
		"asphalt_albedo": "asphalt_02/asphalt_02_diff_2k.jpg",
		"asphalt_normal": "asphalt_02/asphalt_02_nor_gl_2k.jpg",
		"asphalt_rough": "asphalt_02/asphalt_02_rough_2k.jpg",
		"pavers_albedo": "red_brick_floor/red_brick_floor_diff_2k.jpg",
		"pavers_normal": "red_brick_floor/red_brick_floor_nor_gl_2k.jpg",
		"pavers_rough": "red_brick_floor/red_brick_floor_rough_2k.jpg",
		"concrete_albedo": "concrete_floor_02/concrete_floor_02_diff_1k.jpg",
		"concrete_normal": "concrete_floor_02/concrete_floor_02_nor_gl_1k.jpg",
	})
	return mi


func hills(x: float, z: float) -> float:
	return 6.0 * sin(x / 61.0) * cos(z / 77.0) + 3.0 * sin((x + z) / 33.0)


func terrain_height(x: float, z: float) -> float:
	var d := absf(x - centre_x(z))
	var t := smoothstep(7.6, 26.0, d)
	return lerpf(road_height(z) - 0.25, road_height(z) + hills(x, z), t)


func _terrain() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 2.0
	var nx := 300
	var nz := 400
	for j in range(nz + 1):
		for i in range(nx + 1):
			var x := -300.0 + i * step
			var z := -400.0 + j * step
			st.set_uv(Vector2(x, z))
			st.set_uv2(Vector2(absf(x - centre_x(z)), 0))
			st.add_vertex(Vector3(x, terrain_height(x, z), z))
	for j in range(nz):
		for i in range(nx):
			var a := j * (nx + 1) + i
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + nx + 1)
			st.add_index(a + 1)
			st.add_index(a + nx + 2)
			st.add_index(a + nx + 1)
	st.generate_normals()
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _textured("res://shaders/terrain.gdshader", {
		"grass_albedo": "leafy_grass/leafy_grass_diff_2k.jpg",
		"grass_normal": "leafy_grass/leafy_grass_nor_gl_2k.jpg",
		"meadow_albedo": "sparse_grass/sparse_grass_diff_2k.jpg",
		"dirt_albedo": "forrest_ground_01/forrest_ground_01_diff_2k.jpg",
		"dirt_normal": "forrest_ground_01/forrest_ground_01_nor_gl_2k.jpg",
	})
	return mi


func _meshes(path: String) -> Array[Mesh]:
	var scene: Node = (load(path) as PackedScene).instantiate()
	var out: Array[Mesh] = []
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		out.append((node as MeshInstance3D).mesh)
	scene.free()
	return out


## Swaps a photoscanned plant's blended materials for the opaque foliage shader, tinted and swaying.
func _foliage(mesh: Mesh, tint: Color, sway: float, sway_height: float, only_named := "") -> Mesh:
	for i in mesh.get_surface_count():
		var source := mesh.surface_get_material(i) as BaseMaterial3D
		if source == null or (only_named != "" and not source.resource_name.contains(only_named)):
			continue
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/foliage.gdshader")
		m.set_shader_parameter("albedo_tex", source.albedo_texture)
		m.set_shader_parameter("normal_tex", source.normal_texture)
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("sway", sway)
		m.set_shader_parameter("sway_height", sway_height)
		mesh.surface_set_material(i, m)
	return mesh


## A generated tree's mesh with Zephyr World's bark and leaf materials, by the surfaces' material names.
func _tree(path: String, bark: String, tint: Color) -> Mesh:
	var mesh: Mesh = _meshes(path)[0]
	for i in mesh.get_surface_count():
		var name := mesh.surface_get_material(i).resource_name
		if name.begins_with("bark"):
			var m := StandardMaterial3D.new()
			m.albedo_texture = load(PH + "textures/%s/%s_diff_2k.jpg" % [bark, bark])
			m.normal_enabled = true
			m.normal_texture = load(PH + "textures/%s/%s_nor_gl_2k.jpg" % [bark, bark])
			m.roughness_texture = load(PH + "textures/%s/%s_rough_2k.jpg" % [bark, bark])
			mesh.surface_set_material(i, m)
		else:
			var m := ShaderMaterial.new()
			m.shader = load("res://shaders/foliage.gdshader")
			m.set_shader_parameter("albedo_tex", load("res://assets/generated/foliage/broadleaf_color.png"))
			m.set_shader_parameter("normal_tex", load("res://assets/generated/foliage/broadleaf_normal.png"))
			m.set_shader_parameter("tint", tint)
			m.set_shader_parameter("alpha_cut", 0.45)
			m.set_shader_parameter("sway", 0.06)
			m.set_shader_parameter("sway_height", 12.0)
			m.set_shader_parameter("translucency", 0.6)
			mesh.surface_set_material(i, m)
	return mesh


func _place(mesh: Mesh, at: Vector3, scale: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)
	mi.position = at
	mi.rotation.y = rng.randf() * TAU
	mi.scale = Vector3.ONE * scale


func _trees() -> void:
	var gen := "res://assets/generated/trees/"
	var broadleaf: Array[Mesh] = []
	for v in 3:
		broadleaf.append(_tree(gen + "broadleaf_%d.glb" % v, "jolcham_oak_bark_01", Color(0.62, 0.8, 0.42)))
	var poplars: Array[Mesh] = []
	for v in 2:
		poplars.append(_tree(gen + "poplar_%d.glb" % v, "bark_willow", Color(0.6, 0.78, 0.4)))
	var shrubs: Array[Mesh] = []
	for v in 2:
		shrubs.append(_tree(gen + "shrub_%d.glb" % v, "jolcham_oak_bark_01", Color(0.55, 0.72, 0.36)))
	var rocks := _meshes(PH + "models/rock_moss_set_01/rock_moss_set_01_1k.gltf")
	var z := -300.0
	while z < 40.0:
		var row_of_poplars := z < -150.0
		for side: float in [-1.0, 1.0]:
			var d := rng.randf_range(11.0, 15.0) if not row_of_poplars else 10.5
			var x := centre_x(z) + side * d
			var at := Vector3(x, terrain_height(x, z) - 0.1, z + rng.randf_range(-3, 3))
			if row_of_poplars:
				_place(poplars[rng.randi() % 2], at, rng.randf_range(0.9, 1.1))
			else:
				_place(broadleaf[rng.randi() % 3], at, rng.randf_range(0.85, 1.15))
			for k in rng.randi_range(0, 3):
				var sx := centre_x(z) + side * (d + rng.randf_range(-2, 7))
				var sz := z + rng.randf_range(-6, 10)
				_place(shrubs[rng.randi() % 2], Vector3(sx, terrain_height(sx, sz), sz), rng.randf_range(0.8, 1.4))
		z += rng.randf_range(9, 13) if row_of_poplars else rng.randf_range(16, 26)
	for k in 14:
		var rz := rng.randf_range(-250, 20)
		var rx := centre_x(rz) + (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(16, 40)
		_place(rocks[rng.randi() % rocks.size()], Vector3(rx, terrain_height(rx, rz) - 0.4, rz), rng.randf_range(0.6, 1.2))


func _grass() -> void:
	var clumps: Array[Mesh] = []
	for m in _meshes(PH + "models/grass_medium_02/grass_medium_02_1k.gltf").slice(2):
		clumps.append(_foliage(m, Color(0.62, 0.78, 0.4), 0.06, 0.4))
	var flowers: Array[Mesh] = []
	for m in _meshes(PH + "models/celandine_01/celandine_01_1k.gltf"):
		flowers.append(_foliage(m, Color(1, 1, 1), 0.04, 0.25))
	for set in [[clumps, 22000, 2.0, 3.2], [flowers, 1500, 1.4, 2.0]]:
		var meshes: Array = set[0]
		for m in meshes:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = m
			var count: int = set[1] / meshes.size()
			mm.instance_count = count
			for i in count:
				var z := rng.randf_range(-140.0, 12.0)
				var side := 1.0 if rng.randf() < 0.5 else -1.0
				var x := centre_x(z) + side * (7.3 + pow(rng.randf(), 2.2) * 30.0)
				var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(set[2], set[3]))
				mm.set_instance_transform(i, Transform3D(basis, Vector3(x, terrain_height(x, z) - 0.03, z)))
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mmi)


func _camera() -> void:
	var cam := Camera3D.new()
	cam.fov = 62.0
	cam.far = 3000.0
	add_child(cam)
	var z0 := 8.0
	var from := Vector3(centre_x(z0) + 3.3, road_height(z0) + 1.9, z0)
	var to := Vector3(centre_x(z0 - 30.0) + 3.0, road_height(z0 - 30.0) + 0.9, z0 - 30.0)
	cam.look_at_from_position(from, to, Vector3.UP)
	cam.current = true


func _process(_delta: float) -> void:
	frames += 1
	if shot_path != "" and frames == 120:
		get_viewport().get_texture().get_image().save_png(shot_path)
		get_tree().quit()
