# Zephyr World: draws the island Zephyr streams to it, in its painted materials under real light.
# Replay a recording:  Godot --path world -- --replay=<file.zwl[.gz]> [--shot=<png>] [--atmosphere=<file.zwl>] [--tilt=<pitch>:<yaw>]
#                      [--frames=<n>] [--find=<kind>[:<metres>]] [--dolly=<m/s>:<dir>] [--check-scatter]
# Ride:                Godot --path world -- --port=<port>   (started by Zephyr, which listens on localhost)
extends Node3D

const LinkReaderScript := preload("res://scripts/link_reader.gd")
const Scatter := preload("res://scripts/ground_cover.gd")
const FilmScript := preload("res://scripts/film.gd")
const ScatterCheck := preload("res://scripts/scatter_check.gd")

# SceneryKind in the app, by raw value.
enum Kind { BROADLEAF, SHRUB, CONIFER, POPLAR, ROCK, HOUSE, WINDMILL, LIGHTHOUSE, LAMP_POST, STONE_WALL, RAILING,
	KM_MARKER, HAIRPIN_SIGN, SUMMIT_TOWER, PIER, DECK, PYLON, CABLE,
	BELFRY, CHAPEL, BEACON, FORT, REFUGE, MARKET_HALL, SPRINT_BANNER, CLIMB_BANNER, BOAT, FAR_HOUSE,
	SEGMENT_BOARD, START_LINE, FINISH_LINE, QUAY, PARAPET, SNOW_POLE, VINE_BLOCK, TUSSOCK, POOL }

var shot_path := ""
## ZEPHYR_WORLD_FILM=<folder>: a live ride saves a small still there every sixth frame, to look back over the motion.
var film := ""
var shot_frame := 150
## --check-scatter: at the shot, print how far the near tufts stand off the terrain, and fail over 0.3 m.
var check_scatter := false
var frames := 0
var reader := LinkReaderScript.new()
## Tiles and their removals from the link, in order, built a few milliseconds' worth a frame (more the longer the queue,
## so it keeps up): a burst of them (a fast descent, a sped-up ride) then never holds a frame up for long.
var tile_queue: Array = []
const TILE_BUDGET_USEC := 4000
const TILE_BUDGET_PER_QUEUED_USEC := 1500
const TILE_BUDGET_MAX_USEC := 30000
var camera := Camera3D.new()
var world_environment: WorldEnvironment
## The hour and weather Zephyr sends; --atmosphere=<file.zwl> lays one over a replay.
var atmos: Atmos
var atmosphere_file := ""
var sun: DirectionalLight3D
var sea := MeshInstance3D.new()
var terrain_material := Look.terrain_material()
var road_material := Look.road_material()
## The app's own models, by "kind:variant", for kinds Zephyr World has none of its own for.
var app_models := {}
## Zephyr World's models by kind, each scaled to the app model's height when placed.
var own_models := {}
## The modelled buildings and props (assets/models) by "kind:variant", with their levels.
var modelled := {}
## Each own tree model's impostor, drawn in its place far off.
var far_models := {}
var impostors: Impostor
var tiles := {}
## Impostors of the broadleaf and conifer trees, for the woods out to the horizon.
var horizon_kinds: Array = []
## Each rider's pieces, in the order the app sends their transforms.
var riders: Array[Array] = []
## Each rider's MakeHuman body, when the generated one is there.
var bodies := {}
var link_version := 0
## --standing=<0..1> holds every rider at that much out of the saddle, to look at the pose in a still frame.
var standing_override := -1.0
## --sprint=<0..1> holds every rider out of the saddle sprinting by that much.
var sprint_override := -1.0
var bikes := {}
## The rider's Garage look by rider index (the app's WorldLink.look), sent before their rider; bots have none.
var looks := {}
var tags := NameTags.new()
var stills := Stills.new()
var grass := Scatter.new()
var link := StreamPeerTCP.new()
var linked := false
## A replay framed on the lead rider from the side, to look at the riders up close.
var closeup := ""
var closeup_rider := 0
## --tilt=<pitch>[:<yaw>] turns a replay's camera by that many degrees, to look at the sky or along the woods.
var tilt := Vector2.ZERO
## --dolly=<m/s>:<dir> drives a replay's camera ahead at that speed, saving each frame there, to see shimmer in motion.
var dolly := []
## Covers a ride's view until its first frame and the tiles round it are in, so it opens on the road, not the void.
var veil: ColorRect
var framed := false
var last_tile := 0
## Started by Zephyr to draw into its window: the native extension hides this one and shares the layer it draws into.
var embedded := OS.get_environment("ZEPHYR_WORLD_EMBED") == "1"
var surface_sent := false
## Tiles built since the ride began, reported to Zephyr as they change for its loading progress.
var tiles_built := 0
var tiles_reported := 0
## --find=<kind>[:<metres>] turns a replay's camera onto the nearest placement of that SceneryKind, from that far off.
var find_kind := -1
var find_range := 25.0
var found: Array[Transform3D] = []
## The ride's camera this frame (the app's RideCamera, by its place in allCases): 1 is the rider's eye, 2 roadside.
var view_mode := 0
const CHASE_VIEW := 0
const FIRST_PERSON_VIEW := 1
const ROADSIDE_VIEW := 2


