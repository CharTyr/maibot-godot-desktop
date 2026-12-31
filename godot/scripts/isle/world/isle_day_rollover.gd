extends RefCounted
class_name IsleDayRollover
## Ordered, deterministic 05:00 game-day rollover pipeline.
## Runs inside a SINGLE IsleSession.commit_op alongside clock watermark update
## so partial commits or double-payouts are mathematically impossible.

const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const Nav = preload("res://scripts/isle/world/isle_tile_nav.gd")
const Gen = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")

const MAX_WEEDS: int = 150
const MAX_DAILY_BRANCHES: int = 15
const MAX_DAILY_STONES: int = 6
const MAX_BEACH_SHELLS: int = 10
const MAX_LAKE_FORAGE: int = 10
const MAX_LAKE_FORAGE_RAIN: int = 13


static func _collect_all_player_homes(m3: Dictionary) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	var hs: Variant = m3.get("homes", null)
	if hs != null and hs is Object and (hs as Object).has_method("list_player_home_ids") and (hs as Object).has_method("get_home"):
		for hid_v in ((hs as Object).call("list_player_home_ids") as Array):
			var h_obj: Variant = (hs as Object).call("get_home", String(hid_v))
			if h_obj != null and is_instance_valid(h_obj):
				var iid := (h_obj as Object).get_instance_id()
				if not seen.has(iid):
					seen[iid] = true
					out.append(h_obj)
	var m3_h: Variant = m3.get("home", null)
	if m3_h != null and is_instance_valid(m3_h):
		var hiid := (m3_h as Object).get_instance_id()
		if not seen.has(hiid):
			seen[hiid] = true
			out.append(m3_h)
	return out


static func _has_any_migration_overflow(m3: Dictionary) -> bool:
	for h_v in _collect_all_player_homes(m3):
		var mo_v: Variant = h_v.get("migration_overflow")
		if mo_v is Array and not (mo_v as Array).is_empty():
			return true
	return false


static func _drain_all_migration_overflow(m3: Dictionary, db: IsleContentDBScript, cur_dk: int) -> int:
	var mb: Variant = m3.get("mailbox", null)
	if mb == null or db == null or not mb.has_method("deliver_letter"):
		return 0
	var sent := 0
	for h_v in _collect_all_player_homes(m3):
		var mo_v: Variant = h_v.get("migration_overflow")
		if not (mo_v is Array) or (mo_v as Array).is_empty():
			continue
		var mo_arr := mo_v as Array
		for item_v in mo_arr:
			if not (item_v is Dictionary):
				continue
			var item := item_v as Dictionary
			var iid := String(item.get("id", ""))
			if iid.is_empty():
				continue
			var name := db.get_item_name(iid)
			var raw_meta: Dictionary = item.get("meta", {}) as Dictionary if (item.get("meta") is Dictionary) else {}
			var clean_meta := IslePocketsScript.strip_depositor_meta(raw_meta)
			var attachment := {
				"item_id": iid,
				"qty": maxi(1, int(item.get("qty", 1))),
				"variant": String(item.get("variant", "")),
				"meta": clean_meta,
			}
			mb.call("deliver_letter", "服务处搬家队", "暂存家具「%s」已寄达" % name, "旧室迁居时有家具暂无法摆下，已为您稳妥装盒寄回信箱。", cur_dk, attachment)
			sent += 1
		mo_arr.clear()
	return sent


static func pending_m3_bootstrap(m3: Dictionary) -> Array[String]:
	var tasks: Array[String] = []
	var manager_only := m3.get("villagers") != null and bool(m3.villagers.manager_only)
	if not manager_only and m3.get("shop") != null and m3.shop.stock_day_key < 0:
		tasks.append("shop")
	if m3.get("nook_stop") != null and m3.nook_stop.daily_specials_day < 0:
		tasks.append("nook_stop")
	if m3.get("mailbox") != null and _has_any_migration_overflow(m3):
		tasks.append("migration_overflow")
	return tasks


static func ensure_m3_bootstrap(
	clock: IsleClockScript,
	db: IsleContentDBScript,
	world_seed: int,
	m3: Dictionary,
	_tile_map: IsleTileMapScript = null
) -> bool:
	## Idempotent same-day M3 bootstrap (e.g. after v2->v3 save migration when needs_commit==false).
	## Populates empty Shop stock and Nook Shopping specials WITHOUT re-granting daily rewards!
	if clock == null or db == null or m3.is_empty():
		return false
	var cur_dk := clock.get_current_day_key()
	var ym_s := IsleClockScript.get_game_day_ym(cur_dk)

	var m3_shop: Variant = m3.get("shop", null)
	var m3_stop: Variant = m3.get("nook_stop", null)
	var m3_wallet: Variant = m3.get("wallet", null)
	var m3_mailbox: Variant = m3.get("mailbox", null)
	var m3_home: Variant = m3.get("home", null)
	var tasks := pending_m3_bootstrap(m3)

	if "shop" in tasks:
		m3_shop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, cur_dk)
	if "nook_stop" in tasks:
		var hw_stop := maxi(cur_dk, clock.high_water_day_key)
		m3_stop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, hw_stop, ym_s)
		if int(m3_stop.get("orders_high_water_day_key")) < hw_stop:
			m3_stop.set("orders_high_water_day_key", hw_stop)
	if "migration_overflow" in tasks:
		_drain_all_migration_overflow(m3, db, cur_dk)
	return not tasks.is_empty()


static func pending_m5_bootstrap(m5: Dictionary) -> Array[String]:
	var tasks: Array[String] = []
	var manager_only := m5.get("villagers") != null and bool(m5.villagers.manager_only)
	if m5.get("onboarding") != null and m5.onboarding.phone_unlocked and not m5.onboarding.is_app_unlocked("designs"):
		tasks.append("designs_app")
	if m5.get("closet") != null and not m5.closet.bootstrapped:
		tasks.append("closet")
	if m5.get("designs") != null and m5.designs.slots.is_empty():
		tasks.append("designs")
	if not manager_only and m5.get("tailor") != null and m5.tailor.stock_day_key < 0:
		tasks.append("tailor")
	if not manager_only and m5.get("visitors") != null and m5.visitors.plan_week_id < 0:
		tasks.append("visitors")
	return tasks


