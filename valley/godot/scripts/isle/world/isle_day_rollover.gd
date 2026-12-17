extends RefCounted
class_name IsleDayRollover
## Ordered, deterministic 05:00 game-day rollover pipeline.
## Runs inside a SINGLE IsleSession.commit_op alongside clock watermark update
## so partial commits or double-payouts are mathematically impossible.

const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const MAX_WEEDS: int = 150
const MAX_DAILY_BRANCHES: int = 15
const MAX_BEACH_SHELLS: int = 10


static func ensure_m3_bootstrap(
	clock: IsleClockScript,
	db: IsleContentDBScript,
	world_seed: int,
	m3: Dictionary,
	tile_map: IsleTileMapScript = null
) -> bool:
	## Idempotent same-day M3 bootstrap (e.g. after v2->v3 save migration when needs_commit==false).
	## Populates empty Shop stock, Nook Shopping specials, and Turnip week WITHOUT re-granting daily rewards!
	if clock == null or db == null or m3.is_empty():
		return false
	var changed := false
	var cur_dk := clock.get_current_day_key()
	var ym_s := IsleClockScript.get_game_day_ym(cur_dk)
	var cur_wid := IsleClockScript.get_week_id_for_day_key(cur_dk)

	var m3_shop: Variant = m3.get("shop", null)
	var m3_stop: Variant = m3.get("nook_stop", null)
	var m3_turnips: Variant = m3.get("turnips", null)
	var m3_wallet: Variant = m3.get("wallet", null)
	var m3_mailbox: Variant = m3.get("mailbox", null)
	var m3_pockets: Variant = m3.get("pockets", null)
	var m3_home: Variant = m3.get("home", null)

	if m3_shop != null and int(m3_shop.get("stock_day_key")) < 0:
		m3_shop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, cur_dk)
		changed = true
	if m3_stop != null and int(m3_stop.get("daily_specials_day")) < 0:
		var hw_stop := maxi(cur_dk, clock.high_water_day_key)
		m3_stop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, hw_stop, ym_s)
		if int(m3_stop.get("orders_high_water_day_key")) < hw_stop:
			m3_stop.set("orders_high_water_day_key", hw_stop)
		changed = true
	if m3_turnips != null:
		if int(m3_turnips.get("week_id")) < 0:
			m3_turnips.call("ensure_week_generated", cur_wid, world_seed)
			changed = true
		if m3_turnips.has_method("check_and_spoil_turnips"):
			var sp := int(m3_turnips.call("check_and_spoil_turnips", cur_wid, clock.clock_rollback_event_id, m3_pockets, m3_home, tile_map))
			if sp > 0:
				changed = true
	if m3_home != null and m3_mailbox != null:
		var ov_arr: Variant = m3_home.get("migration_overflow")
		if ov_arr is Array and not (ov_arr as Array).is_empty():
			for ev_v in (ov_arr as Array):
				if ev_v is Dictionary:
					var evd := ev_v as Dictionary
					var ev_iid := String(evd.get("id", ""))
					if not ev_iid.is_empty():
						var ev_nm := db.get_item_name(ev_iid)
						m3_mailbox.call("deliver_letter", "服务处搬家队", "暂存家具「%s」已寄达" % ev_nm, "旧室迁居时有家具暂无法摆下，已为您稳妥装盒寄回信箱。", cur_dk, {"item_id": ev_iid, "qty": maxi(1, int(evd.get("qty", 1))), "variant": String(evd.get("variant", "")), "meta": evd.get("meta", {})})
			(ov_arr as Array).clear()
			changed = true
	return changed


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
	# Apply clock watermark atomically inside the caller's commit_op BEFORE turnip spoilage checks!
	clock.apply_rollover_evaluation(ev)

	if skipped_excess > 0 and tile_map != null:
		# Capped long-absence weed catchup (strictly capped at MAX_WEEDS)
		summary["weeds_added"] = int(summary["weeds_added"]) + _spawn_weeds(tile_map, world_seed, int(ev.get("current_day_key", 0)), mini(skipped_excess * 2, 40))

	var m3_home: Variant = m3.get("home", null)
	var m3_shop: Variant = m3.get("shop", null)
	var m3_stop: Variant = m3.get("nook_stop", null)
	var m3_turnips: Variant = m3.get("turnips", null)
	var m3_mailbox: Variant = m3.get("mailbox", null)
	var m3_wallet: Variant = m3.get("wallet", null)
	var m3_pockets: Variant = m3.get("pockets", null)

	for dk_v in sim_days:
		var dk := int(dk_v)
		if nook_miles != null:
			nook_miles.record_stat("days_visited", 1)
		if trees != null:
			trees.roll_daily_tree_secrets(dk, world_seed)
		if tile_map != null:
			summary["weeds_added"] = int(summary["weeds_added"]) + _spawn_weeds(tile_map, world_seed, dk, 2)
			summary["branches_added"] = int(summary["branches_added"]) + _replenish_branches(tile_map, trees, world_seed, dk)
			summary["shells_added"] = int(summary["shells_added"]) + _replenish_shells(tile_map, trees, db, world_seed, dk)
			if rocks_dig != null and rocks_dig.has_method("on_day_rollover"):
				var r_sum: Dictionary = rocks_dig.call("on_day_rollover", tile_map, world_seed, dk)
				summary["fossils_added"] = int(summary.get("fossils_added", 0)) + int(r_sum.get("fossils_added", 0))
				summary["rocks_respawned"] = int(summary.get("rocks_respawned", 0)) + int(r_sum.get("rocks_respawned", 0))
			if sky_gifts != null and sky_gifts.has_method("spawn_daily_bottle"):
				sky_gifts.call("spawn_daily_bottle", tile_map, diy, db, world_seed, dk)
		if m3_home != null and m3_home.has_method("complete_pending_upgrade"):
			m3_home.call("complete_pending_upgrade", tile_map)
		if m3_shop != null and m3_shop.has_method("on_day_rollover"):
			m3_shop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, dk)
		if m3_stop != null and m3_stop.has_method("on_day_rollover"):
			# Use the EXACT calendar year-month for simulated day `dk` (handles multi-month absence accurately!)
			var ym_s := IsleClockScript.get_game_day_ym(dk)
			m3_stop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, dk, ym_s)

	# Turnip week generation + STRICT spoilage on new Sunday OR ANY backward clock rollback (using 05:00 game-day week_id!)
	var cur_dk := clock.get_current_day_key()
	if m3_turnips != null and clock != null:
		var cur_wid := IsleClockScript.get_week_id_for_day_key(cur_dk)
		if m3_turnips.has_method("ensure_week_generated"):
			m3_turnips.call("ensure_week_generated", cur_wid, world_seed)
		if m3_turnips.has_method("check_and_spoil_turnips"):
			var spoiled_n: int = int(m3_turnips.call("check_and_spoil_turnips", cur_wid, clock.clock_rollback_event_id, m3_pockets, m3_home, tile_map))
			summary["turnips_spoiled"] = spoiled_n
	# Ensure shop & nook_stop initialized for Day 1 even if sim_days empty on first boot
	if m3_shop != null and int(m3_shop.get("stock_day_key")) < 0:
		m3_shop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, cur_dk)
	if m3_stop != null and int(m3_stop.get("daily_specials_day")) < 0:
		m3_stop.call("on_day_rollover", db, m3_wallet, m3_mailbox, world_seed, cur_dk, IsleClockScript.get_game_day_ym(cur_dk))

	# Only refresh daily Miles+ cards on forward rollover or initial Day-1 bootstrap (NEVER on rollback!)
	if nook_miles != null and not rolled_back and (delta_days > 0 or not sim_days.is_empty() or nook_miles.plus_day_key < 0):
		nook_miles.refresh_daily_plus_cards(maxi(cur_dk, clock.high_water_day_key), world_seed)
	if trees != null and trees.daily_secret_day < 0:
		trees.roll_daily_tree_secrets(cur_dk, world_seed)
	return summary