func _ready() -> void:
	var replay := ""
	var port := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			port = int(arg.substr(7))
		if arg.begins_with("--shot="):
			shot_path = arg.substr(7)
		elif arg.begins_with("--standing="):
			standing_override = float(arg.substr(11))
		elif arg.begins_with("--sprint="):
			sprint_override = float(arg.substr(9))
		elif arg.begins_with("--atmosphere="):
			atmosphere_file = arg.substr(13)
		elif arg.begins_with("--replay="):
			replay = arg.substr(9)
		elif arg.begins_with("--frames="):
			# A replay held this long before its shot, for ZEPHYR_WORLD_FILM's frame times.
			shot_frame = int(arg.substr(9))
		elif arg.begins_with("--find="):
			var spec := arg.substr(7).split(":")
			find_kind = int(spec[0])
			find_range = float(spec[1]) if spec.size() > 1 else find_range
		elif arg.begins_with("--tilt="):
			var turn := arg.substr(7).split(":")
			tilt = Vector2(float(turn[0]), float(turn[1]) if turn.size() > 1 else 0.0)
		elif arg == "--check-scatter":
			check_scatter = true
		elif arg.begins_with("--dolly="):
			dolly = arg.substr(8).split(":")
		elif arg.begins_with("--closeup"):
			var spec := arg.trim_prefix("--closeup").trim_prefix("=").split(":")
			closeup = spec[0] if spec[0] in ["front", "profile", "portrait", "rear", "hands", "nape"] else "side"
			closeup_rider = int(spec[1]) if spec.size() > 1 else 0
	world_environment = Look.environment(self)
	Stylized.vignette(self)
	film = OS.get_environment("ZEPHYR_WORLD_FILM")
	sun = Look.sun(self)
	atmos = Atmos.new(world_environment, sun)
	add_child(atmos)
	camera.near = 0.15
	camera.far = 40000.0
	camera.cull_mask = 0xFFFFF & ~RiderBody.FIRST_PERSON
	add_child(camera)
	camera.current = true
	add_child(_sea())
	add_child(grass)
	add_child(tags)
	add_child(stills)
	stills.done.connect(_snapped)
	_own_models()
	modelled = Modelled.all()
	if OS.get_environment("ZEPHYR_WORLD_DEBUG") == "terrain":
		terrain_material.set_shader_parameter("debug_view", 1)
	if replay != "":
		var bytes := FileAccess.get_file_as_bytes(replay)
		if replay.ends_with(".gz"):
			bytes = bytes.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
		reader.feed(bytes)
		_drain()
		if atmosphere_file != "":
			reader.feed(FileAccess.get_file_as_bytes(atmosphere_file))
			_drain()
		if not found.is_empty():
			var near := found[0]
			for t in found:
				if t.origin.distance_to(camera.position) < near.origin.distance_to(camera.position):
					near = t
			var eye := near.origin + near.basis.x.normalized() * find_range + Vector3(0, find_range * 0.35, 0)
			camera.look_at_from_position(eye, near.origin + Vector3(0, 2, 0))
			grass.follow(near.origin)
		grass.finish()
		camera.global_rotate(Vector3.UP, deg_to_rad(tilt.y))
		camera.rotate_object_local(Vector3.RIGHT, deg_to_rad(tilt.x))
	if port > 0:
		link.connect_to_host("127.0.0.1", port)
		# A ride's renderer is started by Zephyr, so a test shot comes through the environment, later in the ride.
		shot_path = OS.get_environment("ZEPHYR_WORLD_SHOT")
		shot_frame = 900
		if embedded:
			# Off screen, the window's layer isn't paced by the display; frames past its refresh rate are never seen.
			var hz := DisplayServer.screen_get_refresh_rate()
			Engine.max_fps = roundi(hz) if hz > 0.0 else 60
		else:
			get_window().mode = Window.MODE_MAXIMIZED
		_add_veil()


