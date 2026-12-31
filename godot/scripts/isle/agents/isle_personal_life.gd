extends RefCounted
class_name IslePersonalLife
## Deep per-resident autonomous daily life, long-term duty coordination, and all-resident
## peer socialization coordinator (Phase 2C, Phase 3C, Phase 3D).
##
## Strictly pure-runtime (zero new IsleSave v9 modules, zero affinity/relationship numbers,
## zero offline prose bubbles — symbol-only reactions for offline residents).

const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const Life = preload("res://scripts/isle/social/isle_daily_life.gd")
const Cabin = preload("res://scripts/isle/facilities/isle_cabin.gd")
const HomesteadStorage = preload("res://scripts/isle/facilities/isle_homestead_storage.gd")
const House = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const Traits = preload("res://scripts/isle/core/isle_resident_traits.gd")
const Quirks = preload("res://scripts/isle/agents/isle_personality_quirks.gd")
const RoomLayout = preload("res://scripts/isle/world/isle_room_layout.gd")
const FoodEcology = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const TileMapData = preload("res://scripts/isle/world/isle_tile_map.gd")
const Trees = preload("res://scripts/isle/activities/isle_trees.gd")
const VenueSemantics = preload("res://scripts/isle/facilities/isle_venue_semantics.gd")
const PlayerCommerce = preload("res://scripts/isle/facilities/isle_player_commerce.gd")
const ToyboxSfx = preload("res://scripts/valley_toybox_sfx.gd")
const Rng = preload("res://scripts/isle/core/isle_rng.gd")
const IsleReservationsScript = preload("res://scripts/isle/agents/isle_reservations.gd")
const IsleLifePickerScript = preload("res://scripts/isle/agents/isle_life_picker.gd")
const IsleActivitySlotScript = preload("res://scripts/isle/agents/isle_activity_slot.gd")

const OUTFIT_COOLDOWN_SEC: float = 210.0 # >= 180s
const PERSONAL_SHOP_BUFFER_BELLS: int = 2400
const PLAYER_COMMERCE_MIN_RESERVE_BELLS: int = 120
const DEPOSIT_FREE_SLOTS_THRESHOLD: int = 4
const DUTY_CHECK_MIN_SEC: float = 75.0
const DUTY_CHECK_MAX_SEC: float = 135.0
const DUTY_CLAIM_DEFAULT_TTL_MS: int = 40000
const DUTY_COOK_DISH_TARGET: int = 4
const DUTY_CRAFT_MATERIAL_RESERVE: int = 8
const DUTY_CRAFT_DUPLICATE_CAP: int = 3
const OUTING_QUIET_MIN_SEC: float = 210.0
const OUTING_QUIET_MAX_SEC: float = 420.0
const MAX_OPTIONAL_OUTINGS_PER_HOUR: int = 6
const CAMERA_GLANCE_WATCH_SEC: float = 2.8
const CAMERA_GLANCE_CD_MIN_SEC: float = 110.0
const CAMERA_GLANCE_CD_MAX_SEC: float = 150.0
const CAMERA_GLANCE_GLOBAL_CD_SEC: float = 45.0
const STATION_PROXIMITY_MAX_M: float = 3.5
const CONTROLLED_INVITE_GLOBAL_COOLDOWN_SEC: float = 3600.0
const LATERAL_MIN_DX_M: float = 1.15
const PEER_SOCIAL_RADIUS_M: float = 3.2
const PEER_SOCIAL_COOLDOWN_SEC: float = 120.0
const SHARE_FOOD_COOLDOWN_SEC: float = 240.0
const HOME_VISIT_COOLDOWN_SEC: float = 480.0
const VENUE_VISIT_COOLDOWN_SEC: float = 360.0
const MANAGER_TEND_COOLDOWN_SEC: float = 120.0
const MANAGER_TEND_RESTOCK_MIN_SEC: float = 65.0
const MANAGER_TEND_RESTOCK_MAX_SEC: float = 105.0
const MANAGER_TEND_PATROL_MIN_SEC: float = 240.0
const MANAGER_TEND_PATROL_MAX_SEC: float = 360.0
const DOOR_APPROACH_MAX_DIST_M: float = 2.35
const STALL_TEND_MAX_DIST_M: float = 3.2
const SHARE_BUBBLE_GUARD_SEC: float = 5.0
const SLEEP_WALK_RETRY_CD_SEC: float = 35.0
const MEAL_SEEK_COOLDOWN_SEC: float = 75.0
const STALL_BROWSE_COOLDOWN_SEC: float = 390.0
const FISH_HOBBY_COOLDOWN_SEC: float = 420.0
const FISH_HOBBY_MAX_WAIT_SEC: float = 22.0
const HOMEBODY_STAY_COOLDOWN_SEC: float = 450.0

const RAIN_SHOES: Array[String] = ["shoes_rain", "shoes_boots", "shoes_mid_boots"]
const RAIN_TOPS: Array[String] = ["top_trench", "coat_post", "coat_clover", "coat_marina", "top_poncho", "hoodie_casual"]
const RAIN_HATS: Array[String] = ["hat_bucket", "beret_clover", "cap_casual"]

const SNOW_TOPS: Array[String] = ["top_scarf_knit", "hoodie_casual", "coat_check", "coat_school", "top_poncho"]
const SNOW_SHOES: Array[String] = ["shoes_snow_boots", "shoes_mid_boots", "shoes_boots"]
const SNOW_HATS: Array[String] = ["hat_beanie", "beret_clover"]

const COOK_TOPS: Array[String] = ["top_apron_shirt", "vest_shirt", "dress_overalls", "tee_stripe"]
const GARDEN_TOPS: Array[String] = ["dress_overalls", "top_apron_shirt", "tee_stripe", "top_long_tee"]
const GARDEN_HATS: Array[String] = ["hat_straw", "hat_bucket", "beret_clover"]
const SUNNY_TOPS: Array[String] = ["tee_stripe", "top_sailor", "top_puff_blouse", "top_long_tee", "vest_shirt", "dress_sundress", "top_cropped_jacket", "base_daily"]
const SUNNY_BOTTOMS: Array[String] = ["skirt_pleated", "pants_short", "pants_long", "skirt_midi", "pants_wide", "pants_cargo"]
const SUNNY_SHOES: Array[String] = ["shoes_canvas", "shoes_sandals", "shoes_boots", "shoes_maryjane"]

const PUBLIC_YIELD_IDS: Array[String] = [
	"wood_normal", "wood_soft", "wood_hard", "tree_branch",
	"stone", "clay", "iron_nugget", "bamboo_piece", "young_spring_bamboo",
]

const PEER_EMOTES: Array[String] = ["happy", "music", "heart", "coffee"]

# Pure-runtime state (never serialized)
var _outfit_cd: Dictionary = {} # cid -> remaining_sec
var _last_outfit_sig: Dictionary = {} # cid -> "day|weather"
var _shop_day_count: Dictionary = {} # "day|cid" -> count
var _decor_day_done: Dictionary = {} # "day|cid" -> true
var _deposit_cd: Dictionary = {} # cid -> remaining_sec
var _duty_cd: Dictionary = {} # cid -> remaining_sec
var _duty_rr_idx: Dictionary = {} # cid -> int
var _reservations: IsleReservationsScript = IsleReservationsScript.new()
var _life_picker: IsleLifePickerScript = IsleLifePickerScript.new()
var _activity_slots: Dictionary = {} # cid -> IsleActivitySlotScript
var _social_cd: Dictionary = {} # pair_key -> remaining_sec
var _share_cd: Dictionary = {} # pair_key -> remaining_sec
var _bubble_guard_cd: Dictionary = {} # cid -> remaining_sec
var _visit_cd: Dictionary = {} # cid -> remaining_sec
var _venue_visit_cd: Dictionary = {} # cid -> remaining_sec
var _manager_tend_cd: Dictionary = {} # cid -> remaining_sec
var _active_neighbor_visits: Dictionary = {} # cid -> {"home_id": String, "until_s": float}
var _sleep_walk_cd: Dictionary = {} # cid -> remaining_sec
var _auto_home_sleep_cids: Dictionary = {} # cid -> {"home_id": String, "mode": String, "wake_exit_at": float}
var _sleep_dream_cd: Dictionary = {} # cid -> remaining_sec
var _meal_seek_cd: Dictionary = {} # cid -> remaining_sec
var _stall_browse_cd: Dictionary = {} # cid -> remaining_sec
var _fish_hobby_cd: Dictionary = {} # cid -> remaining_sec
var _active_hobby_fishers: Dictionary = {} # cid -> {"started_s": float, "restore_slot": int, "water": Vector2i, "shadow_uid": String, "borrowed_rod": bool}
var _homebody_cd: Dictionary = {} # cid -> remaining_sec
var _indoor_vignette_state: Dictionary = {} # cid -> {"cd": float, "kind": String, "uid": String, "item_id": String, "last_kind": String, "focus": Vector3}
var _vignette_pick_seq: int = 0
var _next_outing_s: Dictionary = {} # cid -> sim_clock_s quiet breathing window between optional outings
var _outing_hour_stamps: Dictionary = {} # cid -> Array[float] rolling 3600s timestamps for optional outings
var _recent_outing_kinds: Dictionary = {} # cid -> Array[String] (last 2 optional outing kinds for variety decay)
var _cam_glance_watch_s: Dictionary = {} # cid -> continuous close-camera watch seconds
var _cam_glance_cd: Dictionary = {} # cid -> per-resident minute-scale cooldown
var _cam_glance_global_cd: float = 0.0
var _controlled_invite_cd: float = 0.0
var _sim_clock_s: float = 0.0
var _sweep_accum_s: float = 0.0


func reset_runtime() -> void:
	_outfit_cd.clear()
	_last_outfit_sig.clear()
	_shop_day_count.clear()
	_decor_day_done.clear()
	_deposit_cd.clear()
	_duty_cd.clear()
	_duty_rr_idx.clear()
	if _reservations != null:
		_reservations.clear_prefix(IsleReservationsScript.PREFIX_DUTY)
		_reservations.clear_prefix(IsleReservationsScript.PREFIX_FISH_SHADOW)
	_activity_slots.clear()
	if _life_picker != null:
		_life_picker.reset()
	_social_cd.clear()
	_share_cd.clear()
	_bubble_guard_cd.clear()
	_visit_cd.clear()
	_venue_visit_cd.clear()
	_manager_tend_cd.clear()
	_active_neighbor_visits.clear()
	_sleep_walk_cd.clear()
	_auto_home_sleep_cids.clear()
	_sleep_dream_cd.clear()
	_meal_seek_cd.clear()
	_stall_browse_cd.clear()
	_fish_hobby_cd.clear()
	_active_hobby_fishers.clear()
	_homebody_cd.clear()
	_indoor_vignette_state.clear()
	_vignette_pick_seq = 0
	_next_outing_s.clear()
	_outing_hour_stamps.clear()
	_recent_outing_kinds.clear()
	_cam_glance_watch_s.clear()
	_cam_glance_cd.clear()
	_cam_glance_global_cd = 0.0
	_controlled_invite_cd = 0.0
	_sim_clock_s = 0.0
	_sweep_accum_s = 0.0


# =============================================================================
# Public Duty Query & Runtime Target Claim Coordination (Phase 3C)
# =============================================================================
static func has_duty(k: Node, cid: String, duty: String) -> bool:
	if k == null or k.get("residents") == null:
		return false
	var st: IsleResidentState = k.residents.get_resident(cid.strip_edges().to_lower())
	if st == null:
		return false
	return st.duties.has(duty)


static func list_residents_with_duty(k: Node, duty: String) -> Array[String]:
	var out: Array[String] = []
	if k == null or k.get("residents") == null:
		return out
	for cid in k.residents.list_resident_ids():
		if has_duty(k, cid, duty):
			out.append(cid)
	return out


func bind_reservations(res_hub: IsleReservationsScript) -> void:
	if res_hub != null:
		_reservations = res_hub


func bind_life_picker(picker: IsleLifePickerScript) -> void:
	if picker != null:
		_life_picker = picker


func get_activity_slot(cid: String) -> IsleActivitySlotScript:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		return null
	if not _activity_slots.has(key):
		_activity_slots[key] = IsleActivitySlotScript.new(key)
	return _activity_slots[key] as IsleActivitySlotScript


func finish_activity_slot(k: Node, cid: String, reason: String = "done") -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if key.is_empty() or not _activity_slots.has(key):
		return {"ok": true, "was_active": false, "kind": "", "reason": reason, "released": 0}
	var slot: IsleActivitySlotScript = _activity_slots[key] as IsleActivitySlotScript
	return slot.finish(k, _reservations, reason)


func begin_activity_slot(
	k: Node,
	cid: String,
	p_kind: String,
	p_gen: int,
	p_reservations: Array = [],
	p_prop_id: String = "",
	p_prop_scope: String = "",
	p_min_hold_s: float = 0.0,
	p_meta: Dictionary = {}
) -> bool:
	var key := cid.strip_edges().to_lower()
	var slot := get_activity_slot(key)
	if slot == null:
		return false
	if slot.is_active():
		slot.finish(k, _reservations, "replaced")
	return slot.begin(p_kind, p_gen, _sim_clock_s, p_reservations, p_prop_id, p_prop_scope, p_min_hold_s, p_meta)


static func _res_key_for_duty(target_key: String) -> String:
	var key := target_key.strip_edges()
	if key.is_empty():
		return ""
	if key.begins_with(IsleReservationsScript.PREFIX_FISH_SHADOW):
		return key
	return IsleReservationsScript.PREFIX_DUTY + key


func claim_duty_target(target_key: String, cid: String, ttl_ms: int = DUTY_CLAIM_DEFAULT_TTL_MS, now_ms: int = -1) -> bool:
	var rkey := _res_key_for_duty(target_key)
	if rkey.is_empty() or _reservations == null:
		return false
	return _reservations.claim(rkey, cid, maxi(1000, ttl_ms), now_ms) > 0


func get_duty_claim_token(target_key: String, cid: String = "", now_ms: int = -1) -> int:
	var rkey := _res_key_for_duty(target_key)
	if rkey.is_empty() or _reservations == null:
		return 0
	return _reservations.get_token(rkey, cid, now_ms)


func owns_duty_claim(target_key: String, cid: String, expected_token: int = -1, now_ms: int = -1) -> bool:
	var rkey := _res_key_for_duty(target_key)
	if rkey.is_empty() or _reservations == null:
		return false
	return _reservations.owns(rkey, cid, maxi(0, expected_token), now_ms)


func release_duty_target(target_key: String, cid: String = "", expected_token: int = -1) -> void:
	var rkey := _res_key_for_duty(target_key)
	if rkey.is_empty() or _reservations == null:
		return
	_reservations.release(rkey, cid, maxi(0, expected_token))


func release_all_claims_for(cid: String) -> void:
	if _reservations == null:
		return
	_reservations.release_owner(cid, IsleReservationsScript.PREFIX_DUTY)
	_reservations.release_owner(cid, IsleReservationsScript.PREFIX_FISH_SHADOW)


func get_duty_target_owner(target_key: String, now_ms: int = -1) -> String:
	var rkey := _res_key_for_duty(target_key)
	if rkey.is_empty() or _reservations == null:
		return ""
	return _reservations.get_owner(rkey, now_ms)


func is_target_claimed_by_other(target_key: String, self_cid: String, now_ms: int = -1) -> bool:
	var owner := get_duty_target_owner(target_key, now_ms)
	if owner.is_empty():
		return false
	return owner != self_cid.strip_edges().to_lower()


func can_invite_controlled_resident() -> bool:
	return _controlled_invite_cd <= 0.0


func record_controlled_resident_invite() -> void:
	_controlled_invite_cd = CONTROLLED_INVITE_GLOBAL_COOLDOWN_SEC


func get_controlled_invite_cooldown() -> float:
	return _controlled_invite_cd


# =============================================================================
# Eligibility Helpers
# =============================================================================
func _world_writable(k: Node) -> bool:
	if k == null or k.get("session") == null or k.get("tile_map") == null or k.get("onboarding") == null:
		return false
	if k.onboarding.phase != "active":
		return false
	if k.session.read_only or k.session.commit_unknown_locked or k.tile_map.write_fence:
		return false
	if k.has_method("is_away_from_main_island") and bool(k.call("is_away_from_main_island")):
		return false
	return true


static func _is_hosting_home(k: Node) -> bool:
	return k != null and k.get("session") != null and bool(k.session.hosting_home)


static func _is_partner_on_cabin_duty(k: Node, cid: String) -> bool:
	if cid != "starter_uchi" or k == null or k.get("villagers") == null or not bool(k.villagers.get("manager_only")):
		return false
	if k.get("autonomy") == null or k.get("clock") == null:
		return false
	var hr := int((k.clock.get_datetime() as Dictionary).get("hour", 10))
	return bool(k.autonomy.is_partner_cabin_hours(hr, k.villagers))


func _can_take_optional_outing(cid: String) -> bool:
	if _sim_clock_s < float(_next_outing_s.get(cid, 0.0)):
		return false
	var raw_stamps: Array = _outing_hour_stamps.get(cid, []) as Array
	if raw_stamps.is_empty():
		return true
	var fresh: Array = []
	for ts_v in raw_stamps:
		var ts := float(ts_v)
		if _sim_clock_s - ts < 3600.0 and ts <= _sim_clock_s:
			fresh.append(ts)
	_outing_hour_stamps[cid] = fresh
	return fresh.size() < MAX_OPTIONAL_OUTINGS_PER_HOUR


func _mark_outing_quiet(k: Node, cid: String, st: IsleResidentState, kind: String = "") -> void:
	var day_key: int = k.clock.get_current_day_key() if (k != null and k.get("clock") != null) else 0
	var seed_v: int = int(k.session.world_seed) if (k != null and k.get("session") != null) else 101
	var rng_q := Rng.for_stream(seed_v, "outing_q_%s" % cid, day_key * 1000 + int(_sim_clock_s))
	var gap := rng_q.randf_range(OUTING_QUIET_MIN_SEC, OUTING_QUIET_MAX_SEC) * Quirks.idle_pause_scale(st)
	_next_outing_s[cid] = _sim_clock_s + clampf(gap, 150.0, 540.0)
	var stamps: Array = (_outing_hour_stamps.get(cid, []) as Array).duplicate()
	var fresh: Array = []
	for ts_v in stamps:
		var ts := float(ts_v)
		if _sim_clock_s - ts < 3600.0 and ts <= _sim_clock_s:
			fresh.append(ts)
	fresh.append(_sim_clock_s)
	_outing_hour_stamps[cid] = fresh
	if not kind.is_empty():
		var hist: Array = (_recent_outing_kinds.get(cid, []) as Array).duplicate()
		hist.append(kind)
		while hist.size() > 2:
			hist.remove_at(0)
		_recent_outing_kinds[cid] = hist


func _is_resident_awake(k: Node, cid: String) -> bool:
	var key := cid.strip_edges().to_lower()
	if key == "clover":
		return k.villagers != null and k.villagers.life != null and k.villagers.life.mode == "awake"
	var bd: Variant = k.get_resident_body(key)
	if bd == null or String(bd.mode) != "awake":
		return false
	if k.autonomy != null and k.autonomy.is_partner_sleeping_in_cabin(key):
		return false
	return true


func _is_resident_autonomy_free(k: Node, cid: String, require_well_rested: bool = true) -> bool:
	if not _world_writable(k):
		return false
	var key := cid.strip_edges().to_lower()
	if not k.is_playable_resident(key):
		return false
	if k.autonomy == null or k.autonomy.get_owner(key) != "autonomy":
		return false
	if k.has_method("is_resident_ai_online_fast") and bool(k.call("is_resident_ai_online_fast", key)):
		return false
	if k.has_method("resident_helper_cid") and String(k.call("resident_helper_cid")) == key:
		return false
	if not _is_resident_awake(k, key):
		return false
	if k.is_resident_swimming(key):
		return false
	if k.fishing != null and k.fishing.is_resident_casting(key):
		return false
	if k.player_controller != null:
		if k.player_controller.has_resident_pending_action(key):
			return false
		var mv_f: Variant = k.player_controller.get_mover(key)
		if mv_f != null and bool(mv_f.has_active_execution()) and String(mv_f.source) != "autonomy":
			return false
	if key == "clover":
		if k.hero_life != null and (not k.hero_life.plan.is_empty() or k.hero_life.walking or not k.hero_life.activity.is_empty() or k.hero_life.angling):
			return false
		if k.hero_life != null and k.hero_life.blocked(k):
			return false
	if require_well_rested:
		var bd: Variant = k.villagers.life if key == "clover" else k.get_resident_body(key)
		if bd != null and (float(bd.fullness) <= Life.HUNGRY or float(bd.energy) <= Life.TIRED):
			return false
	return true


func _decrement_dict_cds(d: Dictionary, delta: float) -> void:
	var dead: Array = []
	for k_v in d.keys():
		var rem := float(d[k_v]) - delta
		if rem <= 0.0:
			dead.append(k_v)
		else:
			d[k_v] = rem
	for dk in dead:
		d.erase(dk)


static func _pair_key(a: String, b: String) -> String:
	return ("%s|%s" % [a, b]) if a < b else ("%s|%s" % [b, a])


# =============================================================================
# Main Tick (called from IsleKernel._process)
# =============================================================================
func tick(k: Node, delta: float) -> void:
	if delta <= 0.0 or not _world_writable(k):
		return
	_sim_clock_s += delta
	if _life_picker != null:
		_life_picker.decay(delta)
	_controlled_invite_cd = maxf(0.0, _controlled_invite_cd - delta)
	_cam_glance_global_cd = maxf(0.0, _cam_glance_global_cd - delta)
	_decrement_dict_cds(_cam_glance_cd, delta)
	_decrement_dict_cds(_outfit_cd, delta)
	_decrement_dict_cds(_deposit_cd, delta)
	_decrement_dict_cds(_duty_cd, delta)
	_decrement_dict_cds(_social_cd, delta)
	_decrement_dict_cds(_share_cd, delta)
	_decrement_dict_cds(_bubble_guard_cd, delta)
	_decrement_dict_cds(_visit_cd, delta)
	_decrement_dict_cds(_venue_visit_cd, delta)
	_decrement_dict_cds(_manager_tend_cd, delta)
	_decrement_dict_cds(_sleep_walk_cd, delta)
	_decrement_dict_cds(_sleep_dream_cd, delta)
	_decrement_dict_cds(_meal_seek_cd, delta)
	_decrement_dict_cds(_stall_browse_cd, delta)
	_decrement_dict_cds(_fish_hobby_cd, delta)
	_decrement_dict_cds(_homebody_cd, delta)

	# Continuous per-frame autonomous micro-loop (real hobby fishing)
	_tick_resident_fishing(k, delta)

	# End timed neighbor home visits gracefully
	for vc_v in _active_neighbor_visits.keys():
		var vc := String(vc_v)
		var vrec := _active_neighbor_visits[vc_v] as Dictionary
		if _sim_clock_s >= float(vrec.get("until_s", 0.0)) or not _is_resident_autonomy_free(k, vc, false):
			_active_neighbor_visits.erase(vc_v)
			_indoor_vignette_state.erase(vc)
			if k.indoor_world != null and k.indoor_world.is_in_home(vc, String(vrec.get("home_id", ""))):
				k.indoor_world.clear_indoor_prop_for(k, vc)
				if k.autonomy != null and k.autonomy.get_owner(vc) == "autonomy":
					k.indoor_world.exit_home_for(k, vc, false)

	if k.residents != null and k.clock != null:
		var live_cids: Array[String] = k.residents.list_resident_ids()
		_tick_auto_home_sleep_and_wake(k, live_cids, delta)
		_tick_indoor_resident_life(k, live_cids, delta)
		_tick_subtle_camera_glance(k, live_cids, delta)

	_sweep_accum_s += delta
	if _sweep_accum_s < 1.5:
		return
	_sweep_accum_s = 0.0

	if k.residents == null or k.clock == null:
		return
	var day_key: int = k.clock.get_current_day_key()
	var cids: Array[String] = k.residents.list_resident_ids()
	var hr_sweep: int = int(k.clock.get_datetime().get("hour", 10))
	var hosting_now := _is_hosting_home(k)

	for cid in cids:
		if not _is_resident_autonomy_free(k, cid, false):
			continue
		var st_cur: IsleResidentState = k.residents.get_resident(cid)
		# 0. Non-hero bedtime / fatigue home sleep loop (walks home to own bed!)
		if cid != "clover" and not _sleep_walk_cd.has(cid):
			var sl_r := try_go_home_sleep_or_rest(k, cid, false)
			if bool(sl_r.get("ok", false)):
				continue
		# 0b. Non-hero seated meal arc (hungry residents walk to player diner or own home before emergency in-place fallback)
		if cid != "clover" and not _meal_seek_cd.has(cid):
			var bd_m: Variant = k.get_resident_body(cid)
			var h_thr := Quirks.hungry_seek_threshold(st_cur)
			if bd_m != null and float(bd_m.fullness) <= h_thr:
				var meal_r := try_seated_meal(k, cid, false)
				if bool(meal_r.get("ok", false)):
					continue
		# 1. Phase 2C: Full-pocket shared homestead deposit (runs even when hungry/tired so full pockets never starve recovery!)
		if not _deposit_cd.has(cid):
			var pk_dep: IslePockets = k.get_resident_pockets(cid)
			var dep_thr := Quirks.deposit_free_slots_threshold(st_cur)
			if pk_dep != null and pk_dep.count_free_slots() <= dep_thr:
				var dep_r := try_deposit_public_yield(k, cid, false)
				_deposit_cd[cid] = 45.0 if bool(dep_r.get("ok", false)) else 25.0
		if not _is_resident_autonomy_free(k, cid, true):
			continue
		# 2. Phase 2C: Weather / hobby autonomous outfit change
		if not _outfit_cd.has(cid):
			var w_sig := "%d|%s" % [day_key, _weather_bucket(k)]
			if String(_last_outfit_sig.get(cid, "")) != w_sig:
				var out_r := try_auto_outfit(k, cid, false)
				_last_outfit_sig[cid] = w_sig
				_outfit_cd[cid] = OUTFIT_COOLDOWN_SEC if bool(out_r.get("ok", false)) else 180.0
		# Nighttime restraint: no 2 AM farming, restocking, shopping, or outdoor leisure outings!
		if Quirks.is_night(st_cur, hr_sweep):
			continue
		# 3. Phase 2C: Personal wallet rational shopping (< 1/day, >= price + 2400 buffer, persisted on resident state)
		var shop_k := "%d|%s" % [day_key, cid]
		if not hosting_now and int(_shop_day_count.get(shop_k, 0)) < 1 and (st_cur == null or st_cur.last_auto_shop_day != day_key):
			if hr_sweep >= 9 and hr_sweep <= 19:
				var sr := try_personal_shop(k, cid, false)
				if bool(sr.get("ok", false)):
					_shop_day_count[shop_k] = 1
		# 4. Phase 2C: Low-frequency personal home light decor (persisted on resident state)
		var dec_k := "%d|%s" % [day_key, cid]
		if not hosting_now and not _decor_day_done.has(dec_k) and (st_cur == null or st_cur.last_auto_decor_day != day_key):
			var dr := try_personal_home_decor(k, cid, false)
			if bool(dr.get("ok", false)):
				_decor_day_done[dec_k] = true
		# 5. Phase 3C: Six long-term duties (own tuned cooldowns, NOT throttled by optional leisure quiet gap)
		if not hosting_now and not _duty_cd.has(cid):
			if st_cur != null and not st_cur.duties.is_empty():
				var rng_d := Rng.for_stream(k.session.world_seed, "duty_cd_%s" % cid, day_key * 100 + int(_sim_clock_s))
				_duty_cd[cid] = rng_d.randf_range(DUTY_CHECK_MIN_SEC, DUTY_CHECK_MAX_SEC) * Quirks.duty_cooldown_scale(st_cur)
				if bool(try_run_next_duty(k, cid, false).get("ok", false)):
					continue
		# 5b. Phase 5B: Assigned venue / outdoor stall manager tending & restocking (unified _manager_tend_cd)
		if not hosting_now and not _manager_tend_cd.has(cid) and _is_assigned_commerce_manager(k, cid):
			if bool(_run_duty_commerce(k, cid, false).get("ok", false)):
				continue
		# Slice-of-life quiet breathing window & hourly soft cap for optional leisure outings (5c-5f)
		if not _can_take_optional_outing(cid):
			continue
		# 5c-5f. Lightweight Utility + Joy Variety candidate pool for optional leisure outings
		# (prevents fixed waterfall order from starving lower hobbies!)
		var leisure_cands: Array[Dictionary] = []
		var recent_o: Array = _recent_outing_kinds.get(cid, []) as Array
		var rng_l := Rng.for_stream(k.session.world_seed, "leisure_%s" % cid, day_key * 1000 + int(_sim_clock_s))
		var indoors_now: bool = k._is_resident_indoors(cid)
		if cid != "clover" and not indoors_now and not _fish_hobby_cd.has(cid):
			if st_cur != null and (st_cur.hobbies.has("钓鱼") or Quirks.has_habit_for_hour(st_cur, hr_sweep, "fish")):
				var sc_f := (6.0 if Quirks.has_habit_for_hour(st_cur, hr_sweep, "fish") else 4.5) * (0.40 if recent_o.has("fish") else 1.0)
				if _life_picker != null:
					sc_f *= _life_picker.fatigue_multiplier(cid, "outing_fish")
				leisure_cands.append({"kind": "fish", "score": sc_f + rng_l.randf_range(0.0, 1.8)})
		if not indoors_now and not _venue_visit_cd.has(cid):
			var sc_v := (4.8 if (st_cur != null and Quirks.has_habit_for_hour(st_cur, hr_sweep, "venue_visit")) else 3.2) * (0.40 if recent_o.has("venue") else 1.0)
			if _life_picker != null:
				sc_v *= _life_picker.fatigue_multiplier(cid, "outing_venue")
			leisure_cands.append({"kind": "venue", "score": sc_v + rng_l.randf_range(0.0, 1.8)})
		if cid != "clover" and not hosting_now and not indoors_now and not _stall_browse_cd.has(cid):
			var sc_s := (4.5 if (st_cur != null and (st_cur.hobbies.has("购物") or st_cur.hobbies.has("美食") or Quirks.has_habit_for_hour(st_cur, hr_sweep, "shop"))) else 2.8) * (0.40 if recent_o.has("stall") else 1.0)
			if _life_picker != null:
				sc_s *= _life_picker.fatigue_multiplier(cid, "outing_stall")
			leisure_cands.append({"kind": "stall", "score": sc_s + rng_l.randf_range(0.0, 1.8)})
		if cid != "clover" and not indoors_now and not _homebody_cd.has(cid):
			if st_cur != null and (Quirks.prefers_home_stay(st_cur) or k.is_currently_raining()):
				var sc_h := (4.6 if Quirks.prefers_home_stay(st_cur) else 3.4) * (0.40 if recent_o.has("homebody") else 1.0)
				if _life_picker != null:
					sc_h *= _life_picker.fatigue_multiplier(cid, "outing_homebody")
				leisure_cands.append({"kind": "homebody", "score": sc_h + rng_l.randf_range(0.0, 1.8)})
		var rem_lc: Array[Dictionary] = leisure_cands.duplicate()
		while not rem_lc.is_empty():
			var lc := IsleLifePickerScript.pick_top_k(rem_lc, rng_l, "score", 3)
			rem_lc.erase(lc)
			var lkind := String(lc["kind"])
			var l_ok := false
			if lkind == "fish":
				l_ok = bool(try_hobby_fishing(k, cid, false).get("ok", false))
				if not l_ok:
					_fish_hobby_cd[cid] = 60.0
			elif lkind == "venue":
				_venue_visit_cd[cid] = VENUE_VISIT_COOLDOWN_SEC
				l_ok = bool(try_visit_matching_venue(k, cid, false).get("ok", false))
			elif lkind == "stall":
				_stall_browse_cd[cid] = STALL_BROWSE_COOLDOWN_SEC
				l_ok = bool(try_browse_player_stall(k, cid, false).get("ok", false))
			elif lkind == "homebody":
				_homebody_cd[cid] = HOMEBODY_STAY_COOLDOWN_SEC
				l_ok = bool(try_homebody_stay(k, cid, false).get("ok", false))
			if l_ok:
				if _life_picker != null:
					_life_picker.record_activity(cid, "outing_" + lkind, 0.35)
				_mark_outing_quiet(k, cid, st_cur, lkind)
				break

	# 6. Phase 3D: All-resident autonomous socialization (outdoor encounters, co-sit, food sharing, neighbor visits)
	_tick_peer_socialization(k, cids)


