extends Control
class_name IsleResidentRail
## Right-side Millennium Hardware Multi-Resident Avatar Rail (1..8 residents, home roaming only):
## - Renders real live 12-deg micro-turned pure-head portraits from each resident's recipe + closet + designs
##   (ZERO torso, ZERO 4-side clipping, ZERO pure black, pure-CPU cached per appearance signature).
## - Single-option direct dispatch (zero redundant menu):
##     * Nobody explicitly held -> click X directly takes control + follows X.
##     * Holding A -> click A directly releases control (放手).
##     * Holding A -> click another resident B opens a compact 2-option Millennium popover anchored left of B:
##       [直接操控 | 请求帮忙] or [结束结伴 | 直接操控] (outside click / Esc closes; zero redundant Cancel button).
## - Distinct visual badges for active controlled resident (mint rim + LED) and active helper (warm amber-coral badge).
## - Zero click-through on mouse & touch, zero idle redraws, automatic conflict avoidance across all 4 uipx tiers.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const StudioThumbs = preload("res://scripts/isle/ui/isle_character_studio_thumbs.gd")
const PaintBook = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Wardrobe = preload("res://scripts/voxel_character/voxel_wardrobe.gd")
const Bridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")

const MAX_RAIL_RESIDENTS: int = 8
const PAIR_SEAM_GAP: float = 1.0
const HEAD_PORTRAIT_YAW_DEG: float = 14.5
const HEAD_PORTRAIT_PITCH_DEG: float = -8.0
const HEAD_PORTRAIT_CANVAS_PX: int = 31
const HOVER_CHIP_COLD_DELAY_S: float = 0.200
const HOVER_CHIP_WARM_WINDOW_MS: int = 150

var hud_ref: Control = null
var ui_root_ref: Node = null
var kernel_ref: Node = null

var _resident_ids: Array[String] = []
var _rail_rect: Rect2 = Rect2()
var _slot_rects: Array[Rect2] = []
var _slot_cids: Array[String] = []
var _pair_top_idx: int = -1
var _rail_visible: bool = false
var _last_sig: int = -1

var _hovered_cid: String = ""
var _pressed_cid: String = ""
var _hover_chip_ready: bool = false
var _hover_chip_last_hide_ms: int = -10000
var _hover_chip_delay_tw: Tween = null

var _popover_cid: String = ""
var _popover_rect: Rect2 = Rect2()
var _popover_btns: Array[Dictionary] = [] # [{id, label, icon, tone, rect}]
var _hovered_pop_id: String = ""
var _pressed_pop_id: String = ""

var _pointer_cursor_hand: bool = false
var _touch_idx: int = -1
var _touch_target_kind: String = "" # "slot" | "pop" | "dismiss"
var _touch_target_id: String = ""
var _touch_down_pos: Vector2 = Vector2.ZERO
var _awaiting_emulated_release: bool = false

var _portrait_cache: Dictionary = {} # cid -> {"sig": String, "tex": ImageTexture}


func _ready() -> void:
	name = "IsleResidentRail"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 3


func _exit_tree() -> void:
	_kill_hover_tw()
	_portrait_cache.clear()
	_set_hand_cursor(false)


func bind_refs(p_hud: Control, p_ui_root: Node, p_kernel: Node) -> void:
	hud_ref = p_hud
	ui_root_ref = p_ui_root
	kernel_ref = p_kernel
	_last_sig = -1
	_sync_now(true)


func invalidate_portraits(cid: String = "") -> void:
	if cid.is_empty():
		_portrait_cache.clear()
	else:
		# Re-read the recipe and decals, but keep the previous pixels for an exact comparison.
		var entry: Dictionary = _portrait_cache.get(cid.strip_edges().to_lower(), {})
		entry.erase("sig")
	_last_sig = -1
	queue_redraw()


func close_popover() -> void:
	if _popover_cid.is_empty() and not _popover_rect.has_area():
		return
	_popover_cid = ""
	_popover_rect = Rect2()
	_popover_btns.clear()
	_hovered_pop_id = ""
	_pressed_pop_id = ""
	_last_sig = -1
	_update_cursor_shape()
	queue_redraw()


func is_popover_open() -> bool:
	return _rail_visible and not _popover_cid.is_empty() and _popover_rect.has_area()


func get_popover_cid() -> String:
	return _popover_cid if is_popover_open() else ""


func get_popover_rect() -> Rect2:
	return _popover_rect if is_popover_open() else Rect2()


func get_popover_buttons() -> Array[Dictionary]:
	if not is_popover_open():
		return []
	var out: Array[Dictionary] = []
	for b in _popover_btns:
		out.append(b.duplicate(true))
	return out


func is_rail_visible() -> bool:
	return _rail_visible and _rail_rect.has_area()


func get_rail_rect() -> Rect2:
	return _rail_rect if is_rail_visible() else Rect2()


func get_slot_rects() -> Dictionary:
	var out: Dictionary = {}
	if not is_rail_visible():
		return out
	for i in range(mini(_slot_cids.size(), _slot_rects.size())):
		out[_slot_cids[i]] = _slot_rects[i]
	return out


func get_resident_ids() -> Array[String]:
	return _resident_ids.duplicate()


func get_obstacle_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if is_rail_visible():
		out.append(_rail_rect)
	if is_popover_open():
		out.append(_popover_rect)
	return out


func hit_test_point(ui_pos: Vector2) -> bool:
	if not is_rail_visible():
		return false
	if _rail_rect.has_point(ui_pos):
		return true
	if is_popover_open() and _popover_rect.has_point(ui_pos):
		return true
	return false


func is_pointer_hovered() -> bool:
	return is_rail_visible() and (not _hovered_cid.is_empty() or not _hovered_pop_id.is_empty() or (is_popover_open() and _popover_rect.has_point(_get_local_mouse_safe())) or _rail_rect.has_point(_get_local_mouse_safe()))


func clear_hover_state() -> void:
	_kill_hover_tw()
	var changed := (not _hovered_cid.is_empty()) or (not _hovered_pop_id.is_empty()) or _hover_chip_ready
	_hovered_cid = ""
	_hovered_pop_id = ""
	_hover_chip_ready = false
	if _touch_idx < 0:
		_pressed_cid = ""
		_pressed_pop_id = ""
	_set_hand_cursor(false)
	if changed:
		_last_sig = -1
		queue_redraw()


func _get_local_mouse_safe() -> Vector2:
	var vp := get_viewport()
	if vp == null:
		return Vector2(-9999.0, -9999.0)
	return vp.get_mouse_position()


func _kill_hover_tw() -> void:
	if _hover_chip_delay_tw != null and _hover_chip_delay_tw.is_valid():
		_hover_chip_delay_tw.kill()
	_hover_chip_delay_tw = null


func _set_hand_cursor(want_hand: bool) -> void:
	if want_hand == _pointer_cursor_hand:
		return
	_pointer_cursor_hand = want_hand
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.cursor_set_shape(DisplayServer.CURSOR_POINTING_HAND if want_hand else DisplayServer.CURSOR_ARROW)


func _update_cursor_shape() -> void:
	var want := is_rail_visible() and (not _hovered_cid.is_empty() or not _hovered_pop_id.is_empty())
	_set_hand_cursor(want)


func _set_hovered_cid(next_cid: String) -> void:
	if next_cid == _hovered_cid:
		return
	_kill_hover_tw()
	var was_showing := (not _hovered_cid.is_empty() and _hover_chip_ready)
	_hovered_cid = next_cid
	if next_cid.is_empty() or is_popover_open():
		if was_showing:
			_hover_chip_last_hide_ms = Time.get_ticks_msec()
		_hover_chip_ready = false
		_update_cursor_shape()
		queue_redraw()
		return
	var now_ms := Time.get_ticks_msec()
	var is_warm := was_showing or (now_ms - _hover_chip_last_hide_ms <= HOVER_CHIP_WARM_WINDOW_MS)
	_update_cursor_shape()
	if DisplayServer.get_name() == "headless" or not is_inside_tree() or is_warm:
		_hover_chip_ready = true
		queue_redraw()
		return
	_hover_chip_ready = false
	queue_redraw()
	_hover_chip_delay_tw = create_tween()
	_hover_chip_delay_tw.tween_interval(HOVER_CHIP_COLD_DELAY_S)
	_hover_chip_delay_tw.tween_callback(func() -> void:
		if _hovered_cid == next_cid and not next_cid.is_empty() and not is_popover_open():
			_hover_chip_ready = true
			queue_redraw()
	)