func _drain(budgeted := false) -> void:
	var message := reader.next()
	while not message.is_empty():
		if budgeted and message[0] == LinkReaderScript.TILE_REMOVE and _unqueue(message[1]):
			pass
		elif budgeted and message[0] in [LinkReaderScript.TILE, LinkReaderScript.TILE_REMOVE]:
			tile_queue.append(message)
		else:
			_apply(message[0], LinkReaderScript.Payload.new(message[1]))
		message = reader.next()


## A tile dropped before it was built is never built: true if the removal's tile was still queued (and is now gone).
func _unqueue(removal: PackedByteArray) -> bool:
	for i in range(tile_queue.size() - 1, -1, -1):
		var queued: Array = tile_queue[i]
		if queued[0] == LinkReaderScript.TILE and queued[1].slice(0, 9) == removal.slice(0, 9):
			tile_queue.remove_at(i)
			return not tiles.has(LinkReaderScript.Payload.new(removal).key())
	return false


## Builds queued tiles until this frame's budget is spent, at least one a frame.
func _build_tiles() -> void:
	var start := Time.get_ticks_usec()
	var budget := mini(TILE_BUDGET_USEC + TILE_BUDGET_PER_QUEUED_USEC * tile_queue.size(), TILE_BUDGET_MAX_USEC)
	while not tile_queue.is_empty():
		var message: Array = tile_queue.pop_front()
		_apply(message[0], LinkReaderScript.Payload.new(message[1]))
		# Under the opening veil nobody watches the frame rate: the ring round the rider goes in at once.
		if Time.get_ticks_usec() - start > (budget if veil == null else 100000):
			break


