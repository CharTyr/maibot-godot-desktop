extends RefCounted
class_name IsleCafe
## MaiValley ACNH M7 3★ Seaside Cabin Cafe ("潮音咖啡角" · Barista "焙豆" `barista_beidou`).
## - Automatically opens a 4x3 `cafe_cabin` seaside coffee house when island reaches 3★
## - Open 24h; 200 Bells dine-in brew (+1 stamina), strictly monotonic anti-rollback `patron_days`
## - Complete 7-tier patron milestones: 3d takeout (300 Bells, 3 sips), 5d coffee shortbread recipe,
##   10d coffee beans, 15d bone china cup, 20d coffee plant, 30d brass siphon, 51d `gyroid_beidou`
## - Full-pocket rewards NEVER drop (automatically mailed via `mailbox.deliver_letter("焙豆", ...)`)
## - Deterministic resident counter cameos (respects external AI agent leases!).

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const DINE_IN_PRICE: int = 200
const TAKEOUT_PRICE: int = 300
const MAX_TAKEOUT_PER_DAY: int = 3

const MILESTONES: Array[Dictionary] = [
	{"days": 3, "tier_id": "takeout_unlock", "kind": "feature", "feature": "takeout_coffee", "title": "外带现磨咖啡服务解锁"},
	{"days": 5, "tier_id": "shortbread_recipe", "kind": "recipe", "recipe_id": "diy_cook_coffee_shortbread", "title": "潮音焙豆黄油酥饼食谱"},
	{"days": 10, "tier_id": "coffee_beans", "kind": "item", "item_id": "furn_coffee_beans", "title": "烘焙咖啡豆密封罐"},
	{"days": 15, "tier_id": "bone_china_cup", "kind": "item", "item_id": "furn_bone_china_cup", "title": "骨瓷手冲咖啡杯组"},
	{"days": 20, "tier_id": "coffee_plant", "kind": "item", "item_id": "furn_coffee_plant", "title": "阿拉比卡咖啡树盆栽"},
	{"days": 30, "tier_id": "siphon_brewer", "kind": "item", "item_id": "furn_siphon_brewer", "title": "黄铜虹吸咖啡壶"},
	{"days": 51, "tier_id": "beidou_gyroid", "kind": "item", "item_id": "gyroid_beidou", "title": "特制豆香焙陶俑"},
]
const VALID_BREW_IDS: Array[String] = ["cafe_blend_tide", "cafe_oat_latte", "cafe_citrus_brew", "cafe_cane_mocha"]

var bootstrapped: bool = false
var is_open: bool = false
var building_cell: Vector2i = Vector2i(-1, -1)
var opened_day_key: int = -1
var patron_days: int = 0
var total_cups_served: int = 0
var last_coffee_day_key: int = -1
var high_water_coffee_day_key: int = -1
var takeout_unlocked: bool = false
var takeout_day_key: int = -1
var takeout_count_today: int = 0
var claimed_milestones: Array[String] = []
var _import_errors: Array[String] = []


func reset_fresh() -> void:
	bootstrapped = false
	is_open = false
	building_cell = Vector2i(-1, -1)
	opened_day_key = -1
	patron_days = 0
	total_cups_served = 0
	last_coffee_day_key = -1
	high_water_coffee_day_key = -1
	takeout_unlocked = false
	takeout_day_key = -1
	takeout_count_today = 0
	claimed_milestones.clear()
	_import_errors.clear()


