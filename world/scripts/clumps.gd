class_name Clumps
extends RefCounted
# Shrubs built from make_foliage_cards.py's cards: a dome of soft leaf masses lit as one crown, so they read as clean
# colour masses rather than photoscanned leaves. Grass is Blades'.


## `count` shrubs, each a dome of leaf-mass cards about 1.5 m across and a metre tall at size 1.
static func shrubs(count: int, tint: Color) -> Array[Mesh]:
	var material := _material("broadleaf", tint, true)
	material.set_shader_parameter("sway", 0.04)
	material.set_shader_parameter("sway_height", 1.0)
	material.set_shader_parameter("alpha_cut", 0.45)
	material.set_shader_parameter("translucency", 0.5)
	material.set_shader_parameter("shrub", true)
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


## `count` pollard willows, as they stand along the polder's ditches: a stout trunk about 2 m tall swelling into a
## knuckle, crowned by a ball of upright shoots about 2.6 m across (leaf-mass cards lit as one crown).
static func pollards(count: int, tint: Color) -> Array[Mesh]:
	var leaves := _material("broadleaf", tint, true)
	leaves.set_shader_parameter("sway", 0.05)
	# The crown's middle (0.6 of this) sits in the head, about 3 m up.
	leaves.set_shader_parameter("sway_height", 5.0)
	leaves.set_shader_parameter("alpha_cut", 0.45)
	leaves.set_shader_parameter("translucency", 0.5)
	leaves.set_shader_parameter("shrub", true)
	var bark := ShaderMaterial.new()
	bark.shader = load("res://shaders/bark.gdshader")
	var base := Look.PH + "textures/bark_willow/bark_willow_"
	bark.set_shader_parameter("albedo_tex", Stylized.soft("bark_willow"))
	bark.set_shader_parameter("normal_tex", load(base + "nor_gl_2k.jpg"))
	bark.set_shader_parameter("roughness_tex", load(base + "rough_2k.jpg"))
	var out: Array[Mesh] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 37
	for k in count:
		var tall := rng.randf_range(1.8, 2.3)
		var lean := Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.15, 0.15))
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var head := Vector3(0, tall + 0.85, 0) + lean
		for i in 46:
			# Fibonacci points round the head, the shoots standing up and out.
			var t := (i + 0.5) / 46.0
			var y := lerpf(1.0, -0.5, t)
			var ring := sqrt(1.0 - y * y)
			var a := i * 2.39996 + rng.randf_range(-0.3, 0.3)
			var dir := Vector3(cos(a) * ring, y, sin(a) * ring)
			var depth := rng.randf_range(0.55, 1.0)
			var at := head + dir * Vector3(1.25, 0.85, 1.25) * depth
			var facing := (dir + Vector3(rng.randf_range(-0.3, 0.3), 0.15, rng.randf_range(-0.3, 0.3))).normalized()
			var up := (Vector3.UP + dir * 0.35).normalized()
			if absf(facing.dot(up)) > 0.9:
				up = Vector3.BACK
			var size := rng.randf_range(0.55, 0.75)
			_card(st, at - up * size * 0.6, facing, up, size * 0.8, size * 1.3, rng.randi() % 2, Color(depth, rng.randf(), depth * depth))
		st.generate_tangents()
		var mesh := st.commit()
		mesh.surface_set_material(0, leaves)
		_trunk(mesh, bark, tall, lean, rng)
		out.append(mesh)
	return out


## A pollard's trunk: a tapered, slightly leaning column swelling into a knuckle at the top where the shoots spring.
static func _trunk(mesh: ArrayMesh, material: Material, tall: float, lean: Vector3, rng: RandomNumberGenerator) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 9
	var rings := [[0.0, 0.26], [0.5, 0.21], [tall * 0.7, 0.2], [tall, 0.3], [tall + 0.25, 0.4], [tall + 0.5, 0.28]]
	var wobble: Array[float] = []
	for i in sides:
		wobble.append(rng.randf_range(0.85, 1.15))
	for r in rings.size() - 1:
		for i in sides:
			var quad := [[i, r], [i + 1, r], [i + 1, r + 1], [i, r + 1]]
			for c in [0, 2, 1, 0, 3, 2]:
				var q: Array = quad[c]
				var ring: Array = rings[q[1]]
				var a := TAU * float(q[0]) / sides
				var radius: float = ring[1] * wobble[q[0] % sides]
				var dir := Vector3(cos(a), 0, sin(a))
				var y: float = ring[0]
				st.set_color(Color(lerpf(0.7, 1.0, y / (tall + 0.5)), 1, 1))
				st.set_normal(dir)
				st.set_uv(Vector2(float(q[0]) / sides * 1.5, y * 0.8))
				st.add_vertex(dir * radius + Vector3(0, y, 0) + lean * (y / tall))
	st.generate_tangents()
	st.commit(mesh)
	mesh.surface_set_material(1, material)


## Length, height and width of a clipped hedge's segment at size 1, in metres; segments overlap a little either end.
const HEDGE := Vector3(2.4, 1.35, 0.95)


