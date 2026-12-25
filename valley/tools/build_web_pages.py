#!/usr/bin/env python3
"""MaiValley Cloudflare Pages WebGL2 Build & < 25 MiB Auto-Chunking Pipeline.

Works identically on local macOS dev machines and Cloudflare Pages Linux build containers:
  1. Locates Godot 4.7.2 (or downloads official Linux binary when CF_PAGES=1 / --install-godot-if-missing).
  2. Fetches ONLY `version.txt` + `web_nothreads_release.zip` + `web_nothreads_debug.zip` (~20 MiB total)
     from Godot's 1.28 GB `.tpz` via HTTP 206 Range ZIP/ZIP64 Central Directory extraction (with automatic
     cleanup & full-stream fallback on any Range/ZIP error).
  3. Temporarily writes deterministic `valley/godot/export_presets.cfg` (threads=false, custom shell,
     exclude_filter="tools/*") and restores/removes it in `finally` so git working tree stays spotless.
  4. Exports to `valley/web-dist/` (or `--out-dir`), wires safe `Module["syncFS"]` into `index.js`,
     splits any file > 20 MiB into 18 MiB `.partNN` chunks + `chunks-manifest.json`, hard-asserts
     every output file is strictly < 24 MiB (Cloudflare Pages 25 MiB cap), and writes
     `maivalley-config.js` + Cloudflare Pages `_headers` (no COOP/COEP).
"""

from __future__ import annotations

import argparse
import hashlib
import ipaddress
import json
import os
import platform
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
import zipfile
import zlib
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parents[2]
VALLEY_ROOT = REPO_ROOT / "valley"
GODOT_PROJECT = VALLEY_ROOT / "godot"
DEFAULT_SHELL_HTML = VALLEY_ROOT / "web" / "shell.html"
DEFAULT_OUT_DIR = VALLEY_ROOT / "web-dist"
DEFAULT_CACHE_DIR = REPO_ROOT / ".web-build-cache"

DEFAULT_GODOT_VERSION = os.environ.get("GODOT_VERSION", "4.7.2-stable").strip() or "4.7.2-stable"
SPLIT_THRESHOLD_BYTES = 20 * 1024 * 1024  # 20 MiB
CHUNK_SIZE_BYTES = 18 * 1024 * 1024  # 18 MiB
HARD_MAX_FILE_BYTES = 24 * 1024 * 1024  # 24 MiB (< 25 MiB Cloudflare Pages limit)

USER_AGENT = "MaiValleyPagesBuilder/1.0"


def _template_version_dir(godot_version: str) -> str:
    """Convert release tag `4.7.2-stable` -> template dir `4.7.2.stable`."""
    if "-" in godot_version:
        head, tail = godot_version.split("-", 1)
        return f"{head}.{tail}"
    return godot_version


def _release_base_url(godot_version: str) -> str:
    return f"https://github.com/godotengine/godot/releases/download/{godot_version}"


