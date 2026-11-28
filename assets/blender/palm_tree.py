"""Palm tree: curved 6-ring trunk + 7-9 double-sided fronds + 3 coconuts.
7-10 studs tall, origin = trunk base center. Randomize with SEED. <= 272 tris."""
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

TRI_LIMIT = 500
SEED = 1                      # <-- change for a different tree


def build(seed=SEED, name="TR_PalmTree"):
    rng = random.Random(seed)
    g = tc.Geo()
    seg, n_rings = 6, 6
    height = rng.uniform(7.0, 9.0)
    lean_dir, lean = rng.uniform(0, 2 * math.pi), rng.uniform(0.6, 2.2)
    rings = []
    for k in range(n_rings):
        t = k / (n_rings - 1)
        off = lean * t * t
        rings.append((off * math.cos(lean_dir), off * math.sin(lean_dir),
                      height * t, 0.55 + (0.3 - 0.55) * t))
    g.add(*tc.tube(rings, seg, ["trunk", "trunk_dark"], bottom="trunk_dark", top="trunk_dark"))

    cx, cy, cz, _ = rings[-1]
    n_f, m = rng.randint(7, 9), 5
    for k in range(n_f):
        phi = 2 * math.pi * k / n_f + rng.uniform(-0.25, 0.25)
        L, rise = rng.uniform(3.8, 5.0), rng.uniform(1.0, 1.8)
        droop, W = rng.uniform(2.6, 3.6), rng.uniform(0.7, 1.0)
        dx, dy = math.cos(phi), math.sin(phi)
        px, py = -dy, dx
        verts = []
        for i in range(m + 1):
            t = i / m
            z = cz + rise * math.sin(math.pi * 0.5 * min(1.0, t * 1.6)) - droop * t * t
            w = W * (1.0 - t) ** 0.6 + 0.04
            bx, by = cx + dx * L * t, cy + dy * L * t
            verts.append((bx + px * w, by + py * w, z))     # left  = 2i
            verts.append((bx - px * w, by - py * w, z))     # right = 2i+1
        up = [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(m)]
        down = [tuple(reversed(f)) for f in up]
        g.add(verts, up + down, ["leaf"] * m + ["leaf_dark"] * m)

    for k in range(3):
        a = 2 * math.pi * k / 3 + rng.uniform(0, 1)
        g.add(*tc.octa(cx + 0.35 * math.cos(a), cy + 0.35 * math.sin(a), cz - 0.35, 0.28), "coconut")
    return [tc.make_object(name, g, recalc=False)]          # fronds are open surfaces: no recalc


def main():
    tc.clear_scene()
    tc.report(build(), TRI_LIMIT)


if __name__ == "__main__":
    main()
