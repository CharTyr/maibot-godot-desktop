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
const IsleTourIslandGenScript = preload("res://scripts/isle/world/isle_tour_island_gen.gd")

# Persisted state (tiny!)
var tours_taken: int = 0
var last_tour_day: int = -1
var last_archetype: String = ""

# Ephemeral runtime excursion state (NEVER saved — crash returns safely to Airport!)
var is_active: bool = false
var tour_map: IsleTileMapScript = null
var tour_nav: IsleTileNavScript = null
var tour_info: Dictionary = {}
var _departure_checksum: String = ""
var _departure_snapshot: Dictionary = {}
var _main_tile_map: IsleTileMapScript = null


func reset_fresh(_seed: int = 0) -> void:
	tours_taken = 0
	last_tour_day = -1
	last_archetype = ""
	_clear_runtime()


func _clear_runtime() -> void:
	if _main_tile_map != null:
		_main_tile_map.write_fence = false
	is_active = false
	tour_map = null
	tour_nav = null
	tour_info = {}
	_departure_checksum = ""
	_departure_snapshot = {}
	_main_tile_map = null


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
	force_biome: String = ""
) -> Dictionary:
	## Called inside session.commit_op to consume 1 nook_miles_ticket atomically!
	if is_active:
		return {"ok": false, "reason": "already_on_tour"}
	if main_tile_map == null or pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	if pockets.count_item("nook_miles_ticket") < 1:
		return {"ok": false, "reason": "need_nook_miles_ticket"}

	pockets.consume_items({"nook_miles_ticket": 1})
	tours_taken += 1
	last_tour_day = day_key
	if nook_miles != null:
		nook_miles.record_stat("mystery_tours_taken", 1)

	# Pick archetype deterministically from weighted table
	var aid := force_archetype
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
			elif from_lake and aid_w == "pine_mist_lake_isle":
				w_i = 6
			elif (not from_lake) and aid_w == "pine_mist_lake_isle":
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
			elif from_lake and aid_j == "pine_mist_lake_isle":
				w_j = 6
			elif (not from_lake) and aid_j == "pine_mist_lake_isle":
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
	var plan := {
		"ok": true,
		"archetype_id": aid,
		"force_biome": force_biome,
		"recruit_vid": recruit_vid,
		"tour_seed": world_seed + tours_taken * 997,
		"native_fruit": native_fruit,
	}
	if not defer_runtime:
		return activate_tour_runtime(main_tile_map, plan)
	return plan


func activate_tour_runtime(main_tile_map: IsleTileMapScript, plan: Dictionary) -> Dictionary:
	if main_tile_map == null or not bool(plan.get("ok", false)):
		return {"ok": false, "reason": "invalid_tour_plan"}
	var aid := String(plan.get("archetype_id", "sister_fruit"))
	var fb := String(plan.get("force_biome", ""))
	var recruit_vid := String(plan.get("recruit_vid", ""))
	var t_seed := int(plan.get("tour_seed", 101))
	var n_fruit := String(plan.get("native_fruit", "fruit_apple"))
	_main_tile_map = main_tile_map
	_departure_snapshot = main_tile_map.export_state()
	_departure_checksum = IsleSaveScript.canonical_checksum(_departure_snapshot)
	main_tile_map.write_fence = true

	tour_info = IsleTourIslandGenScript.generate_tour_island(aid, t_seed, n_fruit, recruit_vid, maxi(1, tours_taken), fb)
	tour_map = tour_info["tile_map"] as IsleTileMapScript
	tour_nav = IsleTileNavScript.new()
	tour_nav.setup(tour_map)
	is_active = true
	return {
		"ok": true,
		"archetype_id": aid,
		"biome": String(tour_info.get("biome", "lake" if tour_map.is_lake() else "island")),
		"is_lake": bool(tour_info.get("is_lake", tour_map.is_lake())),
		"island_name": String(tour_info.get("name", "素材离岛")),
		"recruit_vid": recruit_vid,
		"spawn_cell": tour_info.get("spawn_cell", Vector2i(56, 68)),
		"partner_cell": tour_info.get("partner_cell", Vector2i(54, 68)),
		"departure_checksum": _departure_checksum,
	}


func export_tour_ephemeral() -> Dictionary:
	## In-memory transactional snapshot for Mystery Island tour_map rollback (NEVER written to isle.json!).
	if not is_active or tour_map == null:
		return {"active": false}
	return {"active": true, "tour_map": tour_map.export_state()}


func import_tour_ephemeral(snap: Dictionary) -> void:
	if not bool(snap.get("active", false)):
		return
	if is_active and tour_map != null and snap.get("tour_map") is Dictionary:
		tour_map.import_state(snap["tour_map"] as Dictionary)
		if tour_nav != null:
			tour_nav.setup(tour_map)


func return_to_main_island() -> Dictionary:
	if not is_active:
		return {"ok": false, "reason": "not_on_tour"}
	var main_tm := _main_tile_map
	var exp_cs := _departure_checksum
	var snap := _departure_snapshot
	_clear_runtime()
	var intact := true
	if main_tm != null:
		var cur_cs := IsleSaveScript.canonical_checksum(main_tm.export_state())
		if cur_cs != exp_cs:
			# Defensive restore: main island is GUARANTEED bit-identical to departure!
			main_tm.import_state(snap)
			intact = false
	return {"ok": true, "main_island_intact": intact, "checksum": exp_cs}


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"tours_taken": tours_taken,
		"last_tour_day": last_tour_day,
		"last_archetype": last_archetype,
	}


func from_dict(d: Dictionary) -> void:
	tours_taken = maxi(0, int(d.get("tours_taken", 0)))
	last_tour_day = int(d.get("last_tour_day", -1))
	last_archetype = String(d.get("last_archetype", ""))


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	if tours_taken < 0:
		errs.append("negative_tours_taken")
	return errs
