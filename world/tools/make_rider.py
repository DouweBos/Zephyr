# Builds Zephyr World's riders: MakeHuman bodies (CC0, through the MPFB extension) posed on the app's bike in a racing
# position, their kit painted by region, baked as the rest pose and exported skinned to assets/generated/rider/, with
# each one's head (bodies.json) for fitting the app's helmet.
# Run: BLENDER_USER_RESOURCES=world/.cache/blender blender -b -P world/tools/make_rider.py  (MPFB installed there).
import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

from bl_ext.blender_org.mpfb.services.humanservice import HumanService
from bl_ext.blender_org.mpfb.services.targetservice import TargetService

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "generated", "rider")
# Bodies for a varied bunch, athletic adults as the peloton is: a lean climber, a tall rouleur, a woman and a compact
# sprinter (MakeHuman's macro sliders).
VARIANTS = [
    dict(gender=1.0, age=0.55, muscle=1.0, weight=0.42, height=0.55, proportions=0.8),
    dict(gender=1.0, age=0.6, muscle=0.95, weight=0.52, height=0.61, proportions=0.75),
    dict(gender=0.0, age=0.5, muscle=0.95, weight=0.48, height=0.62, proportions=0.8),
    dict(gender=1.0, age=0.5, muscle=1.0, weight=0.6, height=0.48, proportions=0.75),
]

# Each body's frame size (the app's RiderAvatar.Build.frameScale, in step): its inseam over the climber's.
SIZES = [1.0, 1.05, 0.96, 0.965]
# Frames scale about the axles' height over the wheelbase's middle, so the wheels stay the same.
PIVOT = Vector((0, 0.34, 0))

# The app's bike and rider on the 56 cm frame (RiderAvatar, metres; -z forward, +y up, x right).
APP_HIP = Vector((0, 1.0, 0.27))
APP_BB = Vector((0, 0.27, 0.09))
# The top of the right hood, where the palm rests (make_bike.py's hood, 21 cm out from the stem).
HOOD_TOP = Vector((0.21, 0.905, -0.462))
CRANK = 0.17
# How the lean is shared: the pelvis tips forward on the saddle and carries half, the spine rounds evenly above it.
PELVIS = 0.5
# The head: eyes 30 degrees below level, looking up the road from under the helmet, most of the lift at the skull so
# the neck stays short; the shoulders shrug up toward the ears, as riders' do on the hoods.
DOWN = 30
NECK = 0.3
SHRUG = 20
SPINE = [0.1, 0.18, 0.22]


def sized(p):
    """A point on the 56 cm bike where it is on the body's own size."""
    return PIVOT + (p - PIVOT) * SIZE[0]


SIZE = [1.0]


def app_to_rest(p):
    """The app's space to the human's own (facing -y, z up)."""
    return Vector((-p.x, p.z, p.y))


def clear():
    """Empties the file, materials too, so each body's kit materials keep their plain names."""
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.armatures, bpy.data.images):
        for block in list(coll):
            coll.remove(block)


def human(variant):
    macro = TargetService.get_default_macro_info_dict()
    macro.update(variant)
    body = HumanService.create_human(macro_detail_dict=macro)
    rig = HumanService.add_builtin_rig(body, "game_engine")
    return body, rig


def update():
    bpy.context.view_layer.update()


def rotate(rig, name, axis, degrees, pivot=None):
    pb = rig.pose.bones[name]
    pivot = pb.head.copy() if pivot is None else pivot
    turn = Matrix.Translation(pivot) @ Matrix.Rotation(math.radians(degrees), 4, axis) @ Matrix.Translation(-pivot)
    pb.matrix = turn @ pb.matrix
    update()


def aim(rig, name, target):
    """Turns a bone about its head so its tail points at `target` (armature space), by the shortest arc."""
    pb = rig.pose.bones[name]
    now = (pb.tail - pb.head).normalized()
    want = (target - pb.head).normalized()
    q = now.rotation_difference(want)
    turn = Matrix.Translation(pb.head) @ q.to_matrix().to_4x4() @ Matrix.Translation(-pb.head)
    pb.matrix = turn @ pb.matrix
    update()