func try_open_seaside_cabin(
	tile_map: IsleTileMapScript,
	eligible_level: int,
	cur_dk: int,
	mailbox: IsleMailboxScript = null,
	player_cell: Vector2i = Vector2i(-1, -1),
	occupied_cells: Array[Vector2i] = []
) -> Dictionary:
	bootstrapped = true
	if is_open:
		return {"ok": true, "opened_now": false, "cell": building_cell}
	if eligible_level < 3:
		return {"ok": true, "opened_now": false}
	if tile_map == null or tile_map.write_fence:
		return {"ok": false, "reason": "map_unavailable"}

	var pref_offsets: Array[Vector2i] = [
		Vector2i(-12, 8), Vector2i(14, 8), Vector2i(-14, 2), Vector2i(14, 2),
		Vector2i(-10, 14), Vector2i(12, 14), Vector2i(-16, -4), Vector2i(16, -4),
	]
	var site := IsleBuildingSitesScript.find_site_4x3(tile_map, pref_offsets, player_cell, false, occupied_cells)
	if site.x < 0:
		site = IsleBuildingSitesScript.find_site_4x3(tile_map, pref_offsets, player_cell, true, occupied_cells)
	if site.x < 0:
		return {"ok": false, "reason": "no_4x3_site"}

	# Pre-verify every placement on the 4x3 footprint is strictly wild-clearable BEFORE mutating anything!
	var to_clear_ids: Array[String] = []
	for dz in range(3):
		for dx in range(4):
			var ex_c := tile_map.get_any_placement_at(site.x + dx, site.y + dz)
			if not ex_c.is_empty():
				if not IsleBuildingSitesScript.is_clearable_wild(ex_c):
					return {"ok": false, "reason": "protected_asset_on_site"}
				var epid := String(ex_c.get("id", ""))
				if not epid.is_empty() and not to_clear_ids.has(epid):
					to_clear_ids.append(epid)

	var removed_backup: Array[Dictionary] = []
	for rpid in to_clear_ids:
		var old_p := tile_map.remove_placement(rpid)
		if not old_p.is_empty():
			removed_backup.append(old_p)

	var added := tile_map.add_placement({
		"id": "cafe_cabin",
		"kind": "cafe_cabin",
		"interior_site": "cafe_shop",
		"cx": site.x,
		"cz": site.y,
		"w": 4,
		"h": 3,
		"blocking": true,
	})
	if not added:
		# Strictly restore every removed wild object on placement failure!
		for old_rec in removed_backup:
			tile_map.add_placement(old_rec)
		return {"ok": false, "reason": "placement_failed"}

	is_open = true
	building_cell = site
	opened_day_key = cur_dk
	tile_map.landmarks["cafe_cell"] = [site.x, site.y]
	IsleBuildingSitesScript.clear_front_porch_foliage(tile_map, site.x, site.y)
	if mailbox != null:
		mailbox.deliver_letter(
			"焙豆",
			"「潮音咖啡角」海滨开业邀请",
			"听说MaiValley已经越来越热闹宜居，我在海风最温和的草坪边支起了暖木吧台与黄铜虹吸壶。无论清晨还是深夜，200 G 就能来喝一杯刚磨好的热咖啡，常来坐坐呀。",
			cur_dk
		)
	var touched: Array[Vector2i] = []
	for dz2 in range(5):
		for dx2 in range(5):
			var ac := IsleTileMapScript.cell_to_acre(site.x + dx2, site.y + dz2)
			if not touched.has(ac):
				touched.append(ac)
	return {"ok": true, "opened_now": true, "cell": site, "touched_acres": touched}


func order_dine_in_coffee(
	brew_id: String,
	wallet: IsleWalletScript,
	stamina: IsleStaminaScript,
	pockets: IslePocketsScript,
	diy: Variant,
	mailbox: IsleMailboxScript,
	cur_dk: int,
	hw_dk: int,
	clock_rolled_back: bool = false,
	nook_miles: Variant = null,
	allow_harbor_venue: bool = false
) -> Dictionary:
	if not is_open and not allow_harbor_venue:
		return {"ok": false, "reason": "cafe_closed"}
	if wallet == null:
		return {"ok": false, "reason": "missing_wallet"}
	var use_brew := brew_id if VALID_BREW_IDS.has(brew_id) else "cafe_blend_tide"
	if not wallet.spend_any(DINE_IN_PRICE):
		return {"ok": false, "reason": "insufficient_bells"}

	total_cups_served += 1
	var stam_added := 0
	if stamina != null:
		var prev_st := stamina.current
		stamina.eat(1)
		stam_added = maxi(0, stamina.current - prev_st)
	if nook_miles != null and nook_miles.has_method("record_stat"):
		nook_miles.call("record_stat", "cafe_cups_drunk", 1)

	var patron_incremented := false
	var granted_milestones: Array[Dictionary] = []
	# Strictly monotonic anti-rollback daily patron counter!
	if not clock_rolled_back and cur_dk >= hw_dk and cur_dk > high_water_coffee_day_key:
		high_water_coffee_day_key = cur_dk
		last_coffee_day_key = cur_dk
		patron_days += 1
		patron_incremented = true
		granted_milestones = _check_and_grant_milestones(pockets, diy, mailbox, cur_dk, nook_miles)

	return {
		"ok": true,
		"mode": "dine_in",
		"brew_id": use_brew,
		"cost": DINE_IN_PRICE,
		"stamina_added": stam_added,
		"patron_days": patron_days,
		"patron_incremented": patron_incremented,
		"milestones": granted_milestones,
	}


