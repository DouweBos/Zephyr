"""Grows Zephyr World's trees in Blender and exports them as glTF: bark-textured branch tubes and leaf-spray cards.

    blender -b -P world/tools/make_trees.py [-- oak_0 poplar_1 …]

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
    """Per-level tuples: children, angle, length and start per branching level; droop and up include the trunk.

    `foliage` is how the leaves hang: "twigs" (cards along the outer twigs), "clumps" (cards over round clumps at the
    `clump_level` branches' ends, so the crown reads as full, rounded masses) or "column" (clumps stacked up the leader
    into a Lombardy poplar's spindle, or with `profile="flame"` an Italian cypress's). `leader` metres of trunk carry on
    up through the crown. `taper` is how much of its girth the trunk loses up its length, `limb` a child's girth against
    its parent's where it leaves, `trunk_wander` how crooked the bole grows and `lean` how far it tilts. `squash` draws
    the clumps up toward the highest, flattening the crown's top (a stone pine's parasol); `tip` how sharply a flame's
    top is drawn in; `stems` splits the bole into that many twisted stems from the foot, as an old olive's splits and
    hollows. `dome` raises the crown's middle that many metres over its rim, and `dome_fill` clumps close the middle.
    `buttress` is how far root buttresses swell the foot, `reach` how much longer the limbs grow towards +x (a wood
    edge's or lane bank's tree reaching for the light) and `limb_droop` how far the first limbs arch down towards their
    tips. `prune` cuts away the wood hanging below the crown's foliage (below `lift` over the bole), as an orchard's
    grazed trees are kept. `limb_step` is the metres between the first limbs' rings, longer for a big tree's long,
    straight limbs; `limb_clumps` the fractions along them that carry clumps of their own, a beech's sprays lying along
    its limbs in tiers."""

    defaults = dict(leader=0.0, wander=0.12, foliage="twigs", clump_level=2, clump_radius=(1.5, 2.0), clump_flat=1.0,
                    clump_cards=11.0, clump_low=-0.75, twig_levels=(), fronds=False, cone=False, face_up=0.0,
                    taper_children=False, flare=1.6, mid_keep=0.26, clump_gap=0.82, clump_inner=1.6, whorl=0, mid_bark=2,
                    hollow=0.0, holes=0.0, lift=0.0, lobes=0, spacing=0.0, grow=1.0, hang_from=0.2, profile="spindle",
                    taper=0.85, limb=0.55, trunk_wander=0.12, squash=1.0, tip=0.85, stems=1, dome=0.0, dome_fill=0,
                    lean=0.06, buttress=0.0, reach=0.0, limb_droop=0.0, prune=False, limb_step=0.35, limb_clumps=())

    def __init__(self, **kw):
        self.__dict__.update(Species.defaults)
        self.__dict__.update(kw)


SPECIES = {
    # An English oak in the hedgerows and woods: a short stout bole, wide crooked limbs and a broad, lumpy crown.
    "oak": Species(height=3.6, trunk_radius=0.44, levels=3, children=(6, 5, 4), angle=(62, 48, 42),
                   length=(6.2, 2.8, 1.2), start=(0.62, 0.25, 0.2), droop=(0.0, 0.05, 0.08, 0.12), up=(0.3, 0.14, 0.12, 0.02),
                   wander=0.24, leaf_size=(1.25, 1.65), leaf_every=0.22, leaf_levels=(2, 3), crown=(0, 0, 6.5),
                   foliage="clumps", clump_level=2, clump_radius=(1.5, 2.0), clump_cards=26.0, clump_inner=9.0, clump_gap=1.0,
                   hollow=0.35, spacing=0.64, grow=1.1, holes=0.08, lobes=3, lift=0.3),
    # A beech: a tall smooth grey bole and a dense, high dome.
    "beech": Species(height=3.8, trunk_radius=0.34, levels=3, children=(8, 5, 4), angle=(50, 42, 35),
                     length=(6.8, 2.8, 1.1), start=(0.5, 0.25, 0.2), droop=(0.0, 0.03, 0.1, 0.18), up=(0.35, 0.3, 0.12, 0.0),
                     leaf_size=(1.25, 1.65), leaf_every=0.22, leaf_levels=(2, 3), crown=(0, 0, 8.0),
                     foliage="clumps", clump_level=2, clump_radius=(1.95, 2.5), clump_cards=19.0, clump_inner=9.0, clump_gap=0.85,
                     hollow=0.35, spacing=0.6, grow=1.1, holes=0.08, lobes=2, lift=0.5),
    # A lime by the road or in a town square: its leader runs up through a tall, even ovoid crown.
    "lime": Species(height=2.6, leader=8.4, trunk_radius=0.32, levels=3, children=(14, 5, 3), angle=(55, 42, 35),
                    length=(4.4, 2.0, 0.9), start=(0.3, 0.25, 0.2), droop=(0.0, 0.05, 0.12, 0.2), up=(0.5, 0.2, 0.1, 0.0),
                    leaf_size=(1.2, 1.55), leaf_every=0.22, leaf_levels=(2, 3), crown=(0, 0, 7.0), taper_children=True,
                    foliage="clumps", clump_level=2, clump_radius=(1.5, 1.95), clump_cards=20.0, clump_inner=9.0, clump_gap=0.85,
                    hollow=0.35, spacing=0.68, grow=1.1, holes=0.08, lobes=2, lift=0.5),
    # A silver birch on the heath and by water: a slim pale leader, drooping twigs, an airy, light crown.
    "birch": Species(height=3.0, leader=8.0, trunk_radius=0.2, levels=2, children=(18, 5), angle=(48, 45),
                     length=(3.2, 1.4), start=(0.3, 0.2), droop=(0.0, 0.12, 0.45), up=(0.6, 0.15, 0.0),
                     leaf_size=(0.95, 1.25), leaf_every=0.2, leaf_levels=(1, 2), crown=(0, 0, 7.5), taper_children=True,
                     foliage="clumps", clump_level=2, clump_radius=(0.7, 1.0), clump_cards=14.0, flare=1.3,
                     hollow=0.25, spacing=0.8, grow=1.0, holes=0.2, lobes=1, lift=0.5,
                     twig_levels=(2,), hang_from=0.55),
    # A weeping willow by water: a short thick trunk, arching limbs and curtains of hanging shoots.
    "willow": Species(height=2.4, trunk_radius=0.45, levels=2, children=(7, 9), angle=(52, 35),
                      length=(4.6, 3.4), start=(0.6, 0.15), droop=(0.0, 0.1, 1.1), up=(0.25, 0.45, 0.0),
                      wander=0.08, leaf_size=(1.0, 1.3), leaf_every=0.09, leaf_levels=(2,), crown=(0, 0, 5.0),
                      foliage="clumps", clump_level=1, clump_radius=(1.5, 1.9), clump_cards=22.0, clump_low=-0.2,
                      twig_levels=(2,)),
    # An apple tree in the farms' orchards: a short trunk and a low, wide, rounded head.
    "apple": Species(height=1.7, trunk_radius=0.17, levels=3, children=(5, 4, 4), angle=(46, 40, 36),
                     length=(2.6, 1.4, 0.7), start=(0.75, 0.25, 0.2), droop=(0.0, 0.04, 0.1, 0.15), up=(0.3, 0.15, 0.05, 0.0),
                     wander=0.2, leaf_size=(0.9, 1.15), leaf_every=0.2, leaf_levels=(2, 3), crown=(0, 0, 3.0),
                     foliage="clumps", clump_level=2, clump_radius=(0.85, 1.1), clump_cards=30.0, flare=1.3, clump_inner=9.0, clump_gap=1.0),
    # A Limburg hoogstam apple in a grazed orchard: a clear, leaning 2 m stem, a few gnarled scaffold limbs from one
    # crown point, arching out and down into a wide, open, flattened dome with sky through its middle.
    "hoogstam_apple": Species(height=2.5, trunk_radius=0.2, levels=4, children=(5, 4, 4, 3), angle=(60, 44, 40, 38),
                              length=(4.6, 2.3, 1.1, 0.45), start=(0.86, 0.2, 0.2, 0.3), droop=(0.0, 0.1, 0.12, 0.1, 0.06),
                              up=(0.2, 0.16, 0.08, 0.04, 0.02), wander=0.3, lean=0.16, taper=0.4, flare=1.35,
                              limb_droop=0.12, crown=(0, 0, 4.4), leaf_size=(0.9, 1.15),
                              foliage="clumps", clump_level=3, clump_radius=(0.65, 0.85), clump_cards=30.0, clump_inner=9.0, clump_low=-0.45,
                              clump_gap=1.0, clump_flat=0.8, hollow=0.45, spacing=0.0, grow=1.0, holes=0.12, lobes=1, lift=0.3, prune=True, mid_keep=0.34),
    # A hoogstam pear: the same clear stem, then a leader up through a tall, narrow, upswept pyramid-oval crown.
    "hoogstam_pear": Species(height=2.6, leader=6.4, trunk_radius=0.25, levels=3, children=(12, 5, 4), angle=(56, 40, 34),
                             length=(6.0, 2.0, 0.8), start=(0.24, 0.2, 0.25), droop=(0.0, 0.08, 0.12, 0.14), up=(0.45, 0.2, 0.1, 0.02),
                             wander=0.22, lean=0.05, taper=0.8, flare=1.4, taper_children=True, crown=(0, 0, 6.0),
                             leaf_size=(0.85, 1.1), foliage="clumps", clump_level=2, clump_radius=(0.8, 1.0), clump_cards=30.0,
                             clump_inner=9.0, clump_gap=1.0, hollow=0.3, spacing=0.0, grow=1.0, holes=0.15, lobes=1, lift=0.2, mid_keep=0.32,
                             prune=True),
    # A mature beech at a wood's edge or on a sunken lane's bank: a straight smooth bole on buttressed roots, great
    # near-level limbs reaching out over the open side (+x), and a dense crown of flat sprays in tiers.
    "beech_edge": Species(height=5.0, leader=11.0, trunk_radius=0.62, levels=2, children=(12, 6), angle=(70, 50),
                          length=(9.5, 3.6), start=(0.3, 0.1), droop=(0.0, 0.04, 0.1), up=(0.32, 0.04, 0.06),
                          wander=0.17, lean=0.02, taper=0.75, flare=1.5, buttress=0.9, reach=0.35, limb_droop=0.12,
                          taper_children=True, crown=(0, 0, 12.0), leaf_size=(1.3, 1.7), foliage="clumps", clump_level=2,
                          clump_radius=(2.0, 2.5), clump_flat=0.5, clump_cards=8.0, clump_inner=2.5, clump_gap=0.9, face_up=0.3, limb_clumps=(0.45, 0.7),
                          mid_bark=1, mid_keep=0.34, limb_step=0.6, hollow=0.3, spacing=0.42, grow=1.1, holes=0.03, lobes=2, lift=-1.0),
    # A Lombardy poplar: one tall leader in a dense, lobed spindle of short, steep shoots that hides it to the foot.
    "poplar": Species(height=1.2, leader=18.0, trunk_radius=0.3, levels=1, children=(54,), angle=(24,),
                      length=(2.2,), start=(0.04,), droop=(0.0, 0.0), up=(0.6, 0.6), wander=0.06,
                      leaf_size=(1.05, 1.35), leaf_every=0.2, leaf_levels=(1,), crown=(0, 0, 9.0), taper_children=True,
                      foliage="column", clump_radius=(1.25, 1.55), clump_cards=28.0, mid_keep=0.3, bark_levels=0),
    # A spruce up the pass: one leader, whorls of near-level branches shortening to a point, needle sprays.
    "conifer": Species(height=13.0, leader=4.0, trunk_radius=0.26, levels=2, children=(64, 7), angle=(80, 55),
                       length=(5.4, 1.1), start=(0.1, 0.2), droop=(0.0, 0.1, 0.2), up=(0.7, 0.02, 0.0),
                       leaf_size=(1.0, 1.4), leaf_every=0.28, leaf_levels=(1, 2), crown=(0, 0, 7), cone=True, face_up=0.35,
                       fronds=True, bark_levels=1, mid_bark=0, whorl=5),
    # A silver fir: denser, more level tiers than the spruce, a broader cone with a blunter top.
    "fir": Species(height=10.0, leader=4.5, trunk_radius=0.3, levels=2, children=(80, 7), angle=(84, 55),
                   length=(5.6, 1.1), start=(0.08, 0.2), droop=(0.0, 0.06, 0.12), up=(0.7, 0.04, 0.02),
                   leaf_size=(1.2, 1.6), leaf_every=0.34, leaf_levels=(1, 2), crown=(0, 0, 6), cone=True, face_up=0.45,
                   fronds=True, bark_levels=1, mid_bark=0, whorl=6),
    # A Scots pine: a long bare orange bole and a flat, ragged crown of needle clumps.
    "pine": Species(height=7.5, leader=3.0, trunk_radius=0.36, levels=2, children=(12, 6), angle=(74, 45),
                    length=(4.8, 1.9), start=(0.66, 0.3), droop=(0.0, 0.14, 0.12), up=(0.5, 0.12, 0.08), wander=0.26,
                    leaf_size=(1.25, 1.6), leaf_every=0.28, leaf_levels=(1, 2), crown=(0, 0, 11), face_up=0.3,
                    foliage="clumps", clump_level=2, clump_radius=(1.0, 1.35), clump_flat=0.45, clump_cards=24.0, clump_inner=9.0, clump_gap=1.0,
                    clump_low=-0.5, flare=1.4),
    # The climates' species (spec/composites/aeolia-climates.md), drawn only where a climate names them.
    # An olive in a grove: a short gnarled bole forking low into three or four leaning scaffold limbs, an open crown
    # wider than tall of small silver-green masses with sky between.
    "olive": Species(height=1.3, trunk_radius=0.5, taper=0.35, limb=0.8, trunk_wander=0.3, stems=3, levels=3, children=(5, 4, 5),
                     angle=(36, 42, 44), length=(2.8, 1.8, 0.9), start=(0.92, 0.3, 0.25), droop=(0.0, 0.02, 0.08, 0.12),
                     up=(0.2, 0.22, 0.1, 0.04), wander=0.3, leaf_size=(0.42, 0.58), leaf_every=0.2, leaf_levels=(2, 3),
                     crown=(0, 0, 3.4), flare=1.4, foliage="clumps", clump_level=3, clump_radius=(0.55, 0.78),
                     clump_flat=0.78, clump_cards=90.0, clump_inner=9.0, clump_gap=1.0, hollow=0.5, spacing=0.58, grow=1.1,
                     holes=0.18, lobes=2, lift=0.9, bark_levels=2),
    # An Italian cypress: a dark, dense flame, widest low down and drawn to a sharp point, its shoots hugging the leader.
    "cypress": Species(height=0.8, leader=17.0, trunk_radius=0.26, levels=1, children=(84,), angle=(12,),
                       length=(1.8,), start=(0.03,), droop=(0.0, 0.0), up=(0.6, 0.6), wander=0.02,
                       leaf_size=(0.85, 1.1), leaf_every=0.2, leaf_levels=(1,), crown=(0, 0, 8.0), taper_children=True,
                       foliage="column", profile="flame", tip=1.3, clump_radius=(1.02, 1.12), clump_cards=46.0,
                       mid_keep=0.45, bark_levels=0),
    # A stone pine: a stout bole forking about halfway up into a few thick upswept limbs under a dense, flat-topped
    # parasol of needle tufts about as wide as the tree is tall, its underside flat and dark.
    "stone_pine": Species(height=5.8, leader=0.2, trunk_radius=0.44, taper=0.32, limb=0.78, trunk_wander=0.14, levels=3,
                          children=(5, 4, 6), angle=(42, 62, 62), length=(5.2, 5.8, 2.2), start=(0.94, 0.45, 0.3),
                          droop=(0.0, 0.0, 0.08, 0.16), up=(0.42, 0.26, 0.06, 0.0), wander=0.1, leaf_size=(1.15, 1.45),
                          leaf_every=0.28, leaf_levels=(2, 3), crown=(0, 0, 9.5), face_up=0.65, foliage="clumps",
                          clump_level=3, clump_radius=(1.6, 2.0), clump_flat=0.56, clump_low=-0.6, clump_cards=34.0,
                          clump_inner=9.0, clump_gap=1.0, spacing=0.32, grow=1.2, holes=0.0, lobes=1, lift=1.5,
                          squash=0.36, dome=2.0, dome_fill=10, flare=1.5, bark_levels=2),
    # Maquis and garrigue: a low, dense, rounded cushion of small dark evergreen leaves (mastic, kermes oak, myrtle),
    # many stems from the ground hidden under it.
    "maquis": Species(height=0.0, trunk_radius=0.05, levels=2, children=(9, 5), angle=(64, 45), length=(1.15, 0.55),
                      start=(0.0, 0.3), droop=(0.0, 0.05, 0.1), up=(0.12, 0.2, 0.1), leaf_size=(0.36, 0.5),
                      leaf_every=0.17, leaf_levels=(1, 2), crown=(0, 0, 0.6), foliage="clumps", clump_level=2,
                      clump_radius=(0.36, 0.5), clump_flat=0.8, clump_cards=110.0, clump_low=-0.65, bark_levels=1),
    # Undergrowth: several stems from the ground, leafy throughout.
    "shrub": Species(height=0.0, trunk_radius=0.05, levels=2, children=(7, 5), angle=(40, 45),
                     length=(1.8, 0.8), start=(0.0, 0.2), droop=(0.0, 0.08, 0.15), up=(0.3, 0.3, 0.1),
                     leaf_size=(0.55, 0.8), leaf_every=0.17, leaf_levels=(1, 2), crown=(0, 0, 1.0)),
}

# Each model the world loads: its file stem, species and seed. Keep in step with the ride engine's
# `dressing/trees.rs` SPECIES, which gives each its colours, height and habitat.
PLAN = [
    ("oak_0", "oak", 3), ("oak_1", "oak", 2), ("beech_0", "beech", 1), ("beech_1", "beech", 2), ("lime_0", "lime", 1),
    ("birch_0", "birch", 1), ("willow_0", "willow", 1), ("apple_0", "apple", 1),
    ("hoogstam_apple_0", "hoogstam_apple", 1), ("hoogstam_pear_0", "hoogstam_pear", 1), ("beech_2", "beech_edge", 1),
    ("poplar_0", "poplar", 1), ("poplar_1", "poplar", 2),
    ("shrub_0", "shrub", 1), ("shrub_1", "shrub", 2),
    ("conifer_0", "conifer", 1), ("conifer_1", "conifer", 2), ("fir_0", "fir", 1), ("pine_0", "pine", 1),
    ("olive_0", "olive", 7), ("olive_1", "olive", 4), ("cypress_0", "cypress", 1), ("stone_pine_0", "stone_pine", 1), ("stone_pine_1", "stone_pine", 5),
    ("maquis_0", "maquis", 1),
]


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
    """A branch as a polyline that wanders (crooked by `wander`), droops with gravity and leans towards the light."""
    points, radii = [origin.copy()], [radius]
    d = direction.normalized()
    n = max(3, int(length / step))
    taper = sp.taper if level == 0 else 0.85
    for i in range(1, n + 1):
        t = i / n
        wander = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * (sp.wander if level > 0 else sp.trunk_wander)
        sag = sp.droop[level] * t + (sp.limb_droop * t * t if level == 1 else 0.0)
        d = (d + wander + Vector((0, 0, sp.up[level] - sag))).normalized()
        points.append(points[-1] + d * (length / n))
        radii.append(radius * (1 - t * taper) + 0.004)
    return Branch(points, radii, level)


def tree(sp, seed):
    rng = random.Random(seed)
    branches = []
    if sp.height + sp.leader > 0:
        lean = Vector((rng.uniform(-sp.lean, sp.lean), rng.uniform(-sp.lean, sp.lean), 1)).normalized()
        parents = []
        spin = rng.uniform(0, math.tau)
        for k in range(sp.stems):
            a = spin + k * math.tau / sp.stems + rng.uniform(-0.3, 0.3)
            out = Vector((math.cos(a), math.sin(a), 0))
            if sp.stems == 1:
                origin, d, radius = Vector((0, 0, -0.3)), lean, sp.trunk_radius
            else:
                # Stems stand apart at the foot and lean out, twisting round each other as they rise.
                origin = Vector((0, 0, -0.3)) + out * sp.trunk_radius * 0.55
                d = (lean + out * rng.uniform(0.18, 0.32)).normalized()
                radius = sp.trunk_radius * rng.uniform(0.55, 0.68)
            trunk = grow(origin, d, (sp.height + sp.leader) * (1 if k == 0 else rng.uniform(0.8, 1.05)), radius, 0, sp, rng, step=0.3 if sp.stems > 1 else 0.5)
            # Flare at the foot.
            trunk.radii[0] *= sp.flare
            trunk.radii[1] *= 1 + (sp.flare - 1) * 0.4
            branches.append(trunk)
            parents.append(trunk)
    else:
        parents = [Branch([Vector((0, 0, -0.1)), Vector((0, 0, 0.05))], [0.06, 0.06], 0)]
    for level in range(1, sp.levels + 1):
        nxt = []
        for parent in parents:
            count = sp.children[level - 1] if level > 1 or sp.stems == 1 else max(1, round(sp.children[0] / sp.stems + 0.4))
            spin = rng.uniform(0, math.tau)
            for k in range(count):
                if parent is parents[0] and sp.height + sp.leader == 0 and level == 1:
                    t = 1.0
                elif sp.whorl and level == 1:
                    # A conifer's limbs come in whorls, one tier a year, with bare leader between.
                    tiers = math.ceil(count / sp.whorl)
                    t = sp.start[0] + (1 - sp.start[0]) * (k // sp.whorl + 0.5 + rng.uniform(-0.08, 0.08)) / tiers
                else:
                    t = sp.start[level - 1] + (1 - sp.start[level - 1]) * (k + rng.uniform(0.2, 0.8)) / count
                p, d, r = parent.at(min(t, 0.98))
                if sp.whorl and level == 1:
                    spin = (k // sp.whorl) * 0.7 + (k % sp.whorl) / sp.whorl * math.tau + rng.uniform(-0.25, 0.25)
                else:
                    spin += math.radians(137.5)
                side = rotate_towards(perpendicular(d), d, spin)
                a = math.radians(sp.angle[level - 1] + rng.uniform(-10, 10))
                cd = (d * math.cos(a) + side * math.sin(a)).normalized()
                scale = 1.0 - 0.55 * t if sp.taper_children or level > 1 else 1.0 - 0.3 * t
                if sp.foliage == "column" and level == 1:
                    scale = spread(sp, t)
                if sp.cone and level == 1:
                    scale = max(0.06, 1.05 - t)
                length = sp.length[level - 1] * scale * rng.uniform(0.8, 1.2)
                if sp.reach and level == 1:
                    flat = Vector((cd.x, cd.y, 0))
                    toward = flat.normalized().x if flat.length > 0.01 else 0.0
                    length *= 1 + sp.reach * toward
                    cd = (cd + Vector((sp.reach * 0.5, 0, 0))).normalized()
                child = grow(p, cd, length, max(r * sp.limb, 0.012), level, sp, rng, step=0.25 if level > 1 else sp.limb_step)
                child.parent = parent
                nxt.append(child)
        branches.extend(nxt)
        parents = nxt
    if sp.prune:
        cut = branches[0].at(min(sp.height / branches[0].length(), 1.0))[0].z + sp.lift
        dropped = set()
        for b in branches:
            if b.level >= 2 and (id(b.parent) in dropped or b.points[0].z < cut or b.points[-1].z < cut - 0.3):
                dropped.add(id(b))
        branches = [b for b in branches if id(b) not in dropped]
    return branches


def tube_mesh(branches, bm, uv_layer, colour, sides_for, max_level, sp):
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
            # Root buttresses: lobes swelling the bole's foot, fading out by 1.6 m up.
            swell = max(0.0, 1 - (p.z + 0.3) / 1.9) ** 2 * sp.buttress if b.level == 0 else 0.0
            for s in range(sides + 1):
                a = math.tau * s / sides
                r = b.radii[i] * (1 + swell * (0.5 + 0.5 * math.cos(5 * a + 0.7)) ** 1.5)
                v = bm.verts.new(p + (frame * math.cos(a) + other * math.sin(a)) * r)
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
            facing = (facing + Vector((0, 0, sp.face_up))).normalized()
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


def column_profile(t):
    """A Lombardy poplar's spindle, its radius against the widest a fraction t up the leader: full a quarter of the way
    up, drawn to a point at the top."""
    return math.sqrt(min(t / 0.12, 1.0)) * max(1.0 - t ** 2.2, 0.0) ** 0.7


def flame_profile(t, tip=0.85):
    """An Italian cypress's flame: full a tenth of the way up, then drawn in steadily to a sharp point."""
    return math.sqrt(min(t / 0.1, 1.0)) * max(1.0 - t, 0.0) ** tip