def flexion(rig, name, axis, palm):
    """Which way about `axis` bends finger bone `name` toward the palm (1 or -1); the same for every joint of a hand."""
    pb = rig.pose.bones[name]
    tip = pb.tail - pb.head
    bent = Matrix.Rotation(math.radians(10), 4, axis) @ tip
    return 1 if (bent - tip).dot(palm) > 0 else -1


def two_bone(start, end, a, b, bend):
    """The middle joint of a two-bone limb from `start` to `end`, bending toward `bend`."""
    d = min((end - start).length, a + b - 0.002)
    along = (end - start).normalized()
    side = (bend - along * bend.dot(along)).normalized()
    x = (a * a - b * b + d * d) / (2 * d)
    return start + along * x + side * math.sqrt(max(0.0, a * a - x * x))


def length(rig, name):
    pb = rig.pose.bones[name]
    return (pb.tail - pb.head).length


def lean(rig, total):
    """Hinges the rest pose forward by `total` degrees, shared by the pelvis and the back, the head lifted
    to look up the road."""
    for pb in rig.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    update()
    rotate(rig, "pelvis", Vector((1, 0, 0)), total * PELVIS)
    for name, share in zip(["spine_01", "spine_02", "spine_03"], SPINE):
        rotate(rig, name, Vector((1, 0, 0)), total * share)
    lift = total - DOWN
    rotate(rig, "neck_01", Vector((1, 0, 0)), -lift * NECK)
    rotate(rig, "head", Vector((1, 0, 0)), -lift * (1 - NECK))
    for side, sign in (("l", 1), ("r", -1)):
        rotate(rig, "clavicle_" + side, Vector((0, 1, 0)), sign * SHRUG)


def grip(sign):
    """The hand on a hood in the app's space, for the right (sign 1) or left (-1): where the wrist goes, which way the
    hand points (forward along the hood, a little down and out) and the line from little finger to index (inboard,
    tilted up 35 degrees, so the palm faces down and in onto the hood)."""
    top = sized(Vector((sign * HOOD_TOP.x, HOOD_TOP.y, HOOD_TOP.z)))
    along = Vector((sign * 0.12, -0.22, -1)).normalized()
    across = Vector((-sign * math.cos(math.radians(35)), math.sin(math.radians(35)), 0))
    across = (across - along * across.dot(along)).normalized()
    palm_down = along.cross(across).normalized() * sign
    if palm_down.y > 0:
        palm_down = -palm_down
    # The palm's middle sits 5 cm along the hand from the wrist and 2 cm below the bones.
    wrist = top - palm_down * 0.02 - along * 0.05
    return wrist, along, across


def reach(rig):
    """How far the left shoulder is from its wrist on the hood, against the arm's length."""
    hips = (rig.pose.bones["thigh_l"].head + rig.pose.bones["thigh_r"].head) / 2
    wrist = app_to_rest(grip(-1)[0]) + hips - app_to_rest(sized(APP_HIP))
    arm = length(rig, "upperarm_l") + length(rig, "lowerarm_l")
    return (wrist - rig.pose.bones["upperarm_l"].head).length / arm


def orient(rig, name, along, across, first, second):
    """Turns a bone about its head to point `along`, then rolls it so the line from bone `first`'s head to `second`'s
    runs `across` (all armature space)."""
    aim(rig, name, rig.pose.bones[name].head + along)
    pb = rig.pose.bones[name]
    now = rig.pose.bones[second].head - rig.pose.bones[first].head
    now = (now - along * now.dot(along)).normalized()
    want = (across - along * across.dot(along)).normalized()
    angle = math.atan2(now.cross(want).dot(along), now.dot(want))
    turn = Matrix.Translation(pb.head) @ Matrix.Rotation(angle, 4, along) @ Matrix.Translation(-pb.head)
    pb.matrix = turn @ pb.matrix
    update()


