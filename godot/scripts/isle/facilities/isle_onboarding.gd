extends RefCounted
class_name IsleOnboarding
## New arrivals can explore as soon as the manager hands over supplies.
## Existing camping saves keep their original ceremony and day-two sequence.

const HouseBlueprint = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const VoxelBridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")

const PHASE_CHECKIN := "checkin"
const PHASE_LANDED_DOCK := "landed_dock"
const PHASE_PITCH_TENT := "pitch_tent"
const PHASE_GATHER_CAMPFIRE := "gather_campfire"
const PHASE_NAMING_CEREMONY := "naming_ceremony"
const PHASE_DAY1_SLEEP := "day1_sleep"
const PHASE_ACTIVE := "active"

const DEFAULT_PARTNER_NAME := "搭档"
const DEFAULT_PARTNER_PRESET_ID := "starcat"
const PARTNER_PRESET_SPECS: Array[Dictionary] = [
	{"id": "starcat", "voxel_preset_index": 1},
	{"id": "scholar", "voxel_preset_index": 2},
	{"id": "dragon", "voxel_preset_index": 3},
	{"id": "star_orchid", "voxel_preset_index": 4},
	{"id": "night_wolf", "voxel_preset_index": 5},
	{"id": "whale_maid", "voxel_preset_index": 6},
	{"id": "silver_rose", "voxel_preset_index": 7},
]
const PARTNER_PRESET_IDS: Array[String] = [
	"starcat",
	"scholar",
	"dragon",
	"star_orchid",
	"night_wolf",
	"whale_maid",
	"silver_rose",
]

const REQUIRED_BRANCHES: int = 10
const REQUIRED_FRUITS: int = 6
const RELOCATION_FEE_BELLS: int = 49800
const RELOCATION_FEE_MILES: int = 5000

# Variant 1 (Coastal Pulse): Zero-Popup Invisible Tutorial Affordance Specs (gaze/sound/pulse -> auto-retire on mastery)
const AFFORDANCE_SPECS: Dictionary = {
	"move_explore": {
		"mastery_threshold": 2,
		"gaze_offset": Vector3(0.0, 0.35, 2.4),
		"sound_cue_id": "step_grass",
		"sound_priority": 2,
		"pulse_freq_hz": 1.15,
		"context_tag": "explore",
	},
	"tool_cycle": {
		"mastery_threshold": 2,
		"gaze_offset": Vector3(0.45, 0.85, 0.35),
		"sound_cue_id": "wood_tap",
		"sound_priority": 1,
		"pulse_freq_hz": 1.60,
		"context_tag": "tool",
	},
	"gather_interact": {
		"mastery_threshold": 2,
		"gaze_offset": Vector3(0.0, 0.65, 1.35),
		"sound_cue_id": "tree_rustle",
		"sound_priority": 1,
		"pulse_freq_hz": 1.45,
		"context_tag": "interact",
	},
	"fish_cast": {
		"mastery_threshold": 2,
		"gaze_offset": Vector3(0.0, 0.05, 3.2),
		"sound_cue_id": "water_plop",
		"sound_priority": 1,
		"pulse_freq_hz": 0.95,
		"context_tag": "water",
	},
	"cook_serve": {
		"mastery_threshold": 1,
		"gaze_offset": Vector3(0.0, 0.90, 1.10),
		"sound_cue_id": "cook_chime",
		"sound_priority": 1,
		"pulse_freq_hz": 1.25,
		"context_tag": "kitchen",
	},
	"shelter_door": {
		"mastery_threshold": 1,
		"gaze_offset": Vector3(0.0, 1.15, 1.60),
		"sound_cue_id": "door_step",
		"sound_priority": 1,
		"pulse_freq_hz": 1.05,
		"context_tag": "door",
	},
}

