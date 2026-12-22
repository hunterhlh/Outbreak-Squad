"""
Outbreak Squad character sculptor.

Builds every character out of smoothly blended shapes (signed distance fields), turns them
into meshes with marching cubes, paints them, simplifies them for phones, and writes
binary .mesh files the game loads (scripts/models.gd).

Run:  python3 tools/sculpt.py      (needs numpy, scikit-image, fast-simplification)

Conventions: y is up, characters face -Z, units are meters at CHAR_SCALE 1.0.
Each character = body.mesh (no legs) + leg.mesh (pivot at the hip, hangs down).
"""
import math
import os
import struct
import sys

import fast_simplification
import numpy as np
from skimage.measure import marching_cubes

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "models")
SOLID, GLOSS, GLOW = 0, 1, 2


def hexc(h):
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


# ---------------------------------------------------------------- SDF primitives
def rot(rx=0.0, ry=0.0, rz=0.0):
    cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
    X = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    Y = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    Z = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return Y @ X @ Z


def sd_sphere(p, c, r):
    return np.linalg.norm(p - c, axis=1) - r


def sd_ellipsoid(p, c, r):
    q = (p - c) / r
    k0 = np.linalg.norm(q, axis=1)
    k1 = np.linalg.norm((p - c) / (r * r), axis=1)
    return k0 * (k0 - 1.0) / np.maximum(k1, 1e-6)


def sd_capsule(p, a, b, r1, r2=None):
    if r2 is None:
        r2 = r1
    a, b = np.asarray(a, float), np.asarray(b, float)
    ba = b - a
    t = np.clip(((p - a) @ ba) / max(ba @ ba, 1e-9), 0.0, 1.0)
    return np.linalg.norm(p - a - np.outer(t, ba), axis=1) - (r1 + (r2 - r1) * t)


def sd_rbox(p, c, h, rad):
    q = np.abs(p - c) - (np.asarray(h) - rad)
    return np.linalg.norm(np.maximum(q, 0.0), axis=1) + np.minimum(q.max(axis=1), 0.0) - rad


def smin(a, b, k):
    if k <= 0:
        return np.minimum(a, b)
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b * (1 - h) + a * h - k * h * (1 - h)


def smax(a, b, k):
    return -smin(-a, -b, k)


# ---------------------------------------------------------------- sculpture
class Sculpt:
    """A list of operations. Each op: (mode, sdf_fn, color, kind, blend).
    mode: 'add' blends in material, 'cut' carves it away, 'paint' only recolors the surface."""

    def __init__(self):
        self.ops = []
        self.frames = [(np.zeros(3), np.eye(3))]

    # local coordinate frames (for tilted heads, bent arms...)
    def push(self, pivot, R):
        P, Rp = self.frames[-1]
        self.frames.append((P + Rp @ np.asarray(pivot, float), Rp @ R))

    def pop(self):
        self.frames.pop()

    def _wrap(self, fn):
        P, R = self.frames[-1]
        if np.allclose(R, np.eye(3)) and not P.any():
            return fn
        return lambda p: fn((p - P) @ R)  # world -> local

    def add(self, fn, color, kind=SOLID, blend=0.02):
        self.ops.append(("add", self._wrap(fn), hexc(color), kind, blend))

    def cut(self, fn, color=None, kind=SOLID, blend=0.01):
        self.ops.append(("cut", self._wrap(fn), hexc(color) if color else None, kind, blend))

    def paint(self, fn, color, kind=SOLID, depth=0.004):
        self.ops.append(("paint", self._wrap(fn), hexc(color), kind, depth))

    def eval(self, p):
        d = np.full(len(p), 1e3)
        col = np.zeros((len(p), 3))
        kind = np.zeros(len(p), dtype=np.int8)
        own = np.full(len(p), 1e3)
        for mode, fn, c, k, b in self.ops:
            s = fn(p)
            if mode == "add":
                d = smin(d, s, b)
                closer = s < own
                own = np.where(closer, s, own)
                col[closer] = c
                kind[closer] = k
            elif mode == "cut":
                d = smax(d, -s, b)
                if c is not None:
                    inside = s < 0.006
                    col[inside] = c
                    kind[inside] = k
            else:  # paint: recolor where the paint shape touches the surface
                hit = s < b
                col[hit] = c
                kind[hit] = k
        return d, col, kind