def pose(rig):
    # The torso leans until the arms reach the hoods with elbows bent near a right angle (78% of their length), as race
    # photos show riders on the hoods, so each body finds its own position on the same bike.
    best = min(range(20, 86), key=lambda deg: (lean(rig, deg), abs(reach(rig) - 0.78))[1])
    lean(rig, best)
    print("LEAN", best, round(reach(rig), 3))

    hips = (rig.pose.bones["thigh_l"].head + rig.pose.bones["thigh_r"].head) / 2
    offset = hips - app_to_rest(sized(APP_HIP))

    def at(p):
        return app_to_rest(p) + offset

    # Legs: the pedals level, the left forward, knees forward.
    for side, angle in [("l", math.pi / 2), ("r", -math.pi / 2)]:
        x = 0.1 if side == "r" else -0.1
        pedal = APP_BB + Vector((x * 1.05, -math.cos(angle) * CRANK, math.sin(angle) * CRANK))
        ankle = at(sized(pedal + Vector((0, 0.07, 0.04))))
        hip = rig.pose.bones["thigh_" + side].head.copy()
        knee = two_bone(hip, ankle, length(rig, "thigh_" + side), length(rig, "calf_" + side), Vector((0, -1, 0.2)))
        aim(rig, "thigh_" + side, knee)
        aim(rig, "calf_" + side, ankle)
        aim(rig, "foot_" + side, ankle + Vector((0, -0.13, -0.035)))

    # Arms to the hoods, elbows soft and a little out; the forearm turns with the hand so the wrist doesn't twist.
    for side in ["l", "r"]:
        sign = -1 if side == "l" else 1
        wrist_app, along_app, across_app = grip(sign)
        wrist = at(wrist_app)
        along, across = app_to_rest(along_app), app_to_rest(across_app)
        shoulder = rig.pose.bones["upperarm_" + side].head.copy()
        elbow = two_bone(shoulder, wrist, length(rig, "upperarm_" + side), length(rig, "lowerarm_" + side),
                         Vector((-sign * 0.6, 0.3, -1)))
        aim(rig, "upperarm_" + side, elbow)
        aim(rig, "lowerarm_" + side, wrist)
        forearm = (wrist - elbow).normalized()
        orient(rig, "lowerarm_" + side, forearm, across, "pinky_01_" + side, "index_01_" + side)
        orient(rig, "hand_" + side, along, across, "pinky_01_" + side, "index_01_" + side)
        # Fingers wrapped down round the hood's front and the lever, the little ones furthest; the thumb round its inside.
        palm = app_to_rest(grip(sign)[1].cross(grip(sign)[2]))
        palm = palm if palm.z < 0 else -palm
        way = flexion(rig, "middle_01_" + side, across, palm)
        for finger, curls in [("index", (45, 65, 35)), ("middle", (52, 70, 38)), ("ring", (60, 74, 40)), ("pinky", (66, 76, 40))]:
            for k, curl in zip(["01", "02", "03"], curls):
                rotate(rig, "%s_%s_%s" % (finger, k, side), across, way * curl)
        for k, deg in [("01", 15), ("02", 25), ("03", 25)]:
            rotate(rig, "thumb_%s_%s" % (k, side), across, way * deg)
    return offset


KIT = ["jersey", "accent", "gripper", "bibs", "skin", "hair", "glove", "sock"]


def kit_region(dominant, t, rest):
    """What covers a vertex, from the bone it follows most, how far along that bone, and where it stands at rest."""
    side_free = dominant[:-2] if dominant.endswith(("_l", "_r")) else dominant
    # A clean collar: a plane round the base of the neck, lower at the front.
    if side_free in ("head", "neck_01", "spine_03", "clavicle"):
        collar = 1.462 + 0.3 * rest.y
        if rest.z > collar + 0.012:
            return "skin"
        if rest.z > collar:
            return "accent"
        return "jersey"
    if side_free in ("pelvis", "spine_01", "spine_02"):
        # The jersey runs long, a triangle clear of its hem: its shader draws the hem as a clean line at 0.995.
        if rest.z < 0.93:
            return "bibs"
        return "jersey"
    if side_free == "upperarm":
        # The sleeve's cuff is printed by the kit shader.
        return "jersey" if t < 0.57 else "skin"
    if side_free == "lowerarm":
        return "skin"
    if side_free == "hand":
        return "glove"
    if side_free in ("index_01", "middle_01", "ring_01", "pinky_01", "thumb_01"):
        return "glove"
    if side_free == "thigh" and rest.z > 0.93:
        return "jersey"
    if side_free == "thigh":
        return "bibs" if t < 0.7 else ("gripper" if t < 0.76 else "skin")
    if side_free == "calf":
        # Tall socks to mid-calf, as the peloton wears them.
        return "skin" if t < 0.42 else ("accent" if t < 0.45 else "sock")
    if side_free == "ball" or (side_free == "foot" and t > 0.25):
        return "toes"
    if side_free == "foot":
        return "sock"
    return "skin"


