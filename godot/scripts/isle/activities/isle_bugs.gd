extends RefCounted
class_name IsleBugs
## Authentic ACNH Multi-Habitat Procedural 3D Bug Engine:
## - 30 seasonal/hourly/weather-filtered 3D bugs (incl. rain-only Snails & night Tarantulas)
## - Real ACNH Skittishness & Sneak/Walk/Run Scare Radii (slow creep protects rare tree/flower bugs!)
## - Authentic Tarantula Red-Light-Green-Light Aggro (rears up in threat stance -> stop until calm -> chase & faint if provoked!)
## - Live Buzzing Wasp Swarms from Shaken Trees (1.35s reaction window -> net-catch 2,500-Bell Wasp OR get stung -> swollen eye -> cure with Medicine / 2nd sting faints home!)
## - 30 playful ACNH-style Chinese catch quips + zero tool durability loss.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const MAX_ACTIVE_BUGS: int = 4
const MIN_BUG_SPACING_CELLS: float = 6.5
const FULL_MOON_NOCTURNAL_MULT: float = 1.45

# G7 Biome-Exclusive Bugs (4 Lake + 4 Island; enforced via biome_filter == "lake"|"island")
const LAKE_EXCLUSIVE_BUG_IDS: Array[String] = [
	"bug_lake_damselfly",
	"bug_lotus_skipper",
	"bug_reed_katydid",
	"bug_mist_firefly",
]
const ISLAND_EXCLUSIVE_BUG_IDS: Array[String] = [
	"bug_coral_tiger_beetle",
	"bug_sea_breeze_swallowtail",
	"bug_dune_cicada",
	"bug_palm_weevil",
]

const BUG_QUIPS_ZH := {
	"bug_common_butterfly": "抓到了纹白蝶！春风里最轻盈的小白手帕～",
	"bug_yellow_butterfly": "抓到了斑缘豆粉蝶！像一片会飞的嫩黄花瓣！",
	"bug_tiger_butterfly": "抓到了凤蝶！优雅的花纹让人移不开眼！",
	"bug_peacock_butterfly": "抓到了乌鸦凤蝶！翅膀闪着翡翠般的光泽！",
	"bug_emperor_butterfly": "抓到了大蓝闪蝶！夜色里的一抹宝石蓝奇迹！",
	"bug_monarch_butterfly": "抓到了大桦斑蝶！橘色翅膀带着秋日的暖意～",
	"bug_paper_kite": "抓到了大帛斑蝶！慢悠悠飘得像一只小风筝！",
	"bug_queen_alexandra": "抓到了亚历山大凤蝶！整座岛上最壮观的华丽蝶王！",
	"bug_atlas_moth": "抓到了皇蛾！这翼展几乎比我的脸还宽呢！",
	"bug_honeybee": "抓到了蜜蜂！嗡嗡忙着酿花蜜的小工匠～",
	"bug_wasp": "抓到了黄蜂！！好险好险，差点就被蛰肿脸啦！",
	"bug_mantis": "抓到了螳螂！两把小镰刀摆得好有架势！",
	"bug_orchid_mantis": "抓到了兰花螳螂！伪装成粉嫩兰花也被我识破啦！",
	"bug_ladybug": "抓到了瓢虫！数一数背上的小圆点吧～",
	"bug_darner_dragonfly": "抓到了绿胸晏蜓！飞得那么快还是进了网！",
	"bug_red_dragonfly": "抓到了红蜻蜓！一看到它就知道秋天近啦！",
	"bug_banded_dragonfly": "抓到了无霸勾蜓！空中霸主终于被我拦下来了！",
	"bug_firefly": "抓到了萤火虫！夏夜溪畔提着小灯笼的精灵～",
	"bug_cricket": "抓到了蟋蟀！今晚的草丛音乐会主角登场！",
	"bug_bell_cricket": "抓到了铃虫！清脆的叫声真像风铃叮当～",
	"bug_brown_cicada": "抓到了油蝉！盛夏午后最热闹的树冠大合唱！",
	"bug_evening_cicada": "抓到了暮蝉！黄昏时分淡淡的怀旧清鸣～",
	"bug_citrus_longhorned": "抓到了星天牛！黑白斑点配长触角真时髦！",
	"bug_jewel_beetle": "抓到了吉丁虫！阳光下像一颗会发光的绿宝石！",
	"bug_horned_dynastid": "抓到了独角仙！威风凛凛的夏夜森林力士！",
	"bug_rainbow_stag": "抓到了彩虹锹形虫！甲壳折射着七彩霞光！",
	"bug_golden_stag": "抓到了黄金鬼锹形虫！传说级的闪耀金甲到手！！",
	"bug_snail": "抓到了蜗牛！雨天才肯慢吞吞探出头来散步呢～",
	"bug_pill_bug": "抓到了鼠妇！吓了一跳立刻滚成小圆球啦！",
	"bug_tarantula": "抓到了狼蛛！！心跳加速，幸好一二三木头人稳住了！！",
	"bug_lake_damselfly": "抓到了湖蓝豆娘！像一抹停在芦苇尖的晴空呢～",
	"bug_lotus_skipper": "抓到了荷叶弄蝶！在莲叶间轻巧跃动真灵动！",
	"bug_reed_katydid": "抓到了芦苇螽斯！湖畔晚风里的清脆提琴手～",
	"bug_mist_firefly": "抓到了松雾萤火虫！雾气里拎着琥珀灯笼的小精灵！",
	"bug_coral_tiger_beetle": "抓到了珊瑚虎甲！沙滩上飞奔也逃不过我的网！",
	"bug_sea_breeze_swallowtail": "抓到了海风凤蝶！翅膀带着潮汐般柔美的蓝金纹！",
	"bug_dune_cicada": "抓到了沙丘蝉！海滨椰影下最热情的夏日吟唱！",
	"bug_palm_weevil": "抓到了棕榈象甲！紧抱椰树干差一点就藏过去啦！",
}

var active_bugs: Dictionary = {} # uid -> {uid, bug_id, habitat, cell, world_pos, flight_center, phase, ai_state, state_timer, chase_ttl, skittish, threat_cooldown, is_swarm, ethology, ...}
var fleeing_bugs: Array[Dictionary] = [] # Visual-only fleeing bugs (non-catchable, smooth flight/hop escape before despawn!)
var player_stung: bool = false
var active_is_full_moon: bool = false # G8 nocturnal bug spawn weight boost (1.45x)
var _spawn_seq: int = 0
var _eth_seq: int = 0
var _catch_seq: int = 0


func reset_runtime() -> void:
	active_bugs.clear()
	fleeing_bugs.clear()
	player_stung = false
	active_is_full_moon = false
	_catch_seq = 0


func set_full_moon(is_full_moon: bool) -> void:
	active_is_full_moon = is_full_moon


func set_environment_modifiers(env_sample: Dictionary) -> void:
	active_is_full_moon = bool(env_sample.get("is_full_moon", false))


static func _classify_ethology(bug_id: String, bdef: Dictionary) -> String:
	var hab := String(bdef.get("habitat", "flying"))
	var mk := String(bdef.get("mesh_kind", ""))
	if bug_id == "bug_tarantula":
		return "tarantula"
	if bug_id == "bug_wasp":
		return "wasp"
	if bug_id == "bug_firefly" or "firefly" in bug_id or mk == "firefly":
		return "firefly_drift"
	if bug_id == "bug_honeybee" or mk == "bee":
		return "bee_forage"
	if mk == "dragonfly" or "dragonfly" in bug_id or "damselfly" in bug_id:
		return "dragonfly_dart"
	if bug_id in ["bug_cricket", "bug_bell_cricket", "bug_reed_katydid"] or "katydid" in bug_id:
		return "cricket_hop"
	if bug_id in ["bug_snail", "bug_pill_bug", "bug_ladybug", "bug_coral_tiger_beetle"]:
		return "crawler_slow"
	if mk == "mantis" or "mantis" in bug_id:
		return "mantis_ambush"
	if hab in ["trees", "stumps"] or "cicada" in bug_id or "weevil" in bug_id:
		return "tree_perch"
	if mk == "butterfly" or hab == "flying" or "skipper" in bug_id or "swallowtail" in bug_id:
		return "butterfly_flutter"
	return "crawler_slow"


static func _flee_mode_for(eth: String, bug_id: String) -> String:
	if bug_id == "bug_snail":
		return "retract_fade"
	if bug_id == "bug_pill_bug":
		return "scurry_away"
	if eth in ["cricket_hop", "mantis_ambush"]:
		return "hop_away"
	if eth == "dragonfly_dart":
		return "dart_away"
	return "fly_up"


