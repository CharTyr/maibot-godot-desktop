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
}

var active_bugs: Dictionary = {} # uid -> {uid, bug_id, habitat, cell, world_pos, flight_center, phase, ai_state, state_timer, chase_ttl, skittish, threat_cooldown, is_swarm}
var player_stung: bool = false
var _spawn_seq: int = 0


func reset_runtime() -> void:
	active_bugs.clear()
	player_stung = false


static func _classify_skittish(bug_id: String, bdef: Dictionary) -> int:
	if bug_id == "bug_tarantula":
		return 2 # Aggressive Red-Light-Green-Light!
	var hab := String(bdef.get("habitat", "flying"))
	var price := int(bdef.get("price", 200))
	if price >= 2000 or hab in ["trees", "stumps"]:
		return 1 # Skittish — sneak required to get close!
	return 0


static func get_eligible_bugs(db: IsleContentDBScript, habitat: String, hemisphere: String, month: int, hour: int, is_raining: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null:
		return out
	for b in db.bugs:
		var bd := b as Dictionary
		# Wasps ONLY emerge when shaking a wasp tree, never randomly idle on bark!
		if String(bd.get("id", "")) == "bug_wasp":
			continue
		if not habitat.is_empty() and String(bd.get("habitat", "")) != habitat:
			continue
		if IsleContentDBScript.is_critter_active(bd, hemisphere, month, hour, is_raining):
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
	world_seed: int
) -> void:
	if tile_map == null or db == null:
		return
	var drop_uids: Array[String] = []
	for uid in active_bugs.keys():
		var bd := active_bugs[uid] as Dictionary
		if bool(bd.get("is_swarm", false)) or String(bd.get("ai_state", "idle")) in ["chasing", "wasp_alert", "wasp_chasing"]:
			continue
		var bc: Vector2i = bd["cell"] as Vector2i
		if Vector2(float(bc.x - player_cell.x), float(bc.y - player_cell.y)).length() > 22.0:
			drop_uids.append(String(uid))
	for d in drop_uids:
		active_bugs.erase(d)

	if active_bugs.size() >= MAX_ACTIVE_BUGS:
		return

	var rng := IsleRngScript.for_stream(world_seed, "bug_spawn", _spawn_seq + month * 100 + hour)
	var all_active := get_eligible_bugs(db, "", hemisphere, month, hour, is_raining)
	if all_active.is_empty():
		return

	var added := 0
	var max_add := 2 if active_bugs.is_empty() else 1
	for _a in range(28):
		if active_bugs.size() >= MAX_ACTIVE_BUGS or added >= max_add:
			break
		var pick := all_active[rng.randi_range(0, all_active.size() - 1)]
		var hab := String(pick.get("habitat", "flying"))
		var spot := _find_habitat_cell(player_cell, hab, tile_map, rng)
		if spot.x < 0:
			continue
		if Vector2(float(spot.x - player_cell.x), float(spot.y - player_cell.y)).length() < 4.5:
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
	var rec := {
		"uid": uid,
		"bug_id": bug_id,
		"habitat": hab,
		"cell": cell,
		"world_pos": wp,
		"flight_center": wp,
		"phase": phase,
		"ai_state": "idle", # idle, threat, chasing, wasp_alert, wasp_chasing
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


func tick_bugs(
	time_sec: float,
	delta: float = 0.0,
	player_world_pos: Vector3 = Vector3.INF,
	player_moving: bool = false,
	player_running: bool = false,
	player_holding_net: bool = false,
	player_sneaking: bool = false
) -> Dictionary:
	var events: Array[Dictionary] = []
	var remove_uids: Array[String] = []
	var has_live_player := (delta > 0.0 and player_world_pos.is_finite())

	for uid in active_bugs.keys():
		var rec := active_bugs[uid] as Dictionary
		var hab := String(rec.get("habitat", "flying"))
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
				rec["world_pos"] = wp
				rec["cell"] = IsleTileMapScript.world_to_cell(wp.x, wp.z)
			active_bugs[uid] = rec
			continue

		# 2. Tarantula Red-Light-Green-Light Aggro State Machine!
		if bid == "bug_tarantula" and has_live_player:
			var to_p := Vector2(player_world_pos.x - wp.x, player_world_pos.z - wp.z)
			var dist := to_p.length()
			var tcd := maxf(0.0, float(rec.get("threat_cooldown", 0.0)) - delta)
			rec["threat_cooldown"] = tcd
			if ai == "idle":
				if dist <= 4.4 and player_running:
					rec["ai_state"] = "chasing"
					events.append({"kind": "tarantula_chase", "uid": uid})
				elif dist <= 6.8 and tcd <= 0.0 and (player_holding_net or player_moving):
					rec["ai_state"] = "threat"
					rec["state_timer"] = 1.40
					events.append({"kind": "tarantula_threat", "uid": uid})
				else:
					wp = fc + Vector3(cos(time_sec * 0.85 + ph) * 0.75, 0.0, sin(time_sec * 0.7 + ph) * 0.65)
					rec["world_pos"] = wp
			elif ai == "threat":
				# Authentic ACNH Red-Light: ANY movement (even sneaking!) provokes a chase — you MUST freeze still!
				rec["world_pos"] = Vector3(wp.x, fc.y + absf(sin(time_sec * 11.0)) * 0.14, wp.z)
				if player_running or (player_moving and dist <= 6.8):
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
				if dist <= 0.85:
					remove_uids.append(String(uid))
					events.append({"kind": "tarantula_bite", "uid": uid})
					continue
				if dist > 16.5:
					remove_uids.append(String(uid))
					continue
				var step := minf(dist, 4.35 * delta)
				var d2 := to_p.normalized()
				wp.x += d2.x * step
				wp.z += d2.y * step
				wp.y = fc.y + absf(sin(time_sec * 16.0)) * 0.10
				rec["world_pos"] = wp
				rec["cell"] = IsleTileMapScript.world_to_cell(wp.x, wp.z)
			active_bugs[uid] = rec
			continue

		# 3. Normal & Skittish Bugs: Ambient Flight + Sneak vs Walk vs Run Scare Radii
		if hab == "flying" or hab == "water_surface":
			wp = fc + Vector3(cos(time_sec * 1.2 + ph) * 1.15, sin(time_sec * 3.2 + ph) * 0.22, sin(time_sec * 0.95 + ph) * 0.95)
			rec["world_pos"] = wp
		if has_live_player:
			var dist_p := Vector2(wp.x - player_world_pos.x, wp.z - player_world_pos.z).length()
			var spooked := false
			if sk == 1:
				if player_running and dist_p <= 5.2:
					spooked = true
				elif player_moving and not player_sneaking and dist_p <= 2.25:
					spooked = true
			else:
				if player_running and dist_p <= 3.1:
					spooked = true
			if spooked:
				remove_uids.append(String(uid))
				events.append({"kind": "bug_scared", "uid": uid, "bug_id": bid})
				continue
		active_bugs[uid] = rec

	for ru in remove_uids:
		active_bugs.erase(ru)
	return {"events": events}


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
		# Whiffed net swing: provokes nearby tarantula, scares ordinary bugs within 3.6m!
		var scared: Array[String] = []
		var provoked_tarantula := false
		for uid in active_bugs.keys():
			var rec := active_bugs[uid] as Dictionary
			if bool(rec.get("is_swarm", false)):
				continue
			var wp: Vector3 = rec["world_pos"] as Vector3
			if Vector2(wp.x - player_world_pos.x, wp.z - player_world_pos.z).length() < 3.6:
				if String(rec.get("bug_id", "")) == "bug_tarantula":
					rec["ai_state"] = "chasing"
					active_bugs[uid] = rec
					provoked_tarantula = true
				else:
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
	var rng := IsleRngScript.for_stream(world_seed, "bug_catch_%s" % bid, _spawn_seq * 17 + 3)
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


func _find_habitat_cell(player_cell: Vector2i, hab: String, tile_map: IsleTileMapScript, rng: Variant) -> Vector2i:
	if hab in ["flowers", "trees", "stumps", "rocks"]:
		var candidates: Array[Vector2i] = []
		for pv in tile_map.placements.values():
			var p := pv as Dictionary
			var pk := String(p.get("kind", ""))
			var ok_k := (hab == "flowers" and pk == "flower") \
				or (hab == "stumps" and pk == "stump") \
				or (hab == "rocks" and pk == "rock") \
				or (hab == "trees" and pk in ["tree", "fruit_tree", "hardwood_tree", "cedar_tree"])
			if not ok_k:
				continue
			var cc := Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0)))
			var dist := Vector2(float(cc.x - player_cell.x), float(cc.y - player_cell.y)).length()
			if dist >= 3.0 and dist <= 16.0:
				candidates.append(cc)
		if not candidates.is_empty():
			return candidates[rng.randi_range(0, candidates.size() - 1)]
		return Vector2i(-1, -1)

	for _i in range(20):
		var cx := clampi(player_cell.x + rng.randi_range(-13, 13), 8, IsleTileMapScript.WIDTH - 9)
		var cz := clampi(player_cell.y + rng.randi_range(-13, 13), 8, IsleTileMapScript.HEIGHT - 9)
		if Vector2(float(cx - player_cell.x), float(cz - player_cell.y)).length() < 3.0:
			continue
		var g := tile_map.get_ground(cx, cz)
		if hab == "water_surface":
			if g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND:
				return Vector2i(cx, cz)
			if tile_map.is_lake() and g == IsleTileMapScript.Ground.SEA:
				# Lakeside fireflies & water-surface critters hug the calm emerald shoreline!
				for d_sh in [Vector2i(0, -1), Vector2i(0, -2), Vector2i(1, 0), Vector2i(-1, 0)]:
					if tile_map.in_bounds(cx + d_sh.x, cz + d_sh.y) and not tile_map.is_water_cell(cx + d_sh.x, cz + d_sh.y):
						return Vector2i(cx, cz)
		else:
			if g == IsleTileMapScript.Ground.GRASS or g == IsleTileMapScript.Ground.BEACH or (tile_map.is_lake() and g == IsleTileMapScript.Ground.ROCK_SHORE):
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _has_bug_near(cell: Vector2i, min_dist: float) -> bool:
	for bv in active_bugs.values():
		var bc: Vector2i = (bv as Dictionary)["cell"] as Vector2i
		if Vector2(float(bc.x - cell.x), float(bc.y - cell.y)).length() < min_dist:
			return true
	return false