def paint(body, rig):
    """One material per kit region, each face by the region most of its corners are in."""
    groups = {g.index: g.name for g in body.vertex_groups}
    bones = {b.name: b for b in rig.data.bones}
    # Kit lines are drawn on MakeHuman's default body; each variant's heights map onto it by pelvis and neck.
    pelvis, neck = bones["pelvis"].head_local.z, bones["neck_01"].head_local.z

    def standard(co):
        return Vector((co.x, co.y, 0.874 + (co.z - pelvis) * (1.414 - 0.874) / (neck - pelvis)))
    mats = []
    for name in KIT:
        m = bpy.data.materials.new("kit_" + name)
        m.diffuse_color = (0.8, 0.8, 0.8, 1)
        mats.append(m)
        body.data.materials.append(m)
    region = []
    along = []
    for v in body.data.vertices:
        best, weight = "head", 0.0
        for g in v.groups:
            name = groups[g.group]
            if name in bones and g.weight > weight:
                best, weight = name, g.weight
        bone = bones[best]
        axis = bone.tail_local - bone.head_local
        t = (v.co - bone.head_local).dot(axis) / axis.length_squared
        along.append((best, t))
        r = kit_region(best, t, standard(v.co))
        if "scalp" in [groups[g.group] for g in v.groups] and r == "skin":
            r = "hair"
        region.append(-1 if r == "toes" else KIT.index(r))
    # The standing position of each corner, for Zephyr World's kit designs: x and height and front-back, in 0..1.
    colors = body.data.color_attributes.new("rest", "FLOAT_COLOR", "POINT")
    for i, v in enumerate(body.data.vertices):
        co = standard(v.co)
        colors.data[i].color = (co.x / 1.2 + 0.5, co.z / 2.0, co.y / 0.8 + 0.5, 1.0)
    body.data.color_attributes.active_color = colors
    toes = []
    for f in body.data.polygons:
        votes = [region[i] for i in f.vertices]
        if -1 in votes:
            toes.append(f.index)
            continue
        f.material_index = max(set(votes), key=votes.count)
    # Kit edges across a limb follow the faces in steps: each corner on one is slid along its bone onto the cut,
    # so sleeve ends, grippers and sock tops are clean rings.
    cuts = {"upperarm": {("jersey", "skin"): 0.57}, "thigh": {("bibs", "gripper"): 0.7, ("gripper", "skin"): 0.76},
            "calf": {("skin", "accent"): 0.42, ("accent", "sock"): 0.45}}
    around = [set() for _ in body.data.vertices]
    for f in body.data.polygons:
        if f.index in toes:
            continue
        for i in f.vertices:
            around[i].add(KIT[f.material_index])
    for i, v in enumerate(body.data.vertices):
        name, t = along[i]
        limb = name[:-2] if name.endswith(("_l", "_r")) else name
        if limb not in cuts or len(around[i]) != 2:
            continue
        pair = tuple(sorted(around[i], key=lambda r: min(c for k, c in cuts[limb].items() for m in k if m == r)
                     if any(r in k for k in cuts[limb]) else 9))
        for key, cut in cuts[limb].items():
            if set(key) == around[i]:
                bone = bones[name]
                axis = bone.tail_local - bone.head_local
                v.co -= axis * (t - cut)
        del pair
    # The app's shoes go over the feet: what they'd poke through goes.
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[i] for i in toes], context="FACES")
    bm.to_mesh(body.data)
    bm.free()


def brows(body):
    """MakeHuman's eyebrows (CC0), fitted and rigged to the body, joined into it as their own material."""
    path = os.path.join(HERE, "..", ".cache", "mh", "eyebrows", "eyebrow001", "eyebrow001.mhclo")
    obj = HumanService.add_mhclo_asset(path, body, asset_type="Eyebrows", subdiv_levels=0)
    # The body's helper mask keeps only its "body" group.
    obj.vertex_groups.new(name="body").add(range(len(obj.data.vertices)), 1.0, "REPLACE")
    for m in list(obj.modifiers):
        if m.type != "ARMATURE":
            obj.modifiers.remove(m)
    mat = bpy.data.materials.new("kit_brows")
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()


