extends RefCounted
class_name IsleOnboarding
## Authentic ACNH Day-1 Camping Arrival state machine using 100% original MaiValley characters.
## Phases:
##   checkin -> landed_dock -> pitch_tent -> gather_campfire -> naming_ceremony -> day1_sleep -> active
## Zero waving animations; player chooses 1 of 4 112x96 islands, hemisphere & look, lands on dock,
## pitches their own tent, gathers 10 branches + 6 native fruits, names the island around the campfire,
## sleeps in their tent, and wakes on Day 2 with their NookPhone & relocation bill!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")

const PHASE_CHECKIN := "checkin"
const PHASE_LANDED_DOCK := "landed_dock"
const PHASE_PITCH_TENT := "pitch_tent"
const PHASE_GATHER_CAMPFIRE := "gather_campfire"
const PHASE_NAMING_CEREMONY := "naming_ceremony"
const PHASE_DAY1_SLEEP := "day1_sleep"
const PHASE_ACTIVE := "active"

const REQUIRED_BRANCHES: int = 10
const REQUIRED_FRUITS: int = 6
const RELOCATION_FEE_BELLS: int = 49800
const RELOCATION_FEE_MILES: int = 5000

var phase: String = PHASE_CHECKIN
var player_name: String = "四叶"
var player_preset: String = "clover"
var island_name: String = "晴风岛"
var hemisphere: String = "north"
var layout_index: int = 0
var arrival_date: String = "2026-12-17"
var native_fruit: String = "fruit_apple"
var phone_unlocked: bool = false
var unlocked_apps: Array[String] = []
var player_tent_cell: Vector2i = Vector2i(-1, -1)
var villager_tent_cells: Dictionary = {} # npc_id -> Vector2i
var relocation_debt_miles: int = RELOCATION_FEE_MILES
var relocation_debt_bells: int = RELOCATION_FEE_BELLS
var relocation_paid: bool = false


func complete_checkin(p_name: String, p_preset: String, p_hemisphere: String, p_layout: int, p_date: String, p_native_fruit: String) -> Dictionary:
	player_name = p_name.strip_edges()
	if player_name.is_empty():
		player_name = "四叶"
	player_preset = p_preset if not p_preset.is_empty() else "clover"
	hemisphere = "south" if p_hemisphere == "south" else "north"
	layout_index = clampi(p_layout, 0, 3)
	arrival_date = p_date
	native_fruit = p_native_fruit if not p_native_fruit.is_empty() else "fruit_apple"
	phase = PHASE_LANDED_DOCK
	return {"ok": true, "phase": phase}


func finish_plaza_briefing(pockets: IslePocketsScript, tile_map: IsleTileMapScript) -> Dictionary:
	if phase != PHASE_LANDED_DOCK:
		return {"ok": false, "reason": "wrong_phase"}
	if pockets != null and pockets.count_item("camp_tent_kit") == 0:
		if not pockets.can_add("camp_tent_kit", 1):
			return {"ok": false, "reason": "pocket_full"}
		var add_r := pockets.add_item("camp_tent_kit", 1)
		if not bool(add_r.get("ok", false)):
			return add_r
	# Place the 2 starter villager tents cleanly on grassy plots flanking the plaza!
	if tile_map != null and villager_tent_cells.is_empty():
		_place_starter_villager_tents(tile_map)
	phase = PHASE_PITCH_TENT
	return {"ok": true, "phase": phase}


func _place_starter_villager_tents(tile_map: IsleTileMapScript) -> void:
	var pc := tile_map.get_plaza_origin()
	var candidates := [
		Vector2i(pc.x - 8, pc.y + 1), Vector2i(pc.x - 9, pc.y + 4), Vector2i(pc.x - 7, pc.y - 4),
		Vector2i(pc.x + 11, pc.y + 1), Vector2i(pc.x + 12, pc.y + 4), Vector2i(pc.x + 10, pc.y - 4),
		Vector2i(pc.x - 5, pc.y + 9), Vector2i(pc.x + 8, pc.y + 9),
	]
	var starters := ["starter_uchi", "starter_jock"]
	var placed := 0
	for c in candidates:
		if placed >= starters.size():
			break
		if can_pitch_tent_at(tile_map, c.x, c.y):
			var nid: String = starters[placed]
			tile_map.add_placement({
				"id": "tent_%s" % nid,
				"kind": "villager_tent",
				"npc_id": nid,
				"cx": c.x,
				"cz": c.y,
				"w": 3,
				"h": 3,
				"blocking": true,
			})
			villager_tent_cells[nid] = c
			placed += 1


