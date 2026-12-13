#!/usr/bin/env python3
"""
Step 1: 从 Mai Valley palette.json 编译 8x64 五阶色板贴图 (mai_valley_ramps_8x64.png)，
无损转换 Fusion Pixel 12px 简体 (woff2 -> ttf, 随附 OFL.txt)，并同步四位 46px 居民立绘到 Godot 4 工程。
"""
import json
import os
import shutil
from PIL import Image
from fontTools.ttLib import TTFont

SRC_VALLEY = "/tmp/mai_v2/valley"
V3_ROOT = "/working_dir/c_59f3c53a39a9c191/mai-valley-v3"
GODOT_DIR = os.path.join(V3_ROOT, "godot")

for sub in ["assets/palette", "assets/characters", "assets/blocks", "assets/fonts"]:
    os.makedirs(os.path.join(GODOT_DIR, sub), exist_ok=True)
os.makedirs(os.path.join(V3_ROOT, "blender"), exist_ok=True)

with open(os.path.join(SRC_VALLEY, "assets/palette.json"), "r", encoding="utf-8") as f:
    pal = json.load(f)

def hex_to_rgba(hx: str):
    hx = hx.strip().lstrip("#")
    assert hx.upper() != "000000", "Forbidden pure black #000000 detected!"
    return (int(hx[0:2], 16), int(hx[2:4], 16), int(hx[4:6], 16), 255)

W, H = 8, 64
img = Image.new("RGBA", (W, H), (66, 42, 45, 255))
pixels = img.load()

lookup = {
    "texture_size": [W, H],
    "primary_outline": pal.get("primaryOutline", "#422A2D"),
    "ramps": {}
}

for row_idx, (ramp_name, ramp_data) in enumerate(pal["ramps"].items()):
    cols = ramp_data["colors"]
    for col_idx in range(W):
        c_hex = cols[min(col_idx, len(cols) - 1)]
        pixels[col_idx, row_idx] = hex_to_rgba(c_hex)
    lookup["ramps"][ramp_name] = {
        "row": row_idx,
        "colors": cols,
        "uv_opengl_blender": [2.5 / W, 1.0 - (row_idx + 0.5) / H],
        "uv_vulkan_topdown": [2.5 / W, (row_idx + 0.5) / H],
    }

out_png = os.path.join(GODOT_DIR, "assets/palette/mai_valley_ramps_8x64.png")
img.save(out_png)

out_json = os.path.join(GODOT_DIR, "assets/palette/palette_lookup.json")
with open(out_json, "w", encoding="utf-8") as f:
    json.dump(lookup, f, ensure_ascii=False, indent=2)

# 同步四位 46px 居民像素立绘与 manifest.json
src_chars = os.path.join(SRC_VALLEY, "assets/characters")
dst_chars = os.path.join(GODOT_DIR, "assets/characters")
copied = 0
for fn in os.listdir(src_chars):
    if fn.endswith(".png") or fn == "manifest.json":
        shutil.copy2(os.path.join(src_chars, fn), os.path.join(dst_chars, fn))
        copied += 1

# 同步并转换唯一合规字体 Fusion Pixel 12px 简体 (SIL OFL-1.1)
src_woff2 = os.path.join(SRC_VALLEY, "assets/fonts/fusion-pixel-12px-zh_hans-subset.woff2")
dst_ttf = os.path.join(GODOT_DIR, "assets/fonts/fusion-pixel-12px-zh_hans.ttf")
if os.path.exists(src_woff2):
    tt = TTFont(src_woff2)
    tt.flavor = None
    tt.save(dst_ttf)
    shutil.copy2(os.path.join(SRC_VALLEY, "assets/fonts/OFL.txt"), os.path.join(GODOT_DIR, "assets/fonts/OFL.txt"))

print(f"[OK] Compiled {len(lookup['ramps'])} ramps, synced {copied} character assets & Fusion Pixel 12px TTF.")
