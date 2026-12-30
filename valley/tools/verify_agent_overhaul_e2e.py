#!/usr/bin/env python3
"""Comprehensive End-to-End Verification for Mai Valley Agent Integration Overhaul (All 18 Fixes).

Exercises real headless Godot `IsleKernel` + `MaiValleyWsRelayHub` + `MaiValleyResidentClient` + `mai_valley_mcp.py`:
  1. Settings UI credential issuance persists across save-slot reboot + read-only guard (`#1`, `#10`, `#17`)
  2. Outbound `WebSocketPeer` relay (`--no-resident-gateway --resident-ws=ws://...`) multiplexing concurrent
     `clover` + `starter_uchi` SDK sessions AND `MAIVALLEY_RESIDENT=both` MCP stdio server (`#2`, `#11`, `#14`, `#18`)
  3. Day-1 `cabin_pending` observation + `place_partner_cabin` + daytime `in_cabin` auto-emerge on `walk(destination="manager")` (`#2`, `#6`)
  4. Symmetric Hero `create_ugc_item` + `wear_design`/`clear_design` + `manage_pocket` (`lock`/`unlock`/`split`) +
     `store_item` (`deposit`/`withdraw`) + `craft_diy` + `claim_mail` (`#7`)
  5. Partner spatial/daily-cap/doorway rules (`shake_tree` 3/day cap, `place_item` `blocks_doorway`, `walk` nav check),
     Partner 13x13 `scene.map`, `manager_only` ACNH field pruning, spoiled food filtering, and dual-resident `IsleDailyBook` (`#5`, `#8`, `#12`, `#16`, `#17`)
"""
from __future__ import annotations

import argparse
import asyncio
import inspect
import json
import os
import secrets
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
from urllib.parse import urlencode

ROOT = Path(__file__).resolve().parents[2]
VALLEY_DIR = ROOT / "valley"
GODOT_DIR = VALLEY_DIR / "godot"
sys.path.insert(0, str(VALLEY_DIR / "tools"))

from mai_valley_resident_sdk import MaiValleyResidentClient  # noqa: E402
from mai_valley_ws_relay import MaiValleyWsRelayHub  # noqa: E402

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
    for leaked_var in (
        "MAI_VALLEY_RESIDENT_PORT",
        "MAI_VALLEY_RESIDENT_WS",
        "MAIVALLEY_PORT",
        "MAIVALLEY_RELAY_TOKEN",
        "MAIVALLEY_RELAY_ALLOW_ORIGINS",
    ):
        env.pop(leaked_var, None)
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
    text = log_path.read_text(encoding="utf-8", errors="replace")
    return text[-max_chars:]


def _assert_clean_godot_log(label: str, rc: int, log_path: Path) -> None:
    text = log_path.read_text(encoding="utf-8", errors="replace") if log_path.is_file() else ""
    hits = [m for m in GODOT_ERROR_MARKERS if m in text]
    if rc != 0 or hits:
        tail = text[-4000:]
        raise RuntimeError(
            f"{label} failed (rc={rc}, error_markers={hits}):\n--- GODOT LOG TAIL ({log_path.name}) ---\n{tail}"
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
) -> dict:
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
        time.sleep(0.1)
    tail = _read_log_tail(log_path) if log_path is not None else ""
    raise RuntimeError(f"Timed out waiting for {path}\n{tail}")


def _atomic_write_text(path: Path, text: str) -> None:
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(text, encoding="utf-8")
    tmp.replace(path)


def _read_mcp_line(mcp_proc: subprocess.Popen[str], timeout_s: float = 20.0) -> str:
    assert mcp_proc.stdout is not None
    ready, _, _ = select.select([mcp_proc.stdout], [], [], timeout_s)
    if not ready:
        raise TimeoutError(f"Timed out after {timeout_s:.1f}s waiting for MCP stdout reply")
    line = mcp_proc.stdout.readline()
    if not line:
        raise EOFError("MCP server closed stdout unexpectedly")
    return line


