extends RefCounted
class_name IsleFishing
## Authentic ACNH Fishing Engine:
## - 6 Habitats: river, pond, clifftop, river_mouth, sea, pier + hemisphere +6 month shift & live rain_only rules
## - Real 1..7 Shadow Sizes (7 = Shark w/ protruding dorsal fin), ZERO phantom fish spawning on empty cast!
## - True ACNH Behavior State Machine:
##     floating (river downstream bobber drift!) -> noticing (vision cone!) -> approaching (fish physically swims to bobber!)
##     -> nibbling (1..5 random taps w/ variable 0.65..1.65s cadence!) -> biting (heavy plunge, rarity-scaled window + golden rod bonus!)
## - Pond fish periodically turn 360°; river fish face upstream; running near water scares nearby fish shadows!
## - Cast Master consecutive catch streak + 32 playful ACNH-style Chinese catch quips + full-pocket safe handling.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const ValleyFishGenScript = preload("res://scripts/valley_fish_generator.gd")

const MAX_ACTIVE_SHADOWS: int = 4
const MIN_SHADOW_SPACING_CELLS: float = 6.5
const MAX_LOCAL_SHADOWS_PER_VIEW: int = 2
const DAILY_SPAWN_CAP: int = 20
const TOUR_SPAWN_CAP: int = 10
const CATCH_SPOT_COOLDOWN_S: float = 28.0
const CATCH_SPOT_COOLDOWN_RADIUS_M: float = 8.0
const VISION_RADIUS_M: float = 7.6
const VISION_COS_MIN: float = -0.18 # Generous front/side awareness (~100 deg half-cone)
const SPLASH_NOTICE_RADIUS_M: float = 4.20 # Bobber splash near a fish quickly gets attention
const CURIOSITY_RADIUS_M: float = 6.80 # Nearby fish slowly sense floating bobber/bait even if initially facing away
const APPROACH_SPEED_MPS: float = 1.95
const RIVER_DRIFT_MPS: float = 0.0
const RUN_SCARE_RADIUS_M: float = 3.1
const LURE_ATTRACT_INTERVAL_S: float = 0.20
const APPROACH_BACKUP_TIMEOUT_S: float = 1.20
const DIRS_4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

# G6 / G7 / G8 Culinary, Biome & Environment Modifiers
const BREEZY_PACE_BITE_BONUS_SEC: float = 0.10
const HIGH_TIDE_SHADOW_THRESHOLD: int = 5
const HIGH_TIDE_LARGE_FISH_MULT: float = 1.45
const LAKE_MIST_TROUT_MULT: float = 1.50
const FULL_MOON_NOCTURNAL_MULT: float = 1.45
const LAKE_COLD_WATER_TROUT_IDS: Array[String] = [
	"fish_lake_trout",
	"fish_golden_trout",
	"fish_char",
	"fish_cherry_salmon",
	"fish_whitefish",
	"fish_stringfish",
]
const LAKE_CREEL_ITEM_ID: String = "furn_lake_creel"
const MAX_PLACED_LAKE_CREELS: int = 4
const LAKE_CREEL_DURATION_SEC: float = 1200.0 # 20 min active runtime
const LAKE_CREEL_BENTHIC_FORAGE: Array[String] = [
	"forage_river_pebble",
	"forage_driftwood",
	"forage_moss_cap",
]

const FISH_QUIPS_ZH := {
	"fish_crucian_carp": "钓到了鲫鱼！今天也「鲫」极向上地生活吧～",
	"fish_dace": "钓到了雅罗鱼！清溪里闪闪发光的小优雅！",
	"fish_carp": "钓到了鲤鱼！池塘里慢悠悠的大个子！",
	"fish_koi": "钓到了锦鲤！好运气这不就游到手里啦！",
	"fish_goldfish": "钓到了金鱼！圆滚滚的像一盏游动的小灯笼～",
	"fish_killifish": "钓到了青鳉！虽小却充满元气呢！",
	"fish_crawfish": "钓到了螯虾！钳子挥舞得好精神呀！",
	"fish_frog": "钓到了青蛙！呱呱——它好像在夸你手气好！",
	"fish_black_bass": "钓到了黑鲈鱼！河里的老熟人又来报道啦！",
	"fish_yellow_perch": "钓到了黄鲈鱼！金灿灿的条纹真显眼！",
	"fish_loach": "钓到了泥鳅！滑溜溜差点从指缝溜走！",
	"fish_sweetfish": "钓到了香鱼！听说它带着淡淡的夏溪清香呢！",
	"fish_cherry_salmon": "钓到了樱花钩吻鲑！山涧悬崖里的春日珍宝！",
	"fish_char": "钓到了红点鲑！躲在悬崖激流里也被你发现了！",
	"fish_golden_trout": "钓到了金鳟！整条鱼像洒满了阳光金粉！",
	"fish_stringfish": "钓到了远东哲罗鱼！传说中的悬崖巨物到手！",
	"fish_salmon": "钓到了鲑鱼！逆流而上的勇气可嘉！",
	"fish_sturgeon": "钓到了鲟鱼！河口霸主，沉甸甸的手感！",
	"fish_dorado": "钓到了黄金河虎！闪耀着黄金般的霸气光泽！",
	"fish_arapaima": "钓到了巨骨舌鱼！这长度简直像一艘小船！",
	"fish_horse_mackerel": "钓到了竹荚鱼！大海每天都会送上的轻快问候～",
	"fish_sea_bass": "钓到了鲈鱼！哎呀，海里果然又遇见老朋友了！",
	"fish_red_snapper": "钓到了鲷鱼！红彤彤的真喜庆呀！",
	"fish_olive_flounder": "钓到了比目鱼！藏在海底沙地里也被你看穿啦！",
	"fish_squid": "钓到了鱿鱼！噗——差点喷出一口墨汁！",
	"fish_clownfish": "钓到了小丑鱼！橘白相间，可爱得像珊瑚礁精灵！",
	"fish_sea_butterfly": "钓到了海天使！冰海里翩翩起舞的小翅膀～",
	"fish_tuna": "钓到了金枪鱼！栈桥尽头的重量级大胜！",
	"fish_blue_marlin": "钓到了旗鱼！背鳍帅得像乘风破浪的帆！",
	"fish_great_white_shark": "钓到了大白鲨！居然靠一根鱼竿把它拉上来了！！",
	"fish_oarfish": "钓到了皇带鱼！传说中的深海银缎现身啦！",
	"fish_coelacanth": "钓到了腔棘鱼！雨幕中跨越亿年的活化石奇迹！！",
	"fish_lake_trout": "钓到了湖红点鲑！冷冽深湖里最矫健的身影！",
	"fish_whitefish": "钓到了银白鲑！鳞片映着松岚湖面的碎光呢～",
	"fish_lotus_carp": "钓到了青岚锦鲤！像从荷叶影里游出的碧玉！",
	"fish_lake_eel": "钓到了静湖青鳗！夜色湖底的神秘长客到手！",
}

var active_shadows: Dictionary = {} # uid -> {uid, fish_id, habitat, cell, shadow, price, world_pos, home_pos, facing, target_facing, turn_timer, ai_state, nibble_lunge, cruise_target, cruise_timer}
var fleeing_shadows: Array[Dictionary] = [] # Visual-only startled/escaped fish shadows dashing away before fade!
var player_owned_cast: bool = false
var cast_state: String = "idle": # idle, casting_flight, floating, noticing, approaching, waiting, nibbling, biting
	set(v):
		cast_state = v
		if cast_state == "idle":
			player_owned_cast = false
var cast_habitat: String = ""
var cast_bobber_cell: Vector2i = Vector2i(-1, -1)
var cast_bobber_pos: Vector3 = Vector3.ZERO
var cast_flight_from: Vector3 = Vector3.ZERO
var cast_flight_target: Vector3 = Vector3.ZERO
var cast_flight_t: float = 0.0
var cast_flight_dur: float = 0.26
var _float_elapsed: float = 0.0
var _phase_elapsed: float = 0.0
var _approach_backup_elapsed: float = 0.0
var _attract_poll_acc: float = 0.0
var _swim_clock: float = 0.0
var _catch_seq: int = 0
var _unreachable_lure_memo: Dictionary = {} # uid -> Vector3i(bobber_cx, bobber_cz, shadow_cell_idx)
var _last_catch_pos: Vector3 = Vector3.INF
var _last_catch_cooldown: float = 0.0
var cast_is_golden_rod: bool = false
var hooked_shadow_uid: String = ""
var state_timer: float = 0.0
var nibbles_remaining: int = 0
var cast_streak: int = 0
var best_cast_streak: int = 0
var _spawn_seq: int = 0
var _tick_seq: int = 0
var daily_spawn_day_key: int = -1
var daily_spawn_count: int = 0 # Persisted count of natural home-island fish consumed (caught/escaped/scared) today
var tour_spawn_count: int = 0 # Count of natural Mystery Tour fish consumed on current tour
var _active_on_tour: bool = false
var _fish_gen: ValleyFishGenScript = null
var active_bite_bonus_sec: float = 0.0 # G6 breezy_pace (+0.10s) runtime bite window bonus
var active_env_mods: Dictionary = {} # G8 runtime snapshot: {is_high_tide, tide_level, lake_mist_mix, is_full_moon}


func _ensure_fish_gen() -> ValleyFishGenScript:
	if _fish_gen == null:
		_fish_gen = ValleyFishGenScript.new(true)
	return _fish_gen


func _push_fleeing_shadow(sh: Dictionary, away_from: Vector3 = Vector3.INF) -> void:
	if sh.is_empty():
		return
	var wp: Vector3 = sh.get("world_pos", Vector3.ZERO) as Vector3
	var f_ang := float(sh.get("facing", 0.0))
	var away := Vector2(wp.x - away_from.x, wp.z - away_from.z) if away_from.is_finite() else Vector2(sin(f_ang), cos(f_ang))
	if away.length_squared() < 0.01:
		away = Vector2(sin(f_ang), cos(f_ang))
	else:
		away = away.normalized()
	var esc_yaw := atan2(away.x, away.y)
	fleeing_shadows.append({
		"uid": String(sh.get("uid", "")),
		"shadow": int(sh.get("shadow", 2)),
		"world_pos": wp,
		"facing": esc_yaw,
		"vel_xz": away * 4.4,
		"ttl": 0.95,
		"max_ttl": 0.95,
	})


func reset_runtime() -> void:
	active_shadows.clear()
	fleeing_shadows.clear()
	_last_catch_pos = Vector3.INF
	_last_catch_cooldown = 0.0
	_swim_clock = 0.0
	_catch_seq = 0
	daily_spawn_day_key = -1
	daily_spawn_count = 0
	tour_spawn_count = 0
	_active_on_tour = false
	active_bite_bonus_sec = 0.0
	active_env_mods.clear()
	cancel_cast()


func set_bite_bonus_sec(bonus_sec: float) -> void:
	active_bite_bonus_sec = maxf(0.0, bonus_sec)