def shell(body, keep, offset, smooth, thickness, name, rim=None, cut=None):
    """A shell grown off the body's surface: the faces `keep` accepts, pushed out along their normals, smoothed,
    holed where `cut` says, given thickness, rigged wholly to the head and joined into the body."""
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.faces.ensure_lookup_table()
    drop = [f for f in bm.faces if not all(keep(v) for v in f.verts)]
    bmesh.ops.delete(bm, geom=drop, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * offset if not callable(offset) else offset(v.co, v.normal)
    for _ in range(smooth):
        bmesh.ops.smooth_vert(bm, verts=bm.verts, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    if cut is not None:
        # Finer faces first, so the holes have clean edges.
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=2, use_grid_fill=True, smooth=1.0)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if cut(f.calc_center_median())], context="FACES")
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.material_index = 0
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(bpy.data.materials.new("kit_" + name))
    if rim:
        mesh.materials.append(bpy.data.materials.new("kit_" + rim))
    solid = obj.modifiers.new("solid", "SOLIDIFY")
    solid.thickness = thickness
    solid.offset = 1.0
    solid.use_rim = True
    solid.material_offset_rim = 1 if rim else 0
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier="solid")
    every = range(len(obj.data.vertices))
    for group in ("head", "body"):
        obj.vertex_groups.new(name=group).add(every, 1.0, "REPLACE")
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()


def rigid(body, obj, materials):
    """Joins a piece into the body, rigged wholly to the head, with its own materials."""
    for name in materials:
        obj.data.materials.append(bpy.data.materials.get(name) or bpy.data.materials.new(name))
    every = range(len(obj.data.vertices))
    for group in ("head", "body"):
        obj.vertex_groups.new(name=group).add(every, 1.0, "REPLACE")
    for poly in obj.data.polygons:
        poly.use_smooth = True
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()


