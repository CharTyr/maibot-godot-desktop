extends SceneTree
## G10 / G11 Cabin Themes & Exhibition Headless Verification Suite (`isle_cabin_theme_exhibition_check.gd`):
##   - G10 `IsleUgcRegistry` `exhibition` (`exhibit_plinth_0`, `exhibit_plinth_1`, `plaza_easel`):
##     * Atomic escrow & reclaim preserving full `meta` (zero duplication)
##     * `IsleDesigns.delete_slot` cascades cleanly to `plaza_easel` (and emits `slot_deleted`)
##     * Offline Partner `placard_note == ""` (zero invented prose)
##     * Max 1 seasonal `+200 印记` stamp per season, strictly `0 G`
##     * `IsleCabin.valid()` stays 100% clean (zero UGC / exhibition state in `cabin.stock` or `cabin.rooms`)
##   - G11 `IsleCabin` Pop-Up Partner Themes:
##     * Lossless `layout_version = 3 -> 4` migration in `from_dict` & strict `valid()`
##     * 8 biome-aware theme presets biasing 191 SKUs strictly within `BOAT_CAPACITY = 24`,
##       `STORAGE_CAPACITY = 160`, `shop_occupied` lock, and Lake wetsuit filter
##     * 100% canonical fixed `G` pricing across all featured SKUs
##     * `cabin_themes_visited` stamp stat tracking & v4 roundtrip persistence.

