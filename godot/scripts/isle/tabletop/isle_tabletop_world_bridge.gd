extends RefCounted
class_name IsleTabletopWorldBridge
## Independent tabletop session lifecycle bridge decoupled from furniture nodes and UI modals.
##
## Guarantees (Advisor Red Line #7):
##   - Supports home_outdoor, home_indoor, harbor_outdoor, AND harbor_cafe_pocket (pocket direct open)
##     with ZERO dependency on any furniture Node3D or whether the tabletop modal UI is open.
##   - Closing UI (`set_ui_open(false)`) or collapsing to desktop pet (`set_desktop_pet_collapsed(true)`)
##     NEVER terminates or leaves an active tabletop session.
##   - Invite filtering enforces local blocklist (both outgoing and incoming).
##   - Human seat takeover increments `control_gen` immediately, preempting stale Agent actions.
##   - Unified `push_world_event(...)` enforces event whitelist, venue/zone scope, earshot radius,
##     and blocklist, with ZERO writes to main island save or economy.

const Schema = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const EngineScript = preload("res://scripts/isle/tabletop/isle_tabletop_engine.gd")

const VALID_VENUES: PackedStringArray = [
	"home_outdoor",
	"home_indoor",
	"harbor_outdoor",
	"harbor_cafe_pocket",
]
const MAX_WORLD_EVENT_RADIUS_M: float = 12.0
const MAX_ACTIVE_TABLES: int = 8
const MAX_FINISHED_INVITE_IDS: int = 64

signal table_opened(table_id: String, summary: Dictionary)
signal table_updated(table_id: String, state_rev: int)
signal table_closed(table_id: String, reason: String)
signal invite_received(invite: Dictionary)
signal world_event_dispatched(table_id: String, event_type: String, result: Dictionary)

var ugc_registry: Variant = null
var harbor_identity: Variant = null
var local_player_id: String = "local_player"
var local_display_name: String = "旅人"

var ui_open: bool = false
var desktop_pet_collapsed: bool = false

var _blocked_fps: Dictionary = {} # fp -> true (merged with harbor_identity.is_blocked)
var _tables: Dictionary = {}      # table_id -> Dictionary session record
var _active_table_id: String = ""
var _invites: Dictionary = {}     # invite_id -> pending invite
var _finished_invite_ids: Array[String] = []
var _seq: int = 1


func setup(
	p_ugc_registry: Variant = null,
	p_harbor_identity: Variant = null,
	p_local_player_id: String = "",
	p_local_display_name: String = ""
) -> void:
	ugc_registry = p_ugc_registry
	harbor_identity = p_harbor_identity
	if not p_local_player_id.strip_edges().is_empty():
		local_player_id = p_local_player_id.strip_edges()
	elif harbor_identity != null and harbor_identity.has_method("get_fp_id"):
		var fp := String(harbor_identity.call("get_fp_id", false))
		if not fp.is_empty():
			local_player_id = fp
	if not p_local_display_name.strip_edges().is_empty():
		local_display_name = p_local_display_name.strip_edges()


func set_blocked_fps(fps: Array) -> void:
	_blocked_fps.clear()
	for fv in fps:
		var clean := String(fv).strip_edges().to_lower()
		if not clean.is_empty():
			_blocked_fps[clean] = true


func add_blocked_fp(fp: String) -> void:
	var clean := fp.strip_edges().to_lower()
	if not clean.is_empty():
		_blocked_fps[clean] = true


func is_blocked(peer_fp: String) -> bool:
	var clean := peer_fp.strip_edges().to_lower()
	if clean.is_empty():
		return false
	if _blocked_fps.has(clean):
		return true
	if harbor_identity != null and harbor_identity.has_method("is_blocked"):
		return bool(harbor_identity.call("is_blocked", clean))
	return false


func set_ui_open(open: bool) -> void:
	## UI visibility is purely presentational; closing UI NEVER closes or leaves a match.
	ui_open = open


func is_ui_open() -> bool:
	return ui_open


func set_desktop_pet_collapsed(collapsed: bool) -> void:
	## Desktop pet collapse NEVER closes or leaves an active tabletop session.
	desktop_pet_collapsed = collapsed