func set_breezy_pace(enabled: bool) -> void:
	active_bite_bonus_sec = BREEZY_PACE_BITE_BONUS_SEC if enabled else 0.0


func set_environment_modifiers(env_sample: Dictionary) -> void:
	if env_sample.is_empty():
		active_env_mods.clear()
		return
	active_env_mods = {
		"is_high_tide": bool(env_sample.get("is_high_tide", float(env_sample.get("tide_level", 0.0)) >= 0.55)),
		"tide_level": float(env_sample.get("tide_level", 0.0)),
		"lake_mist_mix": float(env_sample.get("lake_mist_mix", 0.0)),
		"is_full_moon": bool(env_sample.get("is_full_moon", false)),
	}


static func is_nocturnal_fish(fd: Dictionary) -> bool:
	var hrs: Variant = fd.get("hours", [0, 24])
	if not (hrs is Array) or (hrs as Array).size() < 2:
		return false
	var h0 := int((hrs as Array)[0])
	var h1 := int((hrs as Array)[1])
	if h0 == 0 and h1 >= 24:
		return false
	return (h0 > h1) or (h0 >= 18)


static func compute_fish_spawn_weight(
	fd: Dictionary,
	hab: String,
	is_lake: bool,
	deep_lake: bool,
	env_mods: Dictionary = {}
) -> float:
	var price := maxf(100.0, float(fd.get("price", 200)))
	var w := clampf(1800.0 / price, 0.16, 6.0)
	var f_biome := String(fd.get("biome", "both"))
	if deep_lake:
		if bool(fd.get("lake_deep", false)):
			w = maxf(w, 2.2) * 3.8
		elif String(fd.get("habitat", "")) == "pond":
			w *= 0.45
		else:
			w *= 0.72
	elif is_lake:
		if f_biome == "lake":
			w *= 1.75
		elif f_biome == "island":
			w *= 0.32
	else:
		if f_biome == "island":
			w *= 1.85
		elif f_biome == "lake" and hab == "river":
			w *= 0.65

	if not env_mods.is_empty():
		var is_high_tide := (not is_lake) and (bool(env_mods.get("is_high_tide", false)) or float(env_mods.get("tide_level", 0.0)) >= 0.55)
		if is_high_tide and int(fd.get("shadow", 2)) >= HIGH_TIDE_SHADOW_THRESHOLD:
			w *= HIGH_TIDE_LARGE_FISH_MULT
		var mist_mix := clampf(float(env_mods.get("lake_mist_mix", 0.0)), 0.0, 1.0)
		if is_lake and mist_mix > 0.01 and String(fd.get("id", "")) in LAKE_COLD_WATER_TROUT_IDS:
			w *= lerpf(1.0, LAKE_MIST_TROUT_MULT, clampf(mist_mix / 0.35, 0.0, 1.0))
		if bool(env_mods.get("is_full_moon", false)) and is_nocturnal_fish(fd):
			w *= FULL_MOON_NOCTURNAL_MULT
	return w


func active_natural_shadow_count() -> int:
	var cnt := 0
	for sv in active_shadows.values():
		if not bool((sv as Dictionary).get("from_bait", false)):
			cnt += 1
	return cnt


func _record_shadow_consumed(sh: Dictionary) -> void:
	if sh.is_empty() or bool(sh.get("from_bait", false)):
		return
	if _active_on_tour:
		tour_spawn_count += 1
	else:
		daily_spawn_count += 1


func sync_daily_quota(day_key: int, persisted_day_key: int = -1, persisted_count: int = 0) -> void:
	if day_key < 0:
		return
	if persisted_day_key == day_key:
		if daily_spawn_day_key != day_key:
			daily_spawn_day_key = day_key
			daily_spawn_count = maxi(0, persisted_count)
		else:
			daily_spawn_count = maxi(daily_spawn_count, maxi(0, persisted_count))
	elif daily_spawn_day_key != day_key:
		daily_spawn_day_key = day_key
		daily_spawn_count = 0


func remaining_daily_spawns(day_key: int, on_tour: bool = false) -> int:
	var live_nat := active_natural_shadow_count()
	if on_tour:
		return maxi(0, TOUR_SPAWN_CAP - (tour_spawn_count + live_nat))
	if day_key < 0:
		return maxi(0, DAILY_SPAWN_CAP - live_nat)
	if daily_spawn_day_key != day_key:
		return maxi(0, DAILY_SPAWN_CAP - live_nat)
	return maxi(0, DAILY_SPAWN_CAP - (daily_spawn_count + live_nat))


static func shadow_snout_length_m(sh_sz: int) -> float:
	## Exact world-space nose tip offset (+Z) of _build_articulated_fish_shadow(sh_sz).
	var sc := 0.88 + float(clampi(sh_sz, 1, 7) - 1) * 0.18
	return 0.56 * sc


static func shadow_poise_dist_m(sh_sz: int) -> float:
	## Snout hovers right in front of the bobber rim (~0.13m gap) so nibble lunges physically touch it.
	return shadow_snout_length_m(sh_sz) + 0.24


static func _is_near_walkable_shore(tile_map: IsleTileMapScript, cell: Vector2i, max_dist: int = 4) -> bool:
	if tile_map == null:
		return true
	for r in range(1, max_dist + 1):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var nx := cell.x + dx
				var nz := cell.y + dz
				if tile_map.in_bounds(nx, nz) and tile_map.get_walkable_land(nx, nz):
					return true
	return false


func has_shadow_near_pos(world_pos: Vector3, radius_m: float = 10.0) -> bool:
	for uid in active_shadows.keys():
		var sd := active_shadows[uid] as Dictionary
		var sp: Vector3 = sd.get("world_pos", Vector3.ZERO) as Vector3
		if Vector2(sp.x - world_pos.x, sp.z - world_pos.z).length() <= radius_m:
			return true
	return false


func count_shadows_near(center_cell: Vector2i, radius_cells: float = 10.5) -> int:
	if center_cell.x < 0:
		return 0
	var cnt := 0
	for uid in active_shadows.keys():
		var sd := active_shadows[uid] as Dictionary
		var sc: Vector2i = sd.get("cell", Vector2i(-999, -999)) as Vector2i
		if Vector2(float(sc.x - center_cell.x), float(sc.y - center_cell.y)).length() <= radius_cells:
			cnt += 1
	return cnt


func cancel_cast() -> void:
	if not hooked_shadow_uid.is_empty() and active_shadows.has(hooked_shadow_uid):
		var sh := active_shadows[hooked_shadow_uid] as Dictionary
		sh["ai_state"] = "idle"
		sh["nibble_lunge"] = 0.0
		sh.erase("approach_path")
	cast_state = "idle"
	player_owned_cast = false
	cast_habitat = ""
	hooked_shadow_uid = ""
	state_timer = 0.0
	nibbles_remaining = 0
	cast_flight_t = 0.0
	_float_elapsed = 0.0
	_phase_elapsed = 0.0
	_approach_backup_elapsed = 0.0
	_attract_poll_acc = 0.0
	_unreachable_lure_memo.clear()


static func _is_navigable_water(tile_map: IsleTileMapScript, cx: int, cz: int, req_h: int = -1) -> bool:
	if tile_map == null or not tile_map.in_bounds(cx, cz):
		return false
	if tile_map.is_bridge_cell(cx, cz):
		return false
	var g := tile_map.get_ground(cx, cz)
	if g != IsleTileMapScript.Ground.SEA and g != IsleTileMapScript.Ground.POND and g != IsleTileMapScript.Ground.RIVER:
		return false
	if req_h >= 0 and tile_map.get_height(cx, cz) != req_h:
		return false
	return true


static func detect_water_habitat(tile_map: IsleTileMapScript, cell: Vector2i) -> String:
	if tile_map == null or not tile_map.in_bounds(cell.x, cell.y):
		return ""
	if tile_map.is_bridge_cell(cell.x, cell.y):
		return ""
	var g := tile_map.get_ground(cell.x, cell.y)
	if g == IsleTileMapScript.Ground.SEA:
		if tile_map.is_lake():
			return "pond"
		var pier_v: Variant = tile_map.landmarks.get("pier_tile", null)
		if pier_v is Array and (pier_v as Array).size() >= 2:
			var pc := Vector2i(int((pier_v as Array)[0]), int((pier_v as Array)[1]))
			if Vector2(float(cell.x - pc.x), float(cell.y - pc.y)).length() <= 5.5:
				return "pier"
		return "sea"
	if g == IsleTileMapScript.Ground.POND:
		return "pond"
	if g == IsleTileMapScript.Ground.RIVER:
		if tile_map.get_height(cell.x, cell.y) >= 2:
			return "clifftop"
		for dz in range(-2, 3):
			for dx in range(-2, 3):
				if tile_map.in_bounds(cell.x + dx, cell.y + dz) and tile_map.get_ground(cell.x + dx, cell.y + dz) == IsleTileMapScript.Ground.SEA:
					return "river" if tile_map.is_lake() else "river_mouth"
		return "river"
	return ""


static func is_deep_lake_cell(tile_map: IsleTileMapScript, cell: Vector2i) -> bool:
	return tile_map != null and tile_map.is_lake() and tile_map.in_bounds(cell.x, cell.y) and tile_map.get_ground(cell.x, cell.y) == IsleTileMapScript.Ground.SEA


