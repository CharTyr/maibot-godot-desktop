#!/usr/bin/env python3
"""Records the live Metal Forward+ (1320x828 @ 30fps) Harbor Phase 6 NYE Midnight Group Photo Rehearsal.

Spins up an isolated temporary Cloudflare `wrangler dev --local` server (`HARBOR_HARD_CAP=40`,
`HARBOR_AUTO_SOFT_CAP=auto`), connects 3 real headless Godot peer processes ("阿树"·松岚湖,
"小风"·白鸥屿, "云朵"·晴汐湾), launches 1 real non-headless Metal Forward+ Godot showcase client
("麦麦"·青草岛) in isolated HOME/XDG, populates the split-wing 3-tier 48-slot photo stage with
diverse companions showcasing all 23 new 3D hairstyles & boutique 3D outfits, steps cleanly across
2026-12-31 23:59:54 -> 2027-01-01 00:00:08 UTC+8 (14.0s @ 30fps), exports:
  - harbor_phase6_nye_rehearsal.mp4
  - harbor_p6_countdown_235956.png
  - harbor_p6_midnight_fireworks_000001.png
  - harbor_p6_saved_polaroid_photo.png (actual auto-shutter `mai_valley_photo_v2` PNG copy!)
audits EVERY frame & exported PNG for exact dimensions, PURE_BLACK_PX == 0, ZERO magenta (#FF00FF)
missing textures, and guarantees zero lingering Godot / wrangler / workerd processes.
"""

from __future__ import annotations

import argparse
import atexit
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional

REPO_ROOT = Path(__file__).resolve().parents[2]
VALLEY_ROOT = REPO_ROOT / "valley"
GODOT_PROJECT = VALLEY_ROOT / "godot"
TOOLS_DIR = VALLEY_ROOT / "tools"
sys.path.insert(0, str(TOOLS_DIR))

from record_harbor_multiplayer_qa import (  # noqa: E402
    _audit_all_frames_rgba,
    _find_ffmpeg_bin as _base_find_ffmpeg_bin,
    _read_png_dimensions,
    _run_parallel,
    _write_json_atomic,
)
from verify_harbor_multiplayer_e2e import (  # noqa: E402
    GodotHarborClient,
    TempWranglerServer,
    _ensure_godot_class_cache,
    _find_godot_bin,
    _isolated_godot_env,
    _kill_proc_group,
)


def _find_ffmpeg_bin() -> str:
    try:
        return _base_find_ffmpeg_bin()
    except FileNotFoundError:
        pass
    uv_cache = Path.home() / ".cache" / "uv" / "archive-v0"
    if uv_cache.is_dir():
        for cand in sorted(uv_cache.glob("*/imageio_ffmpeg/binaries/ffmpeg-*"), reverse=True):
            if cand.is_file() and os.access(cand, os.X_OK):
                return str(cand)
    raise FileNotFoundError("Could not locate ffmpeg binary (set FFMPEG_BIN)")


