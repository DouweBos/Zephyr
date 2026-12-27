"""Grows Zephyr World's trees in Blender and exports them as glTF: bark-textured branch tubes and leaf-spray cards.

    blender -b -P world/tools/make_trees.py

Each species grows a trunk, then branches off branches (spiralling round their parent, drooping with gravity), and
hangs leaf cards on the outer twigs. Leaf normals point out from the crown so it shades as one soft volume. Materials
are named "bark" and "leaves"; Zephyr World assigns its own shaders by those names. Each card's vertex colour carries
how deep in the crown it hangs (red, 1 at the surface), a random pick (green) and how far out from the trunk (blue), for
the shader's shading, colour variation and sway; the bark's, the crown's shade on the limbs.
"""
import math
import pathlib
import random

import bmesh
import bpy
from mathutils import Matrix, Quaternion, Vector

OUT = pathlib.Path(__file__).resolve().parent.parent / "assets/generated/trees"


class Species:
    """Per-level tuples: children, angle, length and start per branching level; droop and up include the trunk."""

    def __init__(self, **kw):
        self.__dict__.update(kw)


SPECIES = {
    # A broad lime or oak by the road: a clear trunk, then a rounded crown of spreading limbs.
    "broadleaf": Species(height=4.2, trunk_radius=0.32, levels=3, children=(9, 7, 6), angle=(52, 45, 40),
                         length=(5.6, 2.6, 1.1), start=(0.45, 0.2, 0.15), droop=(0.0, 0.04, 0.12, 0.2), up=(0.3, 0.25, 0.1, 0.0),
                         leaf_size=(0.75, 1.05), leaf_every=0.22, leaf_levels=(2, 3), crown=(0, 0, 7.5)),
    # A Lombardy poplar: one tall leader with short, steep branches all the way up.
    "poplar": Species(height=19.0, trunk_radius=0.3, levels=2, children=(46, 5), angle=(22, 30),
                      length=(2.6, 0.9), start=(0.12, 0.1), droop=(0.0, 0.0, 0.05), up=(0.6, 0.5, 0.2),
                      leaf_size=(0.65, 0.9), leaf_every=0.2, leaf_levels=(1, 2), crown=(0, 0, 11), taper_children=True),
    # A spruce or fir up the pass: one leader, whorls of near-level branches shortening to a point, needle sprays.
    "conifer": Species(height=13.0, trunk_radius=0.26, levels=2, children=(64, 7), angle=(80, 55),
                       length=(4.0, 1.0), start=(0.1, 0.2), droop=(0.0, 0.16, 0.22), up=(0.7, -0.02, 0.0),
                       leaf_size=(1.0, 1.4), leaf_every=0.28, leaf_levels=(1, 2), crown=(0, 0, 7), cone=True, face_up=0.35,
                       fronds=True, bark_levels=0),
    # Undergrowth: several stems from the ground, leafy throughout.
    "shrub": Species(height=0.0, trunk_radius=0.05, levels=2, children=(7, 5), angle=(40, 45),
                     length=(1.8, 0.8), start=(0.0, 0.2), droop=(0.0, 0.08, 0.15), up=(0.3, 0.3, 0.1),
                     leaf_size=(0.55, 0.8), leaf_every=0.17, leaf_levels=(1, 2), crown=(0, 0, 1.0)),
}


def rotate_towards(v, axis, angle):
    return Quaternion(axis, angle) @ v


def perpendicular(v):
    other = Vector((0, 0, 1)) if abs(v.z) < 0.9 else Vector((1, 0, 0))
    return v.cross(other).normalized()


class Branch:
    def __init__(self, points, radii, level):
        self.points, self.radii, self.level = points, radii, level

    def length(self):
        return sum((self.points[i + 1] - self.points[i]).length for i in range(len(self.points) - 1))

    def at(self, t):
        """Position, direction and radius a fraction t along."""
        total, target = self.length(), t * self.length()
        run = 0.0
        for i in range(len(self.points) - 1):
            seg = (self.points[i + 1] - self.points[i]).length
            if run + seg >= target or i == len(self.points) - 2:
                f = (target - run) / seg if seg > 0 else 0
                p = self.points[i].lerp(self.points[i + 1], min(max(f, 0), 1))
                d = (self.points[i + 1] - self.points[i]).normalized()
                r = self.radii[i] + (self.radii[i + 1] - self.radii[i]) * min(max(f, 0), 1)
                return p, d, r
            run += seg
        return self.points[-1], (self.points[-1] - self.points[-2]).normalized(), self.radii[-1]