static func get_eligible_fish(db: IsleContentDBScript, habitat: String, hemisphere: String, month: int, hour: int, is_raining: bool, deep_lake: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null or habitat.is_empty():
		return out
	const DEEP_LAKE_CROSSOVER_IDS := ["fish_char", "fish_golden_trout", "fish_stringfish", "fish_sturgeon", "fish_black_bass"]
	for f in db.fish:
		var fd := f as Dictionary
		var fid := String(fd.get("id", ""))
		var fhab := String(fd.get("habitat", ""))
		var is_lake_only := bool(fd.get("lake_deep", false))
		if is_lake_only and not deep_lake:
			continue
		var hab_ok := (fhab == habitat) \
			or (habitat == "pier" and fhab == "sea") \
			or (habitat == "clifftop" and fhab == "river") \
			or (deep_lake and (is_lake_only or fid in DEEP_LAKE_CROSSOVER_IDS))
		if not hab_ok:
			continue
		if IsleContentDBScript.is_critter_active(fd, hemisphere, month, hour, is_raining):
			out.append(fd)
	if out.is_empty():
		for f in db.fish:
			var fd := f as Dictionary
			if bool(fd.get("lake_deep", false)) and not deep_lake:
				continue
			if String(fd.get("habitat", "")) == ("sea" if habitat == "pier" else ("river" if habitat in ["clifftop", "river_mouth"] else habitat)):
				out.append(fd)
	return out


func refresh_nearby_shadows(
	player_cell: Vector2i,
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	hemisphere: String,
	month: int,
	hour: int,
	is_raining: bool,
	world_seed: int,
	keep_cell: Vector2i = Vector2i(-1, -1),
	day_key: int = -1,
	on_tour: bool = false,
	env_mods: Dictionary = {}
) -> void:
	if tile_map == null or db == null:
		return
	_active_on_tour = on_tour
	if day_key >= 0 and not on_tour and daily_spawn_day_key != day_key:
		daily_spawn_day_key = day_key
		daily_spawn_count = 0
	var has_cam := (keep_cell.x >= 0)
	var drop_uids: Array[String] = []
	var near_player_cnt := 0
	var near_cam_cnt := 0
	for uid in active_shadows.keys():
		if uid == hooked_shadow_uid:
			near_player_cnt += 1
			near_cam_cnt += 1
			continue
		var sd := active_shadows[uid] as Dictionary
		var sc: Vector2i = sd["cell"] as Vector2i
		var d_player := Vector2(float(sc.x - player_cell.x), float(sc.y - player_cell.y)).length()
		var d_cam := Vector2(float(sc.x - keep_cell.x), float(sc.y - keep_cell.y)).length() if has_cam else 999.0
		if d_player > 22.0 and ((not has_cam) or d_cam > 22.0):
			drop_uids.append(String(uid))
		else:
			if d_player <= 12.0:
				near_player_cnt += 1
			if has_cam and d_cam <= 12.0:
				near_cam_cnt += 1
	for d in drop_uids:
		active_shadows.erase(d)

	# Gently relocate at most 1 faraway uncaught shadow (>18 tiles from BOTH player & camera) when arriving at dry water;
	# erasing an uncaught shadow frees a live slot without incrementing daily_spawn_count!
	var need_local_relocate := (near_player_cnt == 0) or (has_cam and near_cam_cnt == 0)
	if need_local_relocate and active_shadows.size() >= 2:
		var far_cands: Array[Dictionary] = []
		for uid in active_shadows.keys():
			if uid == hooked_shadow_uid:
				continue
			var sd := active_shadows[uid] as Dictionary
			var sc: Vector2i = sd["cell"] as Vector2i
			var d_p := Vector2(float(sc.x - player_cell.x), float(sc.y - player_cell.y)).length()
			var d_c := Vector2(float(sc.x - keep_cell.x), float(sc.y - keep_cell.y)).length() if has_cam else d_p
			var d_min := minf(d_p, d_c)
			if d_min > 18.0:
				far_cands.append({"uid": String(uid), "d": d_min})
		far_cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d"]) > float(b["d"]))
		if not far_cands.is_empty():
			active_shadows.erase(String(far_cands[0]["uid"]))

	if active_shadows.size() >= MAX_ACTIVE_SHADOWS:
		return

	var fresh_quota := remaining_daily_spawns(day_key, on_tour)
	var allowed_total := mini(MAX_ACTIVE_SHADOWS - active_shadows.size(), fresh_quota)
	if allowed_total <= 0:
		return

	var rng := IsleRngScript.for_stream(world_seed, "fish_spawn", _spawn_seq + month * 100 + hour + player_cell.x * 13 + player_cell.y * 7)
	var origins: Array[Vector2i] = []
	var cam_far := has_cam and Vector2(float(keep_cell.x - player_cell.x), float(keep_cell.y - player_cell.y)).length() > 12.0
	if cam_far:
		if near_cam_cnt < near_player_cnt:
			origins = [keep_cell, player_cell]
		else:
			origins = [player_cell, keep_cell]
	else:
		origins = [player_cell]

	var added := 0
	var max_add := mini(allowed_total, 1)

	for origin in origins:
		if active_shadows.size() >= MAX_ACTIVE_SHADOWS or added >= max_add:
			break
		if count_shadows_near(origin, 12.0) >= MAX_LOCAL_SHADOWS_PER_VIEW:
			continue
		# Pass 1: shoreline-accessible water within visible reach (±10 tiles), keeping wide spacing (>=6.5 tiles)
		for _attempt in range(56):
			if active_shadows.size() >= MAX_ACTIVE_SHADOWS or added >= max_add or count_shadows_near(origin, 12.0) >= MAX_LOCAL_SHADOWS_PER_VIEW:
				break
			var cx := origin.x + rng.randi_range(-10, 10)
			var cz := origin.y + rng.randi_range(-10, 10)
			if cx < 2 or cx > IsleTileMapScript.WIDTH - 3 or cz < 2 or cz > IsleTileMapScript.HEIGHT - 3:
				continue
			if Vector2(float(cx - origin.x), float(cz - origin.y)).length() < 2.6:
				continue
			var c := Vector2i(cx, cz)
			if detect_water_habitat(tile_map, c).is_empty():
				continue
			if not _is_near_walkable_shore(tile_map, c, 4):
				continue
			if _last_catch_cooldown > 0.0 and _last_catch_pos.is_finite():
				var cw := tile_map.cell_center_world(cx, cz)
				if Vector2(cw.x - _last_catch_pos.x, cw.z - _last_catch_pos.z).length() < CATCH_SPOT_COOLDOWN_RADIUS_M:
					continue
			if _has_shadow_near(c, MIN_SHADOW_SPACING_CELLS):
				continue
			if not spawn_shadow_at(c, tile_map, db, hemisphere, month, hour, is_raining, world_seed, Vector3.INF, env_mods).is_empty():
				added += 1

		# Pass 2: wider shoreline ring (±14 tiles) if immediate shore had no room
		if added < max_add and count_shadows_near(origin, 12.0) < MAX_LOCAL_SHADOWS_PER_VIEW and active_shadows.size() < MAX_ACTIVE_SHADOWS:
			for _attempt_m in range(40):
				if active_shadows.size() >= MAX_ACTIVE_SHADOWS or added >= max_add or count_shadows_near(origin, 12.0) >= MAX_LOCAL_SHADOWS_PER_VIEW:
					break
				var cxm := origin.x + rng.randi_range(-14, 14)
				var czm := origin.y + rng.randi_range(-14, 14)
				if cxm < 2 or cxm > IsleTileMapScript.WIDTH - 3 or czm < 2 or czm > IsleTileMapScript.HEIGHT - 3:
					continue
				if Vector2(float(cxm - origin.x), float(czm - origin.y)).length() < 2.6:
					continue
				var cm := Vector2i(cxm, czm)
				if detect_water_habitat(tile_map, cm).is_empty():
					continue
				if not _is_near_walkable_shore(tile_map, cm, 4):
					continue
				if _last_catch_cooldown > 0.0 and _last_catch_pos.is_finite():
					var cwm := tile_map.cell_center_world(cxm, czm)
					if Vector2(cwm.x - _last_catch_pos.x, cwm.z - _last_catch_pos.z).length() < CATCH_SPOT_COOLDOWN_RADIUS_M:
						continue
				if _has_shadow_near(cm, MIN_SHADOW_SPACING_CELLS):
					continue
				if not spawn_shadow_at(cm, tile_map, db, hemisphere, month, hour, is_raining, world_seed, Vector3.INF, env_mods).is_empty():
					added += 1

		# Pass 3: open-water fallback when viewing deep lake / sea with zero nearby shadows
		if added == 0 and count_shadows_near(origin, 12.0) == 0 and active_shadows.size() < MAX_ACTIVE_SHADOWS:
			for _attempt2 in range(30):
				if active_shadows.size() >= MAX_ACTIVE_SHADOWS or added >= 1:
					break
				var cx2 := origin.x + rng.randi_range(-12, 12)
				var cz2 := origin.y + rng.randi_range(-12, 12)
				if cx2 < 2 or cx2 > IsleTileMapScript.WIDTH - 3 or cz2 < 2 or cz2 > IsleTileMapScript.HEIGHT - 3:
					continue
				if Vector2(float(cx2 - origin.x), float(cz2 - origin.y)).length() < 2.6:
					continue
				var c2 := Vector2i(cx2, cz2)
				if detect_water_habitat(tile_map, c2).is_empty():
					continue
				if _last_catch_cooldown > 0.0 and _last_catch_pos.is_finite():
					var cw2 := tile_map.cell_center_world(cx2, cz2)
					if Vector2(cw2.x - _last_catch_pos.x, cw2.z - _last_catch_pos.z).length() < CATCH_SPOT_COOLDOWN_RADIUS_M:
						continue
				if _has_shadow_near(c2, MIN_SHADOW_SPACING_CELLS):
					continue
				if not spawn_shadow_at(c2, tile_map, db, hemisphere, month, hour, is_raining, world_seed, Vector3.INF, env_mods).is_empty():
					added += 1


func spawn_shadow_at(
	cell: Vector2i,
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	hemisphere: String,
	month: int,
	hour: int,
	is_raining: bool,
	world_seed: int,
	face_toward_world: Vector3 = Vector3.INF,
	env_mods: Dictionary = {}
) -> Dictionary:
	var hab := detect_water_habitat(tile_map, cell)
	if hab.is_empty():
		return {}
	var deep_lake := is_deep_lake_cell(tile_map, cell)
	var pool := get_eligible_fish(db, hab, hemisphere, month, hour, is_raining, deep_lake)
	if pool.is_empty():
		return {}
	_spawn_seq += 1
	var rng := IsleRngScript.for_stream(world_seed, "fish_pick", _spawn_seq * 31 + cell.x * 7 + cell.y)
	var is_lake := tile_map.is_lake()
	var eff_env: Dictionary = env_mods if not env_mods.is_empty() else active_env_mods
	var total_w := 0.0
	var weights: Array[float] = []
	for fd in pool:
		var w := compute_fish_spawn_weight(fd, hab, is_lake, deep_lake, eff_env)
		weights.append(w)
		total_w += w
	var r := rng.randf() * total_w
	var chosen: Dictionary = pool[0]
	var acc := 0.0
	for i in range(pool.size()):
		acc += weights[i]
		if r <= acc:
			chosen = pool[i]
			break
	var uid := "fsh_%d" % _spawn_seq
	var wp := tile_map.cell_center_world(cell.x, cell.y)
	wp.y = tile_map.world_surface_y(wp.x, wp.z) + 0.05
	# River fish naturally face upstream (-Z = PI rad), pond/sea face varied directions (or toward bait caster!)
	var init_facing := PI + rng.randf_range(-0.35, 0.35) if hab in ["river", "clifftop", "river_mouth"] else rng.randf() * TAU
	if face_toward_world.is_finite():
		var to_p := Vector2(face_toward_world.x - wp.x, face_toward_world.z - wp.z)
		if to_p.length_squared() > 0.01:
			init_facing = atan2(to_p.x, to_p.y)
	var rec := {
		"uid": uid,
		"fish_id": String(chosen["id"]),
		"habitat": hab,
		"cell": cell,
		"shadow": int(chosen.get("shadow", 2)),
		"price": int(chosen.get("price", 200)),
		"world_pos": wp,
		"home_pos": wp,
		"facing": init_facing,
		"target_facing": init_facing,
		"turn_timer": rng.randf_range(2.2, 4.4),
		"cruise_target": wp,
		"cruise_timer": rng.randf_range(1.6, 3.6),
		"is_cruising": false,
		"ai_state": "idle", # idle, noticing, approaching, nibbling, biting
		"nibble_lunge": 0.0,
	}
	active_shadows[uid] = rec
	return rec


func scatter_bait(
	player_cell: Vector2i,
	facing_dir: Vector2i,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	hemisphere: String,
	month: int,
	hour: int,
	is_raining: bool,
	world_seed: int,
	target_water_cell: Vector2i = Vector2i(-1, -1)
) -> Dictionary:
	if pockets.count_item("fish_bait") < 1:
		return {"ok": false, "reason": "no_bait"}
	var target_water := target_water_cell if (target_water_cell.x >= 0 and not detect_water_habitat(tile_map, target_water_cell).is_empty()) else find_water_cell_ahead(player_cell, facing_dir, tile_map)
	if target_water.x < 0:
		return {"ok": false, "reason": "no_water_ahead"}
	var hab_b := detect_water_habitat(tile_map, target_water)
	if hab_b.is_empty() or get_eligible_fish(db, hab_b, hemisphere, month, hour, is_raining, is_deep_lake_cell(tile_map, target_water)).is_empty():
		return {"ok": false, "reason": "no_eligible_fish"}
	var cr_b := pockets.consume_items({"fish_bait": 1})
	if not bool(cr_b.get("ok", false)):
		return cr_b
	# Clear any existing non-hooked shadow within 2.6m of target cell (authentic ACNH bait replaces nearby shadow!)
	var target_w := tile_map.cell_center_world(target_water.x, target_water.y)
	var to_clear: Array[String] = []
	for uid in active_shadows.keys():
		if String(uid) == hooked_shadow_uid:
			continue
		var sd := active_shadows[uid] as Dictionary
		var sp: Vector3 = sd.get("world_pos", Vector3.ZERO) as Vector3
		if Vector2(sp.x - target_w.x, sp.z - target_w.z).length() <= 2.6:
			to_clear.append(String(uid))
	for cid in to_clear:
		active_shadows.erase(cid)
	var p_world := tile_map.cell_center_world(player_cell.x, player_cell.y)
	var sh := spawn_shadow_at(target_water, tile_map, db, hemisphere, month, hour, is_raining, world_seed, p_world)
	if not sh.is_empty():
		sh["from_bait"] = true
	return {"ok": not sh.is_empty(), "shadow": sh, "cell": target_water}


func scare_fish_near(world_pos: Vector3, is_running: bool) -> int:
	## Authentic ACNH detail: running right along the water's edge startles nearby fish shadows!
	if not is_running or active_shadows.is_empty():
		return 0
	var scared: Array[String] = []
	for uid in active_shadows.keys():
		if uid == hooked_shadow_uid and cast_state in ["nibbling", "biting"]:
			continue
		var sd := active_shadows[uid] as Dictionary
		var sp: Vector3 = sd["world_pos"] as Vector3
		if Vector2(sp.x - world_pos.x, sp.z - world_pos.z).length() <= RUN_SCARE_RADIUS_M:
			scared.append(String(uid))
	for uid in scared:
		if active_shadows.has(uid):
			var sh_sc := active_shadows[uid] as Dictionary
			_record_shadow_consumed(sh_sc)
			_last_catch_pos = sh_sc.get("world_pos", world_pos) as Vector3
			_last_catch_cooldown = CATCH_SPOT_COOLDOWN_S
			_push_fleeing_shadow(sh_sc, world_pos)
		if uid == hooked_shadow_uid:
			cancel_cast()
		active_shadows.erase(uid)
	return scared.size()


func find_water_cell_ahead(player_cell: Vector2i, facing_dir: Vector2i, tile_map: IsleTileMapScript) -> Vector2i:
	var dir := Vector2i(clampi(facing_dir.x, -1, 1), clampi(facing_dir.y, -1, 1))
	if dir != Vector2i.ZERO:
		for dist: int in [1, 2, 3]:
			var c: Vector2i = player_cell + dir * dist
			if not detect_water_habitat(tile_map, c).is_empty():
				return c
	for off: Vector2i in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 2), Vector2i(0, -2), Vector2i(2, 0), Vector2i(-2, 0)]:
		var c: Vector2i = player_cell + off
		if not detect_water_habitat(tile_map, c).is_empty():
			return c
	return Vector2i(-1, -1)


