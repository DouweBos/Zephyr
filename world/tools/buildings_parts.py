# Building parts for make_buildings.py, at three levels: "near" cuts real reveals for windows and doors with frames,
# glazing bars, sills and shutters, and lays roofs in stepped courses; "mid" keeps the openings as panes standing on
# the wall and roofs as plain slopes; "far" is the walls, the roof and the panes alone.
import math

from mathutils import Matrix, Vector

from buildings_kit import Model

# One course of clay tiles down a roof's slope (paint.wgsl's clay draws 3.2 rows a metre).
COURSE = 1 / 3.2


class Facade:
    """A wall's outside: where it is, which way it faces and which way is right as you look at it."""

    def __init__(self, origin, normal, right):
        self.origin, self.normal, self.right = Vector(origin), Vector(normal), Vector(right)

    def point(self, along, y, out):
        return self.origin + self.right * along + Vector((0, y, 0)) + self.normal * out

    def rot(self):
        """Turns a box's x to `right`, y up and z to `normal`."""
        return Matrix((self.right, (0, 1, 0), self.normal)).transposed()

    def box(self, m, along, y, wide, tall, deep, out, mat):
        """A box `wide` along the wall and `tall`, its outer face `out` off the wall (negative: inside it)."""
        m.box(self.point(along, y, out - deep / 2), (wide, tall, deep), mat, rot=self.rot())

    def pocket(self, m, along, y, wide, tall, deep, mat="wall"):
        m.pocket(self.point(along, y, -deep / 2 + 0.05), (wide, tall, deep + 0.1), rot=self.rot(), mat=mat)


def window(m, face, along, y, wide, tall, level, shutters=False, sill="rock", lintel=None, reveal="wall", bars=True):
    """A sash window: a pocket in the wall, glass set back in it, a frame, a mullion and transom, a sill below."""
    if level == "far":
        face.box(m, along, y, wide, tall, 0.02, 0.02, "glass")
        return
    bar = 0.07
    if level == "near":
        face.pocket(m, along, y, wide + bar * 2, tall + bar * 2, 0.24, reveal)
        face.box(m, along, y, wide, tall, 0.02, -0.12, "glass")
        for s in (-1, 1):
            face.box(m, along + s * (wide + bar) / 2, y, bar, tall + bar * 2, 0.1, -0.05, "trim")
            face.box(m, along, y + s * (tall + bar) / 2, wide, bar, 0.1, -0.05, "trim")
        if bars:
            face.box(m, along, y, 0.04, tall, 0.06, -0.08, "trim")
            face.box(m, along, y + tall * 0.18, wide, 0.04, 0.06, -0.08, "trim")
        face.box(m, along, y - tall / 2 - bar - 0.05, wide + 0.3, 0.09, 0.3, 0.07, sill)
        if lintel:
            face.box(m, along, y + tall / 2 + bar + 0.1, wide + 0.4, 0.2, 0.08, 0.03, lintel)
    else:
        face.box(m, along, y, wide + bar * 2, tall + bar * 2, 0.03, 0.02, "trim")
        face.box(m, along, y, wide, tall, 0.03, 0.035, "glass")
        face.box(m, along, y - tall / 2 - bar - 0.05, wide + 0.3, 0.09, 0.2, 0.08, sill)
    if shutters:
        for s in (-1, 1):
            at = along + s * (wide / 2 + bar + wide * 0.27 + 0.03)
            face.box(m, at, y, wide * 0.52, tall + 0.12, 0.05, 0.06, "shutter")
            if level == "near":
                for k in (-1, 0, 1):
                    face.box(m, at, y + k * tall * 0.32, wide * 0.5, 0.06, 0.02, 0.08, "shutter")


def door(m, face, along, level, wide=1.0, tall=2.15, step="rock", fanlight=True):
    """A panelled door under a fanlight, framed, a step up to it."""
    if level == "far":
        face.box(m, along, tall / 2 + 0.3, wide, tall, 0.02, 0.02, "door")
        return
    top = tall + (0.5 if fanlight else 0)
    if level == "near":
        face.pocket(m, along, 0.3 + top / 2, wide, top, 0.3)
        face.box(m, along, 0.3 + tall / 2, wide, tall, 0.06, -0.16, "door")
        for k in (0.3, 0.72):
            face.box(m, along, 0.3 + tall * k, wide * 0.7, tall * 0.3, 0.03, -0.13, "door")
        if fanlight:
            face.box(m, along, 0.3 + tall + 0.25, wide, 0.4, 0.02, -0.14, "glass")
            face.box(m, along, 0.3 + tall + 0.03, wide, 0.07, 0.12, -0.08, "trim")
        for s in (-1, 1):
            face.box(m, along + s * (wide + 0.14) / 2, 0.3 + top / 2, 0.14, top + 0.1, 0.06, 0.04, "trim")
        face.box(m, along, 0.3 + top + 0.1, wide + 0.4, 0.12, 0.08, 0.06, "trim")
    else:
        face.box(m, along, 0.3 + tall / 2, wide, tall, 0.03, 0.03, "door")
        if fanlight:
            face.box(m, along, 0.3 + tall + 0.25, wide, 0.4, 0.03, 0.03, "glass")
    face.box(m, along, 0.15, wide + 0.5, 0.3, 0.6, 0.6, step)


