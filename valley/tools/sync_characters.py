#!/usr/bin/env python3
"""
Mai Valley · 声明式角色资产注册与编译同步流水线 (sync_characters.py)

以 valley/assets/characters/manifest.json 与 1:1 透明 PNG 为唯一事实源（Single Source of Truth），
自动完成：
  1. 新增角色（--add）：从 3 张 1024x1024 生图无损提取 PNG + 自动提炼主题配色写入 manifest.json
  2. 重命名/改配置（--rename）：自动重命名 PNG 文件并更新 manifest.json
  3. 移除角色（--remove）：从 manifest.json 移除条目
  4. 全量同步编译（默认）：读取 manifest.json -> 生成 10 部位 RLE -> 输出 src/sprites-characters.js、
     assets/sprites_rle_data.json、character_lineup_4x_sheet.png，并调用 bundle_single_html.py。
"""
import argparse
import colorsys
import json
import os
import subprocess
import sys
import numpy as np
from PIL import Image

TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(TOOLS_DIR)
CHAR_DIR = os.path.join(ROOT_DIR, "assets", "characters")
MANIFEST_PATH = os.path.join(CHAR_DIR, "manifest.json")
RLE_BACKUP_PATH = os.path.join(ROOT_DIR, "assets", "sprites_rle_data.json")
OUT_JS_PATH = os.path.join(ROOT_DIR, "src", "sprites-characters.js")

sys.path.insert(0, TOOLS_DIR)
from extract_chibi_sprite import (  # noqa: E402
    classify_part_id,
    crop_and_align_height,
    detect_or_sample_grid,
    parse_eye_cols,
    strip_exterior_background,
    synthesize_blink_grid,
)


