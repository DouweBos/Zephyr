# The stylized look's palette and materials (prototype, behind Look.stylized): clean colour with soft low-frequency
# variation in place of photographs, slightly saturated, greens leaning yellow against the app's teal accent.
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


static func plaster() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/plaster_stylized.gdshader")
	return m


## The sea and inland water a clear teal, kin to the app's accent, rather than the photographed look's slate.
static func water(m: ShaderMaterial) -> void:
	m.set_shader_parameter("deep", Color(0.05, 0.24, 0.27))
	m.set_shader_parameter("shallow", Color(0.1, 0.36, 0.36))


## A touch more colour and less contrast: the palette carries the scene, the light shapes it.
static func environment(env: Environment) -> void:
	env.adjustment_saturation = 1.08
	env.adjustment_contrast = 1.06