static func ensure_m5_bootstrap(
	clock: IsleClockScript,
	db: IsleContentDBScript,
	world_seed: int,
	m5: Dictionary,
	tile_map: IsleTileMapScript = null,
	base_recipe: Dictionary = {}
) -> bool:
	## Idempotent same-day M5 bootstrap (e.g. after v4->v5 migration when needs_commit==false).
	if clock == null or db == null or m5.is_empty():
		return false
	var cur_dk := clock.get_current_day_key()
	var hw_dk := maxi(cur_dk, clock.high_water_day_key)
	var cur_wid := IsleClockScript.get_week_id_for_day_key(cur_dk)

	var closet: Variant = m5.get("closet", null)
	var designs: Variant = m5.get("designs", null)
	var tailor: Variant = m5.get("tailor", null)
	var visitors: Variant = m5.get("visitors", null)
	var shop: Variant = m5.get("shop", null)
	var onboarding: Variant = m5.get("onboarding", null)
	var tasks := pending_m5_bootstrap(m5)

	if "designs_app" in tasks:
		onboarding.call("unlock_app", "designs")
	if "closet" in tasks:
		closet.call("bootstrap_from_recipe", base_recipe)
	if "designs" in tasks:
		designs.call("ensure_presets")
	if "tailor" in tasks:
		tailor.call("ensure_daily_stock", db, world_seed, cur_dk)
	if "visitors" in tasks:
		var s_stg := int(shop.get("stage")) if shop != null else 0
		var t_stg := int(tailor.get("stage")) if tailor != null else 0
		visitors.call("ensure_week_plan", cur_wid, world_seed, s_stg >= 1 and t_stg < 2, clock.hemisphere)
		if cur_dk == hw_dk:
			visitors.call("open_visit", cur_dk, hw_dk, tile_map, world_seed)
	return not tasks.is_empty()


static func ensure_m6_bootstrap(
	db: IsleContentDBScript,
	m6: Dictionary,
	_tile_map: IsleTileMapScript = null
) -> bool:
	## Idempotent one-time same-day M6 bootstrap (syncs ungraded progression flags cleanly without island star scoring).
	if db == null or m6.is_empty():
		return false
	var iev: Variant = m6.get("island_eval", null)
	var con: Variant = m6.get("concert", null)
	var onb: Variant = m6.get("onboarding", null)
	var hm: Variant = m6.get("home", null)
	var th: Variant = m6.get("town_hall", null)
	var vil: Variant = m6.get("villagers", null)
	if iev == null or bool(iev.get("bootstrapped")):
		return false
	var is_mgr_only := vil != null and bool(vil.get("manager_only"))
	var has_settled_home := (hm != null and int(hm.get("stage")) >= 1) or (th != null and int(th.get("stage")) >= 1)
	if not is_mgr_only and has_settled_home and con != null and not bool(con.get("unlocked")):
		con.call("unlock_from_3star")
	if (con != null and bool(con.get("debut_played"))) or (has_settled_home and onb != null and bool(onb.get("phone_unlocked"))):
		iev.set("island_designer_unlocked", true)
		if onb != null and onb.has_method("unlock_app"):
			onb.call("unlock_app", "designer")
	iev.set("bootstrapped", true)
	return true


static func ensure_m7_bootstrap(
	clock: IsleClockScript,
	db: IsleContentDBScript,
	m7: Dictionary,
	tile_map: IsleTileMapScript = null,
	player_cell: Vector2i = Vector2i(-1, -1),
	occupied_cells: Array[Vector2i] = []
) -> Dictionary:
	## Idempotent same-day M7 bootstrap (v1..v6 -> v7 save migration):
	##   1. Backfills integer Mendelian genes on all legacy flowers losslessly.
	##   2. Retries opening Seaside Cafe Cabin whenever island is >= 3 stars and not yet open!
	if clock == null or db == null or m7.is_empty():
		return {"ok": true, "changed": false}
	var changed := false
	var cur_dk := clock.get_current_day_key()
	var fg: Variant = m7.get("flora_genetics", null)
	var cf: Variant = m7.get("cafe", null)
	var iev: Variant = m7.get("island_eval", null)
	var mb: Variant = m7.get("mailbox", null)
	var cafe_res: Dictionary = {}

	if fg != null and not bool(fg.get("bootstrapped")) and tile_map != null and not tile_map.write_fence:
		fg.call("backfill_legacy_flowers", tile_map, db)
		changed = true
	var vill_m7: Variant = m7.get("villagers", null)
	var is_mgr_only := vill_m7 != null and bool(vill_m7.get("manager_only"))
	if cf != null and tile_map != null and not tile_map.write_fence and not is_mgr_only:
		var hm_m7: Variant = m7.get("home", null)
		var th_m7: Variant = m7.get("town_hall", null)
		var cafe_ready := (iev != null and int(iev.get("cached_stars")) >= 3) or (hm_m7 != null and int(hm_m7.get("stage")) >= 1) or (th_m7 != null and int(th_m7.get("stage")) >= 1)
		var cafe_elig := 3 if cafe_ready else 1
		if not bool(cf.get("bootstrapped")) or (cafe_ready and not bool(cf.get("is_open"))):
			cafe_res = cf.call("try_open_seaside_cabin", tile_map, cafe_elig, cur_dk, mb, player_cell, occupied_cells) as Dictionary
			if bool(cafe_res.get("opened_now", false)) or not bool(cf.get("bootstrapped")):
				changed = true
			if not bool(cafe_res.get("ok", true)) and String(cafe_res.get("reason", "")) != "no_4x3_site":
				return {"ok": false, "reason": String(cafe_res.get("reason", "cafe_bootstrap_failed")), "cafe_result": cafe_res}
	return {"ok": true, "changed": changed, "cafe_result": cafe_res}


