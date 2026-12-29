class_name Clumps
extends RefCounted
# Grass clumps and shrubs built from make_foliage_cards.py's cards: a clump is a few drawn tufts crossed at its root, a
# shrub a dome of soft leaf masses lit as one crown, so both read as clean colour masses rather than photoscanned leaves.


## `count` grass clumps, each a fan of tuft cards about half a metre across and half a metre tall at size 1.
static func grass(count: int, tint: Color) -> Array[Mesh]:
	var material := _material("tuft", tint, false)
	material.set_shader_parameter("sway", 0.05)
	material.set_shader_parameter("sway_height", 0.4)
	material.set_shader_parameter("alpha_cut", 0.4)
	var out: Array[Mesh] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in count:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var cards := 4 + k % 2
		for i in cards:
			var angle := PI * i / cards + rng.randf_range(-0.2, 0.2)
			var facing := Vector3(cos(angle), 0, sin(angle))
			var width := rng.randf_range(0.38, 0.52)
			var tall := rng.randf_range(0.4, 0.58)
			var lean := facing.cross(Vector3.UP) * rng.randf_range(-0.08, 0.08)
			_card(st, Vector3(rng.randf_range(-0.06, 0.06), 0, rng.randf_range(-0.06, 0.06)), facing, Vector3.UP + lean,
				width, tall, rng.randi() % 2, Color.WHITE)
		st.generate_tangents()
		var mesh := st.commit()
		mesh.surface_set_material(0, material)
		out.append(mesh)
	return out


## `count` shrubs, each a dome of leaf-mass cards about 1.5 m across and a metre tall at size 1.
static func shrubs(count: int, tint: Color) -> Array[Mesh]:
	var material := _material("broadleaf", tint, true)
	material.set_shader_parameter("sway", 0.04)
	material.set_shader_parameter("sway_height", 1.0)
	material.set_shader_parameter("alpha_cut", 0.45)
	material.set_shader_parameter("translucency", 0.5)
	var out: Array[Mesh] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for k in count:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var radii := Vector3(rng.randf_range(0.65, 0.85), rng.randf_range(0.45, 0.6), rng.randf_range(0.65, 0.85))
		var middle := Vector3(0, radii.y + 0.05, 0)
		for i in 34:
			# Fibonacci points on the dome's upper part, each card a little inside it facing out.
			var t := (i + 0.5) / 34.0
			var y := lerpf(1.0, -0.35, t)
			var ring := sqrt(1.0 - y * y)
			var a := i * 2.39996 + rng.randf_range(-0.3, 0.3)
			var dir := Vector3(cos(a) * ring, y, sin(a) * ring)
			var depth := rng.randf_range(0.55, 1.0)
			var at := middle + dir * radii * depth
			var facing := (dir + Vector3(rng.randf_range(-0.3, 0.3), 0.2, rng.randf_range(-0.3, 0.3))).normalized()
			var up := Vector3.UP if absf(facing.y) < 0.9 else Vector3.BACK
			var size := rng.randf_range(0.55, 0.8)
			# r: depth into the crown, g: its own shade, b: how far out (the shader's crown inputs).
			_card(st, at - up * size * 0.5, facing, up, size, size, rng.randi() % 2, Color(depth, rng.randf(), depth * depth))
		st.generate_tangents()
		var mesh := st.commit()
		mesh.surface_set_material(0, material)
		out.append(mesh)
	return out


static func _material(card: String, tint: Color, crown: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/foliage.gdshader")
	m.set_shader_parameter("albedo_tex", load(Look.GEN + "foliage/%s_color.webp" % card))
	m.set_shader_parameter("normal_tex", load(Look.GEN + "foliage/%s_normal.webp" % card))
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("crown_cards", crown)
	return m


## A card rising from `root` along `up`, facing `facing`, on half `half` of its two-spray atlas.
static func _card(st: SurfaceTool, root: Vector3, facing: Vector3, up: Vector3, width: float, tall: float, half: int,
		colour: Color) -> void:
	var across := up.cross(facing).normalized() * width * 0.5
	var rise := (up - facing * up.dot(facing)).normalized() * tall
	var u0 := 0.5 * half
	var corners := [[root - across, Vector2(u0, 1.0)], [root + across, Vector2(u0 + 0.5, 1.0)],
		[root + across + rise, Vector2(u0 + 0.5, 0.0)], [root - across + rise, Vector2(u0, 0.0)]]
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_color(colour)
		st.set_normal(facing)
		st.set_uv(corners[i][1])
		st.add_vertex(corners[i][0])
