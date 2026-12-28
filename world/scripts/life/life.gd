# The island's life in Zephyr World: the fans, animals, yachts, flags, bunting and windmill sails the app places in each
# tile (WorldLife), drawn as instanced models that move in their shaders, with the moored boats bobbing, the sails
# turning with the wind and birds overhead (LifeBirds). world_view.gd hands each tile's groups to `take`.
class_name Life
extends Node3D

# SceneryKind in the app, by raw value (LifeRecordingTests checks them).
const BOAT := 26
const QUAY := 31
const FAN := 37
const COW := 38
const SHEEP := 39
const SAILBOAT := 40
const FLAG := 41
const BUNTING := 42
const SAILS := 43
const HORSE := 44
const DIR := "res://assets/generated/life/"
## WorldLife's gestures that have models of their own, and the child's build, which has none.
const POSED := {4: "crossed", 5: "film", 6: "shout"}
const SHOULDERS := 7
const RUN := 8
const CHILD := 5
## How far a summit's runner runs alongside the rider (WorldLife.runM), and from how far behind they set off.
const RUN_M := 40.0
## ZEPHYR_WORLD_LIFE=0 leaves the life out, to measure what it costs.
static var OFF := OS.get_environment("ZEPHYR_WORLD_LIFE") == "0"
## People are drawn whole out to here, then from their far model to FAR; animals likewise to ANIMAL_NEAR.
const NEAR := 45.0
const FAR := 1400.0
const ANIMAL_NEAR := 90.0
const ANIMAL_FAR := 800.0
const CELL := 48.0
## A yacht sails round its spot at this radius and speed (m/s); WorldLife keeps the circle on open water.
const SAIL_RADIUS := 160.0
const SAIL_SPEED := 2.6

var view: Node3D
## Each build standing (near and far), the adults also arms crossed, filming and shouting (near; far they stand in the
## shader); the parent with a child on its shoulders, and the runner (make_people.py).
var people: Array = []
var people_far: Array = []
var posed := {}
var shoulders: Array = []
var runner: Mesh
## Each build's shoulder (x, height) and arm length, for the flag in a raised hand.
var builds: Array = []
## Each animal's models by kind: standing grazing, lying down (Quaternius's Farm Animals, CC0, by make_animals.py).
var animals := {}
## make_boats.py's: the yacht under sail offshore, and moored a fishing boat or the yacht with its sails stowed.
var yacht: Mesh
var moored: Array = []
var flag: Mesh
var hand_flag: Mesh
var buntings: Array = []
## Things moved on the CPU each frame: [kind, MultiMesh, base transforms, phases].
var moving: Array = []
## Fans waiting for their tile's other groups, by tile and near model: [transforms, customs, build, [near, far]].
var pending := {}
var flushing := false
var birds: LifeBirds
var sail_angle := 0.0
## --life-look=<file>: a still's camera, "from x,y,z,at x,y,z" (LifeRecordingTests writes them beside the recordings).
var look: Array = []
static var shared: Life


## The view's life, made the first time a tile comes in.
static func of(parent: Node3D) -> Life:
	if shared == null or not is_instance_valid(shared):
		shared = Life.new(parent)
	return shared


