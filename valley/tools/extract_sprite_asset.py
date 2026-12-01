#!/usr/bin/env python3
"""
Mai Valley · 建筑 / 家具 / 道具通用无损像素提图、调色板吸附、夜窗发光遮罩提取与分区 RLE 编译器

支持：
  1. 1024x1024 -> 24x24 / 48x48 / 96x96 / 128x128 中心块中值无损采样（杜绝 mixels 与抗锯齿糊边）；
     若输入图已是 1:1 逻辑像素尺寸，自动直通采样。
  2. 外围 8 邻域 Flood-Fill 抠除白底，100% 保留轮廓内部纯白高光、窗帘、波点与条纹。
  3. 基于 Redmean 感知加权距离吸附到主调色板（valley/assets/palette.json），彻底杜绝 #000000 与色漂。
  4. 自动提取夜晚窗光遮罩（glowRuns: [y, x, len, warmColorIdx] + 发光点坐标 + *_glow.png）。
  5. 编译分区 RLE [y, x, len, palIdx, zoneId]：
       zoneId: 0=固定细节/描边/石基/道具, 1=屋顶(roof), 2=墙面(wall),
               3=门窗边框/木构(trim), 4=门(door), 5=烟囱/风车(chimney), 6=夜窗玻璃(window_glass)

用法示例：
  python3 valley/tools/extract_sprite_asset.py raw_house_1024.png \
      --grid 96 --snap-palette valley/assets/palette.json \
      --extract-glow --out-dir valley/assets/houses --name sample_cottage
"""
import argparse
from collections import deque
import json
import os
import numpy as np
from PIL import Image

DEFAULT_PALETTE_PATH = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "assets",
    "palette.json",
)


def hex_to_rgb(hx: str) -> tuple[int, int, int]:
    hx = hx.strip().lstrip("#")
    return (int(hx[0:2], 16), int(hx[2:4], 16), int(hx[4:6], 16))


def rgb_to_hex(rgb) -> str:
    return "#{:02x}{:02x}{:02x}".format(int(rgb[0]), int(rgb[1]), int(rgb[2])).upper()


def load_master_palette(path: str = DEFAULT_PALETTE_PATH) -> dict:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    colors = [c.upper() for c in data.get("colors", []) if c.upper() != "#000000"]
    rgb_arr = np.array([hex_to_rgb(c) for c in colors], dtype=np.float32)
    return {"raw": data, "hex": colors, "rgb": rgb_arr, "ramps": data.get("ramps", {})}


def sample_grid_lossless(img_rgba: Image.Image, grid_size: int | None = None, pitch: float | None = None) -> np.ndarray:
    """Center-patch median sampling (32%..68% of each logical pixel cell) — zero mixels."""
    arr = np.asarray(img_rgba.convert("RGBA"), dtype=np.uint8)
    h_raw, w_raw, _ = arr.shape

    if pitch is None:
        if grid_size is None:
            return arr.copy()
        if max(w_raw, h_raw) <= grid_size * 1.15:
            return arr.copy()
        pitch = max(w_raw, h_raw) / float(grid_size)

    if pitch <= 1.05:
        return arr.copy()

    cols = max(8, int(round(w_raw / pitch)))
    rows = max(8, int(round(h_raw / pitch)))
    out = np.zeros((rows, cols, 4), dtype=np.uint8)
    for r in range(rows):
        y0 = int(round((r + 0.32) * pitch))
        y1 = min(h_raw, max(y0 + 1, int(round((r + 0.68) * pitch))))
        for c in range(cols):
            x0 = int(round((c + 0.32) * pitch))
            x1 = min(w_raw, max(x0 + 1, int(round((c + 0.68) * pitch))))
            patch = arr[y0:y1, x0:x1].reshape(-1, 4)
            med = np.median(patch, axis=0)
            out[r, c] = np.clip(np.round(med), 0, 255).astype(np.uint8)
    return out


