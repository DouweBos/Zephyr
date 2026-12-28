# Birds round the rider: gulls wheeling over the harbours and quays, a flock of small birds sweeping low over open
# ground, and a buzzard circling high over the mountains. One MultiMesh, moved on the CPU (under a hundred birds).
class_name LifeBirds
extends MultiMeshInstance3D

const GULLS := 14
const FLOCK := 26
const MAX := GULLS * 2 + FLOCK + 2
## Gulls show over harbours within this distance of the camera.
const HARBOUR_REACH := 900.0
## The small birds keep to ground below this height, the buzzard above it.
const HIGH_GROUND := 220.0

var life: Life
## Quays and moored boats seen in the tiles, by tile: where the gulls gather.
var harbours := {}
var flock_anchor := Vector3(INF, 0, INF)
var flock_ground := 0.0


func _init(owner_life: Life) -> void:
	life = owner_life
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/life/bird.gdshader")
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = LifeMeshes.bird(material)
	multimesh.instance_count = MAX
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Moved every frame, so never culled by a stale box.
	custom_aabb = AABB(Vector3(-1e5, -1e3, -1e5), Vector3(2e5, 1e4, 2e5))


func harbour(tile: Node3D, placements: Array) -> void:
	if placements.is_empty():
		return
	var middle := Vector3.ZERO
	for t: Transform3D in placements:
		middle += t.origin
	harbours[tile] = middle / placements.size()


func _process(_delta: float) -> void:
	var view := life.view
	if view.riders.is_empty() or view.riders[0].is_empty():
		return
	var rider: Vector3 = view.riders[0][0].global_position
	var eye: Vector3 = view.camera.global_position
	var t := Time.get_ticks_msec() / 1000.0
	var n := 0
	# The two nearest harbours in reach.
	var near := []
	for tile: Variant in harbours.keys():
		if not is_instance_valid(tile):
			harbours.erase(tile)
			continue
		var at: Vector3 = harbours[tile]
		if at.distance_to(eye) < HARBOUR_REACH:
			near.append(at)
	near.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_to(eye) < b.distance_to(eye))
	for h in mini(2, near.size()):
		var centre: Vector3 = near[h]
		for k in GULLS:
			var ph := float(k) * 2.4 + h * 7.0
			var r := 12.0 + fmod(k * 13.7, 36.0)
			var a := t * (0.18 + fmod(k * 0.37, 0.2)) * (1.0 if k % 3 else -1.0) + ph
			var p := centre + Vector3(cos(a) * r, 8.0 + fmod(k * 7.3, 20.0) + sin(t * 0.3 + ph) * 3.0, sin(a) * r)
			# Banked into the turn, as circling birds are, so their wings show from below.
			_bird(n, p, Vector3(-sin(a), 0, cos(a)) * (1.0 if k % 3 else -1.0), 0, ph, 1.6, 0.5 if k % 3 else -0.5)
			n += 1
	if rider.y < HIGH_GROUND:
		n = _flock(n, rider, t)
	else:
		# A buzzard circling over the slope ahead.
		var ahead: Vector3 = rider + (-view.camera.global_basis.z * Vector3(1, 0, 1)).normalized() * 140.0
		for k in 2:
			var a := t * 0.12 + k * 2.5
			var p: Vector3 = ahead + Vector3(cos(a) * 45.0, 70.0 + k * 25.0, sin(a) * 45.0)
			_bird(n, p, Vector3(-sin(a), 0, cos(a)), 2, k * 3.0, 1.8, 0.4)
			n += 1
	multimesh.visible_instance_count = n


## A flock wheeling over the ground near the rider, settling somewhere new once they've ridden on.
func _flock(n: int, rider: Vector3, t: float) -> int:
	var still: bool = life.look.size() == 6
	if still:
		# A still (--life-look) frames the flock where it looks.
		flock_anchor = Vector3(life.look[3], 0, life.look[5])
		flock_ground = life.look[4] - 7.0
	elif Vector2(rider.x - flock_anchor.x, rider.z - flock_anchor.z).length() > 320.0:
		var forward: Vector3 = -life.view.camera.global_basis.z
		var side := Vector3(-forward.z, 0, forward.x)
		flock_anchor = rider + forward * 90.0 + side * (40.0 if int(t) % 2 == 0 else -40.0)
		var ground: Array = life.view.grass.sample(flock_anchor.x, flock_anchor.z)
		flock_ground = ground[0] if not ground.is_empty() else rider.y
	var roam := 0.1 if still else 1.0
	var centre: Vector3 = flock_anchor + Vector3(sin(t * 0.21) * 70.0, 0, sin(t * 0.13 + 1.0) * 50.0) * roam
	centre.y = flock_ground + 7.0 + sin(t * 0.4) * 3.0
	var heading := Vector3(cos(t * 0.21) * 70.0 * 0.21, 0, cos(t * 0.13 + 1.0) * 50.0 * 0.13).normalized()
	for k in FLOCK:
		var ph := float(k) * 1.7
		var offset := Vector3(sin(t * 0.9 + ph) * 6.0 + fmod(k * 3.1, 9.0) - 4.5, sin(t * 1.3 + ph) * 1.5,
			cos(t * 0.8 + ph) * 6.0 + fmod(k * 5.3, 11.0) - 5.5)
		# Lapwing- and jackdaw-sized, big enough to read from the saddle.
		_bird(n, centre + offset, heading, 1, ph, 0.65, sin(t * 0.7 + ph) * 0.6)
		n += 1
	return n


func _bird(i: int, at: Vector3, heading: Vector3, kind: int, phase: float, size: float, bank := 0.0) -> void:
	var basis := Basis.looking_at(heading if heading.length() > 0.01 else Vector3.FORWARD, Vector3.UP)
	basis = (basis * Basis(Vector3.BACK, bank)).scaled(Vector3.ONE * size)
	multimesh.set_instance_transform(i, Transform3D(basis, at))
	multimesh.set_instance_custom_data(i, Color(kind / 4.0 + 0.01, fmod(phase, 1.0), 0, 0))