func _init(parent: Node3D) -> void:
	view = parent
	parent.add_child.call_deferred(self)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--life-look="):
			look = Array(FileAccess.get_file_as_string(arg.substr(12)).split_floats(","))
	var people_shader := ShaderMaterial.new()
	people_shader.shader = load("res://shaders/life/people.gdshader")
	for i in 8:
		people.append(_mesh(DIR + "person_%d.glb" % i, people_shader))
		people_far.append(_mesh(DIR + "person_%d_far.glb" % i, people_shader))
		if i != CHILD:
			for pose: int in POSED:
				posed[Vector2i(i, pose)] = _mesh(DIR + "person_%d_%s.glb" % [i, POSED[pose]], people_shader)
	shoulders = [_mesh(DIR + "person_shoulders.glb", people_shader), _mesh(DIR + "person_shoulders_far.glb", people_shader)]
	runner = _mesh(DIR + "person_runner.glb", people_shader)
	builds = JSON.parse_string(FileAccess.get_file_as_string(DIR + "people.json"))
	var shader := load("res://shaders/life/animal.gdshader")
	for kind: int in [COW, SHEEP, HORSE]:
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("species", [COW, SHEEP, HORSE].find(kind))
		var name: String = {COW: "cow", SHEEP: "sheep", HORSE: "horse"}[kind]
		animals[kind] = [_mesh(DIR + name + ".glb", m), _mesh(DIR + name + "_lying.glb", m)]
	var boat := ShaderMaterial.new()
	boat.shader = load("res://shaders/life/boat.gdshader")
	yacht = _mesh(DIR + "yacht_sailing.glb", boat)
	moored = [_mesh(DIR + "fishing_boat.glb", boat), _mesh(DIR + "yacht_moored.glb", boat)]
	var cloth := ShaderMaterial.new()
	cloth.shader = load("res://shaders/life/cloth.gdshader")
	var pole := StandardMaterial3D.new()
	pole.albedo_color = Color(0.75, 0.75, 0.73)
	pole.metallic = 0.6
	pole.roughness = 0.4
	flag = LifeMeshes.flag(5.0, Vector2(1.5, 1.0), cloth, pole)
	var stick := StandardMaterial3D.new()
	stick.albedo_color = Color(0.45, 0.33, 0.2)
	hand_flag = LifeMeshes.flag(1.25, Vector2(0.75, 0.5), cloth, stick)
	var pennants := ShaderMaterial.new()
	pennants.shader = cloth.shader
	pennants.set_shader_parameter("bunting", true)
	for scheme in 3:
		buntings.append(LifeMeshes.bunting(scheme, pennants))
	birds = LifeBirds.new(self)
	add_child(birds)


func _mesh(path: String, material: Material) -> Mesh:
	var mesh: Mesh = Look.meshes(path)[0]
	for s in mesh.get_surface_count():
		mesh.surface_set_material(s, material)
	return mesh


## Draws a tile's group of this life's kinds, returning false for the kinds world_view draws itself.
func take(tile: Node3D, group: String, placements: Array, app_models: Dictionary) -> bool:
	if OFF:
		return false
	var kind := int(group.get_slice(":", 0))
	var variant := int(group.get_slice(":", 1))
	match kind:
		FAN:
			_queue_fans(tile, variant, placements)
		COW, SHEEP, HORSE:
			# WorldLife's variant: the breed, plus 4 lying down.
			var mesh: Mesh = animals[kind][1 if variant >= 4 else 0]
			var customs := placements.map(func(t: Transform3D) -> Color:
				return Color((variant % 4) / 4.0 + 0.01, _hash(t.origin, 1), _hash(t.origin, 2), 1.0 if variant >= 4 else 0.0))
			_lod(tile, mesh, mesh, placements, customs, ANIMAL_NEAR, ANIMAL_FAR)
		SAILBOAT:
			var mmi := _multimesh(tile, yacht, placements, [Color(variant / 6.0 + 0.01, 0, 0, 0)], true)
			# Each sets off along its heading round a circle on its left (WorldLife's sailingCentre): its angle on it.
			moving.append([SAILBOAT, mmi, placements, placements.map(func(t: Transform3D) -> float:
				return atan2(-t.basis.z.x, t.basis.z.z))])
		FLAG:
			_multimesh(tile, flag, placements, [Color(variant / 8.0 + 0.01, _hash(placements[0].origin, 4), 0, 0)], true)
		BUNTING:
			_multimesh(tile, buntings[variant % buntings.size()], placements, [Color(0, _hash(placements[0].origin, 5), 0, 0)], false)
		SAILS:
			if not app_models.has(group):
				return true
			var mmi := _multimesh(tile, app_models[group], placements, [], true)
			moving.append([SAILS, mmi, placements, []])
		BOAT:
			# The app's boats lie along +x; these bows point -z.
			var turned := placements.map(func(t: Transform3D) -> Transform3D: return t * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3.ZERO))
			for m in moored.size():
				var these := turned.filter(func(t: Transform3D) -> bool: return int(_hash(t.origin, 10) * 3.0) % 2 == m)
				if these.is_empty():
					continue
				var customs := these.map(func(t: Transform3D) -> Color: return Color(_hash(t.origin, 11), 0, 0, 0))
				var mmi := _multimesh(tile, moored[m], these, customs, true)
				moving.append([BOAT, mmi, these, these.map(func(t: Transform3D) -> float: return _hash(t.origin, 6) * TAU)])
			birds.harbour(tile, placements)
		QUAY:
			birds.harbour(tile, placements)
			return false
		_:
			return false
	return true


