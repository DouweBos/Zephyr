# Builds Zephyr World's spectators (MakeHuman bodies, CC0, through MPFB) to assets/generated/life/: eight builds,
# dressed by people_dress.py, each standing (its arms swung by the shader to clap, wave, cheer or hold a flag) and the
# adults also with arms crossed, filming on a phone and shouting through cupped hands; a dad with his child on his
# shoulders, and a runner in cycling kit. Every model carries what people.gdshader needs in its two uv sets (as glTF
# stores them, v flipped; the shader reads 1 - v): uv0 (pivot height, part + pivot x), uv1 (forearm or calf share,
# limb weight: arms right positive, legs ±(2 + weight)), uv2 and uv3 (CUSTOM0 in Godot: an arm's elbow x, y, z and its
# shoulder's z); posed models leave their limbs unweighted.
# Run: BLENDER_USER_RESOURCES=world/.cache/blender blender -b -P world/tools/make_people.py  (MPFB installed there).
import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import people_dress as dress  # noqa: E402
from people_dress import BIB, BOTTOM, GREY, HAIR, JACKET, JEANS, KIT, OPTIONAL, SHOES, SKIN, TOP  # noqa: E402
from rider_hair import fit_hair  # noqa: E402

from bl_ext.blender_org.mpfb.services.humanservice import HumanService  # noqa: E402
from bl_ext.blender_org.mpfb.services.targetservice import TargetService  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "generated", "life")

# A roadside crowd: men and women, a child, young and old, slight and heavy. top: T-shirt, jacket or cycling jersey;
# sleeve: 0 vest, 1 short, 2 long; bottom: shorts or trousers, jeans or bib shorts; legs: 0 short, 1 long.
PEOPLE = [
    dict(macro=dict(gender=1.0, age=0.6, muscle=0.5, weight=0.5, height=0.55), top=TOP, sleeve=1, bottom=JEANS, legs=1, hair="short02"),
    dict(macro=dict(gender=0.0, age=0.45, muscle=0.5, weight=0.45, height=0.5), top=TOP, sleeve=0, bottom=BOTTOM, legs=0, hair="ponytail01", pack=True),
    dict(macro=dict(gender=1.0, age=0.85, muscle=0.4, weight=0.75, height=0.45), top=JACKET, sleeve=2, bottom=BOTTOM, legs=1, hair="short04", grey=True),
    dict(macro=dict(gender=1.0, age=0.4, muscle=0.6, weight=0.35, height=0.65), top=KIT, sleeve=1, bottom=BIB, legs=0, hair="short01"),
    dict(macro=dict(gender=0.0, age=0.7, muscle=0.45, weight=0.6, height=0.45), top=JACKET, sleeve=2, bottom=JEANS, legs=1, hair="bob01"),
    dict(macro=dict(gender=0.6, age=0.19, muscle=0.5, weight=0.5, height=0.5), top=TOP, sleeve=1, bottom=BOTTOM, legs=0, hair="short03"),
    dict(macro=dict(gender=0.0, age=0.9, muscle=0.35, weight=0.55, height=0.35), top=JACKET, sleeve=2, bottom=BOTTOM, legs=1, hair="bob02", grey=True),
    dict(macro=dict(gender=1.0, age=0.55, muscle=0.6, weight=0.8, height=0.7), top=TOP, sleeve=1, bottom=BOTTOM, legs=0, hair="short03", pack=True),
]
CHILD, PARENT, RUNNER = 5, 0, 3
POSES = ["crossed", "film", "shout"]
# Triangles per piece, near and far.
NEAR = {SKIN: 1000, "top": 380, "bottom": 280, SHOES: 50, "hair": 380}
FAR = {SKIN: 100, "top": 40, "bottom": 34, SHOES: 12, "hair": 34}
ARM_BONES = ("upperarm", "lowerarm", "hand", "thumb", "index", "middle", "ring", "pinky")
LEG_BONES = ("thigh", "calf", "foot", "ball")


def clear(keep=()):
    for o in list(bpy.data.objects):
        if o not in keep:
            bpy.data.objects.remove(o)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.armatures, bpy.data.images):
        for block in list(coll):
            if block.users == 0:
                coll.remove(block)


