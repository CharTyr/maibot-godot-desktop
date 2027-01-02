#!/usr/bin/env python3
"""MaiValley Standalone macOS (.app / .zip) Distribution Builder.

Zero external dependencies (Python 3 standard library only), mirroring
`tools/build_web_pages.py`:
  1. Locates local Godot 4.7.2 binary (`--godot-bin`, `GODOT_BIN`, `PATH`, or `/Applications/Godot.app`).
  2. Reuses locally installed Godot macOS export templates (`macos.zip` + `version.txt`) or fetches ONLY
     `templates/version.txt` and `templates/macos.zip` from Godot's official `.tpz` via HTTP 206 Range
     ZIP/ZIP64 Central Directory extraction into `.macos-build-cache/` (with full-stream fallback).
  3. Temporarily writes deterministic `godot/export_presets.cfg` with
     `include_filter="*.mid,*.fstep"` and `exclude_filter="tools/*,assets/fonts/fusion-pixel-12px-zh_hans.ttf"`, and restores/removes it in
     `finally` so the git working tree stays spotless.
  4. Exports the `.app` bundle, thins the universal (~162 MiB) Mach-O executable via
     `lipo -thin arm64` (default, ~79 MiB) or `lipo -thin x86_64`, or skips `lipo` for
     `--arch universal`, refreshes ad-hoc code signature on macOS, optionally archives `.zip`,
     and prints a before/after executable & `.app` bundle size comparison summary.
"""

from __future__ import annotations

import argparse
import contextlib
import hashlib
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
import zipfile
import zlib
from pathlib import Path
from typing import Any, Callable, Dict, Iterator, List, Optional, Sequence, Tuple

REPO_ROOT = Path(__file__).resolve().parents[1]
VALLEY_ROOT = REPO_ROOT
GODOT_PROJECT = VALLEY_ROOT / "godot"
DEFAULT_OUT_DIR = VALLEY_ROOT / "macos-dist"
DEFAULT_CACHE_DIR = REPO_ROOT / ".macos-build-cache"

DEFAULT_GODOT_VERSION = os.environ.get("GODOT_VERSION", "4.7.2-stable").strip() or "4.7.2-stable"
DEFAULT_CUSTOM_TEMPLATE_REPO = "Majowaveon/MaiValley"
CUSTOM_TEMPLATE_PROBE_TIMEOUT_S = 8.0
VALID_ARCHES: Tuple[str, ...] = ("arm64", "universal", "x86_64")
DEFAULT_ARCH = "arm64"
DEFAULT_APP_NAME = "MaiValley"
DEFAULT_BUNDLE_ID = "com.maivalley.game"
INCLUDE_FILTER = "*.mid,*.fstep"
EXCLUDE_FILTER = "tools/*,assets/fonts/fusion-pixel-12px-zh_hans.ttf"
MACOS_ALLOCATOR_ENV: Dict[str, str] = {
    "MallocNanoZone": "1",
    "MallocSpaceEfficient": "1",
}

USER_AGENT = "MaiValleyMacOSBuilder/1.0"
_SAFE_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 ._-]{0,63}$")
_VERSION_LINE_RE = re.compile(r'^config/version="([^"]+)"', re.MULTILINE)


def validate_arch(arch: str) -> str:
    norm = (arch or "").strip()
    if norm not in VALID_ARCHES:
        raise ValueError(f"Unsupported --arch '{arch}'. Expected one of: {', '.join(VALID_ARCHES)}")
    return norm


def validate_app_name(app_name: str) -> str:
    norm = (app_name or "").strip()
    if not norm or "/" in norm or "\\" in norm or ".." in norm or not _SAFE_NAME_RE.match(norm):
        raise ValueError(f"Invalid --app-name '{app_name}'. Must be a simple filename without path separators.")
    return norm


def validate_out_dir(out_dir: Path, *, repo_root: Path = REPO_ROOT) -> Path:
    resolved = out_dir.resolve()
    repo_resolved = repo_root.resolve()
    forbidden = {
        Path("/").resolve(),
        Path.home().resolve(),
        repo_resolved,
        (repo_resolved / "godot").resolve(),
    }
    if resolved in forbidden:
        raise ValueError(f"Refusing to use unsafe --out-dir: {resolved}")
    return resolved


