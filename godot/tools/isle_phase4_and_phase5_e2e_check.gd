extends SceneTree
## End-to-End Integration & Closure Verification Suite for MaiValley Phase 4 & Phase 5 (Wave 4).
##
## Verifies:
##   1. 4-resident, 10-building town: breaks old 8-home cap (`IsleVillagerModal._can_build_new_home`),
##      vacant building management by non-hero resident (`cid3`), `open_home_venue` door action &
##      non-self left-click `home_hub` preservation, venue naming/sign/manager lamp ON indoors & OFF far away.
##   2. Hobby-driven autonomous vacant venue visit (Phase 4C): `cid4` (`阅读`) autonomously enters
##      vacant bookshop and sits down to read.
##   3. In-world `IsleCabinShelfTray` `"pricing"` & `"stall"` sub-modes across 4 viewports
##      (`660x414`, `640x360`, `540x360`, `440x276`) with `M.truncation_audit_enabled == true`
##      -> 0 truncation hits, 0 overlap, `MODAL_DEFS.size() == 34`; plus stow sale-meta stripping.
##   4. Full commerce + dock tourist E2E loop:
##      - Occupied residential home bait dish strictly untouched (`residential_entry_violations == 0`).
##      - Absent managers (`cid3` Diner 680 G, `cid4` Outdoor Stall 260 G) still earn exact Bells while
##        lamps remain OFF; symbol-only tourist bubbles (`full_text == ""`); pinned `sold_out_pins` created.
##      - Manager `cid3` (`经营`) auto-tends `"海风食肆"` (lamp lights ON!) and restocks exact SKU at 680 G
##        (`pinned == true`) from shared fridge.
##      - Resident-to-resident in-venue purchase: `cid4` buys restocked dish via `"commerce_buy_item"`,
##        debiting `cid4`, delivering clean dish to `cid4` pockets, and crediting `cid3`.
##      - Tourist dock departure (`get_active_count() == 0`, `total_departed_count == 3`) & 0-leak shutdown.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleUiRootScript = preload("res://scripts/isle/ui/isle_ui_root.gd")
const IsleHomesStoreScript = preload("res://scripts/isle/core/isle_homes_store.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IslePlayerCommerceScript = preload("res://scripts/isle/facilities/isle_player_commerce.gd")
const IsleVenueSemanticsScript = preload("res://scripts/isle/facilities/isle_venue_semantics.gd")
const ValleyCharacterMakerScript = preload("res://scripts/valley_character_maker.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

const SLOT_NAME := "p45_e2e_chk"

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _tmp_root: String = ""
var _k: Node = null


func _assert(cond: bool, msg: String, detail: Variant = null) -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % msg)
	else:
		_failed += 1
		var suffix := "" if detail == null else (" | detail=%s" % str(detail))
		var full := "%s%s" % [msg, suffix]
		_failures.append(full)
		push_error("  [FAIL] %s" % full)
		print("  [FAIL] %s" % full)


func _remove_dir_recursive(abs_path: String) -> void:
	if abs_path.is_empty() or not DirAccess.dir_exists_absolute(abs_path):
		return
	var d := DirAccess.open(abs_path)
	if d == null:
		return
	d.list_dir_begin()
	var nm := d.get_next()
	while not nm.is_empty():
		if nm != "." and nm != "..":
			var full := abs_path.path_join(nm)
			if d.current_is_dir():
				_remove_dir_recursive(full)
			else:
				DirAccess.remove_absolute(full)
		nm = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(abs_path)


func _initialize() -> void:
	call_deferred("_run")


func _boot_kernel() -> Dictionary:
	_k = IsleKernelScript.new()
	root.add_child(_k)
	var args := PackedStringArray([
		"--isle-slot=%s" % SLOT_NAME,
		"--isle-seed=20260512",
		"--isle-sim-utc=1781492400",
		"--no-resident-gateway",
	])
	var res: Dictionary = _k.boot(null, args, _tmp_root)
	if bool(res.get("ok", false)):
		_k.set_process(false)
		if _k.player_controller != null:
			_k.player_controller.set_process(false)
		_k.ui_root.onboarding_ui.chosen_lake = false
		_k._on_checkin_completed("小满", "clover", "north", 1)
		_k.ui_root.dialogue.close_dialogue()
		if _k.villagers.cabin_pending:
			_k._do_place_partner_cabin(_k.tile_map.get_plaza_cabin_cell(), false)
		var tsite: Vector2i = _k._find_pitch_tent_site_near_player()
		if tsite.x < 0:
			tsite = IsleOnboardingScript.find_starter_site(_k.tile_map)
		if tsite.x >= 0:
			_k._do_pitch_tent(tsite)
		if _k.autonomy != null and _k.autonomy.is_partner_in_cabin("starter_uchi"):
			_k.autonomy.emerge_partner_from_cabin("starter_uchi", _k.world_props, 0.0)
	return res


func _shutdown_kernel() -> void:
	if _k != null and is_instance_valid(_k):
		if _k.resident_gateway != null and _k.resident_gateway.vision != null:
			_k.resident_gateway.vision.dispose_all()
		_k.shutdown_kernel()
		_k.queue_free()
		_k = null
	await process_frame
	await process_frame


func _find_buildable_stage1_sites(want_count: int, require_dock_reach_first: int = 3) -> Array[Vector2i]:
	var tm: IsleTileMapScript = _k.tile_map
	var bp1: Dictionary = IsleHouseBlueprintScript.default_blueprint_for_stage(1, "terracotta")
	var dock_c: Vector2i = tm.get_airport_tile()
	var dock_w: Vector3 = tm.cell_center_world(dock_c.x, dock_c.y)
	# Find a walkable dock start cell for reachability tests
	for rad in range(0, 6):
		var found_d := false
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var cc := Vector2i(dock_c.x + dx, dock_c.y + dz)
				if tm.in_bounds(cc.x, cc.y) and _k.tile_nav.is_walkable(cc.x, cc.y):
					dock_w = tm.cell_center_world(cc.x, cc.y)
					found_d = true
					break
			if found_d:
				break
		if found_d:
			break

	var picked: Array[Vector2i] = []
	var plaza_o: Vector2i = tm.get_plaza_origin()
	var cands: Array[Vector2i] = []
	for cz in range(16, IsleTileMapScript.HEIGHT - 20, 2):
		for cx in range(14, IsleTileMapScript.WIDTH - 16, 2):
			cands.append(Vector2i(cx, cz))
	cands.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.distance_squared_to(plaza_o) < b.distance_squared_to(plaza_o)
	)
	for cand in cands:
		var too_close := false
		for ex in picked:
			if absf(float(cand.x - ex.x)) < 5.0 and absf(float(cand.y - ex.y)) < 5.0:
				too_close = true
				break
		if too_close:
			continue
		var chk: Dictionary = IsleHouseBlueprintScript.check_outdoor_footprint_site(
			tm, cand.x, cand.y, -1, -1, 0, 0, 3, 3, true, bp1, "", _k.homes
		)
		if not bool(chk.get("ok", false)):
			continue
		if picked.size() < require_dock_reach_first:
			var door_c := Vector2i(cand.x + 1, cand.y + 3)
			if not tm.in_bounds(door_c.x, door_c.y) or not _k.tile_nav.is_walkable(door_c.x, door_c.y):
				continue
			var door_w: Vector3 = tm.cell_center_world(door_c.x, door_c.y)
			var pr: Dictionary = _k.tile_nav.find_path_world(dock_w, door_w, false, true) as Dictionary
			if not bool(pr.get("ok", false)):
				continue
		picked.append(cand)
		if picked.size() >= want_count:
			break
	return picked


func _find_reachable_stall_cell() -> Vector2i:
	var tm: IsleTileMapScript = _k.tile_map
	var po: Vector2i = tm.get_plaza_origin()
	var dock_c: Vector2i = tm.get_airport_tile()
	var dock_w: Vector3 = tm.cell_center_world(dock_c.x, dock_c.y)
	for rad in range(0, 6):
		var ok_d := false
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var cc := Vector2i(dock_c.x + dx, dock_c.y + dz)
				if tm.in_bounds(cc.x, cc.y) and _k.tile_nav.is_walkable(cc.x, cc.y):
					dock_w = tm.cell_center_world(cc.x, cc.y)
					ok_d = true
					break
			if ok_d:
				break
		if ok_d:
			break
	for rad in range(3, 24):
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var cx := po.x + dx
				var cz := po.y + dz
				if not tm.in_bounds(cx, cz) or not tm.in_bounds(cx + 1, cz):
					continue
				if not tm.can_place_footprint(cx, cz, 2, 1, true, false, "", true):
					continue
				var adj := Vector2i(cx, cz + 1)
				if not tm.in_bounds(adj.x, adj.y) or not _k.tile_nav.is_walkable(adj.x, adj.y):
					continue
				var pr: Dictionary = _k.tile_nav.find_path_world(dock_w, tm.cell_center_world(adj.x, adj.y), false, true) as Dictionary
				if bool(pr.get("ok", false)):
					return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _audit_tray_geometry(tray: IsleCabinShelfTray) -> Dictionary:
	var hits: Dictionary = tray.get_active_hit_rects()
	var rects: Array[Dictionary] = []
	for hk in hits.keys():
		var hr: Rect2 = hits[hk] as Rect2
		if hr.has_area():
			rects.append({"id": String(hk), "r": hr})
	if tray._stall_name_edit != null and tray._stall_name_edit.visible:
		rects.append({"id": "stall_name_edit", "r": Rect2(tray._stall_name_edit.position, tray._stall_name_edit.size)})
	var panel_env := tray.get_panel_rect().grow(1.0)
	var outside: Array[String] = []
	var overlaps: Array[String] = []
	for i in range(rects.size()):
		var ri: Rect2 = rects[i]["r"] as Rect2
		var idi := String(rects[i]["id"])
		if not panel_env.encloses(ri):
			outside.append("%s:%s" % [idi, str(ri)])
		for j in range(i + 1, rects.size()):
			var rj: Rect2 = rects[j]["r"] as Rect2
			if ri.grow(-0.5).intersects(rj.grow(-0.5)):
				overlaps.append("%s<->%s" % [idi, String(rects[j]["id"])])
	return {"ok": outside.is_empty() and overlaps.is_empty(), "outside": outside, "overlaps": overlaps}