def mesh_object(name, verts, faces):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def apply_modifiers(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    for m in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def strap(name, points, width, thickness):
    """A flat strap along a smooth path, its broad side facing out from the head (x)."""
    path = []
    for a, b in zip(points, points[1:]):
        for k in range(6):
            path.append(a.lerp(b, k / 6))
    path.append(points[-1])
    verts, faces = [], []
    for i, p in enumerate(path):
        tangent = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        out = Vector((math.copysign(1, p.x) if abs(p.x) > 1e-4 else 0, 0, -1 if abs(p.x) < 0.02 else 0)).normalized()
        across = tangent.cross(out).normalized()
        for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            verts.append(p + across * sx * width / 2 + out * sy * thickness / 2)
    for i in range(len(path) - 1):
        for k in range(4):
            a, b = i * 4 + k, i * 4 + (k + 1) % 4
            faces.append((a, b, b + 4, a + 4))
    return mesh_object(name, verts, faces)


def headgear(body):
    """A road helmet with straps and wraparound glasses fitted to this head: shells built clean around the skull
    and eyes rather than grown from the head's own faces, so their edges and vents are crisp."""
    groups = {g.name: g.index for g in body.vertex_groups}

    def members(name):
        return [v.co.copy() for v in body.data.vertices if any(g.group == groups[name] for g in v.groups)]

    eye = sum(members("joint-l-eye") + members("joint-r-eye"), Vector()) / len(members("joint-l-eye") + members("joint-r-eye"))
    head_group, ear_group = groups["head"], groups["ears"]
    skull = [v.co.copy() for v in body.data.vertices
             if any(g.group == head_group and g.weight > 0.5 for g in v.groups)
             and not any(g.group == ear_group for g in v.groups) and v.co.z > eye.z]
    xs, ys, zs = [p.x for p in skull], [p.y for p in skull], [p.z for p in skull]
    cx, cy, cz = eye.x, (min(ys) + max(ys)) / 2, eye.z + 0.005
    rx, ry, rz = (max(xs) - min(xs)) / 2, (max(ys) - min(ys)) / 2, max(zs) - cz
    ears = members("ears")
    ear = {s: sum([p for p in ears if math.copysign(1, p.x - cx) == s], Vector()) /
           max(1, len([p for p in ears if math.copysign(1, p.x - cx) == s])) for s in (-1, 1)}
    front = [v.co.copy() for v in body.data.vertices
             if any(g.group == head_group and g.weight > 0.5 for g in v.groups) and abs(v.co.x - cx) < 0.012 and v.co.y < eye.y]
    chin = min(front, key=lambda p: p.z)

    # Helmet: an ellipsoid shell a foam's depth off the skull, drawn back into a short tail, its rim just above the
    # brows at the front and low over the occiput.
    def rim_height(y):
        v = (y - cy) / ry
        k = min(max((v + 0.4) / 1.3, 0.0), 1.0)
        return eye.z + 0.036 - 0.09 * k * k * (3 - 2 * k)

    def shell_point(theta, phi, grow):
        back = max(math.sin(phi), 0.0)
        return Vector((cx + (rx + grow) * math.sin(theta) * math.cos(phi),
                       cy + 0.006 + (ry + grow + 0.03 * back ** 2) * math.sin(theta) * math.sin(phi),
                       cz + (rz + grow) * math.cos(theta)))

    n_phi, n_theta = 128, 36
    verts, faces = [], []
    for i in range(n_phi):
        phi = 2 * math.pi * i / n_phi
        theta_cut = math.pi / 2
        for _ in range(8):
            p = shell_point(theta_cut, phi, 0.03)
            theta_cut = math.acos(min(max((rim_height(p.y) - cz) / (rz + 0.03), -1.0), 1.0))
        for j in range(n_theta + 1):
            verts.append(shell_point(theta_cut * max(j, 0.02) / n_theta, phi, 0.03))
    def vent(i, j):
        # Grid-aligned ports: four long ones running front to back over the crown, two more at each side.
        phi = 2 * math.pi * (i + 0.5) / n_phi
        t = (j + 0.5) / n_theta
        lateral = math.cos(phi) * t
        lon = math.sin(phi)
        rows = (0.12 < abs(lateral) < 0.2 or 0.3 < abs(lateral) < 0.38 or 0.48 < abs(lateral) < 0.55)
        return rows and 0.25 < t < 0.85 and (-0.8 < lon < -0.15 or 0.1 < lon < 0.75)
    for i in range(n_phi):
        for j in range(n_theta):
            if vent(i, j):
                continue
            a, b = i * (n_theta + 1) + j, ((i + 1) % n_phi) * (n_theta + 1) + j
            faces.append((a, b, b + 1, a + 1))
    helmet = mesh_object("helmet", verts, faces)
    bpy.ops.object.select_all(action="DESELECT")
    helmet.select_set(True)
    bpy.context.view_layer.objects.active = helmet
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0004)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    solid = helmet.modifiers.new("solid", "SOLIDIFY")
    solid.thickness = 0.016
    solid.offset = -1.0
    solid.use_rim = True
    solid.material_offset_rim = 1
    sub = helmet.modifiers.new("sub", "SUBSURF")
    sub.levels = 1
    rigid_materials = ["kit_helmet", "kit_vent"]
    for name in rigid_materials:
        helmet.data.materials.append(bpy.data.materials.get(name) or bpy.data.materials.new(name))
    apply_modifiers(helmet)
    helmet.data.materials.clear()
    rigid(body, helmet, rigid_materials)

    # Straps: from the rim in front of and behind each ear to a junction under it, then along the jaw to a buckle.
    pieces = []
    for side in (-1, 1):
        e = ear[side]
        out = side * 0.012
        front_anchor = Vector((e.x + out * 0.6, e.y - 0.04, rim_height(e.y - 0.04) - 0.004))
        back_anchor = Vector((e.x + out * 0.4, e.y + 0.035, rim_height(e.y + 0.035) - 0.002))
        junction = Vector((e.x + out, e.y - 0.006, e.z - 0.04))
        jaw = Vector((cx + (e.x - cx) * 0.78 + out, chin.y + 0.045, chin.z + 0.012))
        buckle = Vector((cx + side * 0.012, chin.y + 0.022, chin.z - 0.008))
        pieces.append(strap("strap", [front_anchor, junction], 0.009, 0.0016))
        pieces.append(strap("strap", [back_anchor, junction], 0.009, 0.0016))
        pieces.append(strap("strap", [junction, jaw, buckle], 0.01, 0.0016))
    for piece in pieces:
        rigid(body, piece, ["kit_strap"])

    # Glasses: a wraparound lens on a cylinder round the eyes, notched over the nose, tapering to the temples, with
    # a frame bar along its top and arms back to the ears.
    radius, axis_y, reach = 0.088, eye.y + 0.066, math.radians(68)
    verts, faces = [], []
    cols = 48
    for i in range(cols + 1):
        phi = -reach + 2 * reach * i / cols
        edge = (abs(phi) / reach) ** 2
        bottom = eye.z - 0.026 + 0.018 * math.exp(-(phi / 0.16) ** 2) + 0.012 * edge
        top = eye.z + 0.021 - 0.007 * edge
        x, y = cx + radius * math.sin(phi), axis_y - radius * math.cos(phi)
        for k in range(7):
            z = bottom + (top - bottom) * k / 6
            bulge = 0.004 * math.sin(math.pi * k / 6)
            verts.append(Vector((x + math.sin(phi) * bulge, y - math.cos(phi) * bulge, z)))
    for i in range(cols):
        for k in range(6):
            a, b = i * 7 + k, (i + 1) * 7 + k
            faces.append((a, b, b + 1, a + 1))
    lens = mesh_object("lens", verts, faces)
    solid = lens.modifiers.new("solid", "SOLIDIFY")
    solid.thickness = 0.0025
    apply_modifiers(lens)
    rigid(body, lens, ["kit_lens"])
    bar, arms = [], []
    for i in range(cols + 1):
        phi = -reach + 2 * reach * i / cols
        edge = (abs(phi) / reach) ** 2
        bar.append(Vector((cx + (radius + 0.002) * math.sin(phi), axis_y - (radius + 0.002) * math.cos(phi), eye.z + 0.022 - 0.007 * edge)))
    frame = strap("frame", bar[::4] + [bar[-1]], 0.006, 0.004)
    rigid(body, frame, ["kit_frame"])
    for side in (-1, 1):
        end = bar[-1] if side > 0 else bar[0]
        e = ear[side]
        arm = strap("arm", [end, Vector((e.x + side * 0.006, e.y - 0.01, e.z + 0.03)), Vector((e.x + side * 0.004, e.y + 0.02, e.z + 0.01))],
                    0.006, 0.0025)
        rigid(body, arm, ["kit_frame"])