def _template_version_dir(godot_version: str) -> str:
    """Convert release tag `4.7.2-stable` -> template dir `4.7.2.stable`."""
    if "-" in godot_version:
        head, tail = godot_version.split("-", 1)
        return f"{head}.{tail}"
    return godot_version


def _release_base_url(godot_version: str) -> str:
    return f"https://github.com/godotengine/godot/releases/download/{godot_version}"


def _cfg_escape(val: str) -> str:
    return val.replace("\\", "\\\\").replace('"', '\\"')


def _read_project_version(project_dir: Path = GODOT_PROJECT) -> Tuple[str, str]:
    """Reads `config/version` from `project.godot`, returning `(short_version, full_version)`."""
    proj_file = project_dir / "project.godot"
    raw = "1.0.0"
    if proj_file.is_file():
        txt = proj_file.read_text(encoding="utf-8", errors="replace")
        m = _VERSION_LINE_RE.search(txt)
        if m:
            raw = m.group(1).strip() or raw
    # macOS CFBundleShortVersionString prefers numeric dot-separated version if possible
    num_m = re.search(r"(\d+(?:\.\d+){0,2})", raw)
    short_ver = num_m.group(1) if num_m else "1.0.0"
    if "." not in short_ver:
        short_ver = f"{short_ver}.0"
    return short_ver, raw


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

        print(
            f"  [Templates] HTTP 206 Range active on TPZ ({total_size / 1048576:.1f} MiB total); "
            "reading ZIP Central Directory..."
        )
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
                raise RuntimeError(
                    f"CRC mismatch extracting {member_name}: got {actual_crc:#x}, expected {meta['crc']:#x}"
                )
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
    cache_dir.mkdir(parents=True, exist_ok=True)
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


def find_local_macos_template_dir(godot_version: str, cache_dir: Path) -> Optional[Path]:
    """Returns an existing directory containing `macos.zip` if already cached or installed locally."""
    tpl_ver = _template_version_dir(godot_version)
    cached_dir = cache_dir / "templates" / tpl_ver
    if (cached_dir / "macos.zip").is_file():
        return cached_dir
    for native_dir in _native_godot_template_dirs(tpl_ver):
        if (native_dir / "macos.zip").is_file():
            return native_dir
    return None


def _parse_bool_env(raw: str) -> bool:
    return raw.strip().lower() in ("1", "true", "yes", "on")


def resolve_custom_macos_template_urls(
    godot_version: str,
    arch: str = DEFAULT_ARCH,
    *,
    custom_template_url: str = "",
    custom_template_repo: str = "",
    local_template: Optional[Path] = None,
    official_template_only: bool = False,
) -> List[str]:
    """Resolves ordered candidate URLs for slim custom macOS templates, or `[]` when disabled."""
    norm_arch = validate_arch(arch)
    if official_template_only or _parse_bool_env(os.environ.get("MAIVALLEY_OFFICIAL_TEMPLATE_ONLY", "")):
        return []
    for cand in (
        custom_template_url.strip(),
        os.environ.get("MAIVALLEY_CUSTOM_MACOS_TEMPLATE_URL", "").strip(),
        os.environ.get("MAIVALLEY_CUSTOM_TEMPLATE_URL", "").strip(),
    ):
        if cand:
            return [cand]
    override = custom_template_repo.strip() or os.environ.get("MAIVALLEY_CUSTOM_TEMPLATE_REPO", "").strip()
    if not override and local_template is not None and local_template.is_file():
        return [local_template.resolve().as_uri()]
    repo = (override or DEFAULT_CUSTOM_TEMPLATE_REPO).strip("/")
    if not repo:
        return []
    base = f"https://github.com/{repo}/releases/download/godot-templates-{godot_version}"
    return [
        f"{base}/macos_{norm_arch}_release.zip",
        f"{base}/macos.zip",
    ]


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
        return False, f"HTTP {exc.code}"
    except urllib.error.URLError as exc:
        return False, f"{exc.reason}"
    except TimeoutError:
        return False, f"timeout after {probe_timeout:.0f}s"
    except Exception as exc:
        return False, str(exc)
    finally:
        tmp_path.unlink(missing_ok=True)


