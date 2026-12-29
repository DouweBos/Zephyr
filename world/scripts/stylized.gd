# Zephyr World's palette and painted materials (spec: zephyr-world.md, Art direction): clean colour with soft
# low-frequency variation in place of photographs, slightly saturated, greens leaning yellow against the app's teal.
class_name Stylized
extends RefCounted

## Each photographed surface's mean colour, for the soft noise that stands in for it.
const SURFACES := {
	"pine_bark": Color(0.34, 0.27, 0.22), "jolcham_oak_bark_01": Color(0.4, 0.35, 0.3),
	"bark_willow": Color(0.45, 0.41, 0.35), "white_plaster_02": Color(0.9, 0.88, 0.83),
	"old_stone_wall": Color(0.62, 0.57, 0.5), "weathered_planks": Color(0.6, 0.53, 0.45),
	"rock_face_03": Color(0.6, 0.6, 0.58),
}

static var _soft := {}


## A surface's colour as soft, seamless noise a few metres across, a shade lighter and darker.
static func soft(id: String) -> Texture2D:
	if not _soft.has(id):
		var c: Color = SURFACES.get(id, Color(0.6, 0.6, 0.6))
		var noise := FastNoiseLite.new()
		noise.frequency = 0.012
		noise.fractal_octaves = 3
		var ramp := Gradient.new()
		ramp.set_color(0, c * 0.86)
		ramp.set_color(1, c * 1.1)
		var tex := NoiseTexture2D.new()
		tex.width = 256
		tex.height = 256
		tex.seamless = true
		tex.noise = noise
		tex.color_ramp = ramp
		_soft[id] = tex
	return _soft[id]


static var _plaster := {}


## Limewashed walls, each house's own wash from its instance colour times `wash` (painted towers and bands).
static func plaster(wash := Color.WHITE) -> ShaderMaterial:
	if not _plaster.has(wash):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/plaster.gdshader")
		m.set_shader_parameter("wash", wash)
		_plaster[wash] = m
	return _plaster[wash]


## Laid stone (stone.gdshader): a weathered warm grey; climbs and quays tint it and pick its bond.
static func stone() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/stone.gdshader")
	m.set_shader_parameter("stone", Color(0.6, 0.59, 0.55))
	return m


## The sea and inland water a clear teal, kin to the app's accent.
static func water(m: ShaderMaterial) -> void:
	m.set_shader_parameter("deep", Color(0.05, 0.24, 0.27))
	m.set_shader_parameter("shallow", Color(0.1, 0.36, 0.36))


## JOIN-like grading: ACES's filmic contrast and saturation in place of AgX's flatter roll-off, a notch more of both.
static func environment(env: Environment) -> void:
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.adjustment_saturation = 1.1
	env.adjustment_contrast = 1.1
	# AO in every crease, the sunlit ones too.
	env.ssao_intensity = 3.4
	env.ssao_power = 1.8
	env.ssao_light_affect = 0.3


## How the atmosphere's exposure, ambient and sun scale: a harder sun, deeper shade.
const EXPOSURE := 0.52
const AMBIENT := 0.72
const SUN := 1.0
## The sun's disc as the shadows see it under full cloud, against the sky's; a clear sky casts with no disc at all (no
## soft-shadow search), so a rider's shadow on the road is a crisp silhouette of bike and body at the chase camera.
const SHADOW_SOFTNESS := 0.35


## A tighter first shadow split, so the riders and the road just ahead get the sharpest texels.
static func sun(light: DirectionalLight3D) -> void:
	light.directional_shadow_split_1 = 0.1
	light.shadow_blur = 0.4


## Marks a wall part's trim (window frames, glazing bars: pieces no thicker than TRIM in two directions) with vertex
## alpha 0, for plaster.gdshader to paint white whatever a house's wash.
const TRIM := 0.2


static func mark_trim(arrays: Array) -> void:
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var parent := PackedInt32Array()
	parent.resize(positions.size())
	for i in parent.size():
		parent[i] = i
	for k in range(0, indices.size(), 3):
		var a := _root(parent, indices[k])
		for j in [1, 2]:
			var b := _root(parent, indices[k + j])
			if a != b:
				parent[b] = a
	var boxes := {}
	for i in positions.size():
		var r := _root(parent, i)
		if boxes.has(r):
			boxes[r] = (boxes[r] as AABB).expand(positions[i])
		else:
			boxes[r] = AABB(positions[i], Vector3.ZERO)
	var colors := PackedColorArray()
	colors.resize(positions.size())
	for i in positions.size():
		var s: Vector3 = (boxes[_root(parent, i)] as AABB).size
		var sizes := [s.x, s.y, s.z]
		sizes.sort()
		colors[i] = Color(1, 1, 1, 0.0 if sizes[1] < TRIM else 1.0)
	arrays[Mesh.ARRAY_COLOR] = colors


static func _root(parent: PackedInt32Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i