func cast_rod(
	player_cell: Vector2i,
	facing_dir: Vector2i,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	_hemisphere: String,
	_month: int,
	_hour: int,
	_is_raining: bool,
	world_seed: int,
	target_water_cell: Vector2i = Vector2i(-1, -1),
	exact_bobber_world: Vector3 = Vector3.INF,
	caster_tip_world: Vector3 = Vector3.INF,
	p_player_owned: bool = false
) -> Dictionary:
	## Authentic cast: drops bobber into water (with optional charged landing spot & parabolic flight),
	## NEVER invents a phantom fish! Nearby fish gradually discover the bobber, turn, swim over, nibble, then bite!
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "rod":
		return {"ok": false, "reason": "need_rod"}
	var wcell := target_water_cell
	if exact_bobber_world.is_finite():
		var ec := IsleTileMapScript.world_to_cell(exact_bobber_world.x, exact_bobber_world.z)
		if not detect_water_habitat(tile_map, ec).is_empty():
			wcell = ec
	if wcell.x < 0 or detect_water_habitat(tile_map, wcell).is_empty():
		wcell = find_water_cell_ahead(player_cell, facing_dir, tile_map)
	if wcell.x < 0:
		return {"ok": false, "reason": "no_water_ahead"}

	cancel_cast()
	player_owned_cast = p_player_owned
	cast_habitat = detect_water_habitat(tile_map, wcell)
	cast_bobber_cell = wcell
	if exact_bobber_world.is_finite():
		cast_bobber_pos = Vector3(exact_bobber_world.x, tile_map.world_surface_y(exact_bobber_world.x, exact_bobber_world.z) + 0.08, exact_bobber_world.z)
	else:
		cast_bobber_pos = tile_map.cell_center_world(wcell.x, wcell.y)
		cast_bobber_pos.y = tile_map.world_surface_y(cast_bobber_pos.x, cast_bobber_pos.z) + 0.08
	cast_is_golden_rod = (String(eq.get("tier", "")) == "golden")
	state_timer = 0.0
	_float_elapsed = 0.0

	# If bobber lands concentrically right on top of an existing shadow (<0.86m), offset bobber
	# smoothly toward the caster along a verified water vector so ZERO frame-0 overlap or pop occurs!
	for uid_o in active_shadows.keys():
		var sh_o := active_shadows[uid_o] as Dictionary
		var sp_o: Vector3 = sh_o["world_pos"] as Vector3
		var d_o := Vector2(cast_bobber_pos.x - sp_o.x, cast_bobber_pos.z - sp_o.z).length()
		if d_o < 0.86:
			var p_w := tile_map.cell_center_world(player_cell.x, player_cell.y)
			var to_p := Vector2(p_w.x - sp_o.x, p_w.z - sp_o.z)
			var pref := to_p.normalized() if to_p.length_squared() > 0.01 else Vector2(0.0, -1.0)
			for cand_v in [pref, -pref, Vector2(-pref.y, pref.x), Vector2(pref.y, -pref.x), Vector2(0.0, 1.0), Vector2(0.0, -1.0), Vector2(1.0, 0.0), Vector2(-1.0, 0.0)]:
				var np := Vector3(sp_o.x + cand_v.x * 0.96, cast_bobber_pos.y, sp_o.z + cand_v.y * 0.96)
				if _water_path_clear(tile_map, sp_o, np):
					cast_bobber_pos = np
					cast_bobber_cell = IsleTileMapScript.world_to_cell(np.x, np.z)
					break
			break

	if caster_tip_world.is_finite():
		cast_flight_from = caster_tip_world
		cast_flight_target = cast_bobber_pos
		var f_dist := Vector2(cast_flight_target.x - cast_flight_from.x, cast_flight_target.z - cast_flight_from.z).length()
		cast_flight_dur = clampf(0.18 + f_dist * 0.025, 0.20, 0.36)
		cast_flight_t = 0.0
		cast_bobber_pos = cast_flight_from
		cast_state = "casting_flight"
		return {
			"ok": true,
			"in_flight": true,
			"bobber_cell": cast_bobber_cell,
			"target_pos": cast_flight_target,
			"habitat": cast_habitat,
			"noticed": false,
			"shadow_uid": "",
			"nibbles": 0,
		}

	cast_state = "floating"
	var noticed := _try_attract_shadow(world_seed, true, tile_map)
	return {
		"ok": true,
		"in_flight": false,
		"bobber_cell": cast_bobber_cell,
		"habitat": cast_habitat,
		"noticed": noticed,
		"shadow_uid": hooked_shadow_uid,
		"nibbles": nibbles_remaining,
	}


static func _water_path_clear(tile_map: IsleTileMapScript, p0: Vector3, p1: Vector3) -> bool:
	## Exact Amanatides-Woo 2D grid DDA supercover traversal using O(1) height-matched navigable water checks:
	## Blocks dry land corners, bridges, AND cross-cliff horizontal swimming!
	if tile_map == null:
		return true
	var ts := IsleTileMapScript.TILE_SIZE_M
	var gx0 := (p0.x - IsleTileMapScript.ORIGIN_X) / ts
	var gz0 := (p0.z - IsleTileMapScript.ORIGIN_Z) / ts
	var gx1 := (p1.x - IsleTileMapScript.ORIGIN_X) / ts
	var gz1 := (p1.z - IsleTileMapScript.ORIGIN_Z) / ts
	var cx := int(floor(gx0))
	var cz := int(floor(gz0))
	var tx := int(floor(gx1))
	var tz := int(floor(gz1))
	if not _is_navigable_water(tile_map, cx, cz):
		return false
	var req_h := tile_map.get_height(cx, cz)
	if not _is_navigable_water(tile_map, tx, tz, req_h):
		return false
	if cx == tx and cz == tz:
		return true
	var dx := gx1 - gx0
	var dz := gz1 - gz0
	var sx := 1 if dx > 0.0 else (-1 if dx < 0.0 else 0)
	var sz := 1 if dz > 0.0 else (-1 if dz < 0.0 else 0)
	var t_dx := absf(1.0 / dx) if sx != 0 else 1e9
	var t_dz := absf(1.0 / dz) if sz != 0 else 1e9
	var t_max_x := ((float(cx + 1) - gx0) / dx) if sx > 0 else (((float(cx) - gx0) / dx) if sx < 0 else 1e9)
	var t_max_z := ((float(cz + 1) - gz0) / dz) if sz > 0 else (((float(cz) - gz0) / dz) if sz < 0 else 1e9)
	const EPS := 1e-5
	var guard := 0
	while (cx != tx or cz != tz) and guard < 64:
		guard += 1
		var t_next := minf(t_max_x, t_max_z)
		if t_next > 1.0 + EPS:
			break
		if absf(t_max_x - t_max_z) <= EPS and sx != 0 and sz != 0:
			# Exact grid vertex crossing: BOTH orthogonal flank cells AND diagonal target MUST be same-tier navigable water!
			if not _is_navigable_water(tile_map, cx + sx, cz, req_h):
				return false
			if not _is_navigable_water(tile_map, cx, cz + sz, req_h):
				return false
			cx += sx
			cz += sz
			t_max_x += t_dx
			t_max_z += t_dz
		elif t_max_x < t_max_z:
			cx += sx
			t_max_x += t_dx
		else:
			cz += sz
			t_max_z += t_dz
		if not _is_navigable_water(tile_map, cx, cz, req_h):
			return false
		if t_next >= 1.0 - EPS:
			break
	return true


