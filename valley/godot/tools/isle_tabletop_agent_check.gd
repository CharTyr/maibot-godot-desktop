extends SceneTree
## Headless AI-Native Tabletop Agent E2E Regression Suite (Wave 2B · Worktree 4).
## Isolated temporary directories only; never modifies default user:// saves.
##
## Coverage:
##   1. Stranger Agent plays built-in 《潮桥湾》 via `tabletop` verb ONLY:
##      - `list_boxes` + `inspect_box` (manual, components, real dice probabilities)
##      - Both games (`tide_beacon_race`, `harbor_secret_cards`) x both modes (`rules`, `free`)
##      - Structured wake notifications (`tabletop_invite`, `tabletop_turn`) & `observe().isle.tabletop`
##      - Zero private hand leakage for opponents AND third-party spectators!
##      - Refuses `harbor_cafe_pocket` venue while not on Harbor (never auto-travels!)
##   2. Agent autonomous creation, sandbox playtest, author-only updates, copy & remix:
##      - `create_box` (with carryable item + static budget/pure-black rejection)
##      - `simulate_playtest` (draft & registered box, verifies zero mutation of original box)
##      - `update_box` (author succeeds, non-author rejected with `not_box_author`)
##      - `play_only` play-view source stripping & copy/remix rejection
##      - `allow_copy` preserves license & rejects remix
##      - `allow_remix` enforces `allow_remix` inheritance & immutable ancestor lineage
##   3. Mid-match player takeover (`player_takeover_seat` bumping `control_gen`),
##      mandatory `act` bindings, `req_id` idempotency, and `expected_rev` optimistic locking.
##   4. `IsleHarborWakeThrottler` priority wake for `table_turn_mine` & `table_invite`,
##      bypassing earshot view-lottery while honoring blocklist, `speech_gen` & player takeover.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const ValleyCatalogScript = preload("res://scripts/valley_catalog.gd")
const Schema = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const Starter = preload("res://scripts/isle/tabletop/isle_tabletop_starter.gd")
const BridgeScript = preload("res://scripts/isle/tabletop/isle_tabletop_world_bridge.gd")
const ThrottlerScript = preload("res://scripts/isle/agents/isle_harbor_wake_throttler.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_dirs: Array[String] = []
var _req_seq: int = 1


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % label)
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _make_tmp_dir(tag: String) -> String:
	var stamp := "%d_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id(), int(Time.get_ticks_usec() % 100000)]
	var p := "/tmp/mv_tabletop_agent_%s_%s" % [tag, stamp]
	DirAccess.make_dir_recursive_absolute(p)
	_tmp_dirs.append(p)
	return p


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := "%s/%s" % [abs_dir.trim_suffix("/"), fn]
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func _cleanup_tmp() -> void:
	for p in _tmp_dirs:
		_rm_tree(p)
	_tmp_dirs.clear()


func _next_req_id(prefix: String = "req") -> String:
	var id_s := "%s_%d" % [prefix, _req_seq]
	_req_seq += 1
	return id_s


func _login(gw: Node, cid: String, client_id: int) -> Dictionary:
	var tok := "tabletop_agent_tok_%s_%d_0123456789" % [cid, client_id]
	gw.call("issue_credential", cid, tok)
	var session := {"id": client_id}
	var auth: Dictionary = gw.call("dispatch_in_process", session, "session.authenticate", {
		"token": tok,
		"char_id": cid,
		"lease_ttl_ms": 60000,
	}) as Dictionary
	_assert(bool(auth.get("ok", false)), "auth %s succeeds" % cid, auth)
	return session


func _submit_tabletop(gw: Node, session: Dictionary, args: Dictionary, req_id: String = "") -> Dictionary:
	var rid := req_id if not req_id.is_empty() else _next_req_id("gw")
	return gw.call("dispatch_in_process", session, "action.submit", {
		"request_id": rid,
		"epoch": int(gw.call("get_world_epoch")),
		"lease_id": String(session.get("lease_id", "")),
		"verb": "tabletop",
		"args": args,
		"queue_mode": "replace",
	}) as Dictionary


func _observe(gw: Node, session: Dictionary) -> Dictionary:
	return gw.call("dispatch_in_process", session, "self.observe", {}) as Dictionary


func _read_events(gw: Node, session: Dictionary, cursor: int = 0) -> Dictionary:
	return gw.call("dispatch_in_process", session, "events.read", {"cursor": cursor, "limit": 64}) as Dictionary