func _apply(type: int, p: LinkReaderScript.Payload) -> void:
	match type:
		LinkReaderScript.HELLO:
			link_version = p.u32()
			sea.position.y = p.f32()
			atmos.hello_sun(Vector3(p.f32(), p.f32(), p.f32()))
		LinkReaderScript.MODEL:
			var key := "%d:%d" % [p.u8(), p.u8()]
			app_models[key] = _app_model(p, key)
			if key.begins_with("%d:" % Climbs.SERAC):
				var ice := Climbs.serac(int(key.get_slice(":", 1)))
				ice.surface_set_material(0, Climbs.material(key, "paint"))
				app_models[key] = ice
		LinkReaderScript.LOOK:
			var index := p.u8()
			looks[index] = {"design": p.u8(), "sponsor": p.u8(), "helmet": p.colour(), "lens": p.colour(),
				"hair": p.colour(), "fade": p.colour(), "rims": p.u8(), "tan_walls": p.u8() == 1}
			# Older recordings stop before the hair style.
			if p.at < p.bytes.size():
				looks[index]["hair_style"] = p.u8()
		LinkReaderScript.TAGS: tags.apply(p)
		LinkReaderScript.ATMOSPHERE: atmos.read(p)
		LinkReaderScript.RIDER: _add_rider(p)
		LinkReaderScript.LAND_COVER: Look.land_cover(terrain_material, p)
		LinkReaderScript.SNAP: stills.ask(p)
		LinkReaderScript.COURSE:
			# An event's arches, lines and pen: one set per ride, replaced if it's sent again.
			var old := get_node_or_null("EventCourse")
			if old:
				old.free()
			add_child(EventCourse.from(p))
		LinkReaderScript.TILE:
			_add_tile(p)
			last_tile = frames
			tiles_built += 1
		LinkReaderScript.VIEW:
			# Points and Zephyr's scale; the hidden window's own screen scale turns them into the pixels drawn.
			var size := Vector2(p.f32(), p.f32())
			if embedded:
				get_window().size = Vector2i((size * DisplayServer.screen_get_scale(get_window().current_screen)).round())
		LinkReaderScript.TILE_REMOVE:
			var key := p.key()
			if tiles.has(key):
				tiles[key].queue_free()
				tiles.erase(key)
				atmos.remove_lamps(key)
				grass.remove_ground(key.x, Vector2i(key.y, key.z))
		LinkReaderScript.FRAME:
			framed = true
			camera.transform = p.transform()
			camera.fov = p.f32()
			for r in p.u8():
				for k in p.u8():
					var at := p.transform()
					if r < riders.size() and k < riders[r].size():
						riders[r][k].transform = at
				var standing := p.f32() if link_version >= 3 else 0.0
				var sprint := p.f32() if link_version >= 4 else 0.0
				if standing_override >= 0.0:
					standing = standing_override
				if sprint_override >= 0.0:
					standing = maxf(standing, sprint_override)
					sprint = sprint_override
				if bodies.has(r):
					bodies[r].pose(riders[r], standing, sprint)
			_set_view(p.u8() if link_version >= 9 else 0)
			sea.position.x = camera.position.x
			sea.position.z = camera.position.z
			if not riders.is_empty() and not riders[0].is_empty():
				grass.follow(riders[0][0].position)
				CameraFade.you = riders[0][0].global_position
				if closeup != "" and closeup_rider < riders.size():
					FilmScript.closeup(camera, riders[closeup_rider][0].transform, closeup)


## Through the rider's eye your own head and neck go from the main camera, the near plane comes in to the bars and
## the riders ahead fade only within a metre. A roadside camera sees nothing nearer than a metre: the verge's grass
## beside the road's edge it stands on would fill the picture.
func _set_view(mode: int) -> void:
	if mode == view_mode:
		return
	view_mode = mode
	var eye := mode == FIRST_PERSON_VIEW
	camera.near = 0.05 if eye else 1.0 if mode == ROADSIDE_VIEW else 0.15
	camera.cull_mask = 0xFFFFF & ~(RiderBody.THIRD_PERSON if eye else RiderBody.FIRST_PERSON)
	CameraFade.from_eye = eye
	CameraFade.from_chase = mode == CHASE_VIEW


func _own_models() -> void:
	impostors = Impostor.new()
	add_child(impostors)
	var species := {Kind.BROADLEAF: ["broadleaf", 3, "jolcham_oak_bark_01", Color(0.62, 0.8, 0.42), "broadleaf"],
		Kind.POPLAR: ["poplar", 2, "bark_willow", Color(0.6, 0.78, 0.4), "broadleaf"],
		Kind.SHRUB: ["shrub", 2, "jolcham_oak_bark_01", Color(0.55, 0.72, 0.36), "broadleaf"],
		Kind.CONIFER: ["conifer", 2, "pine_bark", Color(0.5, 0.66, 0.42), "conifer"]}
	for kind in species:
		var s: Array = species[kind]
		var models: Array[Mesh] = []
		for v in s[1]:
			var path := Look.GEN + "trees/%s_%d" % [s[0], v]
			var mesh := Look.tree(path + ".glb", s[2], s[3], s[4])
			models.append(mesh)
			far_models[mesh] = impostors.make(mesh)
		own_models[kind] = models
	own_models[Kind.ROCK] = Look.meshes(Look.PH + "models/rock_moss_set_01/rock_moss_set_01_1k.gltf")
	grass.trees = [own_models[Kind.BROADLEAF], own_models[Kind.CONIFER], own_models[Kind.SHRUB]]
	grass.far_models = far_models
	for kind in [Kind.BROADLEAF, Kind.CONIFER]:
		horizon_kinds.append(own_models[kind].map(func(m: Mesh) -> Mesh: return far_models[m]))


