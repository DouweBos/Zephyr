# Builds Zephyr World's island life: spectators (MakeHuman bodies, CC0, through MPFB, standing arms down with their
# clothes painted by region), cows, sheep and a sailing boat, to assets/generated/life/. Every model carries what its
# shader (shaders/life/) animates and paints it by in its two uv sets, so hundreds move without bones. Uvs, as they come
# through glTF unconverted (glTF stores v flipped, so the shaders read 1 - v); people's parts are 0/1 masks in their
# vertex colours, which conversion leaves alone, blended across faces so clothes end on smooth lines.
# Run: BLENDER_USER_RESOURCES=world/.cache/blender blender -b -P world/tools/make_life.py  (MPFB installed there).
import json
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

from bl_ext.blender_org.mpfb.services.humanservice import HumanService
from bl_ext.blender_org.mpfb.services.targetservice import TargetService

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "generated", "life")

# A roadside crowd: men and women, a child, young and old, slight and heavy. sleeve: 0 vest, 1 short, 2 long;
# legs: 0 shorts, 1 trousers; hair: how far down the back of the head it reaches (metres below the crown).
PEOPLE = [
    dict(macro=dict(gender=1.0, age=0.6, muscle=0.5, weight=0.5, height=0.55), sleeve=1, legs=1, hair=0.13),
    dict(macro=dict(gender=0.0, age=0.45, muscle=0.5, weight=0.45, height=0.5), sleeve=1, legs=0, hair=0.3),
    dict(macro=dict(gender=1.0, age=0.85, muscle=0.4, weight=0.75, height=0.45), sleeve=2, legs=1, hair=0.08),
    dict(macro=dict(gender=1.0, age=0.4, muscle=0.6, weight=0.35, height=0.65), sleeve=0, legs=0, hair=0.12),
    dict(macro=dict(gender=0.0, age=0.7, muscle=0.45, weight=0.6, height=0.45), sleeve=2, legs=1, hair=0.22),
    dict(macro=dict(gender=0.6, age=0.19, muscle=0.5, weight=0.5, height=0.5), sleeve=1, legs=0, hair=0.15),
    dict(macro=dict(gender=0.0, age=0.9, muscle=0.35, weight=0.55, height=0.35), sleeve=2, legs=1, hair=0.12),
    dict(macro=dict(gender=1.0, age=0.55, muscle=0.6, weight=0.8, height=0.7), sleeve=1, legs=0, hair=0.1),
]
NEAR_FACES = 1800
FAR_FACES = 320
# Parts, as life.gdshader reads them from the red channel (part / 8).
SKIN, TOP, BOTTOM, HAIR, SHOES = range(5)
ARM_BONES = ("upperarm", "lowerarm", "hand", "thumb", "index", "middle", "ring", "pinky")
FORE_BONES = ARM_BONES[1:]


def clear():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.armatures, bpy.data.images):
        for block in list(coll):
            coll.remove(block)


def update():
    bpy.context.view_layer.update()


def aim(rig, name, target):
    """Turns a bone about its head so its tail points at `target` (armature space)."""
    pb = rig.pose.bones[name]
    q = (pb.tail - pb.head).normalized().rotation_difference((target - pb.head).normalized())
    pb.matrix = Matrix.Translation(pb.head) @ q.to_matrix().to_4x4() @ Matrix.Translation(-pb.head) @ pb.matrix
    update()


def stand(rig):
    """Arms down by the sides from MakeHuman's A pose, elbows a little bent, legs straight under the hips."""
    for side, sign in (("l", 1), ("r", -1)):
        shoulder = rig.pose.bones["upperarm_" + side].head.copy()
        aim(rig, "upperarm_" + side, shoulder + Vector((0.07 * sign, 0.0, -1.0)))
        elbow = rig.pose.bones["lowerarm_" + side].head.copy()
        aim(rig, "lowerarm_" + side, elbow + Vector((0.02 * sign, -0.12, -1.0)))
        aim(rig, "hand_" + side, rig.pose.bones["hand_" + side].head + Vector((0.0, -0.05, -1.0)))
        # Feet about hip width apart rather than MakeHuman's wide stance.
        hip = rig.pose.bones["thigh_" + side].head.copy()
        aim(rig, "thigh_" + side, hip + Vector((0.025 * sign, 0.0, -1.0)))
        knee = rig.pose.bones["calf_" + side].head.copy()
        aim(rig, "calf_" + side, knee + Vector((0.0, 0.03, -1.0)))