def encode_png_pair_to_rle(base_png: str, blink_png: str, pose: str, has_tail: bool, eye_rows=(20, 21, 22, 23)):
    grid = np.asarray(Image.open(base_png).convert("RGBA"), dtype=np.uint8)
    h, w, _ = grid.shape
    if h != 46:
        raise ValueError(f"{base_png} 高度为 {h}px，不符合项目 46px 角色高度规范！")

    pal_map = {}
    pal_list = []

    def get_pal_idx(rgb):
        hx = "#{:02x}{:02x}{:02x}".format(int(rgb[0]), int(rgb[1]), int(rgb[2]))
        if hx not in pal_map:
            pal_map[hx] = len(pal_list)
            pal_list.append(hx)
        return pal_map[hx]

    def build_spans(arr):
        spans = []
        for r in range(h):
            c = 0
            while c < w:
                if arr[r, c, 3] <= 128:
                    c += 1
                    continue
                cidx = get_pal_idx(arr[r, c, :3])
                part = classify_part_id(r, c, w, h, pose, has_tail)
                length = 1
                while (
                    c + length < w
                    and arr[r, c + length, 3] > 128
                    and get_pal_idx(arr[r, c + length, :3]) == cidx
                    and classify_part_id(r, c + length, w, h, pose, has_tail) == part
                ):
                    length += 1
                spans.append([r, c, length, cidx, part])
                c += length
        return spans

    open_spans = build_spans(grid)
    body_cols = [c for _, c, length, _, part in open_spans if part != 9 for c in (c, c + length - 1)]
    anchor_x = int((min(body_cols) + max(body_cols) + 1) // 2) if body_cols else int(w // 2)
    res = {"w": int(w), "h": int(h), "anchorX": anchor_x, "pal": pal_list, "open": open_spans}
    if pose != "back":
        if blink_png and os.path.exists(blink_png):
            bgrid = np.asarray(Image.open(blink_png).convert("RGBA"), dtype=np.uint8)
        else:
            bgrid = synthesize_blink_grid(grid, eye_rows=eye_rows)
        res["blink"] = build_spans(bgrid)
    return res


def derive_vfx_from_palette(pal_hex_list, bubble_icon="star"):
    """从角色调色板自动提取高饱和度代表色，生成默认粒子与挥风配色（免手写配色）。"""
    scored = []
    for hx in pal_hex_list:
        r = int(hx[1:3], 16) / 255.0
        g = int(hx[3:5], 16) / 255.0
        b = int(hx[5:7], 16) / 255.0
        h, s, v = colorsys.rgb_to_hsv(r, g, b)
        if 0.28 < v < 0.96 and s > 0.22:
            scored.append((s * (0.6 + 0.4 * v), h, hx, int(r * 255), int(g * 255), int(b * 255)))
    scored.sort(reverse=True)
    picked = []
    for item in scored:
        if all(abs(item[1] - p[1]) > 0.08 and abs(item[1] - p[1]) < 0.92 for p in picked) or len(picked) == 0:
            picked.append(item)
        if len(picked) >= 3:
            break
    while len(picked) < 3:
        picked.append((0.5, 0.12, "#f0c454", 240, 196, 84))

    c1, c2, c3 = picked[0], picked[1], picked[2]
    return {
        "emoteBurst": [c1[2], c2[2], "#fff6e5"],
        "slashBurst": [c1[2], c2[2], c3[2], "#fff8ea", "#e8d8b8"],
        "greetBurst": [c1[2], c2[2], "#fff5cc"],
        "wandTip": f"rgba({c1[3]}, {c1[4]}, {c1[5]}, 1.0)",
        "ribbonCore": "rgba(255, 250, 232, 1.0)",
        "ribbonPrimary": f"rgba({c1[3]}, {c1[4]}, {c1[5]}, 1.0)",
        "ribbonSecondary": f"rgba({c2[3]}, {c2[4]}, {c2[5]}, 1.0)",
        "bubbleIcon": bubble_icon,
        "bubbleColors": [
            f"rgba({c1[3]}, {c1[4]}, {c1[5]}, 1.0)",
            f"rgba({c2[3]}, {c2[4]}, {c2[5]}, 1.0)",
        ],
    }


def extract_raw_pose(raw_path, out_prefix, pose, pitch, bg_tol, eye_rows, eye_cols):
    raw = Image.open(raw_path)
    sampled = detect_or_sample_grid(raw, pitch)
    stripped = strip_exterior_background(sampled, tol=bg_tol)
    aligned = crop_and_align_height(stripped, target_h=46)
    out_png = os.path.join(CHAR_DIR, f"{out_prefix}.png")
    Image.fromarray(aligned, mode="RGBA").save(out_png)
    if pose != "back":
        bgrid = synthesize_blink_grid(aligned, eye_rows=eye_rows, eye_cols=eye_cols)
        Image.fromarray(bgrid, mode="RGBA").save(os.path.join(CHAR_DIR, f"{out_prefix}_blink.png"))
    return out_png


def rebuild_lineup_sheet(manifest_chars):
    scale = 4
    imgs = []
    for ch in manifest_chars:
        assets = ch.get("assets", {})
        cid = ch["id"]
        for key, fallback in [("front", f"{cid}_front.png"), ("back", f"{cid}_back.png"), ("sit", f"{cid}_sit.png")]:
            p = os.path.join(CHAR_DIR, assets.get(key, fallback))
            if os.path.exists(p):
                imgs.append(Image.open(p).convert("RGBA"))
    if not imgs:
        return
    group_count = max(1, len(manifest_chars))
    w_tot = sum(im.width * scale for im in imgs) + 8 * (len(imgs) + 1) + 14 * (group_count - 1)
    h_tot = 46 * scale + 24
    sheet = Image.new("RGBA", (w_tot, h_tot), (24, 34, 26, 255))
    x = 12
    for idx, im in enumerate(imgs):
        up = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
        sheet.alpha_composite(up, (x, 12))
        x += up.width + 8 + (14 if idx % 3 == 2 and idx < len(imgs) - 1 else 0)
    sheet.save(os.path.join(CHAR_DIR, "character_lineup_4x_sheet.png"))


def sync_all(run_bundle=True):
    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)

    chars = manifest.get("characters", [])
    if not chars:
        raise ValueError("manifest.json 中 characters 列表为空！")

    sprite_packs = {}
    flat_rle_chars = {}

    for ch in chars:
        cid = ch["id"]
        has_tail = bool(ch.get("hasTail", False))
        assets = ch.get("assets") or {}
        f_png = os.path.join(CHAR_DIR, assets.get("front", f"{cid}_front.png"))
        fb_png = os.path.join(CHAR_DIR, assets.get("frontBlink", f"{cid}_front_blink.png"))
        b_png = os.path.join(CHAR_DIR, assets.get("back", f"{cid}_back.png"))
        s_png = os.path.join(CHAR_DIR, assets.get("sit", f"{cid}_sit.png"))
        sb_png = os.path.join(CHAR_DIR, assets.get("sitBlink", f"{cid}_sit_blink.png"))

        front_rle = encode_png_pair_to_rle(f_png, fb_png, "stand", has_tail)
        back_rle = encode_png_pair_to_rle(b_png, None, "back", has_tail)
        sit_rle = encode_png_pair_to_rle(s_png, sb_png, "sit", has_tail)

        sprite_packs[cid] = {
            "front": front_rle,
            "back": back_rle,
            "sit": sit_rle,
        }
        flat_rle_chars[f"{cid}_front"] = front_rle
        flat_rle_chars[f"{cid}_back"] = back_rle
        flat_rle_chars[f"{cid}_sit"] = sit_rle

    # 1. Update sprites_rle_data.json while preserving tree RLE backup
    rle_doc = {}
    if os.path.exists(RLE_BACKUP_PATH):
        with open(RLE_BACKUP_PATH, "r", encoding="utf-8") as f:
            rle_doc = json.load(f)
    if "characters" in rle_doc and isinstance(rle_doc["characters"], dict):
        rle_doc["characters"] = flat_rle_chars
    else:
        for k in list(rle_doc.keys()):
            if k.endswith(("_front", "_back", "_sit")):
                del rle_doc[k]
        rle_doc.update(flat_rle_chars)
    with open(RLE_BACKUP_PATH, "w", encoding="utf-8") as f:
        json.dump(rle_doc, f, ensure_ascii=False, separators=(",", ":"))

    # 2. Generate clean data-only src/sprites-characters.js
    names_summary = "、".join(f"{c['name']} ({c['id']})" for c in chars)
    js_lines = [
        f"// 自动生成文件（请勿手改）：由 tools/sync_characters.py 从 assets/characters/manifest.json 同步生成",
        f"// 当前已注册角色（共 {len(chars)} 位）：{names_summary}",
        f"export const CHARACTER_MANIFEST = {json.dumps(manifest, ensure_ascii=False, separators=(',', ':'))};",
        f"export const CHARACTER_SPRITE_PACKS = {json.dumps(sprite_packs, ensure_ascii=False, separators=(',', ':'))};",
        "",
    ]
    with open(OUT_JS_PATH, "w", encoding="utf-8") as f:
        f.write("\n".join(js_lines))

    # 3. Rebuild 4x lineup preview sheet
    rebuild_lineup_sheet(chars)
    print(f"[OK] 已同步 {len(chars)} 位角色数据 -> {OUT_JS_PATH}")

    # 4. Re-bundle single-file index.html if requested
    if run_bundle:
        bundler = os.path.join(TOOLS_DIR, "bundle_single_html.py")
        if os.path.exists(bundler):
            subprocess.run([sys.executable, bundler], check=True)


