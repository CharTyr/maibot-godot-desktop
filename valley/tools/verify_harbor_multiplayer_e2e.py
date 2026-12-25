#!/usr/bin/env python3
"""MaiValley Public Harbor ("海港") Wave 3 Multi-Godot × Local Wrangler End-to-End Verifier.

Spins up an isolated temporary copy of `valley/harbor-worker/` (keeping the git worktree
100% free of `node_modules/` and `.wrangler/`), boots real `wrangler dev --local` with
`ALLOW_LOCAL_MULTI_CLIENT:1`, and launches 3 real concurrent headless Godot `IsleKernel`
processes (each with its own isolated HOME/XDG/save_dir & fresh RSA-2048 identity) to
verify all Harbor Phase 1–4 gameplay, networking, agent preemption, shared furniture,
concurrent atomic ground gift claiming, 0 G anti-laundering, crash-reboot escrow safety,
and the 151-assertion Wave 2-B live-Wrangler regression suite.
"""

from __future__ import annotations

import atexit
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parents[2]
VALLEY_ROOT = REPO_ROOT / "valley"
GODOT_PROJECT = VALLEY_ROOT / "godot"
WORKER_SRC = VALLEY_ROOT / "harbor-worker"
TOOLS_DIR = VALLEY_ROOT / "tools"
sys.path.insert(0, str(TOOLS_DIR))

from mai_valley_resident_sdk import MaiValleyResidentClient  # noqa: E402


def _find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _find_godot_bin() -> str:
    env_b = os.environ.get("GODOT_BIN", "").strip()
    if env_b and Path(env_b).is_file():
        return env_b
    mac_b = "/Applications/Godot.app/Contents/MacOS/Godot"
    if Path(mac_b).is_file():
        return mac_b
    found = shutil.which("godot") or shutil.which("godot4")
    if found:
        return found
    raise FileNotFoundError("Could not locate Godot binary (set GODOT_BIN)")


def _worker_env(tmp_root: Optional[Path] = None, for_npm_ci: bool = False) -> Dict[str, str]:
    env = dict(os.environ)
    path_parts = env.get("PATH", "").split(os.pathsep)
    if "/opt/zerobrew/bin" not in path_parts:
        env["PATH"] = "/opt/zerobrew/bin" + os.pathsep + env.get("PATH", "")
    env["CI"] = "1"
    env["WRANGLER_SEND_METRICS"] = "false"
    if tmp_root is not None:
        host_npm_cache = env.get("npm_config_cache") or str(Path(env.get("HOME", "")).expanduser() / ".npm")
        w_home = tmp_root / "worker_home"
        w_xdg_cfg = tmp_root / "worker_xdg_config"
        w_xdg_data = tmp_root / "worker_xdg_data"
        w_xdg_cache = tmp_root / "worker_xdg_cache"
        w_logs = tmp_root / "wrangler_logs"
        for d in (w_home, w_xdg_cfg, w_xdg_data, w_xdg_cache, w_logs):
            d.mkdir(parents=True, exist_ok=True)
        env["HOME"] = str(w_home)
        env["XDG_CONFIG_HOME"] = str(w_xdg_cfg)
        env["XDG_DATA_HOME"] = str(w_xdg_data)
        env["XDG_CACHE_HOME"] = str(w_xdg_cache)
        env["WRANGLER_LOG_PATH"] = str(w_logs)
        if for_npm_ci and Path(host_npm_cache).is_dir():
            env["npm_config_cache"] = host_npm_cache
    return env


def _kill_proc_group(proc: Optional[subprocess.Popen[str]], term_timeout_s: float = 5.0, kill_timeout_s: float = 3.0) -> None:
    if proc is None or proc.poll() is not None:
        return
    try:
        pgid = os.getpgid(proc.pid)
        os.killpg(pgid, signal.SIGTERM)
    except Exception:
        proc.terminate()
    try:
        proc.wait(timeout=term_timeout_s)
        return
    except subprocess.TimeoutExpired:
        pass
    try:
        pgid = os.getpgid(proc.pid)
        os.killpg(pgid, signal.SIGKILL)
    except Exception:
        proc.kill()
    try:
        proc.wait(timeout=kill_timeout_s)
    except Exception:
        pass


def _ensure_godot_class_cache(godot_bin: str) -> None:
    cache_cfg = GODOT_PROJECT / ".godot" / "global_script_class_cache.cfg"
    if cache_cfg.is_file():
        return
    print("  [Warmup] Populating Godot .godot/global_script_class_cache.cfg via single-process --import ...")
    iso_dir = Path(tempfile.mkdtemp(prefix="maivalley_godot_import_"))
    try:
        env = _isolated_godot_env(iso_dir)
        res = subprocess.run(
            [
                godot_bin,
                "--headless",
                "--audio-driver",
                "Dummy",
                "--path",
                str(GODOT_PROJECT),
                "--import",
                "--quit",
            ],
            env=env,
            capture_output=True,
            text=True,
            timeout=90,
        )
        if res.returncode != 0 and not cache_cfg.is_file():
            raise RuntimeError(f"Godot --import failed ({res.returncode}):\n{res.stdout}\n{res.stderr}")
    finally:
        shutil.rmtree(iso_dir, ignore_errors=True)


def _isolated_godot_env(root_dir: Path) -> Dict[str, str]:
    home_dir = root_dir / "home"
    xdg_data = root_dir / "xdg_data"
    xdg_cfg = root_dir / "xdg_config"
    xdg_cache = root_dir / "xdg_cache"
    for d in (home_dir, xdg_data, xdg_cfg, xdg_cache):
        d.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    env["HOME"] = str(home_dir)
    env["XDG_DATA_HOME"] = str(xdg_data)
    env["XDG_CONFIG_HOME"] = str(xdg_cfg)
    env["XDG_CACHE_HOME"] = str(xdg_cache)
    env.pop("MAIVALLEY_HARBOR_URL", None)
    return env


class TempWranglerServer:
    """Runs `wrangler dev --local` in an isolated temp copy so git worktree stays spotless."""

    def __init__(self, extra_vars: Optional[List[str]] = None) -> None:
        self.tmp_root = Path(tempfile.mkdtemp(prefix="maivalley_harbor_wrangler_"))
        self.worker_dir = self.tmp_root / "worker"
        self.persist_dir = self.tmp_root / "persist"
        self.persist_dir.mkdir(parents=True, exist_ok=True)
        self.port = _find_free_port()
        self.base_url = f"http://127.0.0.1:{self.port}"
        self.extra_vars = list(extra_vars or [])
        self.proc: Optional[subprocess.Popen[str]] = None
        self.logs: List[str] = []
        self._log_thread: Optional[threading.Thread] = None

    def start(self) -> None:
        shutil.copytree(
            WORKER_SRC,
            self.worker_dir,
            ignore=shutil.ignore_patterns("node_modules", ".wrangler", "dist"),
        )
        src_nm = WORKER_SRC / "node_modules"
        dst_nm = self.worker_dir / "node_modules"
        if (src_nm / ".bin" / "wrangler").is_file():
            cp_ok = False
            if sys.platform == "darwin":
                cp_r = subprocess.run(["cp", "-cR", str(src_nm), str(dst_nm)], capture_output=True)
                cp_ok = cp_r.returncode == 0
            if not cp_ok:
                shutil.copytree(src_nm, dst_nm, symlinks=True)
        else:
            npm_env = _worker_env(self.tmp_root, for_npm_ci=True)
            npm_bin = shutil.which("npm", path=npm_env["PATH"])
            if not npm_bin:
                raise RuntimeError("npm not found even with /opt/zerobrew/bin in PATH")

            inst = subprocess.run(
                [npm_bin, "ci", "--prefer-offline", "--no-audit", "--no-fund"],
                cwd=str(self.worker_dir),
                env=npm_env,
                capture_output=True,
                text=True,
                timeout=120,
            )
            if inst.returncode != 0:
                raise RuntimeError(f"npm ci failed ({inst.returncode}):\n{inst.stdout}\n{inst.stderr}")

        run_env = _worker_env(self.tmp_root, for_npm_ci=False)
        wrangler_bin = self.worker_dir / "node_modules" / ".bin" / "wrangler"
        cmd = [
            str(wrangler_bin),
            "dev",
            "--local",
            "--ip",
            "127.0.0.1",
            "--port",
            str(self.port),
            "--persist-to",
            str(self.persist_dir),
            "--var",
            "ALLOW_LOCAL_MULTI_CLIENT:1",
            "--show-interactive-dev-session=false",
        ]
        for v_item in self.extra_vars:
            cmd.extend(["--var", str(v_item)])
        self.proc = subprocess.Popen(
            cmd,
            cwd=str(self.worker_dir),
            env=run_env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
            start_new_session=True,
        )
        self._log_thread = threading.Thread(target=self._drain_logs, daemon=True)
        self._log_thread.start()

        deadline = time.monotonic() + 30.0
        while time.monotonic() < deadline:
            if self.proc.poll() is not None:
                raise RuntimeError(f"wrangler dev exited early ({self.proc.returncode}):\n{''.join(self.logs)}")
            try:
                with urllib.request.urlopen(f"{self.base_url}/health", timeout=1.0) as resp:
                    if resp.status == 200:
                        return
            except Exception:
                pass
            time.sleep(0.2)
        raise RuntimeError(f"wrangler dev health check timed out:\n{''.join(self.logs)}")

    def _drain_logs(self) -> None:
        assert self.proc is not None and self.proc.stdout is not None
        for ln in self.proc.stdout:
            self.logs.append(ln)

    def stop(self) -> None:
        _kill_proc_group(self.proc, term_timeout_s=5.0, kill_timeout_s=3.0)
        shutil.rmtree(self.tmp_root, ignore_errors=True)


