# Builds the island's birds to assets/generated/life/: a bird in flight, whose wings the life shader flaps and glides
# (a gull, gannet, goose, crow or swift by its colours), and a duck and a swan sitting on the water. Each corner's uv
# carries how far out along the wing it is (u, -1 to 1, 0 on the body) and its colour code (v, as glTF stores it,
# flipped): 0 body, 1 wing, 2 wing tip, 3 head, 4 bill, 5 breast.
# Run: blender -b --disable-autoexec -P world/tools/make_birds.py
import math
import os

import bmesh
import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "generated", "life")
BODY, WING, TIP, HEAD, BILL, BREAST = range(6)


class Builder:
    def __init__(self, span=1.0):
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("code")
        self.span = span

    def face(self, points, code):
        verts = [self.bm.verts.new(Vector(p)) for p in points]
        f = self.bm.faces.new(verts)
        f.smooth = True
        for loop, p in zip(f.loops, points):
            loop[self.uv].uv = (max(-1.0, min(1.0, p[0] / self.span)), code + 0.5)
        return f

    def blob(self, centre, radii, code, rings=4, segments=6, codes=None):
        """A low ellipsoid: `rings` bands from tail (-y) to nose (+y), `segments` round."""
        cx, cy, cz = centre
        rx, ry, rz = radii
        def point(i, k):
            a = math.pi * i / rings
            b = 2 * math.pi * k / segments
            return (cx + rx * math.sin(a) * math.cos(b), cy - ry * math.cos(a), cz + rz * math.sin(a) * math.sin(b))
        for i in range(rings):
            for k in range(segments):
                quad = [point(i, k), point(i + 1, k), point(i + 1, k + 1), point(i, k + 1)]
                if i == 0:
                    quad = [quad[0], quad[1], quad[2]]
                elif i == rings - 1:
                    quad = [quad[0], quad[1], quad[3]]
                c = codes(quad) if codes else code
                self.face(quad, c)

    def finish(self, name):
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=0.0005)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(name)
        self.bm.to_mesh(mesh)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def flying():
    """A 1 m bird gliding, head toward +y: a slim body and head, a fanned tail, each wing an inner and a swept outer
    panel with a little dihedral; both sides of each panel drawn."""
    b = Builder(span=0.5)
    b.blob((0, 0.0, 0), (0.06, 0.24, 0.055), BODY, rings=4, segments=5)
    b.blob((0, 0.24, 0.02), (0.035, 0.06, 0.035), HEAD, rings=3, segments=4)
    b.face([(0, 0.29, 0.02), (0.012, 0.36, 0.015), (-0.012, 0.36, 0.015)], BILL)
    tail = [(0, -0.18, 0.01), (0.08, -0.36, 0.0), (0, -0.33, 0.0), (-0.08, -0.36, 0.0)]
    b.face(tail[:3], BODY)
    b.face([tail[0], tail[2], tail[3]], BODY)
    for side in (1, -1):
        root_f, root_b = (0.05 * side, 0.08, 0.01), (0.05 * side, -0.08, 0.01)
        mid_f, mid_b = (0.25 * side, 0.07, 0.04), (0.25 * side, -0.07, 0.04)
        tip_f, tip_b = (0.5 * side, -0.04, 0.06), (0.47 * side, -0.12, 0.06)
        for quad, code in (([root_f, mid_f, mid_b, root_b], WING), ([mid_f, tip_f, tip_b, mid_b], TIP)):
            b.face(quad, code)
            b.face(list(reversed(quad)), code)
    return b.finish("bird")


def sitting(swan):
    """A duck (0.5 m) or swan (1.4 m) sitting on the water at y = 0, head toward +y."""
    b = Builder()
    s = 2.8 if swan else 1.0
    def body_code(quad):
        z = sum(p[2] for p in quad) / len(quad)
        y = sum(p[1] for p in quad) / len(quad)
        return BREAST if (y > 0.08 * s and z < 0.1 * s) else BODY
    b.blob((0, 0, 0.05 * s), (0.11 * s, 0.22 * s, 0.09 * s), BODY, rings=5, segments=7, codes=body_code)
    if swan:
        # The neck rises in an S from the breast to the head.
        neck = [(0, 0.2 * s, 0.08 * s), (0, 0.24 * s, 0.2 * s), (0, 0.21 * s, 0.32 * s), (0, 0.24 * s, 0.4 * s)]
        r = 0.022 * s
        for a, c in zip(neck, neck[1:]):
            for k in range(5):
                t0, t1 = 2 * math.pi * k / 5, 2 * math.pi * (k + 1) / 5
                ring = lambda p, t: (p[0] + r * math.cos(t), p[1] + r * math.sin(t), p[2])
                b.face([ring(a, t0), ring(a, t1), ring(c, t1), ring(c, t0)], BODY)
        head = (0, 0.27 * s, 0.41 * s)
        b.blob(head, (0.03 * s, 0.045 * s, 0.028 * s), HEAD, rings=3, segments=5)
        b.face([(0, 0.31 * s, 0.41 * s), (0.012 * s, 0.37 * s, 0.4 * s), (-0.012 * s, 0.37 * s, 0.4 * s)], BILL)
    else:
        head = (0, 0.2, 0.16)
        b.blob(head, (0.045, 0.06, 0.05), HEAD, rings=3, segments=5)
        b.face([(0, 0.25, 0.155), (0.022, 0.31, 0.145), (-0.022, 0.31, 0.145)], BILL)
        b.face([(0, 0.25, 0.165), (-0.022, 0.31, 0.15), (0.022, 0.31, 0.15)], BILL)
    # Tail tipped up at the back.
    b.face([(0.05 * s, -0.18 * s, 0.07 * s), (0, -0.28 * s, 0.12 * s), (-0.05 * s, -0.18 * s, 0.07 * s)], BODY)
    return b.finish("swan" if swan else "duck")


def export(obj, name):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_skins=False, export_animations=False,
                              export_morph=False, export_yup=True, export_materials="NONE", export_normals=True,
                              export_texcoords=True)
    print("WROTE", path, len(obj.data.polygons), "faces")


def main():
    os.makedirs(OUT, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    export(flying(), "bird")
    export(sitting(False), "duck")
    export(sitting(True), "swan")


main()
