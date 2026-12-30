#!/usr/bin/env python3
"""Isolated end-to-end verification for standby-first Resident Agent handoff & gateway integration.

Exercises a real headless Godot `IsleKernel` (isolated temp HOME/XDG/save dir, zero tracked artifact writes):
  1. `IsleAgentHandoff` prompt contract + live execution of its extracted Python 3 stdlib TCP snippet
     (read-only `acquire_lease=False` -> `self.observe` -> `events.read` cursor/stream_id ->
      optional --react re-auth `takeover=False` -> `action.submit` -> `session.release`).
  2. Read-only standby connection (`acquire_lease=False`): does NOT acquire a lease, leaves local
     autonomy active, rejects mutating RPCs (`read_only_session`), and inspects `self.observe`
     (reporting or strictly asserting top-level `resident_context` when `--strict` is set).
  3. Non-preemptive lease acquisition (`acquire_lease=True, takeover=False`) + contention guard
     (second non-preemptive client gets `lease_held`) + write action (`react`).
  4. Lease release & local autonomy resumption (`is_agent_online == False`, `hero_life.local == True`,
     and `hero_life.tick` advances autonomous activity cleanly).
  5. Real player interaction (`push_player_private_chat` -> `direct_chat` event) observed during
     read-only standby via `events.read` with advancing `cursor` and stable `stream_id`.
  6. Unpacked `MaiValley-Agent` toolkit built via `build_resident_agent.build()` into a temp zip
     (never modifying tracked `dist/MaiValley-Agent.zip`) and tested over real MCP stdio:
     automatically runs full `resident_context` -> `take_control` -> `act` -> `wait_interaction`
     (with live player interaction) -> `release` when those tools are registered (or enforces them
     when `--strict` / `--require-standby-mcp` is passed).
"""
from __future__ import annotations

import argparse
import json
import os
import select
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Any, Optional
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
GODOT_DIR = ROOT / "godot"
TOOLS_DIR = ROOT / "tools"
sys.path.insert(0, str(TOOLS_DIR))

from build_resident_agent import build as build_agent_zip  # noqa: E402
from mai_valley_resident_sdk import MaiValleyResidentClient  # noqa: E402

GODOT_ERROR_MARKERS = ("SCRIPT ERROR", "Parse Error", "Compile Error", "[FAIL]", "ERROR:")


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _isolated_env(tmp_dir: Path, extra: Optional[dict[str, str]] = None) -> dict[str, str]:
    home_dir = tmp_dir / "home"
    xdg_data = tmp_dir / "xdg_data"
    xdg_config = tmp_dir / "xdg_config"
    xdg_cache = tmp_dir / "xdg_cache"
    appdata = tmp_dir / "appdata"
    localappdata = tmp_dir / "localappdata"
    for d in (home_dir, xdg_data, xdg_config, xdg_cache, appdata, localappdata):
        d.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    for var in (
        "MAI_VALLEY_RESIDENT_PORT",
        "MAI_VALLEY_RESIDENT_WS",
        "MAIVALLEY_PORT",
        "MAIVALLEY_RESIDENT",
        "MAIVALLEY_TOKEN",
        "MAIVALLEY_TOKEN_FILE",
        "MAIVALLEY_TOKEN_CLOVER",
        "MAIVALLEY_TOKEN_FILE_CLOVER",
        "MAIVALLEY_COMPANION_MODE",
        "MAIVALLEY_RELAY_TOKEN",
        "MAIVALLEY_RELAY_ALLOW_ORIGINS",
    ):
        env.pop(var, None)
    env["HOME"] = str(home_dir)
    env["XDG_DATA_HOME"] = str(xdg_data)
    env["XDG_CONFIG_HOME"] = str(xdg_config)
    env["XDG_CACHE_HOME"] = str(xdg_cache)
    env["APPDATA"] = str(appdata)
    env["LOCALAPPDATA"] = str(localappdata)
    if extra:
        env.update(extra)
    return env


def _read_log_tail(log_path: Path, max_chars: int = 4000) -> str:
    if not log_path.is_file():
        return ""
    return log_path.read_text(encoding="utf-8", errors="replace")[-max_chars:]


def _assert_clean_godot_log(label: str, rc: int, log_path: Path) -> None:
    text = log_path.read_text(encoding="utf-8", errors="replace") if log_path.is_file() else ""
    hits = [m for m in GODOT_ERROR_MARKERS if m in text]
    if rc != 0 or hits:
        raise RuntimeError(
            f"{label} failed (rc={rc}, error_markers={hits}):\n--- GODOT LOG TAIL ({log_path.name}) ---\n{text[-4000:]}"
        )