var phase: String = PHASE_CHECKIN
var player_name: String = "麦麦"
var player_preset: String = "clover"
var player_recipe: Dictionary = {}
var partner_preset: String = DEFAULT_PARTNER_PRESET_ID
var birth_month: int = 5
var birth_day: int = 1
var island_name: String = "MaiValley"
var hemisphere: String = "north"
var layout_index: int = 0
var arrival_date: String = "2026-12-17"
var native_fruit: String = "fruit_apple"
var phone_unlocked: bool = false
var unlocked_apps: Array[String] = []
var tent_pending: bool = false
var player_tent_cell: Vector2i = Vector2i(-1, -1)
var villager_tent_cells: Dictionary = {} # npc_id -> Vector2i
var relocation_debt_miles: int = RELOCATION_FEE_MILES
var relocation_debt_bells: int = RELOCATION_FEE_BELLS
var relocation_paid: bool = false
var _invalid_saved_birth_date: bool = false
var _invalid_saved_player_recipe: bool = false
var _import_errors: Array[String] = []
var _skill_mastery_counts: Dictionary = {} # skill_id -> int (runtime/opt-in export; never breaks IsleSave v9)
var _skill_retired: Dictionary = {}        # skill_id -> bool
var _popup_emitted_count: int = 0



static func days_in_birth_month(m: int) -> int:
	if m == 2:
		return 29
	if m in [4, 6, 9, 11]:
		return 30
	return 31


static func get_preset_base_recipe(_preset_id: String = "clover") -> Dictionary:
	## Canonical starter player recipe: 麦麦 voxel base (#ffdbc0 warm peach skin, widened-lash clean face, beret & cardigan).
	## Players sculpt their own custom appearance on top of this default via ValleyCharacterStudio (`player_recipe`).
	var r := VoxelBridge.default_maimai_recipe()
	r["face"] = 2
	r["hair"] = 2
	r["bangs"] = 0
	r["outfit"] = 2
	r["hat"] = 1
	r["clip"] = 0
	if r.get("_voxel_sync") is Dictionary:
		(r["_voxel_sync"] as Dictionary)["outfit"] = "coat_school"
		(r["_voxel_sync"] as Dictionary)["clip"] = ""
	return r


static func get_partner_presets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var src: Array = VoxelBridge.P.PRESETS
	for i in range(PARTNER_PRESET_SPECS.size()):
		var spec: Dictionary = PARTNER_PRESET_SPECS[i]
		var v_idx: int = int(spec["voxel_preset_index"])
		if v_idx < 1 or v_idx >= src.size():
			continue
		var pd: Dictionary = src[v_idx] as Dictionary
		out.append({
			"index": i,
			"id": String(spec["id"]),
			"voxel_preset_index": v_idx,
			"dye": String(pd.get("dye", "8884f0")),
		})
	return out


static func normalize_partner_preset_id(raw_id: String) -> String:
	var clean := raw_id.strip_edges().to_lower()
	if PARTNER_PRESET_IDS.has(clean):
		return clean
	if clean.is_valid_int():
		var idx := int(clean)
		if idx >= 0 and idx < PARTNER_PRESET_IDS.size():
			return PARTNER_PRESET_IDS[idx]
	return DEFAULT_PARTNER_PRESET_ID


static func get_partner_voxel_preset_index(preset_id: String) -> int:
	var norm := normalize_partner_preset_id(preset_id)
	for spec: Dictionary in PARTNER_PRESET_SPECS:
		if String(spec["id"]) == norm:
			return int(spec["voxel_preset_index"])
	return 1


static func get_partner_preset_recipe(preset_id: String = DEFAULT_PARTNER_PRESET_ID) -> Dictionary:
	var v_idx := get_partner_voxel_preset_index(preset_id)
	var book := VoxelBridge.PaintBook.new()
	book.apply_preset(v_idx)
	var rec := VoxelBridge.recipe_from_book(book)
	var clean := Maker.read_recipe(rec)
	return clean if not clean.is_empty() else rec


func get_effective_player_recipe() -> Dictionary:
	if not player_recipe.is_empty():
		var clean_r := Maker.read_recipe(player_recipe)
		if not clean_r.is_empty():
			return Closet.render_recipe(clean_r)
	return get_preset_base_recipe("clover")


