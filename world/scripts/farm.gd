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

var post := CylinderMesh.new()
var wire := BoxMesh.new()
var bale := CylinderMesh.new()
var bale_colours := [Color(0.93, 0.94, 0.91), Color(0.62, 0.72, 0.55), Color(0.12, 0.12, 0.12)]
var bale_materials: Array[StandardMaterial3D] = []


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
	for cx in range(floori(origin.x / PARCEL.x), floori((origin.x + size) / PARCEL.x) + 1):
		for cz in range(floori(origin.y / PARCEL.y), floori((origin.y + size) / PARCEL.y) + 1):
			var pick: float = cover.parcel_pick(cx, cz)
			if pick >= 0.35 and pick < 0.75:
				for bank in [cx * PARCEL.x + BANK, (cx + 1) * PARCEL.x - BANK]:
					_fence(bank, cz, origin, size, cover, posts, wires)
			elif pick >= 0.75:
				_bales(cx, cz, pick, origin, size, cover, bales)
	_multimesh(node, post, posts, shadows)
	_multimesh(node, wire, wires, false)
	for i in bales.size():
		_multimesh(node, bale, bales[i], shadows, bale_materials[i])


func _fence(x: float, cz: int, origin: Vector2, size: float, cover: Node, posts: Array, wires: Array) -> void:
	if x < origin.x or x >= origin.x + size:
		return
	var z0 := maxf(cz * PARCEL.y, origin.y)
	var z1 := minf((cz + 1) * PARCEL.y, origin.y + size)
	var z := ceilf(z0 / POST_STEP) * POST_STEP
	var last := []
	while z < z1:
		var g := _ground(x, z, cover)
		if g.is_empty():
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
	if fmod(uv.x, 100.0) < 9.0 or uv.y < 0.5 or s[0] < 2.0:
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
