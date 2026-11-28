"""Treasure Rush shared Blender helpers (Blender 4.x, bpy only).
Scale convention: 1 Blender unit = 1 Roblox stud (verify with scale_test.py)."""
import math
import os
import bpy
import bmesh
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
TEX_DIR = os.path.join(REPO, "assets", "textures")
EXPORT_DIR = os.path.join(REPO, "assets", "exports")
EXPORT_SCALE = 0.01   # only change if scale_test.py shows a mismatch in Studio

PALETTE = [  # name, sRGB hex. ORDER MATTERS: it defines the palette.png cells.
    ("wood", "8B5A2B"), ("wood_dark", "5C3A21"), ("gold", "F2C200"),
    ("gold_dark", "B8860B"), ("trunk", "7A5230"), ("trunk_dark", "5E3F25"),
    ("leaf", "2E9E3F"), ("leaf_dark", "1F7A2E"), ("coconut", "4B2E1A"),
    ("rock_light", "9A9A9A"), ("rock_dark", "6E6E73"), ("stone", "8A8478"),
    ("stone_dark", "6B665C"), ("dirt", "6B4A2E"), ("grass", "5DBB4A"),
    ("metal", "4A4A4A"),
]
PALETTE_INDEX = {n: i for i, (n, _) in enumerate(PALETTE)}
CELL = 16


def _hex(h):
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def _lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


_SRGB = {n: _hex(h) for n, h in PALETTE}
_LINEAR = {n: tuple(_lin(c) for c in rgb) for n, rgb in _SRGB.items()}


# ---------------------------------------------------------------- scene
def clear_scene():
    """Fresh, idempotent scene: removes all objects/meshes, sets metric 1.0 units."""
    if bpy.context.object and bpy.context.object.mode != 'OBJECT':
        bpy.ops.object.mode_set(mode='OBJECT')
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for me in list(bpy.data.meshes):
        if me.users == 0:
            bpy.data.meshes.remove(me)
    us = bpy.context.scene.unit_settings
    us.system = 'METRIC'
    us.scale_length = 1.0


# ---------------------------------------------------------------- palette
def get_palette_material():
    """One flat-color material backed by a 256x16 palette PNG (written to assets/textures)."""
    name = "TR_Palette"
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    w, h = CELL * len(PALETTE), CELL
    img = bpy.data.images.get(name) or bpy.data.images.new(name, w, h, alpha=False)
    px = []
    for _ in range(h):
        for _, hx in PALETTE:
            r, g, b = _hex(hx)
            px.extend([r, g, b, 1.0] * CELL)
    img.pixels = px
    os.makedirs(TEX_DIR, exist_ok=True)
    img.filepath_raw = os.path.join(TEX_DIR, "palette.png")
    img.file_format = 'PNG'
    img.save()
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.interpolation = 'Closest'
    links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 1.0
    return mat


# ---------------------------------------------------------------- geometry
class Geo:
    """Accumulates verts + TRIANGLES + per-triangle palette color names."""
    def __init__(self):
        self.v, self.f, self.c = [], [], []

    def add(self, verts, faces, color):
        base = len(self.v)
        self.v.extend(tuple(p) for p in verts)
        for idx, face in enumerate(faces):
            col = color if isinstance(color, str) else color[idx]
            for k in range(1, len(face) - 1):          # fan-triangulate (no n-gons)
                self.f.append((face[0] + base, face[k] + base, face[k + 1] + base))
                self.c.append(col)

    def tri_count(self):
        return len(self.f)

    def ground(self):
        """Center bbox in XY, put lowest point at Z=0 (origin = base center)."""
        xs = [p[0] for p in self.v]; ys = [p[1] for p in self.v]; zs = [p[2] for p in self.v]
        dx, dy, dz = -(min(xs) + max(xs)) / 2, -(min(ys) + max(ys)) / 2, -min(zs)
        self.v = [(x + dx, y + dy, z + dz) for x, y, z in self.v]


