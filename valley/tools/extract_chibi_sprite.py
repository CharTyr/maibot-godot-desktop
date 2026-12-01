#!/usr/bin/env python3
"""
Mai Valley · AI 角色原画无损像素网格对齐、保白外围抠底、10 关节自动切分与眨眼帧生成工具
用法示例：
  python3 valley/tools/extract_chibi_sprite.py raw_clover_1024.png \
      --out-dir valley/assets/characters \
      --name clover_custom \
      --grid-pitch 21.3333 \
      --pose stand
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


def snap_grid_to_master_palette(grid_rgba: np.ndarray, palette_path: str, strength: float = 1.0) -> np.ndarray:
    """将角色像素按 Redmean 感知加权距离吸附到主调色板（palette.json），消除色漂与纯黑 #000000。"""
    with open(palette_path, "r", encoding="utf-8") as f:
        data = json.load(f)
    hex_list = [c.upper() for c in data.get("colors", []) if c.upper() != "#000000"]
    pal_rgb = np.array(
        [(int(h[1:3], 16), int(h[3:5], 16), int(h[5:7], 16)) for h in hex_list],
        dtype=np.float32,
    )
    out = grid_rgba.copy()
    mask = out[:, :, 3] > 128
    if not np.any(mask) or len(pal_rgb) == 0:
        return out
    px = out[mask][:, :3].astype(np.float32)
    r_mean = (px[:, 0:1] + pal_rgb[:, 0][None, :]) * 0.5
    dr = px[:, 0:1] - pal_rgb[:, 0][None, :]
    dg = px[:, 1:2] - pal_rgb[:, 1][None, :]
    db = px[:, 2:3] - pal_rgb[:, 2][None, :]
    dist = (2.0 + r_mean / 256.0) * dr * dr + 4.0 * dg * dg + (2.0 + (255.0 - r_mean) / 256.0) * db * db
    snapped = pal_rgb[np.argmin(dist, axis=1)]
    if strength < 0.999:
        snapped = np.round(px * (1.0 - strength) + snapped * strength)
    is_black = (snapped[:, 0] == 0) & (snapped[:, 1] == 0) & (snapped[:, 2] == 0)
    if np.any(is_black):
        snapped[is_black] = np.array([66, 42, 45], dtype=np.float32)
    out[mask, :3] = np.clip(snapped, 0, 255).astype(np.uint8)
    return out


def detect_or_sample_grid(img_rgba: Image.Image, pitch: float, quant_step: int = 3) -> np.ndarray:
    """按固定像素网格步长做中心点无损采样（严禁双线性/双三次插值，杜绝半透明混合像素 mixels）。"""
    arr = np.asarray(img_rgba.convert("RGBA"), dtype=np.uint8)
    h_raw, w_raw, _ = arr.shape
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
            if quant_step > 1 and med[3] > 128:
                rgb = np.clip(np.round(med[:3] / float(quant_step)) * quant_step, 0, 255)
                if rgb[0] == 0 and rgb[1] == 0 and rgb[2] == 0:
                    rgb = np.array([quant_step, quant_step, quant_step], dtype=np.float64)
                med[:3] = rgb
            out[r, c] = med.astype(np.uint8)
    return out


def strip_exterior_background(grid_rgba: np.ndarray, tol: float = 34.0) -> np.ndarray:
    """
    从画布四周边框发起 8 邻域 Flood-Fill 泛洪抠底：
    仅剔除与外部背景连通的浅白/纯色底像素，100% 保留角色轮廓内部被深色描边包围的纯白像素
    （如白色短袜、白色围裙、围巾、领口、眼白高光等）。
    """
    out = grid_rgba.copy()
    h, w, _ = out.shape
    corners = np.array([out[0, 0, :3], out[0, w - 1, :3], out[h - 1, 0, :3], out[h - 1, w - 1, :3]], dtype=np.float32)
    bg_rgb = np.median(corners, axis=0)

    visited = np.zeros((h, w), dtype=bool)
    q = deque()

    def is_bg(r, c):
        if out[r, c, 3] < 32:
            return True
        diff = np.linalg.norm(out[r, c, :3].astype(np.float32) - bg_rgb)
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


