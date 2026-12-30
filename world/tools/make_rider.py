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

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rider_check import back_line  # noqa: E402
from rider_face import BROWS, brows, cavity, masks, shape_face  # noqa: E402
from rider_hair import fit_hair, hair, hang, write_sway  # noqa: E402
from rider_headgear import head_fit, headgear  # noqa: E402
from rider_kit import cut, paint  # noqa: E402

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

# Proportions measured from a commercial reference rider (spec/composites/zephyr-world.md): MakeHuman's arms and shoulders
# run long and broad for a cyclist, so every body is cut to its arm length (shoulder to wrist about 0.245 of height), its
# neck shortened and its thighs trimmed so the knee opens to 150 degrees; then built up to the reference's silhouettes
# on the bike, side and front: fuller thighs, calves and glutes, a rounder back, upper arms and hips only a little cut.
BODY = {"measure-upperarm-length-decr": 0.5, "measure-lowerarm-length-decr": 1.0, "measure-hips-circ-decr": 0.3,
        "hip-scale-horiz-decr": 0.3, "x-lowerarm-muscle-decr": 0.3, "measure-upperleg-height-decr": 0.1,
        "measure-neck-height-decr": 0.5, "x-upperleg-muscle-incr": 0.4, "x-lowerleg-muscle-incr": 0.4,
        "buttocks-volume-incr": 0.5, "torso-muscle-dorsi-incr": 0.4, "measure-upperarm-circ-decr": 0.4}
# The men's shoulders narrowed to about 0.17 of height, forearms and hands shortened; the woman's barely (x- is both sides).
MEN = {"x-lowerarm-scale-horiz-decr": 0.6, "x-hand-scale-decr": 0.8, "measure-shoulder-dist-decr": 1.0,
       "torso-vshape-decr": 0.5, "torso-scale-horiz-decr": 0.5}
# The woman keeps a cyclist's flat seat and a compressed chest under her jersey, against MakeHuman's fuller female ones.
BUILDS = [dict(MEN, **{"measure-thigh-circ-decr": 0.1, "x-upperarm-muscle-decr": 0.3}), dict(MEN),
          {"x-hand-scale-decr": 0.4, "measure-shoulder-dist-decr": 0.2, "x-lowerarm-scale-horiz-incr": 0.2,
           "measure-napetowaist-dist-decr": 1.0, "torso-scale-vert-decr": 0.25, "measure-waisttohip-dist-decr": 0.5,
           "measure-waist-circ-incr": 0.3, "buttocks-volume-decr": 1.5, "hip-scale-depth-decr": 0.4, "breast-point-decr": 1.0,
           "breast-volume-vert-up": 0.6, "breast-trans-up": 0.4, "hip-scale-horiz-decr": 0.4,
           "measure-hips-circ-decr": 0.3},
          dict(MEN, **{"torso-vshape-decr": 0.3})]

# Each body's own hair (MakeHuman's): a crew cut, a longer swept crop, a low ponytail and a tousled crop.
HAIR = ["short02", "short04", "ponytail01", "short01"]
# Every style each body carries, for the Garage's choice (the app's RiderLook.HairStyle, in order): crew cut, swept crop,
# tousled crop, bob and ponytail. Zephyr World draws the chosen one and leaves the rest out.
HAIR_STYLES = ["short02", "short04", "short01", "bob01", "ponytail01"]
# Each body's frame size (the app's RiderAvatar.Build.frameScale, in step): its inseam over the climber's.
SIZES = [1.0, 1.05, 0.96, 0.965]
# Frames scale about the axles' height over the wheelbase's middle, so the wheels stay the same.
PIVOT = Vector((0, 0.34, 0))

# The app's bike and rider on the 56 cm frame (RiderAvatar, metres; -z forward, +y up, x right).
APP_HIP = Vector((0, 1.065, 0.27))
APP_BB = Vector((0, 0.27, 0.09))
# The top of the right hood, where the palm rests (make_bike.py's hood, 19 cm out from the stem).
HOOD_TOP = Vector((0.19, 0.905, -0.462))
CRANK = 0.17
# The shoe on the pedal as the app puts it (RiderAvatar.foot): the cleat on the spindle, toe down 14-21 degrees, the
# ankle and the ball of the foot where they sit in the shoe.
CLEAT = Vector((0, -0.053, -0.08))
ANKLE_IN_SHOE = Vector((0, 0.05, 0.025))
BALL_IN_SHOE = Vector((0, -0.025, -0.115))


def foot(pedal, angle):
    """The ankle and the ball of the foot (app space) for a pedal at crank `angle`."""
    turn = Matrix.Rotation(-(0.3 + 0.06 * math.sin(angle)), 3, "X")
    shoe = pedal - turn @ CLEAT
    return shoe + turn @ ANKLE_IN_SHOE, shoe + turn @ BALL_IN_SHOE


