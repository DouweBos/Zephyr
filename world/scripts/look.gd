# Zephyr World's look, shared by every scene: the sky and sun, the post stack, and the materials and models.
class_name Look
extends RefCounted

const PH := "res://assets/polyhaven/"
const GEN := "res://assets/generated/"
## Each tree gives way to its lighter mid model LOD_NEAR out and to its impostor LOD_DISTANCE out, crossing over in
## dithered bands LOD_MARGIN deep; impostors and their shadow cards are grouped in cells of IMPOSTOR_CELL metres (cheap
## cards, so fewer, bigger draws beat finer culling), the full and mid models in cells of NEAR_CELL, each only drawn while
## it could hold a tree within its reach.
const LOD_NEAR := 24.0
const LOD_DISTANCE := 60.0
const LOD_MARGIN := 12.0
const LOD_CELL := 64.0
const IMPOSTOR_CELL := 256.0
const NEAR_CELL := 24.0
## Vine rows by the thousand: past this the terrain's painted rows stand in for them.
const VINE_RANGE := 160.0
## And marram by the thousand on the dunes: past this the terrain's painted drifts carry on.
const TUSSOCK_RANGE := 110.0
## The light until Zephyr sends the hour (atmosphere.gd): a late afternoon sun in the south-west, behind a rider
## heading north-east.
const SUN_AZIMUTH := 216.0
const SUN_ELEVATION := 19.12

## The stylized look (prototype, spec: zephyr-world.md), off by default: `--look=stylized` after `--`, or
## ZEPHYR_WORLD_LOOK=stylized. Its shaders are the photographed ones' `_stylized` twins; Stylized holds its palette.
static var _stylized := -1


static func stylized() -> bool:
	if _stylized < 0:
		_stylized = 1 if "--look=stylized" in OS.get_cmdline_user_args() or OS.get_environment("ZEPHYR_WORLD_LOOK") == "stylized" else 0
	return _stylized == 1


## A shader's path, or its stylized twin's where that look is on and has one.
static func styled(shader_path: String) -> String:
	var twin := shader_path.replace(".gdshader", "_stylized.gdshader")
	return twin if stylized() and ResourceLoader.exists(twin) else shader_path


static func environment(parent: Node) -> WorldEnvironment:
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load("res://shaders/sky.gdshader")
	sky_material.set_shader_parameter("sun_dir", sun_direction())
	sky_material.set_shader_parameter("moon_dir", -sun_direction())
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_512
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.4
	env.ambient_light_energy = 0.8
	# No SSIL: SDFGI carries the bounce light, and SSIL added a millisecond for no visible change.
	env.sdfgi_enabled = true
	env.sdfgi_use_occlusion = true
	# Cells fine enough to resolve a narrow street: its shaded side then gets the sky above and the sunlit facade opposite.
	env.sdfgi_min_cell_size = 0.1
	env.glow_enabled = true
	env.glow_intensity = 0.5
	# Only highlights past 1.5 glow: a lower threshold or any bloom haloes sunlit white kit against the scenery.
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.5
	env.fog_enabled = true
	env.fog_density = 0.00018
	env.fog_sky_affect = 0.3
	env.fog_aerial_perspective = 0.35
	# A thin layer of air catching the low sun: light shafts through the trees and a glow toward the sun.
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.0016
	env.volumetric_fog_albedo = Color(1.0, 0.93, 0.82)
	env.volumetric_fog_anisotropy = 0.45
	env.volumetric_fog_length = 160.0
	env.volumetric_fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 1.0
	if stylized():
		Stylized.environment(env)
	var world := WorldEnvironment.new()
	world.environment = env
	parent.add_child(world)
	return world


static func sun_direction() -> Vector3:
	var a := deg_to_rad(SUN_AZIMUTH)
	var e := deg_to_rad(SUN_ELEVATION)
	return Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))


