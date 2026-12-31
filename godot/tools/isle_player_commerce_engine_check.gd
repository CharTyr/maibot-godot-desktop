extends SceneTree
## Headless Adversarial Verification Suite for Phase 5 Player Commerce Engine (Wave 3B-Engine):
##   1. Forbidden poison-pills & boundary guards (0 G harbor_gift, locked, tools, passes/keys,
##      play_only tabletop boxes, active dining/occupied seats, host tables carrying children).
##   2. Three sale modes & physical conservation (consumable incl. pc1| procedural dish + price memory,
##      sample deducting shared unlocked non-gift storage while leaving display/locked/0G gift intact,
##      replica preserving design easel & allow_copy/allow_remix tabletop box masters).
##   3. Sold-out pinned slots, IsleVenueSemantics commerce retention on empty-shelf pins, and
##      manager auto-restock from shared fridge/storage preserving exact SKU, price & pinned=true,
##      plus free-slot autonomous curation without touching pinned slots.
##   4. Outdoor stalls & signboard linking (<= 6.0 m radius, remote manager payout while absent,
##      outdoor pinned sold-out restock).
##   5. Atomic rollback (payee wallet+ABD cap full & disk save failure), fail-closed save tampering
##      rejection in IsleTileMap.validate_state() + IsleSession read_only lock, empty-state 0-diff
##      omission, and IsleHomeSnapshot zero-leak privacy disinfection.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleSessionScript = preload("res://scripts/isle/core/isle_session.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleHomesStoreScript = preload("res://scripts/isle/core/isle_homes_store.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleResidentsStoreScript = preload("res://scripts/isle/core/isle_residents_store.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleVenueSemanticsScript = preload("res://scripts/isle/facilities/isle_venue_semantics.gd")
const IslePlayerCommerceScript = preload("res://scripts/isle/facilities/isle_player_commerce.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleUgcRegistryScript = preload("res://scripts/isle/agents/isle_ugc_registry.gd")
const IsleTabletopStarterScript = preload("res://scripts/isle/tabletop/isle_tabletop_starter.gd")
const IsleHomeSnapshotScript = preload("res://scripts/isle/social/isle_home_snapshot.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleCabinScript = preload("res://scripts/isle/facilities/isle_cabin.gd")
const ValleyCharacterMakerScript = preload("res://scripts/valley_character_maker.gd")
const IsleOutdoorHistoryScript = preload("res://scripts/isle/activities/isle_outdoor_history.gd")

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _tmp_dirs: Array[String] = []


func _assert(cond: bool, msg: String, detail: Variant = null) -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % msg)
	else:
		_failed += 1
		var suffix := "" if detail == null else (" | detail=%s" % str(detail))
		var full := "%s%s" % [msg, suffix]
		_failures.append(full)
		printerr("  [FAIL] %s" % full)


func _make_tmp_dir(tag: String) -> String:
	var stamp := "%d_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id(), int(Time.get_ticks_usec() % 100000)]
	var p := "/tmp/mv_commerce_%s_%s" % [tag, stamp]
	DirAccess.make_dir_recursive_absolute(p)
	_tmp_dirs.append(p)
	return p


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


func _cleanup_tmp() -> void:
	for p in _tmp_dirs:
		_rm_tree(p)
	_tmp_dirs.clear()


func _initialize() -> void:
	call_deferred("_run")


func _make_base_tile_map() -> IsleTileMapScript:
	var tm := IsleTileMapScript.new()
	tm.ground_arr.fill(IsleTileMapScript.Ground.GRASS)
	tm.height_arr.fill(1)
	tm.landmarks["plaza_origin"] = [53, 52]
	tm.landmarks["airport_tile"] = [56, 86]
	return tm


func _make_sandbox(db: IsleContentDBScript, tag: String, volatile: bool = true) -> Dictionary:
	var save_dir := _make_tmp_dir(tag)
	var store := IsleSaveScript.new(save_dir, save_dir + "/_rec")
	var sess := IsleSessionScript.new(store)
	sess.volatile_mode = volatile
	var tm := _make_base_tile_map()
	var homes := IsleHomesStoreScript.new()
	homes.setup(db)
	homes.get_hero_home().stage = 2
	homes.set_home_placement("home_clover", "player_home_clover")
	var cr_venue := homes.create_player_home("home_000001", "player_home_000001", 2, "晴风小馆")
	_assert(bool(cr_venue.get("ok", false)), "[%s] created venue building home_000001" % tag, cr_venue)

	var residents := IsleResidentsStoreScript.new()
	residents.setup(db)
	residents.ensure_resident("starter_uchi", "manager", "home_partner_cabin")
	var rec: Dictionary = ValleyCharacterMakerScript.read_recipe(ValleyCharacterMakerScript.from_seed(512, true))
	var res3 := residents.create_resident("res_000001", "阿橘", rec, "classic", "home_clover")
	_assert(res3 != null, "[%s] created 3rd resident res_000001" % tag)
	residents.get_resident("clover").closet.bootstrap_from_recipe({}, false)
	residents.get_resident("starter_uchi").closet.bootstrap_from_recipe({}, false)

	sess.register_module("tile_map", tm)
	sess.register_module("homes", homes)
	sess.register_module("residents", residents)
	if not volatile:
		var op_open := sess.open_or_create("slot_1", 20260501)
		_assert(bool(op_open.get("ok", false)), "[%s] persistent session opened" % tag, op_open)
		# Re-apply initialized test fixture state and commit gen=1 baseline
		tm.ground_arr.fill(IsleTileMapScript.Ground.GRASS)
		tm.height_arr.fill(1)
		tm.landmarks["plaza_origin"] = [53, 52]
		tm.landmarks["airport_tile"] = [56, 86]
		homes.get_hero_home().stage = 2
		homes.set_home_placement("home_clover", "player_home_clover")
		homes.create_player_home("home_000001", "player_home_000001", 2, "晴风小馆")
		residents.ensure_resident("starter_uchi", "manager", "home_partner_cabin")
		residents.create_resident("res_000001", "阿橘", rec, "classic", "home_clover")
		residents.get_resident("clover").closet.bootstrap_from_recipe({}, false)
		residents.get_resident("starter_uchi").closet.bootstrap_from_recipe({}, false)
		var base_commit := sess.commit_op("player", "init_commerce_fixture", func() -> Dictionary: return {"ok": true})
		_assert(bool(base_commit.get("ok", false)), "[%s] gen=1 baseline committed cleanly" % tag, base_commit)

	return {
		"store": store,
		"session": sess,
		"tile_map": tm,
		"homes": homes,
		"residents": residents,
	}


func _register_test_tabletop_box(ugc: IsleUgcRegistryScript, box_id: String, lic: String) -> String:
	var box_dict := IsleTabletopStarterScript.load_tidebridge_full_box()
	box_dict["box_id"] = box_id
	box_dict["title"] = "测试桌游-" + lic
	box_dict["license"] = lic
	if box_dict.get("lineage") is Dictionary:
		var lin := (box_dict["lineage"] as Dictionary).duplicate(true)
		lin["original_author_fp"] = "local_tester"
		lin["current_author_fp"] = "local_tester"
		lin["original_author_name"] = "测试作者"
		lin["current_author_name"] = "测试作者"
		box_dict["lineage"] = lin
	var res := ugc.register_tabletop_box(box_dict, "local_tester", "测试作者", 1)
	_assert(bool(res.get("ok", false)), "registered test tabletop box %s (%s)" % [box_id, lic], res)
	return ugc.ensure_tabletop_box_runtime_item(box_id)


func _run() -> void:
	print("=== MaiValley Phase 5 Player Commerce Engine Adversarial Check ===")
	var db := IsleContentDBScript.new()
	var ok_db := db.load_all()
	_assert(ok_db and db.load_errors.is_empty(), "IsleContentDB loaded cleanly", db.load_errors)

	_test_1_forbidden_and_boundaries(db)
	_test_2_three_modes_and_conservation(db)
	_test_3_sold_out_pins_and_manager_restock(db)
	_test_4_outdoor_stalls_and_signboard_linking(db)
	_test_5_rollback_fail_closed_and_snapshot_privacy(db)
	_test_6_review_regressions(db)

	_cleanup_tmp()
	if _failed > 0:
		printerr("ISLE_PLAYER_COMMERCE_ENGINE_CHECK_FAIL pass=%d fail=%d" % [_passed, _failed])
		for fm in _failures:
			printerr("  -> %s" % fm)
		quit(1)
		return
	print("ISLE_PLAYER_COMMERCE_ENGINE_CHECK_PASS pass=%d fail=0" % _passed)
	quit(0)


func _test_1_forbidden_and_boundaries(db: IsleContentDBScript) -> void:
	print("[1/5] Forbidden poison-pills, tools, keys, play_only boxes, occupied & host-table guards")
	var sb := _make_sandbox(db, "t1", true)
	var sess := sb["session"] as IsleSessionScript
	var tm := sb["tile_map"] as IsleTileMapScript
	var homes := sb["homes"] as IsleHomesStoreScript

	var ugc := IsleUgcRegistryScript.new()
	ugc.setup(db, null, null, "t1", true)
	var play_only_iid := _register_test_tabletop_box(ugc, "box_locked_playonly", "play_only")
	var allow_copy_iid := _register_test_tabletop_box(ugc, "box_copy_ok", "allow_copy")

	# A. Direct can_item_be_listed poison-pill checks
	var c_gift_dish := IslePlayerCommerceScript.can_item_be_listed("dish_fruit_tart", {"harbor_gift": true, "sell_price_override": 0}, db)
	_assert(not bool(c_gift_dish["ok"]) and String(c_gift_dish["reason"]) == "harbor_gift_unsellable", "0G harbor_gift dish rejected", c_gift_dish)

	var c_gift_furn := IslePlayerCommerceScript.can_item_be_listed("furn_wooden_chair", {"harbor_gift": true}, db)
	_assert(not bool(c_gift_furn["ok"]) and String(c_gift_furn["reason"]) == "harbor_gift_unsellable", "0G harbor_gift furniture rejected", c_gift_furn)

	var c_spo_zero := IslePlayerCommerceScript.can_item_be_listed("fruit_apple", {"sell_price_override": 0}, db)
	_assert(not bool(c_spo_zero["ok"]) and String(c_spo_zero["reason"]) == "harbor_gift_unsellable", "sell_price_override==0 non-box rejected", c_spo_zero)

	var c_locked := IslePlayerCommerceScript.can_item_be_listed("dish_fruit_tart", {"locked": true}, db)
	_assert(not bool(c_locked["ok"]) and String(c_locked["reason"]) == "item_locked", "locked item rejected", c_locked)

	for tool_id in ["tool_shovel", "tool_iron_axe", "tool_rod", "tool_flimsy_net"]:
		var ct := IslePlayerCommerceScript.can_item_be_listed(tool_id, {}, db)
		_assert(not bool(ct["ok"]) and String(ct["reason"]) == "tool_unsellable", "tool %s rejected" % tool_id, ct)

	for restricted_id in ["harbor_pass", "nook_miles_ticket", "bells_bag_10000", "furn_keepsake_photo_frame", "camp_tent_kit", "spoiled_food", "nonexistent_item_xyz"]:
		var cr := IslePlayerCommerceScript.can_item_be_listed(restricted_id, {}, db)
		_assert(not bool(cr["ok"]), "restricted/unknown item %s rejected" % restricted_id, cr)

	var c_served := IslePlayerCommerceScript.can_item_be_listed("dish_fruit_tart", {"served_portions": 2}, db)
	_assert(not bool(c_served["ok"]) and String(c_served["reason"]) == "dish_in_use", "actively served dish rejected", c_served)

	var c_occ := IslePlayerCommerceScript.can_item_be_listed("furn_wooden_chair", {"occupied": true}, db)
	_assert(not bool(c_occ["ok"]) and String(c_occ["reason"]) == "item_occupied", "occupied seat rejected", c_occ)

	var c_po_reg := IslePlayerCommerceScript.can_item_be_listed(play_only_iid, {"tabletop_box_id": "box_locked_playonly"}, db, {"ugc_registry": ugc})
	_assert(not bool(c_po_reg["ok"]) and String(c_po_reg["reason"]) == "play_only_tabletop_box", "play_only tabletop box rejected via ugc_registry", c_po_reg)

	var c_po_lit := IslePlayerCommerceScript.can_item_be_listed("item_tabletop_box", {"tabletop_box_id": "custom_po", "license": "play_only"}, db)
	_assert(not bool(c_po_lit["ok"]) and String(c_po_lit["reason"]) == "play_only_tabletop_box", "play_only literal item_tabletop_box rejected", c_po_lit)

	var c_copy_ok := IslePlayerCommerceScript.can_item_be_listed(allow_copy_iid, {"tabletop_box_id": "box_copy_ok"}, db, {"ugc_registry": ugc})
	_assert(bool(c_copy_ok["ok"]) and String(c_copy_ok["mode"]) == "replica", "allow_copy tabletop box allowed as replica", c_copy_ok)

	# B. Indoor host table with surface child: consumable rejected, sample allowed, child listing allowed!
	var vh := homes.get_home("home_000001")
	(vh.rooms["main"] as Dictionary)["items"] = [
		{"uid": "tbl_1", "id": "furn_wooden_table", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
		{"uid": "dish_1", "id": "dish_fruit_tart", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
		{"uid": "chair_occ", "id": "furn_wooden_chair", "x2": -4, "z2": 0, "rot": 0, "variant": "", "meta": {}},
	]
	vh.set_runtime_occupied_uid("main", "chair_occ", true)
	var r_occ_chair := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "chair_occ", 500, "clover", false, "sample")
	_assert(not bool(r_occ_chair["ok"]) and String(r_occ_chair["reason"]) == "item_occupied", "runtime-occupied indoor chair rejected", r_occ_chair)

	var r_tbl_cons := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "tbl_1", 1800, "clover", false, "consumable")
	_assert(not bool(r_tbl_cons["ok"]) and String(r_tbl_cons["reason"]) == "table_has_surface_children", "indoor host table with child rejected in consumable mode", r_tbl_cons)

	var r_tbl_samp := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "tbl_1", 2400, "clover", false, "sample")
	_assert(bool(r_tbl_samp["ok"]) and String((r_tbl_samp["sale"] as Dictionary)["mode"]) == "sample", "indoor host table with child allowed in sample mode", r_tbl_samp)

	var r_child_ok := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "dish_1", 980, "clover", true)
	_assert(bool(r_child_ok["ok"]) and String((r_child_ok["sale"] as Dictionary)["mode"]) == "consumable", "tabletop child dish listed cleanly", r_child_ok)

	# C. Outdoor host table with surface child: consumable rejected, sample allowed
	tm.add_placement({"id": "out_tbl", "kind": "furniture", "item_id": "furn_wooden_table", "cx": 20, "cz": 20, "w": 2, "h": 2, "rot": 0, "blocking": true, "meta": {}})
	tm.add_placement({"id": "out_dish", "kind": "furniture", "item_id": "dish_fruit_tart", "cx": 20, "cz": 20, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "out_tbl", "surface_slot": 0, "local_offset": [0.0, 1.0, 0.0]}})
	var r_otbl_cons := IslePlayerCommerceScript.list_outdoor_item(sess, tm, db, "out_tbl", 2000, "clover", false, "consumable")
	_assert(not bool(r_otbl_cons["ok"]) and String(r_otbl_cons["reason"]) == "table_has_surface_children", "outdoor host table with child rejected in consumable mode", r_otbl_cons)
	var r_otbl_samp := IslePlayerCommerceScript.list_outdoor_item(sess, tm, db, "out_tbl", 2000, "clover", false, "sample")
	_assert(bool(r_otbl_samp["ok"]), "outdoor host table with child allowed in sample mode", r_otbl_samp)


