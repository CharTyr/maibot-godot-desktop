extends RefCounted
class_name IsleVillagers
## Authentic ACNH 10-Villager Community, Datamined 0-255 Friendship, Gift-Wrap +1,
## >=750-Bell Framed Photo RNG, Housing Plots, Campsite Visitors & AI Companion Inventory (module "villagers").

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")

const MAX_VILLAGERS: int = 10
const MAX_VILLAGER_INVENTORY: int = 8
const MAX_PARTNER_GIFT_DISPLAY: int = 2
const PARTNER_COZY_HANDHELD_PROPS: PackedStringArray = ["tea_cup", "coffee_cup", "croissant", "flower_bouquet"]
const PLOT_KIT_COST: int = 10000
const FRIENDSHIP_START: int = 25
const FRIENDSHIP_GIFT_UNLOCK: int = 30
const FRIENDSHIP_PHOTO_MIN: int = 150
const FRIENDSHIP_MAX: int = 255
const PHOTO_MIN_SELL_VALUE: int = 750
const RETURN_GIFT_MIN_SELL_VALUE: int = 250

const TRASH_ITEMS: PackedStringArray = ["weed_clump", "tree_branch", "wasp_nest"]

# roster: vid -> {id, personality, hobby, plot_id, house_cell:[cx,cz], house_style_idx, friendship:0..255,
#   last_talk_day, last_gift_day, photo_given, favor:{day_key,kind,target_item,status},
#   inventory:[{id,qty,variant,meta}], ugc_crafted:[item_id...], unlocked_reaction_given:bool}
const MANAGER_ID := "starter_uchi"
const Cabin = preload("res://scripts/isle/facilities/isle_cabin.gd")
const EMPTY_DOCUMENT := "## 性格与喜好\n\n## 近况\n\n## 关系与打算\n"
const DOCUMENT_LIMIT := 8192
const DailyLife = preload("res://scripts/isle/social/isle_daily_life.gd")
var life: DailyLife
var cabin: Cabin
var documents: Dictionary = {}
var manager_recipe: Dictionary = {}
var manager_name := ""
var partner_preset: String = ""
var manager_only: bool = false
var cabin_pending: bool = false
var roster: Dictionary = {}
# plots: plot_id -> {id, cx, cz, state:"empty"|"sold"|"occupied", vid:""}
var plots: Dictionary = {}
# campsite: {built:bool, cx:int, cz:int, visitor_id:String, visitor_day:int, recruited_day:int}
var campsite: Dictionary = {"built": false, "cx": -1, "cz": -1, "visitor_id": "", "visitor_day": -1, "recruited_day": -1}
var unlocked_reactions: Array[String] = []
var equipped_reactions: Array[String] = []
var last_rollover_day: int = -1
var next_join_seq: int = 1
var _residents_store: Variant = null # Runtime binding to IsleResidentsStore (zero dual-write in v9)
var _import_errors: Array[String] = []


func _init() -> void:
	reset_fresh(0)


func bind_residents(p_residents: Variant) -> void:
	_residents_store = p_residents
	if life != null and _residents_store != null and _residents_store.has_method("get_body"):
		var hero_b: Variant = _residents_store.call("get_body", "clover")
		if hero_b != null:
			life.bind_hero_body(hero_b)


func get_partner_pockets() -> IslePocketsScript:
	if not manager_only or _residents_store == null or not _residents_store.has_method("get_pockets"):
		return null
	return _residents_store.call("get_pockets", MANAGER_ID) as IslePocketsScript


func reset_fresh(_seed: int = 0) -> void:
	var prev_eco: Variant = life.food_ecology if life != null else null
	manager_only = false
	cabin_pending = false
	cabin = Cabin.new()
	life = DailyLife.new()
	if prev_eco != null:
		life.bind_food_ecology(prev_eco)
	if _residents_store != null and _residents_store.has_method("get_body"):
		var hero_b: Variant = _residents_store.call("get_body", "clover")
		if hero_b != null:
			life.bind_hero_body(hero_b)
	documents.clear()
	manager_recipe.clear()
	manager_name = ""
	partner_preset = ""
	roster.clear()
	plots.clear()
	campsite = {"built": false, "cx": -1, "cz": -1, "visitor_id": "", "visitor_day": -1, "recruited_day": -1}
	unlocked_reactions = ["wave", "joy", "clap", "love", "shock", "curious", "shy", "sleepy"]
	equipped_reactions = ["wave", "joy", "clap", "love", "shock", "curious", "shy", "sleepy"]
	last_rollover_day = -1
	next_join_seq = 1
	_import_errors.clear()


func ensure_m4_bootstrap(db: IsleContentDBScript, tile_map: IsleTileMapScript) -> bool:
	## New homesteads retain only the manager. Older worlds keep their full roster.
	if db == null or tile_map == null:
		return false
	var changed := false
	# 1. Seed starter villagers from existing villager_tent placements OR find clean 3x3 grass spots!
	var starters := [MANAGER_ID] if manager_only else [MANAGER_ID, "starter_jock"]
	for starter_id in starters:
		if not roster.has(starter_id):
			var def := db.get_villager_def(starter_id)
			if manager_only and starter_id == MANAGER_ID:
				# Partner Cabin site is chosen by the player after landing (plaza center or any clear grass spot!)
				cabin_pending = true
				var record_m := _make_villager_record(starter_id, def, "", Vector2i(-1, -1))
				record_m.erase("friendship")
				roster[starter_id] = record_m
				changed = true
				continue
			var cell := _find_existing_villager_placement(tile_map, starter_id)
			if cell.x < 0:
				cell = find_clear_house_spot(tile_map, starter_id.hash(), manager_only)
			var pid := "plot_%s" % starter_id
			if cell.x < 0:
				continue
			if not _place_villager_building(tile_map, starter_id, cell, int(def.get("house_style_idx", 0))):
				continue
			plots[pid] = {"id": pid, "cx": cell.x, "cz": cell.y, "state": "occupied", "vid": starter_id}
			var record := _make_villager_record(starter_id, def, pid, cell)
			if manager_only:
				record.erase("friendship")
			roster[starter_id] = record
			changed = true

	# 2. Ensure Campsite timber deck exists on a scenic 4x4 coastal/grass spot!
	if not manager_only and not bool(campsite.get("built", false)):
		var cs := _find_clear_footprint(tile_map, 4, 4, 40404)
		if cs.x >= 0:
			tile_map.add_placement({
				"id": "campsite_deck",
				"kind": "campsite",
				"cx": cs.x,
				"cz": cs.y,
				"w": 4,
				"h": 4,
				"blocking": true,
			})
			campsite["built"] = true
			campsite["cx"] = cs.x
			campsite["cz"] = cs.y
			changed = true
	return changed


func _make_villager_record(vid: String, def: Dictionary, plot_id: String, cell: Vector2i, joined_day: int = 0, joined_seq: int = 0) -> Dictionary:
	return {
		"id": vid,
		"personality": String(def.get("personality", "normal")),
		"hobby": String(def.get("hobby", "nature")),
		"plot_id": plot_id,
		"house_cell": [cell.x, cell.y],
		"house_style_idx": int(def.get("house_style_idx", 0)),
		"friendship": FRIENDSHIP_START,
		"last_talk_day": -1,
		"last_gift_day": -1,
		"joined_day": joined_day,
		"joined_seq": joined_seq,
		"photo_given": false,
		"favor": {},
		"inventory": [],
		"ugc_crafted": [],
		"unlocked_reaction_given": false,
	}


func get_villager_count() -> int:
	return roster.size()


static func get_friendship_tier(pts: int) -> int:
	if pts >= 200: return 6
	if pts >= 150: return 5
	if pts >= 100: return 4
	if pts >= 60: return 3
	if pts >= 30: return 2
	return 1


static func get_friendship_label(pts: int) -> String:
	match get_friendship_tier(pts):
		6: return "挚友"
		5: return "知己"
		4: return "好友"
		3: return "熟络"
		2: return "邻里"
		_: return "初识"


func get_empty_plot_ids() -> Array[String]:
	var out: Array[String] = []
	for pk in plots.keys():
		var pd := plots[pk] as Dictionary
		if String(pd.get("state", "")) == "empty":
			out.append(String(pk))
	out.sort()
	return out


func has_empty_plot() -> bool:
	return not get_empty_plot_ids().is_empty()


func get_unrecruited_pool(db: IsleContentDBScript) -> Array[String]:
	var out: Array[String] = []
	if db == null:
		return out
	var reserved: Dictionary = {}
	for pv in plots.values():
		if pv is Dictionary:
			var pd := pv as Dictionary
			if String(pd.get("state", "")) == "sold":
				var rvid := String(pd.get("vid", ""))
				if not rvid.is_empty():
					reserved[rvid] = true
	for v_it in db.villagers_pool:
		if v_it is Dictionary:
			var vid := String((v_it as Dictionary).get("id", ""))
			if not vid.is_empty() and not roster.has(vid) and not reserved.has(vid):
				out.append(vid)
	return out


func _max_roster_joined_day() -> int:
	var max_d := 0
	for rv in roster.values():
		if rv is Dictionary:
			max_d = maxi(max_d, int((rv as Dictionary).get("joined_day", 0)))
	return max_d


static func house_placement_id(vid: String) -> String:
	return "vhouse_%s" % vid


