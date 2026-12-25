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
# Bodies for a varied bunch: MakeHuman's macro sliders.
VARIANTS = [
    dict(gender=1.0, age=0.45, muscle=0.78, weight=0.3, height=0.55, proportions=0.7),
    dict(gender=1.0, age=0.6, muscle=0.62, weight=0.45, height=0.61, proportions=0.6),
    dict(gender=0.0, age=0.42, muscle=0.7, weight=0.35, height=0.76, proportions=0.75),
    dict(gender=1.0, age=0.5, muscle=0.85, weight=0.42, height=0.48, proportions=0.65),
]

# The app's bike and rider (RiderAvatar, metres; -z forward, +y up, x right).
APP_HIP = Vector((0, 1.0, 0.27))
APP_BB = Vector((0, 0.27, 0.09))
APP_PALM = Vector((0.205, 0.895, -0.458))
CRANK = 0.17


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


def curl_down(rig, name, axis, degrees):
    """Bends a finger joint about `axis` whichever way takes its tip down."""
    pb = rig.pose.bones[name]
    tip = pb.tail.copy()
    pivot = pb.head.copy()
    down = Matrix.Rotation(math.radians(degrees), 4, axis)
    sign = 1 if (down @ (tip - pivot)).z < (tip - pivot).z else -1
    rotate(rig, name, axis, sign * degrees)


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
    """Hinges the rest pose forward by `total` degrees, a third at the pelvis and the rest rounding the back (a
    pelvis tipped further pushes the glutes up into a hump), the head lifted
    to look up the road with the eyes 10 degrees down."""
    for pb in rig.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    update()
    rotate(rig, "pelvis", Vector((1, 0, 0)), total * 0.3)
    for name, share in [("spine_01", 0.24), ("spine_02", 0.24), ("spine_03", 0.22)]:
        rotate(rig, name, Vector((1, 0, 0)), total * share)
    lift = total - 10
    # The neck stays near the line of the back; the head tips up at the top of the neck to see the road.
    rotate(rig, "neck_01", Vector((1, 0, 0)), -lift * 0.3)
    rotate(rig, "head", Vector((1, 0, 0)), -lift * 0.7)


def reach(rig):
    """How far the left shoulder is from its wrist on the hood, against the arm's length."""
    hips = (rig.pose.bones["thigh_l"].head + rig.pose.bones["thigh_r"].head) / 2
    palm = app_to_rest(Vector((-APP_PALM.x, APP_PALM.y, APP_PALM.z))) + hips - app_to_rest(APP_HIP)
    wrist = palm + Vector((0.008, 0.07, 0.02))
    arm = length(rig, "upperarm_l") + length(rig, "lowerarm_l")
    return (wrist - rig.pose.bones["upperarm_l"].head).length / arm


def pose(rig):
    # The torso leans until the arms reach the hoods with bent elbows (88% of their length), so each body finds its
    # own position on the same bike, as a fitted rider would; short riders stop at 66 degrees and straighten their arms.
    best = min(range(20, 67), key=lambda deg: (lean(rig, deg), abs(reach(rig) - 0.88))[1])
    lean(rig, best)
    print("LEAN", best, round(reach(rig), 3))

    hips = (rig.pose.bones["thigh_l"].head + rig.pose.bones["thigh_r"].head) / 2
    offset = hips - app_to_rest(APP_HIP)

    def at(p):
        return app_to_rest(p) + offset

    # Legs: the pedals level, the left forward, knees forward.
    for side, angle in [("l", math.pi / 2), ("r", -math.pi / 2)]:
        x = 0.1 if side == "r" else -0.1
        pedal = APP_BB + Vector((x * 1.05, -math.cos(angle) * CRANK, math.sin(angle) * CRANK))
        ankle = at(pedal + Vector((0, 0.07, 0.04)))
        hip = rig.pose.bones["thigh_" + side].head.copy()
        knee = two_bone(hip, ankle, length(rig, "thigh_" + side), length(rig, "calf_" + side), Vector((0, -1, 0.2)))
        aim(rig, "thigh_" + side, knee)
        aim(rig, "calf_" + side, ankle)
        aim(rig, "foot_" + side, ankle + Vector((0, -0.13, -0.035)))

    # Arms to the hoods, elbows soft and a little out.
    for side in ["l", "r"]:
        sign = -1 if side == "r" else 1
        palm = at(Vector((-sign * APP_PALM.x, APP_PALM.y, APP_PALM.z)))
        wrist = palm + Vector((sign * 0.008, 0.07, 0.02))
        shoulder = rig.pose.bones["upperarm_" + side].head.copy()
        elbow = two_bone(shoulder, wrist, length(rig, "upperarm_" + side), length(rig, "lowerarm_" + side),
                         Vector((sign * 0.6, 0.3, -1)))
        aim(rig, "upperarm_" + side, elbow)
        aim(rig, "lowerarm_" + side, wrist)
        aim(rig, "hand_" + side, palm + Vector((-sign * 0.01, -0.06, -0.015)))
        # Fingers wrapped down round the hood, thumb along its inside.
        across = (rig.pose.bones["index_01_" + side].head - rig.pose.bones["pinky_01_" + side].head).normalized()
        for finger, curl in [("index", 50), ("middle", 56), ("ring", 60), ("pinky", 64)]:
            for k in ["01", "02", "03"]:
                curl_down(rig, "%s_%s_%s" % (finger, k, side), across, curl * (0.55 if k == "01" else 1.0))
        for k, deg in [("01", 10), ("02", 20), ("03", 20)]:
            curl_down(rig, "thumb_%s_%s" % (k, side), across, deg)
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
        # The jersey runs a little long: its shader draws the hem as a clean line at 0.995.
        if rest.z < 0.965:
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
    if side_free == "thigh" and rest.z > 0.965:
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
    for v in body.data.vertices:
        best, weight = "head", 0.0
        for g in v.groups:
            name = groups[g.group]
            if name in bones and g.weight > weight:
                best, weight = name, g.weight
        bone = bones[best]
        axis = bone.tail_local - bone.head_local
        t = (v.co - bone.head_local).dot(axis) / axis.length_squared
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


