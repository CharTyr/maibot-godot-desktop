"""
Mai Valley v3 (r3) · 纯场景与精修模块化 3D 资产母库生成脚本 (42 件精修 .glb 资产)
设计准则:
  1. 彻底剥离玩法道具，专注建筑体块、生活细节与大尺度独立室内空间
  2. 统一世界标尺 1.0m = 16px，全部 UV 单点锁定到 mai_valley_ramps_8x64.png 五阶色带
  3. 室外建筑增加门廊挑檐、屋顶石烟囱、带百叶窗花箱窗、花园木栅栏
  4. 独立室内采用 13m x 8.2m (起居餐厨大厅) 与 11.2m x 7.6m (鼠尾草绿护墙板书房卧室) 宽敞尺度
"""
import json
import math
import os
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

V3_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
GODOT_DIR = os.path.join(V3_ROOT, "godot")
PAL_PNG = os.path.join(GODOT_DIR, "assets/palette/mai_valley_ramps_8x64.png")
PAL_JSON = os.path.join(GODOT_DIR, "assets/palette/palette_lookup.json")
BLOCKS_OUT = os.path.join(GODOT_DIR, "assets/blocks")
BLEND_OUT = os.path.join(V3_ROOT, "blender/mai_valley_kit_v3.blend")
ONLY_BLOCKS = set(filter(None, os.environ.get("MAI_VALLEY_ONLY_BLOCKS", "").split(",")))

with open(PAL_JSON, "r", encoding="utf-8") as f:
    PAL_DATA = json.load(f)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'
scene.unit_settings.scale_length = 1.0

pal_img = bpy.data.images.load(PAL_PNG)


def _supported_gltf_export_formats():
    """Return formats exposed by the installed Blender glTF exporter.

    Blender 5.3 hides GLTF_EMBEDDED unless the add-on preference enables it,
    while older Blender releases may expose it by default.  Ask the exporter
    for its dynamic enum first, then keep an RNA fallback for custom add-on
    builds where the helper is unavailable.
    """
    try:
        import io_scene_gltf2
        return {item[0] for item in io_scene_gltf2.get_format_items(bpy.context.scene, bpy.context)}
    except (ImportError, AttributeError, KeyError, TypeError):
        try:
            prop = bpy.ops.export_scene.gltf.get_rna_type().properties["export_format"]
            return {item.identifier for item in prop.enum_items}
        except (AttributeError, KeyError, TypeError):
            return set()


GLTF_EXPORT_FORMATS = _supported_gltf_export_formats()

def make_standard_material(name: str, emissive: bool = False):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    nodes.clear()

    out_node = nodes.new(type="ShaderNodeOutputMaterial")
    bsdf = nodes.new(type="ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.95
    if "Specular" in bsdf.inputs:
        bsdf.inputs["Specular"].default_value = 0.0

    tex = nodes.new(type="ShaderNodeTexImage")
    tex.image = pal_img
    tex.interpolation = 'Closest'

    links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if emissive and "Emission" in bsdf.inputs:
        links.new(tex.outputs["Color"], bsdf.inputs["Emission"])
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = 2.0
    links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])
    return mat

MAT_PALETTE = make_standard_material("mat_palette", emissive=False)
MAT_GLASS = make_standard_material("mat_glass_emissive", emissive=True)
MAT_FOLIAGE = make_standard_material("mat_foliage_wind", emissive=False)


EXPORTED_METRICS = {}

# r8 二头身角色 (46px = 2.875m 高, 臀裙宽 1.45m, 头宽 2.25m) 专属家具/门桥人机工学比例校准表 (Blender X宽, Y深, Z高)
CHIBI_SCALE_XYZ = {
    # 室内起居与卧室家具
    "in_sofa_plush":            (1.48, 1.54, 1.44),
    "in_armchair_coral":        (1.84, 1.54, 1.44),
    "in_coffee_table_set":      (1.38, 1.38, 1.34),
    "in_hearth_grand":          (1.36, 1.34, 1.26),
    "in_rug_parlor_large":      (1.38, 1.42, 1.25),
    "in_rug_sage_large":        (1.36, 1.40, 1.25),
    "in_bed_wide":              (1.54, 1.46, 1.38),
    "in_nightstand_wood":       (1.42, 1.42, 1.42),
    "in_wooden_trunk":          (1.42, 1.42, 1.38),
    "in_gramophone":            (1.36, 1.36, 1.36),
    "in_floor_lamp":            (1.22, 1.22, 1.18),
    "in_planter_tall":          (1.34, 1.34, 1.34),
    # 餐厨与书房家具
    "in_kitchen_counter":       (1.36, 1.40, 1.34),
    "in_stove_castiron":        (1.38, 1.38, 1.34),
    "in_dining_table_round":    (1.42, 1.42, 1.36),
    "in_chair_wood":            (1.80, 1.62, 1.42),
    "in_bookcase_double":       (1.36, 1.40, 1.34),
    "in_writing_desk":          (1.40, 1.42, 1.36),
    "in_potting_bench":         (1.26, 1.32, 1.32),
    # 室内采光窗、墙挂与桌面叠放微积木
    "in_window_curtains_large": (1.32, 1.32, 1.32),
    "in_wall_shelf_dishes":     (1.32, 1.34, 1.34),
    "wall_painting_landscape":  (1.34, 1.34, 1.34),
    "wall_clock_pendulum":      (1.34, 1.34, 1.34),
    "wall_coat_rack":           (1.34, 1.34, 1.34),
    "wall_banner_tapestry":     (1.34, 1.34, 1.34),
    "prop_teapot_cups":         (1.34, 1.34, 1.34),
    "prop_book_stack":          (1.34, 1.34, 1.34),
    "prop_table_lamp":          (1.36, 1.36, 1.36),
    "prop_potted_herb":         (1.34, 1.34, 1.34),
    "prop_bread_basket":        (1.34, 1.34, 1.34),
    # 室外庭院桌椅、花房、正门与微拱溪桥
    "prop_garden_bench":        (1.42, 1.50, 1.34),
    "prop_tea_table":           (1.32, 1.34, 1.26),
    "prop_flowerpots":          (1.26, 1.26, 1.26),
    "prop_mailbox":             (1.00, 1.00, 0.96),
    "prop_clothesline":         (1.22, 1.22, 1.24),
    "fence_wood_2m":            (1.00, 1.15, 1.22),
    "wood_bridge_3m":           (1.10, 1.24, 1.22),
    "greenhouse_base_3m":       (1.18, 1.18, 1.20),
    "greenhouse_roof_3m":       (1.18, 1.18, 1.20),
    "door_oak_entry":           (1.08, 1.08, 0.96),
    "porch_awning_2m":          (1.14, 1.14, 1.08),
}


class BlockBuilder:
    def __init__(self, name: str):
        self.name = name
        self.bm = bmesh.new()
        self.uv_layer = self.bm.loops.layers.uv.new("UVMap")
        self.mats = [MAT_PALETTE, MAT_GLASS, MAT_FOLIAGE]
        self.used_ramps = []

    def _ramp_uv(self, ramp_name: str, step_col: int = 2):
        if ramp_name not in self.used_ramps:
            self.used_ramps.append(ramp_name)
        row = PAL_DATA["ramps"][ramp_name]["row"]
        u = (step_col + 0.5) / 8.0
        v = 1.0 - (row + 0.5) / 64.0
        return Vector((u, v))

    def add_chamfer_box(self, size_xyz, center_xyz, ramp_name: str, bevel_w: float = 0.035, mat_idx: int = 0, rot_euler=(0.0, 0.0, 0.0), step_col: int = 2, smooth: bool = False):
        """高精雕倒角体块: 通过 bmesh.ops.bevel 切出 45° 微倒角棱面，在 1px 法线描边与五阶光影下呈现细腻木作/软垫高光边！"""
        sx, sy, sz = size_xyz
        prev_verts = set(self.bm.verts)
        ret = bmesh.ops.create_cube(self.bm, size=1.0)
        verts = ret["verts"]
        mat_scale = Matrix.Diagonal((sx, sy, sz, 1.0))
        bmesh.ops.transform(self.bm, matrix=mat_scale, verts=verts)
        vert_set_init = set(verts)
        edges = [e for e in self.bm.edges if all(v in vert_set_init for v in e.verts)]
        bw = min(bevel_w, min(sx, sy, sz) * 0.28)
        bmesh.ops.bevel(self.bm, geom=edges, offset=bw, segments=1, affect='EDGES')
        all_verts = [v for v in self.bm.verts if v not in prev_verts and v.is_valid]
        mat_rot = Euler(rot_euler, 'XYZ').to_matrix().to_4x4() if any(abs(a) > 1e-6 for a in rot_euler) else Matrix.Identity(4)
        mat_trans = Matrix.Translation(Vector(center_xyz))
        bmesh.ops.transform(self.bm, matrix=mat_trans @ mat_rot, verts=all_verts)

        uv_pt = self._ramp_uv(ramp_name, step_col=step_col)
        vset = set(all_verts)
        for face in self.bm.faces:
            if all(v in vset for v in face.verts):
                face.material_index = mat_idx
                face.smooth = smooth
                for loop in face.loops:
                    loop[self.uv_layer].uv = uv_pt

    def add_box(self, size_xyz, center_xyz, ramp_name: str, mat_idx: int = 0, rot_euler=(0.0, 0.0, 0.0), step_col: int = 2):
        sx, sy, sz = size_xyz
        ret = bmesh.ops.create_cube(self.bm, size=1.0)
        verts = ret["verts"]
        mat_scale = Matrix.Diagonal((sx, sy, sz, 1.0))
        mat_rot = Euler(rot_euler, 'XYZ').to_matrix().to_4x4() if any(abs(a) > 1e-6 for a in rot_euler) else Matrix.Identity(4)
        mat_trans = Matrix.Translation(Vector(center_xyz))
        bmesh.ops.transform(self.bm, matrix=mat_trans @ mat_rot @ mat_scale, verts=verts)

        uv_pt = self._ramp_uv(ramp_name, step_col=step_col)
        vert_set = set(verts)
        for face in self.bm.faces:
            if all(v in vert_set for v in face.verts):
                face.material_index = mat_idx
                face.smooth = False
                for loop in face.loops:
                    loop[self.uv_layer].uv = uv_pt

    def add_foliage_puff(self, radii_xyz, center_xyz, ramp_name: str, mat_idx: int = 2, subdiv: int = 2, wobble: float = 0.09, step_col: int = 2):
        """
        SUMMERHOUSE / 吉卜力核心植被技法: 球面法线传递团簇树冠 (Spherical-Normal Cloud Puff)
        使用低模二十面体球 + 确定性有机起伏，并开启 face.smooth = True 导出平滑径向球面法线，
        使 outline_post.gdshader 仅在外轮廓绘制 1px #422A2D 描边，内部完全消除死板方块黑线，呈现油画般五阶暖阳冷影过渡！
        """
        ret = bmesh.ops.create_icosphere(self.bm, subdivisions=subdiv, radius=1.0)
        verts = ret["verts"]
        rx, ry, rz = radii_xyz
        cx, cy, cz = center_xyz
        for v in verts:
            p = v.co
            n_val = math.sin(p.x * 3.7 + cx * 1.9) * math.cos(p.y * 3.1 + cy * 1.7) + 0.5 * math.sin(p.z * 4.3 + cz)
            s = 1.0 + wobble * n_val
            # 底部略微压平使其更有云朵团簇体积重量感
            z_squash = 0.82 if p.z < 0.0 else 1.04
            v.co = Vector((cx + p.x * rx * s, cy + p.y * ry * s, cz + p.z * rz * s * z_squash))

        uv_pt = self._ramp_uv(ramp_name, step_col=step_col)
        vert_set = set(verts)
        for face in self.bm.faces:
            if all(v in vert_set for v in face.verts):
                face.material_index = mat_idx
                face.smooth = True
                for loop in face.loops:
                    loop[self.uv_layer].uv = uv_pt

    def add_tapered_limb(self, r_bot: float, r_top: float, p_start, p_end, ramp_name: str, sides: int = 6, mat_idx: int = 0, smooth: bool = False, step_col: int = 2):
        """有机锥度树干、分叉树枝、芦苇秆与圆锥松冠层"""
        p0 = Vector(p_start)
        p1 = Vector(p_end)
        diff = p1 - p0
        length = max(diff.length, 0.02)
        mid = (p0 + p1) * 0.5
        ret = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=True,
            segments=sides,
            radius1=r_bot,
            radius2=r_top,
            depth=length,
        )
        verts = ret["verts"]
        z_axis = Vector((0.0, 0.0, 1.0))
        rot_q = z_axis.rotation_difference(diff.normalized())
        mat_xf = Matrix.Translation(mid) @ rot_q.to_matrix().to_4x4()
        bmesh.ops.transform(self.bm, matrix=mat_xf, verts=verts)

        uv_pt = self._ramp_uv(ramp_name, step_col=step_col)
        vert_set = set(verts)
        for face in self.bm.faces:
            if all(v in vert_set for v in face.verts):
                face.material_index = mat_idx
                face.smooth = smooth
                for loop in face.loops:
                    loop[self.uv_layer].uv = uv_pt

    def add_rock_poly(self, radii_xyz, center_xyz, ramp_name: str, seed_phase: float = 0.0, mat_idx: int = 0):
        """低多边形硬边切面青苔岩石 / 地块山崖体 (face.smooth = False 保留干脆岩石折角高光)"""
        ret = bmesh.ops.create_icosphere(self.bm, subdivisions=1, radius=1.0)
        verts = ret["verts"]
        rx, ry, rz = radii_xyz
        cx, cy, cz = center_xyz
        for v in verts:
            p = v.co
            d = 1.0 + 0.18 * math.sin(p.x * 2.9 + seed_phase) * math.cos(p.y * 3.3 - seed_phase)
            zz = max(-0.72, p.z) # 底部削平稳固贴地
            v.co = Vector((cx + p.x * rx * d, cy + p.y * ry * d, cz + zz * rz * d))
        uv_pt = self._ramp_uv(ramp_name, step_col=2)
        vert_set = set(verts)
        for face in self.bm.faces:
            if all(v in vert_set for v in face.verts):
                face.material_index = mat_idx
                face.smooth = False
                for loop in face.loops:
                    loop[self.uv_layer].uv = uv_pt

    def add_prism_gable(self, width_x: float, depth_y: float, height_z: float, base_z: float, ramp_name: str, mat_idx: int = 0):
        hx = width_x * 0.5
        hy = depth_y * 0.5
        v0 = self.bm.verts.new((-hx, -hy, base_z))
        v1 = self.bm.verts.new(( hx, -hy, base_z))
        v2 = self.bm.verts.new(( 0.0, -hy, base_z + height_z))
        v3 = self.bm.verts.new((-hx,  hy, base_z))
        v4 = self.bm.verts.new(( hx,  hy, base_z))
        v5 = self.bm.verts.new(( 0.0,  hy, base_z + height_z))
        faces = [
            self.bm.faces.new((v0, v2, v1)),
            self.bm.faces.new((v3, v4, v5)),
            self.bm.faces.new((v0, v1, v4, v3)),
            self.bm.faces.new((v0, v3, v5, v2)),
            self.bm.faces.new((v1, v2, v5, v4)),
        ]
        uv_pt = self._ramp_uv(ramp_name, step_col=2)
        for f in faces:
            f.material_index = mat_idx
            f.smooth = False
            for loop in f.loops:
                loop[self.uv_layer].uv = uv_pt

    def _finish_mesh(self, block_name):
        if block_name in CHIBI_SCALE_XYZ:
            sx_c, sy_c, sz_c = CHIBI_SCALE_XYZ[block_name]
            bmesh.ops.scale(self.bm, vec=Vector((sx_c, sy_c, sz_c)), verts=self.bm.verts)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        for m in self.mats:
            mesh.materials.append(m)

        return mesh

    def finish_and_export(self, collection, inset=None):
        mesh = self._finish_mesh(self.name)
        # Measure exact Godot-space AABB: Blender (x, y, z) -> glTF Y-up Godot (x, z, -y)
        xs, ys, zs = [], [], []
        for v in mesh.vertices:
            xs.append(float(v.co.x))
            ys.append(float(v.co.z))
            zs.append(float(-v.co.y))
        if not xs:
            xs, ys, zs = [0.0], [0.0], [0.0]
        min_v = [round(min(xs), 4), round(min(ys), 4), round(min(zs), 4)]
        max_v = [round(max(xs), 4), round(max(ys), 4), round(max(zs), 4)]
        sz_v  = [round(max_v[0] - min_v[0], 4), round(max_v[1] - min_v[1], 4), round(max_v[2] - min_v[2], 4)]
        EXPORTED_METRICS[self.name] = {
            "aabb": {
                "min": min_v,
                "max": max_v,
                "size": sz_v,
                "top_y": max_v[1],
            },
            "used_ramps": list(self.used_ramps),
        }

        obj = bpy.data.objects.new(self.name, mesh)
        collection.objects.link(obj)

        bpy.ops.object.select_all(action='DESELECT')
        obj.select_set(True)
        # Export switchable geometry inside the block bounds as a sibling.
        # Hiding the body for MultiMesh batching must not hide the inset.
        if inset is not None:
            detail = bpy.data.objects.new(inset.name, inset._finish_mesh(self.name))
            collection.objects.link(detail)
            detail.select_set(True)
            ramps = EXPORTED_METRICS[self.name]["used_ramps"]
            ramps.extend(r for r in inset.used_ramps if r not in ramps)
        if not ONLY_BLOCKS or self.name in ONLY_BLOCKS:
            out_gltf = os.path.join(BLOCKS_OUT, f"{self.name}.gltf")
            out_glb = os.path.join(BLOCKS_OUT, f"{self.name}.glb")
            if os.path.exists(out_gltf) and not os.path.exists(out_glb):
                if "GLTF_EMBEDDED" not in GLTF_EXPORT_FORMATS:
                    # These legacy files are single-file embedded glTF assets.
                    # GLTF_SEPARATE would add .bin/texture sidecars and change
                    # their contract, so preserve them on Blender builds that
                    # no longer expose the embedded format.
                    print(f"[SKIP] Preserved embedded legacy asset {out_gltf} (GLTF_EMBEDDED unavailable)")
                else:
                    bpy.ops.export_scene.gltf(
                        filepath=out_gltf,
                        use_selection=True,
                        export_format='GLTF_EMBEDDED',
                        export_yup=True,
                        export_apply=True,
                        export_materials='EXPORT',
                    )
            else:
                bpy.ops.export_scene.gltf(
                    filepath=out_glb,
                    use_selection=True,
                    export_format='GLB',
                    export_yup=True,
                    export_apply=True,
                    export_materials='EXPORT',
                )
        if inset is not None:
            detail.parent = obj  # Keep the pair together in the Blender kit.
        return obj


kit_col = bpy.data.collections.new("MaiValleyKitV3_R3")
scene.collection.children.link(kit_col)

# ==============================================================================
# PART 1: 室外聚落建筑与庭院精修资产 (Outdoor Architecture & Village Kit)
# ==============================================================================

# 1. 石砌墙根勒脚地基
b = BlockBuilder("stone_curb_4m")
b.add_box((4.16, 3.24, 0.95), (0.0, 0.0, 0.28), "stone_field")
for i, (sx, sh) in enumerate([(-1.58, 0.52), (-0.80, 0.46), (-0.02, 0.54), (0.76, 0.48), (1.54, 0.52)]):
    b.add_box((0.68, 0.16, sh), (sx, -1.62, 0.34), "stone_field" if i % 2 == 0 else "stone_warm")
for i, (sy, sh) in enumerate([(-1.05, 0.48), (-0.05, 0.52), (0.95, 0.46)]):
    b.add_box((0.16, 0.72, sh), (-2.08, sy, 0.34), "stone_warm" if i % 2 == 0 else "stone_field")
    b.add_box((0.16, 0.72, sh), ( 2.08, sy, 0.34), "stone_field" if i % 2 == 0 else "stone_warm")
b.finish_and_export(kit_col)

# 2. 实心精修半木筋灰泥主体墙 (无需妥协空心尺寸，四面立体木筋构架)
b = BlockBuilder("wall_timber_solid_4m")
b.add_box((3.96, 3.00, 3.30), (0.0, 0.0, 1.76), "wall_cream")
for px in (-1.94, 0.0, 1.94):
    b.add_box((0.26, 3.12, 3.24), (px, 0.0, 1.75), "wood_dark")
b.add_box((4.12, 3.16, 0.28), (0.0, 0.0, 3.42), "wood_oak")
b.add_box((4.08, 3.14, 0.22), (0.0, 0.0, 0.11), "wood_dark")
b.add_box((4.06, 3.10, 0.18), (0.0, 0.0, 1.48), "wood_dark")
for sy_face in (-1.505, 1.505):
    b.add_box((0.20, 0.12, 1.72), (-1.47, sy_face, 2.77), "wood_dark", rot_euler=(0.0, 0.56, 0.0))
    b.add_box((0.20, 0.12, 1.72), ( 1.47, sy_face, 2.77), "wood_dark", rot_euler=(0.0, -0.56, 0.0))
b.finish_and_export(kit_col)

# 3. 红陶瓦人字斜屋顶
b = BlockBuilder("roof_gable_terracotta_4m")
b.add_prism_gable(3.96, 3.04, 2.10, 0.0, "wall_cream")
slope_ang = math.atan2(2.10, 2.18)
for side in (-1, 1):
    ang = side * slope_ang
    cx, cz = side * 1.16, 1.14
    b.add_box((2.88, 3.68, 0.26), (cx, 0.0, cz), "roof_terracotta", rot_euler=(0.0, ang, 0.0))
    nx, nz = side * math.sin(slope_ang), math.cos(slope_ang)
    tx, tz = side * math.cos(slope_ang), -math.sin(slope_ang)
    for step_s in (-0.78, 0.0, 0.78):
        b.add_box((0.44, 3.72, 0.12), (cx + tx * step_s + nx * 0.14, 0.0, cz + tz * step_s + nz * 0.14), "roof_terracotta", rot_euler=(0.0, ang, 0.0))
b.add_box((0.38, 3.80, 0.34), (0.0, 0.0, 2.22), "roof_berry_red")
b.add_box((0.24, 3.74, 0.24), (-2.24, 0.0, 0.05), "wood_oak")
b.add_box((0.24, 3.74, 0.24), ( 2.24, 0.0, 0.05), "wood_oak")
b.finish_and_export(kit_col)

# 4. 青石板苔藓副屋单坡斜顶
b = BlockBuilder("roof_shed_slate_3m")
shed_ang = 0.36
b.add_box((3.85, 1.45, 0.58), (0.0, 0.75, 0.29), "wall_cream")
b.add_box((4.16, 3.68, 0.28), (0.0, -0.05, 0.96), "roof_slate_blue", rot_euler=(shed_ang, 0.0, 0.0))
for i, step_y in enumerate((-1.05, -0.30, 0.45, 1.12)):
    oz = 0.96 + step_y * math.sin(shed_ang) + 0.17
    oy = -0.05 + step_y * math.cos(shed_ang)
    rmp = "roof_moss_green" if i in (1, 3) else "roof_slate_blue"
    b.add_box((4.18, 0.44, 0.11), (0.0, oy, oz), rmp, rot_euler=(shed_ang, 0.0, 0.0))
b.add_box((4.20, 0.24, 0.24), (0.0, -1.72, 0.32), "wood_dark")
b.finish_and_export(kit_col)

# 5. 高精雕错缝野石双筒红陶烟囱
b = BlockBuilder("chimney_stone")
b.add_chamfer_box((0.88, 0.88, 1.82), (0.0, 0.0, 0.91), "stone_field", bevel_w=0.04)
for sz_z, rmp, ox in ((0.45, "stone_warm", -0.22), (0.95, "stone_slate", 0.20), (1.42, "stone_warm", -0.18)):
    b.add_chamfer_box((0.46, 0.94, 0.26), (ox, 0.0, sz_z), rmp, bevel_w=0.03)
b.add_chamfer_box((1.02, 1.02, 0.14), (0.0, 0.0, 1.84), "stone_slate", bevel_w=0.03)
b.add_chamfer_box((1.10, 1.10, 0.14), (0.0, 0.0, 1.96), "stone_warm", bevel_w=0.03)
for px, ph in ((-0.22, 2.34), (0.22, 2.26)):
    b.add_tapered_limb(0.18, 0.15, (px, 0.0, 2.00), (px, 0.0, ph), "terracotta_pot", sides=8)
    b.add_tapered_limb(0.19, 0.19, (px, 0.0, ph - 0.06), (px, 0.0, ph + 0.04), "roof_terracotta", sides=8)
b.finish_and_export(kit_col)

# 6. 高精雕木椽斜撑门廊雨棚 (分层瓦垅 + 外露椽头 + 车削立柱与斜撑)
b = BlockBuilder("porch_awning_2m")
for ti in range(3):
    ty = -0.22 - ti * 0.34
    tz = 2.98 - ti * 0.10
    b.add_chamfer_box((2.32 - ti * 0.012, 0.42, 0.12), (0.0, ty, tz), "roof_terracotta" if ti % 2 == 0 else "roof_berry_red", bevel_w=0.025, rot_euler=(0.28, 0.0, 0.0))
for rx in (-0.98, -0.49, 0.0, 0.49, 0.98):
    b.add_box((0.10, 1.12, 0.10), (rx, -0.52, 2.78), "wood_dark", rot_euler=(0.28, 0.0, 0.0))
b.add_chamfer_box((2.34, 0.18, 0.16), (0.0, -0.96, 2.66), "wood_oak", bevel_w=0.025)
for px in (-0.96, 0.96):
    b.add_tapered_limb(0.11, 0.09, (px, -0.88, -0.10), (px, -0.88, 2.66), "wood_dark", sides=8)
    b.add_box((0.12, 0.46, 0.12), (px, -0.66, 2.35), "wood_oak", rot_euler=(0.72, 0.0, 0.0))
    b.add_chamfer_box((0.32, 0.32, 0.30), (px, -0.88, -0.22), "stone_warm", bevel_w=0.04)
b.finish_and_export(kit_col)

