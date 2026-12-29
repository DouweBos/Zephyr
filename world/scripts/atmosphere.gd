# The hour and the weather Zephyr sends (WorldLink's atmosphere message): the sky, sun or moon, exposure and fog, rain
# round the camera, wet roads, the wind in the plants, and at night the street lamps, lit windows and riders' lights.
class_name Atmos
extends Node3D

## Street lamps lit at once, the nearest to the camera; the rest glow without casting light.
const LAMP_LIGHTS := 18
## Where a lamp post's globe hangs, in its own space (the app's Scenery.lampPost).
const LAMP_HEAD := Vector3(1.5, 4.45, 0.0)
const DAY_EXPOSURE := 1.0
const NIGHT_EXPOSURE := 2.6
## The furthest the sky is brightened for the eye's adapting as twilight deepens.
const ADAPT_MAX := 16.0
## The height the clouds take their sunlight at, near their tops: they keep glowing a while after the sun has set.
const CLOUD_LIGHT := 2600.0

var world: WorldEnvironment
var sun: DirectionalLight3D
var sky: ShaderMaterial
## What the link last said, and what's drawn: eased toward it so nothing steps.
var target := {}
var now := {}
var rain: GPUParticles3D
var lamps := {}
var lamp_pool: Array[OmniLight3D] = []
var rider_lights := {}
var drift := Vector2.ZERO
var since_sky := 1.0
var since_lamps := 1.0
var sky_sent := {}
## The sky's colour round the horizon, from the last sky update.
var horizon := Color(0.9, 1.1, 1.3)


func _init(environment: WorldEnvironment, light: DirectionalLight3D) -> void:
	world = environment
	sun = light
	sky = world.environment.sky.sky_material as ShaderMaterial
	world.environment.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	# Wet-road reflections at half Godot's default march: puddles are small and rippled, and it keeps rain near 60 fps.
	world.environment.ssr_max_steps = 32
	world.environment.ssr_fade_out = 1.0
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 5
	noise.frequency = 0.012
	var texture := NoiseTexture2D.new()
	texture.width = 512
	texture.height = 512
	texture.seamless = true
	texture.generate_mipmaps = true
	texture.noise = noise
	sky.set_shader_parameter("cloud_noise", texture)
	# The cumulus' billows: inverted cellular noise, puffy where the cells' centres are.
	var billow := FastNoiseLite.new()
	billow.noise_type = FastNoiseLite.TYPE_CELLULAR
	billow.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	billow.fractal_octaves = 3
	billow.frequency = 0.06
	var detail := NoiseTexture3D.new()
	detail.width = 64
	detail.height = 64
	detail.depth = 64
	detail.seamless = true
	detail.invert = true
	detail.normalize = true
	detail.noise = billow
	sky.set_shader_parameter("cloud_detail", detail)
	# The world's long-standing look until Zephyr says otherwise: a clear late afternoon.
	target = Atmos.preset(Look.sun_direction(), 1.0, false, 1.0, 0.0, 0.12, 0.0, 0.0, 0.0, 2.5, 4.36)
	now = target.duplicate()
	_sky_light(now.sun, now.moon)
	_rain()
	for i in LAMP_LIGHTS:
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.74, 0.46)
		lamp.omni_range = 16.0
		lamp.omni_attenuation = 1.4
		lamp.light_energy = 0.0
		lamp.visible = false
		add_child(lamp)
		lamp_pool.append(lamp)


## Before version 8 Zephyr sends only the sun, in its hello: the afternoon's light from there.
func hello_sun(direction: Vector3) -> void:
	target.sun = direction.normalized()
	target.moon = -target.sun
	now.sun = target.sun
	now.moon = target.moon


static var _glass := {}


## Window glass, or a street lamp's globe, that lights up with the lamps (night_glass.gdshader).
static func glass(lamp: bool) -> ShaderMaterial:
	if not _glass.has(lamp):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/night_glass.gdshader")
		m.set_shader_parameter("lamp", lamp)
		_glass[lamp] = m
	return _glass[lamp]


static func preset(sun_dir: Vector3, key: float, moon: bool, daylight: float, lights: float, clouds: float, fog: float,
		rain_amount: float, wetness: float, wind: float, wind_from: float) -> Dictionary:
	return {"sun": sun_dir, "moon": -sun_dir, "key": key, "is_moon": moon, "daylight": daylight, "lights": lights,
		"clouds": clouds, "fog": fog, "rain": rain_amount, "wetness": wetness, "wind": wind, "wind_from": wind_from}


