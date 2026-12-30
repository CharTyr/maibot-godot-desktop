"""
Mai Valley v3 (r4 / HomeBundle v2) · 外部 3D 资产一键量化、1500 面预算收敛、MVPM 导出与自动注册器 (03_ingest_external_glb.py)
核心作用:
  彻底打通 Shapr3D / Blender / Blockbench / AI 3D 生图工具 -> Mai Valley 3D 像素化资产与串门跨机同步管线！
  只需将任意标准 RGB / 顶点色 / 贴图材质的 .glb / .gltf / .obj 丢入 assets_raw/:
    1. 自动三角化并在超预算 (> 1,500 三角面) 时挂载 Blender DECIMATE 自动坍缩减面，展平 Low-Poly 硬边法线
    2. 自动提取每个三角面/多边形的真实颜色 (材质 Base Color / 贴图均值 / 顶点色)，在感知均匀的 OKLab 色彩空间中匹配最近的 Mai Valley 39×5 五阶调色板色带 (杜绝 #000000!)
    3. 自动识别发光材质槽 (mat_glass_emissive) 与植被材质槽 (mat_foliage_wind)，将所有面 UV 单点坍缩至 mai_valley_ramps_8x64.png
    4. 自动对齐枢轴 (地面/桌面物件自动底面居中贴地 y=0；墙挂物件自动背面贴墙 z=0)
    5. 导出标准化 .glb 至 godot/assets/blocks/，同步导出紧凑无贴图 .mvpm (PaletteMeshBlob v1) 至 godot/assets/mvpm/，写入 mvpm_sha256 与 tri_count 至 block_catalog.json!
"""
import hashlib
import json
import math
import os
import struct
import bpy
import bmesh
from mathutils import Vector

V3_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
RAW_DIR = os.environ.get("MAI_VALLEY_RAW_DIR", os.path.join(V3_ROOT, "assets_raw"))
GODOT_DIR = os.path.join(V3_ROOT, "godot")
PAL_PNG = os.path.join(GODOT_DIR, "assets/palette/mai_valley_ramps_8x64.png")
PAL_JSON = os.path.join(GODOT_DIR, "assets/palette/palette_lookup.json")
BLOCKS_OUT = os.path.join(GODOT_DIR, "assets/blocks")
MVPM_OUT = os.environ.get("MAI_VALLEY_MVPM_OUT", os.path.join(GODOT_DIR, "assets/mvpm"))
CATALOG_JSON = os.environ.get("MAI_VALLEY_CATALOG_JSON", os.path.join(GODOT_DIR, "assets/catalog/block_catalog.json"))
ONLY_BLOCKS = set(filter(None, os.environ.get("MAI_VALLEY_ONLY_BLOCKS", "").split(",")))

MAX_CUSTOM_TRIS = 1500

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
    if r_name == "outline" or r_name.startswith("skin_"):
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


def _quant_u16(val: float, min_v: float, span_v: float) -> int:
    if span_v <= 1e-6:
        return 0
    t = max(0.0, min(1.0, (val - min_v) / span_v))
    return max(0, min(65535, int(round(t * 65535.0))))


def _quant_i8(c: float) -> int:
    return max(-127, min(127, int(round(max(-1.0, min(1.0, c)) * 127.0))))


