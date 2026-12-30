extends SceneTree
## Isolated headless verification suite for Phase 4 Venue Visuals, World Lamps & Renovation Modal Tab:
##   1. MODAL_DEFS.size() == 34 intact; IsleHouseRenovationModal 5 tabs (incl. project build/assets +
##      venue tab with long name / long pattern name / banner state) across 660x414, 640x360, 540x360,
##      and 440x276 with M.truncation_audit_enabled == true -> 0 truncation hits, 0 button overlap,
##      and every rect enclosed inside _panel_rect.
##   2. Formal house (stage >= 1) venue editing via modal ("海风茶屋", wall/side/stand sign mounts,
##      custom IsleDesigns binding + pure-black pixel lift audit, manager "starter_uchi"), atomic
##      session.commit_op persistence & JSON export/import/validate roundtrip.
##   3. Live IsleWorldProps player_house 3D VenueSignGroup, VenueSignArtFront, VenueManagerLamp:
##      far away -> OFF (visible=false, energy=0.0, emission=false);
##      near south front porch (<= 3.5m) -> ON (visible=true, energy>0.0, emission=true);
##      inside building via indoor_world.enter_home_for -> ON; leaving -> OFF; zero mesh rebuilds on walk.
##   4. Outdoor furn_open_market_stall with meta["stall"] -> StallManagerLamp proximity ON (<=5m) / OFF.
##   5. Permission negative case: 3rd resident owns 2nd house -> clover cannot mutate occupied 2nd home's venue.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleUiRootScript = preload("res://scripts/isle/ui/isle_ui_root.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleHomesStoreScript = preload("res://scripts/isle/core/isle_homes_store.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const ValleyCharacterMakerScript = preload("res://scripts/valley_character_maker.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

const SLOT_NAME := "venue_ui_chk"

var _passed: int = 0
var _failed: int = 0
var _tmp_root: String = ""
var _k: Node = null


func _assert(cond: bool, msg: String, detail: Variant = null) -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % msg)
	else:
		_failed += 1
		var suffix := "" if detail == null else (" | detail=%s" % str(detail))
		push_error("  [FAIL] %s%s" % [msg, suffix])
		print("  [FAIL] %s%s" % [msg, suffix])


func _remove_dir_recursive(abs_path: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_path):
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
		"--isle-seed=20260409",
		"--isle-sim-utc=1781488800",
		"--no-resident-gateway",
	])
	var res: Dictionary = _k.boot(null, args, _tmp_root)
	if bool(res.get("ok", false)):
		_k.set_process(false)
		if _k.player_controller != null:
			_k.player_controller.set_process(false)
		_k.ui_root.onboarding_ui.chosen_lake = true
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


func _count_pure_black_pixels(img: Image) -> int:
	if img == null or img.is_empty():
		return -1
	var cnt := 0
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			if c.a8 > 0 and c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
				cnt += 1
	return cnt