def bake(sc, lo, hi, voxel, target_tris, name):
    lo, hi = np.array(lo, float), np.array(hi, float)
    n = np.ceil((hi - lo) / voxel).astype(int) + 1
    axes = [np.linspace(lo[i], hi[i], n[i]) for i in range(3)]
    g = np.stack(np.meshgrid(*axes, indexing="ij"), -1).reshape(-1, 3)
    d, _, _ = sc.eval(g)
    vol = d.reshape(n)
    verts, faces, _, _ = marching_cubes(vol, 0.0, spacing=tuple((hi - lo) / (n - 1)))
    verts += lo
    if len(faces) > target_tris:
        verts, faces = fast_simplification.simplify(verts.astype(np.float32), faces.astype(np.int32),
                                                    target_reduction=1.0 - target_tris / len(faces))
    verts = np.asarray(verts, float)
    faces = np.asarray(faces, np.int64)
    # paint + smooth normals straight from the sculpture
    _, col, kind = sc.eval(verts)
    e = 0.0015
    grad = np.zeros_like(verts)
    for i in range(3):
        off = np.zeros(3)
        off[i] = e
        grad[:, i] = sc.eval(verts + off)[0] - sc.eval(verts - off)[0]
    nrm = grad / np.maximum(np.linalg.norm(grad, axis=1, keepdims=True), 1e-9)
    # a little baked ambient occlusion: darker in creases (where the field is "busy")
    ao_probe = sc.eval(verts + nrm * 0.025)[0]
    ao = np.clip(ao_probe / 0.025, 0.55, 1.0) ** 0.8
    col = col * ao[:, None]
    # split triangles into surfaces by material kind (majority of its corners)
    fk = np.round(np.median(kind[faces], axis=1)).astype(int)
    surfaces = []
    for k in (SOLID, GLOSS, GLOW):
        fs = faces[fk == k]
        if len(fs) == 0:
            continue
        used, inv = np.unique(fs.ravel(), return_inverse=True)
        surfaces.append((k, verts[used], nrm[used], col[used], inv.reshape(-1, 3)))
    write_mesh(os.path.join(OUT, name + ".omesh"), surfaces)
    print(f"  {name:22s} {sum(len(s[4]) for s in surfaces):5d} tris")


def write_mesh(path, surfaces):
    with open(path, "wb") as f:
        f.write(struct.pack("<I", len(surfaces)))
        for k, v, nr, c, idx in surfaces:
            # Godot wants clockwise front faces: flip winding from marching cubes
            idx = idx[:, ::-1]
            f.write(struct.pack("<BII", k, len(v), idx.size))
            f.write(v.astype("<f4").tobytes())
            f.write(nr.astype("<f4").tobytes())
            rgba = np.concatenate([c, np.ones((len(c), 1))], 1)
            f.write(rgba.astype("<f4").tobytes())
            f.write(idx.astype("<u4").tobytes())


# ================================================================ TROOPER (yellow hazmat)
SUIT, SUIT_D, RUBBER, VISOR, MASK, METAL, GUN = "f2c12e", "c99a1c", "222326", "13212b", "4b5056", "aeb6bf", "2a2d32"