func _check_and_grant_milestones(
	pockets: IslePocketsScript,
	diy: Variant,
	mailbox: IsleMailboxScript,
	cur_dk: int,
	nook_miles: Variant = null
) -> Array[Dictionary]:
	var granted: Array[Dictionary] = []
	for ms in MILESTONES:
		var req_d := int(ms["days"])
		var tid := String(ms["tier_id"])
		if patron_days < req_d or claimed_milestones.has(tid):
			continue
		var kind := String(ms["kind"])
		var entry := {"tier_id": tid, "days": req_d, "title": String(ms["title"]), "kind": kind}
		if kind == "feature":
			takeout_unlocked = true
			entry["delivered_to"] = "feature"
		elif kind == "recipe":
			var rid := String(ms["recipe_id"])
			if diy == null or not diy.has_method("learn_recipe"):
				continue
			var lr: Variant = diy.call("learn_recipe", rid, nook_miles)
			var learned_ok := false
			if lr is bool:
				learned_ok = bool(lr)
			elif lr is Dictionary:
				var lrd := lr as Dictionary
				learned_ok = bool(lrd.get("ok", false)) or String(lrd.get("reason", "")) == "already_learned"
			if not learned_ok and diy.has_method("is_learned"):
				learned_ok = bool(diy.call("is_learned", rid))
			if not learned_ok:
				continue
			entry["recipe_id"] = rid
			entry["delivered_to"] = "diy"
		elif kind == "item":
			var iid := String(ms["item_id"])
			entry["item_id"] = iid
			var put_ok := false
			if pockets != null and pockets.can_add(iid, 1):
				var ar := pockets.add_item(iid, 1)
				put_ok = bool(ar.get("ok", false))
			if put_ok:
				entry["delivered_to"] = "pockets"
			elif mailbox != null:
				mailbox.deliver_letter(
					"焙豆",
					"潮音咖啡角常客谢礼 · %s" % String(ms["title"]),
					"承蒙您第 %d 天光临吧台。看您口袋装得满满当当，这份「%s」我替您仔细包好寄到了信箱，请收下吧。" % [req_d, String(ms["title"])],
					cur_dk,
					{"item_id": iid, "qty": 1}
				)
				entry["delivered_to"] = "mailbox"
			else:
				continue # Do NOT mark claimed if neither pockets nor mailbox available!
		claimed_milestones.append(tid)
		granted.append(entry)
	return granted


func order_takeout_coffee(
	brew_id: String,
	wallet: IsleWalletScript,
	pockets: IslePocketsScript,
	cur_dk: int,
	hw_dk: int,
	clock_rolled_back: bool = false,
	allow_harbor_venue: bool = false,
	diy: Variant = null,
	mailbox: IsleMailboxScript = null,
	nook_miles: Variant = null
) -> Dictionary:
	if not is_open and not allow_harbor_venue:
		return {"ok": false, "reason": "cafe_closed"}
	if not takeout_unlocked and not allow_harbor_venue:
		return {"ok": false, "reason": "takeout_locked"}
	if clock_rolled_back or cur_dk < hw_dk:
		return {"ok": false, "reason": "clock_rolled_back"}
	if wallet == null or pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	if cur_dk > takeout_day_key:
		takeout_day_key = cur_dk
		takeout_count_today = 0
	if takeout_count_today >= MAX_TAKEOUT_PER_DAY:
		return {"ok": false, "reason": "daily_takeout_limit"}
	var use_brew := brew_id if VALID_BREW_IDS.has(brew_id) else "cafe_blend_tide"
	var meta := {"brew_id": use_brew, "sips_left": 3}
	if not pockets.can_add("cafe_takeout_coffee", 1, "", meta):
		return {"ok": false, "reason": "pocket_full"}
	if not wallet.spend_any(TAKEOUT_PRICE):
		return {"ok": false, "reason": "insufficient_bells"}
	var ar := pockets.add_item("cafe_takeout_coffee", 1, -1, "", meta)
	if not bool(ar.get("ok", false)):
		return ar
	takeout_count_today += 1
	total_cups_served += 1
	var patron_incremented := false
	var granted_milestones: Array[Dictionary] = []
	if allow_harbor_venue and not clock_rolled_back and cur_dk >= hw_dk and cur_dk > high_water_coffee_day_key:
		high_water_coffee_day_key = cur_dk
		last_coffee_day_key = cur_dk
		patron_days += 1
		patron_incremented = true
		granted_milestones = _check_and_grant_milestones(pockets, diy, mailbox, cur_dk, nook_miles)
	var touched: Array = ar.get("touched_slots", []) as Array if (ar.get("touched_slots") is Array) else []
	var slot_idx := int(touched[0]) if not touched.is_empty() else -1
	return {
		"ok": true,
		"mode": "takeout",
		"brew_id": use_brew,
		"cost": TAKEOUT_PRICE,
		"slot_idx": slot_idx,
		"remaining_today": MAX_TAKEOUT_PER_DAY - takeout_count_today,
		"patron_days": patron_days,
		"patron_incremented": patron_incremented,
		"milestones": granted_milestones,
	}


