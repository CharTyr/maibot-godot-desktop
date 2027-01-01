extends RefCounted
class_name IsleCompanionMoment
## Pure-Runtime Companion Show-and-Tell & Shared Dining Ritual Coordinator (G1).
##
## STRICT INVARIANTS:
##   - 0 persistent save fields (never registered as a save module; IsleSave v8 intact).
##   - 0 routine.rng perturbation (uses its own independent runtime RNG).
##   - NEVER writes to `villagers.documents`.
##   - Records objective facts ONLY in `IsleDailyLife` with participants STRICTLY subset of [HERO, MANAGER].
##   - Offline Hero & Partner are strictly symbol-only (pixel bubbles & gestures, zero invented prose).
##   - `help_place` operates strictly on Hero's own pocket/home slot with ZERO ownership transfer.
##   - Offline Partner accepts dining/show invites ONLY during off-duty hours (07:00-08:00, 20:00-22:00)
##     or when already visiting `home:player`; politely declines during 08:00-20:00 cabin duty with shop+clock.

const FoodEcology = preload("res://scripts/isle/activities/isle_food_ecology.gd")

const HERO := "clover"
const MANAGER := "starter_uchi"

const COOLDOWN_MIN_SEC: float = 720.0   # 12 min
const COOLDOWN_MAX_SEC: float = 1080.0  # 18 min
const MOMENT_DURATION_MIN_SEC: float = 18.0
const MOMENT_DURATION_MAX_SEC: float = 28.0
const DINING_WAIT_MIN_SEC: float = 20.0
const DINING_WAIT_MAX_SEC: float = 32.0
const ONLINE_INVITE_TTL_SEC: float = 45.0
const DISCONNECT_GRACE_SEC: float = 8.0

const TRIGGER_KINDS: Array[String] = [
	"cooking",
	"woodcraft",
	"first_catch",
	"hybrid_bloom",
	"duo_polaroid",
]

const TRIGGER_EMOTES := {
	"cooking": "tea",
	"woodcraft": "sparkle",
	"first_catch": "star",
	"hybrid_bloom": "flower",
	"duo_polaroid": "heart",
}

const MOMENT_ACTIONS: Array[Dictionary] = [
	{"id": "inspect", "label": "看一看", "icon": "sparkle"},
	{"id": "help_place", "label": "帮她摆好", "icon": "sofa"},
	{"id": "mark_keepsake", "label": "留作纪念", "icon": "star"},
	{"id": "invite_partner", "label": "邀搭档来看", "icon": "heart"},
]

const DINING_ACTIONS: Array[Dictionary] = [
	{"id": "taste_dish", "label": "品尝", "icon": "cooking_pot"},
	{"id": "invite_partner_dine", "label": "邀搭档共餐", "icon": "heart"},
]

signal moment_started(moment: Dictionary)
signal moment_ended(moment: Dictionary, reason: String)
signal moment_action_requested(action_id: String, payload: Dictionary)
signal partner_invite_created(invite: Dictionary)
signal partner_invite_resolved(invite: Dictionary, accepted: bool, reason: String)
signal dining_solo_fallback(dining_state: Dictionary)

var active_moment: Dictionary = {}
var cooldown_sec: float = 0.0
var active_dining: Dictionary = {}
var pending_invite: Dictionary = {}

var _seq: int = 0
var _rng: RandomNumberGenerator = null
var _was_hero_agent_online: bool = false
var _was_partner_agent_online: bool = false
var _decline_symbol_timer: float = 0.0
var _decline_symbol_next: String = ""


func reset_runtime() -> void:
	active_moment.clear()
	cooldown_sec = 0.0
	active_dining.clear()
	pending_invite.clear()
	_was_hero_agent_online = false
	_was_partner_agent_online = false
	_decline_symbol_timer = 0.0
	_decline_symbol_next = ""


func _get_rng(k: Node = null) -> RandomNumberGenerator:
	if _rng == null:
		_rng = RandomNumberGenerator.new()
		var sd := 20261224
		if k != null and k.get("session") != null and k.session.get("world_seed") != null:
			sd = int(k.session.world_seed)
		var ts := int(Time.get_ticks_msec()) & 0x7FFFFFFF
		_rng.seed = int((sd * 48271 + ts * 16807 + 0x3C6E) & 0x7FFFFFFF)
	return _rng


func _next_id(prefix: String) -> String:
	_seq += 1
	return "%s_%d" % [prefix, _seq]


static func _is_agent_online(k: Node, cid: String) -> bool:
	var gw: Variant = k.get("_resident_gateway") if k != null else null
	if gw == null or not is_instance_valid(gw):
		return false
	if gw.has_method("is_resident_ai_online"):
		return bool(gw.call("is_resident_ai_online", cid))
	return false


static func _get_clock_hour(k: Node) -> int:
	if k != null and k.get("clock") != null and k.clock.has_method("get_datetime"):
		var dt: Dictionary = k.clock.call("get_datetime") as Dictionary
		return int(dt.get("hour", 12))
	return 12


static func _get_partner_actor(k: Node) -> Variant:
	if k == null:
		return null
	var stg_p: Variant = k.get("_interior_stage")
	if stg_p != null and bool(stg_p.get("is_active")):
		var npcs: Variant = stg_p.get("_indoor_npc_actors")
		if npcs is Dictionary and (npcs as Dictionary).has(MANAGER):
			var ia: Variant = (npcs as Dictionary)[MANAGER]
			if is_instance_valid(ia):
				return ia
	if k.get("world_props") != null and k.world_props.has_method("get_npc_actor"):
		var oa: Variant = k.world_props.call("get_npc_actor", MANAGER)
		if is_instance_valid(oa):
			return oa
	return null


static func is_partner_visiting_player_home(k: Node) -> bool:
	var stage: Variant = k.get("_interior_stage") if k != null else null
	if stage == null:
		return false
	if not bool(stage.get("is_active")) or String(stage.get("site_id", "")) != "home:player":
		return false
	var npcs: Variant = stage.get("_indoor_npc_actors")
	if npcs is Dictionary and (npcs as Dictionary).has(MANAGER):
		var act: Variant = (npcs as Dictionary)[MANAGER]
		return is_instance_valid(act) and bool(act.get("visible"))
	return false


