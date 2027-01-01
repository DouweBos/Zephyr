# The kit make_scenery.py models with: the primitives the app's code models were built from (box, loft, tube, ellipsoid,
# flat polygons), each kept as its own piece in a named material, so a model reads like the code it replaces. Writes
# glTF in Zephyr World's frame (y up, ground at y = 0) with metre UVs (roof slopes: u along the slope, v down it).
import math

import bmesh
import bpy
from mathutils import Matrix, Quaternion, Vector

import buildings_kit

# Materials the building kit doesn't have (linear RGB, roughness): sign green and the regions' greens.
buildings_kit.MATERIALS.update({
    "sprintPaint": ((0.03, 0.34, 0.08), 0.6), "leaves": ((0.39, 0.6, 0.13), 0.9), "foliage": ((0.01, 0.024, 0.005), 0.9),
    "marram": ((0.3, 0.35, 0.12), 0.9), "tyre": ((0.02, 0.02, 0.022), 0.9), "carSilver": ((0.45, 0.47, 0.5), 0.4),
    "steel": ((0.36, 0.38, 0.4), 0.4), "palmLeaf": ((0.06, 0.24, 0.04), 0.8), "paintBlue": ((0.02, 0.15, 0.5), 0.6),
    "paintYellow": ((0.82, 0.5, 0.03), 0.6), "palmTrunk": ((0.2, 0.15, 0.1), 0.9), "palmDead": ((0.36, 0.24, 0.1), 0.95),
    "palmStem": ((0.2, 0.3, 0.06), 0.8), "bench": ((0.03, 0.12, 0.07), 0.6),
})
# Where a wall's thin pieces (frames, glazing bars) read as the plaster's white trim, as the world's trim rule had it.
TRIM = 0.2
UP = Vector((0.0, 1.0, 0.0))


def v3(x, y, z):
    return Vector((x, y, z))


def turn(angle, axis):
    """A rotation by `angle` radians about `axis`, as a 4x4."""
    return Quaternion(Vector(axis).normalized(), angle).to_matrix().to_4x4()


def at(rotation, offset):
    """`rotation` (4x4), then moved to `offset`."""
    m = rotation.copy()
    m.translation = Vector(offset)
    return m


def scale(x, y, z):
    return Matrix.Diagonal((x, y, z, 1.0))


class Piece:
    """One primitive: positions, triangles, whether it's round (smooth shaded) and its own uvs if it carries data."""

    def __init__(self, smooth=False, dims=None):
        self.points = []
        self.tris = []
        self.uvs = None
        self.smooth = smooth
        # Its own extent (thinnest first), kept as it's turned: what the trim rule and the lighter levels go by.
        self.dims = sorted(dims) if dims else None

    def vertex(self, p, uv=None):
        self.points.append(Vector(p))
        if uv is not None:
            if self.uvs is None:
                self.uvs = []
            self.uvs.append(tuple(uv))
        return len(self.points) - 1

    def triangle(self, a, b, c):
        self.tris.append((a, b, c))

    def moved(self, m):
        out = Piece(self.smooth, self.dims and [d * max(m.to_scale()) for d in self.dims])
        out.points = [m @ p for p in self.points]
        out.tris = list(self.tris)
        out.uvs = self.uvs
        if m.to_3x3().determinant() < 0:
            out.tris = [(a, c, b) for a, b, c in out.tris]
        return out

    def size(self):
        if self.dims:
            return self.dims
        lo = [min(p[i] for p in self.points) for i in range(3)]
        hi = [max(p[i] for p in self.points) for i in range(3)]
        return sorted(hi[i] - lo[i] for i in range(3))


class Model:
    """Pieces by material name, in insertion order."""

    def __init__(self):
        self.parts = {}

    def add(self, mat, piece, m=None):
        if piece is None:
            return
        if isinstance(piece, Model):
            for name, pieces in piece.parts.items():
                for p in pieces:
                    self.add(name, p, m)
            return
        if not piece.tris:
            return
        self.parts.setdefault(mat, []).append(piece.moved(m) if m is not None else piece)

    def merge(self, other, m=None):
        self.add(None, other, m)

    def triangles(self):
        return sum(len(p.tris) for pieces in self.parts.values() for p in pieces)

    def pruned(self, keep):
        """A lighter level: only the pieces `keep(material, piece)` keeps."""
        out = Model()
        for name, pieces in self.parts.items():
            for p in pieces:
                if keep(name, p):
                    out.add(name, p)
        return out


