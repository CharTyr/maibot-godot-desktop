extends RefCounted
class_name IsleDuoMicroEvents
## Pure-Runtime Emergent Duo Micro-Events Coordinator (G9: E1-E6).
##
## STRICT INVARIANTS:
##   - 0 persistent save fields (IsleSave v8 intact).
##   - 0 routine.rng perturbation (independent runtime RNG).
##   - Symbol-only offline (pixel bubbles & coordinated gestures; NEVER invents prose).
##   - Strictly respects `IsleVillagerAutonomy` `control_gen` for BOTH "clover" & "starter_uchi".
##   - NEVER writes to `villagers.documents`.
##   - Suppresses disruptive events while Pomodoro Co-Focus serenity is active.

const Autonomy = preload("res://scripts/isle/agents/isle_villager_autonomy.gd")
const Chemistry = preload("res://scripts/ugc_context_chemistry.gd")
const FoodEcology = preload("res://scripts/isle/activities/isle_food_ecology.gd")

const HERO := "clover"
const MANAGER := "starter_uchi"

const EVENT_E1_RAIN_EAVES := "E1_rain_eaves"
const EVENT_E2_METEOR_STARGAZE := "E2_meteor_stargaze"
const EVENT_E3_CAMPFIRE_HUM := "E3_campfire_hum"
const EVENT_E4_INDOOR_MUSIC := "E4_indoor_music"
const EVENT_E5_KEEPSAKE_PORCH_DROPIN := "E5_keepsake_porch_dropin"
const EVENT_E6_SHARED_DISCOVERY := "E6_shared_discovery"

const ALL_EVENTS: Array[String] = [
	EVENT_E1_RAIN_EAVES,
	EVENT_E2_METEOR_STARGAZE,
	EVENT_E3_CAMPFIRE_HUM,
	EVENT_E4_INDOOR_MUSIC,
	EVENT_E5_KEEPSAKE_PORCH_DROPIN,
	EVENT_E6_SHARED_DISCOVERY,
]
const RAIN_SHELTER_ITEM_IDS: Array[String] = [
	"furn_south_wood_gazebo",
	"furn_wisteria_pergola",
	"furn_open_market_stall",
]

const HYBRID_FLOWER_COLORS := {
	"pink": true,
	"orange": true,
	"black": true,
	"purple": true,
	"blue": true,
	"gold": true,
	"green": true,
}

const GLOBAL_COOLDOWN_MIN_SEC: float = 95.0
const GLOBAL_COOLDOWN_MAX_SEC: float = 165.0
const PER_EVENT_COOLDOWN_SEC: float = 300.0
const SCAN_INTERVAL_SEC: float = 6.0

# Variant 1 (Coastal Pulse): Adaptive 35-40s Curiosity Pacer (pure runtime, zero save fields, zero routine.rng drift)
const PULSE_MIN_INTERVAL_SEC: float = 30.0
const PULSE_TARGET_INTERVAL_SEC: float = 36.5
const PULSE_MAX_INTERVAL_SEC: float = 40.0
const PULSE_SPAM_GUARD_SEC: float = 28.0
const PULSE_DISPLAY_DURATION_SEC: float = 6.5
const PULSE_HISTORY_CAP: int = 128

const PULSE_ANCHOR_KINDS: Array[String] = [
	"shoreline_glint",
	"canopy_rustle",
	"ripple_ring",
	"bloom_pulse",
	"eaves_drip",
	"lantern_moth",
	"aroma_drift",
	"duo_glimpse",
]

signal event_started(event_info: Dictionary)
signal event_beat(event_info: Dictionary, beat_idx: int)
signal event_ended(event_info: Dictionary, reason: String)
signal curiosity_pulse_triggered(pulse_info: Dictionary)

var active_event: Dictionary = {}
var global_cooldown_sec: float = 0.0
var per_event_cooldowns: Dictionary = {} # event_id -> remaining_sec

var pulse_elapsed_sec: float = 0.0
var pulse_since_last_sec: float = 0.0
var pulse_next_target_sec: float = PULSE_TARGET_INTERVAL_SEC
var pulse_last_kind: String = ""
var active_pulse: Dictionary = {}
var pulse_history: Array[Dictionary] = []
var _pulse_intervals: Array[float] = []
var _pulse_seq: int = 0
var _pulse_spam_blocked: int = 0
var _pulse_rng: RandomNumberGenerator = null

var _scan_accum: float = 0.0
var _rng: RandomNumberGenerator = null
var _seq: int = 0


func reset_runtime() -> void:
	active_event.clear()
	global_cooldown_sec = 0.0
	per_event_cooldowns.clear()
	_scan_accum = 0.0
	pulse_elapsed_sec = 0.0
	pulse_since_last_sec = 0.0
	pulse_next_target_sec = PULSE_TARGET_INTERVAL_SEC
	pulse_last_kind = ""
	active_pulse.clear()
	pulse_history.clear()
	_pulse_intervals.clear()
	_pulse_seq = 0
	_pulse_spam_blocked = 0



func _get_rng(k: Node = null) -> RandomNumberGenerator:
	if _rng == null:
		_rng = RandomNumberGenerator.new()
		var sd := 20261224
		if k != null and k.get("session") != null and k.session.get("world_seed") != null:
			sd = int(k.session.world_seed)
		var ts := int(Time.get_ticks_msec()) & 0x7FFFFFFF
		_rng.seed = int((sd * 69621 + ts * 31337 + 0x7B21) & 0x7FFFFFFF)
	return _rng


func is_event_active() -> bool:
	return not active_event.is_empty()


func get_active_event() -> Dictionary:
	return active_event.duplicate(true)


func cancel_active_event(reason: String = "cancelled") -> void:
	if active_event.is_empty():
		return
	var ended := active_event.duplicate(true)
	active_event.clear()
	event_ended.emit(ended, reason)


static func _is_agent_online(k: Node, cid: String) -> bool:
	var gw: Variant = k.get("_resident_gateway") if k != null else null
	if gw == null or not is_instance_valid(gw):
		return false
	if gw.has_method("is_resident_ai_online"):
		return bool(gw.call("is_resident_ai_online", cid))
	return false


static func _has_duo_autonomy_control(k: Node) -> bool:
	if k == null or k.get("autonomy") == null:
		return false
	var auto: Variant = k.autonomy
	if String(auto.call("get_owner", HERO)) != "autonomy":
		return false
	if String(auto.call("get_owner", MANAGER)) != "autonomy":
		return false
	if _is_agent_online(k, HERO) or _is_agent_online(k, MANAGER):
		return false
	if k.get("villagers") != null and k.villagers.get("life") != null:
		if String(k.villagers.life.get("mode")) != "awake":
			return false
	if k.get("mystery_tour") != null and bool(k.mystery_tour.get("is_active")):
		return false
	if k.get("hero_life") != null and k.hero_life.has_method("blocked") and bool(k.hero_life.call("blocked", k)):
		return false
	return true


