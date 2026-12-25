# A stretch of Aeolia's road built in place, to judge the look before the ride link feeds real tiles.
# Run: Godot --path world res://scenes/test_road.tscn -- --shot=<png>
extends Node3D

const PH := Look.PH

var shot_path := ""
var frames := 0
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	rng.seed = 7
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shot_path = arg.substr(7)
	Look.environment(self)
	Look.sun(self)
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










func _road() -> MeshInstance3D:
	# Half the cross-section, centre to verge: (metres across, height).
	var profile := [Vector2(0, 0), Vector2(4.53, 0), Vector2(4.55, 0.1), Vector2(4.82, 0.1), Vector2(4.85, 0.07),
		Vector2(6.88, 0.07), Vector2(7.3, -0.3)]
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
	mi.material_override = Look.road_material()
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
			st.set_uv(Vector2(minf(99.0, absf(x - centre_x(z))), 0))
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
	mi.material_override = Look.terrain_material()
	return mi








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
		broadleaf.append(Look.tree(gen + "broadleaf_%d.glb" % v, "jolcham_oak_bark_01", Color(0.62, 0.8, 0.42)))
	var poplars: Array[Mesh] = []
	for v in 2:
		poplars.append(Look.tree(gen + "poplar_%d.glb" % v, "bark_willow", Color(0.6, 0.78, 0.4)))
	var shrubs: Array[Mesh] = []
	for v in 2:
		shrubs.append(Look.tree(gen + "shrub_%d.glb" % v, "jolcham_oak_bark_01", Color(0.55, 0.72, 0.36)))
	var rocks := Look.meshes(PH + "models/rock_moss_set_01/rock_moss_set_01_1k.gltf")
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
	for m in Look.meshes(PH + "models/grass_medium_02/grass_medium_02_1k.gltf").slice(2):
		clumps.append(Look.foliage(m, Color(0.62, 0.78, 0.4), 0.06, 0.4))
	var flowers: Array[Mesh] = []
	for m in Look.meshes(PH + "models/celandine_01/celandine_01_1k.gltf"):
		flowers.append(Look.foliage(m, Color(1, 1, 1), 0.04, 0.25))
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
		getLook.tree().quit()