func _resolve_should_show() -> bool:
	if hud_ref == null or not is_instance_valid(hud_ref) or not hud_ref.visible:
		return false
	if bool(hud_ref.get("modal_blocking")) or bool(hud_ref.get("dialogue_open")):
		return false
	if float(hud_ref.get("_chrome_alpha")) <= 0.15:
		return false
	if hud_ref.has_method("is_building_place_active") and bool(hud_ref.call("is_building_place_active")):
		return false
	var onb: Variant = hud_ref.get("onboarding")
	if onb != null and String(onb.get("phase")) == IsleOnboardingScript.PHASE_CHECKIN:
		return false
	if kernel_ref == null or not is_instance_valid(kernel_ref):
		return false
	if kernel_ref.has_method("is_away_from_main_island") and bool(kernel_ref.call("is_away_from_main_island")):
		return false
	if kernel_ref.has_method("is_on_harbor") and bool(kernel_ref.call("is_on_harbor")):
		return false
	if kernel_ref.has_method("is_visiting_home") and bool(kernel_ref.call("is_visiting_home")):
		return false
	if kernel_ref.has_method("is_on_harbor_photo_stage") and bool(kernel_ref.call("is_on_harbor_photo_stage")):
		return false
	if kernel_ref.has_method("is_desktop_pet_active") and bool(kernel_ref.call("is_desktop_pet_active")):
		return false
	if kernel_ref.has_method("is_building_place_mode") and bool(kernel_ref.call("is_building_place_mode")):
		return false
	var tf: Variant = kernel_ref.get("terraforming")
	if tf != null and bool(tf.get("helmet_on")):
		return false
	if ui_root_ref != null and is_instance_valid(ui_root_ref):
		if bool(ui_root_ref.get("_desktop_pet_suspended")) or bool(ui_root_ref.get("_room_wipe_active")):
			return false
		if ui_root_ref.has_method("is_title_screen_open") and bool(ui_root_ref.call("is_title_screen_open")):
			return false
		if ui_root_ref.has_method("is_pentatonic_bar_open") and bool(ui_root_ref.call("is_pentatonic_bar_open")):
			return false
		if ui_root_ref.has_method("is_modal_open"):
			for mk: String in ["terraforming_bar", "camera_mode", "decor_ui", "outdoor_decor_ui"]:
				if bool(ui_root_ref.call("is_modal_open", mk)):
					return false
		var dco: Variant = ui_root_ref.get("desktop_confirm_overlay")
		if dco != null and bool(dco.get("is_open")):
			return false
		var cm_ref: Variant = ui_root_ref.get("context_menu")
		if cm_ref != null and bool(cm_ref.get("is_open")):
			close_popover()
	if size.x < 64.0 or size.y < 64.0:
		return false
	return true


func _collect_resident_ids() -> Array[String]:
	var out: Array[String] = []
	if kernel_ref == null or not is_instance_valid(kernel_ref):
		return out
	var raw: Array = []
	if kernel_ref.has_method("list_resident_ids"):
		var lv: Variant = kernel_ref.call("list_resident_ids")
		if lv is Array:
			raw = lv as Array
	else:
		var rs: Variant = kernel_ref.get("residents")
		if rs != null and rs.has_method("list_resident_ids"):
			var rv: Variant = rs.call("list_resident_ids")
			if rv is Array:
				raw = rv as Array
	for item in raw:
		var cid := String(item).strip_edges().to_lower()
		if cid.is_empty() or out.has(cid):
			continue
		out.append(cid)
		if out.size() >= MAX_RAIL_RESIDENTS:
			break
	return out


func _get_explicit_held_cid() -> String:
	if kernel_ref == null or not is_instance_valid(kernel_ref):
		return ""
	var ctl := String(kernel_ref.get("controlled_cid")).strip_edges().to_lower()
	if ctl.is_empty():
		return ""
	if kernel_ref.has_method("has_explicit_player_control"):
		return ctl if bool(kernel_ref.call("has_explicit_player_control", ctl)) else ""
	return ctl


func _get_helper_cid() -> String:
	if kernel_ref == null or not is_instance_valid(kernel_ref):
		return ""
	if kernel_ref.has_method("resident_helper_cid"):
		return String(kernel_ref.call("resident_helper_cid")).strip_edges().to_lower()
	return ""


func _can_offer_help_action() -> bool:
	if kernel_ref == null or not is_instance_valid(kernel_ref):
		return false
	if not (kernel_ref.has_method("request_resident_help") and kernel_ref.has_method("end_resident_help")):
		return false
	if hud_ref != null and is_instance_valid(hud_ref):
		var onb: Variant = hud_ref.get("onboarding")
		if onb != null and String(onb.get("phase")) != IsleOnboardingScript.PHASE_ACTIVE:
			return false
	return true


func _get_resident_display_name(cid: String) -> String:
	if kernel_ref != null and is_instance_valid(kernel_ref) and kernel_ref.has_method("get_resident_display_name"):
		var nm := String(kernel_ref.call("get_resident_display_name", cid)).strip_edges()
		if not nm.is_empty():
			return nm
	if cid == "clover":
		return "麦麦"
	if cid == "starter_uchi":
		return "搭档"
	return cid


func _is_resident_awake(cid: String) -> bool:
	if kernel_ref == null or not is_instance_valid(kernel_ref):
		return true
	if cid == "clover":
		var vils: Variant = kernel_ref.get("villagers")
		if vils != null and vils.get("life") != null:
			return String(vils.get("life").get("mode")) == "awake"
		return true
	if kernel_ref.has_method("get_resident_body"):
		var body: Variant = kernel_ref.call("get_resident_body", cid)
		if body != null and String(body.get("mode")) != "awake":
			return false
	var auto: Variant = kernel_ref.get("autonomy")
	if auto != null and auto.has_method("is_partner_sleeping_in_cabin") and bool(auto.call("is_partner_sleeping_in_cabin", cid)):
		return false
	return true


func _compute_portrait_sig(cid: String) -> String:
	if kernel_ref == null or not is_instance_valid(kernel_ref):
		return cid
	var tex_rid: int = 0
	var meta_sig: String = ""
	if kernel_ref.has_method("get_resident_actor"):
		var act: Variant = kernel_ref.call("get_resident_actor", cid)
		if act != null and is_instance_valid(act):
			var tf: Variant = act.get("tex_front")
			if tf is Texture2D:
				tex_rid = (tf as Texture2D).get_rid().get_id()
			if act.has_meta("manager_sig"):
				meta_sig = String(act.get_meta("manager_sig"))
			elif act.has_meta("resident_sig"):
				meta_sig = String(act.get_meta("resident_sig"))
	var cl_h: int = 0
	if kernel_ref.has_method("get_resident_closet"):
		var cl: Variant = kernel_ref.call("get_resident_closet", cid)
		if cl != null:
			cl_h = (hash(cl.get("equipped")) * 31) ^ (hash(cl.get("equipped_variant")) * 17) ^ hash(cl.get("worn_design"))
	var rec_h: int = 0
	if cid == "clover":
		var onb: Variant = kernel_ref.get("onboarding")
		if onb != null:
			rec_h = hash(onb.get("player_recipe")) ^ (String(onb.get("player_preset")).hash() * 7)
	elif cid == "starter_uchi":
		var vils: Variant = kernel_ref.get("villagers")
		if vils != null:
			rec_h = hash(vils.get("manager_recipe")) ^ (String(vils.get("partner_preset")).hash() * 7)
	else:
		var rs: Variant = kernel_ref.get("residents")
		if rs != null and rs.has_method("get_resident"):
			var st: Variant = rs.call("get_resident", cid)
			if st != null:
				rec_h = hash(st.get("recipe")) ^ (String(st.get("preset")).hash() * 7)
	return "%s|%d|%d|%d|%d" % [cid, rec_h, cl_h, tex_rid, meta_sig.hash()]


