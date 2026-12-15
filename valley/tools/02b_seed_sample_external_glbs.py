"""
生成 2 件模拟从 Shapr3D / Blockbench / 普通 Blender 导出的原生标准 PBR RGB .glb 模型 (不含任何色板贴图或单点 UV)，
放入 assets_raw/ 目录，用于实测 03_ingest_external_glb.py 的自动 OKLab 色板量化与零配置注册管线。
"""
import json
import os
import bpy
import bmesh
from mathutils import Vector, Matrix

V3_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
RAW_DIR = os.environ.get("MAI_VALLEY_RAW_DIR", os.path.join(V3_ROOT, "assets_raw"))
os.makedirs(RAW_DIR, exist_ok=True)


def make_pbr_rgb_mat(name: str, rgb_srgb, emission_strength: float = 0.0):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    # Convert sRGB approx to linear for Principled BSDF Base Color
    lin = [pow(c, 2.2) for c in rgb_srgb] + [1.0]
    bsdf.inputs["Base Color"].default_value = lin
    bsdf.inputs["Roughness"].default_value = 0.8
    if emission_strength > 0.0 and "Emission" in bsdf.inputs:
        bsdf.inputs["Emission"].default_value = lin
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def add_part(bm, size_xyz, center_xyz, mat_idx: int):
    ret = bmesh.ops.create_cube(bm, size=1.0)
    verts = ret["verts"]
    m = Matrix.Translation(Vector(center_xyz)) @ Matrix.Diagonal((size_xyz[0], size_xyz[1], size_xyz[2], 1.0))
    bmesh.ops.transform(bm, matrix=m, verts=verts)
    vset = set(verts)
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx


# --- Sample External Asset 1: ext_vintage_radio.glb (Shapr3D-style multi-material RGB .glb, intentionally off-origin!) ---
bpy.ops.wm.read_factory_settings(use_empty=True)
mats_radio = [
    make_pbr_rgb_mat("TealPaint", (0.31, 0.56, 0.55)),
    make_pbr_rgb_mat("WalnutCase", (0.41, 0.29, 0.25)),
    make_pbr_rgb_mat("SpeakerCloth", (0.93, 0.90, 0.83)),
    make_pbr_rgb_mat("BrassKnobs", (0.82, 0.65, 0.30)),
    make_pbr_rgb_mat("GlowingDial", (1.00, 0.88, 0.52), emission_strength=2.0),
]
bm = bmesh.new()
# Note: Intentionally shifted z=+1.5 to verify auto-pivot snapping to bottom-center z=0!
add_part(bm, (0.56, 0.28, 0.36), (0.2, -0.1, 1.68), 0)   # Teal body
add_part(bm, (0.60, 0.30, 0.06), (0.2, -0.1, 1.51), 1)   # Walnut base
add_part(bm, (0.58, 0.29, 0.05), (0.2, -0.1, 1.87), 1)   # Walnut top cap
add_part(bm, (0.28, 0.04, 0.22), (0.08, -0.24, 1.68), 2) # Cream speaker grille
add_part(bm, (0.18, 0.04, 0.10), (0.36, -0.24, 1.74), 4) # Glowing amber frequency dial
add_part(bm, (0.07, 0.06, 0.07), (0.31, -0.25, 1.60), 3) # Brass tuning knob L
add_part(bm, (0.07, 0.06, 0.07), (0.42, -0.25, 1.60), 3) # Brass volume knob R
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
mesh = bpy.data.meshes.new("ExtVintageRadio")
bm.to_mesh(mesh)
bm.free()
for m in mats_radio:
    mesh.materials.append(m)
obj = bpy.data.objects.new("ExtVintageRadio", mesh)
bpy.context.scene.collection.objects.link(obj)
bpy.ops.export_scene.gltf(
    filepath=os.path.join(RAW_DIR, "ext_vintage_radio.glb"),
    export_format='GLB',
    export_yup=True,
    export_materials='EXPORT',
)

# --- Sample External Asset 2: ext_apothecary_cabinet.glb (9-drawer herbalist craft cabinet) ---
bpy.ops.wm.read_factory_settings(use_empty=True)
mats_cab = [
    make_pbr_rgb_mat("DarkWalnut", (0.40, 0.29, 0.25)),
    make_pbr_rgb_mat("WarmOak", (0.70, 0.49, 0.31)),
    make_pbr_rgb_mat("WarmCedar", (0.62, 0.38, 0.26)),
    make_pbr_rgb_mat("BrassPull", (0.80, 0.62, 0.28)),
]
bm = bmesh.new()
add_part(bm, (1.76, 0.68, 1.24), (0.0, 0.0, 0.68), 0)    # Cabinet carcass
add_part(bm, (1.88, 0.76, 0.10), (0.0, -0.02, 1.34), 1)  # Thick oak worktop
for lx in (-0.78, 0.78):
    for ly in (-0.26, 0.26):
        add_part(bm, (0.14, 0.14, 0.12), (lx, ly, 0.06), 0)
for r_i, dz in enumerate((0.30, 0.68, 1.06)):
    for c_i, dx in enumerate((-0.54, 0.0, 0.54)):
        m_idx = 1 if (r_i + c_i) % 2 == 0 else 2
        add_part(bm, (0.48, 0.06, 0.30), (dx, -0.35, dz), m_idx)
        add_part(bm, (0.12, 0.036, 0.07), (dx, -0.402, dz + 0.03), 3)
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
mesh2 = bpy.data.meshes.new("ExtApothecaryCabinet")
bm.to_mesh(mesh2)
bm.free()
for m in mats_cab:
    mesh2.materials.append(m)
obj2 = bpy.data.objects.new("ExtApothecaryCabinet", mesh2)
bpy.context.scene.collection.objects.link(obj2)
bpy.ops.export_scene.gltf(
    filepath=os.path.join(RAW_DIR, "ext_apothecary_cabinet.glb"),
    export_format='GLB',
    export_yup=True,
    export_materials='EXPORT',
)

manifest = {
    "ext_vintage_radio": {
        "label": "复古电子管收音机(外部GLB)",
        "category": "external_import",
        "mount": "surface",
        "scale": 1.38,
        "lights": [{"mode": "night", "color": "#FFBE55", "energy": 0.45, "range": 2.8, "offset": [0.16, 0.30, 0.32]}]
    },
    "ext_apothecary_cabinet": {
        "label": "九斗百草手作柜(外部GLB)",
        "category": "external_import",
        "mount": "ground",
        "scale": 1.42,
        "is_surface_host": True,
        "surface_planes": [
            {"id": "tier_0", "y": 1.974, "min_x": -1.26, "max_x": 1.26, "min_z": -0.52, "max_z": 0.52}
        ]
    }
}
with open(os.path.join(RAW_DIR, "ingest_manifest.json"), "w", encoding="utf-8") as f:
    json.dump(manifest, f, ensure_ascii=False, indent=2)

print("[OK] Seeded 2 standard PBR RGB external .glb models in assets_raw/")
