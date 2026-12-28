# Checks a baked rider's back from the side: the dorsal outline between the points above the hip joints and the
# shoulder joints (sacrum to C7), against the chord between them. A swayback dips below it; a rider's back runs
# straight or rounds gently above it.
import numpy as np

# Kit and skin only: hair cards, helmet and glasses would read as back.
SKIP = ("hair", "helmet", "strap", "lens", "frame", "brows", "vent")


def _side(body, rig):
    """The body's midline triangles and its joints, in side view: (forward, up) in metres."""
    m = body.matrix_world
    co = np.array([tuple(m @ v.co) for v in body.data.vertices])
    keep = [i for i, mat in enumerate(body.data.materials) if mat is None or not any(s in mat.name for s in SKIP)]
    tris = []
    for p in body.data.polygons:
        if p.material_index in keep:
            vs = list(p.vertices)
            tris += [(vs[0], vs[k], vs[k + 1]) for k in range(1, len(vs) - 1)]
    tris = np.array(tris)
    tris = tris[(np.abs(co[tris][:, :, 0]) < 0.09).all(1)]

    def joint(name):
        return np.array(tuple(rig.matrix_world @ rig.data.bones[name].head_local))

    hips = (joint("thigh_l") + joint("thigh_r")) / 2
    shoulders = (joint("upperarm_l") + joint("upperarm_r")) / 2
    # Facing +y with z up once placed.
    return co[tris][:, :, 1:], hips[1:], shoulders[1:]


def _dense(tri, res=0.004):
    edge = np.max(np.linalg.norm(tri - np.roll(tri, 1, 1), axis=2), 1)
    k = np.clip(np.ceil(edge / res), 1, 40).astype(int)
    out = [tri.reshape(-1, 2)]
    for kk in np.unique(k):
        t = tri[k == kk]
        g = np.array([(i / kk, j / kk) for i in range(kk + 1) for j in range(kk + 1 - i)])
        out.append((t[:, 0:1] + g[None, :, 0:1] * (t[:, 1:2] - t[:, 0:1]) + g[None, :, 1:2] * (t[:, 2:3] - t[:, 0:1]))
                   .reshape(-1, 2))
    return np.concatenate(out)


def back_line(body, rig, step=0.02):
    """The most the back's outline dips below (negative) the sacrum-to-C7 chord between 5% and 95% of it, and the most
    it rises above, in metres."""
    tri, hips, shoulders = _side(body, rig)
    length = np.linalg.norm(shoulders - hips)
    u = (shoulders - hips) / length
    n = np.array([-u[1], u[0]])
    if n[1] < 0:
        n = -n
    q = _dense(tri) - hips
    a, d = q @ u / length, q @ n
    ts = np.arange(0, 1 + 1e-9, step)
    prof = np.array([d[np.abs(a - t) < step / 2].max() for t in ts])
    pts = np.stack([ts * length, prof], 1)
    cu = (pts[-1] - pts[0]) / np.linalg.norm(pts[-1] - pts[0])
    cn = np.array([-cu[1], cu[0]])
    dev = (pts - pts[0]) @ (cn if cn[1] >= 0 else -cn)
    inner = dev[(ts >= 0.05) & (ts <= 0.95)]
    return float(inner.min()), float(inner.max())