func _app_model(p: LinkReaderScript.Payload, key: String) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for i in p.u8():
		var part := p.text()
		var arrays := p.mesh()
		if arrays.is_empty():
			continue
		if part == "wall":
			Stylized.mark_trim(arrays)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, Climbs.material(key, part))
	return mesh


func _add_tile(p: LinkReaderScript.Payload) -> void:
	var key := p.key()
	var tile := Node3D.new()
	var terrain := p.mesh()
	var road := p.mesh()
	var water := p.mesh() if link_version >= 7 else []
	if not terrain.is_empty():
		var mi := MeshInstance3D.new()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, terrain)
		mi.mesh = mesh
		mi.material_override = terrain_material
		if key.x >= 2:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tile.add_child(mi)
		grass.add_ground(key.x, Vector2i(key.y, key.z), terrain)
		Horizon.woods(tile, key, terrain, horizon_kinds, grass.woods)
	if not road.is_empty():
		var st := SurfaceTool.new()
		var raw := ArrayMesh.new()
		raw.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, road)
		st.create_from(raw, 0)
		st.generate_tangents()
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = road_material
		tile.add_child(mi)
		if key.x == 0:
			grass.add_road(road)
	if not water.is_empty():
		var mi := MeshInstance3D.new()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, water)
		mi.mesh = mesh
		mi.material_override = sea.mesh.material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tile.add_child(mi)
	var groups := {}
	for i in p.u32():
		var kind := p.u8()
		var variant := p.u8()
		var at := p.transform()
		var group := "%d:%d" % [kind, variant]
		if kind == find_kind:
			found.append(at)
		if not groups.has(group):
			groups[group] = []
		groups[group].append(at)
		if kind == Kind.QUAY and key.x == 0:
			# Grass stays off the quay's paving (QuayScenery: wall and apron behind its face).
			grass.add_slab(at, Vector2(-9.3, -3.3), Vector2(0.1, 3.3))
	if key.x == 0 and not terrain.is_empty():
		grass.refresh(Vector2i(key.y, key.z))
	for group: String in groups.keys().filter(func(g: String) -> bool: return not Life.of(self).take(tile, g, groups[g], app_models)):
		_instances(tile, group, groups[group])
	atmos.add_lamps(key, groups.get("%d:0" % Kind.LAMP_POST, []))
	if tiles.has(key):
		tiles[key].queue_free()
	tiles[key] = tile
	add_child(tile)


## One kind and variant's placements in a tile, as a MultiMesh of a modelled model, Zephyr World's own or the app's.
func _instances(tile: Node3D, group: String, placements: Array) -> void:
	var kind := int(group.get_slice(":", 0))
	var variant := int(group.get_slice(":", 1))
	var painted := kind in [Kind.HOUSE, Kind.FAR_HOUSE, Climbs.CLIMB_HOUSE, Climbs.FAR_CLIMB_HOUSE]
	if modelled.has(group):
		Modelled.place(tile, modelled[group], placements, painted)
		return
	var app_model: Mesh = app_models.get(group)
	var mesh: Mesh = app_model
	var fit := Basis.IDENTITY
	if own_models.has(kind):
		var own: Array = own_models[kind]
		mesh = own[variant % own.size()]
		if app_model != null:
			var a := app_model.get_aabb().size
			var b := mesh.get_aabb().size
			# Rocks fit their widest side, trees their height.
			var s := maxf(a.x, a.z) / maxf(b.x, b.z) if kind == Kind.ROCK else a.y / b.y
			fit = Basis.from_scale(Vector3.ONE * s)
	if mesh == null:
		return
	var placed := []
	for t: Transform3D in placements:
		placed.append(Transform3D(t.basis * fit, t.origin))
	Look.lod_instances(tile, mesh, far_models.get(mesh), placed, true, painted,
		{Kind.VINE_BLOCK: Look.VINE_RANGE, Kind.TUSSOCK: Look.TUSSOCK_RANGE}.get(kind, 0.0))


