# Builds Zephyr World's rider: a MakeHuman body (CC0, through the MPFB extension) posed on the app's bike in a racing
# position, its kit painted by region, baked as the rest pose and exported skinned to assets/generated/rider/rider.glb.
# Run: BLENDER_USER_RESOURCES=world/.cache/blender blender -b -P world/tools/make_rider.py  (MPFB installed there).
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

from bl_ext.blender_org.mpfb.services.humanservice import HumanService
from bl_ext.blender_org.mpfb.services.targetservice import TargetService

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "generated", "rider", "rider.glb")

# The app's bike and rider (RiderAvatar, metres; -z forward, +y up, x right).
APP_HIP = Vector((0, 1.0, 0.27))
APP_BB = Vector((0, 0.27, 0.09))
APP_PALM = Vector((0.205, 0.955, -0.548))
CRANK = 0.17


def app_to_rest(p):
    """The app's space to the human's own (facing -y, z up)."""
    return Vector((-p.x, p.z, p.y))


def clear():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)


def human():
    macro = TargetService.get_default_macro_info_dict()
    # A lean, muscled amateur racer.
    macro.update(gender=1.0, age=0.45, muscle=0.78, weight=0.3, height=0.55, proportions=0.7)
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


def pose(rig):
    # Hinge forward at the hips and round the back: 64 degrees in all from upright, then lift the head to the road.
    rotate(rig, "pelvis", Vector((1, 0, 0)), 31)
    for name, deg in [("spine_01", 10), ("spine_02", 11), ("spine_03", 12)]:
        rotate(rig, name, Vector((1, 0, 0)), deg)
    rotate(rig, "neck_01", Vector((1, 0, 0)), -26)
    rotate(rig, "head", Vector((1, 0, 0)), -30)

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
        collar = 1.485 + 0.3 * rest.y
        if rest.z > collar + 0.012:
            return "skin"
        if rest.z > collar:
            return "accent"
        return "jersey"
    if side_free in ("pelvis", "spine_01", "spine_02"):
        if rest.z < 0.995:
            return "bibs"
        if rest.y > 0.04 and 1.15 < rest.z < 1.18:
            return "accent"
        return "jersey"
    if side_free == "upperarm":
        return "jersey" if t < 0.5 else ("gripper" if t < 0.57 else "skin")
    if side_free == "lowerarm":
        return "skin"
    if side_free == "hand":
        return "glove"
    if side_free in ("index_01", "middle_01", "ring_01", "pinky_01", "thumb_01"):
        return "glove"
    if side_free == "thigh":
        return "bibs" if t < 0.7 else ("gripper" if t < 0.76 else "skin")
    if side_free == "calf":
        return "skin" if t < 0.62 else ("accent" if t < 0.65 else "sock")
    if side_free == "ball" or (side_free == "foot" and t > 0.25):
        return "toes"
    if side_free == "foot":
        return "sock"
    return "skin"


def paint(body, rig):
    """One material per kit region, each face by the region most of its corners are in."""
    groups = {g.index: g.name for g in body.vertex_groups}
    bones = {b.name: b for b in rig.data.bones}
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
        r = kit_region(best, t, v.co)
        if "scalp" in [groups[g.group] for g in v.groups] and r == "skin":
            r = "hair"
        region.append(-1 if r == "toes" else KIT.index(r))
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
    arm_mod = next(m for m in body.modifiers if m.type == "ARMATURE")
    bpy.ops.object.modifier_copy(modifier=arm_mod.name)
    copy = body.modifiers[-1]
    bpy.ops.object.modifier_move_to_index(modifier=copy.name, index=0)
    bpy.ops.object.modifier_apply(modifier=copy.name)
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
    c = b.head_local + side * mid.x + up * mid.y + fwd * mid.z
    print("HEAD centre (%.3f, %.3f, %.3f) size %.3f %.3f %.3f up (%.3f, %.3f, %.3f)" % (
        c.x, c.z, -c.y, *(hi - lo), up.x, up.z, -up.y))


def main():
    clear()
    body, rig = human()
    paint(body, rig)
    brows(body)
    offset = pose(rig)
    bake(body, rig)
    place(body, rig, offset)
    for poly in body.data.polygons:
        poly.use_smooth = True
    report(rig)
    measure_head(body, rig)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    rig.select_set(True)
    bpy.ops.export_scene.gltf(filepath=OUT, use_selection=True, export_skins=True, export_animations=False,
                              export_morph=False, export_yup=True)
    print("WROTE", OUT, len(body.data.vertices), "vertices")
    if "--blend" in sys.argv:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "..", ".cache", "rider.blend"))


main()
