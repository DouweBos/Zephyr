# Names over the riders round you (the app's WorldLink.tags): each rider's name and w/kg on a dark plate over their head,
# drawn in 2D over the finished frame at its pixel, so temporal antialiasing and motion never smear the lettering. Tags
# fade with distance as the app's NameTags do and give way to nearer ones, so a bunch never becomes a wall of labels.
class_name NameTags
extends CanvasLayer

## Over the helmet; fully shown 4 to 18 m from the camera, fading in over the metre before and out over the 22 m after.
const HEIGHT := 2.05
const NEAR := 4.0
const FAR := 18.0
const FADE_OUT := 22.0
const PLATE := Color(0.03, 0.035, 0.04, 0.6)
const WATTS := Color(1.0, 0.86, 0.45)

var shown := true
## Rider index -> its tag: a plate holding the name over the w/kg.
var plates := {}
## Rider index -> how far its tag has eased into view clear of nearer ones.
var clarity := {}
var _font_size := 0


static func opacity(distance: float) -> float:
	var t := minf(clampf(distance - (NEAR - 1.0), 0.0, 1.0), clampf((FAR + FADE_OUT - distance) / FADE_OUT, 0.0, 1.0))
	return t * t * (3.0 - 2.0 * t)


func apply(p: LinkReader.Payload) -> void:
	shown = p.u8() == 1
	for i in p.u8():
		var index := p.u8()
		var name := p.text()
		var wkg := p.f32()
		if not plates.has(index):
			plates[index] = _plate()
		var lines: Array = plates[index].get_child(0).get_children()
		lines[0].text = name
		lines[1].text = "%.1f w/kg" % wkg


## Places each tag over its rider's head on screen, fades it by its distance from the camera and out of the way of nearer
## tags: a bunch strung out ahead shows its nearest names rather than a stack (the app's NameTags.uncluttered).
func follow(riders: Array, camera: Camera3D, delta: float) -> void:
	_size_to(camera.get_viewport().get_visible_rect().size.y)
	var eye := camera.global_position
	var heads := {}
	for index: int in plates:
		if shown and index < riders.size() and not riders[index].is_empty():
			var head: Vector3 = riders[index][0].global_position + Vector3(0, HEIGHT, 0)
			if not camera.is_position_behind(head):
				heads[index] = head
	var order := heads.keys()
	order.sort_custom(func(a, b): return heads[a].distance_to(eye) < heads[b].distance_to(eye))
	var rects := {}
	var placed: Array[Rect2] = []
	var clear := {}
	# Nearest first, so a nearer tag claims its place before a further one asks for it.
	for index: int in order:
		var plate: PanelContainer = plates[index]
		var size := plate.get_combined_minimum_size()
		var at := camera.unproject_position(heads[index])
		var rect := Rect2((at - Vector2(size.x / 2.0, size.y)).round(), size)
		rects[index] = rect
		if opacity(heads[index].distance_to(eye)) > 0.01 and placed.all(func(o): return not o.grow(2.0).intersects(rect)):
			placed.append(rect)
			clear[index] = true
	for index: int in plates:
		var plate: PanelContainer = plates[index]
		var a := 0.0
		if heads.has(index):
			plate.position = rects[index].position
			a = opacity(heads[index].distance_to(eye))
		clarity[index] = lerpf(clarity.get(index, 1.0), 1.0 if clear.has(index) else 0.0, minf(1.0, delta * 8.0))
		a *= clarity[index]
		plate.visible = a > 0.01
		plate.modulate.a = a


func _size_to(height: float) -> void:
	var size := maxi(11, roundi(height / 50.0))
	if size == _font_size:
		return
	_font_size = size
	for plate: PanelContainer in plates.values():
		_style(plate)


func _plate() -> PanelContainer:
	var plate := PanelContainer.new()
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 0)
	plate.add_child(lines)
	for colour in [Color.WHITE, WATTS]:
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", colour)
		label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
		label.add_theme_constant_override("shadow_offset_x", 0)
		label.add_theme_constant_override("shadow_offset_y", 1)
		lines.add_child(label)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(plate)
	_style(plate)
	return plate


func _style(plate: PanelContainer) -> void:
	var size := maxi(11, _font_size)
	var box := StyleBoxFlat.new()
	box.bg_color = PLATE
	box.set_corner_radius_all(roundi(size * 0.45))
	box.content_margin_left = size * 0.55
	box.content_margin_right = size * 0.55
	box.content_margin_top = size * 0.15
	box.content_margin_bottom = size * 0.2
	plate.add_theme_stylebox_override("panel", box)
	var lines: Array = plate.get_child(0).get_children()
	lines[0].add_theme_font_size_override("font_size", size)
	lines[1].add_theme_font_size_override("font_size", roundi(size * 0.82))