def grow(origin, direction, length, radius, level, sp, rng, step=0.35):
    """A branch as a polyline that wanders a little, droops with gravity and leans towards the light."""
    points, radii = [origin.copy()], [radius]
    d = direction.normalized()
    n = max(3, int(length / step))
    for i in range(1, n + 1):
        t = i / n
        wander = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * 0.12
        d = (d + wander + Vector((0, 0, sp.up[level] - sp.droop[level] * t))).normalized()
        points.append(points[-1] + d * (length / n))
        radii.append(radius * (1 - t * 0.85) + 0.004)
    return Branch(points, radii, level)


def tree(sp, seed):
    rng = random.Random(seed)
    branches = []
    if sp.height > 0:
        lean = Vector((rng.uniform(-0.06, 0.06), rng.uniform(-0.06, 0.06), 1)).normalized()
        trunk = grow(Vector((0, 0, -0.3)), lean, sp.height + (sp.length[0] if sp.levels == 2 and sp.children[0] > 20 else 0),
                     sp.trunk_radius, 0, sp, rng, step=0.5)
        # Flare at the foot.
        trunk.radii[0] *= 1.6
        trunk.radii[1] *= 1.25
        branches.append(trunk)
        parents = [trunk]
    else:
        parents = [Branch([Vector((0, 0, -0.1)), Vector((0, 0, 0.05))], [0.06, 0.06], 0)]
    for level in range(1, sp.levels + 1):
        nxt = []
        for parent in parents:
            count = sp.children[level - 1]
            spin = rng.uniform(0, math.tau)
            for k in range(count):
                if parent is parents[0] and sp.height == 0 and level == 1:
                    t = 1.0
                else:
                    t = sp.start[level - 1] + (1 - sp.start[level - 1]) * (k + rng.uniform(0.2, 0.8)) / count
                p, d, r = parent.at(min(t, 0.98))
                spin += math.radians(137.5)
                side = rotate_towards(perpendicular(d), d, spin)
                a = math.radians(sp.angle[level - 1] + rng.uniform(-10, 10))
                cd = (d * math.cos(a) + side * math.sin(a)).normalized()
                scale = 1.0 - 0.55 * t if getattr(sp, "taper_children", False) or level > 1 else 1.0 - 0.3 * t
                if getattr(sp, "cone", False) and level == 1:
                    scale = max(0.06, 1.05 - t)
                length = sp.length[level - 1] * scale * rng.uniform(0.8, 1.2)
                child = grow(p, cd, length, max(r * 0.55, 0.012), level, sp, rng, step=0.25 if level > 1 else 0.35)
                nxt.append(child)
        branches.extend(nxt)
        parents = nxt
    return branches


def tube_mesh(branches, bm, uv_layer, colour, sides_for, max_level):
    for b in branches:
        if b.level > max_level:
            continue
        sides = sides_for(b.level)
        rings = []
        frame = perpendicular((b.points[1] - b.points[0]).normalized())
        along = 0.0
        # Thin limbs keep every other ring: they wander too little for it to show.
        keep = [i for i in range(len(b.points)) if b.level == 0 or i % 2 == 0 or i == len(b.points) - 1]
        for i in keep:
            p = b.points[i]
            d = ((b.points[min(i + 1, len(b.points) - 1)] - b.points[max(i - 1, 0)])).normalized()
            frame = (frame - d * frame.dot(d)).normalized()
            other = d.cross(frame)
            if rings:
                along += (p - b.points[keep[keep.index(i) - 1]]).length
            ring = []
            for s in range(sides + 1):
                a = math.tau * s / sides
                v = bm.verts.new(p + (frame * math.cos(a) + other * math.sin(a)) * b.radii[i])
                ring.append((v, s / sides, along))
            rings.append(ring)
        circumference = math.tau * b.radii[0]
        for i in range(len(rings) - 1):
            for s in range(sides):
                quad = [rings[i][s], rings[i][s + 1], rings[i + 1][s + 1], rings[i + 1][s]]
                f = bm.faces.new([q[0] for q in quad])
                for loop, q in zip(f.loops, quad):
                    loop[uv_layer].uv = (q[1] * max(circumference / 1.4, 0.25), q[2] / 1.4)
                    # Limbs inside the crown are in its shade; only the trunk sees the open sky.
                    loop[colour] = (1.0, 1.0, 1.0, 1.0) if b.level == 0 else (0.4, 0.4, 0.4, 1.0)