def bake(body, rig):
    bpy.context.view_layer.objects.active = body
    if body.data.shape_keys:
        bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
    for m in list(body.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def bone_of(v, groups, prefixes):
    return sum(g.weight for g in v.groups if groups[g.group].startswith(prefixes))


def paint(body, rig, spec):
    """Each corner's shoulder (height, out) as its first uvs; its forearm share and arm weight (right positive, left
    negative) as its second; its part as a mask in its colour (top, bottom, hair, shoes; none for skin)."""
    groups = {g.index: g.name for g in body.vertex_groups}
    bones = rig.data.bones
    pelvis = bones["pelvis"].head_local.z
    crown = max(v.co.z for v in body.data.vertices)
    shoulder = bones["upperarm_l"].head_local
    hand = rig.pose.bones["hand_l"].tail
    colours = body.data.color_attributes.new("life", "FLOAT_COLOR", "POINT")
    for v in body.data.vertices:
        c = v.co
        # Only the rig's bones: MakeHuman's own groups ("body", "Mid") weigh every corner fully.
        deform = [g for g in v.groups if groups[g.group] in bones]
        if not deform:
            continue
        name = groups[max(deform, key=lambda g: g.weight).group]
        limb = name[:-2] if name.endswith(("_l", "_r")) else name
        part = SKIN
        if limb in ("spine_01", "spine_02", "spine_03", "clavicle", "pelvis", "neck_01"):
            collar = bones["neck_01"].head_local.z + 0.02 + 0.25 * c.y
            part = BOTTOM if c.z < pelvis + 0.06 else (TOP if c.z < collar else SKIN)
        elif limb == "upperarm":
            b = bones[name]
            t = (c - b.head_local).dot(b.tail_local - b.head_local) / (b.tail_local - b.head_local).length_squared
            part = TOP if spec["sleeve"] == 2 or (spec["sleeve"] == 1 and t < 0.45) or (spec["sleeve"] == 0 and t < 0.05) else SKIN
        elif limb == "lowerarm":
            part = TOP if spec["sleeve"] == 2 and c.z > hand.z + 0.12 else SKIN
        elif limb == "thigh":
            part = BOTTOM
        elif limb == "calf":
            part = BOTTOM if spec["legs"] == 1 or c.z > 0.42 * pelvis + 0.1 else SKIN
        elif limb in ("foot", "ball"):
            part = SHOES
        elif limb == "head":
            back = c.y > -0.02
            if c.z > crown - 0.11 or (back and c.z > crown - spec["hair"] - 0.06 * (c.y + 0.02) / 0.1):
                part = HAIR
        if limb == "calf" and c.z < 0.1:
            part = SHOES
        left = bone_of(v, groups, tuple(b + "_l" for b in ("upperarm", "lowerarm", "hand"))) + \
            sum(g.weight for g in v.groups if groups[g.group].endswith("_l") and groups[g.group].startswith(ARM_BONES[3:]))
        right = bone_of(v, groups, tuple(b + "_r" for b in ("upperarm", "lowerarm", "hand"))) + \
            sum(g.weight for g in v.groups if groups[g.group].endswith("_r") and groups[g.group].startswith(ARM_BONES[3:]))
        fore = sum(g.weight for g in v.groups if groups[g.group].startswith(FORE_BONES))
        colours.data[v.index].color = (part, min(fore, 1.0), min(right, 1.0) - min(left, 1.0), 1.0)
        if part == HAIR:
            v.co += v.normal * 0.008
    body.data.color_attributes.active_color = colours
    for uv in list(body.data.uv_layers):
        body.data.uv_layers.remove(uv)
    pivots = body.data.uv_layers.new(name="shoulder")
    parts = body.data.uv_layers.new(name="part")
    for loop in body.data.loops:
        part, fore, arm, _ = colours.data[loop.vertex_index].color
        pivots.data[loop.index].uv = (shoulder.z, abs(shoulder.x))
        parts.data[loop.index].uv = (fore, arm)
    for v in body.data.vertices:
        part = round(colours.data[v.index].color[0])
        colours.data[v.index].color = tuple(1.0 if part == k else 0.0 for k in (TOP, BOTTOM, HAIR, SHOES))
    return {"shoulder": [round(abs(shoulder.x), 4), round(shoulder.z, 4), round(-shoulder.y, 4)],
            "arm": round((hand - shoulder).length, 4), "height": round(crown, 4)}


def decimated(obj, faces):
    copy = obj.copy()
    copy.data = obj.data.copy()
    bpy.context.collection.objects.link(copy)
    m = copy.modifiers.new("lod", "DECIMATE")
    m.ratio = min(1.0, faces / sum(len(p.vertices) - 2 for p in copy.data.polygons))
    bpy.context.view_layer.objects.active = copy
    bpy.ops.object.modifier_apply(modifier=m.name)
    for poly in copy.data.polygons:
        poly.use_smooth = True
    return copy


def export(obj, name):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_skins=False, export_animations=False,
                              export_morph=False, export_yup=True, export_vertex_color="ACTIVE",
                              export_all_vertex_colors=False, export_materials="NONE", export_normals=True,
                              export_texcoords=True)
    print("WROTE", path, len(obj.data.polygons), "faces")