func get_next_milestone() -> Dictionary:
	for ms in MILESTONES:
		if not claimed_milestones.has(String(ms["tier_id"])):
			return ms
	return {}


func get_cameo_villager_id(villagers: Variant, autonomy: Variant, world_seed: int, cur_dk: int, hour: int) -> String:
	## Deterministic resident cameo at counter during morning (10:00-11:59) & afternoon (15:00-16:59).
	if not is_open or villagers == null:
		return ""
	var slot_idx := -1
	if hour >= 10 and hour <= 11:
		slot_idx = 0
	elif hour >= 15 and hour <= 16:
		slot_idx = 1
	if slot_idx < 0:
		return ""
	var ros: Dictionary = villagers.get("roster") as Dictionary
	var cands: Array[String] = []
	for vk in ros.keys():
		var cid := String(vk).strip_edges().to_lower()
		if autonomy != null and autonomy.has_method("get_owner") and String(autonomy.call("get_owner", cid)) != "autonomy":
			continue
		cands.append(cid)
	cands.sort()
	if cands.is_empty():
		return ""
	var rng := IsleRngScript.for_stream(world_seed, "cafe_cameo_%d" % slot_idx, cur_dk)
	return cands[rng.randi_range(0, cands.size() - 1)]


static func _is_strict_int_val(raw: Variant) -> bool:
	if raw is int:
		return true
	if raw is float:
		var fv := float(raw)
		return (not is_nan(fv)) and (not is_inf(fv)) and absf(fv) <= 9007199254740991.0 and fv == floor(fv)
	return false


func _read_strict_int(d: Dictionary, key: String, default_val: int) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or absf(fv) > 9007199254740991.0 or fv != floor(fv):
			_import_errors.append("non_integer_%s" % key)
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % key)
	return default_val


