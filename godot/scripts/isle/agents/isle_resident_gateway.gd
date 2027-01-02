extends "res://scripts/valley_resident_gateway.gd"
class_name IsleResidentGateway
## AI-Native External Resident Agent Gateway for MaiValley ACNH Isle mode (loopback 127.0.0.1:19780).
## Subclasses ValleyResidentGateway for 100% protocol/SDK/security parity while adding Isle living verbs
## AND procedural 3D item/furniture creation (`create_ugc_item`) backed by IsleUgcValidator (S0-S7) & IsleUgcRegistry!

const Yards = preload("res://scripts/isle/agents/isle_yard_actions.gd")
const ResidentContext = preload("res://scripts/isle/agents/isle_resident_context.gd")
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
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleCustomWoodcraftScript = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleCompanionMomentScript = preload("res://scripts/isle/agents/isle_companion_moment.gd")
const IsleHarborWakeThrottlerScript = preload("res://scripts/isle/agents/isle_harbor_wake_throttler.gd")
const IslePhotoAlbumModalScript = preload("res://scripts/isle/ui/isle_photo_album_modal.gd")
const IsleTabletopSchemaScript = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const IsleTabletopEngineScript = preload("res://scripts/isle/tabletop/isle_tabletop_engine.gd")
const IsleTabletopStarterScript = preload("res://scripts/isle/tabletop/isle_tabletop_starter.gd")
const IsleTabletopWorldBridgeScript = preload("res://scripts/isle/tabletop/isle_tabletop_world_bridge.gd")
const Living = preload("res://scripts/isle/agents/isle_agent_living.gd")
const Navigation = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
const AgentScene = preload("res://scripts/isle/agents/isle_agent_scene.gd")
const IsleIndoorWorldScript = preload("res://scripts/isle/core/isle_indoor_world.gd")
const ISLE_VERBS: PackedStringArray = [
	"start_activity", "cancel_activity", "finish_activity",
	"talk", "wear", "decorate", "set_light",
	"edit_document",
	"preview_renovation",
	"propose_renovation",
	"contribute_renovation",
	"home_invite",
	"home_respond",
	"move_home",
	"enter_home",
	"leave_home",
	"go_room",
	"sit",
	"read_book",
	"renovation",
	"place_partner_cabin",
	"wear_design",
	"clear_design",
	"craft_diy",
	"store_item",
	"manage_pocket",
	"claim_mail",
	"buy_display",
	"sell_pocket",
	"pickup",
	"chop_tree",
	"hit_rock",
	"enter_water",
	"exit_water",
	"dive",
	"order_display",
	"arrange_display",
	"tend",
	"share_meal",
	"social_cue",
	"sketch_studio",
	"curate_space",
	"tabletop",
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
	"gift",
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
	"propose_yard_layout",
	"advise_renovation",
	"set_cabin_theme",
]
const RENOVATION_OPS: PackedStringArray = [
	"observe_renovation",
	"preview_renovation",
	"propose_renovation",
	"deposit_funds",
	"deposit_materials",
	"commission_procurement",
	"revise_project",
	"cancel_project",
	"start_construction",
]

const TABLETOP_OPS: PackedStringArray = [
	"list_boxes",
	"inspect_box",
	"create_box",
	"update_box",
	"copy_box",
	"remix_box",
	"simulate_playtest",
	"list_tables",
	"open_table",
	"invite",
	"respond_invite",
	"join_table",
	"start_match",
	"leave_table",
	"observe_table",
	"act",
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
		"role_by_op": {"frame_photo": "hero", "respond": "manager"},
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
		"ops": ["curate_exhibit", "admire_exhibit", "propose_room_layout", "propose_yard_layout", "advise_renovation", "set_cabin_theme"],
		"required": ["op", "payload"],
		"fields": ["op", "payload"],
		"role_by_op": {
			"set_cabin_theme": "manager",
			"advise_renovation": "manager",
			"propose_room_layout": "hero",
			"propose_yard_layout": "hero_or_manager",
			"curate_exhibit": "shared",
			"admire_exhibit": "shared",
		},
	},
	"home_invite": {
		"role": "shared",
		"required": ["target"],
		"fields": ["target", "home_id"],
	},
	"home_respond": {
		"role": "shared",
		"required": ["invite_id", "accept"],
		"fields": ["invite_id", "accept"],
	},
	"move_home": {
		"role": "shared",
		"required": ["home_id"],
		"fields": ["home_id"],
	},
	"enter_home": {
		"role": "shared",
		"fields": ["home_id", "room_id"],
	},
	"leave_home": {
		"role": "shared",
		"fields": [],
	},
	"go_room": {
		"role": "shared",
		"required": ["room_id"],
		"fields": ["room_id"],
	},
	"sit": {
		"role": "shared",
		"fields": ["uid", "slot"],
	},
	"read_book": {
		"role": "shared",
		"fields": ["bookshelf_uid", "seat_uid"],
	},
	"renovation": {
		"role": "shared",
		"ops": [
			"observe_renovation",
			"preview_renovation",
			"propose_renovation",
			"deposit_funds",
			"deposit_materials",
			"commission_procurement",
			"revise_project",
			"cancel_project",
			"start_construction",
		],
		"required": ["op"],
		"fields": [
			"op",
			"home_id",
			"blueprint",
			"title",
			"note",
			"draft_id",
			"preferred_origin",
			"style_family",
			"locks",
			"seed",
			"count",
			"bells",
			"coins",
			"amount",
			"item_id",
			"qty",
			"expected_quote_hash",
			"use_loan",
			"move_yard",
		],
	},
	"tabletop": {
		"role": "shared",
		"ops": [
			"list_boxes",
			"inspect_box",
			"create_box",
			"update_box",
			"copy_box",
			"remix_box",
			"simulate_playtest",
			"list_tables",
			"open_table",
			"invite",
			"respond_invite",
			"join_table",
			"start_match",
			"leave_table",
			"observe_table",
			"act",
		],
		"required": ["op"],
		"fields": [
			"op",
			"box_id",
			"new_box_id",
			"parent_box_id",
			"box",
			"patch",
			"blobs",
			"license",
			"give_carryable_item",
			"game_id",
			"play_mode",
			"venue",
			"table_id",
			"target_id",
			"target_name",
			"invite_id",
			"accept",
			"role",
			"seats",
			"auto_start",
			"rng_seed",
			"max_seats",
			"num_players",
			"max_turns",
			"runs",
			"req_id",
			"expected_rev",
			"control_gen",
			"action",
			"include_sketches",
		],
	},
}

var vision := preload("res://scripts/isle/agents/isle_agent_vision.gd").new()
var harbor_wake_throttler: IsleHarborWakeThrottlerScript = IsleHarborWakeThrottlerScript.new()
var isle_kernel: Node = null
var _allow_kernel_listen: bool = false
var _fallback_companion_moment: IsleCompanionMomentScript = null
var _fallback_tabletop_bridge: IsleTabletopWorldBridgeScript = null
var _injected_tabletop_bridge: Variant = null
var _bound_tabletop_bridge: Variant = null
var _tabletop_notified_invites: Dictionary = {}
var _tabletop_notified_turns: Dictionary = {}
var _tabletop_notified_ended: Dictionary = {}
var _tabletop_box_seq: int = 0


func _process(delta: float) -> void:
	super._process(delta)
	if _multiplayer():
		tick_harbor_wake_throttler()


func _multiplayer() -> bool:
	return isle_kernel != null and isle_kernel.has_method("is_multiplayer_active") and isle_kernel.is_multiplayer_active()


func _visiting() -> bool:
	return isle_kernel != null and isle_kernel.has_method("is_visiting_home") and isle_kernel.is_visiting_home()


func _is_clover_on_harbor() -> bool:
	if isle_kernel == null:
		return false
	if isle_kernel.has_method("is_on_harbor"):
		return bool(isle_kernel.call("is_on_harbor"))
	var hb: Variant = isle_kernel.get("harbor_excursion")
	return hb != null and bool(hb.get("is_active"))


func _active_traveler_cid() -> String:
	if isle_kernel != null and isle_kernel.has_method("get_traveler_cid"):
		var t := String(isle_kernel.call("get_traveler_cid")).strip_edges().to_lower()
		if not t.is_empty():
			return t
	return "clover"


func _is_cid_on_harbor(cid: String) -> bool:
	if not _is_clover_on_harbor() or isle_kernel == null:
		return false
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	return bool(isle_kernel.call("is_traveling_resident", key)) if isle_kernel.has_method("is_traveling_resident") else (key == "clover")


func _is_cid_visiting_home(cid: String) -> bool:
	if not _visiting() or isle_kernel == null:
		return false
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	return bool(isle_kernel.call("is_traveling_resident", key)) if isle_kernel.has_method("is_traveling_resident") else (key == "clover")


func _is_cid_stay_behind(cid: String) -> bool:
	if isle_kernel == null:
		return false
	if not (_is_clover_on_harbor() or _visiting()):
		return false
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	return not (bool(isle_kernel.call("is_traveling_resident", key)) if isle_kernel.has_method("is_traveling_resident") else (key == "clover"))


func _main_session_for(cid: String) -> Variant:
	if isle_kernel == null:
		return null
	if _is_cid_stay_behind(cid) and isle_kernel.has_method("get_main_session"):
		return isle_kernel.call("get_main_session")
	return isle_kernel.get("session")


func _main_mod_for(cid: String, mod_name: String) -> Variant:
	if isle_kernel == null:
		return null
	if _is_cid_stay_behind(cid) and isle_kernel.has_method("get_main_module"):
		var m: Variant = isle_kernel.call("get_main_module", mod_name)
		if m != null:
			return m
	return isle_kernel.get(mod_name)


func _push_harbor_wake_event(ev: Dictionary, priority: String = "high") -> Dictionary:
	var kind := String(ev.get("kind", "harbor_earshot_batch")).strip_edges()
	if kind.is_empty():
		kind = "harbor_earshot_batch"
	var eff_prio := priority if (priority == "high" or priority == "passive") else "high"
	var t_cid := _active_traveler_cid()
	return notify_resident_event(t_cid, kind, ev, eff_prio)


func _detect_harbor_clover_consumers() -> Dictionary:
	var has_maibot := false
	var has_generic := false
	var t_cid := _active_traveler_cid()
	# Only an ACTIVE non-companion lease counts as has_generic (released/idle TCP/WS sockets never poison!)
	if is_agent_online(t_cid):
		var lease: Dictionary = _leases.get(t_cid, {}) as Dictionary
		if String(lease.get("client_kind", "agent")) == "maibot_companion":
			has_maibot = true
		else:
			has_generic = true
	for cd_v in _clients_by_id.values():
		if not (cd_v is Dictionary):
			continue
		var cd := cd_v as Dictionary
		if not bool(cd.get("authenticated", false)) or String(cd.get("char_id", "")) != t_cid:
			continue
		if String(cd.get("client_kind", "agent")) == "maibot_companion":
			has_maibot = true
	if isle_kernel != null and isle_kernel.get("maibot_companion") != null:
		var comp: Variant = isle_kernel.get("maibot_companion")
		if String(comp.get("bound_resident_id")) == t_cid and bool(comp.get("signed_in")) and not String(comp.get("selected_bot_id")).is_empty():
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
		if harbor_wake_throttler.has_pending_tabletop_events():
			harbor_wake_throttler.clear_pending_tabletop_events()
		return []
	var due := harbor_wake_throttler.tick(now_sec)
	for ev in due:
		_push_harbor_wake_event(ev, "high")
	return due


func ingest_harbor_tabletop_event(kind: String, payload: Dictionary, now_sec: float = -1.0) -> Dictionary:
	var enriched := payload.duplicate(true)
	var hid: Variant = _get_harbor_identity()
	if hid != null and hid.has_method("is_blocked"):
		for fp_k in ["from_fp", "from_id", "inviter_fp", "host_fp"]:
			var fp_v := String(enriched.get(fp_k, "")).strip_edges()
			if not fp_v.is_empty() and bool(hid.call("is_blocked", fp_v)):
				enriched["blocked"] = true
				break
	var consumers := _detect_harbor_clover_consumers()
	if not bool(consumers["has_generic"]):
		if harbor_wake_throttler.has_pending_tabletop_events():
			harbor_wake_throttler.clear_pending_tabletop_events()
		if bool(consumers["has_maibot"]):
			if bool(enriched.get("blocked", false)):
				return {"accepted": false, "reason": "blocked", "queued": false}
			if bool(enriched.get("player_taken_over", false)) or bool(enriched.get("human_controlled", false)):
				return {"accepted": false, "reason": "preempted_by_player", "queued": false}
			var direct_kind := "tabletop_invite" if kind.strip_edges().to_lower() == "table_invite" else "tabletop_turn"
			notify_resident_event(_active_traveler_cid(), direct_kind, enriched, "high")
			return {"accepted": true, "kind": kind, "maibot_direct": true, "queued": false}
		return {"accepted": false, "reason": "no_online_consumer", "queued": false}
	return harbor_wake_throttler.record_tabletop_event(kind, enriched, now_sec)


func notify_harbor_tabletop_takeover(table_id: String, control_gen: int = -1, human_controlled: bool = true) -> void:
	harbor_wake_throttler.notify_tabletop_player_takeover(table_id, control_gen, human_controlled)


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
	var ist: Variant = isle_kernel.get("_interior_stage")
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
	var ist: Variant = isle_kernel.get("_interior_stage")
	var db_v: Variant = isle_kernel.get("db")
	if ist == null or not is_instance_valid(ist) or db_v == null:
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


func _exec_harbor_clover_walk(args: Dictionary, cid: String = "clover") -> Dictionary:
	var k := isle_kernel
	if k.has_method("is_in_harbor_cafe") and bool(k.call("is_in_harbor_cafe")):
		k.call("exit_interior")
	var amap: Variant = k.call("_active_outdoor_map")
	var target := Navigation.destination(k, args, _parse_optional_cell_coords(args, amap), cid)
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
	var stay_behind_c := _is_cid_stay_behind(bound_cid)
	var meta_v: Variant = params.get("meta", null)
	var meta_d: Dictionary = (meta_v as Dictionary) if (meta_v is Dictionary) else {}
	var is_mp_speaker: bool = (not stay_behind_c) and _multiplayer() and (
		_is_cid_on_harbor(bound_cid)
		or _is_cid_visiting_home(bound_cid)
		or ((not _is_clover_on_harbor()) and (not _visiting()) and bound_cid == "clover")
	)
	var wants_harbor := is_mp_speaker and (
		_opt_bool(params, "harbor", false)
		or _opt_str(params, "channel", "").strip_edges().to_lower() == "harbor"
		or params.has("speech_gen")
		or params.has("target_fp")
		or _opt_bool(meta_d, "harbor", false)
		or _opt_str(meta_d, "channel", "").strip_edges().to_lower() == "harbor"
		or meta_d.has("speech_gen")
		or meta_d.has("target_fp")
	)
	if stay_behind_c and (_opt_bool(params, "harbor", false) or _opt_str(params, "channel", "").strip_edges().to_lower() == "harbor" or _opt_bool(meta_d, "harbor", false) or _opt_str(meta_d, "channel", "").strip_edges().to_lower() == "harbor"):
		return {"ok": false, "reason": "not_at_harbor"}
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


func _get_resident_control_gen(cid_l: String) -> int:
	var aut: Variant = isle_kernel.get("autonomy") if isle_kernel != null else null
	if aut != null and aut.has_method("get_control_gen"):
		return int(aut.call("get_control_gen", cid_l))
	return -1


func _get_resident_handoff_gen(cid_l: String) -> int:
	## Reads the handoff generation STRAIGHT from autonomy, so even a lazily-created gateway
	## learns about a player takeover / release that happened before it existed.
	var aut: Variant = isle_kernel.get("autonomy") if isle_kernel != null else null
	if aut != null and aut.has_method("get_handoff_gen"):
		return int(aut.call("get_handoff_gen", cid_l))
	return super._get_resident_handoff_gen(cid_l)


func _has_player_priority(cid_l: String) -> bool:
	## Autonomy is the SINGLE source of truth for resident control priority in Isle mode.
	## The gateway-local `_player_priority_holds` map is deliberately NOT consulted, so a direct
	## control switch can never leave the previous resident permanently preempted for its Agent.
	var aut: Variant = isle_kernel.get("autonomy") if isle_kernel != null else null
	if aut != null and aut.has_method("get_owner") and String(aut.call("get_owner", cid_l)) == "player":
		return true
	## R2-I: a LIVE manual player command (click-to-walk / click-to-interact / rod cast) is
	## explicit authority even when the control table still says autonomy / agent. An Agent may
	## NEVER cancel or preempt such a command on Clover or the partner.
	if isle_kernel != null and isle_kernel.has_method("is_resident_player_commanded") and bool(isle_kernel.call("is_resident_player_commanded", cid_l)):
		return true
	if aut != null and aut.has_method("get_owner"):
		return false
	return super._has_player_priority(cid_l)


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
	if isle_kernel != null and (verb == "place_item" or (verb == "decorate" and args.get("room") in ["yard:hero", "yard:partner"])) and Yards.busy(isle_kernel):
		return Yards.fail("player_decorating_busy")
	if verb in ["water_flower", "water_crop", "shake_tree", "place_partner_cabin"]:
		var tm_pre: Variant = isle_kernel.get("tile_map") if isle_kernel != null else null
		var pc_pre := _parse_optional_cell_coords(args, tm_pre)
		if not bool(pc_pre.get("ok", false)):
			return {"ok": false, "reason": String(pc_pre.get("reason", "invalid_params"))}
	return {"ok": true}


func _cancel_resident_activity(cid: String, reason: String) -> Dictionary:
	## R4-10: atomic cancel for Clover — validate & cancel hero_life FIRST before touching the
	## mover, so a rejected cancel leaves BOTH the mover and the business plan intact, while an
	## accepted cancel tears down BOTH cleanly.
	if cid == "clover" and isle_kernel != null and isle_kernel.villagers.manager_only:
		var life = isle_kernel.hero_life
		if life != null and not life.plan.is_empty():
			var result := _execute_resident_verb(cid, "cancel_activity", {"action_id": life.plan.action_id})
			if not bool(result.get("ok", false)):
				result["cancelled"] = false
				return result
			if isle_kernel.has_method("cancel_resident_activity"):
				isle_kernel.call("cancel_resident_activity", cid, reason)
			result["cancelled"] = life.plan.is_empty()
			return result
		var bare_cancelled := false
		if isle_kernel.has_method("cancel_resident_activity"):
			var mv_bare: Dictionary = isle_kernel.call("cancel_resident_activity", cid, reason)
			bare_cancelled = bool(mv_bare.get("cancelled", false))
		# Being indoors or resting blocks dispatch but is not an agent plan.
		return {"ok": true, "cancelled": bare_cancelled}
	## Partner / non-manager: unified per-resident mover route.
	if isle_kernel != null and isle_kernel.has_method("cancel_resident_activity"):
		var mv_r: Dictionary = isle_kernel.call("cancel_resident_activity", cid, reason)
		if bool(mv_r.get("cancelled", false)):
			return {"ok": true, "cancelled": true}
	return super._cancel_resident_activity(cid, reason)


func _needs_action_busy(k: Node, verb: String, args: Dictionary) -> bool:
	var waking: bool = verb == "set_rest" and args.get("mode") == "awake" and k.villagers.life.mode != "awake"
	var stg_nb: Variant = k.get("_interior_stage")
	var stg_ok: bool = stg_nb != null and is_instance_valid(stg_nb)
	var clover_on_stg: bool = bool(k.call("is_clover_on_active_stage")) if k.has_method("is_clover_on_active_stage") else (stg_ok and bool(stg_nb.is_active))
	var stage_blocks: bool = clover_on_stg and stg_ok and not IsleIndoorWorldScript.is_player_home_site(String(stg_nb.site_id))
	return k.hero_life.blocked(k, waking) or k.fishing.cast_state != "idle" or stage_blocks


func _is_resident_busy_for_queue(cid_l: String) -> bool:
	if isle_kernel != null and isle_kernel.has_method("is_resident_moving") and bool(isle_kernel.call("is_resident_moving", cid_l)):
		return true
	if cid_l == "clover" and isle_kernel != null and isle_kernel.get("villagers") != null and bool(isle_kernel.villagers.get("manager_only")):
		var queue: Array = _agent_queues.get(cid_l, [])
		var head: Dictionary = queue.front() if not queue.is_empty() else {}
		var verb := String(head.get("verb", ""))
		var life = isle_kernel.get("hero_life")
		if life != null:
			if not life.plan.is_empty():
				return true
			if verb in ["set_rest", "eat_meal"]:
				return _needs_action_busy(isle_kernel, verb, head.get("args", {})) or isle_kernel.player_controller.is_moving()
			if life.busy(isle_kernel, verb == "start_activity"):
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
	# Never poison gateway receipts with a rolled-back save failure: retrying the same
	# request_id after the disk fault clears MUST execute cleanly!
	if String(result.get("status", "")) == "rolled_back" or bool(result.get("rolled_back", false)):
		return
	# Opus §1.5: strip heavy `preview` payload before storing in persisted gateway receipts without deep-cloning it!
	var compact := result.duplicate(false)
	if compact.has("preview"):
		compact.erase("preview")
	super._record_receipt(cid_l, req_epoch, req_id, method, fingerprint, compact)


func _find_actor(cid_l: String) -> ValleyResidentActor:
	## R6-02: resolve the resident's live authoritative visual actor (including indoor home_visit /
	## cabin cameos when active) so presentation verbs (say, react, emote, ...) always target the
	## visible body rather than a hidden outdoor actor.
	if isle_kernel != null and isle_kernel.has_method("get_resident_actor"):
		var live_a: Variant = isle_kernel.call("get_resident_actor", cid_l)
		if live_a is ValleyResidentActor and is_instance_valid(live_a):
			return live_a as ValleyResidentActor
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
	## Unified mover-driven walk activity: a partner / hero route has a real `self.activity`
	## representation while it walks (and is cancellable through action.cancel).
	if isle_kernel != null and isle_kernel.has_method("get_resident_walk_activity"):
		var wa: Variant = isle_kernel.call("get_resident_walk_activity", cid_l)
		if wa is Dictionary and not (wa as Dictionary).is_empty():
			return wa as Dictionary
	return super._snapshot_resident_activity(cid_l)


func stop_listening() -> void:
	vision.dispose_all()
	super.stop_listening()


func _exit_tree() -> void:
	vision.dispose_all()
	super._exit_tree()
	_disconnect_tabletop_bridge_signals()
	_fallback_companion_moment = null
	_fallback_tabletop_bridge = null
	_injected_tabletop_bridge = null
	_bound_tabletop_bridge = null
	_tabletop_notified_invites.clear()
	_tabletop_notified_turns.clear()
	_tabletop_notified_ended.clear()
	isle_kernel = null


func _is_playable_resident(cid: String) -> bool:
	if isle_kernel == null:
		return false
	if isle_kernel.has_method("is_playable_resident"):
		return bool(isle_kernel.call("is_playable_resident", cid))
	return cid.strip_edges().to_lower() in ["clover", "starter_uchi"]


func _is_shop_manager(cid: String) -> bool:
	if isle_kernel == null:
		return false
	if isle_kernel.has_method("is_shop_manager"):
		return bool(isle_kernel.call("is_shop_manager", cid))
	return cid.strip_edges().to_lower() == "starter_uchi"


func _resident_display_name(cid: String) -> String:
	if isle_kernel != null and isle_kernel.has_method("get_resident_display_name"):
		return String(isle_kernel.call("get_resident_display_name", cid))
	if cid == "clover" and isle_kernel != null and isle_kernel.get("onboarding") != null:
		return String(isle_kernel.onboarding.player_name)
	if isle_kernel != null and isle_kernel.get("db") != null:
		return String(isle_kernel.db.get_npc_name(cid))
	return cid


func reset_for_slot_change(new_slot: String = "") -> void:
	vision.dispose_all()
	harbor_wake_throttler.reset()
	if _fallback_companion_moment != null:
		_fallback_companion_moment.reset_runtime()
	_disconnect_tabletop_bridge_signals()
	_fallback_tabletop_bridge = null
	_bound_tabletop_bridge = null
	_tabletop_notified_invites.clear()
	_tabletop_notified_turns.clear()
	_tabletop_notified_ended.clear()
	super.reset_for_slot_change(new_slot)


func _drop_lease(cid_l: String, reason: String) -> Dictionary:
	vision.clear(cid_l)
	if cid_l == "clover":
		harbor_wake_throttler.clear_pending_batch()
		harbor_wake_throttler.clear_pending_tabletop_events()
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
	if _is_cid_stay_behind(cid):
		if params.has("try_on"):
			return {"ok": false, "reason": "unavailable_during_travel"}
		var sb_cap: Dictionary = vision.describe_capture_mode(isle_kernel, cid)
		if String(sb_cap.get("mode", "")) == "unavailable":
			return {"ok": false, "reason": String(sb_cap.get("reason", "outdoor_look_unavailable_during_travel")), "active_site": String(sb_cap.get("active_site", "outdoors"))}
		return vision.look(isle_kernel, cid, lease, params)
	if params.has("try_on"):
		if isle_kernel == null or not isle_kernel.villagers.manager_only or not _is_playable_resident(cid):
			return {"ok": false, "reason": "wrong_role"}
		if not params.try_on is Dictionary:
			return {"ok": false, "reason": "invalid_params"}
		if cid == "clover":
			var stage: Variant = isle_kernel.get("_interior_stage")
			if stage == null or not is_instance_valid(stage) or not stage.is_active or stage.site_id != isle_kernel.Cabin.SITE or stage.room_id != "clothes":
				return {"ok": false, "reason": "wrong_shop_room", "required_room": "clothes"}
		else:
			if isle_kernel.villagers.cabin_pending:
				return {"ok": false, "reason": "cabin_not_placed"}
			var in_cab_t: bool = _is_shop_manager(cid) and isle_kernel.autonomy != null and isle_kernel.autonomy.is_partner_in_cabin(cid)
			if not in_cab_t:
				var near_cab_t := false
				var ros_t: Dictionary = isle_kernel.villagers.roster
				var cab_owner_t: String = IsleVillagersScript.MANAGER_ID
				if ros_t.has(cab_owner_t):
					var hc_t: Variant = (ros_t[cab_owner_t] as Dictionary).get("house_cell", [-1, -1])
					if hc_t is Array and (hc_t as Array).size() >= 2 and int((hc_t as Array)[0]) >= 0:
						var cab_c_t := Vector2i(int((hc_t as Array)[0]), int((hc_t as Array)[1]))
						var p_cell_t := Navigation._resident_here_cell(isle_kernel, cid)
						if p_cell_t.x >= 0 and absi(p_cell_t.x - (cab_c_t.x + 1)) <= 4 and absi(p_cell_t.y - (cab_c_t.y + 2)) <= 4:
							near_cab_t = true
				if not near_cab_t:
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
		return Living.preview(isle_kernel, try_args, cid)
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
	var vil_j: Variant = _main_mod_for(bound_cid, "villagers")
	var life: Variant = isle_kernel.get("daily_life") if not _is_cid_stay_behind(bound_cid) else null
	if life == null and vil_j != null:
		life = vil_j.get("life")
	if life == null:
		return {"ok": false, "reason": "session_not_ready"}
	var req_lim := _opt_int(params, "limit", 24)
	var max_hist := int(life.get("HISTORY")) if life.get("HISTORY") != null else 160
	var limit := clampi(req_lim, 1, max_hist) if req_lim > 0 else max_hist
	var kind_filter := _opt_str(params, "kind", "").strip_edges()
	var has_day_filter := (params.has("min_day") and params["min_day"] != null) or (params.has("max_day") and params["max_day"] != null)
	var min_d := _opt_int(params, "min_day", 0)
	var max_d := _opt_int(params, "max_day", 2147483647)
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
	## Lift the unified mover walk fields to the top level so `self.activity` is self-describing.
	var act_rec: Dictionary = result.get("activity", {}) as Dictionary if (result.get("activity", null) is Dictionary) else {}
	if String(act_rec.get("kind", "")) == "walk":
		result["execution_id"] = int(act_rec.get("execution_id", 0))
		result["destination_cell"] = act_rec.get("destination_cell", [])
	## R2-U: the unified mover's terminal outcomes are part of the activity contract for BOTH
	## residents, so a Partner Agent can wait on / verify `done` / `cancelled` / `aborted`.
	if isle_kernel != null and isle_kernel.has_method("get_resident_runtime"):
		var rt_a: Dictionary = isle_kernel.call("get_resident_runtime", bound_cid) as Dictionary
		var ws_a := String(rt_a.get("walk_state", "idle"))
		if isle_kernel.has_method("is_resident_moving") and bool(isle_kernel.call("is_resident_moving", bound_cid)) and int(rt_a.get("active_execution_id", 0)) > 0:
			ws_a = "running"
		result["walk_state"] = ws_a
		result["walk_execution_id"] = int(rt_a.get("walk_execution_id", 0))
		result["recent_outcomes"] = (rt_a.get("recent_outcomes", []) as Array).duplicate(true)
		if int(result.get("execution_id", 0)) <= 0:
			result["execution_id"] = int(rt_a.get("active_execution_id", 0))
	if _is_cid_stay_behind(bound_cid):
		result["stay_behind"] = true
	var vil_act: Variant = _main_mod_for(bound_cid, "villagers")
	if bound_cid == "clover" and not _is_cid_stay_behind(bound_cid) and isle_kernel != null and vil_act != null and bool(vil_act.get("manager_only")):
		result["isle_activity"] = isle_kernel.hero_life.status()
	return result