static func _find_water_path(tile_map: IsleTileMapScript, p0: Vector3, p1: Vector3, max_steps: int = 12) -> Array[Vector3]:
	## 4-connected O(1) same-tier water BFS around river bends/coves without crossing land, bridges, or cliffs!
	var out: Array[Vector3] = []
	if tile_map == null:
		return [p1]
	if _water_path_clear(tile_map, p0, p1):
		return [p1]
	var s := IsleTileMapScript.world_to_cell(p0.x, p0.z)
	var g := IsleTileMapScript.world_to_cell(p1.x, p1.z)
	if not _is_navigable_water(tile_map, s.x, s.y):
		return out
	var req_h := tile_map.get_height(s.x, s.y)
	if not _is_navigable_water(tile_map, g.x, g.y, req_h):
		return out
	if s == g:
		return [p1]
	var came_from: Dictionary = {s: s}
	var dist_map: Dictionary = {s: 0}
	var queue: Array[Vector2i] = [s]
	var head := 0
	var found := false
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var cd := int(dist_map[cur])
		if cur == g:
			found = true
			break
		if cd >= max_steps:
			continue
		for d: Vector2i in DIRS_4:
			var nxt := cur + d
			if came_from.has(nxt):
				continue
			if not _is_navigable_water(tile_map, nxt.x, nxt.y, req_h):
				continue
			came_from[nxt] = cur
			dist_map[nxt] = cd + 1
			queue.append(nxt)
	if not found:
		return out
	var cells: Array[Vector2i] = []
	var walk_c := g
	while walk_c != s:
		cells.append(walk_c)
		walk_c = came_from[walk_c] as Vector2i
	cells.reverse()
	for i in range(cells.size()):
		if i == cells.size() - 1:
			out.append(p1)
		else:
			var c_pt := tile_map.cell_center_world(cells[i].x, cells[i].y)
			c_pt.y = p0.y
			out.append(c_pt)
	return out


func _try_attract_shadow(world_seed: int, on_landing_splash: bool = false, tile_map: IsleTileMapScript = null, allow_curiosity: bool = false) -> bool:
	var best_uid := ""
	var best_d := VISION_RADIUS_M
	var best_path: Array[Vector3] = []
	for uid in active_shadows.keys():
		var sh := active_shadows[uid] as Dictionary
		var sp: Vector3 = sh["world_pos"] as Vector3
		var to_bob := Vector2(cast_bobber_pos.x - sp.x, cast_bobber_pos.z - sp.z)
		var d := to_bob.length()
		if d >= best_d:
			continue
		var f_ang := float(sh.get("facing", 0.0))
		var f_vec := Vector2(sin(f_ang), cos(f_ang))
		var in_cone := (d <= 0.15) or (to_bob.normalized().dot(f_vec) >= VISION_COS_MIN)
		var in_splash := on_landing_splash and d <= SPLASH_NOTICE_RADIUS_M
		# After floating briefly, bobber ripples gently draw curious nearby fish even if initially facing away!
		var in_curiosity := allow_curiosity and d <= CURIOSITY_RADIUS_M
		if not (in_cone or in_splash or in_curiosity):
			continue
		var sc: Vector2i = sh.get("cell", Vector2i(-1, -1)) as Vector2i
		var memo_key := Vector3i(cast_bobber_cell.x, cast_bobber_cell.y, IsleTileMapScript.idx(sc.x, sc.y) if (sc.x >= 0 and sc.y >= 0) else -1)
		if _unreachable_lure_memo.has(uid) and (_unreachable_lure_memo[uid] as Vector3i) == memo_key:
			continue
		var wpath := _find_water_path(tile_map, sp, cast_bobber_pos, 10)
		if wpath.is_empty():
			_unreachable_lure_memo[uid] = memo_key
			continue
		best_d = d
		best_uid = String(uid)
		best_path = wpath
	if best_uid.is_empty():
		return false
	hooked_shadow_uid = best_uid
	var hsh := active_shadows[best_uid] as Dictionary
	hsh["approach_path"] = best_path
	var first_aim: Vector3 = best_path[0] if not best_path.is_empty() else cast_bobber_pos
	var to_b := Vector2(first_aim.x - (hsh["world_pos"] as Vector3).x, first_aim.z - (hsh["world_pos"] as Vector3).z)
	if to_b.length_squared() > 0.01:
		hsh["target_facing"] = atan2(to_b.x, to_b.y)
	hsh["ai_state"] = "noticing"
	_tick_seq += 1
	var rng := IsleRngScript.for_stream(world_seed, "fish_nibble_cnt", _spawn_seq * 17 + _tick_seq)
	# Authentic ACNH: 1..4 nibbles before final bite (5th ALWAYS bites!)
	nibbles_remaining = rng.randi_range(1, 4)
	cast_state = "noticing"
	state_timer = 0.36
	return true


static func bite_window_for_fish(
	price: int,
	shadow_sz: int,
	golden_rod: bool,
	extra_bonus_sec: float = 0.0,
	breezy_pace: bool = false
) -> float:
	var base := 1.15
	if shadow_sz == 7 or price >= 10000:
		base = 0.74
	elif price >= 5000:
		base = 0.85
	elif price >= 1000:
		base = 0.96
	var bonus := maxf(0.0, extra_bonus_sec)
	if breezy_pace and bonus <= 0.0:
		bonus = BREEZY_PACE_BITE_BONUS_SEC
	return base + (0.25 if golden_rod else 0.0) + bonus


func tick_shadows(delta: float, world_seed: int = 101, tile_map: IsleTileMapScript = null) -> void:
	## Drives habitat-authentic ambient fish cruising (DDA-verified water paths!),
	## pond turning, river current station-keeping, shark/sea patrolling, and fleeing dashes!
	if delta > 0.0:
		_swim_clock += delta
		if _last_catch_cooldown > 0.0:
			_last_catch_cooldown = maxf(0.0, _last_catch_cooldown - delta)
	if delta > 0.0 and not fleeing_shadows.is_empty():
		var keep_fs: Array[Dictionary] = []
		for fs in fleeing_shadows:
			var ttl_f := float(fs.get("ttl", 0.0)) - delta
			if ttl_f <= 0.0:
				continue
			fs["ttl"] = ttl_f
			var wp_f: Vector3 = fs.get("world_pos", Vector3.ZERO) as Vector3
			var v_f: Vector2 = fs.get("vel_xz", Vector2.ZERO) as Vector2
			var nxt := Vector3(wp_f.x + v_f.x * delta, wp_f.y, wp_f.z + v_f.y * delta)
			if tile_map == null or _water_path_clear(tile_map, wp_f, nxt):
				wp_f = nxt
			else:
				# Near shoreline: dive deeper smoothly instead of clipping dry land!
				wp_f.y -= 0.35 * delta
			fs["world_pos"] = wp_f
			keep_fs.append(fs)
		fleeing_shadows = keep_fs

	for uid in active_shadows.keys():
		var sh := active_shadows[uid] as Dictionary
		var ai := String(sh.get("ai_state", "idle"))
		var cur_f := float(sh.get("facing", 0.0))
		var tgt_f := float(sh.get("target_facing", cur_f))
		var turn_spd := 7.5 if ai != "idle" else 2.2
		sh["facing"] = lerp_angle(cur_f, tgt_f, clampf(delta * turn_spd, 0.0, 1.0))
		if not (ai in ["nibbling", "biting"]):
			sh["nibble_lunge"] = move_toward(float(sh.get("nibble_lunge", 0.0)), 0.0, delta * 1.8)
		if ai != "idle":
			continue
		var hab := String(sh.get("habitat", "river"))
		var wp: Vector3 = sh.get("world_pos", Vector3.ZERO) as Vector3
		var hp: Vector3 = sh.get("home_pos", wp) as Vector3
		var sh_sz := int(sh.get("shadow", 2))
		var is_cr := bool(sh.get("is_cruising", false))
		var ct := float(sh.get("cruise_timer", 2.4)) - delta

		if tile_map != null:
			if is_cr:
				var ctgt: Vector3 = sh.get("cruise_target", hp) as Vector3
				var to_t := Vector2(ctgt.x - wp.x, ctgt.z - wp.z)
				var d_t := to_t.length()
				if d_t <= 0.08 or ct <= 0.0:
					sh["is_cruising"] = false
					_tick_seq += 1
					var rng_p := IsleRngScript.for_stream(world_seed, "fish_rest", _tick_seq * 19 + uid.hash())
					sh["cruise_timer"] = rng_p.randf_range(1.4, 3.2) if sh_sz < 6 else rng_p.randf_range(0.6, 1.4)
				else:
					var cr_spd := 0.78 if sh_sz >= 6 else (0.52 if hab in ["sea", "pier"] else 0.38)
					var dir2 := to_t / d_t
					var nxt := Vector3(wp.x + dir2.x * minf(d_t, cr_spd * delta), wp.y, wp.z + dir2.y * minf(d_t, cr_spd * delta))
					if _water_path_clear(tile_map, wp, nxt):
						wp = nxt
						sh["world_pos"] = wp
						sh["cell"] = IsleTileMapScript.world_to_cell(wp.x, wp.z)
						sh["target_facing"] = atan2(dir2.x, dir2.y)
						sh["cruise_timer"] = ct
					else:
						sh["is_cruising"] = false
						sh["cruise_timer"] = 1.2
			else:
				if hab in ["river", "clifftop", "river_mouth"]:
					# River fish hold gently upstream with smooth continuous current sway!
					sh["target_facing"] = PI + sin(_swim_clock * 1.4 + float(uid.hash() % 17)) * 0.18
				if ct <= 0.0:
					_tick_seq += 1
					var rng_w := IsleRngScript.for_stream(world_seed, "fish_cruise", _tick_seq * 29 + uid.hash())
					var pat_r := 3.0 if hab in ["sea", "pier"] else (1.8 if hab == "pond" else 1.4)
					var picked := false
					for _try in range(6):
						var ang := rng_w.randf() * TAU
						var rad := rng_w.randf_range(0.45, pat_r)
						if hab in ["river", "clifftop", "river_mouth"]:
							# Gentle upstream/cross-current micro-patrol keeping within river channel!
							ang = PI + rng_w.randf_range(-0.9, 0.9) if wp.z >= hp.z else rng_w.randf_range(-0.9, 0.9)
						var cand := Vector3(hp.x + sin(ang) * rad, wp.y, hp.z + cos(ang) * rad)
						if _water_path_clear(tile_map, wp, cand):
							sh["cruise_target"] = cand
							sh["is_cruising"] = true
							sh["cruise_timer"] = rng_w.randf_range(2.2, 4.4)
							picked = true
							break
					if not picked:
						sh["cruise_timer"] = rng_w.randf_range(1.6, 3.0)
						sh["target_facing"] = cur_f + rng_w.randf_range(0.8, 2.0) * (1.0 if rng_w.randf() > 0.5 else -1.0)
				else:
					sh["cruise_timer"] = ct
		elif hab == "pond":
			var tt := float(sh.get("turn_timer", 3.0)) - delta
			if tt <= 0.0:
				_tick_seq += 1
				var rng := IsleRngScript.for_stream(world_seed, "pond_turn", _tick_seq * 13 + uid.hash())
				sh["target_facing"] = cur_f + rng.randf_range(0.9, 2.3) * (1.0 if rng.randf() > 0.5 else -1.0)
				sh["turn_timer"] = rng.randf_range(2.4, 4.6)
			else:
				sh["turn_timer"] = tt


