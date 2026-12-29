#!/usr/bin/env python3
"""Deterministic generator for MaiValley's Millennium pixel brand assets & Web loader font subset.

Produces:
  1. `valley/godot/assets/ui/maivalley_icon.png` (256x256, exact 8x nearest-neighbor 32x32 pixel art)
  2. `icon.svg` (crisp pixel-grid SVG replacing the default blue Godot robot)
  3. `valley/godot/assets/ui/maivalley_boot_splash.png` (520x232, exact 2x Millennium hardware console plaque
     on `#EDE4D3` warm linen with rasterized `fusion-pixel-12px-zh_hans.ttf` bitmap glyphs)
  4. WOFF1 base64 subset of `fusion-pixel-12px-zh_hans.ttf` for `valley/web/shell.html` (`--print-woff-b64`
     or `--inject-shell`) so the Web loading UI renders in the exact same 12px/24px pixel font at 0 ms.

Strictly enforces `pure_black_px == 0` across all generated images and zero third-party Python dependencies.
"""

from __future__ import annotations

import argparse
import base64
from pathlib import Path
import re
import struct
from typing import Dict, Iterable, List, Optional, Sequence, Set, Tuple
import zlib

REPO_ROOT = Path(__file__).resolve().parents[2]
GODOT_DIR = REPO_ROOT / "valley" / "godot"
FONT_TTF_PATH = GODOT_DIR / "assets" / "fonts" / "fusion-pixel-12px-zh_hans.ttf"
UI_ASSETS_DIR = GODOT_DIR / "assets" / "ui"
ICON_PNG_PATH = UI_ASSETS_DIR / "maivalley_icon.png"
ROBIN_MARK_PNG_PATH = UI_ASSETS_DIR / "maivalley_robin_mark.png"
TITLE_WORDMARK_PNG_PATH = UI_ASSETS_DIR / "maivalley_title_wordmark.png"
SPLASH_PNG_PATH = UI_ASSETS_DIR / "maivalley_boot_splash.png"
ROOT_ICON_SVG_PATH = REPO_ROOT / "icon.svg"
SHELL_HTML_PATH = REPO_ROOT / "valley" / "web" / "shell.html"

# Candidate A (春枝知更 · Plump Robin Perched on Spring Leafy Twig), exact 48x48 RGBA8 lossless PNG (pure_black_px == 0).
ROBIN_MARK_48_PNG_B64 = (
    "iVBORw0KGgoAAAANSUhEUgAAADAAAAAwCAYAAABXAvmHAAAAAXNSR0IArs4c6QAABUpJREFUaIHtmGtsFFUYhp9CA5U7KlJkF2fblWBTYkiDBUmxEkkQQUHRRKgi0BR/qBgkAlGSKppITLj5Q0ACCSkJKZYWaqLSSMENhVaaVCFY1+3O0i5dSC8UaLa0AuOP7QwzOzN7mbaQ6L6/zpzLnOf9vnPmciChhBJKKKH/s5Lu52Qz7IJkVH+2yWeZ474YkME/Wj3fsH3r3uNId25bMjLgBmbYBckMXC2/10fxCTdnfJ64mAZZJotBscLLemPOZGYKTsNlZqYBNWBF09NHxGViwAzEE32/12d5nmTLI/tJSzZ+TaaQSf7cpwDYuuMVAF5ffFAal3QbgD1u8839QA3MT+kgU8gEoCBjDHsudgDQ3eahaG+20q8lP1kq/dt4cz8QA/NTOpRyzZqZSjlveCfdbR7lOtjmB2DPlomwHkMT/f4YzVG9rF6dm4EtTVDa/F4fBRljDMcFL4Vgf3/oBk/PGA1AwfrLSvuAZ0AG/3TdEqXuaLkr6jgZXFZ7USsFpZ2AObRa/ZKBHLsgqcHVOlru4slJjyjXcgbCwQEqS7xsG5IS18usTxkIj3pjoB0Av68RAG/zNfaveYllXxYzfmxKCHx4pyG4VVnOgDrq4eBGqneHIj5+bAqbMkYBIfC63vbKISGD8X5K9HkPxAIvNga42XOHY5+9yYvv72Ppn61KW9na2QQv+TlV3szpOOHBogF19P2+RjbtOxCx/8oX5irlsrWzrUxpqj5loOpMaAFsXvm2pl5sDBj27xY9ujp5M6/puQWCU4o3C3EbiPTEMQNvvdHD4XemxztVTOrXN7Fj0gRdndgY4Hp7l2F/9aP0+dfSOFQngU+fpUiK2UBW7yMzCPgbRGzpDtOIy2r2XacLOG6y7oc9YVNMrK6TOOJy9d8mzgr7f3132RylXH/eDYSWBsCjo4Zoxjb4rivl42tnM9ThjLj++yJDx1l2QVowyxlx4KTHRivlkhN/AChL5ZSn5l7HH3dFhbcafTDIQJZdkNTRBuNnfH3DVaakj2f5V9+w3ODG3V29b9zcPBALNW1q+MoSL6Q74ifvleESCgc2W+sL5713DzSSVhQCECzM11RXlng5lO6wHH0wWELRlk+4mW/LS6NOEuy8qaur/qWKffuLY4LPXLhA2Y8Xyn/Q9DfMgFnEX/71c6YCnsAVjuRsA+CtRavYXbSdYSNGRoVWgwMR4dXQhaUroHfew23XpNqq08o4nYHaJl/S4MFOacrjQwGob+7mY88WTR/nhFSmHcjj3IaKEETehxLA7qLtptAA86b18Nd3O7l7dRBlXjEivAwdTYYZqPF5kiB0tBEOD1BRdZ5zGyqQI6FEstdI8c5FnK34ia3ltzTj5k1bRPbiybh2mb+sIsGLYktsBgCCU6cQfiNP4Aqi2MKFmg5d/1y7ILX7mpTr6lI3d68OouMf4yOeXJNz0tawa3lOQBO0qAbkwc4JqZqbXKjp4NaR3xjZdFkD8UXhUs3Y7PxlZKOXwymw7hPz76KNm4s5VlZHRnYqF6uv0NbWSeBSF0knz+vgIcoPTdazs6TU5c8oN5C1Y9VzkYbhGNuCeG2cYVv13oNMnDMTW1oafq8XW1qaYb8PGtrZmf6wxtjgO7c5GXYAbGggUmSN5PdG/iUURf0ng7vWz+Qsm3LtcNh0fYzMbdxcjEv1ya0zkGsXpEjQ4bAynLtWD+npjv9j1zk0dBpnZu7n78/i6U5WTGgMGMGrgdWRdNf6owK6LPwi5sRwsKu+r47ACFiOrhY42RJgPHCxSNc5R3BKchrDIzwQwAOiHMEpxZLKhBL6D+hfasNr4x7kZvYAAAAASUVORK5CYII="
)

# Mandatory character inventory covering `shell.html` loader, stages, errors, drop banner, and common notices.
WEB_LOADER_EXTRA_CHARS = (
    "麦谷海湾与家园网页版正在准备下载加载唤醒引擎岛屿资源选档台"
    "当前浏览器不支持画布请启用后刷新页面未能启动重新松开鼠标即可导入存档"
    "缺少运行所需特性清单格式无效不支持的压缩版本过旧原生流式解压升级至最新或再试"
    "分片大小校验失败实际字节声明可能是切换传输中断已更新过期检查网络重试"
    "总超出站点缓存不一致获取解压后损坏异常连接超时离线空间不足读取写入完成就绪"
    "桌游咖啡馆港务灯塔木工角色搭档生活四季潮汐晴雨雪风"
    "·…—：「」『』【】（）《》，。！？、；：％／＋－×"
)


def hex_rgba(hex_code: str, alpha: int = 255) -> Tuple[int, int, int, int]:
    s = hex_code.lstrip("#")
    r = int(s[0:2], 16)
    g = int(s[2:4], 16)
    b = int(s[4:6], 16)
    if alpha > 0 and r == 0 and g == 0 and b == 0:
        raise ValueError(f"Forbidden pure black color: {hex_code}")
    return (r, g, b, alpha)


