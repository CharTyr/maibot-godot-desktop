#!/usr/bin/env python3
"""Mai Valley · End-to-End Resident Agent Gateway, Private Chat, Events & Multi-Participant Journal Verification.

Spawns an isolated headless Godot instance running the real `main.tscn` + `valley_resident_gateway.gd`
over a real loopback TCP NDJSON JSON-RPC 2.0 socket (`--resident-port=<ephemeral>`) and verifies:
  1. Formal consumer Director RPC isolation (port 19770 NOT bound without dev/rpc flags; private topics filtered).
  2. Unauthenticated rejection, invalid token rejection, and char_id impersonation rejection.
  3. Dual-resident (`clover` vs `marina`) strict identity & observation scoping (natural-language feelings,
     NO raw need numbers, NO leaked credentials, NO editor state, real book reading progress visible).
  4. Per-resident private chat isolation & disk persistence (`user://worlds/<slot>/private_chat/<cid>.json`),
     NEVER leaking into `journal_ledger` or other residents.
  5. Multi-participant factual journal late-joiner scoping (`detail.participation`), favorite toggle,
     day-range query, archive preserving favorites, and structured display fields.
  6. `action.submit`: `request_id` exact replay vs `request_id_conflict`, `stale_epoch` rejection,
     forbidden editor/director verb rejection, and player-priority preemption.
  7. Monotonic event `cursor` progression, short-window passive `light_touch` coalescing, `events.ack`,
     high-priority wake pausing Agent queue + `action.resume()`.
  8. `offer.respond` cross-resident rejection & owner acceptance; offline owner permission refusal.
  9. Lease heartbeat renewal, lease timeout local continuation (reading continues uninterrupted!),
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

	# Attach independent Resident Gateway
	gateway = ResidentGateway.new()
	gateway.name = "ValleyResidentGateway"
	game.add_child(gateway)
	gateway.setup(game, game.scene_loader, game.autonomy_director, resident_port, true)

	var c_cred: Dictionary = gateway.issue_credential("clover")
	var m_cred: Dictionary = gateway.issue_credential("marina")
	token_clover = String(c_cred.get("token", ""))
	token_marina = String(m_cred.get("token", ""))

	# Open tiny loopback test-driver control socket so Python can trigger world-side events deterministically
	ctrl_server = TCPServer.new()
	ctrl_server.listen(ctrl_port, "127.0.0.1")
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

		"push_player_chat":
			return gateway.push_player_private_chat(String(req.get("char_id", "")), String(req.get("text", "")))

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
				"unread_chat": gateway.private_chat.get_unread_count(cid),
				"chat_path": ProjectSettings.globalize_path(gateway.private_chat.get_storage_path(cid)),
				"activity": gateway._snapshot_resident_activity(cid),
				"journal_count": game.world_session.journal_ledger.entries.size(),
			}

		"verify_chat_reload":
			var fresh = PrivateChatStore.new()
			fresh.set_slot(slot_name)
			var c_hist: Array[Dictionary] = fresh.get_history("clover", 50)
			var m_hist: Array[Dictionary] = fresh.get_history("marina", 50)
			var c_unread: int = fresh.get_unread_count("clover")
			fresh.mark_read("clover")
			var c_unread_after: int = fresh.get_unread_count("clover")
			return {
				"ok": true,
				"clover_count": c_hist.size(),
				"marina_count": m_hist.size(),
				"clover_texts": c_hist.map(func(x: Dictionary) -> String: return String(x.get("text", ""))),
				"marina_texts": m_hist.map(func(x: Dictionary) -> String: return String(x.get("text", ""))),
				"clover_unread_before": c_unread,
				"clover_unread_after": c_unread_after,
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
				"place_name": "晴风湖畔",
				"solar_hour": 17.8,
				"day_serial": 2,
				"photo_path": "user://photos/lake_sunset_01.png",
				"source": "live",
				"outcome": "completed",
				"summary": "在晴风湖畔钓了一下午鱼（破纪录金斑鲤鱼），傍晚和Marina一起看了日落",
				"detail": {
					"activity_start_t": 14.0,
					"participation": {
						"clover": [{"start_t": 14.0, "end_t": 18.0}],
						"marina": [{"start_t": 17.5, "end_t": 18.0}],
					},
					"timeline": [
						{"t": 14.5, "actor_id": "clover", "kind": "fishing", "summary": "在晴风湖畔钓起了破纪录的金斑鲤鱼"},
						{"t": 17.6, "actor_id": "marina", "kind": "sunset", "summary": "在晴风湖畔一起看了傍晚日落"},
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
    ctrl_port = _pick_free_port()

    with tempfile.TemporaryDirectory(prefix="mai_valley_resident_e2e_") as tmp_dir:
        tmp_path = Path(tmp_dir)
        harness_path = tmp_path / "resident_gateway_harness.gd"
        harness_path.write_text(HARNESS_GD, encoding="utf-8")

        env = dict(os.environ)
        # Explicitly unset Director RPC env vars to verify formal consumer Director isolation!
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
                f"--ctrl-port={ctrl_port}",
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
            raise RuntimeError(f"Godot harness failed to boot:\n" + "\n".join(startup_lines[-40:]))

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

            # 2. Unauthenticated & Bad Token & Impersonation Rejection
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

            # 3. Dual-Resident Authentication & Identity Isolation
            clover_cli = MaiValleyResidentClient(port=rport, timeout=8.0).connect()
            marina_cli = MaiValleyResidentClient(port=rport, timeout=8.0).connect()
            try:
                auth_c = clover_cli.authenticate(tok_clover, lease_ttl_ms=6000)
                auth_m = marina_cli.authenticate(tok_marina, lease_ttl_ms=6000)
                check(auth_c.get("ok") is True and auth_c.get("char_id") == "clover" and bool(auth_c.get("lease_id")),
                      "clover authenticates and acquires identity-bound lease")
                check(auth_m.get("ok") is True and auth_m.get("char_id") == "marina" and bool(auth_m.get("lease_id")),
                      "marina authenticates and acquires separate identity-bound lease")

                # Cross-resident access attempts MUST fail
                check(clover_cli.observe(char_id="marina").get("reason") == "forbidden_cross_resident_access",
                      "clover cannot self.observe marina")
                check(clover_cli.chat_history(char_id="marina").get("reason") == "forbidden_cross_resident_access",
                      "clover cannot read marina chat.history")
                check(clover_cli.events_read(0, char_id="marina").get("reason") == "forbidden_cross_resident_access",
                      "clover cannot read marina events.read")
                check(clover_cli.journal_personal(char_id="marina").get("reason") == "forbidden_cross_resident_access",
                      "clover cannot read marina journal.personal")

                # First-person observation check
                obs_c = clover_cli.observe()
                check(obs_c.get("ok") is True and obs_c.get("char_id") == "clover",
                      "clover self.observe succeeds for own identity")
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
                      f"clover self.observe sees reachable book + live reading_progress ({books})")
                vis_ids = [r.get("char_id") for r in obs_c.get("visible_residents", [])]
                check("marina" in vis_ids, f"clover locally sees marina in same cottage ({vis_ids})")

                act_c = clover_cli.activity()
                check(act_c.get("ok") is True and act_c.get("kind") == "reading" and act_c.get("item_id") == "item_book_starter_01",
                      "clover self.activity reports live reading activity & item_id")

                # 4. Private Chat Isolation, Wake Routing & Persistence
                st_before_chat = _ctrl_call(ctrl_sock, {"op": "get_gateway_state", "char_id": "clover"})
                j_count_before = int(st_before_chat["journal_count"])
                _ctrl_call(ctrl_sock, {"op": "push_player_chat", "char_id": "clover", "text": "Clover，这本书好看吗？"})
                time.sleep(0.08)
                c_notifs = clover_cli.poll_notifications(wait_s=0.15)
                m_notifs = marina_cli.poll_notifications(wait_s=0.15)
                check(any(n.get("method") == "resident.wake" and n.get("params", {}).get("kind") == "direct_chat" for n in c_notifs),
                      "player private chat wakes online clover via resident.wake")
                check(len(m_notifs) == 0, "marina receives ZERO wake notifications for clover's private chat")

                # High-priority direct_chat paused clover's agent queue -> verify & resume
                check(clover_cli.activity().get("queue_paused") is True,
                      "high-priority direct_chat pauses clover's agent queue")
                resumed = clover_cli.action_resume()
                check(resumed.get("ok") is True and resumed.get("resumed") is True,
                      "action.resume unpauses clover's agent queue")

                sent_c = clover_cli.chat_send("很好看！里面画了好多晴风小岛的花草。")
                check(sent_c.get("ok") is True and sent_c.get("persisted") is True and int(sent_c.get("unread_count", 0)) == 1,
                      "clover chat.send persists to isolated store and increments player unread count")
                sent_m = marina_cli.chat_send("我在角落泡了红茶，别告诉别人。")
                check(sent_m.get("ok") is True and sent_m.get("persisted") is True,
                      "marina chat.send persists to marina's own isolated store")

                hist_c = clover_cli.chat_history()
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
                      f"isolated private chat file exists on disk ({st_after_chat['chat_path']})")

                reloaded_chat = _ctrl_call(ctrl_sock, {"op": "verify_chat_reload"})
                check(reloaded_chat["clover_count"] == 2 and reloaded_chat["marina_count"] == 1
                      and reloaded_chat["clover_unread_before"] == 1 and reloaded_chat["clover_unread_after"] == 0,
                      "fresh PrivateChatStore reload preserves isolated histories & mark_read resets unread")

                # 5. Multi-Participant Factual Journal Late-Joiner Scoping + Favorite + Day Range + Archive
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
                check("金斑鲤鱼" in ce["summary"] and len(ce["detail"]["timeline"]) == 2 and ce.get("joined_late") is False,
                      "initiator clover retains full fishing + sunset timeline")
                check(me.get("joined_late") is True and len(me["detail"]["timeline"]) == 1
                      and "金斑鲤鱼" not in me["summary"] and "日落" in me["summary"],
                      f"late-joiner marina NEVER inherits pre-join fishing actions (summary={me['summary']!r})")
                check(me.get("place_name") == "晴风湖畔" and me.get("photo_path") == "user://photos/lake_sunset_01.png",
                      "structured place_name and photo_path preserved on personal journal query")

                # 6. Action Submission: Replay vs Conflict, Stale Epoch, Forbidden Verbs, Player Preemption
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

                # Stale epoch rejection
                bumped = _ctrl_call(ctrl_sock, {"op": "bump_epoch"})
                new_ep = int(bumped["world_epoch"])
                stale = clover_cli.action_submit("wait", {}, request_id="req-stale", epoch=ep)
                check(stale.get("ok") is False and stale.get("reason") == "stale_epoch" and stale.get("current_epoch") == new_ep,
                      f"stale epoch ({ep} vs {new_ep}) rejected with stale_epoch")
                clover_cli.world_epoch = new_ep

                # Player priority preemption
                _ctrl_call(ctrl_sock, {"op": "set_player_priority", "char_id": "clover", "active": True})
                preempted = clover_cli.action_submit("emote", {"emote": "wave"}, request_id="req-preempt", epoch=new_ep)
                check(preempted.get("ok") is False and preempted.get("reason") == "preempted_by_player",
                      "explicit player command preempts Agent action.submit")
                _ctrl_call(ctrl_sock, {"op": "set_player_priority", "char_id": "clover", "active": False})

                # 7. Passive Event Coalescing, Cursor Progression & Ack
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
                      and ev_page["events"][1]["cursor"] > ev_page["events"][0]["cursor"],
                      "events.read reflects monotonic cursor progression and coalesced_count=2")
                ack_r = clover_cli.events_ack(ev_page["cursor"])
                check(ack_r.get("ok") is True and ack_r.get("acked_cursor") == ev_page["cursor"],
                      "events.ack persists resident acknowledged cursor")
                check(len(clover_cli.events_read(ev_page["cursor"])["events"]) == 0,
                      "events.read after latest cursor returns empty list")

                # 8. Offer Response & Cross-Resident Protection
                off_c = _ctrl_call(ctrl_sock, {"op": "create_offer", "from_id": "player", "to_id": "clover", "mode": "give", "note": "送你小点心"})
                oid = off_c["offer"]["offer_id"]
                bad_resp = marina_cli.offer_respond(oid, True)
                check(bad_resp.get("ok") is False and bad_resp.get("reason") == "forbidden_cross_resident_access",
                      "marina cannot respond to clover's gift offer")
                ok_resp = clover_cli.offer_respond(oid, True)
                check(ok_resp.get("ok") is True and ok_resp.get("accepted") is True and ok_resp.get("status") == "accepted",
                      "clover accepts own incoming offer cleanly")

                # 9. Graceful Release Keeps Activity Intact
                rel_m = marina_cli.release(reason="taking_a_break")
                check(rel_m.get("ok") is True and rel_m.get("released") is True,
                      "marina session.release hands control back gracefully")

                # 10. Lease Renewal, Lease Timeout Local Continuation & Offline ZERO-Wake Guarantee
                hb_short = clover_cli.heartbeat(lease_ttl_ms=500)
                check(hb_short.get("ok") is True and hb_short.get("lease_ttl_ms") == 500,
                      "clover renews lease with heartbeat (500ms TTL)")
                time.sleep(0.25)
                hb_renew = clover_cli.heartbeat(lease_ttl_ms=500)
                check(hb_renew.get("ok") is True, "heartbeat within TTL extends lease cleanly")

                # Let lease expire without sending heartbeats (> 0.8s)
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
                off_touch = _ctrl_call(ctrl_sock, {"op": "record_light_touch", "char_id": "clover", "payload": {"target_uid": "clover"}, "now_ms": 30000})
                off_perm = _ctrl_call(ctrl_sock, {"op": "create_offer", "from_id": "marina", "to_id": "clover", "mode": "permission", "item_id": "item_book_starter_01"})
                st_off = _ctrl_call(ctrl_sock, {"op": "get_gateway_state", "char_id": "clover"})
                clover_cli.poll_notifications(wait_s=0.1)  # drain any prior wake
                time.sleep(0.05)
                check(off_touch.get("woke_agent") is False and int(st_off["wake_push_count"]) == wakes_before_offline,
                      "offline Agent receives ZERO wakes on light_touch")
                check(off_perm.get("ok") is False and off_perm.get("reason") == "owner_offline",
                      "permission request to offline resident is rejected with owner_offline (zero wake)")

                # Reconnect clover -> receives accurate offline_summary with missed touch & updated reading progress!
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
