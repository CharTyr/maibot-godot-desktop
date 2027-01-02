extends Control
class_name IsleHud
## MaiBot Millennium (千禧) Hardware Resting HUD (>95% open viewport, ZERO Coral buttons in resting state!):
## - Top-left: Chunky mechanical NookPhone keycap w/ glowing green claimable-miles LED
##             + conditional Stamina Millennium chassis w/ 10-segment LCD meter (hidden when 0!)
## - Bottom-left: Authentic Millennium Dark Oscilloscope Clock/Date/Season bezel (#403C37 + mint phosphor)
## - Bottom-right: Molded beige chassis pixel minimap (1320 only) + mechanical Pockets & Tool keycaps
##                 + Mint contextual action keycap when near an interactable object/NPC.
## - Top-center: Clean Millennium LCD toast & Day-1 onboarding whisper strip.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleResidentRailScript = preload("res://scripts/isle/ui/isle_resident_rail.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

signal phone_pressed()
signal book_pressed()
signal focus_pressed()
signal pockets_pressed()
signal tools_pressed()
signal map_pressed()
signal context_action_pressed()
signal nearby_entry_pressed(index: int, anchor_ui_pos: Vector2)
signal decor_mode_pressed()
signal home_storage_pressed()
signal room_light_toggle_pressed()
signal exit_interior_pressed()
signal recenter_camera_pressed()
signal overhead_view_pressed()
signal roof_cutaway_pressed()
signal offscreen_indicator_pressed()
signal settings_pressed()
signal saves_pressed()
signal wake_requested()
signal cancel_building_place_requested()

var db: IsleContentDBScript
var tile_map: IsleTileMapScript
var clock: IsleClockScript
var stamina: IsleStaminaScript
var nook_miles: IsleNookMilesScript
var onboarding: IsleOnboardingScript
var pockets: IslePocketsScript
var wallet: IsleWalletScript
var controlled_resident_cid: String = "clover"
var villagers: Variant = null
var seasonal_events: Variant = null
var _derby_pill_rect: Rect2 = Rect2()
var _sleep_pill_rect: Rect2 = Rect2()
var _place_banner: Dictionary = {}
var _place_banner_tokens: Array = []
var _place_banner_rect: Rect2 = Rect2()
var _fish_charge_state: Dictionary = {} # {active, ratio, valid, dist_m}
var _last_catch_card_rect: Rect2 = Rect2()
var _last_toast_rect: Rect2 = Rect2()
var _last_whisper_rect: Rect2 = Rect2()
var _last_fish_charge_rect: Rect2 = Rect2()

var minimap_mode: int = 0 # 0=always, 1=while_moving, 2=hidden
var is_raining: bool = false
var player_cell: Vector2i = Vector2i(56, 60)
var player_moving: bool = false
var context_prompt_label: String = ""
var modal_blocking: bool = false
var dialogue_open: bool = false
var in_interior: bool = false
var interior_editable: bool = false
var room_light_on: bool = true
var home_stage: int = 0

var _phone_btn: MBtn
var _pockets_btn: MBtn
var _tools_btn: MBtn
var _ctx_btn: MBtn
var _nearby_btns: Array[MBtn] = []
var _nearby_entries: Array[Dictionary] = []
var _nearby_sig: String = ""
var _nearby_primary_key: String = ""
var _nearby_slot0_guard_until_ms: int = 0
var _nearby_slot0_guard_gen: int = 0
var _nearby_down_keys: Dictionary = {}
var _last_minimap_drawn: bool = false
const MAX_NEARBY_BTNS: int = 6
var _decor_btn: MBtn
var _storage_btn: MBtn
var _room_light_btn: MBtn
var _exit_in_btn: MBtn
var _recenter_btn: MBtn
var _overhead_btn: MBtn
var _cutaway_btn: MBtn
var _settings_btn: MBtn
var _saves_btn: MBtn
var book_enabled := false
var book_btn: MBtn
var _focus_btn: MBtn
var _cached_focus_active: bool = false
var _cached_focus_rem_sec: int = 0
var _wake_btn: MBtn
var _place_cancel_btn: MBtn
const HOVER_CHIP_COLD_DELAY_S: float = 0.200
const HOVER_CHIP_WARM_WINDOW_MS: int = 150

var _hovered_icon_btn: MBtn = null
var _hover_chip_layer: Control = null
var _hover_chip_ready: bool = false
var _hover_chip_last_hide_ms: int = -10000
var _hover_chip_delay_tw: Tween = null
var _resident_rail: IsleResidentRailScript = null
var _minimap_ping_layer: Control = null
var _last_minimap_ping_sig: int = -1

var _minimap_tex: ImageTexture = null
var _minimap_img: Image = null
var _minimap_bytes: PackedByteArray = PackedByteArray()
var _minimap_style: String = ""
var _minimap_revisions := Vector3i(-1, -1, -1)
var _minimap_markers := {} # 建筑标记可能超出实际占地，局部着色需保留覆盖的像素。
var last_minimap_pixels := 0
var _minimap_rect: Rect2 = Rect2()
var _toast_text: String = ""
var _toast_tokens: Array = []
var _toast_ttl: float = 0.0
var _toast_vis_t: float = 0.0
var _toast_draw_w: float = 0.0
var _toast_morph_from_w: float = 0.0
var _toast_morph_t: float = 1.0
var _toast_proxy: Control = null
var _autosave_label: String = "已自动保存"
var _autosave_ttl: float = 0.0
var _autosave_vis_t: float = 0.0
var _last_autosave_rect: Rect2 = Rect2()
var _catch_card: Dictionary = {}
var _catch_card_ttl: float = 0.0
var _catch_vis_t: float = 0.0
var _catch_celebrate_t: float = 1.0
var _catch_proxy: Control = null
var _thumb_baker_ref: Variant = null
var _idle_sec: float = 0.0
var _mouse_outside_window: bool = false
var _chrome_vis_t: float = 1.0
var _chrome_alpha: float = 1.0
var _last_mouse_pos: Vector2 = Vector2.ZERO
var _is_compact: bool = false
var _is_tiny_window: bool = false
var _host_window_size: Vector2 = Vector2(1320.0, 828.0)
var _ui_pixel_scale: float = 1.0
var _last_layout_size: Vector2 = Vector2.ZERO
var _last_draw_sig: int = -1
var _last_applied_chrome_alpha: float = -1.0
var _last_room_light_on: bool = true
var _miles_led_check_acc: float = 1.0
var _cached_miles_led: bool = false
var _top_left_next_x: float = 16.0
var _banners_dirty: bool = true

var game_ref: Node = null
var ui_root_ref: Node = null
var player_actor_ref: Node3D = null
var camera_rig_ref: Node = null
var kernel_ref: Node = null
var camera_following: bool = false
var _cached_camera_following: bool = false
var _recenter_style_synced: bool = false
var overhead_view_active: bool = false
var _cached_overhead_view_active: bool = false
var _overhead_style_synced: bool = false
var roof_cutaway_active: bool = false
var _cached_roof_cutaway_active: bool = false
var _cutaway_style_synced: bool = false
## Which resident the HUD currently frames ("" = free camera). Pure view state; never claims control.
var view_resident_cid: String = "clover"
var _cached_view_resident_cid: String = "clover"

const OFFSCREEN_ENTER_MARGIN_PX: float = 14.0
const OFFSCREEN_EXIT_MARGIN_PX: float = 18.0
const OFFSCREEN_IN_DUR_S: float = 0.14
const OFFSCREEN_OUT_DUR_S: float = 0.10
const OFFSCREEN_CHIP_SZ_PX: float = 28.0
var _offscreen_active: bool = false
var _offscreen_vis_t: float = 0.0
var _offscreen_pos: Vector2 = Vector2.ZERO
var _offscreen_angle: float = 0.0
var _offscreen_hit_rect: Rect2 = Rect2()
var _offscreen_arrow_hit_poly: PackedVector2Array = PackedVector2Array()
var _offscreen_arrow_tip_pos: Vector2 = Vector2.ZERO
var _offscreen_hovered: bool = false
var _offscreen_pressed: bool = false
var _offscreen_press_t: float = 0.0
var _offscreen_touch_idx: int = -1
var _offscreen_touch_dragged: bool = false
var _offscreen_touch_down_pos: Vector2 = Vector2.ZERO
var _minimap_touch_idx: int = -1
var _awaiting_emulated_release: bool = false


func setup_camera_follow(p_game: Node, p_ui_root: Node, p_actor: Node3D, p_cam_rig: Node, p_kernel: Node = null) -> void:
	game_ref = p_game
	ui_root_ref = p_ui_root
	player_actor_ref = p_actor
	camera_rig_ref = p_cam_rig
	kernel_ref = p_kernel
	if _resident_rail != null and is_instance_valid(_resident_rail):
		_resident_rail.bind_refs(self, ui_root_ref, kernel_ref)
	if camera_rig_ref != null and is_instance_valid(camera_rig_ref):
		set_camera_following(bool(camera_rig_ref.get("follow_actor")))
		set_overhead_view_active(bool(camera_rig_ref.get("overhead_view_active")))
	else:
		_sync_recenter_btn_state()
		_sync_overhead_btn_state()


func set_camera_following(following: bool) -> void:
	camera_following = following
	_sync_recenter_btn_state()


func set_overhead_view_active(active: bool) -> void:
	overhead_view_active = active
	_sync_overhead_btn_state()


func set_roof_cutaway_active(active: bool) -> void:
	roof_cutaway_active = active
	_sync_cutaway_btn_state()


func _sync_cutaway_btn_state() -> void:
	if _cutaway_btn == null:
		return
	if _cutaway_style_synced and _cached_roof_cutaway_active == roof_cutaway_active:
		return
	_cutaway_style_synced = true
	_cached_roof_cutaway_active = roof_cutaway_active
	_cutaway_btn.show_led = true
	_cutaway_btn.tone = "mint" if roof_cutaway_active else "normal"
	_cutaway_btn.led_active = roof_cutaway_active
	_cutaway_btn.hover_label = "透视屋顶：开" if roof_cutaway_active else "透视屋顶"
	_cutaway_btn.tooltip_text = ""
	_cutaway_btn.queue_redraw()
	if _hovered_icon_btn == _cutaway_btn:
		_redraw_hover_chip()


func _sync_overhead_btn_state() -> void:
	if _overhead_btn == null:
		return
	if _overhead_style_synced and _cached_overhead_view_active == overhead_view_active:
		return
	_overhead_style_synced = true
	_cached_overhead_view_active = overhead_view_active
	_overhead_btn.show_led = true
	_overhead_btn.tone = "mint" if overhead_view_active else "normal"
	_overhead_btn.led_active = overhead_view_active
	_overhead_btn.hover_label = "俯视开启中" if overhead_view_active else "垂直俯视"
	_overhead_btn.tooltip_text = ""
	_overhead_btn.queue_redraw()
	if _hovered_icon_btn == _overhead_btn:
		_redraw_hover_chip()


func _sync_recenter_btn_state() -> void:
	if _recenter_btn == null:
		return
	if _recenter_style_synced and _cached_camera_following == camera_following and _cached_view_resident_cid == view_resident_cid:
		return
	_recenter_style_synced = true
	_cached_camera_following = camera_following
	_cached_view_resident_cid = view_resident_cid
	_recenter_btn.show_led = true
	_recenter_btn.tone = "mint" if camera_following else "normal"
	_recenter_btn.led_active = camera_following
	_recenter_btn.hover_label = _camera_follow_hover_label()
	_recenter_btn.tooltip_text = ""
	_recenter_btn.queue_redraw()
	if _hovered_icon_btn == _recenter_btn:
		_redraw_hover_chip()


func _camera_follow_hover_label() -> String:
	## The label can NEVER disagree with view_cid: hero / partner / resident only when that resident
	## is the viewed one AND the camera actually follows them.
	if not camera_following:
		return "定位并跟随"
	if view_resident_cid == "clover":
		return "跟随主角中"
	if view_resident_cid == "starter_uchi":
		return "跟随搭档中"
	if not view_resident_cid.is_empty():
		var disp := view_resident_cid
		if villagers != null and villagers.get("_residents_store") != null:
			var st: Variant = villagers.get("_residents_store").call("get_resident", view_resident_cid)
			if st != null and not String(st.get("display_name")).strip_edges().is_empty():
				disp = String(st.get("display_name")).strip_edges()
		return "跟随%s中" % disp
	return "定位并跟随"


func is_offscreen_indicator_visible() -> bool:
	return visible and _offscreen_vis_t > 0.01 and _offscreen_hit_rect.has_area()


func is_offscreen_pill_hovered() -> bool:
	return _offscreen_hovered and _is_offscreen_pill_interactive()


func get_offscreen_indicator_rect() -> Rect2:
	return _offscreen_hit_rect if is_offscreen_indicator_visible() else Rect2()


func get_offscreen_indicator_center() -> Vector2:
	return _offscreen_pos


func get_offscreen_indicator_angle() -> float:
	return _offscreen_angle


func get_offscreen_arrow_tip_pos() -> Vector2:
	return _offscreen_arrow_tip_pos


func _compute_offscreen_arrow_geom(angle: float, y_sink: float = 0.0, skirt_d: float = 2.0) -> Dictionary:
	var sz := OFFSCREEN_CHIP_SZ_PX
	var half := sz * 0.5
	var dir := Vector2(cos(angle), sin(angle))
	var perp := Vector2(-dir.y, dir.x)
	var ax := absf(dir.x)
	var ay := absf(dir.y)
	var half_y_eff := half + (skirt_d * 0.65 if dir.y > 0.0 else 0.0)
	var box_r := minf(half / maxf(ax, 0.001), half_y_eff / maxf(ay, 0.001))
	var oct_r := (sz - 2.5) / maxf(ax + ay, 0.001)
	var rim_r := minf(box_r, oct_r) + 0.8
	var arr_off := Vector2(0.0, y_sink * 0.5)
	var tip_out := dir * (rim_r + 8.4) + arr_off
	var left_out := dir * (rim_r + 0.6) + perp * 6.2 + arr_off
	var right_out := dir * (rim_r + 0.6) - perp * 6.2 + arr_off
	var tip_in := dir * (rim_r + 6.4) + arr_off
	var left_in := dir * (rim_r + 1.8) + perp * 4.2 + arr_off
	var right_in := dir * (rim_r + 1.8) - perp * 4.2 + arr_off
	var tip_hit := dir * (rim_r + 10.8) + arr_off
	var left_hit := dir * (rim_r - 2.0) + perp * 8.6 + arr_off
	var right_hit := dir * (rim_r - 2.0) - perp * 8.6 + arr_off
	return {
		"tip_out": tip_out,
		"left_out": left_out,
		"right_out": right_out,
		"tip_in": tip_in,
		"left_in": left_in,
		"right_in": right_in,
		"hit_poly": PackedVector2Array([tip_hit, left_hit, right_hit]),
	}


func _hit_test_offscreen_indicator(pt: Vector2) -> bool:
	if not _offscreen_hit_rect.has_point(pt):
		return false
	var lp := pt - _offscreen_pos
	if absf(lp.x) <= 17.0 and absf(lp.y) <= 17.0:
		return true
	if _offscreen_arrow_hit_poly.size() >= 3:
		return Geometry2D.is_point_in_polygon(lp, _offscreen_arrow_hit_poly)
	return false


func get_offscreen_safe_rect() -> Rect2:
	var vs := size
	var px_desk := _is_pixel_desktop()
	var m := M.SP_8 if _is_compact else M.SP_16
	var top_h := M.H_KEY_SM if px_desk else (M.H_KEY_MD if _is_compact else M.H_KEY_LG)
	var bot_h := 40.0 if px_desk else (30.0 if _is_compact else 66.0)
	var pad_x := m + 28.0
	var pad_top := m + top_h + 32.0
	var pad_bot := m + bot_h + 32.0
	var w := maxf(24.0, vs.x - pad_x * 2.0)
	var h := maxf(24.0, vs.y - pad_top - pad_bot)
	return Rect2(roundf(pad_x), roundf(pad_top), roundf(w), roundf(h))


func set_host_window_size(win_sz: Vector2, px_scale: float) -> void:
	_host_window_size = win_sz
	_ui_pixel_scale = maxf(1.0, px_scale)
	_is_tiny_window = (win_sz.x <= 760.0 or win_sz.y <= 480.0)


func set_mouse_outside_window(outside: bool) -> void:
	_mouse_outside_window = outside
	if outside:
		_idle_sec = maxf(_idle_sec, 0.0)
		_offscreen_hovered = false
		if _hovered_icon_btn != null:
			_set_hovered_icon_btn(null)
		if _resident_rail != null and is_instance_valid(_resident_rail):
			_resident_rail.clear_hover_state()
		if _offscreen_touch_idx < 0:
			_offscreen_pressed = false
	else:
		_idle_sec = 0.0


func _is_pixel_desktop() -> bool:
	if OS.has_feature("android"):
		return size.x >= 480.0
	return _ui_pixel_scale >= 2 and size.x >= 580.0 and not _is_tiny_window


func _compute_stamina_rect() -> Rect2:
	var px_desk := _is_pixel_desktop()
	var m := M.SP_8 if _is_compact else M.SP_16
	var sx := maxf(m, _top_left_next_x)
	var sw := 120.0 if px_desk else (96.0 if _is_compact else 156.0)
	var sh := 24.0 if px_desk else (28.0 if _is_compact else 36.0)
	return Rect2(roundf(sx), roundf(m), sw, sh)


func get_derby_pill_rect() -> Rect2:
	return _derby_pill_rect


func get_catch_card_rect() -> Rect2:
	return _last_catch_card_rect


func _get_top_left_buttons() -> Array[MBtn]:
	return [_phone_btn, book_btn, _focus_btn, _recenter_btn, _overhead_btn, _cutaway_btn, _decor_btn, _storage_btn, _room_light_btn, _exit_in_btn, _settings_btn, _saves_btn]


func _get_hud_clock_snapshot() -> Dictionary:
	if kernel_ref != null and is_instance_valid(kernel_ref) and kernel_ref.has_method("get_display_clock_snapshot"):
		var snap: Dictionary = kernel_ref.call("get_display_clock_snapshot") as Dictionary
		if not snap.is_empty():
			return snap
	if clock == null:
		return {}
	return {
		"datetime": clock.get_datetime(),
		"hm": clock.get_time_hm_string(),
		"season_id": clock.get_season_id(),
		"time_band": clock.get_time_band(),
	}


func _compute_clock_rect() -> Rect2:
	if clock == null:
		return Rect2()
	var m := M.SP_8 if _is_compact else M.SP_16
	if _is_pixel_desktop():
		return Rect2(m, roundf(size.y - m - 40.0), 128.0, 40.0)
	if _is_compact:
		var snap := _get_hud_clock_snapshot()
		var dt: Dictionary = snap.get("datetime", {}) as Dictionary
		var hm: String = String(snap.get("hm", "10:00"))
		var mon := int(dt.get("month", 6))
		var day_n := int(dt.get("day", 1))
		var wd := db.get_weekday_zh(int(dt.get("weekday", 0))) if db != null else ""
		var label := "%s · %d/%d %s" % [hm, mon, day_n, wd.substr(1) if wd.length() > 1 else wd]
		var cw := roundf(maxf(140.0, M.measure_text_px(label, 12) + 38.0))
		return Rect2(m, roundf(size.y - m - 30.0), cw, 30.0)
	return Rect2(m, roundf(size.y - m - 66.0), 214.0, 66.0)