static func sun(parent: Node) -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.light_energy = 3.1
	light.light_color = Color(1.0, 0.87, 0.72)
	light.light_angular_distance = 0.6
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 150.0
	# Two splits, the first over the nearest 30 m: as sharp as four at every distance, with each caster drawn half as often.
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	light.directional_shadow_split_1 = 0.2
	if stylized():
		Stylized.sun(light)
	parent.add_child(light)
	light.look_at_from_position(Vector3.ZERO, -sun_direction(), Vector3.UP)
	return light


static func textured(shader_path: String, maps: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(styled(shader_path))
	for key in maps:
		m.set_shader_parameter(key, load(PH + "textures/" + maps[key]))
	return m


static func road_material() -> ShaderMaterial:
	return textured("res://shaders/road.gdshader", {
		"asphalt_albedo": "asphalt_02/asphalt_02_diff_2k.jpg",
		"asphalt_normal": "asphalt_02/asphalt_02_nor_gl_2k.jpg",
		"asphalt_rough": "asphalt_02/asphalt_02_rough_2k.jpg",
		"pavers_albedo": "red_brick_floor/red_brick_floor_diff_2k.jpg",
		"pavers_normal": "red_brick_floor/red_brick_floor_nor_gl_2k.jpg",
		"pavers_rough": "red_brick_floor/red_brick_floor_rough_2k.jpg",
		"concrete_albedo": "concrete_floor_02/concrete_floor_02_diff_1k.jpg",
		"concrete_normal": "concrete_floor_02/concrete_floor_02_nor_gl_1k.jpg",
		"cobble_albedo": "cobblestone_floor_001/cobblestone_floor_001_diff_2k.jpg",
		"cobble_normal": "cobblestone_floor_001/cobblestone_floor_001_nor_gl_2k.jpg",
		"cobble_rough": "cobblestone_floor_001/cobblestone_floor_001_rough_2k.jpg",
		"cobble_height": "cobblestone_floor_001/cobblestone_floor_001_disp_2k.jpg",
		"gravel_albedo": "gravel_ground_01/gravel_ground_01_diff_2k.jpg",
		"gravel_normal": "gravel_ground_01/gravel_ground_01_nor_gl_2k.jpg",
		"gravel_height": "gravel_ground_01/gravel_ground_01_disp_2k.jpg",
		"stones_albedo": "gravel_floor_02/gravel_floor_02_diff_2k.jpg",
		"stones_normal": "gravel_floor_02/gravel_floor_02_nor_gl_2k.jpg",
		"plank_albedo": "weathered_planks/weathered_planks_diff_2k.jpg",
		"plank_normal": "weathered_planks/weathered_planks_nor_gl_2k.jpg",
		"plank_rough": "weathered_planks/weathered_planks_rough_2k.jpg",
		"plank_height": "weathered_planks/weathered_planks_disp_2k.jpg",
		"brick_albedo": "brick_pavement/brick_pavement_diff_2k.jpg",
		"brick_normal": "brick_pavement/brick_pavement_nor_gl_2k.jpg",
		"brick_height": "brick_pavement/brick_pavement_disp_2k.jpg",
		"verge_albedo": "forrest_ground_01/forrest_ground_01_diff_2k.jpg",
		"verge_normal": "forrest_ground_01/forrest_ground_01_nor_gl_2k.jpg",
	})


static func terrain_material() -> ShaderMaterial:
	return textured("res://shaders/terrain.gdshader", {
		"grass_albedo": "leafy_grass/leafy_grass_diff_2k.jpg",
		"grass_normal": "leafy_grass/leafy_grass_nor_gl_2k.jpg",
		"meadow_albedo": "sparse_grass/sparse_grass_diff_2k.jpg",
		"dirt_albedo": "forrest_ground_01/forrest_ground_01_diff_2k.jpg",
		"dirt_normal": "forrest_ground_01/forrest_ground_01_nor_gl_2k.jpg",
		"rock_albedo": "aerial_rocks_02/aerial_rocks_02_diff_2k.jpg",
		"rock_normal": "aerial_rocks_02/aerial_rocks_02_nor_gl_2k.jpg",
		"alpine_albedo": "aerial_grass_rock/aerial_grass_rock_diff_2k.jpg",
		"alpine_normal": "aerial_grass_rock/aerial_grass_rock_nor_gl_2k.jpg",
		"sand_albedo": "coast_sand_01/coast_sand_01_diff_2k.jpg",
		"sand_normal": "coast_sand_01/coast_sand_01_nor_gl_2k.jpg",
		"snow_albedo": "snow_02/snow_02_diff_1k.jpg",
	})


static var land_cover_image: Image
static var lakeshore_image: Image
static var land_cover_rect := Vector4.ZERO


## Aeolia's regions as Zephyr sends them (LandCover.swift): dunes, marsh, heath and vineyard weights in RGBA, laid
## over the island by world x and z so the terrain shader paints each region's ground.
static func land_cover(material: ShaderMaterial, p: RefCounted) -> void:
	var origin := Vector2(p.f32(), p.f32())
	var step: float = p.f32()
	var w: int = p.u32()
	var h: int = p.u32()
	var image := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, p.bytes.slice(p.at, p.at + w * h * 4))
	p.at += w * h * 4
	material.set_shader_parameter("land_cover", ImageTexture.create_from_image(image))
	# Zephyr's y runs north and Godot's z south: rows go up the map, so v is -z.
	land_cover_rect = Vector4(origin.x - step * 0.5, origin.y - step * 0.5, w * step, h * step)
	material.set_shader_parameter("land_cover_rect", land_cover_rect)
	land_cover_image = image
	# The lakeshore picture follows, where the link has it.
	if p.at + w * h * 4 <= p.bytes.size():
		lakeshore_image = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, p.bytes.slice(p.at, p.at + w * h * 4))
		p.at += w * h * 4
		material.set_shader_parameter("lakeshore", ImageTexture.create_from_image(lakeshore_image))