func _step_tourists_sim(dt: float) -> void:
	for tid in _k.island_tourists.get_active_tourist_ids():
		var t_rec: Dictionary = _k.island_tourists._tourists.get(tid, {}) as Dictionary
		var act: ValleyResidentActor = t_rec.get("actor", null) as ValleyResidentActor
		if act != null and is_instance_valid(act):
			act._process(dt)
	_k.island_tourists.tick(_k, dt)


func _get_venue_lamp_lit_for_home(home_id: String) -> bool:
	var pl: Dictionary = _k.homes.get_home_placement(home_id, _k.tile_map)
	if pl.is_empty():
		return false
	var pid := String(pl.get("id", ""))
	if not _k.world_props._prop_nodes.has(pid):
		return false
	var pnode: Node3D = _k.world_props._prop_nodes[pid] as Node3D
	if pnode == null or not is_instance_valid(pnode):
		return false
	var lamp := pnode.find_child("VenueManagerLamp", true, false)
	return lamp != null and bool(lamp.get_meta("venue_lamp_lit", false))


func _get_stall_lamp_lit_for_pid(pid: String) -> bool:
	if not _k.world_props._prop_nodes.has(pid):
		return false
	var pnode: Node3D = _k.world_props._prop_nodes[pid] as Node3D
	if pnode == null or not is_instance_valid(pnode):
		return false
	var lamp := pnode.find_child("StallManagerLamp", true, false)
	return lamp != null and bool(lamp.get_meta("stall_lamp_lit", false))


