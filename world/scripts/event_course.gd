# An event's furniture on the road (the app's Ride/World/EventCourse.swift): an inflatable arch over the start and the
# finish, the lines painted under them, and the pen's crowd barriers along the verges. Each piece is built along +x,
# the way the race is ridden, +z to the rider's right. Every name on it is invented.
class_name EventCourse
extends Node3D

enum Piece { START, FINISH, START_FINISH, BARRIER }

## Invented sponsors on the arch's legs and the barriers' panels.
const SPONSORS := ["MISTRAL WATER", "POLDER BIKES", "VENT CYCLES", "HAVEN COFFEE", "AEOLIA TOURISM", "SALT & SUN"]
const ARCH_HEIGHT := 6.2
const TUBE := 0.55

var _materials := {}


static func from(p: RefCounted) -> EventCourse:
	var course := EventCourse.new()
	course.name = "EventCourse"
	var title: String = p.text()
	for i in p.u32():
		var piece: int = p.u8()
		var half_width: float = p.f32()
		var at: Transform3D = p.transform()
		var node: Node3D
		match piece:
			Piece.BARRIER: node = course._barrier(i)
			_: node = course._arch(piece, half_width, title)
		node.transform = at
		course.add_child(node)
	return course


func _material(colour: Color, rough := 0.55, sheen := 0.0) -> StandardMaterial3D:
	var key := "%s:%f" % [colour.to_html(), rough]
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = colour
		m.roughness = rough
		m.clearcoat_enabled = sheen > 0.0
		m.clearcoat = sheen
		_materials[key] = m
	return _materials[key]


## An inflatable arch: a fat tube up each verge and over the road, a banner across its face with START or FINISH and
## the event's name, sponsors down the legs, and the line painted under it.
func _arch(piece: int, half_width: float, title: String) -> Node3D:
	var arch := Node3D.new()
	var span := half_width + 1.2
	var red := _material(Color(0.78, 0.09, 0.1), 0.45, 0.4)
	var white := _material(Color(0.94, 0.94, 0.92), 0.5, 0.3)
	# The tube follows a flattened half ellipse, in short segments coloured in bands like a real inflatable.
	var steps := 18
	var points: Array[Vector3] = []
	for k in steps + 1:
		var a := PI * float(k) / float(steps)
		points.append(Vector3(0, sin(a) * ARCH_HEIGHT + 0.0, -cos(a) * span))
	for k in steps:
		var seg := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = TUBE
		mesh.bottom_radius = TUBE
		mesh.height = points[k].distance_to(points[k + 1]) + 0.12
		mesh.radial_segments = 16
		seg.mesh = mesh
		seg.material_override = red if (k / 3) % 2 == 0 else white
		var mid := (points[k] + points[k + 1]) / 2
		var up := (points[k + 1] - points[k]).normalized()
		var side := Vector3.RIGHT
		seg.transform = Transform3D(Basis(side, up, side.cross(up)).orthonormalized(), mid)
		arch.add_child(seg)
	# Feet: weighted bags on the verge.
	for z in [-span, span]:
		var foot := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.6, 0.5, 1.6)
		foot.mesh = box
		foot.material_override = _material(Color(0.12, 0.12, 0.13), 0.8)
		foot.position = Vector3(0, 0.25, z)
		arch.add_child(foot)
	# The banner across the top, facing the riders coming in (-x) and the ones leaving.
	# The banner hangs under the crown, facing the riders coming in (-x) and the ones leaving.
	var banner := MeshInstance3D.new()
	var board := BoxMesh.new()
	board.size = Vector3(0.12, 1.5, span * 0.8)
	banner.mesh = board
	banner.material_override = _material(Color(0.07, 0.08, 0.1), 0.6)
	var middle := ARCH_HEIGHT - TUBE - 0.8
	banner.position = Vector3(0, middle, 0)
	arch.add_child(banner)
	var word := "START" if piece == Piece.START else ("FINISH" if piece == Piece.FINISH else "START · FINISH")
	for facing in [-1.0, 1.0]:
		var x: float = facing * 0.08
		arch.add_child(_label(word, Vector3(x, middle + 0.22, 0), facing, 0.003 if piece == Piece.START_FINISH else 0.0042, Color.WHITE))
		arch.add_child(_label(title.to_upper(), Vector3(x, middle - 0.45, 0), facing, 0.0016, Color(1.0, 0.82, 0.25)))
		for z in [-span, span]:
			var sponsor: String = SPONSORS[int(abs(z) * 7.0 + float(piece)) % SPONSORS.size()]
			var leg := _label(sponsor, Vector3(facing * (TUBE + 0.02), 2.4, z), facing, 0.0014, Color(0.1, 0.1, 0.12))
			leg.rotate_object_local(Vector3.FORWARD, PI / 2)
			arch.add_child(leg)
	arch.add_child(_line(half_width, piece != Piece.START))
	return arch