func _test_2_three_modes_and_conservation(db: IsleContentDBScript) -> void:
	print("[2/5] Three sale modes (consumable / sample / replica), price memory & stock conservation")
	var sb := _make_sandbox(db, "t2", true)
	var sess := sb["session"] as IsleSessionScript
	var tm := sb["tile_map"] as IsleTileMapScript
	var homes := sb["homes"] as IsleHomesStoreScript
	var residents := sb["residents"] as IsleResidentsStoreScript
	var vh := homes.get_home("home_000001")
	var hero_h := homes.get_hero_home()

	var ugc := IsleUgcRegistryScript.new()
	ugc.setup(db, null, null, "t2", true)
	var allow_copy_iid := _register_test_tabletop_box(ugc, "box_sale_copy", "allow_copy")
	var allow_remix_iid := _register_test_tabletop_box(ugc, "box_sale_remix", "allow_remix")

	# --- 2A: Consumable mode with procedural dish (pc1|...) + fruit + price memory + manager vs seller payout ---
	var dna := IsleProceduralCookingScript.encode_dna("bake", "cream", 0, {"crop_wheat": 2, "fruit_apple": 2}, db)
	_assert(dna.begins_with("pc1|"), "procedural dish DNA encoded", dna)
	var def_suggest := IslePlayerCommerceScript.suggest_price("dish_custom", {}, db, tm, dna)
	_assert(def_suggest >= 120, "procedural dish default suggest_price >= 120 G", def_suggest)

	(vh.rooms["main"] as Dictionary)["items"] = [
		{"uid": "d_proc", "id": "dish_custom", "x2": 0, "z2": 0, "rot": 0, "variant": dna, "meta": {"dish_name": "苹果金麦派"}},
		{"uid": "f_apple", "id": "fruit_apple", "x2": 2, "z2": 0, "rot": 0, "variant": "", "meta": {}},
	]
	# Venue manager = res_000001 -> revenue goes to res_000001 even though clover listed it!
	homes.set_home_venue("home_000001", {"sign_mount": "wall", "sign_design_id": "", "manager_cid": "res_000001"})
	var l_proc := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "d_proc", 750, "clover", false)
	_assert(bool(l_proc["ok"]) and String((l_proc["sale"] as Dictionary)["mode"]) == "consumable", "procedural dish listed as consumable at 750 G", l_proc)
	_assert(IslePlayerCommerceScript.suggest_price("dish_custom", {}, db, tm, dna) == 750, "same procedural dish SKU remembers 750 G via last_prices")

	var buy_proc := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "d_proc",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "tourist", "tourist_id": "vis_1", "tourist_budget": 1000,
	})
	_assert(bool(buy_proc["ok"]) and String(buy_proc["payee_cid"]) == "res_000001" and bool(buy_proc["is_edible"]), "tourist bought procedural dish; revenue credited to venue manager res_000001", buy_proc)
	_assert(residents.get_wallet("res_000001").pocket_bells == 750, "res_000001 wallet received exactly 750 G", residents.get_wallet("res_000001").pocket_bells)
	_assert(int(buy_proc["tourist_budget_remaining"]) == 250, "tourist budget remaining == 250 G", buy_proc["tourist_budget_remaining"])
	_assert(vh.find_room_item("main", "d_proc").is_empty(), "consumable procedural dish physically removed after purchase")

	# Clear venue manager -> fallback to seller_cid ("clover"), plus resident buyer self-purchase block & pocket-full block!
	homes.clear_resident_as_venue_manager("res_000001")
	var l_apple := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "f_apple", 180, "clover", false)
	_assert(bool(l_apple["ok"]), "fruit_apple listed at 180 G by clover")
	residents.get_wallet("clover").credit_bells(500, false)
	var self_buy := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "f_apple",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "resident", "buyer_cid": "clover",
	})
	_assert(not bool(self_buy["ok"]) and String(self_buy["reason"]) == "cannot_buy_own_listing", "resident blocked from buying own listing", self_buy)

	# Resident starter_uchi buys fruit_apple: first with FULL pockets (must reject & keep Bells intact!)
	var uchi_pk := residents.get_pockets("starter_uchi")
	var uchi_wl := residents.get_wallet("starter_uchi")
	uchi_wl.credit_bells(500, false)
	for si in range(uchi_pk.capacity):
		uchi_pk.edit_slots()[si] = {"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {}}
	var full_buy := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "f_apple",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "resident", "buyer_cid": "starter_uchi",
	})
	_assert(not bool(full_buy["ok"]) and String(full_buy["reason"]) == "pocket_full", "resident purchase rejected atomically when pockets full", full_buy)
	_assert(uchi_wl.pocket_bells == 500 and not vh.find_room_item("main", "f_apple").is_empty(), "pocket_full rejection left buyer Bells and displayed fruit untouched")

	# Free 1 pocket slot -> resident purchase succeeds, sale meta stripped cleanly
	uchi_pk.edit_slots()[0] = {}
	var res_buy := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "f_apple",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "resident", "buyer_cid": "starter_uchi",
	})
	_assert(bool(res_buy["ok"]) and String(res_buy["payee_cid"]) == "clover" and String(res_buy["delivered_to"]) == "pockets", "resident starter_uchi bought fruit_apple; paid seller clover", res_buy)
	_assert(uchi_wl.pocket_bells == 320 and residents.get_wallet("clover").pocket_bells == 680, "exact Bells transfer 500->320 and 500->680")
	var bought_slot := uchi_pk.get_slot(0)
	_assert(String(bought_slot.get("id", "")) == "fruit_apple" and not (bought_slot.get("meta", {}) as Dictionary).has("sale"), "delivered pocket item stripped of sale meta", bought_slot)

	# --- 2B: Sample mode + shared storage conservation (2 normal + 1 locked + 1 0G harbor_gift) ---
	hero_h.edit_storage().clear()
	hero_h.edit_storage().append({"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	hero_h.edit_storage().append({"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {"locked": true}})
	hero_h.edit_storage().append({"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {"harbor_gift": true, "sell_price_override": 0}})
	vh.edit_storage().clear()
	vh.edit_storage().append({"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "res_000001"}})
	# Also add a clothing item sample (tee_stripe) to test resident closet delivery!
	hero_h.edit_storage().append({"id": "coat_check", "qty": 1, "durability": 0, "variant": "0", "meta": {}})

	(vh.rooms["main"] as Dictionary)["items"] = [
		{"uid": "samp_chair", "id": "furn_wooden_chair", "x2": -2, "z2": 0, "rot": 0, "variant": "", "meta": {}},
		{"uid": "samp_coat", "id": "coat_check", "x2": 2, "z2": 0, "rot": 0, "variant": "0", "meta": {}},
	]
	var l_chair := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "samp_chair", 1200, "clover", false)
	_assert(bool(l_chair["ok"]) and String((l_chair["sale"] as Dictionary)["mode"]) == "sample", "furn_wooden_chair inferred as sample mode at 1,200 G", l_chair)
	var l_coat := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "samp_coat", 600, "clover", false)
	_assert(bool(l_coat["ok"]) and String((l_coat["sale"] as Dictionary)["mode"]) == "sample", "coat_check inferred as sample mode at 600 G", l_coat)

	var cat0 := IslePlayerCommerceScript.collect_venue_listings("home_000001", homes, tm, db)
	var chair_ent0 := _find_listing_by_uid(cat0["listings"] as Array, "samp_chair")
	_assert(int(chair_ent0.get("available_qty", -1)) == 2 and not bool(chair_ent0.get("sold_out", true)), "sample chair counts strictly 2 unlocked non-gift shared units", chair_ent0)

	# Buy sample chair twice -> succeeds both times, sample stays put
	for buy_i in range(2):
		var br := IslePlayerCommerceScript.purchase_listing({
			"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "samp_chair",
			"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
			"buyer_kind": "tourist", "tourist_id": "t_s_%d" % buy_i, "tourist_budget": 2000,
		})
		_assert(bool(br["ok"]) and int(br["price"]) == 1200, "sample chair purchase #%d succeeded" % (buy_i + 1), br)

	_assert(not vh.find_room_item("main", "samp_chair").is_empty(), "sample chair physical display remains untouched after 2 sales")
	var cat_so := IslePlayerCommerceScript.collect_venue_listings("home_000001", homes, tm, db)
	var chair_ent_so := _find_listing_by_uid(cat_so["listings"] as Array, "samp_chair")
	_assert(int(chair_ent_so.get("available_qty", -1)) == 0 and bool(chair_ent_so.get("sold_out", false)), "sample chair now shows sold_out == true", chair_ent_so)

	# 3rd purchase must fail with sold_out; locked + 0G gift chairs remain untouched!
	var br3 := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "samp_chair",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "tourist", "tourist_id": "t_s_3", "tourist_budget": 2000,
	})
	_assert(not bool(br3["ok"]) and String(br3["reason"]) == "sold_out", "3rd sample chair purchase rejected as sold_out", br3)
	var locked_left := 0
	var gift_left := 0
	for st in hero_h.storage_items:
		if String(st.get("id", "")) == "furn_wooden_chair":
			var m := st.get("meta", {}) as Dictionary
			if bool(m.get("locked", false)): locked_left += 1
			if bool(m.get("harbor_gift", false)): gift_left += 1
	_assert(locked_left == 1 and gift_left == 1, "locked chair and 0G harbor_gift chair remained 100%% untouched in storage", {"locked": locked_left, "gift": gift_left})

	# Restock 1 normal chair into shared storage -> immediately available again!
	hero_h.edit_storage().append({"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {}})
	var cat_rest := IslePlayerCommerceScript.collect_venue_listings("home_000001", homes, tm, db)
	var chair_ent_rest := _find_listing_by_uid(cat_rest["listings"] as Array, "samp_chair")
	_assert(int(chair_ent_rest.get("available_qty", -1)) == 1 and not bool(chair_ent_rest.get("sold_out", true)), "depositing 1 chair into shared storage restores sample availability immediately")

	# Clothing purchase delivers straight into resident buyer's IsleCloset (even when pockets are full!)
	uchi_wl.credit_bells(1000, false)
	uchi_pk.edit_slots()[0] = {"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {}}
	var buy_coat := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "samp_coat",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "resident", "buyer_cid": "starter_uchi",
	})
	_assert(bool(buy_coat["ok"]) and String(buy_coat["delivered_to"]) == "closet" and residents.get_closet("starter_uchi").owns("coat_check", 0), "clothing sample purchase delivered directly into buyer IsleCloset", buy_coat)

	# --- 2C: P0-01 Mode Tightening & 0 G Poison-Pill Replica Anti-Arbitrage ---
	(vh.rooms["main"] as Dictionary)["items"] = [
		{"uid": "sign_des", "id": "furn_wood_signpost", "x2": -6, "z2": 0, "rot": 0, "variant": "", "meta": {"design_id": "des_preset_0"}},
		{"uid": "easel_1", "id": "furn_artist_easel_canvas", "x2": -4, "z2": 0, "rot": 0, "variant": "", "meta": {"design_id": "des_preset_0"}},
		{"uid": "tt_copy", "id": allow_copy_iid, "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {"tabletop_box_id": "box_sale_copy", "sell_price_override": 0}},
		{"uid": "tt_remix", "id": allow_remix_iid, "x2": 2, "z2": 0, "rot": 0, "variant": "", "meta": {"tabletop_box_id": "box_sale_remix", "sell_price_override": 0}},
	]
	# P0-01: Regular furniture carrying design_id MUST default to "sample" (never "replica")!
	_assert(
		IslePlayerCommerceScript.infer_sale_mode("furn_wood_signpost", {"design_id": "des_preset_0"}, db) == "sample",
		"P0-01: furn_wood_signpost with design_id infers default mode == 'sample'"
	)
	_assert(
		IslePlayerCommerceScript.infer_sale_mode("furn_artist_easel_canvas", {"design_id": "des_preset_0"}, db) == "sample",
		"P0-01: furn_artist_easel_canvas with design_id infers default mode == 'sample'"
	)
	var l_sign_def := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "sign_des", 300, "clover", false)
	_assert(bool(l_sign_def["ok"]) and String((l_sign_def["sale"] as Dictionary)["mode"]) == "sample", "P0-01: listing design signpost without explicit mode defaults to sample", l_sign_def)
	_assert(IslePlayerCommerceScript.suggest_price(allow_copy_iid, {"tabletop_box_id": "box_sale_copy"}, db, tm) == 300, "replica tabletop box suggests default 300 G")

	# Explicit replica listings for design signpost, design easel, and allow_copy / allow_remix tabletop boxes
	var l_sign_rep := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "sign_des", 300, "clover", false, "replica")
	var l_easel := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "easel_1", 300, "clover", false, "replica")
	var l_ttc := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "tt_copy", 450, "clover", false, "", {"ugc_registry": ugc})
	var l_ttr := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "tt_remix", 520, "clover", false, "", {"ugc_registry": ugc})
	_assert(bool(l_sign_rep["ok"]) and String((l_sign_rep["sale"] as Dictionary)["mode"]) == "replica", "explicit design signpost listed in replica mode")
	_assert(bool(l_easel["ok"]) and String((l_easel["sale"] as Dictionary)["mode"]) == "replica", "explicit design easel listed in replica mode")
	_assert(bool(l_ttc["ok"]) and String((l_ttc["sale"] as Dictionary)["mode"]) == "replica", "allow_copy tabletop box listed in replica mode")
	_assert(bool(l_ttr["ok"]) and String((l_ttr["sale"] as Dictionary)["mode"]) == "replica", "allow_remix tabletop box listed in replica mode")

	uchi_pk.edit_slots()[0] = {}
	uchi_pk.edit_slots()[1] = {}
	uchi_pk.edit_slots()[2] = {}
	uchi_wl.credit_bells(3000, false)

	var total_island_bells_before := 0
	for rcid_b in residents.list_resident_ids():
		var rw_b := residents.get_wallet(rcid_b)
		total_island_bells_before += rw_b.pocket_bells + rw_b.abd_bells

	var buy_easel := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "easel_1",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "resident", "buyer_cid": "starter_uchi",
	})
	var buy_ttc := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "tt_copy",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db, "ugc_registry": ugc,
		"buyer_kind": "resident", "buyer_cid": "starter_uchi",
	})
	var buy_sign_rep := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "sign_des",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "resident", "buyer_cid": "starter_uchi",
	})
	_assert(bool(buy_easel["ok"]) and not vh.find_room_item("main", "easel_1").is_empty(), "replica design easel sold while master stays in venue", buy_easel)
	var easel_slot := uchi_pk.get_slot(0)
	var easel_meta := easel_slot.get("meta", {}) as Dictionary
	_assert(String(easel_meta.get("design_id", "")) == "des_preset_0" and bool(easel_meta.get("harbor_gift", false)) and bool(easel_meta.get("commerce_replica", false)), "P0-01: delivered design easel replica stamps harbor_gift & commerce_replica", easel_slot)
	_assert(bool(buy_ttc["ok"]) and not vh.find_room_item("main", "tt_copy").is_empty(), "replica allow_copy tabletop box sold while master stays in venue", buy_ttc)
	var ttc_slot := uchi_pk.get_slot(1)
	var ttc_meta := ttc_slot.get("meta", {}) as Dictionary
	_assert(String(ttc_meta.get("tabletop_box_id", "")) == "box_sale_copy" and bool(ttc_meta.get("harbor_gift", false)) and bool(ttc_meta.get("commerce_replica", false)), "P0-01: delivered tabletop box replica stamps harbor_gift & commerce_replica", ttc_slot)
	_assert(bool(buy_sign_rep["ok"]) and not vh.find_room_item("main", "sign_des").is_empty(), "P0-01: replica signpost sold while master stays in venue", buy_sign_rep)
	var sign_slot := uchi_pk.get_slot(2)
	var sign_meta := sign_slot.get("meta", {}) as Dictionary
	_assert(bool(sign_meta.get("harbor_gift", false)) and bool(sign_meta.get("commerce_replica", false)), "P0-01: delivered signpost replica carries 0G harbor_gift + commerce_replica poison-pill", sign_slot)

	# Verify 0 G sell valuation at Shop & Partner Cabin + re-listing rejection + strict Bells conservation!
	var shop_quote_sign := IsleShopScript.quote_single_unit_sell(sign_slot, db, "fruit_apple")
	var shop_quote_easel := IsleShopScript.quote_single_unit_sell(easel_slot, db, "fruit_apple")
	var shop_quote_ttc := IsleShopScript.quote_single_unit_sell(ttc_slot, db, "fruit_apple")
	_assert(shop_quote_sign == 0 and shop_quote_easel == 0 and shop_quote_ttc == 0, "P0-01: all replica deliveries appraise at strictly 0 G in IsleShop", [shop_quote_sign, shop_quote_easel, shop_quote_ttc])
	var shop := IsleShopScript.new()
	var shop_sell_r := shop.sell_slots([2], uchi_pk, uchi_wl, db, "fruit_apple")
	_assert(not bool(shop_sell_r.get("ok", true)) or int(shop_sell_r.get("earned", 0)) == 0, "P0-01: IsleShop refuses or pays 0 G for replica signpost", shop_sell_r)
	var mock_cabin_k := Node.new()
	mock_cabin_k.set_script(GDScript.new())
	# Directly test IsleCabin.sell() against a lightweight host exposing db/onboarding!
	var cabin_host := _make_cabin_sell_host(db)
	var cabin_sell_sign := IsleCabinScript.sell(cabin_host, 2, sign_slot, false, false, 1, "starter_uchi", uchi_pk, uchi_wl)
	var cabin_sell_ttc := IsleCabinScript.sell(cabin_host, 1, ttc_slot, false, false, 1, "starter_uchi", uchi_pk, uchi_wl)
	cabin_host.free()
	mock_cabin_k.free()
	_assert(not bool(cabin_sell_sign.get("ok", true)) and String(cabin_sell_sign.get("reason", "")) == "cannot_sell", "P0-01: Partner Cabin sell_pocket rejects replica signpost (0 G)", cabin_sell_sign)
	_assert(not bool(cabin_sell_ttc.get("ok", true)) and String(cabin_sell_ttc.get("reason", "")) == "cannot_sell", "P0-01: Partner Cabin sell_pocket rejects replica tabletop box (0 G)", cabin_sell_ttc)
	var relist_chk := IslePlayerCommerceScript.can_item_be_listed("furn_wood_signpost", sign_meta, db)
	_assert(not bool(relist_chk["ok"]) and String(relist_chk["reason"]) == "harbor_gift_unsellable", "P0-01: bought replica cannot be re-listed for resale arbitrage", relist_chk)

	var total_island_bells_after := 0
	for rcid_a in residents.list_resident_ids():
		var rw_a := residents.get_wallet(rcid_a)
		total_island_bells_after += rw_a.pocket_bells + rw_a.abd_bells
	_assert(total_island_bells_after == total_island_bells_before, "P0-01: island-wide resident Bells strictly conserved (0 G minted)", {"before": total_island_bells_before, "after": total_island_bells_after})


