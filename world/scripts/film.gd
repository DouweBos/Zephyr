# ZEPHYR_WORLD_FILM=<folder>: what a live ride leaves there to look back over: the scene's draw stats once, the frame
# rate every 120 frames, and a small still every sixth frame (ZEPHYR_WORLD_FILM_STILLS=0 for none).
extends RefCounted


static func record(root: Node, film: String, frames: int, linked: bool) -> void:
	if frames == 300:
		var stats := {}
		for n in root.find_children("*", "GeometryInstance3D", true, false):
			var key: String = n.get_class() + ":" + str(n.get_parent().name).left(18)
			var surf := 0
			if n is MeshInstance3D and n.mesh:
				surf = n.mesh.get_surface_count()
			elif n is MultiMeshInstance3D and n.multimesh and n.multimesh.mesh:
				surf = n.multimesh.mesh.get_surface_count()
				var verts := 0
				for i in n.multimesh.mesh.get_surface_count():
					verts += n.multimesh.mesh.surface_get_array_len(i)
				var vk: String = "verts:" + n.multimesh.mesh.resource_name + str(verts)
				if not stats.has(vk):
					stats[vk] = [0, 0, 0]
				stats[vk][0] += n.multimesh.visible_instance_count if n.multimesh.visible_instance_count >= 0 else n.multimesh.instance_count
				stats[vk][1] = verts
				stats[vk][2] += (n.multimesh.visible_instance_count if n.multimesh.visible_instance_count >= 0 else n.multimesh.instance_count) * verts
			if not stats.has(key):
				stats[key] = [0, 0, 0]
			stats[key][0] += 1
			stats[key][1] += surf
			stats[key][2] += 1 if n.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else 0
		var out := FileAccess.open(film.path_join("stats.txt"), FileAccess.WRITE)
		for k in stats:
			out.store_line("%s %s" % [k, str(stats[k])])
		out.close()
	if frames % 120 == 0:
		var log := FileAccess.open(film.path_join("fps.txt"), FileAccess.READ_WRITE if FileAccess.file_exists(film.path_join("fps.txt")) else FileAccess.WRITE)
		log.seek_end()
		var vp := root.get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(vp, true)
		log.store_line("%d %.1f %d cpu %.1f gpu %.1f prims %d" % [frames, Engine.get_frames_per_second(), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu(), RenderingServer.viewport_get_measured_render_time_gpu(vp),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		log.close()
	if linked and frames % 6 == 0 and OS.get_environment("ZEPHYR_WORLD_FILM_STILLS") != "0":
		var still := root.get_viewport().get_texture().get_image()
		still.resize(960, 540)
		still.save_jpg(film.path_join("%06d.jpg" % frames), 0.85)


## Drives `camera` ahead along its heading at `speed` m/s (a 60 fps step) over the last 72 frames before `last`,
## saving each of the last 24 into `folder` at full size.
static func dolly(root: Node, camera: Camera3D, speed: float, folder: String, frames: int, last: int) -> void:
	if frames < last - 72:
		return
	var ahead := -camera.global_basis.z
	ahead.y = 0.0
	camera.global_position += ahead.normalized() * speed / 60.0
	if frames > last - 24:
		DirAccess.make_dir_recursive_absolute(folder)
		root.get_viewport().get_texture().get_image().save_png(folder.path_join("%04d.png" % frames))


## A still's camera framed on a rider: from the side, or "front", "profile", "rear", "portrait", "nape" or "hands".
static func closeup(camera: Camera3D, body: Transform3D, closeup: String) -> void:
	var eye := body.origin + body.basis.x * 2.2 + body.basis.z * 1.6 + Vector3(0, 1.1, 0)
	if closeup == "front":
		eye = body.origin + body.basis.x * 0.9 - body.basis.z * 2.3 + Vector3(0, 1.35, 0)
	elif closeup == "profile":
		eye = body.origin - body.basis.x * 3.2 + Vector3(0, 0.95, 0)
	elif closeup == "rear":
		eye = body.origin - body.basis.x * 0.6 + body.basis.z * 1.8 + Vector3(0, 1.6, 0)
	var target := body.origin + Vector3(0, 0.95, 0)
	camera.fov = 40.0
	if closeup == "portrait":
		eye = body.origin - body.basis.z * 1.2 + body.basis.x * 0.5 + Vector3(0, 1.42, 0)
		target = body.origin - body.basis.z * 0.3 + Vector3(0, 1.22, 0)
		camera.fov = 28.0
	elif closeup == "nape":
		target = body.origin - body.basis.z * 0.3 + Vector3(0, 1.3, 0)
		eye = target + body.basis.z * 0.75 + body.basis.x * 0.5 + Vector3(0, 0.15, 0)
		camera.fov = 16.0
	elif closeup == "hands":
		var hood := body.origin + body.basis * Vector3(0.19, 0.87, -0.47)
		eye = hood + body.basis * Vector3(0.45, 0.25, -0.4)
		target = hood
		camera.fov = 30.0
	camera.look_at_from_position(eye, target)