# =============================================================================
# Phase 2C-1: Autonomous Weather & Hobby Outfit Change (Strict Lock Enforcement)
# =============================================================================
func _weather_bucket(k: Node) -> String:
	var w_id := String(k.call("_resolve_live_weather_id")) if k.has_method("_resolve_live_weather_id") else ""
	var season := String(k.clock.get_season_id()) if k.get("clock") != null else "spring"
	if (k.has_method("is_currently_raining_liquid") and bool(k.call("is_currently_raining_liquid"))) or w_id.find("rain") >= 0 or w_id.find("storm") >= 0 or w_id.find("drizzle") >= 0:
		return "rain"
	if season == "winter" or w_id.find("snow") >= 0:
		return "snow"
	return "clear"


func _pick_owned_garment(cl: Closet, preferred: Array[String], cur_gid: String, slot: String, rng: Rng.StreamHandle, allow_fallback_any: bool = false) -> Dictionary:
	var cands: Array[String] = []
	for gid in preferred:
		if gid in Closet.WETSUIT_IDS:
			continue
		if Closet.slot_for_garment(gid) != slot:
			continue
		if cl.owns_any_variant(gid) and not cands.has(gid):
			cands.append(gid)
	if allow_fallback_any and cands.is_empty():
		var own_keys: Array = cl.owned.keys()
		own_keys.sort()
		for ok in own_keys:
			var gid := String(ok)
			if gid in Closet.WETSUIT_IDS:
				continue
			if Closet.slot_for_garment(gid) == slot and cl.owns_any_variant(gid):
				cands.append(gid)
	if cands.is_empty():
		return {}
	# Prefer a candidate that matches context (and differs from current when rotating sunny styles)
	var chosen_gid := cands[0]
	if cands.size() > 1 and chosen_gid == cur_gid and allow_fallback_any:
		chosen_gid = cands[rng.randi_range(0, cands.size() - 1)]
	var dyes: Array = cl.owned.get(chosen_gid, [0]) as Array
	if dyes.is_empty():
		return {}
	var chosen_dye := int(dyes[rng.randi_range(0, dyes.size() - 1)])
	return {"gid": chosen_gid, "dye": chosen_dye}


func try_auto_outfit(k: Node, cid: String, force: bool = false) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _world_writable(k):
		return {"ok": false, "reason": "world_unavailable"}
	if not force and not _is_resident_autonomy_free(k, key, false):
		return {"ok": false, "reason": "not_free"}
	if force:
		if not k.is_playable_resident(key) or k.autonomy == null or k.autonomy.get_owner(key) != "autonomy":
			return {"ok": false, "reason": "not_autonomy"}
		if not _is_resident_awake(k, key) or k.is_resident_swimming(key):
			return {"ok": false, "reason": "busy"}
	if not force and float(_outfit_cd.get(key, 0.0)) > 0.0:
		return {"ok": false, "reason": "cooldown"}
	var st: IsleResidentState = k.residents.get_resident(key)
	var cl: Closet = k.get_resident_closet(key)
	if st == null or cl == null:
		return {"ok": false, "reason": "missing_closet"}
	if cl.outfit_locked:
		return {"ok": false, "reason": "outfit_locked"}
	if cl.is_wearing_wetsuit():
		return {"ok": false, "reason": "wetsuit_active"}

	var weather := _weather_bucket(k)
	var day_key: int = k.clock.get_current_day_key() if k.get("clock") != null else 0
	var rng := Rng.for_stream(k.session.world_seed, "auto_outfit_%s_%s" % [key, weather], day_key)
	var hobbies: Array = st.hobbies
	var traits: Array = st.traits
	var is_fashion := hobbies.has("穿搭") or traits.has("爱美")

	var desired_slots: Dictionary = {} # slot -> {"gid": String, "dye": int}
	var cur_outfit := String(cl.equipped.get("outfit", "base_daily"))
	var cur_bottom := String(cl.equipped.get("bottom", ""))
	var cur_shoes := String(cl.equipped.get("shoes", "shoes_boots"))
	var cur_hat := String(cl.equipped.get("hat", ""))
	var outfit_locked_slot := cl.is_slot_locked_for_autonomy("outfit")
	var bottom_locked_slot := cl.is_slot_locked_for_autonomy("bottom")
	var shoes_locked_slot := cl.is_slot_locked_for_autonomy("shoes")
	var hat_locked_slot := cl.is_slot_locked_for_autonomy("hat")

	if weather == "rain":
		if not shoes_locked_slot:
			var sp := _pick_owned_garment(cl, RAIN_SHOES, cur_shoes, "shoes", rng, false)
			if not sp.is_empty():
				desired_slots["shoes"] = sp
		if not outfit_locked_slot:
			var tp := _pick_owned_garment(cl, RAIN_TOPS, cur_outfit, "outfit", rng, false)
			if not tp.is_empty():
				var t_gid := String(tp["gid"])
				if not (Closet.is_full_dress(t_gid) and bottom_locked_slot) and not (Closet.is_full_dress(cur_outfit) and not Closet.is_full_dress(t_gid) and bottom_locked_slot):
					desired_slots["outfit"] = tp
		if not hat_locked_slot:
			var hp := _pick_owned_garment(cl, RAIN_HATS, cur_hat, "hat", rng, false)
			if not hp.is_empty():
				desired_slots["hat"] = hp
	elif weather == "snow":
		if not outfit_locked_slot:
			var tp_s := _pick_owned_garment(cl, SNOW_TOPS, cur_outfit, "outfit", rng, false)
			if not tp_s.is_empty():
				var ts_gid := String(tp_s["gid"])
				if not (Closet.is_full_dress(ts_gid) and bottom_locked_slot) and not (Closet.is_full_dress(cur_outfit) and not Closet.is_full_dress(ts_gid) and bottom_locked_slot):
					desired_slots["outfit"] = tp_s
		if not shoes_locked_slot:
			var sp_s := _pick_owned_garment(cl, SNOW_SHOES, cur_shoes, "shoes", rng, false)
			if not sp_s.is_empty():
				desired_slots["shoes"] = sp_s
		if not hat_locked_slot:
			var hp_s := _pick_owned_garment(cl, SNOW_HATS, cur_hat, "hat", rng, false)
			if not hp_s.is_empty():
				desired_slots["hat"] = hp_s
	else:
		# Clear weather / hobby-driven outfit rotation
		var top_pool: Array[String] = SUNNY_TOPS
		var hat_pool: Array[String] = []
		if hobbies.has("烹饪"):
			top_pool = COOK_TOPS
		elif hobbies.has("园艺") or hobbies.has("种植"):
			top_pool = GARDEN_TOPS
			hat_pool = GARDEN_HATS
		if not outfit_locked_slot:
			var filtered_tops: Array[String] = []
			for tg in top_pool:
				if bottom_locked_slot and Closet.is_full_dress(tg):
					continue
				if bottom_locked_slot and Closet.is_full_dress(cur_outfit) and not Closet.is_full_dress(tg):
					continue
				filtered_tops.append(tg)
			var tp_c := _pick_owned_garment(cl, filtered_tops, cur_outfit, "outfit", rng, is_fashion)
			if not tp_c.is_empty():
				var tc_gid := String(tp_c["gid"])
				if not (Closet.is_full_dress(tc_gid) and bottom_locked_slot):
					desired_slots["outfit"] = tp_c
		var next_outfit := String((desired_slots.get("outfit", {}) as Dictionary).get("gid", cur_outfit))
		if not bottom_locked_slot and not Closet.is_full_dress(next_outfit):
			if not (Closet.is_full_dress(cur_outfit) and outfit_locked_slot):
				var bp_c := _pick_owned_garment(cl, SUNNY_BOTTOMS, cur_bottom, "bottom", rng, is_fashion)
				if not bp_c.is_empty():
					desired_slots["bottom"] = bp_c
		if not shoes_locked_slot:
			var sp_c := _pick_owned_garment(cl, SUNNY_SHOES, cur_shoes, "shoes", rng, is_fashion)
			if not sp_c.is_empty():
				desired_slots["shoes"] = sp_c
		if not hat_locked_slot and (not hat_pool.is_empty() or is_fashion):
			var hp_c := _pick_owned_garment(cl, hat_pool if not hat_pool.is_empty() else GARDEN_HATS, cur_hat, "hat", rng, is_fashion)
			if not hp_c.is_empty():
				desired_slots["hat"] = hp_c

	# Filter to actual changes and double-verify lock invariants
	var actual_changes: Array[Dictionary] = []
	for sl_v in desired_slots.keys():
		var sl := String(sl_v)
		if cl.is_slot_locked_for_autonomy(sl):
			continue
		var spec := desired_slots[sl_v] as Dictionary
		var gid := String(spec.get("gid", ""))
		var dv := int(spec.get("dye", 0))
		if not cl.owns(gid, dv):
			continue
		if sl == "outfit" and Closet.is_full_dress(gid) and cl.is_slot_locked_for_autonomy("bottom"):
			continue
		if sl == "bottom" and Closet.is_full_dress(String(cl.equipped.get("outfit", ""))) and cl.is_slot_locked_for_autonomy("outfit"):
			continue
		if String(cl.equipped.get(sl, "")) == gid and int(cl.equipped_variant.get(sl, 0)) == dv:
			continue
		actual_changes.append({"slot": sl, "gid": gid, "dye": dv})

	if actual_changes.is_empty():
		return {"ok": false, "reason": "no_eligible_change"}

	var res: Dictionary = k.session.commit_op(key, "auto_outfit", func() -> Dictionary:
		if cl.outfit_locked:
			return {"ok": false, "reason": "outfit_locked"}
		if not cl.bootstrapped:
			cl.ensure_equipped_owned()
		var applied: Array[Dictionary] = []
		for ch in actual_changes:
			var sl := String(ch["slot"])
			var gid := String(ch["gid"])
			var dv := int(ch["dye"])
			if cl.is_slot_locked_for_autonomy(sl):
				continue
			if sl == "outfit" and Closet.is_full_dress(gid) and cl.is_slot_locked_for_autonomy("bottom"):
				continue
			var eq_r: Dictionary
			if sl == "outfit" and cl.is_slot_locked_for_autonomy("bottom"):
				eq_r = cl.equip_garment(sl, gid, dv)
			else:
				eq_r = cl.equip_garment_smart(sl, gid, dv)
			if bool(eq_r.get("ok", false)):
				applied.append(ch)
		if applied.is_empty():
			return {"ok": false, "reason": "nothing_equipped"}
		return {"ok": true, "cid": key, "changes": applied, "weather": weather}
	, "", {}, false, PackedStringArray(["residents"]))

	if bool(res.get("ok", false)):
		_outfit_cd[key] = OUTFIT_COOLDOWN_SEC
		if k.has_method("refresh_resident_closet_appearance"):
			k.call("refresh_resident_closet_appearance", key)
		if k.get("ui_root") != null and k.ui_root.get("hud") != null and k.ui_root.hud.has_method("refresh_resident_rail"):
			# The rail already tracks each closet. Keep everyone else's cached portrait.
			k.ui_root.hud.refresh_resident_rail(false)
	return res


# =============================================================================
# Phase 2C-2: Personal Wallet Rational Shopping (Own Wallet + 2400 G Buffer)
# =============================================================================
func _resident_lacks_basic_supplies(k: Node, cid: String) -> bool:
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk == null or k.db == null:
		return false
	for sd in pk.slots:
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if iid.begins_with("start_") or iid.begins_with("seed_") or k.db.get_item_category(iid) in ["crop", "fruit"]:
			return false
	var homes := HomesteadStorage.collect_player_homes(k.homes, k.home)
	for h_v in homes:
		if h_v != null and h_v.get("fridge_items") is Array:
			for ft in (h_v.get("fridge_items") as Array):
				if ft is Dictionary and not (ft as Dictionary).is_empty():
					var fiid := String((ft as Dictionary).get("id", ""))
					if k.db.get_item_category(fiid) in ["crop", "fruit"]:
						return false
	return true


func try_personal_shop(k: Node, cid: String, force: bool = false) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _world_writable(k) or k.villagers == null or k.villagers.cabin == null or k.db == null:
		return {"ok": false, "reason": "world_unavailable"}
	if not force and not _is_resident_autonomy_free(k, key, true):
		return {"ok": false, "reason": "not_free"}
	if force and (not k.is_playable_resident(key) or k.autonomy == null or k.autonomy.get_owner(key) != "autonomy" or not _is_resident_awake(k, key)):
		return {"ok": false, "reason": "not_autonomy"}
	var day_key: int = k.clock.get_current_day_key() if k.get("clock") != null else 0
	var shop_k := "%d|%s" % [day_key, key]
	var st: IsleResidentState = k.residents.get_resident(key)
	var wl: IsleWallet = k.get_resident_wallet(key)
	var pk: IslePockets = k.get_resident_pockets(key)
	var cl: Closet = k.get_resident_closet(key)
	if st == null or wl == null or pk == null or cl == null:
		return {"ok": false, "reason": "missing_resident"}
	if int(_shop_day_count.get(shop_k, 0)) >= 1 or st.last_auto_shop_day == day_key:
		return {"ok": false, "reason": "daily_limit_reached"}
	var hobbies: Array = st.hobbies
	var likes_fashion := hobbies.has("穿搭") or hobbies.has("购物")
	var likes_garden := hobbies.has("园艺") or hobbies.has("种植") or hobbies.has("烹饪")
	var needs_basic := _resident_lacks_basic_supplies(k, key)
	if not likes_fashion and not likes_garden and not needs_basic:
		return {"ok": false, "reason": "no_shopping_interest"}

	var shop: Cabin = k.villagers.cabin
	var avail_bells: int = wl.pocket_bells + wl.abd_bells
	var chosen_id := ""
	var chosen_uid := ""
	var chosen_wearable := false
	var chosen_dye := 0
	var best_price := 1 << 30

	var stock_keys: Array = shop.stock.keys()
	stock_keys.sort()

	# Candidate pass 1: wearable into own closet (for 穿搭/购物)
	if likes_fashion:
		for iid_v in stock_keys:
			var iid := String(iid_v)
			if shop.is_lake and iid == "wetsuit_stripe":
				continue
			if Closet.slot_for_garment(iid).is_empty():
				continue
			var price := int(k.db.get_item(iid).get("buy_price", 0))
			if price <= 0 or avail_bells < price + PERSONAL_SHOP_BUFFER_BELLS:
				continue
			var legal := Cabin.legal_dyes_for_item(k.db, iid)
			var pick_dye := -1
			for d_i in legal:
				if not cl.owns(iid, d_i):
					pick_dye = d_i
					break
			if pick_dye < 0:
				continue
			if price < best_price:
				best_price = price
				chosen_id = iid
				chosen_uid = String(shop.stock[iid_v])
				chosen_wearable = true
				chosen_dye = pick_dye

	# Candidate pass 2: seeds / starts / fruit into own pockets (for 园艺/种植/烹饪 or basic supply shortage)
	if chosen_id.is_empty() and (likes_garden or needs_basic or hobbies.has("购物")):
		best_price = 1 << 30
		for iid_v in stock_keys:
			var iid := String(iid_v)
			if not Closet.slot_for_garment(iid).is_empty():
				continue
			var cat := String(k.db.get_item_category(iid))
			var is_basic := iid.begins_with("start_") or iid.begins_with("seed_") or cat in ["fruit", "crop", "seed"]
			if not is_basic and not hobbies.has("购物"):
				continue
			var price := int(k.db.get_item(iid).get("buy_price", 0))
			if price <= 0 or avail_bells < price + PERSONAL_SHOP_BUFFER_BELLS:
				continue
			var uid := String(shop.stock[iid_v])
			if not pk.can_add(iid, 1, "", {"stock_id": uid}):
				continue
			if price < best_price:
				best_price = price
				chosen_id = iid
				chosen_uid = uid
				chosen_wearable = false

	if chosen_id.is_empty():
		return {"ok": false, "reason": "no_affordable_stock"}

	var touched := PackedStringArray(["residents", "villagers"])
	if key == "clover":
		touched.append("nook_miles")
	var buy_res: Dictionary = k.session.commit_op(key, "auto_personal_shop", func() -> Dictionary:
		if st.last_auto_shop_day == day_key:
			return {"ok": false, "reason": "daily_limit_reached"}
		var now_avail: int = wl.pocket_bells + wl.abd_bells
		var now_price := int(k.db.get_item(chosen_id).get("buy_price", 0))
		if now_price <= 0 or now_avail < now_price + PERSONAL_SHOP_BUFFER_BELLS:
			return {"ok": false, "reason": "insufficient_buffer"}
		var br_in: Dictionary = (
			shop.buy_wearable_to_closet(k, chosen_id, chosen_uid, chosen_dye, false, false, false, key, cl, wl)
			if chosen_wearable
			else shop.buy(k, chosen_id, chosen_uid, false, false, key, pk, wl)
		)
		if bool(br_in.get("ok", false)):
			st.last_auto_shop_day = day_key
		return br_in
	, "", {}, false, touched)

	if bool(buy_res.get("ok", false)):
		_shop_day_count[shop_k] = int(_shop_day_count.get(shop_k, 0)) + 1
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return buy_res


# =============================================================================
# Phase 2C-3: Deposit Public Gathering/Farming Yields to Shared Homestead Storage
# =============================================================================
func _is_public_yield_item(iid: String, db: Variant) -> bool:
	if iid.is_empty() or db == null:
		return false
	if iid in PUBLIC_YIELD_IDS:
		return true
	var cat := String(db.get_item_category(iid))
	if cat in ["material", "crop", "fruit", "shell"]:
		return true
	return false


func try_deposit_public_yield(k: Node, cid: String, force: bool = false) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _world_writable(k) or k.db == null:
		return {"ok": false, "reason": "world_unavailable"}
	var pk: IslePockets = k.get_resident_pockets(key)
	if pk == null:
		return {"ok": false, "reason": "missing_pockets"}
	if not force and pk.count_free_slots() > DEPOSIT_FREE_SLOTS_THRESHOLD:
		return {"ok": false, "reason": "pockets_not_tight"}
	var homes := HomesteadStorage.collect_player_homes(k.homes, k.home)
	if homes.is_empty():
		return {"ok": false, "reason": "no_shared_home"}

	var cand_slots: Array[int] = []
	for i in range(pk.capacity):
		if i == pk.equipped_slot:
			continue
		var sd := pk.get_slot(i)
		if sd.is_empty() or Life.protected(sd):
			continue
		var md_v: Variant = sd.get("meta", {})
		if md_v is Dictionary:
			var md := md_v as Dictionary
			if bool(md.get("locked", false)) or not String(md.get("personal_owner", "")).is_empty() or not String(md.get("owner_cid", "")).is_empty():
				continue
		var iid := String(sd.get("id", ""))
		if k.db.get_item_category(iid) == "tool" or iid.begins_with("tool_"):
			continue
		if not _is_public_yield_item(iid, k.db):
			continue
		cand_slots.append(i)

	if cand_slots.is_empty():
		return {"ok": false, "reason": "nothing_to_deposit"}

	var res: Dictionary = k.session.commit_op(key, "auto_deposit_shared", func() -> Dictionary:
		var moved_items: Array[Dictionary] = []
		var total_qty := 0
		for si in cand_slots:
			var sd_now := pk.get_slot(si)
			if sd_now.is_empty() or Life.protected(sd_now):
				continue
			var iid_now := String(sd_now.get("id", ""))
			var cat_now := String(k.db.get_item_category(iid_now))
			var dep_r: Dictionary = {"ok": false}
			if cat_now in ["crop", "fruit"] or IsleHome.is_fridge_eligible_item(iid_now, k.db):
				dep_r = HomesteadStorage.deposit_to_shared_fridge(si, pk, homes, k.db, key)
			if not bool(dep_r.get("ok", false)):
				dep_r = HomesteadStorage.deposit_to_shared_storage(si, pk, homes, k.db, key)
			if bool(dep_r.get("ok", false)):
				var mq := maxi(1, int(dep_r.get("qty", 1)))
				total_qty += mq
				moved_items.append({"item_id": String(dep_r.get("item_id", iid_now)), "qty": mq, "home_id": String(dep_r.get("home_id", ""))})
		if moved_items.is_empty():
			return {"ok": false, "reason": "storage_full"}
		k.villagers.life.record(k, "store", "将公共物资归仓 ×%d" % total_qty, {"items": moved_items, "qty": total_qty, "deposited_by": key}, [key])
		return {"ok": true, "deposited_qty": total_qty, "items": moved_items, "deposited_by": key}
	, "", {}, false, PackedStringArray(["residents", "homes", "villagers"]))

	if bool(res.get("ok", false)) and k.get("ui_root") != null:
		k.ui_root.refresh_all_views()
	return res


# =============================================================================
# Phase 2C-4: Low-Frequency Personal Home Light Decoration
# =============================================================================
func try_personal_home_decor(k: Node, cid: String, force: bool = false) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _world_writable(k) or k.db == null:
		return {"ok": false, "reason": "world_unavailable"}
	if _is_hosting_home(k):
		return {"ok": false, "reason": "hosting_home"}
	var st: IsleResidentState = k.residents.get_resident(key)
	var pk: IslePockets = k.get_resident_pockets(key)
	if st == null or pk == null:
		return {"ok": false, "reason": "missing_resident"}
	if not st.hobbies.has("装修") and not st.traits.has("爱美"):
		return {"ok": false, "reason": "no_decor_interest"}
	var day_key: int = k.clock.get_current_day_key() if k.get("clock") != null else 0
	var dec_k := "%d|%s" % [day_key, key]
	if _decor_day_done.has(dec_k) or st.last_auto_decor_day == day_key:
		return {"ok": false, "reason": "already_decorated_today"}
	var hid := st.home_id.strip_edges()
	if hid.is_empty():
		return {"ok": false, "reason": "no_bound_home"}
	var target_h: IsleHome = k.get_home_by_id(hid) if k.has_method("get_home_by_id") else null
	if target_h == null or int(target_h.stage) < 1:
		return {"ok": false, "reason": "home_not_built"}
	if not force and not _is_resident_autonomy_free(k, key, true):
		return {"ok": false, "reason": "not_free"}

	# Pick 1 unlocked small floor furniture item from own pocket
	var pick_slot := -1
	var pick_iid := ""
	for i in range(pk.capacity):
		if i == pk.equipped_slot:
			continue
		var sd := pk.get_slot(i)
		if sd.is_empty() or Life.protected(sd):
			continue
		var iid := String(sd.get("id", ""))
		if k.db.get_item_category(iid) != "furniture":
			continue
		if RoomLayout.get_item_place_layer(iid, k.db) != "floor":
			continue
		var fp := RoomLayout.get_item_footprint(iid, k.db, 0)
		if fp.x > 2 or fp.y > 2:
			continue
		pick_slot = i
		pick_iid = iid
		break
	if pick_slot < 0:
		return {"ok": false, "reason": "no_small_furniture"}

	var res: Dictionary = k.session.commit_op(key, "auto_home_decor", func() -> Dictionary:
		if st.last_auto_decor_day == day_key:
			return {"ok": false, "reason": "already_decorated_today"}
		var cand_coords: Array[Vector2i] = [
			Vector2i(-4, -4), Vector2i(4, -4), Vector2i(-4, 2), Vector2i(4, 2),
			Vector2i(-6, -2), Vector2i(6, -2), Vector2i(0, -4), Vector2i(-2, -4),
			Vector2i(2, -4), Vector2i(-6, 0), Vector2i(6, 0),
		]
		for cc in cand_coords:
			var op_r: Dictionary = target_h.apply_interior_op({
				"kind": "place",
				"room_id": "main",
				"source": "pocket",
				"source_idx": pick_slot,
				"x2": cc.x,
				"z2": cc.y,
				"rot": 0,
			}, pk, k.db, Vector2i(99999, 99999), null, null)
			if bool(op_r.get("ok", false)):
				st.last_auto_decor_day = day_key
				k.villagers.life.record(k, "decorate", "在家里摆上了" + k.db.get_item_name(pick_iid), {"item_id": pick_iid, "home_id": hid, "room_id": "main"}, [key])
				return {"ok": true, "item_id": pick_iid, "home_id": hid, "uid": String(op_r.get("uid", ""))}
		return {"ok": false, "reason": "no_free_floor_cell"}
	, "", {}, false, PackedStringArray(["residents", "homes", "villagers"]))

	if bool(res.get("ok", false)):
		_decor_day_done[dec_k] = true
		if k.indoor_world != null:
			k.indoor_world.invalidate_room_walk(hid, "main")
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return res


# =============================================================================
# Phase 3C: Six Long-Term Duties Coordination (农作/园艺/料理/采集/制作/经营)
# =============================================================================
func try_run_next_duty(k: Node, cid: String, immediate: bool = false, force_duty: String = "") -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _world_writable(k):
		return {"ok": false, "reason": "world_unavailable"}
	if _is_hosting_home(k):
		return {"ok": false, "reason": "hosting_home"}
	if not immediate and not _is_resident_autonomy_free(k, key, true):
		return {"ok": false, "reason": "not_free"}
	if immediate and (not k.is_playable_resident(key) or k.autonomy == null or k.autonomy.get_owner(key) != "autonomy" or not _is_resident_awake(k, key)):
		return {"ok": false, "reason": "not_autonomy"}
	var st: IsleResidentState = k.residents.get_resident(key)
	if st == null or st.duties.is_empty():
		return {"ok": false, "reason": "no_duties"}

	var duties_to_try: Array[String] = []
	if not force_duty.is_empty():
		if not st.duties.has(force_duty):
			return {"ok": false, "reason": "duty_not_assigned"}
		duties_to_try.append(force_duty)
	else:
		var start_i := int(_duty_rr_idx.get(key, 0)) % st.duties.size()
		_duty_rr_idx[key] = start_i + 1
		for off in range(st.duties.size()):
			duties_to_try.append(String(st.duties[(start_i + off) % st.duties.size()]))

	var last_reason := "no_duty_target"
	for dname in duties_to_try:
		var dr: Dictionary = {}
		match dname:
			"农作":
				dr = _run_duty_farming(k, key, immediate)
			"园艺":
				dr = _run_duty_gardening(k, key, immediate)
			"采集":
				dr = _run_duty_gathering(k, key, immediate)
			"料理":
				dr = _run_duty_cooking(k, key, immediate)
			"制作":
				dr = _run_duty_crafting(k, key, immediate)
			"经营":
				dr = _run_duty_commerce(k, key, immediate)
		if bool(dr.get("ok", false)):
			return dr
		if not String(dr.get("reason", "")).is_empty():
			last_reason = String(dr.get("reason", ""))
	return {"ok": false, "reason": last_reason}


func _find_walkable_adj(k: Node, cell: Vector2i, from_pos: Vector3) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := INF
	var ref_h: int = k.tile_map.get_height(cell.x, cell.y)
	for off in [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i(-1, 1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1)]:
		var c: Vector2i = cell + off
		if not k.tile_map.in_bounds(c.x, c.y):
			continue
		if not k.tile_nav.is_walkable(c.x, c.y):
			continue
		if k.tile_map.get_height(c.x, c.y) != ref_h:
			continue
		var wp: Vector3 = k.tile_map.cell_center_world(c.x, c.y)
		var d2 := Vector2(wp.x - from_pos.x, wp.z - from_pos.z).length_squared()
		if d2 < best_d:
			best_d = d2
			best = c
	return best


static func has_watering_can(k: Node, cid: String) -> bool:
	if k == null or k.get("db") == null:
		return false
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk == null:
		return false
	for i in range(pk.capacity):
		var sd := pk.get_slot(i)
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if iid.is_empty():
			continue
		var item_def: Dictionary = k.db.get_item(iid)
		if String(item_def.get("tool_kind", "")) == "watering_can":
			return true
		if iid.begins_with("tool_watering_can") or iid in ["tool_flimsy_watering_can", "tool_golden_watering_can"] or k.db.item_has_tag(iid, "watering_can"):
			return true
	return false


func _dispatch_or_run_outdoor_duty(k: Node, cid: String, duty: String, sub_kind: String, pid: String, cell: Vector2i, target_key: String, immediate: bool) -> Dictionary:
	var act: Variant = k.get_resident_actor(cid)
	var target_w: Vector3 = k.tile_map.cell_center_world(cell.x, cell.y)
	var from_p: Vector3 = act.current_anchor_pos if (act != null and is_instance_valid(act)) else target_w
	var claim_token := get_duty_claim_token(target_key, cid)
	var payload := {
		"kind": "personal_duty",
		"duty": duty,
		"sub_kind": sub_kind,
		"pid": pid,
		"cell": cell,
		"target_key": target_key,
		"claim_token": claim_token,
		"control_gen": k.autonomy.get_control_gen(cid),
		"face_pos": target_w,
		"reach_m": 1.35,
	}
	if immediate or (act != null and is_instance_valid(act) and not k._is_resident_indoors(cid) and act.current_anchor_pos.distance_to(target_w) <= 2.4):
		return on_duty_arrived(k, cid, payload)
	if k._is_resident_indoors(cid):
		if k.indoor_world != null and k.indoor_world.is_indoors(cid):
			k.indoor_world.exit_home_for(k, cid, false)
		elif k.autonomy != null and k.autonomy.is_partner_in_cabin(cid):
			k.autonomy.emerge_partner_from_cabin(cid, k.world_props, 35.0)
	var adj := _find_walkable_adj(k, cell, from_p)
	if adj.x < 0:
		release_duty_target(target_key, cid, claim_token)
		return {"ok": false, "reason": "no_adjacent_cell"}
	var stand_w: Vector3 = k.tile_map.cell_center_world(adj.x, adj.y)
	payload["stand_pos"] = stand_w
	var walk_r: Dictionary = k.command_resident_walk(cid, stand_w, false, "autonomy", payload, {"personal_duty": duty, "target_key": target_key})
	if not bool(walk_r.get("ok", false)):
		release_duty_target(target_key, cid, claim_token)
		return {"ok": false, "reason": String(walk_r.get("reason", "unreachable"))}
	return {"ok": true, "dispatched": true, "duty": duty, "sub_kind": sub_kind, "pid": pid, "cell": cell, "target_key": target_key, "claim_token": claim_token}


