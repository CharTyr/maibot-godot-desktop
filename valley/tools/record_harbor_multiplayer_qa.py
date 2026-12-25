#!/usr/bin/env python3
"""Records the live Metal Forward+ (1320x828 @ 30fps) Harbor Phase 5 Multiplayer QA video.

Spins up an isolated temporary Cloudflare `wrangler dev --local` server, connects 3 real
headless Godot peer clients ("阿树"·松岚湖, "小风"·白鸥屿, "云朵"·晴汐湾), launches 1 real
non-headless Metal Forward+ Godot showcase client ("麦麦"·青草岛) in isolated HOME/XDG,
choreographs all 4 Harbor Phase 5 shots (South Pier Port Arch walk-through, East Grand
Lighthouse + NE L2 Hill Pavilion, North Plaza Cafe exterior occupancy plaque + warm window
glow + outdoor 3D takeout cup, and spacious 26.0m x 20.0m (28-seat) Cafe multi-group interior with
Barista "焙豆", 3-wall curtains/light shafts, indoor chat bubbles & 4 distinct 3D cups),
audits 1320x828 dimensions + PURE_BLACK_PX == 0 + visual variance across EVERY frame,
encodes H.264 yuv420p `.mp4`, exports keyframe PNGs, and guarantees zero orphan processes.
"""

from __future__ import annotations

import argparse
import atexit
import json
import math
import os
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parents[2]
VALLEY_ROOT = REPO_ROOT / "valley"
GODOT_PROJECT = VALLEY_ROOT / "godot"
TOOLS_DIR = VALLEY_ROOT / "tools"
sys.path.insert(0, str(TOOLS_DIR))

from verify_harbor_multiplayer_e2e import (  # noqa: E402
    GodotHarborClient,
    TempWranglerServer,
    _ensure_godot_class_cache,
    _find_godot_bin,
    _isolated_godot_env,
    _kill_proc_group,
)


def _read_png_dimensions(png_path: Path) -> Tuple[int, int]:
    with png_path.open("rb") as f:
        hdr = f.read(24)
    if len(hdr) < 24 or hdr[:8] != b"\x89PNG\r\n\x1a\n" or hdr[12:16] != b"IHDR":
        raise RuntimeError(f"Invalid PNG header in {png_path}")
    w, h = struct.unpack(">II", hdr[16:24])
    return int(w), int(h)