func get_obstacle_rects() -> Array[Rect2]:
	## Returns currently visible HUD button/module rectangles so IsleWorldBubbleOverlay avoids overlapping UI chrome.
	var out: Array[Rect2] = []
	if modal_blocking:
		return out
	if _chrome_alpha > 0.15:
		for b in _get_top_left_buttons():
			if b != null and b.visible and b.size.x > 1.0 and b.size.y > 1.0:
				out.append(Rect2(b.position, b.size))
		for b2 in [_pockets_btn, _tools_btn, _wake_btn, _place_cancel_btn]:
			if b2 != null and b2.visible and b2.size.x > 1.0 and b2.size.y > 1.0:
				out.append(Rect2(b2.position, b2.size))
		for nb in _nearby_btns:
			if nb != null and nb.visible and nb.size.x > 1.0 and nb.size.y > 1.0:
				out.append(Rect2(nb.position, nb.size))
		if stamina != null and stamina.current > 0 and not dialogue_open:
			out.append(_compute_stamina_rect())
		if _should_draw_minimap() and _minimap_rect.has_area():
			out.append(_minimap_rect)
	if not dialogue_open and clock != null:
		var clk_r := _compute_clock_rect()
		if clk_r.has_area():
			out.append(clk_r)
	if _derby_pill_rect.has_area():
		out.append(_derby_pill_rect)
	if _sleep_pill_rect.has_area():
		out.append(_sleep_pill_rect)
	if _place_banner_rect.has_area():
		out.append(_place_banner_rect)
	if _last_catch_card_rect.has_area():
		out.append(_last_catch_card_rect)
	if _last_toast_rect.has_area():
		out.append(_last_toast_rect)
	if _last_whisper_rect.has_area():
		out.append(_last_whisper_rect)
	if _last_fish_charge_rect.has_area():
		out.append(_last_fish_charge_rect)
	if _last_autosave_rect.has_area():
		out.append(_last_autosave_rect)
	if _offscreen_vis_t > 0.15 and _offscreen_hit_rect.has_area():
		out.append(_offscreen_hit_rect)
	if _resident_rail != null and is_instance_valid(_resident_rail):
		for rr in _resident_rail.get_obstacle_rects():
			out.append(rr)
	return out


func compute_derby_pill_rect_for_size(vp_sz: Vector2) -> Rect2:
	var compact := (vp_sz.x <= 760.0 or vp_sz.y <= 480.0)
	var m := M.SP_8 if compact else M.SP_16
	var dp_w := 148.0 if compact else 196.0
	var dp_h := 28.0 if compact else 32.0
	return Rect2(roundf((vp_sz.x - dp_w) * 0.5), m, dp_w, dp_h)


func get_top_left_layout_audit() -> Dictionary:
	_layout_controls()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = []
	for b in _get_top_left_buttons():
		if b != null and b.visible:
			rects.append(Rect2(b.position, b.size))
	if not dialogue_open and stamina != null and stamina.current > 0:
		rects.append(_compute_stamina_rect())
	var overlaps := 0
	var overflows := 0
	for i in range(rects.size()):
		var r := rects[i]
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflows += 1
		for j in range(i + 1, rects.size()):
			if r.intersects(rects[j]):
				overlaps += 1
	return {"compact": _is_compact, "count": rects.size(), "overlaps": overlaps, "overflows": overflows, "stamina_rect": _compute_stamina_rect()}


func _set_hovered_icon_btn(next_btn: MBtn) -> void:
	if next_btn == _hovered_icon_btn:
		return
	if _hover_chip_delay_tw != null and _hover_chip_delay_tw.is_valid():
		_hover_chip_delay_tw.kill()
	_hover_chip_delay_tw = null
	var was_showing := (_hovered_icon_btn != null and _hover_chip_ready)
	_hovered_icon_btn = next_btn
	if next_btn == null:
		if was_showing:
			_hover_chip_last_hide_ms = Time.get_ticks_msec()
		_hover_chip_ready = false
		_redraw_hover_chip()
		return
	var now_ms := Time.get_ticks_msec()
	var is_warm := was_showing or (now_ms - _hover_chip_last_hide_ms <= HOVER_CHIP_WARM_WINDOW_MS)
	if DisplayServer.get_name() == "headless" or not is_inside_tree() or is_warm:
		_hover_chip_ready = true
		_redraw_hover_chip()
		return
	_hover_chip_ready = false
	_redraw_hover_chip()
	_hover_chip_delay_tw = create_tween()
	_hover_chip_delay_tw.tween_interval(HOVER_CHIP_COLD_DELAY_S)
	_hover_chip_delay_tw.tween_callback(func() -> void:
		if _hovered_icon_btn == next_btn and next_btn != null and is_instance_valid(next_btn):
			_hover_chip_ready = true
			_redraw_hover_chip()
	)


func _bind_hud_button_hover(btn: MBtn, label: String) -> void:
	if btn == null:
		return
	btn.external_hint = true
	btn.hover_label = label
	btn.mouse_entered.connect(func() -> void:
		if _hovered_icon_btn != btn:
			_set_hovered_icon_btn(btn)
	)
	btn.mouse_exited.connect(func() -> void:
		if _hovered_icon_btn == btn:
			_set_hovered_icon_btn(null)
	)
	btn.button_down.connect(func() -> void:
		if _hovered_icon_btn == btn:
			_set_hovered_icon_btn(null)
	)
	btn.visibility_changed.connect(func() -> void:
		if not btn.visible and _hovered_icon_btn == btn:
			_set_hovered_icon_btn(null)
	)


func _redraw_hover_chip() -> void:
	if _hover_chip_layer != null and is_instance_valid(_hover_chip_layer):
		_hover_chip_layer.queue_redraw()


func _get_hover_chip_buttons() -> Array[MBtn]:
	return [_phone_btn, _settings_btn, book_btn, _recenter_btn, _overhead_btn, _cutaway_btn, _decor_btn, _storage_btn, _room_light_btn, _exit_in_btn, _pockets_btn, _tools_btn]


func get_active_hover_label_info() -> Dictionary:
	if not _hover_chip_ready or modal_blocking or dialogue_open or not visible or _chrome_alpha <= 0.15:
		return {}
	var b := _hovered_icon_btn
	if b == null or not is_instance_valid(b) or not b.visible or not b.icon_only:
		return {}
	var lbl := b.hover_label.strip_edges()
	if lbl.is_empty():
		return {}
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return {}
	return {"label": lbl, "rect": M.key_hint_rect(vs, b.get_rect(), lbl)}


func _draw_hover_label_chip(ci: Control) -> void:
	if ci == null:
		return
	var info := get_active_hover_label_info()
	if info.is_empty():
		return
	M.draw_key_hint_box(ci, info.rect, info.label)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()

	_phone_btn = MBtn.new("phone", "", "normal", Vector2(40, 40), true, "")
	_phone_btn.show_led = false
	_phone_btn.led_active = false
	_phone_btn.pressed.connect(func() -> void: phone_pressed.emit())
	add_child(_phone_btn)
	_bind_hud_button_hover(_phone_btn, "掌机")

	_pockets_btn = MBtn.new("bag", "", "normal", Vector2(76, 36), false, "口袋")
	_pockets_btn.show_led = true
	_pockets_btn.pressed.connect(func() -> void: pockets_pressed.emit())
	add_child(_pockets_btn)
	_bind_hud_button_hover(_pockets_btn, "口袋")

	_tools_btn = MBtn.new("tool_ring", "", "normal", Vector2(76, 36), false, "工具")
	_tools_btn.pressed.connect(func() -> void: tools_pressed.emit())
	add_child(_tools_btn)
	_bind_hud_button_hover(_tools_btn, "工具")

	_nearby_btns.clear()
	_nearby_down_keys.clear()
	for ni in range(MAX_NEARBY_BTNS):
		var nb := MBtn.new("sparkle", "", "mint", Vector2(94, 34), false, "")
		nb.visible = false
		var idx_cap := ni
		nb.button_down.connect(func() -> void:
			_nearby_down_keys[idx_cap] = String(_nearby_entries[idx_cap].get("key", "")) if idx_cap < _nearby_entries.size() else ""
		)
		nb.button_up.connect(func() -> void:
			if not nb.is_hovered():
				_nearby_down_keys.erase(idx_cap)
		)
		nb.pressed.connect(func() -> void:
			if idx_cap == 0 and Time.get_ticks_msec() < _nearby_slot0_guard_until_ms:
				return
			var cur_k := String(_nearby_entries[idx_cap].get("key", "")) if idx_cap < _nearby_entries.size() else ""
			var down_k := String(_nearby_down_keys.get(idx_cap, ""))
			_nearby_down_keys.erase(idx_cap)
			if not down_k.is_empty() and down_k != cur_k:
				return
			if idx_cap < _nearby_entries.size():
				var btn_ref := _nearby_btns[idx_cap]
				nearby_entry_pressed.emit(idx_cap, Vector2(btn_ref.position.x, btn_ref.position.y + 4.0))
			else:
				context_action_pressed.emit()
		)
		add_child(nb)
		_nearby_btns.append(nb)
	_ctx_btn = _nearby_btns[0]

	_decor_btn = MBtn.new("house_edit", "", "mint", Vector2(66, 34), false, "布置")
	_decor_btn.visible = false
	_decor_btn.pressed.connect(func() -> void: decor_mode_pressed.emit())
	add_child(_decor_btn)
	_bind_hud_button_hover(_decor_btn, "布置")

	_storage_btn = MBtn.new("package", "", "normal", Vector2(66, 34), false, "仓库")
	_storage_btn.visible = false
	_storage_btn.pressed.connect(func() -> void: home_storage_pressed.emit())
	add_child(_storage_btn)
	_bind_hud_button_hover(_storage_btn, "仓库")

	_room_light_btn = MBtn.new("lamp", "", "mint", Vector2(66, 34), false, "关灯")
	_room_light_btn.visible = false
	_room_light_btn.pressed.connect(func() -> void: room_light_toggle_pressed.emit())
	add_child(_room_light_btn)
	_bind_hud_button_hover(_room_light_btn, "关灯")

	_exit_in_btn = MBtn.new("logout", "", "normal", Vector2(36, 34), true, "")
	_exit_in_btn.visible = false
	_exit_in_btn.pressed.connect(func() -> void: exit_interior_pressed.emit())
	add_child(_exit_in_btn)
	_bind_hud_button_hover(_exit_in_btn, "走出家门")

	_recenter_btn = MBtn.new("pin", "", "normal", Vector2(36, 34), true, "")
	_recenter_btn.show_led = true
	_recenter_btn.led_active = false
	_recenter_btn.visible = false
	_recenter_btn.pressed.connect(func() -> void: recenter_camera_pressed.emit())
	add_child(_recenter_btn)
	_bind_hud_button_hover(_recenter_btn, "定位并跟随")
	_sync_recenter_btn_state()

	_overhead_btn = MBtn.new("overhead_view", "", "normal", Vector2(36, 34), true, "")
	_overhead_btn.show_led = true
	_overhead_btn.led_active = false
	_overhead_btn.visible = false
	_overhead_btn.pressed.connect(func() -> void: overhead_view_pressed.emit())
	add_child(_overhead_btn)
	_bind_hud_button_hover(_overhead_btn, "垂直俯视")
	_sync_overhead_btn_state()

	_cutaway_btn = MBtn.new("roof_cutaway", "", "normal", Vector2(36, 34), true, "")
	_cutaway_btn.show_led = true
	_cutaway_btn.led_active = false
	_cutaway_btn.visible = false
	_cutaway_btn.pressed.connect(func() -> void: roof_cutaway_pressed.emit())
	add_child(_cutaway_btn)
	_bind_hud_button_hover(_cutaway_btn, "透视屋顶")
	_sync_cutaway_btn_state()

	_settings_btn = MBtn.new("gear", "", "normal", Vector2(36, 34), true, "")
	_settings_btn.visible = false
	_settings_btn.pressed.connect(func() -> void: settings_pressed.emit())
	add_child(_settings_btn)
	_bind_hud_button_hover(_settings_btn, "设置")

	_saves_btn = MBtn.new("save_card", "", "normal", Vector2(36, 34), true, "")
	_saves_btn.visible = false
	_saves_btn.pressed.connect(func() -> void: saves_pressed.emit())
	add_child(_saves_btn)

	book_btn = MBtn.new("status_heart", "", "normal", Vector2(36, 34), true, "")
	book_btn.hide()
	book_btn.pressed.connect(func() -> void: book_pressed.emit())
	add_child(book_btn)
	_bind_hud_button_hover(book_btn, "状态")

	_focus_btn = MBtn.new("clock", "", "normal", Vector2(56, 34), false, "专注")
	_focus_btn.hide()
	_focus_btn.pressed.connect(func() -> void: focus_pressed.emit())
	add_child(_focus_btn)

	_wake_btn = MBtn.new("sun", "", "mint", Vector2(60, 24), false, "唤醒")
	_wake_btn.hide()
	_wake_btn.pressed.connect(func() -> void: wake_requested.emit())
	add_child(_wake_btn)

	_place_cancel_btn = MBtn.new("close", "", "normal", Vector2(60, 24), false, "取消")
	_place_cancel_btn.hide()
	_place_cancel_btn.pressed.connect(func() -> void: cancel_building_place_requested.emit())
	add_child(_place_cancel_btn)

	_minimap_ping_layer = Control.new()
	_minimap_ping_layer.name = "MinimapPingLayer"
	_minimap_ping_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap_ping_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_minimap_ping_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_minimap_ping_layer.draw.connect(_draw_minimap_ping_layer)
	add_child(_minimap_ping_layer)

	_catch_proxy = Control.new()
	_catch_proxy.name = "CatchCardProxy"
	_catch_proxy.visible = false
	_catch_proxy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_catch_proxy.set_anchors_preset(Control.PRESET_FULL_RECT)
	_catch_proxy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_catch_proxy.draw.connect(_draw_catch_proxy)
	add_child(_catch_proxy)

	_toast_proxy = Control.new()
	_toast_proxy.name = "ToastProxy"
	_toast_proxy.visible = false
	_toast_proxy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_proxy.set_anchors_preset(Control.PRESET_FULL_RECT)
	_toast_proxy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_toast_proxy.draw.connect(_draw_toast_proxy)
	add_child(_toast_proxy)
	_sync_banner_proxies(false)

	_hover_chip_layer = Control.new()
	_hover_chip_layer.name = "HudHoverChipLayer"
	_hover_chip_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_chip_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hover_chip_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_hover_chip_layer.z_index = 2
	_hover_chip_layer.draw.connect(func() -> void: _draw_hover_label_chip(_hover_chip_layer))
	add_child(_hover_chip_layer)

	_resident_rail = IsleResidentRailScript.new()
	add_child(_resident_rail)


func get_resident_rail() -> IsleResidentRailScript:
	return _resident_rail


func is_resident_rail_hovered() -> bool:
	return _resident_rail != null and is_instance_valid(_resident_rail) and _resident_rail.is_pointer_hovered()


func is_resident_rail_hit(ui_pos: Vector2) -> bool:
	return _resident_rail != null and is_instance_valid(_resident_rail) and _resident_rail.hit_test_point(ui_pos)


func close_resident_rail_popover() -> void:
	if _resident_rail != null and is_instance_valid(_resident_rail):
		_resident_rail.close_popover()


func refresh_resident_rail(invalidate_portraits: bool = false) -> void:
	if _resident_rail != null and is_instance_valid(_resident_rail):
		if invalidate_portraits:
			_resident_rail.invalidate_portraits()
		_resident_rail._sync_now(true)


func setup(p_db: IsleContentDBScript, p_map: IsleTileMapScript, p_clock: IsleClockScript, p_stamina: IsleStaminaScript, p_miles: IsleNookMilesScript, p_onb: IsleOnboardingScript, p_pockets: IslePocketsScript) -> void:
	db = p_db
	tile_map = p_map
	clock = p_clock
	stamina = p_stamina
	nook_miles = p_miles
	onboarding = p_onb
	pockets = p_pockets
	rebuild_minimap_texture()
	_layout_controls()


func bind_controlled_resident(cid: String, p_pockets: IslePocketsScript, p_wallet: IsleWalletScript, p_stamina: IsleStaminaScript) -> void:
	controlled_resident_cid = cid.strip_edges().to_lower()
	pockets = p_pockets
	wallet = p_wallet
	stamina = p_stamina
	_banners_dirty = true
	_last_draw_sig = -1
	_compute_top_banners()
	queue_redraw()


