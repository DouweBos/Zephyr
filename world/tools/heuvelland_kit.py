# Heuvelland's building parts for make_buildings.py (South Limburg): vakwerk frames of tarred oak over limewashed
# infill, marl walls with brick quoins and surrounds, small-paned windows, plank doors and round arches. Fronts face
# +x, as the world turns a house's +x to the street. Materials: "oak" (tarred timber), "marl" (cream limestone),
# "anthracite" (dark tiles and slate), "trim" (the white limewash), plus the kit's own.
import math

import bpy
from mathutils import Matrix

from buildings_kit import MATERIALS
from buildings_parts import Facade, arch_outline, facade_frame, roof

MATERIALS.update({
    "oak": ((0.022, 0.018, 0.015), 0.85), "marl": ((0.78, 0.69, 0.46), 0.95), "anthracite": ((0.05, 0.05, 0.06), 0.7),
    "leaves": ((0.39, 0.6, 0.13), 0.9),
})

BEAM = 0.2     # a vakwerk post's or rail's face, metres
PROUD = 0.05   # how far the oak stands off the infill


def quad(m, x0, y0, x1, y1, z, mat):
    """A flat rectangle in the current facade frame, facing +z."""
    m.face([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], mat)


def member(m, a0, y0, a1, y1, level, w=BEAM, mat="oak", proud=PROUD):
    """A timber from (a0, y0) to (a1, y1) on the facade (its frame current): a box near, its face alone further off."""
    dx, dy = a1 - a0, y1 - y0
    length = math.hypot(dx, dy)
    if length < 1e-3:
        return
    turn = math.atan2(dy, dx)
    if level == "near":
        m.box(((a0 + a1) / 2, (y0 + y1) / 2, (proud - 0.02) / 2), (length, w, proud + 0.02), mat,
              rot=Matrix.Rotation(turn, 3, "Z"), skip=("-z", "-x", "+x"))
        return
    c, s = math.cos(turn), math.sin(turn)
    ux, uy, vx, vy = c * length / 2, s * length / 2, -s * w / 2, c * w / 2
    mx, my = (a0 + a1) / 2, (y0 + y1) / 2
    z = proud * 0.9  # proud of the glass (0.03) and the shutters (0.04) it may cross
    m.face([(mx - ux - vx, my - uy - vy, z), (mx + ux - vx, my + uy - vy, z), (mx + ux + vx, my + uy + vy, z),
            (mx - ux + vx, my - uy + vy, z)], mat)


def pocket(m, along, y, wide, tall, deep, mat):
    """A reveal cut `deep` into the wall, in the current facade frame."""
    m.pocket((along, y, -deep / 2 + 0.05), (wide, tall, deep + 0.1), mat=mat)


