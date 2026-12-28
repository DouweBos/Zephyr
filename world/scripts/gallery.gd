# Zephyr World's model gallery: every model the app sends (its models message, from a recording) on its own, in a
# labelled grid under the world's own materials and light, far models beside their near ones.
#   Godot --path world res://scenes/gallery.tscn -- [--models=<file.zwl[.gz]>] [--model=<kind|kind-variant|raw kind>]
#         [--shot=<png> [--angle=front|three-quarter|side|top] [--compare=<dir>]] [--atmosphere=<file.zwl>]
# Without --models it reads app/Zephyr/build/snapshots/models/models.zwl.gz (ModelGalleryTests). --shot saves one
# picture per angle (<png> with -<angle> before .png) and quits; --compare checks each against the one in <dir>.
extends Node3D

const LinkReaderScript := preload("res://scripts/link_reader.gd")
## SceneryKind in the app, by raw value (ModelGalleryTests checks the order).
const KINDS := ["broadleaf", "shrub", "conifer", "poplar", "rock", "house", "windmill", "lighthouse", "lampPost", "stoneWall", "railing", "kmMarker", "hairpinSign", "summitTower", "pier", "deck", "pylon", "cable", "belfry", "chapel", "beacon", "fort", "refuge", "marketHall", "sprintBanner", "climbBanner", "boat", "farHouse", "segmentBoard", "startLine", "finishLine", "quay", "parapet", "snowPole", "vineBlock", "tussock", "pool", "fan", "cow", "sheep", "sailboat", "flag", "bunting", "sails", "horse", "digit", "climbHouse", "farClimbHouse", "climbFeature", "snowBank", "serac"]
## Far models, drawn beside the near model of the same variant.
const FAR_OF := {"farHouse": "house", "farClimbHouse": "climbHouse"}
## Painted per placement in the world (Look.FACADES): shown in the first wash.
const PAINTED := ["house", "farHouse", "climbHouse", "farClimbHouse"]
## The camera's yaw and pitch, degrees, for each fixed angle; yaw 0 looks at the models' fronts (+z) from the south.
const ANGLES := {"front": Vector2(0, 6), "three-quarter": Vector2(-38, 22), "side": Vector2(-90, 6), "top": Vector2(0, 82)}
## Frames a shot waits for the light (SDFGI, TAA, the volumetric air) to settle.
const SETTLE := 50
## A shot whose mean pixel difference from its reference passes this has drifted.
const DRIFT := 0.005
const GAP := 1.6

var camera := Camera3D.new()
var atmos: Atmos
var reader := LinkReaderScript.new()
## Each "kind:variant" model as the world draws it.
var meshes := {}
## Each shown model: its name, kind, the levels drawn side by side ([label, mesh]) and its bounds once laid out.
var entries: Array[Dictionary] = []
var bounds := AABB()
var selected := -1
var yaw := 0.0
var pitch := 20.0
var distance := 30.0
var focus := Vector3.ZERO
## What the camera keeps in frame as it turns: the grid or the selected model.
var framed := AABB()
var hud := Label.new()
var shot_path := ""
var angles: Array = []
## --angle= given: the shot goes to --shot's path as it is.
var one_angle := false
var compare := ""
var frames := 0
var drifted := false


func _ready() -> void:
	var models := ProjectSettings.globalize_path("res://").path_join("../app/Zephyr/build/snapshots/models/models.zwl.gz")
	var only := ""
	var atmosphere_file := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			models = arg.substr(9)
		elif arg.begins_with("--model="):
			only = arg.substr(8)
		elif arg.begins_with("--shot="):
			shot_path = arg.substr(7)
		elif arg.begins_with("--angle="):
			angles = [arg.substr(8)]
			one_angle = true
		elif arg.begins_with("--compare="):
			compare = arg.substr(10)
		elif arg.begins_with("--atmosphere="):
			atmosphere_file = arg.substr(13)
	var environment := Look.environment(self)
	# The haze and the air are for kilometres of island: across a grid seen from afar they only grey the models.
	environment.environment.fog_enabled = false
	environment.environment.volumetric_fog_enabled = false
	atmos = Atmos.new(environment, Look.sun(self))
	add_child(atmos)
	camera.near = 0.05
	camera.far = 4000.0
	camera.fov = 40.0
	add_child(camera)
	camera.current = true
	_read(models)
	if atmosphere_file != "":
		_read(atmosphere_file)
	_gather(only)
	if entries.is_empty():
		push_error("gallery: no models%s in %s" % [" matching " + only if only != "" else "", models])
		get_tree().quit(1)
		return
	_lay_out()
	_report()
	_frame_all()
	if shot_path != "":
		DirAccess.make_dir_recursive_absolute(shot_path.get_base_dir())
		angles = angles if not angles.is_empty() else ANGLES.keys()
		_look(angles[0])
	else:
		_add_hud()


