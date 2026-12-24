#!/usr/bin/env python3
"""Records the live Metal Forward+ (1320x828 @ 30fps) Public Harbor Multiplayer QA video.

Spins up an isolated temporary Cloudflare `wrangler dev --local` server, connects 2 real
headless Godot peer clients ("阿树" from 松岚湖 + "小风" from 白鸥屿), launches 1 real
non-headless Metal Forward+ Godot showcase client ("麦麦" from 青草岛) in isolated HOME/XDG,
choreographs all 3 Harbor multiplayer shots, verifies PURE_BLACK_PX == 0 on EVERY frame,
and encodes `/tmp/harbor_multiplayer_qa.mp4` (H.264 yuv420p 30fps) via ffmpeg.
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
from typing import Any, Dict, List, Optional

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


def _count_pure_black_all_frames_fast(ffmpeg_bin: str, frames_dir: Path, frame_count: int, width: int = 1320, height: int = 828) -> tuple[int, List[str]]:
    """Exact per-pixel (R==0 & G==0 & B==0 & A>0) audit over all PNG frames via ffmpeg RGBA stream + C-speed bytes.find."""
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
    idx = 0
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
            idx += 1
    finally:
        proc.stdout.close()
        err_txt = proc.stderr.read().decode("utf-8", errors="replace") if proc.stderr else ""
        rc = proc.wait(timeout=15.0)
        if rc != 0:
            raise RuntimeError(f"ffmpeg rawvideo audit failed ({rc}): {err_txt}")
    if idx != frame_count:
        raise RuntimeError(f"Expected {frame_count} decoded frames during pure-black audit, got {idx}")
    return total_black, bad_frames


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


def main() -> int:
    parser = argparse.ArgumentParser(description="Record live Metal Forward+ Harbor Multiplayer QA video.")
    parser.add_argument("--out", type=Path, default=Path("/tmp/harbor_multiplayer_qa.mp4"))
    args = parser.parse_args()

    godot_bin = _find_godot_bin()
    _ensure_godot_class_cache(godot_bin)
    ffmpeg_bin = _find_ffmpeg_bin()
    wrangler = TempWranglerServer()
    tmp_qa = Path(tempfile.mkdtemp(prefix="maivalley_harbor_qa_"))
    frames_dir = tmp_qa / "frames"
    sync_dir = tmp_qa / "sync"
    hero_root = tmp_qa / "hero"
    hero_save = hero_root / "save_data"
    for d in (frames_dir, sync_dir, hero_root, hero_save):
        d.mkdir(parents=True, exist_ok=True)

    peers: List[GodotHarborClient] = []
    fg_proc: Optional[subprocess.Popen[str]] = None

    def _cleanup_qa() -> None:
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
        print(f"=== Booting local Wrangler ({wrangler.base_url}) + 2 real Godot peers ===")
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
        peers.extend([peer1, peer2])

        # Add distinct titles via extra cmdline args by patching start? Wait: let's pass titles cleanly via subclass or launch args!
        # Let's boot peer1 & peer2 in parallel
        boot_errs: List[Exception] = []

        def _boot_peer(cl: GodotHarborClient, t_pref: str, t_suff: str) -> None:
            try:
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
                dl = time.monotonic() + 45.0
                while time.monotonic() < dl:
                    if ready_p.is_file():
                        cl.ready = json.loads(ready_p.read_text(encoding="utf-8"))
                        return
                    if cl.proc.poll() is not None:
                        raise RuntimeError(f"Peer {cl.role} died: {''.join(cl.logs[-40:])}")
                    time.sleep(0.05)
                raise TimeoutError(f"Peer {cl.role} boot timed out")
            except Exception as exc:
                boot_errs.append(exc)

        ts = [
            threading.Thread(target=_boot_peer, args=(peer1, "听松看浪的", "湖畔垂钓客")),
            threading.Thread(target=_boot_peer, args=(peer2, "追风踏沙的", "海湾漫游者")),
        ]
        for t in ts:
            t.start()
        for t in ts:
            t.join()
        if boot_errs:
            raise boot_errs[0]

        dep1 = peer1.call("depart_harbor")
        dep2 = peer2.call("depart_harbor")
        fp1 = str(dep1["fp_id"])
        fp2 = str(dep2["fp_id"])
        print(f"Peers online in pub-1: peer1={fp1} (阿树·松岚湖), peer2={fp2} (小风·白鸥屿)")

        # Pre-position both peers on the Central Harbor Gathering Plaza so they greet Hero immediately
        peer1.call("move_to_cell", cx=53, cz=60)
        peer2.call("move_to_cell", cx=59, cz=60)

        # Launch foreground real Metal Forward+ 1320x828 Godot showcase!
        print("=== Launching foreground Metal Forward+ (1320x828) Harbor Showcase ===")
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
        deadline = time.monotonic() + 140.0
        while time.monotonic() < deadline:
            if fg_proc.poll() is not None:
                break
            for req_p in sorted(sync_dir.glob("req_*.json")):
                st_name = req_p.stem[len("req_") :]
                if st_name in handled_stages:
                    continue
                handled_stages.add(st_name)
                req_d = json.loads(req_p.read_text(encoding="utf-8"))
                if st_name == "shot1_setup":
                    hero_fp = str(req_d.get("hero_fp", ""))
                    peer1.call("move_to_cell", cx=53, cz=60)
                    peer2.call("move_to_cell", cx=59, cz=60)
                elif st_name == "shot1_chat_p1":
                    peer1.call("walk_to", cx=55, cz=60)
                    peer1.call("say", text="松岚湖的风也吹到海港啦！", target_fp=hero_fp)
                elif st_name == "shot1_chat_p2":
                    peer2.call("walk_to", cx=58, cz=61)
                    peer2.call("say", text="海风真舒服呀，去松瀑钓台吗？", target_fp="")
                elif st_name == "shot3_deck_setup":
                    bench_uid = str(req_d.get("bench_uid", ""))
                    peer1.call("move_to_cell", cx=29, cz=36)
                    peer2.call("move_to_cell", cx=32, cz=35)
                    if bench_uid:
                        peer1.call("wait_furn", uid=bench_uid, present=True, timeout_s=6.0)
                        peer1.call("sit_furniture", furn_uid=bench_uid, item_id="furn_garden_bench")
                    peer2.call("send_fish", phase="cast", wx=32.0, wz=32.0)
                elif st_name == "shot3_peer2_hook":
                    peer2.call("send_fish", phase="hook", wx=32.0, wz=32.0)
                elif st_name == "shot3_peer2_catch":
                    peer2.call("send_fish", phase="catch", wx=32.0, wz=32.0, fish_id="fish_char", size_cm=42.5)
                _write_json_atomic(sync_dir / f"ack_{st_name}.json", {"ok": True, "stage": st_name})
            time.sleep(0.02)

        rc = fg_proc.wait(timeout=15.0)
        if rc != 0:
            raise RuntimeError(f"Foreground Metal showcase exited {rc}:\n{''.join(fg_logs[-60:])}")

        # Verify every single captured PNG frame: dimensions == 1320x828 & PURE_BLACK_PX == 0!
        frame_files = sorted(frames_dir.glob("frame_*.png"))
        if len(frame_files) < 240:
            raise RuntimeError(f"Expected >= 240 frames, got {len(frame_files)}")
        total_black, black_frames = _count_pure_black_all_frames_fast(ffmpeg_bin, frames_dir, len(frame_files), 1320, 828)
        print(f"=== Pure-Black Pixel Audit: frames={len(frame_files)} PURE_BLACK_PX={total_black} ===")
        if total_black > 0:
            raise RuntimeError(f"PURE_BLACK_PX violation ({total_black} px): {black_frames[:10]}")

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
            timeout=60,
        )
        if ff_res.returncode != 0:
            raise RuntimeError(f"ffmpeg failed ({ff_res.returncode}):\n{ff_res.stderr}")
        print(f"HARBOR_MULTIPLAYER_QA_VIDEO_OK path={out_mp4} frames={len(frame_files)} duration={len(frame_files)/30.0:.2f}s size={out_mp4.stat().st_size}B PURE_BLACK_PX=0")
        return 0
    finally:
        _cleanup_qa()


if __name__ == "__main__":
    raise SystemExit(main())
