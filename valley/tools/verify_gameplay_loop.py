#!/usr/bin/env python3
"""Mai Valley · Stage 3 End-to-End Cross-Process Gameplay Loop & Persistence Verification.

Launches real isolated headless Godot processes (isolated HOME/user:// + dedicated
persistent world slot) across 3 full process restarts and verifies:
  a) Startup 1:1 realtime clock & deterministic weather model aligned with real UTC time.
  b) Right-click context menu action command + Shift+RMB queue append on starter resident.
  c) Fishing catch -> backpack storage + Fish Encyclopedia discovery persisted across restart.
  d) Market Shop buy, reorder, sell (and wind-chime coin deductions/credits) persisted across restart.
  e) Consumer owned-decor placement & `收回` (store) preserving exact original `item_id` across restarts.
  f) Camera & Decor pure visual lighting preview exit/restart NEVER pollutes `solar_hour`,
     `last_time_preset`, or disk save.
  g) Independent Resident Gateway authentication, private chat persistence, and monotonic
     event cursor continuity across process restarts (real loopback TCP `MaiValleyResidentClient`).
"""

from __future__ import annotations

import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Dict, Iterator, List, Tuple

ROOT = Path(__file__).resolve().parent.parent
GODOT_DIR = ROOT / "godot"
GODOT_BIN = Path(
    os.environ.get("GODOT_BIN")
    or shutil.which("godot")
    or shutil.which("godot4")
    or (
        "/Applications/Godot.app/Contents/MacOS/Godot"
        if Path("/Applications/Godot.app/Contents/MacOS/Godot").is_file()
        else "godot"
    )
)
sys.path.insert(0, str(ROOT / "tools"))

from mai_valley_resident_sdk import MaiValleyResidentClient  # noqa: E402