static func _capture_control_gens(k: Node) -> Dictionary:
	if k == null or k.get("autonomy") == null:
		return {"hero_gen": -1, "partner_gen": -1}
	var ctrl: Dictionary = k.autonomy.get("control") as Dictionary if (k.autonomy.get("control") is Dictionary) else {}
	var hg := int((ctrl.get(HERO, {}) as Dictionary).get("gen", -1))
	var pg := int((ctrl.get(MANAGER, {}) as Dictionary).get("gen", -1))
	return {"hero_gen": hg, "partner_gen": pg}


static func _control_gens_valid(k: Node, ev: Dictionary) -> bool:
	if not _has_duo_autonomy_control(k):
		return false
	var auto: Variant = k.autonomy
	var hg := int(ev.get("hero_gen", -1))
	var pg := int(ev.get("partner_gen", -1))
	if hg >= 0 and not bool(auto.call("is_gen_current", HERO, hg)):
		return false
	if pg >= 0 and not bool(auto.call("is_gen_current", MANAGER, pg)):
		return false
	return true


static func _resolve_duo_actors(k: Node) -> Dictionary:
	if k == null:
		return {}
	var hero_act: Variant = k.get("player_actor")
	if not is_instance_valid(hero_act) or not bool(hero_act.get("visible")):
		return {}
	var stg_d: Variant = k.get("_interior_stage")
	var inside := stg_d != null and bool(stg_d.get("is_active"))
	var partner_act: Variant = null
	if inside:
		var npcs: Variant = stg_d.get("_indoor_npc_actors")
		if npcs is Dictionary and (npcs as Dictionary).has(MANAGER):
			partner_act = (npcs as Dictionary)[MANAGER]
	elif k.get("world_props") != null and k.world_props.has_method("get_npc_actor"):
		partner_act = k.world_props.call("get_npc_actor", MANAGER)
	if not is_instance_valid(partner_act) or not bool(partner_act.get("visible")):
		return {}
	var hp: Vector3 = hero_act.current_anchor_pos
	var pp: Vector3 = partner_act.current_anchor_pos
	return {
		"hero": hero_act,
		"partner": partner_act,
		"inside": inside,
		"dist_m": Vector2(hp.x - pp.x, hp.z - pp.z).length(),
		"hero_pos": hp,
		"partner_pos": pp,
	}


static func _get_clock_hour(k: Node, env_ctx: Dictionary = {}) -> int:
	if env_ctx.has("hour"):
		return posmod(int(env_ctx["hour"]), 24)
	if k != null and k.get("clock") != null and k.clock.has_method("get_datetime"):
		return posmod(int((k.clock.call("get_datetime") as Dictionary).get("hour", 12)), 24)
	return 12


static func _is_liquid_rain(k: Node, env_ctx: Dictionary = {}) -> bool:
	if env_ctx.has("is_raining_liquid"):
		return bool(env_ctx["is_raining_liquid"])
	if env_ctx.has("is_snowing") and bool(env_ctx["is_snowing"]):
		return false
	if k != null and k.has_method("is_currently_raining"):
		var w_id := String(k.call("_resolve_live_weather_id")) if k.has_method("_resolve_live_weather_id") else ""
		if w_id.find("snow") >= 0:
			return false
		return bool(k.call("is_currently_raining"))
	return false


static func _is_meteor_night(k: Node, hour: int, env_ctx: Dictionary = {}) -> bool:
	if hour >= 5 and hour < 19:
		return false
	if env_ctx.has("is_meteor_night"):
		return bool(env_ctx["is_meteor_night"])
	if k != null and k.get("starlight") != null:
		var sl: Variant = k.starlight
		if sl.has_method("is_meteor_night_active"):
			return bool(sl.call("is_meteor_night_active"))
		if bool(sl.get("is_meteor_night")) or bool(sl.get("shower_active")):
			return true
	return false


static func _is_co_focus_active(k: Node) -> bool:
	if k != null and k.get("nook_miles") != null and k.nook_miles.has_method("is_co_focus_active"):
		return bool(k.nook_miles.call("is_co_focus_active"))
	if k != null and k.get("autonomy") != null and k.autonomy.has_method("is_co_focus_serene"):
		return bool(k.autonomy.call("is_co_focus_serene"))
	return false


static func find_nearest_eaves_pos(k: Node, origin: Vector3, max_dist: float = 8.0) -> Vector3:
	if k == null or k.get("tile_map") == null:
		return Vector3.INF
	var tm: Variant = k.get("tile_map")
	var candidates: Array[Vector3] = []
	if k.get("onboarding") != null:
		var ptc: Vector2i = k.onboarding.get("player_tent_cell") as Vector2i
		if ptc.x >= 0:
			candidates.append(tm.cell_center_world(ptc.x + 1, ptc.y + 3))
	if k.get("villagers") != null:
		var porch_c := Autonomy.resolve_cabin_porch_cell(k.villagers, tm, null, MANAGER)
		if porch_c.x >= 0:
			candidates.append(tm.cell_center_world(porch_c.x, porch_c.y))
	var pls_v: Variant = tm.get("placements")
	if pls_v is Dictionary:
		for pv in (pls_v as Dictionary).values():
			if not (pv is Dictionary):
				continue
			var pd := pv as Dictionary
			var iid := String(pd.get("item_id", "")).to_lower()
			var db_sh: Variant = k.get("db")
			var is_shelter: bool = RAIN_SHELTER_ITEM_IDS.has(iid) or (db_sh != null and db_sh.has_method("item_has_tag") and bool(db_sh.call("item_has_tag", iid, "shelter")))
			if is_shelter:
				candidates.append(tm.cell_center_world(int(pd.get("cx", 0)), int(pd.get("cz", 0))))
	var oc: Vector2i = tm.world_to_cell(origin.x, origin.z) if tm.has_method("world_to_cell") else Vector2i(int(floor(origin.x * 0.5)), int(floor(origin.z * 0.5)))
	var r_cells := clampi(int(ceilf(max_dist * 0.5)), 1, 5)
	for dz in range(-r_cells, r_cells + 1):
		for dx in range(-r_cells, r_cells + 1):
			var cx := oc.x + dx
			var cz := oc.y + dz
			if tm.has_method("in_bounds") and not bool(tm.call("in_bounds", cx, cz)):
				continue
			var wp: Vector3 = tm.cell_center_world(cx, cz)
			if Vector2(wp.x - origin.x, wp.z - origin.z).length() > max_dist:
				continue
			var sh := Chemistry.compute_rain_shelter_at(tm, wp, false)
			if String(sh["source"]) == Chemistry.SHELTER_SOURCE_VOXEL and bool(sh["blocks_rain"]):
				candidates.append(wp)
	var best := Vector3.INF
	var best_d := max_dist
	for wp in candidates:
		var d := Vector2(wp.x - origin.x, wp.z - origin.z).length()
		if d <= best_d:
			best_d = d
			best = wp
	return best


