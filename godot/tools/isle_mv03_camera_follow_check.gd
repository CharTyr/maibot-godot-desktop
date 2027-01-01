extends SceneTree
## MV-03 Camera Follow HUD Feedback, Off-Screen Hero Indicator & Idle Auto-Follow Regression Gate.
## Verifies:
##   1. Top-left _recenter_btn visual state sync (normal <-> mint + led_active + consumer tooltips),
##      toggle-in-place unlock, and immediate manual-pan detach across pan/mouse-pan/focus_world_pos.
##   2. Off-screen hero direction indicator pill coordinate mapping at 1320x828 / 1280x720 / 540x360,
##      hysteresis (zero edge flicker), HUD obstacle clearance, mode suppressions, and click-to-recenter
##      input consumption (never triggers ground walk behind pill).
##   3. Auto-return to gentle soft follow after camera stillness (12.0s default, configurable),
##      user-activity resets, modal/camera-mode/decor/building-place/indoor suppressions,
##      gentle glide speed & clean handoff, and instant cancel on manual pan.
##   4. Steady-state 140-frame idle check confirming 0 unnecessary IsleHud redraws while hero is on-screen.

const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
const IsleHudScript = preload("res://scripts/isle/ui/isle_hud.gd")
const MainScript = preload("res://scripts/main_valley_v3.gd")


class DisplayProbe extends MainScript:
	var ratio := 1.0
	var reads := 0

	func _ready() -> void:
		_build_viewport_pipeline()

	func _read_device_pixel_ratio() -> float:
		reads += 1
		return ratio