def update():
    bpy.context.view_layer.update()


def aim(rig, name, target):
    """Turns a bone about its head so its tail points at `target` (armature space)."""
    pb = rig.pose.bones[name]
    q = (pb.tail - pb.head).normalized().rotation_difference((target - pb.head).normalized())
    pb.matrix = Matrix.Translation(pb.head) @ q.to_matrix().to_4x4() @ Matrix.Translation(-pb.head) @ pb.matrix
    update()


def reach(rig, upper, lower, end, target, pole, point=None):
    """Two-bone reach: the limb's end at `target`, its middle joint bent toward `pole`, its hand or foot along
    `point` (else straight on)."""
    a_bone, b_bone = rig.pose.bones[upper], rig.pose.bones[lower]
    root = a_bone.head.copy()
    a, b = (a_bone.tail - a_bone.head).length, (b_bone.tail - b_bone.head).length
    d = target - root
    length = min(d.length, a + b - 0.002)
    dn = d.normalized()
    x = (a * a - b * b + length * length) / (2 * length)
    perp = (pole - dn * pole.dot(dn)).normalized()
    aim(rig, upper, root + dn * x + perp * math.sqrt(max(a * a - x * x, 0.0)))
    aim(rig, lower, root + dn * length)
    tip = rig.pose.bones[end]
    aim(rig, end, tip.head + (point.normalized() if point else (tip.head - rig.pose.bones[lower].head).normalized()))


def stand(rig):
    """Arms down by the sides from MakeHuman's A pose, elbows a little bent, legs straight under the hips."""
    for side, sign in (("l", 1), ("r", -1)):
        shoulder = rig.pose.bones["upperarm_" + side].head.copy()
        aim(rig, "upperarm_" + side, shoulder + Vector((0.07 * sign, 0.0, -1.0)))
        elbow = rig.pose.bones["lowerarm_" + side].head.copy()
        aim(rig, "lowerarm_" + side, elbow + Vector((0.02 * sign, -0.12, -1.0)))
        aim(rig, "hand_" + side, rig.pose.bones["hand_" + side].head + Vector((0.0, -0.05, -1.0)))
        hip = rig.pose.bones["thigh_" + side].head.copy()
        aim(rig, "thigh_" + side, hip + Vector((0.025 * sign, 0.0, -1.0)))
        knee = rig.pose.bones["calf_" + side].head.copy()
        aim(rig, "calf_" + side, knee + Vector((0.0, 0.03, -1.0)))


def arms(rig, pose, m, extra=None):
    """The arms for a gesture, from the body's marks `m` (rest positions, facing -y)."""
    sz, chest, eye, mouth = m["shoulder_z"], m["chest"], m["eye"], m["mouth"]
    for side, sign in (("l", 1), ("r", -1)):
        point = None
        if pose == "crossed":
            target = Vector((-sign * 0.07, chest - (0.05 if sign > 0 else 0.09), sz - (0.28 if sign > 0 else 0.32)))
            pole, point = Vector((sign, 0.3, -1.0)), Vector((-sign, 0.0, 0.15))
        elif pose == "film":
            target = m["phone"] + Vector((sign * 0.058, 0.025, -0.11))
            pole, point = Vector((sign, 0.2, -1.0)), Vector((-sign * 0.12, 0.0, 1.0))
        elif pose == "shout":
            target = Vector((sign * 0.06, mouth.y - 0.03, mouth.z - 0.06))
            pole, point = Vector((sign, 0.3, -0.6)), Vector((-sign * 0.35, -0.4, 1.0))
        elif pose == "run":
            target = Vector((sign * 0.16, chest - 0.12, sz - 0.32))
            pole, point = Vector((sign * 0.2, 1.0, -0.3)), Vector((0.0, -1.0, 0.2))
        elif pose == "carry":
            target = extra[side]
            pole = Vector((sign, 0.2, -1.0))
        else:
            continue
        reach(rig, "upperarm_" + side, "lowerarm_" + side, "hand_" + side, target, pole, point)