func _test_3_sold_out_pins_and_manager_restock(db: IsleContentDBScript) -> void:
	print("[3/5] Sold-out pinned slots, venue semantics retention & manager restock + free-slot curation")
	var sb := _make_sandbox(db, "t3", true)
	var sess := sb["session"] as IsleSessionScript
	var tm := sb["tile_map"] as IsleTileMapScript
	var homes := sb["homes"] as IsleHomesStoreScript
	var residents := sb["residents"] as IsleResidentsStoreScript
	var vh := homes.get_home("home_000001")
	var hero_h := homes.get_hero_home()
	homes.set_home_venue("home_000001", {"sign_mount": "stand", "sign_design_id": "des_preset_0", "manager_cid": "res_000001"})

	var proc_dna := IsleProceduralCookingScript.encode_dna("stew", "terra", 1, {"crop_tomato": 2, "crop_carrot": 2}, db)
	(vh.rooms["main"] as Dictionary)["items"] = [
		{"uid": "tbl_main", "id": "furn_dining_table", "x2": -2, "z2": -2, "rot": 0, "variant": "", "meta": {}},
		{"uid": "dish_pin_1", "id": "dish_fruit_tart", "x2": -2, "z2": -2, "rot": 90, "variant": "", "meta": {}},
		{"uid": "dish_pin_2", "id": "dish_custom", "x2": 0, "z2": -2, "rot": 0, "variant": proc_dna, "meta": {"dish_name": "番茄浓汤"}},
		{"uid": "tbl_free", "id": "furn_wooden_table", "x2": 4, "z2": -2, "rot": 0, "variant": "", "meta": {}},
	]
	var l1 := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "dish_pin_1", 680, "clover", true)
	var l2 := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "dish_pin_2", 880, "clover", true)
	_assert(bool(l1["ok"]) and bool(l2["ok"]), "listed two pinned dishes at 680 G and 880 G")

	# Verify IsleVenueSemantics recognizes meta["sale"] as "commerce"
	var sem_before := IsleVenueSemanticsScript.inspect_home(vh, db, residents, "home_000001", tm)
	_assert((sem_before["capabilities"] as Array).has("commerce"), "IsleVenueSemantics detects meta['sale'] commerce capability", sem_before["capabilities"])

	# Tourists buy BOTH dishes -> shelves empty, sold_out_pins preserve both slots!
	var b1 := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "dish_pin_1",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "tourist", "tourist_id": "t_p1", "tourist_budget": 1000,
	})
	var b2 := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "dish_pin_2",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "tourist", "tourist_id": "t_p2", "tourist_budget": 1000,
	})
	_assert(bool(b1["ok"]) and not String(b1["pin_created"]).is_empty(), "pinned dish_fruit_tart sold & created sold_out_pin", b1)
	_assert(bool(b2["ok"]) and not String(b2["pin_created"]).is_empty(), "pinned custom dish sold & created sold_out_pin", b2)
	_assert(IslePlayerCommerceScript.get_sold_out_pins(tm, "indoor", "home_000001").size() == 2, "exactly 2 indoor sold_out_pins recorded")

	# Even with ZERO active items on tables, IsleVenueSemantics with tile_map STILL detects "commerce"!
	var sem_empty := IsleVenueSemanticsScript.inspect_home(vh, db, residents, "home_000001", tm)
	_assert((sem_empty["capabilities"] as Array).has("commerce"), "IsleVenueSemantics retains 'commerce' when only sold_out_pins remain", sem_empty["capabilities"])

	# Stock shared fridge with: 1 locked tart, 1 0G gift tart, 1 unlocked tart, 1 unlocked matching custom dish,
	# PLUS 3 surplus dish_apple_jam for free-slot curation!
	hero_h.fridge_items.clear()
	hero_h.fridge_items.append({"id": "dish_fruit_tart", "qty": 1, "durability": 0, "variant": "", "meta": {"locked": true}})
	hero_h.fridge_items.append({"id": "dish_fruit_tart", "qty": 1, "durability": 0, "variant": "", "meta": {"harbor_gift": true, "sell_price_override": 0}})
	hero_h.fridge_items.append({"id": "dish_fruit_tart", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	hero_h.fridge_items.append({"id": "dish_custom", "qty": 1, "durability": 0, "variant": proc_dna, "meta": {"dish_name": "番茄浓汤"}})
	hero_h.fridge_items.append({"id": "dish_apple_jam", "qty": 3, "durability": 0, "variant": "", "meta": {"deposited_by": "res_000001"}})

	var rs := IslePlayerCommerceScript.restock_venue_or_stall_by_manager({
		"session": sess, "scope": "indoor", "home_id": "home_000001",
		"manager_cid": "res_000001", "homes_store": homes, "tile_map": tm,
		"residents_store": residents, "db": db, "allow_free_slots": true, "max_restock": 4,
	})
	_assert(bool(rs["ok"]), "manager restock_venue_or_stall_by_manager succeeded", rs)
	_assert((rs["restocked_pins"] as Array).size() == 2, "restocked both pinned slots from shared fridge", rs)
	_assert((rs["curated_free_slots"] as Array).size() >= 1, "curated free table slot from surplus dish_apple_jam", rs)
	_assert(IslePlayerCommerceScript.get_sold_out_pins(tm, "indoor", "home_000001").is_empty(), "all fulfilled sold_out_pins removed cleanly")

	# Verify exact coordinates, original prices (680 & 880), pinned=true, and locked/gift fridge items intact!
	var found_tart := {}
	var found_custom := {}
	var found_curated := {}
	for it in ((vh.rooms["main"] as Dictionary)["items"] as Array):
		var itd := it as Dictionary
		if String(itd.get("id", "")) == "dish_fruit_tart": found_tart = itd
		elif String(itd.get("id", "")) == "dish_custom": found_custom = itd
		elif String(itd.get("id", "")) == "dish_apple_jam": found_curated = itd
	var tart_sale: Dictionary = (found_tart.get("meta", {}) as Dictionary).get("sale", {}) as Dictionary
	var cust_sale: Dictionary = (found_custom.get("meta", {}) as Dictionary).get("sale", {}) as Dictionary
	var cur_sale: Dictionary = (found_curated.get("meta", {}) as Dictionary).get("sale", {}) as Dictionary
	_assert(int(found_tart.get("x2", -99)) == -2 and int(found_tart.get("z2", -99)) == -2 and int(found_tart.get("rot", -1)) == 90, "restocked tart returned to exact original (-2,-2,rot=90)", found_tart)
	_assert(int(tart_sale.get("price", 0)) == 680 and bool(tart_sale.get("pinned", false)), "restocked tart preserved player price 680 G & pinned=true", tart_sale)
	_assert(int(found_custom.get("x2", -99)) == 0 and int(found_custom.get("z2", -99)) == -2 and String(found_custom.get("variant", "")) == proc_dna, "restocked custom dish preserved exact DNA & coordinates", found_custom)
	_assert(int(cust_sale.get("price", 0)) == 880 and bool(cust_sale.get("pinned", false)), "restocked custom dish preserved player price 880 G & pinned=true", cust_sale)
	_assert(not found_curated.is_empty() and not bool(cur_sale.get("pinned", true)), "curated free-slot item has pinned=false", found_curated)

	var fridge_locked := 0
	var fridge_gift := 0
	for ft in hero_h.fridge_items:
		if String(ft.get("id", "")) == "dish_fruit_tart":
			var fm := ft.get("meta", {}) as Dictionary
			if bool(fm.get("locked", false)): fridge_locked += 1
			if bool(fm.get("harbor_gift", false)): fridge_gift += 1
	_assert(fridge_locked == 1 and fridge_gift == 1, "locked & 0G harbor_gift dishes in fridge were NEVER touched by restock", {"locked": fridge_locked, "gift": fridge_gift})


func _test_4_outdoor_stalls_and_signboard_linking(db: IsleContentDBScript) -> void:
	print("[4/5] Outdoor stalls, signboard linking (<= 6m), absent manager payout & outdoor pin restock")
	var sb := _make_sandbox(db, "t4", true)
	var sess := sb["session"] as IsleSessionScript
	var tm := sb["tile_map"] as IsleTileMapScript
	var homes := sb["homes"] as IsleHomesStoreScript
	var residents := sb["residents"] as IsleResidentsStoreScript

	# Place stall signboard at (30, 30) w=2,h=1; adjacent table at (32, 30) (dist=3.0m <= 6.0m); far table at (40, 30) (dist=19.0m > 6.0m)
	tm.add_placement({"id": "stall_sign_1", "kind": "furniture", "item_id": "furn_open_market_stall", "cx": 30, "cz": 30, "w": 2, "h": 1, "rot": 0, "blocking": true, "meta": {}})
	tm.add_placement({"id": "near_tbl", "kind": "furniture", "item_id": "furn_wooden_table", "cx": 32, "cz": 30, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": {}})
	tm.add_placement({"id": "near_fruit", "kind": "furniture", "item_id": "fruit_apple", "cx": 32, "cz": 30, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "near_tbl", "surface_slot": 0, "local_offset": [0.0, 1.0, 0.0]}})
	tm.add_placement({"id": "far_tbl", "kind": "furniture", "item_id": "furn_wooden_table", "cx": 40, "cz": 30, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": {}})
	tm.add_placement({"id": "far_fruit", "kind": "furniture", "item_id": "fruit_apple", "cx": 40, "cz": 30, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "far_tbl", "surface_slot": 0, "local_offset": [0.0, 1.0, 0.0]}})

	var cfg := IslePlayerCommerceScript.configure_outdoor_stall(sess, tm, "stall_sign_1", "海风果摊", "res_000001", "des_preset_2", residents)
	_assert(bool(cfg["ok"]), "configured outdoor stall signboard with manager res_000001", cfg)

	# Reject bad stall names
	var bad_cfg := IslePlayerCommerceScript.configure_outdoor_stall(sess, tm, "stall_sign_1", "超过十六个字的超长户外摊位招牌名称哈哈", "res_000001", "", residents)
	_assert(not bool(bad_cfg["ok"]) and String(bad_cfg["reason"]) == "invalid_stall_name", "oversized stall name (>16 chars) rejected", bad_cfg)

	var link_near := IslePlayerCommerceScript.resolve_outdoor_stall_for_placement(tm, "near_fruit")
	var link_far := IslePlayerCommerceScript.resolve_outdoor_stall_for_placement(tm, "far_fruit")
	_assert(String(link_near.get("stall_pid", "")) == "stall_sign_1" and String(link_near.get("manager_cid", "")) == "res_000001", "adjacent table fruit linked to stall_sign_1 (manager res_000001)", link_near)
	_assert(link_far.is_empty(), "far table fruit (>6m) not linked to stall_sign_1", link_far)

	var lo_near := IslePlayerCommerceScript.list_outdoor_item(sess, tm, db, "near_fruit", 240, "clover", true)
	var lo_far := IslePlayerCommerceScript.list_outdoor_item(sess, tm, db, "far_fruit", 240, "clover", false)
	_assert(bool(lo_near["ok"]) and bool(lo_far["ok"]), "listed both near_fruit (pinned) and far_fruit outdoors")

	# Tourist buys near_fruit while manager res_000001 is absent elsewhere on island -> pays res_000001!
	var b_near := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "outdoor", "pid": "near_fruit",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "tourist", "tourist_id": "t_out_1", "tourist_budget": 500,
	})
	_assert(bool(b_near["ok"]) and String(b_near["payee_cid"]) == "res_000001" and residents.get_wallet("res_000001").pocket_bells == 240, "outdoor stall sale paid absent manager res_000001 (240 G)", b_near)
	_assert(not tm.placements.has("near_fruit") and IslePlayerCommerceScript.get_sold_out_pins(tm, "outdoor").size() == 1, "outdoor pinned fruit removed and outdoor sold_out_pin recorded")

	# Tourist buys far_fruit (no stall linked) -> pays seller clover!
	var b_far := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "outdoor", "pid": "far_fruit",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "tourist", "tourist_id": "t_out_2", "tourist_budget": 500,
	})
	_assert(bool(b_far["ok"]) and String(b_far["payee_cid"]) == "clover" and residents.get_wallet("clover").pocket_bells == 240, "unlinked outdoor item paid seller clover (240 G)", b_far)

	# Restock outdoor pinned fruit from shared fridge back onto near_tbl!
	homes.get_hero_home().fridge_items.append({"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": {}})
	var rs_out := IslePlayerCommerceScript.restock_venue_or_stall_by_manager({
		"session": sess, "scope": "outdoor", "stall_pid": "stall_sign_1",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db, "allow_free_slots": false,
	})
	_assert(bool(rs_out["ok"]) and (rs_out["restocked_pins"] as Array).size() == 1, "outdoor pinned slot restocked cleanly onto near_tbl", rs_out)
	var out_cat := IslePlayerCommerceScript.collect_outdoor_listings(tm, homes, db)
	_assert((out_cat["listings"] as Array).size() == 1 and int((out_cat["listings"][0] as Dictionary)["price"]) == 240 and bool((out_cat["listings"][0] as Dictionary)["pinned"]), "restocked outdoor fruit preserved 240 G & pinned=true", out_cat)

	# --- P1-01: Missing signboard hard rejection + standalone pin zero free-slot spread ---
	tm.add_placement({"id": "far_empty_tbl", "kind": "furniture", "item_id": "furn_wooden_table", "cx": 42, "cz": 30, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": {}})
	homes.get_hero_home().fridge_items.append({"id": "fruit_apple", "qty": 6, "durability": 0, "variant": "", "meta": {}})
	var placements_before_rm := tm.placements.size()
	tm.remove_placement("stall_sign_1")
	_assert(IslePlayerCommerceScript._find_outdoor_display_hosts(tm, "", db).is_empty(), "P1-01: _find_outdoor_display_hosts returns [] when stall_pid is empty")
	_assert(IslePlayerCommerceScript._find_outdoor_display_hosts(tm, "stall_sign_1", db).is_empty(), "P1-01: _find_outdoor_display_hosts returns [] when stall_pid missing")
	var fridge_apples_before := 0
	for ft_b in homes.get_hero_home().fridge_items:
		if String(ft_b.get("id", "")) == "fruit_apple":
			fridge_apples_before += int(ft_b.get("qty", 0))
	var rs_missing := IslePlayerCommerceScript.restock_venue_or_stall_by_manager({
		"session": sess, "scope": "outdoor", "stall_pid": "stall_sign_1", "manager_cid": "res_000001",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db, "allow_free_slots": true,
	})
	var fridge_apples_after := 0
	for ft_a in homes.get_hero_home().fridge_items:
		if String(ft_a.get("id", "")) == "fruit_apple":
			fridge_apples_after += int(ft_a.get("qty", 0))
	_assert(
		not bool(rs_missing["ok"]) and String(rs_missing.get("reason", "")) == "stall_signboard_missing"
		and tm.placements.size() == placements_before_rm - 1
		and fridge_apples_after == fridge_apples_before,
		"P1-01: removed signboard rejects with stall_signboard_missing (0 stock deducted, 0 tables touched)",
		{"res": rs_missing, "placements": tm.placements.size(), "apples": [fridge_apples_before, fridge_apples_after]}
	)

	# Standalone pin recovery (stall_pid == ""): restores ONLY its exact pin, NEVER curates onto far_empty_tbl!
	tm.add_placement({"id": "far_pin_fruit", "kind": "furniture", "item_id": "fruit_apple", "cx": 40, "cz": 30, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "far_tbl", "surface_slot": 0, "local_offset": [0.0, 1.0, 0.0]}})
	var lo_far_pin := IslePlayerCommerceScript.list_outdoor_item(sess, tm, db, "far_pin_fruit", 210, "clover", true)
	_assert(bool(lo_far_pin["ok"]), "P1-01: listed standalone pinned fruit on far_tbl")
	var buy_far_pin := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "outdoor", "pid": "far_pin_fruit",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "tourist", "tourist_id": "t_out_3", "tourist_budget": 500,
	})
	_assert(bool(buy_far_pin["ok"]) and IslePlayerCommerceScript.get_sold_out_pins(tm, "outdoor").size() == 1, "P1-01: standalone pinned fruit sold & recorded 1 outdoor pin")
	var rs_standalone := IslePlayerCommerceScript.restock_venue_or_stall_by_manager({
		"session": sess, "scope": "outdoor", "stall_pid": "", "manager_cid": "clover",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db, "allow_free_slots": true,
	})
	var far_empty_children := tm.surface_children.get("far_empty_tbl", []) as Array
	var far_tbl_children := tm.surface_children.get("far_tbl", []) as Array
	_assert(
		bool(rs_standalone["ok"])
		and (rs_standalone["restocked_pins"] as Array).size() == 1
		and (rs_standalone["curated_free_slots"] as Array).is_empty()
		and far_tbl_children.size() == 1
		and far_empty_children.is_empty(),
		"P1-01: standalone outdoor pin restocks exact far_tbl spot only and NEVER spreads to neighboring far_empty_tbl",
		{"res": rs_standalone, "far_tbl_ch": far_tbl_children, "far_empty_ch": far_empty_children}
	)