def window(m, face, along, y, wide, tall, level, reveal="trim", frame="trim", panes=(2, 3), shutters=False, sill=None):
    """A small-paned casement: a pocket, the glass set back, a frame and glazing bars; shutters folded back."""
    with m.at(facade_frame(face)):
        if level == "far":
            quad(m, along - wide / 2, y - tall / 2, along + wide / 2, y + tall / 2, 0.02, "glass")
            if shutters:
                for s in (-1, 1):
                    at = along + s * (wide / 2 + 0.07 + wide * 0.26)
                    quad(m, at - wide * 0.25, y - tall / 2, at + wide * 0.25, y + tall / 2, 0.03, "shutter")
            return
        bar = 0.07
        if level == "near":
            pocket(m, along, y, wide + bar * 2, tall + bar * 2, 0.2, reveal)
            quad(m, along - wide / 2, y - tall / 2, along + wide / 2, y + tall / 2, -0.11, "glass")
            # The frame: its face and its inner edge, a ring round the glass.
            x0, x1, y0, y1 = along - wide / 2, along + wide / 2, y - tall / 2, y + tall / 2
            X0, X1, Y0, Y1 = x0 - bar, x1 + bar, y0 - bar, y1 + bar
            for ring in ([(X0, Y0), (X1, Y0), (x1, y0), (x0, y0)], [(X1, Y0), (X1, Y1), (x1, y1), (x1, y0)],
                         [(X1, Y1), (X0, Y1), (x0, y1), (x1, y1)], [(X0, Y1), (X0, Y0), (x0, y0), (x0, y1)]):
                m.face([(px, py, -0.02) for px, py in ring], frame)
            for (ax, ay), (bx, by) in (((x0, y0), (x1, y0)), ((x1, y0), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, y0))):
                m.face([(ax, ay, -0.02), (bx, by, -0.02), (bx, by, -0.11), (ax, ay, -0.11)], frame)
            for k in range(1, panes[0]):
                m.box((along - wide / 2 + wide * k / panes[0], y, -0.085), (0.035, tall, 0.04), frame, skip=("-z", "+y", "-y"))
            for k in range(1, panes[1]):
                m.box((along, y - tall / 2 + tall * k / panes[1], -0.085), (wide, 0.035, 0.04), frame, skip=("-z", "+x", "-x"))
            if sill:
                m.box((along, y - tall / 2 - bar - 0.05, 0.03), (wide + 0.25, 0.09, 0.2), sill, skip=("-z",))
        else:
            quad(m, along - wide / 2 - bar, y - tall / 2 - bar, along + wide / 2 + bar, y + tall / 2 + bar, 0.02, frame)
            quad(m, along - wide / 2, y - tall / 2, along + wide / 2, y + tall / 2, 0.03, "glass")
            for k in range(1, panes[0]):
                quad(m, along - wide / 2 + wide * k / panes[0] - 0.02, y - tall / 2, along - wide / 2 + wide * k / panes[0] + 0.02,
                     y + tall / 2, 0.035, frame)
        if shutters:
            for s in (-1, 1):
                at = along + s * (wide / 2 + bar + wide * 0.26)
                if level == "near":
                    m.box((at, y, 0.03), (wide * 0.5, tall + 0.1, 0.05), "shutter", skip=("-z",))
                    # Limburg's shutters carry a white chevron: two boards across.
                    for k in (-1, 1):
                        m.box((at, y + k * tall * 0.28, 0.065), (wide * 0.46, 0.08, 0.02), "trim", skip=("-z",))
                else:
                    quad(m, at - wide * 0.25, y - tall / 2 - 0.05, at + wide * 0.25, y + tall / 2 + 0.05, 0.04, "shutter")


def door(m, face, along, base, wide, tall, level, mat="door", frame="oak", step="rock", arched=False):
    """A boarded front door: a pocket, the leaf set back with its panels, a frame round it and a step."""
    with m.at(facade_frame(face)):
        if level == "far":
            quad(m, along - wide / 2, base, along + wide / 2, base + tall, 0.02, mat)
            return
        if level == "near":
            if arched:
                outline = arch_outline(along, base, wide, tall, 6)
                m.carve(lambda c: c.prism(outline, -0.35, 0.1, "trim" if frame == "oak" else frame))
                m.face([(x, y, -0.2) for x, y in outline], mat)
            else:
                pocket(m, along, base + tall / 2, wide, tall, 0.3, "trim" if frame == "oak" else frame)
                quad(m, along - wide / 2, base, along + wide / 2, base + tall, -0.2, mat)
            for k in (0.28, 0.66):
                m.box((along, base + tall * k, -0.18), (wide * 0.66, tall * 0.28, 0.04), mat, skip=("-z",))
            if not arched:
                for s in (-1, 1):
                    m.box((along + s * (wide / 2 + 0.07), base + tall / 2, 0.02), (0.14, tall + 0.14, 0.08), frame, skip=("-z",))
                m.box((along, base + tall + 0.07, 0.02), (wide + 0.28, 0.14, 0.08), frame, skip=("-z",))
            m.box((along, base - 0.08, 0.25), (wide + 0.4, 0.16, 0.5), step, skip=("-z",))
        else:
            quad(m, along - wide / 2, base, along + wide / 2, base + tall, 0.03, mat)