class _BgRelay:
    def __init__(self, ws_port: int, tcp_port: int, ws_token: str = "") -> None:
        self.ws_port = ws_port
        self.tcp_port = tcp_port
        self._explicit_ws_token = ws_token
        self.loop = asyncio.new_event_loop()
        hub_kwargs: dict[str, Any] = {}
        init_params = inspect.signature(MaiValleyWsRelayHub.__init__).parameters
        token_param = ""
        for cand in ("ws_token", "relay_token", "token"):
            if cand in init_params:
                token_param = cand
                break
        if token_param:
            chosen_token = ws_token or secrets.token_urlsafe(24)
            hub_kwargs[token_param] = chosen_token
        self.hub = MaiValleyWsRelayHub("127.0.0.1", ws_port, "127.0.0.1", tcp_port, **hub_kwargs)
        self._ready = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)

    @property
    def effective_ws_token(self) -> str:
        for attr in ("ws_token", "relay_token", "token", "_ws_token", "_relay_token"):
            val = getattr(self.hub, attr, None)
            if isinstance(val, str) and val.strip():
                return val.strip()
        return self._explicit_ws_token.strip()

    def build_game_ws_url(self) -> str:
        base = f"ws://127.0.0.1:{self.hub.ws_port}/game"
        tok = self.effective_ws_token
        if tok:
            return f"{base}?{urlencode({'token': tok})}"
        return base

    def start(self) -> None:
        self._thread.start()
        assert self._ready.wait(5.0), "WS relay failed to start"

    def _run(self) -> None:
        asyncio.set_event_loop(self.loop)
        self.loop.run_until_complete(self.hub.start())
        self._ready.set()
        self.loop.run_forever()

    def stop(self) -> None:
        async def _shutdown() -> None:
            await self.hub.close()
            self.loop.stop()

        if self.loop.is_running():
            fut = asyncio.run_coroutine_threadsafe(_shutdown(), self.loop)
            try:
                fut.result(timeout=5.0)
            except Exception:
                pass
        self._thread.join(timeout=5.0)
        if not self.loop.is_closed():
            self.loop.close()


