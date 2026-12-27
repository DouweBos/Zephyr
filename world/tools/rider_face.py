# Zephyr World riders' faces and skin detail: each body's facial shape and resting effort (MakeHuman's CC0 targets),
# its eyebrows, and what the skin shader reads: per-vertex cavities for muscle definition (the rest colour's alpha) and
# a mask in the skin's uv space (lips; the thin ears and nose; the stubble zone; the pale bands at kit edges).
# Used by make_rider.py.
import os

import bmesh
import bpy
import numpy as np
from mathutils import Vector

from bl_ext.blender_org.mpfb.services.humanservice import HumanService
from bl_ext.blender_org.mpfb.services.targetservice import TargetService

MH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".cache", "mh")
# Lean, angular faces as the peloton's are, each its own; lips a little parted and eyes narrowed against the wind.
FACES = [
    {"l-cheek-volume-decr": 0.6, "r-cheek-volume-decr": 0.6, "chin-prominent-incr": 0.4, "nose-hump-incr": 0.3,
     "mouth-parling": 0.35, "eye-left-slit": 0.25, "eye-right-slit": 0.25},
    {"head-square": 0.5, "chin-width-incr": 0.4, "l-cheek-bones-incr": 0.4, "r-cheek-bones-incr": 0.4,
     "nose-scale-vert-incr": 0.3, "mouth-parling": 0.25, "eye-left-slit": 0.2, "eye-right-slit": 0.2},
    {"l-cheek-bones-incr": 0.5, "r-cheek-bones-incr": 0.5, "l-cheek-volume-decr": 0.3, "r-cheek-volume-decr": 0.3,
     "mouth-lowerlip-volume-incr": 0.3, "mouth-parling": 0.3, "eye-left-slit": 0.15, "eye-right-slit": 0.15},
    {"head-square": 0.6, "chin-width-incr": 0.5, "chin-prominent-incr": 0.3, "measure-neck-circ-incr": 0.5,
     "nose-flaring-incr": 0.4, "mouth-open": 0.15, "mouth-parling": 0.3, "eye-left-slit": 0.3, "eye-right-slit": 0.3},
]
BROWS = ["eyebrow001", "eyebrow009", "eyebrow006", "eyebrow003"]
SIZE = 1024


def shape_face(body, i):
    """Loads each body's face targets as shape keys, for make_rider.py to apply with its macro shape."""
    for name, weight in FACES[i].items():
        path = TargetService.target_full_path(name)
        if path is None:
            raise ValueError("no MakeHuman target " + name)
        TargetService.load_target(body, path, weight=weight)


def brows(body, style):
    """MakeHuman's eyebrows (CC0), fitted and rigged to the body, joined in as `kit_brows_<style>`."""
    path = os.path.join(MH, "eyebrows", style, style + ".mhclo")
    obj = HumanService.add_mhclo_asset(path, body, asset_type="Eyebrows", subdiv_levels=0)
    # The body's helper mask keeps only its "body" group.
    obj.vertex_groups.new(name="body").add(range(len(obj.data.vertices)), 1.0, "REPLACE")
    for m in list(obj.modifiers):
        if m.type != "ARMATURE":
            obj.modifiers.remove(m)
    obj.data.materials.clear()
    obj.data.materials.append(bpy.data.materials.new("kit_brows_" + style))
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()


def cavity(body):
    """How hollow the surface is at each vertex (0.5 flat, lower in the grooves between muscles, higher on their
    swells), from its neighbours against its normal, into the rest colour's alpha."""
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.verts.ensure_lookup_table()
    bm.normal_update()
    curv = np.zeros(len(bm.verts))
    for v in bm.verts:
        if not v.link_edges:
            continue
        spread = sum((e.other_vert(v).co - v.co for e in v.link_edges), Vector()) / len(v.link_edges)
        edge = sum(e.calc_length() for e in v.link_edges) / len(v.link_edges)
        curv[v.index] = spread.dot(v.normal) / max(edge, 1e-4)
    neighbours = [[e.other_vert(v).index for e in v.link_edges] for v in bm.verts]
    bm.free()
    for _ in range(2):
        curv = np.array([(c + curv[n].mean()) / 2 if n else c for c, n in zip(curv, neighbours)])
    scale = np.percentile(np.abs(curv), 95) or 1.0
    rest = body.data.color_attributes["rest"]
    for i, c in enumerate(curv):
        r = rest.data[i].color
        rest.data[i].color = (r[0], r[1], r[2], 0.5 - 0.5 * float(np.clip(c / scale, -1, 1)))