def strip_exterior_white(grid_rgba: np.ndarray, tol: float = 34.0) -> np.ndarray:
    """8-neighbor exterior Flood-Fill removing only border-connected background pixels, preserving interior whites."""
    out = grid_rgba.copy()
    h, w, _ = out.shape
    corner_px = [out[0, 0], out[0, w - 1], out[h - 1, 0], out[h - 1, w - 1]]
    opaque_corners = [p[:3].astype(np.float32) for p in corner_px if p[3] >= 128]
    if not opaque_corners:
        return out
    bg_rgb = np.median(np.array(opaque_corners, dtype=np.float32), axis=0)

    visited = np.zeros((h, w), dtype=bool)
    q = deque()

    def is_bg(r: int, c: int) -> bool:
        if out[r, c, 3] < 32:
            return True
        diff = float(np.linalg.norm(out[r, c, :3].astype(np.float32) - bg_rgb))
        return diff <= tol

    for c in range(w):
        for r in (0, h - 1):
            if not visited[r, c] and is_bg(r, c):
                visited[r, c] = True
                q.append((r, c))
    for r in range(h):
        for c in (0, w - 1):
            if not visited[r, c] and is_bg(r, c):
                visited[r, c] = True
                q.append((r, c))

    dirs = [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)]
    while q:
        r, c = q.popleft()
        out[r, c] = (0, 0, 0, 0)
        for dr, dc in dirs:
            nr, nc = r + dr, c + dc
            if 0 <= nr < h and 0 <= nc < w and not visited[nr, nc] and is_bg(nr, nc):
                visited[nr, nc] = True
                q.append((nr, nc))
    return out


def snap_rgb_array_to_palette(grid_rgba: np.ndarray, pal_rgb: np.ndarray, strength: float = 1.0) -> np.ndarray:
    """Snap all opaque pixels in grid_rgba to pal_rgb using Redmean perceptual distance (bans #000000)."""
    out = grid_rgba.copy()
    mask = out[:, :, 3] > 128
    if not np.any(mask):
        return out
    px = out[mask][:, :3].astype(np.float32)  # (N, 3)
    # Vectorized Redmean distance in chunks to keep memory tiny
    n = px.shape[0]
    snapped = np.empty_like(px)
    chunk = 4096
    p0 = pal_rgb[:, 0][None, :]
    p1 = pal_rgb[:, 1][None, :]
    p2 = pal_rgb[:, 2][None, :]
    for i in range(0, n, chunk):
        sub = px[i : i + chunk]
        r_mean = (sub[:, 0:1] + p0) * 0.5
        dr = sub[:, 0:1] - p0
        dg = sub[:, 1:2] - p1
        db = sub[:, 2:3] - p2
        dist = (2.0 + r_mean / 256.0) * dr * dr + 4.0 * dg * dg + (2.0 + (255.0 - r_mean) / 256.0) * db * db
        idx = np.argmin(dist, axis=1)
        snapped[i : i + chunk] = pal_rgb[idx]
    if strength < 0.999:
        snapped = np.round(px * (1.0 - strength) + snapped * strength)
    # Hard guard: never allow #000000
    is_black = (snapped[:, 0] == 0) & (snapped[:, 1] == 0) & (snapped[:, 2] == 0)
    if np.any(is_black):
        snapped[is_black] = np.array([66, 42, 45], dtype=np.float32)  # #422A2D
    out[mask, :3] = np.clip(snapped, 0, 255).astype(np.uint8)
    out[mask, 3] = 255
    out[~mask] = (0, 0, 0, 0)
    return out


def crop_tight(grid_rgba: np.ndarray, pad: int = 0) -> np.ndarray:
    mask = grid_rgba[:, :, 3] > 128
    ys, xs = np.where(mask)
    if len(ys) == 0:
        raise ValueError("未检测到有效非透明像素")
    y0, y1 = max(0, int(ys.min()) - pad), min(grid_rgba.shape[0], int(ys.max()) + 1 + pad)
    x0, x1 = max(0, int(xs.min()) - pad), min(grid_rgba.shape[1], int(xs.max()) + 1 + pad)
    return grid_rgba[y0:y1, x0:x1].copy()