static func is_offline_partner_available_for_invite(clock_hour: int, visiting_home: bool = false) -> Dictionary:
	## Offline Partner accepts ONLY during off-duty hours (07:00-08:00, 20:00-22:00) or already visiting home:player.
	## Politely declines during 08:00-20:00 cabin duty with shop+clock symbols, and 22:00-07:00 resting with sleep+clock.
	if visiting_home:
		return {"available": true, "reason": "visiting_home", "symbols": ["heart"]}
	var h := posmod(clock_hour, 24)
	if h == 7 or (h >= 20 and h < 22):
		return {"available": true, "reason": "off_duty", "symbols": ["heart"]}
	if h >= 8 and h < 20:
		return {"available": false, "reason": "cabin_duty", "symbols": ["shop", "clock"]}
	return {"available": false, "reason": "resting_upstairs", "symbols": ["sleep", "clock"]}


func is_moment_active() -> bool:
	return not active_moment.is_empty()


func get_active_moment() -> Dictionary:
	return active_moment.duplicate(true)


func has_active_dining() -> bool:
	return not active_dining.is_empty()


func get_active_dining() -> Dictionary:
	return active_dining.duplicate(true)


func get_pending_invite_for_agent(cid: String) -> Dictionary:
	## Projected into observe.isle.scene for online Partner Agent (ttl = 45s).
	if cid != MANAGER or pending_invite.is_empty():
		return {}
	if String(pending_invite.get("status", "")) != "pending":
		return {}
	if float(pending_invite.get("remaining_sec", 0.0)) <= 0.0:
		return {}
	return {
		"invite_id": String(pending_invite.get("id", "")),
		"kind": String(pending_invite.get("kind", "show_and_tell")),
		"from": String(pending_invite.get("from_cid", HERO)),
		"item_id": String(pending_invite.get("item_id", "")),
		"site_id": String(pending_invite.get("site_id", "outdoors")),
		"room_id": String(pending_invite.get("room_id", "")),
		"target_uid": String(pending_invite.get("target_uid", "")),
		"picnic_pid": String(pending_invite.get("picnic_pid", "")),
		"ttl_sec": int(ceil(float(pending_invite.get("remaining_sec", 0.0)))),
	}


func get_context_pills(k: Node = null) -> Array[Dictionary]:
	if not is_moment_active():
		return []
	var out: Array[Dictionary] = []
	var slot_idx := int(active_moment.get("slot_idx", -1))
	var iid := String(active_moment.get("item_id", ""))
	var uid := String(active_moment.get("uid", ""))
	var already_keepsake := bool(active_moment.get("is_keepsake", false))
	var can_place := false
	if slot_idx >= 0 and not iid.is_empty():
		if k != null and k.get("home") != null and k.get("db") != null and k.home.has_method("_is_decoratable_item"):
			can_place = bool(k.home.call("_is_decoratable_item", iid, k.db))
		else:
			can_place = true
	elif not uid.is_empty():
		can_place = true
	for act in MOMENT_ACTIONS:
		var aid := String(act["id"])
		if aid == "help_place" and not can_place:
			continue
		if aid == "mark_keepsake" and already_keepsake:
			continue
		out.append(act.duplicate(true))
	return out


func can_trigger_moment(k: Node, trigger_kind: String, ignore_cooldown: bool = false) -> bool:
	if not TRIGGER_KINDS.has(trigger_kind):
		return false
	if not active_moment.is_empty():
		return false
	if not ignore_cooldown and cooldown_sec > 0.0:
		return false
	if k == null:
		return false
	if k.get("villagers") != null and k.villagers.get("life") != null:
		if String(k.villagers.life.get("mode")) != "awake":
			return false
	if k.get("mystery_tour") != null and bool(k.mystery_tour.get("is_active")):
		return false
	if (k.has_method("is_visiting_home") and bool(k.call("is_visiting_home"))) or (k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))):
		return false
	if k.get("swim_state") != null and k.swim_state.has_method("is_in_water") and bool(k.swim_state.call("is_in_water")):
		return false
	if k.get("nook_miles") != null and k.nook_miles.has_method("is_co_focus_active") and bool(k.nook_miles.call("is_co_focus_active")):
		return false
	if k.get("hero_life") != null and k.hero_life.has_method("blocked") and bool(k.hero_life.call("blocked", k)):
		return false
	return true


func trigger_show_and_tell(
	k: Node,
	trigger_kind: String,
	payload: Dictionary = {},
	ignore_cooldown: bool = false
) -> Dictionary:
	## Starts a low-frequency (12-18 min), non-blocking `present_item` Show-and-Tell ritual.
	if not can_trigger_moment(k, trigger_kind, ignore_cooldown):
		return {"ok": false, "reason": "moment_ineligible"}
	var rng := _get_rng(k)
	cooldown_sec = rng.randf_range(COOLDOWN_MIN_SEC, COOLDOWN_MAX_SEC)
	var dur := rng.randf_range(MOMENT_DURATION_MIN_SEC, MOMENT_DURATION_MAX_SEC)
	var site_id := "outdoors"
	var room_id := ""
	var stg_m: Variant = k.get("_interior_stage")
	if stg_m != null and bool(stg_m.get("is_active")):
		site_id = String(stg_m.get("site_id"))
		room_id = String(stg_m.get("room_id"))
	var iid := String(payload.get("item_id", ""))
	var slot_idx := int(payload.get("slot_idx", -1))
	var uid := String(payload.get("uid", ""))
	var pid := String(payload.get("pid", ""))
	var emote := String(payload.get("emote", TRIGGER_EMOTES.get(trigger_kind, "sparkle")))
	var hero_online := _is_agent_online(k, HERO)
	_was_hero_agent_online = hero_online
	var wpos := Vector3.ZERO
	if k.get("player_actor") != null and is_instance_valid(k.player_actor):
		wpos = k.player_actor.current_anchor_pos as Vector3
	active_moment = {
		"id": _next_id("moment"),
		"trigger_kind": trigger_kind,
		"item_id": iid,
		"slot_idx": slot_idx,
		"uid": uid,
		"pid": pid,
		"site_id": site_id,
		"room_id": room_id,
		"emote": emote,
		"is_keepsake": bool(payload.get("is_keepsake", false)),
		"is_duo": bool(payload.get("is_duo", trigger_kind == "duo_polaroid")),
		"started_by_agent": hero_online,
		"remaining_sec": dur,
		"world_pos": wpos,
	}
	if k.get("player_actor") != null and is_instance_valid(k.player_actor):
		var pa: Variant = k.player_actor
		if pa.has_method("play_tool_action"):
			pa.call("play_tool_action", "present_item")
		if pa.has_method("show_pixel_bubble"):
			pa.call("show_pixel_bubble", emote, "", minf(dur, 6.0))
	if trigger_kind == "duo_polaroid" and bool(payload.get("record_photo_fact", false)):
		record_duo_photo_fact(k, payload)
	moment_started.emit(active_moment.duplicate(true))
	return {"ok": true, "moment": active_moment.duplicate(true)}