func rebuild_minimap_texture(force: bool = false, cells: Array = [], before := Vector3i(-1, -1, -1)) -> void:
	if tile_map == null:
		return
	var is_lk := tile_map.is_lake()
	var season_id := String(_get_hud_clock_snapshot().get("season_id", clock.get_season_id() if clock != null else "summer"))
	var style := "%d|%d|%d|%d|%s" % [
		tile_map.get_instance_id(), tile_map.reset_epoch, tile_map.placements.size(), int(is_lk), season_id,
	]
	var revisions := tile_map.get_terrain_revisions()
	var same_base := not force and _minimap_tex != null and style == _minimap_style
	if same_base and revisions == _minimap_revisions:
		last_minimap_pixels = 0
		return
	# 仅当缓存对应本次施工前的版本时才可局部更新。跨地图、季节或漏过其他修改均需重绘。
	var partial := same_base and not cells.is_empty() and before == _minimap_revisions
	_minimap_style = style
	_minimap_revisions = revisions

	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var byte_len := w * h * 4
	if _minimap_bytes.size() != byte_len:
		_minimap_bytes.resize(byte_len)
	var col_sea := Color("#54968E") if is_lk else Color("#73B4C2")
	var col_river := Color("#6CB4A8") if is_lk else Color("#69ABC2")
	var col_beach := Color("#B8B8A4") if is_lk else Color("#EAD8A8")
	var col_rock := Color("#7E8E86") if is_lk else Color("#8B8A8E")
	var col_l1 := Color("#76AA74") if is_lk else Color("#B8D29B")
	var col_l2 := Color("#609364") if is_lk else Color("#9FC07F")
	var col_l3 := Color("#4B7B57") if is_lk else Color("#87AB6B")
	var col_plaza := Color("#C9A688") if is_lk else Color("#D8A886")
	var col_dock := Color("#9E7B56") if is_lk else Color("#B89268")
	var col_path := Color("#D6C6A4") if is_lk else Color("#D9C59A")
	var col_tent := Color("#F08A5D")
	var col_shop := Color("#5F8EA8")
	var col_vil := Color("#E4A876")
	var col_tree := Color("#548865")
	var col_ridge_hi := Color("#567465")
	var col_ridge_lo := Color("#6B8976")
	if season_id == "winter":
		col_sea = Color("#588A9E") if is_lk else Color("#6B9BB2")
		col_river = Color("#669EB0") if is_lk else Color("#6FA4BA")
		col_beach = Color("#CFCBC0") if is_lk else Color("#DFD8C6")
		col_l1 = Color("#D6E0EC") if is_lk else Color("#E2E9F2")
		col_l2 = Color("#C2D0E0") if is_lk else Color("#CEDAE8")
		col_l3 = Color("#ABBCCF") if is_lk else Color("#B8C8DC")
		col_path = Color("#CDBFA4")
	elif season_id == "autumn":
		col_l1 = Color("#C5A46A") if is_lk else Color("#D8B87A")
		col_l2 = Color("#B08C52") if is_lk else Color("#C49D5E")
		col_l3 = Color("#987440") if is_lk else Color("#AD8246")
	elif season_id == "spring":
		col_l1 = Color("#86BC7C") if is_lk else Color("#C4DE9F")
		col_l2 = Color("#6FA36B") if is_lk else Color("#AACA84")
		col_l3 = Color("#598A5B") if is_lk else Color("#8FB46A")

	last_minimap_pixels = cells.size() if partial else w * h
	for i in last_minimap_pixels:
		var x := (cells[i] as Vector2i).x if partial else i % w
		var z := (cells[i] as Vector2i).y if partial else i / w
		var o := (z * w + x) * 4
		if partial and _minimap_markers.has(o):
			continue
		var g := tile_map.get_ground(x, z)
		var lv := tile_map.get_height(x, z)
		var c := col_sea
		if g == IsleTileMapScript.Ground.SEA:
			c = col_sea
		elif g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND or g == IsleTileMapScript.Ground.WATERFALL:
			c = col_river
		elif g == IsleTileMapScript.Ground.BEACH:
			c = col_beach
		elif g == IsleTileMapScript.Ground.ROCK_SHORE:
			c = col_rock
		elif g == IsleTileMapScript.Ground.PLAZA:
			c = col_plaza
		elif g == IsleTileMapScript.Ground.AIRPORT_DOCK:
			c = col_dock
		else:
			c = col_l3 if lv >= 3 else (col_l2 if lv == 2 else col_l1)
			if tile_map.get_path(x, z) != IsleTileMapScript.PathKind.NONE:
				c = col_path
		if tile_map.is_boundary_ridge(x, z):
			c = col_ridge_hi if lv >= 3 else col_ridge_lo
		_minimap_bytes[o] = c.r8
		_minimap_bytes[o + 1] = c.g8
		_minimap_bytes[o + 2] = c.b8
		_minimap_bytes[o + 3] = 255

	if partial:
		_upload_minimap()
		return
	_minimap_markers.clear()
	for p_v in tile_map.placements.values():
		var p := p_v as Dictionary
		var k := String(p.get("kind", ""))
		if is_lk and k.ends_with("_tree"):
			var tx_i := int(p.get("cx", 0))
			var tz_i := int(p.get("cz", 0))
			if tile_map.in_bounds(tx_i, tz_i):
				var ot := (tz_i * w + tx_i) * 4
				_minimap_markers[ot] = true
				_minimap_bytes[ot] = col_tree.r8
				_minimap_bytes[ot + 1] = col_tree.g8
				_minimap_bytes[ot + 2] = col_tree.b8
				_minimap_bytes[ot + 3] = 255
		if k in ["player_tent", "player_house", "villager_tent", "villager_house", "shop_t1", "cabin"]:
			var px := int(p.get("cx", 0))
			var pz := int(p.get("cz", 0))
			var sz_i := 4 if k in ["player_house", "shop_t1", "cabin"] else 3
			var mc := col_tent if (k == "player_tent" or k == "player_house") else (col_shop if (k == "shop_t1" or k == "cabin") else col_vil)
			var mr := mc.r8
			var mg := mc.g8
			var mb := mc.b8
			for dz in range(sz_i):
				for dx in range(sz_i):
					var bx := px + dx
					var bz := pz + dz
					if tile_map.in_bounds(bx, bz):
						var ob := (bz * w + bx) * 4
						_minimap_markers[ob] = true
						_minimap_bytes[ob] = mr
						_minimap_bytes[ob + 1] = mg
						_minimap_bytes[ob + 2] = mb
						_minimap_bytes[ob + 3] = 255

	_upload_minimap()


func _upload_minimap() -> void:
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	if _minimap_img == null:
		_minimap_img = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, _minimap_bytes)
	else:
		_minimap_img.set_data(w, h, false, Image.FORMAT_RGBA8, _minimap_bytes)
	if _minimap_tex == null:
		_minimap_tex = ImageTexture.create_from_image(_minimap_img)
	else:
		_minimap_tex.update(_minimap_img)
	queue_redraw()


func pulse_autosave(label: String = "已自动保存", duration: float = 1.35) -> void:
	_autosave_label = label if not label.is_empty() else "已自动保存"
	_autosave_ttl = maxf(_autosave_ttl, duration)
	if DisplayServer.get_name() == "headless":
		_autosave_vis_t = 1.0
	queue_redraw()


func is_autosave_visible() -> bool:
	return _autosave_ttl > 0.0 or _autosave_vis_t > 0.02


func is_hud_modulate_animating() -> bool:
	return (
		_catch_vis_t > 0.001
		or _toast_vis_t > 0.001
		or _autosave_vis_t > 0.001
		or not is_equal_approx(_chrome_alpha, _last_applied_chrome_alpha)
	)


func _sync_banner_proxies(redraw: bool = true) -> void:
	if _catch_proxy != null and is_instance_valid(_catch_proxy):
		var show_catch := (not modal_blocking) and (_catch_vis_t > 0.02) and (not _catch_card.is_empty()) and _last_catch_card_rect.size.y > 0.0
		_catch_proxy.visible = show_catch
		if show_catch:
			_catch_proxy.modulate.a = clampf(IsleMotionScript.ease_out_ui(_catch_vis_t), 0.0, 1.0)
			if redraw:
				_catch_proxy.queue_redraw()
		else:
			_catch_proxy.modulate.a = 0.0
	if _toast_proxy != null and is_instance_valid(_toast_proxy):
		var show_toast_p := (not modal_blocking) and (_toast_vis_t > 0.02) and (not _toast_text.is_empty()) and _last_toast_rect.size.y > 0.0
		_toast_proxy.visible = show_toast_p
		if show_toast_p:
			_toast_proxy.modulate.a = clampf(IsleMotionScript.ease_out_ui(_toast_vis_t), 0.0, 1.0)
			if redraw:
				_toast_proxy.queue_redraw()
		else:
			_toast_proxy.modulate.a = 0.0


func show_toast(msg: String, duration: float = 2.6) -> void:
	var was_showing := (_toast_vis_t > 0.15 and not _toast_text.is_empty() and _toast_draw_w > 0.0)
	var text_changed := (_toast_text != msg)
	if text_changed:
		_toast_text = msg
		_toast_tokens = M.tokenize_rich_text(msg) if not msg.is_empty() else []
	_toast_ttl = duration if not _toast_text.is_empty() else 0.0
	if DisplayServer.get_name() == "headless":
		_toast_vis_t = 1.0 if (not _toast_text.is_empty() and _toast_ttl > 0.0) else 0.0
		_toast_morph_t = 1.0
	elif was_showing and text_changed and not _toast_text.is_empty() and not IsleMotionScript.is_reduced_motion():
		_toast_morph_from_w = _toast_draw_w
		_toast_morph_t = 0.0
	elif _toast_text.is_empty() or not was_showing or IsleMotionScript.is_reduced_motion():
		_toast_morph_t = 1.0
	_banners_dirty = true
	if size.x >= 10.0 and size.y >= 10.0:
		_compute_top_banners()
	else:
		_sync_banner_proxies(true)
	queue_redraw()


func clear_toast() -> void:
	_toast_text = ""
	_toast_tokens.clear()
	_toast_ttl = 0.0
	_toast_vis_t = 0.0
	_toast_draw_w = 0.0
	_toast_morph_from_w = 0.0
	_toast_morph_t = 1.0
	_last_toast_rect = Rect2()
	_catch_card.clear()
	_catch_card_ttl = 0.0
	_catch_vis_t = 0.0
	_catch_celebrate_t = 1.0
	_last_catch_card_rect = Rect2()
	_banners_dirty = true
	_sync_banner_proxies(true)
	queue_redraw()


func show_catch_card(item_id: String, disp_name: String, cm_val: float, quip: String, is_new: bool, streak: int, thumb_baker: Variant = null, full_pocket: bool = false, variant_badge: String = "", variant: String = "") -> void:
	_thumb_baker_ref = thumb_baker
	_catch_card = {
		"item_id": item_id,
		"name": disp_name,
		"cm": cm_val,
		"quip": quip,
		"is_new": is_new,
		"streak": streak,
		"full_pocket": full_pocket,
		"variant_badge": variant_badge,
		"variant": variant,
	}
	_catch_card_ttl = 4.0
	var has_sheen := is_new or streak >= 2 or not variant_badge.is_empty()
	if DisplayServer.get_name() == "headless":
		_catch_vis_t = 1.0
		_catch_celebrate_t = 1.0
	else:
		_catch_celebrate_t = 0.0 if (has_sheen and not IsleMotionScript.is_reduced_motion()) else 1.0
	_toast_text = ""
	_toast_tokens.clear()
	_toast_ttl = 0.0
	_toast_vis_t = 0.0
	_last_toast_rect = Rect2()
	_banners_dirty = true
	if size.x >= 10.0 and size.y >= 10.0:
		_compute_top_banners()
	else:
		_sync_banner_proxies(true)
	queue_redraw()


func set_context_prompt(label: String) -> void:
	var eff := "" if (in_interior and label == "走出家门") else label
	if eff.is_empty():
		set_nearby_entries([])
	else:
		set_nearby_entries([{"key": "legacy:%s" % eff, "label": eff, "icon": "sparkle", "multi": false, "disabled": false, "legacy": true}])


func set_nearby_entries(entries: Array[Dictionary]) -> void:
	var filtered: Array[Dictionary] = []
	for ev in entries:
		var lbl := String(ev.get("label", "")).strip_edges()
		if lbl.is_empty():
			continue
		if in_interior and lbl == "走出家门":
			continue
		filtered.append(ev)
		if filtered.size() >= MAX_NEARBY_BTNS:
			break
	var sig_parts: PackedStringArray = PackedStringArray()
	for fv in filtered:
		sig_parts.append("%s|%s|%s|%d|%d" % [
			String(fv.get("key", "")),
			String(fv.get("label", "")),
			String(fv.get("icon", "")),
			1 if bool(fv.get("multi", false)) else 0,
			1 if bool(fv.get("disabled", false)) else 0,
		])
	var next_sig := ";".join(sig_parts)
	var next_primary := String(filtered[0].get("label", "")) if not filtered.is_empty() else ""
	var next_primary_key := String(filtered[0].get("key", "")) if not filtered.is_empty() else ""
	if next_sig == _nearby_sig and context_prompt_label == next_primary:
		return
	# Prevent accidental misclick when a time-sensitive fishing reel prompt disappears and another action takes slot 0.
	if _nearby_primary_key == "reel_fish" and not next_primary_key.is_empty() and next_primary_key != "reel_fish":
		if is_inside_tree():
			_nearby_slot0_guard_until_ms = Time.get_ticks_msec() + 500
			_nearby_slot0_guard_gen += 1
			var guard_gen := _nearby_slot0_guard_gen
			get_tree().create_timer(0.52, true, false, true).timeout.connect(func() -> void:
				if not is_instance_valid(self) or guard_gen != _nearby_slot0_guard_gen:
					return
				_nearby_slot0_guard_until_ms = 0
				_layout_controls()
			, CONNECT_ONE_SHOT)
		else:
			_nearby_slot0_guard_until_ms = 0
	elif next_primary_key == "reel_fish" or next_primary_key.is_empty():
		_nearby_slot0_guard_until_ms = 0
		_nearby_slot0_guard_gen += 1
	_nearby_primary_key = next_primary_key
	_nearby_sig = next_sig
	_nearby_entries = filtered
	context_prompt_label = next_primary
	_last_applied_chrome_alpha = -1.0
	_layout_controls()


func _layout_controls() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_last_layout_size = vs
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var px_desk := _is_pixel_desktop()
	var m := M.SP_8 if _is_compact else M.SP_16

	var phone_unlocked := onboarding == null or onboarding.phone_unlocked
	_phone_btn.visible = phone_unlocked and not modal_blocking and not dialogue_open
	var in_h := M.H_KEY_SM if px_desk else (M.H_KEY_MD if _is_compact else M.H_KEY_LG)
	var touch := OS.has_feature("android")
	if touch:
		in_h = 34.0
	var sq_w := in_h
	var pill_w := 60.0 if px_desk else (sq_w if _is_compact else 68.0)
	var in_y := roundf(m)
	var gap_intra := M.SP_4 if (px_desk or _is_compact) else M.SP_8
	var gap_group := M.SP_12 if (px_desk or _is_compact) else M.SP_16

	# Group 1 (System & Meta Anchor): [掌机] + [设置] + [状态] stay fixed icon-only indoors & outdoors!
	var in_x := roundf(m)
	var has_sys_group := false
	_phone_btn.set_key_size(Vector2(sq_w, in_h))
	_phone_btn.position = Vector2(in_x, in_y)
	if _phone_btn.visible:
		in_x = _phone_btn.position.x + _phone_btn.size.x + gap_intra
		has_sys_group = true
	_settings_btn.visible = phone_unlocked and not modal_blocking and not dialogue_open
	if _settings_btn.visible:
		_settings_btn.icon_only = true
		_settings_btn.display_label = ""
		_settings_btn.set_key_size(Vector2(sq_w, in_h))
		_settings_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _settings_btn.position.x + _settings_btn.size.x + gap_intra
		has_sys_group = true
	_saves_btn.visible = false
	book_btn.visible = book_enabled and _settings_btn.visible
	if book_btn.visible:
		book_btn.icon_only = true
		book_btn.display_label = ""
		book_btn.set_key_size(Vector2(sq_w, in_h))
		book_btn.position = Vector2(roundf(in_x), in_y)
		in_x = book_btn.position.x + book_btn.size.x + gap_intra
		has_sys_group = true
	if _focus_btn != null:
		_focus_btn.visible = false
	if has_sys_group:
		in_x = in_x - gap_intra + gap_group

	# Group 2 (Spatial / Room Context): Outdoor [镜头居中] OR Indoor [布置 + 仓库 + 关灯] + 12/16px quarantine + [走出家门]
	var show_in := in_interior and not modal_blocking and not dialogue_open
	var has_spatial_group := false
	_recenter_btn.visible = (not in_interior) and (onboarding == null or onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN) and not modal_blocking and not dialogue_open
	if _recenter_btn.visible:
		_recenter_btn.icon_only = true
		_recenter_btn.set_key_size(Vector2(sq_w, in_h))
		_recenter_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _recenter_btn.position.x + _recenter_btn.size.x + gap_intra
		has_spatial_group = true
	if _overhead_btn != null:
		_overhead_btn.visible = _recenter_btn.visible
		if _overhead_btn.visible:
			_overhead_btn.icon_only = true
			_overhead_btn.set_key_size(Vector2(sq_w, in_h))
			_overhead_btn.position = Vector2(roundf(in_x), in_y)
			in_x = _overhead_btn.position.x + _overhead_btn.size.x + gap_intra
			has_spatial_group = true
	if _cutaway_btn != null:
		_cutaway_btn.visible = _recenter_btn.visible
		if _cutaway_btn.visible:
			_cutaway_btn.icon_only = true
			_cutaway_btn.set_key_size(Vector2(sq_w, in_h))
			_cutaway_btn.position = Vector2(roundf(in_x), in_y)
			in_x = _cutaway_btn.position.x + _cutaway_btn.size.x + gap_intra
			has_spatial_group = true
	var has_room_edit := false
	_decor_btn.visible = show_in and interior_editable
	if _decor_btn.visible:
		_decor_btn.icon_only = _is_compact and not px_desk
		_decor_btn.display_label = "" if (_is_compact and not px_desk) else "布置"
		_decor_btn.set_key_size(Vector2(pill_w, in_h))
		_decor_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _decor_btn.position.x + _decor_btn.size.x + gap_intra
		has_room_edit = true
		has_spatial_group = true
	_storage_btn.visible = show_in and interior_editable and home_stage >= 1
	if _storage_btn.visible:
		_storage_btn.icon_only = _is_compact and not px_desk
		_storage_btn.display_label = "" if (_is_compact and not px_desk) else "仓库"
		_storage_btn.set_key_size(Vector2(pill_w, in_h))
		_storage_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _storage_btn.position.x + _storage_btn.size.x + gap_intra
		has_room_edit = true
		has_spatial_group = true
	_room_light_btn.visible = show_in and interior_editable
	if _room_light_btn.visible:
		_room_light_btn.icon_only = _is_compact and not px_desk
		_room_light_btn.display_label = "" if (_is_compact and not px_desk) else ("关灯" if room_light_on else "开灯")
		_room_light_btn.hover_label = "关灯" if room_light_on else "开灯"
		_room_light_btn.tone = "mint" if room_light_on else "normal"
		_room_light_btn.set_key_size(Vector2(pill_w, in_h))
		_room_light_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _room_light_btn.position.x + _room_light_btn.size.x + gap_intra
		has_room_edit = true
		has_spatial_group = true
	_exit_in_btn.visible = show_in
	if _exit_in_btn.visible:
		if has_room_edit:
			in_x = in_x - gap_intra + gap_group
		_exit_in_btn.icon_only = true
		_exit_in_btn.display_label = ""
		_exit_in_btn.set_key_size(Vector2(sq_w, in_h))
		_exit_in_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _exit_in_btn.position.x + _exit_in_btn.size.x + gap_intra
		has_spatial_group = true
	if has_spatial_group:
		in_x = in_x - gap_intra + gap_group
	# Group 3 (Read-only Fruit Stamina Meter): strictly separated by gap_group from interactive buttons
	_top_left_next_x = roundf(in_x)

	# Bottom-Right Column: Unified right & left alignment rail across [口袋 + 工具] pair & Minimap bezel!
	var hide_bottom := modal_blocking or dialogue_open
	_pockets_btn.visible = not hide_bottom
	_tools_btn.visible = not hide_bottom
	if px_desk:
		_pockets_btn.icon_only = false
		_tools_btn.icon_only = false
		var bw_d := 64.0
		var bh_d := 34.0 if touch else M.H_KEY_SM
		var pair_w_d := bw_d * 2.0 + M.SP_4 # 132px unified column width flush with minimap!
		var mm_bot_d := vs.y - m - bh_d - M.SP_8
		var mm_max_h_d := maxf(76.0, floorf(mm_bot_d - (vs.y * 0.5 + 52.0)))
		if touch:
			pair_w_d = 92.0
			mm_max_h_d = 80.0
		var mm_h_d := minf(_minimap_frame_height_for_width(pair_w_d, 4.0), mm_max_h_d)
		_tools_btn.set_key_size(Vector2(bw_d, bh_d))
		_pockets_btn.set_key_size(Vector2(bw_d, bh_d))
		_tools_btn.position = Vector2(vs.x - m - bw_d, vs.y - m - bh_d)
		_pockets_btn.position = Vector2(vs.x - m - bw_d * 2.0 - M.SP_4, vs.y - m - bh_d)
		_minimap_rect = Rect2(vs.x - m - pair_w_d, mm_bot_d - mm_h_d, pair_w_d, mm_h_d)
	elif _is_compact:
		_pockets_btn.icon_only = true
		_tools_btn.icon_only = true
		_tools_btn.set_key_size(Vector2(M.H_KEY_MD, M.H_KEY_MD))
		_pockets_btn.set_key_size(Vector2(M.H_KEY_MD, M.H_KEY_MD))
		_tools_btn.position = Vector2(vs.x - m - M.H_KEY_MD, vs.y - m - M.H_KEY_MD)
		_pockets_btn.position = Vector2(vs.x - m - M.H_KEY_MD * 2.0 - M.SP_4, vs.y - m - M.H_KEY_MD)
		_minimap_rect = Rect2()
	else:
		_pockets_btn.icon_only = false
		_tools_btn.icon_only = false
		var bw := 76.0
		var bh := M.H_KEY_LG
		var pair_w := bw * 2.0 + M.SP_8 # 160px unified column width
		var mm_h := _minimap_frame_height_for_width(pair_w, 6.0)
		_tools_btn.set_key_size(Vector2(bw, bh))
		_pockets_btn.set_key_size(Vector2(bw, bh))
		_tools_btn.position = Vector2(vs.x - m - bw, vs.y - m - bh)
		_pockets_btn.position = Vector2(vs.x - m - pair_w, vs.y - m - bh)
		_minimap_rect = Rect2(vs.x - m - pair_w, vs.y - m - bh - M.SP_8 - mm_h, pair_w, mm_h)

	var show_nearby := (not _nearby_entries.is_empty()) and (not hide_bottom)
	var draw_mm := _should_draw_minimap() and _minimap_rect.has_area()
	_last_minimap_drawn = draw_mm
	var stack_bottom_y := (_minimap_rect.position.y - M.SP_12) if draw_mm else (_pockets_btn.position.y - M.SP_12)
	var stack_top_limit := m + (M.SP_32 if px_desk else M.SP_48)
	var n_ch := M.H_KEY_SM if px_desk else (M.H_KEY_MD if _is_compact else M.H_KEY_LG)
	if touch:
		n_ch = 30.0
	var n_gap := M.SP_4
	var n_min_w := 76.0 if px_desk else (84.0 if _is_compact else 102.0)
	var n_max_w := 148.0 if px_desk else (136.0 if _is_compact else 182.0)
	var cur_y_bot := stack_bottom_y
	for ni in range(_nearby_btns.size()):
		var nb := _nearby_btns[ni]
		if show_nearby and ni < _nearby_entries.size() and (cur_y_bot - n_ch) >= stack_top_limit:
			var ent := _nearby_entries[ni]
			var raw_lbl := String(ent.get("label", ""))
			var is_multi := bool(ent.get("multi", false))
			var pad_w := (34.0 if px_desk else 42.0) + (11.0 if is_multi else 0.0)
			var fit_lbl := M.fit_text_px(raw_lbl, n_max_w - pad_w, 12)
			var tw := M.measure_text_px(fit_lbl, 12)
			var cw := roundf(clampf(tw + pad_w, n_min_w, n_max_w))
			var cy := roundf(cur_y_bot - n_ch)
			var next_icon := String(ent.get("icon", "sparkle"))
			var slot0_guarded := (ni == 0 and Time.get_ticks_msec() < _nearby_slot0_guard_until_ms)
			var next_dis := bool(ent.get("disabled", false)) or slot0_guarded
			if (
				nb.icon_name != next_icon
				or nb.display_label != fit_lbl
				or nb.show_more_dots != is_multi
				or nb.disabled != next_dis
				or nb.tone != "mint"
			):
				nb.icon_name = next_icon
				nb.display_label = fit_lbl
				nb.show_more_dots = is_multi
				nb.disabled = next_dis
				nb.tone = "mint"
				nb.queue_redraw()
			nb.set_key_size(Vector2(cw, n_ch))
			var nb_x := roundf(vs.x - m - cw)
			if _resident_rail != null and is_instance_valid(_resident_rail) and _resident_rail.is_rail_visible():
				var rr_nb := _resident_rail.get_rail_rect()
				var cand_nb := Rect2(nb_x, cy, cw, n_ch)
				if cand_nb.intersects(rr_nb.grow(M.SP_4)):
					nb_x = roundf(maxf(m, rr_nb.position.x - M.SP_8 - cw))
			nb.position = Vector2(nb_x, cy)
			nb.visible = true
			cur_y_bot = cy - n_gap
		else:
			nb.visible = false
	_compute_top_banners()


