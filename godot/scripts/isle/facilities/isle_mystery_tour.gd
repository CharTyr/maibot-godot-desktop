extends RefCounted
class_name IsleMysteryTour
## Airport Nook Miles Ticket (NMT) Excursion Controller (module "mystery_tour").
## Opus Invariant #1:
##   - NEVER reassigns kernel.tile_map or session's tile_map module!
##   - Sets main_tile_map.write_fence = true for the entire excursion duration
##   - Captures canonical_checksum(main_tile_map.to_dict()) + snapshot on departure,
##     and verifies exact checksum identity on return (auto-restores snapshot on any discrepancy!)
##   - NEVER sets session.is_ephemeral_scene = true (pockets, wallet, critterpedia, villager recruits commit cleanly!)

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")


static func _tour_gen_script() -> Script:
	return load("res://scripts/isle/world/isle_tour_island_gen.gd") as Script

const VALID_ARCHETYPES: Array[String] = [
	"sister_fruit", "bamboo_grove", "money_rock_isle", "tarantula_atoll",
	"coastal_reef_isle", "pine_mist_lake_isle", "alpine_lake_isle",
]

const TOUR_CRATE_CAPACITY: int = 12
const TOUR_TICKET_ITEM_ID: String = "nook_miles_ticket"
const TOUR_TICKET_MILES_COST: int = 1200
const TOUR_TICKET_SELL_PRICE: int = 0
const PARTNER_ACTOR_ID: String = "starter_uchi"

# Persisted state (tiny!)
var tours_taken: int = 0
var last_tour_day: int = -1
var last_archetype: String = ""
var _import_errors: Array[String] = []

# Ephemeral runtime excursion state (NEVER saved — crash returns safely to Airport!)
var is_active: bool = false
var tour_map: IsleTileMapScript = null
var tour_nav: IsleTileNavScript = null
var tour_info: Dictionary = {}
var tour_crate: Array[Dictionary] = [] # Partner's ephemeral camp crate (<= 12 slots at partner_cell)
var active_phenomenon: String = "none"
var active_route_id: String = ""
var pending_charted_route: Dictionary = {}
var last_return_write_fence_ok: bool = false
var _departure_checksum: String = ""
var _departure_snapshot: Dictionary = {}
var _main_tile_map: IsleTileMapScript = null
var _tour_base_terrain_rev: int = -1
var tour_cleared_ambient_flora: Dictionary = {}
var tour_ambient_flora_revision: int = 0


func reset_fresh(_seed: int = 0) -> void:
	tours_taken = 0
	last_tour_day = -1
	last_archetype = ""
	_import_errors.clear()
	_clear_runtime(true)


func _clear_runtime(clear_crate: bool = true) -> void:
	if _main_tile_map != null:
		_main_tile_map.write_fence = false
	is_active = false
	tour_map = null
	tour_nav = null
	tour_info = {}
	active_phenomenon = "none"
	active_route_id = ""
	pending_charted_route = {}
	if clear_crate:
		tour_crate.clear()
		last_return_write_fence_ok = false
	_departure_checksum = ""
	_departure_snapshot = {}
	_main_tile_map = null
	_tour_base_terrain_rev = -1
	tour_cleared_ambient_flora.clear()
	tour_ambient_flora_revision = 0


static func _fast_tile_map_digest(tm: IsleTileMapScript) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(tm.ground_arr)
	hc.update(tm.height_arr)
	hc.update(tm.path_arr)
	hc.update(tm.chamfer_arr)
	var meta_cs := IsleSaveScript.canonical_checksum({
		"layout_id": tm.layout_id,
		"island_name": tm.island_name,
		"hemisphere": tm.hemisphere,
		"native_fruit": tm.native_fruit,
		"native_flower": tm.native_flower,
		"terrain_revision": tm.terrain_revision,
		"ramps": tm.ramps,
		"bridges": tm.bridges,
		"placements": tm.placements,
		"landmarks": tm.landmarks,
	})
	hc.update(meta_cs.to_utf8_buffer())
	return hc.finish().hex_encode()


static func _capture_main_snapshot(tm: IsleTileMapScript) -> Dictionary:
	return {
		"layout_id": tm.layout_id,
		"island_name": tm.island_name,
		"hemisphere": tm.hemisphere,
		"native_fruit": tm.native_fruit,
		"native_flower": tm.native_flower,
		"terrain_revision": tm.terrain_revision,
		"ground_arr": tm.ground_arr.duplicate(),
		"height_arr": tm.height_arr.duplicate(),
		"path_arr": tm.path_arr.duplicate(),
		"chamfer_arr": tm.chamfer_arr.duplicate(),
		"ramps": tm.ramps.duplicate(true),
		"bridges": tm.bridges.duplicate(true),
		"placements": tm.placements.duplicate(true),
		"landmarks": tm.landmarks.duplicate(true),
	}


