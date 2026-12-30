extends SceneTree
## Headless Regression Suite for IsleOnboardingUi Shared 3D Voxel Fitting Stage.
## Verifies Step 0 (hero), Step 1 (partner), Step 4 (duo), Step 2/3/naming/close teardown,
## custom preview & reset sync + micro-reactions, single-SubViewport budget, 4-res layout audits,
## and zero regression on IsleTailorModal's IsleVoxelFittingStage.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleOnboardingUiScript = preload("res://scripts/isle/ui/isle_onboarding_ui.gd")
const IsleTailorModalScript = preload("res://scripts/isle/ui/isle_tailor_modal.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleTailorScript = preload("res://scripts/isle/facilities/isle_tailor.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const FittingStage = preload("res://scripts/isle/ui/isle_voxel_fitting_stage.gd")
const Generator = preload("res://scripts/isle/world/isle_island_gen.gd")
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const Radar = preload("res://scripts/isle/ui/isle_map_modal.gd")
const Bridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")

const AUDIT_RES: Array[Vector2i] = [
	Vector2i(1320, 828),
	Vector2i(1280, 720),
	Vector2i(800, 500),
	Vector2i(540, 360),
]

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []


func _check(cond: bool, msg: String, detail: Variant = null) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var line := msg if detail == null else "%s | detail=%s" % [msg, str(detail)]
		_failures.append(line)
		printerr("  [FAIL] %s" % line)


func _count_sub_viewports(node: Node) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	var c := 1 if (node is SubViewport) else 0
	for ch in node.get_children():
		c += _count_sub_viewports(ch)
	return c


func _make_dummy_tex() -> ImageTexture:
	var im := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	im.fill(Color("#E8C89E"))
	return ImageTexture.create_from_image(im)


func _set_ctrl_size(ctrl: Control, res: Vector2i) -> void:
	ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ctrl.position = Vector2.ZERO
	ctrl.size = Vector2(float(res.x), float(res.y))


func _rect_matches_inset(stage: Control, frame: Rect2) -> bool:
	var exp_r := frame.grow(-2.0)
	var exp_pos := Vector2(roundf(exp_r.position.x), roundf(exp_r.position.y))
	var exp_sz := Vector2(maxf(24.0, roundf(exp_r.size.x)), maxf(24.0, roundf(exp_r.size.y)))
	return stage.position.is_equal_approx(exp_pos) and stage.size.is_equal_approx(exp_sz)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== MaiValley IsleOnboardingUi 3D Fitting Stage Regression Check ===")
	var db := IsleContentDBScript.new()
	db.load_all()

	var ob := IsleOnboardingUiScript.new()
	ob.name = "OnboardingCheckUi"
	root.add_child(ob)
	_set_ctrl_size(ob, Vector2i(1320, 828))
	ob.setup(db, 20261217)
	ob.open_checkin()
	await process_frame

	# 1. Step 0: Single shared _fitting_stage embedded inside _step0_port_rect
	var st: FittingStage = ob._fitting_stage
	_check(st != null, "1.1 IsleOnboardingUi mounts shared IsleVoxelFittingStage")
	if st == null:
		_finish()
		return
	var stage_id := st.get_instance_id()
	_check(
		st.visible and not st.is_duo_mode() and st.view != null and st.actor != null and st.actor_secondary == null,
		"1.2 Step 0 shows single-actor 3D stage with live SubViewport and zero secondary actor"
	)
	_check(_count_sub_viewports(ob) == 1, "1.3 Step 0 uses strictly 1 SubViewport", _count_sub_viewports(ob))
	_check(_rect_matches_inset(st, ob._step0_port_rect), "1.4 Step 0 stage rect matches _step0_port_rect.grow(-2)", [st.position, st.size, ob._step0_port_rect])
	_check(absf(st.yaw_deg - 14.0) < 0.01 and not st.zoom_in, "1.5 Step 0 initial yaw=14 deg and zoom_in=false", st.yaw_deg)
	var fm0 := st.get_framing_metrics()
	_check(
		float(fm0.get("visible_min_y_m", 0.0)) <= -0.15
		and float(fm0.get("visible_max_y_m", 0.0)) >= 2.55
		and float(fm0.get("visible_width_m", 0.0)) >= 2.05
		and not bool(fm0.get("has_upscale_crop_shader", true)),
		"1.6 Step 0 framing covers full head-to-pedestal range",
		fm0
	)

	# Custom player preview + micro-reaction + reset
	var custom_hero := IsleOnboardingScript.get_preset_base_recipe("clover")
	custom_hero["hair"] = 5
	custom_hero["hair_color"] = 4
	var dummy_tex := _make_dummy_tex()
	var hero_book_before := Bridge.book_from_recipe(ob.get_chosen_player_recipe(), "clover")
	var hero_top_before: int = int(hero_book_before.settings.get("bangs", -1))
	ob.set_custom_player_preview(dummy_tex, custom_hero)
	_check(
		ob.custom_player_preview_tex == dummy_tex and int(ob.custom_player_recipe.get("hair", -1)) == 5,
		"1.7 set_custom_player_preview preserves custom_player_preview_tex & custom_player_recipe API"
	)
	var expected_custom_book := Bridge.book_from_recipe(custom_hero, "clover")
	_check(
		st.book != null and st.book.settings == expected_custom_book.settings and st.actor.is_playing_fitting_reaction(),
		"1.8 set_custom_player_preview updates 3D stage immediately and triggers micro-reaction",
		{"stage_bangs": st.book.settings.get("bangs", -1), "before": hero_top_before}
	)

	# Simulate user dragging yaw, then resizing -> user yaw preserved on same step
	st.set_yaw_immediate(42.0)
	_set_ctrl_size(ob, Vector2i(800, 500))
	ob._sync_controls()
	_check(absf(st.yaw_deg - 42.0) < 0.01, "1.9 Resizing within Step 0 preserves user drag yaw", st.yaw_deg)
	_set_ctrl_size(ob, Vector2i(1320, 828))
	ob._sync_controls()

	# Simulate clicking "恢复默认" button
	_check(ob._reset_avatar_rect.has_area(), "1.10 Reset avatar button visible when custom player is set")
	var click_reset := InputEventMouseButton.new()
	click_reset.button_index = MOUSE_BUTTON_LEFT
	click_reset.pressed = true
	click_reset.position = ob._reset_avatar_rect.get_center()
	ob._gui_input(click_reset)
	var default_hero_book := Bridge.book_from_recipe(IsleOnboardingScript.get_preset_base_recipe("clover"), "clover")
	_check(
		ob.custom_player_preview_tex == null and ob.custom_player_recipe.is_empty() and st.book.settings == default_hero_book.settings and st.actor.is_playing_fitting_reaction(),
		"1.11 Reset avatar clears custom preview, restores default 3D hero and triggers reaction"
	)

	# 2. Step 1: Same _fitting_stage reused for partner, preset switching & custom partner preview
	ob._on_next()
	_check(ob.step == 1 and ob._fitting_stage.get_instance_id() == stage_id, "2.1 Step 1 reuses identical shared _fitting_stage instance")
	_check(
		st.visible and not st.is_duo_mode() and st.view != null and st.actor != null and st.actor_secondary == null,
		"2.2 Step 1 shows single-actor partner stage"
	)
	_check(_count_sub_viewports(ob) == 1, "2.3 Step 1 keeps strictly 1 SubViewport (no 7 SubViewports for preset grid)", _count_sub_viewports(ob))
	_check(_rect_matches_inset(st, ob._partner_port_rect), "2.4 Step 1 stage rect matches _partner_port_rect.grow(-2)")
	_check(absf(st.yaw_deg - 14.0) < 0.01, "2.5 Entering Step 1 resets initial yaw to 14 deg", st.yaw_deg)

	for pid in ["scholar", "dragon", "silver_rose"]:
		ob.select_partner_preset(pid)
		var exp_pb := Bridge.book_from_recipe(IsleOnboardingScript.get_partner_preset_recipe(pid), "clover")
		_check(
			ob.chosen_partner_preset == pid and st.book.settings == exp_pb.settings and st.actor.is_playing_fitting_reaction(),
			"2.6.%s select_partner_preset updates 3D partner model & triggers reaction" % pid
		)

	var custom_partner := IsleOnboardingScript.get_partner_preset_recipe("starcat")
	custom_partner["hair"] = 3
	ob.set_custom_partner_preview(dummy_tex, custom_partner, "星落")
	var exp_cp := Bridge.book_from_recipe(custom_partner, "clover")
	_check(
		ob.chosen_partner_name == "星落"
		and ob.custom_partner_preview_tex == dummy_tex
		and st.book.settings == exp_cp.settings
		and st.actor.is_playing_fitting_reaction(),
		"2.7 set_custom_partner_preview updates partner name, 3D model and triggers reaction"
	)
	_check(ob._reset_partner_rect.has_area(), "2.8 Reset partner button visible when custom partner is set")
	var click_rp := InputEventMouseButton.new()
	click_rp.button_index = MOUSE_BUTTON_LEFT
	click_rp.pressed = true
	click_rp.position = ob._reset_partner_rect.get_center()
	ob._gui_input(click_rp)
	var exp_sr := Bridge.book_from_recipe(IsleOnboardingScript.get_partner_preset_recipe("silver_rose"), "clover")
	_check(
		ob.custom_partner_recipe.is_empty() and st.book.settings == exp_sr.settings and st.actor.is_playing_fitting_reaction(),
		"2.9 Reset partner reverts to chosen_partner_preset and triggers reaction"
	)

	# 3. Step 2 & Step 3 hide _fitting_stage and free SubViewport immediately
	ob._on_next()
	await process_frame
	_check(
		ob.step == 2 and not st.visible and st.view == null and st.actor == null and _count_sub_viewports(ob) == 0,
		"3.1 Step 2 hides _fitting_stage and tears down SubViewport completely"
	)
	ob._on_next()
	await process_frame
	_check(
		ob.step == 3 and not st.visible and st.view == null and st.actor == null and _count_sub_viewports(ob) == 0,
		"3.2 Step 3 hides _fitting_stage and tears down SubViewport completely"
	)

	# 4. Step 4: Same _fitting_stage enters Duo Mode (hero + partner in 1 SubViewport)
	ob._on_next()
	await process_frame
	_check(
		ob.step == 4
		and ob._fitting_stage.get_instance_id() == stage_id
		and st.visible
		and st.is_duo_mode()
		and st.view != null
		and st.actor != null
		and st.actor_secondary != null
		and _count_sub_viewports(ob) == 1,
		"4.1 Step 4 activates dual-actor 3D stage in single shared SubViewport"
	)
	_check(_rect_matches_inset(st, ob._step0_port_rect), "4.2 Step 4 duo stage rect matches _step0_port_rect.grow(-2)")
	_check(
		st.book.settings == default_hero_book.settings and st.book_secondary.settings == exp_sr.settings,
		"4.3 Step 4 loads hero on left actor and active partner on right actor"
	)
	var fm4 := st.get_framing_metrics()
	_check(
		bool(fm4.get("duo_mode", false))
		and float(fm4.get("visible_width_m", 0.0)) >= 3.45
		and float(fm4.get("visible_min_y_m", 0.0)) <= -0.15
		and float(fm4.get("visible_max_y_m", 0.0)) >= 2.55,
		"4.4 Step 4 duo framing covers full dual width and head-to-pedestal height",
		fm4
	)

	# Custom hero preview applied from Step 4 updates left actor while keeping duo stage intact
	ob.set_custom_player_preview(dummy_tex, custom_hero)
	_check(
		st.is_duo_mode()
		and st.book.settings == expected_custom_book.settings
		and st.book_secondary.settings == exp_sr.settings
		and st.actor.is_playing_fitting_reaction()
		and st.actor_secondary.is_playing_fitting_reaction(),
		"4.5 set_custom_player_preview on Step 4 updates duo left actor & triggers reaction"
	)

	# 5. Teardown on open_naming(), close_ui(), and direct visible=false
	ob.open_naming("星海湾")
	await process_frame
	_check(not st.visible and st.view == null and _count_sub_viewports(ob) == 0, "5.1 open_naming hides stage and frees SubViewport")

	ob.open_checkin()
	await process_frame
	_check(st.visible and st.view != null and not st.is_duo_mode() and st.actor_secondary == null, "5.2 Re-opening checkin returns cleanly to single-actor Step 0")
	ob.close_ui()
	await process_frame
	_check(not st.visible and st.view == null and _count_sub_viewports(ob) == 0, "5.3 close_ui hides stage and frees SubViewport")

	ob.open_checkin()
	await process_frame
	ob.visible = false
	await process_frame
	_check(not st.visible and st.view == null and _count_sub_viewports(ob) == 0, "5.4 Hiding IsleOnboardingUi directly frees SubViewport")

	# 6. 4-Resolution Layout Audits across all 5 steps + naming
	ob.open_checkin()
	ob.set_custom_player_preview(dummy_tex, custom_hero)
	ob.set_custom_partner_preview(dummy_tex, custom_partner, "星落")
	for res in AUDIT_RES:
		_set_ctrl_size(ob, res)
		for st_i in range(IsleOnboardingUiScript.CHECKIN_STEP_COUNT):
			ob.step = st_i
			var aud := ob.get_layout_audit()
			var st_ok := true
			if st_i in [0, 1, 4]:
				var frame_r := ob._partner_port_rect if st_i == 1 else ob._step0_port_rect
				st_ok = st.visible and _rect_matches_inset(st, frame_r)
			else:
				st_ok = (not st.visible)
			_check(
				int(aud.get("overflow", -1)) == 0 and int(aud.get("internal_overlaps", -1)) == 0 and st_ok,
				"6.1 Layout & stage audit clean at %dx%d step %d" % [res.x, res.y, st_i],
				aud
			)
		ob.open_naming("MaiValley")
		var na := ob.get_layout_audit()
		_check(
			int(na.get("overflow", -1)) == 0 and int(na.get("internal_overlaps", -1)) == 0 and not st.visible,
			"6.2 Naming layout audit clean at %dx%d" % [res.x, res.y],
			na
		)
		ob.open_checkin()
	ob.close_ui()

	_check_candidates(ob)

	# 7. IsleTailorModal zero-regression verification
	var closet := IsleClosetScript.new()
	closet.bootstrap_from_recipe(IsleOnboardingScript.get_preset_base_recipe("clover"))
	var tailor := IsleTailorScript.new()
	var wallet := IsleWalletScript.new()
	var tm := IsleTailorModalScript.new()
	tm.name = "TailorRegressionCheck"
	root.add_child(tm)
	_set_ctrl_size(tm, Vector2i(1320, 828))
	tm.setup(db, closet, tailor, wallet)
	tm.open_modal("wardrobe", IsleOnboardingScript.get_preset_base_recipe("clover"))
	await process_frame
	var tst: FittingStage = tm._fitting_stage
	_check(
		tst != null and tst.visible and tst.show_bezel and not tst.is_duo_mode() and tst.view != null and tst.actor != null and tst.actor_secondary == null,
		"7.1 IsleTailorModal retains bezel-on single-actor 3D fitting stage"
	)
	_check(absf(tst.yaw_deg - 14.0) < 0.01, "7.2 IsleTailorModal opens at 14 deg yaw", tst.yaw_deg)
	var tfm := tst.get_framing_metrics()
	_check(
		not bool(tfm.get("duo_mode", true))
		and float(tfm.get("visible_min_y_m", 0.0)) <= -0.15
		and float(tfm.get("visible_max_y_m", 0.0)) >= 2.55
		and float(tfm.get("visible_width_m", 0.0)) >= 2.05,
		"7.3 IsleTailorModal framing metrics zero regression",
		tfm
	)
	tst.set_focus_slot("back", true)
	_check(absf(tst.yaw_deg - 148.0) < 1.0, "7.4 IsleTailorModal auto-turns to rear on back slot")
	tm.close_modal()
	await process_frame
	_check(not tst.visible and tst.view == null, "7.5 IsleTailorModal close_modal tears down SubViewport cleanly")

	ob.queue_free()
	tm.queue_free()
	await process_frame
	_finish()


func _check_candidates(ob: IsleOnboardingUiScript) -> void:
	ob.use_live_3d_backdrop = true
	ob.open_checkin()
	ob._on_next()
	ob._on_next()
	ob._on_next()
	_check(ob.step == 3 and ob._candidate_states.is_empty() and ob.is_processing(), "Map input queues work without building any world")
	var events := []
	ob.region_preview_changed.connect(func(lake: bool, layout: int): events.append([lake, layout]))
	ob._process(0.016)
	_check(ob._candidate_jobs.has(0) and ob._candidate_states.is_empty(), "First card yields within generation")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = ob._item_rects[5].get_center()
	ob._gui_input(click)
	for lake: bool in [false, true]:
		if lake:
			ob._region_btn.pressed.emit()
		var slices := 0
		var longest := 0
		while ob.is_processing() and slices < 1024:
			var start := Time.get_ticks_usec()
			ob._process(0.016)
			longest = maxi(longest, Time.get_ticks_usec() - start)
			slices += 1
		print("[candidates] lake=%s slices=%d max_usec=%d" % [lake, slices, longest])
		_check(ob._candidate_states.size() == 6 and not ob.is_processing(), "All cards finish then stop")
		_check(ob._candidate_states.keys().front() == 5 and events.pop_front() == [lake, 5] and events.is_empty(), "Selected layout finishes first and updates vista once")
		for layout in 6:
			var canonical := Map.new()
			var live := Map.new()
			Generator.generate_island(canonical, ob.world_seed, layout, "south", "家园", lake)
			_check(ob.apply_candidate(live, ob.world_seed, lake, layout, "south", "家园") and live.export_state() == canonical.export_state(), "Check-in map matches full generation %s %d" % [lake, layout])
			var img := ob._candidate_texs[layout].get_image()
			_check(img != null and img.get_data() == Radar._pack_tile_map_rgba(canonical, PackedByteArray()), "Minimap RGBA includes exact lake tree pixels %s %d" % [lake, layout])
			live.placements.clear()
			_check(not ob._candidate_states[layout].placements.is_empty(), "Cached state isolated from live mutations")
	var cached := ob._candidate_texs[5]
	ob._region_btn.pressed.emit()
	ob._region_btn.pressed.emit()
	ob._process(0.016)
	_check(ob._candidate_texs[5] == cached and events == [[true, 5]], "Cached return avoids regeneration and skips stale selection")
	events.clear()
	ob._cycle_param(0)
	ob._process(0.016)
	var obsolete := ob._candidate_jobs[5]
	ob._cycle_param(2)
	_check(obsolete.cancelled and not obsolete.resumed.has_connections() and ob._candidate_states.is_empty() and ob._candidate_cache.size() == 2, "Parameter change cancels obsolete work and bounds memory")
	ob._on_next()
	_check(ob._next_btn.disabled, "Confirmation waits for selected card")
	for tick in 1024:
		if not ob.is_processing():
			break
		ob._process(0.016)
	var expected := Map.new()
	Generator.generate_island(expected, ob.world_seed, 5, "north", "MaiValley", true, ob.gen_params)
	_check(not ob._next_btn.disabled and events == [[true, 5]] and ob._candidate_states == {5: expected.export_state()}, "Only latest selected custom candidate can be confirmed")
	_check(not ob.apply_candidate(Map.new(), ob.world_seed + 1, true, 5, "north", "Test"), "Reject stale seed")
	ob._on_back()
	ob._process(0.016)
	var interrupted := ob._candidate_jobs[0]
	ob.close_ui()
	_check(interrupted.cancelled and not interrupted.resumed.has_connections() and ob._candidate_cache.is_empty() and not ob.is_processing(), "Close releases paused work and snapshots")


func _finish() -> void:
	print("[SUMMARY] onboarding_3d_preview passed=%d failed=%d" % [_pass, _fail])
	if _fail > 0:
		for f in _failures:
			printerr("  FAILED: %s" % f)
	quit(0 if _fail == 0 else 1)