static func can_pitch_tent_at(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if tile_map == null:
		return false
	# 3x3 clear tier-1 grass footprint + 1 clear front row for the tent entrance
	if not tile_map.can_place_footprint(cx, cz, 3, 3, false, false):
		return false
	if tile_map.get_height(cx, cz) != 1:
		return false
	# Ensure entrance tile (cx+1, cz+3) is walkable land
	if not tile_map.get_walkable_land(cx + 1, cz + 3):
		return false
	# Keep 2-tile clearance around plaza
	var po := tile_map.get_plaza_origin()
	var p_rect := Rect2i(po.x - 2, po.y - 2, 10, 9)
	var t_rect := Rect2i(cx, cz, 3, 4)
	if p_rect.intersects(t_rect):
		return false
	return true


func pitch_player_tent(tile_map: IsleTileMapScript, pockets: IslePocketsScript, nook_miles: IsleNookMilesScript, cx: int, cz: int) -> Dictionary:
	if phase != PHASE_PITCH_TENT:
		return {"ok": false, "reason": "wrong_phase"}
	if not can_pitch_tent_at(tile_map, cx, cz):
		return {"ok": false, "reason": "invalid_tent_spot"}
	if pockets != null:
		if pockets.count_item("camp_tent_kit") < 1:
			return {"ok": false, "reason": "missing_tent_kit"}
		if not pockets.can_replace_items({"camp_tent_kit": 1}, [{"id": "camp_cot", "qty": 1}, {"id": "camp_lantern", "qty": 1}]):
			return {"ok": false, "reason": "pocket_full_for_gifts"}
		var cr := pockets.consume_items({"camp_tent_kit": 1})
		if not bool(cr.get("ok", false)):
			return cr
		var g1 := pockets.add_item("camp_cot", 1)
		var g2 := pockets.add_item("camp_lantern", 1)
		if not bool(g1.get("ok", false)) or not bool(g2.get("ok", false)):
			return {"ok": false, "reason": "gift_add_failed"}
	tile_map.add_placement({
		"id": "player_tent",
		"kind": "player_tent",
		"cx": cx,
		"cz": cz,
		"w": 3,
		"h": 3,
		"blocking": true,
	})
	player_tent_cell = Vector2i(cx, cz)
	if nook_miles != null:
		nook_miles.record_stat("tent_pitched", 1)
	phase = PHASE_GATHER_CAMPFIRE
	return {"ok": true, "phase": phase, "cell": player_tent_cell}


func get_campfire_gather_progress(pockets: IslePocketsScript) -> Dictionary:
	var b := pockets.count_item("tree_branch") if pockets != null else 0
	var f := pockets.count_item(native_fruit) if pockets != null else 0
	return {
		"branches": b,
		"branches_need": REQUIRED_BRANCHES,
		"fruits": f,
		"fruits_need": REQUIRED_FRUITS,
		"ready": b >= REQUIRED_BRANCHES and f >= REQUIRED_FRUITS,
	}


func deliver_campfire_supplies(pockets: IslePocketsScript) -> Dictionary:
	if phase != PHASE_GATHER_CAMPFIRE:
		return {"ok": false, "reason": "wrong_phase"}
	var prog := get_campfire_gather_progress(pockets)
	if not bool(prog.get("ready", false)):
		return {"ok": false, "reason": "insufficient_supplies", "progress": prog}
	var res := pockets.consume_items({"tree_branch": REQUIRED_BRANCHES, native_fruit: REQUIRED_FRUITS})
	if not bool(res.get("ok", false)):
		return res
	phase = PHASE_NAMING_CEREMONY
	return {"ok": true, "phase": phase}


func complete_naming_ceremony(chosen_name: String, nook_miles: IsleNookMilesScript) -> Dictionary:
	if phase != PHASE_NAMING_CEREMONY:
		return {"ok": false, "reason": "wrong_phase"}
	var clean := chosen_name.strip_edges()
	if clean.is_empty():
		clean = "晴风岛"
	island_name = clean
	if nook_miles != null:
		nook_miles.record_stat("island_named", 1)
	phase = PHASE_DAY1_SLEEP
	return {"ok": true, "phase": phase, "island_name": island_name}


func wake_up_day2(wallet: IsleWalletScript) -> Dictionary:
	if phase != PHASE_DAY1_SLEEP:
		return {"ok": false, "reason": "wrong_phase"}
	phone_unlocked = true
	unlocked_apps = ["camera", "nook_miles", "critterpedia", "diy", "designs", "map", "passport", "neighbors", "rescue"]
	if wallet != null and wallet.miles == 0:
		wallet.add_miles(500) # Welcome bonus miles so player immediately sees Nook Miles balance
	phase = PHASE_ACTIVE
	return {
		"ok": true,
		"phase": phase,
		"phone_unlocked": true,
		"relocation_debt_miles": relocation_debt_miles,
		"relocation_debt_bells": relocation_debt_bells,
	}


func unlock_app(app_id: String) -> void:
	if not unlocked_apps.has(app_id):
		unlocked_apps.append(app_id)


func is_app_unlocked(app_id: String) -> bool:
	if not phone_unlocked:
		return false
	if app_id == "neighbors":
		return true
	return unlocked_apps.has(app_id)


func get_current_objective_hint(pockets: IslePocketsScript) -> String:
	match phase:
		PHASE_CHECKIN: return "办理登岛登机手续"
		PHASE_LANDED_DOCK: return "沿栈道前往广场与麦叔会合"
		PHASE_PITCH_TENT: return "挑选草坪空地搭起露营帐篷"
		PHASE_GATHER_CAMPFIRE:
			var p := get_campfire_gather_progress(pockets)
			if bool(p.get("ready", false)):
				return "材料齐备！回广场交给麦叔点起篝火"
			return "收集树枝 %d/%d · 水果 %d/%d" % [int(p["branches"]), REQUIRED_BRANCHES, int(p["fruits"]), REQUIRED_FRUITS]
		PHASE_NAMING_CEREMONY: return "围坐广场篝火，为小岛命名"
		PHASE_DAY1_SLEEP: return "回到露营帐篷休息，迎接崭新清晨"
		_: return ""


func to_dict() -> Dictionary:
	var vt: Dictionary = {}
	for k in villager_tent_cells.keys():
		var v: Vector2i = villager_tent_cells[k] as Vector2i
		vt[String(k)] = [v.x, v.y]
	return {
		"phase": phase,
		"player_name": player_name,
		"player_preset": player_preset,
		"island_name": island_name,
		"hemisphere": hemisphere,
		"layout_index": layout_index,
		"arrival_date": arrival_date,
		"native_fruit": native_fruit,
		"phone_unlocked": phone_unlocked,
		"unlocked_apps": unlocked_apps.duplicate(),
		"player_tent_cell": [player_tent_cell.x, player_tent_cell.y],
		"villager_tent_cells": vt,
		"relocation_debt_miles": relocation_debt_miles,
		"relocation_debt_bells": relocation_debt_bells,
		"relocation_paid": relocation_paid,
	}


func from_dict(d: Dictionary) -> void:
	phase = String(d.get("phase", PHASE_CHECKIN))
	player_name = String(d.get("player_name", "四叶"))
	player_preset = String(d.get("player_preset", "clover"))
	island_name = String(d.get("island_name", "晴风岛"))
	hemisphere = "south" if String(d.get("hemisphere", "north")) == "south" else "north"
	layout_index = clampi(int(d.get("layout_index", 0)), 0, 3)
	arrival_date = String(d.get("arrival_date", "2026-12-17"))
	native_fruit = String(d.get("native_fruit", "fruit_apple"))
	phone_unlocked = bool(d.get("phone_unlocked", false))
	unlocked_apps.clear()
	for a in (d.get("unlocked_apps", []) as Array):
		unlocked_apps.append(String(a))
	var pt := d.get("player_tent_cell", [-1, -1]) as Array
	if pt.size() >= 2:
		player_tent_cell = Vector2i(int(pt[0]), int(pt[1]))
	else:
		player_tent_cell = Vector2i(-1, -1)
	villager_tent_cells.clear()
	var vt := d.get("villager_tent_cells", {}) as Dictionary
	for k in vt.keys():
		var arr := vt[k] as Array
		if arr.size() >= 2:
			villager_tent_cells[String(k)] = Vector2i(int(arr[0]), int(arr[1]))
	relocation_debt_miles = maxi(0, int(d.get("relocation_debt_miles", RELOCATION_FEE_MILES)))
	relocation_debt_bells = maxi(0, int(d.get("relocation_debt_bells", RELOCATION_FEE_BELLS)))
	relocation_paid = bool(d.get("relocation_paid", false))


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	var valid_phases := [PHASE_CHECKIN, PHASE_LANDED_DOCK, PHASE_PITCH_TENT, PHASE_GATHER_CAMPFIRE, PHASE_NAMING_CEREMONY, PHASE_DAY1_SLEEP, PHASE_ACTIVE]
	if not (phase in valid_phases):
		errs.append("invalid_onboarding_phase")
	if not (hemisphere in ["north", "south"]):
		errs.append("invalid_onboarding_hemisphere")
	if phase != PHASE_CHECKIN and (player_name.strip_edges().is_empty() or island_name.strip_edges().is_empty()):
		errs.append("empty_names_after_checkin")
	if phase in [PHASE_GATHER_CAMPFIRE, PHASE_NAMING_CEREMONY, PHASE_DAY1_SLEEP, PHASE_ACTIVE]:
		if player_tent_cell.x < 0 or player_tent_cell.y < 0 or player_tent_cell.x > IsleTileMapScript.WIDTH - 3 or player_tent_cell.y > IsleTileMapScript.HEIGHT - 4:
			errs.append("invalid_player_tent_cell_after_pitch")
	if phase == PHASE_ACTIVE and not phone_unlocked:
		errs.append("active_phase_missing_phone_unlock")
	return errs
