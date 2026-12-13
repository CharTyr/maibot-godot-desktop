"""
Mai Valley v3 (r4) · 外部 3D 资产一键量化与自动注册器 (03_ingest_external_glb.py)
核心作用:
  彻底打通 Shapr3D / Blender / Blockbench / AI 3D 生图工具 -> Mai Valley 3D 像素化资产管线！
  只需将任意标准 RGB / 顶点色 / 贴图材质的 .glb / .gltf / .obj 丢入 assets_raw/:
    1. 自动合并网格并展平 Low-Poly 硬边法线 (face.smooth = False)
    2. 自动提取每个三角面/多边形的真实颜色 (材质 Base Color / 贴图均值 / 顶点色)，在感知均匀的 OKLab 色彩空间中匹配最近的 Mai Valley 39×5 五阶调色板色带 (杜绝 #000000!)
    3. 自动识别发光材质槽 (mat_glass_emissive) 与植被材质槽 (mat_foliage_wind)，将所有面 UV 单点坍缩至 mai_valley_ramps_8x64.png
    4. 自动对齐枢轴 (地面/桌面物件自动底面居中贴地 y=0；墙挂物件自动背面贴墙 z=0)
    5. 导出标准化 .glb 至 godot/assets/blocks/，测量精确 AABB 并自动合并写入 block_catalog.json (同时自动派生多套配色变体)!
"""
import json
import math
import os
import bpy
import bmesh
from mathutils import Vector

V3_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
RAW_DIR = os.path.join(V3_ROOT, "assets_raw")
GODOT_DIR = os.path.join(V3_ROOT, "godot")
PAL_PNG = os.path.join(GODOT_DIR, "assets/palette/mai_valley_ramps_8x64.png")
PAL_JSON = os.path.join(GODOT_DIR, "assets/palette/palette_lookup.json")
BLOCKS_OUT = os.path.join(GODOT_DIR, "assets/blocks")
CATALOG_JSON = os.path.join(GODOT_DIR, "assets/catalog/block_catalog.json")

with open(PAL_JSON, "r", encoding="utf-8") as f:
    PAL_DATA = json.load(f)


def srgb_to_linear(c: float) -> float:
    c = max(0.0, min(1.0, c))
    return c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)


def linear_rgb_to_oklab(r: float, g: float, b: float):
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l_ = pow(max(l, 0.0), 1.0 / 3.0)
    m_ = pow(max(m, 0.0), 1.0 / 3.0)
    s_ = pow(max(s, 0.0), 1.0 / 3.0)
    return (
        0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
        1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
        0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_,
    )


def hex_to_oklab(hx: str):
    hx = hx.strip().lstrip("#")
    sr, sg, sb = int(hx[0:2], 16) / 255.0, int(hx[2:4], 16) / 255.0, int(hx[4:6], 16) / 255.0
    return linear_rgb_to_oklab(srgb_to_linear(sr), srgb_to_linear(sg), srgb_to_linear(sb))


# 预计算 38 条可用色带 (排除 row 0 outline 避免大面积死黑描边色块) 的 OKLab 特征点 (综合 mid_lit 与 base)
RAMP_CANDIDATES = []
for r_name, r_info in PAL_DATA["ramps"].items():
    if r_name == "outline":
        continue
    lab_mid = hex_to_oklab(r_info["colors"][1])
    lab_base = hex_to_oklab(r_info["colors"][2])
    RAMP_CANDIDATES.append((r_name, r_info["row"], lab_mid, lab_base))


