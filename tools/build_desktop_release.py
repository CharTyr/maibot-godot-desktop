#!/usr/bin/env python3
"""MaiValley Desktop Multi-Arch & Standalone `.pck` GitHub Releases Builder.

Pure Python 3 standard library only (zero external packages, zero Cloudflare R2).
Provides four composable CLI subcommands for CI and local release packaging:
  - `resolve-template` : Probes same-repo custom trimmed Godot templates
                         (`godot-templates-<ver>` on GitHub Releases) with
                         graceful fallback to official Godot `<ver>` `.tpz`.
  - `export-windows`   : Exports `MaiValley-Windows-x86_64.zip` with standalone
                         (non-embedded) `.pck` (`binary_format/embed_pck=false`),
                         `include_filter="*.mid,*.fstep"`, `exclude_filter="tools/*,assets/fonts/fusion-pixel-12px-zh_hans.ttf"`,
                         `script_export_mode=2`, and automatic `export_presets.cfg`
                         cleanup/restoration.
  - `export-pck`       : Exports standalone cross-platform `MaiValley-data-<version>.pck`
                         via Godot `--export-pack` for ~19 MiB incremental updates
                         across clients running the same Godot engine version.
  - `build-manifest`   : Scans a release output directory and generates
                         `release-manifest.json` (with `pck_only_update` metadata,
                         SHA-256, and byte sizes) plus `SHA256SUMS.txt`.
  - `prepare-macos-template` : Resolves custom `macos_arm64_release.zip` +
                         `macos_x86_64_release.zip` on macOS and combines them via
                         `lipo -create` into `<cache>/templates/<ver>/macos.zip` so
                         `build_macos_app.py --arch arm64|x86_64` reuses trimmed
                         templates seamlessly (or falls back cleanly to official).
"""

from __future__ import annotations

import argparse
import contextlib
import hashlib
import json
import os
import platform as py_platform
import re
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
from typing import Any, Callable, Dict, Iterator, List, Optional, Sequence, Tuple

REPO_ROOT = Path(__file__).resolve().parents[1]
VALLEY_ROOT = REPO_ROOT
GODOT_PROJECT = VALLEY_ROOT / "godot"
DEFAULT_OUT_DIR = VALLEY_ROOT / "desktop-dist"
DEFAULT_CACHE_DIR = REPO_ROOT / ".desktop-build-cache"

DEFAULT_GODOT_VERSION = os.environ.get("GODOT_VERSION", "4.7.2-stable").strip() or "4.7.2-stable"
DEFAULT_GITHUB_REPO = os.environ.get("MAIVALLEY_GITHUB_REPO", "Majowaveon/MaiValley").strip() or "Majowaveon/MaiValley"
DEFAULT_APP_NAME = "MaiValley"

INCLUDE_FILTER = "*.mid,*.fstep"
EXCLUDE_FILTER = "tools/*,assets/fonts/fusion-pixel-12px-zh_hans.ttf"
USER_AGENT = "MaiValleyDesktopReleaseBuilder/1.0"

_VERSION_LINE_RE = re.compile(r'^config/version="([^"]+)"', re.MULTILINE)
_SAFE_TOKEN_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$")
_SAFE_REPO_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
_PCK_ARTIFACT_RE = re.compile(r"^MaiValley-data-(.+)\.pck$")

VALID_TEMPLATE_PLATFORMS: Tuple[str, ...] = (
    "web",
    "macos_arm64",
    "macos_x86_64",
    "windows_x86_64",
)

CUSTOM_TEMPLATE_ASSETS: Dict[str, str] = {
    "web": "web_nothreads_release.zip",
    "macos_arm64": "macos_arm64_release.zip",
    "macos_x86_64": "macos_x86_64_release.zip",
    "windows_x86_64": "windows_release_x86_64.exe",
}

OFFICIAL_TPZ_MEMBERS: Dict[str, str] = {
    "web": "templates/web_nothreads_release.zip",
    "macos_arm64": "templates/macos.zip",
    "macos_x86_64": "templates/macos.zip",
    "windows_x86_64": "templates/windows_release_x86_64.exe",
}

KNOWN_ARTIFACT_SPECS: Dict[str, Dict[str, str]] = {
    "MaiValley-macOS-arm64.zip": {
        "platform": "macos",
        "arch": "arm64",
        "kind": "desktop_bundle",
        "label": "macOS (Apple Silicon)",
    },
    "MaiValley-macOS-x86_64.zip": {
        "platform": "macos",
        "arch": "x86_64",
        "kind": "desktop_bundle",
        "label": "macOS (Intel)",
    },
    "MaiValley-Windows-x86_64.zip": {
        "platform": "windows",
        "arch": "x86_64",
        "kind": "desktop_bundle",
        "label": "Windows (x86_64)",
    },
    "MaiValley-Agent.zip": {
        "platform": "cross-platform",
        "arch": "any",
        "kind": "resident_agent",
        "label": "Resident AI Agent Package",
    },
}


def template_version_dir(godot_version: str) -> str:
    """Convert release tag `4.7.2-stable` -> Godot template dir `4.7.2.stable`."""
    ver = (godot_version or "").strip()
    if "-" in ver:
        head, tail = ver.split("-", 1)
        return f"{head}.{tail}"
    return ver


def official_godot_release_base_url(godot_version: str) -> str:
    return f"https://github.com/godotengine/godot/releases/download/{godot_version}"


def official_tpz_url(godot_version: str) -> str:
    return f"{official_godot_release_base_url(godot_version)}/Godot_v{godot_version}_export_templates.tpz"


def custom_template_release_tag(godot_version: str) -> str:
    return f"godot-templates-{godot_version}"


def custom_template_github_url(repo: str, godot_version: str, platform_name: str) -> str:
    if not _SAFE_REPO_RE.match(repo):
        raise ValueError(f"Invalid GitHub repository '{repo}' (expected 'owner/repo')")
    if platform_name not in CUSTOM_TEMPLATE_ASSETS:
        raise ValueError(
            f"Unsupported template platform '{platform_name}'. Expected one of: {', '.join(VALID_TEMPLATE_PLATFORMS)}"
        )
    asset = CUSTOM_TEMPLATE_ASSETS[platform_name]
    tag = custom_template_release_tag(godot_version)
    return f"https://github.com/{repo}/releases/download/{tag}/{asset}"