func end_moment(k: Node = null, reason: String = "done") -> void:
	if active_moment.is_empty():
		return
	var ended := active_moment.duplicate(true)
	active_moment.clear()
	_was_hero_agent_online = false
	if k != null and k.get("player_actor") != null and is_instance_valid(k.player_actor):
		if k.player_actor.has_method("clear_pixel_bubble") and reason in ["cancelled", "interrupted"]:
			k.player_actor.call("clear_pixel_bubble")
	moment_ended.emit(ended, reason)


func perform_moment_action(k: Node, action_id: String) -> Dictionary:
	## Executes one of the 4 Show-and-Tell actions: inspect, help_place, mark_keepsake, invite_partner.
	if not is_moment_active():
		return {"ok": false, "reason": "no_active_moment"}
	match action_id:
		"inspect":
			active_moment["remaining_sec"] = maxf(float(active_moment.get("remaining_sec", 0.0)), 10.0)
			if k != null and k.get("player_actor") != null and is_instance_valid(k.player_actor):
				if k.player_actor.has_method("show_pixel_bubble"):
					k.player_actor.call("show_pixel_bubble", "happy", "", 2.8)
				if k.player_actor.has_method("trigger_greet_hop") and not bool(k.player_actor.call("is_seated_or_seating")):
					k.player_actor.call("trigger_greet_hop")
			var snap := active_moment.duplicate(true)
			moment_action_requested.emit("inspect", snap)
			return {"ok": true, "action": "inspect", "moment": snap}

		"help_place":
			# ZERO ownership transfer: always operates strictly on Hero's own slot/room item!
			var s_idx := int(active_moment.get("slot_idx", -1))
			var iid := String(active_moment.get("item_id", ""))
			var uid := String(active_moment.get("uid", ""))
			if s_idx >= 0 and k != null and k.get("pockets") != null:
				var slot_d: Dictionary = k.pockets.get_slot(s_idx) as Dictionary
				if slot_d.is_empty() or (not iid.is_empty() and String(slot_d.get("id", "")) != iid):
					return {"ok": false, "reason": "hero_slot_changed"}
			var place_req := {
				"owner": HERO,
				"zero_transfer": true,
				"slot_idx": s_idx,
				"item_id": iid,
				"uid": uid,
				"site_id": String(active_moment.get("site_id", "outdoors")),
				"room_id": String(active_moment.get("room_id", "")),
			}
			moment_action_requested.emit("help_place", place_req)
			end_moment(k, "help_place")
			return {"ok": true, "action": "help_place", "request": place_req}

		"mark_keepsake":
			var ks_res := _apply_keepsake_mark(k, active_moment)
			if not bool(ks_res.get("ok", false)):
				return ks_res
			active_moment["is_keepsake"] = true
			if k != null and k.get("player_actor") != null and is_instance_valid(k.player_actor):
				if k.player_actor.has_method("show_pixel_bubble"):
					k.player_actor.call("show_pixel_bubble", "heart", "", 3.2)
			moment_action_requested.emit("mark_keepsake", ks_res.duplicate(true))
			end_moment(k, "keepsake")
			return ks_res

		"invite_partner":
			return request_partner_invite(k, "show_and_tell", active_moment)

		_:
			return {"ok": false, "reason": "unknown_action"}


func _apply_keepsake_mark(k: Node, moment: Dictionary) -> Dictionary:
	if k == null:
		return {"ok": false, "reason": "missing_kernel"}
	var s_idx := int(moment.get("slot_idx", -1))
	var uid := String(moment.get("uid", ""))
	var pid := String(moment.get("pid", ""))
	var room_id := String(moment.get("room_id", "main"))
	var iid := String(moment.get("item_id", ""))
	var is_duo := bool(moment.get("is_duo", false))
	var mutate_fn := func() -> Dictionary:
		var marked_id := iid
		var marked := false
		if s_idx >= 0 and k.get("pockets") != null and s_idx < (k.pockets.slots as Array).size():
			var sd: Dictionary = (k.pockets.slots[s_idx] as Dictionary).duplicate(true)
			if not sd.is_empty() and (iid.is_empty() or String(sd.get("id", "")) == iid):
				var sm: Dictionary = (sd.get("meta", {}) as Dictionary).duplicate(true) if (sd.get("meta") is Dictionary) else {}
				sm["keepsake"] = true
				sd["meta"] = sm
				k.pockets.edit_slots()[s_idx] = sd
				marked_id = String(sd.get("id", iid))
				marked = true
		if not marked and not uid.is_empty() and k.get("home") != null and k.home.rooms.has(room_id):
			var rd: Dictionary = k.home.rooms[room_id] as Dictionary
			var r_items: Array = rd.get("items", []) as Array
			for i in range(r_items.size()):
				var it: Dictionary = r_items[i] as Dictionary
				if String(it.get("uid", "")) == uid:
					var upd := it.duplicate(true)
					var um: Dictionary = (upd.get("meta", {}) as Dictionary).duplicate(true) if (upd.get("meta") is Dictionary) else {}
					um["keepsake"] = true
					upd["meta"] = um
					r_items[i] = upd
					rd["items"] = r_items
					k.home.rooms[room_id] = rd
					marked_id = String(it.get("id", iid))
					marked = true
					break
		if not marked and not pid.is_empty() and k.get("tile_map") != null and not bool(k.tile_map.get("write_fence")):
			if k.tile_map.placements.has(pid):
				var pd: Dictionary = (k.tile_map.placements[pid] as Dictionary).duplicate(true)
				var pm: Dictionary = (pd.get("meta", {}) as Dictionary).duplicate(true) if (pd.get("meta") is Dictionary) else {}
				pm["keepsake"] = true
				pd["meta"] = pm
				k.tile_map.placements[pid] = pd
				marked_id = String(pd.get("item_id", iid))
				marked = true
		if not marked:
			return {"ok": false, "reason": "target_not_found"}
		if k.get("villagers") != null and k.villagers.get("life") != null:
			var item_nm: String = String(k.db.get_item_name(marked_id)) if (k.get("db") != null and not marked_id.is_empty()) else "心爱小物"
			var parts: Array = [HERO, MANAGER] if is_duo else [HERO]
			k.villagers.life.record(k, "keepsake", "将%s留作纪念" % item_nm, {"item_id": marked_id, "keepsake": true}, parts)
		return {"ok": true, "action": "mark_keepsake", "item_id": marked_id, "keepsake": true}

	if k.get("session") != null and k.session.has_method("commit_op"):
		if bool(k.session.get("read_only")) or bool(k.session.get("commit_unknown_locked")) or bool(k.session.get("is_ephemeral_scene")):
			return {"ok": false, "reason": "session_unavailable"}
		return k.session.call("commit_op", "player", "mark_keepsake", mutate_fn, "", {}, true) as Dictionary
	return mutate_fn.call()


