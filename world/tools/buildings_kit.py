# The modelling kit for make_buildings.py: a model gathers faces by material in Zephyr World's frame (x right, y up, the
# front at +z), cuts window and door pockets into its walls with Blender's boolean, and exports glTF with metre UVs
# (roof slopes: u along the ridge, v down from it, as paint.wgsl's clay lays its tiles). Materials are named by what they
# are (wall, trim, rock, roof, glass, ...) with plain matte colours, so any engine can draw them and Zephyr World swaps
# in its own shaders by name (ride-engine/crates/render/src/dressing/modelled.rs).
import math

import bmesh
import bpy
from mathutils import Matrix, Vector

# Each material's stand-in colour and roughness for engines that don't dress them (linear RGB).
MATERIALS = {
    "wall": ((0.80, 0.74, 0.62), 0.9), "trim": ((0.86, 0.85, 0.80), 0.8), "rock": ((0.42, 0.40, 0.36), 0.95),
    "roof": ((0.55, 0.18, 0.09), 0.75), "brick": ((0.40, 0.20, 0.13), 0.9), "glass": ((0.03, 0.04, 0.05), 0.1),
    "iron": ((0.04, 0.045, 0.05), 0.5), "timber": ((0.25, 0.16, 0.09), 0.85), "thatch": ((0.30, 0.24, 0.15), 1.0),
    "door": ((0.30, 0.05, 0.04), 0.7), "shutter": ((0.10, 0.20, 0.13), 0.7), "lantern": ((0.6, 0.6, 0.5), 0.1),
    "red": ((0.6, 0.04, 0.03), 0.8), "lamp": ((0.9, 0.85, 0.7), 0.3), "paint": ((0.86, 0.85, 0.80), 0.6),
    "climbPaint": ((0.62, 0.03, 0.02), 0.6), "slate": ((0.05, 0.05, 0.06), 0.7), "signBlue": ((0.02, 0.06, 0.26), 0.6),
}


def blender(p):
    """Zephyr World's frame (y up, +z the front) to Blender's (z up); glTF's export turns it back."""
    return Vector((p[0], -p[2], p[1]))