def roof(m, centre, width, length, rise, level, overhang=0.4, thickness=0.16, mat="roof", verge="trim", ridge_cap=True):
    """A pitched roof, ridge along z: tiled slopes (stepped courses near), an underside, boards along its edges."""
    c = Vector(centre)
    w, l = width / 2 + overhang, length / 2 + overhang
    ridge = c + Vector((0, rise, 0))
    lip = 0.035
    for s in (-1, 1):
        eave = c + Vector((s * w, -0.15, 0))
        down = eave - ridge
        slope = down.length
        n = Vector((s * (rise + 0.15), w, 0)).normalized()
        courses = max(1, round(slope / COURSE)) if level == "near" else 1
        def at(t, z, lift=0.0):
            return ridge + down * t + Vector((0, 0, z)) + n * lift
        for k in range(courses):
            t0, t1 = k / courses, (k + 1) / courses
            top = [at(t0, -l), at(t0, l), at(t1, l, lip if level == "near" else 0), at(t1, -l, lip if level == "near" else 0)]
            uvs = [(-l, t0 * slope), (l, t0 * slope), (l, t1 * slope), (-l, t1 * slope)]
            quad(m, top, n, mat, uvs)
            if level == "near":
                quad(m, [at(t1, -l, lip), at(t1, l, lip), at(t1, l), at(t1, -l)], (down.normalized()), mat)
                for e in (-1, 1):
                    tri = [at(t0, e * l), at(t1, e * l, lip), at(t1, e * l)]
                    face_to(m, tri, Vector((0, 0, e)), mat)
        if level == "far":
            continue
        drop = Vector((0, -thickness, 0))
        under = [at(0, -l) + drop, at(1, -l) + drop, at(1, l) + drop, at(0, l) + drop]
        quad(m, under, -n, mat)
        quad(m, [at(1, -l), at(1, l), at(1, l) + drop, at(1, -l) + drop], Vector((s, 0, 0)), verge)
        for e in (-1, 1):
            quad(m, [at(0, e * l), at(1, e * l), at(1, e * l) + drop, at(0, e * l) + drop], Vector((0, 0, e)), verge)
            if level == "near":
                # Bargeboards down the gable ends.
                m.beam(at(0, e * (l + 0.03), 0.04) + drop * 0.5, at(1, e * (l + 0.03), 0.04) + drop * 0.5, 0.06, verge,
                       depth=thickness + 0.14)
    if ridge_cap and level != "far":
        m.tube(ridge + Vector((0, 0.03, -l - 0.02)), ridge + Vector((0, 0.03, l + 0.02)), 0.13, mat, sides=6 if level == "near" else 4)


def quad(m, points, normal, mat, uvs=None):
    """A quad wound to face `normal`."""
    a, b, c = (Vector(p) for p in points[:3])
    if (b - a).cross(c - a).dot(normal) < 0:
        points = list(reversed(points))
        uvs = list(reversed(uvs)) if uvs else None
    m.face(points, mat, uvs=uvs)


def face_to(m, points, normal, mat):
    a, b, c = (Vector(p) for p in points[:3])
    if (b - a).cross(c - a).dot(normal) < 0:
        points = list(reversed(points))
    m.face(points, mat)


def gabled_block(m, width, length, height, rise, mat, base=-0.5):
    """Walls and gables as one closed solid, the ridge along z, so window pockets cut it cleanly."""
    w = width / 2
    with m.solid():
        m.prism([(-w, base), (w, base), (w, height), (0, height + rise), (-w, height)], -length / 2, length / 2, mat)


def chimney(m, x, z, base, top, level, mat="brick"):
    m.box((x, (base + top) / 2, z), (0.8, top - base, 0.8), mat, skip=("-y",))
    if level == "far":
        return
    m.box((x, top + 0.05, z), (0.95, 0.1, 0.95), "rock")
    if level == "near":
        m.tube((x - 0.15, top + 0.1, z), (x - 0.15, top + 0.45, z), 0.11, "brick", sides=8)


def facade_frame(face):
    """The 4x4 placing a facade's own frame: x along it, y up, z out of the wall, from its origin."""
    m = Matrix.Identity(4)
    for row in range(3):
        m[row][0], m[row][1], m[row][2], m[row][3] = face.right[row], (0, 1, 0)[row], face.normal[row], face.origin[row]
    return m


def arch_outline(along, bottom, wide, tall, segments=6):
    """A round-headed opening's outline [(x, y)] in a facade's frame, counter-clockwise from the bottom left."""
    r = wide / 2
    spring = bottom + tall - r
    pts = [(along - r, bottom), (along + r, bottom)]
    pts += [(along + r * math.cos(math.pi * k / segments), spring + r * math.sin(math.pi * k / segments)) for k in range(segments + 1)]
    return pts[:2] + pts[2:]


def arch_window(m, face, along, bottom, wide, tall, level, deep=0.35, glass="glass", sill="rock", frame="trim", segments=6):
    """A round-headed window or opening: a pocket, glass (or louvres) set back in it, a frame round it, a sill."""
    outline = arch_outline(along, bottom, wide, tall, segments if level == "near" else 3)
    with m.at(facade_frame(face)):
        if level == "far":
            m.face([(x, y, 0.02) for x, y in outline], glass)
            return
        if level == "near":
            m.carve(lambda c: c.prism(outline, -deep, 0.1, "rock" if sill == "rock" else "wall"))
            m.face([(x, y, -deep * 0.55) for x, y in outline], glass)
            for a, b in zip(outline[1:], outline[2:] + outline[:1]):
                m.beam((a[0], a[1], -0.06), (b[0], b[1], -0.06), 0.08, frame, depth=0.1)
            if glass == "timber":
                # Louvres: slats stepping down across the opening.
                for k in range(int(tall / 0.3)):
                    y = bottom + 0.2 + k * 0.3
                    if y < bottom + tall - wide / 2:
                        m.box((along, y, -deep * 0.45), (wide, 0.04, 0.22), "timber", rot=Matrix.Rotation(0.6, 3, "X"))
        else:
            m.face([(x, y, 0.03) for x, y in outline], glass)
        if sill:
            m.box((along, bottom - 0.06, 0.06), (wide + 0.3, 0.12, 0.24), sill)