def encode_mvpm_v1(final_mesh, min_v, max_v, cfg: dict, mount_mode: str) -> bytes:
    """将已对齐枢轴的 Blender 网格编码为与 ValleyPaletteMesh (mvpm_v1) 严格字节兼容的二进制块。"""
    glass_code = {"warm": 0, "greenhouse": 1, "sky": 2}.get(cfg.get("glass_mode", "warm"), 0)
    mount_code = {"ground": 0, "surface": 1, "wall": 2}.get(mount_mode, 0)
    is_surf_host = bool(cfg.get("is_surface_host", False))
    is_wall_host = bool(cfg.get("is_wall_host", False))
    is_flat_floor = bool(cfg.get("is_flat_floor", False))

    flags = (glass_code & 0x03) | ((mount_code & 0x03) << 2)
    if is_surf_host:
        flags |= (1 << 4)
    if is_wall_host:
        flags |= (1 << 5)
    if is_flat_floor:
        flags |= (1 << 6)

    span_x = max(float(max_v[0] - min_v[0]), 0.002)
    span_y = max(float(max_v[1] - min_v[1]), 0.002)
    span_z = max(float(max_v[2] - min_v[2]), 0.002)

    final_mesh.calc_loop_triangles()
    uv_data = final_mesh.uv_layers.active.data if final_mesh.uv_layers.active else None

    tri_blobs = []
    for lt in final_mesh.loop_triangles:
        if len(tri_blobs) >= MAX_CUSTOM_TRIS:
            break
        v_indices = lt.vertices
        b0 = final_mesh.vertices[v_indices[0]].co
        b1 = final_mesh.vertices[v_indices[1]].co
        b2 = final_mesh.vertices[v_indices[2]].co

        # Blender Z-up (x, y, z) -> Godot Y-up (x, z, -y)，并将 CCW (b0, b1, b2) 转为 Godot CW (g0, g2, g1)
        g0 = Vector((float(b0.x), float(b0.z), float(-b0.y)))
        g1 = Vector((float(b2.x), float(b2.z), float(-b2.y)))
        g2 = Vector((float(b1.x), float(b1.z), float(-b1.y)))

        fc = (g2 - g0).cross(g1 - g0)
        if fc.length <= 1e-6:
            continue
        bn = lt.normal
        gn = Vector((float(bn.x), float(bn.z), float(-bn.y)))
        if gn.length_squared < 1e-6:
            gn = fc.normalized()
        else:
            gn = gn.normalized()
            if fc.dot(gn) < 0.0:
                g1, g2 = g2, g1

        slot = max(0, min(2, int(lt.material_index)))
        ramp_row = 2
        step_col = 2
        if uv_data is not None:
            uv0 = uv_data[lt.loops[0]].uv
            # Blender V 轴自下而上: uv.y = 1.0 - (r_row + 0.5) / 64.0
            ramp_row = max(1, min(38, int(floor_eps := math.floor((1.0 - float(uv0.y)) * 64.0 + 1e-4))))
            step_col = max(0, min(4, int(math.floor(float(uv0.x) * 8.0 + 1e-4))))

        tri_blobs.append(
            struct.pack(
                "<9H3bBB",
                _quant_u16(g0.x, min_v[0], span_x),
                _quant_u16(g0.y, min_v[1], span_y),
                _quant_u16(g0.z, min_v[2], span_z),
                _quant_u16(g1.x, min_v[0], span_x),
                _quant_u16(g1.y, min_v[1], span_y),
                _quant_u16(g1.z, min_v[2], span_z),
                _quant_u16(g2.x, min_v[0], span_x),
                _quant_u16(g2.y, min_v[1], span_y),
                _quant_u16(g2.z, min_v[2], span_z),
                _quant_i8(gn.x),
                _quant_i8(gn.y),
                _quant_i8(gn.z),
                ramp_row,
                ((slot & 0x03) << 4) | (step_col & 0x07),
            )
        )

    planes = cfg.get("surface_planes", [])[:6]
    if is_surf_host and not planes:
        planes = [{
            "y": float(max_v[1]),
            "min_x": float(min_v[0]) + 0.02,
            "max_x": float(max_v[0]) - 0.02,
            "min_z": float(min_v[2]) + 0.02,
            "max_z": float(max_v[2]) - 0.02,
        }]

    header = struct.pack(
        "<4sHHHBB6f",
        b"MVPM",
        1,
        flags,
        len(tri_blobs),
        0,
        len(planes),
        float(min_v[0]),
        float(min_v[1]),
        float(min_v[2]),
        span_x,
        span_y,
        span_z,
    )
    plane_blobs = [
        struct.pack(
            "<5f",
            float(p.get("y", max_v[1])),
            float(p.get("min_x", min_v[0])),
            float(p.get("max_x", max_v[0])),
            float(p.get("min_z", min_v[2])),
            float(p.get("max_z", max_v[2])),
        )
        for p in planes
    ]
    return header + b"".join(tri_blobs) + b"".join(plane_blobs)