def person(i, spec):
    clear()
    macro = TargetService.get_default_macro_info_dict()
    macro.update(spec["macro"])
    body = HumanService.create_human(macro_detail_dict=macro)
    rig = HumanService.add_builtin_rig(body, "game_engine")
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
    update()
    stand(rig)
    bake(body, rig)
    info = {}
    # Painted after decimating, so each model's faces get clean part edges of their own.
    for faces, name in ((NEAR_FACES, "person_%d"), (FAR_FACES, "person_%d_far")):
        lod = decimated(body, faces)
        info = paint(lod, rig, spec)
        # Facing +y here, which glTF turns into -z, the way Godot looks.
        lod.matrix_world = Matrix.Rotation(math.pi, 4, "Z")
        bpy.ops.object.select_all(action="DESELECT")
        bpy.context.view_layer.objects.active = lod
        lod.select_set(True)
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        export(lod, name % i)
    return info


# Animals and boats from a skin of edges: (from, to) points with radii, subdivided smooth.
def skinned(name, chains, levels=3):
    mesh = bpy.data.meshes.new(name)
    verts, edges, radii, roots = [], [], [], []
    for chain in chains:
        start = len(verts)
        roots.append(start)
        for p, r in chain:
            verts.append(p)
            radii.append(r)
        edges += [(k, k + 1) for k in range(start, len(verts) - 1)]
    mesh.from_pydata(verts, edges, [])
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    skin = obj.modifiers.new("skin", "SKIN")
    skin.use_smooth_shade = True
    for k, r in enumerate(radii):
        obj.data.skin_vertices[0].data[k].radius = r if isinstance(r, tuple) else (r, r)
    # Every separate chain (leg, tail, ears) needs its own root, or the skin leaves it out.
    for k in roots:
        obj.data.skin_vertices[0].data[k].use_root = True
    sub = obj.modifiers.new("smooth", "SUBSURF")
    sub.levels = levels
    bpy.context.view_layer.objects.active = obj
    for m in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.004)
    bm.to_mesh(obj.data)
    bm.free()
    return obj


def colour_animal(obj, head_from, neck, spots):
    """Red: the coat's patch, green: dark parts (muzzle, hooves), blue: how much a corner dips with the head."""
    colours = obj.data.color_attributes.new("life", "FLOAT_COLOR", "POINT")
    for v in obj.data.vertices:
        c = v.co
        head = min(1.0, max(0.0, (c.y - head_from) / 0.35))
        patch = 1.0 if spots and noise.noise(c * 1.7 + Vector((3.1, 0.7, 1.3))) > 0.0 else 0.0
        dark = 1.0 if c.z < 0.1 or c.y > neck[1] + 0.55 and c.z < neck[2] - 0.2 else 0.0
        colours.data[v.index].color = (patch, dark, head, 0.0)
    obj.data.color_attributes.active_color = colours
    for uv in list(obj.data.uv_layers):
        obj.data.uv_layers.remove(uv)
    pivot = obj.data.uv_layers.new(name="neck")
    obj.data.uv_layers.new(name="coat")
    for loop in obj.data.loops:
        pivot.data[loop.index].uv = (neck[2], neck[1])
    coat_uvs(obj)


