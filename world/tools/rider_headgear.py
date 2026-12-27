# Zephyr World riders' headgear and the shared mesh helpers: a road helmet with straps and wraparound glasses built
# round each MakeHuman head, joined into the body rigged to the head bone. Used by make_rider.py.
import math
from types import SimpleNamespace

import bpy
from mathutils import Vector

def rigid(body, obj, materials):
    """Joins a piece into the body, rigged wholly to the head, with its own materials."""
    for name in materials:
        obj.data.materials.append(bpy.data.materials.get(name) or bpy.data.materials.new(name))
    every = range(len(obj.data.vertices))
    for group in ("head", "body"):
        obj.vertex_groups.new(name=group).add(every, 1.0, "REPLACE")
    for poly in obj.data.polygons:
        poly.use_smooth = True
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()


def mesh_object(name, verts, faces):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def apply_modifiers(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    for m in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def strap(name, points, width, thickness):
    """A flat strap along a smooth path, its broad side facing out from the head (x)."""
    path = []
    for a, b in zip(points, points[1:]):
        for k in range(6):
            path.append(a.lerp(b, k / 6))
    path.append(points[-1])
    verts, faces = [], []
    for i, p in enumerate(path):
        tangent = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        out = Vector((math.copysign(1, p.x) if abs(p.x) > 1e-4 else 0, 0, -1 if abs(p.x) < 0.02 else 0)).normalized()
        across = tangent.cross(out).normalized()
        for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            verts.append(p + across * sx * width / 2 + out * sy * thickness / 2)
    for i in range(len(path) - 1):
        for k in range(4):
            a, b = i * 4 + k, i * 4 + (k + 1) % 4
            faces.append((a, b, b + 4, a + 4))
    return mesh_object(name, verts, faces)


def head_fit(body):
    """The skull's ellipsoid, eyes, ears and chin, and the helmet's rim and shell round them (Blender space, facing -y)."""
    groups = {g.name: g.index for g in body.vertex_groups}

    def members(name):
        return [v.co.copy() for v in body.data.vertices if any(g.group == groups[name] for g in v.groups)]

    eye = sum(members("joint-l-eye") + members("joint-r-eye"), Vector()) / len(members("joint-l-eye") + members("joint-r-eye"))
    head_group, ear_group = groups["head"], groups["ears"]
    skull = [v.co.copy() for v in body.data.vertices
             if any(g.group == head_group and g.weight > 0.5 for g in v.groups)
             and not any(g.group == ear_group for g in v.groups) and v.co.z > eye.z]
    xs, ys, zs = [p.x for p in skull], [p.y for p in skull], [p.z for p in skull]
    cx, cy, cz = eye.x, (min(ys) + max(ys)) / 2, eye.z + 0.005
    rx, ry, rz = (max(xs) - min(xs)) / 2, (max(ys) - min(ys)) / 2, max(zs) - cz
    ears = members("ears")
    ear = {s: sum([p for p in ears if math.copysign(1, p.x - cx) == s], Vector()) /
           max(1, len([p for p in ears if math.copysign(1, p.x - cx) == s])) for s in (-1, 1)}
    front = [v.co.copy() for v in body.data.vertices
             if any(g.group == head_group and g.weight > 0.5 for g in v.groups) and abs(v.co.x - cx) < 0.012 and v.co.y < eye.y]
    chin = min(front, key=lambda p: p.z)

    # Helmet: an ellipsoid shell a foam's depth off the skull, drawn back into a short tail, its rim just above the
    # brows at the front and low over the occiput.
    def rim_height(y):
        v = (y - cy) / ry
        k = min(max((v + 0.4) / 1.3, 0.0), 1.0)
        return eye.z + 0.036 - 0.09 * k * k * (3 - 2 * k)

    def shell_point(theta, phi, grow):
        back = max(math.sin(phi), 0.0)
        return Vector((cx + (rx + grow) * math.sin(theta) * math.cos(phi),
                       cy + 0.006 + (ry + grow + 0.03 * back ** 2) * math.sin(theta) * math.sin(phi),
                       cz + (rz + grow) * math.cos(theta)))

    def inside_helmet(p, margin=0.004):
        """`p` pulled in under the helmet's foam (its inner face 14 mm off the skull, less `margin`) where it's above
        the rim; elsewhere as it is."""
        if p.z <= rim_height(p.y):
            return p
        centre = Vector((cx, cy + 0.006, cz))
        d = p - centre
        back = max(d.y, 0.0) / max(d.length, 1e-6)
        grow = 0.014 - margin
        radii = Vector((rx + grow, ry + grow + 0.03 * back ** 2, rz + grow))
        r = math.sqrt((d.x / radii.x) ** 2 + (d.y / radii.y) ** 2 + (d.z / radii.z) ** 2)
        return p if r <= 1.0 else centre + d / r

    return SimpleNamespace(eye=eye, cx=cx, cy=cy, cz=cz, rx=rx, ry=ry, rz=rz, ear=ear, chin=chin, rim_height=rim_height,
                           shell_point=shell_point, inside_helmet=inside_helmet)


def headgear(body, fit):
    """A road helmet with straps and wraparound glasses fitted to this head: shells built clean around the skull
    and eyes rather than grown from the head's own faces, so their edges and vents are crisp."""
    eye, cx, cy, cz, rx, ry, rz = fit.eye, fit.cx, fit.cy, fit.cz, fit.rx, fit.ry, fit.rz
    ear, chin, rim_height, shell_point = fit.ear, fit.chin, fit.rim_height, fit.shell_point

    n_phi, n_theta = 128, 36
    verts, faces = [], []
    for i in range(n_phi):
        phi = 2 * math.pi * i / n_phi
        theta_cut = math.pi / 2
        for _ in range(8):
            p = shell_point(theta_cut, phi, 0.03)
            theta_cut = math.acos(min(max((rim_height(p.y) - cz) / (rz + 0.03), -1.0), 1.0))
        for j in range(n_theta + 1):
            verts.append(shell_point(theta_cut * max(j, 0.02) / n_theta, phi, 0.03))
    def vent(i, j):
        # Grid-aligned ports: four long ones running front to back over the crown, two more at each side.
        phi = 2 * math.pi * (i + 0.5) / n_phi
        t = (j + 0.5) / n_theta
        lateral = math.cos(phi) * t
        lon = math.sin(phi)
        rows = (0.12 < abs(lateral) < 0.2 or 0.3 < abs(lateral) < 0.38 or 0.48 < abs(lateral) < 0.55)
        return rows and 0.25 < t < 0.85 and (-0.8 < lon < -0.15 or 0.1 < lon < 0.75)
    for i in range(n_phi):
        for j in range(n_theta):
            if vent(i, j):
                continue
            a, b = i * (n_theta + 1) + j, ((i + 1) % n_phi) * (n_theta + 1) + j
            faces.append((a, b, b + 1, a + 1))
    helmet = mesh_object("helmet", verts, faces)
    bpy.ops.object.select_all(action="DESELECT")
    helmet.select_set(True)
    bpy.context.view_layer.objects.active = helmet
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0004)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    solid = helmet.modifiers.new("solid", "SOLIDIFY")
    solid.thickness = 0.016
    solid.offset = -1.0
    solid.use_rim = True
    solid.material_offset_rim = 1
    sub = helmet.modifiers.new("sub", "SUBSURF")
    sub.levels = 1
    rigid_materials = ["kit_helmet", "kit_vent"]
    for name in rigid_materials:
        helmet.data.materials.append(bpy.data.materials.get(name) or bpy.data.materials.new(name))
    apply_modifiers(helmet)
    helmet.data.materials.clear()
    rigid(body, helmet, rigid_materials)

    # Straps: from the rim in front of and behind each ear to a junction under it, then along the jaw to a buckle.
    pieces = []
    for side in (-1, 1):
        e = ear[side]
        out = side * 0.012
        front_anchor = Vector((e.x + out * 0.6, e.y - 0.04, rim_height(e.y - 0.04) - 0.004))
        back_anchor = Vector((e.x + out * 0.4, e.y + 0.035, rim_height(e.y + 0.035) - 0.002))
        junction = Vector((e.x + out, e.y - 0.006, e.z - 0.04))
        jaw = Vector((cx + (e.x - cx) * 0.78 + out, chin.y + 0.045, chin.z + 0.012))
        buckle = Vector((cx + side * 0.012, chin.y + 0.022, chin.z - 0.008))
        pieces.append(strap("strap", [front_anchor, junction], 0.009, 0.0016))
        pieces.append(strap("strap", [back_anchor, junction], 0.009, 0.0016))
        pieces.append(strap("strap", [junction, jaw, buckle], 0.01, 0.0016))
    for piece in pieces:
        rigid(body, piece, ["kit_strap"])

    # Glasses: a wraparound lens on a cylinder round the eyes, notched over the nose, tapering to the temples, with
    # a frame bar along its top and arms back to the ears.
    radius, axis_y, reach = 0.088, eye.y + 0.066, math.radians(68)
    verts, faces = [], []
    cols = 48
    for i in range(cols + 1):
        phi = -reach + 2 * reach * i / cols
        edge = (abs(phi) / reach) ** 2
        bottom = eye.z - 0.026 + 0.018 * math.exp(-(phi / 0.16) ** 2) + 0.012 * edge
        top = eye.z + 0.021 - 0.007 * edge
        x, y = cx + radius * math.sin(phi), axis_y - radius * math.cos(phi)
        for k in range(7):
            z = bottom + (top - bottom) * k / 6
            bulge = 0.004 * math.sin(math.pi * k / 6)
            verts.append(Vector((x + math.sin(phi) * bulge, y - math.cos(phi) * bulge, z)))
    for i in range(cols):
        for k in range(6):
            a, b = i * 7 + k, (i + 1) * 7 + k
            faces.append((a, b, b + 1, a + 1))
    lens = mesh_object("lens", verts, faces)
    solid = lens.modifiers.new("solid", "SOLIDIFY")
    solid.thickness = 0.0025
    apply_modifiers(lens)
    rigid(body, lens, ["kit_lens"])
    bar, arms = [], []
    for i in range(cols + 1):
        phi = -reach + 2 * reach * i / cols
        edge = (abs(phi) / reach) ** 2
        bar.append(Vector((cx + (radius + 0.002) * math.sin(phi), axis_y - (radius + 0.002) * math.cos(phi), eye.z + 0.022 - 0.007 * edge)))
    frame = strap("frame", bar[::4] + [bar[-1]], 0.006, 0.004)
    rigid(body, frame, ["kit_frame"])
    for side in (-1, 1):
        end = bar[-1] if side > 0 else bar[0]
        e = ear[side]
        arm = strap("arm", [end, Vector((e.x + side * 0.006, e.y - 0.01, e.z + 0.03)), Vector((e.x + side * 0.004, e.y + 0.02, e.z + 0.01))],
                    0.006, 0.0025)
        rigid(body, arm, ["kit_frame"])
