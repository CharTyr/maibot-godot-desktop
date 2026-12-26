extends SceneTree
## Headless regression suite for official in-session Isle Desktop Pet Mode (桌面陪伴).
## Verifies NookPhone-only entry, tri-res HUD audit, unsupported platform/phase guards,
## island/UI render suspension, zero second simulation, real outfit/prop/action/bubble sync (fishing/reading/sleeping),
## drag/scale/click feedback isolation, continuous island simulation (time, day rollover, crops, autonomy, gateway, autosave),
## and full state/input/window restoration on return & shutdown.

const MainScript = preload("res://scripts/main_valley_v3.gd")
const IsleHudScript = preload("res://scripts/isle/ui/isle_hud.gd")
const IsleNookPhoneScript = preload("res://scripts/isle/ui/isle_nook_phone.gd")
const IsleDesktopPetModeScript = preload("res://scripts/isle/ui/isle_desktop_pet_mode.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const ValleyResidentActorScript = preload("res://scripts/valley_resident_actor.gd")

var _pass: int = 0
var _fail: int = 0
var _temp_save_dir: String = ""


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("[PASS] ", msg)
	else:
		_fail += 1
		push_error("[FAIL] " + msg)


func _initialize() -> void:
	call_deferred("_run")


func _cleanup_temp_dir(path: String) -> void:
	if path.is_empty() or not DirAccess.dir_exists_absolute(path):
		return
	var da := DirAccess.open(path)
	if da == null:
		return
	da.list_dir_begin()
	var fn := da.get_next()
	while not fn.is_empty():
		if fn != "." and fn != "..":
			var full := path.path_join(fn)
			if da.current_is_dir():
				_cleanup_temp_dir(full)
			else:
				DirAccess.remove_absolute(full)
		fn = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(path)


func _run() -> void:
	_temp_save_dir = OS.get_temp_dir().path_join("maivalley_pet_mode_check_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_temp_save_dir)

	var game: Control = MainScript.new()
	game.name = "MainValleyV3"
	root.add_child(game)
	await process_frame

	var boot_res: Dictionary = game.boot_isle_kernel(
		PackedStringArray([
			"--isle",
			"--isle-slot=slot_1",
			"--isle-seed=20261223",
			"--no-startup-save-select",
			"--no-resident-gateway",
		]),
		_temp_save_dir
	)
	_assert(bool(boot_res.get("ok", false)), "1.1 Isolated IsleKernel booted cleanly on temp save root")
	var k: Node = game.isle_kernel
	_assert(k != null and k.player_actor != null and k.desktop_pet_mode != null, "1.2 IsleKernel mounted player_actor and IsleDesktopPetMode")
	await process_frame

	# Use the two-resident check-in path. The skip-onboarding fixture disables hero life.
	k.ui_root.onboarding_ui.chosen_lake = false
	k._on_checkin_completed("麦麦", "clover", "north", 0)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	k.teleport_player_to_cell(k._get_initial_spawn_cell())
	await process_frame
	_assert(k.villagers.manager_only and k.hero_life.local(k), "1.2a Local two-resident home is active")

	# 1. NookPhone entry & HUD layout audit across 1320x828, 800x500, 540x360
	var hud: IsleHudScript = k.ui_root.hud
	var phone: IsleNookPhoneScript = k.ui_root.nook_phone
	var pet_idx := IsleNookPhoneScript.APPS.find_custom(func(app): return app["id"] == "desktop_pet")
	_assert(not hud.get_children().any(func(child): return child is IsleMillenniumButton and child.icon_name == "desktop_pet"),
		"1.3 Desktop pet has no standalone HUD button")
	_assert(pet_idx >= IsleNookPhoneScript.APPS_PER_PAGE and pet_idx == IsleNookPhoneScript.APPS.size() - 1 and phone._is_app_unlocked("desktop_pet"),
		"1.4 Desktop pet is unlocked in the last slot of phone page two")
	phone._page = 1
	phone._focus_idx = pet_idx
	phone._move_cursor(1, 0)
	_assert(phone._page == 0 and phone._focus_idx == 4,
		"1.4b Right arrow from desktop_pet on partial page 2 wraps cleanly to page 1")
	phone._page = 0
	phone._focus_idx = 1

	k.stamina.current = 5
	for res in [Vector2i(1320, 828), Vector2i(800, 500), Vector2i(540, 360)]:
		hud.size = Vector2(res)
		hud.modal_blocking = false
		hud.dialogue_open = false
		hud.in_interior = false
		hud.interior_editable = false
		var ha_out := hud.get_top_left_layout_audit()
		_assert(int(ha_out.get("overlaps", -1)) == 0 and int(ha_out.get("overflows", -1)) == 0, "1.5 HUD outdoor layout clean at %dx%d" % [res.x, res.y])
		hud.in_interior = true
		hud.interior_editable = true
		hud.home_stage = 1
		var ha_in := hud.get_top_left_layout_audit()
		_assert(int(ha_in.get("overlaps", -1)) == 0 and int(ha_in.get("overflows", -1)) == 0, "1.6 HUD indoor layout clean at %dx%d" % [res.x, res.y])
		hud.in_interior = false

	# 2. Unsupported platform & check-in phase guards
	_assert(not IsleDesktopPetModeScript.is_platform_supported(false), "2.1 Headless platform reports unsupported by default")
	var unsup_res: Dictionary = k.enter_desktop_pet_mode()
	_assert(
		not bool(unsup_res.get("ok", true))
		and String(unsup_res.get("reason", "")) == "unsupported_platform"
		and not k.is_desktop_pet_active()
		and game.upscaler_rect.visible
		and k.ui_root.visible,
		"2.2 Unsupported platform rejects entry cleanly without hiding island or UI"
	)

	var pet: IsleDesktopPetModeScript = k.desktop_pet_mode
	pet.allow_headless_sim_for_test = true

	var saved_phase: String = k.onboarding.phase
	k.onboarding.phase = IsleOnboardingScript.PHASE_CHECKIN
	var checkin_res: Dictionary = k.enter_desktop_pet_mode()
	_assert(
		not bool(checkin_res.get("ok", true))
		and String(checkin_res.get("reason", "")) == "not_active_homestead"
		and not k.is_desktop_pet_active(),
		"2.3 Check-in phase rejects desktop pet mode cleanly"
	)
	k.onboarding.phase = saved_phase

	# Materialize a few closed heavy modals + synthetic thumbnail texture before entering Desktop Pet Mode
	# to verify Tier-1 memory relief (cache eviction + suspended SubViewport shrink + visual loop pause).
	var _m_crit: Variant = k.ui_root.critterpedia_modal
	var _m_diy: Variant = k.ui_root.diy_modal
	var _m_pass: Variant = k.ui_root.passport_modal
	var _probe_img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	if k.thumb_baker != null:
		k.thumb_baker.textures["__pet_trim_probe__"] = ImageTexture.create_from_image(_probe_img)
	_assert(
		_m_crit != null and _m_diy != null and _m_pass != null
		and k.ui_root.has_modal_built("critterpedia_modal")
		and k.ui_root.has_modal_built("diy_modal")
		and k.ui_root.has_modal_built("passport_modal")
		and (k.thumb_baker == null or k.thumb_baker.textures.has("__pet_trim_probe__")),
		"2.4 Pre-built closed heavy modals and synthetic thumbnail cache ready for pet-mode trim check"
	)

	# 3. Use the phone's page control and tap the last icon.
	k.ui_root.toggle_phone()
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	tap.position = phone._page_next_rect.get_center()
	phone._gui_input(tap)
	_assert(phone._page == 0, "Page control waits for release")
	tap.pressed = false
	phone._gui_input(tap)
	tap.position = phone._app_rects.back().get_center()
	tap.pressed = true
	phone._gui_input(tap)
	_assert(phone.is_open and not k.is_desktop_pet_active(), "Pressing the app previews it before launch")
	tap.pressed = false
	phone._gui_input(tap)
	await process_frame
	_assert(k.is_desktop_pet_active() and pet.visible and not phone.is_open, "3.1 Tapping the page two icon closes the phone and enters Desktop Pet Mode")
	_assert(not game.upscaler_rect.visible and game.desktop_pet_mode_active, "3.2 Island display hidden while in Desktop Pet Mode")
	_assert(game.sub_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "3.3 Island 3D SubViewport continuous rendering stopped (UPDATE_DISABLED)")
	_assert(not k.ui_root.visible and k.ui_root.ui_sub_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "3.4 Game UI completely hidden and UI SubViewport stopped")
	_assert(k.camera_rig.desktop_pet_paused, "3.5 IsleCameraRig paused so tiny pet window never corrupts island pixel_scale")
	_assert(k.player_controller.input_blocked and not k.player_controller.rod_hold_enabled, "3.6 Player island world input & rod charging blocked in Desktop Pet Mode")
	_assert(not k.ui_root.is_input_blocked() and not k.hero_life.blocked(k), "3.7 Hero autonomous life is NOT blocked during Desktop Pet Mode")
	_assert(pet._mirror_actor != null and not pet._mirror_actor.is_processing() and pet._mirror_actor.shadow_mi.layers == 0 and pet._mirror_actor.pick_body.collision_layer == 0, "3.8 Desktop mirror is pure read-only renderer (no second simulation, shadow, or physics hitbox)")
	_assert(k.player_actor.is_visible_in_tree(), "3.9 Authoritative island player_actor remains visible in island World3D for on-demand Agent look")

	# 3.9b Pixelated rendering pipeline invariants (finer 32 px/m default, even low-res SubViewport, rigid pixel snap, centered mapping)
	var snap_px0 := pet.get_debug_snapshot()
	var vp_px0: Vector2i = snap_px0["pet_viewport_size"] as Vector2i
	var cmp_px0: Vector2i = snap_px0["pet_compact_size"] as Vector2i
	var exp_ppm0: float = IsleDesktopPetModeScript.PET_PX_PER_M_PRESETS[pet.zoom_index]
	var center_mapped: Vector2 = pet._pet_vp_to_stage_ui(Vector2(vp_px0) * 0.5)
	var expected_center: Vector2 = pet._get_pet_stage_ui_size() * 0.5
	var cam_local_0: Vector3 = pet._pet_cam.basis.inverse() * pet._pet_cam.position
	var cam_snap_err := maxf(
		absf(cam_local_0.x * exp_ppm0 - roundf(cam_local_0.x * exp_ppm0)),
		maxf(absf(cam_local_0.y * exp_ppm0 - roundf(cam_local_0.y * exp_ppm0)), absf(cam_local_0.z * exp_ppm0 - roundf(cam_local_0.z * exp_ppm0)))
	)
	_assert(
		bool(snap_px0["pixelation_enabled"])
		and bool(snap_px0["outline_enabled"])
		and vp_px0.x > 0 and vp_px0.y > 0
		and vp_px0.x < cmp_px0.x and vp_px0.y < cmp_px0.y
		and (vp_px0.x % 2 == 0) and (vp_px0.y % 2 == 0)
		and is_equal_approx(float(snap_px0["pet_px_per_m"]), exp_ppm0)
		and int(snap_px0["pet_pixel_scale"]) == IsleDesktopPetModeScript.PET_PIXEL_SCALES[pet.zoom_index]
		and pet._mirror_actor.voxel_rig.is_pixel_perfect_enabled()
		and cam_snap_err < 0.002
		and center_mapped.distance_to(expected_center) <= 1.0,
		"3.9b Pixelated desktop pet locks preset px/m (%.1f) on even low-res SubViewport with rigid rig/camera snap and exact center mapping" % exp_ppm0
	)

	# Ensure passthrough polygon built
	for _f in range(5):
		await process_frame
	_assert(pet.last_passthrough_polygon.size() >= 3, "3.10 Transparent mouse passthrough polygon computed (%d verts)" % pet.last_passthrough_polygon.size())

	var bar := pet._toolbar_rect_ui
	var gap_point := Vector2(bar.get_center().x, (bar.position.y + pet._last_mirror_char_rect.end.y) / 2.0)
	pet._on_overlay_mouse_exited()
	_assert(pet._in_hover_area(gap_point) and not pet._in_hover_area(Vector2.ONE),
		"3.11 Cursor can reach toolbar across clear space without latching at window edges")

	# 3.12-3.15 Tier-1 low-footprint relief invariants (2x2 suspended viewports, paused visual loops, evicted caches)
	_assert(
		game.sub_viewport.size == Vector2i(2, 2)
		and k.ui_root.ui_sub_viewport.size == Vector2i(2, 2),
		"3.12 Suspended island 3D and UI SubViewports shrink to 2x2 during Desktop Pet Mode"
	)
	var chem_node: Node = (k.interior_stage.get("_context_chemistry") as Node) if k.interior_stage != null else null
	var streaks: int = k.world_props._meteor_streaks.size()
	k.world_props.spawn_sky_meteor_streak(Vector3.ZERO)
	_assert(k.world_props._meteor_streaks.size() == streaks, "Paused visuals do not accumulate meteors")
	_assert(k.trigger_harbor_group_photo_capture("test").get("reason") == "desktop_pet_active", "Desktop pet cannot capture a disabled viewport")
	var out_chem_node: Node = (k.world_props.get("_context_chemistry") as Node) if k.world_props != null else null
	_assert(
		not game.is_processing()
		and not k.ui_root.is_processing()
		and not k.ui_root.hud.is_processing()
		and not k.ui_root.world_bubble_overlay.is_processing()
		and not k.world_props.is_processing()
		and (chem_node == null or not chem_node.is_processing())
		and (out_chem_node == null or not out_chem_node.is_processing()),
		"3.13 Pure-visual island/UI/world_props/chemistry _process loops pause during Desktop Pet Mode"
	)
	_assert(
		not k.ui_root.has_modal_built("critterpedia_modal")
		and not k.ui_root.has_modal_built("diy_modal")
		and not k.ui_root.has_modal_built("passport_modal")
		and k.ui_root.has_modal_built("nook_phone")
		and pet.last_trimmed_modals_count >= 3
		and (k.thumb_baker == null or (k.thumb_baker.textures.is_empty() and pet.last_trimmed_thumbs_count >= 1)),
		"3.14 Closed heavy modals and in-memory thumbnail textures are evicted while core controllers stay resident"
	)
	k.player_actor.show_dialogue_bubble("静默气泡唤醒测试", 1.5)
	await process_frame
	_assert(
		not k.ui_root.world_bubble_overlay.is_processing(),
		"3.15 Island actor bubble_changed does not wake hidden IsleWorldBubbleOverlay during Desktop Pet Mode"
	)
	k.player_actor.clear_pixel_bubble()

	# 4. Sync real appearance/wardrobe, props, actions (fishing, reading, sleeping) & bubbles
	var prev_rev: int = k.player_actor.appearance_revision
	var equip_res: Dictionary = k.session.commit_op("player", "pet_mode_equip_probe", func() -> Dictionary:
		k.closet.grant_garment("hat_straw", 2)
		k.closet.grant_garment("dress_sundress", 3)
		var r1: Dictionary = k.closet.equip_garment_smart("hat", "hat_straw", 2)
		var r2: Dictionary = k.closet.equip_garment_smart("outfit", "dress_sundress", 3)
		return {"ok": bool(r1.get("ok", false)) and bool(r2.get("ok", false))}
	)
	_assert(bool(equip_res.get("ok", false)), "4.0 Wardrobe outfit+dye change committed cleanly via IsleCloset")
	k._refresh_player_closet_appearance()
	await process_frame
	_assert(
		k.player_actor.appearance_revision > prev_rev
		and pet._mirror_actor._mirrored_appearance_rev == k.player_actor.appearance_revision
		and pet._mirror_actor.voxel_book != null
		and pet._mirror_actor.voxel_book.settings == k.player_actor.voxel_book.settings,
		"4.1 Live wardrobe/outfit changes sync 1:1 from authoritative player_actor to desktop mirror"
	)

	# 4.2 Real fishing action + rod + bite bubble
	k.player_actor.equip_handheld_prop(game.catalog, "fishing_rod")
	k.player_actor.set_fishing_motion_phase("biting", k.player_actor.current_anchor_pos + Vector3(0.0, 0.0, 2.0))
	k.player_actor.show_pixel_bubble("alert", "", 3.0)
	await process_frame
	var snap_fish := pet.get_debug_snapshot()
	var rod_mat: ShaderMaterial = pet._mirror_actor.equipped_prop_node.get_meta("voxel_tool_mat", null) as ShaderMaterial if pet._mirror_actor.equipped_prop_node != null else null
	_assert(
		String(snap_fish["mirror_equipped_prop"]) == "fishing_rod"
		and String(snap_fish["mirror_fishing_phase"]) == "biting"
		and String(snap_fish["last_bubble_sig"]).begins_with("alert|")
		and is_equal_approx(float(snap_fish["pet_px_per_m"]), IsleDesktopPetModeScript.PET_PX_PER_M_PRESETS[pet.zoom_index])
		and rod_mat != null and bool(rod_mat.get_shader_parameter("snap_to_pixel_grid")),
		"4.2 Fishing rod, biting motion phase, alert bubble, and preset pixel snap sync to desktop"
	)

	# 4.3 Real reading action (seated + book prop + reading posture + book bubble)
	k.player_actor.set_fishing_motion_phase("")
	k.player_actor.state = ValleyResidentActorScript.State.SITTING
	k.player_actor.set_activity_posture("reading")
	k.player_actor.equip_handheld_prop(game.catalog, "book")
	k.player_actor.show_pixel_bubble("book", "", 3.0)
	await process_frame
	var snap_read := pet.get_debug_snapshot()
	_assert(
		String(snap_read["mirror_equipped_prop"]) == "book"
		and bool(snap_read["mirror_seated"])
		and String(snap_read["mirror_posture"]) == "reading"
		and String(snap_read["last_bubble_sig"]).begins_with("book|"),
		"4.3 Seated reading pose, 3D book prop, and book bubble sync to desktop"
	)

	# 4.4 Real sleeping action (bed lying + napping + sleep bubble + low camera framing)
	k.player_actor.unequip_handheld_prop(false)
	k.player_actor.set_meta("resting_on_bed", true)
	k.player_actor.set_activity_posture("napping")
	k.player_actor.show_pixel_bubble("sleep", "", 5.0)
	for _f2 in range(12):
		await process_frame
	var snap_sleep := pet.get_debug_snapshot()
	_assert(
		bool(snap_sleep["mirror_lying"])
		and String(snap_sleep["mirror_posture"]) == "napping"
		and String(snap_sleep["last_bubble_sig"]).begins_with("sleep|")
		and pet._cam_cur_y < 1.05,
		"4.4 Bed sleeping/lying pose, sleep bubble, and lowered camera framing sync cleanly"
	)

	# 4.5 Click feedback while sleeping must NOT wake or move island hero
	var island_pos_before: Vector3 = k.player_actor.current_anchor_pos
	var hero_gen_before: int = k.hero_life.generation
	var sleep_click := pet.trigger_desktop_click_feedback()
	_assert(
		bool(sleep_click.get("ok", false))
		and bool(sleep_click.get("sleeping", false))
		and k.player_actor.current_anchor_pos == island_pos_before
		and k.hero_life.generation == hero_gen_before
		and bool(k.player_actor.get_meta("resting_on_bed", false)),
		"4.5 Desktop click while sleeping gives gentle feedback without waking or moving island hero"
	)

	# 4.6 Agent dialogue bubble sync + awake click feedback + drag presentation isolation
	k.player_actor.set_meta("resting_on_bed", false)
	k.player_actor.clear_activity_posture()
	k.player_actor.state = ValleyResidentActorScript.State.DRIVEN
	k.player_actor.show_dialogue_bubble("今天钓到一条大鲈鱼！", 4.0)
	await process_frame
	_assert(
		"今天钓到一条大鲈鱼！" in String(pet.get_debug_snapshot()["last_bubble_sig"]),
		"4.6 Authoritative speech bubble text syncs to desktop overlay"
	)

	k.player_actor.clear_pixel_bubble()
	var awake_click := pet.trigger_desktop_click_feedback()
	await process_frame
	_assert(
		bool(awake_click.get("ok", false))
		and not String(pet.last_click_emote).is_empty()
		and k.player_actor.active_bubble_info.is_empty()
		and k.player_actor.current_anchor_pos == island_pos_before
		and k.hero_life.generation == hero_gen_before,
		"4.7 Desktop awake click gives reaction without mutating island actor position, bubble, or hero_life"
	)

	pet.set_dragging_for_test(true)
	_assert(
		pet._dragging and pet._drag_weight > 0.5 and k.player_actor.pet_presentation_state == 0 and k.player_actor.current_anchor_pos == island_pos_before,
		"4.8 Desktop drag animates mirror only without altering island actor state or position"
	)
	pet.set_dragging_for_test(false)

	# 4.9 Scaling / zoom bounds + strict integer pixel_scale & px/m preservation across all 6 zoom presets (incl. mini sizes!)
	var z0: int = pet.zoom_index
	_assert(pet.step_zoom(1) and pet.zoom_index == z0 + 1, "4.9a Zoom up increments preset index cleanly")
	_assert(pet.step_zoom(-1) and pet.zoom_index == z0, "4.9b Zoom down restores preset index cleanly")
	pet.step_zoom(-10)
	_assert(pet.zoom_index == 0 and not pet.step_zoom(-1), "4.9c Zoom clamps cleanly at minimum preset")
	var zoom_scales_ok := true
	var min_sz_small_ok := IsleDesktopPetModeScript.BASE_SIZES[0].x <= 184 and IsleDesktopPetModeScript.BASE_SIZES[0].y <= 210
	for zi in range(IsleDesktopPetModeScript.BASE_SIZES.size()):
		var sz_snap := pet.get_debug_snapshot()
		var vp_zi: Vector2i = sz_snap["pet_viewport_size"] as Vector2i
		zoom_scales_ok = zoom_scales_ok and (
			int(sz_snap["pet_pixel_scale"]) == IsleDesktopPetModeScript.PET_PIXEL_SCALES[zi]
			and is_equal_approx(float(sz_snap["pet_px_per_m"]), IsleDesktopPetModeScript.PET_PX_PER_M_PRESETS[zi])
			and (vp_zi.x % 2 == 0) and (vp_zi.y % 2 == 0)
		)
		if zi < IsleDesktopPetModeScript.BASE_SIZES.size() - 1:
			pet.step_zoom(1)
	_assert(zoom_scales_ok and min_sz_small_ok, "4.9e All 6 zoom presets (down to 180x204 mini) lock strict integer PET_PIXEL_SCALES and preset px/m")
	_assert(pet.zoom_index == IsleDesktopPetModeScript.BASE_SIZES.size() - 1 and not pet.step_zoom(1), "4.9d Zoom clamps cleanly at maximum preset")
	pet.step_zoom(-2)

	# 4.10 Runtime pixelation toggle round-trip preserves mirror & low-res restoration
	pet.set_pixelation_enabled(false)
	await process_frame
	var snap_raw := pet.get_debug_snapshot()
	var raw_vp: Vector2i = snap_raw["pet_viewport_size"] as Vector2i
	var raw_cmp: Vector2i = snap_raw["pet_compact_size"] as Vector2i
	var raw_ok: bool = (not bool(snap_raw["pixelation_enabled"])) and (raw_vp == raw_cmp) and (not pet._mirror_actor.voxel_rig.is_pixel_perfect_enabled())
	pet.set_pixelation_enabled(true)
	await process_frame
	var snap_rest := pet.get_debug_snapshot()
	var rest_ok: bool = bool(snap_rest["pixelation_enabled"]) and is_equal_approx(float(snap_rest["pet_px_per_m"]), IsleDesktopPetModeScript.PET_PX_PER_M_PRESETS[pet.zoom_index]) and pet._mirror_actor.voxel_rig.is_pixel_perfect_enabled()
	_assert(raw_ok and rest_ok, "4.10 Pixelation toggle cleanly switches between native and fine pixel-perfect rendering")

	# 4.11 Dynamic idle FPS throttling (30 FPS active -> 12 FPS calm idle -> instant 30 FPS wake on click or walk)
	k.player_actor.state = ValleyResidentActorScript.State.DRIVEN
	k.player_actor.set_fishing_motion_phase("")
	k.player_actor.unequip_handheld_prop(false)
	k.player_actor.clear_pet_presentation()
	pet._intro_bar_ttl = 0.0
	pet._passthrough_dirty = false
	pet._hover_inside = false
	pet._menu_open = false
	pet._chat_open = false
	pet._lmb_down = false
	pet._dragging = false
	pet._drag_weight = 0.0
	pet._local_hop_timer = 0.0
	pet._local_blink_timer = 0.0
	pet._local_bubble_ttl = 0.0
	pet._idle_throttle_acc = 0.0
	pet._wake_pet_fps()
	pet._sync_pet_dynamic_fps(0.5, k.player_actor)
	var before_hold_fps: int = pet.current_pet_max_fps
	pet._sync_pet_dynamic_fps(IsleDesktopPetModeScript.PET_IDLE_HOLD_SEC, k.player_actor)
	var throttled_fps: int = pet.current_pet_max_fps
	var throttled_flag: bool = bool(pet.get_debug_snapshot().get("pet_idle_throttled", false))
	pet.trigger_desktop_click_feedback()
	var wake_click_fps: int = pet.current_pet_max_fps
	# Also verify walking wakes from throttled idle automatically
	pet._local_hop_timer = 0.0
	pet._local_blink_timer = 0.0
	pet._local_bubble_ttl = 0.0
	pet._sync_pet_dynamic_fps(IsleDesktopPetModeScript.PET_IDLE_HOLD_SEC + 0.2, k.player_actor)
	var rethrottled_fps: int = pet.current_pet_max_fps
	k.player_actor.state = ValleyResidentActorScript.State.WALKING
	pet._sync_pet_dynamic_fps(0.05, k.player_actor)
	var wake_walk_fps: int = pet.current_pet_max_fps
	k.player_actor.state = ValleyResidentActorScript.State.DRIVEN
	_assert(
		before_hold_fps == IsleDesktopPetModeScript.PET_MAX_FPS
		and throttled_fps == IsleDesktopPetModeScript.PET_IDLE_MAX_FPS
		and throttled_flag
		and wake_click_fps == IsleDesktopPetModeScript.PET_MAX_FPS
		and rethrottled_fps == IsleDesktopPetModeScript.PET_IDLE_MAX_FPS
		and wake_walk_fps == IsleDesktopPetModeScript.PET_MAX_FPS,
		"4.11 Dynamic idle FPS throttles 30->12 FPS after calm hold and wakes instantly to 30 FPS on click or walk"
	)

	# 5. Continuous island simulation during Desktop Pet Mode (time, day rollover, crops, partner autonomy, autosave)

	var hour_before: float = k.clock.get_hour_float()
	var expected_day: int = k.clock.day_key_for_local_sec(k.clock.get_local_unix_sec() + 86400 + 7200)
	var live_t_before: float = k._live_time_s
	var hero_elapsed: float = k.hero_life.elapsed
	for _f3 in range(5):
		await process_frame
	_assert(k._live_time_s > live_t_before, "5.1 IsleKernel simulation clock continues ticking during Desktop Pet Mode")

	_assert(k.hero_life.elapsed > hero_elapsed, "5.1a Hero life advances while island rendering is off")

	# Simulate cross-day rollover while staying in Desktop Pet Mode
	var cur_utc: int = k.clock.get_effective_utc_sec()
	k.clock.sim_now_utc_override = cur_utc + 86400 + 7200
	var roll_res: Dictionary = k.check_and_apply_day_rollover()
	_assert(
		bool(roll_res.get("ok", false))
		and k.clock.get_current_day_key() == expected_day
		and not is_equal_approx(k.clock.get_hour_float(), hour_before)
		and k.is_desktop_pet_active(),
		"5.2 Cross-day rollover & day/night progression run continuously while staying in Desktop Pet Mode"
	)

	# Verify deferred autosave flush still fires automatically during Desktop Pet Mode
	var gen_before_save: int = k.session.save_generation
	var def_res: Dictionary = k.session.commit_op("system", "pet_mode_autosave_probe", func() -> Dictionary:
		k.wallet.add_pocket_bells(10, false)
		return {"ok": true}
	, "", {}, true)
	_assert(bool(def_res.get("ok", false)) and k.session.dirty_unflushed, "5.3 Deferred op recorded during Desktop Pet Mode")
	k._autosave_flush_acc = 999.0
	await process_frame
	_assert(not k.session.dirty_unflushed and k.session.save_generation > gen_before_save, "5.4 Periodic autosave flushes cleanly to isolated temp save during Desktop Pet Mode")

	# Verify island walk initiated by hero_life / autonomy still executes while player world input is blocked
	var walk_start: Vector3 = k.player_actor.current_anchor_pos
	var walk_target: Vector3 = walk_start + Vector3(2.0, 0.0, 0.0)
	var nav_ok: bool = k.player_controller.walk_to_world_point(walk_target, false, true)
	if nav_ok:
		for _f4 in range(15):
			await process_frame
		_assert(k.player_actor.current_anchor_pos.distance_to(walk_start) > 0.08, "5.5 Autonomous/Agent pathfinding movement still advances player_actor on island while Desktop Pet Mode is active")
		k.player_controller.cancel_click_walk(true)
	else:
		_assert(false, "5.5 Expected reachable walk target on the fixed test island")

	# 6. Exit Desktop Pet Mode & restore full Isle window, visuals, UI, and input
	var exit_res: Dictionary = k.exit_desktop_pet_mode()
	await process_frame
	_assert(bool(exit_res.get("ok", false)) and not k.is_desktop_pet_active() and not pet.visible, "6.1 exit_desktop_pet_mode() returns cleanly to the same Isle session")
	_assert(game.upscaler_rect.visible and not game.desktop_pet_mode_active and game.sub_viewport.render_target_update_mode != SubViewport.UPDATE_DISABLED, "6.2 Island 3D rendering and display fully restored")
	_assert(k.ui_root.visible and k.ui_root.ui_sub_viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "6.3 Game UI visibility and rendering fully restored")
	_assert(not k.camera_rig.desktop_pet_paused and not k.player_controller.input_blocked, "6.4 IsleCameraRig and player world input fully restored")
	_assert(root.mouse_passthrough_polygon.is_empty(), "6.5 Window mouse_passthrough_polygon cleared on exit")
	_assert(k.clock.get_current_day_key() == expected_day, "6.6 Same session preserved island day/state progress after returning")
	var chem_node_ex: Node = (k.interior_stage.get("_context_chemistry") as Node) if k.interior_stage != null else null
	var out_chem_ex: Node = (k.world_props.get("_context_chemistry") as Node) if k.world_props != null else null
	_assert(
		game.sub_viewport.size.x >= 16 and game.sub_viewport.size.y >= 16
		and k.ui_root.ui_sub_viewport.size.x >= 16 and k.ui_root.ui_sub_viewport.size.y >= 16
		and (pet._pet_viewport == null or pet._pet_viewport.size == Vector2i(2, 2))
		and game.is_processing()
		and k.ui_root.is_processing()
		and k.ui_root.hud.is_processing()
		and k.world_props.is_processing()
		and (chem_node_ex == null or chem_node_ex.is_processing())
		and (out_chem_ex == null or out_chem_ex.is_processing()),
		"6.7 Suspended SubViewport sizes, pet 2x2 release, and paused visual _process loops fully restored on return"
	)
	k.ui_root.open_critterpedia()
	var crit_rebuilt_ok: bool = k.ui_root.has_modal_built("critterpedia_modal") and k.ui_root.is_modal_open("critterpedia_modal")
	k.ui_root.close_all_modals(true)
	_assert(crit_rebuilt_ok, "6.8 Evicted heavy modal rebuilds and opens seamlessly on demand after returning to island")

	# 7. Re-enter via NookPhone app and exit via Escape key + test shutdown cleanup while active
	phone.open_phone()
	phone._launch_idx(pet_idx)
	await process_frame
	_assert(k.is_desktop_pet_active(), "7.1 Launching 'desktop_pet' from NookPhone enters Desktop Pet Mode")
	var esc_ev := InputEventKey.new()
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	pet._input(esc_ev)
	await process_frame
	_assert(not k.is_desktop_pet_active() and game.upscaler_rect.visible and k.ui_root.visible, "7.2 Pressing Escape in Desktop Pet Mode returns cleanly to Isle")

	# Shutdown while active must restore cleanly without leaving flags stuck
	k.enter_desktop_pet_mode()
	await process_frame
	_assert(k.is_desktop_pet_active(), "7.3 Re-entered Desktop Pet Mode prior to shutdown test")
	k.shutdown_kernel()
	_assert(not game.desktop_pet_mode_active and game.upscaler_rect.visible and root.mouse_passthrough_polygon.is_empty(), "7.4 shutdown_kernel() cleanly exits Desktop Pet Mode and restores window/renderer")

	game.free()
	_cleanup_temp_dir(_temp_save_dir)
	print("ISLE_DESKTOP_PET_MODE_CHECK pass=%d fail=%d" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