func set_building_place_banner(info: Dictionary) -> void:
	_place_banner = info.duplicate(true)
	var pb_txt := String(_place_banner.get("text", ""))
	_place_banner_tokens = M.tokenize_rich_text(pb_txt) if not pb_txt.is_empty() else []
	_compute_top_banners()
	queue_redraw()


func is_building_place_active() -> bool:
	return not _place_banner.is_empty()


func set_fishing_charge_state(active: bool, ratio: float = 0.0, valid_water: bool = false, dist_m: float = 0.0) -> void:
	if not active:
		if not _fish_charge_state.is_empty():
			_fish_charge_state.clear()
			queue_redraw()
		return
	_fish_charge_state = {
		"active": true,
		"ratio": clampf(ratio, 0.0, 1.0),
		"valid": valid_water,
		"dist_m": dist_m,
	}
	queue_redraw()


func _get_rest_state() -> Dictionary:
	if not _is_playable_control_active():
		return {}
	var ctl := _get_controlled_cid_norm()
	if ctl == "clover" or ctl.is_empty():
		if villagers == null or not bool(villagers.get("manager_only")):
			return {}
		var life: Variant = villagers.get("life")
		if life == null:
			return {}
		var mode := String(life.get("mode"))
		if mode == "awake" or mode.is_empty():
			return {}
		var body: Dictionary = life.call("body") if life.has_method("body") else {}
		return {"mode": mode, "energy": clampi(roundi(float(body.get("energy", 100.0))), 0, 100)}
	if kernel_ref != null and is_instance_valid(kernel_ref) and kernel_ref.has_method("get_resident_body"):
		var bd: Variant = kernel_ref.call("get_resident_body", ctl)
		if bd != null:
			var rmode := String(bd.get("mode"))
			if rmode == "awake" or rmode.is_empty():
				return {}
			var rbody: Dictionary = bd.call("body") if bd.has_method("body") else {}
			return {"mode": rmode, "energy": clampi(roundi(float(rbody.get("energy", 100.0))), 0, 100)}
	return {}


func _resolve_active_whisper_hint() -> String:
	if modal_blocking or dialogue_open or in_interior or is_building_place_active():
		return ""
	if kernel_ref != null and is_instance_valid(kernel_ref):
		var tf_h: Variant = kernel_ref.get("terraforming")
		if tf_h != null and bool(tf_h.get("helmet_on")):
			return ""
		if kernel_ref.has_method("is_building_place_mode") and bool(kernel_ref.call("is_building_place_mode")):
			return ""
	if ui_root_ref != null and is_instance_valid(ui_root_ref) and ui_root_ref.has_method("is_modal_open"):
		if bool(ui_root_ref.call("is_modal_open", "terraforming_bar")) or bool(ui_root_ref.call("is_modal_open", "outdoor_decor_ui")) or bool(ui_root_ref.call("is_modal_open", "camera_mode")):
			return ""
	if kernel_ref != null and is_instance_valid(kernel_ref) and kernel_ref.has_method("get_partner_stroll_whisper"):
		var sh: String = String(kernel_ref.call("get_partner_stroll_whisper"))
		if not sh.is_empty() and _place_banner.is_empty() and _get_rest_state().is_empty() and not (_catch_vis_t > 0.02 and not _catch_card.is_empty()):
			return sh
	if onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE and onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
		return onboarding.get_current_objective_hint(pockets)
	return ""


func _compute_top_banners(redraw_proxies: bool = true) -> void:
	_banners_dirty = false
	var vs := size
	var m := M.SP_8 if _is_compact else M.SP_16
	var top_btns := _get_top_left_buttons()
	_derby_pill_rect = Rect2()
	if seasonal_events != null and bool(seasonal_events.get("derby_active")) and not modal_blocking:
		var dp_w := 148.0 if _is_compact else 196.0
		var dp_h := 28.0 if _is_compact else 32.0
		_derby_pill_rect = Rect2(roundf((vs.x - dp_w) * 0.5), m, dp_w, dp_h)
	var top_banner_base := (_derby_pill_rect.end.y + M.SP_8) if _derby_pill_rect.size.y > 0.0 else m

	# Live Resting / Sleeping status pill with direct 1-click [唤醒] keycap right on HUD!
	_sleep_pill_rect = Rect2()
	var rst := _get_rest_state()
	if not rst.is_empty() and not modal_blocking and not dialogue_open:
		var is_sleep := String(rst["mode"]) == "sleep"
		var ene := int(rst["energy"])
		var txt := ("睡梦中 · 精力 %d/100" if is_sleep else "休息中 · 精力 %d/100") % ene
		var wk_w := 60.0 if _is_compact else 64.0
		var wk_h := 20.0 if _is_compact else 24.0
		var sp_w := minf(vs.x - m * 2.0, roundf(M.measure_text_px(txt, 12) + wk_w + 40.0))
		var sp_h := 28.0 if _is_compact else 32.0
		var sp_y := top_banner_base
		var cand := Rect2(roundf((vs.x - sp_w) * 0.5), sp_y, sp_w, sp_h)
		for tb in top_btns:
			if tb != null and tb.visible and cand.intersects(Rect2(tb.position, tb.size).grow(M.SP_4)):
				cand.position.y = maxf(cand.position.y, roundf(tb.position.y + tb.size.y + M.SP_8))
		if stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
			var sr_st0 := _compute_stamina_rect()
			if cand.intersects(sr_st0.grow(M.SP_4)):
				cand.position.y = maxf(cand.position.y, roundf(sr_st0.end.y + M.SP_8))
		_sleep_pill_rect = cand
		if _wake_btn != null:
			_wake_btn.visible = _is_playable_control_active()
			_wake_btn.display_label = "唤醒" if is_sleep else "起身"
			_wake_btn.set_key_size(Vector2(wk_w, wk_h))
			_wake_btn.position = Vector2(roundf(_sleep_pill_rect.end.x - wk_w - M.SP_4), roundf(_sleep_pill_rect.position.y + (sp_h - wk_h) * 0.5))
		top_banner_base = _sleep_pill_rect.end.y + M.SP_8
	elif _wake_btn != null:
		_wake_btn.visible = false

	# Live Direct-Mouse Building Placement Banner with inline pixel keycaps + [取消] button
	_place_banner_rect = Rect2()
	if not _place_banner.is_empty() and not modal_blocking and not dialogue_open:
		var cb_w := 60.0 if _is_compact else 64.0
		var cb_h := 24.0
		var pb_w := minf(vs.x - m * 2.0, roundf(M.measure_rich_tokens_px(_place_banner_tokens, 12) + cb_w + 40.0))
		var pb_h := 32.0
		var cand_p := Rect2(roundf((vs.x - pb_w) * 0.5), top_banner_base, pb_w, pb_h)
		for tb in top_btns:
			if tb != null and tb.visible and cand_p.intersects(Rect2(tb.position, tb.size).grow(M.SP_4)):
				cand_p.position.y = maxf(cand_p.position.y, roundf(tb.position.y + tb.size.y + M.SP_8))
		if stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
			var sr_st_p := _compute_stamina_rect()
			if cand_p.intersects(sr_st_p.grow(M.SP_4)):
				cand_p.position.y = maxf(cand_p.position.y, roundf(sr_st_p.end.y + M.SP_8))
		_place_banner_rect = cand_p
		if _place_cancel_btn != null:
			_place_cancel_btn.visible = true
			_place_cancel_btn.set_key_size(Vector2(cb_w, cb_h))
			_place_cancel_btn.position = Vector2(roundf(_place_banner_rect.end.x - cb_w - M.SP_4), roundf(_place_banner_rect.position.y + (pb_h - cb_h) * 0.5))
		top_banner_base = _place_banner_rect.end.y + M.SP_8
	elif _place_cancel_btn != null:
		_place_cancel_btn.visible = false

	_last_catch_card_rect = Rect2()
	if _catch_vis_t > 0.02 and not _catch_card.is_empty():
		var c_ease := IsleMotionScript.ease_out_ui(_catch_vis_t)
		var c_slide := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - c_ease) * (8.0 if _derby_pill_rect.size.y > 0.0 else -14.0))
		var has_sub_c := bool(_catch_card.get("full_pocket", false))
		var cw_c := (312.0 if _is_compact else 380.0) if not has_sub_c else (336.0 if _is_compact else 412.0)
		var ch_c := (52.0 if _is_compact else 58.0) if not has_sub_c else (62.0 if _is_compact else 70.0)
		var cx_c := roundf((vs.x - cw_c) * 0.5)
		var cy_base := top_banner_base
		var c_settled := Rect2(cx_c, cy_base, cw_c, ch_c)
		if not dialogue_open and stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
			var sr_st := _compute_stamina_rect()
			if c_settled.intersects(sr_st.grow(4.0)):
				cy_base = roundf(sr_st.end.y + 6.0)
		_last_catch_card_rect = Rect2(cx_c, roundf(cy_base + c_slide), cw_c, ch_c)

	_last_whisper_rect = Rect2()
	var whisper_s: String = _resolve_active_whisper_hint()
	if not whisper_s.is_empty():
		var w_tokens: Array[Dictionary] = M.tokenize_rich_text(whisper_s)
		var has_w_key: bool = false
		for wt_v in w_tokens:
			if String((wt_v as Dictionary).get("kind", "")) == "key":
				has_w_key = true
				break
		var text_px: float = M.measure_rich_tokens_px(w_tokens, 12)
		var hw: float = minf(vs.x - m * 2.0, roundf(text_px + 38.0))
		var hh_w: float = 30.0 if has_w_key else 28.0
		var hy_top: float = (_derby_pill_rect.end.y + M.SP_8) if _derby_pill_rect.size.y > 0.0 else m
		var hr := Rect2(roundf((vs.x - hw) * 0.5), hy_top, hw, hh_w)
		for tb in top_btns:
			if tb != null and tb.visible and hr.intersects(Rect2(tb.position, tb.size).grow(M.SP_4)):
				hr.position.y = maxf(hr.position.y, roundf(tb.position.y + tb.size.y + M.SP_8))
		if stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
			var sr_st_w := _compute_stamina_rect()
			if hr.intersects(sr_st_w.grow(M.SP_4)):
				hr.position.y = maxf(hr.position.y, roundf(sr_st_w.end.y + M.SP_8))
		_last_whisper_rect = hr

	_last_toast_rect = Rect2()
	if _toast_vis_t > 0.02 and not _toast_text.is_empty() and _last_catch_card_rect.size.y <= 0.0:
		var t_ease := IsleMotionScript.ease_out_ui(_toast_vis_t)
		var t_slide := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - t_ease) * -8.0)
		var toast_base := (_place_banner_rect.end.y + 6.0) if _place_banner_rect.size.y > 0.0 else ((_sleep_pill_rect.end.y + 6.0) if _sleep_pill_rect.size.y > 0.0 else ((_derby_pill_rect.end.y + 8.0) if _derby_pill_rect.size.y > 0.0 else (m + 2.0)))
		var target_tw := roundf(M.measure_rich_tokens_px(_toast_tokens, 12) + 32.0)
		var tw := target_tw
		if _toast_morph_t < 0.999 and _toast_morph_from_w > 0.0 and not IsleMotionScript.is_reduced_motion():
			tw = roundf(lerpf(_toast_morph_from_w, target_tw, IsleMotionScript.ease_out_ui(_toast_morph_t)))
		_toast_draw_w = tw
		var th := 24.0 if _is_pixel_desktop() else 30.0
		var tx_t := roundf((vs.x - tw) * 0.5)
		var ty_base := maxf(toast_base, m + (30.0 if (onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE) else 2.0))
		if _last_whisper_rect.has_area():
			ty_base = maxf(ty_base, _last_whisper_rect.end.y + 6.0)
		var tr_settled := Rect2(tx_t, ty_base, tw, th)
		# Keep long toast banners cleanly below ALL top-left toolbar buttons so nothing overlaps!
		var top_clear_y := ty_base
		for tb in top_btns:
			if tb != null and tb.visible:
				var tb_r := Rect2(tb.position, tb.size).grow(4.0)
				if tr_settled.intersects(tb_r):
					top_clear_y = maxf(top_clear_y, roundf(tb.position.y + tb.size.y + 6.0))
		tr_settled.position.y = top_clear_y
		if not dialogue_open and stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
			var sr_st_t := _compute_stamina_rect()
			if tr_settled.intersects(sr_st_t.grow(4.0)):
				tr_settled.position.y = maxf(tr_settled.position.y, roundf(sr_st_t.end.y + 6.0))
		_last_toast_rect = Rect2(tx_t, roundf(tr_settled.position.y + t_slide), tw, th)

	_sync_banner_proxies(redraw_proxies)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_outside_window = true
		_idle_sec = maxf(_idle_sec, 0.0)
		_offscreen_hovered = false
		if _hovered_icon_btn != null:
			_set_hovered_icon_btn(null)
		if _resident_rail != null and is_instance_valid(_resident_rail):
			_resident_rail.clear_hover_state()
		if _offscreen_touch_idx < 0:
			_offscreen_pressed = false
	elif what == NOTIFICATION_WM_MOUSE_ENTER:
		_mouse_outside_window = false
		_idle_sec = 0.0


func _get_controlled_cid_norm() -> String:
	if kernel_ref == null or not is_instance_valid(kernel_ref):
		return "clover"
	var ctl: Variant = kernel_ref.get("controlled_cid")
	if ctl == null:
		return "clover"
	return String(ctl).strip_edges().to_lower()


func _is_playable_control_active() -> bool:
	var ctl := _get_controlled_cid_norm()
	if ctl.is_empty():
		return false
	if kernel_ref != null and is_instance_valid(kernel_ref) and kernel_ref.has_method("is_playable_resident"):
		return bool(kernel_ref.call("is_playable_resident", ctl))
	return ctl == "clover"


func _is_hero_control_active() -> bool:
	## R2-G.1: true only while the player actually controls Clover.
	return _get_controlled_cid_norm() == "clover"