static func _restore_main_snapshot(tm: IsleTileMapScript, snap: Dictionary) -> void:
	if tm == null or snap.is_empty():
		return
	tm.layout_id = int(snap.get("layout_id", 0))
	tm.island_name = String(snap.get("island_name", "MaiValley"))
	tm.hemisphere = String(snap.get("hemisphere", "north"))
	tm.native_fruit = String(snap.get("native_fruit", "apple"))
	tm.native_flower = String(snap.get("native_flower", "cosmos"))
	tm.terrain_revision = int(snap.get("terrain_revision", 0))
	tm.ground_arr = (snap["ground_arr"] as PackedByteArray).duplicate()
	tm.height_arr = (snap["height_arr"] as PackedByteArray).duplicate()
	tm.path_arr = (snap["path_arr"] as PackedByteArray).duplicate()
	tm.chamfer_arr = (snap["chamfer_arr"] as PackedByteArray).duplicate()
	tm.ramps = (snap["ramps"] as Dictionary).duplicate(true)
	tm.bridges = (snap["bridges"] as Dictionary).duplicate(true)
	tm.placements = (snap["placements"] as Dictionary).duplicate(true)
	tm.landmarks = (snap["landmarks"] as Dictionary).duplicate(true)
	tm._rebuild_bridge_index()
	tm.rebuild_placement_indices()
	tm._mark_all_nav_dirty()


static func _is_valid_archetype_id(aid: String, db: IsleContentDBScript = null) -> bool:
	if VALID_ARCHETYPES.has(aid):
		return true
	if db != null:
		for av in db.mystery_archetypes:
			if av is Dictionary and String((av as Dictionary).get("id", "")) == aid:
				return true
	return false


static func build_daily_charted_routes(day_key: int, world_seed: int, home_is_lake: bool) -> Array[Dictionary]:
	## Generates 3 deterministic daily charted routes keyed to sim day (G7):
	##   (0) Opposite-Biome: coastal_reef_isle for Lake saves / alpine_lake_isle for Ocean saves
	##   (1) Phenomenon Modifier: rain / meteor / rare_flora / fog
	##   (2) Uncharted Random: weighted random archetype & independent biome roll
	## Uniform cost across all 3 routes: 1x nook_miles_ticket (1,200 印记, sell_price = 0).
	var tour_gen := _tour_gen_script()
	var routes: Array[Dictionary] = []
	var dk := maxi(0, day_key)

	# Route 0: Opposite-Biome Expedition
	var opp_arch := "coastal_reef_isle" if home_is_lake else "alpine_lake_isle"
	var opp_biome := "island" if home_is_lake else "lake"
	var opp_is_lake := (opp_biome == "lake")
	routes.append({
		"route_id": "opposite_biome",
		"route_kind": "opposite_biome",
		"day_key": dk,
		"slot_label_zh": "异地貌航线",
		"title_zh": String(tour_gen.call("archetype_display_name", opp_arch, opp_is_lake)),
		"archetype_id": opp_arch,
		"biome": opp_biome,
		"is_lake": opp_is_lake,
		"biome_label_zh": "淡水湖洲" if opp_is_lake else "海岛潜游",
		"phenomenon": "none",
		"phenomenon_label_zh": "松岚澄湖" if opp_is_lake else "借用潜水服",
		"preview_chips": ["淡水湖洲", "松岚菌菇"] if opp_is_lake else ["海岛潜游", "借用潜水服"],
		"desc_zh": "直抵群松环抱的淡水高山湖洲，可寻获菌菇野莓与湖区特产鱼虫。" if opp_is_lake else "直达碧海珊瑚礁浅滩，码头备有免费借用潜水服，可下海潜游寻贝。",
		"icon": "leaf" if opp_is_lake else "snorkel",
		"allow_tour_swim": not opp_is_lake,
		"has_snorkel_rack": not opp_is_lake,
		"ticket_item_id": TOUR_TICKET_ITEM_ID,
		"ticket_cost": 1,
		"ticket_miles_cost": TOUR_TICKET_MILES_COST,
		"ticket_sell_price": TOUR_TICKET_SELL_PRICE,
	})

	# Route 1: Daily Phenomenon Modifier Route (rain / meteor / rare_flora / fog)
	var prng := IsleRngScript.for_stream(world_seed, "daily_charted_phenomenon_v1", dk * 173 + 29)
	var daily_phen: Array = tour_gen.get("DAILY_PHENOMENA") as Array
	var phen_idx := prng.randi_range(0, daily_phen.size() - 1)
	var phen_id: String = String(daily_phen[phen_idx])
	var phen_def: Dictionary = tour_gen.call("get_phenomenon_def", phen_id) as Dictionary
	var phen_pool: Array[String] = []
	match phen_id:
		"rare_flora":
			phen_pool = ["sister_fruit", "bamboo_grove"]
		"fog":
			phen_pool = ["alpine_lake_isle", "bamboo_grove", "sister_fruit"]
		"meteor":
			phen_pool = ["tarantula_atoll", "coastal_reef_isle", "money_rock_isle"]
		_: # "rain"
			phen_pool = ["sister_fruit", "bamboo_grove", "coastal_reef_isle", "alpine_lake_isle"]
	var phen_arch: String = phen_pool[prng.randi_range(0, phen_pool.size() - 1)]
	var phen_biome: String = String(tour_gen.call("resolve_tour_biome", phen_arch, world_seed + dk * 41, 1))
	var phen_is_lake := (phen_biome == "lake")
	var phen_lbl := String(phen_def.get("label_zh", "特殊天象"))
	var phen_biome_lbl := "淡水湖洲" if phen_is_lake else "海岛秘境"
	routes.append({
		"route_id": "phenomenon",
		"route_kind": "phenomenon",
		"day_key": dk,
		"slot_label_zh": "天象异变",
		"title_zh": String(tour_gen.call("archetype_display_name", phen_arch, phen_is_lake)),
		"archetype_id": phen_arch,
		"biome": phen_biome,
		"is_lake": phen_is_lake,
		"biome_label_zh": phen_biome_lbl,
		"phenomenon": phen_id,
		"phenomenon_label_zh": phen_lbl,
		"preview_chips": [phen_biome_lbl, phen_lbl],
		"desc_zh": String(phen_def.get("desc_zh", "今日秘境天象独特，探索收获更丰富。")),
		"icon": String(phen_def.get("icon", "sparkle")),
		"allow_tour_swim": not phen_is_lake,
		"has_snorkel_rack": not phen_is_lake,
		"ticket_item_id": TOUR_TICKET_ITEM_ID,
		"ticket_cost": 1,
		"ticket_miles_cost": TOUR_TICKET_MILES_COST,
		"ticket_sell_price": TOUR_TICKET_SELL_PRICE,
	})

	# Route 2: Uncharted Random Expedition
	routes.append({
		"route_id": "uncharted",
		"route_kind": "uncharted",
		"day_key": dk,
		"slot_label_zh": "未知航线",
		"title_zh": "随机无人秘境",
		"archetype_id": "",
		"biome": "",
		"is_lake": false,
		"biome_label_zh": "随机地貌",
		"phenomenon": "none",
		"phenomenon_label_zh": "未知惊喜",
		"preview_chips": ["随机地貌", "金矿·果林·竹林"],
		"desc_zh": "随风驶向未测绘的外围秘境，可能邂逅姊妹果林、金矿环湖或星夜秘洲。",
		"icon": "question",
		"allow_tour_swim": false,
		"has_snorkel_rack": false,
		"ticket_item_id": TOUR_TICKET_ITEM_ID,
		"ticket_cost": 1,
		"ticket_miles_cost": TOUR_TICKET_MILES_COST,
		"ticket_sell_price": TOUR_TICKET_SELL_PRICE,
	})
	return routes