def blend_over(
    dst: Tuple[int, int, int, int],
    src: Tuple[int, int, int, int],
) -> Tuple[int, int, int, int]:
    sa = src[3]
    if sa <= 0:
        return dst
    if sa >= 255 or dst[3] <= 0:
        return src
    inv = 255 - sa
    out_a = sa + (dst[3] * inv + 127) // 255
    out_r = (src[0] * sa + dst[0] * dst[3] * inv // 255 + out_a // 2) // max(1, out_a)
    out_g = (src[1] * sa + dst[1] * dst[3] * inv // 255 + out_a // 2) // max(1, out_a)
    out_b = (src[2] * sa + dst[2] * dst[3] * inv // 255 + out_a // 2) // max(1, out_a)
    if out_a > 0 and out_r == 0 and out_g == 0 and out_b == 0:
        out_r, out_g, out_b = 35, 25, 24
    return (out_r, out_g, out_b, out_a)


class PixelCanvas:
    """Integer RGBA8 pixel canvas with nearest-neighbor scaling and PNG/SVG export."""

    def __init__(self, width: int, height: int, bg: Tuple[int, int, int, int] = (0, 0, 0, 0)) -> None:
        self.width = width
        self.height = height
        self.pixels: List[Tuple[int, int, int, int]] = [bg] * (width * height)

    def set_px(self, x: int, y: int, col: Tuple[int, int, int, int]) -> None:
        if 0 <= x < self.width and 0 <= y < self.height:
            idx = y * self.width + x
            self.pixels[idx] = blend_over(self.pixels[idx], col)

    def fill_rect(self, x: int, y: int, w: int, h: int, col: Tuple[int, int, int, int]) -> None:
        if w <= 0 or h <= 0 or col[3] <= 0:
            return
        x0 = max(0, x)
        y0 = max(0, y)
        x1 = min(self.width, x + w)
        y1 = min(self.height, y + h)
        for py in range(y0, y1):
            row_off = py * self.width
            for px in range(x0, x1):
                self.pixels[row_off + px] = blend_over(self.pixels[row_off + px], col)

    def fill_stepped_box(
        self,
        x: int,
        y: int,
        w: int,
        h: int,
        insets: Sequence[int],
        fill_col: Tuple[int, int, int, int],
        border_col: Optional[Tuple[int, int, int, int]] = None,
    ) -> None:
        k = len(insets)
        for dy in range(h):
            edge_d = min(dy, h - 1 - dy)
            ins = insets[edge_d] if edge_d < k else 0
            x_start = x + ins
            x_end = x + w - ins
            if x_end <= x_start:
                continue
            self.fill_rect(x_start, y + dy, x_end - x_start, 1, fill_col)
        if border_col is not None and border_col[3] > 0:
            for dy in range(h):
                edge_d = min(dy, h - 1 - dy)
                ins = insets[edge_d] if edge_d < k else 0
                if dy == 0 or dy == h - 1:
                    self.fill_rect(x + ins, y + dy, w - ins * 2, 1, border_col)
                else:
                    outer_prev = insets[edge_d - 1] if (edge_d - 1) < k else 0
                    in_ins = max(ins + 1, outer_prev)
                    span = min(in_ins - ins, max(1, (w - ins * 2) // 2))
                    self.fill_rect(x + ins, y + dy, span, 1, border_col)
                    self.fill_rect(x + w - ins - span, y + dy, span, 1, border_col)

    def blit(self, src: "PixelCanvas", ox: int, oy: int) -> None:
        for y in range(src.height):
            dst_y = oy + y
            if dst_y < 0 or dst_y >= self.height:
                continue
            src_off = y * src.width
            dst_off = dst_y * self.width
            for x in range(src.width):
                dst_x = ox + x
                if 0 <= dst_x < self.width:
                    c = src.pixels[src_off + x]
                    if c[3] > 0:
                        self.pixels[dst_off + dst_x] = blend_over(self.pixels[dst_off + dst_x], c)

    def upscale_nearest(self, scale: int) -> "PixelCanvas":
        if scale <= 1:
            out = PixelCanvas(self.width, self.height)
            out.pixels = list(self.pixels)
            return out
        out = PixelCanvas(self.width * scale, self.height * scale)
        for y in range(self.height):
            src_off = y * self.width
            for x in range(self.width):
                c = self.pixels[src_off + x]
                bx = x * scale
                by = y * scale
                for dy in range(scale):
                    dst_off = (by + dy) * out.width + bx
                    for dx in range(scale):
                        out.pixels[dst_off + dx] = c
        return out

    def count_pure_black(self) -> int:
        return sum(1 for (r, g, b, a) in self.pixels if a > 0 and r == 0 and g == 0 and b == 0)

    def to_png_bytes(self) -> bytes:
        if self.count_pure_black() != 0:
            raise AssertionError("Generated canvas contains forbidden pure-black pixels")
        raw_rows = bytearray()
        for y in range(self.height):
            raw_rows.append(0)  # Filter type 0 (None)
            off = y * self.width
            for x in range(self.width):
                r, g, b, a = self.pixels[off + x]
                raw_rows.extend((r, g, b, a))

        def png_chunk(tag: bytes, payload: bytes) -> bytes:
            crc = zlib.crc32(tag + payload) & 0xFFFFFFFF
            return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)

        ihdr = struct.pack(">IIBBBBB", self.width, self.height, 8, 6, 0, 0, 0)
        idat = zlib.compress(bytes(raw_rows), 9)
        return b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", ihdr) + png_chunk(b"IDAT", idat) + png_chunk(b"IEND", b"")

    def to_crisp_svg(self, scale: int = 8) -> str:
        vw = self.width * scale
        vh = self.height * scale
        rects: List[str] = []
        for y in range(self.height):
            x = 0
            off = y * self.width
            while x < self.width:
                c = self.pixels[off + x]
                if c[3] <= 0:
                    x += 1
                    continue
                run = 1
                while x + run < self.width and self.pixels[off + x + run] == c:
                    run += 1
                hex_c = f"#{c[0]:02X}{c[1]:02X}{c[2]:02X}"
                op_attr = "" if c[3] >= 255 else f' fill-opacity="{c[3] / 255.0:.3f}"'
                rects.append(
                    f'<rect x="{x * scale}" y="{y * scale}" width="{run * scale}" height="{scale}" fill="{hex_c}"{op_attr}/>'
                )
                x += run
        body = "\n  ".join(rects)
        return (
            f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {vw} {vh}" width="{vw}" height="{vh}" '
            f'shape-rendering="crispEdges">\n  {body}\n</svg>\n'
        )


# =============================================================================
# Pure-Python TrueType Parser, 12px Bitmap Rasterizer & WOFF1 Subsetter
# =============================================================================
class PixelTrueTypeFont:
    """Minimal pure-Python reader/subsetter for `fusion-pixel-12px-zh_hans.ttf` (`upm=1200`, `100u = 1px`)."""

    def __init__(self, ttf_bytes: bytes) -> None:
        self.data = ttf_bytes
        self.scaler_type, num_tables = struct.unpack_from(">IH", ttf_bytes, 0)
        self.tables: Dict[str, bytes] = {}
        for i in range(num_tables):
            tag_b, _csum, off, length = struct.unpack_from(">4sIII", ttf_bytes, 12 + i * 16)
            self.tables[tag_b.decode("latin1")] = ttf_bytes[off : off + length]

        head = self.tables["head"]
        self.units_per_em = struct.unpack_from(">H", head, 18)[0]
        self.index_to_loc_format = struct.unpack_from(">h", head, 50)[0]
        self.num_glyphs = struct.unpack_from(">H", self.tables["maxp"], 4)[0]
        hhea = self.tables["hhea"]
        self.ascent, self.descent, self.line_gap = struct.unpack_from(">hhh", hhea, 4)
        self.num_hmetrics = struct.unpack_from(">H", hhea, 34)[0]

        loca = self.tables["loca"]
        if self.index_to_loc_format == 1:
            self.loca_offsets = list(struct.unpack_from(f">{self.num_glyphs + 1}I", loca, 0))
        else:
            shorts = struct.unpack_from(f">{self.num_glyphs + 1}H", loca, 0)
            self.loca_offsets = [s * 2 for s in shorts]

        hmtx = self.tables["hmtx"]
        self.hmtx_metrics: List[Tuple[int, int]] = []
        last_adv = 0
        for gid in range(self.num_glyphs):
            if gid < self.num_hmetrics:
                adv, lsb = struct.unpack_from(">Hh", hmtx, gid * 4)
                last_adv = adv
            else:
                off = self.num_hmetrics * 4 + (gid - self.num_hmetrics) * 2
                lsb = struct.unpack_from(">h", hmtx, off)[0]
                adv = last_adv
            self.hmtx_metrics.append((adv, lsb))

        self.cmap = self._parse_cmap()

    def _parse_cmap(self) -> Dict[int, int]:
        cmap = self.tables["cmap"]
        _, num_sub = struct.unpack_from(">HH", cmap, 0)
        fmt12_off: Optional[int] = None
        fmt4_off: Optional[int] = None
        for i in range(num_sub):
            _pid, _eid, sub_off = struct.unpack_from(">HHI", cmap, 4 + i * 8)
            fmt = struct.unpack_from(">H", cmap, sub_off)[0]
            if fmt == 12 and fmt12_off is None:
                fmt12_off = sub_off
            elif fmt == 4 and fmt4_off is None:
                fmt4_off = sub_off

        mapping: Dict[int, int] = {}
        if fmt12_off is not None:
            num_groups = struct.unpack_from(">I", cmap, fmt12_off + 12)[0]
            pos = fmt12_off + 16
            for _ in range(num_groups):
                start_cc, end_cc, start_gid = struct.unpack_from(">III", cmap, pos)
                pos += 12
                for cc in range(start_cc, end_cc + 1):
                    mapping[cc] = start_gid + (cc - start_cc)
            return mapping

        if fmt4_off is not None:
            seg_count = struct.unpack_from(">H", cmap, fmt4_off + 6)[0] // 2
            end_codes = struct.unpack_from(f">{seg_count}H", cmap, fmt4_off + 14)
            start_codes = struct.unpack_from(f">{seg_count}H", cmap, fmt4_off + 16 + 2 * seg_count)
            id_deltas = struct.unpack_from(f">{seg_count}h", cmap, fmt4_off + 16 + 4 * seg_count)
            ro_base = fmt4_off + 16 + 6 * seg_count
            id_range_offsets = struct.unpack_from(f">{seg_count}H", cmap, ro_base)
            for i in range(seg_count):
                sc, ec, delta, ro = start_codes[i], end_codes[i], id_deltas[i], id_range_offsets[i]
                if sc == 0xFFFF:
                    break
                for cc in range(sc, ec + 1):
                    if ro == 0:
                        gid = (cc + delta) & 0xFFFF
                    else:
                        g_off = ro_base + i * 2 + ro + (cc - sc) * 2
                        gid = struct.unpack_from(">H", cmap, g_off)[0]
                        if gid != 0:
                            gid = (gid + delta) & 0xFFFF
                    if gid != 0:
                        mapping[cc] = gid
        return mapping

    def get_glyph_raw(self, gid: int) -> bytes:
        if gid < 0 or gid >= self.num_glyphs:
            return b""
        s = self.loca_offsets[gid]
        e = self.loca_offsets[gid + 1]
        return self.tables["glyf"][s:e]

    def _collect_composite_components(self, raw_glyf: bytes) -> List[int]:
        if len(raw_glyf) < 10:
            return []
        num_contours = struct.unpack_from(">h", raw_glyf, 0)[0]
        if num_contours >= 0:
            return []
        pos = 10
        out: List[int] = []
        while pos + 4 <= len(raw_glyf):
            flags, comp_gid = struct.unpack_from(">HH", raw_glyf, pos)
            pos += 4
            out.append(comp_gid)
            if flags & 0x0001:  # ARG_1_AND_2_ARE_WORDS
                pos += 4
            else:
                pos += 2
            if flags & 0x0008:  # WE_HAVE_A_SCALE
                pos += 2
            elif flags & 0x0040:  # WE_HAVE_AN_X_AND_Y_SCALE
                pos += 4
            elif flags & 0x0080:  # WE_HAVE_A_TWO_BY_TWO
                pos += 8
            if not (flags & 0x0020):  # MORE_COMPONENTS
                break
        return out

    def _decode_glyph_contours(self, gid: int) -> List[List[Tuple[float, float]]]:
        raw = self.get_glyph_raw(gid)
        if len(raw) < 10:
            return []
        num_contours = struct.unpack_from(">h", raw, 0)[0]
        if num_contours == 0:
            return []
        if num_contours < 0:
            contours: List[List[Tuple[float, float]]] = []
            pos = 10
            while pos + 4 <= len(raw):
                flags, comp_gid = struct.unpack_from(">HH", raw, pos)
                pos += 4
                if flags & 0x0001:
                    dx, dy = struct.unpack_from(">hh", raw, pos)
                    pos += 4
                else:
                    dx, dy = struct.unpack_from(">bb", raw, pos)
                    pos += 2
                if flags & 0x0008:
                    pos += 2
                elif flags & 0x0040:
                    pos += 4
                elif flags & 0x0080:
                    pos += 8
                for c in self._decode_glyph_contours(comp_gid):
                    contours.append([(px + dx, py + dy) for (px, py) in c])
                if not (flags & 0x0020):
                    break
            return contours

        end_pts = struct.unpack_from(f">{num_contours}H", raw, 10)
        num_pts = end_pts[-1] + 1
        ins_len = struct.unpack_from(">H", raw, 10 + 2 * num_contours)[0]
        pos = 12 + 2 * num_contours + ins_len

        flags_list: List[int] = []
        while len(flags_list) < num_pts:
            fl = raw[pos]
            pos += 1
            flags_list.append(fl)
            if fl & 0x08:  # REPEAT_FLAG
                rep = raw[pos]
                pos += 1
                flags_list.extend([fl] * rep)

        xs: List[int] = []
        cur_x = 0
        for fl in flags_list:
            if fl & 0x02:  # X_SHORT_VECTOR
                dx = raw[pos]
                pos += 1
                cur_x += dx if (fl & 0x10) else -dx
            elif not (fl & 0x10):
                dx = struct.unpack_from(">h", raw, pos)[0]
                pos += 2
                cur_x += dx
            xs.append(cur_x)

        ys: List[int] = []
        cur_y = 0
        for fl in flags_list:
            if fl & 0x04:  # Y_SHORT_VECTOR
                dy = raw[pos]
                pos += 1
                cur_y += dy if (fl & 0x20) else -dy
            elif not (fl & 0x20):
                dy = struct.unpack_from(">h", raw, pos)[0]
                pos += 2
                cur_y += dy
            ys.append(cur_y)

        contours = []
        start = 0
        for ep in end_pts:
            contours.append([(float(xs[i]), float(ys[i])) for i in range(start, ep + 1)])
            start = ep + 1
        return contours

    def draw_pixel_text(
        self,
        canvas: PixelCanvas,
        x: int,
        baseline_y: int,
        text: str,
        col: Tuple[int, int, int, int],
        scale: int = 1,
        spacing_px: int = 1,
        bevel_col: Optional[Tuple[int, int, int, int]] = None,
    ) -> int:
        """Rasterizes 12px pixel-grid contours at exact integer coordinates (`100 font units == 1 base px`)."""
        if bevel_col is not None:
            self.draw_pixel_text(canvas, x, baseline_y + scale, text, bevel_col, scale=scale, spacing_px=spacing_px)

        unit_px = self.units_per_em / 12.0  # 100.0 units per 12px pixel
        pen_x = x
        for ch in text:
            gid = self.cmap.get(ord(ch), 0)
            adv_u, _lsb = self.hmtx_metrics[gid]
            adv_px = max(1, int(round(adv_u / unit_px)))
            contours = self._decode_glyph_contours(gid)
            if contours:
                edges: List[Tuple[float, float, float, float]] = []
                min_gx = 999
                max_gx = -999
                min_gy = 999
                max_gy = -999
                for poly in contours:
                    n = len(poly)
                    for i in range(n):
                        x0, y0 = poly[i]
                        x1, y1 = poly[(i + 1) % n]
                        gx0, gy0 = x0 / unit_px, y0 / unit_px
                        gx1, gy1 = x1 / unit_px, y1 / unit_px
                        min_gx = min(min_gx, int(gx0) - 1)
                        max_gx = max(max_gx, int(gx0) + 1)
                        min_gy = min(min_gy, int(gy0) - 1)
                        max_gy = max(max_gy, int(gy0) + 1)
                        if abs(gy1 - gy0) > 1e-5:
                            edges.append((gx0, gy0, gx1, gy1))
                for gy in range(min_gy, max_gy + 1):
                    sample_y = gy + 0.5
                    x_crossings: List[float] = []
                    for (gx0, gy0, gx1, gy1) in edges:
                        if (gy0 <= sample_y < gy1) or (gy1 <= sample_y < gy0):
                            t = (sample_y - gy0) / (gy1 - gy0)
                            x_crossings.append(gx0 + t * (gx1 - gx0))
                    if not x_crossings:
                        continue
                    x_crossings.sort()
                    for gx in range(min_gx, max_gx + 1):
                        sample_x = gx + 0.5
                        inside = sum(1 for cx in x_crossings if cx > sample_x) % 2 == 1
                        if inside:
                            # Font +Y is up from baseline; canvas +Y is down from baseline_y - 1
                            draw_x = pen_x + gx * scale
                            draw_y = baseline_y - (gy + 1) * scale
                            canvas.fill_rect(draw_x, draw_y, scale, scale, col)
            pen_x += adv_px * scale + spacing_px * scale
        return pen_x - x

    def measure_pixel_text(self, text: str, scale: int = 1, spacing_px: int = 1) -> int:
        if not text:
            return 0
        unit_px = self.units_per_em / 12.0
        total = 0
        for idx, ch in enumerate(text):
            gid = self.cmap.get(ord(ch), 0)
            adv_u, _ = self.hmtx_metrics[gid]
            total += max(1, int(round(adv_u / unit_px))) * scale
            if idx + 1 < len(text):
                total += spacing_px * scale
        return total

    def subset_to_woff1(self, codepoints: Iterable[int], family_name: str = "MaiValleyPixel") -> bytes:
        """Builds a compact, deterministic WOFF1 font subset containing all requested Unicode codepoints."""
        wanted_ccs = sorted({cc for cc in codepoints if cc in self.cmap and self.cmap[cc] != 0})
        old_gids: List[int] = [0]
        seen_gids: Set[int] = {0}
        queue: List[int] = []
        for cc in wanted_ccs:
            gid = self.cmap[cc]
            if gid not in seen_gids:
                seen_gids.add(gid)
                old_gids.append(gid)
                queue.append(gid)

        while queue:
            g = queue.pop(0)
            for comp_gid in self._collect_composite_components(self.get_glyph_raw(g)):
                if comp_gid not in seen_gids:
                    seen_gids.add(comp_gid)
                    old_gids.append(comp_gid)
                    queue.append(comp_gid)

        old_to_new: Dict[int, int] = {old_g: new_i for new_i, old_g in enumerate(old_gids)}
        new_num_glyphs = len(old_gids)

        # Rebuild `glyf` (rewriting composite component GIDs) and 32-bit `loca`
        glyf_buf = bytearray()
        loca_offsets: List[int] = [0]
        for old_g in old_gids:
            raw = bytearray(self.get_glyph_raw(old_g))
            if len(raw) >= 10 and struct.unpack_from(">h", raw, 0)[0] < 0:
                pos = 10
                while pos + 4 <= len(raw):
                    flags, comp_gid = struct.unpack_from(">HH", raw, pos)
                    struct.pack_into(">H", raw, pos + 2, old_to_new[comp_gid])
                    pos += 4
                    pos += 4 if (flags & 0x0001) else 2
                    if flags & 0x0008:
                        pos += 2
                    elif flags & 0x0040:
                        pos += 4
                    elif flags & 0x0080:
                        pos += 8
                    if not (flags & 0x0020):
                        break
            while len(raw) % 4 != 0:
                raw.append(0)
            glyf_buf.extend(raw)
            loca_offsets.append(len(glyf_buf))

        new_loca = struct.pack(f">{len(loca_offsets)}I", *loca_offsets)
        new_glyf = bytes(glyf_buf)

        # Rebuild `hmtx`
        hmtx_buf = bytearray()
        for old_g in old_gids:
            adv, lsb = self.hmtx_metrics[old_g]
            hmtx_buf.extend(struct.pack(">Hh", adv, lsb))
        new_hmtx = bytes(hmtx_buf)

        # Update `hhea` (numberOfHMetrics = new_num_glyphs)
        new_hhea = bytearray(self.tables["hhea"])
        struct.pack_into(">H", new_hhea, 34, new_num_glyphs)

        # Update `maxp` (numGlyphs = new_num_glyphs)
        new_maxp = bytearray(self.tables["maxp"])
        struct.pack_into(">H", new_maxp, 4, new_num_glyphs)

        # Update `head` (indexToLocFormat = 1, checkSumAdjustment = 0 initially)
        new_head = bytearray(self.tables["head"])
        struct.pack_into(">I", new_head, 8, 0)
        struct.pack_into(">h", new_head, 50, 1)

        # Minimal valid `post` format 3.0 (32 bytes, suppresses glyph-name table bloat)
        orig_post = self.tables["post"]
        new_post = bytearray(32)
        new_post[0:32] = orig_post[0:32]
        struct.pack_into(">I", new_post, 0, 0x00030000)

        # Minimal clean `name` table (family + subfamily + full + postscript)
        new_name = self._build_name_table(family_name)

        # Build `cmap` with both Format 4 (BMP compatibility) and Format 12 (full Unicode)
        cc_to_new = {cc: old_to_new[self.cmap[cc]] for cc in wanted_ccs}
        new_cmap = self._build_cmap_table(cc_to_new)

        # Keep `OS/2` intact for authentic vertical metrics
        new_os2 = bytearray(self.tables["OS/2"])
        if len(new_os2) >= 68:
            bmp_ccs = [cc for cc in wanted_ccs if cc <= 0xFFFF]
            if bmp_ccs:
                struct.pack_into(">HH", new_os2, 64, min(bmp_ccs), min(0xFFFF, max(bmp_ccs)))

        sub_tables: Dict[str, bytes] = {
            "OS/2": bytes(new_os2),
            "cmap": new_cmap,
            "glyf": new_glyf,
            "head": bytes(new_head),
            "hhea": bytes(new_hhea),
            "hmtx": new_hmtx,
            "loca": new_loca,
            "maxp": bytes(new_maxp),
            "name": new_name,
            "post": bytes(new_post),
        }
        return self._pack_woff1(sub_tables)

    @staticmethod
    def _build_name_table(family: str) -> bytes:
        records_spec = [
            (1, family),
            (2, "Regular"),
            (3, f"{family}-Subset"),
            (4, family),
            (6, family),
        ]
        entries: List[Tuple[int, int, int, int, bytes]] = []
        for name_id, text in records_spec:
            u16 = text.encode("utf-16-be")
            entries.append((3, 1, 0x0409, name_id, u16))
        count = len(entries)
        storage_off = 6 + count * 12
        header = bytearray(struct.pack(">HHH", 0, count, storage_off))
        storage = bytearray()
        for pid, eid, lang, nid, raw_s in entries:
            header.extend(struct.pack(">HHHHHH", pid, eid, lang, nid, len(raw_s), len(storage)))
            storage.extend(raw_s)
        return bytes(header + storage)

    @staticmethod
    def _build_cmap_table(cc_to_gid: Dict[int, int]) -> bytes:
        sorted_items = sorted(cc_to_gid.items())

        # Group contiguous runs
        runs: List[Tuple[int, int, int]] = []
        for cc, gid in sorted_items:
            if runs and cc == runs[-1][1] + 1 and gid == runs[-1][2] + (cc - runs[-1][0]):
                s_cc, _e_cc, s_gid = runs[-1]
                runs[-1] = (s_cc, cc, s_gid)
            else:
                runs.append((cc, cc, gid))

        # Format 4 (BMP <= 0xFFFE)
        bmp_runs = [(s, min(e, 0xFFFE), g) for (s, e, g) in runs if s <= 0xFFFE]
        bmp_runs.append((0xFFFF, 0xFFFF, 0))
        seg_count = len(bmp_runs)
        seg_count_x2 = seg_count * 2
        entry_sel = max(0, seg_count.bit_length() - 1)
        search_range = (1 << entry_sel) * 2
        range_shift = seg_count_x2 - search_range

        end_codes = [e for (_s, e, _g) in bmp_runs]
        start_codes = [s for (s, _e, _g) in bmp_runs]
        id_deltas = [1 if s == 0xFFFF else ((g - s) & 0xFFFF) for (s, _e, g) in bmp_runs]
        id_range_offsets = [0] * seg_count

        fmt4 = bytearray(struct.pack(">HHHHHHH", 4, 16 + 8 * seg_count, 0, seg_count_x2, search_range, entry_sel, range_shift))
        fmt4.extend(struct.pack(f">{seg_count}H", *end_codes))
        fmt4.extend(struct.pack(">H", 0))
        fmt4.extend(struct.pack(f">{seg_count}H", *start_codes))
        fmt4.extend(struct.pack(f">{seg_count}H", *id_deltas))
        fmt4.extend(struct.pack(f">{seg_count}H", *id_range_offsets))

        # Format 12
        fmt12 = bytearray(struct.pack(">HHIII", 12, 0, 16 + 12 * len(runs), 0, len(runs)))
        for s_cc, e_cc, s_gid in runs:
            fmt12.extend(struct.pack(">III", s_cc, e_cc, s_gid))

        # Subtable directory: (0,3)->fmt4, (3,1)->fmt4, (3,10)->fmt12
        dir_len = 4 + 3 * 8
        fmt4_off = dir_len
        fmt12_off = fmt4_off + len(fmt4)
        cmap = bytearray(struct.pack(">HH", 0, 3))
        cmap.extend(struct.pack(">HHI", 0, 3, fmt4_off))
        cmap.extend(struct.pack(">HHI", 3, 1, fmt4_off))
        cmap.extend(struct.pack(">HHI", 3, 10, fmt12_off))
        cmap.extend(fmt4)
        cmap.extend(fmt12)
        return bytes(cmap)

    @staticmethod
    def _ttf_checksum(buf: bytes) -> int:
        padded = buf + (b"\x00" * ((4 - (len(buf) % 4)) % 4))
        total = 0
        for (val,) in struct.iter_unpack(">I", padded):
            total = (total + val) & 0xFFFFFFFF
        return total

    def _pack_woff1(self, tables_in: Dict[str, bytes]) -> bytes:
        tags = sorted(tables_in.keys())
        num_tables = len(tags)

        # Compute valid OpenType `head.checkSumAdjustment` so browsers' OTS sanitizers pass 100%
        entry_sel = max(0, num_tables.bit_length() - 1)
        search_range = (1 << entry_sel) * 16
        range_shift = num_tables * 16 - search_range
        sfnt_dir = bytearray(struct.pack(">IHHHH", 0x00010000, num_tables, search_range, entry_sel, range_shift))

        sfnt_off = 12 + num_tables * 16
        table_csums: Dict[str, int] = {}
        sfnt_total_csum = 0
        for tag in tags:
            raw = tables_in[tag]
            cs = self._ttf_checksum(raw)
            table_csums[tag] = cs
            sfnt_dir.extend(struct.pack(">4sIII", tag.encode("latin1"), cs, sfnt_off, len(raw)))
            sfnt_off += (len(raw) + 3) & ~3
            sfnt_total_csum = (sfnt_total_csum + cs) & 0xFFFFFFFF

        sfnt_total_csum = (sfnt_total_csum + self._ttf_checksum(bytes(sfnt_dir))) & 0xFFFFFFFF
        csum_adj = (0xB1B0AFBA - sfnt_total_csum) & 0xFFFFFFFF
        head_fixed = bytearray(tables_in["head"])
        struct.pack_into(">I", head_fixed, 8, csum_adj)
        tables = dict(tables_in)
        tables["head"] = bytes(head_fixed)
        # NOTE: Per OpenType & WOFF1 spec, `head`'s directory `origChecksum` MUST remain the checksum
        # computed with `checkSumAdjustment == 0` so Chromium's OTS table checksum check passes.

        total_sfnt_size = sfnt_off
        woff_header_len = 44 + num_tables * 20
        cur_woff_off = woff_header_len
        dir_entries = bytearray()
        data_blocks = bytearray()

        for tag in tags:
            orig = tables[tag]
            comp = zlib.compress(orig, 9)
            stored = comp if len(comp) < len(orig) else orig
            dir_entries.extend(
                struct.pack(
                    ">4sIIII",
                    tag.encode("latin1"),
                    cur_woff_off,
                    len(stored),
                    len(orig),
                    table_csums[tag],
                )
            )
            data_blocks.extend(stored)
            pad = (4 - (len(stored) % 4)) % 4
            data_blocks.extend(b"\x00" * pad)
            cur_woff_off += len(stored) + pad

        woff_hdr = struct.pack(
            ">4sIIHHIHHIIIII",
            b"wOFF",
            0x00010000,
            cur_woff_off,
            num_tables,
            0,
            total_sfnt_size,
            1,
            0,
            0,
            0,
            0,
            0,
            0,
        )
        return woff_hdr + bytes(dir_entries) + bytes(data_blocks)


# =============================================================================
# Brand Pixel Art Builders (`maivalley_icon.png`, `icon.svg`, `maivalley_boot_splash.png`)
# =============================================================================
def draw_cottage_emblem_24(cv: PixelCanvas, ox: int, oy: int) -> None:
    """Draws a crisp 24x24 MaiValley warm island cottage + harbor wave + sun pixel scene."""
    sky_hi = hex_rgba("#EAF5F8")
    sky_lo = hex_rgba("#D4ECF3")
    sun_core = hex_rgba("#FFE57A")
    sun_rim = hex_rgba("#EEAE42")
    cloud = hex_rgba("#FFFDF7")
    sea_hi = hex_rgba("#6BB5CE")
    sea_lo = hex_rgba("#488FA8")
    foam = hex_rgba("#FAF6EA")
    grass_hi = hex_rgba("#99E0AA")
    grass_mid = hex_rgba("#6EC286")
    grass_lo = hex_rgba("#4C9363")
    sand = hex_rgba("#EFE2C4")
    outline = hex_rgba("#52473D")
    wall_hi = hex_rgba("#FFFDF6")
    wall_lo = hex_rgba("#EAE1CE")
    roof_hi = hex_rgba("#FA9D73")
    roof_mid = hex_rgba("#F08255")
    roof_lo = hex_rgba("#C25632")
    door_col = hex_rgba("#7D553A")
    win_glow = hex_rgba("#FFE074")
    chimney = hex_rgba("#B87B5E")

    # Recessed LCD bevel + sky gradient
    cv.fill_stepped_box(ox, oy, 24, 24, (2, 1), sky_lo, hex_rgba("#9E937E"))
    cv.fill_rect(ox + 1, oy + 1, 22, 9, sky_hi)

    # Golden sun (top-right)
    cv.fill_rect(ox + 17, oy + 3, 4, 4, sun_rim)
    cv.fill_rect(ox + 18, oy + 3, 2, 4, sun_core)
    cv.fill_rect(ox + 17, oy + 4, 4, 2, sun_core)

    # Soft pixel cloud (top-left)
    cv.fill_rect(ox + 3, oy + 4, 5, 2, cloud)
    cv.fill_rect(ox + 4, oy + 3, 3, 1, cloud)

    # Harbor bay water + wave sparkles (bottom)
    cv.fill_rect(ox + 1, oy + 18, 22, 5, sea_hi)
    cv.fill_rect(ox + 1, oy + 20, 22, 3, sea_lo)
    cv.fill_rect(ox + 3, oy + 19, 3, 1, foam)
    cv.fill_rect(ox + 16, oy + 21, 4, 1, foam)
    cv.fill_rect(ox + 9, oy + 20, 2, 1, foam)

    # Sandy beach shoreline & lush mint island knoll
    cv.fill_rect(ox + 2, oy + 17, 20, 2, sand)
    cv.fill_rect(ox + 3, oy + 14, 18, 4, grass_mid)
    cv.fill_rect(ox + 5, oy + 13, 14, 2, grass_hi)
    cv.fill_rect(ox + 3, oy + 16, 18, 1, grass_lo)

    # Chimney + cozy puff
    cv.fill_rect(ox + 14, oy + 5, 2, 4, chimney)
    cv.set_px(ox + 15, oy + 3, cloud)

    # Cottage gable roof (coral) with closed pixel ridge outline
    cv.fill_rect(ox + 10, oy + 4, 4, 1, outline)
    roof_spans = [
        (10, 4, roof_hi),
        (9, 6, roof_hi),
        (8, 8, roof_mid),
        (7, 10, roof_mid),
        (6, 12, roof_lo),
    ]
    for ry_i, (rx0, rw, rcol) in enumerate(roof_spans):
        py = oy + 5 + ry_i
        cv.fill_rect(ox + rx0 - 1, py, rw + 2, 1, outline)
        cv.fill_rect(ox + rx0, py, rw, 1, rcol)

    # Cottage timber & plaster walls
    cv.fill_rect(ox + 7, oy + 10, 10, 6, outline)
    cv.fill_rect(ox + 8, oy + 10, 8, 5, wall_hi)
    cv.fill_rect(ox + 8, oy + 14, 8, 1, wall_lo)

    # Door & warm glowing window
    cv.fill_rect(ox + 9, oy + 12, 2, 3, door_col)
    cv.fill_rect(ox + 13, oy + 11, 2, 2, win_glow)


def _paeth_predictor(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    return b if pb <= pc else c


def decode_png_rgba_canvas(png_bytes: bytes) -> PixelCanvas:
    """Minimal stdlib-only 8-bit PNG decoder (RGBA/RGB/indexed) returning a PixelCanvas."""
    if not png_bytes.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("Not a valid PNG byte stream")
    pos = 8
    w = h = bit_depth = color_type = 0
    idat = bytearray()
    palette: List[Tuple[int, int, int]] = []
    trns: bytes = b""
    while pos + 8 <= len(png_bytes):
        length, tag = struct.unpack_from(">I4s", png_bytes, pos)
        pos += 8
        chunk = png_bytes[pos : pos + length]
        pos += length + 4
        if tag == b"IHDR":
            w, h, bit_depth, color_type, _cm, _fm, _im = struct.unpack_from(">IIBBBBB", chunk, 0)
            if bit_depth != 8:
                raise ValueError(f"Unsupported PNG bit depth: {bit_depth}")
        elif tag == b"PLTE":
            palette = [(chunk[i], chunk[i + 1], chunk[i + 2]) for i in range(0, len(chunk), 3)]
        elif tag == b"tRNS":
            trns = chunk
        elif tag == b"IDAT":
            idat.extend(chunk)
        elif tag == b"IEND":
            break

    bpp = {6: 4, 2: 3, 3: 1}.get(color_type, 0)
    if bpp == 0:
        raise ValueError(f"Unsupported PNG color type: {color_type}")
    raw = zlib.decompress(bytes(idat))
    stride = w * bpp
    prev_row = bytearray(stride)
    cv = PixelCanvas(w, h, (0, 0, 0, 0))
    idx = 0
    for y in range(h):
        ftype = raw[idx]
        idx += 1
        row = bytearray(raw[idx : idx + stride])
        idx += stride
        if ftype == 1:
            for i in range(bpp, stride):
                row[i] = (row[i] + row[i - bpp]) & 0xFF
        elif ftype == 2:
            for i in range(stride):
                row[i] = (row[i] + prev_row[i]) & 0xFF
        elif ftype == 3:
            for i in range(stride):
                a = row[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + ((a + prev_row[i]) >> 1)) & 0xFF
        elif ftype == 4:
            for i in range(stride):
                a = row[i - bpp] if i >= bpp else 0
                b = prev_row[i]
                c = prev_row[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + _paeth_predictor(a, b, c)) & 0xFF
        elif ftype != 0:
            raise ValueError(f"Unsupported PNG filter type: {ftype}")

        dst_off = y * w
        if color_type == 6:
            for x in range(w):
                o = x * 4
                r, g, b, a = row[o], row[o + 1], row[o + 2], row[o + 3]
                if a > 0 and r == 0 and g == 0 and b == 0:
                    r, g, b = 35, 25, 24
                cv.pixels[dst_off + x] = (r, g, b, a)
        elif color_type == 2:
            for x in range(w):
                o = x * 3
                r, g, b = row[o], row[o + 1], row[o + 2]
                if r == 0 and g == 0 and b == 0:
                    r, g, b = 35, 25, 24
                cv.pixels[dst_off + x] = (r, g, b, 255)
        elif color_type == 3:
            for x in range(w):
                pi = row[x]
                r, g, b = palette[pi]
                a = trns[pi] if pi < len(trns) else 255
                if a > 0 and r == 0 and g == 0 and b == 0:
                    r, g, b = 35, 25, 24
                cv.pixels[dst_off + x] = (r, g, b, a)
        prev_row = row
    return cv


def build_robin_mark_48() -> PixelCanvas:
    """Decodes the canonical 48x48 Candidate A Spring Twig Robin transparent silhouette."""
    cv = decode_png_rgba_canvas(base64.b64decode(ROBIN_MARK_48_PNG_B64))
    if cv.width != 48 or cv.height != 48:
        raise AssertionError(f"Expected 48x48 robin mark, got {cv.width}x{cv.height}")
    return cv


HERO_WORDMARK_GLYPHS: Dict[str, List[str]] = {
    "M": [
        ".........................",
        ".........................",
        "..######.........######..",
        ".########.......########.",
        "#########.......#########",
        "##########.....##########",
        "##########.....##########",
        "###########...###########",
        "#######.####.####.#######",
        "#######.#########.#######",
        "#######..#######..#######",
        "#######..#######..#######",
        "#######...#####...#######",
        "#######...#####...#######",
        "#######....###....#######",
        "#######....###....#######",
        "#######...........#######",
        "#######...........#######",
        "#######...........#######",
        "#######...........#######",
        "#######...........#######",
        "#######...........#######",
        "#######...........#######",
        "#######...........#######",
        "#######...........#######",
        "#######...........#######",
        "#######...........#######",
        ".#####.............#####.",
        ".........................",
        ".........................",
        ".........................",
        ".........................",
        ".........................",
        ".........................",
        ".........................",
        ".........................",
    ],
    "a": [
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "...###########....",
        "..##############..",
        ".################.",
        ".#####......######",
        ".####.......######",
        "............######",
        "....##############",
        "..################",
        ".#################",
        "######......######",
        "#####.......######",
        "#####.......######",
        "#####.......######",
        "#####.......######",
        "######.....#######",
        ".#################",
        "..##########.#####",
        "...########..#####",
        "....######....###.",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
    ],
    "i": [
        "........",
        "..####..",
        ".######.",
        ".######.",
        ".######.",
        "..####..",
        "........",
        "........",
        "........",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        ".######.",
        "..####..",
        "........",
        "........",
        "........",
        "........",
        "........",
        "........",
        "........",
        "........",
    ],
    "V": [
        ".....................",
        ".....................",
        ".#####.........#####.",
        "#######.......#######",
        "#######.......#######",
        "#######.......#######",
        "#######.......#######",
        "#######.......#######",
        ".#######.....#######.",
        ".#######.....#######.",
        ".#######.....#######.",
        "..#######...#######..",
        "..#######...#######..",
        "..#######...#######..",
        "...#######.#######...",
        "...#######.#######...",
        "...#######.#######...",
        "....#############....",
        "....#############....",
        ".....###########.....",
        ".....###########.....",
        "......#########......",
        "......#########......",
        ".......#######.......",
        ".......#######.......",
        "........#####........",
        "........#####........",
        ".........###.........",
        ".....................",
        ".....................",
        ".....................",
        ".....................",
        ".....................",
        ".....................",
        ".....................",
        ".....................",
    ],
    "l": [
        "........",
        "........",
        ".######.",
        "########",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "..######",
        "...#####",
        "........",
        "........",
        "........",
        "........",
        "........",
        "........",
        "........",
        "........",
    ],
    "e": [
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "...############...",
        "..##############..",
        ".################.",
        "######......######",
        "#####........#####",
        "#####........#####",
        "##################",
        "##################",
        "##################",
        "#####.............",
        "#####.............",
        "#####.............",
        "#####.............",
        "######......#####.",
        ".################.",
        ".################.",
        "..##############..",
        "...############...",
        ".....########.....",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
    ],
    "y": [
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        ".#####......#####.",
        "######......######",
        "######......######",
        "######......######",
        "######......######",
        "######......######",
        "######......######",
        "######......######",
        ".######....######.",
        ".################.",
        "..###############.",
        "...##############.",
        "....#######.#####.",
        "............#####.",
        "............#####.",
        "............#####.",
        "...........######.",
        "..###############.",
        ".################.",
        ".###############..",
        "..#############...",
        "...##########.....",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
    ],
}


def _resample_glyph_mask(rows: Sequence[str], sx: float, sy: float) -> List[str]:
    sh = len(rows)
    sw = len(rows[0])
    dh = max(1, round(sh * sy))
    dw = max(1, round(sw * sx))
    out: List[str] = []
    for y in range(dh):
        src_y = min(sh - 1, int((y + 0.5) / sy))
        out.append("".join(rows[src_y][min(sw - 1, int((x + 0.5) / sx))] for x in range(dw)))
    return out


def build_title_wordmark_b(scale: float = 1.44, extra_iv_gap: int = 5) -> Tuple[PixelCanvas, int, int]:
    """Builds the frameless Wordmark B (`MaiValley`, dotless `i` crowned with twin spring sprout leaves,
    sculpted 3D extrusion & 4-color Millennium underline ribbon). Returns `(canvas, perch_dx, perch_dy)`."""
    scaled_map: Dict[str, List[str]] = {
        k: _resample_glyph_mask(v, scale, scale) for k, v in HERO_WORDMARK_GLYPHS.items()
    }
    i_rows = list(scaled_map["i"])
    dot_cutoff = round(8 * scale)
    for ry in range(min(dot_cutoff, len(i_rows))):
        i_rows[ry] = "." * len(i_rows[ry])
    first_stem_row = next(ry for ry, r in enumerate(i_rows) if "#" in r)
    scaled_map["i"] = i_rows

    word = "MaiValley"
    spacings = [1, 2, extra_iv_gap, -1, 1, 1, 1, 1]
    pad_x = 8
    pad_top = 12
    gh0 = len(scaled_map["M"])
    h = pad_top + gh0 + 10
    cur_x = pad_x
    placements: List[Tuple[int, int, str]] = []
    for idx, ch in enumerate(word):
        gw = len(scaled_map[ch][0])
        placements.append((cur_x, pad_top, ch))
        cur_x += gw + (spacings[idx] if idx < len(spacings) else 0)
    w = cur_x + pad_x + 4
    grid = [[-1 for _ in range(w)] for _ in range(h)]
    for idx, (ox, oy, ch) in enumerate(placements):
        g = scaled_map[ch]
        for gy, row in enumerate(g):
            for gx, c in enumerate(row):
                if c == "#":
                    grid[oy + gy][ox + gx] = idx

    ix0, iy0, _ = placements[2]
    i_stem_row = iy0 + first_stem_row
    i_xs = [x for x in range(ix0, ix0 + len(scaled_map["i"][0])) if grid[i_stem_row + 2][x] == 2]
    icx = round(sum(i_xs) / max(1, len(i_xs)))
    isy = i_stem_row

    cv = PixelCanvas(w, h)
    outline_col = hex_rgba("#2D251E")
    shadow_col = hex_rgba("#4D3E32")
    shadow_deep = hex_rgba("#3D3127")
    soft_drop = hex_rgba("#2A221B", 92)

    def has_fill(x: int, y: int) -> bool:
        return 0 <= x < w and 0 <= y < h and grid[y][x] >= 0

    def is_interior_counter(x: int, y: int) -> bool:
        above = -1
        for dy in range(1, 13):
            if y - dy >= 0 and grid[y - dy][x] >= 0:
                above = grid[y - dy][x]
                break
        if above < 0:
            return False
        for dy in range(1, 13):
            if y + dy < h and grid[y + dy][x] == above:
                return True
        return False

    def raw_set(x: int, y: int, col: Tuple[int, int, int, int]) -> None:
        if 0 <= x < w and 0 <= y < h:
            cv.pixels[y * w + x] = col

    for y in range(h):
        for x in range(w):
            if not has_fill(x, y) and not is_interior_counter(x, y) and (
                has_fill(x - 1, y - 5) or has_fill(x - 2, y - 5)
            ):
                raw_set(x, y, soft_drop)

    extrude_depth = [[0] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            if has_fill(x, y) or is_interior_counter(x, y):
                continue
            for d in (1, 2, 3, 4):
                if has_fill(x, y - d):
                    clear = True
                    for k in range(1, d):
                        if has_fill(x, y - k) or is_interior_counter(x, y - k):
                            clear = False
                            break
                    if clear:
                        extrude_depth[y][x] = d
                        break

    for y in range(h):
        for x in range(w):
            if has_fill(x, y):
                continue
            near4 = has_fill(x - 1, y) or has_fill(x + 1, y) or has_fill(x, y - 1) or has_fill(x, y + 1)
            near8 = (
                near4
                or has_fill(x - 1, y - 1)
                or has_fill(x + 1, y - 1)
                or has_fill(x - 1, y + 1)
                or has_fill(x + 1, y + 1)
            )
            ed = extrude_depth[y][x]
            if ed > 0:
                if ed == 4 or not (y + 1 < h and extrude_depth[y + 1][x] > 0):
                    raw_set(x, y, outline_col)
                elif ed >= 2:
                    raw_set(x, y, shadow_deep)
                else:
                    raw_set(x, y, shadow_col)
                if x - 1 >= 0 and not has_fill(x - 1, y) and extrude_depth[y][x - 1] == 0:
                    raw_set(x - 1, y, outline_col)
                if x + 1 < w and not has_fill(x + 1, y) and extrude_depth[y][x + 1] == 0:
                    raw_set(x + 1, y, outline_col)
            elif near4 or (near8 and not is_interior_counter(x, y)):
                raw_set(x, y, outline_col)

    y_mid1 = pad_top + round(14 * scale)
    y_mid2 = pad_top + round(23 * scale)
    for y in range(h):
        for x in range(w):
            cidx = grid[y][x]
            if cidx < 0:
                continue
            top_edge = not has_fill(x, y - 1)
            top2_edge = not has_fill(x, y - 2)
            left_edge = not has_fill(x - 1, y)
            bot_edge = not has_fill(x, y + 1)
            if cidx <= 2:
                if top_edge:
                    col = hex_rgba("#FFD5BE")
                elif bot_edge:
                    col = hex_rgba("#BE4E31")
                elif top2_edge and left_edge:
                    col = hex_rgba("#FFB896")
                elif y <= y_mid1:
                    col = hex_rgba("#F68B66") if left_edge else hex_rgba("#F27E59")
                elif y <= y_mid2:
                    col = hex_rgba("#E86E4A")
                else:
                    col = hex_rgba("#D85D3B")
            else:
                if top_edge:
                    col = hex_rgba("#FFFDF9")
                elif bot_edge:
                    col = hex_rgba("#C2AB84")
                elif top2_edge and left_edge:
                    col = hex_rgba("#FFF9EC")
                elif y <= y_mid1:
                    col = hex_rgba("#FBF3E1")
                elif y <= y_mid2:
                    col = hex_rgba("#F2E4C8")
                else:
                    col = hex_rgba("#E5D3B1")
            raw_set(x, y, col)

    mx0 = placements[0][0] + 1
    yx0 = placements[8][0]
    bar_x0, bar_x1 = mx0, yx0
    bar_y = pad_top + round(32 * scale)
    span = max(4, bar_x1 - bar_x0)
    stripes = [
        ("#E45B49", "#F58B7B"),
        ("#E6B84C", "#F6D47E"),
        ("#6BC484", "#9BE0AE"),
        ("#4A7BA8", "#76A5CF"),
    ]
    for bx in range(bar_x0 - 1, bar_x1 + 1):
        for by in range(bar_y - 1, bar_y + 5):
            if bx in (bar_x0 - 1, bar_x1) or by in (bar_y - 1, bar_y + 4):
                if cv.pixels[by * w + bx][3] == 0 or cv.pixels[by * w + bx] == soft_drop:
                    raw_set(bx, by, outline_col)
    for bx in range(bar_x0, bar_x1):
        si = min(3, int((bx - bar_x0) * 4 / span))
        base_c, hi_c = stripes[si]
        raw_set(bx, bar_y, hex_rgba(hi_c))
        raw_set(bx, bar_y + 1, hex_rgba(base_c))
        raw_set(bx, bar_y + 2, hex_rgba(base_c))
        raw_set(bx, bar_y + 3, hex_rgba(base_c))

    # Twin dainty spring sprout leaves crowning the dotless `i` perch post!
    leaf_px = [
        (-7, -1, "#2D251E"), (-6, -2, "#2D251E"), (-5, -2, "#2D251E"), (-4, -2, "#2D251E"),
        (-8, 0, "#2D251E"), (-7, 1, "#2D251E"), (-6, 1, "#2D251E"), (-5, 1, "#2D251E"),
        (-6, -1, "#A9F0B1"), (-5, -1, "#A9F0B1"), (-4, -1, "#67C280"),
        (-7, 0, "#67C280"), (-6, 0, "#67C280"), (-5, 0, "#4A9E64"), (-4, 0, "#4A9E64"),
        (4, -2, "#2D251E"), (5, -2, "#2D251E"), (6, -2, "#2D251E"), (7, -1, "#2D251E"),
        (8, 0, "#2D251E"), (5, 1, "#2D251E"), (6, 1, "#2D251E"), (7, 1, "#2D251E"),
        (4, -1, "#67C280"), (5, -1, "#A9F0B1"), (6, -1, "#A9F0B1"),
        (4, 0, "#4A9E64"), (5, 0, "#4A9E64"), (6, 0, "#67C280"), (7, 0, "#67C280"),
    ]
    for dx, dy, hc in leaf_px:
        raw_set(icx + dx, isy + dy, hex_rgba(hc))

    min_x, min_y = cv.width, cv.height
    max_x, max_y = -1, -1
    for y in range(cv.height):
        off = y * cv.width
        for x in range(cv.width):
            if cv.pixels[off + x][3] > 0:
                min_x = min(min_x, x)
                min_y = min(min_y, y)
                max_x = max(max_x, x)
                max_y = max(max_y, y)
    x0, y0 = max(0, min_x - 1), max(0, min_y - 1)
    x1, y1 = min(cv.width, max_x + 2), min(cv.height, max_y + 2)
    out = PixelCanvas(x1 - x0, y1 - y0)
    for y in range(y0, y1):
        for x in range(x0, x1):
            out.pixels[(y - y0) * out.width + (x - x0)] = cv.pixels[y * cv.width + x]
    return out, icx - x0, isy - y0


def build_icon_64(robin_48: PixelCanvas) -> PixelCanvas:
    """Builds the 64x64 master pixel-art icon: Millennium rounded hardware tile + centered 48x48 Spring Twig Robin."""
    cv = PixelCanvas(64, 64, (0, 0, 0, 0))
    rim = hex_rgba("#5A5044")
    lip = hex_rgba("#C6BAA2")
    shell = hex_rgba("#F5EFE0")
    hi = hex_rgba("#FFFDF7")
    lo = hex_rgba("#DDD3BE")

    # Outer molded Millennium hardware tile with 4px lower extruded lip & crisp 2px stepped border
    insets = (6, 4, 3, 2, 1, 1)
    cv.fill_stepped_box(2, 6, 60, 56, insets, lip, rim)
    cv.fill_stepped_box(2, 2, 60, 56, insets, shell, rim)
    cv.fill_stepped_box(3, 3, 58, 54, (5, 3, 2, 1, 1), shell, rim)
    cv.fill_rect(8, 4, 48, 2, hi)
    cv.fill_rect(8, 54, 48, 2, lo)

    # Crisp 48x48 Spring Twig Robin centered cleanly inside the cream hardware tile
    cv.blit(robin_48, 8, 7)
    return cv


def build_boot_splash_2x(font: PixelTrueTypeFont, robin_48: PixelCanvas) -> PixelCanvas:
    """Builds a 260x116 base (520x232 @ 2x) Millennium hardware cartridge plaque on `#EDE4D3` linen."""
    w, h = 260, 116
    linen = hex_rgba("#EDE4D3")
    cv = PixelCanvas(w, h, linen)

    rim = hex_rgba("#5E5448")
    lip = hex_rgba("#C6BAA2")
    shell = hex_rgba("#F5EFE0")
    hi = hex_rgba("#FFFDF7")
    lo = hex_rgba("#DDD3BE")
    shadow_a = hex_rgba("#4A3B2C", 40)
    shadow_b = hex_rgba("#4A3B2C", 64)

    cx, cy, cw, ch = 10, 8, 240, 98
    insets = (4, 2, 1, 1)
    # 2-step warm pixel contact shadow + molded lower lip + main chassis
    cv.fill_stepped_box(cx + 2, cy + 5, cw, ch, insets, shadow_a)
    cv.fill_stepped_box(cx + 1, cy + 4, cw, ch, insets, shadow_b)
    cv.fill_stepped_box(cx, cy + 2, cw, ch, insets, lip, rim)
    cv.fill_stepped_box(cx, cy, cw, ch, insets, shell, rim)
    cv.fill_rect(cx + 4, cy + 1, cw - 8, 1, hi)
    cv.fill_rect(cx + 4, cy + ch - 2, cw - 8, 1, lo)

    # Subtle molded resin speck micro-grain
    speck_dark = hex_rgba("#595349", 20)
    speck_light = hex_rgba("#FFFDF7", 45)
    for sy in range(cy + 6, cy + ch - 6, 10):
        for sx in range(cx + 6, cx + cw - 6, 10):
            cv.set_px(sx + 1, sy + 1, speck_dark)
            cv.set_px(sx + 6, sy + 1, speck_light)

    # Header: 4-stripe retro rainbow emblem + pixel title + cooling louvers + green pixel LED + groove
    hx = cx + 12
    hy = cy + 9
    cv.fill_stepped_box(hx, hy, 14, 12, (1,), hex_rgba("#5A544A"))
    stripes = ["#E45B49", "#E6B84C", "#6BC484", "#4A7BA8"]
    for i, sc in enumerate(stripes):
        cv.fill_rect(hx + 1 + i * 3, hy + 1, 3, 10, hex_rgba(sc))

    font.draw_pixel_text(
        cv,
        hx + 20,
        hy + 10,
        "麦麦谷·MaiValley",
        hex_rgba("#2F2B25"),
        scale=1,
        spacing_px=1,
        bevel_col=hex_rgba("#F6F1E3", 180),
    )

    # 6 cooling louvers + 6x6 lit green hardware LED
    vent_right = cx + cw - 24
    for i in range(6):
        vx = vent_right - 18 + i * 3
        cv.fill_rect(vx, hy + 1, 1, 10, hex_rgba("#A89E87"))
        cv.fill_rect(vx + 1, hy + 1, 1, 10, hex_rgba("#F6F1E3"))
    led_x = cx + cw - 18
    cv.fill_stepped_box(led_x, hy + 3, 6, 6, (1,), hex_rgba("#4FD07A"), hex_rgba("#5A544A"))
    cv.set_px(led_x + 1, hy + 4, hex_rgba("#D8FFE4"))

    # 2px engraved groove
    gy = cy + 28
    cv.fill_rect(cx + 12, gy, cw - 24, 1, hex_rgba("#BDB39C"))
    cv.fill_rect(cx + 12, gy + 1, cw - 24, 1, hex_rgba("#F6F1E3"))

    # Recessed dot-matrix LCD screen
    lx, ly, lw, lh = cx + 12, gy + 8, cw - 24, 52
    cv.fill_stepped_box(lx, ly, lw, lh, (2, 1), hex_rgba("#FCF9F1"), hex_rgba("#AEA38F"))
    cv.fill_rect(lx + 2, ly + 1, lw - 4, 1, hex_rgba("#524533", 38))
    cv.fill_rect(lx + 1, ly + 2, 1, lh - 4, hex_rgba("#524533", 38))
    cv.fill_rect(lx + 2, ly + lh - 2, lw - 4, 1, hex_rgba("#FFFDF6", 185))
    grid_c = hex_rgba("#3D3830", 13)
    for py in range(ly + 4, ly + lh - 3, 6):
        cv.fill_rect(lx + 3, py, lw - 6, 1, grid_c)
    for px in range(lx + 4, lx + lw - 3, 6):
        cv.fill_rect(px, ly + 3, 1, lh - 6, grid_c)

    # Status text + 12-segment pixel meter on right of LCD (leaves crisp 48x48 Robin bay on left at 2x)
    tx = lx + 44
    font.draw_pixel_text(
        cv,
        tx,
        ly + 24,
        "正在唤醒海湾与家园…",
        hex_rgba("#3A3833"),
        scale=1,
        spacing_px=1,
    )

    # Segmented pixel meter (`IsleMillenniumTheme.draw_segmented_meter`: exact 12x12px + 11x1px + 4px = 159px)
    segs = 12
    gap = 1
    seg_w = 12
    mw = segs * seg_w + (segs - 1) * gap + 4
    mx, my, mh = tx, ly + 31, 10
    cv.fill_stepped_box(mx, my, mw, mh, (1,), hex_rgba("#FBF9F0"), hex_rgba("#5A544A"))
    for i in range(segs):
        sx = mx + 2 + i * (seg_w + gap)
        scol = hex_rgba("#3FAE72") if i < 5 else hex_rgba("#D6D0C0")
        cv.fill_rect(sx, my + 2, seg_w, mh - 4, scol)

    out_2x = cv.upscale_nearest(2)
    # Blit crisp 1:1 48x48 Spring Twig Robin silhouette centered vertically on left of LCD
    out_2x.blit(robin_48, lx * 2 + 18, ly * 2 + (lh * 2 - robin_48.height) // 2)
    return out_2x


def collect_shell_codepoints(extra_files: Sequence[Path] = ()) -> Set[int]:
    """Collects all printable ASCII + mandatory Chinese UI inventory + characters present in `shell.html`."""
    cps: Set[int] = set(range(0x20, 0x7F))
    for ch in WEB_LOADER_EXTRA_CHARS:
        cps.add(ord(ch))
    for p in extra_files:
        if p.is_file():
            txt = p.read_text(encoding="utf-8")
            # Strip existing base64 font payload before scanning
            txt = re.sub(r"data:font/woff;base64,[A-Za-z0-9+/=]+", "", txt)
            for ch in txt:
                if ord(ch) >= 0x20:
                    cps.add(ord(ch))
    return cps


def build_web_font_woff_b64(font: Optional[PixelTrueTypeFont] = None) -> Tuple[str, int, int]:
    if font is None:
        font = PixelTrueTypeFont(FONT_TTF_PATH.read_bytes())
    cps = collect_shell_codepoints([SHELL_HTML_PATH])
    woff_bytes = font.subset_to_woff1(cps, family_name="MaiValleyPixel")
    b64 = base64.b64encode(woff_bytes).decode("ascii")
    return b64, len(woff_bytes), len(cps)


def main() -> int:
    ap = argparse.ArgumentParser(description="Bake MaiValley Millennium pixel brand icons, boot splash & Web font subset.")
    ap.add_argument("--print-woff-b64", action="store_true", help="Print base64 WOFF1 subset only.")
    ap.add_argument("--inject-shell", action="store_true", help="Replace `__MV_PIXEL_FONT_WOFF_B64__` or existing data URI in shell.html.")
    args = ap.parse_args()

    font = PixelTrueTypeFont(FONT_TTF_PATH.read_bytes())
    b64, woff_len, cp_count = build_web_font_woff_b64(font)
    if args.print_woff_b64:
        print(b64)
        return 0

    UI_ASSETS_DIR.mkdir(parents=True, exist_ok=True)
    robin_48 = build_robin_mark_48()
    robin_bytes = robin_48.to_png_bytes()
    ROBIN_MARK_PNG_PATH.write_bytes(robin_bytes)

    wordmark_b, perch_dx, perch_dy = build_title_wordmark_b()
    TITLE_WORDMARK_PNG_PATH.write_bytes(wordmark_b.to_png_bytes())

    icon_64 = build_icon_64(robin_48)
    icon_256 = icon_64.upscale_nearest(4)
    ICON_PNG_PATH.write_bytes(icon_256.to_png_bytes())
    ROOT_ICON_SVG_PATH.write_text(icon_64.to_crisp_svg(scale=4), encoding="utf-8")

    splash_2x = build_boot_splash_2x(font, robin_48)
    SPLASH_PNG_PATH.write_bytes(splash_2x.to_png_bytes())

    print(
        f"[Bake] Wrote {ROBIN_MARK_PNG_PATH.relative_to(REPO_ROOT)} "
        f"({robin_48.width}x{robin_48.height}, {ROBIN_MARK_PNG_PATH.stat().st_size} B, pure_black={robin_48.count_pure_black()})"
    )
    print(
        f"[Bake] Wrote {TITLE_WORDMARK_PNG_PATH.relative_to(REPO_ROOT)} "
        f"({wordmark_b.width}x{wordmark_b.height}, perch=({perch_dx},{perch_dy}), "
        f"{TITLE_WORDMARK_PNG_PATH.stat().st_size} B, pure_black={wordmark_b.count_pure_black()})"
    )
    print(
        f"[Bake] Wrote {ICON_PNG_PATH.relative_to(REPO_ROOT)} "
        f"({icon_256.width}x{icon_256.height}, {ICON_PNG_PATH.stat().st_size} B, pure_black={icon_256.count_pure_black()})"
    )
    print(f"[Bake] Wrote {ROOT_ICON_SVG_PATH.relative_to(REPO_ROOT)} ({ROOT_ICON_SVG_PATH.stat().st_size} B)")
    print(
        f"[Bake] Wrote {SPLASH_PNG_PATH.relative_to(REPO_ROOT)} "
        f"({splash_2x.width}x{splash_2x.height}, {SPLASH_PNG_PATH.stat().st_size} B, pure_black={splash_2x.count_pure_black()})"
    )
    print(f"[Bake] Subset WOFF1 ready: {cp_count} codepoints -> {woff_len} B raw ({len(b64)} B base64)")

    if args.inject_shell and SHELL_HTML_PATH.is_file():
        src = SHELL_HTML_PATH.read_text(encoding="utf-8")
        uri = f"data:font/woff;base64,{b64}"
        if "__MV_PIXEL_FONT_WOFF_B64__" in src:
            updated = src.replace("__MV_PIXEL_FONT_WOFF_B64__", uri)
        else:
            updated, n = re.subn(r"data:font/woff;base64,[A-Za-z0-9+/=]+", uri, src, count=1)
            if n == 0:
                raise RuntimeError("No font placeholder or existing data:font/woff;base64 URI found in shell.html")
        robin_b64 = base64.b64encode(robin_bytes).decode("ascii")
        updated, en = re.subn(
            r'(<img[^>]*class="mv-emblem-icon"[^>]*src=")data:image/png;base64,[A-Za-z0-9+/=]+(")',
            rf"\g<1>data:image/png;base64,{robin_b64}\g<2>",
            updated,
            count=1,
            flags=re.DOTALL,
        )
        SHELL_HTML_PATH.write_text(updated, encoding="utf-8")
        print(f"[Bake] Injected WOFF1 subset & Robin emblem (matched={en}) into {SHELL_HTML_PATH.relative_to(REPO_ROOT)}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