def spread(sp, t):
    """A column's width a fraction t up its leader against its width a third of the way up."""
    if sp.profile == "flame":
        return flame_profile(t, sp.tip) / flame_profile(0.3, sp.tip)
    return column_profile(t) / column_profile(0.3)


def clumps(branches, sp, rng):
    """Round clumps of leaves as (centre, radii): at the ends of the `clump_level` branches and part way along them, or
    for a column stacked up the leader, wide as its spindle."""
    out = []
    if sp.foliage == "column":
        trunk = branches[0]
        for b in branches:
            if b.level == 1:
                t = (b.points[0].z + 0.3) / trunk.length()
                floor = 0.55 if sp.profile == "spindle" else 0.2
                r = rng.uniform(*sp.clump_radius) * (floor + (1 - floor) * spread(sp, t))
                out.append((b.at(0.75)[0], Vector((r, r, r * 1.25))))
        # The leader itself is wrapped all the way up, so no bare pole shows between the shoots.
        z = 1.4
        while z < trunk.length() - (0.8 if sp.profile == "spindle" else 0.35):
            p, _, _ = trunk.at(z / trunk.length())
            t = z / trunk.length()
            r = sp.clump_radius[1] * max(0.35 if sp.profile == "spindle" else 0.12, spread(sp, t)) * 0.95
            out.append((p, Vector((r, r, r * 1.3))))
            z += 1.1
        return out
    for b in branches:
        if b.level == 1 and sp.clump_level > 1:
            for t in sp.limb_clumps:
                r = rng.uniform(*sp.clump_radius) * 0.8 * sp.clump_gap
                out.append((b.at(t)[0], Vector((r, r, r * sp.clump_flat))))
        if b.level != sp.clump_level:
            continue
        for t in ((1.0,) if b.length() < sp.clump_inner else (0.55, 1.0)):
            p, _, _ = b.at(t)
            r = rng.uniform(*sp.clump_radius) * (0.8 if t < 1 else 1.0) * sp.clump_gap
            out.append((p, Vector((r, r, r * sp.clump_flat))))
    return open_crown(out, branches, sp, rng) if sp.hollow or sp.holes or sp.lift or sp.lobes or sp.spacing else out


