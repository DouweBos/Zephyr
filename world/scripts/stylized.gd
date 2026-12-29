# Zephyr World's palette and painted materials (spec: zephyr-world.md, Art direction): clean colour with soft
# low-frequency variation in place of photographs, slightly saturated, greens leaning yellow against the app's teal.
class_name Stylized
extends RefCounted

## Each photographed surface's mean colour, for the soft noise that stands in for it.
const SURFACES := {
	"pine_bark": Color(0.34, 0.27, 0.22), "jolcham_oak_bark_01": Color(0.4, 0.35, 0.3),
	"bark_willow": Color(0.45, 0.41, 0.35),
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


## JOIN-like grading: ACES's filmic contrast, then a display-space grade baked into a 3D LUT (free in the tonemap pass).
static func environment(env: Environment) -> void:
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.adjustment_saturation = 1.0
	env.adjustment_contrast = 1.0
	env.adjustment_color_correction = grade()
	# AO in every crease, the sunlit ones too.
	env.ssao_intensity = 3.4
	env.ssao_power = 1.8
	env.ssao_light_affect = 0.3


## The grade, in display space after ACES: a warm gain, an S-curve for contrast, shadows lifted a touch cool, then
## saturation with vibrance pushing the duller colours more, so greens and the sky go rich while kit doesn't clip.
const GAIN := Color(1.02, 1.01, 0.94)
const S_CURVE := 0.32
const LIFT := Color(0.0, 0.004, 0.016)
const SATURATION := 1.06
const VIBRANCE := 0.42
const LUT_SIZE := 32

static var _grade: ImageTexture3D


## How far deep shaded green goes to olive, and the olive (relative to its value).
const OLIVE := 0.75
const OLIVE_TINT := Color(1.02, 1.18, 0.84)


static func grade() -> ImageTexture3D:
	if _grade:
		return _grade
	var slices: Array[Image] = []
	var n := LUT_SIZE
	for b in n:
		var image := Image.create(n, n, false, Image.FORMAT_RGB8)
		for g in n:
			for r in n:
				# Godot reads the LUT at the colour itself, not texel centres: each texel holds its centre's grade.
				image.set_pixel(r, g, graded((Color(r, g, b) + Color(0.5, 0.5, 0.5)) / float(n)))
		slices.append(image)
	_grade = ImageTexture3D.new()
	_grade.create(Image.FORMAT_RGB8, n, n, n, false, slices)
	return _grade


static func graded(c: Color) -> Color:
	# The warm gain eases off toward white, so snow, limewash and white kit stay white rather than cream.
	var gain := Vector3(GAIN.r, GAIN.g, GAIN.b).lerp(Vector3.ONE, smoothstep(0.55, 0.95, c.get_luminance()))
	var v := (Vector3(c.r, c.g, c.b) * gain).clamp(Vector3.ZERO, Vector3.ONE)
	v = v.lerp(v * v * (Vector3.ONE * 3.0 - 2.0 * v), S_CURVE)
	v += Vector3(LIFT.r, LIFT.g, LIFT.b) * (Vector3.ONE - v)
	var luma := v.dot(Vector3(0.2126, 0.7152, 0.0722))
	var chroma := maxf(v.x, maxf(v.y, v.z)) - minf(v.x, minf(v.y, v.z))
	# Vibrance lifts the muted colours (grass, foliage, sky) but spares near-greys and whites, whose faint tint it
	# would blow up into cream or lilac, and the darks, so shade on stone and asphalt stays grey rather than navy.
	var muted := smoothstep(0.03, 0.14, chroma) * (1.0 - smoothstep(0.14, 0.6, chroma))
	var sat := SATURATION + VIBRANCE * muted * smoothstep(0.04, 0.3, luma) * (1.0 - smoothstep(0.7, 0.95, luma))
	v = (Vector3.ONE * luma).lerp(v, sat).clamp(Vector3.ZERO, Vector3.ONE)
	# Shaded grass and leaves read olive, as a painter mixes shade, not the saturated near-black green a blue sky fill
	# and the tonemap leave of them (its blue clipped to nothing): dark, strongly green colours go toward a warm olive
	# of their own value.
	var green := smoothstep(0.45, 0.8, (v.y - v.z) / maxf(v.y, 1e-3)) * smoothstep(0.9, 1.05, v.y / maxf(v.x, 1e-3))
	var olive := green * (1.0 - smoothstep(0.16, 0.46, luma)) * OLIVE
	v = v.lerp(Vector3(luma * OLIVE_TINT.r, luma * OLIVE_TINT.g, luma * OLIVE_TINT.b), olive).clamp(Vector3.ZERO, Vector3.ONE)
	return Color(v.x, v.y, v.z)


## A soft vignette over the view, as a broadcast lens has (multiplied, darkest in the corners).
static func vignette(parent: Node) -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(0.78, 0.78, 0.8)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 1.0)
	texture.width = 256
	texture.height = 256
	var rect := TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var multiply := CanvasItemMaterial.new()
	multiply.blend_mode = CanvasItemMaterial.BLEND_MODE_MUL
	rect.material = multiply
	var layer := CanvasLayer.new()
	layer.layer = -1
	layer.add_child(rect)
	parent.add_child(layer)


## How the atmosphere's exposure, ambient and sun scale: a harder sun, deeper shade.
const EXPOSURE := 0.48
const AMBIENT := 0.88
const SUN := 1.0
## Sunlight warmed past the air's own reddening, strongest high in the day, against the sky's cool fill: warm light,
## cool shade.
const SUN_WARMTH := Color(1.0, 0.98, 0.88)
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
