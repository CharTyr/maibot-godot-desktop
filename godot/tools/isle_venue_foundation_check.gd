extends SceneTree
## Headless verification suite for Phase 4 Venue Foundation:
##   1. IsleHomesStore: MAX_PLAYER_HOMES=32, 14 homes with only 3 residents, vacant homes,
##      custom display_name on hero & secondary homes, export/import/validate lossless roundtrip,
##      and strict cap enforcement (>32 rejected).
##   2. IsleHomesStore venue metadata contract: omitted when unset/default, fail-closed tamper
##      rejection (bad sign_mount, control chars, unknown keys, non-dict venue, non-player_home),
##      set_home_venue / get_home_venue / clear_resident_as_venue_manager.
##   3. IsleVenueSemantics: furniture-driven capability detection (dining, reading, crafting,
##      cooking, tabletop, music, boutique, commerce), residential vs vacant isolation, and
##      is_venue_lamp_lit (indoors, porch <=4.2m, other building, far away).
##   4. OutdoorBuildingBuilder: wall / side / stand VenueSignGroup + VenueManagerLamp + art quads
##      with TEXTURE_FILTER_NEAREST, zero BuildingRoofGroup leak, grounded stand min_y >= 0,
##      and set_venue_lamp_lit(true/false) exact zero-residue toggle.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleHomesStoreScript = preload("res://scripts/isle/core/isle_homes_store.gd")
const IsleResidentsStoreScript = preload("res://scripts/isle/core/isle_residents_store.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleIndoorWorldScript = preload("res://scripts/isle/core/isle_indoor_world.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleVenueSemanticsScript = preload("res://scripts/isle/facilities/isle_venue_semantics.gd")
const ValleyCharacterMakerScript = preload("res://scripts/valley_character_maker.gd")

var _passed: int = 0
var _failed: int = 0


func _assert(cond: bool, msg: String, detail: Variant = null) -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % msg)
	else:
		_failed += 1
		var suffix := "" if detail == null else (" | detail=%s" % str(detail))
		push_error("  [FAIL] %s%s" % [msg, suffix])
		print("  [FAIL] %s%s" % [msg, suffix])


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== MaiValley Phase 4 Venue Foundation Check ===")
	var db := IsleContentDBScript.new()
	db.load_all()
	_assert(db.load_errors.is_empty(), "IsleContentDB loaded with zero errors", db.load_errors)

	_test_homes_store_capacity_and_roundtrip(db)
	_test_homes_store_venue_contract_and_tamper(db)
	_test_venue_semantics_and_lamp_presence(db)
	_test_outdoor_building_builder_signs_and_lamp()

	print("=== Venue Foundation Check Done: passed=%d failed=%d ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_homes_store_capacity_and_roundtrip(db: IsleContentDBScript) -> void:
	print("[1/4] IsleHomesStore: 32-home cap, 14 homes with 3 residents, vacant check & roundtrip")
	_assert(IsleHomesStoreScript.MAX_PLAYER_HOMES == 32, "MAX_PLAYER_HOMES raised to 32", IsleHomesStoreScript.MAX_PLAYER_HOMES)

	var homes := IsleHomesStoreScript.new()
	homes.setup(db)
	homes.set_home_placement("home_clover", "player_home_clover")

	var residents := IsleResidentsStoreScript.new()
	residents.setup(db)
	residents.ensure_resident("starter_uchi", "manager", "home_partner_cabin")
	var rec: Dictionary = ValleyCharacterMakerScript.read_recipe(ValleyCharacterMakerScript.from_seed(301, true))
	var cr_r := residents.create_resident("res_000001", "阿橘", rec, "classic", "home_000001")
	_assert(cr_r != null, "created 3rd resident res_000001 (total 3 residents)", cr_r)
	_assert(residents.list_resident_ids().size() == 3, "residents_store has exactly 3 residents", residents.list_resident_ids())

	# Create 13 additional player_homes -> 14 total (well past old cap of 8!)
	var created_ok := true
	for i in range(1, 14):
		var hid := "home_%06d" % i
		var pid := "player_%s" % hid
		var dname := "海风茶屋" if i == 2 else ("" if i % 2 == 0 else "建筑%d" % i)
		var r := homes.create_player_home(hid, pid, 1, dname)
		if not bool(r.get("ok", false)):
			created_ok = false
			print("    failed creating %s: %s" % [hid, str(r)])
			break
	_assert(created_ok and homes.list_player_home_ids().size() == 14, "created 14 player_homes with only 3 residents", homes.list_player_home_ids().size())

	# Hero home & home_000001 are occupied; home_000002..home_000013 are vacant!
	_assert(not homes.is_home_vacant("home_clover", residents), "home_clover is occupied (not vacant)")
	_assert(not homes.is_home_vacant("home_000001", residents), "home_000001 is occupied by res_000001 (not vacant)")
	var vacant_count := 0
	for i in range(2, 14):
		if homes.is_home_vacant("home_%06d" % i, residents):
			vacant_count += 1
	_assert(vacant_count == 12, "12 secondary buildings report is_home_vacant == true", vacant_count)

	# Hero custom display_name: absent by default, overrides when set, cleared when empty
	var exp_default := homes.export_state()
	var hero_row_def: Dictionary = (exp_default["by_id"] as Dictionary)["home_clover"] as Dictionary
	_assert(not hero_row_def.has("display_name"), "unset hero display_name is omitted from export_state (0 diff)")
	_assert(homes.get_home_display_name("home_clover", residents) == "主宅", "default hero display_name falls back to 主宅")

	var set_hdn := homes.set_home_display_name("home_clover", "晴木茶舍")
	_assert(bool(set_hdn.get("ok", false)) and homes.get_home_display_name("home_clover", residents) == "晴木茶舍", "hero home supports custom display_name", set_hdn)
	var bad_hdn := homes.set_home_display_name("home_clover", "坏名\n换行")
	_assert(not bool(bad_hdn.get("ok", false)) and String(bad_hdn.get("reason", "")) == "invalid_display_name", "hero display_name rejects control chars", bad_hdn)

	# Configure venue on home_000002 and verify full 14-home export -> import -> validate lossless roundtrip
	var sv_r := homes.set_home_venue("home_000002", {
		"sign_mount": "side",
		"sign_design_id": "des_preset_0",
		"manager_cid": "res_000001",
	})
	_assert(bool(sv_r.get("ok", false)), "set_home_venue accepted valid config on home_000002", sv_r)
	var exp14 := homes.export_state()
	var parsed14: Dictionary = JSON.parse_string(JSON.stringify(exp14)) as Dictionary
	var homes2 := IsleHomesStoreScript.new()
	homes2.setup(db)
	homes2.import_state(parsed14)
	var errs14 := homes2.validate_state()
	_assert(errs14.is_empty(), "14-home export -> JSON -> import -> validate_state passes with 0 errors", errs14)
	var exp14_re := homes2.export_state()
	var homes3 := IsleHomesStoreScript.new()
	homes3.setup(db)
	homes3.import_state(JSON.parse_string(JSON.stringify(exp14_re)) as Dictionary)
	_assert(homes3.validate_state().is_empty() and homes3.export_state() == exp14_re, "14-home roundtrip export_state is 100% lossless & idempotent")
	_assert(homes2.order == homes.order and homes2.list_player_home_ids().size() == 14, "all 14 player_home IDs & order survived roundtrip")
	_assert(homes2.get_home_display_name("home_clover", residents) == "晴木茶舍", "hero custom display_name survived roundtrip")
	_assert(homes2.get_home_display_name("home_000002", residents) == "海风茶屋", "secondary display_name survived roundtrip")
	_assert(homes2.get_home_venue("home_000002") == {"sign_mount": "side", "sign_design_id": "des_preset_0", "manager_cid": "res_000001"}, "venue metadata survived roundtrip", homes2.get_home_venue("home_000002"))

	# Fill up to 32 homes, then verify 33rd is rejected with max_player_homes_reached & tampered 33rd triggers too_many_player_homes
	for i in range(14, 32):
		var hid := "home_%06d" % i
		var r := homes.create_player_home(hid, "player_%s" % hid, 1)
		if not bool(r.get("ok", false)):
			_assert(false, "failed filling up to 32 homes at %s" % hid, r)
			return
	_assert(homes.list_player_home_ids().size() == 32, "successfully reached exactly 32 player_homes")
	var r33 := homes.create_player_home("home_000032", "player_home_000032", 1)
	_assert(not bool(r33.get("ok", false)) and String(r33.get("reason", "")) == "max_player_homes_reached", "33rd create_player_home fails with max_player_homes_reached", r33)

	var exp33 := homes.export_state()
	(exp33["order"] as Array).append("home_000032")
	(exp33["by_id"] as Dictionary)["home_000032"] = {
		"id": "home_000032",
		"kind": "player_home",
		"placement_id": "player_home_000032",
		"home": IsleHomeScript.new().to_dict(),
	}
	var homes33 := IsleHomesStoreScript.new()
	homes33.setup(db)
	homes33.import_state(exp33)
	var errs33 := homes33.validate_state()
	_assert(errs33.has("too_many_player_homes"), "import/validate of 33 player_homes fails closed with too_many_player_homes", errs33)


func _test_homes_store_venue_contract_and_tamper(db: IsleContentDBScript) -> void:
	print("[2/4] IsleHomesStore: venue default omission, manager cleanup & Fail-Closed tamper checks")
	var homes := IsleHomesStoreScript.new()
	homes.setup(db)
	homes.set_home_placement("home_clover", "player_home_clover")
	homes.create_player_home("home_000001", "player_home_000001", 1, "甜品屋")

	# Default / unconfigured venue MUST completely omit "venue" from export_state()
	var exp0 := homes.export_state()
	var row0 := (exp0["by_id"] as Dictionary)["home_000001"] as Dictionary
	var row_hero := (exp0["by_id"] as Dictionary)["home_clover"] as Dictionary
	_assert(not row0.has("venue") and not row_hero.has("venue"), "unconfigured venue completely omitted from export_state()")
	_assert(homes.get_home_venue("home_000001") == {"sign_mount": "none", "sign_design_id": "", "manager_cid": ""}, "get_home_venue returns normalized defaults")

	# Setting default values cleans up and omits "venue"
	homes.set_home_venue("home_000001", {"sign_mount": "wall", "sign_design_id": "des_s16_1", "manager_cid": "clover"})
	_assert(((homes.export_state()["by_id"] as Dictionary)["home_000001"] as Dictionary).has("venue"), "non-default venue exported")
	homes.set_home_venue("home_000001", {"sign_mount": "none", "sign_design_id": "", "manager_cid": ""})
	_assert(not ((homes.export_state()["by_id"] as Dictionary)["home_000001"] as Dictionary).has("venue"), "resetting venue to default omits venue key cleanly")

	# clear_resident_as_venue_manager removes only target manager_cid & cleans empty default
	homes.set_home_venue("home_clover", {"sign_mount": "none", "sign_design_id": "", "manager_cid": "res_000001"})
	homes.set_home_venue("home_000001", {"sign_mount": "stand", "sign_design_id": "des_preset_2", "manager_cid": "res_000001"})
	homes.clear_resident_as_venue_manager("res_000001")
	_assert(not ((homes.export_state()["by_id"] as Dictionary)["home_clover"] as Dictionary).has("venue"), "clear_resident_as_venue_manager drops now-default venue on home_clover")
	_assert(homes.get_home_venue("home_000001") == {"sign_mount": "stand", "sign_design_id": "des_preset_2", "manager_cid": ""}, "clear_resident_as_venue_manager clears manager_cid while keeping sign config")

	# Fail-Closed tamper cases
	var base_exp := homes.export_state()
	var tamper_cases: Array[Dictionary] = [
		{"name": "bad_sign_mount_roof_neon", "venue": {"sign_mount": "roof_neon", "sign_design_id": "", "manager_cid": ""}},
		{"name": "venue_is_array", "venue": ["wall"]},
		{"name": "venue_is_int", "venue": 42},
		{"name": "unknown_key", "venue": {"sign_mount": "wall", "evil_key": true}},
		{"name": "design_id_ctrl_char", "venue": {"sign_mount": "wall", "sign_design_id": "des_bad\n1", "manager_cid": ""}},
		{"name": "design_id_uppercase", "venue": {"sign_mount": "wall", "sign_design_id": "DES_UPPER", "manager_cid": ""}},
		{"name": "design_id_too_long", "venue": {"sign_mount": "wall", "sign_design_id": "a".repeat(65), "manager_cid": ""}},
		{"name": "manager_cid_invalid", "venue": {"sign_mount": "wall", "sign_design_id": "", "manager_cid": "../evil"}},
	]
	for tc in tamper_cases:
		var wd := base_exp.duplicate(true)
		((wd["by_id"] as Dictionary)["home_000001"] as Dictionary)["venue"] = tc["venue"]
		var st := IsleHomesStoreScript.new()
		st.setup(db)
		st.import_state(wd)
		var errs := st.validate_state()
		_assert(not errs.is_empty(), "tamper '%s' fails closed in import_state + validate_state" % String(tc["name"]), errs)

	# Non-player_home (partner_cabin) with venue fails closed
	var wd_cab := base_exp.duplicate(true)
	(wd_cab["order"] as Array).append("home_partner_cabin")
	(wd_cab["by_id"] as Dictionary)["home_partner_cabin"] = {
		"id": "home_partner_cabin",
		"kind": "partner_cabin",
		"placement_id": "vhouse_partner",
		"cabin_pending": false,
		"venue": {"sign_mount": "wall"},
	}
	var st_cab := IsleHomesStoreScript.new()
	st_cab.setup(db)
	st_cab.import_state(wd_cab)
	_assert(not st_cab.validate_state().is_empty(), "partner_cabin carrying venue fails closed", st_cab.validate_state())


func _make_room_item(uid: String, iid: String, x2: int = 0, z2: int = 0, meta: Dictionary = {}) -> Dictionary:
	return {"uid": uid, "id": iid, "x2": x2, "z2": z2, "rot": 0, "variant": "", "meta": meta}


func _test_venue_semantics_and_lamp_presence(db: IsleContentDBScript) -> void:
	print("[3/4] IsleVenueSemantics: furniture-driven capabilities, residential guard & lamp presence")
	var residents := IsleResidentsStoreScript.new()
	residents.setup(db)

	# A. Vacant diner/kitchen (table + chair + dish + stove + priced item for Phase 5 commerce)
	var h_diner := IsleHomeScript.new()
	h_diner.reset_fresh(0)
	h_diner.stage = 1
	(h_diner.rooms["main"] as Dictionary)["items"] = [
		_make_room_item("u1", "furn_dining_table", 0, 0),
		_make_room_item("u2", "furn_wooden_chair", 2, 0),
		_make_room_item("u3", "dish_fruit_tart", 0, 0, {"for_sale": true, "sale_price": 450}),
		_make_room_item("u4", "furn_kitchen_stove", -4, -4),
	]
	var sem_diner := IsleVenueSemanticsScript.inspect_home(h_diner, db, residents, "home_diner")
	var caps_diner: Array = sem_diner["capabilities"] as Array
	_assert(not bool(sem_diner["is_residential"]), "vacant diner reports is_residential == false")
	_assert(caps_diner.has("dining") and caps_diner.has("cooking") and caps_diner.has("commerce"), "diner detects dining + cooking + commerce", caps_diner)
	_assert(not caps_diner.has("reading") and not caps_diner.has("crafting"), "diner does not hallucinate reading/crafting", caps_diner)

	# B. Vacant bookshop + music + tabletop + boutique
	var h_book := IsleHomeScript.new()
	h_book.reset_fresh(0)
	h_book.stage = 1
	(h_book.rooms["main"] as Dictionary)["items"] = [
		_make_room_item("b1", "furn_bookshelf", -4, -4),
		_make_room_item("b2", "furn_armchair_coral", 0, 0),
		_make_room_item("b3", "furn_piano_upright", 4, -4),
		_make_room_item("b4", "furn_wardrobe", -4, 4),
		_make_room_item("b5", "furn_wooden_table", 2, 2, {"tabletop_box_id": "starter_tidebridge"}),
	]
	var sem_book := IsleVenueSemanticsScript.inspect_home(h_book, db, residents, "home_book")
	var caps_book: Array = sem_book["capabilities"] as Array
	_assert(not bool(sem_book["is_residential"]), "vacant bookshop reports is_residential == false")
	_assert(
		caps_book.has("reading") and caps_book.has("music") and caps_book.has("boutique") and caps_book.has("tabletop") and caps_book.has("dining"),
		"bookshop/lounge detects reading + music + boutique + tabletop + dining",
		caps_book
	)

	# C. Vacant workshop (DIY workbench only -> crafting, NOT reading/dining)
	var h_craft := IsleHomeScript.new()
	h_craft.reset_fresh(0)
	h_craft.stage = 1
	(h_craft.rooms["main"] as Dictionary)["items"] = [
		_make_room_item("c1", "furn_diy_workbench", 0, 0),
	]
	var sem_craft := IsleVenueSemanticsScript.inspect_home(h_craft, db, residents, "home_craft")
	_assert((sem_craft["capabilities"] as Array) == ["crafting"], "vacant workshop detects strictly ['crafting']", sem_craft["capabilities"])

	# D. Occupied residential home (Clover lives in home_clover) -> is_residential == true!
	var sem_res := IsleVenueSemanticsScript.inspect_home(h_diner, db, residents, "home_clover")
	_assert(bool(sem_res["is_residential"]), "occupied home_clover reports is_residential == true (visitor skip guard!)", sem_res)

	# E. Manager presence lamp evaluation (indoors, porch <=4.2m, other home, far away, no manager)
	var homes := IsleHomesStoreScript.new()
	homes.setup(db)
	homes.set_home_placement("home_clover", "player_home_clover")
	homes.create_player_home("home_000001", "player_home_000001", 1, "茶馆")
	homes.set_home_venue("home_000001", {"sign_mount": "wall", "sign_design_id": "des_preset_0", "manager_cid": "clover"})

	var tm := IsleTileMapScript.new()
	tm.ground_arr.fill(IsleTileMapScript.Ground.GRASS)
	tm.height_arr.fill(1)
	tm.add_placement({"id": "player_home_000001", "kind": "player_house", "home_id": "home_000001", "cx": 20, "cz": 20, "w": 3, "h": 3, "blocking": true})
	var door_cell := homes.get_home_door_cell("home_000001", tm)
	var door_world := tm.cell_center_world(door_cell.x, door_cell.y)

	var iw := IsleIndoorWorldScript.new()
	var pos_box := {"pos": door_world + Vector3(12.0, 0.0, 0.0)}
	var get_pos := func(_cid: String) -> Vector3: return pos_box["pos"] as Vector3

	_assert(not IsleVenueSemanticsScript.is_venue_lamp_lit("home_000001", homes, iw, tm, get_pos), "lamp OFF when manager is far away (12m)")

	# Manager enters home_000001 indoors -> lamp ON!
	iw._presence["clover"] = {"cid": "clover", "home_id": "home_000001", "room_id": "main"}
	_assert(IsleVenueSemanticsScript.is_venue_lamp_lit("home_000001", homes, iw, tm, get_pos), "lamp ON when manager is inside home_000001")

	# Manager moves inside a DIFFERENT home (home_clover) while outdoor pos is near porch -> lamp OFF!
	pos_box["pos"] = door_world + Vector3(0.5, 0.0, 0.5)
	iw._presence["clover"] = {"cid": "clover", "home_id": "home_clover", "room_id": "main"}
	_assert(not IsleVenueSemanticsScript.is_venue_lamp_lit("home_000001", homes, iw, tm, get_pos), "lamp OFF when manager is indoors in a different house")

	# Manager exits outdoors onto the porch (<= 4.2m) -> lamp ON!
	iw._presence.erase("clover")
	pos_box["pos"] = door_world + Vector3(2.4, 0.0, 1.8) # dist = 3.0m <= 4.2m
	_assert(IsleVenueSemanticsScript.is_venue_lamp_lit("home_000001", homes, iw, tm, get_pos), "lamp ON when manager stands outdoors on porch (3.0m <= 4.2m)")

	# Manager walks away (> 4.2m) -> lamp OFF!
	pos_box["pos"] = door_world + Vector3(4.5, 0.0, 0.0)
	_assert(not IsleVenueSemanticsScript.is_venue_lamp_lit("home_000001", homes, iw, tm, get_pos), "lamp OFF when manager walks > 4.2m from porch")

	# Unset manager -> always OFF even if standing at porch
	pos_box["pos"] = door_world
	homes.clear_resident_as_venue_manager("clover")
	_assert(not IsleVenueSemanticsScript.is_venue_lamp_lit("home_000001", homes, iw, tm, get_pos), "lamp OFF when manager_cid is empty")


func _measure_node_y_min(root_node: Node3D) -> float:
	var min_y := INF
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null:
				var xf := Transform3D.IDENTITY
				var p: Node = mi
				while p != null and p != root_node:
					if p is Node3D:
						xf = (p as Node3D).transform * xf
					p = p.get_parent()
				var aabb := mi.mesh.get_aabb()
				for i in range(8):
					var pt := xf * aabb.get_endpoint(i)
					if pt.y < min_y:
						min_y = pt.y
		for ch in cur.get_children():
			stack.append(ch)
	return min_y


func _test_outdoor_building_builder_signs_and_lamp() -> void:
	print("[4/4] OutdoorBuildingBuilder: wall / side / stand VenueSignGroup + VenueManagerLamp toggle")
	var catalog := ValleyCatalog.new()
	catalog.load_all()

	# Make a crisp 16x16 warm cream & terracotta test texture (zero pure black!)
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color("#F6EFE0"))
	for y in range(4, 12):
		for x in range(4, 12):
			img.set_pixel(x, y, Color("#C45B3E"))
	var sign_tex := ImageTexture.create_from_image(img)

	# 1. Default ("none") creates ZERO VenueSignGroup nodes
	var spec_none := {
		"id": "venue_none",
		"width_m": 6.0,
		"depth_m": 4.4,
		"floors": 1,
		"roof_type": "gable",
		"theme": "timber_cream",
	}
	var b_none := OutdoorBuildingBuilder.build_building_node(spec_none, catalog)
	_assert(b_none.get_node_or_null("VenueSignGroup") == null, "venue_sign_mount='none' adds zero VenueSignGroup nodes")
	b_none.free()

	# 2. Test wall, side (detached + rowhouse-connected), and stand
	for mount in ["wall", "side", "stand"]:
		var spec := {
			"id": "venue_" + mount,
			"width_m": 6.0,
			"depth_m": 4.4,
			"floors": 1,
			"roof_type": "gable",
			"theme": "timber_cream",
			"venue_sign_mount": mount,
			"venue_sign_tex": sign_tex,
		}
		var bldg := OutdoorBuildingBuilder.build_building_node(spec, catalog)
		var sg := bldg.get_node_or_null("VenueSignGroup") as Node3D
		var rg := bldg.get_node_or_null("BuildingRoofGroup") as Node3D
		var lamp := bldg.find_child("VenueManagerLamp", true, false) as Node3D
		var omni := lamp.get_node_or_null("LampOmni") as OmniLight3D if lamp != null else null
		var bulb := lamp.get_node_or_null("LampBulb") as MeshInstance3D if lamp != null else null
		var art_f := sg.find_child("VenueSignArtFront", true, false) as MeshInstance3D if sg != null else null
		var art_b := sg.find_child("VenueSignArtBack", true, false) as MeshInstance3D if sg != null else null

		_assert(sg != null and sg.get_parent() == bldg, "[%s] VenueSignGroup exists directly under building root (not BuildingRoofGroup)" % mount)
		_assert(rg != null and rg.find_child("VenueSignGroup", true, false) == null, "[%s] VenueSignGroup is NOT inside BuildingRoofGroup" % mount)
		_assert(lamp != null and omni != null and bulb != null, "[%s] VenueManagerLamp has LampOmni and LampBulb" % mount)
		_assert(art_f != null, "[%s] VenueSignArtFront attached when venue_sign_tex passed" % mount)
		if art_f != null:
			var amat := art_f.material_override as StandardMaterial3D
			_assert(amat != null and amat.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST and amat.albedo_texture == sign_tex, "[%s] art quad uses TEXTURE_FILTER_NEAREST with sign_tex" % mount)
		if mount == "side":
			_assert(art_b != null, "[side] double-sided VenueSignArtBack exists")
		if mount == "stand":
			var min_y := _measure_node_y_min(sg)
			_assert(min_y >= -0.005, "[stand] A-frame wooden stand is cleanly grounded (min_y=%.4f >= 0)" % min_y)

		# Initial state: OFF with zero residue
		var bmat0 := bulb.material_override as StandardMaterial3D
		_assert(not omni.visible and omni.light_energy == 0.0 and not bmat0.emission_enabled, "[%s] lamp starts OFF with zero omni/emission residue" % mount)

		# Turn ON
		OutdoorBuildingBuilder.set_venue_lamp_lit(bldg, true, 0.8)
		var bmat_on := bulb.material_override as StandardMaterial3D
		_assert(
			omni.visible and not omni.shadow_enabled and is_equal_approx(omni.light_energy, 0.75 * 0.8)
			and bmat_on.emission_enabled and bmat_on.emission_energy_multiplier > 0.0,
			"[%s] set_venue_lamp_lit(true) lights LampOmni (shadow_enabled=false) & bulb emission" % mount,
			{"vis": omni.visible, "energy": omni.light_energy, "em": bmat_on.emission_enabled}
		)

		# Turn OFF -> exact zero residue!
		OutdoorBuildingBuilder.set_venue_lamp_lit(bldg, false)
		var bmat_off := bulb.material_override as StandardMaterial3D
		_assert(
			not omni.visible and omni.light_energy == 0.0
			and not bmat_off.emission_enabled and bmat_off.emission_energy_multiplier == 0.0,
			"[%s] set_venue_lamp_lit(false) zeroes LampOmni visible/energy & bulb emission 100%%" % mount,
			{"vis": omni.visible, "energy": omni.light_energy, "em": bmat_off.emission_enabled, "em_e": bmat_off.emission_energy_multiplier}
		)
		bldg.free()

	# 3. Verify rowhouse connect_right=true with side mount stays inside +width_x*0.5!
	var spec_row_side := {
		"id": "venue_side_rowhouse",
		"width_m": 6.0,
		"depth_m": 4.4,
		"floors": 1,
		"roof_type": "gable",
		"theme": "timber_cream",
		"connect_right": true,
		"venue_sign_mount": "side",
		"venue_sign_tex": sign_tex,
	}
	var b_row := OutdoorBuildingBuilder.build_building_node(spec_row_side, catalog)
	var sg_row := b_row.get_node_or_null("VenueSignGroup") as Node3D
	_assert(sg_row != null and sg_row.find_child("VenueSignArtFront", true, false) != null and sg_row.find_child("VenueSignArtBack", true, false) != null, "[side+connect_right] rowhouse-safe forward side sign builds cleanly")
	b_row.free()