## The regions' weights at a point (dunes, marsh, heath, vineyard), for the ground cover to follow the shader.
static func region_at(x: float, z: float) -> Color:
	if land_cover_image == null:
		return Color(0, 0, 0, 0)
	var size := land_cover_image.get_size()
	var i := int((x - land_cover_rect.x) / land_cover_rect.z * size.x)
	var j := int((-z - land_cover_rect.y) / land_cover_rect.w * size.y)
	if i < 0 or j < 0 or i >= size.x or j >= size.y:
		return Color(0, 0, 0, 0)
	return land_cover_image.get_pixel(i, j)


## How much a point is open lakeshore (0 to 1), kept to short grass so the lake shows from its road.
static func lakeshore_at(x: float, z: float) -> float:
	return _shore_at(x, z).r


## How much a point is on a sea cliff (0 to 1), its faces bare rock.
static func sea_cliff_at(x: float, z: float) -> float:
	return _shore_at(x, z).g


static func _shore_at(x: float, z: float) -> Color:
	if lakeshore_image == null:
		return Color(0, 0, 0, 0)
	var size := lakeshore_image.get_size()
	var i := int((x - land_cover_rect.x) / land_cover_rect.z * size.x)
	var j := int((-z - land_cover_rect.y) / land_cover_rect.w * size.y)
	if i < 0 or j < 0 or i >= size.x or j >= size.y:
		return Color(0, 0, 0, 0)
	return lakeshore_image.get_pixel(i, j)


## A photographed surface from Poly Haven: albedo, normal and roughness, laid on by UV or projected from the sides.
static func pbr(id: String, res: String, scale: float, triplanar: bool, tint := Color.WHITE) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var base := PH + "textures/%s/%s_" % [id, id]
	m.albedo_texture = Stylized.soft(id) if stylized() else load(base + "diff_%s.jpg" % res)
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = load(base + "nor_gl_%s.jpg" % res)
	m.roughness_texture = load(base + "rough_%s.jpg" % res)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_scale = Vector3.ONE / scale
	if triplanar:
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
	return m