def _audit_all_frames_rgba(
    ffmpeg_bin: str,
    frames_dir: Path,
    frame_count: int,
    width: int = 1320,
    height: int = 828,
) -> Dict[str, Any]:
    """Audits every PNG frame for exact 1320x828 size, PURE_BLACK_PX == 0, and visual variance."""
    for idx in range(frame_count):
        w, h = _read_png_dimensions(frames_dir / f"frame_{idx:04d}.png")
        if w != width or h != height:
            raise RuntimeError(f"frame_{idx:04d}.png has unexpected dimensions {w}x{h} (expected {width}x{height})")

    frame_bytes = width * height * 4
    proc = subprocess.Popen(
        [
            ffmpeg_bin,
            "-v",
            "error",
            "-i",
            str(frames_dir / "frame_%04d.png"),
            "-f",
            "rawvideo",
            "-pix_fmt",
            "rgba",
            "-",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    assert proc.stdout is not None
    total_black = 0
    bad_frames: List[str] = []
    min_std = 999.0
    max_std = 0.0
    sum_std = 0.0
    idx = 0
    # Sample every 16th pixel for fast luma std-dev while scanning 100% of pixels for #000000!
    sample_stride_bytes = 64
    try:
        while idx < frame_count:
            buf = bytearray()
            while len(buf) < frame_bytes:
                chunk = proc.stdout.read(frame_bytes - len(buf))
                if not chunk:
                    break
                buf.extend(chunk)
            if len(buf) < frame_bytes:
                break
            raw = bytes(buf)
            cnt = 0
            pos = 0
            while True:
                hit = raw.find(b"\x00\x00\x00", pos)
                if hit < 0:
                    break
                if (hit & 3) == 0:
                    if raw[hit + 3] > 0:
                        cnt += 1
                    pos = hit + 4
                else:
                    pos = hit + 1
            if cnt > 0:
                total_black += cnt
                bad_frames.append(f"frame_{idx:04d}.png:{cnt}")

            # Luma std-dev on strided grid across whole frame
            s_sum = 0.0
            s_sq = 0.0
            s_n = 0
            for off in range(0, frame_bytes, sample_stride_bytes):
                lum = 0.299 * raw[off] + 0.587 * raw[off + 1] + 0.114 * raw[off + 2]
                s_sum += lum
                s_sq += lum * lum
                s_n += 1
            mean = s_sum / max(1, s_n)
            var = max(0.0, (s_sq / max(1, s_n)) - mean * mean)
            sd = math.sqrt(var)
            min_std = min(min_std, sd)
            max_std = max(max_std, sd)
            sum_std += sd
            idx += 1
    finally:
        proc.stdout.close()
        err_txt = proc.stderr.read().decode("utf-8", errors="replace") if proc.stderr else ""
        rc = proc.wait(timeout=20.0)
        if rc != 0:
            raise RuntimeError(f"ffmpeg rawvideo audit failed ({rc}): {err_txt}")
    if idx != frame_count:
        raise RuntimeError(f"Expected {frame_count} decoded frames during audit, got {idx}")
    return {
        "frames": frame_count,
        "width": width,
        "height": height,
        "pure_black_px": total_black,
        "bad_frames": bad_frames,
        "luma_std_min": round(min_std, 2),
        "luma_std_mean": round(sum_std / max(1, frame_count), 2),
        "luma_std_max": round(max_std, 2),
    }


def _find_ffmpeg_bin() -> str:
    env_ff = os.environ.get("FFMPEG_BIN", "").strip()
    if env_ff and Path(env_ff).is_file():
        return env_ff
    path_with_tools = os.environ.get("PATH", "") + os.pathsep + "/opt/homebrew/bin" + os.pathsep + "/usr/local/bin"
    found = shutil.which("ffmpeg", path=path_with_tools)
    if found and Path(found).is_file():
        return str(found)
    home_hermes = Path.home() / ".hermes" / "tools"
    if home_hermes.is_dir():
        for cand in sorted(home_hermes.glob("ffmpeg-*/ffmpeg"), reverse=True):
            if cand.is_file():
                return str(cand)
    raise FileNotFoundError("Could not locate ffmpeg binary (set FFMPEG_BIN)")


def _write_json_atomic(path: Path, payload: Dict[str, Any]) -> None:
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    os.replace(tmp, path)


def _run_parallel(fns: List[Callable[[], Any]]) -> List[Any]:
    results: List[Any] = [None] * len(fns)
    errs: List[Exception] = []

    def _wrap(i: int, fn: Callable[[], Any]) -> None:
        try:
            results[i] = fn()
        except Exception as exc:
            errs.append(exc)

    ts = [threading.Thread(target=_wrap, args=(i, fn)) for i, fn in enumerate(fns)]
    for t in ts:
        t.start()
    for t in ts:
        t.join()
    if errs:
        raise errs[0]
    return results


def main() -> int:
    parser = argparse.ArgumentParser(description="Record live Metal Forward+ Harbor Phase 5 Multiplayer QA video.")
    parser.add_argument("--out", type=Path, default=Path("/tmp/harbor_phase5_buildings_qa.mp4"))
    parser.add_argument("--keyframes-dir", type=Path, default=None, help="Directory to save the 4 Phase 5 keyframe PNGs.")
    parser.add_argument("--shot2-variant", choices=["lighthouse", "pavilion"], default="lighthouse")
    parser.add_argument("--extra-keyframes-dir", type=Path, default=None, help="Optional dir to also copy all raw sub-shot keyframes (including both lighthouse & pavilion).")
    args = parser.parse_args()

    godot_bin = _find_godot_bin()
    _ensure_godot_class_cache(godot_bin)
    ffmpeg_bin = _find_ffmpeg_bin()
    wrangler = TempWranglerServer()
    tmp_qa = Path(tempfile.mkdtemp(prefix="maivalley_harbor_p5_qa_"))
    frames_dir = tmp_qa / "frames"
    sync_dir = tmp_qa / "sync"
    hero_root = tmp_qa / "hero"
    hero_save = hero_root / "save_data"
    for d in (frames_dir, sync_dir, hero_root, hero_save):
        d.mkdir(parents=True, exist_ok=True)

    peers: List[GodotHarborClient] = []
    fg_proc: Optional[subprocess.Popen[str]] = None
    cleaned = False

    def _cleanup_qa() -> None:
        nonlocal cleaned
        if cleaned:
            return
        cleaned = True
        _kill_proc_group(fg_proc, term_timeout_s=5.0, kill_timeout_s=3.0)
        for p in peers:
            p.stop(cleanup_files=True)
        wrangler.stop()
        shutil.rmtree(tmp_qa, ignore_errors=True)

    atexit.register(_cleanup_qa)

    def _sig_handler(_signum: int, _frame: Any) -> None:
        raise KeyboardInterrupt()

    signal.signal(signal.SIGTERM, _sig_handler)
    signal.signal(signal.SIGINT, _sig_handler)

    try:
        print(f"=== Booting local Wrangler ({wrangler.base_url}) + 3 real Godot peers ===")
        wrangler.start()

        peer1 = GodotHarborClient(
            godot_bin=godot_bin,
            role="qa_peer1",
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
            role="qa_peer2",
            harbor_url=wrangler.base_url,
            player_name="小风",
            home_name="白鸥屿",
            is_lake=False,
            hair_hex="#D9A443",
            top_style=1,
            top_dye="d86a50",
        )
        peer3 = GodotHarborClient(
            godot_bin=godot_bin,
            role="qa_peer3",
            harbor_url=wrangler.base_url,
            player_name="云朵",
            home_name="晴汐湾",
            is_lake=True,
            hair_hex="#B55B7E",
            top_style=3,
            top_dye="4e7aa8",
        )
        peers.extend([peer1, peer2, peer3])

        def _boot_peer(cl: GodotHarborClient, t_pref: str, t_suff: str) -> None:
            env = _isolated_godot_env(cl.root_dir)
            cmd = [
                godot_bin,
                "--headless",
                "--audio-driver",
                "Dummy",
                "--path",
                str(GODOT_PROJECT),
                "-s",
                "res://tools/harbor_e2e_client_driver.gd",
                "--",
                f"--role={cl.role}",
                f"--player-name={cl.player_name}",
                f"--home-name={cl.home_name}",
                f"--is-lake={1 if cl.is_lake else 0}",
                f"--hair-hex={cl.hair_hex}",
                f"--top-style={cl.top_style}",
                f"--top-dye={cl.top_dye}",
                f"--title-prefix={t_pref}",
                f"--title-suffix={t_suff}",
                f"--harbor-url={cl.harbor_url}",
                "--gateway-port=0",
                f"--save-dir={cl.save_dir}",
                f"--cmd-dir={cl.cmd_dir}",
            ]
            cl.proc = subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1, start_new_session=True)
            cl._log_thread = threading.Thread(target=cl._drain_logs, daemon=True)
            cl._log_thread.start()
            ready_p = cl.cmd_dir / "ready.json"
            dl = time.monotonic() + 50.0
            while time.monotonic() < dl:
                if ready_p.is_file():
                    cl.ready = json.loads(ready_p.read_text(encoding="utf-8"))
                    return
                if cl.proc.poll() is not None:
                    raise RuntimeError(f"Peer {cl.role} died: {''.join(cl.logs[-40:])}")
                time.sleep(0.05)
            raise TimeoutError(f"Peer {cl.role} boot timed out")

        _run_parallel([
            lambda: _boot_peer(peer1, "听松看浪的", "湖畔垂钓客"),
            lambda: _boot_peer(peer2, "追风踏沙的", "海湾漫游者"),
            lambda: _boot_peer(peer3, "寻香听潮的", "咖啡品鉴家"),
        ])

        dep1, dep2, dep3 = _run_parallel([
            lambda: peer1.call("depart_harbor"),
            lambda: peer2.call("depart_harbor"),
            lambda: peer3.call("depart_harbor"),
        ])
        fp1 = str(dep1["fp_id"])
        fp2 = str(dep2["fp_id"])
        fp3 = str(dep3["fp_id"])
        print(f"Peers online in pub-1: p1={fp1} (阿树), p2={fp2} (小风), p3={fp3} (云朵)")

        # Pre-position all 3 peers on the South Pier arrival approach before Hero joins
        _run_parallel([
            lambda: peer1.call("move_to_cell", cx=55, cz=72),
            lambda: peer2.call("move_to_cell", cx=57, cz=72),
            lambda: peer3.call("move_to_cell", cx=56, cz=71),
        ])

        # Launch foreground real Metal Forward+ 1320x828 Godot showcase!
        print("=== Launching foreground Metal Forward+ (1320x828) Harbor Phase 5 Showcase ===")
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
            "res://tools/isle_harbor_multiplayer_showcase.gd",
            "--",
            f"--harbor-url={wrangler.base_url}",
            f"--frames-dir={frames_dir}",
            f"--save-dir={hero_save}",
            f"--sync-dir={sync_dir}",
            f"--peer1-fp={fp1}",
            f"--peer2-fp={fp2}",
            f"--peer3-fp={fp3}",
        ]
        fg_proc = subprocess.Popen(fg_cmd, env=fg_env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1, start_new_session=True)
        fg_logs: List[str] = []

        def _drain_fg() -> None:
            assert fg_proc is not None and fg_proc.stdout is not None
            for ln in fg_proc.stdout:
                fg_logs.append(ln)
                if "HARBOR_QA_" in ln or "ERROR" in ln or "SCRIPT" in ln:
                    print("  [FG]", ln.rstrip())

        threading.Thread(target=_drain_fg, daemon=True).start()

        # Choreography coordinator loop reacting to foreground showcase stage requests
        handled_stages = set()
        hero_fp = ""
        deadline = time.monotonic() + 210.0
        while time.monotonic() < deadline:
            if fg_proc.poll() is not None:
                break
            for req_p in sorted(sync_dir.glob("req_*.json")):
                st_name = req_p.stem[len("req_") :]
                if st_name in handled_stages:
                    continue
                handled_stages.add(st_name)
                req_d = json.loads(req_p.read_text(encoding="utf-8"))
                if st_name == "shot1_arch_setup":
                    hero_fp = str(req_d.get("hero_fp", ""))
                    _run_parallel([
                        lambda: peer1.call("move_to_cell", cx=55, cz=72),
                        lambda: peer2.call("move_to_cell", cx=57, cz=72),
                        lambda: peer3.call("move_to_cell", cx=56, cz=71),
                    ])
                elif st_name == "shot1_arch_walk":
                    _run_parallel([
                        lambda: peer1.call("start_walk", cx=55, cz=65),
                        lambda: peer2.call("start_walk", cx=57, cz=65),
                        lambda: peer3.call("start_walk", cx=56, cz=64),
                    ])
                elif st_name == "shot1_arch_chat":
                    peer1.call("say", text="海港新门楼好气派，一起去东岸看看吧！", target_fp=hero_fp)
                elif st_name == "shot2a_lighthouse_setup":
                    def _p1_lh() -> None:
                        peer1.call("stand_up")
                        peer1.call("move_to_cell", cx=74, cz=58)
                        peer1.call("sit_builtin_furniture", pid="hb_east_bench", item_id="furn_garden_bench", hint_cx=74, hint_cz=58)

                    def _p2_lh() -> None:
                        peer2.call("stand_up")
                        peer2.call("move_to_cell", cx=75, cz=62)
                        peer2.call("sit_builtin_furniture", pid="hb_east_stool", item_id="furn_camp_stool", hint_cx=75, hint_cz=62)

                    def _p3_lh() -> None:
                        peer3.call("stand_up")
                        peer3.call("move_to_cell", cx=75, cz=57)

                    _run_parallel([_p1_lh, _p2_lh, _p3_lh])
                elif st_name == "shot2a_lighthouse_chat":
                    peer3.call("say", text="海港大灯塔配东岸浪花太治愈啦！", target_fp="")
                elif st_name == "shot2b_pavilion_setup":
                    def _p1_pav() -> None:
                        peer1.call("stand_up")
                        peer1.call("move_to_cell", cx=68, cz=32)
                        peer1.call("sit_builtin_furniture", pid="hb_ne_tea_bench", item_id="furn_garden_bench", hint_cx=68, hint_cz=31)

                    def _p2_pav() -> None:
                        peer2.call("stand_up")
                        peer2.call("move_to_cell", cx=71, cz=32)
                        peer2.call("sit_builtin_furniture", pid="hb_ne_tea_bench_e", item_id="furn_garden_bench", hint_cx=71, hint_cz=31)

                    def _p3_pav() -> None:
                        peer3.call("stand_up")
                        peer3.call("move_to_cell", cx=72, cz=34)
                        peer3.call("sit_builtin_furniture", pid="hb_ne_stool_e", item_id="furn_stone_stool", hint_cx=72, hint_cz=33)

                    _run_parallel([_p1_pav, _p2_pav, _p3_pav])
                elif st_name == "shot3_cafe_exterior_setup":
                    def _p1_patio() -> None:
                        peer1.call("stand_up")
                        peer1.call("move_to_cell", cx=58, cz=55)
                        peer1.call("sit_builtin_furniture", pid="hb_cafe_patio_chair_el", item_id="furn_wooden_chair", hint_cx=58, hint_cz=54)

                    def _p2_behind_cafe() -> None:
                        peer2.call("stand_up")
                        # Stand behind the east roof half of "潮音咖啡馆" (cx=57, cz=49) so full voxel_occlusion silhouette is clear of the entrance plaque!
                        peer2.call("move_to_cell", cx=57, cz=49)

                    def _p3_in_cafe() -> None:
                        peer3.call("stand_up")
                        peer3.call("move_to_cell", cx=56, cz=55)
                        peer3.call("enter_cafe")

                    _run_parallel([_p1_patio, _p2_behind_cafe, _p3_in_cafe])
                elif st_name == "shot4_cafe_interior_setup":
                    def _p1_cf() -> None:
                        peer1.call("stand_up")
                        peer1.call("move_to_cell", cx=56, cz=55)
                        peer1.call("enter_cafe")
                        peer1.call("order_cafe_takeout", brew_id="cafe_cane_mocha")
                        peer1.call("sit_cafe_seat", uid="cf_stool2")

                    def _p2_cf() -> None:
                        peer2.call("stand_up")
                        peer2.call("move_to_cell", cx=56, cz=55)
                        peer2.call("enter_cafe")
                        peer2.call("sit_cafe_seat", uid="cf_west_chair4")
                        peer2.call("order_cafe_dine_in", brew_id="cafe_blend_tide")

                    def _p3_cf() -> None:
                        peer3.call("sit_cafe_seat", uid="cf_east_sofa")
                        peer3.call("order_cafe_dine_in", brew_id="cafe_citrus_brew")

                    _run_parallel([_p1_cf, _p2_cf, _p3_cf])
                elif st_name == "shot4_cafe_chat_1":
                    _run_parallel([
                        lambda: peer1.call("say", text="琥珀摩卡外带杯好精致！", target_fp=hero_fp),
                        lambda: peer2.call("say", text="窗边阳光配潮音拼配绝了~", target_fp=""),
                    ])
                elif st_name == "shot4_cafe_chat_2":
                    peer3.call("say", text="壁炉沙发好暖和，蜜柑手冲回甘绝了！", target_fp="")
                _write_json_atomic(sync_dir / f"ack_{st_name}.json", {"ok": True, "stage": st_name})
            time.sleep(0.02)

        rc = fg_proc.wait(timeout=20.0)
        if rc != 0:
            raise RuntimeError(f"Foreground Metal showcase exited {rc}:\n{''.join(fg_logs[-80:])}")

        # Verify every single captured PNG frame: dimensions == 1320x828, PURE_BLACK_PX == 0, & high visual variance!
        frame_files = sorted(frames_dir.glob("frame_*.png"))
        if len(frame_files) < 300:
            raise RuntimeError(f"Expected >= 300 frames, got {len(frame_files)}")
        audit = _audit_all_frames_rgba(ffmpeg_bin, frames_dir, len(frame_files), 1320, 828)
        print(
            "=== Frame Audit: frames=%d dim=%dx%d PURE_BLACK_PX=%d luma_std=(min=%.2f mean=%.2f max=%.2f) ==="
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
        if audit["luma_std_min"] < 8.0:
            raise RuntimeError(f"Low visual variance detected: luma_std_min={audit['luma_std_min']}")

        # Copy 4 representative keyframe PNGs from keyframes.json
        kf_path = frames_dir / "keyframes.json"
        if kf_path.is_file():
            kf_map = json.loads(kf_path.read_text(encoding="utf-8"))
        else:
            kf_map = {
                "shot1_arch": 45,
                "shot2_lighthouse": 128,
                "shot2_pavilion": 200,
                "shot3_cafe_exterior": 280,
                "shot4_cafe_interior": 378,
            }

        if args.keyframes_dir is not None:
            args.keyframes_dir.mkdir(parents=True, exist_ok=True)
            shot2_key = "shot2_lighthouse" if args.shot2_variant == "lighthouse" else "shot2_pavilion"
            out_kfs = {
                "harbor_phase5_shot1_arch.png": int(kf_map.get("shot1_arch", 45)),
                "harbor_phase5_shot2_landmarks.png": int(kf_map.get(shot2_key, 128)),
                "harbor_phase5_shot3_cafe_exterior.png": int(kf_map.get("shot3_cafe_exterior", 280)),
                "harbor_phase5_shot4_cafe_interior.png": int(kf_map.get("shot4_cafe_interior", 378)),
                "harbor_p5_rework_port_arch.png": int(kf_map.get("shot1_arch", 45)),
                "harbor_p5_rework_pavilion.png": int(kf_map.get("shot2_pavilion", 200)),
                "harbor_p5_rework_cafe_patio_silhouette.png": int(kf_map.get("shot3_cafe_exterior", 280)),
                "harbor_p5_rework_cafe_26x20_full.png": int(kf_map.get("shot4_cafe_interior", 378)),
            }
            for fname, fidx in out_kfs.items():
                fidx_clamped = max(0, min(len(frame_files) - 1, fidx))
                shutil.copy2(frames_dir / f"frame_{fidx_clamped:04d}.png", args.keyframes_dir / fname)
            print(f"Keyframes exported to {args.keyframes_dir}: {out_kfs}")

        if args.extra_keyframes_dir is not None:
            args.extra_keyframes_dir.mkdir(parents=True, exist_ok=True)
            for kname, fidx in kf_map.items():
                fidx_clamped = max(0, min(len(frame_files) - 1, int(fidx)))
                shutil.copy2(frames_dir / f"frame_{fidx_clamped:04d}.png", args.extra_keyframes_dir / f"extra_{kname}.png")

        # Encode crisp 30fps H.264 yuv420p MP4
        out_mp4 = args.out
        out_mp4.parent.mkdir(parents=True, exist_ok=True)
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
            "HARBOR_MULTIPLAYER_QA_VIDEO_OK path=%s frames=%d duration=%.2fs size=%dB PURE_BLACK_PX=0 luma_std_mean=%.2f"
            % (out_mp4, len(frame_files), len(frame_files) / 30.0, out_mp4.stat().st_size, audit["luma_std_mean"])
        )
        return 0
    finally:
        _cleanup_qa()


if __name__ == "__main__":
    raise SystemExit(main())
