# What frames a polder road while its land stays open: reeds along the ditches beside it (RoadBanks in the app digs
# them), and along some stretches a row of pollard willows on the ditch's far bank or a post-and-wire fence, found
# from the ground itself so they follow wherever the app put a ditch.
class_name PolderEdges
extends RefCounted

## Roadside metres (the ground's uv.x) of a ditch's banks and its middle, as RoadBanks digs them.
const DITCH := Vector2(9.8, 13.4)
const DITCH_MIDDLE := 11.6
## Where a ditch's far bank carries its willows, and where a fence runs: beyond a ditch, or by a dry verge.
const WILLOW_LINE := 14.9
const WILLOW_STEP := 6.5
const FENCE_LINE := Vector2(14.3, 10.4)
const POST_STEP := 3.2
## ground_cover.gd's reed and verge greens (sRGB).
const REED := Color(0.56, 0.6, 0.28)
const VERGE := Color(0.36, 0.48, 0.16)

var pollards: Array[Mesh] = []


func _init() -> void:
	pollards = Clumps.pollards(3, Color(0.7, 0.8, 0.58))


## A tuft at x, z in a ditch beside a polder road: null if the point isn't on one (the caller plants as usual), [] for
## nothing (open water), else the tuft as the cover's card entry: reeds down the banks and in clumps in the water.
func reed(cover: Node, x: float, z: float, s: Array, rng: RandomNumberGenerator) -> Variant:
	if s.is_empty() or (s[2] as Vector2).y < 0.5:
		return null
	var roadside := fmod((s[2] as Vector2).x, 100.0)
	if roadside < DITCH.x - 0.2 or roadside > DITCH.y + 0.4 or cover.on_road(x, z, 0.2):
		return null
	var g := [s[0], s[1], s[2], roadside, (s[2] as Vector2).y]
	var drop := -float(cover._bank_rise(x, z, g))
	if drop < 0.12:
		return null
	# The bed is under water: reeds stand there only in clumps.
	if drop > 0.7 and cover.detail.get_noise_2d(x * 0.6, z * 0.6) < 0.15:
		return []
	var size := rng.randf_range(0.8, 1.25) * (1.15 if drop > 0.5 else 1.0)
	var tone: Color = cover._drift(Vector2(x, z), REED.lerp(VERGE, 0.35).srgb_to_linear())
	var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * rng.randf_range(0.85, 1.15), size))
	return [Transform3D(basis, Vector3(x, float(s[0]) - 0.05, z)), tone, Color(0, rng.randf_range(0.3, 0.6), rng.randf(), 0.0),
		Blades.Kind.REED]


## Willows and fences along the polder roads in a chunk, found from a 4 m grid of the ground's road distance.
func rows(cover: Node, groups: Dictionary, origin: Vector2, size: float, rng: RandomNumberGenerator) -> void:
	for gj in int(size / 4.0):
		for gi in int(size / 4.0):
			var cx := origin.x + (gi + 0.5) * 4.0
			var cz := origin.y + (gj + 0.5) * 4.0
			var c: Array = cover.sample(cx, cz)
			if c.is_empty() or (c[2] as Vector2).y < 0.5:
				continue
			var r0 := fmod((c[2] as Vector2).x, 100.0)
			if r0 < 8.0 or r0 > 18.0:
				continue
			var grad := Vector2(cover._roadside(cx + 1.5, cz) - cover._roadside(cx - 1.5, cz),
				cover._roadside(cx, cz + 1.5) - cover._roadside(cx, cz - 1.5)) / 3.0
			if grad.length() < 0.6:
				continue
			var n := grad.normalized()
			# Is there a ditch on this side here: the ground at its middle well below the shoulder's.
			var mid: Array = cover.sample(cx + n.x * (DITCH_MIDDLE - r0), cz + n.y * (DITCH_MIDDLE - r0))
			var shoulder: Array = cover.sample(cx + n.x * (9.0 - r0), cz + n.y * (9.0 - r0))
			var ditch := not mid.is_empty() and not shoulder.is_empty() and float(shoulder[0]) - float(mid[0]) > 0.5
			# One choice per side of the road and 120 m along it.
			var t := Vector2(-n.y, n.x)
			var block: float = cover._hash(Vector2(floorf((Vector2(cx, cz) - n * r0).dot(t) / 120.0), floorf((Vector2(cx, cz) - n * r0).dot(n) / 40.0) + 0.37))
			if ditch and block < 0.45:
				_row(cover, groups, cx, cz, r0, n, WILLOW_LINE, WILLOW_STEP, true, rng)
			elif (ditch and block < 0.75) or (not ditch and block < 0.3):
				_row(cover, groups, cx, cz, r0, n, FENCE_LINE.x if ditch else FENCE_LINE.y, POST_STEP, false, rng)


## Willows or fence posts (with their wires back to the last post) whose places fall in the 4 m cell round cx, cz: at
## `line` metres from the road, at whole multiples of `step` along it, so neighbouring cells carry on one row.
func _row(cover: Node, groups: Dictionary, cx: float, cz: float, r0: float, n: Vector2, line: float, step: float, willow: bool,
		rng: RandomNumberGenerator) -> void:
	var t := Vector2(-n.y, n.x)
	var p0 := Vector2(cx, cz) + n * (line - r0)
	var s0 := p0.dot(t)
	for k in range(floori((s0 - 4.0) / step), ceili((s0 + 4.0) / step) + 1):
		var p := p0 + t * (k * step - s0)
		if p.x - cx < -2.0 or p.x - cx >= 2.0 or p.y - cz < -2.0 or p.y - cz >= 2.0:
			continue
		var g: Array = cover.sample(p.x, p.y)
		if g.is_empty() or cover.on_road(p.x, p.y, 1.0):
			continue
		var h := float(g[0])
		if willow:
			# The odd gap where a willow has gone.
			if cover._hash(Vector2(k, p0.dot(n) * 0.1)) < 0.12:
				continue
			var size: float = 0.85 + 0.3 * cover._hash(Vector2(k + 0.5, 3.0))
			var basis := Basis(Vector3.UP, cover._hash(Vector2(k, 7.0)) * TAU).scaled(Vector3.ONE * size)
			cover._add(groups, pollards[k % pollards.size()], Transform3D(basis, Vector3(p.x, h - 0.1, p.y)))
		else:
			var post: Mesh = cover.farm.post
			cover._add(groups, post, Transform3D(Basis(Vector3(t.x, 0, t.y), sin(k * 1.7) * 0.04), Vector3(p.x, h + 0.5, p.y)))
			var back := p - t * step
			var gb: Array = cover.sample(back.x, back.y)
			if gb.is_empty():
				continue
			for wire_h in Farm.WIRES:
				var a := Vector3(back.x, float(gb[0]) + wire_h, back.y)
				var b := Vector3(p.x, h + wire_h, p.y)
				var basis := Basis.looking_at(b - a, Vector3.UP).scaled(Vector3(1, 1, a.distance_to(b)))
				cover._add(groups, cover.farm.wire, Transform3D(basis, (a + b) * 0.5))