def marks(body, rig):
    """Where poses and the face go: shoulder height, the chest's front, the eye centres and the mouth's front."""
    groups = body.vertex_groups

    def centre(name):
        gi = groups[name].index
        vs = [v.co for v in body.data.vertices if any(g.group == gi and g.weight > 0.5 for g in v.groups)]
        return sum(vs, Vector()) / len(vs)

    bi = groups["body"].index
    skin = [v.co for v in body.data.vertices if any(g.group == bi for g in v.groups)]
    sz = rig.data.bones["upperarm_l"].head_local.z
    chest = min(p.y for p in skin if abs(p.x) < 0.05 and sz - 0.3 < p.z < sz - 0.18)
    eyes = [centre("joint-l-eye"), centre("joint-r-eye")]
    lips = centre("lips")
    mouth = Vector((0, min(p.y for p in skin if abs(p.x) < 0.01 and abs(p.z - lips.z) < 0.01), lips.z))
    front = min(p.y for p in skin if abs(p.x) < 0.02 and abs(p.z - eyes[0].z) < 0.02)
    back = max(p.y for p in skin if abs(p.x) < 0.04 and abs(p.z - (sz + 0.12)) < 0.03)
    return dict(shoulder_z=sz, chest=chest, eyes=eyes, eye=eyes[0].z, mouth=mouth, neck_back=back,
                phone=Vector((0, front - 0.32, eyes[0].z - 0.03)))


def human(spec):
    macro = TargetService.get_default_macro_info_dict()
    macro.update(spec["macro"])
    body = HumanService.create_human(macro_detail_dict=macro)
    rig = HumanService.add_builtin_rig(body, "game_engine")
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
    update()
    return body, rig


