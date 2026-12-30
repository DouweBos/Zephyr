# Builds the island's boats to assets/generated/life/: a fishing boat and a yacht moored in the harbours, the yacht
# under sail offshore, the North Bay ferry, and each one's far level (`_far`, a few dozen triangles). Hulls are lofted from stations (curved sections from keel to sheer, a raked stem and a
# transom), with wheelhouse or coachroof, mast, booms and rigging. Each corner's uvs carry its colour code (u) and how
# much it flutters in the wind (v, as glTF stores it, flipped), for the boats' flutter in the wind.
# Run: blender -b --disable-autoexec -P world/tools/make_boats.py
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "generated", "life")
# Colour codes the boats' materials carry.
HULL, WHITE, ANTIFOUL, WOOD, METAL, DARK, ROPE, SAIL = range(8)


class Builder:
    """Faces with a colour code, a flutter weight and smooth or flat shading, gathered into one mesh."""

    def __init__(self):
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("code")

    def face(self, points, code, smooth=False, flutter=None):
        verts = [self.bm.verts.new(p) for p in points]
        f = self.bm.faces.new(verts)
        f.smooth = smooth
        for loop, p in zip(f.loops, points):
            loop[self.uv].uv = (code + 0.5, flutter(p) if flutter else 0.0)
        return f

    def quad_strip(self, rings, code, smooth=True, closed=False, codes=None):
        """Quads between successive rings of points (each the same length)."""
        for a, b in zip(rings, rings[1:]):
            n = len(a)
            for k in range(n if closed else n - 1):
                j = (k + 1) % n
                quad = [a[k], a[j], b[j], b[k]]
                if (quad[0] - quad[1]).length + (quad[2] - quad[3]).length < 1e-5:
                    continue
                c = codes(quad) if codes else code
                self.face(dedupe(quad), c, smooth)

    def tube(self, a, b, r, code, sides=6):
        a, b = Vector(a), Vector(b)
        axis = (b - a).normalized()
        side = axis.cross(Vector((0, 0, 1)) if abs(axis.z) < 0.9 else Vector((1, 0, 0))).normalized()
        up = axis.cross(side)
        ring = lambda c: [c + (side * math.cos(t) + up * math.sin(t)) * r for t in (2 * math.pi * k / sides for k in range(sides))]
        self.quad_strip([ring(a), ring(b)], code, smooth=True, closed=True)

    def box(self, centre, size, code, taper=0.0, lean=0.0):
        """A box, its top `taper` metres narrower each side and leant forward (+y) by `lean`."""
        cx, cy, cz = centre
        sx, sy, sz = (s / 2 for s in size)
        def corner(x, y, z):
            top = z > 0
            return Vector((cx + x * (sx - (taper if top else 0)), cy + y * (sy - (taper if top else 0)) + (lean if top else 0), cz + z * sz))
        c = {(x, y, z): corner(x, y, z) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)}
        for quad in ([(-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)], [(-1, -1, -1), (-1, 1, -1), (1, 1, -1), (1, -1, -1)],
                     [(-1, -1, -1), (1, -1, -1), (1, -1, 1), (-1, -1, 1)], [(1, 1, -1), (-1, 1, -1), (-1, 1, 1), (1, 1, 1)],
                     [(1, -1, -1), (1, 1, -1), (1, 1, 1), (1, -1, 1)], [(-1, 1, -1), (-1, -1, -1), (-1, -1, 1), (-1, 1, 1)]):
            self.face([c[k] for k in quad], code)
        return c

    def finish(self, name):
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=0.0005)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(name)
        self.bm.to_mesh(mesh)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def dedupe(points):
    out = []
    for p in points:
        if not out or (p - out[-1]).length > 1e-5:
            out.append(p)
    if len(out) > 2 and (out[0] - out[-1]).length < 1e-5:
        out.pop()
    return out