def coat_uvs(obj):
    """The second uv set: how much a corner dips with the head, and its patch plus twice its darkness."""
    data = obj.data.color_attributes["life"].data
    coat = obj.data.uv_layers["coat"]
    for loop in obj.data.loops:
        patch, dark, head, _ = data[loop.vertex_index].color
        coat.data[loop.index].uv = (head, patch + 2 * dark)


def legs(x, y, top, foot):
    return [[(Vector((x, y, top)), foot * 1.6), (Vector((x, y + 0.02, top * 0.5)), foot), (Vector((x, y, 0.02)), foot * 1.1)]]


def cow():
    clear()
    spine = [(Vector((0, -0.95, 1.2)), (0.4, 0.42)), (Vector((0, -0.3, 1.2)), (0.44, 0.5)), (Vector((0, 0.4, 1.22)), (0.42, 0.5)),
             (Vector((0, 0.8, 1.3)), (0.32, 0.4)), (Vector((0, 1.08, 1.2)), (0.17, 0.25)), (Vector((0, 1.3, 1.12)), (0.14, 0.2)),
             (Vector((0, 1.48, 0.9)), (0.11, 0.12))]
    chains = [spine, [(Vector((0, -1.0, 1.2)), 0.05), (Vector((0, -1.08, 0.8)), 0.035), (Vector((0, -1.1, 0.48)), 0.06)],
              [(Vector((-0.22, 1.28, 1.2)), 0.04), (Vector((0, 1.28, 1.24)), 0.05), (Vector((0.22, 1.28, 1.2)), 0.04)]]
    for x in (-0.24, 0.24):
        for y in (-0.72, 0.62):
            chains += legs(x, y, 0.95, 0.095)
    obj = skinned("cow", chains)
    colour_animal(obj, 0.95, (0, 0.95, 1.25), True)
    # Head (bow) along +y here, which glTF turns into -z.
    obj.select_set(True)
    export(decimated(obj, 1400), "cow")
    export(decimated(obj, 260), "cow_far")


def sheep():
    clear()
    spine = [(Vector((0, -0.5, 0.62)), (0.3, 0.3)), (Vector((0, -0.1, 0.66)), (0.36, 0.36)), (Vector((0, 0.32, 0.66)), (0.33, 0.34)),
             (Vector((0, 0.55, 0.7)), (0.18, 0.2)), (Vector((0, 0.72, 0.62)), (0.1, 0.12)), (Vector((0, 0.86, 0.54)), (0.07, 0.08))]
    chains = [spine, [(Vector((-0.13, 0.66, 0.66)), 0.025), (Vector((0, 0.66, 0.7)), 0.03), (Vector((0.13, 0.66, 0.66)), 0.025)]]
    for x in (-0.13, 0.13):
        for y in (-0.36, 0.3):
            chains += legs(x, y, 0.45, 0.035)
    obj = skinned("sheep", chains)
    colours = obj.data.color_attributes
    colour_animal(obj, 0.5, (0, 0.5, 0.66), False)
    # Wool on the body; the face and legs bare.
    data = colours["life"].data
    for v in obj.data.vertices:
        r, g, b, a = data[v.index].color
        wool = 1.0 if (v.co.z > 0.38 and v.co.y < 0.62) else 0.0
        data[v.index].color = (wool, 1.0 - wool, b, a)
    coat_uvs(obj)
    # Head (bow) along +y here, which glTF turns into -z.
    obj.select_set(True)
    export(decimated(obj, 900), "sheep")
    export(decimated(obj, 200), "sheep_far")