def box(cx, cy, z0, sx, sy, sz):
    x0, x1, y0, y1, z1 = cx - sx / 2, cx + sx / 2, cy - sy / 2, cy + sy / 2, z0 + sz
    v = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
         (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
    f = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    return v, f


def tube(rings, seg, bands, bottom=None, top=None, phase=0.0, rng=None, jitter=0.0):
    """rings: [(cx, cy, z, radius)] ascending z. bands: color name(s) cycled per band.
    bottom/top: cap color name or None (None = no cap, saves tris)."""
    verts, faces, cols = [], [], []
    for cx, cy, z, r in rings:
        for i in range(seg):
            a = phase + 2 * math.pi * i / seg
            m = 1.0 + (rng.uniform(-jitter, jitter) if rng else 0.0)
            verts.append((cx + r * m * math.cos(a), cy + r * m * math.sin(a), z))
    for k in range(len(rings) - 1):
        for i in range(seg):
            j = (i + 1) % seg
            a, b = k * seg + i, k * seg + j
            faces.append((a, b, b + seg, a + seg))
            cols.append(bands[k % len(bands)])
    if bottom:
        faces.append(tuple(reversed(range(seg)))); cols.append(bottom)
    if top:
        n = (len(rings) - 1) * seg
        faces.append(tuple(range(n, n + seg))); cols.append(top)
    return verts, faces, cols


def extrude_profile(pts_xz, y0, y1):
    """Convex XZ profile extruded along Y, capped both ends."""
    pts_xz = list(pts_xz)
    area = sum(pts_xz[i][0] * pts_xz[(i + 1) % len(pts_xz)][1] -
               pts_xz[(i + 1) % len(pts_xz)][0] * pts_xz[i][1] for i in range(len(pts_xz)))
    if area < 0:                                   # make winding independent of point order
        pts_xz.reverse()
    n = len(pts_xz)
    v = [(x, y0, z) for x, z in pts_xz] + [(x, y1, z) for x, z in pts_xz]
    f = [(n + i, n + (i + 1) % n, (i + 1) % n, i) for i in range(n)]
    f.append(tuple(range(n)))
    f.append(tuple(reversed(range(n, 2 * n))))
    return v, f


def octa(cx, cy, cz, r):
    v = [(cx + r, cy, cz), (cx - r, cy, cz), (cx, cy + r, cz),
         (cx, cy - r, cz), (cx, cy, cz + r), (cx, cy, cz - r)]
    f = [(0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4),
         (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)]
    return v, f


# ---------------------------------------------------------------- objects
def make_object(name, geo, recalc=True):
    """Build a mesh object with palette UVs + vertex colors. recalc=True only for closed shells."""
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(geo.v, [], geo.f)
    mesh.update()
    uv = mesh.uv_layers.new(name="UVMap")
    col = mesh.color_attributes.new(name="Col", type='BYTE_COLOR', domain='CORNER')
    n = len(PALETTE)
    for poly, cname in zip(mesh.polygons, geo.c):
        u = (PALETTE_INDEX[cname] + 0.5) / n
        lin = _LINEAR[cname]
        for li in poly.loop_indices:
            uv.data[li].uv = (u, 0.5)
            col.data[li].color = (lin[0], lin[1], lin[2], 1.0)
    if recalc:
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(mesh)
        bm.free()
    for p in mesh.polygons:
        p.use_smooth = False                    # flat low-poly look
    mesh.materials.append(get_palette_material())
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def apply_transforms(obj):
    """Bake loc/rot/scale into the mesh (no bpy.ops, works headless)."""
    obj.data.transform(obj.matrix_world)
    obj.matrix_world = Matrix.Identity(4)


def set_origin(obj, point):
    """Move the object origin to `point` (world coords) without moving the geometry."""
    apply_transforms(obj)
    p = Vector(point)
    obj.data.transform(Matrix.Translation(-p))
    obj.matrix_world = Matrix.Translation(p)
    obj.data.update()


def tri_count(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def report(objs, limit):
    total = sum(tri_count(o) for o in objs)
    status = "OK" if total < limit else "OVER BUDGET"
    for o in objs:
        d = o.dimensions
        print(f"[TR]   {o.name}: {tri_count(o)} tris, size {d.x:.2f} x {d.y:.2f} x {d.z:.2f} studs")
    print(f"[TR] TOTAL {total} tris (limit < {limit}) -> {status}")
    return total


# ---------------------------------------------------------------- export
def export(objs, basename, fmt="FBX"):
    os.makedirs(EXPORT_DIR, exist_ok=True)
    for o in bpy.context.view_layer.objects:
        if o is None: continue
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if fmt == "FBX":
        path = os.path.join(EXPORT_DIR, basename + ".fbx")
        bpy.ops.export_scene.fbx(
            filepath=path, use_selection=True, object_types={'MESH'},
            use_mesh_modifiers=True, mesh_smooth_type='FACE',
            apply_unit_scale=True, apply_scale_options='FBX_SCALE_NONE',
            global_scale=EXPORT_SCALE, axis_forward='-Z', axis_up='Y',
            add_leaf_bones=False, bake_anim=False, path_mode='AUTO', embed_textures=False)
    else:
        path = os.path.join(EXPORT_DIR, basename + ".glb")
        bpy.ops.export_scene.gltf(
            filepath=path, use_selection=True, export_format='GLB',
            export_apply=True, export_animations=False, export_yup=True)
    print(f"[TR] exported {path}")
    return path