def bake(body):
    bpy.context.view_layer.objects.active = body
    for m in list(body.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def armholes(bones):
    """A vest's armhole planes, (point, outward normal) each side: just inside the shoulder joint, leaning out below
    it so the side of the chest stays covered."""
    out = []
    for sign in (1, -1):
        head = bones["upperarm_l"].head_local
        out.append((Vector((sign * (abs(head.x) - 0.02), head.y, head.z)), Vector((sign, 0, 0.35)).normalized()))
    return out


def part_of(c, limb, name, bones, spec, pelvis, collar):
    """A body vertex's garment part, from its strongest bone and where it sits."""
    top, bottom = spec["top"], spec["bottom"]
    waist = pelvis + (-0.04 if top == JACKET else 0.06)
    torso = ("spine_01", "spine_02", "spine_03", "clavicle", "pelvis", "neck_01", "thigh")
    if spec["sleeve"] == 0 and (limb in torso or limb == "upperarm") and c.z > waist:
        bare = c.z >= collar or any((c - p).dot(n) > 0 for p, n in armholes(bones))
        return SKIN if bare else top
    if limb in torso and c.z > waist:
        return top if c.z < collar + (0.03 if top == JACKET else 0.0) else SKIN
    if limb in ("spine_01", "spine_02", "spine_03", "clavicle", "pelvis", "neck_01"):
        return bottom
    if limb in ("upperarm", "lowerarm"):
        b = bones[name]
        t = (c - b.head_local).dot(b.tail_local - b.head_local) / (b.tail_local - b.head_local).length_squared
        if limb == "lowerarm":
            return top if spec["sleeve"] == 2 and t < 0.88 else SKIN
        covered = spec["sleeve"] == 2 or (spec["sleeve"] == 1 and t < 0.5)
        return top if covered else SKIN
    if limb in ("thigh", "calf"):
        if c.z < 0.1:
            return SHOES
        return bottom if spec["legs"] == 1 or c.z > 0.5 * pelvis + 0.08 else SKIN
    if limb in ("foot", "ball"):
        return SHOES
    return SKIN


def mark_parts(body, rig, spec):
    """Cuts the body along its garments' hems (waist, collar, sleeves, legs, shoes) so they end on straight lines, and
    gives each face its part, worked out at rest (where the sleeves' lengths go by the bones) as attribute "part",
    which posing and baking carry along."""
    bones = rig.data.bones
    pelvis = bones["pelvis"].head_local.z
    collar = bones["neck_01"].head_local.z + 0.02
    jacket = spec["top"] == JACKET
    planes = [((0, 0, pelvis + (-0.04 if jacket else 0.06)), (0, 0, 1)), ((0, 0, collar + (0.03 if jacket else 0.0)), (0, -0.25, 1)),
              ((0, 0, 0.1), (0, 0, 1))]
    if spec["legs"] == 0:
        planes.append(((0, 0, 0.5 * pelvis + 0.08), (0, 0, 1)))
    if spec["sleeve"] == 0:
        planes += armholes(bones)
    for side in "lr":
        bone, t = {1: ("upperarm_", 0.5), 2: ("lowerarm_", 0.88)}.get(spec["sleeve"], (None, 0))
        if bone:
            b = bones[bone + side]
            planes.append((b.head_local.lerp(b.tail_local, t), b.tail_local - b.head_local))
    bm = bmesh.new()
    bm.from_mesh(body.data)
    for co, no in planes:
        geom = list(bm.verts) + list(bm.edges) + list(bm.faces)
        bmesh.ops.bisect_plane(bm, geom=geom, plane_co=Vector(co), plane_no=Vector(no).normalized())
    bm.to_mesh(body.data)
    bm.free()
    groups = {g.index: g.name for g in body.vertex_groups}
    part = body.data.attributes.new("part", "INT", "FACE")
    for p in body.data.polygons:
        weights = {}
        for i in p.vertices:
            for g in body.data.vertices[i].groups:
                if groups[g.group] in bones:
                    weights[groups[g.group]] = weights.get(groups[g.group], 0.0) + g.weight
        k = SKIN
        if weights:
            name = max(weights, key=weights.get)
            limb = name[:-2] if name.endswith(("_l", "_r")) else name
            c = p.center
            k = part_of(c, limb, name, bones, spec, pelvis, collar + 0.25 * c.y)
        part.data[p.index].value = k


def parts(body):
    """Each face's part, as `mark_parts` left it."""
    part = body.data.attributes["part"]
    return {p.index: part.data[p.index].value for p in body.data.polygons}


def dressed(body, cards, face_parts, spec, m, detail, pose):
    """The body's pieces at one level of detail: skin, garments, shoes, hair, hats and kit."""
    sizes = NEAR if detail else FAR
    by = {}
    for f, k in face_parts.items():
        by.setdefault(k, set()).add(f)
    pieces = [dress.piece(body, dress.grow(body, by.get(SKIN, set()), 2), sizes[SKIN], SKIN, "skin")]
    scalp = body.vertex_groups["scalp"].index
    skin = pieces[0]
    hair_part = GREY if spec.get("grey") else HAIR
    for v in skin.data.vertices:
        for g in v.groups:
            if g.group == scalp and g.weight > 0.5:
                skin.vertex_groups["c%d" % SKIN].remove([v.index])
                skin.vertex_groups.new(name="c%d" % hair_part) if "c%d" % hair_part not in skin.vertex_groups else None
                skin.vertex_groups["c%d" % hair_part].add([v.index], 1.0, "REPLACE")
    for k, faces in by.items():
        if k == SKIN:
            continue
        size = sizes[SHOES] if k == SHOES else sizes["top" if k in (TOP, JACKET, KIT) else "bottom"]
        pieces.append(dress.shell(dress.piece(body, faces, size, k, "part%d" % k), k, detail))
    solid = cards.copy()
    solid.data = cards.data.copy()
    dress.link(solid)
    pieces.append(dress.decimate(solid, sizes["hair"]))
    # The head and its hair, not hands raised beside it.
    head = (m["eyes"][0] + m["eyes"][1]) / 2 + Vector((0, 0.08, 0.04))
    tag_points = [v.co for v in solid.data.vertices] + [v.co for v in skin.data.vertices
                                                        if v.co.z > m["eye"] and (v.co - head).length < 0.15]
    fit = dress.head_fit(tag_points, m["eye"])
    pieces += dress.hats(fit, m["eye"], detail, tag_points)
    if detail:
        pieces += dress.face(body, m["eyes"], hair_part)
    if spec.get("pack"):
        pieces += dress.backpack(body, m["shoulder_z"], detail)
    if pose == "film" and detail:
        pieces.append(dress.phone(m["phone"]))
    return pieces


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = name
    return obj


def encode(obj, rig, limbs, m, shift=0, rigid=()):
    """The shader's uv sets from the pieces' part groups and the rig's bone weights; parts in `rigid` (a vest) stay
    on the torso as the arms turn."""
    groups = {g.index: g.name for g in obj.vertex_groups}
    bones = rig.data.bones
    shoulder, hip = bones["upperarm_l"].head_local, bones["thigh_l"].head_local
    rows = []
    for v in obj.data.vertices:
        named = {groups[g.group]: g.weight for g in v.groups}
        codes = [(w, int(n[1:])) for n, w in named.items() if n.startswith("c") and n[1:].isdigit() and w > 0]
        code = max(codes)[1] if codes else SKIN

        def share(prefixes, side):
            return min(1.0, sum(w for n, w in named.items() if n.endswith("_" + side) and n.startswith(prefixes)))

        pivot, fore, limb, elbow = (shoulder.z, abs(shoulder.x)), 0.0, 0.0, Vector()
        if code in OPTIONAL:
            pivot = (m["eye"] if code != dress.PACK else m["shoulder_z"] - 0.2, 0.0)
        elif limbs and code not in rigid:
            arm = {s: share(ARM_BONES, s) for s in "lr"}
            leg = {s: share(LEG_BONES, s) for s in "lr"}
            side = max("lr", key=lambda s: max(arm[s], leg[s]))
            sign = -1.0 if side == "l" else 1.0
            if arm[side] >= leg[side] and arm[side] > 0:
                limb = sign * arm[side]
                fore = min(1.0, sum(w for n, w in named.items() if n.startswith(ARM_BONES[1:])))
                elbow = rig.pose.bones["lowerarm_" + side].head
            elif leg[side] > 0:
                pivot, limb = (hip.z, abs(hip.x)), sign * (2.0 + leg[side])
                fore = min(1.0, sum(w for n, w in named.items() if n.startswith(LEG_BONES[1:])))
        # The elbow and the shoulder's depth as Zephyr World has them (x flipped, y up, z back), for the arm's hinge.
        rows.append((pivot[0], code + shift + min(pivot[1], 0.49), fore, limb, -elbow.x, elbow.z, elbow.y, shoulder.y))
    for uv in list(obj.data.uv_layers):
        obj.data.uv_layers.remove(uv)
    first = obj.data.uv_layers.new(name="pivot")
    second = obj.data.uv_layers.new(name="limb")
    third = obj.data.uv_layers.new(name="elbow")
    fourth = obj.data.uv_layers.new(name="elbow_z")
    for loop in obj.data.loops:
        r = rows[loop.vertex_index]
        first.data[loop.index].uv = (r[0], r[1])
        second.data[loop.index].uv = (r[2], r[3])
        third.data[loop.index].uv = (r[4], r[5])
        fourth.data[loop.index].uv = (r[6], r[7])
    for g in list(obj.vertex_groups):
        obj.vertex_groups.remove(g)


def export(obj, name):
    obj.matrix_world = Matrix.Rotation(math.pi, 4, "Z") @ obj.matrix_world
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_skins=False, export_animations=False,
                              export_morph=False, export_yup=True, export_vertex_color="NONE", export_materials="NONE",
                              export_normals=True, export_texcoords=True)
    print("WROTE", path, len(obj.data.polygons), "faces")