static func render_pure_head_portrait(book: PaintBook, canvas_side: int = HEAD_PORTRAIT_CANVAS_PX) -> ImageTexture:
	## Pure-CPU 12-deg micro-turned PURE HEAD portrait (head + 4-slot 3D hair + locks + hat + glasses + clip,
	## ZERO torso/arms/legs, ZERO 4-side clipping, chromatic warm dark outline, pure_black_px == 0).
	if book == null:
		return null
	StudioThumbs._ensure_luts()
	var metrics := P.body_metrics(int(book.settings.get("ratio", 0)))
	var hat_idx := int(book.settings.get("hat", 0))
	var hide_crown := hat_idx in P.FULL_CROWN_HATS
	var joints := StudioThumbs._build_neutral_joints(metrics, hat_idx)
	var head_xf: Transform3D = joints["头部"] as Transform3D

	var skin_src := book.images.get("skin") as Image
	var skin_img: Image = (skin_src.duplicate() as Image) if skin_src != null else P.blank("skin")
	var face_im := book.images.get("face") as Image
	if face_im != null:
		skin_img.blend_rect(face_im, P.rect("face", "睁眼"), P.rect("skin", "头部").position)
	var sheets: Dictionary = {
		"skin": skin_img,
		"hair": book.images.get("hair"),
		"hat": book.images.get("hat"),
	}

	var raw_quads: Array = []
	var head_parts: Array[String] = ["头部"]
	StudioThumbs._emit_body_parts(raw_quads, joints, metrics, head_parts)
	for item: Array in Wardrobe.pieces("hat", hat_idx, metrics):
		var b_key := String(item[0])
		var b_xf: Transform3D = joints.get(b_key, Transform3D.IDENTITY) as Transform3D
		var rot_d: Vector3 = (item[4] as Vector3) if item.size() > 4 else Vector3.ZERO
		StudioThumbs._emit_box(raw_quads, "hat", Vector3.ZERO, item[2] as Vector3, String(item[1]), Color.WHITE, Rect2i(), b_xf * StudioThumbs._local_xf_u(item[3] as Vector3, rot_d))
	var bangs_s := int(book.settings.get("bangs", 0))
	var sides_s := int(book.settings.get("sides", 0))
	var rear_s := int(book.settings.get("rear", 0))
	var locks_s := int(book.settings.get("locks", 0))
	StudioThumbs._emit_hair_part(raw_quads, head_xf, "前发", bangs_s, sides_s, rear_s, hide_crown)
	StudioThumbs._emit_hair_part(raw_quads, head_xf, "侧发", sides_s, sides_s, rear_s, hide_crown)
	StudioThumbs._emit_hair_part(raw_quads, head_xf, "后发", rear_s, sides_s, rear_s, hide_crown)
	StudioThumbs._emit_hair_part(raw_quads, head_xf, "头顶", rear_s, sides_s, rear_s, hide_crown)
	StudioThumbs._emit_locks_geom(raw_quads, head_xf, locks_s, hide_crown)
	StudioThumbs._emit_accessories_geom(raw_quads, joints, int(book.settings.get("pin", 0)), String(book.clip_id), String(book.clip_dye), String(book.glasses_id))

	# Pure-head anatomical bottom clipping: trim long back hair behind the neck below the chin
	# while preserving side framing hair/twintails slightly lower so the face fills the small slot.
	var u := StudioThumbs.U
	var chin_center_floor_m := head_xf.origin.y - 0.10 * u
	var side_frame_floor_m := head_xf.origin.y - 1.20 * u
	var back_z_cut_m := head_xf.origin.z - 1.20 * u
	var neck_half_w_m := 3.15 * u
	var clipped_quads: Array = []
	for q_v in raw_quads:
		var q: Array = q_v
		var p0: Vector3 = q[2] as Vector3
		var h_m: Vector3 = q[3] as Vector3
		var v_m: Vector3 = q[4] as Vector3
		var c_mid := p0 + (h_m + v_m) * 0.5
		var floor_y_m := chin_center_floor_m if (c_mid.z < back_z_cut_m and absf(c_mid.x - head_xf.origin.x) < neck_half_w_m) else side_frame_floor_m
		var c0 := p0
		var c1 := p0 + h_m
		var c2 := p0 + v_m
		var c3 := p0 + h_m + v_m
		var top_y := maxf(maxf(c0.y, c1.y), maxf(c2.y, c3.y))
		var bot_y := minf(minf(c0.y, c1.y), minf(c2.y, c3.y))
		if top_y <= floor_y_m + 0.002:
			continue
		if bot_y < floor_y_m and v_m.y < -0.002:
			var top_edge_min_y := minf(c0.y, c1.y)
			if top_edge_min_y <= floor_y_m + 0.002:
				continue
			var keep_t := clampf((top_edge_min_y - floor_y_m) / (-v_m.y), 0.12, 1.0)
			var nq := q.duplicate()
			nq[4] = v_m * keep_t
			var orig_r: Rect2i = q[1] as Rect2i
			if orig_r.size.y > 1:
				nq[1] = Rect2i(orig_r.position, Vector2i(orig_r.size.x, maxi(1, int(roundf(float(orig_r.size.y) * keep_t)))))
			clipped_quads.append(nq)
		else:
			clipped_quads.append(q)

	return StudioThumbs._render_cpu_quads_thumb(clipped_quads, sheets, HEAD_PORTRAIT_YAW_DEG, HEAD_PORTRAIT_PITCH_DEG, canvas_side, 4, canvas_side)


static func _head_inputs(book: PaintBook) -> Array:
	# Only runs on an appearance change. Compare the actual head layers, including
	# hand-painted pixels, so body-only clothing edits reuse the same texture.
	var inputs: Array = [book.clip_id, book.clip_dye, book.glasses_id]
	for field: String in ["ratio", "hat", "bangs", "sides", "rear", "locks", "pin"]:
		inputs.append(int(book.settings.get(field, 0)))
	for layer: String in ["face", "skin", "hair", "hat"]:
		var image := book.images.get(layer) as Image
		if image == null:
			inputs.append(null)
		else:
			inputs.append([image.get_size(), image.get_format(), image.get_data()])
	return inputs


func _resolve_portrait_target_side(target_side: int = 0) -> int:
	if target_side > 0:
		return clampi(target_side, 18, 56)
	if not _slot_rects.is_empty():
		var sr0: Rect2 = _slot_rects[0]
		var inner_side := int(floorf(minf(sr0.size.x - 2.0, sr0.size.y - 3.0)))
		if inner_side >= 18:
			return clampi(inner_side, 18, 56)
	return HEAD_PORTRAIT_CANVAS_PX


func get_resident_portrait(cid: String, target_side: int = 0) -> Texture2D:
	var key := cid.strip_edges().to_lower()
	var side := _resolve_portrait_target_side(target_side)
	var sig := "%s@%d" % [_compute_portrait_sig(key), side]
	var cached: Dictionary = _portrait_cache.get(key, {}) as Dictionary
	if String(cached.get("sig", "")) == sig and cached.get("tex", null) is Texture2D:
		return cached["tex"] as Texture2D

	var base_rec: Dictionary = {}
	if kernel_ref != null and is_instance_valid(kernel_ref):
		if kernel_ref.has_method("get_resident_recipe"):
			var rr: Variant = kernel_ref.call("get_resident_recipe", key)
			if rr is Dictionary and not (rr as Dictionary).is_empty():
				base_rec = (rr as Dictionary).duplicate(true)
		if base_rec.is_empty() and key == "clover" and kernel_ref.has_method("_get_player_base_recipe"):
			var pr: Variant = kernel_ref.call("_get_player_base_recipe")
			if pr is Dictionary and not (pr as Dictionary).is_empty():
				base_rec = (pr as Dictionary).duplicate(true)
		if base_rec.is_empty() and kernel_ref.has_method("get_resident_preset"):
			var preset_s := String(kernel_ref.call("get_resident_preset", key)).strip_edges()
			if not preset_s.is_empty():
				if key == "clover" or preset_s.to_lower() == "clover":
					base_rec = IsleOnboardingScript.get_preset_base_recipe("clover")
				else:
					base_rec = IsleOnboardingScript.get_partner_preset_recipe(preset_s)
	if base_rec.is_empty():
		base_rec = IsleOnboardingScript.get_preset_base_recipe("clover") if key == "clover" else IsleOnboardingScript.get_partner_preset_recipe()

	var look: Dictionary = IsleClosetScript.render_recipe(base_rec)
	if kernel_ref != null and is_instance_valid(kernel_ref) and kernel_ref.has_method("get_resident_closet"):
		var cl: Variant = kernel_ref.call("get_resident_closet", key)
		if cl != null and bool(cl.get("bootstrapped")):
			var des: Variant = kernel_ref.call("get_main_module", "designs") if kernel_ref.has_method("get_main_module") else kernel_ref.get("designs")
			if des == null:
				des = kernel_ref.get("designs")
			var applied: Variant = cl.call("apply_to_recipe", base_rec, des)
			if applied is Dictionary and not (applied as Dictionary).is_empty():
				look = applied as Dictionary

	var tex: Texture2D = null
	var inputs: Array = []
	if not look.is_empty():
		var book := Bridge.book_from_recipe(look, key)
		if book != null:
			inputs = _head_inputs(book)
			if int(cached.get("side", 0)) == side and inputs == cached.get("inputs", []) and cached.get("tex") is Texture2D:
				cached["sig"] = sig
				return cached["tex"] as Texture2D
			tex = render_pure_head_portrait(book, side)
	if tex == null:
		inputs = []
		var live_key := "isle_player_live" if key == "clover" else ("isle_manager_live" if key == "starter_uchi" else ("isle_resident_" + key))
		tex = ValleyPocketUiTheme.get_character_face_icon(ValleyCharacterRegistry.get_shared(null), live_key)
	if tex != null:
		_portrait_cache[key] = {"sig": sig, "side": side, "tex": tex, "inputs": inputs}
	return tex


