#!/usr/bin/env python3
"""
Step 1: 从仓库内置 assets_raw/palette.json 编译 8x64 五阶色板贴图 (mai_valley_ramps_8x64.png)
与 palette_lookup.json，并校验内置四角色 46px 像素立绘与 Fusion Pixel 12px 简体字体完整性。
若显式设置环境变量 MAI_V2_VALLEY_DIR，亦支持从旧版 v2 目录导入色板或缺失字体。
"""
import json
import os
import shutil
from pathlib import Path
from PIL import Image

V3_ROOT = Path(__file__).resolve().parent.parent
GODOT_DIR = V3_ROOT / "godot"
LEGACY_V2 = Path(os.environ["MAI_V2_VALLEY_DIR"]) if os.environ.get("MAI_V2_VALLEY_DIR") else None

for sub in ["assets/palette", "assets/characters", "assets/blocks", "assets/fonts"]:
    (GODOT_DIR / sub).mkdir(parents=True, exist_ok=True)
(V3_ROOT / "blender").mkdir(parents=True, exist_ok=True)

pal_src = V3_ROOT / "assets_raw" / "palette.json"
if LEGACY_V2 and (LEGACY_V2 / "assets/palette.json").is_file():
    pal_src = LEGACY_V2 / "assets/palette.json"

pal = json.loads(pal_src.read_text(encoding="utf-8"))


def hex_to_rgba(hx: str) -> tuple[int, int, int, int]:
    hx = hx.strip().lstrip("#")
    assert hx.upper() != "000000", "Forbidden pure black #000000 detected!"
    return (int(hx[0:2], 16), int(hx[2:4], 16), int(hx[4:6], 16), 255)


W, H = 8, 64
img = Image.new("RGBA", (W, H), (66, 42, 45, 255))
pixels = img.load()

lookup = {
    "texture_size": [W, H],
    "primary_outline": pal.get("primaryOutline", "#422A2D"),
    "ramps": {},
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

out_png = GODOT_DIR / "assets/palette/mai_valley_ramps_8x64.png"
img.save(out_png)

out_json = GODOT_DIR / "assets/palette/palette_lookup.json"
out_json.write_text(json.dumps(lookup, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

dst_chars = GODOT_DIR / "assets/characters"
if LEGACY_V2 and (LEGACY_V2 / "assets/characters").is_dir():
    for fp in sorted((LEGACY_V2 / "assets/characters").iterdir()):
        if (fp.suffix == ".png" or fp.name == "manifest.json") and not (dst_chars / fp.name).exists():
            shutil.copy2(fp, dst_chars / fp.name)

dst_ttf = GODOT_DIR / "assets/fonts/fusion-pixel-12px-zh_hans.ttf"
if not dst_ttf.is_file() and LEGACY_V2:
    src_woff2 = LEGACY_V2 / "assets/fonts/fusion-pixel-12px-zh_hans-subset.woff2"
    if src_woff2.is_file():
        from fontTools.ttLib import TTFont
        tt = TTFont(str(src_woff2))
        tt.flavor = None
        tt.save(str(dst_ttf))
        ofl = LEGACY_V2 / "assets/fonts/OFL.txt"
        if ofl.is_file():
            shutil.copy2(ofl, GODOT_DIR / "assets/fonts/OFL.txt")

char_pngs = list(dst_chars.glob("*.png"))
assert (dst_chars / "manifest.json").is_file() and len(char_pngs) >= 20, "Missing builtin character sprites!"
assert dst_ttf.is_file(), f"Missing pixel font: {dst_ttf}"
print(f"[OK] Compiled {len(lookup['ramps'])} ramps, verified {len(char_pngs)} character PNGs & Fusion Pixel 12px TTF.")