func _run_duty_farming(k: Node, cid: String, immediate: bool) -> Dictionary:
	var act: Variant = k.get_resident_actor(cid)
	var from_p: Vector3 = act.current_anchor_pos if (act != null and is_instance_valid(act)) else k.tile_map.cell_center_world(56, 63)
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk == null:
		return {"ok": false, "reason": "missing_pockets"}
	var raining: bool = bool(k.is_currently_raining())
	var can_water: bool = (not raining) and has_watering_can(k, cid)
	var explicit_farm_duty: bool = has_duty(k, cid, "农作")
	var water_cands: Array[Dictionary] = []
	var harvest_cands: Array[Dictionary] = []

	for p_v in k.tile_map.placements.values():
		var p := p_v as Dictionary
		if String(p.get("kind", "")) != "crop":
			continue
		var pid := String(p.get("id", ""))
		var md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
		if bool(p.get("locked", false)) or bool(md.get("locked", false)):
			continue
		var cell := Vector2i(int(p.get("cx", -1)), int(p.get("cz", -1)))
		var wp: Vector3 = k.tile_map.cell_center_world(cell.x, cell.y)
		var d2 := Vector2(wp.x - from_p.x, wp.z - from_p.z).length_squared()
		if int(md.get("stage", 0)) >= 3:
			if cid == "clover" and not explicit_farm_duty and not House.can_auto_harvest_crop(k, p):
				continue
			harvest_cands.append({"pid": pid, "cell": cell, "d2": d2})
		elif can_water and not bool(md.get("watered_today", false)):
			water_cands.append({"pid": pid, "cell": cell, "d2": d2})

	if can_water:
		water_cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))
		for wc in water_cands:
			var tkey := "crop_water:" + String(wc["pid"])
			if not claim_duty_target(tkey, cid):
				continue
			var r := _dispatch_or_run_outdoor_duty(k, cid, "农作", "water_crop", String(wc["pid"]), wc["cell"] as Vector2i, tkey, immediate)
			if bool(r.get("ok", false)):
				return r

	if pk.count_free_slots() <= 0:
		try_deposit_public_yield(k, cid, true)
	if pk.count_free_slots() > 0:
		harvest_cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))
		for hc in harvest_cands:
			var tkey_h := "crop_harvest:" + String(hc["pid"])
			if not claim_duty_target(tkey_h, cid):
				continue
			var rh := _dispatch_or_run_outdoor_duty(k, cid, "农作", "harvest_crop", String(hc["pid"]), hc["cell"] as Vector2i, tkey_h, immediate)
			if bool(rh.get("ok", false)):
				return rh

	return {"ok": false, "reason": "no_farm_target"}


func _run_duty_gardening(k: Node, cid: String, immediate: bool) -> Dictionary:
	# Strictly water flowers/shrubs — NEVER pick or uproot flowers, and require a held/pocket watering can!
	if k.is_currently_raining():
		return {"ok": false, "reason": "raining"}
	if not has_watering_can(k, cid):
		return {"ok": false, "reason": "no_watering_can"}
	var act: Variant = k.get_resident_actor(cid)
	var from_p: Vector3 = act.current_anchor_pos if (act != null and is_instance_valid(act)) else k.tile_map.cell_center_world(56, 63)
	var cands: Array[Dictionary] = []
	for p_v in k.tile_map.placements.values():
		var p := p_v as Dictionary
		if String(p.get("kind", "")) != "flower":
			continue
		var md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
		if bool(p.get("locked", false)) or bool(md.get("locked", false)):
			continue
		if bool(md.get("watered_today", false)) or bool(md.get("sterile", false)) or String(p.get("item_id", "")) == "flower_lily_of_valley":
			continue
		var pid := String(p.get("id", ""))
		var cell := Vector2i(int(p.get("cx", -1)), int(p.get("cz", -1)))
		var wp: Vector3 = k.tile_map.cell_center_world(cell.x, cell.y)
		cands.append({"pid": pid, "cell": cell, "d2": Vector2(wp.x - from_p.x, wp.z - from_p.z).length_squared()})
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))
	for c in cands:
		var tkey := "flower_water:" + String(c["pid"])
		if not claim_duty_target(tkey, cid):
			continue
		var r := _dispatch_or_run_outdoor_duty(k, cid, "园艺", "water_flower", String(c["pid"]), c["cell"] as Vector2i, tkey, immediate)
		if bool(r.get("ok", false)):
			return r
	return {"ok": false, "reason": "no_garden_target"}


func _run_duty_gathering(k: Node, cid: String, immediate: bool) -> Dictionary:
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk == null:
		return {"ok": false, "reason": "missing_pockets"}
	if pk.count_free_slots() <= 0:
		try_deposit_public_yield(k, cid, true)
	if pk.count_free_slots() <= 0:
		return {"ok": false, "reason": "pocket_full"}
	var act: Variant = k.get_resident_actor(cid)
	var from_p: Vector3 = act.current_anchor_pos if (act != null and is_instance_valid(act)) else k.tile_map.cell_center_world(56, 63)
	var cands: Array[Dictionary] = []
	for p_v in k.tile_map.placements.values():
		var p := p_v as Dictionary
		var pkind := String(p.get("kind", ""))
		var pid := String(p.get("id", ""))
		var md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
		if bool(p.get("locked", false)) or bool(md.get("locked", false)) or bool(md.get("harbor_gift", false)):
			continue
		var sub := ""
		var iid := String(p.get("item_id", ""))
		if pkind in ["weed", "shell", "lake_forage"] and not bool(p.get("player_dropped", false)):
			sub = "pickup_forage"
		elif pkind == "ground_item" and not bool(p.get("player_dropped", false)) and (iid == "tree_branch" or (k.db != null and String(k.db.get_item_category(iid)) == "fruit")):
			sub = "pickup_forage"
		elif Trees.is_fruit_tree(p) and int(p.get("fruit_count", 3)) > 0 and int(p.get("growth_stage", 4)) >= 4 and k.trees.can_shake_tree(pid):
			sub = "shake_fruit"
		if sub.is_empty():
			continue
		var cell := Vector2i(int(p.get("cx", -1)), int(p.get("cz", -1)))
		var wp: Vector3 = k.tile_map.cell_center_world(cell.x, cell.y)
		cands.append({"pid": pid, "cell": cell, "sub": sub, "d2": Vector2(wp.x - from_p.x, wp.z - from_p.z).length_squared()})
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))
	for c in cands:
		var tkey := "gather:" + String(c["pid"])
		if not claim_duty_target(tkey, cid):
			continue
		var r := _dispatch_or_run_outdoor_duty(k, cid, "采集", String(c["sub"]), String(c["pid"]), c["cell"] as Vector2i, tkey, immediate)
		if bool(r.get("ok", false)):
			return r
	return {"ok": false, "reason": "no_gather_target"}


func _count_homestead_cooked_dishes(k: Node, cid: String) -> int:
	var tot := 0
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk != null:
		for sd in pk.slots:
			if sd.is_empty():
				continue
			var iid := String(sd.get("id", ""))
			if iid.begins_with("dish_") or iid == "custom_cooked_dish":
				tot += maxi(1, int(sd.get("qty", 1)))
	var homes := HomesteadStorage.collect_player_homes(k.homes, k.home)
	for h_v in homes:
		if h_v != null and h_v.get("fridge_items") is Array:
			for ft in (h_v.get("fridge_items") as Array):
				if ft is Dictionary and not (ft as Dictionary).is_empty():
					var fiid := String((ft as Dictionary).get("id", ""))
					if fiid.begins_with("dish_") or fiid == "custom_cooked_dish":
						tot += maxi(1, int((ft as Dictionary).get("qty", 1)))
	return tot


func _find_station_key(k: Node, station_tag: String, fallback_iid: String) -> Dictionary:
	# Checks unlocked outdoor placements first, then unlocked furniture inside built player_homes rooms.
	for p_v in k.tile_map.placements.values():
		var p := p_v as Dictionary
		if String(p.get("kind", "")) != "furniture":
			continue
		var p_md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
		if bool(p.get("locked", false)) or bool(p_md.get("locked", false)):
			continue
		var iid := String(p.get("item_id", ""))
		if iid == fallback_iid or (k.db != null and k.db.item_has_tag(iid, station_tag)):
			return {"key": "out:" + String(p.get("id", "")), "outdoor": true, "cell": Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0))), "pid": String(p.get("id", ""))}
	var homes := HomesteadStorage.collect_player_homes(k.homes, k.home)
	for h_v in homes:
		var h := h_v as IsleHome
		if h == null:
			continue
		for rid_v in h.get_unlocked_rooms():
			var rid := String(rid_v)
			var items: Array = (h.rooms.get(rid, {}) as Dictionary).get("items", []) as Array
			for it_v in items:
				if not (it_v is Dictionary):
					continue
				var it := it_v as Dictionary
				var it_md: Dictionary = (it.get("meta", {}) as Dictionary) if (it.get("meta") is Dictionary) else {}
				if bool(it.get("locked", false)) or bool(it_md.get("locked", false)):
					continue
				var iid := String(it.get("id", ""))
				if iid == fallback_iid or (k.db != null and k.db.item_has_tag(iid, station_tag)):
					return {"key": "in:%s:%s:%s" % [h.bound_home_id, rid, String(it.get("uid", ""))], "outdoor": false, "home_id": h.bound_home_id, "room_id": rid, "uid": String(it.get("uid", ""))}
	return {}


func _count_homestead_item_stock(pk: IslePockets, homes: Array, target_iid: String) -> int:
	var tot := 0
	if pk != null:
		for sd in pk.slots:
			if not sd.is_empty() and String(sd.get("id", "")) == target_iid:
				tot += maxi(1, int(sd.get("qty", 1)))
	for h_v in homes:
		if h_v != null and h_v.get("storage_items") is Array:
			for st_v in (h_v.get("storage_items") as Array):
				if st_v is Dictionary and String((st_v as Dictionary).get("id", "")) == target_iid:
					tot += maxi(1, int((st_v as Dictionary).get("qty", 1)))
	return tot


func _run_duty_cooking(k: Node, cid: String, immediate: bool) -> Dictionary:
	if k.diy == null or not k.diy.cooking_unlocked or k.db == null:
		return {"ok": false, "reason": "cooking_locked"}
	if _count_homestead_cooked_dishes(k, cid) >= DUTY_COOK_DISH_TARGET:
		return {"ok": false, "reason": "enough_dishes"}
	var stove := _find_station_key(k, "cooking", "furn_kitchen_stove")
	if stove.is_empty():
		return {"ok": false, "reason": "no_stove"}
	var st_key := "stove:" + String(stove["key"])
	if not claim_duty_target(st_key, cid):
		return {"ok": false, "reason": "stove_busy"}
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk == null:
		release_duty_target(st_key, cid)
		return {"ok": false, "reason": "missing_pockets"}
	var shared_homes := HomesteadStorage.collect_player_homes(k.homes, k.home)
	var skip := House.excluded(k, cid)
	var dt_c: Dictionary = k.clock.get_datetime() if k.get("clock") != null else {"month": 6}
	var cook_ctx := {
		"season": k.clock.get_season_id() if k.get("clock") != null else "",
		"month": int(dt_c.get("month", 6)),
		"hemisphere": k.clock.hemisphere if k.get("clock") != null else "north",
		"is_lake": k.tile_map != null and k.tile_map.is_lake(),
	}
	var chosen_rid := ""
	for rid_v in k.diy.learned_recipes:
		var rid := String(rid_v)
		if k.diy.get_recipe_station_kind(rid) != "cooking":
			continue
		var rec: Dictionary = k.db.get_recipe(rid)
		var out_id := String(rec.get("output", ""))
		if not out_id.begins_with("dish_") and k.db.get_edible_stamina(out_id) <= 0:
			continue
		if bool(k.diy.can_craft_on(rid, pk, "cooking", 1, skip, cook_ctx, shared_homes).get("ok", false)):
			chosen_rid = rid
			break
	if chosen_rid.is_empty():
		release_duty_target(st_key, cid)
		return {"ok": false, "reason": "no_cookable_recipe"}

	if bool(stove.get("outdoor", false)) and not immediate:
		var s_cell := stove["cell"] as Vector2i
		var act: Variant = k.get_resident_actor(cid)
		var s_pos: Vector3 = k.tile_map.cell_center_world(s_cell.x, s_cell.y)
		if act != null and is_instance_valid(act) and not k._is_resident_indoors(cid) and act.current_anchor_pos.distance_to(s_pos) > 2.6:
			return _dispatch_or_run_outdoor_duty(k, cid, "料理", "cook_dish:" + chosen_rid, String(stove["pid"]), s_cell, st_key, false)

	var r := _execute_duty_cook(k, cid, chosen_rid, cook_ctx, shared_homes)
	release_duty_target(st_key, cid)
	return r


func _find_new_crafted_slot(pk: IslePockets, pre_slots: Array, out_id: String, out_var: String = "") -> int:
	if pk == null or out_id.is_empty():
		return -1
	for i in range(pk.capacity):
		var sd_post := pk.get_slot(i)
		if sd_post.is_empty() or String(sd_post.get("id", "")) != out_id or Life.protected(sd_post):
			continue
		if not out_var.is_empty() and String(sd_post.get("variant", "")) != out_var:
			continue
		var pre_d: Dictionary = (pre_slots[i] as Dictionary) if (i < pre_slots.size() and pre_slots[i] is Dictionary) else {}
		var pre_id := String(pre_d.get("id", ""))
		var pre_var := String(pre_d.get("variant", ""))
		var pre_q := maxi(0, int(pre_d.get("qty", 0))) if not pre_d.is_empty() else 0
		var post_q := maxi(1, int(sd_post.get("qty", 1)))
		if pre_id != out_id or (not out_var.is_empty() and pre_var != out_var) or post_q > pre_q:
			return i
	return -1


func _deposit_single_unit_from_pocket_to_shared(
	k: Node,
	cid: String,
	pk: IslePockets,
	slot_idx: int,
	shared_homes: Array,
	to_fridge: bool
) -> Dictionary:
	## Atomically moves STRICTLY 1 unit from `pk.slots[slot_idx]` to shared fridge/storage with
	## `deposited_by = cid` and FIFO freshness splitting. If all target containers are full,
	## leaves the pocket untouched (zero item loss).
	if pk == null or k == null or k.db == null or slot_idx < 0 or slot_idx >= pk.capacity:
		return {"ok": false, "reason": "invalid_slot"}
	var sd := pk.get_slot(slot_idx)
	if sd.is_empty() or Life.protected(sd):
		return {"ok": false, "reason": "empty_or_protected"}
	var iid := String(sd.get("id", ""))
	var dur := int(sd.get("durability", -1))
	var variant := String(sd.get("variant", ""))
	var have := maxi(1, int(sd.get("qty", 1)))
	var raw_meta: Dictionary = (sd.get("meta", {}) as Dictionary) if (sd.get("meta") is Dictionary) else {}
	var preview_taken_meta: Dictionary = raw_meta.duplicate(true)
	if have > 1:
		var sp_prev := FoodEcology.pop_fifo_fresh_meta(iid, raw_meta, have, 1, k.db)
		preview_taken_meta = (sp_prev.get("taken_meta", raw_meta) as Dictionary).duplicate(true)
	var dep_meta := HomesteadStorage.tag_meta_with_depositor(preview_taken_meta, cid)
	if to_fridge and FoodEcology.is_perishable(iid, k.db, dep_meta, variant) and not dep_meta.has("fresh_u"):
		dep_meta = FoodEcology.make_fresh_meta(iid, 1, k.db, dep_meta)

	var built_dests: Array = []
	for h_v in shared_homes:
		var h := h_v as IsleHome
		if h == null:
			continue
		if h.stage >= 1 and (to_fridge or h.get_storage_capacity() > 0):
			built_dests.append(h)
	var dests: Array = built_dests
	if dests.is_empty() and shared_homes.size() == 1:
		var lone := shared_homes[0] as IsleHome
		if lone != null and (to_fridge or lone.get_storage_capacity() > 0):
			dests = [lone]

	var target_h: IsleHome = null
	for dh_v in dests:
		var dh := dh_v as IsleHome
		if to_fridge:
			if IsleHome.is_fridge_eligible_item(iid, k.db) and dh.get_fridge_used_count() + dh.calc_fridge_slots_needed(iid, 1, variant, dep_meta, k.db) <= IsleHome.FRIDGE_CAPACITY:
				target_h = dh
				break
		else:
			if dh.can_store_item(iid, 1, variant, dep_meta, k.db):
				target_h = dh
				break
	if target_h == null:
		return {"ok": false, "reason": "fridge_full" if to_fridge else "storage_full"}

	var rm_r := pk.remove_slot(slot_idx, 1)
	if not bool(rm_r.get("ok", false)):
		return rm_r
	var rem_d: Dictionary = rm_r.get("removed", {}) as Dictionary
	var rm_meta: Dictionary = (rem_d.get("meta", preview_taken_meta) as Dictionary) if (rem_d.get("meta") is Dictionary) else preview_taken_meta
	var final_meta := HomesteadStorage.tag_meta_with_depositor(rm_meta, cid)
	if to_fridge:
		if FoodEcology.is_perishable(iid, k.db, final_meta, variant) and not final_meta.has("fresh_u"):
			final_meta = FoodEcology.make_fresh_meta(iid, 1, k.db, final_meta)
		target_h._append_or_merge_fridge(iid, 1, dur, variant, final_meta, k.db)
	else:
		target_h._append_or_merge_storage(iid, 1, dur, variant, final_meta, k.db)
	return {"ok": true, "item_id": iid, "qty": 1, "home_id": target_h.bound_home_id, "deposited_by": cid}


func _execute_duty_cook(k: Node, cid: String, rid: String, cook_ctx: Dictionary, shared_homes: Array, check_dish_cap: bool = true) -> Dictionary:
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk == null:
		return {"ok": false, "reason": "missing_pockets"}
	var skip := House.excluded(k, cid)
	var touched := PackedStringArray(["residents", "homes", "diy", "villagers"])
	var res: Dictionary = k.session.commit_op(cid, "duty_cook", func() -> Dictionary:
		if _find_station_key(k, "cooking", "furn_kitchen_stove").is_empty():
			return {"ok": false, "reason": "no_stove"}
		if check_dish_cap and _count_homestead_cooked_dishes(k, cid) >= DUTY_COOK_DISH_TARGET:
			return {"ok": false, "reason": "enough_dishes"}
		var pre_slots: Array = pk.slots.duplicate(true)
		var cr: Dictionary = k.diy.craft_on(rid, pk, "cooking", null, 1, skip, cook_ctx, shared_homes, null, cid)
		if not bool(cr.get("ok", false)):
			return cr
		var out_id := String(cr.get("output", ""))
		var out_var := String(cr.get("variant", ""))
		var deliv := String(cr.get("delivered_to", ""))
		var deposited_fridge := (deliv == "fridge")
		if deliv != "fridge" and deliv != "storage":
			var target_slot := _find_new_crafted_slot(pk, pre_slots, out_id, out_var)
			if target_slot >= 0:
				var dep_f := _deposit_single_unit_from_pocket_to_shared(k, cid, pk, target_slot, shared_homes, true)
				if bool(dep_f.get("ok", false)):
					deposited_fridge = true
					cr["delivered_to"] = "fridge"
		var dish_nm := String(cr.get("dish_name", ""))
		if dish_nm.is_empty():
			dish_nm = k.db.get_item_name(out_id)
		k.villagers.life.record(k, "cooking", "做了" + dish_nm + ("放进冰箱" if deposited_fridge else ""), {"item_id": out_id, "duty": "料理", "deposited_by": cid}, [cid])
		cr["deposited_fridge"] = deposited_fridge
		return cr
	, "", {}, false, touched)
	if bool(res.get("ok", false)):
		var act: Variant = k.get_resident_actor(cid)
		if act != null and is_instance_valid(act) and act.visible:
			act.show_pixel_bubble("sparkle", "", 2.4)
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return res


func _count_unlocked_material_pool(pk: IslePockets, homes: Array, iid: String) -> int:
	var tot := 0
	if pk != null:
		for i in range(pk.capacity):
			if i == pk.equipped_slot:
				continue
			var sd := pk.get_slot(i)
			if sd.is_empty() or Life.protected(sd) or String(sd.get("id", "")) != iid:
				continue
			tot += maxi(1, int(sd.get("qty", 1)))
	for h_v in homes:
		if h_v != null and h_v.get("storage_items") is Array:
			for st in (h_v.get("storage_items") as Array):
				if st is Dictionary and not (st as Dictionary).is_empty() and not Life.protected(st as Dictionary):
					if String((st as Dictionary).get("id", "")) == iid:
						tot += maxi(1, int((st as Dictionary).get("qty", 1)))
	return tot


func _run_duty_crafting(k: Node, cid: String, immediate: bool) -> Dictionary:
	if k.diy == null or k.db == null:
		return {"ok": false, "reason": "diy_unavailable"}
	var wb := _find_station_key(k, "workbench", "furn_diy_workbench")
	if wb.is_empty():
		return {"ok": false, "reason": "no_workbench"}
	var wb_key := "workbench:" + String(wb["key"])
	if not claim_duty_target(wb_key, cid):
		return {"ok": false, "reason": "workbench_busy"}
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk == null:
		release_duty_target(wb_key, cid)
		return {"ok": false, "reason": "missing_pockets"}
	var shared_homes := HomesteadStorage.collect_player_homes(k.homes, k.home)
	if shared_homes.is_empty():
		release_duty_target(wb_key, cid)
		return {"ok": false, "reason": "no_shared_home"}
	var skip := House.excluded(k, cid)
	var chosen_rid := ""
	for rid_v in k.diy.learned_recipes:
		var rid := String(rid_v)
		if k.diy.get_recipe_station_kind(rid) != "craft":
			continue
		var rec: Dictionary = k.db.get_recipe(rid)
		var out_id := String(rec.get("output", ""))
		if k.db.get_item_category(out_id) != "furniture":
			continue
		if _count_homestead_item_stock(pk, shared_homes, out_id) >= DUTY_CRAFT_DUPLICATE_CAP:
			continue
		var ings: Dictionary = rec.get("ingredients", {}) as Dictionary
		if ings.is_empty():
			continue
		var reserve_ok := true
		for ik_v in ings.keys():
			var ik := String(ik_v)
			if not (ik in ["wood_normal", "wood_soft", "wood_hard", "stone", "clay", "tree_branch"]):
				reserve_ok = false
				break
			var need := int(ings[ik_v])
			if _count_unlocked_material_pool(pk, shared_homes, ik) - need < DUTY_CRAFT_MATERIAL_RESERVE:
				reserve_ok = false
				break
		if not reserve_ok:
			continue
		if bool(k.diy.can_craft_on(rid, pk, "craft", 1, skip, {}, shared_homes).get("ok", false)):
			chosen_rid = rid
			break
	if chosen_rid.is_empty():
		release_duty_target(wb_key, cid)
		return {"ok": false, "reason": "no_surplus_craft_recipe"}

	if bool(wb.get("outdoor", false)) and not immediate:
		var w_cell := wb["cell"] as Vector2i
		var act: Variant = k.get_resident_actor(cid)
		var w_pos: Vector3 = k.tile_map.cell_center_world(w_cell.x, w_cell.y)
		if act != null and is_instance_valid(act) and not k._is_resident_indoors(cid) and act.current_anchor_pos.distance_to(w_pos) > 2.6:
			return _dispatch_or_run_outdoor_duty(k, cid, "制作", "craft_item:" + chosen_rid, String(wb["pid"]), w_cell, wb_key, false)

	var r := _execute_duty_craft(k, cid, chosen_rid, shared_homes)
	release_duty_target(wb_key, cid)
	return r


func _execute_duty_craft(k: Node, cid: String, rid: String, shared_homes: Array, enforce_reserve: bool = true) -> Dictionary:
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk == null:
		return {"ok": false, "reason": "missing_pockets"}
	var skip := House.excluded(k, cid)
	var touched := PackedStringArray(["residents", "homes", "diy", "villagers"])
	var res: Dictionary = k.session.commit_op(cid, "duty_craft", func() -> Dictionary:
		if _find_station_key(k, "workbench", "furn_diy_workbench").is_empty():
			return {"ok": false, "reason": "no_workbench"}
		if enforce_reserve:
			var rec: Dictionary = k.db.get_recipe(rid)
			var ings: Dictionary = rec.get("ingredients", {}) as Dictionary
			for ik_v in ings.keys():
				var ik := String(ik_v)
				var need := int(ings[ik_v])
				if _count_unlocked_material_pool(pk, shared_homes, ik) - need < DUTY_CRAFT_MATERIAL_RESERVE:
					return {"ok": false, "reason": "below_material_reserve"}
		var pre_slots: Array = pk.slots.duplicate(true)
		var cr: Dictionary = k.diy.craft_on(rid, pk, "craft", null, 1, skip, {}, shared_homes, null, cid)
		if not bool(cr.get("ok", false)):
			return cr
		var out_id := String(cr.get("output", ""))
		var out_var := String(cr.get("variant", ""))
		var deliv := String(cr.get("delivered_to", ""))
		var deposited_store := (deliv == "storage")
		if deliv != "storage" and deliv != "fridge":
			var target_slot := _find_new_crafted_slot(pk, pre_slots, out_id, out_var)
			if target_slot >= 0:
				var dep_s := _deposit_single_unit_from_pocket_to_shared(k, cid, pk, target_slot, shared_homes, false)
				if bool(dep_s.get("ok", false)):
					deposited_store = true
					cr["delivered_to"] = "storage"
		k.villagers.life.record(k, "craft", "制作了" + k.db.get_item_name(out_id), {"item_id": out_id, "duty": "制作", "deposited_by": cid}, [cid])
		cr["deposited_storage"] = deposited_store
		return cr
	, "", {}, false, touched)
	if bool(res.get("ok", false)):
		var act: Variant = k.get_resident_actor(cid)
		if act != null and is_instance_valid(act) and act.visible:
			act.show_pixel_bubble("sparkle", "", 2.4)
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return res