func _ordered_display_ids() -> Array[String]:
	## Keep explicit held_cid in its original relative position and snap helper_cid immediately below it.
	var out: Array[String] = []
	if _resident_ids.is_empty():
		return out
	var held_cid := _get_explicit_held_cid()
	var helper_cid := _get_helper_cid()
	var has_pair := (
		not held_cid.is_empty()
		and not helper_cid.is_empty()
		and held_cid != helper_cid
		and _resident_ids.has(held_cid)
		and _resident_ids.has(helper_cid)
	)
	if not has_pair:
		return _resident_ids.duplicate()
	for cid in _resident_ids:
		if cid == helper_cid:
			continue
		out.append(cid)
		if cid == held_cid:
			out.append(helper_cid)
	return out


func _compute_layout() -> void:
	_slot_rects.clear()
	_slot_cids.clear()
	_pair_top_idx = -1
	_rail_rect = Rect2()

	if not _rail_visible or _resident_ids.is_empty():
		close_popover()
		return

	var vs := size
	if vs.x < 64.0 or vs.y < 64.0:
		close_popover()
		return

	var disp_ids := _ordered_display_ids()
	var n := disp_ids.size()
	var held_cid := _get_explicit_held_cid()
	var helper_cid := _get_helper_cid()
	var has_pair := (
		not held_cid.is_empty()
		and not helper_cid.is_empty()
		and held_cid != helper_cid
		and disp_ids.has(held_cid)
		and disp_ids.has(helper_cid)
	)
	var pair_top_idx := disp_ids.find(held_cid) if has_pair else -1
	if pair_top_idx < 0 or pair_top_idx + 1 >= n or disp_ids[pair_top_idx + 1] != helper_cid:
		has_pair = false
		pair_top_idx = -1

	var is_compact := (vs.x <= 760.0 or vs.y <= 480.0)
	var m := M.SP_8 if is_compact else M.SP_16
	var top_y := roundf(m)
	var bottom_limit := vs.y - m
	if hud_ref != null and is_instance_valid(hud_ref):
		var mm_drawn := hud_ref.has_method("_should_draw_minimap") and bool(hud_ref.call("_should_draw_minimap"))
		var mm_rect_v: Variant = hud_ref.get("_minimap_rect")
		var mm_rect: Rect2 = (mm_rect_v as Rect2) if (mm_rect_v is Rect2) else Rect2()
		var pk_btn: Variant = hud_ref.get("_pockets_btn")
		if mm_drawn and mm_rect.has_area():
			bottom_limit = minf(bottom_limit, mm_rect.position.y - M.SP_8)
		elif pk_btn != null and is_instance_valid(pk_btn) and bool(pk_btn.get("visible")):
			var pk_pos: Vector2 = pk_btn.get("position") as Vector2
			bottom_limit = minf(bottom_limit, pk_pos.y - M.SP_8)

	var avail_h := maxf(40.0, bottom_limit - top_y)
	var pref_sz := 34.0 if not is_compact else (30.0 if vs.y >= 340.0 else 26.0)
	var gap := M.SP_4 if vs.y >= 340.0 else 3.0
	var pad := 4.0
	var cols := 1
	var slot_sz := pref_sz

	var base_gap_sum := float(maxi(0, n - 1)) * gap
	var need_h := float(n) * slot_sz + base_gap_sum + pad * 2.0
	if need_h > avail_h:
		gap = 2.0
		pad = 3.0
		base_gap_sum = float(maxi(0, n - 1)) * gap
		var fit_sz := floorf((avail_h - pad * 2.0 - base_gap_sum) / float(n))
		if fit_sz >= 22.0 or n <= 2:
			slot_sz = clampf(fit_sz, 20.0, pref_sz)
		else:
			cols = 2
			var rows := ceili(float(n) / 2.0)
			var fit_sz2 := floorf((avail_h - pad * 2.0 - float(maxi(0, rows - 1)) * gap) / float(rows))
			slot_sz = clampf(fit_sz2, 20.0, pref_sz)

	var rows_eff := ceili(float(n) / float(cols))
	if cols == 2 and has_pair and pair_top_idx == rows_eff - 1 and pair_top_idx - 1 >= 0:
		# Never split a partnered pair across the 2 columns: keep both adjacent in column 0.
		var shift_cid := disp_ids[pair_top_idx - 1]
		disp_ids.remove_at(pair_top_idx - 1)
		disp_ids.insert(pair_top_idx + 1, shift_cid)
		pair_top_idx -= 1

	var col_heights: Array[float] = []
	for _c in range(cols):
		col_heights.append(0.0)
	var slot_col_x: Array[int] = []
	var slot_rel_y: Array[float] = []
	slot_col_x.resize(n)
	slot_rel_y.resize(n)
	for col_i in range(cols):
		var start_i := col_i * rows_eff
		var end_i := mini(n, start_i + rows_eff)
		if start_i >= end_i:
			continue
		# When 2-column fallback triggers, put primary column on the right edge and overflow to the left.
		var col_x_idx := (cols - 1 - col_i) if cols > 1 else 0
		var cy := 0.0
		for i in range(start_i, end_i):
			slot_col_x[i] = col_x_idx
			slot_rel_y[i] = cy
			if i + 1 < end_i:
				var is_seam := has_pair and i == pair_top_idx
				cy += slot_sz + (PAIR_SEAM_GAP if is_seam else gap)
			else:
				cy += slot_sz
		col_heights[col_i] = cy

	var max_col_h := 0.0
	for ch in col_heights:
		max_col_h = maxf(max_col_h, ch)

	var rail_w := roundf(pad * 2.0 + float(cols) * slot_sz + float(maxi(0, cols - 1)) * gap)
	var rail_h := roundf(pad * 2.0 + max_col_h)
	var rail_x := roundf(vs.x - m - rail_w)
	var rail_y := roundf(top_y)
	_rail_rect = Rect2(rail_x, rail_y, rail_w, rail_h)
	_pair_top_idx = pair_top_idx if has_pair else -1

	for i in range(n):
		var sx := roundf(rail_x + pad + float(slot_col_x[i]) * (slot_sz + gap))
		var sy := roundf(rail_y + pad + slot_rel_y[i])
		_slot_cids.append(disp_ids[i])
		_slot_rects.append(Rect2(sx, sy, slot_sz, slot_sz))

	if not _popover_cid.is_empty():
		_layout_popover()