static func meshes(path: String) -> Array[Mesh]:
	var scene: Node = (load(path) as PackedScene).instantiate()
	var out: Array[Mesh] = []
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		out.append((node as MeshInstance3D).mesh)
	scene.free()
	return out


## Swaps a photoscanned plant's blended materials for the opaque foliage shader, tinted and swaying.
static func foliage(mesh: Mesh, tint: Color, sway: float, sway_height: float) -> Mesh:
	for i in mesh.get_surface_count():
		var source := mesh.surface_get_material(i) as BaseMaterial3D
		if source == null:
			continue
		var m := ShaderMaterial.new()
		m.shader = load(styled("res://shaders/foliage.gdshader"))
		m.set_shader_parameter("albedo_tex", source.albedo_texture)
		m.set_shader_parameter("normal_tex", source.normal_texture)
		# Poly Haven ships a plant's cut-out mask beside its colour, not in the glTF (see fetch_assets.py).
		var mask := source.albedo_texture.resource_path.replace("_diff_", "_alpha_") if source.albedo_texture else ""
		if mask != "" and ResourceLoader.exists(mask):
			m.set_shader_parameter("alpha_tex", load(mask))
			m.set_shader_parameter("use_alpha_tex", true)
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("sway", sway)
		m.set_shader_parameter("sway_height", sway_height)
		mesh.surface_set_material(i, m)
	return mesh


## A generated tree's mesh with bark and leaf materials, by the surfaces' material names, drawn out to LOD_NEAR; its
## lighter middle-distance model (`<path>_mid.glb`, as meta "mid") carries on to LOD_DISTANCE.
static func tree(path: String, bark: String, tint: Color, foliage := "broadleaf") -> Mesh:
	var mesh := _tree_model(path, bark, tint, foliage, 0.0, LOD_NEAR)
	var mid_path := path.replace(".glb", "_mid.glb")
	if ResourceLoader.exists(mid_path):
		mesh.set_meta("mid", _tree_model(mid_path, bark, tint, foliage, LOD_NEAR, LOD_DISTANCE))
	else:
		tree_lod(mesh, 0.0, LOD_DISTANCE)
	return mesh


static func _tree_model(path: String, bark: String, tint: Color, foliage: String, from: float, to: float) -> Mesh:
	var mesh: Mesh = meshes(path)[0]
	for i in mesh.get_surface_count():
		var name := mesh.surface_get_material(i).resource_name
		if name.begins_with("bark"):
			var base := PH + "textures/%s/%s_" % [bark, bark]
			var b := ShaderMaterial.new()
			b.shader = load("res://shaders/bark.gdshader")
			b.set_shader_parameter("albedo_tex", Stylized.soft(bark) if stylized() else load(base + "diff_2k.jpg"))
			b.set_shader_parameter("normal_tex", load(base + "nor_gl_2k.jpg"))
			b.set_shader_parameter("roughness_tex", load(base + "rough_2k.jpg"))
			mesh.surface_set_material(i, b)
		else:
			var m := ShaderMaterial.new()
			m.shader = load(styled("res://shaders/foliage.gdshader"))
			m.set_shader_parameter("albedo_tex", load(GEN + "foliage/%s_color.webp" % foliage))
			m.set_shader_parameter("normal_tex", load(GEN + "foliage/%s_normal.webp" % foliage))
			m.set_shader_parameter("tint", tint)
			m.set_shader_parameter("alpha_cut", 0.45)
			m.set_shader_parameter("sway", 0.06)
			m.set_shader_parameter("sway_height", 12.0)
			m.set_shader_parameter("translucency", 0.6)
			m.set_shader_parameter("crown_cards", true)
			if stylized() and path.get_file().begins_with("poplar"):
				m.set_shader_parameter("column", Vector3(1.5, 3.0, 22.4))
			mesh.surface_set_material(i, m)
	tree_lod(mesh, from, to)
	return mesh


