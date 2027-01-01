# Summit Isle's portal gates (spec/composites/climb-islands.md): an original design, two tapering ashlar pylons and a
# deep lintel carrying a slate band with the destination's name and country, the climb's own profile in gilt on the
# cornice, and a glowing channel up each pylon's inner face; and the veil that fills the opening, a quad whose shader
# (surfaces.wgsl's fs_veil) paints a glimpse of where the gate leads. Modelled for a boulevard's gate (7.2 m from the
# middle to each pylon's inner face); the world scales the whole gate to its road. Gate x runs along the road, z across.
import json
import math
import os

import bmesh
import bpy
from mathutils import Vector

import buildings_kit
from scenery_kit import Model, Piece, cuboid, v3

HERE = os.path.dirname(os.path.abspath(__file__))
FONT = os.path.join(HERE, "..", ".cache", "fonts", "BarlowCondensed-ExtraBold.ttf")
CLIMBS_DIR = os.path.join(HERE, "..", "..", "Packages", "ZephyrKit", "Sources", "ZephyrKit", "Resources", "Climbs")

buildings_kit.MATERIALS.update({
    "slate": ((0.025, 0.028, 0.034), 0.6), "gilt": ((0.72, 0.53, 0.22), 0.35), "glow": ((0.6, 0.8, 1.0), 0.2),
    "veil": ((0.5, 0.7, 1.0), 0.2),
})

# The gates by variant, as meshes/src/place/portals.rs's CLIMBS orders them; the last leads back to Gate Plaza.
CLIMBS = ["ventoux-bedoin", "alpe-dhuez", "stelvio-prato", "koppenberg"]
HOME = len(CLIMBS)

OPEN_HALF = 7.2
OPEN_H = 8.0
PYLON_W = 2.0
PYLON_D = 2.4
PYLON_TOP = 11.0
FOUNDATION = 3.0
LINTEL = (8.0, 10.0)
LINTEL_D = 2.5
CORNICE = 10.45
CREST_W = 11.0
CREST_H = 1.9


def climb(cid):
    with open(os.path.join(CLIMBS_DIR, f"{cid}.json")) as f:
        return json.load(f)


def profile(cid, samples=72):
    """The climb's heights along its road, 0 to 1 both ways, at `samples` even steps."""
    road = climb(cid)["road"]
    xs, ys, hs = road["x"], road["y"], road["h"]
    along = [0.0]
    for k in range(1, len(xs)):
        along.append(along[-1] + math.hypot(xs[k] - xs[k - 1], ys[k] - ys[k - 1]))
    total, lo, hi = along[-1], min(hs), max(hs)
    out, j = [], 0
    for s in range(samples + 1):
        d = total * s / samples
        while j < len(along) - 2 and along[j + 1] < d:
            j += 1
        t = (d - along[j]) / max(along[j + 1] - along[j], 1e-6)
        out.append((s / samples, (hs[j] + (hs[j + 1] - hs[j]) * min(max(t, 0.0), 1.0) - lo) / max(hi - lo, 1e-6)))
    return out


def title(cid):
    return "Summit Isle" if cid is None else climb(cid)["name"]


def words(cid):
    if cid is None:
        return "SUMMIT ISLE", "GATE PLAZA"
    c = climb(cid)
    return c["name"].upper(), f"{c['country'].upper()}  \u00b7  {c['published']['summitM']} M"


def tri(piece, a, b, c, normal):
    """A triangle wound to face `normal`."""
    p = piece.points
    if (p[b] - p[a]).cross(p[c] - p[a]).dot(Vector(normal)) < 0:
        b, c = c, b
    piece.triangle(a, b, c)


def frustum(y0, y1, z_in, z_out0, z_out1, d0, d1):
    """A pylon's shaft: its inner face upright at `z_in`, its outer face and depth tapering from y0 to y1."""
    piece = Piece(dims=[abs(z_out0 - z_in), y1 - y0, d0])
    ring = lambda y, zo, d: [v3(-d / 2, y, z_in), v3(d / 2, y, z_in), v3(d / 2, y, zo), v3(-d / 2, y, zo)]
    ia = [piece.vertex(p) for p in ring(y0, z_out0, d0)]
    ib = [piece.vertex(p) for p in ring(y1, z_out1, d1)]
    middle = v3(0, (y0 + y1) / 2, (z_in + (z_out0 + z_out1) / 2) / 2)
    for k in range(4):
        p, q = k, (k + 1) % 4
        out = (piece.points[ia[p]] + piece.points[ia[q]] + piece.points[ib[p]] + piece.points[ib[q]]) / 4 - middle
        out.y = 0
        tri(piece, ia[p], ia[q], ib[q], out)
        tri(piece, ia[p], ib[q], ib[p], out)
    tri(piece, ib[0], ib[1], ib[2], (0, 1, 0))
    tri(piece, ib[0], ib[2], ib[3], (0, 1, 0))
    return piece