func _layout_popover() -> void:
	_popover_rect = Rect2()
	_popover_btns.clear()
	if _popover_cid.is_empty() or not _slot_cids.has(_popover_cid):
		_popover_cid = ""
		return
	var held_cid := _get_explicit_held_cid()
	if held_cid.is_empty() or held_cid == _popover_cid or not _can_offer_help_action():
		_popover_cid = ""
		return

	var vs := size
	var is_compact := (vs.x <= 760.0 or vs.y <= 480.0)
	var m := M.SP_8 if is_compact else M.SP_16
	var helper_cid := _get_helper_cid()
	var is_helper := (_popover_cid == helper_cid)
	var disp_name := _get_resident_display_name(_popover_cid)

	var actions: Array[Dictionary] = []
	if is_helper:
		actions.append({"id": "end_help", "label": "结束结伴", "icon": "close", "tone": "normal"})
		actions.append({"id": "control", "label": "直接操控", "icon": "hand", "tone": "mint"})
	else:
		actions.append({"id": "control", "label": "直接操控", "icon": "hand", "tone": "mint"})
		actions.append({"id": "request_help", "label": "请求帮忙", "icon": "sparkle", "tone": "coral"})

	var pad := 6.0
	var btn_h := M.H_KEY_SM
	var btn_gap := M.SP_4
	var hdr_h := 16.0
	var hdr_gap := 4.0
	var badge_w := (M.measure_text_px("结伴", 12) + 12.0) if is_helper else 0.0
	var name_w := M.measure_text_px(disp_name, 12)
	var content_w := maxf(88.0, minf(124.0, maxf(name_w + (badge_w + 6.0 if is_helper else 0.0), 84.0)))
	for a in actions:
		var aw := M.measure_text_px(String(a["label"]), 12) + 34.0
		content_w = maxf(content_w, aw)
	content_w = roundf(minf(content_w, maxf(88.0, _rail_rect.position.x - m - 18.0)))

	var pop_w := roundf(content_w + pad * 2.0)
	var pop_h := roundf(pad * 2.0 + hdr_h + hdr_gap + float(actions.size()) * btn_h + float(maxi(0, actions.size() - 1)) * btn_gap)

	var slot_idx := _slot_cids.find(_popover_cid)
	var anchor_r: Rect2 = _slot_rects[slot_idx] if (slot_idx >= 0 and slot_idx < _slot_rects.size()) else _rail_rect
	var pop_x := roundf(maxf(m, _rail_rect.position.x - 6.0 - pop_w))
	var pop_y := roundf(clampf(anchor_r.get_center().y - pop_h * 0.5, m, maxf(m, vs.y - m - pop_h)))
	_popover_rect = Rect2(pop_x, pop_y, pop_w, pop_h)

	var by := roundf(pop_y + pad + hdr_h + hdr_gap)
	for a in actions:
		var br := Rect2(roundf(pop_x + pad), by, content_w, btn_h)
		var entry := a.duplicate(true)
		entry["rect"] = br
		_popover_btns.append(entry)
		by += btn_h + btn_gap


func _build_state_sig(should_show: bool, ids: Array[String]) -> int:
	var held_cid := _get_explicit_held_cid() if should_show else ""
	var helper_cid := _get_helper_cid() if should_show else ""
	var mm_drawn := false
	var mm_rect := Rect2()
	var pk_y := 0
	var chrome_q := 100
	if hud_ref != null and is_instance_valid(hud_ref):
		mm_drawn = hud_ref.has_method("_should_draw_minimap") and bool(hud_ref.call("_should_draw_minimap"))
		var mm_v: Variant = hud_ref.get("_minimap_rect")
		if mm_v is Rect2:
			mm_rect = mm_v as Rect2
		var pk_btn: Variant = hud_ref.get("_pockets_btn")
		if pk_btn != null and is_instance_valid(pk_btn) and bool(pk_btn.get("visible")):
			pk_y = int(roundf((pk_btn.get("position") as Vector2).y))
		chrome_q = int(roundf(float(hud_ref.get("_chrome_alpha")) * 100.0))
	var s: int = (
		(1 if should_show else 0)
		^ (int(size.x) * 31)
		^ (int(size.y) * 97)
		^ (chrome_q * 193)
		^ (1021 if mm_drawn else 0)
		^ (int(roundf(mm_rect.position.y)) * 257)
		^ (pk_y * 521)
		^ (held_cid.hash() * 13)
		^ (helper_cid.hash() * 29)
		^ (_popover_cid.hash() * 43)
		^ (_hovered_cid.hash() * 59)
		^ (_pressed_cid.hash() * 71)
		^ (_hovered_pop_id.hash() * 83)
		^ (_pressed_pop_id.hash() * 101)
		^ (2048 if _hover_chip_ready else 0)
	)
	for i in range(ids.size()):
		var cid := ids[i]
		s ^= (cid.hash() * (131 + i * 17))
		if should_show:
			s ^= (_compute_portrait_sig(cid).hash() * (17 + i * 7))
			s ^= (_get_resident_display_name(cid).hash() * (23 + i * 5))
	return s


func _sync_now(force: bool = false) -> void:
	var should_show := _resolve_should_show()
	var ids: Array[String] = _collect_resident_ids() if should_show else ([] as Array[String])
	if ids.is_empty():
		should_show = false
	var sig := _build_state_sig(should_show, ids)
	if not force and sig == _last_sig:
		return
	var prev_rect := _rail_rect
	var prev_vis := _rail_visible
	_last_sig = sig
	_rail_visible = should_show
	_resident_ids = ids
	if not _rail_visible:
		close_popover()
		clear_hover_state()
		_rail_rect = Rect2()
		_slot_rects.clear()
		_slot_cids.clear()
		_pair_top_idx = -1
	else:
		_compute_layout()
	if (prev_vis != _rail_visible or prev_rect != _rail_rect) and hud_ref != null and is_instance_valid(hud_ref) and hud_ref.has_method("_layout_controls"):
		hud_ref.call("_layout_controls")
	queue_redraw()


func _process(_delta: float) -> void:
	_sync_now(false)


func _slot_cid_at(ui_pos: Vector2) -> String:
	if not is_rail_visible():
		return ""
	for i in range(mini(_slot_cids.size(), _slot_rects.size())):
		if _slot_rects[i].has_point(ui_pos):
			return _slot_cids[i]
	return ""


func _popover_btn_id_at(ui_pos: Vector2) -> String:
	if not is_popover_open():
		return ""
	for b in _popover_btns:
		var br: Rect2 = b.get("rect", Rect2()) as Rect2
		if br.has_point(ui_pos):
			return String(b.get("id", ""))
	return ""


func _take_control_and_follow(cid: String) -> void:
	if ui_root_ref != null and is_instance_valid(ui_root_ref):
		if ui_root_ref.has_signal("resident_control_requested"):
			ui_root_ref.emit_signal("resident_control_requested", cid, true)
		if ui_root_ref.has_signal("resident_follow_requested"):
			ui_root_ref.emit_signal("resident_follow_requested", cid, true)
	elif kernel_ref != null and is_instance_valid(kernel_ref):
		if kernel_ref.has_method("take_player_control"):
			kernel_ref.call("take_player_control", cid)
		if kernel_ref.has_method("set_view_resident"):
			kernel_ref.call("set_view_resident", cid, true)
	ValleyPocketUiTheme.play_sfx("confirm", self)


func _release_control(cid: String) -> void:
	if ui_root_ref != null and is_instance_valid(ui_root_ref) and ui_root_ref.has_signal("resident_control_requested"):
		ui_root_ref.emit_signal("resident_control_requested", cid, false)
	elif kernel_ref != null and is_instance_valid(kernel_ref) and kernel_ref.has_method("release_player_control_of"):
		kernel_ref.call("release_player_control_of", cid)
	ValleyPocketUiTheme.play_sfx("select", self)


func _show_toast(msg: String) -> void:
	if msg.is_empty():
		return
	if ui_root_ref != null and is_instance_valid(ui_root_ref) and ui_root_ref.has_method("show_toast"):
		ui_root_ref.call("show_toast", msg)
	elif hud_ref != null and is_instance_valid(hud_ref) and hud_ref.has_method("show_toast"):
		hud_ref.call("show_toast", msg)


func _request_help(cid: String) -> void:
	if kernel_ref == null or not is_instance_valid(kernel_ref) or not kernel_ref.has_method("request_resident_help"):
		return
	var disp := _get_resident_display_name(cid)
	var res_v: Variant = kernel_ref.call("request_resident_help", cid)
	var ok := res_v is Dictionary and bool((res_v as Dictionary).get("ok", false))
	if ok:
		ValleyPocketUiTheme.play_sfx("confirm", self)
		_show_toast("%s来帮忙了" % disp)
	else:
		ValleyPocketUiTheme.play_sfx("deny", self)
		var reason := String((res_v as Dictionary).get("reason", "")) if res_v is Dictionary else ""
		match reason:
			"sleeping":
				var leader_cid := _get_explicit_held_cid()
				if not leader_cid.is_empty() and not _is_resident_awake(leader_cid):
					_show_toast("需先起身")
				else:
					_show_toast("%s正在休息" % disp)
			"busy":
				_show_toast("%s正在忙" % disp)
			"away":
				_show_toast("当前无法请求帮忙")
			"no_control":
				_show_toast("请先操控一位居民")
			_:
				_show_toast("暂时无法请求帮忙")