HARNESS_GD = r'''extends SceneTree

const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const STARTER_ISLAND := "res://starter_world/01_starter_island.json"
const STARTER_COTTAGE := "res://starter_world/02_starter_cottage.json"

var game = null
var ctrl_server: TCPServer = null
var ctrl_clients: Array[Dictionary] = []
var slot_name: String = "e2e_gameplay_loop"
var resident_port: int = 0


func _initialize() -> void:
	call_deferred("_boot")


func _frames(n: int = 4) -> void:
	for _i in range(n):
		await process_frame


func _count_live_nodes_for_item(item_id: String) -> int:
	var cnt := 0
	for rec in game.scene_loader.spawned_records:
		var d: Dictionary = rec.get("data", {})
		if String(d.get("item_id", "")) == item_id:
			cnt += 1
	return cnt


func _boot() -> void:
	root.size = Vector2i(1320, 828)
	var ctrl_port := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--resident-port="):
			resident_port = int(arg.substr("--resident-port=".length()))
		elif arg.begins_with("--ctrl-port="):
			ctrl_port = int(arg.substr("--ctrl-port=".length()))
		elif arg.begins_with("--world-slot="):
			slot_name = arg.substr("--world-slot=".length())

	game = load("res://scenes/main.tscn").instantiate()
	game.startup_world_slot_override = slot_name
	root.add_child(game)
	await _frames(8)
	await physics_frame
	await physics_frame
	game.autonomy_director.set_enabled(false)

	var rt: ValleyGameplayRuntime = game.gameplay_runtime
	if resident_port > 0 and rt != null and rt.gateway != null:
		rt.gateway.start_listening(resident_port)

	ctrl_server = TCPServer.new()
	ctrl_server.listen(ctrl_port, "127.0.0.1")
	var bound_ctrl := ctrl_server.get_local_port()

	var ready_info := {
		"ctrl_port": bound_ctrl,
		"resident_port": rt.gateway.active_port if (rt != null and rt.gateway != null) else 0,
		"user_dir": ProjectSettings.globalize_path("user://"),
		"save_path": ProjectSettings.globalize_path(game.world_session.store.get_save_path()) if game.world_session.store != null else "",
		"scene_path": game.scene_loader.current_scene_path,
		"world_mode": String(game.world_session.world_mode),
		"world_epoch": int(game.world_session.world_epoch),
		"director_is_listening": bool(game.rpc_daemon.is_listening),
	}
	print("LOOP_HARNESS_READY " + JSON.stringify(ready_info))
	_pump_loop()


func _pump_loop() -> void:
	while true:
		_poll_ctrl()
		await process_frame


func _poll_ctrl() -> void:
	if ctrl_server == null:
		return
	while ctrl_server.is_connection_available():
		var p: StreamPeerTCP = ctrl_server.take_connection()
		if p != null:
			p.set_no_delay(true)
			ctrl_clients.append({"peer": p, "buf": PackedByteArray()})
	var dead: Array[int] = []
	for i in range(ctrl_clients.size()):
		var cd: Dictionary = ctrl_clients[i]
		var p: StreamPeerTCP = cd["peer"]
		p.poll()
		var st := p.get_status()
		if st == StreamPeerTCP.STATUS_NONE or st == StreamPeerTCP.STATUS_ERROR:
			dead.append(i)
			continue
		if st != StreamPeerTCP.STATUS_CONNECTED:
			continue
		var avail := p.get_available_bytes()
		if avail > 0:
			var r := p.get_partial_data(avail)
			if int(r[0]) == OK:
				var buf: PackedByteArray = cd["buf"]
				buf.append_array(r[1])
				while true:
					var nl := buf.find(10)
					if nl < 0:
						break
					var line := buf.slice(0, nl).get_string_from_utf8().strip_edges()
					buf = buf.slice(nl + 1)
					if not line.is_empty():
						var req: Variant = JSON.parse_string(line)
						var resp := await _handle_ctrl(req if req is Dictionary else {})
						p.put_data((JSON.stringify(resp) + "\n").to_utf8_buffer())
				cd["buf"] = buf
	for di in range(dead.size() - 1, -1, -1):
		ctrl_clients.remove_at(dead[di])


func _handle_ctrl(req: Dictionary) -> Dictionary:
	var op := String(req.get("op", ""))
	var rt: ValleyGameplayRuntime = game.gameplay_runtime
	var ci: ValleyCommandInput = game.command_input
	var hud: ValleyPocketHud = game.pocket_hud
	var ws = game.world_session
	var loader: ValleySceneLoader = game.scene_loader
	var wb: SummerhouseWorkbench = game.workbench

	match op:
		"inspect_clock_weather":
			var snap: Dictionary = rt.last_clock_snapshot
			var sample: Dictionary = rt.last_weather_sample
			var day_key: int = int(snap.get("civil_day_key", 0))
			var sec_of_day: int = int(snap.get("second_of_day", 0))
			var month: int = int(snap.get("month", 1))
			var hemi: String = String(ws.settings.get("hemisphere", "north"))
			var recomputed: Dictionary = rt.weather_model.weather_at(day_key, sec_of_day, hemi, int(ws.world_seed), month)
			return {
				"ok": true,
				"realtime_clock_enabled": bool(ws.realtime_clock_enabled),
				"deterministic_model_enabled": bool(game.nature.deterministic_model_enabled),
				"world_mode": String(ws.world_mode),
				"solar_hour": float(game.solar_hour),
				"ws_solar_hour": float(ws.solar_hour),
				"time_preset": int(game.time_preset),
				"last_time_preset": int(loader.last_time_preset),
				"preview_active": bool(game.is_visual_light_preview_active()),
				"effective_render_hour": float(game.get_effective_render_hour()),
				"clock_snapshot": snap,
				"utc_high_water": int(ws.world_clock.utc_high_water),
				"timezone_offset_sec": int(ws.world_clock.timezone_offset_sec),
				"weather_sample": sample,
				"weather_recomputed": recomputed,
				"world_epoch": int(ws.world_epoch),
			}

		"test_rmb_and_shift_queue":
			var clover: ValleyResidentActor = loader.resident_actors[0] if not loader.resident_actors.is_empty() else null
			if clover == null:
				return {"ok": false, "reason": "no_clover"}
			game.select_command_resident(clover)
			game.ensure_nav_graph_baked_now()
			var p1: Vector2 = game._world_to_screen(Vector3(1.2, 0.0, 2.2))
			var opened_ctx: bool = ci.trigger_right_click_at(p1, false)
			await _frames(2)
			var ctx_open: bool = ci.context_menu.is_open()
			var ctx_labels: Array[String] = []
			for lb in ci.context_menu.get_action_labels():
				ctx_labels.append(String(lb))
			ci.context_menu.close_menu()

			game.autonomy_director.execute_player_command(clover.char_id, {"verb": "walk", "target_pos": [0.5, 0.0, 2.5]}, "replace", "player")
			var p2: Vector2 = game._world_to_screen(Vector3(1.8, 0.0, 2.8))
			var shift_ok: bool = ci.trigger_right_click_at(p2, true)
			await _frames(2)
			var q_len: int = rt.get_resident_queue_length(clover.char_id)
			game.autonomy_director.execute_player_command(clover.char_id, {"verb": "stop"}, "replace", "player")
			return {
				"ok": true,
				"opened_ctx": opened_ctx,
				"ctx_open": ctx_open,
				"ctx_labels": ctx_labels,
				"shift_ok": shift_ok,
				"queue_len": q_len,
			}

		"do_fishing_catch":
			var cast_r: Dictionary = rt.fishing.start_cast({
				"actor_id": "clover",
				"water_cell": Vector2i(0, 0),
				"shore_pos": Vector3(0.0, 0.0, 2.0),
				"already_at_shore": true,
				"controller": "player",
				"wait_sec": 0.25,
				"nibble_sec": 0.2,
				"nibbles_target": 1,
				"scene_path": loader.current_scene_path,
			}, null, ws.item_ledger)
			if not bool(cast_r.get("ok", false)):
				return {"ok": false, "reason": "start_cast_failed", "raw": cast_r}
			var saw_bite := false
			for _s in range(30):
				var evs: Array[Dictionary] = rt.fishing.tick(0.1, rt.encyclopedia, ws.item_ledger, int(Time.get_unix_time_from_system()))
				for fev in evs:
					rt._handle_fishing_event(fev)
					if String(fev.get("event", "")) == "bite_started":
						saw_bite = true
				if saw_bite:
					break
			var hooked: bool = ci.try_reel_active_fishing() if saw_bite else false
			var saw_catch := false
			var caught_item_id := ""
			var caught_species := ""
			for _s2 in range(30):
				var evs2: Array[Dictionary] = rt.fishing.tick(0.1, rt.encyclopedia, ws.item_ledger, int(Time.get_unix_time_from_system()))
				for fev2 in evs2:
					rt._handle_fishing_event(fev2)
					if String(fev2.get("event", "")) in ["landed", "caught"]:
						saw_catch = true
						var f_d: Dictionary = fev2.get("fish", {}) if fev2.get("fish") is Dictionary else {}
						caught_species = String(fev2.get("species_id", f_d.get("species_id", "")))
						caught_item_id = String(fev2.get("item_id", f_d.get("item_id", "")))
				if saw_catch:
					break
			await _frames(2)
			var card_vis: bool = ci.catch_card.visible
			var card_meta: String = String(ci._catch_meta_lbl.text)
			ci._confirm_catch_to_bag()
			await _frames(2)
			# Resolve fish item_id from ledger if event didn't carry it directly
			if caught_item_id.is_empty():
				for iid in ws.item_ledger.items.keys():
					var it: Dictionary = ws.item_ledger.items[iid]
					if String(it.get("kind", "")) == "fish":
						caught_item_id = String(iid)
						if caught_species.is_empty():
							caught_species = String((it.get("state", {}) as Dictionary).get("species_id", ""))
						break
			var fish_item: Dictionary = ws.item_ledger.get_item(caught_item_id) if not caught_item_id.is_empty() else {}
			var enc_stats: Dictionary = rt.encyclopedia.get_completion_stats(rt.fish_generator.get_species_count())
			return {
				"ok": saw_bite and hooked and saw_catch and not fish_item.is_empty(),
				"saw_bite": saw_bite,
				"hooked": hooked,
				"saw_catch": saw_catch,
				"card_visible": card_vis,
				"card_meta": card_meta,
				"fish_item_id": caught_item_id,
				"species_id": caught_species,
				"fish_location": fish_item.get("location", {}),
				"encyclopedia_stats": enc_stats,
			}

		"do_shop_roundtrip":
			hud.open_modal("shop")
			await _frames(3)
			var day_s: int = int(ws.world_clock.day_serial)
			var season_s: String = String(rt.last_weather_sample.get("season", "summer"))
			var stock: Array[Dictionary] = rt.shop_catalog.get_daily_stock(day_s, season_s, int(ws.world_seed))
			if stock.is_empty():
				hud.open_modal("")
				return {"ok": false, "reason": "empty_stock"}
			var pick: Dictionary = stock[0]
			var def_id: String = String(pick.get("definition_id", pick.get("id", "")))
			var bal0: int = rt.economy.get_balance("player")
			var buy1: Dictionary = hud.shop_modal.buy_item(def_id, "player")
			var bal1: int = rt.economy.get_balance("player")
			var reord: Dictionary = hud.shop_modal.reorder_item(def_id, "player")
			var bal2: int = rt.economy.get_balance("player")
			var id1: String = String((buy1.get("item", {}) as Dictionary).get("item_id", ""))
			var id2: String = String((reord.get("item", {}) as Dictionary).get("item_id", ""))
			var sell1: Dictionary = hud.shop_modal.sell_item(id1, true, "player")
			var bal3: int = rt.economy.get_balance("player")
			hud.open_modal("")
			await _frames(2)
			return {
				"ok": bool(buy1.get("ok", false)) and bool(reord.get("ok", false)) and bool(sell1.get("ok", false)),
				"def_id": def_id,
				"bal0": bal0,
				"bal1": bal1,
				"bal2": bal2,
				"bal3": bal3,
				"sold_item_id": id1,
				"kept_item_id": id2,
				"sold_exists": not ws.item_ledger.get_item(id1).is_empty(),
				"kept_exists": not ws.item_ledger.get_item(id2).is_empty(),
			}

		"place_owned_decor_in_cottage":
			var chair_id := String(req.get("item_id", "item_e2e_decor_chair_01"))
			var sw_ok: bool = game.load_scene_by_path(STARTER_COTTAGE)
			await _frames(6)
			await physics_frame
			var cr: Dictionary = ws.item_ledger.create_item({
				"item_id": chair_id,
				"kind": "furniture",
				"title": "实木椅",
				"block_id": "in_chair_wood",
				"variant": "sage",
				"owner_scope": "private",
				"owner_id": "player",
				"location": {"kind": "storage", "owner_id": "player"},
			})
			if not bool(cr.get("ok", false)):
				return {"ok": false, "reason": "create_chair_failed", "raw": cr}
			game.call("_sync_workbench_formal_decor_contract")
			wb.set_workbench_open(true)
			await _frames(3)
			wb.refresh_formal_shelf()
			var sel_ok: bool = wb.formal_select_shelf_item(chair_id)
			var pl_res: Dictionary = wb.formal_place_selected_at(Vector3(0.5, 0.0, -0.5), 0.0, false)
			await _frames(3)
			await physics_frame
			var rot_res: Dictionary = wb.formal_rotate_selected(45.0)
			await _frames(2)
			wb.set_workbench_open(false)
			await _frames(2)
			var it: Dictionary = ws.item_ledger.get_item(chair_id)
			return {
				"ok": sw_ok and sel_ok and bool(pl_res.get("ok", false)) and bool(rot_res.get("ok", false)),
				"formal_decor_mode": bool(wb.is_formal_decor_mode),
				"item_id": chair_id,
				"location": it.get("location", {}),
				"live_nodes": _count_live_nodes_for_item(chair_id),
				"ledger_valid": bool(ItemLedger.validate_items_dict(ws.item_ledger.items).get("ok", false)),
			}

		"store_owned_decor_in_cottage":
			var chair_id := String(req.get("item_id", "item_e2e_decor_chair_01"))
			var before_it: Dictionary = ws.item_ledger.get_item(chair_id)
			var before_nodes: int = _count_live_nodes_for_item(chair_id)
			game.call("_sync_workbench_formal_decor_contract")
			wb.set_workbench_open(true)
			await _frames(3)
			var sel_res: Dictionary = wb.formal_select_placed_item(chair_id)
			var store_res: Dictionary = wb.formal_store_selected()
			await _frames(3)
			wb.set_workbench_open(false)
			await _frames(2)
			var after_it: Dictionary = ws.item_ledger.get_item(chair_id)
			return {
				"ok": bool(sel_res.get("ok", false)) and bool(store_res.get("ok", false)),
				"before_location": before_it.get("location", {}),
				"before_nodes": before_nodes,
				"after_item_id": String(after_it.get("item_id", "")),
				"after_location": after_it.get("location", {}),
				"after_nodes": _count_live_nodes_for_item(chair_id),
				"ledger_valid": bool(ItemLedger.validate_items_dict(ws.item_ledger.items).get("ok", false)),
			}

		"issue_gateway_token":
			var cid := String(req.get("char_id", "clover"))
			var tok := String(req.get("token", ""))
			return rt.gateway.issue_credential(cid, tok)

		"push_player_chat":
			var cid := String(req.get("char_id", "clover"))
			var text := String(req.get("text", ""))
			return rt.push_player_private_chat(cid, text)

		"save_world":
			var sr: Dictionary = game.save_world()
			var sp: String = ws.store.get_save_path()
			return {
				"ok": bool(sr.get("ok", false)),
				"sha256": FileAccess.get_sha256(sp),
				"save_path": ProjectSettings.globalize_path(sp),
			}

		"test_lighting_preview_isolation":
			var sp: String = ws.store.get_save_path()
			var sha_before: String = FileAccess.get_sha256(sp)
			var solar_before: float = float(game.solar_hour)
			var ws_solar_before: float = float(ws.solar_hour)
			var preset_before: int = int(game.time_preset)
			var loader_preset_before: int = int(loader.last_time_preset)

			# Camera preview -> night
			hud.set_camera_mode(true)
			await _frames(2)
			game.set_visual_light_preview("night")
			game.apply_visual_render_hour(21.5)
			await _frames(2)
			var cam_active: bool = bool(game.is_visual_light_preview_active())
			var cam_render_h: float = float(game.get_effective_render_hour())
			var solar_diff_cam: float = absf(float(game.solar_hour) - solar_before)
			var ws_diff_cam: float = absf(float(ws.solar_hour) - ws_solar_before)
			var cam_untouched: bool = (
				(solar_diff_cam < 0.01 or solar_diff_cam > 23.9)
				and (ws_diff_cam < 0.01 or ws_diff_cam > 23.9)
				and int(game.time_preset) == preset_before
				and int(loader.last_time_preset) == loader_preset_before
				and FileAccess.get_sha256(sp) == sha_before
			)
			hud.set_camera_mode(false)
			await _frames(2)
			var cam_cleared: bool = not bool(game.is_visual_light_preview_active())

			# Formal decor workbench preview -> dawn (6.5h)
			game.call("_sync_workbench_formal_decor_contract")
			wb.set_workbench_open(true)
			await _frames(2)
			game.set_visual_light_preview("dawn")
			await _frames(2)
			var wb_active: bool = bool(game.is_visual_light_preview_active())
			var wb_render_h: float = float(game.get_effective_render_hour())
			var solar_diff_wb: float = absf(float(game.solar_hour) - solar_before)
			var ws_diff_wb: float = absf(float(ws.solar_hour) - ws_solar_before)
			var wb_untouched: bool = (
				(solar_diff_wb < 0.01 or solar_diff_wb > 23.9)
				and (ws_diff_wb < 0.01 or ws_diff_wb > 23.9)
				and int(game.time_preset) == preset_before
				and int(loader.last_time_preset) == loader_preset_before
				and FileAccess.get_sha256(sp) == sha_before
			)
			wb.set_workbench_open(false)
			await _frames(2)
			var wb_cleared: bool = not bool(game.is_visual_light_preview_active())
			var sha_after: String = FileAccess.get_sha256(sp)

			return {
				"ok": cam_active and cam_untouched and cam_cleared and wb_active and wb_untouched and wb_cleared and sha_after == sha_before,
				"cam_render_h": cam_render_h,
				"wb_render_h": wb_render_h,
				"solar_before": solar_before,
				"preset_before": preset_before,
				"loader_preset_before": loader_preset_before,
				"sha_same": sha_after == sha_before,
			}

		"inspect_persisted_state":
			var fish_id := String(req.get("fish_item_id", ""))
			var sold_id := String(req.get("sold_item_id", ""))
			var kept_id := String(req.get("kept_item_id", ""))
			var chair_id := String(req.get("chair_item_id", ""))
			var def_id := String(req.get("shop_def_id", ""))
			var fish_it: Dictionary = ws.item_ledger.get_item(fish_id) if not fish_id.is_empty() else {}
			var chair_it: Dictionary = ws.item_ledger.get_item(chair_id) if not chair_id.is_empty() else {}
			var enc_stats: Dictionary = rt.encyclopedia.get_completion_stats(rt.fish_generator.get_species_count())
			var chat_hist: Array[Dictionary] = rt.private_chat.get_history("clover", 30)
			return {
				"ok": true,
				"scene_path": loader.current_scene_path,
				"world_mode": String(ws.world_mode),
				"world_epoch": int(ws.world_epoch),
				"preview_active": bool(game.is_visual_light_preview_active()),
				"solar_hour": float(game.solar_hour),
				"ws_solar_hour": float(ws.solar_hour),
				"time_preset": int(game.time_preset),
				"last_time_preset": int(loader.last_time_preset),
				"player_coins": int(rt.economy.get_balance("player")),
				"shop_reorder_unlocked": bool(rt.shop_catalog.is_reorder_unlocked(def_id, "player")) if not def_id.is_empty() else false,
				"sold_exists": not ws.item_ledger.get_item(sold_id).is_empty() if not sold_id.is_empty() else false,
				"kept_exists": not ws.item_ledger.get_item(kept_id).is_empty() if not kept_id.is_empty() else false,
				"fish_exists": not fish_it.is_empty(),
				"fish_location": fish_it.get("location", {}),
				"encyclopedia_stats": enc_stats,
				"chair_exists": not chair_it.is_empty(),
				"chair_item_id": String(chair_it.get("item_id", "")),
				"chair_location": chair_it.get("location", {}),
				"chair_live_nodes": _count_live_nodes_for_item(chair_id) if not chair_id.is_empty() else 0,
				"chat_history": chat_hist,
				"latest_event_cursor": int(rt.events.get_latest_cursor("clover")),
				"ledger_valid": bool(ItemLedger.validate_items_dict(ws.item_ledger.items).get("ok", false)),
			}

		"quit":
			call_deferred("quit", 0)
			return {"ok": true}

	return {"ok": false, "reason": "unknown_op:" + op}
'''


