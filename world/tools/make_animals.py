# Builds Zephyr World's cows, sheep and horses from Quaternius's Farm Animals pack (CC0, fetched by fetch_animals.py
# into .cache/quaternius-farm), each standing and lying down, to assets/generated/life/, and the same bodies for the
# built-in world to app/Zephyr/Zephyr/Ride/World/Models/farm_animals.bin.
# Bones are baked out: each corner carries how far it moves into a second pose (head down grazing; lying, the head
# turned to look round) in its uvs, as glTF stores them (v flipped, so the shader reads 1 - v), its colour code
# plus how much it swishes with the tail in the second uvs, and its normal in that pose in its colour, so hundreds graze
# without a skeleton. Faces are smooth-shaded, split only along creases sharper than SHARP.
# Run: BLENDER_USER_RESOURCES=world/.cache/blender blender -b --disable-autoexec -P world/tools/make_animals.py
import math
import os
import struct

import bmesh
import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "generated", "life")
APP = os.path.join(HERE, "..", "..", "app", "Zephyr", "Zephyr", "Ride", "World", "Models", "farm_animals.bin")
SRC = os.path.join(HERE, "..", ".cache", "quaternius-farm", "src", "Farm Animals by @Quaternius", "FBX")

# Height to the top of the head standing, metres; each material's colour code (shaders/life/animal.gdshader).
ANIMALS = {
    "cow": dict(file="Cow", height=1.5, codes={"White": 0, "Black": 1, "Pink": 2}),
    "sheep": dict(file="Sheep", height=1.0, codes={"White": 0, "Black": 1}),
    "horse": dict(file="Horse", height=2.15, codes={"Material.003": 0, "Material.006": 1}),
}
SHARP = math.radians(65)
# How each kind folds its legs lying down (upper and lower fore, upper and lower hind), radians about the bone's x.
FOLDS = {
    "cow": (-0.5, 2.5, -1.25, 2.3),
    "sheep": (-0.5, 2.5, -1.25, 2.3),
    "horse": (-1.0, 2.6, 0.8, -2.2),
}
LEGS = ("FrontUpLeg", "FrontLowLeg", "BackUpLeg", "BackLowLeg", "FrontFoot", "BackFoot")


def update():
    bpy.context.view_layer.update()


def turn(rig, name, angle, axis="X"):
    """Turns a bone, and so its children, about an armature axis through its head."""
    pb = rig.pose.bones[name]
    r = Matrix.Rotation(angle, 4, axis)
    pb.matrix = Matrix.Translation(pb.head) @ r @ Matrix.Translation(-pb.head) @ pb.matrix
    update()


def shift(rig, name, offset):
    pb = rig.pose.bones[name]
    pb.matrix = Matrix.Translation(offset) @ pb.matrix
    update()


def rest(rig):
    for pb in rig.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    update()


def positions(mesh):
    ev = mesh.evaluated_get(bpy.context.evaluated_depsgraph_get())
    return [ev.matrix_world @ v.co for v in ev.data.vertices]


# How the neck's base, the neck and the head share a grazing animal's bow.
BOWS = [(0.0, 1.0, -0.45), (0.5, 0.7, -0.5), (1.0, 0.0, -0.3), (1.0, 0.2, -0.5), (1.0, 0.0, 0.0)]


def graze(rig, mesh):
    """Head down to the grass and reaching forward: of the ways to bow, the one that gets the muzzle down furthest
    ahead of the forelegs."""
    def bow(way, angle):
        rest(rig)
        for bone, share in zip(("Shoulders", "Neck", "Head"), way):
            turn(rig, bone, share * angle)
        return rig.matrix_world @ rig.pose.bones["Head_end"].head
    tried = []
    for way in BOWS:
        for k in range(1, 70):
            muzzle = bow(way, k * 0.03)
            if muzzle.z < 0.3:
                tried.append((muzzle.y, way, k * 0.03))
                break
    _, way, angle = min(tried, key=lambda t: t[0]) if tried else (0, BOWS[0], 1.2)
    bow(way, angle)
    return positions(mesh)


def lie(rig, mesh, groups, folds):
    """Lying in the grass: legs folded under, the body let down until its belly touches."""
    rest(rig)
    for side in ("L", "R"):
        for bone, angle in zip(("FrontUpLeg", "FrontLowLeg", "BackUpLeg", "BackLowLeg"), folds):
            turn(rig, bone + "." + side, angle)
    turn(rig, "Neck", -0.15)
    p = positions(mesh)
    body = [p[v.index].z for v in mesh.data.vertices if leg_weight(v, groups) < 0.3]
    shift(rig, "Body", Vector((0, 0, -(min(body) - 0.15))))
    return positions(mesh)


def look_round(rig):
    turn(rig, "Neck", 0.5, "Z")
    turn(rig, "Head", 0.15)