def cap(y, z_in, z_out, d, rise):
    """A low pyramid over a pylon's top."""
    piece = Piece(dims=[abs(z_out - z_in), rise, d])
    ids = [piece.vertex(p) for p in (v3(-d / 2, y, z_in), v3(d / 2, y, z_in), v3(d / 2, y, z_out), v3(-d / 2, y, z_out))]
    apex = piece.vertex(v3(0, y + rise, (z_in + z_out) / 2))
    for k in range(4):
        a, b = piece.points[ids[k]], piece.points[ids[(k + 1) % 4]]
        out = (a + b) / 2 - v3(0, y, (z_in + z_out) / 2)
        tri(piece, ids[k], apex, ids[(k + 1) % 4], out + v3(0, 0.5, 0))
    return piece


def lettering(text, cap_height, max_width, spacing=1.0, resolution=3):
    """`text` in Barlow Condensed as flat triangles in the glyphs' own plane (x right, y up, baseline at 0), centred."""
    curve = bpy.data.curves.new("lettering", "FONT")
    curve.body = text
    curve.font = bpy.data.fonts.load(FONT, check_existing=True)
    curve.align_x = "CENTER"
    curve.fill_mode = "FRONT"
    curve.resolution_u = resolution
    curve.space_character = spacing
    obj = bpy.data.objects.new("lettering", curve)
    bpy.context.scene.collection.objects.link(obj)
    mesh = obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    points = [v.co.copy() for v in bm.verts]
    tris = [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh_clear()
    bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.curves.remove(curve)
    lo = min(p.y for p in points)
    tall = max(p.y for p in points) - max(lo, 0.0)
    wide = max(p.x for p in points) - min(p.x for p in points)
    k = min(cap_height / tall, max_width / wide)
    mid = (max(p.x for p in points) + min(p.x for p in points)) / 2
    return [((p.x - mid) * k, p.y * k) for p in points], tris


def face_text(glyphs, x, y, front):
    """Glyphs set on a lintel face at `x`, baseline at `y`, read from the front (-x) or the back (+x)."""
    points, tris = glyphs
    piece = Piece(dims=[0.0, 0.5, 8.0])
    for gx, gy in points:
        piece.vertex(v3(x, y + gy, gx) if front else v3(x, y + gy, -gx))
    for a, b, c in tris:
        tri(piece, a, b, c, (-1, 0, 0) if front else (1, 0, 0))
    return piece


def crest(shapes, y, thickness):
    """Profiles standing side by side on the cornice, a gilt plate each: (z from, z to, height, samples)."""
    piece = Piece(dims=[thickness, CREST_H, CREST_W])
    for z0, z1, tall, samples in shapes:
        front, back = [], []
        for t, h in samples:
            z = z0 + (z1 - z0) * t
            top = y + 0.12 + h * tall
            front.append((piece.vertex(v3(-thickness / 2, y, z)), piece.vertex(v3(-thickness / 2, top, z))))
            back.append((piece.vertex(v3(thickness / 2, y, z)), piece.vertex(v3(thickness / 2, top, z))))
        for k in range(len(front) - 1):
            (a0, a1), (b0, b1) = front[k], front[k + 1]
            (c0, c1), (d0, d1) = back[k], back[k + 1]
            tri(piece, a0, a1, b1, (-1, 0, 0))
            tri(piece, a0, b1, b0, (-1, 0, 0))
            tri(piece, c0, d1, c1, (1, 0, 0))
            tri(piece, c0, d0, d1, (1, 0, 0))
            rise = piece.points[b1] - piece.points[a1]
            up = (0, rise.z, -rise.y)
            tri(piece, a1, c1, d1, up)
            tri(piece, a1, d1, b1, up)
        for (p0, p1), (q0, q1), z in ((front[0], back[0], -1), (front[-1], back[-1], 1)):
            tri(piece, p0, p1, q1, (0, 0, z))
            tri(piece, p0, q1, q0, (0, 0, z))
    return piece


def crest_shapes(cid, samples):
    if cid is not None:
        return [(-CREST_W / 2, CREST_W / 2, CREST_H, profile(cid, samples))]
    # Gate Plaza's: the four climbs side by side, as the plaza's gates are.
    w = CREST_W / len(CLIMBS)
    return [(-CREST_W / 2 + k * w + 0.15, -CREST_W / 2 + (k + 1) * w - 0.15, CREST_H * 0.7, profile(c, samples // 2)) for k, c in enumerate(CLIMBS)]


def frame(cid, letters=3):
    m = Model()
    for side in (-1.0, 1.0):
        z_in, z_out = side * OPEN_HALF, side * (OPEN_HALF + PYLON_W)
        plinth_out = side * (OPEN_HALF + PYLON_W + 0.35)
        m.add("rock", cuboid((0, (0.9 - FOUNDATION) / 2, (z_in + plinth_out) / 2), (PYLON_D + 0.6, 0.9 + FOUNDATION, abs(plinth_out - z_in))))
        m.add("rock", frustum(0.9, PYLON_TOP, z_in, z_out, side * (OPEN_HALF + PYLON_W - 0.45), PYLON_D, PYLON_D - 0.4))
        m.add("rock", cap(PYLON_TOP, z_in, side * (OPEN_HALF + PYLON_W - 0.45), PYLON_D - 0.4, 1.1))
        # The channel the veil's light runs up, set into each pylon's inner face.
        m.add("glow", cuboid((0, (0.9 + LINTEL[0]) / 2, z_in - side * 0.01), (0.34, LINTEL[0] - 0.9, 0.02)))
    span = OPEN_HALF + PYLON_W - 0.2
    m.add("rock", cuboid((0, sum(LINTEL) / 2, 0), (LINTEL_D, LINTEL[1] - LINTEL[0], 2 * span)))
    m.add("rock", cuboid((0, (LINTEL[1] + CORNICE) / 2, 0), (LINTEL_D + 0.5, CORNICE - LINTEL[1], 2 * span + 0.8)))
    name, country = words(cid)
    for sign in (-1.0, 1.0):
        x = sign * (LINTEL_D / 2 + 0.03)
        m.add("slate", cuboid((x, sum(LINTEL) / 2, 0), (0.06, 1.62, 2 * OPEN_HALF - 0.4)))
        if letters:
            ex = sign * (LINTEL_D / 2 + 0.075)
            m.add("gilt", face_text(lettering(name, 0.78, 2 * OPEN_HALF - 1.6, resolution=letters), ex, LINTEL[0] + 0.78, sign < 0))
            m.add("gilt", face_text(lettering(country, 0.3, 2 * OPEN_HALF - 3.0, 1.35, letters), ex, LINTEL[0] + 0.3, sign < 0))
    m.add("gilt", crest(crest_shapes(cid, 72 if letters else 24), CORNICE, 0.26))
    return m


def veil():
    """The opening's field, facing riders riding in (-x), its uvs 0 to 1 across (left to right as they see it) and up
    from the road; a little below it so no seam shows over a cambered road."""
    piece = Piece(dims=[0.0, OPEN_H, 2 * OPEN_HALF])
    corners = [(-OPEN_HALF, -0.3), (OPEN_HALF, -0.3), (OPEN_HALF, OPEN_H), (-OPEN_HALF, OPEN_H)]
    ids = [piece.vertex(v3(0, y, z), ((z + OPEN_HALF) / (2 * OPEN_HALF), y / OPEN_H)) for z, y in corners]
    tri(piece, ids[0], ids[2], ids[1], (-1, 0, 0))
    tri(piece, ids[0], ids[3], ids[2], (-1, 0, 0))
    m = Model()
    m.add("veil", piece)
    return m


STEMS = [(c.split("-")[0], c) for c in CLIMBS] + [("summit_isle", None)]

MODELS = (
    [("props", f"portal_{stem}", f"portal-{k}", f"Portal gate, {title(cid)}", lambda c=cid: frame(c, 2),
      {"mid": lambda c=cid: frame(c, 1), "far": lambda c=cid: frame(c, 0)}) for k, (stem, cid) in enumerate(STEMS)]
    + [("props", f"portal_veil_{stem}", f"portalVeil-{k}", f"Portal veil, {title(cid)}", veil)
       for k, (stem, cid) in enumerate(STEMS)]
)