def read_project_version(project_dir: Path = GODOT_PROJECT) -> Tuple[str, str]:
    """Reads `config/version` from `project.godot`, returning `(numeric_version, full_version)`."""
    proj_file = project_dir / "project.godot"
    raw = "1.0.0"
    if proj_file.is_file():
        txt = proj_file.read_text(encoding="utf-8", errors="replace")
        m = _VERSION_LINE_RE.search(txt)
        if m:
            raw = m.group(1).strip() or raw
    num_m = re.search(r"(\d+(?:\.\d+){0,2})", raw)
    short_ver = num_m.group(1) if num_m else "1.0.0"
    parts = short_ver.split(".")
    while len(parts) < 4:
        parts.append("0")
    win_ver = ".".join(parts[:4])
    return win_ver, raw


def sanitize_version_token(version: str) -> str:
    tok = (version or "").strip()
    if not tok or not _SAFE_TOKEN_RE.match(tok) or ".." in tok:
        raise ValueError(f"Invalid version token '{version}'")
    return tok


def sanitize_app_name(app_name: str) -> str:
    tok = (app_name or "").strip()
    if not tok or not _SAFE_TOKEN_RE.match(tok) or ".." in tok:
        raise ValueError(f"Invalid app name '{app_name}'")
    return tok


def _cfg_escape(val: str) -> str:
    return val.replace("\\", "\\\\").replace('"', '\\"')


def file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            blk = f.read(1024 * 1024)
            if not blk:
                break
            h.update(blk)
    return h.hexdigest()


# =============================================================================
# HTTP Probing, Template Resolution & HTTP 206 Range TPZ Extraction
# =============================================================================
def default_url_probe(url: str, timeout: float = 20.0) -> Tuple[bool, int, str]:
    """Checks if `url` is reachable (HTTP 200/206) without downloading the body."""
    headers = {"User-Agent": USER_AGENT, "Accept-Encoding": "identity"}
    token = os.environ.get("GITHUB_TOKEN", "").strip() or os.environ.get("GH_TOKEN", "").strip()
    if token and url.startswith("https://github.com/"):
        headers["Authorization"] = f"Bearer {token}"

    for method, extra_headers in (("HEAD", {}), ("GET", {"Range": "bytes=0-0"})):
        req = urllib.request.Request(url, headers={**headers, **extra_headers}, method=method)
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                status = int(resp.status)
                if status in (200, 206):
                    cl_raw = resp.headers.get("Content-Length", "0") or "0"
                    cr = resp.headers.get("Content-Range", "")
                    total = int(cr.rsplit("/", 1)[-1]) if "/" in cr and cr.rsplit("/", 1)[-1].isdigit() else (
                        int(cl_raw) if cl_raw.isdigit() else 0
                    )
                    return True, total, resp.geturl()
        except urllib.error.HTTPError as exc:
            if exc.code == 405 and method == "HEAD":
                continue
            return False, 0, url
        except Exception:
            return False, 0, url
    return False, 0, url


def resolve_template(
    platform_name: str,
    godot_version: str = DEFAULT_GODOT_VERSION,
    *,
    repo: str = DEFAULT_GITHUB_REPO,
    custom_template_url: str = "",
    official_only: bool = False,
    url_prober: Callable[[str], Tuple[bool, int, str]] = default_url_probe,
) -> Dict[str, Any]:
    """Resolves custom trimmed template first, falling back gracefully to official Godot `.tpz`."""
    if platform_name not in CUSTOM_TEMPLATE_ASSETS:
        raise ValueError(
            f"Unsupported template platform '{platform_name}'. Expected one of: {', '.join(VALID_TEMPLATE_PLATFORMS)}"
        )

    asset_name = CUSTOM_TEMPLATE_ASSETS[platform_name]
    tpz_member = OFFICIAL_TPZ_MEMBERS[platform_name]
    official_url = official_tpz_url(godot_version)
    release_tag = custom_template_release_tag(godot_version)

    override_url = (custom_template_url or os.environ.get("MAIVALLEY_CUSTOM_TEMPLATE_URL", "")).strip()
    if not official_only and override_url:
        ok, content_len, final_url = url_prober(override_url)
        if ok:
            return {
                "platform": platform_name,
                "godot_version": godot_version,
                "source": "custom_override",
                "is_custom": True,
                "fallback": False,
                "asset_name": asset_name,
                "url": override_url,
                "resolved_url": final_url,
                "content_length": content_len,
                "tpz_member": None,
                "release_tag": None,
            }

    if not official_only:
        gh_url = custom_template_github_url(repo, godot_version, platform_name)
        ok, content_len, final_url = url_prober(gh_url)
        if ok:
            return {
                "platform": platform_name,
                "godot_version": godot_version,
                "source": "custom_github_release",
                "is_custom": True,
                "fallback": False,
                "asset_name": asset_name,
                "url": gh_url,
                "resolved_url": final_url,
                "content_length": content_len,
                "tpz_member": None,
                "release_tag": release_tag,
                "github_repo": repo,
            }

    return {
        "platform": platform_name,
        "godot_version": godot_version,
        "source": "official_tpz",
        "is_custom": False,
        "fallback": not official_only,
        "asset_name": asset_name,
        "url": official_url,
        "resolved_url": official_url,
        "content_length": 0,
        "tpz_member": tpz_member,
        "release_tag": godot_version,
    }