def build(i, pose, keep=(), extra=None):
    """Build `i` in `pose`, dressed; returns (near, far, rig, marks), the far model None when not wanted."""
    clear(keep)
    spec = dict(PEOPLE[i], pose=pose)
    body, rig = human(spec)
    m = marks(body, rig)
    cards = fit_hair(body, spec["hair"])
    mark_parts(body, rig, spec)
    stand(rig)
    if pose == "sit":
        for side, sign in (("l", 1), ("r", -1)):
            reach(rig, "thigh_" + side, "calf_" + side, "foot_" + side, extra[side], Vector((sign * 1.0, -0.6, 0.4)))
            reach(rig, "upperarm_" + side, "lowerarm_" + side, "hand_" + side,
                  Vector((sign * 0.3, 0.02, m["shoulder_z"] + 0.38)), Vector((sign, 0.5, 0.0)))
    else:
        arms(rig, pose, m, extra)
    bake(body)
    face_parts = parts(body)
    solid = dress.hair(cards, NEAR["hair"], GREY if spec.get("grey") else HAIR, m)
    limbs = pose in ("stand", "run")
    near = join(dressed(body, solid, face_parts, spec, m, True, pose), "near")
    far = None
    if pose in ("stand", "carry", "sit"):
        far = join(dressed(body, solid, face_parts, spec, m, False, pose), "far")
    for obj in (near, far):
        if obj is not None:
            # A vest's armholes sit inside the shoulder: the arm turns out of it.
            rigid = (spec["top"],) if spec["sleeve"] == 0 else ()
            encode(obj, rig, limbs, m, 20 if pose == "sit" else 0, rigid)
    for o in (body, solid):
        bpy.data.objects.remove(o)
    return near, far, rig, m