static func _count_kind(tile_map: IsleTileMapScript, kind_name: String, item_filter: String = "") -> int:
	var n := 0
	for p_v in tile_map.placements.values():
		var p := p_v as Dictionary
		if String(p.get("kind", "")) == kind_name:
			if item_filter.is_empty() or String(p.get("item_id", "")) == item_filter:
				n += 1
	return n


static func _spawn_weeds(tile_map: IsleTileMapScript, world_seed: int, dk: int, want: int) -> int:
	var cur := _count_kind(tile_map, "weed")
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
		if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
			continue
		if tile_map.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
			continue
		if not tile_map.get_any_placement_at(cx, cz).is_empty():
			continue
		var pid := "weed_d%d_%d_%d" % [dk, cx, cz]
		if tile_map.add_placement({"id": pid, "kind": "weed", "cx": cx, "cz": cz, "w": 1, "h": 1, "blocking": false}):
			added += 1
	return added


static func _replenish_branches(tile_map: IsleTileMapScript, trees: IsleTreesScript, world_seed: int, dk: int) -> int:
	if trees == null:
		return 0
	var cur := _count_kind(tile_map, "ground_item", "tree_branch")
	var want := maxi(0, MAX_DAILY_BRANCHES - cur)
	if want <= 0:
		return 0
	var tree_cells: Array[Vector2i] = []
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
		if not spots.is_empty():
			var g := trees.spawn_ground_item(spots[0].x, spots[0].y, "tree_branch", 1)
			if not g.is_empty():
				added += 1
	return added


static func _replenish_shells(tile_map: IsleTileMapScript, trees: IsleTreesScript, db: IsleContentDBScript, world_seed: int, dk: int) -> int:
	if trees == null or db == null:
		return 0
	var cur := _count_kind(tile_map, "shell")
	var want := maxi(0, MAX_BEACH_SHELLS - cur)
	if want <= 0:
		return 0
	var pool := db.get_shell_pool()
	if pool.is_empty():
		return 0
	var beach_cells: Array[Vector2i] = []
	for cz in range(4, IsleTileMapScript.HEIGHT - 4):
		for cx in range(4, IsleTileMapScript.WIDTH - 4):
			if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.BEACH and tile_map.get_any_placement_at(cx, cz).is_empty():
				beach_cells.append(Vector2i(cx, cz))
	if beach_cells.is_empty():
		return 0
	var rng := IsleRngScript.for_stream(world_seed, "daily_shells", dk)
	rng.shuffle(beach_cells)
	var added := 0
	for bc in beach_cells:
		if added >= want:
			break
		var sid := pool[rng.randi_range(0, pool.size() - 1)]
		var g := trees.spawn_ground_item(bc.x, bc.y, sid, 1, "shell")
		if not g.is_empty():
			added += 1
	return added
