# The polder's farm furniture: weathered posts strung with wire along the pasture ditches, and rows of wrapped
# silage bales in the hay parcels. Placed by parcel cell, so a parcel's fence and bales match across chunks.
class_name Farm
extends RefCounted

const PARCEL := Vector2(70.0, 210.0)
## A fence stands this far from the ditch's centre line, on the parcel's bank.
const BANK := 2.9
const POST_STEP := 3.2
const WIRES := [0.45, 0.75, 1.02]
const BALE_RADIUS := 0.62
const BALE_LENGTH := 1.2
## Each pasture's gate (on its west bank) and water trough, from the parcel's corner; the terrain wears mud round them.
const GATE := Vector2(BANK, 10.8)
const GATE_WIDTH := 3.6
const TROUGH := Vector2(52.0, 14.0)

var post := CylinderMesh.new()
var wire := BoxMesh.new()
var bale := CylinderMesh.new()
var bale_colours := [Color(0.93, 0.94, 0.91), Color(0.62, 0.72, 0.55), Color(0.12, 0.12, 0.12)]
var bale_materials: Array[StandardMaterial3D] = []
var bar := BoxMesh.new()
var trough := BoxMesh.new()
var trough_water := BoxMesh.new()
var thistle := Farm._thistle()


func _init() -> void:
	post.top_radius = 0.045
	post.bottom_radius = 0.055
	post.height = 1.25
	post.radial_segments = 8
	post.rings = 1
	post.material = Look.pbr("bark_willow", "2k", 0.6, true, Color(0.75, 0.72, 0.66))
	wire.size = Vector3(0.006, 0.006, 1.0)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.35, 0.35, 0.33)
	steel.metallic = 0.8
	steel.roughness = 0.5
	wire.material = steel
	var galvanised := StandardMaterial3D.new()
	galvanised.albedo_color = Color(0.55, 0.56, 0.55)
	galvanised.metallic = 0.7
	galvanised.roughness = 0.45
	bar.size = Vector3(0.05, 0.05, GATE_WIDTH)
	bar.material = galvanised
	trough.size = Vector3(0.7, 0.55, 2.4)
	trough.material = galvanised
	trough_water.size = Vector3(0.62, 0.01, 2.32)
	var still := StandardMaterial3D.new()
	still.albedo_color = Color(0.03, 0.04, 0.04)
	still.roughness = 0.05
	trough_water.material = still
	bale.top_radius = BALE_RADIUS
	bale.bottom_radius = BALE_RADIUS
	bale.height = BALE_LENGTH
	bale.radial_segments = 24
	bale.rings = 2
	# Stretched plastic film: a soft sheen over faint creases from the plaster's normals.
	var creases: Texture2D = load(Look.PH + "textures/white_plaster_02/white_plaster_02_nor_gl_1k.jpg")
	for c in bale_colours:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.38
		m.normal_enabled = true
		m.normal_texture = creases
		m.normal_scale = 0.5
		m.uv1_scale = Vector3(2, 1, 1)
		bale_materials.append(m)


## Everything of the parcels overlapping a square of ground `size` across at `origin` (x, z) that stands inside it.
func build(node: Node3D, origin: Vector2, size: float, cover: Node, shadows: bool) -> void:
	var posts: Array = []
	var wires: Array = []
	var bales := [[], [], []]
	var bars: Array = []
	var troughs: Array = []
	var thistles: Array = []
	for cx in range(floori(origin.x / PARCEL.x), floori((origin.x + size) / PARCEL.x) + 1):
		for cz in range(floori(origin.y / PARCEL.y), floori((origin.y + size) / PARCEL.y) + 1):
			var pick: float = cover.parcel_pick(cx, cz)
			if pick >= 0.35 and pick < 0.75:
				for bank in [cx * PARCEL.x + BANK, (cx + 1) * PARCEL.x - BANK]:
					_fence(bank, cz, origin, size, cover, posts, wires)
				_yard(cx, cz, origin, size, cover, posts, bars, troughs, thistles)
			elif pick >= 0.75:
				_bales(cx, cz, pick, origin, size, cover, bales)
	_multimesh(node, post, posts, shadows)
	_multimesh(node, wire, wires, false)
	_multimesh(node, bar, bars, shadows)
	_multimesh(node, trough, troughs, shadows)
	_multimesh(node, trough_water, troughs.map(func(t: Transform3D) -> Transform3D: return t.translated(Vector3(0, 0.25, 0))), false)
	_multimesh(node, thistle, thistles, false)
	for i in bales.size():
		_multimesh(node, bale, bales[i], shadows, bale_materials[i])