func record_duo_photo_fact(k: Node, photo_info: Dictionary) -> Dictionary:
	## Records an objective Polaroid photo fact in IsleDailyLife with accurate photo_kind,
	## subject, and actual framed participants (never mislabeling bird shots or crediting
	## an absent resident such as starter_uchi when another resident was in frame).
	if k == null or k.get("villagers") == null or k.villagers.get("life") == null:
		return {"ok": false, "reason": "missing_life"}
	var trig_src := String(photo_info.get("trigger_source", "")).strip_edges().to_lower()
	var raw_kind := String(photo_info.get("photo_kind", "")).strip_edges().to_lower()
	var bird_subj: Dictionary = (photo_info.get("bird_subject", {}) as Dictionary) if (photo_info.get("bird_subject") is Dictionary) else {}
	var is_bird := (raw_kind == "bird") or (trig_src in ["bird_click", "bird_auto"])
	if is_bird and bird_subj.is_empty():
		var b_uid := String(photo_info.get("bird_uid", "")).strip_edges()
		var b_mem := int(photo_info.get("bird_member", 0))
		var raw_birds: Variant = photo_info.get("birds", [])
		if raw_birds is Array:
			for bv in (raw_birds as Array):
				if bv is Dictionary:
					var bd := bv as Dictionary
					if b_uid.is_empty() or (String(bd.get("uid", "")) == b_uid and int(bd.get("member", 0)) == b_mem):
						bird_subj = bd
						break

	var site_s := String(photo_info.get("site", "outdoors"))
	var parts: Array = [HERO]
	var is_duo := false
	var photo_kind := "bird" if is_bird else raw_kind
	var summary := "拍下了一张拍立得照片"
	var details := {
		"photo_kind": photo_kind,
		"is_duo_shot": false,
		"site": site_s,
		"room": String(photo_info.get("room", "")),
		"photo_file": String(photo_info.get("photo_file", "")),
	}

	if is_bird:
		var b_kind := String(bird_subj.get("kind", "")).strip_edges()
		var b_act := String(bird_subj.get("action", "")).strip_edges()
		var b_name := "野鸟"
		if not b_kind.is_empty():
			var almanac_scr := preload("res://scripts/isle/pasture/almanac.gd")
			if almanac_scr.BIRDS.has(b_kind):
				b_name = String(almanac_scr.BIRDS[b_kind][0])
			details["bird_kind"] = b_kind
			details["bird_name"] = b_name
		if not b_act.is_empty():
			details["bird_action"] = b_act
		summary = ("拍下了%s（%s）的观鸟照片" % [b_name, b_act]) if not b_act.is_empty() else ("拍下了%s的观鸟照片" % b_name)
	else:
		var has_subjects_key := photo_info.has("subjects") and (photo_info.get("subjects") is Array)
		var framed_others: Array[String] = []
		if has_subjects_key:
			for sv in (photo_info.get("subjects", []) as Array):
				var sid := String(sv).strip_edges().to_lower()
				if sid.is_empty() or sid == HERO or framed_others.has(sid):
					continue
				if sid == MANAGER or (k.has_method("is_playable_resident") and bool(k.call("is_playable_resident", sid))):
					framed_others.append(sid)
		elif bool(photo_info.get("is_duo_shot", photo_info.get("is_duo", false))):
			framed_others.append(MANAGER)

		for oid in framed_others:
			parts.append(oid)
		is_duo = parts.size() >= 2
		if photo_kind.is_empty():
			photo_kind = "group" if parts.size() >= 3 else ("duo" if is_duo else "scenic")
		details["photo_kind"] = photo_kind
		details["is_duo_shot"] = is_duo
		details["subjects"] = parts.duplicate()
		if is_duo:
			var other_names: Array[String] = []
			for oid in framed_others:
				var nm := ""
				if k.has_method("get_resident_display_name"):
					nm = String(k.call("get_resident_display_name", oid)).strip_edges()
				if nm.is_empty():
					nm = "搭档" if oid == MANAGER else oid
				other_names.append(nm)
			if parts.size() == 2:
				summary = "与%s一起拍下了双人拍立得合照" % other_names[0]
			else:
				summary = "与%s一起拍下了多人拍立得合照" % "、".join(other_names)

	var commit_fn := func() -> Dictionary:
		k.villagers.life.record(k, "photo", summary, details, parts)
		return {"ok": true, "photo_kind": photo_kind, "is_duo_shot": is_duo, "participants": parts}
	if k.get("session") != null and k.session.has_method("commit_op"):
		if bool(k.session.get("read_only")) or bool(k.session.get("commit_unknown_locked")) or bool(k.session.get("is_ephemeral_scene")):
			return {"ok": false, "reason": "session_unavailable"}
		return k.session.call("commit_op", "clover", "record_photo", commit_fn, "", {}, true) as Dictionary
	return commit_fn.call()


# =============================================================================
# Shared Tabletop Dining, Outdoor Picnic Basket & Partner Invite Rituals
# =============================================================================

func start_shared_dining(k: Node, dining_info: Dictionary) -> Dictionary:
	## Starts the non-blocking 20-32s shared dining wait window for a tabletop or picnic dish.
	var rng := _get_rng(k)
	var wait_s := rng.randf_range(DINING_WAIT_MIN_SEC, DINING_WAIT_MAX_SEC)
	active_dining = {
		"id": _next_id("dine"),
		"source_kind": String(dining_info.get("source_kind", "table")), # "table" | "picnic"
		"site_id": String(dining_info.get("site_id", "home:player")),
		"room_id": String(dining_info.get("room_id", "main")),
		"dish_uid": String(dining_info.get("dish_uid", "")),
		"picnic_pid": String(dining_info.get("picnic_pid", "")),
		"dish_index": int(dining_info.get("dish_index", 0)),
		"item_id": String(dining_info.get("item_id", "")),
		"remaining_wait_sec": wait_s,
		"partner_responded": false,
		"partner_accepted": false,
		"solo_eaten": false,
	}
	return {"ok": true, "dining": active_dining.duplicate(true)}