func get_daily_charted_routes(day_key: int, world_seed: int, home_is_lake: bool) -> Array[Dictionary]:
	return build_daily_charted_routes(day_key, world_seed, home_is_lake)


func depart_on_charted_route(
	route: Dictionary,
	main_tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	villagers: IsleVillagersScript,
	db: IsleContentDBScript,
	native_fruit: String,
	day_key: int,
	world_seed: int,
	nook_miles: IsleNookMilesScript = null,
	defer_runtime: bool = false
) -> Dictionary:
	var r_arch := String(route.get("archetype_id", ""))
	var r_biome := String(route.get("biome", ""))
	var r_phen := String(route.get("phenomenon", "none"))
	var r_id := String(route.get("route_id", ""))
	pending_charted_route = {}
	return depart_with_ticket(
		main_tile_map, pockets, villagers, db, native_fruit, day_key, world_seed,
		nook_miles, r_arch, defer_runtime, r_biome, r_phen, r_id
	)


func depart_with_ticket(
	main_tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	villagers: IsleVillagersScript,
	db: IsleContentDBScript,
	native_fruit: String,
	day_key: int,
	world_seed: int,
	nook_miles: IsleNookMilesScript = null,
	force_archetype: String = "",
	defer_runtime: bool = false,
	force_biome: String = "",
	phenomenon: String = "",
	route_id: String = ""
) -> Dictionary:
	## Called inside session.commit_op to consume 1 nook_miles_ticket atomically!
	if is_active:
		return {"ok": false, "reason": "already_on_tour"}
	if main_tile_map == null or pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	if pockets.count_item(TOUR_TICKET_ITEM_ID) < 1:
		return {"ok": false, "reason": "need_nook_miles_ticket"}

	# Consume any route chosen via IsleAirportModal when caller did not override explicitly.
	var eff_force_arch := force_archetype
	var eff_force_biome := force_biome
	var eff_phen := phenomenon
	var eff_route_id := route_id
	if eff_force_arch.is_empty() and eff_force_biome.is_empty() and eff_phen.is_empty() and eff_route_id.is_empty() and not pending_charted_route.is_empty():
		var pr := pending_charted_route.duplicate(true)
		pending_charted_route = {}
		eff_force_arch = String(pr.get("archetype_id", ""))
		eff_force_biome = String(pr.get("biome", ""))
		eff_phen = String(pr.get("phenomenon", ""))
		eff_route_id = String(pr.get("route_id", ""))

	var cons_r := pockets.consume_items({TOUR_TICKET_ITEM_ID: 1})
	if not bool(cons_r.get("ok", false)):
		return cons_r
	tours_taken += 1
	last_tour_day = day_key
	if nook_miles != null:
		nook_miles.record_stat("mystery_tours_taken", 1)

	# Pick archetype deterministically from weighted table (normalize unknown force_archetype to default "sister_fruit")
	var aid := ""
	if not eff_force_arch.is_empty():
		aid = eff_force_arch if _is_valid_archetype_id(eff_force_arch, db) else "sister_fruit"
	if aid.is_empty():
		var pool := db.mystery_archetypes
		var from_lake := main_tile_map.is_lake()
		var rng := IsleRngScript.for_stream(world_seed, "mystery_tour_pick", tours_taken * 131 + day_key)
		var total_w := 0
		for a_v in pool:
			var ad_w := a_v as Dictionary
			var aid_w := String(ad_w.get("id", ""))
			var w_i := maxi(1, int(ad_w.get("weight", 10)))
			if from_lake and aid_w == "coastal_reef_isle":
				w_i = 42
			elif from_lake and (aid_w == "pine_mist_lake_isle" or aid_w == "alpine_lake_isle"):
				w_i = 6
			elif (not from_lake) and (aid_w == "pine_mist_lake_isle" or aid_w == "alpine_lake_isle"):
				w_i = 38
			total_w += w_i
		var roll := rng.randi_range(0, maxi(0, total_w - 1))
		var acc := 0
		aid = "sister_fruit"
		for a_v in pool:
			var ad := a_v as Dictionary
			var aid_j := String(ad.get("id", ""))
			var w_j := maxi(1, int(ad.get("weight", 10)))
			if from_lake and aid_j == "coastal_reef_isle":
				w_j = 42
			elif from_lake and (aid_j == "pine_mist_lake_isle" or aid_j == "alpine_lake_isle"):
				w_j = 6
			elif (not from_lake) and (aid_j == "pine_mist_lake_isle" or aid_j == "alpine_lake_isle"):
				w_j = 38
			acc += w_j
			if roll < acc:
				aid = aid_j if not aid_j.is_empty() else "sister_fruit"
				break
	last_archetype = aid

	# Spawn a recruitable villager ONLY if main island has an empty plot & < 10 villagers!
	var recruit_vid := ""
	if villagers != null and villagers.has_empty_plot() and villagers.get_villager_count() < IsleVillagersScript.MAX_VILLAGERS:
		var cand := villagers.get_unrecruited_pool(db)
		if not cand.is_empty():
			var rng_v := IsleRngScript.for_stream(world_seed, "tour_recruit", tours_taken * 71 + day_key)
			recruit_vid = cand[rng_v.randi_range(0, cand.size() - 1)]

	# Note: When defer_runtime=true (Kernel transactional path), do NOT activate tour_map or write_fence
	# until AFTER session.commit_op persists cleanly to disk (prevents P1-02 leaked runtime state on save fail!).
	var norm_phen: String = String(_tour_gen_script().call("normalize_phenomenon", eff_phen))
	var plan := {
		"ok": true,
		"archetype_id": aid,
		"force_biome": eff_force_biome,
		"phenomenon": norm_phen,
		"route_id": eff_route_id,
		"recruit_vid": recruit_vid,
		"tour_seed": world_seed + tours_taken * 997,
		"native_fruit": native_fruit,
	}
	if not defer_runtime:
		return activate_tour_runtime(main_tile_map, plan)
	return plan