func buy_housing_plot(tile_map: IsleTileMapScript, wallet: IsleWalletScript, preferred_cell: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	if manager_only:
		return {"ok": false, "reason": "resident_limit"}
	## Buys an empty 3x3 housing plot (10,000 Bells, max 10 total plots + villagers).
	if tile_map == null or wallet == null:
		return {"ok": false, "reason": "missing_dep"}
	if plots.size() >= MAX_VILLAGERS:
		return {"ok": false, "reason": "max_villagers_reached"}
	if (wallet.pocket_bells + wallet.abd_bells) < PLOT_KIT_COST:
		return {"ok": false, "reason": "insufficient_bells"}
	var cell := preferred_cell
	if cell.x < 0 or not _can_place_house_at(tile_map, cell.x, cell.y):
		cell = find_clear_house_spot(tile_map, plots.size() * 97 + 19)
	if cell.x < 0:
		return {"ok": false, "reason": "no_clear_plot_site"}
	var pid := "plot_%d" % (plots.size() + 1)
	while plots.has(pid):
		pid += "x"
	if not tile_map.add_placement({"id": "house_%s" % pid, "kind": "housing_plot", "cx": cell.x, "cz": cell.y, "w": 3, "h": 3, "blocking": true, "plot_id": pid}):
		return {"ok": false, "reason": "site_blocked"}
	wallet.spend_any(PLOT_KIT_COST)
	plots[pid] = {"id": pid, "cx": cell.x, "cz": cell.y, "state": "empty", "vid": ""}
	return {"ok": true, "plot_id": pid, "cell": cell}


func recruit_villager(vid: String, db: IsleContentDBScript, tile_map: IsleTileMapScript, day_key: int, immediate: bool = true) -> Dictionary:
	if manager_only:
		return {"ok": false, "reason": "resident_limit"}
	## Recruits a villager from Campsite or Mystery Island into an available empty housing plot (or auto-plots if < 10 & immediate!).
	if db == null or tile_map == null or not db.villagers_by_id.has(vid):
		return {"ok": false, "reason": "unknown_villager"}
	if roster.has(vid):
		return {"ok": false, "reason": "already_resident"}
	for pv in plots.values():
		var p_chk := pv as Dictionary
		if String(p_chk.get("state", "")) == "sold" and String(p_chk.get("vid", "")) == vid:
			return {"ok": false, "reason": "already_recruited_pending"}
	if roster.size() >= MAX_VILLAGERS:
		return {"ok": false, "reason": "island_full"}
	var empty_ids := get_empty_plot_ids()
	if empty_ids.is_empty():
		return {"ok": false, "reason": "no_empty_plot"}
	var pid := empty_ids[0]
	var pd := plots[pid] as Dictionary
	var cell := Vector2i(int(pd.get("cx", -1)), int(pd.get("cz", -1)))
	var def := db.get_villager_def(vid)
	if immediate:
		if tile_map.write_fence:
			return {"ok": false, "reason": "map_write_fenced"}
		var old_plot_p := tile_map.remove_placement("house_%s" % pid)
		if not _place_villager_building(tile_map, vid, cell, int(def.get("house_style_idx", roster.size() % 10))):
			if not old_plot_p.is_empty():
				tile_map.add_placement(old_plot_p)
			return {"ok": false, "reason": "house_build_failed"}
		pd["state"] = "occupied"
		pd["vid"] = vid
		plots[pid] = pd
		var assigned_seq := next_join_seq
		next_join_seq += 1
		var j_day := maxi(maxi(0, day_key), _max_roster_joined_day())
		roster[vid] = _make_villager_record(vid, def, pid, cell, j_day, assigned_seq)
		if String(campsite.get("visitor_id", "")) == vid:
			campsite["visitor_id"] = ""
			campsite["recruited_day"] = day_key
		return {"ok": true, "vid": vid, "plot_id": pid, "cell": cell, "moved_in": true}
	pd["state"] = "sold"
	pd["vid"] = vid
	pd["sold_day"] = maxi(0, day_key)
	plots[pid] = pd
	if String(campsite.get("visitor_id", "")) == vid:
		campsite["visitor_id"] = ""
		campsite["recruited_day"] = day_key
	return {"ok": true, "vid": vid, "plot_id": pid, "cell": cell, "moved_in": false}


func settle_pending_sold_plots(tile_map: IsleTileMapScript, db: IsleContentDBScript, day_key: int = -1) -> Array[String]:
	## Atomically builds houses & moves in villagers reserved on "sold" plots (e.g. after returning from Mystery Island!).
	var moved: Array[String] = []
	if tile_map == null or db == null or tile_map.write_fence:
		return moved
	var pending_keys: Array[String] = []
	for pk in plots.keys():
		var pd_chk := plots[pk] as Dictionary
		if String(pd_chk.get("state", "")) == "sold":
			pending_keys.append(String(pk))
	pending_keys.sort_custom(func(a: String, b: String) -> bool:
		var da := int((plots[a] as Dictionary).get("sold_day", 0))
		var db_d := int((plots[b] as Dictionary).get("sold_day", 0))
		if da != db_d:
			return da < db_d
		return a < b
	)
	for pk in pending_keys:
		var pd := plots[pk] as Dictionary
		var vid := String(pd.get("vid", ""))
		if vid.is_empty() or roster.has(vid) or not db.villagers_by_id.has(vid):
			continue
		var cell := Vector2i(int(pd.get("cx", -1)), int(pd.get("cz", -1)))
		var def := db.get_villager_def(vid)
		var old_plot_p := tile_map.remove_placement("house_%s" % pk)
		if not _place_villager_building(tile_map, vid, cell, int(def.get("house_style_idx", roster.size() % 10))):
			if not old_plot_p.is_empty():
				tile_map.add_placement(old_plot_p)
			continue
		pd["state"] = "occupied"
		plots[pk] = pd
		var assigned_seq := next_join_seq
		next_join_seq += 1
		var raw_j_day := maxi(int(pd.get("sold_day", 0)), day_key)
		var j_day := maxi(maxi(0, raw_j_day), _max_roster_joined_day())
		roster[vid] = _make_villager_record(vid, def, pk, cell, j_day, assigned_seq)
		moved.append(vid)
	return moved


func spend_villager_daily_budget(vid: String, day_key: int, amount: int) -> Dictionary:
	## Real per-villager daily Bells stipend budget (max 2,000 Bells/day/villager, rejects <=0 & rollback-immune!).
	if not roster.has(vid):
		return {"ok": false, "reason": "not_resident"}
	if amount <= 0:
		return {"ok": false, "reason": "invalid_amount"}
	var v := roster[vid] as Dictionary
	var min_d := int(v.get("donate_min_day", -1))
	if min_d >= 0 and day_key < min_d:
		return {"ok": false, "reason": "villager_daily_budget_exhausted", "remaining": 0}
	var b_by_day: Dictionary = (v.get("donate_budget_by_day", {}) as Dictionary).duplicate()
	var dk_s := str(day_key)
	var spent := maxi(0, int(b_by_day.get(dk_s, 0)))
	var daily_cap := 2000
	var rem := maxi(0, daily_cap - spent)
	if rem <= 0:
		return {"ok": false, "reason": "villager_daily_budget_exhausted", "remaining": 0}
	if amount > rem:
		return {"ok": false, "reason": "exceeds_villager_daily_budget", "remaining": rem}
	b_by_day[dk_s] = spent + amount
	if b_by_day.size() > 64:
		var ks := b_by_day.keys()
		ks.sort_custom(func(a, b) -> bool: return int(a) < int(b))
		while b_by_day.size() > 64 and not ks.is_empty():
			var dropped := int(ks.pop_front())
			b_by_day.erase(str(dropped))
			min_d = maxi(min_d, dropped + 1)
	v["donate_min_day"] = min_d
	v["donate_budget_by_day"] = b_by_day
	roster[vid] = v
	return {"ok": true, "spent": amount, "remaining": daily_cap - (spent + amount)}


func talk_to_villager(vid: String, day_key: int, db: IsleContentDBScript, world_seed: int, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	## First talk each day grants +1 friendship, unlocks new reaction at friendship milestones, & may offer a cozy daily favor!
	if not roster.has(vid):
		return {"ok": false, "reason": "not_resident"}
	var v := roster[vid] as Dictionary
	var prev_talk_day := int(v.get("last_talk_day", -1))
	var first_today := day_key > prev_talk_day
	var prev_cnt_day := int(v.get("talk_count_day", -1))
	if day_key >= prev_cnt_day:
		var t_cnt_today := int(v.get("talk_count_today", 0)) if prev_cnt_day == day_key else 0
		if t_cnt_today < 3:
			v["talk_count_day"] = day_key
			v["talk_count_today"] = t_cnt_today + 1
			if nook_miles != null:
				nook_miles.record_stat("partner_chats", 1)
	if manager_only:
		if first_today:
			v["last_talk_day"] = day_key
			if nook_miles != null:
				nook_miles.record_stat("villagers_talked", 1)
		roster[vid] = v
		return {"ok": true, "vid": vid, "first_today": first_today, "can_gift": true}
	var pts_added := 0
	if first_today:
		v["last_talk_day"] = day_key
		v["friendship"] = clampi(int(v.get("friendship", FRIENDSHIP_START)) + 1, 0, FRIENDSHIP_MAX)
		pts_added = 1
		if nook_miles != null:
			nook_miles.record_stat("villagers_talked", 1)

	# Unlock an extra non-seasonal reaction when villager reaches >= 35 friendship!
	var new_reaction := ""
	if int(v.get("friendship", 0)) >= 35 and not bool(v.get("unlocked_reaction_given", false)) and db != null:
		for r_it in db.reactions:
			var rcd := r_it as Dictionary
			if bool(rcd.get("seasonal_locked", false)):
				continue
			var rcid := String(rcd.get("id", ""))
			if not rcid.is_empty() and not unlocked_reactions.has(rcid):
				unlocked_reactions.append(rcid)
				v["unlocked_reaction_given"] = true
				new_reaction = rcid
				break

	# Generate a gentle daily favor if none today (monotonic forward-only to block rollback farming!)
	var fav := v.get("favor", {}) as Dictionary
	if day_key > int(fav.get("day_key", -1)):
		var rng := IsleRngScript.for_stream(world_seed, "villager_favor_%s" % vid, day_key)
		var wants := ["fruit_apple", "fruit_orange", "shell_coral", "shell_sand_dollar", "wood_normal"]
		fav = {"day_key": day_key, "kind": "deliver_item", "target_item": wants[rng.randi_range(0, wants.size() - 1)], "status": "open"}
		v["favor"] = fav
	roster[vid] = v
	var def := db.get_villager_def(vid) if db != null else {}
	var pers := String(def.get("personality", "normal"))
	var p_info: Dictionary = (db.personalities.get(pers, {}) as Dictionary) if db != null else {}
	var greets: Array = p_info.get("greetings", ["今天岛上微风真舒服呀！"]) as Array
	var line := String(greets[posmod(day_key + vid.hash(), maxi(1, greets.size()))])
	return {
		"ok": true,
		"vid": vid,
		"first_today": first_today,
		"pts_added": pts_added,
		"friendship": int(v["friendship"]),
		"can_gift": int(v["friendship"]) >= FRIENDSHIP_GIFT_UNLOCK and int(v.get("last_gift_day", -1)) != day_key,
		"new_reaction": new_reaction,
		"favor": fav,
		"greeting": line,
	}


func unlock_reaction(rid: String) -> bool:
	var clean := rid.strip_edges()
	if clean.is_empty():
		return false
	if unlocked_reactions.has(clean):
		return false
	unlocked_reactions.append(clean)
	return true


static func compute_gift_friendship_points(item_id: String, wrapped: bool, db: IsleContentDBScript, villager_def: Dictionary = {}) -> int:
	## Datamined ACNH gift points table:
	##   Furniture +3; Flower/Fish/Bug/Tool/Song/Favored +2; Fruit/Misc +1; Trash -2; Wrapped +1 bonus applied uniformly!
	var pts := 1
	if item_id in TRASH_ITEMS:
		pts = -2
	else:
		var cat := db.get_item_category(item_id) if db != null else "misc"
		if cat == "furniture":
			pts = 3
		elif cat in ["fish", "bug", "tool", "flower", "seed", "clothing"]:
			pts = 2
	if wrapped:
		pts += 1
	return pts


static func compute_photo_basis_points(friendship_pts: int) -> int:
	## Exact datamined ACNH Framed Photo probability in integer basis points (out of 10,000):
	##   < 150 pts -> 0 bp (0%)
	##   >= 150 pts -> 600 + 4 * (min(pts, 255) - 150) bp (6.00% .. 10.20%)!
	if friendship_pts < FRIENDSHIP_PHOTO_MIN:
		return 0
	return 600 + 4 * (mini(friendship_pts, FRIENDSHIP_MAX) - FRIENDSHIP_PHOTO_MIN)


func give_gift(
	vid: String,
	slot_idx: int,
	wrap_with_paper: bool,
	day_key: int,
	pockets: IslePocketsScript,
	wallet: IsleWalletScript,
	db: IsleContentDBScript,
	native_fruit: String,
	world_seed: int,
	mailbox: IsleMailboxScript = null,
	nook_miles: IsleNookMilesScript = null,
	target_pockets_override: IslePocketsScript = null
) -> Dictionary:
	## Authentic ACNH daily gift transaction:
	##   - Unlocks at friendship >= 30, max 1 counted gift/villager/day
	##   - Optional one-click wrapping paper (+1 friendship, stacks sell price together!)
	##   - Sell value < 250 -> thank-you only; 250..749 -> return gift; >= 750 & pts >= 150 -> Framed Photo RNG!
	var has_roster_v := roster.has(vid)
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	if not has_roster_v and not (manager_only and target_pockets_override != null):
		return {"ok": false, "reason": "missing_dep"}
	var v: Dictionary = (roster[vid] as Dictionary) if has_roster_v else {}
	var pts_now := int(v.get("friendship", FRIENDSHIP_START))
	if not manager_only and pts_now < FRIENDSHIP_GIFT_UNLOCK:
		return {"ok": false, "reason": "friendship_too_low"}
	var gift_min_d := int(v.get("gift_min_day", -1))
	var gift_days: Dictionary = (v.get("gift_days", {}) as Dictionary).duplicate()
	if not manager_only and ((gift_min_d >= 0 and day_key < gift_min_d) or int(v.get("last_gift_day", -1)) == day_key or gift_days.has(str(day_key))):
		return {"ok": false, "reason": "already_gifted_today"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var sd_meta_chk: Dictionary = (sd.get("meta", {}) as Dictionary) if (sd.get("meta") is Dictionary) else {}
	var sd_is_prot: bool = pockets.is_slot_protected(slot_idx, true) or bool(sd_meta_chk.get("protected", false)) or sd_meta_chk.has("gift_from") or bool(sd_meta_chk.get("locked", false)) or bool(sd_meta_chk.get("keepsake", false))
	if sd_is_prot:
		return {"ok": false, "reason": "protected"}
	var iid := String(sd.get("id", ""))
	if is_ungiftable_item_id(iid, db):
		return {"ok": false, "reason": "ungiftable_item"}

	var already_wrapped := bool((sd.get("meta", {}) as Dictionary).get("wrapped", false))
	var use_wrap := already_wrapped
	var consume_paper := false
	if wrap_with_paper and not already_wrapped:
		if pockets.count_unlocked_item("wrapping_paper") < 1:
			return {"ok": false, "reason": "no_wrapping_paper"}
		use_wrap = true
		consume_paper = true

	# Authentic ACNH rule: wrapped stack gives whole stack value (e.g. 2 foreign fruits = 1000 Bells!), unwrapped gives 1!
	var give_qty := int(sd.get("qty", 1)) if use_wrap else 1
	if manager_only:
		var pp: IslePocketsScript = target_pockets_override if target_pockets_override != null else (get_partner_pockets() if vid == MANAGER_ID else null)
		if pp != null:
			var pre_meta: Dictionary = (sd.get("meta", {}) as Dictionary).duplicate(true) if (sd.get("meta") is Dictionary) else {}
			pre_meta.erase("wrapped")
			pre_meta["gift_from"] = "clover"
			pre_meta["protected"] = true
			if not pp.can_add(iid, give_qty, String(sd.get("variant", "")), pre_meta):
				return {"ok": false, "reason": "villager_inventory_full"}
			var removed_p := pockets.remove_slot(slot_idx, give_qty)
			if not bool(removed_p.get("ok", false)):
				return removed_p
			if consume_paper:
				pockets.consume_items({"wrapping_paper": 1})
			var rem_stack_p := (removed_p.get("removed", sd) as Dictionary).duplicate(true)
			var rem_meta_p: Dictionary = (rem_stack_p.get("meta", {}) as Dictionary).duplicate(true) if (rem_stack_p.get("meta") is Dictionary) else {}
			rem_meta_p.erase("wrapped")
			rem_meta_p["gift_from"] = "clover"
			rem_meta_p["protected"] = true
			var add_pp := pp.add_item(
				iid,
				give_qty,
				int(rem_stack_p.get("durability", -1)),
				String(rem_stack_p.get("variant", "")),
				rem_meta_p
			)
			if not bool(add_pp.get("ok", false)):
				return {"ok": false, "reason": "villager_inventory_full"}
		else:
			# Standalone unbound fallback: legacy roster inventory array (up to 8 entries).
			var inv := (v.get("inventory", []) as Array).duplicate(true)
			if inv.size() + give_qty > MAX_VILLAGER_INVENTORY:
				return {"ok": false, "reason": "villager_inventory_full"}
			var removed := pockets.remove_slot(slot_idx, give_qty)
			if not bool(removed.get("ok", false)):
				return removed
			if consume_paper:
				pockets.consume_items({"wrapping_paper": 1})
			var rem_stack := (removed.get("removed", sd) as Dictionary).duplicate(true)
			var rem_meta: Dictionary = (rem_stack.get("meta", {}) as Dictionary).duplicate(true) if (rem_stack.get("meta") is Dictionary) else {}
			for i in range(give_qty):
				var sp_u := IsleFoodEcologyScript.pop_fifo_fresh_meta(iid, rem_meta, give_qty - i, 1, db)
				var unit_meta: Dictionary = (sp_u["taken_meta"] as Dictionary).duplicate(true)
				rem_meta = sp_u["remain_meta"] as Dictionary
				unit_meta.erase("wrapped")
				unit_meta["gift_from"] = "clover"
				unit_meta["protected"] = true
				var gift_u := rem_stack.duplicate(true)
				gift_u["qty"] = 1
				gift_u["meta"] = unit_meta
				inv.append(gift_u)
			v["inventory"] = inv
		if has_roster_v:
			var first_gift_today := day_key > int(v.get("last_gift_day", -1)) and (gift_min_d < 0 or day_key >= gift_min_d) and not gift_days.has(str(day_key))
			if first_gift_today:
				v["last_gift_day"] = maxi(day_key, int(v.get("last_gift_day", -1)))
				gift_days[str(day_key)] = true
				if gift_days.size() > 64:
					var gks_m := gift_days.keys()
					gks_m.sort_custom(func(a, b) -> bool: return int(a) < int(b))
					while gift_days.size() > 64 and not gks_m.is_empty():
						var dropped_gm := int(gks_m.pop_front())
						gift_days.erase(str(dropped_gm))
						gift_min_d = maxi(gift_min_d, dropped_gm + 1)
				v["gift_min_day"] = gift_min_d
				v["gift_days"] = gift_days
			roster[vid] = v
			if first_gift_today and nook_miles != null:
				nook_miles.record_stat("gifts_given", 1)
		return {"ok": true, "vid": vid, "item_id": iid, "qty": give_qty}

	var unit_sell := IsleShopScript.quote_single_unit_sell(sd, db, native_fruit)
	var total_sell_val := unit_sell * give_qty
	var def := db.get_villager_def(vid)
	var delta_pts := compute_gift_friendship_points(iid, use_wrap, db, def)
	# Bonus +2 if matching today's open favor!
	var fav := (v.get("favor", {}) as Dictionary).duplicate(true)
	var completed_favor := false
	if String(fav.get("status", "")) == "open" and String(fav.get("target_item", "")) == iid:
		delta_pts += 2
		fav["status"] = "done"
		completed_favor = true

	var new_pts := clampi(pts_now + delta_pts, 0, FRIENDSHIP_MAX)

	# Pre-compute return gift / Framed Photo AND verify delivery viability BEFORE mutating pockets or roster!
	var return_item_id := ""
	var return_bells := 0
	var got_photo := false
	var mailed_return := false
	if total_sell_val >= RETURN_GIFT_MIN_SELL_VALUE and not (iid in TRASH_ITEMS):
		var bp := compute_photo_basis_points(new_pts)
		var rng := IsleRngScript.for_stream(world_seed, "villager_photo_%s" % vid, day_key * 17 + new_pts)
		if total_sell_val >= PHOTO_MIN_SELL_VALUE and bp > 0 and not bool(v.get("photo_given", false)) and rng.randi_range(0, 9999) < bp:
			got_photo = true
			return_item_id = "photo_%s" % vid
		else:
			var pool := db.get_furniture_drop_pool()
			if not pool.is_empty() and rng.randf() < 0.65:
				return_item_id = pool[rng.randi_range(0, pool.size() - 1)]
			else:
				return_bells = 500 if total_sell_val < 1500 else 1000

	var will_free_slot := (int(sd.get("qty", 1)) == give_qty) or (consume_paper and pockets.count_item("wrapping_paper") == 1)
	if not return_item_id.is_empty():
		var can_pocket_return := pockets.can_add(return_item_id, 1) or will_free_slot
		if not can_pocket_return and mailbox == null:
			return {"ok": false, "reason": "pocket_full"}
	elif return_bells > 0:
		var can_credit := (wallet != null and wallet.can_credit_bells(return_bells))
		if not can_credit and mailbox == null:
			return {"ok": false, "reason": "wallet_and_abd_full"}

	var rm_g := pockets.remove_slot(slot_idx, give_qty)
	if not bool(rm_g.get("ok", false)):
		return rm_g
	if consume_paper:
		pockets.consume_items({"wrapping_paper": 1})

	if completed_favor:
		v["favor"] = fav
	if got_photo:
		v["photo_given"] = true
	v["friendship"] = new_pts
	v["last_gift_day"] = day_key
	gift_days[str(day_key)] = true
	if gift_days.size() > 64:
		var gks := gift_days.keys()
		gks.sort_custom(func(a, b) -> bool: return int(a) < int(b))
		while gift_days.size() > 64 and not gks.is_empty():
			var dropped_g := int(gks.pop_front())
			gift_days.erase(str(dropped_g))
			gift_min_d = maxi(gift_min_d, dropped_g + 1)
	v["gift_min_day"] = gift_min_d
	v["gift_days"] = gift_days

	if not return_item_id.is_empty():
		if pockets.can_add(return_item_id, 1):
			pockets.add_item(return_item_id, 1)
		elif mailbox != null:
			# Authentic ACNH Full-Pocket Trick: full pockets mails the return gift / photo cleanly!
			mailbox.deliver_letter(
				String(def.get("name", vid)),
				"回礼小心意～" if not got_photo else "送给你我的相框照片！",
				"刚才看你口袋装得满满的，就把这份回礼好好包起来寄到你信箱啦！",
				day_key,
				{"item_id": return_item_id, "qty": 1}
			)
			mailed_return = true
	elif return_bells > 0:
		var credited := false
		if wallet != null and wallet.can_credit_bells(return_bells):
			var cres := wallet.credit_bells(return_bells, true)
			credited = bool(cres.get("ok", false))
		if not credited and mailbox != null:
			mailbox.deliver_letter(
				String(def.get("name", vid)),
				"回礼零花钱～",
				"刚才看你钱包和储蓄都满啦，就把回礼零花钱装进信封寄到你信箱啦！",
				day_key,
				{"bells": return_bells}
			)
			mailed_return = true

	roster[vid] = v
	if nook_miles != null:
		nook_miles.record_stat("gifts_given", 1)
		if got_photo:
			nook_miles.record_stat("villager_photos_earned", 1)
	return {
		"ok": true,
		"vid": vid,
		"item_id": iid,
		"wrapped": use_wrap,
		"sell_value": total_sell_val,
		"delta_pts": delta_pts,
		"friendship": new_pts,
		"completed_favor": completed_favor,
		"got_photo": got_photo,
		"return_item_id": return_item_id,
		"return_bells": return_bells,
		"mailed_return": mailed_return,
	}


func add_item_to_villager_inventory(vid: String, item_id: String, is_ugc: bool = false, variant: String = "", meta: Dictionary = {}) -> Dictionary:
	var has_in_roster := roster.has(vid)
	var pp: IslePocketsScript = null
	if vid == MANAGER_ID:
		pp = get_partner_pockets()
	elif vid != "clover" and _residents_store != null and _residents_store.has_method("get_pockets"):
		pp = _residents_store.call("get_pockets", vid) as IslePocketsScript
	if not has_in_roster and pp == null:
		return {"ok": false, "reason": "not_resident"}
	if pp != null:
		if not pp.can_add(item_id, 1, variant, meta):
			return {"ok": false, "reason": "villager_inventory_full"}
		var ar := pp.add_item(item_id, 1, -1, variant, meta)
		if not bool(ar.get("ok", false)):
			return {"ok": false, "reason": "villager_inventory_full"}
		if is_ugc and has_in_roster:
			var v_m := roster[vid] as Dictionary
			var ulist_p: Array = v_m.get("ugc_crafted", []) as Array
			if not ulist_p.has(item_id):
				ulist_p.append(item_id)
			v_m["ugc_crafted"] = ulist_p
			roster[vid] = v_m
		return {"ok": true, "inventory_size": pp.count_used_slots()}
	var v := roster[vid] as Dictionary
	var inv: Array = v.get("inventory", []) as Array
	if inv.size() >= MAX_VILLAGER_INVENTORY:
		return {"ok": false, "reason": "villager_inventory_full"}
	inv.append({"id": item_id, "qty": 1, "variant": variant, "meta": meta.duplicate(true)})
	v["inventory"] = inv
	if is_ugc:
		var ulist: Array = v.get("ugc_crafted", []) as Array
		if not ulist.has(item_id):
			ulist.append(item_id)
		v["ugc_crafted"] = ulist
	roster[vid] = v
	return {"ok": true, "inventory_size": inv.size()}


func remove_item_from_villager_inventory(vid: String, item_id: String) -> Dictionary:
	var has_in_roster := roster.has(vid)
	var pp: IslePocketsScript = null
	if vid == MANAGER_ID:
		pp = get_partner_pockets()
	elif vid != "clover" and _residents_store != null and _residents_store.has_method("get_pockets"):
		pp = _residents_store.call("get_pockets", vid) as IslePocketsScript
	if not has_in_roster and pp == null:
		return {"ok": false, "reason": "not_resident"}
	if pp != null:
		var found_protected := false
		for i in range(pp.slots.size()):
			var sd := pp.slots[i] as Dictionary
			if not sd.is_empty() and String(sd.get("id", "")) == item_id:
				if pp.is_slot_protected(i) or DailyLife.protected(sd):
					found_protected = true
					continue
				var rm := pp.remove_slot(i, 1)
				if bool(rm.get("ok", false)):
					return {"ok": true, "item": rm.get("removed", {})}
				return rm
		if found_protected:
			return {"ok": false, "reason": "protected"}
		return {"ok": false, "reason": "item_not_in_inventory"}
	var v := roster[vid] as Dictionary
	var inv: Array = v.get("inventory", []) as Array
	var found_leg_protected := false
	for i in range(inv.size()):
		var it := inv[i] as Dictionary
		if String(it.get("id", "")) == item_id:
			if DailyLife.protected(it):
				found_leg_protected = true
				continue
			inv.remove_at(i)
			v["inventory"] = inv
			roster[vid] = v
			return {"ok": true, "item": it}
	if found_leg_protected:
		return {"ok": false, "reason": "protected"}
	return {"ok": false, "reason": "item_not_in_inventory"}


const UNGIFTABLE_ITEM_IDS: Array[String] = [
	"camp_tent_kit",
	"partner_cabin_kit",
	"wrapping_paper",
	"harbor_pass",
	"nook_miles_ticket",
	"tailor_kit",
]


static func is_ungiftable_item_id(iid: String, db: IsleContentDBScript = null) -> bool:
	var clean := iid.strip_edges()
	if clean.is_empty():
		return true
	if (clean in UNGIFTABLE_ITEM_IDS) or clean.begins_with("bells_bag_"):
		return true
	if db != null and db.is_key_item(clean):
		return true
	return false


static func _is_partner_displayable_gift(iid: String, meta: Dictionary, db: IsleContentDBScript = null) -> bool:
	if iid.is_empty() or iid in TRASH_ITEMS or iid == "spoiled_food" or is_ungiftable_item_id(iid, db):
		return false
	if db != null and db.has_item(iid):
		var cat := db.get_item_category(iid)
		if cat in ["kit", "ticket", "bells_bag", "special", "recipe", "tree"]:
			return false
		if cat == "tool" and not bool(meta.get("keepsake", false)):
			return false
		return cat in ["furniture", "flower", "fish", "bug", "sea", "fruit", "forage", "shell", "consumable", "material", "clothing"]
	return true


static func _partner_gift_display_priority(iid: String, meta: Dictionary, db: IsleContentDBScript = null) -> int:
	var score := 0
	if bool(meta.get("keepsake", false)):
		score += 40
	if db != null and db.has_item(iid):
		var cat := db.get_item_category(iid)
		if cat == "furniture":
			var place := String(db.get_item(iid).get("place", "floor")).strip_edges().to_lower()
			score += 30 if place == "surface" else 18
		elif cat in ["flower", "fish", "bug", "sea"]:
			score += 24
		elif cat in ["fruit", "forage", "shell", "consumable"]:
			score += 12
		if db.item_has_tag(iid, "photo") or db.item_has_tag(iid, "keepsake"):
			score += 20
		if db.item_has_tag(iid, "dish"):
			score += 14
	return score


static func _cozy_handheld_prop_for_gift(iid: String, db: IsleContentDBScript = null) -> String:
	var low := iid.strip_edges().to_lower()
	if low.is_empty():
		return ""
	# Check pastry/baked goods before coffee so e.g. dish_coffee_shortbread maps to croissant!
	for kw in ["croissant", "pastry", "tart", "pie", "pancake", "cookie", "shortbread", "parfait", "quiche", "cake", "scone", "muffin", "bread"]:
		if low.contains(kw):
			return "croissant"
	if db != null and db.has_item(iid) and (db.item_has_tag(iid, "pastry") or db.item_has_tag(iid, "dessert")):
		return "croissant"
	if low.contains("tea") or (db != null and db.has_item(iid) and db.item_has_tag(iid, "tea")):
		return "tea_cup"
	if low.contains("coffee") or low.contains("espresso") or low.contains("latte") or (db != null and db.has_item(iid) and db.item_has_tag(iid, "coffee")):
		return "coffee_cup"
	if low.begins_with("flower_") or (db != null and db.has_item(iid) and (db.get_item_category(iid) == "flower" or db.item_has_tag(iid, "flower"))):
		return "flower_bouquet"
	return ""


func get_partner_gift_display_items(
	db: IsleContentDBScript = null,
	max_count: int = MAX_PARTNER_GIFT_DISPLAY,
	vid: String = MANAGER_ID
) -> Array[Dictionary]:
	## Pure read-only helper (G4): returns up to 2 displayable items from Partner's inventory
	## gifted by Clover (`meta["gift_from"] == "clover"`) for upstairs display anchors. Never mutates manager_recipe.
	var out: Array[Dictionary] = []
	var cap := clampi(max_count, 0, MAX_PARTNER_GIFT_DISPLAY)
	if cap <= 0 or not roster.has(vid):
		return out
	var v_rec: Variant = roster.get(vid, {})
	if not (v_rec is Dictionary):
		return out
	var pp := get_partner_pockets() if vid == MANAGER_ID else null
	var inv_v: Variant = pp.slots if pp != null else (v_rec as Dictionary).get("inventory", [])
	if not (inv_v is Array):
		return out

	var candidates: Array[Dictionary] = []
	var inv := inv_v as Array
	for idx in range(inv.size()):
		var entry_v: Variant = inv[idx]
		if not (entry_v is Dictionary):
			continue
		var entry := entry_v as Dictionary
		var iid := String(entry.get("id", "")).strip_edges()
		var meta_v: Variant = entry.get("meta", {})
		if not (meta_v is Dictionary):
			continue
		var meta := meta_v as Dictionary
		if String(meta.get("gift_from", "")).strip_edges().to_lower() != "clover":
			continue
		if not _is_partner_displayable_gift(iid, meta, db):
			continue
		candidates.append({
			"id": iid,
			"variant": String(entry.get("variant", "")),
			"meta": meta.duplicate(true),
			"inventory_idx": idx,
			"_prio": _partner_gift_display_priority(iid, meta, db),
		})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa := int(a.get("_prio", 0))
		var pb := int(b.get("_prio", 0))
		if pa != pb:
			return pa > pb
		return int(a.get("inventory_idx", -1)) > int(b.get("inventory_idx", -1))
	)
	for ci in range(mini(cap, candidates.size())):
		var item_d := (candidates[ci] as Dictionary).duplicate(true)
		item_d.erase("_prio")
		out.append(item_d)
	return out


func get_partner_cozy_handheld_preferences(db: IsleContentDBScript = null, vid: String = MANAGER_ID) -> Array[String]:
	## Pure read-only helper (G4): returns ordered cozy handheld prop IDs ("tea_cup", "coffee_cup",
	## "croissant", "flower_bouquet") matching Clover's gifts in Partner's inventory. Never mutates manager_recipe.
	var prefs: Array[String] = []
	if not roster.has(vid):
		return prefs
	var v_rec: Variant = roster.get(vid, {})
	if not (v_rec is Dictionary):
		return prefs
	var pp_c := get_partner_pockets() if vid == MANAGER_ID else null
	var inv_v: Variant = pp_c.slots if pp_c != null else (v_rec as Dictionary).get("inventory", [])
	if not (inv_v is Array):
		return prefs
	var inv := inv_v as Array
	for idx in range(inv.size() - 1, -1, -1):
		var entry_v: Variant = inv[idx]
		if not (entry_v is Dictionary):
			continue
		var entry := entry_v as Dictionary
		var meta_v: Variant = entry.get("meta", {})
		if not (meta_v is Dictionary):
			continue
		if String((meta_v as Dictionary).get("gift_from", "")).strip_edges().to_lower() != "clover":
			continue
		var prop_id := _cozy_handheld_prop_for_gift(String(entry.get("id", "")), db)
		if not prop_id.is_empty() and not prefs.has(prop_id):
			prefs.append(prop_id)
	return prefs


func get_partner_cozy_handheld_prop(
	db: IsleContentDBScript = null,
	fallback_prop: String = "",
	vid: String = MANAGER_ID
) -> String:
	## Pure read-only helper (G4): picks preferred cozy handheld prop from Clover's gifts (tea/coffee/pastry/flowers),
	## falling back to `fallback_prop` when none are gifted. Never mutates manager_recipe.
	var prefs := get_partner_cozy_handheld_preferences(db, vid)
	if not prefs.is_empty():
		return prefs[0]
	return fallback_prop


func on_day_rollover(db: IsleContentDBScript, tile_map: IsleTileMapScript, world_seed: int, day_key: int) -> Dictionary:
	var summary := {"moved_in": [], "campsite_visitor": ""}
	if db == null or tile_map == null:
		return summary
	last_rollover_day = day_key
	# 1. Finalize any "sold" housing plots into full moved-in villager houses (shared atomic path w/ rollback on failure)!
	var moved_in := settle_pending_sold_plots(tile_map, db, day_key)
	for mvid in moved_in:
		(summary["moved_in"] as Array).append(mvid)

	# 2. Campsite visitor arrival check (20% daily chance once campsite built & unrecruited villagers remain!)
	if bool(campsite.get("built", false)):
		var unrec := get_unrecruited_pool(db)
		if unrec.is_empty():
			campsite["visitor_id"] = ""
		else:
			var rng := IsleRngScript.for_stream(world_seed, "campsite_visitor", day_key)
			var days_since := day_key - int(campsite.get("visitor_day", -10))
			if days_since >= 3 and rng.randf() < (0.28 if days_since < 6 else 0.75):
				var pick := unrec[rng.randi_range(0, unrec.size() - 1)]
				campsite["visitor_id"] = pick
				campsite["visitor_day"] = day_key
				summary["campsite_visitor"] = pick
			else:
				campsite["visitor_id"] = ""
	return summary


func _find_existing_villager_placement(tile_map: IsleTileMapScript, vid: String) -> Vector2i:
	for pv in tile_map.placements.values():
		var pd := pv as Dictionary
		if String(pd.get("kind", "")) in ["villager_tent", "villager_house"] and String(pd.get("npc_id", "")) == vid:
			return Vector2i(int(pd.get("cx", -1)), int(pd.get("cz", -1)))
	return Vector2i(-1, -1)


func _place_villager_building(tile_map: IsleTileMapScript, vid: String, cell: Vector2i, style_idx: int, bw: int = 3, bh: int = 3, on_plaza: bool = false) -> bool:
	if tile_map == null or tile_map.write_fence:
		return false
	# Replace any prior starter tent/house for this villager cleanly
	var to_rm: Array[String] = []
	for pk in tile_map.placements.keys():
		var pd := tile_map.placements[pk] as Dictionary
		if String(pd.get("kind", "")) in ["villager_tent", "villager_house"] and String(pd.get("npc_id", "")) == vid:
			to_rm.append(String(pk))
	var removed_old: Array[Dictionary] = []
	for rm_id in to_rm:
		var old_p := tile_map.remove_placement(rm_id)
		if not old_p.is_empty():
			removed_old.append(old_p)
	var entry := {
		"id": "vhouse_%s" % vid,
		"kind": "villager_house",
		"npc_id": vid,
		"house_style_idx": style_idx,
		"style_idx": style_idx,
		"cx": cell.x,
		"cz": cell.y,
		"w": bw,
		"h": bh,
		"blocking": true,
	}
	if on_plaza:
		entry["on_plaza"] = true
	var added := tile_map.add_placement(entry)
	if not added:
		for old_p in removed_old:
			tile_map.add_placement(old_p)
		return false
	return true


static func is_plaza_cabin_spot(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if tile_map == null or not bool(tile_map.landmarks.get("open_plaza_center", false)):
		return false
	return Vector2i(cx, cz) == tile_map.get_plaza_cabin_cell()


static func can_place_partner_cabin_at(tile_map: IsleTileMapScript, cx: int, cz: int, ignore_pid: String = "", homes_store: Variant = null) -> Dictionary:
	if tile_map == null:
		return {"ok": false, "reason": "missing_map"}
	if is_plaza_cabin_spot(tile_map, cx, cz):
		for dz in range(2):
			for dx in range(2):
				var tx := cx + dx
				var tz := cz + dz
				if not tile_map.in_bounds(tx, tz) or tile_map.get_ground(tx, tz) != IsleTileMapScript.Ground.PLAZA:
					return {"ok": false, "reason": "invalid_plaza_site"}
				var occ := tile_map.get_placement_at(tx, tz)
				if not occ.is_empty() and (ignore_pid.is_empty() or String(occ.get("id", "")) != ignore_pid):
					return {"ok": false, "reason": "plaza_blocked"}
				var grd := tile_map.get_ground_placement_at(tx, tz)
				if not grd.is_empty() and (ignore_pid.is_empty() or String(grd.get("id", "")) != ignore_pid):
					return {"ok": false, "reason": "plaza_blocked"}
		if not tile_map.get_walkable_land(cx, cz + 2) and not tile_map.get_walkable_land(cx + 1, cz + 2):
			return {"ok": false, "reason": "plaza_door_blocked"}
		return {"ok": true, "on_plaza": true, "w": 2, "h": 2, "cell": Vector2i(cx, cz)}
	var base_el := tile_map.get_height(cx, cz)
	var adj_conflicts := IsleHouseBlueprintScript.check_building_adjacency_rules(
		tile_map, Rect2i(cx, cz, 3, 3), base_el, {}, ignore_pid, false, homes_store
	)
	if not adj_conflicts.is_empty():
		var c0 := adj_conflicts[0] as Dictionary
		return {
			"ok": false,
			"reason": String(c0.get("code", "building_too_close")),
			"label": String(c0.get("label", "与邻近建筑过近")),
		}
	if not _can_place_house_at(tile_map, cx, cz, ignore_pid, true):
		for vx_z in range(cz, cz + 3):
			for vx_x in range(cx, cx + 3):
				if tile_map.has_any_voxel_block_in_cell(vx_x, vx_z):
					return {"ok": false, "reason": "has_voxel_blocks", "label": "此处已有砌筑方块，请先拆除"}
		if tile_map.has_low_voxel_block_in_cell(cx + 1, cz + 3):
			return {"ok": false, "reason": "has_voxel_blocks", "label": "此处已有砌筑方块，请先拆除"}
		return {"ok": false, "reason": "invalid_grass_site"}
	return {"ok": true, "on_plaza": false, "w": 3, "h": 3, "cell": Vector2i(cx, cz)}


func place_partner_cabin(tile_map: IsleTileMapScript, pockets: Variant, cx: int, cz: int, is_relocate: bool = false, homes_store: Variant = null) -> Dictionary:
	if not manager_only or tile_map == null or not roster.has(MANAGER_ID):
		return {"ok": false, "reason": "not_manager_mode"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if is_relocate and cabin_pending:
		return {"ok": false, "reason": "cabin_not_placed"}
	if not is_relocate and not cabin_pending:
		return {"ok": false, "reason": "cabin_already_placed"}
	var ignore_pid := house_placement_id(MANAGER_ID) if is_relocate else ""
	var chk := can_place_partner_cabin_at(tile_map, cx, cz, ignore_pid, homes_store)
	if not bool(chk.get("ok", false)):
		return chk
	if not is_relocate:
		if pockets == null or int(pockets.call("count_item", "partner_cabin_kit")) < 1:
			return {"ok": false, "reason": "missing_cabin_kit"}
	var vr := roster[MANAGER_ID] as Dictionary
	var style_idx := int(vr.get("house_style_idx", 0))
	var bw := int(chk.get("w", 3))
	var bh := int(chk.get("h", 3))
	var on_plaza := bool(chk.get("on_plaza", false))
	var cleared := []
	if not on_plaza:
		for x in range(cx, cx + bw):
			for z in range(cz, cz + bh):
				var weed := tile_map.get_any_placement_at(x, z)
				if weed.get("kind") == "weed":
					cleared.append(tile_map.remove_placement(weed.id))
	if not _place_villager_building(tile_map, MANAGER_ID, Vector2i(cx, cz), style_idx, bw, bh, on_plaza):
		for weed in cleared:
			tile_map.add_placement(weed)
		return {"ok": false, "reason": "cabin_placement_failed"}
	if not is_relocate:
		var cr: Dictionary = pockets.call("consume_items", {"partner_cabin_kit": 1}) as Dictionary
		if not bool(cr.get("ok", false)):
			return cr
	var pid := "plot_%s" % MANAGER_ID
	plots[pid] = {"id": pid, "cx": cx, "cz": cz, "state": "occupied", "vid": MANAGER_ID}
	vr["plot_id"] = pid
	vr["house_cell"] = [cx, cz]
	roster[MANAGER_ID] = vr
	cabin_pending = false
	return {"ok": true, "cell": Vector2i(cx, cz), "on_plaza": on_plaza, "w": bw, "h": bh}


static func _can_place_house_at(tile_map: IsleTileMapScript, cx: int, cz: int, ignore_pid: String = "", clear_weeds := false) -> bool:
	for vx_x in range(cx, cx + 3):
		for vx_z in range(cz, cz + 3):
			if tile_map.has_any_voxel_block_in_cell(vx_x, vx_z):
				return false
	if clear_weeds:
		for x in range(cx, cx + 3):
			for z in range(cz, cz + 3):
				var occ := tile_map.get_any_placement_at(x, z)
				if tile_map.get_ground(x, z) != IsleTileMapScript.Ground.GRASS or tile_map.is_runtime_blocked_cell(x, z) or tile_map.is_building_doorway_or_apron_cell(x, z, ignore_pid) or tile_map.is_bridge_or_abutment_cell(x, z) or tile_map.is_ramp_or_approach_cell(x, z):
					return false
				if not occ.is_empty() and occ.id != ignore_pid and (occ.kind != "weed" or occ.get("meta", {}).get("locked", false)):
					return false
	if not tile_map.can_place_footprint(cx, cz, 3, 3, false, clear_weeds, ignore_pid):
		return false
	# Ensure walkable 1-tile front entrance porch at (cx+1, cz+3) and clear apron free of furniture/fences!
	if not tile_map.in_bounds(cx + 1, cz + 3) or not tile_map.get_walkable_land(cx + 1, cz + 3):
		return false
	if tile_map.get_height(cx + 1, cz + 3) != tile_map.get_height(cx, cz):
		return false
	for dx_v in range(3):
		var fp_v := tile_map.get_any_placement_at(cx + dx_v, cz + 3)
		if not fp_v.is_empty() and (ignore_pid.is_empty() or String(fp_v.get("id", "")) != ignore_pid) and bool(fp_v.get("blocking", true)) and String(fp_v.get("kind", "")) in ["furniture", "fence"]:
			return false
	return true


static func find_clear_house_spot(tile_map: IsleTileMapScript, salt: int, require_dock_access := false) -> Vector2i:
	var nav: IsleTileNav = null
	if require_dock_access:
		nav = preload("res://scripts/isle/world/isle_tile_nav.gd").new()
		nav.setup(tile_map)
	var po := tile_map.get_plaza_origin()
	var rng := IsleRngScript.for_stream(202604, "vhouse_spot", salt)
	for rad in [10, 16, 24, 34]:
		for _a in range(60):
			var cx := clampi(po.x + rng.randi_range(-rad, rad), 12, IsleTileMapScript.WIDTH - 16)
			var cz := clampi(po.y + rng.randi_range(-rad, rad), 14, IsleTileMapScript.HEIGHT - 18)
			if _can_place_house_at(tile_map, cx, cz):
				if require_dock_access:
					var route: Dictionary = nav.find_path_cells(tile_map.get_airport_tile(), Vector2i(cx + 1, cz + 3))
					var footprint := Rect2i(cx, cz, 3, 3)
					if not bool(route.get("ok", false)) or (route.get("cells", []) as Array).any(func(c): return footprint.has_point(c)):
						continue
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


static func _find_clear_footprint(tile_map: IsleTileMapScript, w: int, h: int, salt: int) -> Vector2i:
	var po := tile_map.get_plaza_origin()
	var rng := IsleRngScript.for_stream(202604, "campsite_spot", salt)
	for rad in [14, 22, 32]:
		for _a in range(80):
			var cx := clampi(po.x + rng.randi_range(-rad, rad), 12, IsleTileMapScript.WIDTH - 16)
			var cz := clampi(po.y + rng.randi_range(-rad, rad), 14, IsleTileMapScript.HEIGHT - 18)
			if tile_map.can_place_footprint(cx, cz, w, h, false):
				if tile_map.in_bounds(cx + 1, cz + h) and tile_map.get_walkable_land(cx + 1, cz + h):
					return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _read_strict_int_val(raw: Variant, field_name: String, default_val: int) -> int:
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or fv != floor(fv):
			_import_errors.append("non_integer_%s" % field_name)
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % field_name)
	return default_val


func document(cid: String) -> Dictionary:
	if _residents_store != null and _residents_store.has_method("get_resident"):
		var st: Variant = _residents_store.call("get_resident", cid)
		if st != null:
			var doc_v: Variant = st.get("document")
			if doc_v is Dictionary and not (doc_v as Dictionary).is_empty():
				return (doc_v as Dictionary).duplicate(true)
			return {"text": EMPTY_DOCUMENT, "revision": 0}
	return documents.get(cid, {"text": EMPTY_DOCUMENT, "revision": 0}).duplicate(true)


func write_document(cid: String, text: String, expected: int) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	var valid_cid := key in ["clover", MANAGER_ID]
	if not valid_cid and _residents_store != null and _residents_store.has_method("has_resident"):
		valid_cid = bool(_residents_store.call("has_resident", key))
	if not manager_only or not valid_cid or text.length() > DOCUMENT_LIMIT:
		return {"ok": false, "reason": "invalid_document"}
	if int(document(key).revision) != expected:
		return {"ok": false, "reason": "document_changed"}
	var next_doc := {"text": text, "revision": expected + 1}
	if _residents_store != null and _residents_store.has_method("get_resident"):
		var st: Variant = _residents_store.call("get_resident", key)
		if st != null:
			st.document = next_doc
			return {"ok": true, "revision": expected + 1}
	documents[key] = next_doc
	return {"ok": true, "revision": expected + 1}


func to_dict() -> Dictionary:
	var life_out: Dictionary = {}
	if manager_only:
		life_out = life.to_journal_dict() if _residents_store != null else life.to_dict()
	return {
		"_v": 1,
		"manager_only": manager_only,
		"cabin_pending": cabin_pending,
		"documents": {} if _residents_store != null else documents.duplicate(true),
		"manager_recipe": manager_recipe.duplicate(true),
		"manager_name": manager_name,
		"partner_preset": partner_preset,
		"cabin": cabin.to_dict() if manager_only else {},
		"life": life_out,
		"roster": roster.duplicate(true),
		"plots": plots.duplicate(true),
		"campsite": campsite.duplicate(true),
		"unlocked_reactions": unlocked_reactions.duplicate(),
		"equipped_reactions": equipped_reactions.duplicate(),
		"last_rollover_day": last_rollover_day,
		"next_join_seq": next_join_seq,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	manager_only = bool(d.get("manager_only", false))
	cabin_pending = bool(d.get("cabin_pending", false)) if manager_only else false
	if manager_only:
		manager_name = String(d.get("manager_name", ""))
		partner_preset = String(d.get("partner_preset", ""))
		if d.get("manager_recipe") is Dictionary:
			manager_recipe = preload("res://scripts/valley_character_maker.gd").read_recipe(d.manager_recipe)
			if not d.manager_recipe.is_empty() and manager_recipe.is_empty():
				_import_errors.append("invalid_manager_recipe")
		if d.has("documents"):
			if d.get("documents") is Dictionary:
				documents = (d["documents"] as Dictionary).duplicate(true)
			else:
				_import_errors.append("invalid_documents_type")
		if d.has("life"):
			var life_in: Variant = d["life"]
			if _residents_store != null and life_in is Dictionary:
				var ld := life_in as Dictionary
				if ld.has("fullness") or ld.has("energy") or ld.has("mode") or ld.has("sleep_at") or ld.has("home_rest") or ld.has("bed"):
					_import_errors.append("legacy_life_body_in_v9")
			if not life.restore(life_in):
				_import_errors.append("invalid_daily_life")
		if d.has("cabin"):
			cabin.from_dict(d.cabin if d.cabin is Dictionary else {})
	var max_seq := 0
	var r_in: Variant = d.get("roster", {})
	if r_in is Dictionary:
		for k in (r_in as Dictionary).keys():
			if (r_in as Dictionary)[k] is Dictionary:
				var vr := ((r_in as Dictionary)[k] as Dictionary).duplicate(true)
				if manager_only:
					vr.erase("friendship")
				else:
					vr["friendship"] = clampi(int(vr.get("friendship", FRIENDSHIP_START)), 0, FRIENDSHIP_MAX)
				if vr.has("joined_day"):
					vr["joined_day"] = _read_strict_int_val(vr["joined_day"], "joined_day", -1)
				else:
					vr["joined_day"] = 0
				if vr.has("joined_seq"):
					vr["joined_seq"] = _read_strict_int_val(vr["joined_seq"], "joined_seq", -1)
				else:
					vr["joined_seq"] = 0
				max_seq = maxi(max_seq, int(vr["joined_seq"]))
				roster[String(k)] = vr
	var p_in: Variant = d.get("plots", {})
	if p_in is Dictionary:
		for k in (p_in as Dictionary).keys():
			if (p_in as Dictionary)[k] is Dictionary:
				plots[String(k)] = ((p_in as Dictionary)[k] as Dictionary).duplicate(true)
	if d.get("campsite") is Dictionary:
		campsite = (d["campsite"] as Dictionary).duplicate(true)
	var ur: Variant = d.get("unlocked_reactions", [])
	if ur is Array and not (ur as Array).is_empty():
		unlocked_reactions.clear()
		for rv in (ur as Array):
			unlocked_reactions.append(String(rv))
	var er: Variant = d.get("equipped_reactions", [])
	if er is Array and (er as Array).size() == 8:
		equipped_reactions.clear()
		for rv in (er as Array):
			equipped_reactions.append(String(rv))
	last_rollover_day = int(d.get("last_rollover_day", -1))
	if d.has("next_join_seq"):
		next_join_seq = _read_strict_int_val(d["next_join_seq"], "next_join_seq", 0)
	else:
		next_join_seq = maxi(1, max_seq + 1)


static func _parse_strict_grid_coord(d: Dictionary, key: String, max_excl: int) -> Dictionary:
	if not d.has(key):
		return {"ok": false, "val": -1}
	var raw: Variant = d[key]
	var iv := -1
	if raw is int:
		iv = int(raw)
	elif raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or fv != floor(fv):
			return {"ok": false, "val": -1}
		iv = int(fv)
	else:
		return {"ok": false, "val": -1}
	if iv < 0 or iv >= max_excl:
		return {"ok": false, "val": -1}
	return {"ok": true, "val": iv}


static func _parse_strict_house_cell(raw_arr: Variant) -> Dictionary:
	if not (raw_arr is Array) or (raw_arr as Array).size() != 2:
		return {"ok": false, "cell": Vector2i(-1, -1)}
	var arr := raw_arr as Array
	var xs := _parse_strict_grid_coord({"v": arr[0]}, "v", IsleTileMapScript.WIDTH)
	var zs := _parse_strict_grid_coord({"v": arr[1]}, "v", IsleTileMapScript.HEIGHT)
	if not bool(xs["ok"]) or not bool(zs["ok"]):
		return {"ok": false, "cell": Vector2i(-1, -1)}
	return {"ok": true, "cell": Vector2i(int(xs["val"]), int(zs["val"]))}


func validate_state(clock_ref: Variant = null, tile_map_ref: Variant = null) -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if roster.size() > MAX_VILLAGERS:
		errs.append("villagers_exceed_max_10")
	if next_join_seq < 1:
		errs.append("invalid_next_join_seq")
	var hw_dk := int(clock_ref.get("high_water_day_key")) if (clock_ref != null and clock_ref.get("high_water_day_key") != null) else -1
	var tm_houses_by_vid: Dictionary = {}
	var tm_plots_by_pid: Dictionary = {}
	if tile_map_ref != null and tile_map_ref.get("placements") is Dictionary:
		for pv in (tile_map_ref.get("placements") as Dictionary).values():
			var pd := pv as Dictionary
			var pkind := String(pd.get("kind", ""))
			if pkind == "villager_house":
				var hvid := String(pd.get("npc_id", ""))
				var hcx := _parse_strict_grid_coord(pd, "cx", IsleTileMapScript.WIDTH)
				var hcz := _parse_strict_grid_coord(pd, "cz", IsleTileMapScript.HEIGHT)
				if hvid.is_empty() or tm_houses_by_vid.has(hvid):
					errs.append("invalid_or_duplicate_villager_house_%s" % hvid)
				elif not bool(hcx["ok"]) or not bool(hcz["ok"]):
					errs.append("invalid_villager_house_coords_%s" % hvid)
				else:
					tm_houses_by_vid[hvid] = Vector2i(int(hcx["val"]), int(hcz["val"]))
			elif pkind == "housing_plot":
				var ppid := String(pd.get("plot_id", ""))
				var pcx_m := _parse_strict_grid_coord(pd, "cx", IsleTileMapScript.WIDTH)
				var pcz_m := _parse_strict_grid_coord(pd, "cz", IsleTileMapScript.HEIGHT)
				if ppid.is_empty() or tm_plots_by_pid.has(ppid):
					errs.append("invalid_or_duplicate_housing_plot_%s" % ppid)
				elif not bool(pcx_m["ok"]) or not bool(pcz_m["ok"]):
					errs.append("invalid_housing_plot_coords_%s" % ppid)
				else:
					tm_plots_by_pid[ppid] = Vector2i(int(pcx_m["val"]), int(pcz_m["val"]))
	var villagers_active := bool(campsite.get("built", false)) or not roster.is_empty() or not plots.is_empty() or not tm_houses_by_vid.is_empty() or not tm_plots_by_pid.is_empty()
	if manager_only:
		if not cabin.valid():
			errs.append("invalid_cabin")
		if _residents_store != null:
			if not documents.is_empty():
				errs.append("legacy_documents_in_v9")
			if roster.has(MANAGER_ID) and roster[MANAGER_ID] is Dictionary:
				var p_inv_v: Variant = (roster[MANAGER_ID] as Dictionary).get("inventory", [])
				if not (p_inv_v is Array) or not (p_inv_v as Array).is_empty():
					errs.append("legacy_partner_inventory_in_v9")
		for cid in documents:
			var doc: Variant = documents[cid]
			if cid not in ["clover", MANAGER_ID] or not doc is Dictionary or not doc.get("text") is String or doc.text.length() > DOCUMENT_LIMIT or int(doc.get("revision", 0)) < 1:
				errs.append("invalid_resident_document")
		if cabin_pending:
			if not roster.has(MANAGER_ID) or roster.size() != 1 or not plots.is_empty() or bool(campsite.get("built", false)) or not tm_houses_by_vid.is_empty():
				errs.append("invalid_manager_pending_cabin")
		elif not roster.has(MANAGER_ID) or roster.size() != 1 or plots.size() != 1 or bool(campsite.get("built", false)):
			errs.append("invalid_manager_roster")
	elif villagers_active:
		for req_starter in ["starter_uchi", "starter_jock"]:
			if not roster.has(req_starter):
				errs.append("missing_starter_villager_%s" % req_starter)
	var seen_plot_vids: Dictionary = {}
	var valid_plot_cells: Dictionary = {}
	for pk in plots.keys():
		var pks := String(pk)
		var pd := plots[pk] as Dictionary
		var pst := String(pd.get("state", ""))
		var pvid := String(pd.get("vid", ""))
		var pcx_d := _parse_strict_grid_coord(pd, "cx", IsleTileMapScript.WIDTH)
		var pcz_d := _parse_strict_grid_coord(pd, "cz", IsleTileMapScript.HEIGHT)
		var p_coords_ok := bool(pcx_d["ok"]) and bool(pcz_d["ok"])
		if not p_coords_ok:
			errs.append("invalid_plot_coords_%s" % pks)
		var pcell := Vector2i(int(pcx_d["val"]), int(pcz_d["val"]))
		if p_coords_ok:
			valid_plot_cells[pks] = pcell
		if pst == "occupied":
			if pvid.is_empty() or seen_plot_vids.has(pvid) or not roster.has(pvid):
				errs.append("orphan_occupied_plot_%s" % pks)
			else:
				seen_plot_vids[pvid] = pks
				var rv_p := roster[pvid] as Dictionary
				var hc_parsed := _parse_strict_house_cell(rv_p.get("house_cell", null))
				if String(rv_p.get("plot_id", "")) != pks or not p_coords_ok or not bool(hc_parsed["ok"]) or (hc_parsed["cell"] as Vector2i) != pcell:
					errs.append("plot_roster_mismatch_%s" % pks)
			if tile_map_ref != null and tm_plots_by_pid.has(pks):
				errs.append("occupied_plot_still_has_housing_plot_%s" % pks)
		elif pst == "sold":
			if pvid.is_empty() or seen_plot_vids.has(pvid) or roster.has(pvid):
				errs.append("invalid_sold_plot_%s" % pks)
			else:
				seen_plot_vids[pvid] = pks
			if tile_map_ref != null:
				if not p_coords_ok or not tm_plots_by_pid.has(pks) or (tm_plots_by_pid[pks] as Vector2i) != pcell:
					errs.append("housing_plot_mismatch_%s" % pks)
		elif pst == "empty":
			if not pvid.is_empty():
				errs.append("empty_plot_has_vid_%s" % pks)
			if tile_map_ref != null:
				if not p_coords_ok or not tm_plots_by_pid.has(pks) or (tm_plots_by_pid[pks] as Vector2i) != pcell:
					errs.append("housing_plot_mismatch_%s" % pks)
		else:
			errs.append("invalid_plot_state_%s" % pks)
	if tile_map_ref != null and villagers_active:
		for ppid in tm_plots_by_pid.keys():
			var pps := String(ppid)
			if not plots.has(pps):
				errs.append("orphan_housing_plot_%s" % pps)
			else:
				var prd := plots[pps] as Dictionary
				var pst_r := String(prd.get("state", ""))
				if not (pst_r in ["empty", "sold"]) or not valid_plot_cells.has(pps) or (valid_plot_cells[pps] as Vector2i) != (tm_plots_by_pid[pps] as Vector2i):
					errs.append("housing_plot_mismatch_%s" % pps)
	var seen_pos_seqs: Dictionary = {}
	var seq_pairs: Array[Array] = []
	for k in roster.keys():
		var sk := String(k)
		var v := roster[k] as Dictionary
		var f := int(v.get("friendship", 0))
		if f < 0 or f > FRIENDSHIP_MAX:
			errs.append("invalid_villager_friendship")
		var jd := int(v.get("joined_day", 0))
		var js := int(v.get("joined_seq", 0))
		if jd < 0 or jd > 55000:
			errs.append("invalid_joined_day_%s" % sk)
		if js < 0 or js >= next_join_seq:
			errs.append("invalid_joined_seq_%s" % sk)
		if sk in ["starter_uchi", "starter_jock"]:
			if jd != 0 or js != 0:
				errs.append("forged_starter_join_meta_%s" % sk)
		else:
			if js > 0:
				if seen_pos_seqs.has(js):
					errs.append("duplicate_joined_seq")
				seen_pos_seqs[js] = true
				seq_pairs.append([js, jd])
		if hw_dk >= 18260 and jd > hw_dk:
			errs.append("future_joined_day_%s" % sk)
		var is_pending_manager := (manager_only and cabin_pending and sk == MANAGER_ID)
		var hc_v_parsed := _parse_strict_house_cell(v.get("house_cell", null))
		if is_pending_manager:
			var raw_hc: Variant = v.get("house_cell", null)
			if not (raw_hc is Array) or (raw_hc as Array).size() != 2 or int((raw_hc as Array)[0]) != -1 or int((raw_hc as Array)[1]) != -1:
				errs.append("invalid_pending_manager_house_cell")
			if not String(v.get("plot_id", "")).is_empty():
				errs.append("unexpected_pending_manager_plot")
			if tile_map_ref != null and tm_houses_by_vid.has(sk):
				errs.append("unexpected_pending_manager_house_placement")
		else:
			if not bool(hc_v_parsed["ok"]):
				errs.append("invalid_villager_house_cell_%s" % sk)
			var v_pid := String(v.get("plot_id", ""))
			if v_pid.is_empty() or not plots.has(v_pid):
				errs.append("missing_plot_for_villager_%s" % sk)
			else:
				var p_ref := plots[v_pid] as Dictionary
				if String(p_ref.get("state", "")) != "occupied" or String(p_ref.get("vid", "")) != sk:
					errs.append("roster_plot_mismatch_%s" % sk)
			if tile_map_ref != null and villagers_active:
				if not tm_houses_by_vid.has(sk):
					errs.append("missing_villager_house_%s" % sk)
				elif not bool(hc_v_parsed["ok"]) or (hc_v_parsed["cell"] as Vector2i) != (tm_houses_by_vid[sk] as Vector2i):
					errs.append("villager_house_coord_mismatch_%s" % sk)
	if tile_map_ref != null and villagers_active:
		for hvid in tm_houses_by_vid.keys():
			if not roster.has(String(hvid)):
				errs.append("orphan_villager_house_%s" % String(hvid))
	seq_pairs.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	for si in range(1, seq_pairs.size()):
		if int(seq_pairs[si][1]) < int(seq_pairs[si - 1][1]):
			errs.append("non_monotonic_joined_day_seq")
			break
	return errs
