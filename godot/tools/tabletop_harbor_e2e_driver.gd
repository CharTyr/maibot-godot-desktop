extends SceneTree
## Multi-Client Real IsleKernel Headless E2E Driver for `tools/verify_tabletop_harbor_e2e.py`.
## Boots a complete real MainValleyV3 + IsleKernel inside an isolated save directory and communicates
## with the Python test orchestrator via atomic JSON files in `--cmd-dir=<dir>` (cmd_<seq>.json -> ack_<seq>.json).
## NEVER touches real host saves, real credentials, or external networks.

const MAIN_SCRIPT_PATH: String = "res://scripts/main_valley_v3.gd"
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleTabletopSchemaScript = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const IsleTabletopStarterScript = preload("res://scripts/isle/tabletop/isle_tabletop_starter.gd")
const IsleUgcRegistryScript = preload("res://scripts/isle/agents/isle_ugc_registry.gd")
const VoxelBridgeScript = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")

var _role: String = "client"
var _player_name: String = "麦麦"
var _home_name: String = "青草岛"
var _is_lake: bool = false
var _hair_hex: String = "#D96846"
var _top_style: int = 0
var _top_dye: String = ""
var _harbor_url: String = ""
var _gateway_port: int = 0
var _save_dir: String = ""
var _cmd_dir: String = ""

var _welcome_log: Array[Dictionary] = []
var _state_acks_log: Array[Dictionary] = []
var _server_errors_log: Array[Dictionary] = []
var _tables_snapshot_log: Array[Array] = []
var _table_opened_log: Array[Dictionary] = []
var _table_updated_log: Array[Dictionary] = []
var _table_closed_log: Array[Dictionary] = []
var _table_view_log: Array[Dictionary] = []
var _table_action_ack_log: Array[Dictionary] = []
var _table_left_log: Array[String] = []
var _table_invite_ack_log: Array[Dictionary] = []
var _table_invited_log: Array[Dictionary] = []
var _table_list_log: Array[Dictionary] = []
var _blob_uploaded_log: Array[Dictionary] = []
var _blob_ready_log: Array[Dictionary] = []
var _blob_failed_log: Array[Dictionary] = []
var _drops_spawned_log: Array[Dictionary] = []
var _drops_claimed_log: Array[Dictionary] = []


func _initialize() -> void:
	for raw_a in OS.get_cmdline_user_args():
		var a := String(raw_a).strip_edges()
		if a.begins_with("--role="):
			_role = a.substr("--role=".length())
		elif a.begins_with("--player-name="):
			_player_name = a.substr("--player-name=".length())
		elif a.begins_with("--home-name="):
			_home_name = a.substr("--home-name=".length())
		elif a.begins_with("--is-lake="):
			_is_lake = a.substr("--is-lake=".length()) in ["1", "true", "True"]
		elif a.begins_with("--hair-hex="):
			_hair_hex = a.substr("--hair-hex=".length())
		elif a.begins_with("--top-style="):
			_top_style = int(a.substr("--top-style=".length()))
		elif a.begins_with("--top-dye="):
			_top_dye = a.substr("--top-dye=".length())
		elif a.begins_with("--harbor-url="):
			_harbor_url = a.substr("--harbor-url=".length())
		elif a.begins_with("--gateway-port="):
			_gateway_port = int(a.substr("--gateway-port=".length()))
		elif a.begins_with("--save-dir="):
			_save_dir = a.substr("--save-dir=".length())
		elif a.begins_with("--cmd-dir="):
			_cmd_dir = a.substr("--cmd-dir=".length())
	call_deferred("_run")


func _write_json_atomic(path: String, payload: Dictionary) -> void:
	var tmp_p := "%s.tmp_%d" % [path, Time.get_ticks_usec()]
	var f := FileAccess.open(tmp_p, FileAccess.WRITE)
	if f == null:
		push_error("Failed to open %s for writing" % tmp_p)
		return
	f.store_string(JSON.stringify(payload))
	f.close()
	DirAccess.rename_absolute(tmp_p, path)


