# The island life's small procedural models: a flag on its pole, a string of bunting and a bird. The people, animals
# and yachts come from make_people.py, make_animals.py and make_boats.py.
class_name LifeMeshes
extends RefCounted


## A pole `height` tall with a `size` flag at its top flying along +x: the cloth's uv runs out from the pole and down.
static func flag(height: float, size: Vector2, cloth: Material, pole: Material) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := 12
	var rows := 5
	for j in rows + 1:
		for i in cols + 1:
			var u := float(i) / cols
			var v := float(j) / rows
			st.set_uv(Vector2(u, v))
			st.set_normal(Vector3(0, 0, 1))
			st.add_vertex(Vector3(u * size.x, height - v * size.y, 0))
	for j in rows:
		for i in cols:
			var a := j * (cols + 1) + i
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + cols + 1)
			st.add_index(a + 1)
			st.add_index(a + cols + 2)
			st.add_index(a + cols + 1)
	st.set_material(cloth)
	st.commit(mesh)
	var stick := CylinderMesh.new()
	stick.top_radius = 0.02 if height < 3.0 else 0.035
	stick.bottom_radius = stick.top_radius * 1.2
	stick.height = height + 0.1
	stick.radial_segments = 6
	stick.rings = 1
	var arrays := stick.get_mesh_arrays()
	var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for k in p.size():
		p[k].y += height * 0.5
	arrays[Mesh.ARRAY_VERTEX] = p
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(1, pole)
	return mesh


## Pennants on a line across z from -1 to 1 (stretched to the street), sagging from 5.4 m to 4.6 m in the middle;
## colours by the scheme, uv.y how far down a pennant.
static func bunting(scheme: int, cloth: Material) -> ArrayMesh:
	var colours := [Color(0.8, 0.08, 0.06), Color(0.95, 0.95, 0.92), Color(0.08, 0.3, 0.7), Color(0.95, 0.75, 0.1),
		Color(0.1, 0.55, 0.2)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 22
	for k in count:
		var z := (k + 0.5) / count * 2.0 - 1.0
		var sag := 5.4 - 0.8 * (1.0 - z * z)
		st.set_color(colours[(k + scheme * 2) % colours.size()])
		st.set_normal(Vector3(1, 0, 0))
		st.set_uv(Vector2(0, 0))
		st.add_vertex(Vector3(0, sag, z - 0.03))
		st.set_uv(Vector2(0, 0))
		st.add_vertex(Vector3(0, sag, z + 0.03))
		st.set_uv(Vector2(0, 1))
		st.add_vertex(Vector3(0, sag - 0.3, z))
	st.set_material(cloth)
	return st.commit()


## A bird a metre across, wings out along x, flying toward -z.
static func bird(material: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tris := [
		# Body, deep enough to show edge-on, and a fanned tail.
		[Vector3(0, 0, -0.3), Vector3(0.06, 0, 0.0), Vector3(0, 0, 0.32)],
		[Vector3(0, 0, -0.3), Vector3(0, 0, 0.32), Vector3(-0.06, 0, 0.0)],
		[Vector3(0, 0, -0.3), Vector3(0, 0.07, 0.0), Vector3(0.06, 0, 0.0)],
		[Vector3(0, 0, -0.3), Vector3(-0.06, 0, 0.0), Vector3(0, 0.07, 0.0)],
		[Vector3(0, 0, -0.3), Vector3(0.06, 0, 0.0), Vector3(0, -0.06, 0.0)],
		[Vector3(0, 0, -0.3), Vector3(0, -0.06, 0.0), Vector3(-0.06, 0, 0.0)],
		[Vector3(0, 0.07, 0.0), Vector3(0, 0, 0.32), Vector3(0, -0.06, 0.0)],
		[Vector3(0, 0, 0.22), Vector3(0.09, 0, 0.42), Vector3(-0.09, 0, 0.42)],
	]
	for side in [1.0, -1.0]:
		# Inner and outer wing, the outer swept back.
		tris.append([Vector3(0.05 * side, 0, -0.08), Vector3(0.24 * side, 0, -0.06), Vector3(0.05 * side, 0, 0.1)])
		tris.append([Vector3(0.24 * side, 0, -0.06), Vector3(0.24 * side, 0, 0.1), Vector3(0.05 * side, 0, 0.1)])
		tris.append([Vector3(0.24 * side, 0, -0.06), Vector3(0.5 * side, 0, 0.06), Vector3(0.24 * side, 0, 0.1)])
	for t in tris:
		for v: Vector3 in t:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(v.x * 2.0, 0))
			st.add_vertex(v)
	st.set_material(material)
	return st.commit()
