"""Flat 10-sided coin, 2 studs wide, 0.35 thick, lying flat (axis = Z in Blender).
Origin = base center. 92 tris. In Studio it is stood upright by the scatter script."""
import os, sys, importlib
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

TRI_LIMIT = 100


def build(name="TR_Coin"):
    seg, r, thick, rim = 10, 1.0, 0.25, 0.05
    g = tc.Geo()
    g.add(*tc.tube([(0, 0, rim, r), (0, 0, rim + thick, r)], seg, ["gold_dark"],
                   bottom="gold_dark", top="gold_dark"))
    g.add(*tc.tube([(0, 0, rim + thick, 0.72), (0, 0, rim + thick + rim, 0.66)], seg, ["gold"],
                   top="gold"))                              # raised face, top
    g.add(*tc.tube([(0, 0, 0, 0.66), (0, 0, rim, 0.72)], seg, ["gold"],
                   bottom="gold"))                           # raised face, bottom
    return [tc.make_object(name, g)]


def main():
    tc.clear_scene()
    tc.report(build(), TRI_LIMIT)


if __name__ == "__main__":
    main()