def open_crown(found, branches, sp, rng):
    """Opens a crown of clumps into a few big, separate masses: hollow inside, clear of the bole, spaced so gaps open
    between them (each grown to cover what its dropped neighbours did), the odd one left out and some broken into
    lobes, so sky and limbs show through and the outline is ragged rather than a ball."""
    lo = Vector((min(c.x for c, _ in found), min(c.y for c, _ in found), min(c.z for c, _ in found)))
    hi = Vector((max(c.x for c, _ in found), max(c.y for c, _ in found), max(c.z for c, _ in found)))
    mid, half = (lo + hi) / 2, (hi - lo) / 2
    bole = branches[0].at(min(sp.height / max(branches[0].length(), 0.01), 1.0))[0].z if sp.height + sp.leader > 0 else 0.0
    kept = []
    for c, r in sorted(found, key=lambda f: -((f[0] - mid).length) + rng.uniform(-1.0, 1.0)):
        q = c - mid
        inside = math.sqrt(sum((q[i] / max(half[i], 0.5)) ** 2 for i in range(3)))
        if inside < sp.hollow or c.z < bole + sp.lift:
            continue
        r = r * sp.grow
        if any((c - c2).length < (r.x + r2.x) * sp.spacing for c2, r2 in kept):
            continue
        if kept and rng.random() < sp.holes and c.z < hi.z - half.z * 0.3:
            continue
        kept.append((c, r))
    if sp.squash < 1.0:
        top = max(c.z for c, _ in kept)
        kept = [(Vector((c.x, c.y, top - (top - c.z) * sp.squash)), r) for c, r in kept]
    if sp.dome:
        # A parasol's dome: its middle rises over the rim, and fill clumps close it so no sky shows through the middle.
        rim = max(math.hypot(c.x - mid.x, c.y - mid.y) for c, _ in kept) or 1.0
        top = max(c.z for c, _ in kept)
        kept = [(c + Vector((0, 0, sp.dome * (1 - (math.hypot(c.x - mid.x, c.y - mid.y) / rim) ** 2))), r) for c, r in kept]
        size = sum((r for _, r in kept), Vector()) / len(kept)
        for k in range(sp.dome_fill):
            a, d = k * 2.39996, rim * 0.62 * math.sqrt((k + 0.5) / sp.dome_fill)
            x, y = mid.x + math.cos(a) * d, mid.y + math.sin(a) * d
            z = top - size.z * 0.3 + sp.dome * (1 - (d / rim) ** 2)
            kept.append((Vector((x, y, z)), size * rng.uniform(0.9, 1.1)))
    out = []
    for c, r in kept:
        out.append((c, r))
        # Lobes push out and up from the crown's middle, so a mass's edge is a cluster of smaller domes.
        away = (c - mid)
        away = away.normalized() if away.length > 0.01 else Vector((0, 0, 1))
        for _ in range(sp.lobes if rng.random() < 0.7 else 0):
            d = (away + Vector((rng.uniform(-0.9, 0.9), rng.uniform(-0.9, 0.9), rng.uniform(-0.1, 1.0)))).normalized()
            out.append((c + Vector((d.x * r.x, d.y * r.y, d.z * r.z)) * rng.uniform(0.7, 0.95), r * rng.uniform(0.42, 0.6)))
    return out