# 7. 高精雕百叶叶片花箱木窗 (真实四层斜百叶扇 + 挑檐窗楣 + 托架繁花箱)
b = BlockBuilder("window_shutters_flowerbox")
b.add_chamfer_box((1.16, 0.20, 1.36), (0.0, -0.06, 0.0), "wood_oak", bevel_w=0.03)
b.add_chamfer_box((1.34, 0.28, 0.14), (0.0, -0.11, 0.72), "wood_dark", bevel_w=0.025) # 窗顶挑檐帽
# Front depths: backing 0.16, pane 0.18, muntins 0.215.
b.add_box((0.86, 0.12, 1.06), (0.0, -0.12, 0.02), "window_night", mat_idx=1, step_col=1)
b.add_box((0.92, 0.17, 0.08), (0.0, -0.13, 0.04), "wood_dark")
b.add_box((0.08, 0.17, 1.12), (0.0, -0.13, 0.04), "wood_dark")
for sx in (-0.75, 0.75):
    b.add_chamfer_box((0.34, 0.12, 1.28), (sx, -0.105, 0.02), "roof_moss_green", bevel_w=0.02)
    for slat_z in (-0.42, -0.16, 0.10, 0.36):
        b.add_box((0.26, 0.15, 0.08), (sx, -0.12, slat_z), "roof_moss_green", rot_euler=(0.35, 0.0, 0.0))
    b.add_box((0.08, 0.16, 0.07), (sx - (0.12 if sx > 0 else -0.12), -0.13, 0.38), "iron_dark")
    b.add_box((0.08, 0.16, 0.07), (sx - (0.12 if sx > 0 else -0.12), -0.13, -0.34), "iron_dark")
for bx in (-0.44, 0.44):
    b.add_box((0.10, 0.28, 0.18), (bx, -0.16, -0.78), "wood_dark", rot_euler=(0.35, 0.0, 0.0))
b.add_chamfer_box((1.28, 0.36, 0.28), (0.0, -0.22, -0.66), "terracotta_pot", bevel_w=0.03)
for fx, frad in ((-0.38, 0.22), (0.0, 0.25), (0.38, 0.22)):
    b.add_foliage_puff((frad, 0.18, 0.18), (fx, -0.25, -0.46), "foliage_meadow", mat_idx=2, subdiv=2, wobble=0.08)
for fx, fc in ((-0.42, 0), (-0.12, 1), (0.18, 3), (0.44, 0)):
    b.add_foliage_puff((0.12, 0.12, 0.11), (fx, -0.30, -0.35), "foliage_flower", mat_idx=2, subdiv=1, step_col=fc)
b.finish_and_export(kit_col)

# 8. 高精雕铁艺铰链竖板橡木正门 (竖纹木板 + 铁艺铆钉合页 + 四格气窗 + 黄铜门环 + 弧边双层踏步石)
b = BlockBuilder("door_oak_entry")
b.add_chamfer_box((1.58, 0.25, 2.54), (0.0, -0.135, 1.39), "wood_dark", bevel_w=0.035)
b.add_chamfer_box((1.82, 0.40, 0.22), (0.0, -0.20, 2.79), "wood_oak", bevel_w=0.035)
for bx in (-0.68, 0.68):
    b.add_box((0.12, 0.30, 0.24), (bx, -0.22, 2.58), "wood_dark", rot_euler=(0.45, 0.0, 0.0))
for px in (-0.45, -0.15, 0.15, 0.45):
    b.add_chamfer_box((0.28, 0.18, 2.46), (px, -0.15, 1.35), "wood_cedar", bevel_w=0.02)
for hz in (0.68, 1.62):
    b.add_box((0.52, 0.06, 0.09), (-0.34, -0.25, hz), "iron_dark")
    b.add_box((0.06, 0.05, 0.06), (-0.16, -0.275, hz), "brass_gold")
b.add_box((0.48, 0.06, 0.48), (0.0, -0.24, 1.98), "window_night", mat_idx=1, step_col=2)
b.add_box((0.52, 0.05, 0.06), (0.0, -0.265, 1.98), "wood_dark")
b.add_box((0.06, 0.04, 0.52), (0.0, -0.278, 1.98), "wood_dark")
b.add_chamfer_box((0.14, 0.08, 0.24), (0.42, -0.26, 1.22), "brass_gold", bevel_w=0.02)
b.add_chamfer_box((1.76, 0.46, 0.12), (0.0, -0.23, 0.06), "stone_warm", bevel_w=0.03)
b.finish_and_export(kit_col)

# 9. 高精雕倒角桩帽木栅栏
b = BlockBuilder("fence_wood_2m")
for px in (-1.05, 0.0, 1.05):
    b.add_chamfer_box((0.18, 0.18, 1.02), (px, 0.0, 0.51), "wood_dark", bevel_w=0.025)
    b.add_tapered_limb(0.13, 0.02, (px, 0.0, 1.02), (px, 0.0, 1.14), "wood_oak", sides=4)
b.add_chamfer_box((2.36, 0.09, 0.13), (0.0, -0.04, 0.78), "wood_oak", bevel_w=0.02)
b.add_chamfer_box((2.36, 0.09, 0.13), (0.0, -0.04, 0.42), "wood_oak", bevel_w=0.02)
b.finish_and_export(kit_col)

# 10. 维多利亚细木棂镂空向阳玻璃花房 (移除旧版厚实心蓝块，采用精致细铁艺窗棂+薄透天窗玻璃，通透可见内部育苗台!)
b = BlockBuilder("greenhouse_base_3m")
b.add_chamfer_box((3.22, 2.62, 0.36), (0.0, 0.0, 0.18), "stone_field", bevel_w=0.035)
b.add_chamfer_box((3.02, 2.42, 0.08), (0.0, 0.0, 0.39), "terracotta_pot", bevel_w=0.02)
b.add_chamfer_box((3.18, 0.16, 0.72), (0.0,  1.21, 0.71), "wall_sage", bevel_w=0.025)
b.add_chamfer_box((0.16, 2.28, 0.70), (-1.50, 0.0, 0.71), "wall_sage", bevel_w=0.022)
b.add_chamfer_box((0.16, 2.28, 0.70), ( 1.50, 0.0, 0.71), "wall_sage", bevel_w=0.022)
for side_s in (-1.0, 1.0):
    b.add_chamfer_box((0.96, 0.16, 0.72), (side_s * 1.10, -1.21, 0.71), "wall_sage", bevel_w=0.025)
b.add_chamfer_box((1.22, 0.52, 0.18), (0.0, -1.38, 0.095), "stone_warm", bevel_w=0.03)
b.finish_and_export(kit_col)

b = BlockBuilder("greenhouse_roof_3m")
# 四周立面细铁艺立柱与薄玻璃幕墙 (留出正面中央通透门洞)
for px in (-1.50, -0.76, 0.76, 1.50):
    for py in (-1.21, 1.21):
        b.add_box((0.09, 0.09, 1.44), (px, py, 1.78), "foliage_pine")
for py in (-0.40, 0.40):
    b.add_box((0.09, 0.09, 1.44), (-1.50, py, 1.78), "foliage_pine")
    b.add_box((0.09, 0.09, 1.44), ( 1.50, py, 1.78), "foliage_pine")
b.add_box((3.16, 0.10, 0.10), (0.0, -1.21, 2.48), "foliage_pine")
b.add_box((3.16, 0.10, 0.10), (0.0,  1.21, 2.48), "foliage_pine")
b.add_box((0.10, 2.52, 0.10), (-1.50, 0.0, 2.48), "foliage_pine")
b.add_box((0.10, 2.52, 0.10), ( 1.50, 0.0, 2.48), "foliage_pine")
# 薄玻璃墙板 (仅外围薄层，内部完全通透)
b.add_box((2.96, 0.05, 1.36), (0.0,  1.20, 1.78), "window_day", mat_idx=1, step_col=1)
b.add_box((0.05, 2.38, 1.36), (-1.49, 0.0, 1.78), "window_day", mat_idx=1, step_col=1)
b.add_box((0.05, 2.38, 1.36), ( 1.49, 0.0, 1.78), "window_day", mat_idx=1, step_col=1)
for side_s in (-1.0, 1.0):
    b.add_box((0.72, 0.05, 1.36), (side_s * 1.13, -1.20, 1.78), "window_day", mat_idx=1, step_col=1)
# 双坡细棂玻璃屋顶 + 维多利亚山花脊饰
gh_ang = 0.48
for side in (-1, 1):
    b.add_box((1.84, 2.60, 0.07), (side * 0.80, 0.0, 2.86), "window_day", mat_idx=1, rot_euler=(0.0, side * gh_ang, 0.0), step_col=0)
    for py in (-1.24, -0.62, 0.0, 0.62, 1.24):
        b.add_box((1.90, 0.08, 0.13), (side * 0.80, py, 2.88), "foliage_pine", rot_euler=(0.0, side * gh_ang, 0.0))
b.add_chamfer_box((0.16, 2.72, 0.18), (0.0, 0.0, 3.32), "foliage_pine", bevel_w=0.025)
for fy in (-1.22, 0.0, 1.22):
    b.add_tapered_limb(0.08, 0.02, (0.0, fy, 3.40), (0.0, fy, 3.62), "brass_gold", sides=6)
b.finish_and_export(kit_col)

# 12. 高精雕铁艺卷草壁灯与八角路灯
b = BlockBuilder("lantern_wall_iron")
b.add_chamfer_box((0.16, 0.08, 0.34), (0.0, -0.04, 0.18), "iron_dark", bevel_w=0.02)
b.add_box((0.08, 0.38, 0.08), (0.0, -0.22, 0.28), "iron_dark")
b.add_box((0.06, 0.28, 0.06), (0.0, -0.18, 0.14), "iron_dark", rot_euler=(0.68, 0.0, 0.0))
b.add_tapered_limb(0.22, 0.05, (0.0, -0.36, 0.12), (0.0, -0.36, 0.26), "iron_dark", sides=6)
b.add_tapered_limb(0.12, 0.16, (0.0, -0.36, -0.24), (0.0, -0.36, 0.12), "window_night", sides=6, mat_idx=1, step_col=0)
b.add_tapered_limb(0.14, 0.04, (0.0, -0.36, -0.24), (0.0, -0.36, -0.34), "iron_dark", sides=6)
b.finish_and_export(kit_col)

b = BlockBuilder("lantern_pole_wood")
b.add_chamfer_box((0.50, 0.50, 0.28), (0.0, 0.0, 0.14), "stone_field", bevel_w=0.04)
b.add_chamfer_box((0.38, 0.38, 0.18), (0.0, 0.0, 0.34), "stone_warm", bevel_w=0.03)
b.add_tapered_limb(0.13, 0.09, (0.0, 0.0, 0.40), (0.0, 0.0, 3.22), "wood_dark", sides=8)
b.add_tapered_limb(0.11, 0.03, (0.0, 0.0, 3.22), (0.0, 0.0, 3.38), "brass_gold", sides=8)
b.add_chamfer_box((1.06, 0.14, 0.14), (0.42, 0.0, 3.06), "wood_oak", bevel_w=0.02)
b.add_box((0.10, 0.10, 0.56), (0.30, 0.0, 2.78), "iron_dark", rot_euler=(0.0, 0.72, 0.0))
b.add_tapered_limb(0.24, 0.05, (0.84, 0.0, 2.82), (0.84, 0.0, 2.98), "iron_dark", sides=6)
b.add_tapered_limb(0.13, 0.17, (0.84, 0.0, 2.44), (0.84, 0.0, 2.82), "window_night", sides=6, mat_idx=1, step_col=0)
b.add_tapered_limb(0.15, 0.04, (0.84, 0.0, 2.44), (0.84, 0.0, 2.34), "iron_dark", sides=6)
b.finish_and_export(kit_col)

# 14. 高精雕微拱曲梁溪谷木桥 (两岸青石桥墩 + 抛物线拱梁 + 11 块随拱度铺设桥板 + 柱头球饰护栏!)
b = BlockBuilder("wood_bridge_3m")
for end_s in (-1.0, 1.0):
    b.add_chamfer_box((0.46, 2.12, 0.44), (end_s * 1.76, 0.0, 0.14), "stone_field", bevel_w=0.04)
n_planks = 11
for i in range(n_planks):
    t = (i / float(n_planks - 1)) * 2.0 - 1.0
    px = t * 1.60
    arch_z = 0.30 + 0.22 * (1.0 - t * t)
    tilt_y = -0.24 * t
    b.add_chamfer_box((0.30, 1.94, 0.10), (px, 0.0, arch_z), "wood_oak" if i % 2 == 0 else "wood_cedar", bevel_w=0.02, rot_euler=(0.0, tilt_y, 0.0))