def ensure_macos_templates(
    godot_version: str,
    cache_dir: Path,
    *,
    arch: str = DEFAULT_ARCH,
    custom_template_url: str = "",
    custom_template_repo: str = "",
    official_template_only: bool = False,
    for_debug: bool = False,
    probe_timeout: float = CUSTOM_TEMPLATE_PROBE_TIMEOUT_S,
    urlopen_fn: Optional[Callable[..., Any]] = None,
) -> Path:
    """Ensures macOS export templates exist in cache, preferring slim custom template with official fallback."""
    tpl_ver = _template_version_dir(godot_version)

    if not for_debug:
        cand_urls = resolve_custom_macos_template_urls(
            godot_version,
            arch=arch,
            custom_template_url=custom_template_url,
            custom_template_repo=custom_template_repo,
            local_template=cache_dir / "local" / tpl_ver / f"macos_{arch}_release.zip",
            official_template_only=official_template_only,
        )
        if cand_urls:
            last_reason = "no candidate URL succeeded"
            for cand_url in cand_urls:
                url_tag = hashlib.sha256(cand_url.encode("utf-8")).hexdigest()[:12]
                custom_dir = cache_dir / "custom_templates" / tpl_ver / url_tag
                custom_zip = custom_dir / "macos.zip"
                if urllib.parse.urlsplit(cand_url).scheme != "file" and _is_valid_zip_file(custom_zip):
                    ver_file = custom_dir / "version.txt"
                    if not ver_file.is_file():
                        ver_file.write_text(f"{tpl_ver}\n", encoding="utf-8")
                    print(
                        f"  [Template] Using cached custom macOS template "
                        f"({custom_zip.stat().st_size / 1048576:.2f} MiB) from {cand_url}"
                    )
                    return custom_dir
                ok_custom, reason = _download_custom_template_zip(
                    cand_url,
                    custom_zip,
                    probe_timeout=probe_timeout,
                    urlopen_fn=urlopen_fn,
                )
                if ok_custom:
                    ver_file = custom_dir / "version.txt"
                    ver_file.write_text(f"{tpl_ver}\n", encoding="utf-8")
                    print(
                        f"  [Template] Downloaded custom macOS template "
                        f"({custom_zip.stat().st_size / 1048576:.2f} MiB) from {cand_url}"
                    )
                    return custom_dir
                last_reason = f"{cand_url}: {reason}"
            print(
                f"[Template] Custom template unavailable ({last_reason}), "
                f"falling back to official Godot {godot_version} template"
            )

    tpl_dir = cache_dir / "templates" / tpl_ver
    tpl_dir.mkdir(parents=True, exist_ok=True)

    required_files = ["version.txt", "macos.zip"]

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
        print(f"  [Templates] Using cached macOS export template in {tpl_dir}")
        return tpl_dir

    tpz_url = f"{_release_base_url(godot_version)}/Godot_v{godot_version}_export_templates.tpz"
    ok = _extract_tpz_members_via_range(tpz_url, missing)
    if not ok:
        _extract_tpz_members_fallback_full(tpz_url, missing, cache_dir)

    for fname in required_files:
        p = tpl_dir / fname
        if not p.is_file() or p.stat().st_size <= 0:
            raise RuntimeError(f"macOS export template missing after download: {p}")
    return tpl_dir


def resolve_godot_bin(explicit_bin: str = "") -> str:
    """Locates local Godot binary."""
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

    raise FileNotFoundError(
        "Could not find Godot binary. Install Godot 4.7.2 to /Applications/Godot.app or pass --godot-bin / GODOT_BIN."
    )


def _build_macos_export_presets_cfg(
    export_app_path: Path,
    template_zip: Path,
    *,
    bundle_id: str = DEFAULT_BUNDLE_ID,
    short_version: str = "1.0.0",
    app_version: str = "1.0.0",
) -> str:
    """Builds a deterministic Godot 4.7 macOS `export_presets.cfg` with `*.mid,*.fstep` included."""
    tpl_p = _cfg_escape(str(template_zip.resolve()))
    out_p = _cfg_escape(str(export_app_path.resolve()))
    bid = _cfg_escape(bundle_id)
    sver = _cfg_escape(short_version)
    aver = _cfg_escape(app_version)
    return f"""[preset.0]

name="macOS"
platform="macOS"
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

custom_template/debug="{tpl_p}"
custom_template/release="{tpl_p}"
binary_format/architecture="universal"
debug/export_console_wrapper=0
application/bundle_identifier="{bid}"
application/short_version="{sver}"
application/version="{aver}"
application/copyright=""
application/export_angle=0
display/high_res=true
codesign/codesign=0
notarization/notarization=0
"""