def clump_cards(branches, sp, rng):
    """Cards over each clump's surface facing out from it, the crown's whole hull covered evenly: the points that would
    sit buried inside a neighbouring clump are left out."""
    crown = Vector(sp.crown)
    found = clumps(branches, sp, rng)
    cards = []
    for k, (centre, radii) in enumerate(found):
        area = 4 * math.pi * ((radii.x * radii.y + radii.x * radii.z + radii.y * radii.z) / 3)
        n = max(6, int(area / 12.6 * sp.clump_cards))
        spin = rng.uniform(0, math.tau)
        for i in range(n):
            y = 1 - (1 - sp.clump_low) * (i + 0.5) / n
            ring = math.sqrt(max(0.0, 1 - y * y))
            a = spin + i * 2.39996
            d = Vector((math.cos(a) * ring, math.sin(a) * ring, y))
            depth = rng.uniform(0.72, 1.0)
            p = centre + Vector((d.x * radii.x, d.y * radii.y, d.z * radii.z)) * depth
            buried = any(((p - c2).x / r2.x) ** 2 + ((p - c2).y / r2.y) ** 2 + ((p - c2).z / r2.z) ** 2 < 0.55
                         for j, (c2, r2) in enumerate(found) if j != k)
            if buried:
                continue
            size = rng.uniform(*sp.leaf_size)
            out = (p - crown)
            out = out.normalized() if out.length > 0.01 else Vector((0, 0, 1))
            facing = (d + Vector((rng.uniform(-0.35, 0.35), rng.uniform(-0.35, 0.35), rng.uniform(-0.2, 0.35) + sp.face_up))).normalized()
            up = (Vector((0, 0, 1)) * 0.75 + d * 0.25 + Vector((rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3), 0))).normalized()
            right = up.cross(facing)
            if right.length < 0.1:
                right = perpendicular(facing)
            right.normalize()
            up = facing.cross(right).normalized()
            base = p - up * size * 0.5
            corners = [base - right * size / 2, base + right * size / 2, base + right * size / 2 + up * size,
                       base - right * size / 2 + up * size]
            half = 0.0 if rng.random() < 0.5 else 0.5
            uvs = [(half, 0.0), (half + 0.5, 0.0), (half + 0.5, 1.0), (half, 1.0)]
            # Each clump shades as its own ball, so the crown breaks into lit masses with shade between them; with an
            # open crown its underside and the side facing in sit in the hollows' shade.
            lit = None
            if sp.hollow or sp.lobes:
                toward = d.z * 0.55 + d.dot(out) * 0.45
                lit = 0.2 + 0.8 * min(max((toward + 0.45) / 1.2, 0.0), 1.0) ** 1.3
            cards.append((corners, uvs, (out * 0.35 + d * 0.65).normalized(), lit))
    return cards


