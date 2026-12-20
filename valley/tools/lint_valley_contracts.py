#!/usr/bin/env python3
"""Mai Valley v3 · Step 2 Unified Mechanical Contract Verifier (M1–M7).

Fast standalone Python 3 (< 1s static, < 5s with --with-godot) mechanical gate
replacing unstructured prose rules with executable checks:
  - M1 (pure_black_floor): Zero opaque #000000 across palette JSONs, asset PNGs,
    shaders (.gdshader / .gdshaderinc), and GDScript Color/#000000 literals.
  - M2 (pixel_viewport_and_font_contract): 1320x828 3x viewport, 442x278 SubViewport
    (440x276 active), 16.0 px/m (17.375m ortho), forward_plus, nearest filter,
    MSAA/SSAA disabled, and binary non-AA pixel font import & FontFile settings.
  - M3 (character_manifest_and_sprites): Static validation of characters/manifest.json
    and all 52+ sprite PNGs (46px height, 24..48px width, y=45 grounding, 0px blink
    silhouette drift, genuine L/R pixel asymmetry, 0 pure-black px, 0 half-alpha fringe).
  - M4 (catalog_capability_rpc_sdk_parity): 4-way cross-check across block_catalog.json,
    builtin_ugc_blueprints.json, capability_defaults.json, palette_lookup.json
    (mount=="wall" -> rotatable==false, valid categories/ramps/capabilities), AND
    bidirectional AST/source parity between valley_agent_rpc_daemon.gd and
    mai_valley_acp_sdk.py (ALL_METHODS, rpc.describe, dispatch arms, wire keys & kwargs).
  - M5 (gdscript_compile_and_uid_gate): .gd.uid / .gdshader.uid sidecar presence &
    uniqueness, project.godot [debug] gdscript/warnings/* enforcement, and headless
    Godot --check-only compilation sweep.
  - M6 (consumer_ui_anti_slop_and_keycaps): User-facing UI literal scan across
    all 14 consumer HUD, modal, owned-decor, command-input, studio, and workbench
    UI scripts banning leaked #uid/inst_uid, user://, res://, mvpm, CAS, raw TCP
    ports, #000000, [Space]/[Y]/[\]/[~]/[M]/[U], · Esc/Tab/空格/滚轮, Shift,
    1.0x/1.4x/1.9x, °, %dF, visible [Key] bracket prefixes, and verifying
    PocketKeyButton._get_minimum_size().
  - M7 (scene_topology_and_budgets): Validation of all 11 scenes_data/*.json,
    builtin_ugc_prefabs.json, and valley_world_topology.gd (valid block IDs, unique
    inst_uids, acyclic valid surface_binding DAG, <=16 windows, <=64 lights, non-void
    bounds, and existing res:// / interior:// portal targets).
"""

from __future__ import annotations

import argparse
import ast
from concurrent.futures import ThreadPoolExecutor
import json
import math
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from typing import Any, Callable, Dict, List, Optional, Sequence, Set, Tuple
import zlib

try:
    from PIL import Image as _PILImage  # type: ignore
except ImportError:
    _PILImage = None

try:
    import numpy as _np  # type: ignore
except ImportError:
    _np = None


# =============================================================================
# PNG RGBA8 Decoder (Pillow/NumPy fast path + zero-dep stdlib fallback)
# =============================================================================
class RgbaBuffer:
    """Lightweight RGBA8 image representation working with or without NumPy/Pillow."""

    def __init__(self, width: int, height: int, raw_rgba: bytes, np_arr: Any = None) -> None:
        self.width = width
        self.height = height
        self.raw = raw_rgba
        self.arr = np_arr  # Optional uint8 ndarray of shape (H, W, 4)