func complete_checkin(p_name: String, _p_preset: String, p_hemisphere: String, p_layout: int, p_date: String, p_native_fruit: String, p_birth_month: int = -1, p_birth_day: int = -1, p_recipe: Dictionary = {}, p_partner_preset: String = "", p_wardrobe_access: Dictionary = {}) -> Dictionary:
	var clean_rec := Maker.read_recipe(p_recipe) if not p_recipe.is_empty() else {}
	var eff_access := p_wardrobe_access if not p_wardrobe_access.is_empty() else Closet.starter_access()
	if not clean_rec.is_empty() and not Closet.permits_studio_outfit(clean_rec, eff_access):
		return {"ok": false, "reason": "not_owned"}
	player_name = p_name.strip_edges()
	if player_name.is_empty():
		player_name = "麦麦"
	player_preset = "clover"
	partner_preset = normalize_partner_preset_id(p_partner_preset if not p_partner_preset.strip_edges().is_empty() else partner_preset)
	hemisphere = "south" if p_hemisphere == "south" else "north"
	layout_index = clampi(p_layout, 0, 5)
	arrival_date = p_date
	native_fruit = p_native_fruit if not p_native_fruit.is_empty() else "fruit_apple"
	if p_birth_month >= 1 and p_birth_month <= 12:
		birth_month = p_birth_month
	var max_d := days_in_birth_month(birth_month)
	if p_birth_day >= 1 and p_birth_day <= max_d:
		birth_day = p_birth_day
	else:
		birth_day = clampi(birth_day, 1, max_d)
	player_recipe = clean_rec
	_invalid_saved_birth_date = false
	_invalid_saved_player_recipe = false
	_import_errors.clear()
	phase = PHASE_LANDED_DOCK
	return {"ok": true, "phase": phase}


func accept_arrival_supplies(pockets: IslePocketsScript, include_partner_cabin_kit: bool = false) -> Dictionary:
	if phase != PHASE_LANDED_DOCK:
		return {"ok": false, "reason": "wrong_phase"}
	var supplies: Array = []
	if include_partner_cabin_kit:
		supplies.append({"id": "partner_cabin_kit"})
	supplies.append({"id": "camp_tent_kit"})
	supplies.append({"id": "camp_cot"})
	supplies.append({"id": "camp_lantern"})
	if pockets == null or not pockets.can_replace_items({}, supplies):
		return {"ok": false, "reason": "pocket_full"}
	for item in supplies:
		var added := pockets.add_item(String(item["id"]), 1)
		if not bool(added.get("ok", false)):
			return added
	relocation_paid = true
	relocation_debt_miles = 0
	relocation_debt_bells = 0
	tent_pending = true
	_start_free_play()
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
		if _tent_fits(tile_map, c.x, c.y):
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