def infer_zones_from_palette(grid_rgba: np.ndarray, pal_data: dict) -> np.ndarray:
    """
    Heuristic zoneId classifier when no explicit zone mask is supplied:
      0 = fixed outline / stone base / foliage / props
      1 = roof (colors belonging to roof_* ramps in upper ~62% of sprite)
      2 = wall (colors belonging to wall_* or wood_cedar in lower ~65%)
      3 = trim (wood_oak / wood_dark framing)
      4 = door (accent door color near bottom center)
      5 = chimney / windmill
      6 = window glass (window_day or window_night ramps)
    """
    h, w, _ = grid_rgba.shape
    zones = np.zeros((h, w), dtype=np.uint8)
    ramps = pal_data.get("ramps", {})

    def ramp_set(prefixes):
        s = set()
        for k, v in ramps.items():
            if any(k.startswith(p) for p in prefixes):
                for hx in v.get("colors", []):
                    s.add(hx.upper())
        return s

    win_set = ramp_set(["window_day", "window_night"])
    roof_set = ramp_set(["roof_"])
    wall_set = ramp_set(["wall_"])
    trim_set = ramp_set(["wood_oak", "wood_dark"])
    door_set = ramp_set(["fabric_teal", "fabric_coral", "fabric_ochre"])

    for r in range(h):
        for c in range(w):
            if grid_rgba[r, c, 3] <= 128:
                continue
            hx = rgb_to_hex(grid_rgba[r, c, :3])
            if hx in win_set:
                zones[r, c] = 6
            elif hx in roof_set and r < int(h * 0.68):
                zones[r, c] = 1
            elif hx in wall_set and r >= int(h * 0.30):
                zones[r, c] = 2
            elif hx in door_set and r >= int(h * 0.52) and abs(c - w * 0.5) < w * 0.30:
                zones[r, c] = 4
            elif hx in trim_set and r >= int(h * 0.32):
                zones[r, c] = 3
    return zones