def hull(b, length, beam, freeboard, sheer, draft, fullness, stern_width, rake, stations=24, sides=8, strake=True):
    """A hull along +y (bow) from stations: each section curves from keel to sheer, `fullness` under 1 for a boxy
    bilge; the stem rakes forward `rake` metres from waterline to deck. Returns the sheer line, stern to bow."""
    count = stations
    stations = [k / count for k in range(count + 1)]
    rings, sheer_line = [], []
    for s in stations:
        half = beam / 2 * (stern_width + (1 - stern_width) * math.sin(min(1, s / 0.45) * math.pi / 2))
        if s > 0.55:
            half *= math.cos((s - 0.55) / 0.45 * math.pi / 2) ** 0.8
        top = freeboard + sheer * s * s
        bottom = -draft * (1 - s ** 3) * (0.6 + 0.4 * math.sin(math.pi * min(1, s + 0.15)))
        y = -length / 2 + s * length + (rake * (1 - (0 - bottom) / (top - bottom + 1e-6)) if s > 0.98 else 0)
        ring = []
        for k in range(sides + 1):
            t = k / sides * math.pi / 2
            x = half * math.sin(t) ** fullness
            z = top - (top - bottom) * math.cos(t) ** fullness
            # The stem leans forward toward the deck.
            ring.append(Vector((x, y + rake * s ** 8 * (z - bottom) / (top - bottom + 1e-6), z)))
        rings.append([Vector((-p.x, p.y, p.z)) for p in reversed(ring[1:])] + ring)
        sheer_line.append((ring[-1], Vector((-ring[-1].x, ring[-1].y, ring[-1].z))))

    def paint(quad):
        z = sum(p.z for p in quad) / 4
        return ANTIFOUL if z < -0.02 else WHITE if z < 0.14 else HULL
    b.quad_strip(rings, HULL, smooth=True, codes=paint)
    # Transom and deck.
    b.face(list(reversed(rings[0])), HULL)
    for (r1, l1), (r2, l2) in zip(sheer_line, sheer_line[1:]):
        b.face(dedupe([l1, r1, r2, l2]), WOOD)
    # A rubbing strake along the sheer.
    for (r1, l1), (r2, l2) in zip(sheer_line, sheer_line[1:]) if strake else []:
        b.tube(r1 + Vector((0.02, 0, 0.03)), r2 + Vector((0.02, 0, 0.03)), 0.05, WHITE, 4)
        b.tube(l1 + Vector((-0.02, 0, 0.03)), l2 + Vector((-0.02, 0, 0.03)), 0.05, WHITE, 4)
    return sheer_line


def deck_at(line, y):
    """The deck's height and half width at `y` along a sheer line."""
    best = min(line, key=lambda p: abs(p[0].y - y))
    return best[0].z, best[0].x