func serve_dish_on_home_table(k: Node, room_id: String, dish_uid: String, cooked_by: String = HERO) -> Dictionary:
	## Stamps served_portions=2, cooked_by="clover" onto a placed home dish & starts shared dining window.
	if k == null or k.get("home") == null or not k.home.rooms.has(room_id):
		return {"ok": false, "reason": "missing_room"}
	var mutate_fn := func() -> Dictionary:
		var rd: Dictionary = k.home.rooms[room_id] as Dictionary
		var r_items: Array = rd.get("items", []) as Array
		for i in range(r_items.size()):
			var it: Dictionary = r_items[i] as Dictionary
			if String(it.get("uid", "")) != dish_uid:
				continue
			var iid := String(it.get("id", ""))
			if not FoodEcology.is_dish_item(iid, k.get("db")):
				return {"ok": false, "reason": "not_dish"}
			var upd := it.duplicate(true)
			var base_m: Dictionary = (upd.get("meta", {}) as Dictionary) if (upd.get("meta") is Dictionary) else {}
			var var_s := String(upd.get("variant", ""))
			var served_meta := FoodEcology.make_served_dish_meta(iid, base_m, cooked_by, -1, k.get("db"), var_s)
			upd["meta"] = served_meta
			r_items[i] = upd
			rd["items"] = r_items
			k.home.rooms[room_id] = rd
			return {"ok": true, "item_id": iid, "dish_uid": dish_uid, "served_portions": int(served_meta.get("served_portions", FoodEcology.DEFAULT_SERVED_PORTIONS))}
		return {"ok": false, "reason": "dish_not_found"}

	var res: Dictionary
	if k.get("session") != null and k.session.has_method("commit_op"):
		if bool(k.session.get("read_only")) or bool(k.session.get("commit_unknown_locked")) or bool(k.session.get("is_ephemeral_scene")):
			return {"ok": false, "reason": "session_unavailable"}
		res = k.session.call("commit_op", "clover", "serve_table_dish", mutate_fn, "", {}, true) as Dictionary
	else:
		res = mutate_fn.call()
	if bool(res.get("ok", false)):
		var d_start := start_shared_dining(k, {
			"source_kind": "table",
			"site_id": "home:player",
			"room_id": room_id,
			"dish_uid": dish_uid,
			"item_id": String(res.get("item_id", "")),
		})
		res["dining"] = d_start.get("dining", {})
	return res


func serve_dish_to_picnic_basket(k: Node, basket_pid: String, slot_idx: int, cooked_by: String = HERO) -> Dictionary:
	## Places a dish from Hero's pocket onto an outdoor furn_picnic_basket (up to 2 dishes) & starts shared dining window.
	if k == null or k.get("tile_map") == null or k.get("pockets") == null or k.get("db") == null:
		return {"ok": false, "reason": "missing_dep"}
	if bool(k.tile_map.get("write_fence")) or not k.tile_map.placements.has(basket_pid):
		return {"ok": false, "reason": "basket_unavailable"}
	var mutate_fn := func() -> Dictionary:
		var basket: Dictionary = (k.tile_map.placements[basket_pid] as Dictionary).duplicate(true)
		var sr := FoodEcology.serve_dish_to_picnic(basket, slot_idx, k.pockets, k.db, cooked_by)
		if bool(sr.get("ok", false)):
			k.tile_map.placements[basket_pid] = basket
		return sr
	var res: Dictionary
	if k.get("session") != null and k.session.has_method("commit_op"):
		if bool(k.session.get("read_only")) or bool(k.session.get("commit_unknown_locked")) or bool(k.session.get("is_ephemeral_scene")):
			return {"ok": false, "reason": "session_unavailable"}
		res = k.session.call("commit_op", "clover", "serve_picnic_dish", mutate_fn, "", {}, true) as Dictionary
	else:
		res = mutate_fn.call()
	if bool(res.get("ok", false)):
		var dish_d: Dictionary = res.get("dish", {}) as Dictionary
		var d_start := start_shared_dining(k, {
			"source_kind": "picnic",
			"site_id": "outdoors",
			"room_id": "",
			"picnic_pid": basket_pid,
			"dish_index": int(res.get("dish_index", 0)),
			"item_id": String(dish_d.get("id", "")),
		})
		res["dining"] = d_start.get("dining", {})
	return res


func request_partner_invite(k: Node, invite_kind: String, info: Dictionary = {}) -> Dictionary:
	## Sends an invite to Partner ("starter_uchi"):
	## - Online Partner Agent -> pending_invite (ttl=45s) for observe.isle.scene
	## - Offline Partner -> accepts ONLY during off-duty hours (07:00-08:00, 20:00-22:00) or already visiting home:player;
	##   politely declines during 08:00-20:00 cabin duty with shop+clock symbols.
	var site_id := String(info.get("site_id", "outdoors"))
	var room_id := String(info.get("room_id", ""))
	var stg_i: Variant = k.get("_interior_stage") if k != null else null
	if stg_i != null and bool(stg_i.get("is_active")):
		site_id = String(stg_i.get("site_id"))
		room_id = String(stg_i.get("room_id"))
	var partner_online := _is_agent_online(k, MANAGER)
	_was_partner_agent_online = partner_online
	var inv_id := _next_id("invite")
	var inv := {
		"id": inv_id,
		"kind": invite_kind,
		"from_cid": HERO,
		"to_cid": MANAGER,
		"item_id": String(info.get("item_id", "")),
		"site_id": site_id,
		"room_id": room_id,
		"target_uid": String(info.get("dish_uid", info.get("uid", ""))),
		"picnic_pid": String(info.get("picnic_pid", "")),
		"ttl_sec": ONLINE_INVITE_TTL_SEC,
		"remaining_sec": ONLINE_INVITE_TTL_SEC,
		"online_target": partner_online,
		"status": "pending",
	}
	if partner_online:
		pending_invite = inv
		partner_invite_created.emit(pending_invite.duplicate(true))
		return {"ok": true, "pending": true, "online_target": true, "invite": pending_invite.duplicate(true)}

	var avail := is_offline_partner_available_for_invite(_get_clock_hour(k), is_partner_visiting_player_home(k))
	var accepted := bool(avail.get("available", false))
	var reason := String(avail.get("reason", "off_duty" if accepted else "cabin_duty"))
	var symbols: Array = avail.get("symbols", ["heart"] if accepted else ["shop", "clock"]) as Array
	inv["status"] = "accepted" if accepted else "declined"
	inv["remaining_sec"] = 0.0
	inv["reason"] = reason
	inv["symbols"] = symbols.duplicate()
	pending_invite.clear()
	_play_offline_invite_symbols(k, accepted, symbols)
	if invite_kind == "dine" and not active_dining.is_empty():
		active_dining["partner_responded"] = true
		active_dining["partner_accepted"] = accepted
	partner_invite_resolved.emit(inv.duplicate(true), accepted, reason)
	return {
		"ok": true,
		"pending": false,
		"online_target": false,
		"accepted": accepted,
		"reason": reason,
		"symbols": symbols.duplicate(),
		"invite": inv,
	}