def extract_night_glow_mask(
    grid_rgba: np.ndarray,
    zones: np.ndarray,
    pal_data: dict,
) -> tuple[np.ndarray, list, list]:
    """
    Extract crisp night window/lantern glow mask from zoneId == 6 pixels (and warm lantern cores).
    Returns:
      - glow_rgba: (h, w, 4) transparent PNG with warm window_night glow pixels
      - glow_runs: list of [y, x, len, warmColorIdx] (0..4 indexing MATERIAL_RAMPS.window_night)
      - emitters: list of connected glow-region centroids [{ x, y, w, h, radius }]
    """
    h, w, _ = grid_rgba.shape
    win_day = [c.upper() for c in pal_data["ramps"]["window_day"]["colors"]]
    win_night = [c.upper() for c in pal_data["ramps"]["window_night"]["colors"]]
    win_night_rgb = [hex_to_rgb(c) for c in win_night]

    glow_idx = np.full((h, w), -1, dtype=np.int16)
    glow_rgba = np.zeros((h, w, 4), dtype=np.uint8)

    for r in range(h):
        for c in range(w):
            if grid_rgba[r, c, 3] <= 128:
                continue
            hx = rgb_to_hex(grid_rgba[r, c, :3])
            if zones[r, c] == 6:
                if hx in win_day:
                    step = win_day.index(hx)
                elif hx in win_night:
                    step = win_night.index(hx)
                else:
                    # Map luminance to 0..3 warm step
                    lum = 0.299 * grid_rgba[r, c, 0] + 0.587 * grid_rgba[r, c, 1] + 0.114 * grid_rgba[r, c, 2]
                    step = 0 if lum > 205 else (1 if lum > 155 else (2 if lum > 105 else 3))
                # Make upper-inner glass brightly glowing (remap darker panes to glowing warm gold)
                warm_step = min(3, max(0, step))
                glow_idx[r, c] = warm_step
                rgb = win_night_rgb[warm_step]
                glow_rgba[r, c] = (rgb[0], rgb[1], rgb[2], 255)
            elif hx in win_night[:3]:
                # Already-lit lantern bulb pixels also glow at night!
                warm_step = win_night.index(hx)
                glow_idx[r, c] = warm_step
                rgb = win_night_rgb[warm_step]
                glow_rgba[r, c] = (rgb[0], rgb[1], rgb[2], 255)

    # Encode glow_runs: [y, x, len, warmColorIdx]
    glow_runs = []
    for r in range(h):
        c = 0
        while c < w:
            wi = int(glow_idx[r, c])
            if wi < 0:
                c += 1
                continue
            ln = 1
            while c + ln < w and int(glow_idx[r, c + ln]) == wi:
                ln += 1
            glow_runs.append([int(r), int(c), int(ln), wi])
            c += ln

    # Connected component centroids for HD-2D point lights (bridge 1-2px window mullions via radius-3 grouping!)
    visited = np.zeros((h, w), dtype=bool)
    emitters = []
    for r in range(h):
        for c in range(w):
            if glow_idx[r, c] >= 0 and not visited[r, c]:
                q = deque([(r, c)])
                visited[r, c] = True
                pts = []
                while q:
                    cr, cc = q.popleft()
                    pts.append((cr, cc))
                    for dr in range(-3, 4):
                        for dc in range(-3, 4):
                            if dr == 0 and dc == 0:
                                continue
                            nr, nc = cr + dr, cc + dc
                            if 0 <= nr < h and 0 <= nc < w and not visited[nr, nc] and glow_idx[nr, nc] >= 0:
                                visited[nr, nc] = True
                                q.append((nr, nc))
                if len(pts) >= 2:
                    ys = [p[0] for p in pts]
                    xs = [p[1] for p in pts]
                    cx = round((min(xs) + max(xs)) * 0.5, 1)
                    cy = round((min(ys) + max(ys)) * 0.5, 1)
                    bw = max(xs) - min(xs) + 1
                    bh = max(ys) - min(ys) + 1
                    rad = max(24, min(68, int(round(max(bw, bh) * 3.2 + 20))))
                    emitters.append({"x": cx, "y": cy, "w": bw, "h": bh, "radius": rad})

    return glow_rgba, glow_runs, emitters


def encode_zone_rle(grid_rgba: np.ndarray, zones: np.ndarray, base_palette: list[str] | None = None) -> dict:
    """
    Encode RGBA + zoneId grid into RLE spans [y, x, len, palIdx, zoneId].
    If base_palette is provided (e.g. canonical 25-slot house header), reuse its indices first.
    """
    h, w, _ = grid_rgba.shape
    pal_list = list(base_palette) if base_palette else []
    pal_map = {hx.upper(): idx for idx, hx in enumerate(pal_list)}

    def get_pal_idx(rgb, zid: int) -> int:
        hx = rgb_to_hex(rgb)
        if base_palette and len(base_palette) >= 25:
            # Prefer exact zone slot if present!
            if zid == 1:
                for i in range(0, 5):
                    if pal_list[i].upper() == hx:
                        return i
            elif zid == 2:
                for i in range(5, 10):
                    if pal_list[i].upper() == hx:
                        return i
            elif zid == 3:
                for i in range(10, 15):
                    if pal_list[i].upper() == hx:
                        return i
            elif zid == 4:
                for i in range(15, 20):
                    if pal_list[i].upper() == hx:
                        return i
            elif zid == 6:
                for i in range(20, 25):
                    if pal_list[i].upper() == hx:
                        return i
            # For fixed zones (0, 5), prefer slots >= 25 so remapHousePalette NEVER mutates them!
            for i in range(25, len(pal_list)):
                if pal_list[i].upper() == hx:
                    return i
            idx = len(pal_list)
            pal_list.append(hx)
            return idx
        if hx not in pal_map:
            pal_map[hx] = len(pal_list)
            pal_list.append(hx)
        return pal_map[hx]

    runs = []
    for r in range(h):
        c = 0
        while c < w:
            if grid_rgba[r, c, 3] <= 128:
                c += 1
                continue
            zid = int(zones[r, c])
            pidx = get_pal_idx(grid_rgba[r, c, :3], zid)
            ln = 1
            while (
                c + ln < w
                and grid_rgba[r, c + ln, 3] > 128
                and int(zones[r, c + ln]) == zid
                and get_pal_idx(grid_rgba[r, c + ln, :3], zid) == pidx
            ):
                ln += 1
            runs.append([int(r), int(c), int(ln), int(pidx), zid])
            c += ln

    return {"w": int(w), "h": int(h), "pal": pal_list, "runs": runs}


