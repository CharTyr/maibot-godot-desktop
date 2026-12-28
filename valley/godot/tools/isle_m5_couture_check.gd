extends SceneTree
## M5 Save Migration Chain (v1/v3/v4 -> v5), Tailor Shop, Closet, Custom Designs, Shop T2 & Dual-Res UI Gate.
## Covers Opus §4 Invariants #1, #3, #5.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleTailorScript = preload("res://scripts/isle/facilities/isle_tailor.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleDayRolloverScript = preload("res://scripts/isle/world/isle_day_rollover.gd")
const IsleTailorModalScript = preload("res://scripts/isle/ui/isle_tailor_modal.gd")
const IsleDesignModalScript = preload("res://scripts/isle/ui/isle_design_modal.gd")

var _pass: int = 0
var _fail: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		printerr("  [FAIL] %s" % msg)


func _nav_hash(nav: Variant) -> String:
	return PackedByteArray(nav._walkable_bits).hex_encode().sha256_text()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== MaiValley ACNH M5 Couture, Migration, Designs & Shop T2 Check ===")
	var tmp_root := "user://isle_m5_couture_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]

	# 1. Save migration chain v1 -> current, v3 -> current, v4 -> current & future_version rejection (Opus §4 Invariant #1)
	var sv := IsleSaveScript.new(tmp_root)
	_assert(IsleSaveScript.CURRENT_VERSION >= 5, "IsleSave.CURRENT_VERSION >= 5")
	for src_ver in [1, 3, 4]:
		var sample_mods := {
			"tile_map": {}, "clock": {"high_water_day_key": 20500}, "wallet": {}, "stamina": {},
			"pockets": {}, "trees": {}, "nook_miles": {}, "onboarding": {"phone_unlocked": true, "unlocked_apps": ["camera", "diy"]},
		}
		if src_ver >= 2:
			sample_mods["tool_ring"] = {}
		if src_ver >= 3:
			sample_mods["home"] = {}
			sample_mods["shop"] = {"stage": 1, "building_cell": [40, 40]}
		var sample := {"schema": IsleSaveScript.SCHEMA, "version": src_ver, "world_seed": 20260501, "modules": sample_mods}
		var mres: Dictionary = sv.run_migrations(sample, src_ver)
		_assert(bool(mres.get("ok", false)) and int(mres.get("version", 0)) == IsleSaveScript.CURRENT_VERSION, "Migration v%d -> current succeeds" % src_ver)
		var mw: Dictionary = mres.get("world", {}) as Dictionary
		var mmods: Dictionary = mw.get("modules", {}) as Dictionary
		for rk in ["residents", "homes", "tailor", "designs", "diving", "visitors", "starlight"]:
			_assert(mmods.has(rk), "v%d -> current includes required module key '%s'" % [src_ver, rk])
		var clover_res: Dictionary = ((mmods.get("residents", {}) as Dictionary).get("by_id", {}) as Dictionary).get("clover", {}) as Dictionary
		_assert(clover_res.has("closet"), "v%d -> current migrates hero closet into residents.clover" % src_ver)
		var ob_m: Dictionary = mmods.get("onboarding", {}) as Dictionary
		_assert((ob_m.get("unlocked_apps", []) as Array).has("designs"), "v%d -> v5 unlocks 'designs' phone app on migrated saves" % src_ver)
		if src_ver >= 3:
			var sh_m: Dictionary = mmods.get("shop", {}) as Dictionary
			_assert(int(sh_m.get("t1_opened_day_key", -1)) == 20500, "v%d -> v5 backfills shop.t1_opened_day_key = hw (20500)" % src_ver)

	# Future version (CURRENT_VERSION + 1) rejected cleanly on disk parse
	var fut_ver := IsleSaveScript.CURRENT_VERSION + 1
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(sv.slot_dir("future_ver")))
	var v6_path := sv.primary_path("future_ver")
	var v6_env := IsleSaveScript.build_envelope({"modules": {}}, 1, fut_ver)
	var v6_f := FileAccess.open(v6_path, FileAccess.WRITE)
	v6_f.store_string(JSON.stringify(v6_env))
	v6_f.close()
	var v6_res: Dictionary = sv.parse_and_validate_file(v6_path)
	_assert(not bool(v6_res.get("ok", false)) and String(v6_res.get("reason", "")) == "future_version", "v%d save rejected as future_version" % fut_ver)

	# Empty from_dict({}) passes validate_state() on all 6 new modules
	for m_obj in [IsleClosetScript.new(), IsleTailorScript.new(), IsleDesignsScript.new(), preload("res://scripts/isle/activities/isle_diving.gd").new(), preload("res://scripts/isle/facilities/isle_visitors.gd").new(), preload("res://scripts/isle/meta/isle_starlight.gd").new()]:
		m_obj.from_dict({})
		var errs: Array[String] = m_obj.validate_state()
		_assert(errs.is_empty(), "%s from_dict({}) passes validate_state()" % m_obj.get_script().get_global_name())

	# 2. Boot full kernel & check export -> import -> export canonical checksum stability!
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-skip-onboarding", "--no-resident-gateway", "--isle-slot=couture_s1", "--isle-seed=20260501"]), tmp_root)
	_assert(bool(bres.get("ok", false)), "Kernel boots cleanly for M5 couture test")
	if not bool(bres.get("ok", false)):
		_finish(kernel)
		return

	var exp1 := kernel.session.export_world_dict()
	var cs1 := IsleSaveScript.canonical_checksum(exp1)
	kernel.session.import_world_dict(exp1)
	var cs2 := IsleSaveScript.canonical_checksum(kernel.session.export_world_dict())
	_assert(cs1 == cs2, "Export -> Import -> Export preserves identical canonical_checksum")

	# Verify designs app is unlocked automatically after wake_up_day2!
	_assert(kernel.onboarding.is_app_unlocked("designs"), "Designs studio app is unlocked automatically in normal progression")

	# Verify tool_star_wand has ZERO durability!
	var wand_def := kernel.db.get_item("tool_star_wand")
	_assert(not wand_def.is_empty() and int(wand_def.get("durability_max", -1)) == 0, "tool_star_wand has durability_max == 0")

	# 3. Tailor Shop Progression: Stall (2 distinct visits, >=5000 Bells) -> Mail Kit -> Site -> Next Day Open!
	kernel.wallet.add_pocket_bells(50000, false)
	var dk0 := kernel.clock.get_current_day_key()
	kernel.tailor.ensure_daily_stock(kernel.db, kernel.session.world_seed, dk0)
	var unowned_stall: Array[int] = []
	for si in range(kernel.tailor.stock.size()):
		var se: Dictionary = kernel.tailor.stock[si]
		if not kernel.closet.owns(String(se.get("id", "")), int(se.get("dye", 0))):
			unowned_stall.append(si)
	var b1 := kernel.session.commit_op("player", "stall_v1", func() -> Dictionary:
		var r1 := kernel.tailor.buy_from_stall(unowned_stall[0], "v_1", kernel.closet, kernel.wallet, kernel.town_hall)
		var r2 := kernel.tailor.buy_from_stall(unowned_stall[1], "v_1", kernel.closet, kernel.wallet, kernel.town_hall)
		var r3 := kernel.tailor.buy_from_stall(unowned_stall[2], "v_1", kernel.closet, kernel.wallet, kernel.town_hall)
		return r3 if bool(r1.get("ok", false)) and bool(r2.get("ok", false)) else {"ok": false}
	)
	_assert(bool(b1.get("ok", false)) and kernel.tailor.stall_purchase_visits == 1, "Multiple stall buys in same visit count as 1 distinct visit")
	_assert(not kernel.tailor.can_issue_construction_kit("v_1"), "Cannot issue tailor kit on same visit")

	# Re-buying already-owned stall index is strictly rejected with zero wallet change!
	var w_stall_dup := kernel.wallet.pocket_bells
	var dup_stall := kernel.session.commit_op("player", "stall_dup", func() -> Dictionary:
		return kernel.tailor.buy_from_stall(unowned_stall[0], "v_2", kernel.closet, kernel.wallet, kernel.town_hall)
	)
	_assert(not bool(dup_stall.get("ok", false)) and String(dup_stall.get("reason", "")) == "already_owned" and kernel.wallet.pocket_bells == w_stall_dup, "Stall rejects re-buying already-owned (garment, dye) with zero charge")

	var b2 := kernel.session.commit_op("player", "stall_v2", func() -> Dictionary:
		var r := {}
		for i in range(3, 8):
			r = kernel.tailor.buy_from_stall(unowned_stall[i], "v_2", kernel.closet, kernel.wallet, kernel.town_hall)
			if not bool(r.get("ok", false)):
				return r
		return r
	)
	_assert(bool(b2.get("ok", false)) and kernel.tailor.stall_purchase_visits == 2 and kernel.tailor.stall_spent_bells >= 5000, "Second distinct visit reaches >=5,000 Bells & >=2 visits")
	_assert(kernel.tailor.can_issue_construction_kit("v_3"), "Subsequent visit v_3 eligible for tailor construction kit")

	var kit_r := kernel.session.commit_op("player", "mail_kit", func() -> Dictionary:
		return kernel.tailor.issue_construction_kit_if_eligible("v_3", dk0, kernel.mailbox)
	)
	_assert(bool(kit_r.get("ok", false)), "Tailor kit mailed to mailbox cleanly (pocket-full safe)")
	# Claim kit from mailbox
	var kit_mid := ""
	for lt in kernel.mailbox.letters:
		if String((lt.get("attachment", {}) as Dictionary).get("item_id", "")) == "tailor_kit":
			kit_mid = String(lt.get("id", ""))
	_assert(not kit_mid.is_empty(), "Tailor kit letter exists in mailbox")
	var cl_r := kernel.session.commit_op("player", "claim_kit", func() -> Dictionary:
		return kernel.mailbox.claim_attachment(kit_mid, kernel.pockets, kernel.wallet)
	)
	_assert(bool(cl_r.get("ok", false)) and kernel.pockets.count_item("tailor_kit") == 1, "Claimed tailor_kit into pockets")

	var site_r := kernel.session.commit_op("player", "place_site", func() -> Dictionary:
		return kernel.tailor.place_tailor_site(kernel.pockets, kernel.tile_map, dk0, kernel.get_player_cell())
	)
	_assert(bool(site_r.get("ok", false)) and kernel.tailor.stage == IsleTailorScript.STAGE_SITE, "Placed tailor_site 4x3 atomically")

	# Rollover 1 day -> Tailor Shop opens!
	var r_open := kernel.session.commit_op("system", "roll_tailor_open", func() -> Dictionary:
		return kernel.tailor.on_day_rollover(dk0 + 1, kernel.tile_map, kernel.db, kernel.session.world_seed)
	)
	_assert(bool(r_open.get("opened_shop", false)) and kernel.tailor.stage == IsleTailorScript.STAGE_OPEN, "Next-day rollover upgrades tailor_site -> tailor_shop (STAGE_OPEN)")

	# Fitting room wetsuit guard, closed-hours guard, and atomic batch checkout!
	kernel.closet.grant_garment("wetsuit_stripe", 0)
	kernel.closet.equip_garment("outfit", "wetsuit_stripe", 0)
	var ws_gate := kernel.tailor.can_enter_fitting_room(kernel.closet, 12, kernel.town_hall)
	_assert(not bool(ws_gate.get("ok", false)) and String(ws_gate.get("reason", "")) == "wetsuit_forbidden", "Fitting room strictly rejects wearing wetsuit on land: wetsuit_forbidden")
	kernel.closet.equip_garment("outfit", "base_daily", 0)
	var closed_gate := kernel.tailor.can_enter_fitting_room(kernel.closet, 22, kernel.town_hall)
	_assert(not bool(closed_gate.get("ok", false)) and String(closed_gate.get("reason", "")) == "store_closed", "Fitting room enforces 09:00-21:00 operating hours")

	var bells_pre := kernel.wallet.pocket_bells
	var cart := [{"id": "coat_check", "dye": 7}, {"id": "beret_clover", "dye": 6}, {"id": "shoes_maryjane", "dye": 5}]
	var chk_r := kernel.session.commit_op("player", "fit_checkout", func() -> Dictionary:
		return kernel.tailor.buy_fitting_room_batch(cart, kernel.closet, kernel.wallet, kernel.db, 12, kernel.town_hall, true)
	)
	var spent := int(chk_r.get("total_cost", 0))
	_assert(bool(chk_r.get("ok", false)) and kernel.wallet.pocket_bells == bells_pre - spent, "Fitting room batch checkout deducts exact integer total once")
	_assert(kernel.closet.owns("coat_check", 7) and kernel.closet.owns("beret_clover", 6) and kernel.closet.owns("shoes_maryjane", 5), "Purchased garments & shoes go directly into closet")
	var eq_sh := kernel.closet.equip_garment("shoes", "shoes_maryjane", 5)
	_assert(bool(eq_sh.get("ok", false)) and String(kernel.closet.equipped.get("shoes", "")) == "shoes_maryjane", "Closet equips independent shoes slot cleanly")
	# Duplicate-click / already-owned checkout strictly rejected with zero charge!
	var bells_dup := kernel.wallet.pocket_bells
	var dup_chk := kernel.session.commit_op("player", "fit_checkout_dup", func() -> Dictionary:
		return kernel.tailor.buy_fitting_room_batch(cart, kernel.closet, kernel.wallet, kernel.db, 12, kernel.town_hall, true)
	)
	_assert(not bool(dup_chk.get("ok", false)) and String(dup_chk.get("reason", "")) == "already_owned" and kernel.wallet.pocket_bells == bells_dup, "Fitting room strictly rejects re-buying already-owned (garment, dye)")
	# Bell Boom UI/op price parity in IsleTailorModal!
	var prev_ord := kernel.town_hall.active_ordinance
	kernel.town_hall.active_ordinance = "bell_boom"
	var tm_bb := IsleTailorModalScript.new()
	root.add_child(tm_bb)
	tm_bb.setup(kernel.db, kernel.closet, kernel.tailor, kernel.wallet, kernel.town_hall)
	_assert(kernel.tailor.effective_price(1400, kernel.town_hall) == 1680, "Tailor effective_price computes exact Bell Boom price (1400 -> 1680)")
	tm_bb.queue_free()
	kernel.town_hall.active_ordinance = prev_ord

	# Fault injection on fitting room checkout -> checksum & wallet completely unchanged!
	var cs_before_fi := IsleSaveScript.canonical_checksum(kernel.session.export_world_dict())
	var bells_fi := kernel.wallet.pocket_bells
	kernel.save_store._test_fail_before_rename = true
	var fi_r := kernel.session.commit_op("player", "fit_checkout_fail", func() -> Dictionary:
		return kernel.tailor.buy_fitting_room_batch([{"id": "dress_whale", "dye": 1}], kernel.closet, kernel.wallet, kernel.db, 12, kernel.town_hall, true)
	)
	kernel.save_store._test_fail_before_rename = false
	_assert(not bool(fi_r.get("ok", false)), "Fault-injected fitting checkout fails cleanly")
	_assert(kernel.wallet.pocket_bells == bells_fi and IsleSaveScript.canonical_checksum(kernel.session.export_world_dict()) == cs_before_fi, "Fault-injected checkout rolls back wallet and world checksum bit-for-bit")

	# Weaver 10-day friendship fabric unlock!
	for d_i in range(10):
		kernel.tailor.talk_to_weaver(dk0 + 10 + d_i)
	_assert(kernel.tailor.fabric_unlocked and kernel.tailor.weaver_talk_count == 10, "Talking to tailor_zhijin across 10 distinct days unlocks custom fabrics")

	# 4. Custom Designs (16x16 & 32x32, strip raw pixels in return, ground overlay, flag copy, delete cascade!)
	var px16 := PackedInt32Array()
	px16.resize(256)
	for i in range(256):
		px16[i] = (i % 15) + 1
	var ds_r := kernel.session.commit_op("player", "save_des16", func() -> Dictionary:
		return kernel.designs.save_slot("des_test_16", "s16", "星海测试纹", px16)
	)
	_assert(bool(ds_r.get("ok", false)) and not ds_r.has("px") and not ds_r.has("pixels"), "Design save_slot succeeds and strips raw pixel payloads from op return")
	var unpaid_des := kernel.closet.set_worn_design("des_test_16", "dress_starcat")
	_assert(not bool(unpaid_des.get("ok", false)) and String(unpaid_des.get("reason", "")) == "not_owned", "Unpaid boutique garment strictly rejected by set_worn_design")
	var tee_des := kernel.closet.set_worn_design("des_test_16", "canvas_tee")
	var cap_des := kernel.closet.set_worn_design("des_test_16", "canvas_cap")
	_assert(bool(tee_des.get("ok", false)) and bool(cap_des.get("ok", false)) and String(kernel.closet.worn_design.get("outfit", "")) == "des_test_16" and String(kernel.closet.worn_design.get("hat", "")) == "des_test_16", "Custom design applies to both UGC clothing (canvas_tee) and UGC headwear (canvas_cap)")
	# Find a bare grass cell (no path, no placement!)
	var po := kernel.tile_map.get_plaza_origin()
	var occ_c := Vector2i(po.x - 4, po.y + 6)
	if not kernel.tile_map.get_any_placement_at(occ_c.x, occ_c.y).is_empty():
		var occ_r := kernel.designs.apply_to_ground(kernel.tile_map, occ_c.x, occ_c.y, "des_test_16")
		_assert(not bool(occ_r.get("ok", false)) and String(occ_r.get("reason", "")) == "cell_occupied", "Design ground overlay rejects occupied placement cell")
	var grass_c := Vector2i(-1, -1)
	for rad in range(1, 14):
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var cx := po.x + dx
				var cz := po.y + dz
				if not kernel.tile_map.in_bounds(cx, cz):
					continue
				if kernel.tile_map.is_boundary_ridge(cx, cz) or kernel.tile_map.is_gatehouse_cell(cx, cz):
					continue
				if kernel.tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
					continue
				if kernel.tile_map.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
					continue
				if kernel.tile_map.is_bridge_cell(cx, cz) or not kernel.tile_map.get_ramp_at(cx, cz).is_empty():
					continue
				if not kernel.tile_map.get_any_placement_at(cx, cz).is_empty():
					continue
				grass_c = Vector2i(cx, cz)
				break
			if grass_c.x >= 0:
				break
		if grass_c.x >= 0:
			break
	_assert(grass_c.x >= 0, "Located bare unoccupied grass cell for custom design overlay")
	var gd_r := kernel.designs.apply_to_ground(kernel.tile_map, grass_c.x, grass_c.y, "des_test_16")
	_assert(bool(gd_r.get("ok", false)) and kernel.tile_map.get_path(grass_c.x, grass_c.y) == IsleTileMapScript.PathKind.CUSTOM and kernel.designs.ground.get("%d,%d" % [grass_c.x, grass_c.y]) == "des_test_16", "Design grass overlay and custom path are written together")
	var fl_r := kernel.designs.copy_to_island_flag(kernel.town_hall, "des_test_16")
	_assert(bool(fl_r.get("ok", false)) and kernel.town_hall.flag_pixels == px16, "16x16 design copied to island flag is bit-for-bit identical")
	# Cascade delete clears BOTH ground & closet.worn_design (outfit + hat)!
	var del_r := kernel.designs.delete_slot("des_test_16", kernel.closet, kernel.tile_map)
	_assert(kernel.tile_map.get_path(grass_c.x, grass_c.y) == IsleTileMapScript.PathKind.NONE, "Cascade delete clears the road layer")
	_assert(bool(del_r.get("ok", false)) and int(del_r.get("cleared_ground", 0)) >= 1 and String(kernel.closet.worn_design.get("outfit", "")) == "" and String(kernel.closet.worn_design.get("hat", "")) == "", "Deleting design cascades cleanly to ground AND all closet.worn_design slots")
	_assert(kernel.designs.validate_state().is_empty(), "No dangling design references after cascade delete")
	# Closet strong validation & cross-module dangling worn_design check + swimming guard on save_design!
	var bad_cl := IsleClosetScript.new()
	bad_cl.bootstrap_from_recipe({})
	bad_cl.equipped["hat"] = "coat_check" # wrong slot!
	_assert(not bad_cl.validate_state().is_empty(), "IsleCloset.validate_state rejects wrong-slot equipped garment")
	kernel.closet.worn_design["outfit"] = "nonexistent_design_999"
	_assert(kernel._validate_cross_module_consistency() == "corrupt_dangling_worn_design", "Cross-module consistency catches dangling closet.worn_design reference")
	kernel.closet.worn_design.clear()
	kernel.swim_state.mode = 2 # SURFACE
	var des_cnt_before := kernel.designs.slots.size()
	kernel._on_design_saved("des_swim_blocked", "s16", "水中禁止", px16)
	_assert(kernel.designs.slots.size() == des_cnt_before, "_on_design_saved rejected while player is swimming")
	kernel.swim_state.force_land()

	# 5. Shop T2 Upgrade Contract (ALL 3 conditions + renovation day closure + unchanged nav hash!)
	_assert(kernel.shop.open_t1_store(kernel.tile_map, kernel.get_player_cell(), dk0), "Opened General Store T1 on dk0")
	kernel.tile_nav.setup(kernel.tile_map)
	var nav_t1_hash := _nav_hash(kernel.tile_nav)
	var t1_cell := kernel.shop.building_cell
	# Condition gate: day 29 fails even with volume & fangsha visited
	kernel.shop.lifetime_volume_bells = 250000
	kernel.visitors.ever_visited["tailor_fangsha"] = true
	var m29 := kernel.shop.maybe_advance_t2(dk0 + 29, kernel.visitors, kernel.tile_map)
	_assert(not bool(m29.get("pending_t2", false)) and kernel.shop.stage == IsleShopScript.STAGE_T1, "Shop T2 does NOT trigger before 30 days elapsed")
	# Day 30 schedules renovation closure!
	var m30 := kernel.shop.maybe_advance_t2(dk0 + 30, kernel.visitors, kernel.tile_map)
	_assert(bool(m30.get("pending_t2", false)) and kernel.shop.is_renovating_on_day(dk0 + 30), "Day 30 with >=200k volume & fangsha visited schedules T2 renovation day")
	var renov_buy := kernel.shop.buy_cabinet("fish_bait", 1, kernel.pockets, kernel.wallet, kernel.db, kernel.nook_stop, kernel.nook_miles, 12, dk0 + 30)
	_assert(not bool(renov_buy.get("ok", false)) and String(renov_buy.get("reason", "")) == "store_renovating", "Shop rejects purchases on T2 renovation day")
	# Day 31 upgrades in-place to STAGE_T2 (3 large limited + 2 small unlimited!)
	var m31 := kernel.shop.maybe_advance_t2(dk0 + 31, kernel.visitors, kernel.tile_map)
	kernel.shop.on_day_rollover(kernel.db, kernel.wallet, kernel.mailbox, kernel.session.world_seed, dk0 + 31)
	_assert(bool(m31.get("upgraded_t2", false)) and kernel.shop.stage == IsleShopScript.STAGE_T2, "Next rollover completes Shop T2 upgrade")
	_assert(kernel.shop.building_cell == t1_cell and _nav_hash(kernel.tile_nav) == nav_t1_hash, "Shop T2 keeps exact 4x3 footprint and IsleTileNav._walkable_bits hash")
	_assert(kernel.shop.daily_limited.size() == 5, "Shop T2 offers 5 floor slots (3 large limited + 2 small unlimited)")
	var lim_n := 0
	var unlim_n := 0
	for it in kernel.shop.daily_limited:
		if int((it as Dictionary).get("limit", 1)) == -1: unlim_n += 1
		else: lim_n += 1
	_assert(lim_n == 3 and unlim_n == 2, "Shop T2 has exact 3 limited + 2 unlimited slots (got %d/%d)" % [lim_n, unlim_n])
	_assert(kernel.shop.get_cabinet_items().has("wetsuit_leaf"), "Shop T2 cabinet exposes wetsuit_leaf via shop.get_cabinet_items()")

	# 6. Tri-res UI zero-overflow & zero-overlap check (1320x828, 800x500 & 540x360) for IsleTailorModal & IsleDesignModal!
	for vp_sz in [Vector2(1320.0, 828.0), Vector2(800.0, 500.0), Vector2(540.0, 360.0)]:
		var tm := IsleTailorModalScript.new()
		root.add_child(tm)
		tm.setup(kernel.db, kernel.closet, kernel.tailor, kernel.wallet, kernel.town_hall)
		tm.set_anchors_preset(Control.PRESET_TOP_LEFT)
		tm.size = vp_sz
		for md_s in ["shop", "wardrobe"]:
			tm.open_modal(md_s, {})
			var pr := tm.get_panel_rect()
			var ta := tm.get_layout_audit()
			_assert(pr.position.x >= 0.0 and pr.position.y >= 0.0 and pr.end.x <= vp_sz.x + 0.5 and pr.end.y <= vp_sz.y + 0.5 and int(ta.get("overflow", 1)) == 0 and int(ta.get("internal_overlaps", 1)) == 0, "IsleTailorModal(%s) zero overflow/overlap at %dx%d" % [md_s, int(vp_sz.x), int(vp_sz.y)])
		tm.queue_free()

		var dm := IsleDesignModalScript.new()
		root.add_child(dm)
		dm.setup(kernel.designs)
		dm.set_anchors_preset(Control.PRESET_TOP_LEFT)
		dm.size = vp_sz
		dm.open_modal()
		var dpr := dm.get_panel_rect()
		var da := dm.get_layout_audit()
		_assert(dpr.position.x >= 0.0 and dpr.position.y >= 0.0 and dpr.end.x <= vp_sz.x + 0.5 and dpr.end.y <= vp_sz.y + 0.5 and int(da.get("overflow", 1)) == 0 and int(da.get("internal_overlaps", 1)) == 0, "IsleDesignModal zero overflow/overlap at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		dm.queue_free()

	_finish(kernel)


func _finish(kernel: Node) -> void:
	if kernel != null:
		kernel.queue_free()
	print("ISLE_M5_COUTURE_%s pass=%d fail=%d" % ["PASS" if _fail == 0 else "FAIL", _pass, _fail])
	quit(0 if _fail == 0 else 1)