func _end_help(cid: String) -> void:
	if kernel_ref == null or not is_instance_valid(kernel_ref) or not kernel_ref.has_method("end_resident_help"):
		return
	var disp := _get_resident_display_name(cid)
	kernel_ref.call("end_resident_help")
	ValleyPocketUiTheme.play_sfx("select", self)
	_show_toast("已结束与%s结伴" % disp)


func _on_slot_activated(cid: String) -> void:
	if cid.is_empty() or not _rail_visible:
		return
	if ui_root_ref != null and is_instance_valid(ui_root_ref) and ui_root_ref.has_method("close_context_menu"):
		ui_root_ref.call("close_context_menu")
	var held_cid := _get_explicit_held_cid()
	if held_cid.is_empty():
		close_popover()
		_take_control_and_follow(cid)
		_sync_now(true)
		return
	if held_cid == cid:
		close_popover()
		_release_control(cid)
		_sync_now(true)
		return
	if not _can_offer_help_action():
		close_popover()
		_take_control_and_follow(cid)
		_sync_now(true)
		return
	if _popover_cid == cid and is_popover_open():
		close_popover()
		ValleyPocketUiTheme.play_sfx("select", self)
		return
	_popover_cid = cid
	_hover_chip_ready = false
	_hovered_pop_id = ""
	_pressed_pop_id = ""
	_layout_popover()
	ValleyPocketUiTheme.play_sfx("select", self)
	_last_sig = -1
	queue_redraw()


func _on_popover_action(action_id: String) -> void:
	var cid := _popover_cid
	if cid.is_empty():
		close_popover()
		return
	close_popover()
	match action_id:
		"control":
			_take_control_and_follow(cid)
		"request_help":
			_request_help(cid)
		"end_help":
			_end_help(cid)
	_sync_now(true)


func _consume_input() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not is_inside_tree():
		return

	# Always complete an already-captured touch gesture cleanly so no drag/release leaks to world.
	if _touch_idx >= 0:
		if event is InputEventScreenDrag:
			var sd := event as InputEventScreenDrag
			if sd.index == _touch_idx:
				_consume_input()
				return
		elif event is InputEventScreenTouch:
			var st_up := event as InputEventScreenTouch
			if st_up.index == _touch_idx and not st_up.pressed:
				var was_canceled := bool(st_up.canceled)
				var t_kind := _touch_target_kind
				var t_id := _touch_target_id
				var near_down := st_up.position.distance_to(_touch_down_pos) <= 14.0
				_touch_idx = -1
				_touch_target_kind = ""
				_touch_target_id = ""
				_pressed_cid = ""
				_pressed_pop_id = ""
				if not was_canceled and is_rail_visible():
					if t_kind == "pop":
						if _popover_btn_id_at(st_up.position) == t_id or near_down:
							_on_popover_action(t_id)
					elif t_kind == "slot":
						if _slot_cid_at(st_up.position) == t_id or near_down:
							_on_slot_activated(t_id)
					elif t_kind == "dismiss":
						close_popover()
				queue_redraw()
				_consume_input()
				return
		elif event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION:
			_awaiting_emulated_release = (event as InputEventMouseButton).pressed
			_consume_input()
			return
		elif event is InputEventMouseMotion and event.device == InputEvent.DEVICE_ID_EMULATION:
			_consume_input()
			return

	if _awaiting_emulated_release and event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION:
		var emb_r := event as InputEventMouseButton
		if not emb_r.pressed:
			_awaiting_emulated_release = false
			_consume_input()
			return
		_awaiting_emulated_release = false

	if not is_rail_visible():
		return

	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE and is_popover_open():
			close_popover()
			ValleyPocketUiTheme.play_sfx("close", self)
			_consume_input()
			return
		return

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if is_popover_open():
				var pid_t := _popover_btn_id_at(st.position)
				if not pid_t.is_empty():
					_touch_idx = st.index
					_touch_target_kind = "pop"
					_touch_target_id = pid_t
					_touch_down_pos = st.position
					_pressed_pop_id = pid_t
					queue_redraw()
					_consume_input()
					return
				if _popover_rect.has_point(st.position):
					_touch_idx = st.index
					_touch_target_kind = "noop"
					_touch_target_id = ""
					_touch_down_pos = st.position
					_consume_input()
					return
			var scid_t := _slot_cid_at(st.position)
			if not scid_t.is_empty():
				_touch_idx = st.index
				_touch_target_kind = "slot"
				_touch_target_id = scid_t
				_touch_down_pos = st.position
				_pressed_cid = scid_t
				queue_redraw()
				_consume_input()
				return
			if _rail_rect.has_point(st.position):
				_touch_idx = st.index
				_touch_target_kind = "noop"
				_touch_target_id = ""
				_touch_down_pos = st.position
				_consume_input()
				return
			if is_popover_open():
				_touch_idx = st.index
				_touch_target_kind = "dismiss"
				_touch_target_id = ""
				_touch_down_pos = st.position
				_consume_input()
				return
		return

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		var next_pop := _popover_btn_id_at(mm.position)
		var next_slot := _slot_cid_at(mm.position) if next_pop.is_empty() else ""
		var changed := false
		if next_pop != _hovered_pop_id:
			_hovered_pop_id = next_pop
			changed = true
		if next_slot != _hovered_cid:
			_set_hovered_cid(next_slot)
			changed = false # _set_hovered_cid already queued redraw & cursor
		if changed:
			_update_cursor_shape()
			queue_redraw()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			if mb.pressed and (hit_test_point(mb.position) or is_popover_open()):
				_awaiting_emulated_release = true
				_consume_input()
			return

		var over_pop := is_popover_open() and _popover_rect.has_point(mb.position)
		var over_rail := _rail_rect.has_point(mb.position)

		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if over_pop or over_rail:
				_consume_input()
			return

		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				if is_popover_open():
					close_popover()
					_consume_input()
					return
				if over_rail:
					_consume_input()
					return
			elif over_pop or over_rail:
				_consume_input()
			return

		if mb.button_index != MOUSE_BUTTON_LEFT:
			if over_pop or over_rail:
				_consume_input()
			return

		if mb.pressed:
			if is_popover_open():
				var pid := _popover_btn_id_at(mb.position)
				if not pid.is_empty():
					_pressed_pop_id = pid
					_pressed_cid = ""
					queue_redraw()
					_consume_input()
					return
				if over_pop:
					_consume_input()
					return
			var scid := _slot_cid_at(mb.position)
			if not scid.is_empty():
				_pressed_cid = scid
				_pressed_pop_id = ""
				queue_redraw()
				_consume_input()
				return
			if over_rail:
				_consume_input()
				return
			if is_popover_open():
				close_popover()
				_consume_input()
				return
		else:
			if not _pressed_pop_id.is_empty():
				var pid_up := _pressed_pop_id
				_pressed_pop_id = ""
				if _popover_btn_id_at(mb.position) == pid_up:
					_on_popover_action(pid_up)
				else:
					queue_redraw()
				_consume_input()
				return
			if not _pressed_cid.is_empty():
				var cid_up := _pressed_cid
				_pressed_cid = ""
				if _slot_cid_at(mb.position) == cid_up:
					_on_slot_activated(cid_up)
				else:
					queue_redraw()
				_consume_input()
				return
			if over_pop or over_rail:
				_consume_input()
				return


