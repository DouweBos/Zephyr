# The ride gallery's stills: each drawn once from its own camera into an offscreen viewport over the same world, without
# the names over the riders, then written as a JPEG where Zephyr asked. One at a time, a frame or two apart.
class_name Stills
extends Node

## Replies to Zephyr: [id, written].
signal done(id: int, written: bool)

var queue: Array = []
var busy := false


## From a snap message: id, camera, field of view, size, JPEG quality, through the rider's eye and path.
func ask(p: LinkReader.Payload) -> void:
	var id := p.u32()
	var at := p.transform()
	var fov := p.f32()
	var size := Vector2i(p.u16(), p.u16())
	var quality := p.u8()
	var eye := p.u8() == 1
	var n := p.u16()
	p.at += n
	var path := p.bytes.slice(p.at - n, p.at).get_string_from_utf8()
	queue.append([id, at, fov, size, quality, eye, path])


func _process(_delta: float) -> void:
	if busy or queue.is_empty():
		return
	busy = true
	var still: Array = queue.pop_front()
	_take(still[0], still[1], still[2], still[3], still[4], still[5], still[6])


func _take(id: int, at: Transform3D, fov: float, size: Vector2i, quality: int, eye: bool, path: String) -> void:
	var port := SubViewport.new()
	port.size = size
	port.msaa_3d = Viewport.MSAA_4X
	port.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	port.render_target_update_mode = SubViewport.UPDATE_ONCE
	var camera := Camera3D.new()
	camera.transform = at
	camera.fov = fov
	camera.near = 0.05 if eye else 0.15
	camera.far = 40000.0
	# Through the rider's eye the headless body shows, as on screen; every other still shows the whole rider.
	camera.cull_mask = 0xFFFFF & ~(RiderBody.THIRD_PERSON if eye else RiderBody.FIRST_PERSON)
	port.add_child(camera)
	add_child(port)
	camera.current = true
	await RenderingServer.frame_post_draw
	var image := port.get_texture().get_image()
	var written := false
	if image and not image.is_empty():
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		written = image.save_jpg(path, clampf(quality / 100.0, 0.3, 1.0)) == OK
	port.queue_free()
	busy = false
	done.emit(id, written)