static func _has_no_paths_3x3(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	for dz_p in range(3):
		for dx_p in range(3):
			if tile_map.get_path(cx + dx_p, cz + dz_p) != IsleTileMapScript.PathKind.NONE:
				return false
	return true


static func find_starter_site(tile_map: IsleTileMapScript, homes_store: Variant = null) -> Vector2i:
	if tile_map == null:
		return Vector2i(-1, -1)
	# Legacy quick starts prefer the original four unpaved grass sites, then look beyond neighbouring tents.
	var po := tile_map.get_plaza_origin()
	for avoid_paths in [true, false]:
		for off in [Vector2i(-5, 4), Vector2i(8, 4), Vector2i(-5, -3), Vector2i(8, -3)]:
			var cand: Vector2i = po + off
			if tile_map.in_bounds(cand.x, cand.y) and can_pitch_tent_at(tile_map, cand.x, cand.y, homes_store):
				if not avoid_paths or _has_no_paths_3x3(tile_map, cand.x, cand.y):
					return cand
		for r in range(1, maxi(IsleTileMapScript.WIDTH, IsleTileMapScript.HEIGHT)):
			for i in range(-r, r):
				for off in [Vector2i(i, -r), Vector2i(r, i), Vector2i(-i, r), Vector2i(-r, -i)]:
					var cand2: Vector2i = po + off
					if tile_map.in_bounds(cand2.x, cand2.y) and can_pitch_tent_at(tile_map, cand2.x, cand2.y, homes_store):
						if not avoid_paths or _has_no_paths_3x3(tile_map, cand2.x, cand2.y):
							return cand2
	return Vector2i(-1, -1)


static func can_pitch_tent_at(tile_map: IsleTileMapScript, cx: int, cz: int, homes_store: Variant = null) -> bool:
	if not _tent_fits(tile_map, cx, cz):
		return false
	# The player must be able to build the first house in place without clearing a neighbour
	# (and NEVER exclude existing player houses on multi-home islands!).
	return HouseBlueprint.check_outdoor_footprint_site(tile_map, cx, cz, -1, -1, 0, 0, 3, 3, false, {}, "", homes_store).ok


static func _tent_fits(tile_map: IsleTileMapScript, cx: int, cz: int, avoid_paths: bool = false) -> bool:
	if tile_map == null:
		return false
	# 3x3 clear tier-1 grass footprint + 1 clear front row for the tent entrance
	if not tile_map.can_place_footprint(cx, cz, 3, 3, false, false):
		return false
	for vz_t in range(cz, cz + 3):
		for vx_t in range(cx, cx + 3):
			if tile_map.has_any_voxel_block_in_cell(vx_t, vz_t):
				return false
	if tile_map.get_height(cx, cz) != 1:
		return false
	if avoid_paths and not _has_no_paths_3x3(tile_map, cx, cz):
		return false
	# Ensure entrance tile (cx+1, cz+3) is walkable land and entire front apron row has no outdoor furniture/fence
	if not tile_map.get_walkable_land(cx + 1, cz + 3):
		return false
	for dx_f in range(3):
		var fp_f := tile_map.get_any_placement_at(cx + dx_f, cz + 3)
		if not fp_f.is_empty() and bool(fp_f.get("blocking", true)):
			if dx_f <= 1 or String(fp_f.get("kind", "")) in ["furniture", "fence"]:
				return false
	# Keep 2-tile clearance around plaza
	var po := tile_map.get_plaza_origin()
	var p_rect := Rect2i(po.x - 2, po.y - 2, 10, 9)
	var t_rect := Rect2i(cx, cz, 3, 4)
	if p_rect.intersects(t_rect):
		return false
	return true


func pitch_player_tent(tile_map: IsleTileMapScript, pockets: IslePocketsScript, nook_miles: IsleNookMilesScript, cx: int, cz: int) -> Dictionary:
	if not (phase == PHASE_PITCH_TENT or (phase == PHASE_ACTIVE and tent_pending)):
		return {"ok": false, "reason": "wrong_phase"}
	if tile_map == null:
		return {"ok": false, "reason": "no_map"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if tile_map.placements.has("player_tent"):
		return {"ok": false, "reason": "tent_placement_failed"}
	if not can_pitch_tent_at(tile_map, cx, cz):
		return {"ok": false, "reason": "invalid_tent_spot"}
	if tent_pending and pockets == null:
		return {"ok": false, "reason": "missing_tent_kit"}
	if pockets != null:
		if pockets.count_item("camp_tent_kit") < 1:
			return {"ok": false, "reason": "missing_tent_kit"}
		if not tent_pending and not pockets.can_replace_items({"camp_tent_kit": 1}, [{"id": "camp_cot", "qty": 1}, {"id": "camp_lantern", "qty": 1}]):
			return {"ok": false, "reason": "pocket_full_for_gifts"}
	# Add map placement FIRST so a map failure NEVER destroys the unbuyable tent kit!
	if not tile_map.add_placement({
		"id": "player_tent",
		"kind": "player_tent",
		"cx": cx,
		"cz": cz,
		"w": 3,
		"h": 3,
		"blocking": true,
	}):
		return {"ok": false, "reason": "tent_placement_failed"}
	if pockets != null:
		var cr := pockets.consume_items({"camp_tent_kit": 1})
		if not bool(cr.get("ok", false)):
			tile_map.remove_placement("player_tent")
			return cr
		if not tent_pending:
			var g1 := pockets.add_item("camp_cot", 1)
			if not bool(g1.get("ok", false)):
				pockets.add_item("camp_tent_kit", 1)
				tile_map.remove_placement("player_tent")
				return {"ok": false, "reason": "gift_add_failed"}
			var g2 := pockets.add_item("camp_lantern", 1)
			if not bool(g2.get("ok", false)):
				pockets.consume_items({"camp_cot": 1})
				pockets.add_item("camp_tent_kit", 1)
				tile_map.remove_placement("player_tent")
				return {"ok": false, "reason": "gift_add_failed"}
	player_tent_cell = Vector2i(cx, cz)
	if nook_miles != null:
		nook_miles.record_stat("tent_pitched", 1)
	if tent_pending:
		tent_pending = false
	else:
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
		clean = "MaiValley"
	island_name = clean
	if nook_miles != null:
		nook_miles.record_stat("island_named", 1)
	phase = PHASE_DAY1_SLEEP
	return {"ok": true, "phase": phase, "island_name": island_name}


func _start_free_play() -> void:
	phone_unlocked = true
	unlocked_apps = ["camera", "nook_miles", "critterpedia", "diy", "designs", "map", "passport", "neighbors", "rescue"]
	phase = PHASE_ACTIVE


func wake_up_day2(wallet: IsleWalletScript) -> Dictionary:
	if phase != PHASE_DAY1_SLEEP:
		return {"ok": false, "reason": "wrong_phase"}
	_start_free_play()
	if wallet != null and wallet.miles == 0:
		wallet.add_miles(500) # Welcome bonus miles so player immediately sees Island Miles balance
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
		PHASE_LANDED_DOCK: return "领取露营物资"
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
		"player_recipe": player_recipe.duplicate(true),
		"partner_preset": partner_preset,
		"birth_month": birth_month,
		"birth_day": birth_day,
		"island_name": island_name,
		"hemisphere": hemisphere,
		"layout_index": layout_index,
		"arrival_date": arrival_date,
		"native_fruit": native_fruit,
		"phone_unlocked": phone_unlocked,
		"unlocked_apps": unlocked_apps.duplicate(),
		"tent_pending": tent_pending,
		"player_tent_cell": [player_tent_cell.x, player_tent_cell.y],
		"villager_tent_cells": vt,
		"relocation_debt_miles": relocation_debt_miles,
		"relocation_debt_bells": relocation_debt_bells,
		"relocation_paid": relocation_paid,
	}


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_tag: String) -> int:
	if not d.has(key):
		return default_val
	var v: Variant = d[key]
	if v is int:
		return int(v)
	if v is float:
		var fv := float(v)
		if is_nan(fv) or is_inf(fv) or absf(fv) > 9007199254740991.0 or fv != floor(fv):
			_import_errors.append(err_tag)
			return default_val
		return int(fv)
	_import_errors.append(err_tag)
	return default_val