static func apply_rollover_days(
	clock: IsleClockScript,
	tile_map: IsleTileMapScript,
	trees: IsleTreesScript,
	nook_miles: IsleNookMilesScript,
	db: IsleContentDBScript,
	world_seed: int,
	ev: Dictionary,
	rocks_dig: Variant = null,
	sky_gifts: Variant = null,
	diy: Variant = null,
	m3: Dictionary = {}
) -> Dictionary:
	var sim_days: Array = ev.get("sim_day_keys", []) as Array
	var skipped_excess := int(ev.get("skipped_excess_days", 0))
	var summary := {
		"days_processed": sim_days.size(),
		"skipped_excess_days": skipped_excess,
		"rolled_back": bool(ev.get("rolled_back", false)),
		"weeds_added": 0,
		"branches_added": 0,
		"shells_added": 0,
	}

	var rolled_back := bool(ev.get("rolled_back", false))
	var delta_days := int(ev.get("delta_days", 0))
	var prev_hw_dk := int(ev.get("high_water_day_key", clock.high_water_day_key))
	# Apply clock watermark atomically inside the caller's commit_op!
	clock.apply_rollover_evaluation(ev)

	if skipped_excess > 0 and tile_map != null:
		# Capped long-absence weed catchup (strictly capped at MAX_WEEDS)
		summary["weeds_added"] = int(summary["weeds_added"]) + _spawn_weeds(tile_map, world_seed, int(ev.get("current_day_key", 0)), mini(skipped_excess * 2, 40))

	var m3_home: Variant = m3.get("home", null)
	var m3_shop: Variant = m3.get("shop", null)
	var m3_stop: Variant = m3.get("nook_stop", null)
	var m3_mailbox: Variant = m3.get("mailbox", null)
	var m3_wallet: Variant = m3.get("wallet", null)
	var m4_town_hall: Variant = m3.get("town_hall", null)
	var m4_villagers: Variant = m3.get("villagers", null)
	var m4_bugs: Variant = m3.get("bugs", null)
	var is_mgr_only_loop := m4_villagers != null and bool(m4_villagers.get("manager_only"))
	if not sim_days.is_empty() and not rolled_back and m4_bugs != null and bool(m4_bugs.get("player_stung")):
		m4_bugs.set("player_stung", false)
		summary["sting_recovered"] = true
	var m5_tailor: Variant = m3.get("tailor", null)
	var m5_visitors: Variant = m3.get("visitors", null)
	var m5_starlight: Variant = m3.get("starlight", null)
	var m5_diving: Variant = m3.get("diving", null)
	var m6_island_eval: Variant = m3.get("island_eval", null)
	var m6_concert: Variant = m3.get("concert", null)
	var m7_flora: Variant = m3.get("flora_genetics", null)
	var m7_farming: Variant = m3.get("farming", null)
	var m7_gyroids: Variant = m3.get("gyroids", null)
	var m7_cafe: Variant = m3.get("cafe", null)
	var m8_seasonal: Variant = m3.get("seasonal_events", null)
	var touched_acres: Array[Vector2i] = []

	# Quietly auto-archive yesterday's completed-but-unclaimed notes & stamps before advancing days!
	if nook_miles != null and m3_wallet != null and not rolled_back and (delta_days > 0 or not sim_days.is_empty()):
		var dt_ar := IsleClockScript.get_game_day_datetime(clock.get_current_day_key())
		var dshort_ar := "%d/%d" % [int(dt_ar.get("month", 1)), int(dt_ar.get("day", 1))]
		var arch_ro := nook_miles.auto_archive_unclaimed(m3_wallet, dshort_ar, {"is_lake": tile_map != null and tile_map.is_lake(), "manager_only": is_mgr_only_loop})
		if int(arch_ro.get("archived_count", 0)) > 0:
			summary["life_marks_archived_count"] = int(arch_ro.get("archived_count", 0))
			summary["life_marks_archived_reward"] = int(arch_ro.get("total_reward", 0))

	# Prebuild terrain & placement pools ONCE outside the 30-day loop (30x-100x faster offline rollover!)
	var ro_cache: Dictionary = _build_rollover_cache(tile_map) if (tile_map != null and not sim_days.is_empty()) else {}
	# Fresh registration settles the current day once, with no elapsed days.
	# Later rollovers can repopulate unbuilt lawns normally.
	if delta_days == 0 and sim_days.size() == 1 and not rolled_back and tile_map != null and tile_map.landmarks.has("gen_params"):
		ro_cache.checkin_clearings = Gen.checkin_clearings(world_seed, tile_map)

	for dk_v in sim_days:
		var dk := int(dk_v)
		if nook_miles != null:
			nook_miles.record_stat("days_visited", 1)
		# Activate scheduled Town Hall upgrade & pending Island Ordinance FIRST so today's ecology obeys the new ordinance immediately!
		if m4_town_hall != null and m4_town_hall.has_method("on_day_rollover"):
			var v_cnt := int(m4_villagers.call("get_villager_count")) if (m4_villagers != null and m4_villagers.has_method("get_villager_count")) else 0
			var s_stg := int(m3_shop.get("stage")) if m3_shop != null else 0
			var th_sum: Dictionary = m4_town_hall.call("on_day_rollover", dk, v_cnt, s_stg)
			if bool(th_sum.get("hall_upgraded", false)):
				summary["hall_upgraded"] = true
			if bool(th_sum.get("ordinance_changed", false)):
				summary["active_ordinance"] = String(th_sum.get("active_ordinance", ""))
		if trees != null:
			trees.roll_daily_tree_secrets(dk, world_seed)
		var is_beautiful: bool = (m4_town_hall != null and m4_town_hall.has_method("is_beautiful_island") and bool(m4_town_hall.call("is_beautiful_island")))
		var weed_want := 1 if is_beautiful else 2
		var is_fwd_hw := (not rolled_back and dk > prev_hw_dk)
		var rained_yesterday := IsleWeatherScript.is_precipitating(world_seed, dk - 1, clock.hemisphere)
		var raining_today := IsleWeatherScript.is_precipitating(world_seed, dk, clock.hemisphere)
		if tile_map != null:
			# M7-A: Mendelian Flower Genetics & breeding MUST run BEFORE resetting watered_today!
			var day_season := IsleClockScript.get_season_for_day_key(dk, clock.hemisphere)
			if m7_flora != null and m7_flora.has_method("on_day_rollover"):
				var fg_sum: Dictionary = m7_flora.call("on_day_rollover", tile_map, db, world_seed, dk, is_fwd_hw, rained_yesterday, raining_today, is_beautiful, day_season) as Dictionary
				var bred_now := int(fg_sum.get("bred", 0))
				summary["flowers_bred"] = int(summary.get("flowers_bred", 0)) + bred_now
				if bred_now > 0 and nook_miles != null:
					nook_miles.record_stat("hybrid_flowers_grown", bred_now)
				summary["flowers_grown"] = int(summary.get("flowers_grown", 0)) + int(fg_sum.get("grown", 0))
				summary["wildflowers_clumped"] = int(summary.get("wildflowers_clumped", 0)) + int(fg_sum.get("wild_clumped", 0))
				for ac_f in (fg_sum.get("touched_acres", []) as Array):
					var acv := ac_f as Vector2i
					if not touched_acres.has(acv):
						touched_acres.append(acv)
			else:
				# Legacy fallback when flora_genetics module is not attached
				var watered_auto := 0
				for fpk in tile_map.placements.keys():
					var fp_d := tile_map.placements[fpk] as Dictionary
					if String(fp_d.get("kind", "")) == "flower":
						var fp_copy := fp_d.duplicate(true)
						var fm: Dictionary = (fp_copy.get("meta", {}) as Dictionary).duplicate(true)
						fm["watered_today"] = is_beautiful
						fp_copy["meta"] = fm
						fp_copy.erase("watered")
						if tile_map.update_placement(String(fpk), fp_copy) and is_beautiful:
							watered_auto += 1
				if watered_auto > 0:
					summary["flowers_auto_watered"] = watered_auto
			# M7-B: 2.0 Farming crops growth & yield settlement
			if m7_farming != null and m7_farming.has_method("on_day_rollover"):
				var fm_sum: Dictionary = m7_farming.call("on_day_rollover", tile_map, is_fwd_hw, rained_yesterday, raining_today, is_beautiful, day_season) as Dictionary
				summary["crops_matured"] = int(summary.get("crops_matured", 0)) + int(fm_sum.get("matured", 0))
				for ac_c in (fm_sum.get("touched_acres", []) as Array):
					var acvc := ac_c as Vector2i
					if not touched_acres.has(acvc):
						touched_acres.append(acvc)
			# M7-C: Musical Gyroids maturation + post-rain wild spawns + beach fragment drift
			if m7_gyroids != null and m7_gyroids.has_method("on_day_rollover"):
				var gy_sum: Dictionary = m7_gyroids.call("on_day_rollover", tile_map, db, world_seed, dk, is_fwd_hw, rained_yesterday, raining_today) as Dictionary
				summary["gyroids_matured"] = int(summary.get("gyroids_matured", 0)) + int(gy_sum.get("matured", 0))
				summary["gyroids_wild_spawned"] = int(summary.get("gyroids_wild_spawned", 0)) + int(gy_sum.get("wild_spawned", 0))
				for ac_g in (gy_sum.get("touched_acres", []) as Array):
					var acvg := ac_g as Vector2i
					if not touched_acres.has(acvg):
						touched_acres.append(acvg)
			summary["weeds_added"] = int(summary["weeds_added"]) + _spawn_weeds(tile_map, world_seed, dk, weed_want, ro_cache)
			summary["branches_added"] = int(summary["branches_added"]) + _replenish_branches(tile_map, trees, world_seed, dk, ro_cache)
			summary["stones_added"] = int(summary.get("stones_added", 0)) + _replenish_stones(tile_map, trees, world_seed, dk, ro_cache)
			summary["shells_added"] = int(summary["shells_added"]) + _replenish_shells(tile_map, trees, db, world_seed, dk, ro_cache)
			summary["lake_forage_added"] = int(summary.get("lake_forage_added", 0)) + _replenish_lake_forage(tile_map, trees, db, world_seed, dk, rained_yesterday, day_season, ro_cache)
			if rocks_dig != null and rocks_dig.has_method("on_day_rollover"):
				var r_sum: Dictionary = rocks_dig.call("on_day_rollover", tile_map, world_seed, dk, ro_cache.get("checkin_clearings", {}))
				var r_added := int(r_sum.get("rocks_respawned", 0))
				summary["rocks_respawned"] = int(summary.get("rocks_respawned", 0)) + r_added
				if r_added > 0 and not ro_cache.is_empty():
					_refresh_cache_rocks(tile_map, ro_cache)
			if sky_gifts != null and sky_gifts.has_method("spawn_daily_bottle"):
				sky_gifts.call("spawn_daily_bottle", tile_map, diy, db, world_seed, dk, m8_seasonal, clock, ro_cache.get("checkin_clearings", {}), ro_cache.get("shore_nav"))
		if m3_home != null and m3_home.has_method("complete_pending_upgrade"):
			m3_home.call("complete_pending_upgrade", tile_map, nook_miles)
		if m4_villagers != null and m4_villagers.has_method("on_day_rollover"):
			var vs_sum: Dictionary = m4_villagers.call("on_day_rollover", db, tile_map, world_seed, dk)
			if not String(vs_sum.get("campsite_visitor", "")).is_empty():
				summary["campsite_visitor"] = String(vs_sum.get("campsite_visitor", ""))
		if not is_mgr_only_loop and m3_shop != null and m3_shop.has_method("maybe_advance_t2"):
			var t2_res: Dictionary = m3_shop.call("maybe_advance_t2", dk, m5_visitors, tile_map) as Dictionary
			if bool(t2_res.get("upgraded_t2", false)):
				summary["shop_upgraded_t2"] = true
			elif bool(t2_res.get("pending_t2", false)):
				summary["shop_t2_pending"] = true
		if not is_mgr_only_loop and m3_shop != null and m3_shop.has_method("on_day_rollover"):
			m3_shop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, dk)
		if not is_mgr_only_loop and m5_tailor != null and m5_tailor.has_method("on_day_rollover"):
			var tl_r: Dictionary = m5_tailor.call("on_day_rollover", dk, tile_map, db, world_seed) as Dictionary
			if bool(tl_r.get("opened_shop", false)):
				summary["tailor_opened"] = true
		if not is_mgr_only_loop and m5_visitors != null:
			if m5_visitors.has_method("close_visit"):
				m5_visitors.call("close_visit", dk, tile_map)
			if m5_visitors.has_method("ensure_week_plan"):
				var shop_stg_now := int(m3_shop.get("stage")) if m3_shop != null else 0
				var tailor_stg_now := int(m5_tailor.get("stage")) if m5_tailor != null else 0
				var fangsha_ok := (shop_stg_now >= 1 and tailor_stg_now < 2)
				m5_visitors.call("ensure_week_plan", IsleClockScript.get_week_id_for_day_key(dk), world_seed, fangsha_ok, clock.hemisphere)
			if m5_visitors.has_method("flush_ledger"):
				summary["visitor_mail_sent"] = int(summary.get("visitor_mail_sent", 0)) + int(m5_visitors.call("flush_ledger", dk, m3_mailbox))
		if m5_starlight != null and m5_starlight.has_method("payout_if_due"):
			var w_raw: Variant = m5_starlight.get("wished")
			var has_wishes := (w_raw is Array) and not (w_raw as Array).is_empty()
			if (not is_mgr_only_loop) or has_wishes:
				var sl_r: Dictionary = m5_starlight.call("payout_if_due", dk, tile_map, m3_mailbox, world_seed, clock.high_water_day_key) as Dictionary
				if bool(sl_r.get("settled", false)):
					summary["star_shards_settled"] = int(summary.get("star_shards_settled", 0)) + int(sl_r.get("total", 0))
		if m5_diving != null and m5_diving.has_method("on_day"):
			m5_diving.call("on_day", dk)
		if m3_stop != null and m3_stop.has_method("on_day_rollover"):
			# Use the EXACT calendar year-month for simulated day `dk` (handles multi-month absence accurately!)
			var ym_s := IsleClockScript.get_game_day_ym(dk)
			m3_stop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, dk, ym_s)
	summary["touched_acres"] = touched_acres

	var cur_dk := clock.get_current_day_key()
	var is_mgr_only_ro := m4_villagers != null and bool(m4_villagers.get("manager_only"))
	# Opus §1.4 & §5 #5: Open visitor & bury castaway parts ONLY for today (`cur_dk == hw`), NEVER 30x across skipped days! (Disabled in 2-resident core mode.)
	if not is_mgr_only_ro and m5_visitors != null and cur_dk == clock.high_water_day_key:
		if m5_visitors.has_method("ensure_week_plan"):
			var s_now := int(m3_shop.get("stage")) if m3_shop != null else 0
			var t_now := int(m5_tailor.get("stage")) if m5_tailor != null else 0
			m5_visitors.call("ensure_week_plan", IsleClockScript.get_week_id_for_day_key(cur_dk), world_seed, s_now >= 1 and t_now < 2, clock.hemisphere)
		if m5_visitors.has_method("open_visit"):
			var ov: Dictionary = m5_visitors.call("open_visit", cur_dk, clock.high_water_day_key, tile_map, world_seed) as Dictionary
			summary["visitors_opened"] = ov.get("opened", [])

	# Ungraded Natural Homestead Progression & Floral Ecology (no star scoring, no Sunday HHA mail!)
	var m3_onb: Variant = m3.get("onboarding", null)
	if m6_island_eval != null and cur_dk == clock.high_water_day_key:
		var has_formal_home := (m3_home != null and int(m3_home.get("stage")) >= 1) or (m4_town_hall != null and int(m4_town_hall.get("stage")) >= 1)
		if has_formal_home and m3_onb != null and bool(m3_onb.get("phone_unlocked")) and not bool(m6_island_eval.get("island_designer_unlocked")):
			m6_island_eval.set("island_designer_unlocked", true)
			if m3_onb.has_method("unlock_app"):
				m3_onb.call("unlock_app", "designer")
		if not is_mgr_only_ro:
			if has_formal_home and m6_concert != null and not bool(m6_concert.get("unlocked")):
				m6_concert.call("unlock_from_3star")
			if m6_concert != null and m6_concert.has_method("on_day_rollover"):
				m6_concert.call("on_day_rollover", cur_dk)
		# Natural Cliff-Edge Lily-of-the-Valley & Golden Watering Can unlock on settled thriving floral islands
		if has_formal_home and not rolled_back and not sim_days.is_empty():
			var lily_res: Dictionary = m6_island_eval.call("try_spawn_weekly_lily", tile_map, world_seed, cur_dk, clock.high_water_day_key) as Dictionary
			if bool(lily_res.get("spawned", false)):
				summary["lily_spawned"] = true
				var l_ac: Vector2i = lily_res.get("acre", Vector2i(-1, -1)) as Vector2i
				if l_ac.x >= 0 and not touched_acres.has(l_ac):
					touched_acres.append(l_ac)
					summary["touched_acres"] = touched_acres
			if diy != null and not bool(m6_island_eval.get("golden_can_diy_granted")):
				var gc_ro: Dictionary = m6_island_eval.call("grant_golden_can_if_eligible", tile_map, diy, nook_miles) as Dictionary
				if bool(gc_ro.get("ok", false)) and not bool(gc_ro.get("already_granted", false)):
					summary["golden_can_granted"] = true
					if m3_mailbox != null and m3_mailbox.has_method("deliver_letter"):
						m3_mailbox.call("deliver_letter", "园艺手记", "花木繁茂 · 金色浇水壶配方", "你悉心照料的花园已在风里连成一片花海，金色浇水壶的手作配方已收录进你的手册。", cur_dk, {})
		# Seaside Cafe Cabin auto-build once settled (disabled in 2-resident manager_only core mode)
		var cafe_elig_ro := 3 if (has_formal_home or int(m6_island_eval.get("cached_stars")) >= 3) else 1
		if not is_mgr_only_ro and m7_cafe != null and cafe_elig_ro >= 3 and not bool(m7_cafe.get("is_open")):
			var pc_ro: Vector2i = m3.get("player_cell", Vector2i(-1, -1)) as Vector2i
			var occ_ro: Array[Vector2i] = []
			for ov in (m3.get("npc_cells", []) as Array):
				if ov is Vector2i:
					occ_ro.append(ov as Vector2i)
			var cf_res: Dictionary = m7_cafe.call("try_open_seaside_cabin", tile_map, cafe_elig_ro, cur_dk, m3_mailbox, pc_ro, occ_ro) as Dictionary
			if bool(cf_res.get("opened_now", false)):
				summary["cafe_opened"] = true
				for ac_cf in (cf_res.get("touched_acres", []) as Array):
					var acvcf := ac_cf as Vector2i
					if not touched_acres.has(acvcf):
						touched_acres.append(acvcf)
				summary["touched_acres"] = touched_acres
			elif not bool(cf_res.get("ok", true)):
				var cf_reason := String(cf_res.get("reason", "cafe_open_failed"))
				summary["cafe_open_reason"] = cf_reason
				if cf_reason != "no_4x3_site":
					summary["ok"] = false
					summary["reason"] = cf_reason
	# Ensure shop & nook_stop initialized for Day 1 even if sim_days empty on first boot
	if not is_mgr_only_ro and m3_shop != null and int(m3_shop.get("stock_day_key")) < 0:
		m3_shop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, cur_dk)
	if m3_stop != null and int(m3_stop.get("daily_specials_day")) < 0:
		m3_stop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, cur_dk, IsleClockScript.get_game_day_ym(cur_dk))

	# M8: Seasonal Events day rollover (Cherry Blossom picnic DIY gift & stale derby reset!)
	if m8_seasonal != null and m8_seasonal.has_method("on_day_rollover"):
		var s8_res: Dictionary = m8_seasonal.call("on_day_rollover", cur_dk, clock.high_water_day_key, clock.hemisphere, rolled_back, diy, m3_mailbox, nook_miles) as Dictionary
		if bool(s8_res.get("sakura_picnic_granted", false)):
			summary["sakura_picnic_granted"] = true

	# Only refresh daily excursion notes on forward rollover or initial Day-1 bootstrap (NEVER on rollback!)
	if nook_miles != null and not rolled_back and (delta_days > 0 or not sim_days.is_empty() or nook_miles.plus_day_key < 0):
		var deal_dk := maxi(cur_dk, clock.high_water_day_key)
		nook_miles.refresh_daily_plus_cards(deal_dk, world_seed, {
			"is_lake": tile_map != null and tile_map.is_lake(),
			"is_raining": IsleWeatherScript.is_precipitating(world_seed, deal_dk, clock.hemisphere),
			"manager_only": is_mgr_only_ro,
		})
	if not rolled_back and (delta_days > 0 or not sim_days.is_empty()) and _has_any_migration_overflow(m3):
		summary["migration_overflow_mailed"] = _drain_all_migration_overflow(m3, db, cur_dk)
	if trees != null and trees.daily_secret_day < 0:
		trees.roll_daily_tree_secrets(cur_dk, world_seed)
	return summary