## Reads an atmosphere message: the hour, sun and moon, the key light, how dark it is, and the weather.
func read(p: LinkReader.Payload) -> void:
	p.f32()
	var s := Vector3(p.f32(), p.f32(), p.f32())
	var m := Vector3(p.f32(), p.f32(), p.f32())
	var key := p.f32()
	var is_moon := p.u8() == 1
	target = Atmos.preset(s, key, is_moon, p.f32(), p.f32(), p.f32(), p.f32(), p.f32(), p.f32(), p.f32(), p.f32())
	target.moon = m
	if now.get("fresh", true):
		now = target.duplicate()
		now.fresh = false
		since_sky = 1.0


## Applies the eased atmosphere; `riders` are each rider's pieces, the first the frame they ride.
func step(delta: float, camera: Camera3D, riders: Array) -> void:
	var k := 1.0 - exp(-delta * 3.0)
	for key in ["key", "daylight", "lights", "clouds", "fog", "rain", "wetness", "wind"]:
		now[key] = lerpf(now[key], target[key], k)
	now.sun = now.sun.slerp(target.sun, k).normalized()
	now.moon = now.moon.slerp(target.moon, k).normalized()
	now.is_moon = target.is_moon
	now.wind_from = target.wind_from
	var env := world.environment
	var daylight: float = now.daylight
	var night := 1.0 - daylight
	# The key light: the sun, warm and low or white and high, or the moon's cool light at night.
	var key_dir: Vector3 = now.moon if now.is_moon else now.sun
	if key_dir.y > 0.02:
		sun.look_at_from_position(Vector3.ZERO, -key_dir, Vector3.UP)
	sun.light_energy = 3.1 * now.key * Stylized.SUN
	sun.light_color = Color(0.62, 0.72, 1.0) if now.is_moon else Atmos.sun_colour(rad_to_deg(asin(clampf(now.sun.y, -1, 1)))) \
		* Color.WHITE.lerp(Stylized.SUN_WARMTH, smoothstep(0.05, 0.5, now.sun.y))
	# Cloud softens shadows mostly by fading them: a wider penumbra costs the soft-shadow filter several ms.
	sun.light_angular_distance = lerpf(0.0, 1.6, now.clouds * now.clouds) * Stylized.SHADOW_SOFTNESS
	sun.shadow_opacity = lerpf(1.0, 0.4, now.clouds * now.clouds)
	sun.visible = now.key > 0.002
	env.tonemap_exposure = lerpf(NIGHT_EXPOSURE, DAY_EXPOSURE, daylight) * (1.0 + 0.2 * now.clouds * daylight) * Stylized.EXPOSURE
	# Glow keys off the light before exposure: raised with it, so kit in a headlight's beam doesn't bloom at night.
	env.glow_hdr_threshold = 1.5 * env.tonemap_exposure
	env.glow_intensity = lerpf(0.25, 0.5, daylight)
	# The sky's light is faint by night: it fills the shade harder so the road and verges still read in moonlight.
	env.ambient_light_energy = lerpf(2.6, 0.8, daylight) * lerpf(1.0, Stylized.AMBIENT, daylight)
	# A low sun leaves the woods lit only by bounce: SDFGI fills them harder then, so shaded leaves stay green.
	var elevation := rad_to_deg(asin(clampf(now.sun.y, -1, 1)))
	env.sdfgi_energy = 1.0 + daylight * lerpf(1.0, 0.35, smoothstep(12.0, 45.0, elevation))
	env.fog_density = lerpf(0.00004, 0.0042, now.fog) + 0.0009 * now.rain
	# Distant land fades into the sky's own colour at the horizon; the sky does its own haze, so fog only greys it in
	# fog and rain. Clear air stays thin: thicker, a climb island 10-20 km off the bridges went to a bright white wall.
	var grey := Color(0.82, 0.84, 0.88) * (horizon.get_luminance() * 0.75 + 0.002)
	env.fog_light_color = horizon.lerp(grey, clampf(now.clouds * 1.2 - 0.1, 0.0, 1.0)) + Color(0.004, 0.006, 0.012) * night
	env.fog_sky_affect = 0.3 * maxf(now.fog, now.rain)
	env.fog_sun_scatter = 0.25 * (1.0 - now.clouds)
	# The thin clear-weather air glows blue in the night's boosted exposure: it thins out after dark.
	env.volumetric_fog_density = lerpf(0.0016, 0.01, now.fog) * lerpf(0.3, 1.0, maxf(daylight, now.fog)) + 0.002 * now.rain
	# The air takes the sun's colour by day and the moon's cool grey by night, not the set sun's orange.
	var air := Atmos.sun_colour(rad_to_deg(asin(clampf(now.sun.y, -1, 1)))).lerp(Color(0.72, 0.78, 0.9), night)
	env.volumetric_fog_albedo = air.lerp(Color(0.8, 0.82, 0.86), now.clouds)
	# Wet roads mirror what's round them, so screen-space reflections only run when they're wet.
	env.ssr_enabled = now.wetness > 0.15
	# The sky's lighting is rebuilt a little at a time, at most twice a second, when it has moved enough to see.
	since_sky += delta
	var sky_now := {"sun": now.sun, "moon": now.moon, "clouds": snappedf(now.clouds, 0.01), "fog": snappedf(now.fog, 0.01),
		"night": snappedf(night, 0.01)}
	if since_sky > 0.5 and (sky_sent.is_empty() or sky_now.sun.angle_to(sky_sent.sun) > 0.003 or sky_now.clouds != sky_sent.clouds
			or sky_now.fog != sky_sent.fog or sky_now.night != sky_sent.night):
		since_sky = 0.0
		sky_sent = sky_now
		sky.set_shader_parameter("sun_dir", now.sun)
		sky.set_shader_parameter("moon_dir", now.moon)
		sky.set_shader_parameter("clouds", sky_now.clouds)
		sky.set_shader_parameter("fog", sky_now.fog)
		sky.set_shader_parameter("night", sky_now.night)
		_sky_light(now.sun, now.moon)
	# The wind: clouds drift downwind, plants lean and sway harder.
	var blowing := Vector2(-sin(now.wind_from), cos(now.wind_from))
	drift += blowing * now.wind * delta * 0.0012
	RenderingServer.global_shader_parameter_set("cloud_drift", drift)
	# The cloud march starts at a different depth each frame, so TAA blends its grain away; a global, as for the drift.
	RenderingServer.global_shader_parameter_set("sky_frame", float(Engine.get_frames_drawn() % 64))
	RenderingServer.global_shader_parameter_set("wind", Vector4(blowing.x, blowing.y, clampf(0.35 + now.wind / 5.0, 0.3, 2.5), 0))
	RenderingServer.global_shader_parameter_set("wetness", now.wetness)
	RenderingServer.global_shader_parameter_set("rain_amount", now.rain)
	RenderingServer.global_shader_parameter_set("night_lights", now.lights)
	_step_rain(camera, blowing)
	since_lamps += delta
	if since_lamps > 0.2:
		since_lamps = 0.0
		_place_lamps(camera.global_position)
	_rider_lights(riders, delta)