var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		var msg := "%s%s" % [label, (" — " + detail) if not detail.is_empty() else ""]
		_failures.append(msg)
		push_error("[FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _frames(n: int = 4) -> void:
	for _i in range(n):
		await process_frame


func _set_res(w: int, h: int) -> void:
	root.content_scale_size = Vector2i(w, h)
	root.size = Vector2i(w, h)
	await _frames(6)


func _step_camera_sim(cam_rig: Node, total_s: float, dt: float = 1.0 / 60.0) -> void:
	var t := 0.0
	while t < total_s:
		var step := minf(dt, total_s - t)
		cam_rig._process(step)
		t += step


func _step_hud_sim(hud: Control, total_s: float, dt: float = 1.0 / 60.0) -> void:
	var t := 0.0
	while t < total_s:
		var step := minf(dt, total_s - t)
		hud._process(step)
		t += step


func _run_all() -> void:
	var game_scn := load("res://scenes/main.tscn") as PackedScene
	var game: Control = game_scn.instantiate() as Control
	root.add_child(game)
	await _frames(4)
	var boot_r: Dictionary = game.boot_isle_kernel(PackedStringArray(["--isle", "--volatile-world", "--isle-layout=0", "--no-resident-gateway"]))
	var k = game.get("isle_kernel")
	await _frames(8)
	_check(bool(boot_r.get("ok", false)) and k != null and k.player_actor != null and k.camera_rig != null and k.ui_root != null, "boot_isle_kernel_ok")
	if k == null or k.camera_rig == null or k.ui_root == null:
		quit(1)
		return

	var cam_rig: IsleCameraRigScript = k.camera_rig
	var hud: IsleHudScript = k.ui_root.hud
	var ui_root = k.ui_root
	var ctrl = k.player_controller
	var actor = k.player_actor
	if k.hero_life != null:
		k.hero_life.interrupt(k, true)
	ctrl.cancel_click_walk(true)
	await _set_res(1320, 828)

	# =========================================================================
	# 1. Top-Left _recenter_btn Follow State Sync, Toggle & Manual Pan Detach
	# =========================================================================
	cam_rig.set_follow_actor(true)
	cam_rig.snap_immediate(actor.current_anchor_pos)
	await _frames(3)
	_check(
		hud._recenter_btn.visible
		and hud._recenter_btn.tone == "mint"
		and hud._recenter_btn.show_led
		and hud._recenter_btn.led_active
		and hud._recenter_btn.hover_label == "跟随主角中"
		and hud._recenter_btn.tooltip_text.is_empty(),
		"recenter_btn_active_follow_style",
		"vis=%s tone=%s led=%s tip=%s" % [str(hud._recenter_btn.visible), hud._recenter_btn.tone, str(hud._recenter_btn.led_active), hud._recenter_btn.hover_label]
	)

	# Toggle OFF via button click unlocks free camera in place without jumping
	var cam_before_unlock: Vector3 = cam_rig.locked_target_pos
	hud._recenter_btn.pressed.emit()
	await _frames(2)
	_check(
		not cam_rig.follow_actor
		and cam_rig.locked_target_pos.distance_to(cam_before_unlock) < 0.02
		and hud._recenter_btn.tone == "normal"
		and not hud._recenter_btn.led_active
		and hud._recenter_btn.hover_label == "定位并跟随"
		and hud._recenter_btn.tooltip_text.is_empty(),
		"recenter_btn_toggle_off_unlocks_in_place",
		"follow=%s tone=%s led=%s tip=%s" % [str(cam_rig.follow_actor), hud._recenter_btn.tone, str(hud._recenter_btn.led_active), hud._recenter_btn.hover_label]
	)

	# Pan far away, then click button -> flies smoothly back & enables follow
	cam_rig.pan_by_input(Vector2(1.0, 0.0), true, 0.8)
	_step_camera_sim(cam_rig, 0.4)
	var dist_after_pan: float = cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor())
	_check(dist_after_pan > 8.0 and not cam_rig.follow_actor, "pan_moves_camera_far_away", "dist=%.2fm" % dist_after_pan)

	hud._recenter_btn.pressed.emit()
	_check(
		cam_rig.follow_actor
		and hud._recenter_btn.tone == "mint"
		and hud._recenter_btn.led_active
		and hud._recenter_btn.hover_label == "跟随主角中"
		and hud._recenter_btn.tooltip_text.is_empty(),
		"recenter_btn_toggle_on_enables_follow_and_lights_led"
	)
	_step_camera_sim(cam_rig, 0.7)
	_check(cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor()) < 0.35, "recenter_btn_flies_smoothly_to_hero", "dist=%.2fm" % cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor()))

	# Manual pan / MMB pan / focus_world_pos all immediately detach follow & sync HUD
	cam_rig.pan_by_input(Vector2(-1.0, 0.0), false, 0.2)
	_check(not cam_rig.follow_actor and hud._recenter_btn.tone == "normal" and not hud._recenter_btn.led_active, "wasd_pan_detaches_follow_and_updates_hud")

	cam_rig.set_follow_actor(true)
	_check(hud._recenter_btn.tone == "mint" and hud._recenter_btn.led_active, "set_follow_actor_true_syncs_hud")
	cam_rig.begin_mouse_pan()
	cam_rig.end_mouse_pan()
	_check(not cam_rig.follow_actor and hud._recenter_btn.tone == "normal" and not hud._recenter_btn.led_active, "mouse_pan_detaches_follow_and_updates_hud")

	cam_rig.set_follow_actor(true)
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(12.0, 0.0, 0.0), false)
	_check(not cam_rig.follow_actor and hud._recenter_btn.tone == "normal" and not hud._recenter_btn.led_active, "focus_world_pos_detaches_follow_and_updates_hud")

	# =========================================================================
	# 2. Off-Screen Hero Indicator: Placement, Angle, Hysteresis, Obstacles & Click
	# =========================================================================
	cam_rig.set_follow_actor(true)
	cam_rig.snap_immediate(actor.current_anchor_pos)
	_step_hud_sim(hud, 0.25)
	_check(not hud.is_offscreen_indicator_visible(), "offscreen_indicator_hidden_when_hero_centered")

	# Move camera far EAST (+28m) so hero is off-screen to the WEST
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(28.0, 0.0, 0.0), true)
	_step_hud_sim(hud, 0.25)
	var safe_1320: Rect2 = hud.get_offscreen_safe_rect()
	var ind_west: Vector2 = hud.get_offscreen_indicator_center()
	var ang_west: float = hud.get_offscreen_indicator_angle()
	_check(
		hud.is_offscreen_indicator_visible()
		and absf(ind_west.x - safe_1320.position.x) <= 2.0
		and absf(absf(ang_west) - PI) < 0.30,
		"offscreen_indicator_west_edge_and_angle",
		"vis=%s pos=%s safe_x=%.1f ang=%.2f" % [str(hud.is_offscreen_indicator_visible()), str(ind_west), safe_1320.position.x, ang_west]
	)

	# Verify zero overlap between pill body and top-left / bottom-left / minimap HUD chrome
	var pill_box_w := Rect2(ind_west - Vector2(14.0, 14.0), Vector2(28.0, 28.0))
	var overlap_chrome := false
	for b in [hud._phone_btn, hud._settings_btn, hud._recenter_btn, hud._pockets_btn, hud._tools_btn]:
		if b != null and b.visible and pill_box_w.intersects(Rect2(b.position, b.size)):
			overlap_chrome = true
	if hud._should_draw_minimap() and pill_box_w.intersects(hud._minimap_rect):
		overlap_chrome = true
	_check(not overlap_chrome, "offscreen_indicator_avoids_hud_chrome_west")

	# [P2-2] Sweep SE/S/ESE hero angles at 1320x828: full union hit rect + arrow poly + >=4px breathing gap have 0 overlap with minimap,
	# and clicking the minimap's top-left corner closest to the indicator triggers map_pressed (never stolen by arrow tip)!
	var se_offsets: Array[Vector3] = [
		Vector3(-28.0, 0.0, 0.0),
		Vector3(-24.0, 0.0, -14.0),
		Vector3(-22.0, 0.0, -32.0),
		Vector3(-16.0, 0.0, -44.0),
		Vector3(0.0, 0.0, -46.0),
	]
	var se_all_clear := true
	var se_fail_detail := ""
	for off_v in se_offsets:
		cam_rig.focus_world_pos((actor.current_anchor_pos as Vector3) + off_v, true)
		_step_hud_sim(hud, 0.25)
		var u_rect: Rect2 = hud.get_offscreen_indicator_rect()
		var ind_c_se: Vector2 = hud.get_offscreen_indicator_center()
		var poly_in_mm := false
		for pv in hud._offscreen_arrow_hit_poly:
			if hud._minimap_rect.has_point(ind_c_se + pv):
				poly_in_mm = true
		if not hud.is_offscreen_indicator_visible() or u_rect.intersects(hud._minimap_rect) or u_rect.grow(3.5).intersects(hud._minimap_rect) or poly_in_mm:
			se_all_clear = false
			se_fail_detail = "off=%s u_rect=%s minimap=%s poly_in_mm=%s" % [str(off_v), str(u_rect), str(hud._minimap_rect), str(poly_in_mm)]
			break
	_check(se_all_clear, "offscreen_indicator_avoids_minimap_at_se_corner", se_fail_detail)

	# Click minimap's closest corner while hero is SE -> must open map, never stolen by off-screen arrow!
	cam_rig.focus_world_pos((actor.current_anchor_pos as Vector3) + Vector3(-22.0, 0.0, -20.0), true)
	_step_hud_sim(hud, 0.25)
	var mm_corner_state := {"map": 0, "pill": 0}
	var mm_c_cb := func() -> void: mm_corner_state["map"] = int(mm_corner_state["map"]) + 1
	var pill_c_cb := func() -> void: mm_corner_state["pill"] = int(mm_corner_state["pill"]) + 1
	hud.map_pressed.connect(mm_c_cb)
	hud.offscreen_indicator_pressed.connect(pill_c_cb)
	var mm_corner_scr: Vector2 = ui_root.ui_to_screen(hud._minimap_rect.position + Vector2(4.0, 4.0))
	var mb_mmc_d := InputEventMouseButton.new()
	mb_mmc_d.button_index = MOUSE_BUTTON_LEFT
	mb_mmc_d.pressed = true
	mb_mmc_d.position = mm_corner_scr
	mb_mmc_d.global_position = mm_corner_scr
	root.push_input(mb_mmc_d, false)
	var mb_mmc_u := InputEventMouseButton.new()
	mb_mmc_u.button_index = MOUSE_BUTTON_LEFT
	mb_mmc_u.pressed = false
	mb_mmc_u.position = mm_corner_scr
	mb_mmc_u.global_position = mm_corner_scr
	root.push_input(mb_mmc_u, false)
	await _frames(2)
	hud.map_pressed.disconnect(mm_c_cb)
	hud.offscreen_indicator_pressed.disconnect(pill_c_cb)
	ui_root.close_all_modals(true)
	_check(
		int(mm_corner_state["map"]) == 1 and int(mm_corner_state["pill"]) == 0,
		"p2_2_minimap_corner_click_not_stolen_by_arrow_tip",
		"map=%d pill=%d" % [int(mm_corner_state["map"]), int(mm_corner_state["pill"])]
	)

	# Hysteresis check: edge deadband prevents flicker
	cam_rig.snap_immediate(actor.current_anchor_pos)
	_step_hud_sim(hud, 0.25)
	_check(not hud._offscreen_active, "hysteresis_starts_onscreen")
	# Binary search x offset where hero projects right around -6px (just outside viewport, < 14px enter threshold)
	var lo_x := 0.0
	var hi_x := 35.0
	for _bi in range(18):
		var mid_x := (lo_x + hi_x) * 0.5
		cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(mid_x, 0.0, 0.0), true)
		var pr := hud._project_hero_to_hud()
		var hx: float = (pr["pos"] as Vector2).x
		if hx > -6.0:
			lo_x = mid_x
		else:
			hi_x = mid_x
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(hi_x, 0.0, 0.0), true)
	var hx_just_out: float = (hud._project_hero_to_hud()["pos"] as Vector2).x
	_step_hud_sim(hud, 0.05)
	_check(hx_just_out < 0.0 and hx_just_out > -14.0 and not hud._offscreen_active, "hysteresis_does_not_enter_within_14px", "hx=%.2f" % hx_just_out)

	# Push further past -14px -> enters off-screen
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(hi_x + 3.0, 0.0, 0.0), true)
	var hx_far_out: float = (hud._project_hero_to_hud()["pos"] as Vector2).x
	_step_hud_sim(hud, 0.10)
	_check(hx_far_out < -14.0 and hud._offscreen_active, "hysteresis_enters_beyond_14px", "hx=%.2f" % hx_far_out)

	# Pull back inside edge to ~+8px (< 18px exit threshold) -> stays active without flickering off
	lo_x = 0.0
	for _bi2 in range(18):
		var mid_x2 := (lo_x + hi_x) * 0.5
		cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(mid_x2, 0.0, 0.0), true)
		var hx2: float = (hud._project_hero_to_hud()["pos"] as Vector2).x
		if hx2 > 8.0:
			lo_x = mid_x2
		else:
			hi_x = mid_x2
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(lo_x, 0.0, 0.0), true)
	var hx_just_in: float = (hud._project_hero_to_hud()["pos"] as Vector2).x
	_step_hud_sim(hud, 0.05)
	_check(hx_just_in > 0.0 and hx_just_in < 18.0 and hud._offscreen_active, "hysteresis_holds_active_until_18px_inside", "hx=%.2f" % hx_just_in)

	# Pull comfortably inside (> 18px) -> exits off-screen cleanly
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(maxf(0.0, lo_x - 4.0), 0.0, 0.0), true)
	var hx_safe_in: float = (hud._project_hero_to_hud()["pos"] as Vector2).x
	_step_hud_sim(hud, 0.16)
	_check(hx_safe_in > 18.0 and not hud._offscreen_active and not hud.is_offscreen_indicator_visible(), "hysteresis_exits_cleanly_past_18px", "hx=%.2f" % hx_safe_in)

	# Suppression checks when hero is off-screen
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(28.0, 0.0, 0.0), true)
	_step_hud_sim(hud, 0.25)
	_check(hud.is_offscreen_indicator_visible(), "offscreen_visible_before_suppression_tests")

	ui_root.open_camera_mode()
	_step_hud_sim(hud, 0.05)
	_check(not hud.is_offscreen_indicator_visible(), "offscreen_hidden_in_camera_mode")
	ui_root.close_all_modals(true)
	_step_hud_sim(hud, 0.25)
	_check(hud.is_offscreen_indicator_visible(), "offscreen_restored_after_camera_mode")

	hud.set_building_place_banner({"text": "放置测试", "valid": true})
	_step_hud_sim(hud, 0.05)
	_check(not hud.is_offscreen_indicator_visible(), "offscreen_hidden_during_building_placement")
	hud.set_building_place_banner({})
	_step_hud_sim(hud, 0.25)
	_check(hud.is_offscreen_indicator_visible(), "offscreen_restored_after_building_placement")

	hud.in_interior = true
	_step_hud_sim(hud, 0.05)
	_check(not hud.is_offscreen_indicator_visible(), "offscreen_hidden_indoors")
	hud.in_interior = false
	_step_hud_sim(hud, 0.25)
	_check(hud.is_offscreen_indicator_visible(), "offscreen_restored_outdoors")

	# Click on off-screen pill consumes input (never triggers world ground click), recenters & enables follow!
	var ground_click_state := {"count": 0}
	var ground_cb := func(_sp: Vector2, _h: Dictionary) -> void:
		ground_click_state["count"] = int(ground_click_state["count"]) + 1
	ctrl.world_left_clicked.connect(ground_cb)
	var pill_screen_pt: Vector2 = ui_root.ui_to_screen(hud.get_offscreen_indicator_center())
	var mb_down := InputEventMouseButton.new()
	mb_down.button_index = MOUSE_BUTTON_LEFT
	mb_down.pressed = true
	mb_down.position = pill_screen_pt
	mb_down.global_position = pill_screen_pt
	root.push_input(mb_down, false)
	var mb_up := InputEventMouseButton.new()
	mb_up.button_index = MOUSE_BUTTON_LEFT
	mb_up.pressed = false
	mb_up.position = pill_screen_pt
	mb_up.global_position = pill_screen_pt
	root.push_input(mb_up, false)
	await _frames(3)
	_check(
		int(ground_click_state["count"]) == 0
		and cam_rig.follow_actor
		and hud._recenter_btn.tone == "mint"
		and hud._recenter_btn.led_active,
		"offscreen_pill_click_consumes_input_and_enables_follow",
		"ground_clicks=%d follow=%s tone=%s led=%s" % [int(ground_click_state["count"]), str(cam_rig.follow_actor), hud._recenter_btn.tone, str(hud._recenter_btn.led_active)]
	)
	_step_camera_sim(cam_rig, 0.8)
	_step_hud_sim(hud, 0.25)
	_check(
		cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor()) < 0.35
		and not hud.is_offscreen_indicator_visible(),
		"offscreen_pill_click_glides_back_and_hides_pill",
		"dist=%.2fm vis=%s" % [cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor()), str(hud.is_offscreen_indicator_visible())]
	)

	# [P2-1] Clicking the visible outer directional arrow tip (~21-23 HUD px from pill center) hits indicator & never triggers ground walk!
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(28.0, 0.0, 0.0), true)
	_step_hud_sim(hud, 0.25)
	var ind_c_tip: Vector2 = hud.get_offscreen_indicator_center()
	var arrow_tip_hud: Vector2 = hud.get_offscreen_arrow_tip_pos()
	var tip_dist_hud: float = arrow_tip_hud.distance_to(ind_c_tip)
	var click_tip_hud: Vector2 = ind_c_tip.lerp(arrow_tip_hud, 0.94)
	var click_tip_scr: Vector2 = ui_root.ui_to_screen(click_tip_hud)
	ground_click_state["count"] = 0
	var mb_tip_d := InputEventMouseButton.new()
	mb_tip_d.button_index = MOUSE_BUTTON_LEFT
	mb_tip_d.pressed = true
	mb_tip_d.position = click_tip_scr
	mb_tip_d.global_position = click_tip_scr
	root.push_input(mb_tip_d, false)
	var mb_tip_u := InputEventMouseButton.new()
	mb_tip_u.button_index = MOUSE_BUTTON_LEFT
	mb_tip_u.pressed = false
	mb_tip_u.position = click_tip_scr
	mb_tip_u.global_position = click_tip_scr
	root.push_input(mb_tip_u, false)
	await _frames(3)
	_check(
		tip_dist_hud >= 21.0
		and int(ground_click_state["count"]) == 0
		and cam_rig.follow_actor,
		"p2_1_clicking_outer_arrow_tip_hits_indicator_not_ground",
		"tip_dist=%.2f ground_clicks=%d follow=%s" % [tip_dist_hud, int(ground_click_state["count"]), str(cam_rig.follow_actor)]
	)

	# [P1] Touch press on pill + fast swipe drag + release consumes ALL drag/release events without leaking to IslePlayerController,
	# and subsequent ground clicks still work cleanly! Plus touch-emulated mouse never double-fires!
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(28.0, 0.0, 0.0), true)
	_step_hud_sim(hud, 0.25)
	var touch_pill_scr: Vector2 = ui_root.ui_to_screen(hud.get_offscreen_indicator_center())
	var st_down := InputEventScreenTouch.new()
	st_down.index = 0
	st_down.pressed = true
	st_down.position = touch_pill_scr
	root.push_input(st_down, false)
	for di in range(1, 5):
		var sd_ev := InputEventScreenDrag.new()
		sd_ev.index = 0
		sd_ev.position = touch_pill_scr + Vector2(float(di) * 32.0, float(di) * 14.0)
		sd_ev.relative = Vector2(32.0, 14.0)
		root.push_input(sd_ev, false)
	var st_up := InputEventScreenTouch.new()
	st_up.index = 0
	st_up.pressed = false
	st_up.position = touch_pill_scr + Vector2(128.0, 56.0)
	root.push_input(st_up, false)
	await _frames(3)
	_check(
		ctrl._touch_points.is_empty()
		and not ctrl._touch_pan_active
		and hud._offscreen_touch_idx == -1
		and not cam_rig.follow_actor,
		"p1_touch_swipe_off_pill_does_not_leak_drag_or_orphan_touch",
		"touch_pts=%d pan_act=%s hud_idx=%d follow=%s" % [ctrl._touch_points.size(), str(ctrl._touch_pan_active), hud._offscreen_touch_idx, str(cam_rig.follow_actor)]
	)

	# Post-swipe real ground click must still dispatch to world_left_clicked!
	ground_click_state["count"] = 0
	var open_ground_scr := Vector2(660.0, 414.0)
	var mb_g_d := InputEventMouseButton.new()
	mb_g_d.button_index = MOUSE_BUTTON_LEFT
	mb_g_d.pressed = true
	mb_g_d.position = open_ground_scr
	mb_g_d.global_position = open_ground_scr
	root.push_input(mb_g_d, false)
	var mb_g_u := InputEventMouseButton.new()
	mb_g_u.button_index = MOUSE_BUTTON_LEFT
	mb_g_u.pressed = false
	mb_g_u.position = open_ground_scr
	mb_g_u.global_position = open_ground_scr
	root.push_input(mb_g_u, false)
	await _frames(2)
	ctrl.cancel_click_walk(true)
	_check(
		int(ground_click_state["count"]) >= 1,
		"p1_post_swipe_ground_click_still_works",
		"ground_clicks=%d" % int(ground_click_state["count"])
	)

	# Touch tap + Godot touch-emulated mouse button must fire offscreen_indicator_pressed strictly ONCE
	var pill_fire_state := {"count": 0}
	var pill_fire_cb := func() -> void:
		pill_fire_state["count"] = int(pill_fire_state["count"]) + 1
	hud.offscreen_indicator_pressed.connect(pill_fire_cb)
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(28.0, 0.0, 0.0), true)
	_step_hud_sim(hud, 0.25)
	var tap_scr: Vector2 = ui_root.ui_to_screen(hud.get_offscreen_indicator_center())
	ground_click_state["count"] = 0
	var st_tap_d := InputEventScreenTouch.new()
	st_tap_d.index = 1
	st_tap_d.pressed = true
	st_tap_d.position = tap_scr
	root.push_input(st_tap_d, false)
	var em_mb_d := InputEventMouseButton.new()
	em_mb_d.device = InputEvent.DEVICE_ID_EMULATION
	em_mb_d.button_index = MOUSE_BUTTON_LEFT
	em_mb_d.pressed = true
	em_mb_d.position = tap_scr
	em_mb_d.global_position = tap_scr
	root.push_input(em_mb_d, false)
	var st_tap_u := InputEventScreenTouch.new()
	st_tap_u.index = 1
	st_tap_u.pressed = false
	st_tap_u.position = tap_scr
	root.push_input(st_tap_u, false)
	var em_mb_u := InputEventMouseButton.new()
	em_mb_u.device = InputEvent.DEVICE_ID_EMULATION
	em_mb_u.button_index = MOUSE_BUTTON_LEFT
	em_mb_u.pressed = false
	em_mb_u.position = tap_scr
	em_mb_u.global_position = tap_scr
	root.push_input(em_mb_u, false)
	await _frames(3)
	hud.offscreen_indicator_pressed.disconnect(pill_fire_cb)
	_check(
		int(pill_fire_state["count"]) == 1
		and int(ground_click_state["count"]) == 0
		and cam_rig.follow_actor,
		"p1_touch_tap_plus_emulated_mouse_fires_once_no_ground_leak",
		"fires=%d ground_clicks=%d follow=%s" % [int(pill_fire_state["count"]), int(ground_click_state["count"]), str(cam_rig.follow_actor)]
	)

	# [P2-1] Immediately tapping minimap (~33ms / 2 frames later) with ScreenTouch + DEVICE_ID_EMULATION MUST fire map_pressed once and 0 ground clicks!
	var rapid_mm_state := {"map": 0}
	var rapid_mm_cb := func() -> void: rapid_mm_state["map"] = int(rapid_mm_state["map"]) + 1
	hud.map_pressed.connect(rapid_mm_cb)
	ground_click_state["count"] = 0
	var mm_tap_scr: Vector2 = ui_root.ui_to_screen(hud._minimap_rect.get_center())
	var st_mm_d := InputEventScreenTouch.new()
	st_mm_d.index = 2
	st_mm_d.pressed = true
	st_mm_d.position = mm_tap_scr
	root.push_input(st_mm_d, false)
	var em_mm_d := InputEventMouseButton.new()
	em_mm_d.device = InputEvent.DEVICE_ID_EMULATION
	em_mm_d.button_index = MOUSE_BUTTON_LEFT
	em_mm_d.pressed = true
	em_mm_d.position = mm_tap_scr
	em_mm_d.global_position = mm_tap_scr
	root.push_input(em_mm_d, false)
	var st_mm_u := InputEventScreenTouch.new()
	st_mm_u.index = 2
	st_mm_u.pressed = false
	st_mm_u.position = mm_tap_scr
	root.push_input(st_mm_u, false)
	var em_mm_u := InputEventMouseButton.new()
	em_mm_u.device = InputEvent.DEVICE_ID_EMULATION
	em_mm_u.button_index = MOUSE_BUTTON_LEFT
	em_mm_u.pressed = false
	em_mm_u.position = mm_tap_scr
	em_mm_u.global_position = mm_tap_scr
	root.push_input(em_mm_u, false)
	await _frames(2)
	hud.map_pressed.disconnect(rapid_mm_cb)
	ctrl.world_left_clicked.disconnect(ground_cb)
	_check(
		int(rapid_mm_state["map"]) == 1
		and ui_root.is_modal_open("map_modal")
		and int(ground_click_state["count"]) == 0,
		"p2_1_rapid_minimap_tap_after_indicator_tap_opens_map_no_ground_leak",
		"map=%d open=%s ground=%d" % [int(rapid_mm_state["map"]), str(ui_root.is_modal_open("map_modal")), int(ground_click_state["count"])]
	)
	ui_root.close_all_modals(true)

	# Multi-resolution verification (1280x720 and 540x360)
	for res_v in [Vector2i(1280, 720), Vector2i(540, 360)]:
		await _set_res(res_v.x, res_v.y)
		cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(-28.0, 0.0, 0.0), true)
		_step_hud_sim(hud, 0.25)
		var sr_r: Rect2 = hud.get_offscreen_safe_rect()
		var ind_r: Vector2 = hud.get_offscreen_indicator_center()
		var ang_r: float = hud.get_offscreen_indicator_angle()
		_check(
			hud.is_offscreen_indicator_visible()
			and absf(ind_r.x - sr_r.end.x) <= 2.0
			and absf(ang_r) < 0.30,
			"offscreen_indicator_accurate_at_%dx%d" % [res_v.x, res_v.y],
			"pos=%s safe_end_x=%.1f ang=%.2f hud_sz=%s" % [str(ind_r), sr_r.end.x, ang_r, str(hud.size)]
		)
		# Click works at 540x360 compact resolution too!
		var click_pt_r: Vector2 = ui_root.ui_to_screen(ind_r)
		var ev_r := InputEventMouseButton.new()
		ev_r.button_index = MOUSE_BUTTON_LEFT
		ev_r.pressed = true
		ev_r.position = click_pt_r
		ev_r.global_position = click_pt_r
		root.push_input(ev_r, false)
		var ev_ru := InputEventMouseButton.new()
		ev_ru.button_index = MOUSE_BUTTON_LEFT
		ev_ru.pressed = false
		ev_ru.position = click_pt_r
		ev_ru.global_position = click_pt_r
		root.push_input(ev_ru, false)
		await _frames(2)
		_check(cam_rig.follow_actor, "offscreen_pill_click_works_at_%dx%d" % [res_v.x, res_v.y])

	await _set_res(1320, 828)

	# [P2-3 Terraforming Bar & Swatch Picker Avoidance] Indicator + arrow must clear _bar_rect AND expanded _swatch_pop_rect!
	k.terraforming.helmet_on = true
	ui_root.sync_terraforming_bar(true, true)
	await _frames(2)
	var tbar: Control = ui_root.terraforming_bar
	tbar._swatch_open = true
	tbar._compute_layout()
	tbar.queue_redraw()
	await _frames(2)
	var tb_bar_r: Rect2 = tbar._bar_rect
	var tb_sw_r: Rect2 = tbar._swatch_pop_rect
	_check(
		tbar.is_active and tbar.visible and tbar._swatch_open and tb_bar_r.has_area() and tb_sw_r.has_area(),
		"p2_3_terraforming_bar_and_swatches_active",
		"act=%s vis=%s sw_open=%s bar=%s sw=%s" % [str(tbar.is_active), str(tbar.visible), str(tbar._swatch_open), str(tb_bar_r), str(tb_sw_r)]
	)

	var tb_all_clear := true
	var tb_detail := ""
	for tb_off in [
		Vector3(0.0, 0.0, -48.0),
		Vector3(-14.0, 0.0, -48.0),
		Vector3(14.0, 0.0, -48.0),
		Vector3(24.0, 0.0, -44.0),
	]:
		cam_rig.focus_world_pos((actor.current_anchor_pos as Vector3) + (tb_off as Vector3), true)
		_step_hud_sim(hud, 0.25)
		var hit_r_tb: Rect2 = hud._offscreen_hit_rect
		if (
			not hud.is_offscreen_indicator_visible()
			or hit_r_tb.grow(3.9).intersects(tb_bar_r)
			or hit_r_tb.grow(3.9).intersects(tb_sw_r)
			or (hud._minimap_rect.has_area() and hit_r_tb.grow(3.9).intersects(hud._minimap_rect))
		):
			tb_all_clear = false
			tb_detail = "off=%s hit=%s bar=%s sw=%s mm=%s" % [str(tb_off), str(hit_r_tb), str(tb_bar_r), str(tb_sw_r), str(hud._minimap_rect)]
			break
	_check(tb_all_clear, "p2_3_indicator_clears_terraforming_bar_and_swatch_panel_1320x828", tb_detail)

	# Clicking a paving material swatch while hero is off-screen south MUST select the swatch (never stolen by off-screen pill or ground!)
	cam_rig.focus_world_pos((actor.current_anchor_pos as Vector3) + Vector3(0.0, 0.0, -48.0), true)
	_step_hud_sim(hud, 0.25)
	var sw_pick_state := {"sw": 0, "pill": 0, "ground": 0}
	var sw_pick_cb := func(_pk: int, _ds: int) -> void: sw_pick_state["sw"] = int(sw_pick_state["sw"]) + 1
	var sw_pill_cb := func() -> void: sw_pick_state["pill"] = int(sw_pick_state["pill"]) + 1
	var sw_gnd_cb := func(_sp: Vector2, _h: Dictionary) -> void: sw_pick_state["ground"] = int(sw_pick_state["ground"]) + 1
	tbar.path_kind_selected.connect(sw_pick_cb)
	hud.offscreen_indicator_pressed.connect(sw_pill_cb)
	ctrl.world_left_clicked.connect(sw_gnd_cb)
	var sw0_rect: Rect2 = (tbar._swatch_rects[0] as Dictionary)["rect"] as Rect2
	var sw0_scr: Vector2 = ui_root.ui_to_screen(sw0_rect.get_center())
	var ev_sw_d := InputEventMouseButton.new()
	ev_sw_d.button_index = MOUSE_BUTTON_LEFT
	ev_sw_d.pressed = true
	ev_sw_d.position = sw0_scr
	ev_sw_d.global_position = sw0_scr
	root.push_input(ev_sw_d, false)
	var ev_sw_u := InputEventMouseButton.new()
	ev_sw_u.button_index = MOUSE_BUTTON_LEFT
	ev_sw_u.pressed = false
	ev_sw_u.position = sw0_scr
	ev_sw_u.global_position = sw0_scr
	root.push_input(ev_sw_u, false)
	await _frames(2)
	tbar.path_kind_selected.disconnect(sw_pick_cb)
	hud.offscreen_indicator_pressed.disconnect(sw_pill_cb)
	ctrl.world_left_clicked.disconnect(sw_gnd_cb)
	_check(
		int(sw_pick_state["sw"]) == 1
		and int(sw_pick_state["pill"]) == 0
		and int(sw_pick_state["ground"]) == 0
		and not cam_rig.follow_actor,
		"p2_3_clicking_paving_swatch_not_stolen_by_offscreen_indicator",
		"sw=%d pill=%d ground=%d follow=%s" % [int(sw_pick_state["sw"]), int(sw_pick_state["pill"]), int(sw_pick_state["ground"]), str(cam_rig.follow_actor)]
	)

	# Also verify compact 540x360 terraforming bar + expanded swatch panel clearance!
	await _set_res(540, 360)
	tbar._swatch_open = true
	tbar._compute_layout()
	cam_rig.focus_world_pos((actor.current_anchor_pos as Vector3) + Vector3(0.0, 0.0, -48.0), true)
	_step_hud_sim(hud, 0.25)
	_check(
		hud.is_offscreen_indicator_visible()
		and not hud._offscreen_hit_rect.grow(3.9).intersects(tbar._bar_rect)
		and not hud._offscreen_hit_rect.grow(3.9).intersects(tbar._swatch_pop_rect),
		"p2_3_indicator_clears_terraforming_bar_and_swatches_540x360",
		"hit=%s bar=%s sw=%s" % [str(hud._offscreen_hit_rect), str(tbar._bar_rect), str(tbar._swatch_pop_rect)]
	)
	k._deactivate_terraforming_helmet()
	await _frames(2)
	await _set_res(1320, 828)

	# =========================================================================
	# 3. Auto-Return to Gentle Follow After Camera Stillness + Suppressions
	# =========================================================================
	_check(
		is_equal_approx(IsleCameraRigScript.AUTO_FOLLOW_IDLE_SEC, 12.0)
		and is_equal_approx(cam_rig.auto_follow_idle_sec, 12.0),
		"auto_follow_default_12s",
		"const=%.1f var=%.1f" % [IsleCameraRigScript.AUTO_FOLLOW_IDLE_SEC, cam_rig.auto_follow_idle_sec]
	)
	cam_rig.auto_follow_idle_sec = 0.60
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(24.0, 0.0, 0.0), true)
	_step_camera_sim(cam_rig, 0.30)
	_check(not cam_rig.follow_actor and cam_rig.idle_free_cam_sec >= 0.25, "idle_timer_accumulates_in_free_cam", "idle=%.3f" % cam_rig.idle_free_cam_sec)

	# User activity (zoom / peek / key press) resets idle_free_cam_sec to 0.0
	cam_rig.step_peek_yaw(1, true)
	_check(is_equal_approx(cam_rig.idle_free_cam_sec, 0.0), "peek_resets_idle_timer")
	cam_rig.step_peek_yaw(0, true)
	_step_camera_sim(cam_rig, 0.30)
	var key_act := InputEventKey.new()
	key_act.keycode = KEY_SHIFT
	key_act.pressed = true
	ctrl._unhandled_input(key_act)
	_check(is_equal_approx(cam_rig.idle_free_cam_sec, 0.0), "keyboard_input_resets_idle_timer")

	# Suppressions hold idle_free_cam_sec == 0.0 and never auto-return
	ui_root.open_camera_mode()
	_step_camera_sim(cam_rig, 0.90)
	_check(not cam_rig.follow_actor and is_equal_approx(cam_rig.idle_free_cam_sec, 0.0), "camera_mode_suppresses_auto_follow")
	ui_root.close_all_modals(true)

	ui_root.open_settings()
	_check(ui_root.is_modal_blocking(), "ui_root_is_modal_blocking_true_when_modal_open")
	_step_camera_sim(cam_rig, 0.90)
	_check(not cam_rig.follow_actor and is_equal_approx(cam_rig.idle_free_cam_sec, 0.0), "modal_blocking_suppresses_auto_follow")
	ui_root.close_all_modals(true)

	k._building_place_mode = {"kind": "player_tent", "valid": true}
	_step_camera_sim(cam_rig, 0.90)
	_check(not cam_rig.follow_actor and is_equal_approx(cam_rig.idle_free_cam_sec, 0.0), "building_place_mode_suppresses_auto_follow")
	k._building_place_mode.clear()

	cam_rig.indoor_mode = true
	_step_camera_sim(cam_rig, 0.90)
	_check(not cam_rig.follow_actor and is_equal_approx(cam_rig.idle_free_cam_sec, 0.0), "indoor_mode_suppresses_auto_follow")
	cam_rig.indoor_mode = false

	# [P2-2] Verify cast_rod() ownership defaults: default call (autonomous hero_life / Agent) => player_owned_cast == false;
	# explicit p_player_owned = true (human player) => player_owned_cast == true; cancel_cast() clears it!
	var fish_probe := preload("res://scripts/isle/activities/isle_fishing.gd").new()
	var pkt_probe := preload("res://scripts/isle/player/isle_pockets.gd").new()
	pkt_probe.setup(k.db)
	pkt_probe.add_item("tool_flimsy_rod", 1)
	pkt_probe.equip_slot(0)
	var water_probe_cell := Vector2i(2, 2)
	var cr_auto: Dictionary = fish_probe.cast_rod(Vector2i(4, 4), Vector2i(-1, -1), k.tile_map, pkt_probe, k.db, "north", 6, 10, false, 123, water_probe_cell)
	var auto_cast_unowned: bool = bool(cr_auto.get("ok", false)) and fish_probe.cast_state != "idle" and not fish_probe.player_owned_cast
	var cr_human: Dictionary = fish_probe.cast_rod(Vector2i(4, 4), Vector2i(-1, -1), k.tile_map, pkt_probe, k.db, "north", 6, 10, false, 123, water_probe_cell, Vector3.INF, Vector3.INF, true)
	var human_cast_owned: bool = bool(cr_human.get("ok", false)) and fish_probe.cast_state != "idle" and fish_probe.player_owned_cast
	fish_probe.cancel_cast()
	_check(
		auto_cast_unowned and human_cast_owned and not fish_probe.player_owned_cast,
		"p2_2_cast_rod_player_owned_flag_defaults_false_and_sets_true_for_human",
		"auto_ok=%s human_ok=%s cleared=%s" % [str(auto_cast_unowned), str(human_cast_owned), str(not fish_probe.player_owned_cast)]
	)

	# [P2-2] Human player fishing (player_owned_cast == true) suppresses idle auto-follow & resets flag on "idle";
	# autonomous hero_life / Agent fishing (player_owned_cast == false) MUST NOT reset idle timer or abort _auto_returning!
	k.fishing.player_owned_cast = true
	k.fishing.cast_state = "floating"
	_step_camera_sim(cam_rig, 0.90)
	_check(
		not cam_rig.follow_actor and is_equal_approx(cam_rig.idle_free_cam_sec, 0.0),
		"p2_2_human_fishing_floating_suppresses_auto_follow",
		"idle=%.3f owned=%s" % [cam_rig.idle_free_cam_sec, str(k.fishing.player_owned_cast)]
	)
	k.fishing.cast_state = "idle"
	_check(not k.fishing.player_owned_cast, "p2_2_fishing_idle_auto_clears_player_owned_cast")

	cam_rig.focus_world_pos((actor.current_anchor_pos as Vector3) + Vector3(24.0, 0.0, 0.0), true)
	_step_camera_sim(cam_rig, 0.45)
	var idle_before_auto_fish: float = cam_rig.idle_free_cam_sec
	k.fishing.player_owned_cast = false
	k.fishing.cast_state = "floating"
	_step_camera_sim(cam_rig, 0.25)
	_check(
		idle_before_auto_fish >= 0.40
		and cam_rig.follow_actor
		and cam_rig.is_auto_returning(),
		"p2_2_autonomous_fishing_does_not_reset_idle_and_engages_auto_return",
		"idle0=%.2f follow=%s auto_ret=%s" % [idle_before_auto_fish, str(cam_rig.follow_actor), str(cam_rig.is_auto_returning())]
	)
	_step_camera_sim(cam_rig, 1.60)
	_check(
		cam_rig.follow_actor
		and cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor()) <= 0.25,
		"p2_2_auto_return_completes_during_autonomous_fishing",
		"follow=%s dist=%.3fm" % [str(cam_rig.follow_actor), cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor())]
	)
	k.fishing.cancel_cast()
	cam_rig.focus_world_pos((actor.current_anchor_pos as Vector3) + Vector3(24.0, 0.0, 0.0), true)

	# [P2-1 & P2-3a] Human player click-to-walk suppresses idle auto-follow, AND clicking an unreachable tile mid-walk
	# preserves player_commanded_move while the prior route continues!
	var started_walk: bool = false
	for walk_off in [Vector3(5.0, 0.0, 0.0), Vector3(-5.0, 0.0, 0.0), Vector3(0.0, 0.0, 5.0), Vector3(0.0, 0.0, -5.0), Vector3(3.0, 0.0, 0.0)]:
		var walk_goal: Vector3 = (actor.current_anchor_pos as Vector3) + (walk_off as Vector3)
		if ctrl.walk_to_world_point(walk_goal, false, true, true):
			started_walk = true
			break
	_check(started_walk and ctrl.is_moving() and ctrl.player_commanded_move, "p2_1_player_click_walk_started_with_commanded_flag")
	var failed_repath: bool = ctrl.walk_to_world_point(Vector3(-999.0, 0.0, -999.0), false, true, true)
	_check(
		not failed_repath and ctrl.is_moving() and ctrl.player_commanded_move,
		"p2_1_failed_repath_mid_walk_preserves_player_commanded_move",
		"failed_repath=%s moving=%s cmd=%s" % [str(failed_repath), str(ctrl.is_moving()), str(ctrl.player_commanded_move)]
	)
	_step_camera_sim(cam_rig, 0.90)
	_check(not cam_rig.follow_actor and is_equal_approx(cam_rig.idle_free_cam_sec, 0.0), "p2_3_player_locomotion_suppresses_auto_follow", "idle=%.3f" % cam_rig.idle_free_cam_sec)
	ctrl.set_scripted_input(Vector2.ZERO, false, false)
	ctrl.cancel_click_walk(true)
	_check(not ctrl.player_commanded_move, "p2_3_cancel_walk_clears_player_commanded_move")

	# [P2-3b] Autonomous hero_life / non-player walking (player_commanded_move == false) DOES NOT reset idle_free_cam_sec
	# and DOES NOT abort _auto_returning — camera smoothly auto-follows back onto the walking protagonist!
	cam_rig.focus_world_pos((actor.current_anchor_pos as Vector3) + Vector3(24.0, 0.0, 0.0), true)
	_step_camera_sim(cam_rig, 0.45)
	var idle_before_auto_walk: float = cam_rig.idle_free_cam_sec
	var auto_goal: Vector3 = (actor.current_anchor_pos as Vector3) + Vector3(-4.0, 0.0, 0.0)
	var started_auto_walk: bool = ctrl.walk_and_interact(auto_goal, auto_goal, {"kind": "local_work"})
	if not started_auto_walk:
		ctrl.set_scripted_input(Vector2(-1.0, 0.0), false, false)
	_check(ctrl.is_moving() and not ctrl.player_commanded_move, "p2_3b_autonomous_walk_not_player_commanded")
	# Advance past timeout while hero is walking autonomously
	for _ai in range(18):
		ctrl._process(1.0 / 60.0)
		cam_rig._process(1.0 / 60.0)
	_check(
		idle_before_auto_walk >= 0.40
		and cam_rig.follow_actor
		and cam_rig.is_auto_returning(),
		"p2_3b_autonomous_walk_does_not_reset_idle_and_engages_auto_return",
		"idle0=%.2f follow=%s auto_ret=%s" % [idle_before_auto_walk, str(cam_rig.follow_actor), str(cam_rig.is_auto_returning())]
	)
	# Continue stepping while protagonist is walking -> _auto_returning completes smoothly onto walking protagonist!
	for _ai2 in range(110):
		ctrl._process(1.0 / 60.0)
		cam_rig._process(1.0 / 60.0)
	_check(
		cam_rig.follow_actor
		and cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor()) <= 0.35,
		"p2_3b_auto_return_completes_onto_autonomously_walking_hero",
		"follow=%s dist=%.3fm" % [str(cam_rig.follow_actor), cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor())]
	)
	ctrl.set_scripted_input(Vector2.ZERO, false, false)
	ctrl.cancel_click_walk(true)

	# Normal untouched outdoor view past auto_follow_idle_sec engages gentle _auto_returning glide
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(24.0, 0.0, 0.0), true)
	var dist_start_auto: float = cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor())
	_step_camera_sim(cam_rig, 0.65)
	_check(
		cam_rig.follow_actor
		and cam_rig.is_auto_returning()
		and hud._recenter_btn.tone == "mint"
		and hud._recenter_btn.led_active,
		"idle_timeout_engages_gentle_auto_follow",
		"follow=%s auto_ret=%s tone=%s" % [str(cam_rig.follow_actor), str(cam_rig.is_auto_returning()), hud._recenter_btn.tone]
	)

	# [P2-2] Holding MMB still (begin_mouse_pan) mid-_auto_returning anchors desired_target_pos = locked_target_pos with ~0m drift!
	var pos_at_mmb_grab: Vector3 = cam_rig.locked_target_pos
	cam_rig.begin_mouse_pan()
	_step_camera_sim(cam_rig, 0.60)
	var drift_after_mmb_hold: float = cam_rig.locked_target_pos.distance_to(pos_at_mmb_grab)
	cam_rig.end_mouse_pan()
	_check(
		not cam_rig.follow_actor
		and not cam_rig.is_auto_returning()
		and drift_after_mmb_hold < 0.02,
		"p2_2_mmb_hold_mid_auto_return_has_zero_lurch",
		"drift=%.4fm" % drift_after_mmb_hold
	)

	# [P2-2] Also verify WASD pan mid-_auto_returning anchors before applying pan delta (no lurch back toward hero!)
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(24.0, 0.0, 0.0), true)
	_step_camera_sim(cam_rig, 0.65)
	_check(cam_rig.is_auto_returning(), "p2_2_wasd_auto_return_started")
	var pos_before_wasd: Vector3 = cam_rig.locked_target_pos
	cam_rig.pan_by_input(Vector2(1.0, 0.0), false, 0.05)
	_step_camera_sim(cam_rig, 0.40)
	_check(
		not cam_rig.follow_actor
		and not cam_rig.is_auto_returning()
		and cam_rig.locked_target_pos.x >= pos_before_wasd.x - 0.02,
		"p2_2_wasd_pan_mid_auto_return_does_not_lurch_toward_hero",
		"before_x=%.2f after_x=%.2f" % [pos_before_wasd.x, cam_rig.locked_target_pos.x]
	)

	# [P2-4] Entering suppression mode (IsleCameraMode photo framing) mid-_auto_returning halts glide immediately!
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(24.0, 0.0, 0.0), true)
	_step_camera_sim(cam_rig, 0.65)
	_check(cam_rig.is_auto_returning() and cam_rig.follow_actor, "p2_4_auto_return_active_before_photo_mode")
	var pos_before_photo: Vector3 = cam_rig.locked_target_pos
	ui_root.open_camera_mode()
	_step_camera_sim(cam_rig, 0.60)
	var drift_in_photo: float = cam_rig.locked_target_pos.distance_to(pos_before_photo)
	_check(
		not cam_rig.is_auto_returning()
		and not cam_rig.follow_actor
		and drift_in_photo < 0.02,
		"p2_4_opening_camera_mode_mid_auto_return_halts_drift",
		"auto_ret=%s follow=%s drift=%.4fm" % [str(cam_rig.is_auto_returning()), str(cam_rig.follow_actor), drift_in_photo]
	)
	ui_root.close_all_modals(true)

	# Confirm glide is gentle (still traveling mid-way after 0.20s, not snapped instantly) and manual pan cancels cleanly
	cam_rig.focus_world_pos(actor.current_anchor_pos + Vector3(24.0, 0.0, 0.0), true)
	dist_start_auto = cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor())
	_step_camera_sim(cam_rig, 0.65)
	_step_camera_sim(cam_rig, 0.20)
	var dist_mid_auto: float = cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor())
	_check(
		dist_mid_auto < dist_start_auto * 0.75 and dist_mid_auto > 1.0,
		"auto_follow_glides_gently",
		"start=%.2f mid=%.2f" % [dist_start_auto, dist_mid_auto]
	)
	cam_rig.pan_by_input(Vector2(1.0, 0.0), false, 0.1)
	_check(
		not cam_rig.follow_actor
		and not cam_rig.is_auto_returning()
		and hud._recenter_btn.tone == "normal"
		and not hud._recenter_btn.led_active,
		"manual_pan_cancels_auto_return_immediately"
	)

	# Let auto-return engage again and finish full handoff to normal tracking (within 0.15m)
	_step_camera_sim(cam_rig, 0.65)
	_check(cam_rig.follow_actor and cam_rig.is_auto_returning(), "second_auto_return_engages")
	_step_camera_sim(cam_rig, 1.80)
	_check(
		cam_rig.follow_actor
		and not cam_rig.is_auto_returning()
		and cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor()) <= 0.16,
		"auto_return_hands_off_to_normal_follow_within_0_15m",
		"auto_ret=%s dist=%.3fm" % [str(cam_rig.is_auto_returning()), cam_rig.locked_target_pos.distance_to(cam_rig._target_for_actor())]
	)
	cam_rig.auto_follow_idle_sec = IsleCameraRigScript.AUTO_FOLLOW_IDLE_SEC

	# =========================================================================
	# 4. Zero-Idle-Redraw Regression (140 Steady On-Screen Frames, Mutable Counter!)
	# =========================================================================
	cam_rig.set_follow_actor(true)
	cam_rig.snap_immediate(actor.current_anchor_pos)
	hud.clear_toast()
	hud._autosave_ttl = 0.0
	hud._autosave_vis_t = 0.0
	if k.hero_life != null:
		k.hero_life.interrupt(k, true)
	ctrl.cancel_click_walk(true)
	# Isolate MV-03 zero-idle-redraw check from PR #3's intentional 480ms minimap beacon blink (`ping_bit`)
	var prev_mm_mode := hud.minimap_mode
	hud.minimap_mode = 2
	await _frames(15)
	_check(not hud.is_offscreen_indicator_visible(), "idle_redraw_precheck_hero_onscreen")

	var hud_draw_state := {"count": 0}
	var draw_cb := func() -> void:
		hud_draw_state["count"] = int(hud_draw_state["count"]) + 1
	hud.draw.connect(draw_cb)
	# Sanity check that our mutable Dictionary counter actually observes real redraws (non-vacuous!)
	hud.queue_redraw()
	await _frames(2)
	_check(int(hud_draw_state["count"]) >= 1, "p3_mutable_draw_counter_observes_real_redraw", "count=%d" % int(hud_draw_state["count"]))
	hud_draw_state["count"] = 0
	for _fi in range(140):
		await process_frame
	hud.draw.disconnect(draw_cb)
	hud.minimap_mode = prev_mm_mode
	_check(int(hud_draw_state["count"]) == 0, "steady_140_frames_zero_idle_hud_redraws", "draw_count=%d" % int(hud_draw_state["count"]))

	if is_instance_valid(game):
		if k != null and is_instance_valid(k) and k.has_method("shutdown_kernel"):
			k.shutdown_kernel()
		root.remove_child(game)
		game.free()

	await _test_window_metrics()
	if _failed == 0:
		print("ISLE_MV03_CAMERA_FOLLOW_PASS passed=%d failed=0" % _passed)
		quit(0)
	else:
		print("ISLE_MV03_CAMERA_FOLLOW_FAIL passed=%d failed=%d" % [_passed, _failed])
		for fm in _failures:
			printerr("  SUMMARY_FAIL: %s" % fm)
		quit(1)