func _draw_pair_interlock_clasp(r_top: Rect2, _r_bot: Rect2, pair_r: Rect2) -> void:
	## Draw Millennium hardware interlocking puzzle tongue + twin side clasps at the 1px seam between held & helper.
	## Stays strictly on the seam border / outer rim so top chin & bottom eyes remain 100% unobstructed.
	var seam_y := roundf(r_top.end.y)
	var outline_c := Color("#6D3520")
	# 1px warm dark umber dividing seam groove across the full width between top and bottom half-cards
	draw_rect(Rect2(r_top.position.x, seam_y, r_top.size.x, 1.0), Color("#6E5A47"), true)

	# Central interlocking puzzle tongue (8x4 uipx on >=26px slots, 6x4 on tiny slots):
	# opens out of top mint card border and locks +2 uipx into bottom amber card top border.
	var tab_w := 8.0 if r_top.size.x >= 26.0 else 6.0
	var tab_x := roundf(r_top.position.x + (r_top.size.x - tab_w) * 0.5)
	var inner_w := tab_w - 2.0
	# Row seam_y - 1: shoulders + open mint neck from top card
	draw_rect(Rect2(tab_x, seam_y - 1.0, 1.0, 1.0), outline_c, true)
	draw_rect(Rect2(tab_x + tab_w - 1.0, seam_y - 1.0, 1.0, 1.0), outline_c, true)
	draw_rect(Rect2(tab_x + 1.0, seam_y - 1.0, inner_w, 1.0), Color("#DDF2E3"), true)
	# Row seam_y: tongue body + dual-color specular highlights
	draw_rect(Rect2(tab_x, seam_y, 1.0, 1.0), outline_c, true)
	draw_rect(Rect2(tab_x + tab_w - 1.0, seam_y, 1.0, 1.0), outline_c, true)
	draw_rect(Rect2(tab_x + 1.0, seam_y, inner_w, 1.0), Color("#BFE7CB"), true)
	draw_rect(Rect2(tab_x + 2.0, seam_y, 1.0, 1.0), Color("#F3FFF6"), true)
	draw_rect(Rect2(tab_x + tab_w - 3.0, seam_y, 1.0, 1.0), Color("#FFE599"), true)
	# Row seam_y + 1: tongue tip embedded in bottom card top edge
	draw_rect(Rect2(tab_x, seam_y + 1.0, 1.0, 1.0), outline_c, true)
	draw_rect(Rect2(tab_x + tab_w - 1.0, seam_y + 1.0, 1.0, 1.0), outline_c, true)
	draw_rect(Rect2(tab_x + 1.0, seam_y + 1.0, inner_w, 1.0), Color("#9AD9AE"), true)
	draw_rect(Rect2(roundf(tab_x + tab_w * 0.5) - 1.0, seam_y + 1.0, 2.0, 1.0), Color("#FFF6D6"), true)
	# Row seam_y + 2: stepped bottom outline of puzzle tongue
	draw_rect(Rect2(tab_x + 1.0, seam_y + 2.0, inner_w, 1.0), outline_c, true)

	# Symmetrical left & right flank magnetic clasps (3x5 on >=28px, 2x5 on tiny, strictly inside pair_r rim)
	var wing_w := 3.0 if r_top.size.x >= 28.0 else 2.0
	var wy := seam_y - 2.0
	for side in range(2):
		var wx := pair_r.position.x if side == 0 else (pair_r.end.x - wing_w)
		draw_rect(Rect2(wx, wy, wing_w, 5.0), outline_c, true)
		var core_x := (wx + 1.0) if (wing_w >= 3.0 or side == 0) else wx
		draw_rect(Rect2(core_x, wy + 1.0, 1.0, 1.0), Color("#FFE4A8"), true)
		draw_rect(Rect2(core_x, wy + 2.0, 1.0, 1.0), M.COL_HOT, true)
		draw_rect(Rect2(core_x, wy + 3.0, 1.0, 1.0), Color("#C96A36"), true)