## A line across the road: chequered at a finish, white at a start.
func _line(half_width: float, chequered: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var quad := PlaneMesh.new()
	var depth := 0.9 if chequered else 0.5
	quad.size = Vector2(depth, half_width * 2)
	mi.mesh = quad
	var m := StandardMaterial3D.new()
	m.roughness = 0.7
	if chequered:
		var squares := maxi(4, int(half_width * 2 / 0.45))
		var image := Image.create(2, squares, false, Image.FORMAT_RGB8)
		for x in 2:
			for y in squares:
				image.set_pixel(x, y, Color(0.92, 0.92, 0.9) if (x + y) % 2 == 0 else Color(0.06, 0.06, 0.07))
		m.albedo_texture = ImageTexture.create_from_image(image)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	else:
		m.albedo_color = Color(0.92, 0.92, 0.9)
	mi.material_override = m
	mi.position = Vector3(0, 0.06, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## One crowd barrier along the verge, its sponsor panel facing the road (+z).
func _barrier(index: int) -> Node3D:
	var barrier := Node3D.new()
	var steel := _material(Color(0.62, 0.64, 0.66), 0.35)
	var length := 2.3
	var tube := func(from: Vector3, to: Vector3, radius: float) -> void:
		var mi := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = radius
		mesh.bottom_radius = radius
		mesh.height = from.distance_to(to)
		mesh.radial_segments = 6
		mi.mesh = mesh
		mi.material_override = steel
		var up := (to - from).normalized()
		var side := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
		var x := up.cross(side).normalized()
		mi.transform = Transform3D(Basis(x, up, x.cross(up)).orthonormalized(), (from + to) / 2)
		barrier.add_child(mi)
	for x in [-length / 2, length / 2]:
		tube.call(Vector3(x, 0, 0), Vector3(x, 1.1, 0), 0.025)
		# Splayed feet.
		tube.call(Vector3(x, 0.02, -0.35), Vector3(x, 0.02, 0.35), 0.02)
	tube.call(Vector3(-length / 2, 1.1, 0), Vector3(length / 2, 1.1, 0), 0.025)
	tube.call(Vector3(-length / 2, 0.15, 0), Vector3(length / 2, 0.15, 0), 0.02)
	var panel := MeshInstance3D.new()
	var board := BoxMesh.new()
	board.size = Vector3(length - 0.1, 0.75, 0.02)
	panel.mesh = board
	var colours := [Color(0.05, 0.25, 0.55), Color(0.94, 0.94, 0.92), Color(0.9, 0.42, 0.08)]
	var colour: Color = colours[index % colours.size()]
	panel.material_override = _material(colour, 0.6)
	panel.position = Vector3(0, 0.62, 0.03)
	barrier.add_child(panel)
	var ink := Color(0.08, 0.08, 0.1) if colour.v > 0.8 else Color.WHITE
	var sponsor := _label(SPONSORS[(index / 2) % SPONSORS.size()], Vector3(0, 0.62, 0.05), 0.0, 0.0018, ink)
	barrier.add_child(sponsor)
	return barrier


## Text on a face: `facing` -1 reads from -x, +1 from +x, 0 from +z.
func _label(text: String, at: Vector3, facing: float, pixel: float, colour: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 160
	label.pixel_size = pixel
	label.modulate = colour
	label.outline_size = 0
	label.double_sided = false
	label.shaded = true
	label.position = at
	if facing < 0.0:
		label.rotation.y = -PI / 2
	elif facing > 0.0:
		label.rotation.y = PI / 2
	return label