func _run() -> void:
	_tmp_root = OS.get_user_data_dir().path_join("tmp_p45_e2e_chk_%d" % Time.get_ticks_usec())
	_remove_dir_recursive(_tmp_root)
	DirAccess.make_dir_recursive_absolute(_tmp_root)
	print("=== MaiValley Phase 4 & Phase 5 End-to-End Integration Check ===")

	_assert(IsleUiRootScript.MODAL_DEFS.size() == 34, "MODAL_DEFS count strictly stays at 34", IsleUiRootScript.MODAL_DEFS.size())

	var boot_r := _boot_kernel()
	_assert(bool(boot_r.get("ok", false)), "Booted isolated slot %s" % SLOT_NAME, boot_r)
	if not bool(boot_r.get("ok", false)):
		_remove_dir_recursive(_tmp_root)
		quit(1)
		return

	var cat := ValleyCatalog.new()
	cat.load_all()
	if _k.world_props != null:
		_k.world_props.catalog = cat
		_k.world_props.clear_dynamic_props()
		if _k.world_props.has_method("set_indoor_world_ref"):
			_k.world_props.set_indoor_world_ref(_k.indoor_world)
	_k.ui_root.setup_renovation(_k, cat)

	# Upgrade home_clover to formal stage 1 & unlock island designer
	var hero_home: IsleHomeScript = _k.homes.get_home("home_clover")
	var hero_pl: Dictionary = _k.homes.get_home_placement("home_clover", _k.tile_map)
	var init_upg: Dictionary = _k.session.commit_op("system", "p45_init_town_prereqs", func() -> Dictionary:
		_k.island_eval.island_designer_unlocked = true
		hero_home.stage = 1
		if hero_home.renovation != null:
			hero_home.renovation.reset_fresh(1, hero_home.roof_color)
		if not hero_pl.is_empty():
			var pid_h := String(hero_pl.get("id", ""))
			if _k.tile_map.placements.has(pid_h):
				var pd_h: Dictionary = _k.tile_map.placements[pid_h] as Dictionary
				pd_h["kind"] = "player_house"
				pd_h["house_stage"] = 1
				pd_h["blueprint_rev"] = int(pd_h.get("blueprint_rev", 0)) + 1
				_k.tile_map.placements[pid_h] = pd_h
		return {"ok": true}
	)
	_assert(bool(init_upg.get("ok", false)), "Upgraded home_clover to stage 1 and unlocked island designer")

	# =========================================================================
	# [1/4] 4-Resident 10-Building Town & Vacant Venue Management by Non-Hero
	# =========================================================================
	print("[1/4] 4-Resident 10-Building Town & Non-Hero Vacant Venue Management")
	var rec3: Dictionary = ValleyCharacterMakerScript.read_recipe(ValleyCharacterMakerScript.from_seed(303, true))
	var rec4: Dictionary = ValleyCharacterMakerScript.read_recipe(ValleyCharacterMakerScript.from_seed(404, true))
	var cr3: Dictionary = _k.create_resident("阿栗", rec3, "classic", "home_clover")
	var cr4: Dictionary = _k.create_resident("小葵", rec4, "classic", "home_clover")
	_assert(bool(cr3.get("ok", false)) and bool(cr4.get("ok", false)), "Created 3rd & 4th residents (4 total)", [cr3, cr4])
	var cid3 := String(cr3.get("char_id", ""))
	var cid4 := String(cr4.get("char_id", ""))
	_assert(_k.list_resident_ids().size() == 4, "Homestead has 4 permanent residents", _k.list_resident_ids())

	# Build 9 additional stage-1 player_home buildings (total = 10!):
	#   home_2: occupied by cid3 & cid4 (so 4 residents live in 2 occupied homes + partner cabin)
	#   home_3..home_10: 8 vacant buildings (diner, bookshop, workshop, + 5 vacant spaces)
	_k.tile_nav._ensure_synced()
	var sites := _find_buildable_stage1_sites(9, 4)
	_assert(sites.size() == 9, "Found 9 buildable stage-1 building sites across the island", sites.size())

	var built_hids: Array[String] = []
	var can_build_at_8 := false
	var can_build_at_9 := false
	var vmodal: IsleVillagerModal = _k.ui_root.villager_modal
	for i in range(sites.size()):
		var move_c := cid3 if i == 0 else ""
		var nm_i := ""
		if i == 0:
			nm_i = "西坡住宅"
		elif i == 2:
			nm_i = "海风书屋"
		elif i == 3:
			nm_i = "松木工坊"
		var br: Dictionary = _k.build_new_home_op(sites[i], 1, move_c, nm_i)
		_assert(bool(br.get("ok", false)), "Built player building #%d (total=%d)" % [i + 2, _k.list_player_home_ids().size()], br)
		if bool(br.get("ok", false)):
			built_hids.append(String(br.get("home_id", "")))
		var cur_cnt: int = (_k.list_player_home_ids() as Array).size()
		if cur_cnt == 8:
			can_build_at_8 = vmodal._can_build_new_home()
		elif cur_cnt == 9:
			can_build_at_9 = vmodal._can_build_new_home()

	_assert(can_build_at_8 and can_build_at_9, "IsleVillagerModal._can_build_new_home() remains true past 8 homes (MAX_PLAYER_HOMES=32)", [can_build_at_8, can_build_at_9])
	_assert(_k.list_player_home_ids().size() == 10, "Town now has 10 player_home buildings with only 4 residents", _k.list_player_home_ids().size())

	var home2_id := built_hids[0]
	var venue_diner_hid := built_hids[1]
	var venue_book_hid := built_hids[2]
	var venue_craft_hid := built_hids[3]

	# Move cid4 into home2 so occupied homes are home_clover (clover), home2 (cid3+cid4), partner_cabin (starter_uchi),
	# and all 8 buildings built_hids[1..8] are 100% vacant!
	var mv4: Dictionary = _k.session.commit_op("player", "move_cid4_home2", func() -> Dictionary:
		var st4: IsleResidentState = _k.residents.get_resident(cid4)
		st4.home_id = home2_id
		return {"ok": true}
	, "", {}, false, PackedStringArray(["residents"]))
	_assert(bool(mv4.get("ok", false)), "Assigned cid4 to occupied home2 alongside cid3")

	var vacant_cnt := 0
	for hid in _k.list_player_home_ids():
		if _k.homes.is_home_vacant(hid, _k.residents):
			vacant_cnt += 1
	_assert(vacant_cnt == 8, "Exactly 8 of 10 buildings are vacant non-residential spaces", vacant_cnt)

	# Switch control to non-hero cid3 and verify vacant building management + occupied privacy guard!
	_k.take_player_control(cid3)
	_assert(_k.can_actor_manage_home(cid3, venue_diner_hid), "Non-hero cid3 can manage vacant diner building")
	_assert(not _k.can_actor_manage_home(cid3, "home_clover"), "Non-hero cid3 CANNOT manage Clover's occupied home")

	# Verify outdoor world actions on vacant diner for cid3 include home_hub first & open_home_venue shortcut
	var diner_pl: Dictionary = _k.homes.get_home_placement(venue_diner_hid, _k.tile_map)
	var diner_cell := Vector2i(int(diner_pl.get("cx", 0)), int(diner_pl.get("cz", 0)))
	var diner_acts: Array[Dictionary] = _k.resolve_world_actions({
		"ok": true,
		"indoor": false,
		"cell": diner_cell,
		"pos": _k.tile_map.cell_center_world(diner_cell.x, diner_cell.y),
	}, false, cid3)
	var diner_kinds: Array[String] = []
	var venue_act: Dictionary = {}
	for da in diner_acts:
		var dk := String(da.get("kind", ""))
		diner_kinds.append(dk)
		if dk == "open_home_venue":
			venue_act = da
	_assert(not diner_acts.is_empty() and String(diner_acts[0].get("kind", "")) == "home_hub", "Non-self building primary action stays home_hub (1-click direct entry)", diner_kinds)
	_assert(not venue_act.is_empty(), "Vacant building menu exposes open_home_venue ('场所挂牌') for non-hero cid3", diner_kinds)

	# Open renovation modal on 'venue' tab via open_home_venue and have cid3 name & sign the diner!
	_k._execute_partner_world_action(cid3, venue_act)
	var rmodal: IsleHouseRenovationModal = _k.ui_root.renovation_modal
	_assert(rmodal.is_open and rmodal._tab == "venue" and rmodal._target_home_id == venue_diner_hid, "open_home_venue opens Renovation Modal directly on 'venue' tab for diner", [rmodal.is_open, rmodal._tab, rmodal._target_home_id])
	rmodal._venue_name_draft = "海风食肆"
	rmodal._venue_sign_mount = "wall"
	rmodal._venue_manager_cid = cid3
	rmodal._handle_button("venue_save", null)
	rmodal.close_modal()
	_k.ui_root.close_all_modals(true)

	var saved_diner_vn: Dictionary = _k.homes.get_home_venue(venue_diner_hid)
	_assert(
		_k.get_home_display_name(venue_diner_hid) == "海风食肆"
		and String(saved_diner_vn.get("sign_mount", "")) == "wall"
		and String(saved_diner_vn.get("manager_cid", "")) == cid3,
		"cid3 saved vacant diner name='海风食肆', sign_mount='wall', manager=cid3",
		{"name": _k.get_home_display_name(venue_diner_hid), "venue": saved_diner_vn}
	)

	# Sync world_props around diner & verify 3D VenueSignGroup + VenueManagerLamp ON indoors / OFF far away!
	var diner_acre := IsleTileMapScript.cell_to_acre(diner_cell.x, diner_cell.y)
	_k.world_props.set_camera_view_acre(diner_acre, 2, true)
	var diner_pid := String(diner_pl.get("id", ""))
	var diner_node: Node3D = _k.world_props._prop_nodes.get(diner_pid, null) as Node3D
	_assert(diner_node != null and diner_node.find_child("VenueSignGroup", true, false) != null, "3D VenueSignGroup rendered on 海风食肆")

	var act3: ValleyResidentActor = _k.get_resident_actor(cid3)
	var far_pos: Vector3 = _k.tile_map.cell_center_world(diner_cell.x, diner_cell.y) + Vector3(24.0, 0.0, 24.0)
	if act3 != null:
		act3.current_anchor_pos = far_pos
		act3.position = far_pos
	_k.world_props.sync_venue_and_stall_lamps_now()
	_assert(not _get_venue_lamp_lit_for_home(venue_diner_hid), "VenueManagerLamp is OFF when manager cid3 is far away")

	var ent3: Dictionary = _k.indoor_world.enter_home_for(_k, cid3, venue_diner_hid, "main", "front", true)
	_assert(bool(ent3.get("ok", false)), "Manager cid3 entered 海风食肆 indoors", ent3)
	_k.world_props.sync_venue_and_stall_lamps_now()
	_assert(_get_venue_lamp_lit_for_home(venue_diner_hid), "VenueManagerLamp lights ON when manager cid3 is inside 海风食肆")

	_k.indoor_world.exit_home_for(_k, cid3, true)
	if act3 != null:
		act3.current_anchor_pos = far_pos
		act3.position = far_pos
	_k.world_props.sync_venue_and_stall_lamps_now()
	_assert(not _get_venue_lamp_lit_for_home(venue_diner_hid), "VenueManagerLamp turns OFF after manager cid3 exits and walks away")

	# =========================================================================
	# [2/4] Phase 4C: Hobby-Driven Autonomous Vacant Venue Visit
	# =========================================================================
	print("[2/4] Phase 4C: Hobby-Driven Autonomous Vacant Venue Visit")
	var book_home: IsleHomeScript = _k.homes.get_home(venue_book_hid)
	var craft_home: IsleHomeScript = _k.homes.get_home(venue_craft_hid)
	var setup_venues_r: Dictionary = _k.session.commit_op("system", "p45_furnish_book_craft", func() -> Dictionary:
		(book_home.rooms["main"] as Dictionary)["items"] = [
			{"uid": "bk_shelf_1", "id": "furn_bookshelf", "x2": -4, "z2": -2, "rot": 0, "variant": "", "meta": {}},
			{"uid": "bk_chair_1", "id": "furn_wooden_chair", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
		]
		(craft_home.rooms["main"] as Dictionary)["items"] = [
			{"uid": "cr_wb_1", "id": "furn_diy_workbench", "x2": 0, "z2": -2, "rot": 0, "variant": "", "meta": {}},
		]
		var st4: IsleResidentState = _k.residents.get_resident(cid4)
		st4.hobbies = ["阅读"]
		return {"ok": true}
	)
	_assert(bool(setup_venues_r.get("ok", false)), "Furnished vacant bookshop & workshop and set cid4 hobby=['阅读']")
	_k.take_player_control("clover")
	# Behavior #1: Remote non-forced venue visit walks to SOUTH front door before entering!
	var book_door_c: Vector2i = _k.get_home_door_cell(venue_book_hid)
	var book_door_w: Vector3 = _k.tile_map.cell_center_world(book_door_c.x, book_door_c.y)
	var act4_v: ValleyResidentActor = _k.get_resident_actor(cid4)
	if act4_v != null:
		var far_book := book_door_w + Vector3(6.0, 0.0, 4.0)
		var fbc := IsleTileMapScript.world_to_cell(far_book.x, far_book.z)
		if _k.tile_map.in_bounds(fbc.x, fbc.y) and _k.tile_nav.is_walkable(fbc.x, fbc.y):
			var fbw: Vector3 = _k.tile_map.cell_center_world(fbc.x, fbc.y)
			act4_v.current_anchor_pos = fbw
			act4_v.position = fbw
			var vis4_walk: Dictionary = _k.personal_life.try_visit_matching_venue(_k, cid4, false)
			_assert(
				bool(vis4_walk.get("ok", false))
				and bool(vis4_walk.get("dispatched", false))
				and not _k.indoor_world.is_indoors(cid4),
				"Behavior #1: Remote autonomous venue visit (force=false) dispatches real walk to front door",
				vis4_walk
			)
			for _ws in range(420):
				if not _k.is_resident_moving(cid4):
					break
				_k.player_controller._process(1.0 / 30.0)
				act4_v._process(1.0 / 30.0)
			_assert(
				_k.indoor_world.is_in_home(cid4, venue_book_hid),
				"Behavior #1: cid4 enters vacant bookshop after walking to front door",
				_k.indoor_world.get_presence(cid4)
			)
			_k.indoor_world.exit_home_for(_k, cid4, true)
	var vis4: Dictionary = _k.personal_life.try_visit_matching_venue(_k, cid4, true)
	var pres4: Dictionary = _k.indoor_world.get_presence(cid4)
	_assert(
		bool(vis4.get("ok", false))
		and String(vis4.get("home_id", "")) == venue_book_hid
		and String(vis4.get("capability", "")) == "reading"
		and _k.indoor_world.is_in_home(cid4, venue_book_hid)
		and String(pres4.get("activity", "")) == "read",
		"cid4 autonomously entered vacant bookshop and sat down to read",
		{"vis": vis4, "presence": pres4}
	)
	_k.indoor_world.exit_home_for(_k, cid4, true)

	# =========================================================================
	# [3/4] Tray 4-Viewport uipx Audit & Stow Sale-Meta Stripping
	# =========================================================================
	print("[3/4] IsleCabinShelfTray 4-Viewport uipx Audit & Stow Meta Stripping")
	# Save a custom design for stall tray audit
	var px16 := PackedInt32Array()
	px16.resize(256)
	for pi in range(256):
		px16[pi] = (pi % 14) + 1
	var ds_r: Dictionary = _k.session.commit_op("player", "p45_seed_stall_design", func() -> Dictionary:
		return _k.designs.save_slot("", "s16", "果香鲜果招牌图", px16)
	)
	var stall_did := String(ds_r.get("id", ""))
	_assert(bool(ds_r.get("ok", false)) and not stall_did.is_empty(), "Created custom design for outdoor stall signboard")

	var tray: IsleCabinShelfTray = _k.ui_root.cabin_shelf_tray
	var viewports: Array[Vector2] = [
		Vector2(660, 414),
		Vector2(640, 360),
		Vector2(540, 360),
		Vector2(440, 276),
	]
	var res_opts: Array[Dictionary] = [{"cid": "", "label": "无"}]
	for rcid in _k.list_resident_ids():
		res_opts.append({"cid": rcid, "label": _k.get_resident_display_name(rcid)})

	var tray_ui_ok := true
	var tray_ui_errs: Array[String] = []
	for vp in viewports:
		# Pricing mode (listed consumable with 留位 + 下架 + 改价)
		tray.open_commerce_pricing_tray({
			"item_id": "dish_fruit_tart",
			"display_name": "鲜果酥皮水果派",
			"mode": "consumable",
			"price": 680,
			"suggested_price": 640,
			"pinned": true,
			"is_listed": true,
			"bound_cid": cid3,
		})
		tray.set_anchors_preset(Control.PRESET_TOP_LEFT)
		tray.position = Vector2.ZERO
		tray.size = vp
		tray._layout_dirty = true
		tray._compute_layout()
		M.truncation_audit_hits.clear()
		M.truncation_audit_tag = "tray_pricing_%dx%d" % [int(vp.x), int(vp.y)]
		M.truncation_audit_enabled = true
		tray.queue_redraw()
		await process_frame
		await process_frame
		M.truncation_audit_enabled = false
		var p_hits := M.truncation_audit_hits.duplicate()
		M.truncation_audit_hits.clear()
		var p_geom := _audit_tray_geometry(tray)
		if not p_hits.is_empty() or not bool(p_geom.get("ok", false)):
			tray_ui_ok = false
			tray_ui_errs.append("pricing@%dx%d hits=%s geom=%s" % [int(vp.x), int(vp.y), str(p_hits), str(p_geom)])

		# Stall mode (long name + design + manager)
		tray.open_stall_config_tray({
			"pid": "audit_stall",
			"item_id": "furn_open_market_stall",
			"name": "海风果香手作小摊",
			"sign_design_id": stall_did,
			"manager_cid": cid4,
			"designs": _k.designs,
			"residents": res_opts,
			"bound_cid": "clover",
		})
		tray.set_anchors_preset(Control.PRESET_TOP_LEFT)
		tray.position = Vector2.ZERO
		tray.size = vp
		tray._layout_dirty = true
		tray._compute_layout()
		M.truncation_audit_hits.clear()
		M.truncation_audit_tag = "tray_stall_%dx%d" % [int(vp.x), int(vp.y)]
		M.truncation_audit_enabled = true
		tray.queue_redraw()
		await process_frame
		await process_frame
		M.truncation_audit_enabled = false
		var s_hits := M.truncation_audit_hits.duplicate()
		M.truncation_audit_hits.clear()
		var s_geom := _audit_tray_geometry(tray)
		if not s_hits.is_empty() or not bool(s_geom.get("ok", false)):
			tray_ui_ok = false
			tray_ui_errs.append("stall@%dx%d hits=%s geom=%s" % [int(vp.x), int(vp.y), str(s_hits), str(s_geom)])

	tray.close_tray()
	_k.ui_root.close_all_modals(true)
	await process_frame
	_assert(tray_ui_ok, "IsleCabinShelfTray pricing & stall modes pass 4-viewport truncation & zero-overlap audit", tray_ui_errs)
	_assert(tray._stall_name_edit == null or not tray._stall_name_edit.visible, "Stall LineEdit cleanly hidden when tray closes")

	# Verify stowing a listed indoor item strips meta["sale"] cleanly (whether sent to home storage or pockets)!
	var tmp_h: IsleHomeScript = _k.homes.get_home(venue_craft_hid)
	var stow_test_r: Dictionary = _k.session.commit_op("player", "p45_stow_strip_test", func() -> Dictionary:
		(tmp_h.rooms["main"] as Dictionary)["items"].append({
			"uid": "stow_listed_1",
			"id": "dish_apple_jam",
			"x2": 2,
			"z2": 2,
			"rot": 0,
			"variant": "",
			"meta": {"sale": {"price": 320, "seller_cid": "clover", "pinned": true, "mode": "consumable"}},
		})
		return tmp_h.apply_interior_op({"kind": "stow", "room_id": "main", "uid": "stow_listed_1"}, _k.pockets, _k.db, Vector2i(99999, 99999), _k.tile_map)
	)
	var stowed_in_clean := false
	for st_item in tmp_h.storage_items:
		if String(st_item.get("id", "")) == "dish_apple_jam":
			var smd_st: Dictionary = st_item.get("meta", {}) as Dictionary if (st_item.get("meta") is Dictionary) else {}
			stowed_in_clean = not smd_st.has("sale") and not smd_st.has("stall") and not smd_st.has("for_sale") and not smd_st.has("sale_price")
			break
	if not stowed_in_clean:
		for si in range(_k.pockets.capacity):
			var sd: Dictionary = _k.pockets.get_slot(si) as Dictionary
			if String(sd.get("id", "")) == "dish_apple_jam":
				var smd: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
				stowed_in_clean = not smd.has("sale") and not smd.has("stall") and not smd.has("for_sale") and not smd.has("sale_price")
				break
	_assert(bool(stow_test_r.get("ok", false)) and stowed_in_clean, "Stowing listed indoor item strips all sale/stall metadata", stow_test_r)

	# Verify stowing a listed outdoor item back to pockets strips meta["sale"] & meta["stall"] cleanly!
	var tmp_out_cell := _find_reachable_stall_cell()
	var stow_out_r: Dictionary = _k.session.commit_op("player", "p45_outdoor_stow_strip_test", func() -> Dictionary:
		var added_ok: bool = _k.tile_map.add_placement({
			"id": "p45_tmp_out_stow",
			"kind": "furniture",
			"item_id": "furn_wood_signpost",
			"def_id": "furn_wood_signpost",
			"cx": tmp_out_cell.x,
			"cz": tmp_out_cell.y,
			"w": 1,
			"h": 1,
			"rot": 0,
			"blocking": true,
			"variant": "",
			"meta": {
				"sale": {"price": 420, "seller_cid": "clover", "pinned": false, "mode": "sample"},
				"stall": {"name": "临时小牌", "manager_cid": "clover", "sign_design_id": ""},
			},
		})
		if not added_ok:
			return {"ok": false, "reason": "add_tmp_out_failed"}
		return _k.trees.pickup_placed_furniture("p45_tmp_out_stow", _k.tile_map, _k.pockets, _k.db, _k.home)
	)
	var stowed_out_clean := false
	for si2 in range(_k.pockets.capacity):
		var sd2: Dictionary = _k.pockets.get_slot(si2) as Dictionary
		if String(sd2.get("id", "")) == "furn_wood_signpost":
			var smd2: Dictionary = sd2.get("meta", {}) as Dictionary if (sd2.get("meta") is Dictionary) else {}
			stowed_out_clean = not smd2.has("sale") and not smd2.has("stall") and not smd2.has("for_sale") and not smd2.has("sale_price")
			break
	_assert(bool(stow_out_r.get("ok", false)) and stowed_out_clean, "Stowing listed outdoor signboard back to pockets strips all sale/stall metadata", stow_out_r)

	# =========================================================================
	# [4/4] Full End-to-End Commerce, Privacy Redline, Auto-Restock & Tourists
	# =========================================================================
	print("[4/4] Full Commerce Loop: Privacy Bait, Absent Sales, Auto-Restock, Resident Buy & Dock Departure")
	var diner_home: IsleHomeScript = _k.homes.get_home(venue_diner_hid)
	var stall_cell := _find_reachable_stall_cell()
	_assert(stall_cell.x >= 0, "Found dock-reachable grass cell near plaza for outdoor stall", stall_cell)

	var stall_pid := "p45_market_stall"
	var stall_fruit_pid := "p45_stall_apple"
	var setup_comm_r: Dictionary = _k.session.commit_op("system", "p45_setup_commerce_scene", func() -> Dictionary:
		# A. Privacy Redline Bait inside OCCUPIED home_clover (Clover lives here!)
		(hero_home.rooms["main"] as Dictionary)["items"] = [
			{"uid": "bait_tbl", "id": "furn_dining_table", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			{"uid": "bait_chr", "id": "furn_wooden_chair", "x2": 2, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			{
				"uid": "bait_dish",
				"id": "dish_fruit_tart",
				"x2": 0,
				"z2": 0,
				"rot": 0,
				"variant": "",
				"meta": {"sale": {"price": 500, "seller_cid": "clover", "pinned": true, "mode": "consumable"}},
			},
		]
		# B. Vacant Diner "海风食肆" table + chair + dish (listed via tray below!) + 2nd unlocked dish in shared fridge
		(diner_home.rooms["main"] as Dictionary)["items"] = [
			{"uid": "dn_tbl", "id": "furn_dining_table", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			{"uid": "dn_chr", "id": "furn_wooden_chair", "x2": 2, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			{"uid": "dn_dish", "id": "dish_fruit_tart", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
		]
		diner_home.fridge_items.append({
			"id": "dish_fruit_tart",
			"qty": 1,
			"durability": -1,
			"variant": "",
			"meta": {},
		})
		# C. Outdoor Market Stall + fruit sitting on stall surface
		var ok_st: bool = _k.tile_map.add_placement({
			"id": stall_pid,
			"kind": "furniture",
			"item_id": "furn_open_market_stall",
			"def_id": "furn_open_market_stall",
			"cx": stall_cell.x,
			"cz": stall_cell.y,
			"w": 2,
			"h": 1,
			"rot": 0,
			"blocking": true,
			"variant": "",
			"meta": {},
		})
		if not ok_st:
			return {"ok": false, "reason": "add_stall_failed"}
		var ok_fr: bool = _k.tile_map.add_placement({
			"id": stall_fruit_pid,
			"kind": "furniture",
			"item_id": "fruit_apple",
			"def_id": "fruit_apple",
			"cx": stall_cell.x,
			"cz": stall_cell.y,
			"w": 1,
			"h": 1,
			"rot": 0,
			"blocking": false,
			"variant": "",
			"meta": {
				"host_pid": stall_pid,
				"surface_slot": 0,
				"local_offset": [-0.8, 1.0, 0.0],
			},
		})
		if not ok_fr:
			return {"ok": false, "reason": "add_stall_fruit_failed"}
		return {"ok": true}
	)
	_assert(bool(setup_comm_r.get("ok", false)), "Placed privacy-bait dish, vacant diner dish + fridge backup, and outdoor stall + fruit", setup_comm_r)
	_k.tile_nav._ensure_synced()

	# List diner dish at 680 G (pinned=true) through real kernel commerce pricing tray flow as cid3!
	_k.take_player_control(cid3)
	var op_pr_in: Dictionary = _k._execute_commerce_action(cid3, {
		"kind": "commerce_price_item",
		"scope": "indoor",
		"home_id": venue_diner_hid,
		"room_id": "main",
		"uid": "dn_dish",
	})
	_assert(bool(op_pr_in.get("ok", false)) and tray.is_open and tray.get_tray_mode() == "pricing", "Opened pricing tray for diner dish")
	tray._pricing_price = 680
	tray._pricing_pinned = true
	tray._confirm_pricing()
	_k.ui_root.close_all_modals(true)

	# Configure outdoor stall "果香小摊" with manager cid4 through real stall config tray flow!
	_k.take_player_control("clover")
	var op_st_cfg: Dictionary = _k._execute_commerce_action("clover", {
		"kind": "commerce_config_stall",
		"pid": stall_pid,
	})
	_assert(bool(op_st_cfg.get("ok", false)) and tray.is_open and tray.get_tray_mode() == "stall", "Opened stall config tray for outdoor market stall")
	tray._stall_name = "果香小摊"
	tray._stall_manager_cid = cid4
	tray._stall_design_id = stall_did
	if tray._stall_name_edit != null:
		tray._stall_name_edit.text = "果香小摊"
	tray._save_stall_config()
	_k.ui_root.close_all_modals(true)

	# List outdoor fruit at 260 G (pinned=true) through real pricing tray flow!
	var op_pr_out: Dictionary = _k._execute_commerce_action("clover", {
		"kind": "commerce_price_item",
		"scope": "outdoor",
		"pid": stall_fruit_pid,
	})
	_assert(bool(op_pr_out.get("ok", false)) and tray.is_open and tray.get_tray_mode() == "pricing", "Opened pricing tray for outdoor stall fruit")
	tray._pricing_price = 260
	tray._pricing_pinned = true
	tray._confirm_pricing()
	_k.ui_root.close_all_modals(true)

	# Ensure stall prop is spawned in world_props so we can inspect StallManagerLamp
	var stall_acre := IsleTileMapScript.cell_to_acre(stall_cell.x, stall_cell.y)
	_k.world_props.sync_active_props(stall_acre, 1, true)

	# Move BOTH managers (cid3 & cid4) far away -> both lamps MUST be OFF, yet sales MUST still work!
	var act4: ValleyResidentActor = _k.get_resident_actor(cid4)
	var stall_w: Vector3 = _k.tile_map.cell_center_world(stall_cell.x, stall_cell.y)
	var far_away_w := Vector3(stall_w.x + 28.0, stall_w.y, stall_w.z - 28.0)
	if act3 != null:
		act3.current_anchor_pos = far_away_w
		act3.position = far_away_w
	if act4 != null:
		act4.current_anchor_pos = far_away_w
		act4.position = far_away_w
	_k.world_props.sync_venue_and_stall_lamps_now()
	_assert(not _get_venue_lamp_lit_for_home(venue_diner_hid), "Diner VenueManagerLamp is OFF while cid3 is away")
	_assert(not _get_stall_lamp_lit_for_pid(stall_pid), "Stall StallManagerLamp is OFF while cid4 is away")

	var wl3: IsleWallet = _k.get_resident_wallet(cid3)
	var wl4: IsleWallet = _k.get_resident_wallet(cid4)
	var wl3_before := wl3.pocket_bells + wl3.abd_bells
	var wl4_before := wl4.pocket_bells + wl4.abd_bells

	# Verify occupied homes are strictly closed to tourists
	_assert(not _k.island_tourists.is_venue_open_to_tourists(_k, "home_clover"), "Occupied home_clover is strictly CLOSED to dock tourists")
	_assert(not _k.island_tourists.is_venue_open_to_tourists(_k, home2_id), "Occupied home2 is strictly CLOSED to dock tourists")
	_assert(_k.island_tourists.is_venue_open_to_tourists(_k, venue_diner_hid), "Vacant diner 海风食肆 is OPEN to dock tourists")

	# Spawn 3 dock tourists with 2800 G budget each & advance real simulation loop!
	var tids: Array[String] = _k.island_tourists.spawn_arrival_batch_now(_k, 3, 2800)
	_assert(tids.size() == 3 and _k.island_tourists.get_active_count() == 3, "Spawned 3 dock tourists at island pier", tids)

	var bubble_prose_violations := 0
	var both_sold := false
	for step_i in range(900):
		_step_tourists_sim(0.25)
		for tid in _k.island_tourists.get_active_tourist_ids():
			var tr: Dictionary = _k.island_tourists._tourists.get(tid, {}) as Dictionary
			var tact: ValleyResidentActor = tr.get("actor", null) as ValleyResidentActor
			if tact != null and is_instance_valid(tact):
				var btxt := String(tact.active_bubble_info.get("full_text", ""))
				if not btxt.is_empty():
					bubble_prose_violations += 1
		var d_sold := diner_home.find_room_item("main", "dn_dish").is_empty()
		var s_sold: bool = not (_k.tile_map.placements as Dictionary).has(stall_fruit_pid)
		if d_sold and s_sold:
			both_sold = true
			break
		if step_i % 60 == 0:
			await process_frame

	_assert(both_sold, "Dock tourists walked from pier and purchased BOTH vacant diner dish (680 G) & outdoor stall fruit (260 G)", {
		"diner_remaining": not diner_home.find_room_item("main", "dn_dish").is_empty(),
		"stall_remaining": _k.tile_map.placements.has(stall_fruit_pid),
		"purchases": _k.island_tourists.total_purchases_count,
		"revenue": _k.island_tourists.total_revenue_bells,
	})
	_assert(_k.island_tourists.residential_entry_violations == 0, "Zero residential_entry_violations across tourist run", _k.island_tourists.residential_entry_violations)
	_assert(bubble_prose_violations == 0, "All tourist bubbles strictly symbol-only (full_text == '')", bubble_prose_violations)

	var visited_res_home := false
	for tid in tids:
		var snap: Dictionary = _k.island_tourists.get_tourist_snapshot(tid)
		var vlist: Array = snap.get("visited_venues", []) as Array
		if vlist.has("home_clover") or vlist.has(home2_id) or vlist.has(IsleHomesStoreScript.PARTNER_CABIN_ID):
			visited_res_home = true
	_assert(not visited_res_home, "No tourist visited_venues ever includes any occupied residential building")
	_assert(not hero_home.find_room_item("main", "bait_dish").is_empty(), "Occupied home_clover privacy-bait dish is 100% untouched!")

	var wl3_after_tourists := wl3.pocket_bells + wl3.abd_bells
	var wl4_after_tourists := wl4.pocket_bells + wl4.abd_bells
	_assert(wl3_after_tourists == wl3_before + 680, "Absent diner manager cid3 credited exact +680 G", [wl3_before, wl3_after_tourists])
	_assert(wl4_after_tourists == wl4_before + 260, "Absent stall manager cid4 credited exact +260 G", [wl4_before, wl4_after_tourists])

	var in_pins: Array[Dictionary] = IslePlayerCommerceScript.get_sold_out_pins(_k.tile_map, "indoor", venue_diner_hid)
	var out_pins: Array[Dictionary] = IslePlayerCommerceScript.get_sold_out_pins(_k.tile_map, "outdoor", "")
	_assert(in_pins.size() == 1 and int(in_pins[0].get("price", 0)) == 680, "Indoor diner generated pinned sold_out_pin preserving 680 G", in_pins)
	_assert(out_pins.size() == 1 and int(out_pins[0].get("price", 0)) == 260, "Outdoor stall generated pinned sold_out_pin preserving 260 G", out_pins)

	# Manager cid3 ('经营') auto-tends diner: enters diner (lamp ON!) & restocks dish from shared fridge at 680 G pinned=true!
	_k.release_player_control()
	var set_duty_r: Dictionary = _k.session.commit_op("player", "p45_set_cid3_commerce_duty", func() -> Dictionary:
		var st3: IsleResidentState = _k.residents.get_resident(cid3)
		st3.duties = ["经营"]
		return {"ok": true}
	, "", {}, false, PackedStringArray(["residents"]))
	_assert(bool(set_duty_r.get("ok", false)), "Assigned '经营' duty to cid3")

	var tend_r: Dictionary = _k.personal_life._run_duty_commerce(_k, cid3, true)
	_assert(bool(tend_r.get("ok", false)) and int(tend_r.get("restocked_count", 0)) >= 1, "Manager cid3 auto-restocked diner via _run_duty_commerce", tend_r)
	_assert(_k.indoor_world.is_in_home(cid3, venue_diner_hid), "Manager cid3 entered 海风食肆 while tending")
	_k.world_props.sync_venue_and_stall_lamps_now()
	_assert(_get_venue_lamp_lit_for_home(venue_diner_hid), "VenueManagerLamp turns ON when cid3 enters 海风食肆 to restock")

	var diner_after_restock: Dictionary = IslePlayerCommerceScript.collect_venue_listings(venue_diner_hid, _k.homes, _k.tile_map, _k.db)
	var r_list: Array = diner_after_restock.get("listings", []) as Array
	var restocked_uid := ""
	var restocked_price := 0
	var restocked_pinned := false
	for lv in r_list:
		var ld := lv as Dictionary
		if String(ld.get("item_id", "")) == "dish_fruit_tart":
			restocked_uid = String(ld.get("uid", ""))
			restocked_price = int(ld.get("price", 0))
			restocked_pinned = bool(ld.get("pinned", false))
			break
	_assert(
		not restocked_uid.is_empty() and restocked_price == 680 and restocked_pinned,
		"Restocked dish restored onto diner table at exact 680 G with pinned == true",
		{"uid": restocked_uid, "price": restocked_price, "pinned": restocked_pinned, "fridge_left": diner_home.fridge_items.size()}
	)
	_assert(IslePlayerCommerceScript.get_sold_out_pins(_k.tile_map, "indoor", venue_diner_hid).is_empty(), "Consumed indoor sold_out_pin cleared after restock")

	# P1-09 & Behavior #2: Full indoor shop (0 pins) must NOT starve sold-out outdoor stall;
	# and non-immediate outdoor stall restock NEVER teleports when unreachable or far!
	_k.personal_life.reset_runtime()
	_k.indoor_world.exit_home_for(_k, cid3, true)
	# Seed 1 apple in shared fridge so outdoor stall pin can be restocked
	diner_home.fridge_items.append({"id": "fruit_apple", "qty": 1, "durability": -1, "variant": "", "meta": {}})
	# Clear stall manager so cid3 (who manages full diner AND has '经营' duty) evaluates both full diner and sold-out outdoor stall!
	_k.session.commit_op("player", "p45_unassign_stall_mgr_for_p109", func() -> Dictionary:
		var spd_u: Dictionary = (_k.tile_map.placements[stall_pid] as Dictionary).duplicate(true)
		var smd_u: Dictionary = (spd_u.get("meta", {}) as Dictionary).duplicate(true)
		var st_u: Dictionary = (smd_u.get("stall", {}) as Dictionary).duplicate(true)
		st_u["manager_cid"] = ""
		smd_u["stall"] = st_u
		spd_u["meta"] = smd_u
		_k.tile_map.update_placement(stall_pid, spd_u)
		return {"ok": true}
	, "", {}, false, PackedStringArray(["tile_map"]))
	# Place cid3 on a dock-reachable walkable cell > 4.5m from outdoor stall -> non-immediate must prioritize
	# sold-out outdoor stall over full indoor diner AND dispatch a real walk (never teleport-restock!)
	var stall_start_w: Vector3 = _k.tile_map.cell_center_world(_k.tile_map.get_plaza_origin().x, _k.tile_map.get_plaza_origin().y)
	for sr_z in range(16, IsleTileMapScript.HEIGHT - 16, 2):
		var found_sw := false
		for sr_x in range(16, IsleTileMapScript.WIDTH - 16, 2):
			if not _k.tile_nav.is_walkable(sr_x, sr_z):
				continue
			var sw_cand: Vector3 = _k.tile_map.cell_center_world(sr_x, sr_z)
			var sd_m: float = Vector2(sw_cand.x - stall_w.x, sw_cand.z - stall_w.z).length()
			if sd_m >= 5.0 and sd_m <= 16.0:
				var adj_st := Vector2i(stall_cell.x, stall_cell.y + 1)
				if _k.tile_nav.is_walkable(adj_st.x, adj_st.y):
					var pr_st: Dictionary = _k.tile_nav.find_path_world(sw_cand, _k.tile_map.cell_center_world(adj_st.x, adj_st.y), false, true) as Dictionary
					if bool(pr_st.get("ok", false)):
						stall_start_w = sw_cand
						found_sw = true
						break
		if found_sw:
			break
	if act3 != null:
		act3.current_anchor_pos = stall_start_w
		act3.position = stall_start_w
	var prio_r: Dictionary = _k.personal_life._run_duty_commerce(_k, cid3, false)
	_assert(
		bool(prio_r.get("ok", false))
		and String(prio_r.get("sub_kind", "")) == "tend_stall:" + stall_pid
		and bool(prio_r.get("dispatched", false))
		and IslePlayerCommerceScript.get_sold_out_pins(_k.tile_map, "outdoor", "").size() == 1,
		"P1-09: Full indoor diner does NOT starve sold-out outdoor stall, and non-immediate restock walks instead of teleporting",
		prio_r
	)
	if _k.player_controller != null:
		var mv3 = _k.player_controller.get_mover(cid3)
		if mv3 != null:
			mv3.cancel_click_walk(true, "p45_cleanup")
	# Also verify unreachable position NEVER falls back to teleport-restocking the outdoor stall!
	_k.personal_life.reset_runtime()
	if act3 != null:
		act3.current_anchor_pos = Vector3(-999.0, 0.0, -999.0)
		act3.position = Vector3(-999.0, 0.0, -999.0)
	_k.personal_life._run_duty_commerce(_k, cid3, false)
	_assert(
		IslePlayerCommerceScript.get_sold_out_pins(_k.tile_map, "outdoor", "").size() == 1,
		"P1-09: Unreachable outdoor stall NEVER falls back to remote teleport restock"
	)
	if _k.indoor_world.is_indoors(cid3):
		_k.indoor_world.exit_home_for(_k, cid3, true)
	if act3 != null:
		act3.current_anchor_pos = stall_start_w
		act3.position = stall_start_w
	# Restore cid4 as stall manager for downstream assertions
	_k.session.commit_op("player", "p45_restore_stall_mgr", func() -> Dictionary:
		var spd_r: Dictionary = (_k.tile_map.placements[stall_pid] as Dictionary).duplicate(true)
		var smd_r: Dictionary = (spd_r.get("meta", {}) as Dictionary).duplicate(true)
		var st_r: Dictionary = (smd_r.get("stall", {}) as Dictionary).duplicate(true)
		st_r["manager_cid"] = cid4
		smd_r["stall"] = st_r
		spd_r["meta"] = smd_r
		_k.tile_map.update_placement(stall_pid, spd_r)
		return {"ok": true}
	, "", {}, false, PackedStringArray(["tile_map"]))

	# Resident-to-resident in-venue purchase: cid4 enters 海风食肆 and buys restocked dish via commerce_buy_item!
	_k.session.commit_op("system", "p45_fund_cid4", func() -> Dictionary:
		wl4.credit_bells(1200, true)
		return {"ok": true}
	, "", {}, false, PackedStringArray(["residents"]))
	_k.take_player_control(cid4)
	var ent4: Dictionary = _k.indoor_world.enter_home_for(_k, cid4, venue_diner_hid, "main", "front", true)
	_assert(bool(ent4.get("ok", false)), "Resident cid4 entered 海风食肆", ent4)
	_k.set_view_resident(cid4, true)
	await process_frame

	var restocked_ent: Dictionary = _k.interior_stage.get_furniture_entry(restocked_uid) as Dictionary
	var in_acts4: Array[Dictionary] = _k.resolve_world_actions({
		"ok": true,
		"indoor": true,
		"pos": restocked_ent.get("world_pos", Vector3.ZERO) as Vector3,
	}, false, cid4)
	var buy_act4: Dictionary = {}
	for ia in in_acts4:
		if String(ia.get("kind", "")) == "commerce_buy_item":
			buy_act4 = ia
			break
	_assert(not buy_act4.is_empty(), "Indoor actions on restocked dish expose commerce_buy_item for resident cid4", in_acts4)

	var pk4: IslePockets = _k.get_resident_pockets(cid4)
	var cid4_tart_before := pk4.count_item("dish_fruit_tart")
	var wl4_pre_buy := wl4.pocket_bells + wl4.abd_bells
	var wl3_pre_buy := wl3.pocket_bells + wl3.abd_bells

	_k._dispatch_rimworld_action(buy_act4)
	var wl4_post_buy := wl4.pocket_bells + wl4.abd_bells
	var wl3_post_buy := wl3.pocket_bells + wl3.abd_bells
	_assert(wl4_post_buy == wl4_pre_buy - 680, "Resident cid4 personal wallet debited exact -680 G", [wl4_pre_buy, wl4_post_buy])
	_assert(wl3_post_buy == wl3_pre_buy + 680, "Venue manager cid3 personal wallet credited exact +680 G", [wl3_pre_buy, wl3_post_buy])
	_assert(pk4.count_item("dish_fruit_tart") == cid4_tart_before + 1, "Purchased dish delivered to cid4 pockets", [cid4_tart_before, pk4.count_item("dish_fruit_tart")])

	# Exit cid4 outdoors and expire/depart all 3 tourists back to dock!
	_k.indoor_world.exit_home_for(_k, cid4, true)
	for tid in tids:
		_k.island_tourists.force_depart_tourist(_k, tid)
	for _dep_i in range(600):
		_step_tourists_sim(0.25)
		if _k.island_tourists.get_active_count() == 0:
			break
	_assert(
		_k.island_tourists.get_active_count() == 0 and _k.island_tourists.total_departed_count == 3,
		"All 3 dock tourists walked back to pier and departed cleanly",
		{"active": _k.island_tourists.get_active_count(), "departed": _k.island_tourists.total_departed_count}
	)

	# =========================================================================
	# [5/5] Cross-System Seam Regressions (Table Pins, Undo, Escrow, Multi-Home Overflow)
	# =========================================================================
	print("[5/5] Cross-System Seam Regressions")
	const OutdoorHistoryScript = preload("res://scripts/isle/activities/isle_outdoor_history.gd")
	const DayRolloverScript = preload("res://scripts/isle/world/isle_day_rollover.gd")

	# 5A-1: Indoor host table move & stow after tabletop item sold out (pin moves with table, clears on stow)
	var diner_h: IsleHomeScript = _k.homes.get_home(venue_diner_hid)
	var tbl_uid := ""
	if diner_h != null and diner_h.rooms.has("main"):
		for rit_v in ((diner_h.rooms["main"] as Dictionary).get("items", []) as Array):
			if rit_v is Dictionary and String((rit_v as Dictionary).get("id", "")) == "furn_dining_table":
				tbl_uid = String((rit_v as Dictionary).get("uid", ""))
				break
	if not tbl_uid.is_empty():
		var tbl_it0: Dictionary = diner_h.find_room_item("main", tbl_uid)
		var tx0 := int(tbl_it0.get("x2", 8))
		var tz0 := int(tbl_it0.get("z2", 8))
		# Inject a sold-out pin hosted on tbl_uid (tabletop is currently empty or sold out)
		IslePlayerCommerceScript._append_sold_out_pin(_k.tile_map, {
			"pin_id": "pin_in_tbl_test",
			"scope": "indoor",
			"home_id": venue_diner_hid,
			"room_id": "main",
			"x2": tx0,
			"z2": tz0,
			"rot": 0,
			"host_uid": tbl_uid,
			"item_id": "fruit_apple",
			"variant": "",
			"dish_dna": "",
			"price": 120,
			"seller_cid": cid3,
		})
		# Remove any live surface children on tbl_uid first so stow tests pure empty-table with sold-out pin
		var r_main_items: Array = (diner_h.rooms["main"] as Dictionary).get("items", []) as Array
		var t_idx := diner_h._find_room_item_index(r_main_items, tbl_uid)
		var s_idxs := IsleHomeScript.surface_indices(r_main_items, t_idx, _k.db)
		s_idxs.sort()
		for s_ri in range(s_idxs.size() - 1, -1, -1):
			r_main_items.remove_at(s_idxs[s_ri])
		(diner_h.rooms["main"] as Dictionary)["items"] = r_main_items

		var mv_dx := 0
		var mv_dz := 0
		var mv_tbl: Dictionary = {"ok": false}
		for cand_off in [Vector2i(0, 4), Vector2i(0, -4), Vector2i(4, 0), Vector2i(-4, 0), Vector2i(4, 4), Vector2i(-4, -4)]:
			var try_mv := diner_h.apply_interior_op({"kind": "move", "room_id": "main", "uid": tbl_uid, "x2": tx0 + cand_off.x, "z2": tz0 + cand_off.y, "rot": 0}, pk4, _k.db, Vector2i(99999, 99999), _k.tile_map)
			if bool(try_mv.get("ok", false)):
				mv_tbl = try_mv
				mv_dx = cand_off.x
				mv_dz = cand_off.y
				break
		_assert(bool(mv_tbl.get("ok", false)), "Moved indoor host table with sold-out pin", mv_tbl)
		var pins_after_mv := IslePlayerCommerceScript.get_sold_out_pins(_k.tile_map, "indoor", venue_diner_hid)
		var moved_pin_x2 := -999
		var moved_pin_z2 := -999
		for pmv in pins_after_mv:
			if String(pmv.get("pin_id", "")) == "pin_in_tbl_test":
				moved_pin_x2 = int(pmv.get("x2", -999))
				moved_pin_z2 = int(pmv.get("z2", -999))
		_assert(moved_pin_x2 == tx0 + mv_dx and moved_pin_z2 == tz0 + mv_dz, "Indoor sold-out pin relocated alongside moved host table", [moved_pin_x2, moved_pin_z2])

		var st_tbl := diner_h.apply_interior_op({"kind": "stow", "room_id": "main", "uid": tbl_uid}, pk4, _k.db, Vector2i(99999, 99999), _k.tile_map)
		_assert(bool(st_tbl.get("ok", false)), "Stowed indoor host table after tabletop item sold out", st_tbl)
		var pins_after_st := IslePlayerCommerceScript.get_sold_out_pins(_k.tile_map, "indoor", venue_diner_hid)
		var orphan_in_found := false
		for pst in pins_after_st:
			if String(pst.get("pin_id", "")) == "pin_in_tbl_test":
				orphan_in_found = true
		_assert(not orphan_in_found, "Stowing indoor host table clears sold-out pin on empty tabletop")

	# 5A-2: Outdoor host stall stow clears sold-out pin & OutdoorHistory Undo/Redo restores commerce_v1
	if _k.tile_map.placements.has(stall_pid):
		# Clear live children on stall_pid so only a sold_out_pin hosted on stall_pid remains
		for ch_st in (_k.trees.Layout.children(_k.tile_map, stall_pid) as Array):
			if ch_st is Dictionary:
				_k.tile_map.remove_placement(String((ch_st as Dictionary).get("id", "")))
		var st_pd_cur := _k.tile_map.placements[stall_pid] as Dictionary
		IslePlayerCommerceScript._append_sold_out_pin(_k.tile_map, {
			"pin_id": "pin_out_stall_test",
			"scope": "outdoor",
			"cx": int(st_pd_cur.get("cx", 0)),
			"cz": int(st_pd_cur.get("cz", 0)),
			"rot": 0,
			"host_pid": stall_pid,
			"surface_slot": 0,
			"local_offset": [0.0, 1.0, 0.0],
			"item_id": "fruit_apple",
			"variant": "",
			"dish_dna": "",
			"price": 150,
			"seller_cid": cid4,
		})
		var pk_hero: IslePockets = _k.get_resident_pockets("clover")
		for psi in range(pk_hero.slots.size()):
			var psd: Dictionary = pk_hero.get_slot(psi)
			if not psd.is_empty():
				pk_hero.remove_slot(psi, maxi(1, int(psd.get("qty", 1))))
		var hist_before: Dictionary = OutdoorHistoryScript.capture(_k.tile_map, pk_hero, hero_home)
		var stow_st_r: Dictionary = _k.trees.pickup_placed_furniture(stall_pid, _k.tile_map, pk_hero, _k.db, hero_home)
		_assert(bool(stow_st_r.get("ok", false)), "Stowed outdoor host stall with empty tabletop & sold-out pin", stow_st_r)
		var hist_rec := OutdoorHistoryScript.delta(hist_before, OutdoorHistoryScript.capture(_k.tile_map, pk_hero, hero_home))
		var out_pins_stowed := IslePlayerCommerceScript.get_sold_out_pins(_k.tile_map, "outdoor", "")
		var found_out_pin := false
		for op_s in out_pins_stowed:
			if String(op_s.get("pin_id", "")) == "pin_out_stall_test":
				found_out_pin = true
		_assert(not found_out_pin, "Stowing outdoor host stall clears hosted sold-out pin")

		var undo_r := OutdoorHistoryScript.replay(hist_rec, false, _k.tile_map, pk_hero, hero_home, [], _k.autonomy)
		_assert(bool(undo_r.get("ok", false)), "OutdoorHistory Undo succeeded after stowing stall", undo_r)
		var out_pins_undone := IslePlayerCommerceScript.get_sold_out_pins(_k.tile_map, "outdoor", "")
		var restored_out_pin := false
		for op_u in out_pins_undone:
			if String(op_u.get("pin_id", "")) == "pin_out_stall_test":
				restored_out_pin = true
		_assert(restored_out_pin and _k.tile_map.placements.has(stall_pid), "OutdoorHistory Undo restores both stall placement and sold-out pin in commerce_v1")

	# 5B: Renovation escrow strips stale sale tags & prunes removed-room sold-out pins
	if diner_h != null and diner_h.renovation != null:
		diner_h.renovation._pack_to_escrow({}, {
			"id": "furn_wood_chair",
			"uid": "rf_esc_test",
			"variant": "",
			"durability": 0,
			"meta": {"sale": {"price": 300, "seller_cid": cid3, "pinned": false, "mode": "consumable"}},
		}, "left", "room_removed")
		var esc_last: Dictionary = diner_h.renovation.temp_escrow_items.back() as Dictionary
		var esc_meta: Dictionary = esc_last.get("meta", {}) as Dictionary
		_assert(not esc_meta.has("sale"), "Renovation _pack_to_escrow strips stale sale price tag metadata", esc_meta)
		IslePlayerCommerceScript._append_sold_out_pin(_k.tile_map, {
			"pin_id": "pin_removed_room",
			"scope": "indoor",
			"home_id": venue_diner_hid,
			"room_id": "upstairs",
			"x2": 4,
			"z2": 4,
			"rot": 0,
			"host_uid": "",
			"item_id": "fruit_apple",
			"variant": "",
			"dish_dna": "",
			"price": 100,
			"seller_cid": cid3,
		})
		IslePlayerCommerceScript.prune_invalid_indoor_pins_for_home(_k.tile_map, venue_diner_hid, diner_h, _k.db)
		var pruned_ok := true
		for p_pr in IslePlayerCommerceScript.get_sold_out_pins(_k.tile_map, "indoor", venue_diner_hid):
			if String(p_pr.get("pin_id", "")) == "pin_removed_room":
				pruned_ok = false
		_assert(pruned_ok, "prune_invalid_indoor_pins_for_home removes pins in deleted/locked rooms")

	# 5C: Secondary home migration_overflow mails back on M3 bootstrap / day rollover
	var sec_home: IsleHomeScript = _k.homes.get_home(home2_id)
	if sec_home != null:
		sec_home.migration_overflow.append({
			"id": "furn_wood_chair",
			"qty": 1,
			"variant": "",
			"meta": {"deposited_by": cid3},
			"durability": -1,
		})
		var m3_b: Dictionary = _k._m3_bundle()
		var pend_tasks := DayRolloverScript.pending_m3_bootstrap(m3_b)
		_assert(pend_tasks.has("migration_overflow"), "pending_m3_bootstrap detects migration_overflow on secondary player home", pend_tasks)
		DayRolloverScript.ensure_m3_bootstrap(_k.clock, _k.db, _k.session.world_seed, m3_b, _k.tile_map)
		var latest_mail: Dictionary = _k.mailbox.letters[0] as Dictionary if not _k.mailbox.letters.is_empty() else {}
		var att_mail: Dictionary = latest_mail.get("attachment", {}) as Dictionary
		var att_meta: Dictionary = att_mail.get("meta", {}) as Dictionary if (att_mail.get("meta") is Dictionary) else {}
		_assert(
			sec_home.migration_overflow.is_empty() and String(att_mail.get("item_id", "")) == "furn_wood_chair" and not att_meta.has("deposited_by"),
			"Secondary home migration_overflow drained to mailbox with internal deposited_by stripped",
			latest_mail
		)

	# 5D: Stall manager _execute_tend_outdoor_stall never crafts missing pin stock for unrelated far pins
	IslePlayerCommerceScript._append_sold_out_pin(_k.tile_map, {
		"pin_id": "pin_far_unrelated",
		"scope": "outdoor",
		"cx": 16,
		"cz": 16,
		"rot": 0,
		"host_pid": "",
		"surface_slot": -1,
		"item_id": "furn_wood_signpost",
		"variant": "",
		"dish_dna": "",
		"price": 500,
		"seller_cid": "clover",
	})
	if not _k.diy.learned_recipes.has("diy_wood_signpost"):
		_k.diy.learned_recipes.append("diy_wood_signpost")
	hero_home._append_or_merge_storage("mat_wood", 20, -1, "", {}, _k.db)
	var sign_stock_before := IslePlayerCommerceScript.count_shared_sellable_stock(_k.homes, "furn_wood_signpost", "", "", false)
	_k.personal_life._execute_tend_outdoor_stall(_k, cid4, stall_pid, true)
	var sign_stock_after := IslePlayerCommerceScript.count_shared_sellable_stock(_k.homes, "furn_wood_signpost", "", "", false)
	_assert(sign_stock_after == sign_stock_before, "Stall manager ignores unrelated far sold_out_pins during stock preparation", [sign_stock_before, sign_stock_after])

	# 5E: Opus P1 — Other manager's stall pins NEVER pollute orphan_pins or starve cid4's own stall
	IslePlayerCommerceScript._remove_sold_out_pin_by_id(_k.tile_map, "pin_far_unrelated")
	var other_stall_pid := "p45_other_mgr_stall"
	var st_pd_ref: Dictionary = _k.tile_map.placements[stall_pid] as Dictionary
	var other_cx := clampi(int(st_pd_ref.get("cx", 40)) + 10, 12, IsleTileMapScript.WIDTH - 12)
	var other_cz := clampi(int(st_pd_ref.get("cz", 40)), 12, IsleTileMapScript.HEIGHT - 12)
	_k.tile_map.add_placement({
		"id": other_stall_pid,
		"kind": "furniture",
		"item_id": "furn_wood_signpost",
		"cx": other_cx,
		"cz": other_cz,
		"w": 1,
		"h": 1,
		"rot": 0,
		"blocking": true,
		"meta": {"stall": {"name": "麦麦花摊", "manager_cid": "clover", "sign_design_id": ""}},
	})
	for oi in range(3):
		IslePlayerCommerceScript._append_sold_out_pin(_k.tile_map, {
			"pin_id": "pin_other_mgr_%d" % oi,
			"scope": "outdoor",
			"cx": other_cx,
			"cz": other_cz + 1,
			"rot": 0,
			"host_pid": "",
			"surface_slot": -1,
			"item_id": "fruit_apple",
			"variant": "",
			"dish_dna": "",
			"price": 180,
			"seller_cid": "clover",
		})
	# Ensure cid4 has '经营' duty and shared storage has apples to restock cid4's own stall (`pin_out_stall_test`)
	var st4_comm: IsleResidentState = _k.residents.get_resident(cid4)
	st4_comm.duties = ["经营"]
	hero_home._append_or_merge_storage("fruit_apple", 4, -1, "", {}, _k.db)
	_k.personal_life._manager_tend_cd.erase(cid4)
	var duty_comm_r: Dictionary = _k.personal_life._run_duty_commerce(_k, cid4, true)
	var own_pin_left := false
	for p_chk in IslePlayerCommerceScript.get_sold_out_pins(_k.tile_map, "outdoor", ""):
		if String(p_chk.get("pin_id", "")) == "pin_out_stall_test":
			own_pin_left = true
	_assert(
		bool(duty_comm_r.get("ok", false)) and not own_pin_left,
		"Opus P1: Other manager's stall pins never masquerade as orphan pins or starve cid4's own stall",
		duty_comm_r
	)

	await _shutdown_kernel()
	_remove_dir_recursive(_tmp_root)

	print("=== Phase 4 & Phase 5 E2E Summary: %d passed, %d failed ===" % [_passed, _failed])
	if _failed > 0:
		for fl in _failures:
			printerr("  FAILURE: %s" % fl)
		quit(1)
	else:
		quit(0)