func _push_fleeing_bug(rec: Dictionary, away_from: Vector3) -> void:
	var wp: Vector3 = rec.get("world_pos", Vector3.ZERO) as Vector3
	var bid := String(rec.get("bug_id", "bug_common_butterfly"))
	var eth := String(rec.get("ethology", "butterfly_flutter"))
	var fmode := _flee_mode_for(eth, bid)
	var away := Vector2(wp.x - away_from.x, wp.z - away_from.z) if away_from.is_finite() else Vector2(1.0, 0.4)
	if away.length_squared() < 0.01:
		var ph := float(rec.get("phase", 0.0))
		away = Vector2(cos(ph), sin(ph))
	else:
		away = away.normalized()
	var spd_h := 6.2 if fmode == "dart_away" else (3.6 if fmode == "hop_away" else (2.4 if fmode == "scurry_away" else (0.0 if fmode == "retract_fade" else 4.2)))
	var spd_y := 1.9 if fmode == "dart_away" else (2.7 if fmode == "fly_up" else 0.0)
	var max_ttl := 0.95 if fmode == "retract_fade" else (1.25 if fmode == "dart_away" else 1.40)
	fleeing_bugs.append({
		"uid": String(rec.get("uid", "")),
		"bug_id": bid,
		"habitat": String(rec.get("habitat", "flying")),
		"host_pid": String(rec.get("host_pid", "")),
		"base_cell": rec.get("cell", IsleTileMapScript.world_to_cell(wp.x, wp.z)),
		"ethology": eth,
		"flee_mode": fmode,
		"world_pos": wp,
		"base_y": wp.y,
		"vel_xz": away * spd_h,
		"vel_y": spd_y,
		"phase": float(rec.get("phase", 0.0)),
		"ttl": max_ttl,
		"max_ttl": max_ttl,
	})


static func _eth_hash(seed_i: int) -> float:
	return fposmod(sin(float(seed_i) * 12.9898 + 78.233) * 43758.5453, 1.0)


static func _classify_skittish(bug_id: String, bdef: Dictionary) -> int:
	if bug_id == "bug_tarantula":
		return 2 # Aggressive Red-Light-Green-Light!
	var hab := String(bdef.get("habitat", "flying"))
	var price := int(bdef.get("price", 200))
	if price >= 2000 or hab in ["trees", "stumps"]:
		return 1 # Skittish — sneak required to get close!
	return 0


static func matches_biome_filter(bdef: Dictionary, is_lake: bool) -> bool:
	## Strict G7 biome_filter gate ("lake" | "island") for the 8 biome-exclusive bugs.
	var bf := String(bdef.get("biome_filter", "")).strip_edges().to_lower()
	if bf.is_empty():
		var bid := String(bdef.get("id", ""))
		if bid in LAKE_EXCLUSIVE_BUG_IDS:
			bf = "lake"
		elif bid in ISLAND_EXCLUSIVE_BUG_IDS:
			bf = "island"
	if bf == "lake":
		return is_lake
	if bf == "island":
		return not is_lake
	return true


static func is_nocturnal_bug(bdef: Dictionary) -> bool:
	var hrs: Variant = bdef.get("hours", [0, 24])
	if not (hrs is Array) or (hrs as Array).size() < 2:
		return false
	var h0 := int((hrs as Array)[0])
	var h1 := int((hrs as Array)[1])
	if h0 == 0 and h1 >= 24:
		return false
	return (h0 > h1) or (h0 >= 18)


static func biome_weight_for_bug(bdef: Dictionary, is_lake: bool, is_full_moon: bool = false) -> float:
	if not matches_biome_filter(bdef, is_lake):
		return 0.0
	var bid := String(bdef.get("id", ""))
	var biome := String(bdef.get("biome", "both"))
	var bf := String(bdef.get("biome_filter", "")).strip_edges().to_lower()
	var price := maxf(120.0, float(bdef.get("price", 200)))
	var rarity_w := clampf(1600.0 / price, 0.24, 5.2)
	var biome_mult := 1.0
	if is_lake:
		if bid == "bug_firefly" or bid == "bug_mist_firefly":
			biome_mult = 3.2
		elif bid == "bug_tarantula":
			biome_mult = 0.28
		elif bf == "lake" or biome == "lake":
			biome_mult = 2.6
		elif biome == "island":
			biome_mult = 0.42
		else:
			biome_mult = 1.1
	else:
		if bf == "island" or biome == "island":
			biome_mult = 2.35
		elif biome == "lake":
			biome_mult = 0.48
		else:
			biome_mult = 1.15
	var moon_mult := FULL_MOON_NOCTURNAL_MULT if (is_full_moon and is_nocturnal_bug(bdef)) else 1.0
	return rarity_w * biome_mult * moon_mult


