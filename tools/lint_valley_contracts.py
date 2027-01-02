#!/usr/bin/env python3
r"""Mai Valley v3 · Unified Mechanical Contract Verifier (7 active gates: M1, M2, M4, M5, M6, M7, M8).

Fast standalone Python 3 (< 1s static, < 5s with --with-godot) mechanical gate
replacing unstructured prose rules with executable checks:
  - M1 (pure_black_floor): Zero opaque #000000 / #000 / zero-value HSV/OKHSL across
    palette JSONs, assets/isle_data/*.json, asset PNGs (Pillow C ImageChops + cache),
    shaders (.gdshader / .gdshaderinc), and GDScript Color literals.
  - M2 (pixel_viewport_and_font_contract): 1320x828 3x viewport, 442x278 SubViewport
    (440x276 active), 16.0 px/m (17.375m ortho), forward_plus + Web gl_compatibility,
    nearest filter, MSAA/SSAA disabled, binary non-AA pixel font import & FontFile
    settings, plus WebGL2 shader safety (instance uniform == 0, no signed pow()).
  - M4 (catalog_capability_rpc_sdk_parity): Cross-check across block_catalog.json,
    builtin_ugc_blueprints.json (including recursive primitives & aux *_ramp keys),
    palette_lookup.json, optional legacy capability_defaults.json / ACP RPC daemon,
    plus mandatory M4b resident gateway / SDK / MCP 3-way verb parity.
  - M5 (gdscript_compile_and_uid_gate): .gd.uid / .gdshader.uid sidecar presence &
    uniqueness, project.godot [debug] gdscript/warnings/* enforcement, 1-shot synthetic
    preload() Godot --check-only sweep compiling 100% live scripts + tools, Gate A
    save migration coverage & contiguity, and Gate B full scripts/isle + isle_data scan.
  - M6 (consumer_ui_anti_slop_and_keycaps): User-facing UI literal scan across
    scripts/isle/ui/*.gd (blocking identifier bypasses on user://, inst_uid, mvpm,
    19770, 1.0x/1.4x/1.9x) plus active shared/legacy UI scripts, Millennium draw_*
    helpers, .text=/+= assignments, and PocketKeyButton._get_minimum_size().
  - M7 (scene_topology_and_budgets): Legacy scenes_data/*.json & prefabs validation
    (auto-skips cleanly once legacy scenes are purged).
  - M8 (isle_data_and_modal_registry_contract): Validates all assets/isle_data/*.json
    ID uniqueness, recipe FK integrity, tool durability_max == 0, MILES_CATALOG
    sell_price == 0, zero retired items (tool_slingshot/turnip), MODAL_DEFS <= 34
    with valid paths, and APPS <= 16.
"""

from __future__ import annotations

import argparse
import ast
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
    from PIL import ImageChops as _PILImageChops  # type: ignore
except ImportError:
    _PILImage = None
    _PILImageChops = None

try:
    import numpy as _np  # type: ignore
except ImportError:
    _np = None

_M1_ZERO_LUT: List[int] = [255] + [0] * 255
_M1_POS_LUT: List[int] = [0] + [255] * 255
_M1_PNG_CACHE_PATH = Path(tempfile.gettempdir()) / "mai_valley_lint_m1_png_cache_v1.json"
_M1_PNG_MEM_CACHE: Dict[str, Tuple[int, int, int]] = {}


# =============================================================================
# Per-Run File / Comment-Strip Cache & Pre-Compiled Hot Regexes
# =============================================================================
class _ScanCache:
    """Shared per-run cache so every file is read, stripped, and parsed at most once."""

    def __init__(self, valley_root: Path) -> None:
        self.valley_root = valley_root
        self.godot_dir = valley_root / "godot"
        self._texts: Dict[Path, str] = {}
        self._lines: Dict[Path, List[str]] = {}
        self._stripped_lines: Dict[Path, List[str]] = {}
        self._stripped_texts: Dict[Path, str] = {}
        self._c_stripped: Dict[Path, str] = {}
        self._jsons: Dict[Path, Any] = {}
        self._funcs_by_line: Dict[Path, Dict[int, str]] = {}
        self._lists: Dict[str, List[Path]] = {}

    def text(self, path: Path) -> str:
        t = self._texts.get(path)
        if t is None:
            t = path.read_text(encoding="utf-8")
            self._texts[path] = t
        return t

    def lines(self, path: Path) -> List[str]:
        ls = self._lines.get(path)
        if ls is None:
            ls = self.text(path).splitlines()
            self._lines[path] = ls
        return ls

    def stripped_lines(self, path: Path) -> List[str]:
        sl = self._stripped_lines.get(path)
        if sl is None:
            sl = [strip_gdscript_comment(ln) for ln in self.lines(path)]
            self._stripped_lines[path] = sl
        return sl

    def stripped_text(self, path: Path) -> str:
        st = self._stripped_texts.get(path)
        if st is None:
            st = "\n".join(self.stripped_lines(path))
            self._stripped_texts[path] = st
        return st

    def c_stripped(self, path: Path) -> str:
        cs = self._c_stripped.get(path)
        if cs is None:
            cs = strip_c_comments(self.text(path))
            self._c_stripped[path] = cs
        return cs

    def json_doc(self, path: Path) -> Any:
        if path not in self._jsons:
            self._jsons[path] = json.loads(self.text(path))
        return self._jsons[path]

    def enclosing_funcs(self, path: Path) -> Dict[int, str]:
        fm = self._funcs_by_line.get(path)
        if fm is None:
            fm = _map_gdscript_enclosing_funcs(self.stripped_lines(path), already_stripped=True)
            self._funcs_by_line[path] = fm
        return fm

    def gd_scripts(self, rel_sub: str = "scripts") -> List[Path]:
        key = f"gd:{rel_sub}"
        res = self._lists.get(key)
        if res is None:
            base = self.godot_dir / rel_sub
            res = sorted(base.rglob("*.gd")) if base.is_dir() else []
            self._lists[key] = res
        return res

    def shader_files(self) -> List[Path]:
        key = "shaders"
        res = self._lists.get(key)
        if res is None:
            sdir = self.godot_dir / "shaders"
            res = (
                sorted(list(sdir.glob("*.gdshader")) + list(sdir.glob("*.gdshaderinc")))
                if sdir.is_dir()
                else []
            )
            self._lists[key] = res
        return res

    def isle_data_jsons(self) -> List[Path]:
        key = "isle_data_jsons"
        res = self._lists.get(key)
        if res is None:
            ddir = self.godot_dir / "assets/isle_data"
            res = sorted(ddir.glob("*.json")) if ddir.is_dir() else []
            self._lists[key] = res
        return res


_BALANCED_CALL_RE_CACHE: Dict[Tuple[str, ...], re.Pattern[str]] = {}
_C_BLOCK_COMMENT_RE = re.compile(r"/\*.*?\*/", re.S)
_C_LINE_COMMENT_RE = re.compile(r"//[^\n]*")
_FUNC_DEF_RE = re.compile(r"^(?:static\s+)?func\s+([A-Za-z0-9_]+)")
_ANY_FUNC_DEF_LINE_RE = re.compile(r"^\s*(?:static\s+)?func\s+")
_M1_HEX_RE = re.compile(r"^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$")
_M1_ZERO_VEC3_RE = re.compile(r"vec3\s*\(\s*0(?:\.0*)?(?:\s*,\s*0(?:\.0*)?\s*,\s*0(?:\.0*)?)?\s*\)")
_M1_ZERO_VEC4_OPAQUE_RE = re.compile(
    r"vec4\s*\(\s*(?:vec3\s*\(\s*0(?:\.0*)?(?:\s*,\s*0(?:\.0*)?\s*,\s*0(?:\.0*)?)?\s*\)|0(?:\.0*)?\s*,\s*0(?:\.0*)?\s*,\s*0(?:\.0*)?)\s*,\s*([0-9.]+)\s*\)"
)
_M1_FLOOR_VEC3_RE = re.compile(
    r"max\s*\([^;]*?vec3\s*\(\s*([0-9.]+)\s*,\s*([0-9.]+)\s*,\s*([0-9.]+)\s*\)"
)
_M1_SH_OUT_ASSIGN_RE = re.compile(r"^(?:ALBEDO|COLOR(?:\.rgb)?)\s*=")
_M1_SH_PURE_BLACK_RE = re.compile(
    r"^(?:ALBEDO|COLOR\.rgb)\s*=\s*vec3\s*\(\s*0(?:\.0*)?(?:\s*,\s*0(?:\.0*)?\s*,\s*0(?:\.0*)?)?\s*\)\s*;"
)
_M1_COLOR_BLACK_RE = re.compile(r"\bColor\.BLACK\b")
_M1_HEX_BLACK_LIT_RE = re.compile(r"""["'](?:#?000000([0-9a-fA-F]{2})?|#000([0-9a-fA-F])?)["']""")
_M1_COLOR_CTOR_RE = re.compile(r"\b(Color8?)\s*\(([^()]*)\)")
_M1_HSV_HSL_RE = re.compile(r"\bColor\.(from_hsv|from_ok_hsl)\s*\(([^()]*)\)")
_M2_INSTANCE_UNIFORM_RE = re.compile(r"\binstance\s+uniform\b")
_M5_ITEM_ID_FIND_RE = re.compile(
    r"(?:\b(?:iid|item_id|piid|ciid|fiid|_vignette_item_id)\b(?:\.to_lower\(\))?\.(?:find|findn|contains|containsn)\("
    r"|[\"'][^\"']+[\"']\s+in\s+(?:iid|item_id|piid|ciid|fiid|_vignette_item_id)\b)"
)
_M5_NINTENDO_BAN_RE = re.compile(
    r"(?<![a-z0-9])(mabel|sable|labelle|saharah|flick|gulliver|celeste|pascal|able_sisters|kicks|leif|redd|brewster|blathers|isabelle|timmy|tommy|orville|wilbur|tom_nook|kk_slider|jack(?![-_]o[-'_]{1,2}lantern)|franklin|jingle(?![ _]bells)|zipper|pave)(?![a-z0-9])",
    re.I,
)
_M5_NINTENDO_BAN_SUBSTRS: Tuple[str, ...] = (
    "mabel", "sable", "labelle", "saharah", "flick", "gulliver", "celeste", "pascal",
    "able_sisters", "kicks", "leif", "redd", "brewster", "blathers", "isabelle",
    "timmy", "tommy", "orville", "wilbur", "tom_nook", "kk_slider", "jack", "franklin",
    "jingle", "zipper", "pave",
)
_CALL_TOKEN_RE = re.compile(r'["\'#()]')
_M6_RAW_NATIVE_CTRL_RE = re.compile(
    r"\b(?:ItemList|PopupMenu|OptionButton|ColorPickerButton|AcceptDialog|ConfirmationDialog|TabContainer|Tree)\.new\s*\(|\.set_item_tooltip\s*\("
)
_M6_BANNED_RX = re.compile(
    r"(\b(?:19770|19780|127\.0\.0\.1|localhost|Lloid|Nook|JSON-RPC|TODO|FIXME|inst_uid|mvpm(?:_v\d+)?)\b|#000000\b|#000\b|\bsha256:|\b(?:1\.0x|1\.4x|1\.9x)\b)",
    re.I,
)
_M6_RETIRED_DURABILITY_RE = re.compile(r"耐久(?:\s|[:：])")
_M6_INTERNAL_USER_PATH_RE = re.compile(
    r"(?:\bconst\s+[A-Z0-9_]*(?:PATH|DIR)\b|\btmp_path\s*:?=|\b(?:FileAccess|DirAccess)\.|ProjectSettings\.globalize_path\s*\()"
)
_M6_RAW_OS_TOOLTIP_RE = re.compile(r"""(?:\b|\.)tooltip_text\s*=\s*(?!""|'')(\S)""")
_M6_EASE_IN_RE = re.compile(r"\bTween\.EASE_IN\b")
_M6_STYLEBOX_FLAT_RE = re.compile(r"\bStyleBoxFlat\.new\s*\(")
_M6_DECL_SKIP_RE = re.compile(r"^\s*(class_name|extends|signal)\b")
_M6_IDENT_OK_RE = re.compile(r"^[a-z0-9_:/.-]+$")
_M6_HEX_OK_RE = re.compile(r"^#[0-9a-fA-F]{6,8}$")
_M6_PROP_ASSIGN_RE = re.compile(
    r"(?:\.(text|tooltip_text|display_label|placeholder_text)|\b(display_label|tooltip_text))\s*(?<![=!<>])\+?=(?!=)\s*(.+)$"
)
_M6_STR_STRIP_RE = re.compile(r'"(?:\\.|[^"\\])*"')
_M6_FONT_NUM_RE = re.compile(r"(?<![A-Za-z0-9_.\-])(\d+)(?![A-Za-z0-9_.])")
_M6_ICON_LIT1_RE = re.compile(r'"([a-z0-9_]+)"')
_M6_ICON_LIT2_RE = re.compile(r'"([a-z0-9_]*)"\s+if\s+.+\s+else\s+"([a-z0-9_]*)"')
_M6_ICON_LIT3_RE = re.compile(r'\.get\s*\(\s*"[^"]*"\s*,\s*"([a-z0-9_]+)"\s*\)')
_M8_RETIRED_LADDER_RE = re.compile(r'"(?:tool_ladder|diy_ladder)"')
_M8_NATIVE_API_RE = re.compile(
    r"\b(?:HTTPClient\.new\s*\(|connect_to_host\s*\(|TCPServer\b|StreamPeerTCP\b|UDPServer\b|WorkerThreadPool\.|OS\.execute\s*\(|OS\.shell_open\s*\()"
)
_M8_NATIVE_API_HINTS = (
    "HTTPClient",
    "connect_to_host",
    "TCPServer",
    "StreamPeerTCP",
    "UDPServer",
    "WorkerThreadPool",
    "OS.execute",
    "OS.shell_open",
)
_M8_WEB_GUARD_RE = re.compile(r"""OS\.has_feature\(\s*["']web["']\s*\)|ValleyDesktopCaps""")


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
    if _PILImage is not None and _PILImageChops is not None:
        im = _PILImage.frombytes("RGBA", (buf.width, buf.height), buf.raw)
        r, g, b, a = im.split()
        max_rgb = _PILImageChops.lighter(_PILImageChops.lighter(r, g), b)
        mask = _PILImageChops.darker(max_rgb.point(_M1_ZERO_LUT), a.point(_M1_POS_LUT))
        if mask.getbbox() is None:
            return 0
        return int(mask.histogram()[255])
    raw = buf.raw
    cnt = 0
    for i in range(0, len(raw), 4):
        if raw[i + 3] > 0 and raw[i] == 0 and raw[i + 1] == 0 and raw[i + 2] == 0:
            cnt += 1
    return cnt


