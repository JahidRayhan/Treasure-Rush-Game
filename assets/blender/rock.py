"""Low-poly rock, 100 tris. Variants via seed (1, 2, 3 used by export_all).
Flat base, origin = base center."""
import os, sys, importlib, math, random
import bpy
def _boot():
    c = []
    try: c.append(os.path.dirname(os.path.abspath(__file__)))
    except NameError: pass
    for t in bpy.data.texts:
        if t.filepath: c.append(os.path.dirname(bpy.path.abspath(t.filepath)))
    c += [os.getcwd(), os.environ.get("TR_BLENDER_DIR", "")]
    for d in c:
        if d and os.path.isfile(os.path.join(d, "tr_common.py")):
            if d not in sys.path: sys.path.insert(0, d)
            return
    raise RuntimeError("tr_common.py not found: open the script via Text > Open (from assets/blender) or set TR_BLENDER_DIR")
_boot()
import tr_common as tc
importlib.reload(tc)

TRI_LIMIT = 150
SEED = 1                      # <-- 1, 2, 3 = the three shipped variants


def build(seed=SEED, name=None, radius=2.0):
    name = name or f"TR_Rock_{seed}"
    rng = random.Random(seed)
    seg, rings = 10, 5
    sx, sy, sz = radius * rng.uniform(0.9, 1.3), radius * rng.uniform(0.8, 1.2), radius * rng.uniform(0.6, 0.9)
    v = [(0.0, 0.0, -1.0)]
    for k in range(1, rings + 1):
        th = math.pi * k / (rings + 1)
        z, r = -math.cos(th), math.sin(th)
        for i in range(seg):
            a = 2 * math.pi * i / seg + rng.uniform(-0.15, 0.15)
            v.append((r * math.cos(a), r * math.sin(a), z))
    v.append((0.0, 0.0, 1.0))
    out = []
    for x, y, z in v:
        m = rng.uniform(0.78, 1.15)
        out.append((x * sx * m, y * sy * m, max(z * sz * m, -0.6 * sz)))   # flat-ish base
    zmin = min(p[2] for p in out)
    xs, ys = [p[0] for p in out], [p[1] for p in out]
    cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    out = [(x - cx, y - cy, z - zmin) for x, y, z in out]
    top = len(out) - 1
    faces = [(0, 1 + (i + 1) % seg, 1 + i) for i in range(seg)]
    for k in range(rings - 1):
        for i in range(seg):
            a, b = 1 + k * seg + i, 1 + k * seg + (i + 1) % seg
            faces.append((a, b, b + seg, a + seg))
    last = 1 + (rings - 1) * seg
    faces += [(top, last + i, last + (i + 1) % seg) for i in range(seg)]
    h = max(p[2] for p in out)
    cols = ["rock_light" if sum(out[i][2] for i in f) / len(f) > 0.6 * h else "rock_dark" for f in faces]
    g = tc.Geo()
    g.add(out, faces, cols)
    return [tc.make_object(name, g)]


def main():
    tc.clear_scene()
    tc.report(build(), TRI_LIMIT)


if __name__ == "__main__":
    main()