@contextlib.contextmanager
def temporary_export_presets(project_dir: Path, cfg_content: str) -> Iterator[Path]:
    """Writes `export_presets.cfg` temporarily and restores or deletes it on exit."""
    presets_path = project_dir / "export_presets.cfg"
    prior_bytes: Optional[bytes] = presets_path.read_bytes() if presets_path.is_file() else None
    try:
        presets_path.write_text(cfg_content, encoding="utf-8")
        yield presets_path
    finally:
        if prior_bytes is not None:
            presets_path.write_bytes(prior_bytes)
        elif presets_path.exists():
            presets_path.unlink(missing_ok=True)


def _prepare_isolated_export_env(tpl_dir: Path, tpl_ver: str, iso_root: Path) -> Dict[str, str]:
    home_dir = iso_root / "home"
    xdg_data = iso_root / "xdg_data"
    xdg_cfg = iso_root / "xdg_config"
    xdg_cache = iso_root / "xdg_cache"
    for d in (home_dir, xdg_data, xdg_cfg, xdg_cache):
        d.mkdir(parents=True, exist_ok=True)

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


def build_lipo_thin_cmd(
    binary_path: Path,
    arch: str,
    output_path: Path,
    *,
    lipo_bin: str = "lipo",
) -> Optional[List[str]]:
    """Constructs the `lipo -thin <arch>` command, or returns `None` when `arch == 'universal'`."""
    norm_arch = validate_arch(arch)
    if norm_arch == "universal":
        return None
    return [lipo_bin, "-thin", norm_arch, str(binary_path), "-output", str(output_path)]


def _dir_size_bytes(root: Path) -> int:
    total = 0
    for p in root.rglob("*"):
        if p.is_file() and not p.is_symlink():
            total += p.stat().st_size
    return total


def _find_app_executables(app_path: Path) -> List[Path]:
    macos_dir = app_path / "Contents" / "MacOS"
    if not macos_dir.is_dir():
        raise FileNotFoundError(f"Missing Contents/MacOS directory in app bundle: {app_path}")
    execs = sorted(p for p in macos_dir.iterdir() if p.is_file() and not p.is_symlink())
    if not execs:
        raise FileNotFoundError(f"No executable found under {macos_dir}")
    return execs


def thin_app_bundle(
    app_path: Path,
    arch: str,
    *,
    lipo_bin: str = "lipo",
    run_cmd: Callable[..., Any] = subprocess.run,
) -> Dict[str, Any]:
    """Thins universal Mach-O executable(s) inside `app_path` with `lipo -thin`, or skips for `universal`."""
    norm_arch = validate_arch(arch)
    execs = _find_app_executables(app_path)
    app_bytes_before = _dir_size_bytes(app_path)
    exec_bytes_before = sum(p.stat().st_size for p in execs)

    if norm_arch == "universal":
        return {
            "arch": norm_arch,
            "lipo_skipped": True,
            "executables": [p.name for p in execs],
            "exec_bytes_before": exec_bytes_before,
            "exec_bytes_after": exec_bytes_before,
            "app_bytes_before": app_bytes_before,
            "app_bytes_after": app_bytes_before,
        }

    any_thinned = False
    for exe_path in execs:
        tmp_path = exe_path.with_name(f".{exe_path.name}.thin.{norm_arch}.tmp")
        cmd = build_lipo_thin_cmd(exe_path, norm_arch, tmp_path, lipo_bin=lipo_bin)
        assert cmd is not None
        try:
            res = run_cmd(cmd, capture_output=True, text=True, timeout=120)
            if res.returncode != 0 or not tmp_path.is_file():
                combined_err = f"{res.stdout}\n{res.stderr}".lower()
                if "must be a fat file" in combined_err:
                    arch_res = run_cmd([lipo_bin, "-archs", str(exe_path)], capture_output=True, text=True, timeout=30)
                    if arch_res.returncode == 0 and arch_res.stdout.strip().split() == [norm_arch]:
                        print(f"  [Lipo] {exe_path.name} is already single-arch {norm_arch}; skipping thinning.")
                        continue
                raise RuntimeError(
                    f"lipo failed for {exe_path} (rc={res.returncode}):\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
                )
            shutil.copymode(exe_path, tmp_path)
            os.replace(tmp_path, exe_path)
            any_thinned = True
        finally:
            if tmp_path.exists():
                tmp_path.unlink(missing_ok=True)

    exec_bytes_after = sum(p.stat().st_size for p in execs)
    app_bytes_after = _dir_size_bytes(app_path)
    return {
        "arch": norm_arch,
        "lipo_skipped": not any_thinned,
        "executables": [p.name for p in execs],
        "exec_bytes_before": exec_bytes_before,
        "exec_bytes_after": exec_bytes_after,
        "app_bytes_before": app_bytes_before,
        "app_bytes_after": app_bytes_after,
    }


