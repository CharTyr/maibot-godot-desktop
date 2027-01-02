#!/usr/bin/env python3
"""MaiValley Cloudflare Pages WebGL2 Build & < 25 MiB Auto-Chunking Pipeline.

Works identically on local macOS dev machines and Cloudflare Pages Linux build containers:
  1. Locates Godot 4.7.2 (or downloads official Linux binary when CF_PAGES=1 / --install-godot-if-missing).
  2. Automatically prefers slim custom Web export templates (from `--custom-template-url`,
     `MAIVALLEY_CUSTOM_WEB_TEMPLATE_URL`, or GitHub Releases of `--custom-template-repo`, default
     `CharTyr/MaiValley`, with an 8s probe timeout and automatic fallback to official Godot
     `4.7.2-stable` templates fetched via HTTP 206 Range ZIP/ZIP64 Central Directory extraction).
     A server that ignores Range requires explicit `--allow-full-template-download` for the full TPZ.
  3. Temporarily writes deterministic `godot/export_presets.cfg` (threads=false, custom shell,
     exclude_filter="tools/*") and restores/removes it in `finally` so git working tree stays spotless.
  4. Exports to `web-dist/` (or `--out-dir`), wires safe `Module["syncFS"]` into `index.js`,
     deterministically precompresses `.wasm` / `.pck` assets (`>= 1 MiB`) with `gzip` level 9
     (`mtime=0`) into content-fingerprinted `chunks/<file>.<idx2>.<sha12>.gzp` (single file when
     `<= 18 MiB`, multi-part `.gzp` if larger; opt-out via `--no-precompress` for `.part` identity
     chunks), writes `chunks-manifest.json` (v3, backward-compatible with v1/v2 + 1-generation
     previous-chunk retention for zero-downtime rollout), hard-asserts every output file is strictly
     < 24 MiB (Cloudflare Pages 25 MiB cap), and writes `maivalley-config.js` + differentiated
     Cloudflare Pages `_headers` (1-year immutable for `/chunks/*`, `no-cache, must-revalidate` for
     entry files, no COOP/COEP).
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import ipaddress
import json
import os
import platform
import re
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
import zlib
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Set, Tuple

REPO_ROOT = Path(__file__).resolve().parents[1]
VALLEY_ROOT = REPO_ROOT
GODOT_PROJECT = VALLEY_ROOT / "godot"
DEFAULT_SHELL_HTML = VALLEY_ROOT / "web" / "shell.html"
DEFAULT_OUT_DIR = VALLEY_ROOT / "web-dist"
DEFAULT_CACHE_DIR = REPO_ROOT / ".web-build-cache"

DEFAULT_GODOT_VERSION = os.environ.get("GODOT_VERSION", "4.7.2-stable").strip() or "4.7.2-stable"
DEFAULT_CUSTOM_TEMPLATE_REPO = "CharTyr/MaiValley"
TPZ_RANGE_CHUNK_BYTES = 2 * 1024 * 1024  # 2 MiB per Range request for CDN resilience
TPZ_RANGE_MAX_RETRIES = 3
CUSTOM_TEMPLATE_PROBE_TIMEOUT_S = 8.0
PRECOMPRESS_THRESHOLD_BYTES = 1 * 1024 * 1024  # 1 MiB
PRECOMPRESS_EXTENSIONS = (".wasm", ".pck")
GZIP_CHUNK_EXT = "gzp"
RAW_CHUNK_EXT = "part"
WASM_CHUNK_EXT = "wasm"
SPLIT_THRESHOLD_BYTES = 20 * 1024 * 1024  # 20 MiB
CHUNK_SIZE_BYTES = 18 * 1024 * 1024  # 18 MiB
HARD_MAX_FILE_BYTES = 24 * 1024 * 1024  # 24 MiB (< 25 MiB Cloudflare Pages limit)
PCK_MIN_GZIP_SAVINGS_RATIO = 0.20  # Skip JS DecompressionStream when gzip-9 saves < 20% on a < 24 MiB .pck
CHUNKS_DIR_NAME = "chunks"
CHUNK_HASH_PREFIX_LEN = 12
DEFAULT_MAX_RETAINED_CHUNKS = 64
_PART_FILENAME_RE = re.compile(r"\.(?:part\d*|gzp)$")

USER_AGENT = "MaiValleyPagesBuilder/1.0"


def _template_version_dir(godot_version: str) -> str:
    """Convert release tag `4.7.2-stable` -> template dir `4.7.2.stable`."""
    if "-" in godot_version:
        head, tail = godot_version.split("-", 1)
        return f"{head}.{tail}"
    return godot_version


def _release_base_url(godot_version: str) -> str:
    return f"https://github.com/godotengine/godot/releases/download/{godot_version}"


class _RangeUnsupported(RuntimeError):
    def __init__(self, size: int):
        self.size = size
        expected = f"{size} bytes ({size / 1048576:.1f} MiB)" if size else "unknown size"
        super().__init__(f"Template server ignored Range (HTTP 200). Full TPZ: {expected}")


def _http_range_get(
    url: str, start: int, end: int, timeout: float = 120.0, *,
    total_size: Optional[int] = None, urlopen_fn: Optional[Callable[..., Any]] = None,
) -> Tuple[bytes, int, str]:
    """Validate the requested byte interval before accepting any archive data."""
    expected = end - start + 1
    if start < 0 or expected <= 0 or (total_size is not None and end >= total_size):
        raise RuntimeError(f"Invalid TPZ range {start}-{end} for archive size {total_size}")
    req = urllib.request.Request(url, headers={"Range": f"bytes={start}-{end}", "User-Agent": USER_AGENT})
    opener = urlopen_fn or urllib.request.urlopen
    try:
        with opener(req, timeout=timeout) as resp:
            length = resp.headers.get("Content-Length", "").strip()
            if resp.status == 200:
                size = int(length) if length.isdecimal() else 0
                if size and total_size is not None and size != total_size:
                    raise RuntimeError(f"TPZ size changed from {total_size} to {size} bytes")
                raise _RangeUnsupported(size or total_size or 0)
            if resp.status != 206:
                raise RuntimeError(f"TPZ range {start}-{end} returned HTTP {resp.status}")
            interval = resp.headers.get("Content-Range", "").strip()
            match = re.fullmatch(r"bytes (\d+)-(\d+)/(\d+)", interval, re.IGNORECASE)
            if not match or tuple(map(int, match.groups()[:2])) != (start, end):
                raise RuntimeError(f"Invalid Content-Range {interval!r}, expected bytes {start}-{end}")
            size = int(match[3])
            if end >= size or (total_size is not None and size != total_size):
                raise RuntimeError(f"Inconsistent Content-Range {interval!r} for TPZ size {total_size}")
            if not length.isdecimal() or int(length) != expected:
                raise RuntimeError(f"Invalid Content-Length {length!r} for bytes {start}-{end}")
            data = resp.read(expected)
            if len(data) != expected:
                raise RuntimeError(f"TPZ range {start}-{end} truncated ({len(data)}/{expected} bytes)")
            return data, size, resp.geturl()
    except (urllib.error.URLError, TimeoutError, ConnectionError) as exc:
        if isinstance(exc, urllib.error.HTTPError):
            exc.close()
        raise RuntimeError(f"TPZ network error requesting bytes {start}-{end}: {exc}") from exc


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


def _publish_template(path: Path, payload: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    try:
        tmp.write_bytes(payload)
        os.replace(tmp, path)
    finally:
        tmp.unlink(missing_ok=True)


def _extract_tpz_members_via_range(
    tpz_url: str,
    wanted: Dict[str, Path],
    *,
    urlopen_fn: Optional[Callable[..., Any]] = None,
    chunk_bytes: int = TPZ_RANGE_CHUNK_BYTES,
    max_retries: int = TPZ_RANGE_MAX_RETRIES,
    sleep_fn: Optional[Callable[[float], None]] = None,
) -> None:
    """Extract the selected ZIP members. Only HTTP 200 permits an explicit full download."""
    _, total_size, final_url = _http_range_get(tpz_url, 0, 0, 45.0, urlopen_fn=urlopen_fn)
    sleeper = sleep_fn or time.sleep
    eff_chunk = max(65536, int(chunk_bytes))
    eff_retries = max(1, int(max_retries))

    def fetch_once(offset: int, size: int, timeout: float = 120.0) -> bytes:
        last_exc: Optional[BaseException] = None
        for attempt in range(1, eff_retries + 1):
            try:
                return _http_range_get(
                    final_url,
                    offset,
                    offset + size - 1,
                    timeout,
                    total_size=total_size,
                    urlopen_fn=urlopen_fn,
                )[0]
            except _RangeUnsupported:
                raise
            except Exception as exc:
                last_exc = exc
                if attempt >= eff_retries:
                    raise
                sleeper(0.5 * attempt)
        assert last_exc is not None
        raise last_exc

    def fetch(offset: int, size: int, timeout: float = 120.0) -> bytes:
        if size <= eff_chunk:
            return fetch_once(offset, size, timeout)
        parts: List[bytes] = []
        pos = offset
        remaining = size
        while remaining > 0:
            take = min(remaining, eff_chunk)
            parts.append(fetch_once(pos, take, timeout))
            pos += take
            remaining -= take
        return b"".join(parts)

    print(f"  [Templates] HTTP 206 Range active on TPZ ({total_size / 1048576:.1f} MiB total)")
    tail_len = min(65558, total_size)
    tail = fetch(total_size - tail_len, tail_len)
    eocd_pos = tail.rfind(b"PK\x05\x06")
    if eocd_pos < 0 or eocd_pos + 22 > tail_len:
        raise RuntimeError("Invalid TPZ end of central directory")
    _, _, _, _, _, cd_size, cd_offset, _ = struct.unpack_from("<IHHHHIIH", tail, eocd_pos)
    if cd_size == 0xFFFFFFFF or cd_offset == 0xFFFFFFFF:
        loc_pos = tail.rfind(b"PK\x06\x07", 0, eocd_pos)
        if loc_pos < 0 or loc_pos + 20 > eocd_pos:
            raise RuntimeError("Invalid TPZ ZIP64 locator")
        _, _, z64_eocd_off, _ = struct.unpack_from("<IIQI", tail, loc_pos)
        z64_buf = fetch(z64_eocd_off, 56)
        if z64_buf[:4] != b"PK\x06\x06":
            raise RuntimeError("Invalid TPZ ZIP64 end of central directory")
        cd_size, cd_offset = struct.unpack_from("<QQ", z64_buf, 40)

    if cd_offset + cd_size > total_size - tail_len + eocd_pos:
        raise RuntimeError("TPZ central directory extends beyond the archive records")
    entries = _parse_central_directory(fetch(cd_offset, cd_size))
    for member_name, dst_path in wanted.items():
        if member_name not in entries:
            raise RuntimeError(f"Member {member_name!r} not found in TPZ central directory")
        meta = entries[member_name]
        lhoff = meta["lhoff"]
        lh = fetch(lhoff, 30)
        if lh[:4] != b"PK\x03\x04":
            raise RuntimeError(f"Invalid TPZ local header for {member_name}")
        lnlen, lelen = struct.unpack_from("<HH", lh, 26)
        data_start = lhoff + 30 + lnlen + lelen
        if data_start + meta["csize"] > cd_offset:
            raise RuntimeError(f"TPZ member {member_name} overlaps central directory")
        n_chunks = max(1, (meta["csize"] + eff_chunk - 1) // eff_chunk)
        print(f"  [Templates] Range-fetching {member_name} ({meta['csize'] / 1048576:.2f} MiB, {n_chunks} chunk(s))...")
        raw = fetch(data_start, meta["csize"], 90.0)
        if meta["comp"] == 0:
            payload = raw
        elif meta["comp"] == 8:
            payload = zlib.decompress(raw, -zlib.MAX_WBITS)
        else:
            raise RuntimeError(f"Unsupported ZIP compression method {meta['comp']} for {member_name}")
        if len(payload) != meta["usize"]:
            raise RuntimeError(f"TPZ member size mismatch for {member_name}")
        actual_crc = zlib.crc32(payload) & 0xFFFFFFFF
        if actual_crc != meta["crc"]:
            raise RuntimeError(f"CRC mismatch extracting {member_name}: got {actual_crc:#x}, expected {meta['crc']:#x}")
        _publish_template(dst_path, payload)
        print(f"  [Templates] Extracted {dst_path.name} ({len(payload) / 1048576:.2f} MiB, CRC OK)")


def _extract_tpz_members_full(
    tpz_url: str, wanted: Dict[str, Path], cache_dir: Path, size: int, *,
    urlopen_fn: Optional[Callable[..., Any]] = None,
) -> None:
    req = urllib.request.Request(tpz_url, headers={"User-Agent": USER_AGENT})
    opener = urlopen_fn or urllib.request.urlopen
    with tempfile.TemporaryFile(dir=cache_dir) as archive:
        with opener(req, timeout=600.0) as resp:
            length = resp.headers.get("Content-Length", "").strip()
            if resp.status != 200 or not length.isdecimal() or int(length) <= 0 or (size and int(length) != size):
                raise RuntimeError(f"Invalid full TPZ response: HTTP {resp.status}, Content-Length {length!r}, expected {size}")
            size = int(length)
            print(f"  [Templates] Downloading full TPZ: {size} bytes ({size / 1048576:.1f} MiB)", flush=True)
            remaining = size
            while remaining:
                block = resp.read(min(remaining, 1024 * 1024))
                if not block:
                    raise RuntimeError(f"Full TPZ truncated ({size - remaining}/{size} bytes)")
                archive.write(block)
                remaining -= len(block)
        with zipfile.ZipFile(archive) as zf:
            for member_name, dst_path in wanted.items():
                _publish_template(dst_path, zf.read(member_name))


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


def resolve_custom_web_template_url(
    godot_version: str,
    *,
    custom_template_url: str = "",
    custom_template_repo: str = "",
    local_template: Optional[Path] = None,
    official_template_only: bool = False,
) -> str:
    """Resolves the preferred custom slim Web template URL, or returns `""` when disabled."""
    if official_template_only or _parse_bool_env(os.environ.get("MAIVALLEY_OFFICIAL_TEMPLATE_ONLY", "")):
        return ""
    for cand in (
        custom_template_url.strip(),
        os.environ.get("MAIVALLEY_CUSTOM_WEB_TEMPLATE_URL", "").strip(),
        os.environ.get("MAIVALLEY_CUSTOM_TEMPLATE_URL", "").strip(),
    ):
        if cand:
            return cand
    override = custom_template_repo.strip() or os.environ.get("MAIVALLEY_CUSTOM_TEMPLATE_REPO", "").strip()
    if not override and local_template is not None and local_template.is_file():
        return local_template.resolve().as_uri()
    repo = (override or DEFAULT_CUSTOM_TEMPLATE_REPO).strip("/")
    if not repo:
        return ""
    return f"https://github.com/{repo}/releases/download/godot-templates-{godot_version}/web_nothreads_release.zip"


def _is_valid_zip_file(path: Path) -> bool:
    if not path.is_file() or path.stat().st_size <= 0:
        return False
    try:
        with zipfile.ZipFile(path, "r") as zf:
            if not zf.namelist():
                return False
            return zf.testzip() is None
    except Exception:
        return False


def _download_custom_template_zip(
    url: str,
    dst_path: Path,
    *,
    probe_timeout: float = CUSTOM_TEMPLATE_PROBE_TIMEOUT_S,
    urlopen_fn: Optional[Callable[..., Any]] = None,
) -> Tuple[bool, str]:
    """Probes and downloads a custom template zip with a short timeout; returns `(ok, reason)`."""
    opener = urlopen_fn or urllib.request.urlopen
    dst_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = dst_path.with_suffix(dst_path.suffix + ".tmp")
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with opener(req, timeout=probe_timeout) as resp:
            status = getattr(resp, "status", 200)
            if status is not None and int(status) != 200:
                return False, f"HTTP {status}"
            with tmp_path.open("wb") as out_f:
                shutil.copyfileobj(resp, out_f, length=1024 * 1024)
        if not _is_valid_zip_file(tmp_path):
            return False, "invalid or corrupt zip archive"
        os.replace(tmp_path, dst_path)
        return True, ""
    except urllib.error.HTTPError as exc:
        if getattr(exc, "fp", None) is not None:
            try:
                exc.close()
            except Exception:
                pass
        return False, f"HTTP {exc.code}"
    except urllib.error.URLError as exc:
        return False, f"{exc.reason}"
    except TimeoutError:
        return False, f"timeout after {probe_timeout:.0f}s"
    except Exception as exc:
        return False, str(exc)
    finally:
        tmp_path.unlink(missing_ok=True)


def ensure_web_templates(
    godot_version: str,
    cache_dir: Path,
    *,
    custom_template_url: str = "",
    custom_template_repo: str = "",
    official_template_only: bool = False,
    allow_full_template_download: bool = False,
    for_debug: bool = False,
    probe_timeout: float = CUSTOM_TEMPLATE_PROBE_TIMEOUT_S,
    urlopen_fn: Optional[Callable[..., Any]] = None,
) -> Path:
    """Ensures Web export templates exist in cache, preferring slim custom template with official fallback."""
    tpl_ver = _template_version_dir(godot_version)

    # Prefer slim custom release template when building release exports (unless --official-template-only).
    if not for_debug:
        custom_url = resolve_custom_web_template_url(
            godot_version,
            custom_template_url=custom_template_url,
            custom_template_repo=custom_template_repo,
            local_template=cache_dir / "local" / tpl_ver / "web_nothreads_release.zip",
            official_template_only=official_template_only,
        )
        if custom_url:
            url_tag = hashlib.sha256(custom_url.encode("utf-8")).hexdigest()[:12]
            custom_dir = cache_dir / "custom_templates" / tpl_ver / url_tag
            custom_rel_zip = custom_dir / "web_nothreads_release.zip"
            # SCons replaces a local template at the same path on each rebuild.
            # A URL-only cache hit would silently benchmark the previous binary.
            custom_ready = urllib.parse.urlsplit(custom_url).scheme != "file" and _is_valid_zip_file(custom_rel_zip)
            if custom_ready:
                print(
                    f"  [Template] Using cached custom Web release template "
                    f"({custom_rel_zip.stat().st_size / 1048576:.2f} MiB) from {custom_url}"
                )
            else:
                ok_custom, reason = _download_custom_template_zip(
                    custom_url,
                    custom_rel_zip,
                    probe_timeout=probe_timeout,
                    urlopen_fn=urlopen_fn,
                )
                if ok_custom:
                    custom_ready = True
                    print(
                        f"  [Template] Downloaded custom Web release template "
                        f"({custom_rel_zip.stat().st_size / 1048576:.2f} MiB) from {custom_url}"
                    )
                else:
                    print(
                        f"[Template] Custom template unavailable ({reason}), "
                        f"falling back to official Godot {godot_version} template"
                    )
            if custom_ready:
                custom_dir.mkdir(parents=True, exist_ok=True)
                ver_file = custom_dir / "version.txt"
                if not ver_file.is_file():
                    ver_file.write_text(f"{tpl_ver}\n", encoding="utf-8")
                dbg_zip = custom_dir / "web_nothreads_debug.zip"
                if not dbg_zip.is_file():
                    copied_dbg = False
                    official_cached_dbg = cache_dir / "templates" / tpl_ver / "web_nothreads_debug.zip"
                    for cand_dbg in [official_cached_dbg] + [d / "web_nothreads_debug.zip" for d in _native_godot_template_dirs(tpl_ver)]:
                        if cand_dbg.is_file():
                            shutil.copy2(cand_dbg, dbg_zip)
                            copied_dbg = True
                            break
                    if not copied_dbg:
                        # Satisfy Godot 4.7 preset validator during --export-release without fetching official TPZ.
                        shutil.copy2(custom_rel_zip, dbg_zip)
                return custom_dir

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
    try:
        _extract_tpz_members_via_range(tpz_url, missing, urlopen_fn=urlopen_fn)
    except _RangeUnsupported as exc:
        if not allow_full_template_download:
            raise RuntimeError(f"{exc}. To download the full archive, use --allow-full-template-download.") from exc
        _extract_tpz_members_full(tpz_url, missing, cache_dir, exc.size, urlopen_fn=urlopen_fn)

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
include_filter="*.mid,*.fstep"
exclude_filter="tools/*,assets/fonts/fusion-pixel-12px-zh_hans.ttf"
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


def _patch_boot_buffers(src: str) -> str:
    """Adapt the Godot 4.7 Web preloader. Leave unfamiliar templates intact."""
    # Preserve genuine network `application/wasm` Responses untouched so V8 can
    # hit its WASM Native Code Cache when `unloadAfterInit` is enabled. Fall back
    # to the MIME-override wrapper for synthetic Responses or multi-init clients.
    wasm = "const cloned = new Response(response.clone().body, { 'headers': [['content-type', 'application/wasm']] });"
    wasm_alt = "const cloned = new Response(response.clone().body,"
    if src.count(wasm) == 1:
        src = src.replace(
            wasm,
            "const cloned = (me.config.unloadAfterInit && response.url && "
            "(response.headers.get('content-type') || '').toLowerCase().includes('application/wasm')) "
            "? response : new Response((me.config.unloadAfterInit ? response : response.clone()).body, "
            "{ 'headers': [['content-type', 'application/wasm']] });",
            1,
        )
    elif src.count(wasm_alt) == 1:
        src = src.replace(
            wasm_alt,
            "const cloned = (me.config.unloadAfterInit && response.url && "
            "(response.headers.get('content-type') || '').toLowerCase().includes('application/wasm')) "
            "? response : new Response((me.config.unloadAfterInit ? response : response.clone()).body,",
            1,
        )

    # Stream into one pack-sized allocation. Use the export's size only when the
    # response agrees (old cached HTML, HTTP compression and custom exports can differ).
    # For genuine network `.wasm` responses (`raw === true`), skip getTrackedResponse's
    # synthetic ReadableStream wrapper so WebAssembly.instantiateStreaming sees response.url.
    tracked = "const tr = getTrackedResponse(response, tracker[file]);"
    read_pack = """if (raw && file.endsWith('.wasm') && response.url &&
                    (response.headers.get('content-type') || '').toLowerCase().includes('application/wasm')) {
                tracker[file].loaded = tracker[file].total;
                tracker[file].done = true;
                return Promise.resolve(response);
            }
            if (!raw && file === 'index.pck' && response.body &&
                    Number.isSafeInteger(fileSize) && fileSize > 0 &&
                    Number(response.headers.get('content-length')) === fileSize) {
                return (async function (status) {
                    const bytes = new Uint8Array(fileSize);
                    const reader = response.body.getReader();
                    try {
                        for (;;) {
                            const {done, value} = await reader.read();
                            if (done) break;
                            if (value.byteLength > fileSize - status.loaded) {
                                reader.cancel().catch(() => {});
                                throw new Error('Oversized index.pck');
                            }
                            bytes.set(value, status.loaded);
                            status.loaded += value.byteLength;
                        }
                        if (status.loaded !== fileSize) throw new Error('Incomplete index.pck');
                        return bytes.buffer;
                    } finally {
                        reader.releaseLock();
                        status.done = true;
                    }
                })(tracker[file]);
            }
            """
    # Pass ownership only from the URL preload branch. Caller-provided buffers,
    # drag-and-drop, public copyToFS and IDBFS writes retain their copy semantics.
    # Keep index.pck in ONE PartitionAlloc DirectMap during boot/entry (0 bucket
    # fragmentation, 0 miss stalls), then release the whole DirectMap to OS via GC
    # after reads go quiet and HTTP 206 Range + GDPC magic are verified.
    paged_mount = (
        "const pckUrl=(canOwn&&path==='index.pck'&&typeof window!=='undefined'&&typeof window._mvPckRangeUrl==='string'&&window._mvPckRangeUrl&&typeof FS.lookupPath==='function')?window._mvPckRangeUrl:'';"
        "if(pckUrl){"
        "let bootBytes=new Uint8Array(buffer);buffer=null;"
        "const totalSize=bootBytes.byteLength,PAGE_SIZE=65536,MAX_LRU=16;"
        "const pageCount=Math.ceil(totalSize/PAGE_SIZE);"
        "const headerPage=bootBytes.slice(0,Math.min(PAGE_SIZE,totalSize));"
        "const lru=new Map();"
        "const nowMs=()=>((typeof performance!=='undefined'&&performance.now)?performance.now():Date.now());"
        "const releaseArr=(a)=>{if(!a)return;try{const ab=a.buffer;if(ab&&ab.byteLength>0&&typeof ab.transfer==='function')ab.transfer(0);}catch(_e){}};"
        "let lastReadMs=nowMs(),islandReady=false,rangeReadyAt=0,rangeReady=false,probeStarted=false,evictTimer=null,missCount=0,missMs=0;"
        "function dropBootIfQuiet(){"
        "if(!islandReady||!rangeReady)return;"
        "const now=nowMs();"
        "if(bootBytes&&(now-lastReadMs)>=2500){const b=bootBytes;bootBytes=null;releaseArr(b);}"
        "if(!bootBytes&&lru.size>0&&(now-lastReadMs)>=4000){for(const pg of lru.values())releaseArr(pg);lru.clear();}"
        "}"
        "function fetchPages(startPage){"
        "const t0=nowMs();"
        "const endPage=Math.min(pageCount,startPage+2);"
        "const byteStart=startPage*PAGE_SIZE,byteEnd=Math.min(totalSize,endPage*PAGE_SIZE)-1;"
        "const expected=byteEnd-byteStart+1;"
        "const expectedCr='bytes '+byteStart+'-'+byteEnd+'/'+totalSize;"
        "let txt='';"
        "for(let attempt=0;attempt<2;attempt++){"
        "try{"
        "const xhr=new XMLHttpRequest();"
        "xhr.open('GET',pckUrl,false);"
        "xhr.setRequestHeader('Range','bytes='+byteStart+'-'+byteEnd);"
        "xhr.overrideMimeType('text/plain; charset=x-user-defined');"
        "xhr.send(null);"
        "if(xhr.status!==206)continue;"
        "const cr=(typeof xhr.getResponseHeader==='function'&&xhr.getResponseHeader('Content-Range'))||'';"
        "if(cr.trim()!==expectedCr)continue;"
        "const body=xhr.responseText;"
        "if(!body||body.length!==expected)continue;"
        "txt=body;break;"
        "}catch(_e){}"
        "}"
        "if(!txt||txt.length!==expected)throw new FS.ErrnoError(5);"
        "for(let p=startPage;p<endPage;p++){"
        "const pLen=Math.min(PAGE_SIZE,totalSize-p*PAGE_SIZE);"
        "const arr=new Uint8Array(pLen),base=(p-startPage)*PAGE_SIZE;"
        "for(let j=0;j<pLen;j++)arr[j]=txt.charCodeAt(base+j)&0xff;"
        "if(lru.has(p))lru.delete(p);"
        "lru.set(p,arr);"
        "while(lru.size>MAX_LRU){const oldK=lru.keys().next().value;releaseArr(lru.get(oldK));lru.delete(oldK);}"
        "}"
        "missCount++;missMs+=nowMs()-t0;"
        "}"
        "function armRangeEviction(){"
        "if(!islandReady||probeStarted)return;probeStarted=true;"
        "const f=(typeof window!=='undefined'&&window._mvNativeFetch)||fetch;"
        "f(pckUrl,{headers:{Range:'bytes=0-3'}}).then(resp=>{"
        "const cr=(resp&&resp.headers&&typeof resp.headers.get==='function'&&resp.headers.get('content-range'))||'';"
        "if(!resp||resp.status!==206||cr.trim()!==('bytes 0-3/'+totalSize)){"
        "try{if(resp&&resp.body&&typeof resp.body.cancel==='function')resp.body.cancel().catch(()=>{});}catch(_e){}"
        "return null;"
        "}"
        "return resp.arrayBuffer();"
        "}).then(ab=>{"
        "if(!ab||ab.byteLength!==4)return;"
        "const u=new Uint8Array(ab);"
        "if(u[0]!==0x47||u[1]!==0x44||u[2]!==0x50||u[3]!==0x43)return;"
        "rangeReady=true;rangeReadyAt=nowMs();dropBootIfQuiet();"
        "if(!evictTimer&&typeof setInterval==='function')evictTimer=setInterval(dropBootIfQuiet,1000);"
        "}).catch(()=>{});"
        "}"
        "window._mvPagedPckStats=()=>({totalSize,bootAlive:!!bootBytes,lruPages:lru.size,islandReady,rangeReady,missCount,missMs:Math.round(missMs*10)/10});"
        "const onIslandReady=()=>{if(islandReady)return;islandReady=true;lastReadMs=nowMs();setTimeout(armRangeEviction,400);};"
        "if(window._mvIslandReady){onIslandReady();}else{"
        "const prev=window._mvOnIslandReady;"
        "window._mvOnIslandReady=()=>{if(typeof prev==='function')prev();onIslandReady();};"
        "}"
        "FS.writeFile(path,new Uint8Array(0));"
        "const node=FS.lookupPath(path).node;"
        "node.usedBytes=totalSize;node.contents=null;"
        "node.stream_ops=Object.assign({},node.stream_ops,{read(stream,outBuf,offset,length,position){"
        "if(position>=totalSize)return 0;"
        "const size=Math.min(totalSize-position,length);"
        "if(size<=0)return 0;"
        "lastReadMs=nowMs();"
        "if(bootBytes){outBuf.set(bootBytes.subarray(position,position+size),offset);return size;}"
        "let rem=size,pos=position,dst=offset;"
        "while(rem>0){"
        "const pIdx=(pos/PAGE_SIZE)|0,pOff=pos-pIdx*PAGE_SIZE;"
        "let pg=(pIdx===0)?headerPage:lru.get(pIdx);"
        "if(!pg){fetchPages(pIdx);pg=lru.get(pIdx);}"
        "else if(pIdx!==0){lru.delete(pIdx);lru.set(pIdx,pg);}"
        "const take=Math.min(rem,pg.byteLength-pOff);"
        "outBuf.set(pg.subarray(pOff,pOff+take),dst);"
        "pos+=take;dst+=take;rem-=take;"
        "}"
        "return size;"
        "},mmap(){throw new FS.ErrnoError(19);}});"
        "return;"
        "}"
        "FS.writeFile(path,new Uint8Array(buffer),{canOwn})"
    )
    edits = {
        tracked: read_pack + tracked,
        "path: destPath || pathOrBuffer,": "path: destPath || pathOrBuffer, canOwn: pathOrBuffer === 'index.pck',",
        "me.rtenv['copyToFS'](file.path, file.buffer);":
            "me.rtenv['copyToFS'](file.path, file.buffer, file.canOwn === true);",
        "copy_to_fs:function(path,buffer){": "copy_to_fs:function(path,buffer,canOwn=false){",
        "FS.writeFile(path,new Uint8Array(buffer))": paged_mount,
    }
    if all(src.count(anchor) == 1 for anchor in edits):
        for anchor, replacement in edits.items():
            src = src.replace(anchor, replacement, 1)
    else:
        print("  [Post] Unrecognized pack loader. Keeping the template's PCK handling.")
    return src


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
        'var latestPass=Promise.resolve();'
        'var scheduled=false;'
        'GodotFS.sync=function(){'
        'if(!scheduled){'
        'scheduled=true;'
        'latestPass=latestPass.then(function(){'
        'scheduled=false;'
        'return origSync.call(GodotFS);'
        '}).catch(function(err){return err||new Error("IDBFS sync rejected");});'
        'GodotOS._fs_sync_promise=latestPass;'
        '}'
        'return latestPass;'
        '};'
        'Module["syncFS"]=GodotFS.sync;'
        'Module["isPersistent"]=function(){return GodotFS.is_persistent();};'
        '})();'
    )
    src = _patch_boot_buffers(src)
    index_js_path.write_text(src.replace(anchor, hook, 1), encoding="utf-8")
    return True


def _patch_audio_worklet(out_dir: Path) -> bool:
    """Fallback patch eliminating Godot 4.7 AudioWorklet 16 KiB/msg structured-clone churn on unpatched templates."""
    worklet_path = out_dir / "index.audio.worklet.js"
    index_js_path = out_dir / "index.js"
    if not worklet_path.is_file() or not index_js_path.is_file():
        return False
    w_src = worklet_path.read_text(encoding="utf-8")
    j_src = index_js_path.read_text(encoding="utf-8")
    if "recycle_pool" in w_src and "takeBuf" in j_src:
        return True
    old_w_init = "\t\tthis.output = null;\n\t\tthis.output_buffer = new Float32Array();\n\t\tthis.input = null;"
    old_w_msg = "\t\t} else if (p_cmd === 'start_nothreads') {\n\t\t\tthis.output = new RingBuffer(p_data[0], p_data[0].length, false);\n\t\t} else if (p_cmd === 'chunk') {\n\t\t\tthis.output.write(p_data);\n\t\t}"
    old_w_read = "\t\t\t\tif (!this.threads) {\n\t\t\t\t\tthis.port.postMessage({ 'cmd': 'read', 'data': chunk });\n\t\t\t\t}"
    old_j_send = 'const wbuf=new Float32Array(p_out_size);function send(port){if(pending_samples===0){return}const buffer=GodotRuntime.heapSub(HEAPF32,p_out_buf,p_out_size);const size=buffer.length;const tot_sent=pending_samples;out_callback(wpos,pending_samples);if(wpos+pending_samples>=size){const high=size-wpos;wbuf.set(buffer.subarray(wpos,size));pending_samples-=high;wpos=0}if(pending_samples>0){wbuf.set(buffer.subarray(wpos,wpos+pending_samples),tot_sent-pending_samples)}port.postMessage({"cmd":"chunk","data":wbuf.subarray(0,tot_sent)});wpos+=pending_samples;pending_samples=0}'
    old_j_cons = 'this.consumed=function(size,port){pending_samples+=size;send(port)}'
    old_j_onmsg = 'if(event.data["cmd"]==="read"){const read=event.data["data"];GodotAudioWorklet.ring_buffer.consumed(read,GodotAudioWorklet.worklet.port)}'
    if not (old_w_init in w_src and old_w_msg in w_src and old_w_read in w_src
            and old_j_send in j_src and old_j_cons in j_src and old_j_onmsg in j_src):
        return False
    w_src = w_src.replace(
        old_w_init,
        "\t\tthis.output = null;\n\t\tthis.output_buffer = new Float32Array();\n\t\tthis.read_accum = 0;\n\t\tthis.recycle_pool = [];\n\t\tthis.input = null;",
        1,
    ).replace(
        old_w_msg,
        "\t\t} else if (p_cmd === 'start_nothreads') {\n\t\t\tthis.output = new RingBuffer(p_data[0], p_data[0].length, false);\n\t\t\tthis.read_accum = 0;\n\t\t\tthis.recycle_pool.length = 0;\n\t\t} else if (p_cmd === 'chunk') {\n\t\t\tif (p_data && p_data.length) this.output.write(p_data);\n\t\t\tif (p_data && p_data.buffer && p_data.byteOffset === 0 && p_data.buffer.byteLength <= 65536 && this.recycle_pool.length < 4) this.recycle_pool.push(p_data.buffer);\n\t\t}",
        1,
    ).replace(
        old_w_read,
        "\t\t\t\tif (!this.threads) {\n\t\t\t\t\tthis.read_accum += chunk;\n\t\t\t\t\tconst batch = Math.min(1024, Math.max(chunk, this.output.buffer.length >> 2));\n\t\t\t\t\tif (this.read_accum >= batch) {\n\t\t\t\t\t\tconst count = this.read_accum;\n\t\t\t\t\t\tthis.read_accum = 0;\n\t\t\t\t\t\tconst rec = this.recycle_pool.length ? this.recycle_pool.pop() : null;\n\t\t\t\t\t\tif (rec) this.port.postMessage({ 'cmd': 'read', 'data': count, 'recycle': rec }, [rec]);\n\t\t\t\t\t\telse this.port.postMessage({ 'cmd': 'read', 'data': count });\n\t\t\t\t\t}\n\t\t\t\t}",
        1,
    )
    j_src = j_src.replace(
        old_j_send,
        'const pool=[];function takeBuf(len){for(let i=pool.length-1;i>=0;i--){if(pool[i].byteLength===len*4)return new Float32Array(pool.splice(i,1)[0])}return new Float32Array(len)}function send(port){if(pending_samples===0){return}const buffer=GodotRuntime.heapSub(HEAPF32,p_out_buf,p_out_size);const size=buffer.length;const tot_sent=pending_samples;const out=takeBuf(tot_sent);out_callback(wpos,pending_samples);if(wpos+pending_samples>=size){const high=size-wpos;out.set(buffer.subarray(wpos,size));pending_samples-=high;wpos=0}if(pending_samples>0){out.set(buffer.subarray(wpos,wpos+pending_samples),tot_sent-pending_samples)}port.postMessage({"cmd":"chunk","data":out},[out.buffer]);wpos+=pending_samples;pending_samples=0}',
        1,
    ).replace(
        old_j_cons,
        'this.consumed=function(size,port,recycle){if(recycle&&recycle.byteLength&&pool.length<4)pool.push(recycle);pending_samples+=size;send(port)}',
        1,
    ).replace(
        old_j_onmsg,
        'if(event.data["cmd"]==="read"){const read=event.data["data"];GodotAudioWorklet.ring_buffer.consumed(read,GodotAudioWorklet.worklet.port,event.data["recycle"])}',
        1,
    )
    worklet_path.write_text(w_src, encoding="utf-8")
    index_js_path.write_text(j_src, encoding="utf-8")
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


def _safe_relative_posix(raw_path: str) -> Optional[str]:
    """Validates a relative POSIX path inside an output directory, rejecting traversal or control chars."""
    if not isinstance(raw_path, str):
        return None
    s = raw_path.strip()
    if not s or s.startswith("/") or "\\" in s or ":" in s:
        return None
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in s):
        return None
    segs = s.split("/")
    if any(seg in ("", ".", "..") for seg in segs):
        return None
    return "/".join(segs)


def _fingerprinted_chunk_rel_path(
    logical_rel: str,
    part_idx: int,
    part_sha256: str,
    *,
    ext: str = RAW_CHUNK_EXT,
) -> str:
    """Deterministic content-addressed chunk path under `chunks/`."""
    safe_stem = logical_rel.replace("/", "__")
    return f"{CHUNKS_DIR_NAME}/{safe_stem}.{part_idx:02d}.{part_sha256[:CHUNK_HASH_PREFIX_LEN]}.{ext}"


def gzip_compress_deterministic_bytes(data: bytes, *, compresslevel: int = 9) -> bytes:
    """Compresses bytes with deterministic gzip-9 (`mtime=0`, empty filename) for stable content fingerprints."""
    buf = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=buf, compresslevel=compresslevel, mtime=0) as gz:
        gz.write(data)
    return buf.getvalue()


def _gzip_compress_file_deterministic(
    src_path: Path,
    dst_gz_path: Path,
    *,
    compresslevel: int = 9,
) -> Tuple[int, str, int]:
    """Streams `src_path` into deterministic gzip-9 (`mtime=0`), returning `(raw_size, raw_sha256, compressed_size)`."""
    raw_hasher = hashlib.sha256()
    raw_size = 0
    with src_path.open("rb") as in_f, dst_gz_path.open("wb") as raw_out:
        with gzip.GzipFile(filename="", mode="wb", fileobj=raw_out, compresslevel=compresslevel, mtime=0) as gz:
            while True:
                blk = in_f.read(1024 * 1024)
                if not blk:
                    break
                raw_size += len(blk)
                raw_hasher.update(blk)
                gz.write(blk)
    compressed_size = dst_gz_path.stat().st_size
    return raw_size, raw_hasher.hexdigest(), compressed_size


def _file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            blk = f.read(1024 * 1024)
            if not blk:
                break
            h.update(blk)
    return h.hexdigest()


def _extract_manifest_active_parts_by_file(manifest: Any) -> Dict[str, List[Dict[str, Any]]]:
    """Extracts ONLY current-generation active parts from `manifest['files']` (supports v1 & v2)."""
    if not isinstance(manifest, dict):
        return {}
    files = manifest.get("files")
    if not isinstance(files, dict):
        return {}
    grouped: Dict[str, List[Dict[str, Any]]] = {}
    for logical_key in sorted(files.keys()):
        entry = files.get(logical_key)
        if not isinstance(entry, dict):
            continue
        raw_parts = entry.get("parts")
        if not isinstance(raw_parts, list):
            continue
        parsed_parts: List[Dict[str, Any]] = []
        valid_entry = True
        for raw_part in raw_parts:
            if isinstance(raw_part, str):
                rel_p = _safe_relative_posix(raw_part)
                if not rel_p:
                    valid_entry = False
                    break
                parsed_parts.append({"path": rel_p, "size": None, "sha256": ""})
            elif isinstance(raw_part, dict):
                raw_p = raw_part.get("path") or raw_part.get("file") or ""
                rel_p = _safe_relative_posix(raw_p)
                if not rel_p:
                    valid_entry = False
                    break
                raw_sz = raw_part.get("size")
                sz_val = int(raw_sz) if isinstance(raw_sz, int) and not isinstance(raw_sz, bool) and raw_sz >= 0 else None
                sha_val = str(raw_part.get("sha256", "")).strip().lower()
                parsed_parts.append({"path": rel_p, "size": sz_val, "sha256": sha_val})
            else:
                valid_entry = False
                break
        if valid_entry and parsed_parts:
            grouped[str(logical_key)] = parsed_parts
    return grouped


def _load_manifest_json(manifest_path: Path) -> Optional[Dict[str, Any]]:
    if not manifest_path.is_file():
        return None
    try:
        data = json.loads(manifest_path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else None
    except Exception as exc:
        print(f"  [Chunk] WARNING: Ignoring unreadable previous manifest {manifest_path}: {exc}")
        return None


def _stage_previous_chunks(
    prev_dir: Path,
    stage_dir: Path,
    *,
    max_file_bytes: int = HARD_MAX_FILE_BYTES,
) -> Optional[Path]:
    """Snapshots ONLY active parts from `prev_dir/chunks-manifest.json` before `out_dir` is cleaned."""
    prev_manifest = _load_manifest_json(prev_dir / "chunks-manifest.json")
    if prev_manifest is None:
        return None
    grouped = _extract_manifest_active_parts_by_file(prev_manifest)
    if not grouped:
        return None

    prev_root = prev_dir.resolve()
    staged_files: Dict[str, Any] = {}
    stage_dir.mkdir(parents=True, exist_ok=True)
    staged_count = 0

    for logical_key, parts in grouped.items():
        staged_parts: List[Dict[str, Any]] = []
        ok_all = True
        for part in parts:
            rel_p = part["path"]
            src = prev_root / rel_p
            try:
                src_resolved = src.resolve(strict=True)
                src_resolved.relative_to(prev_root)
            except Exception:
                ok_all = False
                break
            if not src_resolved.is_file():
                ok_all = False
                break
            sz = src_resolved.stat().st_size
            if sz <= 0 or sz >= max_file_bytes:
                ok_all = False
                break
            expected_sha = part.get("sha256", "")
            actual_sha = _file_sha256(src_resolved)
            if expected_sha and actual_sha != expected_sha:
                print(f"  [Chunk] WARNING: Skipping corrupted previous chunk {rel_p} (SHA-256 mismatch)")
                ok_all = False
                break
            if part.get("size") is not None and sz != part["size"]:
                print(f"  [Chunk] WARNING: Skipping truncated previous chunk {rel_p} (size mismatch)")
                ok_all = False
                break
            dst = stage_dir / rel_p
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src_resolved, dst)
            staged_parts.append({"path": rel_p, "size": sz, "sha256": actual_sha})
        if ok_all and staged_parts:
            staged_files[logical_key] = {"parts": staged_parts}
            staged_count += len(staged_parts)

    if staged_count == 0:
        return None

    (stage_dir / "chunks-manifest.json").write_text(
        json.dumps({"version": 3, "files": staged_files}, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    print(f"  [Chunk] Staged {staged_count} active previous-generation chunk(s) from {prev_dir}")
    return stage_dir


def _is_chunk_artifact_path(rel_posix: str, filename: str) -> bool:
    if rel_posix == CHUNKS_DIR_NAME or rel_posix.startswith(CHUNKS_DIR_NAME + "/"):
        return True
    if _PART_FILENAME_RE.search(filename):
        return True
    return False


def _chunk_oversized_files(
    out_dir: Path,
    *,
    prev_chunks_dir: Optional[Path] = None,
    retain_prev_chunks: bool = True,
    precompress: bool = True,
    precompress_threshold_bytes: int = PRECOMPRESS_THRESHOLD_BYTES,
    split_threshold_bytes: int = SPLIT_THRESHOLD_BYTES,
    chunk_size_bytes: int = CHUNK_SIZE_BYTES,
    max_file_bytes: int = HARD_MAX_FILE_BYTES,
    max_retained_chunks: int = DEFAULT_MAX_RETAINED_CHUNKS,
) -> Dict[str, Any]:
    """Precompresses `.wasm`/`.pck` with deterministic gzip-9 (`.gzp`) and/or splits oversized files into chunks."""
    if chunk_size_bytes <= 0 or chunk_size_bytes >= max_file_bytes:
        raise ValueError(f"chunk_size_bytes ({chunk_size_bytes}) must be in (0, {max_file_bytes})")

    out_root = out_dir.resolve()

    # Load previous active manifest BEFORE rewriting chunks-manifest.json (for in-place or explicit retention).
    prev_source_dir: Optional[Path] = None
    prev_active_by_file: Dict[str, List[Dict[str, Any]]] = {}
    if retain_prev_chunks:
        candidate_prev = prev_chunks_dir.resolve() if prev_chunks_dir is not None else out_root
        prev_manifest = _load_manifest_json(candidate_prev / "chunks-manifest.json")
        if prev_manifest is not None:
            prev_active_by_file = _extract_manifest_active_parts_by_file(prev_manifest)
            if prev_active_by_file:
                prev_source_dir = candidate_prev

    manifest_files: Dict[str, Any] = {}
    current_active_paths: Set[str] = set()
    all_files = sorted(p for p in out_root.rglob("*") if p.is_file())
    for fp in all_files:
        rel = fp.relative_to(out_root).as_posix()
        if rel in ("chunks-manifest.json", "maivalley-config.js", "_headers") or _is_chunk_artifact_path(rel, fp.name):
            continue
        size = fp.stat().st_size
        should_precompress = (
            precompress
            and fp.name.lower().endswith(PRECOMPRESS_EXTENSIONS)
            and (size >= precompress_threshold_bytes or size > split_threshold_bytes)
        )
        if not should_precompress and size <= split_threshold_bytes:
            continue

        if should_precompress:
            direct_single_limit = (
                max_file_bytes
                if (chunk_size_bytes == CHUNK_SIZE_BYTES and max_file_bytes == HARD_MAX_FILE_BYTES)
                else chunk_size_bytes
            )
            # Slim `.wasm` (< 24 MiB) is served as a single fingerprinted `.wasm` with
            # `Content-Type: application/wasm` so Cloudflare Pages applies transparent
            # Brotli/gzip on the wire and Chromium V8 enables WASM Native Code Caching.
            if fp.name.lower().endswith(".wasm") and size < direct_single_limit:
                raw_sha256 = _file_sha256(fp)
                part_rel = _fingerprinted_chunk_rel_path(rel, 0, raw_sha256, ext=WASM_CHUNK_EXT)
                part_path = out_root / part_rel
                part_path.parent.mkdir(parents=True, exist_ok=True)
                shutil.move(str(fp), str(part_path))
                current_active_paths.add(part_rel)
                manifest_files[rel] = {
                    "encoding": "identity",
                    "mime": _mime_for_file(fp.name),
                    "size": size,
                    "totalBytes": size,
                    "compressedBytes": size,
                    "sha256": raw_sha256,
                    "parts": [
                        {
                            "path": part_rel,
                            "size": size,
                            "sha256": raw_sha256,
                        }
                    ],
                }
                print(
                    f"  [Chunk] Direct fingerprinted {rel} ({size / 1048576:.2f} MiB < "
                    f"{direct_single_limit / 1048576:.0f} MiB) -> {part_rel} (V8 code-cache eligible)"
                )
                continue

            tmp_fd, tmp_gz_name = tempfile.mkstemp(prefix="mv_gzp_", suffix=".tmp", dir=str(out_root))
            os.close(tmp_fd)
            tmp_gz_path = Path(tmp_gz_name)
            try:
                raw_size, raw_sha256, compressed_size = _gzip_compress_file_deterministic(fp, tmp_gz_path)
                savings_ratio = ((raw_size - compressed_size) / raw_size) if raw_size > 0 else 0.0
                # Already-compressed `.pck` (< 24 MiB, gzip-9 saves < 20%) skips client-side
                # JS DecompressionStream to avoid ~35 MiB of stream buffers and warm CPU overhead.
                if (
                    fp.name.lower().endswith(".pck")
                    and raw_size < direct_single_limit
                    and savings_ratio < PCK_MIN_GZIP_SAVINGS_RATIO
                ):
                    part_rel = _fingerprinted_chunk_rel_path(rel, 0, raw_sha256, ext=RAW_CHUNK_EXT)
                    part_path = out_root / part_rel
                    part_path.parent.mkdir(parents=True, exist_ok=True)
                    shutil.move(str(fp), str(part_path))
                    current_active_paths.add(part_rel)
                    manifest_files[rel] = {
                        "encoding": "identity",
                        "mime": _mime_for_file(fp.name),
                        "size": raw_size,
                        "totalBytes": raw_size,
                        "compressedBytes": raw_size,
                        "sha256": raw_sha256,
                        "parts": [
                            {
                                "path": part_rel,
                                "size": raw_size,
                                "sha256": raw_sha256,
                            }
                        ],
                    }
                    print(
                        f"  [Chunk] Direct fingerprinted {rel} ({raw_size / 1048576:.2f} MiB, "
                        f"gzip-9 only saved {savings_ratio * 100:.1f}% < {PCK_MIN_GZIP_SAVINGS_RATIO * 100:.0f}%) "
                        f"-> {part_rel} (skips DecompressionStream)"
                    )
                    continue

                parts: List[Dict[str, Any]] = []
                part_idx = 0
                with tmp_gz_path.open("rb") as gz_in:
                    while True:
                        buf = gz_in.read(chunk_size_bytes)
                        if not buf:
                            break
                        part_sha = hashlib.sha256(buf).hexdigest()
                        part_rel = _fingerprinted_chunk_rel_path(rel, part_idx, part_sha, ext=GZIP_CHUNK_EXT)
                        part_path = out_root / part_rel
                        part_path.parent.mkdir(parents=True, exist_ok=True)
                        part_path.write_bytes(buf)
                        parts.append(
                            {
                                "path": part_rel,
                                "size": len(buf),
                                "sha256": part_sha,
                            }
                        )
                        current_active_paths.add(part_rel)
                        part_idx += 1
            finally:
                tmp_gz_path.unlink(missing_ok=True)

            fp.unlink()
            manifest_files[rel] = {
                "encoding": "gzip",
                "mime": _mime_for_file(fp.name),
                "size": raw_size,
                "totalBytes": raw_size,
                "compressedBytes": compressed_size,
                "sha256": raw_sha256,
                "parts": parts,
            }
            saved_pct = ((raw_size - compressed_size) / raw_size * 100.0) if raw_size > 0 else 0.0
            print(
                f"  [Chunk] Precompressed {rel} ({raw_size / 1048576:.2f} MiB -> "
                f"{compressed_size / 1048576:.2f} MiB gzip-9, {saved_pct:.1f}% saved) -> "
                f"{len(parts)} fingerprinted .{GZIP_CHUNK_EXT} part(s)"
            )
            continue

        full_hasher = hashlib.sha256()
        parts = []
        part_idx = 0
        with fp.open("rb") as in_f:
            while True:
                buf = in_f.read(chunk_size_bytes)
                if not buf:
                    break
                full_hasher.update(buf)
                part_sha = hashlib.sha256(buf).hexdigest()
                part_rel = _fingerprinted_chunk_rel_path(rel, part_idx, part_sha, ext=RAW_CHUNK_EXT)
                part_path = out_root / part_rel
                part_path.parent.mkdir(parents=True, exist_ok=True)
                part_path.write_bytes(buf)
                parts.append(
                    {
                        "path": part_rel,
                        "size": len(buf),
                        "sha256": part_sha,
                    }
                )
                current_active_paths.add(part_rel)
                part_idx += 1

        fp.unlink()
        manifest_files[rel] = {
            "encoding": "identity",
            "mime": _mime_for_file(fp.name),
            "size": size,
            "totalBytes": size,
            "compressedBytes": size,
            "sha256": full_hasher.hexdigest(),
            "parts": parts,
        }
        print(
            f"  [Chunk] Split {rel} ({size / 1048576:.2f} MiB) -> {len(parts)} fingerprinted parts "
            f"(max {chunk_size_bytes / 1048576:.2f} MiB each)"
        )

    # Retain ONLY the immediate previous generation's active chunks (never older generations).
    retained_parts: List[Dict[str, Any]] = []
    retained_paths: Set[str] = set()
    if retain_prev_chunks and prev_source_dir is not None and max_retained_chunks > 0:
        same_dir = prev_source_dir == out_root
        for logical_key in sorted(prev_active_by_file.keys()):
            prev_parts = prev_active_by_file[logical_key]
            pending: List[Tuple[Path, str, int, str]] = []
            valid_group = True
            for part in prev_parts:
                rel_p = part["path"]
                if rel_p in current_active_paths or rel_p in retained_paths:
                    continue
                src = prev_source_dir / rel_p
                try:
                    src_resolved = src.resolve(strict=True)
                    src_resolved.relative_to(prev_source_dir)
                except Exception:
                    valid_group = False
                    break
                if not src_resolved.is_file():
                    valid_group = False
                    break
                sz = src_resolved.stat().st_size
                if sz <= 0 or sz >= max_file_bytes:
                    valid_group = False
                    break
                if part.get("size") is not None and sz != part["size"]:
                    valid_group = False
                    break
                actual_sha = _file_sha256(src_resolved)
                expected_sha = part.get("sha256", "")
                if expected_sha and actual_sha != expected_sha:
                    valid_group = False
                    break
                dst = out_root / rel_p
                if not same_dir and dst.exists():
                    # Never overwrite any file produced by the current build.
                    valid_group = False
                    break
                pending.append((src_resolved, rel_p, sz, actual_sha))

            if not valid_group or not pending:
                continue
            if len(retained_parts) + len(pending) > max_retained_chunks:
                print(
                    f"  [Chunk] Skipping retained chunks for {logical_key}: "
                    f"would exceed max_retained_chunks={max_retained_chunks}"
                )
                continue

            for src_resolved, rel_p, sz, actual_sha in pending:
                dst = out_root / rel_p
                if not same_dir:
                    dst.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(src_resolved, dst)
                retained_paths.add(rel_p)
                retained_parts.append(
                    {
                        "path": rel_p,
                        "size": sz,
                        "sha256": actual_sha,
                        "logicalFile": logical_key,
                    }
                )

        if retained_parts:
            print(
                f"  [Chunk] Retained {len(retained_parts)} previous-generation chunk(s) "
                f"for zero-downtime rollout"
            )

    # Prune stale chunk files from generations older than current + previous (in-place safety).
    keep_chunk_paths = current_active_paths | retained_paths
    pruned_count = 0
    chunks_dir = out_root / CHUNKS_DIR_NAME
    if chunks_dir.is_dir():
        for fp in sorted(p for p in chunks_dir.rglob("*") if p.is_file()):
            rel = fp.relative_to(out_root).as_posix()
            if rel not in keep_chunk_paths:
                fp.unlink()
                pruned_count += 1
        # Clean empty subdirectories inside chunks/
        for dp in sorted((p for p in chunks_dir.rglob("*") if p.is_dir()), reverse=True):
            try:
                dp.rmdir()
            except OSError:
                pass
        if not any(chunks_dir.iterdir()):
            try:
                chunks_dir.rmdir()
            except OSError:
                pass
    for fp in sorted(p for p in out_root.rglob("*") if p.is_file()):
        rel = fp.relative_to(out_root).as_posix()
        if rel.startswith(CHUNKS_DIR_NAME + "/"):
            continue
        if _PART_FILENAME_RE.search(fp.name) and rel not in keep_chunk_paths:
            fp.unlink()
            pruned_count += 1
    if pruned_count:
        print(f"  [Chunk] Pruned {pruned_count} expired chunk(s) older than previous generation")

    manifest = {
        "version": 3,
        "chunkSizeBytes": chunk_size_bytes,
        "chunksDir": CHUNKS_DIR_NAME,
        "files": manifest_files,
        "retainedParts": retained_parts,
    }
    (out_root / "chunks-manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    return manifest


def _write_runtime_config(out_dir: Path, harbor_url: str, free_wardrobe: bool, required_chunk_files: List[str]) -> None:
    cfg = {
        "harborUrl": harbor_url,
        "freeWardrobe": bool(free_wardrobe),
        "requiredChunkFiles": required_chunk_files,
        "buildTimeUtc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    cfg_json = json.dumps(cfg, indent=2, ensure_ascii=True).replace("</", r"<\/")
    js = (
        "// Generated at build time by tools/build_web_pages.py\n"
        "window.MAIVALLEY_CONFIG = Object.assign({}, window.MAIVALLEY_CONFIG || {}, "
        + cfg_json
        + ");\n"
    )
    (out_dir / "maivalley-config.js").write_text(js, encoding="utf-8")


def _write_cloudflare_headers(
    out_dir: Path,
    *,
    include_uncompressed_wasm_parts_rule: bool = False,
) -> None:
    # Intentionally omit COOP/COEP so single-threaded WASM works cleanly across mobile Safari
    # and cross-origin Cloudflare Workers Harbor requests.
    # Content-fingerprinted chunks under `/chunks/*` get 1-year immutable caching, while
    # non-fingerprinted entry files & `chunks-manifest.json` always revalidate immediately.
    # Precompressed `.gzp` payloads MUST stay `application/octet-stream` so Cloudflare forwards
    # the exact gzip-9 byte stream untouched for client-side `DecompressionStream('gzip')`.
    extra_wasm_part_rule = ""
    if include_uncompressed_wasm_parts_rule:
        extra_wasm_part_rule = """