def ingest_all_external_assets():
    if not os.path.isdir(RAW_DIR):
        print("[INFO] No assets_raw/ directory found; skipping external GLB ingestion.")
        return

    os.makedirs(MVPM_OUT, exist_ok=True)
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
        if ONLY_BLOCKS and block_id not in ONLY_BLOCKS:
            continue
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
            bmesh.ops.triangulate(temp_bm, faces=temp_bm.faces)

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

        raw_tri_cnt = len(out_bm.faces)
        final_mesh = bpy.data.meshes.new(block_id)
        out_bm.to_mesh(final_mesh)
        out_bm.free()
        for km in kit_mats:
            final_mesh.materials.append(km)

        final_obj = bpy.data.objects.new(block_id, final_mesh)
        bpy.context.scene.collection.objects.link(final_obj)

        # HomeBundle v2 单件硬预算门禁: 若外部高模超出 1,500 三角面，自动挂载 DECIMATE 坍缩减面并重新拍平硬边法线!
        if raw_tri_cnt > MAX_CUSTOM_TRIS:
            dec_mod = final_obj.modifiers.new(name="MV_Decimate", type='DECIMATE')
            dec_mod.decimate_type = 'COLLAPSE'
            dec_mod.ratio = max(0.02, float(MAX_CUSTOM_TRIS - 4) / float(raw_tri_cnt))
            bpy.context.view_layer.objects.active = final_obj
            bpy.ops.object.modifier_apply(modifier=dec_mod.name)
            dec_bm = bmesh.new()
            dec_bm.from_mesh(final_obj.data)
            bmesh.ops.triangulate(dec_bm, faces=dec_bm.faces)
            for df in dec_bm.faces:
                df.smooth = False
            bmesh.ops.recalc_face_normals(dec_bm, faces=dec_bm.faces)
            dec_bm.to_mesh(final_obj.data)
            dec_bm.free()
            final_mesh = final_obj.data

        g_xs = [float(v.co.x) for v in final_mesh.vertices]
        g_ys = [float(v.co.z) for v in final_mesh.vertices]
        g_zs = [float(-v.co.y) for v in final_mesh.vertices]
        min_v = [round(min(g_xs), 4), round(min(g_ys), 4), round(min(g_zs), 4)]
        max_v = [round(max(g_xs), 4), round(max(g_ys), 4), round(max(g_zs), 4)]
        sz_v  = [round(max_v[0] - min_v[0], 4), round(max_v[1] - min_v[1], 4), round(max_v[2] - min_v[2], 4)]

        mvpm_bytes = encode_mvpm_v1(final_mesh, min_v, max_v, cfg, mount_mode)
        out_mvpm = os.path.join(MVPM_OUT, f"{block_id}.mvpm")
        with open(out_mvpm, "wb") as mf:
            mf.write(mvpm_bytes)
        mvpm_sha256 = "sha256:" + hashlib.sha256(b"mv_pm_v1:" + mvpm_bytes).hexdigest()
        tri_count = struct.unpack_from("<H", mvpm_bytes, 8)[0]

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

        entry_d = {
            "id": block_id,
            "label": cfg.get("label", block_id),
            "category": cfg.get("category", "external_import"),
            "source": f"external_raw:{fn}",
            "mvpm_path": f"res://assets/mvpm/{block_id}.mvpm",
            "mvpm_sha256": mvpm_sha256,
            "tri_count": int(tri_count),
            "mount": mount_mode,
            "rotatable": bool(cfg.get("rotatable", mount_mode != "wall")),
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
        if cfg.get("surface_planes"):
            entry_d["surface_planes"] = cfg["surface_planes"]
        catalog["blocks"][block_id] = entry_d
        print(
            f"[OK] Ingested & OKLab-quantized '{fn}' -> {block_id}.glb + {len(mvpm_bytes)}B .mvpm "
            f"({tri_count} tris, {mvpm_sha256[:19]}...) | ramps: {used_ramps}"
        )

    with open(CATALOG_JSON, "w", encoding="utf-8") as f:
        json.dump(catalog, f, ensure_ascii=False, indent=2)
    print(f"[OK] Updated {CATALOG_JSON} ({len(catalog['blocks'])} total modular blocks registered)")


if __name__ == "__main__":
    ingest_all_external_assets()
