extends SceneTree
## Multi-Client Real IsleKernel Headless E2E Driver for `tools/verify_harbor_multiplayer_e2e.py`.
## Boots a complete real MainValleyV3 + IsleKernel inside an isolated save directory and communicates
## with the Python test orchestrator via atomic JSON files in `--cmd-dir=<dir>` (cmd_<seq>.json -> ack_<seq>.json).
## NEVER touches real host saves, real credentials, or external networks.

const MAIN_SCRIPT_PATH: String = "res://scripts/main_valley_v3.gd"
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleMysteryTourScript = preload("res://scripts/isle/facilities/isle_mystery_tour.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleHarborPeersScript = preload("res://scripts/isle/social/isle_harbor_peers.gd")
const VoxelBridgeScript = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")

var _role: String = "client"
var _player_name: String = "麦麦"
var _home_name: String = "青草岛"
var _is_lake: bool = false
var _hair_hex: String = "#D96846"
var _top_style: int = 0
var _top_dye: String = ""
var _title_prefix: String = ""
var _title_suffix: String = ""
var _harbor_url: String = ""
var _gateway_port: int = 0
var _save_dir: String = ""
var _cmd_dir: String = ""
var _resume_only: bool = false

var _chats_log: Array[Dictionary] = []
var _murmurs_log: Array[Dictionary] = []
var _peer_moves_log: Array[Dictionary] = []
var _peer_fish_log: Array[Dictionary] = []
var _furn_placed_log: Array[Dictionary] = []
var _furn_stowed_log: Array[Dictionary] = []
var _drops_spawned_log: Array[Dictionary] = []
var _drops_claimed_log: Array[Dictionary] = []
var _server_errors_log: Array[Dictionary] = []
var _state_acks_log: Array[Dictionary] = []
var _welcome_log: Array[Dictionary] = []
var _photo_countdowns_log: Array[Dictionary] = []
var _polaroids_captured_log: Array[Dictionary] = []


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
		elif a.begins_with("--title-prefix="):
			_title_prefix = a.substr("--title-prefix=".length())
		elif a.begins_with("--title-suffix="):
			_title_suffix = a.substr("--title-suffix=".length())
		elif a.begins_with("--harbor-url="):
			_harbor_url = a.substr("--harbor-url=".length())
		elif a.begins_with("--gateway-port="):
			_gateway_port = int(a.substr("--gateway-port=".length()))
		elif a.begins_with("--save-dir="):
			_save_dir = a.substr("--save-dir=".length())
		elif a.begins_with("--cmd-dir="):
			_cmd_dir = a.substr("--cmd-dir=".length())
		elif a == "--resume-only":
			_resume_only = true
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


func _wait_until(pred: Callable, timeout_s: float = 8.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(pred.call()):
			return true
		await process_frame
	return bool(pred.call())


func _find_pocket_slot(k: Node, iid: String, want_gift: int = 0) -> int:
	## want_gift: 0=any, 1=only harbor_gift, -1=only non-gift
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
		push_error("[HARBOR_E2E] Missing --save-dir or --cmd-dir")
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

	var gw_token := ""
	var pre_map_checksum := ""
	var pre_docs_checksum := ""
	var local_appearance_hash := ""

	if not _resume_only:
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

		# Give starter Harbor pass miles + bells (for Phase 5 cafe takeout) + rod + furniture + apples
		k.session.commit_op("e2e", "seed_harbor_kit", func() -> Dictionary:
			k.wallet.add_miles(3000)
			k.wallet.credit_bells(2500, true)
			k.pockets.add_item("tool_flimsy_rod", 1)
			k.pockets.add_item("furn_camp_stool", 1)
			k.pockets.add_item("furn_armchair_coral", 1)
			k.pockets.add_item("furn_bookshelf", 1)
			k.pockets.add_item("furn_wooden_chair", 1)
			k.pockets.add_item("fruit_apple", 2)
			return {"ok": true}
		)
		k._on_stop_redeem_miles("harbor_pass")
		if not _title_prefix.is_empty():
			if not k.nook_miles.unlocked_prefixes.has(_title_prefix):
				k.nook_miles.unlocked_prefixes.append(_title_prefix)
			k.nook_miles.equipped_prefix = _title_prefix
		if not _title_suffix.is_empty():
			if not k.nook_miles.unlocked_suffixes.has(_title_suffix):
				k.nook_miles.unlocked_suffixes.append(_title_suffix)
			k.nook_miles.equipped_suffix = _title_suffix

		# Apply distinct custom VoxelPaintBook per client so /blob/:hash upload/download & hydration is 100% real!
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
		var pb_pack: Dictionary = k.harbor_net.compute_blob_hash_and_bytes(book.to_voxel_dict(false))
		local_appearance_hash = String(pb_pack.get("hash", ""))

		if _gateway_port > 0 and k.resident_gateway != null:
			var tok_r: Dictionary = k.resident_gateway.issue_credential("clover")
			gw_token = String(tok_r.get("token", ""))

		k.session.flush_pending_save(false, "e2e_init")
		pre_map_checksum = IsleMysteryTourScript._fast_tile_map_digest(k.tile_map)
		pre_docs_checksum = IsleSaveScript.canonical_checksum(k.villagers.documents)

	# Wire observation listeners on live harbor_net signals
	if k.harbor_net != null:
		k.harbor_net.chat_received.connect(func(m: Dictionary) -> void: _chats_log.append(m.duplicate(true)))
		k.harbor_net.murmur_received.connect(func(m: Dictionary) -> void: _murmurs_log.append(m.duplicate(true)))
		k.harbor_net.peer_move.connect(func(m: Dictionary) -> void: _peer_moves_log.append(m.duplicate(true)))
		k.harbor_net.peer_fish.connect(func(m: Dictionary) -> void: _peer_fish_log.append(m.duplicate(true)))
		k.harbor_net.furn_placed.connect(func(f: Dictionary) -> void: _furn_placed_log.append(f.duplicate(true)))
		k.harbor_net.furn_stowed.connect(func(u: String, o: String) -> void: _furn_stowed_log.append({"uid": u, "owner_fp": o}))
		k.harbor_net.drop_spawned.connect(func(d: Dictionary) -> void: _drops_spawned_log.append(d.duplicate(true)))
		k.harbor_net.drop_claimed.connect(func(m: Dictionary) -> void: _drops_claimed_log.append(m.duplicate(true)))
		k.harbor_net.server_error.connect(func(m: Dictionary) -> void: _server_errors_log.append(m.duplicate(true)))
		k.harbor_net.state_ack.connect(func(m: Dictionary) -> void: _state_acks_log.append(m.duplicate(true)))
		k.harbor_net.welcome_received.connect(func(m: Dictionary) -> void: _welcome_log.append(m.duplicate(true)))
		k.harbor_net.photo_countdown_received.connect(func(m: Dictionary) -> void: _photo_countdowns_log.append(m.duplicate(true)))
	if k.ui_root != null:
		k.ui_root.camera_polaroid_captured.connect(func(pi: Dictionary) -> void: _polaroids_captured_log.append(pi.duplicate(true)))

	var ready_payload := {
		"ok": true,
		"role": _role,
		"resume_only": _resume_only,
		"player_name": String(k.onboarding.player_name),
		"home_name": String(k.onboarding.island_name),
		"is_lake": bool(k.tile_map.is_lake()),
		"is_on_harbor": bool(k.is_on_harbor()),
		"harbor_pass_unlocked": bool(k.nook_stop.has_harbor_pass(k.pockets, k.home)),
		"appearance_hash": local_appearance_hash,
		"gateway_port": _gateway_port,
		"gateway_token": gw_token,
		"pre_map_checksum": pre_map_checksum,
		"pre_docs_checksum": pre_docs_checksum,
		"escrow_count": int(k.nook_miles.count_harbor_escrow()),
		"pockets": _summarize_pockets(k),
		"storage_count": int(k.home.storage_items.size()),
	}
	_write_json_atomic(_cmd_dir.path_join("ready.json"), ready_payload)
	print("HARBOR_E2E_READY %s" % _role)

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
		var ack: Dictionary = await _execute_op(k, op, cmd, pre_map_checksum, pre_docs_checksum)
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


func _execute_op(k: Node, op: String, cmd: Dictionary, pre_map_cs: String, pre_docs_cs: String) -> Dictionary:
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
			"room_id": String(k.harbor_net.current_room_id),
			"display_label": String(k.harbor_net.display_label),
			"is_private": bool(k.harbor_net.is_private_room),
			"server_time_offset_sec": int(k.harbor_excursion.server_time_offset_sec),
			"uploaded_hashes": k.harbor_net._uploaded_hashes.size(),
			"peer_count": int(k.harbor_peers.get_peer_count()),
			"room_cap": int(k.harbor_net.room_cap),
			"room_soft_cap": int(k.harbor_net.room_soft_cap),
			"max_remote_peers": int(k.harbor_peers.max_remote_peers),
			"overlay_pill": String(k.ui_root.harbor_overlay.get_route_pill_text()),
			"net_state": String(k.harbor_net.net_state),
			"offline_reason": String(k.harbor_net.offline_reason),
			"last_disconnect_reason": String(k.harbor_net.last_disconnect_reason),
			"base_url": String(k.harbor_net.active_base_url),
			"server_errors": _server_errors_log.duplicate(true),
		}

	if op == "switch_route":
		var mode := String(cmd.get("mode", "auto"))
		var ch_id := int(cmd.get("channel_id", 0))
		var code := String(cmd.get("passcode", ""))
		var exp_room := String(cmd.get("expect_room", ""))
		var sw: Dictionary = k.switch_harbor_route(mode, ch_id, code)
		var ok_sw := await _wait_until(func() -> bool:
			if not k.harbor_net.is_connected_online():
				return false
			if not exp_room.is_empty():
				return String(k.harbor_net.current_room_id) == exp_room
			return true
		, float(cmd.get("timeout_s", 10.0)))
		return {
			"ok": ok_sw,
			"switch_res": sw,
			"room_id": String(k.harbor_net.current_room_id),
			"display_label": String(k.harbor_net.display_label),
			"is_private": bool(k.harbor_net.is_private_room),
			"overlay_pill": String(k.ui_root.harbor_overlay.get_route_pill_text()),
			"peer_count": int(k.harbor_peers.get_peer_count()),
		}

	if op == "wait_peers":
		var exp_fps: Array = cmd.get("expected_fps", []) as Array
		var min_peers := int(cmd.get("min_peers", exp_fps.size()))
		var req_hyd := bool(cmd.get("require_hydrated", false))
		var ok_wp := await _wait_until(func() -> bool:
			if k.harbor_peers.get_peer_count() < min_peers:
				return false
			for fp_v in exp_fps:
				var fp := String(fp_v).strip_edges().to_lower()
				if not k.harbor_peers.has_peer(fp):
					return false
				if req_hyd and not bool(k.harbor_peers.get_peer_state(fp).get("is_custom_hydrated", false)):
					return false
			return true
		, float(cmd.get("timeout_s", 10.0)))
		return {
			"ok": ok_wp,
			"peer_count": int(k.harbor_peers.get_peer_count()),
			"peers": _summarize_peers(k),
		}

	if op == "start_walk":
		var cx := int(cmd.get("cx", 56))
		var cz := int(cmd.get("cz", 65))
		var hmap: Variant = k.harbor_excursion.harbor_map
		var hnav: Variant = k.harbor_excursion.harbor_nav
		var start_c: Vector2i = k.get_player_cell()
		var path_cells_out: Array = []
		if hnav != null and hnav.has_method("find_path_cells"):
			var pr: Dictionary = hnav.call("find_path_cells", start_c, Vector2i(cx, cz)) as Dictionary
			for cv in (pr.get("cells", []) as Array):
				var v2i := cv as Vector2i
				path_cells_out.append([v2i.x, v2i.y])
		k._stand_up_if_seated(true)
		var dst: Vector3 = hmap.cell_center_world(cx, cz) as Vector3
		k._dispatch_rimworld_action({"kind": "walk", "stand_pos": dst, "face_pos": dst})
		for _i in range(4):
			await process_frame
		k._sync_harbor_local_move(k.player_actor.current_anchor_pos, true)
		return {"ok": true, "path_cells": path_cells_out, "moving": bool(k.player_controller.is_moving())}

	if op == "stand_up":
		k._stand_up_if_seated(true)
		for _i in range(4):
			await process_frame
		return {"ok": true, "outdoor_seated": bool(k._outdoor_seated), "indoor_seated": bool(k._indoor_seated)}

	if op == "walk_to":
		var cx := int(cmd.get("cx", 50))
		var cz := int(cmd.get("cz", 56))
		var hmap: Variant = k.harbor_excursion.harbor_map
		var hnav: Variant = k.harbor_excursion.harbor_nav
		var start_c: Vector2i = k.get_player_cell()
		var path_cells_out: Array = []
		if hnav != null and hnav.has_method("find_path_cells"):
			var pr: Dictionary = hnav.call("find_path_cells", start_c, Vector2i(cx, cz)) as Dictionary
			for cv in (pr.get("cells", []) as Array):
				var v2i := cv as Vector2i
				path_cells_out.append([v2i.x, v2i.y])
		var dst: Vector3 = hmap.cell_center_world(cx, cz) as Vector3
		var prev_scale := Engine.time_scale
		Engine.time_scale = 3.0
		k._dispatch_rimworld_action({"kind": "walk", "stand_pos": dst, "face_pos": dst})
		var ok_w := await _wait_until(func() -> bool:
			return not k.player_controller.is_moving()
		, float(cmd.get("timeout_s", 8.0)))
		Engine.time_scale = prev_scale
		k._sync_harbor_local_move(k.player_actor.current_anchor_pos, false)
		for _i in range(4):
			await process_frame
		var pc: Vector2i = k.get_player_cell()
		return {"ok": ok_w, "cell": [pc.x, pc.y], "path_cells": path_cells_out, "last_sent": [k.harbor_net.last_sent_cx, k.harbor_net.last_sent_cz]}

	if op == "move_to_cell":
		var cx := int(cmd.get("cx", 50))
		var cz := int(cmd.get("cz", 56))
		k.teleport_player_to_cell(Vector2i(cx, cz))
		k._sync_harbor_local_move(k.player_actor.current_anchor_pos, false)
		for _i in range(4):
			await process_frame
		var pc: Vector2i = k.get_player_cell()
		return {"ok": true, "cell": [pc.x, pc.y], "last_sent": [k.harbor_net.last_sent_cx, k.harbor_net.last_sent_cz]}

	if op == "say":
		var txt := String(cmd.get("text", ""))
		var tfp := String(cmd.get("target_fp", ""))
		var r: Dictionary = k.harbor_player_say(txt, tfp)
		for _i in range(3):
			await process_frame
		return r

	if op == "wait_chat":
		var substr := String(cmd.get("substr", ""))
		var from_fp := String(cmd.get("from_fp", "")).strip_edges().to_lower()
		var ok_c := await _wait_until(func() -> bool:
			for m in _chats_log:
				var mfp := String(m.get("from_fp", "")).strip_edges().to_lower()
				if not from_fp.is_empty() and mfp != from_fp:
					continue
				if substr.is_empty() or String(m.get("text", "")).find(substr) >= 0:
					return true
			return false
		, float(cmd.get("timeout_s", 5.0)))
		var gw_lines: Array = k.resident_gateway.get_harbor_heard_lines_for_peer(from_fp) if (not from_fp.is_empty() and k.resident_gateway != null) else []
		var pcard: Dictionary = k.harbor_peers.build_peer_passport_info(from_fp, k.resident_gateway) if (not from_fp.is_empty() and k.harbor_peers != null) else {}
		return {
			"ok": ok_c,
			"earshot_overlay": k.ui_root.harbor_overlay.get_earshot_messages_copy(),
			"chats_log": _chats_log.duplicate(true),
			"gateway_heard_lines": gw_lines,
			"passport_heard_lines": pcard.get("heard_lines", []),
		}

	if op == "wait_murmur":
		var from_fp := String(cmd.get("from_fp", "")).strip_edges().to_lower()
		var min_cnt := int(cmd.get("min_count", 1))
		var after_idx := int(cmd.get("after_index", 0))
		var ok_m := await _wait_until(func() -> bool:
			var cnt := 0
			for i in range(maxi(0, after_idx), _murmurs_log.size()):
				var m := _murmurs_log[i]
				if from_fp.is_empty() or String(m.get("from_fp", "")).strip_edges().to_lower() == from_fp:
					cnt += 1
			return cnt >= min_cnt
		, float(cmd.get("timeout_s", 5.0)))
		var gw_lines: Array = k.resident_gateway.get_harbor_heard_lines_for_peer(from_fp) if (not from_fp.is_empty() and k.resident_gateway != null) else []
		return {
			"ok": ok_m,
			"murmurs_log": _murmurs_log.duplicate(true),
			"chats_log": _chats_log.duplicate(true),
			"earshot_overlay": k.ui_root.harbor_overlay.get_earshot_messages_copy(),
			"gateway_heard_lines": gw_lines,
		}

	if op == "wait_peer_move":
		var from_fp := String(cmd.get("from_fp", "")).strip_edges().to_lower()
		var ok_pm := await _wait_until(func() -> bool:
			for m in _peer_moves_log:
				if from_fp.is_empty() or String(m.get("fp_id", "")).strip_edges().to_lower() == from_fp:
					return true
			return false
		, float(cmd.get("timeout_s", 5.0)))
		return {
			"ok": ok_pm,
			"peer_moves_count": _peer_moves_log.size(),
			"peer_state": k.harbor_peers.get_peer_state(from_fp) if not from_fp.is_empty() else {},
		}

	if op == "open_peer_passport":
		var fp := String(cmd.get("fp_id", "")).strip_edges().to_lower()
		k._dispatch_rimworld_action({"kind": "harbor_peer_card", "fp_id": fp})
		await process_frame
		var pm: Variant = k.ui_root.passport_modal
		return {
			"ok": pm != null and bool(pm.is_open) and bool(pm.is_remote_peer_mode()),
			"is_open": pm != null and bool(pm.is_open),
			"remote_mode": pm != null and bool(pm.is_remote_peer_mode()),
			"remote_fp": String(pm.get_remote_peer_fp()) if pm != null else "",
			"cover_theme_id": String(pm.get_cover_theme().get("id", "")) if pm != null else "",
			"heard_lines": (pm._remote_peer_info.get("heard_lines", []) as Array).duplicate(true) if pm != null else [],
			"blocked": bool(pm._remote_peer_info.get("blocked", false)) if pm != null else false,
		}

	if op == "toggle_passport_block":
		var pm: Variant = k.ui_root.passport_modal
		if pm == null or not bool(pm.is_open):
			return {"ok": false, "reason": "passport_not_open"}
		var fp := String(pm.get_remote_peer_fp())
		pm._block_btn.pressed.emit()
		for _i in range(4):
			await process_frame
		return {
			"ok": true,
			"fp_id": fp,
			"identity_blocked": bool(k.harbor_identity.is_blocked(fp)),
			"peer_state": k.harbor_peers.get_peer_state(fp),
			"earshot_overlay": k.ui_root.harbor_overlay.get_earshot_messages_copy(),
			"block_btn_label": String(pm._block_btn.display_label),
		}

	if op == "close_modals":
		k.ui_root.close_all_modals()
		await process_frame
		return {"ok": true}

	if op == "configure_throttler":
		var th: Variant = k.resident_gateway.harbor_wake_throttler
		if bool(cmd.get("reset", false)):
			th.reset()
		if cmd.has("seed"):
			th.set_deterministic_rng_seed(int(cmd["seed"]))
		if cmd.has("sim_now_sec"):
			th.sim_now_sec = float(cmd["sim_now_sec"])
		var hit_seed := 1
		var miss_seed := 1
		var found_h := false
		var found_m := false
		for s in range(1, 5000):
			var rng := RandomNumberGenerator.new()
			rng.seed = s
			var rv := rng.randf()
			if not found_h and rv < 0.38:
				hit_seed = s
				found_h = true
			if not found_m and rv >= 0.38:
				miss_seed = s
				found_m = true
			if found_h and found_m:
				break
		return {
			"ok": true,
			"speech_gen": int(th.get_speech_gen()),
			"pending_batch": int(th.get_pending_batch_count()),
			"hit_seed": hit_seed,
			"miss_seed": miss_seed,
		}

	if op == "tick_throttler":
		var t_now := float(cmd.get("sim_now_sec", -1.0))
		if t_now >= 0.0:
			k.resident_gateway.harbor_wake_throttler.sim_now_sec = t_now
		var due: Array = k.resident_gateway.tick_harbor_wake_throttler(t_now)
		await process_frame
		return {
			"ok": true,
			"due_count": due.size(),
			"due": due,
			"pending_batch": int(k.resident_gateway.harbor_wake_throttler.get_pending_batch_count()),
			"speech_gen": int(k.resident_gateway.get_harbor_speech_gen()),
		}

	if op == "send_fish":
		var phase := String(cmd.get("phase", "cast"))
		var wx := float(cmd.get("wx", 56.0))
		var wz := float(cmd.get("wz", 79.0))
		var fid := String(cmd.get("fish_id", ""))
		var sz := float(cmd.get("size_cm", 0.0))
		var sent: bool = k.harbor_net.send_fish(phase, wx, wz, fid, sz)
		if bool(cmd.get("record_catch", false)) and not fid.is_empty():
			var fname := String(k.db.get_item_name(fid)) if k.db != null else fid
			k.harbor_excursion.record_harbor_catch(fid, fname, sz)
		for _i in range(3):
			await process_frame
		return {"ok": sent, "phase": phase}

	if op == "wait_peer_fish":
		var from_fp := String(cmd.get("from_fp", "")).strip_edges().to_lower()
		var want_phase := String(cmd.get("phase", "catch"))
		var ok_f := await _wait_until(func() -> bool:
			for m in _peer_fish_log:
				if String(m.get("fp_id", "")).strip_edges().to_lower() == from_fp and String(m.get("phase", "")) == want_phase:
					return true
			return false
		, float(cmd.get("timeout_s", 5.0)))
		return {
			"ok": ok_f,
			"peer_state": k.harbor_peers.get_peer_state(from_fp),
			"fish_log": _peer_fish_log.duplicate(true),
		}

	if op == "place_furniture":
		var iid := String(cmd.get("item_id", "furn_camp_stool"))
		var gx := int(cmd.get("gx", 52))
		var gz := int(cmd.get("gz", 58))
		var rot := int(cmd.get("rot", 0))
		var slot := _find_pocket_slot(k, iid)
		if slot < 0:
			return {"ok": false, "reason": "item_not_in_pockets", "item_id": iid}
		var before_n := _furn_placed_log.size()
		var res: Dictionary = k.harbor_shared_items.place_furniture_from_pocket(slot, k.get_player_cell(), Vector2i(0, 1), Vector2i(gx, gz), rot)
		if not bool(res.get("ok", false)):
			return {"ok": false, "res": res, "escrow_count": int(k.nook_miles.count_harbor_escrow())}
		var uid := String(res.get("uid", ""))
		if bool(res.get("pending", false)):
			var got_f := await _wait_until(func() -> bool:
				return _furn_placed_log.size() > before_n
			, float(cmd.get("timeout_s", 5.0)))
			if got_f:
				for i in range(before_n, _furn_placed_log.size()):
					var fe := _furn_placed_log[i]
					if String(fe.get("owner_fp", "")).to_lower() == String(k.harbor_identity.fp_id).to_lower() and int(fe.get("gx", -1)) == gx and int(fe.get("gz", -1)) == gz:
						uid = String(fe.get("uid", ""))
		return {
			"ok": not uid.is_empty(),
			"uid": uid,
			"res": res,
			"escrow_count": int(k.nook_miles.count_harbor_escrow()),
			"placed_count": int(k.harbor_shared_items.get_placed_furniture_count()),
		}

	if op == "wait_furn":
		var uid := String(cmd.get("uid", ""))
		var want_present := bool(cmd.get("present", true))
		var ok_wf := await _wait_until(func() -> bool:
			var has_u := not (k.harbor_shared_items.get_placed_furniture_by_uid(uid) as Dictionary).is_empty()
			return has_u == want_present
		, float(cmd.get("timeout_s", 5.0)))
		return {
			"ok": ok_wf,
			"placed_count": int(k.harbor_shared_items.get_placed_furniture_count()),
			"outdoor_seated": bool(k._outdoor_seated),
			"active_seat_uid": String(k._harbor_active_seat_uid),
		}

	if op == "inspect_furn_actions":
		var gx := int(cmd.get("gx", 52))
		var gz := int(cmd.get("gz", 58))
		var hmap: Variant = k.harbor_excursion.harbor_map
		var pl: Dictionary = hmap.get_placement_at(gx, gz) as Dictionary
		var acts: Array = k._build_outdoor_placement_actions(hmap, pl, Vector2i(gx, gz), true, Vector3.ZERO, true)
		var kinds: Array[String] = []
		for a_v in acts:
			kinds.append(String((a_v as Dictionary).get("kind", "")))
		return {"ok": not pl.is_empty(), "kinds": kinds, "placement_id": String(pl.get("id", ""))}

	if op == "sit_builtin_furniture":
		var pid := String(cmd.get("pid", ""))
		var iid := String(cmd.get("item_id", "furn_garden_bench"))
		var hmap: Variant = k.harbor_excursion.harbor_map
		var seat_hint: Vector3 = k.player_actor.current_anchor_pos
		if cmd.has("hint_cx") and cmd.has("hint_cz") and hmap != null:
			seat_hint = hmap.cell_center_world(int(cmd["hint_cx"]), int(cmd["hint_cz"])) as Vector3
		k._stand_up_if_seated(true)
		var before_ack := _state_acks_log.size()
		var before_err := _server_errors_log.size()
		k._handle_outdoor_furniture_interact({
			"kind": "outdoor_sit",
			"pid": pid,
			"item_id": iid,
			"seat_hint": seat_hint,
		})
		var settled := await _wait_until(func() -> bool:
			return _state_acks_log.size() > before_ack or _server_errors_log.size() > before_err
		, float(cmd.get("timeout_s", 5.0)))
		for _i in range(4):
			await process_frame
		return {
			"ok": settled and bool(k._outdoor_seated) and not String(k._harbor_active_seat_uid).is_empty(),
			"outdoor_seated": bool(k._outdoor_seated),
			"active_seat_uid": String(k._harbor_active_seat_uid),
			"errors": _server_errors_log.slice(before_err),
		}

	if op == "sit_furniture":
		var uid := String(cmd.get("furn_uid", ""))
		var iid := String(cmd.get("item_id", "furn_camp_stool"))
		k._handle_outdoor_furniture_interact({
			"kind": "outdoor_sit",
			"pid": "hb_sh_%s" % uid,
			"item_id": iid,
			"seat_hint": k.player_actor.current_anchor_pos,
		})
		for _i in range(4):
			await process_frame
		return {
			"ok": bool(k._outdoor_seated),
			"outdoor_seated": bool(k._outdoor_seated),
			"active_seat_uid": String(k._harbor_active_seat_uid),
		}

	if op == "wait_peer_seat":
		var fp := String(cmd.get("fp_id", "")).strip_edges().to_lower()
		var want_seat := String(cmd.get("seat_uid", ""))
		var ok_ps := await _wait_until(func() -> bool:
			return String(k.harbor_peers.get_peer_state(fp).get("seat_uid", "")) == want_seat
		, float(cmd.get("timeout_s", 5.0)))
		return {"ok": ok_ps, "peer_state": k.harbor_peers.get_peer_state(fp)}

	if op == "stow_furniture":
		var uid := String(cmd.get("furn_uid", ""))
		var res: Dictionary = k.harbor_shared_items.stow_furniture(uid)
		var ok_st := await _wait_until(func() -> bool:
			return (k.harbor_shared_items.get_placed_furniture_by_uid(uid) as Dictionary).is_empty()
		, float(cmd.get("timeout_s", 5.0)))
		return {
			"ok": ok_st,
			"res": res,
			"escrow_count": int(k.nook_miles.count_harbor_escrow()),
			"placed_count": int(k.harbor_shared_items.get_placed_furniture_count()),
			"pockets": _summarize_pockets(k),
		}

	if op == "drop_gift":
		var iid := String(cmd.get("item_id", "fruit_apple"))
		var gx := int(cmd.get("gx", 52))
		var gz := int(cmd.get("gz", 58))
		var slot := _find_pocket_slot(k, iid, -1)
		if slot < 0:
			slot = _find_pocket_slot(k, iid, 0)
		if slot < 0:
			return {"ok": false, "reason": "item_not_in_pockets", "item_id": iid}
		var before_n := _drops_spawned_log.size()
		var res: Dictionary = k.harbor_shared_items.drop_gift_from_pocket(slot, k.get_player_cell(), Vector2i(0, 1), Vector2i(gx, gz))
		if not bool(res.get("ok", false)):
			return {"ok": false, "res": res}
		var cdid := String(res.get("client_drop_id", ""))
		var drop_uid := ""
		var ok_d := await _wait_until(func() -> bool:
			for i in range(before_n, _drops_spawned_log.size()):
				var de := _drops_spawned_log[i]
				if String(de.get("client_drop_id", "")) == cdid:
					return true
			return false
		, float(cmd.get("timeout_s", 5.0)))
		if ok_d:
			for i in range(before_n, _drops_spawned_log.size()):
				var de := _drops_spawned_log[i]
				if String(de.get("client_drop_id", "")) == cdid:
					drop_uid = String(de.get("drop_uid", ""))
					break
		return {
			"ok": ok_d and not drop_uid.is_empty(),
			"drop_uid": drop_uid,
			"client_drop_id": cdid,
			"escrow_count": int(k.nook_miles.count_harbor_escrow()),
			"pockets": _summarize_pockets(k),
		}

	if op == "wait_drop":
		var duid := String(cmd.get("drop_uid", ""))
		var ok_wd := await _wait_until(func() -> bool:
			for d in k.harbor_shared_items.get_ground_drops_copy():
				if String(d.get("drop_uid", "")) == duid:
					return true
			return false
		, float(cmd.get("timeout_s", 5.0)))
		return {"ok": ok_wd, "ground_drops": k.harbor_shared_items.get_ground_drops_copy()}

	if op == "claim_drop":
		var duid := String(cmd.get("drop_uid", ""))
		var before_cl := _drops_claimed_log.size()
		var before_err := _server_errors_log.size()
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
		, float(cmd.get("timeout_s", 5.0)))
		for _i in range(4):
			await process_frame
		var won := false
		var claim_msg: Dictionary = {}
		for i in range(before_cl, _drops_claimed_log.size()):
			var cm := _drops_claimed_log[i]
			if String(cm.get("drop_uid", "")) == duid:
				claim_msg = cm.duplicate(true)
				if String(cm.get("claimer_fp", "")).to_lower() == my_fp:
					won = true
				break
		return {
			"ok": settled,
			"claim_call": res,
			"won": won,
			"claim_msg": claim_msg,
			"recent_errors": _server_errors_log.slice(before_err),
			"pockets": _summarize_pockets(k),
			"escrow_count": int(k.nook_miles.count_harbor_escrow()),
		}

	if op == "wait_escrow_drop_cleared":
		var duid := String(cmd.get("drop_uid", ""))
		var ok_ec := await _wait_until(func() -> bool:
			for e in k.nook_miles.harbor_escrow:
				if String((e as Dictionary).get("drop_uid", "")) == duid:
					return false
			return true
		, float(cmd.get("timeout_s", 5.0)))
		return {
			"ok": ok_ec,
			"escrow_count": int(k.nook_miles.count_harbor_escrow()),
			"escrow": k.nook_miles.harbor_escrow.duplicate(true),
		}

	if op == "flush_save":
		var fl: Dictionary = k.session.flush_pending_save(false, "e2e_flush")
		return {
			"ok": bool(fl.get("ok", false)),
			"escrow_count": int(k.nook_miles.count_harbor_escrow()),
			"pockets": _summarize_pockets(k),
		}

	if op == "return_home":
		var ret: Dictionary = k.return_from_harbor()
		for _i in range(4):
			await process_frame
		var post_map_cs := IsleMysteryTourScript._fast_tile_map_digest(k.tile_map)
		var post_docs_cs := IsleSaveScript.canonical_checksum(k.villagers.documents)
		var life_recent: Array = k.villagers.life.recent("clover", 8)
		return {
			"ok": bool(ret.get("ok", false)),
			"main_island_intact": bool(ret.get("main_island_intact", false)),
			"map_checksum_match": (not pre_map_cs.is_empty() and post_map_cs == pre_map_cs),
			"docs_checksum_match": (not pre_docs_cs.is_empty() and post_docs_cs == pre_docs_cs),
			"life_summary": ret.get("life_summary", {}),
			"daily_life_recent": life_recent,
			"escrow_count": int(k.nook_miles.count_harbor_escrow()),
			"pockets": _summarize_pockets(k),
		}

	if op == "audit_gift_economy":
		var iid := String(cmd.get("item_id", "fruit_apple"))
		var gift_slot_idx := _find_pocket_slot(k, iid, 1)
		var norm_slot_idx := _find_pocket_slot(k, iid, -1)
		if gift_slot_idx < 0:
			return {"ok": false, "reason": "gift_slot_not_found", "pockets": _summarize_pockets(k)}
		var g_slot: Dictionary = k.pockets.get_slot(gift_slot_idx).duplicate(true)
		var counter_q: int = int(k.shop.quote_slot_sell(g_slot, k.db, k.onboarding.native_fruit, false, k.town_hall))
		var dropbox_q: int = int(k.shop.quote_slot_sell(g_slot, k.db, k.onboarding.native_fruit, true, k.town_hall))
		var norm_q := -1
		if norm_slot_idx >= 0:
			norm_q = int(k.shop.quote_slot_sell(k.pockets.get_slot(norm_slot_idx), k.db, k.onboarding.native_fruit, false, k.town_hall))
		# Anti-stacking check: add fresh self-produced item + sort_pockets -> gift MUST stay isolated & 0 G!
		k.pockets.add_item(iid, 1)
		k.pockets.sort_pockets()
		var gift_slot_after := _find_pocket_slot(k, iid, 1)
		var norm_slot_after := _find_pocket_slot(k, iid, -1)
		var g_after: Dictionary = k.pockets.get_slot(gift_slot_after).duplicate(true) if gift_slot_after >= 0 else {}
		var counter_after: int = int(k.shop.quote_slot_sell(g_after, k.db, k.onboarding.native_fruit, false, k.town_hall)) if not g_after.is_empty() else -1
		return {
			"ok": gift_slot_after >= 0 and norm_slot_after >= 0 and gift_slot_after != norm_slot_after and counter_q == 0 and dropbox_q == 0 and counter_after == 0,
			"gift_slot": g_slot,
			"gift_slot_after_merge_sort": g_after,
			"gift_slot_idx_after": gift_slot_after,
			"norm_slot_idx_after": norm_slot_after,
			"counter_quote": counter_q,
			"dropbox_quote": dropbox_q,
			"counter_quote_after": counter_after,
			"normal_self_quote": norm_q,
		}

	if op == "inspect_phase5_landmarks":
		var hmap: Variant = k.harbor_excursion.harbor_map
		var hnav: Variant = k.harbor_excursion.harbor_nav
		var has_buildings := {}
		for bid: String in ["harbor_cafe", "harbor_clock_tower", "harbor_port_arch", "harbor_hill_pavilion", "harbor_grand_lighthouse"]:
			has_buildings[bid] = hmap != null and hmap.placements.has(bid)
		# Compute full 112x96 (10,752 cells) no-place parity mask matching harbor_map_bounds.ts
		var mask_chars := PackedStringArray()
		mask_chars.resize(IsleTileMapScript.WIDTH * IsleTileMapScript.HEIGHT)
		var idx_m := 0
		for gz in range(IsleTileMapScript.HEIGHT):
			for gx in range(IsleTileMapScript.WIDTH):
				mask_chars[idx_m] = "1" if IsleHarborGenScript.is_harbor_no_place_cell(gx, gz) else "0"
				idx_m += 1
		var arch_path: Dictionary = hnav.call("find_path_cells", Vector2i(56, 73), Vector2i(56, 60)) as Dictionary if hnav != null else {}
		var arch_cells: Array = []
		for cv in (arch_path.get("cells", []) as Array):
			var c2 := cv as Vector2i
			arch_cells.append([c2.x, c2.y])
		var pav_path: Dictionary = hnav.call("find_path_cells", Vector2i(56, 60), Vector2i(70, 31)) as Dictionary if hnav != null else {}
		return {
			"ok": true,
			"has_buildings": has_buildings,
			"no_place_rect_count": IsleHarborGenScript.NO_PLACE_RECTS.size(),
			"no_place_mask_10752": "".join(mask_chars),
			"arch_path_ok": bool(arch_path.get("ok", false)),
			"arch_path_cells": arch_cells,
			"pav_path_ok": bool(pav_path.get("ok", false)),
		}

	if op == "raw_ws_test":
		var kind := String(cmd.get("kind", ""))
		var before_err := _server_errors_log.size()
		var before_ack := _state_acks_log.size()
		var sent := false
		if kind == "furn_place":
			sent = k.harbor_net.send_furn_place(String(cmd.get("item_id", "furn_camp_stool")), "", "", 1, 1, int(cmd.get("gx", 56)), int(cmd.get("gz", 52)), 0)
		elif kind == "item_drop":
			sent = k.harbor_net.send_item_drop("raw_drop_test", {"id": "fruit_apple", "qty": 1, "category": "fruit"}, float(cmd.get("gx", 56.0)), float(cmd.get("gz", 52.0)))
		elif kind == "state":
			sent = k.harbor_net.send_state(cmd.get("patch", {}) as Dictionary)
		var got := await _wait_until(func() -> bool:
			return _server_errors_log.size() > before_err or _state_acks_log.size() > before_ack
		, float(cmd.get("timeout_s", 5.0)))
		return {
			"ok": sent and got,
			"sent": sent,
			"errors": _server_errors_log.slice(before_err),
			"acks": _state_acks_log.slice(before_ack),
		}

	if op == "enter_cafe":
		var before_ack := _state_acks_log.size()
		var ent: Dictionary = k.enter_cafe_shop()
		await _wait_until(func() -> bool:
			return _state_acks_log.size() > before_ack
		, float(cmd.get("timeout_s", 5.0)))
		for _i in range(4):
			await process_frame
		return {
			"ok": bool(ent.get("ok", false)) and bool(k.is_in_harbor_cafe()),
			"enter_res": ent,
			"is_in_harbor_cafe": bool(k.is_in_harbor_cafe()),
			"last_sent_zone": String(k.harbor_net.last_sent_zone),
			"home_cafe_is_open": bool(k.cafe.is_open),
			"cafe_occupant_count": int(k.get_harbor_cafe_occupant_count()),
			"indoor_peers_root_valid": k.harbor_peers.indoor_peers_root != null and is_instance_valid(k.harbor_peers.indoor_peers_root),
		}

	if op == "exit_cafe":
		var before_ack := _state_acks_log.size()
		var ex: Dictionary = k.exit_interior()
		await _wait_until(func() -> bool:
			return _state_acks_log.size() > before_ack
		, float(cmd.get("timeout_s", 5.0)))
		for _i in range(4):
			await process_frame
		return {
			"ok": bool(ex.get("ok", false)) and not bool(k.is_in_harbor_cafe()),
			"exit_res": ex,
			"is_in_harbor_cafe": bool(k.is_in_harbor_cafe()),
			"last_sent_zone": String(k.harbor_net.last_sent_zone),
			"equipped_prop_id": String(k.player_actor.equipped_prop_id),
			"cafe_occupant_count": int(k.get_harbor_cafe_occupant_count()),
		}

	if op == "inspect_outdoor_cafe_presence":
		var want_cnt := int(cmd.get("expect_count", -1))
		if bool(cmd.get("force_daytime", true)):
			k.harbor_excursion.sim_utc_override = 1782360000 # 12:00 UTC+8 midday
		if k.world_props != null:
			k.world_props.set_camera_view_acre(IsleTileMapScript.cell_to_acre(56, 52), 1, true)
		var ok_cnt := true
		if want_cnt >= 0:
			ok_cnt = await _wait_until(func() -> bool:
				k._sync_harbor_cafe_outdoor_presence()
				return int(k.get_harbor_cafe_occupant_count()) == want_cnt
			, float(cmd.get("timeout_s", 6.0)))
		k._sync_harbor_cafe_outdoor_presence()
		for _i in range(3):
			await process_frame
		var occ_st: Dictionary = k.world_props.get_harbor_cafe_occupancy_state() if k.world_props != null else {}
		var peer_vis: Dictionary = {}
		for fp_k in k.harbor_peers._peers.keys():
			var fp := String(fp_k)
			var pd: Dictionary = k.harbor_peers._peers[fp] as Dictionary
			var act: Variant = pd.get("actor", null)
			peer_vis[fp] = {
				"zone": String(pd.get("zone", "outdoors")),
				"visible": act != null and is_instance_valid(act) and bool(act.visible),
				"sleeping": bool(pd.get("sleeping", false)),
			}
		return {
			"ok": ok_cnt,
			"cafe_occupant_count": int(k.get_harbor_cafe_occupant_count()),
			"occupancy_state": occ_st,
			"peer_visibility": peer_vis,
		}

	if op == "move_in_cafe":
		var tx := float(cmd.get("x", 0.0))
		var tz := float(cmd.get("z", 2.0))
		var wp := Vector3(tx, 0.0, tz)
		if k.interior_stage != null and k.interior_stage.walk != null:
			wp = k.interior_stage.walk.clamp_to_nearest_walkable(wp)
		k._stand_up_if_seated(true)
		k.player_actor.current_anchor_pos = wp
		k.player_actor.position = wp
		k._sync_harbor_local_move(wp, false)
		for _i in range(4):
			await process_frame
		return {"ok": bool(k.is_in_harbor_cafe()), "pos": [wp.x, wp.z], "last_sent": [k.harbor_net.last_sent_cx, k.harbor_net.last_sent_cz]}

	if op == "sit_cafe_seat":
		var uid := String(cmd.get("uid", "cf_stool2"))
		var fend: Dictionary = k.interior_stage.get_furniture_entry(uid)
		if fend.is_empty():
			return {"ok": false, "reason": "seat_not_found", "uid": uid}
		var before_ack := _state_acks_log.size()
		var before_err := _server_errors_log.size()
		k._handle_indoor_furniture_interact({
			"uid": uid,
			"sub": "sit",
			"item_id": String(fend.get("id", "")),
			"seat_hint": fend.get("world_pos", Vector3.ZERO),
		})
		var settled := await _wait_until(func() -> bool:
			return _state_acks_log.size() > before_ack or _server_errors_log.size() > before_err
		, float(cmd.get("timeout_s", 5.0)))
		await _wait_until(func() -> bool:
			return not bool(k._indoor_seated) or k.player_actor.get_state_name() == "sitting"
		, 1.0)
		for _i in range(4):
			await process_frame
		var ap: Vector3 = k.player_actor.current_anchor_pos
		return {
			"ok": settled and bool(k._indoor_seated) and not String(k._harbor_active_seat_uid).is_empty(),
			"indoor_seated": bool(k._indoor_seated),
			"active_seat_uid": String(k._harbor_active_seat_uid),
			"pos": [ap.x, ap.z],
			"acks": _state_acks_log.slice(before_ack),
			"errors": _server_errors_log.slice(before_err),
		}

	if op == "order_cafe_dine_in":
		var brew_id := String(cmd.get("brew_id", "cafe_blend_tide"))
		var cool_choice := String(cmd.get("cool_choice", "hot"))
		var before_ack := _state_acks_log.size()
		var ord: Dictionary = k.cafe_order_dine_in_op(brew_id, cool_choice)
		await _wait_until(func() -> bool:
			return _state_acks_log.size() > before_ack
		, float(cmd.get("timeout_s", 5.0)))
		for _i in range(4):
			await process_frame
		return {
			"ok": bool(ord.get("ok", false)),
			"ord": ord,
			"equipped_prop_id": String(k.player_actor.equipped_prop_id),
		}

	if op == "order_cafe_takeout":
		var brew_id := String(cmd.get("brew_id", "cafe_oat_latte"))
		var wallet_before: int = int(k.wallet.pocket_bells) + int(k.wallet.abd_bells)
		var home_open_before := bool(k.cafe.is_open)
		var before_ack := _state_acks_log.size()
		var ord: Dictionary = k.cafe_order_takeout_op(brew_id)
		await _wait_until(func() -> bool:
			return _state_acks_log.size() > before_ack
		, float(cmd.get("timeout_s", 5.0)))
		for _i in range(4):
			await process_frame
		var wallet_after: int = int(k.wallet.pocket_bells) + int(k.wallet.abd_bells)
		return {
			"ok": bool(ord.get("ok", false)),
			"ord": ord,
			"wallet_before": wallet_before,
			"wallet_after": wallet_after,
			"wallet_delta": wallet_after - wallet_before,
			"home_cafe_is_open_before": home_open_before,
			"patron_days": int(k.cafe.patron_days),
			"validate_errors": k.cafe.validate_state(k.tile_map),
			"equipped_prop_id": String(k.player_actor.equipped_prop_id),
		}

	if op == "wait_peer_held_tool":
		var fp := String(cmd.get("fp_id", "")).strip_edges().to_lower()
		var want_tool := String(cmd.get("held_tool", ""))
		var ok_ht := await _wait_until(func() -> bool:
			var pst: Dictionary = k.harbor_peers.get_peer_state(fp)
			if String(pst.get("held_tool", "")) != want_tool:
				return false
			if k.harbor_peers._peers.has(fp):
				var act: Variant = (k.harbor_peers._peers[fp] as Dictionary).get("actor", null)
				if act != null and is_instance_valid(act):
					return String(act.equipped_prop_id) == want_tool
			return false
		, float(cmd.get("timeout_s", 6.0)))
		var act_prop := ""
		if k.harbor_peers._peers.has(fp):
			var act2: Variant = (k.harbor_peers._peers[fp] as Dictionary).get("actor", null)
			if act2 != null and is_instance_valid(act2):
				act_prop = String(act2.equipped_prop_id)
		return {
			"ok": ok_ht,
			"peer_state": k.harbor_peers.get_peer_state(fp),
			"actor_equipped_prop_id": act_prop,
		}

	if op == "test_indoor_redlines":
		var stool_slot := _find_pocket_slot(k, "furn_camp_stool")
		var apple_slot := _find_pocket_slot(k, "fruit_apple")
		var r_place: Dictionary = k.harbor_shared_items.request_place_from_pocket(stool_slot, Vector2i(56, 54), Vector2i(0, 1))
		var r_drop: Dictionary = k.harbor_shared_items.request_drop_from_pocket(apple_slot, Vector2i(56, 54), Vector2i(0, 1))
		var err0 := _server_errors_log.size()
		k.harbor_net.send_furn_place("furn_camp_stool", "", "", 1, 1, 50, 54, 0)
		k.harbor_net.send_item_drop("raw_indoor_drop", {"id": "fruit_apple", "qty": 1, "category": "fruit"}, 50.0, 54.0)
		var got_both := await _wait_until(func() -> bool:
			return _server_errors_log.size() >= err0 + 2
		, float(cmd.get("timeout_s", 5.0)))
		return {
			"ok": got_both,
			"client_place": r_place,
			"client_drop": r_drop,
			"ws_errors": _server_errors_log.slice(err0),
		}

	if op == "simulate_ws_drop_and_wait_resume":
		var w_before := _welcome_log.size()
		if k.harbor_net._ws != null:
			# Unexpected drop (no bye, _intentional_close stays false) -> server 50s grace -> 1s auto reconnect!
			k.harbor_net._intentional_close = false
			k.harbor_net._ws.close(1001, "sim_drop")
		var ok_res := await _wait_until(func() -> bool:
			return _welcome_log.size() > w_before and k.harbor_net.is_connected_online()
		, float(cmd.get("timeout_s", 12.0)))
		for _i in range(4):
			await process_frame
		var last_w: Dictionary = _welcome_log.back() if _welcome_log.size() > w_before else {}
		return {
			"ok": ok_res,
			"resumed": bool(last_w.get("resumed", false)),
			"self_state": last_w.get("self_state", {}),
			"is_in_harbor_cafe": bool(k.is_in_harbor_cafe()),
			"indoor_seated": bool(k._indoor_seated),
			"active_seat_uid": String(k._harbor_active_seat_uid),
			"equipped_prop_id": String(k.player_actor.equipped_prop_id),
		}

	if op == "enter_photo_stage":
		var suid := String(cmd.get("seat_uid", "stage:w:0:2")).strip_edges()
		var sinfo := IsleHarborGenScript.resolve_photo_stage_slot(suid)
		if sinfo.is_empty():
			return {"ok": false, "reason": "invalid_stage_seat_uid", "seat_uid": suid}
		var before_ack := _state_acks_log.size()
		var before_err := _server_errors_log.size()
		var ok_ent: bool = k.enter_harbor_photo_stage(sinfo, true)
		var settled := await _wait_until(func() -> bool:
			return _state_acks_log.size() > before_ack or _server_errors_log.size() > before_err
		, float(cmd.get("timeout_s", 5.0)))
		for _i in range(4):
			await process_frame
		var ap: Vector3 = k.player_actor.current_anchor_pos
		return {
			"ok": ok_ent and settled and bool(k.is_on_harbor_photo_stage()),
			"on_stage": bool(k.is_on_harbor_photo_stage()),
			"active_seat_uid": String(k._harbor_active_seat_uid),
			"is_seated": bool(k.player_actor.is_seated_or_seating()),
			"world_pos": [ap.x, ap.y, ap.z],
			"errors": _server_errors_log.slice(before_err),
		}

	if op == "leave_photo_stage":
		k.leave_harbor_photo_stage(true, true)
		for _i in range(4):
			await process_frame
		var pc_l: Vector2i = k.get_player_cell()
		return {
			"ok": not bool(k.is_on_harbor_photo_stage()),
			"on_stage": bool(k.is_on_harbor_photo_stage()),
			"cell": [pc_l.x, pc_l.y],
		}

	if op == "inspect_peer_stage_pose":
		var fp := String(cmd.get("fp_id", "")).strip_edges().to_lower()
		var want_suid := String(cmd.get("seat_uid", "")).strip_edges()
		var ok_st := await _wait_until(func() -> bool:
			if not k.harbor_peers.has_peer(fp):
				return false
			if not want_suid.is_empty():
				return String(k.harbor_peers.get_peer_state(fp).get("seat_uid", "")) == want_suid
			return true
		, float(cmd.get("timeout_s", 6.0)))
		var actor_pos := [0.0, 0.0, 0.0]
		var actor_seated := false
		var facing_xz := [0.0, 0.0]
		if k.harbor_peers._peers.has(fp):
			var pd: Dictionary = k.harbor_peers._peers[fp] as Dictionary
			var act: Variant = pd.get("actor", null)
			if act != null and is_instance_valid(act):
				var ap3: Vector3 = act.position
				actor_pos = [ap3.x, ap3.y, ap3.z]
				actor_seated = bool(act.is_seated_or_seating())
			var fxz: Vector2 = pd.get("facing_xz", Vector2.ZERO) as Vector2
			facing_xz = [fxz.x, fxz.y]
		return {
			"ok": ok_st,
			"peer_state": k.harbor_peers.get_peer_state(fp),
			"actor_pos": actor_pos,
			"actor_seated": actor_seated,
			"facing_xz": facing_xz,
		}

	if op == "enable_headless_photo_capture":
		var cm: Variant = k.ui_root.prepare_camera_mode_for_auto_capture(true, bool(k.is_on_harbor_photo_stage()), float(k._harbor_photo_cue_cooldown_s))
		if cm != null:
			cm.allow_headless_capture_for_test = true
		return {
			"ok": cm != null,
			"polaroids_count": _polaroids_captured_log.size(),
			"photo_countdown_count": _photo_countdowns_log.size(),
		}

	if op == "request_photo_cue":
		k._harbor_photo_cue_cooldown_s = 0.0
		var r_cue: Dictionary = k.request_harbor_photo_cue()
		return r_cue

	if op == "set_harbor_debug_clock":
		var yr := int(cmd.get("year", 2026))
		var mo := int(cmd.get("month", 12))
		var dy := int(cmd.get("day", 31))
		var hr := int(cmd.get("hour", 23))
		var mn := int(cmd.get("minute", 59))
		var sc := int(cmd.get("second", 57))
		var auto_adv := bool(cmd.get("auto_advance", true))
		var local_unix := Time.get_unix_time_from_datetime_dict({"year": yr, "month": mo, "day": dy, "hour": hr, "minute": mn, "second": sc})
		var utc_sec := float(local_unix - 28800)
		if k.world_props != null:
			k.world_props.set_camera_view_acre(IsleTileMapScript.cell_to_acre(56, 54), 1, true)
		k.harbor_excursion.set_debug_harbor_utc_override(utc_sec, auto_adv)
		k._tick_harbor_nye_and_photo_runtime(0.016)
		for _i in range(2):
			await process_frame
		return {
			"ok": true,
			"clock_tower_state": k.world_props.get_harbor_clock_tower_state() if k.world_props != null else {},
			"nye_eval": k.harbor_excursion.evaluate_harbor_nye_event(),
			"polaroids_count": _polaroids_captured_log.size(),
		}

	if op == "clear_harbor_debug_clock":
		k.harbor_excursion.clear_debug_harbor_utc_override()
		k._tick_harbor_nye_and_photo_runtime(0.016)
		return {"ok": true}

	if op == "wait_photo_capture":
		var after_idx := int(cmd.get("after_index", 0))
		var want_src := String(cmd.get("trigger_source", "")).strip_edges()
		var ok_cap := await _wait_until(func() -> bool:
			for i in range(maxi(0, after_idx), _polaroids_captured_log.size()):
				var pi := _polaroids_captured_log[i]
				if want_src.is_empty() or String(pi.get("trigger_source", "")) == want_src:
					return true
			return false
		, float(cmd.get("timeout_s", 10.0)))
		var found_pi: Dictionary = {}
		for i in range(maxi(0, after_idx), _polaroids_captured_log.size()):
			var pi := _polaroids_captured_log[i]
			if want_src.is_empty() or String(pi.get("trigger_source", "")) == want_src:
				found_pi = pi.duplicate(true)
				break
		var png_path := String(found_pi.get("path", ""))
		var png_exists := (not png_path.is_empty()) and FileAccess.file_exists(png_path)
		var pure_black_px := -1
		var img_w := 0
		var img_h := 0
		if png_exists:
			var img := Image.load_from_file(png_path)
			if img != null and not img.is_empty():
				if img.get_format() != Image.FORMAT_RGBA8:
					img.convert(Image.FORMAT_RGBA8)
				img_w = img.get_width()
				img_h = img.get_height()
				var raw := img.get_data()
				var n_b := img_w * img_h * 4
				pure_black_px = 0
				var bi := 0
				while bi < n_b:
					if raw[bi] == 0 and raw[bi + 1] == 0 and raw[bi + 2] == 0 and raw[bi + 3] > 0:
						pure_black_px += 1
					bi += 4
		var sidecar: Dictionary = {}
		var j_path := png_path.get_basename() + ".json" if not png_path.is_empty() else ""
		if not j_path.is_empty() and FileAccess.file_exists(j_path):
			var parsed_sc: Variant = JSON.parse_string(FileAccess.get_file_as_string(j_path))
			if parsed_sc is Dictionary:
				sidecar = parsed_sc as Dictionary
		return {
			"ok": ok_cap and png_exists,
			"photo_info": found_pi,
			"png_exists": png_exists,
			"img_w": img_w,
			"img_h": img_h,
			"pure_black_px": pure_black_px,
			"sidecar": sidecar,
			"photo_countdown_count": _photo_countdowns_log.size(),
			"polaroids_count": _polaroids_captured_log.size(),
			"clock_tower_state": k.world_props.get_harbor_clock_tower_state() if k.world_props != null else {},
		}

	if op == "state":
		return {
			"ok": true,
			"fp_id": String(k.harbor_identity.fp_id) if k.harbor_identity != null else "",
			"is_on_harbor": bool(k.is_on_harbor()),
			"is_in_harbor_cafe": bool(k.is_in_harbor_cafe()),
			"on_photo_stage": bool(k.is_on_harbor_photo_stage()),
			"room_id": String(k.harbor_net.current_room_id),
			"room_cap": int(k.harbor_net.room_cap),
			"room_soft_cap": int(k.harbor_net.room_soft_cap),
			"max_remote_peers": int(k.harbor_peers.max_remote_peers),
			"display_label": String(k.harbor_net.display_label),
			"peer_count": int(k.harbor_peers.get_peer_count()),
			"peers": _summarize_peers(k),
			"earshot_overlay": k.ui_root.harbor_overlay.get_earshot_messages_copy(),
			"chats_count": _chats_log.size(),
			"murmurs_count": _murmurs_log.size(),
			"photo_countdown_count": _photo_countdowns_log.size(),
			"polaroids_count": _polaroids_captured_log.size(),
			"chats_tail": _chats_log.slice(maxi(0, _chats_log.size() - 5)),
			"murmurs_tail": _murmurs_log.slice(maxi(0, _murmurs_log.size() - 5)),
			"placed_count": int(k.harbor_shared_items.get_placed_furniture_count()),
			"ground_drops": k.harbor_shared_items.get_ground_drops_copy(),
			"escrow_count": int(k.nook_miles.count_harbor_escrow()),
			"outdoor_seated": bool(k._outdoor_seated),
			"indoor_seated": bool(k._indoor_seated),
			"active_seat_uid": String(k._harbor_active_seat_uid),
			"equipped_prop_id": String(k.player_actor.equipped_prop_id),
			"cafe_occupant_count": int(k.get_harbor_cafe_occupant_count()),
			"speech_gen": int(k.resident_gateway.get_harbor_speech_gen()) if k.resident_gateway != null else 0,
			"pockets": _summarize_pockets(k),
		}

	if op == "quit":
		return {"ok": true}

	return {"ok": false, "reason": "unknown_op:%s" % op}