def _download_file(url: str, dst_path: Path, timeout: float = 300.0) -> Path:
    headers = {"User-Agent": USER_AGENT}
    token = os.environ.get("GITHUB_TOKEN", "").strip() or os.environ.get("GH_TOKEN", "").strip()
    if token and url.startswith("https://github.com/"):
        headers["Authorization"] = f"Bearer {token}"

    dst_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = dst_path.with_name(dst_path.name + ".tmp")
    req = urllib.request.Request(url, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp, tmp_path.open("wb") as out_f:
            shutil.copyfileobj(resp, out_f, length=1024 * 1024)
        os.replace(tmp_path, dst_path)
    finally:
        tmp_path.unlink(missing_ok=True)
    return dst_path


def _http_range_get(url: str, start: int, end: int, timeout: float = 120.0) -> Tuple[bytes, int, str]:
    req = urllib.request.Request(
        url,
        headers={
            "Range": f"bytes={start}-{end}",
            "User-Agent": USER_AGENT,
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read(), int(resp.status), resp.geturl()


def _probe_range_support(url: str) -> Tuple[bool, int, str]:
    try:
        req = urllib.request.Request(url, headers={"Range": "bytes=0-0", "User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=45.0) as resp:
            final_url = resp.geturl()
            if int(resp.status) == 206:
                cr = resp.headers.get("Content-Range", "")
                if "/" in cr:
                    total_s = cr.rsplit("/", 1)[-1].strip()
                    if total_s.isdigit():
                        return True, int(total_s), final_url
            return False, int(resp.headers.get("Content-Length", "0") or 0), final_url
    except Exception:
        return False, 0, url


def _parse_central_directory(cd: bytes) -> Dict[str, Dict[str, int]]:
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
        entries[name] = {"comp": comp, "csize": csize, "usize": usize, "crc": crc, "lhoff": lhoff}
        pos += 46 + nlen + elen + clen
    return entries


def _extract_tpz_members_via_range(tpz_url: str, wanted: Dict[str, Path]) -> bool:
    tmp_paths: List[Path] = []
    try:
        ok_range, total_size, final_url = _probe_range_support(tpz_url)
        if not ok_range or total_size <= 22:
            return False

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
                return False
            meta = entries[member_name]
            if dst_path.is_file() and dst_path.stat().st_size == meta["usize"]:
                continue
            lhoff = meta["lhoff"]
            lh, lh_st, _ = _http_range_get(final_url, lhoff, lhoff + 29)
            if lh_st != 206 or lh[:4] != b"PK\x03\x04":
                return False
            _, _, _, _, _, _, _, _, _, lnlen, lelen = struct.unpack_from("<IHHHHHIIIHH", lh, 0)
            data_start = lhoff + 30 + lnlen + lelen
            data_end = data_start + meta["csize"] - 1
            raw, d_st, _ = _http_range_get(final_url, data_start, data_end, timeout=240.0)
            if d_st != 206 or len(raw) != meta["csize"]:
                return False
            if meta["comp"] == 0:
                payload = raw
            elif meta["comp"] == 8:
                payload = zlib.decompress(raw, -zlib.MAX_WBITS)
            else:
                raise RuntimeError(f"Unsupported ZIP compression method {meta['comp']}")
            if (zlib.crc32(payload) & 0xFFFFFFFF) != meta["crc"]:
                raise RuntimeError(f"CRC mismatch extracting {member_name}")
            dst_path.parent.mkdir(parents=True, exist_ok=True)
            tmp_path = dst_path.with_name(dst_path.name + ".tmp")
            tmp_paths.append(tmp_path)
            tmp_path.write_bytes(payload)
            os.replace(tmp_path, dst_path)
        return True
    except Exception:
        for tp in tmp_paths:
            tp.unlink(missing_ok=True)
        return False


def _extract_tpz_members_fallback_full(tpz_url: str, wanted: Dict[str, Path], cache_dir: Path) -> None:
    cache_dir.mkdir(parents=True, exist_ok=True)
    tmp_tpz = cache_dir / "export_templates_download.tpz.tmp"
    req = urllib.request.Request(tpz_url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=600.0) as resp, tmp_tpz.open("wb") as out_f:
            shutil.copyfileobj(resp, out_f, length=1024 * 1024)
        with zipfile.ZipFile(tmp_tpz) as zf:
            for member_name, dst_path in wanted.items():
                dst_path.parent.mkdir(parents=True, exist_ok=True)
                data = zf.read(member_name)
                tmp_out = dst_path.with_name(dst_path.name + ".tmp")
                tmp_out.write_bytes(data)
                os.replace(tmp_out, dst_path)
    finally:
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


def ensure_windows_templates(
    godot_version: str,
    cache_dir: Path,
    *,
    repo: str = DEFAULT_GITHUB_REPO,
    custom_template_url: str = "",
    official_only: bool = False,
    url_prober: Callable[[str], Tuple[bool, int, str]] = default_url_probe,
) -> Tuple[Path, Dict[str, Any]]:
    """Ensures `version.txt` & `windows_release_x86_64.exe` exist, preferring custom template."""
    tpl_ver = template_version_dir(godot_version)
    tpl_dir = cache_dir / "templates" / tpl_ver
    tpl_dir.mkdir(parents=True, exist_ok=True)
    exe_dst = tpl_dir / "windows_release_x86_64.exe"
    ver_dst = tpl_dir / "version.txt"

    resolution = resolve_template(
        "windows_x86_64",
        godot_version,
        repo=repo,
        custom_template_url=custom_template_url,
        official_only=official_only,
        url_prober=url_prober,
    )

    if resolution["is_custom"]:
        custom_dst = tpl_dir / "custom_windows_release_x86_64.exe"
        try:
            print(f"  [Templates] Downloading custom Windows template: {resolution['url']}")
            _download_file(resolution["url"], custom_dst)
            header = custom_dst.read_bytes()[:2]
            if header != b"MZ":
                raise RuntimeError(f"Downloaded custom Windows template lacks PE 'MZ' header ({header!r})")
            shutil.copy2(custom_dst, exe_dst)
            if not ver_dst.is_file():
                ver_dst.write_text(f"{tpl_ver}\n", encoding="utf-8")
            print(
                f"  [Templates] Ready custom Windows template ({exe_dst.stat().st_size / 1048576:.2f} MiB)"
            )
            return tpl_dir, resolution
        except Exception as exc:
            print(f"  [Templates] WARNING: Custom Windows template failed ({exc}); falling back to official {godot_version}.")
            custom_dst.unlink(missing_ok=True)
            resolution = resolve_template(
                "windows_x86_64",
                godot_version,
                repo=repo,
                official_only=True,
                url_prober=url_prober,
            )
            resolution["fallback"] = True

    required = ["version.txt", "windows_release_x86_64.exe"]
    for native_dir in _native_godot_template_dirs(tpl_ver):
        if native_dir.is_dir():
            for fname in required:
                src = native_dir / fname
                dst = tpl_dir / fname
                if src.is_file() and not dst.is_file():
                    shutil.copy2(src, dst)

    missing = {f"templates/{f}": tpl_dir / f for f in required if not (tpl_dir / f).is_file()}
    if missing:
        tpz = official_tpz_url(godot_version)
        print(f"  [Templates] Extracting official Windows template from {tpz} ...")
        if not _extract_tpz_members_via_range(tpz, missing):
            _extract_tpz_members_fallback_full(tpz, missing, cache_dir)

    for fname in required:
        p = tpl_dir / fname
        if not p.is_file() or p.stat().st_size <= 0:
            raise RuntimeError(f"Windows export template missing after download: {p}")
    return tpl_dir, resolution


def merge_macos_custom_templates(
    arm64_zip: Path,
    x86_64_zip: Path,
    output_macos_zip: Path,
    *,
    lipo_bin: str = "lipo",
    run_cmd: Callable[..., Any] = subprocess.run,
) -> Path:
    """Combines custom `macos_arm64_release.zip` + `macos_x86_64_release.zip` into fat `macos.zip`."""
    binary_rel = Path("macos_template.app/Contents/MacOS/godot_macos_release.universal")
    with tempfile.TemporaryDirectory(prefix="mv_merge_macos_tpl_") as td:
        root = Path(td)
        arm_dir = root / "arm64"
        x64_dir = root / "x86_64"
        with zipfile.ZipFile(arm64_zip) as zf:
            zf.extractall(arm_dir)
        with zipfile.ZipFile(x86_64_zip) as zf:
            zf.extractall(x64_dir)

        arm_bin = arm_dir / binary_rel
        x64_bin = x64_dir / binary_rel
        if not arm_bin.is_file():
            raise FileNotFoundError(f"Missing macOS arm64 template binary in {arm64_zip}: {binary_rel}")
        if not x64_bin.is_file():
            raise FileNotFoundError(f"Missing macOS x86_64 template binary in {x86_64_zip}: {binary_rel}")

        fat_bin = root / "godot_macos_release.universal"
        res = run_cmd(
            [lipo_bin, "-create", str(arm_bin), str(x64_bin), "-output", str(fat_bin)],
            capture_output=True,
            text=True,
            timeout=120,
        )
        if res.returncode != 0 or not fat_bin.is_file():
            raise RuntimeError(f"lipo -create failed (rc={res.returncode}):\n{res.stdout}\n{res.stderr}")

        shutil.copy2(fat_bin, arm_bin)
        arm_bin.chmod(arm_bin.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

        output_macos_zip.parent.mkdir(parents=True, exist_ok=True)
        tmp_zip = output_macos_zip.with_name(output_macos_zip.name + ".tmp")
        try:
            with zipfile.ZipFile(tmp_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as out_zf:
                for p in sorted(arm_dir.rglob("*")):
                    if p.is_file():
                        rel = p.relative_to(arm_dir).as_posix()
                        info = zipfile.ZipInfo(rel)
                        st_mode = p.stat().st_mode
                        info.external_attr = ((0o100755 if (st_mode & 0o111) else 0o100644) << 16)
                        out_zf.writestr(info, p.read_bytes(), compress_type=zipfile.ZIP_DEFLATED)
            os.replace(tmp_zip, output_macos_zip)
        finally:
            tmp_zip.unlink(missing_ok=True)
    return output_macos_zip


def prepare_macos_custom_template_cache(
    cache_dir: Path,
    godot_version: str = DEFAULT_GODOT_VERSION,
    *,
    repo: str = DEFAULT_GITHUB_REPO,
    official_only: bool = False,
    url_prober: Callable[[str], Tuple[bool, int, str]] = default_url_probe,
    downloader: Callable[[str, Path], Path] = _download_file,
    lipo_bin: str = "lipo",
    run_cmd: Callable[..., Any] = subprocess.run,
) -> Dict[str, Any]:
    """Stages custom trimmed macOS templates into `<cache_dir>/templates/<tpl_ver>/macos.zip` if available."""
    tpl_ver = template_version_dir(godot_version)
    tpl_dir = cache_dir / "templates" / tpl_ver
    arm_res = resolve_template("macos_arm64", godot_version, repo=repo, official_only=official_only, url_prober=url_prober)
    x64_res = resolve_template("macos_x86_64", godot_version, repo=repo, official_only=official_only, url_prober=url_prober)

    if not (arm_res["is_custom"] and x64_res["is_custom"]):
        return {
            "source": "official_fallback",
            "is_custom": False,
            "godot_version": godot_version,
            "macos_zip": str(tpl_dir / "macos.zip"),
            "arm64": arm_res,
            "x86_64": x64_res,
        }

    tpl_dir.mkdir(parents=True, exist_ok=True)
    arm_zip = tpl_dir / "macos_arm64_release.zip"
    x64_zip = tpl_dir / "macos_x86_64_release.zip"
    macos_zip = tpl_dir / "macos.zip"
    downloader(arm_res["url"], arm_zip)
    downloader(x64_res["url"], x64_zip)
    merge_macos_custom_templates(arm_zip, x64_zip, macos_zip, lipo_bin=lipo_bin, run_cmd=run_cmd)
    (tpl_dir / "version.txt").write_text(f"{tpl_ver}\n", encoding="utf-8")
    return {
        "source": "custom_github_release",
        "is_custom": True,
        "godot_version": godot_version,
        "macos_zip": str(macos_zip),
        "arm64": arm_res,
        "x86_64": x64_res,
    }


# =============================================================================
# Godot Binary Resolution & Isolated Export Environment
# =============================================================================
def resolve_or_install_godot(
    explicit_bin: str,
    godot_version: str,
    cache_dir: Path,
    install_if_missing: bool,
) -> str:
    """Locates local Godot binary or installs official Linux headless binary in CI."""
    for cand in (explicit_bin.strip(), os.environ.get("GODOT_BIN", "").strip()):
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
        arch = py_platform.machine().lower()
        if arch in ("x86_64", "amd64"):
            linux_suffix = "linux.x86_64"
        elif arch in ("aarch64", "arm64"):
            linux_suffix = "linux.arm64"
        if linux_suffix:
            cached_bin = cache_dir / "godot" / godot_version / f"Godot_v{godot_version}_{linux_suffix}"
            if cached_bin.is_file():
                return str(cached_bin)

    if install_if_missing and sys.platform.startswith("linux"):
        if not linux_suffix:
            raise RuntimeError(f"Unsupported Linux arch for automatic Godot download: {py_platform.machine()}")
        zip_name = f"Godot_v{godot_version}_{linux_suffix}.zip"
        inner_name = f"Godot_v{godot_version}_{linux_suffix}"
        dl_dir = cache_dir / "godot" / godot_version
        dl_dir.mkdir(parents=True, exist_ok=True)
        bin_path = dl_dir / inner_name
        if not bin_path.is_file():
            url = f"{official_godot_release_base_url(godot_version)}/{zip_name}"
            zip_tmp = dl_dir / f"{zip_name}.tmp"
            print(f"  [Godot] Downloading {url} ...")
            try:
                _download_file(url, zip_tmp)
                with zipfile.ZipFile(zip_tmp) as zf:
                    member = inner_name if inner_name in zf.namelist() else zf.namelist()[0]
                    bin_tmp = dl_dir / f"{inner_name}.tmp"
                    bin_tmp.write_bytes(zf.read(member))
                    bin_tmp.chmod(bin_tmp.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
                    os.replace(bin_tmp, bin_path)
            finally:
                zip_tmp.unlink(missing_ok=True)
        return str(bin_path)

    raise FileNotFoundError(
        "Could not locate Godot binary. Install Godot 4.7.2, set GODOT_BIN, or pass --install-godot-if-missing on Linux."
    )


def prepare_isolated_export_env(tpl_dir: Optional[Path], tpl_ver: str, iso_root: Path) -> Dict[str, str]:
    home_dir = iso_root / "home"
    xdg_data = iso_root / "xdg_data"
    xdg_cfg = iso_root / "xdg_config"
    xdg_cache = iso_root / "xdg_cache"
    for d in (home_dir, xdg_data, xdg_cfg, xdg_cache):
        d.mkdir(parents=True, exist_ok=True)

    if tpl_dir is not None and tpl_dir.is_dir():
        targets = [
            home_dir / "Library" / "Application Support" / "Godot" / "export_templates" / tpl_ver,
            xdg_data / "godot" / "export_templates" / tpl_ver,
        ]
        for target in targets:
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


@contextlib.contextmanager
def temporary_export_presets(project_dir: Path, presets_cfg: str) -> Iterator[Path]:
    """Writes temporary `export_presets.cfg` and guarantees cleanup/restoration in `finally`."""
    presets_path = project_dir / "export_presets.cfg"
    prior_bytes: Optional[bytes] = presets_path.read_bytes() if presets_path.is_file() else None
    try:
        presets_path.write_text(presets_cfg, encoding="utf-8")
        yield presets_path
    finally:
        if prior_bytes is not None:
            presets_path.write_bytes(prior_bytes)
        elif presets_path.exists():
            presets_path.unlink(missing_ok=True)


def _ensure_project_imported(
    godot_bin: str,
    project_dir: Path,
    iso_env: Dict[str, str],
    run_cmd: Callable[..., Any] = subprocess.run,
) -> None:
    class_cache = project_dir / ".godot" / "global_script_class_cache.cfg"
    if class_cache.is_file():
        return
    print("  [Import] Warming up Godot .godot/ resource import cache...")
    imp_r = run_cmd(
        [godot_bin, "--headless", "--audio-driver", "Dummy", "--path", str(project_dir), "--import", "--quit"],
        env=iso_env,
        capture_output=True,
        text=True,
        timeout=300,
    )
    if imp_r.returncode != 0 and not class_cache.is_file():
        raise RuntimeError(f"Godot --import failed ({imp_r.returncode}):\n{imp_r.stdout}\n{imp_r.stderr}")


# =============================================================================
# Preset Builders: Windows Desktop (Non-Embedded PCK) & Standalone PCK
# =============================================================================
def build_windows_export_presets_cfg(
    export_exe_path: Path,
    release_template_exe: Optional[Path] = None,
    debug_template_exe: Optional[Path] = None,
    *,
    app_name: str = DEFAULT_APP_NAME,
    file_version: str = "1.0.0.0",
    product_version: str = "1.0.0.0",
) -> str:
    """Generates deterministic Windows Desktop `export_presets.cfg` with standalone `.pck`."""
    out_p = _cfg_escape(str(export_exe_path.resolve()))
    rel_tpl = _cfg_escape(str(release_template_exe.resolve())) if release_template_exe else ""
    dbg_tpl = _cfg_escape(str(debug_template_exe.resolve())) if (debug_template_exe and debug_template_exe.is_file()) else ""
    safe_app = _cfg_escape(app_name)
    safe_fver = _cfg_escape(file_version)
    safe_pver = _cfg_escape(product_version)
    return f"""[preset.0]

name="Windows Desktop"
platform="Windows Desktop"
runnable=true
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter="{INCLUDE_FILTER}"
exclude_filter="{EXCLUDE_FILTER}"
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
debug/export_console_wrapper=0
binary_format/embed_pck=false
texture_format/s3tc_bptc=true
texture_format/etc2_astc=false
binary_format/architecture="x86_64"
codesign/enable=false
application/modify_resources=false
application/icon=""
application/console_wrapper_icon=""
application/icon_interpolation=4
application/file_version="{safe_fver}"
application/product_version="{safe_pver}"
application/company_name="MaiValley"
application/product_name="{safe_app}"
application/file_description="{safe_app}"
application/copyright=""
application/trademarks=""
application/export_angle=0
application/export_d3d12=0
application/d3d12_agility_sdk_multiarch=true
ssh_remote_deploy/enabled=false
"""


def build_pck_export_presets_cfg(
    export_pck_path: Path,
    release_template_exe: Optional[Path] = None,
) -> str:
    """Generates deterministic `export_presets.cfg` for cross-platform `--export-pack`."""
    return build_windows_export_presets_cfg(
        export_pck_path,
        release_template_exe=release_template_exe,
    )


def package_windows_zip(staging_dir: Path, zip_path: Path, *, folder_name: str = DEFAULT_APP_NAME) -> Path:
    """Packages staged Windows export files (`MaiValley.exe`, `MaiValley.pck`, etc.) into a clean `.zip`."""
    files = sorted(p for p in staging_dir.rglob("*") if p.is_file())
    if not files:
        raise RuntimeError(f"No exported Windows files found in {staging_dir}")
    zip_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_zip = zip_path.with_name(zip_path.name + ".tmp")
    try:
        with zipfile.ZipFile(tmp_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
            for fp in files:
                rel = fp.relative_to(staging_dir).as_posix()
                zf.write(fp, f"{folder_name}/{rel}")
        os.replace(tmp_zip, zip_path)
    finally:
        tmp_zip.unlink(missing_ok=True)
    return zip_path


# =============================================================================
# Subcommand Implementations: export-windows & export-pck
# =============================================================================
def run_export_windows(
    *,
    out_dir: Path,
    cache_dir: Path,
    godot_bin: str = "",
    godot_version: str = DEFAULT_GODOT_VERSION,
    repo: str = DEFAULT_GITHUB_REPO,
    custom_template_url: str = "",
    app_name: str = DEFAULT_APP_NAME,
    version: str = "",
    zip_name: str = "MaiValley-Windows-x86_64.zip",
    debug: bool = False,
    install_godot_if_missing: bool = False,
    official_only: bool = False,
    dry_run: bool = False,
    project_dir: Path = GODOT_PROJECT,
    url_prober: Callable[[str], Tuple[bool, int, str]] = default_url_probe,
    run_cmd: Callable[..., Any] = subprocess.run,
) -> Dict[str, Any]:
    safe_app = sanitize_app_name(app_name)
    win_ver, proj_full_ver = read_project_version(project_dir)
    effective_ver = version.strip() or proj_full_ver
    tpl_ver = template_version_dir(godot_version)
    out_dir = out_dir.resolve()
    cache_dir = cache_dir.resolve()
    zip_path = out_dir / zip_name

    if dry_run:
        res = resolve_template(
            "windows_x86_64",
            godot_version,
            repo=repo,
            custom_template_url=custom_template_url,
            official_only=official_only,
            url_prober=url_prober,
        )
        sample_cfg = build_windows_export_presets_cfg(
            out_dir / f"{safe_app}.exe",
            cache_dir / "templates" / tpl_ver / "windows_release_x86_64.exe",
            app_name=safe_app,
            file_version=win_ver,
            product_version=win_ver,
        )
        return {
            "dry_run": True,
            "version": effective_ver,
            "godot_version": godot_version,
            "zip_path": str(zip_path),
            "template_resolution": res,
            "presets_bytes": len(sample_cfg.encode("utf-8")),
        }

    resolved_godot = resolve_or_install_godot(godot_bin, godot_version, cache_dir, install_godot_if_missing)
    tpl_dir, resolution = ensure_windows_templates(
        godot_version,
        cache_dir,
        repo=repo,
        custom_template_url=custom_template_url,
        official_only=official_only,
        url_prober=url_prober,
    )
    release_tpl = tpl_dir / "windows_release_x86_64.exe"
    debug_tpl = tpl_dir / "windows_debug_x86_64.exe"

    out_dir.mkdir(parents=True, exist_ok=True)
    iso_root = Path(tempfile.mkdtemp(prefix="maivalley_win_export_"))
    stage_dir = iso_root / "staging"
    stage_dir.mkdir(parents=True, exist_ok=True)
    exe_out = stage_dir / f"{safe_app}.exe"
    pck_out = stage_dir / f"{safe_app}.pck"

    presets_cfg = build_windows_export_presets_cfg(
        exe_out,
        release_tpl,
        debug_tpl if debug_tpl.is_file() else None,
        app_name=safe_app,
        file_version=win_ver,
        product_version=win_ver,
    )
    export_flag = "--export-debug" if debug else "--export-release"

    try:
        iso_env = prepare_isolated_export_env(tpl_dir, tpl_ver, iso_root)
        _ensure_project_imported(resolved_godot, project_dir, iso_env, run_cmd=run_cmd)
        with temporary_export_presets(project_dir, presets_cfg):
            print(f"  [Export] Running Godot {export_flag} 'Windows Desktop' -> {exe_out} ...")
            cmd = [
                resolved_godot,
                "--headless",
                "--audio-driver",
                "Dummy",
                "--path",
                str(project_dir),
                export_flag,
                "Windows Desktop",
                str(exe_out),
            ]
            res = run_cmd(cmd, env=iso_env, capture_output=True, text=True, timeout=600)
            if res.returncode != 0 or not exe_out.is_file():
                raise RuntimeError(
                    f"Godot Windows export failed (rc={res.returncode}):\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
                )
            if not pck_out.is_file():
                raise RuntimeError(
                    f"Expected standalone PCK beside executable (embed_pck=false), missing: {pck_out}"
                )
        package_windows_zip(stage_dir, zip_path, folder_name=safe_app)
    finally:
        shutil.rmtree(iso_root, ignore_errors=True)

    return {
        "dry_run": False,
        "version": effective_ver,
        "godot_version": godot_version,
        "zip_path": str(zip_path),
        "zip_size": zip_path.stat().st_size,
        "zip_sha256": file_sha256(zip_path),
        "template_resolution": resolution,
    }


def run_export_pck(
    *,
    out_dir: Path,
    cache_dir: Path,
    godot_bin: str = "",
    godot_version: str = DEFAULT_GODOT_VERSION,
    version: str = "",
    pck_name: str = "",
    install_godot_if_missing: bool = False,
    dry_run: bool = False,
    project_dir: Path = GODOT_PROJECT,
    run_cmd: Callable[..., Any] = subprocess.run,
) -> Dict[str, Any]:
    _, proj_full_ver = read_project_version(project_dir)
    effective_ver = sanitize_version_token(version.strip() or proj_full_ver)
    final_pck_name = pck_name.strip() or f"MaiValley-data-{effective_ver}.pck"
    out_dir = out_dir.resolve()
    cache_dir = cache_dir.resolve()
    pck_path = out_dir / final_pck_name
    tpl_ver = template_version_dir(godot_version)
    cached_tpl_dir = cache_dir / "templates" / tpl_ver
    cached_win_tpl = cached_tpl_dir / "windows_release_x86_64.exe"

    presets_cfg = build_pck_export_presets_cfg(
        pck_path,
        release_template_exe=cached_win_tpl if cached_win_tpl.is_file() else None,
    )

    if dry_run:
        return {
            "dry_run": True,
            "version": effective_ver,
            "godot_version": godot_version,
            "pck_path": str(pck_path),
            "presets_bytes": len(presets_cfg.encode("utf-8")),
        }

    resolved_godot = resolve_or_install_godot(godot_bin, godot_version, cache_dir, install_godot_if_missing)
    out_dir.mkdir(parents=True, exist_ok=True)
    iso_root = Path(tempfile.mkdtemp(prefix="maivalley_pck_export_"))
    try:
        iso_env = prepare_isolated_export_env(
            cached_tpl_dir if cached_tpl_dir.is_dir() else None,
            tpl_ver,
            iso_root,
        )
        _ensure_project_imported(resolved_godot, project_dir, iso_env, run_cmd=run_cmd)
        with temporary_export_presets(project_dir, presets_cfg):
            print(f"  [Export] Running Godot --export-pack 'Windows Desktop' -> {pck_path} ...")
            cmd = [
                resolved_godot,
                "--headless",
                "--audio-driver",
                "Dummy",
                "--path",
                str(project_dir),
                "--export-pack",
                "Windows Desktop",
                str(pck_path),
            ]
            res = run_cmd(cmd, env=iso_env, capture_output=True, text=True, timeout=600)
            if res.returncode != 0 or not pck_path.is_file():
                raise RuntimeError(
                    f"Godot --export-pack failed (rc={res.returncode}):\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
                )
    finally:
        shutil.rmtree(iso_root, ignore_errors=True)

    return {
        "dry_run": False,
        "version": effective_ver,
        "godot_version": godot_version,
        "pck_path": str(pck_path),
        "pck_size": pck_path.stat().st_size,
        "pck_sha256": file_sha256(pck_path),
    }


# =============================================================================
# Release Manifest & SHA256SUMS.txt Builder (GitHub Releases)
# =============================================================================
def _classify_artifact(filename: str) -> Optional[Dict[str, str]]:
    if filename in KNOWN_ARTIFACT_SPECS:
        return dict(KNOWN_ARTIFACT_SPECS[filename])
    if _PCK_ARTIFACT_RE.match(filename):
        return {
            "platform": "cross-platform",
            "arch": "any",
            "kind": "pck_patch",
            "label": "Standalone Data Pack (.pck incremental update)",
        }
    return None


def build_release_manifest(
    dist_dir: Path,
    *,
    version: str,
    engine_version: str = DEFAULT_GODOT_VERSION,
    repo: str = DEFAULT_GITHUB_REPO,
    release_tag: str = "",
    harbor_url: str = "",
    template_source: str = "",
    output_manifest: Optional[Path] = None,
    output_checksums: Optional[Path] = None,
) -> Tuple[Dict[str, Any], Path, Path]:
    """Scans `dist_dir` for release artifacts and writes `release-manifest.json` + `SHA256SUMS.txt`."""
    dist_root = dist_dir.resolve()
    if not dist_root.is_dir():
        raise FileNotFoundError(f"Release directory not found: {dist_root}")

    clean_version = sanitize_version_token(version)
    clean_tag = sanitize_version_token(release_tag.strip() or clean_version)
    if not _SAFE_REPO_RE.match(repo):
        raise ValueError(f"Invalid GitHub repository '{repo}'")

    manifest_path = (output_manifest or (dist_root / "release-manifest.json")).resolve()
    checksums_path = (output_checksums or (dist_root / "SHA256SUMS.txt")).resolve()

    download_base = f"https://github.com/{repo}/releases/download/{clean_tag}"
    artifacts: List[Dict[str, Any]] = []
    files_map: Dict[str, Dict[str, Any]] = {}
    checksum_lines: List[str] = []
    pck_entry: Optional[Dict[str, Any]] = None

    for fp in sorted(p for p in dist_root.iterdir() if p.is_file()):
        spec = _classify_artifact(fp.name)
        if spec is None:
            continue
        sz = fp.stat().st_size
        digest = file_sha256(fp)
        entry = {
            "name": fp.name,
            "platform": spec["platform"],
            "arch": spec["arch"],
            "kind": spec["kind"],
            "label": spec["label"],
            "size": sz,
            "sha256": digest,
            "download_url": f"{download_base}/{fp.name}",
        }
        artifacts.append(entry)
        files_map[fp.name] = {
            "size": sz,
            "sha256": digest,
            "platform": spec["platform"],
            "arch": spec["arch"],
            "kind": spec["kind"],
            "download_url": entry["download_url"],
        }
        checksum_lines.append(f"{digest}  {fp.name}")
        if spec["kind"] == "pck_patch":
            pck_entry = entry

    if not artifacts:
        raise RuntimeError(f"No recognized MaiValley release artifacts found in {dist_root}")

    if pck_entry is not None:
        pck_only_update: Dict[str, Any] = {
            "available": True,
            "file": pck_entry["name"],
            "size": pck_entry["size"],
            "sha256": pck_entry["sha256"],
            "download_url": pck_entry["download_url"],
            "compatible_engine_version": engine_version,
            "target_paths": {
                "windows": "MaiValley/MaiValley.pck",
                "macos": "MaiValley.app/Contents/Resources/MaiValley.pck",
            },
            "notes": (
                f"Players already running MaiValley built with Godot {engine_version} can replace their "
                "local MaiValley.pck with this standalone data pack instead of re-downloading the full bundle."
            ),
        }
    else:
        pck_only_update = {
            "available": False,
            "compatible_engine_version": engine_version,
        }

    manifest: Dict[str, Any] = {
        "schema_version": 1,
        "product": DEFAULT_APP_NAME,
        "version": clean_version,
        "release_tag": clean_tag,
        "engine_version": engine_version,
        "distribution": "github_releases",
        "github_repo": repo,
        "release_url": f"https://github.com/{repo}/releases/tag/{clean_tag}",
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "pck_only_update": pck_only_update,
        "artifacts": artifacts,
        "files": files_map,
    }
    if template_source.strip():
        manifest["template_source"] = template_source.strip()
    if harbor_url.strip():
        manifest["default_harbor_url"] = harbor_url.strip()

    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    checksums_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    checksums_path.write_text("\n".join(checksum_lines) + "\n", encoding="utf-8")
    return manifest, manifest_path, checksums_path


# =============================================================================
# CLI Argument Parsing
# =============================================================================
def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="MaiValley Desktop Multi-Arch & Standalone PCK Release Builder (GitHub Releases)."
    )
    sub = parser.add_subparsers(dest="command", required=True)

    # --- resolve-template ---
    p_res = sub.add_parser("resolve-template", help="Resolve custom trimmed Godot template URL or official fallback.")
    p_res.add_argument("--platform", required=True, choices=VALID_TEMPLATE_PLATFORMS)
    p_res.add_argument("--godot-version", default=DEFAULT_GODOT_VERSION)
    p_res.add_argument("--repo", default=DEFAULT_GITHUB_REPO)
    p_res.add_argument("--custom-template-url", default="")
    p_res.add_argument("--official-only", action="store_true")
    p_res.add_argument("--download-to", type=Path, default=None, help="Optionally download custom template to path")
    p_res.add_argument("--json", action="store_true", help="Print JSON output")

    # --- prepare-macos-template ---
    p_mac = sub.add_parser(
        "prepare-macos-template",
        help="Download & lipo-merge custom macOS arm64/x86_64 templates into build_macos_app.py cache dir.",
    )
    p_mac.add_argument("--cache-dir", type=Path, required=True)
    p_mac.add_argument("--godot-version", default=DEFAULT_GODOT_VERSION)
    p_mac.add_argument("--repo", default=DEFAULT_GITHUB_REPO)
    p_mac.add_argument("--official-only", action="store_true")
    p_mac.add_argument("--json", action="store_true")

    # --- export-windows ---
    p_win = sub.add_parser("export-windows", help="Export MaiValley-Windows-x86_64.zip with standalone .pck.")
    p_win.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR)
    p_win.add_argument("--cache-dir", type=Path, default=DEFAULT_CACHE_DIR)
    p_win.add_argument("--godot-bin", default="")
    p_win.add_argument("--godot-version", default=DEFAULT_GODOT_VERSION)
    p_win.add_argument("--repo", default=DEFAULT_GITHUB_REPO)
    p_win.add_argument("--custom-template-url", default="")
    p_win.add_argument("--app-name", default=DEFAULT_APP_NAME)
    p_win.add_argument("--version", default="")
    p_win.add_argument("--zip-name", default="MaiValley-Windows-x86_64.zip")
    p_win.add_argument("--debug", action="store_true")
    p_win.add_argument("--install-godot-if-missing", action="store_true")
    p_win.add_argument("--no-custom-template", action="store_true")
    p_win.add_argument("--dry-run", action="store_true")

    # --- export-pck ---
    p_pck = sub.add_parser("export-pck", help="Export standalone cross-platform MaiValley-data-<version>.pck.")
    p_pck.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR)
    p_pck.add_argument("--cache-dir", type=Path, default=DEFAULT_CACHE_DIR)
    p_pck.add_argument("--godot-bin", default="")
    p_pck.add_argument("--godot-version", default=DEFAULT_GODOT_VERSION)
    p_pck.add_argument("--version", default="")
    p_pck.add_argument("--pck-name", default="")
    p_pck.add_argument("--install-godot-if-missing", action="store_true")
    p_pck.add_argument("--dry-run", action="store_true")

    # --- build-manifest ---
    p_man = sub.add_parser("build-manifest", help="Generate release-manifest.json and SHA256SUMS.txt.")
    p_man.add_argument("--dist-dir", type=Path, required=True)
    p_man.add_argument("--version", default="")
    p_man.add_argument("--engine-version", default=DEFAULT_GODOT_VERSION)
    p_man.add_argument("--repo", default=DEFAULT_GITHUB_REPO)
    p_man.add_argument("--release-tag", default="")
    p_man.add_argument("--harbor-url", default="")
    p_man.add_argument("--template-source", default="")
    p_man.add_argument("--output-manifest", type=Path, default=None)
    p_man.add_argument("--output-checksums", type=Path, default=None)

    return parser


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)

    if args.command == "resolve-template":
        res = resolve_template(
            args.platform,
            args.godot_version,
            repo=args.repo,
            custom_template_url=args.custom_template_url,
            official_only=args.official_only,
        )
        if args.download_to is not None and res["is_custom"]:
            _download_file(res["url"], args.download_to)
            res["downloaded_to"] = str(args.download_to.resolve())
        if args.json:
            print(json.dumps(res, indent=2, ensure_ascii=False))
        else:
            print(f"source={res['source']} is_custom={res['is_custom']} url={res['url']}")
        return 0

    if args.command == "prepare-macos-template":
        res = prepare_macos_custom_template_cache(
            args.cache_dir,
            args.godot_version,
            repo=args.repo,
            official_only=args.official_only,
        )
        if args.json:
            print(json.dumps(res, indent=2, ensure_ascii=False))
        else:
            print(f"source={res['source']} is_custom={res['is_custom']} macos_zip={res['macos_zip']}")
        return 0

    if args.command == "export-windows":
        res = run_export_windows(
            out_dir=args.out_dir,
            cache_dir=args.cache_dir,
            godot_bin=args.godot_bin,
            godot_version=args.godot_version,
            repo=args.repo,
            custom_template_url=args.custom_template_url,
            app_name=args.app_name,
            version=args.version,
            zip_name=args.zip_name,
            debug=args.debug,
            install_godot_if_missing=args.install_godot_if_missing,
            official_only=args.no_custom_template,
            dry_run=args.dry_run,
        )
        print(json.dumps(res, indent=2, ensure_ascii=False))
        return 0

    if args.command == "export-pck":
        res = run_export_pck(
            out_dir=args.out_dir,
            cache_dir=args.cache_dir,
            godot_bin=args.godot_bin,
            godot_version=args.godot_version,
            version=args.version,
            pck_name=args.pck_name,
            install_godot_if_missing=args.install_godot_if_missing,
            dry_run=args.dry_run,
        )
        print(json.dumps(res, indent=2, ensure_ascii=False))
        return 0

    if args.command == "build-manifest":
        _, proj_ver = read_project_version(GODOT_PROJECT)
        ver = args.version.strip() or proj_ver
        manifest, m_path, c_path = build_release_manifest(
            args.dist_dir,
            version=ver,
            engine_version=args.engine_version,
            repo=args.repo,
            release_tag=args.release_tag,
            harbor_url=args.harbor_url,
            template_source=args.template_source,
            output_manifest=args.output_manifest,
            output_checksums=args.output_checksums,
        )
        print(f"[MaiValley Release Manifest] Written: {m_path} ({len(manifest['artifacts'])} artifact(s))")
        print(f"[MaiValley Release Manifest] Checksums: {c_path}")
        return 0

    parser.error(f"Unknown command: {args.command}")
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