static func _build_rollover_cache(tile_map: IsleTileMapScript) -> Dictionary:
	var weeds := 0
	var branches := 0
	var stones := 0
	var shell_ids: Array[String] = []
	var forage_ids: Array[String] = []
	var tree_cells: Array[Vector2i] = []
	var rock_cells: Array[Vector2i] = []
	var cedar_cells: Array[Vector2i] = []
	var hardwood_cells: Array[Vector2i] = []
	for p_v in tile_map.placements.values():
		var p := p_v as Dictionary
		var pk := String(p.get("kind", ""))
		if pk == "weed":
			weeds += 1
		elif pk == "shell":
			shell_ids.append(p.id)
		elif pk == "lake_forage":
			forage_ids.append(p.id)
		elif pk == "ground_item":
			var iid := String(p.get("item_id", ""))
			if iid == "tree_branch":
				branches += 1
			elif iid == "stone":
				stones += 1
		elif pk == "rock":
			rock_cells.append(Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0))))
		elif IsleTreesScript.is_tree_kind(pk):
			var c_t := Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0)))
			tree_cells.append(c_t)
			if pk == "cedar_tree":
				cedar_cells.append(c_t)
			elif pk == "hardwood_tree":
				hardwood_cells.append(c_t)
		elif pk == "stump":
			hardwood_cells.append(Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0))))

	var beach_cells: Array[Vector2i] = []
	var shore_cells: Array[Vector2i] = []
	var glade_cells: Array[Vector2i] = []
	if tile_map.is_lake():
		var inner := IsleTileMapScript.INNER_CELLS
		for cz in range(inner.position.y, inner.end.y):
			for cx in range(inner.position.x, inner.end.x):
				var shore := tile_map.is_low_shore(cx, cz)
				if not shore and ((cx * 37 + cz * 17) % 19 != 0 or tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS):
					continue
				if tile_map.is_gatehouse_cell(cx, cz) or tile_map.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
					continue
				if tile_map.is_bridge_or_abutment_cell(cx, cz) or tile_map.is_ramp_or_approach_cell(cx, cz):
					continue
				if shore:
					shore_cells.append(Vector2i(cx, cz))
				else:
					glade_cells.append(Vector2i(cx, cz))
	else:
		for cz in range(4, IsleTileMapScript.HEIGHT - 4):
			for cx in range(4, IsleTileMapScript.WIDTH - 4):
				if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.BEACH:
					beach_cells.append(Vector2i(cx, cz))

	var po := tile_map.get_plaza_origin()
	var p_mid := Vector2i(po.x + 3, po.y + 2)
	var plaza_stone_cells: Array[Vector2i] = []
	for dz in range(-10, 11):
		for dx in range(-10, 11):
			var tx := p_mid.x + dx
			var tz := p_mid.y + dz
			if not IsleTileMapScript.in_bounds(tx, tz):
				continue
			if tile_map.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS or tile_map.get_height(tx, tz) != 1:
				continue
			if tile_map.get_path(tx, tz) != IsleTileMapScript.PathKind.NONE or tile_map.is_gatehouse_cell(tx, tz):
				continue
			plaza_stone_cells.append(Vector2i(tx, tz))

	return {
		"weeds": weeds,
		"branches": branches,
		"stones": stones,
		"shell_ids": shell_ids,
		"forage_ids": forage_ids,
		"tree_cells": tree_cells,
		"rock_cells": rock_cells,
		"cedar_cells": cedar_cells,
		"hardwood_cells": hardwood_cells,
		"beach_cells": beach_cells,
		"shore_cells": shore_cells,
		"glade_cells": glade_cells,
		"plaza_stone_cells": plaza_stone_cells,
	}