static func _is_strict_int_val(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		var fv := float(v)
		return (not is_nan(fv)) and (not is_inf(fv)) and absf(fv) <= 9007199254740991.0 and fv == floor(fv)
	return false


func from_dict(d: Dictionary) -> void:
	_invalid_saved_birth_date = false
	_invalid_saved_player_recipe = false
	_import_errors.clear()
	phase = String(d.get("phase", PHASE_CHECKIN))
	player_name = String(d.get("player_name", "麦麦"))
	player_preset = "clover"
	partner_preset = normalize_partner_preset_id(String(d.get("partner_preset", DEFAULT_PARTNER_PRESET_ID)))
	if d.has("player_recipe"):
		var pr_v: Variant = d.get("player_recipe")
		if pr_v is Dictionary:
			var pr_d := pr_v as Dictionary
			if pr_d.is_empty():
				player_recipe = {}
			else:
				var clean_r := Maker.read_recipe(pr_d)
				if clean_r.is_empty():
					_invalid_saved_player_recipe = true
					player_recipe = {}
				else:
					player_recipe = clean_r
		else:
			_invalid_saved_player_recipe = true
			player_recipe = {}
	else:
		player_recipe = {}
	var raw_bm: Variant = d.get("birth_month", 5)
	var raw_bd: Variant = d.get("birth_day", 1)
	if not _is_strict_int_val(raw_bm) or not _is_strict_int_val(raw_bd):
		_invalid_saved_birth_date = true
		birth_month = 5
		birth_day = 1
	else:
		var bm_i := int(raw_bm)
		var bd_i := int(raw_bd)
		if bm_i < 1 or bm_i > 12 or bd_i < 1 or bd_i > days_in_birth_month(bm_i):
			_invalid_saved_birth_date = true
		birth_month = clampi(bm_i, 1, 12)
		birth_day = clampi(bd_i, 1, days_in_birth_month(birth_month))
	island_name = String(d.get("island_name", "MaiValley"))
	if d.has("hemisphere"):
		var raw_hemi: Variant = d.get("hemisphere")
		if raw_hemi is String and (raw_hemi as String) in ["north", "south"]:
			hemisphere = raw_hemi as String
		else:
			_import_errors.append("invalid_onboarding_hemisphere")
			hemisphere = "north"
	else:
		hemisphere = "north"
	var raw_layout := _read_strict_int(d, "layout_index", 0, "invalid_onboarding_layout_index")
	if raw_layout < 0 or raw_layout > 5:
		_import_errors.append("invalid_onboarding_layout_index")
	layout_index = clampi(raw_layout, 0, 5)
	arrival_date = String(d.get("arrival_date", "2026-12-17"))
	native_fruit = String(d.get("native_fruit", "fruit_apple"))
	phone_unlocked = bool(d.get("phone_unlocked", false))
	unlocked_apps.clear()
	if d.has("unlocked_apps"):
		var ua_v: Variant = d.get("unlocked_apps")
		if ua_v is Array:
			for a in (ua_v as Array):
				unlocked_apps.append(String(a))
		else:
			_import_errors.append("invalid_unlocked_apps_type")
	tent_pending = bool(d.get("tent_pending", false))
	player_tent_cell = Vector2i(-1, -1)
	if d.has("player_tent_cell"):
		var pt_v: Variant = d.get("player_tent_cell")
		if pt_v is Array and (pt_v as Array).size() >= 2 and _is_strict_int_val((pt_v as Array)[0]) and _is_strict_int_val((pt_v as Array)[1]):
			var pt := pt_v as Array
			player_tent_cell = Vector2i(int(pt[0]), int(pt[1]))
		else:
			_import_errors.append("invalid_player_tent_cell_type")
	villager_tent_cells.clear()
	if d.has("villager_tent_cells"):
		var vt_v: Variant = d.get("villager_tent_cells")
		if vt_v is Dictionary:
			var vt := vt_v as Dictionary
			for k in vt.keys():
				var arr_v: Variant = vt[k]
				if arr_v is Array and (arr_v as Array).size() >= 2 and _is_strict_int_val((arr_v as Array)[0]) and _is_strict_int_val((arr_v as Array)[1]):
					var arr := arr_v as Array
					villager_tent_cells[String(k)] = Vector2i(int(arr[0]), int(arr[1]))
				else:
					_import_errors.append("invalid_villager_tent_cell")
		else:
			_import_errors.append("invalid_villager_tent_cells_type")
	var raw_dm := _read_strict_int(d, "relocation_debt_miles", RELOCATION_FEE_MILES, "invalid_relocation_debt_miles")
	if raw_dm < 0:
		_import_errors.append("invalid_relocation_debt_miles")
	relocation_debt_miles = maxi(0, raw_dm)
	var raw_db := _read_strict_int(d, "relocation_debt_bells", RELOCATION_FEE_BELLS, "invalid_relocation_debt_bells")
	if raw_db < 0:
		_import_errors.append("invalid_relocation_debt_bells")
	relocation_debt_bells = maxi(0, raw_db)
	relocation_paid = bool(d.get("relocation_paid", false))


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	for ie in _import_errors:
		errs.append(ie)
	var valid_phases := [PHASE_CHECKIN, PHASE_LANDED_DOCK, PHASE_PITCH_TENT, PHASE_GATHER_CAMPFIRE, PHASE_NAMING_CEREMONY, PHASE_DAY1_SLEEP, PHASE_ACTIVE]
	if not (phase in valid_phases):
		errs.append("invalid_onboarding_phase")
	if not (hemisphere in ["north", "south"]):
		errs.append("invalid_onboarding_hemisphere")
	if not PARTNER_PRESET_IDS.has(partner_preset):
		errs.append("invalid_onboarding_partner_preset")
	if phase != PHASE_CHECKIN and (player_name.strip_edges().is_empty() or island_name.strip_edges().is_empty()):
		errs.append("empty_names_after_checkin")
	if tent_pending:
		if phase != PHASE_ACTIVE or player_tent_cell != Vector2i(-1, -1):
			errs.append("inconsistent_pending_tent")
	elif phase in [PHASE_GATHER_CAMPFIRE, PHASE_NAMING_CEREMONY, PHASE_DAY1_SLEEP, PHASE_ACTIVE]:
		if player_tent_cell.x < 0 or player_tent_cell.y < 0 or player_tent_cell.x > IsleTileMapScript.WIDTH - 3 or player_tent_cell.y > IsleTileMapScript.HEIGHT - 4:
			errs.append("invalid_player_tent_cell_after_pitch")
	if phase == PHASE_ACTIVE and not phone_unlocked:
		errs.append("active_phase_missing_phone_unlock")
	if _invalid_saved_birth_date:
		errs.append("invalid_onboarding_birth_date")
	if _invalid_saved_player_recipe:
		errs.append("invalid_onboarding_player_recipe")
	if not player_recipe.is_empty() and Maker.read_recipe(player_recipe).is_empty():
		errs.append("invalid_onboarding_player_recipe")
	if birth_month < 1 or birth_month > 12:
		errs.append("invalid_onboarding_birth_month")
	if birth_day < 1 or birth_day > days_in_birth_month(clampi(birth_month, 1, 12)):
		errs.append("invalid_onboarding_birth_day")
	return errs


# =============================================================================
# Variant 1 (Coastal Pulse): Zero-Popup Invisible Tutorial & Mastery Retirement
# =============================================================================

func reset_mastery_state() -> void:
	_skill_mastery_counts.clear()
	_skill_retired.clear()
	_popup_emitted_count = 0


func is_skill_mastered(skill_id: String) -> bool:
	return bool(_skill_retired.get(skill_id, false))


func record_skill_action(skill_id: String, count: int = 1) -> Dictionary:
	## Records a genuine player skill execution. Once threshold is reached,
	## the diegetic affordance permanently auto-retires (never nags again!).
	if not AFFORDANCE_SPECS.has(skill_id) or count <= 0:
		return {"ok": false, "reason": "unknown_skill_or_count"}
	var spec: Dictionary = AFFORDANCE_SPECS[skill_id] as Dictionary
	var threshold := int(spec.get("mastery_threshold", 2))
	var prev_c := int(_skill_mastery_counts.get(skill_id, 0))
	var next_c := prev_c + count
	_skill_mastery_counts[skill_id] = next_c
	var was_retired := bool(_skill_retired.get(skill_id, false))
	var now_retired := next_c >= threshold
	if now_retired:
		_skill_retired[skill_id] = true
	return {
		"ok": true,
		"skill_id": skill_id,
		"count": next_c,
		"threshold": threshold,
		"just_retired": (not was_retired) and now_retired,
		"retired": now_retired,
		"popup_text": "",
	}


func get_active_affordance(skill_id: String, context: Dictionary = {}) -> Dictionary:
	## Returns a zero-popup diegetic affordance (gaze offset + spatial sound + gentle pulse).
	## Smoothly fades opacity as the player approaches mastery and retires completely at threshold.
	if not AFFORDANCE_SPECS.has(skill_id):
		return {"active": false, "reason": "unknown_skill", "popup_text": ""}
	if is_skill_mastered(skill_id):
		return {"active": false, "reason": "mastered", "skill_id": skill_id, "pulse_alpha": 0.0, "popup_text": ""}
	var spec: Dictionary = AFFORDANCE_SPECS[skill_id] as Dictionary
	var threshold := maxi(1, int(spec.get("mastery_threshold", 2)))
	var cur := int(_skill_mastery_counts.get(skill_id, 0))
	var progress := clampf(float(cur) / float(threshold), 0.0, 1.0)
	var fade_alpha := clampf(1.0 - progress * 0.55, 0.0, 1.0)
	var player_pos: Vector3 = context.get("player_pos", Vector3.ZERO) as Vector3
	var gaze_off: Vector3 = spec.get("gaze_offset", Vector3.ZERO) as Vector3
	return {
		"active": true,
		"mode": "diegetic",
		"skill_id": skill_id,
		"popup_text": "", # Hard zero-popup invariant
		"gaze_target_pos": context.get("target_pos", player_pos + gaze_off) as Vector3,
		"sound_cue_id": String(spec.get("sound_cue_id", "")),
		"sound_priority": int(spec.get("sound_priority", 1)),
		"pulse_alpha": fade_alpha,
		"pulse_freq_hz": float(spec.get("pulse_freq_hz", 1.2)),
		"mastery_progress": progress,
		"context_tag": String(spec.get("context_tag", "")),
	}


func evaluate_contextual_affordances(context: Dictionary = {}) -> Array[Dictionary]:
	## Returns at most 1 primary active diegetic cue matching the player's current context (zero clutter).
	var out: Array[Dictionary] = []
	var ctx_tag := String(context.get("context_tag", "")).strip_edges().to_lower()
	var order: Array[String] = []
	if not ctx_tag.is_empty():
		for sk in AFFORDANCE_SPECS.keys():
			if String((AFFORDANCE_SPECS[sk] as Dictionary).get("context_tag", "")) == ctx_tag:
				order.append(String(sk))
	if order.is_empty():
		if bool(context.get("near_water", false)):
			order.append("fish_cast")
		if bool(context.get("near_door", false)) or bool(context.get("is_raining", false)):
			order.append("shelter_door")
		if bool(context.get("near_kitchen", false)):
			order.append("cook_serve")
		if bool(context.get("near_interactable", false)):
			order.append("gather_interact")
		order.append("tool_cycle")
		order.append("move_explore")
	for sid in order:
		var aff := get_active_affordance(sid, context)
		if bool(aff.get("active", false)):
			out.append(aff)
			break # Strictly 1 quiet diegetic cue at a time
	return out


func get_zero_popup_objective_signal(pockets: IslePocketsScript, context: Dictionary = {}) -> Dictionary:
	## Diegetic replacement for preachy tutorial text hints.
	var ctx := context.duplicate(true)
	if not ctx.has("context_tag"):
		match phase:
			PHASE_PITCH_TENT:
				ctx["context_tag"] = "explore"
			PHASE_GATHER_CAMPFIRE:
				var prog := get_campfire_gather_progress(pockets)
				ctx["context_tag"] = "door" if bool(prog.get("ready", false)) else "interact"
			PHASE_DAY1_SLEEP:
				ctx["context_tag"] = "door"
	var cands := evaluate_contextual_affordances(ctx)
	if cands.is_empty():
		return {"active": false, "mode": "diegetic", "popup_text": "", "reason": "all_mastered"}
	return cands[0]


func export_mastery_state() -> Dictionary:
	return {
		"counts": _skill_mastery_counts.duplicate(true),
		"retired": _skill_retired.duplicate(true),
	}


func import_mastery_state(d: Dictionary) -> void:
	reset_mastery_state()
	if d.get("counts") is Dictionary:
		for k in (d["counts"] as Dictionary).keys():
			var sk := String(k)
			if AFFORDANCE_SPECS.has(sk):
				_skill_mastery_counts[sk] = maxi(0, int((d["counts"] as Dictionary)[k]))
	if d.get("retired") is Dictionary:
		for k in (d["retired"] as Dictionary).keys():
			var sk := String(k)
			if AFFORDANCE_SPECS.has(sk) and bool((d["retired"] as Dictionary)[k]):
				_skill_retired[sk] = true


func get_tutorial_telemetry() -> Dictionary:
	var total := AFFORDANCE_SPECS.size()
	var mastered: Array[String] = []
	for sk in AFFORDANCE_SPECS.keys():
		if is_skill_mastered(String(sk)):
			mastered.append(String(sk))
	mastered.sort()
	return {
		"total_skills": total,
		"mastered_count": mastered.size(),
		"mastered_skills": mastered,
		"active_affordance_count": total - mastered.size(),
		"retired_ratio": float(mastered.size()) / float(maxi(1, total)),
		"popup_count": _popup_emitted_count,
	}