## The sun's colour by its height, through the sky shader's own air: gold low down, deep orange as it sets.
static func sun_colour(elevation: float) -> Color:
	var e := deg_to_rad(elevation)
	return SkyLight.sun_colour(Vector3(cos(e), sin(e), 0.0))


## The sky's light the shader takes from the CPU: the zenith, the sun and moon at the clouds, and, as the light goes
## after sunset, the eye opening up to it (a sky 30 times dimmer is drawn about 3 times dimmer).
func _sky_light(s: Vector3, m: Vector3) -> void:
	var zenith := SkyLight.radiance(Vector3.UP, s)
	sky.set_shader_parameter("zenith", zenith)
	sky.set_shader_parameter("sun_light", SkyLight.transmittance(CLOUD_LIGHT, s) * SkyLight.SUN_E)
	sky.set_shader_parameter("moon_light", SkyLight.transmittance(CLOUD_LIGHT, m) * SkyLight.SUN_E)
	var adapt := clampf(pow(0.15 / maxf(zenith.y, 1e-6), 0.65), 1.0, ADAPT_MAX)
	sky.set_shader_parameter("adapt", adapt)
	# The horizon all round, for the haze over distant land.
	var flat := Vector3(s.x, 0.0, s.z).normalized() if absf(s.y) < 0.999 else Vector3.FORWARD
	var sum := Vector3.ZERO
	for turn in [0.0, PI * 0.5, PI, PI * 1.5]:
		var d := flat.rotated(Vector3.UP, turn)
		sum += SkyLight.radiance((d + Vector3(0, 0.06, 0)).normalized(), s)
	sum *= adapt / 4.0
	horizon = Color(sum.x, sum.y, sum.z)


func _rain() -> void:
	rain = GPUParticles3D.new()
	rain.amount = 10000
	rain.lifetime = 1.4
	rain.preprocess = 1.4
	rain.local_coords = false
	rain.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(22, 1, 22)
	process.direction = Vector3(0, -1, 0)
	process.spread = 2.0
	process.initial_velocity_min = 9.0
	process.initial_velocity_max = 11.0
	process.gravity = Vector3(0, -2, 0)
	rain.process_material = process
	var streak := QuadMesh.new()
	streak.size = Vector2(0.01, 0.7)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.albedo_color = Color(0.78, 0.82, 0.88, 0.22)
	m.disable_receive_shadows = true
	# Drops right by the lens would be bars across the view: they fade in from a metre and a half.
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 1.5
	m.distance_fade_max_distance = 5.0
	streak.material = m
	rain.draw_pass_1 = streak
	rain.emitting = false
	add_child(rain)