def trooper_body():
    s = Sculpt()
    # baggy suit
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.385, 0]), np.array([0.125, 0.07, 0.09])), SUIT)
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.52, -0.005]), np.array([0.15, 0.15, 0.105])), SUIT, blend=0.05)
    s.add(lambda p: sd_sphere(p, np.array([0.15, 0.6, 0.0]), 0.062), SUIT, blend=0.04)
    s.add(lambda p: sd_sphere(p, np.array([-0.15, 0.6, 0.0]), 0.062), SUIT, blend=0.04)
    # suit folds (soft grooves)
    for y in (0.47, 0.53):
        s.cut(lambda p, y=y: sd_capsule(p, [-0.2, y, -0.12], [0.2, y + 0.01, -0.12], 0.008), blend=0.012)
    s.paint(lambda p: sd_rbox(p, np.array([0, 0.405, 0]), [0.2, 0.02, 0.2], 0.005), RUBBER)  # taped waist
    s.paint(lambda p: sd_rbox(p, np.array([0.065, 0.56, -0.11]), [0.03, 0.03, 0.03], 0.005), "1c1c1c")  # badge
    s.paint(lambda p: sd_sphere(p, np.array([0.065, 0.56, -0.115]), 0.016), SUIT_D)
    # hood + visor + respirator
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.745, 0.01]), np.array([0.1, 0.105, 0.1])), SUIT, blend=0.045)
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.755, -0.068]), np.array([0.075, 0.048, 0.045])), VISOR, GLOSS, blend=0.006)
    s.add(lambda p: sd_capsule(p, [0, 0.69, -0.085], [0, 0.69, -0.115], 0.034), MASK, blend=0.01)
    s.add(lambda p: sd_capsule(p, [-0.045, 0.675, -0.1], [-0.075, 0.665, -0.12], 0.024), RUBBER, blend=0.004)
    s.add(lambda p: sd_capsule(p, [0.045, 0.675, -0.1], [0.075, 0.665, -0.12], 0.024), RUBBER, blend=0.004)
    s.paint(lambda p: sd_rbox(p, np.array([0, 0.79, -0.11]), [0.05, 0.004, 0.02], 0.002), "ffffff", GLOW)  # visor glint
    # air tank + straps
    s.add(lambda p: sd_capsule(p, [0, 0.44, 0.115], [0, 0.66, 0.115], 0.047), METAL, GLOSS, blend=0.01)
    s.paint(lambda p: sd_rbox(p, np.array([0, 0.5, 0.115]), [0.06, 0.012, 0.06], 0.004), "e8590c")
    # arms holding the rifle
    s.add(lambda p: sd_capsule(p, [0.15, 0.6, 0], [0.175, 0.48, -0.07], 0.046, 0.04), SUIT, blend=0.02)
    s.add(lambda p: sd_capsule(p, [0.175, 0.48, -0.07], [0.08, 0.5, -0.19], 0.04, 0.034), SUIT, blend=0.02)
    s.add(lambda p: sd_capsule(p, [-0.15, 0.6, 0], [-0.15, 0.5, -0.1], 0.046, 0.04), SUIT, blend=0.02)
    s.add(lambda p: sd_capsule(p, [-0.15, 0.5, -0.1], [0.03, 0.53, -0.29], 0.04, 0.034), SUIT, blend=0.02)
    s.add(lambda p: sd_sphere(p, np.array([0.075, 0.5, -0.2]), 0.037), RUBBER, blend=0.01)
    s.add(lambda p: sd_sphere(p, np.array([0.035, 0.53, -0.3]), 0.035), RUBBER, blend=0.01)
    s.paint(lambda p: sd_sphere(p, np.array([0.1, 0.495, -0.17]), 0.038), RUBBER)  # wrist tape
    s.paint(lambda p: sd_sphere(p, np.array([0.0, 0.525, -0.265]), 0.036), RUBBER)
    # rifle
    s.add(lambda p: sd_rbox(p, np.array([0.05, 0.53, -0.25]), [0.022, 0.036, 0.12], 0.008), GUN, GLOSS, blend=0.0)
    s.add(lambda p: sd_rbox(p, np.array([0.055, 0.525, -0.1]), [0.018, 0.03, 0.06], 0.01), GUN, GLOSS, blend=0.0)
    s.add(lambda p: sd_capsule(p, [0.05, 0.548, -0.36], [0.05, 0.548, -0.5], 0.011), GUN, GLOSS, blend=0.0)
    s.add(lambda p: sd_rbox(p, np.array([0.05, 0.475, -0.25]), [0.014, 0.04, 0.02], 0.006), GUN, GLOSS, blend=0.0)
    s.add(lambda p: sd_capsule(p, [0.05, 0.582, -0.3], [0.05, 0.582, -0.2], 0.014), "15181c", GLOSS, blend=0.0)
    return s


def trooper_leg():
    s = Sculpt()
    s.add(lambda p: sd_capsule(p, [0, 0.0, 0], [0, -0.17, -0.012], 0.058, 0.05), SUIT)
    s.add(lambda p: sd_capsule(p, [0, -0.17, -0.012], [0, -0.3, 0.005], 0.05, 0.045), SUIT, blend=0.02)
    s.paint(lambda p: sd_rbox(p, np.array([0, -0.29, 0]), [0.1, 0.012, 0.1], 0.004), RUBBER)
    s.add(lambda p: sd_rbox(p, np.array([0, -0.335, -0.03]), [0.046, 0.03, 0.078], 0.022), RUBBER, blend=0.015)
    return s


# ================================================================ ZOMBIES
SHIRTS = ["4b4f68", "5e503f", "3d4560", "6a6575", "7a5236", "4a6b60"]
PANTS = ["2c2925", "2f3b52", "3a3a3a", "4a3a2a"]
SKINS = ["7f8f6b", "748561", "8e9a80"]
BLOOD, BLOOD_D, BONE = "6e0e0e", "3a0505", "b8ad98"