def barn_door(m, face, along, base, wide, tall, level, mat="timber", frame="oak", arched=False, ajar=0.0):
    """A barn's wide double doors of vertical planks, a Z of braces on each leaf, under a beam or an arch."""
    with m.at(facade_frame(face)):
        if level == "far":
            quad(m, along - wide / 2, base, along + wide / 2, base + tall, 0.02, mat)
            return
        if level == "near":
            if arched:
                outline = arch_outline(along, base, wide, tall, 8)
                m.carve(lambda c: c.prism(outline, -0.5, 0.1, frame))
            else:
                pocket(m, along, base + tall / 2, wide, tall, 0.4, frame)
            spring = base + tall - (wide / 2 if arched else 0)
            leaf = wide / 2
            for s in (-1, 1):
                x0, x1 = along + s * 0.0, along + s * leaf
                lo, hi = min(x0, x1), max(x0, x1)
                top = spring if arched else base + tall
                quad(m, lo + 0.02, base, hi - 0.02, top, -0.3, mat)
                for k in range(1, int(leaf / 0.32)):
                    x = lo + k * (hi - lo) / int(leaf / 0.32)
                    m.box((x, (base + top) / 2, -0.29), (0.03, top - base, 0.02), "oak", skip=("-z",))
                for y in (base + 0.35, top - 0.35):
                    m.box(((lo + hi) / 2, y, -0.27), (hi - lo - 0.1, 0.16, 0.05), mat, skip=("-z",))
                m.beam((lo + 0.1, base + 0.4, -0.25), (hi - 0.1, top - 0.4, -0.25), 0.14, mat, depth=0.05)
            if arched:
                m.face([(x, y, -0.3) for x, y in arch_outline(along, base, wide, tall, 8)[2:]], mat)
            else:
                m.box((along, base + tall + 0.15, 0.02), (wide + 0.5, 0.3, 0.1), frame, skip=("-z",))
        else:
            quad(m, along - wide / 2, base, along + wide / 2, base + tall, 0.03, mat)


def vakwerk(m, face, length, storeys, level, plan=None, gable=None, windows=None, doors=None, boarded=False, sparse=False):
    """A half-timbered wall on `face` (centred, `length` along it): per storey (y0, y1) a sill beam and a plate, posts
    about 1.2 m apart, a rail under the windows and one over them, braces only in the corner bays and beside doors;
    `plan` maps (storey, bay) to "window", "door", "barn", "open" (no rails) or "plain". `gable` (rise) adds the
    gable's posts clipped to the roof line above the top plate, a collar rail, and a small window."""
    plan = plan or {}
    bays = max(2, round(length / 1.25))
    posts = [-length / 2 + BEAM / 2 + k * (length - BEAM) / bays for k in range(bays + 1)]
    # The far level keeps the whole pattern as flat faces (the frame is what makes the house), unless `sparse`.
    far = level == "far" and sparse
    with m.at(facade_frame(face)):
        for s, (y0, y1) in enumerate(storeys):
            h = y1 - y0
            r1, r2 = y0 + 0.36 * h, y0 + 0.8 * h
            # The sill beam, broken where a door or the barn's doors stand on the plinth.
            start = -length / 2
            for k in range(bays + 1):
                gap = k < bays and plan.get((s, k)) in ("door", "barn")
                if gap or k == bays:
                    end = posts[k] - BEAM / 2 if k < bays else length / 2
                    if end - start > 0.05:
                        member(m, start, y0 + BEAM / 2, end, y0 + BEAM / 2, level, w=BEAM * 1.2)
                    start = posts[k + 1] + BEAM / 2 if k < bays else start
            member(m, -length / 2, y1 - BEAM / 2, length / 2, y1 - BEAM / 2, level, w=BEAM * 1.2)
            for k, a in enumerate(posts):
                kinds = [plan.get((s, k - 1), "plain"), plan.get((s, k), "plain")]
                if far and 0 < k < bays and k % 2:
                    continue
                if "barn" in kinds and kinds[0] == kinds[1]:
                    continue
                member(m, a, y0 + BEAM, a, y1 - BEAM, level, w=BEAM * (1.25 if k in (0, bays) else 1.0))
            if far:
                continue
            for k in range(bays):
                kind = plan.get((s, k), "plain")
                a0, a1 = posts[k] + BEAM / 2, posts[k + 1] - BEAM / 2
                if kind in ("door", "barn", "open"):
                    if kind == "door":
                        member(m, a0, r2 + 0.12, a1, r2 + 0.12, level)
                    continue
                member(m, a0, r1, a1, r1, level)
                if kind != "window" or h > 2.2:
                    member(m, a0, r2, a1, r2, level)
                left, right = plan.get((s, k - 1), "plain"), plan.get((s, k + 1), "plain")
                if kind == "plain" and (k == 0 or left in ("door", "barn")):
                    member(m, a0, y0 + BEAM, a1, r2 - BEAM / 2 if left in ("door", "barn") else y1 - BEAM, level, w=BEAM * 0.9)
                elif kind == "plain" and (k == bays - 1 or right in ("door", "barn")):
                    member(m, a1, y0 + BEAM, a0, r2 - BEAM / 2 if right in ("door", "barn") else y1 - BEAM, level, w=BEAM * 0.9)
        if gable and boarded:
            # A barn's gable of upright boards over the top plate, battens over their joints.
            y0, half = storeys[-1][1], length / 2
            m.face([(-half, y0, 0.03), (half, y0, 0.03), (0, y0 + gable, 0.03)], "timber")
            if level != "far":
                for k in range(1, int(length / 0.36)):
                    a = -half + k * length / int(length / 0.36)
                    top = y0 + gable * (1 - abs(a) / half) - 0.05
                    if top > y0 + 0.1:
                        member(m, a, y0, a, top, level, w=0.07, mat="timber", proud=0.06)
        elif gable:
            y0, rise = storeys[-1][1], gable
            half = length / 2
            for k, a in enumerate(posts[1:-1], start=1):
                top = y0 + rise * (1 - abs(a) / half) - 0.15
                if top > y0 + 0.4 and (not far or k % 2 == 0):
                    member(m, a, y0, a, top, level)
            collar = y0 + rise * 0.45
            span = half * (1 - 0.45) - 0.1
            if not far:
                member(m, -span, collar, span, collar, level)
                for s in (-1, 1):
                    member(m, s * (half - 0.05), y0 + 0.05, 0, y0 + rise - 0.1, level, w=BEAM * 1.1)
    if gable and not boarded:
        mid = len(posts) // 2
        for bay in (mid - 1, mid) if len(posts) % 2 else (mid - 1,):
            window(m, face, bay_centre(posts, bay), storeys[-1][1] + gable * 0.2, 0.55, 0.7, level, panes=(2, 2))
    for s, bay, y, wide, tall in windows or []:
        along = (posts[bay] + posts[bay + 1]) / 2
        window(m, face, along, y, wide, tall, level, **({"shutters": True} if s == "shutters" else {}))
    for kind, bay, span, base, tall in doors or []:
        along = (posts[bay] + posts[bay + span]) / 2
        wide = posts[bay + span] - posts[bay] - BEAM - 0.08
        if kind == "door":
            door(m, face, along, base, wide, tall, level)
        else:
            barn_door(m, face, along, base, wide, tall, level)
    return posts


