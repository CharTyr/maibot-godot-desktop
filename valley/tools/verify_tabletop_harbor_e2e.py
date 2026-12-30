#!/usr/bin/env python3
"""MaiValley UGC Tabletop × Live Wrangler × 3 Real Godot Processes E2E Verifier.

Spins up an isolated temporary copy of `valley/harbor-worker/` in `/tmp/` (keeping the git
worktree 100% free of `node_modules/` and `.wrangler/`), boots real `wrangler dev --local`
with `ALLOW_LOCAL_MULTI_CLIENT:1`, and launches 3 concurrent real headless Godot `IsleKernel`
processes (Host, Stranger Agent, 3rd Spectator) plus real TCP `MaiValleyResidentClient`
connections to verify the full Advisor Round-1 cross-process multiplayer tabletop checklist:

  1. 3-process entry into the same live Wrangler room & Harbor Cafe (`zone: "cafe"`):
     - Pocket tabletop open in cafe with ZERO furniture placed.
  2. Confirmed HTTP 200 `/blob/:hash` upload + `harbor_secret_cards` (`rules`) open +
     Stranger Agent one-shot TCP `observe()` -> `respond_invite` -> `observe_table` -> play +
     3rd Spectator zero private hand leakage across every WS `table_view`.
  3. Mid-match human takeover (`control_gen` bump -> `preempted_by_player` on both local
     gateway AND remote RoomDO) + duplicate `req_id` idempotency (`state_rev` invariant) +
     unexpected WS drop & 50s grace-window reconnect restoration of seat & private hand.
  4. Harbor outdoor confirmed `PUT /blob/:hash` + `item_drop` (`tabletop_box_ref`) + atomic
     `item_claim` + HTTP `GET /blob/:hash` recovery preserving `original_author`,
     `can_edit == false`, `harbor_gift == true`, `sell_price_override == 0`, and NEVER
     degrading to `furn_camp_stool`.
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


def _ensure_godot_class_cache(godot_bin: str) -> None:
    cache_cfg = GODOT_PROJECT / ".godot" / "global_script_class_cache.cfg"
    if cache_cfg.is_file():
        return
    print("  [Warmup] Populating Godot .godot/global_script_class_cache.cfg via single-process --import ...")
    iso_dir = Path(tempfile.mkdtemp(prefix="maivalley_tt_import_"))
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


class TempWranglerServer:
    """Runs `wrangler dev --local` in an isolated `/tmp/` copy so git worktree stays spotless."""

    def __init__(self, extra_vars: Optional[List[str]] = None) -> None:
        self.tmp_root = Path(tempfile.mkdtemp(prefix="maivalley_tabletop_wrangler_"))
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


class GodotTabletopClient:
    """Manages one isolated real headless Godot IsleKernel process."""

    def __init__(
        self,
        *,
        godot_bin: str,
        role: str,
        harbor_url: str,
        player_name: str,
        home_name: str,
        is_lake: bool = False,
        hair_hex: str = "#D96846",
        top_style: int = 0,
        top_dye: str = "",
        gateway_port: int = 0,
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
        self.root_dir = Path(tempfile.mkdtemp(prefix=f"maivalley_tt_{role}_"))
        self.save_dir = self.root_dir / "save_data"
        self.cmd_dir = self.root_dir / "cmd"
        self.save_dir.mkdir(parents=True, exist_ok=True)
        self.cmd_dir.mkdir(parents=True, exist_ok=True)
        self.proc: Optional[subprocess.Popen[str]] = None
        self.logs: List[str] = []
        self._log_thread: Optional[threading.Thread] = None
        self._seq = 0
        self.ready: Dict[str, Any] = {}
        self.fp_id: str = ""

    driver = "res://tools/tabletop_harbor_e2e_driver.gd"

    def start(self, timeout_s: float = 40.0) -> Dict[str, Any]:
        env = _isolated_godot_env(self.root_dir)
        cmd = [
            self.godot_bin,
            "--headless",
            "--audio-driver",
            "Dummy",
            "--path",
            str(GODOT_PROJECT),
            "-s",
            self.driver,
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
                raise RuntimeError(
                    f"Godot client '{self.role}' exited early ({self.proc.returncode}):\n{''.join(self.logs[-80:])}"
                )
            time.sleep(0.05)
        raise TimeoutError(f"Godot client '{self.role}' did not signal ready:\n{''.join(self.logs[-80:])}")

    def _drain_logs(self) -> None:
        assert self.proc is not None and self.proc.stdout is not None
        for ln in self.proc.stdout:
            self.logs.append(ln)

    def call(self, op: str, call_timeout_s: float = 20.0, **kwargs: Any) -> Dict[str, Any]:
        self._seq += 1
        seq = self._seq
        payload = {"seq": seq, "op": op, **kwargs}
        tmp_p = self.cmd_dir / f"cmd_{seq}.tmp"
        dst_p = self.cmd_dir / f"cmd_{seq}.json"
        tmp_p.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
        os.replace(tmp_p, dst_p)

        eff_timeout = max(call_timeout_s, float(kwargs.get("timeout_s", 10.0)) + 8.0)
        ack_p = self.cmd_dir / f"ack_{seq}.json"
        deadline = time.monotonic() + eff_timeout
        while time.monotonic() < deadline:
            if ack_p.is_file():
                return json.loads(ack_p.read_text(encoding="utf-8"))
            if self.proc is not None and self.proc.poll() is not None:
                raise RuntimeError(
                    f"Godot client '{self.role}' died during op '{op}' (rc={self.proc.returncode}):\n{''.join(self.logs[-80:])}"
                )
            time.sleep(0.02)
        raise TimeoutError(f"Timeout waiting for '{self.role}' op '{op}':\n{''.join(self.logs[-50:])}")

    def stop(self) -> None:
        if self.proc is not None and self.proc.poll() is None:
            try:
                self.call("quit", timeout_s=6.0)
                self.proc.wait(timeout=6.0)
            except Exception:
                _kill_proc_group(self.proc, term_timeout_s=4.0, kill_timeout_s=3.0)
        shutil.rmtree(self.root_dir, ignore_errors=True)


def _check(cond: bool, label: str, counters: Dict[str, int], detail: Any = None) -> None:
    if cond:
        counters["pass"] += 1
        print(f"  [PASS] {label}")
    else:
        counters["fail"] += 1
        suffix = f" :: {detail}" if detail is not None else ""
        print(f"  [FAIL] {label}{suffix}", file=sys.stderr)


def _check_zero_hand_leak(
    spectator_view: Dict[str, Any],
    player_hand_uids: List[str],
) -> Tuple[bool, Dict[str, Any]]:
    """Verifies a spectator's WS table_view leaks ZERO private card data."""
    my_hand = spectator_view.get("my_hand")
    seats = spectator_view.get("seats") or []
    viewer_role = str(spectator_view.get("viewer_role", ""))
    my_seat_id = spectator_view.get("my_seat_id")
    priv_notices = spectator_view.get("private_notices") or []
    legal_actions = spectator_view.get("legal_actions") or []
    seats_have_hand_field = any(
        isinstance(s, dict) and ("hand" in s or "cards" in s or "private_notices" in s)
        for s in seats
    )
    serialized = json.dumps(spectator_view, ensure_ascii=False)
    leaked_uids = [uid for uid in player_hand_uids if uid and f'"{uid}"' in serialized]
    ok = (
        viewer_role == "spectator"
        and my_seat_id is None
        and isinstance(my_hand, list)
        and len(my_hand) == 0
        and len(priv_notices) == 0
        and len(legal_actions) == 0
        and not seats_have_hand_field
        and len(leaked_uids) == 0
    )
    return ok, {
        "viewer_role": viewer_role,
        "my_seat_id": my_seat_id,
        "my_hand_len": len(my_hand) if isinstance(my_hand, list) else -1,
        "priv_notices_len": len(priv_notices),
        "legal_actions_len": len(legal_actions),
        "seats_have_hand_field": seats_have_hand_field,
        "leaked_uids": leaked_uids,
    }


