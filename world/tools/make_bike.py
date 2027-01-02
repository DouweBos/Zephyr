# A modern carbon road bike for Zephyr World, on the app's geometry (RiderAvatar): an aero frame fused from tube
# sections into one moulded shell, an integrated bar and stem with taped drops and hoods, a saddle and aero post,
# deep carbon wheels with bladed spokes and discs, and the drivetrain. Writes glbs to assets/generated/bike/:
# frame (static on the bike), wheel_front, wheel_rear (about their axles), crank (about the bottom bracket), and
# pedal and shoe (on each of the app's shoes).
#
#   blender -b -P tools/make_bike.py
#   blender -b -P tools/make_bike.py -- frames   (only frame_climb, frame_aero and frame_gravel, the Garage's other frames)
#   blender -b -P tools/make_bike.py -- gravel   (only the gravel frame and its wheels)
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "generated", "bike")

# The app's bike (RiderAvatar, metres; -z forward, +y up, x right).
BB = Vector((0, 0.27, 0.09))
REAR = Vector((0, 0.34, 0.5))
FRONT = Vector((0, 0.34, -0.5))
SEAT = Vector((0, 0.76, 0.225))
HEAD_TOP = Vector((0, 0.84, -0.30))
HEAD_BOTTOM = Vector((0, 0.687, -0.347))
SADDLE = Vector((0, 0.985, 0.3))
# The hoods' and drops' centres either side of the stem: a 38 cm bar (RiderAvatar.hoodX).
BAR = 0.19
CLAMP = HEAD_TOP + Vector((0, 0.035, -0.09))
WHEEL = 0.34
# The rim's outer edge, under the tyre bead: deeper rims reach further in from here.
RIM_BED = 0.3155
CRANK = 0.17


def B(p):
    """App space to Blender's (glTF's Y-up export turns it back)."""
    return Vector((p.x, -p.z, p.y))


def A(x, y, z):
    return B(Vector((x, y, z)))


def clear():
    for collection in (bpy.data.objects, bpy.data.meshes, bpy.data.materials, bpy.data.curves):
        for item in list(collection):
            collection.remove(item)


def material(name):
    return bpy.data.materials.get(name) or bpy.data.materials.new(name)


def catmull(points, samples):
    """A smooth path through `points`, `samples` points per span."""
    if len(points) == 2:
        return [points[0].lerp(points[1], i / samples) for i in range(samples + 1)]
    pts = [points[0] * 2 - points[1]] + list(points) + [points[-1] * 2 - points[-2]]
    out = []
    for i in range(1, len(pts) - 2):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[i + 1], pts[i + 2]
        for k in range(samples):
            t = k / samples
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t))
    out.append(points[-1])
    return out


def sweep(name, points, size, mat, ref=Vector((1, 0, 0)), samples=12, sides=20, power=2.4, caps=True):
    """A tube along a smooth path through `points` (Blender space): its section a superellipse of half-sizes
    size(t) = (along ref, across), so carbon tubes read as rounded-square rather than round."""
    path = catmull(points, samples)
    bm = bmesh.new()
    rings = []
    n = len(path)
    for i, p in enumerate(path):
        t = i / (n - 1)
        tangent = (path[min(i + 1, n - 1)] - path[max(i - 1, 0)]).normalized()
        lateral = ref - tangent * ref.dot(tangent)
        if lateral.length < 1e-4:
            lateral = Vector((0, 0, 1)) - tangent * tangent.z
        lateral.normalize()
        depth = tangent.cross(lateral).normalized()
        hw, hd = size(t)
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides
            c, s = math.cos(a), math.sin(a)
            x = math.copysign(abs(c) ** (2 / power), c) * hw
            y = math.copysign(abs(s) ** (2 / power), s) * hd
            ring.append(bm.verts.new(p + lateral * x + depth * y))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for k in range(sides):
            bm.faces.new((a[k], a[(k + 1) % sides], b[(k + 1) % sides], b[k]))
    if caps:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])
    return finish(name, bm, mat)


