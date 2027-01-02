#!/usr/bin/env python3
"""Dual-Renderer Visual QA Probe & Analyzer for MaiValley (Forward+ vs gl_compatibility).

Follows MaiValley's Tier-2 visual verification rules:
  - Windowed graphical captures only (NEVER --headless, which returns blank textures).
  - Isolated TMP_HOME (HOME, XDG_*, APPDATA, LOCALAPPDATA) cleaned up automatically.
  - Strict child process lifecycle management (process group kill on timeout/interrupt;
    never kills unrelated user Godot processes).
  - Deterministic seed & UTC presets:
      * noon  : --isle-sim-utc=1798257600 (2026-12-26 12:00 UTC+8), |dLuma| <= 3.0
      * night : --isle-sim-utc=1798290000 (2026-12-26 21:00 UTC+8), |dLuma| <= 6.0
  - Hard assertions per scene:
      * pure_black_px == 0 on both renderers (via lint_valley_contracts.count_opaque_pure_black)
      * non-blank check: luma_std > min_luma_std AND luma_mean > min_luma_mean
      * |dLuma| <= scene threshold
      * clip250_pct <= max_clip250_pct (default 0.5%)
      * SCRIPT ERROR == 0 and PARSE ERROR == 0 in Godot logs
  - Produces qa_report.json + self-contained qa_report.html (+ qa_contact_sheet.png when Pillow exists).
  - Supports --analyze-dir <dir> and --dry-run for deterministic offline unit testing.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import html
import json
import math
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from typing import Any, Dict, List, Optional, Sequence, Tuple

_TOOLS_DIR = Path(__file__).resolve().parent
_REPO_ROOT = _TOOLS_DIR.parent
if str(_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOLS_DIR))

from lint_valley_contracts import RgbaBuffer, count_opaque_pure_black, load_rgba_png  # noqa: E402

try:
    from PIL import Image as _PILImage  # type: ignore
    from PIL import ImageDraw as _PILImageDraw  # type: ignore
except ImportError:
    _PILImage = None
    _PILImageDraw = None


RENDERERS: Tuple[str, str] = ("forward_plus", "gl_compatibility")
DEFAULT_SEED = 20261223
DEFAULT_RESOLUTION = "1320x828"
DEFAULT_MAX_CLIP250_PCT = 0.5
DEFAULT_MIN_LUMA_STD = 5.0
DEFAULT_MIN_LUMA_MEAN = 5.0
DEFAULT_TIMEOUT_SEC = 90

SCENE_PRESETS: Dict[str, Dict[str, Any]] = {
    "noon": {
        "utc": 1798257600,  # 2026-12-26 12:00:00 UTC+8
        "max_delta_luma": 3.0,
        "label": "Midday Outdoor (12:00 UTC+8)",
    },
    "night": {
        "utc": 1798290000,  # 2026-12-26 21:00:00 UTC+8
        "max_delta_luma": 6.0,
        "label": "Night Lighting (21:00 UTC+8)",
    },
}

_SCRIPT_ERROR_RE = re.compile(r"\bSCRIPT ERROR\b")
_PARSE_ERROR_RE = re.compile(r"\bPARSE ERROR\b")


def parse_resolution(raw: str) -> Tuple[int, int]:
    parts = raw.strip().lower().split("x")
    if len(parts) != 2:
        raise ValueError(f"Invalid resolution '{raw}' (expected WxH, e.g. 1320x828)")
    try:
        w, h = int(parts[0]), int(parts[1])
    except ValueError as exc:
        raise ValueError(f"Invalid resolution '{raw}' (expected integer WxH)") from exc
    if w < 64 or h < 64:
        raise ValueError(f"Resolution too small: {w}x{h} (minimum 64x64)")
    return w, h


def parse_scenes(raw: str) -> List[str]:
    scenes: List[str] = []
    seen = set()
    for part in raw.split(","):
        name = part.strip().lower()
        if not name:
            continue
        if name not in SCENE_PRESETS:
            known = ", ".join(sorted(SCENE_PRESETS.keys()))
            raise ValueError(f"Unknown scene '{name}' (supported: {known})")
        if name not in seen:
            scenes.append(name)
            seen.add(name)
    if not scenes:
        raise ValueError("At least one scene must be specified.")
    return scenes


def resolve_godot_bin(explicit: Optional[str] = None) -> str:
    if explicit:
        p = Path(explicit)
        if p.is_file() and os.access(str(p), os.X_OK):
            return str(p)
        found = shutil.which(explicit)
        if found:
            return found
        raise FileNotFoundError(f"Specified Godot binary not found or not executable: {explicit}")
    env_bin = os.environ.get("GODOT_BIN", "").strip()
    if env_bin:
        return resolve_godot_bin(env_bin)
    for cand in ("godot", "godot4", "/Applications/Godot.app/Contents/MacOS/Godot"):
        found = shutil.which(cand)
        if found:
            return found
        if os.path.isfile(cand) and os.access(cand, os.X_OK):
            return cand
    raise FileNotFoundError("Godot binary not found. Pass --godot-bin or set GODOT_BIN.")


def build_isolated_env(iso_home: Path) -> Dict[str, str]:
    env = dict(os.environ)
    env.pop("MAIVALLEY_RELAY_TOKEN", None)
    for sub in ("data", "cfg", "cache", "appdata", "localappdata"):
        (iso_home / sub).mkdir(parents=True, exist_ok=True)
    env["HOME"] = str(iso_home)
    env["XDG_DATA_HOME"] = str(iso_home / "data")
    env["XDG_CONFIG_HOME"] = str(iso_home / "cfg")
    env["XDG_CACHE_HOME"] = str(iso_home / "cache")
    env["APPDATA"] = str(iso_home / "appdata")
    env["LOCALAPPDATA"] = str(iso_home / "localappdata")
    if sys.platform.startswith("linux") and not env.get("XDG_RUNTIME_DIR"):
        xdg_run = iso_home / "xdg_run"
        xdg_run.mkdir(parents=True, exist_ok=True)
        os.chmod(xdg_run, 0o700)
        env["XDG_RUNTIME_DIR"] = str(xdg_run)
    return env


def ensure_godot_class_cache(godot_bin: str, godot_project_dir: Path, env: Dict[str, str], timeout_sec: int = 180) -> None:
    """Auto-bootstrap godot/.godot/global_script_class_cache.cfg on fresh clones/worktrees."""
    cache_cfg = godot_project_dir / ".godot" / "global_script_class_cache.cfg"
    if cache_cfg.is_file() and cache_cfg.stat().st_size > 0:
        return
    print("-> Bootstrapping missing godot/.godot/global_script_class_cache.cfg via --import --quit...")
    cmd = [
        godot_bin,
        "--headless",
        "--audio-driver",
        "Dummy",
        "--path",
        str(godot_project_dir),
        "--import",
        "--quit",
    ]
    subprocess.run(
        cmd,
        env=env,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        timeout=timeout_sec,
        check=False,
    )


def build_godot_command(
    godot_bin: str,
    godot_project_dir: Path,
    renderer: str,
    scene: str,
    utc_sec: int,
    seed: int,
    resolution: str,
    out_dir: Path,
) -> List[str]:
    return [
        godot_bin,
        "--rendering-method",
        renderer,
        "--audio-driver",
        "Dummy",
        "--windowed",
        "--resolution",
        resolution,
        "--path",
        str(godot_project_dir),
        "-s",
        "tools/isle_qa_visual_probe.gd",
        "--",
        "--volatile-world",
        "--isle-skip-onboarding",
        "--no-resident-gateway",
        "--harbor-offline",
        f"--isle-seed={seed}",
        f"--isle-sim-utc={utc_sec}",
        f"--qa-scene={scene}",
        f"--qa-resolution={resolution}",
        f"--out-dir={out_dir}",
    ]


def terminate_process_group(proc: subprocess.Popen[str], grace_sec: float = 5.0) -> None:
    """Strictly terminate a child process (and its own group) launched by this tool."""
    if proc.poll() is not None:
        return
    try:
        if os.name == "posix":
            os.killpg(os.getpgid(proc.pid), signal.SIGTERM)
        else:
            proc.terminate()
    except OSError:
        pass
    try:
        proc.wait(timeout=grace_sec)
        return
    except subprocess.TimeoutExpired:
        pass
    try:
        if os.name == "posix":
            os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
        else:
            proc.kill()
    except OSError:
        pass
    try:
        proc.wait(timeout=5.0)
    except subprocess.TimeoutExpired:
        pass


def run_godot_capture(
    cmd: Sequence[str],
    env: Dict[str, str],
    log_path: Path,
    timeout_sec: int,
) -> int:
    log_path.parent.mkdir(parents=True, exist_ok=True)
    proc: Optional[subprocess.Popen[str]] = None
    with log_path.open("w", encoding="utf-8", errors="replace") as log_fh:
        try:
            proc = subprocess.Popen(
                list(cmd),
                env=env,
                stdout=log_fh,
                stderr=subprocess.STDOUT,
                text=True,
                start_new_session=(os.name == "posix"),
            )
            return int(proc.wait(timeout=timeout_sec))
        except subprocess.TimeoutExpired:
            log_fh.write(f"\n[QA_TIMEOUT] Killed after {timeout_sec}s\n")
            if proc is not None:
                terminate_process_group(proc)
            return 124
        except KeyboardInterrupt:
            log_fh.write("\n[QA_INTERRUPTED] Terminated by user\n")
            if proc is not None:
                terminate_process_group(proc)
            raise


def scan_log_errors(log_text: str) -> Dict[str, Any]:
    script_lines: List[str] = []
    parse_lines: List[str] = []
    for raw_line in log_text.splitlines():
        if _SCRIPT_ERROR_RE.search(raw_line):
            script_lines.append(raw_line.strip())
        if _PARSE_ERROR_RE.search(raw_line):
            parse_lines.append(raw_line.strip())
    return {
        "script_errors": len(script_lines),
        "parse_errors": len(parse_lines),
        "snippets": (script_lines + parse_lines)[:10],
    }


def analyze_image_metrics(buf: RgbaBuffer) -> Dict[str, Any]:
    w, h = buf.width, buf.height
    total_px = w * h
    if total_px <= 0:
        raise ValueError("Image has zero pixels.")

    pure_black_px = int(count_opaque_pure_black(buf))

    if buf.arr is not None:
        rgb = buf.arr[:, :, :3].astype(float)
        luma = 0.2126 * rgb[:, :, 0] + 0.7152 * rgb[:, :, 1] + 0.0722 * rgb[:, :, 2]
        luma_mean = float(luma.mean())
        luma_std = float(luma.std())
        clip_mask = (buf.arr[:, :, 0] >= 250) & (buf.arr[:, :, 1] >= 250) & (buf.arr[:, :, 2] >= 250)
        clip250_px = int(clip_mask.sum())
    else:
        raw = buf.raw
        # Fast stdlib calculation over RGBA8 bytes without extra dependencies.
        luma_sum = 0.0
        luma_sq_sum = 0.0
        clip250_px = 0
        for r, g, b in zip(raw[0::4], raw[1::4], raw[2::4]):
            y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            luma_sum += y
            luma_sq_sum += y * y
            if r >= 250 and g >= 250 and b >= 250:
                clip250_px += 1
        luma_mean = luma_sum / total_px
        variance = max(0.0, (luma_sq_sum / total_px) - (luma_mean * luma_mean))
        luma_std = math.sqrt(variance)

    clip250_pct = (clip250_px / total_px) * 100.0
    return {
        "width": w,
        "height": h,
        "pixel_count": total_px,
        "pure_black_px": pure_black_px,
        "luma_mean": round(luma_mean, 4),
        "luma_std": round(luma_std, 4),
        "clip250_px": clip250_px,
        "clip250_pct": round(clip250_pct, 4),
    }


def compute_mae_rgb(a: RgbaBuffer, b: RgbaBuffer) -> Optional[float]:
    if a.width != b.width or a.height != b.height:
        return None
    total_px = a.width * a.height
    if total_px <= 0:
        return None
    if a.arr is not None and b.arr is not None:
        diff = a.arr[:, :, :3].astype(float) - b.arr[:, :, :3].astype(float)
        return round(float(abs(diff).mean()), 4)
    ra, rb = a.raw, b.raw
    total_abs = 0
    for ch in (0, 1, 2):
        total_abs += sum(abs(x - y) for x, y in zip(ra[ch::4], rb[ch::4]))
    return round(total_abs / (total_px * 3.0), 4)


def _find_log_for(root_dir: Path, renderer: str, scene: str) -> Optional[Path]:
    candidates = [
        root_dir / renderer / f"{scene}.log",
        root_dir / f"{renderer}_{scene}.log",
        root_dir / renderer / "godot.log",
    ]
    for c in candidates:
        if c.is_file():
            return c
    return None


def analyze_directory(
    out_dir: Path,
    scenes: Sequence[str],
    *,
    max_clip250_pct: float = DEFAULT_MAX_CLIP250_PCT,
    min_luma_std: float = DEFAULT_MIN_LUMA_STD,
    min_luma_mean: float = DEFAULT_MIN_LUMA_MEAN,
    exit_codes: Optional[Dict[str, int]] = None,
) -> Dict[str, Any]:
    """Analyze paired forward_plus/gl_compatibility PNGs and optional logs in out_dir."""
    scene_results: List[Dict[str, Any]] = []
    all_failures: List[str] = []
    all_warnings: List[str] = []

    for scene in scenes:
        preset = SCENE_PRESETS[scene]
        max_dl = float(preset["max_delta_luma"])
        entry: Dict[str, Any] = {
            "scene": scene,
            "label": preset["label"],
            "utc": preset["utc"],
            "max_delta_luma": max_dl,
            "renderers": {},
            "log_errors": {},
            "delta_luma": None,
            "mae_rgb": None,
            "passed": True,
            "failures": [],
            "warnings": [],
        }

        buffers: Dict[str, RgbaBuffer] = {}
        for renderer in RENDERERS:
            img_path = out_dir / renderer / f"{scene}.png"
            rc_key = f"{renderer}:{scene}"
            rc = exit_codes.get(rc_key) if exit_codes else None
            if rc is not None and rc != 0:
                entry["failures"].append(f"{renderer} process exited with rc={rc}")

            log_path = _find_log_for(out_dir, renderer, scene)
            if log_path is not None:
                log_text = log_path.read_text(encoding="utf-8", errors="replace")
                log_stats = scan_log_errors(log_text)
                log_stats["log_file"] = str(log_path.relative_to(out_dir))
                entry["log_errors"][renderer] = log_stats
                if log_stats["script_errors"] > 0:
                    entry["failures"].append(
                        f"{renderer} log has {log_stats['script_errors']} SCRIPT ERROR(s)"
                    )
                if log_stats["parse_errors"] > 0:
                    entry["failures"].append(
                        f"{renderer} log has {log_stats['parse_errors']} PARSE ERROR(s)"
                    )
            else:
                entry["log_errors"][renderer] = {
                    "script_errors": 0,
                    "parse_errors": 0,
                    "snippets": [],
                    "log_file": None,
                }

            if not img_path.is_file():
                entry["failures"].append(f"Missing screenshot: {img_path}")
                continue
            try:
                buf = load_rgba_png(img_path)
            except Exception as exc:
                entry["failures"].append(f"Failed to decode PNG {img_path}: {exc}")
                continue

            buffers[renderer] = buf
            metrics = analyze_image_metrics(buf)
            metrics["image_file"] = str(img_path.relative_to(out_dir))
            entry["renderers"][renderer] = metrics

            if metrics["pure_black_px"] > 0:
                entry["failures"].append(
                    f"{renderer} pure_black_px={metrics['pure_black_px']} (must be 0)"
                )
            if metrics["luma_mean"] <= min_luma_mean or metrics["luma_std"] <= min_luma_std:
                entry["failures"].append(
                    f"{renderer} appears blank/flat "
                    f"(luma_mean={metrics['luma_mean']:.2f} <= {min_luma_mean:.2f} "
                    f"or luma_std={metrics['luma_std']:.2f} <= {min_luma_std:.2f})"
                )
            if metrics["clip250_pct"] > max_clip250_pct:
                entry["failures"].append(
                    f"{renderer} clip250={metrics['clip250_pct']:.3f}% exceeds {max_clip250_pct:.3f}%"
                )

        if "forward_plus" in buffers and "gl_compatibility" in buffers:
            fp_buf = buffers["forward_plus"]
            gl_buf = buffers["gl_compatibility"]
            if (fp_buf.width, fp_buf.height) != (gl_buf.width, gl_buf.height):
                entry["failures"].append(
                    f"Resolution mismatch: forward_plus={fp_buf.width}x{fp_buf.height} "
                    f"vs gl_compatibility={gl_buf.width}x{gl_buf.height}"
                )
            fp_luma = float(entry["renderers"]["forward_plus"]["luma_mean"])
            gl_luma = float(entry["renderers"]["gl_compatibility"]["luma_mean"])
            delta_luma = round(abs(fp_luma - gl_luma), 4)
            entry["delta_luma"] = delta_luma
            entry["mae_rgb"] = compute_mae_rgb(fp_buf, gl_buf)
            if delta_luma > max_dl:
                entry["failures"].append(
                    f"|dLuma|={delta_luma:.2f} exceeds threshold {max_dl:.2f} for scene '{scene}'"
                )

        entry["passed"] = len(entry["failures"]) == 0
        for msg in entry["failures"]:
            all_failures.append(f"[{scene}] {msg}")
        for msg in entry["warnings"]:
            all_warnings.append(f"[{scene}] {msg}")
        scene_results.append(entry)

    return {
        "schema_version": 1,
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "out_dir": str(out_dir),
        "thresholds": {
            "max_clip250_pct": max_clip250_pct,
            "min_luma_std": min_luma_std,
            "min_luma_mean": min_luma_mean,
            "max_delta_luma_by_scene": {s: SCENE_PRESETS[s]["max_delta_luma"] for s in scenes},
        },
        "scenes": scene_results,
        "passed": len(all_failures) == 0,
        "failures": all_failures,
        "warnings": all_warnings,
    }


def write_contact_sheet_png(report: Dict[str, Any], out_dir: Path) -> Optional[Path]:
    """Generate side-by-side contact sheet PNG if Pillow is installed."""
    if _PILImage is None or _PILImageDraw is None:
        return None
    pairs: List[Tuple[str, Any, Any]] = []
    for entry in report.get("scenes", []):
        scene = str(entry["scene"])
        fp_p = out_dir / "forward_plus" / f"{scene}.png"
        gl_p = out_dir / "gl_compatibility" / f"{scene}.png"
        if fp_p.is_file() and gl_p.is_file():
            fp_im = _PILImage.open(fp_p).convert("RGB")
            gl_im = _PILImage.open(gl_p).convert("RGB")
            pairs.append((scene, fp_im, gl_im))
    if not pairs:
        return None

    cell_w = 660
    cell_h = 414
    pad = 16
    hdr = 34
    row_h = hdr + cell_h + pad
    sheet_w = pad + cell_w * 2 + pad + pad
    sheet_h = pad + row_h * len(pairs)
    canvas = _PILImage.new("RGB", (sheet_w, sheet_h), (237, 228, 211))
    draw = _PILImageDraw.Draw(canvas)
    for row_idx, (scene, fp_im, gl_im) in enumerate(pairs):
        y0 = pad + row_idx * row_h
        fp_rs = fp_im.resize((cell_w, cell_h), _PILImage.Resampling.NEAREST)
        gl_rs = gl_im.resize((cell_w, cell_h), _PILImage.Resampling.NEAREST)
        draw.text((pad, y0 + 8), f"{scene} | forward_plus", fill=(66, 42, 45))
        draw.text((pad + cell_w + pad, y0 + 8), f"{scene} | gl_compatibility", fill=(66, 42, 45))
        canvas.paste(fp_rs, (pad, y0 + hdr))
        canvas.paste(gl_rs, (pad + cell_w + pad, y0 + hdr))
        fp_im.close()
        gl_im.close()

    sheet_path = out_dir / "qa_contact_sheet.png"
    canvas.save(sheet_path)
    return sheet_path


def write_html_report(report: Dict[str, Any], out_dir: Path, contact_sheet_path: Optional[Path]) -> Path:
    status_badge = "PASS" if report.get("passed") else "FAIL"
    status_color = "#2f7d57" if report.get("passed") else "#b8453a"
    sections: List[str] = []
    for entry in report.get("scenes", []):
        scene = html.escape(str(entry["scene"]))
        label = html.escape(str(entry.get("label", scene)))
        dl = entry.get("delta_luma")
        dl_str = f"{dl:.2f}" if isinstance(dl, (int, float)) else "n/a"
        mae = entry.get("mae_rgb")
        mae_str = f"{mae:.2f}" if isinstance(mae, (int, float)) else "n/a"
        max_dl = float(entry.get("max_delta_luma", 0.0))
        badge = "PASS" if entry.get("passed") else "FAIL"
        badge_bg = "#2f7d57" if entry.get("passed") else "#b8453a"

        cards: List[str] = []
        for rm in RENDERERS:
            m = entry.get("renderers", {}).get(rm)
            le = entry.get("log_errors", {}).get(rm, {})
            if m:
                rel_img = html.escape(str(m.get("image_file", f"{rm}/{scene}.png")))
                cards.append(
                    f"""
                    <div class="card">
                      <div class="card-head"><strong>{html.escape(rm)}</strong>
                        <span>{m['width']}x{m['height']}</span></div>
                      <img src="{rel_img}" alt="{scene} {html.escape(rm)}" />
                      <div class="metrics">
                        pure_black: <b>{m['pure_black_px']}</b> ·
                        luma: <b>{m['luma_mean']:.2f}</b> (std {m['luma_std']:.2f}) ·
                        clip250: <b>{m['clip250_pct']:.3f}%</b> ·
                        SCRIPT/PARSE ERR: <b>{le.get('script_errors', 0)}/{le.get('parse_errors', 0)}</b>
                      </div>
                    </div>"""
                )
            else:
                cards.append(
                    f"""<div class="card missing"><strong>{html.escape(rm)}</strong><p>Missing screenshot</p></div>"""
                )

        fail_html = ""
        if entry.get("failures"):
            items = "".join(f"<li>{html.escape(str(f))}</li>" for f in entry["failures"])
            fail_html = f'<ul class="failures">{items}</ul>'

        sections.append(
            f"""
            <section class="scene">
              <h2>{scene} <small>{label}</small>
                <span class="pill" style="background:{badge_bg}">{badge}</span>
              </h2>
              <p class="pair-metrics">
                |&Delta;Luma|: <b>{dl_str}</b> (limit &le; {max_dl:.1f}) ·
                MAE RGB: <b>{mae_str}</b>
              </p>
              <div class="grid">{''.join(cards)}</div>
              {fail_html}
            </section>"""
        )

    sheet_note = (
        f'<p>Contact sheet PNG: <a href="{html.escape(contact_sheet_path.name)}">{html.escape(contact_sheet_path.name)}</a></p>'
        if contact_sheet_path is not None
        else "<p>Contact sheet PNG skipped (Pillow not installed); showing full-resolution HTML comparison.</p>"
    )

    doc = f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>MaiValley Dual-Renderer Visual QA Report</title>
  <style>
    body {{ font-family: ui-monospace, SFMono-Regular, Menlo, monospace; background: #ede4d3; color: #422a2d; margin: 20px; }}
    header {{ display: flex; align-items: center; gap: 12px; border-bottom: 2px solid #c9b99e; padding-bottom: 12px; margin-bottom: 20px; }}
    .pill {{ color: #fcf9f1; padding: 3px 9px; border-radius: 4px; font-size: 12px; font-weight: 700; }}
    .scene {{ background: #fcf9f1; border: 2px solid #c9b99e; border-radius: 6px; padding: 14px; margin-bottom: 18px; }}
    .scene h2 {{ margin: 0 0 8px 0; font-size: 16px; display: flex; align-items: center; gap: 10px; }}
    .scene small {{ font-weight: 400; color: #7a5c53; }}
    .pair-metrics {{ margin: 0 0 12px 0; font-size: 13px; }}
    .grid {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); gap: 12px; }}
    .card {{ background: #f5efe0; border: 1px solid #c9b99e; border-radius: 4px; padding: 8px; }}
    .card-head {{ display: flex; justify-content: space-between; font-size: 12px; margin-bottom: 6px; }}
    .card img {{ width: 100%; height: auto; image-rendering: pixelated; border: 1px solid #b8a68a; display: block; }}
    .metrics {{ margin-top: 6px; font-size: 12px; line-height: 1.5; }}
    .failures {{ color: #b8453a; margin: 10px 0 0 0; padding-left: 18px; font-size: 12px; }}
  </style>
</head>
<body>
  <header>
    <h1 style="margin:0;font-size:20px;">MaiValley Dual-Renderer Visual QA</h1>
    <span class="pill" style="background:{status_color}">{status_badge}</span>
    <span style="font-size:12px;color:#7a5c53;">{html.escape(str(report.get('generated_at_utc', '')))}</span>
  </header>
  {sheet_note}
  {''.join(sections)}
</body>
</html>
"""
    html_path = out_dir / "qa_report.html"
    html_path.write_text(doc, encoding="utf-8")
    return html_path