def _load_m1_png_disk_cache() -> Dict[str, Tuple[int, int, int]]:
    if not _M1_PNG_CACHE_PATH.is_file():
        return {}
    try:
        raw = json.loads(_M1_PNG_CACHE_PATH.read_text(encoding="utf-8"))
        if not isinstance(raw, dict):
            return {}
        out: Dict[str, Tuple[int, int, int]] = {}
        for k, v in raw.items():
            if isinstance(k, str) and isinstance(v, list) and len(v) == 3:
                out[k] = (int(v[0]), int(v[1]), int(v[2]))
        return out
    except Exception:
        return {}


def _save_m1_png_disk_cache(cache: Dict[str, Tuple[int, int, int]]) -> None:
    try:
        payload = {k: [v[0], v[1], v[2]] for k, v in cache.items()}
        fd, tmp_name = tempfile.mkstemp(dir=str(_M1_PNG_CACHE_PATH.parent), prefix="mv_m1_", suffix=".tmp")
        os.close(fd)
        tmp_p = Path(tmp_name)
        tmp_p.write_text(json.dumps(payload), encoding="utf-8")
        os.replace(tmp_p, _M1_PNG_CACHE_PATH)
    except Exception:
        pass


def count_opaque_pure_black_file(
    path: Path,
    disk_cache: Optional[Dict[str, Tuple[int, int, int]]] = None,
) -> tuple[int, bool]:
    """Count opaque (0,0,0,a>0) pixels via Pillow C ImageChops + (mtime_ns, size) cache.

    Returns (pixel_count, cache_dirty).
    """
    st = path.stat()
    key = str(path.resolve())
    sig = (st.st_mtime_ns, st.st_size)

    mem_hit = _M1_PNG_MEM_CACHE.get(key)
    if mem_hit is not None and mem_hit[0] == sig[0] and mem_hit[1] == sig[1]:
        return mem_hit[2], False

    if disk_cache is not None:
        disk_hit = disk_cache.get(key)
        if disk_hit is not None and disk_hit[0] == sig[0] and disk_hit[1] == sig[1]:
            _M1_PNG_MEM_CACHE[key] = disk_hit
            return disk_hit[2], False

    if _PILImage is not None and _PILImageChops is not None:
        with _PILImage.open(path) as im:
            rgba = im.convert("RGBA")
            r, g, b, a = rgba.split()
            max_rgb = _PILImageChops.lighter(_PILImageChops.lighter(r, g), b)
            mask = _PILImageChops.darker(max_rgb.point(_M1_ZERO_LUT), a.point(_M1_POS_LUT))
            cnt = 0 if mask.getbbox() is None else int(mask.histogram()[255])
    else:
        cnt = count_opaque_pure_black(load_rgba_png(path))

    entry = (sig[0], sig[1], cnt)
    _M1_PNG_MEM_CACHE[key] = entry
    if disk_cache is not None:
        disk_cache[key] = entry
    return cnt, True


# =============================================================================
# Parsing Helpers for GDScript, Shaders, and Godot Configs
# =============================================================================
def strip_gdscript_comment(line: str) -> str:
    """Remove trailing GDScript '#' comment while preserving '#' inside string literals."""
    if "#" not in line:
        return line
    if '"' not in line and "'" not in line:
        return line[: line.index("#")]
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
            if ch == '"' or ch == "'":
                in_str = ch
            elif ch == "#":
                return line[:idx]
    return line


def strip_c_comments(text: str) -> str:
    if "/*" in text:
        text = _C_BLOCK_COMMENT_RE.sub(lambda m: "\n" * m.group(0).count("\n"), text)
    if "//" in text:
        text = _C_LINE_COMMENT_RE.sub("", text)
    return text


def parse_godot_ini(path: Path) -> Dict[str, Dict[str, str]]:
    sections: Dict[str, Dict[str, str]] = {"": {}}
    cur_sec = ""
    cur_key: Optional[str] = None
    brace_depth = 0
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if brace_depth > 0 and cur_key is not None:
            sections[cur_sec][cur_key] += "\n" + line
            brace_depth += line.count("{") - line.count("}")
            if brace_depth <= 0:
                brace_depth = 0
                cur_key = None
            continue
        if not line or line.startswith(";"):
            continue
        if line.startswith("[") and line.endswith("]"):
            cur_sec = line[1:-1].strip()
            sections.setdefault(cur_sec, {})
            continue
        if "=" in line:
            k, v = line.split("=", 1)
            k_s, v_s = k.strip(), v.strip()
            sections.setdefault(cur_sec, {})[k_s] = v_s
            bd = v_s.count("{") - v_s.count("}")
            if bd > 0:
                brace_depth = bd
                cur_key = k_s
    return sections


def extract_balanced_calls(txt: str, func_names: Sequence[str]) -> List[Tuple[str, int, str]]:
    """Extract (func_name, line_no, raw_arg_str) with balanced parens and comment/string awareness."""
    if "(" not in txt:
        return []
    key = tuple(func_names)
    pattern = _BALANCED_CALL_RE_CACHE.get(key)
    if pattern is None:
        # Sort longest-first and build compact prefix-friendly regex
        escaped = sorted((re.escape(f) for f in key), key=len, reverse=True)
        pattern = re.compile(r"(?<![A-Za-z0-9_])(" + "|".join(escaped) + r")\s*\(")
        _BALANCED_CALL_RE_CACHE[key] = pattern
    results: List[Tuple[str, int, str]] = []
    txt_len = len(txt)
    prev_pos = 0
    line_no = 1
    tok_search = _CALL_TOKEN_RE.search
    for m in pattern.finditer(txt):
        m_start = m.start()
        m_end = m.end()
        # Skip function declarations (`func _show_toast(...)`)
        line_start = txt.rfind("\n", 0, m_start) + 1
        prefix = txt[line_start:m_start].strip()
        if prefix.endswith("func") or prefix.startswith("func ") or prefix.startswith("static func "):
            continue
        # Ensure we weren't matched inside a comment on that line
        line_prefix = txt[line_start:m_end]
        if "#" in line_prefix:
            code_prefix = strip_gdscript_comment(line_prefix)
            if len(code_prefix) < len(line_prefix):
                continue
        fname = m.group(1)
        start = m_end
        depth = 1
        i = start
        # Jump directly between quotes, '#', '(', and ')' via C-speed regex search
        while depth > 0 and i < txt_len:
            tm = tok_search(txt, i)
            if tm is None:
                i = txt_len
                break
            pos = tm.start()
            ch = txt[pos]
            if ch == "(":
                depth += 1
                i = pos + 1
            elif ch == ")":
                depth -= 1
                i = pos + 1
            elif ch == "#":
                nl = txt.find("\n", pos)
                if nl == -1:
                    i = txt_len
                    break
                i = nl + 1
            else:
                # Skip string literal (respecting backslash escapes)
                quote = ch
                j = pos + 1
                while j < txt_len:
                    nxt = txt.find(quote, j)
                    if nxt == -1:
                        j = txt_len
                        break
                    bs = 0
                    k = nxt - 1
                    while k >= pos + 1 and txt[k] == "\\":
                        bs += 1
                        k -= 1
                    if bs & 1:
                        j = nxt + 1
                    else:
                        j = nxt + 1
                        break
                i = j
        arg_str = txt[start : max(start, i - 1)]
        line_no += txt.count("\n", prev_pos, m_start)
        prev_pos = m_start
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
    if '"' not in expr and "'" not in expr:
        return []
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
            if ch == '"' or ch == "'":
                in_str = ch
                buf = []
    return out