def hanging_cards(branches, sp, rng):
    """A weeping willow's curtains: cards hung down along its drooping shoots, each turned to face out from the crown."""
    crown = Vector(sp.crown)
    cards = []
    for b in branches:
        if b.level not in sp.twig_levels:
            continue
        n = int(b.length() / sp.leaf_every)
        for k in range(n):
            t = sp.hang_from + (1 - sp.hang_from) * (k + rng.random()) / max(n, 1)
            p, _, _ = b.at(min(t, 1.0))
            size = rng.uniform(*sp.leaf_size)
            out = p - crown
            out = Vector((out.x, out.y, 0)).normalized() if Vector((out.x, out.y)).length > 0.01 else Vector((1, 0, 0))
            facing = (out + Vector((rng.uniform(-0.5, 0.5), rng.uniform(-0.5, 0.5), rng.uniform(-0.1, 0.2)))).normalized()
            up = Vector((0, 0, 1))
            right = up.cross(facing).normalized()
            up = facing.cross(right).normalized()
            base = p - up * size * 0.85
            corners = [base - right * size * 0.35, base + right * size * 0.35, base + right * size * 0.35 + up * size * 1.3,
                       base - right * size * 0.35 + up * size * 1.3]
            half = 0.0 if rng.random() < 0.5 else 0.5
            uvs = [(half, 0.0), (half + 0.5, 0.0), (half + 0.5, 1.0), (half, 1.0)]
            cards.append((corners, uvs, (out * 0.7 + facing * 0.3).normalized()))
    return cards