def _http_range_get(url: str, start: int, end: int, timeout: float = 120.0) -> Tuple[bytes, int, str]:
    req = urllib.request.Request(
        url,
        headers={
            "Range": f"bytes={start}-{end}",
            "User-Agent": USER_AGENT,
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        data = resp.read()
        return data, int(resp.status), resp.geturl()


def _probe_range_support(url: str) -> Tuple[bool, int, str]:
    """Resolves redirects and checks HTTP 206 Range support + total Content-Range length."""
    try:
        req = urllib.request.Request(
            url,
            headers={"Range": "bytes=0-0", "User-Agent": USER_AGENT},
        )
        with urllib.request.urlopen(req, timeout=45.0) as resp:
            final_url = resp.geturl()
            if int(resp.status) == 206:
                cr = resp.headers.get("Content-Range", "")
                if "/" in cr:
                    total_s = cr.rsplit("/", 1)[-1].strip()
                    if total_s.isdigit():
                        return True, int(total_s), final_url
            return False, int(resp.headers.get("Content-Length", "0") or 0), final_url
    except Exception as exc:
        print(f"  [Templates] Range probe failed ({exc}); will fallback if needed.")
        return False, 0, url


def _parse_central_directory(cd: bytes) -> Dict[str, Dict[str, int]]:
    """Parses ZIP / ZIP64 Central Directory records into `{name: {comp, csize, usize, crc, lhoff}}`."""
    entries: Dict[str, Dict[str, int]] = {}
    pos = 0
    total = len(cd)
    while pos + 46 <= total:
        if cd[pos : pos + 4] != b"PK\x01\x02":
            break
        (
            _sig,
            _vm,
            _vn,
            _flags,
            comp,
            _mt,
            _md,
            crc,
            csize,
            usize,
            nlen,
            elen,
            clen,
            _dsk,
            _iattr,
            _eattr,
            lhoff,
        ) = struct.unpack_from("<IHHHHHHIIIHHHHHII", cd, pos)
        name = cd[pos + 46 : pos + 46 + nlen].decode("utf-8", "replace")
        extra = cd[pos + 46 + nlen : pos + 46 + nlen + elen]
        ep = 0
        while ep + 4 <= len(extra):
            hid, hsz = struct.unpack_from("<HH", extra, ep)
            if hid == 1:
                zoff = ep + 4
                if usize == 0xFFFFFFFF and zoff + 8 <= ep + 4 + hsz:
                    (usize,) = struct.unpack_from("<Q", extra, zoff)
                    zoff += 8
                if csize == 0xFFFFFFFF and zoff + 8 <= ep + 4 + hsz:
                    (csize,) = struct.unpack_from("<Q", extra, zoff)
                    zoff += 8
                if lhoff == 0xFFFFFFFF and zoff + 8 <= ep + 4 + hsz:
                    (lhoff,) = struct.unpack_from("<Q", extra, zoff)
                    zoff += 8
            ep += 4 + hsz
        entries[name] = {
            "comp": comp,
            "csize": csize,
            "usize": usize,
            "crc": crc,
            "lhoff": lhoff,
        }
        pos += 46 + nlen + elen + clen
    return entries


def _extract_tpz_members_via_range(
    tpz_url: str,
    wanted: Dict[str, Path],
) -> bool:
    """Extracts specific ZIP members from a remote `.tpz` via HTTP 206 Range requests."""
    tmp_paths: List[Path] = []
    try:
        ok_range, total_size, final_url = _probe_range_support(tpz_url)
        if not ok_range or total_size <= 22:
            return False

        print(f"  [Templates] HTTP 206 Range active on TPZ ({total_size / 1048576:.1f} MiB total); reading ZIP Central Directory...")
        tail_len = min(65558, total_size)
        tail, status, _ = _http_range_get(final_url, total_size - tail_len, total_size - 1)
        if status != 206:
            return False

        eocd_pos = tail.rfind(b"PK\x05\x06")
        if eocd_pos < 0:
            return False
        _, _, _, _, _, cd_size, cd_offset, _ = struct.unpack_from("<IHHHHIIH", tail, eocd_pos)
        if cd_size == 0xFFFFFFFF or cd_offset == 0xFFFFFFFF:
            loc_pos = tail.rfind(b"PK\x06\x07", 0, eocd_pos)
            if loc_pos < 0:
                return False
            _, _, z64_eocd_off, _ = struct.unpack_from("<IIQI", tail, loc_pos)
            z64_buf, z_st, _ = _http_range_get(final_url, z64_eocd_off, z64_eocd_off + 55)
            if z_st != 206 or z64_buf[:4] != b"PK\x06\x06":
                return False
            cd_size, cd_offset = struct.unpack_from("<QQ", z64_buf, 40)

        cd_bytes, cd_st, _ = _http_range_get(final_url, cd_offset, cd_offset + cd_size - 1)
        if cd_st != 206:
            return False
        entries = _parse_central_directory(cd_bytes)

        for member_name, dst_path in wanted.items():
            if member_name not in entries:
                print(f"  [Templates] Member '{member_name}' not found in TPZ central directory.")
                return False
            meta = entries[member_name]
            if dst_path.is_file() and dst_path.stat().st_size == meta["usize"]:
                print(f"  [Templates] Reusing cached {dst_path.name} ({meta['usize'] / 1048576:.2f} MiB)")
                continue
            lhoff = meta["lhoff"]
            lh, lh_st, _ = _http_range_get(final_url, lhoff, lhoff + 29)
            if lh_st != 206 or lh[:4] != b"PK\x03\x04":
                return False
            _, _, _, _, _, _, _, _, _, lnlen, lelen = struct.unpack_from("<IHHHHHIIIHH", lh, 0)
            data_start = lhoff + 30 + lnlen + lelen
            data_end = data_start + meta["csize"] - 1
            print(f"  [Templates] Range-fetching {member_name} ({meta['csize'] / 1048576:.2f} MiB)...")
            raw, d_st, _ = _http_range_get(final_url, data_start, data_end, timeout=240.0)
            if d_st != 206 or len(raw) != meta["csize"]:
                return False
            if meta["comp"] == 0:
                payload = raw
            elif meta["comp"] == 8:
                payload = zlib.decompress(raw, -zlib.MAX_WBITS)
            else:
                raise RuntimeError(f"Unsupported ZIP compression method {meta['comp']} for {member_name}")
            actual_crc = zlib.crc32(payload) & 0xFFFFFFFF
            if actual_crc != meta["crc"]:
                raise RuntimeError(f"CRC mismatch extracting {member_name}: got {actual_crc:#x}, expected {meta['crc']:#x}")
            dst_path.parent.mkdir(parents=True, exist_ok=True)
            tmp_path = dst_path.with_suffix(dst_path.suffix + ".tmp")
            tmp_paths.append(tmp_path)
            tmp_path.write_bytes(payload)
            os.replace(tmp_path, dst_path)
            print(f"  [Templates] Extracted {dst_path.name} ({len(payload) / 1048576:.2f} MiB, CRC OK)")
        return True
    except Exception as exc:
        print(f"  [Templates] Range extraction failed ({exc}); cleaning partials and falling back to full TPZ download.")
        for tp in tmp_paths:
            tp.unlink(missing_ok=True)
        for dst_path in wanted.values():
            dst_path.with_suffix(dst_path.suffix + ".tmp").unlink(missing_ok=True)
        return False


def _extract_tpz_members_fallback_full(tpz_url: str, wanted: Dict[str, Path], cache_dir: Path) -> None:
    """Fallback full TPZ streaming download if HTTP Range is unavailable."""
    tmp_tpz = cache_dir / "export_templates_download.tpz.tmp"
    print(f"  [Templates] Falling back to full TPZ download: {tpz_url}")
    req = urllib.request.Request(tpz_url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=600.0) as resp, tmp_tpz.open("wb") as out_f:
            shutil.copyfileobj(resp, out_f, length=1024 * 1024)
        with zipfile.ZipFile(tmp_tpz) as zf:
            for member_name, dst_path in wanted.items():
                dst_path.parent.mkdir(parents=True, exist_ok=True)
                data = zf.read(member_name)
                tmp_out = dst_path.with_suffix(dst_path.suffix + ".tmp")
                tmp_out.write_bytes(data)
                os.replace(tmp_out, dst_path)
                print(f"  [Templates] Extracted {dst_path.name} ({len(data) / 1048576:.2f} MiB)")
    finally:
        if tmp_tpz.exists():
            tmp_tpz.unlink(missing_ok=True)


def _native_godot_template_dirs(tpl_ver: str) -> List[Path]:
    home = Path.home()
    cands = [
        home / "Library" / "Application Support" / "Godot" / "export_templates" / tpl_ver,
        home / ".local" / "share" / "godot" / "export_templates" / tpl_ver,
    ]
    xdg = os.environ.get("XDG_DATA_HOME", "").strip()
    if xdg:
        cands.insert(0, Path(xdg) / "godot" / "export_templates" / tpl_ver)
    return cands


def ensure_web_templates(
    godot_version: str,
    cache_dir: Path,
) -> Path:
    """Ensures `version.txt`, `web_nothreads_release.zip`, and `web_nothreads_debug.zip` (~20 MiB) exist in cache."""
    tpl_ver = _template_version_dir(godot_version)
    tpl_dir = cache_dir / "templates" / tpl_ver
    tpl_dir.mkdir(parents=True, exist_ok=True)

    # Godot 4.7 Web preset validator checks both debug & release template existence even on --export-release.
    required_files = ["version.txt", "web_nothreads_release.zip", "web_nothreads_debug.zip"]

    # Copy from native system install if already present locally
    for native_dir in _native_godot_template_dirs(tpl_ver):
        if native_dir.is_dir():
            for fname in required_files:
                src = native_dir / fname
                dst = tpl_dir / fname
                if src.is_file() and not dst.is_file():
                    shutil.copy2(src, dst)
                    print(f"  [Templates] Copied local {fname} from {native_dir}")

    missing = {f"templates/{f}": tpl_dir / f for f in required_files if not (tpl_dir / f).is_file()}
    if not missing:
        print(f"  [Templates] Using cached Web export templates in {tpl_dir}")
        return tpl_dir

    tpz_url = f"{_release_base_url(godot_version)}/Godot_v{godot_version}_export_templates.tpz"
    ok = _extract_tpz_members_via_range(tpz_url, missing)
    if not ok:
        _extract_tpz_members_fallback_full(tpz_url, missing, cache_dir)

    for fname in required_files:
        p = tpl_dir / fname
        if not p.is_file() or p.stat().st_size <= 0:
            raise RuntimeError(f"Export template missing after download: {p}")
    return tpl_dir


def resolve_or_install_godot(
    explicit_bin: str,
    godot_version: str,
    cache_dir: Path,
    install_if_missing: bool,
) -> str:
    """Finds local Godot binary or installs official Linux headless binary for Cloudflare Pages / CI."""
    for cand in [explicit_bin.strip(), os.environ.get("GODOT_BIN", "").strip()]:
        if cand and Path(cand).is_file():
            return cand

    for exe in ("godot", "godot4"):
        found = shutil.which(exe)
        if found:
            return found

    mac_app = Path("/Applications/Godot.app/Contents/MacOS/Godot")
    if mac_app.is_file():
        return str(mac_app)

    linux_suffix = ""
    if sys.platform.startswith("linux"):
        arch = platform.machine().lower()
        if arch in ("x86_64", "amd64"):
            linux_suffix = "linux.x86_64"
        elif arch in ("aarch64", "arm64"):
            linux_suffix = "linux.arm64"
        if linux_suffix:
            cached_linux_bin = cache_dir / "godot" / godot_version / f"Godot_v{godot_version}_{linux_suffix}"
            if cached_linux_bin.is_file():
                return str(cached_linux_bin)

    is_cf_pages = os.environ.get("CF_PAGES", "").strip().lower() in ("1", "true", "yes")
    if (install_if_missing or is_cf_pages) and sys.platform.startswith("linux"):
        if not linux_suffix:
            raise RuntimeError(f"Unsupported Linux arch for automatic Godot download: {platform.machine()}")
        zip_name = f"Godot_v{godot_version}_{linux_suffix}.zip"
        inner_name = f"Godot_v{godot_version}_{linux_suffix}"

        dl_dir = cache_dir / "godot" / godot_version
        dl_dir.mkdir(parents=True, exist_ok=True)
        bin_path = dl_dir / inner_name
        if not bin_path.is_file():
            url = f"{_release_base_url(godot_version)}/{zip_name}"
            zip_tmp = dl_dir / f"{zip_name}.tmp"
            print(f"  [Godot] Downloading {url} ...")
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            try:
                with urllib.request.urlopen(req, timeout=300.0) as resp, zip_tmp.open("wb") as out_f:
                    shutil.copyfileobj(resp, out_f, length=1024 * 1024)
                with zipfile.ZipFile(zip_tmp) as zf:
                    member = inner_name if inner_name in zf.namelist() else zf.namelist()[0]
                    bin_tmp = dl_dir / f"{inner_name}.tmp"
                    bin_tmp.write_bytes(zf.read(member))
                    bin_tmp.chmod(bin_tmp.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
                    os.replace(bin_tmp, bin_path)
            finally:
                if zip_tmp.exists():
                    zip_tmp.unlink(missing_ok=True)
        return str(bin_path)

    raise FileNotFoundError(
        "Could not find Godot binary. Install Godot 4.7.2, set GODOT_BIN, or pass --install-godot-if-missing on Linux."
    )


def _is_valid_port_str(port_s: str) -> bool:
    if not port_s or len(port_s) > 5 or port_s.startswith("0") or not port_s.isascii() or not port_s.isdigit():
        return False
    port_n = int(port_s)
    return 1 <= port_n <= 65535


def _is_valid_host_or_ipv4(host: str) -> bool:
    if not host or len(host) > 253 or not host.isascii():
        return False
    if host.startswith((".", "-")) or host.endswith((".", "-")) or ".." in host:
        return False
    labels = host.split(".")
    all_numeric = True
    for lbl in labels:
        if not lbl or lbl.startswith("-") or lbl.endswith("-"):
            return False
        if not all(ch.isalnum() or ch == "-" for ch in lbl):
            return False
        if not lbl.isdigit():
            all_numeric = False
    if all_numeric:
        if len(labels) != 4:
            return False
        for oct_s in labels:
            if len(oct_s) > 3 or (len(oct_s) > 1 and oct_s.startswith("0")) or int(oct_s) > 255:
                return False
    return True


def _normalize_http_url(raw: str) -> str:
    for ch in raw:
        o = ord(ch)
        if (o < 32 and o not in (9, 10, 13)) or o == 127:
            print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (control character)")
            return ""
    s = raw.strip()
    if not s:
        return ""
    for ch in s:
        o = ord(ch)
        if o <= 32 or o == 127 or ch in "?#\\@":
            print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (forbidden character/whitespace)")
            return ""
    if s.startswith("http://"):
        scheme = "http://"
        rest = s[len("http://") :]
    elif s.startswith("https://"):
        scheme = "https://"
        rest = s[len("https://") :]
    else:
        print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (expected http:// or https://)")
        return ""
    if not rest or rest.startswith("/"):
        print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (missing host)")
        return ""
    slash_pos = rest.find("/")
    authority = rest[:slash_pos] if slash_pos >= 0 else rest
    path = rest[slash_pos:] if slash_pos >= 0 else ""
    if not authority:
        print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (empty authority)")
        return ""
    if authority.startswith("["):
        rb = authority.find("]")
        if rb <= 1:
            print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (malformed IPv6 host)")
            return ""
        inner_v6 = authority[1:rb]
        try:
            ipaddress.IPv6Address(inner_v6)
        except ValueError:
            print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (invalid IPv6 literal)")
            return ""
        tail = authority[rb + 1 :]
        if tail:
            if not tail.startswith(":") or not _is_valid_port_str(tail[1:]):
                print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (invalid port)")
                return ""
    else:
        if "[" in authority or "]" in authority:
            print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (invalid bracket in host)")
            return ""
        if ":" in authority:
            if authority.count(":") > 1:
                print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (ambiguous colon in authority)")
                return ""
            host, port_s = authority.split(":", 1)
            if not _is_valid_port_str(port_s):
                print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (invalid port)")
                return ""
        else:
            host = authority
        if not _is_valid_host_or_ipv4(host):
            print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (invalid host)")
            return ""
    clean_path = path.rstrip("/")
    if clean_path:
        for seg in clean_path[1:].split("/"):
            dec = urllib.parse.unquote(seg)
            if not seg or seg == ".." or dec == ".." or "/" in dec or "\\" in dec:
                print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (forbidden path segment)")
                return ""
    normalized = scheme + authority + clean_path
    parsed = urllib.parse.urlsplit(normalized)
    try:
        port_val = parsed.port
    except ValueError:
        print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (port parse error)")
        return ""
    if parsed.scheme not in ("http", "https") or not parsed.netloc or parsed.username is not None or parsed.password is not None:
        print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (invalid parsed URL)")
        return ""
    if port_val is not None and not (1 <= port_val <= 65535):
        print(f"  [Config] WARNING: Ignoring invalid Harbor URL '{raw}' (port out of range)")
        return ""
    return normalized


def _parse_bool_env(raw: str) -> bool:
    return raw.strip().lower() in ("1", "true", "yes", "on")


def _cfg_escape(val: str) -> str:
    return val.replace("\\", "\\\\").replace('"', '\\"')


def _project_enables_etc2_astc() -> bool:
    proj_file = GODOT_PROJECT / "project.godot"
    if not proj_file.is_file():
        return False
    txt = proj_file.read_text(encoding="utf-8", errors="replace")
    return "textures/vram_compression/import_etc2_astc=true" in txt


def _build_export_presets_cfg(
    export_html_path: Path,
    shell_html_path: Path,
    release_template_zip: Path,
    debug_template_zip: Optional[Path] = None,
) -> str:
    rel_tpl = _cfg_escape(str(release_template_zip.resolve()))
    dbg_tpl = _cfg_escape(str(debug_template_zip.resolve())) if (debug_template_zip and debug_template_zip.is_file()) else ""
    shell_p = _cfg_escape(str(shell_html_path.resolve()))
    out_p = _cfg_escape(str(export_html_path.resolve()))
    vram_mobile = "true" if _project_enables_etc2_astc() else "false"
    return f"""[preset.0]

name="Web"
platform="Web"
runnable=true
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter=""
exclude_filter="tools/*"
export_path="{out_p}"
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2

[preset.0.options]

custom_template/debug="{dbg_tpl}"
custom_template/release="{rel_tpl}"
variant/extensions_support=false
variant/thread_support=false
vram_texture_compression/for_desktop=true
vram_texture_compression/for_mobile={vram_mobile}
html/export_icon=true
html/custom_html_shell="{shell_p}"
html/head_include=""
html/canvas_resize_policy=2
html/canvas_focus_on_start=true
html/experimental_virtual_keyboard=false
progressive_web_app/enabled=false
progressive_web_app/ensure_cross_origin_isolation_headers=false
progressive_web_app/offline_page=""
progressive_web_app/icon_144x144=""
progressive_web_app/icon_180x180=""
progressive_web_app/icon_512x512=""
progressive_web_app/background_color=Color(0.929412, 0.894118, 0.827451, 1)
"""


def _prepare_isolated_export_env(tpl_dir: Path, tpl_ver: str, iso_root: Path) -> Dict[str, str]:
    home_dir = iso_root / "home"
    xdg_data = iso_root / "xdg_data"
    xdg_cfg = iso_root / "xdg_config"
    xdg_cache = iso_root / "xdg_cache"
    for d in (home_dir, xdg_data, xdg_cfg, xdg_cache):
        d.mkdir(parents=True, exist_ok=True)

    # Link/copy templates into both macOS and Linux Godot template search paths
    tpl_targets = [
        home_dir / "Library" / "Application Support" / "Godot" / "export_templates" / tpl_ver,
        xdg_data / "godot" / "export_templates" / tpl_ver,
    ]
    for target in tpl_targets:
        target.parent.mkdir(parents=True, exist_ok=True)
        if not target.exists():
            try:
                os.symlink(str(tpl_dir.resolve()), str(target))
            except OSError:
                shutil.copytree(tpl_dir, target)

    env = dict(os.environ)
    env["HOME"] = str(home_dir)
    env["XDG_DATA_HOME"] = str(xdg_data)
    env["XDG_CONFIG_HOME"] = str(xdg_cfg)
    env["XDG_CACHE_HOME"] = str(xdg_cache)
    return env


def _patch_exported_index_js(index_js_path: Path) -> bool:
    """Wraps `GodotFS.sync` in a single coalescing sync queue and exposes `Module["syncFS"]`."""
    if not index_js_path.is_file():
        return False
    src = index_js_path.read_text(encoding="utf-8")
    if "GodotFS._mvCoalescedSync" in src:
        return True
    anchor = 'Module["initFS"]=GodotFS.init;'
    if anchor not in src:
        print("  [Post] WARNING: Could not find Module['initFS'] anchor in index.js; skipping syncFS export.")
        return False
    hook = (
        'Module["initFS"]=GodotFS.init;'
        '(function(){'
        'if(GodotFS._mvCoalescedSync)return;'
        'GodotFS._mvCoalescedSync=true;'
        'var origSync=GodotFS.sync;'
        'var activePass=null;'
        'var queuedPass=null;'
        'var queuedResolve=null;'
        'var startPass=function(){'
        'return new Promise(function(resolve){'
        'var settled=false;'
        'var done=function(err){'
        'if(settled)return;'
        'settled=true;'
        'if(queuedPass){'
        'var qResolve=queuedResolve;'
        'queuedPass=null;'
        'queuedResolve=null;'
        'activePass=startPass();'
        'GodotOS._fs_sync_promise=activePass;'
        'activePass.then(qResolve);'
        '}else{'
        'activePass=null;'
        '}'
        'resolve(err);'
        '};'
        'try{Promise.resolve().then(function(){return origSync.call(GodotFS);}).then(done,done);}catch(e){done(e);}'
        '});'
        '};'
        'GodotFS.sync=function(){'
        'if(!activePass){'
        'activePass=startPass();'
        'GodotOS._fs_sync_promise=activePass;'
        'return activePass;'
        '}'
        'if(!queuedPass){'
        'queuedPass=new Promise(function(resolve){queuedResolve=resolve;});'
        'GodotOS._fs_sync_promise=queuedPass;'
        '}'
        'return queuedPass;'
        '};'
        'Module["syncFS"]=GodotFS.sync;'
        '})();'
    )
    index_js_path.write_text(src.replace(anchor, hook, 1), encoding="utf-8")
    return True


def _mime_for_file(filename: str) -> str:
    low = filename.lower()
    if low.endswith(".wasm"):
        return "application/wasm"
    if low.endswith(".pck"):
        return "application/octet-stream"
    if low.endswith(".js"):
        return "application/javascript; charset=utf-8"
    return "application/octet-stream"


def _chunk_oversized_files(out_dir: Path) -> Dict[str, Any]:
    """Splits any file > SPLIT_THRESHOLD_BYTES into CHUNK_SIZE_BYTES `.partNN` files and removes originals."""
    manifest_files: Dict[str, Any] = {}
    all_files = sorted(p for p in out_dir.rglob("*") if p.is_file())
    for fp in all_files:
        rel = fp.relative_to(out_dir).as_posix()
        if rel in ("chunks-manifest.json", "maivalley-config.js", "_headers") or ".part" in fp.name:
            continue
        size = fp.stat().st_size
        if size <= SPLIT_THRESHOLD_BYTES:
            continue

        h = hashlib.sha256()
        parts: List[str] = []
        part_idx = 0
        with fp.open("rb") as in_f:
            while True:
                buf = in_f.read(CHUNK_SIZE_BYTES)
                if not buf:
                    break
                h.update(buf)
                part_name = f"{fp.name}.part{part_idx:02d}"
                part_path = fp.with_name(part_name)
                part_path.write_bytes(buf)
                parts.append(part_path.relative_to(out_dir).as_posix())
                part_idx += 1

        fp.unlink()
        manifest_files[rel] = {
            "mime": _mime_for_file(fp.name),
            "totalBytes": size,
            "sha256": h.hexdigest(),
            "parts": parts,
        }
        print(
            f"  [Chunk] Split {rel} ({size / 1048576:.2f} MiB) -> {len(parts)} parts "
            f"(max {CHUNK_SIZE_BYTES / 1048576:.0f} MiB each)"
        )

    manifest = {
        "version": 1,
        "chunkSizeBytes": CHUNK_SIZE_BYTES,
        "files": manifest_files,
    }
    (out_dir / "chunks-manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    return manifest


def _write_runtime_config(out_dir: Path, harbor_url: str, free_wardrobe: bool) -> None:
    cfg = {
        "harborUrl": harbor_url,
        "freeWardrobe": bool(free_wardrobe),
        "buildTimeUtc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    cfg_json = json.dumps(cfg, indent=2, ensure_ascii=True).replace("</", r"<\/")
    js = (
        "// Generated at build time by valley/tools/build_web_pages.py\n"
        "window.MAIVALLEY_CONFIG = Object.assign({}, window.MAIVALLEY_CONFIG || {}, "
        + cfg_json
        + ");\n"
    )
    (out_dir / "maivalley-config.js").write_text(js, encoding="utf-8")


def _write_cloudflare_headers(out_dir: Path) -> None:
    # Intentionally omit COOP/COEP so single-threaded WASM works cleanly across mobile Safari
    # and cross-origin Cloudflare Workers Harbor requests.
    headers_txt = """/
  Cache-Control: no-cache, must-revalidate
  X-Content-Type-Options: nosniff

/index.html
  Cache-Control: no-cache, must-revalidate
  X-Content-Type-Options: nosniff

/maivalley-config.js
  Cache-Control: no-cache, must-revalidate
  X-Content-Type-Options: nosniff

/chunks-manifest.json
  Cache-Control: no-cache, must-revalidate
  X-Content-Type-Options: nosniff

/*.part*
  Content-Type: application/octet-stream
  Cache-Control: public, max-age=3600, must-revalidate
  X-Content-Type-Options: nosniff

/*.wasm
  Content-Type: application/wasm
  Cache-Control: public, max-age=3600, must-revalidate
  X-Content-Type-Options: nosniff

/*.pck
  Content-Type: application/octet-stream
  Cache-Control: public, max-age=3600, must-revalidate
  X-Content-Type-Options: nosniff

/*.js
  Cache-Control: public, max-age=3600, must-revalidate
  X-Content-Type-Options: nosniff
"""
    (out_dir / "_headers").write_text(headers_txt, encoding="utf-8")


def _assert_pages_size_budget(out_dir: Path) -> Tuple[str, int, int]:
    max_file = ""
    max_bytes = 0
    total_bytes = 0
    oversized: List[Tuple[str, int]] = []
    for fp in sorted(p for p in out_dir.rglob("*") if p.is_file()):
        sz = fp.stat().st_size
        rel = fp.relative_to(out_dir).as_posix()
        total_bytes += sz
        if sz > max_bytes:
            max_bytes = sz
            max_file = rel
        if sz >= HARD_MAX_FILE_BYTES:
            oversized.append((rel, sz))
    if oversized:
        details = ", ".join(f"{name} ({sz / 1048576:.2f} MiB)" for name, sz in oversized)
        raise AssertionError(
            f"Cloudflare Pages 25 MiB limit violation (>= 24 MiB hard cap): {details}"
        )
    return max_file, max_bytes, total_bytes


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Build MaiValley WebGL2 bundle for Cloudflare Pages (< 25 MiB chunks).")
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR, help="Output directory (default: valley/web-dist)")
    parser.add_argument("--cache-dir", type=Path, default=DEFAULT_CACHE_DIR, help="Download/template cache directory")
    parser.add_argument("--godot-bin", type=str, default="", help="Explicit path to Godot 4.7.2 binary")
    parser.add_argument("--godot-version", type=str, default=DEFAULT_GODOT_VERSION, help="Godot release tag (default: 4.7.2-stable)")
    parser.add_argument("--shell-html", type=Path, default=DEFAULT_SHELL_HTML, help="Custom HTML shell path")
    parser.add_argument("--harbor-url", type=str, default="", help="Harbor Worker URL override for maivalley-config.js")
    parser.add_argument("--free-wardrobe", action="store_true", help="Enable freeWardrobe=true in maivalley-config.js")
    parser.add_argument("--debug", action="store_true", help="Use --export-debug instead of --export-release")
    parser.add_argument("--install-godot-if-missing", action="store_true", help="Auto-download Godot Linux binary if missing")
    args = parser.parse_args(argv)

    out_dir = args.out_dir.resolve()
    cache_dir = args.cache_dir.resolve()
    shell_html = args.shell_html.resolve()
    if not shell_html.is_file():
        raise FileNotFoundError(f"Custom HTML shell not found: {shell_html}")

    godot_bin = resolve_or_install_godot(args.godot_bin, args.godot_version, cache_dir, args.install_godot_if_missing)
    ver_res = subprocess.run([godot_bin, "--version"], capture_output=True, text=True, timeout=30)
    print(f"[MaiValley Web Build] Godot: {godot_bin} ({ver_res.stdout.strip()})")

    tpl_ver = _template_version_dir(args.godot_version)
    tpl_dir = ensure_web_templates(args.godot_version, cache_dir)

    # Clean output dir
    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    export_html_path = out_dir / "index.html"

    # Preserve existing local export_presets.cfg if any; restore cleanly in finally
    presets_path = GODOT_PROJECT / "export_presets.cfg"
    prior_presets_bytes: Optional[bytes] = presets_path.read_bytes() if presets_path.is_file() else None
    iso_root = Path(tempfile.mkdtemp(prefix="maivalley_web_export_"))

    try:
        iso_env = _prepare_isolated_export_env(tpl_dir, tpl_ver, iso_root)

        # Ensure Godot import cache exists (crucial on fresh Cloudflare Pages containers)
        class_cache = GODOT_PROJECT / ".godot" / "global_script_class_cache.cfg"
        if not class_cache.is_file():
            print("  [Import] Warming up Godot .godot/ resource import cache...")
            imp_r = subprocess.run(
                [godot_bin, "--headless", "--audio-driver", "Dummy", "--path", str(GODOT_PROJECT), "--import", "--quit"],
                env=iso_env,
                capture_output=True,
                text=True,
                timeout=300,
            )
            if imp_r.returncode != 0 and not class_cache.is_file():
                raise RuntimeError(f"Godot --import failed ({imp_r.returncode}):\n{imp_r.stdout}\n{imp_r.stderr}")

        presets_cfg = _build_export_presets_cfg(
            export_html_path,
            shell_html,
            tpl_dir / "web_nothreads_release.zip",
            tpl_dir / "web_nothreads_debug.zip",
        )
        presets_path.write_text(presets_cfg, encoding="utf-8")

        export_flag = "--export-debug" if args.debug else "--export-release"
        print(f"  [Export] Running Godot {export_flag} 'Web' -> {export_html_path} ...")
        exp_cmd = [
            godot_bin,
            "--headless",
            "--audio-driver",
            "Dummy",
            "--path",
            str(GODOT_PROJECT),
            export_flag,
            "Web",
            str(export_html_path),
        ]
        exp_r = subprocess.run(exp_cmd, env=iso_env, capture_output=True, text=True, timeout=600)
        if exp_r.returncode != 0 or not export_html_path.is_file():
            raise RuntimeError(
                f"Godot Web export failed (rc={exp_r.returncode}):\nSTDOUT:\n{exp_r.stdout}\nSTDERR:\n{exp_r.stderr}"
            )
    finally:
        if prior_presets_bytes is not None:
            presets_path.write_bytes(prior_presets_bytes)
        elif presets_path.exists():
            presets_path.unlink(missing_ok=True)
        shutil.rmtree(iso_root, ignore_errors=True)

    # Post-processing
    if _patch_exported_index_js(out_dir / "index.js"):
        print("  [Post] Wired safe Module['syncFS'] bridge into index.js")

    manifest = _chunk_oversized_files(out_dir)

    raw_harbor = (
        args.harbor_url.strip()
        or os.environ.get("MAIVALLEY_HARBOR_URL", "").strip()
        or os.environ.get("HARBOR_WORKER_URL", "").strip()
    )
    harbor_url = _normalize_http_url(raw_harbor)
    free_wardrobe = args.free_wardrobe or _parse_bool_env(os.environ.get("MAIVALLEY_FREE_WARDROBE", ""))
    _write_runtime_config(out_dir, harbor_url, free_wardrobe)
    _write_cloudflare_headers(out_dir)

    max_file, max_bytes, total_bytes = _assert_pages_size_budget(out_dir)
    print("\n[MaiValley Web Build] SUCCESS")
    print(f"  Output dir    : {out_dir}")
    print(f"  Total size    : {total_bytes / 1048576:.2f} MiB")
    print(f"  Largest file  : {max_file} ({max_bytes / 1048576:.2f} MiB < 24.00 MiB hard cap)")
    print(f"  Chunked files : {len(manifest.get('files', {}))} ({', '.join(sorted(manifest.get('files', {}).keys())) or 'none'})")
    print(f"  Harbor URL    : {harbor_url or '(offline solo stroll unless ?harbor_url= passed)'}")
    print(f"  Free Wardrobe : {free_wardrobe}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