## Sets the distances a tree model is drawn between (tree_lod.gdshaderinc) on all its materials.
static func tree_lod(mesh: Mesh, from: float, to: float) -> void:
	for i in mesh.get_surface_count():
		var m := mesh.surface_get_material(i) as ShaderMaterial
		m.set_shader_parameter("lod_from", from)
		m.set_shader_parameter("lod_to", to)
		m.set_shader_parameter("lod_band", LOD_MARGIN)


## Instances `mesh` at `placed`, cell by cell, each tree going over to `far` (if any) past LOD_DISTANCE; far trees cast
## no shadow, beyond the sun's shadow distance as they mostly are.
static func lod_instances(parent: Node3D, mesh: Mesh, far: Mesh, placed: Array, shadows: bool, painted := false,
		range_end := 0.0) -> void:
	if far == null:
		for cell in _cells(placed, NEAR_CELL if range_end > 0.0 else LOD_CELL).values():
			var mmi := _multimesh(mesh, cell, shadows, painted)
			if range_end > 0.0:
				mmi.visibility_range_end = range_end + mmi.multimesh.get_aabb().size.length() / 2.0
			parent.add_child(mmi)
		return
	for cell in _cells(placed, IMPOSTOR_CELL).values():
		# The impostor's cards cast the near trees' shadows: nearly the same shape from a low sun, at a sliver of the cost.
		if shadows:
			var shade := _multimesh(far.get_meta("shade", far), cell, true)
			shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			parent.add_child(shade)
		parent.add_child(_multimesh(far, cell, false))
	# Full and mid models in small cells, so few trees past their crossover still run their vertices; ranges go by
	# the cell's centre, so the models stay while any corner is within the crossover.
	var mid: Mesh = mesh.get_meta("mid", null)
	for cell in _cells(placed, NEAR_CELL).values():
		var near := _multimesh(mesh, cell, false, painted)
		var reach := near.multimesh.get_aabb().size.length() / 2.0
		near.visibility_range_end = (LOD_NEAR if mid else LOD_DISTANCE) + LOD_MARGIN + reach
		parent.add_child(near)
		if mid:
			var middle := _multimesh(mid, cell, false, painted)
			middle.visibility_range_begin = maxf(LOD_NEAR - reach, 0.0)
			middle.visibility_range_end = LOD_DISTANCE + LOD_MARGIN + reach
			parent.add_child(middle)


static func _cells(placed: Array, size: float) -> Dictionary:
	var cells := {}
	for t: Transform3D in placed:
		var key := Vector2i(floori(t.origin.x / size), floori(t.origin.z / size))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(t)
	return cells


## Limewash colours for house fronts, picked by where each house stands.
const FACADES := [Color(1.12, 1.12, 1.1), Color(1.08, 1.0, 0.82), Color(1.1, 0.86, 0.56), Color(1.08, 0.83, 0.78),
	Color(0.8, 0.9, 1.0), Color(0.86, 0.96, 0.76), Color(1.02, 0.72, 0.56), Color(0.76, 0.74, 0.71)]


static func _multimesh(mesh: Mesh, placed: Array, shadows: bool, painted := false) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	# Painted walls take each instance's colour (the wall material multiplies it in).
	mm.use_colors = painted
	# Each tree's position, by which its shaders cross over to the impostor.
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = placed.size()
	for i in placed.size():
		var t: Transform3D = placed[i]
		mm.set_instance_transform(i, t)
		mm.set_instance_custom_data(i, Color(t.origin.x, t.origin.y, t.origin.z))
		if painted:
			var pick := absi(int(t.origin.x * 0.37) * 31 + int(t.origin.z * 0.29) * 17) % FACADES.size()
			mm.set_instance_color(i, FACADES[pick])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Leaf cards voxelize as solid blocks that black out the woods' bounce light: only buildings feed SDFGI.
	if not painted:
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return mmi