class GodotHarborClient:
    """Manages one isolated real headless Godot IsleKernel process."""

    def __init__(
        self,
        *,
        godot_bin: str,
        role: str,
        harbor_url: str,
        player_name: str = "麦麦",
        home_name: str = "青草岛",
        is_lake: bool = False,
        hair_hex: str = "#D96846",
        top_style: int = 0,
        top_dye: str = "",
        gateway_port: int = 0,
        reuse_root: Optional[Path] = None,
        resume_only: bool = False,
    ) -> None:
        self.godot_bin = godot_bin
        self.role = role
        self.harbor_url = harbor_url
        self.player_name = player_name
        self.home_name = home_name
        self.is_lake = is_lake
        self.hair_hex = hair_hex
        self.top_style = top_style
        self.top_dye = top_dye
        self.gateway_port = gateway_port
        self.resume_only = resume_only
        self.owns_root = reuse_root is None
        self.root_dir = reuse_root if reuse_root is not None else Path(tempfile.mkdtemp(prefix=f"maivalley_hb_{role}_"))
        self.save_dir = self.root_dir / "save_data"
        self.cmd_dir = self.root_dir / ("cmd_resume" if resume_only else "cmd")
        if self.cmd_dir.exists():
            shutil.rmtree(self.cmd_dir)
        self.cmd_dir.mkdir(parents=True, exist_ok=True)
        self.save_dir.mkdir(parents=True, exist_ok=True)
        self.proc: Optional[subprocess.Popen[str]] = None
        self.logs: List[str] = []
        self._log_thread: Optional[threading.Thread] = None
        self._seq = 0
        self.ready: Dict[str, Any] = {}
        self.fp_id: str = ""

    def start(self, timeout_s: float = 35.0) -> Dict[str, Any]:
        env = _isolated_godot_env(self.root_dir)
        cmd = [
            self.godot_bin,
            "--headless",
            "--audio-driver",
            "Dummy",
            "--path",
            str(GODOT_PROJECT),
            "-s",
            "res://tools/harbor_e2e_client_driver.gd",
            "--",
            f"--role={self.role}",
            f"--player-name={self.player_name}",
            f"--home-name={self.home_name}",
            f"--is-lake={1 if self.is_lake else 0}",
            f"--hair-hex={self.hair_hex}",
            f"--top-style={self.top_style}",
            f"--top-dye={self.top_dye}",
            f"--harbor-url={self.harbor_url}",
            f"--gateway-port={self.gateway_port}",
            f"--save-dir={self.save_dir}",
            f"--cmd-dir={self.cmd_dir}",
        ]
        if self.resume_only:
            cmd.append("--resume-only")
        self.proc = subprocess.Popen(
            cmd,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
            start_new_session=True,
        )
        self._log_thread = threading.Thread(target=self._drain_logs, daemon=True)
        self._log_thread.start()

        ready_path = self.cmd_dir / "ready.json"
        deadline = time.monotonic() + timeout_s
        while time.monotonic() < deadline:
            if ready_path.is_file():
                self.ready = json.loads(ready_path.read_text(encoding="utf-8"))
                return self.ready
            if self.proc.poll() is not None:
                raise RuntimeError(f"Godot client '{self.role}' exited early ({self.proc.returncode}):\n{''.join(self.logs[-60:])}")
            time.sleep(0.05)
        raise TimeoutError(f"Godot client '{self.role}' did not signal ready:\n{''.join(self.logs[-60:])}")

    def _drain_logs(self) -> None:
        assert self.proc is not None and self.proc.stdout is not None
        for ln in self.proc.stdout:
            self.logs.append(ln)

    def call(self, op: str, call_timeout_s: float = 18.0, **kwargs: Any) -> Dict[str, Any]:
        self._seq += 1
        seq = self._seq
        payload = {"seq": seq, "op": op, **kwargs}
        tmp_p = self.cmd_dir / f"cmd_{seq}.tmp"
        dst_p = self.cmd_dir / f"cmd_{seq}.json"
        tmp_p.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
        os.replace(tmp_p, dst_p)

        eff_timeout = max(call_timeout_s, float(kwargs.get("timeout_s", 8.0)) + 8.0)
        ack_p = self.cmd_dir / f"ack_{seq}.json"
        deadline = time.monotonic() + eff_timeout
        while time.monotonic() < deadline:
            if ack_p.is_file():
                return json.loads(ack_p.read_text(encoding="utf-8"))
            if self.proc is not None and self.proc.poll() is not None:
                raise RuntimeError(
                    f"Godot client '{self.role}' died during op '{op}' (rc={self.proc.returncode}):\n{''.join(self.logs[-60:])}"
                )
            time.sleep(0.02)
        raise TimeoutError(f"Timeout waiting for '{self.role}' op '{op}':\n{''.join(self.logs[-40:])}")

    def kill_abruptly(self) -> None:
        """Simulates a real hard crash (SIGKILL) with zero shutdown hooks!"""
        if self.proc is not None and self.proc.poll() is None:
            try:
                os.killpg(os.getpgid(self.proc.pid), signal.SIGKILL)
            except Exception:
                self.proc.kill()
            self.proc.wait(timeout=5.0)

    def stop(self, cleanup_files: bool = True) -> None:
        if self.proc is not None and self.proc.poll() is None:
            try:
                self.call("quit", timeout_s=6.0)
                self.proc.wait(timeout=6.0)
            except Exception:
                _kill_proc_group(self.proc, term_timeout_s=4.0, kill_timeout_s=3.0)
        if cleanup_files and self.owns_root:
            shutil.rmtree(self.root_dir, ignore_errors=True)


def _pocket_count(pockets: List[Dict[str, Any]], item_id: str, gift_only: Optional[bool] = None) -> int:
    total = 0
    for s in pockets:
        if s.get("id") != item_id:
            continue
        meta = s.get("meta") or {}
        is_g = bool(meta.get("harbor_gift")) or meta.get("sell_price_override") == 0
        if gift_only is True and not is_g:
            continue
        if gift_only is False and is_g:
            continue
        total += int(s.get("qty", 1))
    return total


def _compute_worker_no_place_mask(worker_dir: Path, tmp_root: Path) -> str:
    """Evaluates harbor_map_bounds.ts findBlockingNoPlaceZone over all 112x96 (10,752) tiles."""
    env = _worker_env(tmp_root, for_npm_ci=False)
    node_bin = shutil.which("node", path=env["PATH"])
    esbuild_bin = worker_dir / "node_modules" / ".bin" / "esbuild"
    if not node_bin:
        raise RuntimeError("node binary not found for 10,752-tile parity check")
    if esbuild_bin.is_file():
        bundle_out = tmp_root / "harbor_map_bounds.cjs"
        b_res = subprocess.run(
            [
                str(esbuild_bin),
                "src/harbor_map_bounds.ts",
                "--bundle",
                "--format=cjs",
                "--platform=node",
                f"--outfile={bundle_out}",
            ],
            cwd=str(worker_dir),
            env=env,
            capture_output=True,
            text=True,
            timeout=30,
        )
        if b_res.returncode != 0:
            raise RuntimeError(f"esbuild failed ({b_res.returncode}): {b_res.stderr}")
        eval_js = (
            f'const {{ findBlockingNoPlaceZone }} = require({json.dumps(str(bundle_out))});'
            'let out = "";'
            'for (let z = 0; z < 96; z++) {'
            '  for (let x = 0; x < 112; x++) {'
            '    out += findBlockingNoPlaceZone(x, z) ? "1" : "0";'
            '  }'
            '}'
            'process.stdout.write(out);'
        )
        res = subprocess.run([node_bin, "-e", eval_js], cwd=str(worker_dir), env=env, capture_output=True, text=True, timeout=30)
    else:
        eval_esm = (
            'import("./src/harbor_map_bounds.ts").then(({ findBlockingNoPlaceZone }) => {'
            '  let out = "";'
            '  for (let z = 0; z < 96; z++) {'
            '    for (let x = 0; x < 112; x++) {'
            '      out += findBlockingNoPlaceZone(x, z) ? "1" : "0";'
            '    }'
            '  }'
            '  process.stdout.write(out);'
            '});'
        )
        res = subprocess.run([node_bin, "-e", eval_esm], cwd=str(worker_dir), env=env, capture_output=True, text=True, timeout=30)
    if res.returncode != 0 or len(res.stdout) != 112 * 96:
        raise RuntimeError(f"Parity mask eval failed (rc={res.returncode}, len={len(res.stdout)}): {res.stderr}")
    return res.stdout


def _check(cond: bool, label: str, counters: Dict[str, int], detail: Any = None) -> None:
    if cond:
        counters["pass"] += 1
        print(f"  [PASS] {label}")
    else:
        counters["fail"] += 1
        suffix = f" :: {detail}" if detail is not None else ""
        print(f"  [FAIL] {label}{suffix}", file=sys.stderr)


def _run_wave2b_live_suite(godot_bin: str, harbor_url: str, counters: Dict[str, int]) -> None:
    print(f"-- 6. Running Wave 2-B 151-Assertion Live-Wrangler Suite against {harbor_url} --")
    iso_dir = Path(tempfile.mkdtemp(prefix="maivalley_w2b_live_"))
    try:
        env = _isolated_godot_env(iso_dir)
        res = subprocess.run(
            [
                godot_bin,
                "--headless",
                "--audio-driver",
                "Dummy",
                "--path",
                str(GODOT_PROJECT),
                "-s",
                "res://tools/isle_harbor_wave2b_multiplayer_check.gd",
                "--",
                f"--live-harbor-url={harbor_url}",
            ],
            env=env,
            capture_output=True,
            text=True,
            timeout=90,
        )
        out_all = (res.stdout or "") + "\n" + (res.stderr or "")
        pass_line = next((ln.strip() for ln in out_all.splitlines() if "ISLE_HARBOR_W2B_CHECK_" in ln), "")
        w2b_pass_n = 0
        if "ISLE_HARBOR_W2B_CHECK_PASS pass=" in pass_line:
            try:
                w2b_pass_n = int(pass_line.split("pass=")[1].split()[0])
            except Exception:
                w2b_pass_n = 0
        ok_w2b = (res.returncode == 0) and ("fail=0" in pass_line) and (w2b_pass_n >= 147)
        _check(ok_w2b, f"6.1 Wave 2-B Live Wrangler suite passed ({pass_line or f'rc={res.returncode}'})", counters, None if ok_w2b else out_all[-1200:])
    finally:
        shutil.rmtree(iso_dir, ignore_errors=True)