def _pick_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _ctrl_call(ctrl_sock: socket.socket, payload: Dict[str, Any]) -> Dict[str, Any]:
    ctrl_sock.sendall((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))
    buf = bytearray()
    while True:
        nl = buf.find(b"\n")
        if nl != -1:
            return json.loads(bytes(buf[:nl]).decode("utf-8"))
        chunk = ctrl_sock.recv(65536)
        if not chunk:
            raise ConnectionError("Gameplay loop harness control socket closed")
        buf.extend(chunk)


@contextmanager
def launch_harness(
    harness_path: Path,
    env: Dict[str, str],
    slot: str,
    *,
    with_resident_port: bool = True,
) -> Iterator[Tuple[Dict[str, Any], socket.socket]]:
    ctrl_port = _pick_free_port()
    resident_port = _pick_free_port() if with_resident_port else 0
    cmd = [
        str(GODOT_BIN),
        "--headless",
        "--audio-driver",
        "Dummy",
        "--fixed-fps",
        "30",
        "--path",
        str(GODOT_DIR),
        "--script",
        str(harness_path),
        "--",
        f"--ctrl-port={ctrl_port}",
        f"--world-slot={slot}",
    ]
    if resident_port > 0:
        cmd.append(f"--resident-port={resident_port}")

    proc = subprocess.Popen(
        cmd,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    ready: Dict[str, Any] = {}
    logs: List[str] = []
    assert proc.stdout is not None
    deadline = time.monotonic() + 30.0
    while time.monotonic() < deadline:
        line = proc.stdout.readline()
        if not line:
            if proc.poll() is not None:
                break
            time.sleep(0.05)
            continue
        logs.append(line.rstrip())
        if line.startswith("LOOP_HARNESS_READY "):
            ready = json.loads(line[len("LOOP_HARNESS_READY ") :])
            break

    if not ready:
        proc.kill()
        raise RuntimeError("Godot gameplay harness failed to start:\n" + "\n".join(logs[-40:]))

    ctrl_sock = socket.create_connection(("127.0.0.1", int(ready["ctrl_port"])), timeout=15.0)
    ctrl_sock.settimeout(15.0)
    try:
        yield ready, ctrl_sock
    finally:
        try:
            _ctrl_call(ctrl_sock, {"op": "quit"})
        except Exception:
            pass
        try:
            ctrl_sock.close()
        except Exception:
            pass
        try:
            rem_out, _ = proc.communicate(timeout=10)
            if rem_out:
                logs.extend(rem_out.splitlines())
        except subprocess.TimeoutExpired:
            proc.kill()
            rem_out, _ = proc.communicate(timeout=5)
            if rem_out:
                logs.extend(rem_out.splitlines())
        bad_lines: List[str] = []
        for idx, ln in enumerate(logs):
            if "SCRIPT ERROR:" in ln:
                bad_lines.append(ln)
            elif "ERROR:" in ln:
                nxt = logs[idx + 1] if idx + 1 < len(logs) else ""
                if 'Parameter "material" is null.' in ln and "material_get_instance_shader_parameters" in nxt:
                    continue
                bad_lines.append(ln)
        if bad_lines:
            raise AssertionError("Godot process emitted errors:\n" + "\n".join(bad_lines[-20:]))


def run_suite() -> Tuple[int, int]:
    checks = 0
    failures = 0

    def check(cond: bool, label: str) -> None:
        nonlocal checks, failures
        checks += 1
        if cond:
            print(f"PASS {label}")
        else:
            failures += 1
            print(f"FAIL {label}")

    slot = "e2e_gameplay_loop"
    chair_item_id = "item_e2e_decor_chair_01"
    clover_token = "mvr_e2e_gameplay_clover_tok_001"

    with tempfile.TemporaryDirectory(prefix="mai_valley_gameplay_loop_") as tmp_dir:
        tmp_path = Path(tmp_dir)
        harness_path = tmp_path / "gameplay_loop_harness.gd"
        harness_path.write_text(HARNESS_GD, encoding="utf-8")

        env = dict(os.environ)
        env.pop("MAI_VALLEY_RPC_PORT", None)
        env.pop("MAI_VALLEY_DIRECTOR_RPC", None)
        env["HOME"] = str(tmp_path / "home")
        env["XDG_DATA_HOME"] = str(tmp_path / "xdg_data")
        env["XDG_CONFIG_HOME"] = str(tmp_path / "xdg_config")
        env["XDG_CACHE_HOME"] = str(tmp_path / "xdg_cache")
        env["APPDATA"] = str(tmp_path / "appdata")
        env["LOCALAPPDATA"] = str(tmp_path / "localappdata")

        # Shared state across Process 1 -> Process 2 -> Process 3
        fish_item_id = ""
        shop_def_id = ""
        sold_item_id = ""
        kept_item_id = ""
        expected_coins = 0
        epoch_p1 = 0
        cursor_p1 = 0
        cursor_p2 = 0
        loader_preset_p1 = 0

        # =====================================================================
        # PROCESS 1: Fresh formal boot -> live gameplay loop -> save -> lighting preview isolation
        # =====================================================================
        with launch_harness(harness_path, env, slot, with_resident_port=True) as (ready1, ctrl1):
            check(
                str(tmp_path.resolve()) in str(Path(ready1["user_dir"]).resolve()),
                f"Process 1 uses strictly isolated user:// ({ready1['user_dir']})",
            )
            check(
                ready1["world_mode"] == "formal" and ready1["director_is_listening"] is False,
                "Process 1 starts in formal consumer mode without dev Director RPC port",
            )

            # (a) Real UTC clock & deterministic weather alignment
            now_utc = int(time.time())
            cw = _ctrl_call(ctrl1, {"op": "inspect_clock_weather"})
            snap = cw["clock_snapshot"]
            tz_off = int(cw.get("timezone_offset_sec", 0))
            expected_local_hour = ((now_utc + tz_off) % 86400) / 3600.0
            actual_solar = float(cw["ws_solar_hour"])
            hour_diff = min(abs(actual_solar - expected_local_hour), 24.0 - abs(actual_solar - expected_local_hour))
            check(
                cw["realtime_clock_enabled"] is True and cw["deterministic_model_enabled"] is True,
                "(a) realtime 1:1 clock & deterministic weather enabled on formal start",
            )
            check(
                abs(int(cw["utc_high_water"]) - now_utc) <= 15
                and abs(int(snap.get("utc_sec", 0)) - now_utc) <= 15
                and hour_diff <= 0.15
                and int(snap.get("day_serial", 0)) >= 1,
                f"(a) world clock matches real UTC time (utc_hw={cw['utc_high_water']}, solar={actual_solar:.2f}, expected={expected_local_hour:.2f}, day={snap.get('day_serial')})",
            )
            ws_sample = cw["weather_sample"]
            ws_recomp = cw["weather_recomputed"]
            check(
                bool(ws_sample.get("weather_id"))
                and ws_sample.get("weather_id") == ws_recomp.get("weather_id")
                and ws_sample.get("season") == ws_recomp.get("season"),
                f"(a) deterministic weather model matches UTC sample ({ws_sample.get('season')}/{ws_sample.get('weather_id')})",
            )

            # (b) Right-click context menu & Shift+RMB queue append
            rmb = _ctrl_call(ctrl1, {"op": "test_rmb_and_shift_queue"})
            labels = rmb.get("ctx_labels", [])
            check(
                rmb.get("ok") is True and rmb.get("opened_ctx") is True and rmb.get("ctx_open") is True
                and bool(labels) and all(len(lb) <= 4 for lb in labels),
                f"(b) right-click opens warm context menu with <=4 char verbs ({labels})",
            )
            check(
                rmb.get("shift_ok") is True and int(rmb.get("queue_len", 0)) >= 1,
                f"(b) Shift+RMB appends command to action_scheduler queue (q={rmb.get('queue_len')})",
            )

            # (c) Fishing catch -> bag + encyclopedia
            fish_r = _ctrl_call(ctrl1, {"op": "do_fishing_catch"})
            fish_item_id = str(fish_r.get("fish_item_id", ""))
            check(
                fish_r.get("ok") is True and fish_r.get("card_visible") is True
                and "cm" in str(fish_r.get("card_meta", "")) and "kg" in str(fish_r.get("card_meta", "")),
                f"(c) fishing 4-beat catch lands fish & shows CatchCard ({fish_r.get('card_meta')})",
            )
            check(
                bool(fish_item_id) and fish_r.get("fish_location", {}).get("kind") == "backpack"
                and int(fish_r.get("encyclopedia_stats", {}).get("discovered", 0)) >= 1,
                f"(c) caught fish stored in backpack ({fish_item_id}) and recorded in encyclopedia",
            )

            # (d) Market Shop buy -> reorder -> sell + coins
            shop_r = _ctrl_call(ctrl1, {"op": "do_shop_roundtrip"})
            shop_def_id = str(shop_r.get("def_id", ""))
            sold_item_id = str(shop_r.get("sold_item_id", ""))
            kept_item_id = str(shop_r.get("kept_item_id", ""))
            expected_coins = int(shop_r.get("bal3", 0))
            check(
                shop_r.get("ok") is True
                and int(shop_r["bal1"]) < int(shop_r["bal0"])
                and int(shop_r["bal2"]) < int(shop_r["bal1"])
                and int(shop_r["bal3"]) > int(shop_r["bal2"]),
                f"(d) shop buy/reorder/sell adjusts coins cleanly ({shop_r['bal0']}->{shop_r['bal1']}->{shop_r['bal2']}->{shop_r['bal3']})",
            )
            check(
                shop_r.get("sold_exists") is False and shop_r.get("kept_exists") is True and bool(kept_item_id),
                f"(d) sold item removed and reordered item retained in ledger ({kept_item_id})",
            )

            # (e) Consumer owned-decor placement in starter cottage
            pl_r = _ctrl_call(ctrl1, {"op": "place_owned_decor_in_cottage", "item_id": chair_item_id})
            check(
                pl_r.get("ok") is True and pl_r.get("formal_decor_mode") is True
                and pl_r.get("location", {}).get("kind") == "placed"
                and abs(float(pl_r.get("location", {}).get("rot_y", -1.0)) - 45.0) < 0.01
                and int(pl_r.get("live_nodes", 0)) == 1 and pl_r.get("ledger_valid") is True,
                f"(e) consumer owned-decor places & rotates {chair_item_id} cleanly",
            )

            # (g) Resident independent gateway auth, private chat & event cursor (Process 1)
            cred_r = _ctrl_call(ctrl1, {"op": "issue_gateway_token", "char_id": "clover", "token": clover_token})
            check(cred_r.get("ok") is True, "(g) issued resident gateway credential for clover")
            rport1 = int(ready1["resident_port"])
            with MaiValleyResidentClient(port=rport1, timeout=10.0) as rcli1:
                auth1 = rcli1.authenticate(clover_token, lease_ttl_ms=15000)
                epoch_p1 = int(auth1.get("world_epoch", 0))
                check(
                    auth1.get("ok") is True and auth1.get("char_id") == "clover" and epoch_p1 >= 1,
                    f"(g) Process 1 resident gateway auth succeeded (epoch={epoch_p1})",
                )
                pch1 = _ctrl_call(ctrl1, {"op": "push_player_chat", "char_id": "clover", "text": "第一轮重启前留言"})
                check(pch1.get("ok") is True, "(g) player private chat sent in Process 1")
                reply1 = rcli1.chat_send("收到，等你重启回来", request_id="e2e-chat-reply-1")
                check(reply1.get("ok") is True, "(g) resident replied over independent gateway in Process 1")
                hist1 = rcli1.chat_history(limit=20)
                check(len(hist1.get("messages", [])) == 2, f"(g) Process 1 private chat has 2 messages")
                ev1 = rcli1.events_read(0)
                cursor_p1 = int(ev1.get("cursor", 0))
                check(cursor_p1 >= 1, f"(g) Process 1 resident event cursor advanced to {cursor_p1}")
                rcli1.events_ack(cursor_p1)
                rcli1.release()

            # Save world to disk BEFORE testing pure visual lighting preview isolation
            sv1 = _ctrl_call(ctrl1, {"op": "save_world"})
            check(sv1.get("ok") is True and bool(sv1.get("sha256")), "Process 1 saved persistent world slot")

            # (f) Camera & Decor pure visual lighting preview isolation (must NOT touch solar_hour, last_time_preset, or disk save)
            iso_r = _ctrl_call(ctrl1, {"op": "test_lighting_preview_isolation"})
            loader_preset_p1 = int(iso_r.get("loader_preset_before", 0))
            check(
                iso_r.get("ok") is True and iso_r.get("sha_same") is True
                and abs(float(iso_r.get("cam_render_h", 0.0)) - 21.5) < 0.05
                and abs(float(iso_r.get("wb_render_h", 0.0)) - 6.5) < 0.05,
                "(f) camera & decor pure visual lighting preview leaves solar_hour, last_time_preset & save untouched",
            )

        # =====================================================================
        # PROCESS 2: Cold restart -> verify persistence of (a)(c)(d)(e)(f)(g) -> store chair (`收回`) -> new event/chat
        # =====================================================================
        with launch_harness(harness_path, env, slot, with_resident_port=True) as (ready2, ctrl2):
            p2 = _ctrl_call(ctrl2, {
                "op": "inspect_persisted_state",
                "fish_item_id": fish_item_id,
                "sold_item_id": sold_item_id,
                "kept_item_id": kept_item_id,
                "chair_item_id": chair_item_id,
                "shop_def_id": shop_def_id,
            })
            check(
                p2["scene_path"].endswith("02_starter_cottage.json") and p2["world_mode"] == "formal",
                "Process 2 cold restart restored starter cottage in formal mode",
            )
            check(
                p2["preview_active"] is False and int(p2["last_time_preset"]) == loader_preset_p1,
                f"(f) Process 2 cold restart has zero lighting preview pollution (last_time_preset={p2['last_time_preset']})",
            )
            check(
                p2["fish_exists"] is True and p2["fish_location"].get("kind") == "backpack"
                and int(p2["encyclopedia_stats"].get("discovered", 0)) >= 1,
                "(c) Process 2 persisted caught fish in backpack and fish encyclopedia entry",
            )
            check(
                int(p2["player_coins"]) == expected_coins
                and p2["sold_exists"] is False and p2["kept_exists"] is True
                and p2["shop_reorder_unlocked"] is True,
                f"(d) Process 2 persisted shop coins ({p2['player_coins']}), kept item, sold deletion & reorder history",
            )
            check(
                p2["chair_exists"] is True and p2["chair_item_id"] == chair_item_id
                and p2["chair_location"].get("kind") == "placed"
                and abs(float(p2["chair_location"].get("rot_y", -1.0)) - 45.0) < 0.01
                and int(p2["chair_live_nodes"]) == 1,
                f"(e) Process 2 persisted placed decor {chair_item_id} with exact rotation & 1 live node",
            )

            # (e) Now store (`收回`) placed chair and confirm original item_id is preserved
            st_r = _ctrl_call(ctrl2, {"op": "store_owned_decor_in_cottage", "item_id": chair_item_id})
            check(
                st_r.get("ok") is True
                and st_r.get("after_item_id") == chair_item_id
                and st_r.get("after_location", {}).get("kind") == "storage"
                and int(st_r.get("after_nodes", -1)) == 0
                and st_r.get("ledger_valid") is True,
                f"(e) Process 2 收回 preserved exact original item_id={chair_item_id} into storage with 0 ghost nodes",
            )

            # (g) Authenticate with SAME token from Process 1 without re-issuing -> check chat & cursor continuity
            rport2 = int(ready2["resident_port"])
            with MaiValleyResidentClient(port=rport2, timeout=10.0) as rcli2:
                auth2 = rcli2.authenticate(clover_token, lease_ttl_ms=15000)
                epoch_p2 = int(auth2.get("world_epoch", 0))
                check(
                    auth2.get("ok") is True and auth2.get("char_id") == "clover" and epoch_p2 > epoch_p1,
                    f"(g) Process 2 re-authenticated with persisted token & bumped world_epoch ({epoch_p1}->{epoch_p2})",
                )
                hist2 = rcli2.chat_history(limit=20)
                msgs2 = hist2.get("messages", [])
                check(
                    len(msgs2) == 2 and msgs2[0].get("text") == "第一轮重启前留言" and msgs2[1].get("text") == "收到，等你重启回来",
                    "(g) Process 2 private chat persisted across process restart",
                )
                pch2 = _ctrl_call(ctrl2, {"op": "push_player_chat", "char_id": "clover", "text": "第二轮重启后问好"})
                check(pch2.get("ok") is True, "(g) player private chat sent in Process 2")
                ev2 = rcli2.events_read(cursor_p1)
                cursor_p2 = int(ev2.get("cursor", 0))
                new_evs = ev2.get("events", [])
                check(
                    cursor_p2 > cursor_p1 and bool(new_evs) and all(int(e.get("cursor", 0)) > cursor_p1 for e in new_evs),
                    f"(g) Process 2 event cursor strictly monotonic across restart ({cursor_p1}->{cursor_p2})",
                )
                rcli2.events_ack(cursor_p2)
                rcli2.release()

            sv2 = _ctrl_call(ctrl2, {"op": "save_world"})
            check(sv2.get("ok") is True, "Process 2 saved persistent world slot after 收回 & chat/events")

        # =====================================================================
        # PROCESS 3: Second cold restart -> confirm 收回 storage, 3 chat messages, & monotonic cursor
        # =====================================================================
        with launch_harness(harness_path, env, slot, with_resident_port=False) as (_ready3, ctrl3):
            p3 = _ctrl_call(ctrl3, {
                "op": "inspect_persisted_state",
                "fish_item_id": fish_item_id,
                "sold_item_id": sold_item_id,
                "kept_item_id": kept_item_id,
                "chair_item_id": chair_item_id,
                "shop_def_id": shop_def_id,
            })
            check(
                p3["chair_exists"] is True
                and p3["chair_item_id"] == chair_item_id
                and p3["chair_location"].get("kind") == "storage"
                and int(p3["chair_live_nodes"]) == 0
                and p3["ledger_valid"] is True,
                f"(e) Process 3 persisted 收回 storage state with exact original item_id={chair_item_id}",
            )
            check(
                len(p3.get("chat_history", [])) == 3 and int(p3.get("latest_event_cursor", 0)) >= cursor_p2 > cursor_p1,
                f"(g) Process 3 persisted all 3 private chat messages & event cursor ({p3.get('latest_event_cursor')})",
            )
            check(
                p3["fish_exists"] is True and int(p3["player_coins"]) == expected_coins
                and p3["preview_active"] is False,
                "Process 3 preserved fish, coins & clean non-preview render state",
            )

    print(f"GAMEPLAY_LOOP_E2E checks={checks} failures={failures}")
    return checks, failures


def main() -> int:
    _, failures = run_suite()
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
