#!/usr/bin/env python3
"""Mai Valley · End-to-End Resident Agent Gateway, Private Chat, Events & Multi-Participant Journal Verification.

Spawns an isolated headless Godot instance running the real `main.tscn` + `valley_resident_gateway.gd`
over a real loopback TCP NDJSON JSON-RPC 2.0 socket (`--resident-port=<ephemeral>`) and verifies:
  1. Formal consumer Director RPC isolation (port 19770 NOT bound without dev/rpc flags; private topics filtered).
  2. Unauthenticated rejection, invalid token rejection, char_id impersonation rejection,
     and token security (>=16 chars, no duplicate custom tokens across residents, SHA-256 hash only).
  3. Dual-resident (`clover` vs `marina`) strict identity & observation scoping (real `world_clock` calendar,
     natural-language feelings with ZERO raw numbers, NO leaked credentials, NO editor state, live book progress).
  4. Strict lease preemption (`lease_held` vs `takeover: true`), immediate disconnect on takeover/revoke,
     `credential_gen` verification on ALL read-only RPCs, and strict `session.release` validation.
  5. Per-resident private chat isolation, bidirectional unread count direction, and disk persistence,
     NEVER leaking into `journal_ledger` or other residents.
  6. Multi-participant factual journal late-joiner scoping (ZERO `island_summary` leak, filtered `participation`),
     favorite toggle, day-range query, archive preserving favorites, and structured display fields.
  7. `action.submit`: per-resident isolated `request_id` replay vs `request_id_conflict`, `stale_epoch` rejection,
     cross-restart `export_state()`/`import_state()` replay & epoch protection, `reset_for_slot_change()`,
     queue cap <= 8 + stale queued epoch drop, `request_id` dedup on `chat.send`/`action.cancel`/`action.resume`/`offer.respond`,
     forbidden editor/director verb rejection, and player-priority preemption.
  8. Monotonic event `cursor` progression, short-window passive `light_touch` coalescing, `events.ack`,
     eviction `cursor_gap: true` + `earliest_available_seq`, wake rate limiting, and high-priority pause/resume.
  9. `ValleyItemPolicy` + `commit_item_op` on `offer.respond` (including `recipient_backpack_full` rejection),
     `interact` physical reach check, malformed JSON `invalid_params` handling, and offline owner permission guard.
 10. Lease heartbeat renewal, lease timeout local continuation (reading continues uninterrupted!),
     offline Agent ZERO-wake guarantee on `light_touch`, reconnect `offline_summary`, and `session.release()`.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any, Dict, Tuple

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

from mai_valley_resident_sdk import MaiValleyResidentClient, MaiValleyResidentError  # noqa: E402


HARNESS_GD = r'''extends SceneTree

const ResidentGateway = preload("res://scripts/valley_resident_gateway.gd")
const PrivateChatStore = preload("res://scripts/valley_private_chat_store.gd")
const STARTER_COTTAGE := "res://starter_world/02_starter_cottage.json"
const STARTER_BOOK_ID := "item_book_starter_01"

var game = null
var gateway = null
var ctrl_server: TCPServer = null
var ctrl_clients: Array[Dictionary] = []
var slot_name: String = ""
var token_clover: String = ""
var token_marina: String = ""


func _initialize() -> void:
	call_deferred("_boot")


func _frames(n: int = 4) -> void:
	for _i in range(n):
		await process_frame


func _boot() -> void:
	var resident_port := 19780
	var ctrl_port := 0
	slot_name = "resident_e2e_slot"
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
	game.autonomy_director.set_enabled(false)

	# Initialize world_clock so day_serial / calendar fields reflect real game clock
	game.world_session.world_clock.day_serial = 4
	game.world_session.world_clock.advance_to(1760000000)

	# Enter starter cottage with clover + spawn marina as second resident
	game.load_scene_by_path(STARTER_COTTAGE)
	await _frames(8)
	await physics_frame
	game.scene_loader.spawn_or_replace_resident("clover", Vector3(0.2, 0.0, 1.8), game.cam_pitch_deg, game.cam_yaw_deg)
	game.scene_loader.spawn_or_replace_resident("marina", Vector3(1.6, 0.0, 1.6), game.cam_pitch_deg, game.cam_yaw_deg)
	game.world_session.transfer("clover", STARTER_COTTAGE)
	game.world_session.transfer("marina", STARTER_COTTAGE)
	game.ensure_nav_graph_baked_now()
	game.autonomy_director._rebind_actors()
	await _frames(4)

	# Start clover reading starter book so we verify live activity observation & timeout continuation
	game.autonomy_director.start_reading_activity("clover", STARTER_BOOK_ID, "autonomous", true)
	game.autonomy_director.advance_activities(2.0)
	await _frames(2)

	# Reuse Stage 2 runtime's mounted ResidentGateway to avoid duplicate port binding
	if game.get("gameplay_runtime") != null and game.gameplay_runtime.get("gateway") != null:
		gateway = game.gameplay_runtime.gateway
		if not gateway.is_listening or gateway.active_port <= 0:
			gateway.start_listening(resident_port)
	else:
		gateway = ResidentGateway.new()
		gateway.name = "ValleyResidentGateway"
		game.add_child(gateway)
		gateway.setup(game, game.scene_loader, game.autonomy_director, resident_port, true)

	var c_cred: Dictionary = gateway.issue_credential("clover")
	var m_cred: Dictionary = gateway.issue_credential("marina")
	token_clover = String(c_cred.get("token", ""))
	token_marina = String(m_cred.get("token", ""))

	# Open tiny loopback test-driver control socket using OS-assigned ephemeral port (0) to prevent port collision
	ctrl_server = TCPServer.new()
	var ctrl_err := ctrl_server.listen(ctrl_port, "127.0.0.1")
	if ctrl_err != OK:
		ctrl_server.listen(0, "127.0.0.1")
	var bound_ctrl := ctrl_server.get_local_port()

	var ready_info := {
		"resident_port": gateway.active_port,
		"ctrl_port": bound_ctrl,
		"token_clover": token_clover,
		"token_marina": token_marina,
		"director_is_listening": game.rpc_daemon.is_listening,
		"director_active_port": game.rpc_daemon.active_port,
		"slot": slot_name,
	}
	print("HARNESS_READY " + JSON.stringify(ready_info))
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
						var resp := _handle_ctrl(req if req is Dictionary else {})
						p.put_data((JSON.stringify(resp) + "\n").to_utf8_buffer())
				cd["buf"] = buf
	for di in range(dead.size() - 1, -1, -1):
		ctrl_clients.remove_at(dead[di])


func _handle_ctrl(req: Dictionary) -> Dictionary:
	var op := String(req.get("op", ""))
	match op:
		"director_private_filter_check":
			var before_def: int = game.rpc_daemon._deferred_events.size()
			game.rpc_daemon._defer_events = true
			game.rpc_daemon.broadcast_event("private_chat", {"char_id": "clover", "text": "secret"})
			game.rpc_daemon.broadcast_event("light_touch", {"char_id": "clover"})
			game.rpc_daemon.broadcast_event("resident_private_perception", {"char_id": "clover"})
			game.rpc_daemon.broadcast_event("custom_public_probe", {"is_private": true, "secret": "x"})
			game.rpc_daemon.broadcast_event("public_test_ok", {"hello": "world"})
			var after_def: int = game.rpc_daemon._deferred_events.size()
			var topics: Array = []
			for ev in game.rpc_daemon._deferred_events:
				topics.append(String(ev.get("topic", "")))
			game.rpc_daemon._deferred_events.clear()
			game.rpc_daemon._defer_events = false
			return {"ok": true, "added": after_def - before_def, "topics": topics}

		"token_security_check":
			var short_r: Dictionary = gateway.issue_credential("asya", "too_short_123")
			var ok_a: Dictionary = gateway.issue_credential("asya", "mvr_custom_unique_token_123456")
			var dup_w: Dictionary = gateway.issue_credential("whale", "mvr_custom_unique_token_123456")
			var exported: Dictionary = gateway.export_state()
			var exp_str := JSON.stringify(exported)
			var has_plain := ("mvr_custom_unique_token_123456" in exp_str) or (token_clover in exp_str)
			gateway.revoke_resident("asya")
			return {
				"ok": true,
				"short_reason": String(short_r.get("reason", "")),
				"ok_a": bool(ok_a.get("ok", false)),
				"dup_reason": String(dup_w.get("reason", "")),
				"has_plaintext_in_export": has_plain,
			}

		"issue_credential":
			return gateway.issue_credential(String(req.get("char_id", "")), String(req.get("token", "")))

		"revoke_resident":
			return gateway.revoke_resident(String(req.get("char_id", "")))

		"verify_inproc_revoked_readonly":
			var tmp_gw = ResidentGateway.new()
			var cred: Dictionary = tmp_gw.issue_credential("asya")
			var tok := String(cred.get("token", ""))
			var ctx := {}
			var auth_r: Dictionary = tmp_gw.dispatch_in_process(ctx, "session.authenticate", {"token": tok}, 1000)
			var pre_obs: Dictionary = tmp_gw.dispatch_in_process(ctx, "self.observe", {}, 1010)
			tmp_gw.revoke_resident("asya")
			var r_obs: Dictionary = tmp_gw.dispatch_in_process(ctx.duplicate(true), "self.observe", {}, 1020)
			var r_ev: Dictionary = tmp_gw.dispatch_in_process(ctx.duplicate(true), "events.read", {"cursor": 0}, 1020)
			var r_ch: Dictionary = tmp_gw.dispatch_in_process(ctx.duplicate(true), "chat.history", {}, 1020)
			var r_jr: Dictionary = tmp_gw.dispatch_in_process(ctx.duplicate(true), "journal.personal", {}, 1020)
			tmp_gw.free()
			return {
				"ok": true,
				"auth_ok": bool(auth_r.get("ok", false)),
				"pre_obs_ok": bool(pre_obs.get("ok", false)),
				"obs_err": String((r_obs.get("_rpc_error", {}) as Dictionary).get("data", {}).get("reason", "")),
				"ev_err": String((r_ev.get("_rpc_error", {}) as Dictionary).get("data", {}).get("reason", "")),
				"ch_err": String((r_ch.get("_rpc_error", {}) as Dictionary).get("data", {}).get("reason", "")),
				"jr_err": String((r_jr.get("_rpc_error", {}) as Dictionary).get("data", {}).get("reason", "")),
			}

		"verify_restart_receipts_and_eviction":
			# 1. Per-resident receipt isolation + cross-restart persistence + epoch replay rejection + cursor_gap
			var g1 = ResidentGateway.new()
			g1.world_session = game.world_session
			g1.resident_events.max_events_per_resident = 4
			var ca: Dictionary = g1.issue_credential("asya")
			var cb: Dictionary = g1.issue_credential("whale")
			var tok_a := String(ca["token"])
			var tok_b := String(cb["token"])
			var ctx_a := {"id": 11}
			var ctx_b := {"id": 12}
			var ep_now: int = g1.get_world_epoch()
			g1.dispatch_in_process(ctx_a, "session.authenticate", {"token": tok_a}, 2000)
			g1.dispatch_in_process(ctx_b, "session.authenticate", {"token": tok_b}, 2000)
			var wb_r: Dictionary = g1.dispatch_in_process(ctx_b, "action.submit", {
				"request_id": "whale-keep-1",
				"epoch": ep_now,
				"verb": "wait",
				"args": {},
			}, 2010)
			# Spam 270 unique receipts for asya (> 256 cap) — must NEVER evict whale's receipt!
			for i in range(270):
				g1.dispatch_in_process(ctx_a, "action.submit", {
					"request_id": "asya-spam-%d" % i,
					"epoch": ep_now,
					"verb": "wait",
					"args": {"i": i},
				}, 2020 + i)
			# Push 7 events for asya so buffer (cap 4) evicts seq 1..3
			for ei in range(7):
				g1.resident_events.push_event("asya", "direct_chat", {"n": ei}, "high", 3000 + ei * 100)
			var saved_state: Dictionary = g1.export_state()
			g1.free()

			# Simulate restart into fresh gateway instance
			var g2 = ResidentGateway.new()
			g2.world_session = game.world_session
			g2.resident_events.max_events_per_resident = 4
			g2.import_state(saved_state)
			var ctx_a2 := {"id": 21}
			var ctx_b2 := {"id": 22}
			g2.dispatch_in_process(ctx_a2, "session.authenticate", {"token": tok_a}, 5000)
			g2.dispatch_in_process(ctx_b2, "session.authenticate", {"token": tok_b}, 5000)
			var wb_replay: Dictionary = g2.dispatch_in_process(ctx_b2, "action.submit", {
				"request_id": "whale-keep-1",
				"epoch": ep_now,
				"verb": "wait",
				"args": {},
			}, 5010)
			var wb_conflict: Dictionary = g2.dispatch_in_process(ctx_b2, "action.submit", {
				"request_id": "whale-keep-1",
				"epoch": ep_now,
				"verb": "idle",
				"args": {},
			}, 5015)
			var gap_read: Dictionary = g2.dispatch_in_process(ctx_a2, "events.read", {"cursor": 1}, 5020)
			# Simulate world_epoch bump on recovery/restart -> old request_id with old epoch rejected as stale_epoch!
			var bumped_ep := ep_now + 1
			g2.set_world_epoch(bumped_ep)
			var wb_stale: Dictionary = g2.dispatch_in_process(ctx_b2, "action.submit", {
				"request_id": "whale-keep-1",
				"epoch": ep_now,
				"verb": "wait",
				"args": {},
			}, 5030)
			# Restore world_session epoch back so ongoing tests see expected epoch
			g2.set_world_epoch(ep_now)
			# Verify reset_for_slot_change wipes credentials & receipts
			g2.reset_for_slot_change("other_slot")
			var after_reset_auth: Dictionary = g2.dispatch_in_process({"id": 30}, "session.authenticate", {"token": tok_b}, 6000)
			g2.free()
			return {
				"ok": true,
				"wb_first_ok": bool(wb_r.get("ok", false)),
				"wb_replayed": bool(wb_replay.get("replayed", false)),
				"wb_conflict_reason": String(wb_conflict.get("reason", "")),
				"wb_stale_reason": String(wb_stale.get("reason", "")),
				"cursor_gap": bool(gap_read.get("cursor_gap", false)),
				"earliest_available_seq": int(gap_read.get("earliest_available_seq", 0)),
				"after_reset_reason": String(after_reset_auth.get("reason", "")),
			}

		"verify_policy_full_bag_offer":
			# Create a giftable item held by marina and fill clover's backpack to capacity -> accept must fail with recipient_backpack_full!
			var ledger = game.world_session.item_ledger
			var gift_id := "item_gift_tea_g6"
			ledger.items[gift_id] = {
				"item_id": gift_id,
				"kind": "drink",
				"title": "桂花乌龙茶",
				"block_id": "prop_book_stack",
				"variant": "default",
				"owner_scope": "private",
				"owner_id": "marina",
				"location": {"kind": "held", "holder_id": "marina"},
				"state": {},
			}
			var filler_ids: Array[String] = []
			for si in range(20):
				if ledger.find_free_backpack_slot("clover") < 0:
					break
				var free_s: int = ledger.find_free_backpack_slot("clover")
				var fid := "item_fill_bag_%02d" % si
				filler_ids.append(fid)
				ledger.items[fid] = {
					"item_id": fid,
					"kind": "misc",
					"title": "石子",
					"block_id": "prop_book_stack",
					"variant": "default",
					"owner_scope": "private",
					"owner_id": "clover",
					"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": free_s},
					"state": {},
				}
			var off_res: Dictionary = gateway.create_pending_offer("marina", "clover", "give", gift_id, "请你喝茶")
			return {
				"ok": bool(off_res.get("ok", false)),
				"offer_id": String((off_res.get("offer", {}) as Dictionary).get("offer_id", "")),
				"gift_id": gift_id,
				"filler_ids": filler_ids,
			}

		"cleanup_full_bag_fillers":
			var ledger = game.world_session.item_ledger
			var gift_owner_before := String((ledger.get_item("item_gift_tea_g6")).get("owner_id", ""))
			for fid in req.get("filler_ids", []):
				ledger.items.erase(String(fid))
			return {"ok": true, "gift_owner_before": gift_owner_before}

		"get_item_owner":
			var it_d: Dictionary = game.world_session.item_ledger.get_item(String(req.get("item_id", "")))
			return {"ok": not it_d.is_empty(), "owner_id": String(it_d.get("owner_id", "")), "location": it_d.get("location", {})}

		"spawn_far_lamp":
			var far_n: Node3D = game.scene_loader.spawn_block_from_entry({
				"id": "in_floor_lamp",
				"inst_uid": "g6_far_lamp_01",
				"pos": [9.0, 0.0, 9.0],
				"rot_y": 0.0,
			}, false)
			return {"ok": far_n != null}

		"verify_wake_rate_limit":
			var rate_limited_seen := false
			var base_ms := Time.get_ticks_msec()
			for wi in range(10):
				var wr: Dictionary = gateway.notify_resident_event("clover", "request", {"seq": wi}, "high", base_ms + wi)
				if bool(wr.get("wake_rate_limited", false)):
					rate_limited_seen = true
			return {"ok": true, "rate_limited_seen": rate_limited_seen, "limited_count": gateway.get_wake_rate_limited_count("clover")}

		"push_player_chat":
			return gateway.push_player_private_chat(String(req.get("char_id", "")), String(req.get("text", "")))

		"mark_chat_read":
			gateway.private_chat.mark_read(String(req.get("char_id", "")), String(req.get("viewer", "player")))
			return {
				"ok": true,
				"unread_for_player": gateway.private_chat.get_unread_count(String(req.get("char_id", "")), "player"),
				"unread_for_resident": gateway.private_chat.get_unread_count(String(req.get("char_id", "")), "resident"),
			}

		"record_light_touch":
			var nms := int(req.get("now_ms", -1))
			return gateway.record_light_touch(
				String(req.get("char_id", "")),
				req.get("payload", {}) if req.get("payload", null) is Dictionary else {},
				nms
			)

		"create_offer":
			return gateway.create_pending_offer(
				String(req.get("from_id", "player")),
				String(req.get("to_id", "")),
				String(req.get("mode", "give")),
				String(req.get("item_id", "")),
				String(req.get("note", ""))
			)

		"set_player_priority":
			gateway.set_player_priority(String(req.get("char_id", "")), bool(req.get("active", false)))
			return {"ok": true}

		"bump_epoch":
			return {"ok": true, "world_epoch": gateway.bump_world_epoch()}

		"advance_reading":
			var dt := float(req.get("dt", 3.0))
			game.autonomy_director.advance_activities(dt)
			return {"ok": true, "activity": gateway._snapshot_resident_activity(String(req.get("char_id", "clover")))}

		"get_gateway_state":
			var cid := String(req.get("char_id", "clover"))
			return {
				"ok": true,
				"online": gateway.is_agent_online(cid),
				"lease": gateway.get_lease_status(cid),
				"wake_push_count": gateway.get_wake_push_count(cid),
				"offline_wake_blocked_count": gateway.get_offline_wake_blocked_count(cid),
				"unread_chat": gateway.private_chat.get_unread_count(cid, "player"),
				"unread_for_player": gateway.private_chat.get_unread_count(cid, "player"),
				"unread_for_resident": gateway.private_chat.get_unread_count(cid, "resident"),
				"chat_path": ProjectSettings.globalize_path(gateway.private_chat.get_storage_path(cid)),
				"activity": gateway._snapshot_resident_activity(cid),
				"journal_count": game.world_session.journal_ledger.entries.size(),
			}

		"verify_chat_reload":
			var fresh = PrivateChatStore.new()
			fresh.set_slot(slot_name)
			var c_hist: Array[Dictionary] = fresh.get_history("clover", 50)
			var m_hist: Array[Dictionary] = fresh.get_history("marina", 50)
			var c_unread_pl: int = fresh.get_unread_count("clover", "player")
			var c_unread_res: int = fresh.get_unread_count("clover", "resident")
			fresh.mark_read("clover", "player")
			var c_unread_pl_after: int = fresh.get_unread_count("clover", "player")
			return {
				"ok": true,
				"clover_count": c_hist.size(),
				"marina_count": m_hist.size(),
				"clover_unread_player_before": c_unread_pl,
				"clover_unread_resident_before": c_unread_res,
				"clover_unread_player_after": c_unread_pl_after,
			}

		"seed_multiparticipant_journal":
			var jl = game.world_session.journal_ledger
			var pre_day1_count: int = jl.query_by_day_range(1, 1).size()
			var e1: Dictionary = jl.record_fact({
				"merge_key": "lake_sunset_day2",
				"kind": "fishing_sunset",
				"icon": "fish",
				"char_id": "clover",
				"participants": ["clover", "marina"],
				"actors_names": ["Clover", "Marina"],
				"item_title": "竹制鱼竿",
				"scene_path": "res://starter_world/01_starter_island.json",
				"place_name": "山谷湖畔",
				"solar_hour": 17.8,
				"day_serial": 2,
				"photo_path": "user://photos/lake_sunset_01.png",
				"source": "live",
				"outcome": "completed",
				"summary": "在山谷湖畔钓了一下午鱼（破纪录金斑鲤鱼），傍晚和Marina一起看了日落",
				"detail": {
					"activity_start_t": 14.0,
					"participation": {
						"clover": [{"start_t": 14.0, "end_t": 18.0}],
						"marina": [{"start_t": 17.5, "end_t": 18.0}],
					},
					"timeline": [
						{"t": 14.5, "actor_id": "clover", "kind": "fishing", "summary": "在山谷湖畔钓起了破纪录的金斑鲤鱼"},
						{"t": 17.6, "actor_id": "marina", "kind": "sunset", "summary": "在山谷湖畔一起看了傍晚日落"},
					],
				},
			})
			var e2: Dictionary = jl.record_fact({
				"kind": "daily",
				"char_id": "clover",
				"scene_path": STARTER_COTTAGE,
				"day_serial": 1,
				"source": "offline_catchup",
				"outcome": "done",
				"summary": "离线期间顺手整理了书桌",
			})
			var e3: Dictionary = jl.record_fact({
				"kind": "visit",
				"char_id": "marina",
				"scene_path": STARTER_COTTAGE,
				"day_serial": 3,
				"source": "guest_sim",
				"outcome": "done",
				"summary": "异步参观模拟：和访客一起喝了花草茶",
			})
			var fav_res: Dictionary = jl.set_favorite(String(e1.get("entry_id", "")), true)
			var arch_res: Dictionary = jl.archive_entries_before(3)
			var day2_all: Array[Dictionary] = jl.query_by_day_range(2, 2)
			var day1_active: Array[Dictionary] = jl.query_by_day_range(1, 1, "", "", false)
			var day1_all: Array[Dictionary] = jl.query_by_day_range(1, 1, "", "", true)
			return {
				"ok": true,
				"e1": e1,
				"e2": e2,
				"e3": e3,
				"fav_res": fav_res,
				"arch_res": arch_res,
				"day2_count": day2_all.size(),
				"pre_day1_count": pre_day1_count,
				"day1_active_count": day1_active.size(),
				"day1_all_count": day1_all.size(),
				"archive_days": jl.archive_days,
			}

		"quit":
			call_deferred("quit", 0)
			return {"ok": true}

	return {"ok": false, "reason": "unknown_ctrl_op"}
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
            raise ConnectionError("Harness control socket closed")
        buf.extend(chunk)


def _assert_no_raw_numbers(feelings: Dict[str, Any]) -> None:
    joined = " ".join(str(v) for v in feelings.values())
    assert not re.search(r"\d", joined), f"physical_feelings must be pure natural language without raw numbers: {feelings!r}"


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

    resident_port = _pick_free_port()

    with tempfile.TemporaryDirectory(prefix="mai_valley_resident_e2e_") as tmp_dir:
        tmp_path = Path(tmp_dir)
        harness_path = tmp_path / "resident_gateway_harness.gd"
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

        proc = subprocess.Popen(
            [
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
                f"--resident-port={resident_port}",
                "--ctrl-port=0",
                "--world-slot=resident_proto_e2e",
            ],
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )

        ready: Dict[str, Any] = {}
        startup_lines = []
        deadline = time.monotonic() + 25.0
        assert proc.stdout is not None
        while time.monotonic() < deadline:
            line = proc.stdout.readline()
            if not line:
                if proc.poll() is not None:
                    break
                time.sleep(0.05)
                continue
            startup_lines.append(line.rstrip())
            if line.startswith("HARNESS_READY "):
                ready = json.loads(line[len("HARNESS_READY ") :])
                break

        if not ready:
            proc.kill()
            raise RuntimeError("Godot harness failed to boot:\n" + "\n".join(startup_lines[-40:]))

        ctrl_sock = socket.create_connection(("127.0.0.1", int(ready["ctrl_port"])), timeout=10.0)
        ctrl_sock.settimeout(10.0)

        try:
            rport = int(ready["resident_port"])
            tok_clover = str(ready["token_clover"])
            tok_marina = str(ready["token_marina"])

            # 1. Consumer Director RPC Isolation
            check(ready["director_is_listening"] is False and int(ready["director_active_port"]) == 0,
                  "formal consumer launch does NOT bind dev Director TCP port 19770")
            flt = _ctrl_call(ctrl_sock, {"op": "director_private_filter_check"})
            check(flt.get("ok") is True and flt.get("topics") == ["public_test_ok"],
                  f"Director broadcast_event blocks all private chat & private perception topics ({flt.get('topics')})")

            # 2. Token Security (length >= 16, no shared custom token, SHA-256 hash only)
            tsec = _ctrl_call(ctrl_sock, {"op": "token_security_check"})
            check(tsec.get("short_reason") == "token_too_short" and tsec.get("ok_a") is True
                  and tsec.get("dup_reason") == "token_already_in_use" and tsec.get("has_plaintext_in_export") is False,
                  "token policy enforces >=16 chars, forbids duplicate custom tokens, and stores hashes only")

            # 3. Unauthenticated, Bad Token, Impersonation & Malformed Params Rejection
            with MaiValleyResidentClient(port=rport, timeout=8.0) as unauth:
                unauth_blocked = False
                try:
                    unauth.observe()
                except MaiValleyResidentError as err:
                    unauth_blocked = (err.code == -32001)
                check(unauth_blocked, "unauthenticated self.observe rejected with -32001")

                bad_auth = unauth.authenticate("mvr_invalid_token_000000")
                check(bad_auth.get("ok") is False and bad_auth.get("reason") == "invalid_credentials",
                      "invalid token rejected with invalid_credentials")

                imp_auth = unauth.authenticate(tok_clover, char_id="marina")
                check(imp_auth.get("ok") is False and imp_auth.get("reason") == "identity_mismatch",
                      "token for clover claiming char_id=marina rejected with identity_mismatch")

                # Malformed param type returns structured invalid_params without disconnecting
                mal_r = unauth.call("session.authenticate", {"token": 12345})
                check(mal_r.get("ok") is False and mal_r.get("reason") == "invalid_params",
                      "malformed JSON param type returns structured invalid_params without dropping socket")

            # 4. Dual-Resident Authentication, Lease Held vs Takeover, Strict Release & Revoke Kick
            clover_cli = MaiValleyResidentClient(port=rport, timeout=8.0).connect()
            marina_cli = MaiValleyResidentClient(port=rport, timeout=8.0).connect()
            try:
                auth_c = clover_cli.authenticate(tok_clover, lease_ttl_ms=6000)
                auth_m = marina_cli.authenticate(tok_marina, lease_ttl_ms=6000)
                check(auth_c.get("ok") is True and auth_c.get("char_id") == "clover" and bool(auth_c.get("lease_id")),
                      "clover authenticates and acquires identity-bound lease")
                check(auth_m.get("ok") is True and auth_m.get("char_id") == "marina" and bool(auth_m.get("lease_id")),
                      "marina authenticates and acquires separate identity-bound lease")

                # G6-3: Second connection for clover without takeover MUST receive lease_held!
                clover_b = MaiValleyResidentClient(port=rport, timeout=8.0).connect()
                try:
                    held_r = clover_b.authenticate(tok_clover, lease_ttl_ms=6000)
                    check(held_r.get("ok") is False and held_r.get("reason") == "lease_held",
                          "second connection without takeover rejected with lease_held")

                    # G6-3: Empty lease_id release rejected; non-holder release rejected
                    empty_rel = clover_cli.release(lease_id="")
                    check(empty_rel.get("ok") is False and empty_rel.get("reason") == "invalid_lease",
                          "session.release with empty lease_id rejected with invalid_lease")
                    non_holder_rel = marina_cli.release(lease_id=clover_cli.lease_id)
                    check(non_holder_rel.get("ok") is False and non_holder_rel.get("reason") == "invalid_lease",
                          "non-holder cannot release another resident's lease_id")

                    # G6-3: Takeover rotates lease_id, bumps credential_gen, and immediately kicks old socket!
                    old_lease = clover_cli.lease_id
                    take_r = clover_b.authenticate(tok_clover, lease_ttl_ms=6000, takeover=True)
                    check(take_r.get("ok") is True and take_r.get("lease_id") != old_lease
                          and int(take_r.get("credential_gen", 0)) > int(auth_c.get("credential_gen", 0)),
                          "takeover=true rotates lease_id and bumps credential_gen")

                    # Old socket must be disconnected immediately (unable to call read-only self.observe!)
                    old_kicked = False
                    try:
                        time.sleep(0.05)
                        clover_cli.observe()
                    except (ConnectionError, OSError, MaiValleyResidentError):
                        old_kicked = True
                    check(old_kicked, "takeover immediately disconnects old TCP socket and blocks read-only calls")
                    clover_cli.close()
                    clover_cli = clover_b
                    clover_b = None  # transferred ownership
                finally:
                    if clover_b is not None:
                        clover_b.close()

                # G6-2: Revoke immediately disconnects active TCP socket & blocks in-process read-only calls
                inproc_rev = _ctrl_call(ctrl_sock, {"op": "verify_inproc_revoked_readonly"})
                check(inproc_rev.get("auth_ok") is True and inproc_rev.get("pre_obs_ok") is True
                      and inproc_rev.get("obs_err") == "credential_revoked"
                      and inproc_rev.get("ev_err") == "credential_revoked"
                      and inproc_rev.get("ch_err") == "credential_revoked"
                      and inproc_rev.get("jr_err") == "credential_revoked",
                      "revoked credential_gen blocks ALL read-only endpoints (observe/events/chat/journal)")

                # Live TCP revoke test on marina, then re-issue marina token cleanly
                rev_m = _ctrl_call(ctrl_sock, {"op": "revoke_resident", "char_id": "marina"})
                check(rev_m.get("ok") is True and int(rev_m.get("disconnected_clients", 0)) >= 1,
                      "revoke_resident immediately disconnects marina's active TCP socket")
                marina_kicked = False
                try:
                    time.sleep(0.05)
                    marina_cli.chat_history()
                except (ConnectionError, OSError, MaiValleyResidentError):
                    marina_kicked = True
                check(marina_kicked, "revoked marina TCP connection cannot read chat.history")
                marina_cli.close()
                re_m_cred = _ctrl_call(ctrl_sock, {"op": "issue_credential", "char_id": "marina"})
                tok_marina = str(re_m_cred["token"])
                marina_cli = MaiValleyResidentClient(port=rport, timeout=8.0).connect()
                check(marina_cli.authenticate(tok_marina, lease_ttl_ms=6000).get("ok") is True,
                      "marina re-authenticates cleanly with rotated token")

                # Cross-resident access attempts MUST fail
                check(clover_cli.observe(char_id="marina").get("reason") == "forbidden_cross_resident_access",
                      "clover cannot self.observe marina")
                check(clover_cli.chat_history(char_id="marina").get("reason") == "forbidden_cross_resident_access",
                      "clover cannot read marina chat.history")
                check(clover_cli.events_read(0, char_id="marina").get("reason") == "forbidden_cross_resident_access",
                      "clover cannot read marina events.read")
                check(clover_cli.journal_personal(char_id="marina").get("reason") == "forbidden_cross_resident_access",
                      "clover cannot read marina journal.personal")

                # First-person observation check + G6-6 real world_clock calendar
                obs_c = clover_cli.observe()
                check(obs_c.get("ok") is True and obs_c.get("char_id") == "clover",
                      "clover self.observe succeeds for own identity")
                wt = obs_c.get("world_time", {})
                check(int(wt.get("day_serial", 0)) == 4 and int(wt.get("year", 0)) >= 2025 and bool(wt.get("weekday_zh")),
                      f"self.observe reads real ws.world_clock calendar & day_serial ({wt})")
                obs_text = json.dumps(obs_c, ensure_ascii=False)
                check(tok_clover not in obs_text and tok_marina not in obs_text,
                      "credentials NEVER appear in self.observe payload")
                check("editor_history" not in obs_c and "workbench" not in obs_c,
                      "global editor/workbench state absent from self.observe")
                _assert_no_raw_numbers(obs_c.get("physical_feelings", {}))
                check(bool(obs_c.get("physical_feelings", {}).get("summary")),
                      "self.observe provides pure natural-language physical_feelings without raw numbers")
                books = [it for it in obs_c.get("reachable_items", []) if it.get("item_id") == "item_book_starter_01"]
                check(len(books) == 1 and float(books[0].get("reading_progress", 0.0)) > 0.0,
                      "clover self.observe sees reachable book + live reading_progress")
                vis_ids = [r.get("char_id") for r in obs_c.get("visible_residents", [])]
                check("marina" in vis_ids, f"clover locally sees marina in same cottage ({vis_ids})")

                act_c = clover_cli.activity()
                check(act_c.get("ok") is True and act_c.get("kind") == "reading" and act_c.get("item_id") == "item_book_starter_01",
                      "clover self.activity reports live reading activity & item_id")

                # 5. Private Chat Isolation, Bidirectional Unread Direction, Dedup & Persistence
                st_before_chat = _ctrl_call(ctrl_sock, {"op": "get_gateway_state", "char_id": "clover"})
                j_count_before = int(st_before_chat["journal_count"])
                _ctrl_call(ctrl_sock, {"op": "push_player_chat", "char_id": "clover", "text": "Clover，这本书好看吗？"})
                time.sleep(0.08)
                c_notifs = clover_cli.poll_notifications(wait_s=0.15)
                m_notifs = marina_cli.poll_notifications(wait_s=0.15)
                check(any(n.get("method") == "resident.wake" and n.get("params", {}).get("kind") == "direct_chat" for n in c_notifs),
                      "player private chat wakes online clover via resident.wake")
                check(len(m_notifs) == 0, "marina receives ZERO wake notifications for clover's private chat")

                # Verify unread direction: player message increments unread_for_resident (1), unread_for_player stays 0!
                st_after_pl = _ctrl_call(ctrl_sock, {"op": "get_gateway_state", "char_id": "clover"})
                check(int(st_after_pl["unread_for_resident"]) == 1 and int(st_after_pl["unread_for_player"]) == 0
                      and int(clover_cli.observe().get("unread_private_chat_count", 0)) == 1,
                      "player private message increments unread_for_resident (1) while unread_for_player stays 0")

                # High-priority direct_chat paused clover's agent queue -> verify & resume (with request_id dedup)
                check(clover_cli.activity().get("queue_paused") is True,
                      "high-priority direct_chat pauses clover's agent queue")
                resumed = clover_cli.action_resume(request_id="res-01", epoch=clover_cli.world_epoch)
                resumed_rep = clover_cli.action_resume(request_id="res-01", epoch=clover_cli.world_epoch)
                check(resumed.get("ok") is True and resumed.get("resumed") is True and resumed_rep.get("replayed") is True,
                      "action.resume unpauses queue and supports request_id replay deduplication")

                # chat.send with request_id dedup & unread direction check
                sent_c = clover_cli.chat_send("很好看！里面画了好多MaiValley的花草。", request_id="chat-01", epoch=clover_cli.world_epoch)
                sent_c_rep = clover_cli.chat_send("很好看！里面画了好多MaiValley的花草。", request_id="chat-01", epoch=clover_cli.world_epoch)
                sent_c_conf = clover_cli.chat_send("另一句不同的话", request_id="chat-01", epoch=clover_cli.world_epoch)
                check(sent_c.get("ok") is True and sent_c.get("persisted") is True
                      and int(sent_c.get("unread_for_player", 0)) == 1 and int(sent_c.get("unread_for_resident", 0)) == 1
                      and sent_c_rep.get("replayed") is True and sent_c_conf.get("reason") == "request_id_conflict",
                      "clover chat.send increments unread_for_player and enforces request_id replay vs conflict")

                # Resident marks own incoming player chat read -> unread_for_resident drops to 0, unread_for_player remains 1!
                hist_c = clover_cli.chat_history(mark_read=True)
                check(int(hist_c.get("unread_for_resident", -1)) == 0 and int(hist_c.get("unread_for_player", -1)) == 1,
                      "chat.history(mark_read=True) clears unread_for_resident while preserving unread_for_player")

                sent_m = marina_cli.chat_send("我在角落泡了红茶，别告诉别人。")
                check(sent_m.get("ok") is True and sent_m.get("persisted") is True,
                      "marina chat.send persists to marina's own isolated store")

                hist_m = marina_cli.chat_history()
                c_texts = [m["text"] for m in hist_c.get("messages", [])]
                m_texts = [m["text"] for m in hist_m.get("messages", [])]
                check(len(c_texts) == 2 and all("红茶" not in t for t in c_texts),
                      "clover chat.history contains strictly clover's messages")
                check(len(m_texts) == 1 and all("植物志" not in t for t in m_texts),
                      "marina chat.history contains strictly marina's messages (zero leakage)")

                st_after_chat = _ctrl_call(ctrl_sock, {"op": "get_gateway_state", "char_id": "clover"})
                check(int(st_after_chat["journal_count"]) == j_count_before,
                      "private chat NEVER writes into journal_ledger")
                check(Path(st_after_chat["chat_path"]).is_file(),
                      "isolated private chat file exists on disk")

                reloaded_chat = _ctrl_call(ctrl_sock, {"op": "verify_chat_reload"})
                check(reloaded_chat["clover_count"] == 2 and reloaded_chat["marina_count"] == 1
                      and reloaded_chat["clover_unread_player_before"] == 1
                      and reloaded_chat["clover_unread_resident_before"] == 0
                      and reloaded_chat["clover_unread_player_after"] == 0,
                      "fresh PrivateChatStore reload preserves bidirectional unread counts & player mark_read")

                # 6. Multi-Participant Factual Journal Late-Joiner Scoping (ZERO island_summary leak!)
                j_seed = _ctrl_call(ctrl_sock, {"op": "seed_multiparticipant_journal"})
                exp_day1 = int(j_seed["pre_day1_count"]) + 1
                check(j_seed.get("ok") is True and j_seed["fav_res"].get("favorite") is True,
                      "journal set_favorite marks lake sunset entry as favorite")
                check(j_seed["arch_res"].get("archived_count") == exp_day1 and j_seed["arch_res"].get("preserved_favorites") == 1,
                      f"archive_entries_before archives {exp_day1} old non-favorite entries and preserves favorite")
                check(j_seed["day2_count"] == 1 and j_seed["day1_active_count"] == 0 and j_seed["day1_all_count"] == exp_day1,
                      "query_by_day_range filters by day_serial & include_archived accurately")
                check(j_seed["e2"].get("is_offline_catchup") is True and j_seed["e3"].get("is_guest_sim") is True,
                      "journal entries expose structured is_offline_catchup and is_guest_sim flags")

                j_clover = clover_cli.journal_personal(min_day=2, max_day=2)
                j_marina = marina_cli.journal_personal(min_day=2, max_day=2)
                check(j_clover.get("count") == 1 and j_marina.get("count") == 1,
                      "both clover and marina see day-2 shared sunset entry in personal journal")
                ce = j_clover["entries"][0]
                me = j_marina["entries"][0]
                check("island_summary" not in ce and "island_summary" not in me,
                      "personal journal strictly strips island_summary for both residents")
                check(list(me["detail"]["participation"].keys()) == ["marina"]
                      and list(ce["detail"]["participation"].keys()) == ["clover"],
                      "personal journal filters detail.participation strictly to requesting resident")
                check("金斑鲤鱼" in ce["summary"] and len(ce["detail"]["timeline"]) == 2 and ce.get("joined_late") is False,
                      "initiator clover retains full fishing + sunset timeline")
                check(me.get("joined_late") is True and len(me["detail"]["timeline"]) == 1
                      and "金斑鲤鱼" not in me["summary"] and "日落" in me["summary"],
                      f"late-joiner marina NEVER inherits pre-join fishing actions (summary={me['summary']!r})")

                # 7. Action Submission, Replay vs Conflict, Cross-Restart Receipts, Queue Cap & Reach Check
                ep = clover_cli.world_epoch
                a1 = clover_cli.action_submit("continue_reading", {"item_id": "item_book_starter_01"}, request_id="req-001", epoch=ep)
                check(a1.get("ok") is True and a1.get("replayed") is False and a1.get("continued") is True,
                      "action.submit continue_reading succeeds on current epoch")
                a1_rep = clover_cli.action_submit("continue_reading", {"item_id": "item_book_starter_01"}, request_id="req-001", epoch=ep)
                check(a1_rep.get("ok") is True and a1_rep.get("replayed") is True and a1_rep.get("item_id") == a1.get("item_id"),
                      "identical request_id replay returns exact original result with replayed=True")
                a1_conf = clover_cli.action_submit("emote", {"emote": "heart"}, request_id="req-001", epoch=ep)
                check(a1_conf.get("ok") is False and a1_conf.get("reason") == "request_id_conflict",
                      "reusing request_id with different payload rejected with request_id_conflict")

                forb = clover_cli.action_submit("asset.spawn", {"id": "in_chair"}, request_id="req-forb", epoch=ep)
                check(forb.get("ok") is False and forb.get("reason") == "forbidden_verb",
                      "global editor verb asset.spawn rejected with forbidden_verb")

                # Queue cap <= 8 enforcement
                for qi in range(8):
                    qr = clover_cli.action_submit("wait", {"step": qi}, request_id=f"req-q-{qi}", epoch=ep, queue_mode="append")
                    assert qr.get("ok") is True and qr.get("queued") is True, f"Queue append {qi} failed: {qr}"
                q_over = clover_cli.action_submit("wait", {"step": 99}, request_id="req-q-over", epoch=ep, queue_mode="append")
                check(q_over.get("ok") is False and q_over.get("reason") == "queue_full",
                      "action queue enforces max cap <= 8 with queue_full")

                # Physical reach check on interact
                _ctrl_call(ctrl_sock, {"op": "spawn_far_lamp"})
                far_i = clover_cli.action_submit("interact", {"target_uid": "g6_far_lamp_01", "action": "toggle_power"}, request_id="req-far", epoch=ep, queue_mode="replace")
                check(far_i.get("ok") is False and far_i.get("reason") == "target_out_of_reach",
                      "interact rejects out-of-reach target with target_out_of_reach")

                # G6-4 Cross-restart receipt persistence, per-resident isolation, cursor_gap & slot reset
                rest_chk = _ctrl_call(ctrl_sock, {"op": "verify_restart_receipts_and_eviction"})
                check(rest_chk.get("wb_first_ok") is True and rest_chk.get("wb_replayed") is True
                      and rest_chk.get("wb_conflict_reason") == "request_id_conflict"
                      and rest_chk.get("wb_stale_reason") == "stale_epoch"
                      and rest_chk.get("cursor_gap") is True and int(rest_chk.get("earliest_available_seq", 0)) == 4
                      and rest_chk.get("after_reset_reason") == "invalid_credentials",
                      "cross-restart receipts isolated per resident, stale_epoch rejected, cursor_gap detected, slot reset clears state")

                # Stale epoch rejection & stale queued step drop on resume
                clover_cli.action_submit("wait", {"stale_step": 1}, request_id="req-pre-bump", epoch=ep, queue_mode="append")
                bumped = _ctrl_call(ctrl_sock, {"op": "bump_epoch"})
                new_ep = int(bumped["world_epoch"])
                stale = clover_cli.action_submit("wait", {}, request_id="req-stale", epoch=ep)
                check(stale.get("ok") is False and stale.get("reason") == "stale_epoch" and stale.get("current_epoch") == new_ep,
                      f"stale epoch ({ep} vs {new_ep}) rejected with stale_epoch")
                clover_cli.world_epoch = new_ep
                res_drop = clover_cli.action_resume()
                check(res_drop.get("ok") is True and int(res_drop.get("dropped_stale_steps", 0)) >= 1,
                      "action.resume drops queued steps from stale world_epoch")

                # Player priority preemption
                _ctrl_call(ctrl_sock, {"op": "set_player_priority", "char_id": "clover", "active": True})
                preempted = clover_cli.action_submit("emote", {"emote": "wave"}, request_id="req-preempt", epoch=new_ep)
                check(preempted.get("ok") is False and preempted.get("reason") == "preempted_by_player",
                      "explicit player command preempts Agent action.submit")
                _ctrl_call(ctrl_sock, {"op": "set_player_priority", "char_id": "clover", "active": False})

                # 8. Passive Event Coalescing, Cursor Progression, Ack & Wake Rate Limiting
                cur_before = clover_cli.events_read(0)["latest_cursor"]
                t1 = _ctrl_call(ctrl_sock, {"op": "record_light_touch", "char_id": "clover", "payload": {"target_uid": "clover"}, "now_ms": 10000})
                t2 = _ctrl_call(ctrl_sock, {"op": "record_light_touch", "char_id": "clover", "payload": {"target_uid": "clover"}, "now_ms": 10500})
                t3 = _ctrl_call(ctrl_sock, {"op": "record_light_touch", "char_id": "clover", "payload": {"target_uid": "clover"}, "now_ms": 15000})
                check(t1.get("coalesced") is False and t2.get("coalesced") is True and t3.get("coalesced") is False,
                      "repeated passive light_touch within short window coalesces; new window advances cursor")
                check(t1.get("woke_agent") is False and t2.get("woke_agent") is False and t3.get("woke_agent") is False,
                      "passive light_touch NEVER wakes Agent")
                ev_page = clover_cli.events_read(cur_before)
                check(len(ev_page["events"]) == 2 and ev_page["events"][0]["coalesced_count"] == 2
                      and ev_page["events"][1]["cursor"] > ev_page["events"][0]["cursor"]
                      and ev_page.get("cursor_gap") is False,
                      "events.read reflects monotonic cursor progression and coalesced_count=2")
                ack_r = clover_cli.events_ack(ev_page["cursor"])
                check(ack_r.get("ok") is True and ack_r.get("acked_cursor") == ev_page["cursor"],
                      "events.ack persists resident acknowledged cursor")

                wrl = _ctrl_call(ctrl_sock, {"op": "verify_wake_rate_limit"})
                check(wrl.get("rate_limited_seen") is True and int(wrl.get("limited_count", 0)) >= 1,
                      "high-frequency wake pushes are rate-limited safely")
                clover_cli.poll_notifications(wait_s=0.1)  # drain rate-limited burst

                # 9. Offer Response via ValleyItemPolicy + commit_item_op (including recipient_backpack_full!)
                pol_off = _ctrl_call(ctrl_sock, {"op": "verify_policy_full_bag_offer"})
                p_oid = str(pol_off["offer_id"])
                check(pol_off.get("ok") is True and bool(p_oid), "created policy-backed gift offer from marina to clover")
                bad_resp = marina_cli.offer_respond(p_oid, True)
                check(bad_resp.get("ok") is False and bad_resp.get("reason") == "forbidden_cross_resident_access",
                      "marina cannot respond to clover's gift offer")
                full_resp = clover_cli.offer_respond(p_oid, True)
                check(full_resp.get("ok") is False and full_resp.get("reason") == "recipient_backpack_full",
                      "offer.respond enforces ValleyItemPolicy recipient_backpack_full without mutating item")
                cln = _ctrl_call(ctrl_sock, {"op": "cleanup_full_bag_fillers", "filler_ids": pol_off["filler_ids"]})
                check(cln.get("gift_owner_before") == "marina",
                      "failed full-backpack accept rolls back cleanly leaving marina as owner")
                ok_resp = clover_cli.offer_respond(p_oid, True, request_id="off-01", epoch=new_ep)
                ok_resp_rep = clover_cli.offer_respond(p_oid, True, request_id="off-01", epoch=new_ep)
                after_own = _ctrl_call(ctrl_sock, {"op": "get_item_owner", "item_id": "item_gift_tea_g6"})
                check(ok_resp.get("ok") is True and ok_resp.get("transfer_applied") is True
                      and ok_resp_rep.get("replayed") is True and after_own.get("owner_id") == "clover",
                      "offer.respond commits ownership transfer via ValleyItemPolicy + commit_item_op with request_id dedup")

                # 10. Graceful Release & Double-Release Rejection
                rel_m = marina_cli.release(reason="taking_a_break")
                rel_m_again = marina_cli.release(lease_id="stale_or_gone_lease")
                check(rel_m.get("ok") is True and rel_m.get("released") is True
                      and rel_m_again.get("ok") is False and rel_m_again.get("reason") == "lease_expired",
                      "marina session.release succeeds once and rejects subsequent release with no active lease")

                # 11. Lease Renewal, Lease Timeout Local Continuation & Offline ZERO-Wake Guarantee
                hb_short = clover_cli.heartbeat(lease_ttl_ms=500)
                check(hb_short.get("ok") is True and hb_short.get("lease_ttl_ms") == 500,
                      "clover renews lease with heartbeat (500ms TTL)")
                time.sleep(0.25)
                hb_renew = clover_cli.heartbeat(lease_ttl_ms=500)
                check(hb_renew.get("ok") is True, "heartbeat within TTL extends lease cleanly")

                # Let lease expire without sending heartbeats (> 0.85s)
                time.sleep(0.85)
                hb_dead = clover_cli.heartbeat()
                check(hb_dead.get("ok") is False and hb_dead.get("reason") == "lease_expired",
                      "lease expires cleanly after TTL without heartbeat")

                st_exp = _ctrl_call(ctrl_sock, {"op": "get_gateway_state", "char_id": "clover"})
                wakes_before_offline = int(st_exp["wake_push_count"])
                prog_before = float(st_exp["activity"].get("current_progress", 0.0))
                check(st_exp["online"] is False and st_exp["activity"].get("kind") == "reading",
                      "after lease timeout clover stays in reading activity (zero snap/cancel)")

                # Advance local simulation while Agent is offline -> reading continues!
                adv = _ctrl_call(ctrl_sock, {"op": "advance_reading", "char_id": "clover", "dt": 3.0})
                prog_after = float(adv["activity"].get("current_progress", 0.0))
                check(prog_after > prog_before + 0.01,
                      f"local simulation continues clover's reading after lease timeout ({prog_before:.3f} -> {prog_after:.3f})")

                # Trigger light_touch + permission request while offline -> ZERO wakes, permission rejected!
                off_touch = _ctrl_call(ctrl_sock, {"op": "record_light_touch", "char_id": "clover", "payload": {"target_uid": "clover"}, "now_ms": 90000})
                off_perm = _ctrl_call(ctrl_sock, {"op": "create_offer", "from_id": "marina", "to_id": "clover", "mode": "permission", "item_id": "item_book_starter_01"})
                st_off = _ctrl_call(ctrl_sock, {"op": "get_gateway_state", "char_id": "clover"})
                clover_cli.poll_notifications(wait_s=0.1)
                check(off_touch.get("woke_agent") is False and int(st_off["wake_push_count"]) == wakes_before_offline,
                      "offline Agent receives ZERO wakes on light_touch")
                check(off_perm.get("ok") is False and off_perm.get("reason") == "owner_offline",
                      "permission request to offline resident is rejected with owner_offline (zero wake)")

                # Reconnect clover -> receives accurate offline_summary with missed touch & continued reading progress!
                reauth = clover_cli.authenticate(tok_clover, lease_ttl_ms=5000)
                off_sum = reauth.get("offline_summary", {})
                check(reauth.get("ok") is True and off_sum.get("missed_event_count", 0) >= 1
                      and float(off_sum.get("current_activity", {}).get("current_progress", 0.0)) >= prog_after - 0.001,
                      "re-authenticated clover receives accurate offline_summary with missed events & continued reading progress")

                # Graceful release keeps reading intact
                rel_c = clover_cli.release()
                check(rel_c.get("ok") is True and rel_c.get("kept_activity", {}).get("kind") == "reading",
                      "session.release preserves clover's ongoing reading activity")
            finally:
                clover_cli.close()
                marina_cli.close()

            _ctrl_call(ctrl_sock, {"op": "quit"})
        finally:
            ctrl_sock.close()
            try:
                proc.wait(timeout=8)
            except subprocess.TimeoutExpired:
                proc.terminate()
                proc.wait(timeout=5)

    print(f"RESIDENT_PROTOCOL checks={checks} failures={failures}")
    return checks, failures


if __name__ == "__main__":
    _, fail_count = run_suite()
    raise SystemExit(1 if fail_count else 0)