def zombie_body(v, kind="grunt"):
    rng = np.random.default_rng(100 + v + (50 if kind == "runner" else 0))
    shirt, pants, skin = SHIRTS[v % 6], PANTS[v % 4], SKINS[v % 3]
    w = 1.0
    lean = -0.32
    reach_left = v % 2 == 0
    if kind == "runner":
        w, lean, skin = 0.82, -0.55, "9aa58a"
    s = Sculpt()
    # pelvis + hunched spine
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.38, 0]), np.array([0.11 * w, 0.065, 0.075 * w])), pants)
    s.push([0, 0.4, 0], rot(rx=lean))
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.07, 0.0]), np.array([0.105 * w, 0.085, 0.075 * w])), shirt, blend=0.04)
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.17, 0.0]), np.array([0.13 * w, 0.11, 0.085 * w])), shirt, blend=0.05)
    # torn shirt: skin showing through holes, ragged hem
    s.paint(lambda p: sd_ellipsoid(p, np.array([0.04, 0.08, -0.08]), np.array([0.05, 0.035, 0.02])), skin)
    s.paint(lambda p: sd_sphere(p, np.array([-0.07, 0.2, -0.085]), 0.03), BLOOD)
    s.paint(lambda p: sd_sphere(p, np.array([0.06, 0.15, -0.088]), 0.018), BLOOD_D)
    if v % 3 == 0:  # exposed ribs
        s.paint(lambda p: sd_ellipsoid(p, np.array([0.055, 0.16, -0.085]), np.array([0.045, 0.05, 0.02])), BLOOD_D)
        for k in range(3):
            s.add(lambda p, k=k: sd_capsule(p, [0.025, 0.13 + k * 0.025, -0.085], [0.08, 0.14 + k * 0.02, -0.075], 0.006), BONE, blend=0.003)
    for k in range(4):  # ragged hem
        x = -0.08 + k * 0.05
        s.add(lambda p, x=x, k=k: sd_capsule(p, [x, 0.03, -0.06], [x + 0.01, -0.02 - (k % 2) * 0.02, -0.065], 0.013), shirt, blend=0.01)
    # neck + head (tilted, hanging)
    s.add(lambda p: sd_capsule(p, [0, 0.25, -0.01], [0, 0.31, -0.03], 0.034), skin, blend=0.03)
    s.push([0, 0.31, -0.03], rot(rx=-0.25 + rng.uniform(-0.15, 0.1), rz=rng.uniform(-0.35, 0.35)))
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.075, -0.01]), np.array([0.072, 0.083, 0.08])), skin, blend=0.02)
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.02, -0.04]), np.array([0.052, 0.03, 0.05])), skin, blend=0.015)  # jaw
    s.add(lambda p: sd_capsule(p, [-0.045, 0.1, -0.07], [0.045, 0.1, -0.07], 0.018), skin, blend=0.02)  # brow ridge
    s.cut(lambda p: sd_ellipsoid(p, np.array([0, 0.035, -0.085]), np.array([0.035, 0.016, 0.03])), "1a0505", blend=0.006)  # open mouth
    s.add(lambda p: sd_rbox(p, np.array([0, 0.047, -0.08]), [0.026, 0.006, 0.01], 0.003), BONE, blend=0.0)  # teeth
    for side in (-1, 1):
        s.cut(lambda p, side=side: sd_sphere(p, np.array([side * 0.03, 0.085, -0.082]), 0.019), "1a1d14", blend=0.008)  # sockets
        s.add(lambda p, side=side: sd_sphere(p, np.array([side * 0.03, 0.085, -0.074]), 0.009), "ff2a1a", GLOW, blend=0.0)
        s.add(lambda p, side=side: sd_ellipsoid(p, np.array([side * 0.072, 0.07, 0.0]), np.array([0.012, 0.025, 0.018])), skin, blend=0.01)
    s.paint(lambda p: sd_sphere(p, np.array([0.05, 0.13, -0.05]), 0.025), BLOOD)  # head wound
    s.paint(lambda p: sd_ellipsoid(p, np.array([0.0, 0.01, -0.07]), np.array([0.04, 0.03, 0.03])), BLOOD_D)  # bloody chin
    if v % 4 != 1:  # patchy hair
        s.paint(lambda p: sd_ellipsoid(p, np.array([-0.02, 0.14, 0.02]), np.array([0.06, 0.03, 0.06])), "26241f")
    s.pop()
    # arms: one reaching out, one hanging
    for side in (-1, 1):
        sh = np.array([side * (0.13 * w + 0.01), 0.22, 0.0])
        reaching = (side < 0) == reach_left
        if reaching:
            el, wr = sh + [side * 0.01, 0.0, -0.15], sh + [side * -0.015, 0.01, -0.29]
        else:
            el, wr = sh + [side * 0.03, -0.13, -0.03], sh + [side * 0.02, -0.25, -0.08]
        r = 0.032 * (1 + (w - 1))
        s.add(lambda p, a=sh, b=el: sd_capsule(p, a, b, r * 1.25, r * 1.2), shirt, blend=0.02)  # torn sleeve
        s.add(lambda p, a=sh, b=el: sd_capsule(p, a, b, r, r * 0.9), skin, blend=0.02)
        s.add(lambda p, a=el, b=wr: sd_capsule(p, a, b, r * 0.9, r * 0.75), skin, blend=0.015)
        d = (wr - el) / np.linalg.norm(wr - el)
        for f in (-1, 0, 1):  # bony clawed fingers
            tip = wr + d * 0.06 + np.array([f * 0.014, -0.01 * abs(f), 0])
            s.add(lambda p, a=wr, b=tip: sd_capsule(p, a, b, 0.009, 0.005), skin, blend=0.008)
        s.paint(lambda p, c=(sh + el) / 2: sd_sphere(p, c + [0, 0, -0.03], 0.02), BLOOD_D)  # bite
    s.pop()
    return s