def bay_centre(posts, bay):
    return (posts[bay] + posts[bay + 1]) / 2


def quoins(m, x, z, sx, sz, y0, y1, level, mat="brick", course=0.42, long=0.62, short=0.34, proud=0.03):
    """Brick quoins up a corner at (x, z), the walls running off toward -sx and -sz: long and short blocks in turn."""
    if level == "far":
        # One strip up each face of the corner, as wide as the blocks' average.
        w = (long + short) / 2
        m.box((x - sx * (w / 2 - proud), (y0 + y1) / 2, z - sz * (w / 2 - proud)), (w, y1 - y0, w), mat, skip=("-y", "+y"))
        return
    n = max(1, int((y1 - y0) / course))
    for k in range(n):
        y = y0 + (k + 0.5) * (y1 - y0) / n
        along_x, along_z = (long, short) if k % 2 == 0 else (short, long)
        h = (y1 - y0) / n - 0.04
        m.box((x - sx * (along_x / 2 - proud), y, z - sz * (along_z / 2 - proud)), (along_x, h, along_z), mat,
              skip=("-y", "+y") if level == "mid" else ())


def surround(m, face, along, y, wide, tall, level, mat="brick", keystone=None, band=0.2, proud=0.03):
    """A brick (or stone) frame round a window: jambs, a flat arch over it, and its keystone."""
    with m.at(facade_frame(face)):
        if level == "far":
            quad(m, along - wide / 2 - band, y - tall / 2 - band, along + wide / 2 + band, y + tall / 2 + band * 1.8, 0.012, mat)
            return
        for s in (-1, 1):
            m.box((along + s * (wide / 2 + band / 2), y, proud / 2), (band, tall + band * 2, proud + 0.02), mat, skip=("-z",))
        m.box((along, y + tall / 2 + band * 0.9, proud / 2), (wide + band * 2.4, band * 1.8, proud + 0.03), mat, skip=("-z",))
        if keystone:
            m.box((along, y + tall / 2 + band * 0.9, proud), (0.26, band * 2.0, proud + 0.05), keystone, skip=("-z",))