def smooth01(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def band(t, edge, width):
    """1 across a band `width` long past a kit edge at `edge` along a bone, fading out over its last quarter."""
    return 1.0 - smooth01(edge + width * 0.75, edge + width, t) if t >= edge - 0.005 else 0.0


def masks(body, rig, fit, path):
    """The skin's mask, painted from the body's own vertices into its uv space: lips (red), the thin ears and nose
    (green), where stubble grows (blue) and the pale bands at kit edges where sleeves and shorts ride up (alpha)."""
    groups = {g.index: g.name for g in body.vertex_groups}
    bones = {b.name: b for b in rig.data.bones}
    verts = body.data.vertices
    face_front = min(v.co.y for v in verts if v.co.z > fit.chin.z and abs(v.co.x - fit.cx) < 0.01)
    values = np.zeros((len(verts), 4), np.float32)
    for v in verts:
        weights = {groups[g.group]: g.weight for g in v.groups if g.group in groups}
        bone = max((n for n in weights if n in bones), key=lambda n: weights[n], default=None)
        p = v.co
        lips = weights.get("lips", 0.0)
        ear = weights.get("ears", 0.0)
        nose = 0.0
        if bone == "head" and p.y < face_front + 0.035 and fit.eye.z - 0.075 < p.z < fit.eye.z + 0.005:
            nose = 1.0 - smooth01(0.012, 0.026, abs(p.x - fit.cx))
        stubble = 0.0
        if bone in ("head", "neck_01") and p.y < fit.ear[1].y - 0.005 and p.z < fit.eye.z - 0.045:
            # Jaw, chin and upper lip, thinning out down the throat and up the cheeks.
            throat = smooth01(fit.chin.z - 0.045, fit.chin.z - 0.015, p.z)
            cheek = 1 - smooth01(fit.eye.z - 0.09, fit.eye.z - 0.065, p.z) if abs(p.x - fit.cx) > 0.025 else 1.0
            stubble = throat * cheek * (1.0 - lips)
        tan = 0.0
        if bone:
            limb = bone[:-2] if bone.endswith(("_l", "_r")) else bone
            b = bones[bone]
            axis = b.tail_local - b.head_local
            t = (p - b.head_local).dot(axis) / axis.length_squared
            # Kit edges as make_rider.py cuts them: sleeves, grippers, sock tops (the calf runs knee to ankle).
            if limb == "upperarm":
                tan = band(t, 0.57, 0.05)
            elif limb == "thigh":
                tan = band(t, 0.76, 0.05)
            elif limb == "calf":
                tan = band(-t, -0.42, 0.06)
        values[v.index] = (lips, max(ear, nose), stubble, tan)
    image = raster(body, values)
    img = bpy.data.images.new("mask", SIZE, SIZE, alpha=True, float_buffer=False)
    img.pixels.foreach_set(image.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def raster(body, values):
    """Per-vertex values painted across the skin's faces in uv space, grown a few pixels past their edges."""
    skin = next(i for i, m in enumerate(body.data.materials) if m.name == "kit_skin")
    uv = body.data.uv_layers["UVMap"].data
    out = np.zeros((SIZE, SIZE, 4), np.float32)
    cover = np.zeros((SIZE, SIZE), bool)
    for poly in body.data.polygons:
        if poly.material_index != skin:
            continue
        loops = list(poly.loop_indices)
        pts = [np.array(uv[k].uv) * SIZE for k in loops]
        vals = [values[body.data.loops[k].vertex_index] for k in loops]
        for a, b in zip(range(1, len(loops) - 1), range(2, len(loops))):
            tri(out, cover, (pts[0], pts[a], pts[b]), (vals[0], vals[a], vals[b]))
    for _ in range(4):
        grown = cover.copy()
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            shifted = np.roll(np.roll(out, dy, 0), dx, 1)
            take = ~grown & np.roll(np.roll(cover, dy, 0), dx, 1)
            out[take] = shifted[take]
            grown |= take
        cover = grown
    return out


def tri(out, cover, p, v):
    lo = np.floor(np.min(p, 0)).astype(int).clip(0, SIZE - 1)
    hi = np.ceil(np.max(p, 0)).astype(int).clip(0, SIZE - 1)
    ys, xs = np.mgrid[lo[1]:hi[1] + 1, lo[0]:hi[0] + 1]
    px, py = xs + 0.5, ys + 0.5
    (x0, y0), (x1, y1), (x2, y2) = p
    d = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
    if abs(d) < 1e-9:
        return
    a = ((y1 - y2) * (px - x2) + (x2 - x1) * (py - y2)) / d
    b = ((y2 - y0) * (px - x2) + (x0 - x2) * (py - y2)) / d
    c = 1 - a - b
    inside = (a >= -0.01) & (b >= -0.01) & (c >= -0.01)
    vals = a[..., None] * v[0] + b[..., None] * v[1] + c[..., None] * v[2]
    region = out[lo[1]:hi[1] + 1, lo[0]:hi[0] + 1]
    region[inside] = vals[inside]
    cover[lo[1]:hi[1] + 1, lo[0]:hi[0] + 1] |= inside
