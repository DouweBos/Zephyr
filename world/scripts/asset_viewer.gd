# The asset viewer (spec/composites/island-editor.md, Assets): one model file, or two side by side, alone under the
# world's own shaders and light, with its levels of detail side by side. The app's code models go through gallery.tscn.
#   Godot --path world res://scenes/asset_viewer.tscn -- --spec=<file.json>
# The spec (zephyr-island assets snapshot writes one) names the items, each its model files by level, and the view: angle, time, weather, wireframe, backdrop, levels shown and a still to save.
extends Node3D

const Dressing := preload("res://scripts/asset_dressing.gd")
const ANGLES := {"front": Vector2(0, 6), "three-quarter": Vector2(-38, 18), "side": Vector2(-90, 6), "back": Vector2(180, 10),
	"top": Vector2(0, 82)}
## Sun azimuth and elevation (degrees) by time of day; night lights the moon instead.
const TIMES := {"morning": Vector2(95, 14), "midday": Vector2(170, 58), "evening": Vector2(265, 9), "night": Vector2(200, -20)}
## Clouds, fog, rain and wetness by weather.
const WEATHERS := {"clear": [0.12, 0.0, 0.0, 0.0], "overcast": [0.9, 0.05, 0.0, 0.1], "rain": [1.0, 0.25, 0.8, 0.9],
	"fog": [0.6, 0.75, 0.0, 0.3]}
const LEVEL_VIEWS := ["all", "near", "mid", "far"]
const SETTLE := 45
## Seconds a still waits at least, and with no pipeline compiled: the life and foliage shaders compile in the
## background and draw white until they have.
const SETTLE_S := 3.0
const QUIET_S := 2.0
const SETTLE_MAX_S := 40.0
const GAP := 0.8

var spec := {}
var camera := Camera3D.new()
var atmos: Atmos
var world_env: WorldEnvironment
var content := Node3D.new()
var ground := MeshInstance3D.new()
var bounds := AABB()
var yaw := -38.0
var pitch := 18.0
var distance := 10.0
var focus := Vector3.ZERO
var turntable := false
var frames := 0
var waited := 0.0
var quiet := 0.0
var compiled := -1
var hud := Label.new()
var shot := ""
var level_view := "all"


func _init() -> void:
	# Wireframes are built only for meshes made after this, so before anything loads.
	RenderingServer.set_debug_generate_wireframes(true)


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--spec="):
			spec = JSON.parse_string(FileAccess.get_file_as_string(arg.substr(7)))
	if spec == null or spec.is_empty():
		push_error("asset viewer: pass --spec=<file.json>")
		get_tree().quit(2)
		return
	if spec.get("wireframe", false):
		get_viewport().debug_draw = Viewport.DEBUG_DRAW_WIREFRAME
	world_env = Look.environment(self)
	atmos = Atmos.new(world_env, Look.sun(self))
	add_child(atmos)
	camera.near = 0.02
	camera.far = 3000.0
	camera.fov = 35.0
	add_child(camera)
	camera.current = true
	add_child(content)
	_ground()
	shot = spec.get("shot", "")
	turntable = spec.get("turntable", false)
	level_view = spec.get("levels", "all")
	_light(spec.get("time", "midday"), spec.get("weather", "clear"))
	_build()
	_look(spec.get("angle", "three-quarter"))
	if spec.has("yaw"):
		yaw = spec.yaw
	if spec.has("pitch"):
		pitch = spec.pitch
	_fit()
	if shot == "":
		_add_hud()


## Every item side by side, each with its levels side by side (or the one level asked for), labelled with its counts.
func _build() -> void:
	for child in content.get_children():
		child.queue_free()
	bounds = AABB()
	var x := 0.0
	for item: Dictionary in spec.get("items", []):
		for level: Dictionary in _levels(item):
			var node: Node3D = Dressing.instance(item, level)
			if node == null:
				push_error("asset viewer: couldn't load %s %s" % [item.get("id", "?"), level.get("name", "")])
				continue
			content.add_child(node)
			var box := _box(node)
			node.position = Vector3(x - box.position.x, 0.0, -box.get_center().z)
			var placed := AABB(box.position + node.position, box.size)
			bounds = placed if bounds.size == Vector3.ZERO else bounds.merge(placed)
			var label := Label3D.new()
			label.text = "%s %s\n%s" % [item.get("label", item.get("id", "")), level.name, level.get("counts", "")]
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.pixel_size = clampf(maxf(box.size.x, box.size.y) / 700.0, 0.0008, 0.03)
			label.font_size = 40
			label.outline_size = 10
			label.position = Vector3(placed.get_center().x, placed.end.y + label.pixel_size * 90.0, placed.get_center().z)
			label.visible = shot == "" or spec.get("labels", true)
			content.add_child(label)
			x += box.size.x + maxf(GAP, box.size.x * 0.4)
	ground.position = Vector3(bounds.get_center().x, 0, bounds.get_center().z)
	ground.visible = spec.get("backdrop", "ground") == "ground"
	focus = bounds.get_center()


func _levels(item: Dictionary) -> Array:
	var all: Array = item.get("levels", [])
	if level_view == "all":
		return all
	var picked := all.filter(func(l: Dictionary) -> bool: return l.name == level_view)
	return picked if not picked.is_empty() else all.slice(0, 1)


func _box(node: Node3D) -> AABB:
	var box := AABB()
	for vi: VisualInstance3D in node.find_children("*", "VisualInstance3D", true, false):
		var b: AABB = vi.get_aabb()
		if vi is MultiMeshInstance3D:
			b = (vi as MultiMeshInstance3D).multimesh.mesh.get_aabb()
		var t := node.global_transform.affine_inverse() * vi.global_transform if vi.is_inside_tree() else vi.transform
		b = t * b
		box = b if box.size == Vector3.ZERO else box.merge(b)
	return box