func activate_tour_runtime(main_tile_map: IsleTileMapScript, plan: Dictionary) -> Dictionary:
	if is_active:
		return {"ok": false, "reason": "already_on_tour"}
	if main_tile_map == null or not bool(plan.get("ok", false)):
		return {"ok": false, "reason": "invalid_tour_plan"}
	var raw_aid := String(plan.get("archetype_id", "sister_fruit"))
	var aid := raw_aid if _is_valid_archetype_id(raw_aid) else "sister_fruit"
	var fb := String(plan.get("force_biome", ""))
	var tour_gen := _tour_gen_script()
	var phen: String = String(tour_gen.call("normalize_phenomenon", String(plan.get("phenomenon", "none"))))
	var rid := String(plan.get("route_id", ""))
	var recruit_vid := String(plan.get("recruit_vid", ""))
	var t_seed := int(plan.get("tour_seed", 101))
	var n_fruit := String(plan.get("native_fruit", "fruit_apple"))
	_main_tile_map = main_tile_map
	_departure_snapshot = _capture_main_snapshot(main_tile_map)
	_departure_checksum = _fast_tile_map_digest(main_tile_map)
	main_tile_map.write_fence = true
	tour_crate.clear()
	last_return_write_fence_ok = false
	active_phenomenon = phen
	active_route_id = rid

	tour_info = tour_gen.call("generate_tour_island", aid, t_seed, n_fruit, recruit_vid, maxi(1, tours_taken), fb, phen) as Dictionary
	tour_map = tour_info["tile_map"] as IsleTileMapScript
	_tour_base_terrain_rev = tour_map.terrain_revision
	tour_nav = IsleTileNavScript.new()
	tour_nav.setup(tour_map)
	is_active = true
	var is_lake_now := bool(tour_info.get("is_lake", tour_map.is_lake()))
	return {
		"ok": true,
		"archetype_id": aid,
		"route_id": rid,
		"phenomenon": phen,
		"biome": String(tour_info.get("biome", "lake" if is_lake_now else "island")),
		"is_lake": is_lake_now,
		"allow_tour_swim": not is_lake_now,
		"island_name": String(tour_info.get("name", "素材离岛")),
		"recruit_vid": recruit_vid,
		"spawn_cell": tour_info.get("spawn_cell", Vector2i(56, 68)),
		"partner_cell": tour_info.get("partner_cell", Vector2i(54, 68)),
		"tour_crate_cell": tour_info.get("tour_crate_cell", tour_info.get("partner_cell", Vector2i(54, 68))),
		"snorkel_rack_cell": tour_info.get("snorkel_rack_cell", Vector2i(-1, -1)),
		"departure_checksum": _departure_checksum,
	}