def revolve(name, profile, mat, segments=96, closed=True):
    """A ring turned about the X axis from a (x, radius) profile."""
    bm = bmesh.new()
    rings = []
    for k in range(segments):
        a = 2 * math.pi * k / segments
        rings.append([bm.verts.new((x, r * math.cos(a), r * math.sin(a))) for x, r in profile])
    m = len(profile)
    for k in range(segments):
        a, b = rings[k], rings[(k + 1) % segments]
        for i in range(m if closed else m - 1):
            j = (i + 1) % m
            bm.faces.new((a[i], a[j], b[j], b[i]))
    return finish(name, bm, mat)


def disc(name, x, inner, outer, thickness, mat, segments=72, teeth=0, depth=0.0):
    """A flat ring about the X axis, its outer edge toothed when `teeth` is set."""
    profile = []
    count = max(segments, teeth * 2)
    bm = bmesh.new()
    top, bottom = [], []
    for k in range(count):
        a = 2 * math.pi * k / count
        r = outer - (depth if teeth and k % 2 else 0.0)
        for side, ring in ((-1, top), (1, bottom)):
            ring.append((bm.verts.new((x + side * thickness / 2, inner * math.cos(a), inner * math.sin(a))),
                         bm.verts.new((x + side * thickness / 2, r * math.cos(a), r * math.sin(a)))))
    for k in range(count):
        j = (k + 1) % count
        (ti, to), (tj_i, tj_o) = top[k], top[j]
        (bi, bo), (bj_i, bj_o) = bottom[k], bottom[j]
        bm.faces.new((ti, to, tj_o, tj_i))
        bm.faces.new((bi, bj_i, bj_o, bo))
        bm.faces.new((to, bo, bj_o, tj_o))
        bm.faces.new((ti, tj_i, bj_i, bi))
    del profile
    return finish(name, bm, mat)


def box(name, centre, size, mat, bevel=0.003):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])) + centre
    obj = finish(name, bm, mat)
    if bevel <= 0:
        return obj
    mod = obj.modifiers.new("bevel", "BEVEL")
    mod.width = bevel
    mod.segments = 3
    apply_all(obj)
    return obj


def finish(name, bm, mat):
    bm.normal_update()
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(material(mat))
    for poly in mesh.polygons:
        poly.use_smooth = True
    return obj