def main():
    parser = argparse.ArgumentParser(description="Mai Valley 声明式角色资产注册与构建工具")
    parser.add_argument("--add", metavar="CHAR_ID", help="从 3 张 1024x1024 原图新增或覆盖注册角色 ID")
    parser.add_argument("--rename", metavar="OLD_ID", help="重命名已有角色 ID 或显示名")
    parser.add_argument("--to-id", default="", help="配合 --rename 指定新的角色 ID")
    parser.add_argument("--remove", metavar="CHAR_ID", help="从 manifest.json 移除指定角色 ID")
    parser.add_argument("--name", default="", help="角色显示名称（如 Marina）")
    parser.add_argument("--short-label", default="", help="操控栏短标签（默认同 --name）")
    parser.add_argument("--front", default="", help="--add 模式的正面站立原图路径")
    parser.add_argument("--back", default="", help="--add 模式的正背面原图路径")
    parser.add_argument("--sit", default="", help="--add 模式的正面坐姿原图路径")
    parser.add_argument("--grid-pitch", type=float, default=21.3333, help="逻辑网格步长（默认 21.3333）")
    parser.add_argument("--bg-tol", type=float, default=34.0, help="背景泛洪容差（默认 34.0）")
    parser.add_argument("--eye-rows", default="17,18,19,20,21", help="眨眼行索引列表")
    parser.add_argument("--eye-cols", default="", help="可选左右眼列范围（如 11-15,20-24）")
    parser.add_argument("--has-tail", action="store_true", help="启用右侧 part=9 尾巴行波摆动")
    parser.add_argument("--bubble-icon", default="star", choices=["leaf", "fish", "ribbon", "star", "heart", "note"])
    parser.add_argument("--no-bundle", action="store_true", help="仅更新源码数据，不触发 index.html 打包")
    args = parser.parse_args()

    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    chars = manifest.setdefault("characters", [])

    if args.add:
        cid = args.add.strip()
        if not (args.front and args.back and args.sit):
            raise ValueError("--add 模式需要同时提供 --front、--back、--sit 原图路径！")
        eye_rows = tuple(int(x.strip()) for x in args.eye_rows.split(",") if x.strip())
        eye_cols = parse_eye_cols(args.eye_cols)
        extract_raw_pose(args.front, f"{cid}_front", "stand", args.grid_pitch, args.bg_tol, eye_rows, eye_cols)
        extract_raw_pose(args.back, f"{cid}_back", "back", args.grid_pitch, args.bg_tol, eye_rows, eye_cols)
        extract_raw_pose(args.sit, f"{cid}_sit", "sit", args.grid_pitch, args.bg_tol, eye_rows, eye_cols)

        front_rle = encode_png_pair_to_rle(
            os.path.join(CHAR_DIR, f"{cid}_front.png"),
            os.path.join(CHAR_DIR, f"{cid}_front_blink.png"),
            "stand",
            args.has_tail,
        )
        disp_name = args.name.strip() or cid.capitalize()
        short_lbl = args.short_label.strip() or disp_name
        entry = {
            "id": cid,
            "name": disp_name,
            "shortLabel": short_lbl,
            "hasTail": bool(args.has_tail),
            "vfx": derive_vfx_from_palette(front_rle["pal"], bubble_icon=args.bubble_icon),
            "assets": {
                "front": f"{cid}_front.png",
                "frontBlink": f"{cid}_front_blink.png",
                "back": f"{cid}_back.png",
                "sit": f"{cid}_sit.png",
                "sitBlink": f"{cid}_sit_blink.png",
            },
        }
        replaced = False
        for i, c in enumerate(chars):
            if c["id"] == cid:
                chars[i] = entry
                replaced = True
                break
        if not replaced:
            chars.append(entry)
        with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
            json.dump(manifest, f, ensure_ascii=False, indent=2)
            f.write("\n")

    elif args.rename:
        old_id = args.rename.strip()
        new_id = args.to_id.strip() or old_id
        target = next((c for c in chars if c["id"] == old_id), None)
        if not target:
            raise ValueError(f"未在 manifest.json 中找到角色 ID: {old_id}")
        if new_id != old_id:
            for sfx in ("front", "front_blink", "back", "sit", "sit_blink"):
                src_p = os.path.join(CHAR_DIR, f"{old_id}_{sfx}.png")
                dst_p = os.path.join(CHAR_DIR, f"{new_id}_{sfx}.png")
                if os.path.exists(src_p):
                    os.replace(src_p, dst_p)
            target["id"] = new_id
            target["assets"] = {
                "front": f"{new_id}_front.png",
                "frontBlink": f"{new_id}_front_blink.png",
                "back": f"{new_id}_back.png",
                "sit": f"{new_id}_sit.png",
                "sitBlink": f"{new_id}_sit_blink.png",
            }
            if manifest.get("defaultActiveId") == old_id:
                manifest["defaultActiveId"] = new_id
        if args.name.strip():
            target["name"] = args.name.strip()
            if not args.short_label.strip():
                target["shortLabel"] = args.name.strip()
        if args.short_label.strip():
            target["shortLabel"] = args.short_label.strip()
        with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
            json.dump(manifest, f, ensure_ascii=False, indent=2)
            f.write("\n")

    elif args.remove:
        rem_id = args.remove.strip()
        manifest["characters"] = [c for c in chars if c["id"] != rem_id]
        with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
            json.dump(manifest, f, ensure_ascii=False, indent=2)
            f.write("\n")

    sync_all(run_bundle=not args.no_bundle)


if __name__ == "__main__":
    main()