def crop_and_align_height(grid_rgba: np.ndarray, target_h: int = 46) -> np.ndarray:
    """紧凑裁剪角色非空边界并将脚底对齐到统一 46px 高度基准线（row = target_h - 1）。"""
    mask = grid_rgba[:, :, 3] > 128
    ys, xs = np.where(mask)
    if len(ys) == 0:
        raise ValueError("未检测到有效角色像素，请检查背景容差或输入图片。")
    cropped = grid_rgba[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    ch, cw, _ = cropped.shape
    if ch > target_h:
        cropped = cropped[ch - target_h:, :]
        ch = target_h
    canvas = np.zeros((target_h, cw, 4), dtype=np.uint8)
    canvas[target_h - ch:, :] = cropped
    # Strip any tiny pure-white background slit sealed between left/right leg outlines above boot cuffs
    mid_c = (cw - 1) * 0.5
    for r in range(max(0, target_h - 8), target_h - 1):
        to_clear = []
        for c in range(max(1, int(mid_c - 2)), min(cw - 1, int(mid_c + 3))):
            if canvas[r, c, 3] > 128 and np.all(canvas[r, c, :3] >= 248):
                l_dark = any(canvas[r, k, 3] > 128 and int(canvas[r, k, 0]) < 95 for k in range(max(0, c - 2), c))
                r_dark = any(canvas[r, k, 3] > 128 and int(canvas[r, k, 0]) < 95 for k in range(c + 1, min(cw, c + 3)))
                if l_dark and r_dark:
                    to_clear.append(c)
        for c in to_clear:
            canvas[r, c] = (0, 0, 0, 0)
    return canvas


def classify_part_id(r: int, c: int, w: int, h: int, pose: str, has_tail: bool) -> int:
    """
    按 1.5 头身 Q 版二头身比例划分 10 个程序化弹簧动画关节分区：
      0: 头部与面部主体 (head)
      1: 顶部帽饰/发冠 (hat — 带 1px 延迟惯性)
      2: 左侧耳发/鬓角 (hair_L)
      3: 右侧耳发/鬓角 (hair_R)
      4: 躯干与裙摆/大衣下摆 (torso & skirt)
      5: 左手臂 (arm_L)
      6: 右手臂 (arm_R)
      7: 左脚/左靴 (leg_L)
      8: 右脚/右靴 (leg_R)
      9: 侧后方尾巴/飘带配件 (tail — 行波正弦摆动)
    """
    mid_x = w * 0.5
    if r <= 5:
        return 1
    if r <= 29:
        if c <= 5:
            return 2
        if c >= w - 6:
            return 3
        return 0
    if has_tail and r >= 31 and c >= int(mid_x + 8):
        return 9
    leg_start = 41
    if r >= leg_start:
        if pose == "sit" and abs(c - (mid_x - 0.5)) > 6.5:
            return 4
        return 7 if c < mid_x else 8
    if c < mid_x - 7:
        return 5
    if c > mid_x + 6:
        return 6
    return 4


def synthesize_blink_grid(aligned_rgba: np.ndarray, eye_rows=(20, 21, 22, 23), eye_cols=None) -> np.ndarray:
    """在正面/坐姿眼部区域合成温和闭眼帧（采样眼周肤色与上睫毛深色，保留两侧鬓角像素不破边）。"""
    blink = aligned_rgba.copy()
    h, w, _ = blink.shape
    mid = w // 2
    sample_r = min(h - 1, max(0, eye_rows[min(2, len(eye_rows) - 1)]))
    skin_sample = blink[sample_r, mid, :3].copy()
    top_r = eye_rows[0]
    if eye_cols is not None:
        left_eye_cols, right_eye_cols = eye_cols
    else:
        left_eye_cols = list(range(max(0, mid - 6), max(0, mid - 2))) if (w % 2 == 1) else list(range(max(0, mid - 7), max(0, mid - 3)))
        right_eye_cols = list(range(min(w, mid + 4), min(w, mid + 8))) if (w % 2 == 1) else list(range(min(w, mid + 3), min(w, mid + 7)))

    lash_candidates = []
    for c in left_eye_cols + right_eye_cols:
        if top_r < h and blink[top_r, c, 3] > 128 and int(blink[top_r, c, 0]) < 130:
            lash_candidates.append(blink[top_r, c, :3])
    lash_sample = (
        np.median(np.array(lash_candidates), axis=0).astype(np.uint8)
        if lash_candidates
        else np.array([96, 51, 60], dtype=np.uint8)
    )

    for idx, r in enumerate(eye_rows):
        if r >= h:
            continue
        is_bottom_lash = (idx == len(eye_rows) - 2) if len(eye_rows) == 4 else (idx == len(eye_rows) - 1)
        is_outer_flick = (len(eye_rows) >= 5 and idx == len(eye_rows) - 2)
        # Clear outer upper eyelash wing on upper half of eye without touching olive/brown side hair
        if len(eye_rows) >= 5 and idx in (1, 2):
            wing_candidates = [
                left_eye_cols[0] - 2,
                left_eye_cols[0] - 1,
                right_eye_cols[-1] + 1,
                right_eye_cols[-1] + 2,
            ]
            for wing_c in wing_candidates:
                if 0 <= wing_c < w and blink[r, wing_c, 3] > 128:
                    px = blink[r, wing_c, :3]
                    if int(px[0]) < 105 and int(px[0]) > int(px[1]) + 14:
                        blink[r, wing_c, :3] = skin_sample
        for side_cols, is_left in ((left_eye_cols, True), (right_eye_cols, False)):
            if not side_cols:
                continue
            outer_c = side_cols[0] if is_left else side_cols[-1]
            for c in side_cols:
                if blink[r, c, 3] <= 128:
                    continue
                if is_outer_flick and c == outer_c:
                    blink[r, c, :3] = lash_sample
                elif is_bottom_lash:
                    blink[r, c, :3] = lash_sample
                else:
                    blink[r, c, :3] = skin_sample
    return blink


def encode_rle_sprite(
    aligned_rgba: np.ndarray,
    pose: str = "stand",
    has_tail: bool = False,
    make_blink: bool = True,
    eye_rows=(20, 21, 22, 23),
    eye_cols=None,
):
    h, w, _ = aligned_rgba.shape
    pal_map = {}
    pal_list = []

    def get_pal_idx(rgb):
        hx = "#{:02x}{:02x}{:02x}".format(int(rgb[0]), int(rgb[1]), int(rgb[2]))
        if hx not in pal_map:
            pal_map[hx] = len(pal_list)
            pal_list.append(hx)
        return pal_map[hx]

    def build_spans(grid):
        spans = []
        for r in range(h):
            c = 0
            while c < w:
                if grid[r, c, 3] <= 128:
                    c += 1
                    continue
                cidx = get_pal_idx(grid[r, c, :3])
                part = classify_part_id(r, c, w, h, pose, has_tail)
                length = 1
                while (
                    c + length < w
                    and grid[r, c + length, 3] > 128
                    and get_pal_idx(grid[r, c + length, :3]) == cidx
                    and classify_part_id(r, c + length, w, h, pose, has_tail) == part
                ):
                    length += 1
                spans.append([r, c, length, cidx, part])
                c += length
        return spans

    open_spans = build_spans(aligned_rgba)
    result = {"w": int(w), "h": int(h), "pal": pal_list, "open": open_spans}
    blink_grid = None
    if make_blink and pose != "back":
        blink_grid = synthesize_blink_grid(aligned_rgba, eye_rows=eye_rows, eye_cols=eye_cols)
        result["blink"] = build_spans(blink_grid)
    return result, blink_grid


def parse_eye_cols(spec: str):
    if not spec or not spec.strip():
        return None
    parts = [p.strip() for p in spec.split(",") if p.strip()]
    if len(parts) != 2:
        raise ValueError("--eye-cols 需提供左右眼两段列区间，例如 11-15,20-24")
    out = []
    for seg in parts:
        a, b = seg.split("-")
        out.append(list(range(int(a), int(b) + 1)))
    return (out[0], out[1])


def main():
    parser = argparse.ArgumentParser(description="提取 AI 生成的 Q 版像素角色为无损 PNG 与关节 RLE JSON")
    parser.add_argument("input", help="输入原图路径（推荐 1024x1024 网格对齐生图）")
    parser.add_argument("--out-dir", default="valley/assets/characters", help="输出目录")
    parser.add_argument("--name", default="new_companion", help="输出角色文件名前缀")
    parser.add_argument("--grid-pitch", type=float, default=21.3333, help="每个逻辑像素对应的原图像素跨度（默认 1024/48 ≈ 21.3333）")
    parser.add_argument("--target-h", type=int, default=46, help="目标逻辑像素高度（默认 46）")
    parser.add_argument("--bg-tol", type=float, default=34.0, help="外围背景泛洪容差（默认 34.0）")
    parser.add_argument("--pose", choices=["stand", "back", "sit"], default="stand", help="姿态类型")
    parser.add_argument("--has-tail", action="store_true", help="是否启用右侧 part=9 尾巴行波分区")
    parser.add_argument("--eye-rows", default="20,21,22,23", help="眨眼覆盖行索引列表（逗号分隔，如 14,15,16,17,18）")
    parser.add_argument("--eye-cols", default="", help="可选左右眼列区间（如 11-15,20-24）")
    parser.add_argument("--snap-palette", nargs="?", const=DEFAULT_PALETTE_PATH, default=None, help="可选：吸附到主调色板 JSON（默认 valley/assets/palette.json）")
    parser.add_argument("--snap-strength", type=float, default=1.0, help="调色板吸附强度 0..1（默认 1.0）")
    args = parser.parse_args()

    eye_rows = tuple(int(x.strip()) for x in args.eye_rows.split(",") if x.strip())
    eye_cols = parse_eye_cols(args.eye_cols)

    os.makedirs(args.out_dir, exist_ok=True)
    raw = Image.open(args.input)
    sampled = detect_or_sample_grid(raw, args.grid_pitch)
    stripped = strip_exterior_background(sampled, tol=args.bg_tol)
    aligned = crop_and_align_height(stripped, target_h=args.target_h)
    if args.snap_palette:
        aligned = snap_grid_to_master_palette(aligned, args.snap_palette, strength=args.snap_strength)

    out_png = os.path.join(args.out_dir, f"{args.name}.png")
    Image.fromarray(aligned, mode="RGBA").save(out_png)

    rle, blink_grid = encode_rle_sprite(
        aligned,
        pose=args.pose,
        has_tail=args.has_tail,
        make_blink=(args.pose != "back"),
        eye_rows=eye_rows,
        eye_cols=eye_cols,
    )
    if blink_grid is not None:
        blink_png = os.path.join(args.out_dir, f"{args.name}_blink.png")
        Image.fromarray(blink_grid, mode="RGBA").save(blink_png)

    out_json = os.path.join(args.out_dir, f"{args.name}.json")
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(rle, f, ensure_ascii=False, separators=(",", ":"))

    print(f"[OK] 已导出 1:1 透明 PNG: {out_png} ({rle['w']}x{rle['h']}, 调色板 {len(rle['pal'])} 色, RLE 段数 {len(rle['open'])})")
    print(f"[OK] 已导出引擎关节 JSON: {out_json}")


if __name__ == "__main__":
    main()