static func get_eligible_bugs(db: IsleContentDBScript, habitat: String, hemisphere: String, month: int, hour: int, is_raining: bool, is_lake: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null:
		return out
	for b in db.bugs:
		var bd := b as Dictionary
		# Wasps ONLY emerge when shaking a wasp tree, never randomly idle on bark!
		if String(bd.get("id", "")) == "bug_wasp":
			continue
		if not matches_biome_filter(bd, is_lake):
			continue
		if not habitat.is_empty() and String(bd.get("habitat", "")) != habitat:
			continue
		var check_bd := bd
		if is_lake and bd.has("lake_months_n") and (bd["lake_months_n"] is Array):
			check_bd = bd.duplicate()
			check_bd["months_n"] = bd["lake_months_n"]
		if IsleContentDBScript.is_critter_active(check_bd, hemisphere, month, hour, is_raining):
			out.append(bd)
	return out


func refresh_nearby_bugs(
	player_cell: Vector2i,
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	hemisphere: String,
	month: int,
	hour: int,
	is_raining: bool,
	world_seed: int,
	keep_cell: Vector2i = Vector2i(-1, -1),
	is_full_moon: bool = false
) -> void:
	if tile_map == null or db == null:
		return
	var drop_uids: Array[String] = []
	for uid in active_bugs.keys():
		var bd := active_bugs[uid] as Dictionary
		if bool(bd.get("is_swarm", false)) or String(bd.get("ai_state", "idle")) in ["chasing", "wasp_alert", "wasp_chasing"]:
			continue
		var bc: Vector2i = bd["cell"] as Vector2i
		var far_player := Vector2(float(bc.x - player_cell.x), float(bc.y - player_cell.y)).length() > 22.0
		var far_cam := (keep_cell.x < 0) or (Vector2(float(bc.x - keep_cell.x), float(bc.y - keep_cell.y)).length() > 22.0)
		if far_player and far_cam:
			drop_uids.append(String(uid))
	for d in drop_uids:
		active_bugs.erase(d)

	if active_bugs.size() >= MAX_ACTIVE_BUGS:
		return

	var rng := IsleRngScript.for_stream(world_seed, "bug_spawn", _spawn_seq + month * 100 + hour)
	var is_lake := tile_map.is_lake()
	var spawn_anchor := player_cell
	if keep_cell.x >= 0 and Vector2(float(keep_cell.x - player_cell.x), float(keep_cell.y - player_cell.y)).length() > 14.0 and (_spawn_seq % 2 == 0):
		spawn_anchor = keep_cell
	var all_active := get_eligible_bugs(db, "", hemisphere, month, hour, is_raining, is_lake)
	if all_active.is_empty():
		return

	var eff_full_moon := is_full_moon or active_is_full_moon
	var weights: Array[float] = []
	var total_w := 0.0
	for bd_w in all_active:
		var w := biome_weight_for_bug(bd_w, is_lake, eff_full_moon)
		weights.append(w)
		total_w += w

	var hab_buckets := _build_nearby_habitat_buckets(spawn_anchor, tile_map)
	var added := 0
	var max_add := 2 if active_bugs.is_empty() else 1
	for _a in range(32):
		if active_bugs.size() >= MAX_ACTIVE_BUGS or added >= max_add:
			break
		var r_pick := rng.randf() * maxf(0.001, total_w)
		var pick: Dictionary = all_active[0]
		var acc := 0.0
		for wi in range(all_active.size()):
			acc += weights[wi]
			if r_pick <= acc:
				pick = all_active[wi]
				break
		var hab := String(pick.get("habitat", "flying"))
		var mk := String(pick.get("mesh_kind", ""))
		var spot := _find_habitat_cell(spawn_anchor, hab, tile_map, rng, mk, hab_buckets)
		if spot.x < 0:
			continue
		if Vector2(float(spot.x - spawn_anchor.x), float(spot.y - spawn_anchor.y)).length() < 4.5:
			continue
		if _has_bug_near(spot, MIN_BUG_SPACING_CELLS):
			continue
		spawn_bug_at(String(pick["id"]), spot, tile_map, db, rng.randf() * TAU)
		added += 1


func spawn_bug_at(bug_id: String, cell: Vector2i, tile_map: IsleTileMapScript, db: IsleContentDBScript, phase: float = 0.0) -> Dictionary:
	var bdef := db.get_bug(bug_id) if db != null else {}
	if bdef.is_empty() or tile_map == null:
		return {}
	_spawn_seq += 1
	var uid := "bug_%d" % _spawn_seq
	var hab := String(bdef.get("habitat", "flying"))
	var wp := tile_map.cell_center_world(cell.x, cell.y)
	wp.y = tile_map.world_surface_y(wp.x, wp.z)
	if hab == "flying" or hab == "water_surface":
		wp.y += 1.05
	elif hab == "trees":
		wp.y += 1.25
		wp.z += 0.45
	elif hab == "flowers" or hab == "stumps" or hab == "rocks":
		wp.y += 0.45
	else:
		wp.y += 0.12
	var eth := _classify_ethology(bug_id, bdef)
	# G9 Pollinators: butterflies & bees locate a nearby flower blossom so perching returns a candidate pollination cell!
	var perch_pos := Vector3.INF
	var perch_cell := Vector2i(-1, -1)
	if eth == "butterfly_flutter" or eth == "bee_forage":
		if hab == "flowers":
			perch_pos = Vector3(wp.x, tile_map.world_surface_y(wp.x, wp.z) + 0.38, wp.z)
			perch_cell = cell
		else:
			var best_fd := 4.8
			for pv in tile_map.placements.values():
				var pd := pv as Dictionary
				if String(pd.get("kind", "")) != "flower":
					continue
				var fcx := int(pd.get("cx", 0))
				var fcz := int(pd.get("cz", 0))
				var fwp := tile_map.cell_center_world(fcx, fcz)
				var fd := Vector2(fwp.x - wp.x, fwp.z - wp.z).length()
				if fd < best_fd:
					best_fd = fd
					perch_pos = Vector3(fwp.x, tile_map.world_surface_y(fwp.x, fwp.z) + 0.38, fwp.z)
					perch_cell = Vector2i(fcx, fcz)
	var host_p := tile_map.get_any_placement_at(cell.x, cell.y)
	var host_pid := String(host_p.get("id", ""))
	var rec := {
		"uid": uid,
		"bug_id": bug_id,
		"habitat": hab,
		"host_pid": host_pid,
		"ethology": eth,
		"cell": cell,
		"world_pos": wp,
		"flight_center": wp,
		"perch_pos": perch_pos,
		"perch_cell": perch_cell,
		"pollination_emitted": false,
		"wp_target": wp,
		"hop_start": wp,
		"hop_t": 0.0,
		"hop_dur": 0.36,
		"phase": phase,
		"ai_state": "idle", # idle, perch_flower, hover, dart, crawl, hop, alert, threat, chasing, wasp_alert, wasp_chasing
		"behavior_timer": 2.0 + _eth_hash(_spawn_seq * 19 + 3) * 3.0,
		"state_timer": 0.0,
		"chase_ttl": 0.0,
		"threat_cooldown": 0.0,
		"skittish": _classify_skittish(bug_id, bdef),
		"is_swarm": false,
	}
	active_bugs[uid] = rec
	return rec


func spawn_wasp_swarm(nest_world_pos: Vector3, player_world_pos: Vector3) -> Dictionary:
	## Authentic ACNH Wasp Swarm: drops from shaken tree, buzzes for a 1.35s reaction window,
	## then pursues player at 4.1 m/s! Swing net during alert/chase to catch the 2,500-Bell Wasp!
	_spawn_seq += 1
	var uid := "wasp_%d" % _spawn_seq
	var dir_to_p := Vector2(player_world_pos.x - nest_world_pos.x, player_world_pos.z - nest_world_pos.z)
	if dir_to_p.length_squared() < 0.01:
		dir_to_p = Vector2(0.0, 1.0)
	else:
		dir_to_p = dir_to_p.normalized()
	var start_pos := nest_world_pos + Vector3(dir_to_p.x * 0.55, 1.25, dir_to_p.y * 0.55)
	var rec := {
		"uid": uid,
		"bug_id": "bug_wasp",
		"habitat": "flying",
		"cell": IsleTileMapScript.world_to_cell(start_pos.x, start_pos.z),
		"world_pos": start_pos,
		"flight_center": start_pos,
		"phase": 0.0,
		"ai_state": "wasp_alert",
		"state_timer": 1.35, # Generous ACNH shock/net-ready reaction window!
		"chase_ttl": 6.5,
		"threat_cooldown": 0.0,
		"skittish": 2,
		"is_swarm": true,
	}
	active_bugs[uid] = rec
	return rec


func has_active_wasp_swarm() -> bool:
	for bv in active_bugs.values():
		if bool((bv as Dictionary).get("is_swarm", false)):
			return true
	return false


func clear_hostile_pursuits() -> void:
	var drop: Array[String] = []
	for uid in active_bugs.keys():
		var rec := active_bugs[uid] as Dictionary
		if bool(rec.get("is_swarm", false)) or String(rec.get("ai_state", "idle")) in ["chasing", "wasp_alert", "wasp_chasing"]:
			drop.append(String(uid))
	for d in drop:
		active_bugs.erase(d)


static func _bug_ground_step_clear(tile_map: IsleTileMapScript, pos: Vector3, base_cell: Vector2i, host_hab: String, host_pid: String = "") -> bool:
	if tile_map == null:
		return true
	var c := IsleTileMapScript.world_to_cell(pos.x, pos.z)
	if not tile_map.in_bounds(c.x, c.y):
		return false
	if tile_map.is_water_cell(c.x, c.y):
		return false
	if tile_map.in_bounds(base_cell.x, base_cell.y) and tile_map.get_height(c.x, c.y) != tile_map.get_height(base_cell.x, base_cell.y):
		return false
	if tile_map.get_ground(c.x, c.y) == IsleTileMapScript.Ground.AIRPORT_DOCK:
		return false
	var eff_pid := host_pid
	if eff_pid.is_empty() and host_hab in ["flowers", "stumps", "rocks"]:
		eff_pid = String(tile_map.get_any_placement_at(base_cell.x, base_cell.y).get("id", ""))
	if host_hab in ["flowers", "stumps", "rocks"] and c == base_cell:
		return not tile_map.is_creature_obstacle_world(pos, 0.22, eff_pid)
	if not tile_map.get_walkable_land(c.x, c.y):
		return false
	return not tile_map.is_creature_obstacle_world(pos, 0.28, eff_pid)


func tick_bugs(
	time_sec: float,
	delta: float = 0.0,
	player_world_pos: Vector3 = Vector3.INF,
	player_moving: bool = false,
	player_running: bool = false,
	player_holding_net: bool = false,
	player_sneaking: bool = false,
	tile_map: IsleTileMapScript = null
) -> Dictionary:
	var events: Array[Dictionary] = []
	var pollinated_cells: Array[Vector2i] = []
	var remove_uids: Array[String] = []
	var has_live_player := (delta > 0.0 and player_world_pos.is_finite())

	# Advance visual-only fleeing bugs (smooth upward flight, rapid dragonfly dart, frantic cricket hops, or snail retract!)
	if delta > 0.0 and not fleeing_bugs.is_empty():
		var keep_flee: Array[Dictionary] = []
		for fb in fleeing_bugs:
			var ttl_f := float(fb.get("ttl", 0.0)) - delta
			if ttl_f <= 0.0:
				continue
			fb["ttl"] = ttl_f
			var fwp: Vector3 = fb.get("world_pos", Vector3.ZERO) as Vector3
			var vxz: Vector2 = fb.get("vel_xz", Vector2.ZERO) as Vector2
			var fmode := String(fb.get("flee_mode", "fly_up"))
			var elapsed := float(fb.get("max_ttl", 1.35)) - ttl_f
			if fmode == "fly_up" or fmode == "dart_away":
				fwp.x += vxz.x * delta
				fwp.z += vxz.y * delta
				fwp.y += float(fb.get("vel_y", 2.4)) * delta + sin(elapsed * 22.0) * 0.03
				if tile_map != null:
					fwp = tile_map.resolve_creature_world_pos(fwp, 0.30, true, false)
			elif fmode == "hop_away":
				var f_hpid := String(fb.get("host_pid", ""))
				var f_bcell: Vector2i = fb.get("base_cell", IsleTileMapScript.world_to_cell(fwp.x, fwp.z)) as Vector2i
				var f_hab := String(fb.get("habitat", "ground"))
				var cand_fh := Vector3(fwp.x + vxz.x * delta, float(fb.get("base_y", fwp.y)), fwp.z + vxz.y * delta)
				if tile_map != null and not _bug_ground_step_clear(tile_map, cand_fh, f_bcell, f_hab, f_hpid):
					var perp_fh := Vector2(-vxz.y, vxz.x)
					cand_fh = Vector3(fwp.x + perp_fh.x * delta, float(fb.get("base_y", fwp.y)), fwp.z + perp_fh.y * delta)
					if _bug_ground_step_clear(tile_map, cand_fh, f_bcell, f_hab, f_hpid):
						vxz = perp_fh
						fb["vel_xz"] = vxz
					else:
						cand_fh.x = fwp.x
						cand_fh.z = fwp.z
				var hop_u := fposmod(elapsed * 3.1, 1.0)
				fwp = Vector3(cand_fh.x, float(fb.get("base_y", fwp.y)) + sin(hop_u * PI) * 0.62, cand_fh.z)
			elif fmode == "scurry_away":
				var f_hpid_s := String(fb.get("host_pid", ""))
				var f_bcell_s: Vector2i = fb.get("base_cell", IsleTileMapScript.world_to_cell(fwp.x, fwp.z)) as Vector2i
				var f_hab_s := String(fb.get("habitat", "ground"))
				var cand_fs := Vector3(fwp.x + vxz.x * delta, fwp.y, fwp.z + vxz.y * delta)
				if tile_map != null and not _bug_ground_step_clear(tile_map, cand_fs, f_bcell_s, f_hab_s, f_hpid_s):
					var perp_fs := Vector2(-vxz.y, vxz.x)
					cand_fs = Vector3(fwp.x + perp_fs.x * delta, fwp.y, fwp.z + perp_fs.y * delta)
					if _bug_ground_step_clear(tile_map, cand_fs, f_bcell_s, f_hab_s, f_hpid_s):
						vxz = perp_fs
						fb["vel_xz"] = vxz
					else:
						cand_fs = fwp
				fwp = cand_fs
			fb["world_pos"] = fwp
			keep_flee.append(fb)
		fleeing_bugs = keep_flee

	for uid in active_bugs.keys():
		var rec := active_bugs[uid] as Dictionary
		var hab := String(rec.get("habitat", "flying"))
		var eth := String(rec.get("ethology", ""))
		if eth.is_empty():
			eth = "tarantula" if String(rec.get("bug_id", "")) == "bug_tarantula" else ("butterfly_flutter" if hab in ["flying", "water_surface"] else "crawler_slow")
			rec["ethology"] = eth
		var fc: Vector3 = rec["flight_center"] as Vector3
		var wp: Vector3 = rec["world_pos"] as Vector3
		var ph := float(rec.get("phase", 0.0))
		var ai := String(rec.get("ai_state", "idle"))
		var bid := String(rec.get("bug_id", ""))
		var sk := int(rec.get("skittish", 0))

		# 1. Active Wasp Swarm State Machine
		if bool(rec.get("is_swarm", false)):
			if not has_live_player:
				continue
			if ai == "wasp_alert":
				var st := float(rec.get("state_timer", 1.0)) - delta
				rec["state_timer"] = st
				rec["world_pos"] = fc + Vector3(sin(time_sec * 26.0) * 0.22, cos(time_sec * 22.0) * 0.14, cos(time_sec * 28.0) * 0.22)
				if st <= 0.0:
					rec["ai_state"] = "wasp_chasing"
					events.append({"kind": "wasp_chase_start", "uid": uid})
			elif ai == "wasp_chasing":
				var ttl := float(rec.get("chase_ttl", 5.0)) - delta
				rec["chase_ttl"] = ttl
				var to_p := Vector2(player_world_pos.x - wp.x, player_world_pos.z - wp.z)
				var dist := to_p.length()
				if dist <= 0.85:
					remove_uids.append(String(uid))
					var did_faint := player_stung
					player_stung = not did_faint # 1st sting -> swollen eye; 2nd sting while swollen -> faint home & reset!
					events.append({"kind": "wasp_sting", "uid": uid, "faint": did_faint})
					continue
				if ttl <= 0.0:
					remove_uids.append(String(uid))
					events.append({"kind": "wasp_dispersed", "uid": uid})
					continue
				var step := minf(dist, 4.05 * delta)
				var d2 := to_p.normalized()
				wp.x += d2.x * step
				wp.z += d2.y * step
				wp.y = player_world_pos.y + 1.25 + sin(time_sec * 24.0) * 0.14
				if tile_map != null:
					wp = tile_map.resolve_creature_world_pos(wp, 0.30, true, false)
				rec["world_pos"] = wp
				rec["cell"] = IsleTileMapScript.world_to_cell(wp.x, wp.z)
			active_bugs[uid] = rec
			continue

		# 2. Tarantula Red-Light-Green-Light Aggro State Machine (enforces cliff height parity!)
		if bid == "bug_tarantula" and has_live_player:
			var to_p := Vector2(player_world_pos.x - wp.x, player_world_pos.z - wp.z)
			var dist := to_p.length()
			var same_tier := absf(wp.y - player_world_pos.y) <= 0.95
			var tcd := maxf(0.0, float(rec.get("threat_cooldown", 0.0)) - delta)
			rec["threat_cooldown"] = tcd
			if ai == "idle":
				if same_tier and dist <= 4.4 and player_running:
					rec["ai_state"] = "chasing"
					events.append({"kind": "tarantula_chase", "uid": uid})
				elif same_tier and dist <= 6.8 and tcd <= 0.0 and (player_holding_net or player_moving):
					rec["ai_state"] = "threat"
					rec["state_timer"] = 1.40
					events.append({"kind": "tarantula_threat", "uid": uid})
				else:
					# Authentic start-stop tarantula prowling: short brisk prowls alternating with tense crouches!
					var b_tm := float(rec.get("behavior_timer", 1.5)) - maxf(delta, 0.016)
					if b_tm <= 0.0:
						_eth_seq += 1
						var h1 := _eth_hash(_eth_seq * 37 + int(ph * 100.0))
						var h2 := _eth_hash(_eth_seq * 53 + int(ph * 100.0) + 7)
						if bool(rec.get("is_prowling", false)):
							rec["is_prowling"] = false
							rec["behavior_timer"] = 1.0 + h1 * 1.4
						else:
							var ang_t := h1 * TAU
							var rad_t := 0.55 + h2 * 0.95
							var base_ct: Vector2i = rec.get("cell", IsleTileMapScript.world_to_cell(fc.x, fc.z)) as Vector2i
							var picked_t := false
							for tri_t in range(4):
								var cand_t := fc + Vector3(cos(ang_t + float(tri_t) * 1.57) * rad_t, 0.0, sin(ang_t + float(tri_t) * 1.57) * rad_t)
								if _bug_ground_step_clear(tile_map, cand_t, base_ct, hab):
									rec["wp_target"] = cand_t
									picked_t = true
									break
							if picked_t:
								rec["is_prowling"] = true
								rec["behavior_timer"] = 1.1 + h2 * 0.9
							else:
								rec["is_prowling"] = false
								rec["behavior_timer"] = 1.2
					else:
						rec["behavior_timer"] = b_tm
					if bool(rec.get("is_prowling", false)):
						var tgt_t: Vector3 = rec.get("wp_target", fc) as Vector3
						var d_t := Vector2(tgt_t.x - wp.x, tgt_t.z - wp.z)
						if d_t.length() > 0.06:
							var stp := minf(d_t.length(), 1.05 * maxf(delta, 0.016))
							var dn := d_t.normalized()
							var cand_step_t := Vector3(wp.x + dn.x * stp, fc.y, wp.z + dn.y * stp)
							var base_ct2: Vector2i = rec.get("cell", IsleTileMapScript.world_to_cell(wp.x, wp.z)) as Vector2i
							if _bug_ground_step_clear(tile_map, cand_step_t, base_ct2, hab):
								wp = cand_step_t
							else:
								rec["is_prowling"] = false
								rec["behavior_timer"] = 0.8
						else:
							rec["is_prowling"] = false
					rec["world_pos"] = wp
			elif ai == "threat":
				# Authentic ACNH Red-Light: ANY movement (even sneaking!) provokes a chase — you MUST freeze still!
				rec["world_pos"] = Vector3(wp.x, fc.y + absf(sin(time_sec * 11.0)) * 0.14, wp.z)
				if not same_tier or dist > 8.5:
					rec["ai_state"] = "idle"
					rec["threat_cooldown"] = 1.25
					rec["world_pos"] = Vector3(wp.x, fc.y, wp.z)
					events.append({"kind": "tarantula_calm", "uid": uid})
				elif player_running or (player_moving and dist <= 6.8):
					rec["ai_state"] = "chasing"
					events.append({"kind": "tarantula_chase", "uid": uid})
				elif not player_moving:
					var st := float(rec.get("state_timer", 1.4)) - delta
					rec["state_timer"] = st
					if st <= 0.0:
						rec["ai_state"] = "idle"
						rec["threat_cooldown"] = 1.25
						rec["world_pos"] = Vector3(wp.x, fc.y, wp.z)
						events.append({"kind": "tarantula_calm", "uid": uid})
			elif ai == "chasing":
				if same_tier and dist <= 0.85:
					remove_uids.append(String(uid))
					events.append({"kind": "tarantula_bite", "uid": uid})
					continue
				if dist > 16.5 or not same_tier:
					remove_uids.append(String(uid))
					continue
				var step := minf(dist, 4.35 * delta)
				var d2 := to_p.normalized()
				var nx := wp.x + d2.x * step
				var nz := wp.z + d2.y * step
				if tile_map != null:
					var cur_c := IsleTileMapScript.world_to_cell(wp.x, wp.z)
					var moved_ch := false
					for deg_off in [0.0, 42.0, -42.0, 78.0, -78.0]:
						var sd := d2.rotated(deg_to_rad(float(deg_off)))
						var tx_ch := wp.x + sd.x * step
						var tz_ch := wp.z + sd.y * step
						if _bug_ground_step_clear(tile_map, Vector3(tx_ch, fc.y, tz_ch), cur_c, "ground"):
							nx = tx_ch
							nz = tz_ch
							moved_ch = true
							break
					if not moved_ch:
						remove_uids.append(String(uid))
						continue
				wp.x = nx
				wp.z = nz
				wp.y = fc.y + absf(sin(time_sec * 16.0)) * 0.10
				rec["world_pos"] = wp
				rec["cell"] = IsleTileMapScript.world_to_cell(wp.x, wp.z)
			active_bugs[uid] = rec
			continue

		# 3. Species-Authentic Bug Ethology + 2-Stage Stealth Alert + Smooth Escape Fleeing!
		var dt_eff := maxf(delta, 0.016)
		var bt := float(rec.get("behavior_timer", 2.0)) - dt_eff

		if eth == "butterfly_flutter":
			var ppos: Vector3 = rec.get("perch_pos", Vector3.INF) as Vector3
			var pcell: Vector2i = rec.get("perch_cell", Vector2i(-1, -1)) as Vector2i
			if pcell.x < 0 and ppos.is_finite():
				pcell = IsleTileMapScript.world_to_cell(ppos.x, ppos.z)
				rec["perch_cell"] = pcell
			var is_glider := bid in ["bug_paper_kite", "bug_queen_alexandra"]
			var is_brisk := bid in ["bug_emperor_butterfly", "bug_tiger_butterfly", "bug_sea_breeze_swallowtail"]
			var spd_m := 0.68 if is_glider else (1.24 if is_brisk else 1.0)
			if ai == "perch_flower" and ppos.is_finite():
				wp = wp.lerp(ppos, clampf(dt_eff * 3.8, 0.0, 1.0))
				if tile_map != null:
					wp = tile_map.resolve_creature_world_pos(wp, 0.26, true, false)
				if not bool(rec.get("pollination_emitted", false)) and pcell.x >= 0:
					rec["pollination_emitted"] = true
					if not pollinated_cells.has(pcell):
						pollinated_cells.append(pcell)
					events.append({"kind": "pollinate_flower", "uid": uid, "bug_id": bid, "cell": pcell})
				if bt <= 0.0:
					rec["ai_state"] = "idle"
					rec["pollination_emitted"] = false
					ai = "idle"
					_eth_seq += 1
					rec["behavior_timer"] = 4.8 + _eth_hash(_eth_seq * 29 + int(ph * 50.0)) * 4.5
				else:
					rec["behavior_timer"] = bt
			else:
				# Organic dual-frequency meandering butterfly drift (never a robotic circle!)
				var u_f := time_sec * spd_m + ph
				var rx := 1.45 if is_glider else 1.25
				var rz := 1.15 if is_glider else 1.05
				var alt_off := 0.25 if is_glider else 0.0
				var target_p := fc + Vector3(
					sin(u_f * 0.92) * rx + cos(u_f * 2.15) * 0.32,
					alt_off + sin(u_f * 2.9) * 0.24 + cos(u_f * 1.4) * 0.12,
					cos(u_f * 0.78) * rz + sin(u_f * 1.85) * 0.28
				)
				if tile_map != null:
					target_p = tile_map.resolve_creature_world_pos(target_p, 0.30, true, false)
				wp = wp.lerp(target_p, clampf(dt_eff * (2.6 * spd_m), 0.0, 1.0))
				if tile_map != null:
					wp = tile_map.resolve_creature_world_pos(wp, 0.28, true, false)
				if bt <= 0.0 and ppos.is_finite():
					rec["ai_state"] = "perch_flower"
					rec["pollination_emitted"] = false
					ai = "perch_flower"
					_eth_seq += 1
					rec["behavior_timer"] = 2.4 + _eth_hash(_eth_seq * 41 + int(ph * 50.0)) * 2.0
					if pcell.x >= 0:
						rec["pollination_emitted"] = true
						if not pollinated_cells.has(pcell):
							pollinated_cells.append(pcell)
						events.append({"kind": "pollinate_flower", "uid": uid, "bug_id": bid, "cell": pcell})
				else:
					rec["behavior_timer"] = bt
			rec["world_pos"] = wp

		elif eth == "dragonfly_dart":
			# Authentic ACNH Dragonfly stop-hover-and-dart ethology!
			var is_banded := (bid == "bug_banded_dragonfly")
			if ai == "dart":
				var tgt_d: Vector3 = rec.get("wp_target", fc) as Vector3
				var dv_d := tgt_d - wp
				var dart_spd := 4.8 if is_banded else 3.3
				var dist_d := dv_d.length()
				if dist_d <= 0.12 or bt <= 0.0:
					rec["ai_state"] = "hover"
					ai = "hover"
					_eth_seq += 1
					rec["behavior_timer"] = (0.95 if is_banded else 1.45) + _eth_hash(_eth_seq * 43 + int(ph * 70.0)) * (1.15 if is_banded else 1.65)
				else:
					wp += dv_d.normalized() * minf(dist_d, dart_spd * dt_eff)
					if tile_map != null:
						wp = tile_map.resolve_creature_world_pos(wp, 0.30, true, false)
					rec["behavior_timer"] = bt
			else:
				# Crisp hovering scan with micro-vibration
				ai = "hover"
				rec["ai_state"] = "hover"
				wp.y = fc.y + 0.12 + sin(time_sec * 9.5 + ph) * 0.045
				if tile_map != null:
					wp = tile_map.resolve_creature_world_pos(wp, 0.28, true, false)
				if bt <= 0.0:
					_eth_seq += 1
					var h1 := _eth_hash(_eth_seq * 61 + int(ph * 90.0))
					var h2 := _eth_hash(_eth_seq * 73 + int(ph * 90.0) + 11)
					var ang_d := h1 * TAU
					var rad_d := (1.6 + h2 * 2.2) if is_banded else (1.1 + h2 * 1.5)
					var cand_d := fc + Vector3(cos(ang_d) * rad_d, 0.12 + (h2 - 0.5) * 0.35, sin(ang_d) * rad_d)
					# Banded dragonflies instinctively dart tangentially away if player gets close!
					var base_ang_d := ang_d
					if is_banded and has_live_player and Vector2(cand_d.x - player_world_pos.x, cand_d.z - player_world_pos.z).length() < 2.2:
						base_ang_d = ang_d + PI
						cand_d = fc + Vector3(cos(base_ang_d) * rad_d, 0.12 + (h2 - 0.5) * 0.35, sin(base_ang_d) * rad_d)
					if tile_map != null:
						for tri_d in range(4):
							var try_d := fc + Vector3(cos(base_ang_d + float(tri_d) * 1.57) * rad_d, 0.12 + (h2 - 0.5) * 0.35, sin(base_ang_d + float(tri_d) * 1.57) * rad_d)
							if not tile_map.is_creature_obstacle_world(try_d, 0.36):
								cand_d = try_d
								break
						cand_d = tile_map.resolve_creature_world_pos(cand_d, 0.34, true, false)
					rec["wp_target"] = cand_d
					rec["ai_state"] = "dart"
					ai = "dart"
					rec["behavior_timer"] = 0.85 if is_banded else 0.95
				else:
					rec["behavior_timer"] = bt
			rec["world_pos"] = wp

		elif eth == "bee_forage":
			# Tight figure-8 lemniscate foraging over flowers with periodic perch_flower nectar stops (G9 pollination!)
			var ppos_b: Vector3 = rec.get("perch_pos", Vector3.INF) as Vector3
			var pcell_b: Vector2i = rec.get("perch_cell", Vector2i(-1, -1)) as Vector2i
			if pcell_b.x < 0 and ppos_b.is_finite():
				pcell_b = IsleTileMapScript.world_to_cell(ppos_b.x, ppos_b.z)
				rec["perch_cell"] = pcell_b
			if ai == "perch_flower" and ppos_b.is_finite():
				wp = wp.lerp(ppos_b, clampf(dt_eff * 5.2, 0.0, 1.0))
				if tile_map != null:
					wp = tile_map.resolve_creature_world_pos(wp, 0.26, true, false)
				if not bool(rec.get("pollination_emitted", false)) and pcell_b.x >= 0:
					rec["pollination_emitted"] = true
					if not pollinated_cells.has(pcell_b):
						pollinated_cells.append(pcell_b)
					events.append({"kind": "pollinate_flower", "uid": uid, "bug_id": bid, "cell": pcell_b})
				if bt <= 0.0:
					rec["ai_state"] = "idle"
					rec["pollination_emitted"] = false
					ai = "idle"
					_eth_seq += 1
					rec["behavior_timer"] = 3.2 + _eth_hash(_eth_seq * 31 + int(ph * 50.0)) * 2.8
				else:
					rec["behavior_timer"] = bt
			else:
				var u_b := time_sec * 1.85 + ph
				var dip := pow(maxf(0.0, sin(u_b * 0.42)), 6.0)
				var target_b := fc + Vector3(
					sin(u_b) * 0.62 * (1.0 - dip * 0.72),
					0.24 - dip * 0.26 + sin(u_b * 3.4) * 0.07,
					sin(u_b * 2.0) * 0.34 * (1.0 - dip * 0.72)
				)
				if tile_map != null:
					target_b = tile_map.resolve_creature_world_pos(target_b, 0.28, true, false)
				wp = wp.lerp(target_b, clampf(dt_eff * 5.2, 0.0, 1.0))
				if tile_map != null:
					wp = tile_map.resolve_creature_world_pos(wp, 0.26, true, false)
				if bt <= 0.0 and ppos_b.is_finite():
					rec["ai_state"] = "perch_flower"
					rec["pollination_emitted"] = false
					ai = "perch_flower"
					_eth_seq += 1
					rec["behavior_timer"] = 1.6 + _eth_hash(_eth_seq * 37 + int(ph * 50.0)) * 1.4
					if pcell_b.x >= 0:
						rec["pollination_emitted"] = true
						if not pollinated_cells.has(pcell_b):
							pollinated_cells.append(pcell_b)
						events.append({"kind": "pollinate_flower", "uid": uid, "bug_id": bid, "cell": pcell_b})
				else:
					rec["behavior_timer"] = bt
			rec["world_pos"] = wp

		elif eth == "firefly_drift":
			# Dreamy, slow low-water lantern drift
			var u_ff := time_sec * 0.52 + ph
			wp = fc + Vector3(
				sin(u_ff) * 1.10 + cos(u_ff * 1.7) * 0.25,
				-0.18 + sin(u_ff * 2.1) * 0.18,
				cos(u_ff * 0.85) * 0.95
			)
			if tile_map != null:
				wp = tile_map.resolve_creature_world_pos(wp, 0.32, true, false)
			rec["world_pos"] = wp

		elif eth == "cricket_hop":
			# Authentic ground cricket: stationary chirping interspersed with snappy parabolic micro-hops!
			if ai == "hop":
				var ht := float(rec.get("hop_t", 0.0)) + dt_eff
				var hdur := maxf(0.18, float(rec.get("hop_dur", 0.36)))
				var u_h := clampf(ht / hdur, 0.0, 1.0)
				var hs: Vector3 = rec.get("hop_start", fc) as Vector3
				var he: Vector3 = rec.get("wp_target", fc) as Vector3
				wp = hs.lerp(he, u_h)
				wp.y = fc.y + sin(u_h * PI) * 0.34
				rec["hop_t"] = ht
				if u_h >= 1.0:
					wp.y = fc.y
					rec["ai_state"] = "idle"
					ai = "idle"
					_eth_seq += 1
					rec["behavior_timer"] = 2.2 + _eth_hash(_eth_seq * 47 + int(ph * 60.0)) * 2.6
			else:
				if bt <= 0.0:
					_eth_seq += 1
					var h1 := _eth_hash(_eth_seq * 59 + int(ph * 60.0))
					var h2 := _eth_hash(_eth_seq * 67 + int(ph * 60.0) + 5)
					var ang_h := h1 * TAU
					var rad_h := 0.35 + h2 * 0.65
					var base_ch: Vector2i = rec.get("cell", IsleTileMapScript.world_to_cell(fc.x, fc.z)) as Vector2i
					var hpid_h := String(rec.get("host_pid", ""))
					var picked_h := false
					for tri_h in range(6):
						var cand_h := fc + Vector3(cos(ang_h + float(tri_h) * 1.047) * rad_h, 0.0, sin(ang_h + float(tri_h) * 1.047) * rad_h)
						var mid_h := (wp + cand_h) * 0.5
						if _bug_ground_step_clear(tile_map, cand_h, base_ch, hab, hpid_h) and _bug_ground_step_clear(tile_map, mid_h, base_ch, hab, hpid_h):
							rec["hop_start"] = wp
							rec["wp_target"] = cand_h
							rec["hop_t"] = 0.0
							rec["hop_dur"] = 0.34 + h2 * 0.10
							rec["ai_state"] = "hop"
							ai = "hop"
							picked_h = true
							break
					if not picked_h:
						rec["behavior_timer"] = 2.0
				else:
					rec["behavior_timer"] = bt
			rec["world_pos"] = wp

		elif eth == "crawler_slow" or eth == "mantis_ambush":
			# Snails, pill bugs, ladybugs & mantises alternate natural rests with gentle bounded crawls/stalks!
			var max_rad := 0.24 if eth == "mantis_ambush" else (0.36 if bid == "bug_snail" else 0.52)
			var cr_spd := 0.16 if bid == "bug_snail" else (0.22 if eth == "mantis_ambush" else (0.34 if bid == "bug_pill_bug" else 0.42))
			if ai == "crawl":
				var tgt_c: Vector3 = rec.get("wp_target", fc) as Vector3
				var dv_c := Vector2(tgt_c.x - wp.x, tgt_c.z - wp.z)
				if dv_c.length() <= 0.03 or bt <= 0.0:
					rec["ai_state"] = "idle"
					ai = "idle"
					_eth_seq += 1
					rec["behavior_timer"] = (3.8 if eth == "mantis_ambush" else 2.2) + _eth_hash(_eth_seq * 71 + int(ph * 40.0)) * 2.6
				else:
					var step_c := minf(dv_c.length(), cr_spd * dt_eff)
					var dn_c := dv_c.normalized()
					var cand_step_c := Vector3(wp.x + dn_c.x * step_c, wp.y, wp.z + dn_c.y * step_c)
					var base_cc: Vector2i = rec.get("cell", IsleTileMapScript.world_to_cell(fc.x, fc.z)) as Vector2i
					var hpid_c := String(rec.get("host_pid", ""))
					if _bug_ground_step_clear(tile_map, cand_step_c, base_cc, hab, hpid_c):
						wp.x = cand_step_c.x
						wp.z = cand_step_c.z
						rec["behavior_timer"] = bt
					else:
						rec["ai_state"] = "idle"
						ai = "idle"
						rec["behavior_timer"] = 1.6
			else:
				if bt <= 0.0:
					_eth_seq += 1
					var h1 := _eth_hash(_eth_seq * 79 + int(ph * 40.0))
					var h2 := _eth_hash(_eth_seq * 83 + int(ph * 40.0) + 9)
					var ang_c := h1 * TAU
					var rad_c := max_rad * (0.35 + h2 * 0.65)
					var base_cc2: Vector2i = rec.get("cell", IsleTileMapScript.world_to_cell(fc.x, fc.z)) as Vector2i
					var hpid_c2 := String(rec.get("host_pid", ""))
					var picked_c := false
					for tri_c in range(6):
						var cand_c := fc + Vector3(cos(ang_c + float(tri_c) * 1.047) * rad_c, 0.0, sin(ang_c + float(tri_c) * 1.047) * rad_c)
						if _bug_ground_step_clear(tile_map, cand_c, base_cc2, hab, hpid_c2):
							rec["wp_target"] = cand_c
							rec["ai_state"] = "crawl"
							ai = "crawl"
							rec["behavior_timer"] = 2.0 + h2 * 1.8
							picked_c = true
							break
					if not picked_c:
						rec["behavior_timer"] = 2.2
				else:
					rec["behavior_timer"] = bt
			rec["world_pos"] = wp

		elif eth == "tree_perch":
			# Beetles/cicadas/atlas moths cling patiently to bark/stumps with tiny occasional vertical shifts;
			# freeze in tense "alert" pose when player walks nearby!
			if ai != "alert":
				wp = fc + Vector3(sin(time_sec * 0.35 + ph) * 0.04, sin(time_sec * 0.28 + ph) * 0.06, 0.0)
				rec["world_pos"] = wp

		if has_live_player and absf(wp.y - player_world_pos.y) <= 1.75:
			var dist_p := Vector2(wp.x - player_world_pos.x, wp.z - player_world_pos.z).length()
			var spooked := false
			if sk == 1:
				if player_running and dist_p <= 5.2:
					spooked = true
				elif player_moving and not player_sneaking and dist_p <= 2.25:
					spooked = true
				elif eth == "tree_perch":
					# 2-stage ACNH stealth warning: rare tree beetles freeze & tense up in outer caution zone!
					var warn_now := (player_running and dist_p <= 6.8) or (player_moving and not player_sneaking and dist_p <= 4.1)
					rec["ai_state"] = "alert" if warn_now else "idle"
			else:
				if player_running and dist_p <= 3.1:
					spooked = true
			if spooked:
				_push_fleeing_bug(rec, player_world_pos)
				remove_uids.append(String(uid))
				events.append({"kind": "bug_scared", "uid": uid, "bug_id": bid})
				continue
		active_bugs[uid] = rec

	for ru in remove_uids:
		active_bugs.erase(ru)
	return {"events": events, "pollinated_cells": pollinated_cells}


func get_perched_pollination_cells() -> Array[Vector2i]:
	## Returns candidate flower cells where a live butterfly or bee is currently in `perch_flower`.
	var out: Array[Vector2i] = []
	for bv in active_bugs.values():
		var rec := bv as Dictionary
		if String(rec.get("ai_state", "")) != "perch_flower":
			continue
		var eth := String(rec.get("ethology", ""))
		if eth != "butterfly_flutter" and eth != "bee_forage":
			continue
		var pcell: Vector2i = rec.get("perch_cell", Vector2i(-1, -1)) as Vector2i
		if pcell.x < 0:
			var ppos: Vector3 = rec.get("perch_pos", Vector3.INF) as Vector3
			if ppos.is_finite():
				pcell = IsleTileMapScript.world_to_cell(ppos.x, ppos.z)
		if pcell.x >= 0 and not out.has(pcell):
			out.append(pcell)
	return out


func use_medicine(slot_idx: int, pockets: IslePocketsScript) -> Dictionary:
	if pockets == null:
		return {"ok": false, "reason": "missing_pockets"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty() or String(sd.get("id", "")) != "medicine":
		return {"ok": false, "reason": "not_medicine"}
	if not player_stung:
		return {"ok": false, "reason": "not_stung"}
	pockets.remove_slot(slot_idx, 1)
	player_stung = false
	return {"ok": true, "cured": true}


func swing_net(
	player_world_pos: Vector3,
	facing_xz: Vector2,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	critterpedia: IsleCritterpediaScript,
	nook_miles: IsleNookMilesScript,
	date_str: String,
	world_seed: int,
	skip_pocket_add: bool = false
) -> Dictionary:
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "net":
		return {"ok": false, "reason": "need_net"}

	var best_uid := ""
	var best_score := 999.0
	var fdir := facing_xz.normalized() if facing_xz.length() > 0.05 else Vector2(0.0, 1.0)
	for uid in active_bugs.keys():
		var rec := active_bugs[uid] as Dictionary
		var wp: Vector3 = rec["world_pos"] as Vector3
		var dy_net := wp.y - player_world_pos.y
		var max_dy := 1.0 if String(rec.get("habitat", "")) in ["ground", "flowers", "stumps", "rocks"] else 1.75
		if dy_net < -0.75 or absf(dy_net) > max_dy:
			continue
		var dv := Vector2(wp.x - player_world_pos.x, wp.z - player_world_pos.z)
		var d := dv.length()
		var max_reach := 3.35 if bool(rec.get("is_swarm", false)) else 2.95
		if d > max_reach:
			continue
		if not bool(rec.get("is_swarm", false)) and d > 0.75 and dv.normalized().dot(fdir) < -0.25:
			continue
		# Prioritize buzzing wasp swarms first so rapid defense net swing reliably bags the Wasp!
		var score := d - (2.0 if bool(rec.get("is_swarm", false)) else 0.0)
		if score < best_score:
			best_score = score
			best_uid = String(uid)

	if best_uid.is_empty():
		# Whiffed net swing: provokes nearby same-tier tarantula, scares ordinary same-tier bugs within 3.6m!
		var scared: Array[String] = []
		var provoked_tarantula := false
		for uid in active_bugs.keys():
			var rec := active_bugs[uid] as Dictionary
			if bool(rec.get("is_swarm", false)):
				continue
			var wp: Vector3 = rec["world_pos"] as Vector3
			if absf(wp.y - player_world_pos.y) > 1.75:
				continue
			if Vector2(wp.x - player_world_pos.x, wp.z - player_world_pos.z).length() < 3.6:
				if String(rec.get("bug_id", "")) == "bug_tarantula":
					if absf(wp.y - player_world_pos.y) <= 0.95:
						rec["ai_state"] = "chasing"
						active_bugs[uid] = rec
						provoked_tarantula = true
				else:
					_push_fleeing_bug(rec, player_world_pos)
					scared.append(String(uid))
		for su in scared:
			active_bugs.erase(su)
		return {"ok": false, "reason": "missed", "scared_count": scared.size(), "provoked_tarantula": provoked_tarantula}

	var caught: Dictionary = active_bugs[best_uid] as Dictionary
	var catch_pos: Vector3 = caught.get("world_pos", player_world_pos) as Vector3
	var was_swarm := bool(caught.get("is_swarm", false))
	active_bugs.erase(best_uid)
	var bid := String(caught.get("bug_id", "bug_common_butterfly"))
	var bdef := db.get_bug(bid)
	_catch_seq += 1
	var rng := IsleRngScript.for_stream(world_seed, "bug_catch_%s_%s" % [bid, best_uid], _catch_seq * 17 + 3)
	var cm_val := snappedf(rng.randf_range(3.5, 14.5), 0.1)
	var vr := rng.randf()
	var variant := "classic"
	if vr > 0.93:
		variant = "midnight_gleam"
	elif vr > 0.84:
		variant = "sakura_tint"
	elif vr > 0.72:
		variant = "amber_sheen"

	var bug_meta := {"cm": cm_val}
	var kept := false
	if not skip_pocket_add and pockets.can_add(bid, 1, variant, bug_meta):
		pockets.add_item(bid, 1, -1, variant, bug_meta)
		kept = true
	var log_res := critterpedia.record_catch(bid, "bug", cm_val, date_str, variant, nook_miles) if critterpedia != null else {}
	var dur := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
	var bname := String(bdef.get("name", bid))
	var quip := String(BUG_QUIPS_ZH.get(bid, "抓到了 %s！真是一网稳准狠！" % bname))
	return {
		"ok": true,
		"bug_id": bid,
		"name": bname,
		"cm": cm_val,
		"variant": variant,
		"bug_meta": bug_meta,
		"sell_price": db.get_sell_price(bid) if db != null else int(bdef.get("price", 160)),
		"catch_quip": quip,
		"catch_pos": catch_pos,
		"was_wasp_swarm": was_swarm,
		"kept_in_pocket": kept,
		"full_pocket": not kept,
		"is_new": bool(log_res.get("is_new", false)),
		"is_record": bool(log_res.get("is_record", false)),
		"tool_broke": bool(dur.get("broke", false)),
	}


static func _build_nearby_habitat_buckets(anchor_cell: Vector2i, tile_map: IsleTileMapScript) -> Dictionary:
	var buckets := {
		"flowers": [] as Array[Vector2i],
		"trees": [] as Array[Vector2i],
		"stumps": [] as Array[Vector2i],
		"rocks": [] as Array[Vector2i],
	}
	if tile_map == null:
		return buckets
	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var p := pv as Dictionary
		var pk := String(p.get("kind", ""))
		var bkey := ""
		if pk == "flower":
			bkey = "flowers"
		elif pk == "stump":
			bkey = "stumps"
		elif pk == "rock":
			bkey = "rocks"
		elif pk in ["tree", "fruit_tree", "hardwood_tree", "cedar_tree", "palm_tree"]:
			bkey = "trees"
		else:
			continue
		var cc := Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0)))
		var dx := float(cc.x - anchor_cell.x)
		var dz := float(cc.y - anchor_cell.y)
		var d2 := dx * dx + dz * dz
		if d2 >= 9.0 and d2 <= 256.0:
			(buckets[bkey] as Array[Vector2i]).append(cc)
	return buckets