def leaf_cards(branches, sp, rng):
    """Cards as (corners, uvs, normal) along the outer twigs."""
    crown = Vector(sp.crown)
    cards = []
    for b in branches:
        if b.level not in sp.leaf_levels:
            continue
        length = b.length()
        n = int(length / sp.leaf_every)
        for k in range(n):
            t = 0.25 + 0.75 * (k + rng.random()) / max(n, 1)
            p, d, _ = b.at(min(t, 1.0))
            size = rng.uniform(*sp.leaf_size)
            out = (p - crown)
            out = out.normalized() if out.length > 0.01 else Vector((0, 0, 1))
            # The card's up runs out along the twig; it faces roughly away from the crown, turned at random.
            up = (d + Vector((rng.uniform(-0.4, 0.4), rng.uniform(-0.4, 0.4), rng.uniform(-0.2, 0.4)))).normalized()
            facing = (out + Vector((rng.uniform(-0.6, 0.6), rng.uniform(-0.6, 0.6), rng.uniform(-0.3, 0.6)))).normalized()
            # Conifer sprays lie flat-ish, needles to the sky.
            facing = (facing + Vector((0, 0, getattr(sp, "face_up", 0.0)))).normalized()
            right = up.cross(facing).normalized()
            if right.length < 0.1:
                continue
            up = facing.cross(right).normalized()
            base = p - up * size * 0.1
            corners = [base - right * size / 2, base + right * size / 2, base + right * size / 2 + up * size,
                       base - right * size / 2 + up * size]
            half = 0.0 if rng.random() < 0.5 else 0.5
            uvs = [(half, 0.0), (half + 0.5, 0.0), (half + 0.5, 1.0), (half, 1.0)]
            # Shade as part of the crown's volume rather than as a flat card.
            normal = (out * 0.75 + facing * 0.25).normalized()
            cards.append((corners, uvs, normal))
    return cards


def frond_cards(branches, sp, rng):
    """A conifer's limbs as whole fronds: two cards along each first-level branch, one lying with it and one turned
    60 degrees about it, so its tiers read from any side and height."""
    crown = Vector(sp.crown)
    cards = []
    for b in branches:
        if b.level != 1 or b.length() < 0.6:
            continue
        start, end = b.points[0], b.points[-1]
        d = (end - start).normalized()
        flat = Vector((0, 0, 1)).cross(d)
        if flat.length < 0.1:
            continue
        flat.normalize()
        length = b.length() * 1.15
        out = (start + end) / 2 - crown
        out = out.normalized() if out.length > 0.01 else Vector((0, 0, 1))
        for turn in (0.0, 60.0):
            right = Quaternion(d, math.radians(turn + rng.uniform(-10, 10))) @ flat
            width = length * rng.uniform(0.55, 0.7)
            base = start - d * length * 0.05
            corners = [base - right * width / 2, base + right * width / 2, base + right * width / 2 + d * length,
                       base - right * width / 2 + d * length]
            half = 0.0 if rng.random() < 0.5 else 0.5
            uvs = [(half, 0.0), (half + 0.5, 0.0), (half + 0.5, 1.0), (half, 1.0)]
            facing = d.cross(right).normalized()
            if facing.z < 0:
                facing = -facing
            cards.append((corners, uvs, (out * 0.6 + facing * 0.4).normalized()))
    return cards


def grow_card(card, scale):
    """A leaf card scaled about its centre."""
    corners, uvs, normal = card
    centre = sum(corners, Vector((0, 0, 0))) / 4
    return [centre + (c - centre) * scale for c in corners], uvs, normal


