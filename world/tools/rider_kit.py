# Zephyr World riders' kit: each face of the body painted by the region of kit covering it, with kit edges across the
# limbs cut into the mesh as clean rings, and each corner's standing position for the kit shader's designs.
# Used by make_rider.py.
import bmesh
import bpy
from mathutils import Vector

KIT = ["jersey", "accent", "gripper", "bibs", "skin", "hair", "glove", "sock"]


# Kit edges across the limbs, as fractions along each bone: sleeve ends, the bibs' grippers, sock tops.
CUTS = {"upperarm": {("jersey", "skin"): 0.57}, "thigh": {("bibs", "gripper"): 0.7, ("gripper", "skin"): 0.76},
        "calf": {("skin", "accent"): 0.42, ("accent", "sock"): 0.45}}


def follows(weights, groups, bones, co):
    """The bone a vertex follows most and how far along it, from its (group index, weight) pairs."""
    best, weight = "head", 0.0
    for g, w in weights:
        name = groups[g]
        if name in bones and w > weight:
            best, weight = name, w
    bone = bones[best]
    axis = bone.tail_local - bone.head_local
    t = (co - bone.head_local).dot(axis) / axis.length_squared
    # Above the knee the calf can outweigh the thigh; those corners follow the thigh's kit lines.
    if best.startswith("calf_") and t < 0.0:
        best = "thigh_" + best[-1]
        bone = bones[best]
        axis = bone.tail_local - bone.head_local
        t = (co - bone.head_local).dot(axis) / axis.length_squared
    return best, t


def cut(body, rig):
    """Slices each limb across its bone at every kit edge, so a band narrower than the mesh's faces (a gripper, a sock
    top) is still whole faces between two clean rings."""
    groups = {g.index: g.name for g in body.vertex_groups}
    bones = {b.name: b for b in rig.data.bones}
    bm = bmesh.new()
    bm.from_mesh(body.data)
    deform = bm.verts.layers.deform.active
    for limb, edges in CUTS.items():
        for side in "lr":
            name = "%s_%s" % (limb, side)
            bone = bones[name]
            axis = bone.tail_local - bone.head_local
            for c in sorted(set(edges.values())):
                faces = [f for f in bm.faces
                         if all(follows(v[deform].items(), groups, bones, v.co)[0] == name for v in f.verts)]
                geom = faces + list({e for f in faces for e in f.edges}) + list({v for f in faces for v in f.verts})
                bmesh.ops.bisect_plane(bm, geom=geom, plane_co=bone.head_local + axis * c, plane_no=axis.normalized())
    bm.to_mesh(body.data)
    bm.free()


def on_cut(name, t):
    limb = name[:-2] if name.endswith(("_l", "_r")) else name
    return any(abs(t - c) < 1e-4 for c in CUTS.get(limb, {}).values())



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
        best, t = follows([(g.group, g.weight) for g in v.groups], groups, bones, v.co)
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
        # Corners on a cut belong to both sides; the others decide.
        inside = [region[i] for i in f.vertices if not on_cut(*along[i])] or votes
        f.material_index = max(set(inside), key=inside.count)
    # Kit edges across a limb follow the faces in steps: each corner on one is slid along its bone onto the cut,
    # so sleeve ends, grippers and sock tops are clean rings.
    cuts = CUTS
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
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[i] for i in toes], context="FACES")
    bm.to_mesh(body.data)
    bm.free()
