# Dresses one model file as the world draws it, for the asset viewer: generated trees in the foliage and bark shaders, spectators and animals in their life shaders (animated, in a gesture or pose),
# riders as RiderBody in a kit, modelled buildings and props (assets/models) as Modelled dresses them, and any other
# model file in its own glTF materials.
extends RefCounted

## The world's tree species (world_view.gd's _own_models): bark, tint and foliage.
const TREES := {"broadleaf": ["jolcham_oak_bark_01", Color(0.62, 0.8, 0.42), "broadleaf"],
	"poplar": ["bark_willow", Color(0.6, 0.78, 0.4), "broadleaf"],
	"shrub": ["jolcham_oak_bark_01", Color(0.55, 0.72, 0.36), "broadleaf"],
	"conifer": ["pine_bark", Color(0.5, 0.66, 0.42), "conifer"]}
## The life shaders' gestures (people.gdshader) and which have models of their own.
const GESTURES := {"clap": 0, "wave": 1, "cheer": 2, "flag": 3, "crossed": 4, "film": 5, "shout": 6}
const ANIMALS := ["cow", "sheep", "horse"]
## The app's kit colours (Theme.World.kits), skin and bibs, for a rider in the viewer.
const KITS := {"salmon": Color8(0xE8, 0x9A, 0x82), "lilac": Color8(0x9C, 0x7F, 0xB0), "mint": Color8(0x8F, 0xC9, 0xA8),
	"sky": Color8(0x8C, 0xB4, 0xD8), "sand": Color8(0xE5, 0xDC, 0xCB), "navy": Color8(0x2E, 0x3A, 0x55)}
const SKIN := Color8(0xD6, 0xA2, 0x7E)
const BIBS := Color8(0x1C, 0x1E, 0x22)


static func instance(item: Dictionary, level: Dictionary) -> Node3D:
	var path: String = level.get("file", "")
	var variant: String = item.get("variant", "")
	if level.name == "near" and item.get("variant_file", "") != "":
		path = item.variant_file
	var stem := path.get_file().get_basename()
	var res := _res(path)
	match item.get("category", ""):
		"trees":
			for species: String in TREES:
				if stem.begins_with(species) and res != "":
					var tree := _tree(res.replace("_mid.glb", ".glb"), TREES[species])
					return _mesh_node(tree.get_meta("mid") if level.name == "mid" and tree.has_meta("mid") else tree)
		"spectators":
			if res != "":
				return _person(res, variant)
		"animals":
			if res != "":
				return _animal(res, stem)
		"riders":
			if stem.begins_with("rider_") and RiderBody.available():
				return _rider(int(stem.trim_prefix("rider_")), variant)
	var modelled := Modelled.key_for(res)
	if modelled != "":
		return _modelled(res, modelled)
	if res != "" and (stem.contains("boat") or stem.contains("yacht")):
		return _shaded(res, "res://shaders/life/boat.gdshader", {})
	return _file(path)


static var _trees := {}


## A tree as the world dresses it, once per file (its levels share the loaded mesh), drawn at any distance.
static func _tree(res: String, t: Array) -> Mesh:
	if not _trees.has(res):
		var tree := Look.tree(res, t[0], t[1], t[2])
		Look.tree_lod(tree, 0.0, 100000.0)
		if tree.has_meta("mid"):
			Look.tree_lod(tree.get_meta("mid"), 0.0, 100000.0)
		_trees[res] = tree
	return _trees[res]


## A world file's res:// path (imported, as the world loads it), or "" for a file outside the project.
static func _res(path: String) -> String:
	# macOS reaches /tmp and /var through /private: either spelling is the project's.
	var root := ProjectSettings.globalize_path("res://").trim_prefix("/private")
	var file := path.trim_prefix("/private")
	return "res://" + file.substr(root.length()) if file.begins_with(root) else ""