def zombie_leg(v, kind="grunt"):
    w = 0.82 if kind == "runner" else 1.0
    pants, skin = PANTS[v % 4], ("9aa58a" if kind == "runner" else SKINS[v % 3])
    s = Sculpt()
    s.add(lambda p: sd_capsule(p, [0, 0, 0], [0, -0.17, -0.02], 0.05 * w, 0.042 * w), pants)
    s.add(lambda p: sd_capsule(p, [0, -0.17, -0.02], [0, -0.31, 0.01], 0.04 * w, 0.032 * w), pants, blend=0.02)
    s.paint(lambda p: sd_ellipsoid(p, np.array([0.0, -0.24, -0.04]), np.array([0.03, 0.04, 0.03])), skin)  # ripped knee
    s.paint(lambda p: sd_sphere(p, np.array([0.02, -0.2, -0.045]), 0.012), BLOOD_D)
    s.add(lambda p: sd_rbox(p, np.array([0, -0.34, -0.03]), [0.035 * w, 0.025, 0.07], 0.02), "2a2a2a", blend=0.015)
    return s


def brute_body():
    skin, shirt = "6b7b5a", "3b3b3b"
    s = Sculpt()
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.38, 0]), np.array([0.15, 0.08, 0.1])), "2c2925")
    s.push([0, 0.4, 0], rot(rx=-0.2))
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.1, -0.03]), np.array([0.19, 0.15, 0.17])), skin, blend=0.05)  # gut
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.22, 0.0]), np.array([0.21, 0.13, 0.13])), shirt, blend=0.06)  # tank top
    s.paint(lambda p: sd_ellipsoid(p, np.array([0, 0.08, -0.17]), np.array([0.13, 0.1, 0.06])), skin)
    s.paint(lambda p: sd_sphere(p, np.array([0.06, 0.12, -0.19]), 0.035), BLOOD)
    s.add(lambda p: sd_sphere(p, np.array([0.21, 0.27, 0.0]), 0.08), skin, blend=0.04)
    s.add(lambda p: sd_sphere(p, np.array([-0.21, 0.27, 0.0]), 0.08), skin, blend=0.04)
    s.push([0, 0.33, -0.04], rot(rx=-0.35, rz=0.15))  # small head sunk into shoulders
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.05, -0.02]), np.array([0.065, 0.07, 0.07])), skin, blend=0.04)
    s.cut(lambda p: sd_ellipsoid(p, np.array([0, 0.015, -0.08]), np.array([0.035, 0.016, 0.03])), "1a0505", blend=0.006)
    for side in (-1, 1):
        s.cut(lambda p, side=side: sd_sphere(p, np.array([side * 0.026, 0.065, -0.075]), 0.016), "1a1d14", blend=0.006)
        s.add(lambda p, side=side: sd_sphere(p, np.array([side * 0.026, 0.065, -0.068]), 0.008), "ff2a1a", GLOW, blend=0.0)
    s.pop()
    for side in (-1, 1):  # huge dragging arms
        sh = np.array([side * 0.22, 0.26, 0.0])
        el, wr = sh + [side * 0.06, -0.15, -0.06], sh + [side * 0.05, -0.32, -0.12]
        s.add(lambda p, a=sh, b=el: sd_capsule(p, a, b, 0.065, 0.055), skin, blend=0.03)
        s.add(lambda p, a=el, b=wr: sd_capsule(p, a, b, 0.055, 0.06), skin, blend=0.02)
        s.add(lambda p, c=wr: sd_sphere(p, c + [0, -0.04, -0.02], 0.055), "5c6b4d", blend=0.02)
    s.pop()
    return s


def brute_leg():
    s = Sculpt()
    s.add(lambda p: sd_capsule(p, [0, 0, 0], [0, -0.17, -0.01], 0.075, 0.065), "2c2925")
    s.add(lambda p: sd_capsule(p, [0, -0.17, -0.01], [0, -0.31, 0.0], 0.062, 0.055), "2c2925", blend=0.02)
    s.paint(lambda p: sd_ellipsoid(p, np.array([0.02, -0.27, -0.055]), np.array([0.04, 0.05, 0.03])), "6b7b5a")
    s.add(lambda p: sd_rbox(p, np.array([0, -0.34, -0.03]), [0.06, 0.028, 0.085], 0.024), "6b7b5a", blend=0.02)
    return s