func _test_5_rollback_fail_closed_and_snapshot_privacy(db: IsleContentDBScript) -> void:
	print("[5/5] Atomic rollback (wallet cap & disk failure), fail-closed corruption checks & snapshot privacy")
	# Use real persistent IsleSave + IsleSession so disk-failure rollback & reload fail-closed are tested end-to-end!
	var sb := _make_sandbox(db, "t5", false)
	var store := sb["store"] as IsleSaveScript
	var sess := sb["session"] as IsleSessionScript
	var tm := sb["tile_map"] as IsleTileMapScript
	var homes := sb["homes"] as IsleHomesStoreScript
	var residents := sb["residents"] as IsleResidentsStoreScript
	var vh := homes.get_home("home_000001")

	# 5A: Empty state omits landmarks["commerce_v1"] completely (0 diff!)
	_assert(not tm.landmarks.has(IslePlayerCommerceScript.LANDMARK_KEY), "fresh tile_map completely omits landmarks['commerce_v1']")

	# Prepare indoor item & commit baseline
	var setup_ok := sess.commit_op("player", "t5_setup", func() -> Dictionary:
		(vh.rooms["main"] as Dictionary)["items"] = [
			{"uid": "rb_dish", "id": "dish_fruit_tart", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
		]
		return {"ok": true}
	)
	_assert(bool(setup_ok["ok"]), "committed t5 indoor dish baseline")
	var l_rb := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "rb_dish", 500, "clover", true)
	_assert(bool(l_rb["ok"]), "listed rb_dish pinned at 500 G")

	# 5B: Payee wallet + ABD completely full -> purchase refused atomically!
	var cl_w := residents.get_wallet("clover")
	var uchi_w := residents.get_wallet("starter_uchi")
	sess.commit_op("player", "t5_fill_caps", func() -> Dictionary:
		cl_w.pocket_bells = IsleWalletScript.POCKET_BELLS_CAP
		cl_w.abd_bells = IsleWalletScript.ABD_CAP
		uchi_w.pocket_bells = 1000
		return {"ok": true}
	)
	var buy_cap := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "rb_dish",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "resident", "buyer_cid": "starter_uchi",
	})
	_assert(not bool(buy_cap["ok"]) and String(buy_cap["reason"]) == "payee_wallet_and_abd_full", "purchase rejected when payee wallet+ABD full", buy_cap)
	_assert(not vh.find_room_item("main", "rb_dish").is_empty() and uchi_w.pocket_bells == 1000 and IslePlayerCommerceScript.get_sold_out_pins(tm).is_empty(), "cap rejection preserved item, buyer Bells, and 0 pins")

	# 5C: Disk save failure during purchase -> 100% atomic rollback across homes, tile_map & residents!
	sess.commit_op("player", "t5_reset_cl_wallet", func() -> Dictionary:
		cl_w.pocket_bells = 100
		cl_w.abd_bells = 0
		return {"ok": true}
	)
	store._test_fail_before_rename = true
	var buy_disk_fail := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "rb_dish",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "resident", "buyer_cid": "starter_uchi",
	})
	store._test_fail_before_rename = false
	_assert(not bool(buy_disk_fail["ok"]), "disk write failure aborted purchase transaction", buy_disk_fail)
	_assert(not vh.find_room_item("main", "rb_dish").is_empty(), "disk failure rolled back indoor dish removal")
	_assert(cl_w.pocket_bells == 100 and uchi_w.pocket_bells == 1000, "disk failure rolled back both payee & buyer wallets", {"cl": cl_w.pocket_bells, "uchi": uchi_w.pocket_bells})
	_assert(residents.get_pockets("starter_uchi").count_item("dish_fruit_tart") == 0, "disk failure rolled back buyer pocket item delivery")
	_assert(IslePlayerCommerceScript.get_sold_out_pins(tm).is_empty(), "disk failure rolled back sold_out_pins creation")

	# 5D: Fail-Closed IsleTileMap.validate_state() tamper matrix
	var base_tm_state := tm.export_state()
	var tamper_cases: Array[Dictionary] = [
		{"name": "sale_neg_price", "kind": "sale", "val": {"price": -10, "seller_cid": "clover", "pinned": false, "mode": "consumable"}},
		{"name": "sale_zero_price", "kind": "sale", "val": {"price": 0, "seller_cid": "clover", "pinned": false, "mode": "consumable"}},
		{"name": "sale_over_max_price", "kind": "sale", "val": {"price": 100000, "seller_cid": "clover", "pinned": false, "mode": "consumable"}},
		{"name": "sale_float_price", "kind": "sale", "val": {"price": 12.5, "seller_cid": "clover", "pinned": false, "mode": "consumable"}},
		{"name": "sale_bool_price", "kind": "sale", "val": {"price": true, "seller_cid": "clover", "pinned": false, "mode": "consumable"}},
		{"name": "sale_unknown_key", "kind": "sale", "val": {"price": 100, "seller_cid": "clover", "pinned": false, "mode": "consumable", "evil": 1}},
		{"name": "sale_bad_mode", "kind": "sale", "val": {"price": 100, "seller_cid": "clover", "pinned": false, "mode": "dupe_hack"}},
		{"name": "sale_traversal_seller", "kind": "sale", "val": {"price": 100, "seller_cid": "../root", "pinned": false, "mode": "consumable"}},
		{"name": "sale_non_bool_pinned", "kind": "sale", "val": {"price": 100, "seller_cid": "clover", "pinned": 1, "mode": "consumable"}},
		{"name": "stall_ctrl_char_name", "kind": "stall", "val": {"name": "坏摊\n名", "manager_cid": "clover", "sign_design_id": ""}},
		{"name": "stall_overlong_name", "kind": "stall", "val": {"name": "一二三四五六七八九十十一十二十三十四", "manager_cid": "clover", "sign_design_id": ""}},
		{"name": "stall_unknown_key", "kind": "stall", "val": {"name": "果摊", "manager_cid": "", "sign_design_id": "", "extra": true}},
		{"name": "stall_bad_design_id", "kind": "stall", "val": {"name": "果摊", "manager_cid": "", "sign_design_id": "BAD/ID"}},
		{"name": "commerce_v1_non_dict", "kind": "landmark", "val": [1, 2, 3]},
		{"name": "commerce_v1_unknown_key", "kind": "landmark", "val": {"last_prices": {}, "hack": 1}},
		{"name": "commerce_v1_neg_last_price", "kind": "landmark", "val": {"last_prices": {"fruit_apple": -5}}},
		{"name": "commerce_v1_bad_pin_scope", "kind": "landmark", "val": {"sold_out_pins": [{"scope": "space", "item_id": "fruit_apple", "price": 100}]}},
		{"name": "commerce_v1_oob_pin_coord", "kind": "landmark", "val": {"sold_out_pins": [{"scope": "outdoor", "item_id": "fruit_apple", "price": 100, "cx": 999, "cz": 5}]}},
	]
	for tc in tamper_cases:
		var ttm := IsleTileMapScript.new()
		ttm.import_state(base_tm_state.duplicate(true))
		var tk := String(tc["kind"])
		if tk == "sale" or tk == "stall":
			ttm.placements["pf_tamper"] = {
				"id": "pf_tamper", "kind": "furniture", "item_id": "furn_open_market_stall",
				"cx": 25, "cz": 25, "w": 1, "h": 1, "rot": 0, "blocking": true,
				"meta": {tk: tc["val"]},
			}
		else:
			ttm.landmarks["commerce_v1"] = tc["val"]
		var errs := ttm.validate_state()
		_assert(not errs.is_empty(), "tamper '%s' rejected by IsleTileMap.validate_state()" % String(tc["name"]), errs)

	# Over-limit last_prices (>256) and sold_out_pins (>128) rejected
	var ttm_lp := IsleTileMapScript.new()
	ttm_lp.import_state(base_tm_state.duplicate(true))
	var big_lp: Dictionary = {}
	for i in range(257):
		big_lp["item_%d" % i] = 100
	ttm_lp.landmarks["commerce_v1"] = {"last_prices": big_lp}
	_assert(not ttm_lp.validate_state().is_empty(), "last_prices > 256 rejected by validate_state()")

	var ttm_pins := IsleTileMapScript.new()
	ttm_pins.import_state(base_tm_state.duplicate(true))
	var big_pins: Array = []
	for i in range(129):
		big_pins.append({"scope": "outdoor", "item_id": "fruit_apple", "price": 100, "cx": 20, "cz": 20})
	ttm_pins.landmarks["commerce_v1"] = {"sold_out_pins": big_pins}
	_assert(not ttm_pins.validate_state().is_empty(), "sold_out_pins > 128 rejected by validate_state()")

	# End-to-end fail-closed reopen: tampered commerce_v1 on disk forces IsleSession into read_only!
	var bad_world := sess.export_world_dict()
	var bad_tm: Dictionary = ((bad_world["modules"] as Dictionary)["tile_map"] as Dictionary).duplicate(true)
	(bad_tm["landmarks"] as Dictionary)["commerce_v1"] = {"last_prices": {"fruit_apple": -99}}
	(bad_world["modules"] as Dictionary)["tile_map"] = bad_tm
	var bad_save_r := store.save_slot_atomic("slot_bad_comm", bad_world, 1, 0)
	_assert(bool(bad_save_r.get("ok", false)), "wrote tampered commerce_v1 save fixture for reopen check")
	var sess_reopen := IsleSessionScript.new(store)
	var tm_ro := _make_base_tile_map()
	var homes_ro := IsleHomesStoreScript.new()
	homes_ro.setup(db)
	var res_ro := IsleResidentsStoreScript.new()
	res_ro.setup(db)
	sess_reopen.register_module("tile_map", tm_ro)
	sess_reopen.register_module("homes", homes_ro)
	sess_reopen.register_module("residents", res_ro)
	var open_bad := sess_reopen.open_or_create("slot_bad_comm", 20260501)
	_assert(not bool(open_bad.get("ok", true)) and sess_reopen.read_only, "reopening tampered commerce_v1 fails closed into read_only", open_bad)

	# 5E: IsleHomeSnapshot strips sale / stall / seller_cid / commerce_v1 completely!
	var canary_seller := "res_canary_99"
	var canary_stall := "哨兵摊位名"
	var raw_out_p := {
		"id": "pf_snap_1", "kind": "furniture", "item_id": "furn_open_market_stall",
		"cx": 30, "cz": 30, "w": 2, "h": 1, "rot": 0, "blocking": true,
		"meta": {
			"locked": true,
			"sale": {"price": 680, "seller_cid": canary_seller, "pinned": true, "mode": "sample"},
			"stall": {"name": canary_stall, "manager_cid": canary_seller, "sign_design_id": "des_preset_0"},
			"for_sale": true,
			"sale_price": 680,
		},
	}
	var pub_p := IsleHomeSnapshotScript.placement(raw_out_p)
	var pub_meta: Dictionary = pub_p.get("meta", {}) as Dictionary
	var meta_dump := JSON.stringify(pub_meta)
	var pub_dump := JSON.stringify(pub_p)
	for leak_key in ["sale", "stall", "for_sale", "sale_price", "seller_cid"]:
		_assert(not pub_meta.has(leak_key) and not meta_dump.contains(leak_key), "IsleHomeSnapshot.placement meta strips private commerce key '%s'" % leak_key, pub_meta)
	for leak_val in [canary_seller, canary_stall]:
		_assert(not pub_dump.contains(leak_val), "IsleHomeSnapshot.placement strips private commerce value '%s'" % leak_val, pub_p)
	_assert(bool(pub_meta.get("locked", false)), "IsleHomeSnapshot.placement preserves legitimate public meta keys")

	var pub_terrain := IsleHomeSnapshotScript._terrain(tm)
	var terr_dump := JSON.stringify(pub_terrain)
	_assert(not terr_dump.contains("commerce_v1") and not terr_dump.contains("last_prices") and not terr_dump.contains("sold_out_pins"), "IsleHomeSnapshot._terrain omits commerce_v1 completely", pub_terrain.get("landmarks", {}))

	# 5F: P1-01 No-op restock must NOT trigger an empty disk save / bump save_generation!
	var gen_before_noop := sess.save_generation
	var rev_before_noop := sess.world_revision
	var noop_r := IslePlayerCommerceScript.restock_venue_or_stall_by_manager({
		"session": sess, "scope": "outdoor", "stall_pid": "", "manager_cid": "clover",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db, "allow_free_slots": true,
	})
	_assert(
		bool(noop_r["ok"]) and bool(noop_r.get("noop", false)) and int(noop_r.get("total_placed", -1)) == 0
		and sess.save_generation == gen_before_noop and sess.world_revision == rev_before_noop,
		"P1-01: noop restock returns noop=true with 0 disk writes / 0 generation bump",
		{"res": noop_r, "gen": [gen_before_noop, sess.save_generation], "rev": [rev_before_noop, sess.world_revision]}
	)


