"""Floating stone platform: stone cone underside + grass slab. 16 studs wide, 4.3 tall.
Origin = base center (bottom tip). 66 tris at default settings."""
import os, sys, importlib, random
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

TRI_LIMIT = 200
SEED = 1


def build(seed=SEED, name="TR_Platform", radius=8.0, sides=8):
    rng = random.Random(seed)
    ph = rng.uniform(0, 1)
    g = tc.Geo()
    stone = [(0, 0, 0, 0.25 * radius), (0, 0, 2.2, 0.6 * radius), (0, 0, 3.6, 0.88 * radius)]
    g.add(*tc.tube(stone, sides, ["stone_dark", "stone"], bottom="stone_dark",
                   phase=ph, rng=rng, jitter=0.06))
    g.add(*tc.tube([(0, 0, 3.6, radius), (0, 0, 4.3, radius)], sides, ["dirt"],
                   bottom="dirt", top="grass", phase=ph, rng=rng, jitter=0.04))
    return [tc.make_object(name, g)]


def main():
    tc.clear_scene()
    tc.report(build(), TRI_LIMIT)


if __name__ == "__main__":
    main()