def boss_body():
    skin, dark, pus = "5a6a48", "3e4a32", "8cff3a"
    s = Sculpt()
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.38, 0]), np.array([0.15, 0.08, 0.11])), "2b2d38")
    s.push([0, 0.4, 0], rot(rx=-0.28, rz=0.06))
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.1, 0]), np.array([0.17, 0.13, 0.13])), skin, blend=0.05)
    s.add(lambda p: sd_ellipsoid(p, np.array([0.02, 0.24, 0.02]), np.array([0.23, 0.15, 0.15])), skin, blend=0.07)
    s.add(lambda p: sd_ellipsoid(p, np.array([0.12, 0.3, 0.05]), np.array([0.13, 0.1, 0.11])), dark, blend=0.06)  # mutated hump
    # bone spikes along the back
    for k in range(5):
        base = np.array([-0.1 + k * 0.05, 0.26 + 0.02 * math.sin(k), 0.12])
        s.add(lambda p, b=base, k=k: sd_capsule(p, b, b + [0.01 * (k - 2), 0.09 + 0.02 * (k % 2), 0.07], 0.022, 0.003), BONE, blend=0.01)
    # glowing pustules
    for c, r in (([0.15, 0.2, -0.12], 0.028), ([-0.1, 0.13, -0.13], 0.022), ([0.2, 0.33, -0.02], 0.025), ([-0.15, 0.27, -0.06], 0.02)):
        s.add(lambda p, c=np.array(c), r=r: sd_sphere(p, c, r), pus, GLOW, blend=0.004)
    s.paint(lambda p: sd_ellipsoid(p, np.array([0, 0.18, -0.16]), np.array([0.09, 0.08, 0.05])), BLOOD_D)
    s.add(lambda p: sd_capsule(p, [-0.02, 0.3, -0.06], [-0.03, 0.12, -0.15], 0.007), BONE, blend=0.004)  # exposed sternum
    # head: wide jaw, exposed glowing brain
    s.push([0, 0.36, -0.06], rot(rx=-0.15, rz=-0.1))
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.05, -0.02]), np.array([0.08, 0.075, 0.08])), skin, blend=0.04)
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.0, -0.06]), np.array([0.075, 0.035, 0.06])), dark, blend=0.02)
    s.cut(lambda p: sd_ellipsoid(p, np.array([0, 0.01, -0.11]), np.array([0.05, 0.022, 0.04])), "1a0505", blend=0.006)
    for t in range(5):
        x = -0.04 + t * 0.02
        s.add(lambda p, x=x: sd_capsule(p, [x, 0.03, -0.11], [x, 0.0, -0.115], 0.006, 0.002), BONE, blend=0.0)  # fangs
    for side in (-1, 1):
        s.cut(lambda p, side=side: sd_sphere(p, np.array([side * 0.035, 0.07, -0.085]), 0.02), "120c0c", blend=0.006)
        s.add(lambda p, side=side: sd_sphere(p, np.array([side * 0.035, 0.07, -0.077]), 0.011), "ff3010", GLOW, blend=0.0)
    s.add(lambda p: sd_ellipsoid(p, np.array([0.01, 0.12, 0.0]), np.array([0.06, 0.035, 0.06])), "ff4d8a", GLOW, blend=0.01)
    s.pop()
    # arms: one normal-ish, one massive clawed mutation
    sh = np.array([-0.22, 0.28, 0.0])
    el, wr = sh + [-0.05, -0.14, -0.08], sh + [-0.02, -0.26, -0.18]
    s.add(lambda p: sd_capsule(p, sh, el, 0.05, 0.045), skin, blend=0.03)
    s.add(lambda p: sd_capsule(p, el, wr, 0.045, 0.04), skin, blend=0.02)
    for f in (-1, 0, 1):
        s.add(lambda p, f=f: sd_capsule(p, wr, wr + [f * 0.02, -0.03, -0.06], 0.012, 0.004), BONE, blend=0.006)
    sh = np.array([0.25, 0.3, 0.02])
    el, wr = sh + [0.08, -0.14, -0.06], sh + [0.06, -0.3, -0.16]
    s.add(lambda p: sd_capsule(p, sh, el, 0.09, 0.08), dark, blend=0.04)
    s.add(lambda p: sd_capsule(p, el, wr, 0.08, 0.1), skin, blend=0.03)
    for f in (-1, 0, 1):
        s.add(lambda p, f=f: sd_capsule(p, wr + [f * 0.04, -0.02, -0.04], wr + [f * 0.05, -0.08, -0.15], 0.022, 0.004), BONE, blend=0.01)
    s.add(lambda p: sd_sphere(p, wr + [0.02, 0.06, -0.06], 0.02), pus, GLOW, blend=0.004)
    s.pop()
    return s