def _paeth_predictor(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _decode_png_stdlib(path: Path) -> RgbaBuffer:
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"Not a valid PNG signature: {path}")
    pos = 8
    width = height = bit_depth = color_type = interlace = 0
    plte = b""
    trns = b""
    idat_chunks: List[bytes] = []
    while pos + 8 <= len(data):
        length, ctype = struct.unpack(">I4s", data[pos : pos + 8])
        chunk = data[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            width, height, bit_depth, color_type, _comp, _filt, interlace = struct.unpack(">IIBBBBB", chunk)
        elif ctype == b"PLTE":
            plte = chunk
        elif ctype == b"tRNS":
            trns = chunk
        elif ctype == b"IDAT":
            idat_chunks.append(chunk)
        elif ctype == b"IEND":
            break
    if bit_depth != 8 or interlace != 0:
        raise ValueError(f"Unsupported PNG format (bit_depth={bit_depth}, interlace={interlace}) in {path}")
    channels_map = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
    if color_type not in channels_map:
        raise ValueError(f"Unsupported PNG color_type={color_type} in {path}")
    bpp = channels_map[color_type]
    stride = width * bpp
    raw_decomp = zlib.decompress(b"".join(idat_chunks))
    expected_len = height * (1 + stride)
    if len(raw_decomp) < expected_len:
        raise ValueError(f"Truncated PNG IDAT stream in {path}")

    prev_row = bytearray(stride)
    out_rgba = bytearray(width * height * 4)
    src_off = 0
    dst_off = 0
    for _y in range(height):
        ftype = raw_decomp[src_off]
        src_off += 1
        cur_row = bytearray(raw_decomp[src_off : src_off + stride])
        src_off += stride
        if ftype == 1:  # Sub
            for i in range(bpp, stride):
                cur_row[i] = (cur_row[i] + cur_row[i - bpp]) & 0xFF
        elif ftype == 2:  # Up
            for i in range(stride):
                cur_row[i] = (cur_row[i] + prev_row[i]) & 0xFF
        elif ftype == 3:  # Average
            for i in range(stride):
                left = cur_row[i - bpp] if i >= bpp else 0
                cur_row[i] = (cur_row[i] + ((left + prev_row[i]) >> 1)) & 0xFF
        elif ftype == 4:  # Paeth
            for i in range(stride):
                left = cur_row[i - bpp] if i >= bpp else 0
                up = prev_row[i]
                up_left = prev_row[i - bpp] if i >= bpp else 0
                cur_row[i] = (cur_row[i] + _paeth_predictor(left, up, up_left)) & 0xFF
        elif ftype != 0:
            raise ValueError(f"Invalid PNG filter {ftype} in {path}")

        if color_type == 6:
            out_rgba[dst_off : dst_off + width * 4] = cur_row
            dst_off += width * 4
        elif color_type == 2:
            for x in range(width):
                out_rgba[dst_off : dst_off + 4] = bytes((cur_row[x * 3], cur_row[x * 3 + 1], cur_row[x * 3 + 2], 255))
                dst_off += 4
        elif color_type == 3:
            for x in range(width):
                idx = cur_row[x]
                r = plte[idx * 3] if idx * 3 + 2 < len(plte) else 0
                g = plte[idx * 3 + 1] if idx * 3 + 2 < len(plte) else 0
                b = plte[idx * 3 + 2] if idx * 3 + 2 < len(plte) else 0
                a = trns[idx] if idx < len(trns) else 255
                out_rgba[dst_off : dst_off + 4] = bytes((r, g, b, a))
                dst_off += 4
        elif color_type == 0:
            trns_g = struct.unpack(">H", trns[:2])[0] & 0xFF if len(trns) >= 2 else -1
            for x in range(width):
                v = cur_row[x]
                out_rgba[dst_off : dst_off + 4] = bytes((v, v, v, 0 if v == trns_g else 255))
                dst_off += 4
        elif color_type == 4:
            for x in range(width):
                v = cur_row[x * 2]
                a = cur_row[x * 2 + 1]
                out_rgba[dst_off : dst_off + 4] = bytes((v, v, v, a))
                dst_off += 4
        prev_row = cur_row

    np_arr = _np.frombuffer(out_rgba, dtype=_np.uint8).reshape((height, width, 4)) if _np is not None else None
    return RgbaBuffer(width, height, bytes(out_rgba), np_arr)


def load_rgba_png(path: Path) -> RgbaBuffer:
    if _PILImage is not None:
        with _PILImage.open(path) as im:
            rgba = im.convert("RGBA")
            w, h = rgba.size
            raw = rgba.tobytes()
            arr = _np.frombuffer(raw, dtype=_np.uint8).reshape((h, w, 4)) if _np is not None else None
            return RgbaBuffer(w, h, raw, arr)
    return _decode_png_stdlib(path)


def count_opaque_pure_black(buf: RgbaBuffer) -> int:
    if buf.arr is not None:
        a = buf.arr
        return int(_np.sum((a[:, :, 0] == 0) & (a[:, :, 1] == 0) & (a[:, :, 2] == 0) & (a[:, :, 3] > 0)))
    raw = buf.raw
    cnt = 0
    for i in range(0, len(raw), 4):
        if raw[i + 3] > 0 and raw[i] == 0 and raw[i + 1] == 0 and raw[i + 2] == 0:
            cnt += 1
    return cnt


# =============================================================================
# Parsing Helpers for GDScript, Shaders, and Godot Configs
# =============================================================================
def strip_gdscript_comment(line: str) -> str:
    """Remove trailing GDScript '#' comment while preserving '#' inside string literals."""
    in_str: Optional[str] = None
    esc = False
    for idx, ch in enumerate(line):
        if in_str is not None:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_str:
                in_str = None
        else:
            if ch in ('"', "'"):
                in_str = ch
            elif ch == "#":
                return line[:idx]
    return line


def strip_c_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    return text


def parse_godot_ini(path: Path) -> Dict[str, Dict[str, str]]:
    sections: Dict[str, Dict[str, str]] = {"": {}}
    cur_sec = ""
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith(";"):
            continue
        if line.startswith("[") and line.endswith("]"):
            cur_sec = line[1:-1].strip()
            sections.setdefault(cur_sec, {})
            continue
        if "=" in line:
            k, v = line.split("=", 1)
            sections.setdefault(cur_sec, {})[k.strip()] = v.strip()
    return sections


def extract_balanced_calls(txt: str, func_names: Sequence[str]) -> List[Tuple[str, int, str]]:
    """Extract (func_name, line_no, raw_arg_str) with balanced parens and comment/string awareness."""
    results: List[Tuple[str, int, str]] = []
    pattern = re.compile(r"(?<![A-Za-z0-9_])(" + "|".join(re.escape(f) for f in func_names) + r")\s*\(")
    for m in pattern.finditer(txt):
        # Skip function declarations (`func _show_toast(...)`)
        line_start = txt.rfind("\n", 0, m.start()) + 1
        prefix = txt[line_start : m.start()].strip()
        if prefix.endswith("func") or prefix.startswith("func ") or prefix.startswith("static func "):
            continue
        # Ensure we weren't matched inside a comment or string on that line
        code_prefix = strip_gdscript_comment(txt[line_start : m.end()])
        if len(code_prefix) < (m.end() - line_start):
            continue
        fname = m.group(1)
        start = m.end()
        depth = 1
        i = start
        in_str: Optional[str] = None
        esc = False
        while i < len(txt) and depth > 0:
            ch = txt[i]
            if in_str is not None:
                if esc:
                    esc = False
                elif ch == "\\":
                    esc = True
                elif ch == in_str:
                    in_str = None
            else:
                if ch in ('"', "'"):
                    in_str = ch
                elif ch == "#":
                    nl = txt.find("\n", i)
                    if nl == -1:
                        i = len(txt)
                        break
                    i = nl + 1
                    continue
                elif ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
            i += 1
        arg_str = txt[start : max(start, i - 1)]
        line_no = txt[: m.start()].count("\n") + 1
        results.append((fname, line_no, arg_str))
    return results


def split_top_level_args(arg_str: str) -> List[str]:
    args: List[str] = []
    cur: List[str] = []
    depth = 0
    in_str: Optional[str] = None
    esc = False
    i = 0
    while i < len(arg_str):
        ch = arg_str[i]
        if in_str is not None:
            cur.append(ch)
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_str:
                in_str = None
        else:
            if ch in ('"', "'"):
                in_str = ch
                cur.append(ch)
            elif ch == "#":
                nl = arg_str.find("\n", i)
                if nl == -1:
                    break
                i = nl + 1
                continue
            elif ch in "([{":
                depth += 1
                cur.append(ch)
            elif ch in ")]}":
                depth -= 1
                cur.append(ch)
            elif ch == "," and depth == 0:
                args.append("".join(cur).strip())
                cur = []
            else:
                cur.append(ch)
        i += 1
    tail = "".join(cur).strip()
    if tail:
        args.append(tail)
    return args


def extract_string_literals(expr: str) -> List[str]:
    out: List[str] = []
    in_str: Optional[str] = None
    esc = False
    buf: List[str] = []
    for ch in expr:
        if in_str is not None:
            if esc:
                buf.append(ch)
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_str:
                out.append("".join(buf))
                buf = []
                in_str = None
            else:
                buf.append(ch)
        else:
            if ch in ('"', "'"):
                in_str = ch
                buf = []
    return out


# =============================================================================
# M1: pure_black_floor
# =============================================================================
def check_m1_pure_black_floor(valley_root: Path) -> List[str]:
    errors: List[str] = []
    godot_dir = valley_root / "godot"

    # 1. Palette JSONs
    palette_files = [
        godot_dir / "assets/palette/palette_lookup.json",
        valley_root / "assets_raw/palette.json",
    ]
    hex_re = re.compile(r"^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$")

    def _scan_json_colors(obj: Any, src_label: str, json_path: str = "$") -> None:
        if isinstance(obj, dict):
            for k, v in obj.items():
                _scan_json_colors(v, src_label, f"{json_path}.{k}")
        elif isinstance(obj, list):
            for idx, v in enumerate(obj):
                _scan_json_colors(v, src_label, f"{json_path}[{idx}]")
        elif isinstance(obj, str):
            s = obj.strip()
            m = hex_re.match(s)
            if m:
                h = m.group(1).lower()
                if len(h) == 3:
                    rgb_zero = h == "000"
                    alpha_pos = True
                elif len(h) == 6:
                    rgb_zero = h == "000000"
                    alpha_pos = True
                else:
                    rgb_zero = h[:6] == "000000"
                    alpha_pos = int(h[6:8], 16) > 0
                if rgb_zero and alpha_pos:
                    errors.append(f"{src_label}:{json_path}: forbidden pure black color '{obj}'")

    for pf in palette_files:
        if not pf.is_file():
            errors.append(f"Missing palette file: {pf}")
            continue
        pdata = json.loads(pf.read_text(encoding="utf-8"))
        _scan_json_colors(pdata, str(pf.relative_to(valley_root)))

    # 2. All PNGs under valley/godot/assets/
    assets_dir = godot_dir / "assets"
    png_files = sorted(assets_dir.rglob("*.png"))
    if not png_files:
        errors.append("No PNG files found under valley/godot/assets/")
    for png in png_files:
        buf = load_rgba_png(png)
        pblack = count_opaque_pure_black(buf)
        if pblack > 0:
            errors.append(
                f"{png.relative_to(valley_root)}: contains {pblack} opaque pure-black (0,0,0,a>0) pixels"
            )

    # 3. Shaders (.gdshader & .gdshaderinc)
    shaders_dir = godot_dir / "shaders"
    shader_files = sorted(list(shaders_dir.glob("*.gdshader")) + list(shaders_dir.glob("*.gdshaderinc")))
    if not shader_files:
        errors.append("No shader files found under valley/godot/shaders/")
    zero_vec3_re = re.compile(r"vec3\s*\(\s*0(?:\.0*)?(?:\s*,\s*0(?:\.0*)?\s*,\s*0(?:\.0*)?)?\s*\)")
    zero_vec4_opaque_re = re.compile(
        r"vec4\s*\(\s*(?:vec3\s*\(\s*0(?:\.0*)?(?:\s*,\s*0(?:\.0*)?\s*,\s*0(?:\.0*)?)?\s*\)|0(?:\.0*)?\s*,\s*0(?:\.0*)?\s*,\s*0(?:\.0*)?)\s*,\s*([0-9.]+)\s*\)"
    )
    floor_vec3_re = re.compile(
        r"max\s*\([^;]*?vec3\s*\(\s*([0-9.]+)\s*,\s*([0-9.]+)\s*,\s*([0-9.]+)\s*\)"
    )

    for sh in shader_files:
        clean_sh = strip_c_comments(sh.read_text(encoding="utf-8"))
        for lno, raw_line in enumerate(clean_sh.splitlines(), 1):
            line = raw_line.strip()
            if not line:
                continue
            if re.match(r"^(?:ALBEDO|COLOR(?:\.rgb)?)\s*=", line):
                # Direct pure-black assignment
                if re.match(
                    r"^(?:ALBEDO|COLOR\.rgb)\s*=\s*vec3\s*\(\s*0(?:\.0*)?(?:\s*,\s*0(?:\.0*)?\s*,\s*0(?:\.0*)?)?\s*\)\s*;",
                    line,
                ):
                    errors.append(f"{sh.relative_to(valley_root)}:{lno}: pure black shader output '{line}'")
                    continue
                mv4 = zero_vec4_opaque_re.search(line)
                if mv4 and line.startswith("COLOR") and float(mv4.group(1)) > 0.0:
                    errors.append(f"{sh.relative_to(valley_root)}:{lno}: pure black vec4 shader output '{line}'")
                    continue
                # Clamp/max to vec3(0.0) without warm dark floor >= (0.04, 0.03, 0.03)
                if zero_vec3_re.search(line) and ("clamp(" in line or "max(" in line):
                    m_fl = floor_vec3_re.search(line)
                    if m_fl is None:
                        errors.append(
                            f"{sh.relative_to(valley_root)}:{lno}: final color clamps to vec3(0.0) without warm dark floor"
                        )
                    else:
                        fr, fg, fb = float(m_fl.group(1)), float(m_fl.group(2)), float(m_fl.group(3))
                        if fr < 0.04 or fg < 0.03 or fb < 0.03:
                            errors.append(
                                f"{sh.relative_to(valley_root)}:{lno}: dark floor vec3({fr},{fg},{fb}) below warm minimum"
                            )

    # Verify subpixel_upscale.gdshader explicitly enforces the warm dark floor
    upscale_sh = shaders_dir / "subpixel_upscale.gdshader"
    if upscale_sh.is_file():
        up_clean = strip_c_comments(upscale_sh.read_text(encoding="utf-8"))
        m_up = floor_vec3_re.search(up_clean)
        if m_up is None:
            errors.append("shaders/subpixel_upscale.gdshader: missing global warm dark floor max(col, vec3(...))")
        else:
            ur, ug, ub = float(m_up.group(1)), float(m_up.group(2)), float(m_up.group(3))
            if ur < 0.045 - 1e-6 or ug < 0.035 - 1e-6 or ub < 0.032 - 1e-6:
                errors.append(
                    f"shaders/subpixel_upscale.gdshader: dark floor ({ur},{ug},{ub}) below (0.045, 0.035, 0.032)"
                )

    # 4. GDScript files in valley/godot/scripts/*.gd
    hex_black_lit_re = re.compile(r"""["']#?000000([0-9a-fA-F]{2})?["']""")
    color_ctor_re = re.compile(r"\b(Color8?)\s*\(([^()]*)\)")

    for gd in sorted((godot_dir / "scripts").rglob("*.gd")):
        rel_gd = str(gd.relative_to(valley_root))
        lines = gd.read_text(encoding="utf-8").splitlines()
        for lno, raw_line in enumerate(lines, 1):
            code = strip_gdscript_comment(raw_line)
            if not code.strip():
                continue
            if re.search(r"\bColor\.BLACK\b", code):
                errors.append(f"{rel_gd}:{lno}: forbidden Color.BLACK")
            for hm in hex_black_lit_re.finditer(code):
                alpha_hex = hm.group(1)
                if alpha_hex is not None and int(alpha_hex, 16) == 0:
                    continue
                errors.append(f"{rel_gd}:{lno}: forbidden opaque pure-black hex literal {hm.group(0)}")
            for cm in color_ctor_re.finditer(code):
                ctor_name = cm.group(1)
                cargs = [a.strip() for a in cm.group(2).split(",") if a.strip()]
                if len(cargs) in (3, 4):
                    try:
                        r_v = float(cargs[0])
                        g_v = float(cargs[1])
                        b_v = float(cargs[2])
                    except ValueError:
                        continue
                    if r_v == 0.0 and g_v == 0.0 and b_v == 0.0:
                        if len(cargs) == 4:
                            a_expr = cargs[3]
                            try:
                                if float(a_expr) == 0.0:
                                    continue  # Allow transparent Color(0, 0, 0, 0)
                            except ValueError:
                                pass
                        # Allow valley_terrain_grid.gd vertex-channel splat/AO attribute masks
                        if gd.name == "valley_terrain_grid.gd" and (
                            "_emit_grass_rect(" in code
                            or "c_grass" in code
                            or "return Color(0.0, 0.0, 0.0, ao)" in code
                            or "st_grass" in code
                        ):
                            continue
                        errors.append(f"{rel_gd}:{lno}: forbidden opaque pure-black {ctor_name}({cm.group(2)})")

    return errors


# =============================================================================
# M2: pixel_viewport_and_font_contract
# =============================================================================
def check_m2_pixel_viewport_and_font_contract(valley_root: Path) -> List[str]:
    errors: List[str] = []
    godot_dir = valley_root / "godot"
    proj_path = godot_dir / "project.godot"
    if not proj_path.is_file():
        return ["Missing valley/godot/project.godot"]

    proj = parse_godot_ini(proj_path)
    disp = proj.get("display", {})
    rend = proj.get("rendering", {})

    if disp.get("window/size/viewport_width") != "1320":
        errors.append(f"project.godot viewport_width={disp.get('window/size/viewport_width')} (expected 1320)")
    if disp.get("window/size/viewport_height") != "828":
        errors.append(f"project.godot viewport_height={disp.get('window/size/viewport_height')} (expected 828)")
    if rend.get("renderer/rendering_method") != '"forward_plus"':
        errors.append(f"project.godot rendering_method={rend.get('renderer/rendering_method')} (expected \"forward_plus\")")
    if rend.get("textures/canvas_textures/default_texture_filter") != "0":
        errors.append(
            f"project.godot default_texture_filter={rend.get('textures/canvas_textures/default_texture_filter')} (expected 0)"
        )
    for aa_key in (
        "anti_aliasing/quality/msaa_2d",
        "anti_aliasing/quality/msaa_3d",
        "anti_aliasing/quality/screen_space_aa",
    ):
        val = rend.get(aa_key, "0")
        if val != "0":
            errors.append(f"project.godot {aa_key}={val} (must be 0 / disabled)")

    # Verify main_valley_v3.gd VP_W=442, VP_H=278, 3x active relation, and 16.0 px/m (17.375m ortho)
    main_gd = godot_dir / "scripts/main_valley_v3.gd"
    if not main_gd.is_file():
        errors.append("Missing valley/godot/scripts/main_valley_v3.gd")
    else:
        m_txt = "\n".join(strip_gdscript_comment(ln) for ln in main_gd.read_text(encoding="utf-8").splitlines())
        mw = re.search(r"\bconst\s+VP_W\s*(?::\s*int)?\s*=\s*(\d+)\b", m_txt)
        mh = re.search(r"\bconst\s+VP_H\s*(?::\s*int)?\s*=\s*(\d+)\b", m_txt)
        if not mw or not mh:
            errors.append("main_valley_v3.gd: missing const VP_W or const VP_H")
        else:
            vp_w, vp_h = int(mw.group(1)), int(mh.group(1))
            if vp_w != 442 or vp_h != 278:
                errors.append(f"main_valley_v3.gd: VP_W={vp_w}, VP_H={vp_h} (expected 442x278)")
            if (vp_w - 2) * 3 != 1320 or (vp_h - 2) * 3 != 828:
                errors.append(f"main_valley_v3.gd: (VP_W-2)*3={(vp_w-2)*3}, (VP_H-2)*3={(vp_h-2)*3} != 1320x828")
        m_ortho = re.search(r"\bbase_ortho_size\s*(?::\s*float)?\s*=\s*([0-9.]+)\b", m_txt)
        if not m_ortho or abs(float(m_ortho.group(1)) - (278.0 / 16.0)) > 1e-5:
            errors.append(
                f"main_valley_v3.gd: base_ortho_size={m_ortho.group(1) if m_ortho else None} (expected 17.375 = 278 / 16.0)"
            )
        if not re.search(r"\*\s*16\.0\b", m_txt):
            errors.append("main_valley_v3.gd: missing 16.0 px/m camera quantization factor")

    # Verify .ttf & .ttf.import binary pixel-font contract
    ttf_files = sorted(godot_dir.rglob("*.ttf"))
    ttf_imports = sorted(godot_dir.rglob("*.ttf.import"))
    if not ttf_files:
        errors.append("No .ttf pixel font found under valley/godot/")
    for ttf in ttf_files:
        imp_p = Path(str(ttf) + ".import")
        if not imp_p.is_file():
            errors.append(f"Missing .ttf.import sidecar for {ttf.relative_to(valley_root)}")
    for imp in ttf_imports:
        cfg = parse_godot_ini(imp).get("params", {})
        rel_imp = str(imp.relative_to(valley_root))
        for k_req, v_req in (
            ("antialiasing", "0"),
            ("subpixel_positioning", "0"),
            ("hinting", "0"),
            ("multichannel_signed_distance_field", "false"),
            ("generate_mipmaps", "false"),
        ):
            if cfg.get(k_req) != v_req:
                errors.append(f"{rel_imp}: {k_req}={cfg.get(k_req)} (expected {v_req})")

    # Verify every GDScript loading a .ttf or constructing FontFile disables AA, subpixel positioning, and hinting
    font_loader_count = 0
    for gd in sorted((godot_dir / "scripts").rglob("*.gd")):
        rel_gd = str(gd.relative_to(valley_root))
        clean_lines = [strip_gdscript_comment(ln) for ln in gd.read_text(encoding="utf-8").splitlines()]
        clean_txt = "\n".join(clean_lines)
        for bad_token in (
            "FONT_ANTIALIASING_GRAY",
            "FONT_ANTIALIASING_LCD",
            "SUBPIXEL_POSITIONING_AUTO",
            "SUBPIXEL_POSITIONING_ONE_HALF",
            "SUBPIXEL_POSITIONING_ONE_QUARTER",
            "HINTING_LIGHT",
            "HINTING_NORMAL",
        ):
            if bad_token in clean_txt:
                errors.append(f"{rel_gd}: forbidden non-pixel font setting {bad_token}")
        if ".ttf" in clean_txt or "FontFile.new(" in clean_txt:
            font_loader_count += 1
            for req_setting in (
                "TextServer.FONT_ANTIALIASING_NONE",
                "TextServer.SUBPIXEL_POSITIONING_DISABLED",
                "TextServer.HINTING_NONE",
            ):
                if req_setting not in clean_txt:
                    errors.append(f"{rel_gd}: loads .ttf / FontFile without setting {req_setting}")
    if font_loader_count == 0:
        errors.append("No FontFile / .ttf loader scripts found in valley/godot/scripts/")

    return errors


# =============================================================================
# M3: character_manifest_and_sprites
# =============================================================================
def _count_asymmetry_vs_mirror(left_buf: RgbaBuffer, right_buf: RgbaBuffer) -> int:
    """Return number of visible pixels differing between left_buf and horizontally flipped right_buf."""
    if left_buf.width != right_buf.width or left_buf.height != right_buf.height:
        return max(left_buf.width, right_buf.width) * left_buf.height
    if left_buf.arr is not None and right_buf.arr is not None:
        r_flip = right_buf.arr[:, ::-1, :]
        l_arr = left_buf.arr
        l_op = l_arr[:, :, 3] >= 128
        r_op = r_flip[:, :, 3] >= 128
        alpha_diff = l_op != r_op
        rgb_diff = _np.any(l_arr[:, :, :3] != r_flip[:, :, :3], axis=2) & (l_op | r_op)
        return int(_np.sum(alpha_diff | rgb_diff))
    w, h = left_buf.width, left_buf.height
    diff = 0
    for y in range(h):
        for x in range(w):
            li = (y * w + x) * 4
            ri = (y * w + (w - 1 - x)) * 4
            la = left_buf.raw[li + 3] >= 128
            ra = right_buf.raw[ri + 3] >= 128
            if la != ra:
                diff += 1
            elif (la or ra) and left_buf.raw[li : li + 3] != right_buf.raw[ri : ri + 3]:
                diff += 1
    return diff


def _count_silhouette_drift(a_buf: RgbaBuffer, b_buf: RgbaBuffer) -> int:
    if a_buf.width != b_buf.width or a_buf.height != b_buf.height:
        return 999999
    if a_buf.arr is not None and b_buf.arr is not None:
        return int(_np.sum((a_buf.arr[:, :, 3] >= 128) != (b_buf.arr[:, :, 3] >= 128)))
    diff = 0
    for i in range(3, len(a_buf.raw), 4):
        if (a_buf.raw[i] >= 128) != (b_buf.raw[i] >= 128):
            diff += 1
    return diff


def check_m3_character_manifest_and_sprites(valley_root: Path) -> List[str]:
    errors: List[str] = []
    godot_dir = valley_root / "godot"
    char_dir = godot_dir / "assets/characters"
    manifest_p = char_dir / "manifest.json"
    palette_p = godot_dir / "assets/palette/palette_lookup.json"

    if not manifest_p.is_file():
        return ["Missing valley/godot/assets/characters/manifest.json"]
    manifest = json.loads(manifest_p.read_text(encoding="utf-8"))
    valid_ramps: Set[str] = set()
    if palette_p.is_file():
        valid_ramps = set(json.loads(palette_p.read_text(encoding="utf-8")).get("ramps", {}).keys())

    if manifest.get("schema") != "mai_valley_character_manifest_v2":
        errors.append(f"characters/manifest.json: unexpected schema={manifest.get('schema')}")
    if manifest.get("strictHeightPx") != 46:
        errors.append(f"characters/manifest.json: strictHeightPx={manifest.get('strictHeightPx')} (expected 46)")
    if float(manifest.get("pixelsPerMeter", 0.0)) != 16.0:
        errors.append(f"characters/manifest.json: pixelsPerMeter={manifest.get('pixelsPerMeter')} (expected 16.0)")

    chars = manifest.get("characters", [])
    if not isinstance(chars, list) or len(chars) < 4:
        errors.append("characters/manifest.json: expected >= 4 built-in character definitions")
        return errors

    required_slots = (
        "front",
        "frontBlink",
        "back",
        "sit",
        "sitBlink",
        "side",
        "sideBlink",
        "sideLeft",
        "sideLeftBlink",
        "diag",
        "diagBlink",
        "diagLeft",
        "diagLeftBlink",
    )
    grounded_slots = {
        "front",
        "frontBlink",
        "back",
        "side",
        "sideBlink",
        "sideLeft",
        "sideLeftBlink",
        "diag",
        "diagBlink",
        "diagLeft",
        "diagLeftBlink",
    }
    blink_pairs = (
        ("front", "frontBlink"),
        ("sit", "sitBlink"),
        ("side", "sideBlink"),
        ("sideLeft", "sideLeftBlink"),
        ("diag", "diagBlink"),
        ("diagLeft", "diagLeftBlink"),
    )
    asym_pairs = (("side", "sideLeft"), ("diag", "diagLeft"))
    valid_roles = {"rest_seat", "musical_stage", "culinary_tea", "study_craft", "lighting_tender", "window_nature"}
    valid_drinks = {"tea_cup", "coffee_cup", "croissant", "book", "paintbrush", "hand_lantern"}

    seen_cids: Set[str] = set()
    for ch in chars:
        cid = str(ch.get("id", ""))
        if not re.match(r"^[a-z0-9_]{1,36}$", cid):
            errors.append(f"characters/manifest.json: invalid character id '{cid}'")
            continue
        if cid in seen_cids:
            errors.append(f"characters/manifest.json: duplicate character id '{cid}'")
        seen_cids.add(cid)

        umb_ramp = str(ch.get("umbrella_ramp", ""))
        if valid_ramps and umb_ramp not in valid_ramps:
            errors.append(f"character '{cid}': invalid umbrella_ramp '{umb_ramp}'")

        persona = ch.get("persona", {})
        for r in persona.get("fav_roles", []):
            if r not in valid_roles:
                errors.append(f"character '{cid}': invalid fav_role '{r}'")
        if persona.get("drink") not in valid_drinks:
            errors.append(f"character '{cid}': invalid persona.drink '{persona.get('drink')}'")

        assets = ch.get("assets", {})
        if not isinstance(assets, dict):
            errors.append(f"character '{cid}': missing assets dict")
            continue

        loaded: Dict[str, RgbaBuffer] = {}
        for slot in required_slots:
            rel_name = assets.get(slot)
            if not isinstance(rel_name, str) or not rel_name or ".." in rel_name or "/" in rel_name or "\\" in rel_name:
                errors.append(f"character '{cid}': missing or unsafe asset filename for slot '{slot}': {rel_name!r}")
                continue
            png_p = char_dir / rel_name
            if not png_p.is_file():
                errors.append(f"character '{cid}': missing sprite file {png_p.relative_to(valley_root)}")
                continue
            if not Path(str(png_p) + ".import").is_file():
                errors.append(f"character '{cid}': missing .png.import for {rel_name}")
            buf = load_rgba_png(png_p)
            loaded[slot] = buf

            if buf.height != 46:
                errors.append(f"character '{cid}' slot '{slot}' ({rel_name}): height={buf.height}px (must be 46px)")
            if not (24 <= buf.width <= 48):
                errors.append(f"character '{cid}' slot '{slot}' ({rel_name}): width={buf.width}px (must be 24..48px)")

            pblack = count_opaque_pure_black(buf)
            if pblack > 0:
                errors.append(f"character '{cid}' slot '{slot}' ({rel_name}): {pblack} pure-black pixels")

            if buf.arr is not None:
                alpha_ch = buf.arr[:, :, 3]
                fringe_px = int(_np.sum((alpha_ch > 38) & (alpha_ch < 217)))
                opaque_mask = alpha_ch >= 128
                opaque_px = int(_np.sum(opaque_mask))
                ys = _np.where(opaque_mask)[0]
                max_y = int(ys.max()) if len(ys) > 0 else -1
                bot_xs = _np.where(opaque_mask[buf.height - 1, :])[0] if buf.height > 0 else []
                bot_cnt = len(bot_xs)
                sole_cx = float(_np.mean(bot_xs + 0.5)) if bot_cnt > 0 else buf.width * 0.5
            else:
                fringe_px = 0
                opaque_px = 0
                max_y = -1
                bot_xs_l: List[int] = []
                for y in range(buf.height):
                    for x in range(buf.width):
                        a_v = buf.raw[(y * buf.width + x) * 4 + 3]
                        if 38 < a_v < 217:
                            fringe_px += 1
                        if a_v >= 128:
                            opaque_px += 1
                            if y > max_y:
                                max_y = y
                            if y == buf.height - 1:
                                bot_xs_l.append(x)
                bot_cnt = len(bot_xs_l)
                sole_cx = (sum(x + 0.5 for x in bot_xs_l) / bot_cnt) if bot_cnt > 0 else buf.width * 0.5

            if opaque_px < 32:
                errors.append(f"character '{cid}' slot '{slot}': only {opaque_px} opaque px (need >= 32)")
            if fringe_px > 0:
                errors.append(
                    f"character '{cid}' slot '{slot}' ({rel_name}): {fringe_px} half-alpha fringe pixels (38 < a < 217)"
                )
            if slot in grounded_slots:
                if max_y != 45 or bot_cnt < 2:
                    errors.append(
                        f"character '{cid}' grounded slot '{slot}': ungrounded bottom row (max_y={max_y}, y45_px={bot_cnt})"
                    )
                if abs(sole_cx - buf.width * 0.5) > 7.5:
                    errors.append(
                        f"character '{cid}' grounded slot '{slot}': sole centroid off-center by {abs(sole_cx - buf.width * 0.5):.1f}px"
                    )

        for base_k, blink_k in blink_pairs:
            if base_k in loaded and blink_k in loaded:
                drift = _count_silhouette_drift(loaded[base_k], loaded[blink_k])
                if drift != 0:
                    errors.append(
                        f"character '{cid}': {blink_k} silhouette drifts from {base_k} by {drift}px (must be 0px)"
                    )

        for right_k, left_k in asym_pairs:
            if right_k in loaded and left_k in loaded:
                asym_diff = _count_asymmetry_vs_mirror(loaded[left_k], loaded[right_k])
                if asym_diff < 16:
                    errors.append(
                        f"character '{cid}': {left_k} lacks genuine L/R asymmetry vs mirror({right_k}) (diff={asym_diff}px)"
                    )

    if manifest.get("defaultActiveId") not in seen_cids:
        errors.append(f"characters/manifest.json: defaultActiveId '{manifest.get('defaultActiveId')}' not in characters")

    return errors


# =============================================================================
# M4: catalog_capability_rpc_sdk_parity
# =============================================================================
# Explicit documented ergonomic / Python-reserved-keyword aliases per RPC method:
# maps MaiValleyClient wrapper kwarg -> corresponding daemon params key(s).
SDK_KWARG_TO_DAEMON_KEY_ALIASES: Dict[str, Dict[str, Set[str]]] = {
    "home.export_bundle": {
        "author_id": {"owner"},
        "home_title": {"owner"},
        "owner_name": {"owner"},
        "title": {"owner"},
    },
    "nav.find_path": {
        "start": {"from"},
        "goal": {"to"},
    },
    "world.query_spatial": {
        "from_pos": {"from"},
        "to_pos": {"to"},
        "radius": {"radius_m"},
    },
    "world.emit_custom_event": {
        "topic": {"event_name"},
    },
    "scene.switch": {
        "scene_index": {"scene_idx"},
    },
    "room.paint_floor_zone": {
        "theme_id": {"theme"},
    },
    "room.paint_wall_zone": {
        "theme_id": {"theme"},
    },
    "room.mount_window": {
        "offset_along_wall": {"offset"},
        "window_block_id": {"window_id"},
    },
    "building.spawn": {
        "spec": {
            "id",
            "pos",
            "rot_y",
            "width_m",
            "depth_m",
            "floors",
            "floor_height_m",
            "plinth_height_m",
            "roof_type",
            "roof_height_m",
            "theme",
            "jetty_2f",
            "wing_mode",
            "has_exterior_stair",
            "recessed_porch",
        },
    },
    "building.update_spec": {
        "spec_patch": {"spec"},
    },
    "asset.invoke_action": {
        "inst_uid": {"target_uid"},
    },
    "asset.add_link": {
        "link_id": {"id"},
    },
    "resident.navigate_to": {
        "target": {"target_pos"},
    },
    "vfx.spawn_transient": {
        "vfx_id": {"id"},
    },
}

# Daemon backward-compat wire-key aliases where another primary key is canonical
DAEMON_OPTIONAL_WIRE_ALIASES: Dict[str, Dict[str, str]] = {
    "asset.spawn": {
        "portal_to": "id",
        "custom_remap": "id",
        "custom_capabilities": "id",
        "state": "id",
        "attached_bldg": "id",
        "attached_face": "id",
        "_suppress_omni_lights": "id",
    },
    "asset.place_on_surface": {"id": "block_id"},
    "building.update_spec": {"building_id": "id"},
    "blueprint.get": {"id": "block_id"},
    "blueprint.preview_thumbnail": {"id": "block_id"},
}


def _validate_capability_profile(cap_d: Any, ctx_label: str, errors: List[str]) -> None:
    if not isinstance(cap_d, dict):
        errors.append(f"{ctx_label}: capability profile must be a dict")
        return
    if not isinstance(cap_d.get("tags", []), list):
        errors.append(f"{ctx_label}: capability 'tags' must be a list")
    if not isinstance(cap_d.get("state", {}), dict):
        errors.append(f"{ctx_label}: capability 'state' must be a dict")
    if not isinstance(cap_d.get("emitted_signals", []), list):
        errors.append(f"{ctx_label}: capability 'emitted_signals' must be a list")
    actions = cap_d.get("actions", [])
    if not isinstance(actions, list):
        errors.append(f"{ctx_label}: capability 'actions' must be a list")
    else:
        for ai, act in enumerate(actions):
            if not isinstance(act, dict) or not act.get("id") or not isinstance(act.get("mutates", {}), dict):
                errors.append(f"{ctx_label}: invalid action[{ai}] schema in capability profile")


def _extract_top_level_wire_keys(fn_node: ast.FunctionDef) -> Tuple[Set[str], bool]:
    """Extract top-level wire payload keys passed to self.call(method, payload)."""
    wire_keys: Set[str] = set()
    merges_arbitrary_dict = False
    payload_var_names: Set[str] = set()

    # Locate self.call("<rpc_method>", <arg1>)
    for node in ast.walk(fn_node):
        if (
            isinstance(node, ast.Call)
            and isinstance(node.func, ast.Attribute)
            and node.func.attr == "call"
            and isinstance(node.func.value, ast.Name)
            and node.func.value.id == "self"
        ):
            if len(node.args) >= 2:
                arg1 = node.args[1]
                if isinstance(arg1, ast.Dict):
                    for k in arg1.keys:
                        if isinstance(k, ast.Constant) and isinstance(k.value, str):
                            wire_keys.add(k.value)
                        elif k is None:
                            merges_arbitrary_dict = True
                elif isinstance(arg1, ast.Name):
                    payload_var_names.add(arg1.id)
                elif isinstance(arg1, ast.BoolOp):
                    for val in arg1.values:
                        if isinstance(val, ast.Dict):
                            for k in val.keys:
                                if isinstance(k, ast.Constant) and isinstance(k.value, str):
                                    wire_keys.add(k.value)

    if payload_var_names:
        for stmt in ast.walk(fn_node):
            # payload: Dict[str, Any] = {...} or payload = {...} or payload = dict(spec)
            target_name: Optional[str] = None
            rhs: Optional[ast.AST] = None
            if isinstance(stmt, ast.AnnAssign) and isinstance(stmt.target, ast.Name):
                target_name = stmt.target.id
                rhs = stmt.value
            elif isinstance(stmt, ast.Assign) and len(stmt.targets) == 1:
                t0 = stmt.targets[0]
                if isinstance(t0, ast.Name):
                    target_name = t0.id
                    rhs = stmt.value
                elif (
                    isinstance(t0, ast.Subscript)
                    and isinstance(t0.value, ast.Name)
                    and t0.value.id in payload_var_names
                ):
                    sl = t0.slice
                    if isinstance(sl, ast.Constant) and isinstance(sl.value, str):
                        wire_keys.add(sl.value)
            if target_name in payload_var_names and rhs is not None:
                if isinstance(rhs, ast.Dict):
                    for k in rhs.keys:
                        if isinstance(k, ast.Constant) and isinstance(k.value, str):
                            wire_keys.add(k.value)
                        elif k is None:
                            merges_arbitrary_dict = True
                elif (
                    isinstance(rhs, ast.Call)
                    and isinstance(rhs.func, ast.Name)
                    and rhs.func.id == "dict"
                    and rhs.args
                ):
                    merges_arbitrary_dict = True

    return wire_keys, merges_arbitrary_dict


def check_m4_catalog_capability_rpc_sdk_parity(valley_root: Path) -> List[str]:
    errors: List[str] = []
    godot_dir = valley_root / "godot"

    cat_p = godot_dir / "assets/catalog/block_catalog.json"
    cap_p = godot_dir / "assets/catalog/capability_defaults.json"
    pal_p = godot_dir / "assets/palette/palette_lookup.json"
    bp_p = godot_dir / "assets/ugc_blueprints/builtin_ugc_blueprints.json"

    for p in (cat_p, cap_p, pal_p, bp_p):
        if not p.is_file():
            errors.append(f"Missing required catalog/schema file: {p.relative_to(valley_root)}")
    if errors:
        return errors

    cat = json.loads(cat_p.read_text(encoding="utf-8"))
    cap = json.loads(cap_p.read_text(encoding="utf-8"))
    pal = json.loads(pal_p.read_text(encoding="utf-8"))
    bp = json.loads(bp_p.read_text(encoding="utf-8"))

    if float(cat.get("pixels_per_meter", 0.0)) != 16.0:
        errors.append(f"block_catalog.json: pixels_per_meter={cat.get('pixels_per_meter')} (expected 16.0)")

    ramps_dict = pal.get("ramps", {})
    if not isinstance(ramps_dict, dict) or len(ramps_dict) != 39:
        errors.append(f"palette_lookup.json: expected 39 ramps, got {len(ramps_dict) if isinstance(ramps_dict, dict) else 0}")
    valid_ramps: Set[str] = set()
    for r_name, r_entry in ramps_dict.items():
        valid_ramps.add(r_name)
        stops = r_entry.get("colors") if isinstance(r_entry, dict) else r_entry
        if not isinstance(stops, list) or len(stops) != 5:
            errors.append(f"palette_lookup.json: ramp '{r_name}' must have 5 stepped hex colors")

    valid_categories = {str(c.get("id", "")) for c in cat.get("categories", []) if isinstance(c, dict)} | {
        "ugc_procedural"
    }
    valid_mounts = {"ground", "surface", "wall"}

    static_blocks: Dict[str, Any] = cat.get("blocks", {})
    bp_list: List[Dict[str, Any]] = bp.get("blueprints", [])
    all_items: Dict[str, Dict[str, Any]] = {}

    def _audit_block_or_bp(bid: str, meta: Dict[str, Any], origin: str) -> None:
        if not re.match(r"^[a-z0-9_]+$", bid):
            errors.append(f"{origin}: invalid block id '{bid}'")
        if str(meta.get("category", "")) not in valid_categories:
            errors.append(f"{origin} '{bid}': unknown category '{meta.get('category')}'")
        mnt = str(meta.get("mount", "ground"))
        if mnt not in valid_mounts:
            errors.append(f"{origin} '{bid}': invalid mount '{mnt}'")
        if mnt == "wall" and "rotatable" in meta and meta.get("rotatable") is not False:
            errors.append(f"{origin} '{bid}': mount=='wall' requires rotatable==false, got {meta.get('rotatable')!r}")

        for ur in meta.get("used_ramps", []):
            if ur not in valid_ramps:
                errors.append(f"{origin} '{bid}': unknown used_ramp '{ur}'")
        variants = meta.get("variants", {})
        if isinstance(variants, dict):
            for vname, vmap in variants.items():
                if not isinstance(vmap, dict):
                    errors.append(f"{origin} '{bid}': variant '{vname}' must be a dict")
                    continue
                for src_r, dst_r in vmap.items():
                    if src_r not in valid_ramps or dst_r not in valid_ramps:
                        errors.append(f"{origin} '{bid}' variant '{vname}': invalid ramp remap {src_r!r}->{dst_r!r}")
        params_d = meta.get("params", {})
        if isinstance(params_d, dict):
            for pk, pv in params_d.items():
                if (pk.endswith("_ramp") or pk in ("stripe_a", "stripe_b")) and isinstance(pv, str):
                    if pv not in valid_ramps:
                        errors.append(f"{origin} '{bid}' params.{pk}: unknown palette ramp '{pv}'")
        for pi, part in enumerate(meta.get("parts", [])):
            if isinstance(part, dict) and isinstance(part.get("ramp"), str):
                pr = part["ramp"]
                if not pr.startswith("$") and pr not in valid_ramps:
                    errors.append(f"{origin} '{bid}' parts[{pi}]: unknown palette ramp '{pr}'")
        if "capabilities" in meta:
            _validate_capability_profile(meta["capabilities"], f"{origin} '{bid}'.capabilities", errors)

    for bid, bmeta in static_blocks.items():
        if not isinstance(bmeta, dict):
            errors.append(f"block_catalog.json: '{bid}' entry is not a dict")
            continue
        if bmeta.get("id") != bid:
            errors.append(f"block_catalog.json: key '{bid}' != inner id '{bmeta.get('id')}'")
        all_items[bid] = bmeta
        _audit_block_or_bp(bid, bmeta, "block_catalog.json")

    for bitem in bp_list:
        bid = str(bitem.get("id", ""))
        if bid in all_items:
            errors.append(f"builtin_ugc_blueprints.json: duplicate/colliding block id '{bid}'")
        all_items[bid] = bitem
        _audit_block_or_bp(bid, bitem, "builtin_ugc_blueprints.json")

    # Verify valley_catalog.gd enforces wall-mounted blocks as non-rotatable
    cat_gd_p = godot_dir / "scripts/valley_catalog.gd"
    if cat_gd_p.is_file():
        cat_gd_txt = cat_gd_p.read_text(encoding="utf-8")
        m_rot = re.search(r"func is_rotatable_block\([^\)]*\).*?(?=\nfunc |\Z)", cat_gd_txt, re.S)
        if not m_rot or "is_wall_mounted" not in m_rot.group(0):
            errors.append("scripts/valley_catalog.gd: is_rotatable_block must enforce is_wall_mounted -> false")

    # Validate capability_defaults.json
    _validate_capability_profile(cap.get("fallback_rule"), "capability_defaults.json:fallback_rule", errors)
    rules = cap.get("archetype_rules", [])
    if not isinstance(rules, list) or not rules:
        errors.append("capability_defaults.json: missing archetype_rules list")
    else:
        seen_match_ids: Set[str] = set()
        for ri, rule in enumerate(rules):
            _validate_capability_profile(rule, f"capability_defaults.json:archetype_rules[{ri}]", errors)
            mids = rule.get("match_ids", []) if isinstance(rule, dict) else []
            if not isinstance(mids, list) or not mids:
                errors.append(f"capability_defaults.json:archetype_rules[{ri}] has empty match_ids")
            for mid in mids:
                if mid not in all_items:
                    errors.append(
                        f"capability_defaults.json:archetype_rules[{ri}] references unknown block id '{mid}'"
                    )
                if mid in seen_match_ids:
                    errors.append(f"capability_defaults.json: duplicate match_id '{mid}' across rules")
                seen_match_ids.add(mid)

    # Parse valley_agent_rpc_daemon.gd <-> mai_valley_acp_sdk.py
    daemon_p = godot_dir / "scripts/valley_agent_rpc_daemon.gd"
    sdk_p = valley_root / "tools/mai_valley_acp_sdk.py"
    if not daemon_p.is_file() or not sdk_p.is_file():
        errors.append("Missing valley_agent_rpc_daemon.gd or mai_valley_acp_sdk.py")
        return errors

    daemon_txt = "\n".join(
        strip_gdscript_comment(ln) for ln in daemon_p.read_text(encoding="utf-8").splitlines()
    )
    m_exec = re.search(r"func _execute_method\([^\)]*\).*?(?=\nfunc |\Z)", daemon_txt, re.S)
    if not m_exec:
        errors.append("valley_agent_rpc_daemon.gd: could not locate func _execute_method")
        return errors
    exec_body = m_exec.group(0)

    arm_matches = list(
        re.finditer(
            r'^\t\t"([a-z0-9_]+\.[a-z0-9_]+)"\s*:\s*\n(.*?)(?=^\t\t"[a-z0-9_]+\.[a-z0-9_]+"|\n\treturn \{"_rpc_error"|\Z)',
            exec_body,
            re.M | re.S,
        )
    )
    dispatch_arms: Dict[str, str] = {}
    for am in arm_matches:
        mname = am.group(1)
        if mname in dispatch_arms:
            errors.append(f"valley_agent_rpc_daemon.gd: duplicate match arm '{mname}'")
        dispatch_arms[mname] = am.group(2)

    if "rpc.describe" not in dispatch_arms:
        errors.append("valley_agent_rpc_daemon.gd: missing 'rpc.describe' match arm")
        return errors

    m_methods_arr = re.search(r'"methods"\s*:\s*\[(.*?)\]', dispatch_arms["rpc.describe"], re.S)
    if not m_methods_arr:
        errors.append("valley_agent_rpc_daemon.gd: rpc.describe missing 'methods' array")
        return errors
    describe_methods = re.findall(r'"([a-z0-9_]+\.[a-z0-9_]+)"', m_methods_arr.group(1))
    if len(describe_methods) != len(set(describe_methods)):
        errors.append("valley_agent_rpc_daemon.gd: duplicate method name in rpc.describe")

    desc_set = set(describe_methods)
    disp_set = set(dispatch_arms.keys())
    if desc_set != disp_set:
        errors.append(
            f"Daemon rpc.describe vs _execute_method mismatch: only_describe={sorted(desc_set - disp_set)}, "
            f"only_dispatch={sorted(disp_set - desc_set)}"
        )

    # Read delegated helpers for params pass-through arms
    delegated_bodies: Dict[str, str] = {}
    for rpc_m, rel_file, fn_name in (
        ("asset.patch_capabilities", "scripts/valley_capability_bus.gd", "apply_agent_functional_patch"),
        ("nature.set_mode", "scripts/valley_nature.gd", "apply_rpc_mode"),
        ("asset.spawn", "scripts/valley_scene_loader.gd", "spawn_block_from_entry"),
    ):
        hp = godot_dir / rel_file
        if hp.is_file():
            htxt = "\n".join(strip_gdscript_comment(ln) for ln in hp.read_text(encoding="utf-8").splitlines())
            hm = re.search(rf"func {fn_name}\([^\)]*\).*?(?=\nfunc |\Z)", htxt, re.S)
            if hm:
                delegated_bodies[rpc_m] = hm.group(0)

    # Parse MaiValleyClient AST
    sdk_tree = ast.parse(sdk_p.read_text(encoding="utf-8"), filename=str(sdk_p))
    client_cls = next(
        (n for n in sdk_tree.body if isinstance(n, ast.ClassDef) and n.name == "MaiValleyClient"),
        None,
    )
    if client_cls is None:
        errors.append("mai_valley_acp_sdk.py: missing class MaiValleyClient")
        return errors

    all_methods_list: Optional[List[str]] = None
    sdk_funcs: Dict[str, ast.FunctionDef] = {}
    for item in client_cls.body:
        if isinstance(item, ast.FunctionDef):
            sdk_funcs[item.name] = item
        elif isinstance(item, (ast.Assign, ast.AnnAssign)):
            t = item.targets[0] if isinstance(item, ast.Assign) else item.target
            val = item.value
            if isinstance(t, ast.Name) and t.id == "ALL_METHODS" and isinstance(val, (ast.Tuple, ast.List)):
                all_methods_list = [
                    elt.value for elt in val.elts if isinstance(elt, ast.Constant) and isinstance(elt.value, str)
                ]

    if not all_methods_list:
        errors.append("mai_valley_acp_sdk.py: missing MaiValleyClient.ALL_METHODS tuple")
        return errors
    if len(all_methods_list) != len(set(all_methods_list)):
        errors.append("mai_valley_acp_sdk.py: duplicate entries in MaiValleyClient.ALL_METHODS")

    sdk_set = set(all_methods_list)
    if sdk_set != desc_set:
        errors.append(
            f"RPC method set mismatch (Daemon={len(desc_set)}, SDK={len(sdk_set)}): "
            f"daemon_only={sorted(desc_set - sdk_set)}, sdk_only={sorted(sdk_set - desc_set)}"
        )

    dict_builtin_attrs = {"get", "has", "duplicate", "is_empty", "keys", "values", "size", "erase", "merged"}

    for mname in sorted(desc_set & sdk_set):
        wrapper_name = (
            "ping" if mname == "rpc.ping" else ("describe" if mname == "rpc.describe" else mname.replace(".", "_"))
        )
        fn_node = sdk_funcs.get(wrapper_name)
        if fn_node is None:
            errors.append(f"mai_valley_acp_sdk.py: missing wrapper method '{wrapper_name}' for RPC '{mname}'")
            continue

        # Verify wrapper calls self.call("<mname>", ...)
        called_rpc_names: Set[str] = set()
        for node in ast.walk(fn_node):
            if (
                isinstance(node, ast.Call)
                and isinstance(node.func, ast.Attribute)
                and node.func.attr == "call"
                and node.args
                and isinstance(node.args[0], ast.Constant)
                and isinstance(node.args[0].value, str)
            ):
                called_rpc_names.add(node.args[0].value)
        if mname not in called_rpc_names:
            errors.append(
                f"mai_valley_acp_sdk.py:{wrapper_name}: does not invoke self.call({mname!r}, ...) (found {sorted(called_rpc_names)})"
            )

        # Extract daemon accepted parameter keys
        dbody = dispatch_arms[mname] + "\n" + delegated_bodies.get(mname, "")
        daemon_keys: Set[str] = set(re.findall(r'\b(?:params|patch|entry|spawn_entry)\.(?:get|has)\(\s*"([^"]+)"', dbody))
        daemon_keys |= set(re.findall(r'\b(?:params|patch|entry|spawn_entry)\[\s*"([^"]+)"\s*\]', dbody))
        daemon_keys |= (
            set(re.findall(r"\bparams\.([A-Za-z_][A-Za-z0-9_]*)\b", dbody)) - dict_builtin_attrs
        )
        if mname == "asset.spawn":
            daemon_keys.discard("surface_binding")  # Explicitly erased in daemon line 850

        wire_keys, merges_arbitrary_dict = _extract_top_level_wire_keys(fn_node)
        sdk_kwargs = [a.arg for a in fn_node.args.args if a.arg != "self"] + [
            a.arg for a in fn_node.args.kwonlyargs
        ]
        if fn_node.args.vararg is not None or fn_node.args.kwarg is not None:
            errors.append(f"mai_valley_acp_sdk.py:{wrapper_name}: untyped *args/**kwargs forbidden in RPC wrapper")

        # 1. Every wire key sent by SDK must be read by daemon
        unknown_wire = wire_keys - daemon_keys
        if unknown_wire:
            errors.append(
                f"RPC parity '{mname}' ({wrapper_name}): SDK sends wire keys {sorted(unknown_wire)} not read by daemon (daemon reads {sorted(daemon_keys)})"
            )

        # 2. Every primary daemon key must be sendable by SDK
        if not merges_arbitrary_dict:
            opt_aliases = DAEMON_OPTIONAL_WIRE_ALIASES.get(mname, {})
            missing_in_sdk: List[str] = []
            for dk in sorted(daemon_keys):
                if dk in wire_keys:
                    continue
                canonical = opt_aliases.get(dk)
                if canonical and canonical in wire_keys:
                    continue
                missing_in_sdk.append(dk)
            if missing_in_sdk:
                errors.append(
                    f"RPC parity '{mname}' ({wrapper_name}): daemon reads keys {missing_in_sdk} not exposed in SDK wire payload"
                )

        # 3. Every SDK method kwarg must match a daemon key or an audited alias for this method, AND be used in body
        body_loaded_names = {
            n.id
            for stmt in fn_node.body
            for n in ast.walk(stmt)
            if isinstance(n, ast.Name) and isinstance(n.ctx, ast.Load)
        }
        method_aliases = SDK_KWARG_TO_DAEMON_KEY_ALIASES.get(mname, {})
        for kw in sdk_kwargs:
            if kw not in body_loaded_names:
                errors.append(f"RPC parity '{mname}' ({wrapper_name}): SDK parameter '{kw}' is unused in method body")
            if kw in daemon_keys:
                continue
            mapped_dkeys = method_aliases.get(kw)
            if mapped_dkeys and (mapped_dkeys <= daemon_keys):
                continue
            errors.append(
                f"RPC parity '{mname}' ({wrapper_name}): SDK kwarg '{kw}' mismatches daemon params {sorted(daemon_keys)}"
            )

    # M4b: Resident Gateway + Isle Verb & UGC Ramp Whitelist Parity (Opus M4 gate!)
    rgw_base_p = godot_dir / "scripts/valley_resident_gateway.gd"
    rgw_isle_p = godot_dir / "scripts/isle/agents/isle_resident_gateway.gd"
    rsdk_p = valley_root / "tools/mai_valley_resident_sdk.py"
    rmcp_p = valley_root / "tools/mai_valley_mcp.py"
    ugc_val_p = godot_dir / "scripts/isle/agents/isle_ugc_validator.gd"
    ugc_decl_p = valley_root / "godot" / "scripts" / "ugc_declarative_v2.gd"
    for req_label, req_p in (
        ("valley_resident_gateway.gd", rgw_base_p),
        ("isle_resident_gateway.gd", rgw_isle_p),
        ("mai_valley_resident_sdk.py", rsdk_p),
        ("isle_ugc_validator.gd", ugc_val_p),
        ("ugc_declarative_v2.gd", ugc_decl_p),
    ):
        if not req_p.is_file():
            errors.append(f"M4b resident_verb_parity: required contract file missing ({req_label})")

    if rgw_base_p.is_file() and rgw_isle_p.is_file() and rsdk_p.is_file():
        def _parse_gd_string_array(txt: str, const_name: str) -> Set[str]:
            m = re.search(rf"const\s+{const_name}\s*(?::\s*(?:PackedStringArray|Array\[String\]))?\s*=\s*\[(.*?)\]", txt, re.S)
            if not m:
                return set()
            return set(re.findall(r'"([a-z0-9_]+)"', m.group(1)))

        base_verbs = _parse_gd_string_array(rgw_base_p.read_text(encoding="utf-8"), "ALLOWED_VERBS")
        rgw_isle_txt = rgw_isle_p.read_text(encoding="utf-8")
        isle_verbs = _parse_gd_string_array(rgw_isle_txt, "ISLE_VERBS")
        if not base_verbs:
            errors.append("M4b resident_verb_parity: failed to parse ALLOWED_VERBS from valley_resident_gateway.gd")
        if not isle_verbs:
            errors.append("M4b resident_verb_parity: failed to parse ISLE_VERBS from isle_resident_gateway.gd")
        server_verbs = base_verbs | isle_verbs
        rsdk_txt = rsdk_p.read_text(encoding="utf-8")
        sdk_verbs = set(re.findall(r'self\.action_submit\(\s*"([a-z0-9_]+)"', rsdk_txt))
        extra_sdk = sorted(sdk_verbs - server_verbs)
        if extra_sdk:
            errors.append(f"M4b resident_verb_parity: SDK calls unknown server verbs {extra_sdk}")
        missing_isle = sorted(isle_verbs - sdk_verbs)
        if missing_isle:
            errors.append(f"M4b resident_verb_parity: ISLE_VERBS missing typed SDK helpers {missing_isle}")
        # Verify MaiValleyResidentClient.ALL_METHODS matches every RPC literal passed to self.call("...")
        m_all_m = re.search(r"ALL_METHODS\s*(?::[^=]+)?=\s*\((.*?)\)", rsdk_txt, re.S)
        declared_rpc_methods = set(re.findall(r'"([a-z0-9_.]+)"', m_all_m.group(1))) if m_all_m else set()
        called_rpc_methods = set(re.findall(r'self\.call\(\s*"([a-z0-9_.]+)"', rsdk_txt))
        if declared_rpc_methods != called_rpc_methods:
            errors.append(
                f"M4b resident_verb_parity: MaiValleyResidentClient.ALL_METHODS mismatch "
                f"(missing={sorted(called_rpc_methods - declared_rpc_methods)}, "
                f"unused={sorted(declared_rpc_methods - called_rpc_methods)})"
            )
        # Verify mai_valley_mcp.py exposes 100% of live manager_only ISLE_VERBS (excluding legacy ACNH-only donate_project)
        if not rmcp_p.is_file():
            errors.append("M4b resident_verb_parity: required contract file missing (mai_valley_mcp.py)")
        else:
            rmcp_txt = rmcp_p.read_text(encoding="utf-8")
            mcp_verbs: Set[str] = set()
            for tup_name in ("SHARED_VERBS", "HERO", "MANAGER"):
                m_tup = re.search(rf"^{tup_name}\s*=\s*\((.*?)\)", rmcp_txt, re.M | re.S)
                if m_tup:
                    mcp_verbs |= set(re.findall(r'"([a-z0-9_]+)"', m_tup.group(1)))
            unknown_mcp = sorted(mcp_verbs - server_verbs)
            if unknown_mcp:
                errors.append(f"M4b resident_verb_parity: mai_valley_mcp.py exposes unknown server verbs {unknown_mcp}")
            mcp_legacy_only = {"donate_project"}
            missing_mcp = sorted((isle_verbs - mcp_legacy_only) - mcp_verbs)
            if missing_mcp:
                errors.append(f"M4b resident_verb_parity: mai_valley_mcp.py missing live ISLE_VERBS {missing_mcp}")
        # Verify every declared ISLE_VERB has an actual `match verb:` dispatch arm at exact arm indentation!
        m_exec = re.search(r"func\s+_execute_resident_verb\b.*?(?=\nfunc\s+|\Z)", rgw_isle_txt, re.S)
        if not m_exec:
            errors.append("M4b resident_verb_parity: isle_resident_gateway.gd missing _execute_resident_verb")
        else:
            exec_lines = [strip_gdscript_comment(ln) for ln in m_exec.group(0).splitlines()]
            dispatched: Set[str] = set()
            match_indent = -1
            arm_indent = -1
            for ln in exec_lines:
                if not ln.strip():
                    continue
                ind = len(ln) - len(ln.lstrip("\t "))
                if match_indent < 0:
                    if re.match(r"^\s+match\s+verb\s*:\s*$", ln):
                        match_indent = ind
                    continue
                if ind <= match_indent:
                    break
                if arm_indent < 0:
                    arm_indent = ind
                if ind == arm_indent:
                    arm_m = re.match(r'^\s+((?:"[a-z0-9_]+"\s*,\s*)*"[a-z0-9_]+")\s*:\s*$', ln)
                    if arm_m:
                        for v_arm in re.findall(r'"([a-z0-9_]+)"', arm_m.group(1)):
                            dispatched.add(v_arm)
            missing_dispatch = sorted(isle_verbs - dispatched)
            if missing_dispatch:
                errors.append(f"M4b resident_verb_parity: ISLE_VERBS missing _execute_resident_verb dispatch branch {missing_dispatch}")
    if ugc_val_p.is_file():
        ugc_val_txt = ugc_val_p.read_text(encoding="utf-8")
        m_rmp = re.search(r"const\s+UGC_RAMP_WHITELIST\s*(?::\s*(?:PackedStringArray|Array\[String\]))?\s*=\s*\[(.*?)\]", ugc_val_txt, re.S)
        if not m_rmp:
            errors.append("M4b resident_verb_parity: failed to parse UGC_RAMP_WHITELIST from isle_ugc_validator.gd")
        else:
            wl_ramps = set(re.findall(r'"([a-z0-9_]+)"', m_rmp.group(1)))
            bad_wl = sorted(wl_ramps - valid_ramps)
            if bad_wl:
                errors.append(f"M4b resident_verb_parity: UGC_RAMP_WHITELIST contains unknown palette ramps {bad_wl}")
            forbidden_wl = sorted(r for r in wl_ramps if r == "outline" or "black" in r or "outline" in r)
            if forbidden_wl:
                errors.append(f"M4b resident_verb_parity: UGC_RAMP_WHITELIST contains forbidden dark/outline ramps {forbidden_wl}")
        # Auto-verify EVERY renderer-consumed *_ramp key in ugc_declarative_v2.gd is validated by AUX_RAMP_KEYS!
        if ugc_decl_p.is_file():
            m_aux = re.search(r"const\s+AUX_RAMP_KEYS\s*(?::\s*(?:PackedStringArray|Array\[String\]))?\s*=\s*\[(.*?)\]", ugc_val_txt, re.S)
            if not m_aux:
                errors.append("M4b resident_verb_parity: failed to parse AUX_RAMP_KEYS from isle_ugc_validator.gd")
            else:
                aux_keys = set(re.findall(r'"([a-z0-9_]+)"', m_aux.group(1)))
                decl_txt = ugc_decl_p.read_text(encoding="utf-8")
                renderer_ramp_keys = set(re.findall(r'\.get\(\s*"([a-z0-9_]*ramp)"', decl_txt)) | set(re.findall(r'\[\s*"([a-z0-9_]*ramp)"\s*\]', decl_txt))
                missing_aux = sorted(k for k in renderer_ramp_keys if k not in aux_keys)
                if missing_aux:
                    errors.append(f"M4b resident_verb_parity: ugc_declarative_v2 ramp keys missing from AUX_RAMP_KEYS {missing_aux}")

    return errors


# =============================================================================
# M5: gdscript_compile_and_uid_gate
# =============================================================================
def check_m5_gdscript_compile_and_uid_gate(valley_root: Path, run_godot: bool) -> List[str]:
    errors: List[str] = []
    godot_dir = valley_root / "godot"

    # 1. Verify .uid sidecars for every .gd in scripts/ (and tools/) and .gdshader* in shaders/
    seen_uids: Dict[str, str] = {}
    for sub, exts in (
        ("scripts", {".gd"}),
        ("tools", {".gd"}),
        ("shaders", {".gdshader", ".gdshaderinc"}),
    ):
        sub_dir = godot_dir / sub
        for f in sorted(sub_dir.rglob("*")):
            if f.is_file() and f.suffix in exts:
                uid_p = Path(str(f) + ".uid")
                rel_f = str(f.relative_to(valley_root))
                if not uid_p.is_file():
                    errors.append(f"Missing .uid sidecar for {rel_f} (expected {uid_p.name})")
                    continue
                uid_val = uid_p.read_text(encoding="utf-8").strip()
                if not uid_val.startswith("uid://") or len(uid_val) <= len("uid://"):
                    errors.append(f"Invalid .uid content in {uid_p.relative_to(valley_root)}: {uid_val!r}")
                elif uid_val in seen_uids:
                    errors.append(
                        f"Duplicate UID {uid_val} shared by {rel_f} and {seen_uids[uid_val]}"
                    )
                else:
                    seen_uids[uid_val] = rel_f

    # 2. Verify [debug] gdscript/warnings/* rules in valley/godot/project.godot
    proj_p = godot_dir / "project.godot"
    proj = parse_godot_ini(proj_p)
    dbg = proj.get("debug", {})
    if dbg.get("gdscript/warnings/enable") != "true":
        errors.append("project.godot [debug]: missing gdscript/warnings/enable=true")
    required_min_levels = {
        "gdscript/warnings/unassigned_variable": 2,
        "gdscript/warnings/unreachable_code": 2,
        "gdscript/warnings/standalone_expression": 2,
        "gdscript/warnings/incompatible_ternary": 1,
    }
    for wk, min_lvl in required_min_levels.items():
        raw_v = dbg.get(wk)
        if raw_v is None or not raw_v.isdigit() or int(raw_v) < min_lvl:
            errors.append(f"project.godot [debug]: {wk}={raw_v!r} (expected >= {min_lvl})")

    # 3. Optional / default headless Godot --check-only compilation sweep
    if run_godot:
        godot_bin = (
            os.environ.get("GODOT_BIN")
            or shutil.which("godot")
            or shutil.which("godot4")
        )
        if not godot_bin:
            errors.append("--with-godot requested, but 'godot' binary was not found in PATH or GODOT_BIN")
            return errors

        entry_scripts: List[str] = [
            "res://scripts/main_valley_v3.gd",
            "res://tools/character_validator.gd",
            "res://tools/audit_r21_meshes.gd",
            "res://tools/bubble_probe.gd",
        ]
        # Also include any modified/untracked .gd scripts under valley/godot/
        try:
            gs = subprocess.run(
                ["git", "status", "--porcelain", "--", str(godot_dir)],
                cwd=str(valley_root.parent),
                capture_output=True,
                text=True,
                timeout=3,
            )
            if gs.returncode == 0:
                for ln in gs.stdout.splitlines():
                    cand = ln[3:].strip().split(" -> ")[-1].strip('"')
                    if cand.endswith(".gd") and "valley/godot/" in cand:
                        sub_rel = cand.split("valley/godot/", 1)[1]
                        res_p = "res://" + sub_rel
                        if (godot_dir / sub_rel).is_file() and res_p not in entry_scripts:
                            entry_scripts.append(res_p)
        except (OSError, subprocess.SubprocessError):
            pass

        bad_markers = (
            "Parse Error:",
            "Compile Error:",
            "SCRIPT ERROR:",
            "GDScript::reload",
            "Failed to load script",
            "SCRIPT WARNING:",
            "WARNING:",
        )

        with tempfile.TemporaryDirectory(prefix="mai_valley_lint_godot_") as tmp_home:
            env = dict(os.environ)
            env["HOME"] = tmp_home
            env["XDG_DATA_HOME"] = os.path.join(tmp_home, "data")
            env["XDG_CONFIG_HOME"] = os.path.join(tmp_home, "cfg")
            env["XDG_CACHE_HOME"] = os.path.join(tmp_home, "cache")

            def _compile_one(res_script: str) -> Optional[str]:
                proc = subprocess.run(
                    [
                        godot_bin,
                        "--headless",
                        "--audio-driver",
                        "Dummy",
                        "--path",
                        str(godot_dir),
                        "--check-only",
                        "-s",
                        res_script,
                    ],
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=20,
                )
                combined = (proc.stdout + "\n" + proc.stderr).strip()
                matched_err = [ln.strip() for ln in combined.splitlines() if any(m in ln for m in bad_markers)]
                if proc.returncode != 0 or matched_err:
                    detail = "; ".join(matched_err[:4]) if matched_err else combined[-300:]
                    return f"Godot --check-only failed on {res_script} (rc={proc.returncode}): {detail}"
                return None

            with ThreadPoolExecutor(max_workers=min(4, len(entry_scripts))) as pool:
                for res_err in pool.map(_compile_one, entry_scripts):
                    if res_err:
                        errors.append(res_err)

    # 3. Opus M5 Gate A: Every IsleKernel registered module MUST be covered by v1 baseline or registered IsleSave migrations!
    kernel_p = godot_dir / "scripts/isle/core/isle_kernel.gd"
    save_p = godot_dir / "scripts/isle/core/isle_save.gd"
    if kernel_p.is_file() and save_p.is_file():
        k_txt = kernel_p.read_text(encoding="utf-8")
        s_txt = save_p.read_text(encoding="utf-8")
        reg_mods = set(re.findall(r'session\.register_module\s*\(\s*"([a-z0-9_]+)"', k_txt))
        v1_mods = {"tile_map", "clock", "wallet", "stamina", "pockets", "trees", "nook_miles", "onboarding"}
        mig_mods: Set[str] = set()
        # Strictly scope module discovery inside actual `register_migration(N, func(...) -> Dictionary: ...)` blocks!
        for m_blk in re.finditer(r"register_migration\s*\(\s*\d+\s*,\s*func\b.*?(?=\n\tregister_migration\s*\(|\nfunc\s+|\Z)", s_txt, re.S):
            blk_lines = [ln for ln in m_blk.group(0).splitlines() if not ln.lstrip().startswith("#")]
            blk_code = "\n".join(blk_lines)
            if "mods[" not in blk_code and "out[\"modules\"]" not in blk_code:
                continue
            for m_arr in re.finditer(r"for\s+k\s+in\s+\[([^\]]+)\]", blk_code):
                for lit in re.findall(r'"([a-z0-9_]+)"', m_arr.group(1)):
                    mig_mods.add(lit)
            for m_dir in re.finditer(r'mods\s*\[\s*"([a-z0-9_]+)"\s*\]\s*=', blk_code):
                mig_mods.add(m_dir.group(1))
        uncovered = sorted(reg_mods - (v1_mods | mig_mods))
        if uncovered:
            errors.append(
                f"isle_save.gd: IsleKernel registers module(s) {uncovered} missing from v1 baseline & register_migration() chain (would lock legacy saves read-only!)"
            )

    # 4. Opus M5 Gate B: Zero-Nintendo-Naming scan on M5+ new scripts & data JSONs (token-boundary aware across underscores)!
    nintendo_ban_re = re.compile(
        r"(?<![a-z0-9])(mabel|sable|labelle|saharah|flick|gulliver|celeste|pascal|able_sisters|kicks|leif|redd|brewster|blathers|isabelle|timmy|tommy|orville|wilbur|tom_nook|kk_slider|jack|franklin|jingle|zipper|pave)(?![a-z0-9])",
        re.I,
    )
    m5_plus_paths = [
        "scripts/isle/world/isle_weather.gd",
        "scripts/isle/world/isle_sea_field.gd",
        "scripts/isle/player/isle_swim_state.gd",
        "scripts/isle/player/isle_swim_motor.gd",
        "scripts/isle/player/isle_closet.gd",
        "scripts/isle/facilities/isle_building_sites.gd",
        "scripts/isle/facilities/isle_tailor.gd",
        "scripts/isle/activities/isle_designs.gd",
        "scripts/isle/activities/isle_diving.gd",
        "scripts/isle/facilities/isle_visitor_scheduler.gd",
        "scripts/isle/facilities/isle_visitors.gd",
        "scripts/isle/meta/isle_starlight.gd",
        "scripts/isle/ui/isle_tailor_modal.gd",
        "scripts/isle/ui/isle_design_modal.gd",
        "scripts/isle/ui/isle_visitor_modal.gd",
        "assets/isle_data/critters_sea.json",
        "assets/isle_data/clothing_m5.json",
        "assets/isle_data/visitors.json",
        "scripts/isle/meta/isle_island_eval.gd",
        "scripts/isle/facilities/isle_concert.gd",
        "scripts/isle/meta/isle_home_eval.gd",
        "scripts/isle/ui/isle_concert_modal.gd",
        "assets/isle_data/m6_eval_concert.json",
        "scripts/isle/activities/isle_terraforming.gd",
        "scripts/isle/activities/isle_flower_genetics.gd",
        "scripts/isle/activities/isle_farming.gd",
        "scripts/isle/activities/isle_gyroids.gd",
        "scripts/isle/facilities/isle_cafe.gd",
        "scripts/isle/ui/isle_terraforming_bar.gd",
        "scripts/isle/ui/isle_cafe_modal.gd",
        "assets/isle_data/m7_flora_farm_cafe.json",
        "scripts/isle/facilities/isle_seasonal_events.gd",
        "scripts/isle/ui/isle_event_modal.gd",
        "scripts/isle/world/isle_critter_sprite_forge.gd",
        "assets/isle_data/m8_seasonal_events.json",
        "shaders/fireworks_sky.gdshader",
        "tools/isle_m8_soak_events_check.gd",
        "tools/isle_m8_render_showcase.gd",
        "scripts/isle/ui/isle_outdoor_decor_ui.gd",
        "scripts/isle/ui/isle_photo_album_modal.gd",
        "scripts/isle/ui/isle_settings_modal.gd",
        "tools/isle_m9_heritage_polish_check.gd",
        "tools/isle_m9_render_showcase.gd",
    ]
    for rel_m5 in m5_plus_paths:
        fp_m5 = godot_dir / rel_m5
        if not fp_m5.is_file():
            errors.append(f"godot/{rel_m5}: M5+ Gate B managed file is missing!")
            continue
        for lno, raw_ln in enumerate(fp_m5.read_text(encoding="utf-8").splitlines(), 1):
            m_nin = nintendo_ban_re.search(raw_ln)
            if m_nin:
                errors.append(f"godot/{rel_m5}:{lno}: forbidden Nintendo name '{m_nin.group(0)}' in M5+ original asset/code")

    # 5. Zero ACNH-exclusive currency term ("\u94c3\u94b1" -> "G") across ALL isle scripts & isle_data JSONs!
    acnh_currency_term = "\u94c3\u94b1"
    for scan_sub in ("scripts/isle", "assets/isle_data"):
        scan_root = godot_dir / scan_sub
        if scan_root.is_dir():
            for p_cand in sorted(scan_root.rglob("*")):
                if p_cand.is_file() and p_cand.suffix in (".gd", ".json"):
                    for lno, raw_ln in enumerate(p_cand.read_text(encoding="utf-8").splitlines(), 1):
                        if acnh_currency_term in raw_ln:
                            errors.append(f"godot/{p_cand.relative_to(godot_dir)}:{lno}: forbidden ACNH currency term '{acnh_currency_term}' (must use 'G')")

    return errors


# =============================================================================
# M6: consumer_ui_anti_slop_and_keycaps
# =============================================================================
FORBIDDEN_UI_PATTERNS: Tuple[Tuple[str, re.Pattern[str]], ...] = (
    ("leaked #uid / inst_uid", re.compile(r"(?:\binst_uid\b|#[a-zA-Z_][a-zA-Z0-9_]*)")),
    ("engine path user:// or res://", re.compile(r"\b(?:user|res)://")),
    ("internal mesh format mvpm", re.compile(r"\bmvpm(?:_v\d+)?\b", re.I)),
    ("internal CAS / sha256 jargon", re.compile(r"(?:\bCAS\b|sha256:)")),
    ("raw TCP port / loopback endpoint", re.compile(r"(?:\b19770\b|\b19780\b|\b127\.0\.0\.1\b|\blocalhost:\d+)")),
    ("pure black hex #000000", re.compile(r"#000000")),
    ("explicit bracketed keycap", re.compile(r"\[(?:Space|Y|\\|~|M|U)\]", re.I)),
    ("numeric camera zoom multiplier", re.compile(r"\b(?:1\.0x|1\.4x|1\.9x)\b")),
    ("ACNH-exclusive currency term (use G)", re.compile("\\u94c3\\u94b1")),
)
FORBIDDEN_CONSUMER_ONLY_UI_PATTERNS: Tuple[Tuple[str, re.Pattern[str]], ...] = (
    ("keycap hint suffix (· Esc/Tab/空格/滚轮)", re.compile(r"·\s*(?:Esc|Tab|空格|滚轮)")),
    ("Shift modifier jargon", re.compile(r"\bShift\b")),
    ("angle degree symbol (°)", re.compile(r"°")),
    ("floor abbreviation (%dF)", re.compile(r"%dF")),
)
WORKBENCH_DEV_ONLY_FUNCS: Set[str] = {
    "_build_dev_ui",
    "update_solar_badge",
    "_rebuild_context_pill",
    "_refresh_status_text",
    "format_acnh_8dir_badge",
}
VISIBLE_BRACKET_KEY_RE = re.compile(r"^\s*\[[^\]]{1,12}\]")


def _map_gdscript_enclosing_funcs(lines: Sequence[str]) -> Dict[int, str]:
    out: Dict[int, str] = {}
    cur = "<top>"
    for idx, raw in enumerate(lines, 1):
        code = strip_gdscript_comment(raw).strip()
        mf = re.match(r"^(?:static\s+)?func\s+([A-Za-z0-9_]+)", code)
        if mf:
            cur = mf.group(1)
        out[idx] = cur
    return out


def _audit_ui_string(
    val: str,
    rel_file: str,
    line_no: int,
    ctx: str,
    forbid_bracket_prefix: bool,
    errors: List[str],
    *,
    strict_consumer: bool = True,
) -> None:
    for label, pat in FORBIDDEN_UI_PATTERNS:
        if pat.search(val):
            errors.append(f"{rel_file}:{line_no} ({ctx}): forbidden {label} in UI literal {val!r}")
    if strict_consumer:
        for label, pat in FORBIDDEN_CONSUMER_ONLY_UI_PATTERNS:
            if pat.search(val):
                errors.append(f"{rel_file}:{line_no} ({ctx}): forbidden {label} in consumer UI literal {val!r}")
    if forbid_bracket_prefix and VISIBLE_BRACKET_KEY_RE.search(val):
        errors.append(f"{rel_file}:{line_no} ({ctx}): forbidden visible [Key] bracket prefix in {val!r}")


def check_m6_consumer_ui_anti_slop_and_keycaps(valley_root: Path) -> List[str]:
    errors: List[str] = []
    scripts_dir = valley_root / "godot/scripts"

    # 1. Verify PocketKeyButton overrides func _get_minimum_size() -> Vector2
    theme_p = scripts_dir / "valley_pocket_ui_theme.gd"
    if not theme_p.is_file():
        return ["Missing valley/godot/scripts/valley_pocket_ui_theme.gd"]
    theme_txt = theme_p.read_text(encoding="utf-8")
    m_pkb = re.search(r"class\s+PocketKeyButton\s+extends\s+Button\s*:(.*?)(?=\nclass\s+|\nstatic func\s+|\Z)", theme_txt, re.S)
    if not m_pkb:
        errors.append("valley_pocket_ui_theme.gd: missing class PocketKeyButton extends Button")
    else:
        pkb_body = "\n".join(strip_gdscript_comment(ln) for ln in m_pkb.group(1).splitlines())
        if not re.search(r"\bfunc\s+_get_minimum_size\s*\(\s*\)\s*->\s*Vector2\s*:", pkb_body):
            errors.append("valley_pocket_ui_theme.gd: PocketKeyButton must override 'func _get_minimum_size() -> Vector2'")
        elif "custom_minimum_size" not in pkb_body:
            errors.append("valley_pocket_ui_theme.gd: PocketKeyButton._get_minimum_size() must preserve custom_minimum_size")

    # 2. Scan user-facing UI literals across all 14 consumer HUD, modal & Workbench UI files
    ui_targets = [
        "valley_context_menu.gd",
        "valley_shop_modal.gd",
        "valley_encyclopedia_modal.gd",
        "valley_settings_modal.gd",
        "valley_owned_decor.gd",
        "valley_backpack_grid_view.gd",
        "valley_character_studio.gd",
        "valley_command_input.gd",
        "valley_pocket_hud.gd",
        "valley_pocket_hud_views.gd",
        "valley_pocket_ui_theme.gd",
        "workbench_ui_base.gd",
        "workbench_history_controller.gd",
        "workbench_indoor_decor_controller.gd",
    ]
    isle_ui_dir = scripts_dir / "isle" / "ui"
    if isle_ui_dir.is_dir():
        for igd in sorted(isle_ui_dir.rglob("*.gd")):
            ui_targets.append(str(igd.relative_to(scripts_dir)))

    for fn in ui_targets:
        fp = scripts_dir / fn
        if not fp.is_file():
            errors.append(f"Missing UI script: scripts/{fn}")
            continue
        rel_f = f"godot/scripts/{fn}"
        txt = fp.read_text(encoding="utf-8")
        lines = txt.splitlines()
        func_by_line = _map_gdscript_enclosing_funcs(lines)

        def _is_strict_consumer(line_num: int) -> bool:
            if fn == "workbench_ui_base.gd" and func_by_line.get(line_num, "") in WORKBENCH_DEV_ONLY_FUNCS:
                return False
            return True

        # Scan balanced UI text helper calls (including Millennium canvas draw helpers!)
        calls = extract_balanced_calls(
            txt,
            (
                "PocketKeyButton.new",
                "make_label",
                "_make_label",
                "_show_toast",
                "_set_toast_direct",
                "show_toast",
                "_make_bag_action_btn",
                "_add_pill_btn",
                "M.draw_text",
                "M.draw_badge_pill",
                "M.draw_icon_keycap",
                "M.draw_module_header",
            ),
        )
        # Also audit ALL player-visible string literals inside isle/ui/*.gd (including const/var tables!) with full _audit_ui_string rules!
        if fn.startswith("isle/ui/"):
            banned_rx = re.compile(r"(\b(?:19780|127\.0\.0\.1|localhost|Lloid|Nook|JSON-RPC|TODO|FIXME)\b|#000000|\bsha256:)", re.I)
            for l_idx, raw_ln in enumerate(lines, 1):
                code_ln = strip_gdscript_comment(raw_ln)
                if re.match(r"^\s*(class_name|extends|signal)\b", code_ln) or "preload(" in code_ln:
                    continue
                for lit in extract_string_literals(code_ln):
                    if lit.startswith("res://") or lit.startswith("uid://"):
                        continue
                    if lit in ("nook_miles_ticket", "nook_stop", "nook_miles"):
                        continue
                    m_ban = banned_rx.search(lit)
                    if m_ban:
                        errors.append(f"{rel_f}:{l_idx}: Forbidden UI/dev/brand token '{m_ban.group(0)}' in string literal {lit!r}")
                    # Apply full consumer-UI keycap/jargon audit to ALL non-identifier literals (including const tables)!
                    if not re.match(r"^[a-z0-9_:/.-]+$", lit) and not re.match(r"^#[0-9a-fA-F]{6,8}$", lit):
                        _audit_ui_string(lit, rel_f, l_idx, "ui_string_literal", True, errors, strict_consumer=True)
        for cname, lno, arg_str in calls:
            args = split_top_level_args(arg_str)
            strict_c = _is_strict_consumer(lno)
            if cname == "PocketKeyButton.new":
                # Signature: (p_icon, p_tip, p_dark, p_tone, p_size, p_icon_only=true, p_display_label="")
                if len(args) >= 2:
                    for lit in extract_string_literals(args[1]):
                        _audit_ui_string(lit, rel_f, lno, "PocketKeyButton p_tip", False, errors, strict_consumer=strict_c)
                icon_only_expr = args[5].strip() if len(args) >= 6 else "true"
                is_visible_label = icon_only_expr != "true"
                if len(args) >= 7:
                    for lit in extract_string_literals(args[6]):
                        _audit_ui_string(
                            lit,
                            rel_f,
                            lno,
                            "PocketKeyButton p_display_label",
                            is_visible_label,
                            errors,
                            strict_consumer=strict_c,
                        )
            elif cname == "_add_pill_btn":
                if len(args) >= 1:
                    for lit in extract_string_literals(args[0]):
                        _audit_ui_string(lit, rel_f, lno, "_add_pill_btn label", True, errors, strict_consumer=strict_c)
                if len(args) >= 2:
                    for lit in extract_string_literals(args[1]):
                        _audit_ui_string(lit, rel_f, lno, "_add_pill_btn tip", False, errors, strict_consumer=strict_c)
            elif cname in ("make_label", "_make_label"):
                if args:
                    # Exclude hex color argument args[1]; only inspect args[0] text expression
                    for lit in extract_string_literals(args[0]):
                        _audit_ui_string(lit, rel_f, lno, cname, True, errors, strict_consumer=strict_c)
            elif cname in ("M.draw_text", "M.draw_badge_pill", "M.draw_icon_keycap"):
                # Signature: (ci, font/rect, pos/icon, text/label, ...) -> actual visible string is args[3]!
                if len(args) >= 4:
                    for lit in extract_string_literals(args[3]):
                        _audit_ui_string(lit, rel_f, lno, cname, True, errors, strict_consumer=strict_c)
            elif cname == "M.draw_module_header":
                # Signature: (ci, panel_r, title, font, ...) -> actual visible title is args[2]!
                if len(args) >= 3:
                    for lit in extract_string_literals(args[2]):
                        _audit_ui_string(lit, rel_f, lno, cname, True, errors, strict_consumer=strict_c)
            else:
                if args:
                    for lit in extract_string_literals(args[0]):
                        _audit_ui_string(lit, rel_f, lno, cname, True, errors, strict_consumer=strict_c)

        # Also scan direct property assignments (.display_label =, .tooltip_text =, .text =, .placeholder_text =)
        for lno, raw_line in enumerate(lines, 1):
            code = strip_gdscript_comment(raw_line)
            m_prop = re.search(
                r"(?:\.(text|tooltip_text|display_label|placeholder_text)|\b(display_label|tooltip_text))\s*(?<![=!<>])=(?!=)\s*(.+)$",
                code,
            )
            if m_prop:
                prop_name = m_prop.group(1) or m_prop.group(2)
                rhs = m_prop.group(3)
                strict_c = _is_strict_consumer(lno)
                for lit in extract_string_literals(rhs):
                    _audit_ui_string(
                        lit,
                        rel_f,
                        lno,
                        f".{prop_name} assignment",
                        prop_name in ("display_label", "text"),
                        errors,
                        strict_consumer=strict_c,
                    )

    return errors


# =============================================================================
# M7: scene_topology_and_budgets
# =============================================================================
MAX_WINDOWS_PER_SCENE = 16
MAX_LIGHTS_PER_SCENE = 64


def _is_window_block(bid: str, meta: Dict[str, Any]) -> bool:
    return bool(
        meta.get("is_indoor_window", False)
        or bid == "ugc_indoor_daylight_window"
        or meta.get("archetype") == "ugc_indoor_daylight_window"
    )


def _count_block_lights(meta: Dict[str, Any]) -> int:
    lights = meta.get("lights", [])
    if isinstance(lights, list) and lights:
        return len(lights)
    if meta.get("light"):
        return 1
    return 0


def _is_valid_surface_host(meta: Dict[str, Any]) -> bool:
    if bool(meta.get("is_surface_host", False)):
        return True
    if isinstance(meta.get("surface_planes"), list) and len(meta["surface_planes"]) > 0:
        return True
    for sock in meta.get("sockets", []):
        if isinstance(sock, dict) and sock.get("type") == "surface":
            return True
    return False


def check_m7_scene_topology_and_budgets(valley_root: Path) -> List[str]:
    errors: List[str] = []
    godot_dir = valley_root / "godot"

    cat = json.loads((godot_dir / "assets/catalog/block_catalog.json").read_text(encoding="utf-8"))
    bp = json.loads((godot_dir / "assets/ugc_blueprints/builtin_ugc_blueprints.json").read_text(encoding="utf-8"))
    pf = json.loads((godot_dir / "assets/ugc_prefabs/builtin_ugc_prefabs.json").read_text(encoding="utf-8"))

    all_blocks: Dict[str, Dict[str, Any]] = dict(cat.get("blocks", {}))
    for bitem in bp.get("blueprints", []):
        all_blocks[str(bitem.get("id", ""))] = bitem

    # Parse valley_world_topology.gd & valley_room_generator.gd
    topo_p = godot_dir / "scripts/valley_world_topology.gd"
    room_gen_p = godot_dir / "scripts/valley_room_generator.gd"
    if not topo_p.is_file() or not room_gen_p.is_file():
        return ["Missing valley_world_topology.gd or valley_room_generator.gd"]

    topo_txt = topo_p.read_text(encoding="utf-8")
    rg_txt = room_gen_p.read_text(encoding="utf-8")

    m_styles = re.search(r"const\s+STYLES\b.*?=\s*\{(.*?)\n\}", rg_txt, re.S)
    valid_room_styles = set(re.findall(r'^\t"([a-z0-9_]+)"\s*:', m_styles.group(1), re.M)) if m_styles else set()

    m_bs = re.search(r"const\s+BUILTIN_SCENES\b.*?=\s*\[(.*?)\n\]", topo_txt, re.S)
    builtin_scene_paths = re.findall(r'"path"\s*:\s*"(res://scenes_data/[^"]+\.json)"', m_bs.group(1)) if m_bs else []
    if len(builtin_scene_paths) != 11:
        errors.append(f"valley_world_topology.gd: expected 11 BUILTIN_SCENES, found {len(builtin_scene_paths)}")

    # Parse HOMES entries
    m_homes = re.search(r"const\s+HOMES\s*:?=\s*\{(.*?)\n\}", topo_txt, re.S)
    homes: Dict[str, Dict[str, Any]] = {}
    if not m_homes:
        errors.append("valley_world_topology.gd: missing const HOMES")
    else:
        for hm in re.finditer(r'^\t"([a-z0-9_]+)"\s*:\s*\{([^\n\}]+)\}', m_homes.group(1), re.M):
            hkey, hbody = hm.group(1), hm.group(2)
            m_out = re.search(r'"outside"\s*:\s*(\d+)', hbody)
            m_pln = re.search(r'"plan"\s*:\s*(\d+)', hbody)
            is_orig = bool(re.search(r'"original"\s*:\s*true', hbody))
            if not m_out or not m_pln:
                errors.append(f"valley_world_topology.gd: HOMES['{hkey}'] missing outside or plan index")
                continue
            homes[hkey] = {"outside": int(m_out.group(1)), "plan": int(m_pln.group(1)), "original": is_orig}

    # Parse ROOM_LAYOUTS entries
    m_rl = re.search(r"const\s+ROOM_LAYOUTS\s*:?=\s*\{(.*?)\n\}", topo_txt, re.S)
    room_layouts: Dict[str, Dict[str, str]] = {}
    if not m_rl:
        errors.append("valley_world_topology.gd: missing const ROOM_LAYOUTS")
    else:
        for rm in re.finditer(r'^\t"([a-z0-9_]+)"\s*:\s*\{([^\n\}]+)\}', m_rl.group(1), re.M):
            rkey, rbody = rm.group(1), rm.group(2)
            sides = dict(re.findall(r'"([a-z_]+)"\s*:\s*"([a-z0-9_]+)"', rbody))
            room_layouts[rkey] = sides

    # Precompute valid interior:// portal targets
    valid_interior_paths: Set[str] = set()
    for hkey, hinfo in homes.items():
        if hkey not in room_layouts:
            errors.append(f"valley_world_topology.gd: HOMES['{hkey}'] missing entry in ROOM_LAYOUTS")
        home_p = builtin_scene_paths[hinfo["plan"]] if (hinfo["original"] and hinfo["plan"] < len(builtin_scene_paths)) else f"interior://{hkey}"
        if home_p.startswith("interior://"):
            valid_interior_paths.add(home_p)
        for side, style_kind in room_layouts.get(hkey, {}).items():
            if side not in {"left", "right", "back"}:
                errors.append(f"valley_world_topology.gd: ROOM_LAYOUTS['{hkey}'] invalid side '{side}'")
            if valid_room_styles and style_kind not in valid_room_styles:
                errors.append(
                    f"valley_world_topology.gd: ROOM_LAYOUTS['{hkey}'] unknown room style '{style_kind}'"
                )
            valid_interior_paths.add(f"interior://{hkey}/1/{style_kind}")
        valid_interior_paths.add(f"interior://{hkey}/2")
        for extra_kind in ("bedroom", "dressing", "tea", "garden", "archives"):
            valid_interior_paths.add(f"interior://{hkey}/2/{extra_kind}")

    def _check_portal_target(target: str, src_ctx: str) -> None:
        if target.startswith("res://"):
            disk_p = godot_dir / target[len("res://") :]
            if not disk_p.is_file():
                errors.append(f"{src_ctx}: portal target '{target}' does not exist on disk")
        elif target.startswith("interior://"):
            if target not in valid_interior_paths:
                errors.append(f"{src_ctx}: unknown interior portal target '{target}'")
        else:
            errors.append(f"{src_ctx}: invalid portal URI scheme '{target}'")

    # Validate all 11 scenes_data/*.json
    scene_files = sorted((godot_dir / "scenes_data").glob("*.json"))
    if len(scene_files) != 11:
        errors.append(f"scenes_data/: expected 11 scene JSON files, found {len(scene_files)}")

    loaded_scenes_by_res: Dict[str, Dict[str, Any]] = {}
    for bsp in builtin_scene_paths:
        disk_bsp = godot_dir / bsp[len("res://") :]
        if not disk_bsp.is_file():
            errors.append(f"valley_world_topology.gd: BUILTIN_SCENES path '{bsp}' missing on disk")

    for sp in scene_files:
        rel_sp = f"godot/scenes_data/{sp.name}"
        res_uri = f"res://scenes_data/{sp.name}"
        sd = json.loads(sp.read_text(encoding="utf-8"))
        loaded_scenes_by_res[res_uri] = sd

        stype = sd.get("type")
        if stype not in ("indoor", "outdoor"):
            errors.append(f"{rel_sp}: invalid scene type {stype!r}")

        room_spec = sd.get("room_spec", {}) if isinstance(sd.get("room_spec"), dict) else {}
        if stype == "indoor":
            rw = float(room_spec.get("width_m", 0.0))
            rd = float(room_spec.get("depth_m", 0.0))
            if rw <= 2.0 or rd <= 2.0:
                errors.append(f"{rel_sp}: indoor scene has invalid room_spec dimensions ({rw}x{rd})")
            if room_spec.get("exit_portal_to"):
                _check_portal_target(str(room_spec["exit_portal_to"]), f"{rel_sp}:room_spec.exit_portal_to")

        blocks = sd.get("blocks", [])
        if not isinstance(blocks, list):
            errors.append(f"{rel_sp}: 'blocks' must be a list")
            continue

        uid_to_block: Dict[str, Dict[str, Any]] = {}
        window_count = 0
        light_count = 0

        for bi, blk in enumerate(blocks):
            if not isinstance(blk, dict):
                errors.append(f"{rel_sp}:blocks[{bi}] must be a dict")
                continue
            bid = str(blk.get("id", ""))
            if bid not in all_blocks:
                errors.append(f"{rel_sp}:blocks[{bi}] references unknown block id '{bid}'")
            bmeta = all_blocks.get(bid, {})

            uid = str(blk.get("inst_uid", "")).strip()
            if not uid:
                errors.append(f"{rel_sp}:blocks[{bi}] ('{bid}') missing inst_uid")
            elif uid in uid_to_block:
                errors.append(f"{rel_sp}: duplicate inst_uid '{uid}' at blocks[{bi}]")
            else:
                uid_to_block[uid] = blk

            pos = blk.get("pos")
            if (
                not isinstance(pos, list)
                or len(pos) != 3
                or not all(isinstance(v, (int, float)) and math.isfinite(float(v)) for v in pos)
            ):
                errors.append(f"{rel_sp}:blocks[{bi}] ('{uid or bid}') has invalid pos={pos!r}")
            else:
                px, py, pz = float(pos[0]), float(pos[1]), float(pos[2])
                if stype == "indoor" and room_spec:
                    max_x = float(room_spec.get("width_m", 20.0)) * 0.5 + 1.5
                    max_z = float(room_spec.get("depth_m", 14.0)) * 0.5 + 4.5
                    max_y = float(room_spec.get("wall_height_m", 6.0)) + 1.5
                    if abs(px) > max_x or abs(pz) > max_z or py < -0.5 or py > max_y:
                        errors.append(
                            f"{rel_sp}:blocks[{bi}] ('{uid}') pos={pos} falls outside indoor non-void room envelope"
                        )
                else:
                    if abs(px) > 32.0 or abs(pz) > 32.0 or py < -6.0 or py > 24.0:
                        errors.append(f"{rel_sp}:blocks[{bi}] ('{uid}') pos={pos} falls outside terrain bounds")

            if _is_window_block(bid, bmeta):
                window_count += 1
            light_count += _count_block_lights(bmeta)

            if blk.get("portal_to"):
                _check_portal_target(str(blk["portal_to"]), f"{rel_sp}:blocks[{bi}].portal_to")

        if window_count > MAX_WINDOWS_PER_SCENE:
            errors.append(f"{rel_sp}: window count {window_count} exceeds budget {MAX_WINDOWS_PER_SCENE}")
        if light_count > MAX_LIGHTS_PER_SCENE:
            errors.append(f"{rel_sp}: light count {light_count} exceeds budget {MAX_LIGHTS_PER_SCENE}")

        # Validate outdoor buildings
        seen_bldg_ids: Set[str] = set()
        for bldi, bld in enumerate(sd.get("buildings", [])):
            if not isinstance(bld, dict):
                continue
            bld_id = str(bld.get("id", "")).strip()
            if not bld_id:
                errors.append(f"{rel_sp}:buildings[{bldi}] missing id")
            elif bld_id in seen_bldg_ids:
                errors.append(f"{rel_sp}: duplicate building id '{bld_id}'")
            else:
                seen_bldg_ids.add(bld_id)
            if bld.get("portal_to"):
                _check_portal_target(str(bld["portal_to"]), f"{rel_sp}:buildings[{bldi}].portal_to")

        # Validate asset_links endpoints if present
        for li, lnk in enumerate(sd.get("asset_links", [])):
            if isinstance(lnk, dict):
                for ep_key in ("source_uid", "target_uid"):
                    ep_uid = str(lnk.get(ep_key, ""))
                    if ep_uid and ep_uid not in uid_to_block:
                        errors.append(f"{rel_sp}:asset_links[{li}] {ep_key}='{ep_uid}' not found in scene blocks")

        # Validate surface_binding host existence, host capability, and DAG acyclicity
        parent_host: Dict[str, str] = {}
        for uid, blk in uid_to_block.items():
            sb = blk.get("surface_binding")
            if sb is None:
                continue
            if not isinstance(sb, dict):
                errors.append(f"{rel_sp}: '{uid}' surface_binding must be a dict")
                continue
            huid = str(sb.get("host_uid", "")).strip()
            if not huid:
                errors.append(f"{rel_sp}: '{uid}' surface_binding missing host_uid")
                continue
            if huid == uid:
                errors.append(f"{rel_sp}: '{uid}' surface_binding self-cycle (host_uid == inst_uid)")
                parent_host[uid] = huid
                continue
            if huid not in uid_to_block:
                errors.append(f"{rel_sp}: '{uid}' surface_binding references missing host_uid '{huid}'")
                continue
            host_bid = str(uid_to_block[huid].get("id", ""))
            host_meta = all_blocks.get(host_bid, {})
            if not _is_valid_surface_host(host_meta):
                errors.append(
                    f"{rel_sp}: '{uid}' binds to '{huid}' ('{host_bid}'), which is not a surface host"
                )
            parent_host[uid] = huid

        reported_cycle_nodes: Set[str] = set()
        for start_uid in parent_host:
            visited: List[str] = []
            visited_set: Set[str] = set()
            cur = start_uid
            while cur in parent_host:
                if cur in visited_set:
                    if cur not in reported_cycle_nodes:
                        cyc_chain = " -> ".join(visited[visited.index(cur) :] + [cur])
                        errors.append(f"{rel_sp}: cyclic surface_binding detected: {cyc_chain}")
                        reported_cycle_nodes.update(visited[visited.index(cur) :])
                    break
                visited.append(cur)
                visited_set.add(cur)
                cur = parent_host[cur]

    # Validate builtin_ugc_prefabs.json
    prefabs = pf.get("prefabs", [])
    if not isinstance(prefabs, list) or not prefabs:
        errors.append("builtin_ugc_prefabs.json: missing prefabs list")
    else:
        seen_pf_ids: Set[str] = set()
        for pfi, pitem in enumerate(prefabs):
            pf_id = str(pitem.get("id", "")).strip()
            if not pf_id or pf_id in seen_pf_ids:
                errors.append(f"builtin_ugc_prefabs.json: invalid or duplicate prefab id '{pf_id}' at [{pfi}]")
            seen_pf_ids.add(pf_id)
            pf_uids: Set[str] = set()
            pf_parent: Dict[str, str] = {}
            for bi, blk in enumerate(pitem.get("blocks", [])):
                bid = str(blk.get("id", blk.get("block_id", "")))
                if bid not in all_blocks:
                    errors.append(f"builtin_ugc_prefabs.json:'{pf_id}'.blocks[{bi}] unknown block id '{bid}'")
                u = str(blk.get("inst_uid", "")).strip()
                if u:
                    if u in pf_uids:
                        errors.append(f"builtin_ugc_prefabs.json:'{pf_id}' duplicate inst_uid '{u}'")
                    pf_uids.add(u)
                    if isinstance(blk.get("surface_binding"), dict):
                        pf_parent[u] = str(blk["surface_binding"].get("host_uid", ""))
            for u, hu in pf_parent.items():
                if hu not in pf_uids or hu == u:
                    errors.append(f"builtin_ugc_prefabs.json:'{pf_id}' invalid surface_binding '{u}' -> '{hu}'")

    # Cross-check HOMES against BUILTIN_SCENES outdoor facades & door portals
    for hkey, hinfo in homes.items():
        out_idx, plan_idx = hinfo["outside"], hinfo["plan"]
        if not (0 <= out_idx < len(builtin_scene_paths)) or not (0 <= plan_idx < len(builtin_scene_paths)):
            errors.append(f"HOMES['{hkey}']: outside={out_idx} or plan={plan_idx} out of BUILTIN_SCENES range")
            continue
        out_res = builtin_scene_paths[out_idx]
        plan_res = builtin_scene_paths[plan_idx]
        out_sd = loaded_scenes_by_res.get(out_res, {})
        plan_sd = loaded_scenes_by_res.get(plan_res, {})
        if out_sd.get("type") != "outdoor":
            errors.append(f"HOMES['{hkey}']: outside scene '{out_res}' is not outdoor")
        if plan_sd.get("type") != "indoor":
            errors.append(f"HOMES['{hkey}']: plan template '{plan_res}' is not indoor")
        expected_home_path = plan_res if hinfo["original"] else f"interior://{hkey}"
        if hkey != "greenhouse_base_3m":
            bldg_match = any(b.get("id") == hkey for b in out_sd.get("buildings", []) if isinstance(b, dict))
            if not bldg_match:
                errors.append(f"HOMES['{hkey}']: building id '{hkey}' missing in exterior scene '{out_res}'")
        door_match = any(
            b.get("portal_to") == expected_home_path
            for b in out_sd.get("blocks", [])
            if isinstance(b, dict)
        ) or any(
            b.get("portal_to") == expected_home_path
            for b in out_sd.get("buildings", [])
            if isinstance(b, dict)
        )
        if not door_match:
            errors.append(
                f"HOMES['{hkey}']: no door/building portal_to='{expected_home_path}' found in exterior '{out_res}'"
            )

    return errors


# =============================================================================
# Public Runner & CLI Entrypoint
# =============================================================================
def resolve_valley_root(repo_or_valley: Optional[Path] = None) -> Path:
    if repo_or_valley is not None:
        p = repo_or_valley.resolve()
        if (p / "godot/project.godot").is_file():
            return p
        if (p / "valley/godot/project.godot").is_file():
            return p / "valley"
        raise FileNotFoundError(f"Could not find valley/godot/project.godot under {p}")
    here = Path(__file__).resolve().parent.parent
    if (here / "godot/project.godot").is_file():
        return here
    raise FileNotFoundError(f"Could not locate valley/godot/project.godot relative to {__file__}")


def run_all_checks(
    repo_root: Optional[Path] = None,
    *,
    with_godot: Optional[bool] = None,
    only_checks: Optional[Set[str]] = None,
) -> Dict[str, Any]:
    t0 = time.perf_counter()
    valley_root = resolve_valley_root(repo_root)
    if with_godot is None:
        godot_available = bool(
            os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4")
        )
        run_godot = godot_available
    else:
        run_godot = bool(with_godot)

    check_table: List[Tuple[str, str, Callable[[], List[str]]]] = [
        ("M1", "pure_black_floor", lambda: check_m1_pure_black_floor(valley_root)),
        ("M2", "pixel_viewport_and_font_contract", lambda: check_m2_pixel_viewport_and_font_contract(valley_root)),
        ("M3", "character_manifest_and_sprites", lambda: check_m3_character_manifest_and_sprites(valley_root)),
        ("M4", "catalog_capability_rpc_sdk_parity", lambda: check_m4_catalog_capability_rpc_sdk_parity(valley_root)),
        ("M5", "gdscript_compile_and_uid_gate", lambda: check_m5_gdscript_compile_and_uid_gate(valley_root, run_godot)),
        ("M6", "consumer_ui_anti_slop_and_keycaps", lambda: check_m6_consumer_ui_anti_slop_and_keycaps(valley_root)),
        ("M7", "scene_topology_and_budgets", lambda: check_m7_scene_topology_and_budgets(valley_root)),
    ]

    results: Dict[str, Dict[str, Any]] = {}
    total_errors = 0
    for cid, cname, fn in check_table:
        if only_checks and cid not in only_checks and cname not in only_checks:
            continue
        c_t0 = time.perf_counter()
        errs = fn()
        c_dt = time.perf_counter() - c_t0
        results[cid] = {
            "id": cid,
            "name": cname,
            "ok": len(errs) == 0,
            "error_count": len(errs),
            "errors": errs,
            "elapsed_s": round(c_dt, 4),
        }
        total_errors += len(errs)

    elapsed_s = round(time.perf_counter() - t0, 4)
    return {
        "ok": total_errors == 0,
        "valley_root": str(valley_root),
        "with_godot": run_godot,
        "pil_fast_path": _PILImage is not None,
        "total_errors": total_errors,
        "elapsed_s": elapsed_s,
        "checks": results,
    }


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Verify Mai Valley v3 mechanical contracts (M1–M7).")
    parser.add_argument("--repo-root", type=Path, default=None, help="Repository or valley/ directory path.")
    godot_grp = parser.add_mutually_exclusive_group()
    godot_grp.add_argument(
        "--with-godot",
        action="store_true",
        help="Force headless Godot --check-only script compilation sweep in M5.",
    )
    godot_grp.add_argument(
        "--no-godot",
        action="store_true",
        help="Skip Godot subprocess invocation and run pure static Python checks only.",
    )
    parser.add_argument("--only", nargs="*", default=None, help="Run only specific check IDs (e.g. M1 M4 M7).")
    parser.add_argument("--json", action="store_true", help="Emit machine-readable JSON report.")
    args = parser.parse_args(argv)

    with_godot_opt: Optional[bool] = None
    if args.with_godot:
        with_godot_opt = True
    elif args.no_godot:
        with_godot_opt = False

    only_set = set(args.only) if args.only else None
    report = run_all_checks(args.repo_root, with_godot=with_godot_opt, only_checks=only_set)

    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2))
    else:
        mode_tag = "static+godot" if report["with_godot"] else "static-only"
        img_tag = "pillow+numpy" if report["pil_fast_path"] else "stdlib-png"
        print(f"=== Mai Valley Mechanical Contract Gate ({mode_tag}, {img_tag}) ===")
        for cid, cinfo in report["checks"].items():
            status = "PASS" if cinfo["ok"] else "FAIL"
            print(f"  [{status}] {cid} ({cinfo['name']}) · {cinfo['elapsed_s'] * 1000.0:.1f} ms")
            for err in cinfo["errors"]:
                print(f"         - {err}")
        overall = "PASS" if report["ok"] else "FAIL"
        print(
            f"VALLEY_CONTRACTS_{overall} checks={len(report['checks'])} "
            f"errors={report['total_errors']} elapsed={report['elapsed_s']:.3f}s"
        )

    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