# How each body's lean is shared, as a commercial reference rider's back runs: the pelvis rolled forward on the saddle,
# then one smooth arc to the shoulders with the lower back bending most, so it neither stays upright nor humps at the
# shoulder blades. The woman's pelvis rolls as far and her bend sits at the middle of the lower back (spine_02), which
# alone flattens MakeHuman's deep female lumbar curve: bent lower, at spine_01, it left a hollow under a jutting seat.
# Every share flexes forward; a back line check (straight or convex from sacrum to C7) keeps it so.
LEANS = [(0.4, [0.28, 0.18, 0.14]), (0.4, [0.28, 0.18, 0.14]), (0.4, [0.0, 0.4, 0.2]), (0.4, [0.28, 0.18, 0.14])]
LEAN = [LEANS[0]]
# The head: the eyes 22 degrees below level, forward down the road; most of the lift at the base of the neck, so the
# head comes up over the shoulders rather than hanging forward of them; the shoulders roll a little forward to the bars.
DOWN = 22
NECK = 0.6
SHRUG = 0
PROTRACT = 18
# How far each body's arms reach to the hoods, of their length: near straight with soft elbows (about 140 degrees).
REACHES = [0.95, 0.95, 0.91, 0.94]
REACH = [REACHES[0]]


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


def shape_body(body, i):
    """The shared build plus this body's own, as weighted targets; both sides for the per-limb ones."""
    for name, weight in list(BODY.items()) + list(BUILDS[i].items()):
        for side in (["l-", "r-"] if name.startswith("x-") else [""]):
            path = TargetService.target_full_path(side + name.removeprefix("x-"))
            if path is None:
                raise ValueError("no MakeHuman target " + name)
            TargetService.load_target(body, path, weight=weight)


def human(i, variant):
    macro = TargetService.get_default_macro_info_dict()
    macro.update(variant)
    body = HumanService.create_human(macro_detail_dict=macro)
    # The build goes on before the rig, so its joints are fitted to the shortened arms and narrowed shoulders.
    shape_body(body, i)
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
    pelvis, spine = LEAN[0]
    rotate(rig, "pelvis", Vector((1, 0, 0)), total * pelvis)
    for name, share in zip(["spine_01", "spine_02", "spine_03"], spine):
        rotate(rig, name, Vector((1, 0, 0)), total * share)
    lift = total - DOWN
    rotate(rig, "neck_01", Vector((1, 0, 0)), -lift * NECK)
    rotate(rig, "head", Vector((1, 0, 0)), -lift * (1 - NECK))
    for side, sign in (("l", 1), ("r", -1)):
        rotate(rig, "clavicle_" + side, Vector((0, 1, 0)), -sign * SHRUG)
        rotate(rig, "clavicle_" + side, Vector((0, 0, 1)), -sign * PROTRACT)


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
    # The torso leans until the arms reach the hoods at the body's REACHES, so each body finds its own position on the
    # same bike.
    best = min(range(20, 111), key=lambda deg: (lean(rig, deg), abs(reach(rig) - REACH[0]))[1])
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
        ankle_app, ball_app = foot(pedal, angle)
        ankle = at(sized(ankle_app))
        hip = rig.pose.bones["thigh_" + side].head.copy()
        knee = two_bone(hip, ankle, length(rig, "thigh_" + side), length(rig, "calf_" + side), Vector((0, -1, 0.2)))
        aim(rig, "thigh_" + side, knee)
        aim(rig, "calf_" + side, ankle)
        aim(rig, "foot_" + side, at(sized(ball_app)))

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


def measure_head(body, rig, own_hair):
    """The skull's centre and size in the app's space, along the head bone (up) and square to it (toward the face)."""
    head = body.vertex_groups["head"].index
    b = rig.data.bones["head"]
    up = (b.tail_local - b.head_local).normalized()
    fwd = (Vector((0, 1, 0)) - up * up.y).normalized()
    side = fwd.cross(up)
    # The skull and the body's own hair, as it was measured before it carried every style: the other styles left out.
    hair = {i for i, m in enumerate(body.data.materials)
            if m and m.name.startswith("kit_hair_") and m.name != "kit_hair_" + own_hair}
    cards = {v for poly in body.data.polygons if poly.material_index in hair for v in poly.vertices}
    pts = [v.co for v in body.data.vertices
           if v.index not in cards and any(g.group == head and g.weight > 0.6 for g in v.groups)]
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
    REACH[0] = REACHES[i]
    LEAN[0] = LEANS[i]
    clear()
    body, rig = human(i, variant)
    # Everything below reads the mesh, so the body's shape (its macro targets) is made real first.
    bpy.context.view_layer.objects.active = body
    shape_face(body, i)
    bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
    cards = {style: fit_hair(body, style) for style in HAIR_STYLES}
    cut(body, rig)
    paint(body, rig)
    cavity(body)
    brows(body, BROWS[i])
    fit = head_fit(body)
    masks(body, rig, fit, os.path.join(OUT, "face_%d.png" % i))
    headgear(body, fit)
    for style, obj in cards.items():
        hair(body, obj, fit, style)
    glutes_to_pelvis(body, rig)
    offset = pose(rig)
    bake(body, rig)
    place(body, rig, offset)
    for poly in body.data.polygons:
        poly.use_smooth = True
    hang(body)
    write_sway(body)
    dip, rise = back_line(body, rig)
    print("BACK dip %.1f mm, rise %.1f mm" % (dip * 1000, rise * 1000))
    # A rider's back runs straight or rounds from the saddle to the shoulders; a dip is a swayback.
    if dip < 0:
        raise ValueError("body %d's back sags %.1f mm below its sacrum-to-C7 line" % (i, -dip * 1000))
    info = measure_head(body, rig, HAIR[i])
    info["female"] = variant["gender"] < 0.5
    info["size"] = SIZES[i]
    info["hair"] = HAIR[i]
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
