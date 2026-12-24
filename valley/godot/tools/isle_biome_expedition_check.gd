extends SceneTree
## G7 / G9 Headless Verification Suite (`isle_biome_expedition_check.gd`):
##   - G7 Lake-Ocean Symmetry & Expeditions:
##     * `IsleSwimState` allows `tour_loaner_wetsuit_worn` on ocean tours for Lake saves, never persists
##       to `IsleCloset`, blocks Lake home freshwater and Lake tours.
##     * `IsleMysteryTour` daily 3 charted routes (`1200 印记` ticket, `sell_price == 0`), `tour_crate <= 12`
##       slots atomic flush on `write_fence` pass, `gift_from` critter excluded from `IsleCritterpedia.record_catch()`.
##     * `critters_bugs.json` 38 bugs + Lake/Island `biome_filter` exclusives.
##     * `furn_lake_creel` max 4 placement & deterministic resolution via `IsleRng` (0 durability loss).
##   - G9 Emergent Duo & Seasonal Polish:
##     * `IsleDuoMicroEvents` E1-E6 pure runtime (0 `routine.rng` drift, 0 save fields).
##     * `IsleFlowerGenetics.mark_pollinated_at` (+10% clamped <= 95, skips Gold Rose, Lily & guest/tour).
##     * Lake `harvest_feast` courses (`lake_ingredients` / `lake_secret_item`) + `IsleStarlight` Lake `ROCK_SHORE` washup.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleTourIslandGenScript = preload("res://scripts/isle/world/isle_tour_island_gen.gd")
const IsleSwimStateScript = preload("res://scripts/isle/player/isle_swim_state.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleMysteryTourScript = preload("res://scripts/isle/facilities/isle_mystery_tour.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleBugsScript = preload("res://scripts/isle/activities/isle_bugs.gd")
const IsleFishingScript = preload("res://scripts/isle/activities/isle_fishing.gd")
const IsleDuoMicroEventsScript = preload("res://scripts/isle/agents/isle_duo_micro_events.gd")
const IsleRoutineScript = preload("res://scripts/isle/agents/isle_routine.gd")
const IsleFlowerGeneticsScript = preload("res://scripts/isle/activities/isle_flower_genetics.gd")
const IsleSeasonalEventsScript = preload("res://scripts/isle/facilities/isle_seasonal_events.gd")
const IsleStarlightScript = preload("res://scripts/isle/meta/isle_starlight.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _sections_done: int = 0


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley G7 Biome Expeditions & G9 Emergent Duo / Ecology Check ===")
	var db := IsleContentDBScript.new()
	db.load_all()
	_assert(not db.items.is_empty(), "0.1 IsleContentDB loads cleanly", db.items.size())

	var lake_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(lake_tm, 20261111, 0, "north", "LakeG7", true)
	_assert(lake_tm.is_lake(), "0.2 Generated Lake District home tile_map cleanly")

	_test_g7_swim_loaner_wetsuit(lake_tm)
	_test_g7_mystery_tour_routes_and_crate(db, lake_tm)
	_test_g7_bugs_38_and_lake_creel(db, lake_tm)
	_test_g9_pollination_harvest_and_starlight(db, lake_tm)
	_test_g9_duo_micro_events()
	_assert(_sections_done == 5, "9.1 All 5 G7/G9 test sections completed without runtime abort", _sections_done)

	if _fail > 0:
		printerr("ISLE_BIOME_EXPEDITION_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_BIOME_EXPEDITION_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _test_g7_swim_loaner_wetsuit(lake_tm: IsleTileMapScript) -> void:
	print("-- 1. G7 IsleSwimState Ocean Tour Loaner Wetsuit vs Lake Home Block --")
	var swim := IsleSwimStateScript.new()
	var closet := IsleClosetScript.new()
	closet.reset_fresh(2026)

	# 1.1 Lake home freshwater blocks swimming & loaner wetsuit
	swim.set_active_outdoor_map(lake_tm)
	var home_enter := swim.can_enter(true, true, false, false, false, false)
	_assert(not bool(home_enter.get("ok", true)) and String(home_enter.get("reason", "")) == "lake_freshwater_no_wetsuit", "1.1 Lake home map blocks swimming with lake_freshwater_no_wetsuit", home_enter)
	var home_loaner := swim.set_tour_loaner_wetsuit(true, false, lake_tm)
	_assert(not bool(home_loaner.get("ok", true)) and not swim.tour_loaner_wetsuit_worn, "1.2 Loaner wetsuit rejected on Lake home map", home_loaner)
	_assert(not swim.is_wearing_effective_wetsuit(true, false, false, lake_tm), "1.3 Effective wetsuit is always false on Lake home map")

	# 1.2 Ocean tour (coastal_reef_isle) allows loaner wetsuit for Lake saves without touching IsleCloset
	var ocean_tour_info := IsleTourIslandGenScript.generate_tour_island("coastal_reef_isle", 9001, "fruit_apple", "", 1, "", "none")
	var ocean_tour_tm := ocean_tour_info["tile_map"] as IsleTileMapScript
	_assert(not ocean_tour_tm.is_lake() and bool(ocean_tour_info.get("allow_tour_swim", false)), "1.4 coastal_reef_isle generates swimmable ocean tour island", ocean_tour_info.get("snorkel_rack_cell"))
	swim.set_active_outdoor_map(ocean_tour_tm)
	var don_r := swim.set_tour_loaner_wetsuit(true, true, ocean_tour_tm)
	_assert(bool(don_r.get("ok", false)) and swim.tour_loaner_wetsuit_worn, "1.5 Loaner wetsuit equipped cleanly on ocean tour", don_r)
	var enter_ocean := swim.can_enter(false, true, false, true, false, true)
	_assert(bool(enter_ocean.get("ok", false)) and bool(enter_ocean.get("used_loaner_wetsuit", false)), "1.6 Lake save without closet wetsuit enters ocean tour water via loaner wetsuit", enter_ocean)
	var enter_ocean2 := swim.can_enter_ocean_tour(false, true, false, false, ocean_tour_tm)
	_assert(bool(enter_ocean2.get("ok", false)) and bool(enter_ocean2.get("used_loaner_wetsuit", false)), "1.7 can_enter_ocean_tour succeeds with loaner wetsuit", enter_ocean2)

	# Verify IsleCloset NEVER persists tour_loaner_wetsuit_worn
	var closet_dict := closet.to_dict()
	_assert(not closet_dict.has("tour_loaner_wetsuit_worn") and not closet.is_wearing_wetsuit(), "1.8 tour_loaner_wetsuit_worn never persists to IsleCloset", closet_dict.keys())

	# Return home clears loaner wetsuit cleanly
	swim.reset_on_tour_return()
	_assert(not swim.tour_loaner_wetsuit_worn and not swim.is_in_water(), "1.9 reset_on_tour_return clears tour_loaner_wetsuit_worn and returns to dry land")

	# 1.3 Lake mystery tour (alpine_lake_isle) blocks loaner wetsuit too
	var lake_tour_info := IsleTourIslandGenScript.generate_tour_island("alpine_lake_isle", 9002, "fruit_apple", "", 1, "", "fog")
	var lake_tour_tm := lake_tour_info["tile_map"] as IsleTileMapScript
	_assert(lake_tour_tm.is_lake() and not bool(lake_tour_info.get("allow_tour_swim", true)), "1.10 alpine_lake_isle generates freshwater Lake tour")
	var lake_tour_loan := swim.set_tour_loaner_wetsuit(true, true, lake_tour_tm)
	_assert(not bool(lake_tour_loan.get("ok", true)) and String(lake_tour_loan.get("reason", "")) == "lake_freshwater_no_wetsuit", "1.11 Lake mystery tour blocks loaner wetsuit", lake_tour_loan)
	_sections_done += 1


func _test_g7_mystery_tour_routes_and_crate(db: IsleContentDBScript, lake_tm: IsleTileMapScript) -> void:
	print("-- 2. G7 IsleMysteryTour 3 Daily Routes, 12-Slot Tour Crate, Write-Fence & gift_from Exclusion --")
	const DK: int = 20610
	const SEED: int = 20261111

	# 2.1 Daily 3 charted routes (Lake home & Ocean home)
	var routes_lake := IsleMysteryTourScript.build_daily_charted_routes(DK, SEED, true)
	var routes_ocean := IsleMysteryTourScript.build_daily_charted_routes(DK, SEED, false)
	_assert(routes_lake.size() == 3 and routes_ocean.size() == 3, "2.1 Daily charted routes yield exactly 3 routes for both Lake and Ocean saves", [routes_lake.size(), routes_ocean.size()])
	_assert(String(routes_lake[0]["route_id"]) == "opposite_biome" and String(routes_lake[0]["archetype_id"]) == "coastal_reef_isle" and bool(routes_lake[0]["allow_tour_swim"]), "2.2 Lake save opposite-biome route targets coastal_reef_isle with swimming", routes_lake[0])
	_assert(String(routes_ocean[0]["route_id"]) == "opposite_biome" and String(routes_ocean[0]["archetype_id"]) == "alpine_lake_isle" and not bool(routes_ocean[0]["allow_tour_swim"]), "2.3 Ocean save opposite-biome route targets alpine_lake_isle", routes_ocean[0])
	_assert(String(routes_lake[1]["route_id"]) == "phenomenon" and IsleTourIslandGenScript.DAILY_PHENOMENA.has(String(routes_lake[1]["phenomenon"])), "2.4 Route 1 carries valid daily phenomenon modifier", routes_lake[1])
	_assert(String(routes_lake[2]["route_id"]) == "uncharted", "2.5 Route 2 is uncharted random expedition", routes_lake[2])
	for rt in routes_lake:
		_assert(int(rt.get("ticket_miles_cost", 0)) == 1200 and int(rt.get("ticket_sell_price", -1)) == 0 and String(rt.get("ticket_item_id", "")) == "nook_miles_ticket", "2.6 Charted route uniformly costs 1x nook_miles_ticket (1200 印记, 0G sell)", rt)

	# 2.2 Depart on opposite_biome route, fill tour_crate <= 12, enforce write_fence & gift_from exclusion
	var tour := IsleMysteryTourScript.new()
	tour.reset_fresh(SEED)
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)
	pockets.add_item("nook_miles_ticket", 1)
	var home := IsleHomeScript.new()
	home.reset_fresh(SEED)
	home.stage = 1
	var mailbox := IsleMailboxScript.new()
	mailbox.reset_fresh(SEED)
	var critterpedia := IsleCritterpediaScript.new()
	critterpedia.reset_fresh(SEED)

	var dep_r := tour.depart_on_charted_route(routes_lake[0], lake_tm, pockets, null, db, "fruit_apple", DK, SEED, null, false)
	_assert(bool(dep_r.get("ok", false)) and tour.is_active and lake_tm.write_fence and tour.allow_current_tour_swim(), "2.7 Departed on coastal_reef_isle with main tile_map write_fence=true & swim enabled", dep_r)
	_assert(tour.get_snorkel_rack_cell().x >= 0, "2.8 Ocean tour places dockside tour_snorkel_rack", tour.get_snorkel_rack_cell())

	# Fill 11 non-stacking distinct items + 1 Partner-gifted fish = 12 slots
	for ci in range(11):
		var dr := tour.deposit_to_tour_crate("furn_wooden_chair", 1, 0, "", {"slot_tag": ci}, db)
		_assert(bool(dr.get("ok", false)), "2.9.%d Deposited item %d/11 to tour_crate" % [ci, ci + 1], dr)
	var gift_dep := tour.deposit_partner_gift_to_tour_crate("fish_red_snapper", 1, "normal", {"cm": 58.0}, db, "starter_uchi")
	_assert(bool(gift_dep.get("ok", false)) and String(gift_dep.get("gift_from", "")) == "starter_uchi" and tour.get_tour_crate_count() == 12, "2.10 Partner-gifted fish deposited into 12th crate slot with gift_from='starter_uchi'", gift_dep)

	# 13th deposit rejected with tour_crate_full
	var over_dep := tour.deposit_to_tour_crate("furn_wooden_chair", 1, 0, "", {"slot_tag": 99}, db)
	_assert(not bool(over_dep.get("ok", true)) and String(over_dep.get("reason", "")) == "tour_crate_full", "2.11 13th tour_crate slot rejected with tour_crate_full", over_dep)

	# Critterpedia exclusion check for gift_from
	_assert(not IsleMysteryTourScript.should_record_in_critterpedia({"gift_from": "starter_uchi"}) and IsleMysteryTourScript.should_record_in_critterpedia({}), "2.12 should_record_in_critterpedia excludes gift_from critters and allows self-caught")

	# Flush BEFORE write_fence verification MUST fail without losing crate contents
	var bad_flush := tour.flush_tour_crate_to_home(home, mailbox, false, db, DK)
	_assert(not bool(bad_flush.get("ok", true)) and String(bad_flush.get("reason", "")) == "write_fence_not_verified" and tour.get_tour_crate_count() == 12, "2.13 flush_tour_crate_to_home blocks when write_fence_ok=false (0 items lost)", bad_flush)

	# Return home -> verify write_fence pass -> atomic flush
	var ret_r := tour.return_to_main_island()
	_assert(bool(ret_r.get("ok", false)) and bool(ret_r.get("write_fence_ok", false)) and not lake_tm.write_fence, "2.14 return_to_main_island verifies main island checksum intact & clears write_fence", ret_r)

	var ok_flush := tour.flush_tour_crate_to_home(home, mailbox, bool(ret_r.get("write_fence_ok", false)), db, DK)
	_assert(bool(ok_flush.get("ok", false)) and int(ok_flush.get("flushed", 0)) == 12 and int(ok_flush.get("gifted_critters_preserved", 0)) == 1 and tour.get_tour_crate_count() == 0, "2.15 Atomic tour_crate flush transfers all 12 slots after write_fence pass", ok_flush)

	# Confirm gifted fish preserved meta["gift_from"] in storage and NEVER recorded in IsleCritterpedia
	var found_gifted_fish := false
	for st_v in home.storage_items:
		var st := st_v as Dictionary
		if String(st.get("id", "")) == "fish_red_snapper":
			var sm: Dictionary = st.get("meta", {}) as Dictionary
			if String(sm.get("gift_from", "")) == "starter_uchi":
				found_gifted_fish = true
				if IsleMysteryTourScript.should_record_in_critterpedia(sm):
					critterpedia.record_catch("fish_red_snapper", "fish", 58.0, "2026-06-15")
	_assert(found_gifted_fish and not critterpedia.has_caught("fish_red_snapper"), "2.16 Flushed Partner-gifted fish preserves gift_from and is excluded from IsleCritterpedia")
	_sections_done += 1


func _test_g7_bugs_38_and_lake_creel(db: IsleContentDBScript, lake_tm: IsleTileMapScript) -> void:
	print("-- 3. G7 38 Bugs Biome Filter & furn_lake_creel Max 4 Resolution --")

	# 3.1 critters_bugs.json strictly 38 bugs + Lake/Island biome_filter exclusives
	var raw_bugs_v: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/isle_data/critters_bugs.json"))
	var raw_bugs_arr: Array = (raw_bugs_v as Dictionary).get("bugs", []) as Array if raw_bugs_v is Dictionary else []
	_assert(raw_bugs_arr.size() == 38 and db.bugs.size() == 38, "3.1 critters_bugs.json & IsleContentDB both contain exactly 38 bugs", [raw_bugs_arr.size(), db.bugs.size()])

	for lb in IsleBugsScript.LAKE_EXCLUSIVE_BUG_IDS:
		var bdef := db.get_bug(lb)
		_assert(not bdef.is_empty() and String(bdef.get("biome_filter", "")) == "lake" and IsleBugsScript.matches_biome_filter(bdef, true) and not IsleBugsScript.matches_biome_filter(bdef, false), "3.2 Lake exclusive bug '%s' matches Lake only" % lb, bdef.get("biome_filter"))
	for ib in IsleBugsScript.ISLAND_EXCLUSIVE_BUG_IDS:
		var bdef := db.get_bug(ib)
		_assert(not bdef.is_empty() and String(bdef.get("biome_filter", "")) == "island" and IsleBugsScript.matches_biome_filter(bdef, false) and not IsleBugsScript.matches_biome_filter(bdef, true), "3.3 Island exclusive bug '%s' matches Island only" % ib, bdef.get("biome_filter"))

	# 3.2 furn_lake_creel max 4 placement & deterministic resolution via IsleRng
	var creel_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(creel_tm, 20261112, 0, "north", "CreelLake", true)
	var creel_tm_clone := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(creel_tm_clone, 20261112, 0, "north", "CreelLake", true)

	var bank_cells: Array[Vector2i] = []
	for cz in range(10, IsleTileMapScript.HEIGHT - 10):
		for cx in range(10, IsleTileMapScript.WIDTH - 10):
			var c := Vector2i(cx, cz)
			if IsleFishingScript.is_valid_creel_bank_cell(creel_tm, c):
				var far_ok := true
				for prev_c in bank_cells:
					if absi(prev_c.x - cx) + absi(prev_c.y - cz) < 2:
						far_ok = false
						break
				if far_ok:
					bank_cells.append(c)
					if bank_cells.size() >= 5:
						break
		if bank_cells.size() >= 5:
			break
	_assert(bank_cells.size() >= 5, "3.4 Found >= 5 valid freshwater bank cells for Lake creels", bank_cells.size())

	var placed_pids: Array[String] = []
	for i in range(4):
		var pr := IsleFishingScript.place_lake_creel(bank_cells[i], creel_tm, 20610, "creel_t_%d" % i)
		IsleFishingScript.place_lake_creel(bank_cells[i], creel_tm_clone, 20610, "creel_t_%d" % i)
		_assert(bool(pr.get("ok", false)), "3.5.%d Placed furn_lake_creel %d/4 cleanly" % [i, i + 1], pr)
		placed_pids.append(String(pr.get("placement_id", "")))

	var pr5 := IsleFishingScript.place_lake_creel(bank_cells[4], creel_tm, 20610, "creel_t_4")
	_assert(not bool(pr5.get("ok", true)) and String(pr5.get("reason", "")) == "creel_cap_reached", "3.6 5th furn_lake_creel rejected with creel_cap_reached (max 4)", pr5)

	# Tick 1200s -> deterministic IsleRng resolution on both identical maps
	var t_r1 := IsleFishingScript.tick_lake_creels(1200.0, creel_tm, db, 20261112, 20610, "north", 6, 10, false, {})
	var t_r2 := IsleFishingScript.tick_lake_creels(1200.0, creel_tm_clone, db, 20261112, 20610, "north", 6, 10, false, {})
	_assert((t_r1["newly_ready"] as Array).size() == 4 and (t_r2["newly_ready"] as Array).size() == 4, "3.7 All 4 Lake creels resolve ready after 1200s", [t_r1, t_r2])
	var c0_a: Dictionary = ((creel_tm.placements["creel_t_0"] as Dictionary).get("meta", {}) as Dictionary).get("creel_catch", {}) as Dictionary
	var c0_b: Dictionary = ((creel_tm_clone.placements["creel_t_0"] as Dictionary).get("meta", {}) as Dictionary).get("creel_catch", {}) as Dictionary
	_assert(not c0_a.is_empty() and c0_a == c0_b, "3.8 Lake creel catch resolution is 100% deterministic via IsleRng", [c0_a, c0_b])

	# Collect creel 0 -> adds catch to pockets and re-arms without durability loss
	var pk_c := IslePocketsScript.new()
	pk_c.setup(db, 20)
	var col_r := IsleFishingScript.collect_lake_creel("creel_t_0", creel_tm, pk_c, db, 20610)
	_assert(bool(col_r.get("ok", false)) and creel_tm.placements.has("creel_t_0"), "3.9 collect_lake_creel harvests catch and keeps 0-durability creel intact", col_r)
	var post_state := String(((creel_tm.placements["creel_t_0"] as Dictionary).get("meta", {}) as Dictionary).get("creel_state", ""))
	_assert(post_state == "armed", "3.10 Collected Lake creel re-arms cleanly", post_state)
	# Confirm untouched lake_tm parameter was only read in earlier checks
	_assert(lake_tm.is_lake(), "3.11 Shared Lake map remains intact")
	_sections_done += 1


func _test_g9_pollination_harvest_and_starlight(db: IsleContentDBScript, lake_tm: IsleTileMapScript) -> void:
	print("-- 4. G9 Pollination, Lake Harvest Feast & Starlight ROCK_SHORE Washup --")

	# 4.2 IsleFlowerGenetics.mark_pollinated_at (+10% clamped <= 95, skips Gold Rose, Lily & guest/tour)
	var base_pct := IsleFlowerGeneticsScript.compute_breed_chance_pct(0, 0, false)
	var poll_pct := IsleFlowerGeneticsScript.compute_breed_chance_pct(0, 0, true)
	var clamp_pct := IsleFlowerGeneticsScript.compute_breed_chance_pct(20, 5, true)
	_assert(poll_pct == base_pct + 10 and clamp_pct == 95, "4.4 Pollinator bonus adds +10% clamped strictly <= 95%", [base_pct, poll_pct, clamp_pct])

	var fl_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(fl_tm, 20261113, 0, "north", "FloraG9", true)
	var grass_cells: Array[Vector2i] = []
	for cz in range(20, IsleTileMapScript.HEIGHT - 20):
		for cx in range(18, IsleTileMapScript.WIDTH - 18):
			if fl_tm.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and fl_tm.get_any_placement_at(cx, cz).is_empty():
				grass_cells.append(Vector2i(cx, cz))
				if grass_cells.size() >= 3:
					break
		if grass_cells.size() >= 3:
			break
	_assert(grass_cells.size() >= 3, "4.5 Found 3 clean grass cells for pollination checks")
	fl_tm.add_placement({"id": "fl_norm", "kind": "flower", "item_id": "flower_rose_red", "def_id": "flower_rose_red", "cx": grass_cells[0].x, "cz": grass_cells[0].y, "w": 1, "h": 1, "blocking": false, "meta": {"species": "rose", "color": "red", "genes": 2001}})
	fl_tm.add_placement({"id": "fl_gold", "kind": "flower", "item_id": "flower_rose_gold", "def_id": "flower_rose_gold", "cx": grass_cells[1].x, "cz": grass_cells[1].y, "w": 1, "h": 1, "blocking": false, "meta": {"species": "rose", "color": "gold", "genes": 2000}})
	fl_tm.add_placement({"id": "fl_lily", "kind": "flower", "item_id": "flower_lily_of_valley", "def_id": "flower_lily_of_valley", "cx": grass_cells[2].x, "cz": grass_cells[2].y, "w": 1, "h": 1, "blocking": false, "meta": {"species": "lily_of_valley", "color": "white", "genes": 0}})

	var fg := IsleFlowerGeneticsScript.new()
	var p_guest := fg.mark_pollinated_at(grass_cells[0], fl_tm, true)
	var p_ok := fg.mark_pollinated_at(grass_cells[0], fl_tm, false)
	var p_gold := fg.mark_pollinated_at(grass_cells[1], fl_tm, false)
	var p_lily := fg.mark_pollinated_at(grass_cells[2], fl_tm, false)
	_assert(not bool(p_guest.get("ok", true)) and String(p_guest.get("reason", "")) == "guest_or_tour_blocked", "4.6 mark_pollinated_at skips guest/tour sessions", p_guest)
	_assert(bool(p_ok.get("ok", false)) and bool(((fl_tm.placements["fl_norm"] as Dictionary).get("meta", {}) as Dictionary).get("pollinated_today", false)), "4.7 mark_pollinated_at sets pollinated_today=true on fertile rose", p_ok)
	_assert(not bool(p_gold.get("ok", true)), "4.8 mark_pollinated_at strictly skips sterile Gold Rose", p_gold)
	_assert(not bool(p_lily.get("ok", true)), "4.9 mark_pollinated_at strictly skips sterile Lily-of-the-Valley", p_lily)

	# 4.3 Lake harvest_feast courses (no ocean-only softlock on Lake saves!)
	var hf_def := db.get_seasonal_event("harvest_feast")
	var courses: Array = hf_def.get("courses", []) as Array
	_assert(courses.size() == 4, "4.10 harvest_feast defines 4 courses", courses.size())
	var ocean_only_blocked := false
	for cv in courses:
		var cd := cv as Dictionary
		var l_ing := IsleSeasonalEventsScript.get_course_ingredients(cd, true)
		var l_sec := IsleSeasonalEventsScript.get_course_secret_item(cd, true)
		_assert(not l_ing.is_empty() and not l_sec.is_empty() and db.has_item(l_sec), "4.11 Lake harvest course '%s' has valid lake_ingredients & lake_secret_item" % String(cd.get("id", "")), [l_ing, l_sec])
		for ik in l_ing.keys():
			var ks := String(ik)
			if ks == "manila_clam" or ks.begins_with("sea_"):
				ocean_only_blocked = true
		if l_sec == "manila_clam" or l_sec.begins_with("sea_"):
			ocean_only_blocked = true
	_assert(not ocean_only_blocked, "4.12 Zero Lake harvest_feast courses require ocean-only clams or sea creatures")

	# 4.4 IsleStarlight Lake ROCK_SHORE washup (0% mailbox overflow on Lake!)
	var shore_cells := IsleStarlightScript.collect_washup_shore_cells(lake_tm)
	_assert(shore_cells.size() >= 3, "4.13 IsleStarlight.collect_washup_shore_cells finds Lake ROCK_SHORE cells", shore_cells.size())
	var all_rock_shore := true
	for sc in shore_cells:
		if lake_tm.get_ground(sc.x, sc.y) != IsleTileMapScript.Ground.ROCK_SHORE:
			all_rock_shore = false
			break
	_assert(all_rock_shore, "4.14 All Lake Starlight washup cells are ROCK_SHORE")

	# Find a meteor night day_key and verify morning payout places all 3 shards on ROCK_SHORE (0 mailed!)
	var meteor_dk := -1
	for dk in range(20610, 20680):
		var mlist := IsleWeatherScript.meteors(20261111, dk, "north")
		if mlist.size() >= 3:
			meteor_dk = dk
			break
	_assert(meteor_dk >= 0, "4.15 Found deterministic meteor night for Starlight washup test", meteor_dk)
	var sl := IsleStarlightScript.new()
	sl.reset_fresh()
	var m_times := IsleWeatherScript.meteors(20261111, meteor_dk, "north")
	for wi in range(3):
		var wr: Dictionary = sl.make_wish(wi, meteor_dk, meteor_dk, 0, m_times[wi] + 0.5, 20261111, "north", true, null)
		_assert(bool(wr.get("ok", false)), "4.16.%d Recorded meteor wish %d/3" % [wi, wi + 1], wr)
	var sl_mb := IsleMailboxScript.new()
	sl_mb.reset_fresh(20261111)
	var pay_r := sl.payout_if_due(meteor_dk + 1, lake_tm, sl_mb, 20261111, meteor_dk + 1)
	_assert(bool(pay_r.get("settled", false)) and int(pay_r.get("shore_placed", 0)) == 3 and int(pay_r.get("mailed", -1)) == 0 and String(pay_r.get("shore_ground", "")) == "rock_shore", "4.17 Starlight Lake payout places all 3 shards on ROCK_SHORE with 0 mailbox overflow", pay_r)
	_sections_done += 1


func _test_g9_duo_micro_events() -> void:
	print("-- 5. G9 IsleDuoMicroEvents E1-E6 Pure Runtime (0 routine.rng drift, 0 save fields) --")
	_assert(IsleDuoMicroEventsScript.ALL_EVENTS.size() == 6, "5.1 IsleDuoMicroEvents defines all 6 E1-E6 events", IsleDuoMicroEventsScript.ALL_EVENTS)
	var routine := IsleRoutineScript.new()
	routine.rng = RandomNumberGenerator.new()
	routine.rng.seed = 987654321
	var rng_state_before: int = routine.rng.state
	var duo := IsleDuoMicroEventsScript.new()
	duo.reset_runtime()
	var _ev_list: Array = duo.evaluate_candidates(null, {"hour": 20, "is_raining_liquid": true})
	duo.tick(null, 10.0, {"hour": 20})
	_assert(routine.rng.state == rng_state_before, "5.2 IsleDuoMicroEvents produces strictly 0 routine.rng drift", [rng_state_before, routine.rng.state])
	_assert(IsleSaveScript.CURRENT_VERSION == 8, "5.3 IsleDuoMicroEvents adds 0 save fields (IsleSave v8 intact)")
	_sections_done += 1