func tick_cast(delta: float, tile_map: IsleTileMapScript = null, world_seed: int = 101, bite_bonus_sec: float = -1.0) -> Dictionary:
	## Advances authentic ACNH fishing state machine:
	## floating -> noticing -> approaching -> nibbling (1..4 taps w/ variable cadence) -> biting (rarity window) -> escaped!
	tick_shadows(delta, world_seed, tile_map)
	if cast_state == "idle":
		return {"event": "none"}

	# 0. Airborne parabolic bobber flight from rod tip to charged water landing point!
	if cast_state == "casting_flight":
		cast_flight_t += delta / maxf(cast_flight_dur, 0.08)
		var u := clampf(cast_flight_t, 0.0, 1.0)
		var horiz := cast_flight_from.lerp(cast_flight_target, u)
		var f_dist := Vector2(cast_flight_target.x - cast_flight_from.x, cast_flight_target.z - cast_flight_from.z).length()
		var ctrl_y := maxf(cast_flight_from.y, cast_flight_target.y) + 0.82 + f_dist * 0.13
		var inv_u := 1.0 - u
		var arc_y := inv_u * inv_u * cast_flight_from.y + 2.0 * inv_u * u * ctrl_y + u * u * cast_flight_target.y
		cast_bobber_pos = Vector3(horiz.x, arc_y, horiz.z)
		if u >= 1.0:
			cast_bobber_pos = cast_flight_target
			cast_bobber_cell = IsleTileMapScript.world_to_cell(cast_bobber_pos.x, cast_bobber_pos.z)
			cast_state = "floating"
			_float_elapsed = 0.0
			var noticed_l := _try_attract_shadow(world_seed, true, tile_map, false)
			return {"event": "landed_splash", "noticed": noticed_l, "shadow_uid": hooked_shadow_uid}
		return {"event": "none"}

	# 1. Floating on water: stay anchored & poll attraction at 5 Hz (0.20s) to eliminate 60 Hz BFS storms!
	if cast_state == "floating":
		_float_elapsed += delta
		_attract_poll_acc += delta
		if _attract_poll_acc >= LURE_ATTRACT_INTERVAL_S:
			_attract_poll_acc = fmod(_attract_poll_acc, LURE_ATTRACT_INTERVAL_S)
			if _try_attract_shadow(world_seed, false, tile_map, _float_elapsed >= 0.45):
				return {"event": "notice", "shadow_uid": hooked_shadow_uid}
		return {"event": "none"}

	# Ensure hooked shadow still exists
	if not active_shadows.has(hooked_shadow_uid):
		cancel_cast()
		return {"event": "none"}
	var sh := active_shadows[hooked_shadow_uid] as Dictionary
	var sp: Vector3 = sh["world_pos"] as Vector3

	# 2. Noticing: fish pauses & rotates nose directly toward bobber (or next bend waypoint)
	if cast_state == "noticing":
		var ap_n: Array = sh.get("approach_path", []) as Array
		var aim_n: Vector3 = (ap_n[0] as Vector3) if not ap_n.is_empty() else cast_bobber_pos
		var to_b := Vector2(aim_n.x - sp.x, aim_n.z - sp.z)
		if to_b.length_squared() > 0.01:
			sh["target_facing"] = atan2(to_b.x, to_b.y)
		state_timer -= delta
		if state_timer <= 0.0:
			cast_state = "approaching"
			sh["ai_state"] = "approaching"
			_approach_backup_elapsed = 0.0
		return {"event": "none"}

	# 3. Approaching: fish physically glides along water path right up to snout-poise distance from bobber!
	if cast_state == "approaching":
		var ap: Array = sh.get("approach_path", []) as Array
		if ap.size() > 1:
			var wp_next: Vector3 = ap[0] as Vector3
			var to_wp := Vector2(wp_next.x - sp.x, wp_next.z - sp.z)
			var d_wp := to_wp.length()
			if d_wp <= 0.35 or (tile_map != null and _water_path_clear(tile_map, sp, cast_bobber_pos)):
				ap.remove_at(0)
				sh["approach_path"] = ap
			else:
				var dir_w := to_wp / d_wp
				var step_w := minf(d_wp, APPROACH_SPEED_MPS * delta)
				var nxt_w := Vector3(sp.x + dir_w.x * step_w, sp.y, sp.z + dir_w.y * step_w)
				if tile_map == null or _water_path_clear(tile_map, sp, nxt_w):
					sp = nxt_w
					sh["world_pos"] = sp
					sh["cell"] = IsleTileMapScript.world_to_cell(sp.x, sp.z)
					sh["target_facing"] = atan2(dir_w.x, dir_w.y)
					return {"event": "none"}
				ap.remove_at(0)
				sh["approach_path"] = ap
		var to_b := Vector2(cast_bobber_pos.x - sp.x, cast_bobber_pos.z - sp.z)
		var dist := to_b.length()
		var poise_d := shadow_poise_dist_m(int(sh.get("shadow", 2)))
		var min_poise := poise_d - 0.08
		var max_poise := poise_d + 0.06
		if dist < min_poise:
			_approach_backup_elapsed += delta
			if _approach_backup_elapsed < APPROACH_BACKUP_TIMEOUT_S:
				var back_dir := Vector2(-sin(float(sh.get("facing", 0.0))), -cos(float(sh.get("facing", 0.0))))
				if dist > 0.05:
					back_dir = -to_b.normalized()
				var perp_l := Vector2(-back_dir.y, back_dir.x)
				var perp_r := Vector2(back_dir.y, -back_dir.x)
				var diag_l := (back_dir + perp_l).normalized()
				var diag_r := (back_dir + perp_r).normalized()
				var step_b := minf(poise_d - dist, APPROACH_SPEED_MPS * delta)
				var moved_b := false
				var new_dist := dist
				for cd: Vector2 in [back_dir, diag_l, diag_r, perp_l, perp_r]:
					var backed := Vector3(sp.x + cd.x * step_b, sp.y, sp.z + cd.y * step_b)
					var cand_dist := Vector2(cast_bobber_pos.x - backed.x, cast_bobber_pos.z - backed.z).length()
					if cand_dist <= dist + 1e-4:
						continue
					if tile_map == null or _water_path_clear(tile_map, sp, backed):
						sp = backed
						new_dist = cand_dist
						sh["world_pos"] = sp
						sh["cell"] = IsleTileMapScript.world_to_cell(sp.x, sp.z)
						var face_b := Vector2(cast_bobber_pos.x - sp.x, cast_bobber_pos.z - sp.z)
						if face_b.length_squared() > 0.01:
							sh["target_facing"] = atan2(face_b.x, face_b.y)
						moved_b = true
						break
				if moved_b and new_dist < min_poise:
					return {"event": "none"}
		elif dist > max_poise:
			var dir2 := to_b.normalized()
			var step := minf(dist - poise_d, APPROACH_SPEED_MPS * delta)
			var next_sp := Vector3(sp.x + dir2.x * step, sp.y, sp.z + dir2.y * step)
			if tile_map != null and not _water_path_clear(tile_map, sp, next_sp):
				var replan := _find_water_path(tile_map, sp, cast_bobber_pos, 10)
				if replan.size() > 1:
					sh["approach_path"] = replan
					return {"event": "none"}
				# Never allow a fish to swim across dry land or clip a land corner; release attention cleanly!
				sh["ai_state"] = "idle"
				sh.erase("approach_path")
				hooked_shadow_uid = ""
				cast_state = "floating"
				state_timer = 0.0
				return {"event": "none"}
			sp = next_sp
			sh["world_pos"] = sp
			sh["cell"] = IsleTileMapScript.world_to_cell(sp.x, sp.z)
			sh["target_facing"] = atan2(dir2.x, dir2.y)
			return {"event": "none"}
		# Arrived right in front of bobber -> start first nibble/bite sequence!
		sh.erase("approach_path")
		if to_b.length_squared() > 0.01:
			sh["target_facing"] = atan2(to_b.x, to_b.y)
		cast_state = "waiting"
		sh["ai_state"] = "waiting"
		sh["nibble_lunge"] = 0.0
		_phase_elapsed = 0.0
		state_timer = 0.25
		return {"event": "none"}

	# 4. Waiting / Nibbling / Biting cadence (continuous nose-to-bobber peck & plunge latch!)
	var aim_live := Vector2(cast_bobber_pos.x - sp.x, cast_bobber_pos.z - sp.z)
	if aim_live.length_squared() > 0.01:
		sh["target_facing"] = atan2(aim_live.x, aim_live.y)
	_phase_elapsed += delta
	if cast_state == "nibbling":
		# Quick forward peck so the fish snout physically bumps the bobber (peak +0.26m at 0.11s), then recoils!
		var peak_t := 0.11
		var total_t := 0.38
		if _phase_elapsed <= peak_t:
			sh["nibble_lunge"] = sin((_phase_elapsed / peak_t) * (PI * 0.5)) * 0.26
		else:
			var rec_u := clampf((_phase_elapsed - peak_t) / maxf(total_t - peak_t, 0.05), 0.0, 1.0)
			sh["nibble_lunge"] = cos(rec_u * (PI * 0.5)) * 0.26
	elif cast_state == "biting":
		# Chomp right onto the bobber (+0.34m) and stay latched with subtle thrashing until reeled or escaped!
		var ramp_u := clampf(_phase_elapsed / 0.06, 0.0, 1.0)
		sh["nibble_lunge"] = lerpf(0.0, 0.34, ramp_u) + sin(_phase_elapsed * 28.0) * 0.035 * ramp_u

	state_timer -= delta
	if state_timer > 0.0:
		return {"event": "none"}

	if cast_state == "waiting":
		_phase_elapsed = 0.0
		if nibbles_remaining > 0:
			nibbles_remaining -= 1
			cast_state = "nibbling"
			sh["ai_state"] = "nibbling"
			sh["nibble_lunge"] = 0.08
			state_timer = 0.38
			return {"event": "nibble"}
		cast_state = "biting"
		sh["ai_state"] = "biting"
		sh["nibble_lunge"] = 0.24
		var eff_bite_bonus := bite_bonus_sec if bite_bonus_sec >= 0.0 else active_bite_bonus_sec
		state_timer = bite_window_for_fish(int(sh.get("price", 200)), int(sh.get("shadow", 2)), cast_is_golden_rod, eff_bite_bonus)
		return {"event": "bite"}

	if cast_state == "nibbling":
		cast_state = "waiting"
		sh["ai_state"] = "waiting"
		sh["nibble_lunge"] = 0.0
		_phase_elapsed = 0.0
		_tick_seq += 1
		var rng := IsleRngScript.for_stream(world_seed, "fish_pause", _tick_seq * 23 + _spawn_seq)
		# Authentic variable ACNH suspense pause between nibbles (0.65s..1.55s)
		state_timer = rng.randf_range(0.65, 1.55)
		return {"event": "none"}

	if cast_state == "biting":
		var escaped_uid := hooked_shadow_uid
		if active_shadows.has(escaped_uid):
			var sh_esc := active_shadows[escaped_uid] as Dictionary
			_record_shadow_consumed(sh_esc)
			_push_fleeing_shadow(sh_esc, cast_bobber_pos)
		active_shadows.erase(escaped_uid)
		_last_catch_pos = cast_bobber_pos
		_last_catch_cooldown = CATCH_SPOT_COOLDOWN_S
		cast_streak = 0
		cancel_cast()
		return {"event": "escaped"}

	return {"event": "none"}