## `count` segments of clipped hedgerow, laid end to end along x: a flat-topped box of leaf-mass cards with a darker
## solid core, so a run reads as one continuous trimmed hedge with a straight top and a leafy face. Segment k is in
## `tints[k % tints.size()]`, one per hedge species, so a run can keep its species while its segments vary.
static func hedges(count: int, tints: Array[Color]) -> Array[Mesh]:
	var materials: Array[ShaderMaterial] = []
	var cores: Array[ShaderMaterial] = []
	for tint in tints:
		var material := _material("broadleaf", tint, true)
		material.set_shader_parameter("sway", 0.015)
		material.set_shader_parameter("sway_height", HEDGE.y)
		material.set_shader_parameter("alpha_cut", 0.45)
		material.set_shader_parameter("translucency", 0.5)
		material.set_shader_parameter("box", HEDGE * 0.5)
		var core_material := material.duplicate() as ShaderMaterial
		core_material.set_shader_parameter("solid", true)
		materials.append(material)
		cores.append(core_material)
	var half := HEDGE * 0.5
	var out: Array[Mesh] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	for k in count:
		var material := materials[k % tints.size()]
		var core_material := cores[k % tints.size()]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var reach := half.x + 0.2
		# The two faces, then the top's outer rows leaning out over them, and a few lying flat along the middle.
		for side in [-1.0, 1.0]:
			for i in 6:
				for j in 3:
					var x := lerpf(-reach, reach, (i + rng.randf_range(0.2, 0.8)) / 6.0)
					var y := lerpf(0.1, HEDGE.y - 0.45, (j + rng.randf_range(0.3, 0.7)) / 3.0)
					var depth := rng.randf_range(0.82, 1.0)
					var facing := Vector3(rng.randf_range(-0.25, 0.25), rng.randf_range(-0.05, 0.2), side).normalized()
					var size := rng.randf_range(0.5, 0.65)
					_card(st, Vector3(x, y - size * 0.3, side * half.z * depth), facing, Vector3.UP, size, size,
						rng.randi() % 2, Color(depth, rng.randf(), depth * depth))
			for i in 6:
				var x := lerpf(-reach, reach, (i + rng.randf_range(0.2, 0.8)) / 6.0)
				var facing := Vector3(rng.randf_range(-0.2, 0.2), 0.7, side * 0.7).normalized()
				var size := rng.randf_range(0.5, 0.6)
				_card(st, Vector3(x, HEDGE.y - size * 0.75, side * half.z * 0.9), facing, Vector3.UP, size, size,
					rng.randi() % 2, Color(1.0, rng.randf(), 1.0))
		for i in 5:
			var x := lerpf(-reach, reach, (i + rng.randf_range(0.2, 0.8)) / 5.0)
			_card(st, Vector3(x, HEDGE.y - 0.08, -0.3), Vector3.UP, Vector3.BACK, 0.6, 0.6, rng.randi() % 2,
				Color(1.0, rng.randf(), 1.0))
		st.generate_tangents()
		var mesh := st.commit()
		mesh.surface_set_material(0, material)
		_hedge_core(mesh, core_material, half)
		out.append(mesh)
	return out


## The hedge's dense middle, a box with chamfered top edges just inside the cards, so no light shows through a run.
static func _hedge_core(mesh: ArrayMesh, material: Material, half: Vector3) -> void:
	var w := half.z * 0.78
	var h := HEDGE.y * 0.93
	var b := 0.18
	var profile := [Vector2(-w, 0.0), Vector2(-w, h - b), Vector2(-w + b, h), Vector2(w - b, h), Vector2(w, h - b), Vector2(w, 0.0)]
	var normals := [Vector2(-1, 0), Vector2(-1, 1).normalized(), Vector2(-0.4, 1).normalized(), Vector2(0.4, 1).normalized(),
		Vector2(1, 1).normalized(), Vector2(1, 0)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x0 := -half.x - 0.1
	var x1 := half.x + 0.1
	for i in profile.size() - 1:
		var quad := [[x0, i], [x1, i], [x1, i + 1], [x0, i + 1]]
		for c in [0, 2, 1, 0, 3, 2]:
			var q: Array = quad[c]
			var p: Vector2 = profile[q[1]]
			var n: Vector2 = normals[q[1]]
			st.set_color(Color(0.8, 0.5, 0.64))
			st.set_normal(Vector3(0, n.y, n.x))
			st.set_uv(Vector2(q[0], p.y))
			st.add_vertex(Vector3(q[0], p.y, p.x))
	# End caps, for where a run stops at a gate.
	for x in [x0, x1]:
		for i in range(1, profile.size() - 1):
			for p in [profile[0], profile[i], profile[i + 1]]:
				st.set_color(Color(0.8, 0.5, 0.64))
				st.set_normal(Vector3(signf(x), 0, 0))
				st.set_uv(Vector2(p.x, p.y))
				st.add_vertex(Vector3(x, p.y, p.x))
	st.generate_tangents()
	st.commit(mesh)
	mesh.surface_set_material(1, material)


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