static func find_nearest_lit_campfire(k: Node, origin: Vector3, max_dist: float = 5.5) -> Vector3:
	if k == null:
		return Vector3.INF
	var best := Vector3.INF
	var best_d := max_dist
	if k.get("world_props") != null and k.world_props.get("_campfire_nodes") is Array:
		for fn_v in (k.world_props.get("_campfire_nodes") as Array):
			var fn := fn_v as Node3D
			if fn == null or not is_instance_valid(fn) or not fn.is_inside_tree():
				continue
			var d := Vector2(fn.global_position.x - origin.x, fn.global_position.z - origin.z).length()
			if d < best_d:
				best_d = d
				best = fn.global_position
	if k.get("tile_map") != null:
		var off_lights: Dictionary = k.get("_outdoor_light_off_pids") as Dictionary if (k.get("_outdoor_light_off_pids") is Dictionary) else {}
		for pv in k.tile_map.placements.values():
			var pd := pv as Dictionary
			if String(pd.get("item_id", "")) != "furn_campfire" or off_lights.has(String(pd.get("id", ""))):
				continue
			var fw: Vector3 = k.tile_map.cell_center_world(int(pd.get("cx", 0)), int(pd.get("cz", 0)))
			var df := Vector2(fw.x - origin.x, fw.z - origin.z).length()
			if df < best_d:
				best_d = df
				best = fw
	return best


static func find_prioritized_showcase_target(k: Node) -> Dictionary:
	## E5 keepsake/UGC-prioritized porch/home drop-in target finder:
	## Priority 1: meta["keepsake"] == true items. Priority 2: UGC creations (`ugc_*` or "ugc" tag).
	if k == null:
		return {}
	var db: Variant = k.get("db")
	var best_ks := {}
	var best_ugc := {}
	var stg_f: Variant = k.get("_interior_stage")
	if stg_f != null and bool(stg_f.get("is_active")) and String(stg_f.get("site_id")) == "home:player":
		for it_v in (stg_f.call("get_room_items") as Array):
			if not (it_v is Dictionary):
				continue
			var it := it_v as Dictionary
			var iid := String(it.get("id", ""))
			var uid := String(it.get("uid", ""))
			var md: Dictionary = (it.get("meta", {}) as Dictionary) if (it.get("meta") is Dictionary) else {}
			var is_ks := bool(md.get("keepsake", false))
			var is_ugc: bool = bool(iid.begins_with("ugc_") or (db != null and db.has_method("item_has_tag") and bool(db.call("item_has_tag", iid, "ugc"))))
			if not is_ks and not is_ugc:
				continue
			var ent: Dictionary = stg_f.call("get_furniture_entry", uid) as Dictionary
			var wp: Vector3 = ent.get("world_pos", Vector3.ZERO) as Vector3
			var rec := {"priority_kind": "keepsake" if is_ks else "ugc", "item_id": iid, "uid": uid, "world_pos": wp, "inside": true}
			if is_ks:
				best_ks = rec
				break
			elif best_ugc.is_empty():
				best_ugc = rec
		return best_ks if not best_ks.is_empty() else best_ugc

	if k.get("tile_map") == null or k.get("onboarding") == null:
		return {}
	var ptc: Vector2i = k.onboarding.get("player_tent_cell") as Vector2i
	if ptc.x < 0:
		return {}
	var porch_w: Vector3 = k.tile_map.cell_center_world(ptc.x + 1, ptc.y + 3)
	for pv in k.tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var pd := pv as Dictionary
		var iid := String(pd.get("item_id", ""))
		var md: Dictionary = (pd.get("meta", {}) as Dictionary) if (pd.get("meta") is Dictionary) else {}
		var is_ks := bool(md.get("keepsake", false))
		var is_ugc: bool = bool(iid.begins_with("ugc_") or (db != null and db.has_method("item_has_tag") and bool(db.call("item_has_tag", iid, "ugc"))))
		if not is_ks and not is_ugc:
			continue
		var wp: Vector3 = k.tile_map.cell_center_world(int(pd.get("cx", 0)), int(pd.get("cz", 0)))
		if Vector2(wp.x - porch_w.x, wp.z - porch_w.z).length() > 11.0:
			continue
		var rec := {"priority_kind": "keepsake" if is_ks else "ugc", "item_id": iid, "pid": String(pd.get("id", "")), "world_pos": wp, "inside": false}
		if is_ks:
			best_ks = rec
			break
		elif best_ugc.is_empty():
			best_ugc = rec
	return best_ks if not best_ks.is_empty() else best_ugc


static func find_shared_discovery_target(k: Node, origin: Vector3, max_dist: float = 8.5) -> Dictionary:
	## E6 discovery finder: fluttering butterfly, nearby fish shadow, or blooming hybrid flower.
	if k == null:
		return {}
	if k.get("bugs") != null and k.bugs.get("active_bugs") is Dictionary:
		for bv in (k.bugs.get("active_bugs") as Dictionary).values():
			if not (bv is Dictionary):
				continue
			var bd := bv as Dictionary
			if bool(bd.get("is_swarm", false)) or not bd.has("world_pos"):
				continue
			var bp: Vector3 = bd["world_pos"] as Vector3
			if Vector2(bp.x - origin.x, bp.z - origin.z).length() <= max_dist:
				return {"discovery_kind": "butterfly", "item_id": String(bd.get("bug_id", "")), "world_pos": bp}
	if k.get("fishing") != null and k.fishing.get("active_shadows") is Dictionary:
		for fv in (k.fishing.get("active_shadows") as Dictionary).values():
			if not (fv is Dictionary):
				continue
			var fd := fv as Dictionary
			if not fd.has("world_pos"):
				continue
			var fp: Vector3 = fd["world_pos"] as Vector3
			if Vector2(fp.x - origin.x, fp.z - origin.z).length() <= max_dist:
				return {"discovery_kind": "fish", "item_id": String(fd.get("fish_id", "")), "world_pos": fp}
	if k.get("tile_map") != null:
		for pv in k.tile_map.placements.values():
			if not (pv is Dictionary):
				continue
			var pd := pv as Dictionary
			if String(pd.get("kind", "")) != "flower":
				continue
			var md: Dictionary = (pd.get("meta", {}) as Dictionary) if (pd.get("meta") is Dictionary) else {}
			var col_s := String(md.get("color", pd.get("variant", ""))).strip_edges().to_lower()
			var is_hyb := bool(md.get("is_hybrid", false)) or HYBRID_FLOWER_COLORS.has(col_s)
			if not is_hyb:
				continue
			var fw: Vector3 = k.tile_map.cell_center_world(int(pd.get("cx", 0)), int(pd.get("cz", 0)))
			if Vector2(fw.x - origin.x, fw.z - origin.z).length() <= max_dist:
				return {"discovery_kind": "hybrid", "item_id": String(pd.get("item_id", "")), "world_pos": fw}
	return {}