func invite_partner_to_dine(k: Node, dining_info: Dictionary = {}) -> Dictionary:
	if active_dining.is_empty() and not dining_info.is_empty():
		start_shared_dining(k, dining_info)
	return request_partner_invite(k, "dine", active_dining if not active_dining.is_empty() else dining_info)


func respond_to_partner_invite(k: Node, invite_id: String, accept: bool, reason: String = "") -> Dictionary:
	## Called when online Partner Agent accepts/declines a pending_invite within its 45s TTL.
	if pending_invite.is_empty() or String(pending_invite.get("status", "")) != "pending":
		return {"ok": false, "reason": "no_pending_invite"}
	if not invite_id.is_empty() and String(pending_invite.get("id", "")) != invite_id:
		return {"ok": false, "reason": "invite_id_mismatch"}
	var resolved := pending_invite.duplicate(true)
	resolved["status"] = "accepted" if accept else "declined"
	resolved["remaining_sec"] = 0.0
	var r_str := reason if not reason.is_empty() else ("accepted" if accept else "declined")
	resolved["reason"] = r_str
	pending_invite.clear()
	_was_partner_agent_online = false
	if String(resolved.get("kind", "")) == "dine" and not active_dining.is_empty():
		active_dining["partner_responded"] = true
		active_dining["partner_accepted"] = accept
	partner_invite_resolved.emit(resolved.duplicate(true), accept, r_str)
	if accept and String(resolved.get("kind", "")) == "show_and_tell" and k != null and k.get("player_actor") != null and is_instance_valid(k.player_actor):
		if k.player_actor.has_method("show_pixel_bubble"):
			k.player_actor.call("show_pixel_bubble", "heart", "", 3.0)
	return {"ok": true, "accepted": accept, "reason": r_str, "invite": resolved}


func _play_offline_invite_symbols(k: Node, accepted: bool, symbols: Array) -> void:
	if k == null:
		return
	var target_actor: Variant = _get_partner_actor(k)
	if target_actor == null or not bool(target_actor.get("visible")):
		target_actor = k.get("player_actor")
	if target_actor == null or not is_instance_valid(target_actor):
		return
	var first_sym := String(symbols[0]) if not symbols.is_empty() else ("heart" if accepted else "shop")
	if target_actor.has_method("show_pixel_bubble"):
		target_actor.call("show_pixel_bubble", first_sym, "", 2.4)
	if not accepted and symbols.size() >= 2:
		_decline_symbol_timer = 1.6
		_decline_symbol_next = String(symbols[1])
	else:
		_decline_symbol_timer = 0.0
		_decline_symbol_next = ""


func taste_served_dish(k: Node, target_info: Dictionary, eater_cid: String = HERO) -> Dictionary:
	## Direct single-portion tasting helper for Wave 2 context-menu "品尝" pill on indoor tables or furn_picnic_basket.
	if k == null or target_info.is_empty():
		return {"ok": false, "reason": "missing_target"}
	var src_kind := String(target_info.get("source_kind", "table"))
	var room_id := String(target_info.get("room_id", "main"))
	var dish_uid := String(target_info.get("dish_uid", target_info.get("uid", "")))
	var picnic_pid := String(target_info.get("picnic_pid", target_info.get("pid", "")))
	var dish_idx := int(target_info.get("dish_index", -1))
	var weather_id := String(k.call("_resolve_live_weather_id")) if k.has_method("_resolve_live_weather_id") else ""
	var is_rain := bool(k.call("is_currently_raining")) if k.has_method("is_currently_raining") else false
	var mutate_fn := func() -> Dictionary:
		var eco: Variant = k.get("food_ecology")
		if eco == null:
			eco = FoodEcology.new()
		var eat_res: Dictionary = {}
		var tasted_slot_snap: Dictionary = {}
		if src_kind == "picnic":
			if k.get("tile_map") == null or bool(k.tile_map.get("write_fence")) or not k.tile_map.placements.has(picnic_pid):
				return {"ok": false, "reason": "picnic_missing"}
			var basket: Dictionary = (k.tile_map.placements[picnic_pid] as Dictionary).duplicate(true)
			var p_dishes := FoodEcology.get_picnic_dishes(basket)
			if dish_idx >= 0 and dish_idx < p_dishes.size():
				tasted_slot_snap = p_dishes[dish_idx].duplicate(true)
			elif not p_dishes.is_empty():
				tasted_slot_snap = p_dishes[0].duplicate(true)
			eat_res = eco.taste_picnic_dish(basket, dish_idx, eater_cid, k.db, weather_id, is_rain)
			if bool(eat_res.get("ok", false)):
				k.tile_map.placements[picnic_pid] = basket
		else:
			if k.get("home") == null or not k.home.rooms.has(room_id):
				return {"ok": false, "reason": "room_missing"}
			var rd: Dictionary = k.home.rooms[room_id] as Dictionary
			var r_items: Array = rd.get("items", []) as Array
			var found_i := -1
			for i in range(r_items.size()):
				if String((r_items[i] as Dictionary).get("uid", "")) == dish_uid:
					found_i = i
					break
			if found_i < 0:
				return {"ok": false, "reason": "dish_missing"}
			var dish_rec: Dictionary = (r_items[found_i] as Dictionary).duplicate(true)
			tasted_slot_snap = dish_rec.duplicate(true)
			eat_res = eco.consume_served_dish_portion(dish_rec, eater_cid, k.db, weather_id, is_rain)
			if bool(eat_res.get("ok", false)):
				if bool(eat_res.get("depleted", false)):
					r_items.remove_at(found_i)
				else:
					r_items[found_i] = dish_rec
				rd["items"] = r_items
				k.home.rooms[room_id] = rd
		if not bool(eat_res.get("ok", false)):
			return eat_res
		var iid := String(eat_res.get("item_id", ""))
		if eater_cid == HERO and k.get("villagers") != null and k.villagers.get("life") != null and k.get("db") != null:
			var life: Variant = k.villagers.life
			var pts := maxi(1, int(k.db.get_slot_edible_stamina(tasted_slot_snap) if (not tasted_slot_snap.is_empty() and k.db.has_method("get_slot_edible_stamina")) else k.db.get_edible_stamina(iid)))
			var tasted_nm := String(k.db.get_slot_display_name(tasted_slot_snap)) if (not tasted_slot_snap.is_empty() and k.db.has_method("get_slot_display_name")) else String(k.db.get_item_name(iid))
			life.fullness = minf(100.0, float(life.fullness) + 24.0 + 8.0 * float(pts))
			life.energy = minf(100.0, float(life.energy) + 3.0 * float(pts))
			life.record(k, "dine", "品尝了" + tasted_nm, {
				"item_id": iid,
				"shared": false,
				"source_kind": src_kind,
				"remaining_portions": int(eat_res.get("remaining_portions", 0)),
			}, [HERO])
		return eat_res
	var res: Dictionary
	if k.get("session") != null and k.session.has_method("commit_op"):
		if bool(k.session.get("read_only")) or bool(k.session.get("commit_unknown_locked")) or bool(k.session.get("is_ephemeral_scene")):
			return {"ok": false, "reason": "session_unavailable"}
		res = k.session.call("commit_op", "player", "taste_served_dish", mutate_fn, "", {}, true) as Dictionary
	else:
		res = mutate_fn.call()
	if bool(res.get("ok", false)) and not active_dining.is_empty():
		var same_tbl := src_kind == "table" and String(active_dining.get("dish_uid", "")) == dish_uid
		var same_pic := src_kind == "picnic" and String(active_dining.get("picnic_pid", "")) == picnic_pid
		if (same_tbl or same_pic) and int(res.get("remaining_portions", 0)) <= 0:
			active_dining.clear()
	return res