def fishing_boat():
    b = Builder()
    line = hull(b, length=9.0, beam=3.0, freeboard=0.85, sheer=0.55, draft=0.9, fullness=0.55, stern_width=0.82, rake=0.5)
    z, _ = deck_at(line, 0.5)
    # Wheelhouse forward of amidships: tapered, its front leaning in, windows all round, a roof with an overhang.
    b.box((0, 0.6, z + 1.05), (1.9, 2.0, 2.1), WHITE, taper=0.08, lean=-0.15)
    b.box((0, 0.6, z + 2.18), (2.2, 2.35, 0.12), HULL)
    for x in (-0.94, 0.94):
        for y in (0.15, 0.95):
            b.box((x, y, z + 1.55), (0.04, 0.6, 0.55), DARK)
    b.box((0, 1.56, z + 1.55), (1.5, 0.04, 0.55), DARK)
    b.box((0, -0.41, z + 1.4), (0.75, 0.04, 1.4), DARK)
    # Mast forward with a crossbar and lights, a derrick boom aft, stays to stem and stern.
    mast = Vector((0, 2.3, z))
    top = mast + Vector((0, 0, 5.4))
    b.tube(mast, top, 0.07, METAL)
    b.tube(top + Vector((-0.6, 0, -1.2)), top + Vector((0.6, 0, -1.2)), 0.04, METAL)
    b.tube(mast + Vector((0, 0, 1.6)), Vector((0, -3.6, z + 1.2)), 0.05, METAL)
    bow_z, _ = deck_at(line, 4.4)
    b.tube(top, Vector((0, 4.35, bow_z + 0.1)), 0.012, ROPE, 4)
    b.tube(top, Vector((0, -4.3, z + 0.1)), 0.012, ROPE, 4)
    b.tube(top + Vector((0, 0, -0.3)), Vector((0, -3.6, z + 1.2)), 0.012, ROPE, 4)
    # Gantry over the stern, fish boxes and a coil of net on the aft deck, tyres along the sides.
    for x in (-1.1, 1.1):
        b.tube(Vector((x, -4.1, z)), Vector((x * 0.8, -4.1, z + 2.4)), 0.06, METAL)
    b.tube(Vector((-0.9, -4.1, z + 2.4)), Vector((0.9, -4.1, z + 2.4)), 0.06, METAL)
    for k, (x, y) in enumerate([(-0.6, -1.4), (-0.6, -2.0), (0.55, -1.7)]):
        b.box((x, y, z + 0.2), (0.6, 0.45, 0.35 + 0.05 * k), HULL if k == 1 else WHITE)
    b.box((0.2, -3.1, z + 0.18), (1.3, 0.9, 0.36), ROPE, taper=0.2)
    for side in (-1, 1):
        for y in (-2.5, -0.5, 1.5):
            dz, half = deck_at(line, y)
            b.tube(Vector((side * (half + 0.05), y - 0.25, dz - 0.35)), Vector((side * (half + 0.05), y + 0.25, dz - 0.35)), 0.2, DARK, 8)
    return b.finish("fishing_boat")


def yacht(sails):
    b = Builder()
    line = hull(b, length=10.0, beam=3.3, freeboard=0.75, sheer=0.3, draft=0.55, fullness=0.85, stern_width=0.85, rake=0.9)
    z, half = deck_at(line, 0.0)
    # Coachroof with a window band and a sprayhood, the cockpit coaming aft.
    b.box((0, 0.6, z + 0.28), (2.0, 3.4, 0.56), WHITE, taper=0.15)
    for x in (-0.94, 0.94):
        b.box((x, 0.6, z + 0.33), (0.05, 2.2, 0.16), DARK)
    b.box((0, -1.3, z + 0.32), (1.8, 0.9, 0.5), DARK, taper=0.2, lean=0.2)
    b.box((0, -3.0, z + 0.12), (2.3, 2.6, 0.24), WOOD, taper=0.05)
    # Fin keel and rudder under the hull.
    b.box((0, 0.3, -1.25), (0.16, 1.3, 1.2), ANTIFOUL, taper=0.0, lean=-0.3)
    b.box((0, -4.1, -0.7), (0.08, 0.5, 0.8), ANTIFOUL)
    foot = Vector((0, 1.2, z + 0.56))
    head = foot + Vector((0, 0, 13.0))
    gooseneck = foot + Vector((0, 0, 1.0))
    clew = Vector((0, -3.3, gooseneck.z + 0.1))
    bow_z, _ = deck_at(line, 4.9)
    tack = Vector((0, 4.9, bow_z + 0.05))
    b.tube(foot, head, 0.08, METAL)
    b.tube(gooseneck, clew, 0.06, METAL)
    spreader = foot + Vector((0, 0, 7.5))
    b.tube(spreader + Vector((-0.8, 0, 0)), spreader + Vector((0.8, 0, 0)), 0.03, METAL)
    for side in (-1, 1):
        chain = Vector((side * (half - 0.1), 0.9, z + 0.05))
        b.tube(chain, spreader + Vector((side * 0.8, 0, 0)), 0.01, ROPE, 4)
        b.tube(spreader + Vector((side * 0.8, 0, 0)), head - Vector((0, 0, 0.2)), 0.01, ROPE, 4)
    b.tube(head, tack, 0.012, ROPE, 4)
    b.tube(head, Vector((0, -4.9, z + 0.4)), 0.01, ROPE, 4)
    # Pulpits and guard wires round the deck.
    for side in (-1, 1):
        prev = None
        for y in (-4.4, -2.4, -0.4, 1.6, 3.6):
            dz, h = deck_at(line, y)
            post = Vector((side * (h - 0.12), y, dz + 0.6))
            b.tube(Vector((post.x, y, dz)), post, 0.015, METAL, 4)
            if prev:
                b.tube(prev, post, 0.008, METAL, 4)
            prev = post
    if sails:
        mainsail(b, gooseneck, head - Vector((0, 0, 0.4)), clew)
        mainsail(b, tack + Vector((0, 0, 0.3)), head - Vector((0, 0, 1.6)), Vector((0.5, -0.4, z + 0.9)))
    else:
        # Main furled under its cover along the boom; the jib rolled on the forestay.
        b.tube(gooseneck + Vector((0, -0.2, 0.18)), clew + Vector((0, 0.4, 0.18)), 0.17, HULL, 8)
        b.tube(tack + Vector((0, 0, 0.3)), head - Vector((0, 0, 1.6)), 0.06, SAIL, 6)
    return b.finish("yacht_sailing" if sails else "yacht_moored")


