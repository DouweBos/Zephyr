# Spectators' clothes, hair, faces, hats and kit for make_people.py: garments as shells over the body with turned hems,
# MakeHuman's hair cards remeshed into solid hair, eyes and brows on the face, and caps, sun hats, beanies, backpacks and
# a phone as small meshes. Every piece is tagged with its part in a vertex group "c<part>", read back when encoding.
import math

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

# Parts, as people.gdshader reads them.
SKIN, TOP, BOTTOM, HAIR, SHOES, CAP, SUNHAT, BEANIE, EYE, IRIS, LIPS, PACK, PHONE, JACKET, KIT, BIB, JEANS, GREY = range(18)
# The parts a fan can go without, which the shader folds away by instance.
OPTIONAL = (CAP, SUNHAT, BEANIE, PACK)
# How far each garment stands off the skin, and how much further its hem flares.
THICK = {TOP: (0.011, 0.006), JACKET: (0.024, 0.006), KIT: (0.004, 0.0), BOTTOM: (0.014, 0.012), JEANS: (0.012, 0.004),
         BIB: (0.004, 0.0), SHOES: (0.012, 0.0)}


def link(obj):
    bpy.context.collection.objects.link(obj)
    return obj


def tag(obj, part):
    for g in list(obj.vertex_groups):
        if g.name.startswith("c") and g.name[1:].isdigit():
            obj.vertex_groups.remove(g)
    obj.vertex_groups.new(name="c%d" % part).add(range(len(obj.data.vertices)), 1.0, "REPLACE")
    return obj


def decimate(obj, faces):
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    if tris > faces:
        m = obj.modifiers.new("lod", "DECIMATE")
        m.ratio = faces / tris
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=m.name)
    for p in obj.data.polygons:
        p.use_smooth = True
    return obj


def piece(body, keep, faces, part, name):
    """The body's faces `keep` (indices) as their own object, decimated to about `faces` triangles."""
    obj = link(body.copy())
    obj.data = body.data.copy()
    obj.name = name
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
    bm.to_mesh(obj.data)
    bm.free()
    return tag(decimate(obj, faces), part)


def grow(body, faces, rings):
    """`faces` and the faces up to `rings` rings round them, so skin runs on under a garment's edge."""
    edge = {v for f in faces for v in body.data.polygons[f].vertices}
    out = set(faces)
    for _ in range(rings):
        more = {p.index for p in body.data.polygons if p.index not in out and any(v in edge for v in p.vertices)}
        out |= more
        edge = {v for f in more for v in body.data.polygons[f].vertices}
    return out