func is_desktop_pet_collapsed() -> bool:
	return desktop_pet_collapsed


func _alloc_id(prefix: String) -> String:
	var n := _seq
	_seq += 1
	return "%s_%04d" % [prefix, n]


static func _normalize_venue(raw_venue: String) -> String:
	var v := raw_venue.strip_edges().to_lower()
	if v == "pocket" or v == "cafe_pocket":
		return "harbor_cafe_pocket"
	if v in VALID_VENUES:
		return v
	return ""


func open_table(params: Dictionary) -> Dictionary:
	if _tables.size() >= MAX_ACTIVE_TABLES:
		return {"ok": false, "error": "too_many_active_tables"}

	var venue := _normalize_venue(String(params.get("venue", "home_outdoor")))
	if venue.is_empty():
		return {"ok": false, "error": "invalid_venue", "venue": String(params.get("venue", ""))}

	var play_mode := String(params.get("play_mode", "rules")).strip_edges().to_lower()
	if not (play_mode in Schema.PLAY_MODES):
		return {"ok": false, "error": "invalid_play_mode", "play_mode": play_mode}

	var manifest: Dictionary = {}
	var box_id := String(params.get("box_id", "")).strip_edges()
	if params.get("manifest") is Dictionary:
		manifest = (params["manifest"] as Dictionary).duplicate(true)
		if box_id.is_empty():
			box_id = String(manifest.get("box_id", ""))
	elif not box_id.is_empty() and ugc_registry != null and ugc_registry.has_method("get_tabletop_box_bundle_set"):
		var loaded: Dictionary = ugc_registry.call("get_tabletop_box_bundle_set", box_id) as Dictionary
		if not bool(loaded.get("ok", false)):
			return {"ok": false, "error": "box_load_failed", "detail": loaded}
		manifest = (loaded["manifest"] as Dictionary).duplicate(true)
	else:
		return {"ok": false, "error": "missing_box_manifest"}

	var val_res := Schema.validate_box_manifest(manifest, false)
	if not bool(val_res.get("ok", false)):
		return {"ok": false, "error": "invalid_box_manifest", "detail": val_res}

	var game_id := String(params.get("game_id", "")).strip_edges()
	var games_arr: Array = manifest.get("games", []) as Array
	if game_id.is_empty() and not games_arr.is_empty():
		game_id = String((games_arr[0] as Dictionary).get("game_id", ""))
	var game_def := Schema.get_game_def(manifest, game_id)
	if game_def.is_empty():
		return {"ok": false, "error": "unknown_game_id", "game_id": game_id}

	var host_id := String(params.get("host_id", local_player_id)).strip_edges()
	if host_id.is_empty():
		host_id = local_player_id
	var host_name := String(params.get("host_name", local_display_name)).strip_edges()
	if host_name.is_empty():
		host_name = host_id

	var box_version_hash := Schema.compute_manifest_hash(manifest)
	var req_ver_hash := String(params.get("box_version_hash", "")).strip_edges()
	if not req_ver_hash.is_empty() and req_ver_hash != box_version_hash:
		return {"ok": false, "error": "box_version_hash_mismatch", "expected": req_ver_hash, "actual": box_version_hash}

	var table_id := String(params.get("table_id", "")).strip_edges()
	if table_id.is_empty():
		table_id = _alloc_id("tbl")
	if _tables.has(table_id):
		return {"ok": false, "error": "duplicate_table_id", "table_id": table_id}

	var min_p := int(game_def.get("min_players", 1))
	var max_p := mini(int(game_def.get("max_players", 4)), int(params.get("max_seats", Schema.MAX_PLAYERS)))
	max_p = maxi(1, max_p)

	var lobby_seats: Array[Dictionary] = []
	if params.get("seats") is Array and not (params["seats"] as Array).is_empty():
		for si in range((params["seats"] as Array).size()):
			var sv := (params["seats"] as Array)[si] as Dictionary
			var pid := String(sv.get("player_id", "seat_%d" % si)).strip_edges()
			if is_blocked(pid):
				return {"ok": false, "error": "blocked_peer", "peer_id": pid}
			lobby_seats.append({
				"seat_id": String(sv.get("seat_id", "seat_%d" % si)),
				"player_id": pid,
				"display_name": String(sv.get("display_name", pid)),
				"is_agent": bool(sv.get("is_agent", false)),
				"control_gen": maxi(0, int(sv.get("control_gen", 0))),
			})
	else:
		lobby_seats.append({
			"seat_id": "seat_0",
			"player_id": host_id,
			"display_name": host_name,
			"is_agent": bool(params.get("host_is_agent", false)),
			"control_gen": 0,
		})

	var zone_name := String(params.get("zone", venue)).strip_edges().to_lower()
	var session_rec := {
		"table_id": table_id,
		"box_id": box_id,
		"box_title": String(manifest.get("title", box_id)),
		"box_version_hash": box_version_hash,
		"appearance_bp_hash": String(manifest.get("appearance_bp_hash", "")),
		"source_item_uid": String(params.get("source_item_uid", "")),
		"room_code": String(params.get("room_code", "")),
		"venue": venue,
		"zone": zone_name,
		"game_id": game_id,
		"game_name": String(game_def.get("name", game_id)),
		"play_mode": play_mode,
		"host_id": host_id,
		"host_name": host_name,
		"min_players": min_p,
		"max_players": max_p,
		"status": "lobby",
		"manifest": manifest,
		"seats": lobby_seats,
		"spectators": [],
		"engine": null,
		"rng_seed": int(params.get("rng_seed", 0)),
	}
	_tables[table_id] = session_rec
	_active_table_id = table_id

	if bool(params.get("auto_start", false)):
		var sr := start_match(table_id, host_id, int(params.get("rng_seed", 0)))
		if not bool(sr.get("ok", false)):
			_tables.erase(table_id)
			if _active_table_id == table_id:
				_active_table_id = ""
			return sr

	var summary := get_table_summary(table_id)
	table_opened.emit(table_id, summary)
	return {
		"ok": true,
		"table_id": table_id,
		"box_version_hash": box_version_hash,
		"game_id": game_id,
		"play_mode": play_mode,
		"venue": venue,
		"status": String((_tables[table_id] as Dictionary)["status"]),
	}