func _build_resident_env_info(act: ValleyResidentActor) -> Dictionary:
	var info := super._build_resident_env_info(act)
	if isle_kernel == null:
		return info
	var sample: Dictionary = isle_kernel.call("get_live_weather_sample") as Dictionary if isle_kernel.has_method("get_live_weather_sample") else {}
	if not sample.is_empty():
		var s_id := String(sample.get("season", "")).strip_edges().to_lower()
		if s_id.is_empty() and isle_kernel.get("clock") != null:
			s_id = String(isle_kernel.clock.call("get_season_id"))
		if not s_id.is_empty():
			info["season"] = s_id
		info["weather"] = String(sample.get("weather_id", "clear_pollen"))
		info["sky"] = String(sample.get("sky", "clear"))
		info["is_raining"] = bool(sample.get("is_raining_liquid", false))
		info["is_snowing"] = bool(sample.get("is_snowing", false))
		info["is_precipitating"] = bool(sample.get("is_precipitating_now", false))
	var cid_env := String(act.char_id).strip_edges().to_lower() if (act != null and act.get("char_id") != null) else ""
	if not cid_env.is_empty() and isle_kernel.has_method("_is_resident_indoors"):
		var in_cid := bool(isle_kernel.call("_is_resident_indoors", cid_env))
		info["indoor"] = in_cid
		info["is_indoor"] = in_cid
	return info


func _handle_observe(bound_cid: String) -> Dictionary:
	var base := super._handle_observe(bound_cid)
	if not bool(base.get("ok", false)) or isle_kernel == null:
		return base
	var cid := bound_cid.strip_edges().to_lower()
	var stay_behind := _is_cid_stay_behind(cid)
	var cid_on_harbor := _is_cid_on_harbor(cid)
	var cid_visiting := _is_cid_visiting_home(cid)
	base["control_gen"] = _get_resident_control_gen(cid)
	base["control_owner"] = _get_resident_control_owner(cid)
	var vil: Variant = _main_mod_for(cid, "villagers")
	var clk: Variant = _main_mod_for(cid, "clock")
	var ugc: Variant = isle_kernel.get("ugc_registry")
	var tour: Variant = isle_kernel.get("mystery_tour")
	var harbor: Variant = isle_kernel.get("harbor_excursion")
	var vis: Variant = isle_kernel.get("visitors")
	var shp: Variant = isle_kernel.get("shop")
	var tlr: Variant = isle_kernel.get("tailor")
	var th: Variant = _main_mod_for(cid, "town_hall")
	var iev: Variant = isle_kernel.get("island_eval")
	var con: Variant = isle_kernel.get("concert")
	var tf_o: Variant = isle_kernel.get("terraforming")
	var fg_o: Variant = _main_mod_for(cid, "flora_genetics")
	var fm_o: Variant = _main_mod_for(cid, "farming")
	var cf_o: Variant = _main_mod_for(cid, "cafe")
	var sev_o: Variant = isle_kernel.get("seasonal_events")
	var aut_o: Variant = isle_kernel.get("autonomy")
	var tm_o: Variant = isle_kernel.call("get_main_tile_map") if (stay_behind and isle_kernel.has_method("get_main_tile_map")) else isle_kernel.get("tile_map")
	var sess_o: Variant = _main_session_for(cid)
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
	var clover_on_harbor: bool = cid_on_harbor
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
		"forecast_sky": String(env_sample_o.get("forecast_sky", winfo_o.get("sky", "clear"))),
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
	if cid != "clover" or stay_behind:
		actor_cell_o = Navigation._resident_here_cell(isle_kernel, cid)
	else:
		var act_o := _find_actor(cid)
		var cell_tm_o: Variant = isle_kernel.call("_active_outdoor_map_for", cid) if isle_kernel.has_method("_active_outdoor_map_for") else tm_o
		if cell_tm_o == null:
			cell_tm_o = (isle_kernel.call("_active_outdoor_map") if isle_kernel.has_method("_active_outdoor_map") else tm_o) if clover_on_harbor else tm_o
		if act_o != null and cell_tm_o != null and cell_tm_o.has_method("world_to_cell"):
			actor_cell_o = cell_tm_o.call("world_to_cell", act_o.position.x, act_o.position.z) as Vector2i
	var cafe_open_o := bool(cf_o != null and bool(cf_o.get("is_open")))
	var cafe_bc: Vector2i = cf_o.get("building_cell") as Vector2i if cafe_open_o else Vector2i(-1, -1)
	var is_mgr_only := (vil != null and bool(vil.get("manager_only")))
	var isle_obs := {
		"day_key": env_dk_o,
		"island_name": String(tm_o.island_name) if (tm_o != null and tm_o.get("island_name") != null) else "",
		"on_harbor": cid_on_harbor,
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
	if stay_behind:
		isle_obs["stay_behind"] = true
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
	var playable_obs := is_mgr_only and _is_playable_resident(cid)
	var is_mgr_obs := _is_shop_manager(cid)
	if playable_obs and vil.get("life") != null and vil.get("cabin") != null and isle_kernel.get("tile_map") != null:
		isle_obs["cabin_pending"] = bool(vil.get("cabin_pending"))
		isle_obs["tent_pending"] = bool(isle_kernel.onboarding.tent_pending) if isle_kernel.get("onboarding") != null else false
		var scene_obs: Dictionary = AgentScene.snapshot(isle_kernel, cid, env_sample_o, env_dt_o)
		var cm_o: Variant = _get_companion_moment(isle_kernel)
		var pend_inv_o: Dictionary = {}
		if cm_o != null and cm_o.has_method("get_pending_invite_for_agent"):
			pend_inv_o = (cm_o.call("get_pending_invite_for_agent", cid) as Dictionary).duplicate(true)
			if not pend_inv_o.is_empty():
				if not pend_inv_o.has("ttl"):
					pend_inv_o["ttl"] = int(pend_inv_o.get("ttl_sec", int(IsleCompanionMomentScript.ONLINE_INVITE_TTL_SEC)))
		scene_obs["pending_invite"] = pend_inv_o
		if cid == "clover" or is_mgr_obs:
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
		if cid == "clover":
			var rdrafts_scene_o: Array = []
			var clover_h_o: Variant = isle_kernel.call("get_resident_home", "clover") if isle_kernel.has_method("get_resident_home") else isle_kernel.get("home")
			if clover_h_o == null:
				clover_h_o = isle_kernel.get("home")
			if clover_h_o != null and clover_h_o.get("renovation") != null:
				var ren_scene_o: Variant = clover_h_o.get("renovation")
				if ren_scene_o.has_method("list_room_drafts"):
					rdrafts_scene_o = ren_scene_o.call("list_room_drafts") as Array
			scene_obs["room_drafts"] = rdrafts_scene_o
		isle_obs["scene"] = scene_obs
		isle_obs["document"] = vil.document(cid)
		isle_obs["journal"] = vil.life.recent(cid, 32)
		isle_obs["region"] = "lake" if tm_o.is_lake() else "island"
		isle_obs["displays"] = vil.cabin.stock.duplicate()
		if is_mgr_obs:
			isle_obs["inbound"] = vil.cabin.inbound.duplicate()
		isle_obs["catalog"] = vil.cabin.known.duplicate()
		isle_obs["prices"] = {}
		isle_obs["sales_rooms"] = {}
		isle_obs["names"] = {}
		for id in vil.cabin.supply:
			isle_obs.sales_rooms[id] = vil.cabin.sales_room(id)
			isle_obs.names[id] = isle_kernel.db.get_item_name(id)
			isle_obs.prices[id] = int(isle_kernel.db.get_item(id).get("buy_price", 0))
		if cid != "clover":
			var on_tour_o := bool(tour != null and bool(tour.get("is_active")))
			actor_cell_o = Navigation._resident_here_cell(isle_kernel, cid)
			isle_obs["cell"] = [actor_cell_o.x, actor_cell_o.y]
			isle_obs["name"] = _resident_display_name(cid)
			var res_st_o: Variant = isle_kernel.residents.get_resident(cid) if isle_kernel.get("residents") != null else null
			isle_obs["role"] = String(res_st_o.role) if res_st_o != null else ("manager" if is_mgr_obs else "resident")
			if res_st_o != null:
				isle_obs["home_id"] = String(res_st_o.home_id)
			if is_mgr_obs:
				var in_cab := (not on_tour_o) and bool(aut_o != null and aut_o.is_partner_in_cabin(cid))
				var in_home_visit := (not on_tour_o) and bool(aut_o != null and aut_o.has_method("is_partner_visiting_home") and bool(aut_o.call("is_partner_visiting_home", cid)))
				isle_obs["in_cabin"] = in_cab
				isle_obs["visiting_home"] = in_home_visit
				isle_obs["shop"] = vil.cabin.manager_view()
				isle_obs.shop["names"] = isle_obs.names
			var p_wl: Variant = isle_kernel.call("get_resident_wallet", cid) if isle_kernel.has_method("get_resident_wallet") else null
			if p_wl != null:
				isle_obs["wallet"] = p_wl.to_dict()
			var p_bd: Variant = isle_kernel.call("get_resident_body", cid) if isle_kernel.has_method("get_resident_body") else null
			if p_bd != null:
				isle_obs["body"] = p_bd.body()
			var p_pk: Variant = isle_kernel.call("get_resident_pockets", cid) if isle_kernel.has_method("get_resident_pockets") else null
			if p_pk != null:
				isle_obs["inventory"] = p_pk.slots.duplicate(true)
			isle_obs["ugc_crafted"] = ugc.get_creator_item_ids(cid) if ugc != null else []
			var fish_mod_o: Variant = isle_kernel.get("fishing")
			if stay_behind:
				isle_obs["fishing_state"] = "idle"
			else:
				var fstate_nh := String(fish_mod_o.call("get_cast_state", cid).get("cast_state", "idle")) if (fish_mod_o != null and fish_mod_o.has_method("get_cast_state")) else "idle"
				if fstate_nh == "idle" and (clover_on_harbor or _is_cid_visiting_home(cid)) and fish_mod_o != null:
					fstate_nh = String(fish_mod_o.get("cast_state"))
				isle_obs["fishing_state"] = fstate_nh
			if isle_kernel.get("diy") != null:
				isle_obs["known_recipes"] = isle_kernel.diy.learned_recipes.duplicate()
				isle_obs["cooking_unlocked"] = bool(isle_kernel.diy.cooking_unlocked)
				isle_obs["custom_recipes"] = isle_kernel.diy.get_custom_recipes()
				isle_obs["cooking_methods"] = IsleProceduralCookingScript.VALID_METHODS.duplicate()
			if stay_behind:
				isle_obs["swimming"] = {"in_water": false, "mode": "land"}
			else:
				var ss_r_o: Variant = isle_kernel.call("get_resident_swim_state", cid) if isle_kernel.has_method("get_resident_swim_state") else null
				isle_obs["swimming"] = {
					"in_water": bool(ss_r_o.call("is_in_water")) if ss_r_o != null else false,
					"mode": String(ss_r_o.call("mode_name")) if ss_r_o != null else "land",
				}
		else:
			var cell: Vector2i = actor_cell_o if stay_behind else isle_kernel.get_player_cell()
			isle_obs["cell"] = [cell.x, cell.y]
			isle_obs["moving"] = isle_kernel.is_resident_moving("clover") if stay_behind else isle_kernel.player_controller.is_moving()
			isle_obs["role"] = "hero"
			var hero_st_o: Variant = isle_kernel.residents.get_resident("clover") if isle_kernel.get("residents") != null else null
			if hero_st_o != null:
				isle_obs["home_id"] = String(hero_st_o.home_id)
			isle_obs["body"] = vil.life.body()
			isle_obs["fishing_spots"] = [] if (stay_behind or isle_kernel.hero_life.busy(isle_kernel)) else isle_kernel.hero_life.fishing_spots(isle_kernel)
			isle_obs["fishing_state"] = "idle" if stay_behind else isle_kernel.fishing.cast_state
			if stay_behind:
				isle_obs["swimming"] = {"in_water": false, "mode": "land"}
			else:
				var ss_h_o: Variant = isle_kernel.call("get_resident_swim_state", "clover") if isle_kernel.has_method("get_resident_swim_state") else isle_kernel.get("swim_state")
				isle_obs["swimming"] = {
					"in_water": bool(ss_h_o.call("is_in_water")) if ss_h_o != null else false,
					"mode": String(ss_h_o.call("mode_name")) if ss_h_o != null else "land",
				}
			isle_obs["name"] = isle_kernel.onboarding.player_name
			isle_obs["wallet"] = isle_kernel.wallet.to_dict()
			if isle_kernel.get("nook_miles") != null:
				isle_obs["life_marks"] = isle_kernel.nook_miles.build_public_observation(isle_kernel.wallet, dk)
			isle_obs["inventory"] = isle_kernel.pockets.slots.duplicate(true)
			isle_obs["ugc_crafted"] = ugc.get_creator_item_ids(cid) if ugc != null else []
			isle_obs["targets"] = [] if (stay_behind or isle_kernel.hero_life.busy(isle_kernel)) else isle_kernel.hero_life.targets(isle_kernel)
			if isle_kernel.get("diy") != null:
				isle_obs["known_recipes"] = isle_kernel.diy.learned_recipes.duplicate()
				isle_obs["cooking_unlocked"] = bool(isle_kernel.diy.cooking_unlocked)
				isle_obs["custom_recipes"] = isle_kernel.diy.get_custom_recipes()
				isle_obs["cooking_methods"] = IsleProceduralCookingScript.VALID_METHODS.duplicate()
			var mb_o: Variant = _main_mod_for(cid, "mailbox")
			if mb_o != null:
				var mail_list := []
				for lv in mb_o.letters:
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
			if isle_kernel.get("wildlife")!=null and not isle_kernel.is_home_multiplayer():
				isle_obs["pasture"]=isle_kernel.wildlife.info()
		if cid == "clover" or is_mgr_obs:
			var obs_ren_home: Variant = isle_kernel.call("get_resident_home", cid) if isle_kernel.has_method("get_resident_home") else isle_kernel.home
			if obs_ren_home == null:
				obs_ren_home = isle_kernel.home
			if obs_ren_home != null and obs_ren_home.renovation != null:
				var obs_hid := String(obs_ren_home.bound_home_id).strip_edges() if obs_ren_home.get("bound_home_id") != null else "home_clover"
				var is_own_ren: bool = (cid == "clover" and isle_kernel.get_resident_home_id("clover") == obs_hid) or (cid != "clover" and isle_kernel.get_resident_home_id(cid) == obs_hid)
				var ren_obs: Dictionary = obs_ren_home.renovation.build_observation_summary(obs_ren_home, isle_kernel.clock, is_own_ren)
				ren_obs["home_id"] = obs_hid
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
			"landmarks": Navigation.landmarks(isle_kernel, cid),
			"speech_gen": harbor_wake_throttler.get_speech_gen(),
			"earshot_recent": harbor_wake_throttler.get_heard_ring(16),
			"acquaintances": harbor_wake_throttler.get_acquaintances_summary(),
			"status": hb_status,
		}
		if in_harbor_cf:
			harbor_obs["cafe_brews"] = ["cafe_blend_tide", "cafe_oat_latte", "cafe_citrus_brew", "cafe_cane_mocha"]
			harbor_obs["cafe_seats"] = _collect_harbor_cafe_seats()
		isle_obs["harbor"] = harbor_obs
	if playable_obs and isle_obs.has("scene") and isle_kernel.get("db") != null:
		var context := preload("res://scripts/isle/agents/isle_maibot_context.gd")
		isle_obs.scene.place = context._describe_location(isle_kernel, cid)
		isle_obs.scene["activity_label"] = context._describe_activity(isle_kernel, cid)
		for slot in isle_obs.get("inventory", []):
			if slot is Dictionary and slot.has("id"):
				isle_obs.names[slot.id] = isle_kernel.db.get_item_name(slot.id)
	if isle_kernel.has_method("is_home_multiplayer"):
		if stay_behind:
			var mb_sb: Variant = _main_mod_for(cid, "mailbox")
			isle_obs["bulletin_notes"] = (mb_sb.bulletin_notes as Array).duplicate(true) if (mb_sb != null and mb_sb.get("bulletin_notes") is Array) else []
		else:
			isle_obs["bulletin_notes"] = isle_kernel.home_visit.visible_notes().duplicate(true)
			if isle_kernel.is_home_multiplayer():
				isle_obs["home_visit"] = {"mode":isle_kernel.home_visit.mode,"zone":isle_kernel.multiplayer_zone(),"tier":isle_kernel.home_visit.tier,
					"speech_gen":harbor_wake_throttler.get_speech_gen(),"earshot_recent":harbor_wake_throttler.get_heard_ring(16)}
	isle_obs["tabletop"] = _build_tabletop_observe_summary(cid)
	isle_obs["companion_permissions"] = get_companion_permissions(cid)
	isle_obs["control_gen"] = _get_resident_control_gen(cid)
	isle_obs["control_owner"] = _get_resident_control_owner(cid)
	## R2-U.1: the Partner's unified mover walk is OBSERVABLE (`moving`, `execution_id`,
	## `walk_activity`) - a partner walk must never be invisible to its own Agent.
	var walk_act_o: Dictionary = {}
	if isle_kernel.has_method("get_resident_walk_activity"):
		var wa_v: Variant = isle_kernel.call("get_resident_walk_activity", cid)
		if wa_v is Dictionary:
			walk_act_o = wa_v as Dictionary
	isle_obs["moving"] = isle_kernel.has_method("is_resident_moving") and bool(isle_kernel.call("is_resident_moving", cid))
	isle_obs["execution_id"] = int(walk_act_o.get("execution_id", 0))
	isle_obs["walk_activity"] = walk_act_o
	if isle_kernel.has_method("get_resident_runtime"):
		var rt_o: Dictionary = isle_kernel.call("get_resident_runtime", cid) as Dictionary
		var ws_o := String(rt_o.get("walk_state", "idle"))
		if bool(isle_obs["moving"]) and int(rt_o.get("active_execution_id", 0)) > 0:
			ws_o = "running"
		isle_obs["walk_state"] = ws_o
		isle_obs["recent_outcomes"] = (rt_o.get("recent_outcomes", []) as Array).duplicate(true)
	if base.get("environment") is Dictionary:
		var top_env := (base["environment"] as Dictionary).duplicate(true)
		var env_season := String(env_sample_o.get("season", "")).strip_edges().to_lower()
		if env_season.is_empty() and clk != null:
			env_season = String(clk.call("get_season_id"))
		if not env_season.is_empty():
			top_env["season"] = env_season
		top_env["weather"] = String(env_sample_o.get("weather_id", "clear_pollen"))
		top_env["sky"] = String(env_sample_o.get("sky", winfo_o.get("sky", "clear")))
		top_env["is_raining"] = bool(env_sample_o.get("is_raining_liquid", false))
		top_env["is_snowing"] = bool(env_sample_o.get("is_snowing", false))
		top_env["is_precipitating"] = bool(env_sample_o.get("is_precipitating_now", false))
		var cid_is_in := false
		if cid_on_harbor:
			cid_is_in = isle_kernel.has_method("is_in_harbor_cafe") and bool(isle_kernel.call("is_in_harbor_cafe"))
		elif cid_visiting:
			cid_is_in = isle_kernel.is_interior_active()
		elif isle_kernel.has_method("_is_resident_indoors"):
			cid_is_in = bool(isle_kernel.call("_is_resident_indoors", cid))
		top_env["indoor"] = cid_is_in
		top_env["is_indoor"] = cid_is_in
		base["environment"] = top_env
	if playable_obs:
		if isle_kernel.get("homes") != null:
			var own_hid_o := String(isle_kernel.get_resident_home_id(cid))
			var island_homes_arr: Array[Dictionary] = []
			for hid_o in isle_kernel.homes.order:
				var hent_o: Dictionary = isle_kernel.homes.get_home_entry(hid_o)
				var hpid_o := String(hent_o.get("placement_id", "")).strip_edges()
				var built_o: bool = (not hpid_o.is_empty()) and tm_o != null and bool(tm_o.placements.has(hpid_o)) and not bool(hent_o.get("cabin_pending", false))
				var h_obj_o: Variant = isle_kernel.homes.get_home(hid_o)
				island_homes_arr.append({
					"home_id": hid_o,
					"kind": String(hent_o.get("kind", "")),
					"display_name": isle_kernel.get_home_display_name(hid_o),
					"built": built_o,
					"stage": int(h_obj_o.stage) if h_obj_o != null else 0,
					"residents": isle_kernel.get_home_residents(hid_o),
				})
			isle_obs["homes"] = {
				"home_id": own_hid_o,
				"home_residents": isle_kernel.get_home_residents(own_hid_o),
				"island_homes": island_homes_arr,
				"pending_home_invites": isle_kernel.housing.list_invites_for(cid) if isle_kernel.get("housing") != null else [],
			}
		isle_obs["yards"] = Yards.observe(tm_o)
		if is_mgr_obs:
			isle_obs["upstairs"] = vil.cabin.room_items("upstairs")
			isle_obs["yard_storage"] = Yards.inventory(isle_kernel, cid, "storage")
	base["isle"] = isle_obs
	if playable_obs and isle_obs.has("document") and isle_obs.has("scene"):
		# Snapshot the event boundary together with the scene, before the client begins waiting.
		# Reading does not acknowledge any event, acquire a lease, or mark a chat as read.
		var boundary := _resident_event_page(cid, resident_events.get_latest_cursor(cid), 1)
		var state: Variant = isle_kernel.residents.get_resident(cid) if isle_kernel.get("residents") != null else null
		var activity := _snapshot_resident_activity(cid)
		if activity.is_empty() and cid == "clover" and not stay_behind:
			activity = {"kind": isle_kernel.hero_life.activity}
		if activity.is_empty() and aut_o != null and aut_o.has_method("get_activity_label"):
			activity = {"label": aut_o.get_activity_label(cid)}
		base["resident_context"] = ResidentContext.build(cid, state, isle_obs, base, boundary, activity, private_chat.get_history(cid, 4))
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
	var stay_behind := _is_cid_stay_behind(cid)
	var sess_h: Variant = _main_session_for(cid)
	var vil_h: Variant = _main_mod_for(cid, "villagers")
	if vil_h == null or not bool(vil_h.manager_only) or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var op := "cast_line" if (verb == "cast_line" and cid != "clover") else ("agent_" + verb)
	var prior := _precheck_persisted_receipt(sess_h, cid, op, ctx, payload)
	if prior.get("found", false):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var control_gen := int(k.autonomy.control.get(cid, {}).get("gen", -1))
	var in_iw_hh := k.get("indoor_world") != null and bool(k.indoor_world.is_indoors(cid))
	var yard_action: bool = verb == "decorate" and args.get("room") in ["yard:hero", "yard:partner"]
	if verb == "decorate" and cid != "clover" and not _is_shop_manager(cid):
		if yard_action or not in_iw_hh:
			return {"ok": false, "reason": "wrong_role"}
	if yard_action and Yards.busy(k):
		return Yards.fail("player_decorating_busy")
	if verb == "preview_renovation":
		var p_hid := String(args.get("home_id", "")).strip_edges()
		var p_home: Variant = _resolve_renovation_home_for(k, cid, p_hid)
		if p_home == null or p_home.get("renovation") == null:
			return {"ok": false, "reason": "unknown_home"}
		var bp_in: Dictionary = args.get("blueprint", {}) as Dictionary if args.get("blueprint") is Dictionary else {}
		if bp_in.is_empty():
			bp_in = p_home.get_effective_blueprint()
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
		var q: Dictionary = p_home.renovation.quote_blueprint(bp_in, p_home, k.tile_map, k.onboarding, k.db, pref_o)
		return {"ok": true, "dry_run": true, "home_id": String(p_home.bound_home_id), "quote": q, "proposals": proposals}
	var aut_h: Variant = k.get("autonomy")
	if aut_h != null and aut_h.has_method("get_owner") and String(aut_h.call("get_owner", cid)) == "player":
		return {"ok": false, "reason": "player_priority_active"}
	if cid == "clover" and not k.hero_life.plan.is_empty():
		var browsing_h: bool = (k.hero_life.activity == "shop" and verb in ["buy_display", "sell_pocket", "wear"]) \
			or (k.hero_life.activity == "decorate" and verb in ["decorate", "wear", "set_light"])
		if not browsing_h and verb not in ["edit_document", "preview_renovation", "propose_renovation"]:
			return {"ok": false, "reason": "activity_in_progress"}
	if verb in ["propose_renovation", "contribute_renovation"]:
		if cid != "clover":
			var rdy_rn := _require_resident_ready(cid, true, false)
			if not bool(rdy_rn.get("ok", false)):
				return rdy_rn
		else:
			if k.villagers.life.mode != "awake":
				return {"ok": false, "reason": "sleeping" if k.villagers.life.mode == "sleep" else "resting"}
			if k.swim_state != null and k.swim_state.is_in_water():
				return {"ok": false, "reason": "in_water"}
			if k.fishing != null and k.fishing.cast_state != "idle":
				return {"ok": false, "reason": "busy"}
			if k.mystery_tour.is_active or (k.harbor_excursion != null and k.harbor_excursion.is_active):
				return {"ok": false, "reason": "player_priority_active"}
	if verb == "propose_renovation" and (k.mystery_tour.is_active or (k.harbor_excursion != null and k.harbor_excursion.is_active)):
		return {"ok": false, "reason": "player_priority_active"}
	if verb not in ["edit_document", "propose_renovation"]:
		if verb in ["order_display", "arrange_display"]:
			if not _is_shop_manager(cid):
				return {"ok": false, "reason": "wrong_role"}
		elif verb == "decorate" and cid != "clover" and not _is_shop_manager(cid) and not in_iw_hh:
			return {"ok": false, "reason": "wrong_role"}
		elif verb == "set_light" and cid != "clover" and not in_iw_hh:
			return {"ok": false, "reason": "wrong_role"}
		elif verb not in ["talk", "decorate", "set_light", "buy_display", "sell_pocket", "wear", "eat_meal", "set_rest", "cast_line", "contribute_renovation"]:
			if cid != "clover":
				return {"ok": false, "reason": "wrong_role"}
		if cid != "clover":
			if verb == "set_rest":
				var moving_sr: bool = k.player_controller != null and bool(k.player_controller.is_resident_moving(cid))
				var casting_sr: bool = k.fishing != null and bool(k.fishing.is_resident_casting(cid))
				var swim_sr: bool = bool(k.is_resident_swimming(cid))
				if String(args.get("mode", "")) != "awake" and (moving_sr or casting_sr or swim_sr):
					return {"ok": false, "reason": "in_water" if swim_sr else "busy"}
			elif verb in ["wear", "eat_meal", "cast_line", "talk", "buy_display", "sell_pocket", "decorate", "set_light", "order_display", "arrange_display", "contribute_renovation"]:
				var rdy_nh := _require_resident_ready(cid, verb != "cast_line", false, false, verb in ["cast_line", "eat_meal", "wear"])
				if not bool(rdy_nh.get("ok", false)):
					return rdy_nh
		var busy: bool = false if stay_behind else (k.hero_life.busy(k) if cid == "clover" else false)
		if cid == "clover" and not stay_behind:
			if verb == "contribute_renovation":
				busy = k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or vil_h.life.mode != "awake"
			if verb in ["buy_display", "sell_pocket"] and k.is_clover_on_active_stage() and k.interior_stage.site_id == k.Cabin.SITE:
				busy = k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or vil_h.life.mode != "awake"
			if verb == "wear" or (verb in ["decorate", "set_light"] and (in_iw_hh or (k.is_clover_on_active_stage() and IsleIndoorWorldScript.is_player_home_site(String(k.interior_stage.site_id))))):
				busy = k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or vil_h.life.mode != "awake"
		if verb == "talk":
			if cid == "clover" and (busy or (k.is_resident_moving("clover") if stay_behind else k.player_controller.is_moving())):
				return {"ok": false, "reason": "busy"}
		if cid == "clover" and verb in ["set_rest", "eat_meal"]:
			if stay_behind:
				var sb_moving: bool = k.player_controller != null and bool(k.player_controller.is_resident_moving("clover"))
				var sb_waking := verb == "set_rest" and String(args.get("mode", "")) == "awake"
				busy = sb_moving or ((not sb_waking) and vil_h.life.mode != "awake")
			else:
				var allow_harbor_eat: bool = (verb == "eat_meal" and _is_cid_on_harbor("clover"))
				if allow_harbor_eat:
					var ui_blk_h: bool = k.ui_root == null or (bool(k.ui_root.call("is_autonomy_blocked")) if k.ui_root.has_method("is_autonomy_blocked") else bool(k.ui_root.is_input_blocked()))
					busy = k.onboarding.phase != "active" or ui_blk_h or k.swim_state.is_in_water() or k.fishing.cast_state != "idle" or vil_h.life.mode != "awake"
				else:
					busy = _needs_action_busy(k, verb, args)
		var harbor_blocked_here: bool = (not stay_behind) and (k.harbor_excursion != null and k.harbor_excursion.is_active) and not (verb in ["eat_meal", "cast_line", "wear"] and _is_cid_on_harbor(cid))
		if k.mystery_tour.is_active or harbor_blocked_here or (cid == "clover" and (busy or ((not stay_behind) and k.player_controller.is_moving()))):
			return {"ok": false, "reason": "player_priority_active"}
		if verb in ["buy_display", "sell_pocket"]:
			var required: String = "main"
			if verb == "buy_display":
				if not args.get("item_id") is String:
					return {"ok": false, "reason": "invalid_params"}
				required = k.villagers.cabin.sales_room(args.item_id)
				if required.is_empty():
					return {"ok": false, "reason": "unknown_item"}
			if cid == "clover" or _is_cid_visiting_home(cid):
				if not k.is_interior_active() or k._interior_stage.site_id != k.Cabin.SITE or k._interior_stage.room_id != required:
					return {"ok": false, "reason": "wrong_shop_room", "required_room": required}
			else:
				if k.villagers.cabin_pending:
					return {"ok": false, "reason": "cabin_not_placed"}
				var in_cab_p: bool = _is_shop_manager(cid) and k.autonomy != null and k.autonomy.is_partner_in_cabin(cid)
				if not in_cab_p:
					var near_cab := false
					var ros_c: Dictionary = k.villagers.roster
					var cab_owner: String = IsleVillagersScript.MANAGER_ID
					if ros_c.has(cab_owner):
						var hc_v: Variant = (ros_c[cab_owner] as Dictionary).get("house_cell", [-1, -1])
						if hc_v is Array and (hc_v as Array).size() >= 2 and int((hc_v as Array)[0]) >= 0:
							var cab_c := Vector2i(int((hc_v as Array)[0]), int((hc_v as Array)[1]))
							var p_cell_c := Navigation._resident_here_cell(k, cid)
							if p_cell_c.x >= 0 and absi(p_cell_c.x - (cab_c.x + 1)) <= 4 and absi(p_cell_c.y - (cab_c.y + 2)) <= 4:
								near_cab = true
					if not near_cab:
						return {"ok": false, "reason": "wrong_shop_room", "required_room": required}
		if verb == "arrange_display" and k.is_interior_active() and k._interior_stage.site_id == k.Cabin.SITE:
			return {"ok": false, "reason": "shop_occupied"}
		k._guard_clock_before_economic_op()
		if verb == "set_rest" and k.hero_life.elapsed >= 1.0:
			k.hero_life.advance(k)
	if verb == "cast_line" and (cid != "clover" or _is_cid_on_harbor(cid)):
		var amap_cl: Variant = k.call("_active_outdoor_map_for", cid) if k.has_method("_active_outdoor_map_for") else k.tile_map
		var water_nh := _parse_optional_cell_coords(args, amap_cl)
		if not bool(water_nh.get("ok", false)) or String(water_nh.get("mode", "")) != "explicit":
			return {"ok": false, "reason": "invalid_params"}
		return k.execute_resident_cast_line(cid, Vector2i(int(water_nh["cx"]), int(water_nh["cz"])), true, _commit_req_id_for(cid, ctx), payload, false)
	var result: Dictionary = sess_h.commit_op(cid, op, func() -> Dictionary:
		match verb:
			"talk":
				return Living.talk(k, cid, args)
			"wear":
				return Living.wear(k, args, cid)
			"set_light":
				return Living.set_light(k, args, cid)
			"decorate":
				if not k.autonomy.is_gen_current(cid, control_gen) or k.autonomy.get_owner(cid) == "player":
					return Yards.fail("player_priority_active")
				return Living.decorate(k, args, cid)
			"edit_document":
				if args.has("memory"):
					if not _is_int_like(args.get("revision")):
						return {"ok": false, "reason": "invalid_params"}
					return ResidentContext.update_memory(vil_h, cid, args)
				if args.get("text") is String and _is_int_like(args.get("revision")):
					var written: Dictionary = vil_h.write_document(cid, args.text, int(args.revision))
					if written.ok:
						written.document_revision = written.revision
					return written
			"propose_renovation":
				var pr_hid := String(args.get("home_id", "")).strip_edges()
				var pr_home: Variant = _resolve_renovation_home_for(k, cid, pr_hid)
				if pr_home == null or pr_home.get("renovation") == null:
					return {"ok": false, "reason": "unknown_home"}
				var bp_p: Dictionary = args.get("blueprint", {}) as Dictionary if args.get("blueprint") is Dictionary else {}
				if bp_p.is_empty():
					return {"ok": false, "reason": "missing_blueprint"}
				var draft_id_p := String(args.get("draft_id", ""))
				var title_p := String(args.get("title", "居民改建提案"))
				var note_p := String(args.get("note", ""))
				var pref_p := Vector2i(-999, -999)
				var po_p: Variant = args.get("preferred_origin", [])
				if po_p is Array and (po_p as Array).size() >= 2:
					pref_p = Vector2i(int((po_p as Array)[0]), int((po_p as Array)[1]))
				var saved_d: Dictionary = pr_home.renovation.save_draft(
					cid, draft_id_p, title_p, note_p, bp_p,
					pr_home, k.tile_map, k.onboarding, k.db, k.clock, pref_p
				)
				if bool(saved_d.get("ok", false)):
					k.villagers.life.record(k, "renovation_draft", "提交了改建草案「%s」" % title_p, {"home_id": String(pr_home.bound_home_id), "draft_id": String((saved_d["draft"] as Dictionary).get("id", ""))}, [cid])
				return saved_d
			"contribute_renovation":
				var cr_hid := String(args.get("home_id", "")).strip_edges()
				var cr_home: Variant = _resolve_renovation_home_for(k, cid, cr_hid)
				if cr_home == null or cr_home.get("renovation") == null:
					return {"ok": false, "reason": "unknown_home"}
				if not cr_home.renovation.is_preparing():
					return {"ok": false, "reason": "no_preparing_project"}
				var raw_b: Variant = args.get("bells", args.get("coins", args.get("funds", 0)))
				var bells_amt := int(raw_b) if _is_int_like(raw_b) else 0
				var mat_id := String(args.get("item_id", "")).strip_edges()
				var mat_qty := int(args.get("qty", 0)) if _is_int_like(args.get("qty", 0)) else 0
				if bells_amt <= 0 and (mat_id.is_empty() or mat_qty <= 0):
					return {"ok": false, "reason": "invalid_params"}
				var cr_wl: Variant = k.get_resident_wallet(cid)
				var cr_pk: Variant = k.get_resident_pockets(cid)
				var out_c := {"ok": true, "home_id": String(cr_home.bound_home_id)}
				if bells_amt > 0:
					var bf: Dictionary = cr_home.renovation.deposit_funds(cid, bells_amt, cr_wl, k.clock)
					if not bool(bf.get("ok", false)):
						return bf
					out_c["bells_deposited"] = int(bf.get("deposited", 0))
				if not mat_id.is_empty() and mat_qty > 0:
					var allow_home_m: bool = (k.get_resident_home_id(cid) == String(cr_home.bound_home_id))
					var mat_homes: Variant = k.get_shared_storage_homes(cr_home) if (allow_home_m and k.has_method("get_shared_storage_homes")) else cr_home
					var mf: Dictionary = cr_home.renovation.deposit_materials(cid, mat_id, mat_qty, cr_pk, mat_homes, k.db, k.clock, allow_home_m)
					if not bool(mf.get("ok", false)):
						return mf
					out_c["material_deposited"] = {"item_id": mat_id, "qty": int(mf.get("deposited", 0))}
				k.villagers.life.record(k, "renovation_contribute", "为住宅改建工程投入了筹备物资", out_c, [cid])
				return out_c
			"buy_display":
				if args.get("item_id") is String and args.get("stock_id") is String:
					var b_pk: Variant = k.call("get_resident_pockets", cid) if k.has_method("get_resident_pockets") else k.pockets
					var b_wl: Variant = k.call("get_resident_wallet", cid) if k.has_method("get_resident_wallet") else k.wallet
					var b_cl: Variant = k.call("get_resident_closet", cid) if k.has_method("get_resident_closet") else k.closet
					if bool(args.get("to_closet", false)):
						return k.villagers.cabin.buy_wearable_to_closet(k, args.item_id, args.stock_id, int(args.get("dye", 0)), bool(args.get("wear_now", false)), false, false, cid, b_cl, b_wl)
					return k.villagers.cabin.buy(k, args.item_id, args.stock_id, false, false, cid, b_pk, b_wl)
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
					var s_qty := 1
					if args.has("qty") and args["qty"] != null:
						if not _is_int_like(args["qty"]):
							return {"ok": false, "reason": "invalid_qty"}
						s_qty = int(args["qty"])
						if s_qty <= 0:
							return {"ok": false, "reason": "invalid_qty"}
					var s_pk: Variant = k.call("get_resident_pockets", cid) if k.has_method("get_resident_pockets") else k.pockets
					var s_wl: Variant = k.call("get_resident_wallet", cid) if k.has_method("get_resident_wallet") else k.wallet
					return k.Cabin.sell(k, int(args.slot), args.item, true, false, s_qty, cid, s_pk, s_wl)
			"eat_meal":
				if _is_int_like(args.get("slot")) and args.get("item") is Dictionary:
					return vil_h.life.eat(k, int(args.slot), args.item, true, cid)
			"set_rest":
				var mode_req := String(args.get("mode", ""))
				if mode_req not in ["sleep", "rest", "awake"]:
					return {"ok": false, "reason": "invalid_params"}
				var bd_r: Variant = vil_h.life if cid == "clover" else k.get_resident_body(cid)
				if bd_r == null:
					return {"ok": false, "reason": "not_resident"}
				if mode_req == "awake" and String(bd_r.mode) == "awake":
					var unch := {"ok": true, "mode": "awake", "unchanged": true}
					if cid != "clover":
						unch["actor_cid"] = cid
					return unch
				var at_home_r := false
				var bed_loc: Dictionary = {}
				if mode_req != "awake":
					if in_iw_hh:
						var r_hid := String(k.indoor_world.get_home_id(cid))
						var r_rid := String(k.indoor_world.get_room_id(cid))
						at_home_r = true
						var target_h_r: Variant = k.get_home_by_id(r_hid)
						var req_buid := String(args.get("uid", args.get("bed_uid", ""))).strip_edges()
						var req_slot := int(args.get("slot", -1)) if _is_int_like(args.get("slot", null)) else -1
						if target_h_r != null and target_h_r.rooms.has(r_rid):
							var r_items_b: Array = (target_h_r.rooms[r_rid] as Dictionary).get("items", []) as Array
							var chosen_bed: Dictionary = {}
							var chosen_seat: Dictionary = {}
							var cur_p_r: Vector3 = (k.indoor_world.get_presence(cid) as Dictionary).get("local_pos", Vector3.ZERO) as Vector3
							if not req_buid.is_empty():
								for bit_v in r_items_b:
									if bit_v is Dictionary and String((bit_v as Dictionary).get("uid", "")) == req_buid and k.db.item_has_tag(String((bit_v as Dictionary).get("id", "")), "bed"):
										chosen_bed = bit_v as Dictionary
										break
								if chosen_bed.is_empty():
									return {"ok": false, "reason": "missing_bed"}
								var sr_b: Dictionary = k.indoor_world.resolve_free_seat_in_home(k, cid, r_hid, r_rid, chosen_bed, cur_p_r, req_slot, true)
								if not bool(sr_b.get("ok", false)):
									return sr_b
								chosen_seat = sr_b["seat"] as Dictionary
							else:
								var saw_bed := false
								var last_bed_err := ""
								for bit_v in r_items_b:
									if not (bit_v is Dictionary):
										continue
									var bit := bit_v as Dictionary
									if not k.db.item_has_tag(String(bit.get("id", "")), "bed"):
										continue
									saw_bed = true
									var sr_b2: Dictionary = k.indoor_world.resolve_free_seat_in_home(k, cid, r_hid, r_rid, bit, cur_p_r, req_slot, true)
									if bool(sr_b2.get("ok", false)):
										chosen_bed = bit
										chosen_seat = sr_b2["seat"] as Dictionary
										break
									last_bed_err = String(sr_b2.get("reason", "bed_occupied"))
								if saw_bed and chosen_seat.is_empty():
									return {"ok": false, "reason": last_bed_err if not last_bed_err.is_empty() else "bed_occupied"}
							if not chosen_bed.is_empty() and not chosen_seat.is_empty():
								bed_loc = {
									"home_id": r_hid,
									"room": r_rid,
									"uid": String(chosen_bed.get("uid", "")),
									"slot": int(chosen_seat.get("slot", 0)),
								}
					elif cid == "clover":
						at_home_r = k.is_clover_physically_indoors() and k.is_clover_on_active_stage() and k.is_interior_active() and IsleIndoorWorldScript.is_player_home_site(String(k._interior_stage.site_id))
					else:
						at_home_r = k.autonomy != null and (bool(k.autonomy.is_partner_in_cabin(cid)) or bool(k.autonomy.is_partner_visiting_home(cid)))
				var rest_r: Dictionary = bd_r.change_rest(k, mode_req, at_home_r, bed_loc, cid)
				if bool(rest_r.get("ok", false)) and not bed_loc.is_empty():
					rest_r["bed"] = bed_loc.duplicate(true)
				return rest_r
			"cast_line":
				var water := _parse_optional_cell_coords(args, k.tile_map)
				if water.ok and water.get("mode") == "explicit":
					return k.hero_life.cast(k, Vector2i(water.cx, water.cz), false)
			"tend":
				if args.get("pid") is String and args.get("task", "") is String:
					if k.farming.ranch.data.houses.has(args.pid) or k.farming.ranch.data.stock.has(args.pid):
						return k.wildlife.agent_tend(args.pid,args.get("task",""))
					return k.hero_life.work(k, args.pid, false, args.get("task", ""))
		return {"ok": false, "reason": "invalid_params"}
	, _commit_req_id_for(cid, ctx), payload)
	if verb == "cast_line" and cid == "clover" and not result.get("replayed", false):
		k.hero_life.cast_feedback(k, result)
	if result.ok and not result.get("replayed", false):
		if verb == "talk":
			Living.show_turn(k, result)
		elif verb == "wear":
			k.refresh_resident_closet_appearance(cid)
			k.ui_root.refresh_all_views()
		elif verb == "set_light" and result.changed:
			# Refresh visual stage light ONLY if (result.home_id, result.room) is currently on-stage!
			var l_hid := String(result.get("home_id", "home_clover"))
			var l_rid := String(result.get("room", "main"))
			var l_on_stage: bool = bool(k.is_interior_active()) and k.interior_stage != null and String(k.interior_stage.site_id) == IsleIndoorWorldScript.canonical_home_site_id(l_hid) and String(k.interior_stage.room_id) == l_rid
			if l_on_stage:
				var l_ent: Dictionary = k.interior_stage.get_furniture_entry(String(result.uid))
				if cid == "clover" and k.player_actor != null and k.player_actor.visible:
					k.play_actor_interaction(k.player_actor, "interact_touch", l_ent.get("world_pos", Vector3.ZERO) as Vector3)
				if k.interior_stage.is_furniture_light_on(result.uid) != result.is_on:
					k.interior_stage.apply_furniture_light(result.uid, result.is_on)
				k._play_world_foley("lamp_on" if result.is_on else "lamp_off")
		elif verb == "decorate":
			if yard_action:
				Yards.refresh(k, cid)
			else:
				var d_hid := String(result.get("home_id", "home_clover"))
				var d_rid := String(result.get("room", ""))
				var d_on_stage: bool = bool(k.is_interior_active()) and k.interior_stage != null and (
					(String(k.interior_stage.site_id) == IsleIndoorWorldScript.canonical_home_site_id(d_hid) and (d_rid.is_empty() or String(k.interior_stage.room_id) == d_rid))
					or (cid == "starter_uchi" and String(k.interior_stage.site_id) == k.Cabin.SITE and String(k.interior_stage.room_id) == "upstairs")
				)
				if d_on_stage:
					k.interior_stage.reconcile(false)
					if cid == "clover" and k.player_actor != null and k.player_actor.visible:
						k.play_actor_interaction(k.player_actor, "place_item")
					k._play_world_foley("furniture_pop")
			k.ui_root.refresh_all_views()
		elif verb == "set_rest" and not result.get("unchanged", false):
			var bed_d: Dictionary = result.get("bed", {}) as Dictionary if (result.get("bed") is Dictionary) else {}
			if String(result.get("mode", "awake")) == "awake":
				if k.get("indoor_world") != null:
					k.indoor_world.stand_up_for(k, cid, true)
			elif not bed_d.is_empty() and k.get("indoor_world") != null and bool(k.indoor_world.is_indoors(cid)):
				k.indoor_world.sit_for(k, cid, String(bed_d.get("uid", "")), int(bed_d.get("slot", 0)), String(result.get("mode", "sleep")), "", true)
			if cid == "clover" and not stay_behind:
				if result.mode != "awake" and vil_h.life.home_rest:
					k.hero_life.resume_after_rest = true
				k.hero_life._show_rest(k)
			else:
				var act_sr := _find_actor(cid)
				if act_sr != null and is_instance_valid(act_sr):
					if String(result.get("mode", "awake")) == "awake":
						act_sr.clear_activity_posture()
						act_sr.clear_pixel_bubble()
					else:
						act_sr.set_activity_posture("napping")
						act_sr.show_pixel_bubble("sleep", "", 8.6)
				if k.ui_root != null:
					k.ui_root.refresh_all_views()
		elif verb == "eat_meal":
			var meal_iid := String((args.get("item", {}) as Dictionary).get("id", "")) if (args.get("item") is Dictionary) else ""
			var act_em: Variant = _find_actor(cid)
			if act_em != null and is_instance_valid(act_em):
				if not stay_behind:
					k.play_actor_interaction(act_em, "eat_item", Vector3.ZERO, meal_iid, "", "eat")
				act_em.show_pixel_bubble("coffee" if meal_iid == "cafe_takeout_coffee" else "apple", "", 2.6)
			if cid == _active_traveler_cid() or (not stay_behind and cid == "clover"):
				k._sync_player_handheld_prop()
			k.ui_root.refresh_all_views()
		elif verb == "tend":
			if result.get("pasture",false):
				k.play_actor_interaction(k.player_actor,"interact_touch",k.tile_map.cell_center_world(result.target[0],result.target[1]))
				k.ui_root.refresh_all_views()
			else:
				k.hero_life.feedback(k, args.pid, result)
		elif verb in ["propose_renovation", "contribute_renovation"]:
			if k.ui_root != null:
				k.ui_root.refresh_all_views()
		elif verb in ["buy_display", "sell_pocket", "arrange_display", "order_display"]:
			if verb in ["buy_display", "sell_pocket"] and String(result.get("status", "")) != "rolled_back" and not bool(result.get("rolled_back", false)) and k.has_method("is_visiting_home") and bool(k.is_visiting_home()) and k.get("home_visit") != null:
				k.home_visit.facts["购物"] = true
			var act_cab := _find_actor(cid)
			if act_cab == null and cid == "clover":
				act_cab = k.player_actor
			if verb == "buy_display":
				k.play_actor_interaction(act_cab, "pickup_surface", Vector3.ZERO, String(args.get("item_id", "")), "", "pickup")
				if bool(args.get("to_closet", false)) and bool(args.get("wear_now", false)):
					if k.has_method("refresh_resident_closet_appearance"):
						k.call("refresh_resident_closet_appearance", cid)
					elif cid != "clover":
						k._sync_main_island_npcs()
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
		if not isle_kernel.hero_life.plan.is_empty() and not browsing and verb not in ["edit_document", "preview_renovation", "propose_renovation", "create_ugc_item", "social_cue", "sketch_studio", "curate_space", "tabletop"]:
			return {"ok": false, "reason": "activity_in_progress"}
	return {"ok": true}


