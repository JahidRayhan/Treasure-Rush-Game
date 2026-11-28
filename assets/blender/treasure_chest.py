"""Closed chest + separate lid. 3.2 x 2.2 x 2.3 studs. Body origin = base center.
Lid origin = HINGE (back-bottom edge) so it rotates about the X axis. 72 tris."""
import os, sys, importlib, math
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

TRI_LIMIT = 400


def build(prefix="TR_Chest"):
    body = tc.Geo()
    body.add(*tc.box(0, 0, 0, 3.0, 2.0, 1.4), "wood_dark")
    for x in (-0.9, 0.9):                                   # gold straps
        body.add(*tc.box(x, 0, 0, 0.3, 2.1, 1.42), "gold_dark")
    body.add(*tc.box(0, -1.05, 0.7, 0.5, 0.2, 0.6), "gold")  # lock

    rx, rz, z0, n = 1.6, 0.9, 1.4, 6
    pts = [(rx * math.cos(math.pi - math.pi * i / n), z0 + rz * math.sin(math.pi - math.pi * i / n))
           for i in range(n + 1)]                          # 7-point half-ellipse, closed by base edge
    lid = tc.Geo()
    lid.add(*tc.extrude_profile(pts, -1.1, 1.1), "wood")

    b = tc.make_object(prefix + "_Body", body)
    l = tc.make_object(prefix + "_Lid", lid)
    tc.set_origin(l, (0, 1.1, 1.4))                         # hinge
    return [b, l]


def main():
    tc.clear_scene()
    tc.report(build(), TRI_LIMIT)


if __name__ == "__main__":
    main()