def apply_all(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    for m in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    objs[0].name = name
    return objs[0]


def fuse(objs, name, voxel=0.0018, keep=0.12):
    """Tube sections welded into one moulded shell: remeshed as a single volume, smoothed and thinned out again."""
    obj = join(objs, name)
    mod = obj.modifiers.new("remesh", "REMESH")
    mod.mode = "VOXEL"
    mod.voxel_size = voxel
    mod.adaptivity = 0.0
    smooth = obj.modifiers.new("smooth", "SMOOTH")
    smooth.factor = 0.6
    smooth.iterations = 4
    dec = obj.modifiers.new("decimate", "DECIMATE")
    dec.ratio = keep
    apply_all(obj)
    for poly in obj.data.polygons:
        poly.use_smooth = True
    return obj


def frame(style="standard"):
    """The frame shell: the standard aero-ish frame, the Ascent's slim round tubes ("climb"), the Gale's deep,
    truncated aero tubes ("aero") or the gravel frame's round tubes, steeply sloping top tube and wide stays ("gravel")."""
    gravel = style == "gravel"
    climb, aero = style == "climb" or gravel, style == "aero"
    # Where the top tube meets the seat tube: well down it on the gravel frame's compact cluster.
    cluster = SEAT + (Vector((0, -0.075, -0.022)) if gravel else Vector((0, 0, 0)))
    girth = 1.12 if gravel else 1.0

    def tube(name, points, size, round_size=None, **kw):
        """A frame tube: round and slim on the climbing frame, deeper and flatter-sided on the aero one."""
        if climb and round_size is not None:
            return sweep(name, points, lambda t: tuple(v * girth for v in round_size(t)), "bike_paint", power=2.0, **kw)
        if aero:
            return sweep(name, points, lambda t: (size(t)[0] * 0.85, size(t)[1] * 1.4), "bike_paint", power=3.4, **kw)
        return sweep(name, points, size, "bike_paint", **kw)

    parts = []
    head_axis = (HEAD_TOP - HEAD_BOTTOM).normalized()
    # Tapered head tube with an aero fairing behind it.
    parts.append(tube("head", [B(HEAD_BOTTOM - head_axis * 0.025), B(HEAD_TOP + head_axis * 0.012)],
                      lambda t: (0.027 - 0.005 * t, 0.04 - 0.007 * t), lambda t: (0.022 - 0.004 * t, 0.022 - 0.004 * t)))
    # Down tube: deep and flat-sided, flaring into the head tube and the bottom bracket.
    down_foot = BB + (Vector((0, 0.012, -0.014)) if climb else Vector((0, 0.025, -0.035)))
    parts.append(tube("down", [B(down_foot), B(BB.lerp(HEAD_BOTTOM, 0.5)), B(HEAD_BOTTOM + Vector((0, 0.01, 0.012)))],
                      lambda t: (0.03 - 0.004 * t, 0.042 - 0.007 * t), lambda t: (0.021 - 0.003 * t, 0.021 - 0.003 * t)))
    # Top tube, sloping, slimming toward the seat.
    parts.append(tube("top", [B(HEAD_TOP + Vector((0, -0.028, 0.012))), B(HEAD_TOP.lerp(cluster, 0.5) + Vector((0, -0.004, 0))), B(cluster + Vector((0, 0.005, 0.004)))],
                      lambda t: (0.022 - 0.004 * t, 0.03 - 0.007 * t), lambda t: (0.016 - 0.002 * t, 0.016 - 0.002 * t)))
    if climb:
        # A straight round seat tube, bottom bracket to the top tube.
        parts.append(tube("seat", [B(BB), B(SEAT + Vector((0, 0.03, 0.009)))], None, lambda t: (0.017, 0.017)))
    else:
        # Aero seat tube curving round the rear wheel.
        parts.append(tube("seat", [B(BB), B(Vector((0, 0.52, 0.132))), B(SEAT + Vector((0, 0.05, 0.014)))],
                          lambda t: (0.024 - 0.004 * t, 0.037 - 0.009 * t)))
    # Bottom bracket shell.
    parts.append(sweep("bb", [A(-0.044, BB.y, BB.z), A(0.044, BB.y, BB.z)], lambda t: (0.024, 0.024), "bike_paint",
                       ref=Vector((0, 0, 1))))
    for side in (-1, 1):
        # Wider on the gravel frame, for its 40 mm tyres.
        dropout = Vector((side * (0.07 if gravel else 0.064), REAR.y, REAR.z))
        # Seat stays: dropped well below the top tube, or meeting it on the climbing and gravel frames.
        stay_top = SEAT + Vector((side * 0.014, -0.065, 0.006)) if not climb else cluster + Vector((side * 0.013, -0.012, 0.012))
        parts.append(tube("stay", [B(stay_top), B(stay_top.lerp(dropout, 0.5) + Vector((side * 0.012, 0, 0))), B(dropout + Vector((0, 0.012, -0.004)))],
                          lambda t: (0.0105 - 0.002 * t, 0.017 - 0.004 * t), lambda t: (0.0075 - 0.0015 * t, 0.0075 - 0.0015 * t)))
        # Chain stays, deep at the bottom bracket.
        parts.append(tube("chainstay", [B(BB + Vector((side * 0.032, 0.004, 0.012))), B(BB.lerp(dropout, 0.5) + Vector((side * 0.012, 0.0, 0))), B(dropout + Vector((0, -0.004, -0.01)))],
                          lambda t: (0.013 - 0.003 * t, 0.025 - 0.01 * t), lambda t: (0.01 - 0.002 * t, 0.012 - 0.003 * t)))
        parts.append(box("dropout", B(dropout), (0.008, 0.03, 0.03), "bike_paint", 0.004))
        # Fork blades, deep and bladed, bowing forward to the axle; slim and round on the climbing frame.
        crown = HEAD_BOTTOM + Vector((side * 0.043, -0.03, -0.006))
        tip = Vector((side * (0.058 if gravel else 0.05), FRONT.y, FRONT.z))
        parts.append(tube("fork", [B(crown), B(crown.lerp(tip, 0.5) + Vector((0, 0, -0.012))), B(tip)],
                          lambda t: (0.014 - 0.004 * t, 0.03 - 0.012 * t), lambda t: (0.011 - 0.003 * t, 0.014 - 0.004 * t)))
    parts.append(box("crown", B(HEAD_BOTTOM + Vector((0, -0.024, -0.004))), (0.105 if not climb else 0.098, 0.05, 0.03), "bike_paint", 0.012))
    shell = fuse(parts, "frame")
    return [shell]


def cockpit():
    objs = []
    head_axis = (HEAD_TOP - HEAD_BOTTOM).normalized()
    # Spacers under a one-piece bar and stem.
    objs.append(sweep("spacers", [B(HEAD_TOP), B(HEAD_TOP + head_axis * 0.018)], lambda t: (0.019, 0.026), "bike_carbon",
                      ref=Vector((1, 0, 0))))
    stem = [B(HEAD_TOP + head_axis * 0.012), B(CLAMP + Vector((0, -0.004, 0.04))), B(CLAMP)]
    tops = [B(CLAMP + Vector((x, 0, 0.002 * abs(x) / (BAR - 0.02)))) for x in (-(BAR - 0.02), -0.1, 0.0, 0.1, BAR - 0.02)]
    bar = fuse([sweep("stem", stem, lambda t: (0.017, 0.019), "bike_carbon", ref=Vector((1, 0, 0))),
                sweep("tops", tops, lambda t: (0.0115, 0.024), "bike_carbon", ref=Vector((0, 0, 1)))],
               "bar", voxel=0.0012, keep=0.25)
    objs.append(bar)
    for side in (-1, 1):
        x = side * BAR
        # Taped from the tops' corner round the drops.
        drop = [CLAMP + Vector((side * (BAR - 0.04), 0, 0.0)), CLAMP + Vector((side * (BAR - 0.005), 0, -0.02)), CLAMP + Vector((x, -0.005, -0.06)),
                CLAMP + Vector((x, -0.04, -0.09)), CLAMP + Vector((x, -0.1, -0.08)), CLAMP + Vector((x, -0.13, -0.04)),
                CLAMP + Vector((x, -0.135, 0.03))]
        objs.append(sweep("tape", [B(p) for p in drop], lambda t: (0.0125, 0.0125), "bike_tape", samples=10, sides=16, power=2.0))
        # Hood over the lever body, rising into a horn at the front.
        hood = [CLAMP + Vector((x, -0.004, -0.045)), CLAMP + Vector((x, 0.01, -0.072)), CLAMP + Vector((x, 0.027, -0.097)),
                CLAMP + Vector((x, 0.042, -0.106))]
        objs.append(sweep("hood", [B(p) for p in hood], lambda t: (0.0145 - 0.004 * t * t, 0.017 + 0.004 * math.sin(t * math.pi) - 0.008 * t ** 3),
                          "bike_rubber", samples=10))
        lever = [CLAMP + Vector((x, 0.03, -0.106)), CLAMP + Vector((x, -0.03, -0.112)), CLAMP + Vector((x, -0.085, -0.098)),
                 CLAMP + Vector((x - side * 0.004, -0.11, -0.085))]
        objs.append(sweep("lever", [B(p) for p in lever], lambda t: (0.005, 0.011 - 0.003 * t), "bike_carbon", samples=8))
    return objs


def saddle_and_post():
    objs = []
    seat_axis = (SEAT - BB).normalized()
    # The post runs up to the saddle's rails.
    top = SEAT + seat_axis * ((SADDLE.y - 0.03 - SEAT.y) / seat_axis.y)
    objs.append(sweep("post", [B(SEAT + seat_axis * 0.03), B(top)], lambda t: (0.012, 0.022), "bike_carbon", ref=Vector((1, 0, 0))))
    objs.append(box("clamp", B(top + Vector((0, 0.008, 0.0))), (0.03, 0.045, 0.016), "bike_carbon", 0.004))
    # Saddle: wide at the back for the sit bones, a long narrow nose, a channel down the middle.
    def width(t):
        return 0.068 * (1 - t) ** 0.35 * (1 - 0.72 * t ** 1.6) + 0.006

    def size(t):
        return (width(t), 0.016 - 0.005 * t)

    path = [Vector((0, SADDLE.y - 0.014 + 0.006, 0.395)), Vector((0, SADDLE.y - 0.014, 0.32)), Vector((0, SADDLE.y - 0.015, 0.22)),
            Vector((0, SADDLE.y - 0.016, 0.155))]
    saddle = sweep("saddle", [B(p) for p in path], size, "bike_saddle", samples=12, sides=24, power=3.0)
    objs.append(saddle)
    for side in (-1, 1):
        rail = [Vector((side * 0.022, SADDLE.y - 0.028, 0.37)), Vector((side * 0.02, top.y + 0.004, 0.29)),
                Vector((side * 0.012, SADDLE.y - 0.026, 0.19))]
        objs.append(sweep("rail", [B(p) for p in rail], lambda t: (0.0035, 0.0035), "bike_metal", samples=6, sides=8, power=2.0))
    return objs


def bottle(lift=0.068):
    """The bottle and cage on the down tube, `lift` off its axis (less on a slim tube)."""
    objs = []
    axis = (HEAD_BOTTOM - BB).normalized()
    up = Vector((0, axis.z, -axis.y)) * -1
    if up.y < 0:
        up = -up
    base = BB + axis * 0.16 + up * lift
    tip = base + axis * 0.2
    objs.append(sweep("bottle", [B(base), B(base + axis * 0.012), B(tip - axis * 0.03), B(tip)],
                      lambda t: (0.036 if 0.04 < t < 0.85 else 0.03, 0.036 if 0.04 < t < 0.85 else 0.03), "bike_bottle",
                      samples=6, sides=24, power=2.0))
    objs.append(sweep("cap", [B(tip - axis * 0.004), B(tip + axis * 0.03)], lambda t: (0.016 - 0.008 * t, 0.016 - 0.008 * t),
                      "bike_carbon", samples=4, sides=16, power=2.0))
    for k in (0.03, 0.17):
        objs.append(sweep("cage", [B(BB + axis * (0.16 + k) + up * (lift - 0.038)), B(BB + axis * (0.16 + k) + up * (lift - 0.003))],
                          lambda t: (0.004, 0.038), "bike_carbon", samples=2, sides=8))
    return objs


def drivetrain():
    objs = []
    chain_x = 0.045
    # Chain: the upper run from the big ring's top to the cassette, the lower round the derailleur.
    upper = [Vector((chain_x, BB.y + 0.105, BB.z)), Vector((chain_x, REAR.y + 0.045, REAR.z))]
    lower = [Vector((chain_x, BB.y - 0.105, BB.z)), Vector((chain_x + 0.02, REAR.y - 0.165, REAR.z - 0.02))]
    for run in (upper, lower):
        objs.append(sweep("chain", [B(p) for p in run], lambda t: (0.0045, 0.0042), "bike_chain", samples=2, sides=8))
    # Rear derailleur hanging off the right dropout, its cage and two jockey wheels.
    body = Vector((0.074, REAR.y - 0.04, REAR.z + 0.02))
    objs.append(box("mech", B(body), (0.022, 0.045, 0.04), "bike_carbon", 0.006))
    cage_top, cage_bottom = Vector((chain_x + 0.012, REAR.y - 0.085, REAR.z + 0.005)), Vector((chain_x + 0.02, REAR.y - 0.165, REAR.z - 0.02))
    objs.append(sweep("cage", [B(cage_top), B(cage_bottom)], lambda t: (0.003, 0.013), "bike_carbon", samples=2, sides=8))
    for p in (cage_top, cage_bottom):
        w = disc("jockey", 0, 0.004, 0.017, 0.006, "bike_metal", segments=24, teeth=12, depth=0.003)
        w.location = B(p)
        apply_transform(w)
        objs.append(w)
    # Front derailleur on the seat tube over the big ring.
    fd = Vector((0.04, BB.y + 0.118, BB.z + 0.03))
    objs.append(box("fd", B(fd), (0.012, 0.055, 0.018), "bike_carbon", 0.004))
    # Disc calipers: on the left chain stay and behind the left fork leg.
    objs.append(box("caliper_r", B(Vector((-0.058, REAR.y + 0.035, REAR.z - 0.06))), (0.022, 0.05, 0.03), "bike_carbon", 0.007))
    objs.append(box("caliper_f", B(Vector((-0.058, FRONT.y + 0.06, FRONT.z + 0.04))), (0.022, 0.05, 0.03), "bike_carbon", 0.007))
    return objs


def apply_transform(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def wheel(rear, depth=50, gravel=False):
    """A wheel: a carbon rim `depth` mm deep with a 28 mm tyre, or the gravel frame's 25 mm rim on a knobbed 40 mm tyre,
    the same height overall so the bike sits where the road bike does."""
    objs = []
    # The tyre's half width and half height; the rim's bed drops by the extra height.
    half_w, half_h = (0.0195, 0.019) if gravel else (0.0138, 0.0145)
    tyre_r = WHEEL - half_h
    bed = RIM_BED - 2 * (half_h - 0.0145)
    scale = 1.35 if gravel else 1.0
    # The 50 mm profile stretched from the tyre bed, wide at the tyre, rounded at the spokes.
    rim = [(0.0128, 0.3135), (0.0138, 0.303), (0.0135, 0.29), (0.0124, 0.278), (0.0098, 0.268), (0.0052, 0.2625),
           (0.0, 0.2612), (-0.0052, 0.2625), (-0.0098, 0.268), (-0.0124, 0.278), (-0.0135, 0.29), (-0.0138, 0.303),
           (-0.0128, 0.3135), (-0.009, 0.3155), (0.009, 0.3155)]
    rim = [(x * scale, bed - (RIM_BED - r) * depth / 50) for x, r in rim]
    objs.append(revolve("rim", rim, "bike_rim", segments=128))
    tyre = [(half_w * math.cos(a), tyre_r + half_h * math.sin(a)) for a in [2 * math.pi * k / 20 for k in range(20)]]
    objs.append(revolve("tyre", tyre, "bike_tyre", segments=128))
    if gravel:
        # Knobs: a file down the crown and staggered rows on either shoulder.
        for k in range(60):
            for x, lift in ((0.0, 0.0), (0.0115 if k % 2 else -0.0115, -0.005)):
                # Built at the top of the wheel, then turned round the axle.
                knob = box("knob", Vector((x, WHEEL + lift - 0.0008, 0)), (0.007, 0.003, 0.0055), "bike_tyre", 0)
                knob.rotation_euler = (2 * math.pi * k / 60, 0, 0)
                apply_transform(knob)
                objs.append(knob)
    # Hub, flanges and 24 bladed spokes, alternating sides.
    objs.append(sweep("hub", [A(-0.05, 0, 0), A(0.05, 0, 0)], lambda t: (0.016 + 0.004 * math.sin(t * math.pi),) * 2, "bike_carbon",
                      ref=Vector((0, 0, 1)), samples=8, sides=20, power=2.0))
    for x in (-0.03, 0.03):
        objs.append(disc("flange", x, 0.012, 0.029, 0.004, "bike_carbon", segments=40))
    for k in range(24):
        a = 2 * math.pi * k / 24
        side = -1 if k % 2 else 1
        out = Vector((0, math.cos(a), math.sin(a)))
        tangent = Vector((0, -math.sin(a), math.cos(a)))
        hub = Vector((side * 0.03, 0, 0)) + out * 0.026
        rim_end = out * (bed - (RIM_BED - 0.264) * depth / 50)
        objs.append(sweep("spoke", [hub, rim_end], lambda t: (0.0011, 0.0024), "bike_metal", ref=tangent, samples=1, sides=6))
    # Disc rotor on the left with a six-arm spider.
    objs.append(disc("rotor", -0.046, 0.066, 0.08, 0.0018, "bike_rotor", segments=72))
    for k in range(6):
        a = 2 * math.pi * k / 6
        out = Vector((0, math.cos(a), math.sin(a)))
        objs.append(sweep("spider", [Vector((-0.046, 0, 0)) + out * 0.018, Vector((-0.046, 0, 0)) + out * 0.07],
                          lambda t: (0.0012, 0.006), "bike_metal", ref=Vector((1, 0, 0)), samples=1, sides=6))
    if rear:
        for i in range(11):
            r = 0.058 - i * 0.0034
            objs.append(disc("cog", 0.024 + i * 0.0036, 0.016, r, 0.0018, "bike_metal", teeth=int(r * 600), depth=0.0022))
    suffix = "_gravel" if gravel else "" if depth == 50 else "_%d" % depth
    return join(objs, ("wheel_rear" if rear else "wheel_front") + suffix)


def crank():
    objs = [sweep("spindle", [A(-0.07, 0, 0), A(0.07, 0, 0)], lambda t: (0.012, 0.012), "bike_metal", ref=Vector((0, 0, 1)),
                  samples=1, power=2.0)]
    # 52/36 rings on a four-arm spider.
    objs.append(disc("big", 0.046, 0.088, 0.106, 0.0035, "bike_ring", teeth=52, depth=0.0035))
    objs.append(disc("small", 0.039, 0.058, 0.074, 0.0035, "bike_ring", teeth=36, depth=0.0035))
    for k in range(4):
        a = 2 * math.pi * k / 4 + 0.3
        out = Vector((0, math.cos(a), math.sin(a)))
        objs.append(sweep("arm", [Vector((0.05, 0, 0)) + out * 0.015, Vector((0.044, 0, 0)) + out * 0.092],
                          lambda t: (0.004, 0.009 - 0.003 * t), "bike_carbon", ref=Vector((1, 0, 0)), samples=1, sides=8))
    for side in (-1, 1):
        start = Vector((side * 0.058, 0, 0))
        end = Vector((side * 0.075, 0, -side * CRANK))
        objs.append(sweep("crankarm", [start, start.lerp(end, 0.5) + Vector((side * 0.004, 0, 0)), end],
                          lambda t: (0.0085, 0.021 - 0.007 * t), "bike_carbon", ref=Vector((1, 0, 0)), samples=6))
        objs.append(sweep("axle", [end, end + Vector((side * 0.035, 0, 0))], lambda t: (0.006, 0.006), "bike_metal",
                          ref=Vector((0, 0, 1)), samples=1, power=2.0))
    return join(objs, "crank")


def pedal():
    # A road pedal body: a low wedge under the cleat, its steel wear plate on top.
    body = sweep("pedal", [A(-0.032, -0.006, 0.0), A(0.032, -0.006, 0.0)], lambda t: (0.007, 0.034), "bike_carbon",
                 ref=Vector((0, 0, 1)), samples=1, sides=16, power=3.0)
    plate = box("plate", A(0, 0.002, 0), (0.05, 0.03, 0.002), "bike_metal", 0.0008)
    return join([body, plate], "pedal")


def shoe():
    """A road shoe in the app's shoe space (RiderLimbs.shoe: sole at -0.039, toe at -0.21, heel at 0.075): a stiff
    carbon sole with bumpers, an upper shaped heel to toe and open at the ankle, a dial over the instep and a strap
    across the forefoot."""
    sole_top = -0.031

    def width(t):
        return [0.031, 0.037, 0.04, 0.043, 0.047, 0.045, 0.037, 0.02][min(int(t * 7), 6)] * (1 - (t * 7 % 1)) + \
            [0.031, 0.037, 0.04, 0.043, 0.047, 0.045, 0.037, 0.02][min(int(t * 7) + 1, 7)] * (t * 7 % 1)

    def height(t):
        keys = [0.088, 0.09, 0.083, 0.068, 0.054, 0.042, 0.032, 0.016]
        i = min(int(t * 7), 6)
        f = t * 7 - i
        return keys[i] * (1 - f) + keys[i + 1] * f

    zs = lambda t: 0.072 - 0.28 * t
    ts = [i / 20 for i in range(21)]
    upper = sweep("upper", [A(0, sole_top + height(t) / 2 - 0.004, zs(t)) for t in ts],
                  lambda t: (width(t), height(t) / 2 + 0.004), "shoe_upper", samples=2, sides=28, power=2.6)
    # The ankle opening over the heel.
    import bmesh as _bm
    bm = _bm.new()
    bm.from_mesh(upper.data)
    cut = []
    for f in bm.faces:
        c = f.calc_center_median()
        z_app, y_app = -c.y, c.z
        t = (0.072 - z_app) / 0.28
        if 0.0 < t < 0.4 and y_app > sole_top + height(t) * (0.62 + 0.3 * t):
            cut.append(f)
    _bm.ops.delete(bm, geom=cut, context="FACES")
    bm.to_mesh(upper.data)
    bm.free()
    sub = upper.modifiers.new("sub", "SUBSURF")
    sub.levels = 2
    solid = upper.modifiers.new("solid", "SOLIDIFY")
    solid.thickness = 0.003
    apply_all(upper)
    objs = [upper]
    sole = sweep("sole", [A(0, sole_top - 0.004, zs(t)) for t in ts], lambda t: (width(t) * 0.98, 0.0045), "shoe_sole",
                 samples=2, sides=20, power=4.0)
    objs.append(sole)
    objs.append(box("heel", A(0, sole_top - 0.01, 0.055), (0.03, 0.008, 0.022), "bike_rubber", 0.003))
    objs.append(box("toe", A(0, sole_top - 0.01, -0.19), (0.026, 0.006, 0.014), "bike_rubber", 0.003))
    # Dial on the instep, and the strap across the forefoot.
    dial_at = A(0.012, sole_top + height(0.36) + 0.002, zs(0.36))
    dial = disc("dial", 0, 0.0, 0.016, 0.009, "shoe_dial", segments=24, teeth=18, depth=0.0012)
    dial.rotation_euler = (0, math.pi / 2, 0)
    dial.location = dial_at
    apply_transform(dial)
    objs.append(dial)
    strap_t = 0.6
    strap = sweep("strap", [A(-width(strap_t) - 0.002, sole_top + 0.01, zs(strap_t)),
                            A(0, sole_top + height(strap_t) + 0.004, zs(strap_t) + 0.004),
                            A(width(strap_t) + 0.002, sole_top + 0.01, zs(strap_t))],
                  lambda t: (0.019, 0.0018), "shoe_accent", ref=Vector((0, 1, 0)), samples=8, sides=8)
    objs.append(strap)
    objs.append(box("tab", A(0, sole_top + height(0.0) - 0.008, 0.074), (0.024, 0.03, 0.006), "shoe_accent", 0.003))
    return objs


def export(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_yup=True, export_apply=True)
    print("WROTE", path, sum(len(o.data.polygons) for o in objs), "faces")


def main():
    os.makedirs(OUT, exist_ok=True)
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    # The Garage's other frames (the Ascent, the Gale and the gravel frame); `-- frames` writes only these.
    styles = (("gravel", "frame_gravel"),) if "gravel" in args else (("climb", "frame_climb"), ("aero", "frame_aero"), ("gravel", "frame_gravel"))
    for style, name in styles:
        clear()
        export(frame(style) + cockpit() + saddle_and_post() + bottle(0.068 if style == "aero" else 0.05) + drivetrain(), name)
    # The gravel frame's own wheels, which dressing/bike.rs picks for it whatever the rims.
    if "frames" not in args:
        for rear in (False, True):
            clear()
            export([wheel(rear, 25, gravel=True)], "wheel_%s_gravel" % ("rear" if rear else "front"))
    if "frames" in args or "gravel" in args:
        return
    clear()
    export(frame() + cockpit() + saddle_and_post() + bottle() + drivetrain(), "frame")
    clear()
    export([wheel(False)], "wheel_front")
    clear()
    export([wheel(True)], "wheel_rear")
    # The Garage's other rim depths (RiderLook.Rims); the ride engine's dressing/bike.rs picks them by name.
    for depth in (30, 80):
        for rear in (False, True):
            clear()
            export([wheel(rear, depth)], "wheel_%s_%d" % ("rear" if rear else "front", depth))
    clear()
    export([crank()], "crank")
    clear()
    export([pedal()], "pedal")
    clear()
    export(shoe(), "shoe")


main()