# =============================================================================
# M1: pure_black_floor
# =============================================================================
def check_m1_pure_black_floor(valley_root: Path, cache: Optional[_ScanCache] = None) -> List[str]:
    if cache is None:
        cache = _ScanCache(valley_root)
    errors: List[str] = []
    godot_dir = valley_root / "godot"

    # 1. Palette JSONs
    palette_files = [
        godot_dir / "assets/palette/palette_lookup.json",
        valley_root / "assets_raw/palette.json",
    ]
    hex_re = _M1_HEX_RE

    def _scan_json_colors(obj: Any, src_label: str, json_path: str = "$") -> None:
        if isinstance(obj, dict):
            for k, v in obj.items():
                _scan_json_colors(v, src_label, f"{json_path}.{k}")
        elif isinstance(obj, list):
            for idx, v in enumerate(obj):
                _scan_json_colors(v, src_label, f"{json_path}[{idx}]")
        elif isinstance(obj, str):
            s = obj.strip()
            if s.startswith("#"):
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
        _scan_json_colors(cache.json_doc(pf), str(pf.relative_to(valley_root)))

    # 1b. All Isle data JSONs under godot/assets/isle_data/*.json
    for jf in cache.isle_data_jsons():
        _scan_json_colors(cache.json_doc(jf), str(jf.relative_to(valley_root)))

    # 2. All PNGs under godot/assets/ (Pillow C ImageChops + (mtime_ns, size) cache)
    assets_dir = godot_dir / "assets"
    png_files = sorted(assets_dir.rglob("*.png"))
    if not png_files:
        errors.append("No PNG files found under godot/assets/")
    disk_cache = _load_m1_png_disk_cache()
    cache_dirty = False
    for png in png_files:
        pblack, dirty = count_opaque_pure_black_file(png, disk_cache)
        if dirty:
            cache_dirty = True
        if pblack > 0:
            errors.append(
                f"{png.relative_to(valley_root)}: contains {pblack} opaque pure-black (0,0,0,a>0) pixels"
            )
    if cache_dirty:
        _save_m1_png_disk_cache(disk_cache)

    # 3. Shaders (.gdshader & .gdshaderinc)
    shaders_dir = godot_dir / "shaders"
    shader_files = cache.shader_files()
    if not shader_files:
        errors.append("No shader files found under godot/shaders/")
    zero_vec3_re = _M1_ZERO_VEC3_RE
    zero_vec4_opaque_re = _M1_ZERO_VEC4_OPAQUE_RE
    floor_vec3_re = _M1_FLOOR_VEC3_RE

    for sh in shader_files:
        clean_sh = cache.c_stripped(sh)
        if "ALBEDO" not in clean_sh and "COLOR" not in clean_sh:
            continue
        rel_sh = str(sh.relative_to(valley_root))
        for lno, raw_line in enumerate(clean_sh.splitlines(), 1):
            if "ALBEDO" not in raw_line and "COLOR" not in raw_line:
                continue
            line = raw_line.strip()
            if not line:
                continue
            if _M1_SH_OUT_ASSIGN_RE.match(line):
                if _M1_SH_PURE_BLACK_RE.match(line):
                    errors.append(f"{rel_sh}:{lno}: pure black shader output '{line}'")
                    continue
                mv4 = zero_vec4_opaque_re.search(line)
                if mv4 and line.startswith("COLOR") and float(mv4.group(1)) > 0.0:
                    errors.append(f"{rel_sh}:{lno}: pure black vec4 shader output '{line}'")
                    continue
                if zero_vec3_re.search(line) and ("clamp(" in line or "max(" in line):
                    m_fl = floor_vec3_re.search(line)
                    if m_fl is None:
                        errors.append(
                            f"{rel_sh}:{lno}: final color clamps to vec3(0.0) without warm dark floor"
                        )
                    else:
                        fr, fg, fb = float(m_fl.group(1)), float(m_fl.group(2)), float(m_fl.group(3))
                        if fr < 0.04 or fg < 0.03 or fb < 0.03:
                            errors.append(
                                f"{rel_sh}:{lno}: dark floor vec3({fr},{fg},{fb}) below warm minimum"
                            )

    # Verify subpixel_upscale.gdshader explicitly enforces the warm dark floor
    upscale_sh = shaders_dir / "subpixel_upscale.gdshader"
    if upscale_sh.is_file():
        up_clean = cache.c_stripped(upscale_sh)
        m_up = floor_vec3_re.search(up_clean)
        if m_up is None:
            errors.append("shaders/subpixel_upscale.gdshader: missing global warm dark floor max(col, vec3(...))")
        else:
            ur, ug, ub = float(m_up.group(1)), float(m_up.group(2)), float(m_up.group(3))
            if ur < 0.045 - 1e-6 or ug < 0.035 - 1e-6 or ub < 0.032 - 1e-6:
                errors.append(
                    f"shaders/subpixel_upscale.gdshader: dark floor ({ur},{ug},{ub}) below (0.045, 0.035, 0.032)"
                )

    # 4. GDScript files in godot/scripts/*.gd
    hex_black_lit_re = _M1_HEX_BLACK_LIT_RE
    color_ctor_re = _M1_COLOR_CTOR_RE
    hsv_hsl_re = _M1_HSV_HSL_RE
    color_black_re = _M1_COLOR_BLACK_RE

    for gd in cache.gd_scripts("scripts"):
        stripped_txt = cache.stripped_text(gd)
        if "Color" not in stripped_txt and "000" not in stripped_txt:
            continue
        rel_gd = str(gd.relative_to(valley_root))
        for lno, code in enumerate(cache.stripped_lines(gd), 1):
            if "Color" not in code and "000" not in code:
                continue
            if "Color" in code and color_black_re.search(code):
                errors.append(f"{rel_gd}:{lno}: forbidden Color.BLACK")
            if "000" in code:
                for hm in hex_black_lit_re.finditer(code):
                    alpha_hex_2 = hm.group(1)
                    alpha_hex_1 = hm.group(2)
                    if alpha_hex_2 is not None and int(alpha_hex_2, 16) == 0:
                        continue
                    if alpha_hex_1 is not None and int(alpha_hex_1, 16) == 0:
                        continue
                    errors.append(f"{rel_gd}:{lno}: forbidden opaque pure-black hex literal {hm.group(0)}")
            if "Color" not in code:
                continue
            if "from_" in code:
                for hsm in hsv_hsl_re.finditer(code):
                    fn_nm = hsm.group(1)
                    hargs = [a.strip() for a in hsm.group(2).split(",") if a.strip()]
                    if len(hargs) in (3, 4):
                        if len(hargs) == 4:
                            try:
                                if float(hargs[3]) == 0.0:
                                    continue  # Allow transparent alpha 0
                            except ValueError:
                                pass
                        try:
                            val_v = float(hargs[2])
                        except ValueError:
                            val_v = None
                        try:
                            sat_v = float(hargs[1])
                        except ValueError:
                            sat_v = None
                        if val_v is not None and (val_v == 0.0 or (sat_v is not None and sat_v == 0.0 and val_v <= 0.05)):
                            errors.append(
                                f"{rel_gd}:{lno}: forbidden pure-black / zero-value Color.{fn_nm}({hsm.group(2)})"
                            )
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
def check_m2_pixel_viewport_and_font_contract(valley_root: Path, cache: Optional[_ScanCache] = None) -> List[str]:
    if cache is None:
        cache = _ScanCache(valley_root)
    errors: List[str] = []
    godot_dir = valley_root / "godot"
    proj_path = godot_dir / "project.godot"
    if not proj_path.is_file():
        return ["Missing godot/project.godot"]

    proj = parse_godot_ini(proj_path)
    disp = proj.get("display", {})
    rend = proj.get("rendering", {})

    if disp.get("window/size/viewport_width") != "1320":
        errors.append(f"project.godot viewport_width={disp.get('window/size/viewport_width')} (expected 1320)")
    if disp.get("window/size/viewport_height") != "828":
        errors.append(f"project.godot viewport_height={disp.get('window/size/viewport_height')} (expected 828)")
    if rend.get("renderer/rendering_method") != '"forward_plus"':
        errors.append(f"project.godot rendering_method={rend.get('renderer/rendering_method')} (expected \"forward_plus\")")
    if rend.get("renderer/rendering_method.web") != '"gl_compatibility"':
        errors.append(
            f"project.godot rendering_method.web={rend.get('renderer/rendering_method.web')} (expected \"gl_compatibility\")"
        )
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
        errors.append("Missing godot/scripts/main_valley_v3.gd")
    else:
        m_txt = cache.stripped_text(main_gd)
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
        # Density comes from VP_H / base_ortho_size. Check how the camera uses it.
        lines = cache.stripped_lines(main_gd)
        scopes = cache.enclosing_funcs(main_gd)

        def camera_line(function: str, pattern: str) -> bool:
            return any(
                scopes[i] == function and re.fullmatch(pattern, line.strip())
                for i, line in enumerate(lines, 1)
            )

        if not camera_line(
            "effective_ortho_size",
            r"return\s+base_ortho_size\s*\*\s*\(\s*float\(sub_viewport\.size\.y\)\s*/\s*float\(VP_H\)\s*\)",
        ):
            errors.append("main_valley_v3.gd: effective_ortho_size must preserve 16.0 px/m at every viewport height")
        if not camera_line(
            "_snap_camera_to_texel_grid",
            r"var\s+texel_world\s*(?::\s*(?:float)?)?\s*=\s*pixel_cam\.size\s*/\s*maxf\(vp_sz\.y,\s*1\.0\)",
        ):
            errors.append("main_valley_v3.gd: camera snap must derive texel size from ortho and viewport heights")

    # Verify .ttf/.otf & .import binary pixel-font contract
    font_files = sorted(list(godot_dir.rglob("*.ttf")) + list(godot_dir.rglob("*.otf")))
    font_imports = sorted(list(godot_dir.rglob("*.ttf.import")) + list(godot_dir.rglob("*.otf.import")))
    if not font_files:
        errors.append("No .ttf/.otf pixel font found under godot/")
    for ff in font_files:
        imp_p = Path(str(ff) + ".import")
        if not imp_p.is_file():
            errors.append(f"Missing .import sidecar for {ff.relative_to(valley_root)}")
    for imp in font_imports:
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
    bad_font_tokens = (
        "FONT_ANTIALIASING_GRAY",
        "FONT_ANTIALIASING_LCD",
        "SUBPIXEL_POSITIONING_AUTO",
        "SUBPIXEL_POSITIONING_ONE_HALF",
        "SUBPIXEL_POSITIONING_ONE_QUARTER",
        "HINTING_LIGHT",
        "HINTING_NORMAL",
    )
    for gd in cache.gd_scripts("scripts"):
        clean_txt = cache.stripped_text(gd)
        has_font_tok = (
            "FONT_" in clean_txt or "SUBPIXEL_" in clean_txt or "HINTING_" in clean_txt
        )
        has_font_load = ".ttf" in clean_txt or ".otf" in clean_txt or "FontFile.new(" in clean_txt
        if not has_font_tok and not has_font_load:
            continue
        rel_gd = str(gd.relative_to(valley_root))
        if has_font_tok:
            for bad_token in bad_font_tokens:
                if bad_token in clean_txt:
                    errors.append(f"{rel_gd}: forbidden non-pixel font setting {bad_token}")
        if has_font_load:
            font_loader_count += 1
            for req_setting in (
                "TextServer.FONT_ANTIALIASING_NONE",
                "TextServer.SUBPIXEL_POSITIONING_DISABLED",
                "TextServer.HINTING_NONE",
            ):
                if req_setting not in clean_txt:
                    errors.append(f"{rel_gd}: loads .ttf / FontFile without setting {req_setting}")
    if font_loader_count == 0:
        errors.append("No FontFile / .ttf loader scripts found in godot/scripts/")

    # WebGL2 / gl_compatibility shader safety contract:
    # 1. instance uniform == 0 across ALL .gdshader / .gdshaderinc (prevents WebGL2 UBO overflow)
    # 2. Zero potentially signed pow(base, exp) calls (undefined / NaN black pixels in WebGL2 / GLES3)
    # 3. Constant integer bounds on `for (int ...)` loops (prevents Windows ANGLE D3D11/FXC compile hangs)
    shader_files = cache.shader_files()
    safe_pow_wrapper_re = re.compile(
        r"^(?:max|clamp|abs|smoothstep|mix|fract|length|step|distance|saturate|exp|sqrt)\s*\("
    )
    signed_fn_re = re.compile(r"^(?:sin|cos|tan|dot)\s*\(")
    for_int_re = re.compile(r"\bfor\s*\(\s*int\s+\w+\s*=\s*([^;]+);\s*\w+\s*(?:<=|<|>=|>)\s*([^;]+);")
    const_int_re = re.compile(r"^-?\d+$")

    def _strip_outer_parens(expr: str) -> str:
        s = expr.strip()
        while s.startswith("(") and s.endswith(")"):
            depth = 0
            balanced_wrap = True
            for idx_c, ch in enumerate(s):
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
                    if depth == 0 and idx_c < len(s) - 1:
                        balanced_wrap = False
                        break
            if not balanced_wrap:
                break
            s = s[1:-1].strip()
        return s

    def _has_top_level_subtraction(expr: str) -> bool:
        depth = 0
        for idx_c, ch in enumerate(expr):
            if ch in "([{":
                depth += 1
            elif ch in ")]}":
                depth -= 1
            elif ch == "-" and depth == 0:
                prev_ch = expr[:idx_c].rstrip()[-1:] if expr[:idx_c].rstrip() else ""
                if prev_ch and prev_ch not in "+-*/,(eE":
                    return True
        return False

    for sh in shader_files:
        rel_sh = str(sh.relative_to(valley_root))
        clean_sh = cache.c_stripped(sh)
        if "uniform" in clean_sh or "for" in clean_sh:
            for lno, raw_ln in enumerate(clean_sh.splitlines(), 1):
                if "uniform" in raw_ln and _M2_INSTANCE_UNIFORM_RE.search(raw_ln):
                    errors.append(f"{rel_sh}:{lno}: forbidden 'instance uniform' breaks WebGL2 gl_compatibility UBO budget")
                if "for" in raw_ln:
                    m_for = for_int_re.search(raw_ln)
                    if m_for:
                        lo_s, hi_s = m_for.group(1).strip(), m_for.group(2).strip()
                        if not const_int_re.match(lo_s) or not const_int_re.match(hi_s):
                            errors.append(
                                f"{rel_sh}:{lno}: non-constant for-loop bounds ({lo_s} .. {hi_s}) — use constant int bounds with break/continue for Windows ANGLE FXC safety"
                            )
        if "pow" not in clean_sh:
            continue
        for _cname, lno, arg_str in extract_balanced_calls(clean_sh, ("pow",)):
            pargs = split_top_level_args(arg_str)
            if len(pargs) < 2:
                continue
            base = _strip_outer_parens(pargs[0])
            if not base or safe_pow_wrapper_re.match(base):
                continue
            if base.startswith("-") or signed_fn_re.match(base) or _has_top_level_subtraction(base):
                errors.append(
                    f"{rel_sh}:{lno}: potentially signed pow({pargs[0].strip()}, {pargs[1].strip()}) — wrap base with max(0.0, ...) / clamp(...) for WebGL2"
                )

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

    for p in (cat_p, pal_p, bp_p):
        if not p.is_file():
            errors.append(f"Missing required catalog/schema file: {p.relative_to(valley_root)}")
    if errors:
        return errors

    cat = json.loads(cat_p.read_text(encoding="utf-8"))
    cap = json.loads(cap_p.read_text(encoding="utf-8")) if cap_p.is_file() else None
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
        def _audit_primitives(prims: Any, ctx_prefix: str) -> None:
            if not isinstance(prims, list):
                return
            for pi, prim in enumerate(prims):
                if not isinstance(prim, dict):
                    continue
                for pk, pv in prim.items():
                    if (pk == "ramp" or pk.endswith("_ramp")) and isinstance(pv, str):
                        if not pv.startswith("$") and pv not in valid_ramps:
                            errors.append(
                                f"{origin} '{bid}' {ctx_prefix}[{pi}].{pk}: unknown palette ramp '{pv}'"
                            )
                _audit_primitives(prim.get("children"), f"{ctx_prefix}[{pi}].children")
                _audit_primitives(prim.get("items"), f"{ctx_prefix}[{pi}].items")

        _audit_primitives(meta.get("primitives"), "primitives")
        _audit_primitives(meta.get("parts"), "parts")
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

    # Validate optional legacy capability_defaults.json when present
    if cap is not None:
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

    # Parse legacy valley_agent_rpc_daemon.gd <-> mai_valley_acp_sdk.py when daemon is present
    daemon_p = godot_dir / "scripts/valley_agent_rpc_daemon.gd"
    sdk_p = valley_root / "tools/mai_valley_acp_sdk.py"
    if daemon_p.is_file() and sdk_p.is_file():
        daemon_txt = "\n".join(
            strip_gdscript_comment(ln) for ln in daemon_p.read_text(encoding="utf-8").splitlines()
        )
        m_exec = re.search(r"func _execute_method\([^\)]*\).*?(?=\nfunc |\Z)", daemon_txt, re.S)
        if not m_exec:
            errors.append("valley_agent_rpc_daemon.gd: could not locate func _execute_method")
        else:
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
            else:
                m_methods_arr = re.search(r'"methods"\s*:\s*\[(.*?)\]', dispatch_arms["rpc.describe"], re.S)
                if not m_methods_arr:
                    errors.append("valley_agent_rpc_daemon.gd: rpc.describe missing 'methods' array")
                else:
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

                    sdk_tree = ast.parse(sdk_p.read_text(encoding="utf-8"), filename=str(sdk_p))
                    client_cls = next(
                        (n for n in sdk_tree.body if isinstance(n, ast.ClassDef) and n.name == "MaiValleyClient"),
                        None,
                    )
                    if client_cls is None:
                        errors.append("mai_valley_acp_sdk.py: missing class MaiValleyClient")
                    else:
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
                        else:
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

                                dbody = dispatch_arms[mname] + "\n" + delegated_bodies.get(mname, "")
                                daemon_keys: Set[str] = set(re.findall(r'\b(?:params|patch|entry|spawn_entry)\.(?:get|has)\(\s*"([^"]+)"', dbody))
                                daemon_keys |= set(re.findall(r'\b(?:params|patch|entry|spawn_entry)\[\s*"([^"]+)"\s*\]', dbody))
                                daemon_keys |= (
                                    set(re.findall(r"\bparams\.([A-Za-z_][A-Za-z0-9_]*)\b", dbody)) - dict_builtin_attrs
                                )
                                if mname == "asset.spawn":
                                    daemon_keys.discard("surface_binding")

                                wire_keys, merges_arbitrary_dict = _extract_top_level_wire_keys(fn_node)
                                sdk_kwargs = [a.arg for a in fn_node.args.args if a.arg != "self"] + [
                                    a.arg for a in fn_node.args.kwonlyargs
                                ]
                                if fn_node.args.vararg is not None or fn_node.args.kwarg is not None:
                                    errors.append(f"mai_valley_acp_sdk.py:{wrapper_name}: untyped *args/**kwargs forbidden in RPC wrapper")

                                unknown_wire = wire_keys - daemon_keys
                                if unknown_wire:
                                    errors.append(
                                        f"RPC parity '{mname}' ({wrapper_name}): SDK sends wire keys {sorted(unknown_wire)} not read by daemon (daemon reads {sorted(daemon_keys)})"
                                    )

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
            mcp_legacy_only = {"donate_project", "fish"}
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
def check_m5_gdscript_compile_and_uid_gate(
    valley_root: Path, run_godot: bool, cache: Optional[_ScanCache] = None
) -> List[str]:
    if cache is None:
        cache = _ScanCache(valley_root)
    errors: List[str] = []
    godot_dir = valley_root / "godot"

    # 1. Verify .uid sidecars for every .gd in scripts/ (and tools/) and .gdshader* in shaders/
    seen_uids: Dict[str, str] = {}
    uid_targets = (
        cache.gd_scripts("scripts")
        + cache.gd_scripts("tools")
        + cache.shader_files()
    )
    for f in uid_targets:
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

    # 2. Verify [debug] gdscript/warnings/* rules in godot/project.godot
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

    # 2b. Ban item-ID substring matching (.find/.findn/.contains/.containsn or `"..." in <id>`) in agents/*.gd
    # (Prevents "cabinet"/"bonnet" matching "net" or "piano_bench" matching "piano"; use db.item_has_tag or exact allowlists.)
    agents_dir = godot_dir / "scripts" / "isle" / "agents"
    item_id_find_re = _M5_ITEM_ID_FIND_RE
    if agents_dir.is_dir():
        for ag_f in sorted(agents_dir.glob("*.gd")):
            st_txt = cache.stripped_text(ag_f)
            if "id" not in st_txt:
                continue
            rel_ag = ag_f.relative_to(valley_root).as_posix()
            for ln_no, code_ln in enumerate(cache.stripped_lines(ag_f), 1):
                if "id" in code_ln and item_id_find_re.search(code_ln):
                    errors.append(
                        f"{rel_ag}:{ln_no}: forbidden item-ID substring .find() match in agents/ "
                        "(use db.item_has_tag(...) or explicit item ID allowlist)"
                    )

    # 3. Optional / default 1-shot headless Godot --check-only compilation sweep
    # Dynamically discovers 100% live scripts/ + tools/ and compiles ALL of them in ONE Godot
    # invocation via a temporary synthetic preload() sentinel (eliminates blind spots & .godot/ races).
    if run_godot:
        mac_godot = "/Applications/Godot.app/Contents/MacOS/Godot"
        godot_bin = (
            os.environ.get("GODOT_BIN")
            or shutil.which("godot")
            or shutil.which("godot4")
            or (mac_godot if os.path.isfile(mac_godot) and os.access(mac_godot, os.X_OK) else None)
        )
        if not godot_bin:
            errors.append("--with-godot requested, but 'godot' binary was not found in PATH or GODOT_BIN")
            return errors

        all_res_scripts: List[str] = []
        for sub in ("scripts", "tools"):
            sub_dir = godot_dir / sub
            if not sub_dir.is_dir():
                continue
            for gd_p in sorted(sub_dir.rglob("*.gd")):
                if gd_p.name.startswith("_tmp_"):
                    continue
                rel_p = gd_p.relative_to(godot_dir).as_posix()
                all_res_scripts.append(f"res://{rel_p}")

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

            class_cache = godot_dir / ".godot" / "global_script_class_cache.cfg"
            imp_failed = False
            if not class_cache.is_file():
                imp_proc = subprocess.run(
                    [
                        godot_bin,
                        "--headless",
                        "--audio-driver",
                        "Dummy",
                        "--path",
                        str(godot_dir),
                        "--import",
                    ],
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=90,
                )
                if imp_proc.returncode != 0 and not class_cache.is_file():
                    imp_combined = (imp_proc.stdout + "\n" + imp_proc.stderr).strip()
                    errors.append(
                        f"Godot cold-cache --import failed (rc={imp_proc.returncode}): {imp_combined[-400:]}"
                    )
                    imp_failed = True

            if not imp_failed:
                sentinel_lines = ["extends SceneTree", ""]
                for idx_s, res_p in enumerate(all_res_scripts):
                    sentinel_lines.append(f'const _S_{idx_s} = preload("{res_p}")')
                sentinel_lines.extend(["", "func _init() -> void:", "\tquit(0)", ""])
                sentinel_path = Path(tmp_home) / "lint_compile_all_sentinel.gd"
                sentinel_path.write_text("\n".join(sentinel_lines), encoding="utf-8")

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
                        str(sentinel_path),
                    ],
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=90,
                )
                combined = (proc.stdout + "\n" + proc.stderr).strip()
                matched_err = [ln.strip() for ln in combined.splitlines() if any(m in ln for m in bad_markers)]
                if proc.returncode != 0 or matched_err:
                    detail = "; ".join(matched_err[:8]) if matched_err else combined[-400:]
                    errors.append(
                        f"Godot 1-shot --check-only failed across {len(all_res_scripts)} scripts (rc={proc.returncode}): {detail}"
                    )

    # 4. Opus M5 Gate A: Every IsleKernel registered module MUST be covered by v1 baseline or registered IsleSave migrations!
    kernel_p = godot_dir / "scripts/isle/core/isle_kernel.gd"
    save_p = godot_dir / "scripts/isle/core/isle_save.gd"
    if kernel_p.is_file() and save_p.is_file():
        k_txt = kernel_p.read_text(encoding="utf-8")
        s_txt = save_p.read_text(encoding="utf-8")
        reg_mods = set(re.findall(r'session\.register_module\s*\(\s*"([a-z0-9_]+)"', k_txt))
        v1_mods = {"tile_map", "clock", "wallet", "stamina", "pockets", "trees", "nook_miles", "onboarding"}
        mig_mods: Set[str] = set()
        mig_versions: Set[int] = set()
        # Strictly scope module discovery inside actual `register_migration(N, func(...) -> Dictionary: ...)` blocks!
        for m_blk in re.finditer(r"register_migration\s*\(\s*(\d+)\s*,\s*func\b.*?(?=\n\tregister_migration\s*\(|\nfunc\s+|\Z)", s_txt, re.S):
            mig_versions.add(int(m_blk.group(1)))
            blk_lines = [ln for ln in m_blk.group(0).splitlines() if not ln.lstrip().startswith("#")]
            blk_code = "\n".join(blk_lines)
            if "mods[" not in blk_code and "out[\"modules\"]" not in blk_code:
                continue
            for m_arr in re.finditer(r"for\s+k\s+in\s+\[([^\]]+)\]", blk_code):
                for lit in re.findall(r'"([a-z0-9_]+)"', m_arr.group(1)):
                    mig_mods.add(lit)
            for m_dir in re.finditer(r'mods\s*\[\s*"([a-z0-9_]+)"\s*\]\s*=', blk_code):
                mig_mods.add(m_dir.group(1))
        m_cur_v = re.search(r"\bconst\s+CURRENT_VERSION\s*(?::\s*int)?\s*:?=\s*(\d+)\b", s_txt)
        if m_cur_v:
            cur_v = int(m_cur_v.group(1))
            missing_vers = sorted(set(range(1, cur_v)) - mig_versions)
            if missing_vers:
                errors.append(
                    f"isle_save.gd: CURRENT_VERSION={cur_v} has non-contiguous register_migration() chain (missing {missing_vers})"
                )
        uncovered = sorted(reg_mods - (v1_mods | mig_mods))
        if uncovered:
            errors.append(
                f"isle_save.gd: IsleKernel registers module(s) {uncovered} missing from v1 baseline & register_migration() chain (would lock legacy saves read-only!)"
            )

    # 5. Opus M5 Gate B: Zero-Nintendo-Naming scan across ALL scripts/isle/**/*.gd & assets/isle_data/*.json!
    # Exempt documented English compound words (jack-o'-lantern, jingle bells, built-in jingle) that are not ACNH NPC names.
    nintendo_ban_re = _M5_NINTENDO_BAN_RE
    isle_gd_and_json: List[Path] = cache.gd_scripts("scripts/isle") + cache.isle_data_jsons()
    gate_b_files: List[Path] = list(isle_gd_and_json)
    fw_shader = godot_dir / "shaders/fireworks_sky.gdshader"
    if fw_shader.is_file():
        gate_b_files.append(fw_shader)
    for fp_m5 in gate_b_files:
        full_txt = cache.text(fp_m5)
        low = full_txt.lower()
        n_low = len(low)
        cand_hit = False
        for sub in _M5_NINTENDO_BAN_SUBSTRS:
            if sub not in low:
                continue
            sl = len(sub)
            idx_f = 0
            while True:
                p_f = low.find(sub, idx_f)
                if p_f == -1:
                    break
                bc = low[p_f - 1] if p_f > 0 else " "
                ac = low[p_f + sl] if p_f + sl < n_low else " "
                if not (("a" <= bc <= "z") or ("0" <= bc <= "9")) and not (
                    ("a" <= ac <= "z") or ("0" <= ac <= "9")
                ):
                    cand_hit = True
                    break
                idx_f = p_f + 1
            if cand_hit:
                break
        if not cand_hit:
            continue
        last_lno = -1
        prev_pos = 0
        cur_lno = 1
        rel_m5 = ""
        for m_nin in nintendo_ban_re.finditer(full_txt):
            m_start = m_nin.start()
            cur_lno += full_txt.count("\n", prev_pos, m_start)
            prev_pos = m_start
            if cur_lno == last_lno:
                continue
            ls = full_txt.rfind("\n", 0, m_start) + 1
            le = full_txt.find("\n", m_nin.end())
            if le == -1:
                le = len(full_txt)
            if "built-in jingle" in full_txt[ls:le].lower():
                continue
            last_lno = cur_lno
            if not rel_m5:
                rel_m5 = fp_m5.relative_to(godot_dir).as_posix()
            errors.append(f"godot/{rel_m5}:{cur_lno}: forbidden Nintendo name '{m_nin.group(0)}' in Isle asset/code")

    # 5b. Zero ACNH-exclusive currency term ("\u94c3\u94b1" -> "G") across ALL isle scripts & isle_data JSONs!
    acnh_currency_term = "\u94c3\u94b1"
    for p_cand in isle_gd_and_json:
        full_txt = cache.text(p_cand)
        if acnh_currency_term not in full_txt:
            continue
        rel_c = p_cand.relative_to(godot_dir)
        for lno, raw_ln in enumerate(cache.lines(p_cand), 1):
            if acnh_currency_term in raw_ln:
                errors.append(f"godot/{rel_c}:{lno}: forbidden ACNH currency term '{acnh_currency_term}' (must use 'G')")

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
    ("legacy ACNH mileage currency term (use 印记)", re.compile(r"(?:里数|里程\+|里程兑换)")),
    ("bare 里 mileage amount (use 印记)", re.compile(r"\d[\d,]*\s*里(?![程数面外头边侧屋子路])")),
)
FORBIDDEN_CONSUMER_ONLY_UI_PATTERNS: Tuple[Tuple[str, re.Pattern[str]], ...] = (
    ("keycap hint suffix (· Esc/Tab/空格/滚轮)", re.compile(r"·\s*(?:Esc|Tab|空格|滚轮)")),
    ("Shift modifier jargon", re.compile(r"\bShift\b")),
    ("angle degree symbol (°)", re.compile(r"°")),
    ("floor abbreviation (%dF)", re.compile(r"%dF")),
    ("instructional click-here helper copy", re.compile(r"点击此[^\n]{0,16}(?:即可|直接|开启|开始)")),
    ("instructional tap-here copy (点此…)", re.compile(r"点此")),
    ("instructional directional click-copy", re.compile(r"点击(?:上方|下方|左侧|右侧|此处|按钮|高亮|格位|取出|回正)")),
    ("instructional pick-and-drop tutorial copy", re.compile(r"点选[^\n]{0,24}(?:即可|投入|入锅)")),
    ("parenthetical tutorial hint", re.compile(r"[（(][^）)]*(?:点击|实时预览|保鲜)[^）)]*[）)]")),
    ("persistent mouse-button tutorial banner", re.compile(r"左键[^\n]{0,24}右键")),
    ("pseudo-OS / slogan filler", re.compile(r"(?://\s*[A-Z][A-Z0-9 _-]*\bOS\b|人机共居(?:像素世界|网关))")),
    ("parenthetical tutorial toast suffix", re.compile(r"[（(](?:点地板|点击地板|抛在鱼影|点其他位置|按住拖动)[^）)]{0,16}[）)]")),
)
WORKBENCH_DEV_ONLY_FUNCS: Set[str] = {
    "_build_dev_ui",
    "update_solar_badge",
    "_rebuild_context_pill",
    "_refresh_status_text",
    "format_acnh_8dir_badge",
}
VISIBLE_BRACKET_KEY_RE = re.compile(r"^\s*\[[^\]]{1,12}\]")