func send_invite(table_id: String, from_id: String, to_id: String, to_name: String = "") -> Dictionary:
	if not _tables.has(table_id):
		return {"ok": false, "error": "unknown_table"}
	var clean_from := from_id.strip_edges()
	var clean_to := to_id.strip_edges()
	if clean_from.is_empty() or clean_to.is_empty():
		return {"ok": false, "error": "invalid_invite_peer"}
	if is_blocked(clean_to) or is_blocked(clean_from):
		return {"ok": false, "error": "blocked_peer"}
	var tbl := _tables[table_id] as Dictionary
	if String(tbl["status"]) == "closed":
		return {"ok": false, "error": "table_closed"}

	var inv_id := _alloc_id("inv")
	var inv := {
		"invite_id": inv_id,
		"table_id": table_id,
		"box_id": String(tbl["box_id"]),
		"box_title": String(tbl["box_title"]),
		"game_id": String(tbl["game_id"]),
		"game_name": String(tbl["game_name"]),
		"play_mode": String(tbl["play_mode"]),
		"venue": String(tbl["venue"]),
		"from_id": clean_from,
		"to_id": clean_to,
		"to_name": to_name if not to_name.is_empty() else clean_to,
		"status": "pending",
	}
	_invites[inv_id] = inv
	invite_received.emit(inv.duplicate(true))
	return {"ok": true, "invite_id": inv_id, "invite": inv.duplicate(true)}