func reel_in(
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	critterpedia: IsleCritterpediaScript,
	nook_miles: IsleNookMilesScript,
	date_str: String,
	world_seed: int,
	skip_pocket_add: bool = false
) -> Dictionary:
	if cast_state == "idle":
		return {"ok": false, "reason": "not_cast"}
	# Retrieving empty bobber before any fish noticed -> safe pull-back, ZERO streak loss & ZERO scared fish!
	if cast_state in ["floating", "casting_flight"]:
		cancel_cast()
		return {"ok": false, "reason": "retrieved_empty", "escaped": false}
	if cast_state != "biting":
		# Early pull startles the interested fish & resets Cast Master streak!
		if active_shadows.has(hooked_shadow_uid):
			var sh_early := active_shadows[hooked_shadow_uid] as Dictionary
			_record_shadow_consumed(sh_early)
			_push_fleeing_shadow(sh_early, cast_bobber_pos)
			if critterpedia != null and not _active_on_tour and daily_spawn_day_key >= 0:
				critterpedia.daily_fish_spawn_day_key = daily_spawn_day_key
				critterpedia.daily_fish_spawn_count = daily_spawn_count
		active_shadows.erase(hooked_shadow_uid)
		_last_catch_pos = cast_bobber_pos
		_last_catch_cooldown = CATCH_SPOT_COOLDOWN_S
		cast_streak = 0
		cancel_cast()
		return {"ok": false, "reason": "pulled_too_early", "escaped": true}

	var caught_uid := hooked_shadow_uid
	var sh: Dictionary = active_shadows.get(caught_uid, {}) as Dictionary
	var catch_pos := cast_bobber_pos
	_record_shadow_consumed(sh)
	if critterpedia != null and not _active_on_tour and daily_spawn_day_key >= 0:
		critterpedia.daily_fish_spawn_day_key = daily_spawn_day_key
		critterpedia.daily_fish_spawn_count = daily_spawn_count
	active_shadows.erase(caught_uid)
	if not fleeing_shadows.is_empty():
		var cleaned_flee: Array[Dictionary] = []
		for fs in fleeing_shadows:
			if String(fs.get("uid", "")) != caught_uid:
				cleaned_flee.append(fs)
		fleeing_shadows = cleaned_flee
	_last_catch_pos = catch_pos
	_last_catch_cooldown = CATCH_SPOT_COOLDOWN_S
	cancel_cast()
	if sh.is_empty():
		return {"ok": false, "reason": "no_fish"}

	var fid := String(sh.get("fish_id", "fish_crucian_carp"))
	var fdef := db.get_fish(fid)
	# Reuse MaiValley's deterministic procedural fish generator keyed on unique caught_uid (never clones same-wave catches!)
	_catch_seq += 1
	var uid_salt := ("%s|%s|%d" % [caught_uid, fid, _catch_seq]).hash()
	var fish_seed := absi(int(world_seed * 1103515245 + uid_salt * 12345 + fid.hash())) & 0x7FFFFFFF
	var fgen := _ensure_fish_gen()
	var spec := fgen.generate_specimen_from_spec(fdef, fish_seed, true)
	var cm_val := float(spec.get("length_cm", snappedf(float(fdef.get("cm_min", 20.0)), 0.1)))
	var variant := String(spec.get("pattern_variant", "normal"))
	var variant_label := String(spec.get("pattern_variant_label", "常见纹色"))
	var is_rare_var := bool(spec.get("is_rare_variant", false))
	var size_class := String(spec.get("size_class", "common"))
	var sell_price := int(spec.get("sell_price", int(fdef.get("price", 200))))
	var fish_meta := {
		"cm": cm_val,
		"length_mm": int(spec.get("length_mm", int(roundf(cm_val * 10.0)))),
		"seed": fish_seed,
		"size_class": size_class,
		"pattern_variant": variant,
		"pattern_variant_label": variant_label,
		"is_rare_variant": is_rare_var,
		"body_scale_ratio": float(spec.get("body_scale_ratio", 1.0)),
		"fin_scale_ratio": float(spec.get("fin_scale_ratio", 1.0)),
		"pattern_density": float(spec.get("pattern_density", 0.5)),
		"color_shift": float(spec.get("color_shift", 0.0)),
		"sell_price": sell_price,
	}

	cast_streak += 1
	best_cast_streak = maxi(best_cast_streak, cast_streak)
	if nook_miles != null:
		nook_miles.set_stat_max("cast_streak_best", best_cast_streak)

	var kept_in_pocket := false
	if not skip_pocket_add and pockets.can_add(fid, 1, variant, fish_meta):
		pockets.add_item(fid, 1, -1, variant, fish_meta)
		kept_in_pocket = true

	var log_res := critterpedia.record_catch(fid, "fish", cm_val, date_str, variant, nook_miles) if critterpedia != null else {}
	var dur := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
	var fname := String(fdef.get("name", fid))
	var quip := String(FISH_QUIPS_ZH.get(fid, "钓到了 %s！真是一次酣畅淋漓的垂钓！" % fname))
	return {
		"ok": true,
		"fish_id": fid,
		"name": fname,
		"cm": cm_val,
		"length_mm": int(fish_meta["length_mm"]),
		"size_class": size_class,
		"variant": variant,
		"variant_label": variant_label,
		"is_rare_variant": is_rare_var,
		"sell_price": sell_price,
		"specimen": spec,
		"fish_meta": fish_meta,
		"catch_quip": quip,
		"catch_pos": catch_pos,
		"cast_streak": cast_streak,
		"kept_in_pocket": kept_in_pocket,
		"full_pocket": not kept_in_pocket,
		"is_new": bool(log_res.get("is_new", false)),
		"is_record": bool(log_res.get("is_record", false)),
		"tool_broke": bool(dur.get("broke", false)),
	}


func _has_shadow_near(cell: Vector2i, min_dist: float) -> bool:
	for sv in active_shadows.values():
		var sc: Vector2i = (sv as Dictionary)["cell"] as Vector2i
		if Vector2(float(sc.x - cell.x), float(sc.y - cell.y)).length() < min_dist:
			return true
	return false


# ==============================================================================
# G7 Freshwater Lake Creel Trap (`furn_lake_creel`, max 4, 0 durability, 0 new save modules)
# ==============================================================================

static func is_creel_placement(p: Dictionary) -> bool:
	if p.is_empty():
		return false
	return String(p.get("item_id", "")) == LAKE_CREEL_ITEM_ID or String(p.get("def_id", "")) == LAKE_CREEL_ITEM_ID


static func _is_armed_creel(p: Dictionary) -> bool:
	return is_creel_placement(p) and String(p.get("meta", {}).get("creel_state", "armed")) == "armed"


static func count_placed_creels(tile_map: IsleTileMapScript, armed_only: bool = false) -> int:
	if tile_map == null:
		return 0
	var cnt := 0
	for pv in tile_map.placements.values():
		if pv is Dictionary and (_is_armed_creel(pv) if armed_only else is_creel_placement(pv)):
			cnt += 1
	return cnt


static func is_valid_creel_bank_cell(tile_map: IsleTileMapScript, cell: Vector2i) -> bool:
	## True when `cell` is a free walkable shore tile directly adjacent to Lake, river, or pond freshwater.
	if tile_map == null or not tile_map.in_bounds(cell.x, cell.y):
		return false
	if not tile_map.get_walkable_land(cell.x, cell.y):
		return false
	var g := tile_map.get_ground(cell.x, cell.y)
	if g != IsleTileMapScript.Ground.GRASS and g != IsleTileMapScript.Ground.ROCK_SHORE:
		return false
	if tile_map.is_boundary_ridge(cell.x, cell.y) or tile_map.is_bridge_cell(cell.x, cell.y) or tile_map.is_gatehouse_cell(cell.x, cell.y):
		return false
	if tile_map.is_plaza_curb_clearance_cell(cell.x, cell.y) or tile_map.is_building_doorway_or_apron_cell(cell.x, cell.y):
		return false
	if not tile_map.get_ramp_at(cell.x, cell.y).is_empty():
		return false
	if not tile_map.get_any_placement_at(cell.x, cell.y).is_empty():
		return false
	var is_lake_map := tile_map.is_lake()
	for d: Vector2i in DIRS_4:
		var nx := cell.x + d.x
		var nz := cell.y + d.y
		if not tile_map.in_bounds(nx, nz):
			continue
		var ng := tile_map.get_ground(nx, nz)
		if ng == IsleTileMapScript.Ground.RIVER or ng == IsleTileMapScript.Ground.POND or (is_lake_map and ng == IsleTileMapScript.Ground.SEA):
			return true
	return false


static func place_lake_creel(
	cell: Vector2i,
	tile_map: IsleTileMapScript,
	day_key: int,
	placement_id: String = ""
) -> Dictionary:
	if tile_map == null or tile_map.write_fence:
		return {"ok": false, "reason": "map_unavailable"}
	if count_placed_creels(tile_map) >= MAX_PLACED_LAKE_CREELS:
		return {"ok": false, "reason": "creel_cap_reached", "max": MAX_PLACED_LAKE_CREELS}
	if not is_valid_creel_bank_cell(tile_map, cell):
		return {"ok": false, "reason": "must_be_freshwater_bank"}
	var pid := placement_id.strip_edges()
	if pid.is_empty():
		pid = "creel_%d_%d_%d" % [day_key, cell.x, cell.y]
	var added := tile_map.add_placement({
		"id": pid,
		"kind": "furniture",
		"item_id": LAKE_CREEL_ITEM_ID,
		"cx": cell.x,
		"cz": cell.y,
		"w": 1,
		"h": 1,
		"blocking": true,
		"meta": {
			"creel_state": "armed",
			"creel_elapsed_s": 0.0,
			"creel_placed_dk": day_key,
			"creel_harvests": 0,
			"creel_catch": {},
		},
	})
	if not added:
		return {"ok": false, "reason": "blocked"}
	return {
		"ok": true,
		"placement_id": pid,
		"cell": cell,
		"placed_count": count_placed_creels(tile_map),
	}