func evaluate_candidates(k: Node, env_ctx: Dictionary = {}) -> Array[Dictionary]:
	## Pure read-only evaluation of eligible E1-E6 duo micro-events.
	var out: Array[Dictionary] = []
	if not _has_duo_autonomy_control(k):
		return out
	var actors := _resolve_duo_actors(k)
	if actors.is_empty():
		return out
	var inside := bool(actors["inside"])
	var dist_m := float(actors["dist_m"])
	var hero_pos: Vector3 = actors["hero_pos"] as Vector3
	var partner_pos: Vector3 = actors["partner_pos"] as Vector3
	var mid_pos := (hero_pos + partner_pos) * 0.5
	var hour := _get_clock_hour(k, env_ctx)
	var raining_liquid := _is_liquid_rain(k, env_ctx)
	var co_focus := _is_co_focus_active(k)

	# E4: Indoor music accompaniment (allowed even quietly during co-focus if vinyl/instrument active)
	if inside and dist_m <= 8.0 and not per_event_cooldowns.has(EVENT_E4_INDOOR_MUSIC):
		var song_playing := k.get("concert") != null and not String(k.concert.get("active_indoor_song_id")).is_empty()
		var has_music_item := false
		var music_pos := mid_pos
		var stg_m: Variant = k.get("_interior_stage")
		if stg_m != null and k.get("db") != null:
			for it_v in (stg_m.call("get_room_items") as Array):
				var it := it_v as Dictionary
				var iid := String(it.get("id", ""))
				if bool(k.db.item_has_tag(iid, "music")) or iid in ["camp_radio", "furn_record_player"]:
					var ent: Dictionary = stg_m.call("get_furniture_entry", String(it.get("uid", ""))) as Dictionary
					if ent.has("world_pos"):
						music_pos = ent["world_pos"] as Vector3
					has_music_item = true
					break
		if song_playing or has_music_item:
			out.append({"event_id": EVENT_E4_INDOOR_MUSIC, "focus_pos": music_pos, "priority": 3})

	# Suppress lively/outdoor emergent triggers while Pomodoro Co-Focus serenity is active
	if co_focus:
		return out

	# E1: Rain-eaves shelter (liquid rain ONLY, never snow)
	if not inside and raining_liquid and dist_m <= 7.0 and not per_event_cooldowns.has(EVENT_E1_RAIN_EAVES):
		var eaves := find_nearest_eaves_pos(k, mid_pos, 8.0)
		if eaves.is_finite():
			out.append({"event_id": EVENT_E1_RAIN_EAVES, "focus_pos": eaves + Vector3(0.0, 0.4, 2.0), "eaves_pos": eaves, "priority": 5})

	# E2: Meteor stargazing (clear night + meteor shower)
	if not inside and not raining_liquid and dist_m <= 10.0 and _is_meteor_night(k, hour, env_ctx) and not per_event_cooldowns.has(EVENT_E2_METEOR_STARGAZE):
		out.append({"event_id": EVENT_E2_METEOR_STARGAZE, "focus_pos": mid_pos + Vector3(0.0, 4.0, 0.0), "priority": 5})

	# E3: Campfire warm-hands & hum (dry evening/night near lit campfire)
	if not inside and not raining_liquid and (hour >= 17 or hour < 7) and dist_m <= 7.5 and not per_event_cooldowns.has(EVENT_E3_CAMPFIRE_HUM):
		var fire_p := find_nearest_lit_campfire(k, mid_pos, 5.5)
		if fire_p.is_finite():
			out.append({"event_id": EVENT_E3_CAMPFIRE_HUM, "focus_pos": fire_p, "priority": 4})

	# E5: Keepsake/UGC-prioritized porch or home drop-in (off-duty or visiting home)
	var off_duty_or_inside := inside or not Autonomy.is_partner_work_hours(hour)
	if off_duty_or_inside and dist_m <= 9.0 and not per_event_cooldowns.has(EVENT_E5_KEEPSAKE_PORCH_DROPIN):
		var show_t := find_prioritized_showcase_target(k)
		if not show_t.is_empty():
			out.append({
				"event_id": EVENT_E5_KEEPSAKE_PORCH_DROPIN,
				"focus_pos": show_t["world_pos"],
				"priority_kind": show_t["priority_kind"],
				"item_id": show_t["item_id"],
				"priority": 4 if String(show_t["priority_kind"]) == "keepsake" else 3,
			})

	# E6: Shared butterfly / fish / hybrid flower discovery
	if not inside and not raining_liquid and dist_m <= 8.0 and not per_event_cooldowns.has(EVENT_E6_SHARED_DISCOVERY):
		var disc := find_shared_discovery_target(k, mid_pos, 8.5)
		if not disc.is_empty():
			out.append({
				"event_id": EVENT_E6_SHARED_DISCOVERY,
				"focus_pos": disc["world_pos"],
				"discovery_kind": disc["discovery_kind"],
				"item_id": disc["item_id"],
				"priority": 3,
			})

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("priority", 0)) > int(b.get("priority", 0)))
	return out


func try_trigger_event(
	k: Node,
	event_id: String,
	target_info: Dictionary = {},
	ignore_cooldown: bool = false
) -> Dictionary:
	if not ALL_EVENTS.has(event_id):
		return {"ok": false, "reason": "unknown_event"}
	if is_event_active():
		return {"ok": false, "reason": "event_already_active"}
	if not ignore_cooldown and (global_cooldown_sec > 0.0 or per_event_cooldowns.has(event_id)):
		return {"ok": false, "reason": "on_cooldown"}
	if not _has_duo_autonomy_control(k):
		return {"ok": false, "reason": "control_unavailable"}
	var actors := _resolve_duo_actors(k)
	if actors.is_empty():
		return {"ok": false, "reason": "actors_unavailable"}
	var gens := _capture_control_gens(k)
	var rng := _get_rng(k)
	_seq += 1
	var dur := rng.randf_range(10.0, 16.0)
	var focus_pos: Vector3 = target_info.get("focus_pos", ((actors["hero_pos"] as Vector3) + (actors["partner_pos"] as Vector3)) * 0.5) as Vector3
	active_event = {
		"id": "duo_%d" % _seq,
		"event_id": event_id,
		"hero_gen": int(gens["hero_gen"]),
		"partner_gen": int(gens["partner_gen"]),
		"focus_pos": focus_pos,
		"meta": target_info.duplicate(true),
		"remaining_sec": dur,
		"beat_cd": 4.8,
		"beat_idx": 0,
	}
	global_cooldown_sec = rng.randf_range(GLOBAL_COOLDOWN_MIN_SEC, GLOBAL_COOLDOWN_MAX_SEC)
	per_event_cooldowns[event_id] = PER_EVENT_COOLDOWN_SEC
	_play_duo_beat(k, actors, active_event)
	event_started.emit(active_event.duplicate(true))
	return {"ok": true, "event": active_event.duplicate(true)}