def _map_gdscript_enclosing_funcs(lines: Sequence[str], *, already_stripped: bool = False) -> Dict[int, str]:
    out: Dict[int, str] = {}
    cur = "<top>"
    for idx, raw in enumerate(lines, 1):
        code = (raw if already_stripped else strip_gdscript_comment(raw)).strip()
        if "func " in code:
            mf = _FUNC_DEF_RE.match(code)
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


def check_m6_consumer_ui_anti_slop_and_keycaps(
    valley_root: Path, cache: Optional[_ScanCache] = None
) -> List[str]:
    if cache is None:
        cache = _ScanCache(valley_root)
    errors: List[str] = []
    scripts_dir = valley_root / "godot/scripts"

    # 1. Verify PocketKeyButton overrides func _get_minimum_size() -> Vector2
    theme_p = scripts_dir / "valley_pocket_ui_theme.gd"
    if not theme_p.is_file():
        return ["Missing godot/scripts/valley_pocket_ui_theme.gd"]
    theme_txt = cache.text(theme_p)
    m_pkb = re.search(r"class\s+PocketKeyButton\s+extends\s+Button\s*:(.*?)(?=\nclass\s+|\nstatic func\s+|\Z)", theme_txt, re.S)
    if not m_pkb:
        errors.append("valley_pocket_ui_theme.gd: missing class PocketKeyButton extends Button")
    else:
        pkb_body = "\n".join(strip_gdscript_comment(ln) for ln in m_pkb.group(1).splitlines())
        if not re.search(r"\bfunc\s+_get_minimum_size\s*\(\s*\)\s*->\s*Vector2\s*:", pkb_body):
            errors.append("valley_pocket_ui_theme.gd: PocketKeyButton must override 'func _get_minimum_size() -> Vector2'")
        elif "custom_minimum_size" not in pkb_body:
            errors.append("valley_pocket_ui_theme.gd: PocketKeyButton._get_minimum_size() must preserve custom_minimum_size")

    # 2. Scan user-facing UI literals across active shared/legacy UI scripts (when present) plus ALL scripts/isle/ui/*.gd
    optional_legacy_ui_targets = [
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
        "valley_lighting_preview.gd",
        "valley_cooking_modal.gd",
        "valley_island_ledger_modal.gd",
        "valley_mailbox_modal.gd",
        "workbench_ui_base.gd",
        "workbench_history_controller.gd",
        "workbench_indoor_decor_controller.gd",
    ]
    ui_targets: List[str] = [fn for fn in optional_legacy_ui_targets if (scripts_dir / fn).is_file()]
    isle_ui_dir = scripts_dir / "isle" / "ui"
    isle_ui_files = cache.gd_scripts("scripts/isle/ui")
    if not isle_ui_dir.is_dir():
        errors.append("Missing scripts/isle/ui directory")
    else:
        for igd in isle_ui_files:
            ui_targets.append(str(igd.relative_to(scripts_dir)))

    ui_call_names = (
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
        "M.draw_stat_tile",
        "M.draw_price_tag",
        "M.draw_empty_state",
        "M.draw_rich_text_line",
    )

    for fn in ui_targets:
        fp = scripts_dir / fn
        if not fp.is_file():
            errors.append(f"Missing UI script: scripts/{fn}")
            continue
        rel_f = f"godot/scripts/{fn}"
        txt = cache.text(fp)
        code_lines = cache.stripped_lines(fp)
        func_by_line = cache.enclosing_funcs(fp) if fn == "workbench_ui_base.gd" else {}
        is_isle_ui = fn.startswith("isle/ui/")
        check_native_ctrl = is_isle_ui or fn == "valley_character_studio.gd"

        def _is_strict_consumer(line_num: int) -> bool:
            if fn == "workbench_ui_base.gd" and func_by_line.get(line_num, "") in WORKBENCH_DEV_ONLY_FUNCS:
                return False
            return True

        # LineEdit shapes text immediately. Before add_child its theme cache can
        # still use the engine font, pulling the entire system CJK font into RAM.
        if check_native_ctrl and "LineEdit.new(" in txt:
            edits = set(re.findall(r"\b(\w+)\s*:?=\s*LineEdit\.new\(", txt))
            for n, line in enumerate(code_lines):
                if ".text" not in line and ".placeholder_text" not in line:
                    continue
                match = re.match(r'''\s*(\w+)\.(?:placeholder_text|text)\s*=\s*["'][^"']*[\u3400-\u9fff]''', line)
                if not match or match[1] not in edits:
                    continue
                for later in code_lines[n + 1:]:
                    if _ANY_FUNC_DEF_LINE_RE.match(later):
                        break
                    if f"add_child({match[1]})" in later:
                        errors.append(f"{rel_f}:{n + 1}: Set Chinese input text after add_child({match[1]}) so the pixel font is active")
                        break

        # Single pass per line for native controls, strict isle/ui checks, and property assignments
        for l_idx, code_ln in enumerate(code_lines, 1):
            if not code_ln:
                continue
            if check_native_ctrl and (".new" in code_ln or "set_item_tooltip" in code_ln):
                m_nc = _M6_RAW_NATIVE_CTRL_RE.search(code_ln)
                if m_nc:
                    errors.append(
                        f"{rel_f}:{l_idx}: Forbidden unthemed Godot native UI API '{m_nc.group(0).strip()}' (use Millennium custom controls)"
                    )
            has_quote = '"' in code_ln or "'" in code_ln
            if is_isle_ui and (has_quote or "tooltip_text" in code_ln or "EASE_IN" in code_ln or "StyleBoxFlat" in code_ln):
                if not _M6_DECL_SKIP_RE.match(code_ln) and "preload(" not in code_ln:
                    if "tooltip_text" in code_ln and _M6_RAW_OS_TOOLTIP_RE.search(code_ln):
                        errors.append(
                            f"{rel_f}:{l_idx}: Forbidden raw Godot OS tooltip_text assignment in Isle UI (use _hover_chip_layer)"
                        )
                    if "EASE_IN" in code_ln and _M6_EASE_IN_RE.search(code_ln):
                        errors.append(
                            f"{rel_f}:{l_idx}: Forbidden Tween.EASE_IN in Isle UI (use ease-out / EASE_OUT)"
                        )
                    if "StyleBoxFlat" in code_ln and _M6_STYLEBOX_FLAT_RE.search(code_ln):
                        errors.append(
                            f"{rel_f}:{l_idx}: Forbidden StyleBoxFlat.new() in Isle UI (use Millennium M.draw_* / M.make_pixel_input_style)"
                        )
                    if has_quote:
                        for lit in extract_string_literals(code_ln):
                            if lit.startswith("res://") or lit.startswith("uid://"):
                                continue
                            if lit in ("nook_miles_ticket", "nook_stop", "nook_miles"):
                                continue
                            # Block leaked user:// BEFORE identifier regex skip, allowing only internal FileAccess/const path lines.
                            if "user://" in lit and not _M6_INTERNAL_USER_PATH_RE.search(code_ln):
                                errors.append(
                                    f"{rel_f}:{l_idx}: Forbidden leaked engine path 'user://' in UI literal {lit!r}"
                                )
                            if "耐久" in lit and _M6_RETIRED_DURABILITY_RE.search(lit):
                                errors.append(
                                    f"{rel_f}:{l_idx}: Forbidden retired tool durability copy in Isle UI literal {lit!r}"
                                )
                            m_ban = _M6_BANNED_RX.search(lit)
                            if m_ban:
                                errors.append(
                                    f"{rel_f}:{l_idx}: Forbidden UI/dev/brand token '{m_ban.group(0)}' in string literal {lit!r}"
                                )
                            # Apply full consumer-UI keycap/jargon audit to ALL non-identifier literals (including const tables)!
                            if not _M6_IDENT_OK_RE.match(lit) and not _M6_HEX_OK_RE.match(lit):
                                _audit_ui_string(lit, rel_f, l_idx, "ui_string_literal", True, errors, strict_consumer=True)
            if has_quote and "=" in code_ln and ("text" in code_ln or "display_label" in code_ln):
                m_prop = _M6_PROP_ASSIGN_RE.search(code_ln)
                if m_prop:
                    prop_name = m_prop.group(1) or m_prop.group(2)
                    rhs = m_prop.group(3)
                    strict_c = _is_strict_consumer(l_idx)
                    for lit in extract_string_literals(rhs):
                        _audit_ui_string(
                            lit,
                            rel_f,
                            l_idx,
                            f".{prop_name} assignment",
                            prop_name in ("display_label", "text"),
                            errors,
                            strict_consumer=strict_c,
                        )

        # Scan balanced UI text helper calls (including Millennium canvas draw helpers!)
        calls = extract_balanced_calls(txt, ui_call_names)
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
            elif cname in ("M.draw_text", "M.draw_badge_pill", "M.draw_icon_keycap", "M.draw_rich_text_line"):
                # Signature: (ci, font/rect, pos/icon, text/label/tokens, ...) -> visible string is args[3]!
                if len(args) >= 4:
                    for lit in extract_string_literals(args[3]):
                        _audit_ui_string(lit, rel_f, lno, cname, True, errors, strict_consumer=strict_c)
            elif cname in ("M.draw_module_header", "M.draw_price_tag"):
                # Signature: (ci, rect, title/price_text, ...) -> visible string is args[2]!
                if len(args) >= 3:
                    for lit in extract_string_literals(args[2]):
                        _audit_ui_string(lit, rel_f, lno, cname, True, errors, strict_consumer=strict_c)
            elif cname in ("M.draw_stat_tile", "M.draw_empty_state"):
                # Signature: (ci, rect, icon_name, label/title, value_text/subtitle, ...) -> args[3] & args[4]!
                for arg_i in (3, 4):
                    if len(args) > arg_i:
                        for lit in extract_string_literals(args[arg_i]):
                            _audit_ui_string(lit, rel_f, lno, cname, True, errors, strict_consumer=strict_c)
            else:
                if args:
                    for lit in extract_string_literals(args[0]):
                        _audit_ui_string(lit, rel_f, lno, cname, True, errors, strict_consumer=strict_c)

    # 3. Unified /kubai-icons Two-Tier Atlas (ICONS_20 / ICONS_12 / EXTRA_PIXEL_ICONS_12 / ICON_DUOTONE),
    #    Zero-Fallback Icon Resolution, IsleNookPhone.APPS, and No Direct `.get_icon(` Ratchet
    atlas_p = scripts_dir / "isle/ui/isle_pixel_icon_atlas.gd"
    mtheme_p = scripts_dir / "isle/ui/isle_millennium_theme.gd"
    phone_p = scripts_dir / "isle/ui/isle_nook_phone.gd"
    if not atlas_p.is_file() or not mtheme_p.is_file() or not phone_p.is_file():
        errors.append("Missing icon atlas / millennium theme / nook phone scripts for M6 icon gate")
    else:
        def _extract_const_dict_body(src_txt: str, const_name: str) -> Optional[str]:
            m_c = re.search(rf"const\s+{const_name}\b[^=]*=\s*\{{(.*?)\n\}}", src_txt, re.S)
            return m_c.group(1) if m_c else None

        def _extract_const_dict_keys(src_txt: str, const_name: str) -> Optional[Set[str]]:
            body = _extract_const_dict_body(src_txt, const_name)
            if body is None:
                return None
            return set(re.findall(r'^\t"([a-z0-9_]+)"\s*:', body, re.M))

        atlas_txt = cache.text(atlas_p)
        mtheme_txt = cache.text(mtheme_p)
        phone_txt = cache.text(phone_p)
        icons_20 = _extract_const_dict_keys(atlas_txt, "ICONS_20")
        icons_12_body = _extract_const_dict_body(atlas_txt, "ICONS_12")
        icons_12 = set(re.findall(r'^\t"([a-z0-9_]+)"\s*:', icons_12_body, re.M)) if icons_12_body is not None else None
        extra_12 = _extract_const_dict_keys(mtheme_txt, "EXTRA_PIXEL_ICONS_12")
        icon_duo = _extract_const_dict_keys(mtheme_txt, "ICON_DUOTONE")
        aliases_body = _extract_const_dict_body(mtheme_txt, "ICON_ALIASES") or ""
        icon_aliases = dict(re.findall(r'"([a-z0-9_]+)"\s*:\s*"([a-z0-9_]+)"', aliases_body))

        if icons_20 is None or icons_12 is None or icons_12_body is None:
            errors.append("isle_pixel_icon_atlas.gd: missing const ICONS_20 or ICONS_12")
        if extra_12 is None or icon_duo is None:
            errors.append("isle_millennium_theme.gd: missing const EXTRA_PIXEL_ICONS_12 or ICON_DUOTONE")
        if icons_20 is not None and icons_12 is not None and icons_12_body is not None and extra_12 is not None and icon_duo is not None:
            if len(icons_20) < 84:
                errors.append(
                    f"isle_pixel_icon_atlas.gd: ICONS_20 shrunk to {len(icons_20)} sprites (minimum 84 native 20x20 icons)"
                )
            if len(icons_12) < 163:
                errors.append(
                    f"isle_pixel_icon_atlas.gd: ICONS_12 shrunk to {len(icons_12)} grids (minimum 163 two-tone 12x12 icons)"
                )
            # Enforce true two-tone ('#' AND '+') on every ICONS_12 grid (zero 1-bit monochrome fallbacks)
            for m_grid in re.finditer(r'^\t"([a-z0-9_]+)"\s*:\s*\[([^\]]*)\]', icons_12_body, re.M | re.S):
                g_key, g_body = m_grid.group(1), m_grid.group(2)
                joined = "".join(re.findall(r'"([^"]*)"', g_body))
                if "#" not in joined or "+" not in joined:
                    errors.append(
                        f"isle_pixel_icon_atlas.gd: ICONS_12['{g_key}'] must use true two-tone pixels ('#' and '+')"
                    )
            for ic_k in sorted((icons_20 | icons_12 | extra_12) - icon_duo):
                errors.append(
                    f"isle_millennium_theme.gd: icon '{ic_k}' exists in atlas/extra sprites but is missing from ICON_DUOTONE"
                )
            m_apps = re.search(r"const\s+APPS\s*:?=\s*\[(.*?)\n\]", phone_txt, re.S)
            if not m_apps:
                errors.append("isle_nook_phone.gd: could not locate const APPS for M6 icon gate")
            else:
                for app_ic in re.findall(r'"icon"\s*:\s*"([a-z0-9_]+)"', m_apps.group(1)):
                    if app_ic not in icons_20:
                        errors.append(
                            f"isle_nook_phone.gd: APPS icon '{app_ic}' missing native 20x20 sprite in IslePixelIconAtlas.ICONS_20"
                        )
                    if app_ic not in icon_duo:
                        errors.append(
                            f"isle_nook_phone.gd: APPS icon '{app_ic}' missing color pair in ICON_DUOTONE"
                        )

            all_pixel_sprites = icons_20 | icons_12 | extra_12
            icon_call_specs: Dict[str, Tuple[int, Optional[int]]] = {
                "M.get_duotone_icon": (0, 1),
                "get_duotone_icon": (0, 1),
                "M.draw_icon": (2, 3),
                "draw_icon": (2, 3),
                "M.draw_icon_keycap": (2, None),
                "draw_icon_keycap": (2, None),
                "M.draw_stat_tile": (2, None),
                "draw_stat_tile": (2, None),
                "M.draw_empty_state": (2, None),
                "draw_empty_state": (2, None),
                "ButtonKey.new": (0, None),
                "MillenniumButton.new": (0, None),
                "set_icon_and_tip": (0, None),
            }
            icon_call_names = tuple(icon_call_specs.keys())

            def _extract_returned_icon_literals(expr: str) -> List[str]:
                e = expr.strip()
                m1 = _M6_ICON_LIT1_RE.fullmatch(e)
                if m1:
                    return [m1.group(1)]
                m2 = _M6_ICON_LIT2_RE.fullmatch(e)
                if m2:
                    return [x for x in (m2.group(1), m2.group(2)) if x]
                m3 = _M6_ICON_LIT3_RE.search(e)
                if m3:
                    return [m3.group(1)]
                return []

            for igd in isle_ui_files:
                rel_ig = f"godot/scripts/{igd.relative_to(scripts_dir).as_posix()}"
                ig_txt = cache.text(igd)
                ig_lines = cache.lines(igd)
                # Forbid direct legacy `.get_icon(` fallback calls in scripts/isle/ui/*.gd
                if ".get_icon(" in ig_txt:
                    for lno, code_ln in enumerate(cache.stripped_lines(igd), 1):
                        if ".get_icon(" in code_ln:
                            errors.append(
                                f"{rel_ig}:{lno}: direct `.get_icon(` call forbidden in scripts/isle/ui/ — route through IsleMillenniumTheme / IslePixelIconAtlas"
                            )
                # Validate every literal icon name & >=20px native sprite resolution
                for cname, lno, arg_str in extract_balanced_calls(ig_txt, icon_call_names):
                    if lno <= len(ig_lines) and _ANY_FUNC_DEF_LINE_RE.match(ig_lines[lno - 1]):
                        continue
                    args = split_top_level_args(arg_str)
                    ic_idx, sz_idx = icon_call_specs[cname]
                    if len(args) <= ic_idx:
                        continue
                    for lit_ic in _extract_returned_icon_literals(args[ic_idx]):
                        resolved_ic = icon_aliases.get(lit_ic, lit_ic)
                        if resolved_ic not in all_pixel_sprites:
                            errors.append(
                                f"{rel_ig}:{lno}: {cname} icon '{lit_ic}' missing from IslePixelIconAtlas (would trigger silent fallback)"
                            )
                            continue
                        if resolved_ic not in icon_duo:
                            errors.append(
                                f"{rel_ig}:{lno}: {cname} icon '{lit_ic}' missing from ICON_DUOTONE"
                            )
                        need_20 = cname in ("M.draw_empty_state", "draw_empty_state")
                        if not need_20 and sz_idx is not None and len(args) > sz_idx:
                            sz_s = args[sz_idx].strip()
                            if sz_s.isdigit() and int(sz_s) >= 20:
                                need_20 = True
                        if need_20 and resolved_ic not in icons_20:
                            errors.append(
                                f"{rel_ig}:{lno}: {cname} renders >=20px icon '{lit_ic}' missing native 20x20 sprite in ICONS_20 (would 2x-mixel upscale)"
                            )

    # 4. Strict {12, 24, 36} Pixel Font-Size Gate across UI draw/font helpers
    allowed_pixel_font_sizes = {12, 24, 36}
    font_size_call_arg_idx: Dict[str, int] = {
        "M.draw_text": 6,
        "draw_text": 6,
        "draw_string": 5,
        "draw_multiline_string": 5,
        "get_string_size": 3,
        "get_multiline_string_size": 3,
        "add_theme_font_size_override": 1,
        "make_label": 2,
        "_make_label": 2,
        "M.measure_text_px": 1,
        "measure_text_px": 1,
        "M.fit_text_px": 2,
        "fit_text_px": 2,
        "M.wrap_text_px": 2,
        "wrap_text_px": 2,
        "M.text_baseline_y": 2,
        "text_baseline_y": 2,
        "M.draw_rich_text_line": 5,
        "draw_rich_text_line": 5,
        "M.measure_rich_tokens_px": 1,
        "measure_rich_tokens_px": 1,
        "M.wrap_rich_tokens": 2,
        "wrap_rich_tokens": 2,
        "M.draw_pixel_key_badge": 4,
        "draw_pixel_key_badge": 4,
        "M.measure_pixel_key_badge": 1,
        "measure_pixel_key_badge": 1,
    }
    font_size_call_names = tuple(font_size_call_arg_idx.keys())
    font_audit_files = isle_ui_files + [
        scripts_dir / "valley_character_studio.gd",
        scripts_dir / "valley_pocket_ui_theme.gd",
        scripts_dir / "main_valley_v3.gd",
    ]
    for f_gd in font_audit_files:
        if not f_gd.is_file():
            continue
        rel_fs = f"godot/scripts/{f_gd.relative_to(scripts_dir).as_posix()}"
        fs_txt = cache.text(f_gd)
        fs_lines = cache.lines(f_gd)
        for cname, lno, arg_str in extract_balanced_calls(fs_txt, font_size_call_names):
            if lno <= len(fs_lines) and _ANY_FUNC_DEF_LINE_RE.match(fs_lines[lno - 1]):
                continue
            args = split_top_level_args(arg_str)
            arg_idx = font_size_call_arg_idx[cname]
            if len(args) <= arg_idx:
                continue
            if cname == "add_theme_font_size_override" and '"font_size"' not in args[0]:
                continue
            expr = args[arg_idx].strip()
            expr_no_str = _M6_STR_STRIP_RE.sub('""', expr) if '"' in expr else expr
            if "snap_font_size" in expr_no_str:
                continue
            for m_num in _M6_FONT_NUM_RE.finditer(expr_no_str):
                fval = int(m_num.group(1))
                if 4 <= fval <= 72 and fval not in allowed_pixel_font_sizes:
                    errors.append(
                        f"{rel_fs}:{lno}: {cname} uses non-{{12,24,36}} pixel font size {fval} (expr={expr!r})"
                    )

    # 5. Structural Anti-Slop & MaiValley Brand-Unity Gate
    project_godot_p = valley_root / "godot/project.godot"
    if not project_godot_p.is_file() or 'config/name="MaiValley"' not in cache.text(project_godot_p):
        errors.append('godot/project.godot: must declare config/name="MaiValley" (unified brand title)')

    shell_html_p = valley_root / "web/shell.html"
    if not shell_html_p.is_file():
        errors.append("web/shell.html: missing Web shell file for MaiValley brand-unity gate")
    else:
        shell_txt = cache.text(shell_html_p)
        if "<title>MaiValley</title>" not in shell_txt:
            errors.append("web/shell.html: must declare <title>MaiValley</title>")
        if "麦麦谷" in shell_txt:
            errors.append('web/shell.html: retired bilingual brand string "麦麦谷" must not appear')

    retired_structural_slop_tokens: Tuple[str, ...] = (
        "海港 · 单人漫步",
        "家园提示",
        "当前无待还房贷",
        "当前停靠：",
        "暂无存档",
        "可新建或导入",
        "为你的新家园取一个喜欢的名字",
        "小屋现货 · 即刻带走",
        "自由混搭今日现货",
        "揭顶透视",
        "揭顶开启中",
        "隐藏屋顶",
        "定格树形",
        "恢复生长",
    )
    slop_audit_files = isle_ui_files + [
        scripts_dir / "main_valley_v3.gd",
        scripts_dir / "isle/core/isle_kernel.gd",
    ]
    for s_gd in slop_audit_files:
        if not s_gd.is_file():
            continue
        s_txt = cache.text(s_gd)
        present_toks = [tok for tok in retired_structural_slop_tokens if tok in s_txt]
        if not present_toks:
            continue
        rel_sl = f"godot/scripts/{s_gd.relative_to(scripts_dir).as_posix()}"
        for lno, code_ln in enumerate(cache.stripped_lines(s_gd), 1):
            for tok in present_toks:
                if tok in code_ln:
                    errors.append(
                        f"{rel_sl}:{lno}: retired structural slop token {tok!r} must not re-enter UI"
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

    # Legacy Valley v2 scenes_data / prefabs / topology may be purged once Isle-only cutover completes.
    scenes_dir = godot_dir / "scenes_data"
    pf_p = godot_dir / "assets/ugc_prefabs/builtin_ugc_prefabs.json"
    topo_p = godot_dir / "scripts/valley_world_topology.gd"
    room_gen_p = godot_dir / "scripts/valley_room_generator.gd"
    if not scenes_dir.is_dir() or not list(scenes_dir.glob("*.json")):
        return []
    if not topo_p.is_file() or not room_gen_p.is_file() or not pf_p.is_file():
        return []

    cat = json.loads((godot_dir / "assets/catalog/block_catalog.json").read_text(encoding="utf-8"))
    bp = json.loads((godot_dir / "assets/ugc_blueprints/builtin_ugc_blueprints.json").read_text(encoding="utf-8"))
    pf = json.loads(pf_p.read_text(encoding="utf-8"))

    all_blocks: Dict[str, Dict[str, Any]] = dict(cat.get("blocks", {}))
    for bitem in bp.get("blueprints", []):
        all_blocks[str(bitem.get("id", ""))] = bitem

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
# M8: isle_data_and_modal_registry_contract
# =============================================================================
M8_MAX_MODAL_DEFS = 34
M8_MAX_PHONE_APPS = 16
M8_RETIRED_IDS: Set[str] = {"tool_slingshot", "turnip", "turnips", "tool_ladder", "diy_ladder"}
# Intentional save-migration strip allowlists for retired ladder IDs:
M8_RETIRED_LADDER_SCRIPT_ALLOWLIST: Set[str] = {
    "godot/scripts/isle/activities/isle_diy.gd",
    "godot/scripts/isle/facilities/isle_cabin.gd",
    "godot/scripts/isle/facilities/isle_home.gd",
    "godot/scripts/isle/player/isle_pockets.gd",
    "godot/scripts/isle/player/isle_tool_ring.gd",
    "godot/scripts/isle/world/isle_tile_map.gd",
}
# Known legacy cross-file ID overlaps pending Batch 2 IsleContentDB deduplication (`V-P1-09`):
M8_LEGACY_CROSS_FILE_OVERLAPS: Set[str] = {
    "hat_bopper_heart",
    "hat_bopper_star",
    "hat_lion_dance_hood",
    "hat_nye_silk_top",
    "wetsuit_leaf",
    "wetsuit_stripe",
    "seed_cosmos_white",
    "seed_hyacinth_red",
    "seed_lily_red",
    "seed_mum_red",
    "seed_pansy_red",
    "seed_rose_red",
    "seed_tulip_yellow",
    "seed_windflower_red",
}


def check_m8_isle_data_and_modal_registry_contract(
    valley_root: Path, cache: Optional[_ScanCache] = None
) -> List[str]:
    if cache is None:
        cache = _ScanCache(valley_root)
    errors: List[str] = []
    godot_dir = valley_root / "godot"
    data_dir = godot_dir / "assets/isle_data"
    if not data_dir.is_dir():
        return ["Missing godot/assets/isle_data directory"]

    json_docs: Dict[str, Any] = {}
    for jf in cache.isle_data_jsons():
        try:
            doc = cache.json_doc(jf)
        except ValueError as exc:
            errors.append(f"assets/isle_data/{jf.name}: invalid JSON ({exc})")
            continue
        if not isinstance(doc, dict):
            errors.append(f"assets/isle_data/{jf.name}: root must be a JSON object")
            continue
        json_docs[jf.name] = doc

    required_files = (
        "items_core.json",
        "recipes_diy.json",
        "nook_miles.json",
        "critters_fish.json",
        "critters_bugs.json",
        "critters_sea.json",
        "clothing_m5.json",
        "m6_eval_concert.json",
        "m7_flora_farm_cafe.json",
        "m8_seasonal_events.json",
        "villagers_pool.json",
    )
    for req_fn in required_files:
        if req_fn not in json_docs:
            errors.append(f"assets/isle_data/{req_fn}: missing required Isle data file")
    if errors:
        return errors

    # 1. Within-file ID uniqueness across ID-keyed collections (excluding dye-variant lists like stall_daily_catalog)
    unique_list_keys: Dict[str, Tuple[str, ...]] = {
        "clothing_m5.json": ("garments",),
        "construction.json": ("bridges", "inclines"),
        "critters_bugs.json": ("bugs",),
        "critters_fish.json": ("fish",),
        "critters_sea.json": ("sea_creatures",),
        "m6_eval_concert.json": ("songs", "items"),
        "m7_flora_farm_cafe.json": ("terraforming_permits", "cooking_recipes"),
        "m8_seasonal_events.json": ("events", "diy_recipes", "reactions"),
        "mystery_islands.json": ("archetypes",),
        "nook_miles.json": ("arrival_guide_steps", "milestones", "miles_plus_pool"),
        "recipes_diy.json": ("recipes",),
        "town_hall.json": ("ordinances", "reactions"),
        "villagers_pool.json": ("villagers",),
    }
    for fname, keys in unique_list_keys.items():
        doc = json_docs.get(fname)
        if not isinstance(doc, dict):
            continue
        for list_k in keys:
            arr = doc.get(list_k)
            if not isinstance(arr, list):
                continue
            seen_ids: Set[str] = set()
            for idx_e, entry in enumerate(arr):
                if not isinstance(entry, dict):
                    continue
                eid = str(entry.get("id", "")).strip()
                if not eid:
                    errors.append(f"assets/isle_data/{fname}:{list_k}[{idx_e}] missing id")
                elif eid in seen_ids:
                    errors.append(f"assets/isle_data/{fname}:{list_k} duplicate id '{eid}'")
                else:
                    seen_ids.add(eid)

    # 2. Build unified IsleContentDB item namespace + check cross-file collisions, durability_max == 0,
    #    retired IDs, NO "unsellable" on keepsake/plinth furniture, habitat metadata, and biome_filter values.
    all_item_ids: Set[str] = set()
    item_sources: Dict[str, List[str]] = {}
    items_core_map: Dict[str, Dict[str, Any]] = {}
    valid_habitat_kinds: Set[str] = {"aquarium", "terrarium", "koi_basin", "cooler", "cage"}
    valid_biome_filters: Set[str] = {"", "lake", "island"}

    def _register_item(iid: str, meta: Any, src: str) -> None:
        if not iid:
            return
        all_item_ids.add(iid)
        item_sources.setdefault(iid, []).append(src)
        if iid in M8_RETIRED_IDS:
            errors.append(f"assets/isle_data/{src}: forbidden retired item id '{iid}'")
        if isinstance(meta, dict):
            if src == "items_core.json" or meta.get("category") == "tool" or "durability_max" in meta:
                dmax = meta.get("durability_max", 0)
                if isinstance(dmax, bool) or not isinstance(dmax, int) or dmax != 0:
                    errors.append(
                        f"assets/isle_data/{src}: item '{iid}' has durability_max={dmax} (must be 0 / unbreakable)"
                    )
            tags_v = meta.get("tags", [])
            tags_set = {str(t) for t in tags_v} if isinstance(tags_v, list) else set()
            if iid.startswith("furn_keepsake_") or iid == "furn_gallery_plinth":
                if "unsellable" in tags_set:
                    errors.append(
                        f"assets/isle_data/{src}: placeable item '{iid}' must NOT have 'unsellable' tag "
                        f"(use sell_price:0 + 'no_sell'/'keepsake')"
                    )
                sp_k = meta.get("sell_price", 0)
                if isinstance(sp_k, bool) or not isinstance(sp_k, int) or sp_k != 0:
                    errors.append(
                        f"assets/isle_data/{src}: keepsake/exhibition item '{iid}' has sell_price={sp_k} (must be 0)"
                    )
            if "habitat_kind" in meta or "habitat_cap" in meta:
                hk = str(meta.get("habitat_kind", "")).strip().lower()
                hc = meta.get("habitat_cap", 0)
                if hk not in valid_habitat_kinds:
                    errors.append(
                        f"assets/isle_data/{src}: item '{iid}' has invalid habitat_kind={hk!r}"
                    )
                if isinstance(hc, bool) or not isinstance(hc, int) or hc < 1 or hc > 12:
                    errors.append(
                        f"assets/isle_data/{src}: item '{iid}' has invalid habitat_cap={hc!r} (expected 1..12)"
                    )
            if "biome_filter" in meta:
                bf = str(meta.get("biome_filter", "")).strip().lower()
                if bf not in valid_biome_filters:
                    errors.append(
                        f"assets/isle_data/{src}: item '{iid}' has invalid biome_filter={bf!r} (expected 'lake'|'island')"
                    )

    for iid, meta in json_docs["items_core.json"].get("items", {}).items():
        if isinstance(meta, dict):
            items_core_map[str(iid)] = meta
        _register_item(str(iid), meta, "items_core.json")

    for cf_name, cf_key, model_prefix in (
        ("critters_fish.json", "fish", "model_"),
        ("critters_bugs.json", "bugs", "model_"),
        ("critters_sea.json", "sea_creatures", ""),
    ):
        for entry in json_docs[cf_name].get(cf_key, []):
            if isinstance(entry, dict) and entry.get("id"):
                cid = str(entry["id"])
                _register_item(cid, entry, cf_name)
                if model_prefix:
                    all_item_ids.add(f"{model_prefix}{cid}")

    for v_entry in json_docs["villagers_pool.json"].get("villagers", []):
        if isinstance(v_entry, dict) and v_entry.get("id"):
            all_item_ids.add(f"photo_{v_entry['id']}")

    for g_entry in json_docs["clothing_m5.json"].get("garments", []):
        if isinstance(g_entry, dict) and g_entry.get("id"):
            _register_item(str(g_entry["id"]), g_entry, "clothing_m5.json")

    for m6_item in json_docs["m6_eval_concert.json"].get("items", []):
        if isinstance(m6_item, dict) and m6_item.get("id"):
            _register_item(str(m6_item["id"]), m6_item, "m6_eval_concert.json")

    for m7_k, m7_v in json_docs["m7_flora_farm_cafe.json"].get("items", {}).items():
        _register_item(str(m7_k), m7_v, "m7_flora_farm_cafe.json")

    for m8_k, m8_v in json_docs["m8_seasonal_events.json"].get("items", {}).items():
        _register_item(str(m8_k), m8_v, "m8_seasonal_events.json")

    for iid, srcs in sorted(item_sources.items()):
        if len(srcs) > 1 and iid not in M8_LEGACY_CROSS_FILE_OVERLAPS:
            errors.append(f"assets/isle_data: duplicate item id '{iid}' across {srcs}")

    # 3. Validate all recipe outputs & ingredient FKs across DIY + cooking + M8 seasonal recipes
    recipe_sources = (
        ("recipes_diy.json", "recipes"),
        ("m7_flora_farm_cafe.json", "cooking_recipes"),
        ("m8_seasonal_events.json", "diy_recipes"),
    )
    seen_recipe_ids: Set[str] = set()
    for r_fname, r_key in recipe_sources:
        for r_entry in json_docs[r_fname].get(r_key, []):
            if not isinstance(r_entry, dict):
                continue
            rid = str(r_entry.get("id", "")).strip()
            if not rid:
                continue
            if rid in M8_RETIRED_IDS:
                errors.append(f"assets/isle_data/{r_fname}: forbidden retired recipe id '{rid}'")
            if rid in seen_recipe_ids:
                errors.append(f"assets/isle_data/{r_fname}: duplicate recipe id '{rid}' across data files")
            seen_recipe_ids.add(rid)

            out_id = str(
                r_entry.get(
                    "output",
                    r_entry.get("output_id", r_entry.get("result_id", r_entry.get("item_id", ""))),
                )
            ).strip()
            if not out_id:
                errors.append(f"assets/isle_data/{r_fname}: recipe '{rid}' missing output item id")
            elif out_id not in all_item_ids:
                errors.append(f"assets/isle_data/{r_fname}: recipe '{rid}' references unknown output item '{out_id}'")

            ings = r_entry.get("ingredients", {})
            if isinstance(ings, dict):
                ing_pairs = list(ings.items())
            elif isinstance(ings, list):
                ing_pairs = [
                    (str(x.get("id", x.get("item_id", ""))), x.get("qty", 1))
                    for x in ings
                    if isinstance(x, dict)
                ]
            else:
                ing_pairs = []
            if not ing_pairs:
                errors.append(f"assets/isle_data/{r_fname}: recipe '{rid}' has empty ingredients")
            for ing_id, qty in ing_pairs:
                ing_s = str(ing_id).strip()
                if not ing_s:
                    continue
                if isinstance(qty, bool) or not isinstance(qty, (int, float)) or qty <= 0:
                    errors.append(f"assets/isle_data/{r_fname}: recipe '{rid}' ingredient '{ing_s}' has non-positive qty={qty}")
                if ing_s not in all_item_ids:
                    errors.append(
                        f"assets/isle_data/{r_fname}: recipe '{rid}' references unknown ingredient '{ing_s}'"
                    )

    # 3b. Validate harvest_feast course FKs (incl. lake_ingredients & lake_secret_item alternates)
    for ev_entry in json_docs["m8_seasonal_events.json"].get("events", []):
        if not isinstance(ev_entry, dict) or ev_entry.get("id") != "harvest_feast":
            continue
        for c_entry in ev_entry.get("courses", []):
            if not isinstance(c_entry, dict):
                continue
            cid = str(c_entry.get("id", "")).strip()
            for ing_field in ("ingredients", "lake_ingredients"):
                imap = c_entry.get(ing_field)
                if isinstance(imap, dict):
                    for ik, iqty in imap.items():
                        iks = str(ik).strip()
                        if iks not in all_item_ids:
                            errors.append(
                                f"assets/isle_data/m8_seasonal_events.json: harvest_feast.{cid}.{ing_field} unknown item '{iks}'"
                            )
                        if isinstance(iqty, bool) or not isinstance(iqty, (int, float)) or iqty <= 0:
                            errors.append(
                                f"assets/isle_data/m8_seasonal_events.json: harvest_feast.{cid}.{ing_field}['{iks}'] non-positive qty={iqty}"
                            )
            for item_field in ("secret_item", "lake_secret_item", "reward_item", "grand_bonus_item"):
                ival = str(c_entry.get(item_field, "")).strip()
                if ival and ival not in all_item_ids:
                    errors.append(
                        f"assets/isle_data/m8_seasonal_events.json: harvest_feast.{cid}.{item_field} unknown item '{ival}'"
                    )
            for any_id in c_entry.get("any_of", []) if isinstance(c_entry.get("any_of"), list) else []:
                any_s = str(any_id).strip()
                if any_s and any_s not in all_item_ids:
                    errors.append(
                        f"assets/isle_data/m8_seasonal_events.json: harvest_feast.{cid}.any_of unknown item '{any_s}'"
                    )
            for u_rid in c_entry.get("unlock_recipes", []) if isinstance(c_entry.get("unlock_recipes"), list) else []:
                u_rs = str(u_rid).strip()
                if u_rs and u_rs not in seen_recipe_ids:
                    errors.append(
                        f"assets/isle_data/m8_seasonal_events.json: harvest_feast.{cid}.unlock_recipes unknown recipe '{u_rs}'"
                    )

    # Check retired IDs in raw JSON keys/values of miles & shops
    for fname in ("nook_miles.json", "items_core.json", "recipes_diy.json"):
        raw_txt = cache.text(data_dir / fname)
        for r_id in sorted(M8_RETIRED_IDS):
            if r_id in raw_txt and re.search(rf'"{re.escape(r_id)}"', raw_txt):
                errors.append(f"assets/isle_data/{fname}: forbidden retired item reference '{r_id}'")

    # 4. MILES_CATALOG items in isle_nook_stop.gd must exist and have sell_price == 0
    nook_stop_p = godot_dir / "scripts/isle/facilities/isle_nook_stop.gd"
    if not nook_stop_p.is_file():
        errors.append("Missing scripts/isle/facilities/isle_nook_stop.gd")
    else:
        ns_txt = nook_stop_p.read_text(encoding="utf-8")
        m_mc = re.search(r"const\s+MILES_CATALOG\b.*?=\s*\[(.*?)\n\]", ns_txt, re.S)
        if not m_mc:
            errors.append("isle_nook_stop.gd: could not locate const MILES_CATALOG")
        else:
            mc_body = m_mc.group(1)
            for m_item in re.finditer(r'"item_id"\s*:\s*"([^"]+)"', mc_body):
                mc_iid = m_item.group(1)
                if mc_iid not in items_core_map:
                    errors.append(f"isle_nook_stop.gd: MILES_CATALOG item_id '{mc_iid}' missing from items_core.json")
                else:
                    mc_meta = items_core_map[mc_iid]
                    sp = int(mc_meta.get("sell_price", 0))
                    if sp != 0:
                        errors.append(
                            f"isle_nook_stop.gd: MILES_CATALOG item '{mc_iid}' has sell_price={sp} (must be 0 to prevent infinite Bells loop)"
                        )
                    mc_tags = mc_meta.get("tags", [])
                    if (
                        (mc_meta.get("category") == "furniture" or "place" in mc_meta)
                        and isinstance(mc_tags, list)
                        and "unsellable" in mc_tags
                    ):
                        errors.append(
                            f"isle_nook_stop.gd: MILES_CATALOG placeable furniture '{mc_iid}' must NOT carry 'unsellable' tag"
                        )
            for pack in re.findall(r'\{[^{}]*"kind"\s*:\s*"recipe_pack"[^{}]*\}', mc_body):
                ids = re.search(r'"recipes"\s*:\s*\[([^\]]*)\]', pack)
                recipes = re.findall(r'"([^"]+)"', ids[1]) if ids else []
                if not recipes or len(set(recipes)) != len(recipes):
                    errors.append("MILES_CATALOG recipe_pack requires a nonempty unique recipes array")
                for rid in recipes:
                    if rid not in seen_recipe_ids:
                        errors.append(f"MILES_CATALOG recipe_pack '{rid}' missing from recipes_diy.json")
            for m_rec in re.finditer(r'"recipe_id"\s*:\s*"([^"]+)"', mc_body):
                mc_rid = m_rec.group(1)
                if mc_rid not in seen_recipe_ids:
                    errors.append(f"isle_nook_stop.gd: MILES_CATALOG recipe_id '{mc_rid}' missing from DIY recipes")

    # 5. MODAL_DEFS <= 34 and every script path exists in isle_ui_root.gd
    ui_root_p = godot_dir / "scripts/isle/ui/isle_ui_root.gd"
    if not ui_root_p.is_file():
        errors.append("Missing scripts/isle/ui/isle_ui_root.gd")
    else:
        ur_txt = ui_root_p.read_text(encoding="utf-8")
        m_md = re.search(r"const\s+MODAL_DEFS\s*:\s*Dictionary\s*=\s*\{(.*?)\n\}", ur_txt, re.S)
        if not m_md:
            errors.append("isle_ui_root.gd: could not locate const MODAL_DEFS")
        else:
            md_entries = re.findall(
                r'"([a-z0-9_]+)"\s*:\s*\[\s*"(res://[^"]+)"\s*,\s*"([^"]+)"\s*\]',
                m_md.group(1),
            )
            if len(md_entries) > M8_MAX_MODAL_DEFS:
                errors.append(
                    f"isle_ui_root.gd: MODAL_DEFS has {len(md_entries)} entries (exceeds cap {M8_MAX_MODAL_DEFS})"
                )
            seen_mkeys: Set[str] = set()
            for mkey, res_path, _cls_name in md_entries:
                if mkey in seen_mkeys:
                    errors.append(f"isle_ui_root.gd: duplicate MODAL_DEFS key '{mkey}'")
                seen_mkeys.add(mkey)
                disk_p = godot_dir / res_path[len("res://") :]
                if not disk_p.is_file():
                    errors.append(f"isle_ui_root.gd: MODAL_DEFS['{mkey}'] script '{res_path}' does not exist on disk")

    # 6. APPS <= 16 and unique app IDs in isle_nook_phone.gd
    phone_p = godot_dir / "scripts/isle/ui/isle_nook_phone.gd"
    if not phone_p.is_file():
        errors.append("Missing scripts/isle/ui/isle_nook_phone.gd")
    else:
        ph_txt = phone_p.read_text(encoding="utf-8")
        m_apps = re.search(r"const\s+APPS\s*:?=\s*\[(.*?)\n\]", ph_txt, re.S)
        if not m_apps:
            errors.append("isle_nook_phone.gd: could not locate const APPS")
        else:
            app_ids = re.findall(r'"id"\s*:\s*"([^"]+)"', m_apps.group(1))
            if len(app_ids) > M8_MAX_PHONE_APPS:
                errors.append(
                    f"isle_nook_phone.gd: APPS has {len(app_ids)} entries (exceeds cap {M8_MAX_PHONE_APPS})"
                )
            if len(app_ids) != len(set(app_ids)):
                errors.append("isle_nook_phone.gd: duplicate app id in APPS")

    # 7. Preserve 700 印记/day daily card cap (3 cards <= 200 印记 each + 100 full-clear bonus)
    for mp_entry in json_docs["nook_miles.json"].get("miles_plus_pool", []):
        if not isinstance(mp_entry, dict):
            continue
        mp_id = str(mp_entry.get("id", "")).strip()
        mp_rew = mp_entry.get("reward", 200)
        if isinstance(mp_rew, bool) or not isinstance(mp_rew, int) or mp_rew <= 0 or mp_rew > 200:
            errors.append(
                f"assets/isle_data/nook_miles.json: miles_plus_pool '{mp_id}' has reward={mp_rew} (must be 1..200 to preserve 700/day cap)"
            )

    # 8. Retired tool_ladder / diy_ladder must not appear in runtime scripts outside save-migration strips
    # 9. Native-only APIs (HTTPClient.new/connect_to_host, TCPServer, StreamPeerTCP, UDPServer,
    #    WorkerThreadPool, OS.execute, OS.shell_open) in runtime scripts require an explicit Web guard
    scripts_root = godot_dir / "scripts"
    retired_ladder_re = _M8_RETIRED_LADDER_RE
    native_api_re = _M8_NATIVE_API_RE
    web_guard_re = _M8_WEB_GUARD_RE
    if scripts_root.is_dir():
        for gd_p in cache.gd_scripts("scripts"):
            rel_gd = f"godot/{gd_p.relative_to(godot_dir).as_posix()}"
            code_joined = cache.stripped_text(gd_p)
            has_ladder = (rel_gd not in M8_RETIRED_LADDER_SCRIPT_ALLOWLIST) and ("ladder" in code_joined)
            has_native_hint = any(tok in code_joined for tok in _M8_NATIVE_API_HINTS)
            if not has_ladder and not has_native_hint:
                continue
            code_lines = cache.stripped_lines(gd_p)
            if has_ladder:
                for lno, cln in enumerate(code_lines, 1):
                    if "ladder" in cln:
                        m_lad = retired_ladder_re.search(cln)
                        if m_lad:
                            errors.append(
                                f"{rel_gd}:{lno}: Forbidden retired ladder id {m_lad.group(0)} outside migration strip allowlist"
                            )
            if has_native_hint:
                native_hit_lno = 0
                native_hit_tok = ""
                for lno, cln in enumerate(code_lines, 1):
                    m_nat = native_api_re.search(cln)
                    if m_nat:
                        native_hit_lno = lno
                        native_hit_tok = m_nat.group(0).strip()
                        break
                if native_hit_lno > 0 and not web_guard_re.search(code_joined):
                    errors.append(
                        f"{rel_gd}:{native_hit_lno}: Native-only API '{native_hit_tok}' requires OS.has_feature(\"web\") or ValleyDesktopCaps guard"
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
        raise FileNotFoundError(f"Could not find godot/project.godot under {p}")
    here = Path(__file__).resolve().parent.parent
    if (here / "godot/project.godot").is_file():
        return here
    raise FileNotFoundError(f"Could not locate godot/project.godot relative to {__file__}")


def run_all_checks(
    repo_root: Optional[Path] = None,
    *,
    with_godot: Optional[bool] = None,
    only_checks: Optional[Set[str]] = None,
) -> Dict[str, Any]:
    t0 = time.perf_counter()
    valley_root = resolve_valley_root(repo_root)
    if with_godot is None:
        mac_godot = "/Applications/Godot.app/Contents/MacOS/Godot"
        godot_available = bool(
            os.environ.get("GODOT_BIN")
            or shutil.which("godot")
            or shutil.which("godot4")
            or (os.path.isfile(mac_godot) and os.access(mac_godot, os.X_OK))
        )
        run_godot = godot_available
    else:
        run_godot = bool(with_godot)

    cache = _ScanCache(valley_root)
    check_table: List[Tuple[str, str, Callable[[], List[str]]]] = [
        ("M1", "pure_black_floor", lambda: check_m1_pure_black_floor(valley_root, cache)),
        ("M2", "pixel_viewport_and_font_contract", lambda: check_m2_pixel_viewport_and_font_contract(valley_root, cache)),
        ("M4", "catalog_capability_rpc_sdk_parity", lambda: check_m4_catalog_capability_rpc_sdk_parity(valley_root)),
        ("M5", "gdscript_compile_and_uid_gate", lambda: check_m5_gdscript_compile_and_uid_gate(valley_root, run_godot, cache)),
        ("M6", "consumer_ui_anti_slop_and_keycaps", lambda: check_m6_consumer_ui_anti_slop_and_keycaps(valley_root, cache)),
        ("M7", "scene_topology_and_budgets", lambda: check_m7_scene_topology_and_budgets(valley_root)),
        ("M8", "isle_data_and_modal_registry_contract", lambda: check_m8_isle_data_and_modal_registry_contract(valley_root, cache)),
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
        "numpy_fast_path": _np is not None,
        "total_errors": total_errors,
        "elapsed_s": elapsed_s,
        "checks": results,
    }


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Verify Mai Valley v3 mechanical contracts (M1–M8).")
    parser.add_argument("--repo-root", type=Path, default=None, help="Repository root directory path.")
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
    parser.add_argument("--only", nargs="*", default=None, help="Run only specific check IDs (e.g. M1 M4 M8).")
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
        if report["pil_fast_path"] and report.get("numpy_fast_path"):
            img_tag = "pillow+numpy"
        elif report["pil_fast_path"]:
            img_tag = "pillow-c"
        else:
            img_tag = "stdlib-png"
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