static func _refresh_cache_rocks(tile_map: IsleTileMapScript, ro_cache: Dictionary) -> void:
	var rock_cells: Array[Vector2i] = []
	for p_v in tile_map.placements.values():
		var p := p_v as Dictionary
		if String(p.get("kind", "")) == "rock":
			rock_cells.append(Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0))))
	ro_cache["rock_cells"] = rock_cells


static func _count_kind(tile_map: IsleTileMapScript, kind_name: String, item_filter: String = "") -> int:
	var n := 0
	for p_v in tile_map.placements.values():
		var p := p_v as Dictionary
		if String(p.get("kind", "")) == kind_name:
			if item_filter.is_empty() or String(p.get("item_id", "")) == item_filter:
				n += 1
	return n


static func _spawn_weeds(tile_map: IsleTileMapScript, world_seed: int, dk: int, want: int, ro_cache: Dictionary = {}) -> int:
	var cur := int(ro_cache["weeds"]) if ro_cache.has("weeds") else _count_kind(tile_map, "weed")
	var to_add := mini(want, maxi(0, MAX_WEEDS - cur))
	if to_add <= 0:
		return 0
	var rng := IsleRngScript.for_stream(world_seed, "daily_weeds", dk)
	var added := 0
	for attempt in range(to_add * 12):
		if added >= to_add:
			break
		var cx := rng.randi_range(12, IsleTileMapScript.WIDTH - 13)
		var cz := rng.randi_range(12, IsleTileMapScript.HEIGHT - 14)
		if ro_cache.has("checkin_clearings") and ro_cache.checkin_clearings.has(Vector2i(cx, cz)):
			continue
		if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
			continue
		if tile_map.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
			continue
		if not tile_map.get_any_placement_at(cx, cz).is_empty() or tile_map.has_low_voxel_block_in_cell(cx, cz):
			continue
		var pid := "weed_d%d_%d_%d" % [dk, cx, cz]
		if tile_map.add_placement({"id": pid, "kind": "weed", "cx": cx, "cz": cz, "w": 1, "h": 1, "blocking": false}):
			added += 1
	if ro_cache.has("weeds"):
		ro_cache["weeds"] = cur + added
	return added