static func _file(path: String) -> Node3D:
	var res := _res(path)
	if res != "" and ResourceLoader.exists(res):
		return (load(res) as PackedScene).instantiate()
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		return null
	var scene: Node3D = doc.generate_scene(state)
	# Animated files play their first animation, looping.
	for player: AnimationPlayer in scene.find_children("*", "AnimationPlayer", true, false):
		var names := player.get_animation_list()
		if not names.is_empty():
			player.get_animation(names[0]).loop_mode = Animation.LOOP_LINEAR
			player.play.call_deferred(names[0])
	return scene


## A modelled building or prop in the world's materials, a house in a limewash as the world paints it.
static func _modelled(res: String, key: String) -> Node3D:
	var mesh := Modelled.dress(res, key)
	var kind: String = Modelled.KINDS[int(key.get_slice(":", 0))]
	if not kind in Modelled.PAINTED:
		return _mesh_node(mesh)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D.IDENTITY)
	mm.set_instance_color(0, Look.FACADES[1])
	var node := Node3D.new()
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	node.add_child(mmi)
	return node


static func _mesh_node(mesh: Mesh) -> Node3D:
	var node := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	node.add_child(mi)
	return node


## One instance in a MultiMesh, as the life draws them, so the shader's per-instance gesture and looks apply.
static func _single(mesh: Mesh, custom: Color) -> Node3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D.IDENTITY)
	mm.set_instance_custom_data(0, custom)
	var node := Node3D.new()
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	node.add_child(mmi)
	return node


static func _shaded(res: String, shader: String, params: Dictionary) -> Node3D:
	var m := ShaderMaterial.new()
	m.shader = load(shader)
	for k: String in params:
		m.set_shader_parameter(k, params[k])
	var mesh: Mesh = Look.meshes(res)[0]
	for s in mesh.get_surface_count():
		mesh.surface_set_material(s, m)
	return _single(mesh, Color(0, 0.3, 0.4, 0.6))


static func _person(res: String, gesture: String) -> Node3D:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/life/people.gdshader")
	var posed := res.replace(".glb", "_%s.glb" % gesture)
	var file := posed if gesture in ["crossed", "film", "shout"] and ResourceLoader.exists(posed) else res
	var mesh: Mesh = Look.meshes(file)[0]
	for s in mesh.get_surface_count():
		mesh.surface_set_material(s, m)
	return _single(mesh, Color(GESTURES.get(gesture, 2) / 16.0, 0.3, 0.37, 0.61))


static func _animal(res: String, stem: String) -> Node3D:
	var species := 0
	for k in ANIMALS.size():
		if stem.begins_with(ANIMALS[k]):
			species = k
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/life/animal.gdshader")
	m.set_shader_parameter("species", species)
	var mesh: Mesh = Look.meshes(res)[0]
	for s in mesh.get_surface_count():
		mesh.surface_set_material(s, m)
	return _single(mesh, Color(0.3, 0.2, 0.5, 1.0 if stem.ends_with("_lying") else 0.0))


static func _rider(build: int, variant: String) -> Node3D:
	var kit: Color = KITS.get(variant.trim_prefix("kit-"), KITS.salmon)
	var materials := {}
	# RiderBody.COVERS by index: jersey, accent, gripper, bibs, skin, hair, glove, sock.
	for pair in [[RiderBody.JERSEY, kit], [RiderBody.ACCENT, kit.darkened(0.45)], [2, BIBS], [RiderBody.BIBS, BIBS], [RiderBody.SKIN, SKIN],
			[RiderBody.HAIR, Color(0.2, 0.13, 0.08)], [6, BIBS], [7, Color(0.92, 0.92, 0.9)]]:
		var m := StandardMaterial3D.new()
		m.albedo_color = pair[1]
		materials[pair[0]] = m
	var node := Node3D.new()
	if RiderBody.bodies.is_empty():
		RiderBody._load()
	var size: float = RiderBody.bodies[build % RiderBody.bodies.size()].get("size", 1.0)
	RiderBody.new(build, build, size, node, materials)
	return node