func allow_current_tour_swim() -> bool:
	return is_active and tour_map != null and not tour_map.is_lake()


func get_tour_crate_cell() -> Vector2i:
	if not is_active:
		return Vector2i(-1, -1)
	return tour_info.get("tour_crate_cell", tour_info.get("partner_cell", Vector2i(54, 68))) as Vector2i


func get_snorkel_rack_cell() -> Vector2i:
	if not is_active:
		return Vector2i(-1, -1)
	return tour_info.get("snorkel_rack_cell", Vector2i(-1, -1)) as Vector2i


static func is_critter_item_id(item_id: String, db: Variant = null) -> bool:
	if item_id.begins_with("fish_") or item_id.begins_with("bug_") or item_id.begins_with("sea_"):
		return true
	if db != null and db.has_method("get_item"):
		var def_v: Variant = db.call("get_item", item_id)
		if def_v is Dictionary:
			var cat := String((def_v as Dictionary).get("category", ""))
			return cat in ["fish", "bug", "sea"]
	return false


static func stamp_partner_gift_meta(item_id: String, meta: Dictionary, giver_id: String = PARTNER_ACTOR_ID) -> Dictionary:
	## Stamps meta["gift_from"] so Partner-gifted critters never auto-record as self-caught in IsleCritterpedia!
	var out := IslePocketsScript.normalize_item_meta(item_id, meta)
	var clean_giver := giver_id.strip_edges()
	out["gift_from"] = clean_giver if not clean_giver.is_empty() else PARTNER_ACTOR_ID
	return out


static func should_record_in_critterpedia(meta: Dictionary) -> bool:
	## Returns false for any critter stamped with meta["gift_from"] (G7 self-caught integrity!).
	return String(meta.get("gift_from", "")).strip_edges().is_empty()


func get_tour_crate_count() -> int:
	return tour_crate.size()


func get_tour_crate_free_slots() -> int:
	return maxi(0, TOUR_CRATE_CAPACITY - tour_crate.size())


func get_tour_crate_items() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in tour_crate:
		out.append(entry.duplicate(true))
	return out


func _calc_crate_slots_needed(item_id: String, qty: int, variant: String, norm_meta: Dictionary, db: IsleContentDBScript = null) -> int:
	if qty <= 0:
		return 0
	var lim := maxi(1, db.get_stack_limit(item_id) if db != null else 1)
	if lim <= 1:
		return qty
	var rem := qty
	for st in tour_crate:
		if rem <= 0:
			break
		if String(st.get("id", "")) == item_id and String(st.get("variant", "")) == variant:
			var st_m_raw: Dictionary = st.get("meta", {}) as Dictionary if (st.get("meta") is Dictionary) else {}
			var st_m := IslePocketsScript.normalize_item_meta(item_id, st_m_raw)
			if st_m == norm_meta:
				var room := maxi(0, lim - int(st.get("qty", 1)))
				rem = maxi(0, rem - room)
	if rem <= 0:
		return 0
	return int(ceil(float(rem) / float(lim)))


