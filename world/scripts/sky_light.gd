# The sky shader's air (atmosphere.gdshaderinc) on the CPU: the sunlight left after crossing it and the sky's colour
# overhead, so the sun's light, the clouds' lighting and the twilight exposure all agree with the sky drawn.
class_name SkyLight
extends RefCounted

const EARTH := 6360e3
const AIR_TOP := 6460e3
const EYE_HEIGHT := 200.0
const SUN_E := 20.0
const MULTI := Vector3(0.45, 0.75, 1.12)
const RAYLEIGH := Vector3(5.802e-6, 13.558e-6, 33.1e-6)
const MIE_SCATTER := 3.996e-6
const MIE_EXTINCT := 4.44e-6
const OZONE := Vector3(0.650e-6, 1.881e-6, 0.085e-6)


static func _far(o: Vector3, d: Vector3, r: float) -> float:
	var b := o.dot(d)
	var c := o.dot(o) - r * r
	return -b + sqrt(maxf(b * b - c, 0.0))


static func _density(h: float) -> Vector3:
	return Vector3(exp(-h / 8000.0), exp(-h / 1200.0), maxf(0.0, 1.0 - absf(h - 25000.0) / 15000.0))


static func _extinction(d: Vector3) -> Vector3:
	return RAYLEIGH * d.x + Vector3.ONE * MIE_EXTINCT * d.y + OZONE * d.z


static func _exp(v: Vector3) -> Vector3:
	return Vector3(exp(-v.x), exp(-v.y), exp(-v.z))


static func _depth_to_sun(p: Vector3, s: Vector3) -> Vector3:
	var r := p.length()
	var horizon := -sqrt(maxf(1.0 - EARTH * EARTH / (r * r), 0.0))
	var lit := smoothstep(horizon - 0.006, horizon + 0.006, (p / r).dot(s))
	if lit <= 0.0:
		return Vector3.ONE * 1e3
	var dt := _far(p, s, AIR_TOP) / 6.0
	var sum := Vector3.ZERO
	for i in 6:
		sum += _density((p + s * dt * (i + 0.5)).length() - EARTH)
	return _extinction(sum * dt) - Vector3.ONE * log(lit)


## Sunlight left at height `h` from a sun at `s`, of unit illuminance.
static func transmittance(h: float, s: Vector3) -> Vector3:
	return _exp(_depth_to_sun(Vector3(0, EARTH + h, 0), s.normalized()))


## The sky's radiance along `v` for a sun at `s`, in the world's light units.
static func radiance(v: Vector3, s: Vector3) -> Vector3:
	s = s.normalized()
	var o := Vector3(0, EARTH + EYE_HEIGHT, 0)
	var length := minf(_far(o, v, AIR_TOP), 400e3)
	var c := v.dot(s)
	var phase_r := 0.0596831 * (1.0 + c * c)
	var g := 0.8
	var phase_m := 0.1193662 * (1.0 - g * g) * (1.0 + c * c) / ((2.0 + g * g) * pow(1.0 + g * g - 2.0 * g * c, 1.5))
	var optical := Vector3.ZERO
	var single := Vector3.ZERO
	var multi := Vector3.ZERO
	for i in 16:
		var f := (i + 0.5) / 16.0
		var dt := length * 2.0 * f / 16.0
		var p := o + v * length * f * f
		var d := _density(p.length() - EARTH)
		var ext := _extinction(d) * dt
		var light := _exp(_depth_to_sun(p, s))
		var seen := _exp(optical + ext * 0.5) * dt
		optical += ext
		var scatter_r := RAYLEIGH * d.x
		var scatter_m := MIE_SCATTER * d.y
		single += seen * light * (scatter_r * phase_r + Vector3.ONE * scatter_m * phase_m)
		multi += seen * light * (scatter_r + Vector3.ONE * scatter_m) * 0.0796
	return (single + multi * MULTI) * SUN_E


## The sun's colour at the ground by its direction: white overhead, amber low down, deep orange as it sets. Most of the
## air's reddening (its 0.8th power): the eye's white balance follows the light, so a setting sun reads orange, not red.
static func sun_colour(s: Vector3) -> Color:
	var t := transmittance(EYE_HEIGHT, Vector3(s.x, maxf(s.y, 0.01), s.z).normalized())
	var top := maxf(t.x, 1e-6)
	return Color(1.0, maxf(pow(t.y / top, 0.8), 0.5), maxf(pow(t.z / top, 0.8), 0.25))