func _resolve_player_actor() -> Node3D:
	## The framed resident, not necessarily the hero. Hands-off view mode has no indicator at all.
	if view_resident_cid.is_empty():
		return null
	if player_actor_ref != null and is_instance_valid(player_actor_ref):
		if view_resident_cid != "clover" and not player_actor_ref.is_visible_in_tree():
			return null
		return player_actor_ref
	## R2-R.3: NEVER silently fall back to Clover when the viewed resident is the partner. Resolving
	## through the kernel returns the LIVE actor for `view_cid` (or null when it is missing / hidden).
	if kernel_ref != null and is_instance_valid(kernel_ref):
		if kernel_ref.has_method("get_resident_actor"):
			var rv: Variant = kernel_ref.call("get_resident_actor", view_resident_cid)
			if is_instance_valid(rv) and rv is Node3D:
				player_actor_ref = rv as Node3D
				if view_resident_cid != "clover" and not player_actor_ref.is_visible_in_tree():
					return null
				return player_actor_ref
			return null
		var pa: Variant = kernel_ref.get("player_actor")
		if is_instance_valid(pa) and pa is Node3D:
			player_actor_ref = pa as Node3D
			return player_actor_ref
	return null


func _can_show_offscreen_indicator() -> bool:
	if not visible or in_interior or modal_blocking or dialogue_open:
		return false
	if onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		return false
	if is_building_place_active():
		return false
	if kernel_ref != null and is_instance_valid(kernel_ref) and kernel_ref.has_method("is_building_place_mode") and bool(kernel_ref.call("is_building_place_mode")):
		return false
	if camera_rig_ref != null and is_instance_valid(camera_rig_ref) and bool(camera_rig_ref.get("desktop_pet_paused")):
		return false
	if ui_root_ref != null and is_instance_valid(ui_root_ref) and ui_root_ref.has_method("is_modal_open"):
		if bool(ui_root_ref.call("is_modal_open", "camera_mode")) or bool(ui_root_ref.call("is_modal_open", "outdoor_decor_ui")) or bool(ui_root_ref.call("is_modal_open", "decor_ui")):
			return false
	if size.x < 64.0 or size.y < 64.0:
		return false
	return _resolve_player_actor() != null and game_ref != null and is_instance_valid(game_ref)


func _is_offscreen_pill_interactive() -> bool:
	return _can_show_offscreen_indicator() and (_offscreen_active or _offscreen_vis_t > 0.05) and _offscreen_hit_rect.has_area()


func _project_hero_to_hud() -> Dictionary:
	var act := _resolve_player_actor()
	if act == null or game_ref == null or not is_instance_valid(game_ref):
		return {"ok": false}
	var anchor_v: Variant = act.get("current_anchor_pos")
	var anchor_p: Vector3 = (anchor_v as Vector3) if (anchor_v is Vector3) else act.global_position
	var world_p := anchor_p + Vector3(0.0, 0.9, 0.0)
	var cam: Camera3D = game_ref.get("pixel_cam") as Camera3D
	if cam == null:
		return {"ok": false}
	var hud_pt := Vector2.ZERO
	if game_ref.has_method("_world_to_screen"):
		var scr_pt: Vector2 = game_ref.call("_world_to_screen", world_p) as Vector2
		if ui_root_ref != null and is_instance_valid(ui_root_ref) and ui_root_ref.has_method("screen_to_ui"):
			hud_pt = ui_root_ref.call("screen_to_ui", scr_pt) as Vector2
		else:
			hud_pt = scr_pt / _ui_pixel_scale
	elif game_ref.has_method("sub_vp_to_screen"):
		var scr_pt2: Vector2 = game_ref.call("sub_vp_to_screen", cam.unproject_position(world_p)) as Vector2
		if ui_root_ref != null and is_instance_valid(ui_root_ref) and ui_root_ref.has_method("screen_to_ui"):
			hud_pt = ui_root_ref.call("screen_to_ui", scr_pt2) as Vector2
		else:
			hud_pt = scr_pt2 / _ui_pixel_scale
	else:
		var vp_pt := cam.unproject_position(world_p)
		var cam_vp := cam.get_viewport()
		var vp_sz := Vector2(cam_vp.get_visible_rect().size) if cam_vp != null else Vector2(442.0, 278.0)
		hud_pt = Vector2((vp_pt.x / maxf(vp_sz.x, 1.0)) * size.x, (vp_pt.y / maxf(vp_sz.y, 1.0)) * size.y)
	return {"ok": true, "pos": hud_pt}


func _compute_onboarding_hint_rect() -> Rect2:
	if dialogue_open or onboarding == null or onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE or onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		return Rect2()
	var hint := onboarding.get_current_objective_hint(pockets)
	if hint.is_empty():
		return Rect2()
	var f := ValleyPocketUiTheme.get_pixel_font()
	var m := 8.0 if _is_compact else 16.0
	var hw := roundf((f.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x if f != null else M.measure_text_px(hint, 12)) + 38.0)
	return Rect2(roundf((size.x - hw) * 0.5), m, hw, 28.0)


func _compute_fish_charge_rect() -> Rect2:
	if not bool(_fish_charge_state.get("active", false)) or modal_blocking or dialogue_open:
		return Rect2()
	var m := 8.0 if _is_compact else 16.0
	var fc_w := minf(size.x - m * 2.0, 266.0 if _is_compact else 304.0)
	var fc_h := 30.0 if _is_compact else 34.0
	var fc_y := (_place_banner_rect.end.y + 6.0) if _place_banner_rect.size.y > 0.0 else ((_sleep_pill_rect.end.y + 6.0) if _sleep_pill_rect.size.y > 0.0 else (m + 42.0 if not _is_compact else m + 36.0))
	return Rect2(roundf((size.x - fc_w) * 0.5), roundf(fc_y), fc_w, fc_h)


func _collect_offscreen_obstacles() -> Array[Rect2]:
	var obstacles: Array[Rect2] = []
	if _chrome_alpha > 0.15:
		for b in [_phone_btn, book_btn, _focus_btn, _recenter_btn, _overhead_btn, _settings_btn, _saves_btn, _pockets_btn, _tools_btn, _ctx_btn, _decor_btn, _storage_btn, _room_light_btn, _exit_in_btn]:
			if b != null and b.visible and b.size.x > 1.0 and b.size.y > 1.0:
				obstacles.append(Rect2(b.position, b.size))
		for nb in _nearby_btns:
			if nb != null and nb.visible and nb.size.x > 1.0 and nb.size.y > 1.0:
				obstacles.append(Rect2(nb.position, nb.size))
		if stamina != null and stamina.current > 0 and not dialogue_open:
			obstacles.append(_compute_stamina_rect())
		if _should_draw_minimap() and _minimap_rect.has_area():
			obstacles.append(_minimap_rect)
	for b_always in [_wake_btn, _place_cancel_btn]:
		if b_always != null and b_always.visible and b_always.size.x > 1.0 and b_always.size.y > 1.0:
			obstacles.append(Rect2(b_always.position, b_always.size))
	if not dialogue_open and clock != null:
		var m := M.SP_8 if _is_compact else M.SP_16
		if _is_pixel_desktop():
			obstacles.append(Rect2(m, roundf(size.y - m - 40.0), 128.0, 40.0))
		elif _is_compact:
			obstacles.append(Rect2(m, roundf(size.y - m - 30.0), 176.0, 30.0))
		else:
			obstacles.append(Rect2(m, roundf(size.y - m - 66.0), 214.0, 66.0))
	for r_dyn in [_derby_pill_rect, _sleep_pill_rect, _place_banner_rect, _last_catch_card_rect, _last_autosave_rect, _compute_onboarding_hint_rect(), _compute_fish_charge_rect()]:
		if r_dyn.has_area():
			obstacles.append(r_dyn)
	if ui_root_ref != null and is_instance_valid(ui_root_ref) and ui_root_ref.has_method("has_modal_built") and bool(ui_root_ref.call("has_modal_built", "terraforming_bar")):
		var tbar: Variant = ui_root_ref.get("terraforming_bar")
		if tbar != null and is_instance_valid(tbar) and tbar.has_method("get_obstacle_rects"):
			var tb_rects: Array = tbar.call("get_obstacle_rects") as Array
			for tr_v in tb_rects:
				if tr_v is Rect2 and (tr_v as Rect2).has_area():
					obstacles.append(tr_v as Rect2)
	if _resident_rail != null and is_instance_valid(_resident_rail):
		for rr_o in _resident_rail.get_obstacle_rects():
			obstacles.append(rr_o)
	return obstacles


func _offscreen_union_rect_at(center_pt: Vector2, hero_hud_pos: Vector2) -> Rect2:
	var to_h := hero_hud_pos - center_pt
	var ang := to_h.angle() if to_h.length_squared() > 0.25 else _offscreen_angle
	var arr_g := _compute_offscreen_arrow_geom(ang, 0.0, 2.0)
	var poly := arr_g["hit_poly"] as PackedVector2Array
	var b := Rect2(center_pt.x - 17.0, center_pt.y - 17.0, 34.0, 34.0)
	for v in poly:
		b = b.expand(center_pt + v)
	return Rect2(floorf(b.position.x), floorf(b.position.y), ceilf(b.end.x) - floorf(b.position.x), ceilf(b.end.y) - floorf(b.position.y))


func _avoid_offscreen_obstacles(pos: Vector2, safe_r: Rect2, hero_hud_pos: Vector2) -> Vector2:
	var p := Vector2(clampf(pos.x, safe_r.position.x, safe_r.end.x), clampf(pos.y, safe_r.position.y, safe_r.end.y))
	var obstacles := _collect_offscreen_obstacles()
	if obstacles.is_empty():
		return p
	const BREATHING_GAP := 4.0
	const MAX_EXTENT := 28.0
	var push_r := MAX_EXTENT + BREATHING_GAP # 32px full outer radius (chip + arrow tip + hit slop + >=4px visual gap)
	for _pass in range(4):
		var cur_u := _offscreen_union_rect_at(p, hero_hud_pos)
		var cur_hard := 0
		var cur_soft := 0
		for o0 in obstacles:
			if cur_u.intersects(o0):
				cur_hard += 1
			if cur_u.grow(BREATHING_GAP).intersects(o0):
				cur_soft += 1
		if cur_hard == 0 and cur_soft == 0:
			break
		# Collect escape candidates across all violated and nearby obstacles (handles stacked bars like terraforming + swatches + minimap!)
		var ext_left := maxf(17.0, p.x - cur_u.position.x)
		var ext_right := maxf(17.0, cur_u.end.x - p.x)
		var ext_top := maxf(17.0, p.y - cur_u.position.y)
		var ext_bot := maxf(17.0, cur_u.end.y - p.y)
		var near_box := cur_u.grow(push_r * 3.5)
		var cands: Array[Vector2] = []
		var cluster_u := Rect2()
		var has_cluster := false
		for obs in obstacles:
			var violated := cur_u.grow(BREATHING_GAP).intersects(obs)
			if not violated and not near_box.intersects(obs):
				continue
			if not has_cluster:
				cluster_u = obs
				has_cluster = true
			else:
				cluster_u = cluster_u.merge(obs)
			var lx_exact := clampf(obs.position.x - ext_right - BREATHING_GAP - 1.0, safe_r.position.x, safe_r.end.x)
			var rx_exact := clampf(obs.end.x + ext_left + BREATHING_GAP + 1.0, safe_r.position.x, safe_r.end.x)
			var ty_exact := clampf(obs.position.y - ext_bot - BREATHING_GAP - 1.0, safe_r.position.y, safe_r.end.y)
			var by_exact := clampf(obs.end.y + ext_top + BREATHING_GAP + 1.0, safe_r.position.y, safe_r.end.y)
			var lx_wide := clampf(obs.position.x - push_r, safe_r.position.x, safe_r.end.x)
			var rx_wide := clampf(obs.end.x + push_r, safe_r.position.x, safe_r.end.x)
			var ty_wide := clampf(obs.position.y - push_r, safe_r.position.y, safe_r.end.y)
			var by_wide := clampf(obs.end.y + push_r, safe_r.position.y, safe_r.end.y)
			cands.append_array([
				Vector2(lx_exact, p.y),
				Vector2(rx_exact, p.y),
				Vector2(p.x, ty_exact),
				Vector2(p.x, by_exact),
				Vector2(lx_wide, p.y),
				Vector2(rx_wide, p.y),
				Vector2(p.x, ty_wide),
				Vector2(p.x, by_wide),
				Vector2(lx_wide, ty_wide),
				Vector2(lx_wide, by_wide),
				Vector2(rx_wide, ty_wide),
				Vector2(rx_wide, by_wide),
			])
		if has_cluster:
			var cl_lx := clampf(cluster_u.position.x - push_r, safe_r.position.x, safe_r.end.x)
			var cl_rx := clampf(cluster_u.end.x + push_r, safe_r.position.x, safe_r.end.x)
			var cl_ty := clampf(cluster_u.position.y - push_r, safe_r.position.y, safe_r.end.y)
			var cl_by := clampf(cluster_u.end.y + push_r, safe_r.position.y, safe_r.end.y)
			cands.append_array([
				Vector2(p.x, cl_ty),
				Vector2(p.x, cl_by),
				Vector2(cl_lx, p.y),
				Vector2(cl_rx, p.y),
				Vector2(cl_lx, cl_ty),
				Vector2(cl_rx, cl_ty),
			])
		var best_p := p
		var best_hard := cur_hard
		var best_soft := cur_soft
		var best_d := p.distance_squared_to(pos) if (cur_hard == 0 and cur_soft == 0) else 1e12
		for cand in cands:
			var cu := _offscreen_union_rect_at(cand, hero_hud_pos)
			var hard_hits := 0
			var soft_hits := 0
			for o2 in obstacles:
				if cu.intersects(o2):
					hard_hits += 1
				if cu.grow(BREATHING_GAP).intersects(o2):
					soft_hits += 1
			var d := cand.distance_squared_to(pos)
			if (
				hard_hits < best_hard
				or (hard_hits == best_hard and soft_hits < best_soft)
				or (hard_hits == best_hard and soft_hits == best_soft and d < best_d)
			):
				best_hard = hard_hits
				best_soft = soft_hits
				best_d = d
				best_p = cand
		if best_p == p:
			break
		p = best_p
	return Vector2(clampf(p.x, safe_r.position.x, safe_r.end.x), clampf(p.y, safe_r.position.y, safe_r.end.y))


func _update_offscreen_indicator(delta: float) -> void:
	var was_hovered := _offscreen_hovered
	if not _can_show_offscreen_indicator():
		_offscreen_active = false
		_offscreen_vis_t = 0.0
		_offscreen_hovered = false
		_offscreen_pressed = false
		_offscreen_press_t = 0.0
		_offscreen_hit_rect = Rect2()
		_offscreen_arrow_hit_poly = PackedVector2Array()
		_offscreen_arrow_tip_pos = Vector2.ZERO
		if was_hovered:
			DisplayServer.cursor_set_shape(DisplayServer.CURSOR_ARROW)
		return
	var proj := _project_hero_to_hud()
	if not bool(proj.get("ok", false)):
		_offscreen_active = false
		_offscreen_vis_t = move_toward(_offscreen_vis_t, 0.0, delta / OFFSCREEN_OUT_DUR_S)
		if _offscreen_vis_t <= 0.001:
			_offscreen_vis_t = 0.0
			_offscreen_hit_rect = Rect2()
			_offscreen_arrow_hit_poly = PackedVector2Array()
			_offscreen_arrow_tip_pos = Vector2.ZERO
			_offscreen_hovered = false
			_offscreen_pressed = false
			_offscreen_press_t = 0.0
		return
	var hp: Vector2 = proj["pos"] as Vector2
	if not _offscreen_active:
		if (
			hp.x < -OFFSCREEN_ENTER_MARGIN_PX
			or hp.x > size.x + OFFSCREEN_ENTER_MARGIN_PX
			or hp.y < -OFFSCREEN_ENTER_MARGIN_PX
			or hp.y > size.y + OFFSCREEN_ENTER_MARGIN_PX
		):
			_offscreen_active = true
	else:
		if (
			hp.x > OFFSCREEN_EXIT_MARGIN_PX
			and hp.x < size.x - OFFSCREEN_EXIT_MARGIN_PX
			and hp.y > OFFSCREEN_EXIT_MARGIN_PX
			and hp.y < size.y - OFFSCREEN_EXIT_MARGIN_PX
		):
			_offscreen_active = false

	if _offscreen_active:
		_offscreen_vis_t = move_toward(_offscreen_vis_t, 1.0, delta / OFFSCREEN_IN_DUR_S)
	else:
		_offscreen_vis_t = move_toward(_offscreen_vis_t, 0.0, delta / OFFSCREEN_OUT_DUR_S)

	var press_target := 1.0 if _offscreen_pressed else 0.0
	_offscreen_press_t = move_toward(_offscreen_press_t, press_target, delta / IsleMotionScript.PRESS_DUR_S)

	if _offscreen_vis_t <= 0.001 and not _offscreen_active:
		_offscreen_vis_t = 0.0
		_offscreen_press_t = 0.0
		_offscreen_hit_rect = Rect2()
		_offscreen_arrow_hit_poly = PackedVector2Array()
		_offscreen_arrow_tip_pos = Vector2.ZERO
		if _offscreen_hovered:
			_offscreen_hovered = false
			DisplayServer.cursor_set_shape(DisplayServer.CURSOR_ARROW)
		_offscreen_pressed = false
		return

	var safe_r := get_offscreen_safe_rect()
	var c0 := safe_r.get_center()
	var dv := hp - c0
	if dv.length_squared() < 1.0:
		dv = Vector2(1.0, 0.0)
	var hw := maxf(8.0, safe_r.size.x * 0.5)
	var hh := maxf(8.0, safe_r.size.y * 0.5)
	var tx := (hw / absf(dv.x)) if absf(dv.x) > 0.001 else 1e9
	var ty := (hh / absf(dv.y)) if absf(dv.y) > 0.001 else 1e9
	var edge_pt := c0 + dv * minf(tx, ty)
	var placed := _avoid_offscreen_obstacles(edge_pt, safe_r, hp)
	_offscreen_pos = Vector2(roundf(placed.x), roundf(placed.y))
	var to_hero := hp - _offscreen_pos
	if to_hero.length_squared() > 0.25:
		_offscreen_angle = to_hero.angle()
	var arr_g := _compute_offscreen_arrow_geom(_offscreen_angle, 0.0, 2.0)
	_offscreen_arrow_hit_poly = arr_g["hit_poly"] as PackedVector2Array
	_offscreen_arrow_tip_pos = _offscreen_pos + (arr_g["tip_out"] as Vector2)
	var bounds := Rect2(_offscreen_pos.x - 17.0, _offscreen_pos.y - 17.0, 34.0, 34.0)
	for v in _offscreen_arrow_hit_poly:
		bounds = bounds.expand(_offscreen_pos + v)
	_offscreen_hit_rect = Rect2(floorf(bounds.position.x), floorf(bounds.position.y), ceilf(bounds.end.x) - floorf(bounds.position.x), ceilf(bounds.end.y) - floorf(bounds.position.y))