def write_reports(report: Dict[str, Any], out_dir: Path, *, write_gallery: bool = True) -> Dict[str, Optional[str]]:
    out_dir.mkdir(parents=True, exist_ok=True)
    sheet_path: Optional[Path] = None
    html_path: Optional[Path] = None
    if write_gallery:
        sheet_path = write_contact_sheet_png(report, out_dir)
        html_path = write_html_report(report, out_dir, sheet_path)
    report["artifacts"] = {
        "json": "qa_report.json",
        "html": html_path.name if html_path else None,
        "contact_sheet": sheet_path.name if sheet_path else None,
        "contact_sheet_mode": "pillow_png" if sheet_path else ("html_fallback" if html_path else "none"),
    }
    json_path = out_dir / "qa_report.json"
    json_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return {
        "json": str(json_path),
        "html": str(html_path) if html_path else None,
        "contact_sheet": str(sheet_path) if sheet_path else None,
    }


def _print_summary(report: Dict[str, Any], artifacts: Dict[str, Optional[str]], json_only: bool) -> None:
    if json_only:
        print(json.dumps(report, ensure_ascii=False))
        return
    for entry in report.get("scenes", []):
        scene = entry["scene"]
        fp = entry["renderers"].get("forward_plus")
        gl = entry["renderers"].get("gl_compatibility")
        pb_str = f"({fp['pure_black_px'] if fp else '?'},{gl['pure_black_px'] if gl else '?'})"
        luma_str = f"({fp['luma_mean']:.2f},{gl['luma_mean']:.2f})" if fp and gl else "(?,?)"
        std_str = f"({fp['luma_std']:.2f},{gl['luma_std']:.2f})" if fp and gl else "(?,?)"
        clip_str = f"({fp['clip250_pct']:.3f}%,{gl['clip250_pct']:.3f}%)" if fp and gl else "(?,?)"
        dl = entry.get("delta_luma")
        dl_str = f"{dl:.2f}" if isinstance(dl, (int, float)) else "n/a"
        status = "PASS" if entry["passed"] else "FAIL"
        print(
            f"[{status}] {scene}: pure_black={pb_str} luma={luma_str} std={std_str} "
            f"|dLuma|={dl_str}<={entry['max_delta_luma']:.1f} clip250={clip_str}"
        )
        for fmsg in entry["failures"]:
            print(f"  - {fmsg}", file=sys.stderr)
    print(f"Report JSON: {artifacts['json']}")
    if artifacts.get("html"):
        print(f"Report HTML: {artifacts['html']}")
    if artifacts.get("contact_sheet"):
        print(f"Contact PNG: {artifacts['contact_sheet']}")