def main() -> int:
    parser = argparse.ArgumentParser(description="Mai Valley Agent Integration Overhaul E2E verification.")
    parser.add_argument(
        "--ws-token",
        default=os.environ.get("MAIVALLEY_RELAY_TOKEN", ""),
        help="Optional WebSocket relay auth token to pass to MaiValleyWsRelayHub and --resident-ws",
    )
    args = parser.parse_args()

    godot_bin = os.environ.get("GODOT_BIN") or shutil.which("godot") or "/Applications/Godot.app/Contents/MacOS/Godot"
    tmp_dir = Path(tempfile.mkdtemp(prefix="mv_agent_overhaul_"))
    save_dir = tmp_dir / "saves"
    save_dir.mkdir(parents=True, exist_ok=True)
    godot_env = _isolated_env(tmp_dir)
    harness_gd = tmp_dir / "overhaul_harness.gd"

    harness_src = """extends SceneTree
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const Navigation = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
var k: Node = null
var _stop_path: String = ""
var _cmd_path: String = ""
var _ack_path: String = ""
var _quitting: bool = false

func _init() -> void:
\tcall_deferred("_boot")

func _boot() -> void:
\tvar save_root := ""
\tvar ready_path := ""
\tvar ws_url := ""
\tvar phase := "1"
\tfor a in OS.get_cmdline_user_args():
\t\tif a.begins_with("--save-root="): save_root = a.substr("--save-root=".length())
\t\telif a.begins_with("--ready-file="): ready_path = a.substr("--ready-file=".length())
\t\telif a.begins_with("--stop-file="): _stop_path = a.substr("--stop-file=".length())
\t\telif a.begins_with("--cmd-file="): _cmd_path = a.substr("--cmd-file=".length())
\t\telif a.begins_with("--ack-file="): _ack_path = a.substr("--ack-file=".length())
\t\telif a.begins_with("--ws-url="): ws_url = a.substr("--ws-url=".length())
\t\telif a.begins_with("--phase="): phase = a.substr("--phase=".length())
\tvar cat := ValleyCatalog.new()
\tcat.load_all()
\tk = IsleKernelScript.new()
\troot.add_child(k)
\tvar boot_args := PackedStringArray([
\t\t"--isle-slot=overhaul_e2e",
\t\t"--isle-seed=20260404",
\t\t"--isle-sim-utc=1781452800",
\t\t"--resident-ws=" + ws_url,
\t])
\tvar br: Dictionary = k.call("boot", null, boot_args, save_root)
\tk.resident_gateway.set("tcp_disabled_by_flag", true)
\tk.ugc_registry.catalog = cat
\tk.interior_stage.catalog = cat
\tvar info := {"boot_ok": bool(br.get("ok", false)), "phase": phase}
\tif phase == "1":
\t\t# Verify pre-checkin settings roster returns ["clover", "starter_uchi"] & fallback name "主角" (#17)
\t\tvar sm = k.ui_root.settings_modal
\t\tinfo["pre_checkin_ids"] = sm._resident_ids()
\t\tvar saved_pn: String = k.onboarding.player_name
\t\tk.onboarding.player_name = ""
\t\tinfo["empty_hero_name_fallback"] = sm._resident_display_name("clover")
\t\tk.onboarding.player_name = saved_pn
\t\t# Complete checkin -> leaves cabin_pending = true & tent_pending = true!
\t\tk._on_checkin_completed("茶茶", "clover", "north", 0)
\t\tk.ui_root.dialogue.close_dialogue()
\t\t# Pitch player tent near spawn + seed materials, spoiled food, workbench & mail!
\t\tvar pc: Vector2i = k.get_player_cell()
\t\tfor r in range(1, 28):
\t\t\tvar done_t := false
\t\t\tfor dx in range(-r, r + 1):
\t\t\t\tvar c: Vector2i = pc + Vector2i(dx, -r)
\t\t\t\tif IsleOnboardingScript.can_pitch_tent_at(k.tile_map, c.x, c.y):
\t\t\t\t\tk._do_pitch_tent(c)
\t\t\t\t\tdone_t = true
\t\t\t\t\tbreak
\t\t\tif done_t: break
\t\tk.home.request_house_upgrade(k.onboarding, true, k.tile_map)
\t\tk.pockets.add_item("tree_branch", 8)
\t\tk.pockets.add_item("spoiled_food", 1)
\t\tk.pockets.add_item("fruit_apple", 3)
\t\tk.villagers.add_item_to_villager_inventory("starter_uchi", "furn_wooden_chair", false)
\t\tk.mailbox.deliver_letter("海燕", "欢迎包裹", "祝新家愉快！", k.clock.get_current_day_key(), {"item_id": "camp_lantern", "qty": 1})
\t\t# Verify read-only guard on IsleSettingsModal (#1)
\t\tk.session.read_only = true
\t\tsm._selected_resident_idx = 0
\t\tsm._issue_token_for_selected()
\t\tinfo["readonly_feedback"] = sm._feedback_text
\t\tinfo["readonly_blocked"] = not k.resident_gateway.has_credential("clover")
\t\tk.session.read_only = false
\t\t# Issue BOTH tokens through the REAL IsleSettingsModal UI flow (#1) -> must auto-commit to disk!
\t\tsm._selected_resident_idx = 0
\t\tsm._issue_token_for_selected()
\t\tsm._selected_resident_idx = 1
\t\tsm._issue_token_for_selected()
\t\tvar ud := OS.get_user_data_dir()
\t\tinfo["clover_token"] = FileAccess.get_file_as_string(ud.path_join("issued_token_clover.txt")).strip_edges()
\t\tinfo["uchi_token"] = FileAccess.get_file_as_string(ud.path_join("issued_token_starter_uchi.txt")).strip_edges()
\t\tinfo["tcp_not_listening"] = not bool(k.resident_gateway.get("is_listening"))
\t\tinfo["tcp_disabled_badge_ok"] = sm._gateway_tcp_disabled()
\t\t# Find one real tree cell for shake_tree 3/day cap check
\t\tfor pv in k.tile_map.placements.values():
\t\t\tvar pd := pv as Dictionary
\t\t\tif String(pd.get("kind", "")) in ["hardwood_tree", "cedar_tree", "fruit_tree"]:
\t\t\t\tinfo["tree_cell"] = [int(pd["cx"]), int(pd["cz"])]
\t\t\t\tbreak
\telse:
\t\tinfo["clover_has_cred_after_reboot"] = k.resident_gateway.has_credential("clover")
\t\tinfo["uchi_has_cred_after_reboot"] = k.resident_gateway.has_credential("starter_uchi")
\t\t# Test daytime in_cabin auto-emerge when Hero resolves walk(destination="manager") (#2)
\t\tk.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), 10)
\t\tvar was_in_cabin: bool = k.autonomy.is_partner_in_cabin("starter_uchi")
\t\tvar dest_mgr: Dictionary = Navigation.destination(k, {"destination": "manager"}, {"ok": true, "mode": "auto"})
\t\tinfo["was_in_cabin"] = was_in_cabin
\t\tinfo["dest_mgr_from_cabin_ok"] = bool(dest_mgr.get("ok", false))
\t\tinfo["emerged_from_cabin"] = not k.autonomy.is_partner_in_cabin("starter_uchi")
\t\t# Test Dual-Resident IsleDailyBook (#17)
\t\tvar book = k.ui_root.daily_book
\t\tbook.open(k)
\t\tvar hero_cnt: int = book.records.size()
\t\tbook._cycle_scope() # -> starter_uchi
\t\tvar uchi_cnt: int = book.records.size()
\t\tbook._cycle_scope() # -> all
\t\tvar all_cnt: int = book.records.size()
\t\tinfo["book_counts"] = {"clover": hero_cnt, "starter_uchi": uchi_cnt, "all": all_cnt}
\tvar ws_deadline := Time.get_ticks_msec() + 3000
\twhile not k.resident_gateway.ws_connected and Time.get_ticks_msec() < ws_deadline:
\t\tk.resident_gateway.poll_once()
\t\tif k.resident_gateway.ws_connected:
\t\t\tbreak
\t\tOS.delay_msec(10)
\t\tawait process_frame
\tinfo["ws_connected"] = k.resident_gateway.ws_connected
\tvar f := FileAccess.open(ready_path, FileAccess.WRITE)
\tf.store_string(JSON.stringify(info))
\tf.close()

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

func _process(_delta: float) -> bool:
\tif _quitting:
\t\treturn false
\tif k != null and k.resident_gateway != null:
\t\tk.resident_gateway.poll_once()
\tif not _cmd_path.is_empty() and FileAccess.file_exists(_cmd_path):
\t\tvar cmd := FileAccess.get_file_as_string(_cmd_path).strip_edges()
\t\tif cmd.is_empty():
\t\t\treturn false
\t\tDirAccess.remove_absolute(_cmd_path)
\t\tif cmd == "at_workbench":
\t\t\tvar wb_c: Vector2i = k.tile_map.get_plaza_origin() + Vector2i(5, 2)
\t\t\tk.teleport_player_to_cell(wb_c)
\t\t\tvar ack_tmp := _ack_path + ".tmp"
\t\t\tvar wf := FileAccess.open(ack_tmp, FileAccess.WRITE)
\t\t\twf.store_string(JSON.stringify({"ok": true, "cell": [wb_c.x, wb_c.y]}))
\t\t\twf.close()
\t\t\tDirAccess.rename_absolute(ack_tmp, _ack_path)
\t\telif cmd == "enter_home":
\t\t\tvar er: Dictionary = k.enter_player_home()
\t\t\tvar ack_tmp2 := _ack_path + ".tmp"
\t\t\tvar af := FileAccess.open(ack_tmp2, FileAccess.WRITE)
\t\t\taf.store_string(JSON.stringify(er))
\t\t\taf.close()
\t\t\tDirAccess.rename_absolute(ack_tmp2, _ack_path)
\tif not _stop_path.is_empty() and FileAccess.file_exists(_stop_path):
\t\t_quitting = true
\t\tcall_deferred("_shutdown_and_quit")
\treturn false
"""
    harness_gd.write_text(harness_src, encoding="utf-8")

    ws_port = _free_port()
    tcp_port = _free_port()
    relay = _BgRelay(ws_port, tcp_port, ws_token=args.ws_token)
    relay.start()
    game_ws_url = relay.build_game_ws_url()

    p1 = None
    p2 = None
    mcp_proc = None
    log1_f = None
    log2_f = None
    open_clients: list[MaiValleyResidentClient] = []
    log1_path = tmp_dir / "godot_phase1.log"
    log2_path = tmp_dir / "godot_phase2.log"
    checks = 0
    try:
        ready1 = tmp_dir / "ready1.json"
        stop1 = tmp_dir / "stop1.flag"
        cmd1 = tmp_dir / "cmd1.txt"
        ack1 = tmp_dir / "ack1.json"
        log1_f = log1_path.open("w+", encoding="utf-8", errors="replace")
        p1 = subprocess.Popen(
            [
                godot_bin, "--headless", "--audio-driver", "Dummy", "--path", str(GODOT_DIR),
                "-s", str(harness_gd), "--",
                f"--save-root={save_dir}", f"--ready-file={ready1}", f"--stop-file={stop1}",
                f"--cmd-file={cmd1}", f"--ack-file={ack1}",
                f"--ws-url={game_ws_url}", "--phase=1",
            ],
            env=godot_env, stdout=log1_f, stderr=subprocess.STDOUT,
        )
        info1 = _wait_json(ready1, proc=p1, log_path=log1_path)
        assert info1["boot_ok"] and info1["ws_connected"], f"Phase 1 WS boot failed: {info1}"
        assert info1["pre_checkin_ids"] == ["clover", "starter_uchi"], info1
        assert info1["empty_hero_name_fallback"] == "麦麦", info1
        assert info1["readonly_blocked"] and info1["readonly_feedback"] == "只读保护", info1
        assert info1["tcp_not_listening"] and info1["tcp_disabled_badge_ok"], info1
        tok_clover = str(info1["clover_token"])
        tok_uchi = str(info1["uchi_token"])
        assert tok_clover.startswith("mvr_") and tok_uchi.startswith("mvr_"), info1
        checks += 1
        print("[PASS] 1. UI Settings pre-checkin roster, read-only guard, token fallback & outbound WebSocket connect")

        # Connect BOTH Hero & Partner concurrently over MaiValleyWsRelayHub!
        hero = MaiValleyResidentClient(port=tcp_port, timeout=10.0).connect()
        open_clients.append(hero)
        partner = MaiValleyResidentClient(port=tcp_port, timeout=10.0).connect()
        open_clients.append(partner)
        ah = hero.authenticate(tok_clover, char_id="clover")
        ap = partner.authenticate(tok_uchi, char_id="starter_uchi")
        assert ah["ok"] and int(ah["lease_ttl_ms"]) == 60000, ah
        assert ap["ok"] and int(ap["lease_ttl_ms"]) == 60000, ap
        checks += 1
        print("[PASS] 2. Concurrent dual-resident auth over single multiplexed WebSocketPeer (default TTL=60s)")

        # Check pruned ACNH keys (#16), spoiled food filtering (#12), and cabin_pending + place_partner_cabin (#6)
        h_obs = hero.observe()["isle"]
        p_obs = partner.observe()["isle"]
        for dead_key in ("shop_tier", "tailor_open", "island_stars", "terraforming_unlocked", "cafe_open"):
            assert dead_key not in h_obs and dead_key not in p_obs, f"Stale ACNH key leaked: {dead_key}"
        assert h_obs["cabin_pending"] is True, h_obs
        spoiled_slot = next(e for e in h_obs["scene"]["inventory"] if e["item"]["id"] == "spoiled_food")
        assert "eat_meal" not in spoiled_slot["actions"], spoiled_slot
        assert "map" in p_obs["scene"] and "body" not in p_obs["scene"], p_obs["scene"]
        cab_r = hero.place_partner_cabin(prefer_plaza=True, request_id="place_cab_1")
        assert cab_r["ok"] and hero.place_partner_cabin(prefer_plaza=True, request_id="place_cab_1")["replayed"], cab_r
        assert hero.observe()["isle"]["cabin_pending"] is False
        checks += 1
        print("[PASS] 3. Pruned ACNH keys, spoiled food guard, Partner 13x13 map, and Hero place_partner_cabin")

        # Symmetric Hero create_ugc_item + wear_design/clear_design + manage_pocket + craft_diy + claim_mail (#7)
        lamp_bp = {
            "default_seed": 108,
            "primitives": [
                {"kind": "cylinder", "ramp": "wood_oak", "pos": [0.0, 0.08, 0.0], "size": [0.40, 0.16, 0.40]},
                {"kind": "cylinder", "ramp": "wood_cedar", "pos": [0.0, 0.52, 0.0], "size": [0.12, 0.74, 0.12]},
                {"kind": "chamfer_box", "ramp": "fabric_cream", "pos": [0.0, 1.02, 0.0], "size": [0.48, 0.36, 0.48]},
            ],
            "declarative_lights": [
                {"pos": [0.0, 0.96, 0.0], "color": "#FFB866", "energy": 0.45, "range": 3.0}
            ],
        }
        h_ugc = hero.create_ugc_item("书桌松木台灯", "floor", [2, 2], ["light"], lamp_bp, request_id="hero_ugc_1")
        assert isinstance(h_ugc, dict) and h_ugc.get("ok") and str(h_ugc.get("item_id", "")).startswith("ugc_"), f"h_ugc={h_ugc}"
        wd_r = hero.wear_design("des_preset_0", garment_id="canvas_tee", request_id="wd_1")
        assert wd_r["ok"] and hero.observe()["isle"]["scene"]["wardrobe"]["worn_design"].get("outfit") == "des_preset_0", wd_r
        cd_r = hero.clear_design("outfit", request_id="cd_1")
        assert cd_r["ok"] and not hero.observe()["isle"]["scene"]["wardrobe"]["worn_design"].get("outfit"), cd_r

        apple_entry = next(e for e in hero.observe()["isle"]["scene"]["inventory"] if e["item"]["id"] == "fruit_apple")
        lk_r = hero.manage_pocket("lock", slot=apple_entry["slot"], request_id="mp_lock_1")
        assert lk_r["ok"] and lk_r["locked"] is True, lk_r
        unlk_r = hero.manage_pocket("unlock", slot=apple_entry["slot"], request_id="mp_unlk_1")
        assert (
            (unlk_r.get("ok") is False and unlk_r.get("reason") == "player_only_unlock")
            or (unlk_r.get("ok") is True and unlk_r.get("locked") is False)
        ), unlk_r
        sp_r = hero.manage_pocket("split", slot=apple_entry["slot"], qty=1, request_id="mp_split_1")
        assert sp_r["ok"], sp_r

        recipes = hero.observe()["isle"]["known_recipes"]
        rod_rec = "diy_flimsy_rod" if "diy_flimsy_rod" in recipes else recipes[0]
        far_diy = hero.craft_diy(rod_rec, qty=1, request_id="diy_far")
        assert (not far_diy["ok"]) and far_diy["reason"] == "station_not_nearby", far_diy
        ack1.unlink(missing_ok=True)
        _atomic_write_text(cmd1, "at_workbench")
        assert _wait_json(ack1, proc=p1, log_path=log1_path).get("ok")
        ack1.unlink(missing_ok=True)
        diy_r = hero.craft_diy(rod_rec, qty=1, request_id="diy_1")
        assert diy_r["ok"], diy_r
        mail_r = hero.claim_mail(request_id="mail_1")
        assert mail_r["ok"], mail_r

        # Enter home via harness command and test store_item deposit + withdraw (#7)
        _atomic_write_text(cmd1, "enter_home")
        enter_ack = _wait_json(ack1, proc=p1, log_path=log1_path)
        assert enter_ack.get("ok"), enter_ack
        lantern_entry = next(e for e in hero.observe()["isle"]["scene"]["inventory"] if e["item"]["id"] == "camp_lantern")
        dep_r = hero.store_item("deposit", lantern_entry["slot"], request_id="store_dep_1")
        assert dep_r["ok"], dep_r
        wdr_r = hero.store_item("withdraw", 0, qty=1, request_id="store_wdr_1")
        assert wdr_r["ok"], wdr_r
        checks += 1
        print("[PASS] 4. Symmetric Hero create_ugc_item, wear/clear_design, manage_pocket, craft_diy, claim_mail & store_item")

        # Partner rules: shake_tree 3/day cap, doorway block guard on place_item, invalid walk guard (#5)
        # Lease acquisition is side-effect-free (Phase 3A), so stop any in-flight post-checkin arrival walk first.
        stop_r = partner.action_submit("stop", {}, request_id="p_stop_pre_shake")
        assert stop_r["ok"], stop_r
        tx, tz = info1["tree_cell"]
        for i in range(3):
            sr = partner.action_submit("shake_tree", {"cx": tx, "cz": tz}, request_id=f"sh_{i}")
            assert sr["ok"] and sr["remaining_shakes"] == 2 - i, sr
        sr_cap = partner.action_submit("shake_tree", {"cx": tx, "cz": tz}, request_id="sh_over")
        assert (not sr_cap["ok"]) and sr_cap["reason"] == "tree_shake_exhausted", sr_cap

        p_after = partner.observe()["isle"]
        porch_x, porch_z = p_after["scene"]["map"]["landmarks"]["partner_cabin"]
        blk_door = partner.place_item("furn_wooden_chair", porch_x, porch_z, request_id="blk_porch")
        assert (not blk_door["ok"]) and blk_door["reason"] == "blocks_doorway", blk_door
        bad_walk = partner.walk_to_cell(0, 0, request_id="bad_walk_sea")
        assert (not bad_walk["ok"]) and bad_walk["reason"] == "invalid_target_cell", bad_walk
        fish_r = partner.fish(request_id="p_fish_1")
        assert (not fish_r["ok"]) and fish_r["reason"] == "use_cast_line", fish_r
        checks += 1
        print("[PASS] 5. Partner shake_tree 3/day cap, cabin porch doorway protection, walk validation & legacy fish -> use_cast_line guard")

        hero.release()
        partner.release()
        hero.close()
        partner.close()

        # Test MAIVALLEY_RESIDENT=both single-process dual-resident MCP server over WS relay (#18)
        mcp_env = _isolated_env(
            tmp_dir,
            {
                "MAIVALLEY_PORT": str(tcp_port),
                "MAIVALLEY_RESIDENT": "both",
                "MAIVALLEY_TOKEN_CLOVER": tok_clover,
                "MAIVALLEY_TOKEN_STARTER_UCHI": tok_uchi,
            },
        )
        mcp_proc = subprocess.Popen(
            [sys.executable, "-B", str(VALLEY_DIR / "tools" / "mai_valley_mcp.py")],
            env=mcp_env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf-8",
        )
        assert mcp_proc.stdin is not None and mcp_proc.stdout is not None
        mcp_proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-11-25"}}) + "\n")
        mcp_proc.stdin.flush()
        init_res = json.loads(_read_mcp_line(mcp_proc))
        assert init_res["id"] == 1 and "result" in init_res
        mcp_proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "observe", "arguments": {"resident": "clover"}}}) + "\n")
        mcp_proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "observe", "arguments": {"resident": "starter_uchi"}}}) + "\n")
        mcp_proc.stdin.flush()
        obs_c = json.loads(json.loads(_read_mcp_line(mcp_proc))["result"]["content"][0]["text"])
        obs_u = json.loads(json.loads(_read_mcp_line(mcp_proc))["result"]["content"][0]["text"])
        assert obs_c["ok"] and obs_c["char_id"] == "clover" and obs_c["role"] == "hero", obs_c
        assert obs_u["ok"] and obs_u["char_id"] == "starter_uchi" and obs_u["role"] == "manager", obs_u
        mcp_proc.stdin.close()
        assert mcp_proc.wait(timeout=6) == 0
        mcp_proc = None
        checks += 1
        print("[PASS] 6. Single-process dual-resident MCP (`MAIVALLEY_RESIDENT=both`) verified over WebSocket relay")

        # Shut down Phase 1 and enforce rc == 0 + zero Godot errors in log!
        stop1.write_text("stop", encoding="utf-8")
        rc1 = p1.wait(timeout=15)
        p1 = None
        log1_f.flush()
        log1_f.close()
        log1_f = None
        _assert_clean_godot_log("Phase 1 Godot", rc1, log1_path)

        ready2 = tmp_dir / "ready2.json"
        stop2 = tmp_dir / "stop2.flag"
        log2_f = log2_path.open("w+", encoding="utf-8", errors="replace")
        p2 = subprocess.Popen(
            [
                godot_bin, "--headless", "--audio-driver", "Dummy", "--path", str(GODOT_DIR),
                "-s", str(harness_gd), "--",
                f"--save-root={save_dir}", f"--ready-file={ready2}", f"--stop-file={stop2}",
                f"--ws-url={game_ws_url}", "--phase=2",
            ],
            env=godot_env, stdout=log2_f, stderr=subprocess.STDOUT,
        )
        info2 = _wait_json(ready2, proc=p2, log_path=log2_path)
        assert info2["boot_ok"] and info2["ws_connected"], info2
        assert info2["clover_has_cred_after_reboot"] and info2["uchi_has_cred_after_reboot"], f"UI tokens lost on reboot: {info2}"
        assert info2["was_in_cabin"] and info2["dest_mgr_from_cabin_ok"] and info2["emerged_from_cabin"], info2
        bc = info2["book_counts"]
        assert bc["clover"] > 0 and bc["starter_uchi"] > 0 and bc["all"] >= max(bc["clover"], bc["starter_uchi"]), bc

        # Actually authenticate over WS relay after reboot using the Phase-1 UI-issued tokens!
        h2 = MaiValleyResidentClient(port=tcp_port, timeout=10.0).connect()
        open_clients.append(h2)
        u2 = MaiValleyResidentClient(port=tcp_port, timeout=10.0).connect()
        open_clients.append(u2)
        assert h2.authenticate(tok_clover, char_id="clover")["ok"]
        assert u2.authenticate(tok_uchi, char_id="starter_uchi")["ok"]
        h2.release()
        u2.release()
        h2.close()
        u2.close()
        checks += 1
        print(f"[PASS] 7. Post-reboot UI token survival, daytime in_cabin auto-emerge & Dual-Resident DailyBook {bc}")

        stop2.write_text("stop", encoding="utf-8")
        rc2 = p2.wait(timeout=15)
        p2 = None
        log2_f.flush()
        log2_f.close()
        log2_f = None
        _assert_clean_godot_log("Phase 2 Godot", rc2, log2_path)

        print(f"\n=== VERIFY AGENT OVERHAUL E2E: {checks}/{checks} PASS ===")
        return 0
    finally:
        for cli in open_clients:
            try:
                cli.close()
            except Exception:
                pass
        _terminate_proc(mcp_proc)
        for p, lf, lp in ((p1, log1_f, log1_path), (p2, log2_f, log2_path)):
            _terminate_proc(p)
            if lf is not None:
                try:
                    lf.flush()
                    lf.close()
                except Exception:
                    pass
            if p is not None and lp.is_file():
                tail = _read_log_tail(lp, 4000)
                if any(m in tail for m in GODOT_ERROR_MARKERS):
                    print(f"GODOT LOG TAIL ({lp.name}):\n{tail}")
        relay.stop()
        shutil.rmtree(tmp_dir, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