def smooth01(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def glutes_to_pelvis(body, rig):
    """Hands the glutes' thigh weight to the pelvis: weighted to the thigh, they swing up behind the hip into a wall
    of flesh when the thigh flexes on the bike, where a rider's tilted pelvis carries them and the back runs on from
    the saddle in one line."""
    pelvis = body.vertex_groups["pelvis"]
    for side in "lr":
        thigh = body.vertex_groups["thigh_" + side]
        hip = rig.data.bones["thigh_" + side].head_local
        for v in body.data.vertices:
            w = next((g.weight for g in v.groups if g.group == thigh.index), 0.0)
            if w <= 0.0:
                continue
            c = v.co
            # Behind the hip joint and above the gluteal fold; the fold itself stays with the thigh.
            f = smooth01(hip.y - 0.01, hip.y + 0.05, c.y) * smooth01(hip.z - 0.13, hip.z - 0.04, c.z)
            if f <= 0.0:
                continue
            thigh.add([v.index], w * (1 - f), "REPLACE")
            pelvis.add([v.index], w * f, "ADD")


def bake(body, rig):
    """Applies the pose to the mesh and makes it the rest pose, keeping the skin."""
    bpy.context.view_layer.objects.active = body
    if body.data.shape_keys:
        bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
    for m in list(body.modifiers):
        if m.type == "MASK":
            bpy.context.view_layer.objects.active = body
            bpy.ops.object.modifier_apply(modifier=m.name)
    bpy.context.view_layer.objects.active = body
    # Skinning alone pinches the waist and balloons the glutes at the hip's deep flex on the bike: a corrective
    # smooth, bound to the rest shape, evens out what the bones squash and stretch.
    cs = body.modifiers.new("corrective", "CORRECTIVE_SMOOTH")
    cs.rest_source = "BIND"
    cs.smooth_type = "LENGTH_WEIGHTED"
    cs.iterations = 14
    cs.factor = 0.6
    bpy.ops.object.modifier_move_to_index(modifier=cs.name, index=0)
    bpy.ops.object.correctivesmooth_bind(modifier=cs.name)
    arm_mod = next(m for m in body.modifiers if m.type == "ARMATURE")
    bpy.ops.object.modifier_copy(modifier=arm_mod.name)
    copy = body.modifiers[-1]
    bpy.ops.object.modifier_move_to_index(modifier=copy.name, index=0)
    bpy.ops.object.modifier_apply(modifier=copy.name)
    bpy.ops.object.modifier_apply(modifier=cs.name)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.select_all(action="SELECT")
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode="OBJECT")