func complete_shared_meal(k: Node, partner_joined: bool = true) -> Dictionary:
	## Executes shared (2 portions) or solo (1 portion, leaving 1 on table!) dining consumption & records IsleDailyLife fact.
	if k == null or active_dining.is_empty():
		return {"ok": false, "reason": "no_active_dining"}
	var d_snap := active_dining.duplicate(true)
	var src_kind := String(d_snap.get("source_kind", "table"))
	var room_id := String(d_snap.get("room_id", "main"))
	var dish_uid := String(d_snap.get("dish_uid", ""))
	var picnic_pid := String(d_snap.get("picnic_pid", ""))
	var dish_idx := int(d_snap.get("dish_index", 0))
	var weather_id := String(k.call("_resolve_live_weather_id")) if k.has_method("_resolve_live_weather_id") else ""
	var is_rain := bool(k.call("is_currently_raining")) if k.has_method("is_currently_raining") else false

	var mutate_fn := func() -> Dictionary:
		var eco: Variant = k.get("food_ecology")
		if eco == null:
			eco = FoodEcology.new()
		var hero_res: Dictionary = {}
		var partner_res: Dictionary = {}
		var eaten_iid := String(d_snap.get("item_id", ""))
		var eaten_snap: Dictionary = {}
		var rem_after := 0
		if src_kind == "picnic":
			if k.get("tile_map") == null or bool(k.tile_map.get("write_fence")) or not k.tile_map.placements.has(picnic_pid):
				return {"ok": false, "reason": "picnic_missing"}
			var basket: Dictionary = (k.tile_map.placements[picnic_pid] as Dictionary).duplicate(true)
			var pd_arr := FoodEcology.get_picnic_dishes(basket)
			if dish_idx >= 0 and dish_idx < pd_arr.size():
				eaten_snap = pd_arr[dish_idx].duplicate(true)
			elif not pd_arr.is_empty():
				eaten_snap = pd_arr[0].duplicate(true)
			hero_res = eco.taste_picnic_dish(basket, dish_idx, HERO, k.db, weather_id, is_rain)
			if not bool(hero_res.get("ok", false)):
				return hero_res
			eaten_iid = String(hero_res.get("item_id", eaten_iid))
			rem_after = int(hero_res.get("remaining_portions", 0))
			if partner_joined and rem_after > 0:
				partner_res = eco.taste_picnic_dish(basket, dish_idx, MANAGER, k.db, weather_id, is_rain)
				if bool(partner_res.get("ok", false)):
					rem_after = int(partner_res.get("remaining_portions", 0))
			k.tile_map.placements[picnic_pid] = basket
		else:
			if k.get("home") == null or not k.home.rooms.has(room_id):
				return {"ok": false, "reason": "room_missing"}
			var rd: Dictionary = k.home.rooms[room_id] as Dictionary
			var r_items: Array = rd.get("items", []) as Array
			var found_i := -1
			for i in range(r_items.size()):
				if String((r_items[i] as Dictionary).get("uid", "")) == dish_uid:
					found_i = i
					break
			if found_i < 0:
				return {"ok": false, "reason": "dish_missing"}
			var dish_rec: Dictionary = (r_items[found_i] as Dictionary).duplicate(true)
			eaten_snap = dish_rec.duplicate(true)
			hero_res = eco.consume_served_dish_portion(dish_rec, HERO, k.db, weather_id, is_rain)
			if not bool(hero_res.get("ok", false)):
				return hero_res
			eaten_iid = String(hero_res.get("item_id", eaten_iid))
			rem_after = int(hero_res.get("remaining_portions", 0))
			if partner_joined and rem_after > 0:
				partner_res = eco.consume_served_dish_portion(dish_rec, MANAGER, k.db, weather_id, is_rain)
				if bool(partner_res.get("ok", false)):
					rem_after = int(partner_res.get("remaining_portions", 0))
			if rem_after <= 0:
				r_items.remove_at(found_i)
			else:
				r_items[found_i] = dish_rec
			rd["items"] = r_items
			k.home.rooms[room_id] = rd

		# Gentle fullness & energy replenishment on Hero
		if k.get("villagers") != null and k.villagers.get("life") != null and k.get("db") != null:
			var life: Variant = k.villagers.life
			var pts := maxi(1, int(k.db.get_slot_edible_stamina(eaten_snap) if (not eaten_snap.is_empty() and k.db.has_method("get_slot_edible_stamina")) else k.db.get_edible_stamina(eaten_iid)))
			life.fullness = minf(100.0, float(life.fullness) + 24.0 + 8.0 * float(pts))
			life.energy = minf(100.0, float(life.energy) + 3.0 * float(pts))
			var dish_nm := String(k.db.get_slot_display_name(eaten_snap)) if (not eaten_snap.is_empty() and k.db.has_method("get_slot_display_name")) else String(k.db.get_item_name(eaten_iid))
			var parts: Array = [HERO, MANAGER] if partner_joined else [HERO]
			var verb := "和搭档一起享用了" if partner_joined else "独自品尝了一份"
			if src_kind == "picnic":
				verb = "和搭档在户外野餐享用了" if partner_joined else "在野餐篮旁品尝了一份"
			life.record(k, "dine", verb + dish_nm, {
				"item_id": eaten_iid,
				"shared": partner_joined,
				"source_kind": src_kind,
				"remaining_portions": rem_after,
			}, parts)
		return {
			"ok": true,
			"item_id": eaten_iid,
			"partner_joined": partner_joined,
			"remaining_portions": rem_after,
			"source_kind": src_kind,
		}

	var res: Dictionary
	if k.get("session") != null and k.session.has_method("commit_op"):
		if bool(k.session.get("read_only")) or bool(k.session.get("commit_unknown_locked")) or bool(k.session.get("is_ephemeral_scene")):
			return {"ok": false, "reason": "session_unavailable"}
		res = k.session.call("commit_op", "clover", "shared_dine", mutate_fn, "", {}, true) as Dictionary
	else:
		res = mutate_fn.call()
	if bool(res.get("ok", false)):
		active_dining["solo_eaten"] = not partner_joined
		var fin_snap := active_dining.duplicate(true)
		active_dining.clear()
		if k.get("player_actor") != null and is_instance_valid(k.player_actor):
			if k.player_actor.has_method("play_tool_action"):
				k.player_actor.call("play_tool_action", "eat_item")
			if k.player_actor.has_method("show_pixel_bubble"):
				k.player_actor.call("show_pixel_bubble", "heart" if partner_joined else "tea", "", 2.8)
		if not partner_joined:
			dining_solo_fallback.emit(fin_snap)
	return res


