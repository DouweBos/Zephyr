class_name Blades
extends RefCounted
# Grass tufts as opaque blades of geometry, one tuft mesh per kind of sward (grass_blades.gdshader): tapered, curving
# blades fanning out from a root, seed stalks and flower heads among them. Opaque blades take no alpha test, so they
# neither shimmer under TAA nor break the GPU's hidden-surface removal the way cut-out cards do.

enum Kind { MEADOW, TALL, FLOWERS, VERGE, REED }
## Blade parts, CUSTOM0.x: leaf blade, seed stalk, flower head.
const BLADE := 0.0
const STALK := 1.0
const FLOWER := 2.0
## The tuft's footprint radius at size 1, metres.
const RADIUS := 0.32

static var _meshes := {}


## The tuft mesh for a kind; `lite`, for tufts past about 20 m, has every other blade, each one wider triangle, and
## no stalks or flowers.
static func mesh(kind: int, material: Material, lite := false) -> ArrayMesh:
	var key := kind * 2 + (1 if lite else 0)
	if not _meshes.has(key):
		var m := _build(kind, lite)
		m.surface_set_material(0, material)
		_meshes[key] = m
	return _meshes[key]


static func _build(kind: int, lite: bool) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 101 + kind
	# Blades, their height range, seed stalks and flower heads per kind.
	var spec: Array = [[48, 0.22, 0.42, 1, 0], [40, 0.42, 0.75, 4, 0], [40, 0.2, 0.36, 1, 9], [44, 0.3, 0.55, 2, 1], [30, 0.9, 1.5, 4, 0]][kind]
	# Reeds stand nearly upright.
	var upright := 0.35 if kind == Kind.REED else 1.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	var blades: int = spec[0]
	for i in blades:
		var keep := not lite or i % 2 == 0
		var r := RADIUS * sqrt(rng.randf())
		var a := rng.randf() * TAU
		var root := Vector3(cos(a) * r, 0.0, sin(a) * r)
		# Blades lean out from the tuft's middle, more the further out they root.
		var out := (root.normalized() if r > 0.02 else Vector3(cos(a), 0, sin(a))).rotated(Vector3.UP, rng.randf_range(-0.6, 0.6))
		var tall := rng.randf_range(spec[1], spec[2]) * lerpf(1.0, 0.75, r / RADIUS)
		var lean := tall * rng.randf_range(0.15, 0.6) * lerpf(0.6, 1.2, r / RADIUS) * upright
		var width := rng.randf_range(0.022, 0.038) * (1.4 if lite else 1.0)
		if keep:
			_blade(st, root, out, tall, lean, width, BLADE, rng.randf(), lite)
	for i in spec[3]:
		if lite:
			continue
		var r := RADIUS * 0.6 * sqrt(rng.randf())
		var a := rng.randf() * TAU
		var root := Vector3(cos(a) * r, 0.0, sin(a) * r)
		var out := Vector3(cos(a), 0, sin(a))
		_blade(st, root, out, spec[2] * rng.randf_range(1.05, 1.25), spec[2] * rng.randf_range(0.05, 0.2), 0.014, STALK, rng.randf())
	for i in spec[4]:
		if lite:
			continue
		var r := RADIUS * 0.8 * sqrt(rng.randf())
		var a := rng.randf() * TAU
		var root := Vector3(cos(a) * r, 0.0, sin(a) * r)
		var tall: float = spec[2] * rng.randf_range(0.9, 1.35)
		var tip: Vector3 = root + Vector3(cos(a), 0, sin(a)) * tall * 0.12 + Vector3(0, tall, 0)
		var hue := rng.randf()
		_blade(st, root, Vector3(cos(a), 0, sin(a)), tall, tall * 0.12, 0.012, STALK, hue)
		_flower(st, tip, rng.randf_range(0.032, 0.05), rng.randf() * TAU, hue)
	st.index()
	return st.commit()


## One blade from `root` leaning `lean` toward `out` at its tip, curving as it goes: two segments and a point, UV.x the
## side (-1, 1, 0 at the tip), UV.y 0 at the root to 1 at the tip, CUSTOM0 (part, own random, its half width, 0).
static func _blade(st: SurfaceTool, root: Vector3, out: Vector3, tall: float, lean: float, width: float, part: float,
		own: float, simple := false) -> void:
	var across := Vector3.UP.cross(out).normalized()
	var points: Array[Vector3] = []
	for t in [0.0, 0.5, 1.0]:
		points.append(root + out * lean * t * t + Vector3.UP * tall * t * (1.0 - 0.25 * t * lean / maxf(tall, 0.01)))
	# A seed stalk swells into its head over its top quarter.
	var halves := [width * 0.5, width * 0.36] if part != STALK else [width * 0.5, width * 0.5]
	var normal := (out + Vector3.UP * 0.35).normalized()
	var base := [points[0] - across * halves[0], points[0] + across * halves[0], points[1] - across * halves[1],
		points[1] + across * halves[1], points[2]]
	var uvs := [Vector2(-1, 0), Vector2(1, 0), Vector2(-1, 0.5), Vector2(1, 0.5), Vector2(0, 1)]
	var widths := [halves[0], halves[0], halves[1], halves[1], 0.0]
	if part == STALK:
		base[4] = points[2] + Vector3.UP * 0.02
		widths[4] = width * 1.2
	for k in ([0, 1, 4] if simple else [0, 1, 2, 2, 1, 3, 2, 3, 4]):
		st.set_normal(normal)
		st.set_uv(uvs[k])
		st.set_uv2(Vector2.ZERO)
		st.set_custom(0, Color(part, own, widths[k], 0.0))
		st.add_vertex(base[k])


## A flower head `size` across: five rounded petals lying flat and two crossed upright discs, so it reads round from
## above and from the saddle. Each vertex carries its offset from the head's middle (UV2.x, CUSTOM0.w, UV2.y) and the
## head's size (CUSTOM0.z), for the shader to hold it to a few pixels on screen.
static func _flower(st: SurfaceTool, at: Vector3, size: float, turn: float, hue: float) -> void:
	var r := size * 0.6
	var fans: Array = []
	var star: Array[Vector3] = []
	for k in 10:
		var a := turn + k * TAU / 10.0
		star.append(Vector3(cos(a), 0.0, sin(a)) * r * (1.0 if k % 2 == 0 else 0.62))
	fans.append([star, Vector3.UP])
	for d in [turn, turn + PI * 0.5]:
		var across := Vector3(cos(d), 0.0, sin(d))
		var disc: Array[Vector3] = []
		for k in 6:
			var a := k * TAU / 6.0
			disc.append(across * cos(a) * r * 0.8 + Vector3.UP * sin(a) * r * 0.8)
		fans.append([disc, (Vector3.UP + across.cross(Vector3.UP)).normalized()])
	for f in fans:
		var rim: Array[Vector3] = f[0]
		for k in rim.size():
			for v in [Vector3.ZERO, rim[k], rim[(k + 1) % rim.size()]]:
				st.set_normal(f[1])
				st.set_uv(Vector2(0, 1))
				st.set_uv2(Vector2(v.x, v.z))
				st.set_custom(0, Color(FLOWER, hue, size, v.y))
				st.add_vertex(at + v)