func deposit_to_tour_crate(
	item_id: String,
	qty: int = 1,
	durability: int = 0,
	variant: String = "",
	meta: Dictionary = {},
	db: IsleContentDBScript = null,
	gift_from: String = ""
) -> Dictionary:
	## Deposits an item into Partner's ephemeral camp crate (<= 12 slots) at partner_cell.
	## Stamps meta["gift_from"] when gift_from is set (prevents Partner-gifted critters from recording as self-caught!).
	if not is_active:
		return {"ok": false, "reason": "not_on_tour"}
	var clean_id := item_id.strip_edges()
	if clean_id.is_empty() or qty <= 0:
		return {"ok": false, "reason": "invalid_item"}
	var norm_meta := stamp_partner_gift_meta(clean_id, meta, gift_from) if not gift_from.strip_edges().is_empty() else IslePocketsScript.normalize_item_meta(clean_id, meta)
	var slots_needed := _calc_crate_slots_needed(clean_id, qty, variant, norm_meta, db)
	if tour_crate.size() + slots_needed > TOUR_CRATE_CAPACITY:
		return {
			"ok": false,
			"reason": "tour_crate_full",
			"used": tour_crate.size(),
			"capacity": TOUR_CRATE_CAPACITY,
		}
	var lim := maxi(1, db.get_stack_limit(clean_id) if db != null else 1)
	var rem := qty
	if lim > 1:
		for i in range(tour_crate.size()):
			if rem <= 0:
				break
			var st := tour_crate[i]
			if String(st.get("id", "")) == clean_id and String(st.get("variant", "")) == variant:
				var st_m_raw: Dictionary = st.get("meta", {}) as Dictionary if (st.get("meta") is Dictionary) else {}
				var st_m := IslePocketsScript.normalize_item_meta(clean_id, st_m_raw)
				if st_m == norm_meta:
					var cur_q := int(st.get("qty", 1))
					var add_n := mini(rem, maxi(0, lim - cur_q))
					if add_n > 0:
						st["qty"] = cur_q + add_n
						tour_crate[i] = st
						rem -= add_n
	while rem > 0:
		var chunk := mini(rem, lim)
		tour_crate.append({
			"id": clean_id,
			"qty": chunk,
			"durability": durability,
			"variant": variant,
			"meta": norm_meta.duplicate(true),
		})
		rem -= chunk
	return {
		"ok": true,
		"item_id": clean_id,
		"qty": qty,
		"used": tour_crate.size(),
		"capacity": TOUR_CRATE_CAPACITY,
		"gift_from": String(norm_meta.get("gift_from", "")),
	}


func deposit_partner_gift_to_tour_crate(
	item_id: String,
	qty: int = 1,
	variant: String = "",
	meta: Dictionary = {},
	db: IsleContentDBScript = null,
	giver_id: String = PARTNER_ACTOR_ID
) -> Dictionary:
	## Deposits a Partner-gifted item/critter into the camp crate with meta["gift_from"] stamped!
	var g := giver_id.strip_edges()
	return deposit_to_tour_crate(item_id, qty, 0, variant, meta, db, g if not g.is_empty() else PARTNER_ACTOR_ID)


func deposit_pocket_slot_to_tour_crate(
	slot_idx: int,
	pockets: IslePocketsScript,
	db: IsleContentDBScript = null,
	qty: int = -1
) -> Dictionary:
	if not is_active:
		return {"ok": false, "reason": "not_on_tour"}
	if pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	if db != null and db.item_has_tag(iid, "key_item"):
		return {"ok": false, "reason": "cannot_store_key_item"}
	var have := maxi(1, int(sd.get("qty", 1)))
	var move_q := have if qty <= 0 else mini(qty, have)
	var dur := int(sd.get("durability", 0))
	var variant := String(sd.get("variant", ""))
	var meta: Dictionary = (sd.get("meta", {}) as Dictionary).duplicate(true) if (sd.get("meta") is Dictionary) else {}
	var dep := deposit_to_tour_crate(iid, move_q, dur, variant, meta, db)
	if not bool(dep.get("ok", false)):
		return dep
	pockets.remove_slot(slot_idx, move_q)
	return dep


func withdraw_from_tour_crate(crate_idx: int, pockets: IslePocketsScript, qty: int = -1) -> Dictionary:
	if not is_active:
		return {"ok": false, "reason": "not_on_tour"}
	if pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	if crate_idx < 0 or crate_idx >= tour_crate.size():
		return {"ok": false, "reason": "invalid_index"}
	var st := tour_crate[crate_idx]
	var iid := String(st.get("id", ""))
	var have := maxi(1, int(st.get("qty", 1)))
	var take := have if qty <= 0 else mini(qty, have)
	var variant := String(st.get("variant", ""))
	var meta: Dictionary = (st.get("meta", {}) as Dictionary).duplicate(true) if (st.get("meta") is Dictionary) else {}
	if not pockets.can_add(iid, take, variant, meta):
		return {"ok": false, "reason": "pocket_full"}
	pockets.add_item(iid, take, int(st.get("durability", -1)), variant, meta)
	if take >= have:
		tour_crate.remove_at(crate_idx)
	else:
		st["qty"] = have - take
		tour_crate[crate_idx] = st
	return {"ok": true, "item_id": iid, "qty": take, "used": tour_crate.size(), "capacity": TOUR_CRATE_CAPACITY}