def ferry():
    """A 16 m island ferry: a beamy hull, an open car deck aft behind a bow ramp, the wheelhouse and saloon on a
    raised deck forward of the funnel, rails round the upper deck."""
    b = Builder()
    line = hull(b, length=16.0, beam=5.2, freeboard=1.2, sheer=0.35, draft=1.1, fullness=0.45, stern_width=0.92, rake=0.6)
    z, half = deck_at(line, 0.0)
    # Saloon with a window band, the wheelhouse on top, a funnel aft of it.
    b.box((0, 2.6, z + 1.1), (4.2, 5.6, 2.2), WHITE, taper=0.05)
    for x in (-2.11, 2.11):
        b.box((x, 2.6, z + 1.35), (0.04, 4.6, 0.7), DARK)
    b.box((0, 3.6, z + 2.9), (2.8, 2.4, 1.4), WHITE, taper=0.1, lean=-0.1)
    b.box((0, 4.81, z + 3.05), (2.4, 0.04, 0.6), DARK)
    b.box((0, 3.6, z + 3.66), (3.2, 2.8, 0.12), HULL)
    b.box((0, 0.9, z + 3.0), (0.9, 1.1, 1.8), HULL, taper=0.08, lean=-0.2)
    b.box((0, 0.9, z + 3.95), (0.95, 1.15, 0.12), DARK)
    b.tube(Vector((0, 3.6, z + 3.7)), Vector((0, 3.6, z + 6.0)), 0.06, METAL)
    # Car deck aft: two cars' worth of open deck, bulwarks, and a ramp folded up at the stern.
    b.box((0, -3.6, z + 0.05), (4.6, 7.6, 0.1), DARK)
    for x in (-2.35, 2.35):
        b.box((x, -3.6, z + 0.5), (0.12, 7.6, 1.0), HULL)
    b.box((0, -7.55, z + 1.0), (3.6, 0.15, 2.0), METAL, lean=0.25)
    for k, (x, y, code) in enumerate([(-1.0, -2.2, HULL), (1.0, -5.0, WHITE)]):
        b.box((x, y, z + 0.6), (1.6, 3.6, 0.8), code, taper=0.1)
        b.box((x, y - 0.2, z + 1.25), (1.4, 1.9, 0.5), DARK, taper=0.15)
    for side in (-1, 1):
        prev = None
        for y in (0.2, 1.6, 3.0, 4.4):
            post = Vector((side * 2.0, y, z + 3.2))
            b.tube(Vector((side * 2.0, y, z + 2.2)), post, 0.03, METAL, 4)
            if prev:
                b.tube(prev, post, 0.02, METAL, 4)
            prev = post
    return b.finish("ferry")


