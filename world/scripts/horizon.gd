class_name Horizon
extends RefCounted
# Woods out to the horizon: past the ground cover's trees, the level 1 to 3 tiles carry the same trees' impostors where
# the same woods noise (or a climb island's forest map) says trees, sparser and larger the further the tile.

## Metres between candidate trees and how much each is enlarged to fill the gaps, by tile level.
const SPACING := [0.0, 13.0, 22.0, 60.0]
const SCALE := [1.0, 1.0, 1.3, 2.0]
## Hidden within the ground cover's tree radius, so the two never double up.
const BEGIN := 760.0
const CELLS := 16


## Adds the tile's far woods to `tile`; `kinds` holds impostor meshes for broadleaf [0] and conifer [1] trees.
static func woods(tile: Node3D, key: Vector3i, terrain: Array, kinds: Array, noise: FastNoiseLite) -> void:
	var level := key.x
	if level < 1 or kinds.size() < 2 or kinds[0].is_empty() or kinds[1].is_empty():
		return
	var p: PackedVector3Array = terrain[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = terrain[Mesh.ARRAY_TEX_UV]
	var normals: PackedVector3Array = terrain[Mesh.ARRAY_NORMAL]
	var n := CELLS + 1
	if p.size() < n * n:
		return
	var size := p[n - 1].x - p[0].x
	var step: float = SPACING[level]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var groups := {}
	var count := int(size / step)
	for gj in count:
		for gi in count:
			var fx := (gi + rng.randf()) * step / size * CELLS
			var fy := (gj + rng.randf()) * step / size * CELLS
			var i := mini(int(fx), CELLS - 1)
			var j := mini(int(fy), CELLS - 1)
			var a := j * n + i
			var tx := fx - i
			var ty := fy - j
			var h := lerpf(lerpf(p[a].y, p[a + 1].y, tx), lerpf(p[a + n].y, p[a + n + 1].y, tx), ty)
			var x := lerpf(p[a].x, p[a + 1].x, tx)
			var z := lerpf(p[a].z, p[a + n].z, ty)
			var packed := uv[a]
			if h < 3.0 or normals[a].y < 0.78 or fmod(packed.x, 100.0) < 14.0 or packed.y > 0.5:
				continue
			# A climb island says where its forest is; Aeolia's woods follow the ground cover's noise.
			var wooded := floorf(packed.x / 100.0) / 9.0 > rng.randf() if packed.y < 0.0 else noise.get_noise_2d(x, z) >= 0.12
			if not wooded and rng.randf() > 0.04:
				continue
			var conifer := rng.randf() < clampf((h - 35.0) / 90.0, 0.0, 0.92)
			var models: Array = kinds[1 if conifer else 0]
			var mesh: Mesh = models[rng.randi() % models.size()]
			var s: float = SCALE[level] * rng.randf_range(0.75, 1.3)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.85, 1.2), s))
			if not groups.has(mesh):
				groups[mesh] = []
			groups[mesh].append(Transform3D(basis, Vector3(x, h - 0.3, z)))
	for mesh in groups:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		var placed: Array = groups[mesh]
		mm.instance_count = placed.size()
		for k in placed.size():
			var t: Transform3D = placed[k]
			mm.set_instance_transform(k, t)
			mm.set_instance_custom_data(k, Color(t.origin.x, t.origin.y, t.origin.z))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if level == 1:
			mmi.visibility_range_begin = BEGIN
		tile.add_child(mmi)
