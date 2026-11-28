"""Exports every asset to assets/exports/. Run:
   blender --background --python assets/blender/export_all.py
or open in the Blender Text editor and press Run Script."""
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

FORMAT = "FBX"     # "FBX" (recommended) or "GLB"

JOBS = [  # (module, build kwargs, output basename)
    ("treasure_chest", {}, "treasure_chest"),
    ("coin", {}, "coin"),
    ("palm_tree", {"seed": 1, "name": "TR_PalmTree_1"}, "palm_tree_1"),
    ("palm_tree", {"seed": 2, "name": "TR_PalmTree_2"}, "palm_tree_2"),
    ("rock", {"seed": 1}, "rock_1"),
    ("rock", {"seed": 2}, "rock_2"),
    ("rock", {"seed": 3}, "rock_3"),
    ("platform", {}, "platform"),
]

summary = []
for modname, kwargs, base in JOBS:
    mod = importlib.import_module(modname)
    importlib.reload(mod)
    tc.clear_scene()
    objs = mod.build(**kwargs)
    tris = tc.report(objs, mod.TRI_LIMIT)
    path = tc.export(objs, base, FORMAT)
    summary.append((base, tris, mod.TRI_LIMIT, os.path.basename(path)))

print("\n[TR] ===== EXPORT SUMMARY =====")
for base, tris, lim, fn in summary:
    print(f"[TR] {fn:22s} {tris:4d} tris  (limit {lim})  {'OK' if tris < lim else 'OVER'}")