func flush_tour_crate_to_home(
	warehouse: Variant,
	mailbox: Variant,
	write_fence_ok: bool,
	db: IsleContentDBScript = null,
	day_key: int = -1
) -> Dictionary:
	## Atomic return flush transferring Partner's ephemeral tour_crate (<= 12 slots) into Home Warehouse
	## (with overflow to Mailbox) ONLY AFTER return write_fence verification succeeds!
	## Preserves full item meta (including meta["gift_from"] on Partner-gifted critters; NEVER records them in IsleCritterpedia).
	if not write_fence_ok:
		return {
			"ok": false,
			"reason": "write_fence_not_verified",
			"flushed": 0,
			"to_warehouse": 0,
			"to_mailbox": 0,
			"remaining": tour_crate.size(),
		}
	if is_active or (_main_tile_map != null and _main_tile_map.write_fence):
		return {
			"ok": false,
			"reason": "tour_still_active_or_fenced",
			"flushed": 0,
			"to_warehouse": 0,
			"to_mailbox": 0,
			"remaining": tour_crate.size(),
		}
	if tour_crate.is_empty():
		return {
			"ok": true,
			"flushed": 0,
			"to_warehouse": 0,
			"to_mailbox": 0,
			"remaining": 0,
			"gifted_critters_preserved": 0,
			"items_transferred": [],
		}
	var eff_db: IsleContentDBScript = db
	if eff_db == null and warehouse != null and warehouse is Object:
		var wh_db: Variant = (warehouse as Object).get("_db_ref")
		if wh_db is IsleContentDBScript:
			eff_db = wh_db as IsleContentDBScript
	var eff_dk := day_key if day_key >= 0 else maxi(0, last_tour_day)
	var to_warehouse := 0
	var to_mailbox := 0
	var gifted_critters_preserved := 0
	var transferred: Array[Dictionary] = []
	var leftover: Array[Dictionary] = []

	for entry in tour_crate:
		var iid := String(entry.get("id", "")).strip_edges()
		var qty := maxi(1, int(entry.get("qty", 1)))
		var dur := int(entry.get("durability", 0))
		var variant := String(entry.get("variant", ""))
		var meta: Dictionary = (entry.get("meta", {}) as Dictionary).duplicate(true) if (entry.get("meta") is Dictionary) else {}
		if iid.is_empty():
			continue
		if is_critter_item_id(iid, eff_db) and not should_record_in_critterpedia(meta):
			gifted_critters_preserved += 1
		var delivered_to := ""
		if warehouse != null:
			if warehouse.has_method("store_item"):
				var sr: Variant = warehouse.call("store_item", iid, qty, dur, variant, meta, eff_db)
				if sr is Dictionary and bool((sr as Dictionary).get("ok", false)):
					delivered_to = "warehouse"
			elif warehouse.has_method("can_store_item") and warehouse.has_method("_append_or_merge_storage"):
				if bool(warehouse.call("can_store_item", iid, qty, variant, meta, eff_db)):
					warehouse.call("_append_or_merge_storage", iid, qty, dur, variant, meta, eff_db)
					delivered_to = "warehouse"
			elif warehouse.has_method("add_item"):
				var can_w: bool = (not bool(warehouse.has_method("can_add"))) or bool(warehouse.call("can_add", iid, qty, variant, meta))
				if can_w:
					var ar: Variant = warehouse.call("add_item", iid, qty, dur, variant, meta)
					if not (ar is Dictionary) or bool((ar as Dictionary).get("ok", true)):
						delivered_to = "warehouse"
		if delivered_to.is_empty() and mailbox != null and mailbox.has_method("deliver_letter"):
			var att: Dictionary = {"item_id": iid, "qty": qty}
			if not variant.is_empty():
				att["variant"] = variant
			if not meta.is_empty():
				att["meta"] = meta
			mailbox.call(
				"deliver_letter",
				"搭档营地寄回",
				"远行营地箱送达",
				"本次远行暂存在营地箱中的收获已随返航整理送达，请查收附件。",
				eff_dk,
				att
			)
			delivered_to = "mailbox"
		if delivered_to == "warehouse":
			to_warehouse += 1
			transferred.append({"id": iid, "qty": qty, "destination": "warehouse", "gift_from": String(meta.get("gift_from", ""))})
		elif delivered_to == "mailbox":
			to_mailbox += 1
			transferred.append({"id": iid, "qty": qty, "destination": "mailbox", "gift_from": String(meta.get("gift_from", ""))})
		else:
			leftover.append(entry.duplicate(true))

	tour_crate = leftover
	return {
		"ok": leftover.is_empty(),
		"reason": "" if leftover.is_empty() else "no_destination_available",
		"flushed": to_warehouse + to_mailbox,
		"to_warehouse": to_warehouse,
		"to_mailbox": to_mailbox,
		"remaining": leftover.size(),
		"gifted_critters_preserved": gifted_critters_preserved,
		"items_transferred": transferred,
	}