static func _replenish_branches(tile_map: IsleTileMapScript, trees: IsleTreesScript, world_seed: int, dk: int, ro_cache: Dictionary = {}) -> int:
	if trees == null:
		return 0
	var cur := int(ro_cache["branches"]) if ro_cache.has("branches") else _count_kind(tile_map, "ground_item", "tree_branch")
	var want := maxi(0, MAX_DAILY_BRANCHES - cur)
	if want <= 0:
		return 0
	var tree_cells: Array[Vector2i] = []
	if ro_cache.has("tree_cells"):
		tree_cells = (ro_cache["tree_cells"] as Array[Vector2i]).duplicate()
	else:
		for p_v in tile_map.placements.values():
			var p := p_v as Dictionary
			if IsleTreesScript.is_tree_kind(String(p.get("kind", ""))):
				tree_cells.append(Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0))))
	if tree_cells.is_empty():
		return 0
	var rng := IsleRngScript.for_stream(world_seed, "daily_branches", dk)
	rng.shuffle(tree_cells)
	var added := 0
	for tc in tree_cells:
		if added >= want:
			break
		var spots := trees.find_free_drop_cells(tc.x, tc.y, 1)
		if not spots.is_empty() and ro_cache.has("checkin_clearings") and ro_cache.checkin_clearings.has(spots[0]):
			continue
		if not spots.is_empty():
			var g := trees.spawn_ground_item(spots[0].x, spots[0].y, "tree_branch", 1)
			if not g.is_empty():
				added += 1
	if ro_cache.has("branches"):
		ro_cache["branches"] = cur + added
	return added