def grow_card(card, scale):
    """A leaf card scaled about its centre."""
    corners, uvs, normal = card[:3]
    centre = sum(corners, Vector((0, 0, 0))) / 4
    return ([centre + (c - centre) * scale for c in corners], uvs, normal) + tuple(card[3:])


def card_colours(cards, rng):
    """Per card (depth, pick, reach): depth is how far out it hangs against the outermost cards at its height (or the
    card's own light, where it carries one), reach how far out from the trunk against the widest card."""
    centres = [sum(c[0], Vector((0, 0, 0))) / 4 for c in cards]
    radius = [Vector((p.x, p.y)).length for p in centres]
    widest = max(radius, default=1.0) or 1.0
    top = max((p.z for p in centres), default=1.0)
    out = []
    for card, p, r in zip(cards, centres, radius):
        band = [q for q, pc in zip(radius, centres) if abs(pc.z - p.z) < 1.0]
        depth = min(r / max(max(band), 0.3), 1.0) ** 0.8
        # The crown's top is open to the sky even near the leader.
        depth = max(depth, min(1.0, (p.z - top + 1.5) / 1.5))
        if len(card) > 3 and card[3] is not None:
            depth = card[3]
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
    # Near, every limb down to the twigs shows through the gaps between clumps; mid keeps the limbs, not the twigs.
    top = min(getattr(sp, "bark_levels", sp.levels), min(sp.mid_bark, sp.levels - 1) if mid else sp.levels)
    # A conifer's many limbs are thin enough to read as three-sided.
    tube_mesh(branches, bm, uv, colour, lambda level: 3 if sp.cone and level else (14 if sp.buttress else 10, 6, 4, 3)[min(level, 3)], top, sp)
    bark_faces = len(bm.faces)
    if sp.foliage == "twigs":
        cards = leaf_cards(branches, sp, rng)
    else:
        cards = clump_cards(branches, sp, rng) + hanging_cards(branches, sp, rng)
    if mid:
        thin = random.Random(seed * 53 + 11)
        cards = [grow_card(c, 1.6) for c in cards if thin.random() < sp.mid_keep]
    # Fronds stay whole in the mid model: they are already its fewest, biggest cards.
    if sp.fronds:
        cards = frond_cards(branches, sp, random.Random(seed * 71 + 5)) + cards
    card_normals = []
    for (corners, uvs, normal, *_), rgba in zip(cards, card_colours(cards, random.Random(seed * 17 + 3))):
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
    per_level = [sum(1 for b in branches if b.level == lv) for lv in range(sp.levels + 1)]
    drawn = sum(1 for b in branches if b.level <= top)
    print(f"TREE {name}: {len(mesh.polygons)} faces, {len(cards)} leaf cards, branches by level {per_level}, {drawn} drawn as bark")
    return obj


def main():
    """Writes every model in PLAN, or only those named on the command line after `--`."""
    import sys
    only = set(sys.argv[sys.argv.index("--") + 1:]) if "--" in sys.argv else None
    OUT.mkdir(parents=True, exist_ok=True)
    for stem, species, seed in PLAN:
        if only and stem not in only:
            continue
        for mid in (False, True):
            name = stem + ("_mid" if mid else "")
            bpy.ops.wm.read_factory_settings(use_empty=True)
            obj = build(name, SPECIES[species], seed=seed, mid=mid)
            bpy.ops.object.select_all(action="DESELECT")
            obj.select_set(True)
            bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), export_format="GLB", use_selection=True,
                                      export_normals=True, export_materials="EXPORT", export_vertex_color="ACTIVE")


main()