def far_boat(kind):
    """A boat's far level: the hull from a few stations, its cabin and, under sail, its two sails."""
    b = Builder()
    if kind == "ferry":
        line = hull(b, length=16.0, beam=5.2, freeboard=1.2, sheer=0.35, draft=1.1, fullness=0.45, stern_width=0.92,
                    rake=0.6, stations=5, sides=2, strake=False)
        z, _ = deck_at(line, 0.0)
        b.box((0, 2.6, z + 1.1), (4.2, 5.6, 2.2), WHITE)
        b.box((0, 3.6, z + 2.9), (2.8, 2.4, 1.4), WHITE)
        b.box((0, 0.9, z + 3.0), (0.9, 1.1, 1.8), HULL)
        return b.finish("ferry_far")
    if kind == "fishing_boat":
        line = hull(b, length=9.0, beam=3.0, freeboard=0.85, sheer=0.55, draft=0.9, fullness=0.55, stern_width=0.82,
                    rake=0.5, stations=5, sides=2, strake=False)
        z, _ = deck_at(line, 0.5)
        b.box((0, 0.6, z + 1.05), (1.9, 2.0, 2.1), WHITE)
        b.box((0, 2.3, z + 2.7), (0.14, 0.14, 5.4), METAL)
        return b.finish("fishing_boat_far")
    line = hull(b, length=10.0, beam=3.3, freeboard=0.75, sheer=0.3, draft=0.55, fullness=0.85, stern_width=0.85,
                rake=0.9, stations=5, sides=2, strake=False)
    z, _ = deck_at(line, 0.0)
    b.box((0, 0.6, z + 0.28), (2.0, 3.4, 0.56), WHITE)
    foot = Vector((0, 1.2, z + 0.56))
    b.box((0, 1.2, z + 7.0), (0.16, 0.16, 13.0), METAL)
    if kind == "yacht_sailing":
        head, clew, tack = foot + Vector((0, 0, 12.6)), Vector((-0.4, -3.3, z + 1.6)), Vector((0, 4.9, z + 0.4))
        b.face([foot + Vector((0, 0, 1.0)), head, clew], SAIL, flutter=lambda p: 1.0 if p == clew else 0.0)
        b.face([tack, head - Vector((0, 0, 1.2)), Vector((-0.5, -0.4, z + 0.9))], SAIL)
    return b.finish(kind + "_far")


def mainsail(b, tack, head, clew):
    """A triangular sail from tack up the luff to the head and out to the clew, bellied 7% of its chord to port and
    fluttering most at its free edge; one-sided, the shader draws both sides."""
    rows, cols = 10, 6
    luff_dir = (head - tack)
    grid = []
    for i in range(rows + 1):
        u = i / rows
        luff = tack + luff_dir * u
        leech = clew + (head - clew) * u
        row = []
        for j in range(cols + 1):
            v = j / cols
            p = luff + (leech - luff) * v
            chord = (leech - luff).length
            p += Vector((-1, 0, 0)) * 0.07 * chord * math.sin(math.pi * v) * (1 - 0.6 * u)
            row.append((p, v))
        grid.append(row)
    for i in range(rows):
        for j in range(cols):
            quad = [grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j]]
            points = dedupe([q[0] for q in quad])
            if len(points) < 3:
                continue
            weight = {tuple(q[0]): q[1] for q in quad}
            b.face(points, SAIL, smooth=True, flutter=lambda p: weight.get(tuple(p), 0.0))


def export(obj, name):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_skins=False, export_animations=False,
                              export_morph=False, export_yup=True, export_materials="NONE", export_normals=True,
                              export_texcoords=True)
    print("WROTE", path, len(obj.data.polygons), "faces")


def main():
    os.makedirs(OUT, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    export(fishing_boat(), "fishing_boat")
    export(yacht(False), "yacht_moored")
    export(yacht(True), "yacht_sailing")
    export(ferry(), "ferry")
    for kind in ("fishing_boat", "yacht_moored", "yacht_sailing", "ferry"):
        export(far_boat(kind), kind + "_far")


main()