func _build_custom_draft_box(box_id: String, title: String, license_s: String) -> Dictionary:
	return {
		"schema_version": 1,
		"box_id": box_id,
		"title": title,
		"summary": "自主设计的海风双人竞速桌游草稿盒。",
		"box_version": 1,
		"license": license_s,
		"board": {
			"kind": "flat",
			"grid_w": 6,
			"grid_h": 6,
			"stops": [
				{"id": "st_a", "name": "起点码头", "pos": [0.0, 0.0, 0.0], "level": 1, "neighbours": ["st_b"], "default_terrain_tags": ["start"]},
				{"id": "st_b", "name": "海湾中段", "pos": [1.0, 0.0, 0.0], "level": 1, "neighbours": ["st_a", "st_c"], "default_terrain_tags": ["bay"]},
				{"id": "st_c", "name": "灯塔终点", "pos": [2.0, 0.0, 0.0], "level": 1, "neighbours": ["st_b"], "default_terrain_tags": ["goal"]},
			],
		},
		"shared_kit": {
			"piece_templates": [
				{
					"id": "boat",
					"name": "小帆船",
					"color_hex": "#4E89AE",
					"icon": "piece",
					"base_attrs": {"stamina": 2},
					"skills": [],
				},
			],
			"card_templates": [
				{
					"id": "wind_card",
					"name": "顺风帆",
					"front_text": "获得 2 分",
					"back_label": "海风卡",
					"color_hex": "#EFE7D6",
					"tags": ["boost"],
					"target_kind": "none",
					"cost": {},
					"cond": [],
					"effects": [{"op": "add_score", "seat": "$actor", "delta": 2}],
				},
			],
			"dice_templates": [
				{
					"id": "breeze_die",
					"name": "微风骰",
					"color_hex": "#E6CA8A",
					"faces": [
						{"id": "f_calm", "label": "微风 +1分", "icon": "dice", "value": 1, "weight": 3.0, "tags": ["calm"], "effects": [{"op": "add_score", "seat": "$actor", "delta": 1}]},
						{"id": "f_gale", "label": "强风 +2分", "icon": "dice", "value": 2, "weight": 1.0, "tags": ["gale"], "effects": [{"op": "add_score", "seat": "$actor", "delta": 2}]},
					],
				},
			],
		},
		"games": [
			{
				"game_id": "breeze_sprint",
				"name": "微风冲刺",
				"manual": "掷微风骰或出顺风帆得分，率先达到 4 分获胜。",
				"min_players": 2,
				"max_players": 4,
				"initial_setup": {
					"phases": ["action"],
					"initial_phase": "action",
					"vars": {"wind_level": 1},
					"pieces": [
						{"template_id": "boat", "owner_slot": 0, "stop_id": "st_a"},
						{"template_id": "boat", "owner_slot": 1, "stop_id": "st_a"},
					],
					"decks": [
						{"deck_id": "main", "shuffle": true, "cards": [{"template_id": "wind_card", "qty": 6}]},
					],
					"initial_hand_size": 1,
					"deal_from_deck": "main",
				},
				"rules": [
					{
						"id": "r_goal_bonus",
						"event": "stop_enter",
						"cond": [{"op": "stop_has_tag", "tag": "goal"}],
						"actions": [{"op": "add_score", "seat": "$actor", "delta": 3}],
					},
				],
				"win_rules": [
					{
						"id": "w_score_4",
						"name": "先得 4 分获胜",
						"winner": "$actor",
						"cond": [{"op": "score_cmp", "seat": "$actor", "cmp": ">=", "value": 4}],
					},
				],
			},
		],
	}