## A tile's fans come in groups by build and gesture; they're drawn together by model once all are in. Runners
## move on their own.
func _queue_fans(tile: Node3D, variant: int, placements: Array) -> void:
	var build := variant % 8
	var pose := variant / 8
	var customs := placements.map(func(t: Transform3D) -> Color:
		return Color((pose + 0.5) / 16.0, _hash(t.origin, 7), _hash(t.origin, 8), _hash(t.origin, 9)))
	if pose == RUN:
		var mmi := _multimesh(tile, runner, placements, customs, true, NEAR * 6)
		var state := placements.map(func(t: Transform3D) -> Vector2: return Vector2(0.0, t.origin.y))
		moving.append([RUN, mmi, placements, state, customs])
		return
	var models: Array = [people[build], people_far[build]]
	if pose == SHOULDERS:
		models = shoulders
	elif posed.has(Vector2i(build, pose)):
		models = [posed[Vector2i(build, pose)], people_far[build]]
	if not pending.has(tile):
		pending[tile] = {}
	var key: int = models[0].get_instance_id()
	if not pending[tile].has(key):
		pending[tile][key] = [[], [], build, models]
	pending[tile][key][0].append_array(placements)
	pending[tile][key][1].append_array(customs)
	if not flushing:
		flushing = true
		_flush.call_deferred()


func _flush() -> void:
	flushing = false
	# Untyped until checked: a typed variable can't hold a tile freed while it waited.
	for key_tile: Variant in pending:
		if not is_instance_valid(key_tile):
			continue
		var tile: Node3D = key_tile
		var flags := []
		var flag_customs := []
		for key: int in pending[key_tile]:
			var group: Array = pending[key_tile][key]
			_lod(tile, group[3][0], group[3][1], group[0], group[1], NEAR, FAR)
			var info: Dictionary = builds[group[2]]
			var arm: float = info["arm"]
			var hand := Vector3(info["shoulder"][0] + 0.427 * arm, info["shoulder"][1] + 0.904 * arm - 0.35, 0)
			for k in group[0].size():
				var c: Color = group[1][k]
				if int(c.r * 16.0) == 3:
					flags.append(group[0][k] * Transform3D(Basis.IDENTITY, hand))
					flag_customs.append(Color(int(c.a * 6.0) / 8.0 + 0.01, c.g, 0, 0))
		if not flags.is_empty():
			_multimesh(tile, hand_flag, flags, flag_customs, false, NEAR * 3)
	pending.clear()


## Near and far models by cell, each with its custom data, the near ones casting shadows.
func _lod(tile: Node3D, near: Mesh, far: Mesh, placed: Array, customs: Array, near_end: float, far_end: float) -> void:
	var cells := {}
	for k in placed.size():
		var o: Vector3 = placed[k].origin
		var key := Vector2i(floori(o.x / CELL), floori(o.z / CELL))
		if not cells.has(key):
			cells[key] = [[], []]
		cells[key][0].append(placed[k])
		cells[key][1].append(customs[k])
	for key: Vector2i in cells:
		var cell: Array = cells[key]
		var a := _multimesh(tile, near, cell[0], cell[1], true, near_end + CELL * 0.7)
		var b := _multimesh(tile, far, cell[0], cell[1], false, far_end)
		b.visibility_range_begin = near_end + CELL * 0.7
		a.visibility_range_end_margin = 4.0
		b.visibility_range_begin_margin = 4.0


## One mesh's instances, with per-instance custom data (one colour for all when a single one is given).
func _multimesh(tile: Node3D, mesh: Mesh, placed: Array, customs: Array, shadows: bool, end := 0.0) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = not customs.is_empty()
	mm.mesh = mesh
	mm.instance_count = placed.size()
	for k in placed.size():
		mm.set_instance_transform(k, placed[k])
		if mm.use_custom_data:
			mm.set_instance_custom_data(k, customs[k] if customs.size() > 1 else customs[0])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = end
	tile.add_child(mmi)
	return mmi


## A steady random number in 0..1 for a spot.
static func _hash(p: Vector3, salt: int) -> float:
	return float(hash([roundi(p.x * 10.0), roundi(p.z * 10.0), salt]) & 0xffff) / 65535.0