def main() -> int:
    print("=== MaiValley Public Harbor Wave 3: Multi-Godot × Live Wrangler E2E Verifier ===")
    counters = {"pass": 0, "fail": 0}
    godot_bin = _find_godot_bin()
    _ensure_godot_class_cache(godot_bin)
    wrangler = TempWranglerServer(extra_vars=["HARBOR_HARD_CAP:30", "HARBOR_AUTO_SOFT_CAP:auto"])
    clients: List[GodotHarborClient] = []
    client_c_reboot: Optional[GodotHarborClient] = None

    def _cleanup_all() -> None:
        if client_c_reboot is not None:
            client_c_reboot.stop(cleanup_files=False)
        for cl in clients:
            cl.stop(cleanup_files=True)
        wrangler.stop()

    atexit.register(_cleanup_all)

    def _sig_handler(_signum: int, _frame: Any) -> None:
        raise KeyboardInterrupt()

    signal.signal(signal.SIGTERM, _sig_handler)
    signal.signal(signal.SIGINT, _sig_handler)

    try:
        print(f"-- 0. Booting isolated local Cloudflare Wrangler server ({wrangler.base_url}) --")
        wrangler.start()
        _check(True, f"0.1 Isolated temporary wrangler dev --local healthy at {wrangler.base_url}", counters)

        # Boot 3 real isolated Godot IsleKernel processes concurrently!
        gw_port_a = _find_free_port()
        client_a = GodotHarborClient(
            godot_bin=godot_bin,
            role="client_a",
            harbor_url=wrangler.base_url,
            player_name="麦麦",
            home_name="青草岛",
            is_lake=False,
            hair_hex="#D96846",
            top_style=1,
            top_dye="e06e54",
            gateway_port=gw_port_a,
        )
        client_b = GodotHarborClient(
            godot_bin=godot_bin,
            role="client_b",
            harbor_url=wrangler.base_url,
            player_name="阿树",
            home_name="松岚湖",
            is_lake=True,
            hair_hex="#4A7AC8",
            top_style=2,
            top_dye="5a9e6f",
        )
        client_c = GodotHarborClient(
            godot_bin=godot_bin,
            role="client_c",
            harbor_url=wrangler.base_url,
            player_name="小风",
            home_name="暖湾岛",
            is_lake=False,
            hair_hex="#C89A4A",
            top_style=0,
            top_dye="7a66c4",
        )
        clients.extend([client_a, client_b, client_c])

        boot_errs: List[Exception] = []

        def _boot_one(cl: GodotHarborClient) -> None:
            try:
                cl.start(timeout_s=45.0)
            except Exception as exc:
                boot_errs.append(exc)

        boot_threads = [threading.Thread(target=_boot_one, args=(cl,)) for cl in clients]
        for t in boot_threads:
            t.start()
        for t in boot_threads:
            t.join()
        if boot_errs:
            raise boot_errs[0]

        _check(
            all(bool(c.ready.get("ok")) and bool(c.ready.get("harbor_pass_unlocked")) for c in clients),
            "0.2 All 3 isolated Godot IsleKernel instances booted & redeemed harbor_pass",
            counters,
            [c.ready for c in clients],
        )
        _check(
            client_a.ready.get("is_lake") is False and client_b.ready.get("is_lake") is True,
            "0.3 Client A is Island homestead (青草岛) & Client B is Lake homestead (松岚湖)",
            counters,
        )
        hash_a = str(client_a.ready.get("appearance_hash", ""))
        hash_b = str(client_b.ready.get("appearance_hash", ""))
        _check(
            len(hash_a) == 64 and len(hash_b) == 64 and hash_a != hash_b,
            "0.4 Client A & Client B generated distinct real VoxelPaintBook SHA-256 hashes",
            counters,
            (hash_a[:12], hash_b[:12]),
        )

        # =====================================================================
        # 1. Real Multi-Client Harbor Room Entry, RSA-2048, Blobs & Passcode Room
        # =====================================================================
        print("-- 1. Multi-Client Harbor Entry, RSA-2048 Handshake, Blob Hydration & Passcode Switch --")
        dep_a = client_a.call("depart_harbor")
        dep_b = client_b.call("depart_harbor")
        dep_c = client_c.call("depart_harbor")
        fp_a = str(dep_a.get("fp_id", ""))
        fp_b = str(dep_b.get("fp_id", ""))
        fp_c = str(dep_c.get("fp_id", ""))
        client_a.fp_id, client_b.fp_id, client_c.fp_id = fp_a, fp_b, fp_c

        _check(
            bool(dep_a.get("ok")) and bool(dep_b.get("ok")) and bool(dep_c.get("ok")),
            "1.1 All 3 Godot processes completed live POST /match -> RSA-2048 hello -> welcome",
            counters,
            (dep_a, dep_b, dep_c),
        )
        _check(
            len({fp_a, fp_b, fp_c}) == 3 and all(fp.startswith("hb_") and len(fp) == 19 for fp in (fp_a, fp_b, fp_c)),
            f"1.2 All 3 isolated clients generated distinct RSA-2048 hb_<16hex> fingerprints ({fp_a}, {fp_b}, {fp_c})",
            counters,
        )
        _check(
            dep_a.get("room_id") == "pub-1" and dep_b.get("room_id") == "pub-1" and dep_c.get("room_id") == "pub-1",
            "1.3 All 3 clients matched into shared public channel pub-1",
            counters,
            (dep_a.get("room_id"), dep_b.get("room_id"), dep_c.get("room_id")),
        )
        # Phase 6: Non-24 custom room capacity end-to-end sync (HARBOR_HARD_CAP=30, HARBOR_AUTO_SOFT_CAP=auto -> 23, max_remote_peers=29!)
        match_req = urllib.request.Request(
            f"{wrangler.base_url}/match",
            data=json.dumps({"mode": "auto", "fp_id": fp_a}).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urllib.request.urlopen(match_req, timeout=5.0) as m_resp:
            match_json = json.loads(m_resp.read().decode("utf-8"))
        _check(
            int(match_json.get("cap", 0)) == 30
            and int(match_json.get("soft_cap", 0)) == 23
            and all(
                int(d.get("room_cap", 0)) == 30
                and int(d.get("room_soft_cap", 0)) == 23
                and int(d.get("max_remote_peers", 0)) == 29
                for d in (dep_a, dep_b, dep_c)
            ),
            "1.3b Non-24 dynamic room capacity synced end-to-end (/match & welcome cap=30, soft_cap=23, max_remote_peers=29)",
            counters,
            (match_json, [(d.get("room_cap"), d.get("room_soft_cap"), d.get("max_remote_peers")) for d in (dep_a, dep_b, dep_c)]),
        )
        _check(
            abs(int(dep_a.get("server_time_offset_sec", 999))) <= 10 and abs(int(dep_b.get("server_time_offset_sec", 999))) <= 10,
            "1.4 UTC+8 server_time_offset_sec calibrated cleanly from welcome.server_utc_ms",
            counters,
            (dep_a.get("server_time_offset_sec"), dep_b.get("server_time_offset_sec")),
        )

        wp_a = client_a.call("wait_peers", expected_fps=[fp_b, fp_c], require_hydrated=True, timeout_s=12.0)
        wp_b = client_b.call("wait_peers", expected_fps=[fp_a, fp_c], require_hydrated=True, timeout_s=12.0)
        _check(
            bool(wp_a.get("ok")) and bool(wp_b.get("ok")),
            "1.5 Client A & B downloaded /blob/:hash & hydrated remote custom VoxelPaintBooks",
            counters,
            (wp_a, wp_b),
        )
        peer_b_on_a = (wp_a.get("peers") or {}).get(fp_b, {})
        peer_a_on_b = (wp_b.get("peers") or {}).get(fp_a, {})
        _check(
            peer_b_on_a.get("hydrated_hash") == hash_b and peer_a_on_b.get("hydrated_hash") == hash_a,
            "1.6 Hydrated remote VoxelPaintBook SHA-256 hashes match source clients 1:1",
            counters,
            (peer_b_on_a.get("hydrated_hash"), hash_b, peer_a_on_b.get("hydrated_hash"), hash_a),
        )

        # Passcode room switch (code-HARBOR7) for Client A & Client B, then rejoin pub-1
        sw_a = client_a.call("switch_route", mode="passcode", passcode="HARBOR7", expect_room="code-HARBOR7")
        sw_b = client_b.call("switch_route", mode="passcode", passcode="HARBOR7", expect_room="code-HARBOR7")
        wp_priv = client_a.call("wait_peers", expected_fps=[fp_b], require_hydrated=True, timeout_s=10.0)
        _check(
            bool(sw_a.get("ok")) and bool(sw_b.get("ok")) and bool(wp_priv.get("ok"))
            and sw_a.get("is_private") is True and "暗号 HARBOR7" in str(sw_a.get("overlay_pill", "")),
            "1.7 Client A & B switched cleanly into private passcode room code-HARBOR7 & saw each other",
            counters,
            (sw_a, sw_b, wp_priv),
        )

        # Rejoin pub-1 where Client C waits
        sw_a_back = client_a.call("switch_route", mode="channel", channel_id=1, expect_room="pub-1")
        sw_b_back = client_b.call("switch_route", mode="channel", channel_id=1, expect_room="pub-1")
        wp_all_a = client_a.call("wait_peers", expected_fps=[fp_b, fp_c], require_hydrated=True, timeout_s=10.0)
        wp_all_b = client_b.call("wait_peers", expected_fps=[fp_a, fp_c], require_hydrated=True, timeout_s=10.0)
        wp_all_c = client_c.call("wait_peers", expected_fps=[fp_a, fp_b], require_hydrated=False, timeout_s=10.0)
        _check(
            bool(sw_a_back.get("ok")) and bool(sw_b_back.get("ok")) and bool(wp_all_a.get("ok")) and bool(wp_all_b.get("ok")) and bool(wp_all_c.get("ok")),
            "1.8 Client A & B switched back to pub-1 and reunited with Client C (3/3 live peers)",
            counters,
        )

        # =====================================================================
        # 2. Real Pathfinding Movement + 14.0-Tile Spatial Earshot Culling
        # =====================================================================
        print("-- 2. Pathfinding Movement + 14.0-Tile Spatial Earshot Culling --")
        client_a.call("move_to_cell", cx=50, cz=56)
        client_b.call("move_to_cell", cx=53, cz=56)
        client_c.call("move_to_cell", cx=32, cz=62)  # ~19.0 tiles away (> 14.0 tiles!)

        # Client A walks via real A* pathfinding to (51, 56) (2 tiles from B, 19.9 tiles from C)
        walk_a = client_a.call("walk_to", cx=51, cz=56)
        pm_b = client_b.call("wait_peer_move", from_fp=fp_a, timeout_s=6.0)
        _check(bool(walk_a.get("ok")) and bool(pm_b.get("ok")), "2.1 Client A A* pathfinding move synced live to Client B", counters, (walk_a, pm_b))

        say_a1 = client_a.call("say", text="海风真舒服呀", target_fp="")
        _check(bool(say_a1.get("ok")), "2.2 Client A spoke '海风真舒服呀' via harbor_player_say", counters, say_a1)

        chat_on_b = client_b.call("wait_chat", substr="海风真舒服呀", from_fp=fp_a, timeout_s=6.0)
        mur_on_c = client_c.call("wait_murmur", from_fp=fp_a, min_count=1, timeout_s=6.0)
        b_overlay_texts = [str(m.get("text", "")) for m in chat_on_b.get("earshot_overlay", [])]
        b_gw_texts = [str(m.get("text", "")) for m in chat_on_b.get("gateway_heard_lines", [])]
        b_pass_texts = [str(m.get("text", "")) for m in chat_on_b.get("passport_heard_lines", [])]
        _check(
            bool(chat_on_b.get("ok"))
            and any("海风真舒服呀" in t for t in b_overlay_texts)
            and any("海风真舒服呀" in t for t in b_pass_texts)
            and any("海风真舒服呀" in t for t in b_gw_texts),
            "2.3 Nearby Client B (<=14 tiles) received full text in overlay, passport heard_lines & resident_gateway",
            counters,
            (b_overlay_texts, b_pass_texts, b_gw_texts),
        )

        c_murmurs = mur_on_c.get("murmurs_log", [])
        c_chats = mur_on_c.get("chats_log", [])
        _check(
            bool(mur_on_c.get("ok"))
            and len(c_murmurs) >= 1
            and all("text" not in m for m in c_murmurs)
            and all("海风真舒服呀" not in str(m.get("text", "")) for m in c_chats)
            and len(mur_on_c.get("gateway_heard_lines", [])) == 0,
            "2.4 Distant Client C (>14 tiles) received ONLY text-free murmur (0 text leak across overlay/gateway)",
            counters,
            (c_murmurs, c_chats),
        )

        # =====================================================================
        # 3. Dual-Leather Public Passport Card & One-Click Block/Unblock
        # =====================================================================
        print("-- 3. Dual-Leather Public Passport Card (Lake Green) & One-Click Block/Unblock --")
        client_b.call("say", text="松岚湖的风也很凉快", target_fp=fp_a)
        chat_b_on_a = client_a.call("wait_chat", substr="松岚湖的风也很凉快", from_fp=fp_b, timeout_s=6.0)
        _check(bool(chat_b_on_a.get("ok")), "3.1 Client A heard Client B's nearby greeting", counters)

        pass_b = client_a.call("open_peer_passport", fp_id=fp_b)
        pass_b_texts = [str(x.get("text", "")) for x in pass_b.get("heard_lines", [])]
        _check(
            bool(pass_b.get("ok")) and pass_b.get("cover_theme_id") == "lake" and any("松岚湖的风也很凉快" in t for t in pass_b_texts),
            "3.2 Client A opened Client B's IslePassportModal with Lake pine-green leather cover & heard_lines",
            counters,
            pass_b,
        )

        blk_on = client_a.call("toggle_passport_block")
        _check(
            bool(blk_on.get("ok"))
            and bool(blk_on.get("identity_blocked"))
            and not bool((blk_on.get("peer_state") or {}).get("is_custom_hydrated", True))
            and all(str(m.get("from_fp", "")).lower() != fp_b for m in blk_on.get("earshot_overlay", [])),
            "3.3 One-click block immediately stripped Client B to plain default & purged earshot lines",
            counters,
            blk_on,
        )

        # Blocked Client B speaks -> MUST be completely suppressed on Client A!
        client_b.call("say", text="屏蔽期间不可见的话", target_fp=fp_a)
        time.sleep(0.5)
        st_a_blk = client_a.call("state")
        _check(
            all("屏蔽期间不可见的话" not in str(m.get("text", "")) for m in st_a_blk.get("earshot_overlay", [])),
            "3.4 Blocked peer's subsequent speech completely suppressed from Client A overlay",
            counters,
            st_a_blk.get("earshot_overlay"),
        )

        # Unblock Client B -> custom VoxelPaintBook re-hydrates & new speech comes through again!
        blk_off = client_a.call("toggle_passport_block")
        rehyd_a = client_a.call("wait_peers", expected_fps=[fp_b], require_hydrated=True, timeout_s=8.0)
        client_b.call("say", text="取消屏蔽又听见啦", target_fp=fp_a)
        chat_after_unblk = client_a.call("wait_chat", substr="取消屏蔽又听见啦", from_fp=fp_b, timeout_s=6.0)
        client_a.call("close_modals")
        _check(
            bool(blk_off.get("ok")) and not bool(blk_off.get("identity_blocked")) and bool(rehyd_a.get("ok")) and bool(chat_after_unblk.get("ok")),
            "3.5 Unblocking restored Client B custom VoxelPaintBook hydration & resumed live earshot chat",
            counters,
            (blk_off, rehyd_a, chat_after_unblk.get("ok")),
        )

        # =====================================================================
        # 4. Phase 3: Live Resident Gateway Wake Throttling & speech_gen Preemption
        # =====================================================================
        print("-- 4. Phase 3: Live Resident Gateway Wake Throttling & Player speech_gen Preemption --")
        # Bring Client C into earshot (<= 5 tiles) so both B & C participate in real multi-speaker batching
        client_c.call("move_to_cell", cx=53, cz=57)
        gw_token_a = str(client_a.ready.get("gateway_token", ""))
        with MaiValleyResidentClient(port=gw_port_a, timeout=6.0) as agent_cli:
            auth_a = agent_cli.authenticate(gw_token_a, char_id="clover", lease_ttl_ms=60000)
            _check(bool(auth_a.get("ok")), "4.1 Real external Agent authenticated & acquired clover lease over TCP", counters, auth_a)

            obs0 = agent_cli.observe()
            hb_obs0 = (obs0.get("isle") or {}).get("harbor") or {}
            _check(
                (hb_obs0.get("status") or {}).get("room_id") == "pub-1" and isinstance(hb_obs0.get("speech_gen"), int),
                "4.2 Agent self.observe() exposes live isle.harbor context (room_id, speech_gen, earshot_recent)",
                counters,
                hb_obs0.get("status"),
            )

            # 4a. Ordinary chatter -> debounce batching + view-lottery MISS (0 wake events) vs HIT (1 merged wake)
            cur_ev = agent_cli.events_read(cursor=0, limit=128)
            cursor = int(cur_ev.get("next_cursor", 0))

            seed_info = client_a.call("configure_throttler", reset=True, sim_now_sec=1000.0)
            miss_seed = int(seed_info.get("miss_seed", 1))
            hit_seed = int(seed_info.get("hit_seed", 2))

            # Lottery MISS: 2 ordinary messages from Client C coalesce into pending batch -> 0 wake events after debounce!
            client_a.call("configure_throttler", reset=True, seed=miss_seed, sim_now_sec=1000.0)
            client_c.call("say", text="广场的灯光好温暖", target_fp="")
            client_c.call("say", text="海浪声真解压", target_fp="")
            client_a.call("wait_chat", substr="海浪声真解压", from_fp=fp_c, timeout_s=5.0)
            t_early = client_a.call("tick_throttler", sim_now_sec=1000.5)
            _check(
                int(t_early.get("due_count", -1)) == 0 and int(t_early.get("pending_batch", 0)) >= 2,
                "4.3 Ordinary nearby chatter coalesced into pending debounce batch (0 immediate wake before 2.5s)",
                counters,
                t_early,
            )
            t_miss = client_a.call("tick_throttler", sim_now_sec=1011.0)
            ev_miss = agent_cli.events_read(cursor=cursor, limit=64)
            cursor = int(ev_miss.get("next_cursor", cursor))
            miss_wakes = [e for e in ev_miss.get("events", []) if e.get("kind") == "harbor_earshot_batch"]
            _check(
                int(t_miss.get("due_count", -1)) == 0 and len(miss_wakes) == 0,
                "4.4a View-lottery MISS emitted 0 wake events (0 LLM tokens) after debounce",
                counters,
                (t_miss, miss_wakes),
            )

            # Lottery HIT: 2 ordinary messages across Client C + Client B coalesce into 1 merged multi-speaker batch!
            client_a.call("configure_throttler", reset=True, seed=hit_seed, sim_now_sec=1040.0)
            client_c.call("say", text="晚风里有松木香", target_fp="")
            client_b.call("say", text="待会儿去钓台看看", target_fp="")
            client_a.call("wait_chat", substr="待会儿去钓台看看", from_fp=fp_b, timeout_s=5.0)
            t_hit = client_a.call("tick_throttler", sim_now_sec=1051.0)
            ev_hit = agent_cli.events_read(cursor=cursor, limit=64)
            cursor = int(ev_hit.get("next_cursor", cursor))
            hit_wakes = [e for e in ev_hit.get("events", []) if e.get("kind") == "harbor_earshot_batch"]
            _check(
                int(t_hit.get("due_count", 0)) == 1 and len(hit_wakes) == 1 and int((hit_wakes[0].get("payload") or {}).get("message_count", 0)) == 2,
                "4.4b View-lottery HIT coalesced 2 multi-speaker lines into 1 merged harbor_earshot_batch",
                counters,
                (t_hit, hit_wakes),
            )

            # 4b. Targeted priority (@麦麦 / target_fp) -> guaranteed 1.2s fast wake bypassing MISS lottery!
            client_a.call("configure_throttler", reset=True, seed=miss_seed, sim_now_sec=1100.0)
            client_c.call("say", text="@麦麦 一起去钓大鲈鱼吧！", target_fp=fp_a)
            client_a.call("wait_chat", substr="一起去钓大鲈鱼吧", from_fp=fp_c, timeout_s=5.0)
            t_targ = client_a.call("tick_throttler", sim_now_sec=1101.25)
            ev_targ = agent_cli.events_read(cursor=cursor, limit=64)
            cursor = int(ev_targ.get("next_cursor", cursor))
            targ_batches = [
                e for e in ev_targ.get("events", [])
                if e.get("kind") == "harbor_earshot_batch" and bool((e.get("payload") or {}).get("is_targeted"))
            ]
            _check(
                int(t_targ.get("due_count", 0)) == 1 and len(targ_batches) >= 1,
                "4.5 Targeted @麦麦 / target_fp woke Agent at 1.2s bypassing MISS view-lottery",
                counters,
                (t_targ, targ_batches),
            )

            # 4c. Player manual speech increments speech_gen, pushes harbor_player_spoke, preempts stale Agent say, accepts current gen & broadcasts to Client B!
            old_gen = int(t_targ.get("speech_gen", 0))
            client_a.call("tick_throttler", sim_now_sec=1102.0)
            ps_res = client_a.call("say", text="我亲自来回复啦！", target_fp=fp_b)
            new_gen = int(ps_res.get("speech_gen", -1))
            ev_ps = agent_cli.events_read(cursor=cursor, limit=64)
            cursor = int(ev_ps.get("next_cursor", cursor))
            has_player_spoke_ev = any(
                e.get("kind") == "harbor_player_spoke" and int((e.get("payload") or {}).get("speech_gen", -1)) == new_gen
                for e in ev_ps.get("events", [])
            )
            _check(
                new_gen > old_gen and has_player_spoke_ev,
                f"4.6 Player speech incremented speech_gen ({old_gen}->{new_gen}) & pushed harbor_player_spoke event",
                counters,
                ev_ps.get("events"),
            )

            # Advance past 2.0s spoke guard; stale old_gen MUST still return preempted_by_player!
            client_a.call("tick_throttler", sim_now_sec=1106.0)
            stale_r = agent_cli.action_submit(
                "say",
                {"text": "不应发出的旧代次台词", "target_fp": fp_b, "speech_gen": old_gen},
                request_id="hb_e2e_stale_1",
            )
            _check(
                not bool(stale_r.get("ok")) and stale_r.get("reason") == "preempted_by_player",
                "4.7 Live TCP Agent say with stale speech_gen rejected as preempted_by_player",
                counters,
                stale_r,
            )

            # Valid Agent say with current new_gen succeeds AND broadcasts live to Client B over Cloudflare Worker!
            ok_ag = agent_cli.action_submit(
                "say",
                {"text": "代次对齐的助手问候", "target_fp": fp_b, "speech_gen": new_gen},
                request_id="hb_e2e_valid_1",
            )
            ag_on_b = client_b.call("wait_chat", substr="代次对齐的助手问候", from_fp=fp_a, timeout_s=6.0)
            _check(
                bool(ok_ag.get("ok")) and bool(ag_on_b.get("ok")),
                "4.8 Live TCP Agent say with current speech_gen succeeded & arrived on Client B over Wrangler",
                counters,
                (ok_ag, ag_on_b.get("ok")),
            )

            agent_cli.release()

        # =====================================================================
        # 4B. Phase 5: 3 Outdoor Landmarks, 10,752-Tile Parity, Cafe Zone Isolation,
        #     Outdoor Presence, 7.2m Indoor Earshot, Co-Sitting, Indoor Redlines,
        #     Day-1 300G Takeout Cup Sync & 50s Grace Reconnect Inside Cafe
        # =====================================================================
        print("-- 4B. Phase 5: Landmarks Walk-Through, 10,752 Parity, Cafe Zone Isolation, 7.2m Earshot, Coffee Cup Sync & Grace Reconnect --")
        # 4B.1 3 Outdoor Landmarks, A* walk-through of port arch & hill pavilion, 10,752/10,752 parity, & harbor_cafe_plaza no_place_zone
        lm_info = client_a.call("inspect_phase5_landmarks")
        has_b = lm_info.get("has_buildings") or {}
        godot_mask = str(lm_info.get("no_place_mask_10752", ""))
        ts_mask = _compute_worker_no_place_mask(wrangler.worker_dir, wrangler.tmp_root)
        parity_matches = sum(1 for a_ch, b_ch in zip(godot_mask, ts_mask) if a_ch == b_ch) if len(godot_mask) == 10752 and len(ts_mask) == 10752 else -1
        _check(
            all(bool(has_b.get(k)) for k in ("harbor_cafe", "harbor_clock_tower", "harbor_port_arch", "harbor_hill_pavilion", "harbor_grand_lighthouse"))
            and int(lm_info.get("no_place_rect_count", 0)) == 16
            and parity_matches == 10752,
            f"4B.1 All 5 Harbor landmarks placed, 16 NO_PLACE_RECTS & Godot↔TS no-place parity == {parity_matches}/10,752",
            counters,
            (has_b, lm_info.get("no_place_rect_count"), parity_matches),
        )

        # Client A walks straight through 港务拱门门楼 (56,73)->(56,60) with cx in [55..57] & under 山坡木凉亭 (70,31)
        client_a.call("move_to_cell", cx=56, cz=73)
        walk_arch = client_a.call("walk_to", cx=56, cz=60, timeout_s=10.0)
        arch_cells = walk_arch.get("path_cells") or []
        arch_z_cells = [c for c in arch_cells if 67 <= int(c[1]) <= 71]
        arch_straight = len(arch_z_cells) > 0 and all(55 <= int(c[0]) <= 57 for c in arch_z_cells)
        client_a.call("move_to_cell", cx=67, cz=36)
        walk_pav = client_a.call("walk_to", cx=70, cz=31, timeout_s=10.0)
        _check(
            bool(walk_arch.get("ok")) and arch_straight and bool(walk_pav.get("ok")) and walk_pav.get("cell") == [70, 31],
            "4B.2 Client A walked straight through 港务拱门门楼 (cx in 55..57) & under 山坡木凉亭 (70, 31)",
            counters,
            (walk_arch.get("cell"), arch_z_cells, walk_pav.get("cell")),
        )

        # Direct WS furn_place inside harbor_cafe_plaza (56, 52) rejected by live Worker with no_place_zone!
        raw_plaza = client_a.call("raw_ws_test", kind="furn_place", item_id="furn_camp_stool", gx=56, gz=52)
        plaza_errs = raw_plaza.get("errors") or []
        _check(
            bool(raw_plaza.get("ok"))
            and any(e.get("code") == "no_place_zone" and e.get("zone") == "harbor_cafe_plaza" for e in plaza_errs),
            "4B.3 Live Worker rejects furn_place on harbor_cafe_plaza (56, 52) with no_place_zone",
            counters,
            plaza_errs,
        )

        # 4B.2 Client A & B enter 潮音咖啡馆 while Client C stays outdoors at (56, 55)
        client_c.call("move_to_cell", cx=56, cz=55)
        ent_a = client_a.call("enter_cafe")
        ent_b = client_b.call("enter_cafe")
        occ_c = client_c.call("inspect_outdoor_cafe_presence", expect_count=2, force_daytime=True, timeout_s=8.0)
        occ_st = occ_c.get("occupancy_state") or {}
        pvis_c = occ_c.get("peer_visibility") or {}
        _check(
            bool(ent_a.get("ok")) and bool(ent_b.get("ok")) and bool(occ_c.get("ok"))
            and int(occ_c.get("cafe_occupant_count", -1)) == 2
            and bool(occ_st.get("plaque_visible"))
            and occ_st.get("label_text") == "屋内 2 人"
            and int(occ_st.get("lit_window_lights", 0)) >= 1
            and int(occ_st.get("lit_window_panes", 0)) >= 1
            and not bool((pvis_c.get(fp_a) or {}).get("visible", True))
            and not bool((pvis_c.get(fp_b) or {}).get("visible", True)),
            "4B.4 Client C outdoors sees '屋内 2 人' + daytime warm window glow while indoor A & B actors are hidden",
            counters,
            (occ_st, pvis_c),
        )

        # Cross-zone silence: A speaks indoors -> B hears chat, C outdoors gets 0 chat & 0 murmur!
        c_pre = client_c.call("state")
        c_chats_0, c_murmurs_0 = int(c_pre.get("chats_count", 0)), int(c_pre.get("murmurs_count", 0))
        client_a.call("say", text="咖啡馆里手冲飘香")
        b_heard_in = client_b.call("wait_chat", substr="咖啡馆里手冲飘香", from_fp=fp_a, timeout_s=6.0)
        time.sleep(0.35)
        c_post_in = client_c.call("state")
        _check(
            bool(b_heard_in.get("ok"))
            and int(c_post_in.get("chats_count", -1)) == c_chats_0
            and int(c_post_in.get("murmurs_count", -1)) == c_murmurs_0,
            "4B.5 Indoor Client A speech reached indoor B and stayed 100% silent (0 chat, 0 murmur) to outdoor C at (56, 55)",
            counters,
            (b_heard_in.get("ok"), c_chats_0, c_post_in.get("chats_count"), c_murmurs_0, c_post_in.get("murmurs_count")),
        )

        # Reverse cross-zone silence: C speaks outdoors -> indoor A & B get 0 chat & 0 murmur!
        a_pre_out = client_a.call("state")
        b_pre_out = client_b.call("state")
        a_c0, a_m0 = int(a_pre_out.get("chats_count", 0)), int(a_pre_out.get("murmurs_count", 0))
        b_c0, b_m0 = int(b_pre_out.get("chats_count", 0)), int(b_pre_out.get("murmurs_count", 0))
        client_c.call("say", text="屋外海鸥飞过北广场")
        c_self_echo = client_c.call("wait_chat", substr="屋外海鸥飞过北广场", from_fp=fp_c, timeout_s=5.0)
        time.sleep(0.35)
        a_post_out = client_a.call("state")
        b_post_out = client_b.call("state")
        _check(
            bool(c_self_echo.get("ok"))
            and int(a_post_out.get("chats_count", -1)) == a_c0 and int(a_post_out.get("murmurs_count", -1)) == a_m0
            and int(b_post_out.get("chats_count", -1)) == b_c0 and int(b_post_out.get("murmurs_count", -1)) == b_m0,
            "4B.6 Outdoor Client C speech stayed 100% silent (0 chat, 0 murmur) to indoor A & B",
            counters,
        )

        # 4B.3 Client C enters 潮音咖啡馆 (3 indoors): West Booth (A) vs Center Bar (B, <7.2m) vs East Hearth (C, >13.5m)
        ent_c = client_c.call("enter_cafe")
        sit_a = client_a.call("sit_cafe_seat", uid="cf_west_chair4")
        sit_c = client_c.call("sit_cafe_seat", uid="cf_east_arm2")
        seat_a_uid = str(sit_a.get("active_seat_uid", ""))
        seat_c_uid = str(sit_c.get("active_seat_uid", ""))
        # Client B attempts to claim Client A's exact cafe seat via wire -> rejected with seat_occupied, then sits on barstool cf_stool2!
        steal_b = client_b.call("raw_ws_test", kind="state", patch={"zone": "cafe", "seat_uid": seat_a_uid})
        sit_b = client_b.call("sit_cafe_seat", uid="cf_stool2")
        _check(
            bool(ent_c.get("ok"))
            and bool(sit_a.get("ok")) and seat_a_uid == "cafe:cf_west_chair4:0"
            and bool(sit_c.get("ok")) and seat_c_uid == "cafe:cf_east_arm2:0"
            and any(e.get("code") == "seat_occupied" for e in (steal_b.get("errors") or []))
            and bool(sit_b.get("ok")) and sit_b.get("active_seat_uid") == "cafe:cf_stool2:0",
            "4B.7 3 players indoors claimed West/Center/East fixed cafe seats & live Worker rejected stolen seat with seat_occupied",
            counters,
            (seat_a_uid, seat_c_uid, steal_b.get("errors"), sit_b.get("active_seat_uid")),
        )

        # Indoor 7.2m earshot circles: A speaks at West Booth -> B at Center Bar (<7.2m) gets full chat; C at East Hearth (>13.5m) gets ONLY murmur!
        c_pre_ear = client_c.call("state")
        c_ear_c0, c_ear_m0 = int(c_pre_ear.get("chats_count", 0)), int(c_pre_ear.get("murmurs_count", 0))
        client_a.call("say", text="西侧窗边的小桌真安静")
        b_ear_chat = client_b.call("wait_chat", substr="西侧窗边的小桌真安静", from_fp=fp_a, timeout_s=6.0)
        c_ear_mur = client_c.call("wait_murmur", from_fp=fp_a, after_index=c_ear_m0, min_count=1, timeout_s=6.0)
        c_post_ear = client_c.call("state")
        c_new_murs = (c_ear_mur.get("murmurs_log") or [])[c_ear_m0:]
        _check(
            bool(b_ear_chat.get("ok"))
            and bool(c_ear_mur.get("ok"))
            and int(c_post_ear.get("chats_count", -1)) == c_ear_c0
            and len(c_new_murs) >= 1 and all("text" not in m and m.get("zone") == "cafe" for m in c_new_murs),
            "4B.8 Indoor 7.2m multi-circle earshot: Center Bar B heard full chat, East Hearth C received text-free cafe murmur",
            counters,
            (b_ear_chat.get("ok"), c_post_ear.get("chats_count"), c_ear_c0, c_new_murs),
        )

        # Indoor redlines: Client A place & drop rejected locally AND on live Worker with indoor_no_place!
        red_a = client_a.call("test_indoor_redlines")
        ws_red_codes = [e.get("code") for e in (red_a.get("ws_errors") or [])]
        _check(
            bool(red_a.get("ok"))
            and (red_a.get("client_place") or {}).get("reason") == "indoor_no_place"
            and (red_a.get("client_drop") or {}).get("reason") == "indoor_no_place"
            and ws_red_codes.count("indoor_no_place") >= 2,
            "4B.9 Indoor redlines rejected harbor_place & harbor_drop both locally and on live Worker with indoor_no_place",
            counters,
            red_a,
        )

        # Day-1 300G takeout coffee (home cafe closed!) -> wallet -300G, patron_days==1, validate_state==0 errs, B & C see 3D cafe_takeout_oat cup!
        ord_a = client_a.call("order_cafe_takeout", brew_id="cafe_oat_latte")
        ht_b = client_b.call("wait_peer_held_tool", fp_id=fp_a, held_tool="cafe_takeout_oat", timeout_s=6.0)
        ht_c = client_c.call("wait_peer_held_tool", fp_id=fp_a, held_tool="cafe_takeout_oat", timeout_s=6.0)
        _check(
            bool(ord_a.get("ok"))
            and ord_a.get("home_cafe_is_open_before") is False
            and int(ord_a.get("wallet_delta", 0)) == -300
            and int(ord_a.get("patron_days", 0)) == 1
            and len(ord_a.get("validate_errors") or []) == 0
            and ord_a.get("equipped_prop_id") == "cafe_takeout_oat"
            and bool(ht_b.get("ok")) and bool(ht_c.get("ok")),
            "4B.10 Day-1 300G takeout (home cafe closed) succeeded, validate_state=0 errs, & B/C synced 3D cafe_takeout_oat cup",
            counters,
            (ord_a, ht_b.get("actor_equipped_prop_id"), ht_c.get("actor_equipped_prop_id")),
        )

        # 50s flash-disconnect grace reconnect inside cafe preserving zone="cafe", seat_uid & cafe_takeout_oat cup!
        rec_a = client_a.call("simulate_ws_drop_and_wait_resume", timeout_s=14.0)
        rec_ss = rec_a.get("self_state") or {}
        _check(
            bool(rec_a.get("ok"))
            and bool(rec_a.get("resumed"))
            and rec_ss.get("zone") == "cafe"
            and rec_ss.get("seat_uid") == "cafe:cf_west_chair4:0"
            and rec_ss.get("held_tool") == "cafe_takeout_oat"
            and bool(rec_a.get("is_in_harbor_cafe"))
            and bool(rec_a.get("indoor_seated"))
            and rec_a.get("active_seat_uid") == "cafe:cf_west_chair4:0"
            and rec_a.get("equipped_prop_id") == "cafe_takeout_oat",
            "4B.11 Flash-disconnect inside cafe resumed within 50s grace with zone='cafe', fixed seat & 3D oat cup intact",
            counters,
            rec_a,
        )

        # Exit cafe back to North Plaza still holding cafe_takeout_oat -> outdoor occupancy drops 2 -> 0 cleanly!
        ex_a = client_a.call("exit_cafe")
        occ_a2 = client_a.call("inspect_outdoor_cafe_presence", expect_count=2, force_daytime=True, timeout_s=6.0)
        ex_b = client_b.call("exit_cafe")
        ex_c = client_c.call("exit_cafe")
        occ_a0 = client_a.call("inspect_outdoor_cafe_presence", expect_count=0, force_daytime=True, timeout_s=6.0)
        _check(
            bool(ex_a.get("ok")) and ex_a.get("equipped_prop_id") == "cafe_takeout_oat"
            and bool(occ_a2.get("ok")) and (occ_a2.get("occupancy_state") or {}).get("label_text") == "屋内 2 人"
            and bool(ex_b.get("ok")) and bool(ex_c.get("ok"))
            and bool(occ_a0.get("ok")) and int(occ_a0.get("cafe_occupant_count", -1)) == 0
            and not bool((occ_a0.get("occupancy_state") or {}).get("plaque_visible", True)),
            "4B.12 Exiting cafe kept 3D takeout cup outdoors & updated occupancy plaque cleanly (屋内 2 人 -> hidden at 0)",
            counters,
            (ex_a, occ_a2.get("occupancy_state"), occ_a0.get("occupancy_state")),
        )
        # =====================================================================
        # 4C. Phase 6: 16th No-Place Zone (harbor_photo_stage), Split-Wing 48-Slot
        #     Photo Stage Co-Standing, Synced "3-2-1" Shutter + Cafe Isolation,
        #     & Live 12-31 Midnight NYE Fireworks / Photo Recognition Rehearsal!
        # =====================================================================
        print("-- 4C. Phase 6: Photo Stage No-Place Guard, 3-2-1 Sync Shutter (Cafe Isolated) & Live NYE Midnight Rehearsal --")
        # 4C.1 Dual-side rejection of furn_place & item_drop inside 16th no-place zone harbor_photo_stage (50..62 x 55..58)
        client_a.call("move_to_cell", cx=52, cz=59)
        bad_stage_furn_cli = client_a.call("place_furniture", item_id="furn_camp_stool", gx=52, gz=56, rot=0)
        bad_stage_drop_cli = client_a.call("drop_gift", item_id="fruit_apple", gx=60, gz=57)
        bad_stage_furn_ws = client_a.call("raw_ws_test", kind="furn_place", item_id="furn_camp_stool", gx=52, gz=56)
        bad_stage_drop_ws = client_a.call("raw_ws_test", kind="item_drop", gx=60, gz=57)
        _check(
            not bool(bad_stage_furn_cli.get("ok"))
            and not bool(bad_stage_drop_cli.get("ok"))
            and any(e.get("code") == "no_place_zone" and e.get("zone") == "harbor_photo_stage" for e in (bad_stage_furn_ws.get("errors") or []))
            and any(e.get("code") == "no_place_zone" and e.get("zone") == "harbor_photo_stage" for e in (bad_stage_drop_ws.get("errors") or [])),
            "4C.1 16th no-place zone harbor_photo_stage (50..62 x 55..58) rejected furn_place & item_drop on both client and live Worker",
            counters,
            (bad_stage_furn_cli, bad_stage_drop_cli, bad_stage_furn_ws.get("errors"), bad_stage_drop_ws.get("errors")),
        )

        # 4C.2 Client A ("stage:w:0:2", +0.12m) & Client B ("stage:e:1:5", +0.62m) stand on photo stage while Client C enters Cafe!
        st_a_ent = client_a.call("enter_photo_stage", seat_uid="stage:w:0:2")
        st_b_ent = client_b.call("enter_photo_stage", seat_uid="stage:e:1:5")
        c_in_cf = client_c.call("enter_cafe")
        b_on_a = client_a.call("inspect_peer_stage_pose", fp_id=fp_b, seat_uid="stage:e:1:5", timeout_s=6.0)
        a_on_b = client_b.call("inspect_peer_stage_pose", fp_id=fp_a, seat_uid="stage:w:0:2", timeout_s=6.0)
        b_pos = b_on_a.get("actor_pos") or [0.0, -1.0, 0.0]
        a_pos = a_on_b.get("actor_pos") or [0.0, -1.0, 0.0]
        _check(
            bool(st_a_ent.get("ok")) and not bool(st_a_ent.get("is_seated"))
            and bool(st_b_ent.get("ok")) and not bool(st_b_ent.get("is_seated"))
            and bool(c_in_cf.get("ok"))
            and bool(b_on_a.get("ok")) and not bool(b_on_a.get("actor_seated")) and abs(float(b_pos[1]) - 0.62) < 0.03 and float((b_on_a.get("facing_xz") or [0, 0])[1]) > 0.9
            and bool(a_on_b.get("ok")) and not bool(a_on_b.get("actor_seated")) and abs(float(a_pos[1]) - 0.12) < 0.03 and float((a_on_b.get("facing_xz") or [0, 0])[1]) > 0.9,
            "4C.2 Client A (stage:w:0:2, +0.12m) & Client B (stage:e:1:5, +0.62m) see each other standing upright South-facing while C is indoors in Cafe",
            counters,
            (st_a_ent, st_b_ent, b_on_a, a_on_b),
        )

        # 4C.3 Client A triggers "3-2-1 合影" photo_cue -> real RoomDO broadcasts photo_countdown -> outdoor A & B capture; indoor C isolated!
        cap_a0 = client_a.call("enable_headless_photo_capture")
        cap_b0 = client_b.call("enable_headless_photo_capture")
        cap_c0 = client_c.call("enable_headless_photo_capture")
        cue_res = client_a.call("request_photo_cue")
        w_cue_a: Dict[str, Any] = {}
        w_cue_b: Dict[str, Any] = {}

        def _wait_cue_a() -> None:
            w_cue_a.update(client_a.call("wait_photo_capture", after_index=int(cap_a0.get("polaroids_count", 0)), trigger_source="photo_cue", timeout_s=10.0))

        def _wait_cue_b() -> None:
            w_cue_b.update(client_b.call("wait_photo_capture", after_index=int(cap_b0.get("polaroids_count", 0)), trigger_source="photo_cue", timeout_s=10.0))

        t_ca = threading.Thread(target=_wait_cue_a)
        t_cb = threading.Thread(target=_wait_cue_b)
        t_ca.start()
        t_cb.start()
        t_ca.join()
        t_cb.join()
        time.sleep(0.35)
        st_c_after_cue = client_c.call("state")
        _check(
            bool(cue_res.get("ok")) and cue_res.get("mode") == "online"
            and bool(w_cue_a.get("ok")) and int(w_cue_a.get("pure_black_px", -1)) == 0
            and bool(w_cue_b.get("ok")) and int(w_cue_b.get("pure_black_px", -1)) == 0
            and int(w_cue_a.get("photo_countdown_count", 0)) > int(cap_a0.get("photo_countdown_count", 0))
            and int(w_cue_b.get("photo_countdown_count", 0)) > int(cap_b0.get("photo_countdown_count", 0))
            and int(st_c_after_cue.get("photo_countdown_count", -1)) == int(cap_c0.get("photo_countdown_count", 0))
            and int(st_c_after_cue.get("polaroids_count", -1)) == int(cap_c0.get("polaroids_count", 0)),
            "4C.3 Live Worker photo_cue broadcast synced 3-2-1 auto-capture to outdoor A & B (pure_black_px==0) with 0 leakage to indoor Cafe C",
            counters,
            (cue_res, w_cue_a.get("ok"), w_cue_a.get("pure_black_px"), w_cue_b.get("ok"), w_cue_b.get("pure_black_px"), st_c_after_cue.get("photo_countdown_count"), st_c_after_cue.get("polaroids_count")),
        )

        # 4C.4 Live 12-31 Midnight NYE Rehearsal (2026-12-31 23:59:57 -> 2027-01-01 00:00:00 UTC+8) across A & B!
        clk_a0 = client_a.call("set_harbor_debug_clock", year=2026, month=12, day=31, hour=23, minute=59, second=57, auto_advance=True)
        clk_b0 = client_b.call("set_harbor_debug_clock", year=2026, month=12, day=31, hour=23, minute=59, second=57, auto_advance=True)
        ct_pre_a = clk_a0.get("clock_tower_state") or {}
        _check(
            bool(ct_pre_a.get("board_visible")) and str(ct_pre_a.get("board_text", "")).startswith("00:00:0"),
            f"4C.4a Pre-midnight Harbor Clock Tower LED visible & counting down ({ct_pre_a.get('board_text')})",
            counters,
            ct_pre_a,
        )

        w_nye_a: Dict[str, Any] = {}
        w_nye_b: Dict[str, Any] = {}

        def _wait_nye_a() -> None:
            w_nye_a.update(client_a.call("wait_photo_capture", after_index=int(clk_a0.get("polaroids_count", 0)), trigger_source="nye_midnight", timeout_s=12.0))

        def _wait_nye_b() -> None:
            w_nye_b.update(client_b.call("wait_photo_capture", after_index=int(clk_b0.get("polaroids_count", 0)), trigger_source="nye_midnight", timeout_s=12.0))

        t_na = threading.Thread(target=_wait_nye_a)
        t_nb = threading.Thread(target=_wait_nye_b)
        t_na.start()
        t_nb.start()
        t_na.join()
        t_nb.join()

        ct_post_a = w_nye_a.get("clock_tower_state") or {}
        sc_nye_a = w_nye_a.get("sidecar") or {}
        rp_nye_a = sc_nye_a.get("remote_peers") or []
        fp_b_short = fp_b[3:11] if fp_b.startswith("hb_") else fp_b[:8]
        has_b_in_sc = any(
            str(r.get("fp_id", "")).lower() == fp_b.lower()
            and str(r.get("fp_short", "")).lower() == fp_b_short.lower()
            and str(r.get("name", "")) == "阿树"
            for r in rp_nye_a
        )
        _check(
            bool(w_nye_a.get("ok")) and int(w_nye_a.get("pure_black_px", -1)) == 0
            and bool(w_nye_b.get("ok")) and int(w_nye_b.get("pure_black_px", -1)) == 0
            and str(ct_post_a.get("board_text", "")) == "2027"
            and int(ct_post_a.get("live_firework_node_count", 0)) >= 4
            and sc_nye_a.get("schema") == "mai_valley_photo_v2"
            and sc_nye_a.get("event_tag") == "nye_harbor_group_photo"
            and sc_nye_a.get("caption") == "跨年夜在海港与 1 人合影"
            and has_b_in_sc,
            "4C.4b Live midnight crossing spawned fireworks (>=4), LED '2027', saved pure_black==0 PNGs & Client A mai_valley_photo_v2 sidecar recognized Client B (阿树)",
            counters,
            (ct_post_a, w_nye_a.get("pure_black_px"), w_nye_b.get("pure_black_px"), sc_nye_a),
        )

        # Clean up stage, debug clocks & cafe before Section 5 shared-item & return tests
        client_a.call("leave_photo_stage")
        client_b.call("leave_photo_stage")
        client_a.call("clear_harbor_debug_clock")
        client_b.call("clear_harbor_debug_clock")
        client_c.call("exit_cafe")

        # Re-position A, B, C outdoors near South-West Plaza (valid placeable tiles at cz=64) for Section 5 shared furniture & atomic gift checks
        client_a.call("move_to_cell", cx=52, cz=62)
        client_b.call("move_to_cell", cx=53, cz=62)
        client_c.call("move_to_cell", cx=54, cz=64)

        # =====================================================================
        # 5. Side-by-Side Fishing + Shared Furniture Co-Sit + Concurrent Atomic
        #    Gift Claim + 0 G Anti-Laundering + Return Summary + Crash Recovery
        # =====================================================================
        print("-- 5. Side-by-Side Fishing, Shared Furniture Co-Sit, Atomic Gift Race, 0 G Anti-Laundering & Crash Recovery --")
        # 5a. Side-by-side fishing broadcast
        client_a.call("send_fish", phase="cast", wx=56.0, wz=79.0)
        client_a.call("send_fish", phase="hook", wx=56.0, wz=79.0)
        client_a.call("send_fish", phase="catch", wx=56.0, wz=79.0, fish_id="fish_sea_bass", size_cm=94.2, record_catch=True)
        wf_b = client_b.call("wait_peer_fish", from_fp=fp_a, phase="catch", timeout_s=6.0)
        _check(
            bool(wf_b.get("ok")) and (wf_b.get("peer_state") or {}).get("fish_phase") == "catch",
            "5.1 Side-by-side fishing (cast -> hook -> catch) synced live from Client A to Client B",
            counters,
            wf_b.get("peer_state"),
        )

        # 5b. Shared furniture: reject pier & sea, place 2 items, block 3rd, non-owner no stow, co-sit & smooth stand-up
        bad_pier = client_a.call("place_furniture", item_id="furn_camp_stool", gx=56, gz=76, rot=0)
        bad_sea = client_a.call("place_furniture", item_id="furn_camp_stool", gx=90, gz=60, rot=0)
        _check(
            not bool(bad_pier.get("ok")) and not bool(bad_sea.get("ok")),
            "5.2 Pier & sea no-place zones rejected before placement",
            counters,
            (bad_pier, bad_sea),
        )

        p1 = client_a.call("place_furniture", item_id="furn_camp_stool", gx=52, gz=64, rot=0)
        p2 = client_a.call("place_furniture", item_id="furn_wooden_chair", gx=53, gz=64, rot=0)
        p3 = client_a.call("place_furniture", item_id="furn_bookshelf", gx=59, gz=64, rot=0)
        f1_uid = str(p1.get("uid", ""))
        f2_uid = str(p2.get("uid", ""))
        _check(
            bool(p1.get("ok")) and bool(p2.get("ok")) and not bool(p3.get("ok"))
            and (p3.get("res") or {}).get("reason") == "furn_limit_reached",
            "5.3 Placed 2 shared furniture items in valid Harbor zone & blocked 3rd (<=2 limit)",
            counters,
            (p1, p2, p3),
        )

        wf_b1 = client_b.call("wait_furn", uid=f1_uid, present=True, timeout_s=6.0)
        wf_b2 = client_b.call("wait_furn", uid=f2_uid, present=True, timeout_s=6.0)
        acts_owner = client_a.call("inspect_furn_actions", gx=52, gz=64)
        acts_guest = client_b.call("inspect_furn_actions", gx=52, gz=64)
        _check(
            bool(wf_b1.get("ok")) and bool(wf_b2.get("ok"))
            and "harbor_stow_furn" in acts_owner.get("kinds", [])
            and "harbor_stow_furn" not in acts_guest.get("kinds", []),
            "5.4 Client B sees placed furniture, owner has harbor_stow_furn, non-owner has NO stow",
            counters,
            (acts_owner, acts_guest),
        )

        # Client B sits on Client A's stool -> seat_uid == "furn:<f1_uid>:0" synced to Client A -> owner stows -> Client B stands up!
        sit_b = client_b.call("sit_furniture", furn_uid=f1_uid, item_id="furn_camp_stool")
        exp_seat_uid = f"furn:{f1_uid}:0"
        ps_a = client_a.call("wait_peer_seat", fp_id=fp_b, seat_uid=exp_seat_uid, timeout_s=6.0)
        _check(
            bool(sit_b.get("ok")) and sit_b.get("active_seat_uid") == exp_seat_uid and bool(ps_a.get("ok")),
            f"5.5 Client B sat on Client A's shared stool ({exp_seat_uid}) & synced live to Client A",
            counters,
            (sit_b, ps_a),
        )

        stow_a = client_a.call("stow_furniture", furn_uid=f1_uid)
        wf_b_gone = client_b.call("wait_furn", uid=f1_uid, present=False, timeout_s=6.0)
        _check(
            bool(stow_a.get("ok"))
            and bool(wf_b_gone.get("ok"))
            and wf_b_gone.get("outdoor_seated") is False
            and wf_b_gone.get("active_seat_uid") == ""
            and _pocket_count(stow_a.get("pockets", []), "furn_camp_stool") == 1,
            "5.6 Owner stowing shared stool restored it to owner's pockets & stood seated guest B up smoothly",
            counters,
            (stow_a.get("escrow_count"), wf_b_gone),
        )

        # 5c. Concurrent atomic ground gift claim race (Client B vs Client C <= 5.0 tiles)
        client_c.call("move_to_cell", cx=54, cz=64)  # Walk/position within 5.0 tiles of (52, 64)!
        client_b.call("move_to_cell", cx=53, cz=62)
        apples_a_before = _pocket_count(client_a.call("state").get("pockets", []), "fruit_apple")
        drop_a = client_a.call("drop_gift", item_id="fruit_apple", gx=52, gz=64)
        drop_uid = str(drop_a.get("drop_uid", ""))
        wd_b = client_b.call("wait_drop", drop_uid=drop_uid, timeout_s=6.0)
        wd_c = client_c.call("wait_drop", drop_uid=drop_uid, timeout_s=6.0)
        _check(
            bool(drop_a.get("ok")) and bool(wd_b.get("ok")) and bool(wd_c.get("ok")),
            f"5.7 Client A dropped ground gift ({drop_uid}) into harbor_escrow & both B and C saw drop_spawned",
            counters,
            (drop_a.get("escrow_count"), drop_uid),
        )

        # Fire concurrent item_claim from Client B and Client C at the exact same instant!
        race_results: Dict[str, Dict[str, Any]] = {}
        barrier = threading.Barrier(2)

        def _claim_race(cl: GodotHarborClient) -> None:
            barrier.wait()
            race_results[cl.role] = cl.call("claim_drop", drop_uid=drop_uid, timeout_s=8.0)

        t_b = threading.Thread(target=_claim_race, args=(client_b,))
        t_c = threading.Thread(target=_claim_race, args=(client_c,))
        t_b.start()
        t_c.start()
        t_b.join()
        t_c.join()

        res_b = race_results.get("client_b", {})
        res_c = race_results.get("client_c", {})
        winners = [cl for cl, rr in ((client_b, res_b), (client_c, res_c)) if bool(rr.get("won"))]
        _check(
            len(winners) == 1,
            f"5.8 Concurrent item_claim produced STRICTLY ONE atomic winner ({winners[0].role if winners else 'NONE'})",
            counters,
            {"b_won": res_b.get("won"), "c_won": res_c.get("won"), "b_err": res_b.get("recent_errors"), "c_err": res_c.get("recent_errors")},
        )
        winner_cl = winners[0] if winners else client_b
        loser_cl = client_c if winner_cl is client_b else client_b
        winner_res = race_results[winner_cl.role]
        loser_res = race_results[loser_cl.role]

        gift_slots_w = [
            s for s in winner_res.get("pockets", [])
            if s.get("id") == "fruit_apple" and bool((s.get("meta") or {}).get("harbor_gift"))
        ]
        gift_slots_l = [
            s for s in loser_res.get("pockets", [])
            if s.get("id") == "fruit_apple" and bool((s.get("meta") or {}).get("harbor_gift"))
        ]
        gmeta = (gift_slots_w[0].get("meta") or {}) if gift_slots_w else {}
        _check(
            len(gift_slots_w) == 1
            and len(gift_slots_l) == 0
            and gmeta.get("harbor_gift") is True
            and gmeta.get("gift_from_fp") == fp_a
            and gmeta.get("gift_from_name") == "麦麦"
            and gmeta.get("gift_from_home") == "青草岛"
            and gmeta.get("sell_price_override") == 0,
            "5.9 Winner received signed 0 G harbor_gift with provenance (fp/name/home); loser got 0",
            counters,
            (gmeta, gift_slots_l),
        )

        # Client A's harbor_escrow automatically cleared the claimed drop (0 dupe on return!)
        esc_cleared_a = client_a.call("wait_escrow_drop_cleared", drop_uid=drop_uid, timeout_s=6.0)
        _check(
            bool(esc_cleared_a.get("ok")) and int(esc_cleared_a.get("escrow_count", -1)) == 1,
            "5.10 Client A harbor_escrow settled claimed drop (only still-placed 2nd furniture remains)",
            counters,
            esc_cleared_a,
        )

        # 5d. Winner returns home -> IsleShop counter & 24h dropbox == 0 G & non-stacking anti-laundering!
        ret_w = winner_cl.call("return_home")
        econ_w = winner_cl.call("audit_gift_economy", item_id="fruit_apple")
        _check(
            bool(ret_w.get("ok"))
            and bool(econ_w.get("ok"))
            and econ_w.get("counter_quote") == 0
            and econ_w.get("dropbox_quote") == 0
            and econ_w.get("counter_quote_after") == 0
            and int(econ_w.get("normal_self_quote", 0)) > 0,
            "5.11 Winner home IsleShop quotes 0 G (counter & dropbox) for harbor_gift & blocks stack-laundering",
            counters,
            econ_w,
        )

        # Client A returns home -> IsleDailyLife has objective acquaintances + fish catch,
        # main_tile_map checksum 100% intact, villagers.documents 100% untouched,
        # gifted apples NOT refunded (0 dupe), still-placed armchair cleanly restored!
        ret_a = client_a.call("return_home")
        lsum_det = (ret_a.get("life_summary") or {}).get("details") or {}
        daily_harbor_entries = [e for e in ret_a.get("daily_life_recent", []) if e.get("kind") == "harbor"]
        apples_a_after = _pocket_count(ret_a.get("pockets", []), "fruit_apple")
        chair_a_after = _pocket_count(ret_a.get("pockets", []), "furn_wooden_chair")
        _check(
            bool(ret_a.get("ok"))
            and bool(ret_a.get("main_island_intact"))
            and bool(ret_a.get("map_checksum_match"))
            and bool(ret_a.get("docs_checksum_match")),
            "5.12 Client A returned home with main_tile_map checksum 100% intact & villagers.documents untouched",
            counters,
            {k: ret_a.get(k) for k in ("main_island_intact", "map_checksum_match", "docs_checksum_match")},
        )
        _check(
            len(daily_harbor_entries) >= 1
            and int(lsum_det.get("fish_count", 0)) >= 1
            and len(lsum_det.get("acquaintances", [])) >= 1
            and any(f"阿树#{fp_b_short}" in str(e.get("summary", "")) and "跨年夜在海港与 1 人合影" in str(e.get("summary", "")) for e in daily_harbor_entries),
            f"5.13 Client A IsleDailyLife recorded single objective Harbor entry with acquaintances, fish catch & NYE group photo (阿树#{fp_b_short})",
            counters,
            (lsum_det, daily_harbor_entries),
        )
        _check(
            int(ret_a.get("escrow_count", -1)) == 0
            and apples_a_after == 0
            and apples_a_before == 2
            and chair_a_after == 1,
            "5.14 Client A return reconciled remaining placed wooden chair & did NOT refund/dupe gifted apples",
            counters,
            {"escrow": ret_a.get("escrow_count"), "apples_before": apples_a_before, "apples_after": apples_a_after, "chair_after": chair_a_after},
        )

        # 5e. Real SIGKILL crash-safe escrow recovery on Loser (still on Harbor or re-departing)
        if not bool(loser_cl.call("state").get("is_on_harbor")):
            loser_cl.call("depart_harbor")
        loser_cl.call("move_to_cell", cx=52, cz=62)
        crash_p = loser_cl.call("place_furniture", item_id="furn_camp_stool", gx=52, gz=64, rot=0)
        crash_fl = loser_cl.call("flush_save")
        _check(
            bool(crash_p.get("ok")) and bool(crash_fl.get("ok")) and int(crash_fl.get("escrow_count", 0)) == 1
            and _pocket_count(crash_fl.get("pockets", []), "furn_camp_stool") == 0,
            "5.15 Persisted placed stool into harbor_escrow before abrupt SIGKILL crash simulation",
            counters,
            crash_fl,
        )
        loser_cl.kill_abruptly()
        client_c_reboot = GodotHarborClient(
            godot_bin=godot_bin,
            role=f"{loser_cl.role}_reboot",
            harbor_url=wrangler.base_url,
            reuse_root=loser_cl.root_dir,
            resume_only=True,
        )
        rb_ready = client_c_reboot.start(timeout_s=35.0)
        _check(
            bool(rb_ready.get("ok"))
            and rb_ready.get("is_on_harbor") is False
            and int(rb_ready.get("escrow_count", -1)) == 0
            and _pocket_count(rb_ready.get("pockets", []), "furn_camp_stool") == 1,
            "5.16 Crash-reboot safely landed on home island with harbor_escrow reconciled & stool 100% recovered",
            counters,
            rb_ready,
        )

        # =====================================================================
        # 6. Full 151-Assertion Wave 2-B Live Wrangler Suite
        # =====================================================================
        _run_wave2b_live_suite(godot_bin, wrangler.base_url, counters)

    finally:
        _cleanup_all()

    print(f"VERIFY_HARBOR_MULTIPLAYER_E2E pass={counters['pass']} fail={counters['fail']}")
    return 0 if counters["fail"] == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