func notify_instrument_note(k: Node, note_pos: Vector3) -> Dictionary:
	## Wave 2 hook for G3 IslePentatonicBar.note_played -> cues nearby off-duty Partner hum_sway (<= 8m) via E4!
	if k == null or not _has_duo_autonomy_control(k):
		return {"ok": false, "reason": "control_unavailable"}
	var actors := _resolve_duo_actors(k)
	if actors.is_empty():
		return {"ok": false, "reason": "actors_unavailable"}
	var partner: Variant = actors["partner"]
	var pp: Vector3 = actors["partner_pos"] as Vector3
	if Vector2(pp.x - note_pos.x, pp.z - note_pos.z).length() > 8.0:
		return {"ok": false, "reason": "partner_too_far"}
	var hour := _get_clock_hour(k)
	if not bool(actors["inside"]) and Autonomy.is_partner_work_hours(hour):
		return {"ok": false, "reason": "partner_on_duty"}
	if not is_event_active():
		return try_trigger_event(k, EVENT_E4_INDOOR_MUSIC, {"focus_pos": note_pos, "source": "instrument"}, true)
	if partner.has_method("play_tool_action"):
		partner.call("play_tool_action", "hum_sway", note_pos)
	if partner.has_method("show_pixel_bubble"):
		partner.call("show_pixel_bubble", "music", "", 2.4)
	return {"ok": true, "accompanied": true}


func notify_discovery(k: Node, discovery_kind: String, world_pos: Vector3, item_id: String = "") -> Dictionary:
	return try_trigger_event(k, EVENT_E6_SHARED_DISCOVERY, {
		"discovery_kind": discovery_kind,
		"focus_pos": world_pos,
		"item_id": item_id,
	}, false)


func _play_duo_beat(_k: Node, actors: Dictionary, ev: Dictionary) -> void:
	var hero: Variant = actors["hero"]
	var partner: Variant = actors["partner"]
	var hp: Vector3 = actors["hero_pos"] as Vector3
	var pp: Vector3 = actors["partner_pos"] as Vector3
	var fpos: Vector3 = ev.get("focus_pos", (hp + pp) * 0.5) as Vector3
	var eid := String(ev.get("event_id", ""))
	var meta: Dictionary = ev.get("meta", {}) as Dictionary
	var beat_i := int(ev.get("beat_idx", 0))
	var hero_seated: bool = bool(hero.has_method("is_seated_or_seating") and bool(hero.call("is_seated_or_seating")))
	var partner_seated: bool = bool(partner.has_method("is_seated_or_seating") and bool(partner.call("is_seated_or_seating")))

	match eid:
		EVENT_E1_RAIN_EAVES:
			if hero.has_method("look_at_curiosity"):
				hero.call("look_at_curiosity", fpos, 3.4, false)
			if partner.has_method("look_at_curiosity"):
				partner.call("look_at_curiosity", fpos, 3.4, false)
			if not hero_seated and hero.has_method("play_tool_action"):
				hero.call("play_tool_action", "sky_gaze_wish")
			if not partner_seated and partner.has_method("play_tool_action"):
				partner.call("play_tool_action", "sky_gaze_wish")
			if hero.has_method("show_pixel_bubble"):
				hero.call("show_pixel_bubble", "tea" if (beat_i % 2 == 0) else "heart", "", 2.8)
			if partner.has_method("show_pixel_bubble"):
				partner.call("show_pixel_bubble", "leaf" if (beat_i % 2 == 0) else "tea", "", 2.8)

		EVENT_E2_METEOR_STARGAZE:
			if not hero_seated and hero.has_method("play_tool_action"):
				hero.call("play_tool_action", "sky_gaze_wish")
			if not partner_seated and partner.has_method("play_tool_action"):
				partner.call("play_tool_action", "sky_gaze_wish")
			if hero.has_method("show_pixel_bubble"):
				hero.call("show_pixel_bubble", "star", "", 3.0)
			if partner.has_method("show_pixel_bubble"):
				partner.call("show_pixel_bubble", "sparkle" if (beat_i % 2 == 0) else "star", "", 3.0)

		EVENT_E3_CAMPFIRE_HUM:
			if not hero_seated and hero.has_method("face_towards_world_pos"):
				hero.call("face_towards_world_pos", fpos, 4.0)
			if not partner_seated and partner.has_method("face_towards_world_pos"):
				partner.call("face_towards_world_pos", fpos, 4.0)
			if hero.has_method("play_tool_action"):
				hero.call("play_tool_action", "warm_hands" if (beat_i % 2 == 0) else "hum_sway", fpos)
			if partner.has_method("play_tool_action"):
				partner.call("play_tool_action", "hum_sway" if (beat_i % 2 == 0) else "warm_hands", fpos)
			if hero.has_method("show_pixel_bubble"):
				hero.call("show_pixel_bubble", "fire", "", 2.6)
			if partner.has_method("show_pixel_bubble"):
				partner.call("show_pixel_bubble", "music", "", 2.6)

		EVENT_E4_INDOOR_MUSIC:
			if hero.has_method("play_tool_action"):
				hero.call("play_tool_action", "hum_sway", fpos)
			if partner.has_method("play_tool_action"):
				partner.call("play_tool_action", "hum_sway", fpos)
			if partner.has_method("look_at_curiosity"):
				partner.call("look_at_curiosity", hp + Vector3(0.0, 0.95, 0.0), 2.8, true)
			if hero.has_method("show_pixel_bubble"):
				hero.call("show_pixel_bubble", "music", "", 2.6)
			if partner.has_method("show_pixel_bubble"):
				partner.call("show_pixel_bubble", "heart" if (beat_i % 2 == 1) else "music", "", 2.6)

		EVENT_E5_KEEPSAKE_PORCH_DROPIN:
			var p_kind := String(meta.get("priority_kind", "keepsake"))
			if not partner_seated and partner.has_method("face_towards_world_pos"):
				partner.call("face_towards_world_pos", fpos, 4.2)
			if partner.has_method("look_at_curiosity"):
				partner.call("look_at_curiosity", fpos + Vector3(0.0, 0.55, 0.0), 3.4, true)
			if partner.has_method("play_tool_action"):
				partner.call("play_tool_action", "interact_touch", fpos)
			if partner.has_method("show_pixel_bubble"):
				partner.call("show_pixel_bubble", "star" if p_kind == "keepsake" else "sparkle", "", 2.8)
			if hero.has_method("look_at_curiosity"):
				hero.call("look_at_curiosity", pp + Vector3(0.0, 0.95, 0.0), 2.8, true)
			if hero.has_method("show_pixel_bubble"):
				hero.call("show_pixel_bubble", "heart" if (beat_i % 2 == 0) else "happy", "", 2.6)

		EVENT_E6_SHARED_DISCOVERY:
			var d_kind := String(meta.get("discovery_kind", "butterfly"))
			var d_em := "fish" if d_kind == "fish" else ("flower" if d_kind == "hybrid" else "sparkle")
			if not hero_seated and hero.has_method("face_towards_world_pos"):
				hero.call("face_towards_world_pos", fpos, 4.2)
			if not partner_seated and partner.has_method("face_towards_world_pos"):
				partner.call("face_towards_world_pos", fpos, 4.2)
			if hero.has_method("look_at_curiosity"):
				hero.call("look_at_curiosity", fpos + Vector3(0.0, 0.3, 0.0), 3.2, true)
			if partner.has_method("look_at_curiosity"):
				partner.call("look_at_curiosity", fpos + Vector3(0.0, 0.3, 0.0), 3.2, true)
			if hero.has_method("show_pixel_bubble"):
				hero.call("show_pixel_bubble", d_em, "", 2.8)
			if partner.has_method("show_pixel_bubble"):
				partner.call("show_pixel_bubble", "heart" if (beat_i % 2 == 1) else d_em, "", 2.8)

	event_beat.emit(ev.duplicate(true), beat_i)