func _execute_resident_verb(bound_cid: String, verb: String, args: Dictionary) -> Dictionary:
	if isle_kernel == null:
		return super._execute_resident_verb(bound_cid, verb, args)
	var cid := bound_cid.strip_edges().to_lower()
	var stay_behind := _is_cid_stay_behind(cid)
	var cid_on_harbor := _is_cid_on_harbor(cid)
	var cid_visiting := _is_cid_visiting_home(cid)

	# Phase 5B: Stay-behind residents run strictly on the main island and NEVER leak into Harbor / Guest Island!
	if stay_behind:
		if verb.begins_with("harbor_"):
			return {"ok": false, "reason": "not_at_harbor"}
		if verb == "tabletop":
			return _exec_tabletop(cid, args)
		var sb_allowed := [
			"walk", "move_to", "stop", "idle", "stop_activity", "wait", "stand", "stand_up",
			"enter_home", "leave_home", "go_room", "sit", "read_book",
			"set_rest", "eat_meal", "wear", "wear_design", "clear_design", "manage_pocket",
			"talk", "react", "emote", "say", "edit_document",
		]
		if verb not in sb_allowed:
			return {"ok": false, "reason": "unavailable_during_travel"}

	if cid_visiting:
		var guard := _guard_state_for_verb(cid, verb)
		if not guard.ok:
			return guard
		if verb == "buy_display" and not args.get("to_closet", false):
			return isle_kernel.home_visit.ops.buy(String(args.get("item_id", "")), String(args.get("stock_id", "")))
		if verb in ["water_crop", "water_flower", "shake_tree", "harvest_crop"]:
			var cell := Vector2i(int(args.get("cx", -1)), int(args.get("cz", -1)))
			var target: Dictionary = isle_kernel.tile_map.get_any_placement_at(cell.x, cell.y)
			return isle_kernel.home_visit.ops.request({"shake_tree": "shake_tree", "harvest_crop": "harvest"}.get(verb, "water"), {"cx": cell.x, "cz": cell.y, "pid": target.get("id", "")})
		if verb not in ["say", "react", "emote", "walk", "move_to", "stop", "idle", "stop_activity", "wait", "tabletop", "cast_line", "buy_display", "sell_pocket", "enter_home", "go_room", "leave_home", "sit", "stand", "stand_up", "enter_water", "exit_water", "dive"]:
			return {"ok": false, "reason": "guest_action_forbidden"}
	var aut: Variant = isle_kernel.get("autonomy")
	var tour: Variant = isle_kernel.get("mystery_tour")
	var harbor: Variant = isle_kernel.get("harbor_excursion")
	var player_away: bool = (tour != null and bool(tour.get("is_active"))) or (harbor != null and bool(harbor.get("is_active")))
	var route_command := verb in ["start_activity", "cancel_activity", "finish_activity"]
	var hero_direct_verbs := [
		"talk", "wear", "decorate", "set_light", "edit_document",
		"preview_renovation", "propose_renovation", "contribute_renovation",
		"home_invite", "home_respond", "move_home", "enter_home", "leave_home", "go_room", "sit", "stand_up", "read_book", "renovation",
		"place_partner_cabin", "place_item", "wear_design", "clear_design", "craft_diy",
		"store_item", "manage_pocket", "claim_mail", "create_ugc_item", "post_letter", "gift",
		"buy_display", "sell_pocket", "pickup", "chop_tree", "hit_rock",
		"enter_water", "exit_water", "dive",
		"order_display", "arrange_display",
		"tend", "share_meal", "social_cue", "sketch_studio", "curate_space", "tabletop",
		"eat_meal", "set_rest", "cast_line",
	]
	# Transactional verbs check persisted receipts inside their handlers BEFORE mutable state guards.
	var self_guarded_verbs := [
		"start_activity",
		"talk", "wear", "decorate", "set_light", "edit_document", "preview_renovation",
		"propose_renovation", "contribute_renovation", "home_invite", "home_respond", "move_home", "enter_home", "leave_home", "go_room", "sit", "stand_up", "read_book", "renovation",
		"buy_display", "sell_pocket", "pickup",
		"chop_tree", "hit_rock", "enter_water", "exit_water", "dive",
		"order_display", "arrange_display", "tend", "share_meal", "social_cue",
		"sketch_studio", "curate_space", "tabletop", "eat_meal", "set_rest", "cast_line",
		"place_partner_cabin", "wear_design", "clear_design", "craft_diy", "store_item",
		"manage_pocket", "claim_mail", "create_ugc_item", "gift", "gift_player", "offer_item",
		"fish", "water_flower", "water_crop", "shake_tree", "donate_project",
		"place_item", "celebrate_event", "post_letter",
	]
	if verb not in self_guarded_verbs:
		var g_chk := _guard_state_for_verb(cid, verb)
		if not bool(g_chk.get("ok", false)):
			return g_chk
	if (cid_on_harbor or cid_visiting) and verb in ["walk", "move_to"]:
		return _exec_harbor_clover_walk(args, cid)
	if cid == "clover" and (not stay_behind) and isle_kernel.villagers.manager_only and not route_command and verb not in hero_direct_verbs:
		var clover_on_harbor_act := cid_on_harbor or cid_visiting
		var allow_harbor_leisure := clover_on_harbor_act and (verb in ["say", "react", "emote", "walk", "move_to"])
		if verb in ["walk", "move_to"] and isle_kernel.is_resident_swimming("clover"):
			var rx_sw: Variant = args.get("cx", args.get("x", null))
			var rz_sw: Variant = args.get("cz", args.get("z", null))
			if _is_int_like(rx_sw) and _is_int_like(rz_sw):
				return isle_kernel.swim_to_for("clover", Vector2i(int(rx_sw), int(rz_sw)), false, "agent")
			return {"ok": false, "reason": "in_water"}
		# Reactions and speech can accompany an autonomous walk without replacing its arrival action.
		var pc: Variant = isle_kernel.player_controller
		var along_route: bool = verb in ["say", "react", "emote"] and not pc.player_commanded_move and pc._pending_action.get("kind") == "local_work"
		if not allow_harbor_leisure and (isle_kernel.hero_life.busy(isle_kernel) or (pc.is_moving() and not along_route)):
			return {"ok": false, "reason": "player_priority_active"}
		if verb in ["walk", "move_to"]:
			if clover_on_harbor_act:
				return _exec_harbor_clover_walk(args, cid)
			var target := Navigation.destination(isle_kernel, args, _parse_optional_cell_coords(args, isle_kernel.tile_map))
			if not target.ok:
				return target
			if target.get("cell") is Vector2i and isle_kernel.has_method("get_player_cell"):
				target["cell"] = Navigation.resolve_unstacked_walk_cell(isle_kernel, cid, target["cell"] as Vector2i, isle_kernel.get_player_cell())
			return isle_kernel.hero_life.walk_to(isle_kernel, target)
		if verb not in ["say", "react", "emote"]:
			return {"ok": false, "reason": "unsupported_hero_action"}

	match verb:
		"start_activity", "cancel_activity", "finish_activity":
			if cid_on_harbor:
				return _exec_harbor_clover_activity(cid, verb, args)
			if cid != "clover":
				return {"ok": false, "reason": "wrong_role"}
			if verb == "start_activity":
				var g_sa := _guard_state_for_verb(cid, verb)
				if not bool(g_sa.get("ok", false)):
					return g_sa
			return isle_kernel.hero_life.direct(isle_kernel, verb, args)
		"talk", "wear", "decorate", "set_light", "edit_document", "preview_renovation", "propose_renovation", "contribute_renovation", "buy_display", "sell_pocket", "order_display", "arrange_display", "eat_meal", "set_rest", "cast_line":
			return _household_verb(cid, verb, args)
		"home_invite":
			return _exec_home_invite(cid, args)
		"home_respond":
			return _exec_home_respond(cid, args)
		"move_home":
			return _exec_move_home(cid, args)
		"enter_home":
			return _exec_enter_home(cid, args)
		"leave_home":
			return _exec_leave_home(cid, args)
		"go_room":
			return _exec_go_room(cid, args)
		"sit":
			return _exec_sit(cid, args)
		"stand_up":
			var g_su := _guard_state_for_verb(cid, "stand_up")
			if not bool(g_su.get("ok", false)):
				return g_su
			if cid_visiting or cid_on_harbor:
				isle_kernel._stand_up_if_seated(false, cid)
				return {"ok": true, "standing": true, "actor_cid": cid}
			if isle_kernel.get("indoor_world") != null and bool(isle_kernel.indoor_world.is_indoors(cid)):
				return isle_kernel.indoor_world.stand_up_for(isle_kernel, cid, false)
			return {"ok": true, "standing": true}
		"read_book":
			return _exec_read_book(cid, args)
		"renovation":
			return _exec_renovation(cid, args)
		"pickup":
			return _exec_pickup(cid, args)
		"chop_tree", "hit_rock":
			return _exec_gather(cid, verb, args)
		"enter_water", "exit_water", "dive":
			return _exec_swim_verb(cid, verb, args)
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
		"tabletop":
			return _exec_tabletop(cid, args)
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
		"gift":
			return _exec_gift(cid, args, player_away, false)
		"gift_player":
			return _exec_gift(cid, args, player_away, true)
		"react", "emote":
			var emo := String(args.get("reaction", args.get("emote", "sparkle"))).strip_edges().to_lower()
			var act := _find_actor(cid)
			if act != null:
				act.show_pixel_bubble(emo if not emo.is_empty() else "sparkle", "", 2.4, "", true)
				act.trigger_greet_hop()
			if (not stay_behind) and (cid_on_harbor or cid_visiting or (cid == "clover" and _multiplayer())) and isle_kernel.get("harbor_net") != null:
				isle_kernel.get("harbor_net").call("send_state", {"reaction": emo if not emo.is_empty() else "sparkle"})
			return {"ok": true, "emote": emo}
		"say":
			if args.has("text") and args["text"] != null and typeof(args["text"]) != TYPE_STRING:
				return {"ok": false, "reason": "invalid_params"}
			if args.has("target_fp") and args["target_fp"] != null and typeof(args["target_fp"]) != TYPE_STRING:
				return {"ok": false, "reason": "invalid_params"}
			if args.has("speech_gen") and args["speech_gen"] != null and (not _is_int_like(args["speech_gen"]) or int(args["speech_gen"]) < 0):
				return {"ok": false, "reason": "invalid_params"}
			if (not stay_behind) and (cid_on_harbor or cid_visiting or (cid == "clover" and _multiplayer())):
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
			## R3-09 / Phase 5B: THIS resident's own active outdoor map / nav (stay-behind uses main island map!).
			var tm: Variant = isle_kernel.call("_active_outdoor_map_for", cid) if isle_kernel.has_method("_active_outdoor_map_for") else isle_kernel.get("tile_map")
			var nav_m: Variant = isle_kernel.call("_active_outdoor_nav_for", cid) if isle_kernel.has_method("_active_outdoor_nav_for") else isle_kernel.get("tile_nav")
			if tm == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			if isle_kernel.has_method("get_resident_body"):
				var bd_walk: Variant = isle_kernel.call("get_resident_body", cid)
				if bd_walk != null and String(bd_walk.get("mode")) != "awake":
					return {"ok": false, "reason": "sleeping" if String(bd_walk.get("mode")) == "sleep" else "resting"}
			var is_swim_w: bool = isle_kernel.has_method("is_resident_swimming") and bool(isle_kernel.call("is_resident_swimming", cid))
			var rx_w: Variant = args.get("cx", args.get("x", null))
			var rz_w: Variant = args.get("cz", args.get("z", null))
			var tx := -1
			var tz := -1
			if rx_w != null or rz_w != null:
				if not _is_int_like(rx_w) or not _is_int_like(rz_w):
					return {"ok": false, "reason": "invalid_target_cell"}
				tx = int(rx_w)
				tz = int(rz_w)
				if is_swim_w:
					return isle_kernel.swim_to_for(cid, Vector2i(tx, tz), false, "agent")
			else:
				if is_swim_w:
					return {"ok": false, "reason": "in_water"}
				# Semantic targets (destination / pid / ...) resolve through the shared navigation helper.
				var target_w := Navigation.destination(isle_kernel, args, _parse_optional_cell_coords(args, tm), cid)
				if not bool(target_w.get("ok", false)):
					return {"ok": false, "reason": "invalid_target_cell"}
				var tc_w: Vector2i = target_w.get("cell", Vector2i(-1, -1)) as Vector2i
				tx = tc_w.x
				tz = tc_w.y
			var walkable_ok: bool = (bool(tm.call("in_bounds", tx, tz)) and (bool(nav_m.call("is_walkable", tx, tz)) if nav_m != null else bool(tm.call("get_walkable_land", tx, tz))))
			if not walkable_ok:
				return {"ok": false, "reason": "invalid_target_cell", "cell": [tx, tz]}
			var on_tour_w := isle_kernel.get("mystery_tour") != null and bool(isle_kernel.mystery_tour.is_active)
			var in_cab_w: bool = (not on_tour_w) and (aut != null and aut.has_method("is_partner_in_cabin") and bool(aut.call("is_partner_in_cabin", cid)))
			var in_home_visit_w: bool = (not on_tour_w) and (aut != null and aut.has_method("is_partner_visiting_home") and bool(aut.call("is_partner_visiting_home", cid)))
			var act := _find_actor(cid)
			if act == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			var start_c: Vector2i = Navigation._resident_here_cell(isle_kernel, cid)
			var unstacked_c: Vector2i = Navigation.resolve_unstacked_walk_cell(isle_kernel, cid, Vector2i(tx, tz), start_c)
			tx = unstacked_c.x
			tz = unstacked_c.y
			if nav_m != null:
				if bool(nav_m.call("is_walkable", start_c.x, start_c.y)):
					var p_chk: Dictionary = nav_m.call("find_path_cells", start_c, Vector2i(tx, tz)) as Dictionary
					if not bool(p_chk.get("ok", false)):
						return {"ok": false, "reason": "unreachable", "cell": [tx, tz]}
			# Unified frame-by-frame A* pathing: NO same-frame teleport.
			var wp: Vector3 = tm.call("cell_center_world", tx, tz) as Vector3
			var start_w: Vector3 = (tm.call("cell_center_world", start_c.x, start_c.y) as Vector3) if (in_cab_w or in_home_visit_w) else act.current_anchor_pos
			var run_fast_w := Vector2(wp.x - start_w.x, wp.z - start_w.z).length() >= 9.0
			var walk_r: Dictionary = isle_kernel.command_resident_walk(cid, wp, run_fast_w, "agent")
			if not bool(walk_r.get("ok", false)):
				return {"ok": false, "reason": String(walk_r.get("reason", "unreachable")), "cell": [tx, tz]}
			return {"ok": true, "cell": [tx, tz], "destination_cell": [tx, tz], "state": String(walk_r.get("state", "running")), "execution_id": int(walk_r.get("execution_id", 0))}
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
			if vil_f != null and bool(vil_f.get("manager_only")):
				return {"ok": false, "reason": "use_cast_line"}
			if vil_f == null or sess_f == null or (not _is_playable_resident(cid) and not (vil_f.get("roster") as Dictionary).has(cid)):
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
			if cid != "clover" and vil_w != null and bool(vil_w.get("manager_only")):
				var rdy_wf := _require_resident_ready(cid, false, false)
				if not bool(rdy_wf.get("ok", false)):
					return rdy_wf
			if vil_w == null or tm_w == null or sess_w == null or (not _is_playable_resident(cid) and not (vil_w.get("roster") as Dictionary).has(cid)):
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
			if cid != "clover" and vil_wc != null and bool(vil_wc.get("manager_only")):
				var rdy_wc := _require_resident_ready(cid, false, false)
				if not bool(rdy_wc.get("ok", false)):
					return rdy_wc
			if vil_wc == null or tm_wc == null or sess_wc == null or fm_wc == null or (not _is_playable_resident(cid) and not (vil_wc.get("roster") as Dictionary).has(cid)):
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
			if cid != "clover" and vil_t != null and bool(vil_t.get("manager_only")):
				var rdy_st := _require_resident_ready(cid, false, false)
				if not bool(rdy_st.get("ok", false)):
					return rdy_st
			if vil_t == null or tm_t == null or sess_t == null or (not _is_playable_resident(cid) and not (vil_t.get("roster") as Dictionary).has(cid)):
				return {"ok": false, "reason": "not_resident"}
			var act_t := _find_actor(cid)
			var my_cell_t := Navigation._resident_here_cell(isle_kernel, cid) if cid != "clover" else (tm_t.call("world_to_cell", act_t.position.x, act_t.position.z) as Vector2i if act_t != null else Vector2i(56, 48))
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
			if cid != "clover" and isle_kernel.villagers != null and bool(isle_kernel.villagers.manager_only):
				var rdy_ce := _require_resident_ready(cid, true, false)
				if not bool(rdy_ce.get("ok", false)):
					return rdy_ce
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
			return _exec_gift(cid, args, player_away, true)
		"post_letter":
			var mb: Variant = isle_kernel.get("mailbox")
			var clk: Variant = isle_kernel.get("clock")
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
			if cid != "clover" and isle_kernel.villagers != null and bool(isle_kernel.villagers.manager_only):
				var rdy_pl := _require_resident_ready(cid, true, false)
				if not bool(rdy_pl.get("ok", false)):
					return rdy_pl
			var sender_nm := _resident_display_name(cid)
			var dk := int(clk.call("get_current_day_key")) if clk != null else 0
			return sess.call("commit_op", cid, "agent_post_letter", func() -> Dictionary:
				var l := mb.call("deliver_letter", sender_nm, title, body, dk) as Dictionary
				return {"ok": true, "mail_id": String(l.get("id", ""))}
			, _commit_req_id_for(cid, ctx_l), req_l) as Dictionary
		"stand":
			var g_st := _guard_state_for_verb(cid, "stand")
			if not bool(g_st.get("ok", false)):
				return g_st
			if cid_visiting or cid_on_harbor:
				if isle_kernel != null and isle_kernel.has_method("_stand_up_if_seated"):
					isle_kernel._stand_up_if_seated(true, cid)
				if isle_kernel != null and isle_kernel.get("player_controller") != null and isle_kernel.player_controller.has_method("cancel_click_walk"):
					isle_kernel.player_controller.cancel_click_walk(true)
				return {"ok": true, "standing": true, "state": "idle", "actor_cid": cid, "visiting": cid_visiting}
			if isle_kernel != null and isle_kernel.get("indoor_world") != null and bool(isle_kernel.indoor_world.is_indoors(cid)):
				isle_kernel.indoor_world.stand_up_for(isle_kernel, cid, false)
				return {"ok": true, "standing": true, "state": "idle"}
			if isle_kernel != null and isle_kernel.get("player_controller") != null and isle_kernel.player_controller.has_method("cancel_resident_walk"):
				isle_kernel.player_controller.cancel_resident_walk(cid, false, "stand_verb")
			return {"ok": true, "standing": true, "state": "idle"}
		"idle", "stop", "stop_activity", "wait":
			if isle_kernel != null and isle_kernel.get("player_controller") != null and isle_kernel.player_controller.has_method("cancel_resident_walk"):
				isle_kernel.player_controller.cancel_resident_walk(cid, false, "stop_verb")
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
	if cid != "clover" and vil != null and bool(vil.get("manager_only")):
		var rdy_ugc := _require_resident_ready(cid, true, false)
		if not bool(rdy_ugc.get("ok", false)):
			return rdy_ugc
	if bool(sess.get("read_only")) or bool(sess.get("commit_unknown_locked")):
		return {"ok": false, "reason": "read_only_session"}
	var is_hero_creator := (cid == "clover" and vil != null and bool(vil.get("manager_only")))
	var pock_u: Variant = isle_kernel.get("pockets")
	var home_u: Variant = isle_kernel.get("home")
	if not is_hero_creator and not _is_playable_resident(cid) and (vil == null or not (vil.get("roster") as Dictionary).has(cid)):
		return {"ok": false, "reason": "not_resident"}
	if int(ugc.call("get_remaining_quota", cid, dk)) <= 0:
		return {"ok": false, "reason": "daily_ugc_quota_exceeded"}
	if is_hero_creator:
		var p_free := int(pock_u.call("count_free_slots")) if pock_u != null else 0
		var s_free := (int(home_u.call("get_storage_capacity")) - int(home_u.call("get_storage_used_count"))) if home_u != null else 0
		if p_free <= 0 and s_free <= 0:
			return {"ok": false, "reason": "pocket_full"}
	else:
		var partner_pk_u: Variant = isle_kernel.call("get_resident_pockets", cid) if isle_kernel.has_method("get_resident_pockets") else (vil.call("get_partner_pockets") if vil.has_method("get_partner_pockets") else null)
		if partner_pk_u != null:
			if int(partner_pk_u.call("count_free_slots")) <= 0:
				return {"ok": false, "reason": "villager_inventory_full"}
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
		# Publish runtime item to ContentDB BEFORE pocket space/insert checks for BOTH Clover and Partner!
		ugc.call("publish_runtime_item", iid)
		var delivered_to := "villager_inventory"
		if is_hero_creator:
			if pock_u != null and int(pock_u.call("count_free_slots")) > 0:
				var add_hr: Dictionary = pock_u.call("add_item", iid, 1) as Dictionary
				if not bool(add_hr.get("ok", false)):
					return add_hr
				delivered_to = "pockets"
			elif home_u != null:
				home_u.edit_storage().append({"id": iid, "qty": 1})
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
		if not already_defined and ugc.has_method("_revoke_stale_runtime_items"):
			ugc.call("_revoke_stale_runtime_items", ugc.get("defs"))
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
	if not Yards.OWNERS.has(cid):
		return Yards.fail("wrong_role")
	if not _is_int_like(args.get("cx")) or not _is_int_like(args.get("cz")) or not _is_int_like(args.get("rot", 0)) or not args.get("item_id") is String:
		return Yards.fail("invalid_args")
	if not isle_kernel.db.has_item(args.item_id):
		return Yards.fail("unknown_item")
	var fp := Yards.Yard.Trees.compute_outdoor_tile_footprint(args.item_id, isle_kernel.db, int(args.get("rot", 0)))
	var area := Rect2i(Vector2i(args.cx, args.cz), fp)
	var porch := IsleVillagerAutonomyScript.resolve_cabin_porch_cell(isle_kernel.villagers, isle_kernel.tile_map, null, "starter_uchi")
	if porch.x >= 0 and area.has_point(porch):
		return Yards.fail("blocks_doorway")
	if not isle_kernel.is_interior_active() and area.has_point(isle_kernel.get_player_cell()):
		return Yards.fail("overlaps_player")
	var op := args.duplicate(true)
	op.kind = "place"
	op.room = "yard:" + Yards.OWNERS[cid]
	op.item = args.get("item_id", "")
	op.rot = args.get("rot", 0)
	op.source = "pocket"
	if not op.has("slot"):
		op.slot = Yards.inventory(isle_kernel, cid, "pocket").find_custom(func(it): return it is Dictionary and it.get("id") == op.item and not Yards.locked(it))
	return _household_verb(cid, "decorate", op)