def _terminate_proc(proc: Optional[subprocess.Popen[Any]], wait_s: float = 5.0) -> None:
    if proc is None:
        return
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=wait_s)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=5.0)


def _wait_json(
    path: Path,
    timeout_s: float = 30.0,
    proc: Optional[subprocess.Popen[Any]] = None,
    log_path: Optional[Path] = None,
) -> dict[str, Any]:
    t0 = time.monotonic()
    while time.monotonic() - t0 < timeout_s:
        if path.is_file():
            try:
                return json.loads(path.read_text(encoding="utf-8"))
            except Exception:
                pass
        if proc is not None and proc.poll() is not None:
            tail = _read_log_tail(log_path) if log_path is not None else ""
            raise RuntimeError(f"Godot exited early (rc={proc.returncode}) before {path.name}:\n{tail}")
        time.sleep(0.05)
    tail = _read_log_tail(log_path) if log_path is not None else ""
    raise RuntimeError(f"Timed out waiting for {path}\n{tail}")


def _send_harness_cmd(
    cmd_path: Path,
    ack_path: Path,
    payload: dict[str, Any],
    proc: subprocess.Popen[Any],
    log_path: Path,
    timeout_s: float = 15.0,
) -> dict[str, Any]:
    ack_path.unlink(missing_ok=True)
    tmp = cmd_path.with_name(cmd_path.name + ".tmp")
    tmp.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    tmp.replace(cmd_path)
    res = _wait_json(ack_path, timeout_s=timeout_s, proc=proc, log_path=log_path)
    ack_path.unlink(missing_ok=True)
    return res


def _extract_python_snippet(prompt: str) -> str:
    marker = "```python\n"
    start = prompt.find(marker)
    if start < 0:
        raise AssertionError("Handoff prompt missing ```python code fence")
    end = prompt.find("\n```", start + len(marker))
    if end < 0:
        raise AssertionError("Handoff prompt missing closing ``` code fence")
    return prompt[start + len(marker) : end]


class _McpSession:
    def __init__(self, script_path: Path, cwd: Path, env: dict[str, str]) -> None:
        self.proc = subprocess.Popen(
            [sys.executable, "-B", str(script_path)],
            cwd=str(cwd),
            env=env,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
        )
        self._seq = 0

    def send_rpc(self, method: str, params: dict[str, Any], notify: bool = False) -> Optional[int]:
        assert self.proc.stdin is not None
        rid: Optional[int] = None
        msg: dict[str, Any] = {"jsonrpc": "2.0", "method": method, "params": params}
        if not notify:
            self._seq += 1
            rid = self._seq
            msg["id"] = rid
        self.proc.stdin.write(json.dumps(msg, ensure_ascii=False) + "\n")
        self.proc.stdin.flush()
        return rid

    def read_reply(self, expected_id: int, timeout_s: float = 20.0) -> dict[str, Any]:
        assert self.proc.stdout is not None
        deadline = time.monotonic() + timeout_s
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                raise TimeoutError(f"Timed out waiting for MCP reply id={expected_id}")
            ready, _, _ = select.select([self.proc.stdout], [], [], left)
            if not ready:
                raise TimeoutError(f"Timed out waiting for MCP stdout id={expected_id}")
            line = self.proc.stdout.readline()
            if not line:
                err_txt = self.proc.stderr.read() if self.proc.stderr is not None else ""
                raise EOFError(f"MCP server closed stdout unexpectedly (stderr={err_txt[-1000:]})")
            msg = json.loads(line)
            if msg.get("id") == expected_id:
                if "error" in msg:
                    raise RuntimeError(f"MCP RPC error: {msg['error']}")
                return msg["result"]

    def call_tool(self, name: str, arguments: Optional[dict[str, Any]] = None, timeout_s: float = 20.0) -> dict[str, Any]:
        rid = self.send_rpc("tools/call", {"name": name, "arguments": arguments or {}})
        assert rid is not None
        res = self.read_reply(rid, timeout_s=timeout_s)
        text = res["content"][0]["text"]
        return json.loads(text)

    def close(self) -> None:
        if self.proc.stdin is not None and not self.proc.stdin.closed:
            try:
                self.proc.stdin.close()
            except OSError:
                pass
        if self.proc.poll() is None:
            try:
                rc = self.proc.wait(timeout=6.0)
                if rc != 0:
                    err_txt = self.proc.stderr.read() if self.proc.stderr is not None else ""
                    raise RuntimeError(f"MCP server exited with rc={rc}: {err_txt[-1000:]}")
            except subprocess.TimeoutExpired:
                _terminate_proc(self.proc)
                raise