# The app's WorldMesh primitives, same arguments.

def cuboid(center, size):
    piece = Piece(dims=[abs(d) for d in size])
    c, h = Vector(center), Vector(size) / 2
    faces = [((1, 0, 0), (0, 1, 0), (0, 0, 1)), ((-1, 0, 0), (0, 1, 0), (0, 0, -1)), ((0, 1, 0), (0, 0, 1), (1, 0, 0)),
             ((0, -1, 0), (0, 0, -1), (1, 0, 0)), ((0, 0, 1), (0, 1, 0), (-1, 0, 0)), ((0, 0, -1), (0, 1, 0), (1, 0, 0))]
    for n, u, v in faces:
        n, u, v = Vector(n) * h, Vector(u), Vector(v)
        uh, vh = u * abs(u.dot(h)), v * abs(v.dot(h))
        mid = c + n
        ids = [piece.vertex(mid + a) for a in (-uh - vh, uh - vh, uh + vh, -uh + vh)]
        piece.triangle(ids[0], ids[1], ids[2])
        piece.triangle(ids[0], ids[2], ids[3])
    return piece


def loft(path, radii, sides, up=UP):
    """A tube through `path`, an ellipse of `radii` (side, up) at each point, capped at both ends."""
    path = [Vector(p) for p in path]
    n = len(path)
    wide = 2 * max(max(r) if isinstance(r, tuple) else r for r in radii)
    piece = Piece(smooth=True, dims=[wide, wide, sum((b - a).length for a, b in zip(path, path[1:]))])
    if n < 2:
        return piece
    rings = []
    for i in range(n):
        forward = (path[min(i + 1, n - 1)] - path[max(i - 1, 0)]).normalized()
        side = forward.cross(Vector(up))
        if side.length < 1e-4:
            side = forward.cross(Vector((1, 0, 0)))
        side.normalize()
        top = side.cross(forward)
        rx, ry = (radii[i], radii[i]) if isinstance(radii[i], (int, float)) else radii[i]
        rings.append([piece.vertex(path[i] + side * math.cos(a) * rx + top * math.sin(a) * ry)
                      for a in (s / sides * 2 * math.pi for s in range(sides))])
    for i in range(n - 1):
        for s in range(sides):
            a, b, c, d = rings[i][s], rings[i][(s + 1) % sides], rings[i + 1][(s + 1) % sides], rings[i + 1][s]
            piece.triangle(a, d, c)
            piece.triangle(a, c, b)
    start, end = piece.vertex(path[0]), piece.vertex(path[-1])
    for s in range(sides):
        piece.triangle(start, rings[0][s], rings[0][(s + 1) % sides])
        piece.triangle(end, rings[-1][(s + 1) % sides], rings[-1][s])
    return piece


def tube(a, b, radius, sides):
    a, b = Vector(a), Vector(b)
    up = v3(0, 0, 1) if abs((b - a).normalized().y) > 0.9 else UP
    return loft([a, b], [radius, radius], sides, up)


def ellipsoid(center, radii, rings=10, segments=14, displace=None):
    piece = Piece(smooth=True, dims=[2 * abs(x) for x in radii])
    c, r = Vector(center), Vector(radii)
    row = segments + 1
    for k in range(rings + 1):
        phi = k / rings * math.pi
        for s in range(row):
            theta = s / segments * 2 * math.pi
            unit = v3(math.sin(phi) * math.cos(theta), math.cos(phi), math.sin(phi) * math.sin(theta))
            push = 1.0 + (displace(unit) if displace else 0.0)
            piece.vertex(c + Vector(tuple(unit[i] * r[i] * push for i in range(3))))
    for k in range(rings):
        for s in range(segments):
            a = k * row + s
            piece.triangle(a, a + 1, a + row + 1)
            piece.triangle(a, a + row + 1, a + row)
    return piece


def polygon(points, flip=False):
    """A flat fan from the first point: a gable, a pennant, a peak."""
    piece = Piece()
    ids = [piece.vertex(p) for p in points]
    for k in range(1, len(ids) - 1):
        piece.triangle(ids[0], ids[k + 1], ids[k]) if flip else piece.triangle(ids[0], ids[k], ids[k + 1])
    return piece