func tick(k: Node, delta: float) -> void:
	## Pure-runtime ticker: manages show-and-tell cooldown/timeout, online Agent disconnect fallback,
	## 45s online invite TTL, and calm 20-32s solo dining fallback leaving 1 portion on table.
	if is_nan(delta) or not is_finite(delta) or delta <= 0.0:
		return
	if cooldown_sec > 0.0 and active_moment.is_empty():
		cooldown_sec = maxf(0.0, cooldown_sec - delta)

	# Second symbol pulse for offline Partner polite decline ("shop" -> "clock")
	if _decline_symbol_timer > 0.0:
		_decline_symbol_timer -= delta
		if _decline_symbol_timer <= 0.0 and not _decline_symbol_next.is_empty():
			var sym2 := _decline_symbol_next
			_decline_symbol_next = ""
			var ta: Variant = _get_partner_actor(k)
			if (ta == null or not bool(ta.get("visible"))) and k != null:
				ta = k.get("player_actor")
			if ta != null and is_instance_valid(ta) and ta.has_method("show_pixel_bubble"):
				ta.call("show_pixel_bubble", sym2, "", 2.4)

	# 1. Active Show-and-Tell moment + graceful Agent disconnect fallback
	if not active_moment.is_empty():
		var hero_online := _is_agent_online(k, HERO)
		if _was_hero_agent_online and not hero_online:
			_was_hero_agent_online = false
			active_moment["started_by_agent"] = false
			active_moment["remaining_sec"] = minf(float(active_moment.get("remaining_sec", DISCONNECT_GRACE_SEC)), DISCONNECT_GRACE_SEC)
		var rem_m := float(active_moment.get("remaining_sec", 0.0)) - delta
		if rem_m <= 0.0:
			end_moment(k, "timeout")
		else:
			active_moment["remaining_sec"] = rem_m

	# 2. Pending online Partner invite (ttl = 45s) + graceful disconnect fallback
	if not pending_invite.is_empty() and String(pending_invite.get("status", "")) == "pending":
		var p_online := _is_agent_online(k, MANAGER)
		if bool(pending_invite.get("online_target", false)) and _was_partner_agent_online and not p_online:
			# Online Partner disconnected mid-invite: fall back cleanly without blocking or hanging!
			_was_partner_agent_online = false
			var disc_inv := pending_invite.duplicate(true)
			disc_inv["status"] = "expired"
			disc_inv["remaining_sec"] = 0.0
			disc_inv["reason"] = "agent_disconnected"
			pending_invite.clear()
			if String(disc_inv.get("kind", "")) == "dine" and not active_dining.is_empty():
				active_dining["partner_responded"] = true
				active_dining["partner_accepted"] = false
			partner_invite_resolved.emit(disc_inv, false, "agent_disconnected")
		else:
			var rem_i := float(pending_invite.get("remaining_sec", 0.0)) - delta
			if rem_i <= 0.0:
				var exp_inv := pending_invite.duplicate(true)
				exp_inv["status"] = "expired"
				exp_inv["remaining_sec"] = 0.0
				pending_invite.clear()
				_was_partner_agent_online = false
				partner_invite_resolved.emit(exp_inv, false, "expired")
			else:
				pending_invite["remaining_sec"] = rem_i

	# 3. Shared dining 20-32s solo fallback (Hero calmly eats 1 portion, leaving 1 on table!)
	if not active_dining.is_empty() and not bool(active_dining.get("solo_eaten", false)) and not bool(active_dining.get("partner_accepted", false)):
		var rem_d := float(active_dining.get("remaining_wait_sec", 0.0)) - delta
		if rem_d <= 0.0:
			var solo_res := complete_shared_meal(k, false)
			if not bool(solo_res.get("ok", false)):
				active_dining.clear()
		else:
			active_dining["remaining_wait_sec"] = rem_d
