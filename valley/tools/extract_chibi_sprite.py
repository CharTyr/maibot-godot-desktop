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


def detect_or_sample_grid(img_rgba: Image.Image, pitch: float) -> np.ndarray:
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
            out[r, c] = np.median(patch, axis=0).astype(np.uint8)
    return out


def strip_exterior_background(grid_rgba: np.ndarray, tol: float = 34.0) -> np.ndarray:
    """
    从画布四周边框发起 8 邻域 Flood-Fill 泛洪抠底：
    仅剔除与外部背景连通的浅白/纯色底像素，100% 保留角色轮廓内部被深色描边包围的纯白像素
    （如白色短袜、白色围裙、领口、眼白高光等）。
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
    return canvas


def classify_part_id(r: int, c: int, w: int, h: int, pose: str, has_tail: bool) -> int:
    """
    按 1.5 头身 Q 版二头身比例划分 10 个程序化弹簧动画关节分区：
      0: 头部与面部主体 (head)
      1: 顶部帽饰/发箍 (hat — 带 1px 延迟惯性)
      2: 左侧耳发/鬓角 (hair_L)
      3: 右侧耳发/鬓角 (hair_R)
      4: 躯干与裙摆 (torso & skirt)
      5: 左手臂 (arm_L)
      6: 右手臂 (arm_R)
      7: 左脚/左鞋 (leg_L)
      8: 右脚/右鞋 (leg_R)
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
    leg_start = 41 if pose != "sit" else 41
    if r >= leg_start:
        return 7 if c < mid_x else 8
    if c < mid_x - 7:
        return 5
    if c > mid_x + 6:
        return 6
    return 4


def synthesize_blink_grid(aligned_rgba: np.ndarray, eye_rows=(20, 21, 22, 23)) -> np.ndarray:
    """在正面/坐姿眼部区域合成温和闭眼帧（采样眼周肤色覆盖瞳孔高光并在倒数第二行保留弯月睫毛线）。"""
    blink = aligned_rgba.copy()
    h, w, _ = blink.shape
    mid = w // 2
    skin_sample = blink[18, mid, :3]
    lash_sample = np.array([96, 51, 60], dtype=np.uint8)
    left_eye_cols = range(max(0, mid - 7), max(0, mid - 2))
    right_eye_cols = range(min(w, mid + 2), min(w, mid + 7))
    for idx, r in enumerate(eye_rows):
        if r >= h:
            continue
        is_lash_row = (idx == len(eye_rows) - 2)
        for c in list(left_eye_cols) + list(right_eye_cols):
            if blink[r, c, 3] > 128:
                blink[r, c, :3] = lash_sample if is_lash_row else skin_sample
    return blink


def encode_rle_sprite(aligned_rgba: np.ndarray, pose: str = "stand", has_tail: bool = False, make_blink: bool = True):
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
    if make_blink and pose != "back":
        blink_grid = synthesize_blink_grid(aligned_rgba)
        result["blink"] = build_spans(blink_grid)
    return result


def main():
    parser = argparse.ArgumentParser(description="提取 AI 生成的 Q 版像素角色为无损 PNG 与关节 RLE JSON")
    parser.add_argument("input", help="输入原图路径（推荐 1024x1024 网格对齐生图）")
    parser.add_argument("--out-dir", default="assets/characters", help="输出目录")
    parser.add_argument("--name", default="new_companion", help="输出角色文件名前缀")
    parser.add_argument("--grid-pitch", type=float, default=21.3333, help="每个逻辑像素对应的原图像素跨度（默认 1024/48 ≈ 21.3333）")
    parser.add_argument("--target-h", type=int, default=46, help="目标逻辑像素高度（默认 46）")
    parser.add_argument("--bg-tol", type=float, default=34.0, help="外围背景泛洪容差（默认 34.0）")
    parser.add_argument("--pose", choices=["stand", "back", "sit"], default="stand", help="姿态类型")
    parser.add_argument("--has-tail", action="store_true", help="是否启用右侧 part=9 尾巴行波分区")
    args = parser.parse_args()

    os.makedirs(args.out_dir, exist_ok=True)
    raw = Image.open(args.input)
    sampled = detect_or_sample_grid(raw, args.grid_pitch)
    stripped = strip_exterior_background(sampled, tol=args.bg_tol)
    aligned = crop_and_align_height(stripped, target_h=args.target_h)

    out_png = os.path.join(args.out_dir, f"{args.name}.png")
    Image.fromarray(aligned, mode="RGBA").save(out_png)

    rle = encode_rle_sprite(aligned, pose=args.pose, has_tail=args.has_tail, make_blink=(args.pose != "back"))
    out_json = os.path.join(args.out_dir, f"{args.name}.json")
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(rle, f, ensure_ascii=False, separators=(",", ":"))

    print(f"[OK] 已导出 1:1 透明 PNG: {out_png} ({rle['w']}x{rle['h']}, 调色板 {len(rle['pal'])} 色, RLE 段数 {len(rle['open'])})")
    print(f"[OK] 已导出引擎关节 JSON: {out_json}")


if __name__ == "__main__":
    main()