def sailboat():
    """A 9 m sloop: hull, mast, mainsail and jib. Red: part / 4 (hull, deck, mast, sail); alpha: how high on the sail."""
    clear()
    hull = skinned("hull", [[(Vector((0, -4.2, 0.55)), (0.9, 0.4)), (Vector((0, -2.5, 0.45)), (1.4, 0.55)),
                             (Vector((0, 0.5, 0.45)), (1.45, 0.6)), (Vector((0, 3.2, 0.55)), (0.8, 0.5)),
                             (Vector((0, 4.6, 0.8)), (0.08, 0.2))]], levels=2)
    bm = bmesh.new()
    bm.from_mesh(hull.data)
    # Cut flat at the deck.
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, 0.95), plane_no=(0, 0, 1),
                           clear_outer=True)
    edges = [e for e in bm.edges if e.is_boundary]
    bmesh.ops.holes_fill(bm, edges=edges)
    for v in bm.verts:
        v.co.z -= 0.55
    bm.to_mesh(hull.data)
    bm.free()
    mesh = hull.data
    parts = [0 if v.co.z < 0.39 else 1 for v in mesh.vertices]
    bm = bmesh.new()
    bm.from_mesh(mesh)
    start = len(bm.verts)

    def tube(a, b, r):
        res = bmesh.ops.create_cone(bm, cap_ends=True, segments=8, radius1=r, radius2=r * 0.7, depth=(b - a).length)
        q = Vector((0, 0, 1)).rotation_difference((b - a).normalized())
        bmesh.ops.transform(bm, verts=res["verts"], matrix=Matrix.Translation((a + b) / 2) @ q.to_matrix().to_4x4())
        bm.verts.index_update()
        return res["verts"]

    def sail(points):
        vs = [bm.verts.new(p) for p in points]
        bm.faces.new(vs)
        bm.faces.new(list(reversed([bm.verts.new(p + Vector((0.01, 0, 0))) for p in points])))

    mast = [v.index for v in tube(Vector((0, 0.6, 0.4)), Vector((0, 0.6, 12.0)), 0.07)]
    mast += [v.index for v in tube(Vector((0, 0.6, 1.6)), Vector((0, -3.4, 1.6)), 0.05)]
    sail([Vector((0, 0.5, 1.7)), Vector((0, -3.3, 1.7)), Vector((0, 0.5, 11.6))])
    sail([Vector((0, 0.75, 1.3)), Vector((0, 4.4, 0.6)), Vector((0, 0.75, 10.8))])
    bm.to_mesh(mesh)
    bm.free()
    mast_set = set(mast)
    colours = mesh.color_attributes.new("life", "FLOAT_COLOR", "POINT")
    for v in mesh.vertices:
        if v.index < start:
            part, high = parts[v.index], 0.0
        elif v.index in mast_set:
            part, high = 2, 0.0
        else:
            part, high = 3, max(0.0, (v.co.z - 1.2) / 10.5)
        colours.data[v.index].color = (part / 4.0, 0.0, 0.0, high)
    mesh.color_attributes.active_color = colours
    for uv in list(mesh.uv_layers):
        mesh.uv_layers.remove(uv)
    layer = mesh.uv_layers.new(name="part")
    for loop in mesh.loops:
        r, _, _, high = colours.data[loop.vertex_index].color
        layer.data[loop.index].uv = (round(r * 4), high)
    # Head (bow) along +y here, which glTF turns into -z.
    hull.select_set(True)
    bpy.context.view_layer.objects.active = hull
    for poly in mesh.polygons:
        poly.use_smooth = poly.index < len(mesh.polygons) - 4
    export(hull, "sailboat")


def main():
    os.makedirs(OUT, exist_ok=True)
    only = os.environ.get("LIFE", "people,cow,sheep,sailboat").split(",")
    if "people" in only:
        info = [person(i, spec) for i, spec in enumerate(PEOPLE)]
        with open(os.path.join(OUT, "people.json"), "w") as f:
            json.dump(info, f, indent=1)
    if "cow" in only:
        cow()
    if "sheep" in only:
        sheep()
    if "sailboat" in only:
        sailboat()


main()