for side_y in (-0.86, 0.86):
    for seg_i in range(6):
        t0 = (seg_i / 6.0) * 2.0 - 1.0
        t1 = ((seg_i + 1) / 6.0) * 2.0 - 1.0
        tm = 0.5 * (t0 + t1)
        az = 0.20 + 0.22 * (1.0 - tm * tm)
        b.add_box((0.64, 0.14, 0.16), (tm * 1.68, side_y, az), "wood_dark", rot_euler=(0.0, -0.24 * tm, 0.0))
        rz = 1.02 + 0.20 * (1.0 - tm * tm)
        b.add_chamfer_box((0.62, 0.12, 0.11), (tm * 1.64, side_y, rz), "wood_oak", bevel_w=0.02, rot_euler=(0.0, -0.22 * tm, 0.0))
        b.add_box((0.60, 0.08, 0.08), (tm * 1.64, side_y, rz - 0.34), "wood_cedar", rot_euler=(0.0, -0.22 * tm, 0.0))
    for post_t in (-0.96, -0.32, 0.32, 0.96):
        px = post_t * 1.64
        pz = 0.26 + 0.22 * (1.0 - post_t * post_t)
        b.add_chamfer_box((0.15, 0.15, 0.86), (px, side_y, pz + 0.40), "wood_dark", bevel_w=0.02)
        b.add_foliage_puff((0.09, 0.09, 0.09), (px, side_y, pz + 0.88), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
b.finish_and_export(kit_col)

b = BlockBuilder("prop_clothesline")
for sx in (-1.25, 1.25):
    b.add_tapered_limb(0.09, 0.07, (sx, 0.0, 0.0), (sx, 0.0, 1.98), "wood_dark", sides=6)
    b.add_box((0.08, 0.36, 0.08), (sx, 0.0, 1.88), "wood_oak")
b.add_box((2.66, 0.05, 0.05), (0.0, 0.0, 1.84), "wood_drift")
b.add_chamfer_box((0.58, 0.08, 0.82), (-0.68, 0.0, 1.40), "fabric_cream", bevel_w=0.02, mat_idx=2)
b.add_chamfer_box((0.52, 0.08, 0.68), ( 0.02, 0.0, 1.47), "wall_sky", bevel_w=0.02, mat_idx=2)
b.add_chamfer_box((0.56, 0.08, 0.76), ( 0.70, 0.0, 1.43), "wall_blush", bevel_w=0.02, mat_idx=2)
b.finish_and_export(kit_col)

b = BlockBuilder("prop_flowerpots")
for px, py, sc, flw in ((-0.32, 0.05, 1.0, 0), (0.28, -0.10, 0.85, 1), (0.05, 0.32, 0.75, 2)):
    b.add_tapered_limb(0.14 * sc, 0.19 * sc, (px, py, 0.0), (px, py, 0.34 * sc), "terracotta_pot", sides=8)
    b.add_tapered_limb(0.21 * sc, 0.21 * sc, (px, py, 0.30 * sc), (px, py, 0.37 * sc), "terracotta_pot", sides=8)
    b.add_foliage_puff((0.24 * sc, 0.24 * sc, 0.19 * sc), (px, py, 0.47 * sc), "foliage_meadow", mat_idx=2, subdiv=2, wobble=0.08)
    b.add_foliage_puff((0.11 * sc, 0.11 * sc, 0.10 * sc), (px - 0.06, py - 0.05, 0.63 * sc), "foliage_flower", mat_idx=2, subdiv=1, step_col=flw)
    b.add_foliage_puff((0.09 * sc, 0.09 * sc, 0.09 * sc), (px + 0.08, py + 0.04, 0.59 * sc), "foliage_flower", mat_idx=2, subdiv=1, step_col=(flw + 1) % 4)
b.finish_and_export(kit_col)

b = BlockBuilder("prop_tea_table")
b.add_chamfer_box((1.46, 1.06, 0.12), (0.0, 0.0, 0.86), "wood_oak", bevel_w=0.03)
b.add_box((1.24, 0.84, 0.08), (0.0, 0.0, 0.78), "wood_dark")
for lx in (-0.58, 0.58):
    for ly in (-0.38, 0.38):
        b.add_tapered_limb(0.055, 0.075, (lx, ly, 0.0), (lx, ly, 0.82), "wood_dark", sides=6)
b.add_tapered_limb(0.16, 0.19, (-0.18, -0.05, 0.92), (-0.18, -0.05, 1.24), "brass_gold", sides=8)
b.add_foliage_puff((0.12, 0.12, 0.08), (-0.18, -0.05, 1.28), "wood_dark", mat_idx=0, subdiv=1, wobble=0.0)
b.add_tapered_limb(0.08, 0.10, ( 0.32, -0.12, 0.92), ( 0.32, -0.12, 1.10), "fabric_cream", sides=8)
b.finish_and_export(kit_col)

b = BlockBuilder("prop_garden_bench")
for py in (-0.20, 0.0, 0.20):
    b.add_chamfer_box((1.96, 0.18, 0.09), (0.0, py, 0.56), "wood_oak", bevel_w=0.02)
for bz in (0.82, 1.06):
    b.add_chamfer_box((1.96, 0.08, 0.16), (0.0, 0.28, bz), "wood_oak", bevel_w=0.02)
for sx in (-0.84, 0.84):
    b.add_chamfer_box((0.14, 0.64, 0.54), (sx, 0.0, 0.27), "iron_dark", bevel_w=0.025)
    b.add_chamfer_box((0.12, 0.68, 0.10), (sx, 0.0, 0.78), "wood_cedar", bevel_w=0.02)
    b.add_box((0.10, 0.10, 0.62), (sx, 0.28, 0.84), "iron_dark")
b.finish_and_export(kit_col)

b = BlockBuilder("prop_mailbox")
b.add_tapered_limb(0.11, 0.09, (0.0, 0.0, 0.0), (0.0, 0.0, 1.26), "wood_dark", sides=6)
b.add_box((0.10, 0.36, 0.10), (0.0, -0.12, 1.08), "wood_oak", rot_euler=(0.65, 0.0, 0.0))
b.add_chamfer_box((0.54, 0.78, 0.36), (0.0, -0.05, 1.40), "wood_cedar", bevel_w=0.04)
b.add_tapered_limb(0.26, 0.26, (0.0, -0.44, 1.54), (0.0, 0.34, 1.54), "wood_cedar", sides=8, smooth=True)
b.add_box((0.06, 0.16, 0.36), (0.29, -0.16, 1.62), "fabric_coral", step_col=1)
b.finish_and_export(kit_col)

b = BlockBuilder("foliage_ivy_cluster")
for rad, pos, rmp in [
    ((0.34, 0.16, 0.28), ( 0.00, -0.10,  0.04), "foliage_meadow"),
    ((0.26, 0.15, 0.30), (-0.28, -0.11, -0.22), "foliage_pine"),
    ((0.28, 0.15, 0.24), ( 0.28, -0.09,  0.22), "foliage_meadow"),
    ((0.22, 0.14, 0.26), (-0.14, -0.12, -0.52), "foliage_meadow"),
    ((0.20, 0.13, 0.24), ( 0.16, -0.12, -0.46), "foliage_pine"),
    ((0.16, 0.12, 0.20), (-0.04, -0.12, -0.78), "foliage_meadow"),
]:
    b.add_foliage_puff(rad, pos, rmp, mat_idx=2, subdiv=2, wobble=0.13)
b.finish_and_export(kit_col)

# 20. 高精雕 15 团细密分枝大橡树 (消除巨型气球感! 由中小型叶团层叠出细腻锯齿像素外轮廓，隐约露出虬曲枝干!)
b = BlockBuilder("tree_oak_lowpoly")
b.add_tapered_limb(0.48, 0.30, (0.0, 0.0, 0.0), (0.04, 0.02, 2.25), "wood_dark", sides=8)
for rx, ry in ((-0.36, -0.20), (0.38, -0.18), (-0.10, 0.38), (0.24, 0.28)):
    b.add_tapered_limb(0.20, 0.07, (rx * 1.45, ry * 1.45, 0.0), (rx * 0.35, ry * 0.35, 0.55), "wood_dark", sides=5)
for bx, by, bz in ((-1.15, -0.32, 2.95), (1.18, -0.24, 3.05), (-0.35, 0.72, 3.30), (0.25, -0.55, 3.45)):
    b.add_tapered_limb(0.21, 0.09, (0.03, 0.0, 1.75), (bx, by, bz), "wood_dark", sides=6)
for rad, pos, rmp in [
    ((1.05, 0.98, 0.78), ( 0.00,  0.05, 3.35), "foliage_meadow"),
    ((0.88, 0.82, 0.68), (-1.18, -0.28, 2.92), "foliage_pine"),
    ((0.82, 0.78, 0.64), (-0.68, -0.68, 3.12), "foliage_meadow"),
    ((0.68, 0.64, 0.54), (-1.56,  0.08, 2.74), "foliage_meadow"),
    ((0.86, 0.82, 0.66), ( 1.18, -0.22, 3.02), "foliage_meadow"),
    ((0.76, 0.72, 0.58), ( 0.72, -0.66, 3.18), "foliage_pine"),
    ((0.64, 0.62, 0.52), ( 1.54,  0.14, 2.82), "foliage_meadow"),
    ((0.84, 0.80, 0.66), (-0.52,  0.66, 3.48), "foliage_pine"),
    ((0.82, 0.78, 0.64), ( 0.56,  0.58, 3.44), "foliage_meadow"),
    ((0.78, 0.74, 0.62), (-0.58, -0.22, 3.92), "foliage_meadow"),
    ((0.76, 0.72, 0.60), ( 0.62, -0.18, 3.96), "foliage_meadow"),
    ((0.74, 0.70, 0.58), ( 0.04, -0.45, 3.72), "foliage_meadow"),
    ((0.72, 0.68, 0.58), ( 0.02, -0.08, 4.46), "foliage_meadow"),
    ((0.52, 0.50, 0.44), (-0.34, -0.34, 4.38), "foliage_meadow"),
]:
    b.add_foliage_puff(rad, pos, rmp, mat_idx=2, subdiv=2, wobble=0.11)
b.finish_and_export(kit_col)

# 21. 高精雕花瓣裙摆层叠云杉松树 (每层增加 6 瓣微垂侧枝叶簇，摆脱光滑圆锥感!)
b = BlockBuilder("tree_pine_lowpoly")
b.add_tapered_limb(0.36, 0.14, (0.0, 0.0, 0.0), (0.0, 0.0, 4.20), "wood_dark", sides=7)
for tier_i, (z0, z1, r_base, r_tip) in enumerate((
    (1.15, 2.35, 1.38, 0.45),
    (1.95, 3.15, 1.15, 0.36),
    (2.75, 3.90, 0.90, 0.26),
    (3.50, 4.65, 0.66, 0.16),
    (4.20, 5.30, 0.42, 0.04),
)):
    b.add_tapered_limb(r_base, r_tip, (0.0, 0.0, z0), (0.0, 0.0, z1), "foliage_pine", sides=8, mat_idx=2, smooth=True)
    n_lobes = 7 if tier_i < 3 else 5
    for li in range(n_lobes):
        ang = li * (math.pi * 2.0 / n_lobes) + tier_i * 0.45
        lx = math.cos(ang) * (r_base * 0.78)
        ly = math.sin(ang) * (r_base * 0.78)
        lr = r_base * 0.36
        b.add_foliage_puff((lr, lr, lr * 0.72), (lx, ly, z0 + 0.16), "foliage_pine", mat_idx=2, subdiv=1, wobble=0.08)
b.finish_and_export(kit_col)

# 22. 高精雕 12 团叶簇丰饶红果苹果树
b = BlockBuilder("tree_apple_lowpoly")
b.add_tapered_limb(0.38, 0.24, (0.0, 0.0, 0.0), (-0.04, 0.02, 2.05), "wood_cedar", sides=7)
b.add_tapered_limb(0.18, 0.09, (-0.04, 0.0, 1.48), (-0.78, -0.18, 2.48), "wood_cedar", sides=5)
b.add_tapered_limb(0.17, 0.09, (-0.02, 0.0, 1.56), ( 0.76, -0.14, 2.54), "wood_cedar", sides=5)
for rad, pos, rmp in [
    ((0.92, 0.88, 0.72), ( 0.00,  0.04, 2.95), "foliage_meadow"),
    ((0.74, 0.70, 0.58), (-0.88, -0.24, 2.62), "foliage_meadow"),
    ((0.62, 0.58, 0.48), (-0.48, -0.66, 2.78), "foliage_pine"),
    ((0.72, 0.68, 0.56), ( 0.88, -0.20, 2.68), "foliage_pine"),
    ((0.60, 0.58, 0.48), ( 0.52, -0.62, 2.84), "foliage_meadow"),
    ((0.68, 0.64, 0.54), (-0.46,  0.52, 3.08), "foliage_pine"),
    ((0.66, 0.64, 0.52), ( 0.48,  0.48, 3.12), "foliage_meadow"),
    ((0.64, 0.60, 0.52), (-0.44, -0.18, 3.52), "foliage_meadow"),
    ((0.62, 0.58, 0.50), ( 0.46, -0.16, 3.56), "foliage_meadow"),
    ((0.58, 0.56, 0.48), ( 0.02, -0.14, 3.88), "foliage_meadow"),
]:
    b.add_foliage_puff(rad, pos, rmp, mat_idx=2, subdiv=2, wobble=0.10)
for ap_pos in ((-0.92, -0.84, 2.55), (0.62, -0.96, 2.92), (-0.16, -1.04, 3.24), (1.06, -0.58, 2.58), (-0.48, -1.02, 2.68), (0.28, -0.82, 3.52)):
    b.add_foliage_puff((0.13, 0.13, 0.13), ap_pos, "roof_berry_red", mat_idx=2, subdiv=1, wobble=0.02, step_col=1)
b.finish_and_export(kit_col)

b = BlockBuilder("terrace_ledge_4m")
b.add_box((4.05, 2.60, 1.35), (0.0, 0.65, 0.58), "stone_field")
b.add_box((4.08, 2.55, 0.22), (0.0, 0.72, 1.30), "foliage_meadow", mat_idx=2)
for row_z, y_off in ((0.36, -0.68), (0.92, -0.65)):
    for i, sx in enumerate((-1.50, -0.75, 0.0, 0.75, 1.50)):
        jx = sx + (0.18 if row_z > 0.5 else -0.12)
        rmp = "roof_moss_green" if (i + int(row_z * 10)) % 4 == 0 else ("stone_warm" if i % 2 == 0 else "stone_field")
        b.add_box((0.70, 0.22, 0.48), (jx, y_off, row_z), rmp)
b.finish_and_export(kit_col)

b = BlockBuilder("stone_steps_2m")
for step_i in range(4):
    sz_z = (step_i + 1) * 0.32
    py = -0.94 + step_i * 0.52
    sx_step = 2.26 - step_i * 0.008
    b.add_box((sx_step, 0.55, sz_z), (0.0, py, sz_z * 0.5 + step_i * 0.003), "stone_warm" if step_i % 2 == 0 else "stone_field")
b.add_box((0.28, 2.24, 0.86), (-1.26, -0.15, 0.435), "stone_field")
b.add_box((0.28, 2.24, 0.86), ( 1.26, -0.15, 0.435), "stone_field")
b.finish_and_export(kit_col)


# ==============================================================================
# PART 2: 大尺度独立室内场景建筑壳 (Dedicated Full-Scale Standalone Interior Shells)
# ==============================================================================

def build_standalone_room_shell(name: str, width_x: float, depth_y: float, wall_h: float, upper_wall_ramp: str, dado_ramp: str, floor_ramp_a: str, floor_ramp_b: str):
    """
    生成宽敞独立切面室内建筑壳:
      - 地板顶面严格位于 z = 0.0 (Godot y = 0.0)，方便全部室内家具直接以 y = 0.0 落地!
      - 后墙高 wall_h (约 4.6m = 74px)，带 1.45m 高护墙板 (Dado Wainscot)、立柱、顶梁与斜撑
      - 左右侧墙采用阶梯式建筑剖切断面 (后段全高 -> 中段半高 -> 前缘 0.38m 切面矮唇边)，既保证开阔视线又有扎实包裹感
      - 前缘中央带玄关门廊豁口与暖色迎宾踏垫
    """
    rb = BlockBuilder(name)
    hx = width_x * 0.5
    hy = depth_y * 0.5

    # 1. 建筑底盘基座与错缝木地板条 (顶面严格位于 z = 0.0，层间错开杜绝共面)
    rb.add_box((width_x + 0.72, depth_y + 0.72, 0.38), (0.0, 0.0, -0.25), "wood_dark")
    n_planks = int(round(depth_y / 0.52))
    plank_d = depth_y / float(n_planks)
    for i in range(n_planks):
        py = -hy + (i + 0.5) * plank_d
        rmp = floor_ramp_a if i % 2 == 0 else floor_ramp_b
        rb.add_box((width_x - 0.04, plank_d - 0.03, 0.08), (0.0, py, -0.04), rmp)

    # 2. 后墙 (y = +hy + 0.18): 下部 1.40m 护墙板 (Dado) + 上部灰泥墙 (起始于 z=1.39，零底面共面) + 木筋立柱 + 顶梁
    by = hy + 0.18
    up_h = wall_h - 1.40
    rb.add_box((width_x + 0.40, 0.36, up_h), (0.0, by, 1.39 + up_h * 0.5), upper_wall_ramp)
    rb.add_box((width_x + 0.12, 0.38, 1.37), (0.0, by - 0.04, 0.715), dado_ramp)
    rb.add_box((width_x + 0.16, 0.44, 0.14), (0.0, by - 0.06, 1.46), "wood_dark")
    rb.add_box((width_x + 0.56, 0.48, 0.30), (0.0, by - 0.04, wall_h - 0.11), "wood_dark")

    n_bays = 4 if width_x > 12.0 else 3
    for bi in range(n_bays + 1):
        px = -hx + bi * (width_x / float(n_bays))
        rb.add_box((0.28, 0.52, wall_h + 0.06), (px, by - 0.05, wall_h * 0.5 + 0.01), "wood_dark")

    # 3. 左右阶梯剖切侧墙 (上墙从护墙板上方起始，各段端面与底面严格分层，零共面重叠)
    for side in (-1, 1):
        sx = side * (hx + 0.18)
        back_len = depth_y * 0.46
        back_cy = hy - back_len * 0.5 + 0.17
        side_up_h = wall_h - 1.40
        rb.add_box((0.35, back_len - 0.03, side_up_h), (sx + side * 0.005, back_cy, 1.40 + side_up_h * 0.5), upper_wall_ramp)
        rb.add_box((0.38, back_len - 0.04, 1.37), (sx - side * 0.04, back_cy, 0.72), dado_ramp)
        rb.add_box((0.44, back_len + 0.04, 0.16), (sx, back_cy, wall_h + 0.03), "wood_dark")
        mid_len = depth_y * 0.24
        mid_cy = back_cy - back_len * 0.5 - mid_len * 0.5
        rb.add_box((0.34, mid_len - 0.03, 0.44), (sx, mid_cy, 1.62), upper_wall_ramp)
        rb.add_box((0.37, mid_len - 0.04, 1.36), (sx - side * 0.042, mid_cy, 0.725), dado_ramp)
        rb.add_box((0.44, mid_len + 0.02, 0.14), (sx, mid_cy, 1.89), "wood_dark")
        front_len = depth_y * 0.34
        front_cy = -hy + front_len * 0.5 - 0.17
        rb.add_box((0.33, front_len - 0.04, 0.39), (sx - side * 0.01, front_cy, 0.235), dado_ramp)
        rb.add_box((0.44, front_len + 0.02, 0.10), (sx, front_cy, 0.45), "wood_dark")

    # 4. 前缘切面矮唇边 + 中央玄关入口门垫 (-Y 侧)
    fy = -hy - 0.18
    seg_w = (width_x - 2.10) * 0.5
    for side in (-1, 1):
        cx = side * (1.05 + seg_w * 0.5 + 0.18)
        rb.add_box((seg_w + 0.32, 0.35, 0.34), (cx, fy, 0.195), dado_ramp)
        rb.add_box((seg_w + 0.40, 0.43, 0.10), (cx, fy, 0.395), "wood_dark")
    rb.add_box((2.30, 0.95, 0.36), (0.0, fy - 0.32, -0.23), "wood_dark")
    rb.add_box((1.96, 0.82, 0.07), (0.0, fy - 0.26, -0.025), floor_ramp_a)
    rb.add_box((1.35, 0.68, 0.04), (0.0, -hy + 0.48, 0.022), "fabric_ochre")
    rb.add_box((1.15, 0.50, 0.036), (0.0, -hy + 0.48, 0.048), "fabric_coral")

    rb.finish_and_export(kit_col)

# 26. 独立室内壳 A: 13.0m x 8.2m 宽敞起居壁炉与乡村餐厨大厅 (暖奶油墙 + 橡木护墙板 + 蜂蜜橡木地板)
build_standalone_room_shell(
    "room_shell_parlor_13x8m",
    width_x=13.0, depth_y=8.2, wall_h=4.65,
    upper_wall_ramp="wall_cream", dado_ramp="wood_oak",
    floor_ramp_a="wood_oak", floor_ramp_b="wood_cedar"
)

# 27. 独立室内壳 B: 11.2m x 7.6m 青绿/鼠尾草护墙板书房与卧室 (奶油上墙 + 青绿护墙板 + 日晒浅橡木地板)
build_standalone_room_shell(
    "room_shell_study_11x7m",
    width_x=11.2, depth_y=7.6, wall_h=4.50,
    upper_wall_ramp="wall_cream", dado_ramp="fabric_teal",
    floor_ramp_a="wood_drift", floor_ramp_b="wood_oak"
)

# 28. 高精雕室内三折垂帘格子大木窗 (黄铜球头罗马杆 + 吊环 + 三折立体布帘 + 束带 + 双盆栽倒角窗台)
b = BlockBuilder("in_window_curtains_large")
b.add_chamfer_box((1.90, 0.16, 2.12), (0.0, -0.06, 0.0), "wood_dark", bevel_w=0.025)
b.add_box((1.58, 0.12, 1.80), (0.0, -0.14, 0.02), "window_day", mat_idx=1, step_col=1)
for mx in (-0.38, 0.38):
    b.add_box((0.07, 0.10, 1.82), (mx, -0.20, 0.02), "wood_dark")
for mz in (-0.30, 0.34):
    b.add_box((1.62, 0.10, 0.07), (0.0, -0.20, mz), "wood_dark")
b.add_chamfer_box((2.18, 0.44, 0.14), (0.0, -0.22, -1.06), "wood_oak", bevel_w=0.03)
b.add_tapered_limb(0.045, 0.045, (-1.22, -0.28, 1.16), (1.22, -0.28, 1.16), "wood_dark", sides=6)
for end_s in (-1.26, 1.26):
    b.add_foliage_puff((0.08, 0.08, 0.08), (end_s, -0.28, 1.16), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
for sx in (-0.96, 0.96):
    for fold_i, fx_off in enumerate((-0.13, 0.0, 0.13)):
        fy_off = -0.27 - (fold_i % 2) * 0.04
        b.add_chamfer_box((0.15, 0.18, 2.28), (sx + fx_off, fy_off, 0.0), "fabric_cream", bevel_w=0.025)
        b.add_box((0.04, 0.10, 0.08), (sx + fx_off, -0.28, 1.16), "brass_gold")
    b.add_chamfer_box((0.44, 0.23, 0.11), (sx, -0.305, -0.36), "fabric_coral", bevel_w=0.02)
b.add_tapered_limb(0.11, 0.14, (0.42, -0.28, -0.99), (0.42, -0.28, -0.76), "terracotta_pot", sides=8)
b.add_foliage_puff((0.16, 0.16, 0.14), (0.42, -0.28, -0.64), "foliage_meadow", mat_idx=2, subdiv=2, wobble=0.08)
b.finish_and_export(kit_col)


# ==============================================================================
# PART 3: 高精雕室内家具资产包 (Artisan Chamfered & Turned-Wood Interior Furniture)
# ==============================================================================

# 29. 高精雕拱石锁大壁炉 (石拱门楣 + 锻铁柴架圆木暖火 + 牛腿托架厚壁炉台 + 烛台座钟风景画)
b = BlockBuilder("in_hearth_grand")
# Leave the firebox open between the stone jambs and below the lintel.
for x in (-0.91, 0.91):
    b.add_chamfer_box((0.56, 0.92, 1.72), (x, 0.0, 1.00), "stone_field", bevel_w=0.038)
b.add_box((1.22, 0.88, 0.54), (0.0, 0.0, 1.56), "stone_field")
b.add_chamfer_box((2.60, 1.18, 0.16), (0.0, -0.12, 0.08), "stone_slate", bevel_w=0.035)
for hx_brick in (-0.75, -0.25, 0.25, 0.75):
    b.add_chamfer_box((0.44, 0.36, 0.045), (hx_brick, -0.46, 0.178), "terracotta_pot", bevel_w=0.01)
# Chimney shaft & slate crown capped to 3.37m Blender Z -> 4.25m exported -> 4.84m @ 1.14x (fits under all 5.0m+ cutaway walls!)
b.add_chamfer_box((1.42, 0.74, 1.34), (0.0, 0.07, 2.61), "stone_warm", bevel_w=0.038)
b.add_chamfer_box((1.54, 0.82, 0.12), (0.0, 0.06, 3.31), "stone_slate", bevel_w=0.03)
for px in (-0.76, 0.76):
    b.add_chamfer_box((0.24, 0.22, 1.18), (px, -0.42, 0.74), "stone_warm", bevel_w=0.028)
b.add_chamfer_box((1.68, 0.24, 0.24), (0.0, -0.435, 1.38), "stone_warm", bevel_w=0.028)
b.add_chamfer_box((0.28, 0.28, 0.30), (0.0, -0.455, 1.40), "stone_slate", bevel_w=0.028)
for cx_c in (-0.96, 0.96):
    b.add_chamfer_box((0.18, 0.32, 0.24), (cx_c, -0.425, 1.72), "wood_dark", bevel_w=0.025)
b.add_chamfer_box((2.62, 1.07, 0.20), (0.0, -0.085, 1.88), "wood_dark", bevel_w=0.035)
b.add_box((1.20, 0.36, 1.08), (0.0, 0.26, 0.72), "iron_dark", step_col=4)
for gx in (-0.42, 0.42):
    b.add_box((0.066, 0.38, 0.095), (gx, -0.28, 0.23), "iron_dark")
    b.add_box((0.082, 0.082, 0.24), (gx, -0.495, 0.32), "iron_dark")
b.add_box((0.92, 0.056, 0.056), (0.0, -0.495, 0.255), "iron_dark")
b.add_tapered_limb(0.095, 0.085, (-0.46, -0.39, 0.34), (0.46, -0.34, 0.36), "wood_cedar", sides=7)
b.add_tapered_limb(0.085, 0.075, (-0.38, -0.16, 0.36), (0.40, -0.30, 0.47), "wood_dark", sides=7)
flame = BlockBuilder("HearthFlame")
for x, bend, height, radius in [(-0.245, -0.065, 0.79, 0.14), (-0.02, 0.075, 1.02, 0.205), (0.225, 0.055, 0.73, 0.14)]:
    waist = (x + bend, -0.29, 0.40 + (height - 0.40) * 0.55)
    flame.add_tapered_limb(radius, radius * 0.65, (x, -0.29, 0.40), waist, "window_night")
    flame.add_tapered_limb(radius * 0.68, 0.01, waist, (x - bend * 0.45, -0.26, height), "window_night")
    flame.add_tapered_limb(radius * 0.64, 0.012, (x, -0.435, 0.43), (x + bend, -0.41, waist[2]),
                           "window_night", mat_idx=1, step_col=1)
b.add_tapered_limb(0.09, 0.05, (-0.92, -0.18, 1.98), (-0.92, -0.18, 2.34), "brass_gold", sides=8)
b.add_box((0.08, 0.08, 0.16), (-0.92, -0.18, 2.43), "window_night", mat_idx=1, step_col=0)
b.add_tapered_limb(0.11, 0.07, (0.88, -0.18, 1.98), (0.88, -0.18, 2.28), "fabric_teal", sides=8)
b.add_chamfer_box((1.10, 0.10, 0.76), (0.0, -0.33, 2.62), "wood_dark", bevel_w=0.025)
b.add_box((0.90, 0.05, 0.56), (0.0, -0.375, 2.62), "foliage_meadow")
b.add_box((0.88, 0.036, 0.24), (0.0, -0.395, 2.77), "sky_water")
b.finish_and_export(kit_col, inset=flame)

# 30. 客厅流苏镶边编织羊毛大地毯 (4.4m x 3.0m)
b = BlockBuilder("in_rug_parlor_large")
b.add_chamfer_box((4.40, 3.00, 0.032), (0.0, 0.0, 0.016), "fabric_cream", bevel_w=0.012)
b.add_chamfer_box((3.98, 2.58, 0.032), (0.0, 0.0, 0.024), "fabric_coral", bevel_w=0.012)
b.add_chamfer_box((3.32, 1.94, 0.032), (0.0, 0.0, 0.032), "wall_butter", bevel_w=0.012)
b.add_chamfer_box((1.92, 0.98, 0.032), (0.0, 0.0, 0.040), "fabric_teal", bevel_w=0.012)
for fy in (-1.32, -0.88, -0.44, 0.0, 0.44, 0.88, 1.32):
    b.add_box((0.14, 0.12, 0.020), (-2.25, fy, 0.014), "fabric_cream")
    b.add_box((0.14, 0.12, 0.020), ( 2.25, fy, 0.014), "fabric_cream")
b.finish_and_export(kit_col)

# 31. 书房流苏鼠尾草青绿大织毯 (3.8m x 2.6m)
b = BlockBuilder("in_rug_sage_large")
b.add_chamfer_box((3.80, 2.60, 0.032), (0.0, 0.0, 0.016), "fabric_cream", bevel_w=0.012)
b.add_chamfer_box((3.42, 2.22, 0.032), (0.0, 0.0, 0.025), "roof_moss_green", bevel_w=0.012)
b.add_chamfer_box((2.46, 1.36, 0.032), (0.0, 0.0, 0.034), "fabric_teal", bevel_w=0.012)
for fy in (-1.10, -0.55, 0.0, 0.55, 1.10):
    b.add_box((0.14, 0.12, 0.020), (-1.95, fy, 0.014), "fabric_cream")
    b.add_box((0.14, 0.12, 0.020), ( 1.95, fy, 0.014), "fabric_cream")
b.finish_and_export(kit_col)

# 32. 高精雕滚边圆扶手三人软包大沙发 (车削圆锥木腿 + 3 分体倒角厚坐垫 + 3 分体拉扣靠垫 + 圆柱滚边扶手)
b = BlockBuilder("in_sofa_plush")
for lx in (-1.12, 1.12):
    for ly in (-0.38, 0.38):
        b.add_tapered_limb(0.045, 0.075, (lx, ly, 0.0), (lx, ly, 0.22), "wood_dark", sides=7)
b.add_chamfer_box((2.52, 1.00, 0.26), (0.0, 0.0, 0.33), "fabric_teal", bevel_w=0.045)
b.add_chamfer_box((2.50, 0.98, 0.07), (0.0, 0.0, 0.21), "wood_oak", bevel_w=0.02) # 实木底框饰边
for cx in (-0.74, 0.0, 0.74):
    b.add_chamfer_box((0.72, 0.84, 0.20), (cx, -0.05, 0.54), "fabric_teal", bevel_w=0.05, step_col=1)
    b.add_chamfer_box((0.72, 0.26, 0.62), (cx,  0.34, 0.88), "fabric_teal", bevel_w=0.05)
for sx in (-1.18, 1.18):
    b.add_chamfer_box((0.28, 0.98, 0.50), (sx, -0.01, 0.58), "fabric_teal", bevel_w=0.05)
    b.add_tapered_limb(0.17, 0.17, (sx, -0.50, 0.82), (sx, 0.48, 0.82), "fabric_teal", sides=10, smooth=True)
b.add_chamfer_box((0.46, 0.22, 0.42), (-0.84, 0.08, 0.82), "fabric_ochre", bevel_w=0.05, rot_euler=(0.18, 0.0, 0.22))
b.add_chamfer_box((0.44, 0.22, 0.40), ( 0.82, 0.08, 0.80), "fabric_cream", bevel_w=0.05, rot_euler=(0.18, 0.0, -0.20))
b.finish_and_export(kit_col)

# 33. 高精雕曲木扶手珊瑚红单人阅读椅
b = BlockBuilder("in_armchair_coral")
for lx in (-0.46, 0.46):
    for ly in (-0.38, 0.38):
        b.add_tapered_limb(0.04, 0.065, (lx, ly, 0.0), (lx, ly, 0.22), "wood_dark", sides=7)
b.add_chamfer_box((1.08, 1.00, 0.26), (0.0, 0.0, 0.34), "fabric_coral", bevel_w=0.045)
b.add_chamfer_box((0.88, 0.84, 0.20), (0.0, -0.04, 0.54), "fabric_coral", bevel_w=0.05, step_col=1)
b.add_chamfer_box((0.94, 0.26, 0.72), (0.0, 0.36, 0.88), "fabric_coral", bevel_w=0.05)
for sx in (-0.50, 0.50):
    b.add_chamfer_box((0.16, 0.98, 0.12), (sx, -0.02, 0.72), "wood_oak", bevel_w=0.03)
    b.add_tapered_limb(0.055, 0.055, (sx, -0.42, 0.34), (sx, -0.42, 0.70), "wood_oak", sides=6)
    b.add_tapered_limb(0.055, 0.055, (sx,  0.34, 0.34), (sx,  0.34, 0.70), "wood_oak", sides=6)
b.add_chamfer_box((0.62, 0.20, 0.36), (0.0, 0.12, 0.72), "fabric_cream", bevel_w=0.045, rot_euler=(0.18, 0.0, 0.0))
b.finish_and_export(kit_col)

# 34. 高精雕双层格栅橡木茶几组
b = BlockBuilder("in_coffee_table_set")
b.add_chamfer_box((1.76, 1.00, 0.12), (0.0, 0.0, 0.62), "wood_oak", bevel_w=0.03)
for sy_slat in (-0.28, -0.09, 0.09, 0.28):
    b.add_chamfer_box((1.48, 0.13, 0.06), (0.0, sy_slat, 0.22), "wood_cedar", bevel_w=0.015)
for lx in (-0.74, 0.74):
    for ly in (-0.38, 0.38):
        b.add_tapered_limb(0.045, 0.068, (lx, ly, 0.0), (lx, ly, 0.58), "wood_dark", sides=7)
b.add_tapered_limb(0.14, 0.18, (-0.34, 0.04, 0.68), (-0.34, 0.04, 0.94), "terracotta_pot", sides=8)
b.add_tapered_limb(0.08, 0.09, ( 0.06, -0.14, 0.68), ( 0.06, -0.14, 0.84), "fabric_cream", sides=8)
b.add_chamfer_box((0.46, 0.34, 0.08), ( 0.48, 0.08, 0.72), "wall_cream", bevel_w=0.02, rot_euler=(0.0, 0.0, 0.22))
b.finish_and_export(kit_col)

# 35. 高精雕凹凸框门乡村橱柜料理台 (内凹框芯橱门 + 鹅颈黄铜双阀水龙头 + 陶瓷农舍水槽 + 储物陶罐)
b = BlockBuilder("in_kitchen_counter")
b.add_chamfer_box((3.04, 0.90, 1.04), (0.0, 0.0, 0.52), "wall_sage", bevel_w=0.03)
b.add_chamfer_box((3.18, 1.00, 0.13), (0.0, -0.02, 1.10), "wood_oak", bevel_w=0.03)
b.add_box((3.06, 0.16, 0.12), (0.0, 0.42, 1.21), "wall_cream") # 后挡水瓷砖条
# 外露农舍白瓷水槽 (Farmhouse Apron Sink) 与鹅颈铜龙头
b.add_chamfer_box((0.92, 0.72, 0.26), (-0.65, -0.14, 1.04), "fabric_cream", bevel_w=0.03)
b.add_box((0.76, 0.54, 0.08), (-0.65, -0.10, 1.15), "sky_water")
b.add_tapered_limb(0.035, 0.03, (-0.65, 0.26, 1.16), (-0.65, 0.22, 1.46), "brass_gold", sides=6)
b.add_box((0.06, 0.18, 0.06), (-0.65, 0.14, 1.44), "brass_gold")
for tap_x in (-0.80, -0.50):
    b.add_tapered_limb(0.035, 0.035, (tap_x, 0.26, 1.16), (tap_x, 0.26, 1.26), "brass_gold", sides=6)
for cx in (-1.12, -0.38, 0.38, 1.12):
    b.add_chamfer_box((0.64, 0.07, 0.78), (cx, -0.46, 0.50), "roof_moss_green", bevel_w=0.02)
    b.add_box((0.48, 0.06, 0.60), (cx, -0.48, 0.50), "wall_sage") # 门芯浅凹对比
    b.add_foliage_puff((0.045, 0.045, 0.045), (cx + (0.20 if cx < 0 else -0.20), -0.52, 0.56), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
b.add_chamfer_box((0.56, 0.42, 0.06), (0.55, -0.06, 1.19), "wood_cedar", bevel_w=0.02)
b.add_tapered_limb(0.13, 0.15, (1.18, 0.12, 1.16), (1.18, 0.12, 1.46), "terracotta_pot", sides=8)
b.add_foliage_puff((0.10, 0.10, 0.06), (1.18, 0.12, 1.49), "wood_dark", mat_idx=0, subdiv=1, wobble=0.0)
b.finish_and_export(kit_col)

# 36. 高精雕复古铸铁柴火灶 (黄铜护杆 + 拱形观火格栅窗 + 四炉眼 + 黄铜茶壶与铸铁煎锅)
b = BlockBuilder("in_stove_castiron")
b.add_chamfer_box((1.38, 0.92, 0.88), (0.0, 0.0, 0.56), "iron_dark", bevel_w=0.035)
b.add_chamfer_box((1.46, 1.00, 0.10), (0.0, -0.02, 1.02), "iron_dark", bevel_w=0.03)
b.add_tapered_limb(0.025, 0.025, (-0.68, -0.56, 0.98), (0.68, -0.56, 0.98), "brass_gold", sides=6)
for lx in (-0.58, 0.58):
    for ly in (-0.36, 0.36):
        b.add_tapered_limb(0.05, 0.08, (lx, ly, 0.0), (lx, ly, 0.16), "iron_dark", sides=6)
b.add_chamfer_box((0.56, 0.07, 0.34), (-0.28, -0.468, 0.54), "iron_dark", bevel_w=0.02)
b.add_box((0.46, 0.04, 0.24), (-0.28, -0.495, 0.54), "window_night", mat_idx=1, step_col=2)
b.add_chamfer_box((0.46, 0.07, 0.44), ( 0.34, -0.468, 0.54), "iron_dark", bevel_w=0.02)
b.add_box((0.10, 0.05, 0.06), (0.18, -0.512, 0.56), "brass_gold")
b.add_tapered_limb(0.13, 0.12, (0.0, 0.26, 1.05), (0.0, 0.26, 2.94), "iron_dark", sides=8)
b.add_tapered_limb(0.15, 0.15, (0.0, 0.26, 2.90), (0.0, 0.26, 2.98), "brass_gold", sides=8)
b.add_tapered_limb(0.18, 0.14, (-0.34, -0.08, 1.07), (-0.34, -0.08, 1.36), "brass_gold", sides=8)
b.add_tapered_limb(0.21, 0.19, ( 0.34, -0.06, 1.07), ( 0.34, -0.06, 1.16), "iron_dark", sides=8)
b.finish_and_export(kit_col)

# 37. 高精雕托架挂墙橡木碗碟架
b = BlockBuilder("in_wall_shelf_dishes")
for sz_h in (0.0, 0.68):
    b.add_chamfer_box((2.52, 0.36, 0.10), (0.0, -0.18, sz_h), "wood_oak", bevel_w=0.02)
    b.add_box((2.44, 0.05, 0.05), (0.0, -0.34, sz_h + 0.12), "wood_dark") # 防滑木护栏杆
for sx in (-1.14, 0.0, 1.14):
    b.add_chamfer_box((0.10, 0.34, 0.92), (sx, -0.18, 0.34), "wood_dark", bevel_w=0.02)
for px in (-0.76, -0.40, -0.04):
    b.add_tapered_limb(0.16, 0.16, (px, -0.14, 0.22), (px, -0.20, 0.22), "fabric_cream", sides=10)
for px, rmp in ((-0.62, "terracotta_pot"), (-0.22, "fabric_teal"), (0.38, "brass_gold"), (0.78, "fabric_coral")):
    b.add_tapered_limb(0.11, 0.12, (px, -0.18, 0.73), (px, -0.18, 0.98), rmp, sides=8)
b.finish_and_export(kit_col)

# 38. 高精雕倒角车削腿乡村餐桌 + 亚麻垂边桌旗 + 瓷盘果篮
b = BlockBuilder("in_dining_table_round")
b.add_chamfer_box((1.88, 1.46, 0.12), (0.0, 0.0, 0.92), "wood_oak", bevel_w=0.035)
b.add_box((1.62, 1.20, 0.10), (0.0, 0.0, 0.82), "wood_dark")
b.add_chamfer_box((1.92, 0.50, 0.15), (0.0, 0.0, 0.925), "fabric_cream", bevel_w=0.02)
for lx in (-0.76, 0.76):
    for ly in (-0.56, 0.56):
        b.add_tapered_limb(0.048, 0.078, (lx, ly, 0.0), (lx, ly, 0.86), "wood_dark", sides=8)
for px, py in ((-0.58, 0.0), (0.58, 0.0), (0.0, -0.46), (0.0, 0.46)):
    b.add_tapered_limb(0.14, 0.16, (px, py, 0.98), (px, py, 1.01), "fabric_cream", sides=10)
b.add_tapered_limb(0.18, 0.24, (0.0, 0.0, 0.98), (0.0, 0.0, 1.14), "wood_cedar", sides=8)
b.add_foliage_puff((0.10, 0.10, 0.09), (-0.08, 0.0, 1.18), "roof_berry_red", mat_idx=0, subdiv=1, wobble=0.02)
b.add_foliage_puff((0.09, 0.09, 0.09), ( 0.09, 0.04, 1.18), "fabric_ochre", mat_idx=0, subdiv=1, wobble=0.02)
b.finish_and_export(kit_col)

# 39. 高精雕温莎三纺锤靠背实木椅 (告别一整块死木板，采用三根纤细纺锤立棂 + 车削斜撑木腿!)
b = BlockBuilder("in_chair_wood")
b.add_chamfer_box((0.66, 0.64, 0.10), (0.0, 0.0, 0.54), "wood_oak", bevel_w=0.025)
for lx in (-0.26, 0.26):
    for ly in (-0.24, 0.24):
        b.add_tapered_limb(0.035, 0.052, (lx * 1.08, ly * 1.08, 0.0), (lx, ly, 0.52), "wood_dark", sides=6)
    b.add_tapered_limb(0.042, 0.036, (lx, 0.26, 0.56), (lx, 0.30, 1.22), "wood_oak", sides=6)
for sp_x in (-0.13, 0.0, 0.13):
    b.add_tapered_limb(0.024, 0.024, (sp_x, 0.26, 0.56), (sp_x, 0.29, 1.18), "wood_oak", sides=5)
b.add_chamfer_box((0.68, 0.10, 0.14), (0.0, 0.30, 1.20), "wood_oak", bevel_w=0.025)
b.finish_and_export(kit_col)

# 40. 高精雕挑檐顶冠双联四层大书架 (每格独立错落排布：不等高立书、斜靠书、横叠书摞与绿植陶罐/木匣点缀)
b = BlockBuilder("in_bookcase_double")
b.add_box((2.44, 0.12, 3.02), (0.0, 0.22, 1.70), "wood_dark")
b.add_chamfer_box((2.56, 0.60, 0.24), (0.0, 0.0, 0.12), "wood_dark", bevel_w=0.03)
b.add_chamfer_box((2.70, 0.68, 0.18), (0.0, -0.04, 3.32), "wood_oak", bevel_w=0.035)
b.add_chamfer_box((2.58, 0.62, 0.10), (0.0, -0.02, 3.20), "wood_dark", bevel_w=0.02)
for vx in (-1.18, 0.0, 1.18):
    b.add_chamfer_box((0.16, 0.56, 2.96), (vx, -0.01, 1.70), "wood_dark", bevel_w=0.02)
for bay_x in (-0.59, 0.59):
    for si, shelf_z in enumerate((0.26, 0.96, 1.66, 2.36)):
        if si > 0:
            b.add_chamfer_box((1.06, 0.56, 0.09), (bay_x, -0.01, shelf_z), "wood_oak", bevel_w=0.015)
# 8 compartments with distinct organic groupings (upright varied books, tilted books, flat stacks & curios)
_SHELF_LAYOUTS = {
    (-0.59, 3): [("u", -0.41, 0.12, 0.54, "fabric_navy", 0.0), ("u", -0.29, 0.10, 0.40, "fabric_cream", 0.0), ("u", -0.18, 0.09, 0.47, "fabric_coral", 0.0), ("u", -0.07, 0.12, 0.34, "wood_cedar", 0.0), ("u", 0.07, 0.10, 0.42, "fabric_teal", 0.33), ("vase", 0.34, "fabric_cream")],
    ( 0.59, 3): [("stack", -0.24, [(0.41, 0.08, "fabric_navy"), (0.37, 0.07, "fabric_cream"), (0.32, 0.07, "fabric_ochre")]), ("u", 0.16, 0.10, 0.43, "fabric_coral", -0.26), ("u", 0.30, 0.12, 0.52, "fabric_teal", 0.0), ("u", 0.42, 0.10, 0.36, "wood_cedar", 0.0)],
    (-0.59, 2): [("plant", -0.34), ("stack", -0.07, [(0.28, 0.07, "fabric_ochre"), (0.25, 0.06, "fabric_cream")]), ("u", 0.16, 0.10, 0.41, "fabric_navy", -0.35), ("u", 0.30, 0.12, 0.49, "fabric_coral", 0.0), ("u", 0.43, 0.10, 0.37, "fabric_teal", 0.0)],
    ( 0.59, 2): [("u", -0.42, 0.10, 0.48, "wood_cedar", 0.0), ("u", -0.31, 0.11, 0.33, "fabric_cream", 0.0), ("u", -0.19, 0.12, 0.51, "fabric_teal", 0.0), ("u", -0.08, 0.09, 0.39, "fabric_ochre", 0.0), ("u", 0.02, 0.10, 0.43, "fabric_navy", 0.24), ("stack", 0.29, [(0.34, 0.07, "fabric_coral"), (0.31, 0.07, "fabric_cream")])],
    (-0.59, 1): [("stack", -0.28, [(0.38, 0.09, "fabric_teal"), (0.35, 0.08, "fabric_ochre"), (0.29, 0.07, "wood_cedar")]), ("u", 0.10, 0.10, 0.37, "fabric_cream", -0.31), ("u", 0.23, 0.12, 0.49, "fabric_navy", 0.0), ("u", 0.34, 0.10, 0.34, "fabric_coral", 0.0), ("u", 0.43, 0.09, 0.45, "fabric_ochre", 0.0)],
    ( 0.59, 1): [("box", -0.32, 0.32, 0.24, "wood_cedar"), ("u", -0.04, 0.11, 0.49, "fabric_navy", 0.0), ("u", 0.07, 0.11, 0.48, "fabric_navy", 0.0), ("u", 0.18, 0.10, 0.35, "fabric_cream", 0.0), ("u", 0.32, 0.10, 0.40, "fabric_coral", 0.31)],
    (-0.59, 0): [("box", -0.26, 0.41, 0.34, "wood_cedar"), ("u", 0.09, 0.13, 0.55, "fabric_teal", 0.0), ("u", 0.23, 0.12, 0.51, "fabric_ochre", 0.0), ("u", 0.36, 0.14, 0.54, "fabric_navy", 0.0)],
    ( 0.59, 0): [("u", -0.41, 0.12, 0.51, "fabric_ochre", 0.0), ("u", -0.29, 0.11, 0.39, "fabric_coral", 0.0), ("u", -0.18, 0.10, 0.46, "fabric_cream", 0.0), ("u", -0.05, 0.10, 0.42, "fabric_teal", 0.30), ("stack", 0.25, [(0.40, 0.10, "fabric_navy"), (0.37, 0.09, "wood_cedar"), (0.34, 0.08, "fabric_cream")])],
}
for (bay_x, si), entries in _SHELF_LAYOUTS.items():
    shelf_z = (0.26, 0.96, 1.66, 2.36)[si]
    base_z = shelf_z + 0.05
    for ei, e in enumerate(entries):
        y_jit = (ei % 3 - 1) * 0.006
        if e[0] == "u":
            _, bx, bw, bh, brmp, tilt = e
            b.add_chamfer_box((bw * 0.96, 0.34 + y_jit, bh), (bay_x + bx, -0.06 + y_jit, base_z + 0.004 + bh * 0.5), brmp, bevel_w=0.012, rot_euler=(0.0, tilt, 0.0))
        elif e[0] == "stack":
            _, bx, stk = e
            cz = base_z + 0.004
            for si_b, (sw, sth, srmp) in enumerate(stk):
                b.add_chamfer_box((sw, 0.32 - si_b * 0.006, sth), (bay_x + bx, -0.06, cz + sth * 0.5), srmp, bevel_w=0.01)
                cz += sth + 0.004
        elif e[0] == "box":
            _, bx, bw, bh, brmp = e
            b.add_chamfer_box((bw, 0.34, bh), (bay_x + bx, -0.06, base_z + bh * 0.5), brmp, bevel_w=0.015)
        elif e[0] == "plant":
            _, bx = e
            b.add_chamfer_box((0.18, 0.18, 0.18), (bay_x + bx, -0.07, base_z + 0.09), "terracotta_pot", bevel_w=0.015)
            b.add_foliage_puff((0.14, 0.14, 0.14), (bay_x + bx, -0.07, base_z + 0.24), "foliage_meadow", mat_idx=0, subdiv=1)
        elif e[0] == "vase":
            _, bx, brmp = e
            b.add_chamfer_box((0.15, 0.15, 0.24), (bay_x + bx, -0.07, base_z + 0.12), brmp, bevel_w=0.02)
b.finish_and_export(kit_col)

# 41. 高精雕三抽屉银行家灯写字台
b = BlockBuilder("in_writing_desk")
b.add_chamfer_box((2.08, 0.98, 0.12), (0.0, 0.0, 0.92), "wood_oak", bevel_w=0.03)
b.add_chamfer_box((0.64, 0.88, 0.82), (0.66, 0.0, 0.45), "wood_dark", bevel_w=0.025)
for dz in (0.24, 0.48, 0.72):
    b.add_chamfer_box((0.52, 0.06, 0.19), (0.66, -0.45, dz), "wood_cedar", bevel_w=0.015)
    b.add_foliage_puff((0.035, 0.035, 0.035), (0.66, -0.49, dz), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
for ly in (-0.38, 0.38):
    b.add_tapered_limb(0.045, 0.072, (-0.88, ly, 0.0), (-0.88, ly, 0.88), "wood_dark", sides=7)
b.add_chamfer_box((0.64, 0.46, 0.04), (-0.18, -0.10, 1.00), "fabric_cream", bevel_w=0.01)
b.add_chamfer_box((0.36, 0.28, 0.18), ( 0.58, 0.16, 1.07), "fabric_navy", bevel_w=0.02)
b.add_tapered_limb(0.10, 0.04, (-0.66, 0.18, 0.98), (-0.66, 0.18, 1.34), "brass_gold", sides=8)
b.add_chamfer_box((0.38, 0.24, 0.18), (-0.66, 0.14, 1.40), "window_night", bevel_w=0.03, mat_idx=1, step_col=0)
b.finish_and_export(kit_col)

# 42. 高精雕四角黄铜球柱拼布宽木床 (车削四床柱 + 黄铜球饰 + 雕花床头板 + 翻折奶油被领与蓬松软枕)
b = BlockBuilder("in_bed_wide")
b.add_chamfer_box((2.16, 2.62, 0.32), (0.0, 0.0, 0.34), "wood_oak", bevel_w=0.035)
b.add_chamfer_box((2.18, 0.16, 1.18), (0.0, 1.24, 0.72), "wood_dark", bevel_w=0.03)
b.add_chamfer_box((1.84, 0.16, 0.72), (0.0, 1.22, 0.82), "wood_cedar", bevel_w=0.025) # 床头内嵌芯板
b.add_chamfer_box((2.18, 0.16, 0.66), (0.0, -1.24, 0.44), "wood_dark", bevel_w=0.03)
for px in (-1.08, 1.08):
    b.add_tapered_limb(0.09, 0.075, (px,  1.24, 0.0), (px,  1.24, 1.42), "wood_dark", sides=8)
    b.add_foliage_puff((0.10, 0.10, 0.10), (px,  1.24, 1.48), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
    b.add_tapered_limb(0.085, 0.07, (px, -1.24, 0.0), (px, -1.24, 0.86), "wood_dark", sides=8)
    b.add_foliage_puff((0.09, 0.09, 0.09), (px, -1.24, 0.92), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
b.add_chamfer_box((2.02, 2.40, 0.28), (0.0, 0.0, 0.60), "fabric_cream", bevel_w=0.05)
b.add_chamfer_box((0.78, 0.48, 0.22), (-0.48, 0.84, 0.82), "wall_cream", bevel_w=0.06, rot_euler=(-0.15, 0.0, 0.0))
b.add_chamfer_box((0.78, 0.48, 0.22), ( 0.48, 0.84, 0.82), "wall_cream", bevel_w=0.06, rot_euler=(-0.15, 0.0, 0.0))
b.add_chamfer_box((2.06, 1.56, 0.30), (0.0, -0.38, 0.63), "roof_moss_green", bevel_w=0.055)
b.add_chamfer_box((2.07, 0.28, 0.31), (0.0,  0.34, 0.64), "fabric_cream", bevel_w=0.04) # 翻折被领
b.add_chamfer_box((2.08, 0.46, 0.30), (0.0, -0.90, 0.66), "fabric_coral", bevel_w=0.05)
b.finish_and_export(kit_col)

# 43. 高精雕八角喇叭花黄铜留声机与帝国伞罩落地灯
b = BlockBuilder("in_gramophone")
b.add_chamfer_box((0.72, 0.72, 0.82), (0.0, 0.0, 0.41), "wood_dark", bevel_w=0.03)
b.add_chamfer_box((0.54, 0.06, 0.52), (0.0, -0.36, 0.42), "wood_cedar", bevel_w=0.02)
b.add_chamfer_box((0.60, 0.60, 0.14), (0.0, 0.0, 0.88), "wood_cedar", bevel_w=0.025)
b.add_tapered_limb(0.22, 0.22, (0.0, 0.0, 0.95), (0.0, 0.0, 0.99), "iron_dark", sides=12)
b.add_tapered_limb(0.04, 0.03, (0.0, 0.20, 0.96), (0.0, 0.18, 1.28), "brass_gold", sides=6)
b.add_tapered_limb(0.05, 0.14, (0.0, 0.16, 1.26), (0.0, 0.02, 1.38), "brass_gold", sides=8, smooth=True)
b.add_tapered_limb(0.14, 0.30, (0.0, 0.02, 1.38), (0.0, -0.22, 1.54), "brass_gold", sides=10, smooth=True)
b.finish_and_export(kit_col)

b = BlockBuilder("in_floor_lamp")
b.add_tapered_limb(0.26, 0.18, (0.0, 0.0, 0.0), (0.0, 0.0, 0.10), "wood_dark", sides=10)
b.add_tapered_limb(0.055, 0.04, (0.0, 0.0, 0.10), (0.0, 0.0, 1.82), "wood_oak", sides=8)
b.add_foliage_puff((0.075, 0.075, 0.075), (0.0, 0.0, 1.25), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
b.add_tapered_limb(0.34, 0.20, (0.0, 0.0, 1.76), (0.0, 0.0, 2.24), "window_night", sides=10, mat_idx=1, smooth=True, step_col=1)
b.finish_and_export(kit_col)

b = BlockBuilder("in_planter_tall")
b.add_tapered_limb(0.26, 0.34, (0.0, 0.0, 0.0), (0.0, 0.0, 0.58), "terracotta_pot", sides=8)
b.add_tapered_limb(0.36, 0.36, (0.0, 0.0, 0.54), (0.0, 0.0, 0.64), "terracotta_pot", sides=8)
b.add_tapered_limb(0.07, 0.05, (0.0, 0.0, 0.55), (0.0, 0.0, 1.45), "wood_dark", sides=6)
for rad, pos, rmp in [
    ((0.48, 0.45, 0.32), ( 0.00,  0.00, 1.36), "foliage_meadow"),
    ((0.38, 0.36, 0.28), (-0.28, -0.16, 1.08), "foliage_pine"),
    ((0.36, 0.35, 0.28), ( 0.28, -0.14, 1.64), "foliage_meadow"),
]:
    b.add_foliage_puff(rad, pos, rmp, mat_idx=2, subdiv=2, wobble=0.08)
b.finish_and_export(kit_col)

b = BlockBuilder("in_wooden_trunk")
b.add_box((1.42, 0.72, 0.64), (0.0, 0.0, 0.32), "wood_cedar")
b.add_box((1.46, 0.76, 0.14), (0.0, 0.0, 0.66), "wood_dark")
b.add_box((0.16, 0.78, 0.68), (-0.46, 0.0, 0.36), "brass_gold")
b.add_box((0.16, 0.78, 0.68), ( 0.46, 0.0, 0.36), "brass_gold")
b.finish_and_export(kit_col)

b = BlockBuilder("in_potting_bench")
b.add_box((1.85, 0.68, 0.14), (0.0, 0.0, 0.86), "wood_drift")
for lx in (-0.78, 0.78):
    for ly in (-0.26, 0.26):
        b.add_box((0.14, 0.14, 0.82), (lx, ly, 0.41), "wood_dark")
for px, rmp in ((-0.52, "foliage_meadow"), (0.02, "foliage_flower"), (0.54, "foliage_pine")):
    b.add_box((0.32, 0.32, 0.28), (px, 0.0, 1.06), "terracotta_pot")
    b.add_box((0.28, 0.28, 0.32), (px, 0.0, 1.32), rmp, mat_idx=2)
b.finish_and_export(kit_col)


# ==============================================================================
# PART 4: r4 SUMMERHOUSE 级可自由贴墙/叠放微积木与模块化扩展件 (Composable Micro-Blocks)
# ==============================================================================

# 48. 挂墙田园风景油画框 (mount: wall, 支持多画布主题变体)
b = BlockBuilder("wall_painting_landscape")
b.add_box((1.18, 0.10, 0.86), (0.0, -0.05, 0.0), "wood_dark")
b.add_box((0.98, 0.11, 0.66), (0.0, -0.07, 0.0), "sky_water")
b.add_box((0.96, 0.12, 0.28), (0.0, -0.08, -0.18), "foliage_meadow")
b.add_box((0.46, 0.125, 0.22), (-0.22, -0.085, -0.10), "foliage_pine")
b.add_box((0.18, 0.125, 0.18), ( 0.26, -0.085,  0.16), "wall_butter")
b.finish_and_export(kit_col)

# 49. 挂墙古典黄铜摆钟 (mount: wall)
b = BlockBuilder("wall_clock_pendulum")
b.add_box((0.46, 0.16, 0.90), (0.0, -0.08, -0.01), "wood_dark")
b.add_box((0.54, 0.20, 0.12), (0.0, -0.105, 0.48), "wood_oak")
b.add_box((0.32, 0.05, 0.32), (0.0, -0.17, 0.20), "fabric_cream")
b.add_box((0.06, 0.04, 0.14), (0.0, -0.195, 0.23), "iron_dark")
b.add_box((0.20, 0.04, 0.34), (0.0, -0.165, -0.20), "iron_dark", step_col=4)
b.add_box((0.12, 0.04, 0.12), (0.0, -0.19, -0.24), "brass_gold")
b.finish_and_export(kit_col)

# 50. 挂墙玄关衣帽围巾木挂架 (mount: wall)
b = BlockBuilder("wall_coat_rack")
b.add_box((1.36, 0.10, 0.18), (0.0, -0.05, 0.28), "wood_oak")
for px in (-0.48, -0.16, 0.16, 0.48):
    b.add_box((0.08, 0.18, 0.08), (px, -0.12, 0.28), "brass_gold")
# 悬挂的针织长围巾与草编宽檐帽
b.add_box((0.24, 0.16, 0.78), (-0.48, -0.14, -0.12), "fabric_coral")
b.add_box((0.44, 0.18, 0.40), ( 0.18, -0.16,  0.14), "roof_honey_thatch")
b.add_box((0.26, 0.22, 0.22), ( 0.18, -0.19,  0.14), "fabric_teal")
b.finish_and_export(kit_col)

# 51. 挂墙几何编织挂毯旗 (mount: wall)
b = BlockBuilder("wall_banner_tapestry")
b.add_box((0.96, 0.11, 0.10), (0.0, -0.055, 0.56), "wood_dark")
b.add_box((0.78, 0.06, 1.02), (0.0, -0.045, 0.02), "fabric_cream")
b.add_box((0.58, 0.04, 0.62), (0.0, -0.080, 0.08), "fabric_teal")
b.add_box((0.30, 0.036, 0.28), (0.0, -0.102, 0.12), "fabric_ochre")
b.finish_and_export(kit_col)

# 52. 桌面木托盘茶壶双杯组 (mount: surface — 可叠放到任意桌、柜、台面)
b = BlockBuilder("prop_teapot_cups")
b.add_box((0.54, 0.38, 0.05), (0.0, 0.0, 0.025), "wood_dark")
b.add_box((0.24, 0.24, 0.24), (-0.10, 0.02, 0.16), "fabric_teal")
b.add_box((0.14, 0.14, 0.08), (-0.10, 0.02, 0.30), "brass_gold")
b.add_box((0.13, 0.13, 0.13), ( 0.14, -0.07, 0.11), "fabric_cream")
b.add_box((0.13, 0.13, 0.13), ( 0.16,  0.09, 0.11), "fabric_cream")
b.finish_and_export(kit_col)

# 53. 桌面错落精装书册叠 (mount: surface)
b = BlockBuilder("prop_book_stack")
b.add_box((0.42, 0.32, 0.10), (0.0, 0.0, 0.05), "fabric_navy", rot_euler=(0.0, 0.0, 0.06))
b.add_box((0.38, 0.28, 0.09), (0.01, -0.01, 0.145), "fabric_coral", rot_euler=(0.0, 0.0, -0.14))
b.add_box((0.34, 0.25, 0.08), (-0.01, 0.01, 0.23), "fabric_ochre", rot_euler=(0.0, 0.0, 0.18))
b.finish_and_export(kit_col)

# 54. 桌面黄铜暖罩小台灯 (mount: surface, 自带夜间声明式点光源)
b = BlockBuilder("prop_table_lamp")
b.add_box((0.22, 0.22, 0.06), (0.0, 0.0, 0.03), "wood_dark")
b.add_box((0.10, 0.10, 0.32), (0.0, 0.0, 0.20), "brass_gold")
b.add_box((0.36, 0.36, 0.26), (0.0, 0.0, 0.44), "window_night", mat_idx=1, step_col=1)
b.finish_and_export(kit_col)

# 55. 桌面/窗台迷你红陶香草盆栽 (mount: surface)
b = BlockBuilder("prop_potted_herb")
b.add_box((0.28, 0.28, 0.24), (0.0, 0.0, 0.12), "terracotta_pot")
b.add_box((0.34, 0.34, 0.24), (0.0, 0.0, 0.32), "foliage_meadow", mat_idx=2)
b.add_box((0.14, 0.14, 0.14), (0.06, -0.06, 0.46), "foliage_flower", mat_idx=2, step_col=1)
b.finish_and_export(kit_col)

# 56. 桌面乡村欧包果酱竹篮 (mount: surface)
b = BlockBuilder("prop_bread_basket")
b.add_box((0.48, 0.36, 0.14), (0.0, 0.0, 0.07), "wood_cedar")
b.add_box((0.24, 0.18, 0.16), (-0.08, 0.0, 0.18), "roof_honey_thatch", rot_euler=(0.0, 0.0, 0.15))
b.add_box((0.16, 0.16, 0.20), ( 0.12, 0.02, 0.20), "roof_berry_red")
b.add_box((0.12, 0.12, 0.05), ( 0.12, 0.02, 0.31), "fabric_cream")
b.finish_and_export(kit_col)

# 57. 室内床头柜/沙发边几 (mount: ground, is_surface_host: true, top_y = 0.72m)
b = BlockBuilder("in_nightstand_wood")
b.add_box((0.76, 0.64, 0.62), (0.0, 0.0, 0.35), "wood_oak")
b.add_box((0.84, 0.70, 0.10), (0.0, 0.0, 0.67), "wood_dark")
for lx in (-0.30, 0.30):
    for ly in (-0.24, 0.24):
        b.add_box((0.10, 0.10, 0.12), (lx, ly, 0.06), "wood_dark")
b.add_box((0.58, 0.06, 0.22), (0.0, -0.33, 0.48), "wood_cedar")
b.add_box((0.10, 0.08, 0.08), (0.0, -0.37, 0.48), "brass_gold")
b.finish_and_export(kit_col)

# 58. 模块化青石汀步地砖 (mount: ground, is_flat_floor: true, 可在庭院自由铺路)
b = BlockBuilder("stone_path_slab_2m")
for sx, sy, sw, sd, rmp in [
    (-0.52, -0.22, 0.72, 0.54, "stone_warm"),
    ( 0.38, -0.26, 0.82, 0.56, "stone_field"),
    (-0.36,  0.34, 0.78, 0.50, "stone_field"),
    ( 0.48,  0.32, 0.68, 0.48, "stone_warm"),
]:
    b.add_box((sw, sd, 0.08), (sx, sy, 0.04), rmp)
b.finish_and_export(kit_col)

# 59. 铁艺悬臂木雕店招挂牌 (mount: wall, 适配面包房/茶屋/百草铺/旅店多变体)
b = BlockBuilder("wall_shop_signboard")
b.add_box((0.12, 0.14, 0.46), (0.0, -0.06, 0.18), "iron_dark")
b.add_box((0.10, 0.92, 0.10), (0.0, -0.48, 0.34), "iron_dark")
b.add_box((0.08, 0.42, 0.08), (0.0, -0.26, 0.16), "iron_dark", rot_euler=(0.65, 0.0, 0.0))
for cy in (-0.34, -0.74):
    b.add_box((0.06, 0.06, 0.14), (0.0, cy, 0.24), "brass_gold")
b.add_box((0.12, 0.68, 0.50), (0.0, -0.54, -0.06), "wood_dark")
b.add_box((0.14, 0.56, 0.38), (0.0, -0.54, -0.06), "wall_butter")
b.add_box((0.15, 0.28, 0.18), (0.0, -0.54, -0.08), "roof_terracotta")
b.add_box((0.16, 0.14, 0.10), (0.0, -0.54,  0.04), "brass_gold")
b.finish_and_export(kit_col)

# 60. 二层拱冠石锁木格窗 (mount: wall, 专为双层挑檐楼宇与阁楼山墙设计)
b = BlockBuilder("window_arched_2f")
b.add_box((1.04, 0.20, 1.24), (0.0, -0.06, 0.0), "wood_dark")
b.add_box((0.76, 0.18, 0.22), (0.0, -0.066, 0.66), "wood_dark")
b.add_box((0.24, 0.23, 0.26), (0.0, -0.105, 0.72), "stone_warm") # 拱顶楔石
b.add_box((0.80, 0.12, 1.02), (0.0, -0.11, 0.02), "window_night", mat_idx=1, step_col=1)
b.add_box((0.84, 0.156, 0.09), (0.0, -0.14, 0.044), "wood_dark")
b.add_box((0.09, 0.16, 1.052), (0.0, -0.14, 0.044), "wood_dark")
b.add_box((1.20, 0.34, 0.14), (0.0, -0.16, -0.64), "stone_warm") # 厚石窗台
b.finish_and_export(kit_col)

# 61. 二层悬挑木护栏花箱小阳台 (mount: wall, 宽 2.3m)
b = BlockBuilder("wall_balcony_wood_2m")
b.add_box((2.32, 0.92, 0.16), (0.0, -0.46, 0.0), "wood_oak")
for bx in (-0.92, 0.0, 0.92):
    b.add_box((0.16, 0.76, 0.22), (bx, -0.38, -0.16), "wood_dark", rot_euler=(0.32, 0.0, 0.0))
for px in (-1.06, -0.36, 0.36, 1.06):
    b.add_box((0.12, 0.12, 0.86), (px, -0.84, 0.48), "wood_dark")
for side_x in (-1.06, 1.06):
    b.add_box((0.14, 0.86, 0.12), (side_x, -0.44, 0.88), "wood_oak")
    b.add_box((0.12, 0.12, 0.86), (side_x, -0.08, 0.48), "wood_dark")
b.add_box((2.28, 0.14, 0.12), (0.0, -0.84, 0.88), "wood_oak")
b.add_box((2.22, 0.10, 0.10), (0.0, -0.84, 0.48), "wood_oak")
# 阳台外挂双联盛开花箱
for fx, flw_c in ((-0.58, 0), (0.58, 1)):
    b.add_box((0.78, 0.28, 0.24), (fx, -0.96, 0.76), "terracotta_pot")
    b.add_box((0.72, 0.25, 0.22), (fx, -0.98, 0.94), "foliage_meadow", mat_idx=2)
    b.add_box((0.22, 0.22, 0.18), (fx, -1.00, 1.06), "foliage_flower", mat_idx=2, step_col=flw_c)
b.finish_and_export(kit_col)

# 62. 模块化商业街石板路与路缘石 (mount: ground, is_flat_floor: true, 3.0m x 2.2m 可无缝拼接街道)
b = BlockBuilder("street_cobble_plaza_3m")
b.add_box((3.00, 2.16, 0.056), (0.0, 0.0, 0.028), "stone_field")
for cy in (-1.02, 1.02):
    for cx in (-1.12, -0.38, 0.38, 1.12):
        b.add_box((0.70, 0.22, 0.056), (cx, cy, 0.062), "stone_slate" if int(abs(cx*10)) % 2 == 0 else "stone_warm")
for r_i, ry in enumerate((-0.56, 0.0, 0.56)):
    off_x = 0.22 if r_i % 2 == 1 else -0.18
    for c_i, rx in enumerate((-1.05, -0.35, 0.35, 1.05)):
        px = max(-1.18, min(1.18, rx + off_x * 0.4))
        rmp = "stone_warm" if (r_i + c_i) % 2 == 0 else "stone_field"
        b.add_box((0.62, 0.46, 0.044), (px, ry, 0.054), rmp)
b.finish_and_export(kit_col)


# ==============================================================================
# PART 4B: r6 SUMMERHOUSE 级模块化地形地块、水岸、灌木爬藤与可连刷花草库 (12 件)
# ==============================================================================

# 63. 模块化高差缓坡草丘地块 (mount: ground, is_surface_host: true — 多个叠拼即可捏出起伏草坡，顶面可摆树/长椅/小屋!)
b = BlockBuilder("terrain_mound_grass_4m")
b.add_tapered_limb(2.15, 1.82, (0.0, 0.0, -0.15), (0.0, 0.0, 0.66), "wood_cedar", sides=10)
b.add_tapered_limb(1.92, 1.72, (0.0, 0.0, 0.56), (0.0, 0.0, 0.80), "foliage_meadow", sides=10, mat_idx=0, smooth=True)
for rx, ry, rs in ((-1.75, -0.95, 0.42), (1.65, -1.05, 0.38), (-0.45, -1.82, 0.35), (1.25, 1.35, 0.40)):
    b.add_rock_poly((rs, rs * 0.85, rs * 0.72), (rx, ry, 0.24), "stone_field", seed_phase=rx * 2.1)
b.finish_and_export(kit_col)

# 64. 青苔山崖岩块地块 (mount: ground, is_surface_host: true)
b = BlockBuilder("terrain_cliff_rock_3m")
b.add_rock_poly((1.45, 1.05, 0.92), ( 0.00,  0.00, 0.62), "stone_field", seed_phase=0.4)
b.add_rock_poly((0.95, 0.82, 0.72), (-0.95, -0.22, 0.48), "stone_warm", seed_phase=1.7)
b.add_rock_poly((0.88, 0.78, 0.64), ( 0.98, -0.18, 0.42), "stone_slate", seed_phase=2.9)
b.add_foliage_puff((1.15, 0.78, 0.22), (0.0, 0.02, 1.24), "foliage_meadow", mat_idx=0, subdiv=2, wobble=0.06)
b.finish_and_export(kit_col)

# 65. 鹅卵石岸睡莲小水塘地块 (mount: ground, is_flat_floor: true — 在庭院任意位置摆放独立池塘水景!)
b = BlockBuilder("terrain_pond_water_4m")
b.add_tapered_limb(1.92, 1.78, (0.0, 0.0, -0.04), (0.0, 0.0, 0.14), "stone_field", sides=12)
b.add_tapered_limb(1.58, 1.56, (0.0, 0.0, 0.02), (0.0, 0.0, 0.16), "sky_water", sides=12, step_col=1)
b.add_tapered_limb(1.12, 1.10, (0.0, 0.0, 0.03), (0.0, 0.0, 0.165), "sky_water", sides=10, step_col=2)
# 岸边错落鹅卵石 + 水面浮萍睡莲与粉荷花
for ang_i in range(11):
    ang = ang_i * (math.pi * 2.0 / 11.0)
    rr = 1.68 + (ang_i % 2) * 0.10
    rmp = "stone_warm" if ang_i % 2 == 0 else ("roof_moss_green" if ang_i % 5 == 0 else "stone_field")
    b.add_rock_poly((0.34, 0.28, 0.22), (math.cos(ang) * rr, math.sin(ang) * rr * 0.82, 0.14), rmp, seed_phase=ang)
for lx, ly, lr in ((-0.48, -0.22, 0.26), (0.42, 0.18, 0.24), (-0.15, 0.38, 0.20)):
    b.add_tapered_limb(lr, lr, (lx, ly, 0.16), (lx, ly, 0.185), "foliage_meadow", sides=8, mat_idx=2)
b.add_foliage_puff((0.14, 0.14, 0.12), (-0.46, -0.22, 0.24), "foliage_flower", mat_idx=2, subdiv=1, step_col=0)
b.finish_and_export(kit_col)

# 66. 暖土碎石乡间小径块 (mount: ground, is_flat_floor: true, brushable: true — 按住左键拖拽即可刷出蜿蜒泥土花径)
b = BlockBuilder("terrain_dirt_path_2m")
b.add_tapered_limb(1.08, 0.98, (0.0, 0.0, -0.02), (0.0, 0.0, 0.045), "wood_drift", sides=9)
for sx, sy, sr, rmp in ((-0.42, -0.18, 0.26, "stone_warm"), (0.38, 0.22, 0.24, "stone_field"), (0.06, -0.34, 0.18, "stone_warm")):
    b.add_tapered_limb(sr, sr * 0.92, (sx, sy, 0.01), (sx, sy, 0.06), rmp, sides=7)
b.finish_and_export(kit_col)

# 67. 高精雕双干银白桦树 (修长分叉白桦树干+黑斑树皮节理+9 团轻盈错落羽状树冠)
b = BlockBuilder("tree_birch_lowpoly")
b.add_tapered_limb(0.23, 0.11, (-0.12, 0.0, 0.0), (-0.42, -0.08, 3.35), "wall_cream", sides=7)
b.add_tapered_limb(0.19, 0.10, ( 0.14, 0.04, 0.0), ( 0.52,  0.06, 2.85), "wall_cream", sides=7)
b.add_tapered_limb(0.10, 0.05, (-0.32, -0.06, 2.35), (-0.92, -0.18, 3.05), "wall_cream", sides=5)
for bz, bx in ((0.55, -0.16), (1.15, -0.22), (1.85, -0.30), (2.45, -0.36), (0.85, 0.24), (1.55, 0.34), (2.15, 0.42)):
    b.add_box((0.18, 0.26, 0.07), (bx, -0.06, bz), "wood_dark")
for rad, pos, rmp in [
    ((0.76, 0.72, 0.62), (-0.42, -0.10, 3.52), "foliage_meadow"),
    ((0.62, 0.58, 0.50), (-0.96, -0.22, 3.12), "foliage_pine"),
    ((0.58, 0.54, 0.46), (-0.12, -0.48, 3.34), "foliage_meadow"),
    ((0.70, 0.66, 0.56), ( 0.56,  0.04, 2.98), "foliage_pine"),
    ((0.56, 0.54, 0.46), ( 0.92, -0.18, 2.74), "foliage_meadow"),
    ((0.58, 0.56, 0.48), ( 0.24,  0.38, 3.42), "foliage_pine"),
    ((0.62, 0.58, 0.52), (-0.28, -0.14, 4.12), "foliage_meadow"),
    ((0.54, 0.52, 0.46), ( 0.26, -0.16, 3.96), "foliage_meadow"),
    ((0.46, 0.44, 0.40), (-0.04, -0.12, 4.52), "foliage_meadow"),
]:
    b.add_foliage_puff(rad, pos, rmp, mat_idx=2, subdiv=2, wobble=0.11)
b.finish_and_export(kit_col)

# 68. 盛放绣球花圆灌木丛 (mount: ground, brushable: true, 球面法线圆润叶丛 + 繁花簇)
b = BlockBuilder("env_bush_hydrangea")
b.add_foliage_puff((0.72, 0.66, 0.54), ( 0.00,  0.00, 0.42), "foliage_meadow", mat_idx=2, subdiv=2, wobble=0.10)
b.add_foliage_puff((0.52, 0.48, 0.42), (-0.42, -0.12, 0.34), "foliage_pine", mat_idx=2, subdiv=2, wobble=0.10)
b.add_foliage_puff((0.48, 0.46, 0.40), ( 0.44, -0.08, 0.34), "foliage_meadow", mat_idx=2, subdiv=2, wobble=0.10)
for fx, fy, fz in ((-0.28, -0.42, 0.62), (0.24, -0.45, 0.58), (0.02, -0.22, 0.82), (-0.52, -0.26, 0.48), (0.50, -0.24, 0.46)):
    b.add_foliage_puff((0.20, 0.18, 0.16), (fx, fy, fz), "wall_sky", mat_idx=2, subdiv=1, wobble=0.05, step_col=1)
b.finish_and_export(kit_col)

# 69. 庭院圆润修剪绿篱条 2m (mount: ground)
b = BlockBuilder("env_hedge_trimmed_2m")
for hx_pos in (-0.68, 0.0, 0.68):
    b.add_foliage_puff((0.56, 0.42, 0.52), (hx_pos, 0.0, 0.46), "foliage_pine" if hx_pos == 0.0 else "foliage_meadow", mat_idx=2, subdiv=2, wobble=0.06)
b.finish_and_export(kit_col)

# 70. 爬墙紫藤/蔷薇垂挂花瀑 (mount: wall — 瞄准任意一层/二层外墙与阳台自动贴合垂落!)
b = BlockBuilder("wall_wisteria_vine")
b.add_tapered_limb(0.06, 0.04, (-0.75, -0.06, 0.32), (0.75, -0.06, 0.28), "wood_dark", sides=5)
for vx, vz, vr in ((-0.58, 0.24, 0.30), (-0.18, 0.28, 0.34), (0.24, 0.26, 0.32), (0.62, 0.22, 0.28)):
    b.add_foliage_puff((vr, 0.18, vr * 0.78), (vx, -0.12, vz), "foliage_meadow", mat_idx=2, subdiv=2, wobble=0.09)
for bx, bz, blen in ((-0.56, -0.14, 0.42), (-0.22, -0.22, 0.52), (0.16, -0.18, 0.46), (0.54, -0.12, 0.38)):
    b.add_foliage_puff((0.16, 0.15, blen * 0.65), (bx, -0.16, bz), "roof_lavender", mat_idx=2, subdiv=1, wobble=0.08, step_col=0)
b.finish_and_export(kit_col)

# 71. 可连刷 3D 野花草丛簇 (mount: ground, is_flat_floor: true, brushable: true)
b = BlockBuilder("env_wildflower_patch")
for ang_i in range(7):
    ang = ang_i * 0.9
    gx = math.cos(ang) * 0.26 * ((ang_i % 3) * 0.4 + 0.5)
    gy = math.sin(ang) * 0.24 * ((ang_i % 2) * 0.5 + 0.5)
    tx = gx + math.cos(ang) * 0.18
    ty = gy + math.sin(ang) * 0.18
    b.add_tapered_limb(0.055, 0.012, (gx, gy, 0.0), (tx, ty, 0.42 + (ang_i % 3) * 0.08), "foliage_meadow", sides=4, mat_idx=2, smooth=True)
for fx, fy, fh, fc in ((-0.16, -0.12, 0.48, 1), (0.18, -0.08, 0.54, 0), (0.02, 0.16, 0.44, 3)):
    b.add_foliage_puff((0.10, 0.10, 0.08), (fx, fy, fh), "foliage_flower", mat_idx=2, subdiv=1, wobble=0.03, step_col=fc)
b.finish_and_export(kit_col)

# 72. 可连刷 3D 高草与林下蕨叶簇 (mount: ground, is_flat_floor: true, brushable: true)
b = BlockBuilder("env_tall_grass_tuft")
for i in range(9):
    ang = i * (math.pi * 2.0 / 9.0) + 0.2
    r0 = 0.08 + (i % 2) * 0.10
    r1 = r0 + 0.24 + (i % 3) * 0.06
    h_tip = 0.46 + (i % 3) * 0.12
    rmp = "foliage_meadow" if i % 2 == 0 else "foliage_pine"
    b.add_tapered_limb(0.065, 0.012, (math.cos(ang)*r0, math.sin(ang)*r0, 0.0), (math.cos(ang)*r1, math.sin(ang)*r1, h_tip), rmp, sides=4, mat_idx=2, smooth=True)
b.finish_and_export(kit_col)

# 73. 水岸摇曳香蒲芦苇丛 (mount: ground, is_flat_floor: true, brushable: true)
b = BlockBuilder("env_waterside_reeds")
for rx, ry, rh, has_head in ((-0.18, -0.06, 1.18, True), (0.04, 0.08, 1.32, True), (0.22, -0.08, 1.06, False), (-0.06, -0.16, 0.92, False), (0.16, 0.14, 0.88, False)):
    b.add_tapered_limb(0.035, 0.015, (rx, ry, 0.0), (rx * 1.35, ry * 1.35, rh), "foliage_pine", sides=5, mat_idx=2, smooth=True)
    if has_head:
        b.add_tapered_limb(0.055, 0.052, (rx * 1.22, ry * 1.22, rh - 0.34), (rx * 1.30, ry * 1.30, rh - 0.10), "wood_cedar", sides=6, mat_idx=2, smooth=True)
b.finish_and_export(kit_col)

# 74. 可连刷青苔野石簇 (mount: ground, brushable: true)
b = BlockBuilder("env_mossy_boulders")
b.add_rock_poly((0.46, 0.38, 0.34), (-0.16, 0.04, 0.22), "stone_field", seed_phase=0.5)
b.add_rock_poly((0.32, 0.28, 0.24), ( 0.28, -0.14, 0.16), "stone_warm", seed_phase=1.9)
b.add_rock_poly((0.24, 0.22, 0.18), ( 0.06,  0.28, 0.12), "roof_moss_green", seed_phase=3.1)
b.finish_and_export(kit_col)


# ==============================================================================
# PART 4C: r14 新一代建筑外立面、庭院构筑物与全品类精雕室内资产扩充库 (24 件 · 二头身 1:1 真实米制直出)
# ==============================================================================

# 75. 三面凸肚飘窗 (mount: wall — 斜切三联格窗 + 铜瓦攒尖雨披 + 雕花牛腿托架 + 窗台花簇)
b = BlockBuilder("window_bay_oriel")
b.add_chamfer_box((2.16, 0.16, 1.56), (0.0, -0.06, 0.04), "wood_dark", bevel_w=0.025)
b.add_chamfer_box((1.96, 0.56, 0.16), (0.0, -0.28, -0.68), "wood_oak", bevel_w=0.03)
for cx in (-0.68, 0.0, 0.68):
    b.add_chamfer_box((0.16, 0.48, 0.24), (cx, -0.24, -0.86), "wood_dark", bevel_w=0.025, rot_euler=(0.38, 0.0, 0.0))
# 正面主窗扇 + 左右 38° 斜面侧窗扇
b.add_chamfer_box((1.06, 0.14, 1.36), (0.0, -0.54, 0.04), "wall_cream", bevel_w=0.02)
b.add_box((0.86, 0.10, 1.12), (0.0, -0.58, 0.06), "window_night", mat_idx=1, step_col=1)
b.add_box((0.90, 0.14, 0.07), (0.0, -0.58, 0.08), "wood_dark")
b.add_box((0.07, 0.126, 1.16), (0.0, -0.583, 0.08), "wood_dark")
for sgn in (-1.0, 1.0):
    ang_z = sgn * 0.66
    b.add_chamfer_box((0.68, 0.14, 1.36), (sgn * 0.76, -0.32, 0.04), "wall_cream", bevel_w=0.02, rot_euler=(0.0, 0.0, ang_z))
    # Offset along the angled panel normal. Each visible layer stands 2 cm proud.
    pane_x = sgn * 0.76 + 0.04 * math.sin(ang_z)
    pane_y = -0.32 - 0.04 * math.cos(ang_z)
    b.add_box((0.50, 0.10, 1.10), (pane_x, pane_y, 0.06), "window_night", mat_idx=1, step_col=1, rot_euler=(0.0, 0.0, ang_z))
    b.add_box((0.54, 0.14, 0.07), (pane_x, pane_y, 0.08), "wood_dark", rot_euler=(0.0, 0.0, ang_z))
# 三面坡石板飘窗顶盖 (背面严格平齐墙面 y<=0.02，内外墙通用零穿墙!) + 迷你黄铜宝顶
b.add_chamfer_box((2.24, 0.64, 0.14), (0.0, -0.31, 0.76), "wood_dark", bevel_w=0.025)
b.add_chamfer_box((1.36, 0.60, 0.16), (0.0, -0.29, 0.90), "roof_slate_blue", bevel_w=0.03, rot_euler=(0.24, 0.0, 0.0))
for sgn in (-1.0, 1.0):
    b.add_chamfer_box((0.72, 0.54, 0.14), (sgn * 0.72, -0.26, 0.88), "roof_slate_blue", bevel_w=0.025, rot_euler=(0.18, -sgn * 0.28, sgn * 0.52))
b.add_chamfer_box((0.92, 0.34, 0.14), (0.0, -0.18, 1.02), "roof_slate_blue", bevel_w=0.025)
b.add_tapered_limb(0.07, 0.02, (0.0, -0.18, 1.08), (0.0, -0.18, 1.28), "brass_gold", sides=6)
for fx, fc in ((-0.36, 0), (0.0, 1), (0.36, 3)):
    b.add_foliage_puff((0.18, 0.15, 0.14), (fx, -0.62, -0.54), "foliage_meadow", mat_idx=2, subdiv=1, wobble=0.06)
    b.add_foliage_puff((0.11, 0.10, 0.10), (fx, -0.66, -0.45), "foliage_flower", mat_idx=2, subdiv=1, step_col=fc)
b.finish_and_export(kit_col)

# 76. 圆拱玫瑰花格窗 (mount: wall — 十二瓣石砌拱圈 + 暖光彩绘玻璃 + 八辐黄铜车轮窗棂)
b = BlockBuilder("window_round_rose")
b.add_tapered_limb(0.74, 0.74, (0.0, 0.0, 0.0), (0.0, -0.088, 0.0), "wood_dark", sides=12)
for i in range(12):
    ang = i * (math.pi * 2.0 / 12.0)
    rmp = "stone_warm" if i % 3 == 0 else "stone_field"
    sz_k = 0.25 if i % 3 == 0 else 0.20
    b.add_chamfer_box((sz_k, 0.21, sz_k), (math.cos(ang) * 0.69, -0.112, math.sin(ang) * 0.69), rmp, bevel_w=0.025, rot_euler=(0.0, -ang, 0.0))
b.add_tapered_limb(0.58, 0.58, (0.0, -0.092, 0.0), (0.0, -0.152, 0.0), "window_night", sides=12, mat_idx=1, step_col=1)
for i in range(4):
    ang = i * (math.pi / 4.0)
    b.add_box((1.14, 0.036 + i * 0.005, 0.065), (0.0, -0.174 - i * 0.003, 0.0), "wood_dark", rot_euler=(0.0, ang, 0.0))
b.add_tapered_limb(0.16, 0.16, (0.0, -0.148, 0.0), (0.0, -0.226, 0.0), "brass_gold", sides=10)
b.finish_and_export(kit_col)

# 77. 屋顶阁楼老虎窗 (mount: surface — 可直接吸附放置在斜屋顶/折线谷仓顶上)
b = BlockBuilder("roof_dormer_gable")
b.add_chamfer_box((1.42, 1.38, 1.14), (0.0, 0.06, 0.57), "wall_cream", bevel_w=0.03)
for sx in (-0.70, 0.70):
    b.add_box((0.12, 1.42, 1.11), (sx, 0.05, 0.56), "wood_dark")
b.add_chamfer_box((1.06, 0.16, 0.96), (0.0, -0.64, 0.58), "wood_dark", bevel_w=0.025)
b.add_box((0.82, 0.08, 0.74), (0.0, -0.69, 0.58), "window_night", mat_idx=1, step_col=1)
b.add_box((0.86, 0.06, 0.06), (0.0, -0.72, 0.58), "wood_oak")
b.add_box((0.06, 0.05, 0.78), (0.0, -0.732, 0.58), "wood_oak")
b.add_chamfer_box((1.22, 0.24, 0.12), (0.0, -0.72, 0.08), "stone_warm", bevel_w=0.02)
b.add_prism_gable(1.56, 1.54, 0.54, 1.10, "wall_cream")
dor_ang = 0.58
for side in (-1.0, 1.0):
    b.add_chamfer_box((1.04, 1.66, 0.12), (side * 0.44, 0.02, 1.38), "roof_terracotta", bevel_w=0.025, rot_euler=(0.0, side * dor_ang, 0.0))
b.add_chamfer_box((0.18, 1.70, 0.16), (0.0, 0.02, 1.66), "roof_berry_red", bevel_w=0.025)
b.add_tapered_limb(0.06, 0.015, (0.0, -0.76, 1.72), (0.0, -0.76, 1.96), "brass_gold", sides=6)
b.finish_and_export(kit_col)

# 78. 黄铜风向标屋脊尖塔 (mount: surface — 八角铅灰钟楼座 + 方位十字针 + 黄铜风信鸡)
b = BlockBuilder("roof_weathervane_spire")
b.add_tapered_limb(0.46, 0.38, (0.0, 0.0, -0.06), (0.0, 0.0, 0.36), "roof_slate_blue", sides=8)
b.add_tapered_limb(0.42, 0.10, (0.0, 0.0, 0.36), (0.0, 0.0, 0.88), "roof_slate_blue", sides=8)
b.add_tapered_limb(0.055, 0.028, (0.0, 0.0, 0.84), (0.0, 0.0, 1.92), "brass_gold", sides=8)
b.add_foliage_puff((0.11, 0.11, 0.11), (0.0, 0.0, 1.24), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
b.add_box((0.72, 0.05, 0.05), (0.0, 0.0, 1.48), "iron_dark")
b.add_box((0.05, 0.72, 0.05), (0.0, 0.0, 1.48), "iron_dark")
b.add_chamfer_box((0.54, 0.05, 0.14), (0.04, 0.0, 1.76), "brass_gold", bevel_w=0.015)
b.add_tapered_limb(0.09, 0.01, (-0.20, 0.0, 1.76), (-0.36, 0.0, 1.76), "brass_gold", sides=4)
b.add_chamfer_box((0.18, 0.06, 0.22), (0.14, 0.0, 1.88), "roof_berry_red", bevel_w=0.015)
b.finish_and_export(kit_col)

# 79. 法式条纹咖啡馆遮阳篷 3.2m (mount: wall — 7 道红白相间斜篷布 + 扇贝垂帘 + 铁艺折叠撑杆)
b = BlockBuilder("awning_striped_cafe_3m")
b.add_chamfer_box((3.24, 0.14, 0.16), (0.0, -0.06, 0.42), "wood_dark", bevel_w=0.02)
num_stripes = 9
sw_each = 3.20 / num_stripes
for si in range(num_stripes):
    sx = -1.60 + (si + 0.5) * sw_each
    rmp = "fabric_coral" if si % 2 == 0 else "fabric_cream"
    b.add_chamfer_box((sw_each + 0.015, 1.18, 0.09), (sx, -0.56, 0.18), rmp, bevel_w=0.018, rot_euler=(0.40, 0.0, 0.0))
    b.add_chamfer_box((sw_each * 0.94, 0.08, 0.22), (sx, -1.09, -0.11), rmp, bevel_w=0.02)
for ax in (-1.48, 1.48):
    b.add_box((0.07, 1.04, 0.07), (ax, -0.54, -0.14), "iron_dark", rot_euler=(0.24, 0.0, 0.0))
    b.add_chamfer_box((0.12, 0.12, 0.26), (ax, -0.06, -0.26), "iron_dark", bevel_w=0.02)
    b.add_foliage_puff((0.06, 0.06, 0.06), (ax, -1.04, -0.04), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
b.finish_and_export(kit_col)

# 80. 双开拱楣玻璃法式店铺正门 (mount: ground — 二头身挑高 3.18m + 半圆扇形气窗 + 黄铜长拉手 + 双阶迎宾石)
b = BlockBuilder("door_double_glass_french")
b.add_chamfer_box((2.46, 0.28, 2.74), (0.0, -0.14, 1.47), "stone_warm", bevel_w=0.038)
b.add_chamfer_box((2.68, 0.42, 0.20), (0.0, -0.21, 2.86), "stone_warm", bevel_w=0.035)
b.add_chamfer_box((2.14, 0.22, 2.54), (0.0, -0.16, 1.41), "wall_cream", bevel_w=0.03)
b.add_box((1.88, 0.08, 0.42), (0.0, -0.25, 2.38), "window_night", mat_idx=1, step_col=1)
for idx_a, ang_d in enumerate((-0.55, 0.0, 0.55)):
    b.add_box((0.06, 0.06 + idx_a * 0.004, 0.44), (math.sin(ang_d) * 0.42, -0.275, 2.38), "wall_cream", rot_euler=(0.0, ang_d, 0.0))
b.add_chamfer_box((2.04, 0.20, 0.11), (0.0, -0.21, 2.12), "wall_cream", bevel_w=0.02)
for sgn in (-1.0, 1.0):
    dx = sgn * 0.50
    b.add_chamfer_box((0.95, 0.16, 1.98), (dx, -0.19, 1.09), "wall_cream", bevel_w=0.025)
    b.add_chamfer_box((0.76, 0.18, 0.48), (dx, -0.205, 0.36), "wall_lavender", bevel_w=0.02)
    b.add_box((0.74, 0.06, 1.24), (dx, -0.255, 1.34), "window_night", mat_idx=1, step_col=1)
    for gz in (1.02, 1.46):
        b.add_box((0.78, 0.055, 0.055), (dx, -0.276, gz), "wall_cream")
    b.add_box((0.055, 0.045, 1.26), (dx, -0.285, 1.34), "wall_cream")
    b.add_chamfer_box((0.07, 0.09, 0.44), (sgn * 0.12, -0.295, 1.04), "brass_gold", bevel_w=0.015)
b.add_chamfer_box((2.58, 0.48, 0.11), (0.0, -0.24, 0.055), "stone_warm", bevel_w=0.03)
b.finish_and_export(kit_col)

# 81. 紫藤木构廊架拱门 3.3m (mount: ground — 净高 3.06m 适配二头身角色穿行 + 雕花梁头 + 垂坠紫藤花串)
b = BlockBuilder("arch_pergola_trellis_3m")
for sx in (-1.36, 1.36):
    for sy in (-0.54, 0.54):
        b.add_chamfer_box((0.36, 0.36, 0.34), (sx, sy, 0.17), "stone_warm", bevel_w=0.04)
        b.add_chamfer_box((0.20, 0.20, 2.86), (sx, sy, 1.75), "wood_dark", bevel_w=0.025)
        b.add_box((0.12, 0.12, 0.56), (sx - (0.24 if sx > 0 else -0.24), sy, 2.84), "wood_oak", rot_euler=(0.0, (0.72 if sx > 0 else -0.72), 0.0))
for sy in (-0.54, 0.54):
    b.add_chamfer_box((3.56, 0.18, 0.22), (0.0, sy, 3.18), "wood_oak", bevel_w=0.03)
for rx in (-1.52, -1.02, -0.51, 0.0, 0.51, 1.02, 1.52):
    b.add_chamfer_box((0.12, 1.66, 0.14), (rx, 0.0, 3.34), "wood_cedar", bevel_w=0.02)
# 廊顶云簇绿叶与垂坠紫藤花瀑
for px, py, pr in ((-1.15, -0.18, 0.48), (-0.42, 0.16, 0.56), (0.38, -0.12, 0.54), (1.12, 0.14, 0.46)):
    b.add_foliage_puff((pr, 0.52, 0.26), (px, py, 3.52), "foliage_meadow", mat_idx=2, subdiv=2, wobble=0.09)
for wx, wy, wz, wl in ((-1.05, -0.48, 2.98, 0.36), (-0.48, -0.52, 2.92, 0.44), (0.18, -0.50, 2.96, 0.40), (0.86, -0.46, 3.00, 0.34), (-0.22, 0.46, 2.96, 0.38), (0.58, 0.44, 2.98, 0.34)):
    b.add_foliage_puff((0.17, 0.16, wl), (wx, wy, wz), "roof_lavender", mat_idx=2, subdiv=1, wobble=0.07, step_col=0)
b.finish_and_export(kit_col)

# 82. 小屋根石砌许愿古井 (mount: ground — 十边形错缝石井圈 + 清澈井水 + 铁柄绞盘木桶 + 双坡小瓦顶)
b = BlockBuilder("bldg_stone_well_canopy")
b.add_tapered_limb(1.06, 1.02, (0.0, 0.0, 0.0), (0.0, 0.0, 0.16), "stone_warm", sides=10)
for ring_z, r_scale in ((0.30, 0.90), (0.56, 0.88), (0.82, 0.92)):
    for i in range(10):
        ang = i * (math.pi * 2.0 / 10.0) + (0.16 if ring_z == 0.56 else 0.0)
        rmp = "stone_warm" if (i + int(ring_z * 10)) % 3 == 0 else ("stone_slate" if i % 4 == 0 else "stone_field")
        b.add_chamfer_box((0.52, 0.28, 0.25), (math.cos(ang) * r_scale, math.sin(ang) * r_scale, ring_z), rmp, bevel_w=0.03, rot_euler=(0.0, 0.0, ang + math.pi * 0.5))
b.add_tapered_limb(0.74, 0.74, (0.0, 0.0, 0.10), (0.0, 0.0, 0.72), "sky_water", sides=10, step_col=1)
for sx in (-0.86, 0.86):
    b.add_chamfer_box((0.18, 0.18, 1.88), (sx, 0.0, 1.82), "wood_dark", bevel_w=0.025)
b.add_tapered_limb(0.14, 0.14, (-0.80, 0.0, 1.98), (0.80, 0.0, 1.98), "wood_oak", sides=8)
b.add_box((0.08, 0.08, 0.36), (0.98, 0.0, 1.84), "iron_dark")
b.add_box((0.20, 0.066, 0.08), (1.06, 0.0, 1.68), "iron_dark")
b.add_tapered_limb(0.03, 0.03, (0.0, -0.14, 1.38), (0.0, -0.14, 1.98), "roof_honey_thatch", sides=5)
b.add_tapered_limb(0.18, 0.22, (0.0, -0.14, 1.06), (0.0, -0.14, 1.38), "wood_cedar", sides=8)
b.add_box((0.38, 0.05, 0.05), (0.0, -0.14, 1.38), "iron_dark")
well_ang = 0.54
for side in (-1.0, 1.0):
    b.add_chamfer_box((1.28, 1.62, 0.13), (side * 0.54, 0.0, 2.86), "roof_terracotta", bevel_w=0.025, rot_euler=(0.0, side * well_ang, 0.0))
b.add_chamfer_box((0.20, 1.68, 0.16), (0.0, 0.0, 3.18), "roof_berry_red", bevel_w=0.025)
b.finish_and_export(kit_col)

# 83. 露天铁艺阳伞圆桌组 (mount: ground, is_surface_host: True — 桌面高 1.16m 可叠放咖啡蛋糕架 + 八瓣条纹阳伞)
b = BlockBuilder("outdoor_cafe_bistro_set")
for i in range(4):
    ang = i * (math.pi * 0.5) + 0.78
    b.add_box((0.76, 0.09, 0.10), (math.cos(ang) * 0.28, math.sin(ang) * 0.28, 0.08), "iron_dark", rot_euler=(0.0, -0.22, ang))
b.add_tapered_limb(0.10, 0.08, (0.0, 0.0, 0.06), (0.0, 0.0, 1.10), "iron_dark", sides=8)
b.add_tapered_limb(0.84, 0.86, (0.0, 0.0, 1.06), (0.0, 0.0, 1.14), "wood_dark", sides=12)
b.add_tapered_limb(0.80, 0.82, (0.0, 0.0, 1.12), (0.0, 0.0, 1.17), "fabric_cream", sides=12)
b.add_tapered_limb(0.055, 0.048, (0.0, 0.0, 1.16), (0.0, 0.0, 3.12), "brass_gold", sides=8)
# 八瓣双色斜肋遮阳大伞盖 (高 2.74~3.20m，不遮挡桌面茶点视线!)
for i in range(8):
    ang = i * (math.pi * 2.0 / 8.0)
    rmp = "fabric_coral" if i % 2 == 0 else "fabric_cream"
    cx = math.cos(ang) * 0.74
    cy = math.sin(ang) * 0.74
    b.add_chamfer_box((0.92, 0.78, 0.08), (cx, cy, 2.92), rmp, bevel_w=0.02, rot_euler=(0.0, 0.34, ang))
b.add_tapered_limb(0.18, 0.03, (0.0, 0.0, 3.12), (0.0, 0.0, 3.30), "brass_gold", sides=8)
b.finish_and_export(kit_col)

# 84. 贴墙菱格攀援花架 (mount: wall — 红陶长槽花箱 + 雪松斜交菱格木架 + 攀爬蔷薇繁花)
b = BlockBuilder("wall_flower_trellis_tall")
b.add_chamfer_box((1.42, 0.34, 0.34), (0.0, -0.18, -0.96), "terracotta_pot", bevel_w=0.03)
b.add_chamfer_box((1.48, 0.09, 2.04), (0.0, -0.06, 0.16), "wood_cedar", bevel_w=0.015) if False else None
for sx in (-0.70, 0.70):
    b.add_chamfer_box((0.09, 0.09, 2.12), (sx, -0.07, 0.18), "wood_dark", bevel_w=0.018)
for hz in (-0.78, 0.20, 1.20):
    b.add_chamfer_box((1.48, 0.09, 0.09), (0.0, -0.07, hz), "wood_dark", bevel_w=0.018)
for d_off in (-0.36, 0.0, 0.36):
    b.add_box((0.055, 0.05, 1.86), (d_off, -0.08, 0.22), "wood_cedar", rot_euler=(0.0, 0.42, 0.0))
    b.add_box((0.055, 0.05, 1.86), (d_off, -0.08, 0.22), "wood_cedar", rot_euler=(0.0, -0.42, 0.0))
for vx, vz, vr in ((-0.42, -0.58, 0.28), (0.18, -0.46, 0.30), (-0.18, 0.06, 0.32), (0.36, 0.34, 0.28), (-0.28, 0.74, 0.26), (0.14, 0.98, 0.22)):
    b.add_foliage_puff((vr, 0.16, vr * 0.92), (vx, -0.15, vz), "foliage_meadow", mat_idx=2, subdiv=2, wobble=0.08)
for fx, fz, fc in ((-0.38, -0.50, 0), (0.24, -0.38, 1), (-0.14, 0.14, 0), (0.38, 0.42, 3), (-0.24, 0.80, 1), (0.16, 1.04, 0)):
    b.add_foliage_puff((0.13, 0.12, 0.12), (fx, -0.22, fz), "fabric_coral", mat_idx=2, subdiv=1, step_col=fc)
b.finish_and_export(kit_col)

# 85. 古典立式胡桃木钢琴 (mount: ground, is_surface_host: True — 琴键床 1.18m + 88键黑白琴键 + 黄铜三踏板 + 乐谱架)
b = BlockBuilder("in_piano_upright")
b.add_chamfer_box((2.46, 0.76, 2.18), (0.0, 0.14, 1.09), "wood_dark", bevel_w=0.035)
b.add_chamfer_box((2.56, 0.84, 0.12), (0.0, 0.12, 2.22), "wood_dark", bevel_w=0.03)
for px in (-0.82, 0.0, 0.82):
    b.add_chamfer_box((0.68, 0.08, 0.74), (px, -0.25, 1.68), "wood_cedar", bevel_w=0.02)
    b.add_chamfer_box((0.68, 0.08, 0.72), (px, -0.25, 0.56), "wood_cedar", bevel_w=0.02)
# 悬挑琴键台与前支撑琴腿
b.add_chamfer_box((2.44, 0.52, 0.16), (0.0, -0.34, 1.12), "wood_dark", bevel_w=0.025)
for lx in (-1.12, 1.12):
    b.add_chamfer_box((0.16, 0.22, 1.06), (lx, -0.48, 0.53), "wood_dark", bevel_w=0.025)
    b.add_chamfer_box((0.18, 0.42, 0.22), (lx, -0.38, 1.24), "wood_oak", bevel_w=0.02)
# 象牙白琴键面 + 错落乌木黑键组
b.add_box((2.10, 0.30, 0.07), (0.0, -0.38, 1.21), "fabric_cream")
for ki in range(15):
    if ki % 7 in (2, 6):
        continue
    kx = -0.96 + ki * 0.138
    b.add_box((0.065, 0.18, 0.055), (kx, -0.33, 1.255), "iron_dark")
# 乐谱托架与摊开双页乐谱 + 底部黄铜三踏板
b.add_chamfer_box((0.88, 0.08, 0.10), (0.0, -0.27, 1.36), "brass_gold", bevel_w=0.015)
b.add_box((0.66, 0.06, 0.46), (0.0, -0.29, 1.60), "fabric_cream", rot_euler=(-0.18, 0.0, 0.0))
b.add_box((0.03, 0.07, 0.44), (0.0, -0.30, 1.60), "wood_oak", rot_euler=(-0.18, 0.0, 0.0))
for pdx in (-0.18, 0.0, 0.18):
    b.add_box((0.08, 0.22, 0.05), (pdx, -0.32, 0.10), "brass_gold")
b.finish_and_export(kit_col)

# 86. 天鹅绒雕花双人琴凳 (mount: ground, seat y=0.72m 零穿模二头身琴凳)
b = BlockBuilder("in_piano_bench_velvet")
b.add_chamfer_box((1.62, 0.80, 0.16), (0.0, 0.0, 0.54), "wood_dark", bevel_w=0.025)
b.add_chamfer_box((1.68, 0.86, 0.14), (0.0, 0.0, 0.66), "fabric_coral", bevel_w=0.04)
for bx in (-0.48, 0.0, 0.48):
    b.add_foliage_puff((0.05, 0.05, 0.03), (bx, 0.0, 0.73), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
for lx in (-0.70, 0.70):
    for ly in (-0.30, 0.30):
        b.add_tapered_limb(0.05, 0.075, (lx, ly, 0.06), (lx, ly, 0.48), "wood_dark", sides=8)
        b.add_tapered_limb(0.055, 0.045, (lx, ly, 0.0), (lx, ly, 0.08), "brass_gold", sides=8)
b.finish_and_export(kit_col)

# 87. 窗边软垫美人靠长榻 (mount: ground, 双 seat y=0.71m — 双抽屉储物底座 + 滚筒扶手枕 + 靠垫)
b = BlockBuilder("in_window_daybed_bench")
b.add_chamfer_box((3.24, 1.22, 0.54), (0.0, 0.0, 0.27), "wood_oak", bevel_w=0.03)
for dx in (-0.78, 0.78):
    b.add_chamfer_box((1.42, 0.08, 0.34), (dx, -0.60, 0.28), "wall_cream", bevel_w=0.02)
    b.add_chamfer_box((0.18, 0.08, 0.07), (dx, -0.65, 0.28), "brass_gold", bevel_w=0.015)
b.add_chamfer_box((3.18, 1.18, 0.20), (0.0, 0.0, 0.62), "wall_lavender", bevel_w=0.045)
b.add_chamfer_box((3.24, 0.14, 0.64), (0.0, 0.56, 0.88), "wood_oak", bevel_w=0.025)
for side_s in (-1.0, 1.0):
    b.add_tapered_limb(0.18, 0.18, (side_s * 1.38, -0.50, 0.86), (side_s * 1.38, 0.48, 0.86), "roof_lavender", sides=10, smooth=True)
for px, rmp, rot_z in ((-0.86, "fabric_cream", 0.08), (0.0, "roof_lavender", -0.04), (0.86, "fabric_cream", -0.08)):
    b.add_chamfer_box((0.72, 0.22, 0.48), (px, 0.36, 0.94), rmp, bevel_w=0.04, rot_euler=(-0.22, 0.0, rot_z))
b.finish_and_export(kit_col)

# 88. 双开门雕花穿衣镜大衣橱 (mount: ground — 高 4.16m 挑高冠顶 + 左木雕门右全身镜门 + 底部双抽屉)
b = BlockBuilder("in_wardrobe_armoire")
for lx in (-1.08, 1.08):
    for ly in (-0.42, 0.42):
        b.add_chamfer_box((0.18, 0.18, 0.18), (lx, ly, 0.09), "wood_dark", bevel_w=0.03)
b.add_chamfer_box((2.44, 1.04, 3.74), (0.0, 0.0, 2.02), "wood_oak", bevel_w=0.035)
b.add_chamfer_box((2.62, 1.16, 0.24), (0.0, -0.02, 3.96), "wood_dark", bevel_w=0.035)
b.add_chamfer_box((1.24, 1.18, 0.22), (0.0, -0.04, 4.12), "wood_oak", bevel_w=0.03)
for dx in (-0.58, 0.58):
    b.add_chamfer_box((1.06, 0.08, 0.46), (dx, -0.52, 0.48), "wood_cedar", bevel_w=0.02)
    b.add_foliage_puff((0.05, 0.05, 0.05), (dx, -0.57, 0.48), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
# 左门浮雕护板 + 右门拱顶穿衣镜面
b.add_chamfer_box((1.06, 0.08, 2.86), (-0.58, -0.52, 2.28), "wood_cedar", bevel_w=0.025)
b.add_chamfer_box((0.78, 0.10, 1.18), (-0.58, -0.54, 2.92), "wood_oak", bevel_w=0.02)
b.add_chamfer_box((0.78, 0.10, 1.12), (-0.58, -0.54, 1.54), "wood_oak", bevel_w=0.02)
b.add_chamfer_box((1.06, 0.08, 2.86), ( 0.58, -0.52, 2.28), "wood_cedar", bevel_w=0.025)
b.add_box((0.78, 0.09, 2.42), ( 0.58, -0.54, 2.28), "window_day", step_col=0)
for hx in (-0.12, 0.12):
    b.add_chamfer_box((0.06, 0.10, 0.24), (hx, -0.58, 2.18), "brass_gold", bevel_w=0.015)
b.finish_and_export(kit_col)

# 89. 拱形三面折镜梳妆台 (mount: ground, is_surface_host: True — 台面高 1.18m + 三折化妆镜 + 香水瓶组)
b = BlockBuilder("in_vanity_mirror_desk")
for lx in (-0.96, 0.96):
    for ly in (-0.40, 0.40):
        b.add_tapered_limb(0.05, 0.08, (lx, ly, 0.0), (lx, ly, 1.08), "wall_cream", sides=8)
b.add_chamfer_box((2.16, 0.98, 0.12), (0.0, 0.0, 1.14), "wood_oak", bevel_w=0.025)
for sx in (-0.72, 0.72):
    b.add_chamfer_box((0.64, 0.90, 0.36), (sx, 0.0, 0.92), "wall_cream", bevel_w=0.025)
    b.add_foliage_puff((0.045, 0.045, 0.045), (sx, -0.47, 0.92), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
b.add_chamfer_box((0.74, 0.90, 0.18), (0.0, 0.0, 1.01), "wall_cream", bevel_w=0.02)
# 中央拱顶主镜 + 左右微折侧翼镜
b.add_chamfer_box((0.92, 0.10, 1.38), (0.0, 0.38, 1.90), "brass_gold", bevel_w=0.02)
b.add_box((0.78, 0.11, 1.24), (0.0, 0.37, 1.90), "window_day", step_col=0)
for sgn in (-1.0, 1.0):
    b.add_chamfer_box((0.48, 0.09, 1.16), (sgn * 0.68, 0.28, 1.80), "wall_cream", bevel_w=0.02, rot_euler=(0.0, 0.0, sgn * 0.36))
    b.add_box((0.36, 0.10, 1.02), (sgn * 0.68, 0.27, 1.80), "window_day", step_col=1, rot_euler=(0.0, 0.0, sgn * 0.36))
# 台面自带精致水晶香水瓶与粉盒
b.add_tapered_limb(0.10, 0.06, (0.72, -0.14, 1.20), (0.72, -0.14, 1.44), "roof_lavender", sides=8)
b.add_foliage_puff((0.05, 0.05, 0.05), (0.72, -0.14, 1.48), "brass_gold", mat_idx=0, subdiv=1, wobble=0.0)
b.add_tapered_limb(0.11, 0.11, (0.50, -0.20, 1.20), (0.50, -0.20, 1.31), "fabric_coral", sides=8)
b.finish_and_export(kit_col)

# 90. 三折织锦花鸟木屏风 (mount: ground — Z 字微折三扇高 2.94m，适合划分茶室/浴缸/卧室分区)
b = BlockBuilder("in_folding_screen_3panel")
panel_specs = [(-0.88, -0.10, 0.26), (0.0, 0.04, -0.22), (0.88, -0.08, 0.24)]
for px, py, rot_z in panel_specs:
    b.add_chamfer_box((0.94, 0.10, 2.92), (px, py, 1.46), "wood_dark", bevel_w=0.02, rot_euler=(0.0, 0.0, rot_z))
    b.add_box((0.78, 0.115, 2.18), (px, py, 1.42), "fabric_cream", rot_euler=(0.0, 0.0, rot_z))
    # 丝绸屏芯远山与紫藤纹样
    b.add_box((0.76, 0.122, 0.56), (px, py, 0.62), "foliage_meadow", rot_euler=(0.0, 0.0, rot_z))
    b.add_box((0.46, 0.126, 0.42), (px, py, 2.16), "roof_lavender", rot_euler=(0.0, 0.0, rot_z))
    b.add_box((0.20, 0.130, 0.20), (px, py, 1.72), "brass_gold", rot_euler=(0.0, 0.0, rot_z))
b.finish_and_export(kit_col)

# 91. 黄铜猫脚古典泡澡浴缸 (mount: ground — 卷边白瓷缸体 + 四只黄铜狮爪脚 + 落地电话花洒龙头 + 泡沫木托盘)
b = BlockBuilder("in_clawfoot_bathtub")
for lx in (-0.98, 0.98):
    for ly in (-0.48, 0.48):
        b.add_chamfer_box((0.18, 0.18, 0.22), (lx, ly, 0.11), "brass_gold", bevel_w=0.035)
b.add_chamfer_box((2.48, 1.18, 0.78), (0.0, 0.0, 0.56), "wall_cream", bevel_w=0.08)
b.add_chamfer_box((2.68, 1.32, 0.16), (0.0, 0.0, 0.98), "wall_cream", bevel_w=0.05)
b.add_box((2.24, 0.96, 0.08), (0.0, 0.0, 0.88), "sky_water", step_col=1)
for bx, by, br in ((-0.62, -0.18, 0.22), (-0.28, 0.16, 0.26), (0.48, 0.14, 0.20), (0.76, -0.12, 0.24), (-0.82, 0.10, 0.18)):
    b.add_foliage_puff((br, br * 0.88, 0.12), (bx, by, 0.94), "fabric_cream", mat_idx=0, subdiv=1, wobble=0.06, step_col=0)
# 浴缸横跨橡木置物板与珊瑚粉浴巾
b.add_chamfer_box((0.46, 1.38, 0.07), (0.12, 0.0, 1.07), "wood_oak", bevel_w=0.015)
b.add_chamfer_box((0.30, 0.44, 0.10), (0.12, -0.32, 1.14), "fabric_coral", bevel_w=0.02)
# 右侧立式双管黄铜复古花洒龙头
for py in (-0.18, 0.18):
    b.add_tapered_limb(0.035, 0.03, (1.26, py, 0.0), (1.26, py, 1.28), "brass_gold", sides=6)
b.add_chamfer_box((0.12, 0.46, 0.10), (1.22, 0.0, 1.28), "brass_gold", bevel_w=0.02)
b.add_tapered_limb(0.04, 0.03, (1.22, 0.0, 1.32), (1.02, 0.0, 1.46), "brass_gold", sides=6)
b.add_tapered_limb(0.05, 0.08, (1.02, 0.0, 1.46), (0.98, 0.0, 1.36), "brass_gold", sides=8)
b.finish_and_export(kit_col)

# 92. 发光玻璃烘焙甜品展台 (mount: ground, is_surface_host: True — 双层玻璃橱窗内置草莓塔/可颂/马卡龙 + 黄铜收银机)
b = BlockBuilder("in_bakery_display_case")
b.add_chamfer_box((3.12, 1.22, 0.62), (0.0, 0.0, 0.41), "wall_lavender", bevel_w=0.03)
b.add_chamfer_box((3.18, 1.28, 0.12), (0.0, 0.0, 0.06), "wood_dark", bevel_w=0.02)
for px in (-1.02, 0.0, 1.02):
    b.add_chamfer_box((0.84, 0.08, 0.44), (px, -0.60, 0.40), "wall_cream", bevel_w=0.02)
b.add_chamfer_box((3.16, 1.26, 0.10), (0.0, 0.0, 0.75), "wood_oak", bevel_w=0.02)
# 内部双层甜品木托盘与精致西点阵列 (在通透玻璃内清晰可见!)
b.add_box((2.16, 0.78, 0.05), (-0.36, 0.0, 1.06), "wood_oak")
for tx, rmp_base, rmp_top in ((-1.12, "roof_honey_thatch", "roof_berry_red"), (-0.64, "fabric_cream", "fabric_coral"), (-0.16, "roof_honey_thatch", "fabric_ochre"), (0.32, "wall_blush", "roof_lavender")):
    b.add_tapered_limb(0.16, 0.17, (tx, -0.06, 0.80), (tx, -0.06, 0.94), rmp_base, sides=8)
    b.add_foliage_puff((0.10, 0.10, 0.08), (tx, -0.06, 0.98), rmp_top, mat_idx=0, subdiv=1, wobble=0.02)
    b.add_chamfer_box((0.24, 0.18, 0.12), (tx, -0.04, 1.14), rmp_top, bevel_w=0.03)
    b.add_foliage_puff((0.06, 0.06, 0.05), (tx, -0.04, 1.22), "fabric_cream", mat_idx=0, subdiv=1, wobble=0.0)
# 开放式挑檐玻璃黄铜展罩框架 (不遮挡内部双层草莓塔/可颂/马卡龙!) + 暖光灯带 + 右侧复古收银台
for gx in (-1.46, -0.38, 0.65):
    b.add_box((0.055, 0.055, 0.64), (gx, -0.54, 1.10), "brass_gold")
    b.add_box((0.055, 0.055, 0.64), (gx,  0.50, 1.10), "brass_gold")
b.add_box((2.24, 0.068, 0.06), (-0.38, -0.54, 1.44), "brass_gold")
b.add_box((2.14, 0.10, 0.05), (-0.38, -0.38, 1.41), "window_night", mat_idx=1, step_col=0)
b.add_box((2.20, 0.34, 0.045), (-0.38, -0.38, 1.46), "window_day", mat_idx=1, step_col=0, rot_euler=(0.18, 0.0, 0.0))
b.add_chamfer_box((3.16, 0.72, 0.08), (0.0, 0.20, 1.45), "wood_oak", bevel_w=0.02)
b.add_chamfer_box((0.86, 1.22, 0.68), (1.12, 0.0, 1.10), "wall_cream", bevel_w=0.025)
b.add_chamfer_box((0.48, 0.44, 0.34), (1.12, -0.06, 1.60), "brass_gold", bevel_w=0.03)
b.add_box((0.34, 0.08, 0.16), (1.12, -0.25, 1.80), "fabric_cream")
b.finish_and_export(kit_col)

# 93. 大理石面厨房中岛吧台 (mount: ground, is_surface_host: True — 台面高 1.32m + 前挑吧台檐 + 侧面铜锅开放格)
b = BlockBuilder("in_kitchen_island_bar")
b.add_chamfer_box((3.04, 1.12, 1.12), (0.0, 0.14, 0.66), "wall_sage", bevel_w=0.03)
b.add_chamfer_box((3.10, 1.18, 0.12), (0.0, 0.14, 0.06), "wood_dark", bevel_w=0.02)
b.add_chamfer_box((3.36, 1.48, 0.12), (0.0, 0.0, 1.27), "wall_cream", bevel_w=0.03)
for px in (-0.96, 0.0, 0.96):
    b.add_chamfer_box((0.82, 0.08, 0.84), (px, -0.42, 0.64), "roof_moss_green", bevel_w=0.02)
for cy in (-0.56, 0.56):
    b.add_box((0.12, 0.12, 1.18), (-1.48, cy, 0.62), "wood_oak")
b.add_box((0.14, 0.92, 0.06), (-1.56, 0.14, 0.98), "brass_gold")
b.add_chamfer_box((0.08, 0.36, 0.44), (-1.61, 0.14, 0.76), "fabric_coral", bevel_w=0.015)
b.finish_and_export(kit_col)

# 94. 黄铜踏圈旋木吧台高脚凳 (mount: ground, seat y=0.88m 适配中岛吧台，脚踏圈 y=0.44m 精准承托二头身悬垂双脚!)
b = BlockBuilder("in_barstool_high")
for lx in (-0.30, 0.30):
    for ly in (-0.28, 0.28):
        b.add_tapered_limb(0.048, 0.062, (lx * 1.18, ly * 1.18, 0.0), (lx * 0.86, ly * 0.86, 0.78), "wood_oak", sides=8)
b.add_tapered_limb(0.36, 0.36, (0.0, 0.0, 0.41), (0.0, 0.0, 0.46), "brass_gold", sides=12)
b.add_tapered_limb(0.42, 0.44, (0.0, 0.0, 0.76), (0.0, 0.0, 0.88), "fabric_coral", sides=12, smooth=True)
b.add_chamfer_box((0.68, 0.14, 0.32), (0.0, 0.34, 1.06), "wood_dark", bevel_w=0.03)
b.finish_and_export(kit_col)

# 95. 玻璃格门餐边瓷器高柜 (mount: ground — 高 4.22m 开放式茶具中腰龛 + 上层彩瓷碗碟陈列柜)
b = BlockBuilder("in_hutch_china_cabinet")
b.add_chamfer_box((2.46, 1.00, 1.32), (0.0, 0.0, 0.66), "wall_cream", bevel_w=0.03)
b.add_chamfer_box((2.56, 1.08, 0.10), (0.0, -0.02, 1.36), "wood_oak", bevel_w=0.025)
for dx in (-0.76, 0.0, 0.76):
    b.add_chamfer_box((0.68, 0.08, 0.26), (dx, -0.50, 1.12), "wood_cedar", bevel_w=0.02)
    b.add_chamfer_box((0.68, 0.08, 0.72), (dx, -0.50, 0.52), "wall_sage", bevel_w=0.02)
# 中腰背板与茶壶罐摆件
b.add_box((2.24, 0.12, 0.65), (0.0, 0.38, 1.725), "wood_oak")
for sx in (-1.14, 1.14):
    b.add_chamfer_box((0.14, 0.82, 0.68), (sx, 0.04, 1.72), "wall_cream", bevel_w=0.02)
b.add_tapered_limb(0.16, 0.12, (-0.54, 0.02, 1.41), (-0.54, 0.02, 1.72), "fabric_teal", sides=8)
b.add_tapered_limb(0.14, 0.14, ( 0.48, 0.04, 1.41), ( 0.48, 0.04, 1.74), "brass_gold", sides=8)
b.add_chamfer_box((2.24, 0.16, 1.96), (0.0, 0.39, 3.06), "wood_cedar", bevel_w=0.025)
for sx in (-1.14, 1.14):
    b.add_chamfer_box((0.14, 0.76, 2.02), (sx, 0.10, 3.06), "wall_cream", bevel_w=0.025)
b.add_box((2.14, 0.66, 0.08), (0.0, 0.09, 2.98), "wood_oak")
b.add_chamfer_box((2.58, 0.88, 0.18), (0.0, 0.08, 4.14), "wood_oak", bevel_w=0.03)
for px, pz, prmp in ((-0.76, 2.48, "fabric_coral"), (-0.25, 2.48, "wall_sky"), (0.25, 2.48, "fabric_cream"), (0.76, 2.48, "roof_lavender"), (-0.68, 3.44, "fabric_cream"), (0.0, 3.44, "fabric_teal"), (0.68, 3.44, "fabric_ochre")):
    b.add_tapered_limb(0.24, 0.24, (px, 0.02, pz), (px, -0.10, pz), prmp, sides=10)
    b.add_tapered_limb(0.13, 0.13, (px, -0.08, pz), (px, -0.13, pz), "fabric_cream" if prmp != "fabric_cream" else "brass_gold", sides=8)
for fx in (-1.12, 0.0, 1.12):
    b.add_box((0.10, 0.082, 1.96), (fx, -0.26, 3.06), "wall_cream")
for fz in (2.12, 2.98, 4.00):
    b.add_box((2.32, 0.068, 0.09), (0.0, -0.262, fz), "wall_cream")
b.finish_and_export(kit_col)

# 96. 木制三脚画架与麦谷风景油画 (mount: ground — 斜倚榉木画架 + 调色盘画笔筒 + 立体画布)
b = BlockBuilder("in_artist_easel_canvas")
for sx in (-0.56, 0.56):
    b.add_box((0.09, 0.09, 2.48), (sx * 0.65, -0.18, 1.22), "wood_oak", rot_euler=(-0.16, sx * 0.18, 0.0))
b.add_box((0.09, 0.09, 2.52), (0.0, 0.36, 1.20), "wood_oak", rot_euler=(0.30, 0.0, 0.0))
b.add_chamfer_box((1.38, 0.24, 0.10), (0.0, -0.28, 1.04), "wood_dark", bevel_w=0.02)
# 立体油画框与麦谷瀑布小屋风景画 (严格沿 -0.16 rad 画布法线分层推前，色彩层次分明!)
e_ang = -0.16
def _canvas_pt(lx, lz_off, depth_push):
    # Base plane centered at (0.0, -0.18, 1.62) tilted by e_ang around X:
    # tangent_up = (0, sin(-0.16), cos(-0.16)) = (0, -0.1593, 0.9872)
    # normal_front = (0, -cos(-0.16), -sin(-0.16)) = (0, -0.9872, 0.1593) ... wait:
    # For rot_euler=(e_ang, 0, 0) with e_ang=-0.16: local +Z -> (0, -sin(e_ang), cos(e_ang)) = (0, +0.1593, 0.9872)
    # local -Y (front) -> (0, -cos(e_ang), -sin(e_ang)) = (0, -0.9872, +0.1593)
    sa, ca = math.sin(e_ang), math.cos(e_ang)
    py = -0.18 + lz_off * (-sa) + depth_push * (-ca)
    pz =  1.62 + lz_off * ( ca) + depth_push * (-sa)
    return (lx, py, pz)
b.add_chamfer_box((1.28, 0.09, 1.06), _canvas_pt(0.0, 0.0, 0.0), "wood_cedar", bevel_w=0.02, rot_euler=(e_ang, 0.0, 0.0))
b.add_box((1.14, 0.04, 0.92), _canvas_pt(0.0, 0.0, 0.045), "sky_water", step_col=0, rot_euler=(e_ang, 0.0, 0.0))
b.add_box((1.12, 0.04, 0.40), _canvas_pt(0.0, -0.25, 0.065), "foliage_meadow", rot_euler=(e_ang, 0.0, 0.0))
b.add_box((0.46, 0.04, 0.28), _canvas_pt(-0.32, -0.10, 0.075), "foliage_pine", rot_euler=(e_ang, 0.0, 0.0))
b.add_box((0.22, 0.04, 0.44), _canvas_pt(-0.18, -0.22, 0.088), "window_day", step_col=0, rot_euler=(e_ang, 0.0, 0.0))
b.add_box((0.30, 0.04, 0.22), _canvas_pt( 0.26, -0.14, 0.088), "wall_cream", rot_euler=(e_ang, 0.0, 0.0))
b.add_box((0.36, 0.04, 0.16), _canvas_pt( 0.26,  0.02, 0.096), "roof_terracotta", rot_euler=(e_ang, 0.0, 0.0))
b.add_box((0.16, 0.04, 0.16), _canvas_pt(-0.34,  0.26, 0.075), "wall_butter", step_col=0, rot_euler=(e_ang, 0.0, 0.0))
# 画托上的木调色盘与颜料点
b.add_tapered_limb(0.18, 0.18, (-0.36, -0.30, 1.09), (-0.36, -0.30, 1.13), "wood_oak", sides=8)
for dx, rmp in ((-0.42, "fabric_coral"), (-0.32, "fabric_teal"), (-0.28, "fabric_ochre")):
    b.add_foliage_puff((0.04, 0.04, 0.025), (dx, -0.32, 1.14), rmp, mat_idx=0, subdiv=1, wobble=0.0)
b.add_tapered_limb(0.08, 0.09, (0.44, -0.28, 1.09), (0.44, -0.28, 1.28), "terracotta_pot", sides=8)
b.finish_and_export(kit_col)

# 97. 双臂黄铜壁烛台灯 (mount: wall — 自带夜间柔和暖光，适配琴房/藏书阁/餐厅走廊)
b = BlockBuilder("wall_sconce_double_candle")
b.add_chamfer_box((0.24, 0.08, 0.46), (0.0, -0.04, 0.0), "brass_gold", bevel_w=0.025)
for sx in (-0.26, 0.26):
    b.add_box((0.28, 0.06, 0.06), (sx * 0.5, -0.18, -0.08), "brass_gold", rot_euler=(0.0, 0.0, sx * 1.1))
    b.add_tapered_limb(0.10, 0.06, (sx, -0.28, -0.06), (sx, -0.28, 0.0), "brass_gold", sides=8)
    b.add_tapered_limb(0.042, 0.038, (sx, -0.28, 0.0), (sx, -0.28, 0.26), "fabric_cream", sides=8)
    b.add_foliage_puff((0.055, 0.055, 0.085), (sx, -0.28, 0.34), "window_night", mat_idx=1, subdiv=1, wobble=0.02, step_col=0)
b.finish_and_export(kit_col)

# 98. 双层下午茶蛋糕架与黄铜手冲壶组 (mount: surface — 可叠放于咖啡圆桌、中岛吧台、茶几或甜品柜顶)
b = BlockBuilder("prop_espresso_cake_stand")
b.add_tapered_limb(0.24, 0.24, (-0.16, 0.0, 0.02), (-0.16, 0.0, 0.06), "fabric_cream", sides=10)
b.add_tapered_limb(0.18, 0.18, (-0.16, 0.0, 0.26), (-0.16, 0.0, 0.30), "fabric_cream", sides=10)
b.add_tapered_limb(0.025, 0.02, (-0.16, 0.0, 0.0), (-0.16, 0.0, 0.44), "brass_gold", sides=6)
for ang_i in range(4):
    ang = ang_i * (math.pi * 0.5) + 0.4
    b.add_chamfer_box((0.10, 0.09, 0.08), (-0.16 + math.cos(ang)*0.12, math.sin(ang)*0.12, 0.10), "fabric_coral" if ang_i % 2 == 0 else "roof_honey_thatch", bevel_w=0.02)
for ang_i in range(3):
    ang = ang_i * (math.pi * 2.0 / 3.0)
    b.add_foliage_puff((0.055, 0.055, 0.045), (-0.16 + math.cos(ang)*0.08, math.sin(ang)*0.08, 0.34), "roof_lavender" if ang_i == 0 else "roof_berry_red", mat_idx=0, subdiv=1, wobble=0.0)
# 右侧胡桃木杯垫 + 黄铜细嘴手冲咖啡壶 + 白瓷咖啡杯
b.add_chamfer_box((0.36, 0.28, 0.04), (0.22, 0.0, 0.02), "wood_dark", bevel_w=0.01)
b.add_tapered_limb(0.11, 0.075, (0.16, 0.04, 0.04), (0.16, 0.04, 0.28), "brass_gold", sides=8)
b.add_tapered_limb(0.022, 0.015, (0.10, 0.04, 0.12), (0.02, 0.04, 0.26), "brass_gold", sides=6)
b.add_tapered_limb(0.065, 0.075, (0.30, -0.06, 0.04), (0.30, -0.06, 0.16), "fabric_cream", sides=8)
b.finish_and_export(kit_col)

# 母库阵列排布
for idx, obj in enumerate(o for o in kit_col.objects if o.parent is None):
    obj.location.x = (idx % 8) * 14.5
    obj.location.y = (idx // 8) * 10.5

if not ONLY_BLOCKS:
    bpy.context.preferences.filepaths.save_version = 0
    if os.path.exists(BLEND_OUT):
        os.remove(BLEND_OUT)
    pal_img.filepath = "//../godot/assets/palette/mai_valley_ramps_8x64.png"
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT, relative_remap=False)

# ==============================================================================
# PART 5: 自动生成零硬编码资产目录注册表 godot/assets/catalog/block_catalog.json
# ==============================================================================
CATALOG_DIR = os.path.join(GODOT_DIR, "assets/catalog")
os.makedirs(CATALOG_DIR, exist_ok=True)
CATALOG_JSON = os.path.join(CATALOG_DIR, "block_catalog.json")

# 声明式元数据覆盖表（未显式指定的字段全部由顶点 AABB 与默认规则自动推导，彻底消除引擎硬编码）
META_SPECS = {
    "stone_curb_4m":            {"label": "石砌地基4m", "cat": "outdoor_arch", "mount": "ground", "variants": {"default": {}, "slate": {"stone_field": "stone_slate", "stone_warm": "stone_field"}}},
    "wall_timber_solid_4m":     {"label": "半木筋主体墙", "cat": "outdoor_arch", "mount": "ground", "is_wall_host": True, "variants": {"default": {}, "sage": {"wall_cream": "wall_sage"}, "butter": {"wall_cream": "wall_butter"}, "blush": {"wall_cream": "wall_blush"}}},
    "roof_gable_terracotta_4m": {"label": "红陶双坡屋顶", "cat": "door_window_roof", "mount": "ground", "variants": {"default": {}, "slate_blue": {"roof_terracotta": "roof_slate_blue"}, "moss_green": {"roof_terracotta": "roof_moss_green"}, "honey_thatch": {"roof_terracotta": "roof_honey_thatch"}}},
    "roof_shed_slate_3m":       {"label": "石板单坡屋顶", "cat": "door_window_roof", "mount": "ground", "variants": {"default": {}, "terracotta": {"roof_slate_blue": "roof_terracotta", "roof_moss_green": "roof_berry_red"}}},
    "chimney_stone":            {"label": "屋顶野石烟囱", "cat": "door_window_roof", "mount": "surface", "variants": {"default": {}, "warm_brick": {"stone_field": "terracotta_pot"}}},
    "porch_awning_2m":          {"label": "木柱门廊雨棚", "cat": "door_window_roof", "mount": "ground", "variants": {"default": {}, "slate_blue": {"roof_terracotta": "roof_slate_blue"}, "moss_green": {"roof_terracotta": "roof_moss_green"}}},
    "window_shutters_flowerbox":{"label": "百叶花箱外窗", "cat": "door_window_roof", "mount": "wall", "lights": [{"mode": "night", "color": "#FFBE55", "energy": 1.05, "range": 5.2, "offset": [0.0, 0.45, 0.85]}], "variants": {"default": {}, "blue_shutter": {"roof_moss_green": "roof_slate_blue"}, "coral_shutter": {"roof_moss_green": "fabric_coral"}}},
    "door_oak_entry":           {"label": "橡木踏步正门", "cat": "door_window_roof", "mount": "ground", "sockets": [{"type": "portal", "offset": [0.0, 0.0, 0.85], "facing_deg": 0.0}], "variants": {"default": {}, "teal_door": {"wood_cedar": "fabric_teal"}, "berry_door": {"wood_cedar": "roof_berry_red"}}},
    "fence_wood_2m":            {"label": "庭院双杆木栏", "cat": "nature_yard", "mount": "ground", "variants": {"default": {}, "white_fence": {"wood_oak": "wall_cream"}}},
    "greenhouse_base_3m":       {"label": "玻璃花房矮墙", "cat": "outdoor_arch", "mount": "ground", "variants": {"default": {}, "cream": {"wall_sage": "wall_cream"}}},
    "greenhouse_roof_3m":       {"label": "玻璃花房顶棚", "cat": "outdoor_arch", "mount": "ground", "glass_mode": "greenhouse"},
    "lantern_wall_iron":        {"label": "铁艺挂墙壁灯", "cat": "door_window_roof", "mount": "wall", "lights": [{"mode": "night", "color": "#FFBE55", "energy": 1.85, "range": 5.8, "offset": [0.0, 0.15, 0.65]}]},
    "lantern_pole_wood":        {"label": "悬臂溪畔路灯", "cat": "nature_yard", "mount": "ground", "lights": [{"mode": "night", "color": "#FFBE55", "energy": 1.95, "range": 6.4, "offset": [0.82, 2.50, 0.0]}]},
    "wood_bridge_3m":           {"label": "浅溪护栏木桥", "cat": "nature_yard", "mount": "ground"},
    "prop_clothesline":         {"label": "微风晾衣木架", "cat": "nature_yard", "mount": "ground"},
    "prop_flowerpots":          {"label": "三联陶土花盆", "cat": "nature_yard", "mount": "ground"},
    "prop_tea_table":           {"label": "户外茶点木桌", "cat": "nature_yard", "mount": "ground", "is_surface_host": True},
    "prop_garden_bench":        {"label": "花园长木椅",   "cat": "nature_yard", "mount": "ground", "sockets": [{"type": "seat", "offset": [0.0, 0.58, 0.05], "facing_deg": 0.0}], "variants": {"default": {}, "sage_bench": {"wood_oak": "wall_sage"}}},
    "prop_mailbox":             {"label": "红旗木桩信箱", "cat": "nature_yard", "mount": "ground"},
    "foliage_ivy_cluster":      {"label": "爬墙常春藤簇", "cat": "door_window_roof", "mount": "wall"},
    "tree_oak_lowpoly":         {"label": "云簇大橡树", "cat": "terrain_flora", "mount": "ground", "variants": {"default": {}, "autumn_gold": {"foliage_meadow": "fabric_ochre", "foliage_pine": "roof_terracotta"}, "spring_blossom": {"foliage_meadow": "wall_blush", "foliage_pine": "fabric_coral"}}},
    "tree_pine_lowpoly":        {"label": "层叠云杉松树", "cat": "terrain_flora", "mount": "ground", "variants": {"default": {}, "mist_teal": {"foliage_pine": "fabric_teal"}}},
    "tree_apple_lowpoly":       {"label": "红果苹果树",   "cat": "terrain_flora", "mount": "ground", "variants": {"default": {}, "golden_pear": {"roof_berry_red": "fabric_ochre"}}},
    "terrace_ledge_4m":         {"label": "野石高台护坡", "cat": "outdoor_arch", "mount": "ground", "is_surface_host": True, "variants": {"default": {}, "autumn_ledge": {"foliage_meadow": "roof_honey_thatch"}}},
    "stone_steps_2m":           {"label": "高台青石台阶", "cat": "outdoor_arch", "mount": "ground"},
    "stone_path_slab_2m":       {"label": "青石汀步地砖", "cat": "nature_yard", "mount": "ground", "is_flat_floor": True, "variants": {"default": {}, "slate": {"stone_warm": "stone_slate", "stone_field": "stone_slate"}}},

    "room_shell_parlor_13x8m":  {"label": "预设壳·客厅13x8", "cat": "outdoor_arch", "mount": "ground", "hidden_in_drawer": True},
    "room_shell_study_11x7m":   {"label": "预设壳·书房11x7", "cat": "outdoor_arch", "mount": "ground", "hidden_in_drawer": True},
    "in_window_curtains_large": {"label": "垂帘采光大窗", "cat": "door_window_roof", "mount": "wall", "glass_mode": "sky", "variants": {"default": {}, "teal_curtain": {"fabric_cream": "wall_sky", "fabric_coral": "fabric_teal"}, "sage_curtain": {"fabric_cream": "wall_sage", "fabric_coral": "roof_moss_green"}}},
    "in_hearth_grand":          {"label": "高烟道大壁炉", "cat": "indoor_furniture", "mount": "ground", "lights": [
        {"mode": "always", "color": "#FFAE42", "energy": 1.25, "range": 6.5, "offset": [0.0, 1.15, 1.35]},
        {"mode": "always", "color": "#E85A3C", "energy": 0.68, "range": 2.25, "offset": [0.0, 0.492, 0.254]},
    ], "sockets": [{"type": "warmth", "offset": [0.0, 0.0, 1.65], "facing_deg": 180.0}], "variants": {"default": {}, "warm_sandstone": {"stone_field": "stone_warm", "stone_slate": "wood_dark"}}},
    "in_rug_parlor_large":      {"label": "暖粉镶边大地毯", "cat": "indoor_furniture", "mount": "ground", "is_flat_floor": True, "variants": {"default": {}, "ocean_navy": {"fabric_coral": "fabric_navy", "wall_butter": "wall_sky"}, "ochre_gold": {"fabric_coral": "fabric_ochre", "fabric_teal": "roof_moss_green"}}},
    "in_rug_sage_large":        {"label": "鼠尾草绿大地毯", "cat": "indoor_furniture", "mount": "ground", "is_flat_floor": True, "variants": {"default": {}, "lavender": {"roof_moss_green": "roof_lavender", "fabric_teal": "wall_lavender"}, "coral_warm": {"roof_moss_green": "fabric_coral", "fabric_teal": "fabric_ochre"}}},
    "in_sofa_plush":            {"label": "三人软包大沙发", "cat": "indoor_furniture", "mount": "ground", "sockets": [{"type": "seat", "offset": [-0.65, 0.64, 0.10], "facing_deg": 0.0}, {"type": "seat", "offset": [0.65, 0.64, 0.10], "facing_deg": 0.0}], "variants": {"default": {}, "coral": {"fabric_teal": "fabric_coral"}, "cream": {"fabric_teal": "fabric_cream"}, "ochre": {"fabric_teal": "fabric_ochre"}, "navy": {"fabric_teal": "fabric_navy"}}},
    "in_armchair_coral":        {"label": "单人扶手沙发椅", "cat": "indoor_furniture", "mount": "ground", "sockets": [{"type": "seat", "offset": [0.0, 0.64, 0.08], "facing_deg": 0.0}], "variants": {"default": {}, "teal": {"fabric_coral": "fabric_teal"}, "sage": {"fabric_coral": "roof_moss_green"}, "ochre": {"fabric_coral": "fabric_ochre"}, "lavender": {"fabric_coral": "roof_lavender"}}},
    "in_coffee_table_set":      {"label": "矮木茶几套组", "cat": "indoor_furniture", "mount": "ground", "is_surface_host": True, "variants": {"default": {}, "walnut": {"wood_oak": "wood_dark"}}},
    "in_kitchen_counter":       {"label": "乡村橱柜料理台", "cat": "kitchen_study", "mount": "ground", "is_surface_host": True, "sockets": [{"type": "work", "offset": [0.0, 0.0, 0.85], "facing_deg": 180.0}], "variants": {"default": {}, "cream_oak": {"wall_sage": "wall_cream", "roof_moss_green": "wood_oak"}, "teal_navy": {"wall_sage": "wall_sky", "roof_moss_green": "fabric_teal"}}},
    "in_stove_castiron":        {"label": "铸铁柴火料理灶", "cat": "kitchen_study", "mount": "ground", "lights": [{"mode": "always", "color": "#FFAE42", "energy": 0.72, "range": 4.2, "offset": [0.0, 0.85, 1.15]}]},
    "in_wall_shelf_dishes":     {"label": "双层挂墙碗碟架", "cat": "wall_surface_prop", "mount": "wall", "variants": {"default": {}, "white_shelf": {"wood_oak": "wall_cream"}}},
    "in_dining_table_round":    {"label": "亚麻桌旗餐桌", "cat": "kitchen_study", "mount": "ground", "is_surface_host": True, "variants": {"default": {}, "walnut_coral": {"wood_oak": "wood_cedar", "fabric_cream": "wall_blush"}}},
    "in_chair_wood":            {"label": "高靠背实木椅", "cat": "kitchen_study", "mount": "ground", "sockets": [{"type": "seat", "offset": [0.0, 0.59, 0.05], "facing_deg": 0.0}], "variants": {"default": {}, "walnut": {"wood_oak": "wood_dark"}, "sage": {"wood_oak": "wall_sage"}, "cream": {"wood_oak": "wall_cream"}}},
    "in_bookcase_double":       {"label": "双联四层大书柜", "cat": "kitchen_study", "mount": "ground", "variants": {"default": {}, "light_oak": {"wood_dark": "wood_oak"}, "sage_paint": {"wood_dark": "roof_moss_green"}}},
    "in_writing_desk":          {"label": "银行家灯写字台", "cat": "kitchen_study", "mount": "ground", "is_surface_host": True, "lights": [{"mode": "always", "color": "#FFAE42", "energy": 0.65, "range": 4.0, "offset": [-0.66, 1.35, -0.14]}], "sockets": [{"type": "work", "offset": [-0.20, 0.0, 0.82], "facing_deg": 180.0}], "variants": {"default": {}, "walnut": {"wood_oak": "wood_cedar"}, "sage_desk": {"wood_dark": "roof_moss_green"}}},
    "in_bed_wide":              {"label": "双枕拼布宽木床", "cat": "indoor_furniture", "mount": "ground", "sockets": [{"type": "sleep", "offset": [0.0, 0.72, 0.0], "facing_deg": 0.0}], "variants": {"default": {}, "sky_navy": {"roof_moss_green": "wall_sky", "fabric_coral": "fabric_navy"}, "ochre_coral": {"roof_moss_green": "fabric_ochre", "fabric_coral": "roof_berry_red"}, "lavender": {"roof_moss_green": "wall_lavender", "fabric_coral": "roof_lavender"}}},
    "in_gramophone":            {"label": "黄铜喇叭留声机", "cat": "indoor_furniture", "mount": "ground"},
    "in_floor_lamp":            {"label": "暖罩高挑落地灯", "cat": "indoor_furniture", "mount": "ground", "lights": [{"mode": "night", "color": "#FFBE55", "energy": 1.35, "range": 5.4, "offset": [0.0, 1.65, 0.35]}]},
    "in_planter_tall":          {"label": "红陶大盆阔叶树", "cat": "indoor_furniture", "mount": "ground", "variants": {"default": {}, "cream_pot": {"terracotta_pot": "wall_cream"}, "teal_pot": {"terracotta_pot": "fabric_teal"}}},
    "in_wooden_trunk":          {"label": "黄铜扣储物木箱", "cat": "indoor_furniture", "mount": "ground", "is_surface_host": True, "variants": {"default": {}, "navy_trunk": {"wood_cedar": "fabric_navy"}, "teal_trunk": {"wood_cedar": "fabric_teal"}}},
    "in_potting_bench":         {"label": "花房多层育苗台", "cat": "nature_yard", "mount": "ground", "is_surface_host": True},
    "in_nightstand_wood":       {"label": "实木抽屉边几柜", "cat": "indoor_furniture", "mount": "ground", "is_surface_host": True, "variants": {"default": {}, "walnut": {"wood_oak": "wood_dark"}, "sage": {"wood_oak": "wall_sage"}, "cream": {"wood_oak": "wall_cream"}}},

    "wall_painting_landscape":  {"label": "田园风景挂画", "cat": "wall_surface_prop", "mount": "wall", "variants": {"default": {}, "sunset": {"sky_water": "fabric_coral", "foliage_meadow": "fabric_ochre"}, "lavender_hills": {"sky_water": "wall_lavender", "foliage_meadow": "roof_lavender"}}},
    "wall_clock_pendulum":      {"label": "古典挂墙摆钟", "cat": "wall_surface_prop", "mount": "wall", "variants": {"default": {}, "oak_light": {"wood_dark": "wood_oak"}, "sage_clock": {"wood_dark": "roof_moss_green"}}},
    "wall_coat_rack":           {"label": "衣帽围巾挂架", "cat": "wall_surface_prop", "mount": "wall", "variants": {"default": {}, "teal_scarf": {"fabric_coral": "fabric_teal"}, "ochre_scarf": {"fabric_coral": "fabric_ochre"}}},
    "wall_banner_tapestry":     {"label": "几何编织挂毯", "cat": "wall_surface_prop", "mount": "wall", "variants": {"default": {}, "coral_gold": {"fabric_teal": "fabric_coral"}, "lavender": {"fabric_teal": "roof_lavender"}}},
    "prop_teapot_cups":         {"label": "木盘茶壶双杯", "cat": "wall_surface_prop", "mount": "surface", "variants": {"default": {}, "coral_pot": {"fabric_teal": "fabric_coral"}, "cream_pot": {"fabric_teal": "fabric_cream"}, "ochre_pot": {"fabric_teal": "fabric_ochre"}}},
    "prop_book_stack":          {"label": "错落精装书叠", "cat": "wall_surface_prop", "mount": "surface", "variants": {"default": {}, "pastel": {"fabric_navy": "wall_lavender", "fabric_coral": "wall_blush", "fabric_ochre": "wall_sage"}}},
    "prop_table_lamp":          {"label": "黄铜桌面小台灯", "cat": "wall_surface_prop", "mount": "surface", "lights": [{"mode": "night", "color": "#FFBE55", "energy": 0.95, "range": 3.8, "offset": [0.0, 0.42, 0.15]}], "variants": {"default": {}, "iron_lamp": {"brass_gold": "iron_dark"}, "coral_lamp": {"brass_gold": "fabric_coral"}}},
    "prop_potted_herb":         {"label": "窗台红陶小盆栽", "cat": "wall_surface_prop", "mount": "surface", "variants": {"default": {}, "cream_pot": {"terracotta_pot": "fabric_cream"}, "teal_pot": {"terracotta_pot": "fabric_teal"}}},
    "prop_bread_basket":        {"label": "欧包果酱竹篮", "cat": "wall_surface_prop", "mount": "surface", "variants": {"default": {}, "blueberry": {"roof_berry_red": "fabric_navy"}}},
    "wall_shop_signboard":      {"label": "铁艺悬臂店招", "cat": "door_window_roof", "mount": "wall", "variants": {"default": {}, "tea_house": {"wall_butter": "wall_sage", "roof_terracotta": "fabric_teal"}, "apothecary": {"wall_butter": "fabric_cream", "roof_terracotta": "roof_moss_green"}, "berry_inn": {"wall_butter": "wall_blush", "roof_terracotta": "roof_berry_red"}}},
    "window_arched_2f":         {"label": "二层拱冠木窗", "cat": "door_window_roof", "mount": "wall", "lights": [{"mode": "night", "color": "#FFBE55", "energy": 0.82, "range": 4.6, "offset": [0.0, 0.25, 0.75]}], "variants": {"default": {}, "oak_light": {"wood_dark": "wood_oak"}, "sage_trim": {"wood_dark": "roof_moss_green"}}},
    "wall_balcony_wood_2m":     {"label": "二层花箱木阳台", "cat": "door_window_roof", "mount": "wall", "variants": {"default": {}, "dark_walnut": {"wood_oak": "wood_dark"}, "sage_rail": {"wood_oak": "wall_sage"}}},
    "street_cobble_plaza_3m":   {"label": "街区石板路3m", "cat": "outdoor_arch", "mount": "ground", "is_flat_floor": True, "variants": {"default": {}, "slate_street": {"stone_warm": "stone_slate"}, "terracotta_brick": {"stone_warm": "terracotta_pot", "stone_field": "stone_warm"}}},
    "terrain_mound_grass_4m":   {"label": "高差缓坡草丘4m", "cat": "terrain_flora", "mount": "ground", "is_surface_host": True, "variants": {"default": {}, "autumn_mound": {"foliage_meadow": "fabric_ochre"}, "moss_mound": {"foliage_meadow": "foliage_pine"}}},
    "terrain_cliff_rock_3m":    {"label": "青苔岩崖地块3m", "cat": "terrain_flora", "mount": "ground", "is_surface_host": True, "variants": {"default": {}, "warm_sandstone": {"stone_field": "stone_warm", "stone_slate": "wood_cedar"}}},
    "terrain_pond_water_4m":    {"label": "睡莲鹅卵石水塘", "cat": "terrain_flora", "mount": "ground", "is_flat_floor": True},
    "terrain_dirt_path_2m":     {"label": "暖土乡间花径", "cat": "terrain_flora", "mount": "ground", "is_flat_floor": True, "brushable": True},
    "tree_birch_lowpoly":       {"label": "双干银白桦树", "cat": "terrain_flora", "mount": "ground", "variants": {"default": {}, "autumn_birch": {"foliage_meadow": "fabric_ochre", "foliage_pine": "roof_honey_thatch"}, "blush_birch": {"foliage_meadow": "wall_blush", "foliage_pine": "fabric_coral"}}},
    "env_bush_hydrangea":       {"label": "绣球繁花灌木", "cat": "terrain_flora", "mount": "ground", "brushable": True, "variants": {"default": {}, "pink_hydrangea": {"wall_sky": "fabric_coral"}, "lavender_hydrangea": {"wall_sky": "roof_lavender"}, "cream_hydrangea": {"wall_sky": "fabric_cream"}}},
    "env_hedge_trimmed_2m":     {"label": "圆润修剪绿篱2m", "cat": "terrain_flora", "mount": "ground", "variants": {"default": {}, "autumn_hedge": {"foliage_meadow": "roof_honey_thatch", "foliage_pine": "fabric_ochre"}}},
    "wall_wisteria_vine":       {"label": "爬墙紫藤花瀑", "cat": "terrain_flora", "mount": "wall", "variants": {"default": {}, "climbing_rose": {"roof_lavender": "fabric_coral"}, "white_jasmine": {"roof_lavender": "fabric_cream"}}},
    "env_wildflower_patch":     {"label": "可连刷野花草簇", "cat": "terrain_flora", "mount": "ground", "is_flat_floor": True, "brushable": True, "variants": {"default": {}, "lavender_field": {"foliage_flower": "roof_lavender"}, "coral_poppies": {"foliage_flower": "fabric_coral"}}},
    "env_tall_grass_tuft":      {"label": "可连刷高草蕨簇", "cat": "terrain_flora", "mount": "ground", "is_flat_floor": True, "brushable": True, "variants": {"default": {}, "golden_wheat": {"foliage_meadow": "roof_honey_thatch", "foliage_pine": "fabric_ochre"}}},
    "env_waterside_reeds":      {"label": "水岸香蒲芦苇丛", "cat": "terrain_flora", "mount": "ground", "is_flat_floor": True, "brushable": True},
    "env_mossy_boulders":       {"label": "青苔野石簇", "cat": "terrain_flora", "mount": "ground", "brushable": True, "variants": {"default": {}, "slate_rocks": {"stone_field": "stone_slate", "stone_warm": "stone_slate"}}},
    # --- r14 新增 24 件建筑外景与精雕室内资产元数据 ---
    "window_bay_oriel":         {"label": "三面凸肚飘窗", "cat": "door_window_roof", "mount": "wall", "lights": [{"mode": "night", "color": "#FFBE55", "energy": 1.08, "range": 5.2, "offset": [0.0, 0.15, 0.72]}], "variants": {"default": {}, "terracotta_roof": {"roof_slate_blue": "roof_terracotta"}, "lavender_roof": {"roof_slate_blue": "roof_lavender", "wall_cream": "wall_lavender"}, "moss_roof": {"roof_slate_blue": "roof_moss_green"}}},
    "window_round_rose":        {"label": "圆拱玫瑰花格窗", "cat": "door_window_roof", "mount": "wall", "lights": [{"mode": "night", "color": "#FFBE55", "energy": 0.88, "range": 4.6, "offset": [0.0, 0.05, 0.55]}], "variants": {"default": {}, "terracotta_ring": {"stone_warm": "terracotta_pot"}, "slate_ring": {"stone_warm": "stone_slate", "stone_field": "stone_slate"}}},
    "roof_dormer_gable":        {"label": "屋顶阁楼老虎窗", "cat": "door_window_roof", "mount": "surface", "lights": [{"mode": "night", "color": "#FFBE55", "energy": 0.92, "range": 4.8, "offset": [0.0, 0.65, 0.86]}], "variants": {"default": {}, "slate_blue": {"roof_terracotta": "roof_slate_blue", "roof_berry_red": "stone_slate"}, "lavender": {"roof_terracotta": "roof_lavender", "roof_berry_red": "wall_lavender"}, "moss_green": {"roof_terracotta": "roof_moss_green", "roof_berry_red": "foliage_pine"}}},
    "roof_weathervane_spire":   {"label": "黄铜风向标尖塔", "cat": "door_window_roof", "mount": "surface", "variants": {"default": {}, "verdigris_teal": {"roof_slate_blue": "fabric_teal"}, "terracotta_cupola": {"roof_slate_blue": "roof_terracotta"}}},
    "awning_striped_cafe_3m":   {"label": "法式条纹遮阳篷", "cat": "door_window_roof", "mount": "wall", "variants": {"default": {}, "lavender_stripe": {"fabric_coral": "roof_lavender"}, "navy_stripe": {"fabric_coral": "fabric_navy"}, "teal_stripe": {"fabric_coral": "fabric_teal"}, "ochre_stripe": {"fabric_coral": "fabric_ochre"}}},
    "door_double_glass_french": {"label": "双开玻璃法式门", "cat": "door_window_roof", "mount": "ground", "glass_mode": "greenhouse", "sockets": [{"type": "portal", "offset": [0.0, 0.0, 1.02], "facing_deg": 0.0}], "variants": {"default": {}, "oak_classic": {"wall_cream": "wood_oak", "wall_lavender": "wood_cedar"}, "navy_guild": {"wall_cream": "fabric_navy", "wall_lavender": "wall_sky"}, "sage_conservatory": {"wall_cream": "wall_sage", "wall_lavender": "roof_moss_green"}}},
    "arch_pergola_trellis_3m":  {"label": "紫藤木构廊架门", "cat": "outdoor_arch", "mount": "ground", "variants": {"default": {}, "climbing_rose": {"roof_lavender": "fabric_coral"}, "golden_autumn": {"foliage_meadow": "fabric_ochre", "roof_lavender": "roof_honey_thatch"}, "white_jasmine": {"roof_lavender": "fabric_cream"}}},
    "bldg_stone_well_canopy":   {"label": "小屋根石砌古井", "cat": "outdoor_arch", "mount": "ground", "variants": {"default": {}, "slate_well": {"roof_terracotta": "roof_slate_blue", "roof_berry_red": "stone_slate"}, "moss_well": {"roof_terracotta": "roof_moss_green", "stone_warm": "roof_moss_green"}}},
    "outdoor_cafe_bistro_set":  {"label": "露天阳伞圆桌组", "cat": "nature_yard", "mount": "ground", "is_surface_host": True, "variants": {"default": {}, "lavender_parasol": {"fabric_coral": "roof_lavender"}, "teal_parasol": {"fabric_coral": "fabric_teal"}, "navy_parasol": {"fabric_coral": "fabric_navy"}}},
    "wall_flower_trellis_tall": {"label": "贴墙菱格攀花架", "cat": "door_window_roof", "mount": "wall", "variants": {"default": {}, "lavender_clematis": {"fabric_coral": "roof_lavender"}, "golden_bloom": {"fabric_coral": "fabric_ochre"}}},

    "in_piano_upright":         {"label": "古典立式木钢琴", "cat": "indoor_furniture", "mount": "ground", "is_surface_host": True, "sockets": [{"type": "work", "offset": [0.0, 0.0, 0.92], "facing_deg": 180.0}], "variants": {"default": {}, "ebony_concert": {"wood_dark": "iron_dark", "wood_cedar": "wood_dark"}, "cream_conservatory": {"wood_dark": "wall_cream", "wood_cedar": "wall_lavender"}, "sage_vintage": {"wood_dark": "roof_moss_green", "wood_cedar": "wall_sage"}}},
    "in_piano_bench_velvet":    {"label": "天鹅绒雕花琴凳", "cat": "indoor_furniture", "mount": "ground", "sockets": [{"type": "seat", "offset": [0.0, 0.72, 0.06], "facing_deg": 0.0}], "variants": {"default": {}, "lavender_velvet": {"fabric_coral": "roof_lavender"}, "teal_velvet": {"fabric_coral": "fabric_teal"}, "navy_velvet": {"fabric_coral": "fabric_navy"}}},
    "in_window_daybed_bench":   {"label": "窗边美人靠长榻", "cat": "indoor_furniture", "mount": "ground", "sockets": [{"type": "seat", "offset": [-0.82, 0.71, 0.10], "facing_deg": 0.0}, {"type": "seat", "offset": [0.82, 0.71, 0.10], "facing_deg": 0.0}], "variants": {"default": {}, "sage_linen": {"wall_lavender": "wall_sage", "roof_lavender": "roof_moss_green"}, "coral_ochre": {"wall_lavender": "wall_blush", "roof_lavender": "fabric_coral"}, "navy_sky": {"wall_lavender": "wall_sky", "roof_lavender": "fabric_navy"}}},
    "in_wardrobe_armoire":      {"label": "雕花穿衣镜衣橱", "cat": "indoor_furniture", "mount": "ground", "variants": {"default": {}, "walnut_classic": {"wood_oak": "wood_dark"}, "cream_french": {"wood_oak": "wall_cream", "wood_cedar": "wall_lavender"}, "sage_cottage": {"wood_oak": "wall_sage", "wood_cedar": "roof_moss_green"}}},
    "in_vanity_mirror_desk":    {"label": "三折镜面梳妆台", "cat": "indoor_furniture", "mount": "ground", "is_surface_host": True, "sockets": [{"type": "work", "offset": [0.0, 0.0, 0.95], "facing_deg": 180.0}], "variants": {"default": {}, "walnut_gold": {"wall_cream": "wood_dark", "wood_oak": "wood_cedar"}, "lavender_blush": {"wall_cream": "wall_lavender", "wood_oak": "wall_blush"}}},
    "in_folding_screen_3panel": {"label": "三折织锦木屏风", "cat": "indoor_furniture", "mount": "ground", "variants": {"default": {}, "teal_crane": {"roof_lavender": "fabric_teal", "foliage_meadow": "foliage_pine"}, "coral_blossom": {"roof_lavender": "fabric_coral", "foliage_meadow": "fabric_ochre"}, "navy_gold": {"fabric_cream": "fabric_navy", "roof_lavender": "brass_gold"}}},
    "in_clawfoot_bathtub":      {"label": "黄铜猫脚泡澡缸", "cat": "indoor_furniture", "mount": "ground", "variants": {"default": {}, "blush_tub": {"wall_cream": "wall_blush"}, "sage_tub": {"wall_cream": "wall_sage"}, "lavender_tub": {"wall_cream": "wall_lavender"}}},
    "in_bakery_display_case":   {"label": "发光烘焙甜品柜", "cat": "kitchen_study", "mount": "ground", "is_surface_host": True, "glass_mode": "greenhouse", "lights": [{"mode": "always", "color": "#FFD48A", "energy": 0.72, "range": 4.4, "offset": [-0.35, 1.25, 0.35]}], "sockets": [{"type": "work", "offset": [0.0, 0.0, 1.05], "facing_deg": 180.0}], "variants": {"default": {}, "cream_oak": {"wall_lavender": "wall_cream"}, "terracotta_bakery": {"wall_lavender": "terracotta_pot", "wood_oak": "wood_cedar"}, "sage_patisserie": {"wall_lavender": "wall_sage"}}},
    "in_kitchen_island_bar":    {"label": "大理石中岛吧台", "cat": "kitchen_study", "mount": "ground", "is_surface_host": True, "variants": {"default": {}, "navy_walnut": {"wall_sage": "fabric_navy", "roof_moss_green": "wood_dark"}, "lavender_cream": {"wall_sage": "wall_lavender", "roof_moss_green": "roof_lavender"}, "terracotta_oak": {"wall_sage": "wood_oak", "roof_moss_green": "terracotta_pot"}}},
    "in_barstool_high":         {"label": "黄铜踏圈高脚凳", "cat": "kitchen_study", "mount": "ground", "sockets": [{"type": "seat", "offset": [0.0, 0.88, 0.05], "facing_deg": 0.0}], "variants": {"default": {}, "lavender": {"fabric_coral": "roof_lavender"}, "teal": {"fabric_coral": "fabric_teal"}, "cream": {"fabric_coral": "fabric_cream"}, "navy": {"fabric_coral": "fabric_navy"}}},
    "in_hutch_china_cabinet":   {"label": "玻璃格门瓷器柜", "cat": "kitchen_study", "mount": "ground", "glass_mode": "greenhouse", "variants": {"default": {}, "walnut_classic": {"wall_cream": "wood_dark", "wall_sage": "wood_cedar"}, "lavender_tea": {"wall_sage": "wall_lavender"}, "teal_hutch": {"wall_sage": "fabric_teal"}}},
    "in_artist_easel_canvas":   {"label": "三脚画架与油画", "cat": "indoor_furniture", "mount": "ground", "variants": {"default": {}, "sunset_canvas": {"sky_water": "wall_blush", "foliage_meadow": "fabric_ochre"}, "lavender_canvas": {"sky_water": "wall_lavender", "roof_terracotta": "roof_lavender"}}},
    "wall_sconce_double_candle":{"label": "双臂黄铜壁烛台", "cat": "wall_surface_prop", "mount": "wall", "lights": [{"mode": "night", "color": "#FFBE55", "energy": 1.15, "range": 4.8, "offset": [0.0, 0.22, 0.45]}], "variants": {"default": {}, "wrought_iron": {"brass_gold": "iron_dark"}, "rose_copper": {"brass_gold": "terracotta_pot"}}},
    "prop_espresso_cake_stand": {"label": "双层蛋糕手冲组", "cat": "wall_surface_prop", "mount": "surface", "variants": {"default": {}, "matcha_tea": {"fabric_coral": "roof_moss_green", "roof_lavender": "wall_sage"}, "navy_gold": {"fabric_cream": "wall_sky", "fabric_coral": "fabric_navy"}}},
}

catalog_blocks = {}
def _scale_godot_offsets(items, b_name):
    if b_name not in CHIBI_SCALE_XYZ or not items:
        return items
    sx_c, sy_c, sz_c = CHIBI_SCALE_XYZ[b_name]
    out_items = []
    for it in items:
        d = dict(it)
        if "offset" in d and len(d["offset"]) == 3:
            ox, oy, oz = d["offset"]
            d["offset"] = [round(ox * sx_c, 3), round(oy * sz_c, 3), round(oz * sy_c, 3)]
        out_items.append(d)
    return out_items

KIT_SURFACE_PLANES = {
    "in_bakery_display_case": [
        {"id": "shelf", "y": 1.085, "min_x": -1.40, "max_x": 0.68, "min_z": -0.36, "max_z": 0.36},
        {"id": "tier_0", "y": 1.49, "min_x": -1.52, "max_x": 1.52, "min_z": -0.58, "max_z": 0.58},
    ],
    "in_coffee_table_set": [
        {"id": "shelf", "y": 0.335, "min_x": -0.92, "max_x": 0.92, "min_z": -0.40, "max_z": 0.40},
        {"id": "tier_0", "y": 0.911, "min_x": -1.12, "max_x": 1.12, "min_z": -0.60, "max_z": 0.60},
    ],
    "in_dining_table_round": [
        {"id": "tier_0", "y": 1.333, "min_x": -1.24, "max_x": 1.24, "min_z": -0.94, "max_z": 0.94},
    ],
    "in_hearth_grand": [
        {"id": "hearth_ledge", "y": 0.202, "min_x": -1.66, "max_x": 1.66, "min_z": 0.62, "max_z": 0.88},
        {"id": "mantel", "y": 2.495, "min_x": -1.66, "max_x": 1.66, "min_z": 0.44, "max_z": 0.75},
    ],
    "in_kitchen_counter": [
        {"id": "tier_0", "y": 1.561, "min_x": -2.06, "max_x": 2.06, "min_z": -0.46, "max_z": 0.64},
    ],
    "in_kitchen_island_bar": [
        {"id": "tier_0", "y": 1.33, "min_x": -1.58, "max_x": 1.58, "min_z": -0.68, "max_z": 0.68},
    ],
    "in_nightstand_wood": [
        {"id": "tier_0", "y": 1.022, "min_x": -0.55, "max_x": 0.55, "min_z": -0.49, "max_z": 0.50},
    ],
    "in_piano_upright": [
        {"id": "keybed", "y": 1.245, "min_x": -1.00, "max_x": 1.00, "min_z": 0.24, "max_z": 0.50},
        {"id": "tier_0", "y": 2.28, "min_x": -1.20, "max_x": 1.20, "min_z": -0.52, "max_z": 0.52},
    ],
    "in_potting_bench": [
        {"id": "tier_0", "y": 1.228, "min_x": -1.10, "max_x": 1.10, "min_z": -0.40, "max_z": 0.40},
    ],
    "in_vanity_mirror_desk": [
        {"id": "tier_0", "y": 1.20, "min_x": -1.00, "max_x": 1.00, "min_z": -0.22, "max_z": 0.44},
    ],
    "in_wooden_trunk": [
        {"id": "tier_0", "y": 1.007, "min_x": -0.96, "max_x": 0.96, "min_z": -0.52, "max_z": 0.52},
    ],
    "in_writing_desk": [
        {"id": "tier_0", "y": 1.333, "min_x": -1.36, "max_x": 1.36, "min_z": -0.60, "max_z": 0.60},
    ],
    "outdoor_cafe_bistro_set": [
        {"id": "tier_0", "y": 1.17, "min_x": -0.62, "max_x": 0.62, "min_z": -0.62, "max_z": 0.62},
    ],
    "prop_tea_table": [
        {"id": "tier_0", "y": 1.159, "min_x": -0.88, "max_x": 0.88, "min_z": -0.62, "max_z": 0.62},
    ],
    "terrace_ledge_4m": [
        {"id": "tier_0", "y": 1.41, "min_x": -1.94, "max_x": 1.94, "min_z": -1.90, "max_z": 0.48},
    ],
    "terrain_cliff_rock_3m": [
        {"id": "tier_0", "y": 1.464, "min_x": -0.85, "max_x": 0.85, "min_z": -0.55, "max_z": 0.55},
    ],
    "terrain_mound_grass_4m": [
        {"id": "tier_0", "y": 0.80, "min_x": -1.28, "max_x": 1.28, "min_z": -1.28, "max_z": 1.28},
    ],
}

for b_name, metrics in sorted(EXPORTED_METRICS.items()):
    spec = META_SPECS.get(b_name, {})
    mount_m = spec.get("mount", "ground")
    entry_d = {
        "id": b_name,
        "label": spec.get("label", b_name),
        "category": spec.get("cat", "indoor_furniture"),
        "source": "builtin_kit",
        "mount": mount_m,
        "rotatable": bool(spec.get("rotatable", mount_m != "wall")),
        "glass_mode": spec.get("glass_mode", "warm"),
        "is_wall_host": bool(spec.get("is_wall_host", False)),
        "is_surface_host": bool(spec.get("is_surface_host", False)),
        "is_flat_floor": bool(spec.get("is_flat_floor", False)),
        "brushable": bool(spec.get("brushable", False)),
        "hidden_in_drawer": bool(spec.get("hidden_in_drawer", False)),
        "aabb": metrics["aabb"],
        "used_ramps": metrics["used_ramps"],
        "lights": _scale_godot_offsets(spec.get("lights", []), b_name),
        "sockets": _scale_godot_offsets(spec.get("sockets", []), b_name),
        "variants": spec.get("variants", {"default": {}}),
    }
    planes = spec.get("surface_planes", KIT_SURFACE_PLANES.get(b_name))
    if planes:
        entry_d["surface_planes"] = planes
    catalog_blocks[b_name] = entry_d

catalog_payload = {
    "schema_version": "mai_valley_v3_r4_catalog",
    "pixels_per_meter": 16.0,
    "default_grid_snap_m": 0.25,
    "fine_grid_snap_m": 0.0625,
    "categories": [
        {"id": "outdoor_arch",      "label": "外景"},
        {"id": "door_window_roof",  "label": "门顶"},
        {"id": "wall_mount",        "label": "墙挂窗饰"},
        {"id": "indoor_furniture",  "label": "起居"},
        {"id": "kitchen_study",     "label": "餐厨"},
        {"id": "wall_surface_prop", "label": "桌面"},
        {"id": "terrain_flora",     "label": "花草"},
        {"id": "nature_yard",       "label": "庭院"},
        {"id": "external_import",   "label": "导入"}
    ],
    "blocks": catalog_blocks,
}

if not ONLY_BLOCKS:
    if os.path.exists(CATALOG_JSON):
        with open(CATALOG_JSON, "r", encoding="utf-8") as prev_f:
            prev_cat = json.load(prev_f)
        for prev_k, prev_v in prev_cat.get("blocks", {}).items():
            if prev_k not in catalog_blocks and str(prev_v.get("source", "")) != "builtin_kit":
                catalog_blocks[prev_k] = prev_v
    with open(CATALOG_JSON, "w", encoding="utf-8") as f:
        json.dump(catalog_payload, f, ensure_ascii=False, indent=2)

print(f"[OK] Saved master Blender r4 kit -> {BLEND_OUT} ({len(catalog_blocks)} modular blocks) & catalog -> {CATALOG_JSON}")

