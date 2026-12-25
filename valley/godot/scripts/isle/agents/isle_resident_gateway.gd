extends "res://scripts/valley_resident_gateway.gd"
class_name IsleResidentGateway
## AI-Native External Resident Agent Gateway for MaiValley ACNH Isle mode (loopback 127.0.0.1:19780).
## Subclasses ValleyResidentGateway for 100% protocol/SDK/security parity while adding Isle living verbs
## AND procedural 3D item/furniture creation (`create_ugc_item`) backed by IsleUgcValidator (S0-S7) & IsleUgcRegistry!

const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const IsleUgcRegistryScript = preload("res://scripts/isle/agents/isle_ugc_registry.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleTailorScript = preload("res://scripts/isle/facilities/isle_tailor.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")

const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleVillagerAutonomyScript = preload("res://scripts/isle/agents/isle_villager_autonomy.gd")
const IsleHousekeepingScript = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const IsleHabitatsScript = preload("res://scripts/isle/activities/isle_habitats.gd")
const IsleGyroidsScript = preload("res://scripts/isle/activities/isle_gyroids.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleCustomWoodcraftScript = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleCompanionMomentScript = preload("res://scripts/isle/agents/isle_companion_moment.gd")
const IsleHarborWakeThrottlerScript = preload("res://scripts/isle/agents/isle_harbor_wake_throttler.gd")
const IslePhotoAlbumModalScript = preload("res://scripts/isle/ui/isle_photo_album_modal.gd")
const Living = preload("res://scripts/isle/agents/isle_agent_living.gd")
const Navigation = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
const AgentScene = preload("res://scripts/isle/agents/isle_agent_scene.gd")
const ISLE_VERBS: PackedStringArray = [
	"start_activity", "cancel_activity", "finish_activity",
	"talk", "wear", "decorate", "set_light",
	"edit_document",
	"preview_renovation",
	"propose_renovation",
	"contribute_renovation",
	"place_partner_cabin",
	"wear_design",
	"clear_design",
	"craft_diy",
	"store_item",
	"manage_pocket",
	"claim_mail",
	"buy_display",
	"sell_pocket",
	"order_display",
	"arrange_display",
	"tend",
	"share_meal",
	"social_cue",
	"sketch_studio",
	"curate_space",
	"eat_meal",
	"set_rest",
	"cast_line",
	"create_ugc_item",
	"fish",
	"water_flower",
	"water_crop",
	"shake_tree",
	"react",
	"donate_project",
	"gift_player",
	"celebrate_event",
]

const TEND_TARGET_KINDS: PackedStringArray = ["crop", "flower", "habitat", "gyroid"]
const TEND_OPS: PackedStringArray = ["water", "feed", "clean", "tune"]
const TEND_GYROID_PITCH_SEMIS: Array[int] = [-5, -3, 0, 2, 4, 7]
const SHARE_MEAL_OPS: PackedStringArray = ["serve", "eat", "invite"]
const SOCIAL_CUE_OPS: PackedStringArray = ["show", "invite", "respond", "frame_photo"]
const SKETCH_STUDIO_OPS: PackedStringArray = ["inspect", "comment", "revise", "craft"]
const CURATE_SPACE_OPS: PackedStringArray = [
	"curate_exhibit",
	"admire_exhibit",
	"propose_room_layout",
	"advise_renovation",
	"set_cabin_theme",
]

const ISLE_VERB_SCHEMAS: Dictionary = {
	"tend": {
		"role": "hero",
		"target_kinds": ["crop", "flower", "habitat", "gyroid"],
		"ops": ["water", "feed", "clean", "tune"],
		"pitch_semi": [-5, -3, 0, 2, 4, 7],
		"pattern_idx_range": [0, 3],
		"fields": ["pid", "task", "target_kind", "op", "target_uid", "pattern_idx", "pitch_semi", "muted", "room"],
	},
	"share_meal": {
		"role": "hero",
		"ops": ["serve", "eat", "invite"],
		"required": ["op", "room", "slot_or_uid"],
		"fields": ["op", "room", "slot_or_uid", "x2", "z2", "rot", "picnic_pid", "dish_index"],
	},
	"social_cue": {
		"role": "shared",
		"ops": ["show", "invite", "respond", "frame_photo"],
		"required": ["op"],
		"fields": ["op", "ref_uid", "accept", "note", "wall_mount"],
		"role_by_op": {"frame_photo": "hero"},
	},
	"sketch_studio": {
		"role": "shared",
		"ops": ["inspect", "comment", "revise", "craft"],
		"required": ["op", "sketch_id"],
		"fields": ["op", "sketch_id", "expected_rev", "note", "delta"],
		"role_by_op": {"craft": "hero"},
	},
	"curate_space": {
		"role": "shared",
		"ops": ["curate_exhibit", "admire_exhibit", "propose_room_layout", "advise_renovation", "set_cabin_theme"],
		"required": ["op", "payload"],
		"fields": ["op", "payload"],
		"role_by_op": {
			"set_cabin_theme": "manager",
			"advise_renovation": "manager",
			"propose_room_layout": "hero",
			"curate_exhibit": "shared",
			"admire_exhibit": "shared",
		},
	},
}

var vision := preload("res://scripts/isle/agents/isle_agent_vision.gd").new()
var harbor_wake_throttler: IsleHarborWakeThrottlerScript = IsleHarborWakeThrottlerScript.new()
var isle_kernel: Node = null
var _allow_kernel_listen: bool = false
var _place_seq: int = 0
var _fallback_companion_moment: IsleCompanionMomentScript = null


func _process(delta: float) -> void:
	super._process(delta)
	if _is_clover_on_harbor():
		tick_harbor_wake_throttler()


func _is_clover_on_harbor() -> bool:
	if isle_kernel == null:
		return false
	if isle_kernel.has_method("is_on_harbor"):
		return bool(isle_kernel.call("is_on_harbor"))
	var hb: Variant = isle_kernel.get("harbor_excursion")
	return hb != null and bool(hb.get("is_active"))


func _push_harbor_wake_event(ev: Dictionary, priority: String = "high") -> Dictionary:
	var kind := String(ev.get("kind", "harbor_earshot_batch")).strip_edges()
	if kind.is_empty():
		kind = "harbor_earshot_batch"
	var eff_prio := priority if (priority == "high" or priority == "passive") else "high"
	return notify_resident_event("clover", kind, ev, eff_prio)


func _detect_harbor_clover_consumers() -> Dictionary:
	var has_maibot := false
	var has_generic := false
	# Only an ACTIVE non-companion lease counts as has_generic (released/idle TCP/WS sockets never poison!)
	if is_agent_online("clover"):
		var lease: Dictionary = _leases.get("clover", {}) as Dictionary
		if String(lease.get("client_kind", "agent")) == "maibot_companion":
			has_maibot = true
		else:
			has_generic = true
	for cd_v in _clients_by_id.values():
		if not (cd_v is Dictionary):
			continue
		var cd := cd_v as Dictionary
		if not bool(cd.get("authenticated", false)) or String(cd.get("char_id", "")) != "clover":
			continue
		if String(cd.get("client_kind", "agent")) == "maibot_companion":
			has_maibot = true
	if isle_kernel != null and isle_kernel.get("maibot_companion") != null:
		var comp: Variant = isle_kernel.get("maibot_companion")
		if String(comp.get("bound_resident_id")) == "clover" and bool(comp.get("signed_in")) and not String(comp.get("selected_bot_id")).is_empty():
			has_maibot = true
	return {
		"has_maibot": has_maibot,
		"has_generic": has_generic,
	}


func tick_harbor_wake_throttler(now_sec: float = -1.0) -> Array[Dictionary]:
	var consumers := _detect_harbor_clover_consumers()
	if not bool(consumers["has_generic"]):
		if harbor_wake_throttler.has_pending_batch():
			harbor_wake_throttler.clear_pending_batch()
		return []
	var due := harbor_wake_throttler.tick(now_sec)
	for ev in due:
		_push_harbor_wake_event(ev, "high")
	return due


func reset_harbor_session() -> void:
	harbor_wake_throttler.reset()


func notify_harbor_player_typing(now_sec: float = -1.0) -> void:
	harbor_wake_throttler.notify_player_typing(now_sec)


func notify_harbor_player_spoke(text: String, target_fp: String = "", now_sec: float = -1.0) -> int:
	var payload := harbor_wake_throttler.notify_player_spoke(text, target_fp, now_sec)
	_push_harbor_wake_event(payload)
	return int(payload.get("speech_gen", harbor_wake_throttler.get_speech_gen()))


func validate_harbor_agent_speech(expected_gen: int = -1, now_sec: float = -1.0) -> Dictionary:
	return harbor_wake_throttler.validate_agent_speech(expected_gen, now_sec)


func ingest_harbor_earshot_chat(msg: Dictionary, now_sec: float = -1.0) -> void:
	var my_fp := ""
	var my_name := "麦麦"
	var is_blocked := bool(msg.get("blocked", false))
	var from_fp := String(msg.get("from_fp", "")).strip_edges()
	if isle_kernel != null:
		var ob: Variant = isle_kernel.get("onboarding")
		if ob != null and not String(ob.get("player_name")).strip_edges().is_empty():
			my_name = String(ob.get("player_name")).strip_edges()
		var hid: Variant = isle_kernel.get("harbor_identity")
		if hid == null and isle_kernel.get("nook_miles") != null:
			hid = isle_kernel.get("nook_miles").get("harbor_identity")
		if hid != null:
			my_fp = String(hid.get("fp_id")).strip_edges()
			if not is_blocked and not from_fp.is_empty() and hid.has_method("is_blocked"):
				is_blocked = bool(hid.call("is_blocked", from_fp))
	var consumers := _detect_harbor_clover_consumers()
	if not bool(consumers["has_generic"]) and harbor_wake_throttler.has_pending_batch():
		harbor_wake_throttler.clear_pending_batch()
	var res := harbor_wake_throttler.ingest_earshot_chat(
		msg,
		my_fp,
		my_name,
		is_blocked,
		bool(consumers["has_maibot"]),
		bool(consumers["has_generic"]),
		now_sec
	)
	if bool(res.get("maibot_direct", false)) and res.get("event") is Dictionary:
		_push_harbor_wake_event(res["event"] as Dictionary, String(res.get("maibot_priority", "high")))


func get_harbor_heard_lines_for_peer(fp_id: String) -> Array:
	return harbor_wake_throttler.get_heard_lines_for_peer(fp_id)


func get_harbor_acquaintances_summary() -> Array:
	return harbor_wake_throttler.get_acquaintances_summary()


func get_harbor_speech_gen() -> int:
	return harbor_wake_throttler.get_speech_gen()


func _collect_harbor_cafe_seats() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if isle_kernel == null or not isle_kernel.has_method("is_in_harbor_cafe") or not bool(isle_kernel.call("is_in_harbor_cafe")):
		return out
	var ist: Variant = isle_kernel.get("interior_stage")
	var db_v: Variant = isle_kernel.get("db")
	var hp_v: Variant = isle_kernel.get("harbor_peers")
	var my_seat := String(isle_kernel.get("_harbor_active_seat_uid"))
	if ist == null or db_v == null:
		return out
	for it_v in (ist.call("get_room_items") as Array):
		if not (it_v is Dictionary):
			continue
		var it := it_v as Dictionary
		var uid := String(it.get("uid", ""))
		var iid := String(it.get("id", ""))
		if uid.is_empty() or not bool(db_v.call("item_has_tag", iid, "seat")):
			continue
		var fent: Dictionary = ist.call("get_furniture_entry", uid) as Dictionary
		if fent.is_empty():
			continue
		var seen_slots: Dictionary = {}
		for sl_i in range(4):
			var seat_d: Dictionary = isle_kernel.call("_indoor_seat", fent, fent.get("world_pos", Vector3.ZERO), sl_i) as Dictionary
			if seat_d.is_empty():
				continue
			var actual_sl := int(seat_d.get("slot", 0))
			if seen_slots.has(actual_sl):
				continue
			seen_slots[actual_sl] = true
			var wire_suid := "cafe:%s:%d" % [uid, actual_sl]
			var occ := (my_seat == wire_suid) or (hp_v != null and bool(hp_v.call("is_seat_occupied_by_peer", wire_suid)))
			out.append({
				"uid": uid,
				"item_id": iid,
				"slot": actual_sl,
				"seat_uid": wire_suid,
				"occupied": occ,
			})
	return out


func _sit_clover_in_harbor_cafe(target_uid: String = "any") -> Dictionary:
	if isle_kernel == null or not bool(isle_kernel.call("is_in_harbor_cafe")):
		return {"ok": false, "reason": "not_in_cafe"}
	var ist: Variant = isle_kernel.get("interior_stage")
	var db_v: Variant = isle_kernel.get("db")
	if ist == null or db_v == null:
		return {"ok": false, "reason": "not_ready"}
	var want_u := target_uid.strip_edges()
	var pick_uid := ""
	var pick_fent: Dictionary = {}
	var pick_seat: Dictionary = {}
	if not want_u.is_empty() and want_u != "any":
		var fe: Dictionary = ist.call("get_furniture_entry", want_u) as Dictionary
		if fe.is_empty() or not bool(db_v.call("item_has_tag", String(fe.get("id", "")), "seat")):
			return {"ok": false, "reason": "seat_not_found"}
		var fs: Dictionary = isle_kernel.call("_resolve_free_indoor_seat", fe, fe.get("world_pos", Vector3.ZERO)) as Dictionary
		if fs.is_empty():
			return {"ok": false, "reason": "seat_occupied"}
		pick_uid = want_u
		pick_fent = fe
		pick_seat = fs
	else:
		for it_v in (ist.call("get_room_items") as Array):
			if not (it_v is Dictionary):
				continue
			var it := it_v as Dictionary
			var uid := String(it.get("uid", ""))
			var iid := String(it.get("id", ""))
			if uid.is_empty() or not bool(db_v.call("item_has_tag", iid, "seat")):
				continue
			var fe2: Dictionary = ist.call("get_furniture_entry", uid) as Dictionary
			if fe2.is_empty():
				continue
			var fs2: Dictionary = isle_kernel.call("_resolve_free_indoor_seat", fe2, fe2.get("world_pos", Vector3.ZERO)) as Dictionary
			if not fs2.is_empty():
				pick_uid = uid
				pick_fent = fe2
				pick_seat = fs2
				break
	if pick_uid.is_empty() or pick_seat.is_empty():
		return {"ok": false, "reason": "no_free_seat"}
	isle_kernel.call("_handle_indoor_furniture_interact", {
		"uid": pick_uid,
		"sub": "sit",
		"item_id": String(pick_fent.get("id", "")),
		"seat_hint": pick_seat.get("anchor_pos", pick_fent.get("world_pos", Vector3.ZERO)),
	})
	return {
		"ok": true,
		"uid": pick_uid,
		"seat_uid": String(isle_kernel.get("_harbor_active_seat_uid")),
	}


func _exec_harbor_clover_walk(args: Dictionary) -> Dictionary:
	var k := isle_kernel
	if k.has_method("is_in_harbor_cafe") and bool(k.call("is_in_harbor_cafe")):
		k.call("exit_interior")
	var amap: Variant = k.call("_active_outdoor_map")
	var target := Navigation.destination(k, args, _parse_optional_cell_coords(args, amap))
	if not bool(target.get("ok", false)):
		return target
	var cell: Vector2i = target["cell"] as Vector2i
	var wp: Vector3 = amap.call("cell_center_world", cell.x, cell.y) as Vector3
	if k.player_controller != null:
		k.player_controller.walk_to_world_point(wp, false, true, false)
	if k.has_method("_sync_harbor_local_move"):
		k.call("_sync_harbor_local_move", wp, true)
	return {"ok": true, "zone": "outdoors", "destination_cell": [cell.x, cell.y], "state": "running"}


func _exec_harbor_clover_activity(cid: String, verb: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var kind := String(args.get("kind", "")).strip_edges().to_lower()
	var order_mode := String(args.get("order", "")).strip_edges().to_lower()
	var ctx := _extract_req_ctx(args)
	if String(ctx.get("request_id", "")).strip_edges().is_empty() and args.has("request_id") and typeof(args["request_id"]) == TYPE_STRING:
		ctx["request_id"] = String(args["request_id"]).strip_edges()
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var op_name := "cafe_dine_in" if order_mode == "dine_in" else ("cafe_takeout" if order_mode == "takeout" else "agent_harbor_cafe_order")

	# P1-3: Check persisted IsleSession receipt BEFORE mutable state/location guards on transactional cafe orders!
	if verb == "start_activity" and kind == "cafe" and not order_mode.is_empty():
		var prior := _precheck_persisted_receipt(k.session, cid, op_name, ctx, payload)
		if bool(prior.get("found", false)):
			if bool(prior.get("conflict", false)):
				return {"ok": false, "reason": "request_id_conflict"}
			var rep_ord: Dictionary = (prior.get("result", {}) as Dictionary).duplicate(true)
			rep_ord["replayed"] = true
			return {
				"ok": true,
				"kind": "cafe",
				"zone": "cafe" if bool(k.call("is_in_harbor_cafe")) else "outdoors",
				"order": rep_ord,
				"replayed": true,
			}

	var g_chk := _guard_state_for_verb(cid, verb)
	if not bool(g_chk.get("ok", false)):
		return g_chk

	if verb in ["cancel_activity", "finish_activity"]:
		if k.has_method("is_in_harbor_cafe") and bool(k.call("is_in_harbor_cafe")):
			k.call("exit_interior")
		elif bool(k.get("_outdoor_seated")):
			k.call("_stand_up_if_seated", true)
		return {"ok": true, "zone": "outdoors"}
	if kind == "cafe":
		if not order_mode.is_empty() and order_mode not in ["dine_in", "takeout"]:
			return {"ok": false, "reason": "invalid_order_mode"}
		if not bool(k.call("is_in_harbor_cafe")):
			var ent_r: Dictionary = k.call("enter_cafe_shop") as Dictionary
			if not bool(ent_r.get("ok", false)):
				return ent_r
		var out_r: Dictionary = {"ok": true, "kind": "cafe", "zone": "cafe"}
		if not order_mode.is_empty():
			var brew_id := String(args.get("brew_id", "cafe_blend_tide")).strip_edges()
			var cool_c := String(args.get("cool_choice", "hot")).strip_edges()
			var commit_rid := _commit_req_id_for(cid, ctx)
			var ord_r: Dictionary
			if order_mode == "dine_in":
				ord_r = k.call("cafe_order_dine_in_op", brew_id, cool_c, cid, commit_rid, payload, op_name) as Dictionary
			else:
				ord_r = k.call("cafe_order_takeout_op", brew_id, cid, commit_rid, payload, op_name) as Dictionary
			if not bool(ord_r.get("ok", false)):
				return ord_r
			out_r["order"] = ord_r
			if bool(ord_r.get("replayed", false)):
				out_r["replayed"] = true
		var sit_uid := String(args.get("uid", "")).strip_edges()
		if not sit_uid.is_empty():
			var sr := _sit_clover_in_harbor_cafe(sit_uid)
			if not bool(sr.get("ok", false)):
				return sr
			out_r["seat"] = sr
			out_r["seat_uid"] = String(sr.get("seat_uid", ""))
		return out_r
	if kind == "sit":
		if bool(k.call("is_in_harbor_cafe")):
			var sr2 := _sit_clover_in_harbor_cafe(String(args.get("uid", "any")))
			if not bool(sr2.get("ok", false)):
				return sr2
			return {"ok": true, "kind": "sit", "zone": "cafe", "uid": sr2["uid"], "seat_uid": sr2["seat_uid"]}
		return {"ok": false, "reason": "unsupported_harbor_activity"}
	if kind == "stroll":
		if bool(k.call("is_in_harbor_cafe")):
			k.call("exit_interior")
		return {"ok": true, "kind": "stroll", "zone": "outdoors"}
	return {"ok": false, "reason": "unsupported_harbor_activity"}


func _dispatch_harbor_agent_say(text: String, target_fp: String, expected_gen: int, now_sec: float = -1.0) -> Dictionary:
	var clean_txt := sanitize_speech_text(text, 100)
	if clean_txt.is_empty():
		return {"ok": false, "reason": "empty_text"}
	var val_r := validate_harbor_agent_speech(expected_gen, now_sec)
	if not bool(val_r.get("ok", false)):
		return val_r
	var cur_gen := int(val_r.get("speech_gen", harbor_wake_throttler.get_speech_gen()))
	var clean_target := target_fp.strip_edges()
	if isle_kernel != null and isle_kernel.has_method("harbor_agent_say"):
		var kernel_r: Variant = isle_kernel.call("harbor_agent_say", clean_txt, clean_target, cur_gen)
		if kernel_r is Dictionary and not bool((kernel_r as Dictionary).get("ok", true)):
			return (kernel_r as Dictionary).duplicate(true)
	else:
		var act_hb := _find_actor("clover")
		if act_hb != null:
			act_hb.show_dialogue_bubble(clean_txt.left(18), 3.0)
	harbor_wake_throttler.notify_agent_spoke(now_sec)
	return {
		"ok": true,
		"harbor": true,
		"text": clean_txt,
		"target_fp": clean_target,
		"speech_gen": cur_gen,
	}


func _handle_chat_send(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	var meta_v: Variant = params.get("meta", null)
	var meta_d: Dictionary = (meta_v as Dictionary) if (meta_v is Dictionary) else {}
	var wants_harbor := (bound_cid == "clover") and _is_clover_on_harbor() and (
		bool(params.get("harbor", false))
		or String(params.get("channel", "")).strip_edges().to_lower() == "harbor"
		or params.has("speech_gen")
		or params.has("target_fp")
		or bool(meta_d.get("harbor", false))
		or String(meta_d.get("channel", "")).strip_edges().to_lower() == "harbor"
		or meta_d.has("speech_gen")
		or meta_d.has("target_fp")
	)
	if not wants_harbor:
		return super._handle_chat_send(cd, bound_cid, params, now_ms)
	if not params.has("text") or typeof(params["text"]) != TYPE_STRING:
		return _param_error("text", "string")
	if params.has("meta") and params["meta"] != null and not (params["meta"] is Dictionary):
		return _param_error("meta", "object")
	if params.has("target_fp") and params["target_fp"] != null and typeof(params["target_fp"]) != TYPE_STRING:
		return _param_error("target_fp", "string")
	if meta_d.has("target_fp") and meta_d["target_fp"] != null and typeof(meta_d["target_fp"]) != TYPE_STRING:
		return _param_error("target_fp", "string")
	if params.has("speech_gen") and params["speech_gen"] != null and (not _is_int_like(params["speech_gen"]) or int(params["speech_gen"]) < 0):
		return _param_error("speech_gen", "non-negative int")
	if meta_d.has("speech_gen") and meta_d["speech_gen"] != null and (not _is_int_like(meta_d["speech_gen"]) or int(meta_d["speech_gen"]) < 0):
		return _param_error("speech_gen", "non-negative int")
	var lease_chk := _validate_active_lease(cd, bound_cid, params, now_ms, false)
	if not bool(lease_chk.get("ok", false)):
		return lease_chk
	var txt := String(params["text"]).strip_edges()
	if txt.is_empty():
		return {"ok": false, "reason": "empty_message"}
	var raw_tfp: Variant = params.get("target_fp", null)
	if raw_tfp == null:
		raw_tfp = meta_d.get("target_fp", "")
	var target_fp := String(raw_tfp).strip_edges() if raw_tfp is String else ""
	var exp_gen := -1
	if params.has("speech_gen") and params["speech_gen"] != null:
		exp_gen = int(params["speech_gen"])
	elif meta_d.has("speech_gen") and meta_d["speech_gen"] != null:
		exp_gen = int(meta_d["speech_gen"])
	var idem := _check_optional_request_id(bound_cid, "chat.send", params, [txt, meta_d, target_fp, exp_gen])
	if not bool(idem.get("ok", false)):
		return idem["response"]
	var res := _dispatch_harbor_agent_say(txt, target_fp, exp_gen)
	res["char_id"] = bound_cid
	res["replayed"] = false
	if bool(res.get("ok", false)) and bool(idem.get("has_id", false)):
		res["request_id"] = String(idem["req_id"])
		res["epoch"] = int(idem["epoch"])
		_record_receipt(bound_cid, int(idem["epoch"]), String(idem["req_id"]), "chat.send", String(idem["fingerprint"]), res)
	return res


func setup_isle(p_kernel: Node) -> void:
	isle_kernel = p_kernel
	if p_kernel != null:
		world_session = p_kernel.get("session")
		var game_ref: Variant = p_kernel.get("game")
		if game_ref is Control:
			main_ctrl = game_ref as Control
		if game_ref != null:
			var sl: Variant = game_ref.get("scene_loader")
			if sl != null:
				scene_loader = sl


func _sync_private_chat_slot() -> void:
	if isle_kernel != null and isle_kernel.session != null:
		if private_chat.has_method("set_storage_root"):
			var root_dir := "user://isles"
			var ss: Variant = isle_kernel.get("save_store")
			if ss != null:
				var rd := String(ss.get("root_dir")).strip_edges()
				if not rd.is_empty():
					root_dir = rd
			private_chat.call("set_storage_root", root_dir)
		private_chat.set_slot(isle_kernel.session.slot_name)
	else:
		super._sync_private_chat_slot()


func _is_verb_allowed(verb: String) -> bool:
	return (verb in ALLOWED_VERBS) or (verb in ISLE_VERBS)


func start_listening(p_port: int = DEFAULT_PORT) -> bool:
	## P1-05: Refuse implicit auto-listen from ValleyResidentGateway.import_state() when Kernel owns lifecycle!
	if not _allow_kernel_listen:
		return true
	return super.start_listening(p_port)


func start_listening_from_kernel(p_port: int = DEFAULT_PORT) -> bool:
	_allow_kernel_listen = true
	var ok_l := super.start_listening(p_port)
	_allow_kernel_listen = false
	return ok_l


func _validate_action_submit_args(_bound_cid: String, verb: String, args: Dictionary) -> Dictionary:
	if verb in ["water_flower", "water_crop", "shake_tree", "place_partner_cabin"]:
		var tm_pre: Variant = isle_kernel.get("tile_map") if isle_kernel != null else null
		var pc_pre := _parse_optional_cell_coords(args, tm_pre)
		if not bool(pc_pre.get("ok", false)):
			return {"ok": false, "reason": String(pc_pre.get("reason", "invalid_params"))}
	return {"ok": true}


func _is_resident_busy_for_queue(cid_l: String) -> bool:
	if cid_l == "clover" and isle_kernel != null and isle_kernel.get("villagers") != null and bool(isle_kernel.villagers.get("manager_only")):
		if isle_kernel.get("hero_life") != null and isle_kernel.hero_life.busy(isle_kernel):
			return true
		if isle_kernel.get("player_controller") != null and isle_kernel.player_controller.is_moving():
			return true
	return super._is_resident_busy_for_queue(cid_l)


func _extract_req_ctx(args: Dictionary) -> Dictionary:
	var ctx: Variant = args.get("__req_ctx", null)
	if ctx is Dictionary:
		var cd := ctx as Dictionary
		return {"request_id": String(cd.get("request_id", _active_req_id)), "epoch": int(cd.get("epoch", _active_req_epoch))}
	return {"request_id": _active_req_id, "epoch": _active_req_epoch}


static func sanitize_speech_text(raw: String, max_len: int = 60) -> String:
	var out := ""
	var prev_space := true
	for i in range(raw.length()):
		var cp := raw.unicode_at(i)
		if cp == 0x0A or cp == 0x0D or cp == 0x09:
			if not prev_space:
				out += " "
				prev_space = true
			continue
		if cp < 0x20 or cp == 0x7F:
			continue
		if cp == 0x061C or cp == 0x200E or cp == 0x200F or cp == 0xFEFF:
			continue
		if (cp >= 0x202A and cp <= 0x202E) or (cp >= 0x2066 and cp <= 0x2069):
			continue
		if cp == 0x20:
			if not prev_space:
				out += " "
				prev_space = true
			continue
		out += String.chr(cp)
		prev_space = false
		if out.length() >= max_len:
			break
	return out.strip_edges().left(max_len)


func _parse_optional_cell_coords(args: Dictionary, tm: Variant) -> Dictionary:
	var has_x := args.has("cx") and args["cx"] != null
	var has_z := args.has("cz") and args["cz"] != null
	if not has_x and not has_z:
		return {"ok": true, "mode": "auto"}
	if has_x != has_z:
		return {"ok": false, "reason": "invalid_params"}
	var rx: Variant = args["cx"]
	var rz: Variant = args["cz"]
	var cx_i := -1
	var cz_i := -1
	if typeof(rx) == TYPE_INT:
		cx_i = int(rx)
	elif typeof(rx) == TYPE_FLOAT:
		var fx := float(rx)
		if is_nan(fx) or is_inf(fx) or fx != floor(fx):
			return {"ok": false, "reason": "invalid_params"}
		cx_i = int(fx)
	else:
		return {"ok": false, "reason": "invalid_params"}
	if typeof(rz) == TYPE_INT:
		cz_i = int(rz)
	elif typeof(rz) == TYPE_FLOAT:
		var fz := float(rz)
		if is_nan(fz) or is_inf(fz) or fz != floor(fz):
			return {"ok": false, "reason": "invalid_params"}
		cz_i = int(fz)
	else:
		return {"ok": false, "reason": "invalid_params"}
	if tm != null and tm.has_method("in_bounds") and not bool(tm.call("in_bounds", cx_i, cz_i)):
		return {"ok": false, "reason": "out_of_bounds"}
	if cx_i < 0 or cz_i < 0:
		return {"ok": false, "reason": "out_of_bounds"}
	return {"ok": true, "mode": "explicit", "cx": cx_i, "cz": cz_i}


func _commit_req_id_for(cid: String, ctx: Dictionary) -> String:
	var rid := String(ctx.get("request_id", "")).strip_edges()
	if rid.is_empty():
		return ""
	return "gw:%s:%d:%s" % [cid, int(ctx.get("epoch", 1)), rid]


func _record_receipt(cid_l: String, req_epoch: int, req_id: String, method: String, fingerprint: String, result: Dictionary) -> void:
	# Opus §1.5: strip heavy `preview` payload before storing in persisted gateway receipts without deep-cloning it!
	var compact := result.duplicate(false)
	if compact.has("preview"):
		compact.erase("preview")
	super._record_receipt(cid_l, req_epoch, req_id, method, fingerprint, compact)


func _find_actor(cid_l: String) -> ValleyResidentActor:
	if cid_l == "clover" and isle_kernel != null and isle_kernel.villagers != null and isle_kernel.villagers.manager_only:
		return isle_kernel.player_actor
	if isle_kernel != null and isle_kernel.get("world_props") != null:
		var wp: Node = isle_kernel.get("world_props")
		if wp.has_method("get_npc_actor"):
			var a: Variant = wp.call("get_npc_actor", cid_l)
			if a is ValleyResidentActor and is_instance_valid(a):
				return a as ValleyResidentActor
	return super._find_actor(cid_l)


func _snapshot_resident_activity(cid_l: String) -> Dictionary:
	if cid_l == "clover" and isle_kernel != null and isle_kernel.hero_life != null and not isle_kernel.hero_life.plan.is_empty():
		return isle_kernel.hero_life.status().current
	return super._snapshot_resident_activity(cid_l)


func stop_listening() -> void:
	vision.dispose_all()
	super.stop_listening()


func _exit_tree() -> void:
	super._exit_tree()
	_fallback_companion_moment = null
	isle_kernel = null


func reset_for_slot_change(new_slot: String = "") -> void:
	vision.dispose_all()
	harbor_wake_throttler.reset()
	if _fallback_companion_moment != null:
		_fallback_companion_moment.reset_runtime()
	super.reset_for_slot_change(new_slot)


func _drop_lease(cid_l: String, reason: String) -> Dictionary:
	vision.clear(cid_l)
	if cid_l == "clover":
		harbor_wake_throttler.clear_pending_batch()
	var kept := super._drop_lease(cid_l, reason)
	if isle_kernel != null and isle_kernel.villagers != null and isle_kernel.villagers.manager_only and isle_kernel.villagers.get("life") != null:
		_offline_state[cid_l]["journal_cursor"] = isle_kernel.villagers.life.serial
	return kept


func _build_offline_summary(cid_l: String) -> Dictionary:
	var result := super._build_offline_summary(cid_l)
	if isle_kernel == null or isle_kernel.villagers == null or not isle_kernel.villagers.manager_only or isle_kernel.villagers.get("life") == null:
		return result
	var life = isle_kernel.villagers.life
	var since := int(_offline_state.get(cid_l, {}).get("journal_cursor", -1))
	var first: bool = since < 0 or since > life.serial
	var facts := []
	for fact in life.recent(cid_l, 8 if first else life.HISTORY):
		if not first and fact.id <= since:
			break
		facts.push_front({"id": fact.id, "stamp": fact.stamp, "kind": fact.kind, "summary": fact.summary})
	result["isle_recap"] = {"scope": "recent" if first else "since_disconnect", "facts": facts,
		"history_gap": not first and not life.entries.is_empty() and life.entries.front().id > since + 1}
	return result


func _handle_look(cid: String, lease: String, params: Dictionary) -> Dictionary:
	if params.has("try_on"):
		if cid != "clover" or isle_kernel == null or not isle_kernel.villagers.manager_only:
			return {"ok": false, "reason": "wrong_role"}
		if not params.try_on is Dictionary:
			return {"ok": false, "reason": "invalid_params"}
		var stage = isle_kernel.interior_stage
		if stage == null or not stage.is_active or stage.site_id != isle_kernel.Cabin.SITE or stage.room_id != "clothes":
			return {"ok": false, "reason": "wrong_shop_room", "required_room": "clothes"}
		var try_args: Dictionary = params.try_on as Dictionary
		if not (try_args.get("item_id") is String) or not (try_args.get("stock_id") is String):
			return {"ok": false, "reason": "invalid_params"}
		var item_id := String(try_args["item_id"])
		var cabin = isle_kernel.villagers.cabin
		if cabin.stock.get(item_id) != String(try_args["stock_id"]):
			return {"ok": false, "reason": "sold"}
		if Living.Closet.slot_for_garment(item_id).is_empty() or cabin.sales_room(item_id) != "clothes":
			return {"ok": false, "reason": "not_wearable"}
		var cd_chk: Dictionary = vision.check_and_mark_cooldown(cid)
		if not bool(cd_chk.get("ok", false)):
			return cd_chk
		return Living.preview(isle_kernel, try_args)
	return vision.look(isle_kernel, cid, lease, params)


func _handle_journal_personal(bound_cid: String, params: Dictionary) -> Dictionary:
	if params.has("limit") and params["limit"] != null and not _is_int_like(params["limit"]):
		return _param_error("limit", "int")
	if params.has("kind") and params["kind"] != null and typeof(params["kind"]) != TYPE_STRING:
		return _param_error("kind", "string")
	if params.has("min_day") and params["min_day"] != null and not _is_int_like(params["min_day"]):
		return _param_error("min_day", "int")
	if params.has("max_day") and params["max_day"] != null and not _is_int_like(params["max_day"]):
		return _param_error("max_day", "int")
	if isle_kernel == null:
		return {"ok": false, "reason": "session_not_ready"}
	var life: Variant = isle_kernel.get("daily_life")
	if life == null and isle_kernel.get("villagers") != null:
		life = isle_kernel.villagers.get("life")
	if life == null:
		return {"ok": false, "reason": "session_not_ready"}
	var req_lim := int(params.get("limit", 24))
	var max_hist := int(life.get("HISTORY")) if life.get("HISTORY") != null else 160
	var limit := clampi(req_lim, 1, max_hist) if req_lim > 0 else max_hist
	var kind_filter := String(params.get("kind", "")).strip_edges()
	var has_day_filter := (params.has("min_day") and params["min_day"] != null) or (params.has("max_day") and params["max_day"] != null)
	var min_d := int(params.get("min_day", 0))
	var max_d := int(params.get("max_day", 2147483647))
	var all_entries: Array = life.recent(bound_cid, max_hist)
	var filtered: Array[Dictionary] = []
	for ev in all_entries:
		if not (ev is Dictionary):
			continue
		var ed := ev as Dictionary
		if not kind_filter.is_empty() and String(ed.get("kind", "")) != kind_filter:
			continue
		if has_day_filter:
			var ed_day := int(floor(float(ed.get("time", 0)) / 86400.0))
			if ed_day < min_d or ed_day > max_d:
				continue
		filtered.append(ed)
		if filtered.size() >= limit:
			break
	return {
		"ok": true,
		"char_id": bound_cid,
		"count": filtered.size(),
		"entries": filtered,
	}


func _handle_activity(bound_cid: String) -> Dictionary:
	var result := super._handle_activity(bound_cid)
	if bound_cid == "clover" and isle_kernel != null and isle_kernel.villagers.manager_only:
		result["isle_activity"] = isle_kernel.hero_life.status()
	return result


func _handle_observe(bound_cid: String) -> Dictionary:
	var base := super._handle_observe(bound_cid)
	if not bool(base.get("ok", false)) or isle_kernel == null:
		return base
	var cid := bound_cid.strip_edges().to_lower()
	var vil: Variant = isle_kernel.get("villagers")
	var clk: Variant = isle_kernel.get("clock")
	var ugc: Variant = isle_kernel.get("ugc_registry")
	var tour: Variant = isle_kernel.get("mystery_tour")
	var harbor: Variant = isle_kernel.get("harbor_excursion")
	var vis: Variant = isle_kernel.get("visitors")
	var shp: Variant = isle_kernel.get("shop")
	var tlr: Variant = isle_kernel.get("tailor")
	var th: Variant = isle_kernel.get("town_hall")
	var iev: Variant = isle_kernel.get("island_eval")
	var con: Variant = isle_kernel.get("concert")
	var tf_o: Variant = isle_kernel.get("terraforming")
	var fg_o: Variant = isle_kernel.get("flora_genetics")
	var fm_o: Variant = isle_kernel.get("farming")
	var cf_o: Variant = isle_kernel.get("cafe")
	var sev_o: Variant = isle_kernel.get("seasonal_events")
	var aut_o: Variant = isle_kernel.get("autonomy")
	var tm_o: Variant = isle_kernel.get("tile_map")
	var sess_o: Variant = isle_kernel.get("session")
	var dk := int(clk.call("get_current_day_key")) if clk != null else 0
	var hw_dk := int(clk.get("high_water_day_key")) if clk != null else dk
	var dt_o: Dictionary = clk.call("get_datetime") as Dictionary if clk != null else {}
	var hr_o := int(dt_o.get("hour", 10))
	var hemi_o := String(clk.get("hemisphere")) if clk != null else "north"
	var wseed_o := int(sess_o.get("world_seed")) if sess_o != null else 101
	var rb_o := bool(clk.call("is_clock_rolled_back")) if (clk != null and clk.has_method("is_clock_rolled_back")) else false
	var perf_o := int(isle_kernel.get("_live_song_steps_left")) > 0 if isle_kernel != null else false
	var vis_today: Array = vis.call("get_visitors_today", dk, hw_dk, hr_o) as Array if (vis != null and vis.has_method("get_visitors_today")) else []
	if con != null and con.has_method("is_xian_on_plaza") and bool(con.call("is_xian_on_plaza", dk, hw_dk, hr_o, rb_o, perf_o)):
		if not vis_today.has("musician_xian"):
			vis_today.append("musician_xian")
	var active_ev_o: Dictionary = sev_o.call("build_public_observation", clk, isle_kernel.get("db")) as Dictionary if (sev_o != null and sev_o.has_method("build_public_observation")) else {"active": false, "id": ""}
	var ev_host_o := String(active_ev_o.get("host_id", ""))
	if bool(active_ev_o.get("active", false)) and not bool(active_ev_o.get("rolled_back", false)) and not ev_host_o.is_empty() and not (ev_host_o in ["steward_mai", "secretary_kui"]) and not vis_today.has(ev_host_o):
		vis_today.append(ev_host_o)
	var clover_on_harbor: bool = (cid == "clover") and _is_clover_on_harbor()
	var env_dk_o := dk
	var env_dt_o := dt_o
	var winfo_o := IsleWeatherScript.day(wseed_o, dk, hemi_o)
	var local_sec_o: int = int(clk.call("get_local_unix_sec")) if (clk != null and clk.has_method("get_local_unix_sec")) else (dk * 86400 + 43200)
	var is_lake_o: bool = bool(tm_o.call("is_lake")) if (tm_o != null and tm_o.has_method("is_lake")) else false
	var env_sample_o: Dictionary = IsleWeatherScript.sample_at(wseed_o, local_sec_o, hemi_o, is_lake_o)
	var forecast_3d_o: Array[Dictionary] = IsleWeatherScript.forecast_3d(wseed_o, local_sec_o, hemi_o)
	if clover_on_harbor and harbor != null:
		env_dt_o = harbor.call("get_harbor_datetime") as Dictionary
		env_dk_o = int(harbor.call("get_harbor_day_key"))
		env_sample_o = harbor.call("sample_harbor_weather") as Dictionary
		var hb_seed := int(env_sample_o.get("harbor_weather_seed", 20261225))
		var hb_hemi := "north"
		var hb_local_sec := int(harbor.call("get_harbor_local_sec"))
		winfo_o = IsleWeatherScript.day(hb_seed, env_dk_o, hb_hemi)
		forecast_3d_o = IsleWeatherScript.forecast_3d(hb_seed, hb_local_sec, hb_hemi)
	var environment_obs := {
		"day_key": env_dk_o,
		"season": String(env_sample_o.get("season", "")),
		"sky": String(env_sample_o.get("sky", winfo_o.get("sky", "clear"))),
		"weather_id": String(env_sample_o.get("weather_id", "clear_pollen")),
		"is_raining_liquid": bool(env_sample_o.get("is_raining_liquid", false)),
		"is_snowing": bool(env_sample_o.get("is_snowing", false)),
		"rainbow_mix": float(env_sample_o.get("rainbow_mix", 0.0)),
		"phenomenon": String(env_sample_o.get("phenomenon", "")),
		"moon_phase": float(env_sample_o.get("moon_phase", 0.0)),
		"is_full_moon": bool(env_sample_o.get("is_full_moon", false)),
		"moon_phase_name": String(env_sample_o.get("moon_phase_name", "")),
		"tide_level": float(env_sample_o.get("tide_level", 0.0)),
		"is_low_tide": bool(env_sample_o.get("is_low_tide", false)),
		"is_high_tide": bool(env_sample_o.get("is_high_tide", false)),
		"lake_mist_mix": float(env_sample_o.get("lake_mist_mix", 0.0)),
		"forecast_3d": forecast_3d_o,
	}
	var t_open := (tlr != null and int(tlr.get("stage")) >= IsleTailorScript.STAGE_OPEN and IsleTailorScript.is_open_at_hour(hr_o, th))
	var actor_cell_o := Vector2i(56, 48)
	var act_o := _find_actor(cid)
	var cell_tm_o: Variant = (isle_kernel.call("_active_outdoor_map") if isle_kernel.has_method("_active_outdoor_map") else tm_o) if clover_on_harbor else tm_o
	if act_o != null and cell_tm_o != null and cell_tm_o.has_method("world_to_cell"):
		actor_cell_o = cell_tm_o.call("world_to_cell", act_o.position.x, act_o.position.z) as Vector2i
	var cafe_open_o := bool(cf_o != null and bool(cf_o.get("is_open")))
	var cafe_bc: Vector2i = cf_o.get("building_cell") as Vector2i if cafe_open_o else Vector2i(-1, -1)
	var is_mgr_only := (vil != null and bool(vil.get("manager_only")))
	var isle_obs := {
		"day_key": env_dk_o,
		"time": "%02d/%02d %02d:%02d" % [int(env_dt_o.get("month", 1)), int(env_dt_o.get("day", 1)), int(env_dt_o.get("hour", 10)), int(env_dt_o.get("minute", 0))],
		"player_away": bool(tour != null and bool(tour.get("is_active"))) or bool(harbor != null and bool(harbor.get("is_active"))),
		"ugc_remaining_today": int(ugc.call("get_remaining_quota", cid, dk)) if ugc != null else 0,
		"visitors_today": vis_today,
		"starry_night": int(winfo_o.get("meteor", 0)) > 0,
		"environment": environment_obs,
		"unwatered_flowers_count": 0 if clover_on_harbor else (int(fg_o.call("count_unwatered_for_resident", tm_o, cid)) if (fg_o != null and fg_o.has_method("count_unwatered_for_resident")) else 0),
		"unwatered_crops_count": 0 if clover_on_harbor else (int(fm_o.call("count_unwatered_for_resident", tm_o, cid)) if (fm_o != null and fm_o.has_method("count_unwatered_for_resident")) else 0),
		"nearest_unwatered_flora": {} if clover_on_harbor else (fg_o.call("peek_nearest_garden_target", tm_o, actor_cell_o, cid, 24) if (fg_o != null and fg_o.has_method("peek_nearest_garden_target")) else {}),
		"active_event": active_ev_o,
	}
	if ugc != null:
		if ugc.has_method("get_exhibition_snapshot"):
			isle_obs["exhibition"] = ugc.call("get_exhibition_snapshot") as Dictionary
		if ugc.has_method("list_woodcraft_sketches"):
			isle_obs["sketches"] = ugc.call("list_woodcraft_sketches") as Array
	if not is_mgr_only:
		isle_obs["shop_tier"] = int(shp.get("stage")) if shp != null else 0
		isle_obs["tailor_open"] = t_open
		isle_obs["concert_tonight"] = bool(con != null and con.has_method("is_concert_window_open") and bool(con.call("is_concert_window_open", dk, hw_dk, hr_o, rb_o)))
		isle_obs["island_designer_unlocked"] = bool(iev != null and bool(iev.get("island_designer_unlocked")))
		isle_obs["terraforming_unlocked"] = bool(iev != null and bool(iev.get("island_designer_unlocked")))
		isle_obs["terraforming_active"] = bool(tf_o != null and bool(tf_o.get("helmet_on")))
		isle_obs["cafe_open"] = cafe_open_o
		isle_obs["cafe_cell"] = [cafe_bc.x, cafe_bc.y] if (cafe_open_o and cafe_bc.x >= 0) else []
		isle_obs["cafe_cameo_resident_id"] = String(cf_o.call("get_cameo_villager_id", vil, aut_o, wseed_o, dk, hr_o)) if (cf_o != null and cf_o.has_method("get_cameo_villager_id")) else ""
	if vil != null:
		var ros: Dictionary = vil.get("roster") as Dictionary
		if ros.has(cid):
			var vr: Dictionary = ros[cid] as Dictionary
			if vr.has("friendship"):
				isle_obs["friendship"] = int(vr["friendship"])
			else:
				isle_obs["role"] = "manager"
			isle_obs["inventory"] = (vr.get("inventory", []) as Array).duplicate(true)
			isle_obs["ugc_crafted"] = (vr.get("ugc_crafted", []) as Array).duplicate(true)
			isle_obs["favor"] = (vr.get("favor", {}) as Dictionary).duplicate(true)
	if is_mgr_only and cid in ["clover", "starter_uchi"] and vil.get("life") != null and vil.get("cabin") != null and isle_kernel.get("tile_map") != null:
		isle_obs["cabin_pending"] = bool(vil.get("cabin_pending"))
		isle_obs["tent_pending"] = bool(isle_kernel.onboarding.tent_pending) if isle_kernel.get("onboarding") != null else false
		var scene_obs: Dictionary = AgentScene.snapshot(isle_kernel, cid, winfo_o, env_dt_o)
		var cm_o: Variant = _get_companion_moment(isle_kernel)
		var pend_inv_o: Dictionary = {}
		if cm_o != null and cm_o.has_method("get_pending_invite_for_agent"):
			pend_inv_o = (cm_o.call("get_pending_invite_for_agent", cid) as Dictionary).duplicate(true)
			if not pend_inv_o.is_empty():
				if not pend_inv_o.has("ttl"):
					pend_inv_o["ttl"] = int(pend_inv_o.get("ttl_sec", int(IsleCompanionMomentScript.ONLINE_INVITE_TTL_SEC)))
		scene_obs["pending_invite"] = pend_inv_o
		var cabin_scene_o := {
			"active_theme": {},
			"theme_request": {},
			"themes_visited_count": 0,
		}
		if vil != null and vil.get("cabin") != null:
			var cab_o: Variant = vil.get("cabin")
			var act_th_v: Variant = cab_o.get("active_theme")
			if act_th_v is Dictionary:
				cabin_scene_o["active_theme"] = (act_th_v as Dictionary).duplicate(true)
			var req_th_v: Variant = cab_o.get("theme_request")
			if req_th_v is Dictionary:
				cabin_scene_o["theme_request"] = (req_th_v as Dictionary).duplicate(true)
			if cab_o.get("themes_visited_count") != null:
				cabin_scene_o["themes_visited_count"] = int(cab_o.get("themes_visited_count"))
		scene_obs["cabin"] = cabin_scene_o
		var rdrafts_scene_o: Array = []
		if isle_kernel.get("home") != null and isle_kernel.home.get("renovation") != null:
			var ren_scene_o: Variant = isle_kernel.home.get("renovation")
			if ren_scene_o.has_method("list_room_drafts"):
				rdrafts_scene_o = ren_scene_o.call("list_room_drafts") as Array
		scene_obs["room_drafts"] = rdrafts_scene_o
		isle_obs["scene"] = scene_obs
		isle_obs["document"] = vil.document(cid)
		isle_obs["journal"] = vil.life.recent(cid, 32)
		isle_obs["region"] = "lake" if tm_o.is_lake() else "island"
		isle_obs["displays"] = vil.cabin.stock.duplicate()
		isle_obs["inbound"] = vil.cabin.inbound.duplicate()
		isle_obs["catalog"] = vil.cabin.known.duplicate()
		isle_obs["prices"] = {}
		isle_obs["sales_rooms"] = {}
		isle_obs["names"] = {}
		for id in vil.cabin.supply:
			isle_obs.sales_rooms[id] = vil.cabin.sales_room(id)
			isle_obs.names[id] = isle_kernel.db.get_item_name(id)
			isle_obs.prices[id] = int(isle_kernel.db.get_item(id).get("buy_price", 0))
		if cid == "starter_uchi":
			var in_cab := bool(aut_o != null and aut_o.is_partner_in_cabin(cid))
			if in_cab and tm_o != null:
				var p_cell := IsleVillagerAutonomyScript.resolve_cabin_porch_cell(vil, tm_o, isle_kernel.get("tile_nav"), cid)
				if p_cell.x >= 0:
					actor_cell_o = p_cell
			isle_obs["cell"] = [actor_cell_o.x, actor_cell_o.y]
			isle_obs["in_cabin"] = in_cab
			isle_obs["shop"] = vil.cabin.manager_view()
			isle_obs.shop["names"] = isle_obs.names
		if cid == "clover":
			var cell: Vector2i = isle_kernel.get_player_cell()
			isle_obs["cell"] = [cell.x, cell.y]
			isle_obs["moving"] = isle_kernel.player_controller.is_moving()
			isle_obs["role"] = "hero"
			isle_obs["body"] = vil.life.body()
			isle_obs["fishing_spots"] = [] if isle_kernel.hero_life.busy(isle_kernel) else isle_kernel.hero_life.fishing_spots(isle_kernel)
			isle_obs["fishing_state"] = isle_kernel.fishing.cast_state
			isle_obs["name"] = isle_kernel.onboarding.player_name
			isle_obs["wallet"] = isle_kernel.wallet.to_dict()
			if isle_kernel.get("nook_miles") != null:
				isle_obs["life_marks"] = isle_kernel.nook_miles.build_public_observation(isle_kernel.wallet, dk)
			isle_obs["inventory"] = isle_kernel.pockets.slots.duplicate(true)
			isle_obs["ugc_crafted"] = ugc.get_creator_item_ids(cid) if ugc != null else []
			isle_obs["targets"] = [] if isle_kernel.hero_life.busy(isle_kernel) else isle_kernel.hero_life.targets(isle_kernel)
			if isle_kernel.get("diy") != null:
				isle_obs["known_recipes"] = isle_kernel.diy.learned_recipes.duplicate()
				isle_obs["cooking_unlocked"] = bool(isle_kernel.diy.cooking_unlocked)
			if isle_kernel.get("mailbox") != null:
				var mail_list := []
				for lv in isle_kernel.mailbox.letters:
					var ld := lv as Dictionary
					var att_v: Variant = ld.get("attachment", ld.get("attachments", {}))
					var has_att := (att_v is Dictionary and not (att_v as Dictionary).is_empty()) or (att_v is Array and not (att_v as Array).is_empty())
					mail_list.append({
						"id": String(ld.get("id", "")),
						"sender": String(ld.get("sender", "")),
						"title": String(ld.get("title", "")),
						"read": bool(ld.get("read", false)),
						"claimed": bool(ld.get("claimed", false)),
						"has_attachment": has_att,
					})
				isle_obs["mailbox"] = mail_list
		else:
			isle_obs["name"] = isle_kernel.db.get_npc_name(cid)
		if isle_kernel.home != null and isle_kernel.home.renovation != null:
			var ren_obs: Dictionary = isle_kernel.home.renovation.build_observation_summary(isle_kernel.home, isle_kernel.clock)
			ren_obs["footprint_tiers"] = IsleHouseBlueprintScript.FOOTPRINT_TIERS.duplicate(true)
			var sf_ids: Array[String] = []
			for sf in IsleHouseBlueprintScript.STYLE_FAMILIES:
				sf_ids.append(String(sf["id"]))
			ren_obs["style_families"] = sf_ids
			isle_obs["renovation"] = ren_obs
	if clover_on_harbor:
		var hb_status: Dictionary = {}
		if isle_kernel.has_method("get_harbor_status_snapshot"):
			var hb_st_v: Variant = isle_kernel.call("get_harbor_status_snapshot")
			if hb_st_v is Dictionary:
				hb_status = (hb_st_v as Dictionary).duplicate(true)
		var in_harbor_cf := isle_kernel.has_method("is_in_harbor_cafe") and bool(isle_kernel.call("is_in_harbor_cafe"))
		var occ_cf := int(isle_kernel.call("get_harbor_cafe_occupant_count")) if isle_kernel.has_method("get_harbor_cafe_occupant_count") else 0
		var on_stage := isle_kernel.has_method("is_on_harbor_photo_stage") and bool(isle_kernel.call("is_on_harbor_photo_stage"))
		var stg_uid := String(isle_kernel.get("_harbor_active_seat_uid")) if (on_stage and isle_kernel.get("_harbor_active_seat_uid") != null) else ""
		var nye_ev: Dictionary = harbor.call("evaluate_harbor_nye_event") as Dictionary if (harbor != null and harbor.has_method("evaluate_harbor_nye_event")) else {}
		var gp_list: Array = (harbor.get("session_group_photos") as Array).duplicate(true) if (harbor != null and harbor.get("session_group_photos") is Array) else []
		var harbor_obs := {
			"zone": "cafe" if in_harbor_cf else "outdoors",
			"cafe_occupant_count": occ_cf,
			"cafe_door_cell": [56, 54],
			"on_photo_stage": on_stage,
			"stage_seat_uid": stg_uid,
			"nye_event": nye_ev,
			"group_photos": gp_list,
			"landmarks": Navigation.landmarks(isle_kernel),
			"speech_gen": harbor_wake_throttler.get_speech_gen(),
			"earshot_recent": harbor_wake_throttler.get_heard_ring(16),
			"acquaintances": harbor_wake_throttler.get_acquaintances_summary(),
			"status": hb_status,
		}
		if in_harbor_cf:
			harbor_obs["cafe_brews"] = ["cafe_blend_tide", "cafe_oat_latte", "cafe_citrus_brew", "cafe_cane_mocha"]
			harbor_obs["cafe_seats"] = _collect_harbor_cafe_seats()
		isle_obs["harbor"] = harbor_obs
	if is_mgr_only and cid in ["clover", "starter_uchi"] and isle_obs.has("scene") and isle_kernel.get("db") != null:
		var context := preload("res://scripts/isle/agents/isle_maibot_context.gd")
		isle_obs.scene.place = context._describe_location(isle_kernel, cid)
		isle_obs.scene["activity_label"] = context._describe_activity(isle_kernel, cid)
		for slot in isle_obs.get("inventory", []):
			if slot is Dictionary and slot.has("id"):
				isle_obs.names[slot.id] = isle_kernel.db.get_item_name(slot.id)
	isle_obs["companion_permissions"] = get_companion_permissions(cid)
	base["isle"] = isle_obs
	return base


func _precheck_persisted_receipt(sess: Variant, cid: String, op_name: String, ctx: Dictionary, req_args: Dictionary) -> Dictionary:
	## P1-06: Checks persisted IsleSession receipts BEFORE any mutable pre-checks (quota/flower/budget/inventory)
	## so post-reboot retries with identical (request_id, args) ALWAYS replay cleanly with replayed=true!
	var rid := _commit_req_id_for(cid, ctx)
	if rid.is_empty() or sess == null or not sess.has_method("lookup_receipt"):
		return {"found": false}
	return sess.call("lookup_receipt", cid, op_name, rid, req_args) as Dictionary


func _household_verb(cid: String, verb: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	if not k.villagers.manager_only or cid not in ["clover", "starter_uchi"] or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var op := "agent_" + verb
	var prior := _precheck_persisted_receipt(k.session, cid, op, ctx, payload)
	if prior.get("found", false):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	if verb == "preview_renovation":
		if cid != "clover":
			return {"ok": false, "reason": "wrong_role"}
		var bp_in: Dictionary = args.get("blueprint", {}) as Dictionary if args.get("blueprint") is Dictionary else {}
		if bp_in.is_empty():
			bp_in = k.home.get_effective_blueprint()
		var style_fam := String(args.get("style_family", ""))
		var locks_d: Dictionary = args.get("locks", {}) as Dictionary if args.get("locks") is Dictionary else {}
		var proposals: Array[Dictionary] = []
		if not style_fam.is_empty():
			var seed_v := int(args.get("seed", 101))
			var cnt := clampi(int(args.get("count", 3)), 1, 6)
			proposals = IsleHouseBlueprintScript.generate_style_proposals(bp_in, style_fam, seed_v, locks_d, cnt)
			if not proposals.is_empty() and not args.has("blueprint"):
				bp_in = proposals[0]
		var pref_o := Vector2i(-999, -999)
		var po_v: Variant = args.get("preferred_origin", [])
		if po_v is Array and (po_v as Array).size() >= 2:
			pref_o = Vector2i(int((po_v as Array)[0]), int((po_v as Array)[1]))
		var q: Dictionary = k.home.renovation.quote_blueprint(bp_in, k.home, k.tile_map, k.onboarding, k.db, pref_o)
		return {"ok": true, "dry_run": true, "quote": q, "proposals": proposals}
	var aut_h: Variant = k.get("autonomy")
	if aut_h != null and aut_h.has_method("get_owner") and String(aut_h.call("get_owner", cid)) == "player":
		return {"ok": false, "reason": "player_priority_active"}
	if cid == "clover" and not k.hero_life.plan.is_empty():
		var browsing_h: bool = (k.hero_life.activity == "shop" and verb in ["buy_display", "sell_pocket", "wear"]) \
			or (k.hero_life.activity == "decorate" and verb in ["decorate", "wear", "set_light"])
		if not browsing_h and verb not in ["edit_document", "preview_renovation", "propose_renovation"]:
			return {"ok": false, "reason": "activity_in_progress"}
	if verb == "propose_renovation" and (k.mystery_tour.is_active or (k.harbor_excursion != null and k.harbor_excursion.is_active)):
		return {"ok": false, "reason": "player_priority_active"}
	if verb not in ["edit_document", "propose_renovation"]:
		if verb != "talk" and (verb in ["order_display", "arrange_display"]) != (cid == "starter_uchi"):
			return {"ok": false, "reason": "wrong_role"}
		var busy: bool = k.hero_life.busy(k)
		if verb == "contribute_renovation":
			busy = k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake"
		if verb in ["buy_display", "sell_pocket"] and k.interior_stage.is_active and k.interior_stage.site_id == k.Cabin.SITE:
			busy = k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake"
		if verb == "wear" or (verb in ["decorate", "set_light"] and k.interior_stage.is_active and k.interior_stage.site_id == "home:player"):
			busy = k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake"
		if verb == "talk" and (busy or k.player_controller.is_moving()):
			return {"ok": false, "reason": "busy"}
		if verb in ["set_rest", "eat_meal"]:
			var waking: bool = verb == "set_rest" and args.get("mode") == "awake" and k.villagers.life.mode != "awake"
			var allow_harbor_eat: bool = (verb == "eat_meal" and cid == "clover" and _is_clover_on_harbor())
			if allow_harbor_eat:
				var ui_blk_h: bool = k.ui_root == null or (bool(k.ui_root.call("is_autonomy_blocked")) if k.ui_root.has_method("is_autonomy_blocked") else bool(k.ui_root.is_input_blocked()))
				busy = k.onboarding.phase != "active" or ui_blk_h or k.swim_state.is_in_water() or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake"
			else:
				busy = k.hero_life.blocked(k, waking) or k.fishing.cast_state != "idle" or (k.interior_stage.is_active and k.interior_stage.site_id != "home:player")
		var harbor_blocked_here: bool = (k.harbor_excursion != null and k.harbor_excursion.is_active) and not (verb == "eat_meal" and cid == "clover")
		if k.mystery_tour.is_active or harbor_blocked_here or (cid == "clover" and (busy or k.player_controller.is_moving())):
			return {"ok": false, "reason": "player_priority_active"}
		if verb in ["buy_display", "sell_pocket"]:
			var required: String = "main"
			if verb == "buy_display":
				if not args.get("item_id") is String:
					return {"ok": false, "reason": "invalid_params"}
				required = k.villagers.cabin.sales_room(args.item_id)
				if required.is_empty():
					return {"ok": false, "reason": "unknown_item"}
			if not k.interior_stage.is_active or k.interior_stage.site_id != k.Cabin.SITE or k.interior_stage.room_id != required:
				return {"ok": false, "reason": "wrong_shop_room", "required_room": required}
		if verb == "arrange_display" and k.interior_stage.is_active and k.interior_stage.site_id == k.Cabin.SITE:
			return {"ok": false, "reason": "shop_occupied"}
		k._guard_clock_before_economic_op()
		if verb == "set_rest" and k.hero_life.elapsed >= 1.0:
			k.hero_life.advance(k)
	var result: Dictionary = k.session.commit_op(cid, op, func() -> Dictionary:
		match verb:
			"talk":
				return Living.talk(k, cid, args)
			"wear":
				return Living.wear(k, args)
			"set_light":
				return Living.set_light(k, args)
			"decorate":
				return Living.decorate(k, args)
			"edit_document":
				if args.get("text") is String and _is_int_like(args.get("revision")):
					var written: Dictionary = k.villagers.write_document(cid, args.text, int(args.revision))
					if written.ok:
						written.document_revision = written.revision
					return written
			"propose_renovation":
				if cid != "clover":
					return {"ok": false, "reason": "wrong_role"}
				var bp_p: Dictionary = args.get("blueprint", {}) as Dictionary if args.get("blueprint") is Dictionary else {}
				if bp_p.is_empty():
					return {"ok": false, "reason": "missing_blueprint"}
				var draft_id_p := String(args.get("draft_id", ""))
				var title_p := String(args.get("title", "主角改建提案"))
				var note_p := String(args.get("note", ""))
				var pref_p := Vector2i(-999, -999)
				var po_p: Variant = args.get("preferred_origin", [])
				if po_p is Array and (po_p as Array).size() >= 2:
					pref_p = Vector2i(int((po_p as Array)[0]), int((po_p as Array)[1]))
				var saved_d: Dictionary = k.home.renovation.save_draft(
					"clover", draft_id_p, title_p, note_p, bp_p,
					k.home, k.tile_map, k.onboarding, k.db, k.clock, pref_p
				)
				if bool(saved_d.get("ok", false)):
					k.villagers.life.record(k, "renovation_draft", "提交了改建草案「%s」" % title_p, {"draft_id": String((saved_d["draft"] as Dictionary).get("id", ""))}, ["clover"])
				return saved_d
			"contribute_renovation":
				if cid != "clover":
					return {"ok": false, "reason": "wrong_role"}
				if not k.home.renovation.is_preparing():
					return {"ok": false, "reason": "no_preparing_project"}
				var raw_b: Variant = args.get("bells", args.get("coins", args.get("funds", 0)))
				var bells_amt := int(raw_b) if _is_int_like(raw_b) else 0
				var mat_id := String(args.get("item_id", "")).strip_edges()
				var mat_qty := int(args.get("qty", 0)) if _is_int_like(args.get("qty", 0)) else 0
				if bells_amt <= 0 and (mat_id.is_empty() or mat_qty <= 0):
					return {"ok": false, "reason": "invalid_params"}
				var out_c := {"ok": true}
				if bells_amt > 0:
					var bf: Dictionary = k.home.renovation.deposit_funds("clover", bells_amt, k.wallet, k.clock)
					if not bool(bf.get("ok", false)):
						return bf
					out_c["bells_deposited"] = int(bf.get("deposited", 0))
				if not mat_id.is_empty() and mat_qty > 0:
					var mf: Dictionary = k.home.renovation.deposit_materials("clover", mat_id, mat_qty, k.pockets, k.home, k.db, k.clock)
					if not bool(mf.get("ok", false)):
						return mf
					out_c["material_deposited"] = {"item_id": mat_id, "qty": int(mf.get("deposited", 0))}
				k.villagers.life.record(k, "renovation_contribute", "为住宅改建工程投入了筹备物资", out_c, ["clover"])
				return out_c
			"buy_display":
				if args.get("item_id") is String and args.get("stock_id") is String:
					if bool(args.get("to_closet", false)):
						return k.villagers.cabin.buy_wearable_to_closet(k, args.item_id, args.stock_id, int(args.get("dye", 0)), bool(args.get("wear_now", false)))
					return k.villagers.cabin.buy(k, args.item_id, args.stock_id)
			"order_display":
				var qty: Variant = args.get("quantity", 1)
				if args.get("item_id") is String and _is_int_like(qty) and qty >= 1 and qty <= k.Cabin.BOAT_CAPACITY:
					var order: Dictionary = k.villagers.cabin.request_stock(args.item_id, k.clock.high_water_day_key, int(qty))
					if order.ok:
						k.villagers.life.record(k, "order", "采购%s ×%d" % [k.db.get_item_name(args.item_id), qty], {"item_id": args.item_id, "qty": qty}, [cid])
					return order
			"arrange_display":
				if args.get("department") is String and _is_int_like(args.get("slot")) and args.get("stock_id") is String and args.get("expected_uid") is String:
					var arranged: Dictionary = k.villagers.cabin.arrange(args.department, int(args.slot), args.expected_uid, args.stock_id, k.clock.high_water_day_key)
					if arranged.ok:
						k.villagers.cabin.last_rotation = k.clock.high_water_day_key
						k.villagers.life.record(k, "manage", "调整了店内陈列", {"department": args.department, "slot": args.slot, "stock_id": args.stock_id}, [cid])
					return arranged
			"sell_pocket":
				if _is_int_like(args.get("slot")) and args.get("item") is Dictionary:
					return k.Cabin.sell(k, int(args.slot), args.item, true)
			"eat_meal":
				if _is_int_like(args.get("slot")) and args.get("item") is Dictionary:
					return k.villagers.life.eat(k, int(args.slot), args.item, true)
			"set_rest":
				# Advancing needs just before this transaction may have woken the resident.
				if args.get("mode") == "awake" and k.villagers.life.mode == "awake":
					return {"ok": true, "mode": "awake", "unchanged": true}
				if args.get("mode") in ["sleep", "rest", "awake"]:
					return k.villagers.life.change_rest(k, args.mode, k.interior_stage.is_active)
			"cast_line":
				var water := _parse_optional_cell_coords(args, k.tile_map)
				if water.ok and water.get("mode") == "explicit":
					return k.hero_life.cast(k, Vector2i(water.cx, water.cz), false)
			"tend":
				if args.get("pid") is String and args.get("task", "") is String:
					return k.hero_life.work(k, args.pid, false, args.get("task", ""))
		return {"ok": false, "reason": "invalid_params"}
	, _commit_req_id_for(cid, ctx), payload)
	if verb == "cast_line" and not result.get("replayed", false):
		k.hero_life.cast_feedback(k, result)
	if result.ok and not result.get("replayed", false):
		if verb == "talk":
			Living.show_turn(k, result)
		elif verb == "wear":
			k._refresh_player_closet_appearance()
			k.ui_root.refresh_all_views()
		elif verb == "set_light" and result.changed:
			# Change the cached scene and sound only after the home state committed.
			var l_ent: Dictionary = k.interior_stage.get_furniture_entry(String(result.uid))
			k.play_actor_interaction(k.player_actor, "interact_touch", l_ent.get("world_pos", Vector3.ZERO) as Vector3)
			if k.interior_stage.is_furniture_light_on(result.uid) != result.is_on:
				k.interior_stage.apply_furniture_light(result.uid, result.is_on)
			k._play_world_foley("lamp_on" if result.is_on else "lamp_off")
		elif verb == "decorate":
			k.interior_stage.reconcile(false)
			k.play_actor_interaction(k.player_actor, "place_item")
			k._play_world_foley("furniture_pop")
			k.ui_root.refresh_all_views()
		elif verb == "set_rest" and not result.get("unchanged", false):
			if result.mode != "awake" and k.villagers.life.home_rest:
				k.hero_life.resume_after_rest = true
			k.hero_life._show_rest(k)
		elif verb == "eat_meal":
			var meal_iid := String((args.get("item", {}) as Dictionary).get("id", "")) if (args.get("item") is Dictionary) else ""
			k.play_actor_interaction(k.player_actor, "eat_item", Vector3.ZERO, meal_iid, "", "eat")
			k.player_actor.show_pixel_bubble("coffee" if meal_iid == "cafe_takeout_coffee" else "apple", "", 2.6)
			k._sync_player_handheld_prop()
			k.ui_root.refresh_all_views()
		elif verb == "tend":
			k.hero_life.feedback(k, args.pid, result)
		elif verb in ["propose_renovation", "contribute_renovation"]:
			if k.ui_root != null:
				k.ui_root.refresh_all_views()
		elif verb in ["buy_display", "sell_pocket", "arrange_display", "order_display"]:
			var act_cab := _find_actor(cid)
			if act_cab == null and cid == "clover":
				act_cab = k.player_actor
			if verb == "buy_display":
				k.play_actor_interaction(act_cab, "pickup_surface", Vector3.ZERO, String(args.get("item_id", "")), "", "pickup")
			elif verb == "arrange_display":
				k.play_actor_interaction(act_cab, "place_item")
			else:
				k.play_actor_interaction(act_cab, "present_item")
			k.CabinUi.refresh(k)
			k.ui_root.refresh_all_views()
	return result


func _guard_state_for_verb(cid: String, verb: String) -> Dictionary:
	var aut: Variant = isle_kernel.get("autonomy")
	if aut != null and aut.has_method("get_owner") and String(aut.call("get_owner", cid)) == "player":
		return {"ok": false, "reason": "player_priority_active"}
	var route_command := verb in ["start_activity", "cancel_activity", "finish_activity"]
	if cid == "clover" and isle_kernel.villagers.manager_only and not route_command:
		var browsing: bool = (isle_kernel.hero_life.activity == "shop" and verb in ["buy_display", "sell_pocket", "wear", "wear_design", "clear_design", "manage_pocket"]) \
			or (isle_kernel.hero_life.activity == "decorate" and verb in ["decorate", "wear", "wear_design", "clear_design", "set_light", "store_item", "manage_pocket", "craft_diy", "tend", "share_meal"])
		if not isle_kernel.hero_life.plan.is_empty() and not browsing and verb not in ["edit_document", "preview_renovation", "propose_renovation", "create_ugc_item", "social_cue", "sketch_studio", "curate_space"]:
			return {"ok": false, "reason": "activity_in_progress"}
	return {"ok": true}


func _execute_resident_verb(bound_cid: String, verb: String, args: Dictionary) -> Dictionary:
	if isle_kernel == null:
		return super._execute_resident_verb(bound_cid, verb, args)
	var cid := bound_cid.strip_edges().to_lower()
	var aut: Variant = isle_kernel.get("autonomy")
	var tour: Variant = isle_kernel.get("mystery_tour")
	var harbor: Variant = isle_kernel.get("harbor_excursion")
	var player_away: bool = (tour != null and bool(tour.get("is_active"))) or (harbor != null and bool(harbor.get("is_active")))
	var route_command := verb in ["start_activity", "cancel_activity", "finish_activity"]
	var hero_direct_verbs := [
		"talk", "wear", "decorate", "set_light", "edit_document",
		"preview_renovation", "propose_renovation", "contribute_renovation",
		"place_partner_cabin", "wear_design", "clear_design", "craft_diy",
		"store_item", "manage_pocket", "claim_mail", "create_ugc_item", "post_letter",
		"buy_display", "sell_pocket", "order_display", "arrange_display",
		"tend", "share_meal", "social_cue", "sketch_studio", "curate_space",
		"eat_meal", "set_rest", "cast_line",
	]
	# Transactional verbs check persisted receipts inside their handlers BEFORE mutable state guards.
	var self_guarded_verbs := [
		"start_activity",
		"talk", "wear", "decorate", "set_light", "edit_document", "preview_renovation",
		"propose_renovation", "contribute_renovation", "buy_display", "sell_pocket",
		"order_display", "arrange_display", "tend", "share_meal", "social_cue",
		"sketch_studio", "curate_space", "eat_meal", "set_rest", "cast_line",
		"place_partner_cabin", "wear_design", "clear_design", "craft_diy", "store_item",
		"manage_pocket", "claim_mail", "create_ugc_item", "gift_player", "offer_item",
		"fish", "water_flower", "water_crop", "shake_tree", "donate_project",
		"place_item", "celebrate_event", "post_letter",
	]
	if verb not in self_guarded_verbs:
		var g_chk := _guard_state_for_verb(cid, verb)
		if not bool(g_chk.get("ok", false)):
			return g_chk
	if cid == "clover" and isle_kernel.villagers.manager_only and not route_command and verb not in hero_direct_verbs:
		var clover_on_harbor_act := _is_clover_on_harbor()
		var allow_harbor_leisure := clover_on_harbor_act and (verb in ["say", "react", "emote", "walk", "move_to"])
		if not allow_harbor_leisure and (isle_kernel.hero_life.busy(isle_kernel) or isle_kernel.player_controller.is_moving()):
			return {"ok": false, "reason": "player_priority_active"}
		if verb in ["walk", "move_to"]:
			if clover_on_harbor_act:
				return _exec_harbor_clover_walk(args)
			var target := Navigation.destination(isle_kernel, args, _parse_optional_cell_coords(args, isle_kernel.tile_map))
			if not target.ok:
				return target
			return isle_kernel.hero_life.walk_to(isle_kernel, target)
		if verb not in ["say", "react", "emote"]:
			return {"ok": false, "reason": "unsupported_hero_action"}

	match verb:
		"start_activity", "cancel_activity", "finish_activity":
			if cid != "clover":
				return {"ok": false, "reason": "wrong_role"}
			if _is_clover_on_harbor():
				return _exec_harbor_clover_activity(cid, verb, args)
			if verb == "start_activity":
				var g_sa := _guard_state_for_verb(cid, verb)
				if not bool(g_sa.get("ok", false)):
					return g_sa
			return isle_kernel.hero_life.direct(isle_kernel, verb, args)
		"talk", "wear", "decorate", "set_light", "edit_document", "preview_renovation", "propose_renovation", "contribute_renovation", "buy_display", "sell_pocket", "order_display", "arrange_display", "eat_meal", "set_rest", "cast_line":
			return _household_verb(cid, verb, args)
		"tend":
			return _exec_tend(cid, args)
		"share_meal":
			return _exec_share_meal(cid, args)
		"social_cue":
			return _exec_social_cue(cid, args)
		"sketch_studio":
			return _exec_sketch_studio(cid, args)
		"curate_space":
			return _exec_curate_space(cid, args)
		"place_partner_cabin":
			return _exec_place_partner_cabin(cid, args)
		"wear_design", "clear_design":
			return _exec_design_wear(cid, verb, args)
		"craft_diy":
			return _exec_craft_diy(cid, args)
		"store_item":
			return _exec_store_item(cid, args)
		"manage_pocket":
			return _exec_manage_pocket(cid, args)
		"claim_mail":
			return _exec_claim_mail(cid, args)
		"create_ugc_item":
			return _exec_create_ugc_item(cid, args)
		"gift_player":
			return _exec_gift_player(cid, args, player_away)
		"react", "emote":
			var emo := String(args.get("reaction", args.get("emote", "sparkle"))).strip_edges().to_lower()
			var act := _find_actor(cid)
			if act != null:
				act.show_pixel_bubble(emo if not emo.is_empty() else "sparkle", "", 2.4)
				act.trigger_greet_hop()
			if cid == "clover" and _is_clover_on_harbor() and isle_kernel.get("harbor_net") != null:
				isle_kernel.get("harbor_net").call("send_state", {"reaction": emo if not emo.is_empty() else "sparkle"})
			return {"ok": true, "emote": emo}
		"say":
			if args.has("text") and args["text"] != null and typeof(args["text"]) != TYPE_STRING:
				return {"ok": false, "reason": "invalid_params"}
			if args.has("target_fp") and args["target_fp"] != null and typeof(args["target_fp"]) != TYPE_STRING:
				return {"ok": false, "reason": "invalid_params"}
			if args.has("speech_gen") and args["speech_gen"] != null and (not _is_int_like(args["speech_gen"]) or int(args["speech_gen"]) < 0):
				return {"ok": false, "reason": "invalid_params"}
			if cid == "clover" and _is_clover_on_harbor():
				var exp_gen_s := int(args["speech_gen"]) if (args.has("speech_gen") and args["speech_gen"] != null) else -1
				var target_fp_s := String(args.get("target_fp", "")).strip_edges()
				return _dispatch_harbor_agent_say(String(args.get("text", "")), target_fp_s, exp_gen_s)
			var txt := sanitize_speech_text(String(args.get("text", "")), 60)
			if txt.is_empty():
				return {"ok": false, "reason": "empty_text"}
			var act := _find_actor(cid)
			if act != null:
				act.show_dialogue_bubble(txt.left(18), 3.0)
			return {"ok": true, "text": txt}
		"walk", "move_to":
			var rx_w: Variant = args.get("cx", args.get("x", null))
			var rz_w: Variant = args.get("cz", args.get("z", null))
			if not _is_int_like(rx_w) or not _is_int_like(rz_w):
				return {"ok": false, "reason": "invalid_target_cell"}
			var tx := int(rx_w)
			var tz := int(rz_w)
			var tm: Variant = isle_kernel.get("tile_map")
			var nav_m: Variant = isle_kernel.get("tile_nav")
			var walkable_ok: bool = (tm != null and bool(tm.call("in_bounds", tx, tz)) and (bool(nav_m.call("is_walkable", tx, tz)) if nav_m != null else bool(tm.call("get_walkable_land", tx, tz))))
			if walkable_ok:
				var in_cab_w: bool = (aut != null and aut.has_method("is_partner_in_cabin") and bool(aut.call("is_partner_in_cabin", cid)))
				var act := _find_actor(cid)
				if act == null:
					return {"ok": false, "reason": "resident_not_in_scene"}
				if nav_m != null:
					var start_c: Vector2i = tm.call("world_to_cell", act.position.x, act.position.z) as Vector2i
					if in_cab_w:
						var porch_c := IsleVillagerAutonomyScript.resolve_cabin_porch_cell(isle_kernel.get("villagers"), tm, nav_m, cid)
						if porch_c.x >= 0:
							start_c = porch_c
					if bool(nav_m.call("is_walkable", start_c.x, start_c.y)):
						var p_chk: Dictionary = nav_m.call("find_path_cells", start_c, Vector2i(tx, tz)) as Dictionary
						if not bool(p_chk.get("ok", false)):
							return {"ok": false, "reason": "unreachable", "cell": [tx, tz]}
				if in_cab_w:
					aut.call("emerge_partner_from_cabin", cid, isle_kernel.get("world_props"), 45.0)
				var wp: Vector3 = tm.call("cell_center_world", tx, tz) as Vector3
				act.current_anchor_pos = wp
				act.position = wp
				return {"ok": true, "cell": [tx, tz]}
			return {"ok": false, "reason": "invalid_target_cell"}
		"fish":
			var vil_f: Variant = isle_kernel.get("villagers")
			var sess_f: Variant = isle_kernel.get("session")
			var db_f: Variant = isle_kernel.get("db")
			var clk_f: Variant = isle_kernel.get("clock")
			var ctx_f := _extract_req_ctx(args)
			var req_f := {"verb": "fish"}
			var hit_f := _precheck_persisted_receipt(sess_f, cid, "agent_fish", ctx_f, req_f)
			if bool(hit_f.get("found", false)):
				if bool(hit_f.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_f["result"] as Dictionary
			var g_f := _guard_state_for_verb(cid, "fish")
			if not bool(g_f.get("ok", false)):
				return g_f
			if vil_f == null or sess_f == null or not (vil_f.get("roster") as Dictionary).has(cid):
				return {"ok": false, "reason": "not_resident"}
			var act := _find_actor(cid)
			var dk_f := int(clk_f.call("get_current_day_key")) if clk_f != null else 0
			var fish_pool: Array = db_f.get("fish") as Array if db_f != null else []
			var caught_id := "fish_crucian_carp"
			if isle_kernel.tile_map != null and isle_kernel.tile_map.is_lake():
				fish_pool = fish_pool.filter(func(f): return f.get("habitat") in ["pond", "river", "clifftop"])
			if not fish_pool.is_empty():
				var idx_f := posmod(cid.hash() + dk_f * 13 + int(sess_f.get("world_revision")), fish_pool.size())
				caught_id = String((fish_pool[idx_f] as Dictionary).get("id", "fish_crucian_carp"))
			var f_res: Dictionary = sess_f.call("commit_op", cid, "agent_fish", func() -> Dictionary:
				var add_r: Dictionary = vil_f.call("add_item_to_villager_inventory", cid, caught_id, false) as Dictionary
				if not bool(add_r.get("ok", false)):
					return add_r
				add_r["caught_id"] = caught_id
				if bool(vil_f.get("manager_only")):
					vil_f.life.record(isle_kernel, "fish", "钓到了" + String(db_f.call("get_item_name", caught_id)), {"item_id": caught_id}, [cid])
				return add_r
			, _commit_req_id_for(cid, ctx_f), req_f) as Dictionary
			if bool(f_res.get("ok", false)) and not bool(f_res.get("replayed", false)) and act != null:
				act.show_pixel_bubble("fish", "", 2.4)
			return f_res
		"water_flower":
			var vil_w: Variant = isle_kernel.get("villagers")
			var tm_w: Variant = isle_kernel.get("tile_map")
			var fg_w: Variant = isle_kernel.get("flora_genetics")
			var sess_w: Variant = isle_kernel.get("session")
			var ctx_w := _extract_req_ctx(args)
			var coord_w := _parse_optional_cell_coords(args, tm_w)
			if not bool(coord_w.get("ok", false)):
				return {"ok": false, "reason": String(coord_w.get("reason", "invalid_params"))}
			var req_w := {"verb": "water_flower"}
			var explicit_w := String(coord_w.get("mode", "auto")) == "explicit"
			var opt_cx := int(coord_w.get("cx", -1))
			var opt_cz := int(coord_w.get("cz", -1))
			if explicit_w:
				req_w["cx"] = opt_cx
				req_w["cz"] = opt_cz
			var hit_w := _precheck_persisted_receipt(sess_w, cid, "agent_water_flower", ctx_w, req_w)
			if bool(hit_w.get("found", false)):
				if bool(hit_w.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_w["result"] as Dictionary
			var g_w := _guard_state_for_verb(cid, "water_flower")
			if not bool(g_w.get("ok", false)):
				return g_w
			if vil_w == null or tm_w == null or sess_w == null or not (vil_w.get("roster") as Dictionary).has(cid):
				return {"ok": false, "reason": "not_resident"}
			if bool(tm_w.get("write_fence")):
				return {"ok": false, "reason": "map_write_fenced"}
			var target_fpid := ""
			var target_fcell := Vector2i(-1, -1)
			var pls_w: Dictionary = tm_w.get("placements") as Dictionary
			if explicit_w:
				var gp_opt: Dictionary = tm_w.call("get_ground_placement_at", opt_cx, opt_cz) as Dictionary
				if gp_opt.is_empty() or String(gp_opt.get("kind", "")) != "flower":
					return {"ok": false, "reason": "target_changed"}
				var gp_opt_md: Dictionary = (gp_opt.get("meta", {}) as Dictionary) if (gp_opt.get("meta") is Dictionary) else {}
				if String(gp_opt.get("item_id", "")) == "flower_lily_of_valley" or bool(gp_opt_md.get("sterile", false)):
					return {"ok": false, "reason": "target_changed"}
				target_fpid = String(gp_opt.get("id", ""))
				target_fcell = Vector2i(opt_cx, opt_cz)
			else:
				var pkeys_w := pls_w.keys()
				pkeys_w.sort()
				for pk in pkeys_w:
					var pd := pls_w[pk] as Dictionary
					if String(pd.get("kind", "")) == "flower":
						var fmeta: Dictionary = pd.get("meta", {}) as Dictionary
						if String(pd.get("item_id", "")) == "flower_lily_of_valley" or bool(fmeta.get("sterile", false)):
							continue
						var ws_arr: Array = fmeta.get("waterers", []) as Array if (fmeta.get("waterers") is Array) else []
						if not bool(fmeta.get("watered_today", false)) or (not ws_arr.has(cid) and ws_arr.size() < 5):
							target_fpid = String(pk)
							target_fcell = Vector2i(int(pd.get("cx", -1)), int(pd.get("cz", -1)))
							break
			if target_fpid.is_empty():
				return {"ok": false, "reason": "no_unwatered_flower"}
			var w_res: Dictionary = sess_w.call("commit_op", cid, "agent_water_flower", func() -> Dictionary:
				if fg_w != null and fg_w.has_method("water_flower_area") and target_fcell.x >= 0:
					var fwr: Dictionary = fg_w.call("water_flower_area", target_fcell, tm_w, false, cid) as Dictionary
					if not bool(fwr.get("ok", false)):
						return fwr
					return {"ok": true, "activity": "water_flower", "flower_pid": target_fpid, "cell": [target_fcell.x, target_fcell.y], "visitor_added": int(fwr.get("visitor_added", 0))}
				var fcopy: Dictionary = (pls_w[target_fpid] as Dictionary).duplicate(true)
				var fm: Dictionary = (fcopy.get("meta", {}) as Dictionary).duplicate(true)
				fm["watered_today"] = true
				fcopy["meta"] = fm
				fcopy.erase("watered")
				if not bool(tm_w.call("update_placement", target_fpid, fcopy)):
					return {"ok": false, "reason": "map_write_fenced"}
				return {"ok": true, "activity": "water_flower", "flower_pid": target_fpid}
			, _commit_req_id_for(cid, ctx_w), req_w) as Dictionary
			if bool(w_res.get("ok", false)) and not bool(w_res.get("replayed", false)):
				if bool(vil_w.get("manager_only")):
					vil_w.life.record(isle_kernel, "water_flower", "给花朵浇了水", {"cell": [target_fcell.x, target_fcell.y]}, [cid])
				var act := _find_actor(cid)
				if act != null: act.show_pixel_bubble("water", "", 2.4)
			return w_res
		"water_crop":
			var vil_wc: Variant = isle_kernel.get("villagers")
			var tm_wc: Variant = isle_kernel.get("tile_map")
			var fm_wc: Variant = isle_kernel.get("farming")
			var sess_wc: Variant = isle_kernel.get("session")
			var ctx_wc := _extract_req_ctx(args)
			var coord_wc := _parse_optional_cell_coords(args, tm_wc)
			if not bool(coord_wc.get("ok", false)):
				return {"ok": false, "reason": String(coord_wc.get("reason", "invalid_params"))}
			var req_wc := {"verb": "water_crop"}
			var explicit_wc := String(coord_wc.get("mode", "auto")) == "explicit"
			var opt_ccx := int(coord_wc.get("cx", -1))
			var opt_ccz := int(coord_wc.get("cz", -1))
			if explicit_wc:
				req_wc["cx"] = opt_ccx
				req_wc["cz"] = opt_ccz
			var hit_wc := _precheck_persisted_receipt(sess_wc, cid, "agent_water_crop", ctx_wc, req_wc)
			if bool(hit_wc.get("found", false)):
				if bool(hit_wc.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_wc["result"] as Dictionary
			var g_wc := _guard_state_for_verb(cid, "water_crop")
			if not bool(g_wc.get("ok", false)):
				return g_wc
			if vil_wc == null or tm_wc == null or sess_wc == null or fm_wc == null or not (vil_wc.get("roster") as Dictionary).has(cid):
				return {"ok": false, "reason": "not_resident"}
			if bool(tm_wc.get("write_fence")):
				return {"ok": false, "reason": "map_write_fenced"}
			var target_cpid := ""
			var target_ccell := Vector2i(-1, -1)
			var pls_wc: Dictionary = tm_wc.get("placements") as Dictionary
			if explicit_wc:
				var gp_c: Dictionary = tm_wc.call("get_ground_placement_at", opt_ccx, opt_ccz) as Dictionary
				if gp_c.is_empty() or String(gp_c.get("kind", "")) != "crop":
					return {"ok": false, "reason": "target_changed"}
				target_cpid = String(gp_c.get("id", ""))
				target_ccell = Vector2i(opt_ccx, opt_ccz)
			else:
				var pkeys_wc := pls_wc.keys()
				pkeys_wc.sort()
				for pk in pkeys_wc:
					var pd := pls_wc[pk] as Dictionary
					if String(pd.get("kind", "")) == "crop":
						var cmeta: Dictionary = pd.get("meta", {}) as Dictionary
						if int(cmeta.get("stage", 0)) < 3 and not bool(cmeta.get("watered_today", false)):
							target_cpid = String(pk)
							target_ccell = Vector2i(int(pd.get("cx", -1)), int(pd.get("cz", -1)))
							break
			if target_cpid.is_empty():
				return {"ok": false, "reason": "no_unwatered_crop"}
			var wc_res: Dictionary = sess_wc.call("commit_op", cid, "agent_water_crop", func() -> Dictionary:
				var cwr: Dictionary = fm_wc.call("water_crop_area", target_ccell, tm_wc, false, cid) as Dictionary
				if not bool(cwr.get("ok", false)):
					return cwr
				return {"ok": true, "activity": "water_crop", "crop_pid": target_cpid, "cell": [target_ccell.x, target_ccell.y]}
			, _commit_req_id_for(cid, ctx_wc), req_wc) as Dictionary
			if bool(wc_res.get("ok", false)) and not bool(wc_res.get("replayed", false)):
				if bool(vil_wc.get("manager_only")):
					vil_wc.life.record(isle_kernel, "water_crop", "照料并浇灌了菜地", {"cell": [target_ccell.x, target_ccell.y]}, [cid])
				var act_c := _find_actor(cid)
				if act_c != null: act_c.show_pixel_bubble("water", "", 2.4)
			return wc_res
		"shake_tree":
			var vil_t: Variant = isle_kernel.get("villagers")
			var tm_t: Variant = isle_kernel.get("tile_map")
			var tr_t: Variant = isle_kernel.get("trees")
			var sess_t: Variant = isle_kernel.get("session")
			var ctx_t := _extract_req_ctx(args)
			var coord_t := _parse_optional_cell_coords(args, tm_t)
			if not bool(coord_t.get("ok", false)):
				return {"ok": false, "reason": String(coord_t.get("reason", "invalid_params"))}
			var req_t := {"verb": "shake_tree"}
			if String(coord_t.get("mode", "auto")) == "explicit":
				req_t["cx"] = int(coord_t["cx"])
				req_t["cz"] = int(coord_t["cz"])
			var hit_t := _precheck_persisted_receipt(sess_t, cid, "agent_shake_tree", ctx_t, req_t)
			if bool(hit_t.get("found", false)):
				if bool(hit_t.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_t["result"] as Dictionary
			var g_t := _guard_state_for_verb(cid, "shake_tree")
			if not bool(g_t.get("ok", false)):
				return g_t
			if vil_t == null or tm_t == null or sess_t == null or not (vil_t.get("roster") as Dictionary).has(cid):
				return {"ok": false, "reason": "not_resident"}
			var act_t := _find_actor(cid)
			var my_cell_t := Vector2i(56, 48)
			if act_t != null:
				my_cell_t = tm_t.call("world_to_cell", act_t.position.x, act_t.position.z) as Vector2i
			var target_tpid := ""
			var pls_t: Dictionary = tm_t.get("placements") as Dictionary
			if String(coord_t.get("mode", "auto")) == "explicit":
				var tp_ex: Dictionary = tm_t.call("get_placement_at", int(coord_t["cx"]), int(coord_t["cz"])) as Dictionary
				if tp_ex.is_empty() or String(tp_ex.get("kind", "")) not in ["hardwood_tree", "cedar_tree", "fruit_tree"]:
					return {"ok": false, "reason": "no_tree"}
				target_tpid = String(tp_ex.get("id", ""))
			else:
				var best_d2 := 1 << 30
				var any_tree_found := false
				var pkeys_t := pls_t.keys()
				pkeys_t.sort()
				for pk in pkeys_t:
					var pd := pls_t[pk] as Dictionary
					if String(pd.get("kind", "")) in ["hardwood_tree", "cedar_tree", "fruit_tree"]:
						any_tree_found = true
						var pid_s := String(pk)
						if tr_t != null and tr_t.has_method("can_shake_tree") and not bool(tr_t.call("can_shake_tree", pid_s)):
							continue
						var dx_t := int(pd.get("cx", 0)) - my_cell_t.x
						var dz_t := int(pd.get("cz", 0)) - my_cell_t.y
						var d2_t := dx_t * dx_t + dz_t * dz_t
						if d2_t < best_d2:
							best_d2 = d2_t
							target_tpid = pid_s
				if target_tpid.is_empty():
					return {"ok": false, "reason": "tree_shake_exhausted" if any_tree_found else "no_tree"}
			if tr_t != null and tr_t.has_method("can_shake_tree") and not bool(tr_t.call("can_shake_tree", target_tpid)):
				return {"ok": false, "reason": "tree_shake_exhausted", "tree_pid": target_tpid}
			var t_res: Dictionary = sess_t.call("commit_op", cid, "agent_shake_tree", func() -> Dictionary:
				var add_t: Dictionary = vil_t.call("add_item_to_villager_inventory", cid, "tree_branch", false) as Dictionary
				if not bool(add_t.get("ok", false)):
					return add_t
				if tr_t != null and tr_t.has_method("_record_tree_shake"):
					add_t["shakes"] = int(tr_t.call("_record_tree_shake", target_tpid))
					add_t["remaining_shakes"] = int(tr_t.call("remaining_tree_shakes", target_tpid))
				add_t["tree_pid"] = target_tpid
				if bool(vil_t.get("manager_only")):
					vil_t.life.record(isle_kernel, "harvest", "摇树拾起了树枝", {"tree_pid": target_tpid, "item_id": "tree_branch"}, [cid])
				return add_t
			, _commit_req_id_for(cid, ctx_t), req_t) as Dictionary
			if bool(t_res.get("ok", false)) and not bool(t_res.get("replayed", false)):
				var t_pl: Dictionary = pls_t.get(target_tpid, {}) as Dictionary
				var t_wp: Vector3 = tm_t.call("cell_center_world", int(t_pl.get("cx", my_cell_t.x)), int(t_pl.get("cz", my_cell_t.y))) as Vector3
				var wp_t: Variant = isle_kernel.get("world_props")
				if wp_t != null and wp_t.has_method("play_tree_shake"):
					wp_t.call("play_tree_shake", target_tpid)
				if act_t != null:
					isle_kernel.play_actor_interaction(act_t, "shake_tree", t_wp)
					act_t.play_item_transfer_arc("tree_branch", t_wp + Vector3(0.0, 1.8, 0.0), act_t.current_anchor_pos, "pickup", {"db": isle_kernel.get("db"), "catalog": wp_t.get("catalog") if wp_t != null else null, "delay": 0.22})
					act_t.show_pixel_bubble("leaf", "", 2.2)
			return t_res
		"donate_project":
			var con: Variant = isle_kernel.get("construction")
			var vil_d: Variant = isle_kernel.get("villagers")
			var clk_d: Variant = isle_kernel.get("clock")
			var raw_bells: Variant = args.get("bells", args.get("coins", args.get("funds", 0)))
			if not _is_int_like(raw_bells) or int(raw_bells) <= 0:
				return {"ok": false, "reason": "invalid_amount"}
			var amt := int(raw_bells)
			var sess: Variant = isle_kernel.get("session")
			var ctx_d := _extract_req_ctx(args)
			var req_d := {"verb": "donate_project", "bells": amt}
			var hit_d := _precheck_persisted_receipt(sess, cid, "agent_donate_project", ctx_d, req_d)
			if bool(hit_d.get("found", false)):
				if bool(hit_d.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_d["result"] as Dictionary
			var g_d := _guard_state_for_verb(cid, "donate_project")
			if not bool(g_d.get("ok", false)):
				return g_d
			var proj: Dictionary = con.get("active_project") as Dictionary if con != null else {}
			if proj.is_empty():
				return {"ok": false, "reason": "no_active_project"}
			if amt > 2000:
				return {"ok": false, "reason": "exceeds_villager_daily_budget"}
			var dk_d := int(clk_d.call("get_current_day_key")) if clk_d != null else 0
			var c_res: Dictionary = sess.call("commit_op", cid, "agent_donate_project", func() -> Dictionary:
				var cur_p: Dictionary = (con.get("active_project") as Dictionary).duplicate(true)
				if cur_p.is_empty():
					return {"ok": false, "reason": "no_active_project"}
				var cost := int(cur_p.get("cost", 98000))
				var don := int(cur_p.get("donated", 0))
				if don >= cost:
					return {"ok": false, "reason": "already_funded"}
				var add_v := mini(amt, cost - don)
				if vil_d == null:
					return {"ok": false, "reason": "villagers_unavailable"}
				var b_res: Dictionary = vil_d.call("spend_villager_daily_budget", cid, dk_d, add_v) as Dictionary
				if not bool(b_res.get("ok", false)):
					return b_res
				cur_p["donated"] = don + add_v
				con.set("active_project", cur_p)
				return {"ok": true, "donated_added": add_v, "donated_total": int(cur_p["donated"]), "cost": cost, "budget_remaining": int(b_res.get("remaining", 0))}
			, _commit_req_id_for(cid, ctx_d), req_d) as Dictionary
			return c_res
		"place_item":
			return _exec_place_item(cid, args)
		"celebrate_event":
			var sev_c: Variant = isle_kernel.get("seasonal_events")
			var clk_c: Variant = isle_kernel.get("clock")
			var sess_c: Variant = isle_kernel.get("session")
			if sess_c == null:
				return {"ok": false, "reason": "session_unavailable"}
			var style_c := String(args.get("style", "cheer")).strip_edges().to_lower()
			if not (style_c in ["cheer", "sparkler", "toast", "clap", "dance"]):
				style_c = "cheer"
			var ctx_ce := _extract_req_ctx(args)
			# Receipt hash uses strictly client-supplied inputs so post-event idempotent replay never false-conflicts!
			var req_ce := {"verb": "celebrate_event", "style": style_c}
			var hit_ce := _precheck_persisted_receipt(sess_c, cid, "agent_celebrate_event", ctx_ce, req_ce)
			if bool(hit_ce.get("found", false)):
				if bool(hit_ce.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_ce["result"] as Dictionary
			var g_ce := _guard_state_for_verb(cid, "celebrate_event")
			if not bool(g_ce.get("ok", false)):
				return g_ce
			var ev_c: Dictionary = sev_c.call("build_public_observation", clk_c, isle_kernel.get("db")) as Dictionary if (sev_c != null and sev_c.has_method("build_public_observation")) else {"active": false, "id": "", "rolled_back": false}
			if bool(ev_c.get("rolled_back", false)):
				return {"ok": false, "reason": "clock_rolled_back"}
			var ev_id_c := String(ev_c.get("id", ""))
			if not bool(ev_c.get("active", false)) or ev_id_c.is_empty():
				return {"ok": false, "reason": "no_active_event"}
			var ce_res: Dictionary = sess_c.call("commit_op", cid, "agent_celebrate_event", func() -> Dictionary:
				return {"ok": true, "activity": "celebrate_event", "event_id": ev_id_c, "event_active": true, "style": style_c}
			, _commit_req_id_for(cid, ctx_ce), req_ce) as Dictionary
			if bool(ce_res.get("ok", false)) and not bool(ce_res.get("replayed", false)):
				var act_ce := _find_actor(cid)
				if act_ce != null:
					var bub := "sparkle" if style_c in ["sparkler", "toast"] else ("music" if style_c == "dance" else "heart")
					act_ce.show_pixel_bubble(bub, "", 2.6)
					act_ce.trigger_greet_hop()
			return ce_res
		"offer_item":
			return _exec_gift_player(cid, args, player_away)
		"post_letter":
			var mb: Variant = isle_kernel.get("mailbox")
			var clk: Variant = isle_kernel.get("clock")
			var db: Variant = isle_kernel.get("db")
			var sess: Variant = isle_kernel.get("session")
			if mb == null or sess == null:
				return {"ok": false, "reason": "mailbox_unavailable"}
			var body := String(args.get("body", "")).strip_edges().left(240)
			if body.is_empty():
				return {"ok": false, "reason": "empty_body"}
			var title := String(args.get("title", "来自岛民伙伴的来信")).strip_edges().left(32)
			var ctx_l := _extract_req_ctx(args)
			var req_l := {"verb": "post_letter", "title": title, "body": body}
			var hit_l := _precheck_persisted_receipt(sess, cid, "agent_post_letter", ctx_l, req_l)
			if bool(hit_l.get("found", false)):
				if bool(hit_l.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_l["result"] as Dictionary
			var g_l := _guard_state_for_verb(cid, "post_letter")
			if not bool(g_l.get("ok", false)):
				return g_l
			var sender_nm := String(db.call("get_npc_name", cid)) if db != null else cid
			var dk := int(clk.call("get_current_day_key")) if clk != null else 0
			return sess.call("commit_op", cid, "agent_post_letter", func() -> Dictionary:
				var l := mb.call("deliver_letter", sender_nm, title, body, dk) as Dictionary
				return {"ok": true, "mail_id": String(l.get("id", ""))}
			, _commit_req_id_for(cid, ctx_l), req_l) as Dictionary
		"idle", "stop", "stop_activity", "wait", "stand":
			return {"ok": true, "state": "idle"}
	return super._execute_resident_verb(bound_cid, verb, args)


func _exec_create_ugc_item(cid: String, args: Dictionary) -> Dictionary:
	## Opus §1.5 Full AI Procedural 3D Item Creation Pipeline:
	##   1. Check daily/island quota
	##   2. Static + CPU Raster Validate (S0-S7) — stop here if dry_run!
	##   3. Write content-addressed side file BEFORE commit
	##   4. Commit atomically via session.commit_op with session-level `gw:` request_id
	##   5. Queue 48x48 3D thumbnail & emit resident event `ugc_created`!
	var ugc: Variant = isle_kernel.get("ugc_registry")
	var vil: Variant = isle_kernel.get("villagers")
	var clk: Variant = isle_kernel.get("clock")
	var sess: Variant = isle_kernel.get("session")
	var cat: ValleyCatalog = null
	if ugc != null and ugc.get("catalog") is ValleyCatalog:
		cat = ugc.get("catalog") as ValleyCatalog
	if cat == null and isle_kernel.get("game") != null:
		cat = isle_kernel.get("game").get("catalog") as ValleyCatalog
	if cat == null and isle_kernel.get("thumb_baker") != null:
		cat = isle_kernel.get("thumb_baker").get("catalog") as ValleyCatalog
	if cat == null:
		cat = ValleyCatalog.new()
		cat.load_all()
	if ugc == null or sess == null:
		return {"ok": false, "reason": "ugc_registry_unavailable"}
	var dk := int(clk.call("get_current_day_key")) if clk != null else 0
	var dry_run := bool(args.get("dry_run", false))
	var ctx_u := _extract_req_ctx(args)
	if dry_run:
		var hit_dry := _precheck_persisted_receipt(sess, cid, "ugc_create", ctx_u, {"verb": "create_ugc_item", "dry_run": true})
		if bool(hit_dry.get("found", false)):
			return {"ok": false, "reason": "request_id_conflict"}
	var val := IsleUgcValidatorScript.validate(cat, args)
	if not bool(val.get("ok", false)):
		if not dry_run:
			var hit_inv := _precheck_persisted_receipt(sess, cid, "ugc_create", ctx_u, {"verb": "create_ugc_item", "__invalid__": true})
			if bool(hit_inv.get("found", false)):
				return {"ok": false, "reason": "request_id_conflict"}
		else:
			val["dry_run"] = true
		return val
	if dry_run:
		return {
			"ok": true,
			"dry_run": true,
			"item_id": String(val["item_id"]),
			"aabb": val["aabb"],
			"triangle_count": int(val["triangle_count"]),
			"preview": val["preview"],
			"warnings": val.get("warnings", []),
		}

	var bp_hash := String(val["bp_hash"])
	var pre_iid := String(val["item_id"])
	var req_u := {"verb": "create_ugc_item", "name": String(val["name"]), "bp_hash": bp_hash, "item_id": pre_iid}
	var hit_u := _precheck_persisted_receipt(sess, cid, "ugc_create", ctx_u, req_u)
	if bool(hit_u.get("found", false)):
		if bool(hit_u.get("conflict", false)):
			return {"ok": false, "reason": "request_id_conflict"}
		var rep_u := (hit_u["result"] as Dictionary).duplicate(true)
		rep_u["aabb"] = val["aabb"]
		rep_u["triangle_count"] = int(val["triangle_count"])
		rep_u["preview"] = val["preview"]
		rep_u["warnings"] = val.get("warnings", [])
		return rep_u

	var g_u := _guard_state_for_verb(cid, "create_ugc_item")
	if not bool(g_u.get("ok", false)):
		return g_u
	if bool(sess.get("read_only")) or bool(sess.get("commit_unknown_locked")):
		return {"ok": false, "reason": "read_only_session"}
	var is_hero_creator := (cid == "clover" and vil != null and bool(vil.get("manager_only")))
	var pock_u: Variant = isle_kernel.get("pockets")
	var home_u: Variant = isle_kernel.get("home")
	if not is_hero_creator and (vil == null or not (vil.get("roster") as Dictionary).has(cid)):
		return {"ok": false, "reason": "not_resident"}
	if int(ugc.call("get_remaining_quota", cid, dk)) <= 0:
		return {"ok": false, "reason": "daily_ugc_quota_exceeded"}
	if is_hero_creator:
		var p_free := int(pock_u.call("count_free_slots")) if pock_u != null else 0
		var s_free := (int(home_u.call("get_storage_capacity")) - int(home_u.call("get_storage_used_count"))) if home_u != null else 0
		if p_free <= 0 and s_free <= 0:
			return {"ok": false, "reason": "pocket_full"}
	else:
		var vr_pre: Dictionary = (vil.get("roster") as Dictionary)[cid] as Dictionary
		if (vr_pre.get("inventory", []) as Array).size() >= 8:
			return {"ok": false, "reason": "villager_inventory_full"}
	var ugc_defs: Dictionary = ugc.get("defs") as Dictionary
	var already_defined := ugc_defs.has(pre_iid)
	if already_defined:
		if String((ugc_defs[pre_iid] as Dictionary).get("bp_hash", "")) != bp_hash:
			return {"ok": false, "reason": "ugc_id_collision"}
	else:
		var sf_res: Dictionary = ugc.call("write_blueprint_side_file", bp_hash, val["bp"] as Dictionary) as Dictionary
		if not bool(sf_res.get("ok", false)):
			return sf_res

	var commit_req_id := _commit_req_id_for(cid, ctx_u)
	var c_res: Dictionary = sess.call("commit_op", cid, "ugc_create", func() -> Dictionary:
		var reg_r: Dictionary = ugc.call("register_validated_creation", val, cid, dk) as Dictionary
		if not bool(reg_r.get("ok", false)):
			return reg_r
		var iid := String(reg_r["item_id"])
		var delivered_to := "villager_inventory"
		if is_hero_creator:
			ugc.call("publish_runtime_item", iid)
			if pock_u != null and int(pock_u.call("count_free_slots")) > 0:
				var add_hr: Dictionary = pock_u.call("add_item", iid, 1) as Dictionary
				if not bool(add_hr.get("ok", false)):
					return add_hr
				delivered_to = "pockets"
			elif home_u != null:
				(home_u.get("storage_items") as Array).append({"id": iid, "qty": 1})
				delivered_to = "home_storage"
			else:
				return {"ok": false, "reason": "pocket_full"}
		else:
			var inv_r: Dictionary = vil.call("add_item_to_villager_inventory", cid, iid, true) as Dictionary
			if not bool(inv_r.get("ok", false)):
				return inv_r
		if not bool(reg_r.get("deduped", false)) and isle_kernel.get("nook_miles") != null:
			isle_kernel.nook_miles.record_stat("ugc_crafted", 1)
			if is_hero_creator:
				isle_kernel.nook_miles.record_stat("diy_crafted", 1)
		if vil != null and bool(vil.get("manager_only")):
			vil.life.record(isle_kernel, "ugc_create", "亲手打造了「%s」" % String(val["name"]), {"item_id": iid, "delivered_to": delivered_to}, [cid])
		return {"ok": true, "item_id": iid, "delivered_to": delivered_to, "deduped": bool(reg_r.get("deduped", false))}
	, commit_req_id, req_u) as Dictionary

	if not bool(c_res.get("ok", false)):
		return c_res
	var item_id := String(c_res["item_id"])
	ugc.call("publish_runtime_item", item_id)
	var tb: Variant = isle_kernel.get("thumb_baker")
	if tb != null and tb.has_method("queue_bake_item"):
		tb.call("queue_bake_item", item_id, "")
	if not bool(c_res.get("replayed", false)):
		notify_resident_event(cid, "ugc_created", {"item_id": item_id, "name": String(val["name"])})
	return {
		"ok": true,
		"item_id": item_id,
		"deduped": bool(c_res.get("deduped", false)),
		"replayed": bool(c_res.get("replayed", false)),
		"aabb": val["aabb"],
		"triangle_count": int(val["triangle_count"]),
		"preview": val["preview"],
		"warnings": val.get("warnings", []),
	}


func _exec_place_item(cid: String, args: Dictionary) -> Dictionary:
	var item_id := String(args.get("item_id", "")).strip_edges()
	if not _is_int_like(args.get("cx", null)) or not _is_int_like(args.get("cz", null)):
		return {"ok": false, "reason": "invalid_args"}
	var cx := int(args["cx"])
	var cz := int(args["cz"])
	var vil: Variant = isle_kernel.get("villagers")
	var tm: Variant = isle_kernel.get("tile_map")
	var db: Variant = isle_kernel.get("db")
	var sess: Variant = isle_kernel.get("session")
	if vil == null or tm == null or db == null or sess == null or item_id.is_empty():
		return {"ok": false, "reason": "invalid_args"}
	var ctx_p := _extract_req_ctx(args)
	var req_p := {"verb": "place_item", "item_id": item_id, "cx": cx, "cz": cz}
	var hit_p := _precheck_persisted_receipt(sess, cid, "agent_place_item", ctx_p, req_p)
	if bool(hit_p.get("found", false)):
		if bool(hit_p.get("conflict", false)):
			return {"ok": false, "reason": "request_id_conflict"}
		return hit_p["result"] as Dictionary
	var g_p := _guard_state_for_verb(cid, "place_item")
	if not bool(g_p.get("ok", false)):
		return g_p
	var idef: Dictionary = db.call("get_item", item_id) as Dictionary
	if idef.is_empty():
		return {"ok": false, "reason": "unknown_item"}
	var fp_a: Array = idef.get("fp", [2, 2]) as Array
	var w_t := maxi(1, int(ceil(float(int(fp_a[0]) if fp_a.size() >= 1 else 2) * 0.5)))
	var h_t := maxi(1, int(ceil(float(int(fp_a[1]) if fp_a.size() >= 2 else 2) * 0.5)))
	var blk := String(idef.get("place", "floor")) != "rug"
	var commit_req_id := _commit_req_id_for(cid, ctx_p)
	var pres: Dictionary = sess.call("commit_op", cid, "agent_place_item", func() -> Dictionary:
		if blk:
			var fp_rect := Rect2i(cx, cz, w_t, h_t)
			var cabin_porch := IsleVillagerAutonomyScript.resolve_cabin_porch_cell(vil, tm, null, "starter_uchi")
			if cabin_porch.x >= 0 and fp_rect.has_point(cabin_porch):
				return {"ok": false, "reason": "blocks_doorway"}
			if isle_kernel.get("onboarding") != null and isle_kernel.onboarding.player_tent_cell.x >= 0 and isle_kernel.get("hero_life") != null:
				var h_porch_w: Vector3 = isle_kernel.hero_life.home_door(isle_kernel)
				var h_porch_c := IsleTileMapScript.world_to_cell(h_porch_w.x, h_porch_w.z)
				if fp_rect.has_point(h_porch_c):
					return {"ok": false, "reason": "blocks_doorway"}
		if not bool(tm.call("can_place_footprint", cx, cz, w_t, h_t, false, false)):
			return {"ok": false, "reason": "footprint_blocked"}
		if blk:
			var fp_rect := Rect2i(cx, cz, w_t, h_t)
			var p_act: Variant = isle_kernel.get("player_actor")
			var istg: Variant = isle_kernel.get("interior_stage")
			var mtour: Variant = isle_kernel.get("mystery_tour")
			var h_exc: Variant = isle_kernel.get("harbor_excursion")
			var player_on_main := (p_act != null) and (istg == null or not bool(istg.get("is_active"))) and (mtour == null or not bool(mtour.get("is_active"))) and (h_exc == null or not bool(h_exc.get("is_active")))
			if player_on_main:
				var pc_p: Vector2i = isle_kernel.call("get_player_cell") as Vector2i
				if fp_rect.has_point(pc_p):
					return {"ok": false, "reason": "overlaps_player"}
		var rm: Dictionary = vil.call("remove_item_from_villager_inventory", cid, item_id) as Dictionary
		if not bool(rm.get("ok", false)):
			return rm
		_place_seq += 1
		var pid := "ugc_pl_%s_%d_%d_%d_%d" % [cid, cx, cz, int(sess.get("next_seq")), _place_seq]
		if not bool(tm.call("add_placement", {"id": pid, "kind": "furniture", "item_id": item_id, "def_id": item_id, "cx": cx, "cz": cz, "w": w_t, "h": h_t, "blocking": blk, "owner": cid})):
			return {"ok": false, "reason": "placement_failed"}
		if bool(vil.get("manager_only")):
			vil.life.record(isle_kernel, "place_item", "在户外摆放了「%s」" % String(db.call("get_item_name", item_id)), {"item_id": item_id, "cell": [cx, cz]}, [cid])
		return {"ok": true, "placement_id": pid, "item_id": item_id, "cell": [cx, cz]}
	, commit_req_id, req_p) as Dictionary
	if bool(pres.get("ok", false)) and not bool(pres.get("replayed", false)):
		var nav: Variant = isle_kernel.get("tile_nav")
		var wp_n: Variant = isle_kernel.get("world_props")
		var touched_ac: Array[Vector2i] = []
		for dz_a in range(h_t):
			for dx_a in range(w_t):
				var ac_t := IsleTileMapScript.cell_to_acre(cx + dx_a, cz + dz_a)
				if not touched_ac.has(ac_t):
					touched_ac.append(ac_t)
		if nav != null and nav.has_method("patch_acres"):
			nav.call("patch_acres", touched_ac)
		var sf: Variant = isle_kernel.get("sea_field")
		if sf != null and sf.has_method("rebuild"):
			sf.call("rebuild", tm, nav)
		if wp_n != null and wp_n.has_method("sync_active_props") and not touched_ac.is_empty():
			wp_n.call("sync_active_props", touched_ac[0], 1, true)
		var act_pl := _find_actor(cid)
		if act_pl != null:
			var pl_wp: Vector3 = tm.call("cell_center_world", cx, cz) as Vector3
			isle_kernel.play_actor_interaction(act_pl, "place_item", pl_wp, item_id, "", "place")
	return pres


func _exec_gift_player(cid: String, args: Dictionary, player_away: bool = false) -> Dictionary:
	## Moves an item (including AI-crafted 3D UGC furniture!) from villager inventory -> player pockets or mailbox!
	var item_id := String(args.get("item_id", "")).strip_edges()
	var note := String(args.get("note", "这是我为你亲手打造的心意礼物，快摆进屋里看看吧！")).strip_edges().left(160)
	var vil: Variant = isle_kernel.get("villagers")
	var pk: Variant = isle_kernel.get("pockets")
	var mb: Variant = isle_kernel.get("mailbox")
	var db: Variant = isle_kernel.get("db")
	var clk: Variant = isle_kernel.get("clock")
	var sess: Variant = isle_kernel.get("session")
	if vil == null or sess == null or item_id.is_empty():
		return {"ok": false, "reason": "invalid_args"}
	var ctx_g := _extract_req_ctx(args)
	var req_g := {"verb": "gift_player", "item_id": item_id, "note": note}
	var hit_g := _precheck_persisted_receipt(sess, cid, "agent_gift_player", ctx_g, req_g)
	if bool(hit_g.get("found", false)):
		if bool(hit_g.get("conflict", false)):
			return {"ok": false, "reason": "request_id_conflict"}
		return hit_g["result"] as Dictionary
	var g_g := _guard_state_for_verb(cid, "gift_player")
	if not bool(g_g.get("ok", false)):
		return g_g
	if player_away:
		return {"ok": false, "reason": "player_away"}
	var sender_nm := String(db.call("get_npc_name", cid)) if db != null else cid
	var item_nm := String(db.call("get_item_name", item_id)) if db != null else item_id
	var dk := int(clk.call("get_current_day_key")) if clk != null else 0
	var commit_req_id := _commit_req_id_for(cid, ctx_g)
	var g_res := sess.call("commit_op", cid, "agent_gift_player", func() -> Dictionary:
		var rm: Dictionary = vil.call("remove_item_from_villager_inventory", cid, item_id) as Dictionary
		if not bool(rm.get("ok", false)):
			return rm
		var it_d: Dictionary = rm.get("item", {}) as Dictionary
		var var_s := String(it_d.get("variant", ""))
		var meta_d := (it_d.get("meta", {}) as Dictionary).duplicate(true)
		if bool(vil.get("manager_only")):
			meta_d["gift_from"] = cid
			meta_d["protected"] = true
		var dest := "pockets"
		if pk != null and bool(pk.call("can_add", item_id, 1, var_s, meta_d)):
			pk.call("add_item", item_id, 1, -1, var_s, meta_d)
		elif mb != null:
			mb.call("deliver_letter", sender_nm, "送你的工作台「%s」" % item_nm, note, dk, {"item_id": item_id, "qty": 1, "variant": var_s, "meta": meta_d})
			dest = "mailbox"
		else:
			return {"ok": false, "reason": "player_pocket_full"}
		if bool(vil.get("manager_only")):
			vil.life.record(isle_kernel, "gift", "把「%s」送给了%s" % [item_nm, isle_kernel.onboarding.player_name if isle_kernel.get("onboarding") != null else "主角"], {"item_id": item_id, "delivered_to": dest}, [cid, "clover"])
		return {"ok": true, "item_id": item_id, "delivered_to": dest}
	, commit_req_id, req_g) as Dictionary
	if bool(g_res.get("ok", false)) and not bool(g_res.get("replayed", false)):
		var act_g := _find_actor(cid)
		if act_g != null:
			var p_act_g: Variant = isle_kernel.get("player_actor")
			isle_kernel.play_actor_interaction(act_g, "present_item", p_act_g.current_anchor_pos if p_act_g != null else Vector3.ZERO)
			act_g.show_pixel_bubble("gift", "", 2.4)
	return g_res




func _require_hero_ready(cid: String, allow_indoor: bool = true) -> Dictionary:
	var k := isle_kernel
	if k == null or not k.villagers.manager_only or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	if cid != "clover":
		return {"ok": false, "reason": "wrong_role"}
	if k.mystery_tour.is_active or (k.harbor_excursion != null and k.harbor_excursion.is_active) or k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake" or k.player_controller.is_moving():
		return {"ok": false, "reason": "player_priority_active"}
	if not allow_indoor and k.interior_stage.is_active:
		return {"ok": false, "reason": "must_be_outdoors"}
	return {"ok": true}


func _exec_place_partner_cabin(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_place_partner_cabin", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_pc := _guard_state_for_verb(cid, "place_partner_cabin")
	if not bool(g_pc.get("ok", false)):
		return g_pc
	var rdy := _require_hero_ready(cid, false)
	if not bool(rdy.get("ok", false)):
		return rdy
	var is_relocate := not bool(k.villagers.cabin_pending)
	var coords := _parse_optional_cell_coords(args, k.tile_map)
	if not bool(coords.get("ok", false)):
		return coords
	var site := Vector2i(-1, -1)
	if String(coords.get("mode", "auto")) == "explicit":
		site = Vector2i(int(coords["cx"]), int(coords["cz"]))
	else:
		var prefer_plaza := bool(args.get("prefer_plaza", true))
		var ignore_pid := "house_starter_uchi" if is_relocate else ""
		var plaza_c: Vector2i = k.tile_map.get_plaza_cabin_cell()
		if prefer_plaza and bool(IsleVillagersScript.can_place_partner_cabin_at(k.tile_map, plaza_c.x, plaza_c.y, ignore_pid).get("ok", false)):
			site = plaza_c
		else:
			site = k._find_partner_cabin_site_near_player(is_relocate)
	if site.x < 0:
		return {"ok": false, "reason": "no_valid_cabin_site"}
	var res: Dictionary = k.session.commit_op(cid, "agent_place_partner_cabin", func() -> Dictionary:
		var pr: Dictionary = k.villagers.place_partner_cabin(k.tile_map, k.pockets, site.x, site.y, is_relocate)
		if bool(pr.get("ok", false)):
			k.villagers.life.record(k, "partner_cabin", "安放了搭档小屋", {"cell": [site.x, site.y], "relocated": is_relocate}, ["clover", "starter_uchi"])
		return pr
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		var bw := int(res.get("w", 3))
		var bh := int(res.get("h", 3))
		var pc_now: Vector2i = k.get_player_cell()
		if Rect2i(site.x, site.y, bw, bh).has_point(pc_now):
			var door_pos: Vector3 = k._find_building_front_door_pos(k.tile_map, site.x, site.y, bw, bh)
			k.teleport_player_to_cell(IsleTileMapScript.world_to_cell(door_pos.x, door_pos.z))
		k.tile_nav.setup(k.tile_map)
		if k.sea_field != null:
			k.sea_field.rebuild(k.tile_map, k.tile_nav)
		k.world_props.hide_partner_cabin_ghost()
		k.world_props.rebuild_landmarks(k.onboarding, k.town_hall, k.villagers)
		var site_acre := IsleTileMapScript.cell_to_acre(site.x, site.y)
		k.world_props.sync_active_props(site_acre, 2, true)
		if k.autonomy != null and k.clock != null:
			var dt_c: Dictionary = k.clock.get_datetime()
			k.autonomy.send_to_cabin(IsleVillagersScript.MANAGER_ID, k.villagers, k.tile_map, k.tile_nav, k.world_props, k.clock.get_current_day_key(), int(dt_c.get("hour", 10)))
		k._sync_world_visual_hooks()
		k.ui_root.refresh_all_views()
	return res


func _exec_design_wear(cid: String, verb: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var op := "agent_" + verb
	var prior := _precheck_persisted_receipt(k.session, cid, op, ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_dw := _guard_state_for_verb(cid, verb)
	if not bool(g_dw.get("ok", false)):
		return g_dw
	var rdy := _require_hero_ready(cid, true)
	if not bool(rdy.get("ok", false)):
		return rdy
	if k.swim_state != null and k.swim_state.is_in_water():
		return {"ok": false, "reason": "in_water"}
	var res: Dictionary = k.session.commit_op(cid, op, func() -> Dictionary:
		if verb == "clear_design":
			var slot_c := String(args.get("slot", "outfit")).strip_edges()
			return k.closet.set_worn_design("", "", slot_c)
		var design_id := String(args.get("design_id", "")).strip_edges()
		if design_id.is_empty() or k.designs.get_slot_by_id(design_id).is_empty():
			return {"ok": false, "reason": "unknown_design"}
		var garment_id := String(args.get("garment_id", "canvas_tee")).strip_edges()
		var slot_id := String(args.get("slot", "")).strip_edges()
		var wr: Dictionary = k.closet.set_worn_design(design_id, garment_id, slot_id)
		if bool(wr.get("ok", false)):
			var d_nm := String(k.designs.get_slot_by_id(design_id).get("name", design_id))
			k.villagers.life.record(k, "wear_design", "换上了自制图案「%s」" % d_nm, {"design_id": design_id, "slot": String(wr.get("slot", slot_id))}, ["clover"])
		return wr
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		k._refresh_player_closet_appearance()
		k.ui_root.refresh_all_views()
	return res


func _has_nearby_crafting_station(k: Node, st_kind: String) -> bool:
	var want_stove := (st_kind == "cooking")
	if k.interior_stage != null and k.interior_stage.is_active:
		for item in k.interior_stage.get_room_items():
			var iid := String(item.get("id", ""))
			if want_stove and (k.db.item_has_tag(iid, "stove") or "stove" in iid or "oven" in iid or "kitchen" in iid):
				return true
			if not want_stove and (k.db.item_has_tag(iid, "workbench") or "workbench" in iid):
				return true
		return false
	var pc: Vector2i = k.get_player_cell()
	if k.tile_map == null:
		return false
	if not want_stove:
		var po_wb: Vector2i = k.tile_map.get_plaza_origin() + Vector2i(5, 1)
		var pdx := po_wb.x - pc.x
		var pdz := po_wb.y - pc.y
		if pdx * pdx + pdz * pdz <= 25:
			return true
	var checked_pids := {}
	for dz in range(-4, 5):
		for dx in range(-4, 5):
			if dx * dx + dz * dz > 16:
				continue
			var cx := pc.x + dx
			var cz := pc.y + dz
			if not k.tile_map.in_bounds(cx, cz):
				continue
			var pd: Dictionary = k.tile_map.get_placement_at(cx, cz)
			if pd.is_empty():
				continue
			var pid := String(pd.get("id", ""))
			if checked_pids.has(pid):
				continue
			checked_pids[pid] = true
			var iid := String(pd.get("item_id", pd.get("def_id", "")))
			var pkind := String(pd.get("kind", ""))
			if want_stove:
				if k.db.item_has_tag(iid, "stove") or "stove" in iid or "oven" in iid or "kitchen" in iid:
					return true
			else:
				if pkind == "workbench" or k.db.item_has_tag(iid, "workbench") or "workbench" in iid:
					return true
	return false


func _exec_craft_diy(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_craft_diy", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_cd := _guard_state_for_verb(cid, "craft_diy")
	if not bool(g_cd.get("ok", false)):
		return g_cd
	var rdy := _require_hero_ready(cid, true)
	if not bool(rdy.get("ok", false)):
		return rdy
	var recipe_id := String(args.get("recipe_id", "")).strip_edges()
	var raw_qty: Variant = args.get("qty", 1)
	if not _is_int_like(raw_qty):
		return {"ok": false, "reason": "invalid_params"}
	var batch_qty := clampi(int(raw_qty), 1, 5)
	if recipe_id.is_empty():
		return {"ok": false, "reason": "invalid_params"}
	var st_kind: String = k.diy.get_recipe_station_kind(recipe_id)
	if not _has_nearby_crafting_station(k, st_kind):
		return {"ok": false, "reason": "station_not_nearby", "required_station": "stove" if st_kind == "cooking" else "workbench"}
	var res: Dictionary = k.session.commit_op(cid, "agent_craft_diy", func() -> Dictionary:
		var cr: Dictionary = k.diy.craft_on(recipe_id, k.pockets, st_kind, k.nook_miles, batch_qty, IsleHousekeepingScript.excluded(k))
		if bool(cr.get("ok", false)):
			var verb_zh := "做了" if st_kind == "cooking" else "制作"
			k.villagers.life.record(k, st_kind, verb_zh + k.db.get_item_name(String(cr.get("output", ""))) + " ×%d" % int(cr.get("qty", 1)), {"item_id": String(cr.get("output", ""))}, ["clover"])
			k.villagers.life.effort(2)
			k.tool_ring.auto_fill_from_pockets(k.pockets, k.db)
		return cr
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		var out_iid := String(res.get("output", ""))
		k.play_actor_interaction(k.player_actor, "cook_stir" if st_kind == "cooking" else "craft_work", Vector3.ZERO, out_iid, "", "pickup")
		if k.thumb_baker != null and k.thumb_baker.has_method("queue_bake_item"):
			k.thumb_baker.call("queue_bake_item", out_iid, "")
		k.ui_root.refresh_all_views()
	return res


func _exec_store_item(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_store_item", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_st := _guard_state_for_verb(cid, "store_item")
	if not bool(g_st.get("ok", false)):
		return g_st
	var rdy := _require_hero_ready(cid, true)
	if not bool(rdy.get("ok", false)):
		return rdy
	if k.interior_stage == null or not k.interior_stage.is_active or k.interior_stage.site_id != "home:player":
		return {"ok": false, "reason": "must_be_at_home"}
	var mode := String(args.get("mode", "deposit")).strip_edges().to_lower()
	if not _is_int_like(args.get("slot", null)):
		return {"ok": false, "reason": "invalid_params"}
	var raw_sq: Variant = args.get("qty", 1)
	if not _is_int_like(raw_sq):
		return {"ok": false, "reason": "invalid_params"}
	var slot_idx := int(args["slot"])
	var qty := maxi(1, int(raw_sq))
	var res: Dictionary = k.session.commit_op(cid, "agent_store_item", func() -> Dictionary:
		if mode == "deposit":
			var p_it: Dictionary = k.pockets.get_slot(slot_idx)
			if not p_it.is_empty() and Living.Life.protected(p_it):
				return {"ok": false, "reason": "protected"}
			return k.home.deposit_from_pocket(slot_idx, k.pockets, k.db)
		if mode == "withdraw":
			return k.home.withdraw_to_pocket(slot_idx, qty, k.pockets, k.db)
		if mode == "fridge_deposit":
			var pf_it: Dictionary = k.pockets.get_slot(slot_idx)
			if not pf_it.is_empty() and Living.Life.protected(pf_it):
				return {"ok": false, "reason": "protected"}
			return k.home.deposit_to_fridge(slot_idx, k.pockets, k.db)
		if mode == "fridge_withdraw":
			return k.home.withdraw_from_fridge(slot_idx, qty, k.pockets, k.db)
		return {"ok": false, "reason": "invalid_mode"}
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		k.play_actor_interaction(k.player_actor, "place_item" if "deposit" in mode else "pickup_surface", Vector3.ZERO, String(res.get("item_id", "")), "", "place" if "deposit" in mode else "pickup")
		k.ui_root.refresh_all_views()
	return res


func _exec_manage_pocket(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_manage_pocket", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_mp := _guard_state_for_verb(cid, "manage_pocket")
	if not bool(g_mp.get("ok", false)):
		return g_mp
	var rdy := _require_hero_ready(cid, true)
	if not bool(rdy.get("ok", false)):
		return rdy
	var op_m := String(args.get("op", "")).strip_edges().to_lower()
	if op_m == "unlock":
		return {"ok": false, "reason": "player_only_unlock"}
	var res: Dictionary = k.session.commit_op(cid, "agent_manage_pocket", func() -> Dictionary:
		if op_m == "sort":
			k.pockets.sort_pockets()
			return {"ok": true, "op": "sort"}
		if not _is_int_like(args.get("slot", null)):
			return {"ok": false, "reason": "invalid_params"}
		var slot_i := int(args["slot"])
		if slot_i < 0 or slot_i >= k.pockets.capacity:
			return {"ok": false, "reason": "slot_out_of_range"}
		var cur_it: Dictionary = k.pockets.get_slot(slot_i)
		if op_m == "lock":
			if cur_it.is_empty():
				return {"ok": false, "reason": "empty_slot"}
			var meta_d: Dictionary = (cur_it.get("meta", {}) as Dictionary).duplicate(true) if cur_it.get("meta") is Dictionary else {}
			meta_d["locked"] = true
			cur_it["meta"] = meta_d
			k.pockets.slots[slot_i] = cur_it
			return {"ok": true, "op": op_m, "slot": slot_i, "locked": Living.Life.protected(cur_it)}
		if op_m == "split":
			var raw_qs: Variant = args.get("qty", 1)
			var raw_ts: Variant = args.get("to_slot", -1)
			if not _is_int_like(raw_qs) or not _is_int_like(raw_ts):
				return {"ok": false, "reason": "invalid_params"}
			var qty_s := int(raw_qs)
			var to_s := int(raw_ts)
			if qty_s <= 1 and to_s < 0:
				return k.pockets.split_one(slot_i)
			return k.pockets.split_slot(slot_i, qty_s, to_s)
		if op_m in ["move", "swap"]:
			if not _is_int_like(args.get("to_slot", null)):
				return {"ok": false, "reason": "invalid_params"}
			return k.pockets.move_or_merge_slot(slot_i, int(args["to_slot"]))
		return {"ok": false, "reason": "invalid_op"}
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		k.ui_root.refresh_all_views()
	return res


func _exec_claim_mail(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_claim_mail", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_cm := _guard_state_for_verb(cid, "claim_mail")
	if not bool(g_cm.get("ok", false)):
		return g_cm
	var rdy := _require_hero_ready(cid, true)
	if not bool(rdy.get("ok", false)):
		return rdy
	if k.mailbox == null:
		return {"ok": false, "reason": "mailbox_unavailable"}
	k._guard_clock_before_economic_op()
	var mail_id := String(args.get("mail_id", "")).strip_edges()
	if mail_id.is_empty():
		for lv in k.mailbox.letters:
			var ld := lv as Dictionary
			var att_v: Variant = ld.get("attachment", ld.get("attachments", {}))
			var has_att := (att_v is Dictionary and not (att_v as Dictionary).is_empty()) or (att_v is Array and not (att_v as Array).is_empty())
			if has_att and not bool(ld.get("claimed", false)):
				mail_id = String(ld.get("id", ""))
				break
	if mail_id.is_empty():
		return {"ok": false, "reason": "no_unclaimed_mail"}
	var res: Dictionary = k.session.commit_op(cid, "agent_claim_mail", func() -> Dictionary:
		k.mailbox.mark_read(mail_id)
		var cr: Dictionary = k.mailbox.claim_attachment(mail_id, k.pockets, k.wallet)
		if bool(cr.get("ok", false)):
			k.villagers.life.record(k, "mail", "从信箱取出了包裹", {"mail_id": mail_id}, ["clover"])
		return cr
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		k.play_actor_interaction(k.player_actor, "pickup_surface", Vector3.ZERO, String(res.get("item_id", "")), "", "pickup")
		if k.world_props != null:
			k.world_props.wobble_mailbox()
		k._sync_world_visual_hooks()
		k.ui_root.refresh_all_views()
	return res


func _get_companion_moment(k: Node) -> Variant:
	if k != null:
		var cm: Variant = k.get("companion_moment")
		if cm != null:
			return cm
	if _fallback_companion_moment == null:
		_fallback_companion_moment = IsleCompanionMomentScript.new()
	return _fallback_companion_moment


func _resolve_valley_catalog(k: Node) -> ValleyCatalog:
	var cat: ValleyCatalog = null
	if k != null:
		var ugc_c: Variant = k.get("ugc_registry")
		if ugc_c != null and ugc_c.get("catalog") is ValleyCatalog:
			cat = ugc_c.get("catalog") as ValleyCatalog
		if cat == null and k.get("game") != null and k.game.get("catalog") is ValleyCatalog:
			cat = k.game.get("catalog") as ValleyCatalog
		if cat == null and k.get("thumb_baker") != null and k.thumb_baker.get("catalog") is ValleyCatalog:
			cat = k.thumb_baker.get("catalog") as ValleyCatalog
		if cat == null and k.get("interior_stage") != null and k.interior_stage.get("catalog") is ValleyCatalog:
			cat = k.interior_stage.get("catalog") as ValleyCatalog
	if cat == null:
		cat = ValleyCatalog.new()
		cat.load_all()
	return cat


func _is_session_read_only(k: Node) -> bool:
	if k == null or k.get("session") == null:
		return true
	return bool(k.session.get("read_only")) or bool(k.session.get("commit_unknown_locked"))


static func _is_item_locked(item: Dictionary, meta: Dictionary) -> bool:
	return bool(item.get("locked", false)) or bool(meta.get("locked", false))


static func _has_invalid_path_chars(raw: String) -> bool:
	if ".." in raw or "\\" in raw:
		return true
	for i in range(raw.length()):
		var cp := raw.unicode_at(i)
		if cp < 0x20 or cp == 0x7F:
			return true
	return false


func _locate_furniture_target(k: Node, target_uid: String, room_hint: String = "") -> Dictionary:
	if k == null or target_uid.is_empty():
		return {"found": false, "reason": "target_not_found"}
	var hint := room_hint.strip_edges()
	var tm: Variant = k.get("tile_map")
	var home_r: Variant = k.get("home")
	var stage_r: Variant = k.get("interior_stage")
	var stage_active := stage_r != null and bool(stage_r.get("is_active"))
	var stage_site := String(stage_r.get("site_id")) if stage_active else ""
	var stage_room := String(stage_r.get("room_id")) if stage_active else ""

	if hint == "outdoors":
		if stage_active:
			return {"found": false, "reason": "must_be_outdoors"}
		if tm != null and (tm.get("placements") as Dictionary).has(target_uid):
			var pd_o: Dictionary = ((tm.get("placements") as Dictionary)[target_uid] as Dictionary).duplicate(true)
			var pm_o: Dictionary = (pd_o.get("meta", {}) as Dictionary).duplicate(true) if pd_o.get("meta") is Dictionary else {}
			return {
				"found": true,
				"location": "outdoor",
				"room_id": "",
				"item": pd_o,
				"item_id": String(pd_o.get("item_id", pd_o.get("def_id", ""))),
				"meta": pm_o,
			}
		return {"found": false, "reason": "target_not_found"}

	if not hint.is_empty():
		if stage_active and (stage_site != "home:player" or stage_room != hint):
			return {"found": false, "reason": "wrong_location"}
		if home_r != null and home_r.has_method("find_room_item"):
			var hi: Dictionary = home_r.call("find_room_item", hint, target_uid) as Dictionary
			if not hi.is_empty():
				var hm: Dictionary = (hi.get("meta", {}) as Dictionary).duplicate(true) if hi.get("meta") is Dictionary else {}
				return {
					"found": true,
					"location": "home",
					"room_id": hint,
					"item": hi,
					"item_id": String(hi.get("id", "")),
					"meta": hm,
				}
		return {"found": false, "reason": "target_not_found"}

	if stage_active:
		if stage_site != "home:player":
			return {"found": false, "reason": "wrong_location"}
		if home_r != null and home_r.has_method("find_room_item"):
			var cur_hi: Dictionary = home_r.call("find_room_item", stage_room, target_uid) as Dictionary
			if not cur_hi.is_empty():
				var cur_hm: Dictionary = (cur_hi.get("meta", {}) as Dictionary).duplicate(true) if cur_hi.get("meta") is Dictionary else {}
				return {
					"found": true,
					"location": "home",
					"room_id": stage_room,
					"item": cur_hi,
					"item_id": String(cur_hi.get("id", "")),
					"meta": cur_hm,
				}
		return {"found": false, "reason": "target_not_found"}

	if tm != null and (tm.get("placements") as Dictionary).has(target_uid):
		var pd_a: Dictionary = ((tm.get("placements") as Dictionary)[target_uid] as Dictionary).duplicate(true)
		var pm_a: Dictionary = (pd_a.get("meta", {}) as Dictionary).duplicate(true) if pd_a.get("meta") is Dictionary else {}
		return {
			"found": true,
			"location": "outdoor",
			"room_id": "",
			"item": pd_a,
			"item_id": String(pd_a.get("item_id", pd_a.get("def_id", ""))),
			"meta": pm_a,
		}

	if home_r != null and home_r.has_method("find_room_item") and home_r.has_method("get_unlocked_rooms"):
		var r_list: Array = home_r.call("get_unlocked_rooms") as Array
		for rv in r_list:
			var r_id := String(rv)
			var h_it: Dictionary = home_r.call("find_room_item", r_id, target_uid) as Dictionary
			if not h_it.is_empty():
				var h_mt: Dictionary = (h_it.get("meta", {}) as Dictionary).duplicate(true) if h_it.get("meta") is Dictionary else {}
				return {
					"found": true,
					"location": "home",
					"room_id": r_id,
					"item": h_it,
					"item_id": String(h_it.get("id", "")),
					"meta": h_mt,
				}
	return {"found": false, "reason": "target_not_found"}


func _exec_tend(cid: String, args: Dictionary) -> Dictionary:
	## Legacy `{pid, task?}` routes directly to _household_verb; extended `{target_kind, op, target_uid, ...}`
	## handles crops, flowers, living habitats (feed/clean), and gyroid tuning (pattern_idx 0..3, pentatonic pitch_semi, muted).
	if not args.has("target_kind") and not args.has("op") and not args.has("target_uid"):
		return _household_verb(cid, "tend", args)
	return _exec_tend_extended(cid, args)


func _exec_tend_extended(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	if k == null or k.get("villagers") == null or not k.villagers.manager_only or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_tend", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	if cid != "clover":
		return {"ok": false, "reason": "wrong_role"}
	var g_td := _guard_state_for_verb(cid, "tend")
	if not bool(g_td.get("ok", false)):
		return g_td
	if _is_session_read_only(k):
		return {"ok": false, "reason": "read_only_session"}

	if typeof(args.get("target_kind")) != TYPE_STRING or typeof(args.get("op")) != TYPE_STRING or typeof(args.get("target_uid")) != TYPE_STRING:
		return {"ok": false, "reason": "invalid_params"}
	var t_kind := String(args["target_kind"]).strip_edges().to_lower()
	var t_op := String(args["op"]).strip_edges().to_lower()
	var t_uid := String(args["target_uid"]).strip_edges()
	if not TEND_TARGET_KINDS.has(t_kind) or not TEND_OPS.has(t_op) or t_uid.is_empty():
		return {"ok": false, "reason": "invalid_params"}
	if (t_kind in ["crop", "flower"] and t_op != "water") \
		or (t_kind == "habitat" and t_op not in ["feed", "clean"]) \
		or (t_kind == "gyroid" and t_op != "tune"):
		return {"ok": false, "reason": "invalid_tend_op"}

	var has_pat := args.has("pattern_idx") and args["pattern_idx"] != null
	var has_pitch := args.has("pitch_semi") and args["pitch_semi"] != null
	var has_muted := args.has("muted") and args["muted"] != null
	var pat_val: int = 0
	var pitch_val: int = 0
	var muted_val: bool = false
	if t_kind == "gyroid":
		if has_pat:
			if not _is_int_like(args["pattern_idx"]):
				return {"ok": false, "reason": "invalid_pattern_idx"}
			pat_val = int(args["pattern_idx"])
			if pat_val < 0 or pat_val >= IsleGyroidsScript.TUNING_PATTERN_COUNT:
				return {"ok": false, "reason": "invalid_pattern_idx"}
		if has_pitch:
			if not _is_int_like(args["pitch_semi"]):
				return {"ok": false, "reason": "invalid_pitch_semi"}
			pitch_val = int(args["pitch_semi"])
			if not TEND_GYROID_PITCH_SEMIS.has(pitch_val):
				return {"ok": false, "reason": "invalid_pitch_semi"}
		if has_muted:
			if typeof(args["muted"]) != TYPE_BOOL:
				return {"ok": false, "reason": "invalid_muted"}
			muted_val = bool(args["muted"])

	var allow_indoor := t_kind in ["habitat", "gyroid"]
	var rdy := _require_hero_ready(cid, allow_indoor)
	if not bool(rdy.get("ok", false)):
		return rdy

	var room_hint := String(args.get("room", "")).strip_edges() if args.get("room") is String else ""
	var res: Dictionary = k.session.commit_op(cid, "agent_tend", func() -> Dictionary:
		if t_kind == "crop":
			if k.tile_map == null or bool(k.tile_map.get("write_fence")):
				return {"ok": false, "reason": "map_write_fenced"}
			var p_c: Dictionary = (k.tile_map.placements.get(t_uid, {}) as Dictionary)
			if p_c.is_empty():
				return {"ok": false, "reason": "target_not_found"}
			if String(p_c.get("kind", "")) != "crop":
				return {"ok": false, "reason": "target_kind_mismatch"}
			var cm_d: Dictionary = (p_c.get("meta", {}) as Dictionary) if p_c.get("meta") is Dictionary else {}
			if _is_item_locked(p_c, cm_d):
				return {"ok": false, "reason": "furniture_locked"}
			if int(cm_d.get("stage", 0)) >= 3 or bool(cm_d.get("watered_today", false)):
				return {"ok": false, "reason": "no_water_needed"}
			var c_cell := Vector2i(int(p_c.get("cx", 0)), int(p_c.get("cz", 0)))
			var cwr: Dictionary = k.farming.water_crop_area(c_cell, k.tile_map, false, cid) if k.get("farming") != null else {"ok": false, "reason": "farming_unavailable"}
			if not bool(cwr.get("ok", false)):
				return cwr
			k.villagers.life.record(k, "water", "给作物浇了水", {"target_uid": t_uid, "cell": [c_cell.x, c_cell.y]}, [cid])
			k.villagers.life.effort(2)
			return {"ok": true, "target_kind": "crop", "op": "water", "target_uid": t_uid, "cell": [c_cell.x, c_cell.y]}

		if t_kind == "flower":
			if k.tile_map == null or bool(k.tile_map.get("write_fence")):
				return {"ok": false, "reason": "map_write_fenced"}
			var p_f: Dictionary = (k.tile_map.placements.get(t_uid, {}) as Dictionary)
			if p_f.is_empty():
				return {"ok": false, "reason": "target_not_found"}
			if String(p_f.get("kind", "")) != "flower":
				return {"ok": false, "reason": "target_kind_mismatch"}
			var fm_d: Dictionary = (p_f.get("meta", {}) as Dictionary) if p_f.get("meta") is Dictionary else {}
			if _is_item_locked(p_f, fm_d):
				return {"ok": false, "reason": "furniture_locked"}
			if String(p_f.get("item_id", "")) == "flower_lily_of_valley" or bool(fm_d.get("sterile", false)):
				return {"ok": false, "reason": "target_changed"}
			var f_cell := Vector2i(int(p_f.get("cx", 0)), int(p_f.get("cz", 0)))
			if k.get("flora_genetics") != null and k.flora_genetics.has_method("water_flower_area"):
				var fwr: Dictionary = k.flora_genetics.call("water_flower_area", f_cell, k.tile_map, false, cid) as Dictionary
				if not bool(fwr.get("ok", false)):
					return fwr
			else:
				var fcopy := p_f.duplicate(true)
				var fmd := fm_d.duplicate(true)
				fmd["watered_today"] = true
				fcopy["meta"] = fmd
				if not bool(k.tile_map.update_placement(t_uid, fcopy)):
					return {"ok": false, "reason": "map_write_fenced"}
			if k.get("nook_miles") != null and k.nook_miles.has_method("record_stat"):
				k.nook_miles.call("record_stat", "flowers_watered", 1)
			k.villagers.life.record(k, "water", "给花朵浇了水", {"target_uid": t_uid, "cell": [f_cell.x, f_cell.y]}, [cid])
			k.villagers.life.effort(2)
			return {"ok": true, "target_kind": "flower", "op": "water", "target_uid": t_uid, "cell": [f_cell.x, f_cell.y]}

		var loc := _locate_furniture_target(k, t_uid, room_hint)
		if not bool(loc.get("found", false)):
			return {"ok": false, "reason": String(loc.get("reason", "target_not_found"))}
		var loc_kind := String(loc["location"])
		var loc_room := String(loc["room_id"])
		var item_d := loc["item"] as Dictionary
		var item_id := String(loc["item_id"])
		var meta_d := (loc["meta"] as Dictionary).duplicate(true)
		if _is_item_locked(item_d, meta_d):
			return {"ok": false, "reason": "furniture_locked"}
		if loc_kind == "outdoor" and (k.tile_map == null or bool(k.tile_map.get("write_fence"))):
			return {"ok": false, "reason": "map_write_fenced"}

		if t_kind == "habitat":
			if not IsleHabitatsScript.is_habitat(item_id, meta_d, k.db):
				return {"ok": false, "reason": "not_a_habitat"}
			meta_d = IsleHabitatsScript.init_habitat_meta(item_id, meta_d, k.db)
			var h_res: Dictionary = IsleHabitatsScript.feed(meta_d) if t_op == "feed" else IsleHabitatsScript.clean(meta_d)
			if not bool(h_res.get("ok", false)):
				return h_res
			if loc_kind == "home":
				if not bool(k.home.update_room_item_meta(loc_room, t_uid, meta_d)):
					return {"ok": false, "reason": "update_failed"}
			else:
				var upd_h := item_d.duplicate(true)
				upd_h["meta"] = meta_d
				if not bool(k.tile_map.update_placement(t_uid, upd_h)):
					return {"ok": false, "reason": "map_write_fenced"}
			if k.get("nook_miles") != null and k.nook_miles.has_method("record_stat"):
				k.nook_miles.call("record_stat", "habitat_care_actions", 1)
			var h_verb := "喂食了" if t_op == "feed" else "清洁了"
			k.villagers.life.record(k, "tend", h_verb + k.db.get_item_name(item_id), {
				"target_kind": "habitat",
				"op": t_op,
				"target_uid": t_uid,
				"location": loc_kind,
				"room": loc_room,
			}, [cid])
			return {
				"ok": true,
				"target_kind": "habitat",
				"op": t_op,
				"target_uid": t_uid,
				"item_id": item_id,
				"location": loc_kind,
				"room": loc_room,
				"activity_pct": int(h_res.get("activity_pct", 100)),
				"cleanliness_pct": int(h_res.get("cleanliness_pct", 100)),
			}

		# target_kind == "gyroid", op == "tune"
		if not IsleGyroidsScript.ALL_FAMILIES.has(item_id):
			return {"ok": false, "reason": "not_a_gyroid"}
		var gyr: Variant = k.get("gyroids")
		if gyr == null:
			gyr = IsleGyroidsScript.new()
		var cur_t: Dictionary = gyr.call("get_gyroid_tuning", meta_d) as Dictionary
		var new_meta: Dictionary = {}
		if not has_pat and not has_pitch and not has_muted:
			new_meta = gyr.call("cycle_gyroid_tuning", meta_d, "auto") as Dictionary
		else:
			var next_pat := pat_val if has_pat else int(cur_t.get("pattern_idx", 0))
			var next_pitch := pitch_val if has_pitch else int(cur_t.get("pitch_semi", 0))
			var next_muted := muted_val if has_muted else bool(cur_t.get("muted", false))
			new_meta = gyr.call("set_gyroid_tuning", meta_d, next_pat, next_pitch, next_muted) as Dictionary
		if loc_kind == "home":
			if not bool(k.home.update_room_item_meta(loc_room, t_uid, new_meta)):
				return {"ok": false, "reason": "update_failed"}
		else:
			var upd_g := item_d.duplicate(true)
			upd_g["meta"] = new_meta
			if not bool(k.tile_map.update_placement(t_uid, upd_g)):
				return {"ok": false, "reason": "map_write_fenced"}
		if k.get("nook_miles") != null and k.nook_miles.has_method("record_stat"):
			k.nook_miles.call("record_stat", "acoustic_jams", 1)
		k.villagers.life.record(k, "tend", "调校了" + k.db.get_item_name(item_id) + "的节拍音高", {
			"target_kind": "gyroid",
			"op": "tune",
			"target_uid": t_uid,
			"pattern_idx": int(new_meta.get("pattern_idx", 0)),
			"pitch_semi": int(new_meta.get("pitch_semi", 0)),
			"muted": bool(new_meta.get("muted", false)),
		}, [cid])
		return {
			"ok": true,
			"target_kind": "gyroid",
			"op": "tune",
			"target_uid": t_uid,
			"item_id": item_id,
			"location": loc_kind,
			"room": loc_room,
			"pattern_idx": int(new_meta.get("pattern_idx", 0)),
			"pitch_semi": int(new_meta.get("pitch_semi", 0)),
			"muted": bool(new_meta.get("muted", false)),
		}
	, _commit_req_id_for(cid, ctx), payload)

	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		if String(res.get("location", "")) == "home" and k.get("interior_stage") != null and bool(k.interior_stage.get("is_active")) and String(k.interior_stage.get("site_id")) == "home:player":
			k.interior_stage.reconcile(false)
		elif k.get("world_props") != null and k.world_props.has_method("sync_active_props"):
			var pc_t: Vector2i = k.get_player_cell()
			k.world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc_t.x, pc_t.y), 1, true)
		if k.get("player_actor") != null and is_instance_valid(k.player_actor):
			var bub_t := "music" if t_kind == "gyroid" else ("sparkle" if t_kind == "habitat" else "water")
			k.player_actor.show_pixel_bubble(bub_t, "", 2.4)
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return res


func _find_open_table_cell_for_dish(k: Node, room_id: String, dish_id: String, args: Dictionary) -> Dictionary:
	if k == null or k.get("home") == null or not k.home.rooms.has(room_id):
		return {"ok": false, "reason": "missing_room"}
	var rd: Dictionary = k.home.rooms[room_id] as Dictionary
	var r_items: Array = rd.get("items", []) as Array
	var mask_info: Dictionary = k.home.get_room_mask_info(room_id)
	var player_cell2 := Vector2i(99999, 99999)
	if k.get("interior_stage") != null and bool(k.interior_stage.get("is_active")) and String(k.interior_stage.get("site_id")) == "home:player" and String(k.interior_stage.get("room_id")) == room_id and k.get("player_actor") != null:
		var p_pos: Vector3 = k.player_actor.current_anchor_pos
		player_cell2 = IsleRoomLayoutScript.world_to_cell2(p_pos.x, p_pos.z)

	var rot_v: int = 0
	if args.has("rot") and args["rot"] != null:
		if not _is_int_like(args["rot"]):
			return {"ok": false, "reason": "invalid_params"}
		rot_v = posmod(int(args["rot"]), 360)

	if args.has("x2") and args["x2"] != null and args.has("z2") and args["z2"] != null:
		if not _is_int_like(args["x2"]) or not _is_int_like(args["z2"]):
			return {"ok": false, "reason": "invalid_params"}
		var ex2 := int(args["x2"])
		var ez2 := int(args["z2"])
		var chk_e := IsleRoomLayoutScript.can_place(r_items, mask_info, dish_id, ex2, ez2, rot_v, k.db, "", player_cell2)
		if not bool(chk_e.get("ok", false)):
			return chk_e
		var host_uid_e := String(chk_e.get("host_uid", ""))
		if not host_uid_e.is_empty():
			var host_it: Dictionary = k.home.find_room_item(room_id, host_uid_e)
			if k.home.is_room_item_occupied(room_id, host_it):
				return {"ok": false, "reason": "occupied"}
		return {"ok": true, "x2": ex2, "z2": ez2, "rot": rot_v, "player_cell2": player_cell2}

	var saw_any_table := false
	var saw_occupied_table := false
	for idx in range(r_items.size()):
		var it := r_items[idx] as Dictionary
		var tid := String(it.get("id", ""))
		if not IsleRoomLayoutScript.item_is_table_host(tid, k.db):
			continue
		saw_any_table = true
		var tbl_occupied: bool = k.home.is_room_item_occupied(room_id, it)
		if not tbl_occupied:
			for sj in k.home.surface_indices(r_items, idx, k.db):
				if k.home.is_room_item_occupied(room_id, r_items[sj] as Dictionary):
					tbl_occupied = true
					break
		if tbl_occupied:
			saw_occupied_table = true
			continue
		var fp := IsleRoomLayoutScript.get_item_footprint(tid, k.db, int(it.get("rot", 0)))
		var bx2 := int(it.get("x2", 0))
		var bz2 := int(it.get("z2", 0))
		for dz in range(fp.y):
			for dx in range(fp.x):
				var cx2 := bx2 + dx
				var cz2 := bz2 + dz
				var chk_s := IsleRoomLayoutScript.can_place(r_items, mask_info, dish_id, cx2, cz2, rot_v, k.db, "", player_cell2)
				if bool(chk_s.get("ok", false)) and String(chk_s.get("layer", "")) == "surface":
					return {"ok": true, "x2": cx2, "z2": cz2, "rot": rot_v, "player_cell2": player_cell2}
	if saw_occupied_table:
		return {"ok": false, "reason": "occupied"}
	if saw_any_table:
		return {"ok": false, "reason": "table_full"}
	return {"ok": false, "reason": "no_available_table"}


func _exec_share_meal(cid: String, args: Dictionary) -> Dictionary:
	## G1/G6 HERO consolidated dining verb:
	##   {op: "serve"|"eat"|"invite", room: String, slot_or_uid: String}
	## Routes through W0-5 atomic FIFO fresh_u, respects occupied seat/table locks, and enforces
	## off-duty Partner schedule (07:00-08:00, 20:00-22:00, or visiting home:player).
	var k := isle_kernel
	if k == null or k.get("villagers") == null or not k.villagers.manager_only or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	if typeof(args.get("op")) != TYPE_STRING or typeof(args.get("room")) != TYPE_STRING:
		return {"ok": false, "reason": "invalid_params"}
	var op_m := String(args["op"]).strip_edges().to_lower()
	var room_s := String(args["room"]).strip_edges()
	if not SHARE_MEAL_OPS.has(op_m):
		return {"ok": false, "reason": "invalid_params"}

	var raw_ref: Variant = args.get("slot_or_uid", "")
	var ref_s := ""
	if typeof(raw_ref) == TYPE_STRING:
		ref_s = String(raw_ref).strip_edges()
	elif _is_int_like(raw_ref):
		ref_s = str(int(raw_ref))
	else:
		return {"ok": false, "reason": "invalid_params"}

	if op_m != "invite":
		var prior := _precheck_persisted_receipt(k.session, cid, "agent_share_meal", ctx, payload)
		if bool(prior.get("found", false)):
			return prior.get("result", {"ok": false, "reason": "request_id_conflict"})

	if cid != "clover":
		return {"ok": false, "reason": "wrong_role"}
	var g_sm := _guard_state_for_verb(cid, "share_meal")
	if not bool(g_sm.get("ok", false)):
		return g_sm
	var rdy := _require_hero_ready(cid, true)
	if not bool(rdy.get("ok", false)):
		return rdy

	var stage_m: Variant = k.get("interior_stage")
	var is_indoor := stage_m != null and bool(stage_m.get("is_active"))
	var is_outdoor_room := (room_s == "outdoors")
	if is_outdoor_room and is_indoor:
		return {"ok": false, "reason": "must_be_outdoors"}
	if not is_outdoor_room and not room_s.is_empty():
		if is_indoor and (String(stage_m.get("site_id")) != "home:player" or String(stage_m.get("room_id")) != room_s):
			return {"ok": false, "reason": "wrong_location"}
		if k.get("home") == null or not (k.home.get_unlocked_rooms() as Array).has(room_s):
			return {"ok": false, "reason": "room_locked"}

	var cm: Variant = _get_companion_moment(k)

	# 1. Pure-runtime invite (0 save writes; respects online 45s TTL & offline 07:00-08:00 / 20:00-22:00 / visiting home:player!)
	if op_m == "invite":
		var dining_info: Dictionary = {}
		if is_outdoor_room:
			var b_pid := ref_s
			var b_item := ""
			if not b_pid.is_empty() and k.get("tile_map") != null and k.tile_map.placements.has(b_pid):
				var bp: Dictionary = k.tile_map.placements[b_pid] as Dictionary
				var p_dishes: Array = IsleFoodEcologyScript.get_picnic_dishes(bp)
				if not p_dishes.is_empty():
					b_item = String((p_dishes[0] as Dictionary).get("id", ""))
			dining_info = {
				"source_kind": "picnic",
				"site_id": "outdoors",
				"room_id": "",
				"picnic_pid": b_pid,
				"item_id": b_item,
			}
		else:
			var use_room := room_s if not room_s.is_empty() else (String(stage_m.get("room_id")) if is_indoor else "main")
			var dish_iid := ""
			if not ref_s.is_empty() and k.get("home") != null:
				var found_di: Dictionary = k.home.find_room_item(use_room, ref_s)
				if not found_di.is_empty():
					dish_iid = String(found_di.get("id", ""))
			dining_info = {
				"source_kind": "table",
				"site_id": "home:player",
				"room_id": use_room,
				"dish_uid": ref_s,
				"item_id": dish_iid,
			}
		var inv_res: Dictionary = cm.call("invite_partner_to_dine", k, dining_info) as Dictionary
		inv_res["op"] = "invite"
		inv_res["runtime_only"] = true
		return inv_res

	if ref_s.is_empty():
		return {"ok": false, "reason": "invalid_params"}
	if _is_session_read_only(k):
		return {"ok": false, "reason": "read_only_session"}

	var weather_id := String(k.call("_resolve_live_weather_id")) if k.has_method("_resolve_live_weather_id") else ""
	var is_rain := bool(k.call("is_currently_raining")) if k.has_method("is_currently_raining") else false

	# 2. Serve dish (W0-5 atomic FIFO fresh_u + occupied lock checks)
	if op_m == "serve":
		var s_res: Dictionary = k.session.commit_op(cid, "agent_share_meal", func() -> Dictionary:
			if is_outdoor_room:
				if k.tile_map == null or bool(k.tile_map.get("write_fence")):
					return {"ok": false, "reason": "map_write_fenced"}
				var basket_pid := String(args.get("picnic_pid", "")).strip_edges()
				var slot_str := ref_s
				if ":" in ref_s:
					var sp := ref_s.split(":", false, 1)
					basket_pid = String(sp[0]).strip_edges()
					slot_str = String(sp[1]).strip_edges()
				if not slot_str.is_valid_int():
					return {"ok": false, "reason": "invalid_params"}
				var s_idx := int(slot_str)
				if basket_pid.is_empty():
					for pk in k.tile_map.placements.keys():
						var pv := k.tile_map.placements[pk] as Dictionary
						if IsleFoodEcologyScript.is_picnic_basket(String(pv.get("item_id", pv.get("id", "")))):
							basket_pid = String(pk)
							break
				if basket_pid.is_empty() or not k.tile_map.placements.has(basket_pid):
					return {"ok": false, "reason": "basket_unavailable"}
				var basket: Dictionary = (k.tile_map.placements[basket_pid] as Dictionary).duplicate(true)
				var b_meta: Dictionary = (basket.get("meta", {}) as Dictionary) if basket.get("meta") is Dictionary else {}
				if _is_item_locked(basket, b_meta):
					return {"ok": false, "reason": "furniture_locked"}
				if s_idx == k.pockets.equipped_slot:
					return {"ok": false, "reason": "protected"}
				var sr := IsleFoodEcologyScript.serve_dish_to_picnic(basket, s_idx, k.pockets, k.db, cid, false)
				if not bool(sr.get("ok", false)):
					return sr
				if not bool(k.tile_map.update_placement(basket_pid, basket)):
					return {"ok": false, "reason": "map_write_fenced"}
				var d_ent: Dictionary = sr.get("dish", {}) as Dictionary
				k.villagers.life.record(k, "dine", "将" + k.db.get_item_name(String(d_ent.get("id", ""))) + "摆进了野餐篮", {
					"op": "serve",
					"picnic_pid": basket_pid,
					"item_id": String(d_ent.get("id", "")),
				}, [cid])
				return {
					"ok": true,
					"op": "serve",
					"source_kind": "picnic",
					"room": "outdoors",
					"picnic_pid": basket_pid,
					"dish_index": int(sr.get("dish_index", 0)),
					"item_id": String(d_ent.get("id", "")),
					"served_portions": IsleFoodEcologyScript.DEFAULT_SERVED_PORTIONS,
				}

			if room_s.is_empty():
				return {"ok": false, "reason": "invalid_params"}
			# Case A: existing placed room item UID -> stamp served_portions=2 (respecting occupied & locked)
			var existing_it: Dictionary = k.home.find_room_item(room_s, ref_s)
			if not existing_it.is_empty():
				var ex_meta: Dictionary = (existing_it.get("meta", {}) as Dictionary).duplicate(true) if existing_it.get("meta") is Dictionary else {}
				if _is_item_locked(existing_it, ex_meta) or bool(ex_meta.get("keepsake", false)):
					return {"ok": false, "reason": "protected"}
				if k.home.is_room_item_occupied(room_s, existing_it):
					return {"ok": false, "reason": "occupied"}
				var r_chk_items: Array = (k.home.rooms[room_s] as Dictionary).get("items", []) as Array
				for ti in range(r_chk_items.size()):
					var tbl_c := r_chk_items[ti] as Dictionary
					if String(tbl_c.get("uid", "")) == ref_s:
						continue
					if IsleRoomLayoutScript.item_is_table_host(String(tbl_c.get("id", "")), k.db) and k.home.is_room_item_occupied(room_s, tbl_c):
						for sj_c in k.home.surface_indices(r_chk_items, ti, k.db):
							if String((r_chk_items[sj_c] as Dictionary).get("uid", "")) == ref_s:
								return {"ok": false, "reason": "occupied"}
				var ex_iid := String(existing_it.get("id", ""))
				if ex_iid == "spoiled_food" or not IsleFoodEcologyScript.is_dish_item(ex_iid, k.db):
					return {"ok": false, "reason": "not_dish"}
				var served_m := IsleFoodEcologyScript.make_served_dish_meta(ex_iid, ex_meta, cid, IsleFoodEcologyScript.DEFAULT_SERVED_PORTIONS, k.db)
				if not bool(k.home.update_room_item_meta(room_s, ref_s, served_m)):
					return {"ok": false, "reason": "update_failed"}
				k.villagers.life.record(k, "dine", "将" + k.db.get_item_name(ex_iid) + "端上了餐桌", {
					"op": "serve",
					"room": room_s,
					"dish_uid": ref_s,
					"item_id": ex_iid,
				}, [cid])
				return {
					"ok": true,
					"op": "serve",
					"source_kind": "table",
					"room": room_s,
					"dish_uid": ref_s,
					"item_id": ex_iid,
					"served_portions": IsleFoodEcologyScript.DEFAULT_SERVED_PORTIONS,
				}

			# Case B: pocket slot index -> W0-5 atomic FIFO fresh_u placement onto unoccupied table
			if not ref_s.is_valid_int():
				return {"ok": false, "reason": "dish_not_found"}
			var p_slot := int(ref_s)
			var p_it: Dictionary = k.pockets.get_slot(p_slot)
			if p_it.is_empty():
				return {"ok": false, "reason": "empty_slot"}
			if Living.Life.protected(p_it) or p_slot == k.pockets.equipped_slot:
				return {"ok": false, "reason": "protected"}
			var p_iid := String(p_it.get("id", ""))
			if p_iid == "spoiled_food" or not IsleFoodEcologyScript.is_dish_item(p_iid, k.db):
				return {"ok": false, "reason": "not_dish"}
			var spot := _find_open_table_cell_for_dish(k, room_s, p_iid, args)
			if not bool(spot.get("ok", false)):
				return spot
			var op_place := {
				"kind": "place",
				"room_id": room_s,
				"source": "pocket",
				"source_idx": p_slot,
				"x2": int(spot["x2"]),
				"z2": int(spot["z2"]),
				"rot": int(spot["rot"]),
				"meta_patch": {
					"served_portions": IsleFoodEcologyScript.DEFAULT_SERVED_PORTIONS,
					"cooked_by": cid,
				},
			}
			var pl_res: Dictionary = k.home.apply_interior_op(op_place, k.pockets, k.db, spot["player_cell2"] as Vector2i, k.tile_map, k.nook_miles)
			if not bool(pl_res.get("ok", false)):
				return pl_res
			var placed_rec: Dictionary = pl_res.get("placed", {}) as Dictionary
			var dish_uid := String(placed_rec.get("uid", ""))
			var pl_meta: Dictionary = (placed_rec.get("meta", {}) as Dictionary) if placed_rec.get("meta") is Dictionary else {}
			k.villagers.life.record(k, "dine", "将" + k.db.get_item_name(p_iid) + "端上了餐桌", {
				"op": "serve",
				"room": room_s,
				"dish_uid": dish_uid,
				"item_id": p_iid,
			}, [cid])
			return {
				"ok": true,
				"op": "serve",
				"source_kind": "table",
				"room": room_s,
				"dish_uid": dish_uid,
				"item_id": p_iid,
				"served_portions": IsleFoodEcologyScript.DEFAULT_SERVED_PORTIONS,
				"fresh_u": (pl_meta.get("fresh_u", []) as Array).duplicate() if pl_meta.get("fresh_u") is Array else [],
			}
		, _commit_req_id_for(cid, ctx), payload)

		if bool(s_res.get("ok", false)) and not bool(s_res.get("replayed", false)):
			var d_start: Dictionary = cm.call("start_shared_dining", k, {
				"source_kind": String(s_res.get("source_kind", "table")),
				"site_id": "outdoors" if is_outdoor_room else "home:player",
				"room_id": "" if is_outdoor_room else room_s,
				"dish_uid": String(s_res.get("dish_uid", "")),
				"picnic_pid": String(s_res.get("picnic_pid", "")),
				"dish_index": int(s_res.get("dish_index", 0)),
				"item_id": String(s_res.get("item_id", "")),
			}) as Dictionary
			s_res["dining"] = d_start.get("dining", {})
			if not is_outdoor_room and is_indoor and String(stage_m.get("site_id")) == "home:player":
				stage_m.reconcile(false)
			if k.get("player_actor") != null and is_instance_valid(k.player_actor):
				k.play_actor_interaction(k.player_actor, "place_item")
			if k.get("ui_root") != null:
				k.ui_root.refresh_all_views()
		return s_res

	# 3. Eat 1 served portion (tabletop, picnic basket, or pocket fallback)
	var e_res: Dictionary = k.session.commit_op(cid, "agent_share_meal", func() -> Dictionary:
		var eco: Variant = k.get("food_ecology")
		if eco == null:
			eco = IsleFoodEcologyScript.new()
		if is_outdoor_room:
			if k.tile_map == null or bool(k.tile_map.get("write_fence")):
				return {"ok": false, "reason": "map_write_fenced"}
			var b_pid := ref_s
			var d_idx := int(args.get("dish_index", -1)) if _is_int_like(args.get("dish_index", -1)) else -1
			if ":" in ref_s:
				var sp_e := ref_s.split(":", false, 1)
				b_pid = String(sp_e[0]).strip_edges()
				if String(sp_e[1]).strip_edges().is_valid_int():
					d_idx = int(String(sp_e[1]).strip_edges())
			if not k.tile_map.placements.has(b_pid):
				return {"ok": false, "reason": "picnic_missing"}
			var basket_e: Dictionary = (k.tile_map.placements[b_pid] as Dictionary).duplicate(true)
			var bm_e: Dictionary = (basket_e.get("meta", {}) as Dictionary) if basket_e.get("meta") is Dictionary else {}
			if _is_item_locked(basket_e, bm_e):
				return {"ok": false, "reason": "furniture_locked"}
			var taste_r: Dictionary = eco.call("taste_picnic_dish", basket_e, d_idx, cid, k.db, weather_id, is_rain) as Dictionary
			if not bool(taste_r.get("ok", false)):
				return taste_r
			if not bool(k.tile_map.update_placement(b_pid, basket_e)):
				return {"ok": false, "reason": "map_write_fenced"}
			var piid := String(taste_r.get("item_id", ""))
			var pts_p := maxi(1, int(k.db.get_edible_stamina(piid)))
			k.villagers.life.fullness = minf(100.0, float(k.villagers.life.fullness) + 24.0 + 8.0 * float(pts_p))
			k.villagers.life.energy = minf(100.0, float(k.villagers.life.energy) + 3.0 * float(pts_p))
			if k.get("nook_miles") != null and k.nook_miles.has_method("record_stat"):
				k.nook_miles.call("record_stat", "shared_meals", 1)
			k.villagers.life.record(k, "dine", "在野餐篮旁品尝了" + k.db.get_item_name(piid), {
				"op": "eat",
				"source_kind": "picnic",
				"picnic_pid": b_pid,
				"item_id": piid,
				"remaining_portions": int(taste_r.get("remaining_portions", 0)),
			}, [cid])
			taste_r["op"] = "eat"
			taste_r["room"] = "outdoors"
			return taste_r

		if room_s.is_empty():
			return {"ok": false, "reason": "invalid_params"}
		var rd_e: Dictionary = k.home.rooms[room_s] as Dictionary
		var r_items_e: Array = rd_e.get("items", []) as Array
		var found_i := -1
		for i in range(r_items_e.size()):
			if String((r_items_e[i] as Dictionary).get("uid", "")) == ref_s:
				found_i = i
				break
		if found_i >= 0:
			var dish_rec: Dictionary = (r_items_e[found_i] as Dictionary).duplicate(true)
			var dm_e: Dictionary = (dish_rec.get("meta", {}) as Dictionary) if dish_rec.get("meta") is Dictionary else {}
			if _is_item_locked(dish_rec, dm_e):
				return {"ok": false, "reason": "furniture_locked"}
			var occ_by := String(dm_e.get("occupied_by", "")).strip_edges()
			if not occ_by.is_empty() and occ_by != cid:
				return {"ok": false, "reason": "occupied"}
			var eat_r: Dictionary = eco.call("consume_served_dish_portion", dish_rec, cid, k.db, weather_id, is_rain) as Dictionary
			if not bool(eat_r.get("ok", false)):
				return eat_r
			if bool(eat_r.get("depleted", false)):
				r_items_e.remove_at(found_i)
			else:
				r_items_e[found_i] = dish_rec
			rd_e["items"] = r_items_e
			k.home.rooms[room_s] = rd_e
			var diid := String(eat_r.get("item_id", ""))
			var pts_t := maxi(1, int(k.db.get_edible_stamina(diid)))
			k.villagers.life.fullness = minf(100.0, float(k.villagers.life.fullness) + 24.0 + 8.0 * float(pts_t))
			k.villagers.life.energy = minf(100.0, float(k.villagers.life.energy) + 3.0 * float(pts_t))
			if k.get("nook_miles") != null and k.nook_miles.has_method("record_stat"):
				k.nook_miles.call("record_stat", "shared_meals", 1)
			k.villagers.life.record(k, "dine", "品尝了" + k.db.get_item_name(diid), {
				"op": "eat",
				"source_kind": "table",
				"room": room_s,
				"dish_uid": ref_s,
				"item_id": diid,
				"remaining_portions": int(eat_r.get("remaining_portions", 0)),
			}, [cid])
			eat_r["op"] = "eat"
			eat_r["room"] = room_s
			eat_r["dish_uid"] = ref_s
			return eat_r

		if ref_s.is_valid_int():
			var p_slot_e := int(ref_s)
			var p_it_e: Dictionary = k.pockets.get_slot(p_slot_e)
			if p_it_e.is_empty():
				return {"ok": false, "reason": "empty_slot"}
			var pe_res: Dictionary = k.villagers.life.eat(k, p_slot_e, p_it_e, true)
			if bool(pe_res.get("ok", false)):
				pe_res["op"] = "eat"
				pe_res["room"] = room_s
				if k.get("nook_miles") != null and k.nook_miles.has_method("record_stat"):
					k.nook_miles.call("record_stat", "shared_meals", 1)
			return pe_res
		return {"ok": false, "reason": "dish_not_found"}
	, _commit_req_id_for(cid, ctx), payload)

	if bool(e_res.get("ok", false)) and not bool(e_res.get("replayed", false)):
		if int(e_res.get("remaining_portions", 1)) <= 0 and cm.has_method("has_active_dining") and bool(cm.call("has_active_dining")):
			var ad_d: Dictionary = cm.call("get_active_dining") as Dictionary
			if String(ad_d.get("dish_uid", "")) == ref_s or String(ad_d.get("picnic_pid", "")) == ref_s:
				cm.set("active_dining", {})
		if not is_outdoor_room and is_indoor and String(stage_m.get("site_id")) == "home:player":
			stage_m.reconcile(false)
		if k.get("player_actor") != null and is_instance_valid(k.player_actor):
			var eat_iid := String(e_res.get("item_id", ""))
			k.play_actor_interaction(k.player_actor, "eat_item", Vector3.ZERO, eat_iid, "", "eat")
			k.player_actor.show_pixel_bubble("tea", "", 2.6)
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return e_res


func _exec_social_cue(cid: String, args: Dictionary) -> Dictionary:
	## G1/G4 SHARED social cue verb:
	##   {op: "show"|"invite"|"respond"|"frame_photo", ref_uid?: String, accept?: bool, note?: String, wall_mount?: bool}
	## - show/invite/respond: STRICTLY pure runtime (0 save writes).
	## - frame_photo: HERO atomic commit with sell_price: 0 and NO "unsellable" tag.
	var k := isle_kernel
	if k == null or k.get("villagers") == null or not k.villagers.manager_only or cid not in ["clover", "starter_uchi"] or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	if typeof(args.get("op")) != TYPE_STRING:
		return {"ok": false, "reason": "invalid_params"}
	var op_s := String(args["op"]).strip_edges().to_lower()
	if not SOCIAL_CUE_OPS.has(op_s):
		return {"ok": false, "reason": "invalid_params"}
	if args.has("ref_uid") and args["ref_uid"] != null and typeof(args["ref_uid"]) != TYPE_STRING:
		return {"ok": false, "reason": "invalid_params"}
	if args.has("note") and args["note"] != null and typeof(args["note"]) != TYPE_STRING:
		return {"ok": false, "reason": "invalid_params"}
	if args.has("accept") and args["accept"] != null and typeof(args["accept"]) != TYPE_BOOL:
		return {"ok": false, "reason": "invalid_params"}
	if args.has("wall_mount") and args["wall_mount"] != null and typeof(args["wall_mount"]) != TYPE_BOOL:
		return {"ok": false, "reason": "invalid_params"}

	var ref_uid := String(args.get("ref_uid", "")).strip_edges()
	var clean_note := sanitize_speech_text(String(args.get("note", "")), 80)
	var cm: Variant = _get_companion_moment(k)

	# Pure-runtime social cues (0 save writes!)
	if op_s in ["show", "invite", "respond"]:
		var g_sc := _guard_state_for_verb(cid, "social_cue")
		if not bool(g_sc.get("ok", false)):
			return g_sc
		if op_s == "show":
			if cid == "clover":
				var trig_kind := ref_uid if IsleCompanionMomentScript.TRIGGER_KINDS.has(ref_uid) else "woodcraft"
				var show_payload := {
					"item_id": ref_uid,
					"uid": ref_uid,
					"note": clean_note,
					"record_photo_fact": false,
				}
				var m_res: Dictionary = cm.call("trigger_show_and_tell", k, trig_kind, show_payload, true) as Dictionary
				if bool(m_res.get("ok", false)):
					return {
						"ok": true,
						"op": "show",
						"runtime_only": true,
						"moment": m_res.get("moment", {}),
						"ref_uid": ref_uid,
					}
			var act_s := _find_actor(cid)
			if act_s != null:
				if act_s.has_method("play_tool_action"):
					act_s.call("play_tool_action", "present_item")
				act_s.show_pixel_bubble("sparkle", "", 2.8)
			return {
				"ok": true,
				"op": "show",
				"runtime_only": true,
				"actor": cid,
				"ref_uid": ref_uid,
				"note": clean_note,
			}

		if op_s == "invite":
			if cid == "clover":
				var inv_r: Dictionary = cm.call("request_partner_invite", k, "show_and_tell", {
					"uid": ref_uid,
					"item_id": ref_uid,
					"note": clean_note,
				}) as Dictionary
				inv_r["op"] = "invite"
				inv_r["runtime_only"] = true
				return inv_r
			var act_i := _find_actor(cid)
			if act_i != null:
				act_i.show_pixel_bubble("heart", "", 2.6)
				act_i.trigger_greet_hop()
			return {
				"ok": true,
				"op": "invite",
				"runtime_only": true,
				"from": cid,
				"to": "clover",
				"ref_uid": ref_uid,
				"note": clean_note,
			}

		# op_s == "respond"
		if not args.has("accept") or typeof(args["accept"]) != TYPE_BOOL:
			return {"ok": false, "reason": "invalid_params"}
		if cid != "starter_uchi":
			return {"ok": false, "reason": "wrong_role"}
		var resp_r: Dictionary = cm.call("respond_to_partner_invite", k, ref_uid, bool(args["accept"]), clean_note) as Dictionary
		resp_r["op"] = "respond"
		resp_r["runtime_only"] = true
		return resp_r

	# op_s == "frame_photo": atomic commit with sell_price == 0 and NO "unsellable" tag
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_social_cue_frame_photo", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	if cid != "clover":
		return {"ok": false, "reason": "wrong_role"}
	var g_fp := _guard_state_for_verb(cid, "social_cue")
	if not bool(g_fp.get("ok", false)):
		return g_fp
	if _is_session_read_only(k):
		return {"ok": false, "reason": "read_only_session"}
	var rdy_fp := _require_hero_ready(cid, true)
	if not bool(rdy_fp.get("ok", false)):
		return rdy_fp
	if ref_uid.is_empty() or _has_invalid_path_chars(ref_uid):
		return {"ok": false, "reason": "invalid_photo_ref"}

	var wall_mount := bool(args.get("wall_mount", false))
	var p_file := ref_uid if ref_uid.begins_with("user://") else ("%s/%s" % [IslePhotoAlbumModalScript.DEFAULT_PHOTOS_DIR, ref_uid.get_file()])
	var dt_fp: Dictionary = k.clock.get_datetime() if k.get("clock") != null else {}
	var photo_meta := {
		"schema": "mai_valley_photo_v2",
		"filename": p_file.get_file(),
		"photo_file": p_file,
		"local_date": "%04d-%02d-%02d" % [int(dt_fp.get("year", 2026)), int(dt_fp.get("month", 1)), int(dt_fp.get("day", 1))],
		"local_hm": "%02d:%02d" % [int(dt_fp.get("hour", 10)), int(dt_fp.get("minute", 0))],
		"island_name": String(k.onboarding.island_name) if k.get("onboarding") != null else "",
		"subjects": [],
		"is_duo_shot": false,
		"site": String(k.interior_stage.site_id) if (k.get("interior_stage") != null and bool(k.interior_stage.get("is_active"))) else "outdoors",
		"room": String(k.interior_stage.room_id) if (k.get("interior_stage") != null and bool(k.interior_stage.get("is_active"))) else "",
		"weather": "",
	}
	var sidecar_path := p_file.get_basename() + ".json"
	if FileAccess.file_exists(sidecar_path):
		var sc_parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(sidecar_path))
		if sc_parsed is Dictionary:
			var sc_d := sc_parsed as Dictionary
			for sk_p in ["schema", "local_date", "local_hm", "island_name", "subjects", "is_duo_shot", "site", "room", "weather"]:
				if sc_d.has(sk_p):
					photo_meta[sk_p] = sc_d[sk_p]

	var frame_item := IslePhotoAlbumModalScript.build_keepsake_frame_item(photo_meta, wall_mount)
	var frame_iid := String(frame_item.get("item_id", IslePhotoAlbumModalScript.FRAME_ITEM_TABLETOP))
	if k.db == null or not k.db.has_item(frame_iid):
		return {"ok": false, "reason": "unknown_item"}
	if int(k.db.get_sell_price(frame_iid)) != 0 or k.db.item_has_tag(frame_iid, "unsellable"):
		return {"ok": false, "reason": "invalid_keepsake_contract"}
	var frame_meta: Dictionary = (frame_item.get("meta", {}) as Dictionary).duplicate(true)
	frame_meta["keepsake"] = true
	frame_meta.erase("unsellable")
	if not clean_note.is_empty():
		frame_meta["caption"] = clean_note

	var fp_res: Dictionary = k.session.commit_op(cid, "agent_social_cue_frame_photo", func() -> Dictionary:
		var dest := ""
		if k.pockets != null and bool(k.pockets.can_add(frame_iid, 1, "", frame_meta)):
			var add_r: Dictionary = k.pockets.add_item(frame_iid, 1, -1, "", frame_meta)
			if not bool(add_r.get("ok", false)):
				return add_r
			dest = "pockets"
		elif k.home != null and k.home.has_method("can_store_item") and bool(k.home.can_store_item(frame_iid, 1, "", frame_meta, k.db)):
			k.home.call("_append_or_merge_storage", frame_iid, 1, 0, "", frame_meta, k.db)
			dest = "home_storage"
		else:
			return {"ok": false, "reason": "pocket_and_storage_full"}
		k.villagers.life.record(k, "keepsake", "装裱了一张纪念相框", {
			"item_id": frame_iid,
			"photo_file": p_file,
			"wall_mount": wall_mount,
			"delivered_to": dest,
		}, ["clover"])
		return {
			"ok": true,
			"op": "frame_photo",
			"item_id": frame_iid,
			"sell_price": 0,
			"wall_mount": wall_mount,
			"delivered_to": dest,
			"meta": frame_meta.duplicate(true),
		}
	, _commit_req_id_for(cid, ctx), payload)

	if bool(fp_res.get("ok", false)) and not bool(fp_res.get("replayed", false)):
		if k.get("player_actor") != null and is_instance_valid(k.player_actor):
			k.player_actor.show_pixel_bubble("heart", "", 2.6)
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return fp_res


func _exec_sketch_studio(cid: String, args: Dictionary) -> Dictionary:
	## G11 SHARED woodcraft sketch collaboration verb:
	##   {op: "inspect"|"comment"|"revise"|"craft", sketch_id: String, expected_rev?: int, note?: String, delta?: Dictionary}
	## - inspect: purely read-only physical telemetry (analyze_sketch_telemetry, 0 save writes).
	## - comment/revise: optimistic concurrency lock via expected_rev; revise builds non-destructive S0-S7 child (<=2/parent).
	## - craft: HERO only, validates workbench proximity & real materials.
	var k := isle_kernel
	if k == null or k.get("villagers") == null or not k.villagers.manager_only or cid not in ["clover", "starter_uchi"] or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ugc: Variant = k.get("ugc_registry")
	if ugc == null:
		return {"ok": false, "reason": "ugc_registry_unavailable"}
	if typeof(args.get("op")) != TYPE_STRING:
		return {"ok": false, "reason": "invalid_params"}
	var op_sk := String(args["op"]).strip_edges().to_lower()
	if not SKETCH_STUDIO_OPS.has(op_sk):
		return {"ok": false, "reason": "invalid_params"}
	if args.has("sketch_id") and args["sketch_id"] != null and typeof(args["sketch_id"]) != TYPE_STRING:
		return {"ok": false, "reason": "invalid_params"}
	var sketch_id := String(args.get("sketch_id", "")).strip_edges()
	if op_sk != "inspect" and sketch_id.is_empty():
		return {"ok": false, "reason": "invalid_params"}
	var has_exp_rev := args.has("expected_rev") and args["expected_rev"] != null
	var exp_rev := -1
	if has_exp_rev:
		if not _is_int_like(args["expected_rev"]) or int(args["expected_rev"]) < 1:
			return {"ok": false, "reason": "invalid_params"}
		exp_rev = int(args["expected_rev"])
	if args.has("note") and args["note"] != null and typeof(args["note"]) != TYPE_STRING:
		return {"ok": false, "reason": "invalid_params"}
	if args.has("delta") and args["delta"] != null and not (args["delta"] is Dictionary):
		return {"ok": false, "reason": "invalid_params"}

	# 1. Purely read-only physical telemetry (0 save writes, works even in read_only!)
	if op_sk == "inspect":
		if sketch_id.is_empty():
			return {
				"ok": true,
				"op": "inspect",
				"dry_run": true,
				"sketch_cap": int(ugc.call("get_sketch_cap")),
				"sketches": ugc.call("list_woodcraft_sketches") as Array,
			}
		var sk_i: Dictionary = ugc.call("get_woodcraft_sketch", sketch_id) as Dictionary
		if sk_i.is_empty():
			return {"ok": false, "reason": "sketch_not_found"}
		var telem := IsleCustomWoodcraftScript.analyze_sketch_telemetry(sk_i, k.db)
		return {
			"ok": true,
			"op": "inspect",
			"dry_run": true,
			"sketch_id": sketch_id,
			"rev": maxi(1, int(sk_i.get("rev", 1))),
			"sketch": sk_i,
			"child_revisions": ugc.call("list_child_revisions", sketch_id) as Array,
			"telemetry": telem,
		}

	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var op_tx := "agent_sketch_studio_" + op_sk
	var prior := _precheck_persisted_receipt(k.session, cid, op_tx, ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	if op_sk == "craft" and cid != "clover":
		return {"ok": false, "reason": "wrong_role"}
	var g_sk := _guard_state_for_verb(cid, "sketch_studio")
	if not bool(g_sk.get("ok", false)):
		return g_sk
	if _is_session_read_only(k):
		return {"ok": false, "reason": "read_only_session"}

	var dk := int(k.clock.get_current_day_key()) if k.get("clock") != null else 0
	var note_s := String(args.get("note", "")).strip_edges()
	var delta_in: Dictionary = (args.get("delta", {}) as Dictionary).duplicate(true) if args.get("delta") is Dictionary else {}
	var author_disp := String(k.onboarding.player_name) if (cid == "clover" and k.get("onboarding") != null) else (String(k.db.get_npc_name(cid)) if k.get("db") != null else cid)
	var ns_ref: Variant = k.get("nook_stop")
	var glaze_ok := bool(ns_ref.call("has_woodcraft_glaze_pack")) if (ns_ref != null and ns_ref.has_method("has_woodcraft_glaze_pack")) else false

	# 2. Comment with rev OCC lock
	if op_sk == "comment":
		if note_s.is_empty():
			return {"ok": false, "reason": "empty_critique_note"}
		var pin_kind := String(delta_in.get("pin_kind", "general")).strip_edges()
		var pin_ref: Variant = delta_in.get("pin_ref", "")
		var c_res: Dictionary = k.session.commit_op(cid, op_tx, func() -> Dictionary:
			var ar: Dictionary = ugc.call("add_sketch_critique_note", sketch_id, cid, note_s, exp_rev, dk, pin_kind, pin_ref) as Dictionary
			if bool(ar.get("ok", false)):
				ar["op"] = "comment"
				k.villagers.life.record(k, "sketch", "为木工草图留下了批注", {"sketch_id": sketch_id, "rev": int(ar.get("rev", 1))}, [cid])
			return ar
		, _commit_req_id_for(cid, ctx), payload)
		if bool(c_res.get("ok", false)) and not bool(c_res.get("replayed", false)) and k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
		return c_res

	# 3. Revise: non-destructive child sketch passing S0-S7 (<=2 children/parent) + OCC expected_rev
	if op_sk == "revise":
		if has_exp_rev:
			delta_in["expected_rev"] = exp_rev
		if not note_s.is_empty() and not delta_in.has("note"):
			delta_in["note"] = note_s
		var cat_r := _resolve_valley_catalog(k)
		var r_res: Dictionary = k.session.commit_op(cid, op_tx, func() -> Dictionary:
			var rv: Dictionary = IsleCustomWoodcraftScript.revise_sketch(sketch_id, delta_in, cid, ugc, cat_r, dk, k.db, author_disp, glaze_ok)
			if bool(rv.get("ok", false)):
				rv["op"] = "revise"
				k.villagers.life.record(k, "sketch", "为木工草图提交了修订方案", {
					"parent_sketch_id": sketch_id,
					"sketch_id": String(rv.get("sketch_id", "")),
				}, [cid])
			return rv
		, _commit_req_id_for(cid, ctx), payload)
		if bool(r_res.get("ok", false)) and not bool(r_res.get("replayed", false)) and k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
		return r_res

	# 4. Craft (HERO only): validates workbench proximity, expected_rev OCC, S0-S7, and real pocket materials
	var rdy_c := _require_hero_ready(cid, true)
	if not bool(rdy_c.get("ok", false)):
		return rdy_c
	var sk_pre: Dictionary = ugc.call("get_woodcraft_sketch", sketch_id) as Dictionary
	if sk_pre.is_empty():
		return {"ok": false, "reason": "sketch_not_found"}
	if has_exp_rev:
		var cur_r := maxi(1, int(sk_pre.get("rev", 1)))
		if cur_r != exp_rev:
			return {"ok": false, "reason": "sketch_changed", "current_rev": cur_r}
	var at_wb := _has_nearby_crafting_station(k, "diy")
	if not at_wb:
		return {"ok": false, "reason": "station_not_nearby", "required_station": "workbench"}
	var cat_c := _resolve_valley_catalog(k)
	var override_nm := String(delta_in.get("name", "")).strip_edges()
	var cr_res: Dictionary = k.session.commit_op(cid, op_tx, func() -> Dictionary:
		var cr: Dictionary = IsleCustomWoodcraftScript.craft_sketch_item(
			sketch_id, ugc, cat_c, k.pockets, k.db, at_wb, "workbench",
			cid, author_disp, dk, override_nm, false, glaze_ok, k.get("nook_miles")
		)
		if bool(cr.get("ok", false)):
			cr["op"] = "craft"
			k.villagers.life.record(k, "diy", "按草图制作了「%s」" % String(cr.get("name", "")), {
				"sketch_id": sketch_id,
				"item_id": String(cr.get("item_id", "")),
			}, ["clover"])
			k.villagers.life.effort(2)
		return cr
	, _commit_req_id_for(cid, ctx), payload)
	if bool(cr_res.get("ok", false)) and not bool(cr_res.get("replayed", false)):
		var out_iid := String(cr_res.get("item_id", ""))
		ugc.call("publish_runtime_item", out_iid)
		if k.get("thumb_baker") != null and k.thumb_baker.has_method("queue_bake_item"):
			k.thumb_baker.call("queue_bake_item", out_iid, "")
		if k.get("player_actor") != null and is_instance_valid(k.player_actor):
			k.play_actor_interaction(k.player_actor, "craft_work", Vector3.ZERO, out_iid, "", "pickup")
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return cr_res


func _exec_curate_space(cid: String, args: Dictionary) -> Dictionary:
	## G10/G11 SHARED curation & spatial proposal verb with STRICT per-op role enforcement:
	##   - set_cabin_theme & advise_renovation: MANAGER (starter_uchi) ONLY
	##   - propose_room_layout: HERO (clover) ONLY
	##   - curate_exhibit & admire_exhibit: SHARED (exhibition stored ONLY in ugc_registry.exhibition, never IsleCabin)
	var k := isle_kernel
	if k == null or k.get("villagers") == null or not k.villagers.manager_only or cid not in ["clover", "starter_uchi"] or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ctx := _extract_req_ctx(args)
	var req_payload := args.duplicate(true)
	req_payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_curate_space", ctx, req_payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})

	if typeof(args.get("op")) != TYPE_STRING or not (args.get("payload") is Dictionary):
		return {"ok": false, "reason": "invalid_params"}
	var op_cs := String(args["op"]).strip_edges().to_lower()
	if not CURATE_SPACE_OPS.has(op_cs):
		return {"ok": false, "reason": "invalid_params"}
	var pay := (args["payload"] as Dictionary).duplicate(true)

	# STRICT role enforcement per operation
	if op_cs in ["set_cabin_theme", "advise_renovation"] and cid != "starter_uchi":
		return {"ok": false, "reason": "wrong_role"}
	if op_cs == "propose_room_layout" and cid != "clover":
		return {"ok": false, "reason": "wrong_role"}

	var g_cs := _guard_state_for_verb(cid, "curate_space")
	if not bool(g_cs.get("ok", false)):
		return g_cs
	if _is_session_read_only(k):
		return {"ok": false, "reason": "read_only_session"}

	var dk := int(k.clock.get_current_day_key()) if k.get("clock") != null else 0
	var hw_dk := maxi(dk, int(k.clock.get("high_water_day_key"))) if k.get("clock") != null else dk

	match op_cs:
		"curate_exhibit":
			var ugc_e: Variant = k.get("ugc_registry")
			if ugc_e == null:
				return {"ok": false, "reason": "ugc_registry_unavailable"}
			var slot_id := String(pay.get("slot_id", "")).strip_edges()
			if not IsleUgcRegistryScript.is_valid_exhibition_slot(slot_id):
				return {"ok": false, "reason": "invalid_exhibition_slot"}
			var sub_act := String(pay.get("action", "place")).strip_edges().to_lower()
			var containers := {"pockets": k.get("pockets"), "home": k.get("home"), "villagers": k.get("villagers")}
			if sub_act == "reclaim":
				var rec_res: Dictionary = k.session.commit_op(cid, "agent_curate_space", func() -> Dictionary:
					var rr: Dictionary = ugc_e.call("reclaim_exhibit", slot_id, cid, containers, bool(pay.get("prefer_storage", false))) as Dictionary
					if bool(rr.get("ok", false)):
						rr["op"] = "curate_exhibit"
						rr["action"] = "reclaim"
						k.villagers.life.record(k, "exhibition", "取回了展台展品", {"slot_id": slot_id}, [cid])
					return rr
				, _commit_req_id_for(cid, ctx), req_payload)
				if bool(rec_res.get("ok", false)) and not bool(rec_res.get("replayed", false)) and k.get("ui_root") != null:
					k.ui_root.refresh_all_views()
				return rec_res
			if sub_act != "place":
				return {"ok": false, "reason": "invalid_params"}

			var title_e := String(pay.get("placard_title", pay.get("title", "")))
			var note_e := String(pay.get("placard_note", pay.get("note", "")))
			var dt_e: Dictionary = k.clock.get_datetime() if k.get("clock") != null else {}
			var season_id_e: String = String(k.clock.call("get_season_id")) if (k.get("clock") != null and k.clock.has_method("get_season_id")) else "spring"
			var season_key_e := IsleUgcRegistryScript.compute_season_key(int(dt_e.get("year", 2026)), season_id_e)
			var offline_partner := (cid == "starter_uchi") and not is_resident_ai_online("starter_uchi")
			var design_id_e := String(pay.get("design_id", "")).strip_edges()
			if not design_id_e.is_empty():
				var de_res: Dictionary = k.session.commit_op(cid, "agent_curate_space", func() -> Dictionary:
					var dr: Dictionary = ugc_e.call(
						"curate_exhibit_design", slot_id, cid, design_id_e, k.get("designs"),
						title_e, note_e, dk, season_key_e, offline_partner, k.get("nook_miles"), k.get("wallet")
					) as Dictionary
					if bool(dr.get("ok", false)):
						dr["op"] = "curate_exhibit"
						k.villagers.life.record(k, "exhibition", "在展架展出了图案「%s」" % String(dr.get("placard_title", "")), {"slot_id": slot_id, "design_id": design_id_e}, [cid])
					return dr
				, _commit_req_id_for(cid, ctx), req_payload)
				if bool(de_res.get("ok", false)) and not bool(de_res.get("replayed", false)) and k.get("ui_root") != null:
					k.ui_root.refresh_all_views()
				return de_res

			var src_e := String(pay.get("source", "pocket" if cid == "clover" else "villager_inv")).strip_edges().to_lower()
			if src_e not in ["pocket", "storage", "villager_inv"]:
				return {"ok": false, "reason": "invalid_exhibit_source"}
			var raw_sref: Variant = pay.get("source_ref", pay.get("slot", null))
			if not _is_int_like(raw_sref):
				return {"ok": false, "reason": "invalid_params"}
			var sref_i := int(raw_sref)
			# Respect Life.protected & equipped slot before escrow move!
			if src_e == "pocket":
				if k.get("pockets") == null:
					return {"ok": false, "reason": "missing_pockets"}
				var pk_it: Dictionary = k.pockets.get_slot(sref_i)
				if not pk_it.is_empty() and (Living.Life.protected(pk_it) or sref_i == k.pockets.equipped_slot):
					return {"ok": false, "reason": "protected"}
			elif src_e == "storage":
				if k.get("home") == null or not (k.home.get("storage_items") is Array):
					return {"ok": false, "reason": "missing_storage"}
				var st_a: Array = k.home.get("storage_items") as Array
				if sref_i >= 0 and sref_i < st_a.size() and st_a[sref_i] is Dictionary:
					if Living.Life.protected(st_a[sref_i] as Dictionary):
						return {"ok": false, "reason": "protected"}
			elif src_e == "villager_inv":
				var ros_e: Dictionary = k.villagers.get("roster") as Dictionary
				if ros_e.has("starter_uchi") and ros_e["starter_uchi"] is Dictionary:
					var v_inv: Array = (ros_e["starter_uchi"] as Dictionary).get("inventory", []) as Array
					if sref_i >= 0 and sref_i < v_inv.size() and v_inv[sref_i] is Dictionary:
						if Living.Life.protected(v_inv[sref_i] as Dictionary):
							return {"ok": false, "reason": "protected"}

			var ce_res: Dictionary = k.session.commit_op(cid, "agent_curate_space", func() -> Dictionary:
				var cr: Dictionary = ugc_e.call(
					"curate_exhibit_item", slot_id, cid, src_e, sref_i, containers,
					title_e, note_e, dk, season_key_e, offline_partner, k.get("nook_miles"), k.get("wallet")
				) as Dictionary
				if bool(cr.get("ok", false)):
					cr["op"] = "curate_exhibit"
					k.villagers.life.record(k, "exhibition", "在展台展出了「%s」" % String(cr.get("placard_title", "")), {
						"slot_id": slot_id,
						"item_id": String(cr.get("item_id", "")),
					}, [cid])
				return cr
			, _commit_req_id_for(cid, ctx), req_payload)
			if bool(ce_res.get("ok", false)) and not bool(ce_res.get("replayed", false)) and k.get("ui_root") != null:
				k.ui_root.refresh_all_views()
			return ce_res

		"admire_exhibit":
			var ugc_a: Variant = k.get("ugc_registry")
			if ugc_a == null:
				return {"ok": false, "reason": "ugc_registry_unavailable"}
			var slot_a := String(pay.get("slot_id", "")).strip_edges()
			if not IsleUgcRegistryScript.is_valid_exhibition_slot(slot_a):
				return {"ok": false, "reason": "invalid_exhibition_slot"}
			var adm_res: Dictionary = k.session.commit_op(cid, "agent_curate_space", func() -> Dictionary:
				var ar: Dictionary = ugc_a.call("record_exhibit_admire", slot_a, cid) as Dictionary
				if bool(ar.get("ok", false)):
					ar["op"] = "admire_exhibit"
					k.villagers.life.record(k, "exhibition", "欣赏了展台作品「%s」" % String(ar.get("placard_title", "")), {"slot_id": slot_a}, [cid])
				return ar
			, _commit_req_id_for(cid, ctx), req_payload)
			if bool(adm_res.get("ok", false)) and not bool(adm_res.get("replayed", false)):
				var act_a := _find_actor(cid)
				if act_a != null:
					act_a.show_pixel_bubble("sparkle", "", 2.4)
			return adm_res

		"propose_room_layout":
			if k.get("home") == null or k.home.get("renovation") == null:
				return {"ok": false, "reason": "renovation_unavailable"}
			var rid_p := String(pay.get("room_id", pay.get("room", ""))).strip_edges()
			if rid_p.is_empty():
				return {"ok": false, "reason": "invalid_room_id"}
			var ops_v: Variant = pay.get("ops", [])
			if not (ops_v is Array):
				return {"ok": false, "reason": "invalid_params"}
			var ops_arr := ops_v as Array
			# Defense-in-depth Life.protected guard across live room items referenced by ops
			if k.home.rooms.has(rid_p):
				for op_v in ops_arr:
					if op_v is Dictionary:
						var op_d := op_v as Dictionary
						var u_ref := String(op_d.get("uid", "")).strip_edges()
						if not u_ref.is_empty():
							var live_it: Dictionary = k.home.find_room_item(rid_p, u_ref)
							if not live_it.is_empty() and Living.Life.protected(live_it):
								return {"ok": false, "reason": "protected_item_in_draft", "uid": u_ref}
			var title_r := String(pay.get("title", "房间布置草案"))
			var note_r := String(pay.get("note", ""))
			var finishes_r: Dictionary = (pay.get("finishes_preview", {}) as Dictionary) if pay.get("finishes_preview") is Dictionary else {}
			var draft_id_r := String(pay.get("draft_id", "")).strip_edges()
			var rl_res: Dictionary = k.session.commit_op(cid, "agent_curate_space", func() -> Dictionary:
				var dr: Dictionary = k.home.renovation.add_room_draft(
					"clover", rid_p, title_r, note_r, ops_arr, k.home, k.db, finishes_r, k.clock, draft_id_r
				)
				if bool(dr.get("ok", false)):
					dr["op"] = "propose_room_layout"
					var rd_rec: Dictionary = dr.get("room_draft", {}) as Dictionary
					k.villagers.life.record(k, "renovation_draft", "提交了房间布置草案「%s」" % String(rd_rec.get("title", title_r)), {
						"room_id": rid_p,
						"room_draft_id": String(rd_rec.get("id", "")),
					}, ["clover"])
				return dr
			, _commit_req_id_for(cid, ctx), req_payload)
			if bool(rl_res.get("ok", false)) and not bool(rl_res.get("replayed", false)) and k.get("ui_root") != null:
				k.ui_root.refresh_all_views()
			return rl_res

		"advise_renovation":
			if k.get("home") == null or k.home.get("renovation") == null:
				return {"ok": false, "reason": "renovation_unavailable"}
			var draft_id_a := String(pay.get("draft_id", "")).strip_edges()
			var target_a := String(pay.get("target", "exterior")).strip_edges()
			var note_a := String(pay.get("note", ""))
			var keep_locks_a: Array = (pay.get("keep_locks", []) as Array) if pay.get("keep_locks") is Array else []
			if draft_id_a.is_empty():
				return {"ok": false, "reason": "invalid_params"}
			var adv_res: Dictionary = k.session.commit_op(cid, "agent_curate_space", func() -> Dictionary:
				var pr: Dictionary = k.home.renovation.add_draft_critique_pin(
					"starter_uchi", draft_id_a, target_a, note_a, keep_locks_a, k.clock
				)
				if bool(pr.get("ok", false)):
					pr["op"] = "advise_renovation"
					k.villagers.life.record(k, "renovation_advise", "为改建草案留下了参考建议", {
						"draft_id": draft_id_a,
						"target": target_a,
					}, ["starter_uchi"])
				return pr
			, _commit_req_id_for(cid, ctx), req_payload)
			if bool(adv_res.get("ok", false)) and not bool(adv_res.get("replayed", false)) and k.get("ui_root") != null:
				k.ui_root.refresh_all_views()
			return adv_res

		"set_cabin_theme":
			var cab_t: Variant = k.villagers.get("cabin")
			if cab_t == null:
				return {"ok": false, "reason": "cabin_unavailable"}
			var shop_occ: bool = bool(k.get("interior_stage") != null and bool(k.interior_stage.get("is_active")) and String(k.interior_stage.get("site_id")) == String(k.Cabin.SITE))
			if shop_occ:
				return {"ok": false, "reason": "shop_occupied"}
			var is_lake_t := k.get("tile_map") != null and bool(k.tile_map.call("is_lake"))
			var th_res: Dictionary = k.session.commit_op(cid, "agent_curate_space", func() -> Dictionary:
				if cab_t.has_method("sync_biome"):
					cab_t.call("sync_biome", is_lake_t)
				var tr: Dictionary = cab_t.call("set_active_theme", pay, hw_dk, shop_occ, "starter_uchi") as Dictionary
				if bool(tr.get("ok", false)):
					tr["op"] = "set_cabin_theme"
					var at_d: Dictionary = tr.get("active_theme", {}) as Dictionary
					k.villagers.life.record(k, "manage", "布置了小屋主题快闪「%s」" % String(at_d.get("title", "")), {
						"theme_id": String(at_d.get("id", "")),
					}, ["starter_uchi"])
				return tr
			, _commit_req_id_for(cid, ctx), req_payload)
			if bool(th_res.get("ok", false)) and not bool(th_res.get("replayed", false)):
				if k.get("ui_root") != null:
					k.CabinUi.refresh(k)
					k.ui_root.refresh_all_views()
			return th_res

	return {"ok": false, "reason": "invalid_params"}


func is_resident_ai_online(vid: String) -> bool:
	return is_agent_online(vid)


func export_state() -> Dictionary:
	return super.export_state()


func import_state(d: Dictionary) -> void:
	super.import_state(d)


func to_dict() -> Dictionary:
	return export_state()


func from_dict(d: Dictionary) -> void:
	import_state(d)


func validate_state() -> Array[String]:
	return []