def arch_ring(m, face, along, base, wide, tall, level, mat="brick", ring=0.35, proud=0.04, keystone=None, segments=9):
    """A round arch's voussoir ring on the facade, round an opening of `wide` by `tall` (its spring at tall - wide/2)."""
    if level == "far":
        return
    r0, r1 = wide / 2, wide / 2 + ring
    spring = base + tall - r0
    n = segments if level == "near" else 5
    with m.at(facade_frame(face)):
        for k in range(n):
            t0, t1 = math.pi * k / n, math.pi * (k + 1) / n
            pts = [(along + r1 * math.cos(t0), spring + r1 * math.sin(t0)), (along + r1 * math.cos(t1), spring + r1 * math.sin(t1)),
                   (along + r0 * math.cos(t1), spring + r0 * math.sin(t1)), (along + r0 * math.cos(t0), spring + r0 * math.sin(t0))]
            if level == "near":
                m.prism(pts, -0.02, proud - (0.015 if k % 2 else 0), mat)
            else:
                m.face([(x, y, proud) for x, y in pts], mat)
        if keystone:
            m.box((along, spring + r0 + ring / 2, proud + 0.02), (0.36, ring + 0.15, 0.08), keystone, skip=("-z",))


def facade(origin, normal, right):
    return Facade(origin, normal, right)


def plinth(m, w, l, top, mat="rock", gaps=None, foot=-1.0, proud=0.06):
    """A plinth round a w by l block's foot, reaching below ground for the slope, broken where `gaps` {side:
    [(a0, a1)]} leave a barn's doorway (sides "+x", "-x" along -z and +z as their facades run, "+z", "-z" along ±x)."""
    gaps = gaps or {}
    h = top - foot
    for side, (cx, cz), run, across in (("+x", (w / 2, 0), l + proud * 2, (1, 0)), ("-x", (-w / 2, 0), l + proud * 2, (-1, 0)),
                                        ("+z", (0, l / 2), w, (0, 1)), ("-z", (0, -l / 2), w, (0, -1))):
        # Along each side as its facade's `right` runs: +x toward -z, -x toward +z, +z toward +x, -z toward -x.
        right = {"+x": (0, -1), "-x": (0, 1), "+z": (1, 0), "-z": (-1, 0)}[side]
        cuts = sorted(gaps.get(side, []))
        spans, start = [], -run / 2
        for a0, a1 in cuts:
            spans.append((start, a0))
            start = a1
        spans.append((start, run / 2))
        for a0, a1 in spans:
            if a1 - a0 < 0.05:
                continue
            mid = (a0 + a1) / 2
            x = cx + right[0] * mid + across[0] * (proud - 0.15)
            z = cz + right[1] * mid + across[1] * (proud - 0.15)
            size = (abs(right[0]) * (a1 - a0) + abs(across[0]) * 0.3, h, abs(right[1]) * (a1 - a0) + abs(across[1]) * 0.3)
            m.box((x, foot + h / 2, z), size, mat, skip=("-y",))


def dark_roof(m, centre, width, length, rise, level, overhang=0.35, mat="anthracite", verge="oak", along=None):
    """A pitched roof (ridge along z) whose ridge is capped in dark metal, not clay, so its ends read dark too;
    `along` overhangs the gables by other than the eaves."""
    along = overhang if along is None else along
    roof(m, centre, width, length + 2 * (along - overhang), rise, level, overhang=overhang, mat=mat, verge=verge, ridge_cap=False)
    if level != "far":
        c = centre
        l = length / 2 + along
        m.tube((c[0], c[1] + rise + 0.03, c[2] - l - 0.02), (c[0], c[1] + rise + 0.03, c[2] + l + 0.02), 0.12,
               "iron" if mat == "anthracite" else mat, sides=6 if level == "near" else 4)


def merged(main, part):
    """Cuts `part` (a Model sharing `main`'s materials) on its own and adds it to `main` as finished detail, so blocks
    that run into each other (a wing into its neighbour) never meet in one boolean."""
    part.cut()
    for bm in part.layers:
        mesh = bpy.data.meshes.new("part")
        bm.to_mesh(mesh)
        main.layers[1].from_mesh(mesh)
        bpy.data.meshes.remove(mesh)
        bm.free()