func _read(path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(path)
	if path.ends_with(".gz"):
		bytes = bytes.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	reader.feed(bytes)
	var message := reader.next()
	while not message.is_empty():
		var p := LinkReaderScript.Payload.new(message[1])
		match message[0]:
			LinkReaderScript.HELLO:
				p.u32()
				p.f32()
				atmos.hello_sun(Vector3(p.f32(), p.f32(), p.f32()))
			LinkReaderScript.ATMOSPHERE: atmos.read(p)
			LinkReaderScript.MODEL:
				var key := "%d:%d" % [p.u8(), p.u8()]
				var mesh := ArrayMesh.new()
				for i in p.u8():
					var part := p.text()
					var arrays := p.mesh()
					if not arrays.is_empty():
						mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
						mesh.surface_set_material(mesh.get_surface_count() - 1, Climbs.material(key, part))
				meshes[key] = mesh
		message = reader.next()


## The models to show, each with its far model or the renderer's own stand-in beside it.
func _gather(only: String) -> void:
	var keys := meshes.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		return Vector2i(int(a.get_slice(":", 0)), int(a.get_slice(":", 1))) < Vector2i(int(b.get_slice(":", 0)), int(b.get_slice(":", 1))))
	var by_name := {}
	for key: String in keys:
		var kind := int(key.get_slice(":", 0))
		var variant := int(key.get_slice(":", 1))
		var kind_name: String = KINDS[kind] if kind < KINDS.size() else str(kind)
		var near_name: String = FAR_OF.get(kind_name, "")
		var near_key := "%s-%d" % [near_name, variant]
		if near_name != "" and by_name.has(near_key):
			by_name[near_key].levels.append(["far", meshes[key]])
			continue
		var name := "%s-%d" % [kind_name, variant]
		var entry := {"name": name, "kind": kind_name, "raw": kind, "levels": [["near", meshes[key]]]}
		if kind == Climbs.SERAC:
			# Drawn as the renderer's own ice in place of the app's leaning cylinders (world_view.gd).
			var ice := Climbs.serac(variant)
			ice.surface_set_material(0, Climbs.material(key, "paint"))
			entry.levels.append(["drawn", ice])
		by_name[name] = entry
		entries.append(entry)
	if only != "":
		entries = entries.filter(func(e: Dictionary) -> bool:
			return only in [e.name, e.kind, str(e.raw)] or (FAR_OF.get(only, "") == e.kind))