func _process(delta: float) -> void:
	if not visible:
		if _offscreen_vis_t > 0.0 or _offscreen_active or _offscreen_hovered or _offscreen_pressed:
			_update_offscreen_indicator(delta)
		return
	if size != _last_layout_size or book_btn.visible != (book_enabled and _settings_btn.visible):
		_layout_controls()
	if _autosave_ttl > 0.0:
		_autosave_ttl = maxf(0.0, _autosave_ttl - delta)
		_autosave_vis_t = move_toward(_autosave_vis_t, 1.0, delta / 0.14)
	else:
		_autosave_vis_t = move_toward(_autosave_vis_t, 0.0, delta / 0.14)
		if _autosave_vis_t <= 0.01:
			_last_autosave_rect = Rect2()
	var is_headless := DisplayServer.get_name() == "headless"
	if _toast_ttl > 0.0:
		_toast_ttl = maxf(0.0, _toast_ttl - delta)
		if is_headless:
			if _toast_ttl <= 0.0:
				_toast_vis_t = 0.0
				_toast_draw_w = 0.0
				_toast_morph_from_w = 0.0
				_toast_morph_t = 1.0
				_toast_text = ""
				_toast_tokens.clear()
				_last_toast_rect = Rect2()
				_banners_dirty = true
			else:
				_toast_vis_t = 1.0 if not _toast_text.is_empty() else 0.0
				_toast_morph_t = 1.0
		else:
			_toast_vis_t = move_toward(_toast_vis_t, 1.0, delta / 0.17)
			if _toast_morph_t < 1.0:
				_toast_morph_t = 1.0 if IsleMotionScript.is_reduced_motion() else minf(1.0, _toast_morph_t + delta / 0.12)
	else:
		_toast_vis_t = 0.0 if is_headless else move_toward(_toast_vis_t, 0.0, delta / 0.12)
		if not is_headless and _toast_morph_t < 1.0 and _toast_vis_t > 0.01:
			_toast_morph_t = 1.0 if IsleMotionScript.is_reduced_motion() else minf(1.0, _toast_morph_t + delta / 0.12)
		if _toast_vis_t <= 0.01:
			var cleared_toast := (_toast_vis_t > 0.0) or (not _toast_text.is_empty()) or _last_toast_rect.has_area()
			_toast_vis_t = 0.0
			_toast_draw_w = 0.0
			_toast_morph_from_w = 0.0
			_toast_morph_t = 1.0
			_toast_text = ""
			_toast_tokens.clear()
			_last_toast_rect = Rect2()
			if cleared_toast:
				_banners_dirty = true
	if _catch_card_ttl > 0.0:
		_catch_card_ttl = maxf(0.0, _catch_card_ttl - delta)
		if is_headless:
			if _catch_card_ttl <= 0.0:
				_catch_vis_t = 0.0
				_catch_celebrate_t = 1.0
				_catch_card.clear()
				_last_catch_card_rect = Rect2()
				_banners_dirty = true
			else:
				_catch_vis_t = 1.0 if not _catch_card.is_empty() else 0.0
				_catch_celebrate_t = 1.0
		else:
			_catch_vis_t = move_toward(_catch_vis_t, 1.0, delta / 0.19)
			if _catch_celebrate_t < 1.0:
				_catch_celebrate_t = 1.0 if IsleMotionScript.is_reduced_motion() else minf(1.0, _catch_celebrate_t + delta / 0.50)
	else:
		_catch_vis_t = 0.0 if is_headless else move_toward(_catch_vis_t, 0.0, delta / 0.13)
		if not is_headless and _catch_celebrate_t < 1.0 and _catch_vis_t > 0.02:
			_catch_celebrate_t = 1.0 if IsleMotionScript.is_reduced_motion() else minf(1.0, _catch_celebrate_t + delta / 0.50)
		if _catch_vis_t <= 0.01:
			var cleared_catch := (_catch_vis_t > 0.0) or (not _catch_card.is_empty()) or _last_catch_card_rect.has_area()
			_catch_vis_t = 0.0
			_catch_celebrate_t = 1.0
			_catch_card.clear()
			_last_catch_card_rect = Rect2()
			if cleared_catch:
				_banners_dirty = true
	var vp_hud := get_viewport()
	var mp := vp_hud.get_mouse_position() if vp_hud != null else _last_mouse_pos
	if (not _mouse_outside_window and mp.distance_to(_last_mouse_pos) > 8.0) or modal_blocking or dialogue_open or player_moving:
		_idle_sec = 0.0
		_last_mouse_pos = mp
	else:
		_idle_sec += delta
	var quiet_threshold := 1.2 if _mouse_outside_window else 5.0
	var target_a := 1.0
	if _is_tiny_window and _is_compact and _idle_sec >= quiet_threshold and not modal_blocking and not dialogue_open:
		target_a = 0.0
	_chrome_vis_t = move_toward(_chrome_vis_t, target_a, delta / (0.20 if target_a > _chrome_vis_t else 0.26))
	_chrome_alpha = IsleMotionScript.ease_out_ui(_chrome_vis_t)
	_phone_btn.led_active = false
	if (modal_blocking or dialogue_open or _chrome_alpha <= 0.15) and _hovered_icon_btn != null:
		_set_hovered_icon_btn(null)
	var cur_f_act := (nook_miles != null and nook_miles.focus_active)
	var cur_f_rem := nook_miles.get_focus_remaining_sec() if cur_f_act else 0
	if cur_f_act != _cached_focus_active or cur_f_rem != _cached_focus_rem_sec:
		_cached_focus_active = cur_f_act
		_cached_focus_rem_sec = cur_f_rem
	if not is_equal_approx(_chrome_alpha, _last_applied_chrome_alpha):
		_last_applied_chrome_alpha = _chrome_alpha
		for tb_a in _get_top_left_buttons():
			if tb_a != null:
				tb_a.modulate.a = _chrome_alpha
		_pockets_btn.modulate.a = _chrome_alpha
		_tools_btn.modulate.a = _chrome_alpha
		for nb in _nearby_btns:
			if nb != null:
				nb.modulate.a = _chrome_alpha
		queue_redraw()
	var want_nearby_vis := (not _nearby_entries.is_empty()) and (not modal_blocking) and (not dialogue_open)
	var cur_mm_drawn := _should_draw_minimap() and _minimap_rect.has_area()
	var nearby_vis_changed := (_ctx_btn.visible != want_nearby_vis) or (cur_mm_drawn != _last_minimap_drawn)
	var next_phone_vis := (onboarding == null or onboarding.phone_unlocked) and (not modal_blocking) and (not dialogue_open)
	var next_recenter_vis := (not in_interior) and (onboarding == null or onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN) and (not modal_blocking) and (not dialogue_open)
	var next_settings_vis := (onboarding == null or onboarding.phone_unlocked) and (not modal_blocking) and (not dialogue_open)
	var next_saves_vis := false
	var next_book_vis := book_enabled and next_settings_vis
	var show_in := in_interior and not modal_blocking and not dialogue_open
	var next_decor_vis := show_in and interior_editable
	var next_storage_vis := show_in and interior_editable and home_stage >= 1
	var next_light_vis := show_in and interior_editable
	var light_state_changed := (room_light_on != _last_room_light_on)
	var tl_changed := (
		_phone_btn.visible != next_phone_vis
		or _recenter_btn.visible != next_recenter_vis
		or (_overhead_btn != null and _overhead_btn.visible != next_recenter_vis)
		or (_cutaway_btn != null and _cutaway_btn.visible != next_recenter_vis)
		or _settings_btn.visible != next_settings_vis
		or _saves_btn.visible != next_saves_vis
		or book_btn.visible != next_book_vis
		or (_focus_btn != null and _focus_btn.visible)
		or _decor_btn.visible != next_decor_vis
		or _storage_btn.visible != next_storage_vis
		or (_room_light_btn != null and _room_light_btn.visible != next_light_vis)
		or _exit_in_btn.visible != show_in
		or light_state_changed
	)
	_last_room_light_on = room_light_on
	_phone_btn.visible = next_phone_vis
	_recenter_btn.visible = next_recenter_vis
	if _overhead_btn != null:
		_overhead_btn.visible = next_recenter_vis
	if _cutaway_btn != null:
		_cutaway_btn.visible = next_recenter_vis
	_settings_btn.visible = next_settings_vis
	_saves_btn.visible = next_saves_vis
	book_btn.visible = next_book_vis
	if _focus_btn != null:
		_focus_btn.visible = false
	_pockets_btn.visible = not modal_blocking and not dialogue_open
	_pockets_btn.led_active = (onboarding != null and onboarding.tent_pending) or (villagers != null and bool(villagers.get("manager_only")) and bool(villagers.get("cabin_pending")))
	_tools_btn.visible = not modal_blocking and not dialogue_open
	_decor_btn.visible = next_decor_vis
	_storage_btn.visible = next_storage_vis
	if _room_light_btn != null:
		_room_light_btn.visible = next_light_vis
	_exit_in_btn.visible = show_in
	if tl_changed or nearby_vis_changed:
		_layout_controls()
	if camera_rig_ref != null and is_instance_valid(camera_rig_ref):
		var rig_follow := bool(camera_rig_ref.get("follow_actor"))
		if rig_follow != camera_following or not _recenter_style_synced:
			set_camera_following(rig_follow)
		var rig_overhead := bool(camera_rig_ref.get("overhead_view_active"))
		if rig_overhead != overhead_view_active or not _overhead_style_synced:
			set_overhead_view_active(rig_overhead)
	else:
		if not _recenter_style_synced:
			_sync_recenter_btn_state()
		if not _overhead_style_synced:
			_sync_overhead_btn_state()
	_update_offscreen_indicator(delta)

	# Include clock minute, season/band, room light, autosave LED, derby, fishing charge & posture in dirty sig!
	# (480ms minimap ping_bit is isolated onto _minimap_ping_layer so stationary IsleHud never repaints its full canvas 2x/sec!)
	var now_ms := Time.get_ticks_msec()
	var clock_sig: int = 0
	if clock != null and not dialogue_open:
		var snap_c := _get_hud_clock_snapshot()
		var dt_c: Dictionary = snap_c.get("datetime", {}) as Dictionary
		var s_id_c: String = String(snap_c.get("season_id", "summer"))
		var b_c: String = String(snap_c.get("time_band", "day"))
		clock_sig = (int(dt_c.get("month", 1)) * 44640 + int(dt_c.get("day", 1)) * 1440 + int(dt_c.get("hour", 0)) * 60 + int(dt_c.get("minute", 0))) ^ (s_id_c.hash() * 3) ^ (b_c.hash() * 5)
	var mm_ping_vis: bool = (not modal_blocking) and cur_mm_drawn and (_chrome_alpha > 0.05)
	var ping_bit: int = ((int(now_ms / 480) & 1) * 131071) if mm_ping_vis else 0
	var mm_ping_sig: int = (
		(1 if mm_ping_vis else 0)
		^ ping_bit
		^ (player_cell.x * 1543)
		^ (player_cell.y * 3079)
		^ (int(roundf(_minimap_rect.position.x)) * 17)
		^ (int(roundf(_minimap_rect.position.y)) * 29)
		^ (int(roundf(_minimap_rect.size.x)) * 43)
		^ (int(roundf(_minimap_rect.size.y)) * 59)
		^ (128 if _is_pixel_desktop() else 0)
	)
	if mm_ping_sig != _last_minimap_ping_sig:
		_last_minimap_ping_sig = mm_ping_sig
		if _minimap_ping_layer != null and is_instance_valid(_minimap_ping_layer):
			_minimap_ping_layer.visible = mm_ping_vis
			_minimap_ping_layer.queue_redraw()
	var autosave_led_bit: int = 0
	if _autosave_vis_t > 0.02 and not dialogue_open:
		var autosave_lit := IsleMotionScript.is_reduced_motion() or _autosave_ttl > 0.4 or ((int(now_ms / 220) % 2) == 0)
		autosave_led_bit = 262143 if autosave_lit else 131071
	var derby_sig: int = 0
	if seasonal_events != null and bool(seasonal_events.get("derby_active")) and not modal_blocking:
		derby_sig = (int(maxf(0.0, float(seasonal_events.get("derby_time_left_s")))) * 37) ^ (int(seasonal_events.get("derby_catches_round")) * 101) ^ 524287
	var fish_sig: int = 0
	if bool(_fish_charge_state.get("active", false)):
		fish_sig = (int(roundf(float(_fish_charge_state.get("ratio", 0.0)) * 100.0)) * 41) ^ (int(roundf(float(_fish_charge_state.get("dist_m", 0.0)) * 10.0)) * 13) ^ (1 if bool(_fish_charge_state.get("valid", false)) else 2)
	var rst_sig: Dictionary = _get_rest_state()
	var rst_h: int = (String(rst_sig.get("mode", "")).hash() * 17) ^ int(rst_sig.get("energy", -1)) ^ (String(_place_banner.get("text", "")).hash() * 7) ^ (1 if bool(_place_banner.get("valid", false)) else 0)
	var stam_cur: int = stamina.current if stamina != null else 0
	var active_whisper_s: String = _resolve_active_whisper_hint()
	var hint_h: int = active_whisper_s.hash()
	var offscreen_vis: bool = _offscreen_vis_t > 0.001
	var offscreen_anim: bool = offscreen_vis and ((_offscreen_vis_t < 0.999) or (_offscreen_press_t > 0.001 and _offscreen_press_t < 0.999))
	var offscreen_h: int = 0
	if offscreen_vis:
		var ang_deg_i: int = int(roundf(rad_to_deg(_offscreen_angle)))
		offscreen_h = (
			(int(roundf(_offscreen_pos.x)) * 257)
			^ (int(roundf(_offscreen_pos.y)) * 521)
			^ (ang_deg_i * 1031)
			^ (int(roundf(_offscreen_vis_t * 100.0)) * 2053)
			^ (int(roundf(_offscreen_press_t * 100.0)) * 4099)
			^ (32 if _offscreen_hovered else 0)
			^ (64 if _offscreen_pressed else 0)
		)
	var anim_active: bool = offscreen_anim or (_autosave_vis_t > 0.001 and _autosave_vis_t < 0.999) or (_toast_vis_t > 0.001 and _toast_vis_t < 0.999) or (_toast_morph_t < 0.999 and _toast_vis_t > 0.02) or (_catch_vis_t > 0.001 and _catch_vis_t < 0.999) or (_catch_celebrate_t < 0.999 and _catch_vis_t > 0.02) or not is_equal_approx(_chrome_vis_t, target_a)
	var sig: int = (
		(stam_cur * 31) ^ hint_h ^ rst_h ^ offscreen_h ^ clock_sig ^ autosave_led_bit ^ derby_sig ^ fish_sig
		^ (int(roundf(_chrome_alpha * 100.0)) * 97)
		^ (int(roundf(_autosave_vis_t * 100.0)) * 193)
		^ (int(roundf(_toast_vis_t * 100.0)) * 389)
		^ (int(roundf(_toast_morph_t * 100.0)) * 1553)
		^ _toast_text.hash()
		^ (int(roundf(_catch_vis_t * 100.0)) * 769)
		^ (int(roundf(_catch_celebrate_t * 100.0)) * 24593)
		^ (player_cell.x * 1543) ^ (player_cell.y * 3079)
		^ (1 if player_moving else 0) ^ (2 if is_raining else 0) ^ (4 if in_interior else 0)
		^ (8 if modal_blocking else 0) ^ (16 if dialogue_open else 0) ^ (32 if room_light_on else 0)
		^ (minimap_mode * 6151) ^ int(size.x) ^ (int(size.y) * 12289)
	)
	if anim_active or _banners_dirty or sig != _last_draw_sig:
		_last_draw_sig = sig
		_compute_top_banners()
		queue_redraw()


func _trigger_offscreen_indicator_click() -> void:
	ValleyPocketUiTheme.play_sfx("confirm", self)
	offscreen_indicator_pressed.emit()


func _input(event: InputEvent) -> void:
	# 1. Always finish consuming an already-captured off-screen or minimap touch gesture (drag/release/cancel)
	#    even if visibility or modal flags change mid-gesture, so IslePlayerController never receives orphaned drags!
	if _offscreen_touch_idx >= 0:
		if event is InputEventScreenDrag:
			var sd_cap := event as InputEventScreenDrag
			if sd_cap.index == _offscreen_touch_idx:
				if sd_cap.position.distance_to(_offscreen_touch_down_pos) > 10.0:
					_offscreen_touch_dragged = true
				_offscreen_pressed = (not _offscreen_touch_dragged) or _hit_test_offscreen_indicator(sd_cap.position)
				queue_redraw()
				var vp_sd := get_viewport()
				if vp_sd != null:
					vp_sd.set_input_as_handled()
				return
		elif event is InputEventScreenTouch:
			var st_cap := event as InputEventScreenTouch
			if st_cap.index == _offscreen_touch_idx and not st_cap.pressed:
				var was_canceled := bool(st_cap.canceled)
				var clean_tap := (
					not was_canceled
					and not modal_blocking
					and not dialogue_open
					and visible
					and _is_offscreen_pill_interactive()
					and (
						_hit_test_offscreen_indicator(st_cap.position)
						or (not _offscreen_touch_dragged and st_cap.position.distance_to(_offscreen_touch_down_pos) <= 12.0)
					)
				)
				_offscreen_touch_idx = -1
				_offscreen_touch_dragged = false
				_offscreen_pressed = false
				if clean_tap:
					_trigger_offscreen_indicator_click()
				queue_redraw()
				var vp_st_up := get_viewport()
				if vp_st_up != null:
					vp_st_up.set_input_as_handled()
				return
		elif event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION:
			var emb_cap := event as InputEventMouseButton
			if emb_cap.pressed:
				_awaiting_emulated_release = true
			else:
				_awaiting_emulated_release = false
			var vp_em_cap := get_viewport()
			if vp_em_cap != null:
				vp_em_cap.set_input_as_handled()
			return
		elif event is InputEventMouseMotion and event.device == InputEvent.DEVICE_ID_EMULATION:
			var vp_emm_cap := get_viewport()
			if vp_emm_cap != null:
				vp_emm_cap.set_input_as_handled()
			return

	if _minimap_touch_idx >= 0:
		if event is InputEventScreenDrag and (event as InputEventScreenDrag).index == _minimap_touch_idx:
			var vp_msd := get_viewport()
			if vp_msd != null:
				vp_msd.set_input_as_handled()
			return
		elif event is InputEventScreenTouch:
			var mst := event as InputEventScreenTouch
			if mst.index == _minimap_touch_idx and not mst.pressed:
				_minimap_touch_idx = -1
				var vp_mst := get_viewport()
				if vp_mst != null:
					vp_mst.set_input_as_handled()
				return
		elif event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION:
			var mmb := event as InputEventMouseButton
			if mmb.pressed:
				_awaiting_emulated_release = true
			else:
				_awaiting_emulated_release = false
			var vp_mmb := get_viewport()
			if vp_mmb != null:
				vp_mmb.set_input_as_handled()
			return
		elif event is InputEventMouseMotion and event.device == InputEvent.DEVICE_ID_EMULATION:
			var vp_mmm := get_viewport()
			if vp_mmm != null:
				vp_mmm.set_input_as_handled()
			return

	# Consume the single paired emulated mouse release matching an already-consumed emulated press (never blocks new taps!)
	if _awaiting_emulated_release and event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION:
		var emb_rel := event as InputEventMouseButton
		if not emb_rel.pressed:
			_awaiting_emulated_release = false
			var vp_er := get_viewport()
			if vp_er != null:
				vp_er.set_input_as_handled()
			return
		else:
			_awaiting_emulated_release = false

	if modal_blocking or dialogue_open or not visible:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and _offscreen_touch_idx < 0 and _is_offscreen_pill_interactive() and _hit_test_offscreen_indicator(st.position):
			_offscreen_touch_idx = st.index
			_offscreen_touch_dragged = false
			_offscreen_touch_down_pos = st.position
			_offscreen_hovered = false
			_offscreen_pressed = true
			_offscreen_press_t = 1.0
			queue_redraw()
			var vp_st := get_viewport()
			if vp_st != null:
				vp_st.set_input_as_handled()
			return
		if st.pressed and _minimap_touch_idx < 0 and (not _is_compact or _is_pixel_desktop()) and _minimap_rect.size.x > 10.0 and _minimap_rect.has_point(st.position) and _should_draw_minimap():
			_minimap_touch_idx = st.index
			map_pressed.emit()
			var vp_mst_d := get_viewport()
			if vp_mst_d != null:
				vp_mst_d.set_input_as_handled()
			return
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		var next_hov_btn: MBtn = null
		for hb in _get_hover_chip_buttons():
			if hb != null and hb.visible and hb.icon_only and Rect2(hb.position, hb.size).has_point(mm.position):
				next_hov_btn = hb
				break
		if next_hov_btn != _hovered_icon_btn:
			_set_hovered_icon_btn(next_hov_btn)
		if _is_offscreen_pill_interactive():
			var next_hov := _hit_test_offscreen_indicator(mm.position)
			if next_hov != _offscreen_hovered:
				_offscreen_hovered = next_hov
				DisplayServer.cursor_set_shape(DisplayServer.CURSOR_POINTING_HAND if next_hov else DisplayServer.CURSOR_ARROW)
				queue_redraw()
		elif _offscreen_hovered:
			_offscreen_hovered = false
			DisplayServer.cursor_set_shape(DisplayServer.CURSOR_ARROW)
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			if mb.pressed and _is_offscreen_pill_interactive() and _hit_test_offscreen_indicator(mb.position):
				_awaiting_emulated_release = true
				var vp_emb := get_viewport()
				if vp_emb != null:
					vp_emb.set_input_as_handled()
				return
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and _is_offscreen_pill_interactive() and _hit_test_offscreen_indicator(mb.position):
				_offscreen_pressed = true
				_offscreen_press_t = 1.0
				_trigger_offscreen_indicator_click()
				queue_redraw()
				var vp_off := get_viewport()
				if vp_off != null:
					vp_off.set_input_as_handled()
				return
			elif not mb.pressed and _offscreen_pressed and _offscreen_touch_idx < 0:
				_offscreen_pressed = false
				queue_redraw()
				var vp_off_up := get_viewport()
				if vp_off_up != null:
					vp_off_up.set_input_as_handled()
				return
	if _is_compact and not _is_pixel_desktop():
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb2 := event as InputEventMouseButton
		if mb2.button_index == MOUSE_BUTTON_LEFT and _minimap_rect.size.x > 10.0 and _minimap_rect.has_point(mb2.position):
			if _should_draw_minimap():
				if mb2.device == InputEvent.DEVICE_ID_EMULATION:
					_awaiting_emulated_release = true
				map_pressed.emit()
				var vp_in := get_viewport()
				if vp_in != null:
					vp_in.set_input_as_handled()