func _draw() -> void:
	if not is_rail_visible():
		return
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return
	var alpha := clampf(float(hud_ref.get("_chrome_alpha")) if hud_ref != null else 1.0, 0.0, 1.0)
	if alpha <= 0.05:
		return
	var held_cid := _get_explicit_held_cid()
	var helper_cid := _get_helper_cid()

	# 1. Outer Millennium Beige Plastic Chassis
	M.draw_chassis(self, _rail_rect, false, M.COL_PANEL)

	# 1b. Shared outer interlocking dual-cartridge housing when held + helper are partnered & vertically joined
	var slot_count := mini(_slot_cids.size(), _slot_rects.size())
	var pair_active := (
		_pair_top_idx >= 0
		and _pair_top_idx + 1 < slot_count
		and _slot_cids[_pair_top_idx] == held_cid
		and _slot_cids[_pair_top_idx + 1] == helper_cid
		and absf(_slot_rects[_pair_top_idx].position.x - _slot_rects[_pair_top_idx + 1].position.x) <= 0.5
	)
	var pair_r := Rect2()
	if pair_active:
		var r_top := _slot_rects[_pair_top_idx]
		var r_bot := _slot_rects[_pair_top_idx + 1]
		pair_r = r_top.merge(r_bot).grow(1.0)
		M._draw_round_box(self, pair_r, Color("#F7EDD4"), Color("#6E5A47"), 1, 6)
		if pair_r.size.x >= 12.0:
			draw_rect(Rect2(pair_r.position.x + 3.0, pair_r.position.y + 1.0, pair_r.size.x - 6.0, 1.0), Color("#FFFDF5"), true)

	# 2. Resident Avatar Slots (1..8)
	for i in range(slot_count):
		var cid := _slot_cids[i]
		var r := _slot_rects[i]
		var is_held := (cid == held_cid)
		var is_helper := (cid == helper_cid)
		var is_pair_top := pair_active and i == _pair_top_idx
		var is_pair_bot := pair_active and i == _pair_top_idx + 1
		var is_pop_tgt := (is_popover_open() and cid == _popover_cid)
		var is_hov := (cid == _hovered_cid) or is_pop_tgt
		var is_prs := (cid == _pressed_cid)
		var sink := 1.0 if is_prs else 0.0

		var bg_c := M.COL_SCREEN
		var bd_c := M.COL_LINE
		var hi_c := M.COL_KEY_HI
		if is_held:
			bg_c = Color("#E7F9EC") if is_hov else Color("#DDF2E3")
			bd_c = Color("#3D8A56") if is_hov else M.COL_ON_SIDE
			hi_c = Color("#F3FFF6")
		elif is_helper:
			bg_c = Color("#FFF8E8") if is_hov else Color("#FFF2D9")
			bd_c = Color("#B56522") if is_hov else Color("#C97B35")
			hi_c = Color("#FFFBF0")
		elif is_hov:
			bg_c = Color("#FFFDF7")
			bd_c = Color("#7D5642")

		var face_r := Rect2(r.position.x, r.position.y + sink, r.size.x, r.size.y - 1.0)
		var portrait_face_r := face_r
		if is_pair_top:
			# Top half of interlocked dual-slot: rounded top corners, flat bottom edge flush on seam_y
			face_r = Rect2(r.position.x, r.position.y + sink, r.size.x, r.size.y - sink)
			portrait_face_r = Rect2(r.position.x, r.position.y + sink, r.size.x, r.size.y - 1.0)
			M._draw_round_box(self, face_r, bg_c, bd_c, 1, 5)
			var flat_h := 3.0
			var flat_y := r.end.y - flat_h
			draw_rect(Rect2(face_r.position.x + 1.0, flat_y, face_r.size.x - 2.0, flat_h), bg_c, true)
			draw_rect(Rect2(face_r.position.x, flat_y, 1.0, flat_h), bd_c, true)
			draw_rect(Rect2(face_r.end.x - 1.0, flat_y, 1.0, flat_h), bd_c, true)
			if not is_prs and face_r.size.x >= 10.0:
				draw_rect(Rect2(face_r.position.x + 2.0, face_r.position.y + 1.0, face_r.size.x - 4.0, 1.0), hi_c, true)
			var top_ring_c := M.COL_ON_SIDE
			M._draw_round_box(self, face_r.grow(-1.0), Color(0, 0, 0, 0), top_ring_c, 1, 4)
			draw_rect(Rect2(face_r.position.x + 2.0, r.end.y - 3.0, face_r.size.x - 4.0, 2.0), bg_c, true)
			draw_rect(Rect2(face_r.position.x + 1.0, r.end.y - 3.0, 1.0, 2.0), top_ring_c, true)
			draw_rect(Rect2(face_r.end.x - 2.0, r.end.y - 3.0, 1.0, 2.0), top_ring_c, true)
			draw_rect(Rect2(face_r.position.x, r.end.y - 1.0, face_r.size.x, 1.0), bd_c, true)
		elif is_pair_bot:
			# Bottom half of interlocked dual-slot: flat top edge flush on seam_y + 1, rounded bottom corners + skirt
			var skirt_b := Rect2(r.position.x, r.position.y + 1.0, r.size.x, r.size.y - 1.0)
			M._draw_round_box(self, skirt_b, Color("#C6B292"), Color(0, 0, 0, 0), 0, 5)
			face_r = Rect2(r.position.x, r.position.y + sink, r.size.x, r.size.y - 1.0)
			portrait_face_r = face_r
			M._draw_round_box(self, face_r, bg_c, bd_c, 1, 5)
			var flat_h2 := 3.0
			var top_y2 := face_r.position.y
			draw_rect(Rect2(face_r.position.x + 1.0, top_y2, face_r.size.x - 2.0, flat_h2), bg_c, true)
			draw_rect(Rect2(face_r.position.x, top_y2, 1.0, flat_h2), bd_c, true)
			draw_rect(Rect2(face_r.end.x - 1.0, top_y2, 1.0, flat_h2), bd_c, true)
			var bot_ring_c := M.COL_HOT if is_pop_tgt else Color("#E28B44")
			M._draw_round_box(self, face_r.grow(-1.0), Color(0, 0, 0, 0), bot_ring_c, 1, 4)
			draw_rect(Rect2(face_r.position.x + 2.0, top_y2 + 1.0, face_r.size.x - 4.0, 2.0), bg_c, true)
			draw_rect(Rect2(face_r.position.x + 1.0, top_y2 + 1.0, 1.0, 2.0), bot_ring_c, true)
			draw_rect(Rect2(face_r.end.x - 2.0, top_y2 + 1.0, 1.0, 2.0), bot_ring_c, true)
			draw_rect(Rect2(face_r.position.x, top_y2, face_r.size.x, 1.0), bd_c, true)
			if not is_prs and face_r.size.x >= 10.0:
				draw_rect(Rect2(face_r.position.x + 2.0, top_y2 + 1.0, face_r.size.x - 4.0, 1.0), hi_c, true)
		else:
			# Tactile 1px skirt + rounded slot face (strict scale = 1.0, press sinks +1 uipx)
			var skirt_r := Rect2(r.position.x, r.position.y + 1.0, r.size.x, r.size.y)
			M._draw_round_box(self, skirt_r, M.COL_KEY_SIDE, Color(0, 0, 0, 0), 0, 5)
			M._draw_round_box(self, face_r, bg_c, bd_c, 1, 5)
			if not is_prs and face_r.size.x >= 10.0:
				draw_rect(Rect2(face_r.position.x + 2.0, face_r.position.y + 1.0, face_r.size.x - 4.0, 1.0), hi_c, true)
			if is_held or is_helper or is_pop_tgt:
				var ring_c := M.COL_ON_SIDE if is_held else (Color("#E28B44") if is_helper else M.COL_HOT)
				M._draw_round_box(self, face_r.grow(-1.0), Color(0, 0, 0, 0), ring_c, 1, 4)

		# Real 14.5-deg micro-turned pure-head resident portrait baked 1:1 to exact slot uipx!
		# Built-in 1px transparent outer ring sits inside the 1px border/ring cleanly with zero fractional downscale.
		var pad_p := 1.0
		var inner_r := Rect2(portrait_face_r.position.x + pad_p, portrait_face_r.position.y + pad_p, maxf(8.0, portrait_face_r.size.x - pad_p * 2.0), maxf(8.0, portrait_face_r.size.y - pad_p * 2.0))
		var target_side := clampi(int(floorf(minf(inner_r.size.x, inner_r.size.y))), 18, 56)
		var tex := get_resident_portrait(cid, target_side)
		if tex != null:
			var tsz := tex.get_size()
			var dw := tsz.x
			var dh := tsz.y
			if dw > inner_r.size.x or dh > inner_r.size.y:
				var sc := minf(inner_r.size.x / maxf(1.0, dw), inner_r.size.y / maxf(1.0, dh))
				dw = maxf(8.0, roundf(dw * sc))
				dh = maxf(8.0, roundf(dh * sc))
			var dx := floorf(inner_r.position.x + (inner_r.size.x - dw) * 0.5)
			var dy := floorf(inner_r.position.y + (inner_r.size.y - dh) * 0.5)
			draw_texture_rect(tex, Rect2(dx, dy, dw, dh), false, Color(1.0, 1.0, 1.0, alpha))

		# Controlled resident glowing green LED (top-left corner)
		if is_held:
			M.draw_led(self, Vector2(roundf(face_r.position.x + 2.0), roundf(face_r.position.y + 2.0)), true)

		# Companion / Helper distinct badge (bottom-right corner: warm coral-amber emblem with crisp 5x5 star)
		if is_helper:
			var bsz := 10.0 if r.size.x < 28.0 else 11.0
			var br := Rect2(roundf(face_r.end.x - bsz + 1.0), roundf(face_r.end.y - bsz + 1.0), bsz, bsz)
			M._draw_round_box(self, br, M.COL_HOT, Color("#6D3520"), 1, 3)
			var cx := roundf(br.position.x + (bsz - 1.0) * 0.5)
			var cy := roundf(br.position.y + (bsz - 1.0) * 0.5)
			var star_c := Color("#FFFDF5")
			draw_rect(Rect2(cx, cy - 2.0, 1.0, 5.0), star_c, true)
			draw_rect(Rect2(cx - 2.0, cy, 5.0, 1.0), star_c, true)
			draw_rect(Rect2(cx - 1.0, cy - 1.0, 3.0, 3.0), Color("#FFF3C8"), true)

	# 2b. Interlocking puzzle tongue + side clasps across the shared seam
	if pair_active:
		_draw_pair_interlock_clasp(_slot_rects[_pair_top_idx], _slot_rects[_pair_top_idx + 1], pair_r)

	# 3. Compact 2-Option Action Popover (ONLY when controlling A and clicking another resident B)
	if is_popover_open():
		M.draw_chassis(self, _popover_rect, true, M.COL_PANEL)
		var pad := 6.0
		var disp_p := _get_resident_display_name(_popover_cid)
		var is_hp := (_popover_cid == helper_cid)
		var hdr_y := _popover_rect.position.y + pad
		var hdr_h := 16.0
		var avail_name_w := _popover_rect.size.x - pad * 2.0
		if is_hp:
			var tag_w := roundf(M.measure_text_px("结伴", 12) + 10.0)
			var tag_r := Rect2(roundf(_popover_rect.end.x - pad - tag_w), roundf(hdr_y + 1.0), tag_w, 14.0)
			M._draw_round_box(self, tag_r, Color("#FFF2DE"), Color("#D48A3B"), 1, 4)
			M.draw_text(self, f, Vector2(tag_r.position.x, M.text_baseline_y(tag_r.position.y, tag_r.size.y, 12)), "结伴", HORIZONTAL_ALIGNMENT_CENTER, tag_r.size.x, 12, Color("#8C4D16"))
			avail_name_w = maxf(24.0, tag_r.position.x - (_popover_rect.position.x + pad) - 4.0)
		var fit_nm := M.fit_text_px(disp_p, avail_name_w, 12)
		M.draw_text(self, f, Vector2(roundf(_popover_rect.position.x + pad), M.text_baseline_y(hdr_y, hdr_h, 12)), fit_nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		for b in _popover_btns:
			var bid := String(b.get("id", ""))
			var br: Rect2 = b.get("rect", Rect2()) as Rect2
			var ic := String(b.get("icon", ""))
			var lbl := String(b.get("label", ""))
			var tn := String(b.get("tone", "normal"))
			M.draw_icon_keycap(self, br, ic, lbl, tn, bid == _pressed_pop_id, bid == _hovered_pop_id)

	# 4. Warm Pixel Hover Chip (left of hovered avatar when popover is closed, zero OS tooltip_text!)
	elif _hover_chip_ready and not _hovered_cid.is_empty():
		var hi := _slot_cids.find(_hovered_cid)
		if hi >= 0 and hi < _slot_rects.size():
			var ar := _slot_rects[hi]
			var nm := _get_resident_display_name(_hovered_cid)
			var chip_lbl := nm
			if _hovered_cid == held_cid:
				chip_lbl = "%s · 操控中" % nm
			elif _hovered_cid == helper_cid:
				chip_lbl = "%s · 结伴中" % nm
			var tw := roundf(M.measure_text_px(chip_lbl, 12) + 14.0)
			var th := 22.0
			var hx := roundf(maxf(8.0, _rail_rect.position.x - 6.0 - tw))
			var hy := roundf(clampf(ar.get_center().y - th * 0.5, 8.0, maxf(8.0, size.y - 8.0 - th)))
			M.draw_key_hint_box(self, Rect2(hx, hy, tw, th), chip_lbl)