func _fence(x: float, cz: int, origin: Vector2, size: float, cover: Node, posts: Array, wires: Array) -> void:
	if x < origin.x or x >= origin.x + size:
		return
	var z0 := maxf(cz * PARCEL.y, origin.y)
	var z1 := minf((cz + 1) * PARCEL.y, origin.y + size)
	var z := ceilf(z0 / POST_STEP) * POST_STEP
	var last := []
	var gate := cz * PARCEL.y + GATE.y
	var west := is_equal_approx(fposmod(x, PARCEL.x), BANK)
	while z < z1:
		var g := _ground(x, z, cover)
		# The gate's gap: its own posts and bars hang there.
		if west and absf(z - gate) < GATE_WIDTH / 2.0 + 0.5:
			last = []
		elif g.is_empty():
			last = []
		else:
			var lean := Basis(Vector3(0, 0, 1), sin(z * 1.7 + x) * 0.04)
			posts.append(Transform3D(lean, Vector3(x, g[0] + 0.5, z)))
			if not last.is_empty():
				for h in WIRES:
					var a := Vector3(x, last[0] + h, z - POST_STEP)
					var b := Vector3(x, g[0] + h, z)
					var basis := Basis.looking_at(b - a, Vector3.UP).scaled(Vector3(1, 1, a.distance_to(b)))
					wires.append(Transform3D(basis, (a + b) * 0.5))
			last = g
		z += POST_STEP


## A pasture's gate in its west fence, a water trough out in it, and the odd thistle the cattle leave.
func _yard(cx: int, cz: int, origin: Vector2, size: float, cover: Node, posts: Array, bars: Array, troughs: Array, thistles: Array) -> void:
	var corner := Vector2(cx * PARCEL.x, cz * PARCEL.y)
	var gate := corner + GATE
	if _inside(gate, origin, size):
		var g := _ground(gate.x, gate.y, cover)
		if not g.is_empty():
			for h in [0.3, 0.5, 0.7, 0.9, 1.1]:
				bars.append(Transform3D(Basis.IDENTITY, Vector3(gate.x, g[0] + h, gate.y)))
			for end in [-1.0, 1.0]:
				posts.append(Transform3D(Basis.from_scale(Vector3(1.6, 1.0, 1.6)), Vector3(gate.x, g[0] + 0.5, gate.y + end * (GATE_WIDTH / 2.0 + 0.08))))
	var at := corner + TROUGH
	if _inside(at, origin, size):
		var g := _ground(at.x, at.y, cover)
		if not g.is_empty():
			troughs.append(Transform3D(Basis(Vector3.UP, 0.1), Vector3(at.x, g[0] + 0.24, at.y)))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([cx, cz, "thistles"])
	for i in rng.randi_range(4, 14):
		var p := corner + Vector2(rng.randf_range(6.0, PARCEL.x - 6.0), rng.randf_range(8.0, PARCEL.y - 8.0))
		var s := rng.randf_range(0.7, 1.2)
		if not _inside(p, origin, size):
			continue
		var g := _ground(p.x, p.y, cover)
		if not g.is_empty():
			thistles.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(p.x, g[0] - 0.02, p.y)))