func _exec_gift(cid: String, args: Dictionary, player_away: bool = false, is_gift_player_alias: bool = false) -> Dictionary:
	## Symmetric N-resident gifting (`gift`) and legacy alias (`gift_player` / `offer_item`).
	## Transfers strictly from sender's own non-protected pockets/inventory into recipient's pockets (or hero mailbox).
	var item_id := String(args.get("item_id", "")).strip_edges()
	var note := String(args.get("note", "这是我为你准备的心意礼物，希望你喜欢！")).strip_edges().left(160)
	var vil: Variant = isle_kernel.get("villagers")
	var mb: Variant = isle_kernel.get("mailbox")
	var db: Variant = isle_kernel.get("db")
	var clk: Variant = isle_kernel.get("clock")
	var sess: Variant = isle_kernel.get("session")
	if vil == null or sess == null or item_id.is_empty():
		return {"ok": false, "reason": "invalid_args"}
	var is_mgr_mode := bool(vil.get("manager_only"))
	var raw_target: Variant = args.get("target", args.get("target_cid", null))
	var explicit_target := false
	var target_cid := ""
	if raw_target != null:
		if not (raw_target is String):
			return {"ok": false, "reason": "invalid_params"}
		target_cid = String(raw_target).strip_edges().to_lower()
		explicit_target = not target_cid.is_empty()
	if explicit_target:
		if target_cid == cid:
			return {"ok": false, "reason": "invalid_target"}
		if is_mgr_mode:
			if not _is_playable_resident(target_cid):
				return {"ok": false, "reason": "unknown_target"}
		elif target_cid != "clover":
			return {"ok": false, "reason": "unknown_target"}
	elif is_gift_player_alias and cid != "clover":
		target_cid = "clover"
	else:
		var cands: Array[String] = []
		if is_mgr_mode and isle_kernel.has_method("list_resident_ids"):
			for raw_other in isle_kernel.call("list_resident_ids"):
				var o := String(raw_other).strip_edges().to_lower()
				if not o.is_empty() and o != cid:
					cands.append(o)
		elif cid != "clover":
			cands.append("clover")
		if cands.is_empty():
			return {"ok": false, "reason": "no_target"}
		if cands.size() > 1:
			return {"ok": false, "reason": "ambiguous_target", "candidates": cands}
		target_cid = cands[0]

	var verb_nm := "gift_player" if (is_gift_player_alias and not explicit_target) else "gift"
	var op_g := "agent_gift_player" if verb_nm == "gift_player" else "agent_gift"
	var ctx_g := _extract_req_ctx(args)
	var req_g := {"verb": verb_nm, "item_id": item_id, "note": note}
	if verb_nm == "gift":
		req_g["target"] = target_cid
	var hit_g := _precheck_persisted_receipt(sess, cid, op_g, ctx_g, req_g)
	if bool(hit_g.get("found", false)):
		if bool(hit_g.get("conflict", false)):
			return {"ok": false, "reason": "request_id_conflict"}
		return hit_g["result"] as Dictionary
	var g_g := _guard_state_for_verb(cid, verb_nm)
	if not bool(g_g.get("ok", false)):
		return g_g
	if IsleVillagersScript.is_ungiftable_item_id(item_id, db):
		return {"ok": false, "reason": "ungiftable_item"}
	if is_mgr_mode and not _is_playable_resident(cid):
		return {"ok": false, "reason": "not_resident"}
	if player_away:
		return {"ok": false, "reason": "player_away"}
	if cid == "clover" and (isle_kernel.hero_life.busy(isle_kernel) or isle_kernel.player_controller.is_moving()):
		return {"ok": false, "reason": "player_priority_active"}
	if cid != "clover":
		if is_mgr_mode:
			var rdy_g := _require_resident_ready(cid, true, false)
			if not bool(rdy_g.get("ok", false)):
				return rdy_g
		elif isle_kernel.player_controller != null and isle_kernel.player_controller.is_resident_moving(cid):
			return {"ok": false, "reason": "resident_moving"}

	var sender_nm := _resident_display_name(cid)
	var target_nm := _resident_display_name(target_cid)
	var item_nm := String(db.call("get_item_name", item_id)) if db != null else item_id
	var dk := int(clk.call("get_current_day_key")) if clk != null else 0
	var commit_req_id := _commit_req_id_for(cid, ctx_g)
	var g_res := sess.call("commit_op", cid, op_g, func() -> Dictionary:
		var it_d: Dictionary = {}
		if is_mgr_mode and isle_kernel.has_method("get_resident_pockets"):
			var src_pk: Variant = isle_kernel.call("get_resident_pockets", cid)
			if src_pk == null:
				return {"ok": false, "reason": "not_resident"}
			var found_idx := -1
			var saw_protected := false
			for si in range(int(src_pk.capacity)):
				var sd: Dictionary = src_pk.get_slot(si)
				if sd.is_empty() or String(sd.get("id", "")) != item_id:
					continue
				if Living.Life.protected(sd) or bool(src_pk.is_slot_protected(si)) or si == int(src_pk.equipped_slot):
					saw_protected = true
					continue
				found_idx = si
				break
			if found_idx < 0:
				return {"ok": false, "reason": "protected" if saw_protected else "item_not_found"}
			var rm_p: Dictionary = src_pk.remove_slot(found_idx, 1)
			if not bool(rm_p.get("ok", false)):
				return rm_p
			it_d = (rm_p.get("removed", {}) as Dictionary).duplicate(true)
		else:
			var rm: Dictionary = vil.call("remove_item_from_villager_inventory", cid, item_id) as Dictionary
			if not bool(rm.get("ok", false)):
				return rm
			it_d = (rm.get("item", {}) as Dictionary).duplicate(true)
		var var_s := String(it_d.get("variant", ""))
		var meta_d := (it_d.get("meta", {}) as Dictionary).duplicate(true)
		if is_mgr_mode:
			meta_d["gift_from"] = cid
			meta_d["protected"] = true
		var dst_pk: Variant = isle_kernel.call("get_resident_pockets", target_cid) if (is_mgr_mode and isle_kernel.has_method("get_resident_pockets")) else isle_kernel.get("pockets")
		var dest := "pockets"
		if dst_pk != null and bool(dst_pk.call("can_add", item_id, 1, var_s, meta_d)):
			dst_pk.call("add_item", item_id, 1, -1, var_s, meta_d)
		elif target_cid == "clover" and mb != null:
			mb.call("deliver_letter", sender_nm, "送你的「%s」" % item_nm, note, dk, {"item_id": item_id, "qty": 1, "variant": var_s, "meta": meta_d})
			dest = "mailbox"
		else:
			return {"ok": false, "reason": "player_pocket_full" if target_cid == "clover" else "target_pocket_full"}
		if is_mgr_mode:
			vil.life.record(isle_kernel, "gift", "把「%s」送给了%s" % [item_nm, target_nm], {"item_id": item_id, "target": target_cid, "delivered_to": dest}, [cid, target_cid])
		return {"ok": true, "item_id": item_id, "target": target_cid, "delivered_to": dest}
	, commit_req_id, req_g) as Dictionary
	if bool(g_res.get("ok", false)) and not bool(g_res.get("replayed", false)):
		var act_g := _find_actor(cid)
		if act_g != null:
			var dst_act_g := _find_actor(target_cid)
			isle_kernel.play_actor_interaction(act_g, "present_item", dst_act_g.current_anchor_pos if dst_act_g != null else Vector3.ZERO)
			act_g.show_pixel_bubble("gift", "", 2.4)
		if isle_kernel.get("ui_root") != null:
			isle_kernel.ui_root.refresh_all_views()
	return g_res


func _exec_gift_player(cid: String, args: Dictionary, player_away: bool = false) -> Dictionary:
	return _exec_gift(cid, args, player_away, true)




func _require_hero_ready(cid: String, allow_indoor: bool = true) -> Dictionary:
	var k := isle_kernel
	if k == null or not k.villagers.manager_only or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	if cid != "clover":
		return {"ok": false, "reason": "wrong_role"}
	if k.mystery_tour.is_active or (k.harbor_excursion != null and k.harbor_excursion.is_active) or k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake" or k.player_controller.is_moving():
		return {"ok": false, "reason": "player_priority_active"}
	var clover_indoors: bool = k.is_clover_physically_indoors() if k.has_method("is_clover_physically_indoors") else (
		(k.get("indoor_world") != null and bool(k.indoor_world.is_indoors("clover")))
		or (k.is_interior_active() and bool(k._interior_stage.get("player_actor_placed")))
	)
	if not allow_indoor and clover_indoors:
		return {"ok": false, "reason": "must_be_outdoors"}
	return {"ok": true}


func _exec_pickup(cid: String, args: Dictionary) -> Dictionary:
	## Symmetric ground pickup verb for ALL playable residents ("clover", "starter_uchi", "res_*", ...).
	## Checks persisted IsleSession receipt BEFORE mutable guards, enforces live reach &
	## expected_pid, and commits atomically via IsleKernel.execute_resident_pickup.
	var k := isle_kernel
	if k == null or not k.villagers.manager_only or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "pickup_item", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var guard := _guard_state_for_verb(cid, "pickup")
	if not bool(guard.get("ok", false)):
		return guard
	if cid == "clover" and (k.hero_life.busy(k) or k.player_controller.is_moving()):
		return {"ok": false, "reason": "player_priority_active"}
	var rdy_pk := _require_resident_ready(cid, false, false)
	if not bool(rdy_pk.get("ok", false)):
		return rdy_pk
	var amap: Variant = k.tile_map
	if amap == null:
		return {"ok": false, "reason": "not_ready"}
	var cell := Vector2i(-1, -1)
	var expected_pid := String(args.get("expected_pid", "")).strip_edges()
	var pid_arg := String(args.get("pid", "")).strip_edges()
	if not pid_arg.is_empty():
		var p_d: Dictionary = amap.placements.get(pid_arg, {}) as Dictionary
		if p_d.is_empty():
			return {"ok": false, "reason": "nothing_here"}
		cell = Vector2i(int(p_d.get("cx", -1)), int(p_d.get("cz", -1)))
		expected_pid = pid_arg
	else:
		var parsed := _parse_optional_cell_coords(args, amap)
		if not bool(parsed.get("ok", false)) or String(parsed.get("mode", "")) != "explicit":
			return {"ok": false, "reason": "invalid_params"}
		cell = Vector2i(int(parsed["cx"]), int(parsed["cz"]))
	return k.execute_resident_pickup(cid, cell, expected_pid, _commit_req_id_for(cid, ctx), payload, true)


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
	if is_relocate:
		return Yards.fail("player_only")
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
			if k.has_method("_sync_residents_and_homes_metadata"):
				k.call("_sync_residents_and_homes_metadata")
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


func _require_resident_ready(cid: String, allow_indoor: bool = true, allow_swimming: bool = false, allow_sleeping_in_water: bool = false, allow_harbor_traveler: bool = false) -> Dictionary:
	var k := isle_kernel
	var stay_behind := _is_cid_stay_behind(cid)
	var cid_on_harbor := _is_cid_on_harbor(cid)
	var cid_visiting := _is_cid_visiting_home(cid)
	var vil_r: Variant = _main_mod_for(cid, "villagers")
	if k == null or vil_r == null or not bool(vil_r.manager_only) or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	if cid == "clover" and not stay_behind:
		if not allow_swimming and not (allow_harbor_traveler and cid_on_harbor) and not cid_visiting:
			return _require_hero_ready(cid, allow_indoor)
		var hero_water_escape: bool = allow_sleeping_in_water and k.swim_state != null and bool(k.swim_state.is_in_water())
		var hb_blk_h: bool = (not allow_harbor_traveler) and k.harbor_excursion != null and k.harbor_excursion.is_active
		if k.mystery_tour.is_active or hb_blk_h or k.fishing.cast_state != "idle" or (vil_r.life.mode != "awake" and not hero_water_escape) or k.player_controller.is_moving():
			return {"ok": false, "reason": "player_priority_active"}
		if not allow_indoor and k.is_interior_active():
			return {"ok": false, "reason": "must_be_outdoors"}
		var ui_blk := k.ui_root == null or (bool(k.ui_root.call("is_autonomy_blocked")) if k.ui_root.has_method("is_autonomy_blocked") else bool(k.ui_root.is_input_blocked()))
		if ui_blk:
			return {"ok": false, "reason": "player_priority_active"}
		return {"ok": true}
	var allow_hb_nh := allow_harbor_traveler and cid_on_harbor
	if k.mystery_tour.is_active or ((not stay_behind) and (not allow_hb_nh) and k.harbor_excursion != null and k.harbor_excursion.is_active):
		return {"ok": false, "reason": "player_priority_active"}
	if k.autonomy != null and k.autonomy.has_method("get_owner") and String(k.autonomy.call("get_owner", cid)) == "player":
		return {"ok": false, "reason": "player_priority_active"}
	if k.player_controller != null and k.player_controller.is_resident_moving(cid):
		return {"ok": false, "reason": "resident_moving"}
	if not allow_swimming and k.is_resident_swimming(cid):
		return {"ok": false, "reason": "in_water"}
	if k.fishing != null and k.fishing.is_resident_casting(cid):
		return {"ok": false, "reason": "busy"}
	var bd: Variant = vil_r.life if cid == "clover" else k.get_resident_body(cid)
	var allow_water_escape: bool = allow_sleeping_in_water and bool(k.is_resident_swimming(cid))
	if bd != null and bd.mode != "awake" and not allow_water_escape:
		return {"ok": false, "reason": "sleeping"}
	if cid_on_harbor or cid_visiting:
		if not allow_indoor and k.is_interior_active():
			return {"ok": false, "reason": "must_be_outdoors"}
		return {"ok": true}
	var in_iw_r: bool = k.get("indoor_world") != null and bool(k.indoor_world.is_indoors(cid))
	if not allow_indoor and (in_iw_r or (k.autonomy != null and (k.autonomy.is_partner_in_cabin(cid) or k.autonomy.is_partner_visiting_home(cid)))):
		return {"ok": false, "reason": "must_be_outdoors"}
	return {"ok": true}


func _exec_gather(cid: String, verb: String, args: Dictionary) -> Dictionary:
	## Symmetric resource gathering (`chop_tree` & `hit_rock`) for ALL playable residents.
	var k := isle_kernel
	if k == null or not k.villagers.manager_only or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, verb, ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var guard := _guard_state_for_verb(cid, verb)
	if not bool(guard.get("ok", false)):
		return guard
	var rdy := _require_resident_ready(cid, false, false)
	if not bool(rdy.get("ok", false)):
		return rdy
	var amap: Variant = k.call("_active_outdoor_map_for", cid) if k.has_method("_active_outdoor_map_for") else k.tile_map
	if amap == null:
		return {"ok": false, "reason": "not_ready"}
	var pid_g := String(args.get("pid", "")).strip_edges()
	var cell_g := Vector2i(-1, -1)
	if pid_g.is_empty():
		var parsed := _parse_optional_cell_coords(args, amap)
		if not bool(parsed.get("ok", false)) or String(parsed.get("mode", "")) != "explicit":
			return {"ok": false, "reason": "invalid_params"}
		cell_g = Vector2i(int(parsed["cx"]), int(parsed["cz"]))
	return k.execute_resident_gather(cid, verb, pid_g, cell_g, _commit_req_id_for(cid, ctx), payload, true)


func _exec_swim_verb(cid: String, verb: String, args: Dictionary) -> Dictionary:
	## Symmetric swimming & diving verbs (`enter_water`, `exit_water`, `dive`) for ALL playable residents.
	var k := isle_kernel
	if k == null or not k.villagers.manager_only or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var guard := _guard_state_for_verb(cid, verb)
	if not bool(guard.get("ok", false)):
		return guard
	var allow_swim := (verb != "enter_water")
	var allow_sleep_escape := (verb == "exit_water")
	var rdy := _require_resident_ready(cid, false, allow_swim, allow_sleep_escape)
	if not bool(rdy.get("ok", false)):
		return rdy
	var amap: Variant = k.call("_active_outdoor_map_for", cid) if k.has_method("_active_outdoor_map_for") else k.tile_map
	var target_cell := Vector2i(-1, -1)
	if args.has("cx") or args.has("cz") or args.has("x") or args.has("z"):
		var parsed := _parse_optional_cell_coords(args, amap)
		if not bool(parsed.get("ok", false)):
			return {"ok": false, "reason": String(parsed.get("reason", "invalid_params"))}
		if String(parsed.get("mode", "")) == "explicit":
			target_cell = Vector2i(int(parsed["cx"]), int(parsed["cz"]))
	if verb == "enter_water":
		return k.enter_water_for(cid, target_cell)
	if verb == "exit_water":
		return k.exit_water_for(cid, target_cell)
	if verb == "dive":
		return k.start_dive_for(cid)
	return {"ok": false, "reason": "invalid_params"}


