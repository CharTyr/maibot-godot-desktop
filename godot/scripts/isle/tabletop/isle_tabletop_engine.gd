extends RefCounted
class_name IsleTabletopEngine
## Pure deterministic dual-mode (Free Sandbox + Declarative Rules) tabletop adjudication engine.
##
## Core invariants (100% parity with Harbor Worker TS):
##   1. Strict separation of component definitions, runtime instances (card_uid/piece_uid),
##      ordered containers (decks/hands/discard/table_cards), and per-viewer visibility.
##   2. Deterministic injectable RNG queue + xorshift32 fallback; dice rolls strictly consume
##      IsleTabletopSchema.compute_effective_dice(...) and reject zero total weight.
##   3. Every apply_action / apply_world_event takes an atomic state+RNG snapshot and rolls back
##      completely on any error or when rule cascade steps exceed MAX_STEPS_PER_ACTION (64).
##   4. Idempotent req_id receipt cache, expected_rev optimistic locking, and control_gen
##      preemption when a human player takes over a seat from an Agent.
##   5. Unified build_view_for(viewer_id) guarantees zero leakage of hidden hands or deck order.

const Schema = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")

const MAX_PUBLIC_LOG: int = 64
const MAX_PRIVATE_NOTICES: int = 32
const MAX_PROCESSED_REQS: int = 128
const MAX_DICE_MODS: int = 64
const MAX_HAND_SIZE: int = 10
const MAX_ROLLS_PER_TURN: int = 1
const MAX_DRAWS_PER_TURN: int = 2
const MAX_CARD_PLAYS_PER_TURN: int = 2
const MAX_SCORE_DELTA: int = 1000000

var _box_manifest: Dictionary = {}
var _box_version_hash: String = ""
var _game_def: Dictionary = {}
var _piece_templates: Dictionary = {} # template_id -> Dictionary
var _card_templates: Dictionary = {}  # template_id -> Dictionary
var _dice_templates: Dictionary = {}  # die_id -> Dictionary
var _terrain_defs: Dictionary = {}    # terrain_tag -> Dictionary
var _sorted_rules: Array[Dictionary] = []

var _state: Dictionary = {}
var _injected_rng: Array[float] = []
var _action_steps: int = 0
var _emitted_events: Array[Dictionary] = []
var _session_active: bool = false

static var _runtime_seed_seq: int = 0


static func _is_strict_nonneg_int(v: Variant) -> bool:
	if v is int:
		return int(v) >= 0
	if v is float:
		var fv := float(v)
		return is_finite(fv) and not is_nan(fv) and fv >= 0.0 and fv <= 9007199254740991.0 and fv == floor(fv)
	return false


static func _is_finite_value(v: Variant) -> bool:
	if v is float:
		var fv := float(v)
		return is_finite(fv) and not is_nan(fv)
	return true


static func _sanitize_rng_float(fv: Variant) -> float:
	if not (fv is int or fv is float):
		return 0.0
	var f := float(fv)
	if is_nan(f) or not is_finite(f):
		return 0.0
	return clampf(f, 0.0, 0.99999994)


static func _generate_runtime_seed_u32() -> int:
	_runtime_seed_seq += 1
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var r1 := rng.randi() & 0xFFFFFFFF
	var r2 := rng.randi() & 0xFFFFFFFF
	var ticks := int(Time.get_ticks_usec()) & 0xFFFFFFFF
	var mixed := (r1 ^ ((ticks * 2654435761) & 0xFFFFFFFF) ^ ((r2 << 7) & 0xFFFFFFFF) ^ ((_runtime_seed_seq * 0x9E3779B9) & 0xFFFFFFFF)) & 0xFFFFFFFF
	return mixed if mixed != 0 else 0x9E3779B9


func is_active() -> bool:
	return _session_active


func inject_rng_floats(floats: Array) -> void:
	_injected_rng.clear()
	for fv in floats:
		_injected_rng.append(_sanitize_rng_float(fv))


func append_rng_floats(floats: Array) -> void:
	for fv in floats:
		_injected_rng.append(_sanitize_rng_float(fv))


func _next_rng_float() -> float:
	if not _injected_rng.is_empty():
		var v: float = _injected_rng[0]
		_injected_rng.remove_at(0)
		return v
	var x: int = int(_state.get("rng_state", 0x9E3779B9)) & 0xFFFFFFFF
	if x == 0:
		x = 0x9E3779B9
	x = (x ^ ((x << 13) & 0xFFFFFFFF)) & 0xFFFFFFFF
	x = (x ^ ((x >> 17) & 0xFFFFFFFF)) & 0xFFFFFFFF
	x = (x ^ ((x << 5) & 0xFFFFFFFF)) & 0xFFFFFFFF
	_state["rng_state"] = x
	return float(x) / 4294967296.0


func _alloc_uid(prefix: String) -> String:
	var n: int = int(_state.get("next_uid", 1))
	_state["next_uid"] = n + 1
	return "%s_%d" % [prefix, n]


func get_state_snapshot() -> Dictionary:
	return _state.duplicate(true)


func get_canonical_state_hash() -> String:
	return Schema.compute_hash(_state)


func get_state_rev() -> int:
	return int(_state.get("state_rev", 0))


func get_table_id() -> String:
	return String(_state.get("table_id", ""))


func start_session(
	box: Dictionary,
	game_id: String,
	play_mode: String,
	seats: Array,
	rng_seed: int = 0,
	table_id: String = ""
) -> Dictionary:
	var clean_mode := play_mode.strip_edges().to_lower()
	if not (clean_mode in Schema.PLAY_MODES):
		return {"ok": false, "error": "invalid_play_mode", "play_mode": play_mode}

	var val_res := Schema.validate_box_manifest(box, false)
	if not bool(val_res.get("ok", false)):
		return {"ok": false, "error": "invalid_box_manifest", "detail": val_res}

	var g_def := Schema.get_game_def(box, game_id)
	if g_def.is_empty():
		return {"ok": false, "error": "unknown_game_id", "game_id": game_id}

	var min_p := int(g_def.get("min_players", 1))
	var max_p := int(g_def.get("max_players", Schema.MAX_PLAYERS))
	if seats.is_empty() or seats.size() > max_p:
		return {"ok": false, "error": "invalid_seat_count", "count": seats.size(), "min": min_p, "max": max_p}
	if clean_mode == "rules" and seats.size() < min_p:
		return {"ok": false, "error": "not_enough_players", "count": seats.size(), "min": min_p}

	# Cache immutable definitions (never mutated by runtime actions!)
	_box_manifest = Schema.strip_runtime_fields(box)
	_box_version_hash = Schema.compute_manifest_hash(_box_manifest)
	_game_def = g_def.duplicate(true)
	_piece_templates.clear()
	_card_templates.clear()
	_dice_templates.clear()
	_terrain_defs.clear()
	_sorted_rules.clear()

	var kit := _box_manifest["shared_kit"] as Dictionary
	for pv in (kit.get("piece_templates", []) as Array):
		var pd := (pv as Dictionary).duplicate(true)
		_piece_templates[String(pd["id"])] = pd
	for cv in (kit.get("card_templates", []) as Array):
		var cd := (cv as Dictionary).duplicate(true)
		_card_templates[String(cd["id"])] = cd
	for dv in (kit.get("dice_templates", []) as Array):
		var dd := (dv as Dictionary).duplicate(true)
		_dice_templates[String(dd["id"])] = dd
	if _game_def.get("terrain_defs") is Dictionary:
		_terrain_defs = (_game_def["terrain_defs"] as Dictionary).duplicate(true)

	# Sort rules deterministically: priority desc, declaration index asc
	var raw_rules: Array = _game_def.get("rules", []) as Array if _game_def.get("rules") is Array else []
	var indexed_rules: Array[Dictionary] = []
	for ri in range(raw_rules.size()):
		var rd := (raw_rules[ri] as Dictionary).duplicate(true)
		rd["_idx"] = ri
		indexed_rules.append(rd)
	indexed_rules.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa := int(a.get("priority", 0))
		var pb := int(b.get("priority", 0))
		if pa != pb:
			return pa > pb
		return int(a.get("_idx", 0)) < int(b.get("_idx", 0))
	)
	_sorted_rules = indexed_rules

	# Build seats
	var seat_order: Array[String] = []
	var seats_map: Dictionary = {}
	var hands_map: Dictionary = {}
	var scores_map: Dictionary = {}
	var priv_notices: Dictionary = {}
	for si in range(seats.size()):
		var sv: Variant = seats[si]
		if not (sv is Dictionary):
			return {"ok": false, "error": "invalid_seat_entry"}
		var sd := sv as Dictionary
		var sid := String(sd.get("seat_id", "seat_%d" % si)).strip_edges()
		if sid.is_empty() or seats_map.has(sid):
			return {"ok": false, "error": "duplicate_seat_id", "seat_id": sid}
		var pid := String(sd.get("player_id", sid)).strip_edges()
		var dname := String(sd.get("display_name", pid)).strip_edges()
		seat_order.append(sid)
		seats_map[sid] = {
			"seat_id": sid,
			"slot_index": si,
			"player_id": pid,
			"display_name": dname,
			"is_agent": bool(sd.get("is_agent", false)),
			"connected": true,
			"control_gen": maxi(0, int(sd.get("control_gen", 0))),
			"skipped": false,
		}
		hands_map[sid] = []
		scores_map[sid] = 0
		priv_notices[sid] = []

	# Build stops
	var board := _box_manifest["board"] as Dictionary
	var stops_map: Dictionary = {}
	var stop_order: Array[String] = []
	for stv in (board.get("stops", []) as Array):
		var std := stv as Dictionary
		var st_id := String(std["id"])
		var tags_arr: Array[String] = []
		if std.get("default_terrain_tags") is Array:
			for tv in (std["default_terrain_tags"] as Array):
				var ts := String(tv).strip_edges()
				if not ts.is_empty() and not tags_arr.has(ts):
					tags_arr.append(ts)
		var nbs_arr: Array[String] = []
		if std.get("neighbours") is Array:
			for nbv in (std["neighbours"] as Array):
				nbs_arr.append(String(nbv))
		stops_map[st_id] = {
			"id": st_id,
			"name": String(std.get("name", st_id)),
			"pos": (std.get("pos", [0.0, 0.0, 0.0]) as Array).duplicate(true),
			"level": int(std.get("level", 1)),
			"neighbours": nbs_arr,
			"terrain_tags": tags_arr,
		}
		stop_order.append(st_id)

	var setup_d: Dictionary = _game_def.get("initial_setup", {}) as Dictionary if _game_def.get("initial_setup") is Dictionary else {}
	var phases_in: Array = setup_d.get("phases", ["action"]) as Array if setup_d.get("phases") is Array else ["action"]
	var phases_arr: Array[String] = []
	for phv in phases_in:
		phases_arr.append(String(phv))
	if phases_arr.is_empty():
		phases_arr.append("action")
	var init_phase := String(setup_d.get("initial_phase", phases_arr[0]))
	var init_vars: Dictionary = (setup_d.get("vars", {}) as Dictionary).duplicate(true) if setup_d.get("vars") is Dictionary else {}
	if setup_d.get("starting_scores") is Dictionary:
		var ss_d := setup_d["starting_scores"] as Dictionary
		for si2 in range(seat_order.size()):
			var sid2 := seat_order[si2]
			if ss_d.has(sid2):
				scores_map[sid2] = int(ss_d[sid2])
			elif ss_d.has(str(si2)):
				scores_map[sid2] = int(ss_d[str(si2)])
			elif ss_d.has("default"):
				scores_map[sid2] = int(ss_d["default"])

	var seed_u32: int = (rng_seed & 0xFFFFFFFF) if rng_seed != 0 else _generate_runtime_seed_u32()
	if seed_u32 == 0:
		seed_u32 = 0x9E3779B9
	var resolved_tid := table_id.strip_edges()
	if resolved_tid.is_empty():
		resolved_tid = "tbl_%s_%s" % [String(_box_manifest["box_id"]), _box_version_hash.substr(0, 8)]

	_state = {
		"table_id": resolved_tid,
		"box_id": String(_box_manifest["box_id"]),
		"box_version_hash": _box_version_hash,
		"game_id": game_id,
		"game_name": String(_game_def.get("name", game_id)),
		"manual": String(_game_def.get("manual", "")),
		"play_mode": clean_mode,
		"state_rev": 1,
		"turn_number": 1,
		"turn_seat_idx": 0,
		"seat_order": seat_order,
		"seats": seats_map,
		"spectators": [],
		"phases": phases_arr,
		"phase": init_phase,
		"ended": false,
		"winner": "",
		"win_reason": "",
		"next_uid": 1,
		"board_stops": stops_map,
		"board_stop_order": stop_order,
		"pieces": {},
		"piece_order": [],
		"cards": {},
		"decks": {},
		"hands": hands_map,
		"discard": [],
		"table_cards": [],
		"scores": scores_map,
		"vars": init_vars,
		"dice_modifiers": [],
		"last_roll": {},
		"last_answer": {},
		"rules_fired_this_turn": {},
		"public_log": [],
		"private_notices": priv_notices,
		"world_snapshot": {
			"weather": "clear",
			"time_phase": "day",
			"tide": "mid",
			"wind": 0.0,
			"last_emote": "",
			"last_action": "",
		},
		"processed_reqs": {},
		"processed_req_order": [],
		"rng_state": seed_u32,
	}

	# Spawn initial pieces (only for active player slots)
	if setup_d.get("pieces") is Array:
		for spv in (setup_d["pieces"] as Array):
			var spd := spv as Dictionary
			var o_slot := int(spd.get("owner_slot", 0))
			if o_slot < 0 or o_slot >= seat_order.size():
				continue
			var owner_sid := seat_order[o_slot]
			var tid := String(spd.get("template_id", ""))
			var st_id2 := String(spd.get("stop_id", ""))
			var ov: Dictionary = (spd.get("attrs_override", {}) as Dictionary) if spd.get("attrs_override") is Dictionary else {}
			_spawn_piece_internal(tid, owner_sid, st_id2, ov)

	# Mint initial decks (each copy gets a distinct card_uid!) and optionally shuffle
	if setup_d.get("decks") is Array:
		for dkv in (setup_d["decks"] as Array):
			var dkd := dkv as Dictionary
			var deck_id := String(dkd["deck_id"])
			var uid_list: Array[String] = []
			if dkd.get("cards") is Array:
				for ckv in (dkd["cards"] as Array):
					var ckd := ckv as Dictionary
					var c_tid := String(ckd["template_id"])
					var qty := maxi(1, int(ckd.get("qty", 1)))
					for _qi in range(qty):
						var cuid := _alloc_uid("c")
						(_state["cards"] as Dictionary)[cuid] = {
							"uid": cuid,
							"template_id": c_tid,
							"owner_seat": "",
						}
						uid_list.append(cuid)
			(_state["decks"] as Dictionary)[deck_id] = uid_list
			if bool(dkd.get("shuffle", true)) and uid_list.size() > 1:
				_shuffle_deck_internal(deck_id)

	# Deal initial private hands per seat (strictly private, never written to public_log!)
	var init_hand_sz := maxi(0, int(setup_d.get("initial_hand_size", 0)))
	var deal_deck := String(setup_d.get("deal_from_deck", ""))
	if init_hand_sz > 0 and not deal_deck.is_empty() and (_state["decks"] as Dictionary).has(deal_deck):
		for sid3 in seat_order:
			for _di in range(init_hand_sz):
				_draw_single_card_internal(sid3, deal_deck, true)

	_session_active = true
	_append_public_log("开桌：《%s · %s》（%s）" % [
		String(_box_manifest.get("title", "")),
		String(_state["game_name"]),
		"规则模式" if clean_mode == "rules" else "自由模式",
	])

	# Trigger game_start & initial turn_start in rules mode
	if clean_mode == "rules":
		_action_steps = 0
		_emitted_events.clear()
		var first_seat := seat_order[0]
		var start_r := _dispatch_event("game_start", {"actor": first_seat})
		if not bool(start_r.get("ok", false)):
			_session_active = false
			return start_r
		var ts_r := _dispatch_event("turn_start", {"actor": first_seat})
		if not bool(ts_r.get("ok", false)):
			_session_active = false
			return ts_r
		_check_win_rules({"actor": first_seat})

	return {
		"ok": true,
		"table_id": resolved_tid,
		"box_version_hash": _box_version_hash,
		"game_id": game_id,
		"play_mode": clean_mode,
		"state_rev": int(_state["state_rev"]),
		"seats": seat_order.duplicate(),
	}