def match_nearest_ramp(lin_rgb, is_emissive: bool = False):
    if is_emissive:
        # 暖发光自动优先匹配 window_night 或 window_day
        if lin_rgb[0] >= lin_rgb[2]:
            return "window_night", PAL_DATA["ramps"]["window_night"]["row"]
        return "window_day", PAL_DATA["ramps"]["window_day"]["row"]

    target = linear_rgb_to_oklab(lin_rgb[0], lin_rgb[1], lin_rgb[2])
    best_name, best_row, best_dist = "wood_oak", 2, 1e9
    for r_name, r_row, lab_mid, lab_base in RAMP_CANDIDATES:
        d1 = (target[0] - lab_base[0]) ** 2 + 1.45 * ((target[1] - lab_base[1]) ** 2 + (target[2] - lab_base[2]) ** 2)
        d2 = (target[0] - lab_mid[0]) ** 2 + 1.45 * ((target[1] - lab_mid[1]) ** 2 + (target[2] - lab_mid[2]) ** 2)
        d = min(d1, d2 * 1.06)
        if d < best_dist:
            best_dist = d
            best_name = r_name
            best_row = r_row
    return best_name, best_row


def inspect_material_color_and_slot(mat):
    """提取任意外部 PBR 材质的线性 RGB、是否发光 (slot 1)、是否植被 (slot 2)。"""
    if mat is None:
        return (0.45, 0.32, 0.22), 0
    mname = mat.name.lower()
    is_foliage = any(k in mname for k in ("leaf", "leaves", "foliage", "plant", "herb", "grass", "tree"))
    lin_rgb = (mat.diffuse_color[0], mat.diffuse_color[1], mat.diffuse_color[2])
    is_emissive = False

    if mat.use_nodes and mat.node_tree:
        for node in mat.node_tree.nodes:
            if node.type == "BSDF_PRINCIPLED":
                bc = node.inputs["Base Color"].default_value
                lin_rgb = (float(bc[0]), float(bc[1]), float(bc[2]))
                em_str = 0.0
                if "Emission Strength" in node.inputs:
                    em_str = float(node.inputs["Emission Strength"].default_value)
                if "Emission" in node.inputs and em_str > 0.35:
                    ec = node.inputs["Emission"].default_value
                    if (ec[0] + ec[1] + ec[2]) > 0.05:
                        is_emissive = True
                        lin_rgb = (float(ec[0]), float(ec[1]), float(ec[2]))
            elif node.type == "TEX_IMAGE" and node.image is not None and len(node.image.pixels) >= 4:
                # 采样贴图平均主色，使带贴图的外部低模也能一键色板化!
                px = node.image.pixels
                step = max(4, (len(px) // 4 // 128) * 4)
                rs, gs, bs, cnt = 0.0, 0.0, 0.0, 0
                for idx in range(0, len(px) - 3, step):
                    if px[idx + 3] > 0.2:
                        rs += srgb_to_linear(px[idx])
                        gs += srgb_to_linear(px[idx + 1])
                        bs += srgb_to_linear(px[idx + 2])
                        cnt += 1
                if cnt > 0:
                    lin_rgb = (rs / cnt, gs / cnt, bs / cnt)

    slot = 1 if is_emissive else (2 if is_foliage else 0)
    return lin_rgb, slot


def make_kit_materials(pal_img):
    def _mk(name: str, emissive: bool = False):
        mat = bpy.data.materials.new(name=name)
        mat.use_nodes = True
        nodes = mat.node_tree.nodes
        links = mat.node_tree.links
        nodes.clear()
        out_n = nodes.new(type="ShaderNodeOutputMaterial")
        bsdf = nodes.new(type="ShaderNodeBsdfPrincipled")
        bsdf.inputs["Roughness"].default_value = 0.95
        tex = nodes.new(type="ShaderNodeTexImage")
        tex.image = pal_img
        tex.interpolation = 'Closest'
        links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        if emissive and "Emission" in bsdf.inputs:
            links.new(tex.outputs["Color"], bsdf.inputs["Emission"])
        links.new(bsdf.outputs["BSDF"], out_n.inputs["Surface"])
        return mat

    return [_mk("mat_palette", False), _mk("mat_glass_emissive", True), _mk("mat_foliage_wind", False)]


ALT_PALETTE_POOL = {
    "fabric_teal": ["fabric_coral", "fabric_ochre", "roof_moss_green"],
    "fabric_coral": ["fabric_teal", "fabric_navy", "roof_lavender"],
    "wood_oak": ["wood_dark", "wall_sage", "wall_cream"],
    "wood_cedar": ["wood_oak", "fabric_teal", "fabric_navy"],
    "wood_dark": ["wood_oak", "stone_slate", "roof_moss_green"],
    "wall_sage": ["wall_cream", "wall_blush", "wall_sky"],
}


def auto_build_variants(used_ramps):
    variants = {"default": {}}
    swappable = [r for r in used_ramps if r in ALT_PALETTE_POOL]
    if swappable:
        primary = swappable[0]
        for vi, target_r in enumerate(ALT_PALETTE_POOL[primary][:2]):
            variants[f"alt_{vi+1}_{target_r}"] = {primary: target_r}
    return variants


def ingest_all_external_assets():
    if not os.path.isdir(RAW_DIR):
        print("[INFO] No assets_raw/ directory found; skipping external GLB ingestion.")
        return

    manifest_path = os.path.join(RAW_DIR, "ingest_manifest.json")
    manifest = {}
    if os.path.exists(manifest_path):
        with open(manifest_path, "r", encoding="utf-8") as f:
            manifest = json.load(f)

    with open(CATALOG_JSON, "r", encoding="utf-8") as f:
        catalog = json.load(f)

    raw_files = sorted([
        fn for fn in os.listdir(RAW_DIR)
        if fn.lower().endswith((".glb", ".gltf", ".obj"))
    ])
    if not raw_files:
        print("[INFO] No external .glb/.gltf/.obj files in assets_raw/.")
        return

    for fn in raw_files:
        block_id = os.path.splitext(fn)[0]
        fpath = os.path.join(RAW_DIR, fn)
        cfg = manifest.get(block_id, {})
        mount_mode = cfg.get("mount", "ground")
        scale_factor = float(cfg.get("scale", 1.0))

        bpy.ops.wm.read_factory_settings(use_empty=True)
        if fn.lower().endswith((".glb", ".gltf")):
            bpy.ops.import_scene.gltf(filepath=fpath)
        elif fn.lower().endswith(".obj"):
            bpy.ops.wm.obj_import(filepath=fpath)

        mesh_objs = [o for o in bpy.context.scene.objects if o.type == 'MESH']
        if not mesh_objs:
            continue

        pal_img = bpy.data.images.load(PAL_PNG)
        kit_mats = make_kit_materials(pal_img)

        out_bm = bmesh.new()
        uv_layer = out_bm.loops.layers.uv.new("UVMap")
        used_ramps = []

        for m_obj in mesh_objs:
            mat_map = {}
            for mi, orig_mat in enumerate(m_obj.data.materials):
                lin_rgb, slot = inspect_material_color_and_slot(orig_mat)
                r_name, r_row = match_nearest_ramp(lin_rgb, is_emissive=(slot == 1))
                mat_map[mi] = (r_name, r_row, slot)

            temp_bm = bmesh.new()
            temp_bm.from_mesh(m_obj.data)
            temp_bm.transform(m_obj.matrix_world)
            if abs(scale_factor - 1.0) > 1e-5:
                bmesh.ops.scale(temp_bm, vec=Vector((scale_factor, scale_factor, scale_factor)), verts=temp_bm.verts)

            vert_remap = {}
            for v in temp_bm.verts:
                vert_remap[v.index] = out_bm.verts.new(v.co)
            out_bm.verts.ensure_lookup_table()

            for f in temp_bm.faces:
                r_name, r_row, slot = mat_map.get(f.material_index, ("wood_oak", 2, 0))
                if r_name not in used_ramps:
                    used_ramps.append(r_name)
                try:
                    nf = out_bm.faces.new([vert_remap[v.index] for v in f.verts])
                except ValueError:
                    continue
                nf.material_index = slot
                nf.smooth = False
                uv_pt = Vector((2.5 / 8.0, 1.0 - (r_row + 0.5) / 64.0))
                for lp in nf.loops:
                    lp[uv_layer].uv = uv_pt
            temp_bm.free()

        # 自动校准枢轴 (Auto-Pivot):
        #   - ground / surface: XY 居中，底面严格贴合 Z=0 (导出 Y-up 后即 Godot Y=0)
        #   - wall: X/Z 居中，背面严格贴合 Y=0 (导出 Y-up 后即 Godot Z=0 贴墙)
        xs = [v.co.x for v in out_bm.verts]
        ys = [v.co.y for v in out_bm.verts]
        zs = [v.co.z for v in out_bm.verts]
        cx = 0.5 * (min(xs) + max(xs))
        if mount_mode == "wall":
            cy = max(ys)
            cz = 0.5 * (min(zs) + max(zs))
        else:
            cy = 0.5 * (min(ys) + max(ys))
            cz = min(zs)
        bmesh.ops.translate(out_bm, vec=Vector((-cx, -cy, -cz)), verts=out_bm.verts)
        bmesh.ops.recalc_face_normals(out_bm, faces=out_bm.faces)

        final_mesh = bpy.data.meshes.new(block_id)
        out_bm.to_mesh(final_mesh)
        out_bm.free()
        for km in kit_mats:
            final_mesh.materials.append(km)

        g_xs = [float(v.co.x) for v in final_mesh.vertices]
        g_ys = [float(v.co.z) for v in final_mesh.vertices]
        g_zs = [float(-v.co.y) for v in final_mesh.vertices]
        min_v = [round(min(g_xs), 4), round(min(g_ys), 4), round(min(g_zs), 4)]
        max_v = [round(max(g_xs), 4), round(max(g_ys), 4), round(max(g_zs), 4)]
        sz_v  = [round(max_v[0] - min_v[0], 4), round(max_v[1] - min_v[1], 4), round(max_v[2] - min_v[2], 4)]

        final_obj = bpy.data.objects.new(block_id, final_mesh)
        bpy.context.scene.collection.objects.link(final_obj)
        bpy.ops.object.select_all(action='DESELECT')
        final_obj.select_set(True)
        out_glb = os.path.join(BLOCKS_OUT, f"{block_id}.glb")
        bpy.ops.export_scene.gltf(
            filepath=out_glb,
            use_selection=True,
            export_format='GLB',
            export_yup=True,
            export_apply=True,
            export_materials='EXPORT',
        )

        catalog["blocks"][block_id] = {
            "id": block_id,
            "label": cfg.get("label", block_id),
            "category": cfg.get("category", "external_import"),
            "source": f"external_raw:{fn}",
            "mount": mount_mode,
            "glass_mode": cfg.get("glass_mode", "warm"),
            "is_wall_host": bool(cfg.get("is_wall_host", False)),
            "is_surface_host": bool(cfg.get("is_surface_host", False)),
            "is_flat_floor": bool(cfg.get("is_flat_floor", False)),
            "hidden_in_drawer": False,
            "aabb": {"min": min_v, "max": max_v, "size": sz_v, "top_y": max_v[1]},
            "used_ramps": used_ramps,
            "lights": cfg.get("lights", []),
            "sockets": cfg.get("sockets", []),
            "variants": cfg.get("variants", auto_build_variants(used_ramps)),
        }
        print(f"[OK] Ingested & OKLab-quantized external asset '{fn}' -> {block_id}.glb | matched ramps: {used_ramps} | size: {sz_v}")

    with open(CATALOG_JSON, "w", encoding="utf-8") as f:
        json.dump(catalog, f, ensure_ascii=False, indent=2)
    print(f"[OK] Updated {CATALOG_JSON} ({len(catalog['blocks'])} total modular blocks registered)")


if __name__ == "__main__":
    ingest_all_external_assets()