func _add_rider(p: LinkReaderScript.Payload) -> void:
	var index := p.u8()
	# Which body rides, and their frame size (already in the pieces' transforms); before version 5, by index.
	var build := p.u8() if link_version >= 5 else index
	var size := p.f32() if link_version >= 5 else 1.0
	var pieces: Array[MeshInstance3D] = []
	var dressed := RiderBody.available()
	# With the generated bike too, the app's frame, wheels and cranks give way to it; their colours carry over.
	var bike := dressed and BikeModel.available()
	var paint := Color(0.7, 0.1, 0.1)
	var bottle := Color.WHITE
	var shoe := Color.WHITE
	var kit := {}
	for k in p.u8():
		var mesh := ArrayMesh.new()
		for i in p.u8():
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(p.f32(), p.f32(), p.f32())
			m.roughness = p.f32()
			m.metallic = p.f32()
			var coat := p.f32()
			var sheen := p.u8() == 1
			var finish := p.u8()
			var cover := p.u8()
			_finish(m, finish, sheen, coat)
			# A renderer that dresses the riders itself is sent their parts' paint without the meshes.
			var arrays := p.mesh()
			# The generated body wears the kit itself, with a helmet and glasses grown to its own head.
			if dressed and cover in RiderBody.DRESSED:
				kit[cover] = m
				continue
			if bike and cover in BikeModel.SHOE_COVERS:
				if cover == 8:
					shoe = m.albedo_color
				continue
			if dressed and k == 0 and (cover in RiderBody.HEADGEAR or finish == Finish.LENS):
				continue
			if bike and k == 0 and cover == 255:
				if finish == Finish.PAINT:
					paint = m.albedo_color
				elif finish == Finish.PLAIN:
					bottle = m.albedo_color
				continue
			if bike and k in [1, 2, 3] or arrays.is_empty():
				continue
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(mesh.get_surface_count() - 1, m)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		add_child(mi)
		pieces.append(mi)
	while riders.size() <= index:
		riders.append([])
	for old in riders[index]:
		old.queue_free()
	riders[index] = pieces
	if dressed:
		bodies[index] = RiderBody.new(index, build, size, pieces[0], kit, looks.get(index, {}))
		if index == 0:
			bodies[index].split_head()
	if bike:
		var accent: Color = kit[1].albedo_color if kit.has(1) else Color.WHITE
		bikes[index] = BikeModel.new(index, pieces, paint, bottle, shoe, accent, looks.get(index, {}))
	if index != 0:
		pieces[0].add_child(CameraFade.new(pieces, camera))


# The app's RiderAvatar.Finish, by raw value.
enum Finish { PLAIN, JERSEY, LYCRA, SKIN, RUBBER, PAINT, METAL, LENS }


## A rider part's material from what it's made of: woven fabric, skin that light passes into, rubber, lacquer.
func _finish(m: StandardMaterial3D, finish: int, sheen: bool, coat: float) -> void:
	if sheen:
		m.rim_enabled = true
		m.rim = 0.1
		m.rim_tint = 0.7
	if coat > 0.0:
		m.clearcoat_enabled = true
		m.clearcoat = coat
		m.clearcoat_roughness = 0.12
	match finish:
		Finish.JERSEY, Finish.LYCRA:
			var weave := "cotton_jersey" if finish == Finish.JERSEY else "bi_stretch"
			m.normal_enabled = true
			m.normal_texture = load(Look.PH + "textures/%s/%s_nor_gl_1k.jpg" % [weave, weave])
			m.normal_scale = 0.8
			m.roughness_texture = load(Look.PH + "textures/%s/%s_rough_1k.jpg" % [weave, weave])
			m.roughness = 1.0 if finish == Finish.JERSEY else 0.75
			# The weave is laid on from the sides of each piece, a few centimetres a repeat.
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE * 9.0
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		Finish.SKIN:
			m.subsurf_scatter_enabled = true
			m.subsurf_scatter_strength = 0.35
			m.subsurf_scatter_skin_mode = true
			m.roughness = 0.5
		Finish.RUBBER:
			m.roughness = 0.88
		Finish.PAINT:
			m.metallic_specular = 0.6
		Finish.LENS:
			m.roughness = 0.05


