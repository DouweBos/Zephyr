# Zephyr World riders' hair: MakeHuman's CC0 hair cards fitted to each body and tucked under the helmet, so what shows
# is what shows on a rider: a crop at the nape and over the ears, through the vents, and a ponytail out the back.
# Used by make_rider.py; the cards' textures are made grey for tinting by make_skin.py.
import math
import os

import bpy
from mathutils import Quaternion, Vector

from bl_ext.blender_org.mpfb.services.humanservice import HumanService

MH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".cache", "mh")
# How far down a ponytail swings fully free of its tie.
SWING = 0.16


def fit_hair(body, style):
    """Hair `style` fitted to the body; before anything changes the body's vertices, which the fitting goes by."""
    path = os.path.join(MH, "hair", style, style + ".mhclo")
    obj = HumanService.add_mhclo_asset(path, body, asset_type="Hair", subdiv_levels=0)
    # The body's helper mask keeps only its "body" group.
    obj.vertex_groups.new(name="body").add(range(len(obj.data.vertices)), 1.0, "REPLACE")
    for m in list(obj.modifiers):
        if m.type != "ARMATURE":
            obj.modifiers.remove(m)
    return obj


def hair(body, obj, fit, style):
    """Tucks fitted hair under the helmet and joins it in as material `kit_hair_<style>`; a ponytail's cards are
    weighted (vertex group `sway`) by how far they hang below the helmet's rim."""
    to_body = body.matrix_world.inverted() @ obj.matrix_world
    from_body = to_body.inverted()
    tie_z = fit.rim_height(fit.cy + fit.ry)
    sway = obj.vertex_groups.new(name="sway")
    for v in obj.data.vertices:
        p = fit.inside_helmet(to_body @ v.co)
        v.co = from_body @ p
        # Behind the skull and below the rim: the free length of a ponytail.
        if "ponytail" in style and p.y > fit.cy + fit.ry * 0.6:
            w = min(max((tie_z - p.z) / SWING, 0.0), 1.0)
            if w > 0:
                sway.add([v.index], w ** 1.5, "REPLACE")
    mat = bpy.data.materials.new("kit_hair_" + style)
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    for poly in obj.data.polygons:
        poly.use_smooth = True
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()


def hang(body, below=35.0):
    """Lays a ponytail, baked with the head lifted to look up the road, back down onto the rider's back, `below`
    degrees under level (the body as placed: facing +y, z up); its free length bends most."""
    group = body.vertex_groups.get("sway")
    if group is None:
        return
    weights = {}
    for v in body.data.vertices:
        for g in v.groups:
            if g.group == group.index and g.weight > 0:
                weights[v.index] = g.weight
    if not weights:
        return
    verts = body.data.vertices
    root = [verts[i].co for i, w in weights.items() if w < 0.15]
    tip = [verts[i].co for i, w in weights.items() if w > 0.85]
    tie = sum(root, Vector()) / len(root)
    now = (sum(tip, Vector()) / len(tip) - tie).normalized()
    want = Vector((0, -math.cos(math.radians(below)), -math.sin(math.radians(below))))
    turn = now.rotation_difference(want)
    for i, w in weights.items():
        f = min(w / 0.5, 1.0)
        verts[i].co = tie + Quaternion().slerp(turn, f * f * (3 - 2 * f)) @ (verts[i].co - tie)


def write_sway(body):
    """The `sway` group into the second uv set (u), for Zephyr World's hair shader to swing the ponytail."""
    group = body.vertex_groups.get("sway")
    uv = body.data.uv_layers.new(name="sway")
    weights = [0.0] * len(body.data.vertices)
    if group:
        for v in body.data.vertices:
            for g in v.groups:
                if g.group == group.index:
                    weights[v.index] = g.weight
        body.vertex_groups.remove(group)
    for loop in body.data.loops:
        uv.data[loop.index].uv = (weights[loop.vertex_index], 0.0)
    print("SWAY", sum(1 for w in weights if w > 0), "vertices", round(math.fsum(weights), 1))