/chunks/index.wasm.*.part
  ! Content-Type
  Content-Type: application/wasm
  ! Cache-Control
  Cache-Control: public, max-age=31536000, immutable
"""
    headers_txt = f"""/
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

/chunks/*
  Content-Type: application/octet-stream
  Cache-Control: public, max-age=31536000, immutable
  X-Content-Type-Options: nosniff

/chunks/*.gzp
  ! Content-Type
  Content-Type: application/octet-stream
  ! Cache-Control
  Cache-Control: public, max-age=31536000, immutable

/chunks/*.wasm
  ! Content-Type
  Content-Type: application/wasm
  ! Cache-Control
  Cache-Control: public, max-age=31536000, immutable
{extra_wasm_part_rule}
/*.wasm
  Content-Type: application/wasm
  Cache-Control: no-cache, must-revalidate
  X-Content-Type-Options: nosniff

/*.pck
  Content-Type: application/octet-stream
  Cache-Control: no-cache, must-revalidate
  X-Content-Type-Options: nosniff

/*.js
  Cache-Control: no-cache, must-revalidate
  X-Content-Type-Options: nosniff
"""
    (out_dir / "_headers").write_text(headers_txt, encoding="utf-8")


def _assert_pages_size_budget(
    out_dir: Path,
    *,
    max_file_bytes: int = HARD_MAX_FILE_BYTES,
) -> Tuple[str, int, int]:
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
        if sz >= max_file_bytes:
            oversized.append((rel, sz))
    if oversized:
        details = ", ".join(f"{name} ({sz / 1048576:.2f} MiB)" for name, sz in oversized)
        raise AssertionError(
            f"Cloudflare Pages 25 MiB limit violation (>= {max_file_bytes / 1048576:.0f} MiB hard cap): {details}"
        )
    return max_file, max_bytes, total_bytes


def finalize_web_dist(
    out_dir: Path,
    *,
    harbor_url: str = "",
    free_wardrobe: bool = False,
    prev_chunks_dir: Optional[Path] = None,
    retain_prev_chunks: bool = True,
    precompress: bool = True,
    precompress_threshold_bytes: int = PRECOMPRESS_THRESHOLD_BYTES,
    split_threshold_bytes: int = SPLIT_THRESHOLD_BYTES,
    chunk_size_bytes: int = CHUNK_SIZE_BYTES,
    max_file_bytes: int = HARD_MAX_FILE_BYTES,
    max_retained_chunks: int = DEFAULT_MAX_RETAINED_CHUNKS,
) -> Tuple[Dict[str, Any], Tuple[str, int, int]]:
    """Runs post-export patching, gzip-9 precompression/chunking, config/headers generation, and <24 MiB assertions."""
    if _patch_exported_index_js(out_dir / "index.js"):
        print("  [Post] Wired safe Module['syncFS'] bridge into index.js")
    if _patch_audio_worklet(out_dir):
        print("  [Post] Verified zero-alloc batched AudioWorklet transfer")

    manifest = _chunk_oversized_files(
        out_dir,
        prev_chunks_dir=prev_chunks_dir,
        retain_prev_chunks=retain_prev_chunks,
        precompress=precompress,
        precompress_threshold_bytes=precompress_threshold_bytes,
        split_threshold_bytes=split_threshold_bytes,
        chunk_size_bytes=chunk_size_bytes,
        max_file_bytes=max_file_bytes,
        max_retained_chunks=max_retained_chunks,
    )
    has_uncompressed_wasm_parts = not precompress or any(
        str(p.get("path", "")).startswith(f"{CHUNKS_DIR_NAME}/index.wasm.")
        and str(p.get("path", "")).endswith(f".{RAW_CHUNK_EXT}")
        for entry in manifest.get("files", {}).values()
        for p in entry.get("parts", [])
    ) or any(
        str(p.get("path", "")).startswith(f"{CHUNKS_DIR_NAME}/index.wasm.")
        and str(p.get("path", "")).endswith(f".{RAW_CHUNK_EXT}")
        for p in manifest.get("retainedParts", [])
    )
    _write_runtime_config(out_dir, harbor_url, free_wardrobe, sorted(manifest["files"]))
    _write_cloudflare_headers(out_dir, include_uncompressed_wasm_parts_rule=has_uncompressed_wasm_parts)
    budget = _assert_pages_size_budget(out_dir, max_file_bytes=max_file_bytes)
    return manifest, budget


OUTPUT_MARKER = ".maivalley-web-output"


def _validate_output(path: Path, cache: Path) -> Path:
    out = path.resolve()
    for protected in (REPO_ROOT, GODOT_PROJECT, DEFAULT_SHELL_HTML, cache, Path.home(), Path.cwd()):
        if protected.resolve().is_relative_to(out):
            raise ValueError(f"Unsafe Web output directory: {out}")
    if path.is_symlink() or out.is_relative_to(GODOT_PROJECT) or out.is_relative_to(cache):
        raise ValueError(f"Unsafe Web output directory: {out}")
    if out.exists() and any(out.iterdir()):
        marker = out / OUTPUT_MARKER
        if not marker.is_file() or marker.is_symlink() or marker.read_text(encoding="utf-8") != "MaiValley Web v1\n":
            raise ValueError(f"Refusing to replace an unmarked directory: {out}. Choose an empty --out-dir.")
    return out


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Build MaiValley WebGL2 bundle for Cloudflare Pages (< 25 MiB chunks).")
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR, help="Output directory (default: web-dist)")
    parser.add_argument("--cache-dir", type=Path, default=DEFAULT_CACHE_DIR, help="Download/template cache directory")
    parser.add_argument("--godot-bin", type=str, default="", help="Explicit path to Godot 4.7.2 binary")
    parser.add_argument("--godot-version", type=str, default=DEFAULT_GODOT_VERSION, help="Godot release tag (default: 4.7.2-stable)")
    parser.add_argument("--shell-html", type=Path, default=DEFAULT_SHELL_HTML, help="Custom HTML shell path")
    parser.add_argument("--harbor-url", type=str, default="", help="Harbor Worker URL override for maivalley-config.js")
    parser.add_argument("--free-wardrobe", action="store_true", help="Enable freeWardrobe=true in maivalley-config.js")
    parser.add_argument("--debug", action="store_true", help="Use --export-debug instead of --export-release")
    parser.add_argument("--install-godot-if-missing", action="store_true", help="Auto-download Godot Linux binary if missing")
    parser.add_argument(
        "--no-precompress",
        action="store_true",
        help="Disable deterministic gzip-9 precompression of .wasm/.pck assets (fall back to uncompressed .part chunks)",
    )
    parser.add_argument(
        "--custom-template-url",
        type=str,
        default="",
        help="Direct URL to a slim custom web_nothreads_release.zip (overrides MAIVALLEY_CUSTOM_WEB_TEMPLATE_URL)",
    )
    parser.add_argument(
        "--custom-template-repo",
        type=str,
        default="",
        help=f"GitHub owner/repo hosting godot-templates-<version> releases (default: {DEFAULT_CUSTOM_TEMPLATE_REPO})",
    )
    parser.add_argument(
        "--official-template-only",
        action="store_true",
        help="Skip probing custom slim Godot export templates and use official Godot templates directly",
    )
    parser.add_argument(
        "--allow-full-template-download",
        action="store_true",
        help="Allow downloading the entire official TPZ if the server ignores Range requests",
    )
    parser.add_argument(
        "--retain-prev-chunks",
        type=Path,
        default=None,
        help="Previous web-dist directory whose active chunks are retained for zero-downtime rollout (defaults to existing --out-dir)",
    )
    parser.add_argument(
        "--no-retain-prev-chunks",
        action="store_true",
        help="Do not retain previous-generation chunks even if --out-dir already has a chunks-manifest.json",
    )
    parser.add_argument(
        "--max-retained-chunks",
        type=int,
        default=DEFAULT_MAX_RETAINED_CHUNKS,
        help=f"Maximum previous-generation chunks to retain (default: {DEFAULT_MAX_RETAINED_CHUNKS})",
    )
    args = parser.parse_args(argv)

    cache_dir = args.cache_dir.resolve()
    out_dir = _validate_output(args.out_dir, cache_dir)
    shell_html = args.shell_html.resolve()
    if not shell_html.is_file():
        raise FileNotFoundError(f"Custom HTML shell not found: {shell_html}")

    godot_bin = resolve_or_install_godot(args.godot_bin, args.godot_version, cache_dir, args.install_godot_if_missing)
    ver_res = subprocess.run([godot_bin, "--version"], capture_output=True, text=True, timeout=30)
    print(f"[MaiValley Web Build] Godot: {godot_bin} ({ver_res.stdout.strip()})")

    tpl_ver = _template_version_dir(args.godot_version)
    tpl_dir = ensure_web_templates(
        args.godot_version,
        cache_dir,
        custom_template_url=args.custom_template_url,
        custom_template_repo=args.custom_template_repo,
        official_template_only=args.official_template_only,
        allow_full_template_download=args.allow_full_template_download,
        for_debug=args.debug,
    )

    # Stage active chunks from the immediate previous generation before cleaning out_dir.
    prev_stage_root: Optional[Path] = None
    staged_prev_dir: Optional[Path] = None
    retain_prev = not args.no_retain_prev_chunks
    if retain_prev:
        prev_source: Optional[Path] = None
        if args.retain_prev_chunks is not None:
            prev_source = args.retain_prev_chunks.resolve()
            if not prev_source.is_dir():
                print(f"  [Chunk] Note: --retain-prev-chunks directory not found ({prev_source}); starting fresh.")
                prev_source = None
        elif (out_dir / "chunks-manifest.json").is_file():
            prev_source = out_dir
        if prev_source is not None:
            prev_stage_root = Path(tempfile.mkdtemp(prefix="maivalley_prev_chunks_"))
            staged_prev_dir = _stage_previous_chunks(prev_source, prev_stage_root)

    staging: Optional[Path] = None
    try:
        # Keep the last good build available until export and validation succeed.
        out_dir.parent.mkdir(parents=True, exist_ok=True)
        staging = Path(tempfile.mkdtemp(prefix=".mv-export-", dir=out_dir.parent))
        export_html_path = staging / "index.html"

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

        raw_harbor = (
            args.harbor_url.strip()
            or os.environ.get("MAIVALLEY_HARBOR_URL", "").strip()
            or os.environ.get("HARBOR_WORKER_URL", "").strip()
        )
        harbor_url = _normalize_http_url(raw_harbor)
        free_wardrobe = args.free_wardrobe or _parse_bool_env(os.environ.get("MAIVALLEY_FREE_WARDROBE", ""))

        manifest, (max_file, max_bytes, total_bytes) = finalize_web_dist(
            staging,
            harbor_url=harbor_url,
            free_wardrobe=free_wardrobe,
            prev_chunks_dir=staged_prev_dir,
            retain_prev_chunks=retain_prev,
            precompress=not args.no_precompress,
            max_retained_chunks=max(0, int(args.max_retained_chunks)),
        )
        (staging / OUTPUT_MARKER).write_text("MaiValley Web v1\n", encoding="utf-8")
        if _validate_output(args.out_dir, cache_dir) != out_dir:
            raise ValueError("Output path changed during export")
        backup = Path(tempfile.mkdtemp(prefix=".mv-previous-", dir=out_dir.parent))
        previous = backup / "dist"
        if out_dir.exists():
            out_dir.rename(previous)
        try:
            staging.rename(out_dir)
        except OSError:
            if previous.exists():
                previous.rename(out_dir)
            raise
        shutil.rmtree(backup, ignore_errors=True)
    finally:
        if staging is not None and staging.exists():
            shutil.rmtree(staging, ignore_errors=True)
        if prev_stage_root is not None:
            shutil.rmtree(prev_stage_root, ignore_errors=True)

    retained_count = len(manifest.get("retainedParts", []))
    raw_chunked_total = sum(int(e.get("size", 0)) for e in manifest.get("files", {}).values())
    wire_chunked_total = sum(int(e.get("compressedBytes", e.get("size", 0))) for e in manifest.get("files", {}).values())
    print("\n[MaiValley Web Build] SUCCESS")
    print(f"  Output dir    : {out_dir}")
    print(f"  Precompress   : {'gzip-9 (.gzp)' if not args.no_precompress else 'disabled (.part identity)'}")
    print(f"  Total size    : {total_bytes / 1048576:.2f} MiB")
    if raw_chunked_total > 0:
        print(
            f"  Wire payload  : {wire_chunked_total / 1048576:.2f} MiB "
            f"(from {raw_chunked_total / 1048576:.2f} MiB raw)"
        )
    print(f"  Largest file  : {max_file} ({max_bytes / 1048576:.2f} MiB < 24.00 MiB hard cap)")
    print(f"  Chunked files : {len(manifest.get('files', {}))} ({', '.join(sorted(manifest.get('files', {}).keys())) or 'none'})")
    print(f"  Retained prev : {retained_count} chunk(s)")
    print(f"  Harbor URL    : {harbor_url or '(offline solo stroll unless ?harbor_url= passed)'}")
    print(f"  Free Wardrobe : {free_wardrobe}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