class Model:
    def __init__(self):
        # Walls go in the solid layer, which `cut` cuts pockets from; the rest (frames, glass, roofs) in the detail layer.
        self.layers = [bmesh.new(), bmesh.new()]
        for bm in self.layers:
            bm.loops.layers.uv.new("UVMap")
        self.layer = 1
        self.materials = []
        self.cutters = []
        # Where faces go: a stack of placements (4x4), the last applied first.
        self.frames = [Matrix.Identity(4)]

    def at(self, matrix):
        """Places what's added inside `with model.at(m):` by `m` (a 4x4 Matrix) within the current placement."""
        model = self

        class Frame:
            def __enter__(self):
                model.frames.append(model.frames[-1] @ matrix)

            def __exit__(self, *exc):
                model.frames.pop()
        return Frame()

    @property
    def bm(self):
        return self.layers[self.layer]

    @property
    def uv(self):
        return self.bm.loops.layers.uv["UVMap"]

    def solid(self):
        """What's added inside `with model.solid():` is wall that pockets cut."""
        model = self

        class Solid:
            def __enter__(self):
                model.layer = 0

            def __exit__(self, *exc):
                model.layer = 1
        return Solid()

    def mat(self, name):
        if name not in self.materials:
            self.materials.append(name)
        return self.materials.index(name)

    def face(self, points, mat, uvs=None, smooth=False):
        points = [self.frames[-1] @ Vector(p) for p in points]
        normal = (points[1] - points[0]).cross(points[2] - points[0])
        if normal.length < 1e-9:
            return None
        verts = [self.bm.verts.new(blender(p)) for p in points]
        f = self.bm.faces.new(verts)
        f.material_index = self.mat(mat)
        f.smooth = smooth
        n = normal.normalized()
        for k, loop in enumerate(f.loops):
            if uvs:
                u, v = uvs[k]
            else:
                # Metres across the face's dominant plane.
                p = points[k]
                ax = max(range(3), key=lambda i: abs(n[i]))
                u, v = [(p[2], p[1]), (p[0], p[2]), (p[0], p[1])][ax]
            loop[self.uv].uv = (u, 1.0 - v)
        return f

    def quad_strip(self, rings, mat, closed=True, smooth=True, caps=False):
        for a, b in zip(rings, rings[1:]):
            n = len(a)
            for k in range(n if closed else n - 1):
                j = (k + 1) % n
                self.face([a[k], a[j], b[j], b[k]], mat, smooth=smooth)
        if caps:
            self.face(list(reversed(rings[0])), mat)
            self.face(rings[-1], mat)

    def box(self, centre, size, mat, rot=None, skip=()):
        """An axis-aligned box (turned by `rot`, a 3x3 Matrix, about its centre); `skip` leaves faces out ("-y")."""
        c = Vector(centre)
        h = [s / 2 for s in size]
        m = rot or Matrix.Identity(3)
        def p(x, y, z):
            return c + m @ Vector((x * h[0], y * h[1], z * h[2]))
        faces = {"+x": [(1, -1, 1), (1, -1, -1), (1, 1, -1), (1, 1, 1)], "-x": [(-1, -1, -1), (-1, -1, 1), (-1, 1, 1), (-1, 1, -1)],
                 "+y": [(-1, 1, 1), (1, 1, 1), (1, 1, -1), (-1, 1, -1)], "-y": [(-1, -1, -1), (1, -1, -1), (1, -1, 1), (-1, -1, 1)],
                 "+z": [(-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)], "-z": [(1, -1, -1), (-1, -1, -1), (-1, 1, -1), (1, 1, -1)]}
        for key, corners in faces.items():
            if key not in skip:
                self.face([p(*q) for q in corners], mat)

    def beam(self, a, b, thickness, mat, depth=None):
        a, b = Vector(a), Vector(b)
        d = b - a
        if d.length < 1e-4:
            return
        rot = Vector((0, 1, 0)).rotation_difference(d.normalized()).to_matrix()
        self.box((a + b) / 2, (thickness, d.length, depth or thickness), mat, rot=rot)

    def ring(self, centre, radius, sides, phase=0.0, rz=None):
        c = Vector(centre)
        return [c + Vector((math.cos(phase + 2 * math.pi * k / sides) * radius, 0,
                            -math.sin(phase + 2 * math.pi * k / sides) * (rz or radius))) for k in range(sides)]

    def loft(self, levels, sides, mat, smooth=True, caps=True, phase=0.0):
        """Rings up through `levels` of (y, radius), round the y axis at x = z = 0 unless levels carry a centre."""
        rings = []
        for lv in levels:
            centre = lv[2] if len(lv) > 2 else (0, lv[0], 0)
            rings.append(self.ring(centre, lv[1], sides, phase))
        self.quad_strip(rings, mat, smooth=smooth)
        if caps:
            self.face(list(reversed(rings[0])), mat)
            if levels[-1][1] > 1e-3:
                self.face(rings[-1], mat)

    def tube(self, a, b, r, mat, sides=8, caps=True):
        a, b = Vector(a), Vector(b)
        axis = (b - a).normalized()
        side = axis.cross(Vector((0, 1, 0)) if abs(axis.y) < 0.9 else Vector((1, 0, 0))).normalized()
        up = axis.cross(side)
        ring = lambda c: [c + (side * math.cos(t) + up * math.sin(t)) * r for t in (2 * math.pi * k / sides for k in range(sides))]
        ra, rb = ring(a), ring(b)
        self.quad_strip([ra, rb], mat)
        if caps:
            self.face(list(reversed(ra)), mat)
            self.face(rb, mat)

    def prism(self, outline, z0, z1, mat):
        """A closed solid: `outline` [(x, y)] counter-clockwise seen from +z, extruded from z0 to z1."""
        front = [(x, y, z1) for x, y in outline]
        back = [(x, y, z0) for x, y in reversed(outline)]
        self.face(front, mat)
        self.face(back, mat)
        n = len(outline)
        for k in range(n):
            (x0, y0), (x1, y1) = outline[k], outline[(k + 1) % n]
            self.face([(x0, y0, z0), (x1, y1, z0), (x1, y1, z1), (x0, y0, z1)], mat)

    def pocket(self, centre, size, rot=None, mat="wall"):
        """A box cut out of the solid layer when the model's cut: a window's or door's reveal, in `mat`."""
        self.carve(lambda c: c.box(centre, size, mat, rot=rot))

    def carve(self, draw):
        """A closed shape `draw(cutter)` adds, cut out of the solid layer, placed where this model's placement is now."""
        frame = self.frames[-1].copy()
        def placed(cutter):
            with cutter.at(frame):
                draw(cutter)
        self.cutters.append(placed)

    def cut(self):
        """Cuts the pockets out of the faces so far; the reveals take each pocket's material."""
        if not self.cutters:
            return
        self.layer = 0
        main = self.to_object("cut-main")
        cutter = Model()
        cutter.materials = self.materials
        for draw in self.cutters:
            draw(cutter)
        tool = cutter.to_object("cut-tool")
        mod = main.modifiers.new("cut", "BOOLEAN")
        mod.operation = "DIFFERENCE"
        mod.solver = "EXACT"
        mod.material_mode = "INDEX"
        # Walls may overlap (a tower against a nave) and pockets meet (doors under loading doors).
        mod.use_self = True
        mod.use_hole_tolerant = True
        mod.object = tool
        depsgraph = bpy.context.evaluated_depsgraph_get()
        mesh = main.evaluated_get(depsgraph).to_mesh()
        self.layers[0].free()
        self.layers[0] = bmesh.new()
        self.layers[0].from_mesh(mesh)
        if "UVMap" not in self.layers[0].loops.layers.uv:
            self.layers[0].loops.layers.uv.new("UVMap")
        main.evaluated_get(depsgraph).to_mesh_clear()
        for obj in (main, tool):
            bpy.data.objects.remove(obj, do_unlink=True)
        self.cutters = []
        # The reveals' new faces get metre UVs like the rest (roof slopes keep their tile UVs).
        roof = self.mat("roof")
        for f in self.bm.faces:
            if f.material_index == roof:
                continue
            n = f.normal
            g = Vector((n.x, n.z, -n.y))
            ax = max(range(3), key=lambda i: abs(g[i]))
            for loop in f.loops:
                c = loop.vert.co
                p = (c.x, c.z, -c.y)
                u, v = [(p[2], p[1]), (p[0], p[2]), (p[0], p[1])][ax]
                loop[self.uv].uv = (u, 1.0 - v)
        self.layer = 1

    def to_object(self, name):
        mesh = bpy.data.meshes.new(name)
        self.bm.to_mesh(mesh)
        for m in self.materials:
            mesh.materials.append(material(m))
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        return obj

    def export(self, path, name):
        self.cut()
        detail = bpy.data.meshes.new("detail")
        self.layers[1].to_mesh(detail)
        self.layers[0].from_mesh(detail)
        bpy.data.meshes.remove(detail)
        self.layer = 0
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=1e-5)
        obj = self.to_object(name)
        # Hard edges where faces meet at more than 35 degrees; round parts are marked smooth.
        obj.data.set_sharp_from_angle(angle=math.radians(35))
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_normals=True,
                                  export_texcoords=True, export_materials="EXPORT", export_animations=False, export_skins=False,
                                  export_morph=False, export_vertex_color="NONE")
        tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
        self.base = min(v.co.z for v in obj.data.vertices)
        bpy.data.objects.remove(obj, do_unlink=True)
        print("WROTE", path, tris, "triangles")
        return tris


_materials = {}


def material(name):
    if name not in _materials:
        m = bpy.data.materials.new(name)
        colour, rough = MATERIALS[name]
        bsdf = m.node_tree.nodes.get("Principled BSDF") if m.node_tree else None
        if bsdf is None:
            m.use_nodes = True
            bsdf = m.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = (*colour, 1.0)
        bsdf.inputs["Roughness"].default_value = rough
        bsdf.inputs["Metallic"].default_value = 0.0
        _materials[name] = m
    return _materials[name]


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _materials.clear()