## Shelves of models left to right, rows going back, each level standing on the ground beside the last.
func _lay_out() -> void:
	var area := 0.0
	for e in entries:
		e.width = 0.0
		e.depth = 0.0
		for level in e.levels:
			var box: AABB = level[1].get_aabb()
			e.width += box.size.x + GAP
			e.depth = maxf(e.depth, box.size.z)
		area += e.width * (e.depth + GAP * 3.0)
	var row_width := maxf(sqrt(area) * 1.6, 12.0)
	var x := 0.0
	var z := 0.0
	var row_depth := 0.0
	for e in entries:
		if x > 0.0 and x + e.width > row_width:
			x = 0.0
			z -= row_depth + GAP * 3.0
			row_depth = 0.0
		var node := Node3D.new()
		add_child(node)
		var at := x
		for level in e.levels:
			var mesh: Mesh = level[1]
			var box := mesh.get_aabb()
			var place := Transform3D(Basis.IDENTITY, Vector3(at - box.position.x, -box.position.y, z - e.depth / 2.0 - box.get_center().z))
			node.add_child(_instance(mesh, place, e.kind in PAINTED))
			var tall := box.size.y
			var label := Label3D.new()
			label.text = "%s%s\n%s tris  %s verts" % [e.name, "" if level[0] == "near" else " " + level[0],
				_thousands(_triangles(mesh)), _thousands(_vertices(mesh))]
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.pixel_size = clampf(maxf(box.size.x, tall) / 900.0, 0.0015, 0.03)
			label.font_size = 48
			label.outline_size = 12
			label.position = place.origin + box.get_center() + Vector3(0, tall / 2.0 + label.pixel_size * 150.0, 0)
			node.add_child(label)
			at += box.size.x + GAP
		e.bounds = AABB(Vector3(x, 0, z - e.depth), Vector3(e.width - GAP, _tallest(e), e.depth))
		bounds = e.bounds if bounds.size == Vector3.ZERO else bounds.merge(e.bounds)
		x += e.width + GAP
		row_depth = maxf(row_depth, e.depth)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(bounds.size.x, bounds.size.z) + Vector2.ONE * 400.0
	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.3, 0.31, 0.28)
	grey.roughness = 1.0
	plane.material = grey
	ground.mesh = plane
	ground.position = bounds.get_center() * Vector3(1, 0, 1)
	add_child(ground)


func _instance(mesh: Mesh, place: Transform3D, painted: bool) -> GeometryInstance3D:
	if painted:
		# As the world places a house: its walls take the instance's limewash.
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = 1
		mm.set_instance_transform(0, place)
		mm.set_instance_color(0, Look.FACADES[1])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		return mmi
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = place
	return mi


func _tallest(e: Dictionary) -> float:
	var tall := 0.0
	for level in e.levels:
		tall = maxf(tall, (level[1] as Mesh).get_aabb().size.y)
	return tall


static func _triangles(mesh: Mesh) -> int:
	var n := 0
	for i in mesh.get_surface_count():
		n += (mesh as ArrayMesh).surface_get_array_index_len(i) / 3
	return n


static func _vertices(mesh: Mesh) -> int:
	var n := 0
	for i in mesh.get_surface_count():
		n += (mesh as ArrayMesh).surface_get_array_len(i)
	return n


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out


## Every model's and level's triangles and vertices, then the heaviest.
func _report() -> void:
	var rows: Array = []
	print("%-24s %-6s %9s %9s  %s" % ["model", "level", "tris", "verts", "size (m)"])
	for e in entries:
		for level in e.levels:
			var mesh: Mesh = level[1]
			var s := mesh.get_aabb().size
			rows.append([_triangles(mesh), e.name + ("" if level[0] == "near" else " " + level[0])])
			print("%-24s %-6s %9d %9d  %.1f x %.1f x %.1f" % [e.name, level[0], _triangles(mesh), _vertices(mesh), s.x, s.y, s.z])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var total := 0
	for r in rows:
		total += r[0]
	print("%d models, %d levels, %d triangles; heaviest: %s" % [entries.size(), rows.size(), total,
		", ".join(rows.slice(0, 8).map(func(r: Array) -> String: return "%s %s" % [r[1], _thousands(r[0])]))])


func _frame_all() -> void:
	selected = -1
	_frame(bounds)


func _frame(box: AABB) -> void:
	focus = box.get_center()
	framed = box
	distance = maxf(box.size.length(), 1.0) * 2.0
	_fit()


## Moves in or out until the framed box's corners just fill the view.
func _fit() -> void:
	for i in 6:
		_place_camera()
		var size := get_viewport().get_visible_rect().size
		var reach := 0.0
		for k in 8:
			var corner := framed.get_endpoint(k)
			if camera.is_position_behind(corner):
				reach = 2.0
				break
			var ndc := (camera.unproject_position(corner) / size - Vector2(0.5, 0.5)).abs() * 2.0
			reach = maxf(reach, maxf(ndc.x, ndc.y))
		distance *= lerpf(1.0, reach / 0.9, 0.85)