static func _replenish_stones(tile_map: IsleTileMapScript, trees: IsleTreesScript, world_seed: int, dk: int, ro_cache: Dictionary = {}) -> int:
	if trees == null or tile_map == null:
		return 0
	var cur := 0
	var anchor_cells: Array[Vector2i] = []
	if ro_cache.has("stones") and ro_cache.has("rock_cells"):
		cur = int(ro_cache["stones"])
		anchor_cells = (ro_cache["rock_cells"] as Array[Vector2i]).duplicate()
	else:
		for p_v in tile_map.placements.values():
			var p := p_v as Dictionary
			var pk := String(p.get("kind", ""))
			if pk == "ground_item" and String(p.get("item_id", "")) == "stone":
				cur += 1
			elif pk == "rock":
				anchor_cells.append(Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0))))
	var want := maxi(0, MAX_DAILY_STONES - cur)
	if want <= 0:
		return 0
	var rng := IsleRngScript.for_stream(world_seed, "daily_stones", dk)
	rng.shuffle(anchor_cells)
	var added := 0
	for rc in anchor_cells:
		if added >= want:
			break
		var spots := trees.find_free_drop_cells(rc.x, rc.y, 1)
		if not spots.is_empty() and ro_cache.has("checkin_clearings") and ro_cache.checkin_clearings.has(spots[0]):
			continue
		if not spots.is_empty() and tile_map.get_path(spots[0].x, spots[0].y) == IsleTileMapScript.PathKind.NONE:
			var g := trees.spawn_ground_item(spots[0].x, spots[0].y, "stone", 1)
			if not g.is_empty():
				added += 1
	if added < want:
		var candidates: Array[Vector2i] = []
		if ro_cache.has("plaza_stone_cells"):
			for pc_c: Vector2i in (ro_cache["plaza_stone_cells"] as Array[Vector2i]):
				if ro_cache.has("checkin_clearings") and ro_cache.checkin_clearings.has(pc_c):
					continue
				if tile_map.get_any_placement_at(pc_c.x, pc_c.y).is_empty():
					candidates.append(pc_c)
		else:
			var po := tile_map.get_plaza_origin()
			var p_mid := Vector2i(po.x + 3, po.y + 2)
			for dz in range(-10, 11):
				for dx in range(-10, 11):
					var tx := p_mid.x + dx
					var tz := p_mid.y + dz
					if not IsleTileMapScript.in_bounds(tx, tz):
						continue
					if tile_map.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS or tile_map.get_height(tx, tz) != 1:
						continue
					if tile_map.get_path(tx, tz) != IsleTileMapScript.PathKind.NONE or tile_map.is_gatehouse_cell(tx, tz):
						continue
					if not tile_map.get_any_placement_at(tx, tz).is_empty():
						continue
					candidates.append(Vector2i(tx, tz))
		rng.shuffle(candidates)
		for cc in candidates:
			if added >= want:
				break
			var g2 := trees.spawn_ground_item(cc.x, cc.y, "stone", 1)
			if not g2.is_empty():
				added += 1
	if ro_cache.has("stones"):
		ro_cache["stones"] = cur + added
	return added


static func _shore_nav(tile_map: IsleTileMapScript, pools: Dictionary) -> Nav:
	if not pools.has("shore_nav"):
		pools.shore_nav = Nav.new()
		pools.shore_nav.setup(tile_map)
	return pools.shore_nav


static func _replenish_shells(tile_map: IsleTileMapScript, trees: IsleTreesScript, db: IsleContentDBScript, world_seed: int, dk: int, ro_cache: Dictionary = {}) -> int:
	if trees == null or db == null:
		return 0
	if tile_map.is_lake():
		return 0
	var pools := ro_cache if ro_cache.has("beach_cells") else _build_rollover_cache(tile_map)
	var nav := _shore_nav(tile_map, pools)
	var dock := tile_map.get_airport_tile()
	# After arrival residents can explore beyond the beach on foot using
	# one-tier hops and cross channels with the pole.
	var explore := not pools.has("checkin_clearings")
	var stranded: Array[Dictionary] = []
	for pid: String in pools.shell_ids:
		var p: Dictionary = tile_map.placements[pid]
		if not nav.are_cells_connected(dock, Vector2i(p.cx, p.cz), explore, explore):
			stranded.append(p)
	var want := maxi(0, MAX_BEACH_SHELLS - pools.shell_ids.size())
	if want == 0 and stranded.is_empty():
		return 0
	var pool := db.get_shell_pool()
	if pool.is_empty():
		return 0
	var beach_cells: Array[Vector2i] = []
	for c: Vector2i in pools.beach_cells:
		if not tile_map.is_gatehouse_cell(c.x, c.y) and tile_map.get_any_placement_at(c.x, c.y).is_empty():
			beach_cells.append(c)
	var rng := IsleRngScript.for_stream(world_seed, "daily_shells", dk)
	rng.shuffle(beach_cells)
	var added := 0
	for bc in beach_cells:
		if added >= want and stranded.is_empty():
			break
		if not nav.are_cells_connected(dock, bc, explore, explore):
			continue
		if not stranded.is_empty():
			var moved: Dictionary = stranded.back().duplicate()
			moved.cx = bc.x
			moved.cz = bc.y
			if tile_map.update_placement(moved.id, moved):
				stranded.pop_back()
			continue
		var sid := pool[rng.randi_range(0, pool.size() - 1)]
		var g := trees.spawn_ground_item(bc.x, bc.y, sid, 1, "shell")
		if not g.is_empty():
			pools.shell_ids.append(g.id)
			added += 1
	return added


static func _take_next_tree_drop(
	tile_map: IsleTileMapScript,
	trees: IsleTreesScript,
	tree_list: Array[Vector2i],
	cursor_box: Array[int],
	used: Dictionary,
	reachable: Callable
) -> Vector2i:
	## Lazily pops a free, non-path, deduplicated drop cell around the shuffled tree pool.
	var idx := cursor_box[0]
	var n := tree_list.size()
	while idx < n:
		var tc := tree_list[idx]
		idx += 1
		var sp := trees.find_free_drop_cells(tc.x, tc.y, 2)
		for cand in sp:
			if used.has(cand) or not reachable.call(cand):
				continue
			if tile_map.get_path(cand.x, cand.y) != IsleTileMapScript.PathKind.NONE:
				continue
			cursor_box[0] = idx
			return cand
	cursor_box[0] = n
	return Vector2i(-1, -1)


static func _take_next_free_cell(
	tile_map: IsleTileMapScript,
	cell_list: Array[Vector2i],
	cursor_box: Array[int],
	used: Dictionary,
	reachable: Callable
) -> Vector2i:
	var idx := cursor_box[0]
	var n := cell_list.size()
	while idx < n:
		var c := cell_list[idx]
		idx += 1
		if used.has(c) or not reachable.call(c):
			continue
		if not tile_map.get_any_placement_at(c.x, c.y).is_empty():
			continue
		cursor_box[0] = idx
		return c
	cursor_box[0] = n
	return Vector2i(-1, -1)