func add_spectator(viewer_id: String, display_name: String = "") -> Dictionary:
	if not _session_active:
		return {"ok": false, "error": "session_not_active"}
	var clean_vid := viewer_id.strip_edges()
	if clean_vid.is_empty():
		return {"ok": false, "error": "invalid_viewer_id"}
	if not _resolve_seat_for_viewer(clean_vid).is_empty():
		return {"ok": false, "error": "already_seated"}
	var specs: Array = _state["spectators"] as Array
	for sv in specs:
		if String((sv as Dictionary).get("viewer_id", "")) == clean_vid:
			return {"ok": true, "already_spectating": true}
	specs.append({
		"viewer_id": clean_vid,
		"display_name": display_name if not display_name.is_empty() else clean_vid,
	})
	return {"ok": true, "viewer_id": clean_vid}


func remove_spectator(viewer_id: String) -> bool:
	if not _session_active:
		return false
	var specs: Array = _state["spectators"] as Array
	for i in range(specs.size()):
		if String((specs[i] as Dictionary).get("viewer_id", "")) == viewer_id:
			specs.remove_at(i)
			return true
	return false


func set_seat_control_gen(seat_id_or_player_id: String, new_gen: int, clear_agent: bool = false) -> Dictionary:
	if not _session_active:
		return {"ok": false, "error": "session_not_active"}
	var sid := _resolve_seat_for_viewer(seat_id_or_player_id)
	if sid.is_empty():
		return {"ok": false, "error": "unknown_seat"}
	var s_rec := (_state["seats"] as Dictionary)[sid] as Dictionary
	s_rec["control_gen"] = maxi(0, new_gen)
	if clear_agent:
		s_rec["is_agent"] = false
	return {"ok": true, "seat_id": sid, "control_gen": int(s_rec["control_gen"]), "is_agent": bool(s_rec.get("is_agent", false))}


func bump_seat_control_gen(seat_id_or_player_id: String) -> Dictionary:
	if not _session_active:
		return {"ok": false, "error": "session_not_active"}
	var sid := _resolve_seat_for_viewer(seat_id_or_player_id)
	if sid.is_empty():
		return {"ok": false, "error": "unknown_seat"}
	var s_rec := (_state["seats"] as Dictionary)[sid] as Dictionary
	var next_g := int(s_rec.get("control_gen", 0)) + 1
	s_rec["control_gen"] = next_g
	return {"ok": true, "seat_id": sid, "control_gen": next_g}


func _resolve_seat_for_viewer(viewer_id: String) -> String:
	var clean := viewer_id.strip_edges()
	if clean.is_empty():
		return ""
	var seats_d: Dictionary = _state.get("seats", {}) as Dictionary
	if seats_d.has(clean):
		return clean
	for sid in seats_d.keys():
		var sd := seats_d[sid] as Dictionary
		if String(sd.get("player_id", "")) == clean:
			return String(sid)
	return ""


func _current_turn_seat() -> String:
	var order: Array = _state.get("seat_order", []) as Array
	if order.is_empty():
		return ""
	var idx := posmod(int(_state.get("turn_seat_idx", 0)), order.size())
	return String(order[idx])


func _append_public_log(text: String) -> void:
	var clean := text.strip_edges()
	if clean.is_empty():
		return
	var log_arr: Array = _state["public_log"] as Array
	log_arr.append({
		"turn": int(_state.get("turn_number", 1)),
		"text": clean,
	})
	while log_arr.size() > MAX_PUBLIC_LOG:
		log_arr.remove_at(0)


func _append_private_notice(seat_id: String, text: String) -> void:
	var pn_d: Dictionary = _state["private_notices"] as Dictionary
	if not pn_d.has(seat_id):
		return
	var arr: Array = pn_d[seat_id] as Array
	arr.append({
		"turn": int(_state.get("turn_number", 1)),
		"text": text.strip_edges(),
	})
	while arr.size() > MAX_PRIVATE_NOTICES:
		arr.remove_at(0)


func _consume_step() -> Dictionary:
	_action_steps += 1
	if _action_steps > Schema.MAX_STEPS_PER_ACTION:
		return {
			"ok": false,
			"error": "rule_budget_exceeded",
			"steps": _action_steps,
			"max_steps": Schema.MAX_STEPS_PER_ACTION,
		}
	return {"ok": true}


func _spawn_piece_internal(template_id: String, owner_seat: String, stop_id: String, attrs_override: Dictionary = {}) -> Dictionary:
	if not _piece_templates.has(template_id):
		return {"ok": false, "error": "unknown_piece_template", "template_id": template_id}
	if not (_state["board_stops"] as Dictionary).has(stop_id):
		return {"ok": false, "error": "unknown_stop", "stop_id": stop_id}
	var tpl := _piece_templates[template_id] as Dictionary
	var puid := _alloc_uid("p")
	var attrs: Dictionary = (tpl.get("base_attrs", {}) as Dictionary).duplicate(true) if tpl.get("base_attrs") is Dictionary else {}
	for ok_k in attrs_override.keys():
		attrs[ok_k] = attrs_override[ok_k]
	var rec := {
		"uid": puid,
		"template_id": template_id,
		"name": String(tpl.get("name", template_id)),
		"sketch_id": String(tpl.get("sketch_id", "")),
		"color_hex": String(tpl.get("color_hex", "#E6CA8A")),
		"icon": String(tpl.get("icon", "piece")),
		"owner_seat": owner_seat,
		"stop_id": stop_id,
		"attrs": attrs,
		"cooldowns": {},
	}
	(_state["pieces"] as Dictionary)[puid] = rec
	(_state["piece_order"] as Array).append(puid)
	return {"ok": true, "piece_uid": puid}