def main():
    parser = argparse.ArgumentParser(description="Mai Valley 建筑/家具/道具无损像素提图、调色板吸附与夜窗发光提取工具")
    parser.add_argument("input", help="输入原图路径（1024x1024 网格图或 1:1 像素图）")
    parser.add_argument("--out-dir", default="valley/assets/houses", help="输出目录")
    parser.add_argument("--name", default="sprite_asset", help="输出文件名前缀")
    parser.add_argument("--grid", type=int, default=96, choices=[24, 32, 48, 64, 96, 128], help="逻辑网格尺寸（24/48/96/128）")
    parser.add_argument("--grid-pitch", type=float, default=None, help="可选：手动指定每逻辑像素的物理像素跨度")
    parser.add_argument("--bg-tol", type=float, default=34.0, help="外围白底泛洪容差（默认 34.0）")
    parser.add_argument("--keep-bg", action="store_true", help="跳过白底泛洪（输入已是透明图时使用）")
    parser.add_argument("--no-crop", action="store_true", help="跳过紧凑裁剪")
    parser.add_argument("--snap-palette", nargs="?", const=DEFAULT_PALETTE_PATH, default=DEFAULT_PALETTE_PATH, help="主调色板 JSON 路径（传入 'none' 跳过吸附）")
    parser.add_argument("--extract-glow", action="store_true", help="自动提取夜晚窗光遮罩 *_glow.png 与 glowRuns")
    args = parser.parse_args()

    os.makedirs(args.out_dir, exist_ok=True)
    raw = Image.open(args.input)
    sampled = sample_grid_lossless(raw, grid_size=args.grid, pitch=args.grid_pitch)
    stripped = sampled if args.keep_bg else strip_exterior_white(sampled, tol=args.bg_tol)

    pal_data = None
    if args.snap_palette and args.snap_palette.lower() != "none":
        pal_data = load_master_palette(args.snap_palette)
        stripped = snap_rgb_array_to_palette(stripped, pal_data["rgb"])

    final_grid = stripped if args.no_crop else crop_tight(stripped, pad=0)
    if pal_data is None:
        pal_data = load_master_palette(DEFAULT_PALETTE_PATH)

    zones = infer_zones_from_palette(final_grid, pal_data)
    rle = encode_zone_rle(final_grid, zones)

    out_png = os.path.join(args.out_dir, f"{args.name}.png")
    Image.fromarray(final_grid, mode="RGBA").save(out_png)

    if args.extract_glow:
        glow_rgba, glow_runs, emitters = extract_night_glow_mask(final_grid, zones, pal_data)
        rle["glowRuns"] = glow_runs
        rle["glowEmitters"] = emitters
        glow_png = os.path.join(args.out_dir, f"{args.name}_glow.png")
        Image.fromarray(glow_rgba, mode="RGBA").save(glow_png)
        print(f"[OK] 已导出夜窗发光遮罩: {glow_png} ({len(glow_runs)} glow runs, {len(emitters)} emitters)")

    out_json = os.path.join(args.out_dir, f"{args.name}.json")
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(rle, f, ensure_ascii=False, separators=(",", ":"))

    print(f"[OK] 已导出 1:1 像素 PNG: {out_png} ({rle['w']}x{rle['h']}, 调色板 {len(rle['pal'])} 色, RLE {len(rle['runs'])} 段)")
    print(f"[OK] 已导出分区 RLE JSON: {out_json}")


if __name__ == "__main__":
    main()
