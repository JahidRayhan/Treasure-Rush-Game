"""Exports a 4x4x4 cube. Import it in Studio: it must measure 4x4x4 studs (see docs)."""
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

tc.clear_scene()
g = tc.Geo()
g.add(*tc.box(0, 0, 0, 4, 4, 4), "gold")
o = tc.make_object("TR_ScaleTest_4", g)
tc.report([o], 100)
tc.export([o], "scale_test", "FBX")