func _step_rain(camera: Camera3D, blowing: Vector2) -> void:
	var falling: float = now.rain
	rain.emitting = falling > 0.03
	rain.amount_ratio = clampf(falling, 0.0, 1.0)
	rain.global_position = camera.global_position + Vector3(0, 13, 0) - camera.global_basis.z * 8.0
	(rain.process_material as ParticleProcessMaterial).gravity = Vector3(blowing.x * now.wind * 0.6, -2, blowing.y * now.wind * 0.6)
	var m := (rain.draw_pass_1 as QuadMesh).material as StandardMaterial3D
	m.albedo_color = Color(0.78, 0.82, 0.88).darkened(lerpf(0.85, 0.0, now.daylight)) * Color(1, 1, 1, 0.16)


## A tile's lamp posts, by their placements; dropped with the tile.
func add_lamps(key: Vector3i, placements: Array) -> void:
	var heads := PackedVector3Array()
	for t: Transform3D in placements:
		heads.append(t * LAMP_HEAD)
	lamps[key] = heads


func remove_lamps(key: Vector3i) -> void:
	lamps.erase(key)


func _place_lamps(eye: Vector3) -> void:
	var lit: float = now.lights
	var near: Array = []
	if lit > 0.01:
		for key in lamps:
			for head: Vector3 in lamps[key]:
				var d := head.distance_squared_to(eye)
				if d < 140.0 * 140.0:
					near.append([d, head])
		near.sort_custom(func(a, b): return a[0] < b[0])
	for i in lamp_pool.size():
		var lamp := lamp_pool[i]
		lamp.visible = i < near.size()
		if lamp.visible:
			lamp.global_position = near[i][1] - Vector3(0, 0.25, 0)
			lamp.light_energy = 2.2 * lit


## Each rider's front light, a white beam down the road, and a red rear light, on while the lights are; on a wet road,
## spray off the back wheel once they're moving.
func _rider_lights(riders: Array, delta: float) -> void:
	var lit: float = now.lights
	for r in riders.size():
		var pieces: Array = riders[r]
		if pieces.is_empty():
			continue
		var frame: Node3D = pieces[0]
		if not rider_lights.has(frame):
			rider_lights[frame] = _make_rider_lights(frame)
		var kit: Array = rider_lights[frame]
		var front: SpotLight3D = kit[0]
		front.visible = lit > 0.05
		front.light_energy = front.get_meta("energy") * lit
		var rear: MeshInstance3D = kit[1]
		rear.visible = lit > 0.05
		(rear.mesh.surface_get_material(0) as StandardMaterial3D).albedo_color = Color(1.0, 0.05, 0.03) * (1.0 + 5.0 * lit)
		var spray: GPUParticles3D = kit[2]
		var speed := frame.global_position.distance_to(spray.get_meta("last", frame.global_position)) / maxf(delta, 0.001)
		spray.set_meta("last", frame.global_position)
		spray.emitting = now.wetness > 0.3 and speed > 3.0
		spray.amount_ratio = clampf(now.wetness * speed / 12.0, 0.0, 1.0)


func _make_rider_lights(frame: Node3D) -> Array:
	var front := SpotLight3D.new()
	front.light_color = Color(0.95, 0.97, 1.0)
	front.spot_range = 32.0
	front.spot_angle = 24.0
	front.spot_attenuation = 0.8
	front.set_meta("energy", 3.5)
	front.position = Vector3(0, 0.98, -0.78)
	front.rotation = Vector3(deg_to_rad(-9.0), 0, 0)
	front.visible = false
	frame.add_child(front)
	# The rear light only glows: a light cast from it would redden the rider's own legs.
	var rear := MeshInstance3D.new()
	var lens := SphereMesh.new()
	lens.radius = 0.022
	lens.height = 0.03
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.05, 0.03)
	lens.material = glow
	rear.mesh = lens
	rear.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rear.position = Vector3(0, 0.78, 0.38)
	rear.visible = false
	frame.add_child(rear)
	return [front, rear, _spray(frame)]


## A fine mist thrown up and back off the rear tyre.
func _spray(frame: Node3D) -> GPUParticles3D:
	var spray := GPUParticles3D.new()
	spray.amount = 90
	spray.lifetime = 0.6
	spray.local_coords = false
	spray.position = Vector3(0, 0.2, 0.55)
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0, 0.6, 1)
	process.spread = 25.0
	process.initial_velocity_min = 1.5
	process.initial_velocity_max = 3.0
	process.gravity = Vector3(0, -6, 0)
	process.scale_min = 0.6
	process.scale_max = 1.6
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.5))
	fade.set_color(1, Color(1, 1, 1, 0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	spray.process_material = process
	var puff := QuadMesh.new()
	puff.size = Vector2(0.12, 0.12)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.85, 0.88, 0.9, 0.35)
	m.roughness = 1.0
	puff.material = m
	spray.draw_pass_1 = puff
	spray.emitting = false
	frame.add_child(spray)
	return spray