def _build_play_card_action(view: Dict[str, Any], prefer_targeted: bool = True) -> Optional[Dict[str, Any]]:
    """Selects a legal `play_card` action from `view['my_hand']`, resolving `target_id` if targeted."""
    hand = view.get("my_hand") or []
    if not hand:
        return None
    my_seat_key = str(view.get("my_seat_key") or "")
    my_seat_id = view.get("my_seat_id")
    seats = view.get("seats") or []
    opp_seat_keys = [
        str(s.get("seat_key") or f"seat_{s.get('seat_id')}")
        for s in seats
        if s.get("seat_id") != my_seat_id
    ]
    pieces = view.get("pieces") or []
    my_pieces = [p for p in pieces if p.get("owner_seat_id") == my_seat_id or str(p.get("owner_seat", "")) == my_seat_key]
    stops = view.get("board_stops") or view.get("stops") or []

    ordered = list(hand)
    if prefer_targeted:
        ordered.sort(key=lambda c: 0 if str(c.get("target_kind", "none")) != "none" else 1)

    for card in ordered:
        cid = str(card.get("card_uid", ""))
        tk = str(card.get("target_kind", "none"))
        if not cid:
            continue
        act: Dict[str, Any] = {"op": "play_card", "card_uid": cid}
        if tk == "none" or tk == "":
            return act
        if tk == "player" and opp_seat_keys:
            act["target_id"] = opp_seat_keys[0]
            return act
        if tk == "piece" and (my_pieces or pieces):
            pick_p = my_pieces[0] if my_pieces else pieces[0]
            act["target_id"] = str(pick_p.get("uid") or pick_p.get("id") or "")
            return act
        if tk == "stop" and stops:
            act["target_id"] = str(stops[0].get("id", ""))
            return act
    return None