func _exec_design_wear(cid: String, verb: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var sess_dw: Variant = _main_session_for(cid)
	var designs_dw: Variant = _main_mod_for(cid, "designs")
	var vil_dw: Variant = _main_mod_for(cid, "villagers")
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var op := "agent_" + verb
	var prior := _precheck_persisted_receipt(sess_dw, cid, op, ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_dw := _guard_state_for_verb(cid, verb)
	if not bool(g_dw.get("ok", false)):
		return g_dw
	var rdy := _require_resident_ready(cid, true, false)
	if not bool(rdy.get("ok", false)):
		return rdy
	if k.is_resident_swimming(cid):
		return {"ok": false, "reason": "in_water"}
	var cl_dw: Variant = k.get_resident_closet(cid)
	if cl_dw == null:
		return {"ok": false, "reason": "not_resident"}
	var res: Dictionary = sess_dw.commit_op(cid, op, func() -> Dictionary:
		if not cl_dw.bootstrapped:
			var base_r: Dictionary = k.get_resident_recipe(cid)
			if not base_r.is_empty():
				cl_dw.bootstrap_from_recipe(base_r)
		if verb == "clear_design":
			var slot_c := String(args.get("slot", "outfit")).strip_edges()
			var clr: Dictionary = cl_dw.set_worn_design("", "", slot_c)
			if bool(clr.get("ok", false)):
				clr["actor_cid"] = cid
			return clr
		var design_id := String(args.get("design_id", "")).strip_edges()
		if design_id.is_empty() or designs_dw == null or designs_dw.get_slot_by_id(design_id).is_empty():
			return {"ok": false, "reason": "unknown_design"}
		var garment_id := String(args.get("garment_id", "canvas_tee")).strip_edges()
		var slot_id := String(args.get("slot", "")).strip_edges()
		var wr: Dictionary = cl_dw.set_worn_design(design_id, garment_id, slot_id)
		if bool(wr.get("ok", false)):
			var d_nm := String(designs_dw.get_slot_by_id(design_id).get("name", design_id))
			if vil_dw != null and vil_dw.get("life") != null:
				vil_dw.life.record(k, "wear_design", "换上了自制图案「%s」" % d_nm, {"design_id": design_id, "slot": String(wr.get("slot", slot_id))}, [cid])
			wr["actor_cid"] = cid
		return wr
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		k.refresh_resident_closet_appearance(cid)
		k.ui_root.refresh_all_views()
	return res


func _has_nearby_crafting_station(k: Node, st_kind: String, cid: String = "clover") -> bool:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	var want_stove := (st_kind == "cooking")
	if k.get("indoor_world") != null and bool(k.indoor_world.is_indoors(key)):
		var in_hid := String(k.indoor_world.get_home_id(key))
		var in_rid := String(k.indoor_world.get_room_id(key))
		var in_home: Variant = k.call("get_home_by_id", in_hid) if k.has_method("get_home_by_id") else null
		if in_home != null and in_home.rooms.has(in_rid):
			var r_items: Array = (in_home.rooms[in_rid] as Dictionary).get("items", []) as Array
			for item in r_items:
				if not (item is Dictionary):
					continue
				var iid := String((item as Dictionary).get("id", ""))
				if want_stove and (k.db.item_has_tag(iid, "cooking") or k.db.item_has_tag(iid, "stove")):
					return true
				if not want_stove and k.db.item_has_tag(iid, "workbench"):
					return true
		return false
	if key == "clover" and k.is_interior_active() and bool(k._interior_stage.get("player_actor_placed")):
		for item in k._interior_stage.get_room_items():
			var iid := String(item.get("id", ""))
			if want_stove and (k.db.item_has_tag(iid, "cooking") or k.db.item_has_tag(iid, "stove")):
				return true
			if not want_stove and k.db.item_has_tag(iid, "workbench"):
				return true
		return false
	var pc: Vector2i = k.get_player_cell() if key == "clover" else Navigation._resident_here_cell(k, key)
	var amap: Variant = k.tile_map if key == "clover" else (k.call("_active_outdoor_map_for", key) if k.has_method("_active_outdoor_map_for") else k.tile_map)
	if amap == null or pc.x < 0:
		return false
	if not want_stove:
		var po_wb: Vector2i = amap.get_plaza_origin() + Vector2i(5, 1)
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
			if not amap.in_bounds(cx, cz):
				continue
			var pd: Dictionary = amap.get_placement_at(cx, cz)
			if pd.is_empty():
				continue
			var pid := String(pd.get("id", ""))
			if checked_pids.has(pid):
				continue
			checked_pids[pid] = true
			var iid := String(pd.get("item_id", pd.get("def_id", "")))
			var pkind := String(pd.get("kind", ""))
			if want_stove:
				if k.db.item_has_tag(iid, "cooking") or k.db.item_has_tag(iid, "stove"):
					return true
			else:
				if pkind == "workbench" or k.db.item_has_tag(iid, "workbench"):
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
	var rdy := _require_resident_ready(cid, true, false)
	if not bool(rdy.get("ok", false)):
		return rdy
	var pk_c: Variant = k.get_resident_pockets(cid)
	var tr_c: Variant = k.get_resident_tool_ring(cid)
	var bd_c: Variant = k.get_resident_body(cid)
	if pk_c == null:
		return {"ok": false, "reason": "not_resident"}
	var recipe_id := String(args.get("recipe_id", "")).strip_edges()
	var raw_qty: Variant = args.get("qty", 1)
	if not _is_int_like(raw_qty):
		return {"ok": false, "reason": "invalid_params"}
	var batch_qty := clampi(int(raw_qty), 1, 5)
	var is_freeform_cook := args.has("ingredients") or args.has("variant") or recipe_id == "freeform_cook"
	if not is_freeform_cook and recipe_id.is_empty():
		return {"ok": false, "reason": "invalid_params"}
	var st_kind: String = "cooking" if is_freeform_cook else k.diy.get_recipe_station_kind(recipe_id)
	if not _has_nearby_crafting_station(k, st_kind, cid):
		return {"ok": false, "reason": "station_not_nearby", "required_station": "stove" if st_kind == "cooking" else "workbench"}
	var pull_home_default := (st_kind == "cooking")
	var use_home_flag := bool(args.get("use_home_storage", pull_home_default))
	var use_home: Variant = (k.get_shared_homes_for_materials(cid) if k.has_method("get_shared_homes_for_materials") else k.get_resident_home(cid)) if use_home_flag else null
	var use_miles: Variant = k.nook_miles if cid == "clover" else null
	var dt_ck: Dictionary = k.clock.get_datetime() if k.get("clock") != null else {"month": 6}
	var cook_ctx := {
		"season": k.clock.get_season_id() if k.get("clock") != null else "",
		"month": int(dt_ck.get("month", 6)),
		"hemisphere": k.clock.hemisphere if k.get("clock") != null else "north",
		"is_lake": k.tile_map != null and k.tile_map.is_lake(),
	} if st_kind == "cooking" else {}
	var cur_dk: int = int(k.clock.get_current_day_key()) if k.get("clock") != null else 0
	var res: Dictionary = k.session.commit_op(cid, "agent_craft_diy", func() -> Dictionary:
		var cr: Dictionary
		if is_freeform_cook:
			var f_spec := {
				"method": String(args.get("method", "stew")),
				"glaze": String(args.get("glaze", "cream")),
				"seed": int(args.get("seed", 0)) if _is_int_like(args.get("seed", 0)) else 0,
				"ingredients": args.get("ingredients", []),
				"variant": String(args.get("variant", "")),
				"dish_name": String(args.get("dish_name", args.get("name", ""))),
				"dish_note": String(args.get("dish_note", args.get("note", ""))),
				"save_recipe": bool(args.get("save_recipe", false)),
			}
			cr = k.diy.cook_freeform(f_spec, pk_c, use_miles, batch_qty, IsleHousekeepingScript.excluded(k, cid), cook_ctx, use_home, cid, cur_dk)
		else:
			cr = k.diy.craft_on(recipe_id, pk_c, st_kind, use_miles, batch_qty, IsleHousekeepingScript.excluded(k, cid), cook_ctx, use_home, null, cid)
		if bool(cr.get("ok", false)):
			var verb_zh := "做了" if st_kind == "cooking" else "制作"
			var out_nm := String(cr.get("dish_name", ""))
			if out_nm.is_empty():
				out_nm = k.db.get_item_name(String(cr.get("output", "")))
			k.villagers.life.record(k, st_kind, verb_zh + out_nm + " ×%d" % int(cr.get("qty", 1)), {"item_id": String(cr.get("output", "")), "variant": String(cr.get("variant", ""))}, [cid])
			if cid == "clover":
				k.villagers.life.effort(2)
			elif bd_c != null:
				bd_c.effort(2)
			if tr_c != null:
				tr_c.auto_fill_from_pockets(pk_c, k.db)
			if k.has_method("note_resident_habit_in_tx"):
				k.call("note_resident_habit_in_tx", cid, "cook" if st_kind == "cooking" else "craft", "agent")
			cr["actor_cid"] = cid
		return cr
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		var out_iid := String(res.get("output", ""))
		var out_var := String(res.get("variant", ""))
		var act_cd: Variant = k.player_actor if cid == "clover" else _find_actor(cid)
		if act_cd != null and is_instance_valid(act_cd):
			k.play_actor_interaction(act_cd, "cook_stir" if st_kind == "cooking" else "craft_work", Vector3.ZERO, out_iid, "", "pickup")
		if k.thumb_baker != null and k.thumb_baker.has_method("queue_bake_item"):
			k.thumb_baker.call("queue_bake_item", out_iid, out_var)
		k.ui_root.refresh_all_views()
	return res


func _resolve_renovation_home_for(k: Node, cid: String, requested_home_id: String = "") -> Variant:
	var req_h := requested_home_id.strip_edges()
	if not req_h.is_empty():
		return k.get_home_by_id(req_h)
	var own_h: Variant = k.get_resident_home(cid)
	if own_h != null:
		return own_h
	return k.get_home_by_id("home_clover")


func _exec_home_invite(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	if k == null or not k.villagers.manager_only or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var g := _guard_state_for_verb(cid, "home_invite")
	if not bool(g.get("ok", false)):
		return g
	var rdy_hi := _require_resident_ready(cid, true, false)
	if not bool(rdy_hi.get("ok", false)):
		return rdy_hi
	if k.has_method("is_away_from_main_island") and bool(k.call("is_away_from_main_island")):
		return {"ok": false, "reason": "away_from_island"}
	var raw_target: Variant = args.get("target", args.get("target_cid", ""))
	if not (raw_target is String) or String(raw_target).strip_edges().is_empty():
		return {"ok": false, "reason": "invalid_params"}
	var target_hid := String(args.get("home_id", args.get("target_home_id", ""))).strip_edges()
	return k.housing.invite_to_home(k, cid, String(raw_target), target_hid)


func _exec_home_respond(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	if k == null or not k.villagers.manager_only or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "move_resident_home", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g := _guard_state_for_verb(cid, "home_respond")
	if not bool(g.get("ok", false)):
		return g
	var rdy_hr := _require_resident_ready(cid, true, false)
	if not bool(rdy_hr.get("ok", false)):
		return rdy_hr
	var raw_iid: Variant = args.get("invite_id", "")
	var raw_acc: Variant = args.get("accept", null)
	if not (raw_iid is String) or String(raw_iid).strip_edges().is_empty() or not (raw_acc is bool):
		return {"ok": false, "reason": "invalid_params"}
	return k.housing.respond_home_invite(k, cid, String(raw_iid), bool(raw_acc), _commit_req_id_for(cid, ctx), payload)


func _exec_move_home(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	if k == null or not k.villagers.manager_only or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "move_resident_home", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g := _guard_state_for_verb(cid, "move_home")
	if not bool(g.get("ok", false)):
		return g
	var rdy_mh := _require_resident_ready(cid, true, false)
	if not bool(rdy_mh.get("ok", false)):
		return rdy_mh
	var raw_hid: Variant = args.get("home_id", args.get("target_home_id", ""))
	if not (raw_hid is String) or String(raw_hid).strip_edges().is_empty():
		return {"ok": false, "reason": "invalid_params"}
	return k.housing.move_resident_home(k, cid, cid, String(raw_hid), false, _commit_req_id_for(cid, ctx), payload)


func _exec_enter_home(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var stay_behind := _is_cid_stay_behind(cid)
	var cid_visiting := _is_cid_visiting_home(cid)
	var vil_eh: Variant = _main_mod_for(cid, "villagers")
	if k == null or vil_eh == null or not bool(vil_eh.manager_only) or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var g := _guard_state_for_verb(cid, "enter_home")
	if not bool(g.get("ok", false)):
		return g
	var on_tour_eh := k.get("mystery_tour") != null and bool(k.mystery_tour.is_active)
	if on_tour_eh or ((not stay_behind) and (not cid_visiting) and k.has_method("is_away_from_main_island") and bool(k.call("is_away_from_main_island"))):
		return {"ok": false, "reason": "away_from_island"}
	if k.is_resident_swimming(cid):
		return {"ok": false, "reason": "in_water"}
	if k.fishing != null and k.fishing.is_resident_casting(cid):
		return {"ok": false, "reason": "busy"}
	var bd: Variant = vil_eh.life if cid == "clover" else k.get_resident_body(cid)
	if bd != null and String(bd.mode) != "awake":
		return {"ok": false, "reason": "resting"}
	var raw_hid: Variant = args.get("home_id", "")
	var raw_rid: Variant = args.get("room_id", args.get("room", "main"))
	if (raw_hid != null and not (raw_hid is String)) or (raw_rid != null and not (raw_rid is String)):
		return {"ok": false, "reason": "invalid_params"}
	var hid := String(raw_hid).strip_edges() if raw_hid != null else ""
	var rid := String(raw_rid).strip_edges() if raw_rid != null else "main"
	if rid.is_empty():
		rid = "main"
	if cid_visiting:
		if not hid.is_empty() and hid != "home_clover" and hid != "home:player":
			return {"ok": false, "reason": "unknown_home"}
		if k.home_visit == null or not k.home_visit.can_enter("home:player", rid):
			return {"ok": false, "reason": "private_room"}
		if k.is_interior_active() and k.interior_stage != null and String(k.interior_stage.site_id) == "home:player":
			if String(k.interior_stage.room_id) == rid:
				return {"ok": true, "site_id": "home:player", "room_id": rid, "actor_cid": cid, "visiting": true}
			var sw_v: Dictionary = k.switch_interior_room(rid)
			if bool(sw_v.get("ok", false)):
				sw_v["actor_cid"] = cid
				sw_v["visiting"] = true
			return sw_v
		var eh_v: Dictionary = k.enter_player_home(rid)
		if bool(eh_v.get("ok", false)):
			eh_v["actor_cid"] = cid
			eh_v["visiting"] = true
		return eh_v
	if hid.is_empty():
		hid = String(k.get_resident_home_id(cid)).strip_edges()
	if hid.is_empty() or not k.homes.has_home(hid):
		return {"ok": false, "reason": "unknown_home"}
	var hent: Dictionary = k.homes.get_home_entry(hid)
	if String(hent.get("kind", "")) != "player_home":
		return {"ok": false, "reason": "not_player_home"}
	var target_site := IsleIndoorWorldScript.canonical_home_site_id(hid)
	if (not stay_behind) and target_site == "home:player" and k.home_visit != null and not k.home_visit.can_enter("home:player", rid):
		return {"ok": false, "reason": "private_room"}
	var door_c: Vector2i = k.get_home_door_cell(hid)
	if door_c.x < 0:
		return {"ok": false, "reason": "home_not_built"}
	# Enforce ~4.5-tile door reach when currently outdoors (or entering a different home)
	if not k.indoor_world.is_in_home(cid, hid):
		var here_c: Vector2i = Navigation._resident_here_cell(k, cid)
		if here_c.x >= 0 and Vector2(here_c - door_c).length() > 4.6:
			return {"ok": false, "reason": "too_far_from_door", "door_cell": [door_c.x, door_c.y]}
	var skip_stage: bool = stay_behind or not IsleIndoorWorldScript.stage_follows_resident(k, cid)
	return k.indoor_world.enter_home_for(k, cid, hid, rid, "front", skip_stage)


func _exec_leave_home(cid: String, _args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var stay_behind := _is_cid_stay_behind(cid)
	var cid_visiting := _is_cid_visiting_home(cid)
	var vil_lh: Variant = _main_mod_for(cid, "villagers")
	if k == null or vil_lh == null or not bool(vil_lh.manager_only) or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var g := _guard_state_for_verb(cid, "leave_home")
	if not bool(g.get("ok", false)):
		return g
	if cid_visiting:
		if not k.is_interior_active() or k.interior_stage == null:
			return {"ok": false, "reason": "not_in_home"}
		var ex_v: Dictionary = k.exit_interior()
		if bool(ex_v.get("ok", false)):
			ex_v["actor_cid"] = cid
			ex_v["visiting"] = true
		return ex_v
	if not k.indoor_world.is_indoors(cid):
		if cid == "clover" and (not stay_behind) and k.is_clover_on_active_stage():
			return k.exit_interior_for_clover() if k.has_method("exit_interior_for_clover") else k.exit_interior()
		var on_tour_lh: bool = k.get("mystery_tour") != null and bool(k.mystery_tour.is_active)
		if cid != "clover" and not on_tour_lh and k.autonomy != null:
			if k.autonomy.is_partner_in_cabin(cid):
				var out_act: Variant = k._outdoor_resident_actor(cid)
				var tm_c: Variant = k._active_outdoor_map_for(cid)
				var nav_c: Variant = k._active_outdoor_nav_for(cid)
				var porch_c: Vector2i = k.autonomy.resolve_cabin_porch_cell(k.villagers, tm_c, nav_c, cid) as Vector2i if tm_c != null else Vector2i(-1, -1)
				if out_act == null or tm_c == null or porch_c.x < 0:
					return {"ok": false, "reason": "no_door"}
				var porch_w: Vector3 = tm_c.cell_center_world(porch_c.x, porch_c.y) as Vector3
				if k.is_interior_active() and k.interior_stage != null and k.interior_stage.has_method("remove_indoor_npc"):
					k.interior_stage.remove_indoor_npc(cid)
				k.autonomy.emerge_partner_from_cabin(cid, k.world_props, 45.0)
				k._ensure_resident_runtime(cid)["location"] = "outdoors"
				out_act.current_anchor_pos = porch_w
				out_act.position = porch_w
				out_act.visible = true
				if k.player_controller != null:
					k.player_controller.register_resident_mover(cid, out_act, true, false)
					k._bind_mover_map_for(cid)
				k._sync_view_target_and_hud(false)
				k._last_partner_presence_sig = k._partner_presence_sig()
				return {"ok": true, "char_id": cid, "site": "outdoors", "from_site": "partner_cabin", "cell": [porch_c.x, porch_c.y]}
			if k.autonomy.has_method("is_partner_visiting_home") and bool(k.autonomy.call("is_partner_visiting_home", cid)):
				var out_h: Variant = k._outdoor_resident_actor(cid)
				var tm_h: Variant = k._active_outdoor_map_for(cid)
				var door_c: Vector2i = k.resolve_home_door_cell(cid) as Vector2i
				if out_h == null or tm_h == null or door_c.x < 0:
					return {"ok": false, "reason": "no_door"}
				var door_w: Vector3 = tm_h.cell_center_world(door_c.x, door_c.y) as Vector3
				if k.is_interior_active() and k.interior_stage != null and k.interior_stage.has_method("remove_indoor_npc"):
					k.interior_stage.remove_indoor_npc(cid)
				k.autonomy.set_partner_visiting_home(cid, false, k.world_props)
				k._ensure_resident_runtime(cid)["location"] = "outdoors"
				out_h.current_anchor_pos = door_w
				out_h.position = door_w
				out_h.visible = true
				if k.player_controller != null:
					k.player_controller.register_resident_mover(cid, out_h, true, false)
					k._bind_mover_map_for(cid)
				k._sync_view_target_and_hud(false)
				k._last_partner_presence_sig = k._partner_presence_sig()
				return {"ok": true, "char_id": cid, "site": "outdoors", "from_site": "home:player", "cell": [door_c.x, door_c.y]}
		return {"ok": false, "reason": "not_in_home"}
	# Wake cleanly if leaving while resting/sleeping
	var bd: Variant = vil_lh.life if cid == "clover" else k.get_resident_body(cid)
	if bd != null and String(bd.mode) != "awake":
		var sess_lh: Variant = _main_session_for(cid)
		var wake_r: Dictionary = sess_lh.commit_op(cid, "leave_home_wake", func() -> Dictionary:
			return bd.change_rest(k, "awake", false, {}, cid)
		)
		if not bool(wake_r.get("ok", false)):
			return wake_r
		if cid == "clover" and not stay_behind:
			k.hero_life._show_rest(k)
	return k.indoor_world.exit_home_for(k, cid, false)


func _exec_go_room(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var cid_visiting := _is_cid_visiting_home(cid)
	var vil_gr: Variant = _main_mod_for(cid, "villagers")
	if k == null or vil_gr == null or not bool(vil_gr.manager_only) or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var g := _guard_state_for_verb(cid, "go_room")
	if not bool(g.get("ok", false)):
		return g
	var raw_rid: Variant = args.get("room_id", args.get("room", ""))
	if not (raw_rid is String) or String(raw_rid).strip_edges().is_empty():
		return {"ok": false, "reason": "invalid_params"}
	var tgt_rid := String(raw_rid).strip_edges()
	if cid_visiting:
		if not k.is_interior_active() or k.interior_stage == null:
			return {"ok": false, "reason": "not_in_home"}
		if String(k.interior_stage.site_id) == "home:player" and k.home_visit != null and not k.home_visit.can_enter("home:player", tgt_rid):
			return {"ok": false, "reason": "private_room"}
		var sw_gr: Dictionary = k.switch_interior_room(tgt_rid)
		if bool(sw_gr.get("ok", false)):
			sw_gr["actor_cid"] = cid
			sw_gr["visiting"] = true
		return sw_gr
	return k.indoor_world.switch_room_for(k, cid, tgt_rid)


func _exec_sit(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var cid_visiting := _is_cid_visiting_home(cid)
	var vil_si: Variant = _main_mod_for(cid, "villagers")
	if k == null or vil_si == null or not bool(vil_si.manager_only) or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var g := _guard_state_for_verb(cid, "sit")
	if not bool(g.get("ok", false)):
		return g
	var bd: Variant = vil_si.life if cid == "clover" else k.get_resident_body(cid)
	if bd != null and String(bd.mode) != "awake":
		return {"ok": false, "reason": "resting"}
	var raw_uid: Variant = args.get("uid", "")
	if raw_uid != null and not (raw_uid is String):
		return {"ok": false, "reason": "invalid_params"}
	var slot_i := -1
	if args.has("slot") and args["slot"] != null:
		if not _is_int_like(args["slot"]) or int(args["slot"]) < 0:
			return {"ok": false, "reason": "invalid_params"}
		slot_i = int(args["slot"])
	var want_uid := String(raw_uid).strip_edges() if raw_uid != null else ""
	if cid_visiting:
		if not k.is_interior_active() or k.interior_stage == null or k.player_actor == null:
			return {"ok": false, "reason": "not_in_home"}
		var hint_v: Vector3 = k.player_actor.current_anchor_pos as Vector3
		var seat_v: Dictionary = {}
		if not want_uid.is_empty():
			var fent_v: Dictionary = k.interior_stage.get_furniture_entry(want_uid)
			if fent_v.is_empty() or not k.db.item_has_tag(String(fent_v.get("id", "")), "seat"):
				return {"ok": false, "reason": "missing_seat"}
			seat_v = k._resolve_free_indoor_seat(fent_v, hint_v, slot_i)
		else:
			for it_v in k.interior_stage.get_room_items():
				if not (it_v is Dictionary):
					continue
				var it_uid := String((it_v as Dictionary).get("uid", ""))
				var it_id := String((it_v as Dictionary).get("id", ""))
				if it_uid.is_empty() or not k.db.item_has_tag(it_id, "seat"):
					continue
				var fent_c: Dictionary = k.interior_stage.get_furniture_entry(it_uid)
				if fent_c.is_empty():
					continue
				var cand_s: Dictionary = k._resolve_free_indoor_seat(fent_c, hint_v, slot_i)
				if not cand_s.is_empty():
					seat_v = cand_s
					break
		if seat_v.is_empty():
			return {"ok": false, "reason": "seat_occupied"}
		k._take_seat(seat_v, true)
		return {"ok": true, "seated": true, "uid": String(seat_v.get("uid", "")), "slot": int(seat_v.get("slot", 0)), "actor_cid": cid, "visiting": true}
	return k.indoor_world.sit_for(k, cid, want_uid, slot_i, "sit", "", false)


func _exec_read_book(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var vil_rb: Variant = _main_mod_for(cid, "villagers")
	if k == null or vil_rb == null or not bool(vil_rb.manager_only) or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var g := _guard_state_for_verb(cid, "read_book")
	if not bool(g.get("ok", false)):
		return g
	var bd: Variant = vil_rb.life if cid == "clover" else k.get_resident_body(cid)
	if bd != null and String(bd.mode) != "awake":
		return {"ok": false, "reason": "resting"}
	var raw_shelf: Variant = args.get("bookshelf_uid", "")
	var raw_seat: Variant = args.get("seat_uid", "")
	if (raw_shelf != null and not (raw_shelf is String)) or (raw_seat != null and not (raw_seat is String)):
		return {"ok": false, "reason": "invalid_params"}
	return k.indoor_world.read_book_for(k, cid, String(raw_shelf).strip_edges() if raw_shelf != null else "", String(raw_seat).strip_edges() if raw_seat != null else "")


func _exec_renovation(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	if k == null or not k.villagers.manager_only or not _is_playable_resident(cid) or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var op_r := String(args.get("op", args.get("action", ""))).strip_edges().to_lower()
	if not (op_r in RENOVATION_OPS):
		return {"ok": false, "reason": "invalid_params"}
	var req_hid := String(args.get("home_id", "")).strip_edges()
	var target_home: Variant = _resolve_renovation_home_for(k, cid, req_hid)
	if target_home == null or target_home.get("renovation") == null:
		return {"ok": false, "reason": "unknown_home"}
	var target_hid := String(target_home.bound_home_id)
	var op_name := "agent_renovation_" + op_r
	if op_r not in ["observe_renovation", "preview_renovation"]:
		var prior := _precheck_persisted_receipt(k.session, cid, op_name, ctx, payload)
		if bool(prior.get("found", false)):
			return prior.get("result", {"ok": false, "reason": "request_id_conflict"})

	var g_r := _guard_state_for_verb(cid, "renovation")
	if not bool(g_r.get("ok", false)):
		return g_r
	if op_r == "observe_renovation":
		var h_occ_obs: Array = k.get_home_residents(target_hid) as Array
		var include_priv: bool = (k.get_resident_home_id(cid) == target_hid) or (cid == "clover" and h_occ_obs.is_empty())
		var summary: Dictionary = target_home.renovation.build_observation_summary(target_home, k.clock, include_priv)
		if not include_priv and target_home.renovation.has_active_project():
			var ap_o: Dictionary = target_home.renovation.active_project as Dictionary
			var rb_o: Variant = ap_o.get("refundable_bells_by_cid", {})
			if rb_o is Dictionary and (rb_o as Dictionary).has(cid):
				var my_rb := int((rb_o as Dictionary)[cid])
				if my_rb > 0 and summary.get("active_project") is Dictionary:
					(summary["active_project"] as Dictionary)["my_refundable_bells"] = my_rb
		return {"ok": true, "home_id": target_hid, "renovation": summary}
	if op_r == "preview_renovation":
		var bp_in: Dictionary = args.get("blueprint", {}) as Dictionary if args.get("blueprint") is Dictionary else {}
		if bp_in.is_empty():
			bp_in = target_home.get_effective_blueprint()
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
		var q: Dictionary = target_home.renovation.quote_blueprint(bp_in, target_home, k.tile_map, k.onboarding, k.db, pref_o)
		return {"ok": true, "dry_run": true, "home_id": target_hid, "quote": q, "proposals": proposals}

	var rdy_ren := _require_resident_ready(cid, true, false)
	if not bool(rdy_ren.get("ok", false)):
		return rdy_ren
	if k.has_method("is_away_from_main_island") and bool(k.call("is_away_from_main_island")):
		return {"ok": false, "reason": "away_from_island"}
	if op_r in ["revise_project", "cancel_project", "start_construction"]:
		var h_occ: Array = k.get_home_residents(target_hid) as Array
		if k.get_resident_home_id(cid) != target_hid and not (cid == "clover" and h_occ.is_empty()):
			return {"ok": false, "reason": "not_home_resident"}
	k._guard_clock_before_economic_op()

	var wl_cid: Variant = k.get_resident_wallet(cid)
	var pk_cid: Variant = k.get_resident_pockets(cid)
	var tx_r: Dictionary = k.session.commit_op(cid, op_name, func() -> Dictionary:
		var live_h: Variant = k.get_home_by_id(target_hid)
		if live_h == null or live_h.get("renovation") == null:
			return {"ok": false, "reason": "unknown_home"}
		match op_r:
			"propose_renovation":
				var bp_p: Dictionary = args.get("blueprint", {}) as Dictionary if args.get("blueprint") is Dictionary else {}
				if bp_p.is_empty():
					return {"ok": false, "reason": "missing_blueprint"}
				var draft_id_p := String(args.get("draft_id", ""))
				var title_p := String(args.get("title", "居民改建提案"))
				var note_p := String(args.get("note", ""))
				var pref_p := Vector2i(-999, -999)
				var po_p: Variant = args.get("preferred_origin", [])
				if po_p is Array and (po_p as Array).size() >= 2:
					pref_p = Vector2i(int((po_p as Array)[0]), int((po_p as Array)[1]))
				var saved_d: Dictionary = live_h.renovation.save_draft(
					cid, draft_id_p, title_p, note_p, bp_p,
					live_h, k.tile_map, k.onboarding, k.db, k.clock, pref_p
				)
				if bool(saved_d.get("ok", false)):
					k.villagers.life.record(k, "renovation_draft", "提交了改建草案「%s」" % title_p, {"home_id": target_hid, "draft_id": String((saved_d["draft"] as Dictionary).get("id", ""))}, [cid])
				return saved_d
			"deposit_funds":
				var raw_amt: Variant = args.get("amount", args.get("bells", args.get("coins", 0)))
				if not _is_int_like(raw_amt) or int(raw_amt) <= 0:
					return {"ok": false, "reason": "invalid_amount"}
				var df_r: Dictionary = live_h.renovation.deposit_funds(cid, int(raw_amt), wl_cid, k.clock)
				if bool(df_r.get("ok", false)):
					df_r["home_id"] = target_hid
					k.villagers.life.record(k, "renovation_contribute", "为住宅改建出资 %d G" % int(df_r.get("deposited", 0)), {"home_id": target_hid, "bells": int(df_r.get("deposited", 0))}, [cid])
				return df_r
			"deposit_materials":
				var iid_m := String(args.get("item_id", "")).strip_edges()
				var raw_qm: Variant = args.get("qty", 0)
				if iid_m.is_empty() or not _is_int_like(raw_qm) or int(raw_qm) <= 0:
					return {"ok": false, "reason": "invalid_qty"}
				var allow_h_src: bool = (k.get_resident_home_id(cid) == target_hid)
				var dm_homes: Variant = k.get_shared_storage_homes(live_h) if (allow_h_src and k.has_method("get_shared_storage_homes")) else live_h
				var dm_r: Dictionary = live_h.renovation.deposit_materials(cid, iid_m, int(raw_qm), pk_cid, dm_homes, k.db, k.clock, allow_h_src)
				if bool(dm_r.get("ok", false)):
					dm_r["home_id"] = target_hid
					k.villagers.life.record(k, "renovation_contribute", "为住宅改建投入了材料", {"home_id": target_hid, "item_id": iid_m, "qty": int(dm_r.get("deposited", 0))}, [cid])
				return dm_r
			"commission_procurement":
				var iid_p := String(args.get("item_id", "")).strip_edges()
				var raw_qp: Variant = args.get("qty", 0)
				if iid_p.is_empty() or not _is_int_like(raw_qp) or int(raw_qp) <= 0:
					return {"ok": false, "reason": "invalid_qty"}
				var cp_r: Dictionary = live_h.renovation.commission_procurement("player", iid_p, int(raw_qp), wl_cid, k.clock, cid)
				if bool(cp_r.get("ok", false)):
					cp_r["home_id"] = target_hid
					k.villagers.life.record(k, "renovation_contribute", "为住宅改建委托了建材采购", {"home_id": target_hid, "item_id": iid_p, "qty": int((cp_r.get("order", {}) as Dictionary).get("qty_ordered", 0))}, [cid])
				return cp_r
			"revise_project":
				var h_occ_r: Array = k.get_home_residents(target_hid) as Array
				if k.get_resident_home_id(cid) != target_hid and not (cid == "clover" and h_occ_r.is_empty()):
					return {"ok": false, "reason": "not_home_resident"}
				var new_bp_r: Dictionary = args.get("blueprint", {}) as Dictionary if args.get("blueprint") is Dictionary else {}
				if new_bp_r.is_empty():
					return {"ok": false, "reason": "missing_blueprint"}
				var pref_r := Vector2i(-999, -999)
				var po_r: Variant = args.get("preferred_origin", [])
				if po_r is Array and (po_r as Array).size() >= 2:
					pref_r = Vector2i(int((po_r as Array)[0]), int((po_r as Array)[1]))
				var rv_r: Dictionary = live_h.renovation.revise_active_project("player", new_bp_r, live_h, Callable(k, "get_resident_wallet"), k.tile_map, k.onboarding, k.db, pref_r)
				if bool(rv_r.get("ok", false)):
					if args.get("move_yard") is bool:
						live_h.renovation.active_project["move_yard"] = bool(args["move_yard"])
					rv_r["home_id"] = target_hid
				return rv_r
			"cancel_project":
				var h_occ_c: Array = k.get_home_residents(target_hid) as Array
				if k.get_resident_home_id(cid) != target_hid and not (cid == "clover" and h_occ_c.is_empty()):
					return {"ok": false, "reason": "not_home_resident"}
				var cn_r: Dictionary = live_h.renovation.cancel_active_project("player", Callable(k, "get_resident_wallet"))
				if bool(cn_r.get("ok", false)):
					cn_r["home_id"] = target_hid
				return cn_r
			"start_construction":
				var h_occ_s: Array = k.get_home_residents(target_hid) as Array
				if k.get_resident_home_id(cid) != target_hid and not (cid == "clover" and h_occ_s.is_empty()):
					return {"ok": false, "reason": "not_home_resident"}
				var exp_h := String(args.get("expected_quote_hash", ""))
				var use_ln := bool(args.get("use_loan", false))
				var st_r: Dictionary = live_h.renovation.start_construction("player", exp_h, use_ln, live_h, Callable(k, "get_resident_wallet"), k.tile_map, k.onboarding, k.db, k.clock, cid)
				if bool(st_r.get("ok", false)):
					st_r["home_id"] = target_hid
				return st_r
		return {"ok": false, "reason": "invalid_params"}
	, _commit_req_id_for(cid, ctx), payload)

	if bool(tx_r.get("ok", false)) and not bool(tx_r.get("replayed", false)):
		if op_r == "start_construction":
			k._refresh_after_house_visual_change(false, false, target_hid)
		elif k.ui_root != null:
			k.ui_root.refresh_all_views()
	return tx_r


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
	var rdy := _require_resident_ready(cid, true, false)
	if not bool(rdy.get("ok", false)):
		return rdy
	var req_hid := String(args.get("home_id", "")).strip_edges()
	var cur_hid := String(k.get_resident_home_id(cid)).strip_edges()
	if not req_hid.is_empty() and req_hid != cur_hid:
		return {"ok": false, "reason": "not_home_resident"}
	var action_hid := req_hid if not req_hid.is_empty() else cur_hid
	var target_home: Variant = k.get_home_by_id(action_hid)
	if target_home == null:
		return {"ok": false, "reason": "not_home_resident"}
	var in_target_home: bool = false
	if k.get("indoor_world") != null and bool(k.indoor_world.is_indoors(cid)) and String(k.indoor_world.get_home_id(cid)) == action_hid:
		in_target_home = true
	elif cid == "clover" and k.is_interior_active() and bool(k._interior_stage.get("player_actor_placed")) and IsleIndoorWorldScript.is_player_home_site(String(k._interior_stage.site_id)) and IsleIndoorWorldScript.home_id_from_site_id(String(k._interior_stage.site_id)) == action_hid:
		in_target_home = true
	if not in_target_home:
		return {"ok": false, "reason": "must_be_at_home"}
	var mode := String(args.get("mode", "deposit")).strip_edges().to_lower()
	if not _is_int_like(args.get("slot", null)):
		return {"ok": false, "reason": "invalid_params"}
	var raw_sq: Variant = args.get("qty", 1)
	if not _is_int_like(raw_sq):
		return {"ok": false, "reason": "invalid_params"}
	var slot_idx := int(args["slot"])
	var qty := maxi(1, int(raw_sq))
	var res_pk: Variant = k.get_resident_pockets(cid)
	if res_pk == null:
		return {"ok": false, "reason": "not_resident"}
	var res: Dictionary = k.session.commit_op(cid, "agent_store_item", func() -> Dictionary:
		# Stale in-flight old-home action guard: re-verify residence at commit time!
		if String(k.get_resident_home_id(cid)).strip_edges() != action_hid:
			return {"ok": false, "reason": "not_home_resident"}
		var live_h: Variant = k.get_home_by_id(action_hid)
		if live_h == null:
			return {"ok": false, "reason": "not_home_resident"}
		if mode == "deposit":
			var p_it: Dictionary = res_pk.get_slot(slot_idx)
			if not p_it.is_empty() and Living.Life.protected(p_it):
				return {"ok": false, "reason": "protected"}
			return live_h.deposit_from_pocket(slot_idx, res_pk, k.db, cid)
		if mode == "withdraw":
			return live_h.withdraw_to_pocket(slot_idx, qty, res_pk, k.db)
		if mode == "fridge_deposit":
			var pf_it: Dictionary = res_pk.get_slot(slot_idx)
			if not pf_it.is_empty() and Living.Life.protected(pf_it):
				return {"ok": false, "reason": "protected"}
			return live_h.deposit_to_fridge(slot_idx, res_pk, k.db, cid)
		if mode == "fridge_withdraw":
			return live_h.withdraw_from_fridge(slot_idx, qty, res_pk, k.db)
		return {"ok": false, "reason": "invalid_mode"}
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		var act_st: Variant = k.player_actor if cid == "clover" else _find_actor(cid)
		if act_st != null and is_instance_valid(act_st):
			k.play_actor_interaction(act_st, "place_item" if "deposit" in mode else "pickup_surface", Vector3.ZERO, String(res.get("item_id", "")), "", "place" if "deposit" in mode else "pickup")
		k.ui_root.refresh_all_views()
	return res


func _exec_manage_pocket(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var sess_mp: Variant = _main_session_for(cid)
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(sess_mp, cid, "agent_manage_pocket", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_mp := _guard_state_for_verb(cid, "manage_pocket")
	if not bool(g_mp.get("ok", false)):
		return g_mp
	var rdy_mp := _require_resident_ready(cid, true, false)
	if not bool(rdy_mp.get("ok", false)):
		return rdy_mp
	var target_pk: Variant = k.call("get_resident_pockets", cid) if k.has_method("get_resident_pockets") else k.pockets
	if target_pk == null:
		return {"ok": false, "reason": "not_resident"}
	var op_m := String(args.get("op", "")).strip_edges().to_lower()
	if op_m == "unlock":
		return {"ok": false, "reason": "player_only_unlock"}
	var res: Dictionary = sess_mp.commit_op(cid, "agent_manage_pocket", func() -> Dictionary:
		if op_m == "sort":
			target_pk.sort_pockets()
			return {"ok": true, "op": "sort"}
		if not _is_int_like(args.get("slot", null)):
			return {"ok": false, "reason": "invalid_params"}
		var slot_i := int(args["slot"])
		if slot_i < 0 or slot_i >= target_pk.capacity:
			return {"ok": false, "reason": "slot_out_of_range"}
		var cur_it: Dictionary = target_pk.get_slot(slot_i)
		if op_m == "lock":
			if cur_it.is_empty():
				return {"ok": false, "reason": "empty_slot"}
			var meta_d: Dictionary = (cur_it.get("meta", {}) as Dictionary).duplicate(true) if cur_it.get("meta") is Dictionary else {}
			meta_d["locked"] = true
			cur_it["meta"] = meta_d
			target_pk.edit_slots()[slot_i] = cur_it
			return {"ok": true, "op": op_m, "slot": slot_i, "locked": Living.Life.protected(cur_it)}
		if op_m == "split":
			var raw_qs: Variant = args.get("qty", 1)
			var raw_ts: Variant = args.get("to_slot", -1)
			if not _is_int_like(raw_qs) or not _is_int_like(raw_ts):
				return {"ok": false, "reason": "invalid_params"}
			var qty_s := int(raw_qs)
			var to_s := int(raw_ts)
			if qty_s <= 1 and to_s < 0:
				return target_pk.split_one(slot_i)
			return target_pk.split_slot(slot_i, qty_s, to_s)
		if op_m in ["move", "swap"]:
			if not _is_int_like(args.get("to_slot", null)):
				return {"ok": false, "reason": "invalid_params"}
			return target_pk.move_or_merge_slot(slot_i, int(args["to_slot"]))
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
		var stg_cat: Variant = k.get("_interior_stage")
		if cat == null and stg_cat != null and is_instance_valid(stg_cat) and stg_cat.get("catalog") is ValleyCatalog:
			cat = stg_cat.get("catalog") as ValleyCatalog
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
	var stage_r: Variant = k.get("_interior_stage")
	var stage_active := stage_r != null and is_instance_valid(stage_r) and bool(stage_r.get("is_active"))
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
		if String(res.get("location", "")) == "home" and k.is_interior_active() and String(k._interior_stage.get("site_id")) == "home:player":
			k._interior_stage.reconcile(false)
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
	if k.is_interior_active() and String(k._interior_stage.get("site_id")) == "home:player" and String(k._interior_stage.get("room_id")) == room_id and k.get("player_actor") != null:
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

	var stage_m: Variant = k.get("_interior_stage")
	var is_indoor := stage_m != null and is_instance_valid(stage_m) and bool(stage_m.get("is_active"))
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
				var ex_var := String(existing_it.get("variant", ""))
				var served_m := IsleFoodEcologyScript.make_served_dish_meta(ex_iid, ex_meta, cid, -1, k.db, ex_var)
				if not bool(k.home.update_room_item_meta(room_s, ref_s, served_m)):
					return {"ok": false, "reason": "update_failed"}
				var ex_disp_nm: String = String(k.db.get_slot_display_name(existing_it)) if k.db.has_method("get_slot_display_name") else String(k.db.get_item_name(ex_iid))
				k.villagers.life.record(k, "dine", "将" + ex_disp_nm + "端上了餐桌", {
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
					"served_portions": int(served_m.get("served_portions", IsleFoodEcologyScript.DEFAULT_SERVED_PORTIONS)),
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
			var p_var := String(p_it.get("variant", ""))
			var p_md_raw: Dictionary = (p_it.get("meta", {}) as Dictionary) if (p_it.get("meta") is Dictionary) else {}
			var p_portions := IsleProceduralCookingScript.get_default_served_portions(p_iid, p_var, p_md_raw, k.db)
			var op_place := {
				"kind": "place",
				"room_id": room_s,
				"source": "pocket",
				"source_idx": p_slot,
				"x2": int(spot["x2"]),
				"z2": int(spot["z2"]),
				"rot": int(spot["rot"]),
				"occupied_uids": k._sync_runtime_occupied_uids_for_room(room_s),
				"meta_patch": {
					"served_portions": p_portions,
					"cooked_by": cid,
				},
			}
			if k.is_home_multiplayer() and k.home_visit != null and k.home.rooms.has(room_s):
				var r_items_srv: Array = (k.home.rooms[room_s] as Dictionary).get("items", []) as Array
				if k.home_visit.ops.is_indoor_rect_in_use_for_host(room_s, r_items_srv, p_iid, int(spot["x2"]), int(spot["z2"]), int(spot["rot"]), ""):
					return {"ok": false, "reason": "occupied"}
			var pl_res: Dictionary = k.home.apply_interior_op(op_place, k.pockets, k.db, spot["player_cell2"] as Vector2i, k.tile_map, k.nook_miles)
			if not bool(pl_res.get("ok", false)):
				return pl_res
			var placed_rec: Dictionary = pl_res.get("placed", {}) as Dictionary
			var dish_uid := String(placed_rec.get("uid", ""))
			var pl_meta: Dictionary = (placed_rec.get("meta", {}) as Dictionary) if placed_rec.get("meta") is Dictionary else {}
			var pl_disp_nm: String = String(k.db.get_slot_display_name(placed_rec)) if k.db.has_method("get_slot_display_name") else String(k.db.get_item_name(p_iid))
			k.villagers.life.record(k, "dine", "将" + pl_disp_nm + "端上了餐桌", {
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
				"served_portions": p_portions,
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
	if k == null or k.get("villagers") == null or not k.villagers.manager_only or not _is_playable_resident(cid) or k.onboarding.phase != "active":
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
		if cid != "clover":
			var rdy_sc := _require_resident_ready(cid, true, false)
			if not bool(rdy_sc.get("ok", false)):
				return rdy_sc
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
		if not _is_shop_manager(cid):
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
		"site": String(k._interior_stage.site_id) if k.is_interior_active() else "outdoors",
		"room": String(k._interior_stage.room_id) if k.is_interior_active() else "",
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
	if k == null or k.get("villagers") == null or not k.villagers.manager_only or not _is_playable_resident(cid) or k.onboarding.phase != "active":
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
	if cid != "clover":
		var rdy_sk := _require_resident_ready(cid, true, false)
		if not bool(rdy_sk.get("ok", false)):
			return rdy_sk

	var dk := int(k.clock.get_current_day_key()) if k.get("clock") != null else 0
	var note_s := String(args.get("note", "")).strip_edges()
	var delta_in: Dictionary = (args.get("delta", {}) as Dictionary).duplicate(true) if args.get("delta") is Dictionary else {}
	var author_disp := _resident_display_name(cid)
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
	if k == null or k.get("villagers") == null or not k.villagers.manager_only or not _is_playable_resident(cid) or k.onboarding.phase != "active":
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
	if op_cs in ["set_cabin_theme", "advise_renovation"] and not _is_shop_manager(cid):
		return {"ok": false, "reason": "wrong_role"}
	if op_cs == "propose_room_layout" and cid != "clover":
		return {"ok": false, "reason": "wrong_role"}
	if op_cs == "propose_yard_layout" and cid != "clover" and not _is_shop_manager(cid):
		return {"ok": false, "reason": "wrong_role"}

	var g_cs := _guard_state_for_verb(cid, "curate_space")
	if not bool(g_cs.get("ok", false)):
		return g_cs
	if _is_session_read_only(k):
		return {"ok": false, "reason": "read_only_session"}
	if cid != "clover":
		var rdy_cs := _require_resident_ready(cid, true, false)
		if not bool(rdy_cs.get("ok", false)):
			return rdy_cs

	var dk := int(k.clock.get_current_day_key()) if k.get("clock") != null else 0
	var hw_dk := maxi(dk, int(k.clock.get("high_water_day_key"))) if k.get("clock") != null else dk

	match op_cs:
		"propose_yard_layout":
			return k.session.commit_op(cid, "agent_curate_space", func() -> Dictionary:
				return Yards.propose(k, cid, pay)
			, _commit_req_id_for(cid, ctx), req_payload)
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
			var exhibit_wl: Variant = k.call("get_resident_wallet", cid) if k.has_method("get_resident_wallet") else k.get("wallet")
			var design_id_e := String(pay.get("design_id", "")).strip_edges()
			if not design_id_e.is_empty():
				var de_res: Dictionary = k.session.commit_op(cid, "agent_curate_space", func() -> Dictionary:
					var dr: Dictionary = ugc_e.call(
						"curate_exhibit_design", slot_id, cid, design_id_e, k.get("designs"),
						title_e, note_e, dk, season_key_e, offline_partner, k.get("nook_miles"), exhibit_wl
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
			# Respect Life.protected & pockets.is_slot_protected before escrow move for BOTH Clover and Partner!
			if src_e == "pocket":
				if k.get("pockets") == null:
					return {"ok": false, "reason": "missing_pockets"}
				var pk_it: Dictionary = k.pockets.get_slot(sref_i)
				if not pk_it.is_empty() and (Living.Life.protected(pk_it) or k.pockets.is_slot_protected(sref_i)):
					return {"ok": false, "reason": "protected"}
			elif src_e == "storage":
				if k.get("home") == null or not (k.home.get("storage_items") is Array):
					return {"ok": false, "reason": "missing_storage"}
				var st_a: Array = k.home.get("storage_items") as Array
				if sref_i >= 0 and sref_i < st_a.size() and st_a[sref_i] is Dictionary:
					if Living.Life.protected(st_a[sref_i] as Dictionary):
						return {"ok": false, "reason": "protected"}
			elif src_e == "villager_inv":
				var p_pk_e: Variant = k.call("get_resident_pockets", cid) if k.has_method("get_resident_pockets") else (k.villagers.call("get_partner_pockets") if k.villagers.has_method("get_partner_pockets") else null)
				if p_pk_e != null:
					var p_it: Dictionary = p_pk_e.call("get_slot", sref_i) as Dictionary
					if not p_it.is_empty() and (Living.Life.protected(p_it) or bool(p_pk_e.call("is_slot_protected", sref_i))):
						return {"ok": false, "reason": "protected"}
				else:
					var ros_e: Dictionary = k.villagers.get("roster") as Dictionary
					if ros_e.has("starter_uchi") and ros_e["starter_uchi"] is Dictionary:
						var v_inv: Array = (ros_e["starter_uchi"] as Dictionary).get("inventory", []) as Array
						if sref_i >= 0 and sref_i < v_inv.size() and v_inv[sref_i] is Dictionary:
							if Living.Life.protected(v_inv[sref_i] as Dictionary):
								return {"ok": false, "reason": "protected"}

			var ce_res: Dictionary = k.session.commit_op(cid, "agent_curate_space", func() -> Dictionary:
				var cr: Dictionary = ugc_e.call(
					"curate_exhibit_item", slot_id, cid, src_e, sref_i, containers,
					title_e, note_e, dk, season_key_e, offline_partner, k.get("nook_miles"), exhibit_wl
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
			var shop_occ: bool = bool(k.is_interior_active() and String(k._interior_stage.get("site_id")) == String(k.Cabin.SITE))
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


func set_tabletop_bridge(bridge: Variant) -> void:
	_disconnect_tabletop_bridge_signals()
	_injected_tabletop_bridge = bridge
	if bridge != null:
		_ensure_tabletop_bridge_signals(bridge)


func _get_harbor_identity() -> Variant:
	if isle_kernel == null:
		return null
	var hid: Variant = isle_kernel.get("harbor_identity")
	if hid == null and isle_kernel.get("nook_miles") != null:
		hid = isle_kernel.get("nook_miles").get("harbor_identity")
	return hid


func _resolve_tabletop_actor_info(cid: String) -> Dictionary:
	var clean_cid := cid.strip_edges().to_lower()
	var display_nm := clean_cid
	var harbor_fp := ""
	var use_harbor_fp := (clean_cid == "clover")
	if isle_kernel != null:
		var is_travel_here := _is_cid_on_harbor(clean_cid) or _is_cid_visiting_home(clean_cid)
		if is_travel_here:
			use_harbor_fp = true
		if clean_cid == "clover":
			var ob: Variant = isle_kernel.get("onboarding")
			if ob != null and not String(ob.get("player_name")).strip_edges().is_empty():
				display_nm = String(ob.get("player_name")).strip_edges()
			else:
				display_nm = "小满"
		else:
			var disp_r := _resident_display_name(clean_cid).strip_edges()
			if not disp_r.is_empty():
				display_nm = disp_r
		if use_harbor_fp:
			var hid: Variant = _get_harbor_identity()
			if hid != null:
				var fp_s := String(hid.get("fp_id")).strip_edges()
				if not fp_s.is_empty():
					harbor_fp = fp_s
	var primary_id := harbor_fp if (use_harbor_fp and not harbor_fp.is_empty()) else clean_cid
	var aliases: Array[String] = [primary_id]
	if not aliases.has(clean_cid):
		aliases.append(clean_cid)
	return {
		"cid": clean_cid,
		"primary_id": primary_id,
		"harbor_fp": harbor_fp,
		"aliases": aliases,
		"display_name": display_nm,
	}


func _canonical_tabletop_peer_id(raw_peer_id: String) -> String:
	var clean := raw_peer_id.strip_edges()
	if clean.to_lower() == "clover":
		return String(_resolve_tabletop_actor_info("clover")["primary_id"])
	return clean


func _tabletop_id_to_resident_cid(peer_id: String) -> String:
	var clean := peer_id.strip_edges()
	if clean.is_empty():
		return ""
	var low := clean.to_lower()
	if low == "clover":
		return "clover"
	var hid: Variant = _get_harbor_identity()
	if hid != null:
		var fp_s := String(hid.get("fp_id")).strip_edges()
		if not fp_s.is_empty() and clean == fp_s:
			if _is_clover_on_harbor() or _visiting():
				return _active_traveler_cid()
			return "clover"
	if low == "starter_uchi" or _is_playable_resident(low):
		return low
	if isle_kernel != null and isle_kernel.get("villagers") != null:
		var ros: Variant = isle_kernel.villagers.get("roster")
		if ros is Dictionary and (ros as Dictionary).has(low):
			return low
	return ""


func _disconnect_tabletop_bridge_signals() -> void:
	if _bound_tabletop_bridge != null and _bound_tabletop_bridge is Object and is_instance_valid(_bound_tabletop_bridge):
		var obj := _bound_tabletop_bridge as Object
		if obj.has_signal("invite_received") and obj.is_connected("invite_received", Callable(self, "_on_bridge_invite_received")):
			obj.disconnect("invite_received", Callable(self, "_on_bridge_invite_received"))
		if obj.has_signal("table_updated") and obj.is_connected("table_updated", Callable(self, "_on_bridge_table_updated")):
			obj.disconnect("table_updated", Callable(self, "_on_bridge_table_updated"))
		if obj.has_signal("table_closed") and obj.is_connected("table_closed", Callable(self, "_on_bridge_table_closed")):
			obj.disconnect("table_closed", Callable(self, "_on_bridge_table_closed"))
	_bound_tabletop_bridge = null


func _ensure_tabletop_bridge_signals(bridge: Variant) -> void:
	if bridge == null or not (bridge is Object) or not is_instance_valid(bridge):
		return
	if _bound_tabletop_bridge == bridge:
		return
	_disconnect_tabletop_bridge_signals()
	var obj := bridge as Object
	if obj.has_signal("invite_received") and not obj.is_connected("invite_received", Callable(self, "_on_bridge_invite_received")):
		obj.connect("invite_received", Callable(self, "_on_bridge_invite_received"))
	if obj.has_signal("table_updated") and not obj.is_connected("table_updated", Callable(self, "_on_bridge_table_updated")):
		obj.connect("table_updated", Callable(self, "_on_bridge_table_updated"))
	if obj.has_signal("table_closed") and not obj.is_connected("table_closed", Callable(self, "_on_bridge_table_closed")):
		obj.connect("table_closed", Callable(self, "_on_bridge_table_closed"))
	_bound_tabletop_bridge = bridge


func _get_tabletop_bridge(create_if_missing: bool = true) -> Variant:
	var br: Variant = null
	if _injected_tabletop_bridge != null:
		br = _injected_tabletop_bridge
	elif isle_kernel != null and isle_kernel.get("tabletop_bridge") != null:
		br = isle_kernel.get("tabletop_bridge")
	elif _fallback_tabletop_bridge != null:
		br = _fallback_tabletop_bridge
	elif create_if_missing:
		_fallback_tabletop_bridge = IsleTabletopWorldBridgeScript.new()
		var clover_info := _resolve_tabletop_actor_info("clover")
		var ugc_ref: Variant = isle_kernel.get("ugc_registry") if isle_kernel != null else null
		var hid_ref: Variant = _get_harbor_identity()
		_fallback_tabletop_bridge.setup(
			ugc_ref,
			hid_ref,
			String(clover_info["primary_id"]),
			String(clover_info["display_name"])
		)
		br = _fallback_tabletop_bridge
	if br != null:
		if isle_kernel != null:
			if br.get("ugc_registry") == null and isle_kernel.get("ugc_registry") != null:
				br.set("ugc_registry", isle_kernel.get("ugc_registry"))
			var hid_now: Variant = _get_harbor_identity()
			if br.get("harbor_identity") == null and hid_now != null:
				br.set("harbor_identity", hid_now)
		_ensure_tabletop_bridge_signals(br)
	return br


func _on_bridge_invite_received(inv: Dictionary) -> void:
	var inv_id := String(inv.get("invite_id", "")).strip_edges()
	if inv_id.is_empty() or _tabletop_notified_invites.has(inv_id):
		return
	var br: Variant = _get_tabletop_bridge(false)
	var from_id := String(inv.get("from_id", "")).strip_edges()
	if br != null and br.has_method("is_blocked") and bool(br.call("is_blocked", from_id)):
		return
	var target_cid := _tabletop_id_to_resident_cid(String(inv.get("to_id", "")))
	if target_cid.is_empty():
		return
	_tabletop_notified_invites[inv_id] = true
	if _tabletop_notified_invites.size() > 256:
		_tabletop_notified_invites.clear()
		_tabletop_notified_invites[inv_id] = true
	var tid := String(inv.get("table_id", ""))
	var rev_i := 0
	if br != null and br.has_method("get_engine"):
		var eng: Variant = br.call("get_engine", tid)
		if eng != null and bool(eng.call("is_active")):
			rev_i = int(eng.call("get_state_rev"))
	notify_resident_event(target_cid, "tabletop_invite", {
		"table_id": tid,
		"state_rev": rev_i,
		"control_gen": 0,
		"invite_id": inv_id,
		"from_id": from_id,
		"box_id": String(inv.get("box_id", "")),
		"box_title": String(inv.get("box_title", "")),
		"game_id": String(inv.get("game_id", "")),
		"game_name": String(inv.get("game_name", "")),
		"play_mode": String(inv.get("play_mode", "")),
		"venue": String(inv.get("venue", "")),
	}, "high")


func _on_bridge_table_updated(table_id: String, state_rev: int) -> void:
	var br: Variant = _get_tabletop_bridge(false)
	if br == null or not br.has_method("get_view"):
		return
	var pub_v: Dictionary = br.call("get_view", table_id, "") as Dictionary
	if not bool(pub_v.get("ok", false)) or String(pub_v.get("status", "")) != "playing":
		return
	var seats_arr: Array = pub_v.get("seats", []) as Array if pub_v.get("seats") is Array else []
	if bool(pub_v.get("ended", false)):
		if not _tabletop_notified_ended.has(table_id):
			_tabletop_notified_ended[table_id] = true
			for sv in seats_arr:
				if not (sv is Dictionary):
					continue
				var sd := sv as Dictionary
				var r_cid := _tabletop_id_to_resident_cid(String(sd.get("player_id", "")))
				if not r_cid.is_empty():
					notify_resident_event(r_cid, "tabletop_ended", {
						"table_id": table_id,
						"state_rev": state_rev,
						"control_gen": int(sd.get("control_gen", 0)),
						"invite_id": "",
						"winner": String(pub_v.get("winner", "")),
						"win_reason": String(pub_v.get("win_reason", "")),
					}, "high")
		return
	var turn_seat := String(pub_v.get("turn_seat", ""))
	for sv2 in seats_arr:
		if not (sv2 is Dictionary):
			continue
		var sd2 := sv2 as Dictionary
		if String(sd2.get("seat_id", "")) != turn_seat:
			continue
		var target_cid := _tabletop_id_to_resident_cid(String(sd2.get("player_id", "")))
		if target_cid.is_empty():
			return
		if not bool(sd2.get("is_agent", false)) and not is_resident_ai_online(target_cid):
			return
		var turn_key := "%s:%d:%s" % [table_id, state_rev, target_cid]
		if _tabletop_notified_turns.has(turn_key):
			return
		_tabletop_notified_turns[turn_key] = true
		if _tabletop_notified_turns.size() > 256:
			_tabletop_notified_turns.clear()
			_tabletop_notified_turns[turn_key] = true
		notify_resident_event(target_cid, "tabletop_turn", {
			"table_id": table_id,
			"state_rev": state_rev,
			"control_gen": int(sd2.get("control_gen", 0)),
			"invite_id": "",
			"seat_id": turn_seat,
			"game_id": String(pub_v.get("game_id", "")),
			"play_mode": String(pub_v.get("play_mode", "")),
			"phase": String(pub_v.get("phase", "")),
			"turn_number": int(pub_v.get("turn_number", 1)),
		}, "high")
		return


func _on_bridge_table_closed(table_id: String, _reason: String) -> void:
	_tabletop_notified_ended.erase(table_id)
	var drop_ks: Array[String] = []
	var prefix := table_id + ":"
	for k in _tabletop_notified_turns.keys():
		if String(k).begins_with(prefix):
			drop_ks.append(String(k))
	for dk in drop_ks:
		_tabletop_notified_turns.erase(dk)


func _detect_tabletop_venue(cid: String) -> String:
	if isle_kernel == null:
		return "home_outdoor"
	if _is_cid_on_harbor(cid):
		if isle_kernel.has_method("is_in_harbor_cafe") and bool(isle_kernel.call("is_in_harbor_cafe")):
			return "harbor_cafe_pocket"
		return "harbor_outdoor"
	var stage: Variant = isle_kernel.get("_interior_stage")
	if (not _is_cid_stay_behind(cid)) and (cid == "clover" or _is_cid_visiting_home(cid)) and stage != null and is_instance_valid(stage) and bool(stage.get("is_active")):
		return "home_indoor"
	return "home_outdoor"


static func _build_default_tabletop_shell_blueprint() -> Dictionary:
	return {
		"default_seed": 101,
		"primitives": [
			{"kind": "chamfer_box", "pos": [0.0, 0.09, 0.0], "ramp": "wood_dark", "size": [0.46, 0.16, 0.38]},
			{"kind": "chamfer_box", "pos": [0.0, 0.21, 0.0], "ramp": "brass_gold", "size": [0.48, 0.08, 0.40]},
			{"kind": "chamfer_box", "pos": [0.0, 0.29, 0.0], "ramp": "fabric_teal", "size": [0.36, 0.08, 0.28]},
		],
	}


static func _tabletop_err(code: String, extra: Dictionary = {}) -> Dictionary:
	var out := extra.duplicate(true)
	out["ok"] = false
	out["reason"] = code
	out["error"] = code
	return out


func _normalize_tabletop_result(raw: Dictionary, op_name: String) -> Dictionary:
	var out := raw.duplicate(true)
	out["op"] = op_name
	if not bool(out.get("ok", false)):
		var code := String(out.get("reason", out.get("error", "tabletop_error"))).strip_edges()
		if code.is_empty():
			code = "tabletop_error"
		out["reason"] = code
		out["error"] = code
	return out


func _load_tabletop_box_set_readonly(box_id: String) -> Dictionary:
	var clean_id := box_id.strip_edges()
	var ugc: Variant = isle_kernel.get("ugc_registry") if isle_kernel != null else null
	if ugc != null and ugc.has_method("get_tabletop_box_bundle_set"):
		var reg_r: Dictionary = ugc.call("get_tabletop_box_bundle_set", clean_id) as Dictionary
		if bool(reg_r.get("ok", false)):
			return reg_r
	if clean_id == IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID:
		var packed := IsleTabletopStarterScript.load_tidebridge_packed()
		if not bool(packed.get("ok", false)):
			return _tabletop_err(String(packed.get("error", "starter_load_failed")))
		var manifest := (packed["manifest"] as Dictionary).duplicate(true)
		var blobs := (packed["blobs"] as Dictionary).duplicate(true)
		var m_hash := String(packed["manifest_hash"])
		var asm := IsleTabletopSchemaScript.assemble_box_from_bundles(manifest, blobs)
		if not bool(asm.get("ok", false)):
			return _tabletop_err(String(asm.get("error", "starter_assembly_failed")))
		return {
			"ok": true,
			"box_id": clean_id,
			"meta": {
				"box_id": clean_id,
				"title": String(manifest.get("title", "")),
				"summary": String(manifest.get("summary", "")),
				"box_version": int(manifest.get("box_version", 1)),
				"manifest_hash": m_hash,
				"box_version_hash": m_hash,
				"license": String(manifest.get("license", "allow_remix")),
				"lineage": (manifest.get("lineage", {}) as Dictionary).duplicate(true),
				"ownership": "builtin",
				"can_edit": false,
				"gifted_by_fp": "",
				"gifted_by_name": "",
			},
			"manifest": manifest,
			"manifest_hash": m_hash,
			"blobs": blobs,
			"assembled_box": asm["box"],
			"sketches": asm["sketches"],
			"instances": asm["instances"],
		}
	return _tabletop_err("box_not_found")


func _find_actor_role_on_table(br: Variant, table_id: String, aliases: Array[String]) -> Dictionary:
	if br == null or not br.has_method("get_view"):
		return {"role": "none", "matched_id": "", "seat_id": "", "control_gen": -1, "view": {}}
	var best_view: Dictionary = {}
	for aid in aliases:
		var v: Dictionary = br.call("get_view", table_id, aid) as Dictionary
		if not bool(v.get("ok", false)):
			return {"role": "none", "matched_id": "", "seat_id": "", "control_gen": -1, "view": v}
		best_view = v
		var seats_a: Array = v.get("seats", []) as Array if v.get("seats") is Array else []
		for sv in seats_a:
			if sv is Dictionary and String((sv as Dictionary).get("player_id", "")) == aid:
				var sd := sv as Dictionary
				return {
					"role": "seat",
					"matched_id": aid,
					"seat_id": String(sd.get("seat_id", "")),
					"control_gen": int(sd.get("control_gen", 0)),
					"view": v,
				}
		var specs_a: Array = v.get("spectators", []) as Array if v.get("spectators") is Array else []
		for spv in specs_a:
			if spv is Dictionary and String((spv as Dictionary).get("viewer_id", "")) == aid:
				return {
					"role": "spectator",
					"matched_id": aid,
					"seat_id": "",
					"control_gen": -1,
					"view": v,
				}
	return {
		"role": "none",
		"matched_id": aliases[0] if not aliases.is_empty() else "",
		"seat_id": "",
		"control_gen": -1,
		"view": best_view,
	}


func _collect_pending_invites_for_actor(br: Variant, aliases: Array[String]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if br == null or not br.has_method("list_pending_invites"):
		return out
	var seen: Dictionary = {}
	for aid in aliases:
		var invs: Array = br.call("list_pending_invites", aid) as Array
		for iv in invs:
			if not (iv is Dictionary):
				continue
			var id_d := iv as Dictionary
			var inv_id := String(id_d.get("invite_id", ""))
			if inv_id.is_empty() or seen.has(inv_id):
				continue
			seen[inv_id] = true
			out.append(id_d.duplicate(true))
	return out


func _find_actor_active_table_id(br: Variant, aliases: Array[String]) -> String:
	if br == null or not br.has_method("list_tables"):
		return ""
	var active_tid := String(br.call("get_active_table_id")) if br.has_method("get_active_table_id") else ""
	if not active_tid.is_empty():
		var ar := _find_actor_role_on_table(br, active_tid, aliases)
		if String(ar["role"]) != "none":
			return active_tid
	for tv in (br.call("list_tables") as Array):
		if tv is Dictionary:
			var tid := String((tv as Dictionary).get("table_id", ""))
			if tid.is_empty():
				continue
			var r_chk := _find_actor_role_on_table(br, tid, aliases)
			if String(r_chk["role"]) != "none":
				return tid
	return ""


static func _resolve_harbor_tabletop_view_role(hview: Dictionary) -> Dictionary:
	var seat_key := ""
	var sk_v: Variant = hview.get("my_seat_key", "")
	if sk_v is String and not (sk_v as String).strip_edges().is_empty():
		seat_key = (sk_v as String).strip_edges()
	else:
		var sid_v: Variant = hview.get("my_seat_id", null)
		if sid_v is String:
			seat_key = (sid_v as String).strip_edges()
		elif sid_v is int or sid_v is float:
			seat_key = "seat_%d" % int(sid_v)
	var v_role := String(hview.get("viewer_role", "")).strip_edges().to_lower() if hview.get("viewer_role") is String else ""
	var role := "seat" if (not seat_key.is_empty() and v_role != "spectator") else "spectator"
	return {"role": role, "seat_key": seat_key}


func _is_clover_harbor_tabletop_online(cid: String) -> bool:
	if not _multiplayer() or isle_kernel == null or not isle_kernel.has_method("is_harbor_tabletop_online") or not bool(isle_kernel.call("is_harbor_tabletop_online")):
		return false
	if _is_clover_on_harbor() or _visiting():
		return _is_cid_on_harbor(cid) or _is_cid_visiting_home(cid)
	return cid == "clover" or (isle_kernel.get("controlled_cid") != null and String(isle_kernel.get("controlled_cid")).strip_edges().to_lower() == cid)


func _build_tabletop_observe_summary(cid: String) -> Dictionary:
	var actor := _resolve_tabletop_actor_info(cid)
	var aliases: Array[String] = actor["aliases"] as Array[String]
	var starter_ready := IsleTabletopStarterScript.is_tidebridge_starter_ready()
	var known_ids: Dictionary = {}
	if starter_ready:
		known_ids[IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID] = true
	var ugc: Variant = isle_kernel.get("ugc_registry") if isle_kernel != null else null
	if ugc != null and ugc.has_method("list_tabletop_boxes"):
		for bv in (ugc.call("list_tabletop_boxes") as Array):
			if bv is Dictionary:
				var bid := String((bv as Dictionary).get("box_id", "")).strip_edges()
				if not bid.is_empty():
					known_ids[bid] = true

	var out := {
		"active_table_id": "",
		"role": "none",
		"game_id": "",
		"play_mode": "",
		"phase": "",
		"state_rev": 0,
		"is_my_turn": false,
		"control_gen": -1,
		"legal_action_count": 0,
		"pending_invites": [],
		"known_box_count": known_ids.size(),
		"starter_box_ready": starter_ready,
	}
	if _is_clover_harbor_tabletop_online(cid):
		var hs: Dictionary = isle_kernel.call("get_harbor_tabletop_state") as Dictionary
		out["pending_invites"] = (hs.get("pending_invites", []) as Array).duplicate(true)
		var htid := String(hs.get("active_table_id", ""))
		var hview: Dictionary = hs.get("active_view", {}) as Dictionary if hs.get("active_view") is Dictionary else {}
		if not htid.is_empty() and not hview.is_empty():
			var h_ri := _resolve_harbor_tabletop_view_role(hview)
			var h_role := String(h_ri["role"])
			var h_status := String(hview.get("status", "playing"))
			var h_phase := String(hview.get("phase", h_status))
			var h_legal := (hview.get("legal_actions", []) as Array).size() if (h_role == "seat" and hview.get("legal_actions") is Array) else 0
			out["active_table_id"] = htid
			out["role"] = h_role
			out["game_id"] = String(hview.get("game_id", ""))
			out["play_mode"] = String(hview.get("play_mode", ""))
			out["phase"] = h_phase
			out["state_rev"] = int(hview.get("state_rev", 0))
			out["is_my_turn"] = bool(hview.get("is_my_turn", false)) if h_role == "seat" else false
			out["control_gen"] = int(hs.get("control_gen", 0))
			out["legal_action_count"] = h_legal
			out["harbor_online"] = true
			return out
	var br: Variant = _get_tabletop_bridge(false)
	if br == null:
		return out
	var local_invs := _collect_pending_invites_for_actor(br, aliases)
	if (out["pending_invites"] as Array).is_empty():
		out["pending_invites"] = local_invs
	var my_tid := _find_actor_active_table_id(br, aliases)
	if my_tid.is_empty():
		return out
	var role_info := _find_actor_role_on_table(br, my_tid, aliases)
	var view := role_info["view"] as Dictionary
	if not bool(view.get("ok", false)):
		return out
	var my_role := String(role_info["role"])
	var status_s := String(view.get("status", "lobby"))
	var phase_s := String(view.get("phase", status_s)) if status_s == "playing" else status_s
	var legal_cnt := (view.get("legal_actions", []) as Array).size() if (my_role == "seat" and status_s == "playing" and view.get("legal_actions") is Array) else 0
	out["active_table_id"] = my_tid
	out["role"] = my_role
	out["game_id"] = String(view.get("game_id", ""))
	out["play_mode"] = String(view.get("play_mode", ""))
	out["phase"] = phase_s
	out["state_rev"] = int(view.get("state_rev", 0)) if status_s == "playing" else 0
	out["is_my_turn"] = bool(view.get("is_my_turn", false)) if (my_role == "seat" and status_s == "playing") else false
	out["control_gen"] = int(role_info["control_gen"])
	out["legal_action_count"] = legal_cnt
	return out


func _summarize_tabletop_box_entry(loaded: Dictionary, aliases: Array[String]) -> Dictionary:
	var meta := loaded["meta"] as Dictionary
	var manifest := loaded["manifest"] as Dictionary
	var best_perms := IsleTabletopSchemaScript.compute_box_permissions(manifest, aliases[0])
	for aid in aliases:
		var p_try := IsleTabletopSchemaScript.compute_box_permissions(manifest, aid)
		if bool(p_try.get("is_author", false)):
			best_perms = p_try
			break
	if not bool(meta.get("can_edit", false)):
		best_perms["can_edit"] = false
	var games_out: Array[Dictionary] = []
	for gv in (manifest.get("games", []) as Array):
		if gv is Dictionary:
			var gd := gv as Dictionary
			games_out.append({
				"game_id": String(gd.get("game_id", "")),
				"name": String(gd.get("name", "")),
				"min_players": int(gd.get("min_players", 1)),
				"max_players": int(gd.get("max_players", 4)),
				"manual_excerpt": String(gd.get("manual", "")).left(120),
			})
	var lin: Dictionary = manifest.get("lineage", {}) as Dictionary if manifest.get("lineage") is Dictionary else {}
	return {
		"box_id": String(loaded.get("box_id", meta.get("box_id", ""))),
		"title": String(manifest.get("title", meta.get("title", ""))),
		"summary": String(manifest.get("summary", meta.get("summary", ""))),
		"box_version": int(manifest.get("box_version", meta.get("box_version", 1))),
		"box_version_hash": String(loaded.get("manifest_hash", meta.get("manifest_hash", ""))),
		"license": String(manifest.get("license", meta.get("license", "play_only"))),
		"ownership": String(meta.get("ownership", "authored")),
		"permissions": best_perms,
		"games": games_out,
		"attribution": {
			"original_author_fp": String(lin.get("original_author_fp", "")),
			"original_author_name": String(lin.get("original_author_name", "")),
			"current_author_fp": String(lin.get("current_author_fp", "")),
			"current_author_name": String(lin.get("current_author_name", "")),
			"ancestor_depth": (lin.get("ancestors", []) as Array).size() if lin.get("ancestors") is Array else 0,
			"gifted_by_fp": String(meta.get("gifted_by_fp", "")),
			"gifted_by_name": String(meta.get("gifted_by_name", "")),
		},
	}


func _exec_tabletop(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	if k == null or k.get("villagers") == null:
		return _tabletop_err("session_not_ready")
	var valid_resident: bool = _is_playable_resident(cid) or (k.villagers.get("roster") is Dictionary and (k.villagers.get("roster") as Dictionary).has(cid))
	if not valid_resident:
		return _tabletop_err("not_resident")
	if typeof(args.get("op")) != TYPE_STRING:
		return _tabletop_err("invalid_params")
	var op_t := String(args["op"]).strip_edges().to_lower()
	if not TABLETOP_OPS.has(op_t):
		return _tabletop_err("invalid_op", {"op": op_t})

	# Phase 5B: While away on Harbor or Guest Island, stay-behind residents cannot access remote tabletop tables!
	if _is_cid_stay_behind(cid) and op_t in ["open_table", "invite", "respond_invite", "join_table", "start_match", "leave_table", "act", "observe_table"]:
		return _tabletop_err("not_traveling_resident")

	var actor := _resolve_tabletop_actor_info(cid)
	var actor_fp := String(actor["primary_id"])
	var actor_name := String(actor["display_name"])
	var aliases: Array[String] = actor["aliases"] as Array[String]
	var ugc: Variant = k.get("ugc_registry")
	var dk := int(k.clock.get_current_day_key()) if k.get("clock") != null else 0

	# ---- Pure Read-Only Ops (dry_run=true, zero save writes, allowed even in read_only!) ----
	if op_t == "list_boxes":
		var boxes_out: Array[Dictionary] = []
		var seen_bids: Dictionary = {}
		if ugc != null and ugc.has_method("list_tabletop_boxes"):
			for mv in (ugc.call("list_tabletop_boxes") as Array):
				if not (mv is Dictionary):
					continue
				var bid := String((mv as Dictionary).get("box_id", "")).strip_edges()
				if bid.is_empty() or seen_bids.has(bid):
					continue
				var loaded := _load_tabletop_box_set_readonly(bid)
				if bool(loaded.get("ok", false)):
					seen_bids[bid] = true
					boxes_out.append(_summarize_tabletop_box_entry(loaded, aliases))
		if not seen_bids.has(IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID):
			var st_loaded := _load_tabletop_box_set_readonly(IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID)
			if bool(st_loaded.get("ok", false)):
				seen_bids[IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID] = true
				boxes_out.push_front(_summarize_tabletop_box_entry(st_loaded, aliases))
		return {
			"ok": true,
			"op": "list_boxes",
			"dry_run": true,
			"count": boxes_out.size(),
			"starter_box_ready": seen_bids.has(IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID),
			"boxes": boxes_out,
		}

	if op_t == "inspect_box":
		var bid := String(args.get("box_id", "")).strip_edges()
		if bid.is_empty():
			return _tabletop_err("invalid_params")
		var viewer_for_perm := actor_fp
		var loaded_i := _load_tabletop_box_set_readonly(bid)
		if not bool(loaded_i.get("ok", false)):
			return _normalize_tabletop_result(loaded_i, "inspect_box")
		var manifest_i := loaded_i["manifest"] as Dictionary
		for aid in aliases:
			if bool(IsleTabletopSchemaScript.compute_box_permissions(manifest_i, aid).get("is_author", false)):
				viewer_for_perm = aid
				break
		var play_box: Dictionary = {}
		var meta_i: Dictionary = loaded_i["meta"] as Dictionary
		if ugc != null and ugc.has_method("get_tabletop_box_play_view") and not (ugc.call("get_tabletop_box_meta", bid) as Dictionary).is_empty():
			var pv_r: Dictionary = ugc.call("get_tabletop_box_play_view", bid, viewer_for_perm) as Dictionary
			if not bool(pv_r.get("ok", false)):
				return _normalize_tabletop_result(pv_r, "inspect_box")
			play_box = (pv_r["box"] as Dictionary).duplicate(true)
			meta_i = pv_r["meta"] as Dictionary
		else:
			play_box = IsleTabletopSchemaScript.strip_edit_source_for_play(loaded_i["assembled_box"] as Dictionary, viewer_for_perm)
			if not bool(meta_i.get("can_edit", false)):
				play_box["can_edit"] = false
				if play_box.get("permissions") is Dictionary:
					(play_box["permissions"] as Dictionary)["can_edit"] = false
		var include_sk := bool(args.get("include_sketches", false))
		var sk_cnt := (loaded_i.get("sketches", {}) as Dictionary).size() if loaded_i.get("sketches") is Dictionary else 0
		var inst_cnt := (loaded_i.get("instances", []) as Array).size() if loaded_i.get("instances") is Array else 0
		if not include_sk and play_box.get("board") is Dictionary:
			var pb_board := (play_box["board"] as Dictionary).duplicate(true)
			pb_board.erase("inline_sketches")
			pb_board.erase("inline_instances")
			pb_board["sketch_count"] = sk_cnt
			pb_board["instance_count"] = inst_cnt
			play_box["board"] = pb_board
		var dice_probs: Dictionary = {}
		var raw_kit: Dictionary = manifest_i.get("shared_kit", {}) as Dictionary if manifest_i.get("shared_kit") is Dictionary else {}
		for dv in (raw_kit.get("dice_templates", []) as Array):
			if not (dv is Dictionary):
				continue
			var dd := dv as Dictionary
			var did := String(dd.get("id", ""))
			var eff := IsleTabletopSchemaScript.compute_effective_dice(dd, [])
			if bool(eff.get("ok", false)):
				var clean_f: Array[Dictionary] = []
				for fv in (eff["faces"] as Array):
					var fd := (fv as Dictionary).duplicate(true)
					fd.erase("effects")
					clean_f.append(fd)
				eff["faces"] = clean_f
			dice_probs[did] = eff
		var games_detail: Array[Dictionary] = []
		for gv in (play_box.get("games", []) as Array):
			if not (gv is Dictionary):
				continue
			var gd := gv as Dictionary
			var g_rules_cnt := int(gd.get("rule_count", (gd.get("rules", []) as Array).size() if gd.get("rules") is Array else 0))
			var g_win_cnt := int(gd.get("win_rule_count", (gd.get("win_rules", []) as Array).size() if gd.get("win_rules") is Array else 0))
			games_detail.append({
				"game_id": String(gd.get("game_id", "")),
				"name": String(gd.get("name", "")),
				"manual": String(gd.get("manual", "")),
				"min_players": int(gd.get("min_players", 1)),
				"max_players": int(gd.get("max_players", 4)),
				"play_modes": ["free", "rules"],
				"rule_count": g_rules_cnt,
				"win_rule_count": g_win_cnt,
				"rules_redacted": bool(gd.get("rules_redacted", false)),
			})
		return {
			"ok": true,
			"op": "inspect_box",
			"dry_run": true,
			"box_id": bid,
			"title": String(play_box.get("title", "")),
			"summary": String(play_box.get("summary", "")),
			"license": String(play_box.get("license", "play_only")),
			"box_version": int(play_box.get("box_version", 1)),
			"box_version_hash": String(play_box.get("box_version_hash", loaded_i.get("manifest_hash", ""))),
			"permissions": (play_box.get("permissions", {}) as Dictionary).duplicate(true),
			"edit_source_stripped": bool(play_box.get("edit_source_stripped", false)),
			"lineage": (play_box.get("lineage", {}) as Dictionary).duplicate(true),
			"games": games_detail,
			"dice_probabilities": dice_probs,
			"sketch_count": sk_cnt,
			"instance_count": inst_cnt,
			"box": play_box,
		}

	if op_t == "simulate_playtest":
		var sim_box: Dictionary = {}
		if args.get("box") is Dictionary:
			var draft_raw := (args["box"] as Dictionary).duplicate(true)
			var draft_clean := IsleTabletopSchemaScript.strip_runtime_fields(draft_raw)
			if not (draft_clean.get("lineage") is Dictionary):
				draft_clean["lineage"] = {
					"original_author_fp": actor_fp,
					"original_author_name": actor_name,
					"original_box_hash": "",
					"current_author_fp": actor_fp,
					"current_author_name": actor_name,
					"forked_from_hash": "",
					"ancestors": [],
				}
			if String(draft_clean.get("box_id", "")).strip_edges().is_empty():
				draft_clean["box_id"] = "draft_playtest"
			var draft_board: Variant = draft_clean.get("board", null)
			var has_inl := (draft_board is Dictionary and ((draft_board as Dictionary).has("inline_sketches") or (draft_board as Dictionary).has("inline_instances"))) or draft_clean.has("sketches") or draft_clean.has("instances")
			if has_inl:
				var pk_sim := IsleTabletopSchemaScript.pack_box_to_bundles(draft_clean)
				if not bool(pk_sim.get("ok", false)):
					return _tabletop_err(String(pk_sim.get("error", "invalid_box")), {"detail": pk_sim})
				sim_box = (pk_sim["manifest"] as Dictionary).duplicate(true)
			else:
				var val_sim := IsleTabletopSchemaScript.validate_box_manifest(draft_clean, true)
				if not bool(val_sim.get("ok", false)):
					return _tabletop_err(String(val_sim.get("error", "invalid_box")), {"detail": val_sim})
				sim_box = draft_clean
		else:
			var bid_s := String(args.get("box_id", "")).strip_edges()
			if bid_s.is_empty():
				return _tabletop_err("invalid_params")
			var loaded_s := _load_tabletop_box_set_readonly(bid_s)
			if not bool(loaded_s.get("ok", false)):
				return _normalize_tabletop_result(loaded_s, "simulate_playtest")
			sim_box = (loaded_s["manifest"] as Dictionary).duplicate(true)

		var game_id_s := String(args.get("game_id", "")).strip_edges()
		var games_s: Array = sim_box.get("games", []) as Array if sim_box.get("games") is Array else []
		if game_id_s.is_empty() and not games_s.is_empty():
			game_id_s = String((games_s[0] as Dictionary).get("game_id", ""))
		var play_mode_s := String(args.get("play_mode", "rules")).strip_edges().to_lower()
		if not (play_mode_s in IsleTabletopSchemaScript.PLAY_MODES):
			return _tabletop_err("invalid_play_mode")
		var num_p := clampi(int(args.get("num_players", 2)), 1, IsleTabletopSchemaScript.MAX_PLAYERS)
		var max_t := clampi(int(args.get("max_turns", 24)), 1, 60)
		var runs_n := clampi(int(args.get("runs", 3)), 1, 10)
		var base_seed := int(args.get("rng_seed", 42))

		var before_hash := IsleTabletopSchemaScript.compute_manifest_hash(sim_box)
		var completed_n := 0
		var deadlock_n := 0
		var total_turns := 0
		var total_actions := 0
		var max_steps_seen := 0
		var win_dist: Dictionary = {}
		var warnings: Array[String] = []
		var run_results: Array[Dictionary] = []
		for ri in range(runs_n):
			var r_seed := base_seed + ri * 31
			var sim_r := IsleTabletopEngineScript.simulate_match(sim_box, game_id_s, play_mode_s, num_p, max_t, r_seed)
			if not bool(sim_r.get("ok", false)):
				return _normalize_tabletop_result(sim_r, "simulate_playtest")
			run_results.append(sim_r)
			total_turns += int(sim_r.get("turns_played", 0))
			total_actions += int(sim_r.get("actions_executed", 0))
			max_steps_seen = maxi(max_steps_seen, int(sim_r.get("max_steps_in_action", 0)))
			if bool(sim_r.get("deadlocked", false)):
				deadlock_n += 1
			if bool(sim_r.get("ended", false)):
				completed_n += 1
				var w_key := String(sim_r.get("winner", "draw"))
				if w_key.is_empty():
					w_key = "draw"
				win_dist[w_key] = int(win_dist.get(w_key, 0)) + 1
		if deadlock_n > 0:
			warnings.append("deadlock_detected:%d/%d" % [deadlock_n, runs_n])
		if max_steps_seen >= int(IsleTabletopSchemaScript.MAX_STEPS_PER_ACTION * 0.75):
			warnings.append("high_rule_cascade_steps:%d/%d" % [max_steps_seen, IsleTabletopSchemaScript.MAX_STEPS_PER_ACTION])
		if play_mode_s == "rules" and completed_n == 0:
			warnings.append("no_natural_win_within_%d_turns" % max_t)
		var after_hash := IsleTabletopSchemaScript.compute_manifest_hash(sim_box)
		return {
			"ok": true,
			"op": "simulate_playtest",
			"dry_run": true,
			"game_id": game_id_s,
			"play_mode": play_mode_s,
			"runs": runs_n,
			"completion_rate": snappedf(float(completed_n) / float(runs_n), 0.0001),
			"avg_turns": snappedf(float(total_turns) / float(runs_n), 0.01),
			"avg_actions": snappedf(float(total_actions) / float(runs_n), 0.01),
			"win_distribution": win_dist,
			"deadlock_count": deadlock_n,
			"max_steps_in_action": max_steps_seen,
			"budget_warnings": warnings,
			"original_box_mutated": before_hash != after_hash,
			"run_results": run_results,
		}

	if op_t == "list_tables":
		var br_l: Variant = _get_tabletop_bridge(false)
		var cur_venue := _detect_tabletop_venue(cid)
		var tables_out: Array[Dictionary] = []
		var pending_invs: Array[Dictionary] = []
		var my_active_tid := ""
		if _is_clover_harbor_tabletop_online(cid):
			var hs_l: Dictionary = k.call("get_harbor_tabletop_state") as Dictionary
			my_active_tid = String(hs_l.get("active_table_id", ""))
			for hinv in (hs_l.get("pending_invites", []) as Array):
				if hinv is Dictionary:
					pending_invs.append((hinv as Dictionary).duplicate(true))
			for htv in (hs_l.get("tables", []) as Array):
				if htv is Dictionary:
					var htd := (htv as Dictionary).duplicate(true)
					htd["harbor_online"] = true
					tables_out.append(htd)
		if br_l != null:
			for linv in _collect_pending_invites_for_actor(br_l, aliases):
				pending_invs.append(linv)
			if my_active_tid.is_empty():
				my_active_tid = _find_actor_active_table_id(br_l, aliases)
			for tv in (br_l.call("list_tables") as Array):
				if not (tv is Dictionary):
					continue
				var td := (tv as Dictionary).duplicate(true)
				var host_id_t := String(td.get("host_id", ""))
				if br_l.has_method("is_blocked") and bool(br_l.call("is_blocked", host_id_t)):
					continue
				var tid_t := String(td.get("table_id", ""))
				var role_t := _find_actor_role_on_table(br_l, tid_t, aliases)
				td["my_role"] = String(role_t["role"])
				td["can_join_seat"] = (String(td.get("status", "")) == "lobby" and String(role_t["role"]) == "none")
				td["can_spectate"] = (String(role_t["role"]) == "none")
				tables_out.append(td)
		return {
			"ok": true,
			"op": "list_tables",
			"dry_run": true,
			"current_venue": cur_venue,
			"active_table_id": my_active_tid,
			"tables": tables_out,
			"pending_invites": pending_invs,
		}

	if op_t == "observe_table":
		var req_tid := String(args.get("table_id", "")).strip_edges()
		if _is_clover_harbor_tabletop_online(cid):
			var hs_o: Dictionary = k.call("get_harbor_tabletop_state") as Dictionary
			var h_tid := String(hs_o.get("active_table_id", ""))
			var h_view: Dictionary = hs_o.get("active_view", {}) as Dictionary if hs_o.get("active_view") is Dictionary else {}
			if not h_tid.is_empty() and not h_view.is_empty() and (req_tid.is_empty() or req_tid == h_tid):
				var hv_out := h_view.duplicate(true)
				var h_ri_o := _resolve_harbor_tabletop_view_role(hv_out)
				var h_role_o := String(h_ri_o["role"])
				var h_cg_o := int(hs_o.get("control_gen", 0))
				hv_out["role"] = h_role_o
				hv_out["my_control_gen"] = h_cg_o
				return {
					"ok": true,
					"op": "observe_table",
					"dry_run": true,
					"harbor_online": true,
					"table_id": h_tid,
					"role": h_role_o,
					"control_gen": h_cg_o,
					"view": hv_out,
				}
		var br_o: Variant = _get_tabletop_bridge(false)
		if br_o == null:
			return _tabletop_err("no_active_table")
		if req_tid.is_empty():
			req_tid = _find_actor_active_table_id(br_o, aliases)
		if req_tid.is_empty() and br_o.has_method("get_active_table_id"):
			req_tid = String(br_o.call("get_active_table_id"))
		if req_tid.is_empty():
			return _tabletop_err("no_active_table")
		var role_o := _find_actor_role_on_table(br_o, req_tid, aliases)
		var view_o := (role_o["view"] as Dictionary).duplicate(true)
		if not bool(view_o.get("ok", false)):
			return _normalize_tabletop_result(view_o, "observe_table")
		view_o["role"] = String(role_o["role"])
		view_o["my_control_gen"] = int(role_o["control_gen"])
		return {
			"ok": true,
			"op": "observe_table",
			"dry_run": true,
			"table_id": req_tid,
			"role": String(role_o["role"]),
			"control_gen": int(role_o["control_gen"]),
			"view": view_o,
		}

	# ---- Persistent Box CRUD Ops (create_box / update_box / copy_box / remix_box) ----
	if op_t in ["create_box", "update_box", "copy_box", "remix_box"]:
		var ctx_b := _extract_req_ctx(args)
		var payload_b := args.duplicate(true)
		payload_b.erase("__req_ctx")
		var op_tx_b := "agent_tabletop_" + op_t
		var prior_b := _precheck_persisted_receipt(k.session, cid, op_tx_b, ctx_b, payload_b)
		if bool(prior_b.get("found", false)):
			if bool(prior_b.get("conflict", false)):
				return _tabletop_err("request_id_conflict")
			return prior_b["result"] as Dictionary
		var g_b := _guard_state_for_verb(cid, "tabletop")
		if not bool(g_b.get("ok", false)):
			return _normalize_tabletop_result(g_b, op_t)
		if cid != "clover" and bool(k.villagers.get("manager_only")) and _is_playable_resident(cid) and k.onboarding.phase == "active":
			var rd_b := _require_resident_ready(cid, true, false)
			if not bool(rd_b.get("ok", false)):
				return _normalize_tabletop_result(rd_b, op_t)
		if _is_session_read_only(k):
			return _tabletop_err("read_only_session")
		if ugc == null:
			return _tabletop_err("ugc_registry_unavailable")

		var extra_blobs_b: Dictionary = (args.get("blobs", {}) as Dictionary).duplicate(true) if args.get("blobs") is Dictionary else {}
		if op_t == "create_box":
			if not (args.get("box") is Dictionary):
				return _tabletop_err("invalid_params")
			var work_c := IsleTabletopSchemaScript.strip_runtime_fields(args["box"] as Dictionary)
			work_c["schema_version"] = IsleTabletopSchemaScript.SCHEMA_VERSION
			work_c["box_version"] = maxi(1, int(work_c.get("box_version", 1)))
			if args.has("license") and args["license"] != null:
				work_c["license"] = String(args["license"]).strip_edges()
			elif String(work_c.get("license", "")).strip_edges().is_empty():
				work_c["license"] = "allow_remix"
			if String(work_c.get("box_id", "")).strip_edges().is_empty():
				_tabletop_box_seq += 1
				work_c["box_id"] = "box_%s_%d_%d" % [cid, dk, _tabletop_box_seq]
			# Bind lineage author strictly to authenticated resident identity (never allow spoofing!)
			work_c["lineage"] = {
				"original_author_fp": actor_fp,
				"original_author_name": actor_name,
				"original_box_hash": "",
				"current_author_fp": actor_fp,
				"current_author_name": actor_name,
				"forked_from_hash": "",
				"ancestors": [],
			}
			var give_item := bool(args.get("give_carryable_item", args.get("create_item", false)))
			var item_val: Dictionary = {}
			if give_item:
				var cat_c := _resolve_valley_catalog(k)
				var app_bp: Dictionary = (args.get("appearance_blueprint", {}) as Dictionary).duplicate(true) if args.get("appearance_blueprint") is Dictionary else _build_default_tabletop_shell_blueprint()
				var item_spec := {
					"name": String(work_c.get("title", "自制桌游盒")).left(16),
					"place": "surface",
					"fp": [2, 2],
					"tags": ["storage_decor"],
					"blueprint": app_bp,
				}
				item_val = IsleUgcValidatorScript.validate(cat_c, item_spec)
				if not bool(item_val.get("ok", false)):
					return _tabletop_err(String(item_val.get("reason", "invalid_appearance_blueprint")), {"detail": item_val})
				if String(work_c.get("appearance_bp_hash", "")).strip_edges().is_empty():
					work_c["appearance_bp_hash"] = String(item_val["bp_hash"])
			# Pre-validate packing & <=24KB budget before commit_op
			var pre_pack := IsleTabletopSchemaScript.pack_box_to_bundles(work_c)
			if not bool(pre_pack.get("ok", false)):
				return _tabletop_err(String(pre_pack.get("error", "invalid_box")), {"detail": pre_pack})
			var pre_manifest := pre_pack["manifest"] as Dictionary
			var pre_blobs := (pre_pack["blobs"] as Dictionary).duplicate(true)
			for ebk in extra_blobs_b.keys():
				pre_blobs[String(ebk)] = extra_blobs_b[ebk]

			var cb_res: Dictionary = k.session.commit_op(cid, op_tx_b, func() -> Dictionary:
				var rr: Dictionary = ugc.call("register_tabletop_box", pre_manifest, actor_fp, actor_name, dk, pre_blobs) as Dictionary
				if not bool(rr.get("ok", false)):
					return rr
				var out_cb := rr.duplicate(true)
				out_cb["op"] = "create_box"
				out_cb["license"] = String(pre_manifest.get("license", "allow_remix"))
				out_cb["box_version_hash"] = String(rr.get("manifest_hash", ""))
				out_cb["permissions"] = IsleTabletopSchemaScript.compute_box_permissions(pre_manifest, actor_fp)
				if give_item and bool(item_val.get("ok", false)):
					var bp_h_c := String(item_val["bp_hash"])
					var sf_r: Dictionary = ugc.call("write_blueprint_side_file", bp_h_c, item_val["bp"] as Dictionary) as Dictionary
					if bool(sf_r.get("ok", false)):
						var reg_i: Dictionary = ugc.call("register_validated_creation", item_val, cid, dk) as Dictionary
						if bool(reg_i.get("ok", false)):
							var ciid := String(reg_i["item_id"])
							ugc.call("publish_runtime_item", ciid)
							var box_meta := {"tabletop_box_id": String(rr["box_id"]), "box_version_hash": String(rr["manifest_hash"])}
							var deliv := ""
							if cid == "clover" and k.get("pockets") != null and bool(k.pockets.can_add(ciid, 1, "", box_meta)):
								k.pockets.add_item(ciid, 1, -1, "", box_meta)
								deliv = "pockets"
							elif cid == "clover" and k.get("home") != null:
								k.home.edit_storage().append({"id": ciid, "qty": 1, "meta": box_meta})
								deliv = "home_storage"
							elif _is_playable_resident(cid) or (k.villagers.get("roster") is Dictionary and (k.villagers.get("roster") as Dictionary).has(cid)):
								var vr_i: Dictionary = k.villagers.call("add_item_to_villager_inventory", cid, ciid, true) as Dictionary
								if bool(vr_i.get("ok", false)):
									deliv = "villager_inventory"
							out_cb["carryable_item_id"] = ciid
							out_cb["delivered_to"] = deliv
				if bool(k.villagers.get("manager_only")) and k.villagers.get("life") != null:
					k.villagers.life.record(k, "tabletop_create", "创作了桌游盒「%s」" % String(pre_manifest.get("title", "")), {"box_id": String(rr["box_id"])}, [cid])
				return out_cb
			, _commit_req_id_for(cid, ctx_b), payload_b) as Dictionary
			return _normalize_tabletop_result(cb_res, "create_box")

		if op_t == "update_box":
			var bid_u := String(args.get("box_id", "")).strip_edges()
			if bid_u.is_empty():
				return _tabletop_err("invalid_params")
			var ex_meta: Dictionary = ugc.call("get_tabletop_box_meta", bid_u) as Dictionary
			if ex_meta.is_empty():
				if bid_u == IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID:
					return _tabletop_err("not_box_author")
				return _tabletop_err("box_not_found")
			var ex_lin: Dictionary = ex_meta.get("lineage", {}) as Dictionary
			var ex_author_fp := String(ex_lin.get("current_author_fp", "")).strip_edges()
			var matched_author_fp := ""
			for aid in aliases:
				if aid == ex_author_fp:
					matched_author_fp = aid
					break
			if not bool(ex_meta.get("can_edit", false)) or matched_author_fp.is_empty():
				return _tabletop_err("not_box_author")
			var updated_payload: Dictionary = {}
			if args.get("box") is Dictionary:
				updated_payload = (args["box"] as Dictionary).duplicate(true)
			elif args.get("patch") is Dictionary:
				var cur_loaded := _load_tabletop_box_set_readonly(bid_u)
				if not bool(cur_loaded.get("ok", false)):
					return _normalize_tabletop_result(cur_loaded, "update_box")
				updated_payload = (cur_loaded["assembled_box"] as Dictionary).duplicate(true)
				var patch_u := args["patch"] as Dictionary
				for pk_u in ["title", "summary", "license", "appearance_bp_hash", "board", "shared_kit", "games", "box_version"]:
					if patch_u.has(pk_u):
						var pv_u: Variant = patch_u[pk_u]
						updated_payload[pk_u] = pv_u.duplicate(true) if (pv_u is Dictionary or pv_u is Array) else pv_u
			else:
				return _tabletop_err("invalid_params")
			var ub_res: Dictionary = k.session.commit_op(cid, op_tx_b, func() -> Dictionary:
				var ur: Dictionary = ugc.call("update_tabletop_box", bid_u, updated_payload, matched_author_fp, dk, extra_blobs_b) as Dictionary
				if bool(ur.get("ok", false)):
					ur["op"] = "update_box"
					ur["box_version_hash"] = String(ur.get("manifest_hash", ""))
					if bool(k.villagers.get("manager_only")) and k.villagers.get("life") != null:
						k.villagers.life.record(k, "tabletop_update", "更新了桌游盒「%s」" % String(updated_payload.get("title", bid_u)), {"box_id": bid_u, "box_version": int(ur.get("box_version", 1))}, [cid])
				return ur
			, _commit_req_id_for(cid, ctx_b), payload_b) as Dictionary
			return _normalize_tabletop_result(ub_res, "update_box")

		if op_t == "copy_box":
			var src_bid := String(args.get("box_id", "")).strip_edges()
			if src_bid.is_empty():
				return _tabletop_err("invalid_params")
			var new_bid := String(args.get("new_box_id", "")).strip_edges()
			if new_bid.is_empty():
				_tabletop_box_seq += 1
				new_bid = "%s_copy_%d_%d" % [src_bid, dk, _tabletop_box_seq]
			var reg_has_src := not (ugc.call("get_tabletop_box_meta", src_bid) as Dictionary).is_empty()
			var src_arg: Variant = src_bid
			var src_blobs_cp: Dictionary = extra_blobs_b
			if not reg_has_src:
				var st_cp := _load_tabletop_box_set_readonly(src_bid)
				if not bool(st_cp.get("ok", false)):
					return _tabletop_err("source_box_not_found")
				src_arg = st_cp["manifest"] as Dictionary
				src_blobs_cp = (st_cp["blobs"] as Dictionary).duplicate(true)
			var cp_res: Dictionary = k.session.commit_op(cid, op_tx_b, func() -> Dictionary:
				var cpr: Dictionary = ugc.call("copy_tabletop_box", src_arg, new_bid, actor_fp, dk, src_blobs_cp) as Dictionary
				if bool(cpr.get("ok", false)):
					cpr["op"] = "copy_box"
					cpr["box_version_hash"] = String(cpr.get("manifest_hash", ""))
				return cpr
			, _commit_req_id_for(cid, ctx_b), payload_b) as Dictionary
			return _normalize_tabletop_result(cp_res, "copy_box")

		# op_t == "remix_box"
		var parent_bid := String(args.get("parent_box_id", args.get("box_id", ""))).strip_edges()
		if parent_bid.is_empty():
			return _tabletop_err("invalid_params")
		var parent_loaded := _load_tabletop_box_set_readonly(parent_bid)
		if not bool(parent_loaded.get("ok", false)):
			return _tabletop_err("parent_box_not_found")
		var parent_manifest := parent_loaded["manifest"] as Dictionary
		if String(parent_manifest.get("license", "play_only")) != "allow_remix":
			return _tabletop_err("parent_license_forbids_remix")
		var parent_blobs_rm := (parent_loaded["blobs"] as Dictionary).duplicate(true)

		var remix_candidate: Dictionary = {}
		if args.get("box") is Dictionary and (args["box"] as Dictionary).get("lineage") is Dictionary:
			# Caller supplied explicit manifest + lineage: validate strictly without silently rewriting tampered fields!
			remix_candidate = (args["box"] as Dictionary).duplicate(true)
			if String(remix_candidate.get("box_id", "")).strip_edges().is_empty():
				var nbid_r := String(args.get("new_box_id", "")).strip_edges()
				if nbid_r.is_empty():
					_tabletop_box_seq += 1
					nbid_r = "%s_remix_%d_%d" % [parent_bid, dk, _tabletop_box_seq]
				remix_candidate["box_id"] = nbid_r
		else:
			var patch_rm: Dictionary = {}
			if args.get("patch") is Dictionary:
				patch_rm = (args["patch"] as Dictionary).duplicate(true)
			elif args.get("box") is Dictionary:
				patch_rm = (args["box"] as Dictionary).duplicate(true)
			if patch_rm.has("license") and String(patch_rm["license"]).strip_edges() != "allow_remix":
				return _tabletop_err("remix_must_inherit_allow_remix")
			if args.has("license") and args["license"] != null and String(args["license"]).strip_edges() != "allow_remix":
				return _tabletop_err("remix_must_inherit_allow_remix")
			var nbid_r2 := String(args.get("new_box_id", patch_rm.get("box_id", ""))).strip_edges()
			if nbid_r2.is_empty():
				_tabletop_box_seq += 1
				nbid_r2 = "%s_remix_%d_%d" % [parent_bid, dk, _tabletop_box_seq]
			patch_rm["box_id"] = nbid_r2
			var built_rm := IsleTabletopSchemaScript.build_remix_manifest(parent_manifest, patch_rm, actor_fp, actor_name)
			if not bool(built_rm.get("ok", false)):
				return _tabletop_err(String(built_rm.get("error", "invalid_remix_lineage")), {"detail": built_rm})
			remix_candidate = built_rm["manifest"] as Dictionary

		var parent_arg: Variant = parent_bid if not (ugc.call("get_tabletop_box_meta", parent_bid) as Dictionary).is_empty() else parent_manifest
		var rm_res: Dictionary = k.session.commit_op(cid, op_tx_b, func() -> Dictionary:
			var rmr: Dictionary = ugc.call("remix_tabletop_box", parent_arg, remix_candidate, actor_fp, actor_name, dk, parent_blobs_rm, extra_blobs_b) as Dictionary
			if bool(rmr.get("ok", false)):
				rmr["op"] = "remix_box"
				rmr["license"] = "allow_remix"
				rmr["box_version_hash"] = String(rmr.get("manifest_hash", ""))
				rmr["lineage"] = (remix_candidate.get("lineage", {}) as Dictionary).duplicate(true)
				if bool(k.villagers.get("manager_only")) and k.villagers.get("life") != null:
					k.villagers.life.record(k, "tabletop_remix", "二创了桌游盒「%s」" % String(remix_candidate.get("title", "")), {"box_id": String(rmr["box_id"]), "parent_box_id": parent_bid}, [cid])
			return rmr
		, _commit_req_id_for(cid, ctx_b), payload_b) as Dictionary
		return _normalize_tabletop_result(rm_res, "remix_box")

	# ---- Runtime Tabletop Session Ops (open_table / invite / respond_invite / join_table / start_match / leave_table / act) ----
	var g_rt := _guard_state_for_verb(cid, "tabletop")
	if not bool(g_rt.get("ok", false)):
		return _normalize_tabletop_result(g_rt, op_t)
	if op_t != "leave_table" and cid != "clover" and bool(k.villagers.get("manager_only")) and _is_playable_resident(cid) and k.onboarding.phase == "active":
		if _is_cid_on_harbor(cid) or _is_cid_visiting_home(cid):
			if k.is_resident_swimming(cid):
				return _normalize_tabletop_result({"ok": false, "reason": "in_water"}, op_t)
			if k.fishing != null and k.fishing.is_resident_casting(cid):
				return _normalize_tabletop_result({"ok": false, "reason": "busy"}, op_t)
			var bd_tt: Variant = k.get_resident_body(cid)
			if bd_tt != null and String(bd_tt.mode) != "awake":
				return _normalize_tabletop_result({"ok": false, "reason": "sleeping" if String(bd_tt.mode) == "sleep" else "resting"}, op_t)
		else:
			var rd_rt := _require_resident_ready(cid, true, false)
			if not bool(rd_rt.get("ok", false)):
				return _normalize_tabletop_result(rd_rt, op_t)
	var br: Variant = _get_tabletop_bridge(true)
	if br == null:
		return _tabletop_err("tabletop_bridge_unavailable")

	if op_t == "open_table":
		var req_venue_raw := String(args.get("venue", "")).strip_edges()
		var resolved_venue := _detect_tabletop_venue(cid)
		if not req_venue_raw.is_empty():
			var norm_v := IsleTabletopWorldBridgeScript._normalize_venue(req_venue_raw)
			if norm_v.is_empty():
				return _tabletop_err("invalid_venue", {"venue": req_venue_raw})
			# NEVER auto-travel to Harbor; Harbor travel is strictly manual player UI!
			if norm_v in ["harbor_outdoor", "harbor_cafe_pocket"] and not _is_cid_on_harbor(cid):
				return _tabletop_err("not_on_harbor", {"venue": norm_v})
			resolved_venue = norm_v

		var open_params: Dictionary = {
			"venue": resolved_venue,
			"zone": resolved_venue,
			"play_mode": String(args.get("play_mode", "rules")).strip_edges().to_lower(),
			"host_id": actor_fp,
			"host_name": actor_name,
			"host_is_agent": true,
			"auto_start": bool(args.get("auto_start", false)),
			"rng_seed": int(args.get("rng_seed", 0)),
		}
		if args.has("game_id") and args["game_id"] != null:
			open_params["game_id"] = String(args["game_id"]).strip_edges()
		if args.has("max_seats") and _is_int_like(args["max_seats"]):
			open_params["max_seats"] = int(args["max_seats"])
		if args.has("source_item_uid") and args["source_item_uid"] != null:
			open_params["source_item_uid"] = String(args["source_item_uid"]).strip_edges()
		if args.get("seats") is Array and not (args["seats"] as Array).is_empty():
			var norm_seats: Array[Dictionary] = []
			for si in range((args["seats"] as Array).size()):
				var sv: Variant = (args["seats"] as Array)[si]
				if not (sv is Dictionary):
					return _tabletop_err("invalid_params")
				var sd := (sv as Dictionary).duplicate(true)
				var spid := _canonical_tabletop_peer_id(String(sd.get("player_id", "seat_%d" % si)))
				sd["player_id"] = spid
				if not sd.has("seat_id"):
					sd["seat_id"] = "seat_%d" % si
				if not sd.has("is_agent"):
					sd["is_agent"] = true
				norm_seats.append(sd)
			open_params["seats"] = norm_seats

		var bid_o := String(args.get("box_id", "")).strip_edges()
		if args.get("manifest") is Dictionary:
			open_params["manifest"] = (args["manifest"] as Dictionary).duplicate(true)
			if not bid_o.is_empty():
				open_params["box_id"] = bid_o
		else:
			if bid_o.is_empty():
				return _tabletop_err("missing_box_id")
			var loaded_o := _load_tabletop_box_set_readonly(bid_o)
			if not bool(loaded_o.get("ok", false)):
				return _normalize_tabletop_result(loaded_o, "open_table")
			open_params["box_id"] = bid_o
			open_params["manifest"] = (loaded_o["manifest"] as Dictionary).duplicate(true)

		if _is_clover_harbor_tabletop_online(cid) and not bid_o.is_empty() and k.has_method("open_harbor_tabletop_from_pocket"):
			var src_kind_h := "furniture" if not String(args.get("source_item_uid", "")).strip_edges().is_empty() else "pocket"
			var furn_uid_h := String(args.get("source_item_uid", "")).strip_edges()
			var h_open: Dictionary = k.call(
				"open_harbor_tabletop_from_pocket",
				bid_o,
				String(open_params.get("game_id", "")),
				String(open_params.get("play_mode", "rules")),
				src_kind_h,
				furn_uid_h
			) as Dictionary
			if not bool(h_open.get("ok", false)):
				return _normalize_tabletop_result(h_open, "open_table")
			h_open["op"] = "open_table"
			h_open["harbor_online"] = true
			return h_open

		var open_r: Dictionary = br.call("open_table", open_params) as Dictionary
		if not bool(open_r.get("ok", false)):
			return _normalize_tabletop_result(open_r, "open_table")
		var tid_o := String(open_r.get("table_id", ""))
		var view_open: Dictionary = br.call("get_view", tid_o, actor_fp) as Dictionary
		open_r["op"] = "open_table"
		open_r["view"] = view_open
		return open_r

	if op_t == "invite":
		var tid_i := String(args.get("table_id", "")).strip_edges()
		var raw_target := String(args.get("target_id", args.get("to_id", args.get("peer_id", "")))).strip_edges()
		if raw_target.is_empty():
			return _tabletop_err("invalid_params")
		var canon_target := _canonical_tabletop_peer_id(raw_target)
		if _is_clover_harbor_tabletop_online(cid):
			var hs_i: Dictionary = k.call("get_harbor_tabletop_state") as Dictionary
			var h_tid_i := tid_i if not tid_i.is_empty() else String(hs_i.get("active_table_id", ""))
			if not h_tid_i.is_empty() and (br.call("get_table_summary", h_tid_i) as Dictionary).is_empty():
				var hi_r: Dictionary = k.call("harbor_agent_invite_table", h_tid_i, canon_target) as Dictionary
				if not bool(hi_r.get("ok", false)):
					return _normalize_tabletop_result(hi_r, "invite")
				hi_r["op"] = "invite"
				return hi_r
		if tid_i.is_empty():
			tid_i = _find_actor_active_table_id(br, aliases)
		if tid_i.is_empty():
			return _tabletop_err("invalid_params")
		var target_nm := String(args.get("target_name", raw_target)).strip_edges()
		var inv_r: Dictionary = br.call("send_invite", tid_i, actor_fp, canon_target, target_nm) as Dictionary
		if not bool(inv_r.get("ok", false)):
			return _normalize_tabletop_result(inv_r, "invite")
		inv_r["op"] = "invite"
		return inv_r

	if op_t == "respond_invite":
		var inv_id := String(args.get("invite_id", "")).strip_edges()
		if inv_id.is_empty() or typeof(args.get("accept")) != TYPE_BOOL:
			return _tabletop_err("invalid_params")
		var accept_b := bool(args["accept"])
		var role_r := String(args.get("role", "seat")).strip_edges().to_lower()
		if not (role_r in ["seat", "spectator"]):
			return _tabletop_err("invalid_role")
		if _is_clover_harbor_tabletop_online(cid) and inv_id.begins_with("hinv_"):
			var hr_r: Dictionary = k.call("harbor_agent_respond_invite", inv_id, accept_b, role_r) as Dictionary
			if not bool(hr_r.get("ok", false)):
				return _normalize_tabletop_result(hr_r, "respond_invite")
			hr_r["op"] = "respond_invite"
			return hr_r
		var matched_resp_id := actor_fp
		for aid in aliases:
			var pinvs: Array = br.call("list_pending_invites", aid) as Array
			for piv in pinvs:
				if piv is Dictionary and String((piv as Dictionary).get("invite_id", "")) == inv_id:
					matched_resp_id = aid
					break
		var resp_r: Dictionary = br.call("respond_invite", inv_id, matched_resp_id, accept_b, role_r, actor_name, true) as Dictionary
		if not bool(resp_r.get("ok", false)):
			return _normalize_tabletop_result(resp_r, "respond_invite")
		resp_r["op"] = "respond_invite"
		if accept_b:
			var joined_tid := String(resp_r.get("table_id", ""))
			if not joined_tid.is_empty():
				resp_r["view"] = br.call("get_view", joined_tid, matched_resp_id)
		return resp_r

	if op_t == "join_table":
		var tid_j := String(args.get("table_id", "")).strip_edges()
		if tid_j.is_empty():
			return _tabletop_err("invalid_params")
		var role_j := String(args.get("role", "seat")).strip_edges().to_lower()
		if not (role_j in ["seat", "spectator"]):
			return _tabletop_err("invalid_role")
		if _is_clover_harbor_tabletop_online(cid) and (br.call("get_table_summary", tid_j) as Dictionary).is_empty():
			var hj_r: Dictionary = k.call("harbor_agent_join_table", tid_j, role_j) as Dictionary
			if not bool(hj_r.get("ok", false)):
				return _normalize_tabletop_result(hj_r, "join_table")
			hj_r["op"] = "join_table"
			return hj_r
		var join_r: Dictionary = (
			br.call("join_spectator", tid_j, actor_fp, actor_name) as Dictionary
			if role_j == "spectator"
			else br.call("join_seat", tid_j, actor_fp, actor_name, true) as Dictionary
		)
		if not bool(join_r.get("ok", false)):
			return _normalize_tabletop_result(join_r, "join_table")
		join_r["op"] = "join_table"
		join_r["role"] = role_j
		join_r["view"] = br.call("get_view", tid_j, actor_fp)
		return join_r

	if op_t == "start_match":
		var tid_s := String(args.get("table_id", "")).strip_edges()
		if _is_clover_harbor_tabletop_online(cid):
			var hs_s: Dictionary = k.call("get_harbor_tabletop_state") as Dictionary
			var h_tid_s := tid_s if not tid_s.is_empty() else String(hs_s.get("active_table_id", ""))
			if not h_tid_s.is_empty() and (br.call("get_table_summary", h_tid_s) as Dictionary).is_empty():
				var hst_r: Dictionary = k.call("harbor_agent_start_table", h_tid_s) as Dictionary
				if not bool(hst_r.get("ok", false)):
					return _normalize_tabletop_result(hst_r, "start_match")
				hst_r["op"] = "start_match"
				return hst_r
		if tid_s.is_empty():
			tid_s = _find_actor_active_table_id(br, aliases)
		if tid_s.is_empty():
			return _tabletop_err("no_active_table")
		var matched_host := actor_fp
		var sum_s: Dictionary = br.call("get_table_summary", tid_s) as Dictionary
		var h_id := String(sum_s.get("host_id", ""))
		for aid in aliases:
			if aid == h_id:
				matched_host = aid
				break
		var rng_s := int(args.get("rng_seed", 0))
		var st_r: Dictionary = br.call("start_match", tid_s, matched_host, rng_s) as Dictionary
		if not bool(st_r.get("ok", false)):
			return _normalize_tabletop_result(st_r, "start_match")
		st_r["op"] = "start_match"
		st_r["view"] = br.call("get_view", tid_s, matched_host)
		return st_r

	if op_t == "leave_table":
		var tid_lv := String(args.get("table_id", "")).strip_edges()
		if _is_clover_harbor_tabletop_online(cid):
			var hs_lv: Dictionary = k.call("get_harbor_tabletop_state") as Dictionary
			var h_tid_lv := tid_lv if not tid_lv.is_empty() else String(hs_lv.get("active_table_id", ""))
			if not h_tid_lv.is_empty() and (br.call("get_table_summary", h_tid_lv) as Dictionary).is_empty():
				var hlv_r: Dictionary = k.call("harbor_agent_leave_table", h_tid_lv) as Dictionary
				if not bool(hlv_r.get("ok", false)):
					return _normalize_tabletop_result(hlv_r, "leave_table")
				hlv_r["op"] = "leave_table"
				return hlv_r
		if tid_lv.is_empty():
			tid_lv = _find_actor_active_table_id(br, aliases)
		if tid_lv.is_empty():
			return _tabletop_err("no_active_table")
		var role_lv := _find_actor_role_on_table(br, tid_lv, aliases)
		var leave_id := String(role_lv["matched_id"]) if not String(role_lv["matched_id"]).is_empty() else actor_fp
		var lv_r: Dictionary = br.call("leave_table", tid_lv, leave_id) as Dictionary
		if not bool(lv_r.get("ok", false)):
			return _normalize_tabletop_result(lv_r, "leave_table")
		lv_r["op"] = "leave_table"
		return lv_r

	# op_t == "act": MANDATORY table_id, req_id, expected_rev, control_gen!
	var tid_a := String(args.get("table_id", "")).strip_edges()
	if tid_a.is_empty():
		return _tabletop_err("missing_table_id")
	var req_id_a := String(args.get("req_id", "")).strip_edges()
	if req_id_a.is_empty():
		return _tabletop_err("missing_req_id")
	if not args.has("expected_rev") or not _is_int_like(args["expected_rev"]) or int(args["expected_rev"]) < 0:
		return _tabletop_err("missing_expected_rev")
	if not args.has("control_gen") or not _is_int_like(args["control_gen"]) or int(args["control_gen"]) < 0:
		return _tabletop_err("missing_control_gen")
	var exp_rev_a := int(args["expected_rev"])
	var ctrl_gen_a := int(args["control_gen"])

	var act_body: Dictionary = {}
	if args.get("action") is Dictionary:
		act_body = (args["action"] as Dictionary).duplicate(true)
	elif typeof(args.get("action_op")) == TYPE_STRING and not String(args["action_op"]).strip_edges().is_empty():
		for ak in args.keys():
			var aks := String(ak)
			if aks in ["op", "action_op", "table_id", "req_id", "expected_rev", "control_gen", "__req_ctx"]:
				continue
			act_body[aks] = args[ak]
		act_body["op"] = String(args["action_op"]).strip_edges()
	if not (act_body.get("op") is String) or String(act_body["op"]).strip_edges().is_empty():
		return _tabletop_err("missing_action_op")

	if _is_clover_harbor_tabletop_online(cid) and (br.call("get_table_summary", tid_a) as Dictionary).is_empty():
		act_body["req_id"] = req_id_a
		act_body["expected_rev"] = exp_rev_a
		act_body["control_gen"] = ctrl_gen_a
		var ha_r: Dictionary = k.call("harbor_agent_act_table", tid_a, act_body) as Dictionary
		if not bool(ha_r.get("ok", false)):
			return _normalize_tabletop_result(ha_r, "act")
		ha_r["op"] = "act"
		ha_r["action_op"] = String(act_body["op"])
		return ha_r

	var role_a := _find_actor_role_on_table(br, tid_a, aliases)
	if String(role_a["role"]) != "seat" or String(role_a["seat_id"]).is_empty():
		return _tabletop_err("not_seated")
	act_body["seat_id"] = String(role_a["seat_id"])
	act_body["req_id"] = req_id_a
	act_body["expected_rev"] = exp_rev_a
	act_body["control_gen"] = ctrl_gen_a

	var act_r: Dictionary = br.call("submit_action", tid_a, act_body) as Dictionary
	if not bool(act_r.get("ok", false)):
		return _normalize_tabletop_result(act_r, "act")
	act_r["op"] = "act"
	act_r["action_op"] = String(act_body["op"])
	act_r["table_id"] = tid_a
	act_r["view"] = br.call("get_view", tid_a, String(role_a["matched_id"]))
	return act_r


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
