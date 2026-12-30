#!/usr/bin/env python3
"""
Mai Valley v3 (r21) · 12px 像素气泡字形图集编译器 (完整 GB2312 一二级字库 + 常用符号，15px 纵向净空，零笔画截断，CJK 引号紧凑字距)
"""
import argparse
import json
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FONT_PATH = ROOT / "godot" / "assets" / "fonts" / "fusion-pixel-12px-zh_hans.ttf"
OUT_PNG = ROOT / "godot" / "assets" / "fonts" / "fusion_bubble_atlas_12px.png"
OUT_JSON = ROOT / "godot" / "assets" / "fonts" / "fusion_bubble_atlas_12px.json"

CELL_W = 14
CELL_H = 15
COLS = 64

CJK_OPEN_QUOTES = set("“‘「『（【《")
CJK_CLOSE_PUNCT = set("”’」』）】》，。！？、：；·")


def collect_charset() -> list[str]:
    chars: list[str] = []
    seen: set[str] = set()

    def add_ch(c: str) -> None:
        if c and len(c) == 1 and c not in seen and ord(c) >= 32:
            seen.add(c)
            chars.append(c)

    for code in range(32, 127):
        add_ch(chr(code))

    extra_syms = "，。！？、：；“”‘’「」『』（）【】《》…—～·°♪♫♥★☆✓✕→←↑↓◈▤☀"
    for c in extra_syms:
        add_ch(c)

    # Full GB2312 Level-1 (16..55) + Level-2 (56..87) = 6,763 Chinese characters
    for qu in range(16, 88):
        for wei in range(1, 95):
            if qu == 55 and wei > 89:
                continue
            raw = bytes([0xA0 + qu, 0xA0 + wei])
            try:
                ch = raw.decode("gb2312")
                add_ch(ch)
            except UnicodeDecodeError:
                pass

    return chars


def build_atlas(out_png: Path = OUT_PNG, out_json: Path = OUT_JSON) -> None:
    font = ImageFont.truetype(str(FONT_PATH), 12)
    chars = collect_charset()
    rows = (len(chars) + COLS - 1) // COLS
    atlas_w = COLS * CELL_W
    atlas_h = rows * CELL_H

    # White mask RGBA with zero pure-black (0, 0, 0, a > 0) pixels
    atlas = Image.new("RGBA", (atlas_w, atlas_h), (255, 255, 255, 0))
    glyph_map: dict[str, list[int]] = {}

    scratch = Image.new("L", (22, 20), 0)
    s_draw = ImageDraw.Draw(scratch)
    s_draw.fontmode = "1"

    for idx, ch in enumerate(chars):
        cx = (idx % COLS) * CELL_W
        cy = (idx // COLS) * CELL_H

        scratch.paste(0, (0, 0, 22, 20))
        s_draw.text((1, 0), ch, fill=255, font=font)

        min_x, max_x = 99, -1
        ink_coords: list[tuple[int, int]] = []
        for py in range(0, CELL_H):
            for px in range(0, 18):
                if scratch.getpixel((px, py)) > 127:
                    if px < min_x:
                        min_x = px
                    if px > max_x:
                        max_x = px
                    ink_coords.append((px, py))

        if ch == " ":
            adv = 4
            ox = 0
        elif max_x < min_x:
            adv = 6 if ord(ch) < 128 else 11
            ox = 0
        else:
            # Left-pack trimmed glyph columns directly at dx = px - min_x (ox = 0)
            # so fullwidth CJK opening quotes (which carry 6..8px leading blank columns
            # in the 12px TTF cell) have zero leading dead gap and balanced tight advance.
            for px, py in ink_coords:
                dx = px - min_x
                if 0 <= dx < CELL_W:
                    atlas.putpixel((cx + dx, cy + py), (255, 255, 255, 255))
            ox = 0
            ink_w = max_x - min_x + 1
            if ord(ch) < 128:
                adv = ink_w + 1
            elif ch in CJK_OPEN_QUOTES:
                adv = max(ink_w + 1, 5)
            elif ch in CJK_CLOSE_PUNCT:
                adv = max(ink_w + 2, 5)
            else:
                adv = max(ink_w + 1, 12)

        glyph_map[ch] = [idx, ox, adv]

    out_png.parent.mkdir(parents=True, exist_ok=True)
    atlas.save(out_png, optimize=True)
    meta = {
        "cell_w": CELL_W,
        "cell_h": CELL_H,
        "cols": COLS,
        "rows": rows,
        "glyph_count": len(glyph_map),
        "glyphs": glyph_map,
    }
    out_json.write_text(json.dumps(meta, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"[OK] Rebuilt unclipped 12px glyph atlas: {len(glyph_map)} glyphs ({CELL_W}x{CELL_H}) -> {out_png.stat().st_size} bytes")


def main() -> None:
    parser = argparse.ArgumentParser(description="Build 12px pixel bubble glyph atlas.")
    parser.add_argument("--out-png", type=Path, default=OUT_PNG)
    parser.add_argument("--out-json", type=Path, default=OUT_JSON)
    args = parser.parse_args()
    build_atlas(args.out_png, args.out_json)


if __name__ == "__main__":
    main()
