# Names over the riders round you (the app's WorldLink.tags): each rider's name and w/kg over their head, turned to the
# camera at a steady size on screen, fading with distance as the app's NameTags do, so a bunch never becomes a wall of
# labels.
class_name NameTags
extends Node3D

## Over the helmet; fully shown 4 to 18 m from the camera, fading in over the metre before and out over the 22 m after.
const HEIGHT := 2.05
const NEAR := 4.0
const FAR := 18.0
const FADE_OUT := 22.0
const OUTLINE := Color(0.0, 0.0, 0.0, 0.6)
## A tag's footprint on screen in tangents of the angle off the camera's axis, as the app's NameTags.footprint.
const FOOTPRINT := Vector2(0.15, 0.055)

var shown := true
## Rider index -> [name, w/kg] labels, the name standing on the anchor and the w/kg hanging under it.
var labels := {}
## Rider index -> how far its tag has eased into view clear of nearer ones.
var clarity := {}


static func opacity(distance: float) -> float:
	var t := minf(clampf(distance - (NEAR - 1.0), 0.0, 1.0), clampf((FAR + FADE_OUT - distance) / FADE_OUT, 0.0, 1.0))
	return t * t * (3.0 - 2.0 * t)


func apply(p: LinkReader.Payload) -> void:
	shown = p.u8() == 1
	for i in p.u8():
		var index := p.u8()
		var name := p.text()
		var wkg := p.f32()
		if not labels.has(index):
			labels[index] = [_label(40, VERTICAL_ALIGNMENT_BOTTOM, Color.WHITE),
				_label(32, VERTICAL_ALIGNMENT_TOP, Color(1.0, 0.86, 0.45))]
		labels[index][0].text = name
		labels[index][1].text = "%.1f w/kg" % wkg


## Moves each label over its rider's head, fades it by its distance from the camera and out of the way of nearer
## tags: a bunch strung out ahead shows its nearest names rather than a stack (the app's NameTags.uncluttered).
func follow(riders: Array, camera: Camera3D, delta: float) -> void:
	var eye := camera.global_position
	var view := camera.global_transform.affine_inverse()
	var heads := {}
	for index: int in labels:
		if shown and index < riders.size() and not riders[index].is_empty():
			heads[index] = riders[index][0].global_position + Vector3(0, HEIGHT, 0)
	var order := heads.keys()
	order.sort_custom(func(a, b): return heads[a].distance_to(eye) < heads[b].distance_to(eye))
	var placed: Array[Vector2] = []
	for index: int in order:
		var head: Vector3 = heads[index]
		var p := view * head
		var clear := false
		if opacity(head.distance_to(eye)) > 0.01 and p.z < -0.1:
			var at := Vector2(p.x / -p.z, p.y / -p.z)
			clear = placed.all(func(q): return absf(q.x - at.x) >= FOOTPRINT.x or absf(q.y - at.y) >= FOOTPRINT.y)
			if clear:
				placed.append(at)
		clarity[index] = lerpf(clarity.get(index, 1.0), 1.0 if clear else 0.0, minf(1.0, delta * 8.0))
	for index: int in labels:
		var pair: Array = labels[index]
		var a := 0.0
		if heads.has(index):
			var head: Vector3 = heads[index]
			var d := head.distance_to(eye)
			a = opacity(d) * clarity[index]
			for label: Label3D in pair:
				label.position = head
				# A little smaller further off, so far tags read as far.
				label.scale = Vector3.ONE * clampf(10.0 / maxf(d, 0.1), 0.7, 1.0)
		for label: Label3D in pair:
			label.visible = a > 0.01
			label.modulate.a = a
			label.outline_modulate = Color(OUTLINE, OUTLINE.a * a)


func _label(size: int, align: VerticalAlignment, colour: Color) -> Label3D:
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	label.pixel_size = 0.0006
	label.font_size = size
	label.outline_size = 10
	label.outline_modulate = OUTLINE
	label.modulate = colour
	label.vertical_alignment = align
	label.shaded = false
	label.double_sided = true
	label.render_priority = 10
	label.outline_render_priority = 9
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(label)
	return label
