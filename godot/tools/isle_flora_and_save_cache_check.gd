extends SceneTree
## Headless verification for Round-2 Performance Items 4 & 5:
##   Item 4: Ambient flora candidate pre-filtering (`collect_acre_ambient_flora`)
##     - 100% equivalence across 2 biomes (Island/Lake) x 4 layouts x 4 seasons x 42 acres
##       in both pristine and post-harvest (first flora cleared) states + full-map timing benchmark.
##   Item 5: Save Manager single-open validated summary cache & strict invalidation guards
##     - Startup save selection executes 1 round (3 slots) instead of 2 rounds (6 slots).
##     - Immediate cache invalidation + live disk re-validation on delete, recover, import, export,
##       manual refresh, and close/reopen (zero stale cache, zero skipped corruption checks).
##     - Preserves legacy migration (`default` / `homestead_*`), last-active sorting, and `.bak` recovery.

const MainValleyV3Script = preload("res://scripts/main_valley_v3.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IsleSaveManagerModalScript = preload("res://scripts/isle/ui/isle_save_manager_modal.gd")

const _DIRS_4: Array[Vector2i] = [
	Vector2i(1, 0),
	Vector2i(-1, 0),
	Vector2i(0, 1),
	Vector2i(0, -1),
]

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_dirs: Array[String] = []


class CountingSaveStore extends IsleSaveScript:
	var inspect_calls: int = 0
	var list_slots_calls: int = 0
	var list_fixed_slots_calls: int = 0

	func reset_counts() -> void:
		inspect_calls = 0
		list_slots_calls = 0
		list_fixed_slots_calls = 0

	func inspect_slot_summary(slot_name: String) -> Dictionary:
		inspect_calls += 1
		return super.inspect_slot_summary(slot_name)

	func list_slots() -> Array[Dictionary]:
		list_slots_calls += 1
		return super.list_slots()

	func list_fixed_slots() -> Array[Dictionary]:
		list_fixed_slots_calls += 1
		return super.list_fixed_slots()


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := "%s/%s" % [abs_dir.trim_suffix("/"), fn]
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


static func _collect_acre_ambient_flora_baseline(
	tile_map_ref: IsleTileMapScript,
	ax: int,
	az: int,
	season_id: String,
	cleared_cells: Dictionary = {}
) -> Dictionary:
	var out: Dictionary = {}
	if tile_map_ref == null:
		return out
	var x0 := ax * IsleTileMapScript.ACRE_SIZE
	var z0 := az * IsleTileMapScript.ACRE_SIZE
	var placed := 0
	var is_lk_flora := tile_map_ref.is_lake()
	for cz in range(z0, mini(IsleTileMapScript.HEIGHT, z0 + IsleTileMapScript.ACRE_SIZE)):
		if placed >= 14:
			break
		for cx in range(x0, mini(IsleTileMapScript.WIDTH, x0 + IsleTileMapScript.ACRE_SIZE)):
			if placed >= 14:
				break
			var h := absi((cx * 92821) ^ (cz * 68917) ^ 1337)
			var cg := tile_map_ref.get_ground(cx, cz)
			if cg != IsleTileMapScript.Ground.GRASS and not (is_lk_flora and cg == IsleTileMapScript.Ground.ROCK_SHORE):
				continue
			if tile_map_ref.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
				continue
			if tile_map_ref.is_cell_blocked_by_placement(cx, cz) or tile_map_ref.is_gatehouse_cell(cx, cz):
				continue
			var near_water := false
			var near_cliff := false
			var cur_h := tile_map_ref.get_height(cx, cz)
			for d4: Vector2i in _DIRS_4:
				var nx_w: int = cx + d4.x
				var nz_w: int = cz + d4.y
				if not tile_map_ref.in_bounds(nx_w, nz_w):
					continue
				var ng := tile_map_ref.get_ground(nx_w, nz_w)
				if cur_h <= 1 and (ng == IsleTileMapScript.Ground.RIVER or ng == IsleTileMapScript.Ground.POND or (is_lk_flora and ng == IsleTileMapScript.Ground.SEA)):
					near_water = true
				if tile_map_ref.get_height(nx_w, nz_w) > cur_h:
					near_cliff = true
			var flora_id := ""
			var variant := "default"
			var pos := Vector3.ZERO
			var sc := Vector3.ONE
			if near_water and (h % (3 if is_lk_flora else 5) == 0):
				flora_id = "env_waterside_reeds"
				pos = tile_map_ref.cell_center_world(cx, cz) + Vector3(float((h % 7) - 3) * 0.14, 0.0, float(((h / 7) % 7) - 3) * 0.14)
				sc = Vector3.ONE * (1.14 if is_lk_flora else 1.06)
			elif cg == IsleTileMapScript.Ground.GRASS and near_cliff and (h % 9 == 0):
				flora_id = "env_bush_hydrangea"
				var h_vars := ["default", "pink_hydrangea", "lavender_hydrangea", "cream_hydrangea"]
				variant = String(h_vars[h % h_vars.size()])
				pos = tile_map_ref.cell_center_world(cx, cz) + Vector3(float((h % 5) - 2) * 0.10, 0.0, float(((h / 5) % 5) - 2) * 0.10)
				sc = Vector3.ONE * 0.72
			elif cg == IsleTileMapScript.Ground.GRASS and (h % (39 if is_lk_flora else 47) == 0):
				flora_id = "env_wildflower_patch"
				variant = "default" if (h % 3 == 0) else ("lavender_field" if (h % 3 == 1) else "coral_poppies")
				pos = tile_map_ref.cell_center_world(cx, cz) + Vector3(float((h % 5) - 2) * 0.16, 0.0, float(((h / 5) % 5) - 2) * 0.16)
				sc = Vector3.ONE * 1.04
			elif cg == IsleTileMapScript.Ground.GRASS and (h % (53 if is_lk_flora else 67) == 0):
				flora_id = "env_tall_grass_tuft"
				variant = "golden_wheat" if (season_id == "autumn" and (h % 3 == 0)) else "default"
				pos = tile_map_ref.cell_center_world(cx, cz) + Vector3(float((h % 5) - 2) * 0.14, 0.0, float(((h / 5) % 5) - 2) * 0.14)
				sc = Vector3.ONE * 0.96
			if flora_id.is_empty():
				continue
			placed += 1
			var cell_idx := cx + cz * IsleTileMapScript.WIDTH
			if cleared_cells.has(cell_idx):
				continue
			if not tile_map_ref.get_any_placement_at(cx, cz).is_empty():
				continue
			var hinfo := IsleWorldPropsScript._ambient_flora_harvest_info(flora_id, variant)
			out[cell_idx] = {
				"flora_id": flora_id,
				"variant": variant,
				"pos": pos,
				"rot_deg": float(h % 360),
				"scale": sc,
				"harvest_item_id": String(hinfo["harvest_item_id"]),
				"label": String(hinfo["label"]),
				"cell": Vector2i(cx, cz),
			}
	return out


static func _flora_maps_equal(a: Dictionary, b: Dictionary) -> String:
	if a.size() != b.size():
		return "size_mismatch:%d!=%d" % [a.size(), b.size()]
	for k in a.keys():
		if not b.has(k):
			return "missing_key:%s" % str(k)
		var da := a[k] as Dictionary
		var db := b[k] as Dictionary
		for field in ["flora_id", "variant", "pos", "rot_deg", "scale", "harvest_item_id", "label", "cell"]:
			if da.get(field) != db.get(field):
				return "field_mismatch:%s:%s!=%s" % [field, str(da.get(field)), str(db.get(field))]
	return ""


static func _make_mock_world(slot_id: String, player_name: String, island_name: String, is_lake: bool, hemisphere: String, bells: int) -> Dictionary:
	return {
		"world_id": "isle_%s_20260501" % slot_id,
		"world_seed": 20260501,
		"modules": {
			"onboarding": {
				"phase": "active",
				"player_name": player_name,
				"island_name": island_name,
				"player_preset": "clover",
				"hemisphere": hemisphere,
			},
			"tile_map": {
				"landmarks": {
					"region": "lake" if is_lake else "island",
				},
				"layout_id": 2 if is_lake else 0,
				"hemisphere": hemisphere,
				"island_name": island_name,
			},
			"clock": {
				"days_played": 4,
				"season_id": "summer",
			},
			"wallet": {
				"pocket_bells": bells,
				"abd_bells": 1000,
			},
			"home": {
				"stage": 1,
			},
			"nook_miles": {
				"miles": 2500,
			},
			"ugc_registry": {
				"blueprints": {},
			},
		},
	}


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_test_item4_flora_prefilter()
	await _test_item5_save_summary_cache()

	for d in _tmp_dirs:
		_rm_tree(d)

	print("=== ISLE FLORA PREFILTER & SAVE CACHE CHECK: pass=%d fail=%d ===" % [_pass, _fail])
	if _fail > 0:
		for f in _failures:
			printerr("FAILURE: %s" % f)
		quit(1)
	else:
		quit(0)


func _test_item4_flora_prefilter() -> void:
	var seasons := ["spring", "summer", "autumn", "winter"]
	var total_acres_checked := 0
	var total_cleared_checks := 0
	var mismatch_detail := ""
	var total_flora_items := 0

	var bench_maps: Array[IsleTileMapScript] = []
	for biome_i in range(2):
		var is_lk := (biome_i == 1)
		for layout_id in range(4):
			var tm := IsleTileMapScript.new()
			IsleIslandGenScript.generate_island(tm, 20260501 + layout_id * 17 + biome_i * 997, layout_id, "north", "BenchIsle", is_lk)
			if layout_id == 0:
				bench_maps.append(tm)
			for season_id in seasons:
				for az in range(IsleTileMapScript.ACRES_Z):
					for ax in range(IsleTileMapScript.ACRES_X):
						var base_map := _collect_acre_ambient_flora_baseline(tm, ax, az, season_id, {})
						var opt_map := IsleWorldPropsScript.collect_acre_ambient_flora(tm, ax, az, season_id, {})
						total_acres_checked += 1
						total_flora_items += opt_map.size()
						var diff := _flora_maps_equal(base_map, opt_map)
						if not diff.is_empty() and mismatch_detail.is_empty():
							mismatch_detail = "pristine biome=%s layout=%d season=%s acre=(%d,%d): %s" % ["lake" if is_lk else "island", layout_id, season_id, ax, az, diff]
						if not base_map.is_empty():
							var first_key: Variant = base_map.keys()[0]
							var cleared := {first_key: true}
							var base_c := _collect_acre_ambient_flora_baseline(tm, ax, az, season_id, cleared)
							var opt_c := IsleWorldPropsScript.collect_acre_ambient_flora(tm, ax, az, season_id, cleared)
							total_cleared_checks += 1
							var diff_c := _flora_maps_equal(base_c, opt_c)
							if not diff_c.is_empty() and mismatch_detail.is_empty():
								mismatch_detail = "cleared biome=%s layout=%d season=%s acre=(%d,%d): %s" % ["lake" if is_lk else "island", layout_id, season_id, ax, az, diff_c]

	_assert(total_acres_checked == 2 * 4 * 4 * 42, "4.1 Checked all 2 biomes x 4 layouts x 4 seasons x 42 acres", total_acres_checked)
	_assert(mismatch_detail.is_empty(), "4.2 Optimized flora output matches baseline 100% (pristine & cleared)", mismatch_detail)
	_assert(total_cleared_checks > 0 and total_flora_items > 0, "4.3 Non-trivial flora population verified", {"cleared_checks": total_cleared_checks, "items": total_flora_items})

	# Benchmark full 42-acre scan (10 full-map rounds per biome)
	var rounds := 10
	for bi in range(bench_maps.size()):
		var tm := bench_maps[bi]
		var label := "lake" if bi == 1 else "island"
		var t0 := Time.get_ticks_usec()
		for _r in range(rounds):
			for az in range(IsleTileMapScript.ACRES_Z):
				for ax in range(IsleTileMapScript.ACRES_X):
					_collect_acre_ambient_flora_baseline(tm, ax, az, "autumn", {})
		var base_us := Time.get_ticks_usec() - t0
		var t1 := Time.get_ticks_usec()
		for _r in range(rounds):
			for az in range(IsleTileMapScript.ACRES_Z):
				for ax in range(IsleTileMapScript.ACRES_X):
					IsleWorldPropsScript.collect_acre_ambient_flora(tm, ax, az, "autumn", {})
		var opt_us := Time.get_ticks_usec() - t1
		var base_ms := float(base_us) / (1000.0 * float(rounds))
		var opt_ms := float(opt_us) / (1000.0 * float(rounds))
		var pct := (1.0 - (float(opt_us) / maxf(1.0, float(base_us)))) * 100.0
		print("  [BENCH Item 4 - %s 42-acre] baseline=%.2f ms  optimized=%.2f ms  reduction=%.1f%%" % [label, base_ms, opt_ms, pct])
		_assert(opt_us < base_us, "4.4 Optimized %s 42-acre scan is faster than baseline" % label, {"base_ms": base_ms, "opt_ms": opt_ms})


func _test_slot_portraits(modal: IsleSaveManagerModalScript, live_world: Dictionary) -> void:
	var snapshots: Array[ImageTexture] = []
	for slot in modal.slots:
		snapshots.append(modal._get_slot_portrait(slot))
	var start := Time.get_ticks_usec()
	for _i in 1000:
		for slot in modal.slots:
			modal._get_slot_portrait(slot)
	print("  [BENCH Item 5] 3 warm slot portraits x 1000: %d us" % (Time.get_ticks_usec() - start))
	_assert(not snapshots.has(null) and modal.get_slot_cache_stats().portrait_renders == 3, "Three full slots render once across repeated redraws")

	var live := {"world": live_world, "generation": 1, "saved_at_unix": 1781488800}
	modal.open_ingame("slot_2", false, false, func() -> Dictionary: return live)
	_assert(modal._get_slot_portrait(modal.slots[1]) == snapshots[1], "Same appearance survives a live timestamp change")
	var recipe := IsleSaveManagerModalScript.Maker.get_builtin_preset_recipe("clover")
	recipe["hair_color"] = 4
	live_world.modules.onboarding.player_recipe = recipe
	modal.refresh_slots("", false)
	var styled := modal._get_slot_portrait(modal.slots[1])
	_assert(styled != snapshots[1], "Live recipe change invalidates the active portrait before saving")
	var closet := IsleCloset.new()
	closet.bootstrap_from_recipe(recipe)
	var designs := IsleDesigns.new()
	designs.ensure_presets()
	_assert(closet.set_worn_design("des_preset_0").ok, "Use a wearable design in the live portrait")
	live_world.modules.closet = closet.to_dict()
	live_world.modules.designs = designs.to_dict()
	modal.refresh_slots("", false)
	var dressed := modal._get_slot_portrait(modal.slots[1])
	_assert(dressed != styled, "An outfit change invalidates the live portrait")
	var px := PackedInt32Array()
	px.resize(256)
	px.fill(4)
	_assert(designs.save_slot("des_preset_0", "s16", "新图案", px).ok, "Repaint the worn design in place")
	live_world.modules.designs = designs.to_dict()
	modal.refresh_slots("", false)
	var repainted := modal._get_slot_portrait(modal.slots[1])
	_assert(repainted != dressed and modal._get_slot_portrait(modal.slots[0]) == snapshots[0]
		and modal._get_slot_portrait(modal.slots[2]) == snapshots[2] and modal.get_slot_cache_stats().portrait_renders == 6,
		"Live repaint replaces only the affected texture at the same generation and timestamp")
	modal.close_modal()
	_assert(modal.get_slot_cache_stats().portrait_slots == 0, "Closing the modal releases all portrait slots")


func _test_item5_save_summary_cache() -> void:
	var stamp := "%d_%d" % [int(Time.get_unix_time_from_system()), int(Time.get_ticks_usec() % 100000)]
	var tmp_unit := OS.get_user_data_dir().path_join("mv_cache_unit_%s" % stamp)
	var tmp_legacy := OS.get_user_data_dir().path_join("mv_cache_legacy_%s" % stamp)
	DirAccess.make_dir_recursive_absolute(tmp_unit)
	DirAccess.make_dir_recursive_absolute(tmp_legacy)
	_tmp_dirs.append(tmp_unit)
	_tmp_dirs.append(tmp_legacy)

	# 5A: CountingSaveStore verifies 1 round (3 slots) instead of 2 rounds (6 slots) on startup open
	var store := CountingSaveStore.new(tmp_unit, tmp_unit.path_join("_recovery"))
	var w1 := _make_mock_world("slot_1", "小满", "海风岛", false, "north", 3200)
	var w2 := _make_mock_world("slot_2", "阿麦", "松影湖", true, "south", 8800)
	var w3 := _make_mock_world("slot_3", "晴子", "白鹭湾", false, "north", 1500)
	_assert(bool(store.save_slot_atomic("slot_1", w1, 1).get("ok", false)), "5.1 Seed slot_1")
	_assert(bool(store.save_slot_atomic("slot_2", w2, 1).get("ok", false)), "5.2 Seed slot_2")
	_assert(bool(store.save_slot_atomic("slot_3", w3, 1).get("ok", false)), "5.3 Seed slot_3")
	_assert(bool(store.save_slot_atomic("slot_3", w3, 2, 1).get("ok", false)), "5.4 Seed slot_3 backup (.bak)")
	store.set_last_active_slot("slot_2")

	var modal := IsleSaveManagerModalScript.new()
	root.add_child(modal)
	await process_frame

	store.reset_counts()
	var preloaded := store.list_fixed_slots()
	IsleSaveManagerModalScript.stage_preloaded_fixed_slots(store, preloaded)
	var preview := IsleSaveManagerModalScript.pick_preview_slot(preloaded)
	_assert(String(preview.get("slot_id", "")) == "slot_2" and bool(preview.get("is_lake", false)) and String(preview.get("hemisphere", "")) == "south", "5.5 Preview picks last_active slot_2 (Lake, south)", preview)

	modal.setup(store)
	modal.open_startup()
	var st_after_open := modal.get_slot_cache_stats()
	_assert(store.list_fixed_slots_calls == 1 and store.inspect_calls == 3, "5.6 Startup open executes exactly 1 round (3 slots), not 2 rounds (6 slots)", {"list_fixed": store.list_fixed_slots_calls, "inspect": store.inspect_calls})
	_assert(int(st_after_open.get("cache_hits", 0)) == 1 and int(st_after_open.get("disk_reads", 0)) == 0, "5.7 Modal reused staged validated summaries on startup open", st_after_open)
	_assert(not store.has_meta("_mv_staged_fixed_slots"), "5.8 Staged summaries consumed one-shot and cleared from save_store")
	_assert(modal.get_selected_slot_id() == "slot_2", "5.9 Startup modal defaults selection to last_active slot_2", modal.get_selected_slot_id())

	_test_slot_portraits(modal, w2.duplicate(true))
	modal.open_startup("", preloaded)

	# 5B: Strict invalidation guards (corruption on disk + refresh, delete, backup recover, export, import, close/reopen)
	var fa := FileAccess.open(store.primary_path("slot_3"), FileAccess.WRITE)
	fa.store_string("{corrupt_json_payload!!!")
	fa.close()
	store.reset_counts()
	modal.refresh_slots()
	var slot3_after_corrupt: Dictionary = modal.slots[2]
	_assert(store.list_fixed_slots_calls == 1 and store.inspect_calls == 3, "5.10 Explicit refresh_slots invalidates cache and re-validates disk", {"list_fixed": store.list_fixed_slots_calls, "inspect": store.inspect_calls})
	_assert(String(slot3_after_corrupt.get("status", "")) == "backup_recoverable", "5.11 Disk corruption immediately detected as backup_recoverable (0 stale cache)", slot3_after_corrupt.get("status"))

	# Delete slot_1 -> invalidates cache and re-reads disk immediately
	store.reset_counts()
	modal.select_slot_by_id("slot_1")
	_assert(modal.request_delete_selected(), "5.12 Arm delete confirmation for slot_1")
	var del_res := modal.confirm_delete_selected()
	_assert(bool(del_res.get("ok", false)) and not bool(modal.slots[0].get("exists", true)), "5.13 Deleting slot_1 updates modal from live disk", del_res)
	_assert(store.list_fixed_slots_calls == 1 and store.inspect_calls == 3, "5.14 Delete immediately re-validates disk summaries", {"list_fixed": store.list_fixed_slots_calls, "inspect": store.inspect_calls})

	_assert(modal.get_slot_cache_stats().portrait_slots == 2, "Deleting a slot drops its portrait entry")

	# Recover slot_3 from .bak -> promotes into slot_1 and re-validates disk
	store.reset_counts()
	modal.select_slot_by_id("slot_3")
	var rec_res := modal.trigger_recover_selected()
	_assert(bool(rec_res.get("ok", false)) and String(rec_res.get("restored_slot", "")) == "slot_1", "5.15 Backup recovery promotes slot_3 into slot_1 without overwriting corrupt slot_3", rec_res)
	_assert(bool(modal.slots[0].get("exists", false)) and String(modal.slots[0].get("status", "")) == "ok" and String(modal.slots[2].get("status", "")) == "backup_recoverable", "5.16 Post-recovery modal reflects both restored slot_1 and preserved slot_3")
	_assert(store.list_fixed_slots_calls == 1, "5.17 Backup recovery re-validates disk summaries", store.list_fixed_slots_calls)

	# Export slot_2 -> invalidates cache immediately
	var exp_path := tmp_unit.path_join("slot2_export.mvsave.json")
	modal.select_slot_by_id("slot_2")
	var exp_res := modal.trigger_export_selected(exp_path)
	_assert(bool(exp_res.get("ok", false)) and not bool(modal.get_slot_cache_stats().get("has_cache", true)), "5.18 Export succeeds and immediately invalidates slot cache", exp_res)

	# Delete slot_1 then import exported bundle -> invalidates cache and re-validates disk
	modal.select_slot_by_id("slot_1")
	modal.request_delete_selected()
	modal.confirm_delete_selected()
	store.reset_counts()
	var imp_res := modal.trigger_import_path(exp_path)
	_assert(bool(imp_res.get("ok", false)) and bool(modal.slots[0].get("exists", false)), "5.19 Import succeeds into freed slot_1", imp_res)
	_assert(store.list_fixed_slots_calls == 1 and store.inspect_calls >= 3, "5.20 Import immediately re-validates disk summaries", {"list_fixed": store.list_fixed_slots_calls, "inspect": store.inspect_calls})

	# In-game open -> close clears cache -> reopen re-reads disk
	store.reset_counts()
	modal.open_ingame("slot_2")
	_assert(store.list_fixed_slots_calls == 1 and bool(modal.get_slot_cache_stats().get("has_cache", false)), "5.21 Ingame open populates single-open cache")
	modal.close_modal()
	_assert(not bool(modal.get_slot_cache_stats().get("has_cache", true)), "5.22 Closing modal immediately clears summary cache")
	store.reset_counts()
	modal.open_ingame("slot_2")
	_assert(store.list_fixed_slots_calls == 1 and store.inspect_calls == 3, "5.23 Reopening modal re-validates disk (0 stale cache across opens)", {"list_fixed": store.list_fixed_slots_calls, "inspect": store.inspect_calls})
	modal.close_modal()
	modal.queue_free()
	await process_frame

	# 5C: Full MainValleyV3 startup save select E2E with legacy migration (`default` + `homestead_7`)
	var leg_store := IsleSaveScript.new(tmp_legacy, tmp_legacy.path_join("_recovery"))
	var w_def := _make_mock_world("default", "旧岛民", "旧海岛", false, "north", 1200)
	var w_hom := _make_mock_world("homestead_7", "湖畔客", "旧松湖", true, "south", 9600)
	_assert(bool(leg_store.save_slot_atomic("default", w_def, 1).get("ok", false)), "5.24 Seed legacy default slot")
	_assert(bool(leg_store.save_slot_atomic("homestead_7", w_hom, 1).get("ok", false)), "5.25 Seed legacy homestead_7 slot")
	leg_store.set_last_active_slot("homestead_7")

	var game := MainValleyV3Script.new()
	game.name = "MainValleyCacheE2EHost"
	game._isle_custom_save_root = tmp_legacy
	root.add_child(game)
	await process_frame
	game._isle_base_args = PackedStringArray(["--isle-sim-utc=1781488800"])
	var boot_res: Dictionary = game.open_isle_startup_save_select("", tmp_legacy)
	await process_frame
	var k := game.isle_kernel as IsleKernelScript
	var m: IsleSaveManagerModalScript = k.ui_root.save_manager_modal as IsleSaveManagerModalScript
	var m_stats: Dictionary = m.get_slot_cache_stats()
	_assert(bool(boot_res.get("ok", false)) and bool(boot_res.get("startup_save_select", false)), "5.26 Full MainValleyV3 startup save select boots cleanly", boot_res)
	_assert(int(m_stats.get("cache_hits", 0)) == 1 and int(m_stats.get("disk_reads", 0)) == 0, "5.27 Full startup boot reuses kernel validated summaries (0 duplicate modal scan)", m_stats)
	_assert(String(m.slots[0].get("island_name", "")) == "旧海岛" and String(m.slots[1].get("island_name", "")) == "旧松湖", "5.28 Legacy default->slot_1 and homestead_7->slot_2 migrated cleanly", [m.slots[0].get("island_name"), m.slots[1].get("island_name")])
	_assert(bool(m.slots[1].get("is_last_active", false)) and m.get_selected_slot_id() == "slot_2", "5.29 Legacy last_active_slot preserved and auto-selected", m.get_selected_slot_id())
	_assert(k.tile_map.is_lake() and k._startup_preview_hemi == "south", "5.30 Startup preview vista reflects migrated last_active Lake/south homestead", {"is_lake": k.tile_map.is_lake(), "hemi": k._startup_preview_hemi})

	if k != null:
		k.shutdown_kernel()
	game.queue_free()
	await process_frame