def boss_leg():
    s = Sculpt()
    s.add(lambda p: sd_capsule(p, [0, 0, 0], [0, -0.17, -0.02], 0.075, 0.065), "2b2d38")
    s.add(lambda p: sd_capsule(p, [0, -0.17, -0.02], [0, -0.31, 0.0], 0.06, 0.055), "5a6a48", blend=0.02)
    s.add(lambda p: sd_rbox(p, np.array([0, -0.34, -0.035]), [0.06, 0.028, 0.09], 0.024), "3e4a32", blend=0.02)
    for f in (-1, 0, 1):
        s.add(lambda p, f=f: sd_capsule(p, [f * 0.03, -0.35, -0.1], [f * 0.035, -0.36, -0.15], 0.01, 0.003), BONE, blend=0.005)
    return s


# ================================================================ props (organic, not boxy)
def dead_tree(v):
    rng = np.random.default_rng(7 + v)
    s = Sculpt()
    h = 2.2 + v * 0.4
    pts = [np.array([0.0, 0.0, 0.0])]
    for i in range(5):
        pts.append(pts[-1] + [rng.uniform(-0.12, 0.12), h / 5, rng.uniform(-0.12, 0.12)])
    for i in range(5):
        s.add(lambda p, a=pts[i], b=pts[i + 1], i=i: sd_capsule(p, a, b, 0.16 - i * 0.025, 0.14 - i * 0.025), "3a2c22", blend=0.05)
    s.add(lambda p: sd_sphere(p, np.array([0, 0.0, 0]), 0.22), "2e2219", blend=0.15)  # root flare
    for i in range(6):  # branches
        a = pts[2 + i % 3] + [0, 0.1 * i, 0]
        ang = rng.uniform(0, 2 * math.pi)
        b = a + [math.cos(ang) * 0.7, rng.uniform(0.2, 0.5), math.sin(ang) * 0.7]
        c = b + [math.cos(ang + 0.6) * 0.35, rng.uniform(0.1, 0.35), math.sin(ang + 0.6) * 0.35]
        s.add(lambda p, a=a, b=b: sd_capsule(p, a, b, 0.05, 0.025), "3a2c22", blend=0.03)
        s.add(lambda p, b=b, c=c: sd_capsule(p, b, c, 0.025, 0.008), "3a2c22", blend=0.02)
    return s, (-1.3, -0.3, -1.3), (1.3, h + 0.9, 1.3)


def wrecked_car(v):
    paint = ["7a2f2f", "2f4a7a", "5c5c35"][v % 3]
    s = Sculpt()
    s.add(lambda p: sd_rbox(p, np.array([0, 0.42, 0]), [0.66, 0.24, 1.2], 0.12), paint, GLOSS)
    s.add(lambda p: sd_rbox(p, np.array([0, 0.78, 0.15]), [0.56, 0.2, 0.6], 0.14), paint, GLOSS, blend=0.06)
    s.cut(lambda p: sd_rbox(p, np.array([0, 0.82, -0.47]), [0.5, 0.15, 0.04], 0.03), "101418", GLOSS)  # smashed windshield
    s.cut(lambda p: sd_sphere(p, np.array([0.45, 0.65, -1.15]), 0.25), "3a2412", blend=0.08)  # crumpled corner
    s.paint(lambda p: sd_sphere(p, np.array([-0.3, 0.66, -0.7]), 0.22), "5a3418")  # rust
    s.paint(lambda p: sd_sphere(p, np.array([0.2, 0.7, 0.8]), 0.18), "1a1a1a")  # scorch
    for x in (-0.62, 0.62):
        for z in (-0.75, 0.75):
            s.add(lambda p, x=x, z=z: sd_capsule(p, [x - 0.08, 0.22, z], [x + 0.08, 0.22, z], 0.2), "161616", blend=0.0)
    return s, (-0.95, -0.05, -1.45), (0.95, 1.05, 1.45)