func _test_window_metrics() -> void:
	var ui := preload("res://scripts/isle/ui/isle_ui_root.gd").new()
	ui._ui_origin = Vector2(12, 0)
	for physical: Vector2 in [Vector2(2688, 1216), Vector2(2340, 1080), Vector2(1280, 720), Vector2(2048, 1536)]:
		var root_scale := clampf(floorf(physical.y / 360.0), 1.0, 3.0)
		var available := physical / root_scale - ui._ui_origin * 2.0
		var previous := 0.0
		for preset in 3:
			ui.ui_pixel_scale = ui.touch_pixel_scale(available, root_scale, preset)
			var logical := available / ui.ui_pixel_scale
			var key := logical - Vector2(40, 24)
			_check(ui.ui_pixel_scale >= previous and logical.x >= 479.99 and logical.y >= 275.99
				and ui.screen_to_ui(ui.ui_to_screen(key)).is_equal_approx(key),
				"touch_scale_%d_%d_and_safe_area_hit" % [int(physical.y), preset])
			previous = ui.ui_pixel_scale
	ui.free()
	root.size = Vector2i(1320, 828)
	var game := DisplayProbe.new()
	root.add_child(game)
	var rig := IsleCameraRigScript.new()
	game.add_child(rig)
	rig.setup(game, null)
	rig.snap_immediate(Vector3(0.137, 0, 1.256))
	game.sync_viewport_aspect()
	rig._process(0.016)
	for i in 12:
		rig.step_zoom(-1 if i % 2 == 0 else 1)
		game._snap_camera_to_texel_grid()
	_check(game.reads == 1 and game._get_active_window_size() == Vector2(1320, 828),
		"camera_zoom_and_pixel_snap_share_one_dpr_read", str(game.reads))

	game.ratio = 2.0
	root.dpi_changed.emit()
	_check(game.reads == 2 and root.content_scale_factor == 2.0 and game._get_active_window_size() == Vector2(660, 414),
		"same_frame_monitor_change_refreshes_scale")
	root.size = Vector2i(1601, 1001)
	_check(game.reads == 3 and game._get_active_window_size() == Vector2(800.5, 500.5),
		"same_frame_resize_keeps_half_logical_pixels")
	rig._process(0.016)
	rig.step_zoom(-1)
	var pick := Vector2(374.5, 327.0)
	var vp_pick := game.screen_to_sub_vp(pick)
	var camera_grid := (game.cam_rig.global_basis.inverse() * game.pixel_cam.global_position) * 16.0
	_check(is_equal_approx(game.pixel_cam.size * 16.0, float(game.sub_viewport.size.y))
		and camera_grid.distance_to(camera_grid.round()) < 0.001,
		"hidpi_orthographic_camera_snaps_to_16_pixels_per_meter", str(camera_grid))
	var grid := game._subpixel_px_offset * float(game.pixel_scale * 2)
	_check(game.sub_vp_to_screen(vp_pick).distance_to(pick) < 0.001
		and grid.is_equal_approx(grid.round()) and game.reads == 3,
		"hidpi_zoom_preserves_pick_and_integer_pixel_grid")

	game.ratio = 1.0
	await process_frame
	game._get_active_window_size()
	game._process(0.016)
	_check(game.reads == 4 and root.content_scale_factor == 1.0 and game.size == Vector2(1601, 1001),
		"dpr_only_change_updates_viewport_on_next_frame", str([game.reads, game.size, root.content_scale_factor]))
	game.ratio = 4.0
	root.size = Vector2i(540, 360)
	_check(game._get_root_int_scale() == 1 and game.size == Vector2(540, 360), "compact_window_limits_integer_scale")
	game.set_desktop_pet_mode(true)
	root.size = Vector2i(1320, 828)
	_check(game._get_active_window_size() == Vector2(540, 360) and game.sub_viewport.size == Vector2i(2, 2),
		"pet_mode_preserves_suspended_island_size")
	game.set_desktop_pet_mode(false)
	_check(game._get_active_window_size() == Vector2(660, 414) and game.sub_viewport.size.x > 2,
		"pet_exit_reads_current_monitor_scale")
	game.free()