func _find_habitat_cell(player_cell: Vector2i, hab: String, tile_map: IsleTileMapScript, rng: Variant, mesh_kind: String = "", prebuilt_buckets: Dictionary = {}) -> Vector2i:
	if hab in ["flowers", "trees", "stumps", "rocks"]:
		var candidates: Array[Vector2i] = []
		if prebuilt_buckets.has(hab):
			candidates = (prebuilt_buckets[hab] as Array[Vector2i]).duplicate()
		else:
			for pv in tile_map.placements.values():
				var p := pv as Dictionary
				var pk := String(p.get("kind", ""))
				var ok_k := (hab == "flowers" and pk == "flower") \
					or (hab == "stumps" and pk == "stump") \
					or (hab == "rocks" and pk == "rock") \
					or (hab == "trees" and pk in ["tree", "fruit_tree", "hardwood_tree", "cedar_tree", "palm_tree"])
				if not ok_k:
					continue
				var cc := Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0)))
				var dist := Vector2(float(cc.x - player_cell.x), float(cc.y - player_cell.y)).length()
				if dist >= 3.0 and dist <= 16.0:
					candidates.append(cc)
		# On Lake District, snails & pill bugs can also perch on mossy lakeside rocky shore cells
		if hab == "rocks" and tile_map.is_lake() and candidates.size() < 3:
			for _rs in range(18):
				var rx := clampi(player_cell.x + rng.randi_range(-13, 13), 8, IsleTileMapScript.WIDTH - 9)
				var rz := clampi(player_cell.y + rng.randi_range(-13, 13), 8, IsleTileMapScript.HEIGHT - 9)
				if tile_map.get_ground(rx, rz) == IsleTileMapScript.Ground.ROCK_SHORE and tile_map.get_walkable_land(rx, rz) and tile_map.get_any_placement_at(rx, rz).is_empty():
					if Vector2(float(rx - player_cell.x), float(rz - player_cell.y)).length() >= 3.5:
						if not tile_map.is_creature_obstacle_world(tile_map.cell_center_world(rx, rz) + Vector3(0.0, 0.45, 0.0), 0.30):
							candidates.append(Vector2i(rx, rz))
		if hab == "trees" and not candidates.is_empty():
			var clear_trees: Array[Vector2i] = []
			for tc in candidates:
				var tp_p := tile_map.get_any_placement_at(tc.x, tc.y)
				var tpid := String(tp_p.get("id", ""))
				var bark_p := tile_map.cell_center_world(tc.x, tc.y) + Vector3(0.0, 1.25, 0.45)
				if not tile_map.is_creature_obstacle_world(bark_p, 0.25, tpid):
					clear_trees.append(tc)
			candidates = clear_trees
		if not candidates.is_empty():
			return candidates[rng.randi_range(0, candidates.size() - 1)]
		return Vector2i(-1, -1)

	# Dragonflies prefer hovering along calm lakefront, riverbanks & ponds!
	if hab == "flying" and mesh_kind == "dragonfly":
		for _df in range(22):
			var dx_c := clampi(player_cell.x + rng.randi_range(-14, 14), 8, IsleTileMapScript.WIDTH - 9)
			var dz_c := clampi(player_cell.y + rng.randi_range(-14, 14), 8, IsleTileMapScript.HEIGHT - 9)
			if Vector2(float(dx_c - player_cell.x), float(dz_c - player_cell.y)).length() < 3.5:
				continue
			if not tile_map.get_walkable_land(dx_c, dz_c) or not tile_map.get_any_placement_at(dx_c, dz_c).is_empty():
				continue
			var gd := tile_map.get_ground(dx_c, dz_c)
			if gd in [IsleTileMapScript.Ground.GRASS, IsleTileMapScript.Ground.ROCK_SHORE, IsleTileMapScript.Ground.BEACH]:
				if tile_map.is_creature_obstacle_world(tile_map.cell_center_world(dx_c, dz_c) + Vector3(0.0, 1.05, 0.0), 0.35):
					continue
				for d_w: Vector2i in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 2), Vector2i(2, 0), Vector2i(-2, 0)]:
					var nx: int = dx_c + d_w.x
					var nz: int = dz_c + d_w.y
					if tile_map.in_bounds(nx, nz) and not tile_map.is_water_obstacle_cell(nx, nz):
						var ng := tile_map.get_ground(nx, nz)
						if ng == IsleTileMapScript.Ground.RIVER or ng == IsleTileMapScript.Ground.POND or (tile_map.is_lake() and ng == IsleTileMapScript.Ground.SEA):
							return Vector2i(dx_c, dz_c)

	for _i in range(28):
		var cx := clampi(player_cell.x + rng.randi_range(-13, 13), 8, IsleTileMapScript.WIDTH - 9)
		var cz := clampi(player_cell.y + rng.randi_range(-13, 13), 8, IsleTileMapScript.HEIGHT - 9)
		if Vector2(float(cx - player_cell.x), float(cz - player_cell.y)).length() < 3.0:
			continue
		var g := tile_map.get_ground(cx, cz)
		if hab == "water_surface":
			if tile_map.is_water_obstacle_cell(cx, cz):
				continue
			if g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND:
				return Vector2i(cx, cz)
			if tile_map.is_lake() and g == IsleTileMapScript.Ground.SEA:
				# Lakeside fireflies & water-surface critters hug the calm emerald shoreline!
				for d_sh in [Vector2i(0, -1), Vector2i(0, -2), Vector2i(1, 0), Vector2i(-1, 0)]:
					var sx: int = cx + d_sh.x
					var sz: int = cz + d_sh.y
					if tile_map.in_bounds(sx, sz) and not tile_map.is_water_cell(sx, sz) and tile_map.get_ground(sx, sz) != IsleTileMapScript.Ground.AIRPORT_DOCK:
						return Vector2i(cx, cz)
		else:
			if not tile_map.get_walkable_land(cx, cz) or not tile_map.get_any_placement_at(cx, cz).is_empty():
				continue
			if g == IsleTileMapScript.Ground.GRASS or g == IsleTileMapScript.Ground.BEACH or (tile_map.is_lake() and g == IsleTileMapScript.Ground.ROCK_SHORE):
				var chk_y := 1.05 if hab == "flying" else 0.15
				if not tile_map.is_creature_obstacle_world(tile_map.cell_center_world(cx, cz) + Vector3(0.0, chk_y, 0.0), 0.35):
					return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _has_bug_near(cell: Vector2i, min_dist: float) -> bool:
	for bv in active_bugs.values():
		var bc: Vector2i = (bv as Dictionary)["cell"] as Vector2i
		if Vector2(float(bc.x - cell.x), float(bc.y - cell.y)).length() < min_dist:
			return true
	return false