func validate_state(tile_map: IsleTileMapScript = null) -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if patron_days < 0 or total_cups_served < 0:
		errs.append("negative_cafe_counters")
	if total_cups_served < patron_days:
		errs.append("cafe_cups_below_patron_days")
	if not is_open and opened_day_key >= 0:
		errs.append("closed_cafe_unexpected_opened_day")
	if patron_days > 0:
		if high_water_coffee_day_key < 0 or last_coffee_day_key < 0:
			errs.append("patron_days_missing_coffee_day_keys")
		if last_coffee_day_key > high_water_coffee_day_key:
			errs.append("coffee_day_exceeds_high_water")
	else:
		if high_water_coffee_day_key >= 0 or last_coffee_day_key >= 0:
			errs.append("zero_patron_days_unexpected_coffee_day_keys")
	if takeout_count_today < 0 or takeout_count_today > MAX_TAKEOUT_PER_DAY:
		errs.append("invalid_takeout_count_%d" % takeout_count_today)
	if is_open:
		if building_cell.x < 0 or building_cell.y < 0:
			errs.append("open_cafe_missing_building_cell")
		elif building_cell.x > IsleTileMapScript.WIDTH - 4 or building_cell.y > IsleTileMapScript.HEIGHT - 3:
			errs.append("open_cafe_oob_building_cell")
	if not is_open and (building_cell.x >= 0 or building_cell.y >= 0):
		errs.append("closed_cafe_unexpected_building_cell")
	if tile_map != null:
		var has_pl := tile_map.placements.has("cafe_cabin")
		if is_open:
			if not has_pl:
				errs.append("open_cafe_missing_placement")
			else:
				var pl := tile_map.placements["cafe_cabin"] as Dictionary
				if int(pl.get("cx", -1)) != building_cell.x or int(pl.get("cz", -1)) != building_cell.y:
					errs.append("open_cafe_coord_mismatch")
				if String(pl.get("kind", "")) != "cafe_cabin" or String(pl.get("interior_site", "")) != "cafe_shop":
					errs.append("open_cafe_kind_or_site_mismatch")
				if int(pl.get("w", 0)) != 4 or int(pl.get("h", 0)) != 3 or not bool(pl.get("blocking", false)):
					errs.append("open_cafe_footprint_mismatch")
				var lm_c: Variant = tile_map.landmarks.get("cafe_cell", [])
				if not (lm_c is Array) or (lm_c as Array).size() != 2 or int((lm_c as Array)[0]) != building_cell.x or int((lm_c as Array)[1]) != building_cell.y:
					errs.append("open_cafe_landmark_mismatch")
		elif has_pl:
			errs.append("closed_cafe_unexpected_placement")
	if claimed_milestones.size() > MILESTONES.size():
		errs.append("too_many_cafe_milestones")
	else:
		for i in range(claimed_milestones.size()):
			var exp_tid := String(MILESTONES[i]["tier_id"])
			var req_d := int(MILESTONES[i]["days"])
			if claimed_milestones[i] != exp_tid:
				errs.append("non_contiguous_cafe_milestone_%s" % claimed_milestones[i])
				break
			if patron_days < req_d:
				errs.append("cafe_milestone_exceeds_patron_days_%s" % exp_tid)
				break
		# Bidirectional check: patron_days cannot exceed an unclaimed milestone threshold (blocks patron_days=50, claimed=[] tampering!)
		for ms in MILESTONES:
			var req_d2 := int(ms["days"])
			var tid2 := String(ms["tier_id"])
			if patron_days >= req_d2 and not claimed_milestones.has(tid2):
				errs.append("unclaimed_milestone_below_patron_days_%s" % tid2)
				break
	if takeout_unlocked != claimed_milestones.has("takeout_unlock"):
		errs.append("takeout_unlock_milestone_mismatch")
	return errs


func to_dict() -> Dictionary:
	return {
		"bootstrapped": bootstrapped,
		"is_open": is_open,
		"building_cell": [building_cell.x, building_cell.y],
		"opened_day_key": opened_day_key,
		"patron_days": patron_days,
		"total_cups_served": total_cups_served,
		"last_coffee_day_key": last_coffee_day_key,
		"high_water_coffee_day_key": high_water_coffee_day_key,
		"takeout_unlocked": takeout_unlocked,
		"takeout_day_key": takeout_day_key,
		"takeout_count_today": takeout_count_today,
		"claimed_milestones": claimed_milestones.duplicate(),
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	bootstrapped = bool(d.get("bootstrapped", false))
	is_open = bool(d.get("is_open", false))
	var bc_v: Variant = d.get("building_cell", [-1, -1])
	if bc_v is Array and (bc_v as Array).size() == 2 and _is_strict_int_val((bc_v as Array)[0]) and _is_strict_int_val((bc_v as Array)[1]):
		building_cell = Vector2i(int((bc_v as Array)[0]), int((bc_v as Array)[1]))
	else:
		_import_errors.append("invalid_building_cell")
	opened_day_key = _read_strict_int(d, "opened_day_key", -1)
	patron_days = _read_strict_int(d, "patron_days", 0)
	total_cups_served = _read_strict_int(d, "total_cups_served", 0)
	last_coffee_day_key = _read_strict_int(d, "last_coffee_day_key", -1)
	high_water_coffee_day_key = _read_strict_int(d, "high_water_coffee_day_key", -1)
	takeout_unlocked = bool(d.get("takeout_unlocked", false))
	takeout_day_key = _read_strict_int(d, "takeout_day_key", -1)
	takeout_count_today = _read_strict_int(d, "takeout_count_today", 0)
	var cm_v: Variant = d.get("claimed_milestones", [])
	if cm_v is Array:
		for cv in (cm_v as Array):
			claimed_milestones.append(String(cv))
	else:
		_import_errors.append("invalid_claimed_milestones_type")