func tick(k: Node, delta: float, env_ctx: Dictionary = {}) -> void:
	if is_nan(delta) or not is_finite(delta) or delta <= 0.0:
		return
	# Coastal Pulse always ticks its pure-runtime curiosity timer so exploration never hits >40s droughts
	step_curiosity_director(delta, env_ctx, k)
	if k == null:
		return
	if global_cooldown_sec > 0.0 and active_event.is_empty():
		global_cooldown_sec = maxf(0.0, global_cooldown_sec - delta)
	for ek in per_event_cooldowns.keys():
		var rem_c := float(per_event_cooldowns[ek]) - delta
		if rem_c <= 0.0:
			per_event_cooldowns.erase(ek)
		else:
			per_event_cooldowns[ek] = rem_c

	if not active_event.is_empty():
		if not _control_gens_valid(k, active_event):
			cancel_active_event("control_gen_changed")
			return
		var actors := _resolve_duo_actors(k)
		if actors.is_empty():
			cancel_active_event("actors_unavailable")
			return
		var rem_e := float(active_event.get("remaining_sec", 0.0)) - delta
		if rem_e <= 0.0:
			cancel_active_event("completed")
			return
		active_event["remaining_sec"] = rem_e
		var b_cd := float(active_event.get("beat_cd", 4.8)) - delta
		if b_cd <= 0.0:
			active_event["beat_cd"] = _get_rng(k).randf_range(4.4, 6.2)
			active_event["beat_idx"] = int(active_event.get("beat_idx", 0)) + 1
			_play_duo_beat(k, actors, active_event)
		else:
			active_event["beat_cd"] = b_cd
		return

	if global_cooldown_sec > 0.0:
		return
	_scan_accum += delta
	if _scan_accum < SCAN_INTERVAL_SEC:
		return
	_scan_accum = 0.0
	var cands := evaluate_candidates(k, env_ctx)
	if cands.is_empty():
		return
	var pick := cands[0]
	var trig := try_trigger_event(k, String(pick["event_id"]), pick, false)
	if bool(trig.get("ok", false)):
		record_discovery_pulse("duo_glimpse", pick.get("focus_pos", Vector3.ZERO) as Vector3, String(pick["event_id"]))


# =============================================================================
# Variant 1 (Coastal Pulse): Adaptive 35-40s Curiosity Director
# =============================================================================

func _get_pulse_rng(seed_hint: int = 0) -> RandomNumberGenerator:
	if _pulse_rng == null:
		_pulse_rng = RandomNumberGenerator.new()
		_pulse_rng.seed = (seed_hint if seed_hint != 0 else 20261230) ^ 0x5A17C0A5
	return _pulse_rng


func set_pulse_seed(seed_val: int) -> void:
	_pulse_rng = RandomNumberGenerator.new()
	_pulse_rng.seed = seed_val ^ 0x5A17C0A5


func _compute_next_pulse_target(env_ctx: Dictionary = {}) -> float:
	var rng := _get_pulse_rng()
	var is_exploring := bool(env_ctx.get("exploring", true))
	var base := PULSE_TARGET_INTERVAL_SEC if is_exploring else 38.0
	var jitter := rng.randf_range(-1.5, 1.5)
	if bool(env_ctx.get("is_raining_liquid", false)):
		base -= 1.0 # Rainy shelter & drip cues feel alive around ~35.5s
	return clampf(base + jitter, PULSE_MIN_INTERVAL_SEC, PULSE_MAX_INTERVAL_SEC - 0.5)


func _pick_pulse_anchor_kind(env_ctx: Dictionary = {}) -> String:
	var hour := int(env_ctx.get("hour", 12))
	var raining := bool(env_ctx.get("is_raining_liquid", false))
	var near_coast := bool(env_ctx.get("near_coast", false)) or bool(env_ctx.get("near_water", false))
	var has_aroma := bool(env_ctx.get("hot_dish_aroma", false))
	var inside := bool(env_ctx.get("inside", false))
	var pool: Array[String] = []
	if has_aroma:
		pool.append("aroma_drift")
	if raining and not inside:
		pool.append("eaves_drip")
	if (hour >= 19 or hour < 5) and not raining:
		pool.append("lantern_moth")
	if near_coast and not inside:
		pool.append("shoreline_glint")
		pool.append("ripple_ring")
	if not inside and not raining:
		pool.append("canopy_rustle")
		pool.append("bloom_pulse")
	if pool.is_empty():
		pool = ["canopy_rustle", "bloom_pulse", "shoreline_glint", "ripple_ring"]
	if pool.size() > 1 and pool.has(pulse_last_kind):
		pool.erase(pulse_last_kind)
	var rng := _get_pulse_rng()
	return pool[rng.randi_range(0, pool.size() - 1)]