const ValleyCatalogScript = preload("res://scripts/valley_catalog.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleUgcRegistryScript = preload("res://scripts/isle/agents/isle_ugc_registry.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleCabinScript = preload("res://scripts/isle/facilities/isle_cabin.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")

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
	print("=== MaiValley G10 Exhibition Escrow & G11 Cabin Pop-Up Themes Check ===")
	var catalog := ValleyCatalogScript.new()
	catalog.load_all()
	var db := IsleContentDBScript.new()
	db.load_all()
	_assert(not db.items.is_empty() and catalog.blocks.size() > 0, "0.1 ContentDB & ValleyCatalog load cleanly")

	_test_g10_exhibition_escrow_and_design_cascade(catalog, db)
	_test_g11_cabin_v3_v4_themes_and_pricing(db)

	_assert(_sections_done == 2, "9.1 All test sections completed without runtime abort", _sections_done)

	if _fail > 0:
		printerr("ISLE_CABIN_THEME_EXHIBITION_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_CABIN_THEME_EXHIBITION_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _test_g10_exhibition_escrow_and_design_cascade(catalog: ValleyCatalogScript, db: IsleContentDBScript) -> void:
	print("-- 1. G10 Exhibition Escrow, Design Cascade, Offline Parity & Cabin Isolation --")
	var ugc := IsleUgcRegistryScript.new()
	ugc.setup(db, catalog, null, "ex_slot", true)
	ugc.reset_fresh(2026)

	var designs := IsleDesignsScript.new()
	designs.reset_fresh()
	designs.ensure_presets()
	designs.bind_ugc_registry(ugc)

	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)
	var home := IsleHomeScript.new()
	home.reset_fresh(2026)
	home.stage = 1
	var villagers := IsleVillagersScript.new()
	villagers.reset_fresh(2026)
	villagers.roster["starter_uchi"] = {
		"id": "starter_uchi",
		"name": "小满搭档",
		"inventory": [
			{"id": "furn_tea_set", "qty": 1, "durability": 0, "variant": "sage", "meta": {"craft_series": "celadon", "edition": "autumn_tea"}},
		],
	}
	var wallet := IsleWalletScript.new()
	wallet.reset_fresh()
	var miles_start := wallet.miles
	var bells_start := wallet.pocket_bells + wallet.abd_bells
	var nook_miles := IsleNookMilesScript.new()
	nook_miles.reset_fresh()

	# 1.1 Exhibition slot definitions & owners
	_assert(IsleUgcRegistryScript.EXHIBITION_SLOTS == ["exhibit_plinth_0", "exhibit_plinth_1", "plaza_easel"], "1.1 EXHIBITION_SLOTS defines plinth_0, plinth_1, plaza_easel")
	_assert(IsleUgcRegistryScript.get_exhibition_slot_owner("exhibit_plinth_0") == "clover" and IsleUgcRegistryScript.get_exhibition_slot_owner("exhibit_plinth_1") == "starter_uchi" and IsleUgcRegistryScript.get_exhibition_slot_owner("plaza_easel") == "clover", "1.2 Exhibition slot ownership mapping matches contract")

	# 1.2 Atomic escrow of Hero item preserving full meta + seasonal +200 miles stamp (0 G)
	var vase_meta := {"craft_series": "atelier", "author_name": "麦麦", "edition": "autumn_01"}
	pockets.add_item("furn_ceramic_vase", 1, -1, "amber", vase_meta)

	var wrong_owner := ugc.curate_exhibit_item("exhibit_plinth_0", "starter_uchi", "pocket", 0, {"pockets": pockets}, "越权展品", "", 10, "2026_autumn", false, nook_miles, wallet)
	_assert(not bool(wrong_owner.get("ok", true)) and String(wrong_owner.get("reason", "")) == "wrong_exhibit_owner", "1.3 Wrong owner rejected from Hero plinth", wrong_owner)

	var cur_hero := ugc.curate_exhibit_item("exhibit_plinth_0", "clover", "pocket", 0, {"pockets": pockets}, "秋瓷花瓶", "暖秋手作", 10, "2026_autumn", false, nook_miles, wallet)
	_assert(bool(cur_hero.get("ok", false)) and bool(cur_hero.get("stamp_awarded", false)) and int(cur_hero.get("miles_awarded", 0)) == 200 and int(cur_hero.get("bells_awarded", -1)) == 0, "1.4 Hero exhibit escrow awards first seasonal +200 miles & 0 G", cur_hero)
	_assert(pockets.get_slot(0).is_empty(), "1.5 Escrow atomically removes item from Hero pocket (zero duplication)")
	_assert(wallet.miles == miles_start + 200 and (wallet.pocket_bells + wallet.abd_bells) == bells_start, "1.6 Wallet reflects exact +200 miles and +0 G", [wallet.miles, wallet.pocket_bells + wallet.abd_bells])

	var sl0 := ugc.get_exhibition_slot("exhibit_plinth_0")
	var sl0_entry: Dictionary = sl0.get("item_entry", {}) as Dictionary
	_assert(String(sl0_entry.get("id", "")) == "furn_ceramic_vase" and String(sl0_entry.get("variant", "")) == "amber" and (sl0_entry.get("meta", {}) as Dictionary) == vase_meta, "1.7 Escrowed exhibit preserves exact variant & full meta", sl0_entry)

	# Occupied slot rejection
	pockets.add_item("furn_desk_lamp", 1)
	var occ_r := ugc.curate_exhibit_item("exhibit_plinth_0", "clover", "pocket", 0, {"pockets": pockets}, "占坑灯", "", 10, "2026_autumn", false, nook_miles, wallet)
	_assert(not bool(occ_r.get("ok", true)) and String(occ_r.get("reason", "")) == "slot_occupied", "1.8 Occupied exhibition plinth rejects second deposit", occ_r)

	# 1.3 Offline Partner curate: placard_note == "" & max 1 seasonal stamp per season & 0 G
	var cur_partner := ugc.curate_exhibit_item("exhibit_plinth_1", "starter_uchi", "villager_inv", 0, {"villagers": villagers}, "青瓷茶具", "离线绝对不能写入的臆造说明", 10, "2026_autumn", true, nook_miles, wallet)
	_assert(bool(cur_partner.get("ok", false)), "1.9 Offline Partner curates item from villager_inv onto exhibit_plinth_1", cur_partner)
	_assert(String(cur_partner.get("placard_note", "BAD")) == "" and String(ugc.get_exhibition_slot("exhibit_plinth_1").get("placard_note", "BAD")) == "", "1.10 Offline Partner placard_note strictly forced to empty string ''", cur_partner)
	_assert(not bool(cur_partner.get("stamp_awarded", true)) and int(cur_partner.get("miles_awarded", -1)) == 0 and int(cur_partner.get("bells_awarded", -1)) == 0, "1.11 Second exhibit in same season awards 0 extra miles (max 1 stamp/season) & 0 G", cur_partner)
	_assert(wallet.miles == miles_start + 200 and (wallet.pocket_bells + wallet.abd_bells) == bells_start, "1.12 Wallet unchanged on 2nd exhibit in same season", [wallet.miles, wallet.pocket_bells + wallet.abd_bells])
	_assert(((villagers.roster["starter_uchi"] as Dictionary).get("inventory", []) as Array).is_empty(), "1.13 Partner item atomically moved out of villager_inv into escrow")

	# 1.4 Atomic reclaim restores exact item & full meta back to owner container
	var rec_hero := ugc.reclaim_exhibit("exhibit_plinth_0", "clover", {"pockets": pockets, "home": home})
	_assert(bool(rec_hero.get("ok", false)) and ugc.get_exhibition_slot("exhibit_plinth_0").is_empty(), "1.14 Hero reclaims exhibit cleanly & frees plinth_0", rec_hero)
	var reclaimed_slot := {}
	for pi in range(pockets.slots.size()):
		if String((pockets.slots[pi] as Dictionary).get("id", "")) == "furn_ceramic_vase":
			reclaimed_slot = pockets.get_slot(pi)
			break
	_assert(String(reclaimed_slot.get("variant", "")) == "amber" and (reclaimed_slot.get("meta", {}) as Dictionary) == vase_meta, "1.15 Reclaimed Hero exhibit preserves exact variant & full meta", reclaimed_slot)

	var rec_partner := ugc.reclaim_exhibit("exhibit_plinth_1", "starter_uchi", {"villagers": villagers})
	var p_inv_after: Array = (villagers.roster["starter_uchi"] as Dictionary).get("inventory", []) as Array
	_assert(bool(rec_partner.get("ok", false)) and p_inv_after.size() == 1 and String((p_inv_after[0] as Dictionary).get("id", "")) == "furn_tea_set", "1.16 Partner reclaims exhibit back to villager_inv with meta intact", p_inv_after)

	# 1.5 IsleDesigns.delete_slot cascades cleanly to plaza_easel + emits slot_deleted + new season awards +200 miles
	var cur_des := ugc.curate_exhibit_design("plaza_easel", "clover", "des_preset_0", designs, "麦穗织画", "广场画架展示", 20, "2026_winter", false, nook_miles, wallet)
	_assert(bool(cur_des.get("ok", false)) and bool(cur_des.get("stamp_awarded", false)) and int(cur_des.get("miles_awarded", 0)) == 200 and int(cur_des.get("bells_awarded", -1)) == 0, "1.17 Plaza easel design exhibition works & new season 2026_winter awards +200 miles (0 G)", cur_des)
	_assert(String(ugc.get_exhibition_slot("plaza_easel").get("design_id", "")) == "des_preset_0", "1.18 plaza_easel holds design_id='des_preset_0'")

	var deleted_sig := [""]
	designs.slot_deleted.connect(func(did: String) -> void: deleted_sig[0] = did)
	var del_r := designs.delete_slot("des_preset_0", null, null, null) # Uses bound _ugc_registry_ref cascade!
	_assert(bool(del_r.get("ok", false)) and deleted_sig[0] == "des_preset_0", "1.19 IsleDesigns.delete_slot succeeds & emits slot_deleted", del_r)
	_assert(ugc.get_exhibition_slot("plaza_easel").is_empty(), "1.20 IsleDesigns.delete_slot cascades cleanly to empty plaza_easel", ugc.get_exhibition_slot("plaza_easel"))

	# 1.6 Exhibited UGC item persists via IsleUgcRegistry ONLY; IsleCabin stays 100% clean (zero UGC in stock/rooms)
	var ugc_val := IsleUgcValidatorScript.validate(catalog, {
		"name": "展台木凳",
		"place": "floor",
		"fp": [2, 2],
		"tags": ["seat"],
		"blueprint": {
			"primitives": [
				{"kind": "box", "pos": [0.0, 0.36, 0.0], "size": [0.5, 0.08, 0.5], "ramp": "wood_oak"},
				{"kind": "box", "pos": [-0.18, 0.16, -0.18], "size": [0.08, 0.32, 0.08], "ramp": "wood_dark"},
				{"kind": "box", "pos": [0.18, 0.16, -0.18], "size": [0.08, 0.32, 0.08], "ramp": "wood_dark"},
				{"kind": "box", "pos": [-0.18, 0.16, 0.18], "size": [0.08, 0.32, 0.08], "ramp": "wood_dark"},
				{"kind": "box", "pos": [0.18, 0.16, 0.18], "size": [0.08, 0.32, 0.08], "ramp": "wood_dark"},
			],
			"sockets": [{"type": "seat", "pos": [0.0, 0.42, 0.0], "facing": [0.0, 0.0, 1.0]}],
		},
	})
	_assert(bool(ugc_val.get("ok", false)), "1.21 Validated UGC stool for exhibition isolation check", ugc_val)
	var ugc_iid := String(ugc_val.get("item_id", ""))
	ugc.register_validated_creation(ugc_val, "clover", 20, true)
	ugc.publish_runtime_item(ugc_iid)
	var cur_ugc := ugc.curate_exhibit_item("exhibit_plinth_0", "clover", "direct_entry", {"id": ugc_iid, "qty": 1, "meta": {"author_name": "麦麦"}}, {}, "展台木凳", "", 20, "2026_winter", false)
	_assert(bool(cur_ugc.get("ok", false)), "1.22 UGC item curates onto exhibit_plinth_0 cleanly", cur_ugc)

	var ugc_snap := ugc.to_dict()
	var ugc2 := IsleUgcRegistryScript.new()
	ugc2.setup(db, catalog, null, "ex_slot", true)
	ugc2.from_dict(ugc_snap)
	_assert(ugc2.validate_state().is_empty() and String((ugc2.get_exhibition_slot("exhibit_plinth_0").get("item_entry", {}) as Dictionary).get("id", "")) == ugc_iid, "1.23 IsleUgcRegistry exhibition roundtrips cleanly with zero validation errors", ugc2.validate_state())

	var cabin := IsleCabinScript.new()
	cabin.open_for_business(1, false)
	_assert(cabin.valid(), "1.24 IsleCabin.valid() stays 100% clean alongside UGC exhibitions")
	var ugc_leak := false
	for sk in cabin.stock.keys():
		if String(sk).begins_with("ugc_"):
			ugc_leak = true
	for rlist in cabin.rooms.values():
		for rid in (rlist as Array):
			if String(rid).begins_with("ugc_"):
				ugc_leak = true
	_assert(not ugc_leak and not cabin.to_dict().has("exhibition"), "1.25 Zero UGC or exhibition data leaks into IsleCabin.stock / rooms / to_dict()")
	_sections_done += 1


func _test_g11_cabin_v3_v4_themes_and_pricing(db: IsleContentDBScript) -> void:
	print("-- 2. G11 IsleCabin v3 -> v4 Migration, 8 Biome Themes, Capacity Caps & Fixed G Pricing --")

	# 2.1 Lossless v3 -> layout_version=4 migration
	var cabin_src := IsleCabinScript.new()
	cabin_src.open_for_business(1, false)
	var v3_dict: Dictionary = cabin_src.to_dict()
	v3_dict["layout_version"] = 3
	for k4 in ["active_theme", "theme_request", "last_theme_start_day", "last_theme_end_day", "themes_visited_count"]:
		v3_dict.erase(k4)
	var cabin_mig := IsleCabinScript.new()
	cabin_mig.from_dict(v3_dict)
	_assert(cabin_mig.valid(), "2.1 v3 -> v4 IsleCabin migration validates 100% clean")
	var v4_out := cabin_mig.to_dict()
	_assert(int(v4_out.get("layout_version", 0)) == 4, "2.2 Migrated IsleCabin exports layout_version == 4", v4_out.get("layout_version"))
	_assert(cabin_mig.stock == cabin_src.stock and cabin_mig.rooms == cabin_src.rooms and cabin_mig.warehouse == cabin_src.warehouse and cabin_mig.serial == cabin_src.serial, "2.3 v3 -> v4 migration is 100% lossless across stock/rooms/warehouse/serial")

	# 2.2 All 8 biome theme presets stay strictly inside 236-SKU supply with 100% canonical fixed G buy_price
	_assert(IsleCabinScript.CABIN_THEME_PRESETS.size() == 8, "2.4 Exactly 8 CABIN_THEME_PRESETS defined", IsleCabinScript.CABIN_THEME_PRESETS.size())
	_assert(cabin_mig.supply.size() == 236, "2.5 IsleCabin supply catalog holds exactly 236 canonical SKUs", cabin_mig.supply.size())
	for sku in ["furn_vine_wood_arch", "furn_stone_garden_arch", "furn_south_wood_gazebo", "furn_wisteria_pergola", "furn_plaza_stone_fountain", "furn_moss_stone_well", "furn_bamboo_water_spout", "furn_open_market_stall", "furn_wood_signpost", "furn_cafe_chalkboard_stand"]:
		_assert(cabin_mig.sales_room(sku) == "left", "Landscape stocked in left wing: " + sku)
	for sku in ["shrub_camellia", "shrub_azalea", "shrub_hydrangea", "shrub_osmanthus"]:
		_assert(cabin_mig.sales_room(sku) == "right", "Shrub stocked in right wing: " + sku)
	var bad_skus: Array[String] = []
	var unpriced_skus: Array[String] = []
	for preset in IsleCabinScript.CABIN_THEME_PRESETS:
		var skus: Array = preset.get("featured_skus", []) as Array
		_assert(skus.size() >= IsleCabinScript.THEME_MIN_SKUS and skus.size() <= IsleCabinScript.THEME_MAX_SKUS, "2.6 Preset '%s' SKU count within 4..12" % String(preset["id"]), skus.size())
		for sv in skus:
			var sid := String(sv)
			if not cabin_mig.supply.has(sid):
				bad_skus.append(sid)
			var bp := int(db.get_item(sid).get("buy_price", 0))
			if bp <= 0:
				unpriced_skus.append(sid)
	_assert(bad_skus.is_empty(), "2.7 100% of featured theme SKUs belong to canonical 236-SKU supply", bad_skus)
	_assert(unpriced_skus.is_empty(), "2.8 100% of featured theme SKUs have canonical fixed G buy_price > 0", unpriced_skus)

	# 2.3 Biome filtering (Lake excludes harbor_atelier & wetsuit_stripe) + shop_occupied lock
	var cabin_lake := IsleCabinScript.new()
	cabin_lake.open_for_business(1, true)
	_assert(cabin_mig.get_available_theme_presets().size() == 8, "2.9 Ocean cabin exposes all 8 theme presets")
	_assert(cabin_lake.get_available_theme_presets().size() == 7, "2.10 Lake cabin filters out island-only harbor_atelier (7 presets available)", cabin_lake.get_available_theme_presets().size())

	var lake_harbor_r := cabin_lake.set_active_theme({"theme_id": "harbor_atelier"}, 2, false, "starter_uchi")
	_assert(not bool(lake_harbor_r.get("ok", true)) and String(lake_harbor_r.get("reason", "")) == "biome_unavailable", "2.11 Lake cabin rejects harbor_atelier with biome_unavailable", lake_harbor_r)

	var lake_wet_r := cabin_lake.set_active_theme({"title": "非法海服", "featured_skus": ["wetsuit_stripe", "furn_bookshelf", "furn_wooden_table", "furn_floor_lamp"]}, 2, false, "starter_uchi")
	_assert(not bool(lake_wet_r.get("ok", true)) and String(lake_wet_r.get("reason", "")) == "lake_wetsuit_forbidden", "2.12 Lake cabin rejects wetsuit_stripe theme SKU with lake_wetsuit_forbidden", lake_wet_r)

	var occ_theme := cabin_mig.set_active_theme({"theme_id": "rainy_reading_nook"}, 2, true, "starter_uchi")
	var occ_mgr := cabin_mig.manage(2, 20261224, true)
	_assert(not bool(occ_theme.get("ok", true)) and String(occ_theme.get("reason", "")) == "shop_occupied", "2.13 set_active_theme respects shop_occupied lock", occ_theme)
	_assert(not bool(occ_mgr.get("ok", true)) and String(occ_mgr.get("reason", "")) == "shop_occupied", "2.14 manage() respects shop_occupied lock", occ_mgr)

	# 2.4 Multi-day cadence keeps BOAT_CAPACITY=24, STORAGE_CAPACITY=160, Lake wetsuit filter & valid() intact
	var nook_miles := IsleNookMilesScript.new()
	nook_miles.reset_fresh()
	var theme_seen_ocean := 0
	var lake_wetsuit_leaked := false
	for day_i in range(2, 18):
		var m_o := cabin_mig.manage(day_i, 20261224, false)
		var m_l := cabin_lake.manage(day_i, 20261224, false)
		_assert(bool(m_o.get("ok", false)) and cabin_mig.valid() and cabin_mig.boat_free() >= 0 and cabin_mig.storage_free() >= 0, "2.15.%d Ocean cabin valid & within BOAT=24/STORAGE=160 on day %d" % [day_i, day_i])
		_assert(bool(m_l.get("ok", false)) and cabin_lake.valid() and cabin_lake.boat_free() >= 0 and cabin_lake.storage_free() >= 0, "2.16.%d Lake cabin valid & within BOAT=24/STORAGE=160 on day %d" % [day_i, day_i])
		if cabin_mig.is_theme_active_on(day_i):
			theme_seen_ocean += 1
			var br := cabin_mig.mark_theme_browsed(day_i, nook_miles)
			_assert(bool(br.get("ok", false)), "2.17.%d mark_theme_browsed succeeds on active theme day %d" % [day_i, day_i], br)
		if cabin_lake.stock.has("wetsuit_stripe") or (cabin_lake.rooms["clothes"] as Array).has("wetsuit_stripe") or cabin_lake.warehouse.values().has("wetsuit_stripe") or cabin_lake.inbound.has("wetsuit_stripe"):
			lake_wetsuit_leaked = true
	_assert(theme_seen_ocean >= 4, "2.18 Offline Pop-Up Partner Theme activates across multi-day cadence", theme_seen_ocean)
	_assert(not lake_wetsuit_leaked, "2.19 Zero wetsuit_stripe ever procured/stocked on Lake cabin across 16 days")

	# 2.5 cabin_themes_visited tracking & idempotent browse + v4 persistence roundtrip
	var visited_before := cabin_mig.themes_visited_count
	_assert(visited_before >= 2 and int(nook_miles.stats.get("cabin_themes_visited", 0)) == visited_before, "2.20 cabin_themes_visited stat tracks distinct browsed Pop-Up Themes", [visited_before, nook_miles.stats.get("cabin_themes_visited", 0)])
	# Re-browsing same active theme must be idempotent (stamped=false)
	if cabin_mig.is_theme_active_on(17):
		var br_dup := cabin_mig.mark_theme_browsed(17, nook_miles)
		_assert(bool(br_dup.get("ok", false)) and not bool(br_dup.get("stamped", true)) and cabin_mig.themes_visited_count == visited_before, "2.21 Repeated browse of same theme is idempotent (no double-stamp)", br_dup)

	var req_r := cabin_mig.set_theme_request("music_lounge", "想看黑胶主题", 17)
	_assert(bool(req_r.get("ok", false)) and cabin_mig.valid(), "2.22 Player mood chip set_theme_request validates cleanly", req_r)

	var v4_snap := cabin_mig.to_dict()
	var cabin_reloaded := IsleCabinScript.new()
	cabin_reloaded.from_dict(v4_snap)
	_assert(cabin_reloaded.valid() and cabin_reloaded.themes_visited_count == visited_before and cabin_reloaded.active_theme == cabin_mig.active_theme and cabin_reloaded.theme_request == cabin_mig.theme_request, "2.23 IsleCabin v4 to_dict/from_dict preserves active_theme, theme_request & themes_visited_count")
	_sections_done += 1