func _sea() -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2(80000, 80000)
	var water := ShaderMaterial.new()
	water.shader = preload("res://shaders/sea.gdshader")
	Stylized.water(water)
	plane.material = water
	sea.mesh = plane
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return sea


## Tells Zephyr which layer to show, or 0 when the extension isn't there and this window draws the ride itself.
func _send_surface() -> void:
	var context := OS.get_environment("ZEPHYR_WORLD_CONTEXT")
	if context == "" and embedded and frames < 60:
		return
	surface_sent = true
	if context == "":
		get_window().mode = Window.MODE_MAXIMIZED
	var payload := PackedByteArray([0, 0, 0, 0])
	payload.encode_u32(0, int(context))
	_reply(LinkReaderScript.Reply.SURFACE, payload)


## A gallery still is written (or couldn't be): its id and whether it's there.
func _snapped(id: int, written: bool) -> void:
	var payload := PackedByteArray([0, 0, 0, 0, 1 if written else 0])
	payload.encode_u32(0, id)
	_reply(LinkReaderScript.Reply.SNAPPED, payload)


func _reply(type: int, payload: PackedByteArray) -> void:
	if link.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		link.put_data(LinkReaderScript.reply(type, payload))


func _add_veil() -> void:
	var layer := CanvasLayer.new()
	veil = ColorRect.new()
	veil.color = Color(0.03, 0.035, 0.04)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(veil)
	add_child(layer)


func _process(delta: float) -> void:
	frames += 1
	atmos.step(delta, camera, riders)
	RenderingServer.global_shader_parameter_set("view_position", camera.global_position)
	# Lifted once the stream has gone quiet for half a second: the first burst of tiles round the rider is in.
	if veil and framed and not tiles.is_empty() and tile_queue.is_empty() and frames - last_tile > 30:
		create_tween().tween_property(veil, "color:a", 0.0, 0.6).finished.connect(veil.get_parent().queue_free)
		veil = null
		_reply(LinkReaderScript.Reply.READY, PackedByteArray())
	if link.get_status() != StreamPeerTCP.STATUS_NONE:
		link.poll()
		var status := link.get_status()
		if status == StreamPeerTCP.STATUS_CONNECTED:
			if not linked:
				var dresses := RiderBody.available() and BikeModel.available()
				_reply(LinkReaderScript.Reply.DRESSING, PackedByteArray([1 if dresses else 0]))
			linked = true
			if not surface_sent:
				_send_surface()
			var available := link.get_available_bytes()
			if available > 0:
				reader.feed(link.get_data(available)[1])
				_drain(true)
			_build_tiles()
			if tiles_built != tiles_reported:
				tiles_reported = tiles_built
				var count := PackedByteArray([0, 0, 0, 0])
				count.encode_u32(0, tiles_built)
				_reply(LinkReaderScript.Reply.PROGRESS, count)
		elif linked or status == StreamPeerTCP.STATUS_ERROR:
			# Zephyr has gone (the ride ended or the app quit): so does the renderer.
			get_tree().quit()
	# After the frame's camera and riders have come in, so the tags sit on this frame's heads, not the last's.
	tags.follow(riders, camera, delta)
	if film != "":
		FilmScript.record(self, film, frames, linked)
	if not dolly.is_empty() and shot_frame > 0:
		FilmScript.dolly(self, camera, float(dolly[0]), dolly[1], frames, shot_frame)
	if shot_path != "" and frames == shot_frame:
		get_viewport().get_texture().get_image().save_png(shot_path)
		if check_scatter:
			var off := ScatterCheck.worst(grass)
			print("SCATTER %.2f m" % off)
			get_tree().quit(1 if off > 0.3 else 0)
			return
		get_tree().quit()