def place(body, rig, offset):
    """Into the app's frame (facing +y in Blender, which glTF turns into -z), hips on the app's hip."""
    turn = Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Translation(-offset)
    rig.matrix_world = turn @ rig.matrix_world
    update()
    for o in (rig, body):
        o.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def report(rig):
    def app(p):
        return "(%.3f, %.3f, %.3f)" % (p.x, p.z, -p.y)
    for name in ["thigh_l", "calf_l", "foot_l", "upperarm_l", "lowerarm_l", "hand_l", "neck_01", "head"]:
        b = rig.data.bones[name]
        print("JOINT", name, app(b.head_local), "->", app(b.tail_local))


def measure_head(body, rig):
    """The skull's centre and size in the app's space, along the head bone (up) and square to it (toward the face)."""
    head = body.vertex_groups["head"].index
    b = rig.data.bones["head"]
    up = (b.tail_local - b.head_local).normalized()
    fwd = (Vector((0, 1, 0)) - up * up.y).normalized()
    side = fwd.cross(up)
    pts = [v.co for v in body.data.vertices if any(g.group == head and g.weight > 0.6 for g in v.groups)]
    rel = [Vector(((p - b.head_local).dot(side), (p - b.head_local).dot(up), (p - b.head_local).dot(fwd))) for p in pts]
    lo = Vector([min(r[i] for r in rel) for i in range(3)])
    hi = Vector([max(r[i] for r in rel) for i in range(3)])
    mid = (lo + hi) / 2
    # The skull's centre sits a little above the middle of head and jaw.
    c = b.head_local + side * mid.x + up * (mid.y - 0.008) + fwd * mid.z
    size = hi - lo
    print("HEAD centre (%.3f, %.3f, %.3f) size %.3f %.3f %.3f" % (c.x, c.z, -c.y, *size))
    return {"head": [round(c.x, 4), round(c.z, 4), round(-c.y, 4)], "up": [round(up.x, 4), round(up.z, 4), round(-up.y, 4)],
            "width": round(size.x, 4)}


def build(i, variant):
    SIZE[0] = SIZES[i]
    clear()
    body, rig = human(variant)
    # Everything below reads the mesh, so the body's shape (its macro targets) is made real first.
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
    paint(body, rig)
    brows(body)
    headgear(body)
    glutes_to_pelvis(body, rig)
    offset = pose(rig)
    bake(body, rig)
    place(body, rig, offset)
    for poly in body.data.polygons:
        poly.use_smooth = True
    report(rig)
    info = measure_head(body, rig)
    info["female"] = variant["gender"] < 0.5
    info["size"] = SIZES[i]
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    rig.select_set(True)
    path = os.path.join(OUT, "rider_%d.glb" % i)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_skins=True, export_animations=False,
                              export_morph=False, export_yup=True, export_vertex_color="ACTIVE",
                              export_all_vertex_colors=False)
    print("WROTE", path, len(body.data.vertices), "vertices")
    return info


def main():
    os.makedirs(OUT, exist_ok=True)
    only = os.environ.get("RIDER")
    if only is not None:
        build(int(only), VARIANTS[int(only)])
        return
    bodies = [build(i, v) for i, v in enumerate(VARIANTS)]
    with open(os.path.join(OUT, "bodies.json"), "w") as f:
        json.dump(bodies, f, indent=1)


main()