func _wait_until(pred: Callable, timeout_s: float = 10.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(pred.call()):
			return true
		await process_frame
	return bool(pred.call())


func _find_pocket_slot(k: Node, iid: String, want_gift: int = 0) -> int:
	for si in range(int(k.pockets.capacity)):
		var sd: Dictionary = k.pockets.get_slot(si) as Dictionary
		if String(sd.get("id", "")) != iid:
			continue
		var meta_v: Variant = sd.get("meta", {})
		var is_g: bool = (meta_v is Dictionary) and (bool((meta_v as Dictionary).get("harbor_gift", false)) or int((meta_v as Dictionary).get("sell_price_override", -1)) == 0)
		if want_gift == 1 and not is_g:
			continue
		if want_gift == -1 and is_g:
			continue
		return si
	return -1


func _summarize_pockets(k: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for si in range(int(k.pockets.capacity)):
		var sd: Dictionary = k.pockets.get_slot(si) as Dictionary
		if sd.is_empty():
			continue
		out.append({
			"slot": si,
			"id": String(sd.get("id", "")),
			"qty": int(sd.get("qty", 1)),
			"variant": String(sd.get("variant", "")),
			"meta": (sd.get("meta", {}) as Dictionary).duplicate(true) if (sd.get("meta") is Dictionary) else {},
		})
	return out


func _summarize_peers(k: Node) -> Dictionary:
	var out: Dictionary = {}
	if k.harbor_peers == null:
		return out
	for fp_k in k.harbor_peers._peers.keys():
		var fp := String(fp_k)
		out[fp] = k.harbor_peers.get_peer_state(fp)
	return out


func _run() -> void:
	if _save_dir.is_empty() or _cmd_dir.is_empty():
		push_error("[TABLETOP_HARBOR_E2E] Missing --save-dir or --cmd-dir")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_save_dir)
	DirAccess.make_dir_recursive_absolute(_cmd_dir)

	var main_scr: Variant = load(MAIN_SCRIPT_PATH)
	if not (main_scr is GDScript) or not (main_scr as GDScript).can_instantiate():
		_write_json_atomic(_cmd_dir.path_join("ready.json"), {"ok": false, "role": _role, "error": "main_script_compile_failed"})
		quit(1)
		return
	var game: Control = (main_scr as GDScript).new()
	game.name = "MainValleyV3"
	root.add_child(game)
	await process_frame

	var boot_args := PackedStringArray([
		"--isle",
		"--isle-slot=slot_1",
		"--isle-seed=20261225",
		"--no-startup-save-select",
	])
	if not _harbor_url.is_empty():
		boot_args.append("--harbor-url=%s" % _harbor_url)
	if _gateway_port > 0:
		boot_args.append("--resident-port=%d" % _gateway_port)
	else:
		boot_args.append("--no-resident-gateway")

	var boot_res: Dictionary = game.boot_isle_kernel(boot_args, _save_dir)
	if not bool(boot_res.get("ok", false)):
		_write_json_atomic(_cmd_dir.path_join("ready.json"), {"ok": false, "role": _role, "boot": boot_res})
		quit(3)
		return

	var k: Node = game.isle_kernel
	await process_frame
	if _role == "home_reboot":
		await _serve_commands(k)
		return

	k.ui_root.onboarding_ui.chosen_lake = _is_lake
	k._on_checkin_completed(_player_name, "clover", "north", 1)
	if k.ui_root != null and k.ui_root.dialogue != null:
		k.ui_root.dialogue.close_dialogue()
	k.onboarding.island_name = _home_name
	k.tile_map.island_name = _home_name
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	if k.onboarding.tent_pending:
		var base_c: Vector2i = k.tile_map.get_plaza_origin() + Vector2i(-5, 1)
		var pitched := false
		for tz in range(36, 62):
			for tx in range(34, 76):
				if IsleOnboardingScript.can_pitch_tent_at(k.tile_map, tx, tz):
					k._do_pitch_tent(Vector2i(tx, tz))
					pitched = true
					break
			if pitched:
				break
		if not pitched:
			k._do_pitch_tent(base_c)

	# Grant miles & redeem harbor_pass (no furn_camp_stool in pockets so gift fallback check is airtight!)
	k.session.commit_op("e2e", "seed_tabletop_harbor_kit", func() -> Dictionary:
		k.wallet.add_miles(3000)
		k.wallet.credit_bells(2500, true)
		return {"ok": true}
	)
	k._on_stop_redeem_miles("harbor_pass")

	# Distinct custom VoxelPaintBook per client
	var rec: Dictionary = VoxelBridgeScript.default_maimai_recipe()
	rec["hair_color"] = _hair_hex
	var book: Variant = VoxelBridgeScript.book_from_recipe(rec)
	if _top_style > 0:
		book.style("top", _top_style)
	if not _top_dye.is_empty():
		book.set_slot_dye("top", _top_dye)
	book.rebuild()
	k.player_actor.voxel_book = book
	if k.player_actor.voxel_rig != null:
		k.player_actor.voxel_rig.apply_book(book)
	k.player_actor.appearance_revision += 1

	await _serve_commands(k)


func _serve_commands(k: Node) -> void:
	var gw_token := ""
	if _gateway_port > 0 and k.resident_gateway != null:
		var tok_r: Dictionary = k.resident_gateway.issue_credential("clover")
		gw_token = String(tok_r.get("token", ""))

	k.session.flush_pending_save(false, "tabletop_e2e_init")

	# Wire observation listeners on live harbor_net signals
	if k.harbor_net != null:
		k.harbor_net.welcome_received.connect(func(m: Dictionary) -> void: _welcome_log.append(m.duplicate(true)))
		k.harbor_net.state_ack.connect(func(m: Dictionary) -> void: _state_acks_log.append(m.duplicate(true)))
		k.harbor_net.server_error.connect(func(m: Dictionary) -> void: _server_errors_log.append(m.duplicate(true)))
		k.harbor_net.tables_snapshot_received.connect(func(a: Array) -> void: _tables_snapshot_log.append(a.duplicate(true)))
		k.harbor_net.table_opened_received.connect(func(t: Dictionary) -> void: _table_opened_log.append(t.duplicate(true)))
		k.harbor_net.table_updated_received.connect(func(t: Dictionary) -> void: _table_updated_log.append(t.duplicate(true)))
		k.harbor_net.table_closed_received.connect(func(m: Dictionary) -> void: _table_closed_log.append(m.duplicate(true)))
		k.harbor_net.table_view_received.connect(func(v: Dictionary) -> void: _table_view_log.append(v.duplicate(true)))
		k.harbor_net.table_action_ack_received.connect(func(m: Dictionary) -> void: _table_action_ack_log.append(m.duplicate(true)))
		k.harbor_net.table_left_received.connect(func(tid: String) -> void: _table_left_log.append(tid))
		k.harbor_net.table_invite_ack_received.connect(func(m: Dictionary) -> void: _table_invite_ack_log.append(m.duplicate(true)))
		k.harbor_net.table_invited_received.connect(func(m: Dictionary) -> void: _table_invited_log.append(m.duplicate(true)))
		k.harbor_net.table_list_received.connect(func(m: Dictionary) -> void: _table_list_log.append(m.duplicate(true)))
		k.harbor_net.blob_uploaded.connect(func(h: String, ok_u: bool, rsn: String) -> void: _blob_uploaded_log.append({"hash": h, "ok": ok_u, "reason": rsn}))
		k.harbor_net.blob_ready.connect(func(h: String, _d: Dictionary) -> void: _blob_ready_log.append({"hash": h}))
		k.harbor_net.blob_failed.connect(func(h: String, rsn: String) -> void: _blob_failed_log.append({"hash": h, "reason": rsn}))
		k.harbor_net.drop_spawned.connect(func(d: Dictionary) -> void: _drops_spawned_log.append(d.duplicate(true)))
		k.harbor_net.drop_claimed.connect(func(m: Dictionary) -> void: _drops_claimed_log.append(m.duplicate(true)))

	var ready_payload := {
		"ok": true,
		"role": _role,
		"player_name": String(k.onboarding.player_name),
		"home_name": String(k.onboarding.island_name),
		"harbor_pass_unlocked": bool(k.nook_stop.has_harbor_pass(k.pockets, k.home)),
		"gateway_port": _gateway_port,
		"gateway_token": gw_token,
		"pockets": _summarize_pockets(k),
	}
	_write_json_atomic(_cmd_dir.path_join("ready.json"), ready_payload)
	print("TABLETOP_HARBOR_E2E_READY %s" % _role)

	var next_seq := 1
	var deadline_all := Time.get_ticks_msec() + 180000
	while Time.get_ticks_msec() < deadline_all:
		await process_frame
		var cmd_path := _cmd_dir.path_join("cmd_%d.json" % next_seq)
		if not FileAccess.file_exists(cmd_path):
			continue
		var raw_s := FileAccess.get_file_as_string(cmd_path)
		var parsed: Variant = JSON.parse_string(raw_s)
		if not (parsed is Dictionary):
			continue
		var cmd := parsed as Dictionary
		var seq := int(cmd.get("seq", next_seq))
		var op := String(cmd.get("op", ""))
		var ack: Dictionary = await _execute_op(k, op, cmd)
		ack["seq"] = seq
		ack["op"] = op
		ack["role"] = _role
		_write_json_atomic(_cmd_dir.path_join("ack_%d.json" % seq), ack)
		next_seq += 1
		if op == "quit":
			break

	k.shutdown_kernel()
	await process_frame
	quit(0)


func _execute_op(k: Node, op: String, cmd: Dictionary) -> Dictionary:
	if op == "depart_harbor":
		var dep: Dictionary = k.depart_to_harbor(true)
		if not bool(dep.get("ok", false)):
			return {"ok": false, "depart": dep}
		var conn_ok := await _wait_until(func() -> bool:
			return k.harbor_net.is_connected_online()
		, float(cmd.get("timeout_s", 20.0)))
		await _wait_until(func() -> bool:
			return k.harbor_net._uploaded_hashes.size() >= 1
		, 3.0)
		return {
			"ok": conn_ok,
			"fp_id": String(k.harbor_identity.fp_id),
			"net_state": String(k.harbor_net.net_state),
			"offline_reason": String(k.harbor_net.offline_reason),
			"last_disconnect_reason": String(k.harbor_net.last_disconnect_reason),
			"base_url": String(k.harbor_net.active_base_url),
			"uploaded_blobs": int(k.harbor_net._uploaded_hashes.size()),
			"server_errors": _server_errors_log.duplicate(true),
			"room_id": String(k.harbor_net.current_room_id),
			"display_label": String(k.harbor_net.display_label),
			"zone": String(k.harbor_net.last_sent_zone),
			"peer_count": int(k.harbor_peers.get_peer_count()),
		}

	if op == "wait_peers":
		var exp_fps: Array = cmd.get("expected_fps", []) as Array
		var req_zone := String(cmd.get("require_zone", "")).strip_edges()
		var ok_wp := await _wait_until(func() -> bool:
			for fp_v in exp_fps:
				var fp := String(fp_v).strip_edges().to_lower()
				if not k.harbor_peers.has_peer(fp):
					return false
				if not req_zone.is_empty():
					var ps: Dictionary = k.harbor_peers.get_peer_state(fp)
					if String(ps.get("zone", "")) != req_zone:
						return false
			return true
		, float(cmd.get("timeout_s", 10.0)))
		return {"ok": ok_wp, "peer_count": int(k.harbor_peers.get_peer_count()), "peers": _summarize_peers(k)}

	if op == "enter_cafe":
		var before_ack := _state_acks_log.size()
		var ent: Dictionary = k.enter_cafe_shop()
		await _wait_until(func() -> bool:
			return _state_acks_log.size() > before_ack
		, float(cmd.get("timeout_s", 6.0)))
		for _i in range(4):
			await process_frame
		return {
			"ok": bool(ent.get("ok", false)) and bool(k.is_in_harbor_cafe()) and String(k.harbor_net.last_sent_zone) == "cafe",
			"enter_res": ent,
			"is_in_harbor_cafe": bool(k.is_in_harbor_cafe()),
			"last_sent_zone": String(k.harbor_net.last_sent_zone),
		}

	if op == "exit_cafe":
		var before_ack := _state_acks_log.size()
		var ex: Dictionary = k.exit_interior()
		await _wait_until(func() -> bool:
			return _state_acks_log.size() > before_ack
		, float(cmd.get("timeout_s", 6.0)))
		for _i in range(4):
			await process_frame
		return {
			"ok": bool(ex.get("ok", false)) and not bool(k.is_in_harbor_cafe()) and String(k.harbor_net.last_sent_zone) == "outdoors",
			"exit_res": ex,
			"is_in_harbor_cafe": bool(k.is_in_harbor_cafe()),
			"last_sent_zone": String(k.harbor_net.last_sent_zone),
		}

	if op == "move_to_cell":
		var cx := int(cmd.get("cx", 52))
		var cz := int(cmd.get("cz", 58))
		k.teleport_player_to_cell(Vector2i(cx, cz))
		k._sync_harbor_local_move(k.player_actor.current_anchor_pos, false)
		for _i in range(4):
			await process_frame
		var pc: Vector2i = k.get_player_cell()
		return {"ok": true, "cell": [pc.x, pc.y], "last_sent": [k.harbor_net.last_sent_cx, k.harbor_net.last_sent_cz]}

	if op == "prepare_tidebridge_in_pocket":
		var ensure_r: Dictionary = k.ensure_starter_tabletop_box_available()
		var grant_r: Dictionary = k.grant_tabletop_box_to_pocket(IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID)
		var bset: Dictionary = k.ugc_registry.get_tabletop_box_bundle_set(IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID)
		var blobs: Dictionary = bset.get("blobs", {}) as Dictionary
		var blob_hashes: Array[String] = []
		for hk in blobs.keys():
			blob_hashes.append(String(hk))
		var manifest: Dictionary = bset.get("manifest", {}) as Dictionary
		var board: Dictionary = manifest.get("board", {}) as Dictionary
		if bool(cmd.get("force_fresh_upload", false)):
			var base: String = k.harbor_net.active_base_url
			for h in blob_hashes:
				k.harbor_net._uploaded_hashes.erase("%s|%s" % [base, h])
		return {
			"ok": bool(ensure_r.get("ok", false)) and bool(grant_r.get("ok", false)) and bool(bset.get("ok", false)),
			"box_id": IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID,
			"item_id": IsleUgcRegistryScript.tabletop_box_item_id(IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID),
			"manifest_hash": String(bset.get("manifest_hash", "")),
			"sketch_bundle_hashes": (board.get("sketch_bundle_hashes", []) as Array).duplicate(),
			"layout_bundle_hashes": (board.get("layout_bundle_hashes", []) as Array).duplicate(),
			"blob_hashes": blob_hashes,
			"pockets": _summarize_pockets(k),
		}

	if op == "open_harbor_table_pocket":
		var box_id := String(cmd.get("box_id", IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID))
		var game_id := String(cmd.get("game_id", IsleTabletopStarterScript.GAME_HARBOR_SECRET_CARDS))
		var play_mode := String(cmd.get("play_mode", "rules"))
		var before_up := _blob_uploaded_log.size()
		var before_open := _table_opened_log.size()
		var before_view := _table_view_log.size()
		var before_err := _server_errors_log.size()
		var open_r: Dictionary = k.open_harbor_tabletop_from_pocket(box_id, game_id, play_mode, "pocket", "")
		if not bool(open_r.get("ok", false)):
			return {"ok": false, "open_r": open_r, "errors": _server_errors_log.slice(before_err)}
		var settled := await _wait_until(func() -> bool:
			if _server_errors_log.size() > before_err:
				return true
			return _table_opened_log.size() > before_open and _table_view_log.size() > before_view
		, float(cmd.get("timeout_s", 12.0)))
		var recent_uploads := _blob_uploaded_log.slice(before_up)
		var opened_tbl: Dictionary = _table_opened_log.back() if _table_opened_log.size() > before_open else {}
		var view_d: Dictionary = _table_view_log.back() if _table_view_log.size() > before_view else {}
		return {
			"ok": settled and not opened_tbl.is_empty() and not view_d.is_empty() and _server_errors_log.size() == before_err,
			"open_r": open_r,
			"table_id": String(opened_tbl.get("table_id", view_d.get("table_id", ""))),
			"table_summary": opened_tbl,
			"view": view_d,
			"blob_uploads": recent_uploads,
			"errors": _server_errors_log.slice(before_err),
			"harbor_tabletop_state": k.get_harbor_tabletop_state(),
		}

	if op == "send_table_invite":
		var tid := String(cmd.get("table_id", ""))
		var target_fp := String(cmd.get("target_fp", "")).strip_edges().to_lower()
		var before_ack := _table_invite_ack_log.size()
		var before_err := _server_errors_log.size()
		var sent: bool = k.harbor_net.send_table_invite(tid, target_fp)
		var ok_inv := await _wait_until(func() -> bool:
			return _table_invite_ack_log.size() > before_ack or _server_errors_log.size() > before_err
		, float(cmd.get("timeout_s", 6.0)))
		return {
			"ok": sent and ok_inv and _table_invite_ack_log.size() > before_ack,
			"sent": sent,
			"ack": _table_invite_ack_log.back() if _table_invite_ack_log.size() > before_ack else {},
			"errors": _server_errors_log.slice(before_err),
		}

	if op == "wait_table_invited":
		var tid := String(cmd.get("table_id", ""))
		var ok_w := await _wait_until(func() -> bool:
			for m in _table_invited_log:
				if tid.is_empty() or String(m.get("table_id", "")) == tid:
					return true
			return false
		, float(cmd.get("timeout_s", 8.0)))
		return {
			"ok": ok_w,
			"invited_log": _table_invited_log.duplicate(true),
			"harbor_tabletop_state": k.get_harbor_tabletop_state(),
		}

	if op == "send_table_join":
		var tid := String(cmd.get("table_id", ""))
		var role_s := String(cmd.get("role", "spectator"))
		var before_view := _table_view_log.size()
		var before_err := _server_errors_log.size()
		var sent: bool = k.harbor_net.send_table_join(tid, role_s)
		var ok_j := await _wait_until(func() -> bool:
			return _table_view_log.size() > before_view or _server_errors_log.size() > before_err
		, float(cmd.get("timeout_s", 8.0)))
		return {
			"ok": sent and ok_j and _table_view_log.size() > before_view and _server_errors_log.size() == before_err,
			"sent": sent,
			"view": _table_view_log.back() if _table_view_log.size() > before_view else {},
			"view_count": _table_view_log.size(),
			"errors": _server_errors_log.slice(before_err),
			"harbor_tabletop_state": k.get_harbor_tabletop_state(),
		}

	if op == "wait_table_seats":
		var tid := String(cmd.get("table_id", ""))
		var min_seats := int(cmd.get("min_seats", 2))
		var min_specs := int(cmd.get("min_spectators", 0))
		var ok_ws := await _wait_until(func() -> bool:
			var st: Dictionary = k.get_harbor_tabletop_state()
			var vw: Dictionary = st.get("active_view", {}) as Dictionary
			if not tid.is_empty() and String(vw.get("table_id", "")) != tid:
				return false
			var s_arr: Array = vw.get("seats", []) as Array if vw.get("seats") is Array else []
			var sp_n := int(vw.get("spectator_count", 0))
			return s_arr.size() >= min_seats and sp_n >= min_specs
		, float(cmd.get("timeout_s", 8.0)))
		return {
			"ok": ok_ws,
			"harbor_tabletop_state": k.get_harbor_tabletop_state(),
			"view_count": _table_view_log.size(),
		}

	if op == "send_table_start":
		var tid := String(cmd.get("table_id", ""))
		var before_view := _table_view_log.size()
		var before_err := _server_errors_log.size()
		var sent: bool = k.harbor_net.send_table_start(tid)
		var ok_st := await _wait_until(func() -> bool:
			if _server_errors_log.size() > before_err:
				return true
			for i in range(before_view, _table_view_log.size()):
				var v := _table_view_log[i]
				if String(v.get("table_id", "")) == tid and String(v.get("status", "")) == "playing":
					return true
			return false
		, float(cmd.get("timeout_s", 8.0)))
		var latest_v: Dictionary = _table_view_log.back() if _table_view_log.size() > before_view else {}
		return {
			"ok": sent and ok_st and String(latest_v.get("status", "")) == "playing" and _server_errors_log.size() == before_err,
			"sent": sent,
			"view": latest_v,
			"view_count": _table_view_log.size(),
			"errors": _server_errors_log.slice(before_err),
		}

	if op == "wait_table_view":
		var tid := String(cmd.get("table_id", ""))
		var want_status := String(cmd.get("status", ""))
		var min_rev := int(cmd.get("min_rev", -1))
		var after_idx := int(cmd.get("after_index", 0))
		var want_my_turn: Variant = cmd.get("want_is_my_turn", null)
		var ok_wv := await _wait_until(func() -> bool:
			for i in range(maxi(0, after_idx), _table_view_log.size()):
				var v := _table_view_log[i]
				if not tid.is_empty() and String(v.get("table_id", "")) != tid:
					continue
				if not want_status.is_empty() and String(v.get("status", "")) != want_status:
					continue
				if min_rev >= 0 and int(v.get("state_rev", v.get("rev", 0))) < min_rev:
					continue
				if want_my_turn is bool and bool(v.get("is_my_turn", false)) != bool(want_my_turn):
					continue
				return true
			return false
		, float(cmd.get("timeout_s", 8.0)))
		var matched_v: Dictionary = {}
		for i in range(_table_view_log.size() - 1, maxi(0, after_idx) - 1, -1):
			var v := _table_view_log[i]
			if not tid.is_empty() and String(v.get("table_id", "")) != tid:
				continue
			if not want_status.is_empty() and String(v.get("status", "")) != want_status:
				continue
			if min_rev >= 0 and int(v.get("state_rev", v.get("rev", 0))) < min_rev:
				continue
			if want_my_turn is bool and bool(v.get("is_my_turn", false)) != bool(want_my_turn):
				continue
			matched_v = v.duplicate(true)
			break
		return {
			"ok": ok_wv,
			"view": matched_v,
			"view_count": _table_view_log.size(),
			"harbor_tabletop_state": k.get_harbor_tabletop_state(),
		}

	if op == "send_table_action_ws":
		var tid := String(cmd.get("table_id", ""))
		var act: Dictionary = (cmd.get("action", {}) as Dictionary).duplicate(true)
		var req_id := String(act.get("req_id", ""))
		var before_ack := _table_action_ack_log.size()
		var before_view := _table_view_log.size()
		var before_err := _server_errors_log.size()
		var sent: bool = k.harbor_net.send_table_action(tid, act)
		var ok_a := await _wait_until(func() -> bool:
			for i in range(before_ack, _table_action_ack_log.size()):
				var am := _table_action_ack_log[i]
				if req_id.is_empty() or String(am.get("req_id", "")) == req_id:
					return true
			return _server_errors_log.size() > before_err
		, float(cmd.get("timeout_s", 8.0)))
		var matched_ack: Dictionary = {}
		for i in range(before_ack, _table_action_ack_log.size()):
			var am := _table_action_ack_log[i]
			if req_id.is_empty() or String(am.get("req_id", "")) == req_id:
				matched_ack = am.duplicate(true)
				break
		if bool(matched_ack.get("ok", false)):
			await _wait_until(func() -> bool:
				return _table_view_log.size() > before_view
			, 2.0)
		return {
			"ok": sent and ok_a,
			"sent": sent,
			"ack": matched_ack,
			"view": _table_view_log.back() if _table_view_log.size() > before_view else k.get_harbor_tabletop_state().get("active_view", {}),
			"view_count": _table_view_log.size(),
			"ack_count": _table_action_ack_log.size(),
			"errors": _server_errors_log.slice(before_err),
		}

	if op == "wait_table_action_ack":
		var req_id := String(cmd.get("req_id", ""))
		var after_idx := int(cmd.get("after_index", 0))
		var ok_wa := await _wait_until(func() -> bool:
			for i in range(maxi(0, after_idx), _table_action_ack_log.size()):
				var am := _table_action_ack_log[i]
				if req_id.is_empty() or String(am.get("req_id", "")) == req_id:
					return true
			return false
		, float(cmd.get("timeout_s", 8.0)))
		var matched_ack: Dictionary = {}
		for i in range(_table_action_ack_log.size() - 1, maxi(0, after_idx) - 1, -1):
			var am := _table_action_ack_log[i]
			if req_id.is_empty() or String(am.get("req_id", "")) == req_id:
				matched_ack = am.duplicate(true)
				break
		return {
			"ok": ok_wa,
			"ack": matched_ack,
			"ack_count": _table_action_ack_log.size(),
			"harbor_tabletop_state": k.get_harbor_tabletop_state(),
		}

	if op == "human_takeover_and_act":
		var tid := String(cmd.get("table_id", ""))
		var seat_id := String(cmd.get("seat_id", "seat_0"))
		var also_act := bool(cmd.get("also_act", false))
		var before_ack := _table_action_ack_log.size()
		var before_view := _table_view_log.size()
		if also_act:
			var act: Dictionary = (cmd.get("action", {}) as Dictionary).duplicate(true)
			var req_id := String(act.get("req_id", ""))
			k._on_tabletop_action_requested(tid, act)
			var ok_h := await _wait_until(func() -> bool:
				for i in range(before_ack, _table_action_ack_log.size()):
					if req_id.is_empty() or String(_table_action_ack_log[i].get("req_id", "")) == req_id:
						return true
				return false
			, float(cmd.get("timeout_s", 8.0)))
			var matched_ack: Dictionary = {}
			for i in range(before_ack, _table_action_ack_log.size()):
				if req_id.is_empty() or String(_table_action_ack_log[i].get("req_id", "")) == req_id:
					matched_ack = _table_action_ack_log[i].duplicate(true)
					break
			if bool(matched_ack.get("ok", false)):
				await _wait_until(func() -> bool:
					return _table_view_log.size() > before_view
				, 2.0)
			return {
				"ok": ok_h and bool(matched_ack.get("ok", false)),
				"control_gen": int(k._harbor_table_control_gen),
				"ack": matched_ack,
				"view": _table_view_log.back() if _table_view_log.size() > before_view else {},
				"harbor_tabletop_state": k.get_harbor_tabletop_state(),
			}
		else:
			k._on_tabletop_takeover_requested(tid, seat_id)
			await process_frame
			return {
				"ok": true,
				"control_gen": int(k._harbor_table_control_gen),
				"harbor_tabletop_state": k.get_harbor_tabletop_state(),
			}

	if op == "simulate_ws_drop_and_wait_resume":
		var w_before := _welcome_log.size()
		var v_before := _table_view_log.size()
		if k.harbor_net._ws != null:
			# Unexpected disconnect (no bye) -> server 50s grace -> 1s auto reconnect!
			k.harbor_net._intentional_close = false
			k.harbor_net._ws.close(1001, "sim_drop")
		var ok_res := await _wait_until(func() -> bool:
			return _welcome_log.size() > w_before and k.harbor_net.is_connected_online() and _table_view_log.size() > v_before
		, float(cmd.get("timeout_s", 14.0)))
		for _i in range(4):
			await process_frame
		var last_w: Dictionary = _welcome_log.back() if _welcome_log.size() > w_before else {}
		var restored_v: Dictionary = _table_view_log.back() if _table_view_log.size() > v_before else {}
		return {
			"ok": ok_res,
			"resumed": bool(last_w.get("resumed", false)),
			"welcome": last_w,
			"restored_view": restored_v,
			"is_in_harbor_cafe": bool(k.is_in_harbor_cafe()),
			"zone": String(k.harbor_net.last_sent_zone),
			"harbor_tabletop_state": k.get_harbor_tabletop_state(),
		}

	if op == "send_table_leave":
		var tid := String(cmd.get("table_id", ""))
		var before_lv := _table_left_log.size()
		var sent: bool = k.harbor_net.send_table_leave(tid)
		var ok_lv := await _wait_until(func() -> bool:
			return _table_left_log.size() > before_lv
		, float(cmd.get("timeout_s", 6.0)))
		return {"ok": sent and ok_lv, "left_log": _table_left_log.slice(before_lv)}

	if op == "drop_tabletop_gift":
		var box_id := String(cmd.get("box_id", IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID))
		var gx := int(cmd.get("gx", 52))
		var gz := int(cmd.get("gz", 58))
		var iid := IsleUgcRegistryScript.tabletop_box_item_id(box_id)
		var slot := _find_pocket_slot(k, iid, -1)
		if slot < 0:
			slot = _find_pocket_slot(k, iid, 0)
		if slot < 0:
			return {"ok": false, "reason": "tabletop_item_not_in_pockets", "item_id": iid, "pockets": _summarize_pockets(k)}
		var bset: Dictionary = k.ugc_registry.get_tabletop_box_bundle_set(box_id)
		if bool(cmd.get("force_fresh_upload", true)) and bool(bset.get("ok", false)):
			var base: String = k.harbor_net.active_base_url
			for hk in (bset.get("blobs", {}) as Dictionary).keys():
				k.harbor_net._uploaded_hashes.erase("%s|%s" % [base, String(hk)])
		var before_up := _blob_uploaded_log.size()
		var before_drop := _drops_spawned_log.size()
		var before_err := _server_errors_log.size()
		var res: Dictionary = k.harbor_shared_items.drop_gift_from_pocket(slot, k.get_player_cell(), Vector2i(0, 1), Vector2i(gx, gz))
		if not bool(res.get("ok", false)):
			return {"ok": false, "res": res, "errors": _server_errors_log.slice(before_err)}
		var cdid := String(res.get("client_drop_id", ""))
		var ok_d := await _wait_until(func() -> bool:
			if _server_errors_log.size() > before_err:
				return true
			for i in range(before_drop, _drops_spawned_log.size()):
				if String(_drops_spawned_log[i].get("client_drop_id", "")) == cdid:
					return true
			return false
		, float(cmd.get("timeout_s", 12.0)))
		var drop_payload: Dictionary = {}
		for i in range(before_drop, _drops_spawned_log.size()):
			if String(_drops_spawned_log[i].get("client_drop_id", "")) == cdid:
				drop_payload = _drops_spawned_log[i].duplicate(true)
				break
		return {
			"ok": ok_d and not drop_payload.is_empty() and _server_errors_log.size() == before_err,
			"drop_uid": String(drop_payload.get("drop_uid", "")),
			"client_drop_id": cdid,
			"drop_payload": drop_payload,
			"blob_uploads": _blob_uploaded_log.slice(before_up),
			"escrow_count": int(k.nook_miles.count_harbor_escrow()),
			"errors": _server_errors_log.slice(before_err),
		}

	if op == "wait_drop":
		var duid := String(cmd.get("drop_uid", ""))
		var ok_wd := await _wait_until(func() -> bool:
			for d in k.harbor_shared_items.get_ground_drops_copy():
				if String(d.get("drop_uid", "")) == duid:
					return true
			return false
		, float(cmd.get("timeout_s", 8.0)))
		return {"ok": ok_wd, "ground_drops": k.harbor_shared_items.get_ground_drops_copy()}

	if op == "claim_tabletop_gift":
		var duid := String(cmd.get("drop_uid", ""))
		var expect_box_id := String(cmd.get("expect_box_id", IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID))
		var before_cl := _drops_claimed_log.size()
		var before_br := _blob_ready_log.size()
		var before_bf := _blob_failed_log.size()
		var before_err := _server_errors_log.size()
		# Clear any pre-cached blobs for expect_box_id if requested so real HTTP GET /blob/:hash is proven!
		if bool(cmd.get("clear_blob_cache", true)):
			k.harbor_net._blob_cache.clear()
			k.harbor_net._blob_lru.clear()
		var res: Dictionary = k.harbor_shared_items.claim_ground_drop(duid, k.get_player_cell())
		var my_fp := String(k.harbor_identity.fp_id).to_lower()
		var settled := await _wait_until(func() -> bool:
			for i in range(before_cl, _drops_claimed_log.size()):
				if String(_drops_claimed_log[i].get("drop_uid", "")) == duid:
					return true
			for j in range(before_err, _server_errors_log.size()):
				var se := _server_errors_log[j]
				if String(se.get("drop_uid", "")) == duid or String(se.get("code", "")) in ["already_claimed", "drop_not_found"]:
					return true
			return false
		, float(cmd.get("timeout_s", 8.0)))
		var won := false
		var claim_msg: Dictionary = {}
		for i in range(before_cl, _drops_claimed_log.size()):
			var cm := _drops_claimed_log[i]
			if String(cm.get("drop_uid", "")) == duid:
				claim_msg = cm.duplicate(true)
				if String(cm.get("claimer_fp", "")).to_lower() == my_fp:
					won = true
				break
		# Wait for asynchronous HTTP GET /blob/:hash downloads + tabletop gift box restoration!
		var restored := false
		if won:
			restored = await _wait_until(func() -> bool:
				if not k.harbor_shared_items.get_pending_tabletop_gift_downloads().is_empty():
					return false
				for si in range(int(k.pockets.capacity)):
					var sd: Dictionary = k.pockets.get_slot(si) as Dictionary
					var m: Variant = sd.get("meta", {})
					if m is Dictionary:
						var tbid := String((m as Dictionary).get("tabletop_box_id", ""))
						if not tbid.is_empty() and (expect_box_id.is_empty() or tbid == expect_box_id or tbid.begins_with(expect_box_id + "_gift_")):
							return true
				return false
			, float(cmd.get("download_timeout_s", 12.0)))
			for _i in range(4):
				await process_frame
		var gift_slot: Dictionary = {}
		var local_box_id := ""
		for si in range(int(k.pockets.capacity)):
			var sd: Dictionary = k.pockets.get_slot(si) as Dictionary
			var m: Variant = sd.get("meta", {})
			if m is Dictionary:
				var tbid := String((m as Dictionary).get("tabletop_box_id", ""))
				if not tbid.is_empty() and (expect_box_id.is_empty() or tbid == expect_box_id or tbid.begins_with(expect_box_id + "_gift_")):
					gift_slot = sd.duplicate(true)
					local_box_id = tbid
					break
		var box_meta: Dictionary = k.ugc_registry.get_tabletop_box_meta(local_box_id) if not local_box_id.is_empty() else {}
		var bset_chk: Dictionary = k.ugc_registry.get_tabletop_box_bundle_set(local_box_id) if not local_box_id.is_empty() else {}
		var asm_box: Dictionary = bset_chk.get("assembled_box", {}) as Dictionary if bool(bset_chk.get("ok", false)) else {}
		var asm_board: Dictionary = asm_box.get("board", {}) as Dictionary if asm_box.get("board") is Dictionary else {}
		var asm_sketches: Dictionary = asm_board.get("inline_sketches", asm_board.get("sketches", {})) as Dictionary if (asm_board.get("inline_sketches") is Dictionary or asm_board.get("sketches") is Dictionary) else {}
		var asm_instances: Array = asm_board.get("inline_instances", asm_board.get("instances", [])) as Array if (asm_board.get("inline_instances") is Array or asm_board.get("instances") is Array) else []
		var asm_stops: Array = asm_board.get("stops", []) as Array if asm_board.get("stops") is Array else []
		return {
			"ok": settled and won and restored,
			"claim_call": res,
			"won": won,
			"restored": restored,
			"claim_msg": claim_msg,
			"local_box_id": local_box_id,
			"expect_box_id": expect_box_id,
			"gift_slot": gift_slot,
			"box_meta": box_meta,
			"assembled_ok": bool(bset_chk.get("ok", false)),
			"assembled_sketches_count": asm_sketches.size(),
			"assembled_instances_count": asm_instances.size(),
			"assembled_stops_count": asm_stops.size(),
			"has_camp_stool": k.pockets.count_item("furn_camp_stool") > 0,
			"pending_downloads": k.harbor_shared_items.get_pending_tabletop_gift_downloads(),
			"blob_ready_log": _blob_ready_log.slice(before_br),
			"blob_failed_log": _blob_failed_log.slice(before_bf),
			"errors": _server_errors_log.slice(before_err),
			"pockets": _summarize_pockets(k),
		}

	if op == "open_tabletop_hub_lobby":
		var box_id := String(cmd.get("box_id", IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID))
		k.open_tabletop_hub(box_id)
		k._harbor_table_ui_requested = true
		var tm: Control = k.ui_root.tabletop_modal
		tm.adapt_to_viewport(Vector2(1280.0, 720.0))
		await process_frame
		return {
			"ok": bool(tm.is_open) and String(tm.screen_mode) == "lobby",
			"is_open": bool(tm.is_open),
			"screen_mode": String(tm.screen_mode),
			"hit_keys": tm._hit_rects.keys(),
		}

	if op == "ui_lobby_open_table":
		var box_id := String(cmd.get("box_id", IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID))
		var game_id := String(cmd.get("game_id", IsleTabletopStarterScript.GAME_HARBOR_SECRET_CARDS))
		var play_mode := String(cmd.get("play_mode", "rules"))
		var tm: Control = k.ui_root.tabletop_modal
		if tm == null or not bool(tm.is_open) or String(tm.screen_mode) != "lobby":
			return {"ok": false, "reason": "modal_not_in_lobby", "screen_mode": String(tm.screen_mode) if tm != null else ""}
		tm.adapt_to_viewport(Vector2(1280.0, 720.0))
		await process_frame
		# Select box if needed via real UI hitbox
		for hk in tm._hit_rects.keys():
			var hks := String(hk)
			if hks.begins_with("box_") and String((tm._hit_payloads.get(hks, {}) as Dictionary).get("box_id", "")) == box_id:
				tm._handle_click((tm._hit_rects[hks] as Rect2).get_center())
				await process_frame
				break
		# Select game_id via real UI hitbox
		for hk2 in tm._hit_rects.keys():
			var hks2 := String(hk2)
			if hks2.begins_with("pick_game_") and String((tm._hit_payloads.get(hks2, {}) as Dictionary).get("game_id", "")) == game_id:
				tm._handle_click((tm._hit_rects[hks2] as Rect2).get_center())
				await process_frame
				break
		var mode_btn := "mode_free" if play_mode == "free" else "mode_rules"
		if tm._hit_rects.has(mode_btn):
			tm._handle_click((tm._hit_rects[mode_btn] as Rect2).get_center())
			await process_frame
		var before_up := _blob_uploaded_log.size()
		var before_open := _table_opened_log.size()
		var before_view := _table_view_log.size()
		var before_err := _server_errors_log.size()
		if not tm._hit_rects.has("open_or_resume"):
			return {"ok": false, "reason": "open_or_resume_missing", "hit_keys": tm._hit_rects.keys()}
		tm._handle_click((tm._hit_rects["open_or_resume"] as Rect2).get_center())
		var settled := await _wait_until(func() -> bool:
			if _server_errors_log.size() > before_err:
				return true
			return _table_opened_log.size() > before_open and _table_view_log.size() > before_view
		, float(cmd.get("timeout_s", 15.0)))
		await process_frame
		tm._compute_layout()
		var opened_tbl: Dictionary = _table_opened_log.back() if _table_opened_log.size() > before_open else {}
		var view_d: Dictionary = _table_view_log.back() if _table_view_log.size() > before_view else {}
		return {
			"ok": settled and not opened_tbl.is_empty() and not view_d.is_empty() and _server_errors_log.size() == before_err,
			"table_id": String(opened_tbl.get("table_id", view_d.get("table_id", ""))),
			"table_summary": opened_tbl,
			"view": view_d,
			"blob_uploads": _blob_uploaded_log.slice(before_up),
			"errors": _server_errors_log.slice(before_err),
			"screen_mode": String(tm.screen_mode),
			"active_table_id": String(tm._active_table_id),
			"hit_keys": tm._hit_rects.keys(),
		}

	if op == "ui_close_and_reopen_hub":
		var tm: Control = k.ui_root.tabletop_modal
		if tm != null and bool(tm.is_open):
			tm.close_modal(true)
			await process_frame
		k.open_tabletop_hub()
		tm = k.ui_root.tabletop_modal
		tm.adapt_to_viewport(Vector2(1280.0, 720.0))
		await process_frame
		return {
			"ok": bool(tm.is_open),
			"is_open": bool(tm.is_open),
			"screen_mode": String(tm.screen_mode),
			"active_table_id": String(tm._active_table_id),
			"hit_keys": tm._hit_rects.keys(),
		}

	if op == "ui_lobby_invite_peer":
		var target_fp := String(cmd.get("target_fp", "")).strip_edges().to_lower()
		var tm: Control = k.ui_root.tabletop_modal
		if tm == null or not bool(tm.is_open) or String(tm.screen_mode) != "lobby":
			return {"ok": false, "reason": "modal_not_in_lobby", "screen_mode": String(tm.screen_mode) if tm != null else ""}
		tm._compute_layout()
		var invite_key := ""
		for hk in tm._hit_rects.keys():
			var hks := String(hk)
			if hks.begins_with("invite_peer_"):
				var pl: Dictionary = tm._hit_payloads.get(hks, {}) as Dictionary
				if target_fp.is_empty() or String(pl.get("id", "")).strip_edges().to_lower() == target_fp:
					invite_key = hks
					break
		if invite_key.is_empty():
			return {"ok": false, "reason": "invite_peer_button_missing", "target_fp": target_fp, "hit_keys": tm._hit_rects.keys(), "invitable_peers": tm._invitable_peers}
		var before_ack := _table_invite_ack_log.size()
		var before_err := _server_errors_log.size()
		tm._handle_click((tm._hit_rects[invite_key] as Rect2).get_center())
		var ok_inv := await _wait_until(func() -> bool:
			return _table_invite_ack_log.size() > before_ack or _server_errors_log.size() > before_err
		, float(cmd.get("timeout_s", 8.0)))
		return {
			"ok": ok_inv and _table_invite_ack_log.size() > before_ack and _server_errors_log.size() == before_err,
			"clicked_key": invite_key,
			"ack": _table_invite_ack_log.back() if _table_invite_ack_log.size() > before_ack else {},
			"errors": _server_errors_log.slice(before_err),
		}

	if op == "ui_lobby_start_match":
		var tid := String(cmd.get("table_id", ""))
		var tm: Control = k.ui_root.tabletop_modal
		if tm == null or not bool(tm.is_open) or String(tm.screen_mode) != "lobby":
			return {"ok": false, "reason": "modal_not_in_lobby", "screen_mode": String(tm.screen_mode) if tm != null else ""}
		tm._compute_layout()
		if not tm._hit_rects.has("start_lobby_match"):
			return {"ok": false, "reason": "start_lobby_match_missing", "hit_keys": tm._hit_rects.keys()}
		var before_view := _table_view_log.size()
		var before_err := _server_errors_log.size()
		tm._handle_click((tm._hit_rects["start_lobby_match"] as Rect2).get_center())
		var ok_st := await _wait_until(func() -> bool:
			if _server_errors_log.size() > before_err:
				return true
			for i in range(before_view, _table_view_log.size()):
				var v := _table_view_log[i]
				if (tid.is_empty() or String(v.get("table_id", "")) == tid) and String(v.get("status", "")) == "playing":
					return true
			return false
		, float(cmd.get("timeout_s", 8.0)))
		await process_frame
		var latest_v: Dictionary = _table_view_log.back() if _table_view_log.size() > before_view else {}
		return {
			"ok": ok_st and String(latest_v.get("status", "")) == "playing" and _server_errors_log.size() == before_err,
			"view": latest_v,
			"view_count": _table_view_log.size(),
			"screen_mode": String(tm.screen_mode),
			"errors": _server_errors_log.slice(before_err),
		}

	if op == "create_tidebridge_remix_in_pocket":
		var remix_id := String(cmd.get("remix_box_id", "box_tidebridge_e2e_rmx"))
		k.ensure_starter_tabletop_box_available()
		var st_bset: Dictionary = k.ugc_registry.get_tabletop_box_bundle_set(IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID)
		var parent_hash := String(st_bset.get("manifest_hash", ""))
		var my_fp := String(k._get_local_tabletop_player_id())
		var my_nm := String(k._get_local_tabletop_display_name())
		var rmx_build: Dictionary = IsleTabletopSchemaScript.build_remix_manifest(st_bset["manifest"] as Dictionary, {
			"box_id": remix_id,
			"title": "潮桥湾·清风改",
			"summary": "海港二创实测版本",
		}, my_fp, my_nm)
		if not bool(rmx_build.get("ok", false)):
			return {"ok": false, "reason": "build_remix_failed", "detail": rmx_build}
		var save_r: Dictionary = k.session.commit_op("e2e", "save_e2e_remix", func() -> Dictionary:
			return k.ugc_registry.remix_tabletop_box(IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID, rmx_build["manifest"] as Dictionary, my_fp, my_nm, 2)
		)
		if not bool(save_r.get("ok", false)):
			return {"ok": false, "reason": "save_remix_failed", "detail": save_r}
		k.ugc_registry.ensure_tabletop_box_runtime_item(remix_id)
		var grant_r: Dictionary = k.grant_tabletop_box_to_pocket(remix_id)
		var rmx_meta: Dictionary = k.ugc_registry.get_tabletop_box_meta(remix_id)
		var rmx_bset: Dictionary = k.ugc_registry.get_tabletop_box_bundle_set(remix_id)
		var rmx_blobs: Dictionary = rmx_bset.get("blobs", {}) as Dictionary
		var blob_hashes: Array[String] = []
		for hk in rmx_blobs.keys():
			blob_hashes.append(String(hk))
		# Clear upload cache so real PUT /blob/:hash (including parent_hash!) is forced with NO manual pre-upload!
		var base_u: String = k.harbor_net.active_base_url
		for h_clr in blob_hashes:
			k.harbor_net._uploaded_hashes.erase("%s|%s" % [base_u, h_clr])
		return {
			"ok": bool(grant_r.get("ok", false)) and bool(rmx_bset.get("ok", false)),
			"remix_box_id": remix_id,
			"parent_hash": parent_hash,
			"manifest_hash": String(rmx_bset.get("manifest_hash", "")),
			"meta_source_manifest_hash": String(rmx_meta.get("source_manifest_hash", "")),
			"bset_source_manifest_hash": String(rmx_bset.get("source_manifest_hash", "")),
			"bset_has_parent_blob": rmx_blobs.has(parent_hash),
			"blob_hashes": blob_hashes,
		}

	if op == "inspect_tabletop_modal":
		var is_mounted := k.ui_root != null and k.ui_root._tabletop_modal != null and is_instance_valid(k.ui_root._tabletop_modal)
		if not is_mounted:
			return {"ok": true, "mounted": false, "is_open": false, "screen_mode": ""}
		var tm: Control = k.ui_root.tabletop_modal
		tm._compute_layout()
		return {
			"ok": true,
			"mounted": true,
			"is_open": bool(tm.is_open),
			"screen_mode": String(tm.screen_mode),
			"active_table_id": String(tm._active_table_id),
			"hit_keys": tm._hit_rects.keys(),
			"pending_action_kind": String(tm._pending_action_kind),
			"my_hand_count": (tm._active_view.get("my_hand", []) as Array).size() if tm._active_view.get("my_hand") is Array else 0,
		}

	if op == "ui_play_targeted_player_card":
		var tid := String(cmd.get("table_id", ""))
		var tm: Control = k.ui_root.tabletop_modal
		if tm == null or not bool(tm.is_open) or String(tm.screen_mode) != "play":
			return {"ok": false, "reason": "modal_not_in_play", "screen_mode": String(tm.screen_mode) if tm != null else ""}
		tm.adapt_to_viewport(Vector2(1280.0, 720.0))
		await process_frame

		# Ensure Host has a player-targeted card in hand (draw via real UI quick_draw if needed, up to 4 times)
		var find_player_card_idx := func() -> int:
			var hand_a: Array = tm._active_view.get("my_hand", []) as Array if tm._active_view.get("my_hand") is Array else []
			for i in range(hand_a.size()):
				if hand_a[i] is Dictionary and String((hand_a[i] as Dictionary).get("target_kind", "none")) == "player":
					return i
			return -1

		var card_idx: int = int(find_player_card_idx.call())
		var draws_done := 0
		while card_idx < 0 and draws_done < 4:
			var before_v_d := _table_view_log.size()
			var before_ack_d := _table_action_ack_log.size()
			tm._compute_layout()
			if not tm._hit_rects.has("quick_draw"):
				break
			tm._handle_click((tm._hit_rects["quick_draw"] as Rect2).get_center())
			await _wait_until(func() -> bool:
				return _table_view_log.size() > before_v_d and _table_action_ack_log.size() > before_ack_d
			, 6.0)
			await process_frame
			draws_done += 1
			card_idx = int(find_player_card_idx.call())

		if card_idx < 0:
			return {"ok": false, "reason": "no_player_targeted_card_in_hand", "draws_done": draws_done, "my_hand": tm._active_view.get("my_hand", [])}

		# Step 1: Click the real targeted card button in IsleTabletopModal!
		tm._dock_scroll = 0.0
		tm._compute_layout()
		var card_key := "hand_card_%d" % card_idx
		if not tm._hit_rects.has(card_key):
			return {"ok": false, "reason": "card_hitbox_missing", "card_key": card_key, "hit_keys": tm._hit_rects.keys()}
		var card_payload: Dictionary = (tm._hit_payloads.get(card_key, {}) as Dictionary).duplicate(true)
		tm._handle_click((tm._hit_rects[card_key] as Rect2).get_center())
		await process_frame

		# Step 2: Verify seat target buttons (`target_player_*`) were generated cleanly with ZERO SCRIPT ERROR!
		var target_keys: Array[String] = []
		var opp_target_key := ""
		var my_seat := String(tm._get_my_seat_id())
		for hk in tm._hit_rects.keys():
			var hks := String(hk)
			if hks.begins_with("target_player_"):
				target_keys.append(hks)
				var tp: Dictionary = tm._hit_payloads.get(hks, {}) as Dictionary
				var t_sid := String(tp.get("seat_id", ""))
				if not t_sid.is_empty() and t_sid != my_seat and opp_target_key.is_empty():
					opp_target_key = hks
		if opp_target_key.is_empty() and not target_keys.is_empty():
			opp_target_key = target_keys[0]
		if target_keys.size() < 2 or opp_target_key.is_empty():
			return {
				"ok": false,
				"reason": "seat_target_buttons_missing",
				"target_keys": target_keys,
				"hit_keys": tm._hit_rects.keys(),
			}

		# Step 3: Click the opponent seat target button through real modal UI & wait for server ACK + view!
		var chosen_target_seat := String((tm._hit_payloads.get(opp_target_key, {}) as Dictionary).get("seat_id", ""))
		var before_ack := _table_action_ack_log.size()
		var before_view := _table_view_log.size()
		var rev_before := int(tm._active_view.get("state_rev", 0))
		tm._handle_click((tm._hit_rects[opp_target_key] as Rect2).get_center())
		var ok_play := await _wait_until(func() -> bool:
			return _table_action_ack_log.size() > before_ack and _table_view_log.size() > before_view
		, float(cmd.get("timeout_s", 8.0)))
		await process_frame
		var ack_d: Dictionary = _table_action_ack_log.back() if _table_action_ack_log.size() > before_ack else {}
		var view_d: Dictionary = _table_view_log.back() if _table_view_log.size() > before_view else {}
		return {
			"ok": ok_play and bool(ack_d.get("ok", false)) and int(view_d.get("state_rev", 0)) > rev_before,
			"card_name": String(card_payload.get("name", "")),
			"card_uid": String(card_payload.get("card_uid", "")),
			"target_keys": target_keys,
			"chosen_target_seat": chosen_target_seat,
			"draws_done": draws_done,
			"rev_before": rev_before,
			"rev_after": int(view_d.get("state_rev", 0)),
			"control_gen": int(k._harbor_table_control_gen),
			"ack": ack_d,
			"view": view_d,
		}

	if op == "inspect_state":
		return {
			"ok": true,
			"fp_id": String(k.harbor_identity.fp_id) if k.harbor_identity != null else "",
			"room_id": String(k.harbor_net.current_room_id),
			"zone": String(k.harbor_net.last_sent_zone),
			"is_in_harbor_cafe": bool(k.is_in_harbor_cafe()),
			"harbor_tabletop_state": k.get_harbor_tabletop_state(),
			"view_count": _table_view_log.size(),
			"last_view": _table_view_log.back() if not _table_view_log.is_empty() else {},
			"ack_count": _table_action_ack_log.size(),
			"errors": _server_errors_log.duplicate(true),
			"pockets": _summarize_pockets(k),
		}

	if op == "quit":
		return {"ok": true}

	return {"ok": false, "reason": "unknown_op:%s" % op}