def parse_args(argv: Optional[Sequence[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Run or analyze MaiValley dual-renderer (Forward+ vs gl_compatibility) visual QA captures."
    )
    parser.add_argument("--scenes", default="noon,night", help="Comma-separated scenes (noon,night)")
    parser.add_argument("--resolution", default=DEFAULT_RESOLUTION, help="Viewport resolution WxH (default 1320x828)")
    parser.add_argument("--seed", type=int, default=DEFAULT_SEED, help="Deterministic island seed (default 20261223)")
    parser.add_argument("--out-dir", default="", help="Output directory (defaults to a fresh temporary directory)")
    parser.add_argument("--godot-bin", default=None, help="Path to Godot executable (defaults to GODOT_BIN / PATH)")
    parser.add_argument("--timeout", type=int, default=DEFAULT_TIMEOUT_SEC, help="Timeout per Godot capture (seconds)")
    parser.add_argument("--max-clip250-pct", type=float, default=DEFAULT_MAX_CLIP250_PCT, help="Max white clipping pct")
    parser.add_argument("--min-luma-std", type=float, default=DEFAULT_MIN_LUMA_STD, help="Min luma std dev (blank check)")
    parser.add_argument("--min-luma-mean", type=float, default=DEFAULT_MIN_LUMA_MEAN, help="Min luma mean (blank check)")
    parser.add_argument("--analyze-dir", default="", help="Offline analyze mode: inspect existing captures in <dir>")
    parser.add_argument("--dry-run", action="store_true", help="Print planned commands and thresholds without launching GUI")
    parser.add_argument("--no-contact-sheet", action="store_true", help="Skip HTML/PNG comparison gallery generation")
    parser.add_argument("--json-only", action="store_true", help="Print only compact JSON summary to stdout")
    return parser.parse_args(argv)


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = parse_args(argv)
    try:
        scenes = parse_scenes(args.scenes)
        width, height = parse_resolution(args.resolution)
        resolution = f"{width}x{height}"
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    if args.analyze_dir:
        target_dir = Path(args.analyze_dir).resolve()
        if not target_dir.is_dir():
            print(f"ERROR: --analyze-dir does not exist: {target_dir}", file=sys.stderr)
            return 2
        report = analyze_directory(
            target_dir,
            scenes,
            max_clip250_pct=args.max_clip250_pct,
            min_luma_std=args.min_luma_std,
            min_luma_mean=args.min_luma_mean,
        )
        artifacts = write_reports(report, target_dir, write_gallery=(not args.no_contact_sheet))
        _print_summary(report, artifacts, args.json_only)
        return 0 if report["passed"] else 1

    if args.dry_run:
        out_dir = Path(args.out_dir).resolve() if args.out_dir else Path("/tmp/mv_qa_dry_run")
        try:
            godot_bin = resolve_godot_bin(args.godot_bin)
        except FileNotFoundError:
            godot_bin = args.godot_bin or "godot"
        plan = []
        for scene in scenes:
            utc_sec = int(SCENE_PRESETS[scene]["utc"])
            for renderer in RENDERERS:
                cmd = build_godot_command(
                    godot_bin=godot_bin,
                    godot_project_dir=_REPO_ROOT / "godot",
                    renderer=renderer,
                    scene=scene,
                    utc_sec=utc_sec,
                    seed=args.seed,
                    resolution=resolution,
                    out_dir=out_dir / renderer,
                )
                plan.append({"scene": scene, "renderer": renderer, "cmd": cmd})
        payload = {
            "dry_run": True,
            "scenes": scenes,
            "resolution": resolution,
            "seed": args.seed,
            "out_dir": str(out_dir),
            "commands": plan,
        }
        if args.json_only:
            print(json.dumps(payload, ensure_ascii=False))
        else:
            print(f"DRY RUN: {len(plan)} capture command(s) planned into {out_dir}")
            for item in plan:
                print(f"  [{item['scene']}/{item['renderer']}] {' '.join(item['cmd'])}")
        return 0

    try:
        godot_bin = resolve_godot_bin(args.godot_bin)
    except FileNotFoundError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    godot_project_dir = _REPO_ROOT / "godot"
    if not (godot_project_dir / "project.godot").is_file():
        print(f"ERROR: Godot project not found at {godot_project_dir}", file=sys.stderr)
        return 2

    created_out_tmp = False
    if args.out_dir:
        out_dir = Path(args.out_dir).resolve()
        out_dir.mkdir(parents=True, exist_ok=True)
    else:
        out_dir = Path(tempfile.mkdtemp(prefix="mv_qa_visual_"))
        created_out_tmp = True

    iso_home = Path(tempfile.mkdtemp(prefix="mv_qa_home_"))
    exit_codes: Dict[str, int] = {}
    t0 = time.monotonic()
    try:
        env = build_isolated_env(iso_home)
        ensure_godot_class_cache(godot_bin, godot_project_dir, env)
        for scene in scenes:
            utc_sec = int(SCENE_PRESETS[scene]["utc"])
            for renderer in RENDERERS:
                rm_dir = out_dir / renderer
                rm_dir.mkdir(parents=True, exist_ok=True)
                log_path = rm_dir / f"{scene}.log"
                cmd = build_godot_command(
                    godot_bin=godot_bin,
                    godot_project_dir=godot_project_dir,
                    renderer=renderer,
                    scene=scene,
                    utc_sec=utc_sec,
                    seed=args.seed,
                    resolution=resolution,
                    out_dir=rm_dir,
                )
                print(f"-> Capturing {scene} [{renderer}] ({resolution}, utc={utc_sec})...")
                rc = run_godot_capture(cmd, env=env, log_path=log_path, timeout_sec=args.timeout)
                exit_codes[f"{renderer}:{scene}"] = rc
                if rc != 0:
                    print(f"   WARN: {renderer}/{scene} exited rc={rc} (log: {log_path})", file=sys.stderr)
    finally:
        shutil.rmtree(iso_home, ignore_errors=True)

    elapsed = round(time.monotonic() - t0, 2)
    report = analyze_directory(
        out_dir,
        scenes,
        max_clip250_pct=args.max_clip250_pct,
        min_luma_std=args.min_luma_std,
        min_luma_mean=args.min_luma_mean,
        exit_codes=exit_codes,
    )
    report["elapsed_sec"] = elapsed
    report["seed"] = args.seed
    report["resolution"] = resolution
    artifacts = write_reports(report, out_dir, write_gallery=(not args.no_contact_sheet))
    _print_summary(report, artifacts, args.json_only)
    if created_out_tmp:
        print(f"Artifacts kept in temporary dir: {out_dir}")
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