## Mud round a pasture's gate and trough, `local` from its corner, frayed by `noise` (-1...1).
static func worn(lx: float, lz: float, noise: float) -> bool:
	var fray := noise * 1.2
	return Vector2(lx, lz).distance_to(Vector2(5.0, GATE.y)) + fray < 4.5 or Vector2(lx, lz).distance_to(TROUGH) + fray < 3.5


static func _inside(p: Vector2, origin: Vector2, size: float) -> bool:
	return p.x >= origin.x and p.x < origin.x + size and p.y >= origin.y and p.y < origin.y + size


## A spear thistle: a rosette of spiny dark leaves round a stem, a purple head on top; a metre tall at most.
static func _thistle() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var leaf := Color(0.16, 0.26, 0.1)
	var stem := Color(0.22, 0.3, 0.14)
	var head := Color(0.45, 0.16, 0.42)
	for k in 7:
		var a := k * TAU / 7.0
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a), 0, cos(a))
		var h := 0.08 + 0.3 * float(k % 3) / 2.0
		_tri(st, leaf, Vector3(0, h, 0) - side * 0.04, Vector3(0, h, 0) + side * 0.04, out * 0.32 + Vector3(0, h + 0.1, 0))
	for k in 3:
		var a := k * TAU / 3.0
		var o := Vector3(cos(a), 0, sin(a)) * 0.015
		_tri(st, stem, -o, o, Vector3(0, 0.78, 0))
	for k in 6:
		var a := k * TAU / 6.0
		var b := (k + 1) * TAU / 6.0
		var top := Vector3(0, 0.86, 0)
		_tri(st, head, Vector3(cos(a) * 0.035, 0.76, sin(a) * 0.035), Vector3(cos(b) * 0.035, 0.76, sin(b) * 0.035), top)
	st.generate_normals()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.85
	var mesh := st.commit()
	mesh.surface_set_material(0, m)
	return mesh


static func _tri(st: SurfaceTool, c: Color, a: Vector3, b: Vector3, top: Vector3) -> void:
	for v in [a, b, top]:
		st.set_color(c)
		st.add_vertex(v)


## Half the hay parcels have a row of bales down them, waiting to be collected.
func _bales(cx: int, cz: int, pick: float, origin: Vector2, size: float, cover: Node, out: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([cx, cz, "bales"])
	if rng.randf() < 0.5:
		return
	var colour := 0 if rng.randf() < 0.7 else (1 if rng.randf() < 0.6 else 2)
	var x := cx * PARCEL.x + rng.randf_range(12.0, PARCEL.x - 12.0)
	var z := cz * PARCEL.y + rng.randf_range(20.0, 60.0)
	for i in rng.randi_range(5, 16):
		var at := Vector2(x + rng.randf_range(-0.3, 0.3), z)
		z += rng.randf_range(1.4, 6.0)
		if at.x < origin.x or at.x >= origin.x + size or at.y < origin.y or at.y >= origin.y + size:
			continue
		var g := _ground(at.x, at.y, cover)
		if g.is_empty():
			continue
		# Lying on their round sides, axis across the row, turned a little each.
		var basis := Basis(Vector3.UP, rng.randf_range(-0.2, 0.2)) * Basis(Vector3(0, 0, 1), PI / 2)
		out[colour].append(Transform3D(basis, Vector3(at.x, g[0] + BALE_RADIUS - 0.04, at.y)))


func _ground(x: float, z: float, cover: Node) -> Array:
	var s: Array = cover.sample(x, z)
	if s.is_empty():
		return []
	var uv: Vector2 = s[2]
	if fmod(uv.x, 100.0) < 9.0 or uv.y < 0.5 or s[0] < 2.0 or cover.on_road(x, z, 1.0):
		return []
	return s


func _multimesh(node: Node3D, mesh: Mesh, placed: Array, shadows: bool, material: Material = null) -> void:
	if placed.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = placed.size()
	for i in placed.size():
		mm.set_instance_transform(i, placed[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mmi)