def shell(obj, part, hems=True):
    """Stands a garment off the skin, its hems flared and (`hems`) turned in, so a sleeve or a leg shows its cloth's
    edge."""
    thick, flare = THICK[part]
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    # Cloth hangs over the body's small shapes rather than following them.
    if part != SHOES:
        inner = [v for v in bm.verts if not v.is_boundary]
        bmesh.ops.smooth_vert(bm, verts=inner, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
        bmesh.ops.smooth_vert(bm, verts=inner, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bm.normal_update()
    rim = {v for e in bm.edges if e.is_boundary for v in e.verts}
    normal = {v: v.normal.copy() for v in bm.verts}
    for v in bm.verts:
        v.co += normal[v] * (thick + (flare if v in rim else 0.0))
    if hems and thick > 0.006:
        edges = [e for e in bm.edges if e.is_boundary]
        made = bmesh.ops.extrude_edge_only(bm, edges=edges)["geom"]
        for v in (g for g in made if isinstance(g, bmesh.types.BMVert)):
            origin = next((e.other_vert(v) for e in v.link_edges if e.other_vert(v) in rim), None)
            if origin is not None:
                v.co = origin.co - normal[origin] * (thick + flare) * 0.85
        for f in (g for g in made if isinstance(g, bmesh.types.BMFace)):
            f.smooth = False
    bm.to_mesh(obj.data)
    bm.free()
    return obj


def hair(cards, faces, part, marks):
    """MakeHuman's hair cards made solid: remeshed into one volume, softened and decimated, any fringe over the eyes
    cut back."""
    bpy.context.view_layer.objects.active = cards
    for m in list(cards.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)
    thick = cards.modifiers.new("thick", "SOLIDIFY")
    thick.thickness = 0.008
    remesh = cards.modifiers.new("solid", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = 0.011
    smooth = cards.modifiers.new("soft", "SMOOTH")
    smooth.iterations = 4
    smooth.factor = 0.6
    for m in list(cards.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)
    for g in list(cards.vertex_groups):
        cards.vertex_groups.remove(g)
    bm = bmesh.new()
    bm.from_mesh(cards.data)
    eye = marks["eyes"][0]
    fringe = [v for v in bm.verts if v.co.z < eye.z + 0.03 and v.co.y < eye.y + 0.035 and abs(v.co.x) < 0.075]
    bmesh.ops.delete(bm, geom=fringe, context="VERTS")
    bm.to_mesh(cards.data)
    bm.free()
    return tag(decimate(cards, faces), part)


def mesh_from(name, verts, faces, part, smooth=True):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.update()
    obj = link(bpy.data.objects.new(name, me))
    for p in me.polygons:
        p.use_smooth = smooth
    return tag(obj, part)


def ellipsoid(name, centre, radii, part, segments=10, rings=6, basis=Matrix.Identity(3)):
    verts = [centre + basis @ Vector((0, 0, -radii.z))]
    for i in range(1, rings):
        phi = math.pi * i / rings - math.pi / 2
        for j in range(segments):
            t = 2 * math.pi * j / segments
            verts.append(centre + basis @ Vector((radii.x * math.cos(phi) * math.cos(t), radii.y * math.cos(phi) * math.sin(t),
                                                  radii.z * math.sin(phi))))
    verts.append(centre + basis @ Vector((0, 0, radii.z)))
    faces = [(0, 1 + (j + 1) % segments, 1 + j) for j in range(segments)]
    for i in range(rings - 2):
        a, b = 1 + i * segments, 1 + (i + 1) * segments
        faces += [(a + j, a + (j + 1) % segments, b + (j + 1) % segments, b + j) for j in range(segments)]
    top, last = len(verts) - 1, 1 + (rings - 2) * segments
    faces += [(last + j, last + (j + 1) % segments, top) for j in range(segments)]
    return mesh_from(name, verts, faces, part)


def box(name, centre, size, part, basis=Matrix.Identity(3), bevel=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size.x, v.co.y * size.y, v.co.z * size.z))
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=2, affect="EDGES")
    for v in bm.verts:
        v.co = centre + basis @ v.co
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    obj = link(bpy.data.objects.new(name, me))
    for p in me.polygons:
        p.use_smooth = bevel > 0
    return tag(obj, part)


def facing(normal, up=Vector((0, 0, 1))):
    """A basis whose y axis points along `normal` (out of a surface), z kept as near up as it can."""
    y = normal.normalized()
    x = y.cross(up).normalized()
    return Matrix((x, y, x.cross(y).normalized())).transposed()


def face(body, eyes, hair_part):
    """Eyes (white, with a dark iris) set into the face where MakeHuman's eye joints look out, and brows above them."""
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    out = []
    for k, centre in enumerate(eyes):
        side = 1 if centre.x > 0 else -1
        # MakeHuman's eyeballs sit at its eye joints, the lids round them.
        out.append(ellipsoid("eye%d" % k, centre, Vector((0.0118, 0.0118, 0.0118)), EYE, 10, 6))
        out.append(ellipsoid("iris%d" % k, centre + Vector((0, -0.0098, 0)), Vector((0.0056, 0.0032, 0.0056)), IRIS, 8, 4))
        hit, normal, _, _ = bvh.ray_cast(centre + Vector((side * 0.003, 0.03, 0.02)), Vector((0, -1, 0)))
        if hit is None:
            continue
        tilt = Matrix.Rotation(-side * 0.12, 3, "Y")
        out.append(box("brow%d" % k, hit + normal * 0.0012, Vector((0.026, 0.004, 0.0048)), hair_part, facing(normal) @ tilt, 0.0015))
    return out


def head_fit(points, eye_z):
    """The head with its hair: centre (x, y), half-widths across and front to back at brow height, and its crown."""
    band = [p for p in points if abs(p.z - (eye_z + 0.04)) < 0.015]
    cx = (max(p.x for p in band) + min(p.x for p in band)) / 2
    cy = (max(p.y for p in band) + min(p.y for p in band)) / 2
    rx = (max(p.x for p in band) - min(p.x for p in band)) / 2
    ry = (max(p.y for p in band) - min(p.y for p in band)) / 2
    return Vector((cx, cy)), rx, ry, max(p.z for p in points)


def clear_of(verts, points, centre, margin):
    """Pushes each vertex out from `centre` until it clears the points in its direction by `margin`."""
    rel = [p - centre for p in points]
    for v in verts:
        d = v - centre
        n = d.normalized()
        reach = max((q.dot(n) for q in rel if q.length > 1e-6 and q.normalized().dot(n) > 0.975), default=0.0)
        if reach + margin > d.length:
            v += n * (reach + margin - d.length)


def dome(name, part, fit, base, top, grow_by, segments, rings, brim=None, points=()):
    """A crown over the head from `base(t)` (its height round the head) up to `top`, `grow_by` off the hair; `brim`
    (t -> (width, droop)) widens its lower edge into a peak or a brim."""
    c, rx, ry, _ = fit
    verts, faces = [], []
    for i in range(rings + 1):
        phi = (math.pi / 2) * i / rings
        for j in range(segments):
            t = 2 * math.pi * j / segments
            z0 = base(t)
            s = math.cos(phi)
            verts.append(Vector((c.x + (rx + grow_by) * s * math.cos(t), c.y + (ry + grow_by) * s * math.sin(t),
                                 z0 + (top - z0) * math.sin(phi) ** 0.8)))
    if points:
        clear_of(verts, points, Vector((c.x, c.y, base(0.0) - 0.02)), grow_by)
    for i in range(rings):
        a, b = i * segments, (i + 1) * segments
        faces += [(a + j, a + (j + 1) % segments, b + (j + 1) % segments, b + j) for j in range(segments)]
    if brim:
        start = len(verts)
        for j in range(segments):
            t = 2 * math.pi * j / segments
            width, droop = brim(t)
            p = verts[j]
            out = Vector((math.cos(t) * (rx + grow_by + width) / (rx + grow_by), math.sin(t) * (ry + grow_by + width) / (ry + grow_by)))
            verts.append(Vector((c.x + (p.x - c.x) * out.x, c.y + (p.y - c.y) * out.y, p.z - droop)))
        faces += [(j, start + j, start + (j + 1) % segments, (j + 1) % segments) for j in range(segments)]
    return mesh_from(name, verts, faces, part)


def hats(fit, eye_z, detail, points):
    """A cap, a sun hat and a beanie fitted over the hair; the shader shows one of them or none."""
    seg, rings = (14, 4) if detail else (6, 1)
    _, rx, ry, crown = fit
    front = -math.pi / 2  # the face looks along -y
    peak = lambda t: (0.075 * max(0.0, math.cos(t - front)) ** 2, 0.02 * max(0.0, math.cos(t - front)) ** 2)
    cap = dome("cap", CAP, fit, lambda t: eye_z + 0.04 + 0.025 * (1 + math.sin(t)) / 2, crown + 0.012, 0.008, seg, rings, peak, points)
    sun = dome("sunhat", SUNHAT, fit, lambda t: eye_z + 0.05, crown + 0.03, 0.012, seg, rings, lambda t: (0.075, 0.018), points)
    beanie = dome("beanie", BEANIE, fit, lambda t: eye_z + 0.035 - 0.035 * (1 + math.sin(t)) / 2, crown + 0.02, 0.011, seg, rings, None, points)
    return [cap, sun, beanie]


def backpack(body, shoulder_z, detail):
    """A daypack on the upper back with its straps over the shoulders."""
    back = [v.co for v in body.data.vertices if abs(v.co.x) < 0.06 and shoulder_z - 0.3 < v.co.z < shoulder_z - 0.1]
    y = max(p.y for p in back)
    out = [box("pack", Vector((0, y + 0.065, shoulder_z - 0.2)), Vector((0.27, 0.12, 0.36)), PACK, bevel=0.03 if detail else 0.0)]
    top = [v.co for v in body.data.vertices if shoulder_z - 0.05 < v.co.z < shoulder_z + 0.1 and 0.09 < abs(v.co.x) < 0.11]
    for side in (1, -1):
        z = max(p.z for p in top if p.x * side > 0)
        out.append(box("strap", Vector((side * 0.1, 0.0, z + 0.008)), Vector((0.04, 0.2, 0.012)), PACK))
        front = [v.co for v in body.data.vertices if abs(v.co.x - side * 0.1) < 0.02 and shoulder_z - 0.2 < v.co.z < shoulder_z - 0.05]
        fy = min(p.y for p in front)
        out.append(box("strap", Vector((side * 0.1, fy - 0.013, shoulder_z - 0.1)), Vector((0.035, 0.008, 0.22)), PACK))
    return out


def phone(between):
    """A phone held up in both hands, screen to the face."""
    return box("phone", between, Vector((0.072, 0.009, 0.145)), PHONE, bevel=0.003)