def configure_macos_allocator_plist(app_path: Path) -> bool:
    """Injects space-efficient libmalloc `LSEnvironment` keys into `Contents/Info.plist`.

    Pairing `MallocNanoZone=1` with `MallocSpaceEfficient=1` preserves NanoZone fast-path
    frame times while returning fragmented Small/Large heap pages to macOS immediately
    (cutting cold/hot `phys_footprint` by ~120–230 MB with 0 ms panning regression).
    """
    plist_path = app_path / "Contents" / "Info.plist"
    if not plist_path.is_file():
        return False
    with plist_path.open("rb") as f:
        data = plistlib.load(f)
    if not isinstance(data, dict):
        return False
    ls_env = data.get("LSEnvironment")
    if not isinstance(ls_env, dict):
        ls_env = {}
    else:
        ls_env = dict(ls_env)
    ls_env.update(MACOS_ALLOCATOR_ENV)
    data["LSEnvironment"] = ls_env
    with plist_path.open("wb") as f:
        plistlib.dump(data, f, fmt=plistlib.FMT_XML, sort_keys=True)
    return True


def ad_hoc_codesign_app(
    app_path: Path,
    *,
    codesign_bin: str = "codesign",
    run_cmd: Callable[..., Any] = subprocess.run,
) -> bool:
    """Applies an ad-hoc code signature so thinned Apple Silicon binaries launch cleanly."""
    if not shutil.which(codesign_bin):
        return False
    res = run_cmd(
        [codesign_bin, "--force", "--deep", "--sign", "-", str(app_path)],
        capture_output=True,
        text=True,
        timeout=120,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"codesign failed for {app_path} (rc={res.returncode}):\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
        )
    return True


def package_app_zip(
    app_path: Path,
    zip_path: Path,
    *,
    ditto_bin: str = "ditto",
    run_cmd: Callable[..., Any] = subprocess.run,
) -> Path:
    """Packages `<App>.app` into a distributable `.zip` preserving macOS bundle metadata."""
    if zip_path.exists():
        zip_path.unlink()
    if shutil.which(ditto_bin):
        res = run_cmd(
            [ditto_bin, "-c", "-k", "--sequesterRsrc", "--keepParent", str(app_path), str(zip_path)],
            capture_output=True,
            text=True,
            timeout=300,
        )
        if res.returncode != 0 or not zip_path.is_file():
            raise RuntimeError(
                f"ditto zip failed (rc={res.returncode}):\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
            )
        return zip_path

    # Pure-Python fallback when `ditto` is unavailable
    base_dir = app_path.parent
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for p in sorted(app_path.rglob("*")):
            if p.is_file():
                zf.write(p, p.relative_to(base_dir).as_posix())
    return zip_path


def _fmt_mib(num_bytes: int) -> str:
    return f"{num_bytes / 1048576:.2f} MiB"