static func _resolve_creel_catch(
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	world_seed: int,
	day_key: int,
	cx: int,
	cz: int,
	harvests: int,
	hemisphere: String,
	month: int,
	hour: int,
	is_raining: bool,
	env_mods: Dictionary = {}
) -> Dictionary:
	var salt := day_key * 97 + harvests * 31 + cx * 13 + cz
	var rng := IsleRngScript.for_stream(world_seed, "lake_creel", salt)
	var is_lake_map := tile_map != null and tile_map.is_lake()
	var roll_fish := rng.randf() < 0.58
	if roll_fish and db != null:
		var fish_pool: Array[Dictionary] = []
		for fv in db.fish:
			var fd := fv as Dictionary
			var fhab := String(fd.get("habitat", ""))
			var fbio := String(fd.get("biome", "both"))
			if fbio == "island_only" or int(fd.get("shadow", 2)) >= 6:
				continue
			if bool(fd.get("lake_deep", false)) and not is_lake_map:
				continue
			if fhab in ["pond", "river"] or (is_lake_map and bool(fd.get("lake_deep", false))):
				if IsleContentDBScript.is_critter_active(fd, hemisphere, month, hour, is_raining):
					fish_pool.append(fd)
		if fish_pool.is_empty():
			for fv2 in db.fish:
				var fd2 := fv2 as Dictionary
				var fhab2 := String(fd2.get("habitat", ""))
				if String(fd2.get("biome", "both")) == "island_only" or int(fd2.get("shadow", 2)) >= 6:
					continue
				if bool(fd2.get("lake_deep", false)) and not is_lake_map:
					continue
				if fhab2 in ["pond", "river"]:
					fish_pool.append(fd2)
		if not fish_pool.is_empty():
			var weights: Array[float] = []
			var total_w := 0.0
			for fcand in fish_pool:
				var w := compute_fish_spawn_weight(fcand, String(fcand.get("habitat", "pond")), is_lake_map, is_lake_map, env_mods)
				weights.append(w)
				total_w += w
			var pick_r := rng.randf() * maxf(0.001, total_w)
			var chosen: Dictionary = fish_pool[0]
			var acc := 0.0
			for wi in range(fish_pool.size()):
				acc += weights[wi]
				if pick_r <= acc:
					chosen = fish_pool[wi]
					break
			var fid := String(chosen.get("id", "fish_crawfish"))
			var fgen := ValleyFishGenScript.new(true)
			var fish_seed := absi(IsleRngScript.hash_seed(world_seed, "lake_creel_fish", salt, fid)) & 0x7FFFFFFF
			var spec := fgen.generate_specimen_from_spec(chosen, fish_seed, true)
			var cm_val := float(spec.get("length_cm", snappedf(float(chosen.get("cm_min", 14.0)), 0.1)))
			var variant := String(spec.get("pattern_variant", "normal"))
			return {
				"kind": "fish",
				"item_id": fid,
				"qty": 1,
				"variant": variant,
				"meta": {
					"cm": cm_val,
					"length_mm": int(spec.get("length_mm", int(roundf(cm_val * 10.0)))),
					"seed": fish_seed,
					"size_class": String(spec.get("size_class", "common")),
					"pattern_variant": variant,
					"pattern_variant_label": String(spec.get("pattern_variant_label", "常见纹色")),
					"is_rare_variant": bool(spec.get("is_rare_variant", false)),
					"sell_price": int(spec.get("sell_price", int(chosen.get("price", 200)))),
					"terroir": "lake" if is_lake_map else "river",
				},
			}

	var forage_pool: Array[String] = []
	for fid_f in LAKE_CREEL_BENTHIC_FORAGE:
		if db == null or db.has_item(fid_f):
			forage_pool.append(fid_f)
	if forage_pool.is_empty():
		forage_pool = LAKE_CREEL_BENTHIC_FORAGE.duplicate()
	var chosen_forage := forage_pool[rng.randi_range(0, forage_pool.size() - 1)]
	return {
		"kind": "forage",
		"item_id": chosen_forage,
		"qty": 1,
		"variant": "",
		"meta": {},
	}


static func tick_lake_creels(
	delta_sec: float,
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	world_seed: int,
	day_key: int,
	hemisphere: String = "north",
	month: int = 6,
	hour: int = 10,
	is_raining: bool = false,
	env_mods: Dictionary = {}
) -> Dictionary:
	## Advances active runtime timer on armed `furn_lake_creel` traps; resolves deterministically after 20 min (1200s).
	var newly_ready: Array[String] = []
	var updated := 0
	if tile_map == null or tile_map.write_fence or delta_sec <= 0.0:
		return {"updated": 0, "newly_ready": newly_ready}
	var pids := tile_map.placements.keys()
	pids.sort()
	for pid_v in pids:
		var pid := String(pid_v)
		var p_ro := tile_map.placements[pid] as Dictionary
		if not _is_armed_creel(p_ro):
			continue
		var md_ro: Dictionary = p_ro.get("meta", {})
		var p_u := p_ro.duplicate(true)
		var md: Dictionary = md_ro.duplicate(true)
		var elapsed := float(md.get("creel_elapsed_s", 0.0)) + delta_sec
		md["creel_elapsed_s"] = snappedf(elapsed, 0.1)
		if elapsed >= LAKE_CREEL_DURATION_SEC:
			var catch_d := _resolve_creel_catch(
				tile_map, db, world_seed, day_key,
				int(p_ro.get("cx", 0)), int(p_ro.get("cz", 0)),
				int(md.get("creel_harvests", 0)),
				hemisphere, month, hour, is_raining, env_mods
			)
			md["creel_state"] = "ready"
			md["creel_catch"] = catch_d
			newly_ready.append(pid)
		p_u["meta"] = md
		if tile_map.update_placement(pid, p_u):
			updated += 1
	return {"updated": updated, "newly_ready": newly_ready}


static func rollover_lake_creels(
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	world_seed: int,
	day_key: int,
	hemisphere: String = "north",
	month: int = 6,
	is_raining: bool = false,
	env_mods: Dictionary = {}
) -> Dictionary:
	## 05:00 day rollover resolver: any armed `furn_lake_creel` placed on an earlier game day resolves deterministically.
	var ready_pids: Array[String] = []
	if tile_map == null or tile_map.write_fence:
		return {"resolved": 0, "ready_pids": ready_pids}
	var pids := tile_map.placements.keys()
	pids.sort()
	for pid_v in pids:
		var pid := String(pid_v)
		var p_ro := tile_map.placements[pid] as Dictionary
		if not is_creel_placement(p_ro):
			continue
		var md_ro: Dictionary = (p_ro.get("meta", {}) as Dictionary) if (p_ro.get("meta") is Dictionary) else {}
		if String(md_ro.get("creel_state", "armed")) != "armed":
			continue
		var placed_dk := int(md_ro.get("creel_placed_dk", day_key))
		if placed_dk >= day_key:
			continue
		var p_u := p_ro.duplicate(true)
		var md: Dictionary = md_ro.duplicate(true)
		md["creel_elapsed_s"] = LAKE_CREEL_DURATION_SEC
		md["creel_state"] = "ready"
		md["creel_catch"] = _resolve_creel_catch(
			tile_map, db, world_seed, day_key,
			int(p_ro.get("cx", 0)), int(p_ro.get("cz", 0)),
			int(md.get("creel_harvests", 0)),
			hemisphere, month, 6, is_raining, env_mods
		)
		p_u["meta"] = md
		if tile_map.update_placement(pid, p_u):
			ready_pids.append(pid)
	return {"resolved": ready_pids.size(), "ready_pids": ready_pids}


static func collect_lake_creel(
	placement_id: String,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	day_key: int,
	critterpedia: IsleCritterpediaScript = null,
	nook_miles: IsleNookMilesScript = null,
	date_str: String = "",
	rearm: bool = true
) -> Dictionary:
	## Collects resolved catch from a ready `furn_lake_creel` atomically (durability_max == 0, never breaks!).
	if tile_map == null or tile_map.write_fence or pockets == null:
		return {"ok": false, "reason": "unavailable"}
	if not tile_map.placements.has(placement_id):
		return {"ok": false, "reason": "creel_not_found"}
	var p_ro := tile_map.placements[placement_id] as Dictionary
	if not is_creel_placement(p_ro):
		return {"ok": false, "reason": "not_a_creel"}
	var md_ro: Dictionary = (p_ro.get("meta", {}) as Dictionary) if (p_ro.get("meta") is Dictionary) else {}
	if String(md_ro.get("creel_state", "")) != "ready":
		return {"ok": false, "reason": "creel_not_ready"}
	var catch_v: Variant = md_ro.get("creel_catch", {})
	if not (catch_v is Dictionary) or (catch_v as Dictionary).is_empty():
		return {"ok": false, "reason": "creel_empty"}
	var catch_d := catch_v as Dictionary
	var iid := String(catch_d.get("item_id", ""))
	var qty := maxi(1, int(catch_d.get("qty", 1)))
	var variant := String(catch_d.get("variant", ""))
	var imeta: Dictionary = (catch_d.get("meta", {}) as Dictionary).duplicate(true) if (catch_d.get("meta") is Dictionary) else {}
	if iid.is_empty():
		return {"ok": false, "reason": "creel_empty"}
	if not pockets.can_add(iid, qty, variant, imeta):
		return {"ok": false, "reason": "pocket_full"}
	var add_r := pockets.add_item(iid, qty, -1, variant, imeta)
	if not bool(add_r.get("ok", false)):
		return {"ok": false, "reason": "pocket_full"}

	var kind := String(catch_d.get("kind", "forage"))
	var log_res: Dictionary = {}
	if kind == "fish" and critterpedia != null:
		log_res = critterpedia.record_catch(iid, "fish", float(imeta.get("cm", 20.0)), date_str, variant, nook_miles)

	var p_u := p_ro.duplicate(true)
	var md: Dictionary = md_ro.duplicate(true)
	var next_h := int(md.get("creel_harvests", 0)) + 1
	md["creel_harvests"] = next_h
	md["creel_catch"] = {}
	md["creel_elapsed_s"] = 0.0
	md["creel_placed_dk"] = day_key
	md["creel_state"] = "armed" if rearm else "idle"
	p_u["meta"] = md
	tile_map.update_placement(placement_id, p_u)
	return {
		"ok": true,
		"placement_id": placement_id,
		"kind": kind,
		"item_id": iid,
		"qty": qty,
		"name": db.get_item_name(iid) if db != null else iid,
		"variant": variant,
		"meta": imeta,
		"creel_harvests": next_h,
		"rearmed": rearm,
		"is_new": bool(log_res.get("is_new", false)),
		"is_record": bool(log_res.get("is_record", false)),
	}