func _process(delta: float) -> void:
	var rider := Vector3(0, -10000, 0)
	if not view.riders.is_empty() and not view.riders[0].is_empty():
		rider = view.riders[0][0].global_position
	RenderingServer.global_shader_parameter_set("life_rider", rider)
	if look.size() == 6:
		view.camera.look_at_from_position(Vector3(look[0], look[1], look[2]), Vector3(look[3], look[4], look[5]))
	var t := Time.get_ticks_msec() / 1000.0
	# Mills turn faster in a stronger wind (as atmosphere.gd sways the plants), idling round in a calm.
	var strength := clampf(0.35 + float(view.atmos.now.get("wind", 3.0)) / 5.0, 0.3, 2.5)
	sail_angle += delta * clampf((strength - 0.5) / 1.5, 0.12, 1.0) * 1.5
	var kept := []
	var from: Vector3 = view.camera.global_position
	for entry: Array in moving:
		if not is_instance_valid(entry[1]):
			continue
		var mmi: MultiMeshInstance3D = entry[1]
		kept.append(entry)
		if not _near(entry[2], from):
			continue
		if entry[0] == RUN:
			_run(entry, rider)
			continue
		var mm := mmi.multimesh
		var base: Array = entry[2]
		for k in base.size():
			var b: Transform3D = base[k]
			match entry[0]:
				SAILS:
					mm.set_instance_transform(k, b * Transform3D(Basis(Vector3.BACK, sail_angle + k), Vector3.ZERO))
				BOAT:
					var ph: float = entry[3][k]
					var bob := Basis(Vector3.RIGHT, sin(t * 0.9 + ph) * 0.03) * Basis(Vector3.BACK, sin(t * 0.7 + ph * 2.0) * 0.05)
					mm.set_instance_transform(k, Transform3D(b.basis * bob, b.origin + Vector3(0, sin(t * 1.1 + ph) * 0.12, 0)))
				SAILBOAT:
					var ph: float = entry[3][k]
					var a := -t * SAIL_SPEED / SAIL_RADIUS + ph
					var at := b.origin + (Vector3(cos(a), 0, sin(a)) - Vector3(cos(ph), 0, sin(ph))) * SAIL_RADIUS
					# Bow along the circle (-z forward), heeled to leeward, pitching on the swell.
					var ahead := Vector3(sin(a), 0, -cos(a))
					var heading := Basis.looking_at(ahead, Vector3.UP)
					var heel := Basis(Vector3.BACK, 0.2 + sin(t * 0.5 + ph) * 0.04) * Basis(Vector3.RIGHT, sin(t * 0.8 + ph) * 0.04)
					mm.set_instance_transform(k, Transform3D(heading * heel, at + Vector3(0, sin(t * 0.9 + ph) * 0.15, 0)))
	moving = kept


## Summit runners: each sets off up its verge as the rider comes level, keeping just ahead beside them for RUN_M,
## then stops and watches them go; back at its spot once the rider's long gone. WorldLife keeps the line on the verge.
func _run(entry: Array, rider: Vector3) -> void:
	var mm: MultiMesh = entry[1].multimesh
	for k in entry[2].size():
		var b: Transform3D = entry[2][k]
		var state: Vector2 = entry[3][k]
		var ahead := -b.basis.z.normalized()
		var along := (rider - b.origin).dot(ahead)
		var running := 0.0
		if rider.distance_to(b.origin) > 250.0:
			state = Vector2(0.0, b.origin.y)
		elif along > -2.5 and state.x < RUN_M and (rider - b.origin).length() < RUN_M + 20.0:
			var s := clampf(along + 2.5, 0.0, RUN_M)
			if s > state.x:
				state = Vector2(s, rider.y)
				running = 1.0
		# A still holds the stride of a runner caught alongside.
		if look.size() == 6 and state.x > 0.0 and state.x < RUN_M:
			running = 1.0
		entry[3][k] = state
		var c: Color = entry[4][k]
		mm.set_instance_custom_data(k, Color(c.r, running, c.b, c.a))
		mm.set_instance_transform(k, Transform3D(b.basis, Vector3(b.origin.x, state.y, b.origin.z) + ahead * state.x))


## Within 3 km of the camera, worth moving.
static func _near(placed: Array, eye: Vector3) -> bool:
	return not placed.is_empty() and (placed[0] as Transform3D).origin.distance_to(eye) < 3000.0