func record_discovery_pulse(kind: String, world_pos: Vector3 = Vector3.ZERO, source: String = "natural") -> Dictionary:
	## Registers a discovery/curiosity event while enforcing the anti-spam guard (>= 28s).
	if source == "coastal_pulse" and pulse_since_last_sec < PULSE_SPAM_GUARD_SEC:
		_pulse_spam_blocked += 1
		return {"ok": false, "reason": "spam_guarded", "since_last_sec": pulse_since_last_sec}
	if source != "coastal_pulse" and not active_pulse.is_empty() and pulse_since_last_sec < PULSE_SPAM_GUARD_SEC:
		_pulse_spam_blocked += 1
		return {"ok": false, "reason": "spam_guarded", "since_last_sec": pulse_since_last_sec}
	var interval := pulse_since_last_sec
	if _pulse_seq > 0 and source == "coastal_pulse":
		_pulse_intervals.append(interval)
	elif _pulse_seq > 0 and interval >= PULSE_SPAM_GUARD_SEC:
		_pulse_intervals.append(interval)
	_pulse_seq += 1
	pulse_since_last_sec = 0.0
	pulse_last_kind = kind
	pulse_next_target_sec = _compute_next_pulse_target({})
	var cue_id := "meteor_chime" if kind in ["lantern_moth", "aroma_drift"] else ("water_plop" if kind in ["shoreline_glint", "ripple_ring"] else "tree_rustle")
	active_pulse = {
		"seq": _pulse_seq,
		"kind": kind,
		"source": source,
		"focus_pos": world_pos,
		"time_sec": pulse_elapsed_sec,
		"interval_sec": interval,
		"remaining_sec": PULSE_DISPLAY_DURATION_SEC,
		"sound_cue_id": cue_id,
		"sound_priority": 1, # P1 diegetic discovery cue
		"popup_text": "",    # Strict zero-popup invariant
		"gaze_enabled": true,
	}
	pulse_history.append(active_pulse.duplicate(true))
	while pulse_history.size() > PULSE_HISTORY_CAP:
		pulse_history.pop_front()
	curiosity_pulse_triggered.emit(active_pulse.duplicate(true))
	return {"ok": true, "pulse": active_pulse.duplicate(true)}


func step_curiosity_director(delta: float, env_ctx: Dictionary = {}, k: Node = null) -> Dictionary:
	## Advances the 35-40s Coastal Pulse director. Works identically headless (k == null) or in-world!
	if is_nan(delta) or not is_finite(delta) or delta <= 0.0:
		return {}
	pulse_elapsed_sec += delta
	pulse_since_last_sec += delta
	if not active_pulse.is_empty():
		var rem := float(active_pulse.get("remaining_sec", 0.0)) - delta
		if rem <= 0.0:
			active_pulse.clear()
		else:
			active_pulse["remaining_sec"] = rem
	# Respect Pomodoro Co-Focus serenity — suppress distracting visual/sound pulses only when serene
	if bool(env_ctx.get("co_focus", false)) or (k != null and _is_co_focus_active(k)):
		return {}
	# Guarantee zero >40s droughts while never spamming under 30s
	var should_fire := pulse_since_last_sec >= PULSE_MAX_INTERVAL_SEC or pulse_since_last_sec >= pulse_next_target_sec
	if not should_fire or pulse_since_last_sec < PULSE_SPAM_GUARD_SEC:
		return {}
	var chosen_kind := _pick_pulse_anchor_kind(env_ctx)
	var origin: Vector3 = env_ctx.get("player_pos", Vector3.ZERO) as Vector3
	if k != null:
		var ha: Variant = k.get("player_actor")
		if ha != null and is_instance_valid(ha) and ha.get("current_anchor_pos") is Vector3:
			origin = ha.get("current_anchor_pos") as Vector3
	var rng := _get_pulse_rng()
	var ang := rng.randf_range(0.0, TAU)
	var dist := rng.randf_range(3.5, 9.5)
	var focus_pos := origin + Vector3(cos(ang) * dist, 0.35, sin(ang) * dist)
	var res := record_discovery_pulse(chosen_kind, focus_pos, "coastal_pulse")
	if bool(res.get("ok", false)):
		pulse_next_target_sec = _compute_next_pulse_target(env_ctx)
		if k != null:
			var pa: Variant = k.get("player_actor")
			if pa != null and is_instance_valid(pa) and pa.has_method("look_at_curiosity"):
				pa.call("look_at_curiosity", focus_pos, 2.8, false)
	return res


func react_to_aroma(k: Node, dish_pos: Vector3, dish_info: Dictionary = {}) -> Dictionary:
	## Systemic interaction hook: hot custom-dish aroma draws nearby resident gaze & delight bubble.
	var dish_id := String(dish_info.get("dish_id", "dish_custom"))
	var reacted := false
	if k != null:
		var actors := _resolve_duo_actors(k)
		if not actors.is_empty():
			var pp: Vector3 = actors["partner_pos"] as Vector3
			var partner: Variant = actors["partner"]
			if Vector2(pp.x - dish_pos.x, pp.z - dish_pos.z).length() <= 10.2:
				if partner.has_method("look_at_curiosity"):
					partner.call("look_at_curiosity", dish_pos + Vector3(0.0, 0.45, 0.0), 3.2, true)
				if partner.has_method("show_pixel_bubble"):
					partner.call("show_pixel_bubble", "heart" if bool(dish_info.get("is_custom", false)) else "tea", "", 2.6)
				reacted = true
	var pulse_res := {}
	if pulse_since_last_sec >= PULSE_SPAM_GUARD_SEC:
		pulse_res = record_discovery_pulse("aroma_drift", dish_pos, dish_id)
	return {"ok": true, "partner_reacted": reacted, "dish_id": dish_id, "pulse": pulse_res}


func get_curiosity_telemetry() -> Dictionary:
	var min_i := 9999.0
	var max_i := 0.0
	var sum_i := 0.0
	var droughts := 0
	var spam := 0
	for iv in _pulse_intervals:
		min_i = minf(min_i, iv)
		max_i = maxf(max_i, iv)
		sum_i += iv
		if iv > PULSE_MAX_INTERVAL_SEC + 0.05:
			droughts += 1
		if iv < PULSE_SPAM_GUARD_SEC - 0.05:
			spam += 1
	var count := _pulse_intervals.size()
	return {
		"total_pulses": _pulse_seq,
		"interval_count": count,
		"min_interval_sec": 0.0 if count == 0 else min_i,
		"max_interval_sec": 0.0 if count == 0 else max_i,
		"mean_interval_sec": 0.0 if count == 0 else (sum_i / float(count)),
		"droughts_over_40s": droughts,
		"spam_under_28s": spam,
		"spam_blocked": _pulse_spam_blocked,
		"elapsed_sec": pulse_elapsed_sec,
		"since_last_sec": pulse_since_last_sec,
		"active_pulse": active_pulse.duplicate(true),
		"popup_count": 0,
	}