func _find_buildable_3x3(tm: IsleTileMapScript, avoid_cell: Vector2i) -> Vector2i:
	for cz in range(18, IsleTileMapScript.HEIGHT - 20):
		for cx in range(18, IsleTileMapScript.WIDTH - 20):
			if Vector2i(cx, cz).distance_to(avoid_cell) < 10.0:
				continue
			if IsleOnboardingScript.can_pitch_tent_at(tm, cx, cz):
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _find_open_grass_cell(tm: IsleTileMapScript, near_cell: Vector2i) -> Vector2i:
	for rad in range(3, 18):
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var cx := near_cell.x + dx
				var cz := near_cell.y + dz
				if not tm.in_bounds(cx, cz) or not tm.in_bounds(cx + 1, cz):
					continue
				if tm.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS or tm.get_ground(cx + 1, cz) != IsleTileMapScript.Ground.GRASS:
					continue
				if tm.get_height(cx, cz) != tm.get_height(cx + 1, cz):
					continue
				if tm.is_gatehouse_cell(cx, cz) or tm.is_plaza_curb_clearance_cell(cx, cz):
					continue
				if not tm.get_any_placement_at(cx, cz).is_empty() or not tm.get_any_placement_at(cx + 1, cz).is_empty():
					continue
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _audit_modal_geometry(modal: IsleHouseRenovationModal) -> Dictionary:
	var rects: Array[Dictionary] = []
	if modal._close_rect.has_area():
		rects.append({"id": "close", "r": modal._close_rect})
	if modal._move_home_rect.has_area():
		rects.append({"id": "move_home", "r": modal._move_home_rect})
	for ti in range(modal._tab_rects.size()):
		if modal._tab_rects[ti].has_area():
			rects.append({"id": "tab_%d" % ti, "r": modal._tab_rects[ti]})
	for b in modal._buttons:
		var br: Rect2 = b["rect"] as Rect2
		if br.has_area():
			rects.append({"id": "%s:%s" % [String(b["id"]), String(b.get("action", ""))], "r": br})
	if modal._venue_name_edit != null and modal._venue_name_edit.visible:
		rects.append({"id": "venue_name_edit", "r": Rect2(modal._venue_name_edit.position, modal._venue_name_edit.size)})

	var outside: Array[String] = []
	var overlaps: Array[String] = []
	var panel_env := modal._panel_rect.grow(1.0)
	for i in range(rects.size()):
		var ri: Rect2 = rects[i]["r"] as Rect2
		var idi := String(rects[i]["id"])
		if not panel_env.encloses(ri):
			outside.append("%s:%s" % [idi, str(ri)])
		for j in range(i + 1, rects.size()):
			var rj: Rect2 = rects[j]["r"] as Rect2
			if ri.grow(-0.5).intersects(rj.grow(-0.5)):
				overlaps.append("%s<->%s" % [idi, String(rects[j]["id"])])
	return {
		"ok": outside.is_empty() and overlaps.is_empty(),
		"outside": outside,
		"overlaps": overlaps,
	}