static func _replenish_lake_forage(
	tile_map: IsleTileMapScript,
	trees: IsleTreesScript,
	db: IsleContentDBScript,
	world_seed: int,
	dk: int,
	rained_yesterday: bool = false,
	season_id: String = "summer",
	ro_cache: Dictionary = {}
) -> int:
	## Deterministic Lake District daily foraging spawner (forest mushrooms, cedar/oak drops,
	## lakeside jade pebbles/driftwood & wild berries). Post-rain mornings boost wild mushroom spawns!
	if trees == null or db == null or tile_map == null or not tile_map.is_lake():
		return 0
	var cap := MAX_LAKE_FORAGE_RAIN if rained_yesterday else MAX_LAKE_FORAGE
	var pools := ro_cache if ro_cache.has("cedar_cells") else _build_rollover_cache(tile_map)
	var nav := _shore_nav(tile_map, pools)
	var dock := tile_map.get_airport_tile()
	var allow_vault := not pools.has("checkin_clearings")
	var reachable := func(c: Vector2i) -> bool:
		return nav.are_cells_connected(dock, c, allow_vault)
	var stranded: Array[Dictionary] = []
	for pid: String in pools.forage_ids:
		var p: Dictionary = tile_map.placements[pid]
		if not reachable.call(Vector2i(p.cx, p.cz)):
			stranded.append(p)
	var want := maxi(0, cap - pools.forage_ids.size())
	if want == 0 and stranded.is_empty():
		return 0

	var cedar_trees := (pools["cedar_cells"] as Array[Vector2i]).duplicate()
	var hardwood_trees := (pools["hardwood_cells"] as Array[Vector2i]).duplicate()
	var shore_spots: Array[Vector2i] = []
	var glade_spots: Array[Vector2i] = []
	for c: Vector2i in pools.shore_cells:
		if tile_map.get_any_placement_at(c.x, c.y).is_empty():
			shore_spots.append(c)
	for c: Vector2i in pools.glade_cells:
		if tile_map.get_any_placement_at(c.x, c.y).is_empty():
			glade_spots.append(c)

	var rng := IsleRngScript.for_stream(world_seed, "daily_lake_forage", dk)
	rng.shuffle(cedar_trees)
	rng.shuffle(hardwood_trees)
	rng.shuffle(shore_spots)
	rng.shuffle(glade_spots)

	var pine_cur: Array[int] = [0]
	var hw_cur: Array[int] = [0]
	var shore_cur: Array[int] = [0]
	var glade_cur: Array[int] = [0]
	var added := 0
	var used: Dictionary = ro_cache.get("checkin_clearings", {}).duplicate()

	# Older saves can have the entire quota on isolated islands. Move only
	# natural forage, preserving its identity and leaving player drops alone.
	for p in stranded:
		var dst := Vector2i(-1, -1)
		match p.item_id:
			"forage_driftwood", "forage_river_pebble":
				dst = _take_next_free_cell(tile_map, shore_spots, shore_cur, used, reachable)
			"forage_pinecone", "forage_pine_mushroom":
				dst = _take_next_tree_drop(tile_map, trees, cedar_trees, pine_cur, used, reachable)
			"forage_chanterelle", "forage_acorn", "forage_moss_cap":
				dst = _take_next_tree_drop(tile_map, trees, hardwood_trees, hw_cur, used, reachable)
		if dst.x < 0:
			dst = _take_next_free_cell(tile_map, glade_spots, glade_cur, used, reachable)
		if dst.x >= 0:
			var moved := p.duplicate()
			moved.cx = dst.x
			moved.cz = dst.y
			tile_map.update_placement(p.id, moved)

	# Normalized cumulative cutoffs so wild berries remain reachable even after rain ([0.56, 0.74, 0.90, 1.00])!
	var mush_cut := 0.56 if rained_yesterday else 0.36
	var cone_cut := 0.74 if rained_yesterday else 0.60
	var shore_cut := 0.90 if rained_yesterday else 0.84

	for _slot_idx in range(want):
		var roll := rng.randf()
		var chosen_id := ""
		var chosen_cell := Vector2i(-1, -1)

		if roll < mush_cut:
			var pine_chance := 0.30 if rained_yesterday else 0.14
			if season_id == "autumn":
				pine_chance = minf(0.45, pine_chance * 1.5)
			var m_roll := rng.randf()
			if m_roll < pine_chance:
				chosen_cell = _take_next_tree_drop(tile_map, trees, cedar_trees, pine_cur, used, reachable)
				if chosen_cell.x >= 0:
					chosen_id = "forage_pine_mushroom"
			if chosen_cell.x < 0 and m_roll < pine_chance + 0.38:
				chosen_cell = _take_next_tree_drop(tile_map, trees, hardwood_trees, hw_cur, used, reachable)
				if chosen_cell.x >= 0:
					chosen_id = "forage_chanterelle"
			if chosen_cell.x < 0:
				chosen_cell = _take_next_tree_drop(tile_map, trees, hardwood_trees, hw_cur, used, reachable)
				if chosen_cell.x >= 0:
					chosen_id = "forage_moss_cap"
			if chosen_cell.x < 0:
				chosen_cell = _take_next_tree_drop(tile_map, trees, cedar_trees, pine_cur, used, reachable)
				if chosen_cell.x >= 0:
					chosen_id = "forage_moss_cap"
		elif roll < cone_cut:
			if rng.randf() < 0.55:
				chosen_cell = _take_next_tree_drop(tile_map, trees, cedar_trees, pine_cur, used, reachable)
				if chosen_cell.x >= 0:
					chosen_id = "forage_pinecone"
			if chosen_cell.x < 0:
				chosen_cell = _take_next_tree_drop(tile_map, trees, hardwood_trees, hw_cur, used, reachable)
				if chosen_cell.x >= 0:
					chosen_id = "forage_acorn"
		elif roll < shore_cut:
			chosen_cell = _take_next_free_cell(tile_map, shore_spots, shore_cur, used, reachable)
			if chosen_cell.x >= 0:
				chosen_id = "forage_driftwood" if (rng.randf() < (0.48 if rained_yesterday else 0.36)) else "forage_river_pebble"
		elif season_id != "winter":
			chosen_cell = _take_next_free_cell(tile_map, glade_spots, glade_cur, used, reachable)
			if chosen_cell.x >= 0:
				chosen_id = "forage_wild_berry"

		# Fallback to any remaining bucket so budget is filled cleanly
		if chosen_cell.x < 0:
			chosen_cell = _take_next_free_cell(tile_map, shore_spots, shore_cur, used, reachable)
			if chosen_cell.x >= 0:
				chosen_id = "forage_river_pebble"
		if chosen_cell.x < 0:
			chosen_cell = _take_next_tree_drop(tile_map, trees, cedar_trees, pine_cur, used, reachable)
			if chosen_cell.x >= 0:
				chosen_id = "forage_pinecone"
		if chosen_cell.x < 0:
			chosen_cell = _take_next_tree_drop(tile_map, trees, hardwood_trees, hw_cur, used, reachable)
			if chosen_cell.x >= 0:
				chosen_id = "forage_acorn"
		if chosen_cell.x < 0:
			chosen_cell = _take_next_free_cell(tile_map, glade_spots, glade_cur, used, reachable)
			if chosen_cell.x >= 0:
				chosen_id = "forage_wild_berry" if season_id != "winter" else "forage_pinecone"
		if chosen_cell.x < 0:
			break
		if used.has(chosen_cell) or not db.has_item(chosen_id):
			continue
		used[chosen_cell] = true
		var spawned := trees.spawn_ground_item(chosen_cell.x, chosen_cell.y, chosen_id, 1, "lake_forage")
		if not spawned.is_empty():
			added += 1
			pools.forage_ids.append(spawned.id)
	return added