func _ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color(0.33, 0.4, 0.24)
	grass.roughness = 1.0
	plane.material = grass
	ground.mesh = plane
	add_child(ground)


func _light(time: String, weather: String) -> void:
	var t: Vector2 = TIMES.get(time, TIMES.midday)
	var w: Array = WEATHERS.get(weather, WEATHERS.clear)
	var a := deg_to_rad(t.x)
	var e := deg_to_rad(t.y)
	var sun := Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))
	var night := time == "night"
	atmos.target = Atmos.preset(sun, 0.25 if night else 1.0, night, 0.0 if night else 1.0, 1.0 if night else 0.0, w[0], w[1],
		w[2], w[3], 2.0, 4.36)
	atmos.target.moon = Vector3(-sun.x, absf(sun.y) + 0.4, -sun.z).normalized() if night else -sun
	atmos.now = atmos.target.duplicate()
	atmos.since_sky = 1.0
	world_env.environment.fog_enabled = weather in ["fog", "rain"]
	world_env.environment.volumetric_fog_enabled = weather == "fog"
	spec.time = time
	spec.weather = weather


func _look(angle: String) -> void:
	var a: Vector2 = ANGLES.get(angle, ANGLES["three-quarter"])
	yaw = a.x
	pitch = a.y
	frames = 0


## Moves in or out until the content's corners just fill the view.
func _fit() -> void:
	distance = maxf(bounds.size.length(), 0.5) * 1.6
	for i in 6:
		_place_camera()
		var size := get_viewport().get_visible_rect().size
		var reach := 0.0
		for k in 8:
			var corner := bounds.get_endpoint(k)
			if camera.is_position_behind(corner):
				reach = 2.0
				break
			var ndc := (camera.unproject_position(corner) / size - Vector2(0.5, 0.5)).abs() * 2.0
			reach = maxf(reach, maxf(ndc.x, ndc.y))
		distance *= lerpf(1.0, reach / 0.85, 0.85)


func _place_camera() -> void:
	var dir := Vector3(sin(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)), sin(deg_to_rad(pitch)), cos(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)))
	camera.look_at_from_position(focus + dir * distance, focus, Vector3.UP if pitch < 89.0 else Vector3.FORWARD)


func _add_hud() -> void:
	var layer := CanvasLayer.new()
	hud.position = Vector2(14, 10)
	hud.add_theme_font_size_override("font_size", 14)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 5)
	layer.add_child(hud)
	add_child(layer)
	_update_hud()


func _update_hud() -> void:
	hud.text = "Drag to orbit, right-drag to pan, scroll to zoom.  T turntable  L levels (%s)  1-4 time (%s)  C weather (%s)\nW wireframe  B backdrop  F frame  5-9 front, three-quarter, side, back, top" % [
		level_view, spec.time, spec.weather]


func _unhandled_input(event: InputEvent) -> void:
	if shot != "":
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if motion.button_mask & MOUSE_BUTTON_MASK_LEFT:
			yaw -= motion.relative.x * 0.3
			pitch = clampf(pitch + motion.relative.y * 0.3, -10.0, 89.0)
		elif motion.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			focus += (-camera.global_basis.x * motion.relative.x + camera.global_basis.y * motion.relative.y) * distance * 0.0015
	elif event is InputEventMagnifyGesture:
		distance /= (event as InputEventMagnifyGesture).factor
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance *= 0.9
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance /= 0.9
	elif event is InputEventKey and event.pressed:
		_key((event as InputEventKey).keycode)
		_update_hud()


func _key(code: Key) -> void:
	match code:
		KEY_T:
			turntable = not turntable
		KEY_L:
			level_view = LEVEL_VIEWS[(LEVEL_VIEWS.find(level_view) + 1) % LEVEL_VIEWS.size()]
			_build.call_deferred()
		KEY_1, KEY_2, KEY_3, KEY_4:
			_light(TIMES.keys()[code - KEY_1], spec.weather)
		KEY_C:
			_light(spec.time, WEATHERS.keys()[(WEATHERS.keys().find(spec.weather) + 1) % WEATHERS.size()])
		KEY_W:
			var wire := get_viewport().debug_draw == Viewport.DEBUG_DRAW_WIREFRAME
			get_viewport().debug_draw = Viewport.DEBUG_DRAW_DISABLED if wire else Viewport.DEBUG_DRAW_WIREFRAME
		KEY_B:
			ground.visible = not ground.visible
		KEY_F:
			focus = bounds.get_center()
			_fit()
		KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
			_look(ANGLES.keys()[code - KEY_5])


func _process(delta: float) -> void:
	frames += 1
	waited += delta
	if turntable:
		yaw += delta * 20.0
	_place_camera()
	atmos.step(delta, camera, [])
	RenderingServer.global_shader_parameter_set("view_position", camera.global_position)
	# Spectators cheer harder as a rider comes: one stands just in front of them.
	RenderingServer.global_shader_parameter_set("life_rider", focus + Vector3(0, 0, 4))
	if shot == "":
		return
	var now := 0
	for info in [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION]:
		now += RenderingServer.get_rendering_info(info)
	quiet = quiet + delta if now == compiled else 0.0
	compiled = now
	if waited < SETTLE_MAX_S and (frames < SETTLE or waited < SETTLE_S or quiet < QUIET_S):
		return
	DirAccess.make_dir_recursive_absolute(shot.get_base_dir())
	get_viewport().get_texture().get_image().save_png(shot)
	print(shot)
	get_tree().quit(0)