def leg_weight(v, groups):
    return sum(g.weight for g in v.groups if groups[g.group].startswith(LEGS))


def tail_weight(v, groups):
    return min(1.0, sum(g.weight * int(groups[g.group][4]) / 4 for g in v.groups if groups[g.group].startswith("Tail")))


def build(name, mesh, base, moved, codes, scale, tails):
    """A smooth mesh, head along +y, its corners carrying their move and colour code in the uvs and their normal in
    the second pose in their colour."""
    # The pack's animals face -y; turned round, and scaled to metres.
    place = lambda p: Vector((-p.x, -p.y, p.z)) * scale
    faces = [list(poly.vertices) for poly in mesh.data.polygons]
    data = bpy.data.meshes.new(name)
    data.from_pydata([place(p) for p in base], [], faces)
    posed = bpy.data.meshes.new(name + "_posed")
    posed.from_pydata([place(p) for p in moved], [], faces)
    for m in (data, posed):
        for poly in m.polygons:
            poly.use_smooth = True
        m.update()
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    move = data.uv_layers.new(name="move")
    code = data.uv_layers.new(name="code")
    turned = data.color_attributes.new(name="turned", type="FLOAT_COLOR", domain="CORNER")
    data.color_attributes.active_color = turned
    for poly in data.polygons:
        c = codes[mesh.material_slots[mesh.data.polygons[poly.index].material_index].material.name]
        for loop in poly.loop_indices:
            k = data.loops[loop].vertex_index
            d = place(moved[k]) - place(base[k])
            # In Zephyr World's frame (x, height, -y): x and height here, the depth below with the code.
            move.data[loop].uv = (d.x, d.z)
            code.data[loop].uv = (-d.y, c + 0.9 * tails[k])
            n = posed.vertex_normals[k].vector
            turned.data[loop].color = (n.x * 0.5 + 0.5, n.z * 0.5 + 0.5, -n.y * 0.5 + 0.5, 1.0)
    return obj, [(place(base[k]), place(moved[k])) for k in range(len(base))]


def export(obj, name):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_skins=False, export_animations=False,
                              export_morph=False, export_yup=True, export_materials="NONE", export_normals=True,
                              export_texcoords=True, export_vertex_color="ACTIVE")
    print("WROTE", path, len(obj.data.polygons), "faces")


def triangles(mesh, points, codes, moved):
    """The built-in world's still: each triangle's corners in its frame (x, height, -y), and its colour code."""
    out = []
    for poly in mesh.data.polygons:
        c = codes[mesh.material_slots[poly.material_index].material.name]
        corner = [points[k][1 if moved else 0] for k in poly.vertices]
        out.append(([(p.x, p.z, -p.y) for p in corner], c))
    return out


def animal(name, spec):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=os.path.join(SRC, spec["file"] + ".fbx"))
    rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    mesh = next(o for o in bpy.data.objects if o.type == "MESH")
    rig.animation_data_clear()
    bm = bmesh.new()
    bm.from_mesh(mesh.data)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.split_edges(bm, edges=[e for e in bm.edges if e.is_manifold and e.calc_face_angle(0) > SHARP])
    bm.to_mesh(mesh.data)
    bm.free()
    groups = {g.index: g.name for g in mesh.vertex_groups}
    tails = [tail_weight(v, groups) for v in mesh.data.vertices]
    rest(rig)
    stand = positions(mesh)
    scale = spec["height"] / max(p.z for p in stand)
    down = graze(rig, mesh)
    lying = lie(rig, mesh, groups, FOLDS[name])
    look_round(rig)
    looking = positions(mesh)
    obj, standing = build(name, mesh, stand, down, spec["codes"], scale, tails)
    export(obj, name)
    obj, resting = build(name + "_lying", mesh, lying, looking, spec["codes"], scale, tails)
    export(obj, name + "_lying")
    return [(name, triangles(mesh, standing, spec["codes"], True)), (name + "_lying", triangles(mesh, resting, spec["codes"], False))]


def write_app(models):
    """farm_animals.bin: per model its name, triangle count, then each triangle's nine floats and colour code."""
    os.makedirs(os.path.dirname(APP), exist_ok=True)
    with open(APP, "wb") as f:
        f.write(struct.pack("<I", len(models)))
        for name, tris in models:
            raw = name.encode()
            f.write(struct.pack("<I", len(raw)) + raw + struct.pack("<I", len(tris)))
            for corners, code in tris:
                f.write(struct.pack("<9fI", *[c for p in corners for c in p], code))
    print("WROTE", APP)


def main():
    os.makedirs(OUT, exist_ok=True)
    models = []
    for name, spec in ANIMALS.items():
        models += animal(name, spec)
    write_app(models)


main()