func export_tour_ephemeral() -> Dictionary:
	## Fast in-memory transactional snapshot for Mystery Island tour_map + tour_crate rollback (NEVER written to isle.json!).
	## Snapshots ONLY mutable placements + nav_rev + tour_crate when immutable static terrain_revision is unchanged (0 Base64 churn).
	if not is_active or tour_map == null:
		return {"active": false, "tour_crate": tour_crate.duplicate(true)}
	if tour_map.terrain_revision == _tour_base_terrain_rev:
		return {
			"active": true,
			"fast": true,
			"terrain_rev": tour_map.terrain_revision,
			"nav_rev": tour_nav.built_revision if tour_nav != null else -1,
			"placements": tour_map.placements.duplicate(true),
			"tour_crate": tour_crate.duplicate(true),
			"active_phenomenon": active_phenomenon,
			"active_route_id": active_route_id,
		}
	return {
		"active": true,
		"fast": false,
		"tour_map": tour_map.export_state(),
		"tour_crate": tour_crate.duplicate(true),
		"active_phenomenon": active_phenomenon,
		"active_route_id": active_route_id,
	}


func import_tour_ephemeral(snap: Dictionary) -> void:
	if snap.get("tour_crate") is Array:
		tour_crate.clear()
		for ev in (snap["tour_crate"] as Array):
			if ev is Dictionary:
				tour_crate.append((ev as Dictionary).duplicate(true))
	if not bool(snap.get("active", false)):
		return
	if not is_active or tour_map == null:
		return
	if snap.has("active_phenomenon"):
		active_phenomenon = String(_tour_gen_script().call("normalize_phenomenon", String(snap.get("active_phenomenon", "none"))))
	if snap.has("active_route_id"):
		active_route_id = String(snap.get("active_route_id", ""))
	if bool(snap.get("fast", false)) and tour_map.terrain_revision == int(snap.get("terrain_rev", -1)) and snap.get("placements") is Dictionary:
		var snap_pl := snap["placements"] as Dictionary
		var changed := (tour_map.placements != snap_pl)
		if changed:
			tour_map.placements = snap_pl.duplicate(true)
			tour_map.rebuild_placement_indices()
			tour_map._mark_all_nav_dirty()
		if tour_nav != null and (changed or tour_nav.built_revision != int(snap.get("nav_rev", -1))):
			tour_nav.setup(tour_map)
		return
	if snap.get("tour_map") is Dictionary:
		tour_map.import_state(snap["tour_map"] as Dictionary)
		_tour_base_terrain_rev = tour_map.terrain_revision
		if tour_nav != null:
			tour_nav.setup(tour_map)


func return_to_main_island() -> Dictionary:
	if not is_active:
		return {"ok": false, "reason": "not_on_tour"}
	var main_tm := _main_tile_map
	var exp_cs := _departure_checksum
	var snap := _departure_snapshot
	# Keep tour_crate staged until caller runs flush_tour_crate_to_home(warehouse, mailbox, write_fence_ok)
	_clear_runtime(false)
	var intact := true
	if main_tm != null:
		var cur_cs := _fast_tile_map_digest(main_tm)
		if cur_cs != exp_cs:
			# Defensive restore: main island is GUARANTEED bit-identical to departure!
			_restore_main_snapshot(main_tm, snap)
			intact = false
	last_return_write_fence_ok = intact
	return {
		"ok": true,
		"main_island_intact": intact,
		"write_fence_ok": intact,
		"tour_crate_pending": tour_crate.size(),
		"checksum": exp_cs,
	}


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"tours_taken": tours_taken,
		"last_tour_day": last_tour_day,
		"last_archetype": last_archetype,
	}


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_tag: String) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or absf(fv) > 9007199254740991.0 or fv != floor(fv):
			_import_errors.append(err_tag)
			return default_val
		return int(fv)
	_import_errors.append(err_tag)
	return default_val


func from_dict(d: Dictionary) -> void:
	_import_errors.clear()
	var raw_tt := _read_strict_int(d, "tours_taken", 0, "invalid_tours_taken_type")
	if raw_tt < 0:
		_import_errors.append("negative_tours_taken")
	tours_taken = maxi(0, raw_tt)
	last_tour_day = _read_strict_int(d, "last_tour_day", -1, "invalid_last_tour_day")
	if last_tour_day < -1:
		_import_errors.append("invalid_last_tour_day")
	if d.has("last_archetype"):
		var la_v: Variant = d.get("last_archetype")
		if la_v is String:
			last_archetype = la_v as String
			if not last_archetype.is_empty() and not VALID_ARCHETYPES.has(last_archetype):
				_import_errors.append("invalid_last_archetype")
		else:
			_import_errors.append("invalid_last_archetype_type")
			last_archetype = ""
	else:
		last_archetype = ""


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if tours_taken < 0:
		errs.append("negative_tours_taken")
	if not last_archetype.is_empty() and not VALID_ARCHETYPES.has(last_archetype):
		errs.append("invalid_last_archetype")
	return errs
