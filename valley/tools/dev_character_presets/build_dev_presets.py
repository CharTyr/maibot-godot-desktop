#!/usr/bin/env python3
"""MaiValley Dev Preset Characters Pipeline (5 Nano Banana 13-slot Tier-1 Packs).

Reconstructs jiqimao, claude, chatgpt, qwen, and glm from raw 7-pose green-screen sheets into
isolated dev preset packs under `valley/godot/assets/characters/dev_presets/<id>/` (NOT added
to official shipped `assets/characters/manifest.json` gameplay residents):
  1. Exterior-only flood-fill chroma keying: interior white/silver/cyan pixels enclosed by outlines
     can NEVER be punched into transparent holes.
  2. Linear foreground color unmixing against estimated green backdrop: eliminates muddy grey/green
     JPEG spill halos around hair, horns, wings, and lace rims.
  3. Thin 1-texel outline & ahoge preservation + enclosed micro-pinhole sealing + bright-edge dark
     outline closure (fixes Qwen's side_left white bonnet rim, ChatGPT's wings/ahoge, GLM's mask).
  4. Surgical iris-only heterochromia correction on `jiqimao_side_left` (never stains hair/blush).
  5. Hair-safe curved closed-eyelid blink synthesis (`silhouette_diff_px == 0`, never stamps
     rectangular skin blocks over overlapping bangs).
  6. Full `mai_valley_character_v2` `character.json` per character + `dev_presets/manifest.json`.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import numpy as np
from PIL import Image
from scipy.ndimage import binary_dilation, binary_erosion, label

SCRIPT_DIR = Path(__file__).resolve().parent
RAW_DIR = SCRIPT_DIR / "raw_sheets"
VALLEY_ROOT = SCRIPT_DIR.parent.parent
DEV_PRESETS_DIR = VALLEY_ROOT / "godot" / "assets" / "characters" / "dev_presets"

CHAR_IDS = ["jiqimao", "claude", "chatgpt", "qwen", "glm"]

LASH_COLORS = {
    "jiqimao": (78, 44, 84),
    "claude":  (92, 44, 42),
    "chatgpt": (84, 68, 104),
    "qwen":    (70, 54, 98),
    "glm":     (50, 44, 64),
}

OUTLINE_COLORS = {
    "jiqimao": (56, 40, 74),
    "claude":  (74, 40, 38),
    "chatgpt": (66, 54, 84),
    "qwen":    (46, 42, 74),
    "glm":     (38, 34, 50),
}

# Tight eye-socket boxes (x0, y0, x1, y1, lash_y)
EYE_BOXES = {
    "jiqimao": {
        "front":     [(11, 19, 14, 23, 22), (21, 19, 25, 23, 22)],
        "sit":       [( 9, 19, 12, 23, 22), (19, 19, 23, 23, 22)],
        "diag":      [(16, 19, 20, 23, 22), (26, 19, 29, 23, 22)],
        "diag_left": [( 7, 19, 10, 23, 22), (16, 19, 20, 23, 22)],
        "side":      [(22, 18, 25, 22, 21)],
        "side_left": [( 5, 18,  9, 23, 22)],
    },
    "claude": {
        "front":     [(13, 16, 17, 21, 20), (24, 16, 28, 21, 20)],
        "sit":       [(10, 16, 13, 20, 19), (21, 16, 25, 20, 19)],
        "diag":      [(15, 16, 19, 20, 19), (28, 16, 31, 20, 19)],
        "diag_left": [( 7, 16, 10, 20, 19), (19, 16, 23, 20, 19)],
        "side":      [(23, 15, 26, 19, 18)],
        "side_left": [( 6, 15,  9, 19, 18)],
    },
    "chatgpt": {
        "front":     [(12, 20, 16, 24, 23), (25, 20, 29, 24, 23)],
        "sit":       [(11, 20, 15, 23, 22), (25, 20, 29, 23, 22)],
        "diag":      [(16, 19, 20, 23, 22), (27, 19, 30, 23, 22)],
        "diag_left": [( 8, 19, 11, 23, 22), (18, 19, 22, 23, 22)],
        "side":      [(23, 18, 26, 22, 21)],
        "side_left": [( 7, 18, 10, 22, 21)],
    },
    "qwen": {
        "front":     [(11, 18, 14, 23, 22), (21, 18, 25, 23, 22)],
        "sit":       [( 9, 18, 12, 22, 21), (19, 18, 23, 22, 21)],
        "diag":      [(14, 18, 18, 22, 21), (24, 18, 27, 22, 21)],
        "diag_left": [( 7, 18, 10, 22, 21), (17, 18, 21, 22, 21)],
        "side":      [(23, 17, 26, 21, 20)],
        "side_left": [( 5, 17,  8, 21, 20)],
    },
    "glm": {
        "front":     [(13, 16, 16, 20, 19), (23, 16, 26, 20, 19)],
        "sit":       [(14, 18, 18, 22, 21), (25, 18, 29, 22, 21)],
        "diag":      [(16, 16, 19, 20, 19), (26, 16, 29, 20, 19)],
        "diag_left": [( 9, 16, 12, 20, 19), (19, 16, 22, 20, 19)],
        "side":      [(23, 16, 26, 20, 19)],
        "side_left": [( 5, 16,  8, 20, 19)],
    },
}

CHAR_SPECS = {
    "jiqimao": {
        "name": "极其猫",
        "shortLabel": "极其猫",
        "hasTail": True,
        "hand_side": 1,
        "umbrella_ramp": "roof_lavender",
        "anim": {"idlePhase": 0.45, "tapPhase": 0.9, "blinkOffset": 0.75, "blinkPeriod": 3.7},
        "persona": {
            "fav_roles": ["musical_stage", "window_nature", "rest_seat"],
            "drink": "tea_cup",
            "habits": {"fish": 0.85, "water": 0.55, "forage": 0.75, "gift": 0.9, "gaze": 0.9},
        },
        "vfx": {
            "emoteBurst": ["#8c74f2", "#e482f5", "#ffe275"],
            "slashBurst": ["#5f6ee8", "#8c74f2", "#d782f5", "#ffe275", "#fff6d6"],
            "greetBurst": ["#8c74f2", "#ff94d8", "#ffe275"],
            "wandTip": "rgba(255, 226, 117, 1.0)",
            "ribbonCore": "rgba(255, 248, 224, 1.0)",
            "ribbonPrimary": "rgba(140, 116, 242, 1.0)",
            "ribbonSecondary": "rgba(215, 130, 245, 1.0)",
            "bubbleIcon": "star",
            "bubbleColors": ["rgba(95, 110, 232, 1.0)", "rgba(215, 130, 245, 1.0)"],
        },
    },
    "claude": {
        "name": "Claude",
        "shortLabel": "Claude",
        "hasTail": False,
        "hand_side": -1,
        "umbrella_ramp": "fabric_coral",
        "anim": {"idlePhase": 1.15, "tapPhase": 1.6, "blinkOffset": 1.55, "blinkPeriod": 4.15},
        "persona": {
            "fav_roles": ["study_craft", "culinary_tea", "window_nature"],
            "drink": "book",
            "habits": {"fish": 0.4, "water": 0.8, "forage": 0.65, "gift": 0.85, "gaze": 0.95},
        },
        "vfx": {
            "emoteBurst": ["#e8783e", "#f7efe4", "#b85228"],
            "slashBurst": ["#e8783e", "#ffb878", "#f7efe4", "#c45a2c", "#8f3d22"],
            "greetBurst": ["#f4975c", "#f7efe4", "#d96b38"],
            "wandTip": "rgba(232, 120, 62, 1.0)",
            "ribbonCore": "rgba(255, 249, 238, 1.0)",
            "ribbonPrimary": "rgba(217, 107, 56, 1.0)",
            "ribbonSecondary": "rgba(158, 71, 42, 1.0)",
            "bubbleIcon": "ribbon",
            "bubbleColors": ["rgba(217, 107, 56, 1.0)", "rgba(142, 61, 36, 1.0)", "rgba(247, 235, 216, 1.0)"],
        },
    },
    "chatgpt": {
        "name": "ChatGPT龙娘",
        "shortLabel": "龙娘",
        "hasTail": True,
        "hand_side": 1,
        "umbrella_ramp": "wall_sky",
        "anim": {"idlePhase": 1.9, "tapPhase": 2.1, "blinkOffset": 1.85, "blinkPeriod": 4.3},
        "persona": {
            "fav_roles": ["window_nature", "study_craft", "lighting_tender"],
            "drink": "tea_cup",
            "habits": {"fish": 0.65, "water": 0.7, "forage": 0.6, "gift": 0.8, "gaze": 1.0},
        },
        "vfx": {
            "emoteBurst": ["#c5b8f0", "#8ee2f5", "#ffffff"],
            "slashBurst": ["#b8a8eb", "#82ddf2", "#ffffff", "#9492b0", "#e8e4fc"],
            "greetBurst": ["#c8bcf2", "#85dff5", "#ffffff"],
            "wandTip": "rgba(186, 172, 242, 1.0)",
            "ribbonCore": "rgba(252, 251, 255, 1.0)",
            "ribbonPrimary": "rgba(180, 166, 236, 1.0)",
            "ribbonSecondary": "rgba(136, 224, 244, 1.0)",
            "bubbleIcon": "star",
            "bubbleColors": ["rgba(132, 116, 198, 1.0)", "rgba(148, 224, 245, 1.0)"],
        },
    },
    "qwen": {
        "name": "Qwen千问大小姐",
        "shortLabel": "千问",
        "hasTail": False,
        "hand_side": -1,
        "umbrella_ramp": "roof_lavender",
        "anim": {"idlePhase": 2.1, "tapPhase": 2.8, "blinkOffset": 2.35, "blinkPeriod": 4.05},
        "persona": {
            "fav_roles": ["culinary_tea", "study_craft", "musical_stage"],
            "drink": "tea_cup",
            "habits": {"fish": 0.45, "water": 0.85, "forage": 0.65, "gift": 0.95, "gaze": 0.9},
        },
        "vfx": {
            "emoteBurst": ["#7e85d6", "#8fd1ff", "#f5cf67"],
            "slashBurst": ["#58599e", "#a7b0f5", "#8fd1ff", "#f5cf67", "#fffdf8"],
            "greetBurst": ["#a7b0f5", "#8fd1ff", "#fff1a8"],
            "wandTip": "rgba(167, 176, 245, 1.0)",
            "ribbonCore": "rgba(255, 253, 248, 1.0)",
            "ribbonPrimary": "rgba(126, 133, 214, 1.0)",
            "ribbonSecondary": "rgba(143, 209, 255, 1.0)",
            "bubbleIcon": "ribbon",
            "bubbleColors": ["rgba(126, 133, 214, 1.0)", "rgba(143, 209, 255, 1.0)"],
        },
    },
    "glm": {
        "name": "GLM智谱娘",
        "shortLabel": "智谱娘",
        "hasTail": True,
        "hand_side": -1,
        "umbrella_ramp": "fabric_navy",
        "anim": {"idlePhase": 2.75, "tapPhase": 3.1, "blinkOffset": 2.65, "blinkPeriod": 4.2},
        "persona": {
            "fav_roles": ["study_craft", "rest_seat", "lighting_tender"],
            "drink": "book",
            "habits": {"fish": 0.5, "water": 0.6, "forage": 0.55, "gift": 0.8, "gaze": 0.95},
        },
        "vfx": {
            "emoteBurst": ["#74b7ff", "#eef4ff", "#495d8c"],
            "slashBurst": ["#6bb2ff", "#b8dcff", "#f5f8ff", "#485c8a", "#2d3552"],
            "greetBurst": ["#80c0ff", "#eef4ff", "#5c79ab"],
            "wandTip": "rgba(124, 190, 255, 1.0)",
            "ribbonCore": "rgba(245, 250, 255, 1.0)",
            "ribbonPrimary": "rgba(96, 162, 240, 1.0)",
            "ribbonSecondary": "rgba(72, 92, 138, 1.0)",
            "bubbleIcon": "star",
            "bubbleColors": ["rgba(62, 88, 148, 1.0)", "rgba(136, 196, 255, 1.0)"],
        },
    },
}


def weighted_kmeans_np(pts: np.ndarray, weights: np.ndarray, k: int, iters: int = 30, seed: int = 42) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = len(pts)
    k = min(k, n)
    centers = np.empty((k, 3), dtype=np.float32)
    p0 = weights / np.sum(weights)
    centers[0] = pts[rng.choice(n, p=p0)]
    min_d2 = np.sum((pts - centers[0]) ** 2, axis=1)
    for c_i in range(1, k):
        prob = weights * min_d2
        s = np.sum(prob)
        if s <= 1e-9:
            centers[c_i] = pts[rng.integers(0, n)]
        else:
            centers[c_i] = pts[rng.choice(n, p=prob / s)]
        d2_new = np.sum((pts - centers[c_i]) ** 2, axis=1)
        min_d2 = np.minimum(min_d2, d2_new)

    for _ in range(iters):
        dists = np.sum((pts[:, None, :] - centers[None, :, :]) ** 2, axis=2)
        assign = np.argmin(dists, axis=1)
        for c_i in range(k):
            sel = (assign == c_i)
            if np.any(sel):
                w_sel = weights[sel][:, None]
                centers[c_i] = np.sum(pts[sel] * w_sel, axis=0) / np.sum(w_sel)
    return centers


def extract_7_crops_clean(img_path: Path):
    """Exterior-flood-filled chroma keying + linear green unmixing on high-res 7-pose sheet."""
    im = Image.open(img_path).convert("RGB")
    arr = np.array(im, dtype=np.float32)
    bg = np.median(arr[:40, :40], axis=(0, 1))
    ge = arr[:, :, 1] - np.maximum(arr[:, :, 0], arr[:, :, 2])
    dist_bg = np.sqrt(np.sum((arr - bg) ** 2, axis=2))

    # Candidate green-screen background pixels
    is_green_bg = (ge > 28.0) & (dist_bg < 68.0)
    is_green_bg[-75:, -75:] = True  # bottom-right watermark corner

    # 4-connected flood-fill ONLY from the exterior sheet border!
    # Interior pale/cyan/white pixels enclosed by outlines are NEVER keyed out as background!
    bg_lbl, _ = label(is_green_bg)
    ext_ids = set(np.unique(bg_lbl[0, :])) | set(np.unique(bg_lbl[-1, :])) | set(np.unique(bg_lbl[:, 0])) | set(np.unique(bg_lbl[:, -1]))
    ext_ids.discard(0)
    ext_bg = np.isin(bg_lbl, list(ext_ids))

    # Also allow genuinely large (>250 hi-res px, ~4+ low-res texels) enclosed green holes (e.g. gap between long tail & boots)
    # while keeping all small/medium interior details 100% solid!
    for comp_id in range(1, int(bg_lbl.max()) + 1):
        if comp_id in ext_ids:
            continue
        ys, xs = np.where(bg_lbl == comp_id)
        if len(ys) >= 560:
            # Verify core of enclosed pocket is truly pure chroma green (dist_bg < 24)
            core_d = np.median(dist_bg[ys, xs])
            if core_d < 24.0:
                ext_bg[ys, xs] = True

    fg = ~ext_bg
    # Remove tiny high-res JPEG dust (< 25 hi-res px) without eroding 1-texel ahoges!
    fg_lbl, n_fg = label(fg)
    boxes = []
    for i in range(1, n_fg + 1):
        ys, xs = np.where(fg_lbl == i)
        if len(ys) < 2000:
            continue
        boxes.append((xs.min(), ys.min(), xs.max() + 1, ys.max() + 1, i))

    row1 = sorted([b for b in boxes if (b[1] + b[3]) / 2 < 420], key=lambda b: b[0])
    row2 = sorted([b for b in boxes if (b[1] + b[3]) / 2 >= 420], key=lambda b: b[0])
    assert len(row1) == 4 and len(row2) == 3, f"{img_path.name}: expected 4+3 boxes, got {len(row1)}+{len(row2)}"

    # Linear green unmixing on boundary pixels so JPEG chroma bleed never turns into grey mud!
    # Estimate alpha from green-excess relative to bg green-excess:
    bg_ge = float(bg[1] - max(bg[0], bg[2]))
    est_bg_frac = np.clip((ge - 4.0) / max(10.0, bg_ge - 4.0), 0.0, 0.82)
    need_unmix = fg & (ge > 4.0)
    unmixed = arr.copy()
    alpha_est = 1.0 - est_bg_frac
    for ch in range(3):
        unmixed[:, :, ch] = np.where(
            need_unmix,
            np.clip((arr[:, :, ch] - est_bg_frac * bg[ch]) / np.maximum(0.18, alpha_est), 0.0, 255.0),
            arr[:, :, ch],
        )

    pure_fg = fg & (ge < 14.0) & (dist_bg > 46.0)

    names_r1 = ["front", "diag", "diag_left", "back"]
    names_r2 = ["side", "side_left", "sit"]
    crops = {}
    for name, b in list(zip(names_r1, row1)) + list(zip(names_r2, row2)):
        x0, y0, x1, y1, comp_id = b
        comp_mask = (fg_lbl[y0:y1, x0:x1] == comp_id)
        comp_pure = pure_fg[y0:y1, x0:x1] & comp_mask
        comp_rgb = unmixed[y0:y1, x0:x1]
        crops[name] = (comp_rgb, comp_mask, comp_pure)
    return crops


def downsample_and_clean_46(comp_rgb: np.ndarray, comp_mask: np.ndarray, comp_pure: np.ndarray, outline_rgb: tuple, target_h: int = 46) -> np.ndarray:
    sh, sw = comp_mask.shape
    scale = sh / float(target_h)
    target_w = max(24, min(46, int(round(sw / scale))))
    out = np.zeros((target_h, target_w, 4), dtype=np.uint8)

    for ty in range(target_h):
        sy0 = int(np.floor(ty * sh / float(target_h)))
        sy1 = max(sy0 + 1, min(sh, int(np.ceil((ty + 1) * sh / float(target_h)))))
        cy0 = sy0 + 1 if (sy1 - sy0) >= 4 else sy0
        cy1 = sy1 - 1 if (sy1 - sy0) >= 4 else sy1

        for tx in range(target_w):
            sx0 = int(np.floor(tx * sw / float(target_w)))
            sx1 = max(sx0 + 1, min(sw, int(np.ceil((tx + 1) * sw / float(target_w)))))
            cx0 = sx0 + 1 if (sx1 - sx0) >= 4 else sx0
            cx1 = sx1 - 1 if (sx1 - sx0) >= 4 else sx1

            patch_mask = comp_mask[sy0:sy1, sx0:sx1]
            cov = float(np.mean(patch_mask))
            if cov < 0.24:
                continue
            # Preserve thin 1-texel ahoges & dark outlines at cov >= 0.25, require 0.36 for soft interior edges
            patch_pts = comp_rgb[sy0:sy1, sx0:sx1][patch_mask]
            min_luma = float(np.min(0.299 * patch_pts[:, 0] + 0.587 * patch_pts[:, 1] + 0.114 * patch_pts[:, 2])) if len(patch_pts) else 255.0
            thresh = 0.25 if (ty in (0, target_h - 1) or min_luma < 95.0) else 0.38
            if cov < thresh:
                continue

            pts = comp_rgb[cy0:cy1, cx0:cx1][comp_pure[cy0:cy1, cx0:cx1]]
            if len(pts) == 0:
                pts = comp_rgb[sy0:sy1, sx0:sx1][comp_pure[sy0:sy1, sx0:sx1]]
            if len(pts) == 0:
                pts = patch_pts
            if len(pts) == 0:
                continue

            # If this is a partial-coverage silhouette edge with dark outline pixels, prefer the dark outline medoid
            if cov < 0.74 and len(patch_pts) > 0:
                lumas = 0.299 * patch_pts[:, 0] + 0.587 * patch_pts[:, 1] + 0.114 * patch_pts[:, 2]
                dark_pts = patch_pts[lumas < 118.0]
                if len(dark_pts) >= max(2, int(0.20 * len(patch_pts))):
                    pts = dark_pts
            elif len(pts) >= 4:
                # De-blur super-pixel cell straddling an interior edge: split into 2 modes (dark vs light)
                # and snap to the dominant mode of the tight center core instead of picking a blurry mid-tone!
                p_lums = 0.299 * pts[:, 0] + 0.587 * pts[:, 1] + 0.114 * pts[:, 2]
                if float(np.max(p_lums) - np.min(p_lums)) > 42.0:
                    mid_l = 0.5 * float(np.max(p_lums) + np.min(p_lums))
                    lo_pts = pts[p_lums <= mid_l]
                    hi_pts = pts[p_lums > mid_l]
                    # Preserve crisp 1px dark linework (lashes, mouth, ribbon creases) if dark mode >= 34% of core
                    if len(lo_pts) >= max(2, int(0.34 * len(pts))):
                        pts = lo_pts
                    elif len(hi_pts) > 0:
                        pts = hi_pts

            med = np.median(pts, axis=0)
            d2 = np.sum((pts - med) ** 2, axis=1)
            best = pts[np.argmin(d2)]
            r, g, b = int(round(best[0])), int(round(best[1])), int(round(best[2]))
            # Eliminate any residual enclosed green-screen pixel (e.g. inside 1px ahoge loops)
            if g > max(r, b) + 6:
                g = max(r, b)
            if max(r, g, b) < 24:
                r, g, b = 30, 24, 34
            out[ty, tx] = [r, g, b, 255]

    # Step A: Seal all enclosed 4-connected interior pinholes (<= 6 px) using surrounding dark/shadow medoid!
    alpha = out[:, :, 3] > 0
    pad_bg = np.pad(~alpha, 1, constant_values=True)
    bg_lbl, n_bg = label(pad_bg)
    ext_id = bg_lbl[0, 0]
    for hid in range(1, n_bg + 1):
        if hid == ext_id:
            continue
        hys, hxs = np.where(bg_lbl[1:-1, 1:-1] == hid)
        max_hole_sz = 16 if (len(hys) > 0 and int(np.max(hys)) < 41) else 8
        if len(hys) <= max_hole_sz:
            for hy, hx in zip(hys, hxs):
                nbrs = []
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        ny, nx = hy + dy, hx + dx
                        if 0 <= ny < target_h and 0 <= nx < target_w and out[ny, nx, 3] > 0:
                            nbrs.append(out[ny, nx, :3])
                if nbrs:
                    nbr_arr = np.array(nbrs, dtype=np.float32)
                    # Prefer darker neighbor shade so tucked hair/arm crevices read as clean shadow/outline, never bright blobs
                    lums = 0.299 * nbr_arr[:, 0] + 0.587 * nbr_arr[:, 1] + 0.114 * nbr_arr[:, 2]
                    pick = nbr_arr[np.argsort(lums)[len(lums) // 3]]
                    out[hy, hx] = [int(pick[0]), int(pick[1]), int(pick[2]), 255]

    # Step B: Keep only the main 8-connected character component (removes any stray floating crumbs!)
    alpha = out[:, :, 3] > 0
    fg_lbl, n_fg = label(alpha, structure=np.ones((3, 3)))
    if n_fg > 1:
        sizes = [int(np.sum(fg_lbl == i)) for i in range(1, n_fg + 1)]
        main_id = int(np.argmax(sizes)) + 1
        for i in range(1, n_fg + 1):
            if i != main_id:
                out[fg_lbl == i] = [0, 0, 0, 0]

    # Step C: Strip anti-aliased linear-blend blur cushions between high-contrast pixel neighbors!
    out = strip_antialias_blur_pixels(out, passes=2)

    # Step D: Crisp 1px outer silhouette outline normalization (eliminates mottled grey/washed-out border blur!)
    alpha = out[:, :, 3] > 0
    for ty in range(target_h):
        for tx in range(target_w):
            if not alpha[ty, tx]:
                continue
            touches_ext = (
                ty == 0 or ty == target_h - 1 or tx == 0 or tx == target_w - 1
                or not alpha[ty - 1, tx] or not alpha[ty + 1, tx]
                or not alpha[ty, tx - 1] or not alpha[ty, tx + 1]
            )
            if not touches_ext:
                continue
            r, g, b = int(out[ty, tx, 0]), int(out[ty, tx, 1]), int(out[ty, tx, 2])
            lum = 0.299 * r + 0.587 * g + 0.114 * b
            if lum > 205.0 or lum < 108.0:
                out[ty, tx, :3] = [outline_rgb[0], outline_rgb[1], outline_rgb[2]]

    return out


def strip_antialias_blur_pixels(arr: np.ndarray, passes: int = 2) -> np.ndarray:
    """Snaps 1px anti-aliased linear-blend transition pixels cleanly to their true crisp pixel-art neighbor."""
    res = arr.copy()
    h, w, _ = res.shape
    pairs = [((-1, 0), (1, 0)), ((0, -1), (0, 1)), ((-1, -1), (1, 1)), ((-1, 1), (1, -1))]
    for _ in range(passes):
        src = res.copy()
        alpha = src[:, :, 3] > 0
        for y in range(1, h - 1):
            for x in range(1, w - 1):
                if not alpha[y, x]:
                    continue
                p = src[y, x, :3].astype(np.float32)
                best_snap = None
                best_contrast = 0.0
                for (dy1, dx1), (dy2, dx2) in pairs:
                    if not (alpha[y + dy1, x + dx1] and alpha[y + dy2, x + dx2]):
                        continue
                    a = src[y + dy1, x + dx1, :3].astype(np.float32)
                    b = src[y + dy2, x + dx2, :3].astype(np.float32)
                    ab = b - a
                    ab_len2 = float(np.dot(ab, ab))
                    contrast = float(np.sqrt(ab_len2))
                    if contrast < 52.0:
                        continue
                    t = float(np.dot(p - a, ab)) / ab_len2
                    if 0.18 <= t <= 0.82:
                        proj = a + t * ab
                        perp_err = float(np.sqrt(np.sum((p - proj) ** 2)))
                        if perp_err < 19.0 and contrast > best_contrast:
                            best_contrast = contrast
                            best_snap = a if t < 0.50 else b
                if best_snap is not None:
                    res[y, x, :3] = np.clip(np.round(best_snap), 0, 255).astype(np.uint8)
    return res


def fix_jiqimao_side_left_iris_only(frames: dict):
    """Surgically recolor ONLY the 4x4 left-profile iris on jiqimao_side_left to golden-amber heterochromia."""
    arr = frames["side_left"].copy()
    h, w, _ = arr.shape
    # Eye box on side_left is strictly x=5..9, y=18..22! Never touch y>=23 cheek blush or x>=10 hair locks!
    for y in range(18, 23):
        for x in range(5, min(w, 10)):
            if arr[y, x, 3] == 0:
                continue
            r, g, b = int(arr[y, x, 0]), int(arr[y, x, 1]), int(arr[y, x, 2])
            # Match magenta/purple iris pixels (exclude warm peach skin where r > 225, g > 185 and white glint > 235)
            if r > 225 and g > 185:
                continue
            if (r - g) > 22 and b > (g + 8) and r > 85:
                luma = 0.299 * r + 0.587 * g + 0.114 * b
                if luma < 105:
                    arr[y, x, :3] = [138, 78, 36]
                elif luma < 155:
                    arr[y, x, :3] = [214, 138, 45]
                else:
                    arr[y, x, :3] = [246, 192, 78]
    frames["side_left"] = arr


def clean_tail_off_ground_row(frames: dict):
    """Keep sole row y=45 strictly for boots so ResidentStride auto-rig detection never grabs tails!"""
    for v in ["front", "diag", "diag_left", "back", "side", "side_left"]:
        arr = frames[v].copy()
        h, w, _ = arr.shape
        xs45 = np.where(arr[45, :, 3] > 0)[0]
        if len(xs45) == 0:
            # Ensure standing frame touches y=45 by shifting down 1px if bottom row was 44
            ys_all = np.where(arr[:, :, 3] > 0)[0]
            if len(ys_all) > 0 and ys_all.max() < 45:
                shift = 45 - int(ys_all.max())
                shifted = np.zeros_like(arr)
                shifted[shift:, :] = arr[: h - shift, :]
                arr = shifted
                xs45 = np.where(arr[45, :, 3] > 0)[0]
        if len(xs45) == 0:
            frames[v] = arr
            continue
        spans = []
        s0 = prev = int(xs45[0])
        for x in xs45[1:]:
            xi = int(x)
            if xi == prev + 1:
                prev = xi
            else:
                spans.append((s0, prev))
                s0 = prev = xi
        spans.append((s0, prev))

        if v in ("side", "side_left") and len(spans) >= 2:
            for sx0, sx1 in spans:
                mid = 0.5 * (sx0 + sx1)
                is_tail = (v == "side" and mid < w * 0.38) or (v == "side_left" and mid > w * 0.62)
                if is_tail:
                    arr[45, sx0 : sx1 + 1] = [0, 0, 0, 0]
        elif v not in ("side", "side_left") and len(spans) > 2:
            cx = w * 0.5
            ranked = sorted(spans, key=lambda sp: abs(0.5 * (sp[0] + sp[1]) - cx))
            for sx0, sx1 in ranked[2:]:
                arr[45, sx0 : sx1 + 1] = [0, 0, 0, 0]
        frames[v] = arr


def quantize_character_palette(frames_dict: dict, n_colors: int = 36, min_step: float = 21.0) -> dict:
    """Crisp pixel-art palette quantizer: merges muddy near-duplicate gradient steps (< min_step RGB apart)
    into clean, high-contrast hand-pixelled color ramps (~18-24 crisp swatches per character)."""
    all_px = []
    weights = []
    for arr in frames_dict.values():
        op = arr[arr[:, :, 3] > 0][:, :3].astype(np.float32)
        all_px.append(op)
        mx = np.max(op, axis=1)
        mn = np.min(op, axis=1)
        sat = (mx - mn) / (mx + 1.0)
        weights.append(1.0 + 6.5 * sat)
    pts = np.vstack(all_px)
    w_all = np.concatenate(weights)

    centers_f = weighted_kmeans_np(pts, w_all, k=n_colors, iters=32)
    dists0 = np.sum((pts[:, None, :] - centers_f[None, :, :]) ** 2, axis=2)
    assign0 = np.argmin(dists0, axis=1)
    supports = np.array([float(np.sum(w_all[assign0 == i])) for i in range(len(centers_f))], dtype=np.float32)
    keep = [i for i in range(len(centers_f)) if supports[i] > 0]
    centers_list = [centers_f[i].copy() for i in keep]
    supp_list = [float(supports[i]) for i in keep]

    while len(centers_list) > 14:
        best_pair = None
        best_d = 1e9
        for i in range(len(centers_list)):
            for j in range(i + 1, len(centers_list)):
                d = float(np.sqrt(np.sum((centers_list[i] - centers_list[j]) ** 2)))
                if d < best_d:
                    best_d = d
                    best_pair = (i, j)
        if best_pair is None or best_d >= min_step:
            break
        i, j = best_pair
        if supp_list[i] >= supp_list[j]:
            supp_list[i] += supp_list[j]
            centers_list.pop(j)
            supp_list.pop(j)
        else:
            supp_list[j] += supp_list[i]
            centers_list.pop(i)
            supp_list.pop(i)

    centers = np.clip(np.round(np.array(centers_list)), 0, 255).astype(np.uint8)
    for i in range(len(centers)):
        if int(centers[i, 0]) == 0 and int(centers[i, 1]) == 0 and int(centers[i, 2]) == 0:
            centers[i] = [30, 20, 23]
        elif max(int(centers[i, 0]), int(centers[i, 1]), int(centers[i, 2])) < 22:
            centers[i] = [30, 24, 34]

    out_dict = {}
    for k, arr in frames_dict.items():
        res = arr.copy()
        mask = res[:, :, 3] > 0
        op = res[mask][:, :3].astype(np.float32)
        dists = np.sum((op[:, None, :] - centers[None, :, :].astype(np.float32)) ** 2, axis=2)
        idx = np.argmin(dists, axis=1)
        res[mask, :3] = centers[idx]
        res = strip_antialias_blur_pixels(res, passes=1)
        out_dict[k] = res
    return out_dict


def is_main_face_skin(rgb) -> bool:
    r, g, b = int(rgb[0]), int(rgb[1]), int(rgb[2])
    return r >= 225 and g >= 175 and b >= 158 and r >= g and 10 <= (r - b) <= 85


def find_base_skin_and_shadow(front_arr: np.ndarray) -> tuple[tuple[int, int, int], tuple[int, int, int]]:
    h, w, _ = front_arr.shape
    cx = w // 2
    candidates = []
    for y in range(18, 28):
        for x in range(max(0, cx - 5), min(w, cx + 6)):
            if front_arr[y, x, 3] > 0 and is_main_face_skin(front_arr[y, x, :3]):
                r, g, b = int(front_arr[y, x, 0]), int(front_arr[y, x, 1]), int(front_arr[y, x, 2])
                if r >= 238 and g >= 208 and b >= 188:
                    candidates.append((r, g, b))
    if not candidates:
        base = (254, 232, 218)
    else:
        vals, cnts = np.unique(np.array(candidates), axis=0, return_counts=True)
        b_pick = vals[np.argmax(cnts)]
        base = (int(b_pick[0]), int(b_pick[1]), int(b_pick[2]))
    lid_shade = (max(30, int(base[0] * 0.93)), max(24, int(base[1] * 0.88)), max(24, int(base[2] * 0.87)))
    return base, lid_shade


def sample_hair_colors_above_eyes(arr: np.ndarray, eye_boxes: list) -> np.ndarray:
    """Collect hair colors immediately above the brow/bang line so blink synthesis preserves overlapping bangs!"""
    h, w, _ = arr.shape
    samples = []
    for (x0, y0, x1, _y1, _ly) in eye_boxes:
        for y in range(max(0, y0 - 4), max(0, y0)):
            for x in range(max(0, x0 - 1), min(w, x1 + 2)):
                if arr[y, x, 3] > 0 and not is_main_face_skin(arr[y, x, :3]):
                    samples.append(arr[y, x, :3])
    if not samples:
        return np.empty((0, 3), dtype=np.float32)
    return np.unique(np.array(samples, dtype=np.float32), axis=0)


def synthesize_blink_hair_safe(
    base_arr: np.ndarray,
    cid: str,
    view: str,
    skin_rgb: tuple,
    lid_shade_rgb: tuple,
    lash_rgb: tuple,
) -> np.ndarray:
    """Replaces open eye pixels with a soft shaded eyelid + curved lash arc WITHOUT erasing overlapping bangs!"""
    out = base_arr.copy()
    h, w, _ = out.shape
    boxes = EYE_BOXES[cid][view]
    hair_palette = sample_hair_colors_above_eyes(base_arr, boxes)

    for (x0, y0, x1, y1, ly) in boxes:
        bw = x1 - x0 + 1
        replaced_xs = []
        for y in range(max(0, y0), min(h, y1 + 1)):
            for x in range(max(0, x0), min(w, x1 + 1)):
                if out[y, x, 3] == 0:
                    continue
                px = base_arr[y, x, :3].astype(np.float32)
                # Keep overlapping upper-corner bangs intact ONLY on the very top corner pixels (y == y0 and outer x)
                if len(hair_palette) > 0 and y == y0 and (x == x0 or x == x1):
                    min_hd = float(np.min(np.sqrt(np.sum((hair_palette - px) ** 2, axis=1))))
                    if min_hd < 15.0:
                        continue
                out[y, x, :3] = lid_shade_rgb if y == y0 else skin_rgb
                if y == ly:
                    replaced_xs.append(x)

        # Draw gentle curved closed-eyelid lash (outer corners 1px higher/softer than center arc)
        span_xs = list(range(max(0, x0), min(w, x1 + 1)))
        for idx_x, x in enumerate(span_xs):
            if out[ly, x, 3] == 0:
                continue
            is_end = (bw >= 4 and (idx_x == 0 or idx_x == len(span_xs) - 1))
            ty = max(y0, ly - 1) if is_end else ly
            if out[ty, x, 3] > 0:
                out[ty, x, :3] = lash_rgb

    assert np.all((out[:, :, 3] > 0) == (base_arr[:, :, 3] > 0)), f"Silhouette mismatch on {cid} {view}!"
    return out


def auto_detect_rig_py(arr: np.ndarray, is_side: bool = False) -> list[int]:
    h, w, _ = arr.shape
    xs = np.where(arr[45, :, 3] > 0)[0]
    if len(xs) < 2:
        xs = np.where((arr[45, :, 3] > 0) | (arr[44, :, 3] > 0))[0]
    max_x0 = max(0, w - 5)
    if len(xs) == 0:
        return [max(0, w // 2 - 5), min(max_x0, w // 2 + 1), 41]
    spans = []
    s0 = prev = int(xs[0])
    for x in xs[1:]:
        xi = int(x)
        if xi == prev + 1:
            prev = xi
        else:
            spans.append((s0, prev))
            s0 = prev = xi
    spans.append((s0, prev))
    if len(spans) >= 2:
        a, b = spans[0], spans[1]
        lx = max(0, min(max_x0, int(np.floor((a[0] + a[1]) * 0.5)) - 2))
        rx = max(0, min(max_x0, int(np.ceil((b[0] + b[1]) * 0.5)) - 2))
        if rx <= lx and not is_side:
            rx = min(max_x0, lx + 5)
    else:
        sp = spans[0]
        sw = sp[1] - sp[0] + 1
        mid = 0.5 * (sp[0] + sp[1])
        if is_side and sw <= 5:
            lx = rx = max(0, min(max_x0, int(round(mid)) - 2))
        elif is_side:
            lx = max(0, min(max_x0, sp[0]))
            rx = max(lx, min(max_x0, sp[1] - 4))
        else:
            lx = max(0, min(max_x0, int(round(mid)) - 4))
            rx = max(0, min(max_x0, int(round(mid)) + 1))
    return [int(lx), int(rx), 41]


def main():
    DEV_PRESETS_DIR.mkdir(parents=True, exist_ok=True)
    all_slots = [
        "front", "front_blink", "back", "sit", "sit_blink",
        "side", "side_blink", "side_left", "side_left_blink",
        "diag", "diag_blink", "diag_left", "diag_left_blink",
    ]
    base_views = ["front", "diag", "diag_left", "back", "side", "side_left", "sit"]
    blink_views = ["front", "sit", "side", "side_left", "diag", "diag_left"]

    manifest_entries = []
    rendered_all = {}

    for cid in CHAR_IDS:
        raw_p = RAW_DIR / f"{cid}_7poses.jpg"
        crops = extract_7_crops_clean(raw_p)
        frames = {}
        for v in base_views:
            rgb, msk, pure = crops[v]
            frames[v] = downsample_and_clean_46(rgb, msk, pure, OUTLINE_COLORS[cid], target_h=46)
        if cid == "jiqimao":
            fix_jiqimao_side_left_iris_only(frames)
        clean_tail_off_ground_row(frames)
        q_frames = quantize_character_palette(frames, n_colors=38, min_step=21.0)

        skin_rgb, lid_shade_rgb = find_base_skin_and_shadow(q_frames["front"])
        lash_rgb = LASH_COLORS[cid]

        full_13 = dict(q_frames)
        for bv in blink_views:
            full_13[f"{bv}_blink"] = synthesize_blink_hair_safe(
                q_frames[bv], cid, bv, skin_rgb, lid_shade_rgb, lash_rgb
            )

        char_dir = DEV_PRESETS_DIR / cid
        char_dir.mkdir(parents=True, exist_ok=True)
        for s in all_slots:
            Image.fromarray(full_13[s], "RGBA").save(char_dir / f"{cid}_{s}.png")

        rig = {
            "front": auto_detect_rig_py(full_13["front"], False),
            "back": auto_detect_rig_py(full_13["back"], False),
            "side": auto_detect_rig_py(full_13["side"], True),
            "side_left": auto_detect_rig_py(full_13["side_left"], True),
            "diag": auto_detect_rig_py(full_13["diag"], False),
            "diag_left": auto_detect_rig_py(full_13["diag_left"], False),
        }
        meta = CHAR_SPECS[cid]
        spec = {
            "schema": "mai_valley_character_v2",
            "version": 2,
            "id": cid,
            "name": meta["name"],
            "shortLabel": meta["shortLabel"],
            "tier": 1,
            "gameplayHidden": True,
            "hasTail": meta["hasTail"],
            "hand_side": meta["hand_side"],
            "umbrella_ramp": meta["umbrella_ramp"],
            "anim": meta["anim"],
            "rig": rig,
            "anchors": {
                "hand_front_m": [0.52, 0.78, 0.28],
                "hand_side_m": [0.36, 0.78, 0.22],
                "hand_sit_m": [0.48, 0.24, 0.56],
                "head_top_row": 0,
                "sit_hip_from_bottom_px": 7.0,
            },
            "persona": meta["persona"],
            "vfx": meta["vfx"],
            "assets": {
                "front": f"{cid}_front.png",
                "frontBlink": f"{cid}_front_blink.png",
                "back": f"{cid}_back.png",
                "sit": f"{cid}_sit.png",
                "sitBlink": f"{cid}_sit_blink.png",
                "side": f"{cid}_side.png",
                "sideBlink": f"{cid}_side_blink.png",
                "sideLeft": f"{cid}_side_left.png",
                "sideLeftBlink": f"{cid}_side_left_blink.png",
                "diag": f"{cid}_diag.png",
                "diagBlink": f"{cid}_diag_blink.png",
                "diagLeft": f"{cid}_diag_left.png",
                "diagLeftBlink": f"{cid}_diag_left_blink.png",
            },
        }
        (char_dir / "character.json").write_text(json.dumps(spec, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        manifest_entries.append(spec)
        rendered_all[cid] = full_13

        # Audit interior holes & crumbs
        holes = 0
        crumbs = 0
        for bv in base_views:
            a = full_13[bv][:, :, 3] > 0
            _, n_c = label(a, structure=np.ones((3, 3)))
            crumbs += max(0, n_c - 1)
            p_bg = np.pad(~a, 1, constant_values=True)
            b_l, _ = label(p_bg)
            holes += int(np.sum((b_l != 0) & (b_l != b_l[0, 0])))
        print(f"BUILT {cid:8s} front_size={full_13['front'].shape[1]}x46 interior_holes={holes} crumbs={crumbs} rig_front={rig['front']}")

    dev_manifest = {
        "version": 2,
        "schema": "mai_valley_character_manifest_v2",
        "strictHeightPx": 46,
        "pixelsPerMeter": 16.0,
        "gameplayHidden": True,
        "description": "Development-only Nano Banana preset character packs (excluded from official shipped gameplay roster).",
        "characters": manifest_entries,
    }
    (DEV_PRESETS_DIR / "manifest.json").write_text(json.dumps(dev_manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("Wrote dev preset manifest:", DEV_PRESETS_DIR / "manifest.json")


if __name__ == "__main__":
    main()