static func _minimap_frame_height_for_width(frame_w: float, inset_m: float) -> float:
	var pad := (inset_m + 2.0) * 2.0
	var inner_w := maxf(16.0, frame_w - pad)
	var inner_h := roundf(inner_w * float(IsleTileMapScript.HEIGHT) / float(IsleTileMapScript.WIDTH))
	return inner_h + pad


static func _minimap_inner_rect(mm_rect: Rect2, inset_m: float) -> Rect2:
	var screen_r := Rect2(mm_rect.position + Vector2(inset_m, inset_m), mm_rect.size - Vector2(inset_m * 2.0, inset_m * 2.0))
	var avail := Rect2(
		screen_r.position + Vector2(2.0, 2.0),
		Vector2(maxf(1.0, screen_r.size.x - 4.0), maxf(1.0, screen_r.size.y - 4.0))
	)
	var map_w := float(IsleTileMapScript.WIDTH)
	var map_h := float(IsleTileMapScript.HEIGHT)
	var sc := minf(avail.size.x / map_w, avail.size.y / map_h)
	var draw_w := roundf(map_w * sc)
	var draw_h := roundf(map_h * sc)
	return Rect2(
		roundf(avail.position.x + (avail.size.x - draw_w) * 0.5),
		roundf(avail.position.y + (avail.size.y - draw_h) * 0.5),
		draw_w,
		draw_h
	)


func _should_draw_minimap() -> bool:
	if in_interior or (_is_compact and not _is_pixel_desktop()) or modal_blocking or dialogue_open or _minimap_tex == null:
		return false
	if minimap_mode == 2:
		return false
	if minimap_mode == 1 and not player_moving:
		return false
	return true


func _draw() -> void:
	if modal_blocking:
		return
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return
	var vs := size
	var m := 8.0 if _is_compact else 16.0

	# 1. Conditional Fruit Stamina Millennium Meter Module (STRICTLY hidden when stamina == 0, NEVER overlaps quick buttons!)
	if not dialogue_open and stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
		var r := _compute_stamina_rect()
		var sh := r.size.y
		M.draw_chassis(self, r, false, M.COL_PANEL)
		var ic := M.get_duotone_icon("apple", 12, false)
		if ic != null:
			draw_texture(ic, Vector2(roundf(r.position.x + 8.0), roundf(r.position.y + (sh - 12.0) * 0.5)))
		var stxt := "%d/10" % stamina.current
		var ty := M.text_baseline_y(r.position.y, sh, 12)
		M.draw_text(self, f, Vector2(roundf(r.position.x + (23.0 if _is_pixel_desktop() else 24.0)), ty), stxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		if _is_pixel_desktop():
			M.draw_segmented_meter(self, Rect2(roundf(r.position.x + 60.0), roundf(r.position.y + 7.0), 52.0, 10.0), float(stamina.current) / 10.0, 10, M.COL_METER)
		elif not _is_compact:
			M.draw_segmented_meter(self, Rect2(roundf(r.position.x + 68.0), roundf(r.position.y + 13.0), 78.0, 14.0), float(stamina.current) / 10.0, 10, M.COL_METER)

	# 2. Gentle onboarding or Partner Guided Stroll whisper inside Millennium LCD bezel
	var whisper_s: String = _resolve_active_whisper_hint()
	if whisper_s.is_empty():
		_last_whisper_rect = Rect2()
	else:
		if not _last_whisper_rect.has_area():
			_compute_top_banners(false)
		if _last_whisper_rect.has_area():
			var hr: Rect2 = _last_whisper_rect
			var w_tokens: Array[Dictionary] = M.tokenize_rich_text(whisper_s)
			M.draw_chassis(self, hr, false, M.COL_PANEL)
			M.draw_led(self, Vector2(hr.position.x + 8.0, roundf(hr.position.y + (hr.size.y - 6.0) * 0.5)), true)
			var lcd_h := Rect2(hr.position.x + 20.0, hr.position.y + 4.0, hr.size.x - 26.0, hr.size.y - 8.0)
			M.draw_lcd_screen(self, lcd_h, false, false)
			var hy: float = M.text_baseline_y(lcd_h.position.y, lcd_h.size.y, 12)
			M.draw_rich_text_line(self, f, Vector2(roundf(lcd_h.position.x + 7.0), hy), w_tokens, 12, M.COL_SCREEN_INK)

	# 3. Bottom-left Warm Light Millennium Clock / Date / Weather Console (cozy daylight/snow harmony!)
	if not dialogue_open and clock != null:
		var snap_d := _get_hud_clock_snapshot()
		var dt: Dictionary = snap_d.get("datetime", {}) as Dictionary
		var hm: String = String(snap_d.get("hm", "10:00"))
		var mon := int(dt.get("month", 6))
		var day_n := int(dt.get("day", 1))
		var wd := db.get_weekday_zh(int(dt.get("weekday", 0))) if db != null else ""
		var band: String = String(snap_d.get("time_band", "day"))
		var is_winter := String(snap_d.get("season_id", "summer")) == "winter"
		var w_icon := "rain" if (is_raining and not is_winter) else ("snow" if is_winter else ("moon" if band == "night" else "sun"))
		if _is_pixel_desktop():
			var cr := Rect2(m, roundf(vs.y - m - 40.0), 128.0, 40.0)
			M.draw_chassis(self, cr, false, M.COL_PANEL)
			var sc := Rect2(cr.position.x + 4.0, cr.position.y + 4.0, cr.size.x - 8.0, cr.size.y - 8.0)
			M.draw_lcd_screen(self, sc, false, false)
			M.draw_text(self, f, Vector2(roundf(sc.position.x + 7.0), roundf(sc.position.y + 13.0)), hm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
			var w_bg := Color("#EBF4FA") if is_winter else (Color("#EBF0F8") if band == "night" else Color("#FDF5DF"))
			var w_bd := Color("#B8D2E2") if is_winter else (Color("#B4C2DC") if band == "night" else Color("#E2CA88"))
			var wr := Rect2(roundf(sc.end.x - 21.0), roundf(sc.position.y + 3.0), 18.0, 16.0)
			M._draw_round_box(self, wr, w_bg, w_bd, 1, 5)
			var ic := M.get_duotone_icon(w_icon, 12, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(wr.position.x + 3.0), roundf(wr.position.y + 2.0)))
			M.draw_hairline(self, sc.position.x + 6.0, sc.position.y + 16.0, sc.size.x - 32.0, false, Color("#E5DEC9"))
			var date_s := "%d/%d %s" % [mon, day_n, wd]
			M.draw_text(self, f, Vector2(roundf(sc.position.x + 7.0), roundf(sc.position.y + 27.0)), date_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
			M.draw_led(self, Vector2(roundf(sc.end.x - 10.0), roundf(sc.end.y - 9.0)), true)
		elif _is_compact:
			var clk_a := maxf(0.66, _chrome_alpha)
			var label := "%s · %d/%d %s" % [hm, mon, day_n, wd.substr(1) if wd.length() > 1 else wd]
			var cw := roundf(maxf(140.0, M.measure_text_px(label, 12) + 38.0))
			var cr := Rect2(m, roundf(vs.y - m - 30.0), cw, 30.0)
			if clk_a >= 0.85:
				M.draw_chassis(self, cr, false, M.COL_PANEL)
			var sc := Rect2(cr.position.x + 4.0, cr.position.y + 4.0, cr.size.x - 8.0, cr.size.y - 8.0)
			M.draw_lcd_screen(self, sc, false, false)
			var ic := M.get_duotone_icon(w_icon, 12, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(sc.position.x + 6.0), roundf(sc.position.y + 5.0)), Color(1, 1, 1, clk_a))
			var ty := M.text_baseline_y(sc.position.y, sc.size.y, 12)
			M.draw_text(self, f, Vector2(roundf(sc.position.x + 24.0), ty), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(M.COL_INK_DEEP.r, M.COL_INK_DEEP.g, M.COL_INK_DEEP.b, clk_a))
		else:
			var cr := Rect2(m, roundf(vs.y - m - 66.0), 214.0, 66.0)
			M.draw_chassis(self, cr, false, M.COL_PANEL)
			var sc := Rect2(cr.position.x + 6.0, cr.position.y + 6.0, cr.size.x - 12.0, cr.size.y - 12.0)
			M.draw_lcd_screen(self, sc, false, true)
			M.draw_text(self, f, Vector2(roundf(sc.position.x + 12.0), roundf(sc.position.y + 26.0)), hm, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, M.COL_INK_DEEP)
			var ic := M.get_duotone_icon(w_icon, 12, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(sc.end.x - 22.0), roundf(sc.position.y + 10.0)))
			var date_s := "%d月%d日 %s" % [mon, day_n, wd]
			M.draw_text(self, f, Vector2(roundf(sc.position.x + 12.0), roundf(sc.position.y + 44.0)), date_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
			M.draw_led(self, Vector2(roundf(sc.end.x - 18.0), roundf(sc.end.y - 16.0)), true)

	# 4. Bottom-right Live Clickable Pixel Minimap in Millennium Hardware Bezel (desktop!)
	var show_mm_now := _should_draw_minimap() and _chrome_alpha > 0.05 and _minimap_rect.has_area()
	if show_mm_now:
		M.draw_chassis(self, _minimap_rect, false, M.COL_PANEL)
		var inset_m := 4.0 if _is_pixel_desktop() else 6.0
		var screen_r := Rect2(_minimap_rect.position + Vector2(inset_m, inset_m), _minimap_rect.size - Vector2(inset_m * 2.0, inset_m * 2.0))
		M._draw_round_box(self, screen_r, Color("#607E8E"), Color("#686054"), 1, 5)
		var inner := _minimap_inner_rect(_minimap_rect, inset_m)
		draw_texture_rect(_minimap_tex, inner, false)
	if _minimap_ping_layer != null and is_instance_valid(_minimap_ping_layer):
		_minimap_ping_layer.visible = show_mm_now
		_minimap_ping_layer.queue_redraw()

	# 5. M8 Compact Top-Center Dark Oscilloscope Derby Timer Pill (ONLY while Fishing Tourney / Bug-Off derby runs!)
	if _banners_dirty:
		_compute_top_banners()
	if _derby_pill_rect.size.y > 0.0:
		var d_kind := String(seasonal_events.get("derby_kind"))
		var d_tl := maxf(0.0, float(seasonal_events.get("derby_time_left_s")))
		var d_cat := int(seasonal_events.get("derby_catches_round"))
		var dp_h := _derby_pill_rect.size.y
		M.draw_lcd_screen(self, _derby_pill_rect, true, false)
		var d_ic := M.get_duotone_icon("fish" if d_kind == "fish" else "butterfly", 12, false)
		if d_ic != null:
			draw_texture(d_ic, Vector2(_derby_pill_rect.position.x + 7.0, roundf(_derby_pill_rect.position.y + (dp_h - 12.0) * 0.5)))
		var mm_d := int(d_tl) / 60
		var ss_d := int(d_tl) % 60
		var bonus_s := " +2" if d_cat >= 3 else ""
		var d_txt := "%02d:%02d · %d%s" % [mm_d, ss_d, d_cat, bonus_s]
		var d_col := Color("#F08A5D") if d_tl <= 20.0 else Color("#8FD6A0")
		M.draw_text(self, f, Vector2(_derby_pill_rect.position.x + 24.0, M.text_baseline_y(_derby_pill_rect.position.y, dp_h, 12)), d_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, d_col)

	# 5b. Live Resting / Sleeping Status Pill with direct 1-click [唤醒] keycap
	if _sleep_pill_rect.size.y > 0.0:
		var rst_d := _get_rest_state()
		var is_slp := String(rst_d.get("mode", "rest")) == "sleep"
		var ene_d := int(rst_d.get("energy", 100))
		var sl_bg := Color("#ECF0F8") if is_slp else Color("#FAF3DF")
		var sl_bd := Color("#9FB1D4") if is_slp else Color("#DFB553")
		var sl_fg := Color("#42567A") if is_slp else Color("#7A591E")
		var sl_led := Color("#7C9CD6") if is_slp else Color("#E6B84C")
		var sl_hi := Color("#E6F0FF") if is_slp else Color("#FFF7CC")
		M.draw_chassis(self, _sleep_pill_rect, true, M.COL_PANEL)
		var sl_in := Rect2(_sleep_pill_rect.position.x + 4.0, _sleep_pill_rect.position.y + 4.0, maxf(24.0, (_wake_btn.position.x - _sleep_pill_rect.position.x) - 8.0), _sleep_pill_rect.size.y - 8.0)
		M._draw_round_box(self, sl_in, sl_bg, sl_bd, 1, 7)
		M.draw_colored_led(self, Vector2(sl_in.position.x + 7.0, roundf(sl_in.position.y + (sl_in.size.y - 6.0) * 0.5)), true, sl_led, sl_hi)
		var sl_txt := ("睡梦中 · 精力 %d/100" if is_slp else "休息中 · 精力 %d/100") % ene_d
		M.draw_text(self, f, Vector2(sl_in.position.x + 17.0, M.text_baseline_y(sl_in.position.y, sl_in.size.y, 12)), M.fit_text_px(sl_txt, sl_in.size.x - 22.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, sl_fg)

	# 5c. Live Direct-Mouse Building Placement Banner
	if _place_banner_rect.size.y > 0.0 and not _place_banner.is_empty():
		var pb_ok := bool(_place_banner.get("valid", false))
		var pb_bg := Color("#EDF6EE") if pb_ok else Color("#FBECE9")
		var pb_bd := Color("#88C499") if pb_ok else Color("#DF9E92")
		var pb_fg := Color("#26754B") if pb_ok else M.COL_DANGER
		var pb_led := Color("#4FD07A") if pb_ok else Color("#E26A5B")
		var pb_hi := Color("#D8FFE4") if pb_ok else Color("#FFD7D2")
		M.draw_chassis(self, _place_banner_rect, true, M.COL_PANEL)
		var pb_in := Rect2(_place_banner_rect.position.x + 4.0, _place_banner_rect.position.y + 4.0, maxf(24.0, (_place_cancel_btn.position.x - _place_banner_rect.position.x) - 8.0), _place_banner_rect.size.y - 8.0)
		M._draw_round_box(self, pb_in, pb_bg, pb_bd, 1, 7)
		M.draw_colored_led(self, Vector2(pb_in.position.x + 7.0, roundf(pb_in.position.y + (pb_in.size.y - 6.0) * 0.5)), true, pb_led, pb_hi)
		M.draw_rich_text_line(self, f, Vector2(pb_in.position.x + 18.0, M.text_baseline_y(pb_in.position.y, pb_in.size.y, 12)), _place_banner_tokens, 12, pb_fg)

	# 5d. Live Hold-to-Charge Fishing Rod Gauge Pill
	var fc_rect := _compute_fish_charge_rect()
	_last_fish_charge_rect = fc_rect
	if fc_rect.has_area():
		var fc_ok := bool(_fish_charge_state.get("valid", false))
		var fc_r := clampf(float(_fish_charge_state.get("ratio", 0.0)), 0.0, 1.0)
		var fc_d := float(_fish_charge_state.get("dist_m", 2.0))
		M.draw_chassis(self, fc_rect, true, M.COL_PANEL)
		var fc_in := Rect2(fc_rect.position.x + 4.0, fc_rect.position.y + 4.0, fc_rect.size.x - 8.0, fc_rect.size.y - 8.0)
		var fc_bg := Color("#EDF6EE") if fc_ok else Color("#FBECE9")
		var fc_bd := Color("#88C499") if fc_ok else Color("#DF9E92")
		var fc_fg := Color("#246E44") if fc_ok else M.COL_DANGER
		M._draw_round_box(self, fc_in, fc_bg, fc_bd, 1, 7)
		M.draw_colored_led(self, Vector2(fc_in.position.x + 7.0, roundf(fc_in.position.y + (fc_in.size.y - 6.0) * 0.5)), true, Color("#4FD07A") if fc_ok else Color("#E26A5B"), Color("#D8FFE4") if fc_ok else Color("#FFD7D2"))
		var fc_lbl := "松开抛竿" if fc_ok else "瞄准水面"
		M.draw_text(self, f, Vector2(fc_in.position.x + 17.0, M.text_baseline_y(fc_in.position.y, fc_in.size.y, 12)), fc_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, fc_fg)
		var dist_s := "%.1fm" % fc_d
		var dist_w := M.measure_text_px(dist_s, 12) + 8.0
		M.draw_text(self, f, Vector2(fc_in.end.x - dist_w - 4.0, M.text_baseline_y(fc_in.position.y, fc_in.size.y, 12)), dist_s, HORIZONTAL_ALIGNMENT_RIGHT, dist_w, 12, fc_fg)
		# Crisp segmented pixel power bar
		var bar_x := fc_in.position.x + 72.0
		var bar_w := maxf(48.0, fc_in.end.x - dist_w - 10.0 - bar_x)
		var bar_h := 10.0
		var bar_y := roundf(fc_in.position.y + (fc_in.size.y - bar_h) * 0.5)
		M._draw_round_box(self, Rect2(bar_x, bar_y, bar_w, bar_h), Color("#E3DDD0"), Color("#B9B09A"), 1, 4)
		var fill_w := maxf(4.0, roundf((bar_w - 4.0) * fc_r))
		var fill_col := (Color("#59C97E").lerp(Color("#E6A93B"), fc_r)) if fc_ok else Color("#E27D6D")
		M._draw_round_box(self, Rect2(bar_x + 2.0, bar_y + 2.0, fill_w, bar_h - 4.0), fill_col, Color(0, 0, 0, 0), 0, 2)

	# 6. Top-center ACNH Catch Showcase Card & Millennium LCD Toast Notification render via _catch_proxy / _toast_proxy for group opacity fade.

	# 7. Quiet Top-Right Millennium Auto-Save Whisper Pill ($animate 140ms retargetable ease-out, zero input blocking!)
	_last_autosave_rect = Rect2()
	if _autosave_vis_t > 0.02 and not dialogue_open:
		var a_ease := IsleMotionScript.ease_out_ui(_autosave_vis_t)
		var a_slide := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - a_ease) * -3.0)
		var aw := roundf(M.measure_text_px(_autosave_label, 12) + 34.0)
		var ah := 22.0 if (_is_pixel_desktop() or _is_compact) else 26.0
		var ax := roundf(vs.x - m - aw)
		if _resident_rail != null and is_instance_valid(_resident_rail) and _resident_rail.is_rail_visible():
			var rr_as := _resident_rail.get_rail_rect()
			if Rect2(ax, roundf(m + a_slide), aw, ah).intersects(rr_as.grow(M.SP_4)):
				ax = roundf(maxf(m, rr_as.position.x - M.SP_8 - aw))
		var ar := Rect2(ax, roundf(m + a_slide), aw, ah)
		_last_autosave_rect = ar
		var bg_c := Color(0.96, 0.94, 0.88, 0.94 * a_ease)
		var bd_c := Color(0.42, 0.39, 0.34, 0.88 * a_ease)
		M._draw_round_box(self, ar, bg_c, bd_c, 1, 7)
		var led_on := IsleMotionScript.is_reduced_motion() or (int(Time.get_ticks_msec() / 220) % 2) == 0 or _autosave_ttl > 0.4
		var led_c := Color(M.COL_LED.r, M.COL_LED.g, M.COL_LED.b, a_ease)
		M._draw_round_box(self, Rect2(roundf(ar.position.x + 6.0), roundf(ar.position.y + (ah - 6.0) * 0.5), 6.0, 6.0), led_c if led_on else Color(0.55, 0.72, 0.60, a_ease), bd_c, 1, 2)
		var ic_s := M.get_duotone_icon("save_card", 12, false)
		if ic_s != null:
			draw_texture(ic_s, Vector2(roundf(ar.position.x + 15.0), roundf(ar.position.y + (ah - 12.0) * 0.5)), Color(1.0, 1.0, 1.0, a_ease))
		var aty := M.text_baseline_y(ar.position.y, ah, 12)
		var ink_c := Color(M.COL_INK_DEEP.r, M.COL_INK_DEEP.g, M.COL_INK_DEEP.b, a_ease)
		M.draw_text(self, f, Vector2(roundf(ar.position.x + 30.0), aty), _autosave_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink_c)

	# 8. Restrained Off-Screen Hero Direction Indicator Pill ($animate 140ms ease-out / 100ms exit, zero text clutter!)
	if _offscreen_vis_t > 0.001 and _can_show_offscreen_indicator():
		_draw_offscreen_hero_indicator()