def headgear(body):
    """A road helmet and wraparound glasses fitted to this head, from its eyes and skull."""
    groups = {g.name: g.index for g in body.vertex_groups}

    def centre(name):
        pts = [v.co for v in body.data.vertices if any(g.group == groups[name] for g in v.groups)]
        return sum(pts, Vector()) / len(pts)

    eye = (centre("joint-l-eye") + centre("joint-r-eye")) / 2
    head, ears, skin = groups["head"], groups["ears"], groups["body"]

    def on_head(v):
        w = {g.group: g.weight for g in body.data.vertices[v.index].groups}
        return w.get(head, 0) > 0.5 and ears not in w and skin in w

    def helmet_part(v):
        back = min(max((v.co.y - eye.y - 0.02) / 0.15, 0.0), 1.0)
        return on_head(v) and v.co.z > eye.z + 0.036 - 0.08 * back

    def vents(c):
        x, y, z = abs(c.x), c.y - eye.y, c.z - eye.z
        # Three long ports a side, front to back, as on a modern road helmet.
        slot = 0.008 < x < 0.022 or 0.034 < x < 0.048 or (0.06 < x < 0.072 and z > 0.05)
        return z > 0.04 and slot and (0.0 < y < 0.07 or 0.09 < y < 0.15)

    def helmet_offset(co, normal):
        # Deeper over the crown and drawn back into a short tail over the occiput.
        back = min(max((co.y - eye.y - 0.05) / 0.12, 0.0), 1.0)
        return normal * (0.032 + 0.01 * back) + Vector((0, 0.022 * back * back, 0))

    shell(body, helmet_part, helmet_offset, 6, 0.012, "helmet", rim="vent", cut=vents)

    def glasses_part(v):
        y, z = v.co.y - eye.y, v.co.z - eye.z
        x = abs(v.co.x - eye.x)
        # Lenses taper toward the temples and part over the nose.
        lens = y < 0.045 and -0.026 + 0.25 * max(y, 0) < z < 0.022 - 0.12 * max(y, 0)
        lens = lens and not (x < 0.011 and z < 0.004)
        arm = 0.045 <= y < 0.1 and 0.006 < z < 0.016
        return on_head(v) and (lens or arm)

    shell(body, glasses_part, 0.013, 4, 0.003, "lens")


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
    clear()
    body, rig = human(variant)
    # Everything below reads the mesh, so the body's shape (its macro targets) is made real first.
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
    paint(body, rig)
    brows(body)
    headgear(body)
    offset = pose(rig)
    bake(body, rig)
    place(body, rig, offset)
    for poly in body.data.polygons:
        poly.use_smooth = True
    report(rig)
    info = measure_head(body, rig)
    info["female"] = variant["gender"] < 0.5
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
    bodies = [build(i, v) for i, v in enumerate(VARIANTS)]
    with open(os.path.join(OUT, "bodies.json"), "w") as f:
        json.dump(bodies, f, indent=1)


main()