def _audit_single_png_rgba(ffmpeg_bin: str, png_path: Path, expect_dims: Optional[tuple[int, int]] = None) -> Dict[str, Any]:
    """Zero-dependency strict pixel audit: exact dims, PURE_BLACK_PX == 0, ZERO magenta (#FF00FF) missing-texture pixels."""
    w, h = _read_png_dimensions(png_path)
    if expect_dims is not None and (w, h) != expect_dims:
        raise RuntimeError(f"{png_path.name}: unexpected size {w}x{h} (expected {expect_dims[0]}x{expect_dims[1]})")
    res = subprocess.run(
        [ffmpeg_bin, "-v", "error", "-i", str(png_path), "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
        capture_output=True,
        timeout=20,
    )
    if res.returncode != 0:
        raise RuntimeError(f"ffmpeg decode failed for {png_path}: {res.stderr.decode('utf-8', errors='replace')}")
    raw = res.stdout
    expected_len = w * h * 4
    if len(raw) != expected_len:
        raise RuntimeError(f"{png_path.name}: decoded {len(raw)} bytes, expected {expected_len}")
    pure_black = 0
    magenta = 0
    mv = memoryview(raw)
    for off in range(0, expected_len, 4):
        if mv[off + 3] == 0:
            continue
        r, g, b = mv[off], mv[off + 1], mv[off + 2]
        if r == 0 and g == 0 and b == 0:
            pure_black += 1
        elif r >= 245 and g <= 15 and b >= 245:
            magenta += 1
    return {
        "file": png_path.name,
        "width": w,
        "height": h,
        "pixels": w * h,
        "pure_black_px": pure_black,
        "magenta_px": magenta,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Record live Metal Forward+ Harbor Phase 6 NYE Rehearsal video.")
    parser.add_argument("--out-dir", type=Path, required=True, help="Output directory (outside repo!) for .mp4 & 3 PNGs.")
    args = parser.parse_args()
    out_dir: Path = args.out_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    godot_bin = _find_godot_bin()
    _ensure_godot_class_cache(godot_bin)
    ffmpeg_bin = _find_ffmpeg_bin()
    wrangler = TempWranglerServer(extra_vars=["HARBOR_HARD_CAP:40", "HARBOR_AUTO_SOFT_CAP:auto"])
    tmp_qa = Path(tempfile.mkdtemp(prefix="maivalley_harbor_p6_nye_qa_"))
    frames_dir = tmp_qa / "frames"
    sync_dir = tmp_qa / "sync"
    hero_root = tmp_qa / "hero"
    hero_save = hero_root / "save_data"
    for d in (frames_dir, sync_dir, hero_root, hero_save):
        d.mkdir(parents=True, exist_ok=True)

    peers: List[GodotHarborClient] = []
    fg_proc: Optional[subprocess.Popen[str]] = None
    cleaned = False

    def _cleanup() -> None:
        nonlocal cleaned
        if cleaned:
            return
        cleaned = True
        _kill_proc_group(fg_proc, term_timeout_s=5.0, kill_timeout_s=3.0)
        for p in peers:
            p.stop(cleanup_files=True)
        wrangler.stop()
        shutil.rmtree(tmp_qa, ignore_errors=True)

    atexit.register(_cleanup)

    def _sig_handler(_signum: int, _frame: Any) -> None:
        raise KeyboardInterrupt()

    signal.signal(signal.SIGTERM, _sig_handler)
    signal.signal(signal.SIGINT, _sig_handler)

    try:
        print(f"=== Booting local Wrangler (HARBOR_HARD_CAP=40, {wrangler.base_url}) + 3 real Godot peers ===")
        wrangler.start()

        peer1 = GodotHarborClient(
            godot_bin=godot_bin,
            role="p6_peer1",
            harbor_url=wrangler.base_url,
            player_name="阿树",
            home_name="松岚湖",
            is_lake=True,
            hair_hex="#3B6FA8",
            top_style=2,
            top_dye="569666",
        )
        peer2 = GodotHarborClient(
            godot_bin=godot_bin,
            role="p6_peer2",
            harbor_url=wrangler.base_url,
            player_name="小风",
            home_name="白鸥屿",
            is_lake=False,
            hair_hex="#8C6BB8",
            top_style=1,
            top_dye="4a9a8c",
        )
        peer3 = GodotHarborClient(
            godot_bin=godot_bin,
            role="p6_peer3",
            harbor_url=wrangler.base_url,
            player_name="云朵",
            home_name="晴汐湾",
            is_lake=True,
            hair_hex="#B55B7E",
            top_style=3,
            top_dye="4e7aa8",
        )
        peers.extend([peer1, peer2, peer3])

        _run_parallel([
            lambda: peer1.start(timeout_s=50.0),
            lambda: peer2.start(timeout_s=50.0),
            lambda: peer3.start(timeout_s=50.0),
        ])
        dep1, dep2, dep3 = _run_parallel([
            lambda: peer1.call("depart_harbor"),
            lambda: peer2.call("depart_harbor"),
            lambda: peer3.call("depart_harbor"),
        ])
        fp1, fp2, fp3 = str(dep1["fp_id"]), str(dep2["fp_id"]), str(dep3["fp_id"])
        print(f"Peers online (cap={dep1.get('room_cap')}): p1={fp1} (阿树), p2={fp2} (小风), p3={fp3} (云朵)")

        print("=== Launching foreground Metal Forward+ (1320x828) Harbor Phase 6 NYE Showcase ===")
        fg_env = _isolated_godot_env(hero_root)
        fg_cmd = [
            godot_bin,
            "--audio-driver",
            "Dummy",
            "--resolution",
            "1320x828",
            "--path",
            str(GODOT_PROJECT),
            "-s",
            "res://tools/isle_harbor_phase6_nye_showcase.gd",
            "--",
            f"--harbor-url={wrangler.base_url}",
            f"--frames-dir={frames_dir}",
            f"--save-dir={hero_save}",
            f"--sync-dir={sync_dir}",
            f"--peer1-fp={fp1}",
            f"--peer2-fp={fp2}",
            f"--peer3-fp={fp3}",
        ]
        fg_proc = subprocess.Popen(
            fg_cmd,
            env=fg_env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
            start_new_session=True,
        )
        fg_logs: List[str] = []

        def _drain_fg() -> None:
            assert fg_proc is not None and fg_proc.stdout is not None
            for ln in fg_proc.stdout:
                fg_logs.append(ln)
                if "HARBOR_P6_QA_" in ln or "ERROR" in ln or "SCRIPT" in ln:
                    print("  [FG]", ln.rstrip())

        threading.Thread(target=_drain_fg, daemon=True).start()

        handled_stages = set()
        deadline = time.monotonic() + 360.0
        while time.monotonic() < deadline:
            if fg_proc.poll() is not None:
                break
            for req_p in sorted(sync_dir.glob("req_*.json")):
                st_name = req_p.stem[len("req_") :]
                if st_name in handled_stages:
                    continue
                handled_stages.add(st_name)
                if st_name == "nye_stage_setup":
                    _run_parallel([
                        lambda: peer1.call("enter_photo_stage", seat_uid="stage:e:0:1"),
                        lambda: peer2.call("enter_photo_stage", seat_uid="stage:e:1:3"),
                        lambda: peer3.call("enter_cafe"),
                    ])
                _write_json_atomic(sync_dir / f"ack_{st_name}.json", {"ok": True, "stage": st_name})
            time.sleep(0.02)

        rc = fg_proc.wait(timeout=25.0)
        if rc != 0:
            raise RuntimeError(f"Foreground Metal NYE showcase exited {rc}:\n{''.join(fg_logs[-80:])}")

        frame_files = sorted(frames_dir.glob("frame_*.png"))
        if len(frame_files) < 360:
            raise RuntimeError(f"Expected >= 360 frames (>=12s), got {len(frame_files)}")

        audit = _audit_all_frames_rgba(ffmpeg_bin, frames_dir, len(frame_files), 1320, 828)
        print(
            "=== Video Frame Audit: frames=%d dim=%dx%d PURE_BLACK_PX=%d luma_std=(min=%.2f mean=%.2f max=%.2f) ==="
            % (
                audit["frames"],
                audit["width"],
                audit["height"],
                audit["pure_black_px"],
                audit["luma_std_min"],
                audit["luma_std_mean"],
                audit["luma_std_max"],
            )
        )
        if audit["pure_black_px"] > 0:
            raise RuntimeError(f"PURE_BLACK_PX violation ({audit['pure_black_px']} px): {audit['bad_frames'][:10]}")

        kf_path = frames_dir / "keyframes.json"
        if not kf_path.is_file():
            raise RuntimeError("Missing keyframes.json from showcase run")
        kf_map = json.loads(kf_path.read_text(encoding="utf-8"))

        cd_idx = max(0, min(len(frame_files) - 1, int(kf_map.get("countdown_235956", 66))))
        fw_idx = max(0, min(len(frame_files) - 1, int(kf_map.get("midnight_fireworks_000001", 212))))
        saved_pol_src = Path(str(kf_map.get("saved_polaroid_path", "")))
        if not saved_pol_src.is_file():
            raise RuntimeError(f"Auto-shutter Polaroid PNG not found on disk: {saved_pol_src}")

        out_cd = out_dir / "harbor_p6_countdown_235956.png"
        out_fw = out_dir / "harbor_p6_midnight_fireworks_000001.png"
        out_pol = out_dir / "harbor_p6_saved_polaroid_photo.png"
        shutil.copy2(frames_dir / f"frame_{cd_idx:04d}.png", out_cd)
        shutil.copy2(frames_dir / f"frame_{fw_idx:04d}.png", out_fw)
        shutil.copy2(saved_pol_src, out_pol)

        # Strict RGBA pixel audit on ALL 3 exported PNGs (PURE_BLACK_PX == 0 & ZERO magenta #FF00FF)
        aud_cd = _audit_single_png_rgba(ffmpeg_bin, out_cd, (1320, 828))
        aud_fw = _audit_single_png_rgba(ffmpeg_bin, out_fw, (1320, 828))
        aud_pol = _audit_single_png_rgba(ffmpeg_bin, out_pol, None)
        for aud in (aud_cd, aud_fw, aud_pol):
            print("  [PNG AUDIT]", json.dumps(aud, ensure_ascii=False))
            if aud["pure_black_px"] > 0:
                raise RuntimeError(f"PURE_BLACK_PX > 0 in {aud['file']}: {aud['pure_black_px']}")
            if aud["magenta_px"] > 0:
                raise RuntimeError(f"MAGENTA_PX > 0 in {aud['file']}: {aud['magenta_px']}")

        # Verify Polaroid sidecar metadata
        pol_sidecar = saved_pol_src.with_suffix(".json")
        if pol_sidecar.is_file():
            sc_data = json.loads(pol_sidecar.read_text(encoding="utf-8"))
            print(
                "  [POLAROID SIDECAR] schema=%s caption=%s peers=%d pixel=%sx%s"
                % (
                    sc_data.get("schema"),
                    sc_data.get("caption"),
                    len(sc_data.get("remote_peers") or []),
                    sc_data.get("pixel_w"),
                    sc_data.get("pixel_h"),
                )
            )

        out_mp4 = out_dir / "harbor_phase6_nye_rehearsal.mp4"
        ff_res = subprocess.run(
            [
                ffmpeg_bin,
                "-y",
                "-framerate",
                "30",
                "-i",
                str(frames_dir / "frame_%04d.png"),
                "-c:v",
                "libx264",
                "-pix_fmt",
                "yuv420p",
                "-crf",
                "17",
                "-preset",
                "medium",
                "-movflags",
                "+faststart",
                str(out_mp4),
            ],
            capture_output=True,
            text=True,
            timeout=90,
        )
        if ff_res.returncode != 0:
            raise RuntimeError(f"ffmpeg failed ({ff_res.returncode}):\n{ff_res.stderr}")
        print(
            "HARBOR_P6_NYE_QA_VIDEO_OK path=%s frames=%d duration=%.2fs size=%dB PURE_BLACK_PX=0 caption=%s"
            % (
                out_mp4,
                len(frame_files),
                len(frame_files) / 30.0,
                out_mp4.stat().st_size,
                kf_map.get("saved_polaroid_caption", ""),
            )
        )
        return 0
    finally:
        _cleanup()


if __name__ == "__main__":
    raise SystemExit(main())