func _draw_minimap_ping_layer() -> void:
	if _minimap_ping_layer == null or not is_instance_valid(_minimap_ping_layer):
		return
	if modal_blocking or not _should_draw_minimap() or _chrome_alpha <= 0.05 or not _minimap_rect.has_area():
		return
	var inset_m := 4.0 if _is_pixel_desktop() else 6.0
	var inner := _minimap_inner_rect(_minimap_rect, inset_m)
	var px := roundf(inner.position.x + (float(player_cell.x) / float(IsleTileMapScript.WIDTH)) * inner.size.x)
	var py := roundf(inner.position.y + (float(player_cell.y) / float(IsleTileMapScript.HEIGHT)) * inner.size.y)
	var ping := (int(Time.get_ticks_msec() / 480) % 2) == 0
	if ping:
		_minimap_ping_layer.draw_rect(Rect2(px - 3.0, py - 3.0, 6.0, 6.0), Color("#FFFDF4", 0.85), true)
	_minimap_ping_layer.draw_rect(Rect2(px - 2.0, py - 2.0, 4.0, 4.0), M.COL_LINE, true)
	_minimap_ping_layer.draw_rect(Rect2(px - 1.0, py - 1.0, 2.0, 2.0), M.COL_HOT, true)


func _draw_catch_proxy() -> void:
	if _catch_proxy == null or not is_instance_valid(_catch_proxy):
		return
	if modal_blocking or _catch_vis_t <= 0.02 or _catch_card.is_empty():
		return
	if _banners_dirty:
		_compute_top_banners(false)
	var cr_c := _last_catch_card_rect
	if cr_c.size.y <= 0.0:
		return
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return
	var ci := _catch_proxy
	var full_pk_c := bool(_catch_card.get("full_pocket", false))
	M.draw_chassis(ci, cr_c, true, M.COL_PANEL)
	var lcd_c := Rect2(cr_c.position.x + 6.0, cr_c.position.y + 6.0, cr_c.size.x - 12.0, cr_c.size.y - 12.0)
	M.draw_lcd_screen(ci, lcd_c, false, true)
	var tsz_c := (34.0 if _is_compact else 40.0) if not full_pk_c else (42.0 if _is_compact else 50.0)
	var tx_c := lcd_c.position.x + 6.0
	var ty_c := roundf(lcd_c.position.y + (lcd_c.size.y - tsz_c) * 0.5)
	var is_new_c := bool(_catch_card.get("is_new", false))
	M._draw_round_box(ci, Rect2(tx_c, ty_c, tsz_c, tsz_c), Color("#FCF5E2") if is_new_c else Color("#F5F0E2"), M.COL_GOLD if is_new_c else M.COL_RULE, 1, 9)
	var c_iid := String(_catch_card.get("item_id", ""))
	var c_var := String(_catch_card.get("variant", ""))
	var c_th: Texture2D = _thumb_baker_ref.get_thumb(c_iid, c_var) if (_thumb_baker_ref != null and _thumb_baker_ref.has_method("get_thumb")) else null
	if c_th != null:
		M.draw_pixel_thumb(ci, c_th, Rect2(tx_c + 2.0, ty_c + 2.0, tsz_c - 4.0, tsz_c - 4.0))
	var ix_c := tx_c + tsz_c + 10.0
	var avail_c := lcd_c.end.x - ix_c - 8.0
	var title_c := "%s · %.1fcm" % [String(_catch_card.get("name", "")), float(_catch_card.get("cm", 0.0))]
	var v_badge := String(_catch_card.get("variant_badge", ""))
	var badge_txt := ""
	var badge_ic := "sparkle"
	var badge_bg := Color("#FDF4DF")
	var badge_bd := Color("#DFB553")
	var badge_fg := Color("#845E18")
	if not v_badge.is_empty():
		badge_txt = v_badge
	elif is_new_c:
		badge_txt = "新图鉴"
		badge_bg = Color("#FDF3E7")
		badge_bd = Color("#E6B08E")
		badge_fg = M.COL_HOT_SIDE
	elif int(_catch_card.get("streak", 0)) >= 2:
		badge_txt = "连钓 %d" % int(_catch_card.get("streak", 0))
		badge_ic = "fish"
		badge_bg = Color("#EDF6EE")
		badge_bd = Color("#A9D2B2")
		badge_fg = M.COL_ACCENT_TEXT
	var badge_w := roundf(M.measure_text_px(badge_txt, 12) + 46.0) if not badge_txt.is_empty() else 0.0
	if full_pk_c:
		M.draw_text(ci, f, Vector2(ix_c, lcd_c.position.y + (18.0 if _is_compact else 21.0)), M.fit_text_px(title_c, avail_c - (badge_w + 8.0 if badge_w > 0.0 else 4.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		if badge_w > 0.0:
			M.draw_badge_pill(ci, Rect2(lcd_c.end.x - badge_w - 6.0, lcd_c.position.y + 5.0, badge_w, 18.0), badge_ic, badge_txt, badge_bg, badge_bd, badge_fg)
		M.draw_text(ci, f, Vector2(ix_c, lcd_c.end.y - (8.0 if _is_compact else 12.0)), M.fit_text_px("口袋已满，已收录图鉴并放生", avail_c, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	else:
		var title_y := M.text_baseline_y(lcd_c.position.y, lcd_c.size.y, 12)
		M.draw_text(ci, f, Vector2(ix_c, title_y), M.fit_text_px(title_c, avail_c - (badge_w + 8.0 if badge_w > 0.0 else 4.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		if badge_w > 0.0:
			M.draw_badge_pill(ci, Rect2(lcd_c.end.x - badge_w - 6.0, roundf(lcd_c.position.y + (lcd_c.size.y - 20.0) * 0.5), badge_w, 20.0), badge_ic, badge_txt, badge_bg, badge_bd, badge_fg)

	# Subtle single warm-gold LCD sheen for milestone/special catches (0.50s, low alpha, strictly inside lcd_c; 0 idle redraws once settled)
	var show_sheen := is_new_c or int(_catch_card.get("streak", 0)) >= 2 or not v_badge.is_empty()
	if show_sheen and _catch_celebrate_t < 0.999 and not IsleMotionScript.is_reduced_motion():
		var sheen_u := clampf(_catch_celebrate_t, 0.0, 1.0)
		var sheen_a := sin(sheen_u * PI)
		if sheen_a > 0.01:
			var lead_x := lerpf(lcd_c.position.x - 10.0, lcd_c.end.x + 28.0, IsleMotionScript.ease_out_ui(sheen_u))
			var min_x := roundf(lcd_c.position.x + 2.0)
			var max_x := roundf(lcd_c.end.x - 2.0)
			var min_y := roundf(lcd_c.position.y + 2.0)
			var max_y := roundf(lcd_c.end.y - 2.0)
			var col_sheen := Color(1.0, 0.96, 0.80, 0.24 * sheen_a)
			var sy := min_y
			while sy < max_y:
				var sh_row := minf(2.0, max_y - sy)
				var slant := floorf((sy - min_y) * 0.45)
				var s_l := maxf(min_x, roundf(lead_x - slant))
				var s_r := minf(max_x, roundf(lead_x - slant + 10.0))
				if s_r > s_l:
					ci.draw_rect(Rect2(s_l, sy, s_r - s_l, sh_row), col_sheen, true)
				sy += 2.0


func _draw_toast_proxy() -> void:
	if _toast_proxy == null or not is_instance_valid(_toast_proxy):
		return
	if modal_blocking or _toast_vis_t <= 0.02 or _toast_text.is_empty():
		return
	if _banners_dirty:
		_compute_top_banners(false)
	if _last_catch_card_rect.size.y > 0.0:
		return
	var tr := _last_toast_rect
	if tr.size.y <= 0.0:
		return
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return
	var ci := _toast_proxy
	M.draw_chassis(ci, tr, true, M.COL_PANEL)
	M.draw_led(ci, Vector2(tr.position.x + 8.0, roundf(tr.position.y + (tr.size.y - 6.0) * 0.5)), true)
	var base_y := M.text_baseline_y(tr.position.y, tr.size.y, 12)
	var avail_tw := maxf(8.0, tr.size.x - 32.0)
	var full_tw := M.measure_rich_tokens_px(_toast_tokens, 12)
	var text_col := M.COL_INK_DEEP
	if _toast_morph_t < 0.999 and not IsleMotionScript.is_reduced_motion():
		text_col = Color(M.COL_INK_DEEP.r, M.COL_INK_DEEP.g, M.COL_INK_DEEP.b, clampf(0.45 + 0.55 * IsleMotionScript.ease_out_ui(_toast_morph_t), 0.0, 1.0))
	if full_tw > avail_tw + 1.0 and _toast_text.find("[") < 0:
		var fitted_t := M.fit_text_px(_toast_text, avail_tw, 12)
		M.draw_text(ci, f, Vector2(roundf(tr.position.x + 19.0), base_y), fitted_t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, text_col)
	else:
		var tx_toast := roundf(tr.position.x + 19.0 + maxf(0.0, (avail_tw - full_tw) * 0.5))
		M.draw_rich_text_line(ci, f, Vector2(tx_toast, base_y), _toast_tokens, 12, text_col)


func _draw_offscreen_hero_indicator() -> void:
	var vis_k := IsleMotionScript.ease_out_ui(_offscreen_vis_t)
	var alpha := clampf(vis_k, 0.0, 1.0)
	if alpha <= 0.01:
		return
	var press_k := IsleMotionScript.ease_out_ui(clampf(_offscreen_press_t, 0.0, 1.0))
	var scale_k := 1.0 if IsleMotionScript.is_reduced_motion() else (lerpf(0.92, 1.0, vis_k) * lerpf(1.0, 0.96, press_k))
	var pivot := Vector2(roundf(_offscreen_pos.x), roundf(_offscreen_pos.y))
	var eff_scale := Vector2.ONE if absf(scale_k - 1.0) <= 0.002 else Vector2(scale_k, scale_k)
	draw_set_transform(pivot, 0.0, eff_scale)

	var sz := OFFSCREEN_CHIP_SZ_PX
	var half := sz * 0.5
	var y_sink := 1.0 if press_k > 0.35 else 0.0
	var skirt_d := 1.0 if press_k > 0.35 else 2.0
	var face_h := sz - skirt_d

	var rim_base := Color("#7D5642") if _offscreen_hovered else Color("#422A2D")
	var face_base := Color("#FFFDF7") if _offscreen_hovered else Color("#FAF6EE")
	var skirt_base := Color("#D6C8AF") if _offscreen_hovered else Color("#C8BCA8")
	var rim_c := Color(rim_base.r, rim_base.g, rim_base.b, alpha)
	var face_c := Color(face_base.r, face_base.g, face_base.b, alpha)
	var skirt_c := Color(skirt_base.r, skirt_base.g, skirt_base.b, alpha)
	var shadow_c := Color(0.26, 0.16, 0.18, 0.22 * alpha)
	var hi_c := Color(1.0, 0.99, 0.96, 0.92 * alpha)

	# 1. Soft grounded contact shadow + molded 2px hardware skirt + warm-cream rounded chip face
	M._draw_round_box(self, Rect2(-half + 1.0, -half + y_sink + skirt_d + 1.0, sz, face_h), shadow_c, Color(0, 0, 0, 0), 0, 9)
	M._draw_round_box(self, Rect2(-half, -half + y_sink + skirt_d, sz, face_h), skirt_c, rim_c, 1, 9)
	M._draw_round_box(self, Rect2(-half, -half + y_sink, sz, face_h), face_c, rim_c, 1, 9)
	if press_k <= 0.35:
		draw_rect(Rect2(-half + 3.0, -half + y_sink + 1.0, sz - 6.0, 1.0), hi_c, true)
	else:
		draw_rect(Rect2(-half + 3.0, -half + y_sink + 1.0, sz - 6.0, 1.0), Color(0.26, 0.16, 0.18, 0.14 * alpha), true)

	# 2. Crisp hero signature icon centered on the chip face (duotone pin + warm coral-amber center dot)
	var pin_tex := M.get_duotone_icon("pin", 12, false, Color("#422A2D"), Color("#F08A5D"))
	var ic_x := roundf(-6.0)
	var ic_y := roundf(-half + y_sink + (face_h - 12.0) * 0.5)
	if pin_tex != null:
		draw_texture(pin_tex, Vector2(ic_x, ic_y), Color(1.0, 1.0, 1.0, alpha))
		# Warm coral-amber hero beacon core centered right in the pin's inner ring (row 3 + 1px optical offset = y+4)
		draw_rect(Rect2(ic_x + 5.0, ic_y + 4.0, 2.0, 1.0), Color(0.94, 0.54, 0.36, alpha), true)
	else:
		M._draw_round_box(self, Rect2(-4.0, -4.0 + y_sink, 8.0, 8.0), Color(0.94, 0.54, 0.36, alpha), rim_c, 1, 4)

	# 3. Crisp orbiting directional chevron/triangle pointing along exact angle toward off-screen hero
	var arr_g := _compute_offscreen_arrow_geom(_offscreen_angle, y_sink, skirt_d)
	var tip_out: Vector2 = arr_g["tip_out"] as Vector2
	var left_out: Vector2 = arr_g["left_out"] as Vector2
	var right_out: Vector2 = arr_g["right_out"] as Vector2
	var sh_off := Vector2(0.0, 1.0)
	draw_primitive(PackedVector2Array([tip_out + sh_off, left_out + sh_off, right_out + sh_off]), PackedColorArray([shadow_c, shadow_c, shadow_c]), PackedVector2Array())
	draw_primitive(PackedVector2Array([tip_out, left_out, right_out]), PackedColorArray([rim_c, rim_c, rim_c]), PackedVector2Array())

	var arr_fill_base := Color("#FA9B70") if _offscreen_hovered else Color("#F08A5D")
	var arr_fill := Color(arr_fill_base.r, arr_fill_base.g, arr_fill_base.b, alpha)
	var tip_in: Vector2 = arr_g["tip_in"] as Vector2
	var left_in: Vector2 = arr_g["left_in"] as Vector2
	var right_in: Vector2 = arr_g["right_in"] as Vector2
	draw_primitive(PackedVector2Array([tip_in, left_in, right_in]), PackedColorArray([arr_fill, arr_fill, arr_fill]), PackedVector2Array())

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