def card_colours(cards, rng):
    """Per card (depth, pick, reach): depth is how far out it hangs against the outermost cards at its height, reach
    how far out from the trunk against the widest card."""
    centres = [sum(c[0], Vector((0, 0, 0))) / 4 for c in cards]
    radius = [Vector((p.x, p.y)).length for p in centres]
    widest = max(radius, default=1.0) or 1.0
    top = max((p.z for p in centres), default=1.0)
    out = []
    for p, r in zip(centres, radius):
        band = [q for q, pc in zip(radius, centres) if abs(pc.z - p.z) < 1.0]
        depth = min(r / max(max(band), 0.3), 1.0) ** 0.8
        # The crown's top is open to the sky even near the leader.
        depth = max(depth, min(1.0, (p.z - top + 1.5) / 1.5))
        out.append((depth, rng.random(), r / widest, 1.0))
    return out


def build(name, sp, seed, mid=False):
    """The full tree, or with `mid` the same tree for the middle distance: only trunk and limbs, and fewer, bigger
    leaf cards in the same places."""
    rng = random.Random(seed * 31 + 7)
    branches = tree(sp, seed)
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    colour = bm.loops.layers.float_color.new("Col")
    # The finest twigs hide inside the leaf sprays, whose pictures carry their own twigs.
    # A conifer's fronds carry their own stems, so only its trunk is a tube.
    top = min(getattr(sp, "bark_levels", sp.levels - 1), 1 if mid else sp.levels - 1)
    tube_mesh(branches, bm, uv, colour, lambda level: (10, 6, 4, 3)[min(level, 3)], top)
    bark_faces = len(bm.faces)
    cards = leaf_cards(branches, sp, rng)
    if mid:
        thin = random.Random(seed * 53 + 11)
        cards = [grow_card(c, 1.6) for c in cards if thin.random() < 0.26]
    # Fronds stay whole in the mid model: they are already its fewest, biggest cards.
    if getattr(sp, "fronds", False):
        cards = frond_cards(branches, sp, random.Random(seed * 71 + 5)) + cards
    card_normals = []
    for (corners, uvs, normal), rgba in zip(cards, card_colours(cards, random.Random(seed * 17 + 3))):
        verts = [bm.verts.new(c) for c in corners]
        f = bm.faces.new(verts)
        f.material_index = 1
        for loop, u in zip(f.loops, uvs):
            loop[uv].uv = u
            loop[colour] = rgba
        card_normals.append(normal)
    bm.to_mesh(mesh)
    bm.free()
    mesh.color_attributes.active_color = mesh.color_attributes["Col"]
    # Custom normals: bark keeps its smooth ones, leaf cards take the crown's.
    mesh.shade_smooth() if hasattr(mesh, "shade_smooth") else None
    normals = []
    for poly in mesh.polygons:
        if poly.index < bark_faces:
            for li in poly.loop_indices:
                normals.append(None)
        else:
            n = card_normals[poly.index - bark_faces]
            for li in poly.loop_indices:
                normals.append(n)
    mesh.calc_normals_split() if hasattr(mesh, "calc_normals_split") else None
    split = [loop.normal.copy() for loop in mesh.loops]
    final = [normals[i] if normals[i] is not None else split[i] for i in range(len(mesh.loops))]
    mesh.normals_split_custom_set(final)
    for mat_name in ("bark", "leaves"):
        mat = bpy.data.materials.get(mat_name) or bpy.data.materials.new(mat_name)
        mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    print(f"{name}: {len(mesh.polygons)} faces, {len(cards)} leaf cards")
    return obj


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    plan = [("broadleaf", 3), ("poplar", 2), ("shrub", 2), ("conifer", 2)]
    for species, variants in plan:
        for v in range(variants):
            for mid in (False, True):
                name = f"{species}_{v}" + ("_mid" if mid else "")
                bpy.ops.wm.read_factory_settings(use_empty=True)
                obj = build(name, SPECIES[species], seed=v + 1, mid=mid)
                bpy.ops.object.select_all(action="DESELECT")
                obj.select_set(True)
                bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), export_format="GLB", use_selection=True,
                                          export_normals=True, export_materials="EXPORT",
                                          export_vertex_color="ACTIVE")


main()