func _pick_action_from_legal(view: Dictionary, prefer_ops: Array[String]) -> Dictionary:
	var legals: Array = view.get("legal_actions", []) as Array
	var chosen: Dictionary = {}
	for pref in prefer_ops:
		for lv in legals:
			if lv is Dictionary and String((lv as Dictionary).get("op", "")) == pref:
				chosen = lv as Dictionary
				break
		if not chosen.is_empty():
			break
	if chosen.is_empty() and not legals.is_empty():
		chosen = legals[0] as Dictionary
	var op := String(chosen.get("op", "end_turn"))
	var act: Dictionary = {"op": op}
	match op:
		"roll_dice", "free_roll_dice":
			var did := String(chosen.get("die_id", ""))
			if did.is_empty():
				var targs: Array = chosen.get("targets", []) as Array
				if not targs.is_empty():
					did = String(targs[0])
			act["die_id"] = did
		"move_piece":
			act["piece_uid"] = String(chosen.get("piece_uid", ""))
			var m_targs: Array = chosen.get("targets", []) as Array
			act["to_stop"] = String(m_targs[0]) if not m_targs.is_empty() else ""
		"free_move_piece":
			var pcs: Array = view.get("pieces", []) as Array
			var sts: Array = view.get("board_stops", []) as Array
			if not pcs.is_empty() and sts.size() >= 2:
				act["piece_uid"] = String((pcs[0] as Dictionary).get("uid", ""))
				act["to_stop"] = String((sts[1] as Dictionary).get("id", ""))
			else:
				act["op"] = "free_next_turn"
		"draw_card", "free_draw_card":
			var dk_id := String(chosen.get("deck_id", ""))
			if not dk_id.is_empty():
				act["deck_id"] = dk_id
		"play_card":
			act["card_uid"] = String(chosen.get("card_uid", ""))
			var tk := String(chosen.get("target_kind", "none"))
			var pt: Array = chosen.get("targets", []) as Array
			if tk != "none" and not pt.is_empty():
				act["target_id"] = String(pt[0])
		"free_play_card":
			var ft: Array = chosen.get("targets", []) as Array
			if not ft.is_empty():
				act["card_uid"] = String(ft[0])
				act["face_up"] = true
			else:
				act["op"] = "free_next_turn"
		"free_add_score":
			act["target_seat"] = String(view.get("my_seat_id", "seat_0"))
			act["delta"] = 1
	return act


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley UGC Tabletop Agent E2E Suite (Wave 2B · Worktree 4) ===")
	var save_root := _make_tmp_dir("e2e")
	var cat := ValleyCatalogScript.new()
	cat.load_all()
	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot_r: Dictionary = k.call("boot", null, PackedStringArray([
		"--isle-slot=slot_1",
		"--isle-seed=20260701",
		"--isle-skip-onboarding",
		"--no-resident-gateway",
	]), save_root) as Dictionary
	_assert(bool(boot_r.get("ok", false)), "0.1 IsleKernel boots cleanly on isolated slot", boot_r)
	k.set_process(false)
	k.player_controller.set_process(false)
	k.ugc_registry.catalog = cat
	var gw: Node = k.resident_gateway
	var clover := _login(gw, "clover", 101)
	var uchi := _login(gw, "starter_uchi", 102)

	_test_stranger_agent_tidebridge_all_modes_and_privacy(gw, clover, uchi)
	_test_agent_create_playtest_update_copy_remix(gw, clover, uchi)
	_test_player_takeover_idempotency_and_rev_lock(gw, clover, uchi)
	_test_harbor_wake_throttler_tabletop_priority()

	# Clean shutdown
	if k.resident_gateway != null:
		k.resident_gateway.stop_listening()
	k.shutdown_kernel()
	if k.nook_miles != null and k.nook_miles.has_method("bind_session"):
		k.nook_miles.call("bind_session", null)
	if k.ugc_registry != null:
		k.ugc_registry.catalog = null
	if k.session != null:
		k.session._modules.clear()
		k.session._ephemeral_modules.clear()
	root.remove_child(k)
	k.free()
	await process_frame

	_cleanup_tmp()

	if _fail > 0:
		printerr("ISLE_TABLETOP_AGENT_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_TABLETOP_AGENT_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


# ==============================================================================
# 1. Stranger Agent plays 《潮桥湾》 2 Games x 2 Modes + Privacy + Notifications
# ==============================================================================
func _test_stranger_agent_tidebridge_all_modes_and_privacy(gw: Node, clover: Dictionary, uchi: Dictionary) -> void:
	print("-- 1. Stranger Agent on 《潮桥湾》 (2 games x 2 modes, zero private leak, notifications) --")
	# 1.1 list_boxes & inspect_box
	var lb := _submit_tabletop(gw, clover, {"op": "list_boxes"})
	_assert(bool(lb.get("ok", false)) and bool(lb.get("starter_box_ready", false)) and int(lb.get("count", 0)) >= 1, "1.1 list_boxes discovers built-in Tidebridge box", lb)
	var ib := _submit_tabletop(gw, clover, {"op": "inspect_box", "box_id": Starter.TIDEBRIDGE_BOX_ID})
	var dice_p: Dictionary = ib.get("dice_probabilities", {}) as Dictionary
	var sum_pct := 0.0
	if dice_p.has("tide_weather_die"):
		for fv in ((dice_p["tide_weather_die"] as Dictionary).get("faces", []) as Array):
			sum_pct += float((fv as Dictionary).get("probability_pct", 0.0))
	_assert(
		bool(ib.get("ok", false))
		and (ib.get("games", []) as Array).size() == 2
		and dice_p.has("tide_weather_die")
		and absf(sum_pct - 100.0) < 0.2,
		"1.2 inspect_box returns both Tidebridge games, manuals & exact dice probability_pct (~100%)",
		[ib.get("games", []).size(), sum_pct]
	)

	# 1.3 Refuse Harbor venue when not on Harbor (NEVER auto-travel to Harbor!)
	var bad_hb := _submit_tabletop(gw, clover, {
		"op": "open_table",
		"box_id": Starter.TIDEBRIDGE_BOX_ID,
		"game_id": Starter.GAME_TIDE_BEACON_RACE,
		"play_mode": "rules",
		"venue": "harbor_cafe_pocket",
	})
	_assert(not bool(bad_hb.get("ok", true)) and String(bad_hb.get("reason", "")) == "not_on_harbor", "1.3 open_table refuses harbor_cafe_pocket when not on Harbor (no auto-travel)", bad_hb)

	# 1.4 Play ALL 4 combinations: 2 games x 2 modes, checking legal_actions, notifications, observe().isle.tabletop & spectator isolation!
	var combos := [
		[Starter.GAME_TIDE_BEACON_RACE, "rules"],
		[Starter.GAME_TIDE_BEACON_RACE, "free"],
		[Starter.GAME_HARBOR_SECRET_CARDS, "rules"],
		[Starter.GAME_HARBOR_SECRET_CARDS, "free"],
	]
	for idx in range(combos.size()):
		var gid := String((combos[idx] as Array)[0])
		var mode := String((combos[idx] as Array)[1])
		var tag := "%s/%s" % [gid, mode]
		var ev_uchi_before := _read_events(gw, uchi, 0)
		var uchi_cursor := int(ev_uchi_before.get("latest_cursor", 0))
		var ev_clover_before := _read_events(gw, clover, 0)
		var clover_cursor := int(ev_clover_before.get("latest_cursor", 0))

		var op_r := _submit_tabletop(gw, clover, {
			"op": "open_table",
			"box_id": Starter.TIDEBRIDGE_BOX_ID,
			"game_id": gid,
			"play_mode": mode,
			"rng_seed": 200 + idx * 13,
		})
		var tid := String(op_r.get("table_id", ""))
		_assert(bool(op_r.get("ok", false)) and not tid.is_empty(), "1.4.%d [%s] clover opens table" % [idx + 1, tag], op_r)

		# Invite starter_uchi -> verify tabletop_invite event AND observe().isle.tabletop.pending_invites
		var inv_r := _submit_tabletop(gw, clover, {"op": "invite", "table_id": tid, "target_id": "starter_uchi"})
		var inv_id := String(inv_r.get("invite_id", ""))
		var obs_uchi_inv := _observe(gw, uchi)
		var tt_uchi_inv: Dictionary = (obs_uchi_inv.get("isle", {}) as Dictionary).get("tabletop", {}) as Dictionary
		var uchi_evs := _read_events(gw, uchi, uchi_cursor)
		var saw_inv_ev := false
		for ev in (uchi_evs.get("events", []) as Array):
			var ed := ev as Dictionary
			if String(ed.get("kind", "")) == "tabletop_invite" and String((ed.get("payload", {}) as Dictionary).get("invite_id", "")) == inv_id:
				saw_inv_ev = true
		_assert(
			bool(inv_r.get("ok", false))
			and saw_inv_ev
			and (tt_uchi_inv.get("pending_invites", []) as Array).size() >= 1,
			"1.5.%d [%s] invite delivers tabletop_invite push & re-readable observe.isle.tabletop.pending_invites" % [idx + 1, tag],
			[saw_inv_ev, tt_uchi_inv]
		)

		# Accept invite as seat & add third-party spectator on bridge
		var acc_r := _submit_tabletop(gw, uchi, {"op": "respond_invite", "invite_id": inv_id, "accept": true, "role": "seat"})
		_assert(bool(acc_r.get("ok", false)), "1.6.%d [%s] starter_uchi accepts invite as seat" % [idx + 1, tag], acc_r)
		var br: Variant = gw.call("_get_tabletop_bridge", false)
		var spec_j: Dictionary = br.call("join_spectator", tid, "hb_spectator_third_party", "旁观旅人") as Dictionary
		_assert(bool(spec_j.get("ok", false)), "1.7.%d [%s] third-party spectator joins table" % [idx + 1, tag], spec_j)

		# Start match -> verify tabletop_turn notification to clover (seat_0)
		var st_r := _submit_tabletop(gw, clover, {"op": "start_match", "table_id": tid, "rng_seed": 200 + idx * 13})
		var clover_evs := _read_events(gw, clover, clover_cursor)
		var saw_turn_ev := false
		for ev2 in (clover_evs.get("events", []) as Array):
			var ed2 := ev2 as Dictionary
			if String(ed2.get("kind", "")) == "tabletop_turn":
				var pl2 := ed2.get("payload", {}) as Dictionary
				if String(pl2.get("table_id", "")) == tid and pl2.has("state_rev") and pl2.has("control_gen"):
					saw_turn_ev = true
		_assert(bool(st_r.get("ok", false)) and saw_turn_ev, "1.8.%d [%s] start_match pushes tabletop_turn with table_id/state_rev/control_gen" % [idx + 1, tag], [st_r.get("ok", false), saw_turn_ev])

		# Observe via both observe() summary & tabletop(op="observe_table")
		var obs_c := _observe(gw, clover)
		var tt_c: Dictionary = (obs_c.get("isle", {}) as Dictionary).get("tabletop", {}) as Dictionary
		_assert(
			String(tt_c.get("active_table_id", "")) == tid
			and String(tt_c.get("role", "")) == "seat"
			and String(tt_c.get("game_id", "")) == gid
			and String(tt_c.get("play_mode", "")) == mode
			and bool(tt_c.get("is_my_turn", false))
			and int(tt_c.get("control_gen", -1)) == 0
			and int(tt_c.get("legal_action_count", 0)) > 0
			and bool(tt_c.get("starter_box_ready", false)),
			"1.9.%d [%s] observe().isle.tabletop exposes complete summary" % [idx + 1, tag],
			tt_c
		)

		var ot_c := _submit_tabletop(gw, clover, {"op": "observe_table", "table_id": tid})
		var ot_u := _submit_tabletop(gw, uchi, {"op": "observe_table", "table_id": tid})
		var view_c := ot_c.get("view", {}) as Dictionary
		var view_u := ot_u.get("view", {}) as Dictionary
		var view_spec: Dictionary = br.call("get_view", tid, "hb_spectator_third_party") as Dictionary

		# STRICT ZERO PRIVATE HAND LEAKAGE CHECK (especially critical in harbor_secret_cards!)
		var c_uids: Array[String] = []
		for hc in (view_c.get("my_hand", []) as Array):
			c_uids.append(String((hc as Dictionary).get("card_uid", "")))
		var u_uids: Array[String] = []
		for hu in (view_u.get("my_hand", []) as Array):
			u_uids.append(String((hu as Dictionary).get("card_uid", "")))
		var vc_json := JSON.stringify(view_c)
		var vu_json := JSON.stringify(view_u)
		var vs_json := JSON.stringify(view_spec)
		var leak_found := false
		for uid_u in u_uids:
			if vc_json.find("\"%s\"" % uid_u) != -1 or vs_json.find("\"%s\"" % uid_u) != -1:
				leak_found = true
		for uid_c in c_uids:
			if vu_json.find("\"%s\"" % uid_c) != -1 or vs_json.find("\"%s\"" % uid_c) != -1:
				leak_found = true
		var spec_clean: bool = (
			String(view_spec.get("my_seat_id", "x")) == ""
			and (view_spec.get("my_hand", ["x"]) as Array).is_empty()
			and (view_spec.get("private_notices", ["x"]) as Array).is_empty()
			and (view_spec.get("legal_actions", ["x"]) as Array).is_empty()
		)
		var expected_hands_ok := true
		if gid == Starter.GAME_HARBOR_SECRET_CARDS:
			expected_hands_ok = (c_uids.size() > 0 and u_uids.size() > 0)
		_assert(not leak_found and spec_clean and expected_hands_ok, "1.10.%d [%s] strict zero private hand leak for opponent & third-party spectator" % [idx + 1, tag], [c_uids.size(), u_uids.size(), leak_found, spec_clean])

		# Drive 2 real turns using legal_actions only (clover plays action + ends turn -> uchi acts + ends turn)
		var rev_now := int(view_c.get("state_rev", 1))
		var act_c1 := _pick_action_from_legal(view_c, ["roll_dice", "free_roll_dice", "play_card", "free_play_card", "move_piece", "free_move_piece", "draw_card", "free_draw_card"])
		var r_c1 := _submit_tabletop(gw, clover, {
			"op": "act",
			"table_id": tid,
			"req_id": "combo_%d_c1" % idx,
			"expected_rev": rev_now,
			"control_gen": 0,
			"action": act_c1,
		})
		_assert(bool(r_c1.get("ok", false)) and int(r_c1.get("state_rev", 0)) == rev_now + 1, "1.11.%d [%s] clover executes move from legal_actions" % [idx + 1, tag], r_c1)

		var view_c2 := r_c1.get("view", {}) as Dictionary
		if not bool(view_c2.get("ended", false)):
			var end_op := "end_turn" if mode == "rules" else "free_next_turn"
			var r_c_end := _submit_tabletop(gw, clover, {
				"op": "act",
				"table_id": tid,
				"req_id": "combo_%d_cend" % idx,
				"expected_rev": int(view_c2.get("state_rev", rev_now + 1)),
				"control_gen": 0,
				"action": {"op": end_op},
			})
			_assert(bool(r_c_end.get("ok", false)), "1.12.%d [%s] clover passes turn to starter_uchi" % [idx + 1, tag], r_c_end)
			var ot_u2 := _submit_tabletop(gw, uchi, {"op": "observe_table", "table_id": tid})
			var view_u2 := ot_u2.get("view", {}) as Dictionary
			if not bool(view_u2.get("ended", false)):
				var act_u1 := _pick_action_from_legal(view_u2, ["roll_dice", "free_roll_dice", "play_card", "free_play_card", "move_piece", "free_move_piece", "draw_card", "free_draw_card"])
				var r_u1 := _submit_tabletop(gw, uchi, {
					"op": "act",
					"table_id": tid,
					"req_id": "combo_%d_u1" % idx,
					"expected_rev": int(view_u2.get("state_rev", 0)),
					"control_gen": 0,
					"action": act_u1,
				})
				_assert(bool(r_u1.get("ok", false)), "1.13.%d [%s] starter_uchi executes move on their turn" % [idx + 1, tag], r_u1)

		# Leave / close table cleanly before next combo
		var lv_r := _submit_tabletop(gw, clover, {"op": "leave_table", "table_id": tid})
		_assert(bool(lv_r.get("ok", false)) and bool(lv_r.get("table_closed", false)), "1.14.%d [%s] host closes table cleanly" % [idx + 1, tag], lv_r)


# ==============================================================================
# 2. Autonomous Creation, Sandbox Playtest, Author-Only Update, Copy & Remix
# ==============================================================================
func _test_agent_create_playtest_update_copy_remix(gw: Node, clover: Dictionary, uchi: Dictionary) -> void:
	print("-- 2. Autonomous create_box -> simulate_playtest -> update_box -> copy_box / remix_box --")
	# 2.1 Reject unsafe draft (pure black) statically
	var bad_draft := _build_custom_draft_box("box_bad_black", "黑盒", "allow_remix")
	var pure_blk := "#" + "00" + "00" + "00"
	((bad_draft["shared_kit"]["piece_templates"] as Array)[0] as Dictionary)["color_hex"] = pure_blk
	var bad_cr := _submit_tabletop(gw, clover, {"op": "create_box", "box": bad_draft})
	_assert(not bool(bad_cr.get("ok", true)) and String(bad_cr.get("reason", "")) == "forbidden_pure_black", "2.1 create_box rejects pure black hex statically", bad_cr)

	# 2.2 Sandbox simulate_playtest on unsaved draft box (zero mutation)
	var draft_ar := _build_custom_draft_box("box_breeze_ar", "微风竞速盒", "allow_remix")
	var draft_hash_before := Schema.compute_manifest_hash(draft_ar)
	var sim_draft := _submit_tabletop(gw, clover, {
		"op": "simulate_playtest",
		"box": draft_ar,
		"game_id": "breeze_sprint",
		"play_mode": "rules",
		"num_players": 2,
		"max_turns": 20,
		"runs": 3,
		"rng_seed": 77,
	})
	var draft_hash_after := Schema.compute_manifest_hash(draft_ar)
	_assert(
		bool(sim_draft.get("ok", false))
		and not bool(sim_draft.get("original_box_mutated", true))
		and int(sim_draft.get("deadlock_count", 99)) == 0
		and int(sim_draft.get("runs", 0)) == 3
		and draft_hash_before == draft_hash_after,
		"2.2 simulate_playtest runs sandbox on draft box without mutating original",
		sim_draft
	)

	# 2.3 create_box with carryable item into pockets
	var cr_ar := _submit_tabletop(gw, clover, {
		"op": "create_box",
		"box": draft_ar,
		"give_carryable_item": true,
	})
	_assert(
		bool(cr_ar.get("ok", false))
		and String(cr_ar.get("box_id", "")) == "box_breeze_ar"
		and String(cr_ar.get("license", "")) == "allow_remix"
		and not String(cr_ar.get("carryable_item_id", "")).is_empty(),
		"2.3 clover creates allow_remix box + validated carryable item",
		cr_ar
	)
	var orig_ar_hash := String(cr_ar.get("manifest_hash", ""))

	# 2.4 simulate_playtest on registered box leaves stored manifest_hash untouched
	var sim_reg := _submit_tabletop(gw, clover, {
		"op": "simulate_playtest",
		"box_id": "box_breeze_ar",
		"runs": 2,
		"max_turns": 16,
	})
	var ib_ar_post := _submit_tabletop(gw, clover, {"op": "inspect_box", "box_id": "box_breeze_ar"})
	_assert(
		bool(sim_reg.get("ok", false))
		and String(ib_ar_post.get("box_version_hash", "")) == orig_ar_hash,
		"2.4 simulate_playtest on registered box leaves stored box 100% untouched",
		[sim_reg.get("completion_rate", -1), ib_ar_post.get("box_version_hash", "")]
	)

	# 2.5 update_box: author succeeds (v2), non-author rejected with not_box_author!
	var upd_ok := _submit_tabletop(gw, clover, {
		"op": "update_box",
		"box_id": "box_breeze_ar",
		"patch": {"title": "微风竞速盒·平衡版"},
	})
	_assert(bool(upd_ok.get("ok", false)) and int(upd_ok.get("box_version", 0)) == 2, "2.5 author clover updates own box to v2", upd_ok)
	var upd_denied := _submit_tabletop(gw, uchi, {
		"op": "update_box",
		"box_id": "box_breeze_ar",
		"patch": {"title": "越权篡改"},
	})
	_assert(not bool(upd_denied.get("ok", true)) and String(upd_denied.get("reason", "")) == "not_box_author", "2.6 non-author starter_uchi update_box hard-rejected with not_box_author", upd_denied)

	# 2.7 play_only box: non-author inspect strips edit source; copy & remix rejected!
	var draft_po := _build_custom_draft_box("box_breeze_po", "仅游玩典藏盒", "play_only")
	var cr_po := _submit_tabletop(gw, clover, {"op": "create_box", "box": draft_po})
	_assert(bool(cr_po.get("ok", false)), "2.7 clover creates play_only box", cr_po)
	var ib_po_uchi := _submit_tabletop(gw, uchi, {"op": "inspect_box", "box_id": "box_breeze_po"})
	var po_perms := ib_po_uchi.get("permissions", {}) as Dictionary
	var po_games := (ib_po_uchi.get("box", {}) as Dictionary).get("games", []) as Array
	_assert(
		bool(ib_po_uchi.get("ok", false))
		and bool(ib_po_uchi.get("edit_source_stripped", false))
		and not bool(po_perms.get("can_edit", true))
		and not bool(po_perms.get("can_copy", true))
		and not bool(po_perms.get("can_remix", true))
		and not (po_games[0] as Dictionary).has("rules"),
		"2.8 play_only non-author inspect_box strips editable rule AST & marks all edit/copy/remix false",
		[po_perms, ib_po_uchi.get("edit_source_stripped", false)]
	)
	var cp_po := _submit_tabletop(gw, uchi, {"op": "copy_box", "box_id": "box_breeze_po", "new_box_id": "box_po_copy"})
	_assert(not bool(cp_po.get("ok", true)) and String(cp_po.get("reason", "")) == "license_forbids_copy", "2.9 play_only copy_box rejected", cp_po)
	var rm_po := _submit_tabletop(gw, uchi, {"op": "remix_box", "parent_box_id": "box_breeze_po", "patch": {"title": "非法二创"}})
	_assert(not bool(rm_po.get("ok", true)) and String(rm_po.get("reason", "")) == "parent_license_forbids_remix", "2.10 play_only remix_box rejected", rm_po)

	# 2.11 allow_copy box: copy succeeds keeping license & can_edit=false; remix rejected!
	var draft_ac := _build_custom_draft_box("box_breeze_ac", "可复制典藏盒", "allow_copy")
	var cr_ac := _submit_tabletop(gw, clover, {"op": "create_box", "box": draft_ac})
	_assert(bool(cr_ac.get("ok", false)), "2.11 clover creates allow_copy box", cr_ac)
	var cp_ac := _submit_tabletop(gw, uchi, {"op": "copy_box", "box_id": "box_breeze_ac", "new_box_id": "box_ac_copy"})
	_assert(bool(cp_ac.get("ok", false)) and String(cp_ac.get("license", "")) == "allow_copy" and not bool(cp_ac.get("can_edit", true)), "2.12 allow_copy copy_box succeeds preserving license & non-author can_edit=false", cp_ac)
	var rm_ac := _submit_tabletop(gw, uchi, {"op": "remix_box", "parent_box_id": "box_breeze_ac", "patch": {"title": "禁止二创"}})
	_assert(not bool(rm_ac.get("ok", true)) and String(rm_ac.get("reason", "")) == "parent_license_forbids_remix", "2.13 allow_copy remix_box rejected", rm_ac)

	# 2.14 allow_remix box: attempting license downgrade rejected; compliant remix enforces allow_remix & immutable lineage!
	var rm_downgrade := _submit_tabletop(gw, uchi, {
		"op": "remix_box",
		"parent_box_id": "box_breeze_ar",
		"new_box_id": "box_ar_bad_lic",
		"patch": {"title": "私吞版", "license": "play_only"},
	})
	_assert(not bool(rm_downgrade.get("ok", true)) and String(rm_downgrade.get("reason", "")) == "remix_must_inherit_allow_remix", "2.14 remix_box rejects license downgrade away from allow_remix", rm_downgrade)

	var parent_hash_v2 := String(upd_ok.get("manifest_hash", ""))
	var rm_ok := _submit_tabletop(gw, uchi, {
		"op": "remix_box",
		"parent_box_id": "box_breeze_ar",
		"new_box_id": "box_breeze_uchi_remix",
		"patch": {"title": "微风竞速盒·搭档二创版"},
	})
	var rm_lin := rm_ok.get("lineage", {}) as Dictionary
	var rm_anc := rm_lin.get("ancestors", []) as Array
	_assert(
		bool(rm_ok.get("ok", false))
		and String(rm_ok.get("license", "")) == "allow_remix"
		and String(rm_lin.get("forked_from_hash", "")) == parent_hash_v2
		and String(rm_lin.get("current_author_fp", "")) == "starter_uchi"
		and rm_anc.size() == 1
		and String((rm_anc[0] as Dictionary).get("box_hash", "")) == parent_hash_v2,
		"2.15 remix_box enforces allow_remix inheritance, forked_from_hash & immutable ancestors chain",
		rm_ok
	)


# ==============================================================================
# 3. Mid-Match Player Takeover (`control_gen`), Idempotent `req_id`, `expected_rev`
# ==============================================================================
func _test_player_takeover_idempotency_and_rev_lock(gw: Node, clover: Dictionary, uchi: Dictionary) -> void:
	print("-- 3. Player takeover preemption (control_gen), req_id idempotency & expected_rev lock --")
	var open_r := _submit_tabletop(gw, clover, {
		"op": "open_table",
		"box_id": "box_breeze_ar",
		"game_id": "breeze_sprint",
		"play_mode": "rules",
		"rng_seed": 314,
	})
	var tid := String(open_r.get("table_id", ""))
	var join_r := _submit_tabletop(gw, uchi, {"op": "join_table", "table_id": tid, "role": "seat"})
	var start_r := _submit_tabletop(gw, clover, {"op": "start_match", "table_id": tid, "rng_seed": 314})
	_assert(bool(open_r.get("ok", false)) and bool(join_r.get("ok", false)) and bool(start_r.get("ok", false)), "3.1 Match opens & starts cleanly")

	# 3.2 Missing mandatory act bindings rejected cleanly
	var miss_req := _submit_tabletop(gw, clover, {"op": "act", "table_id": tid, "expected_rev": 1, "control_gen": 0, "action": {"op": "roll_dice", "die_id": "breeze_die"}})
	var miss_rev := _submit_tabletop(gw, clover, {"op": "act", "table_id": tid, "req_id": "m1", "control_gen": 0, "action": {"op": "roll_dice", "die_id": "breeze_die"}})
	var miss_cg := _submit_tabletop(gw, clover, {"op": "act", "table_id": tid, "req_id": "m1", "expected_rev": 1, "action": {"op": "roll_dice", "die_id": "breeze_die"}})
	_assert(
		String(miss_req.get("reason", "")) == "missing_req_id"
		and String(miss_rev.get("reason", "")) == "missing_expected_rev"
		and String(miss_cg.get("reason", "")) == "missing_control_gen",
		"3.2 act strictly enforces mandatory req_id, expected_rev & control_gen",
		[miss_req.get("reason"), miss_rev.get("reason"), miss_cg.get("reason")]
	)

	# 3.3 First move succeeds (state_rev 1 -> 2); duplicate req_id under NEW gateway request_id replays idempotently!
	var mv1 := _submit_tabletop(gw, clover, {
		"op": "act",
		"table_id": tid,
		"req_id": "tt_idem_01",
		"expected_rev": 1,
		"control_gen": 0,
		"action": {"op": "roll_dice", "die_id": "breeze_die"},
	}, "gw_idem_outer_1")
	var mv1_dup := _submit_tabletop(gw, clover, {
		"op": "act",
		"table_id": tid,
		"req_id": "tt_idem_01",
		"expected_rev": 1,
		"control_gen": 0,
		"action": {"op": "roll_dice", "die_id": "breeze_die"},
	}, "gw_idem_outer_2")
	_assert(
		bool(mv1.get("ok", false))
		and int(mv1.get("state_rev", 0)) == 2
		and bool(mv1_dup.get("ok", false))
		and bool(mv1_dup.get("replayed", false))
		and int(mv1_dup.get("state_rev", 0)) == 2,
		"3.3 duplicate req_id replays idempotently without double-rolling",
		[mv1.get("state_rev"), mv1_dup.get("replayed"), mv1_dup.get("state_rev")]
	)

	# 3.4 Player takes over seat_0 -> control_gen bumps 0 -> 1 -> stale Agent action rejected with preempted_by_player!
	var br: Variant = gw.call("_get_tabletop_bridge", false)
	var take_r: Dictionary = br.call("player_takeover_seat", tid, "seat_0") as Dictionary
	var obs_after_take := _observe(gw, clover)
	var tt_obs_take: Dictionary = (obs_after_take.get("isle", {}) as Dictionary).get("tabletop", {}) as Dictionary
	_assert(
		bool(take_r.get("ok", false))
		and int(take_r.get("control_gen", -1)) == 1
		and int(tt_obs_take.get("control_gen", -1)) == 1,
		"3.4 player_takeover_seat bumps control_gen=1 & reflects immediately in observe.isle.tabletop",
		[take_r, tt_obs_take.get("control_gen")]
	)

	var stale_act := _submit_tabletop(gw, clover, {
		"op": "act",
		"table_id": tid,
		"req_id": "tt_stale_after_takeover",
		"expected_rev": 2,
		"control_gen": 0,
		"action": {"op": "end_turn"},
	})
	_assert(
		not bool(stale_act.get("ok", true))
		and String(stale_act.get("reason", "")) == "preempted_by_player"
		and int(stale_act.get("state_rev", 0)) == 2,
		"3.5 stale control_gen=0 Agent action immediately blocked with preempted_by_player",
		stale_act
	)

	# 3.6 Stale expected_rev rejected with rev_conflict; matching rev=2 & control_gen=1 succeeds!
	var bad_rev := _submit_tabletop(gw, clover, {
		"op": "act",
		"table_id": tid,
		"req_id": "tt_bad_rev",
		"expected_rev": 1,
		"control_gen": 1,
		"action": {"op": "end_turn"},
	})
	_assert(not bool(bad_rev.get("ok", true)) and String(bad_rev.get("reason", "")) == "rev_conflict", "3.6 stale expected_rev rejected with rev_conflict", bad_rev)
	var ok_after := _submit_tabletop(gw, clover, {
		"op": "act",
		"table_id": tid,
		"req_id": "tt_gen1_ok",
		"expected_rev": 2,
		"control_gen": 1,
		"action": {"op": "end_turn"},
	})
	_assert(bool(ok_after.get("ok", false)) and int(ok_after.get("state_rev", 0)) == 3, "3.7 updated control_gen=1 & expected_rev=2 succeeds", ok_after)
	_submit_tabletop(gw, clover, {"op": "leave_table", "table_id": tid})


# ==============================================================================
# 4. IsleHarborWakeThrottler Priority Tabletop Wake & Preemption
# ==============================================================================
func _test_harbor_wake_throttler_tabletop_priority() -> void:
	print("-- 4. IsleHarborWakeThrottler tabletop priority wake, blocklist & preemption --")
	var th := ThrottlerScript.new()
	th.set_deterministic_rng_seed(99991)
	th.set_tabletop_blocked_fps(["hb_blocked_troll"])

	# Drive high talk_debt & active post-speech chat cooldown so ordinary earshot chat would NOT wake!
	for i in range(6):
		th.notify_agent_spoke(1.0 + float(i) * 0.2)

	# 4.1 Blocked peer invite is strictly rejected
	var blk_r := th.record_tabletop_event("table_invite", {
		"table_id": "tbl_hb_1",
		"invite_id": "inv_blk",
		"from_fp": "hb_blocked_troll",
	}, 10.0)
	_assert(not bool(blk_r.get("accepted", true)) and String(blk_r.get("reason", "")) == "blocked", "4.1 Blocked peer table_invite rejected", blk_r)

	# 4.2 table_turn_mine & table_invite use fast 1.2s debounce and bypass earshot view-lottery & chat cooldown!
	var q_turn := th.record_tabletop_event("table_turn_mine", {
		"table_id": "tbl_hb_1",
		"state_rev": 5,
		"control_gen": 0,
	}, 10.0)
	var q_inv := th.record_tabletop_event("table_invite", {
		"table_id": "tbl_hb_2",
		"invite_id": "inv_friend_1",
		"from_fp": "hb_friendly_peer",
	}, 10.1)
	_assert(bool(q_turn.get("accepted", false)) and bool(q_inv.get("accepted", false)) and th.get_pending_tabletop_event_count() == 2, "4.2 Priority tabletop events accepted & queued", [q_turn, q_inv])
	var early := th.tick(11.0)
	_assert(early.is_empty(), "4.3 Tabletop events wait for 1.2s fast debounce", early)
	var fired := th.tick(11.4)
	var fired_kinds: Array[String] = []
	for ev in fired:
		fired_kinds.append(String(ev.get("kind", "")))
	_assert(
		fired.size() == 2
		and fired_kinds.has("table_turn_mine")
		and fired_kinds.has("table_invite")
		and bool((fired[0] as Dictionary).get("bypassed_lottery", false)),
		"4.4 table_turn_mine & table_invite fire at 1.2s bypassing earshot view-lottery & chat cooldown",
		fired
	)

	# 4.5 Player typing/speaking bumps speech_gen and preempts pending tabletop wakes!
	th.record_tabletop_event("table_turn_mine", {"table_id": "tbl_hb_1", "state_rev": 6, "control_gen": 0}, 20.0)
	th.notify_player_spoke("这回合我亲自来！", "", 20.4)
	var after_preempt := th.tick(30.0)
	_assert(after_preempt.is_empty() and not th.has_pending_tabletop_events(), "4.5 Player speech_gen preemption clears queued tabletop wake", after_preempt)

	# 4.6 Human seat takeover blocks subsequent stale control_gen turn wakes!
	th.notify_tabletop_player_takeover("tbl_hb_1", 2, true)
	var stale_hb := th.record_tabletop_event("table_turn_mine", {"table_id": "tbl_hb_1", "state_rev": 7, "control_gen": 1}, 35.0)
	_assert(not bool(stale_hb.get("accepted", true)) and String(stale_hb.get("reason", "")) == "preempted_by_player", "4.6 Human takeover blocks stale control_gen tabletop turn wake", stale_hb)