func on_duty_arrived(k: Node, cid: String, act: Dictionary) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	var tkey := String(act.get("target_key", ""))
	var claim_token := int(act.get("claim_token", -1))
	var duty := String(act.get("duty", ""))
	var sub := String(act.get("sub_kind", ""))
	if k == null or not _world_writable(k):
		release_duty_target(tkey, key, claim_token)
		return {"ok": false, "reason": "world_unavailable"}
	if k.autonomy == null or k.autonomy.get_owner(key) != "autonomy":
		release_duty_target(tkey, key, claim_token)
		return {"ok": false, "reason": "preempted"}
	var expect_gen := int(act.get("control_gen", -1))
	if expect_gen >= 0 and k.autonomy.get_control_gen(key) != expect_gen:
		release_duty_target(tkey, key, claim_token)
		return {"ok": false, "reason": "stale_gen"}
	if not _is_resident_awake(k, key):
		release_duty_target(tkey, key, claim_token)
		return {"ok": false, "reason": "sleeping"}
	var is_door_walk := sub.begins_with("enter_venue:") or sub.begins_with("enter_visit:") or sub.begins_with("go_home_sleep:") or sub.begins_with("dine_at_venue:") or sub.begins_with("dine_at_home:") or sub.begins_with("browse_stall:") or sub.begins_with("hobby_fish:") or sub.begins_with("homebody_stay:") or sub.begins_with("tend_venue:")
	var is_world_mutating_sub := (sub in ["water_crop", "harvest_crop", "water_flower", "pickup_forage", "shake_fruit"]) or sub.begins_with("cook_dish:") or sub.begins_with("craft_item:") or sub.begins_with("tend_stall:") or sub.begins_with("tend_out_pin:") or sub.begins_with("tend_venue:") or sub.begins_with("browse_stall:")
	if is_world_mutating_sub and _is_hosting_home(k):
		release_duty_target(tkey, key, claim_token)
		return {"ok": false, "reason": "hosting_home"}
	if not is_door_walk and not duty.is_empty():
		if duty == "经营":
			if not has_duty(k, key, "经营") and not _is_assigned_commerce_manager(k, key):
				release_duty_target(tkey, key, claim_token)
				return {"ok": false, "reason": "duty_revoked"}
		elif not has_duty(k, key, duty):
			release_duty_target(tkey, key, claim_token)
			return {"ok": false, "reason": "duty_revoked"}
	if claim_token > 0 and not tkey.is_empty():
		if not owns_duty_claim(tkey, key, claim_token):
			return {"ok": false, "reason": "claim_lost"}
	var cell: Vector2i = act.get("cell", Vector2i(-1, -1)) as Vector2i
	var pid := String(act.get("pid", ""))
	var actor: Variant = k.get_resident_actor(key)
	var out: Dictionary = {"ok": false, "reason": "unknown_sub_kind"}

	if sub == "water_crop":
		if k.is_currently_raining() or not has_watering_can(k, key):
			out = {"ok": false, "reason": "no_watering_can"}
		else:
			var gp: Dictionary = k.tile_map.get_ground_placement_at(cell.x, cell.y)
			var gp_md: Dictionary = (gp.get("meta", {}) as Dictionary) if (gp.get("meta") is Dictionary) else {}
			if String(gp.get("id", "")) == pid and String(gp.get("kind", "")) == "crop" and not bool(gp.get("locked", false)) and not bool(gp_md.get("locked", false)) and not bool(gp_md.get("watered_today", false)):
				out = k.session.commit_op(key, "duty_water_crop", func() -> Dictionary:
					var gp_tx: Dictionary = k.tile_map.get_ground_placement_at(cell.x, cell.y)
					var md_tx: Dictionary = (gp_tx.get("meta", {}) as Dictionary) if (gp_tx.get("meta") is Dictionary) else {}
					if String(gp_tx.get("id", "")) != pid or String(gp_tx.get("kind", "")) != "crop" or bool(gp_tx.get("locked", false)) or bool(md_tx.get("locked", false)):
						return {"ok": false, "reason": "target_locked_or_changed"}
					return k.farming.water_crop_area(cell, k.tile_map, false, key)
				, "", {}, true, PackedStringArray(["tile_map", "farming"]))
				if bool(out.get("ok", false)):
					if actor != null and is_instance_valid(actor) and actor.visible:
						actor.play_tool_action("water_can", k.tile_map.cell_center_world(cell.x, cell.y))
						actor.show_pixel_bubble("sparkle", "", 2.0)
					if k.world_props != null:
						k.world_props.sync_active_props(TileMapData.cell_to_acre(cell.x, cell.y), 1, true)
			else:
				out = {"ok": false, "reason": "target_locked_or_changed"}
	elif sub == "harvest_crop":
		var gp_h: Dictionary = k.tile_map.get_ground_placement_at(cell.x, cell.y)
		var md_h: Dictionary = (gp_h.get("meta", {}) as Dictionary) if (gp_h.get("meta") is Dictionary) else {}
		var pk_h: IslePockets = k.get_resident_pockets(key)
		if String(gp_h.get("id", "")) == pid and String(gp_h.get("kind", "")) == "crop" and not bool(gp_h.get("locked", false)) and not bool(md_h.get("locked", false)) and int(md_h.get("stage", 0)) >= 3 and pk_h != null:
			out = k.session.commit_op(key, "duty_harvest_crop", func() -> Dictionary:
				var gp_htx: Dictionary = k.tile_map.get_ground_placement_at(cell.x, cell.y)
				var md_htx: Dictionary = (gp_htx.get("meta", {}) as Dictionary) if (gp_htx.get("meta") is Dictionary) else {}
				if String(gp_htx.get("id", "")) != pid or String(gp_htx.get("kind", "")) != "crop" or bool(gp_htx.get("locked", false)) or bool(md_htx.get("locked", false)) or int(md_htx.get("stage", 0)) < 3:
					return {"ok": false, "reason": "target_locked_or_changed"}
				var hr: Dictionary = k.farming.harvest_crop_at(cell, k.tile_map, pk_h, null, false, k.is_currently_raining())
				if bool(hr.get("ok", false)):
					k.villagers.life.record(k, "harvest", "采收了" + k.db.get_item_name(String(hr.get("produce_id", ""))) + " ×%d" % int(hr.get("qty", 1)), {"item_id": String(hr.get("produce_id", "")), "qty": int(hr.get("qty", 1)), "duty": "农作"}, [key])
				return hr
			, "", {}, false, PackedStringArray(["tile_map", "farming", "residents", "villagers"]))
			if bool(out.get("ok", false)):
				if actor != null and is_instance_valid(actor) and actor.visible:
					actor.play_tool_action("pluck_harvest", k.tile_map.cell_center_world(cell.x, cell.y))
					actor.show_pixel_bubble("sparkle", "", 2.0)
				if k.world_props != null:
					k.world_props.sync_active_props(TileMapData.cell_to_acre(cell.x, cell.y), 1, true)
				if pk_h.count_free_slots() <= DEPOSIT_FREE_SLOTS_THRESHOLD:
					try_deposit_public_yield(k, key, false)
		else:
			out = {"ok": false, "reason": "target_locked_or_changed"}
	elif sub == "water_flower":
		if k.is_currently_raining() or not has_watering_can(k, key):
			out = {"ok": false, "reason": "no_watering_can"}
		else:
			var gp_f: Dictionary = k.tile_map.get_ground_placement_at(cell.x, cell.y)
			var md_f: Dictionary = (gp_f.get("meta", {}) as Dictionary) if (gp_f.get("meta") is Dictionary) else {}
			if String(gp_f.get("id", "")) == pid and String(gp_f.get("kind", "")) == "flower" and not bool(gp_f.get("locked", false)) and not bool(md_f.get("locked", false)) and not bool(md_f.get("watered_today", false)) and not bool(md_f.get("sterile", false)) and String(gp_f.get("item_id", "")) != "flower_lily_of_valley":
				out = k.session.commit_op(key, "duty_water_flower", func() -> Dictionary:
					var gp_ftx: Dictionary = k.tile_map.get_ground_placement_at(cell.x, cell.y)
					var md_ftx: Dictionary = (gp_ftx.get("meta", {}) as Dictionary) if (gp_ftx.get("meta") is Dictionary) else {}
					if String(gp_ftx.get("id", "")) != pid or String(gp_ftx.get("kind", "")) != "flower" or bool(gp_ftx.get("locked", false)) or bool(md_ftx.get("locked", false)):
						return {"ok": false, "reason": "target_locked_or_changed"}
					return k.flora_genetics.water_flower_area(cell, k.tile_map, false, key)
				, "", {}, true, PackedStringArray(["tile_map", "flora_genetics"]))
				if bool(out.get("ok", false)):
					if actor != null and is_instance_valid(actor) and actor.visible:
						actor.play_tool_action("water_can", k.tile_map.cell_center_world(cell.x, cell.y))
						actor.show_pixel_bubble("flower", "", 2.2)
					if k.world_props != null:
						k.world_props.sync_active_props(TileMapData.cell_to_acre(cell.x, cell.y), 1, true)
			else:
				out = {"ok": false, "reason": "target_locked_or_changed"}
	elif sub == "pickup_forage":
		var gp_p: Dictionary = k.tile_map.get_ground_placement_at(cell.x, cell.y)
		var md_p: Dictionary = (gp_p.get("meta", {}) as Dictionary) if (gp_p.get("meta") is Dictionary) else {}
		if String(gp_p.get("id", "")) == pid and not bool(gp_p.get("locked", false)) and not bool(md_p.get("locked", false)) and not bool(gp_p.get("player_dropped", false)) and not bool(md_p.get("harbor_gift", false)):
			out = k.execute_resident_pickup(key, cell, pid)
			var pk_p: IslePockets = k.get_resident_pockets(key)
			if bool(out.get("ok", false)) and pk_p != null and pk_p.count_free_slots() <= DEPOSIT_FREE_SLOTS_THRESHOLD:
				try_deposit_public_yield(k, key, false)
		else:
			out = {"ok": false, "reason": "target_locked_or_changed"}
	elif sub == "shake_fruit":
		var tr_p: Dictionary = k.tile_map.get_placement_at(cell.x, cell.y)
		var md_t: Dictionary = (tr_p.get("meta", {}) as Dictionary) if (tr_p.get("meta") is Dictionary) else {}
		if String(tr_p.get("id", "")) == pid and not bool(tr_p.get("locked", false)) and not bool(md_t.get("locked", false)) and Trees.is_fruit_tree(tr_p) and int(tr_p.get("fruit_count", 3)) > 0 and int(tr_p.get("growth_stage", 4)) >= 4 and k.trees.can_shake_tree(pid):
			out = k.session.commit_op(key, "duty_shake_fruit", func() -> Dictionary:
				var tr_tx: Dictionary = k.tile_map.get_placement_at(cell.x, cell.y)
				var md_tx: Dictionary = (tr_tx.get("meta", {}) as Dictionary) if (tr_tx.get("meta") is Dictionary) else {}
				if String(tr_tx.get("id", "")) != pid or bool(tr_tx.get("locked", false)) or bool(md_tx.get("locked", false)):
					return {"ok": false, "reason": "target_locked_or_changed"}
				return k.trees.shake_tree_at(cell.x, cell.y, k.clock.get_current_day_key(), k.session.world_seed)
			, "", {}, true, PackedStringArray(["tile_map", "trees", "nook_miles"]))
			if bool(out.get("ok", false)):
				if actor != null and is_instance_valid(actor) and actor.visible:
					actor.play_tool_action("shake_tree", k.tile_map.cell_center_world(cell.x, cell.y))
					actor.show_pixel_bubble("happy", "", 2.0)
				if k.world_props != null:
					k.world_props.play_tree_shake(pid)
		else:
			out = {"ok": false, "reason": "target_locked_or_changed"}
	elif sub.begins_with("cook_dish:"):
		var st_ok_c := true
		if not pid.is_empty():
			if not (k.tile_map.placements as Dictionary).has(pid) or k._is_resident_indoors(key) or actor == null or not is_instance_valid(actor):
				st_ok_c = false
			else:
				var pl_c := (k.tile_map.placements as Dictionary)[pid] as Dictionary
				var md_c: Dictionary = (pl_c.get("meta", {}) as Dictionary) if (pl_c.get("meta") is Dictionary) else {}
				var sw_c: Vector3 = k.tile_map.cell_center_world(int(pl_c.get("cx", 0)), int(pl_c.get("cz", 0)))
				if bool(pl_c.get("locked", false)) or bool(md_c.get("locked", false)) or Vector2(actor.current_anchor_pos.x - sw_c.x, actor.current_anchor_pos.z - sw_c.z).length() > STATION_PROXIMITY_MAX_M:
					st_ok_c = false
		if not st_ok_c:
			out = {"ok": false, "reason": "no_stove"}
		else:
			var rid_c := sub.trim_prefix("cook_dish:")
			var dt_cc: Dictionary = k.clock.get_datetime() if k.get("clock") != null else {"month": 6}
			var cook_ctx := {
				"season": k.clock.get_season_id() if k.get("clock") != null else "",
				"month": int(dt_cc.get("month", 6)),
				"hemisphere": k.clock.hemisphere if k.get("clock") != null else "north",
				"is_lake": k.tile_map != null and k.tile_map.is_lake(),
			}
			out = _execute_duty_cook(k, key, rid_c, cook_ctx, HomesteadStorage.collect_player_homes(k.homes, k.home), true)
	elif sub.begins_with("craft_item:"):
		var st_ok_w := true
		if not pid.is_empty():
			if not (k.tile_map.placements as Dictionary).has(pid) or k._is_resident_indoors(key) or actor == null or not is_instance_valid(actor):
				st_ok_w = false
			else:
				var pl_w := (k.tile_map.placements as Dictionary)[pid] as Dictionary
				var md_w: Dictionary = (pl_w.get("meta", {}) as Dictionary) if (pl_w.get("meta") is Dictionary) else {}
				var sw_w: Vector3 = k.tile_map.cell_center_world(int(pl_w.get("cx", 0)), int(pl_w.get("cz", 0)))
				if bool(pl_w.get("locked", false)) or bool(md_w.get("locked", false)) or Vector2(actor.current_anchor_pos.x - sw_w.x, actor.current_anchor_pos.z - sw_w.z).length() > STATION_PROXIMITY_MAX_M:
					st_ok_w = false
		if not st_ok_w:
			out = {"ok": false, "reason": "no_workbench"}
		else:
			var rid_w := sub.trim_prefix("craft_item:")
			out = _execute_duty_craft(k, key, rid_w, HomesteadStorage.collect_player_homes(k.homes, k.home), true)
	elif sub.begins_with("tend_venue:"):
		var parts_tv := sub.trim_prefix("tend_venue:").split(":", false)
		var tv_hid := String(act.get("home_id", parts_tv[0] if parts_tv.size() >= 1 else ""))
		var tv_mine := bool(act.get("is_mine", (parts_tv.size() >= 2 and parts_tv[1] == "1")))
		if not tv_mine and not has_duty(k, key, "经营"):
			out = {"ok": false, "reason": "duty_revoked"}
		else:
			out = _execute_tend_indoor_venue(k, key, tv_hid, tv_mine, false)
			if bool(out.get("ok", false)):
				_set_commerce_cooldown(k, key, int(out.get("restocked_count", 0)) > 0)
			else:
				_set_commerce_cooldown(k, key, false)
	elif sub.begins_with("tend_stall:"):
		var stall_pid := sub.trim_prefix("tend_stall:")
		if stall_pid.is_empty() or not (k.tile_map.placements as Dictionary).has(stall_pid):
			out = {"ok": false, "reason": "stall_missing"}
		else:
			var st_pl := (k.tile_map.placements as Dictionary)[stall_pid] as Dictionary
			var st_md_v: Variant = st_pl.get("meta", null)
			var st_info: Dictionary = ((st_md_v as Dictionary).get("stall", {}) as Dictionary) if (st_md_v is Dictionary and (st_md_v as Dictionary).get("stall") is Dictionary) else {}
			if st_info.is_empty():
				out = {"ok": false, "reason": "stall_invalid"}
			else:
				var smgr := String(st_info.get("manager_cid", "")).strip_edges().to_lower()
				var is_mgr_here := (smgr == key)
				if not is_mgr_here and not (has_duty(k, key, "经营") and smgr.is_empty()):
					out = {"ok": false, "reason": "duty_revoked"}
				elif actor == null or not is_instance_valid(actor) or k._is_resident_indoors(key):
					out = {"ok": false, "reason": "not_at_stall"}
				else:
					var stall_w: Vector3 = k.tile_map.cell_center_world(int(st_pl.get("cx", 0)), int(st_pl.get("cz", 0)))
					var dist_s := Vector2(actor.current_anchor_pos.x - stall_w.x, actor.current_anchor_pos.z - stall_w.z).length()
					if dist_s > STALL_TEND_MAX_DIST_M:
						out = {"ok": false, "reason": "too_far_from_stall"}
					else:
						out = _execute_tend_outdoor_stall(k, key, stall_pid, is_mgr_here)
						_set_commerce_cooldown(k, key, int(out.get("restocked_count", 0)) > 0)
	elif sub.begins_with("tend_out_pin:"):
		var hpid_p := sub.trim_prefix("tend_out_pin:")
		if not has_duty(k, key, "经营"):
			out = {"ok": false, "reason": "duty_revoked"}
		elif actor == null or not is_instance_valid(actor) or k._is_resident_indoors(key):
			out = {"ok": false, "reason": "not_at_stall"}
		else:
			var pin_w: Vector3 = k.tile_map.cell_center_world(cell.x, cell.y)
			if not hpid_p.is_empty() and (k.tile_map.placements as Dictionary).has(hpid_p):
				var hpl := (k.tile_map.placements as Dictionary)[hpid_p] as Dictionary
				pin_w = k.tile_map.cell_center_world(int(hpl.get("cx", cell.x)), int(hpl.get("cz", cell.y)))
			var dist_p := Vector2(actor.current_anchor_pos.x - pin_w.x, actor.current_anchor_pos.z - pin_w.z).length()
			if dist_p > STALL_TEND_MAX_DIST_M:
				out = {"ok": false, "reason": "too_far_from_stall"}
			else:
				out = _execute_tend_outdoor_stall(k, key, "", false, String(act.get("target_pin_id", "")))
				_set_commerce_cooldown(k, key, int(out.get("restocked_count", 0)) > 0)
	elif sub.begins_with("enter_venue:"):
		var parts_v := sub.trim_prefix("enter_venue:").split(":", false)
		var v_hid := String(act.get("home_id", parts_v[0] if parts_v.size() >= 1 else ""))
		var v_cap := String(act.get("capability", parts_v[1] if parts_v.size() >= 2 else ""))
		out = _complete_enter_venue(k, key, v_hid, v_cap, false)
	elif sub.begins_with("enter_visit:"):
		var vis_hid := String(act.get("home_id", sub.trim_prefix("enter_visit:")))
		var vis_host := String(act.get("host", ""))
		out = _complete_enter_visit(k, key, vis_host, vis_hid, false)
	elif sub.begins_with("go_home_sleep:"):
		var sl_hid := String(act.get("home_id", ""))
		var sl_mode := String(act.get("sleep_mode", "sleep"))
		out = _complete_go_home_rest(k, key, sl_hid, sl_mode, false)
	elif sub.begins_with("dine_at_venue:"):
		var dn_hid := String(act.get("home_id", ""))
		out = _complete_seated_meal(k, key, dn_hid, true, false)
	elif sub.begins_with("dine_at_home:"):
		var dh_hid := String(act.get("home_id", ""))
		out = _complete_seated_meal(k, key, dh_hid, false, false)
	elif sub.begins_with("browse_stall:"):
		var br_pid := String(act.get("pid", sub.trim_prefix("browse_stall:")))
		out = _complete_browse_player_stall(k, key, br_pid, false)
	elif sub.begins_with("hobby_fish:"):
		var w_cell: Vector2i = act.get("water_cell", Vector2i(-1, -1)) as Vector2i
		var sh_uid := String(act.get("shadow_uid", ""))
		out = _start_resident_hobby_cast(k, key, w_cell, sh_uid)
	elif sub.begins_with("homebody_stay:"):
		var hb_hid := String(act.get("home_id", sub.trim_prefix("homebody_stay:")))
		out = _complete_homebody_stay(k, key, hb_hid, false)

	if not (sub.begins_with("hobby_fish:") and bool(out.get("ok", false))):
		release_duty_target(tkey, key, claim_token)
	out["target_key"] = tkey
	out["pid"] = pid
	return out


# =============================================================================
# Phase 4C & Phase 5B: Manager Autonomous Tending/Restocking & Resident Venue Visits
# =============================================================================
func _is_assigned_commerce_manager(k: Node, cid: String) -> bool:
	var key := cid.strip_edges().to_lower()
	if key.is_empty() or k == null:
		return false
	if k.get("homes") != null:
		for hid in k.homes.list_player_home_ids():
			var vn: Dictionary = k.homes.get_home_venue(hid)
			if String(vn.get("manager_cid", "")).strip_edges().to_lower() == key:
				return true
	if k.get("tile_map") != null and (k.tile_map.placements is Dictionary):
		for pv in (k.tile_map.placements as Dictionary).values():
			if not (pv is Dictionary):
				continue
			var md_v: Variant = (pv as Dictionary).get("meta", null)
			if md_v is Dictionary and (md_v as Dictionary).get("stall") is Dictionary:
				var st_d := (md_v as Dictionary)["stall"] as Dictionary
				if String(st_d.get("manager_cid", "")).strip_edges().to_lower() == key:
					return true
	return false


func _try_prepare_missing_pin_stock(k: Node, cid: String, pins: Array[Dictionary]) -> void:
	## When a player-pinned slot sold out and shared stock has 0 units, a manager who knows
	## the matching cooking/crafting recipe and has unlocked shared ingredients prepares 1 unit first.
	if pins.is_empty() or k.get("diy") == null or k.get("db") == null or k.get("homes") == null:
		return
	var shared_homes := HomesteadStorage.collect_player_homes(k.homes, k.home)
	if shared_homes.is_empty():
		return
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk == null:
		return
	var skip := House.excluded(k, cid)
	var dt_c: Dictionary = k.clock.get_datetime() if k.get("clock") != null else {"month": 6}
	var cook_ctx := {
		"season": k.clock.get_season_id() if k.get("clock") != null else "",
		"month": int(dt_c.get("month", 6)),
		"hemisphere": k.clock.hemisphere if k.get("clock") != null else "north",
		"is_lake": k.tile_map != null and k.tile_map.is_lake(),
	}
	for pin in pins:
		var piid := String(pin.get("item_id", ""))
		var pvar := String(pin.get("variant", ""))
		var pdna := String(pin.get("dish_dna", ""))
		if piid.is_empty() or not pdna.is_empty():
			continue
		var is_food := IsleHome.is_fridge_eligible_item(piid, k.db)
		if PlayerCommerce.count_shared_sellable_stock(k.homes, piid, pvar, "", is_food) > 0:
			continue
		for rid_v in k.diy.learned_recipes:
			var rid := String(rid_v)
			var rec: Dictionary = k.db.get_recipe(rid)
			if String(rec.get("output", "")) != piid:
				continue
			var skind: String = k.diy.get_recipe_station_kind(rid)
			if skind == "cooking" and k.diy.cooking_unlocked:
				if not _find_station_key(k, "cooking", "furn_kitchen_stove").is_empty():
					if bool(k.diy.can_craft_on(rid, pk, "cooking", 1, skip, cook_ctx, shared_homes).get("ok", false)):
						_execute_duty_cook(k, cid, rid, cook_ctx, shared_homes, false)
						return
			elif skind == "craft":
				if not _find_station_key(k, "workbench", "furn_diy_workbench").is_empty():
					if bool(k.diy.can_craft_on(rid, pk, "craft", 1, skip, {}, shared_homes).get("ok", false)):
						_execute_duty_craft(k, cid, rid, shared_homes, true)
						return


func _set_commerce_cooldown(k: Node, cid: String, has_pins: bool) -> void:
	var day_key: int = k.clock.get_current_day_key() if k.get("clock") != null else 0
	var rng_c := Rng.for_stream(k.session.world_seed, "comm_cd_%s" % cid, day_key * 100 + int(_sim_clock_s))
	if has_pins:
		_manager_tend_cd[cid] = rng_c.randf_range(MANAGER_TEND_RESTOCK_MIN_SEC, MANAGER_TEND_RESTOCK_MAX_SEC)
	else:
		_manager_tend_cd[cid] = rng_c.randf_range(MANAGER_TEND_PATROL_MIN_SEC, MANAGER_TEND_PATROL_MAX_SEC)