func evaluate_aroma_attraction(
	k: Node,
	chem: Variant,
	env_ctx: Dictionary = {},
	resident_prefs: Dictionary = {}
) -> Array[Dictionary]:
	## Evaluates nearby resident reactions to active hot custom-dish aroma plumes in UgcContextChemistry.
	var reactions: Array[Dictionary] = []
	if chem == null or not chem.has_method("sample_aroma_at"):
		return reactions
	var weather_id := String(env_ctx.get("weather_id", ""))
	var raining := _is_liquid_rain(k, env_ctx)
	var is_indoor := bool(env_ctx.get("is_indoor", false))
	var tm: Variant = k.get("tile_map") if k != null else null
	var actors := _resolve_duo_actors(k)
	if actors.is_empty():
		return reactions
	var partner_pos: Vector3 = actors["partner_pos"] as Vector3
	var shelter := Chemistry.compute_rain_shelter_at(tm, partner_pos, is_indoor)
	var sf := float(shelter["shelter_factor"])
	var sample: Dictionary = chem.call("sample_aroma_at", partner_pos, weather_id, raining, sf) as Dictionary
	if float(sample.get("strength", 0.0)) <= 0.01:
		return reactions
	var src_pos: Vector3 = sample.get("world_pos", Vector3.INF) as Vector3
	var dist_m := Vector2(partner_pos.x - src_pos.x, partner_pos.z - src_pos.z).length() if src_pos.is_finite() else 0.0
	var src_id := String(sample.get("source_id", ""))
	var aroma_profile := {}
	if chem.get("active_aroma_sources") is Dictionary and (chem.get("active_aroma_sources") as Dictionary).has(src_id):
		aroma_profile = (chem.get("active_aroma_sources") as Dictionary)[src_id] as Dictionary
	else:
		aroma_profile = {
			"aroma_tag": String(sample.get("aroma_tag", "savory_broth")),
			"is_hot": bool(sample.get("is_hot", true)),
			"is_custom": bool(sample.get("is_custom", false)),
			"delight_emote": String(sample.get("delight_emote", "happy")),
			"intensity": float(sample.get("strength", 0.8)),
			"radius_m": 8.0,
		}
	var rx := FoodEcology.evaluate_aroma_resident_reaction(aroma_profile, resident_prefs, dist_m, raining, sf)
	if bool(rx.get("react", false)):
		reactions.append({
			"cid": MANAGER,
			"source_id": src_id,
			"dish_id": String(sample.get("dish_id", "")),
			"world_pos": src_pos,
			"dist_m": dist_m,
			"reaction_kind": String(rx["reaction_kind"]),
			"attraction_score": float(rx["attraction_score"]),
			"emote": String(rx["emote"]),
			"look_at": bool(rx.get("look_at", true)),
			"is_favorite": bool(rx.get("is_favorite", false)),
		})
	return reactions


func notify_aroma_plume(
	k: Node,
	aroma_profile: Dictionary,
	resident_pos: Vector3,
	weather_id: String = "",
	is_raining: bool = false,
	shelter_factor: float = 0.0,
	resident_prefs: Dictionary = {}
) -> Dictionary:
	## Direct headless/runtime trigger when a player serves a hot custom dish near a resident.
	if aroma_profile.is_empty():
		return {"ok": false, "reason": "empty_aroma"}
	var src_pos: Vector3 = aroma_profile.get("world_pos", Vector3.INF) as Vector3
	if not src_pos.is_finite() or not resident_pos.is_finite():
		return {"ok": false, "reason": "invalid_pos"}
	var dist_m := Vector2(resident_pos.x - src_pos.x, resident_pos.z - src_pos.z).length()
	var rx := FoodEcology.evaluate_aroma_resident_reaction(aroma_profile, resident_prefs, dist_m, is_raining, shelter_factor)
	if not bool(rx.get("react", false)):
		return {"ok": false, "reason": "out_of_range", "dist_m": dist_m}
	var co_focus := _is_co_focus_active(k)
	if k != null and _has_duo_autonomy_control(k):
		var actors := _resolve_duo_actors(k)
		if not actors.is_empty():
			var partner: Variant = actors["partner"]
			if partner.has_method("look_at_curiosity"):
				partner.call("look_at_curiosity", src_pos + Vector3(0.0, 0.45, 0.0), 3.2, true)
			if not co_focus and partner.has_method("show_pixel_bubble"):
				partner.call("show_pixel_bubble", String(rx["emote"]), "", 2.8)
			if not co_focus and String(rx["reaction_kind"]) in ["cozy_delight", "rainy_craving"] and partner.has_method("play_tool_action"):
				partner.call("play_tool_action", "hum_sway", src_pos)
	rx["ok"] = true
	rx["quiet_only"] = co_focus
	rx["weather_id"] = weather_id
	rx["dist_m"] = dist_m
	return rx


func tick_systemic_chemistry(k: Node, delta: float, chem: Variant, env_ctx: Dictionary = {}) -> Dictionary:
	## Unified runtime heartbeat coupling Weather x Shelter x Aroma x Ecology x 40s Coastal Pulse.
	var out := {
		"curiosity_anchor": {},
		"aroma_reactions": [],
		"ecology": {},
	}
	if is_nan(delta) or not is_finite(delta) or delta <= 0.0:
		return out
	var weather_id := String(env_ctx.get("weather_id", ""))
	var raining := _is_liquid_rain(k, env_ctx)
	if chem != null:
		if chem.has_method("tick_aroma_and_chemistry"):
			chem.call("tick_aroma_and_chemistry", delta, weather_id, raining)
		var player_pos: Vector3 = env_ctx.get("player_pos", Vector3.ZERO) as Vector3
		var tm: Variant = k.get("tile_map") if k != null else null
		if chem.has_method("evaluate_ecology_chemistry"):
			out["ecology"] = chem.call(
				"evaluate_ecology_chemistry",
				tm,
				player_pos,
				weather_id,
				raining,
				_get_clock_hour(k, env_ctx),
				String(env_ctx.get("season_id", "summer")),
				bool(env_ctx.get("is_indoor", false))
			)
		out["curiosity_anchor"] = step_curiosity_director(delta, env_ctx, k)
		out["aroma_reactions"] = evaluate_aroma_attraction(k, chem, env_ctx)
	return out