func _run() -> void:
	_tmp_root = OS.get_user_data_dir().path_join("tmp_venue_world_chk_%d" % Time.get_ticks_usec())
	_remove_dir_recursive(_tmp_root)
	DirAccess.make_dir_recursive_absolute(_tmp_root)
	print("=== MaiValley Phase 4 Venue Visuals & Renovation Check ===")

	# 0. Static MODAL_DEFS budget check
	_assert(IsleUiRootScript.MODAL_DEFS.size() == 34, "MODAL_DEFS count strictly stays at 34", IsleUiRootScript.MODAL_DEFS.size())

	var boot_r := _boot_kernel()
	_assert(bool(boot_r.get("ok", false)), "Booted isolated slot %s" % SLOT_NAME, boot_r)
	if not bool(boot_r.get("ok", false)):
		_remove_dir_recursive(_tmp_root)
		quit(1)
		return

	# Load real ValleyCatalog for headless 3D OutdoorBuildingBuilder & IsleWorldProps checks
	var cat := ValleyCatalog.new()
	cat.load_all()
	if _k.world_props != null:
		_k.world_props.catalog = cat
		_k.world_props.clear_dynamic_props()

	# Upgrade hero tent to formal stage 1 house so player_house renders with full venue support
	var hero_home: Variant = _k.homes.get_home("home_clover")
	var hero_pl: Dictionary = _k.homes.get_home_placement("home_clover", _k.tile_map)
	var upg_res: Dictionary = _k.session.commit_op("system", "upgrade_hero_house_stage1", func() -> Dictionary:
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
		# Place a couple of interior items so IsleVenueSemantics detects real capabilities!
		(hero_home.rooms["main"] as Dictionary)["items"] = [
			{"uid": "v_tbl", "id": "furn_dining_table", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			{"uid": "v_chr", "id": "furn_wooden_chair", "x2": 2, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			{"uid": "v_bks", "id": "furn_bookshelf", "x2": -4, "z2": -2, "rot": 0, "variant": "", "meta": {}},
			{"uid": "v_wb", "id": "furn_diy_workbench", "x2": 4, "z2": -2, "rot": 0, "variant": "", "meta": {}},
			{"uid": "v_stv", "id": "furn_kitchen_stove", "x2": -2, "z2": -4, "rot": 0, "variant": "", "meta": {}},
		]
		return {"ok": true}
	)
	_assert(bool(upg_res.get("ok", false)), "Upgraded home_clover to formal stage-1 player_house")

	# Seed a custom design slot with long name for UI + sign testing
	var px16 := PackedInt32Array()
	px16.resize(256)
	for i in range(256):
		px16[i] = (i % 15) + 1
	var save_des: Dictionary = _k.session.commit_op("player", "seed_venue_design", func() -> Dictionary:
		return _k.designs.save_slot("", "s16", "海风茶屋招牌画", px16)
	)
	var custom_did := String(save_des.get("id", ""))
	_assert(bool(save_des.get("ok", false)) and not custom_did.is_empty(), "Saved custom design slot for venue sign", save_des)

	# Pure-black pixel lift test (M1 contract: construct raw RGBA8 bytes directly without a Color literal)
	var raw_bytes := PackedByteArray()
	raw_bytes.resize(4 * 4 * 4)
	for bi in range(0, raw_bytes.size(), 4):
		raw_bytes[bi] = 0
		raw_bytes[bi + 1] = 0
		raw_bytes[bi + 2] = 0
		raw_bytes[bi + 3] = 255
	var raw_black_img := Image.create_from_data(4, 4, false, Image.FORMAT_RGBA8, raw_bytes)
	raw_black_img.set_pixel(0, 0, Color(0.9, 0.4, 0.2, 1.0))
	var lifted_img := IsleWorldPropsScript.sanitize_design_image(raw_black_img)
	var black_cnt := _count_pure_black_pixels(lifted_img)
	var sample_lifted := lifted_img.get_pixel(1, 1)
	var expect_lift := Color("#141012")
	_assert(
		black_cnt == 0 and sample_lifted.r8 == expect_lift.r8 and sample_lifted.g8 == expect_lift.g8 and sample_lifted.b8 == expect_lift.b8,
		"Pure-black pixel sanitizer lifts opaque #000000 to #141012 with pure_black_px == 0",
		{"black_cnt": black_cnt, "lifted": [sample_lifted.r8, sample_lifted.g8, sample_lifted.b8]}
	)

	# Seed a draft so drafts tab is populated during 4-viewport audit
	var d_bp: Dictionary = hero_home.get_effective_blueprint() as Dictionary
	_k.renovation_save_draft_op("", "观海茶厅草案", "简洁改建", d_bp)

	# =========================================================================
	# [1/5] 5-Tab x 4-Viewport Truncation & Geometry Audit
	# =========================================================================
	print("[1/5] 5-Tab x 4-Viewport Truncation & Geometry Audit")
	_k.ui_root.setup_renovation(_k, cat)
	var modal: IsleHouseRenovationModal = _k.ui_root.renovation_modal
	modal.open_modal("structure", "home_clover")
	var viewports: Array[Vector2] = [
		Vector2(660, 414),
		Vector2(640, 360),
		Vector2(540, 360),
		Vector2(440, 276),
	]
	var audit_states: Array[Dictionary] = [
		{"tab": "structure", "sub": "build", "label": "structure"},
		{"tab": "exterior", "sub": "build", "label": "exterior"},
		{"tab": "venue", "sub": "build", "label": "venue_long_and_banner"},
		{"tab": "drafts", "sub": "build", "label": "drafts"},
		{"tab": "project", "sub": "build", "label": "project_build"},
		{"tab": "project", "sub": "assets", "label": "project_assets"},
	]
	var all_ui_ok := true
	var ui_failures: Array[String] = []
	for vp in viewports:
		for st in audit_states:
			modal._tab = String(st["tab"])
			modal._project_subtab = String(st["sub"])
			if modal._tab == "venue":
				modal._venue_name_draft = "海风暖阳手作茶屋驿站"
				modal._venue_sign_mount = "side"
				modal._venue_sign_design_id = custom_did
				modal._venue_manager_cid = "starter_uchi"
				modal._set_banner("非本屋居民，无法改建")
			else:
				modal._set_banner("")
			modal.set_anchors_preset(Control.PRESET_TOP_LEFT)
			modal.position = Vector2.ZERO
			modal.size = vp
			modal._layout_dirty = true
			modal._compute_layout_and_buttons()
			var geom := _audit_modal_geometry(modal)
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "Renov_%dx%d_%s" % [int(vp.x), int(vp.y), String(st["label"])]
			M.truncation_audit_enabled = true
			modal.queue_redraw()
			await process_frame
			await process_frame
			M.truncation_audit_enabled = false
			var hits: Array = M.truncation_audit_hits.duplicate(true)
			M.truncation_audit_hits.clear()
			if not hits.is_empty() or not bool(geom["ok"]):
				all_ui_ok = false
				ui_failures.append("%dx%d %s hits=%s geom=%s" % [int(vp.x), int(vp.y), String(st["label"]), str(hits), str(geom)])
	_assert(all_ui_ok, "All 5 tabs (incl. project build/assets + venue long name/pattern/banner) pass 0 truncation & 0 overlap across 4 viewports", ui_failures)

	# Verify LineEdit visibility toggles cleanly on tab switch & uses pixel style (zero StyleBoxFlat!)
	modal._tab = "venue"
	modal.size = Vector2(660, 414)
	modal._compute_layout_and_buttons()
	var le_vis_on_venue := modal._venue_name_edit != null and modal._venue_name_edit.visible
	var le_not_flat := modal._venue_name_edit != null and not (modal._venue_name_edit.get_theme_stylebox("normal") is StyleBoxFlat)
	modal._tab = "structure"
	modal._compute_layout_and_buttons()
	var le_hidden_off_venue := modal._venue_name_edit != null and not modal._venue_name_edit.visible
	_assert(le_vis_on_venue and le_not_flat and le_hidden_off_venue, "Venue LineEdit visible only on venue tab and uses pixel StyleBoxTexture (zero StyleBoxFlat)")

	# =========================================================================
	# [2/5] Venue Modal Persistence, Mount Variants & JSON Roundtrip
	# =========================================================================
	print("[2/5] Venue Modal Save, 3D Preview Variants & Save Roundtrip")
	modal.open_modal("venue", "home_clover")
	modal.size = Vector2(660, 414)
	modal._compute_layout_and_buttons()
	modal._venue_name_draft = "海风茶屋"
	for m_mode in ["wall", "side", "stand"]:
		modal._handle_button("venue_set_mount", m_mode)
		modal._venue_sign_design_id = custom_did
		modal._venue_manager_cid = "starter_uchi"
		var prev_ctx := modal._build_preview_venue_ctx()
		var prev_node := IsleHouseBlueprintScript.build_exterior_preview_node(hero_home.get_effective_blueprint(), cat, {}, prev_ctx)
		var sg := prev_node.find_child("VenueSignGroup", true, false)
		var art_f := prev_node.find_child("VenueSignArtFront", true, false) as MeshInstance3D
		var lamp_n := prev_node.find_child("VenueManagerLamp", true, false) as Node3D
		var omni_p := lamp_n.get_node_or_null("LampOmni") as OmniLight3D if lamp_n != null else null
		var art_ok := false
		if art_f != null and art_f.material_override is StandardMaterial3D:
			var smat := art_f.material_override as StandardMaterial3D
			if smat.albedo_texture != null:
				var aimg := smat.albedo_texture.get_image()
				art_ok = (_count_pure_black_pixels(aimg) == 0)
		_assert(
			sg != null and art_ok and omni_p != null and omni_p.visible and omni_p.light_energy > 0.0,
			"3D exterior preview renders VenueSignGroup + pure-black-free art + lit VenueManagerLamp for mount='%s'" % m_mode
		)
		prev_node.free()

	# Save with mount="wall" + custom_did + manager="starter_uchi"
	modal._handle_button("venue_set_mount", "wall")
	modal._venue_name_draft = "海风茶屋"
	modal._venue_sign_design_id = custom_did
	modal._venue_manager_cid = "starter_uchi"
	modal._compute_layout_and_buttons()
	modal._handle_button("venue_save", null)
	_assert(_k.homes.get_home_display_name("home_clover", _k.residents, _k.onboarding, _k.db) == "海风茶屋", "venue_save persisted custom display_name '海风茶屋'")
	var saved_vn: Dictionary = _k.homes.get_home_venue("home_clover")
	_assert(
		String(saved_vn.get("sign_mount", "")) == "wall"
		and String(saved_vn.get("sign_design_id", "")) == custom_did
		and String(saved_vn.get("manager_cid", "")) == "starter_uchi",
		"venue_save persisted sign_mount/sign_design_id/manager_cid",
		saved_vn
	)

	# JSON export -> import -> validate lossless roundtrip
	var exp_h: Dictionary = _k.homes.export_state()
	var rt_h := IsleHomesStoreScript.new()
	rt_h.setup(_k.db)
	rt_h.import_state(JSON.parse_string(JSON.stringify(exp_h)) as Dictionary)
	_assert(
		rt_h.validate_state().is_empty()
		and rt_h.get_home_display_name("home_clover", _k.residents, _k.onboarding, _k.db) == "海风茶屋"
		and rt_h.get_home_venue("home_clover") == saved_vn,
		"Venue display_name & metadata pass JSON export -> import -> validate lossless roundtrip",
		rt_h.validate_state()
	)
	modal.close_modal()

	# =========================================================================
	# [3/5] Live IsleWorldProps player_house Sign & Dynamic VenueManagerLamp
	# =========================================================================
	print("[3/5] Live IsleWorldProps player_house Sign & Dynamic Manager Lamp")
	hero_pl = _k.homes.get_home_placement("home_clover", _k.tile_map)
	var h_pid := String(hero_pl.get("id", ""))
	var h_cx := int(hero_pl.get("cx", 0))
	var h_cz := int(hero_pl.get("cz", 0))
	_k.world_props.set_indoor_world_ref(_k.indoor_world)
	_k.world_props.sync_active_props(IsleTileMapScript.cell_to_acre(h_cx, h_cz), 2, true)
	var house_node: Node3D = _k.world_props._prop_nodes.get(h_pid, null) as Node3D
	_assert(house_node != null and is_instance_valid(house_node), "Live player_house prop node exists in IsleWorldProps", h_pid)
	var house_id_before := house_node.get_instance_id() if house_node != null else 0
	var w_sign := house_node.find_child("VenueSignGroup", true, false) if house_node != null else null
	var w_art := house_node.find_child("VenueSignArtFront", true, false) as MeshInstance3D if house_node != null else null
	var w_lamp := house_node.find_child("VenueManagerLamp", true, false) as Node3D if house_node != null else null
	var w_omni := w_lamp.get_node_or_null("LampOmni") as OmniLight3D if w_lamp != null else null
	var w_bulb := w_lamp.get_node_or_null("LampBulb") as MeshInstance3D if w_lamp != null else null
	var w_art_ok := false
	if w_art != null and w_art.material_override is StandardMaterial3D:
		var wmat := w_art.material_override as StandardMaterial3D
		w_art_ok = (wmat.albedo_texture != null and _count_pure_black_pixels(wmat.albedo_texture.get_image()) == 0)
	_assert(w_sign != null and w_art_ok and w_lamp != null and w_omni != null and w_bulb != null, "Live player_house built VenueSignGroup + pure-black-free VenueSignArtFront + VenueManagerLamp")

	# Ensure partner NPC actor exists in world_props._npc_actors
	var partner_act: Node3D = _k.world_props.get_npc_actor("starter_uchi") as Node3D
	_assert(partner_act != null and is_instance_valid(partner_act), "starter_uchi actor present in world_props._npc_actors")
	var door_cell: Vector2i = _k.homes.get_home_door_cell("home_clover", _k.tile_map)
	var door_pos: Vector3 = _k.tile_map.cell_center_world(door_cell.x, door_cell.y)

	# 3a. Manager far away outdoors -> lamp OFF (zero energy, zero emission)
	var far_pos := door_pos + Vector3(24.0, 0.0, 24.0)
	if partner_act != null and w_omni != null and w_bulb != null:
		partner_act.set("current_anchor_pos", far_pos)
		partner_act.position = far_pos
		_k.world_props.sync_venue_and_stall_lamps_now()
		var bulb_mat := w_bulb.material_override as StandardMaterial3D
		_assert(
			not w_omni.visible and is_zero_approx(w_omni.light_energy) and not bulb_mat.emission_enabled,
			"VenueManagerLamp OFF (energy=0, emission=false) when manager is far away",
			{"vis": w_omni.visible, "energy": w_omni.light_energy, "em": bulb_mat.emission_enabled}
		)

		# 3b. Manager stands at south front porch (<= 3.5m) -> lamp ON
		var porch_pos := door_pos + Vector3(1.2, 0.0, 1.5)
		partner_act.set("current_anchor_pos", porch_pos)
		partner_act.position = porch_pos
		_k.world_props.sync_venue_and_stall_lamps_now()
		_assert(
			w_omni.visible and w_omni.light_energy > 0.0 and bulb_mat.emission_enabled,
			"VenueManagerLamp ON when manager stands near south porch (<= 3.5m)",
			{"vis": w_omni.visible, "energy": w_omni.light_energy, "em": bulb_mat.emission_enabled}
		)

		# 3c. Move far away -> OFF, then enter home_clover indoors -> ON, then leave -> OFF
		partner_act.set("current_anchor_pos", far_pos)
		partner_act.position = far_pos
		_k.world_props.sync_venue_and_stall_lamps_now()
		var off_before_in := (not w_omni.visible and is_zero_approx(w_omni.light_energy))
		var ent_r: Dictionary = _k.indoor_world.enter_home_for(_k, "starter_uchi", "home_clover", "main", "front", true)
		_k.world_props.sync_venue_and_stall_lamps_now()
		var on_when_in := (w_omni.visible and w_omni.light_energy > 0.0 and bulb_mat.emission_enabled)
		var ext_r: Dictionary = _k.indoor_world.exit_home_for(_k, "starter_uchi", true)
		partner_act.set("current_anchor_pos", far_pos)
		partner_act.position = far_pos
		_k.world_props.sync_venue_and_stall_lamps_now()
		var off_after_out := (not w_omni.visible and is_zero_approx(w_omni.light_energy) and not bulb_mat.emission_enabled)
		_assert(
			off_before_in and on_when_in and off_after_out,
			"VenueManagerLamp turns ON when manager enters building indoors and OFF upon leaving",
			{"off_before": off_before_in, "ent_r": ent_r, "on_in": on_when_in, "ext_r": ext_r, "off_after": off_after_out}
		)
	else:
		_assert(false, "Skipped VenueManagerLamp checks because partner_act/w_omni/w_bulb was null")

	# Re-sync active props and verify house node was NOT rebuilt by lamp presence toggles!
	_k.world_props.sync_active_props(IsleTileMapScript.cell_to_acre(h_cx, h_cz), 2, true)
	var house_node_after: Node3D = _k.world_props._prop_nodes.get(h_pid, null) as Node3D
	_assert(house_node_after != null and house_node_after.get_instance_id() == house_id_before, "Lamp presence toggles never trigger player_house mesh rebuild")

	# =========================================================================
	# [4/5] Outdoor Market Stall StallManagerLamp Proximity Check
	# =========================================================================
	print("[4/5] Outdoor Market Stall StallManagerLamp Proximity Check")
	var stall_cell := _find_open_grass_cell(_k.tile_map, door_cell)
	_assert(stall_cell.x >= 0, "Found open grass cell for furn_open_market_stall", stall_cell)
	var stall_pid := "test_venue_stall_01"
	_k.session.commit_op("player", "place_test_stall", func() -> Dictionary:
		_k.tile_map.add_placement({
			"id": stall_pid,
			"kind": "furniture",
			"item_id": "furn_open_market_stall",
			"cx": stall_cell.x,
			"cz": stall_cell.y,
			"w": 2,
			"h": 1,
			"rot": 0,
			"blocking": true,
			"meta": {"stall": {"name": "鲜果摊", "manager_cid": "clover"}},
		})
		return {"ok": true}
	)
	_k.world_props.sync_active_props(IsleTileMapScript.cell_to_acre(stall_cell.x, stall_cell.y), 2, true)
	var stall_node: Node3D = _k.world_props._prop_nodes.get(stall_pid, null) as Node3D
	var st_lamp := stall_node.find_child("StallManagerLamp", true, false) as Node3D if stall_node != null else null
	var st_omni := st_lamp.get_node_or_null("LampOmni") as OmniLight3D if st_lamp != null else null
	var st_bulb := st_lamp.get_node_or_null("LampBulb") as MeshInstance3D if st_lamp != null else null
	_assert(st_lamp != null and st_omni != null and st_bulb != null and not st_omni.shadow_enabled, "Outdoor furn_open_market_stall builds StallManagerLamp (shadow_enabled=false)")

	var stall_pos: Vector3 = stall_node.global_position
	var hero_act: Node3D = _k.player_actor
	hero_act.set("current_anchor_pos", stall_pos + Vector3(1.5, 0.0, 2.0))
	hero_act.position = stall_pos + Vector3(1.5, 0.0, 2.0)
	_k.world_props.sync_venue_and_stall_lamps_now()
	var st_bmat := st_bulb.material_override as StandardMaterial3D
	_assert(st_omni.visible and st_omni.light_energy > 0.0 and st_bmat.emission_enabled, "StallManagerLamp lights up when manager clover is within 5.0m")

	hero_act.set("current_anchor_pos", stall_pos + Vector3(14.0, 0.0, 14.0))
	hero_act.position = stall_pos + Vector3(14.0, 0.0, 14.0)
	_k.world_props.sync_venue_and_stall_lamps_now()
	_assert(not st_omni.visible and is_zero_approx(st_omni.light_energy) and not st_bmat.emission_enabled, "StallManagerLamp turns OFF when manager clover walks away (> 5.0m)")

	# =========================================================================
	# [5/5] Permission Negative Case: Non-Owner Cannot Mutate Occupied 2nd Home
	# =========================================================================
	print("[5/5] Permission Guard: Non-Owner Cannot Tamper with Occupied 2nd Home Venue")
	_k.session.commit_op("system", "unlock_designer_for_perm_test", func() -> Dictionary:
		_k.island_eval.island_designer_unlocked = true
		_k.wallet.credit_bells(200000, true)
		return {"ok": true}
	)
	var rec3: Dictionary = ValleyCharacterMakerScript.read_recipe(ValleyCharacterMakerScript.from_seed(777, true))
	var cr3: Dictionary = _k.create_resident("阿晴", rec3, "classic", "home_clover")
	var cid3 := String(cr3.get("char_id", ""))
	var site2 := _find_buildable_3x3(_k.tile_map, Vector2i(h_cx, h_cz))
	_assert(not cid3.is_empty() and site2.x >= 0, "Created 3rd resident and found 2nd house site", {"cr3": cr3, "site2": site2})
	var b2: Dictionary = _k.build_new_home_op(site2, 1, cid3, "阿晴花房")
	var hid2 := String(b2.get("home_id", ""))
	_assert(bool(b2.get("ok", false)) and not hid2.is_empty(), "Built 2nd house occupied by 3rd resident", b2)

	# Switch control explicitly to clover (non-owner, non-vacant!)
	_k.controlled_cid = "clover"
	modal.open_modal("venue", hid2)
	modal.size = Vector2(660, 414)
	modal._compute_layout_and_buttons()
	_assert(not modal._can_mutate_bound_home(), "clover is denied mutation permission on occupied 2nd home")
	_assert(modal._venue_name_edit == null or not modal._venue_name_edit.visible, "Venue LineEdit stays hidden when unauthorized")
	# Attempt tamper via direct button handler call
	modal._venue_name_draft = "非法篡改店名"
	modal._venue_sign_mount = "stand"
	modal._venue_manager_cid = "clover"
	modal._handle_button("venue_save", null)
	_assert(
		_k.homes.get_home_display_name(hid2, _k.residents, _k.onboarding, _k.db) == "阿晴花房"
		and String(_k.homes.get_home_venue(hid2).get("sign_mount", "")) == "none"
		and String(_k.homes.get_home_venue(hid2).get("manager_cid", "")) == "",
		"Unauthorized venue_save is blocked with zero mutation to 2nd home",
		{"name": _k.homes.get_home_display_name(hid2, _k.residents, _k.onboarding, _k.db), "venue": _k.homes.get_home_venue(hid2)}
	)
	modal.close_modal()

	# Owner cid3 CAN mutate their own home's venue
	_k.controlled_cid = cid3
	modal.open_modal("venue", hid2)
	modal.size = Vector2(660, 414)
	modal._compute_layout_and_buttons()
	modal._venue_name_draft = "阿晴花茶社"
	modal._venue_sign_mount = "side"
	modal._venue_manager_cid = cid3
	modal._handle_button("venue_save", null)
	_assert(
		_k.homes.get_home_display_name(hid2, _k.residents, _k.onboarding, _k.db) == "阿晴花茶社"
		and String(_k.homes.get_home_venue(hid2).get("sign_mount", "")) == "side",
		"Owner cid3 successfully updates own home venue"
	)
	modal.close_modal()

	await _shutdown_kernel()
	_remove_dir_recursive(_tmp_root)
	print("=== Venue Visuals & Renovation Check Done: passed=%d failed=%d ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