def facing(points, normal):
    """A flat polygon wound to face `normal`."""
    p = [Vector(q) for q in points]
    return polygon(p, flip=(p[1] - p[0]).cross(p[2] - p[0]).dot(Vector(normal)) < 0)


def beam(a, b, thickness):
    """A square timber from `a` to `b`."""
    a, b = Vector(a), Vector(b)
    d = b - a
    if d.length <= 1e-4:
        return None
    rot = UP.rotation_difference(d.normalized()).to_matrix().to_4x4()
    return cuboid((0, 0, 0), (thickness, d.length, thickness)).moved(at(rot, (a + b) / 2))


def lumps(seed, amount):
    """Lumps on a rock or canopy: a few crossing waves over the unit sphere."""
    s = math.sin
    return lambda u: amount * (s(u[0] * 7 + seed) * s(u[1] * 6 + seed * 1.7) * s(u[2] * 8 + seed * 0.6)
                               + 0.5 * s(u[0] * 15 + seed * 2.3) * s(u[2] * 13 + seed))


class Facade:
    """A wall's outside: where it is, which way it faces and which way is right as you look at it."""

    def __init__(self, origin, normal, right):
        self.origin, self.normal, self.right = Vector(origin), Vector(normal), Vector(right)

    def point(self, along, y, out):
        return self.origin + self.right * along + v3(0, y, 0) + self.normal * out

    def cuboid(self, along, y, wide, tall, deep, out):
        r, n = self.right, self.normal
        size = Vector((abs(r.x) * wide + abs(n.x) * deep, tall, abs(r.z) * wide + abs(n.z) * deep))
        return cuboid(self.point(along, y, out), size)


# Writing glTF.

def blender(p):
    """Zephyr World's frame (y up) to Blender's (z up); glTF's export turns it back."""
    return Vector((p[0], -p[2], p[1]))


def _uv(name, normal, points):
    """Metre uvs over the face's dominant plane; roof slopes run u along the slope, v down it from its top."""
    n = Vector(normal)
    if name in ("roof",) and 0.15 < abs(n.y) < 0.98:
        along = UP.cross(n).normalized()
        down = n.cross(along)
        if down.y > 0:
            down = -down
        top = min(p.dot(down) for p in points)
        return [(p.dot(along), p.dot(down) - top) for p in points]
    ax = max(range(3), key=lambda i: abs(n[i]))
    return [[(p[2], p[1]), (p[0], p[2]), (p[0], p[1])][ax] for p in points]


def to_object(model, name):
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    materials = []
    for part, pieces in model.parts.items():
        for piece in pieces:
            mat = "trim" if part == "wall" and piece.size()[1] < TRIM else part
            if mat not in materials:
                materials.append(mat)
            verts = [bm.verts.new(blender(p)) for p in piece.points]
            for tri in piece.tris:
                pts = [piece.points[i] for i in tri]
                normal = (pts[1] - pts[0]).cross(pts[2] - pts[0])
                if normal.length < 1e-9:
                    continue
                corners = [verts[i] for i in tri]
                try:
                    f = bm.faces.new(corners)
                except ValueError:
                    # The same corners wound the other way: a double-sided card or pennant.
                    f = bm.faces.new([bm.verts.new(blender(p)) for p in pts])
                f.material_index = materials.index(mat)
                f.smooth = piece.smooth
                uvs = [piece.uvs[i] for i in tri] if piece.uvs else _uv(mat, normal.normalized(), pts)
                for loop, (u, v) in zip(f.loops, uvs):
                    loop[uv].uv = (u, 1.0 - v)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for m in materials:
        mesh.materials.append(buildings_kit.material(m))
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def export(model, path, name):
    """Writes `model` as a glb; returns its triangles and how far below y = 0 it reaches."""
    obj = to_object(model, name)
    # Round parts shade smooth until faces meet at more than 35 degrees; boxes stay crisp.
    obj.data.set_sharp_from_angle(angle=math.radians(35))
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_normals=True,
                              export_texcoords=True, export_materials="EXPORT", export_animations=False, export_skins=False,
                              export_morph=False, export_vertex_color="NONE")
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    base = min(v.co.z for v in obj.data.vertices)
    mesh = obj.data
    bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.meshes.remove(mesh)
    return tris, base