func _look(angle: String) -> void:
	var a: Vector2 = ANGLES.get(angle, ANGLES["three-quarter"])
	yaw = a.x
	pitch = a.y
	frames = 0
	if framed.size != Vector3.ZERO:
		_fit()


func _place_camera() -> void:
	var dir := Vector3(sin(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)), sin(deg_to_rad(pitch)), cos(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)))
	camera.look_at_from_position(focus + dir * distance, focus, Vector3.UP if pitch < 89.0 else Vector3.FORWARD)


func _add_hud() -> void:
	var layer := CanvasLayer.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 15)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 5)
	layer.add_child(hud)
	add_child(layer)
	_update_hud()


func _update_hud() -> void:
	var lines := ["Drag to turn, right-drag to pan, scroll to zoom.  N / P: next / previous model.  A: all.  1-4: front, three-quarter, side, top."]
	if selected >= 0:
		var e := entries[selected]
		for level in e.levels:
			lines.append("%s %s: %s triangles, %s vertices" % [e.name, level[0], _thousands(_triangles(level[1])), _thousands(_vertices(level[1]))])
	else:
		lines.append("%d models" % entries.size())
	hud.text = "\n".join(lines)


func _unhandled_input(event: InputEvent) -> void:
	if shot_path != "":
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if motion.button_mask & MOUSE_BUTTON_MASK_LEFT:
			yaw -= motion.relative.x * 0.3
			pitch = clampf(pitch + motion.relative.y * 0.3, -10.0, 89.0)
		elif motion.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			var scale := distance * 0.0015
			focus += (-camera.global_basis.x * motion.relative.x + camera.global_basis.y * motion.relative.y) * scale
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance *= 0.9
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance /= 0.9
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_N, KEY_RIGHT:
				selected = (selected + 1) % entries.size()
				_frame(entries[selected].bounds)
			KEY_P, KEY_LEFT:
				selected = (selected - 1 + entries.size()) % entries.size()
				_frame(entries[selected].bounds)
			KEY_A, KEY_HOME:
				_frame_all()
			KEY_1, KEY_2, KEY_3, KEY_4:
				_look(ANGLES.keys()[event.keycode - KEY_1])
		_update_hud()


func _process(delta: float) -> void:
	frames += 1
	_place_camera()
	atmos.step(delta, camera, [])
	RenderingServer.global_shader_parameter_set("view_position", camera.global_position)
	if shot_path == "" or frames < SETTLE:
		return
	var angle: String = angles.pop_front()
	var out := shot_path if one_angle else shot_path.get_basename() + "-%s.png" % angle
	var image := get_viewport().get_texture().get_image()
	image.save_png(out)
	print(out)
	if compare != "":
		_compare(image, compare.path_join(out.get_file()))
	if angles.is_empty():
		get_tree().quit(1 if drifted else 0)
	else:
		_look(angles[0])


## Mean difference from the reference over every pixel, 0 to 1; a missing reference is reported, not failed.
func _compare(image: Image, reference_path: String) -> void:
	if not FileAccess.file_exists(reference_path):
		print("NEW %s (no reference)" % reference_path)
		return
	var reference := Image.load_from_file(reference_path)
	if reference.get_size() != image.get_size():
		print("DRIFT %s: %s, reference %s" % [reference_path.get_file(), image.get_size(), reference.get_size()])
		drifted = true
		return
	var small := Vector2i(image.get_width() / 4, image.get_height() / 4)
	var a := image.duplicate() as Image
	var b := reference.duplicate() as Image
	for i: Image in [a, b]:
		i.convert(Image.FORMAT_RGB8)
		i.resize(small.x, small.y, Image.INTERPOLATE_BILINEAR)
	var pa := a.get_data()
	var pb := b.get_data()
	var sum := 0
	for i in pa.size():
		sum += absi(pa[i] - pb[i])
	var diff := sum / (255.0 * pa.size())
	print("%s %s: %.4f" % ["DRIFT" if diff > DRIFT else "same", reference_path.get_file(), diff])
	drifted = drifted or diff > DRIFT