## The material for a part of one of Zephyr's own models, by its name; a lamp's globe and windows glow at night.
static func part_material(part: String, lamp: bool) -> Material:
	if part == "glass" or (part == "wall" and lamp):
		return Atmos.glass(lamp)
	match part:
		"trunk":
			return Look.pbr("pine_bark", "2k", 1.5, true)
		"leaves":
			# Leaf-cluster cards (Leaves.swift): uv's whole part packs a tint and height the repeat drops.
			var leaf := ShaderMaterial.new()
			leaf.shader = load(styled("res://shaders/foliage.gdshader"))
			leaf.set_shader_parameter("albedo_tex", load(GEN + "foliage/broadleaf_color.webp"))
			leaf.set_shader_parameter("normal_tex", load(GEN + "foliage/broadleaf_normal.webp"))
			leaf.set_shader_parameter("tint", Color(0.66, 0.8, 0.4))
			leaf.set_shader_parameter("alpha_cut", 0.45)
			leaf.set_shader_parameter("sway", 0.03)
			leaf.set_shader_parameter("sway_height", 1.5)
			return leaf
		"rock":
			# Cooled to a weathered grey: the photo's tan reads pink in the sun on walls, quays and parapets.
			var stone := ShaderMaterial.new()
			stone.shader = load("res://shaders/stone.gdshader")
			var base := PH + "textures/rock_face_03/rock_face_03_"
			stone.set_shader_parameter("albedo_tex", Stylized.soft("rock_face_03") if stylized() else load(base + "diff_2k.jpg"))
			stone.set_shader_parameter("normal_tex", load(base + "nor_gl_2k.jpg"))
			stone.set_shader_parameter("rough_tex", load(base + "rough_2k.jpg"))
			stone.set_shader_parameter("tint", Color(0.86, 0.97, 1.16))
			return stone
		"wall":
			if stylized():
				return Stylized.plaster()
			var plaster := Look.pbr("white_plaster_02", "1k", 3.0, true, Color(0.93, 0.88, 0.8))
			plaster.vertex_color_use_as_albedo = true
			return plaster
		"roof":
			var clay := ShaderMaterial.new()
			clay.shader = load(styled("res://shaders/clay.gdshader"))
			# Tiles on the slopes, brick courses on brick fronts, gable ends and chimneys rather than a flat colour.
			for k in [["tiles", "clay_roof_tiles_02/clay_roof_tiles_02_%s_2k.jpg"], ["brick", "castle_brick_07/castle_brick_07_%s_1k.jpg"]]:
				var base: String = PH + "textures/" + k[1]
				clay.set_shader_parameter(k[0] + "_albedo", load(base % "diff"))
				clay.set_shader_parameter(k[0] + "_normal", load(base % "nor_gl"))
			return clay
		"paint", "sprintPaint", "climbPaint":
			# Segment signs and road markings, Theme.World's sign white, sprint green and climb red.
			var p := StandardMaterial3D.new()
			p.albedo_color = {"paint": Color(0.95, 0.94, 0.9), "sprintPaint": Color(0.18, 0.62, 0.31),
				"climbPaint": Color(0.81, 0.18, 0.16)}[part]
			p.roughness = 0.6
			return p
		"iron", "glass":
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(0.05, 0.06, 0.07) if part == "glass" else Color(0.12, 0.12, 0.13)
			m.metallic = 0.0 if part == "glass" else 0.8
			if stylized() and part == "iron":
				# Painted ironwork, not a black mirror: shop frames, railings and shutters read as a colour.
				m.albedo_color = Color(0.2, 0.22, 0.22)
				m.metallic = 0.2
			m.roughness = 0.05 if part == "glass" else 0.4
			return m
	var green := StandardMaterial3D.new()
	green.albedo_color = Color(0.1, 0.17, 0.06)
	green.roughness = 0.9
	green.cull_mode = BaseMaterial3D.CULL_DISABLED
	return green