func _shuffle_deck_internal(deck_id: String) -> Dictionary:
	var decks: Dictionary = _state["decks"] as Dictionary
	if not decks.has(deck_id):
		return {"ok": false, "error": "unknown_deck", "deck_id": deck_id}
	var arr: Array = decks[deck_id] as Array
	for i in range(arr.size() - 1, 0, -1):
		var u := _next_rng_float()
		var j := clampi(int(floor(u * float(i + 1))), 0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
	decks[deck_id] = arr
	return {"ok": true, "deck_id": deck_id, "count": arr.size()}


func _default_deck_id() -> String:
	var decks: Dictionary = _state["decks"] as Dictionary
	var ks := decks.keys()
	if ks.is_empty():
		return ""
	ks.sort()
	return String(ks[0])


func _draw_single_card_internal(seat_id: String, deck_id: String, silent_initial: bool = false) -> Dictionary:
	var decks: Dictionary = _state["decks"] as Dictionary
	var hands: Dictionary = _state["hands"] as Dictionary
	var resolved_deck := deck_id if not deck_id.is_empty() else _default_deck_id()
	if resolved_deck.is_empty() or not decks.has(resolved_deck):
		return {"ok": false, "error": "unknown_deck", "deck_id": resolved_deck}
	if not hands.has(seat_id):
		return {"ok": false, "error": "unknown_seat", "seat_id": seat_id}
	var arr: Array = decks[resolved_deck] as Array
	if arr.is_empty():
		var disc: Array = _state["discard"] as Array
		if not disc.is_empty():
			for c_uid_v in disc:
				arr.append(String(c_uid_v))
			disc.clear()
			_shuffle_deck_internal(resolved_deck)
	if arr.is_empty():
		return {"ok": false, "error": "deck_empty", "deck_id": resolved_deck}
	var drawn_uid := String(arr[0])
	arr.remove_at(0)
	decks[resolved_deck] = arr
	(hands[seat_id] as Array).append(drawn_uid)
	var card_rec := (_state["cards"] as Dictionary)[drawn_uid] as Dictionary
	card_rec["owner_seat"] = seat_id
	var tpl := _card_templates.get(String(card_rec["template_id"]), {}) as Dictionary
	if not silent_initial:
		var s_name := String(((_state["seats"] as Dictionary)[seat_id] as Dictionary).get("display_name", seat_id))
		_append_public_log("%s 从牌堆摸了一张牌" % s_name)
		_append_private_notice(seat_id, "你摸到了《%s》" % String(tpl.get("name", drawn_uid)))
	return {"ok": true, "card_uid": drawn_uid, "template_id": String(card_rec["template_id"]), "deck_id": resolved_deck}


func _roll_die_internal(die_id: String, seat_id: String) -> Dictionary:
	if not _dice_templates.has(die_id):
		return {"ok": false, "error": "unknown_die", "die_id": die_id}
	var die_def := _dice_templates[die_id] as Dictionary
	var eff := Schema.compute_effective_dice(die_def, _state["dice_modifiers"] as Array)
	if not bool(eff.get("ok", false)):
		return eff
	var faces: Array = eff["faces"] as Array
	var total_w := float(eff["total_weight"])
	var u := clampf(_next_rng_float(), 0.0, 0.99999994)
	var target := u * total_w
	var acc := 0.0
	var chosen: Dictionary = {}
	for fv in faces:
		var fd := fv as Dictionary
		var ew := float(fd["effective_weight"])
		if ew <= 0.0:
			continue
		acc += ew
		if target < acc:
			chosen = fd
			break
	if chosen.is_empty():
		for i in range(faces.size() - 1, -1, -1):
			var fd2 := faces[i] as Dictionary
			if float(fd2["effective_weight"]) > 0.0:
				chosen = fd2
				break
	if chosen.is_empty():
		return {"ok": false, "error": "invalid_dice_zero_weight", "die_id": die_id}

	var roll_rec := {
		"die_id": die_id,
		"die_name": String(eff.get("name", die_id)),
		"face_id": String(chosen["id"]),
		"label": String(chosen["label"]),
		"icon": String(chosen["icon"]),
		"value": chosen["value"],
		"tags": (chosen["tags"] as Array).duplicate(),
		"seat_id": seat_id,
		"roll_u": u,
		"effective_weight": float(chosen["effective_weight"]),
		"effective_prob": float(chosen["probability"]),
	}
	_state["last_roll"] = roll_rec
	# Expire single-roll modifiers targeting this die
	var mods_in: Array = _state["dice_modifiers"] as Array
	var mods_keep: Array = []
	for mv in mods_in:
		var md := mv as Dictionary
		var m_die := String(md.get("die_id", ""))
		var applies := m_die.is_empty() or m_die == "*" or m_die == die_id
		if applies and String(md.get("expires", "turn")) == "roll":
			continue
		mods_keep.append(md)
	_state["dice_modifiers"] = mods_keep

	var s_name := String(((_state["seats"] as Dictionary).get(seat_id, {}) as Dictionary).get("display_name", seat_id))
	_append_public_log("%s 掷出【%s】→ %s" % [s_name, String(roll_rec["die_name"]), String(roll_rec["label"])])
	return {
		"ok": true,
		"roll": roll_rec,
		"effects": (chosen.get("effects", []) as Array).duplicate(true),
	}


# ==============================================================================
# Public Action & World Event Execution (Atomic Snapshot + Rollback)
# ==============================================================================
func apply_action(action: Dictionary) -> Dictionary:
	if not _session_active:
		return {"ok": false, "error": "session_not_active"}

	var raw_seat := String(action.get("seat_id", action.get("player_id", ""))).strip_edges()
	var seat_id := _resolve_seat_for_viewer(raw_seat)

	var req_id := String(action.get("req_id", "")).strip_edges()
	var cache_key := ("%s:%s" % [seat_id, req_id]) if (not seat_id.is_empty() and not req_id.is_empty()) else ""
	var proc_reqs: Dictionary = _state["processed_reqs"] as Dictionary
	if not cache_key.is_empty() and proc_reqs.has(cache_key):
		var cached := (proc_reqs[cache_key] as Dictionary).duplicate(true)
		var res_copy := (cached.get("result", {}) as Dictionary).duplicate(true)
		res_copy["replayed"] = true
		return res_copy

	if action.has("expected_rev"):
		if not _is_strict_nonneg_int(action["expected_rev"]):
			return {
				"ok": false,
				"error": "invalid_expected_rev",
				"current_rev": int(_state["state_rev"]),
				"state_rev": int(_state["state_rev"]),
			}
		var exp_rev := int(action["expected_rev"])
		if exp_rev != int(_state["state_rev"]):
			return {
				"ok": false,
				"error": "rev_conflict",
				"expected_rev": exp_rev,
				"current_rev": int(_state["state_rev"]),
				"state_rev": int(_state["state_rev"]),
			}

	if seat_id.is_empty():
		return {"ok": false, "error": "unknown_seat", "seat_id": raw_seat, "state_rev": int(_state["state_rev"])}

	var seat_rec := (_state["seats"] as Dictionary)[seat_id] as Dictionary
	if action.has("control_gen"):
		if not _is_strict_nonneg_int(action["control_gen"]):
			return {
				"ok": false,
				"error": "invalid_control_gen",
				"current_control_gen": int(seat_rec.get("control_gen", 0)),
				"state_rev": int(_state["state_rev"]),
			}
		var cg := int(action["control_gen"])
		if cg != int(seat_rec.get("control_gen", 0)):
			return {
				"ok": false,
				"error": "preempted_by_player",
				"sent_control_gen": cg,
				"current_control_gen": int(seat_rec.get("control_gen", 0)),
				"state_rev": int(_state["state_rev"]),
			}

	var op := String(action.get("op", "")).strip_edges()
	var play_mode := String(_state["play_mode"])
	if play_mode == "rules":
		if bool(_state.get("ended", false)):
			return {"ok": false, "error": "match_ended", "winner": String(_state.get("winner", "")), "state_rev": int(_state["state_rev"])}
		if not (op in Schema.RULES_MODE_PLAYER_OPS):
			return {"ok": false, "error": "op_not_allowed_in_rules_mode", "op": op, "state_rev": int(_state["state_rev"])}
	else:
		if not (op in Schema.FREE_MODE_PLAYER_OPS):
			return {"ok": false, "error": "op_not_allowed_in_free_mode", "op": op, "state_rev": int(_state["state_rev"])}

	# Atomic transaction snapshot (covers both _state and injected RNG queue!)
	var snap_state := _state.duplicate(true)
	var snap_rng := _injected_rng.duplicate()
	_action_steps = 0
	_emitted_events.clear()

	var exec_res: Dictionary = _execute_rules_op(op, seat_id, action) if play_mode == "rules" else _execute_free_op(op, seat_id, action)
	if not bool(exec_res.get("ok", false)):
		_state = snap_state
		_injected_rng = snap_rng
		exec_res["state_rev"] = int(_state["state_rev"])
		return exec_res

	_state["state_rev"] = int(_state["state_rev"]) + 1
	var final_res := {
		"ok": true,
		"op": op,
		"seat_id": seat_id,
		"state_rev": int(_state["state_rev"]),
		"steps": _action_steps,
		"events": _emitted_events.duplicate(true),
		"ended": bool(_state.get("ended", false)),
		"winner": String(_state.get("winner", "")),
		"win_reason": String(_state.get("win_reason", "")),
		"replayed": false,
	}
	for extra_k in ["roll", "drawn_card_uid", "piece_uid"]:
		if exec_res.has(extra_k):
			final_res[extra_k] = exec_res[extra_k]

	if not cache_key.is_empty():
		var pr_d: Dictionary = _state["processed_reqs"] as Dictionary
		var pr_ord: Array = _state["processed_req_order"] as Array
		pr_d[cache_key] = {"state_rev": int(_state["state_rev"]), "result": final_res.duplicate(true)}
		pr_ord.append(cache_key)
		while pr_ord.size() > MAX_PROCESSED_REQS:
			var old_req := String(pr_ord[0])
			pr_ord.remove_at(0)
			pr_d.erase(old_req)
	return final_res


func apply_world_event(event_type: String, payload: Dictionary = {}) -> Dictionary:
	if not _session_active:
		return {"ok": false, "error": "session_not_active"}
	var clean_ev := event_type.strip_edges()
	if not (clean_ev in Schema.WORLD_EVENTS):
		return {"ok": false, "error": "unknown_world_event", "event_type": clean_ev}
	if bool(_state.get("ended", false)):
		return {"ok": false, "error": "match_ended"}

	var snap_state := _state.duplicate(true)
	var snap_rng := _injected_rng.duplicate()
	_action_steps = 0
	_emitted_events.clear()

	var ws: Dictionary = _state["world_snapshot"] as Dictionary
	match clean_ev:
		"world_weather_changed":
			ws["weather"] = String(payload.get("weather", payload.get("value", "clear"))).strip_edges().to_lower()
		"world_time_phase":
			ws["time_phase"] = String(payload.get("time_phase", payload.get("value", "day"))).strip_edges().to_lower()
		"world_tide_changed":
			ws["tide"] = String(payload.get("tide", payload.get("value", "mid"))).strip_edges().to_lower()
		"world_wind_changed":
			var raw_w: Variant = payload.get("wind", payload.get("value", 0.0))
			if (raw_w is int or raw_w is float) and is_finite(float(raw_w)) and not is_nan(float(raw_w)):
				ws["wind"] = clampf(float(raw_w), 0.0, 100.0)
			else:
				return {"ok": false, "error": "invalid_world_wind", "state_rev": int(_state["state_rev"])}
		"world_actor_emote":
			ws["last_emote"] = String(payload.get("emote", payload.get("value", ""))).strip_edges().to_lower()
		"world_actor_action":
			ws["last_action"] = String(payload.get("action", payload.get("value", ""))).strip_edges().to_lower()
	_state["world_snapshot"] = ws

	if String(_state["play_mode"]) == "rules":
		var ctx := {
			"actor": _current_turn_seat(),
			"world_payload": payload.duplicate(true),
		}
		var dr := _dispatch_event(clean_ev, ctx)
		if not bool(dr.get("ok", false)):
			_state = snap_state
			_injected_rng = snap_rng
			dr["state_rev"] = int(_state["state_rev"])
			return dr
		_check_win_rules(ctx)

	_state["state_rev"] = int(_state["state_rev"]) + 1
	return {
		"ok": true,
		"event_type": clean_ev,
		"state_rev": int(_state["state_rev"]),
		"steps": _action_steps,
		"events": _emitted_events.duplicate(true),
		"ended": bool(_state.get("ended", false)),
		"winner": String(_state.get("winner", "")),
	}


# ==============================================================================
# Rules Mode Player Operations
# ==============================================================================
func _execute_rules_op(op: String, seat_id: String, action: Dictionary) -> Dictionary:
	var st_chk := _consume_step()
	if not bool(st_chk["ok"]):
		return st_chk

	var turn_seat := _current_turn_seat()
	if op != "submit_answer" and seat_id != turn_seat:
		return {"ok": false, "error": "not_your_turn", "turn_seat": turn_seat, "seat_id": seat_id}

	match op:
		"move_piece":
			var puid := String(action.get("piece_uid", "")).strip_edges()
			var to_stop := String(action.get("to_stop", "")).strip_edges()
			if not (_state["pieces"] as Dictionary).has(puid):
				return {"ok": false, "error": "unknown_piece", "piece_uid": puid}
			var prec := (_state["pieces"] as Dictionary)[puid] as Dictionary
			if String(prec.get("owner_seat", "")) != seat_id:
				return {"ok": false, "error": "not_piece_owner", "piece_uid": puid}
			var from_stop := String(prec.get("stop_id", ""))
			var stops_d := _state["board_stops"] as Dictionary
			if not stops_d.has(from_stop) or not stops_d.has(to_stop):
				return {"ok": false, "error": "unknown_stop", "to_stop": to_stop}
			var from_d := stops_d[from_stop] as Dictionary
			var nbs: Array = from_d.get("neighbours", []) as Array
			if not nbs.has(to_stop):
				return {"ok": false, "error": "stop_not_adjacent", "from_stop": from_stop, "to_stop": to_stop}
			var to_d := stops_d[to_stop] as Dictionary
			var move_cost := 1
			var enter_effects: Array = []
			for tag_v in (to_d.get("terrain_tags", []) as Array):
				var tag_s := String(tag_v)
				if _terrain_defs.has(tag_s):
					var td := _terrain_defs[tag_s] as Dictionary
					if bool(td.get("blocked", false)):
						return {"ok": false, "error": "terrain_blocked", "stop_id": to_stop, "tag": tag_s}
					if td.has("move_cost"):
						move_cost = maxi(move_cost, int(td["move_cost"]))
					if td.get("on_enter_effects") is Array:
						for efv in (td["on_enter_effects"] as Array):
							enter_effects.append(efv)
			var attrs := prec["attrs"] as Dictionary
			if attrs.has("stamina"):
				var cur_st := int(attrs["stamina"])
				if cur_st < move_cost:
					return {"ok": false, "error": "insufficient_stamina", "have": cur_st, "need": move_cost}
				attrs["stamina"] = cur_st - move_cost
			prec["stop_id"] = to_stop
			_append_public_log("%s 移动【%s】到 %s" % [
				String(((_state["seats"] as Dictionary)[seat_id] as Dictionary).get("display_name", seat_id)),
				String(prec.get("name", puid)),
				String(to_d.get("name", to_stop)),
			])
			var ctx := {"actor": seat_id, "piece_uid": puid, "from_stop": from_stop, "to_stop": to_stop, "stop_id": to_stop}
			var r1 := _dispatch_event("stop_leave", {"actor": seat_id, "piece_uid": puid, "stop_id": from_stop, "to_stop": to_stop})
			if not bool(r1["ok"]):
				return r1
			var r2 := _dispatch_event("piece_move", ctx)
			if not bool(r2["ok"]):
				return r2
			if not enter_effects.is_empty():
				var re_ef := _run_action_list(enter_effects, ctx)
				if not bool(re_ef["ok"]):
					return re_ef
			var r3 := _dispatch_event("stop_enter", ctx)
			if not bool(r3["ok"]):
				return r3
			_check_win_rules(ctx)
			return {"ok": true, "piece_uid": puid}

		"use_skill":
			var puid := String(action.get("piece_uid", "")).strip_edges()
			var skill_id := String(action.get("skill_id", "")).strip_edges()
			var target_id := String(action.get("target_id", "")).strip_edges()
			if not (_state["pieces"] as Dictionary).has(puid):
				return {"ok": false, "error": "unknown_piece"}
			var prec := (_state["pieces"] as Dictionary)[puid] as Dictionary
			if String(prec.get("owner_seat", "")) != seat_id:
				return {"ok": false, "error": "not_piece_owner"}
			var tpl := _piece_templates.get(String(prec["template_id"]), {}) as Dictionary
			var skill_def: Dictionary = {}
			for skv in (tpl.get("skills", []) as Array):
				if String((skv as Dictionary).get("id", "")) == skill_id:
					skill_def = skv as Dictionary
					break
			if skill_def.is_empty():
				return {"ok": false, "error": "unknown_skill", "skill_id": skill_id}
			if String(skill_def.get("trigger", "active")) != "active":
				return {"ok": false, "error": "skill_not_active"}
			var cds := prec["cooldowns"] as Dictionary
			if int(cds.get(skill_id, 0)) > 0:
				return {"ok": false, "error": "skill_on_cooldown", "remaining": int(cds[skill_id])}
			var ctx := {"actor": seat_id, "piece_uid": puid, "skill_id": skill_id, "target_id": target_id, "stop_id": String(prec["stop_id"])}
			if not _eval_cond_list(skill_def.get("cond", []), ctx):
				return {"ok": false, "error": "skill_condition_not_met"}
			var cost_chk := _pay_cost(skill_def.get("cost", {}), seat_id, puid)
			if not bool(cost_chk["ok"]):
				return cost_chk
			var cd_val := maxi(0, int(skill_def.get("cooldown", 0)))
			if cd_val > 0:
				cds[skill_id] = cd_val
			_append_public_log("%s 发动技能【%s】" % [
				String(((_state["seats"] as Dictionary)[seat_id] as Dictionary).get("display_name", seat_id)),
				String(skill_def.get("name", skill_id)),
			])
			var ef_r := _run_action_list(skill_def.get("effects", []), ctx)
			if not bool(ef_r["ok"]):
				return ef_r
			var ev_r := _dispatch_event("piece_skill", ctx)
			if not bool(ev_r["ok"]):
				return ev_r
			_check_win_rules(ctx)
			return {"ok": true, "piece_uid": puid}

		"play_card":
			var has_win_rules := (_game_def.get("win_rules", []) is Array) and not (_game_def.get("win_rules", []) as Array).is_empty()
			var turn_flags := _state["rules_fired_this_turn"] as Dictionary
			var plays_done := int(turn_flags.get("_card_plays", 0))
			var card_cap := 1 if (has_win_rules and int(_state.get("turn_number", 1)) == 1 and bool(turn_flags.get("_free_rolled", false))) else MAX_CARD_PLAYS_PER_TURN
			if has_win_rules and plays_done >= card_cap:
				return {"ok": false, "error": "card_play_limit_reached", "max_card_plays": card_cap}
			var cuid := String(action.get("card_uid", "")).strip_edges()
			var target_id := String(action.get("target_id", "")).strip_edges()
			var hand: Array = (_state["hands"] as Dictionary)[seat_id] as Array
			var h_idx := hand.find(cuid)
			if h_idx < 0:
				return {"ok": false, "error": "card_not_in_hand", "card_uid": cuid}
			var card_rec := (_state["cards"] as Dictionary)[cuid] as Dictionary
			var tpl := _card_templates[String(card_rec["template_id"])] as Dictionary
			var tk := String(tpl.get("target_kind", "none"))
			var targ_chk := _validate_target(tk, target_id, seat_id)
			if not bool(targ_chk["ok"]):
				return targ_chk
			var resolved_target := String(targ_chk.get("resolved_target", target_id))
			if tk == "player" and resolved_target == seat_id and (_state["seat_order"] as Array).size() > 1:
				var eff_list: Array = tpl.get("effects", []) as Array if tpl.get("effects") is Array else []
				for efv in eff_list:
					if efv is Dictionary:
						var efd := efv as Dictionary
						if String(efd.get("op", "")) == "discard_card" and String(efd.get("seat", "$target")) == "$target":
							return {"ok": false, "error": "cannot_target_self"}
			var actor_piece := _find_first_piece_for_seat(seat_id)
			var ctx := {
				"actor": seat_id,
				"card_uid": cuid,
				"card_template_id": String(card_rec["template_id"]),
				"card_tags": (tpl.get("tags", []) as Array).duplicate(),
				"target_id": resolved_target,
				"piece_uid": actor_piece,
			}
			if not _eval_cond_list(tpl.get("cond", []), ctx):
				return {"ok": false, "error": "card_condition_not_met"}
			var cost_chk := _pay_cost(tpl.get("cost", {}), seat_id, actor_piece)
			if not bool(cost_chk["ok"]):
				return cost_chk
			hand.remove_at(h_idx)
			card_rec["owner_seat"] = ""
			(_state["discard"] as Array).append(cuid)
			if has_win_rules:
				turn_flags["_card_plays"] = plays_done + 1
			# 已打出的牌随弃牌堆洗回，历史只写入有界公开日志。
			_append_public_log("%s 打出了《%s》" % [
				String(((_state["seats"] as Dictionary)[seat_id] as Dictionary).get("display_name", seat_id)),
				String(tpl.get("name", cuid)),
			])
			var ef_r := _run_action_list(tpl.get("effects", []), ctx)
			if not bool(ef_r["ok"]):
				return ef_r
			var ev_r := _dispatch_event("card_play", ctx)
			if not bool(ev_r["ok"]):
				return ev_r
			_check_win_rules(ctx)
			return {"ok": true}

		"draw_card":
			var my_hand_draw: Array = (_state["hands"] as Dictionary)[seat_id] as Array
			if my_hand_draw.size() >= MAX_HAND_SIZE:
				return {"ok": false, "error": "hand_limit_reached", "max_hand_size": MAX_HAND_SIZE}
			var has_win_rules_d := (_game_def.get("win_rules", []) is Array) and not (_game_def.get("win_rules", []) as Array).is_empty()
			var draws_done := int((_state["rules_fired_this_turn"] as Dictionary).get("_draws", 0))
			if has_win_rules_d and draws_done >= MAX_DRAWS_PER_TURN:
				return {"ok": false, "error": "draw_limit_reached", "max_draws": MAX_DRAWS_PER_TURN}
			var deck_id := String(action.get("deck_id", "")).strip_edges()
			var dr := _draw_single_card_internal(seat_id, deck_id, false)
			if not bool(dr["ok"]):
				return dr
			if has_win_rules_d:
				(_state["rules_fired_this_turn"] as Dictionary)["_draws"] = draws_done + 1
			var ctx := {"actor": seat_id, "card_uid": String(dr["card_uid"]), "deck_id": String(dr["deck_id"])}
			var ev_r := _dispatch_event("card_draw", ctx)
			if not bool(ev_r["ok"]):
				return ev_r
			_check_win_rules(ctx)
			return {"ok": true, "drawn_card_uid": String(dr["card_uid"])}

		"roll_dice":
			var rolls_done := int((_state["rules_fired_this_turn"] as Dictionary).get("_player_rolls", 0))
			if rolls_done >= MAX_ROLLS_PER_TURN:
				return {"ok": false, "error": "already_rolled_this_turn"}
			var die_id := String(action.get("die_id", "")).strip_edges()
			if die_id.is_empty() and not _dice_templates.is_empty():
				var dks := _dice_templates.keys()
				dks.sort()
				die_id = String(dks[0])
			var rr := _roll_die_internal(die_id, seat_id)
			if not bool(rr["ok"]):
				return rr
			(_state["rules_fired_this_turn"] as Dictionary)["_player_rolls"] = rolls_done + 1
			(_state["rules_fired_this_turn"] as Dictionary)["_free_rolled"] = true
			var ctx := {"actor": seat_id, "roll": rr["roll"], "piece_uid": _find_first_piece_for_seat(seat_id)}
			var face_effs: Array = rr.get("effects", []) as Array
			if not face_effs.is_empty():
				var fr := _run_action_list(face_effs, ctx)
				if not bool(fr["ok"]):
					return fr
			var ev_r := _dispatch_event("dice_roll", ctx)
			if not bool(ev_r["ok"]):
				return ev_r
			_check_win_rules(ctx)
			return {"ok": true, "roll": rr["roll"]}

		"submit_answer":
			var txt := String(action.get("text", "")).strip_edges()
			if txt.is_empty() or txt.length() > 160:
				return {"ok": false, "error": "invalid_answer_text"}
			if Schema.contains_forbidden_word(txt):
				return {"ok": false, "error": "forbidden_word"}
			_state["last_answer"] = {"seat_id": seat_id, "text": txt}
			_append_public_log("%s 提交了桌内作答：%s" % [
				String(((_state["seats"] as Dictionary)[seat_id] as Dictionary).get("display_name", seat_id)),
				txt,
			])
			var ctx := {"actor": seat_id, "answer_text": txt, "piece_uid": _find_first_piece_for_seat(seat_id)}
			var ev_r := _dispatch_event("table_answer_submitted", ctx)
			if not bool(ev_r["ok"]):
				return ev_r
			_check_win_rules(ctx)
			return {"ok": true}

		"end_turn":
			var ctx := {"actor": seat_id}
			var te_r := _dispatch_event("turn_end", ctx)
			if not bool(te_r["ok"]):
				return te_r
			if bool(_state.get("ended", false)):
				return {"ok": true}
			var adv_r := _advance_turn_internal()
			if not bool(adv_r["ok"]):
				return adv_r
			_check_win_rules({"actor": _current_turn_seat()})
			return {"ok": true}

		_:
			return {"ok": false, "error": "unknown_op", "op": op}


# ==============================================================================
# Free Sandbox Mode Operations (Never Modifies Original Box Manifest!)
# ==============================================================================
func _execute_free_op(op: String, seat_id: String, action: Dictionary) -> Dictionary:
	var st_chk := _consume_step()
	if not bool(st_chk["ok"]):
		return st_chk
	var s_name := String(((_state["seats"] as Dictionary)[seat_id] as Dictionary).get("display_name", seat_id))

	match op:
		"free_move_piece":
			var puid := String(action.get("piece_uid", "")).strip_edges()
			var to_stop := String(action.get("to_stop", "")).strip_edges()
			if not (_state["pieces"] as Dictionary).has(puid):
				return {"ok": false, "error": "unknown_piece"}
			if not (_state["board_stops"] as Dictionary).has(to_stop):
				return {"ok": false, "error": "unknown_stop"}
			var prec := (_state["pieces"] as Dictionary)[puid] as Dictionary
			prec["stop_id"] = to_stop
			_append_public_log("%s 自由移动【%s】至 %s" % [s_name, String(prec["name"]), String(((_state["board_stops"] as Dictionary)[to_stop] as Dictionary)["name"])])
			return {"ok": true, "piece_uid": puid}

		"free_spawn_piece":
			var tid := String(action.get("template_id", "")).strip_edges()
			var st_id := String(action.get("stop_id", "")).strip_edges()
			var owner := _resolve_seat_for_viewer(String(action.get("owner_seat", seat_id)))
			if owner.is_empty():
				owner = seat_id
			var ov: Dictionary = (action.get("attrs_override", {}) as Dictionary) if action.get("attrs_override") is Dictionary else {}
			var sp := _spawn_piece_internal(tid, owner, st_id, ov)
			if bool(sp["ok"]):
				_append_public_log("%s 在 %s 放置了新棋子" % [s_name, st_id])
			return sp

		"free_remove_piece":
			var puid := String(action.get("piece_uid", "")).strip_edges()
			var pieces_d := _state["pieces"] as Dictionary
			if not pieces_d.has(puid):
				return {"ok": false, "error": "unknown_piece"}
			pieces_d.erase(puid)
			(_state["piece_order"] as Array).erase(puid)
			_append_public_log("%s 收起了棋子" % s_name)
			return {"ok": true}

		"free_set_piece_attr":
			var puid := String(action.get("piece_uid", "")).strip_edges()
			var attr := String(action.get("attr", "")).strip_edges()
			var aval: Variant = action.get("value", 0)
			if not (_state["pieces"] as Dictionary).has(puid) or attr.is_empty() or not _is_finite_value(aval):
				return {"ok": false, "error": "invalid_piece_attr"}
			var prec := (_state["pieces"] as Dictionary)[puid] as Dictionary
			(prec["attrs"] as Dictionary)[attr] = aval
			return {"ok": true}

		"free_draw_card":
			var deck_id := String(action.get("deck_id", "")).strip_edges()
			var target_s := _resolve_seat_for_viewer(String(action.get("target_seat", seat_id)))
			if target_s.is_empty():
				target_s = seat_id
			var dr := _draw_single_card_internal(target_s, deck_id, false)
			if not bool(dr["ok"]):
				return dr
			return {"ok": true, "drawn_card_uid": String(dr["card_uid"])}

		"free_play_card":
			var cuid := String(action.get("card_uid", "")).strip_edges()
			var face_up := bool(action.get("face_up", true))
			var hand: Array = (_state["hands"] as Dictionary)[seat_id] as Array
			var idx := hand.find(cuid)
			if idx < 0:
				return {"ok": false, "error": "card_not_in_hand"}
			hand.remove_at(idx)
			var card_rec := (_state["cards"] as Dictionary)[cuid] as Dictionary
			card_rec["owner_seat"] = ""
			var tpl := _card_templates[String(card_rec["template_id"])] as Dictionary
			(_state["table_cards"] as Array).append({
				"card_uid": cuid,
				"template_id": String(card_rec["template_id"]),
				"name": String(tpl.get("name", cuid)),
				"back_label": String(tpl.get("back_label", "桌游牌")),
				"played_by": seat_id,
				"face_up": face_up,
				"target_kind": "none",
				"target_id": "",
			})
			if face_up:
				_append_public_log("%s 翻出《%s》到桌面" % [s_name, String(tpl.get("name", cuid))])
			else:
				_append_public_log("%s 暗扣了一张牌到桌面" % s_name)
			return {"ok": true}

		"free_discard_card":
			var cuid := String(action.get("card_uid", "")).strip_edges()
			var hand: Array = (_state["hands"] as Dictionary)[seat_id] as Array
			var idx := hand.find(cuid)
			if idx < 0:
				return {"ok": false, "error": "card_not_in_hand"}
			hand.remove_at(idx)
			var card_rec := (_state["cards"] as Dictionary)[cuid] as Dictionary
			card_rec["owner_seat"] = ""
			(_state["discard"] as Array).append(cuid)
			var tpl := _card_templates[String(card_rec["template_id"])] as Dictionary
			_append_public_log("%s 弃置了《%s》" % [s_name, String(tpl.get("name", cuid))])
			return {"ok": true}

		"free_reveal_card":
			var cuid := String(action.get("card_uid", "")).strip_edges()
			var hand: Array = (_state["hands"] as Dictionary)[seat_id] as Array
			var idx := hand.find(cuid)
			if idx >= 0:
				hand.remove_at(idx)
				var card_rec := (_state["cards"] as Dictionary)[cuid] as Dictionary
				card_rec["owner_seat"] = ""
				var tpl := _card_templates[String(card_rec["template_id"])] as Dictionary
				(_state["table_cards"] as Array).append({
					"card_uid": cuid,
					"template_id": String(card_rec["template_id"]),
					"name": String(tpl.get("name", cuid)),
					"played_by": seat_id,
					"face_up": true,
					"target_kind": "none",
					"target_id": "",
				})
				_append_public_log("%s 亮出了《%s》" % [s_name, String(tpl.get("name", cuid))])
				return {"ok": true}
			# Or flip own already face-down table card face-up (blocks peeking opponent's card!)
			for tcv in (_state["table_cards"] as Array):
				var tcd := tcv as Dictionary
				if String(tcd.get("card_uid", "")) == cuid:
					if not bool(tcd.get("face_up", true)) and String(tcd.get("played_by", "")) != seat_id:
						return {"ok": false, "error": "not_card_owner"}
					tcd["face_up"] = true
					_append_public_log("%s 翻开了桌面上的《%s》" % [s_name, String(tcd.get("name", cuid))])
					return {"ok": true}
			return {"ok": false, "error": "card_not_found"}

		"free_shuffle_deck":
			var deck_id := String(action.get("deck_id", "")).strip_edges()
			if deck_id.is_empty():
				deck_id = _default_deck_id()
			var sr := _shuffle_deck_internal(deck_id)
			if bool(sr["ok"]):
				_append_public_log("%s 洗匀了牌堆" % s_name)
			return sr

		"free_roll_dice":
			var die_id := String(action.get("die_id", "")).strip_edges()
			if die_id.is_empty() and not _dice_templates.is_empty():
				var dks := _dice_templates.keys()
				dks.sort()
				die_id = String(dks[0])
			var rr := _roll_die_internal(die_id, seat_id)
			if not bool(rr["ok"]):
				return rr
			return {"ok": true, "roll": rr["roll"]}

		"free_toggle_stop_tag":
			var st_id := String(action.get("stop_id", "")).strip_edges()
			var tag := String(action.get("tag", "")).strip_edges()
			if not (_state["board_stops"] as Dictionary).has(st_id) or tag.is_empty():
				return {"ok": false, "error": "invalid_stop_or_tag"}
			var sd := (_state["board_stops"] as Dictionary)[st_id] as Dictionary
			var tags_a: Array = sd["terrain_tags"] as Array
			if tags_a.has(tag):
				tags_a.erase(tag)
			else:
				tags_a.append(tag)
			return {"ok": true}

		"free_add_score":
			var target_s := _resolve_seat_for_viewer(String(action.get("target_seat", seat_id)))
			if target_s.is_empty():
				target_s = seat_id
			var raw_d: Variant = action.get("delta", 0)
			if not (raw_d is int or raw_d is float) or not _is_finite_value(raw_d):
				return {"ok": false, "error": "invalid_score_delta"}
			var delta := clampi(int(raw_d), -MAX_SCORE_DELTA, MAX_SCORE_DELTA)
			var scores := _state["scores"] as Dictionary
			scores[target_s] = int(scores.get(target_s, 0)) + delta
			return {"ok": true}

		"free_set_var":
			var k := String(action.get("key", "")).strip_edges()
			var val_v: Variant = action.get("value", 0)
			if k.is_empty() or not _is_finite_value(val_v):
				return {"ok": false, "error": "invalid_var_key"}
			var vars_d := _state["vars"] as Dictionary
			if not vars_d.has(k) and vars_d.size() >= Schema.MAX_VARS:
				return {"ok": false, "error": "too_many_vars"}
			vars_d[k] = val_v
			return {"ok": true}

		"free_next_turn":
			return _advance_turn_internal(false)

		_:
			return {"ok": false, "error": "unknown_free_op", "op": op}


# ==============================================================================
# Declarative Rule Engine: Event Dispatch, Condition Eval & Action Primitives
# ==============================================================================
func _dispatch_event(event_name: String, ctx: Dictionary) -> Dictionary:
	_emitted_events.append({"event": event_name, "actor": String(ctx.get("actor", ""))})
	var fired_map := _state["rules_fired_this_turn"] as Dictionary
	for rule in _sorted_rules:
		if bool(_state.get("ended", false)):
			break
		if String(rule.get("event", "")) != event_name:
			continue
		var rid := String(rule.get("id", ""))
		if bool(rule.get("once_per_turn", false)) and fired_map.has(rid):
			continue
		if not _eval_cond_list(rule.get("cond", []), ctx):
			continue
		var step_r := _consume_step()
		if not bool(step_r["ok"]):
			return step_r
		if bool(rule.get("once_per_turn", false)):
			fired_map[rid] = true
		var act_r := _run_action_list(rule.get("actions", []), ctx)
		if not bool(act_r["ok"]):
			return act_r
	return {"ok": true}


func _resolve_seat_ref(ref_s: String, ctx: Dictionary) -> String:
	var s := ref_s.strip_edges()
	match s:
		"", "$actor":
			var a := String(ctx.get("actor", ""))
			return a if not a.is_empty() else _current_turn_seat()
		"$turn":
			return _current_turn_seat()
		"$target":
			return _resolve_seat_for_viewer(String(ctx.get("target_id", "")))
		"$next":
			var order: Array = _state["seat_order"] as Array
			if order.is_empty():
				return ""
			var idx := posmod(int(_state["turn_seat_idx"]) + 1, order.size())
			return String(order[idx])
		"$highest_score":
			var order2: Array = _state["seat_order"] as Array
			var scores := _state["scores"] as Dictionary
			var best_s := ""
			var best_v := -999999999
			for sv in order2:
				var sid := String(sv)
				var sc := int(scores.get(sid, 0))
				if best_s.is_empty() or sc > best_v:
					best_v = sc
					best_s = sid
			return best_s
		_:
			return _resolve_seat_for_viewer(s)


func _find_first_piece_for_seat(seat_id: String) -> String:
	var pieces_d := _state["pieces"] as Dictionary
	for puid_v in (_state["piece_order"] as Array):
		var puid := String(puid_v)
		if pieces_d.has(puid) and String((pieces_d[puid] as Dictionary).get("owner_seat", "")) == seat_id:
			return puid
	return ""


func _resolve_piece_ref(ref_s: String, ctx: Dictionary) -> String:
	var s := ref_s.strip_edges()
	match s:
		"", "$piece":
			var cp := String(ctx.get("piece_uid", ""))
			if not cp.is_empty() and (_state["pieces"] as Dictionary).has(cp):
				return cp
			return _find_first_piece_for_seat(_resolve_seat_ref("$actor", ctx))
		"$actor_piece":
			return _find_first_piece_for_seat(_resolve_seat_ref("$actor", ctx))
		"$target":
			var t := String(ctx.get("target_id", ""))
			return t if (_state["pieces"] as Dictionary).has(t) else ""
		_:
			return s if (_state["pieces"] as Dictionary).has(s) else ""


func _resolve_stop_ref(ref_s: String, ctx: Dictionary) -> String:
	var s := ref_s.strip_edges()
	match s:
		"", "$stop", "$to_stop":
			var st := String(ctx.get("to_stop", ctx.get("stop_id", "")))
			if not st.is_empty():
				return st
			var puid := _resolve_piece_ref("$piece", ctx)
			if not puid.is_empty():
				return String(((_state["pieces"] as Dictionary)[puid] as Dictionary).get("stop_id", ""))
			return ""
		"$target":
			return String(ctx.get("target_id", ""))
		_:
			return s


static func _compare_values(lhs: Variant, cmp_op: String, rhs: Variant) -> bool:
	var both_num := (lhs is int or lhs is float) and (rhs is int or rhs is float)
	if both_num:
		var a := float(lhs)
		var b := float(rhs)
		match cmp_op:
			"==": return absf(a - b) < 0.000001
			"!=": return absf(a - b) >= 0.000001
			"<": return a < b
			"<=": return a <= b + 0.000001
			">": return a > b
			">=": return a >= b - 0.000001
			_: return false
	var sa := str(lhs)
	var sb := str(rhs)
	match cmp_op:
		"==": return sa == sb
		"!=": return sa != sb
		"<": return sa < sb
		"<=": return sa <= sb
		">": return sa > sb
		">=": return sa >= sb
		_: return false


func _eval_cond_list(conds_v: Variant, ctx: Dictionary) -> bool:
	if not (conds_v is Array):
		return true
	for cv in (conds_v as Array):
		if not _eval_cond(cv as Dictionary, ctx):
			return false
	return true


func _eval_cond(cd: Dictionary, ctx: Dictionary) -> bool:
	var op := String(cd.get("op", ""))
	match op:
		"turn_is":
			if cd.has("seat"):
				return _current_turn_seat() == _resolve_seat_ref(String(cd["seat"]), ctx)
			return _compare_values(int(_state.get("turn_number", 1)), String(cd.get("cmp", "==")), cd.get("value", 1))
		"phase_is":
			return String(_state.get("phase", "")) == String(cd.get("phase", ""))
		"var_cmp":
			var k := String(cd.get("key", ""))
			var v: Variant = (_state["vars"] as Dictionary).get(k, 0)
			return _compare_values(v, String(cd.get("cmp", "==")), cd.get("value", 0))
		"score_cmp":
			var sid := _resolve_seat_ref(String(cd.get("seat", "$actor")), ctx)
			if sid.is_empty():
				return false
			var sc := int((_state["scores"] as Dictionary).get(sid, 0))
			return _compare_values(sc, String(cd.get("cmp", ">=")), cd.get("value", 0))
		"piece_attr_cmp":
			var puid := _resolve_piece_ref(String(cd.get("piece", "$piece")), ctx)
			if puid.is_empty():
				return false
			var attrs := ((_state["pieces"] as Dictionary)[puid] as Dictionary)["attrs"] as Dictionary
			var av: Variant = attrs.get(String(cd.get("attr", "")), 0)
			return _compare_values(av, String(cd.get("cmp", ">=")), cd.get("value", 0))
		"piece_at":
			var puid := _resolve_piece_ref(String(cd.get("piece", "$piece")), ctx)
			if puid.is_empty():
				return false
			var st_id := String(((_state["pieces"] as Dictionary)[puid] as Dictionary).get("stop_id", ""))
			if cd.has("stop_id"):
				return st_id == _resolve_stop_ref(String(cd["stop_id"]), ctx)
			if cd.has("level"):
				var sd := (_state["board_stops"] as Dictionary).get(st_id, {}) as Dictionary
				return int(sd.get("level", 0)) == int(cd["level"])
			return false
		"stop_has_tag":
			var st_id := _resolve_stop_ref(String(cd.get("stop_id", "$stop")), ctx)
			if not (_state["board_stops"] as Dictionary).has(st_id):
				return false
			var tags_a: Array = ((_state["board_stops"] as Dictionary)[st_id] as Dictionary).get("terrain_tags", []) as Array
			return tags_a.has(String(cd.get("tag", "")))
		"hand_count_cmp":
			var sid := _resolve_seat_ref(String(cd.get("seat", "$actor")), ctx)
			if sid.is_empty() or not (_state["hands"] as Dictionary).has(sid):
				return false
			var cnt := ((_state["hands"] as Dictionary)[sid] as Array).size()
			return _compare_values(cnt, String(cd.get("cmp", "==")), cd.get("value", 0))
		"card_has_tag":
			var c_tags: Array = ctx.get("card_tags", []) as Array if ctx.get("card_tags") is Array else []
			return c_tags.has(String(cd.get("tag", "")))
		"dice_face_is":
			var roll_d: Dictionary = ctx.get("roll", _state.get("last_roll", {})) as Dictionary
			if roll_d.is_empty():
				return false
			var req_die := String(cd.get("die_id", ""))
			if not req_die.is_empty() and String(roll_d.get("die_id", "")) != req_die:
				return false
			return String(roll_d.get("face_id", "")) == String(cd.get("face_id", ""))
		"dice_tag_has":
			var roll_d: Dictionary = ctx.get("roll", _state.get("last_roll", {})) as Dictionary
			if roll_d.is_empty():
				return false
			var req_die := String(cd.get("die_id", ""))
			if not req_die.is_empty() and String(roll_d.get("die_id", "")) != req_die:
				return false
			var r_tags: Array = roll_d.get("tags", []) as Array if roll_d.get("tags") is Array else []
			return r_tags.has(String(cd.get("tag", "")))
		"answer_equals":
			var ans := String(ctx.get("answer_text", (_state.get("last_answer", {}) as Dictionary).get("text", "")))
			var exp := String(cd.get("value", ""))
			if bool(cd.get("case_insensitive", true)):
				return ans.strip_edges().to_lower() == exp.strip_edges().to_lower()
			return ans.strip_edges() == exp.strip_edges()
		"world_weather_is":
			return String((_state["world_snapshot"] as Dictionary).get("weather", "")) == String(cd.get("value", "")).to_lower()
		"world_time_is":
			return String((_state["world_snapshot"] as Dictionary).get("time_phase", "")) == String(cd.get("value", "")).to_lower()
		"world_tide_is":
			return String((_state["world_snapshot"] as Dictionary).get("tide", "")) == String(cd.get("value", "")).to_lower()
		"world_wind_cmp":
			var w := float((_state["world_snapshot"] as Dictionary).get("wind", 0.0))
			return _compare_values(w, String(cd.get("cmp", ">=")), cd.get("value", 0.0))
		"player_count_cmp":
			var cnt := (_state["seat_order"] as Array).size()
			return _compare_values(cnt, String(cd.get("cmp", ">=")), cd.get("value", 1))
		"and":
			return _eval_cond_list(cd.get("conds", []), ctx)
		"or":
			var subs: Array = cd.get("conds", []) as Array
			for sv in subs:
				if _eval_cond(sv as Dictionary, ctx):
					return true
			return false
		"not":
			return not _eval_cond(cd.get("cond", {}) as Dictionary, ctx)
		_:
			return false


func _run_action_list(actions_v: Variant, ctx: Dictionary) -> Dictionary:
	if not (actions_v is Array):
		return {"ok": true}
	for av in (actions_v as Array):
		if bool(_state.get("ended", false)):
			break
		var r := _exec_rule_action(av as Dictionary, ctx)
		if not bool(r["ok"]):
			return r
	return {"ok": true}


func _exec_rule_action(ad: Dictionary, ctx: Dictionary) -> Dictionary:
	var st_r := _consume_step()
	if not bool(st_r["ok"]):
		return st_r
	var op := String(ad.get("op", ""))

	match op:
		"move_piece":
			var puid := _resolve_piece_ref(String(ad.get("piece", "$piece")), ctx)
			if puid.is_empty():
				return {"ok": true}
			var prec := (_state["pieces"] as Dictionary)[puid] as Dictionary
			var from_st := String(prec["stop_id"])
			var to_st := ""
			if ad.has("steps"):
				var steps_n := clampi(int(ad["steps"]), 0, Schema.MAX_STOPS)
				var cur_st := from_st
				for _si in range(steps_n):
					var sd_c := (_state["board_stops"] as Dictionary).get(cur_st, {}) as Dictionary
					var nbs_c: Array = sd_c.get("neighbours", []) as Array
					if nbs_c.is_empty():
						break
					cur_st = String(nbs_c[nbs_c.size() - 1])
				to_st = cur_st
			else:
				to_st = _resolve_stop_ref(String(ad.get("to_stop", "$target")), ctx)
			if to_st.is_empty() or not (_state["board_stops"] as Dictionary).has(to_st):
				return {"ok": true}
			prec["stop_id"] = to_st
			var m_ctx := ctx.duplicate(true)
			m_ctx["piece_uid"] = puid
			m_ctx["from_stop"] = from_st
			m_ctx["to_stop"] = to_st
			m_ctx["stop_id"] = to_st
			return _dispatch_event("stop_enter", m_ctx)

		"spawn_piece":
			var tid := String(ad.get("template_id", ""))
			var owner := _resolve_seat_ref(String(ad.get("owner_seat", "$actor")), ctx)
			var st_id := _resolve_stop_ref(String(ad.get("stop_id", "$stop")), ctx)
			var ov: Dictionary = (ad.get("attrs_override", {}) as Dictionary) if ad.get("attrs_override") is Dictionary else {}
			return _spawn_piece_internal(tid, owner, st_id, ov)

		"remove_piece":
			var puid := _resolve_piece_ref(String(ad.get("piece", "$piece")), ctx)
			if not puid.is_empty():
				(_state["pieces"] as Dictionary).erase(puid)
				(_state["piece_order"] as Array).erase(puid)
			return {"ok": true}

		"set_piece_attr":
			var puid := _resolve_piece_ref(String(ad.get("piece", "$piece")), ctx)
			var attr := String(ad.get("attr", ""))
			var av_set: Variant = ad.get("value", 0)
			if not puid.is_empty() and not attr.is_empty() and _is_finite_value(av_set):
				var attrs := ((_state["pieces"] as Dictionary)[puid] as Dictionary)["attrs"] as Dictionary
				attrs[attr] = av_set
			return {"ok": true}

		"add_piece_attr":
			var puid := _resolve_piece_ref(String(ad.get("piece", "$piece")), ctx)
			var attr := String(ad.get("attr", ""))
			var raw_ad_d: Variant = ad.get("delta", 0.0)
			if not puid.is_empty() and not attr.is_empty() and (raw_ad_d is int or raw_ad_d is float) and _is_finite_value(raw_ad_d):
				var attrs := ((_state["pieces"] as Dictionary)[puid] as Dictionary)["attrs"] as Dictionary
				var cur_v := float(attrs.get(attr, 0.0)) + float(raw_ad_d)
				if ad.has("min") and _is_finite_value(ad["min"]):
					cur_v = maxf(float(ad["min"]), cur_v)
				if ad.has("max") and _is_finite_value(ad["max"]):
					cur_v = minf(float(ad["max"]), cur_v)
				if is_finite(cur_v) and not is_nan(cur_v):
					attrs[attr] = int(round(cur_v)) if absf(cur_v - roundf(cur_v)) < 0.000001 else cur_v
			return {"ok": true}

		"draw_card":
			var sid := _resolve_seat_ref(String(ad.get("seat", "$actor")), ctx)
			var deck_id := String(ad.get("deck_id", ""))
			var cnt := clampi(int(ad.get("count", 1)), 1, Schema.MAX_DECK_CARDS)
			for _i in range(cnt):
				var dr := _draw_single_card_internal(sid, deck_id, false)
				if not bool(dr["ok"]):
					break
			return {"ok": true}

		"discard_card":
			var sid := _resolve_seat_ref(String(ad.get("seat", "$target")), ctx)
			if sid.is_empty() or not (_state["hands"] as Dictionary).has(sid):
				return {"ok": true}
			var hand: Array = (_state["hands"] as Dictionary)[sid] as Array
			var specific := String(ad.get("card_uid", ""))
			if specific == "$card":
				specific = String(ctx.get("card_uid", ""))
			if not specific.is_empty():
				var idx := hand.find(specific)
				if idx >= 0:
					hand.remove_at(idx)
					((_state["cards"] as Dictionary)[specific] as Dictionary)["owner_seat"] = ""
					(_state["discard"] as Array).append(specific)
			else:
				var cnt := clampi(int(ad.get("count", 1)), 1, Schema.MAX_DECK_CARDS)
				for _i in range(cnt):
					if hand.is_empty():
						break
					var dropped := String(hand[hand.size() - 1])
					hand.remove_at(hand.size() - 1)
					((_state["cards"] as Dictionary)[dropped] as Dictionary)["owner_seat"] = ""
					(_state["discard"] as Array).append(dropped)
					var tpl := _card_templates[String(((_state["cards"] as Dictionary)[dropped] as Dictionary)["template_id"])] as Dictionary
					_append_public_log("%s 弃置了一张《%s》" % [
						String(((_state["seats"] as Dictionary)[sid] as Dictionary).get("display_name", sid)),
						String(tpl.get("name", dropped)),
					])
			return {"ok": true}

		"reveal_card":
			var sid := _resolve_seat_ref(String(ad.get("seat", "$target")), ctx)
			if sid.is_empty() or not (_state["hands"] as Dictionary).has(sid):
				return {"ok": true}
			var hand: Array = (_state["hands"] as Dictionary)[sid] as Array
			if hand.is_empty():
				return {"ok": true}
			var cuid := String(ad.get("card_uid", ""))
			if cuid == "$card":
				cuid = String(ctx.get("card_uid", ""))
			var idx := hand.find(cuid) if not cuid.is_empty() else 0
			if idx < 0:
				idx = 0
			var rev_uid := String(hand[idx])
			hand.remove_at(idx)
			var crec := (_state["cards"] as Dictionary)[rev_uid] as Dictionary
			crec["owner_seat"] = ""
			var tpl := _card_templates[String(crec["template_id"])] as Dictionary
			(_state["table_cards"] as Array).append({
				"card_uid": rev_uid,
				"template_id": String(crec["template_id"]),
				"name": String(tpl.get("name", rev_uid)),
				"played_by": sid,
				"face_up": true,
				"target_kind": "none",
				"target_id": "",
			})
			_append_public_log("亮出《%s》" % String(tpl.get("name", rev_uid)))
			return {"ok": true}

		"shuffle_deck":
			var deck_id := String(ad.get("deck_id", ""))
			if deck_id.is_empty():
				deck_id = _default_deck_id()
			if not deck_id.is_empty():
				_shuffle_deck_internal(deck_id)
			return {"ok": true}

		"roll_dice":
			var die_id := String(ad.get("die_id", ""))
			var sid := _resolve_seat_ref(String(ad.get("seat", "$actor")), ctx)
			var rr := _roll_die_internal(die_id, sid)
			if not bool(rr["ok"]):
				return rr
			var tf_r := _state["rules_fired_this_turn"] as Dictionary
			tf_r["_player_rolls"] = int(tf_r.get("_player_rolls", 0)) + 1
			var r_ctx := ctx.duplicate(true)
			r_ctx["actor"] = sid
			r_ctx["roll"] = rr["roll"]
			var face_effs: Array = rr.get("effects", []) as Array
			if not face_effs.is_empty():
				var fr := _run_action_list(face_effs, r_ctx)
				if not bool(fr["ok"]):
					return fr
			return _dispatch_event("dice_roll", r_ctx)

		"add_stop_tag":
			var tag := String(ad.get("tag", "")).strip_edges()
			if tag.is_empty():
				return {"ok": true}
			for target_st in _match_stops_for_action(ad, ctx):
				var sd := (_state["board_stops"] as Dictionary)[target_st] as Dictionary
				var tags_a: Array = sd["terrain_tags"] as Array
				if not tags_a.has(tag):
					tags_a.append(tag)
			return {"ok": true}

		"remove_stop_tag":
			var tag := String(ad.get("tag", "")).strip_edges()
			if tag.is_empty():
				return {"ok": true}
			for target_st in _match_stops_for_action(ad, ctx):
				var sd := (_state["board_stops"] as Dictionary)[target_st] as Dictionary
				(sd["terrain_tags"] as Array).erase(tag)
			return {"ok": true}

		"add_score":
			var sid := _resolve_seat_ref(String(ad.get("seat", "$actor")), ctx)
			if sid.is_empty():
				return {"ok": true}
			var raw_sd: Variant = ad.get("delta", 0)
			if not (raw_sd is int or raw_sd is float) or not _is_finite_value(raw_sd):
				return {"ok": true}
			var delta := clampi(int(raw_sd), -MAX_SCORE_DELTA, MAX_SCORE_DELTA)
			var scores := _state["scores"] as Dictionary
			scores[sid] = int(scores.get(sid, 0)) + delta
			var s_ctx := ctx.duplicate(true)
			s_ctx["actor"] = sid
			s_ctx["score_delta"] = delta
			return _dispatch_event("score_change", s_ctx)

		"set_var":
			var k := String(ad.get("key", "")).strip_edges()
			var sv_val: Variant = ad.get("value", 0)
			if k.is_empty() or not _is_finite_value(sv_val):
				return {"ok": true}
			var vars_d := _state["vars"] as Dictionary
			if not vars_d.has(k) and vars_d.size() >= Schema.MAX_VARS:
				return {"ok": false, "error": "too_many_vars"}
			vars_d[k] = sv_val
			var v_ctx := ctx.duplicate(true)
			v_ctx["var_key"] = k
			return _dispatch_event("var_change", v_ctx)

		"add_var":
			var k := String(ad.get("key", "")).strip_edges()
			var raw_vd: Variant = ad.get("delta", 0.0)
			if k.is_empty() or not (raw_vd is int or raw_vd is float) or not _is_finite_value(raw_vd):
				return {"ok": true}
			var vars_d := _state["vars"] as Dictionary
			if not vars_d.has(k) and vars_d.size() >= Schema.MAX_VARS:
				return {"ok": false, "error": "too_many_vars"}
			var nv := float(vars_d.get(k, 0.0)) + float(raw_vd)
			if is_finite(nv) and not is_nan(nv):
				vars_d[k] = int(round(nv)) if absf(nv - roundf(nv)) < 0.000001 else nv
			var v_ctx := ctx.duplicate(true)
			v_ctx["var_key"] = k
			return _dispatch_event("var_change", v_ctx)

		"set_dice_mod":
			var raw_dm_d: Variant = ad.get("delta", 0.0)
			if not (raw_dm_d is int or raw_dm_d is float) or not _is_finite_value(raw_dm_d):
				return {"ok": true}
			var mods_arr: Array = _state["dice_modifiers"] as Array
			if mods_arr.size() >= MAX_DICE_MODS:
				return {"ok": true}
			var mod_rec := {
				"id": _alloc_uid("dm"),
				"die_id": String(ad.get("die_id", "")).strip_edges(),
				"face_id": String(ad.get("face_id", "")).strip_edges(),
				"face_tag": String(ad.get("face_tag", "")).strip_edges(),
				"delta": clampf(float(raw_dm_d), -1000.0, 1000.0),
				"expires": String(ad.get("expires", "roll")).strip_edges(),
				"source": String(ad.get("source", "rule")).strip_edges(),
			}
			mods_arr.append(mod_rec)
			return {"ok": true}

		"next_turn":
			return _advance_turn_internal(true)

		"skip_next_turn":
			var sid := _resolve_seat_ref(String(ad.get("seat", "$next")), ctx)
			if not sid.is_empty() and (_state["seats"] as Dictionary).has(sid):
				((_state["seats"] as Dictionary)[sid] as Dictionary)["skipped"] = true
			return {"ok": true}

		"set_phase":
			var ph := String(ad.get("phase", "")).strip_edges()
			if not ph.is_empty():
				_state["phase"] = ph
			return {"ok": true}

		"emit_public_notice":
			_append_public_log(String(ad.get("text", "")))
			return {"ok": true}

		"emit_private_notice":
			var sid := _resolve_seat_ref(String(ad.get("seat", "$actor")), ctx)
			if not sid.is_empty():
				_append_private_notice(sid, String(ad.get("text", "")))
			return {"ok": true}

		"declare_winner":
			var w_ref := String(ad.get("seat", "$actor"))
			var w_sid := "draw" if w_ref == "draw" else _resolve_seat_ref(w_ref, ctx)
			_state["ended"] = true
			_state["winner"] = w_sid
			_state["win_reason"] = String(ad.get("reason", "达成胜利条件"))
			_append_public_log("对局结束！获胜者：%s（%s）" % [w_sid, String(_state["win_reason"])])
			return {"ok": true}

		_:
			return {"ok": false, "error": "unknown_rule_action", "op": op}


func _match_stops_for_action(ad: Dictionary, ctx: Dictionary) -> Array[String]:
	var raw_st := String(ad.get("stop_id", "$stop")).strip_edges()
	var stops_d := _state["board_stops"] as Dictionary
	var out: Array[String] = []
	if raw_st == "*":
		var has_lvl := ad.has("level")
		var req_lvl := int(ad.get("level", 0))
		var req_tag := String(ad.get("has_tag", "")).strip_edges()
		for st_id in (_state["board_stop_order"] as Array):
			var sid := String(st_id)
			var sd := stops_d[sid] as Dictionary
			if has_lvl and int(sd.get("level", 0)) != req_lvl:
				continue
			if not req_tag.is_empty() and not (sd.get("terrain_tags", []) as Array).has(req_tag):
				continue
			out.append(sid)
		return out
	var resolved := _resolve_stop_ref(raw_st, ctx)
	if not resolved.is_empty() and stops_d.has(resolved):
		out.append(resolved)
	return out


func _advance_turn_internal(dispatch_rules: bool = true) -> Dictionary:
	var order: Array = _state["seat_order"] as Array
	if order.is_empty():
		return {"ok": true}
	var ending_seat := _current_turn_seat()
	# Decrement cooldowns on ending seat's pieces
	var pieces_d := _state["pieces"] as Dictionary
	for pk in pieces_d.keys():
		var prec := pieces_d[pk] as Dictionary
		if String(prec.get("owner_seat", "")) == ending_seat:
			var cds := prec["cooldowns"] as Dictionary
			var erase_ks: Array[String] = []
			for sk in cds.keys():
				var nv := int(cds[sk]) - 1
				if nv <= 0:
					erase_ks.append(String(sk))
				else:
					cds[sk] = nv
			for ek in erase_ks:
				cds.erase(ek)

	# Expire turn-scoped dice modifiers
	var kept_mods: Array = []
	for mv in (_state["dice_modifiers"] as Array):
		if String((mv as Dictionary).get("expires", "roll")) != "turn":
			kept_mods.append(mv)
	_state["dice_modifiers"] = kept_mods

	var n := order.size()
	var next_idx := int(_state["turn_seat_idx"])
	for _attempt in range(n + 1):
		next_idx = posmod(next_idx + 1, n)
		var cand_sid := String(order[next_idx])
		var cand_seat := (_state["seats"] as Dictionary)[cand_sid] as Dictionary
		if bool(cand_seat.get("skipped", false)):
			cand_seat["skipped"] = false
			continue
		break
	_state["turn_seat_idx"] = next_idx
	_state["turn_number"] = int(_state["turn_number"]) + 1
	_state["rules_fired_this_turn"] = {}

	if dispatch_rules and String(_state["play_mode"]) == "rules":
		return _dispatch_event("turn_start", {"actor": _current_turn_seat()})
	return {"ok": true}


func _check_win_rules(ctx: Dictionary) -> void:
	if bool(_state.get("ended", false)) or String(_state["play_mode"]) != "rules":
		return
	var win_rules: Array = _game_def.get("win_rules", []) as Array if _game_def.get("win_rules") is Array else []
	for wv in win_rules:
		var wd := wv as Dictionary
		if _eval_cond_list(wd.get("cond", []), ctx):
			var w_ref := String(wd.get("winner", "$actor"))
			var w_sid := "draw" if w_ref == "draw" else _resolve_seat_ref(w_ref, ctx)
			_state["ended"] = true
			_state["winner"] = w_sid
			_state["win_reason"] = String(wd.get("reason", wd.get("name", "达成胜利条件")))
			_append_public_log("对局结束！获胜者：%s（%s）" % [w_sid, String(_state["win_reason"])])
			return


func _pay_cost(cost_v: Variant, seat_id: String, piece_uid: String) -> Dictionary:
	if not (cost_v is Dictionary) or (cost_v as Dictionary).is_empty():
		return {"ok": true}
	var cost_d := cost_v as Dictionary
	var scores := _state["scores"] as Dictionary
	var vars_d := _state["vars"] as Dictionary
	var p_attrs: Dictionary = ((_state["pieces"] as Dictionary)[piece_uid] as Dictionary)["attrs"] as Dictionary if (not piece_uid.is_empty() and (_state["pieces"] as Dictionary).has(piece_uid)) else {}

	# Check affordability first
	for ck in cost_d.keys():
		var k := String(ck)
		var need := int(cost_d[ck])
		if need <= 0:
			continue
		if k == "score":
			if int(scores.get(seat_id, 0)) < need:
				return {"ok": false, "error": "insufficient_cost", "resource": "score"}
		elif k.begins_with("var:"):
			var vk := k.substr(4)
			if int(vars_d.get(vk, 0)) < need:
				return {"ok": false, "error": "insufficient_cost", "resource": k}
		else:
			if int(p_attrs.get(k, 0)) < need:
				return {"ok": false, "error": "insufficient_cost", "resource": k}

	# Deduct
	for ck2 in cost_d.keys():
		var k2 := String(ck2)
		var need2 := int(cost_d[ck2])
		if need2 <= 0:
			continue
		if k2 == "score":
			scores[seat_id] = int(scores.get(seat_id, 0)) - need2
		elif k2.begins_with("var:"):
			var vk2 := k2.substr(4)
			vars_d[vk2] = int(vars_d.get(vk2, 0)) - need2
		else:
			p_attrs[k2] = int(p_attrs.get(k2, 0)) - need2
	return {"ok": true}


func _visible_card_targets(seat_id: String) -> Array[String]:
	var targets: Array[String] = []
	targets.append_array(_state["hands"][seat_id])
	targets.append_array(_state["discard"])
	for card in _state["table_cards"]:
		targets.append(card["card_uid"])
	return targets


func _validate_target(target_kind: String, target_id: String, seat_id: String) -> Dictionary:
	match target_kind:
		"none", "":
			return {"ok": true, "resolved_target": ""}
		"stop":
			if not (_state["board_stops"] as Dictionary).has(target_id):
				return {"ok": false, "error": "invalid_target_stop", "target_id": target_id}
			return {"ok": true, "resolved_target": target_id}
		"piece":
			if not (_state["pieces"] as Dictionary).has(target_id):
				return {"ok": false, "error": "invalid_target_piece", "target_id": target_id}
			return {"ok": true, "resolved_target": target_id}
		"player":
			var sid := _resolve_seat_for_viewer(target_id)
			if sid.is_empty():
				return {"ok": false, "error": "invalid_target_player", "target_id": target_id}
			return {"ok": true, "resolved_target": sid}
		"card":
			if not _visible_card_targets(seat_id).has(target_id):
				return {"ok": false, "error": "invalid_target_card", "target_id": target_id}
			return {"ok": true, "resolved_target": target_id}
		_:
			return {"ok": false, "error": "unknown_target_kind", "target_kind": target_kind}


# ==============================================================================
# Unified Visibility-Projected View (Human UI, Spectator, External Agent)
# Advisor Red Lines #3 & #7: ZERO leakage of hidden hands or deck order!
# ==============================================================================
func build_view_for(viewer_id: String) -> Dictionary:
	if not _session_active:
		return {"ok": false, "error": "session_not_active"}

	var my_seat := _resolve_seat_for_viewer(viewer_id)
	var turn_seat := _current_turn_seat()
	var is_my_turn := (not my_seat.is_empty()) and (my_seat == turn_seat)

	# Public seats summary (hand_count ONLY, NEVER card contents!)
	var seats_pub: Array[Dictionary] = []
	var seats_d := _state["seats"] as Dictionary
	var hands_d := _state["hands"] as Dictionary
	for sid_v in (_state["seat_order"] as Array):
		var sid := String(sid_v)
		var sd := seats_d[sid] as Dictionary
		seats_pub.append({
			"seat_id": sid,
			"slot_index": int(sd["slot_index"]),
			"player_id": String(sd["player_id"]),
			"display_name": String(sd["display_name"]),
			"is_agent": bool(sd["is_agent"]),
			"connected": bool(sd["connected"]),
			"control_gen": int(sd["control_gen"]),
			"hand_count": (hands_d[sid] as Array).size(),
		})

	# Public stops list
	var stops_pub: Array[Dictionary] = []
	var stops_d := _state["board_stops"] as Dictionary
	for st_id_v in (_state["board_stop_order"] as Array):
		stops_pub.append((stops_d[String(st_id_v)] as Dictionary).duplicate(true))

	# Public pieces list
	var pieces_pub: Array[Dictionary] = []
	var pieces_d := _state["pieces"] as Dictionary
	for puid_v in (_state["piece_order"] as Array):
		var puid := String(puid_v)
		if pieces_d.has(puid):
			pieces_pub.append((pieces_d[puid] as Dictionary).duplicate(true))

	# Public decks: COUNT ONLY! Never expose card UIDs or deck order!
	var decks_pub: Dictionary = {}
	var decks_d := _state["decks"] as Dictionary
	for dk in decks_d.keys():
		decks_pub[String(dk)] = (decks_d[dk] as Array).size()

	# Public discard pile
	var discard_pub: Array[Dictionary] = []
	var cards_d := _state["cards"] as Dictionary
	for duid_v in (_state["discard"] as Array):
		var duid := String(duid_v)
		var crec := cards_d.get(duid, {}) as Dictionary
		var tid := String(crec.get("template_id", ""))
		var tpl := _card_templates.get(tid, {}) as Dictionary
		discard_pub.append({
			"card_uid": duid,
			"template_id": tid,
			"name": String(tpl.get("name", tid)),
			"tags": (tpl.get("tags", []) as Array).duplicate(),
		})

	# Public table_cards (redact face-down cards!)
	var table_pub: Array[Dictionary] = []
	for tcv in (_state["table_cards"] as Array):
		var tcd := tcv as Dictionary
		if bool(tcd.get("face_up", true)):
			table_pub.append(tcd.duplicate(true))
		else:
			table_pub.append({
				"card_uid": String(tcd.get("card_uid", "")),
				"back_label": String(tcd.get("back_label", "桌游牌")),
				"played_by": String(tcd.get("played_by", "")),
				"face_up": false,
			})

	# Effective live dice probabilities (same exact function as sampling!)
	var dice_pub: Dictionary = {}
	var dks := _dice_templates.keys()
	dks.sort()
	for did_v in dks:
		var did := String(did_v)
		var eff := Schema.compute_effective_dice(_dice_templates[did] as Dictionary, _state["dice_modifiers"] as Array)
		# Strip internal rule effects from view projection
		if bool(eff.get("ok", false)):
			var clean_faces: Array[Dictionary] = []
			for fv in (eff["faces"] as Array):
				var fd := (fv as Dictionary).duplicate(true)
				fd.erase("effects")
				clean_faces.append(fd)
			eff["faces"] = clean_faces
		dice_pub[did] = eff

	# Private slice (STRICTLY gated to my_seat; empty for spectators and never includes others!)
	var my_hand_out: Array[Dictionary] = []
	var my_notices_out: Array[Dictionary] = []
	var legal_out: Array[Dictionary] = []
	if not my_seat.is_empty():
		for cuid_v in (hands_d[my_seat] as Array):
			var cuid := String(cuid_v)
			var crec := cards_d[cuid] as Dictionary
			var tid := String(crec["template_id"])
			var tpl := _card_templates[tid] as Dictionary
			my_hand_out.append({
				"card_uid": cuid,
				"template_id": tid,
				"name": String(tpl.get("name", tid)),
				"front_text": String(tpl.get("front_text", "")),
				"back_label": String(tpl.get("back_label", "桌游牌")),
				"color_hex": String(tpl.get("color_hex", "#EFE7D6")),
				"tags": (tpl.get("tags", []) as Array).duplicate(),
				"attrs": (tpl.get("attrs", {}) as Dictionary).duplicate(true) if tpl.get("attrs") is Dictionary else {},
				"cost": (tpl.get("cost", {}) as Dictionary).duplicate(true) if tpl.get("cost") is Dictionary else {},
				"target_kind": String(tpl.get("target_kind", "none")),
			})
		for nv in ((_state["private_notices"] as Dictionary)[my_seat] as Array):
			if nv is Dictionary:
				my_notices_out.append((nv as Dictionary).duplicate(true))
		legal_out = get_legal_actions(my_seat)

	return {
		"ok": true,
		"table_id": String(_state["table_id"]),
		"box_id": String(_state["box_id"]),
		"box_version_hash": String(_state["box_version_hash"]),
		"game_id": String(_state["game_id"]),
		"game_name": String(_state["game_name"]),
		"manual": String(_state["manual"]),
		"play_mode": String(_state["play_mode"]),
		"state_rev": int(_state["state_rev"]),
		"turn_number": int(_state["turn_number"]),
		"phase": String(_state["phase"]),
		"turn_seat": turn_seat,
		"is_my_turn": is_my_turn,
		"ended": bool(_state["ended"]),
		"winner": String(_state["winner"]),
		"win_reason": String(_state["win_reason"]),
		"seats": seats_pub,
		"spectators": (_state["spectators"] as Array).duplicate(true),
		"board_stops": stops_pub,
		"pieces": pieces_pub,
		"decks": decks_pub,
		"discard": discard_pub,
		"table_cards": table_pub,
		"scores": (_state["scores"] as Dictionary).duplicate(true),
		"vars": (_state["vars"] as Dictionary).duplicate(true),
		"dice": dice_pub,
		"last_roll": (_state["last_roll"] as Dictionary).duplicate(true),
		"public_log": (_state["public_log"] as Array).duplicate(true),
		"world_snapshot": (_state["world_snapshot"] as Dictionary).duplicate(true),
		"my_seat_id": my_seat,
		"my_hand": my_hand_out,
		"private_notices": my_notices_out,
		"legal_actions": legal_out,
	}


func get_legal_actions(seat_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _session_active or bool(_state.get("ended", false)):
		return out
	var sid := _resolve_seat_for_viewer(seat_id)
	if sid.is_empty():
		return out
	var mode := String(_state["play_mode"])

	if mode == "free":
		out.append({"op": "free_move_piece", "label": "自由移子", "params_hint": "piece_uid, to_stop"})
		out.append({"op": "free_spawn_piece", "label": "放置棋子", "params_hint": "template_id, stop_id"})
		out.append({"op": "free_remove_piece", "label": "收起棋子", "params_hint": "piece_uid"})
		out.append({"op": "free_set_piece_attr", "label": "调整属性", "params_hint": "piece_uid, attr, value"})
		if not (_state["decks"] as Dictionary).is_empty():
			out.append({"op": "free_draw_card", "label": "摸牌", "params_hint": "deck_id?"})
			out.append({"op": "free_shuffle_deck", "label": "洗牌", "params_hint": "deck_id?"})
		var fhand: Array = (_state["hands"] as Dictionary)[sid] as Array
		if not fhand.is_empty():
			out.append({"op": "free_play_card", "label": "出牌到桌面", "params_hint": "card_uid, face_up?", "targets": fhand.duplicate()})
			out.append({"op": "free_discard_card", "label": "弃牌", "params_hint": "card_uid", "targets": fhand.duplicate()})
			out.append({"op": "free_reveal_card", "label": "亮牌", "params_hint": "card_uid", "targets": fhand.duplicate()})
		if not _dice_templates.is_empty():
			out.append({"op": "free_roll_dice", "label": "掷骰", "params_hint": "die_id", "targets": _dice_templates.keys()})
		out.append({"op": "free_toggle_stop_tag", "label": "切换地形标记", "params_hint": "stop_id, tag"})
		out.append({"op": "free_add_score", "label": "计分调整", "params_hint": "target_seat?, delta"})
		out.append({"op": "free_set_var", "label": "变量调整", "params_hint": "key, value"})
		out.append({"op": "free_next_turn", "label": "切换回合", "params_hint": ""})
		return out

	# Rules mode: submit_answer is available anytime if a rule listens to table_answer_submitted
	var has_ans_rule := false
	for r in _sorted_rules:
		if String(r.get("event", "")) == "table_answer_submitted":
			has_ans_rule = true
			break
	if has_ans_rule:
		out.append({"op": "submit_answer", "label": "提交桌内作答", "params_hint": "text"})

	if sid != _current_turn_seat():
		return out

	var stops_d := _state["board_stops"] as Dictionary
	var pieces_d := _state["pieces"] as Dictionary
	for puid_v in (_state["piece_order"] as Array):
		var puid := String(puid_v)
		if not pieces_d.has(puid):
			continue
		var prec := pieces_d[puid] as Dictionary
		if String(prec["owner_seat"]) != sid:
			continue
		var from_st := String(prec["stop_id"])
		var from_d := stops_d[from_st] as Dictionary
		var valid_dests: Array[String] = []
		var attrs := prec["attrs"] as Dictionary
		for nb_v in (from_d.get("neighbours", []) as Array):
			var nb := String(nb_v)
			var to_d := stops_d[nb] as Dictionary
			var blocked := false
			var cost := 1
			for tv in (to_d.get("terrain_tags", []) as Array):
				var ts := String(tv)
				if _terrain_defs.has(ts):
					var td := _terrain_defs[ts] as Dictionary
					if bool(td.get("blocked", false)):
						blocked = true
						break
					if td.has("move_cost"):
						cost = maxi(cost, int(td["move_cost"]))
			if blocked:
				continue
			if attrs.has("stamina") and int(attrs["stamina"]) < cost:
				continue
			valid_dests.append(nb)
		if not valid_dests.is_empty():
			out.append({
				"op": "move_piece",
				"label": "移动 %s" % String(prec["name"]),
				"piece_uid": puid,
				"targets": valid_dests,
				"params_hint": "piece_uid, to_stop",
			})
		# Active skills
		var tpl := _piece_templates.get(String(prec["template_id"]), {}) as Dictionary
		var cds := prec["cooldowns"] as Dictionary
		for skv in (tpl.get("skills", []) as Array):
			var skd := skv as Dictionary
			if String(skd.get("trigger", "active")) != "active":
				continue
			var sk_id := String(skd["id"])
			if int(cds.get(sk_id, 0)) > 0:
				continue
			var can_pay := true
			var cost_d: Dictionary = skd.get("cost", {}) as Dictionary if skd.get("cost") is Dictionary else {}
			for ck in cost_d.keys():
				var ck_s := String(ck)
				var need := int(cost_d[ck])
				if need <= 0:
					continue
				if ck_s == "score":
					if int((_state["scores"] as Dictionary).get(sid, 0)) < need:
						can_pay = false
				elif ck_s.begins_with("var:"):
					if int((_state["vars"] as Dictionary).get(ck_s.substr(4), 0)) < need:
						can_pay = false
				elif int(attrs.get(ck_s, 0)) < need:
					can_pay = false
			if not can_pay:
				continue
			var s_ctx := {"actor": sid, "piece_uid": puid, "stop_id": from_st}
			if not _eval_cond_list(skd.get("cond", []), s_ctx):
				continue
			out.append({
				"op": "use_skill",
				"label": "技能：%s" % String(skd.get("name", sk_id)),
				"piece_uid": puid,
				"skill_id": sk_id,
				"cost": cost_d.duplicate(true),
				"params_hint": "piece_uid, skill_id",
			})

	# Playable cards in my hand (bounded per turn in competitive matches with win_rules)
	var my_hand: Array = (_state["hands"] as Dictionary)[sid] as Array
	var has_win_rules_la := (_game_def.get("win_rules", []) is Array) and not (_game_def.get("win_rules", []) as Array).is_empty()
	var turn_flags_la := _state["rules_fired_this_turn"] as Dictionary
	var plays_done_la := int(turn_flags_la.get("_card_plays", 0))
	var card_cap_la := 1 if (has_win_rules_la and int(_state.get("turn_number", 1)) == 1 and bool(turn_flags_la.get("_free_rolled", false))) else MAX_CARD_PLAYS_PER_TURN
	if (not has_win_rules_la) or plays_done_la < card_cap_la:
		for cuid_v in my_hand:
			var cuid := String(cuid_v)
			var crec := (_state["cards"] as Dictionary)[cuid] as Dictionary
			var tpl := _card_templates[String(crec["template_id"])] as Dictionary
			var tk := String(tpl.get("target_kind", "none"))
			var c_targets: Array[String] = []
			match tk:
				"stop":
					for st_v in (_state["board_stop_order"] as Array):
						c_targets.append(String(st_v))
				"piece":
					for p_v in (_state["piece_order"] as Array):
						c_targets.append(String(p_v))
				"player":
					var is_self_discard := false
					if (_state["seat_order"] as Array).size() > 1:
						var effs_c: Array = tpl.get("effects", []) as Array if tpl.get("effects") is Array else []
						for ef_c in effs_c:
							if ef_c is Dictionary and String((ef_c as Dictionary).get("op", "")) == "discard_card" and String((ef_c as Dictionary).get("seat", "$target")) == "$target":
								is_self_discard = true
								break
					for s_v in (_state["seat_order"] as Array):
						var ss := String(s_v)
						if is_self_discard and ss == sid:
							continue
						c_targets.append(ss)
				"card":
					c_targets = _visible_card_targets(sid)
			out.append({
				"op": "play_card",
				"label": "打出《%s》" % String(tpl.get("name", cuid)),
				"card_uid": cuid,
				"template_id": String(crec["template_id"]),
				"target_kind": tk,
				"targets": c_targets,
				"cost": (tpl.get("cost", {}) as Dictionary).duplicate(true) if tpl.get("cost") is Dictionary else {},
				"params_hint": "card_uid" + (", target_id" if tk != "none" else ""),
			})

	# Draw card if any deck (or discard) has cards and hand/turn draw is below cap
	var draws_done_la := int(turn_flags_la.get("_draws", 0))
	if my_hand.size() < MAX_HAND_SIZE and ((not has_win_rules_la) or draws_done_la < MAX_DRAWS_PER_TURN):
		var decks_d := _state["decks"] as Dictionary
		var has_disc := not (_state["discard"] as Array).is_empty()
		var d_keys := decks_d.keys()
		d_keys.sort()
		for dk_v in d_keys:
			var dk := String(dk_v)
			if not (decks_d[dk] as Array).is_empty() or has_disc:
				out.append({
					"op": "draw_card",
					"label": "摸牌",
					"deck_id": dk,
					"params_hint": "deck_id",
				})

	# Roll dice (only dice with positive effective total weight and within per-turn limit!)
	var rolls_done := int((_state["rules_fired_this_turn"] as Dictionary).get("_player_rolls", 0))
	if rolls_done < MAX_ROLLS_PER_TURN:
		var die_keys := _dice_templates.keys()
		die_keys.sort()
		for did_v in die_keys:
			var did := String(did_v)
			var eff := Schema.compute_effective_dice(_dice_templates[did] as Dictionary, _state["dice_modifiers"] as Array)
			if bool(eff.get("ok", false)):
				out.append({
					"op": "roll_dice",
					"label": "掷【%s】" % String(eff.get("name", did)),
					"die_id": did,
					"params_hint": "die_id",
				})

	out.append({"op": "end_turn", "label": "结束回合", "params_hint": ""})
	return out


# ==============================================================================
# Built-in Headless Match Simulator (Agent Self-Playtest Without Mutating Box!)
# ==============================================================================
static func simulate_match(
	box: Dictionary,
	game_id: String,
	play_mode: String = "rules",
	num_players: int = 2,
	max_turns: int = 30,
	rng_seed: int = 42
) -> Dictionary:
	var box_clone := box.duplicate(true)
	var seats: Array = []
	for i in range(maxi(1, num_players)):
		seats.append({
			"seat_id": "seat_%d" % i,
			"player_id": "sim_bot_%d" % i,
			"display_name": "试玩员%d" % (i + 1),
			"is_agent": true,
		})

	var eng: Variant = new()
	var st_r: Dictionary = eng.start_session(box_clone, game_id, play_mode, seats, rng_seed)
	if not bool(st_r.get("ok", false)):
		return st_r

	var bot_rng := RandomNumberGenerator.new()
	bot_rng.seed = (rng_seed * 2654435761) & 0x7FFFFFFF
	var actions_executed := 0
	var max_steps_seen := 0
	var deadlocked := false
	var turns_done := 0

	while turns_done < maxi(1, max_turns) and not bool(eng._state.get("ended", false)):
		var cur_seat: String = String(eng._current_turn_seat())
		var sub_actions := 0
		var ended_turn := false
		while sub_actions < 4 and not ended_turn and not bool(eng._state.get("ended", false)):
			var legals: Array[Dictionary] = eng.get_legal_actions(cur_seat)
			if legals.is_empty():
				deadlocked = true
				break
			var chosen: Dictionary = {}
			if play_mode == "free":
				var free_pool: Array[Dictionary] = []
				for la in legals:
					var lop := String(la["op"])
					if lop in ["free_move_piece", "free_draw_card", "free_roll_dice", "free_add_score", "free_next_turn"]:
						free_pool.append(la)
				if sub_actions >= 2 or free_pool.is_empty():
					chosen = {"op": "free_next_turn"}
				else:
					chosen = free_pool[bot_rng.randi() % free_pool.size()]
			else:
				var active_pool: Array[Dictionary] = []
				for la in legals:
					var lop := String(la["op"])
					if lop != "end_turn" and lop != "submit_answer":
						active_pool.append(la)
				if sub_actions >= 3 or active_pool.is_empty():
					chosen = {"op": "end_turn"}
				else:
					chosen = active_pool[bot_rng.randi() % active_pool.size()]

			var act := _materialize_sim_action(eng, cur_seat, chosen, bot_rng)
			var ar: Dictionary = eng.apply_action(act)
			if bool(ar.get("ok", false)):
				actions_executed += 1
				max_steps_seen = maxi(max_steps_seen, int(ar.get("steps", 0)))
				if String(act["op"]) in ["end_turn", "free_next_turn"]:
					ended_turn = true
			else:
				if String(act["op"]) in ["end_turn", "free_next_turn"]:
					deadlocked = true
					break
				var end_op := "end_turn" if play_mode == "rules" else "free_next_turn"
				var er: Dictionary = eng.apply_action({"op": end_op, "seat_id": cur_seat})
				if bool(er.get("ok", false)):
					actions_executed += 1
					ended_turn = true
				else:
					deadlocked = true
					break
			sub_actions += 1

		if deadlocked:
			break
		if not ended_turn and not bool(eng._state.get("ended", false)):
			var end_op2 := "end_turn" if play_mode == "rules" else "free_next_turn"
			var er2: Dictionary = eng.apply_action({"op": end_op2, "seat_id": cur_seat})
			if bool(er2.get("ok", false)):
				actions_executed += 1
		turns_done += 1

	return {
		"ok": true,
		"game_id": game_id,
		"play_mode": play_mode,
		"turns_played": turns_done,
		"actions_executed": actions_executed,
		"max_steps_in_action": max_steps_seen,
		"ended": bool(eng._state.get("ended", false)),
		"winner": String(eng._state.get("winner", "")),
		"win_reason": String(eng._state.get("win_reason", "")),
		"deadlocked": deadlocked,
		"final_scores": (eng._state["scores"] as Dictionary).duplicate(true),
		"state_rev": int(eng._state["state_rev"]),
	}


static func _materialize_sim_action(eng: Variant, seat_id: String, chosen: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var op := String(chosen.get("op", "end_turn"))
	var act: Dictionary = {"op": op, "seat_id": seat_id}
	match op:
		"move_piece":
			act["piece_uid"] = String(chosen.get("piece_uid", ""))
			var targs: Array = chosen.get("targets", []) as Array
			act["to_stop"] = String(targs[rng.randi() % targs.size()]) if not targs.is_empty() else ""
		"use_skill":
			act["piece_uid"] = String(chosen.get("piece_uid", ""))
			act["skill_id"] = String(chosen.get("skill_id", ""))
		"play_card":
			act["card_uid"] = String(chosen.get("card_uid", ""))
			var tk := String(chosen.get("target_kind", "none"))
			var targs: Array = chosen.get("targets", []) as Array
			if tk == "player" and targs.size() > 1:
				var others: Array[String] = []
				for tv in targs:
					if String(tv) != seat_id:
						others.append(String(tv))
				act["target_id"] = others[rng.randi() % others.size()] if not others.is_empty() else String(targs[0])
			elif tk != "none" and not targs.is_empty():
				act["target_id"] = String(targs[rng.randi() % targs.size()])
		"draw_card":
			act["deck_id"] = String(chosen.get("deck_id", ""))
		"roll_dice":
			act["die_id"] = String(chosen.get("die_id", ""))
		"free_move_piece":
			var p_ord: Array = eng._state["piece_order"] as Array
			var s_ord: Array = eng._state["board_stop_order"] as Array
			if not p_ord.is_empty() and not s_ord.is_empty():
				act["piece_uid"] = String(p_ord[rng.randi() % p_ord.size()])
				act["to_stop"] = String(s_ord[rng.randi() % s_ord.size()])
			else:
				act["op"] = "free_next_turn"
		"free_roll_dice":
			var dks: Array = (eng._dice_templates as Dictionary).keys()
			dks.sort()
			if not dks.is_empty():
				act["die_id"] = String(dks[rng.randi() % dks.size()])
			else:
				act["op"] = "free_next_turn"
		"free_add_score":
			act["target_seat"] = seat_id
			act["delta"] = 1
	return act