def main() -> int:
    print("=== MaiValley UGC Tabletop × Live Wrangler × 3 Real Godot Processes E2E Verifier ===")
    counters = {"pass": 0, "fail": 0}
    godot_bin = _find_godot_bin()
    _ensure_godot_class_cache(godot_bin)
    wrangler = TempWranglerServer()
    clients: List[GodotTabletopClient] = []
    tcp_clients: List[MaiValleyResidentClient] = []

    def _cleanup_all() -> None:
        for tc in tcp_clients:
            try:
                tc.close()
            except Exception:
                pass
        for cl in clients:
            cl.stop()
        wrangler.stop()

    atexit.register(_cleanup_all)

    def _sig_handler(_signum: int, _frame: Any) -> None:
        raise KeyboardInterrupt()

    signal.signal(signal.SIGTERM, _sig_handler)
    signal.signal(signal.SIGINT, _sig_handler)

    try:
        # =====================================================================
        # 0. Boot isolated Wrangler + 3 real Godot IsleKernel instances
        # =====================================================================
        print(f"-- 0. Booting isolated local Cloudflare Wrangler ({wrangler.base_url}) + 3 Godot processes --")
        wrangler.start()
        _check(True, f"0.1 Isolated temporary wrangler dev --local healthy at {wrangler.base_url}", counters)

        host_gw_port = _find_free_port()
        stranger_gw_port = _find_free_port()
        spectator_gw_port = _find_free_port()
        host = GodotTabletopClient(
            godot_bin=godot_bin,
            role="host",
            harbor_url=wrangler.base_url,
            player_name="麦麦",
            home_name="青草岛",
            is_lake=False,
            hair_hex="#D96846",
            top_style=1,
            top_dye="e06e54",
            gateway_port=host_gw_port,
        )
        stranger = GodotTabletopClient(
            godot_bin=godot_bin,
            role="stranger_agent",
            harbor_url=wrangler.base_url,
            player_name="阿树",
            home_name="松岚湖",
            is_lake=True,
            hair_hex="#4A7AC8",
            top_style=2,
            top_dye="5a9e6f",
            gateway_port=stranger_gw_port,
        )
        spectator = GodotTabletopClient(
            godot_bin=godot_bin,
            role="spectator_3rd",
            harbor_url=wrangler.base_url,
            player_name="小风",
            home_name="暖湾岛",
            is_lake=False,
            hair_hex="#C89A4A",
            top_style=0,
            top_dye="7a66c4",
            gateway_port=spectator_gw_port,
        )
        clients.extend([host, stranger, spectator])

        boot_errs: List[Exception] = []

        def _boot_one(cl: GodotTabletopClient) -> None:
            try:
                cl.start(timeout_s=45.0)
            except Exception as exc:
                boot_errs.append(exc)

        threads = [threading.Thread(target=_boot_one, args=(c,)) for c in clients]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        if boot_errs:
            raise boot_errs[0]

        _check(
            all(bool(c.ready.get("ok")) and bool(c.ready.get("harbor_pass_unlocked")) for c in clients),
            "0.2 All 3 isolated Godot IsleKernel instances booted cleanly with harbor_pass",
            counters,
            [c.ready for c in clients],
        )

        # Connect real TCP MaiValleyResidentClient to BOTH Host and Stranger Agent!
        stranger_tcp = MaiValleyResidentClient(
            host="127.0.0.1",
            port=stranger_gw_port,
            timeout=10.0,
        )
        stranger_tcp.connect(retries=5, retry_delay=0.2)
        auth_s = stranger_tcp.authenticate(str(stranger.ready.get("gateway_token", "")), char_id="clover", lease_ttl_ms=120000)
        tcp_clients.append(stranger_tcp)

        host_tcp = MaiValleyResidentClient(
            host="127.0.0.1",
            port=host_gw_port,
            timeout=10.0,
        )
        host_tcp.connect(retries=5, retry_delay=0.2)
        auth_h = host_tcp.authenticate(str(host.ready.get("gateway_token", "")), char_id="clover", lease_ttl_ms=120000)
        tcp_clients.append(host_tcp)

        spectator_tcp = MaiValleyResidentClient(
            host="127.0.0.1",
            port=spectator_gw_port,
            timeout=10.0,
        )
        spectator_tcp.connect(retries=5, retry_delay=0.2)
        auth_p = spectator_tcp.authenticate(str(spectator.ready.get("gateway_token", "")), char_id="clover", lease_ttl_ms=120000)
        tcp_clients.append(spectator_tcp)
        _check(
            bool(auth_h.get("ok")) and bool(auth_s.get("ok")) and bool(auth_p.get("ok")),
            "0.3 Real TCP MaiValleyResidentClient authenticated on Host, Stranger Agent & Spectator gateways",
            counters,
            (auth_h, auth_s, auth_p),
        )

        # =====================================================================
        # 1. All 3 Processes Join Same Live Wrangler Room & Enter Cafe (`zone: "cafe"`)
        # =====================================================================
        print("-- 1. Three-Process Same-Room Join & Harbor Cafe (`zone: 'cafe'`) Entry --")
        dep_h = host.call("depart_harbor")
        dep_s = stranger.call("depart_harbor")
        dep_p = spectator.call("depart_harbor")
        host.fp_id = str(dep_h.get("fp_id", ""))
        stranger.fp_id = str(dep_s.get("fp_id", ""))
        spectator.fp_id = str(dep_p.get("fp_id", ""))

        _check(
            bool(dep_h.get("ok")) and bool(dep_s.get("ok")) and bool(dep_p.get("ok"))
            and len({host.fp_id, stranger.fp_id, spectator.fp_id}) == 3
            and dep_h.get("room_id") == dep_s.get("room_id") == dep_p.get("room_id") == "pub-1",
            f"1.1 All 3 Godot processes connected to live room pub-1 ({host.fp_id}, {stranger.fp_id}, {spectator.fp_id})",
            counters,
            (dep_h, dep_s, dep_p),
        )

        cafe_h = host.call("enter_cafe")
        cafe_s = stranger.call("enter_cafe")
        cafe_p = spectator.call("enter_cafe")
        wp_cafe = host.call("wait_peers", expected_fps=[stranger.fp_id, spectator.fp_id], require_zone="cafe", timeout_s=10.0)
        _check(
            bool(cafe_h.get("ok")) and bool(cafe_s.get("ok")) and bool(cafe_p.get("ok")) and bool(wp_cafe.get("ok")),
            "1.2 Host, Stranger Agent & 3rd Spectator all entered Harbor Cafe (`zone: 'cafe'`)",
            counters,
            (cafe_h, cafe_s, cafe_p, wp_cafe),
        )

        # =====================================================================
        # 2. Confirmed HTTP 200 Upload + Pocket Open (`harbor_secret_cards` / `rules`) +
        #    Stranger Agent One-Shot TCP Observe & Play + 3rd Spectator Zero Hand Leak
        # =====================================================================
        print("-- 2. Confirmed HTTP 200 Upload, Cafe Pocket Open, Stranger Agent TCP Play & Zero Hand Leak --")
        prep_h = host.call("prepare_tidebridge_in_pocket", force_fresh_upload=True)
        expected_blob_hashes = set(prep_h.get("blob_hashes") or [])
        _check(
            bool(prep_h.get("ok"))
            and len(expected_blob_hashes) >= 3
            and len(prep_h.get("sketch_bundle_hashes") or []) >= 1
            and len(prep_h.get("layout_bundle_hashes") or []) >= 1,
            f"2.1 Host prepared built-in 《潮桥湾》 bundles in pocket ({len(expected_blob_hashes)} blobs)",
            counters,
            prep_h,
        )

        # Mount & open Host's REAL IsleTabletopModal in `lobby` mode, then click UI "开桌游玩"!
        hub_lobby = host.call("open_tabletop_hub_lobby", box_id="box_tidebridge_v1")
        _check(
            bool(hub_lobby.get("ok")) and hub_lobby.get("screen_mode") == "lobby",
            "2.1b Host mounted & opened real IsleTabletopModal in `lobby` mode",
            counters,
            hub_lobby,
        )

        open_h = host.call(
            "ui_lobby_open_table",
            box_id="box_tidebridge_v1",
            game_id="harbor_secret_cards",
            play_mode="rules",
            timeout_s=15.0,
        )
        tid = str(open_h.get("table_id", ""))
        uploads_ok = [u for u in (open_h.get("blob_uploads") or []) if u.get("ok") is True]
        uploaded_set = {str(u.get("hash", "")) for u in uploads_ok}
        tbl_sum = open_h.get("table_summary") or {}
        open_hit_keys = set(open_h.get("hit_keys") or [])
        _check(
            bool(open_h.get("ok"))
            and bool(tid)
            and expected_blob_hashes.issubset(uploaded_set)
            and tbl_sum.get("zone") == "cafe"
            and tbl_sum.get("source_kind") == "pocket"
            and tbl_sum.get("game_id") == "harbor_secret_cards"
            and tbl_sum.get("play_mode") == "rules"
            and (open_h.get("view") or {}).get("status") == "lobby"
            and open_h.get("screen_mode") == "lobby"
            and "invite_peer_0" in open_hit_keys
            and "start_lobby_match" in open_hit_keys,
            f"2.2 Host clicked UI '开桌游玩' -> HTTP 200 PUT ({len(expected_blob_hashes)} blobs), received status='lobby' & STAYED in lobby with invite_peer_0 + start_lobby_match ({tid})",
            counters,
            {
                "open_ok": open_h.get("ok"),
                "tid": tid,
                "uploaded_n": len(uploaded_set),
                "expected_n": len(expected_blob_hashes),
                "screen_mode": open_h.get("screen_mode"),
                "view_status": (open_h.get("view") or {}).get("status"),
                "hit_keys": sorted(open_hit_keys),
                "errors": open_h.get("errors"),
            },
        )

        # Close modal and reopen via open_tabletop_hub() -> MUST STILL stay in lobby with invite_peer_0 & start_lobby_match!
        reopen_h = host.call("ui_close_and_reopen_hub")
        reopen_hits = set(reopen_h.get("hit_keys") or [])
        _check(
            bool(reopen_h.get("ok"))
            and reopen_h.get("screen_mode") == "lobby"
            and reopen_h.get("active_table_id") == tid
            and "invite_peer_0" in reopen_hits
            and "start_lobby_match" in reopen_hits,
            "2.2b Closing modal & reopening via open_tabletop_hub() stays in lobby with invite_peer_0 & start_lobby_match",
            counters,
            reopen_h,
        )

        # Host clicks REAL UI invite button (`invite_peer_*`) to invite Stranger Agent!
        inv_h = host.call("ui_lobby_invite_peer", target_fp=stranger.fp_id)
        inv_s = stranger.call("wait_table_invited", table_id=tid, timeout_s=8.0)
        _check(
            bool(inv_h.get("ok")) and bool(inv_s.get("ok")),
            f"2.3 Host clicked real UI invite button ({inv_h.get('clicked_key', '')}) -> Stranger Agent received `table_invited`",
            counters,
            (inv_h, inv_s),
        )

        # Stranger Agent calls REAL TCP MaiValleyResidentClient.observe() -> sees pending invite!
        obs_s_inv = stranger_tcp.observe()
        tt_obs_inv = ((obs_s_inv.get("isle") or {}).get("tabletop") or {})
        pending_invs = tt_obs_inv.get("pending_invites") or []
        matched_inv = next((iv for iv in pending_invs if str(iv.get("table_id", "")) == tid), None)
        _check(
            matched_inv is not None and bool(str(matched_inv.get("invite_id", ""))),
            "2.4 Stranger Agent TCP `observe()` surfaced pending Harbor invite with invite_id",
            counters,
            tt_obs_inv,
        )
        inv_id = str((matched_inv or {}).get("invite_id", ""))

        # Stranger Agent calls REAL TCP tabletop(op="respond_invite", accept=True, role="seat")!
        resp_s = stranger_tcp.tabletop("respond_invite", invite_id=inv_id, accept=True, role="seat")
        s_joined_v = stranger.call("wait_table_view", table_id=tid, timeout_s=8.0)
        _check(
            bool(resp_s.get("ok")) and bool(s_joined_v.get("ok"))
            and (s_joined_v.get("view") or {}).get("viewer_role") == "player",
            "2.5 Stranger Agent accepted invite via TCP `tabletop(op='respond_invite', accept=True, role='seat')` & got seated",
            counters,
            (resp_s, s_joined_v.get("view", {}).get("viewer_role")),
        )

        # 3rd Spectator joins via real WS as spectator
        spec_join = spectator.call("send_table_join", table_id=tid, role="spectator")
        host_seats = host.call("wait_table_seats", table_id=tid, min_seats=2, min_spectators=1, timeout_s=8.0)
        _check(
            bool(spec_join.get("ok")) and bool(host_seats.get("ok"))
            and (spec_join.get("view") or {}).get("viewer_role") == "spectator",
            "2.6 3rd Spectator joined table via real WS as `role='spectator'` (2 seats + 1 spectator)",
            counters,
            (spec_join.get("ok"), host_seats.get("ok"), (spec_join.get("view") or {}).get("viewer_role")),
        )

        # Host clicks REAL UI "开始对局" (`start_lobby_match`) -> deals 3 private cards & auto-transitions to `play`!
        spec_v_idx_before_start = int(spec_join.get("view_count", 0))
        s_v_idx_before_start = int(s_joined_v.get("view_count", 0))
        start_h = host.call("ui_lobby_start_match", table_id=tid, timeout_s=8.0)
        s_start_wait = stranger.call("wait_table_view", table_id=tid, status="playing", after_index=s_v_idx_before_start, timeout_s=8.0)
        spec_start_wait = spectator.call("wait_table_view", table_id=tid, status="playing", after_index=spec_v_idx_before_start, timeout_s=8.0)
        host_v0 = start_h.get("view") or {}
        spec_v0 = spec_start_wait.get("view") or {}
        _check(
            bool(start_h.get("ok")) and bool(s_start_wait.get("ok")) and bool(spec_start_wait.get("ok"))
            and host_v0.get("status") == "playing"
            and len(host_v0.get("my_hand") or []) == 3,
            "2.7 Host clicked real UI `start_lobby_match`; match transitioned to `playing` & dealt 3 private cards to Host",
            counters,
            {"host_status": host_v0.get("status"), "host_hand_n": len(host_v0.get("my_hand") or []), "errors": start_h.get("errors")},
        )

        # Verify Host's already-open IsleTabletopModal AUTOMATICALLY transitioned from `lobby` -> `play`!
        modal_after_start = host.call("inspect_tabletop_modal")
        _check(
            bool(modal_after_start.get("ok"))
            and bool(modal_after_start.get("is_open"))
            and modal_after_start.get("screen_mode") == "play",
            "2.7b Host's open IsleTabletopModal automatically transitioned `lobby` -> `play` on active `table_view`",
            counters,
            modal_after_start,
        )

        # Stranger Agent calls ONE-SHOT TCP tabletop(op="observe_table")!
        ot_s = stranger_tcp.tabletop("observe_table", table_id=tid)
        sv0 = ot_s.get("view") or {}
        s_hand0 = sv0.get("my_hand") or []
        h_hand0 = host_v0.get("my_hand") or []
        s_hand0_uids = [str(c.get("card_uid", "")) for c in s_hand0]
        h_hand0_uids = [str(c.get("card_uid", "")) for c in h_hand0]
        dice_map = sv0.get("dice") or sv0.get("dice_odds") or {}
        tw_die = dice_map.get("tide_weather_die") or {}
        tw_faces = tw_die.get("faces") or []
        prob_sum = sum(float(f.get("probability_pct", 0.0)) for f in tw_faces)
        prob_frac_sum = sum(float(f.get("probability", 0.0)) for f in tw_faces)
        _check(
            bool(ot_s.get("ok"))
            and bool(str(sv0.get("manual", "")).strip())
            and str(sv0.get("phase", "")) == "play"
            and int(sv0.get("turn_number", 0)) >= 1
            and len(s_hand0) == 3
            and set(s_hand0_uids).isdisjoint(set(h_hand0_uids))
            and "tide_weather_die" in dice_map
            and len(tw_faces) == 6
            and (abs(prob_sum - 100.0) < 0.25 or abs(prob_frac_sum - 1.0) < 0.01)
            and isinstance(sv0.get("legal_actions"), list),
            "2.8 Stranger Agent single TCP `tabletop(op='observe_table')` returned manual, phase/turn, 3 unique private cards, real dice probabilities & legal_actions",
            counters,
            {
                "ok": ot_s.get("ok"),
                "manual_len": len(str(sv0.get("manual", ""))),
                "phase": sv0.get("phase"),
                "turn_number": sv0.get("turn_number"),
                "hand_len": len(s_hand0),
                "dice_keys": list(dice_map.keys()),
                "prob_sum": prob_sum,
                "prob_frac_sum": prob_frac_sum,
                "legal_actions": sv0.get("legal_actions"),
            },
        )

        # Verify ZERO hand leakage on Host view (no Stranger cards), Stranger view (no Host cards), AND 3rd Spectator WS + TCP views!
        spec_leak_ok, spec_leak_info = _check_zero_hand_leak(spec_v0, h_hand0_uids + s_hand0_uids)
        spec_tcp_obs = spectator_tcp.observe()
        spec_tcp_tt_summary = ((spec_tcp_obs.get("isle") or {}).get("tabletop") or {})
        spec_tcp_ot = spectator_tcp.tabletop("observe_table", table_id=tid)
        spec_tcp_leak_ok, spec_tcp_leak_info = _check_zero_hand_leak(spec_tcp_ot.get("view") or {}, h_hand0_uids + s_hand0_uids)
        host_json = json.dumps(host_v0, ensure_ascii=False)
        stranger_json = json.dumps(sv0, ensure_ascii=False)
        cross_seat_clean = (
            all(f'"{u}"' not in host_json for u in s_hand0_uids)
            and all(f'"{u}"' not in stranger_json for u in h_hand0_uids)
        )
        _check(
            spec_leak_ok
            and spec_tcp_leak_ok
            and spec_tcp_tt_summary.get("role") == "spectator"
            and spec_tcp_ot.get("role") == "spectator"
            and cross_seat_clean,
            "2.9 3rd Spectator WS & TCP `table_view` (`role=='spectator'`) & opposing seats have ZERO private hand leakage",
            counters,
            {"spectator_ws": spec_leak_info, "spectator_tcp": spec_tcp_leak_info, "spec_summary": spec_tcp_tt_summary, "cross_seat_clean": cross_seat_clean},
        )

        # Alternate real turns: Host plays a player-targeted card THROUGH REAL IsleTabletopModal UI
        # (click card -> verify `target_player_*` seat buttons generated -> click opponent seat button!) -> end_turn!
        ui_play = host.call("ui_play_targeted_player_card", table_id=tid, timeout_s=10.0)
        cur_host_v = ui_play.get("view") or host_v0
        cur_rev = int(cur_host_v.get("state_rev", cur_host_v.get("rev", 1)))
        host_cg_cur = int(ui_play.get("control_gen", 0))
        host_end = host.call(
            "send_table_action_ws",
            table_id=tid,
            action={
                "op": "end_turn",
                "req_id": "e2e_h_end_1",
                "expected_rev": cur_rev,
                "control_gen": host_cg_cur,
            },
        )
        _check(
            bool(ui_play.get("ok"))
            and len(ui_play.get("target_keys") or []) >= 2
            and bool(str(ui_play.get("chosen_target_seat", "")).startswith("seat_"))
            and bool((host_end.get("ack") or {}).get("ok")),
            f"2.10 Host played player-targeted card ({ui_play.get('card_name', '')} -> {ui_play.get('chosen_target_seat', '')}) via real IsleTabletopModal UI & ended turn",
            counters,
            {"ui_play": {k: ui_play.get(k) for k in ("ok", "reason", "card_name", "target_keys", "chosen_target_seat", "rev_before", "rev_after", "control_gen")}, "end_ack": host_end.get("ack")},
        )

        # Wait for Stranger Agent's turn via WS, then observe_table via TCP and act via TCP!
        after_host_rev = int((host_end.get("ack") or {}).get("state_rev", cur_rev + 1))
        s_turn_wait = stranger.call(
            "wait_table_view",
            table_id=tid,
            min_rev=after_host_rev,
            want_is_my_turn=True,
            timeout_s=8.0,
        )
        ot_s_turn = stranger_tcp.tabletop("observe_table", table_id=tid)
        sv_turn = ot_s_turn.get("view") or {}
        s_legals = sv_turn.get("legal_actions") or []
        s_legal_ops = {str(a.get("op", "")) for a in s_legals}
        _check(
            bool(s_turn_wait.get("ok"))
            and bool(sv_turn.get("is_my_turn"))
            and {"draw_card", "play_card", "end_turn"}.issubset(s_legal_ops),
            f"2.11 Stranger Agent received turn via TCP `observe_table` with legal_actions={sorted(s_legal_ops)}",
            counters,
            {"is_my_turn": sv_turn.get("is_my_turn"), "legal_ops": sorted(s_legal_ops)},
        )

        # Stranger Agent TCP: draw_card -> play_card (targeted!) -> end_turn
        s_rev = int(sv_turn.get("state_rev", sv_turn.get("rev", after_host_rev)))
        s_cg = int(ot_s_turn.get("control_gen", 0))
        s_draw_tcp = stranger_tcp.tabletop(
            "act",
            table_id=tid,
            req_id="e2e_s_draw_1",
            expected_rev=s_rev,
            control_gen=s_cg,
            action={"op": "draw_card", "deck_id": "secret_deck"},
        )
        s_draw_ack = stranger.call("wait_table_action_ack", req_id="e2e_s_draw_1", timeout_s=8.0)
        s_after_draw_v = stranger.call("wait_table_view", table_id=tid, min_rev=s_rev + 1, timeout_s=8.0)

        sv_after_draw = (stranger_tcp.tabletop("observe_table", table_id=tid).get("view") or {})
        s_rev2 = int(sv_after_draw.get("state_rev", sv_after_draw.get("rev", s_rev + 1)))
        s_play_act = _build_play_card_action(sv_after_draw, prefer_targeted=True)
        assert s_play_act is not None, "Stranger Agent must have a playable card in hand"
        s_play_tcp = stranger_tcp.tabletop(
            "act",
            table_id=tid,
            req_id="e2e_s_play_1",
            expected_rev=s_rev2,
            control_gen=s_cg,
            action=s_play_act,
        )
        s_play_ack = stranger.call("wait_table_action_ack", req_id="e2e_s_play_1", timeout_s=8.0)
        s_after_play_v = stranger.call("wait_table_view", table_id=tid, min_rev=s_rev2 + 1, timeout_s=8.0)

        sv_after_play = (stranger_tcp.tabletop("observe_table", table_id=tid).get("view") or {})
        s_rev3 = int(sv_after_play.get("state_rev", sv_after_play.get("rev", s_rev2 + 1)))
        s_end_tcp = stranger_tcp.tabletop(
            "act",
            table_id=tid,
            req_id="e2e_s_end_1",
            expected_rev=s_rev3,
            control_gen=s_cg,
            action={"op": "end_turn"},
        )
        s_end_ack = stranger.call("wait_table_action_ack", req_id="e2e_s_end_1", timeout_s=8.0)
        _check(
            bool(s_draw_tcp.get("ok")) and bool((s_draw_ack.get("ack") or {}).get("ok"))
            and bool(s_play_tcp.get("ok")) and bool((s_play_ack.get("ack") or {}).get("ok"))
            and bool(s_end_tcp.get("ok")) and bool((s_end_ack.get("ack") or {}).get("ok"))
            and bool(s_after_draw_v.get("ok")) and bool(s_after_play_v.get("ok")),
            f"2.12 Stranger Agent executed TCP `tabletop(op='act')` draw_card -> play_card ({s_play_act.get('target_id', 'none')}) -> end_turn",
            counters,
            (s_draw_ack.get("ack"), s_play_ack.get("ack"), s_end_ack.get("ack")),
        )

        # =====================================================================
        # 3. Mid-Match Human Takeover (`control_gen`), Idempotent `req_id` &
        #    50s Grace-Window Disconnect/Reconnect Restoration
        # =====================================================================
        print("-- 3. Human Takeover Preemption, Idempotent req_id & 50s Grace Reconnect Restore --")
        rev_back_to_host = int((s_end_ack.get("ack") or {}).get("state_rev", s_rev3 + 1))
        h_turn2 = host.call("wait_table_view", table_id=tid, min_rev=rev_back_to_host, want_is_my_turn=True, timeout_s=8.0)
        _check(bool(h_turn2.get("ok")), "3.1 Turn cleanly returned to Host after Stranger Agent `end_turn`", counters)

        # 3.2 Host human takes over & acts (bumps local _harbor_table_control_gen AND updates server seat.last_control_gen!)
        cg_before_takeover = host_cg_cur
        host_take_act = host.call(
            "human_takeover_and_act",
            table_id=tid,
            seat_id="seat_0",
            also_act=True,
            action={
                "op": "draw_card",
                "deck_id": "secret_deck",
                "req_id": "e2e_h_takeover_draw",
                "expected_rev": rev_back_to_host,
            },
        )
        rev_after_takeover = int((host_take_act.get("ack") or {}).get("state_rev", rev_back_to_host + 1))
        cg_after_takeover = int(host_take_act.get("control_gen", 0))
        _check(
            bool(host_take_act.get("ok"))
            and cg_after_takeover == cg_before_takeover + 1
            and rev_after_takeover == rev_back_to_host + 1,
            f"3.2 Host human takeover bumped `control_gen={cg_after_takeover}` & advanced `state_rev` to {rev_after_takeover}",
            counters,
            host_take_act,
        )

        # 3.3 Stale Agent action (`control_gen=cg_before_takeover`) via Host TCP gateway MUST be rejected with `preempted_by_player`!
        stale_tcp = host_tcp.tabletop(
            "act",
            table_id=tid,
            req_id="e2e_h_stale_agent_tcp",
            expected_rev=rev_after_takeover,
            control_gen=cg_before_takeover,
            action={"op": "draw_card", "deck_id": "secret_deck"},
        )
        # ALSO verify RoomDO server-side rejects an in-flight stale WS frame (`control_gen=cg_before_takeover`) with `preempted_by_player`!
        stale_ws = host.call(
            "send_table_action_ws",
            table_id=tid,
            action={
                "op": "draw_card",
                "deck_id": "secret_deck",
                "req_id": "e2e_h_stale_agent_ws",
                "expected_rev": rev_after_takeover,
                "control_gen": cg_before_takeover,
            },
        )
        stale_ws_ack = stale_ws.get("ack") or {}
        _check(
            (not bool(stale_tcp.get("ok", True)))
            and str(stale_tcp.get("reason", stale_tcp.get("error", ""))) == "preempted_by_player"
            and (not bool(stale_ws_ack.get("ok", True)))
            and str(stale_ws_ack.get("error", "")) == "preempted_by_player"
            and int(stale_ws_ack.get("state_rev", -1)) == rev_after_takeover,
            f"3.3 Stale `control_gen={cg_before_takeover}` action blocked with `preempted_by_player` at BOTH local gateway AND live Wrangler RoomDO (rev unchanged)",
            counters,
            {"stale_tcp": stale_tcp, "stale_ws_ack": stale_ws_ack},
        )

        # 3.4 Resend identical `req_id` (`e2e_h_takeover_draw`) to live Wrangler -> idempotent replay & `state_rev` DOES NOT increment!
        idem_ws = host.call(
            "send_table_action_ws",
            table_id=tid,
            action={
                "op": "draw_card",
                "deck_id": "secret_deck",
                "req_id": "e2e_h_takeover_draw",
                "expected_rev": rev_back_to_host,
                "control_gen": cg_after_takeover,
            },
        )
        idem_ack = idem_ws.get("ack") or {}
        _check(
            bool(idem_ack.get("ok"))
            and bool(idem_ack.get("replayed") or idem_ack.get("idempotent_replay"))
            and int(idem_ack.get("state_rev", -1)) == rev_after_takeover,
            f"3.4 Duplicate `req_id` returned idempotent replay with `state_rev` unchanged ({rev_after_takeover})",
            counters,
            idem_ack,
        )

        # 3.5 Stranger Agent unexpected WS disconnect -> auto-reconnect within 50s grace window!
        s_pre_drop_view = (stranger_tcp.tabletop("observe_table", table_id=tid).get("view") or {})
        s_pre_drop_hand_uids = sorted(str(c.get("card_uid", "")) for c in (s_pre_drop_view.get("my_hand") or []))
        s_pre_drop_seat_id = s_pre_drop_view.get("my_seat_id")
        spec_v_before_reconn = int((spectator.call("inspect_state")).get("view_count", 0))

        reconn_s = stranger.call("simulate_ws_drop_and_wait_resume", timeout_s=16.0)
        restored_v = reconn_s.get("restored_view") or {}
        s_post_reconn_hand_uids = sorted(str(c.get("card_uid", "")) for c in (restored_v.get("my_hand") or []))
        # Also verify via TCP observe_table after reconnect!
        s_post_tcp_v = (stranger_tcp.tabletop("observe_table", table_id=tid).get("view") or {})
        s_post_tcp_uids = sorted(str(c.get("card_uid", "")) for c in (s_post_tcp_v.get("my_hand") or []))

        # Verify Spectator received updated view on reconnect AND still sees ZERO private cards!
        spec_after_reconn = spectator.call("wait_table_view", table_id=tid, after_index=spec_v_before_reconn, timeout_s=6.0)
        spec_v_post = spec_after_reconn.get("view") or (spectator.call("inspect_state").get("last_view") or {})
        host_cur_uids = [str(c.get("card_uid", "")) for c in ((host.call("inspect_state").get("last_view") or {}).get("my_hand") or [])]
        spec_post_clean, spec_post_info = _check_zero_hand_leak(spec_v_post, host_cur_uids + s_post_reconn_hand_uids)

        _check(
            bool(reconn_s.get("ok"))
            and bool(reconn_s.get("resumed"))
            and reconn_s.get("zone") == "cafe"
            and restored_v.get("table_id") == tid
            and restored_v.get("my_seat_id") == s_pre_drop_seat_id
            and s_post_reconn_hand_uids == s_pre_drop_hand_uids
            and s_post_tcp_uids == s_pre_drop_hand_uids
            and len(s_post_reconn_hand_uids) >= 1,
            f"3.5 Stranger Agent WS dropped & auto-resumed within 50s grace in cafe; `welcome` + `table_view` restored exact seat ({s_pre_drop_seat_id}) & private hand ({len(s_post_reconn_hand_uids)} cards)",
            counters,
            {
                "ok": reconn_s.get("ok"),
                "resumed": reconn_s.get("resumed"),
                "zone": reconn_s.get("zone"),
                "seat_before": s_pre_drop_seat_id,
                "seat_after": restored_v.get("my_seat_id"),
                "hand_before": s_pre_drop_hand_uids,
                "hand_after": s_post_reconn_hand_uids,
            },
        )
        _check(
            spec_post_clean,
            "3.6 After reconnect, 3rd Spectator `table_view` STILL contains ZERO private hand cards",
            counters,
            spec_post_info,
        )

        # Cleanly close table & exit cafe for Scenario 4 (outdoor gift delivery!)
        host.call("send_table_leave", table_id=tid)

        # =====================================================================
        # 4. Harbor Outdoor Tabletop Box Gift Delivery Closure (`PUT /blob/:hash` -> `item_drop` -> `item_claim` -> `GET /blob/:hash`)
        # =====================================================================
        print("-- 4. Harbor Outdoor Tabletop Box Gift Delivery Closure --")
        ex_h = host.call("exit_cafe")
        ex_s = stranger.call("exit_cafe")
        mv_h = host.call("move_to_cell", cx=51, cz=64)
        mv_s = stranger.call("move_to_cell", cx=53, cz=64)
        _check(
            bool(ex_h.get("ok")) and bool(ex_s.get("ok")) and bool(mv_h.get("ok")) and bool(mv_s.get("ok")),
            "4.1 Host & Stranger Peer exited cafe to Harbor outdoors within drop/claim range",
            counters,
            (ex_h, ex_s, mv_h, mv_s),
        )

        drop_h = host.call(
            "drop_tabletop_gift",
            box_id="box_tidebridge_v1",
            gx=52,
            gz=64,
            force_fresh_upload=True,
            timeout_s=15.0,
        )
        drop_uid = str(drop_h.get("drop_uid", ""))
        drop_item = (drop_h.get("drop_payload") or {}).get("item") or {}
        drop_meta = drop_item.get("meta") or {}
        drop_ref = drop_meta.get("tabletop_box_ref") or {}
        drop_uploads_ok = [u for u in (drop_h.get("blob_uploads") or []) if u.get("ok") is True]
        _check(
            bool(drop_h.get("ok"))
            and bool(drop_uid)
            and len(drop_uploads_ok) >= 3
            and drop_ref.get("box_id") == "box_tidebridge_v1"
            and drop_ref.get("original_author_fp") == "hb_7469646562726964"
            and drop_ref.get("original_author_name") == "潮桥工坊"
            and len(drop_ref.get("sketch_bundle_hashes") or []) >= 1
            and len(drop_ref.get("layout_bundle_hashes") or []) >= 1,
            f"4.2 Host confirmed HTTP 200 PUT /blob/:hash ({len(drop_uploads_ok)} blobs) & dropped tabletop box gift with `tabletop_box_ref` ({drop_uid})",
            counters,
            {"drop_ok": drop_h.get("ok"), "res": drop_h.get("res"), "drop_uid": drop_uid, "uploads_n": len(drop_uploads_ok), "drop_ref": drop_ref, "errors": drop_h.get("errors")},
        )

        wd_s = stranger.call("wait_drop", drop_uid=drop_uid, timeout_s=8.0)
        cl_s = stranger.call(
            "claim_tabletop_gift",
            drop_uid=drop_uid,
            expect_box_id="box_tidebridge_v1",
            clear_blob_cache=True,
            timeout_s=10.0,
            download_timeout_s=15.0,
        )
        gift_slot = cl_s.get("gift_slot") or {}
        gift_slot_meta = gift_slot.get("meta") or {}
        box_meta = cl_s.get("box_meta") or {}
        lineage = box_meta.get("lineage") or {}
        orig_fp = str(lineage.get("original_author_fp", ""))
        orig_name = str(lineage.get("original_author_name", ""))
        downloaded_hashes = {str(x.get("hash", "")) for x in (cl_s.get("blob_ready_log") or [])}

        _check(
            bool(wd_s.get("ok"))
            and bool(cl_s.get("ok"))
            and bool(cl_s.get("won"))
            and bool(cl_s.get("restored"))
            and len(downloaded_hashes) >= 3
            and bool(cl_s.get("assembled_ok"))
            and int(cl_s.get("assembled_sketches_count", 0)) == 17
            and int(cl_s.get("assembled_instances_count", 0)) == 198
            and int(cl_s.get("assembled_stops_count", 0)) == 16,
            f"4.3 Stranger Peer atomically claimed {drop_uid}, downloaded {len(downloaded_hashes)} blobs via HTTP GET /blob/:hash & restored full 17/198/16 tabletop box",
            counters,
            {
                "won": cl_s.get("won"),
                "restored": cl_s.get("restored"),
                "downloaded_n": len(downloaded_hashes),
                "assembled_ok": cl_s.get("assembled_ok"),
                "sketches": cl_s.get("assembled_sketches_count"),
                "instances": cl_s.get("assembled_instances_count"),
                "stops": cl_s.get("assembled_stops_count"),
                "pending": cl_s.get("pending_downloads"),
                "blob_failed": cl_s.get("blob_failed_log"),
            },
        )
        _check(
            orig_fp == "hb_7469646562726964"
            and orig_fp != host.fp_id
            and orig_name == "潮桥工坊"
            and orig_name != host.player_name
            and box_meta.get("can_edit") is False
            and gift_slot_meta.get("harbor_gift") is True
            and gift_slot_meta.get("sell_price_override") == 0
            and str(gift_slot.get("id", "")) != "furn_camp_stool"
            and cl_s.get("has_camp_stool") is False,
            "4.4 Restored gifted box preserves `original_author` (not giver), `can_edit==false`, `harbor_gift==true`, `sell_price_override==0` & NEVER degrades to `furn_camp_stool`",
            counters,
            {
                "orig_fp": orig_fp,
                "orig_name": orig_name,
                "host_fp": host.fp_id,
                "can_edit": box_meta.get("can_edit"),
                "gift_slot_id": gift_slot.get("id"),
                "gift_slot_meta": gift_slot_meta,
                "has_camp_stool": cl_s.get("has_camp_stool"),
            },
        )

        # =====================================================================
        # 5. Regression A: Tidebridge Remix Auto-Upload Parent Blob on Live Wrangler
        #    (Host Opens Remix Table -> No `remix_parent_not_found` -> Gifts Remix ->
        #     Recipient Restores Parent Blob & Opens Gifted Remix Table on Live Wrangler!)
        # =====================================================================
        print("-- 5. Regression A: Remix Parent Blob Auto-Upload, Live Wrangler Table Open & Gift Recovery --")
        rmx_prep = host.call("create_tidebridge_remix_in_pocket", remix_box_id="box_tidebridge_e2e_rmx")
        rmx_id = str(rmx_prep.get("remix_box_id", ""))
        rmx_parent_h = str(rmx_prep.get("parent_hash", ""))
        _check(
            bool(rmx_prep.get("ok"))
            and bool(rmx_parent_h)
            and rmx_prep.get("meta_source_manifest_hash") == rmx_parent_h
            and rmx_prep.get("bset_source_manifest_hash") == rmx_parent_h
            and bool(rmx_prep.get("bset_has_parent_blob")),
            "5.1 Host created Tidebridge remix with meta.source_manifest_hash == parent_hash & bset.blobs containing parent_hash",
            counters,
            rmx_prep,
        )

        rmx_open = host.call(
            "open_harbor_table_pocket",
            box_id=rmx_id,
            game_id="harbor_secret_cards",
            play_mode="rules",
            timeout_s=15.0,
        )
        rmx_tid = str(rmx_open.get("table_id", ""))
        rmx_up_hashes = {str(u.get("hash", "")) for u in (rmx_open.get("blob_uploads") or []) if u.get("ok") is True}
        _check(
            bool(rmx_open.get("ok"))
            and bool(rmx_tid)
            and rmx_parent_h in rmx_up_hashes
            and not (rmx_open.get("errors") or []),
            f"5.2 Host opened remixed box on live Wrangler WITHOUT manual parent pre-upload (auto-uploaded parent_hash, 0 remix_parent_not_found, tid={rmx_tid})",
            counters,
            {"ok": rmx_open.get("ok"), "tid": rmx_tid, "has_parent_up": rmx_parent_h in rmx_up_hashes, "errors": rmx_open.get("errors")},
        )
        if rmx_tid:
            host.call("send_table_leave", table_id=rmx_tid)

        # Gift the remixed box outdoors -> verify tabletop_box_ref carries source_manifest_hash ->
        # Spectator (who NEVER owned Tidebridge locally!) exits cafe, claims remix, downloads parent_hash via HTTP GET & opens on live Wrangler!
        spectator.call("exit_cafe")
        spectator.call("move_to_cell", cx=53, cz=65)
        rmx_drop = host.call(
            "drop_tabletop_gift",
            box_id=rmx_id,
            gx=52,
            gz=65,
            force_fresh_upload=True,
            timeout_s=15.0,
        )
        rmx_drop_uid = str(rmx_drop.get("drop_uid", ""))
        rmx_drop_ref = (((rmx_drop.get("drop_payload") or {}).get("item") or {}).get("meta") or {}).get("tabletop_box_ref") or {}
        _check(
            bool(rmx_drop.get("ok"))
            and bool(rmx_drop_uid)
            and rmx_drop_ref.get("source_manifest_hash") == rmx_parent_h,
            f"5.3 Host dropped remixed box gift carrying source_manifest_hash={rmx_parent_h[:12]}... ({rmx_drop_uid})",
            counters,
            {"ok": rmx_drop.get("ok"), "drop_ref": rmx_drop_ref, "errors": rmx_drop.get("errors")},
        )

        spectator.call("wait_drop", drop_uid=rmx_drop_uid, timeout_s=8.0)
        rmx_claim = spectator.call(
            "claim_tabletop_gift",
            drop_uid=rmx_drop_uid,
            expect_box_id=rmx_id,
            clear_blob_cache=True,
            timeout_s=10.0,
            download_timeout_s=15.0,
        )
        rmx_dl_hashes = {str(x.get("hash", "")) for x in (rmx_claim.get("blob_ready_log") or [])}
        rmx_recv_box_id = str(rmx_claim.get("local_box_id", ""))
        rmx_recv_meta = rmx_claim.get("box_meta") or {}
        _check(
            bool(rmx_claim.get("ok"))
            and rmx_recv_box_id == rmx_id
            and rmx_parent_h in rmx_dl_hashes
            and rmx_recv_meta.get("source_manifest_hash") == rmx_parent_h,
            f"5.4 Clean Spectator (zero prior Tidebridge blobs) claimed remixed box gift, downloaded parent_hash via HTTP GET & persisted source_manifest_hash ({rmx_recv_box_id})",
            counters,
            {"ok": rmx_claim.get("ok"), "local_box_id": rmx_recv_box_id, "parent_dl": rmx_parent_h in rmx_dl_hashes, "recv_src_h": rmx_recv_meta.get("source_manifest_hash"), "dl_n": len(rmx_dl_hashes)},
        )

        # Clean recipient opens a live Wrangler table using the gifted remix box!
        rmx_recv_open = spectator.call(
            "open_harbor_table_pocket",
            box_id=rmx_recv_box_id,
            game_id="harbor_secret_cards",
            play_mode="rules",
            timeout_s=15.0,
        )
        rmx_recv_tid = str(rmx_recv_open.get("table_id", ""))
        _check(
            bool(rmx_recv_open.get("ok"))
            and bool(rmx_recv_tid)
            and not (rmx_recv_open.get("errors") or []),
            f"5.5 Clean recipient opened gifted remixed box on live Wrangler with ZERO remix_parent_not_found ({rmx_recv_tid})",
            counters,
            {"ok": rmx_recv_open.get("ok"), "tid": rmx_recv_tid, "errors": rmx_recv_open.get("errors")},
        )
        if rmx_recv_tid:
            spectator.call("send_table_leave", table_id=rmx_recv_tid)

        # Verify git worktree stayed 100% clean of node_modules/.wrangler!
        no_pollute = (not (WORKER_SRC / "node_modules").exists()) and (not (WORKER_SRC / ".wrangler").exists())
        _check(no_pollute, "5.6 Repository `valley/harbor-worker/` remained 100% free of `node_modules/` and `.wrangler/`", counters)

        # Verify ZERO Godot SCRIPT ERRORs occurred in ANY of the 3 live client processes!
        script_errs: Dict[str, List[str]] = {}
        for cl in clients:
            errs_cl = [ln.strip() for ln in cl.logs if "SCRIPT ERROR:" in ln]
            if errs_cl:
                script_errs[cl.role] = errs_cl
        _check(
            len(script_errs) == 0,
            "5.7 Zero Godot `SCRIPT ERROR` across all 3 concurrent live IsleKernel processes",
            counters,
            script_errs if script_errs else None,
        )

    except Exception as exc:
        counters["fail"] += 1
        print(f"  [FATAL] Unhandled exception: {exc}", file=sys.stderr)
        import traceback
        traceback.print_exc()
        if wrangler.logs:
            print("--- Wrangler tail ---", file=sys.stderr)
            print("".join(wrangler.logs[-40:]), file=sys.stderr)
        for cl in clients:
            if cl.logs:
                print(f"--- Godot ({cl.role}) tail ---", file=sys.stderr)
                print("".join(cl.logs[-40:]), file=sys.stderr)

    print(f"=== RESULT: pass={counters['pass']} fail={counters['fail']} ===")
    return 0 if counters["fail"] == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