def shoulders():
    """The parent build holding a child on its shoulders by the shins, the child cheering with both arms up."""
    clear()
    body, rig = human(PEOPLE[PARENT])
    m = marks(body, rig)
    sz = m["shoulder_z"]
    hands = {s: Vector((sign * 0.19, m["chest"] - 0.09, sz - 0.12)) for s, sign in (("l", 1), ("r", -1))}
    near, far, rig, pm = build(PARENT, "carry", extra=hands)
    keep = (near, far)
    # The child's hips sit on the parent's shoulders behind the head; its ankles in the parent's hands.
    probe_body, probe_rig = human(PEOPLE[CHILD])
    hips = probe_rig.data.bones["pelvis"].head_local.copy()
    for o in (probe_body, probe_rig):
        bpy.data.objects.remove(o)
    seat = Vector((0.0, pm["neck_back"] + 0.075, sz + 0.13))
    shift = seat - hips
    ankles = {s: hands[s] + Vector((0, 0.0, 0.05)) - shift for s in "lr"}
    kid_near, kid_far, kid_rig, _ = build(CHILD, "sit", keep=keep, extra=ankles)
    for kid, parent in ((kid_near, near), (kid_far, far)):
        kid.location = shift
        bpy.ops.object.select_all(action="DESELECT")
        kid.select_set(True)
        bpy.context.view_layer.objects.active = kid
        bpy.ops.object.transform_apply(location=True)
    return join([near, kid_near], "near"), join([far, kid_far], "far")


def in_world(p):
    """A point as Zephyr World has it: the model turned to face -z, y up."""
    return [round(-p.x, 4), round(p.z, 4), round(p.y, 4)]


def main():
    os.makedirs(OUT, exist_ok=True)
    only = os.environ.get("PEOPLE")
    info = []
    for i, spec in enumerate(PEOPLE):
        poses = ["stand"] + ([] if i == CHILD else POSES)
        for pose in poses:
            if only and only != "%d:%s" % (i, pose) and only != str(i):
                continue
            near, far, rig, m = build(i, pose)
            export(near, "person_%d" % i if pose == "stand" else "person_%d_%s" % (i, pose))
            if far is not None:
                export(far, "person_%d_far" % i)
            if pose == "stand":
                arm = (rig.pose.bones["hand_l"].tail - rig.pose.bones["upperarm_l"].head).length
                s = rig.data.bones["upperarm_l"].head_local
                # The right elbow and hand tip as Zephyr World has them, for LifeTests' check of the shader's arms.
                info.append({"shoulder": [round(abs(s.x), 4), round(s.z, 4), round(-s.y, 4)], "arm": round(arm, 4),
                             "elbow": in_world(rig.pose.bones["lowerarm_r"].head), "hand": in_world(rig.pose.bones["hand_r"].tail)})
    if not only or only == "run":
        near, _, _, _ = build(RUNNER, "run")
        export(near, "person_runner")
    if not only or only == "carry":
        near, far = shoulders()
        export(near, "person_shoulders")
        export(far, "person_shoulders_far")
    if not only:
        with open(os.path.join(OUT, "people.json"), "w") as f:
            json.dump(info, f, indent=1)


main()