func receive_invite(invite: Dictionary) -> Dictionary:
	var from_id := String(invite.get("from_id", "")).strip_edges()
	if from_id.is_empty():
		return {"ok": false, "error": "invalid_sender"}
	if is_blocked(from_id):
		return {"ok": false, "error": "blocked_sender"}
	var inv_id := String(invite.get("invite_id", "")).strip_edges()
	if inv_id.is_empty():
		inv_id = _alloc_id("inv")
	if inv_id in _finished_invite_ids:
		return {"ok": false, "error": "invite_not_pending"}
	var clean_inv := invite.duplicate(true)
	clean_inv["invite_id"] = inv_id
	clean_inv["status"] = "pending"
	_invites[inv_id] = clean_inv
	invite_received.emit(clean_inv.duplicate(true))
	return {"ok": true, "invite_id": inv_id}


func list_pending_invites(viewer_id: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var clean_v := viewer_id.strip_edges()
	for ik in _invites.keys():
		var inv := _invites[ik] as Dictionary
		if is_blocked(String(inv.get("from_id", ""))):
			continue
		if not clean_v.is_empty() and String(inv.get("to_id", "")) != clean_v:
			continue
		out.append(inv.duplicate(true))
	return out


func _finish_invite(invite_id: String) -> void:
	_invites.erase(invite_id)
	# 仅保留近期编号，重复响应仍能区分已结束和未知邀请。
	_finished_invite_ids.append(invite_id)
	if _finished_invite_ids.size() > MAX_FINISHED_INVITE_IDS:
		_finished_invite_ids.pop_front()


func respond_invite(
	invite_id: String,
	responder_id: String,
	accept: bool,
	role: String = "seat",
	display_name: String = "",
	is_agent: bool = false
) -> Dictionary:
	if not _invites.has(invite_id):
		return {"ok": false, "error": "invite_not_pending" if invite_id in _finished_invite_ids else "unknown_invite"}
	var inv := _invites[invite_id] as Dictionary
	var clean_r := responder_id.strip_edges()
	if clean_r != String(inv.get("to_id", "")):
		return {"ok": false, "error": "wrong_invite_recipient"}
	if is_blocked(clean_r) or is_blocked(String(inv.get("from_id", ""))):
		_finish_invite(invite_id)
		return {"ok": false, "error": "blocked_peer"}
	if not accept:
		_finish_invite(invite_id)
		return {"ok": true, "invite_id": invite_id, "status": "declined"}

	var tid := String(inv.get("table_id", ""))
	if not _tables.has(tid):
		_finish_invite(invite_id)
		return {"ok": false, "error": "unknown_table"}

	var join_r: Dictionary = join_spectator(tid, clean_r, display_name) if role == "spectator" else join_seat(tid, clean_r, display_name, is_agent)
	if not bool(join_r.get("ok", false)):
		return join_r
	_finish_invite(invite_id)
	return {"ok": true, "invite_id": invite_id, "status": "accepted", "table_id": tid, "join": join_r}


func join_seat(table_id: String, player_id: String, display_name: String = "", is_agent: bool = false) -> Dictionary:
	if not _tables.has(table_id):
		return {"ok": false, "error": "unknown_table"}
	var clean_pid := player_id.strip_edges()
	if clean_pid.is_empty():
		return {"ok": false, "error": "invalid_player_id"}
	if is_blocked(clean_pid):
		return {"ok": false, "error": "blocked_peer"}
	var tbl := _tables[table_id] as Dictionary
	if String(tbl["status"]) != "lobby":
		return {"ok": false, "error": "match_already_started"}
	var seats: Array = tbl["seats"] as Array
	for sv in seats:
		if String((sv as Dictionary).get("player_id", "")) == clean_pid:
			return {"ok": true, "already_seated": true, "seat_id": String((sv as Dictionary)["seat_id"])}
	if seats.size() >= int(tbl["max_players"]):
		return {"ok": false, "error": "table_full"}
	var new_sid := "seat_%d" % seats.size()
	seats.append({
		"seat_id": new_sid,
		"player_id": clean_pid,
		"display_name": display_name if not display_name.is_empty() else clean_pid,
		"is_agent": is_agent,
		"control_gen": 0,
	})
	return {"ok": true, "table_id": table_id, "seat_id": new_sid}


func join_spectator(table_id: String, viewer_id: String, display_name: String = "") -> Dictionary:
	if not _tables.has(table_id):
		return {"ok": false, "error": "unknown_table"}
	var clean_vid := viewer_id.strip_edges()
	if clean_vid.is_empty():
		return {"ok": false, "error": "invalid_viewer_id"}
	if is_blocked(clean_vid):
		return {"ok": false, "error": "blocked_peer"}
	var tbl := _tables[table_id] as Dictionary
	for sv in (tbl["seats"] as Array):
		if String((sv as Dictionary).get("player_id", "")) == clean_vid:
			return {"ok": false, "error": "already_seated"}
	var specs: Array = tbl["spectators"] as Array
	for spv in specs:
		if String((spv as Dictionary).get("viewer_id", "")) == clean_vid:
			return {"ok": true, "already_spectating": true}
	var rec := {"viewer_id": clean_vid, "display_name": display_name if not display_name.is_empty() else clean_vid}
	specs.append(rec)
	var eng: EngineScript = tbl.get("engine") as EngineScript
	if eng != null and eng.is_active():
		eng.add_spectator(clean_vid, String(rec["display_name"]))
	return {"ok": true, "table_id": table_id, "viewer_id": clean_vid}


func start_match(table_id: String, actor_id: String = "", rng_seed: int = 0) -> Dictionary:
	if not _tables.has(table_id):
		return {"ok": false, "error": "unknown_table"}
	var tbl := _tables[table_id] as Dictionary
	if String(tbl["status"]) != "lobby":
		return {"ok": false, "error": "already_started"}
	var clean_actor := actor_id.strip_edges()
	if not clean_actor.is_empty() and clean_actor != String(tbl["host_id"]):
		return {"ok": false, "error": "only_host_can_start"}

	var eng := EngineScript.new()
	var resolved_seed := rng_seed if rng_seed != 0 else int(tbl.get("rng_seed", 0))
	var st_r := eng.start_session(
		tbl["manifest"] as Dictionary,
		String(tbl["game_id"]),
		String(tbl["play_mode"]),
		tbl["seats"] as Array,
		resolved_seed,
		table_id
	)
	if not bool(st_r.get("ok", false)):
		return st_r

	for spv in (tbl["spectators"] as Array):
		var spd := spv as Dictionary
		eng.add_spectator(String(spd["viewer_id"]), String(spd["display_name"]))

	tbl["engine"] = eng
	tbl["status"] = "playing"
	table_updated.emit(table_id, eng.get_state_rev())
	return {
		"ok": true,
		"table_id": table_id,
		"status": "playing",
		"state_rev": eng.get_state_rev(),
	}


func submit_action(table_id: String, action: Dictionary) -> Dictionary:
	if not _tables.has(table_id):
		return {"ok": false, "error": "unknown_table"}
	var tbl := _tables[table_id] as Dictionary
	if String(tbl["status"]) != "playing":
		return {"ok": false, "error": "match_not_playing"}
	var eng: EngineScript = tbl.get("engine") as EngineScript
	if eng == null or not eng.is_active():
		return {"ok": false, "error": "engine_missing"}
	var res := eng.apply_action(action)
	if bool(res.get("ok", false)):
		table_updated.emit(table_id, int(res.get("state_rev", eng.get_state_rev())))
	return res


func player_takeover_seat(table_id: String, seat_id_or_player_id: String) -> Dictionary:
	## Human takes over a seat from an Agent: immediately bumps control_gen so any in-flight
	## Agent action carrying an older control_gen fails with `preempted_by_player`.
	if not _tables.has(table_id):
		return {"ok": false, "error": "unknown_table"}
	var tbl := _tables[table_id] as Dictionary
	var clean_id := seat_id_or_player_id.strip_edges()
	var target_sid := ""
	var new_gen := 1
	for sv in (tbl["seats"] as Array):
		var sd := sv as Dictionary
		if String(sd["seat_id"]) == clean_id or String(sd["player_id"]) == clean_id:
			new_gen = int(sd.get("control_gen", 0)) + 1
			sd["control_gen"] = new_gen
			sd["is_agent"] = false
			target_sid = String(sd["seat_id"])
			break
	if target_sid.is_empty():
		return {"ok": false, "error": "unknown_seat"}
	var eng: EngineScript = tbl.get("engine") as EngineScript
	if eng != null and eng.is_active():
		var br := eng.set_seat_control_gen(target_sid, new_gen, true)
		if not bool(br.get("ok", false)):
			return br
	return {"ok": true, "table_id": table_id, "seat_id": target_sid, "control_gen": new_gen}


func leave_table(table_id: String, participant_id: String) -> Dictionary:
	if not _tables.has(table_id):
		return {"ok": false, "error": "unknown_table"}
	var tbl := _tables[table_id] as Dictionary
	var clean_p := participant_id.strip_edges()
	if clean_p == String(tbl["host_id"]):
		return close_table(table_id, clean_p, "host_left")

	var specs: Array = tbl["spectators"] as Array
	for i in range(specs.size()):
		if String((specs[i] as Dictionary).get("viewer_id", "")) == clean_p:
			specs.remove_at(i)
			var eng_s: EngineScript = tbl.get("engine") as EngineScript
			if eng_s != null:
				eng_s.remove_spectator(clean_p)
			return {"ok": true, "table_id": table_id, "left_role": "spectator", "table_closed": false}

	var seats: Array = tbl["seats"] as Array
	for j in range(seats.size()):
		var sd := seats[j] as Dictionary
		if String(sd["player_id"]) == clean_p or String(sd["seat_id"]) == clean_p:
			if String(tbl["status"]) == "lobby":
				seats.remove_at(j)
			else:
				sd["connected"] = false
			return {"ok": true, "table_id": table_id, "left_role": "seat", "table_closed": false}
	return {"ok": false, "error": "participant_not_in_table"}


func close_table(table_id: String, actor_id: String = "", reason: String = "closed_by_host") -> Dictionary:
	if not _tables.has(table_id):
		return {"ok": false, "error": "unknown_table"}
	var tbl := _tables[table_id] as Dictionary
	var clean_actor := actor_id.strip_edges()
	if not clean_actor.is_empty() and clean_actor != String(tbl["host_id"]):
		return {"ok": false, "error": "only_host_can_close"}
	tbl["status"] = "closed"
	_tables.erase(table_id)
	if _active_table_id == table_id:
		_active_table_id = ""
		if not _tables.is_empty():
			_active_table_id = String(_tables.keys()[0])
	# Expire pending invites pointing to this table
	for ik in _invites.keys():
		var inv := _invites[ik] as Dictionary
		if String(inv.get("table_id", "")) == table_id:
			_finish_invite(String(ik))
	table_closed.emit(table_id, reason)
	return {"ok": true, "table_id": table_id, "table_closed": true, "reason": reason}


func push_world_event(evt_type: String, payload: Dictionary = {}) -> Dictionary:
	## Unified world-to-tabletop event funnel:
	## - Whitelisted world events ONLY (never listens to raw global chat keywords!)
	## - Enforces blocklist on actor_fp, earshot distance <= MAX_WORLD_EVENT_RADIUS_M, and zone/venue scope.
	## - Strictly zero side-effects on island saves, wallet, or economy.
	var clean_ev := evt_type.strip_edges()
	if not (clean_ev in Schema.WORLD_EVENTS):
		return {"ok": false, "error": "world_event_not_allowed", "event_type": clean_ev}

	var actor_fp := String(payload.get("actor_fp", "")).strip_edges()
	if not actor_fp.is_empty() and is_blocked(actor_fp):
		return {"ok": false, "error": "blocked_world_actor", "actor_fp": actor_fp}

	if payload.has("distance_m") and float(payload["distance_m"]) > MAX_WORLD_EVENT_RADIUS_M:
		return {"ok": false, "error": "out_of_earshot", "distance_m": float(payload["distance_m"])}

	var req_zone := String(payload.get("zone", payload.get("venue", ""))).strip_edges().to_lower()
	var target_tid := String(payload.get("table_id", "")).strip_edges()
	var delivered: Array[Dictionary] = []

	for tid_k in _tables.keys():
		var tid := String(tid_k)
		if not target_tid.is_empty() and tid != target_tid:
			continue
		var tbl := _tables[tid] as Dictionary
		if String(tbl["status"]) != "playing":
			continue
		if not req_zone.is_empty() and req_zone != String(tbl["zone"]) and req_zone != String(tbl["venue"]):
			continue
		var eng: EngineScript = tbl.get("engine") as EngineScript
		if eng == null or not eng.is_active():
			continue
		var r := eng.apply_world_event(clean_ev, payload)
		delivered.append({"table_id": tid, "result": r})
		if bool(r.get("ok", false)):
			table_updated.emit(tid, int(r.get("state_rev", eng.get_state_rev())))
			world_event_dispatched.emit(tid, clean_ev, r)

	return {
		"ok": true,
		"event_type": clean_ev,
		"delivered_count": delivered.size(),
		"deliveries": delivered,
	}


func get_view(table_id: String, viewer_id: String) -> Dictionary:
	var tid := table_id.strip_edges()
	if tid.is_empty():
		tid = _active_table_id
	if not _tables.has(tid):
		return {"ok": false, "error": "unknown_table"}
	var tbl := _tables[tid] as Dictionary
	var perms := Schema.compute_box_permissions(tbl["manifest"] as Dictionary, viewer_id)
	var eng: EngineScript = tbl.get("engine") as EngineScript
	if eng != null and eng.is_active():
		var v := eng.build_view_for(viewer_id)
		v["venue"] = String(tbl["venue"])
		v["status"] = String(tbl["status"])
		v["ui_open"] = ui_open
		v["desktop_pet_collapsed"] = desktop_pet_collapsed
		v["permissions"] = perms
		return v
	return {
		"ok": true,
		"table_id": tid,
		"box_id": String(tbl["box_id"]),
		"box_title": String(tbl["box_title"]),
		"box_version_hash": String(tbl["box_version_hash"]),
		"game_id": String(tbl["game_id"]),
		"game_name": String(tbl["game_name"]),
		"play_mode": String(tbl["play_mode"]),
		"venue": String(tbl["venue"]),
		"status": String(tbl["status"]),
		"host_id": String(tbl["host_id"]),
		"seats": (tbl["seats"] as Array).duplicate(true),
		"spectators": (tbl["spectators"] as Array).duplicate(true),
		"ui_open": ui_open,
		"desktop_pet_collapsed": desktop_pet_collapsed,
		"permissions": perms,
	}


func get_active_table_id() -> String:
	return _active_table_id


func has_active_table() -> bool:
	return (not _active_table_id.is_empty()) and _tables.has(_active_table_id)


func get_engine(table_id: String = "") -> EngineScript:
	var tid := table_id.strip_edges() if not table_id.strip_edges().is_empty() else _active_table_id
	if not _tables.has(tid):
		return null
	return (_tables[tid] as Dictionary).get("engine") as EngineScript


func get_table_summary(table_id: String = "") -> Dictionary:
	var tid := table_id.strip_edges() if not table_id.strip_edges().is_empty() else _active_table_id
	if not _tables.has(tid):
		return {}
	var tbl := _tables[tid] as Dictionary
	var eng: EngineScript = tbl.get("engine") as EngineScript
	return {
		"table_id": tid,
		"box_id": String(tbl["box_id"]),
		"box_title": String(tbl["box_title"]),
		"box_version_hash": String(tbl["box_version_hash"]),
		"game_id": String(tbl["game_id"]),
		"game_name": String(tbl["game_name"]),
		"play_mode": String(tbl["play_mode"]),
		"venue": String(tbl["venue"]),
		"zone": String(tbl["zone"]),
		"host_id": String(tbl["host_id"]),
		"status": String(tbl["status"]),
		"seat_count": (tbl["seats"] as Array).size(),
		"spectator_count": (tbl["spectators"] as Array).size(),
		"state_rev": eng.get_state_rev() if (eng != null and eng.is_active()) else 0,
		"ui_open": ui_open,
		"desktop_pet_collapsed": desktop_pet_collapsed,
	}


func list_tables() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for tid_k in _tables.keys():
		out.append(get_table_summary(String(tid_k)))
	return out