func _execute_tend_indoor_venue(k: Node, key: String, hid_c: String, is_mine_c: bool, skip_dist_check: bool) -> Dictionary:
	if hid_c.is_empty() or not _world_writable(k) or _is_hosting_home(k) or k.get("homes") == null or k.get("indoor_world") == null:
		return {"ok": false, "reason": "world_unavailable"}
	var h_obj: IsleHome = k.homes.get_home(hid_c)
	if h_obj == null or int(h_obj.stage) < 1 or (h_obj.renovation != null and h_obj.renovation.is_under_construction()):
		return {"ok": false, "reason": "venue_unavailable"}
	var already_inside: bool = bool(k.indoor_world.is_in_home(key, hid_c))
	var entered_now := false
	if not already_inside:
		if k.indoor_world.is_indoors(key):
			k.indoor_world.exit_home_for(k, key, false)
		if not skip_dist_check:
			var door_w := _resolve_home_front_door_pos(k, hid_c)
			var r_act: ValleyResidentActor = k.get_resident_actor(key)
			if not door_w.is_finite() or r_act == null or not is_instance_valid(r_act):
				return {"ok": false, "reason": "door_unreachable"}
			if Vector2(r_act.current_anchor_pos.x - door_w.x, r_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
				return {"ok": false, "reason": "too_far_from_door"}
		var ent_r: Dictionary = k.indoor_world.enter_home_for(k, key, hid_c, "main", "front", true)
		if not bool(ent_r.get("ok", false)):
			return ent_r
		entered_now = true
	var comm_info: Dictionary = PlayerCommerce.collect_venue_listings(hid_c, k.homes, k.tile_map, k.db, k.get("ugc_registry"))
	var pins_c: Array[Dictionary] = comm_info.get("sold_out_pins", []) as Array[Dictionary]
	if not pins_c.is_empty():
		_try_prepare_missing_pin_stock(k, key, pins_c)
	var restock_r: Dictionary = PlayerCommerce.restock_venue_or_stall_by_manager({
		"session": k.session,
		"scope": "indoor",
		"home_id": hid_c,
		"manager_cid": key,
		"homes_store": k.homes,
		"tile_map": k.tile_map,
		"residents_store": k.residents,
		"db": k.db,
		"catalog": k.world_props.catalog if k.get("world_props") != null else null,
		"allow_free_slots": true,
	})
	var restocked_cnt := int(restock_r.get("total_placed", restock_r.get("placed_total", 0)))
	if restocked_cnt == 0 and not is_mine_c:
		if entered_now and k.indoor_world.is_in_home(key, hid_c):
			k.indoor_world.exit_home_for(k, key, false)
		return {"ok": false, "reason": "nothing_to_restock", "scope": "indoor", "home_id": hid_c, "restocked_count": 0}
	if not already_inside or not _active_neighbor_visits.has(key) or String((_active_neighbor_visits[key] as Dictionary).get("home_id", "")) != hid_c:
		_active_neighbor_visits[key] = {"home_id": hid_c, "until_s": _sim_clock_s + 42.0}
	if k.get("world_props") != null and k.world_props.has_method("sync_venue_and_stall_lamps_now"):
		k.world_props.call("sync_venue_and_stall_lamps_now")
	if k.has_method("_has_live_interior_stage") and bool(k.call("_has_live_interior_stage")):
		var stg: Node = k.get("_interior_stage") as Node
		if stg != null and is_instance_valid(stg) and bool(stg.get("is_active")) and stg.has_method("reconcile"):
			stg.call("reconcile", false)
	if restocked_cnt > 0:
		var v_act: ValleyResidentActor = k.get_resident_actor(key)
		if v_act != null and is_instance_valid(v_act) and v_act.visible:
			v_act.show_pixel_bubble("sparkle", "", 2.4)
	if k.get("ui_root") != null:
		k.ui_root.refresh_all_views()
	return {
		"ok": true,
		"scope": "indoor",
		"home_id": hid_c,
		"restocked_count": restocked_cnt,
		"patrol": restocked_cnt == 0,
		"restock": restock_r,
	}


func _run_duty_commerce(k: Node, cid: String, immediate: bool) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _world_writable(k) or _is_hosting_home(k) or k.get("homes") == null or k.get("tile_map") == null or k.get("db") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if not immediate and _manager_tend_cd.has(key):
		return {"ok": false, "reason": "commerce_cooldown"}
	if not immediate and k.get("clock") != null and k.get("residents") != null:
		var st_cm: IsleResidentState = k.residents.get_resident(key)
		var hr_cm: int = int(k.clock.get_datetime().get("hour", 10))
		if Quirks.is_night(st_cm, hr_cm):
			return {"ok": false, "reason": "night_rest"}
	var has_comm_duty := has_duty(k, key, "经营")

	# Unified candidate pool across indoor venues AND outdoor stalls, strictly prioritizing
	# candidates with actual `sold_out_pins` (`pins.size() > 0`) so full indoor shops never
	# starve sold-out outdoor stalls!
	var cands: Array[Dictionary] = []

	# 1. Indoor player_home venues
	for hid in k.homes.list_player_home_ids():
		var h_obj: IsleHome = k.homes.get_home(hid)
		if h_obj == null or int(h_obj.stage) < 1:
			continue
		if h_obj.renovation != null and h_obj.renovation.is_under_construction():
			continue
		var vn: Dictionary = k.homes.get_home_venue(hid)
		var mgr := String(vn.get("manager_cid", "")).strip_edges().to_lower()
		var comm_info: Dictionary = PlayerCommerce.collect_venue_listings(hid, k.homes, k.tile_map, k.db, k.get("ugc_registry"))
		var pins: Array[Dictionary] = comm_info.get("sold_out_pins", []) as Array[Dictionary]
		var is_my_venue := (mgr == key)
		if not is_my_venue and not (has_comm_duty and mgr.is_empty() and (not pins.is_empty() or int(comm_info.get("total_count", 0)) > 0)):
			continue
		cands.append({
			"kind": "indoor",
			"home_id": hid,
			"is_mine": is_my_venue,
			"pins": pins,
		})

	# 2. Outdoor stalls & individual standalone outdoor sold_out_pins (never batch-restock unrelated distant pins!)
	var out_comm: Dictionary = PlayerCommerce.collect_outdoor_listings(k.tile_map, k.homes, k.db, k.get("ugc_registry"))
	var all_out_pins: Array[Dictionary] = out_comm.get("sold_out_pins", []) as Array[Dictionary]
	var claimed_pin_ids: Dictionary = {}
	for st_v in (out_comm.get("stalls", []) as Array):
		var st_d := st_v as Dictionary
		var spid := String(st_d.get("stall_pid", ""))
		var smgr := String(st_d.get("manager_cid", "")).strip_edges().to_lower()
		var is_my_stall := (smgr == key)
		if not is_my_stall and not (has_comm_duty and smgr.is_empty()):
			continue
		var scx := int(st_d.get("cx", 0))
		var scz := int(st_d.get("cz", 0))
		var s_xz := TileMapData.cell_center_xz(scx, scz)
		if (k.tile_map.placements as Dictionary).has(spid) and (k.tile_map.placements as Dictionary)[spid] is Dictionary:
			s_xz = PlayerCommerce._placement_world_center_xz(k.tile_map, (k.tile_map.placements as Dictionary)[spid] as Dictionary)
		var stall_pins: Array[Dictionary] = []
		for op in all_out_pins:
			if PlayerCommerce._outdoor_pin_matches_restock_scope(k.tile_map, op, spid, s_xz):
				stall_pins.append(op)
				var pid_s := String(op.get("pin_id", ""))
				if not pid_s.is_empty():
					claimed_pin_ids[pid_s] = true
		cands.append({
			"kind": "stall",
			"stall_pid": spid,
			"cx": scx,
			"cz": scz,
			"is_mine": is_my_stall,
			"pins": stall_pins,
		})

	if has_comm_duty and not all_out_pins.is_empty():
		for op in all_out_pins:
			var pid_s := String(op.get("pin_id", ""))
			if not pid_s.is_empty() and claimed_pin_ids.has(pid_s):
				continue
			if not PlayerCommerce._outdoor_pin_matches_restock_scope(k.tile_map, op, "", Vector2.ZERO):
				continue
			var op_hpid := String(op.get("host_pid", "")).strip_edges()
			if not op_hpid.is_empty() and not (k.tile_map.placements as Dictionary).has(op_hpid):
				continue
			var op_cx := int(op.get("cx", 0))
			var op_cz := int(op.get("cz", 0))
			if not op_hpid.is_empty() and (k.tile_map.placements as Dictionary).has(op_hpid):
				var op_hpd := (k.tile_map.placements as Dictionary)[op_hpid] as Dictionary
				op_cx = int(op_hpd.get("cx", op_cx))
				op_cz = int(op_hpd.get("cz", op_cz))
			var op_arr: Array[Dictionary] = [op]
			cands.append({
				"kind": "out_pin",
				"stall_pid": op_hpid,
				"target_pin_id": pid_s,
				"cx": op_cx,
				"cz": op_cz,
				"is_mine": false,
				"pins": op_arr,
			})

	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ap := (a["pins"] as Array).size()
		var bp := (b["pins"] as Array).size()
		if ap != bp:
			return ap > bp
		return (1 if bool(a["is_mine"]) else 0) > (1 if bool(b["is_mine"]) else 0)
	)

	if cands.is_empty():
		if not immediate:
			_set_commerce_cooldown(k, key, false)
		return {"ok": false, "reason": "no_commerce_target"}

	for ch in cands:
		var ckind := String(ch["kind"])
		var is_mine_c := bool(ch["is_mine"])
		var pins_c: Array[Dictionary] = ch["pins"] as Array[Dictionary]
		var has_pins_c := not pins_c.is_empty()

		if ckind == "indoor":
			var hid_c := String(ch["home_id"])
			var already_inside: bool = k.indoor_world != null and bool(k.indoor_world.is_in_home(key, hid_c))
			if not has_pins_c and already_inside:
				continue
			var tkey_h := "commerce_venue:" + hid_c
			if not claim_duty_target(tkey_h, key):
				continue
			var c_tok_h := get_duty_claim_token(tkey_h, key)
			if not immediate and not already_inside:
				var door_w := _resolve_home_front_door_pos(k, hid_c)
				var r_act: ValleyResidentActor = k.get_resident_actor(key)
				if not door_w.is_finite() or r_act == null or not is_instance_valid(r_act):
					release_duty_target(tkey_h, key, c_tok_h)
					continue
				if not k.indoor_world.is_indoors(key) and Vector2(r_act.current_anchor_pos.x - door_w.x, r_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
					var payload_v := {
						"kind": "personal_duty",
						"duty": "经营",
						"sub_kind": "tend_venue:%s:%d" % [hid_c, 1 if is_mine_c else 0],
						"home_id": hid_c,
						"is_mine": is_mine_c,
						"target_key": tkey_h,
						"claim_token": c_tok_h,
						"control_gen": k.autonomy.get_control_gen(key),
						"stand_pos": door_w,
						"face_pos": door_w + Vector3(0.0, 0.0, -1.0),
						"reach_m": 1.2,
					}
					var walk_v: Dictionary = k.command_resident_walk(key, door_w, false, "autonomy", payload_v, {"personal_duty": "tend_venue", "home_id": hid_c})
					if bool(walk_v.get("ok", false)):
						_set_commerce_cooldown(k, key, false)
						return {"ok": true, "dispatched": true, "scope": "indoor", "home_id": hid_c, "sub_kind": String(payload_v["sub_kind"])}
					release_duty_target(tkey_h, key, c_tok_h)
					continue
			var ind_r := _execute_tend_indoor_venue(k, key, hid_c, is_mine_c, immediate)
			release_duty_target(tkey_h, key, c_tok_h)
			if bool(ind_r.get("ok", false)):
				if not immediate:
					_set_commerce_cooldown(k, key, int(ind_r.get("restocked_count", 0)) > 0)
				return ind_r
		else:
			var spid := String(ch["stall_pid"])
			var t_pin_id := String(ch.get("target_pin_id", ""))
			var scell := Vector2i(int(ch["cx"]), int(ch["cz"]))
			var tkey_s := ("commerce_stall:" + spid) if ckind == "stall" else ("commerce_out_pin:" + (t_pin_id if not t_pin_id.is_empty() else (spid if not spid.is_empty() else "%d_%d" % [scell.x, scell.y])))
			if not claim_duty_target(tkey_s, key):
				continue
			var c_tok_s := get_duty_claim_token(tkey_s, key)
			if not immediate:
				var sub_s := ("tend_stall:" + spid) if ckind == "stall" else ("tend_out_pin:" + spid)
				var d_r := _dispatch_or_run_outdoor_duty(k, key, "经营", sub_s, spid, scell, tkey_s, false)
				if bool(d_r.get("ok", false)):
					if ckind == "out_pin" and not t_pin_id.is_empty() and k.player_controller != null:
						var mv_p: Variant = k.player_controller.get_mover(key)
						if mv_p != null:
							var pa_p: Dictionary = mv_p.get_pending_action()
							if not pa_p.is_empty():
								pa_p["target_pin_id"] = t_pin_id
								mv_p.set_pending_action(pa_p)
					_set_commerce_cooldown(k, key, false)
					return d_r
				release_duty_target(tkey_s, key, c_tok_s)
				continue
			var ex_r := _execute_tend_outdoor_stall(k, key, spid if ckind == "stall" else "", is_mine_c, t_pin_id)
			release_duty_target(tkey_s, key, c_tok_s)
			if bool(ex_r.get("ok", false)):
				return ex_r

	if not immediate:
		_set_commerce_cooldown(k, key, false)
	return {"ok": false, "reason": "nothing_to_restock"}


func _execute_tend_outdoor_stall(k: Node, cid: String, stall_pid: String, is_assigned_manager: bool = false, target_pin_id: String = "") -> Dictionary:
	if _is_hosting_home(k):
		return {"ok": false, "reason": "hosting_home", "scope": "outdoor"}
	var clean_mgr := cid.strip_edges().to_lower()
	var anchor_xz := Vector2.ZERO
	if not stall_pid.is_empty():
		var pre_st := PlayerCommerce._validate_outdoor_stall_anchor(k.tile_map, stall_pid, clean_mgr)
		if not bool(pre_st.get("ok", false)):
			return {"ok": false, "reason": String(pre_st.get("reason", "stall_signboard_missing")), "scope": "outdoor"}
		anchor_xz = pre_st.get("anchor_xz", Vector2.ZERO) as Vector2
	var all_out_pins: Array[Dictionary] = PlayerCommerce.get_sold_out_pins(k.tile_map, "outdoor", "")
	var scoped_pins: Array[Dictionary] = []
	for p in all_out_pins:
		if not target_pin_id.is_empty() and String(p.get("pin_id", "")) != target_pin_id:
			continue
		if PlayerCommerce._outdoor_pin_matches_restock_scope(k.tile_map, p, stall_pid, anchor_xz):
			scoped_pins.append(p)
	_try_prepare_missing_pin_stock(k, cid, scoped_pins)
	var restock_opts := {
		"session": k.session,
		"scope": "outdoor",
		"stall_pid": stall_pid,
		"manager_cid": cid,
		"homes_store": k.homes,
		"tile_map": k.tile_map,
		"residents_store": k.residents,
		"db": k.db,
		"catalog": k.world_props.catalog if k.get("world_props") != null else null,
		"allow_free_slots": true,
	}
	if not target_pin_id.is_empty():
		restock_opts["only_pin_id"] = target_pin_id
	var restock_r: Dictionary = PlayerCommerce.restock_venue_or_stall_by_manager(restock_opts)
	var restocked_cnt := int(restock_r.get("total_placed", restock_r.get("placed_total", 0)))
	if k.get("world_props") != null:
		if restocked_cnt > 0:
			var dirty_acres: Array[Vector2i] = []
			if not stall_pid.is_empty() and (k.tile_map.placements as Dictionary).has(stall_pid):
				var pd := (k.tile_map.placements as Dictionary)[stall_pid] as Dictionary
				dirty_acres.append(TileMapData.cell_to_acre(int(pd.get("cx", 0)), int(pd.get("cz", 0))))
			for rp_v in (restock_r.get("restocked_pins", []) as Array):
				if rp_v is Dictionary:
					var rpd := rp_v as Dictionary
					var ac_r := TileMapData.cell_to_acre(int(rpd.get("cx", 0)), int(rpd.get("cz", 0)))
					if not dirty_acres.has(ac_r):
						dirty_acres.append(ac_r)
			for ac_sync in dirty_acres:
				k.world_props.sync_active_props(ac_sync, 1, true)
		if k.world_props.has_method("sync_venue_and_stall_lamps_now"):
			k.world_props.call("sync_venue_and_stall_lamps_now")
	if restocked_cnt == 0 and not is_assigned_manager:
		return {
			"ok": false,
			"reason": "nothing_to_restock",
			"scope": "outdoor",
			"stall_pid": stall_pid,
			"restocked_count": 0,
			"restock": restock_r,
		}
	if restocked_cnt > 0:
		var act: ValleyResidentActor = k.get_resident_actor(cid)
		if act != null and is_instance_valid(act) and act.visible:
			act.show_pixel_bubble("sparkle", "", 2.4)
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return {
		"ok": true,
		"scope": "outdoor",
		"stall_pid": stall_pid,
		"restocked_count": restocked_cnt,
		"patrol": restocked_cnt == 0,
		"restock": restock_r,
	}


func _resolve_home_front_door_pos(k: Node, hid: String) -> Vector3:
	if k == null or k.get("tile_map") == null or k.get("homes") == null or hid.is_empty():
		return Vector3.INF
	var door_w := Vector3.INF
	var pd: Dictionary = k.homes.get_home_placement(hid, k.tile_map)
	if not pd.is_empty() and k.has_method("_find_building_front_door_pos"):
		var cx := int(pd.get("cx", -1))
		var cz := int(pd.get("cz", -1))
		var bw := maxi(2, int(pd.get("w", 3)))
		var bh := maxi(2, int(pd.get("h", 3)))
		if cx >= 0 and cz >= 0:
			door_w = k.call("_find_building_front_door_pos", k.tile_map, cx, cz, bw, bh) as Vector3
	if not door_w.is_finite() and k.has_method("get_home_door_cell"):
		var dc: Vector2i = k.call("get_home_door_cell", hid) as Vector2i
		if dc.x >= 0 and k.tile_map.in_bounds(dc.x, dc.y):
			door_w = k.tile_map.cell_center_world(dc.x, dc.y)
	if door_w.is_finite() and k.get("tile_nav") != null:
		var dc_chk := TileMapData.world_to_cell(door_w.x, door_w.z)
		if not k.tile_nav.is_walkable(dc_chk.x, dc_chk.y):
			var adj_d := _find_walkable_adj(k, dc_chk, door_w)
			if adj_d.x >= 0:
				door_w = k.tile_map.cell_center_world(adj_d.x, adj_d.y)
	return door_w


func _complete_enter_venue(k: Node, key: String, best_hid: String, best_cap: String, skip_dist_check: bool) -> Dictionary:
	if best_hid.is_empty() or k.get("homes") == null or k.get("indoor_world") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if k._is_resident_indoors(key):
		return {"ok": false, "reason": "already_indoors"}
	var h_obj: IsleHome = k.homes.get_home(best_hid)
	if h_obj == null or int(h_obj.stage) < 1 or (h_obj.renovation != null and h_obj.renovation.is_under_construction()):
		return {"ok": false, "reason": "venue_unavailable"}
	var r_act: ValleyResidentActor = k.get_resident_actor(key)
	if not skip_dist_check:
		var door_w := _resolve_home_front_door_pos(k, best_hid)
		if not door_w.is_finite() or r_act == null or not is_instance_valid(r_act):
			return {"ok": false, "reason": "door_unreachable"}
		if Vector2(r_act.current_anchor_pos.x - door_w.x, r_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
			return {"ok": false, "reason": "too_far_from_door"}
	var ent: Dictionary = k.indoor_world.enter_home_for(k, key, best_hid, "main", "front", true)
	if not bool(ent.get("ok", false)):
		return ent
	if best_cap == "reading":
		k.indoor_world.sit_for(k, key, "", -1, "read", "bookshelf", false)
	else:
		k.indoor_world.sit_for(k, key, "", -1, "sit", "", false)
	var st_v: IsleResidentState = k.residents.get_resident(key)
	var dwell_s := 48.0 * Quirks.focus_duration_scale(st_v) * Quirks.seat_duration_scale(st_v)
	dwell_s = clampf(dwell_s, 32.0, 92.0)
	var purchased := {}
	if best_cap in ["commerce", "boutique", "dining", "tabletop", "crafting"]:
		purchased = try_buy_from_player_venue(k, key, best_hid, false)
	if r_act != null and is_instance_valid(r_act) and r_act.visible:
		var em := "sparkle" if bool(purchased.get("ok", false)) else ("coffee" if best_cap == "dining" else ("music" if best_cap == "music" else "happy"))
		r_act.show_pixel_bubble(em, "", 2.6)
	_venue_visit_cd[key] = VENUE_VISIT_COOLDOWN_SEC
	_active_neighbor_visits[key] = {"home_id": best_hid, "until_s": _sim_clock_s + dwell_s}
	_indoor_vignette_state[key] = {"cd": 3.0, "kind": "", "uid": "", "item_id": "", "last_kind": "", "focus": Vector3.INF}
	return {"ok": true, "cid": key, "home_id": best_hid, "capability": best_cap, "purchased": purchased}


func try_visit_matching_venue(k: Node, cid: String, force: bool = false) -> Dictionary:
	## Phase 4C: Permanent residents autonomously choose non-own vacant/shared buildings whose
	## actual placed furniture (`IsleVenueSemantics.inspect_home`) matches their needs, traits & hobbies.
	var key := cid.strip_edges().to_lower()
	if not _world_writable(k) or k.get("homes") == null or k.get("residents") == null or k.get("indoor_world") == null or k.get("db") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if not force and not _is_resident_autonomy_free(k, key, false):
		return {"ok": false, "reason": "not_free"}
	if not force and _is_partner_on_cabin_duty(k, key):
		return {"ok": false, "reason": "partner_cabin_duty"}
	if k._is_resident_indoors(key):
		return {"ok": false, "reason": "already_indoors"}
	var st: IsleResidentState = k.residents.get_resident(key)
	if st == null:
		return {"ok": false, "reason": "missing_resident"}
	var own_hid := String(st.home_id).strip_edges()
	var bd: Variant = k.villagers.life if key == "clover" else k.get_resident_body(key)
	var is_hungry := bd != null and float(bd.fullness) <= Life.HUNGRY + 12.0

	var wanted_caps: Array[String] = []
	var hr_v: int = int(k.clock.get_datetime().get("hour", 12)) if k.get("clock") != null else 12
	var hr_habs: Array[String] = Quirks.matching_habits_for_hour(st, hr_v)
	if is_hungry or st.hobbies.has("美食") or st.traits.has("贪吃"):
		wanted_caps.append("dining")
	if st.hobbies.has("阅读") or st.traits.has("内向") or st.traits.has("专注") or hr_habs.has("read"):
		wanted_caps.append("reading")
	if st.hobbies.has("木工") or st.hobbies.has("建造") or hr_habs.has("craft"):
		wanted_caps.append("crafting")
	if st.hobbies.has("烹饪") or hr_habs.has("cook"):
		wanted_caps.append("cooking")
	if st.hobbies.has("游戏") or st.traits.has("爱玩") or hr_habs.has("tabletop"):
		wanted_caps.append("tabletop")
	if st.hobbies.has("音乐") or hr_habs.has("music"):
		wanted_caps.append("music")
	if st.hobbies.has("穿搭") or st.hobbies.has("购物") or st.traits.has("爱美") or hr_habs.has("shop") or hr_habs.has("venue_visit"):
		wanted_caps.append("boutique")
		wanted_caps.append("commerce")
	if wanted_caps.is_empty():
		wanted_caps = ["dining", "reading", "music", "tabletop"]

	var best_hid := ""
	var best_cap := ""
	var best_score := -1
	for hid in k.homes.list_player_home_ids():
		if hid == own_hid:
			continue
		var h_obj: IsleHome = k.homes.get_home(hid)
		if h_obj == null or int(h_obj.stage) < 1:
			continue
		if h_obj.renovation != null and h_obj.renovation.is_under_construction():
			continue
		var sem: Dictionary = VenueSemantics.inspect_home(h_obj, k.db, k.residents, hid, k.tile_map)
		# Prefer dedicated vacant venues (`!is_residential`) over occupied neighbor homes
		var caps: Array = sem.get("capabilities", []) as Array
		if caps.is_empty():
			continue
		var matched_cap := ""
		for wc in wanted_caps:
			if caps.has(wc):
				matched_cap = wc
				break
		if matched_cap.is_empty():
			continue
		var sc := (10 if not bool(sem.get("is_residential", true)) else 2) + int(sem.get("seat_count", 0))
		if sc > best_score:
			best_score = sc
			best_hid = hid
			best_cap = matched_cap

	if best_hid.is_empty():
		return {"ok": false, "reason": "no_matching_venue"}

	if not force:
		var door_w := _resolve_home_front_door_pos(k, best_hid)
		if not door_w.is_finite():
			return {"ok": false, "reason": "no_home_door"}
		var r_act: ValleyResidentActor = k.get_resident_actor(key)
		if r_act != null and is_instance_valid(r_act) and Vector2(r_act.current_anchor_pos.x - door_w.x, r_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
			var payload := {
				"kind": "personal_duty",
				"duty": "",
				"sub_kind": "enter_venue:%s:%s" % [best_hid, best_cap],
				"home_id": best_hid,
				"capability": best_cap,
				"control_gen": k.autonomy.get_control_gen(key),
				"stand_pos": door_w,
				"face_pos": door_w + Vector3(0.0, 0.0, -1.0),
				"reach_m": 1.2,
			}
			var walk_r: Dictionary = k.command_resident_walk(key, door_w, false, "autonomy", payload, {"personal_duty": "enter_venue", "home_id": best_hid})
			if not bool(walk_r.get("ok", false)):
				return {"ok": false, "reason": String(walk_r.get("reason", "unreachable"))}
			_venue_visit_cd[key] = VENUE_VISIT_COOLDOWN_SEC
			return {"ok": true, "dispatched": true, "cid": key, "home_id": best_hid, "capability": best_cap}

	return _complete_enter_venue(k, key, best_hid, best_cap, force)


func on_duty_aborted(cid: String, act: Dictionary) -> void:
	release_duty_target(String(act.get("target_key", "")), cid, int(act.get("claim_token", -1)))


# =============================================================================
# Phase 3D: All-Resident Autonomous Socialization (Zero Affinity, Zero Prose)
# =============================================================================
static func shared_hobbies(st_a: IsleResidentState, st_b: IsleResidentState) -> Array[String]:
	var out: Array[String] = []
	if st_a == null or st_b == null:
		return out
	for h in st_a.hobbies:
		var hs := String(h)
		if st_b.hobbies.has(hs) and not out.has(hs):
			out.append(hs)
	return out


static func has_recent_shared_fact(k: Node, cid_a: String, cid_b: String) -> bool:
	if k == null or k.get("villagers") == null or k.villagers.life == null:
		return false
	for entry in k.villagers.life.recent(cid_a, 24):
		var parts: Array = (entry as Dictionary).get("participants", []) as Array
		if parts.has(cid_a) and parts.has(cid_b):
			return true
	return false


func _is_safe_lateral_cell(k: Node, pos: Vector3, ref_height: int) -> bool:
	var cc := TileMapData.world_to_cell(pos.x, pos.z)
	if not k.tile_map.in_bounds(cc.x, cc.y):
		return false
	if not k.tile_map.get_walkable_land(cc.x, cc.y):
		return false
	if k.tile_map.get_height(cc.x, cc.y) != ref_height:
		return false
	if k.get("tile_nav") != null and not k.tile_nav.is_walkable(cc.x, cc.y):
		return false
	var pl: Dictionary = k.tile_map.get_placement_at(cc.x, cc.y)
	if not pl.is_empty() and bool(pl.get("blocking", true)):
		return false
	return true


func _is_safe_from_other_actors(k: Node, pos: Vector3, ignore_a: ValleyResidentActor, ignore_b: ValleyResidentActor) -> bool:
	const PEER_CLEARANCE_SQ: float = 0.85 * 0.85
	if k == null:
		return true
	if k.get("player_actor") != null and is_instance_valid(k.player_actor) and k.player_actor != ignore_a and k.player_actor != ignore_b and bool(k.player_actor.visible):
		var dp: Vector3 = k.player_actor.current_anchor_pos
		if Vector2(dp.x - pos.x, dp.z - pos.z).length_squared() < PEER_CLEARANCE_SQ:
			return false
	if k.get("world_props") != null and k.world_props.get("_npc_actors") is Dictionary:
		for av in (k.world_props.get("_npc_actors") as Dictionary).values():
			var oa := av as ValleyResidentActor
			if oa == null or not is_instance_valid(oa) or not oa.visible or oa == ignore_a or oa == ignore_b:
				continue
			if Vector2(oa.current_anchor_pos.x - pos.x, oa.current_anchor_pos.z - pos.z).length_squared() < PEER_CLEARANCE_SQ:
				return false
	return true


func _is_safe_lateral_spot(k: Node, pos: Vector3, ref_height: int, ignore_a: ValleyResidentActor = null, ignore_b: ValleyResidentActor = null) -> bool:
	if k == null or k.tile_map == null:
		return false
	# Verify center, 0.40m body-radius perimeter, AND 3rd-resident clearance so actors never clip walls or neighbors.
	const BODY_CLEARANCE_M: float = 0.40
	for off in [
		Vector3.ZERO,
		Vector3(-BODY_CLEARANCE_M, 0.0, 0.0),
		Vector3(BODY_CLEARANCE_M, 0.0, 0.0),
		Vector3(0.0, 0.0, -BODY_CLEARANCE_M),
		Vector3(0.0, 0.0, BODY_CLEARANCE_M),
	]:
		if not _is_safe_lateral_cell(k, pos + off, ref_height):
			return false
	return _is_safe_from_other_actors(k, pos, ignore_a, ignore_b)


func _try_apply_safe_lateral_spacing(k: Node, act_a: ValleyResidentActor, act_b: ValleyResidentActor) -> bool:
	## Keeps outdoor peer social pairs laterally staggered (|Δx| >= 1.15m) without ever clipping into
	## walls, water, cliffs, blocking furniture, or a 3rd nearby actor.
	if act_a == null or act_b == null or k == null or k.tile_map == null:
		return false
	var pa := act_a.current_anchor_pos
	var pb := act_b.current_anchor_pos
	var dx := pb.x - pa.x
	if absf(dx) >= LATERAL_MIN_DX_M:
		return true
	if act_a.is_seated_or_seating() or act_b.is_seated_or_seating():
		return false
	var ca := TileMapData.world_to_cell(pa.x, pa.z)
	var cb := TileMapData.world_to_cell(pb.x, pb.z)
	var ha: int = int(k.tile_map.get_height(ca.x, ca.y)) if k.tile_map.in_bounds(ca.x, ca.y) else 0
	var hb: int = int(k.tile_map.get_height(cb.x, cb.y)) if k.tile_map.in_bounds(cb.x, cb.y) else 0
	var side := 1.0 if dx >= 0.0 else -1.0
	var half_need := (LATERAL_MIN_DX_M - absf(dx)) * 0.5 + 0.06
	var cand_a := Vector3(pa.x - side * half_need, 0.0, pa.z)
	var cand_b := Vector3(pb.x + side * half_need, 0.0, pb.z)
	if _is_safe_lateral_spot(k, cand_a, ha, act_a, act_b) and _is_safe_lateral_spot(k, cand_b, hb, act_a, act_b):
		cand_a.y = k.tile_map.world_surface_y(cand_a.x, cand_a.z)
		cand_b.y = k.tile_map.world_surface_y(cand_b.x, cand_b.z)
		act_a.current_anchor_pos = cand_a
		act_a.position = cand_a
		act_b.current_anchor_pos = cand_b
		act_b.position = cand_b
		return true
	# Fallback: shift one actor by the full clearance needed (only if destination is strictly walkable & unblocked)
	var full_need := (LATERAL_MIN_DX_M - absf(dx)) + 0.08
	for try_spec in [
		[act_b, pb, hb, pa.x + side * (LATERAL_MIN_DX_M + 0.06)],
		[act_b, pb, hb, pa.x - side * (LATERAL_MIN_DX_M + 0.06)],
		[act_a, pa, ha, pb.x - side * (LATERAL_MIN_DX_M + 0.06)],
		[act_a, pa, ha, pb.x + side * (LATERAL_MIN_DX_M + 0.06)],
	]:
		var tgt := try_spec[0] as ValleyResidentActor
		var orig := try_spec[1] as Vector3
		var ref_h := int(try_spec[2])
		var cand_x := float(try_spec[3])
		if absf(cand_x - orig.x) > full_need + LATERAL_MIN_DX_M:
			continue
		var cand := Vector3(cand_x, 0.0, orig.z)
		if _is_safe_lateral_spot(k, cand, ref_h, act_a, act_b):
			cand.y = k.tile_map.world_surface_y(cand.x, cand.z)
			tgt.current_anchor_pos = cand
			tgt.position = cand
			return true
	return false


func try_peer_encounter(k: Node, cid_a: String, cid_b: String, force: bool = false) -> Dictionary:
	var a := cid_a.strip_edges().to_lower()
	var b := cid_b.strip_edges().to_lower()
	if a.is_empty() or b.is_empty() or a == b or not _world_writable(k):
		return {"ok": false, "reason": "invalid_pair"}
	var pk_ab := _pair_key(a, b)
	if not force and (_social_cd.has(pk_ab) or (k.autonomy != null and k.autonomy.has_method("has_recent_pair_social") and bool(k.autonomy.call("has_recent_pair_social", a, b)))):
		return {"ok": false, "reason": "cooldown"}
	if not force and (_bubble_guard_cd.has(a) or _bubble_guard_cd.has(b)):
		return {"ok": false, "reason": "bubble_protected"}
	if not force and (not _is_resident_autonomy_free(k, a, false) or not _is_resident_autonomy_free(k, b, false)):
		return {"ok": false, "reason": "not_free"}
	if k._is_resident_indoors(a) or k._is_resident_indoors(b):
		return {"ok": false, "reason": "indoors"}
	var act_a: ValleyResidentActor = k.get_resident_actor(a)
	var act_b: ValleyResidentActor = k.get_resident_actor(b)
	if act_a == null or act_b == null or not is_instance_valid(act_a) or not is_instance_valid(act_b) or not act_a.visible or not act_b.visible:
		return {"ok": false, "reason": "actor_missing"}
	var dist_ab := Vector2(act_a.current_anchor_pos.x - act_b.current_anchor_pos.x, act_a.current_anchor_pos.z - act_b.current_anchor_pos.z).length()
	if not force and dist_ab > PEER_SOCIAL_RADIUS_M:
		return {"ok": false, "reason": "too_far"}

	if not _try_apply_safe_lateral_spacing(k, act_a, act_b):
		return {"ok": false, "reason": "no_lateral_space"}
	act_a.end_driven_control()
	act_b.end_driven_control()
	act_a.face_towards_world_pos(act_b.current_anchor_pos, 3.2)
	act_b.face_towards_world_pos(act_a.current_anchor_pos, 3.2)
	act_a.trigger_greet_hop()
	act_b.trigger_greet_hop()
	var em_idx := absi(pk_ab.hash() + int(_sim_clock_s)) % PEER_EMOTES.size()
	var em_a := PEER_EMOTES[em_idx]
	var em_b := PEER_EMOTES[(em_idx + 1) % PEER_EMOTES.size()]
	# Offline controllable residents strictly use symbol-only pixel bubbles (ZERO prose text!).
	act_a.show_pixel_bubble(em_a, "", 2.8)
	act_b.show_pixel_bubble(em_b, "", 2.8)
	var st_ea: IsleResidentState = k.residents.get_resident(a) if k.get("residents") != null else null
	var st_eb: IsleResidentState = k.residents.get_resident(b) if k.get("residents") != null else null
	var soc_sc := maxf(Quirks.social_cooldown_scale(st_ea), Quirks.social_cooldown_scale(st_eb))
	var soc_cd_val := clampf(PEER_SOCIAL_COOLDOWN_SEC * soc_sc, 35.0, 130.0)
	_social_cd[pk_ab] = soc_cd_val
	if k.autonomy != null and k.autonomy.has_method("mark_pair_social_cd"):
		k.autonomy.call("mark_pair_social_cd", a, b, soc_cd_val)
	return {
		"ok": true,
		"pair": [a, b],
		"emotes": [em_a, em_b],
		"dx": absf(act_a.current_anchor_pos.x - act_b.current_anchor_pos.x),
	}


func try_peer_co_sit(k: Node, cid_a: String, cid_b: String, force: bool = false) -> Dictionary:
	## Seats two autonomous residents side-by-side on a shared outdoor bench or adjacent chairs (<= 6m).
	var a := cid_a.strip_edges().to_lower()
	var b := cid_b.strip_edges().to_lower()
	if a.is_empty() or b.is_empty() or a == b or not _world_writable(k) or k.autonomy == null or k.world_props == null:
		return {"ok": false, "reason": "invalid_pair"}
	if not force and (_bubble_guard_cd.has(a) or _bubble_guard_cd.has(b)):
		return {"ok": false, "reason": "bubble_protected"}
	if not force and (not _is_resident_autonomy_free(k, a, true) or not _is_resident_autonomy_free(k, b, true)):
		return {"ok": false, "reason": "not_free"}
	if k._is_resident_indoors(a) or k._is_resident_indoors(b):
		return {"ok": false, "reason": "indoors"}
	var act_a: ValleyResidentActor = k.get_resident_actor(a)
	var act_b: ValleyResidentActor = k.get_resident_actor(b)
	if act_a == null or act_b == null or not is_instance_valid(act_a) or not is_instance_valid(act_b) or not act_a.visible or not act_b.visible:
		return {"ok": false, "reason": "actor_missing"}
	var mid: Vector3 = (act_a.current_anchor_pos + act_b.current_anchor_pos) * 0.5
	var cands: Array[Dictionary] = k.autonomy._collect_outdoor_seat_candidates(a, mid, k.tile_map, k.tile_nav, k.db, k.world_props, 8.0)
	if cands.is_empty():
		return {"ok": false, "reason": "no_nearby_seat"}
	var first_c := cands[0]
	var pid_a := String(first_c["pid"])
	var seat_a := first_c["seat"] as Dictionary
	var seated_a := false
	if a == "clover":
		k._take_seat(seat_a, false, false)
		seated_a = true
	else:
		seated_a = k.autonomy.seat_resident_at_outdoor_socket(a, act_a, pid_a, seat_a, k.world_props, k.tile_map)
	if not seated_a:
		return {"ok": false, "reason": "seat_a_failed"}
	# Now find a second free socket (prefer same bench, else adjacent chair within 4m!)
	var seat_b: Dictionary = {}
	var pid_b := ""
	if pid_a == "plaza_garden_bench" and k.world_props.has_method("get_plaza_bench_info"):
		var pb_inf: Dictionary = k.world_props.call("get_plaza_bench_info") as Dictionary
		seat_b = k.autonomy.resolve_free_plaza_bench_seat(k.world_props.catalog, pb_inf, act_b.current_anchor_pos, b)
		if not seat_b.is_empty():
			pid_b = pid_a
	elif k.tile_map.placements.has(pid_a):
		seat_b = k.autonomy.resolve_free_outdoor_seat(k.db, k.world_props.catalog, k.tile_map, k.tile_map.placements[pid_a] as Dictionary, act_b.current_anchor_pos, b)
		if not seat_b.is_empty():
			pid_b = pid_a
	if seat_b.is_empty():
		var cands_b: Array[Dictionary] = k.autonomy._collect_outdoor_seat_candidates(b, mid, k.tile_map, k.tile_nav, k.db, k.world_props, 6.0)
		for cb in cands_b:
			var sp_b := cb["seat"] as Dictionary
			if not sp_b.is_empty():
				pid_b = String(cb["pid"])
				seat_b = sp_b
				break
	if seat_b.is_empty():
		if a == "clover":
			k._stand_up_if_seated(true, "clover")
		else:
			k.autonomy.stand_up_resident_if_seated(a, act_a, k.world_props, k.tile_map)
		return {"ok": false, "reason": "no_second_seat"}
	var seated_b := false
	if b == "clover":
		k._take_seat(seat_b, false, false)
		seated_b = true
	else:
		seated_b = k.autonomy.seat_resident_at_outdoor_socket(b, act_b, pid_b, seat_b, k.world_props, k.tile_map)
	if not seated_b:
		if a == "clover":
			k._stand_up_if_seated(true, "clover")
		else:
			k.autonomy.stand_up_resident_if_seated(a, act_a, k.world_props, k.tile_map)
		return {"ok": false, "reason": "seat_b_failed"}
	act_a.show_pixel_bubble("coffee", "", 2.6)
	act_b.show_pixel_bubble("happy", "", 2.6)
	_social_cd[_pair_key(a, b)] = PEER_SOCIAL_COOLDOWN_SEC
	return {"ok": true, "pair": [a, b], "pid_a": pid_a, "pid_b": pid_b}


func _find_surplus_shareable_food_slot(pk: IslePockets, db: Variant) -> int:
	if pk == null or db == null:
		return -1
	var total_edible := 0
	var first_valid := -1
	var best_stack := -1
	for i in range(pk.capacity):
		if i == pk.equipped_slot:
			continue
		var sd := pk.get_slot(i)
		if sd.is_empty() or Life.protected(sd):
			continue
		var iid := String(sd.get("id", ""))
		var cat := String(db.get_item_category(iid))
		var is_share_food := iid.begins_with("dish_") or iid == "custom_cooked_dish" or cat == "fruit"
		if not is_share_food or int(db.get_edible_stamina(iid)) <= 0:
			continue
		var qty := maxi(1, int(sd.get("qty", 1)))
		total_edible += qty
		if first_valid < 0:
			first_valid = i
		if qty >= 2 and best_stack < 0:
			best_stack = i
	if total_edible < 2:
		return -1
	return best_stack if best_stack >= 0 else first_valid


func try_share_food_between(k: Node, cid_a: String, cid_b: String, force: bool = false) -> Dictionary:
	## Atomically transfers exactly 1 unlocked surplus dish/fruit from A to B (1:1 conservation,
	## zero affinity score, symbol-only reaction bubbles, objective journal record).
	var a := cid_a.strip_edges().to_lower()
	var b := cid_b.strip_edges().to_lower()
	if a.is_empty() or b.is_empty() or a == b or not _world_writable(k) or k.db == null:
		return {"ok": false, "reason": "invalid_pair"}
	var pk_ab := _pair_key(a, b)
	if not force and _share_cd.has(pk_ab):
		return {"ok": false, "reason": "cooldown"}
	if not force and (not _is_resident_autonomy_free(k, a, false) or not _is_resident_autonomy_free(k, b, false)):
		return {"ok": false, "reason": "not_free"}
	if not _is_resident_awake(k, a) or not _is_resident_awake(k, b):
		return {"ok": false, "reason": "sleeping"}
	var st_a: IsleResidentState = k.residents.get_resident(a)
	var st_b: IsleResidentState = k.residents.get_resident(b)
	var pk_a: IslePockets = k.get_resident_pockets(a)
	var pk_b: IslePockets = k.get_resident_pockets(b)
	if st_a == null or st_b == null or pk_a == null or pk_b == null:
		return {"ok": false, "reason": "missing_resident"}
	var bd_b: Variant = k.villagers.life if b == "clover" else k.get_resident_body(b)
	var share_thr := Quirks.share_food_recipient_fullness(st_a)
	var b_hungry := bd_b != null and float(bd_b.fullness) <= share_thr
	var same_hobby := not shared_hobbies(st_a, st_b).is_empty()
	if not force and not b_hungry and not same_hobby:
		return {"ok": false, "reason": "no_share_reason"}
	var slot_idx := _find_surplus_shareable_food_slot(pk_a, k.db)
	if slot_idx < 0:
		return {"ok": false, "reason": "no_surplus_food"}
	var src := pk_a.get_slot(slot_idx)
	var iid := String(src.get("id", ""))
	var dur := int(src.get("durability", -1))
	var variant := String(src.get("variant", ""))
	var have := maxi(1, int(src.get("qty", 1)))
	var src_meta: Dictionary = (src.get("meta", {}) as Dictionary) if (src.get("meta") is Dictionary) else {}
	var split := FoodEcology.pop_fifo_fresh_meta(iid, src_meta, have, 1, k.db)
	var taken_meta: Dictionary = (split.get("taken_meta", src_meta) as Dictionary).duplicate(true)
	if not pk_b.can_add(iid, 1, variant, taken_meta):
		return {"ok": false, "reason": "recipient_pocket_full"}

	var res: Dictionary = k.session.commit_op(a, "peer_share_food", func() -> Dictionary:
		var live_src := pk_a.get_slot(slot_idx)
		if live_src.is_empty() or String(live_src.get("id", "")) != iid or Life.protected(live_src):
			return {"ok": false, "reason": "slot_changed"}
		var live_have := maxi(1, int(live_src.get("qty", 1)))
		var live_meta: Dictionary = (live_src.get("meta", {}) as Dictionary) if (live_src.get("meta") is Dictionary) else {}
		var sp_now := FoodEcology.pop_fifo_fresh_meta(iid, live_meta, live_have, 1, k.db)
		var take_m: Dictionary = (sp_now.get("taken_meta", live_meta) as Dictionary).duplicate(true)
		var rem_m: Dictionary = (sp_now.get("remain_meta", live_meta) as Dictionary).duplicate(true)
		if not pk_b.can_add(iid, 1, variant, take_m):
			return {"ok": false, "reason": "recipient_pocket_full"}
		var rm_r := pk_a.remove_slot(slot_idx, 1)
		if not bool(rm_r.get("ok", false)):
			return rm_r
		if live_have > 1:
			var after_s := pk_a.get_slot(slot_idx)
			if not after_s.is_empty() and String(after_s.get("id", "")) == iid:
				after_s["meta"] = rem_m
				pk_a.edit_slots()[slot_idx] = after_s
		var add_r := pk_b.add_item(iid, 1, dur, variant, take_m)
		if not bool(add_r.get("ok", false)):
			return add_r
		var nm_a := String(k.get_resident_display_name(a))
		var nm_b := String(k.get_resident_display_name(b))
		var item_nm := String(k.db.get_item_name(iid))
		k.villagers.life.record(k, "share_food", "%s把%s分给了%s" % [nm_a, item_nm, nm_b], {"from": a, "to": b, "item_id": iid, "qty": 1}, [a, b])
		return {"ok": true, "from": a, "to": b, "item_id": iid, "qty": 1}
	, "", {}, false, PackedStringArray(["residents", "villagers"]))

	if bool(res.get("ok", false)):
		_share_cd[pk_ab] = SHARE_FOOD_COOLDOWN_SEC * Quirks.share_food_cooldown_scale(st_a)
		_social_cd[pk_ab] = PEER_SOCIAL_COOLDOWN_SEC * Quirks.social_cooldown_scale(st_a)
		_bubble_guard_cd[a] = SHARE_BUBBLE_GUARD_SEC
		_bubble_guard_cd[b] = SHARE_BUBBLE_GUARD_SEC
		var act_a: ValleyResidentActor = k.get_resident_actor(a)
		var act_b: ValleyResidentActor = k.get_resident_actor(b)
		if act_a != null and act_b != null and is_instance_valid(act_a) and is_instance_valid(act_b):
			if not k._is_resident_indoors(a) and not k._is_resident_indoors(b):
				_try_apply_safe_lateral_spacing(k, act_a, act_b)
			act_a.face_towards_world_pos(act_b.current_anchor_pos, 3.2)
			act_b.face_towards_world_pos(act_a.current_anchor_pos, 3.2)
			act_a.play_tool_action("present_item", act_b.current_anchor_pos)
			# Strictly symbol-only bubbles (ZERO offline prose!)
			act_a.show_pixel_bubble("happy", "", 2.6)
			act_b.show_pixel_bubble("heart", "", 2.6)
	return res


func _complete_enter_visit(k: Node, guest: String, host: String, hid: String, skip_dist_check: bool) -> Dictionary:
	if guest.is_empty() or hid.is_empty() or k.get("indoor_world") == null or k.get("homes") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if k._is_resident_indoors(guest):
		return {"ok": false, "reason": "location_mismatch"}
	var h_obj: IsleHome = k.homes.get_home(hid)
	if h_obj == null or int(h_obj.stage) < 1 or (h_obj.renovation != null and h_obj.renovation.is_under_construction()):
		return {"ok": false, "reason": "home_unavailable"}
	if not host.is_empty():
		if not k.indoor_world.is_in_room(host, hid, "main") or not _is_resident_awake(k, host):
			return {"ok": false, "reason": "host_left_or_sleeping"}
		if String(k.get_resident_home_id(host)).strip_edges() != hid:
			return {"ok": false, "reason": "host_not_home_owner"}
	var g_act: ValleyResidentActor = k.get_resident_actor(guest)
	if not skip_dist_check:
		var door_w := _resolve_home_front_door_pos(k, hid)
		if not door_w.is_finite() or g_act == null or not is_instance_valid(g_act):
			return {"ok": false, "reason": "door_unreachable"}
		if Vector2(g_act.current_anchor_pos.x - door_w.x, g_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
			return {"ok": false, "reason": "too_far_from_door"}
	var ent: Dictionary = k.indoor_world.enter_home_for(k, guest, hid, "main", "front", true)
	if not bool(ent.get("ok", false)):
		return ent
	k.indoor_world.sit_for(k, guest, "", -1, "sit", "", false)
	if g_act != null and is_instance_valid(g_act) and g_act.visible:
		g_act.show_pixel_bubble("happy", "", 2.6)
	_visit_cd[guest] = HOME_VISIT_COOLDOWN_SEC
	_active_neighbor_visits[guest] = {"home_id": hid, "until_s": _sim_clock_s + 45.0}
	return {"ok": true, "guest": guest, "host": host, "home_id": hid}


func try_neighbor_home_visit(k: Node, cid_guest: String, cid_host: String, force: bool = false) -> Dictionary:
	var guest := cid_guest.strip_edges().to_lower()
	var host := cid_host.strip_edges().to_lower()
	if guest.is_empty() or host.is_empty() or guest == host or not _world_writable(k) or k.indoor_world == null:
		return {"ok": false, "reason": "invalid_pair"}
	if not force and _visit_cd.has(guest):
		return {"ok": false, "reason": "cooldown"}
	if not force and not _is_resident_autonomy_free(k, guest, true):
		return {"ok": false, "reason": "guest_not_free"}
	if not force and _is_partner_on_cabin_duty(k, guest):
		return {"ok": false, "reason": "partner_cabin_duty"}
	if k._is_resident_indoors(guest) or not k.indoor_world.is_indoors(host):
		return {"ok": false, "reason": "location_mismatch"}
	if not _is_resident_awake(k, host):
		return {"ok": false, "reason": "host_sleeping"}
	var hid := String(k.indoor_world.get_home_id(host))
	var rid := String(k.indoor_world.get_room_id(host))
	if hid.is_empty() or rid != "main":
		return {"ok": false, "reason": "not_main_room"}
	if String(k.get_resident_home_id(host)).strip_edges() != hid:
		return {"ok": false, "reason": "host_not_home_owner"}
	if not force:
		var door_w := _resolve_home_front_door_pos(k, hid)
		if not door_w.is_finite():
			return {"ok": false, "reason": "no_home_door"}
		var g_act: ValleyResidentActor = k.get_resident_actor(guest)
		if g_act != null and is_instance_valid(g_act) and Vector2(g_act.current_anchor_pos.x - door_w.x, g_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
			var payload := {
				"kind": "personal_duty",
				"duty": "",
				"sub_kind": "enter_visit:" + hid,
				"home_id": hid,
				"host": host,
				"control_gen": k.autonomy.get_control_gen(guest),
				"stand_pos": door_w,
				"face_pos": door_w + Vector3(0.0, 0.0, -1.0),
				"reach_m": 1.2,
			}
			var walk_r: Dictionary = k.command_resident_walk(guest, door_w, false, "autonomy", payload, {"personal_duty": "enter_visit", "home_id": hid})
			if not bool(walk_r.get("ok", false)):
				return {"ok": false, "reason": String(walk_r.get("reason", "unreachable"))}
			_visit_cd[guest] = HOME_VISIT_COOLDOWN_SEC
			return {"ok": true, "dispatched": true, "guest": guest, "host": host, "home_id": hid}
	return _complete_enter_visit(k, guest, host, hid, force)


func _tick_peer_socialization(k: Node, cids: Array[String]) -> void:
	if cids.size() < 2:
		return
	var outdoor_free: Array[String] = []
	var indoor_hosts: Array[String] = []
	for cid in cids:
		if k.indoor_world != null and k.indoor_world.is_indoors(cid) and _is_resident_awake(k, cid) and k.indoor_world.get_room_id(cid) == "main":
			if String(k.get_resident_home_id(cid)).strip_edges() == String(k.indoor_world.get_home_id(cid)):
				indoor_hosts.append(cid)
			continue
		if _is_resident_autonomy_free(k, cid, false) and not k._is_resident_indoors(cid):
			outdoor_free.append(cid)

	# 1. Outdoor peer pairs (prioritizing shared hobbies or recent shared facts)
	var pairs: Array[Dictionary] = []
	for i in range(outdoor_free.size()):
		var a := outdoor_free[i]
		var act_a: ValleyResidentActor = k.get_resident_actor(a)
		if act_a == null or not is_instance_valid(act_a) or not act_a.visible:
			continue
		var st_a: IsleResidentState = k.residents.get_resident(a)
		for j in range(i + 1, outdoor_free.size()):
			var b := outdoor_free[j]
			var act_b: ValleyResidentActor = k.get_resident_actor(b)
			if act_b == null or not is_instance_valid(act_b) or not act_b.visible:
				continue
			var d := Vector2(act_a.current_anchor_pos.x - act_b.current_anchor_pos.x, act_a.current_anchor_pos.z - act_b.current_anchor_pos.z).length()
			if d > PEER_SOCIAL_RADIUS_M:
				continue
			var st_b: IsleResidentState = k.residents.get_resident(b)
			var match_score := (2 if not shared_hobbies(st_a, st_b).is_empty() else 0) + (1 if has_recent_shared_fact(k, a, b) else 0)
			pairs.append({"a": a, "b": b, "prio": match_score, "d": d})
	pairs.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["prio"]) != int(y["prio"]):
			return int(x["prio"]) > int(y["prio"])
		return float(x["d"]) < float(y["d"])
	)
	for pr in pairs:
		var a := String(pr["a"])
		var b := String(pr["b"])
		var sh_r := try_share_food_between(k, a, b, false)
		if not bool(sh_r.get("ok", false)):
			sh_r = try_share_food_between(k, b, a, false)
		if bool(sh_r.get("ok", false)):
			return
		var enc_r := try_peer_encounter(k, a, b, false)
		if bool(enc_r.get("ok", false)):
			if int(pr["prio"]) > 0:
				try_peer_co_sit(k, a, b, false)
			return

	# 2. Neighbor home drop-in visit (low frequency)
	if not indoor_hosts.is_empty() and not outdoor_free.is_empty():
		var host := indoor_hosts[0]
		for guest in outdoor_free:
			if guest == host or _visit_cd.has(guest):
				continue
			var vr := try_neighbor_home_visit(k, guest, host, false)
			if bool(vr.get("ok", false)):
				return


# =============================================================================
# Offline Perfection Pillar 1: Non-Hero Real Home Sleep, Morning Wake & Homebody Stay
# =============================================================================
func _slept_tonight_resident(k: Node, cid: String, st: IsleResidentState) -> bool:
	if k == null or k.get("clock") == null or k.get("villagers") == null or k.villagers.life == null:
		return false
	var dt: Dictionary = k.clock.get_datetime()
	var bed_hr := Quirks.bedtime(st)
	var since: int = int(k.clock.get_effective_utc_sec()) - (posmod(int(dt.get("hour", 0)) - bed_hr, 24) * 3600 + int(dt.get("minute", 0)) * 60 + int(dt.get("second", 0)))
	for fact_v in k.villagers.life.recent(cid, 16):
		if fact_v is Dictionary:
			var fact := fact_v as Dictionary
			if String(fact.get("kind", "")) == "sleep" and int(fact.get("time", 0)) >= since:
				return true
	return false


func _resolve_built_personal_home_id(k: Node, st: IsleResidentState) -> String:
	if k == null or st == null or k.get("homes") == null:
		return ""
	var hid := String(st.home_id).strip_edges()
	if hid.is_empty() or hid == "home_partner_cabin":
		return ""
	var h_obj: IsleHome = k.homes.get_home(hid)
	if h_obj == null or int(h_obj.stage) < 1:
		return ""
	if h_obj.renovation != null and h_obj.renovation.is_under_construction():
		return ""
	return hid


func try_go_home_sleep_or_rest(k: Node, cid: String, force: bool = false) -> Dictionary:
	## Walks non-hero playable residents home to their bound bed at bedtime or when exhausted.
	var key := cid.strip_edges().to_lower()
	if key.is_empty() or key == "clover" or not _world_writable(k) or k.get("residents") == null or k.get("indoor_world") == null or k.get("clock") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if not force and not _is_resident_autonomy_free(k, key, false):
		return {"ok": false, "reason": "not_free"}
	if force and (not k.is_playable_resident(key) or k.autonomy == null or k.autonomy.get_owner(key) != "autonomy" or not _is_resident_awake(k, key)):
		return {"ok": false, "reason": "not_autonomy"}
	var st: IsleResidentState = k.residents.get_resident(key)
	var bd: Variant = k.get_resident_body(key)
	if st == null or bd == null or String(bd.mode) != "awake":
		return {"ok": false, "reason": "not_awake"}
	var own_hid := _resolve_built_personal_home_id(k, st)
	if own_hid.is_empty():
		return {"ok": false, "reason": "no_built_home"}
	var hr: int = int(k.clock.get_datetime().get("hour", 10))
	var is_night := Quirks.is_night(st, hr)
	var slept_tonight := _slept_tonight_resident(k, key, st)
	var bed_thr := Quirks.bedtime_energy_threshold(st)
	var hours_past_bed := posmod(hr - Quirks.bedtime(st), 24)
	var wants_sleep := is_night and not slept_tonight and (float(bd.energy) < bed_thr or hours_past_bed >= 1 or force)
	var wants_nap := (not is_night) and (float(bd.energy) <= Life.TIRED or force)
	if not wants_sleep and not wants_nap:
		return {"ok": false, "reason": "not_tired"}
	var mode := "sleep" if (wants_sleep or (force and is_night)) else "rest"

	# If currently inside a DIFFERENT building (venue / neighbor visit), exit cleanly first.
	if k.indoor_world.is_indoors(key) and String(k.indoor_world.get_home_id(key)) != own_hid:
		_active_neighbor_visits.erase(key)
		_indoor_vignette_state.erase(key)
		k.indoor_world.exit_home_for(k, key, false)

	if not force and not k.indoor_world.is_in_home(key, own_hid):
		var door_w := _resolve_home_front_door_pos(k, own_hid)
		if not door_w.is_finite():
			_sleep_walk_cd[key] = SLEEP_WALK_RETRY_CD_SEC
			return {"ok": false, "reason": "no_home_door"}
		var r_act: ValleyResidentActor = k.get_resident_actor(key)
		if r_act != null and is_instance_valid(r_act) and Vector2(r_act.current_anchor_pos.x - door_w.x, r_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
			var payload := {
				"kind": "personal_duty",
				"duty": "",
				"sub_kind": "go_home_sleep:%s:%s" % [own_hid, mode],
				"home_id": own_hid,
				"sleep_mode": mode,
				"control_gen": k.autonomy.get_control_gen(key),
				"stand_pos": door_w,
				"face_pos": door_w + Vector3(0.0, 0.0, -1.0),
				"reach_m": 1.2,
			}
			var walk_r: Dictionary = k.command_resident_walk(key, door_w, false, "autonomy", payload, {"personal_duty": "go_home_sleep", "home_id": own_hid})
			if not bool(walk_r.get("ok", false)):
				_sleep_walk_cd[key] = SLEEP_WALK_RETRY_CD_SEC
				return {"ok": false, "reason": String(walk_r.get("reason", "unreachable"))}
			_sleep_walk_cd[key] = SLEEP_WALK_RETRY_CD_SEC
			return {"ok": true, "dispatched": true, "cid": key, "home_id": own_hid, "mode": mode}

	return _complete_go_home_rest(k, key, own_hid, mode, force)


func _complete_go_home_rest(k: Node, key: String, own_hid: String, mode: String, skip_dist_check: bool) -> Dictionary:
	if own_hid.is_empty() or k.get("homes") == null or k.get("indoor_world") == null:
		return {"ok": false, "reason": "world_unavailable"}
	var bd: Variant = k.get_resident_body(key)
	if bd == null or String(bd.mode) != "awake":
		return {"ok": false, "reason": "not_awake"}
	var h_obj: IsleHome = k.homes.get_home(own_hid)
	if h_obj == null or int(h_obj.stage) < 1 or (h_obj.renovation != null and h_obj.renovation.is_under_construction()):
		return {"ok": false, "reason": "home_unavailable"}
	var mode_req := "sleep" if mode == "sleep" else "rest"
	if not k.indoor_world.is_in_home(key, own_hid):
		if k.indoor_world.is_indoors(key):
			k.indoor_world.exit_home_for(k, key, false)
		if not skip_dist_check:
			var door_w := _resolve_home_front_door_pos(k, own_hid)
			var r_act: ValleyResidentActor = k.get_resident_actor(key)
			if not door_w.is_finite() or r_act == null or not is_instance_valid(r_act):
				return {"ok": false, "reason": "door_unreachable"}
			if Vector2(r_act.current_anchor_pos.x - door_w.x, r_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
				return {"ok": false, "reason": "too_far_from_door"}
		var ent_r: Dictionary = k.indoor_world.enter_home_for(k, key, own_hid, "main", "front", true)
		if not bool(ent_r.get("ok", false)):
			return ent_r

	# Try current room first, then every unlocked room for a free bed
	var rest_r: Dictionary = k.indoor_world.rest_for(k, key, mode_req, "", -1, key)
	if not bool(rest_r.get("ok", false)):
		var cur_rid := String(k.indoor_world.get_room_id(key))
		for rid_v in h_obj.get_unlocked_rooms():
			var rid := String(rid_v)
			if rid == cur_rid:
				continue
			var r_items: Array = (h_obj.rooms.get(rid, {}) as Dictionary).get("items", []) as Array
			var has_bed := false
			for it_v in r_items:
				if it_v is Dictionary and k.db != null and k.db.item_has_tag(String((it_v as Dictionary).get("id", "")), "bed"):
					has_bed = true
					break
			if not has_bed:
				continue
			var sw_r: Dictionary = k.indoor_world.switch_room_for(k, key, rid)
			if bool(sw_r.get("ok", false)):
				rest_r = k.indoor_world.rest_for(k, key, mode_req, "", -1, key)
				if bool(rest_r.get("ok", false)):
					break
	var used_bed := bool(rest_r.get("ok", false))
	if not used_bed:
		# No free bed placed yet: rest safely indoors at home (zero sidewalk stall!)
		rest_r = k.session.commit_op(key, "rest", func() -> Dictionary:
			return bd.change_rest(k, mode_req, true, {}, key)
		, "", {}, false, PackedStringArray(["residents", "villagers"]))
		if not bool(rest_r.get("ok", false)):
			return rest_r
		if k.has_method("is_interior_active") and bool(k.call("is_interior_active")):
			k.indoor_world.sync_stage_residents(k)
	_active_neighbor_visits.erase(key)
	_indoor_vignette_state.erase(key)
	_auto_home_sleep_cids[key] = {"home_id": own_hid, "mode": mode_req, "wake_exit_at": -1.0}
	_sleep_dream_cd[key] = 8.4
	if k.get("ui_root") != null:
		k.ui_root.refresh_all_views()
	return {"ok": true, "cid": key, "home_id": own_hid, "mode": mode_req, "used_bed": used_bed, "bed": rest_r.get("bed", {})}


func _tick_auto_home_sleep_and_wake(k: Node, cids: Array[String], delta: float) -> void:
	if k == null or k.get("indoor_world") == null or k.get("clock") == null:
		return
	var hr: int = int(k.clock.get_datetime().get("hour", 10))
	var is_rain: bool = bool(k.is_currently_raining())
	var stage_active: bool = k.has_method("is_interior_active") and bool(k.call("is_interior_active"))
	var stg: Variant = k.get("_interior_stage") if stage_active else null

	for cid in cids:
		if cid == "clover":
			continue
		if k.autonomy == null or k.autonomy.get_owner(cid) != "autonomy":
			_auto_home_sleep_cids.erase(cid)
			continue
		var bd: Variant = k.get_resident_body(cid)
		var st: IsleResidentState = k.residents.get_resident(cid)
		if bd == null or st == null:
			_auto_home_sleep_cids.erase(cid)
			continue
		# Refresh dream wish cloud for sleeping residents visible on active indoor stage
		if String(bd.mode) != "awake" and k.indoor_world.is_indoors(cid):
			if not _sleep_dream_cd.has(cid):
				_sleep_dream_cd[cid] = 8.4
				if stage_active and stg != null and is_instance_valid(stg) and stg._indoor_npc_actors.has(cid):
					var act_sl: ValleyResidentActor = stg._indoor_npc_actors[cid] as ValleyResidentActor
					if act_sl != null and is_instance_valid(act_sl) and act_sl.visible:
						var temp_sl := Quirks.resolve_temperament(k.villagers, cid)
						var has_rod_sl := _find_resident_tool_slot(k, cid, "rod") >= 0
						var dream_em := Quirks.pick_sleep_dream_wish(temp_sl, is_rain, has_rod_sl, int(_sim_clock_s / 8.0))
						act_sl.show_pixel_bubble(dream_em, "", 7.2)
			continue
		# P0-1 fix: derive wake-and-exit from real persistent world state rather than volatile runtime map,
		# so reloading or player/Agent takeover+release NEVER traps a resident indoors forever!
		if cid == "starter_uchi":
			_auto_home_sleep_cids.erase(cid)
			continue
		var own_hid := _resolve_built_personal_home_id(k, st)
		if own_hid.is_empty() or not k.indoor_world.is_in_home(cid, own_hid):
			_auto_home_sleep_cids.erase(cid)
			continue
		if _active_neighbor_visits.has(cid):
			_auto_home_sleep_cids.erase(cid)
			continue
		if Quirks.is_night(st, hr):
			continue
		var srec: Dictionary = (_auto_home_sleep_cids.get(cid, {}) as Dictionary) if _auto_home_sleep_cids.has(cid) else {"home_id": own_hid, "wake_exit_at": -1.0}
		var exit_at := float(srec.get("wake_exit_at", -1.0))
		if exit_at < 0.0:
			srec["home_id"] = own_hid
			srec["wake_exit_at"] = _sim_clock_s + 2.5
			_auto_home_sleep_cids[cid] = srec
			continue
		if _sim_clock_s < exit_at:
			continue
		_auto_home_sleep_cids.erase(cid)
		_indoor_vignette_state.erase(cid)
		k.indoor_world.clear_indoor_prop_for(k, cid)
		var ex_r: Dictionary = k.indoor_world.exit_home_for(k, cid, false)
		if bool(ex_r.get("ok", false)):
			var act_out: ValleyResidentActor = k.get_resident_actor(cid)
			if act_out != null and is_instance_valid(act_out) and act_out.visible:
				act_out.play_tool_action("stretch_yawn")
				act_out.show_pixel_bubble("happy", "", 2.4)


func try_homebody_stay(k: Node, cid: String, force: bool = false) -> Dictionary:
	## Homebody (恋家) or rainy-day residents occasionally walk home for cozy indoor hobbies.
	var key := cid.strip_edges().to_lower()
	if key.is_empty() or key == "clover" or not _world_writable(k) or k.get("residents") == null or k.get("indoor_world") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if not force and not _is_resident_autonomy_free(k, key, true):
		return {"ok": false, "reason": "not_free"}
	if k._is_resident_indoors(key):
		return {"ok": false, "reason": "already_indoors"}
	var st: IsleResidentState = k.residents.get_resident(key)
	var own_hid := _resolve_built_personal_home_id(k, st)
	if own_hid.is_empty():
		return {"ok": false, "reason": "no_built_home"}
	if not force:
		var door_w := _resolve_home_front_door_pos(k, own_hid)
		if not door_w.is_finite():
			return {"ok": false, "reason": "no_home_door"}
		var r_act: ValleyResidentActor = k.get_resident_actor(key)
		if r_act != null and is_instance_valid(r_act) and Vector2(r_act.current_anchor_pos.x - door_w.x, r_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
			var payload := {
				"kind": "personal_duty",
				"duty": "",
				"sub_kind": "homebody_stay:" + own_hid,
				"home_id": own_hid,
				"control_gen": k.autonomy.get_control_gen(key),
				"stand_pos": door_w,
				"face_pos": door_w + Vector3(0.0, 0.0, -1.0),
				"reach_m": 1.2,
			}
			var walk_r: Dictionary = k.command_resident_walk(key, door_w, false, "autonomy", payload, {"personal_duty": "homebody_stay", "home_id": own_hid})
			if not bool(walk_r.get("ok", false)):
				return {"ok": false, "reason": String(walk_r.get("reason", "unreachable"))}
			return {"ok": true, "dispatched": true, "cid": key, "home_id": own_hid}
	return _complete_homebody_stay(k, key, own_hid, force)


func _complete_homebody_stay(k: Node, key: String, own_hid: String, skip_dist_check: bool) -> Dictionary:
	if own_hid.is_empty() or k.get("homes") == null or k.get("indoor_world") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if k._is_resident_indoors(key):
		return {"ok": false, "reason": "already_indoors"}
	var h_obj: IsleHome = k.homes.get_home(own_hid)
	if h_obj == null or int(h_obj.stage) < 1 or (h_obj.renovation != null and h_obj.renovation.is_under_construction()):
		return {"ok": false, "reason": "home_unavailable"}
	if not skip_dist_check:
		var door_w := _resolve_home_front_door_pos(k, own_hid)
		var r_act: ValleyResidentActor = k.get_resident_actor(key)
		if not door_w.is_finite() or r_act == null or not is_instance_valid(r_act):
			return {"ok": false, "reason": "door_unreachable"}
		if Vector2(r_act.current_anchor_pos.x - door_w.x, r_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
			return {"ok": false, "reason": "too_far_from_door"}
	var ent: Dictionary = k.indoor_world.enter_home_for(k, key, own_hid, "main", "front", true)
	if not bool(ent.get("ok", false)):
		return ent
	var st: IsleResidentState = k.residents.get_resident(key)
	var dwell := clampf(56.0 * Quirks.seat_duration_scale(st) * Quirks.focus_duration_scale(st), 42.0, 110.0)
	_active_neighbor_visits[key] = {"home_id": own_hid, "until_s": _sim_clock_s + dwell}
	_indoor_vignette_state[key] = {"cd": 1.5, "kind": "", "uid": "", "item_id": "", "last_kind": "", "focus": Vector3.INF}
	return {"ok": true, "cid": key, "home_id": own_hid, "dwell_s": dwell}


# =============================================================================
# Offline Perfection Pillar 4A: Seated Dining Meal Arc (Player Diner or Own Home)
# =============================================================================
func _has_any_pocket_or_fridge_meal(k: Node, cid: String) -> bool:
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk != null and k.db != null:
		for i in range(pk.capacity):
			if i == pk.equipped_slot:
				continue
			var sd := pk.get_slot(i)
			if sd.is_empty() or Life.protected(sd):
				continue
			var iid := String(sd.get("id", ""))
			if iid == "spoiled_food":
				continue
			var md: Dictionary = (sd.get("meta", {}) as Dictionary) if (sd.get("meta") is Dictionary) else {}
			if md.has("gift_to"):
				continue
			if int(k.db.get_edible_stamina(iid)) > 0 and int(k.db.get_item(iid).get("max_sips", 0)) <= 1:
				return true
	var homes := HomesteadStorage.collect_player_homes(k.homes, k.home)
	for h_v in homes:
		var h_obj := h_v as IsleHome
		if h_obj == null:
			continue
		for ft_v in h_obj.fridge_items:
			if not (ft_v is Dictionary):
				continue
			var ft := ft_v as Dictionary
			if ft.is_empty() or Life.protected(ft):
				continue
			var fiid := String(ft.get("id", ""))
			if fiid == "spoiled_food":
				continue
			if (fiid.begins_with("dish_") or fiid == "custom_cooked_dish" or String(k.db.get_item_category(fiid)) == "fruit") and int(k.db.get_edible_stamina(fiid)) > 0:
				return true
	return false


func try_seated_meal(k: Node, cid: String, force: bool = false) -> Dictionary:
	## Hungry non-hero resident prefers walking to a player dining venue or own home to sit down and eat!
	var key := cid.strip_edges().to_lower()
	if key.is_empty() or key == "clover" or not _world_writable(k) or k.get("residents") == null or k.get("homes") == null or k.get("indoor_world") == null or k.get("db") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if not force and not _is_resident_autonomy_free(k, key, false):
		return {"ok": false, "reason": "not_free"}
	if not force and _is_partner_on_cabin_duty(k, key):
		return {"ok": false, "reason": "partner_cabin_duty"}
	if force and (not k.is_playable_resident(key) or k.autonomy == null or k.autonomy.get_owner(key) != "autonomy" or not _is_resident_awake(k, key)):
		return {"ok": false, "reason": "not_autonomy"}
	var st: IsleResidentState = k.residents.get_resident(key)
	var bd: Variant = k.get_resident_body(key)
	if st == null or bd == null or String(bd.mode) != "awake":
		return {"ok": false, "reason": "not_awake"}
	if not force and float(bd.fullness) > Quirks.hungry_seek_threshold(st):
		return {"ok": false, "reason": "not_hungry"}

	var own_hid := _resolve_built_personal_home_id(k, st)
	var has_food_stock := _has_any_pocket_or_fridge_meal(k, key)
	var wl_m: IsleWallet = k.get_resident_wallet(key)
	var pk_m: IslePockets = k.get_resident_pockets(key)
	var cl_m: Closet = k.get_resident_closet(key)
	var day_key_m: int = k.clock.get_current_day_key() if k.get("clock") != null else 0
	var shop_k_m := "%d|%s" % [day_key_m, key]
	var can_buy_meal_today := (not _is_hosting_home(k)) and (force or (int(_shop_day_count.get(shop_k_m, 0)) < 1 and st.last_auto_shop_day != day_key_m))
	var best_hid := ""
	var best_is_venue := false
	var best_score := -1

	# 1. Prefer vacant player dining venues ONLY when resident can actually eat there (has food OR can buy an edible dish)
	for hid in k.homes.list_player_home_ids():
		var h_obj: IsleHome = k.homes.get_home(hid)
		if h_obj == null or int(h_obj.stage) < 1 or (h_obj.renovation != null and h_obj.renovation.is_under_construction()):
			continue
		var sem: Dictionary = VenueSemantics.inspect_home(h_obj, k.db, k.residents, hid, k.tile_map)
		var caps: Array = sem.get("capabilities", []) as Array
		var seats := int(sem.get("seat_count", 0))
		if hid != own_hid and caps.has("dining") and seats > 0:
			var can_buy_here := false
			if can_buy_meal_today and wl_m != null and pk_m != null and cl_m != null:
				var comm_d: Dictionary = PlayerCommerce.collect_venue_listings(hid, k.homes, k.tile_map, k.db, k.get("ugc_registry"))
				can_buy_here = not _pick_matching_player_listing(k, key, comm_d.get("listings", []) as Array, st, wl_m, pk_m, cl_m, true).is_empty()
			if not has_food_stock and not can_buy_here:
				continue
			var sc := (20 if not bool(sem.get("is_residential", true)) else 8) + seats + (12 if can_buy_here else 0)
			if sc > best_score:
				best_score = sc
				best_hid = hid
				best_is_venue = true
	# 2. Fallback to own built home with seats when food is available
	if best_hid.is_empty() and not own_hid.is_empty() and has_food_stock:
		best_hid = own_hid
		best_is_venue = false
	if best_hid.is_empty():
		_meal_seek_cd[key] = MEAL_SEEK_COOLDOWN_SEC
		return {"ok": false, "reason": "no_dining_destination"}

	if k.indoor_world.is_in_home(key, best_hid):
		return _complete_seated_meal(k, key, best_hid, best_is_venue, true)

	if not force:
		if k.indoor_world.is_indoors(key):
			k.indoor_world.exit_home_for(k, key, false)
		var door_w := _resolve_home_front_door_pos(k, best_hid)
		if not door_w.is_finite():
			_meal_seek_cd[key] = MEAL_SEEK_COOLDOWN_SEC
			return {"ok": false, "reason": "no_home_door"}
		var r_act: ValleyResidentActor = k.get_resident_actor(key)
		if r_act != null and is_instance_valid(r_act) and Vector2(r_act.current_anchor_pos.x - door_w.x, r_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
			var sub_k := ("dine_at_venue:" if best_is_venue else "dine_at_home:") + best_hid
			var payload := {
				"kind": "personal_duty",
				"duty": "",
				"sub_kind": sub_k,
				"home_id": best_hid,
				"control_gen": k.autonomy.get_control_gen(key),
				"stand_pos": door_w,
				"face_pos": door_w + Vector3(0.0, 0.0, -1.0),
				"reach_m": 1.2,
			}
			var walk_r: Dictionary = k.command_resident_walk(key, door_w, false, "autonomy", payload, {"personal_duty": "seated_meal", "home_id": best_hid})
			if not bool(walk_r.get("ok", false)):
				_meal_seek_cd[key] = MEAL_SEEK_COOLDOWN_SEC
				return {"ok": false, "reason": String(walk_r.get("reason", "unreachable"))}
			_meal_seek_cd[key] = MEAL_SEEK_COOLDOWN_SEC
			return {"ok": true, "dispatched": true, "cid": key, "home_id": best_hid, "is_venue": best_is_venue}

	return _complete_seated_meal(k, key, best_hid, best_is_venue, force)


func _complete_seated_meal(k: Node, key: String, hid: String, is_venue: bool, skip_dist_check: bool) -> Dictionary:
	if hid.is_empty() or k.get("homes") == null or k.get("indoor_world") == null:
		return {"ok": false, "reason": "world_unavailable"}
	var h_obj: IsleHome = k.homes.get_home(hid)
	if h_obj == null or int(h_obj.stage) < 1 or (h_obj.renovation != null and h_obj.renovation.is_under_construction()):
		return {"ok": false, "reason": "home_unavailable"}
	if not k.indoor_world.is_in_home(key, hid):
		if k.indoor_world.is_indoors(key):
			k.indoor_world.exit_home_for(k, key, false)
		if not skip_dist_check:
			var door_w := _resolve_home_front_door_pos(k, hid)
			var r_act: ValleyResidentActor = k.get_resident_actor(key)
			if not door_w.is_finite() or r_act == null or not is_instance_valid(r_act):
				return {"ok": false, "reason": "door_unreachable"}
			if Vector2(r_act.current_anchor_pos.x - door_w.x, r_act.current_anchor_pos.z - door_w.z).length() > DOOR_APPROACH_MAX_DIST_M:
				return {"ok": false, "reason": "too_far_from_door"}
		var ent: Dictionary = k.indoor_world.enter_home_for(k, key, hid, "main", "front", true)
		if not bool(ent.get("ok", false)):
			return ent
	# Sit on an available dining chair/seat
	k.indoor_world.sit_for(k, key, "", -1, "sit", "", false)
	var eat_r := _consume_seated_meal(k, key, hid, is_venue)
	_meal_seek_cd[key] = MEAL_SEEK_COOLDOWN_SEC
	var st_m: IsleResidentState = k.residents.get_resident(key)
	var dwell := clampf(32.0 * Quirks.seat_duration_scale(st_m), 22.0, 56.0)
	_active_neighbor_visits[key] = {"home_id": hid, "until_s": _sim_clock_s + dwell}
	if bool(eat_r.get("ok", false)):
		k.indoor_world.set_indoor_prop_for(k, key, "tea_cup")
		var act_m := _get_live_indoor_stage_actor(k, key)
		if act_m != null:
			var ate_iid := String(eat_r.get("item_id", ""))
			var bliss := ate_iid.begins_with("dish_") or ate_iid == "custom_cooked_dish" or (st_m != null and st_m.traits.has("贪吃"))
			act_m.play_tool_action("eat_item")
			act_m.show_pixel_bubble("heart" if bliss else "apple", "", 2.8)
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	eat_r["home_id"] = hid
	eat_r["seated"] = true
	return eat_r


func _consume_seated_meal(k: Node, key: String, hid: String, is_venue: bool) -> Dictionary:
	# 1. If at a player dining venue, try buying 1 affordable edible dish from this venue first!
	var bought_dish := false
	if is_venue:
		var vbuy := try_buy_from_player_venue(k, key, hid, false, true)
		if bool(vbuy.get("ok", false)):
			bought_dish = true
	# 2. Eat best meal from resident's pockets
	var pk: IslePockets = k.get_resident_pockets(key)
	if pk != null and k.get("hero_life") != null:
		var slot: int = int(k.hero_life._meal_slot(k, pk.slots, pk.equipped_slot))
		if slot >= 0:
			var eat_pk: Dictionary = k.session.commit_op(key, "seated_meal", func() -> Dictionary:
				var sd_now := pk.get_slot(slot)
				if sd_now.is_empty() or Life.protected(sd_now):
					return {"ok": false, "reason": "meal_changed"}
				return k.villagers.life.eat(k, slot, sd_now, true, key)
			, "", {}, false, PackedStringArray(["residents", "villagers"]))
			if bool(eat_pk.get("ok", false)):
				eat_pk["bought_at_venue"] = bought_dish
				return eat_pk
		# 3. Fallback: direct full-pocket-safe consumption from shared fridge
		var fr_r: Dictionary = k.hero_life._fridge_meal(k, key, pk)
		if bool(fr_r.get("ok", false)):
			fr_r["bought_at_venue"] = bought_dish
			return fr_r
	return {"ok": false, "reason": "no_edible_meal", "bought_at_venue": bought_dish}


# =============================================================================
# Offline Perfection Pillar 4B: Autonomous Purchases at Player Venues & Outdoor Stalls
# =============================================================================
func _pick_matching_player_listing(k: Node, cid: String, listings: Array, st: IsleResidentState, wl: IsleWallet, pk: IslePockets, cl: Closet, edible_only: bool = false) -> Dictionary:
	if listings.is_empty() or st == null or wl == null or pk == null or cl == null or k.db == null:
		return {}
	var avail: int = wl.pocket_bells + wl.abd_bells
	var likes_fashion := st.hobbies.has("穿搭") or st.hobbies.has("购物") or st.traits.has("爱美")
	var likes_food := st.hobbies.has("美食") or st.hobbies.has("烹饪") or st.traits.has("贪吃")
	var likes_decor := st.hobbies.has("装修") or st.hobbies.has("游戏") or st.hobbies.has("购物")
	var best: Dictionary = {}
	var best_score := -1
	for lv in listings:
		if not (lv is Dictionary):
			continue
		var ld := lv as Dictionary
		if bool(ld.get("sold_out", false)):
			continue
		var seller := String(ld.get("seller_cid", "")).strip_edges().to_lower()
		var payee := String(ld.get("payee_cid", "")).strip_edges().to_lower()
		if seller == cid or payee == cid:
			continue
		var price := int(ld.get("price", 0))
		if price <= 0 or avail < maxi(price * 2, price + PLAYER_COMMERCE_MIN_RESERVE_BELLS):
			continue
		var iid := String(ld.get("item_id", ""))
		if iid.is_empty():
			continue
		var is_edible := bool(ld.get("is_edible", false)) or int(k.db.get_edible_stamina(iid)) > 0
		if edible_only and not is_edible:
			continue
		var is_wearable := not Closet.slot_for_garment(iid).is_empty()
		if is_wearable:
			var d_var := int(String(ld.get("variant", "0")).to_int()) if String(ld.get("variant", "")).is_valid_int() else 0
			if cl.owns(iid, d_var):
				continue
		else:
			if pk.count_free_slots() <= 0:
				continue
		var sc := 1
		if is_edible:
			sc += 8 if (edible_only or likes_food) else 3
		if is_wearable:
			sc += 8 if likes_fashion else 2
		if not is_edible and not is_wearable:
			sc += 6 if likes_decor else 1
		if sc > best_score:
			best_score = sc
			best = ld
	return best


func try_buy_from_player_venue(k: Node, cid: String, hid: String, force: bool = false, edible_only: bool = false) -> Dictionary:
	## Rational autonomous purchase at a player venue (relative half-wallet reserve, <= 1/day, never buys from self!).
	var key := cid.strip_edges().to_lower()
	if key.is_empty() or hid.is_empty() or not _world_writable(k) or _is_hosting_home(k) or k.get("homes") == null or k.get("residents") == null or k.get("db") == null:
		return {"ok": false, "reason": "world_unavailable"}
	var st: IsleResidentState = k.residents.get_resident(key)
	var wl: IsleWallet = k.get_resident_wallet(key)
	var pk: IslePockets = k.get_resident_pockets(key)
	var cl: Closet = k.get_resident_closet(key)
	if st == null or wl == null or pk == null or cl == null:
		return {"ok": false, "reason": "missing_resident"}
	var day_key: int = k.clock.get_current_day_key() if k.get("clock") != null else 0
	var shop_k := "%d|%s" % [day_key, key]
	if not force and (int(_shop_day_count.get(shop_k, 0)) >= 1 or st.last_auto_shop_day == day_key):
		return {"ok": false, "reason": "daily_limit_reached"}
	var comm: Dictionary = PlayerCommerce.collect_venue_listings(hid, k.homes, k.tile_map, k.db, k.get("ugc_registry"))
	var listings: Array = comm.get("listings", []) as Array
	var pick := _pick_matching_player_listing(k, key, listings, st, wl, pk, cl, edible_only)
	if pick.is_empty():
		return {"ok": false, "reason": "no_matching_listing"}
	var buy_r: Dictionary = PlayerCommerce.purchase_listing({
		"session": k.session,
		"scope": "indoor",
		"home_id": hid,
		"room_id": String(pick.get("room_id", "main")),
		"uid": String(pick.get("uid", "")),
		"buyer_kind": "resident",
		"buyer_cid": key,
		"forbid_self_payee": true,
		"set_last_auto_shop_day": day_key,
		"homes_store": k.homes,
		"tile_map": k.tile_map,
		"residents_store": k.residents,
		"db": k.db,
		"ugc_registry": k.get("ugc_registry"),
	})
	if bool(buy_r.get("ok", false)):
		_shop_day_count[shop_k] = int(_shop_day_count.get(shop_k, 0)) + 1
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return buy_r


func try_browse_player_stall(k: Node, cid: String, force: bool = false) -> Dictionary:
	## Walks an outdoor autonomous resident to an active player outdoor stall/listing and rationally buys 1 item.
	var key := cid.strip_edges().to_lower()
	if key.is_empty() or key == "clover" or not _world_writable(k) or _is_hosting_home(k) or k.get("residents") == null or k.get("tile_map") == null or k.get("db") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if not force and not _is_resident_autonomy_free(k, key, true):
		return {"ok": false, "reason": "not_free"}
	if not force and _is_partner_on_cabin_duty(k, key):
		return {"ok": false, "reason": "partner_cabin_duty"}
	if k._is_resident_indoors(key):
		return {"ok": false, "reason": "indoors"}
	var st: IsleResidentState = k.residents.get_resident(key)
	var wl: IsleWallet = k.get_resident_wallet(key)
	var pk: IslePockets = k.get_resident_pockets(key)
	var cl: Closet = k.get_resident_closet(key)
	if st == null or wl == null or pk == null or cl == null:
		return {"ok": false, "reason": "missing_resident"}
	var day_key: int = k.clock.get_current_day_key() if k.get("clock") != null else 0
	var shop_k := "%d|%s" % [day_key, key]
	if not force and (int(_shop_day_count.get(shop_k, 0)) >= 1 or st.last_auto_shop_day == day_key):
		return {"ok": false, "reason": "daily_limit_reached"}
	var out_comm: Dictionary = PlayerCommerce.collect_outdoor_listings(k.tile_map, k.homes, k.db, k.get("ugc_registry"))
	var listings: Array = out_comm.get("listings", []) as Array
	var pick := _pick_matching_player_listing(k, key, listings, st, wl, pk, cl, false)
	if pick.is_empty():
		return {"ok": false, "reason": "no_matching_outdoor_listing"}
	var pid := String(pick.get("pid", ""))
	if pid.is_empty() or not (k.tile_map.placements as Dictionary).has(pid):
		return {"ok": false, "reason": "listing_missing"}
	var pd := (k.tile_map.placements as Dictionary)[pid] as Dictionary
	var pcell := Vector2i(int(pd.get("cx", 0)), int(pd.get("cz", 0)))
	if not force:
		var act: ValleyResidentActor = k.get_resident_actor(key)
		var pw: Vector3 = k.tile_map.cell_center_world(pcell.x, pcell.y)
		if act != null and is_instance_valid(act) and Vector2(act.current_anchor_pos.x - pw.x, act.current_anchor_pos.z - pw.z).length() > 2.6:
			var adj := _find_walkable_adj(k, pcell, act.current_anchor_pos)
			if adj.x < 0:
				return {"ok": false, "reason": "no_adjacent_cell"}
			var stand_w: Vector3 = k.tile_map.cell_center_world(adj.x, adj.y)
			var payload := {
				"kind": "personal_duty",
				"duty": "",
				"sub_kind": "browse_stall:" + pid,
				"pid": pid,
				"cell": pcell,
				"control_gen": k.autonomy.get_control_gen(key),
				"stand_pos": stand_w,
				"face_pos": pw,
				"reach_m": 1.35,
			}
			var walk_r: Dictionary = k.command_resident_walk(key, stand_w, false, "autonomy", payload, {"personal_duty": "browse_stall", "pid": pid})
			if not bool(walk_r.get("ok", false)):
				return {"ok": false, "reason": String(walk_r.get("reason", "unreachable"))}
			return {"ok": true, "dispatched": true, "cid": key, "pid": pid}
	return _complete_browse_player_stall(k, key, pid, force)


func _complete_browse_player_stall(k: Node, key: String, pid: String, skip_dist_check: bool) -> Dictionary:
	if _is_hosting_home(k):
		return {"ok": false, "reason": "hosting_home"}
	if pid.is_empty() or not (k.tile_map.placements as Dictionary).has(pid):
		return {"ok": false, "reason": "listing_missing"}
	var st: IsleResidentState = k.residents.get_resident(key)
	var wl: IsleWallet = k.get_resident_wallet(key)
	var pk: IslePockets = k.get_resident_pockets(key)
	var cl: Closet = k.get_resident_closet(key)
	if st == null or wl == null or pk == null or cl == null:
		return {"ok": false, "reason": "missing_resident"}
	var pd := (k.tile_map.placements as Dictionary)[pid] as Dictionary
	var pw: Vector3 = k.tile_map.cell_center_world(int(pd.get("cx", 0)), int(pd.get("cz", 0)))
	var act: ValleyResidentActor = k.get_resident_actor(key)
	if not skip_dist_check:
		if act == null or not is_instance_valid(act) or k._is_resident_indoors(key):
			return {"ok": false, "reason": "not_at_stall"}
		if Vector2(act.current_anchor_pos.x - pw.x, act.current_anchor_pos.z - pw.z).length() > STALL_TEND_MAX_DIST_M:
			return {"ok": false, "reason": "too_far_from_stall"}
	var day_key: int = k.clock.get_current_day_key() if k.get("clock") != null else 0
	var shop_k := "%d|%s" % [day_key, key]
	if not skip_dist_check and (int(_shop_day_count.get(shop_k, 0)) >= 1 or st.last_auto_shop_day == day_key):
		return {"ok": false, "reason": "daily_limit_reached"}
	var out_comm: Dictionary = PlayerCommerce.collect_outdoor_listings(k.tile_map, k.homes, k.db, k.get("ugc_registry"))
	var target_entry: Dictionary = {}
	for lv in (out_comm.get("listings", []) as Array):
		if lv is Dictionary and String((lv as Dictionary).get("pid", "")) == pid:
			target_entry = lv as Dictionary
			break
	if target_entry.is_empty():
		return {"ok": false, "reason": "listing_missing"}
	var picked := _pick_matching_player_listing(k, key, [target_entry], st, wl, pk, cl, false)
	if picked.is_empty():
		return {"ok": false, "reason": "not_eligible_to_buy"}
	var buy_r: Dictionary = PlayerCommerce.purchase_listing({
		"session": k.session,
		"scope": "outdoor",
		"pid": pid,
		"buyer_kind": "resident",
		"buyer_cid": key,
		"forbid_self_payee": true,
		"set_last_auto_shop_day": day_key,
		"homes_store": k.homes,
		"tile_map": k.tile_map,
		"residents_store": k.residents,
		"db": k.db,
		"ugc_registry": k.get("ugc_registry"),
	})
	if bool(buy_r.get("ok", false)):
		_shop_day_count[shop_k] = int(_shop_day_count.get(shop_k, 0)) + 1
		if act != null and is_instance_valid(act) and act.visible:
			act.face_towards_world_pos(pw, 3.6)
			act.trigger_greet_hop()
			act.show_pixel_bubble("sparkle", "", 2.5)
		if k.get("world_props") != null:
			k.world_props.sync_active_props(TileMapData.cell_to_acre(int(pd.get("cx", 0)), int(pd.get("cz", 0))), 1, true)
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return buy_r


# =============================================================================
# Offline Perfection Pillar 2A: All-Resident Indoor Micro-Theatre (Full Parity)
# =============================================================================
func _get_live_indoor_stage_actor(k: Node, cid: String) -> ValleyResidentActor:
	if k == null or not k.has_method("is_interior_active") or not bool(k.call("is_interior_active")):
		return null
	var stg: Variant = k.get("_interior_stage")
	if stg == null or not is_instance_valid(stg):
		return null
	var key := cid.strip_edges().to_lower()
	if key == "clover":
		return k.player_actor if bool(stg.get("player_actor_placed")) else null
	var npcs_v: Variant = stg.get("_indoor_npc_actors")
	if npcs_v is Dictionary and (npcs_v as Dictionary).has(key):
		var a := (npcs_v as Dictionary)[key] as ValleyResidentActor
		if a != null and is_instance_valid(a) and a.visible:
			return a
	return null


func _classify_indoor_vignette_item(iid: String, db: Variant) -> String:
	if iid.is_empty() or db == null:
		return ""
	if iid == "furn_bookshelf" or db.item_has_tag(iid, "bookshelf"):
		return "bookshelf"
	if iid == "furn_artist_easel_canvas" or db.item_has_tag(iid, "art"):
		return "easel"
	if db.item_has_tag(iid, "instrument"):
		return "instrument"
	if iid in ["camp_radio", "furn_record_player"] or db.item_has_tag(iid, "music"):
		return "jukebox"
	if iid.begins_with("ugc_tbox_") or db.item_has_tag(iid, "tabletop"):
		return "tabletop"
	if db.item_has_tag(iid, "vanity") or db.item_has_tag(iid, "mirror") or db.item_has_tag(iid, "wardrobe"):
		return "mirror"
	if iid == "furn_diy_workbench" or db.item_has_tag(iid, "workbench"):
		return "workbench"
	if db.item_has_tag(iid, "fireplace") or db.item_has_tag(iid, "hearth") or iid == "furn_campfire":
		return "hearth"
	if db.item_has_tag(iid, "seat") or db.item_has_tag(iid, "chair"):
		return "seat"
	return ""


func try_indoor_vignette(k: Node, cid: String, force: bool = false) -> Dictionary:
	## Drives real indoor furniture-matched micro-theatre for ANY awake autonomous non-hero resident.
	var key := cid.strip_edges().to_lower()
	if key.is_empty() or key == "clover" or not _world_writable(k) or k.get("indoor_world") == null or k.get("homes") == null or k.get("db") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if not k.indoor_world.is_indoors(key):
		return {"ok": false, "reason": "not_indoors"}
	if not force and not _is_resident_autonomy_free(k, key, false):
		return {"ok": false, "reason": "not_free"}
	if k.indoor_world.is_resident_walking_indoors(key):
		return {"ok": false, "reason": "walking_indoors"}
	var st: IsleResidentState = k.residents.get_resident(key)
	var hid := String(k.indoor_world.get_home_id(key))
	var rid := String(k.indoor_world.get_room_id(key))
	var h_obj: IsleHome = k.homes.get_home(hid)
	if h_obj == null or not h_obj.rooms.has(rid):
		return {"ok": false, "reason": "room_unavailable"}
	var vstate := _indoor_vignette_state.get(key, {}) as Dictionary
	var last_k := String(vstate.get("last_kind", ""))
	var items: Array = (h_obj.rooms[rid] as Dictionary).get("items", []) as Array
	var hr: int = int(k.clock.get_datetime().get("hour", 12)) if k.get("clock") != null else 12
	var serene_focus: bool = k.autonomy != null and bool(k.autonomy.is_co_focus_serene())
	var cands: Array[Dictionary] = []
	var seen_k: Dictionary = {}

	for it_v in items:
		if not (it_v is Dictionary):
			continue
		var it := it_v as Dictionary
		var iid := String(it.get("id", ""))
		var uid := String(it.get("uid", ""))
		var vk := _classify_indoor_vignette_item(iid, k.db)
		if vk.is_empty() or seen_k.has(vk):
			continue
		if serene_focus and vk in ["instrument", "jukebox", "tabletop"]:
			continue
		seen_k[vk] = true
		var x2 := int(it.get("x2", 0))
		var z2 := int(it.get("z2", 0))
		var fp := RoomLayout.get_item_footprint(iid, k.db, int(it.get("rot", 0)))
		var fx := (float(x2) + float(fp.x) * 0.5) * 0.5
		var fz := (float(z2) + float(fp.y) * 0.5) * 0.5
		var wpos := Vector3(fx, 0.0, fz)
		var sc := 2.0
		if vk == "bookshelf" and (Quirks.enjoys(st, "read") or Quirks.has_habit_for_hour(st, hr, "read")):
			sc += 6.0
		elif vk == "easel" and (Quirks.enjoys(st, "easel") or Quirks.has_habit_for_hour(st, hr, "paint")):
			sc += 7.0
		elif vk in ["instrument", "jukebox"] and (Quirks.enjoys(st, "music") or Quirks.has_habit_for_hour(st, hr, "music")):
			sc += 7.0
		elif vk == "tabletop" and (Quirks.enjoys(st, "tabletop") or Quirks.has_habit_for_hour(st, hr, "tabletop")):
			sc += 7.0
		elif vk == "mirror" and (Quirks.enjoys(st, "mirror") or (st != null and st.traits.has("爱美"))):
			sc += 6.0
		elif vk == "workbench" and (Quirks.enjoys(st, "workbench") or Quirks.has_habit_for_hour(st, hr, "craft")):
			sc += 6.0
		elif vk == "seat":
			sc += 3.0 if (st != null and (st.traits.has("悠闲") or st.traits.has("慵懒"))) else 1.5
		if vk == last_k:
			sc *= 0.25
		cands.append({"kind": vk, "uid": uid, "item_id": iid, "world_pos": wpos, "score": sc})

	# Always allow calm room vignettes (window_peek / floor_sit) even in minimalist rooms!
	var temp := Quirks.resolve_temperament(k.villagers, key)
	if not seen_k.has("window_peek"):
		var wp_sc := 3.5 if (Quirks.enjoys(st, "window_peek") or temp == "dreamy") else 1.2
		if last_k == "window_peek":
			wp_sc *= 0.25
		cands.append({"kind": "window_peek", "uid": "", "item_id": "", "world_pos": Vector3(0.0, 0.0, -3.5), "score": wp_sc})
	if st != null and (st.traits.has("慵懒") or st.traits.has("悠闲") or st.traits.has("随性")):
		cands.append({"kind": "floor_sit", "uid": "", "item_id": "", "world_pos": Vector3.ZERO, "score": 1.0 if last_k == "floor_sit" else 2.8})

	if cands.is_empty():
		return {"ok": false, "reason": "no_indoor_vignette"}
	if not force and _life_picker != null:
		for ci_idx in range(cands.size()):
			var cd_i := cands[ci_idx]
			cd_i["score"] = float(cd_i["score"]) * _life_picker.fatigue_multiplier(key, "in_" + String(cd_i["kind"]))
			cands[ci_idx] = cd_i
	var chosen: Dictionary
	if force or cands.size() == 1:
		cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
		chosen = cands[0]
	else:
		_vignette_pick_seq += 1
		var rng_v := Rng.for_stream(int(k.session.world_seed) if k.get("session") != null else 101, "in_vig_%s" % key, _vignette_pick_seq)
		chosen = IsleLifePickerScript.pick_top_k(cands, rng_v, "score", 3)
	var ckind := String(chosen["kind"])
	var cuid := String(chosen["uid"])
	var ciid := String(chosen["item_id"])
	var cpos := chosen["world_pos"] as Vector3

	# For seated reading/sitting, use IsleIndoorWorld's atomic seat reservation directly!
	if ckind == "bookshelf":
		var rd_r: Dictionary = k.indoor_world.read_book_for(k, key, cuid, "")
		if bool(rd_r.get("ok", false)):
			if not force and _life_picker != null:
				_life_picker.record_activity(key, "in_" + ckind, 0.30)
			return _activate_indoor_vignette_state(k, key, "bookshelf", cuid, ciid, cpos, st, "")
	elif ckind == "seat":
		var sit_r: Dictionary = k.indoor_world.sit_for(k, key, cuid, -1, "sit", "", false)
		if bool(sit_r.get("ok", false)):
			var sprop := "croissant" if (st != null and (st.traits.has("贪吃") or st.hobbies.has("美食"))) else ("tea_cup" if hr >= 15 else "coffee_cup")
			k.indoor_world.set_indoor_prop_for(k, key, sprop)
			if not force and _life_picker != null:
				_life_picker.record_activity(key, "in_" + ckind, 0.30)
			return _activate_indoor_vignette_state(k, key, "seat", cuid, ciid, cpos, st, sprop)

	# Walk across the room to stand beside furniture when reachable (real visible indoor motion!)
	if not force and not cuid.is_empty():
		var walk_obj: Variant = k.indoor_world.get_or_build_room_walk(k, hid, rid)
		if walk_obj != null:
			var goal: Vector3 = walk_obj.clamp_to_nearest_walkable(cpos + Vector3(0.0, 0.0, 1.05))
			var wr: Dictionary = k.indoor_world.walk_in_room_for(k, key, goal, {
				"kind": "personal_indoor_vignette",
				"vkind": ckind,
				"uid": cuid,
				"item_id": ciid,
				"focus": cpos,
				"control_gen": k.autonomy.get_control_gen(key),
			})
			if bool(wr.get("ok", false)):
				if _life_picker != null:
					_life_picker.record_activity(key, "in_" + ckind, 0.30)
				return {"ok": true, "dispatched": true, "cid": key, "kind": ckind, "uid": cuid}

	if not force and _life_picker != null:
		_life_picker.record_activity(key, "in_" + ckind, 0.30)
	return _activate_indoor_vignette_state(k, key, ckind, cuid, ciid, cpos, st, "")


func on_indoor_vignette_arrived(k: Node, cid: String, pend: Dictionary) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if k == null or k.autonomy == null or k.autonomy.get_owner(key) != "autonomy":
		return {"ok": false, "reason": "preempted"}
	var exp_gen := int(pend.get("control_gen", -1))
	if exp_gen >= 0 and k.autonomy.get_control_gen(key) != exp_gen:
		return {"ok": false, "reason": "stale_gen"}
	if not _is_resident_awake(k, key) or k.indoor_world == null or not k.indoor_world.is_indoors(key):
		return {"ok": false, "reason": "not_indoors"}
	var st: IsleResidentState = k.residents.get_resident(key)
	var vkind := String(pend.get("vkind", "window_peek"))
	var uid := String(pend.get("uid", ""))
	var iid := String(pend.get("item_id", ""))
	var focus: Vector3 = pend.get("focus", Vector3.INF) as Vector3
	return _activate_indoor_vignette_state(k, key, vkind, uid, iid, focus, st)


func _activate_indoor_vignette_state(k: Node, key: String, vkind: String, uid: String, iid: String, focus: Vector3, st: IsleResidentState, seat_prop: String = "") -> Dictionary:
	var in_prop := "paintbrush" if vkind == "easel" else (seat_prop if vkind == "seat" else "")
	var gen_v: int = int(k.autonomy.get_control_gen(key)) if (k != null and k.get("autonomy") != null) else -1
	begin_activity_slot(k, key, "indoor_vignette:" + vkind, gen_v, [], in_prop, "indoor", 10.0, {"uid": uid, "item_id": iid})
	if vkind == "easel":
		k.indoor_world.set_indoor_prop_for(k, key, "paintbrush")
	elif vkind == "seat" and not seat_prop.is_empty():
		k.indoor_world.set_indoor_prop_for(k, key, seat_prop)
	elif vkind not in ["bookshelf", "seat"]:
		k.indoor_world.set_indoor_prop_for(k, key, "")
	var is_main_hobby: bool = vkind in ["bookshelf", "easel", "instrument", "jukebox", "tabletop", "workbench", "seat"]
	var dur := clampf(75.0 * Quirks.focus_duration_scale(st), 45.0, 120.0) if is_main_hobby else clampf(28.0 * Quirks.focus_duration_scale(st), 20.0, 40.0)
	_indoor_vignette_state[key] = {
		"cd": dur,
		"beat_cd": 12.0,
		"kind": vkind,
		"uid": uid,
		"item_id": iid,
		"last_kind": vkind,
		"focus": focus,
	}
	var allow_bub: bool = _life_picker == null or _life_picker.allow_ambient_bubble(key, "indoor_vignette", _sim_clock_s, 12.0)
	_play_indoor_vignette_beat(k, key, _indoor_vignette_state[key] as Dictionary, allow_bub)
	return {"ok": true, "cid": key, "kind": vkind, "uid": uid, "item_id": iid}


func _play_indoor_vignette_beat(k: Node, key: String, vstate: Dictionary, show_bubble: bool = true) -> void:
	var act := _get_live_indoor_stage_actor(k, key)
	if act == null or act.is_tool_action_active():
		return
	var vkind := String(vstate.get("kind", ""))
	var iid := String(vstate.get("item_id", ""))
	var focus: Vector3 = vstate.get("focus", Vector3.INF) as Vector3
	if focus.is_finite() and not act.is_seated_or_seating() and vkind != "floor_sit":
		act.face_towards_world_pos(focus, 4.2)
	match vkind:
		"bookshelf":
			act.play_tool_action("turn_page")
			if show_bubble:
				act.show_pixel_bubble("book", "", 2.4)
		"easel":
			act.play_tool_action("sketch_paint", focus)
			if show_bubble:
				act.show_pixel_bubble("star", "", 2.5)
		"instrument":
			act.play_tool_action("play_instrument", focus)
			var ctx_i: Node = k.game if (k.game != null and k.game.is_inside_tree()) else k
			if ctx_i.is_inside_tree() and not iid.is_empty():
				ToyboxSfx.play_instrument_note(iid, ctx_i, focus, -4.5)
			if show_bubble:
				act.show_pixel_bubble("music", "", 2.5)
		"jukebox":
			act.play_tool_action("hum_sway", focus)
			if show_bubble:
				act.show_pixel_bubble("music", "", 2.4)
		"tabletop":
			var partner_act: ValleyResidentActor = null
			var partner_cid := ""
			var hid := String(k.indoor_world.get_home_id(key))
			var rid := String(k.indoor_world.get_room_id(key))
			for other_cid in k.indoor_world.list_residents_in_room(hid, rid):
				if other_cid != key and _is_resident_awake(k, other_cid):
					partner_act = _get_live_indoor_stage_actor(k, other_cid)
					if partner_act != null:
						partner_cid = other_cid
						break
			if partner_act != null:
				act.face_towards_world_pos(partner_act.current_anchor_pos, 4.0)
				act.play_tool_action("interact_touch", partner_act.current_anchor_pos)
				if show_bubble:
					act.show_pixel_bubble("happy", "", 2.5)
					if not partner_act.is_tool_action_active() and k.autonomy.get_owner(partner_cid) == "autonomy":
						partner_act.show_pixel_bubble("sparkle", "", 2.4)
			else:
				act.play_tool_action("interact_touch", focus)
				if show_bubble:
					act.show_pixel_bubble("happy", "", 2.4)
		"mirror":
			act.play_tool_action("admire_mirror", focus)
			if show_bubble:
				act.show_pixel_bubble("sparkle", "", 2.4)
		"workbench":
			act.play_tool_action("interact_touch", focus)
			if show_bubble:
				act.show_pixel_bubble("lamp", "", 2.4)
		"hearth":
			act.play_tool_action("warm_hands", focus)
			if show_bubble:
				act.show_pixel_bubble("fire", "", 2.4)
		"seat":
			var st_s: IsleResidentState = k.residents.get_resident(key)
			if st_s != null and st_s.traits.has("慵懒") and int(_sim_clock_s) % 3 == 0:
				act.play_tool_action("doze_nod")
			else:
				act.play_tool_action("sip_drink" if int(_sim_clock_s) % 2 == 0 else "swing_legs")
			if show_bubble:
				act.show_pixel_bubble("coffee", "", 2.3)
		"floor_sit":
			act.play_tool_action("floor_sit_relax")
			if show_bubble:
				act.show_pixel_bubble("coffee", "", 2.5)
		"window_peek":
			act.play_tool_action("window_peek", focus)
			if show_bubble:
				var hr_w: int = int(k.clock.get_datetime().get("hour", 12)) if k.get("clock") != null else 12
				var wem := "leaf" if bool(k.is_currently_raining()) else ("star" if (hr_w >= 19 or hr_w < 6) else "sun")
				act.show_pixel_bubble(wem, "", 2.5)


func _tick_indoor_resident_life(k: Node, cids: Array[String], delta: float) -> void:
	if k == null or k.get("indoor_world") == null:
		return
	for cid in cids:
		if cid == "clover":
			continue
		if not k.indoor_world.is_indoors(cid) or not _is_resident_autonomy_free(k, cid, false):
			if _indoor_vignette_state.has(cid):
				_indoor_vignette_state.erase(cid)
				finish_activity_slot(k, cid, "indoor_exit")
				k.indoor_world.clear_indoor_prop_for(k, cid)
			continue
		if k.indoor_world.is_resident_walking_indoors(cid):
			continue
		var vstate := _indoor_vignette_state.get(cid, {}) as Dictionary
		if vstate.is_empty():
			_indoor_vignette_state[cid] = {"cd": 3.5, "beat_cd": 5.5, "kind": "", "uid": "", "item_id": "", "last_kind": "", "focus": Vector3.INF}
			continue
		var cd := float(vstate.get("cd", 5.0)) - delta
		var beat_cd := float(vstate.get("beat_cd", 6.0)) - delta
		if cd <= 0.0:
			try_indoor_vignette(k, cid, false)
			continue
		if beat_cd <= 0.0 and not String(vstate.get("kind", "")).is_empty():
			var seed_b: int = int(k.session.world_seed) if k.get("session") != null else 101
			var rng_b := Rng.for_stream(seed_b, "in_beat_%s" % cid, int(_sim_clock_s))
			vstate["beat_cd"] = rng_b.randf_range(10.0, 16.0)
			_play_indoor_vignette_beat(k, cid, vstate, false)
		else:
			vstate["beat_cd"] = beat_cd
		vstate["cd"] = cd
		_indoor_vignette_state[cid] = vstate


# =============================================================================
# Shared Subtle Close-Camera Glance (reuses look_at_curiosity only, minute-scale CD)
# =============================================================================
static func is_camera_watching_closely(k: Node, actor_pos: Vector3, radius_m: float = 2.55) -> bool:
	if k == null or k.get("camera_rig") == null:
		return false
	if k.has_method("is_desktop_pet_active") and bool(k.call("is_desktop_pet_active")):
		return false
	var cr: Variant = k.camera_rig
	if bool(cr.get("overhead_view_active")) or bool(cr.get("desktop_pet_paused")):
		return false
	var step_now: int = int(cr.pixel_scale_step)
	var zoomed_close := false
	if bool(cr.indoor_mode):
		var min_in: int = int(cr._min_pixel_scale()) if cr.has_method("_min_pixel_scale") else 2
		zoomed_close = step_now >= mini(8, min_in + 1) or step_now >= 5
	else:
		zoomed_close = step_now >= 4
	if not zoomed_close:
		return false
	var z_off: float = 0.15 if bool(cr.indoor_mode) else float((cr.follow_offset as Vector3).z)
	var focus_xz := Vector2(float(cr.locked_target_pos.x), float(cr.locked_target_pos.z) - z_off)
	return focus_xz.distance_to(Vector2(actor_pos.x, actor_pos.z)) <= radius_m


func _resolve_visible_stage_actor(k: Node, cid: String) -> ValleyResidentActor:
	var key := cid.strip_edges().to_lower()
	if k == null or key.is_empty():
		return null
	if k.has_method("is_interior_active") and bool(k.call("is_interior_active")):
		var stg: Variant = k.get("_interior_stage")
		if stg == null or not is_instance_valid(stg):
			return null
		if key == "clover":
			var pa: ValleyResidentActor = k.player_actor as ValleyResidentActor
			return pa if (pa != null and is_instance_valid(pa) and pa.visible) else null
		var in_a: ValleyResidentActor = stg._indoor_npc_actors.get(key, null) as ValleyResidentActor
		return in_a if (in_a != null and is_instance_valid(in_a) and in_a.visible) else null
	if key == "clover":
		var pa_o: ValleyResidentActor = k.player_actor as ValleyResidentActor
		return pa_o if (pa_o != null and is_instance_valid(pa_o) and pa_o.visible) else null
	if k.get("world_props") != null and k.world_props.has_method("get_npc_actor"):
		var oa: ValleyResidentActor = k.world_props.get_npc_actor(key) as ValleyResidentActor
		return oa if (oa != null and is_instance_valid(oa) and oa.visible) else null
	return null


func try_subtle_camera_glance_for(k: Node, cid: String, force: bool = false) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if k == null or key.is_empty() or not k.is_playable_resident(key):
		return {"ok": false, "reason": "invalid_resident"}
	if k.get("autonomy") == null or String(k.autonomy.get_owner(key)) != "autonomy":
		return {"ok": false, "reason": "not_autonomy"}
	if not _is_resident_awake(k, key):
		return {"ok": false, "reason": "asleep"}
	if k.is_resident_swimming(key) or (k.get("fishing") != null and k.fishing.is_resident_casting(key)):
		return {"ok": false, "reason": "busy"}
	if k.get("player_controller") != null and bool(k.player_controller.is_resident_moving(key)):
		return {"ok": false, "reason": "moving"}
	if not force and (_cam_glance_global_cd > 0.0 or _cam_glance_cd.has(key)):
		return {"ok": false, "reason": "cooldown"}
	var act := _resolve_visible_stage_actor(k, key)
	if act == null or act.is_tool_action_active():
		return {"ok": false, "reason": "unavailable"}
	var cy := deg_to_rad(float(act.cam_yaw_deg))
	# Check facing angle against camera direction so back-turned residents never burn the minute-scale cooldown.
	var actor_yaw := cy
	if act.is_seated_or_seating():
		actor_yaw = deg_to_rad(float(act.seat_facing_deg))
	elif bool(act.get("_has_world_facing")):
		var wf_v: Variant = act.get("_world_facing_xz")
		if wf_v is Vector2 and (wf_v as Vector2).length_squared() > 0.0004:
			var wf := wf_v as Vector2
			actor_yaw = atan2(wf.x, wf.y)
	if absf(rad_to_deg(angle_difference(actor_yaw, cy))) > 105.0:
		return {"ok": false, "reason": "facing_away"}
	var head_y := 1.25 if act.is_seated_or_seating() else 1.55
	var cam_lift := clampf(2.4 * tan(deg_to_rad(clampf(absf(float(act.cam_pitch_deg)), 15.0, 40.0))), 0.65, 1.45)
	var gaze_target := act.current_anchor_pos + Vector3(sin(cy) * 2.4, head_y + cam_lift, cos(cy) * 2.4)
	act.look_at_curiosity(gaze_target, 2.6, false)
	var seed_g: int = int(k.session.world_seed) if k.get("session") != null else 101
	var rng_g := Rng.for_stream(seed_g, "cam_glance_%s" % key, int(_sim_clock_s))
	_cam_glance_cd[key] = rng_g.randf_range(CAMERA_GLANCE_CD_MIN_SEC, CAMERA_GLANCE_CD_MAX_SEC)
	_cam_glance_global_cd = CAMERA_GLANCE_GLOBAL_CD_SEC
	_cam_glance_watch_s[key] = 0.0
	return {"ok": true, "cid": key, "gaze_target": gaze_target}


func _tick_subtle_camera_glance(k: Node, cids: Array[String], delta: float) -> void:
	if delta <= 0.0 or delta >= 0.5 or k == null:
		return
	if k.has_method("is_desktop_pet_active") and bool(k.call("is_desktop_pet_active")):
		return
	if k.get("ui_root") != null and bool(k.ui_root.is_input_blocked()):
		return
	if _cam_glance_global_cd > 0.0:
		return
	for cid in cids:
		if _cam_glance_cd.has(cid):
			_cam_glance_watch_s.erase(cid)
			continue
		if k.get("autonomy") == null or String(k.autonomy.get_owner(cid)) != "autonomy":
			_cam_glance_watch_s.erase(cid)
			continue
		if not _is_resident_awake(k, cid) or k.is_resident_swimming(cid):
			_cam_glance_watch_s.erase(cid)
			continue
		if k.get("fishing") != null and k.fishing.is_resident_casting(cid):
			_cam_glance_watch_s.erase(cid)
			continue
		if k.get("player_controller") != null and bool(k.player_controller.is_resident_moving(cid)):
			_cam_glance_watch_s.erase(cid)
			continue
		var act := _resolve_visible_stage_actor(k, cid)
		if act == null or act.is_tool_action_active():
			_cam_glance_watch_s.erase(cid)
			continue
		if is_camera_watching_closely(k, act.current_anchor_pos, 2.55):
			var ws := float(_cam_glance_watch_s.get(cid, 0.0)) + delta
			if ws >= CAMERA_GLANCE_WATCH_SEC:
				var gl_r := try_subtle_camera_glance_for(k, cid, false)
				if bool(gl_r.get("ok", false)):
					return
				_cam_glance_watch_s[cid] = 0.0
			else:
				_cam_glance_watch_s[cid] = ws
		else:
			var ws_d := maxf(0.0, float(_cam_glance_watch_s.get(cid, 0.0)) - delta * 1.5)
			if ws_d <= 0.0:
				_cam_glance_watch_s.erase(cid)
			else:
				_cam_glance_watch_s[cid] = ws_d


# =============================================================================
# Offline Perfection Pillar 2B: Real Autonomous Hobby Fishing for All Residents
# =============================================================================
static func _find_resident_tool_slot(k: Node, cid: String, tool_kind: String) -> int:
	if k == null or k.get("db") == null:
		return -1
	var pk: IslePockets = k.get_resident_pockets(cid)
	if pk == null:
		return -1
	for i in range(pk.capacity):
		var sd := pk.get_slot(i)
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if iid.is_empty():
			continue
		if String((k.db.get_item(iid) as Dictionary).get("tool_kind", "")) == tool_kind:
			return i
	return -1


func try_hobby_fishing(k: Node, cid: String, force: bool = false) -> Dictionary:
	## Non-hero residents with 钓鱼 hobby (or learned fish habit) & an owned rod fish real live shadows!
	var key := cid.strip_edges().to_lower()
	if key.is_empty() or key == "clover" or not _world_writable(k) or k.get("fishing") == null or k.get("tile_nav") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if k.get("seasonal_events") != null and bool(k.seasonal_events.is_derby_running_for("fish")):
		return {"ok": false, "reason": "derby_active"}
	if _active_hobby_fishers.has(key) or k.fishing.is_resident_casting(key):
		return {"ok": false, "reason": "already_fishing"}
	if not force and not _is_resident_autonomy_free(k, key, true):
		return {"ok": false, "reason": "not_free"}
	if not force and _is_partner_on_cabin_duty(k, key):
		return {"ok": false, "reason": "partner_cabin_duty"}
	if k._is_resident_indoors(key):
		return {"ok": false, "reason": "indoors"}
	var pk: IslePockets = k.get_resident_pockets(key)
	if pk == null or pk.count_free_slots() <= 0:
		return {"ok": false, "reason": "pocket_full"}
	var rod_slot := _find_resident_tool_slot(k, key, "rod")
	if rod_slot < 0:
		return {"ok": false, "reason": "no_rod"}
	var act: ValleyResidentActor = k.get_resident_actor(key)
	if act == null or not is_instance_valid(act) or not act.visible:
		return {"ok": false, "reason": "actor_missing"}
	var here_c := TileMapData.world_to_cell(act.current_anchor_pos.x, act.current_anchor_pos.z)

	var best_spot: Dictionary = {}
	var best_d2 := INF
	for fish_v in (k.fishing.active_shadows as Dictionary).values():
		if not (fish_v is Dictionary):
			continue
		var fish := fish_v as Dictionary
		var f_uid := String(fish.get("uid", ""))
		if f_uid.is_empty():
			continue
		var tkey := "fish_shadow:" + f_uid
		if is_target_claimed_by_other(tkey, key):
			continue
		var fw: Vector3 = fish.get("world_pos", Vector3.ZERO) as Vector3
		var wcell := TileMapData.world_to_cell(fw.x, fw.z)
		if k.fishing.detect_water_habitat(k.tile_map, wcell).is_empty():
			continue
		for ddir in [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]:
			for step in range(1, 4):
				var land: Vector2i = wcell + ddir * step
				if not k.tile_map.in_bounds(land.x, land.y) or not k.tile_nav.is_walkable(land.x, land.y):
					continue
				if not force and not k.tile_nav.are_cells_connected(here_c, land):
					continue
				var lw: Vector3 = k.tile_map.cell_center_world(land.x, land.y)
				var d2 := Vector2(lw.x - act.current_anchor_pos.x, lw.z - act.current_anchor_pos.z).length_squared()
				if d2 < best_d2:
					best_d2 = d2
					best_spot = {"water": wcell, "land": land, "uid": f_uid, "tkey": tkey}
				break
	if best_spot.is_empty():
		return {"ok": false, "reason": "no_fish_shadow"}

	var tkey_c := String(best_spot["tkey"])
	if not claim_duty_target(tkey_c, key):
		return {"ok": false, "reason": "shadow_claimed"}
	var ctoken := get_duty_claim_token(tkey_c, key)
	var w_cell := best_spot["water"] as Vector2i
	var l_cell := best_spot["land"] as Vector2i
	var sh_uid := String(best_spot["uid"])
	if not force and here_c.distance_squared_to(l_cell) > 2:
		var stand_w: Vector3 = k.tile_map.cell_center_world(l_cell.x, l_cell.y)
		var face_w: Vector3 = k.tile_map.cell_center_world(w_cell.x, w_cell.y)
		var payload := {
			"kind": "personal_duty",
			"duty": "",
			"sub_kind": "hobby_fish:" + sh_uid,
			"water_cell": w_cell,
			"shadow_uid": sh_uid,
			"target_key": tkey_c,
			"claim_token": ctoken,
			"control_gen": k.autonomy.get_control_gen(key),
			"stand_pos": stand_w,
			"face_pos": face_w,
			"reach_m": 1.25,
		}
		var walk_r: Dictionary = k.command_resident_walk(key, stand_w, false, "autonomy", payload, {"personal_duty": "hobby_fish", "shadow_uid": sh_uid})
		if not bool(walk_r.get("ok", false)):
			release_duty_target(tkey_c, key, ctoken)
			return {"ok": false, "reason": String(walk_r.get("reason", "unreachable"))}
		_fish_hobby_cd[key] = FISH_HOBBY_COOLDOWN_SEC
		return {"ok": true, "dispatched": true, "cid": key, "water_cell": w_cell, "shadow_uid": sh_uid}

	var cast_r := _start_resident_hobby_cast(k, key, w_cell, sh_uid)
	if not bool(cast_r.get("ok", false)):
		release_duty_target(tkey_c, key, ctoken)
	return cast_r


func _start_resident_hobby_cast(k: Node, key: String, water_cell: Vector2i, shadow_uid: String) -> Dictionary:
	if not _world_writable(k) or k.get("fishing") == null or k.get("clock") == null:
		return {"ok": false, "reason": "world_unavailable"}
	if k._is_resident_indoors(key) or not _is_resident_awake(k, key):
		return {"ok": false, "reason": "not_ready"}
	var pk: IslePockets = k.get_resident_pockets(key)
	var act: ValleyResidentActor = k.get_resident_actor(key)
	if pk == null or pk.count_free_slots() <= 0 or act == null or not is_instance_valid(act):
		return {"ok": false, "reason": "cannot_fish"}
	var here := TileMapData.world_to_cell(act.current_anchor_pos.x, act.current_anchor_pos.z)
	var dir := water_cell - here
	if dir.length_squared() > 16 or k.fishing.detect_water_habitat(k.tile_map, water_cell).is_empty():
		return {"ok": false, "reason": "invalid_fishing_spot"}
	var rod_slot := _find_resident_tool_slot(k, key, "rod")
	if rod_slot < 0:
		return {"ok": false, "reason": "no_rod"}
	var prev_eq := pk.equipped_slot
	var borrowed := (prev_eq != rod_slot)
	var dt: Dictionary = k.clock.get_datetime()
	var cast_r: Dictionary = k.session.commit_op(key, "hobby_fish_cast", func() -> Dictionary:
		if not pk.equip_slot(rod_slot):
			return {"ok": false, "reason": "need_rod"}
		var r: Dictionary = k.fishing.cast_rod_for(key, here, dir, k.tile_map, pk, k.db, k.clock.hemisphere, int(dt.get("month", 6)), int(dt.get("hour", 12)), bool(k.is_currently_raining()), k.session.world_seed, water_cell)
		if not bool(r.get("ok", false)) and borrowed:
			pk.equip_slot(prev_eq)
		return r
	, "", {}, true, PackedStringArray(["residents"]))
	if not bool(cast_r.get("ok", false)):
		return cast_r
	var cs: Dictionary = k.fishing.get_cast_state(key)
	var bpos: Vector3 = cs.get("cast_bobber_pos", k.tile_map.cell_center_world(water_cell.x, water_cell.y)) as Vector3
	var cat_f: ValleyCatalog = (k.world_props.catalog as ValleyCatalog) if (k.get("world_props") != null and k.world_props.catalog != null) else null
	act.face_towards_world_pos(bpos, 4.5)
	act.set_activity_posture("fishing", bpos, cat_f)
	act.show_pixel_bubble("fish", "", 2.4)
	_active_hobby_fishers[key] = {
		"started_s": _sim_clock_s,
		"restore_slot": prev_eq,
		"borrowed_rod": borrowed,
		"water": water_cell,
		"shadow_uid": shadow_uid,
	}
	var gen_f: int = int(k.autonomy.get_control_gen(key)) if k.get("autonomy") != null else -1
	var sh_res: Array[Dictionary] = []
	if not shadow_uid.is_empty():
		var sh_k := IsleReservationsScript.PREFIX_FISH_SHADOW + shadow_uid
		sh_res.append({"key": sh_k, "token": get_duty_claim_token(sh_k, key)})
	begin_activity_slot(k, key, "hobby_fishing", gen_f, sh_res, "fishing_rod", "fishing", 2.0, {"water": water_cell, "shadow_uid": shadow_uid})
	_fish_hobby_cd[key] = FISH_HOBBY_COOLDOWN_SEC
	return {"ok": true, "cid": key, "casting": true, "water_cell": water_cell}


func cancel_hobby_fishing(k: Node, cid: String) -> void:
	var key := cid.strip_edges().to_lower()
	if not _active_hobby_fishers.has(key):
		return
	var frec := _active_hobby_fishers[key] as Dictionary
	_active_hobby_fishers.erase(key)
	finish_activity_slot(k, key, "fishing_cancelled")
	if k == null:
		return
	if k.get("fishing") != null:
		k.fishing.cancel_cast_for(key)
	var act: ValleyResidentActor = k.get_resident_actor(key)
	if act != null and is_instance_valid(act):
		if String(act.active_activity_posture) == "fishing":
			act.clear_activity_posture()
		if String(act.equipped_prop_id) == "fishing_rod":
			act.unequip_handheld_prop(false)
	if bool(frec.get("borrowed_rod", false)) and k.get("session") != null and not k.session.read_only and not k.session.commit_unknown_locked:
		var pk: IslePockets = k.get_resident_pockets(key)
		var restore_s := int(frec.get("restore_slot", -1))
		if pk != null and pk.equipped_slot != restore_s:
			k.session.commit_op("system", "stow_borrowed_rod", func() -> Dictionary:
				pk.equip_slot(restore_s)
				return {"ok": true}
			, "", {}, true, PackedStringArray(["residents"]))


func _tick_resident_fishing(k: Node, _delta: float) -> void:
	if _active_hobby_fishers.is_empty() or k == null or k.get("fishing") == null:
		return
	for cid_v in _active_hobby_fishers.keys():
		var key := String(cid_v)
		var frec := _active_hobby_fishers[cid_v] as Dictionary
		if k.autonomy == null or k.autonomy.get_owner(key) != "autonomy" or k._is_resident_indoors(key) or not _is_resident_awake(k, key):
			cancel_hobby_fishing(k, key)
			continue
		var cs: Dictionary = k.fishing.get_cast_state(key)
		var cstate := String(cs.get("cast_state", "idle"))
		if cstate == "idle" or (_sim_clock_s - float(frec.get("started_s", _sim_clock_s))) > FISH_HOBBY_MAX_WAIT_SEC:
			cancel_hobby_fishing(k, key)
			continue
		if cstate != "biting":
			continue
		var pk: IslePockets = k.get_resident_pockets(key)
		if pk == null or pk.count_free_slots() <= 0:
			cancel_hobby_fishing(k, key)
			continue
		var restore_s := int(frec.get("restore_slot", -1))
		var borrowed := bool(frec.get("borrowed_rod", false))
		var reel_r: Dictionary = k.session.commit_op(key, "hobby_fish_reel", func() -> Dictionary:
			var fish: Dictionary = k.fishing.reel_in_for(key, pk, k.db, k.critterpedia, null, k.clock.get_date_key_string(), k.session.world_seed)
			if bool(fish.get("ok", false)):
				k.villagers.life.record(k, "fish", "钓到%s  %d 毫米" % [String(fish.get("name", "")), int(fish.get("length_mm", 0))], {
					"item_id": String(fish.get("fish_id", "")),
					"length_mm": int(fish.get("length_mm", 0)),
					"kept": bool(fish.get("kept_in_pocket", false)),
				}, [key])
			return fish
		, "", {}, false, PackedStringArray(["residents", "critterpedia", "villagers"]))
		_active_hobby_fishers.erase(key)
		finish_activity_slot(k, key, "fishing_reeled")
		# Restore borrowed rod slot OUTSIDE the reel transaction so even a failed reel always restores cleanly!
		if borrowed and pk.equipped_slot != restore_s and k.get("session") != null and not k.session.read_only and not k.session.commit_unknown_locked:
			k.session.commit_op("system", "stow_borrowed_rod", func() -> Dictionary:
				pk.equip_slot(restore_s)
				return {"ok": true}
			, "", {}, true, PackedStringArray(["residents"]))
		var act: ValleyResidentActor = k.get_resident_actor(key)
		if act != null and is_instance_valid(act):
			act.clear_activity_posture()
			if String(act.equipped_prop_id) == "fishing_rod":
				act.unequip_handheld_prop(false)
			if bool(reel_r.get("ok", false)):
				var land_p: Vector3 = k.fishing.decode_vec3(reel_r.get("catch_pos", null), act.current_anchor_pos)
				act.set_fishing_motion_phase("landed", land_p)
				act.trigger_greet_hop()
				act.show_pixel_bubble("fish", "", 2.6)
		if bool(reel_r.get("ok", false)):
			if k.get("world_props") != null:
				k.world_props.sync_living_critters_and_sky(k.fishing, k.bugs, null, k.player_actor)
			if k.get("ui_root") != null:
				k.ui_root.refresh_all_views()