func _total_bells(residents: IsleResidentsStoreScript) -> int:
	var total := 0
	for rcid in residents.list_resident_ids():
		var w := residents.get_wallet(rcid)
		total += w.pocket_bells + w.abd_bells
	return total


func _test_6_review_regressions(db: IsleContentDBScript) -> void:
	print("[6/6] Review regressions: malformed sale tags, pattern-identity samples, self-payee precheck, outdoor undo conflict")
	var sb := _make_sandbox(db, "t6", true)
	var sess := sb["session"] as IsleSessionScript
	var tm := sb["tile_map"] as IsleTileMapScript
	var homes := sb["homes"] as IsleHomesStoreScript
	var residents := sb["residents"] as IsleResidentsStoreScript
	var vh := homes.get_home("home_000001")
	var hero_h := homes.get_hero_home()

	# 6A: Indoor sale tags with empty / unknown mode (or bool price) fail closed in IsleHome.validate_state
	#     and purchase_listing ships nothing while charging nothing.
	var bad_sales: Array[Dictionary] = [
		{"price": 300, "seller_cid": "clover", "pinned": false, "mode": ""},
		{"price": 300, "seller_cid": "clover", "pinned": false, "mode": "gift"},
		{"price": true, "seller_cid": "clover", "pinned": false, "mode": "consumable"},
		{"price": 300.5, "seller_cid": "clover", "pinned": false, "mode": "consumable"},
		{"price": 300, "seller_cid": "clover", "pinned": false, "mode": "consumable", "bonus": 1},
	]
	residents.get_wallet("starter_uchi").credit_bells(2000, false)
	for bi in range(bad_sales.size()):
		var bad_sale := bad_sales[bi]
		(vh.rooms["main"] as Dictionary)["items"] = [
			{"uid": "bad_sale", "id": "fruit_apple", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {"sale": bad_sale.duplicate(true)}},
		]
		var v_errs := vh.validate_state()
		var has_sale_err := false
		for ve in v_errs:
			if String(ve).begins_with("invalid_room_item_sale:"):
				has_sale_err = true
		_assert(has_sale_err, "6A.%d IsleHome.validate_state rejects malformed indoor sale tag" % bi, {"sale": bad_sale, "errs": v_errs})
		var bells_before := _total_bells(residents)
		var uchi_apples_before := residents.get_pockets("starter_uchi").count_item("fruit_apple")
		var bad_buy := IslePlayerCommerceScript.purchase_listing({
			"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "bad_sale",
			"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
			"buyer_kind": "resident", "buyer_cid": "starter_uchi",
		})
		_assert(
			not bool(bad_buy.get("ok", true))
			and _total_bells(residents) == bells_before
			and residents.get_pockets("starter_uchi").count_item("fruit_apple") == uchi_apples_before
			and not vh.find_room_item("main", "bad_sale").is_empty(),
			"6A.%d purchase_listing refuses malformed tag with zero delivery and zero charge" % bi,
			bad_buy
		)
	var good_sale := {"price": 300, "seller_cid": "clover", "pinned": false, "mode": "consumable"}
	_assert(IslePlayerCommerceScript.validate_sale_meta(good_sale).is_empty(), "6A validate_sale_meta accepts a well-formed tag")

	# 6B: Pattern A sample never sells (or counts) pattern B stock.
	hero_h.edit_storage().clear()
	vh.edit_storage().clear()
	hero_h.edit_storage().append({"id": "furn_wood_signpost", "qty": 1, "durability": 0, "variant": "", "meta": {"design_id": "des_preset_1", "deposited_by": "clover"}})
	(vh.rooms["main"] as Dictionary)["items"] = [
		{"uid": "samp_sign_a", "id": "furn_wood_signpost", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {"design_id": "des_preset_0"}},
	]
	var l_sign_a := IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "samp_sign_a", 900, "clover", false, "sample")
	_assert(bool(l_sign_a.get("ok", false)), "6B pattern A signpost listed as sample", l_sign_a)
	var stock_a := IslePlayerCommerceScript.count_shared_sellable_stock(homes, "furn_wood_signpost", "", "", false, {"design_id": "des_preset_0"}, db)
	var stock_b := IslePlayerCommerceScript.count_shared_sellable_stock(homes, "furn_wood_signpost", "", "", false, {"design_id": "des_preset_1"}, db)
	_assert(stock_a == 0 and stock_b == 1, "6B strict sample identity: pattern A stock 0, pattern B stock 1", {"a": stock_a, "b": stock_b})
	var bells_b0 := _total_bells(residents)
	var buy_a := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "samp_sign_a",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "resident", "buyer_cid": "starter_uchi",
	})
	_assert(
		not bool(buy_a.get("ok", true)) and String(buy_a.get("reason", "")) == "sold_out"
		and hero_h.storage_items.size() == 1
		and String((hero_h.storage_items[0].get("meta", {}) as Dictionary).get("design_id", "")) == "des_preset_1"
		and _total_bells(residents) == bells_b0,
		"6B buying pattern A sample never deducts pattern B stock",
		{"res": buy_a, "storage": hero_h.storage_items}
	)
	hero_h.edit_storage().append({"id": "furn_wood_signpost", "qty": 1, "durability": 0, "variant": "", "meta": {"design_id": "des_preset_0", "deposited_by": "clover"}})
	var buy_a2 := IslePlayerCommerceScript.purchase_listing({
		"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": "samp_sign_a",
		"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
		"buyer_kind": "resident", "buyer_cid": "starter_uchi",
	})
	var left_ids: Array[String] = []
	for st in hero_h.storage_items:
		left_ids.append(String((st.get("meta", {}) as Dictionary).get("design_id", "")))
	_assert(bool(buy_a2.get("ok", false)) and left_ids == ["des_preset_1"], "6B pattern A sale consumed only pattern A stock", {"res": buy_a2, "left": left_ids})
	# Personal belongings never count as shared sample stock.
	hero_h.edit_storage().append({"id": "furn_wood_signpost", "qty": 1, "durability": 0, "variant": "", "meta": {"design_id": "des_preset_0", "owner_cid": "res_000001"}})
	var stock_personal := IslePlayerCommerceScript.count_shared_sellable_stock(homes, "furn_wood_signpost", "", "", false, {"design_id": "des_preset_0"}, db)
	_assert(stock_personal == 0, "6B personal belonging (owner_cid) excluded from sample stock", stock_personal)

	# 6C: forbid_self_payee rejects before any stock / wallet / placement change.
	hero_h.edit_storage().clear()
	hero_h.edit_storage().append({"id": "furn_wooden_chair", "qty": 2, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	homes.set_home_venue("home_000001", {"sign_mount": "wall", "sign_design_id": "", "manager_cid": "res_000001"})
	(vh.rooms["main"] as Dictionary)["items"] = [
		{"uid": "self_chair", "id": "furn_wooden_chair", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
		{"uid": "self_apple", "id": "fruit_apple", "x2": 2, "z2": 0, "rot": 0, "variant": "", "meta": {}},
	]
	_assert(bool(IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "self_chair", 800, "clover", false, "sample").get("ok", false)), "6C listed sample chair")
	_assert(bool(IslePlayerCommerceScript.list_indoor_item(sess, homes, tm, db, "home_000001", "main", "self_apple", 200, "clover", false).get("ok", false)), "6C listed consumable apple")
	residents.get_wallet("res_000001").credit_bells(3000, false)
	var storage_before := hero_h.storage_items.duplicate(true)
	var items_before := ((vh.rooms["main"] as Dictionary)["items"] as Array).duplicate(true)
	var bells_c0 := _total_bells(residents)
	var pk_before := residents.get_pockets("res_000001").slots.duplicate(true)
	for uid_c in ["self_chair", "self_apple"]:
		var self_r := IslePlayerCommerceScript.purchase_listing({
			"session": sess, "scope": "indoor", "home_id": "home_000001", "room_id": "main", "uid": uid_c,
			"homes_store": homes, "tile_map": tm, "residents_store": residents, "db": db,
			"buyer_kind": "resident", "buyer_cid": "res_000001", "forbid_self_payee": true,
		})
		_assert(not bool(self_r.get("ok", true)) and String(self_r.get("reason", "")) == "cannot_buy_own_listing", "6C %s self-payee purchase rejected" % uid_c, self_r)
	_assert(
		hero_h.storage_items == storage_before
		and ((vh.rooms["main"] as Dictionary)["items"] as Array) == items_before
		and _total_bells(residents) == bells_c0
		and residents.get_pockets("res_000001").slots == pk_before,
		"6C self-payee rejection left stock, display, wallets and pockets untouched"
	)
	homes.clear_resident_as_venue_manager("res_000001")

	# 6D: Outdoor undo of "place empty table" refuses once a resident restocked goods onto it meanwhile.
	var pk_clover := residents.get_pockets("clover")
	var before_cap := IsleOutdoorHistoryScript.capture(tm, pk_clover, hero_h)
	var tbl_ok := tm.add_placement({"id": "hist_tbl", "kind": "furniture", "item_id": "furn_wooden_table", "cx": 20, "cz": 20, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": {}})
	_assert(tbl_ok, "6D placed empty outdoor table")
	var rec := IsleOutdoorHistoryScript.delta(before_cap, IsleOutdoorHistoryScript.capture(tm, pk_clover, hero_h))
	_assert((rec.get("map", {}) as Dictionary).has("hist_tbl"), "6D history record captured the table placement", rec)
	# Background restock drops an apple on the new table.
	var kid_ok := tm.add_placement({"id": "hist_apple", "kind": "furniture", "item_id": "fruit_apple", "cx": 20, "cz": 20, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "hist_tbl", "surface_slot": 0, "local_offset": [0.0, 1.0, 0.0]}})
	_assert(kid_ok, "6D background restock placed apple on the table")
	var undo_r := IsleOutdoorHistoryScript.replay(rec, false, tm, pk_clover, hero_h, [], null)
	_assert(
		not bool(undo_r.get("ok", true)) and String(undo_r.get("reason", "")) == "history_conflict"
		and tm.placements.has("hist_tbl") and tm.placements.has("hist_apple"),
		"6D undo returns history_conflict and keeps table + tabletop goods in place",
		undo_r
	)
	_assert(tm.validate_state().is_empty(), "6D tile map stays valid after refused undo", tm.validate_state())
	# Once the goods are gone again, undo is allowed.
	tm.remove_placement("hist_apple")
	var undo_ok := IsleOutdoorHistoryScript.replay(rec, false, tm, pk_clover, hero_h, [], null)
	_assert(bool(undo_ok.get("ok", false)) and not tm.placements.has("hist_tbl"), "6D undo succeeds when tabletop set matches the record", undo_ok)

	# 6E: IsleTileMap.validate_state rejects orphan / out-of-host tabletop children.
	tm.placements["orph_kid"] = {"id": "orph_kid", "kind": "furniture", "item_id": "fruit_apple", "cx": 22, "cz": 22, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "no_such_tbl", "surface_slot": 0}}
	_assert(tm.validate_state().has("surface_child_missing_host"), "6E orphan tabletop child (missing host) rejected", tm.validate_state())
	tm.placements.erase("orph_kid")
	tm.add_placement({"id": "host_tbl2", "kind": "furniture", "item_id": "furn_wooden_table", "cx": 24, "cz": 24, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": {}})
	tm.placements["far_kid"] = {"id": "far_kid", "kind": "furniture", "item_id": "fruit_apple", "cx": 30, "cz": 24, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "host_tbl2", "surface_slot": 0}}
	_assert(tm.validate_state().has("surface_child_outside_host"), "6E tabletop child outside its host rect rejected", tm.validate_state())
	tm.placements["far_kid"]["cx"] = 999
	_assert(tm.validate_state().has("surface_child_out_of_bounds"), "6E tabletop child with out-of-bounds coords rejected", tm.validate_state())
	tm.placements.erase("far_kid")
	_assert(tm.validate_state().is_empty(), "6E tile map valid again after removing bad children", tm.validate_state())


func _make_cabin_sell_host(db: IsleContentDBScript) -> Node:
	var scr := GDScript.new()
	scr.source_code = "extends Node\nvar db\nvar onboarding\nvar nook_miles = null\n"
	scr.reload()
	var n := Node.new()
	n.set_script(scr)
	n.set("db", db)
	var onb_scr := GDScript.new()
	onb_scr.source_code = "extends RefCounted\nvar native_fruit := 'fruit_apple'\n"
	onb_scr.reload()
	n.set("onboarding", onb_scr.new())
	return n


func _find_listing_by_uid(listings: Array, uid: String) -> Dictionary:
	for lv in listings:
		if lv is Dictionary and String((lv as Dictionary).get("uid", "")) == uid:
			return lv as Dictionary
	return {}