def _build_wait_interaction_args(
    tool_schema: dict[str, Any],
    context_res: dict[str, Any],
    wait_seconds: int = 8,
) -> dict[str, Any]:
    props = (tool_schema.get("inputSchema") or {}).get("properties") or {}
    args: dict[str, Any] = {}
    if "seconds" in props:
        args["seconds"] = wait_seconds
    elif "timeout_s" in props:
        args["timeout_s"] = wait_seconds
    elif "timeout" in props:
        args["timeout"] = wait_seconds
    if "cursor" in props and isinstance(context_res.get("cursor"), int):
        args["cursor"] = context_res["cursor"]
    if "stream_id" in props and isinstance(context_res.get("stream_id"), str) and context_res["stream_id"]:
        args["stream_id"] = context_res["stream_id"]
    return args


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Isolated real-gateway verification for standby-first Resident Agent handoff & MCP flow."
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help="Require both top-level `resident_context` in self.observe and standby MCP tools (`resident_context`, `take_control`, `wait_interaction`).",
    )
    parser.add_argument(
        "--require-standby-mcp",
        action="store_true",
        help="Fail if `resident_context`/`take_control`/`wait_interaction` are not yet exposed by `mai_valley_mcp.py`.",
    )
    parser.add_argument(
        "--require-standby-api",
        action="store_true",
        help="Fail if top-level `resident_context` is not yet returned by `self.observe`.",
    )
    args = parser.parse_args()
    req_mcp = args.strict or args.require_standby_mcp
    req_api = args.strict or args.require_standby_api

    godot_bin = os.environ.get("GODOT_BIN") or shutil.which("godot") or "/Applications/Godot.app/Contents/MacOS/Godot"
    tmp_dir = Path(tempfile.mkdtemp(prefix="mv_resident_standby_"))
    save_dir = tmp_dir / "saves"
    save_dir.mkdir(parents=True, exist_ok=True)
    godot_env = _isolated_env(tmp_dir)
    tcp_port = _free_port()
    harness_gd = tmp_dir / "standby_harness.gd"

    harness_src = """extends SceneTree
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")

var k: Node = null
var _stop_path: String = ""
var _cmd_path: String = ""
var _ack_path: String = ""
var _quitting: bool = false

func _init() -> void:
\tcall_deferred("_boot")

func _write_json_atomic(path: String, data: Dictionary) -> void:
\tvar tmp_p := path + ".tmp"
\tvar f := FileAccess.open(tmp_p, FileAccess.WRITE)
\tf.store_string(JSON.stringify(data))
\tf.close()
\tDirAccess.rename_absolute(tmp_p, path)

func _boot() -> void:
\tvar save_root := ""
\tvar ready_path := ""
\tvar listen_port := 0
\tfor a in OS.get_cmdline_user_args():
\t\tif a.begins_with("--save-root="): save_root = a.substr("--save-root=".length())
\t\telif a.begins_with("--ready-file="): ready_path = a.substr("--ready-file=".length())
\t\telif a.begins_with("--stop-file="): _stop_path = a.substr("--stop-file=".length())
\t\telif a.begins_with("--cmd-file="): _cmd_path = a.substr("--cmd-file=".length())
\t\telif a.begins_with("--ack-file="): _ack_path = a.substr("--ack-file=".length())
\t\telif a.begins_with("--listen-port="): listen_port = int(a.substr("--listen-port=".length()))
\tvar cat := ValleyCatalog.new()
\tcat.load_all()
\tk = IsleKernelScript.new()
\troot.add_child(k)
\tvar boot_args := PackedStringArray([
\t\t"--isle-slot=standby_verify",
\t\t"--isle-seed=20261231",
\t\t"--isle-sim-utc=1798689600",
\t\t"--resident-port=%d" % listen_port,
\t])
\tvar br: Dictionary = k.call("boot", null, boot_args, save_root)
\tk.ugc_registry.catalog = cat
\tk.interior_stage.catalog = cat
\tk._on_checkin_completed("麦麦", "clover", "north", 0)
\tk.ui_root.dialogue.close_dialogue()
\tvar pc: Vector2i = k.get_player_cell()
\tfor r in range(1, 24):
\t\tvar pitched := false
\t\tfor dx in range(-r, r + 1):
\t\t\tvar c: Vector2i = pc + Vector2i(dx, -r)
\t\t\tif IsleOnboardingScript.can_pitch_tent_at(k.tile_map, c.x, c.y):
\t\t\t\tk._do_pitch_tent(c)
\t\t\t\tpitched = true
\t\t\t\tbreak
\t\tif pitched:
\t\t\tbreak
\tvar gw: Node = k.resident_gateway
\tgw.set("tcp_disabled_by_flag", false)
\tif not bool(gw.get("is_listening")):
\t\tgw.call("start_listening_from_kernel", listen_port)
\tvar handoff: Dictionary = k.copy_coding_agent_connect_prompt("clover")
\tvar info := {
\t\t"boot_ok": bool(br.get("ok", false)),
\t\t"port": int(gw.get("active_port")),
\t\t"is_listening": bool(gw.get("is_listening")),
\t\t"handoff_ok": bool(handoff.get("ok", false)),
\t\t"clover_token": String(handoff.get("token", "")),
\t\t"prompt": String(handoff.get("prompt", "")),
\t\t"agent_online_initial": bool(gw.is_agent_online("clover")),
\t\t"hero_local_initial": bool(k.hero_life.local(k)),
\t}
\t_write_json_atomic(ready_path, info)

func _shutdown_and_quit() -> void:
\tif k != null and is_instance_valid(k):
\t\tif k.resident_gateway != null:
\t\t\tk.resident_gateway.stop_listening()
\t\tif k.interior_stage != null:
\t\t\tk.interior_stage.catalog = null
\t\tk.shutdown_kernel()
\t\tif k.nook_miles != null and k.nook_miles.has_method("bind_session"):
\t\t\tk.nook_miles.call("bind_session", null)
\t\tif k.ugc_registry != null:
\t\t\tk.ugc_registry.catalog = null
\t\tif k.session != null:
\t\t\tk.session._modules.clear()
\t\t\tk.session._ephemeral_modules.clear()
\t\tif k.get_parent() != null:
\t\t\tk.get_parent().remove_child(k)
\t\tk.free()
\tk = null
\tawait process_frame
\tquit(0)

func _handle_cmd(raw: String) -> Dictionary:
\tvar parsed: Variant = JSON.parse_string(raw)
\tif not (parsed is Dictionary):
\t\treturn {"ok": false, "reason": "bad_cmd_json"}
\tvar cmd_d: Dictionary = parsed
\tvar op := String(cmd_d.get("op", ""))
\tvar cid := String(cmd_d.get("cid", "clover"))
\tvar gw: Node = k.resident_gateway
\tif op == "status":
\t\treturn {
\t\t\t"ok": true,
\t\t\t"agent_online": bool(gw.is_agent_online(cid)),
\t\t\t"hero_local": bool(k.hero_life.local(k)),
\t\t\t"autonomy_owner": String(k.autonomy.get_owner(cid)),
\t\t\t"moving": k.player_controller.is_moving(),
\t\t\t"blocked": k.hero_life.blocked(k),
\t\t\t"interior": k.is_interior_active(),
\t\t\t"casting": k.fishing.cast_state,
\t\t\t"mode": k.villagers.life.mode,
\t\t\t"hero_idle": float(k.hero_life.idle),
\t\t\t"hero_activity": String(k.hero_life.activity),
\t\t\t"hero_plan": k.hero_life.plan.duplicate(true),
\t\t}
\telif op == "step_autonomy":
\t\tvar steps := int(cmd_d.get("steps", 12))
\t\tvar dt := float(cmd_d.get("dt", 0.25))
\t\tif bool(cmd_d.get("prime_idle", false)):
\t\t\tk.hero_life.idle = k.hero_life.IDLE_SECONDS + 1.0
\t\t\tk.hero_life.player_hold = 0.0
\t\t\tk.hero_life.wake_grace = 0.0
\t\t\tk.hero_life.routine.quiet = 0.0
\t\tvar before_idle := float(k.hero_life.idle)
\t\tfor _i in range(steps):
\t\t\tk.hero_life.tick(k, dt)
\t\treturn {
\t\t\t"ok": true,
\t\t\t"agent_online": bool(gw.is_agent_online("clover")),
\t\t\t"hero_local": bool(k.hero_life.local(k)),
\t\t\t"idle_before": before_idle,
\t\t\t"idle_after": float(k.hero_life.idle),
\t\t\t"hero_activity": String(k.hero_life.activity),
\t\t\t"hero_walking": bool(k.hero_life.walking),
\t\t\t"hero_plan": k.hero_life.plan.duplicate(true),
\t\t}
\telif op == "push_player_chat":
\t\tvar text := String(cmd_d.get("text", "你好呀"))
\t\tvar res: Dictionary = gw.push_player_private_chat(cid, text)
\t\treturn {
\t\t\t"ok": bool(res.get("ok", false)),
\t\t\t"agent_online": bool(gw.is_agent_online(cid)),
\t\t\t"event": res.get("event", {}),
\t\t}
\treturn {"ok": false, "reason": "unknown_op"}

func _process(_delta: float) -> bool:
\tif _quitting:
\t\treturn false
\tif k != null and k.resident_gateway != null:
\t\tk.resident_gateway.poll_once()
\tif not _cmd_path.is_empty() and FileAccess.file_exists(_cmd_path):
\t\tvar raw := FileAccess.get_file_as_string(_cmd_path).strip_edges()
\t\tif raw.is_empty():
\t\t\treturn false
\t\tDirAccess.remove_absolute(_cmd_path)
\t\t_write_json_atomic(_ack_path, _handle_cmd(raw))
\tif not _stop_path.is_empty() and FileAccess.file_exists(_stop_path):
\t\t_quitting = true
\t\tcall_deferred("_shutdown_and_quit")
\treturn false
"""
    harness_gd.write_text(harness_src, encoding="utf-8")

    ready_path = tmp_dir / "ready.json"
    stop_path = tmp_dir / "stop.flag"
    cmd_path = tmp_dir / "cmd.json"
    ack_path = tmp_dir / "ack.json"
    log_path = tmp_dir / "godot_standby.log"

    proc: Optional[subprocess.Popen[Any]] = None
    log_f = None
    mcp: Optional[_McpSession] = None
    open_clients: list[MaiValleyResidentClient] = []
    checks = 0
    try:
        log_f = log_path.open("w+", encoding="utf-8", errors="replace")
        proc = subprocess.Popen(
            [
                godot_bin,
                "--headless",
                "--audio-driver",
                "Dummy",
                "--path",
                str(GODOT_DIR),
                "-s",
                str(harness_gd),
                "--",
                f"--save-root={save_dir}",
                f"--ready-file={ready_path}",
                f"--stop-file={stop_path}",
                f"--cmd-file={cmd_path}",
                f"--ack-file={ack_path}",
                f"--listen-port={tcp_port}",
            ],
            env=godot_env,
            stdout=log_f,
            stderr=subprocess.STDOUT,
        )

        info = _wait_json(ready_path, timeout_s=35.0, proc=proc, log_path=log_path)
        assert info["boot_ok"] and info["is_listening"], info
        assert info["handoff_ok"] and info["agent_online_initial"] is False and info["hero_local_initial"] is True, info
        live_port = int(info["port"])
        token = str(info["clover_token"])
        prompt = str(info["prompt"])
        assert live_port > 0 and token.startswith("mvr_"), info

        # 1. Handoff prompt contract + live execution of extracted zero-restart Python script
        for needle in (
            "resident_context",
            "take_control",
            "wait_interaction",
            "release",
            "acquire_lease",
            "events.read",
            "stream_id",
            "session.authenticate",
            "self.observe",
            "action.submit",
            "mai_valley_mcp.py",
            "memory_scope",
        ):
            assert needle in prompt, f"Handoff prompt missing expected token {needle!r}"
        py_code = _extract_python_snippet(prompt)
        assert f"DEFAULT_PORT = {live_port}" in py_code, "Extracted script missing DEFAULT_PORT"
        assert token in py_code, "Extracted script missing issued token"
        py_file = tmp_dir / "handoff_quickstart.py"
        py_file.write_text(py_code + "\n", encoding="utf-8")
        py_run = subprocess.run(
            [sys.executable, "-B", str(py_file)],
            env=godot_env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            timeout=20.0,
        )
        assert py_run.returncode == 0, f"Handoff quickstart script failed: stdout={py_run.stdout} stderr={py_run.stderr}"
        qs_out = json.loads(py_run.stdout.strip().splitlines()[-1])
        assert qs_out["ro_ok"] is True and qs_out["char_id"] == "clover", qs_out
        assert isinstance(qs_out["cursor"], int) and isinstance(qs_out["stream_id"], str) and qs_out["stream_id"], qs_out
        assert not qs_out["lease_acquired"] and qs_out["act"] is None, qs_out
        if req_api:
            assert qs_out["resident_context"]["memory_scope"].endswith("/clover")
        qs_out = json.loads(subprocess.check_output(
            [sys.executable, "-B", str(py_file), "--react"], env=godot_env, timeout=15, text=True
        ).strip().splitlines()[-1])
        assert qs_out["lease_acquired"] is True and qs_out["released"] is True, qs_out
        assert isinstance(qs_out["act"], dict) and qs_out["act"].get("ok") is True, qs_out
        saved_tok = (Path(godot_env["HOME"]) / ".config" / "maivalley" / "clover.token").read_text(encoding="utf-8").strip()
        assert saved_tok == token
        st_after_qs = _send_harness_cmd(cmd_path, ack_path, {"op": "status"}, proc, log_path)
        assert st_after_qs["agent_online"] is False and st_after_qs["hero_local"] is True, st_after_qs
        checks += 1
        print("[PASS] 1. IsleAgentHandoff standby prompt contract & live extracted Python TCP quickstart")

        # 2. Read-only standby request (acquire_lease=False) leaves autonomy untouched and blocks writes
        ro_client = MaiValleyResidentClient(port=live_port, timeout=10.0).connect()
        open_clients.append(ro_client)
        ro_auth = ro_client.authenticate(token, char_id="clover", acquire_lease=False)
        assert ro_auth.get("ok") is True and ro_auth.get("lease_acquired") is False, ro_auth
        assert ro_auth.get("read_only_session") is True and not ro_auth.get("lease_id"), ro_auth
        st_ro = _send_harness_cmd(cmd_path, ack_path, {"op": "status"}, proc, log_path)
        assert st_ro["agent_online"] is False and st_ro["hero_local"] is True, st_ro

        obs_ro = ro_client.observe()
        assert obs_ro.get("ok") is True and obs_ro.get("char_id") == "clover", obs_ro
        has_top_ctx = isinstance(obs_ro.get("resident_context"), dict)
        if req_api:
            brief = ro_client.observe(context_only=True)
            assert brief.get("ok") is True and "isle" not in brief, brief.keys()
            assert brief["resident_context"]["memory_scope"] == obs_ro["resident_context"]["memory_scope"]
            def wire_size(value):
                return len(json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode("utf-8"))
            print(f"Observation size in bytes: full={wire_size(obs_ro)} context={wire_size(brief)}")
            assert wire_size(brief) < wire_size(obs_ro)
            assert has_top_ctx, f"--require-standby-api set, but self.observe lacks top-level resident_context: keys={sorted(obs_ro.keys())}"
        ev_init = ro_client.events_read(cursor=int(ro_auth.get("cursor", 0)), limit=32)
        assert ev_init.get("ok") is True and isinstance(ev_init.get("stream_id"), str) and ev_init["stream_id"], ev_init
        standby_cursor = int(ev_init.get("cursor", ro_auth.get("cursor", 0)))
        standby_stream_id = str(ev_init["stream_id"])

        ro_write = ro_client.action_submit("react", {"reaction": "happy"}, request_id="ro_write_blocked")
        assert ro_write.get("ok") is False and ro_write.get("reason") == "read_only_session", ro_write
        checks += 1
        ctx_note = "top-level resident_context present" if has_top_ctx else "top-level resident_context pending parallel game API"
        print(f"[PASS] 2. Read-only standby (`acquire_lease=False`), autonomy preserved, write rejected ({ctx_note})")

        # 3. Non-preemptive lease acquisition (`takeover=False`), contention guard & write action
        rw_client = MaiValleyResidentClient(port=live_port, timeout=10.0).connect()
        open_clients.append(rw_client)
        rw_auth = rw_client.authenticate(token, char_id="clover", acquire_lease=True, takeover=False, lease_ttl_ms=60000)
        assert rw_auth.get("ok") is True and rw_auth.get("lease_acquired") is True and rw_auth.get("lease_id"), rw_auth
        st_rw = _send_harness_cmd(cmd_path, ack_path, {"op": "status"}, proc, log_path)
        assert st_rw["agent_online"] is True and st_rw["hero_local"] is False, st_rw

        # Non-preemptive second client must NOT steal the active lease
        contender = MaiValleyResidentClient(port=live_port, timeout=10.0).connect()
        open_clients.append(contender)
        contend_res = contender.authenticate(token, char_id="clover", acquire_lease=True, takeover=False, lease_ttl_ms=60000)
        assert contend_res.get("ok") is False and contend_res.get("reason") == "lease_held", contend_res
        contender.close()

        obs_rw = rw_client.observe()
        assert obs_rw.get("ok") is True, obs_rw
        act_res = rw_client.action_submit("react", {"reaction": "happy"}, request_id="standby_act_1")
        assert act_res.get("ok") is True, act_res
        note = "周末一起去看湖。"
        if req_api:
            revision = obs_rw["resident_context"]["document"]["revision"]
            wrote = rw_client.edit_memory("add", revision, text=note, request_id="standby_note")
            assert wrote.get("ok"), wrote
        checks += 1
        print("[PASS] 3. Non-preemptive lease acquisition, contention guard (`lease_held`), and write action")

        # 4. Release returns control cleanly & local autonomy resumes
        rel_res = rw_client.release(reason="standby_done")
        assert rel_res.get("ok") is True and rel_res.get("released") is True, rel_res
        rw_client.close()
        st_rel = _send_harness_cmd(cmd_path, ack_path, {"op": "status"}, proc, log_path)
        assert st_rel["agent_online"] is False and st_rel["hero_local"] is True, st_rel
        auto_step = _send_harness_cmd(
            cmd_path,
            ack_path,
            {"op": "step_autonomy", "prime_idle": True, "steps": 20, "dt": 0.25},
            proc,
            log_path,
        )
        assert auto_step["ok"] is True and auto_step["agent_online"] is False and auto_step["hero_local"] is True, auto_step
        autonomy_progressed = (
            auto_step["idle_after"] != auto_step["idle_before"]
            or bool(auto_step.get("hero_activity"))
            or bool(auto_step.get("hero_walking"))
            or bool(auto_step.get("hero_plan"))
        )
        assert autonomy_progressed, f"Local autonomy did not advance after release: {auto_step}"
        checks += 1
        print("[PASS] 4. Lease release restores `hero_life.local == True` and local autonomy progresses")

        # 5. Real player interaction observed in read-only standby via events.read (cursor + stream_id)
        chat_text = "今天海风很舒服，一起去散步吗？"
        chat_ack = _send_harness_cmd(
            cmd_path,
            ack_path,
            {"op": "push_player_chat", "cid": "clover", "text": chat_text},
            proc,
            log_path,
        )
        assert chat_ack["ok"] is True and chat_ack["agent_online"] is False, chat_ack
        ev_after = ro_client.events_read(cursor=standby_cursor, limit=32)
        assert ev_after.get("ok") is True and str(ev_after.get("stream_id", "")) == standby_stream_id, ev_after
        new_cursor = int(ev_after.get("cursor", standby_cursor))
        assert new_cursor > standby_cursor, ev_after
        evs = ev_after.get("events") or []
        hit = next(
            (e for e in evs if e.get("kind") == "direct_chat" and (e.get("payload") or {}).get("text") == chat_text),
            None,
        )
        assert hit is not None, f"Expected direct_chat event in standby events.read: {ev_after}"
        ev_dedup = ro_client.events_read(cursor=new_cursor, limit=32)
        assert ev_dedup.get("ok") is True and (ev_dedup.get("events") or []) == [], ev_dedup
        ro_client.close()
        checks += 1
        print("[PASS] 5. Real player `direct_chat` interaction detected in read-only standby (`cursor` & `stream_id`)")

        # 6. Build isolated MaiValley-Agent.zip into tmp_dir (never touches dist/) and exercise unpacked MCP stdio
        tmp_zip = tmp_dir / "MaiValley-Agent.zip"
        build_agent_zip(tmp_zip)
        unpack_dir = tmp_dir / "unpacked"
        with ZipFile(tmp_zip, "r") as zf:
            zf.extractall(unpack_dir)
        mcp_script = unpack_dir / "MaiValley-Agent" / "mai_valley_mcp.py"
        assert mcp_script.is_file(), "Unpacked MaiValley-Agent/mai_valley_mcp.py missing"

        tok_cfg = tmp_dir / "home" / ".config" / "maivalley" / "clover.token"
        tok_cfg.parent.mkdir(parents=True, exist_ok=True)
        tok_cfg.write_text(token, encoding="utf-8")

        mcp_env = _isolated_env(
            tmp_dir,
            {
                "MAIVALLEY_PORT": str(live_port),
                "MAIVALLEY_RESIDENT": "clover",
                "MAIVALLEY_TOKEN_FILE": str(tok_cfg),
            },
        )

        mcp = _McpSession(mcp_script, unpack_dir, mcp_env)
        init_id = mcp.send_rpc("initialize", {"protocolVersion": "2025-11-25"})
        assert init_id is not None
        init_res = mcp.read_reply(init_id)
        assert "capabilities" in init_res, init_res
        mcp.send_rpc("notifications/initialized", {}, notify=True)
        list_id = mcp.send_rpc("tools/list", {})
        assert list_id is not None
        tools_list = mcp.read_reply(list_id)["tools"]
        tools_by_name = {t["name"]: t for t in tools_list}
        has_standby_mcp = all(n in tools_by_name for n in ("resident_context", "take_control", "wait_interaction"))

        if has_standby_mcp:
            ctx_res = mcp.call_tool("resident_context", {})
            assert ctx_res.get("ok") is True, ctx_res
            if req_api:
                assert note in ctx_res["resident_context"]["memory"], ctx_res
                assert ctx_res["resident_context"]["memory_scope"] == obs_rw["resident_context"]["memory_scope"]
            st_mcp_ro = _send_harness_cmd(cmd_path, ack_path, {"op": "status"}, proc, log_path)
            assert st_mcp_ro["agent_online"] is False and st_mcp_ro["hero_local"] is True, st_mcp_ro

            tc_res = mcp.call_tool("take_control", {})
            assert tc_res.get("ok") is True, tc_res
            st_mcp_rw = _send_harness_cmd(cmd_path, ack_path, {"op": "status"}, proc, log_path)
            assert st_mcp_rw["agent_online"] is True, st_mcp_rw

            mcp_act = mcp.call_tool("act", {"verb": "react", "args": {"reaction": "happy"}})
            assert mcp_act.get("ok") is True, (mcp_act, st_mcp_rw, auto_step)

            wait_args = _build_wait_interaction_args(tools_by_name["wait_interaction"], ctx_res, wait_seconds=8)
            wait_id = mcp.send_rpc("tools/call", {"name": "wait_interaction", "arguments": wait_args})
            assert wait_id is not None
            # Wait briefly for wait_interaction to release the lease, then send a real player chat interaction!
            lease_released_while_waiting = False
            t_wait = time.monotonic()
            while time.monotonic() - t_wait < 4.0:
                st_w = _send_harness_cmd(cmd_path, ack_path, {"op": "status"}, proc, log_path)
                if st_w["agent_online"] is False:
                    lease_released_while_waiting = True
                    break
                time.sleep(0.1)
            assert lease_released_while_waiting, "wait_interaction did not release resident lease while waiting"

            mcp_chat_text = "MCP 待机唤醒测试：你在院子里吗？"
            chat_ack2 = _send_harness_cmd(
                cmd_path,
                ack_path,
                {"op": "push_player_chat", "cid": "clover", "text": mcp_chat_text},
                proc,
                log_path,
            )
            assert chat_ack2["ok"] is True, chat_ack2
            wait_reply = mcp.read_reply(wait_id, timeout_s=15.0)
            wait_res = json.loads(wait_reply["content"][0]["text"])
            assert wait_res.get("ok") is True and wait_res.get("triggered") is True, wait_res
            assert wait_res["primary_event"]["kind"] == "direct_chat", wait_res
            assert mcp_chat_text in json.dumps(wait_res["events"], ensure_ascii=False), wait_res

            rel_mcp = mcp.call_tool("release", {})
            assert rel_mcp.get("ok") is True, rel_mcp
            st_mcp_end = _send_harness_cmd(cmd_path, ack_path, {"op": "status"}, proc, log_path)
            assert st_mcp_end["agent_online"] is False and st_mcp_end["hero_local"] is True, st_mcp_end
            checks += 1
            print("[PASS] 6. Unpacked MaiValley-Agent MCP full standby loop (resident_context -> take_control -> act -> wait_interaction -> release)")
        else:
            if req_mcp:
                raise AssertionError(
                    f"--require-standby-mcp set, but unpacked mai_valley_mcp.py tools={sorted(tools_by_name.keys())}"
                )
            obs_mcp = mcp.call_tool("observe", {})
            assert obs_mcp.get("ok") is True and obs_mcp.get("char_id") == "clover", obs_mcp
            rel_mcp = mcp.call_tool("release", {})
            assert rel_mcp.get("ok") is True, rel_mcp
            st_mcp_end = _send_harness_cmd(cmd_path, ack_path, {"op": "status"}, proc, log_path)
            assert st_mcp_end["agent_online"] is False and st_mcp_end["hero_local"] is True, st_mcp_end
            checks += 1
            print(
                "[PASS] 6. Unpacked MaiValley-Agent MCP smoke (observe + release -> autonomy restored); "
                "standby tools pending parallel MCP merge (use --strict once integrated)"
            )

        mcp.close()
        mcp = None

        stop_path.write_text("stop", encoding="utf-8")
        rc = proc.wait(timeout=15)
        proc = None
        log_f.flush()
        log_f.close()
        log_f = None
        _assert_clean_godot_log("Standby Godot harness", rc, log_path)

        print(f"\n=== VERIFY RESIDENT STANDBY: {checks}/{checks} PASS ===")
        return 0
    finally:
        for cli in open_clients:
            try:
                cli.close()
            except Exception:
                pass
        if mcp is not None:
            try:
                mcp.close()
            except Exception:
                _terminate_proc(mcp.proc)
        _terminate_proc(proc)
        if log_f is not None:
            try:
                log_f.flush()
                log_f.close()
            except Exception:
                pass
        if proc is not None and log_path.is_file():
            tail = _read_log_tail(log_path, 4000)
            if any(m in tail for m in GODOT_ERROR_MARKERS):
                print(f"GODOT LOG TAIL ({log_path.name}):\n{tail}")
        shutil.rmtree(tmp_dir, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