def gravestone(v):
    s = Sculpt()
    if v % 2 == 0:
        s.add(lambda p: sd_rbox(p, np.array([0, 0.38, 0]), [0.25, 0.38, 0.07], 0.05), "7d8085")
        s.add(lambda p: sd_capsule(p, [-0.2, 0.74, 0], [0.2, 0.74, 0], 0.07), "7d8085", blend=0.08)
    else:
        s.add(lambda p: sd_rbox(p, np.array([0, 0.5, 0]), [0.06, 0.5, 0.06], 0.02), "9aa0a6")
        s.add(lambda p: sd_rbox(p, np.array([0, 0.72, 0]), [0.26, 0.06, 0.06], 0.02), "9aa0a6", blend=0.02)
    s.paint(lambda p: sd_sphere(p, np.array([0.12, 0.2, -0.08]), 0.12), "4f5d3f")  # moss
    s.add(lambda p: sd_ellipsoid(p, np.array([0, 0.0, 0.35]), np.array([0.3, 0.08, 0.45])), "3a2e22", blend=0.05)  # dirt mound
    return s, (-0.5, -0.12, -0.5), (0.5, 1.1, 0.9)


def main():
    os.makedirs(OUT, exist_ok=True)
    only = sys.argv[1] if len(sys.argv) > 1 else ""
    jobs = [
        ("trooper_body", lambda: (trooper_body(), (-0.25, 0.28, -0.56), (0.25, 0.88, 0.2), 0.0055, 2200)),
        ("trooper_leg", lambda: (trooper_leg(), (-0.08, -0.38, -0.13), (0.08, 0.07, 0.08), 0.005, 360)),
    ]
    for v in range(6):
        jobs.append((f"zombie_grunt_{v}", lambda v=v: (zombie_body(v), (-0.24, 0.28, -0.6), (0.24, 0.82, 0.16), 0.0055, 1700)))
    for v in range(4):
        jobs.append((f"zombie_leg_{v}", lambda v=v: (zombie_leg(v), (-0.07, -0.38, -0.12), (0.07, 0.07, 0.08), 0.005, 260)))
    for v in range(2):
        jobs.append((f"zombie_runner_{v}", lambda v=v: (zombie_body(v, "runner"), (-0.24, 0.28, -0.6), (0.24, 0.8, 0.16), 0.0055, 1500)))
        jobs.append((f"runner_leg_{v}", lambda v=v: (zombie_leg(v, "runner"), (-0.07, -0.38, -0.12), (0.07, 0.07, 0.08), 0.005, 240)))
    jobs += [
        ("brute_body", lambda: (brute_body(), (-0.36, 0.25, -0.42), (0.36, 0.85, 0.22), 0.006, 2000)),
        ("brute_leg", lambda: (brute_leg(), (-0.1, -0.4, -0.14), (0.1, 0.09, 0.1), 0.006, 300)),
        ("boss_body", lambda: (boss_body(), (-0.4, 0.25, -0.48), (0.48, 0.95, 0.3), 0.005, 4500)),
        ("boss_leg", lambda: (boss_leg(), (-0.1, -0.4, -0.2), (0.1, 0.09, 0.1), 0.005, 500)),
    ]
    for v in range(3):
        jobs.append((f"tree_{v}", lambda v=v: (*dead_tree(v)[:3], 0.03, 1400)))
    for v in range(3):
        jobs.append((f"car_{v}", lambda v=v: (*wrecked_car(v)[:3], 0.02, 1600)))
    for v in range(2):
        jobs.append((f"grave_{v}", lambda v=v: (*gravestone(v)[:3], 0.012, 500)))
    # high-detail "hero" versions, only used for the app icon / store art
    jobs += [
        ("hi_trooper_body", lambda: (trooper_body(), (-0.25, 0.28, -0.56), (0.25, 0.88, 0.2), 0.0025, 60000)),
        ("hi_trooper_leg", lambda: (trooper_leg(), (-0.08, -0.38, -0.13), (0.08, 0.07, 0.08), 0.0025, 8000)),
        ("hi_zombie_grunt_0", lambda: (zombie_body(0), (-0.24, 0.28, -0.6), (0.24, 0.82, 0.16), 0.0025, 50000)),
        ("hi_zombie_grunt_3", lambda: (zombie_body(3), (-0.24, 0.28, -0.6), (0.24, 0.82, 0.16), 0.0025, 50000)),
        ("hi_zombie_leg_0", lambda: (zombie_leg(0), (-0.07, -0.38, -0.12), (0.07, 0.07, 0.08), 0.0025, 6000)),
        ("hi_brute_body", lambda: (brute_body(), (-0.36, 0.25, -0.42), (0.36, 0.85, 0.22), 0.003, 50000)),
        ("hi_brute_leg", lambda: (brute_leg(), (-0.1, -0.4, -0.14), (0.1, 0.09, 0.1), 0.003, 6000)),
    ]
    for name, make in jobs:
        if only and only not in name:
            continue
        sc, lo, hi, vox, tris = make()
        bake(sc, lo, hi, vox, tris, name)


if __name__ == "__main__":
    main()