def format_size_summary(summary: Dict[str, Any], zip_bytes: Optional[int] = None) -> str:
    exec_before = int(summary["exec_bytes_before"])
    exec_after = int(summary["exec_bytes_after"])
    app_before = int(summary["app_bytes_before"])
    app_after = int(summary["app_bytes_after"])
    exec_saved = exec_before - exec_after
    app_saved = app_before - app_after
    exec_pct = (exec_saved / exec_before * 100.0) if exec_before > 0 else 0.0
    app_pct = (app_saved / app_before * 100.0) if app_before > 0 else 0.0
    lines = [
        f"  Target arch   : {summary['arch']}" + (" (lipo skipped)" if summary.get("lipo_skipped") else " (lipo -thin)"),
        f"  Executable    : {_fmt_mib(exec_before)} -> {_fmt_mib(exec_after)} (saved {_fmt_mib(exec_saved)}, {exec_pct:.1f}%)",
        f"  App bundle    : {_fmt_mib(app_before)} -> {_fmt_mib(app_after)} (saved {_fmt_mib(app_saved)}, {app_pct:.1f}%)",
    ]
    if zip_bytes is not None:
        lines.append(f"  Zip archive   : {_fmt_mib(zip_bytes)}")
    return "\n".join(lines)


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Build standalone MaiValley macOS .app (and optional .zip) with arm64/x86_64 lipo thinning."
    )
    parser.add_argument(
        "--arch",
        type=str,
        default=DEFAULT_ARCH,
        choices=VALID_ARCHES,
        help="Target macOS architecture: arm64 (default, ~79 MiB thinned), universal (~162 MiB), or x86_64",
    )
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=DEFAULT_OUT_DIR,
        help="Output directory (default: macos-dist)",
    )
    parser.add_argument(
        "--cache-dir",
        type=Path,
        default=DEFAULT_CACHE_DIR,
        help="Template cache directory (default: .macos-build-cache)",
    )
    parser.add_argument(
        "--godot-bin",
        type=str,
        default="",
        help="Explicit path to Godot 4.7.2 binary",
    )
    parser.add_argument(
        "--godot-version",
        type=str,
        default=DEFAULT_GODOT_VERSION,
        help=f"Godot release tag (default: {DEFAULT_GODOT_VERSION})",
    )
    parser.add_argument(
        "--custom-template-url",
        type=str,
        default="",
        help="Direct URL to a slim custom macOS template zip (overrides MAIVALLEY_CUSTOM_MACOS_TEMPLATE_URL)",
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
        "--app-name",
        type=str,
        default=DEFAULT_APP_NAME,
        help=f"macOS app bundle name without .app suffix (default: {DEFAULT_APP_NAME})",
    )
    parser.add_argument(
        "--bundle-id",
        type=str,
        default=DEFAULT_BUNDLE_ID,
        help=f"macOS CFBundleIdentifier (default: {DEFAULT_BUNDLE_ID})",
    )
    parser.add_argument(
        "--debug",
        action="store_true",
        help="Use --export-debug instead of --export-release",
    )
    parser.add_argument(
        "--no-zip",
        action="store_true",
        help="Skip creating the distributable .zip archive next to the .app bundle",
    )
    parser.add_argument(
        "--no-codesign",
        action="store_true",
        help="Skip ad-hoc codesign after lipo thinning",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Validate configuration and print the planned export/lipo steps without modifying files",
    )
    return parser


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)

    arch = validate_arch(args.arch)
    app_name = validate_app_name(args.app_name)
    out_dir = validate_out_dir(args.out_dir)
    cache_dir = args.cache_dir.resolve()
    tpl_ver = _template_version_dir(args.godot_version)
    short_ver, full_ver = _read_project_version(GODOT_PROJECT)

    app_path = out_dir / f"{app_name}.app"
    zip_path = out_dir / f"{app_name}-macos-{arch}.zip"
    export_flag = "--export-debug" if args.debug else "--export-release"

    if args.dry_run:
        local_tpl_dir = find_local_macos_template_dir(args.godot_version, cache_dir)
        tpl_zip_preview = (
            (local_tpl_dir / "macos.zip")
            if local_tpl_dir is not None
            else (cache_dir / "templates" / tpl_ver / "macos.zip")
        )
        cfg_preview = _build_macos_export_presets_cfg(
            app_path,
            tpl_zip_preview,
            bundle_id=args.bundle_id,
            short_version=short_ver,
            app_version=full_ver,
        )
        sample_exec = app_path / "Contents" / "MacOS" / app_name
        lipo_cmd = build_lipo_thin_cmd(sample_exec, arch, sample_exec.with_name(f".{app_name}.thin.{arch}.tmp"))
        custom_urls = resolve_custom_macos_template_urls(
            args.godot_version,
            arch=arch,
            custom_template_url=args.custom_template_url,
            custom_template_repo=args.custom_template_repo,
            official_template_only=args.official_template_only,
        )
        print("[MaiValley macOS Build] DRY RUN")
        print(f"  Godot version : {args.godot_version} (templates/{tpl_ver})")
        print(f"  Project ver   : {full_ver} (short={short_ver})")
        print(f"  Target arch   : {arch}")
        print(f"  App output    : {app_path}")
        print(f"  Zip output    : {'(disabled by --no-zip)' if args.no_zip else zip_path}")
        print(
            f"  Custom probes : {', '.join(custom_urls) if (custom_urls and not args.debug) else '(disabled; official template only)'}"
        )
        print(f"  Template zip  : {tpl_zip_preview} ({'cached/local' if local_tpl_dir else 'will Range-fetch from TPZ'})")
        print(f"  Export flag   : {export_flag}")
        print(f"  Include filter: {INCLUDE_FILTER}")
        print(f"  Exclude filter: {EXCLUDE_FILTER}")
        print(f"  Lipo step     : {' '.join(lipo_cmd) if lipo_cmd else '(skipped for universal)'}")
        print(f"  Presets bytes : {len(cfg_preview.encode('utf-8'))} B (temporary; never committed)")
        return 0

    godot_bin = resolve_godot_bin(args.godot_bin)
    ver_res = subprocess.run([godot_bin, "--version"], capture_output=True, text=True, timeout=30)
    print(f"[MaiValley macOS Build] Godot: {godot_bin} ({ver_res.stdout.strip()})")

    tpl_dir = ensure_macos_templates(
        args.godot_version,
        cache_dir,
        arch=arch,
        custom_template_url=args.custom_template_url,
        custom_template_repo=args.custom_template_repo,
        official_template_only=args.official_template_only,
        for_debug=args.debug,
    )
    out_dir.mkdir(parents=True, exist_ok=True)
    if app_path.exists():
        shutil.rmtree(app_path)

    presets_cfg = _build_macos_export_presets_cfg(
        app_path,
        tpl_dir / "macos.zip",
        bundle_id=args.bundle_id,
        short_version=short_ver,
        app_version=full_ver,
    )

    iso_root = Path(tempfile.mkdtemp(prefix="maivalley_macos_export_"))
    try:
        iso_env = _prepare_isolated_export_env(tpl_dir, tpl_ver, iso_root)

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

        with temporary_export_presets(GODOT_PROJECT, presets_cfg):
            print(f"  [Export] Running Godot {export_flag} 'macOS' -> {app_path} ...")
            exp_cmd = [
                godot_bin,
                "--headless",
                "--audio-driver",
                "Dummy",
                "--path",
                str(GODOT_PROJECT),
                export_flag,
                "macOS",
                str(app_path),
            ]
            exp_r = subprocess.run(exp_cmd, env=iso_env, capture_output=True, text=True, timeout=600)
            if exp_r.returncode != 0 or not app_path.is_dir():
                raise RuntimeError(
                    f"Godot macOS export failed (rc={exp_r.returncode}):\nSTDOUT:\n{exp_r.stdout}\nSTDERR:\n{exp_r.stderr}"
                )
    finally:
        shutil.rmtree(iso_root, ignore_errors=True)

    summary = thin_app_bundle(app_path, arch)
    if configure_macos_allocator_plist(app_path):
        print("  [Plist] Configured LSEnvironment (MallocNanoZone=1, MallocSpaceEfficient=1)")
    if not args.no_codesign and sys.platform == "darwin":
        if ad_hoc_codesign_app(app_path):
            print(f"  [Sign] Applied ad-hoc signature to {app_path.name}")

    zip_bytes: Optional[int] = None
    if not args.no_zip:
        package_app_zip(app_path, zip_path)
        zip_bytes = zip_path.stat().st_size

    print("\n[MaiValley macOS Build] SUCCESS")
    print(f"  App bundle    : {app_path}")
    if zip_bytes is not None:
        print(f"  Zip archive   : {zip_path}")
    print(format_size_summary(summary, zip_bytes=zip_bytes))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
