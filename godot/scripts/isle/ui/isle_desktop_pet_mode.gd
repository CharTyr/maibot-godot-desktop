extends CanvasLayer
class_name IsleDesktopPetMode
## Official in-session Desktop Pet Mode (桌面陪伴) for MaiValley Isle.
## - Transforms the host window at runtime into a transparent, borderless, always-on-top companion window
##   with alpha-accurate mouse passthrough, smooth multi-monitor dragging, discrete scaling, click feedback,
##   and unmistakable return controls (hover pill bar + right-click mini menu + Escape key).
## - Renders ONLY the live protagonist via an isolated transparent SubViewport hosting a read-only visual
##   mirror of ValleyResidentActor (reusing VoxelActorRig, IsleVoxelToolForge & ValleyPetPresenter).
## - Suspends island 3D & UI SubViewport rendering and blocks player world input while keeping the single
##   authoritative IsleKernel simulation, clock, day rollover, crops/houses, both residents' autonomous life,
##   external Agent gateway/look, and deferred autosave continuously alive.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const ToyboxSfx = preload("res://scripts/valley_toybox_sfx.gd")
const ActorScript = preload("res://scripts/valley_resident_actor.gd")
const PetStateScript = preload("res://scripts/valley_pet_state.gd")
const PetPresenterScript = preload("res://scripts/valley_pet_presenter.gd")
const ChatLayout = preload("res://scripts/isle/ui/isle_companion_chat_layout.gd")
const IsleScrollbarDragScript = preload("res://scripts/isle/ui/isle_scrollbar_drag.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")

signal mode_entered()
signal mode_exited()

const BASE_SIZES: Array[Vector2i] = [
	Vector2i(180, 204),
	Vector2i(192, 244),
	Vector2i(240, 308),
	Vector2i(348, 444),
	Vector2i(464, 592),
	Vector2i(520, 660),
]
const DEFAULT_ZOOM_INDEX: int = 3
const PET_PX_PER_M_PRESETS: Array[float] = [16.0, 24.0, 32.0, 32.0, 32.0, 32.0]
const PET_PIXEL_SCALES: Array[int] = [2, 2, 2, 3, 4, 5]
const PET_MIN_ACTIVE_WORLD_W: float = 3.20
const PET_MIN_ACTIVE_WORLD_H: float = 4.05
const PET_POST_SHADER_PATH := "res://shaders/desktop_pet_pixel_post.gdshader"
const PET_UPSCALE_SHADER_PATH := "res://shaders/desktop_pet_pixel_upscale.gdshader"
const DRAG_THRESHOLD_PX: float = 5.0
const INTRO_BAR_HOLD_SEC: float = 2.8
const PASSTHROUGH_REFRESH_SEC: float = 0.28
const PET_MAX_FPS: int = 30
const PET_IDLE_MAX_FPS: int = 12
const PET_IDLE_HOLD_SEC: float = 1.8
const CHAT_DRAWER_BASE_W: int = 276
const CHAT_DRAWER_PAD_RIGHT: int = 12
const TOOLBAR_ENTER_DUR_S: float = 0.135
const TOOLBAR_EXIT_DUR_S: float = 0.110
const MENU_ENTER_DUR_S: float = 0.125
const MENU_EXIT_DUR_S: float = 0.090
const CHAT_ENTER_DUR_S: float = 0.155
const CHAT_EXIT_DUR_S: float = 0.110
const KINSOKU_HEAD_FORBIDDEN: String = "。，！？、：；》）」』】”’…—～·.,!?;:)]}"
const KINSOKU_TAIL_FORBIDDEN: String = "「『（【《“‘([{"

var kernel: Node = null
var game: Node = null
var is_active: bool = false
var pet_resident_id: String = "clover"
var allow_headless_sim_for_test: bool = false
var pixelation_enabled: bool = true
var outline_enabled: bool = true
var zoom_index: int = DEFAULT_ZOOM_INDEX
var pet_px_per_m: float = PET_PX_PER_M_PRESETS[DEFAULT_ZOOM_INDEX]
var pet_pixel_scale: int = PET_PIXEL_SCALES[DEFAULT_ZOOM_INDEX]
var pet_phys_pixel_scale: int = PET_PIXEL_SCALES[DEFAULT_ZOOM_INDEX]
var last_click_feedback_count: int = 0
var last_click_emote: String = ""
var last_passthrough_polygon: PackedVector2Array = PackedVector2Array()
var last_saved_window_state: Dictionary = {}
var current_pet_max_fps: int = PET_MAX_FPS
var last_trimmed_modals_count: int = 0
var last_trimmed_thumbs_count: int = 0

var _idle_throttle_acc: float = 0.0
var _transitioning: bool = false
var _pending_fullscreen_apply: bool = false
var _windowed_timeout: float = 0.0
var _pending_pet_sz: Vector2i = Vector2i.ZERO
var _pending_pet_pos: Vector2i = Vector2i.ZERO
var _saved_win: Dictionary = {}
var _has_remembered_pet_pos: bool = false
var _remembered_pet_pos: Vector2i = Vector2i.ZERO
var _screen_scale_i: int = 1
var _ui_scale_f: float = 1.0

var _pet_viewport: SubViewport = null
var _pet_cam: Camera3D = null
var _pet_post_quad: MeshInstance3D = null
var _pet_post_mat: ShaderMaterial = null
var _pet_sun: DirectionalLight3D = null
var _mirror_actor: ValleyResidentActor = null
var _standby_source_actor: ValleyResidentActor = null
var _standby_bake_sig: String = ""
var _stage_rect: TextureRect = null
var _stage_mat: ShaderMaterial = null
var _pet_trim_uv: Vector2 = Vector2.ZERO
var _pet_span_uv: Vector2 = Vector2.ONE
var _overlay_ctrl: Control = null
var _toolbar_layer: Control = null
var _chat_layer: Control = null
var _menu_layer: Control = null
var _toolbar_vis_t: float = 0.0
var _menu_vis_t: float = 0.0
var _chat_vis_t: float = 0.0
var _chat_composer_base_pos: Vector2 = Vector2.ZERO
var _chat_shrink_pending: bool = false
var _pet_presenter = PetPresenterScript.new()

# Drag, hover, click & zoom state
var _lmb_down: bool = false
var _dragging: bool = false
var _drag_down_mouse: Vector2i = Vector2i.ZERO
var _drag_start_win_pos: Vector2i = Vector2i.ZERO
var _drag_weight: float = 0.0
var _drag_clock: float = 0.0
var _hover_inside: bool = false
var _intro_bar_ttl: float = 0.0
var _toolbar_visible: bool = false
var _menu_open: bool = false
var _menu_anchor_ui: Vector2 = Vector2.ZERO
var _kstate: M.KeycapState = M.KeycapState.new()

# Local desktop-only click feedback (never mutates island player_actor or interrupts hero_life)
var _local_hop_timer: float = 0.0
var _local_hop_dur: float = 0.24
var _local_blink_timer: float = 0.0
var _local_bubble_emote: String = ""
var _local_bubble_ttl: float = 0.0
var _local_click_combo: int = 0
var _local_last_click_ms: int = 0

# Dynamic camera framing + passthrough refresh state
var _cam_cur_size: float = 3.65
var _cam_cur_y: float = 1.18
var _cam_cur_pitch: float = -12.0
var _passthrough_dirty: bool = false
var _passthrough_wait_frames: int = 0
var _passthrough_acc: float = 0.0
var _last_pose_sig: int = 0
var _last_bubble_sig: String = ""
var _last_mirror_char_rect: Rect2 = Rect2()
var _toolbar_rect_ui: Rect2 = Rect2()
var _btn_return_ui: Rect2 = Rect2()
var _btn_zoom_out_ui: Rect2 = Rect2()
var _btn_zoom_in_ui: Rect2 = Rect2()
var _menu_rect_ui: Rect2 = Rect2()
var _menu_items_ui: Array[Dictionary] = []
var _last_bubble_rect_ui: Rect2 = Rect2()

# Lightweight floating desktop chat drawer (shares single IsleMaiBotCompanion session with Island!)
var _compact_pet_sz: Vector2i = Vector2i.ZERO
var _chat_open: bool = false
var _chat_composer: LineEdit = null
var _chat_rect_ui: Rect2 = Rect2()
var _chat_close_rect_ui: Rect2 = Rect2()
var _chat_settings_rect_ui: Rect2 = Rect2()
var _chat_bind_rect_ui: Rect2 = Rect2()
var _chat_log_rect_ui: Rect2 = Rect2()
var _chat_composer_rect_ui: Rect2 = Rect2()
var _chat_screen_rect_ui: Rect2 = Rect2()
var _chat_apps_rect_ui: Rect2 = Rect2()
var _chat_send_rect_ui: Rect2 = Rect2()
var _chat_layout := ChatLayout.new(true)
var _chat_scroll_offset: float = 0.0
var _chat_max_scroll: float = 0.0
var _chat_stick_to_bottom: bool = true
var _chat_sb_track_ui: Rect2 = Rect2()
var _chat_sb_thumb_ui: Rect2 = Rect2()
var _chat_sb_dragging: bool = false
var _chat_sb_drag_grab_y: float = 0.0
var _chat_sb_drag: IsleScrollbarDragScript = IsleScrollbarDragScript.new()
var _chat_moment_hits_ui: Array[Dictionary] = []
var _chat_feedback_text: String = ""
var _companion_bound: Variant = null
var _confirm_rect_ui: Rect2 = Rect2()
var _confirm_close_rect_ui: Rect2 = Rect2()
var _confirm_preview_rect_ui: Rect2 = Rect2()
var _confirm_cancel_rect_ui: Rect2 = Rect2()
var _confirm_approve_rect_ui: Rect2 = Rect2()
var _confirm_tex: ImageTexture = null
var _confirm_sig: String = ""
var _confirm_tick_acc: float = 0.0

var _magnify_accum: float = 0.0
var _last_magnify_ms: int = 0
var _pan_zoom_accum: float = 0.0
var _last_pan_ms: int = 0


static func is_platform_supported(p_allow_headless_sim: bool = false) -> bool:
	if OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios"):
		return false
	if DisplayServer.get_name() == "headless":
		return p_allow_headless_sim
	return DisplayServer.is_window_transparency_available()


func _queue_chrome_layers_redraw() -> void:
	if _toolbar_layer != null and _toolbar_layer.visible:
		_toolbar_layer.queue_redraw()
	if _chat_layer != null and _chat_layer.visible:
		_chat_layer.queue_redraw()
	if _menu_layer != null and _menu_layer.visible:
		_menu_layer.queue_redraw()


func _queue_overlay_redraw() -> void:
	if _overlay_ctrl != null:
		_overlay_ctrl.queue_redraw()
	_queue_chrome_layers_redraw()


func _sync_chrome_layers() -> void:
	var reduced := IsleMotionScript.is_reduced_motion()
	var k_tb := clampf(IsleMotionScript.ease_out_ui(_toolbar_vis_t), 0.0, 1.0)
	if _toolbar_layer != null:
		_toolbar_layer.visible = is_active and (_toolbar_vis_t > 0.02) and _toolbar_rect_ui.has_area()
		_toolbar_layer.modulate = Color(1.0, 1.0, 1.0, k_tb)

	var k_mn := clampf(IsleMotionScript.ease_out_ui(_menu_vis_t), 0.0, 1.0)
	if _menu_layer != null:
		_menu_layer.visible = is_active and (_menu_vis_t > 0.02) and _menu_rect_ui.has_area()
		_menu_layer.modulate = Color(1.0, 1.0, 1.0, k_mn)

	var k_ch := clampf(IsleMotionScript.ease_out_ui(_chat_vis_t), 0.0, 1.0)
	var dx_ch := 0.0 if reduced else roundf((1.0 - k_ch) * -6.0)
	var has_cf := _has_desktop_confirm() and _confirm_rect_ui.has_area()
	var has_ch_area := has_cf or _chat_rect_ui.has_area()
	if _chat_layer != null:
		_chat_layer.visible = is_active and (_chat_vis_t > 0.02) and has_ch_area
		_chat_layer.modulate = Color(1.0, 1.0, 1.0, k_ch)
	if _chat_composer != null:
		var show_comp := is_active and _chat_open and not _has_desktop_confirm()
		_chat_composer.visible = show_comp
		if show_comp:
			_chat_composer.position = Vector2(roundf(_chat_composer_base_pos.x + dx_ch * _ui_scale_f), _chat_composer_base_pos.y)
			_chat_composer.modulate = Color(1.0, 1.0, 1.0, k_ch)
		else:
			_chat_composer.modulate = Color(1.0, 1.0, 1.0, 1.0)


func _clear_chat_layout_rects() -> void:
	_chat_rect_ui = Rect2()
	_chat_close_rect_ui = Rect2()
	_chat_settings_rect_ui = Rect2()
	_chat_bind_rect_ui = Rect2()
	_chat_log_rect_ui = Rect2()
	_chat_composer_rect_ui = Rect2()
	_chat_screen_rect_ui = Rect2()
	_chat_apps_rect_ui = Rect2()
	_chat_send_rect_ui = Rect2()
	_chat_sb_track_ui = Rect2()
	_chat_sb_thumb_ui = Rect2()
	_chat_sb_dragging = false
	_chat_sb_drag.clear_geometry()


func _free_standby_source_actor() -> void:
	if _standby_source_actor != null and is_instance_valid(_standby_source_actor):
		var pn: Node3D = _standby_source_actor.equipped_prop_node
		_standby_source_actor.equipped_prop_node = null
		if pn != null and is_instance_valid(pn):
			if pn.get_parent() != null:
				pn.get_parent().remove_child(pn)
			if pn.is_inside_tree():
				pn.queue_free()
			else:
				pn.free()
		if _standby_source_actor.get_parent() != null:
			_standby_source_actor.get_parent().remove_child(_standby_source_actor)
		if _standby_source_actor.is_inside_tree():
			_standby_source_actor.queue_free()
		else:
			_standby_source_actor.free()
	_standby_source_actor = null
	_standby_bake_sig = ""


func _exit_tree() -> void:
	_free_standby_source_actor()


func _playable_resident_ids() -> Array[String]:
	var out: Array[String] = []
	if kernel != null and is_instance_valid(kernel):
		var raw: Variant = null
		if kernel.has_method("list_playable_residents"):
			raw = kernel.call("list_playable_residents")
		elif kernel.has_method("list_resident_ids"):
			raw = kernel.call("list_resident_ids")
		if raw is Array:
			for v in (raw as Array):
				var s := String(v).strip_edges().to_lower()
				if not s.is_empty() and not out.has(s):
					out.append(s)
	if out.is_empty():
		out.append("clover")
	return out


func _is_playable_resident(cid: String) -> bool:
	var clean := cid.strip_edges().to_lower()
	if clean.is_empty():
		return false
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("is_playable_resident"):
		return bool(kernel.call("is_playable_resident", clean))
	return _playable_resident_ids().has(clean)


func get_pet_resident_name() -> String:
	var clean := pet_resident_id.strip_edges().to_lower()
	if clean.is_empty():
		clean = "clover"
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("get_resident_display_name"):
		var dn := String(kernel.call("get_resident_display_name", clean)).strip_edges()
		if not dn.is_empty():
			return dn
	var onb: Variant = kernel.get("onboarding") if (kernel != null and is_instance_valid(kernel)) else null
	if clean == "clover" and onb != null:
		var pn := String(onb.get("player_name")).strip_edges()
		if not pn.is_empty():
			return pn
	return "麦麦" if clean == "clover" else clean


func _is_companion_bound_to_pet() -> bool:
	var comp: Variant = _get_companion()
	if comp == null:
		return false
	return String(comp.get("bound_resident_id")).strip_edges().to_lower() == pet_resident_id


func _cycle_companion_bound_resident() -> Dictionary:
	var comp: Variant = _get_companion()
	if comp == null or not comp.has_method("set_bound_resident"):
		return {"ok": false, "reason": "no_companion"}
	var ids := _playable_resident_ids()
	if ids.size() <= 1:
		return {"ok": false, "reason": "single_resident"}
	var cur := String(comp.get("bound_resident_id")).strip_edges().to_lower()
	var idx := ids.find(cur)
	var next_cid := ids[posmod((idx if idx >= 0 else 0) + 1, ids.size())]
	comp.call("set_bound_resident", next_cid)
	_chat_feedback_text = ""
	_chat_layout.invalidate()
	_chat_stick_to_bottom = true
	_chat_scroll_offset = 1e9
	_compute_control_layout()
	ValleyPocketUiTheme.play_sfx("tab", self)
	_queue_overlay_redraw()
	return {"ok": true, "bound_resident_id": String(comp.get("bound_resident_id"))}


func set_pet_resident(cid: String) -> Dictionary:
	## Switches ONLY who Desktop Pet visually mirrors — NEVER mutates `controlled_cid` or `maibot_companion.bound_resident_id`!
	var clean := cid.strip_edges().to_lower()
	if not _is_playable_resident(clean):
		return {"ok": false, "reason": "unknown_resident"}
	pet_resident_id = clean
	_standby_bake_sig = ""
	_last_bubble_sig = ""
	_local_bubble_emote = ""
	_local_bubble_ttl = 0.0
	_local_hop_timer = 0.0
	if is_active:
		var root_win := _get_root_window()
		if root_win != null:
			var pet_title := get_pet_resident_name().strip_edges()
			root_win.title = pet_title if not pet_title.is_empty() else "MaiValley"
		var src := _resolve_pet_source_actor(true)
		var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
		if _mirror_actor != null and is_instance_valid(_mirror_actor):
			_mirror_actor.char_id = pet_resident_id
			_mirror_actor._mirrored_appearance_rev = -1
			if src != null and is_instance_valid(src):
				_mirror_actor.sync_desktop_pet_mirror_from(
					src, 0.0, cat,
					PetStateScript.State.DRAGGING if _drag_weight > 0.001 else PetStateScript.State.IDLE,
					_drag_weight, _drag_clock, _local_hop_timer, _local_hop_dur,
					_local_blink_timer > 0.0, _cam_cur_pitch, true, pixelation_enabled
				)
		_update_pet_camera(0.0, true)
		_request_passthrough_refresh(2)
		_queue_overlay_redraw()
	return {"ok": true, "pet_resident_id": pet_resident_id, "pet_resident_name": get_pet_resident_name()}


func cycle_pet_resident(step: int = 1) -> Dictionary:
	var ids := _playable_resident_ids()
	if ids.is_empty():
		return {"ok": false, "reason": "no_residents"}
	var cur_i := ids.find(pet_resident_id)
	var next_cid := ids[posmod((cur_i if cur_i >= 0 else 0) + step, ids.size())]
	return set_pet_resident(next_cid)


func _tool_prop_id_for_resident(cid: String) -> String:
	if kernel == null or not is_instance_valid(kernel):
		return ""
	var pk: Variant = kernel.call("get_resident_pockets", cid) if kernel.has_method("get_resident_pockets") else (kernel.get("pockets") if cid == "clover" else null)
	if pk == null:
		return ""
	var eq_slot := int(pk.get("equipped_slot"))
	if eq_slot < 0 or not pk.has_method("get_slot"):
		return ""
	var slot_d: Dictionary = pk.call("get_slot", eq_slot) as Dictionary
	if slot_d.is_empty():
		return ""
	var db_v: Variant = kernel.get("db")
	return IsleItemModelForgeScript.resolve_handheld_prop_id_for_slot(slot_d, db_v)


func _sync_standby_source_actor(force_rebake: bool = false) -> ValleyResidentActor:
	if _standby_source_actor == null or not is_instance_valid(_standby_source_actor):
		_standby_source_actor = ActorScript.new()
		_standby_source_actor.name = "DesktopPetStandbySource"
		_standby_bake_sig = ""
	var cid := pet_resident_id
	_standby_source_actor.char_id = cid
	var cl: Variant = kernel.call("get_resident_closet", cid) if (kernel != null and kernel.has_method("get_resident_closet")) else null
	var des: Variant = kernel.call("get_main_module", "designs") if (kernel != null and kernel.has_method("get_main_module")) else (kernel.get("designs") if kernel != null else null)
	var base: Dictionary = (kernel.call("_get_player_base_recipe") as Dictionary) if (cid == "clover" and kernel != null and kernel.has_method("_get_player_base_recipe")) else (kernel.call("get_resident_recipe", cid) as Dictionary if (kernel != null and kernel.has_method("get_resident_recipe")) else {})
	var disp_nm := get_pet_resident_name()
	var cl_sig := JSON.stringify(cl.to_dict()) if (cl != null and cl.has_method("to_dict")) else ""
	var des_rev := int(des.get("revision")) if (des != null and des.get("revision") != null) else 0
	var bsig := "%s|%s|%s|%s|%d" % [cid, disp_nm, JSON.stringify(base), cl_sig, des_rev]
	if force_rebake or bsig != _standby_bake_sig:
		if kernel != null and kernel.has_method("bake_resident_appearance_onto_actor"):
			if bool(kernel.call("bake_resident_appearance_onto_actor", _standby_source_actor, cid)):
				_standby_bake_sig = bsig

	var iw: Variant = kernel.get("indoor_world") if kernel != null else null
	var in_iw := iw != null and bool(iw.call("is_indoors", cid))
	var aut: Variant = kernel.get("autonomy") if kernel != null else null
	var body: Variant = kernel.call("get_resident_body", cid) if (kernel != null and kernel.has_method("get_resident_body")) else null
	var vil: Variant = kernel.call("get_main_module", "villagers") if (kernel != null and kernel.has_method("get_main_module")) else (kernel.get("villagers") if kernel != null else null)
	var body_mode := String(body.get("mode")) if body != null else (String(vil.life.mode) if (cid == "clover" and vil != null and vil.get("life") != null) else "awake")
	var next_state: int = ActorScript.State.STANDING
	var next_posture := ""
	var resting_bed := false
	var next_prop := ""
	var next_hand_side: int = -1 if int(_standby_source_actor.character_spec.get("hand_side", 1)) < 0 else 1
	var next_paint_ramp := ""
	var next_bubble: Dictionary = {}

	if in_iw:
		var prec: Dictionary = iw.call("get_presence", cid) as Dictionary
		var act_s := String(prec.get("activity", "")).strip_edges().to_lower()
		var seat_v: Variant = prec.get("seat", {})
		var seat_d: Dictionary = (seat_v as Dictionary) if (seat_v is Dictionary) else {}
		var wpath_v: Variant = prec.get("waypoints", prec.get("walk_path", []))
		var wp_idx_i := int(prec.get("wp_idx", 0))
		var is_walking := (wpath_v is Array) and wp_idx_i < (wpath_v as Array).size()
		var seat_is_bed := String(seat_d.get("kind", "")).to_lower() == "bed" or String(seat_d.get("furniture_kind", "")).to_lower() == "bed"
		resting_bed = (act_s in ["sleep", "rest"]) or (body_mode in ["sleep", "rest"]) or seat_is_bed
		var is_reading := (act_s == "read") or (act_s == "reading")
		var is_seated := resting_bed or (not seat_d.is_empty()) or (act_s in ["sit", "sitting", "read", "reading"])
		if is_seated:
			next_state = ActorScript.State.SITTING
		elif is_walking:
			next_state = ActorScript.State.WALKING
		else:
			next_state = ActorScript.State.STANDING
		if resting_bed:
			next_posture = "napping"
		elif is_reading:
			next_posture = "reading"
		next_prop = "book" if is_reading else ""
		var bub_v: Variant = prec.get("bubble", {})
		if bub_v is Dictionary and not (bub_v as Dictionary).is_empty():
			next_bubble = (bub_v as Dictionary).duplicate(true)
	else:
		var cabin_sleep: bool = aut != null and aut.has_method("is_partner_sleeping_in_cabin") and bool(aut.call("is_partner_sleeping_in_cabin", cid))
		var in_cabin: bool = aut != null and aut.has_method("is_partner_in_cabin") and bool(aut.call("is_partner_in_cabin", cid))
		if cabin_sleep or body_mode in ["sleep", "rest"]:
			next_state = ActorScript.State.SITTING
			next_posture = "napping"
			resting_bed = true
			next_prop = ""
		elif in_cabin:
			next_state = ActorScript.State.STANDING
			next_prop = ""
		else:
			var pc_v: Variant = kernel.get("player_controller") if kernel != null else null
			var moving_out: bool = pc_v != null and pc_v.has_method("is_resident_moving") and bool(pc_v.call("is_resident_moving", cid))
			var sb_act: ValleyResidentActor = null
			if kernel != null and kernel.has_method("get_stay_behind_actor"):
				var sb_raw: Variant = kernel.call("get_stay_behind_actor", cid)
				if sb_raw is ValleyResidentActor and is_instance_valid(sb_raw):
					sb_act = sb_raw as ValleyResidentActor
			next_prop = _tool_prop_id_for_resident(cid)
			if sb_act != null:
				moving_out = moving_out or sb_act.state == ActorScript.State.WALKING or sb_act._driven_moving or sb_act._voxel_moving_now
				_standby_source_actor._voxel_stride_phase = sb_act._voxel_stride_phase
				_standby_source_actor._voxel_run_ratio = sb_act._voxel_run_ratio
				_standby_source_actor._heading = sb_act._heading
				_standby_source_actor._walk_facing_back = sb_act._walk_facing_back
				if sb_act.prop_hand_side != 0:
					next_hand_side = 1 if sb_act.prop_hand_side > 0 else -1
				if sb_act.equipped_prop_id == next_prop:
					next_paint_ramp = sb_act.equipped_prop_paint_ramp
				if not sb_act.active_bubble_info.is_empty():
					next_bubble = sb_act.active_bubble_info.duplicate(true)
			next_state = ActorScript.State.WALKING if moving_out else ActorScript.State.STANDING

	_standby_source_actor.state = next_state
	_standby_source_actor._driven_moving = (next_state == ActorScript.State.WALKING)
	_standby_source_actor._voxel_moving_now = (next_state == ActorScript.State.WALKING)
	_standby_source_actor.active_activity_posture = next_posture
	_standby_source_actor.set_meta("resting_on_bed", resting_bed)
	# Never build 3D prop nodes on the off-tree standby actor (prop_socket == null);
	# _mirror_actor.sync_desktop_pet_mirror_from() only reads equipped_prop_id, prop_hand_side & equipped_prop_paint_ramp.
	if _standby_source_actor.equipped_prop_node != null and is_instance_valid(_standby_source_actor.equipped_prop_node):
		var old_pn := _standby_source_actor.equipped_prop_node
		_standby_source_actor.equipped_prop_node = null
		if old_pn.get_parent() != null:
			old_pn.get_parent().remove_child(old_pn)
		if old_pn.is_inside_tree():
			old_pn.queue_free()
		else:
			old_pn.free()
	_standby_source_actor.equipped_prop_id = next_prop
	_standby_source_actor.held_item_id = ""
	_standby_source_actor.prop_hand_side = next_hand_side
	_standby_source_actor.equipped_prop_paint_ramp = next_paint_ramp
	_standby_source_actor.active_bubble_info = next_bubble
	return _standby_source_actor


func _resolve_pet_source_actor(force_rebake: bool = false) -> ValleyResidentActor:
	if kernel == null or not is_instance_valid(kernel):
		_free_standby_source_actor()
		return null
	var cid := pet_resident_id.strip_edges().to_lower()
	if cid.is_empty() or not _is_playable_resident(cid):
		cid = "clover"
		pet_resident_id = "clover"

	var is_away: bool = (kernel.has_method("is_on_harbor") and bool(kernel.call("is_on_harbor"))) or (kernel.has_method("is_visiting_home") and bool(kernel.call("is_visiting_home")))
	var is_traveler: bool = is_away and (kernel.has_method("is_traveling_resident") and bool(kernel.call("is_traveling_resident", cid)))
	var pa: ValleyResidentActor = kernel.get("player_actor") as ValleyResidentActor
	if is_traveler and pa != null and is_instance_valid(pa):
		_free_standby_source_actor()
		return pa

	var iw: Variant = kernel.get("indoor_world")
	var stage: Variant = kernel.get("_interior_stage")
	var stage_active := stage != null and is_instance_valid(stage) and bool(stage.get("is_active"))
	if iw != null and bool(iw.call("is_indoors", cid)):
		if not is_away and stage_active:
			var s_site := String(stage.get("site_id"))
			var s_room := String(stage.get("room_id"))
			var iw_hid := String(iw.call("get_home_id", cid))
			var iw_rid := String(iw.call("get_room_id", cid))
			var s_hid := "home_clover" if s_site == "home:player" else (s_site.substr(5) if s_site.begins_with("home:") else "")
			if s_hid == iw_hid and s_room == iw_rid:
				if cid == "clover" and kernel.has_method("is_clover_on_active_stage") and bool(kernel.call("is_clover_on_active_stage")) and pa != null and is_instance_valid(pa):
					_free_standby_source_actor()
					return pa
				var st_npcs: Variant = stage.get("_indoor_npc_actors")
				if st_npcs is Dictionary and (st_npcs as Dictionary).has(cid):
					var st_act: Variant = (st_npcs as Dictionary)[cid]
					if st_act is ValleyResidentActor and is_instance_valid(st_act):
						_free_standby_source_actor()
						return st_act as ValleyResidentActor
		return _sync_standby_source_actor(force_rebake)

	var aut: Variant = kernel.get("autonomy")
	if not is_away and stage_active:
		var st_npcs2: Variant = stage.get("_indoor_npc_actors")
		if st_npcs2 is Dictionary and (st_npcs2 as Dictionary).has(cid):
			var st_act2: Variant = (st_npcs2 as Dictionary)[cid]
			if st_act2 is ValleyResidentActor and is_instance_valid(st_act2):
				_free_standby_source_actor()
				return st_act2 as ValleyResidentActor
	if aut != null and aut.has_method("is_partner_in_cabin") and bool(aut.call("is_partner_in_cabin", cid)):
		return _sync_standby_source_actor(force_rebake)

	if is_away:
		return _sync_standby_source_actor(force_rebake)

	if cid == "clover":
		if pa != null and is_instance_valid(pa) and (not stage_active or (kernel.has_method("is_clover_on_active_stage") and bool(kernel.call("is_clover_on_active_stage")))):
			_free_standby_source_actor()
			return pa
		return _sync_standby_source_actor(force_rebake)

	var wp: Variant = kernel.get("world_props")
	if wp != null and wp.has_method("get_npc_actor"):
		var np_v: Variant = wp.call("get_npc_actor", cid)
		if np_v is ValleyResidentActor and is_instance_valid(np_v) and bool((np_v as ValleyResidentActor).visible):
			_free_standby_source_actor()
			return np_v as ValleyResidentActor
	return _sync_standby_source_actor(force_rebake)


func _ready() -> void:
	layer = 30
	visible = false
	set_process(false)
	set_process_input(false)


func setup(p_kernel: Node, p_game: Node) -> void:
	kernel = p_kernel
	game = p_game


func _ensure_stage_built() -> void:
	if _pet_viewport != null and is_instance_valid(_pet_viewport):
		return
	_pet_viewport = SubViewport.new()
	_pet_viewport.name = "IsleDesktopPetViewport"
	_pet_viewport.own_world_3d = true
	_pet_viewport.transparent_bg = true
	_pet_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_pet_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_pet_viewport.use_taa = false
	_pet_viewport.use_debanding = false
	_pet_viewport.positional_shadow_atlas_size = 0
	_pet_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_pet_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_pet_viewport.size = Vector2i(118, 150) if pixelation_enabled else BASE_SIZES[zoom_index]
	add_child(_pet_viewport)

	_pet_cam = Camera3D.new()
	_pet_cam.name = "IsleDesktopPetCamera"
	_pet_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_pet_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_pet_cam.near = 0.2
	_pet_cam.far = 40.0
	_pet_cam.size = float(_pet_viewport.size.y) / maxf(1.0, pet_px_per_m) if pixelation_enabled else _cam_cur_size
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_color = Color("#CFD9E8")
	env.ambient_light_energy = 0.58
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_pet_cam.environment = env
	_pet_viewport.add_child(_pet_cam)

	_pet_post_quad = MeshInstance3D.new()
	_pet_post_quad.name = "IsleDesktopPetPixelPost"
	var post_qm := QuadMesh.new()
	post_qm.size = Vector2(2.0, 2.0)
	_pet_post_quad.mesh = post_qm
	_pet_post_quad.extra_cull_margin = 16384.0
	_pet_post_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pet_post_mat = ShaderMaterial.new()
	if _is_graphical_host():
		_pet_post_mat.shader = load(PET_POST_SHADER_PATH) as Shader
	else:
		_pet_post_quad.visible = false
	_pet_post_mat.render_priority = 0
	_pet_post_quad.material_override = _pet_post_mat
	_pet_cam.add_child(_pet_post_quad)

	_pet_sun = DirectionalLight3D.new()
	_pet_sun.name = "IsleDesktopPetSun"
	_pet_sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	_pet_sun.light_color = Color("#FFF4EA")
	_pet_sun.light_energy = 0.78
	_pet_sun.shadow_enabled = false
	_pet_viewport.add_child(_pet_sun)

	_mirror_actor = ActorScript.new()
	_mirror_actor.name = "IsleDesktopPetMirrorActor"
	_pet_viewport.add_child(_mirror_actor)
	_mirror_actor.configure_as_desktop_pet_mirror(_cam_cur_pitch, pixelation_enabled)

	_stage_rect = TextureRect.new()
	_stage_rect.name = "IsleDesktopPetBlit"
	_stage_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_stage_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_stage_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_stage_mat = ShaderMaterial.new()
	if _is_graphical_host():
		_stage_mat.shader = load(PET_UPSCALE_SHADER_PATH) as Shader
		_stage_rect.texture = _pet_viewport.get_texture()
	add_child(_stage_rect)
	_sync_pixel_pipeline_materials()

	_overlay_ctrl = Control.new()
	_overlay_ctrl.name = "IsleDesktopPetOverlay"
	_overlay_ctrl.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay_ctrl.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_overlay_ctrl.draw.connect(_draw_overlay)
	_overlay_ctrl.gui_input.connect(_on_overlay_gui_input)
	_overlay_ctrl.mouse_entered.connect(_on_overlay_mouse_entered)
	_overlay_ctrl.mouse_exited.connect(_on_overlay_mouse_exited)
	add_child(_overlay_ctrl)

	_toolbar_layer = Control.new()
	_toolbar_layer.name = "DesktopPetToolbarLayer"
	_toolbar_layer.visible = false
	_toolbar_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toolbar_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_toolbar_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_toolbar_layer.draw.connect(_draw_toolbar_layer)
	_overlay_ctrl.add_child(_toolbar_layer)

	_chat_layer = Control.new()
	_chat_layer.name = "DesktopPetChatLayer"
	_chat_layer.visible = false
	_chat_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_chat_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_chat_layer.draw.connect(_draw_chat_layer)
	_overlay_ctrl.add_child(_chat_layer)

	_chat_composer = LineEdit.new()
	_chat_composer.name = "DesktopPetChatComposer"
	_chat_composer.visible = false
	_chat_composer.max_length = 400
	_chat_composer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var pf := M.get_body_font()
	if pf != null:
		_chat_composer.add_theme_font_override("font", pf)
	_chat_composer.add_theme_font_size_override("font_size", 12)
	_chat_composer.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_chat_composer.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_chat_composer.add_theme_color_override("caret_color", M.COL_INK_DEEP)
	_chat_composer.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FCF9F1"), 8, 4))
	_chat_composer.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FCF9F1"), 8, 4))
	M.apply_read_only_input_style(_chat_composer, 8, 4)
	_chat_composer.text_submitted.connect(_on_chat_composer_submitted)
	_chat_composer.text_changed.connect(func(_t: String) -> void:
		_queue_overlay_redraw()
	)
	_overlay_ctrl.add_child(_chat_composer)
	_chat_composer.placeholder_text = "和麦麦聊点什么"

	_menu_layer = Control.new()
	_menu_layer.name = "DesktopPetMenuLayer"
	_menu_layer.visible = false
	_menu_layer.z_index = 2
	_menu_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_menu_layer.draw.connect(_draw_menu_layer)
	_overlay_ctrl.add_child(_menu_layer)


func _get_root_window() -> Window:
	if is_inside_tree() and get_tree() != null:
		return get_tree().root
	return null


func _is_graphical_host() -> bool:
	return DisplayServer.get_name() != "headless"


func _can_manage_native_window() -> bool:
	# Embedded runs render the pet inside the editor. The host owns window geometry and input.
	return _is_graphical_host() and not Engine.is_embedded_in_editor()


func _compute_screen_scale_for_screen(screen_idx: int) -> int:
	if not _is_graphical_host():
		return 1
	var raw_sc := DisplayServer.screen_get_scale(screen_idx)
	return clampi(int(roundf(raw_sc)), 1, 2)


func _resolve_pet_window_size(idx: int, screen_idx: int) -> Vector2i:
	var ci := clampi(idx, 0, BASE_SIZES.size() - 1)
	var base_sz: Vector2i = BASE_SIZES[ci]
	var sc := _compute_screen_scale_for_screen(screen_idx)
	var target := base_sz * sc
	if _is_graphical_host():
		var usable := DisplayServer.screen_get_usable_rect(screen_idx)
		if usable.size.x > 160 and usable.size.y > 160:
			var max_h := int(roundf(float(usable.size.y) * 0.72))
			var max_w := int(roundf(float(usable.size.x) * 0.48))
			if target.y > max_h or target.x > max_w:
				var ratio := minf(float(max_w) / float(maxi(1, target.x)), float(max_h) / float(maxi(1, target.y)))
				target = Vector2i(maxi(180 * sc, int(roundf(float(target.x) * ratio))), maxi(204 * sc, int(roundf(float(target.y) * ratio))))
	return target


func _clamp_window_pos_to_screen(pos: Vector2i, win_sz: Vector2i, ref_point: Vector2i = Vector2i(-999999, -999999)) -> Vector2i:
	if not _is_graphical_host():
		return pos
	var scr := _get_root_window().current_screen if _get_root_window() != null else 0
	if ref_point.x > -900000:
		scr = DisplayServer.get_screen_from_rect(Rect2i(ref_point, Vector2i.ONE))
	var usable := DisplayServer.screen_get_usable_rect(scr)
	if usable.size.x <= 32 or usable.size.y <= 32:
		return pos
	var max_p := Vector2i(
		maxi(usable.position.x, usable.end.x - win_sz.x),
		maxi(usable.position.y, usable.end.y - win_sz.y)
	)
	return pos.clamp(usable.position, max_p)


func _is_game_unfocused_throttled() -> bool:
	if game == null:
		return false
	var v: Variant = game.get("_unfocused_fps_throttled")
	return (v is bool) and (v as bool)


func _set_game_unfocused_throttled(throttled: bool) -> void:
	if game != null and game.get("_unfocused_fps_throttled") != null:
		game.set("_unfocused_fps_throttled", throttled)


func _get_game_unfocused_bg_fps() -> int:
	if game != null:
		var v: Variant = game.get("UNFOCUSED_BG_MAX_FPS")
		if v is int or v is float:
			return int(v)
	return 30


func enter_mode(target_cid: String = "") -> Dictionary:
	var clean_target := target_cid.strip_edges().to_lower()
	if not clean_target.is_empty():
		if kernel == null or not is_instance_valid(kernel):
			return {"ok": false, "reason": "no_kernel"}
		if not _is_playable_resident(clean_target):
			return {"ok": false, "reason": "unknown_resident"}
		pet_resident_id = clean_target
	elif kernel != null and is_instance_valid(kernel) and not _is_playable_resident(pet_resident_id):
		pet_resident_id = "clover"
	if is_active:
		if not clean_target.is_empty():
			set_pet_resident(clean_target)
		return {"ok": true, "already_active": true, "pet_resident_id": pet_resident_id, "pet_resident_name": get_pet_resident_name()}
	if _transitioning:
		return {"ok": false, "reason": "transition_in_progress"}
	if kernel == null or not is_instance_valid(kernel):
		return {"ok": false, "reason": "no_kernel"}
	var pa: ValleyResidentActor = _resolve_pet_source_actor(true)
	if pa == null or not is_instance_valid(pa):
		return {"ok": false, "reason": "no_player_actor"}
	var onb: Variant = kernel.get("onboarding")
	if bool(kernel.get("_startup_select_mode")) or (onb != null and String(onb.get("phase")) != "active"):
		if kernel.get("ui_root") != null:
			kernel.get("ui_root").call("show_toast", "进入家园后可开启桌宠")
		return {"ok": false, "reason": "not_active_homestead"}
	if not is_platform_supported(allow_headless_sim_for_test):
		if kernel.get("ui_root") != null:
			kernel.get("ui_root").call("show_toast", "当前平台暂不支持透明桌宠")
		return {"ok": false, "reason": "unsupported_platform"}

	var root_win := _get_root_window()
	if root_win == null:
		return {"ok": false, "reason": "no_root_window"}

	_transitioning = true

	# Cancel transient world-editing/aiming modes cleanly without interrupting hero_life or autonomy
	if kernel.has_method("_deactivate_terraforming_helmet"):
		var tf_ent: Variant = kernel.get("terraforming")
		if tf_ent != null and bool(tf_ent.get("helmet_on")):
			kernel.call("_deactivate_terraforming_helmet")
	if kernel.has_method("is_building_place_mode") and bool(kernel.call("is_building_place_mode")):
		if kernel.has_method("cancel_building_place_mode"):
			kernel.call("cancel_building_place_mode", false)
	var pc_ctrl: Variant = kernel.get("player_controller")
	if pc_ctrl != null:
		if pc_ctrl.has_method("cancel_rod_charge"):
			pc_ctrl.call("cancel_rod_charge", true)
		pc_ctrl.set("input_blocked", true)
		pc_ctrl.set("camera_framing_only", false)
		pc_ctrl.set("rod_hold_enabled", false)
	var uir: Variant = kernel.get("ui_root")
	if uir != null:
		if uir.has_method("close_all_modals"):
			uir.call("close_all_modals", true)
		if uir.has_method("close_context_menu"):
			uir.call("close_context_menu")

	# Flush any pending deferred save cleanly when transitioning into desktop companion mode
	var sess: Variant = kernel.get("session")
	if sess != null and bool(sess.get("dirty_unflushed")) and not bool(sess.get("volatile_mode")) and not bool(sess.get("read_only")) and not bool(sess.get("is_ephemeral_scene")):
		sess.call("flush_pending_save", false, "desktop_pet_enter_flush")

	# Snapshot original window state before any mutations (never capture transient unfocused throttle cap!)
	var game_unfocused_throttled := _is_game_unfocused_throttled()
	var saved_baseline_fps: int = 0 if game_unfocused_throttled else Engine.max_fps
	_saved_win = {
		"mode": root_win.mode,
		"position": root_win.position,
		"size": root_win.size,
		"borderless": root_win.borderless,
		"always_on_top": root_win.always_on_top,
		"transparent": root_win.transparent,
		"transparent_bg": root_win.transparent_bg,
		"unresizable": root_win.unresizable,
		"title": root_win.title,
		"content_scale_mode": root_win.content_scale_mode,
		"content_scale_factor": root_win.content_scale_factor,
		"content_scale_size": root_win.content_scale_size,
		"mouse_passthrough": root_win.mouse_passthrough,
		"mouse_passthrough_polygon": root_win.mouse_passthrough_polygon.duplicate(),
		"max_fps": saved_baseline_fps,
		"screen": root_win.current_screen,
	}
	last_saved_window_state = _saved_win.duplicate(true)

	# Suspend island continuous rendering & game UI rendering (keep _world_root visible for on-demand Agent look!)
	var cam_rig: Variant = kernel.get("camera_rig")
	if cam_rig != null:
		cam_rig.set("desktop_pet_paused", true)
	var wprops: Variant = kernel.get("world_props")
	if wprops != null and wprops.has_method("set_desktop_pet_paused"):
		wprops.call("set_desktop_pet_paused", true)
	var istage_ent: Variant = kernel.get("_interior_stage")
	if istage_ent != null and is_instance_valid(istage_ent):
		var chem_ent: Variant = istage_ent.get("_context_chemistry")
		if chem_ent != null and is_instance_valid(chem_ent) and chem_ent is Node:
			(chem_ent as Node).set_process(false)
	var tbaker: Variant = kernel.get("thumb_baker")
	if tbaker != null and tbaker.has_method("trim_for_low_memory"):
		last_trimmed_thumbs_count = int(tbaker.call("trim_for_low_memory"))
	else:
		last_trimmed_thumbs_count = 0
	if game != null and game.has_method("set_desktop_pet_mode"):
		game.call("set_desktop_pet_mode", true)
	if uir != null and uir.has_method("set_desktop_pet_suspended"):
		uir.call("set_desktop_pet_suspended", true)
	last_trimmed_modals_count = int(uir.get("last_pet_trimmed_modal_count")) if uir != null else 0
	_idle_throttle_acc = 0.0
	current_pet_max_fps = PET_MAX_FPS

	_ensure_stage_built()

	var cur_scr := root_win.current_screen
	_screen_scale_i = _compute_screen_scale_for_screen(cur_scr)
	_ui_scale_f = float(_screen_scale_i)
	var pet_sz := _resolve_pet_window_size(zoom_index, cur_scr)
	var target_pos := Vector2i(0, 0)
	if _has_remembered_pet_pos:
		target_pos = _clamp_window_pos_to_screen(_remembered_pet_pos, pet_sz, _remembered_pet_pos + pet_sz / 2)
	elif _is_graphical_host():
		var usable := DisplayServer.screen_get_usable_rect(cur_scr)
		var margin := Vector2i(48 * _screen_scale_i, 36 * _screen_scale_i)
		target_pos = _clamp_window_pos_to_screen(usable.end - pet_sz - margin, pet_sz)

	var pet_nm := get_pet_resident_name().strip_edges()

	root_win.title = pet_nm if not pet_nm.is_empty() else "MaiValley"
	if _can_manage_native_window():
		root_win.content_scale_size = Vector2i.ZERO
		root_win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		root_win.content_scale_factor = 1.0
	_pending_fullscreen_apply = false
	_windowed_timeout = 0.0
	_pending_pet_sz = pet_sz
	_pending_pet_pos = target_pos

	# Step out of Fullscreen / Exclusive Fullscreen / Maximized cleanly before applying transparent borderless flags
	if not _can_manage_native_window():
		Engine.max_fps = PET_MAX_FPS
	elif root_win.mode != Window.MODE_WINDOWED:
		root_win.mode = Window.MODE_WINDOWED
		_pending_fullscreen_apply = true
		_windowed_timeout = 3.0
		Engine.max_fps = PET_MAX_FPS
	else:
		_apply_pet_window_flags(root_win, pet_sz, target_pos)

	if not root_win.focus_exited.is_connected(_on_root_focus_exited):
		root_win.focus_exited.connect(_on_root_focus_exited)

	_apply_stage_geometry(pet_sz)

	_lmb_down = false
	_dragging = false
	_drag_weight = 0.0
	_drag_clock = 0.0
	_hover_inside = false
	_intro_bar_ttl = INTRO_BAR_HOLD_SEC
	_toolbar_visible = true
	_menu_open = false
	_local_hop_timer = 0.0
	_local_blink_timer = 0.0
	_local_bubble_emote = ""
	_local_bubble_ttl = 0.0
	_chat_open = false
	_chat_feedback_text = ""
	_chat_scroll_offset = 0.0
	_chat_stick_to_bottom = true
	if _chat_composer != null:
		_chat_composer.visible = false
		_chat_composer.clear()
	_bind_companion_signals()
	var comp_ent: Variant = _get_companion()
	if comp_ent != null and comp_ent.has_method("get_pending_desktop_confirm"):
		_sync_confirm_texture(comp_ent.call("get_pending_desktop_confirm") as Dictionary)
	var is_headless_ent := DisplayServer.get_name() == "headless"
	_toolbar_vis_t = 1.0 if (_toolbar_visible and is_headless_ent) else 0.0
	_menu_vis_t = 0.0
	_chat_vis_t = 1.0 if (_has_desktop_confirm() and is_headless_ent) else 0.0
	_chat_shrink_pending = false
	if _has_desktop_confirm():
		_resize_for_chat_drawer_toggle()
	_kstate.reset(_overlay_ctrl)
	_pet_presenter.reset()

	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var src_ent := _resolve_pet_source_actor(true)
	_mirror_actor.char_id = pet_resident_id
	_mirror_actor._mirrored_appearance_rev = -1
	_mirror_actor.configure_as_desktop_pet_mirror(_cam_cur_pitch, pixelation_enabled)
	if src_ent != null and is_instance_valid(src_ent):
		_mirror_actor.sync_desktop_pet_mirror_from(src_ent, 0.0, cat, PetStateScript.State.IDLE, 0.0, 0.0, 0.0, _local_hop_dur, false, _cam_cur_pitch, true, pixelation_enabled)
	_sync_pixel_pipeline_materials()
	_update_pet_camera(0.0, true)

	if _is_graphical_host():
		_pet_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	else:
		_pet_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	visible = true
	is_active = true
	_transitioning = false
	_sync_chrome_layers()
	set_process(true)
	set_process_input(true)
	_request_passthrough_refresh(3)
	_queue_overlay_redraw()
	mode_entered.emit()
	return {"ok": true, "size": pet_sz, "position": target_pos, "zoom_index": zoom_index, "pet_resident_id": pet_resident_id, "pet_resident_name": pet_nm}


func _apply_pet_window_flags(root_win: Window, pet_sz: Vector2i, target_pos: Vector2i) -> void:
	if root_win == null or not _can_manage_native_window():
		return
	root_win.borderless = true
	root_win.always_on_top = true
	root_win.unresizable = true
	root_win.transparent = true
	root_win.transparent_bg = true
	root_win.size = pet_sz
	root_win.position = target_pos
	Engine.max_fps = PET_MAX_FPS


func exit_mode(immediate: bool = false) -> Dictionary:
	if not is_active and not _transitioning:
		_free_standby_source_actor()
		return {"ok": true, "already_inactive": true}
	var root_win := _get_root_window()
	if is_active and _can_manage_native_window() and root_win != null and not _pending_fullscreen_apply:
		_remembered_pet_pos = root_win.position
		_has_remembered_pet_pos = true

	if _chat_open:
		_chat_open = false
		if _chat_composer != null:
			_chat_composer.visible = false
			_chat_composer.release_focus()
		var comp_ex: Variant = _get_companion()
		if comp_ex != null and comp_ex.has_method("set_chat_view_open"):
			comp_ex.call("set_chat_view_open", false)

	is_active = false
	_transitioning = false
	_pending_fullscreen_apply = false
	_windowed_timeout = 0.0
	set_process(false)
	set_process_input(false)
	_lmb_down = false
	_dragging = false
	_chat_sb_dragging = false
	_chat_sb_drag.clear_geometry()
	_menu_open = false
	_toolbar_visible = false
	_toolbar_vis_t = 0.0
	_menu_vis_t = 0.0
	_chat_vis_t = 0.0
	_chat_shrink_pending = false
	_menu_items_ui.clear()
	_menu_rect_ui = Rect2()
	_clear_chat_layout_rects()
	_sync_chrome_layers()
	_confirm_tex = null
	_confirm_sig = ""
	_pet_presenter.reset()
	_free_standby_source_actor()
	visible = false
	if _pet_viewport != null and is_instance_valid(_pet_viewport):
		_pet_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_pet_viewport.size = Vector2i(2, 2)

	if root_win != null:
		var win_focused_now: bool = root_win.has_focus() if _is_graphical_host() else not _is_game_unfocused_throttled()
		if root_win.focus_exited.is_connected(_on_root_focus_exited):
			root_win.focus_exited.disconnect(_on_root_focus_exited)
		last_passthrough_polygon = PackedVector2Array()
		if _can_manage_native_window() and not _saved_win.is_empty():
			root_win.mouse_passthrough_polygon = PackedVector2Array()
			var prev_mode := int(_saved_win.get("mode", Window.MODE_WINDOWED))
			root_win.mouse_passthrough = bool(_saved_win.get("mouse_passthrough", false))
			root_win.transparent_bg = bool(_saved_win.get("transparent_bg", false))
			root_win.transparent = bool(_saved_win.get("transparent", false))
			root_win.always_on_top = bool(_saved_win.get("always_on_top", false))
			root_win.borderless = bool(_saved_win.get("borderless", false))
			root_win.unresizable = bool(_saved_win.get("unresizable", false))
			root_win.title = String(_saved_win.get("title", "MaiValley"))
			root_win.content_scale_mode = int(_saved_win.get("content_scale_mode", Window.CONTENT_SCALE_MODE_DISABLED))
			root_win.content_scale_factor = float(_saved_win.get("content_scale_factor", 1.0))
			root_win.content_scale_size = _saved_win.get("content_scale_size", Vector2i.ZERO) as Vector2i
			var prev_sz: Vector2i = _saved_win.get("size", Vector2i(1320, 828)) as Vector2i
			var prev_pos: Vector2i = _saved_win.get("position", Vector2i(120, 80)) as Vector2i
			if prev_sz.x >= 320 and prev_sz.y >= 200:
				root_win.size = prev_sz
			root_win.position = prev_pos
			var prev_poly: PackedVector2Array = _saved_win.get("mouse_passthrough_polygon", PackedVector2Array()) as PackedVector2Array
			if not prev_poly.is_empty():
				root_win.mouse_passthrough_polygon = prev_poly
			if prev_mode != Window.MODE_WINDOWED:
				if immediate or get_tree() == null:
					root_win.mode = prev_mode
				else:
					call_deferred("_restore_window_mode_deferred", prev_mode)
		elif not _saved_win.is_empty():
			root_win.title = String(_saved_win.get("title", "MaiValley"))
		if not _saved_win.is_empty():
			var base_fps := int(_saved_win.get("max_fps", 0))
			var bg_fps := _get_game_unfocused_bg_fps()
			if win_focused_now:
				Engine.max_fps = base_fps
				_set_game_unfocused_throttled(false)
			else:
				Engine.max_fps = bg_fps
				_set_game_unfocused_throttled(true)

	# Restore island rendering, camera rig, UI, and player world input
	_idle_throttle_acc = 0.0
	current_pet_max_fps = PET_MAX_FPS
	if game != null and game.has_method("set_desktop_pet_mode"):
		game.call("set_desktop_pet_mode", false)
	if kernel != null and is_instance_valid(kernel):
		var wprops_ex: Variant = kernel.get("world_props")
		if wprops_ex != null and wprops_ex.has_method("set_desktop_pet_paused"):
			wprops_ex.call("set_desktop_pet_paused", false)
		var istage_ex: Variant = kernel.get("_interior_stage")
		if istage_ex != null and is_instance_valid(istage_ex):
			var chem_ex: Variant = istage_ex.get("_context_chemistry")
			if chem_ex != null and is_instance_valid(chem_ex) and chem_ex is Node:
				(chem_ex as Node).set_process(true)
		var cam_rig: Variant = kernel.get("camera_rig")
		if cam_rig != null:
			if cam_rig.has_method("resume_from_desktop_pet"):
				cam_rig.call("resume_from_desktop_pet")
			else:
				cam_rig.set("desktop_pet_paused", false)
			var istage: Variant = kernel.get("_interior_stage")
			if (istage == null or not is_instance_valid(istage) or not bool(istage.get("is_active"))) and kernel.has_method("_on_camera_moved_acre"):
				kernel.call("_on_camera_moved_acre", cam_rig.get("current_cam_acre"))
		var uir: Variant = kernel.get("ui_root")
		if uir != null:
			if uir.has_method("set_desktop_pet_suspended"):
				uir.call("set_desktop_pet_suspended", false)
			if uir.has_method("refresh_all_views"):
				uir.call("refresh_all_views")
		var pc_ctrl: Variant = kernel.get("player_controller")
		if pc_ctrl != null:
			var still_blocked := uir != null and bool(uir.call("is_input_blocked"))
			pc_ctrl.set("input_blocked", still_blocked)
			pc_ctrl.set("camera_framing_only", uir != null and bool(uir.call("is_camera_framing_mode")))
			if pc_ctrl.has_method("clear_hover_tracking"):
				pc_ctrl.call("clear_hover_tracking")
		if kernel.has_method("_sync_isle_atmosphere"):
			kernel.call("_sync_isle_atmosphere", true)

	DisplayServer.cursor_set_shape(DisplayServer.CURSOR_ARROW)
	mode_exited.emit()
	return {"ok": true}


func _restore_window_mode_deferred(target_mode: int) -> void:
	if is_active:
		return
	var root_win := _get_root_window()
	if root_win != null and _can_manage_native_window():
		root_win.mode = target_mode


func step_zoom(delta_step: int) -> bool:
	if not is_active or _pending_fullscreen_apply:
		return false
	var next_idx := clampi(zoom_index + delta_step, 0, BASE_SIZES.size() - 1)
	if next_idx == zoom_index:
		return false
	zoom_index = next_idx
	var root_win := _get_root_window()
	var scr := root_win.current_screen if (root_win != null and _is_graphical_host()) else 0
	_screen_scale_i = _compute_screen_scale_for_screen(scr)
	_ui_scale_f = float(_screen_scale_i)
	_menu_open = false
	_menu_vis_t = 0.0
	_menu_items_ui.clear()
	_menu_rect_ui = Rect2()
	if not _chat_open and not _has_desktop_confirm():
		_chat_vis_t = 0.0
		_chat_shrink_pending = false
	var next_compact_sz := _resolve_pet_window_size(zoom_index, scr)
	var next_sz := _resolve_active_window_size(next_compact_sz)
	if root_win != null and _can_manage_native_window():
		var old_sz := root_win.size
		var delta_sz := old_sz - next_sz
		var anchored_pos := root_win.position + Vector2i(delta_sz.x / 2, delta_sz.y)
		root_win.size = next_sz
		root_win.position = _clamp_window_pos_to_screen(anchored_pos, next_sz, anchored_pos + next_sz / 2)
		_remembered_pet_pos = root_win.position
		_has_remembered_pet_pos = true
	_apply_stage_geometry(next_compact_sz)
	_request_passthrough_refresh(3)
	ValleyPocketUiTheme.play_sfx("tab", self)
	_queue_overlay_redraw()
	return true


func _get_companion() -> Variant:
	if kernel != null and is_instance_valid(kernel):
		return kernel.get("maibot_companion")
	return null


func _bind_companion_signals() -> void:
	var comp: Variant = _get_companion()
	if comp == _companion_bound:
		return
	_chat_layout.invalidate()
	_companion_bound = comp
	if comp == null:
		return
	if comp.has_signal("messages_changed") and not comp.messages_changed.is_connected(_on_companion_changed):
		comp.messages_changed.connect(_on_companion_changed)
	if comp.has_signal("status_changed") and not comp.status_changed.is_connected(_on_companion_status_changed):
		comp.status_changed.connect(_on_companion_status_changed)
	if comp.has_signal("activity_changed") and not comp.activity_changed.is_connected(_on_companion_activity_changed):
		comp.activity_changed.connect(_on_companion_activity_changed)
	if comp.has_signal("permissions_changed") and not comp.permissions_changed.is_connected(_on_companion_changed):
		comp.permissions_changed.connect(_on_companion_changed)
	if comp.has_signal("desktop_confirm_changed") and not comp.desktop_confirm_changed.is_connected(_on_companion_desktop_confirm_changed):
		comp.desktop_confirm_changed.connect(_on_companion_desktop_confirm_changed)


func _has_desktop_confirm() -> bool:
	var comp: Variant = _get_companion()
	return comp != null and comp.has_method("has_pending_desktop_confirm") and bool(comp.call("has_pending_desktop_confirm"))


func _sync_confirm_texture(pending: Dictionary) -> void:
	if pending.is_empty() or String(pending.get("kind", "")) != "screen":
		_confirm_tex = null
		_confirm_sig = ""
		return
	var sig := "%s|%d|%s" % [String(pending.get("cmd_id", "")), int(pending.get("screen_index", 0)), String(pending.get("captured_at", ""))]
	if sig == _confirm_sig and _confirm_tex != null:
		return
	_confirm_sig = sig
	_confirm_tex = null
	var raw_v: Variant = pending.get("png", PackedByteArray())
	if raw_v is PackedByteArray and not (raw_v as PackedByteArray).is_empty():
		var img := Image.new()
		if img.load_png_from_buffer(raw_v as PackedByteArray) == OK and not img.is_empty():
			_confirm_tex = ImageTexture.create_from_image(img)


func _on_companion_desktop_confirm_changed(pending: Dictionary) -> void:
	_sync_confirm_texture(pending)
	if not is_active:
		return
	_confirm_tick_acc = 0.0
	var has_cf := _has_desktop_confirm()
	if has_cf:
		_chat_shrink_pending = false
		if DisplayServer.get_name() == "headless":
			_chat_vis_t = 1.0
	elif not _chat_open:
		_chat_vis_t = 0.0
		_chat_shrink_pending = false
	_resize_for_chat_drawer_toggle()
	_request_passthrough_refresh(1)
	_queue_overlay_redraw()


func _on_companion_changed() -> void:
	_chat_layout.invalidate()
	if not is_active:
		return
	if _chat_stick_to_bottom:
		_chat_scroll_offset = 1e9
	_queue_overlay_redraw()


func _on_companion_status_changed(_st: int, _detail: String) -> void:
	if is_active:
		_queue_overlay_redraw()


func _on_companion_activity_changed(_thinking: bool, _caption: String) -> void:
	if is_active:
		_queue_overlay_redraw()


func _resolve_active_window_size(compact_sz: Vector2i) -> Vector2i:
	if not _chat_open and not _has_desktop_confirm() and _chat_vis_t <= 0.01:
		return compact_sz
	var extra_w := int(roundf(float(CHAT_DRAWER_BASE_W + CHAT_DRAWER_PAD_RIGHT) * maxf(1.0, _ui_scale_f)))
	return Vector2i(compact_sz.x + extra_w, compact_sz.y)


func is_chat_drawer_open() -> bool:
	return _chat_open


func open_chat_drawer() -> void:
	if not is_active or _chat_open:
		return
	_chat_open = true
	_chat_shrink_pending = false
	_chat_feedback_text = ""
	_chat_stick_to_bottom = true
	_chat_scroll_offset = 1e9
	if DisplayServer.get_name() == "headless":
		_chat_vis_t = 1.0
	var comp: Variant = _get_companion()
	if comp != null and comp.has_method("set_chat_view_open"):
		comp.call("set_chat_view_open", true)
	_resize_for_chat_drawer_toggle()
	_update_chat_scrollbar_metrics()
	if _chat_composer != null:
		_chat_composer.visible = not _has_desktop_confirm()
		if _is_graphical_host() and _chat_composer.visible:
			_chat_composer.grab_focus()
	_sync_chrome_layers()
	_request_passthrough_refresh(1)
	ValleyPocketUiTheme.play_sfx("open", self)
	_queue_overlay_redraw()


func close_chat_drawer() -> void:
	if not _chat_open:
		return
	_chat_open = false
	_chat_sb_dragging = false
	_chat_sb_drag.clear_geometry()
	_chat_feedback_text = ""
	if _chat_composer != null:
		_chat_composer.visible = false
		_chat_composer.modulate = Color(1.0, 1.0, 1.0, 1.0)
		_chat_composer.release_focus()
	var comp: Variant = _get_companion()
	if comp != null and comp.has_method("set_chat_view_open"):
		comp.call("set_chat_view_open", false)
	if is_active:
		if DisplayServer.get_name() == "headless" or _has_desktop_confirm() or not _chat_rect_ui.has_area():
			if not _has_desktop_confirm():
				_chat_vis_t = 0.0
			_chat_shrink_pending = false
			_resize_for_chat_drawer_toggle()
		else:
			_chat_shrink_pending = true
			_sync_chrome_layers()
		_request_passthrough_refresh(1)
		ValleyPocketUiTheme.play_sfx("close", self)
		_queue_overlay_redraw()


func toggle_chat_drawer() -> void:
	if _chat_open:
		close_chat_drawer()
	else:
		open_chat_drawer()


func _resize_for_chat_drawer_toggle() -> void:
	var root_win := _get_root_window()
	var scr := root_win.current_screen if (root_win != null and _is_graphical_host()) else 0
	var compact_sz := _compact_pet_sz if (_compact_pet_sz.x >= 160 and _compact_pet_sz.y >= 200) else _resolve_pet_window_size(zoom_index, scr)
	var next_sz := _resolve_active_window_size(compact_sz)
	if root_win != null and _can_manage_native_window() and not _pending_fullscreen_apply:
		var old_pos := root_win.position
		root_win.size = next_sz
		root_win.position = _clamp_window_pos_to_screen(old_pos, next_sz, old_pos + next_sz / 2)
		_remembered_pet_pos = root_win.position
		_has_remembered_pet_pos = true
	_apply_stage_geometry(compact_sz)


func _on_chat_composer_submitted(_raw: String) -> void:
	_submit_desktop_chat()


func _submit_desktop_chat() -> void:
	if _chat_composer == null:
		return
	var txt := _chat_composer.text.strip_edges()
	if txt.is_empty():
		return
	var comp: Variant = _get_companion()
	if comp == null or not comp.has_method("send_user_message"):
		_chat_feedback_text = "陪伴模块尚未就绪"
		_queue_overlay_redraw()
		return
	var res: Dictionary = comp.call("send_user_message", txt) as Dictionary
	if bool(res.get("ok", false)):
		_chat_composer.clear()
		_chat_feedback_text = ""
		_chat_stick_to_bottom = true
		_chat_scroll_offset = 1e9
		ValleyPocketUiTheme.play_sfx("confirm", self)
	else:
		_chat_feedback_text = String(res.get("error", "发送失败"))
		ValleyPocketUiTheme.play_sfx("deny", self)
	_queue_overlay_redraw()


func set_pixelation_enabled(enabled: bool) -> void:
	if pixelation_enabled == enabled:
		return
	pixelation_enabled = enabled
	if _compact_pet_sz.x >= 160 and _compact_pet_sz.y >= 200:
		_apply_stage_geometry(_compact_pet_sz)
	else:
		_sync_pixel_pipeline_materials()
	if is_active and kernel != null and is_instance_valid(kernel):
		var pa: ValleyResidentActor = _resolve_pet_source_actor(false)
		var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
		if _mirror_actor != null and pa != null:
			_mirror_actor.sync_desktop_pet_mirror_from(
				pa, 0.0, cat,
				PetStateScript.State.DRAGGING if _drag_weight > 0.001 else PetStateScript.State.IDLE,
				_drag_weight, _drag_clock, _local_hop_timer, _local_hop_dur,
				_local_blink_timer > 0.0, _cam_cur_pitch, true, pixelation_enabled
			)
		_update_pet_camera(0.0, true)
		_request_passthrough_refresh(2)
		_queue_overlay_redraw()


func set_outline_enabled(enabled: bool) -> void:
	if outline_enabled == enabled:
		return
	outline_enabled = enabled
	_sync_pixel_pipeline_materials()
	if is_active:
		_request_passthrough_refresh(2)
		_queue_overlay_redraw()


func _compute_pet_pixel_metrics(compact_sz: Vector2i) -> Dictionary:
	var safe_c := Vector2i(maxi(160, compact_sz.x), maxi(200, compact_sz.y))
	var scr_sc := maxi(1, _screen_scale_i)
	var ci := clampi(zoom_index, 0, PET_PIXEL_SCALES.size() - 1)
	var ppm: float = PET_PX_PER_M_PRESETS[ci]
	if not pixelation_enabled:
		return {
			"px_per_m": ppm,
			"logical_scale": 1,
			"phys_scale": 1,
			"vp_size": safe_c,
			"trim_uv": Vector2.ZERO,
			"span_uv": Vector2.ONE,
		}
	var desired_logical: int = PET_PIXEL_SCALES[ci]
	var desired_phys: int = maxi(1, desired_logical * scr_sc)
	var min_vp_w: int = int(ceilf(PET_MIN_ACTIVE_WORLD_W * ppm))
	var min_vp_h: int = int(ceilf(PET_MIN_ACTIVE_WORLD_H * ppm))
	var max_fit_x: int = maxi(1, int(floorf(float(safe_c.x) / float(maxi(1, min_vp_w)))))
	var max_fit_y: int = maxi(1, int(floorf(float(safe_c.y) / float(maxi(1, min_vp_h)))))
	var phys_scale: int = clampi(desired_phys, 1, mini(max_fit_x, max_fit_y))
	if scr_sc > 1 and phys_scale >= scr_sc:
		phys_scale = maxi(scr_sc, (phys_scale / scr_sc) * scr_sc)
	var logical_scale: int = maxi(1, phys_scale / scr_sc)
	var target_w: int = maxi(48, int(ceilf(float(safe_c.x) / float(phys_scale))) + 2)
	var target_h: int = maxi(64, int(ceilf(float(safe_c.y) / float(phys_scale))) + 2)
	target_w += target_w % 2
	target_h += target_h % 2
	var cap_w: int = target_w * phys_scale
	var cap_h: int = target_h * phys_scale
	var trim_ppx_x: int = (cap_w - safe_c.x) / 2
	var trim_ppx_y: int = (cap_h - safe_c.y) / 2
	return {
		"px_per_m": ppm,
		"logical_scale": logical_scale,
		"phys_scale": phys_scale,
		"vp_size": Vector2i(target_w, target_h),
		"trim_uv": Vector2(float(trim_ppx_x) / float(cap_w), float(trim_ppx_y) / float(cap_h)),
		"span_uv": Vector2(float(safe_c.x) / float(cap_w), float(safe_c.y) / float(cap_h)),
	}


func _sync_pixel_pipeline_materials() -> void:
	var is_turbo := (game != null and String(game.get("performance_tier")) == "turbo")
	var can_gpu := _is_graphical_host()
	if _pet_post_mat != null:
		_pet_post_mat.set_shader_parameter("turbo_mode", is_turbo)
		_pet_post_mat.set_shader_parameter("bg_depth_cutoff", 35.0)
	if _pet_post_quad != null and is_instance_valid(_pet_post_quad):
		_pet_post_quad.visible = pixelation_enabled and can_gpu and _pet_post_mat != null and _pet_post_mat.shader != null
	if _stage_mat != null:
		var vp_sz := Vector2(_pet_viewport.size) if (_pet_viewport != null and is_instance_valid(_pet_viewport)) else Vector2(62.0, 80.0)
		_stage_mat.set_shader_parameter("trim_margin_uv", _pet_trim_uv)
		_stage_mat.set_shader_parameter("active_span_uv", _pet_span_uv)
		_stage_mat.set_shader_parameter("vp_res", vp_sz)
		_stage_mat.set_shader_parameter("outline_enabled", outline_enabled)
	if _stage_rect != null and is_instance_valid(_stage_rect):
		var use_up := pixelation_enabled and can_gpu and _stage_mat != null and _stage_mat.shader != null
		_stage_rect.material = _stage_mat if use_up else null


func _pet_vp_to_stage_phys(vp_pt: Vector2) -> Vector2:
	if _pet_viewport == null or not is_instance_valid(_pet_viewport) or _pet_viewport.size.x < 1 or _pet_viewport.size.y < 1:
		return vp_pt
	if not pixelation_enabled:
		return vp_pt
	var vp_sz := Vector2(_pet_viewport.size)
	var suv := Vector2(vp_pt.x / vp_sz.x, vp_pt.y / vp_sz.y)
	var uv_stage := Vector2(
		(suv.x - _pet_trim_uv.x) / maxf(_pet_span_uv.x, 0.0001),
		(suv.y - _pet_trim_uv.y) / maxf(_pet_span_uv.y, 0.0001)
	)
	return Vector2(uv_stage.x * float(_compact_pet_sz.x), uv_stage.y * float(_compact_pet_sz.y))


func _pet_vp_to_stage_ui(vp_pt: Vector2) -> Vector2:
	return _pet_vp_to_stage_phys(vp_pt) / maxf(1.0, _ui_scale_f)


func _apply_stage_geometry(compact_sz: Vector2i) -> void:
	var safe_compact := Vector2i(maxi(160, compact_sz.x), maxi(200, compact_sz.y))
	_compact_pet_sz = safe_compact
	var full_sz := _resolve_active_window_size(safe_compact)
	var pm := _compute_pet_pixel_metrics(safe_compact)
	pet_px_per_m = float(pm["px_per_m"])
	pet_pixel_scale = int(pm["logical_scale"])
	pet_phys_pixel_scale = int(pm["phys_scale"])
	_pet_trim_uv = pm["trim_uv"] as Vector2
	_pet_span_uv = pm["span_uv"] as Vector2
	var vp_target := pm["vp_size"] as Vector2i
	if _pet_viewport != null and is_instance_valid(_pet_viewport):
		if _pet_viewport.size != vp_target:
			_pet_viewport.size = vp_target
	var stage_f := Vector2(float(safe_compact.x), float(safe_compact.y))
	var full_f := Vector2(float(full_sz.x), float(full_sz.y))
	if _stage_rect != null and is_instance_valid(_stage_rect):
		_stage_rect.position = Vector2.ZERO
		_stage_rect.size = stage_f
	if _overlay_ctrl != null and is_instance_valid(_overlay_ctrl):
		_overlay_ctrl.position = Vector2.ZERO
		_overlay_ctrl.size = full_f
	_sync_pixel_pipeline_materials()
	if _pet_cam != null and _mirror_actor != null:
		_update_pet_camera(0.0, true)
	_compute_control_layout()
	_sync_chrome_layers()


func _get_pet_stage_ui_size() -> Vector2:
	if _compact_pet_sz.x >= 64 and _compact_pet_sz.y >= 64:
		return Vector2(float(_compact_pet_sz.x), float(_compact_pet_sz.y)) / maxf(1.0, _ui_scale_f)
	return Vector2(BASE_SIZES[zoom_index])


func _get_overlay_size() -> Vector2:
	if _overlay_ctrl != null and _overlay_ctrl.size.x >= 64.0 and _overlay_ctrl.size.y >= 64.0:
		return _overlay_ctrl.size / maxf(1.0, _ui_scale_f)
	return _get_pet_stage_ui_size()


func _compute_control_layout() -> void:
	var stage_vs := _get_pet_stage_ui_size()
	var bar_h := 30.0
	var btn_h := 24.0
	var pad_x := 5.0
	var pad_y := roundf((bar_h - btn_h) * 0.5)
	var gap := 4.0
	var ret_w := maxf(98.0, ceilf(M.measure_text_px("返回小岛", 12)) + 36.0)
	var zm_w := 24.0
	var bar_w := pad_x * 2.0 + ret_w + gap + zm_w + gap + zm_w
	var bar_x := roundf((stage_vs.x - bar_w) * 0.5)
	var bar_y := roundf(stage_vs.y - bar_h - 10.0)
	_toolbar_rect_ui = Rect2(bar_x, bar_y, bar_w, bar_h)
	_btn_return_ui = Rect2(bar_x + pad_x, bar_y + pad_y, ret_w, btn_h)
	_btn_zoom_out_ui = Rect2(_btn_return_ui.end.x + gap, bar_y + pad_y, zm_w, btn_h)
	_btn_zoom_in_ui = Rect2(_btn_zoom_out_ui.end.x + gap, bar_y + pad_y, zm_w, btn_h)

	var ov_vs := _get_overlay_size()
	var has_confirm := _has_desktop_confirm()
	if has_confirm:
		var qm := 4.0 if ov_vs.y < 216.0 else 12.0
		var qx := roundf(stage_vs.x + 4.0)
		var qw := float(CHAT_DRAWER_BASE_W)
		if qx + qw > ov_vs.x:
			qx = maxf(4.0, roundf(ov_vs.x - qw - 4.0))
			qw = minf(qw, maxf(120.0, ov_vs.x - qx - 4.0))
		var qy := qm
		var max_qh := maxf(120.0, ov_vs.y - qm * 2.0)
		var qh := clampf(maxf(184.0, stage_vs.y - qm * 2.0), minf(184.0, max_qh), max_qh)
		_confirm_rect_ui = Rect2(qx, qy, qw, qh)
		var qpad := 8.0
		var qhdr_h := 24.0
		_confirm_close_rect_ui = Rect2(qx + qw - qpad - 24.0, qy + qpad, 24.0, qhdr_h)
		var qfoot_h := 26.0
		var qfoot_y := qy + qh - qpad - qfoot_h
		_confirm_cancel_rect_ui = Rect2()
		_confirm_approve_rect_ui = Rect2(qx + qpad, qfoot_y, qw - qpad * 2.0, qfoot_h)
		var qprev_y := qy + qpad + qhdr_h + 6.0
		var qprev_h := maxf(32.0, qfoot_y - 22.0 - qprev_y)
		_confirm_preview_rect_ui = Rect2(qx + qpad, qprev_y, qw - qpad * 2.0, qprev_h)
	else:
		_confirm_rect_ui = Rect2()
		_confirm_close_rect_ui = Rect2()
		_confirm_preview_rect_ui = Rect2()
		_confirm_cancel_rect_ui = Rect2()
		_confirm_approve_rect_ui = Rect2()

	if _chat_open:
		var cm := 4.0 if ov_vs.y < 216.0 else 12.0
		var cx := roundf(stage_vs.x + 4.0)
		var cw := float(CHAT_DRAWER_BASE_W)
		if cx + cw > ov_vs.x:
			cx = maxf(4.0, roundf(ov_vs.x - cw - 4.0))
			cw = minf(cw, maxf(120.0, ov_vs.x - cx - 4.0))
		var cy := cm
		var max_ch := maxf(120.0, ov_vs.y - cm * 2.0)
		var ch := clampf(maxf(168.0, stage_vs.y - cm * 2.0), minf(168.0, max_ch), max_ch)
		_chat_rect_ui = Rect2(cx, cy, cw, ch)
		var pad := 8.0
		var hdr_h := 24.0
		var close_w := 24.0
		_chat_close_rect_ui = Rect2(cx + cw - pad - close_w, cy + pad, close_w, hdr_h)
		var set_w := 44.0
		_chat_settings_rect_ui = Rect2(_chat_close_rect_ui.position.x - 4.0 - set_w, cy + pad, set_w, hdr_h)
		if _playable_resident_ids().size() > 1:
			var bind_w := 40.0
			_chat_bind_rect_ui = Rect2(_chat_settings_rect_ui.position.x - 4.0 - bind_w, cy + pad, bind_w, hdr_h)
		else:
			_chat_bind_rect_ui = Rect2()
		var foot_h := 26.0
		var foot_y := cy + ch - pad - foot_h
		var send_w := 44.0
		_chat_send_rect_ui = Rect2(cx + cw - pad - send_w, foot_y, send_w, foot_h)
		var comp: Variant = _get_companion()
		var cur_x := cx + pad
		var show_scr := comp != null and bool(comp.call("is_ready")) and bool(comp.call("is_screen_read_authorized_for_active_target")) and bool(comp.get("remote_screen_enabled"))
		if show_scr:
			var scr_w := foot_h
			_chat_screen_rect_ui = Rect2(cur_x, foot_y, scr_w, foot_h)
			cur_x = _chat_screen_rect_ui.end.x + 4.0
		else:
			_chat_screen_rect_ui = Rect2()
		var show_apps := comp != null and bool(comp.call("is_ready")) and bool(comp.call("is_app_read_authorized_for_active_target"))
		if show_apps:
			var app_w := foot_h
			_chat_apps_rect_ui = Rect2(cur_x, foot_y, app_w, foot_h)
			cur_x = _chat_apps_rect_ui.end.x + 4.0
		else:
			_chat_apps_rect_ui = Rect2()
		var inp_w := maxf(44.0, _chat_send_rect_ui.position.x - 4.0 - cur_x)
		_chat_composer_rect_ui = Rect2(cur_x, foot_y, inp_w, foot_h)
		var log_y := cy + pad + hdr_h + 6.0
		var log_h := maxf(24.0, foot_y - 6.0 - log_y)
		_chat_log_rect_ui = Rect2(cx + pad, log_y, cw - pad * 2.0, log_h)
		if _chat_composer != null:
			var rname_ph := String(comp.call("get_bound_resident_name")).strip_edges() if (comp != null and comp.has_method("get_bound_resident_name")) else "麦麦"
			if rname_ph.is_empty():
				rname_ph = "麦麦"
			var want_ph := M.fit_text_px("和%s聊点什么" % rname_ph, maxf(48.0, _chat_composer_rect_ui.size.x - 16.0), 12)
			if _chat_composer.placeholder_text != want_ph:
				_chat_composer.placeholder_text = want_ph
			_chat_composer_base_pos = Vector2(roundf(_chat_composer_rect_ui.position.x * _ui_scale_f), roundf(_chat_composer_rect_ui.position.y * _ui_scale_f))
			var k_ch := clampf(IsleMotionScript.ease_out_ui(_chat_vis_t), 0.0, 1.0)
			var dx_ch := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - k_ch) * -6.0)
			_chat_composer.position = Vector2(roundf(_chat_composer_base_pos.x + dx_ch * _ui_scale_f), _chat_composer_base_pos.y)
			_chat_composer.size = _chat_composer_rect_ui.size * _ui_scale_f
			_chat_composer.add_theme_font_size_override("font_size", M.snap_font_size(int(roundf(12.0 * _ui_scale_f))))
			_chat_composer.visible = is_active and not has_confirm
			_chat_composer.modulate = Color(1.0, 1.0, 1.0, k_ch if (is_active and not has_confirm) else 1.0)
	else:
		_chat_sb_dragging = false
		if _chat_vis_t <= 0.01:
			_clear_chat_layout_rects()
		if _chat_composer != null:
			_chat_composer.visible = false
			_chat_composer.modulate = Color(1.0, 1.0, 1.0, 1.0)


func _build_context_menu_layout() -> void:
	if not _menu_open:
		if _menu_vis_t <= 0.01:
			_menu_items_ui.clear()
			_menu_rect_ui = Rect2()
		return
	_menu_items_ui.clear()
	_menu_rect_ui = Rect2()
	var vs := _get_overlay_size()
	var comp: Variant = _get_companion()
	var can_read_scr := comp != null and bool(comp.call("is_ready")) and bool(comp.call("is_screen_read_authorized_for_active_target")) and bool(comp.get("remote_screen_enabled"))
	var can_share_apps := comp != null and bool(comp.call("is_ready")) and bool(comp.call("is_app_read_authorized_for_active_target"))
	var defs: Array[Dictionary] = [
		{"id": "toggle_chat", "label": "收起聊天" if _chat_open else "聊天", "icon": "chat", "enabled": true, "tone": "mint"},
	]
	if _playable_resident_ids().size() > 1:
		defs.append({"id": "cycle_pet_resident", "label": "桌宠:%s" % get_pet_resident_name(), "icon": "users", "enabled": true, "tone": "normal"})
	if can_read_scr:
		defs.append({"id": "read_screen", "label": "看一眼屏幕", "icon": "", "enabled": not bool(comp.get("reading_screen")), "tone": "normal"})
	if can_share_apps:
		defs.append({"id": "share_apps", "label": "看看我在用什么", "icon": "", "enabled": not bool(comp.get("sending")), "tone": "normal"})
	defs.append({"id": "open_companion_settings", "label": "陪伴设置", "icon": "", "enabled": true, "tone": "normal"})
	defs.append({"id": "return_isle", "label": "返回小岛", "icon": "home", "enabled": true, "tone": "normal"})
	var zoom_out_def := {"id": "zoom_out", "label": "- 缩小", "icon": "", "enabled": zoom_index > 0, "tone": "normal"}
	var zoom_in_def := {"id": "zoom_in", "label": "+ 放大", "icon": "", "enabled": zoom_index < BASE_SIZES.size() - 1, "tone": "normal"}
	var max_label_w := 0.0
	for df in defs:
		var extra_ic := 18.0 if not String(df.get("icon", "")).is_empty() else 0.0
		max_label_w = maxf(max_label_w, ceilf(M.measure_text_px(String(df.get("label", "")), 12)) + extra_ic)
	var zoom_pair_w := ceilf(M.measure_text_px(String(zoom_out_def["label"]), 12)) + ceilf(M.measure_text_px(String(zoom_in_def["label"]), 12)) + 28.0
	var mw := clampf(maxf(max_label_w + 34.0, zoom_pair_w), 124.0, minf(196.0, maxf(124.0, vs.x - 16.0)))
	var row_count := defs.size() + 1
	var row_h := 24.0
	var pad := 6.0
	var gap := 4.0
	var mh := pad * 2.0 + float(row_count) * row_h + float(maxi(0, row_count - 1)) * gap
	var margin_y := 8.0
	if mh > vs.y - margin_y * 2.0:
		margin_y = 4.0
		pad = 4.0
		gap = 2.0
		var avail_h := maxf(64.0, vs.y - margin_y * 2.0)
		row_h = clampf(floorf((avail_h - pad * 2.0 - float(maxi(0, row_count - 1)) * gap) / float(maxi(1, row_count))), 18.0, 24.0)
		mh = pad * 2.0 + float(row_count) * row_h + float(maxi(0, row_count - 1)) * gap
	var mx := clampf(roundf(_menu_anchor_ui.x - mw * 0.5), 8.0, maxf(8.0, vs.x - mw - 8.0))
	var my := clampf(roundf(_menu_anchor_ui.y - mh * 0.5), margin_y, maxf(margin_y, vs.y - mh - margin_y))
	_menu_rect_ui = Rect2(mx, my, mw, mh)
	var item_w := mw - pad * 2.0
	for i in range(defs.size()):
		var item := defs[i]
		var has_ic := not String(item.get("icon", "")).is_empty()
		var max_tw := maxf(36.0, item_w - (28.0 if has_ic else 12.0))
		item["label"] = M.fit_text_px(String(item.get("label", "")), max_tw, 12)
		item["rect"] = Rect2(mx + pad, my + pad + float(i) * (row_h + gap), item_w, row_h)
		_menu_items_ui.append(item)
	var split_gap := 4.0
	var half_w := floorf((item_w - split_gap) * 0.5)
	var right_w := item_w - half_w - split_gap
	var zoom_y := my + pad + float(defs.size()) * (row_h + gap)
	zoom_out_def["label"] = M.fit_text_px(String(zoom_out_def["label"]), maxf(24.0, half_w - 8.0), 12)
	zoom_out_def["rect"] = Rect2(mx + pad, zoom_y, half_w, row_h)
	_menu_items_ui.append(zoom_out_def)
	zoom_in_def["label"] = M.fit_text_px(String(zoom_in_def["label"]), maxf(24.0, right_w - 8.0), 12)
	zoom_in_def["rect"] = Rect2(mx + pad + half_w + split_gap, zoom_y, right_w, row_h)
	_menu_items_ui.append(zoom_in_def)


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {}
	if _toolbar_visible:
		hits["return"] = _btn_return_ui
		if zoom_index > 0:
			hits["zoom_out"] = _btn_zoom_out_ui
		if zoom_index < BASE_SIZES.size() - 1:
			hits["zoom_in"] = _btn_zoom_in_ui
	if _has_desktop_confirm():
		hits["confirm_close"] = _confirm_close_rect_ui
		hits["confirm_cancel"] = _confirm_cancel_rect_ui
		hits["confirm_approve"] = _confirm_approve_rect_ui
	elif _chat_open:
		hits["chat_close"] = _chat_close_rect_ui
		hits["chat_settings"] = _chat_settings_rect_ui
		if _chat_bind_rect_ui.has_area():
			hits["chat_bind"] = _chat_bind_rect_ui
		hits["chat_send"] = _chat_send_rect_ui
		if _chat_screen_rect_ui.has_area():
			hits["chat_screen"] = _chat_screen_rect_ui
		if _chat_apps_rect_ui.has_area():
			hits["chat_apps"] = _chat_apps_rect_ui
		if _chat_sb_thumb_ui.has_area():
			hits["chat_sb_thumb"] = _chat_sb_thumb_ui.grow(2.0)
		for i in range(_chat_moment_hits_ui.size()):
			hits["chat_moment_%d" % i] = _chat_moment_hits_ui[i]["rect"] as Rect2
	if _menu_open:
		for it in _menu_items_ui:
			if bool(it.get("enabled", true)):
				hits["menu_%s" % String(it["id"])] = it["rect"] as Rect2
	return hits


func trigger_desktop_click_feedback() -> Dictionary:
	## Pure desktop-companion reaction: plays chirp, visual hop/blink, and desktop bubble without
	## altering island player_actor position, bubble, or interrupting hero_life / autonomy.
	var now_ms := Time.get_ticks_msec()
	if _local_last_click_ms > 0 and (now_ms - _local_last_click_ms) <= 2200:
		_local_click_combo += 1
	else:
		_local_click_combo = 1
	_local_last_click_ms = now_ms

	var pa: ValleyResidentActor = _resolve_pet_source_actor(false)
	var is_sleeping := false
	var is_seated := false
	var is_fishing := false
	var is_reading := false
	if pa != null and is_instance_valid(pa):
		is_sleeping = bool(pa.get_meta("resting_on_bed", false)) or pa.active_activity_posture == "napping"
		is_seated = pa.is_seated_or_seating()
		is_fishing = not pa.get_fishing_motion_phase().is_empty()
		is_reading = pa.equipped_prop_id == "book" and (pa.active_activity_posture == "reading" or is_seated)

	var emote := "heart"
	if is_sleeping:
		emote = "sleep" if (_local_click_combo % 2 == 1) else "heart"
		_local_blink_timer = 0.25
	elif is_fishing:
		emote = "fish" if _local_click_combo == 1 else "sparkle"
		_local_blink_timer = 0.18
	elif is_reading:
		emote = "book" if _local_click_combo == 1 else "heart"
		_local_blink_timer = 0.18
	else:
		if not is_seated:
			_local_hop_dur = 0.28 if _local_click_combo >= 3 else 0.24
			_local_hop_timer = _local_hop_dur
		_local_blink_timer = 0.16
		match _local_click_combo % 3:
			1: emote = "heart"
			2: emote = "happy"
			_: emote = "music"

	_local_bubble_emote = emote
	_local_bubble_ttl = 1.9
	last_click_emote = emote
	last_click_feedback_count += 1
	_wake_pet_fps()
	ToyboxSfx.play_resident_chirp(pet_resident_id, self)
	var comp: Variant = _get_companion()
	if _is_companion_bound_to_pet() and comp != null and comp.has_method("notify_pet_clicked"):
		comp.call("notify_pet_clicked", is_sleeping)
	_queue_overlay_redraw()
	return {"ok": true, "emote": emote, "combo": _local_click_combo, "sleeping": is_sleeping, "pet_resident_id": pet_resident_id}


func set_dragging_for_test(active: bool) -> void:
	_dragging = active
	_pet_presenter.set_dragging(active)
	if _mirror_actor != null and kernel != null:
		var pa: ValleyResidentActor = _resolve_pet_source_actor(false)
		var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
		if active:
			_drag_weight = 1.0
			_drag_clock = 0.35
		else:
			_drag_weight = 0.0
			_drag_clock = 0.0
		if pa != null:
			var st := PetStateScript.State.DRAGGING if _drag_weight > 0.001 else PetStateScript.State.IDLE
			_mirror_actor.sync_desktop_pet_mirror_from(pa, 0.016, cat, st, _drag_weight, _drag_clock, _local_hop_timer, _local_hop_dur, _local_blink_timer > 0.0, _cam_cur_pitch, true, pixelation_enabled)


func _on_overlay_mouse_entered() -> void:
	_hover_inside = true
	_wake_pet_fps()
	if not _toolbar_visible:
		_toolbar_visible = true
		_request_passthrough_refresh(0)
	_queue_overlay_redraw()


func _on_overlay_mouse_exited() -> void:
	_hover_inside = false
	_kstate.reset(_overlay_ctrl)
	# Leaving the silhouette also happens on the way to the toolbar.
	# The global cursor check in _process owns its visibility.
	_queue_overlay_redraw()


func _in_hover_area(point: Vector2) -> bool:
	var body := _last_mirror_char_rect.grow(10.0 * _ui_scale_f)
	if _last_mirror_char_rect.has_area() and body.has_point(point):
		return true
	if _toolbar_visible and _toolbar_rect_ui.has_area():
		var bar := Rect2(_toolbar_rect_ui.position * _ui_scale_f, _toolbar_rect_ui.size * _ui_scale_f)
		# Keep the bar reachable across the transparent gap without claiming those clicks.
		if _last_mirror_char_rect.has_area() and body.end.y < bar.position.y:
			bar = bar.expand(Vector2(bar.position.x, body.end.y))
		if bar.grow(6.0 * _ui_scale_f).has_point(point):
			return true
	if _has_desktop_confirm() and _confirm_rect_ui.grow(6.0).has_point(point / _ui_scale_f):
		return true
	if _chat_open and _chat_rect_ui.grow(6.0).has_point(point / _ui_scale_f):
		return true
	return _menu_open and _menu_rect_ui.grow(6.0).has_point(point / _ui_scale_f)


func _on_root_focus_exited() -> void:
	_chat_sb_dragging = false
	_chat_sb_drag.reset()
	if _lmb_down or _dragging:
		_finish_pointer_release(false)
	if _menu_open:
		_menu_open = false
		_request_passthrough_refresh(1)
	_queue_overlay_redraw()


func _wake_pet_fps() -> void:
	_idle_throttle_acc = 0.0
	if current_pet_max_fps != PET_MAX_FPS:
		current_pet_max_fps = PET_MAX_FPS
		if is_active and _is_graphical_host():
			Engine.max_fps = PET_MAX_FPS


func _is_pet_motion_active(pa: ValleyResidentActor) -> bool:
	if _lmb_down or _dragging or _drag_weight > 0.001 or _hover_inside or _intro_bar_ttl > 0.0:
		return true
	if _menu_open or _chat_open or _has_desktop_confirm() or _passthrough_dirty:
		return true
	if _local_hop_timer > 0.0 or _local_blink_timer > 0.0 or _local_bubble_ttl > 0.0:
		return true
	if pa != null and is_instance_valid(pa):
		if pa.state == ActorScript.State.WALKING or pa.pet_presentation_weight > 0.01:
			return true
		if not pa.get_tool_action_kind().is_empty():
			return true
		if pa.get_fishing_motion_phase() in ["casting", "biting", "reeling"]:
			return true
	var comp: Variant = _get_companion()
	if comp != null:
		if bool(comp.get("is_thinking")) or bool(comp.get("sending")) or bool(comp.get("reading_screen")):
			return true
		var bg_v: Variant = comp.get("_desktop_bg_jobs")
		if bg_v is Array and not (bg_v as Array).is_empty():
			return true
	return false


func _sync_pet_dynamic_fps(delta: float, pa: ValleyResidentActor) -> void:
	var ui_anim := (
		(_toolbar_vis_t > 0.001 and _toolbar_vis_t < 0.999)
		or (_menu_vis_t > 0.001 and _menu_vis_t < 0.999)
		or (_chat_vis_t > 0.001 and _chat_vis_t < 0.999)
	)
	if ui_anim or _is_pet_motion_active(pa):
		_wake_pet_fps()
		return
	_idle_throttle_acc += maxf(delta, 0.0)
	var target_fps := PET_IDLE_MAX_FPS if _idle_throttle_acc >= PET_IDLE_HOLD_SEC else PET_MAX_FPS
	if current_pet_max_fps != target_fps:
		current_pet_max_fps = target_fps
		if is_active and _is_graphical_host():
			Engine.max_fps = target_fps


func _input(event: InputEvent) -> void:
	if not is_active or event == null:
		return
	if _chat_sb_dragging and (event is InputEventMouseMotion or event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventScreenDrag):
		var inv_s_in := 1.0 / maxf(1.0, _ui_scale_f)
		var ev_sb: InputEvent = event
		if event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag:
			ev_sb = event.xformed_by(Transform2D(0.0, Vector2(inv_s_in, inv_s_in), 0.0, Vector2.ZERO))
		var sres_in := _handle_chat_scrollbar_event(ev_sb)
		if bool(sres_in.get("consumed", false)):
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
			return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			_wake_pet_fps()
			var comp_focused := _chat_composer != null and _chat_composer.visible and _chat_composer.has_focus()
			match ke.keycode:
				KEY_ESCAPE:
					if _has_desktop_confirm():
						_reject_desktop_confirm()
					elif _menu_open:
						_menu_open = false
						_request_passthrough_refresh(1)
						_queue_overlay_redraw()
					elif _chat_open:
						close_chat_drawer()
					else:
						exit_mode()
					if get_viewport() != null:
						get_viewport().set_input_as_handled()
					return
				KEY_ENTER, KEY_KP_ENTER:
					if _has_desktop_confirm():
						_approve_desktop_confirm()
						if get_viewport() != null:
							get_viewport().set_input_as_handled()
						return
				KEY_EQUAL, KEY_KP_ADD:
					if not comp_focused:
						step_zoom(1)
						if get_viewport() != null:
							get_viewport().set_input_as_handled()
						return
				KEY_MINUS, KEY_KP_SUBTRACT:
					if not comp_focused:
						step_zoom(-1)
						if get_viewport() != null:
							get_viewport().set_input_as_handled()
						return


func _on_overlay_gui_input(event: InputEvent) -> void:
	if not is_active or event == null:
		return
	_wake_pet_fps()
	_compute_control_layout()
	_build_context_menu_layout()
	if _chat_open and not _has_desktop_confirm() and not _chat_sb_track_ui.has_area():
		_update_chat_scrollbar_metrics()
	var inv_s := 1.0 / maxf(1.0, _ui_scale_f)
	var ev_ui: InputEvent = event
	if event is InputEventMouse or event is InputEventGesture or event is InputEventScreenTouch or event is InputEventScreenDrag:
		ev_ui = event.xformed_by(Transform2D(0.0, Vector2(inv_s, inv_s), 0.0, Vector2.ZERO))
	if _chat_open and not _has_desktop_confirm():
		var sb_res := _handle_chat_scrollbar_event(ev_ui)
		if bool(sb_res.get("consumed", false)):
			_overlay_ctrl.accept_event()
			return
	elif _chat_sb_dragging:
		_chat_sb_dragging = false
		_chat_sb_drag.reset()
	if _kstate.update(_overlay_ctrl, ev_ui, _collect_hit_rects()):
		_queue_chrome_layers_redraw()
	IsleScrollbarDragScript.apply_cursor(_overlay_ctrl, [_chat_sb_drag])

	if ev_ui is InputEventMagnifyGesture:
		var mg := ev_ui as InputEventMagnifyGesture
		var now_m := Time.get_ticks_msec()
		if _last_magnify_ms > 0 and now_m - _last_magnify_ms > 360:
			_magnify_accum = 0.0
		_last_magnify_ms = now_m
		if mg.factor > 0.001 and not is_equal_approx(mg.factor, 1.0):
			_magnify_accum += log(mg.factor)
			if _magnify_accum >= 0.14:
				_magnify_accum = 0.0
				step_zoom(1)
			elif _magnify_accum <= -0.14:
				_magnify_accum = 0.0
				step_zoom(-1)
		_overlay_ctrl.accept_event()
		return

	if ev_ui is InputEventPanGesture:
		var pg := ev_ui as InputEventPanGesture
		if absf(pg.delta.y) > 0.0005 and absf(pg.delta.y) >= absf(pg.delta.x) * 0.45:
			var now_p := Time.get_ticks_msec()
			if _last_pan_ms > 0 and now_p - _last_pan_ms > 300:
				_pan_zoom_accum = 0.0
			_last_pan_ms = now_p
			_pan_zoom_accum += pg.delta.y
			if _pan_zoom_accum <= -1.2:
				_pan_zoom_accum = 0.0
				step_zoom(1)
			elif _pan_zoom_accum >= 1.2:
				_pan_zoom_accum = 0.0
				step_zoom(-1)
			_overlay_ctrl.accept_event()
			return

	if ev_ui is InputEventMouseButton:
		var mb := ev_ui as InputEventMouseButton
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed and not _lmb_down:
			if _chat_open and _chat_rect_ui.has_point(mp):
				_chat_stick_to_bottom = false
				_chat_scroll_offset = maxf(0.0, _chat_scroll_offset - 26.0)
				_queue_overlay_redraw()
			else:
				step_zoom(1)
			_overlay_ctrl.accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed and not _lmb_down:
			if _chat_open and _chat_rect_ui.has_point(mp):
				_chat_scroll_offset = minf(_chat_max_scroll, _chat_scroll_offset + 26.0)
				_chat_stick_to_bottom = (_chat_scroll_offset >= _chat_max_scroll - 4.0)
				_queue_overlay_redraw()
			else:
				step_zoom(-1)
			_overlay_ctrl.accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_menu_open = not _menu_open
			_menu_anchor_ui = mp
			if DisplayServer.get_name() == "headless":
				_menu_vis_t = 1.0 if _menu_open else 0.0
			_build_context_menu_layout()
			_sync_chrome_layers()
			_request_passthrough_refresh(1)
			_queue_overlay_redraw()
			_overlay_ctrl.accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				# 1. Context menu items take priority when open
				if _menu_open:
					for it in _menu_items_ui:
						if (it["rect"] as Rect2).has_point(mp) and bool(it.get("enabled", true)):
							var act_id := String(it["id"])
							_menu_open = false
							if DisplayServer.get_name() == "headless":
								_menu_vis_t = 0.0
							_sync_chrome_layers()
							_request_passthrough_refresh(1)
							_execute_menu_action(act_id)
							_overlay_ctrl.accept_event()
							return
					_menu_open = false
					if DisplayServer.get_name() == "headless":
						_menu_vis_t = 0.0
					_sync_chrome_layers()
					_request_passthrough_refresh(1)
					_queue_overlay_redraw()
				# 1a. Desktop pre-send confirmation card takes top priority (light-dismiss on outside click)
				if _has_desktop_confirm():
					if _confirm_rect_ui.has_point(mp):
						if _confirm_approve_rect_ui.has_point(mp):
							_approve_desktop_confirm()
							_overlay_ctrl.accept_event()
							return
						if _confirm_close_rect_ui.has_point(mp):
							_reject_desktop_confirm()
							_overlay_ctrl.accept_event()
							return
						_overlay_ctrl.accept_event()
						return
					_reject_desktop_confirm()
					_overlay_ctrl.accept_event()
					return
				# 1b. Floating chat drawer interactions
				if _chat_open and _chat_rect_ui.has_point(mp):
					if _chat_close_rect_ui.has_point(mp):
						close_chat_drawer()
						_overlay_ctrl.accept_event()
						return
					if _chat_settings_rect_ui.has_point(mp):
						_open_companion_settings_from_pet()
						_overlay_ctrl.accept_event()
						return
					if _chat_bind_rect_ui.has_area() and _chat_bind_rect_ui.has_point(mp):
						_cycle_companion_bound_resident()
						_overlay_ctrl.accept_event()
						return
					if _chat_send_rect_ui.has_point(mp):
						_submit_desktop_chat()
						_overlay_ctrl.accept_event()
						return
					if _chat_screen_rect_ui.has_area() and _chat_screen_rect_ui.has_point(mp):
						_trigger_desktop_screen_read()
						_overlay_ctrl.accept_event()
						return
					if _chat_apps_rect_ui.has_area() and _chat_apps_rect_ui.has_point(mp):
						_trigger_desktop_apps_share()
						_overlay_ctrl.accept_event()
						return
					for mh in _chat_moment_hits_ui:
						if (mh["rect"] as Rect2).has_point(mp):
							var comp_m: Variant = _get_companion()
							if comp_m != null and comp_m.has_method("send_moment_chat"):
								var mres: Dictionary = comp_m.call("send_moment_chat", String(mh.get("summary", ""))) as Dictionary
								_chat_feedback_text = "" if bool(mres.get("ok", false)) else String(mres.get("error", "请先连接 MaiBot"))
								ValleyPocketUiTheme.play_sfx("confirm" if bool(mres.get("ok", false)) else "deny", self)
								_queue_overlay_redraw()
							_overlay_ctrl.accept_event()
							return
					_overlay_ctrl.accept_event()
					return
				# 2. Hover toolbar buttons
				if _toolbar_visible and _toolbar_rect_ui.has_point(mp):
					if _btn_return_ui.has_point(mp):
						ValleyPocketUiTheme.play_sfx("confirm", self)
						exit_mode()
						_overlay_ctrl.accept_event()
						return
					if _btn_zoom_out_ui.has_point(mp):
						step_zoom(-1)
						_overlay_ctrl.accept_event()
						return
					if _btn_zoom_in_ui.has_point(mp):
						step_zoom(1)
						_overlay_ctrl.accept_event()
						return
				# 3. Begin potential drag / click on the character
				var root_win := _get_root_window()
				_lmb_down = true
				_dragging = false
				_drag_down_mouse = DisplayServer.mouse_get_position() if _is_graphical_host() else Vector2i(int(mp.x), int(mp.y))
				_drag_start_win_pos = root_win.position if root_win != null else Vector2i.ZERO
				_overlay_ctrl.accept_event()
				return
			else:
				_finish_pointer_release(true)
				_overlay_ctrl.accept_event()
				return


func _execute_menu_action(act_id: String) -> void:
	match act_id:
		"toggle_chat":
			toggle_chat_drawer()
		"cycle_pet_resident":
			cycle_pet_resident(1)
			ValleyPocketUiTheme.play_sfx("tab", self)
		"read_screen":
			_trigger_desktop_screen_read()
		"share_apps":
			_trigger_desktop_apps_share()
		"open_companion_settings":
			_open_companion_settings_from_pet()
		"return_isle":
			ValleyPocketUiTheme.play_sfx("confirm", self)
			exit_mode()
		"zoom_in":
			step_zoom(1)
		"zoom_out":
			step_zoom(-1)


func _open_companion_settings_from_pet() -> void:
	ValleyPocketUiTheme.play_sfx("tab", self)
	exit_mode()
	if kernel != null and is_instance_valid(kernel):
		var uir: Variant = kernel.get("ui_root")
		if uir != null and uir.has_method("open_settings"):
			uir.call("open_settings", "maibot")


func _trigger_desktop_screen_read() -> void:
	var comp: Variant = _get_companion()
	if comp == null or not comp.has_method("trigger_screen_read"):
		return
	var sr: Dictionary = comp.call("trigger_screen_read") as Dictionary
	_chat_feedback_text = "正在准备截图预览…" if bool(sr.get("pending_async", false)) else ("请预览截图并确认发送" if bool(sr.get("pending_confirm", false)) else ("已请求看一眼屏幕" if bool(sr.get("ok", false)) else String(sr.get("error", "无法读取屏幕"))))
	ValleyPocketUiTheme.play_sfx("confirm" if bool(sr.get("ok", false)) else "deny", self)
	_queue_overlay_redraw()


func _trigger_desktop_apps_share() -> void:
	var comp: Variant = _get_companion()
	if comp == null or not comp.has_method("trigger_apps_share"):
		return
	var ar: Dictionary = comp.call("trigger_apps_share") as Dictionary
	_chat_feedback_text = "正在读取运行中的应用…" if bool(ar.get("pending_async", false)) else ("请确认要分享的应用列表" if bool(ar.get("pending_confirm", false)) else ("已分享当前运行应用" if bool(ar.get("ok", false)) else String(ar.get("error", "无法分享应用"))))
	ValleyPocketUiTheme.play_sfx("confirm" if bool(ar.get("ok", false)) else "deny", self)
	_queue_overlay_redraw()


func _approve_desktop_confirm() -> void:
	var comp: Variant = _get_companion()
	if comp == null or not comp.has_method("approve_pending_desktop_confirm"):
		return
	var res: Dictionary = comp.call("approve_pending_desktop_confirm") as Dictionary
	_chat_feedback_text = "已确认发送" if bool(res.get("ok", false)) else String(res.get("error", "发送失败"))
	ValleyPocketUiTheme.play_sfx("confirm" if bool(res.get("ok", false)) else "deny", self)
	_queue_overlay_redraw()


func _reject_desktop_confirm() -> void:
	var comp: Variant = _get_companion()
	if comp == null or not comp.has_method("reject_pending_desktop_confirm"):
		return
	comp.call("reject_pending_desktop_confirm", "用户取消了本次发送")
	_chat_feedback_text = "已取消发送"
	ValleyPocketUiTheme.play_sfx("close", self)
	_queue_overlay_redraw()


func _finish_pointer_release(allow_click: bool) -> void:
	if not _lmb_down and not _dragging:
		return
	var was_dragging := _dragging
	_lmb_down = false
	_dragging = false
	_pet_presenter.set_dragging(false)
	var root_win := _get_root_window()
	if was_dragging:
		if root_win != null and _can_manage_native_window():
			_remembered_pet_pos = root_win.position
			_has_remembered_pet_pos = true
			if OS.get_name() != "Windows" and not last_passthrough_polygon.is_empty():
				root_win.mouse_passthrough_polygon = last_passthrough_polygon
		_request_passthrough_refresh(2)
	elif allow_click:
		trigger_desktop_click_feedback()
	_queue_overlay_redraw()


func _request_passthrough_refresh(wait_frames: int = 2) -> void:
	_passthrough_dirty = true
	_passthrough_wait_frames = maxi(_passthrough_wait_frames, wait_frames)


func _update_pet_camera(delta: float, instant: bool = false) -> void:
	if _pet_cam == null or _mirror_actor == null:
		return
	var is_lying := bool(_mirror_actor.get_meta("resting_on_bed", false))
	var is_seated := _mirror_actor.is_seated_or_seating() and not is_lying
	var is_umb := _mirror_actor.equipped_prop_id in ["umbrella", "rain_umbrella"]
	var is_rod := _mirror_actor.equipped_prop_id.begins_with("fishing_rod")
	var target_size := 3.65
	var target_y := 1.24
	var target_pitch := -12.0
	if pixelation_enabled and _pet_viewport != null and is_instance_valid(_pet_viewport) and _pet_viewport.size.y >= 16:
		# Strict texel-locked ortho height (32 px/m fine detail at normal/large sizes, 24/16 px/m at compact mini sizes)
		var ppm := maxf(1.0, pet_px_per_m)
		target_size = float(_pet_viewport.size.y) / ppm
		var stage_h_ui := float(maxi(1, _compact_pet_sz.y)) / maxf(1.0, _ui_scale_f)
		var ui_px_per_m := float(maxi(1, pet_pixel_scale)) * ppm
		var vis_h_m := stage_h_ui / maxf(1.0, ui_px_per_m)
		var hero_h_ui := 2.35 * ui_px_per_m
		var usable_h_ui := maxf(48.0, stage_h_ui - 80.0)
		var feet_bot_ui := 46.0 + maxf(0.0, (usable_h_ui - hero_h_ui) * 0.42)
		var stand_y := clampf(vis_h_m * 0.5 - (feet_bot_ui / maxf(1.0, ui_px_per_m)), 1.05, 1.80)
		target_y = stand_y
		if is_lying:
			target_y = clampf(stand_y - 0.56, 0.56, 0.78)
			target_pitch = -22.0
		elif is_umb:
			target_y = stand_y + 0.44
			target_pitch = -12.0
		elif is_rod:
			target_y = stand_y + 0.06
			target_pitch = -13.0
		elif is_seated:
			target_y = maxf(0.92, stand_y - 0.22)
			target_pitch = -13.0
	else:
		if is_lying:
			target_size = 4.08
			target_y = 0.62
			target_pitch = -22.0
		elif is_umb:
			target_size = 4.38
			target_y = 1.56
			target_pitch = -12.0
		elif is_rod:
			target_size = 4.12
			target_y = 1.36
			target_pitch = -13.0
		elif is_seated:
			target_size = 3.55
			target_y = 1.02
			target_pitch = -13.0

	if pixelation_enabled:
		# Never interpolate ortho size in pixelated mode so texel density stays locked with zero mixels.
		_cam_cur_size = target_size
	if instant or delta <= 0.0:
		_cam_cur_size = target_size
		_cam_cur_y = target_y
		_cam_cur_pitch = target_pitch
	else:
		var k := 1.0 - exp(-9.0 * delta)
		if not pixelation_enabled:
			_cam_cur_size = lerpf(_cam_cur_size, target_size, k)
		_cam_cur_y = lerpf(_cam_cur_y, target_y, k)
		_cam_cur_pitch = lerpf(_cam_cur_pitch, target_pitch, k)

	_pet_cam.size = _cam_cur_size
	_pet_cam.rotation_degrees = Vector3(_cam_cur_pitch, 0.0, 0.0)
	var raw_cam_pos := Vector3(0.0, _cam_cur_y, 0.0) + _pet_cam.basis.z * 10.0
	if pixelation_enabled:
		var texel_m := 1.0 / maxf(1.0, pet_px_per_m)
		var cam_local := _pet_cam.basis.inverse() * raw_cam_pos
		cam_local.x = roundf(cam_local.x / texel_m) * texel_m
		cam_local.y = roundf(cam_local.y / texel_m) * texel_m
		cam_local.z = roundf(cam_local.z / texel_m) * texel_m
		_pet_cam.position = _pet_cam.basis * cam_local
	else:
		_pet_cam.position = raw_cam_pos


func _process(delta: float) -> void:
	if not is_active:
		return
	if kernel == null or not is_instance_valid(kernel):
		exit_mode(true)
		return
	var pa: ValleyResidentActor = _resolve_pet_source_actor(false)
	if pa == null or not is_instance_valid(pa):
		return

	# 0. Complete deferred fullscreen -> windowed -> transparent pet window transition cleanly
	var root_win := _get_root_window()
	if _pending_fullscreen_apply and root_win != null:
		_windowed_timeout -= delta
		if root_win.mode != Window.MODE_WINDOWED:
			if _windowed_timeout <= 0.0:
				exit_mode()
				kernel.ui_root.show_toast("请退出全屏后再开启桌宠")
			return
		# Preserve the native restore frame, not the fullscreen display dimensions.
		_saved_win["size"] = root_win.size
		_saved_win["position"] = root_win.position
		_saved_win["borderless"] = root_win.borderless
		_pending_fullscreen_apply = false
		_apply_pet_window_flags(root_win, _pending_pet_sz, _pending_pet_pos)
		_apply_stage_geometry(_pending_pet_sz)
		_request_passthrough_refresh(3)

	# 1. Handle active window dragging across screens with smooth clamping (NEVER while dragging chat scrollbar!)
	if _lmb_down and not _chat_sb_dragging and _can_manage_native_window() and root_win != null and not _pending_fullscreen_apply:
		var cur_mouse := DisplayServer.mouse_get_position()
		var d := cur_mouse - _drag_down_mouse
		if not _dragging and Vector2(float(d.x), float(d.y)).length() > DRAG_THRESHOLD_PX:
			_dragging = true
			_menu_open = false
			root_win.mouse_passthrough_polygon = PackedVector2Array()
			_pet_presenter.set_dragging(true)
		if _dragging:
			var next_pos := _clamp_window_pos_to_screen(_drag_start_win_pos + d, root_win.size, cur_mouse)
			root_win.position = next_pos
		if (DisplayServer.mouse_get_button_state() & MOUSE_BUTTON_MASK_LEFT) == 0:
			_finish_pointer_release(true)

	var overlay_dirty := false
	# 1b. Poll global cursor hover so unfocused macOS/Windows desktop pets still reveal [返回小岛] on hover
	if _can_manage_native_window() and root_win != null and not _pending_fullscreen_apply and not _dragging:
		var m_global := DisplayServer.mouse_get_position()
		var local_m := Vector2(float(m_global.x - root_win.position.x), float(m_global.y - root_win.position.y))
		var in_win := local_m.x >= 0.0 and local_m.y >= 0.0 and local_m.x <= float(root_win.size.x) and local_m.y <= float(root_win.size.y)
		var in_hit := in_win and _in_hover_area(local_m)
		# On Windows a native polygon also clips the actual pixels of animated
		# limbs and bubbles. Toggle whole-window passthrough by cursor instead.
		if OS.get_name() == "Windows" and not _lmb_down and not last_passthrough_polygon.is_empty():
			var pass_mouse := not Geometry2D.is_point_in_polygon(local_m, last_passthrough_polygon)
			if root_win.mouse_passthrough != pass_mouse:
				root_win.mouse_passthrough = pass_mouse
		if in_hit != _hover_inside:
			_hover_inside = in_hit
			if not _hover_inside:
				_kstate.reset(_overlay_ctrl)
			overlay_dirty = true

	# 2. Tick smooth desktop-only drag weight, click hop, blink & intro toolbar hold
	var drag_step := maxf(delta, 0.0) / PetStateScript.STATE_TRANSITION_SEC
	_drag_weight = move_toward(_drag_weight, 1.0 if _dragging else 0.0, drag_step)
	if _drag_weight > 0.001:
		_drag_clock += maxf(delta, 0.0)
	else:
		_drag_clock = 0.0

	if _local_hop_timer > 0.0:
		_local_hop_timer = maxf(0.0, _local_hop_timer - delta)
	if _local_blink_timer > 0.0:
		_local_blink_timer = maxf(0.0, _local_blink_timer - delta)
	if _local_bubble_ttl > 0.0:
		_local_bubble_ttl = maxf(0.0, _local_bubble_ttl - delta)
		if _local_bubble_ttl <= 0.0:
			_local_bubble_emote = ""

	if _intro_bar_ttl > 0.0:
		_intro_bar_ttl = maxf(0.0, _intro_bar_ttl - delta)
		if _intro_bar_ttl <= 0.0 and not _hover_inside and not _menu_open:
			if _toolbar_visible:
				_toolbar_visible = false
				_request_passthrough_refresh(0)
				overlay_dirty = true

	var want_toolbar := (_hover_inside or _intro_bar_ttl > 0.0 or _menu_open) and not _dragging
	if want_toolbar != _toolbar_visible:
		_toolbar_visible = want_toolbar
		_request_passthrough_refresh(0)
		overlay_dirty = true

	var want_tb := 1.0 if _toolbar_visible else 0.0
	var want_mn := 1.0 if _menu_open else 0.0
	var want_ch := 1.0 if (_chat_open or _has_desktop_confirm()) else 0.0
	var prev_tb := _toolbar_vis_t
	var prev_mn := _menu_vis_t
	var prev_ch := _chat_vis_t
	if DisplayServer.get_name() == "headless":
		_toolbar_vis_t = want_tb
		_menu_vis_t = want_mn
		_chat_vis_t = want_ch
	else:
		var dt := maxf(delta, 0.0)
		var tb_dur := TOOLBAR_ENTER_DUR_S if want_tb > _toolbar_vis_t else TOOLBAR_EXIT_DUR_S
		var mn_dur := MENU_ENTER_DUR_S if want_mn > _menu_vis_t else MENU_EXIT_DUR_S
		var ch_dur := CHAT_ENTER_DUR_S if want_ch > _chat_vis_t else CHAT_EXIT_DUR_S
		_toolbar_vis_t = move_toward(_toolbar_vis_t, want_tb, dt / tb_dur)
		_menu_vis_t = move_toward(_menu_vis_t, want_mn, dt / mn_dur)
		_chat_vis_t = move_toward(_chat_vis_t, want_ch, dt / ch_dur)

	if not _menu_open and _menu_vis_t <= 0.01 and (_menu_rect_ui.has_area() or not _menu_items_ui.is_empty()):
		_menu_items_ui.clear()
		_menu_rect_ui = Rect2()
		overlay_dirty = true

	if not _chat_open and not _has_desktop_confirm() and _chat_vis_t <= 0.01:
		if _chat_rect_ui.has_area():
			_clear_chat_layout_rects()
			overlay_dirty = true
		if _chat_shrink_pending and not _dragging:
			_chat_shrink_pending = false
			_resize_for_chat_drawer_toggle()
			_request_passthrough_refresh(1)
			overlay_dirty = true

	if (
		not is_equal_approx(prev_tb, _toolbar_vis_t)
		or not is_equal_approx(prev_mn, _menu_vis_t)
		or not is_equal_approx(prev_ch, _chat_vis_t)
	):
		overlay_dirty = true

	_sync_chrome_layers()

	if _has_desktop_confirm():
		_confirm_tick_acc += maxf(delta, 0.0)
		if _confirm_tick_acc >= 0.25:
			_confirm_tick_acc = 0.0
			overlay_dirty = true

	_sync_pet_dynamic_fps(delta, pa)


	# 3. Mirror authoritative pet resident appearance, props, actions & poses every frame
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var drag_st := PetStateScript.State.DRAGGING if _drag_weight > 0.001 else PetStateScript.State.IDLE
	if drag_st == PetStateScript.State.IDLE and _is_companion_bound_to_pet():
		var comp_st: Variant = _get_companion()
		if comp_st != null and comp_st.has_method("has_live_agent_connection") and bool(comp_st.call("has_live_agent_connection")) and comp_st.get("presenter") != null and comp_st.presenter.get("machine") != null:
			var pst := int(comp_st.presenter.machine.state)
			if pst in [PetStateScript.State.THINKING, PetStateScript.State.TALKING]:
				drag_st = pst
	_mirror_actor.char_id = pet_resident_id
	_mirror_actor.sync_desktop_pet_mirror_from(
		pa,
		delta,
		cat,
		drag_st,
		_drag_weight,
		_drag_clock,
		_local_hop_timer,
		_local_hop_dur,
		_local_blink_timer > 0.0,
		_cam_cur_pitch,
		false,
		pixelation_enabled
	)
	_update_pet_camera(delta, false)

	# 4. Detect bubble or posture changes for crisp overlay redraw & throttled passthrough refresh
	var binfo := _resolve_active_bubble_info(pa)
	var bsig := "%s|%s|%s" % [String(binfo.get("emote", "")), String(binfo.get("full_text", binfo.get("text", ""))), String(binfo.get("kind", ""))]
	if bsig != _last_bubble_sig:
		_last_bubble_sig = bsig
		overlay_dirty = true
	elif not binfo.is_empty():
		overlay_dirty = true

	var psig := (
		(_mirror_actor.equipped_prop_id.hash() * 31)
		^ (_mirror_actor.get_fishing_motion_phase().hash() * 131)
		^ (1 if bool(_mirror_actor.get_meta("resting_on_bed", false)) else 0)
		^ (2 if _mirror_actor.is_seated_or_seating() else 0)
		^ (4 if _toolbar_visible else 0)
		^ (8 if _menu_open else 0)
		^ (16 if _chat_open else 0)
		^ (_mirror_actor._mirrored_appearance_rev * 173)
		^ (roundi(_mirror_actor.voxel_rig.rotation_degrees.y / 15.0) * 257)
		^ (roundi(_cam_cur_size * 10.0) * 509)
	)
	_passthrough_acc += delta
	if psig != _last_pose_sig and _passthrough_acc >= PASSTHROUGH_REFRESH_SEC:
		_last_pose_sig = psig
		_passthrough_acc = 0.0
		_request_passthrough_refresh(2)

	if _passthrough_dirty and not _dragging:
		if _passthrough_wait_frames > 0:
			_passthrough_wait_frames -= 1
		else:
			_passthrough_dirty = false
			_rebuild_passthrough_polygon()

	if overlay_dirty:
		_queue_overlay_redraw()


func _rebuild_passthrough_polygon() -> void:
	var root_win := _get_root_window()
	if root_win == null or _pet_viewport == null or not is_instance_valid(_pet_viewport):
		return
	var stage_sz := _compact_pet_sz if (_compact_pet_sz.x >= 16 and _compact_pet_sz.y >= 16) else _pet_viewport.size
	if stage_sz.x < 16 or stage_sz.y < 16:
		return
	var full_sz := Vector2i(int(roundf(_overlay_ctrl.size.x)), int(roundf(_overlay_ctrl.size.y))) if (_overlay_ctrl != null and _overlay_ctrl.size.x >= 16.0 and _overlay_ctrl.size.y >= 16.0) else stage_sz
	full_sz = Vector2i(maxi(stage_sz.x, full_sz.x), maxi(stage_sz.y, full_sz.y))
	var img: Image = null
	if _is_graphical_host():
		img = _pet_viewport.get_texture().get_image()
	var bitmap := BitMap.new()
	var rect := Rect2i(Vector2i.ZERO, full_sz)
	var stage_bounds := Rect2i(Vector2i.ZERO, stage_sz)
	var char_min_x := stage_sz.x
	var char_max_x := 0
	var char_min_y := stage_sz.y
	var char_max_y := 0
	var has_char_px := false

	if img != null and not img.is_empty():
		var img_sz := img.get_size()
		if pixelation_enabled and img_sz != stage_sz:
			# Fast low-res alpha readback mapped via exact _pet_vp_to_stage_phys (+1 vpx outline + 1 vpx click pad)
			var vp_bitmap := BitMap.new()
			vp_bitmap.create_from_image_alpha(img, 0.15)
			vp_bitmap.grow_mask(2 if outline_enabled else 1, Rect2i(Vector2i.ZERO, img_sz))
			bitmap.create(full_sz)
			for vy in range(img_sz.y):
				var vx := 0
				while vx < img_sz.x:
					if not vp_bitmap.get_bit(vx, vy):
						vx += 1
						continue
					var run_start := vx
					while vx < img_sz.x and vp_bitmap.get_bit(vx, vy):
						vx += 1
					var p0 := _pet_vp_to_stage_phys(Vector2(float(run_start), float(vy)))
					var p1 := _pet_vp_to_stage_phys(Vector2(float(vx), float(vy + 1)))
					var r_run := Rect2i(
						int(floorf(p0.x)),
						int(floorf(p0.y)),
						maxi(1, int(ceilf(p1.x)) - int(floorf(p0.x))),
						maxi(1, int(ceilf(p1.y)) - int(floorf(p0.y)))
					).intersection(stage_bounds)
					if r_run.size.x > 0 and r_run.size.y > 0:
						bitmap.set_bit_rect(r_run, true)
						char_min_x = mini(char_min_x, r_run.position.x)
						char_max_x = maxi(char_max_x, r_run.end.x)
						char_min_y = mini(char_min_y, r_run.position.y)
						char_max_y = maxi(char_max_y, r_run.end.y)
						has_char_px = true
		else:
			var alpha_img := img
			if full_sz != img_sz:
				alpha_img = Image.create_empty(full_sz.x, full_sz.y, false, Image.FORMAT_RGBA8)
				alpha_img.fill(Color(0, 0, 0, 0))
				if img.get_format() != Image.FORMAT_RGBA8:
					img.convert(Image.FORMAT_RGBA8)
				alpha_img.blit_rect(img, Rect2i(Vector2i.ZERO, img_sz), Vector2i.ZERO)
			bitmap.create_from_image_alpha(alpha_img, 0.15)
			bitmap.grow_mask(4 * _screen_scale_i, rect)
			var polys_char := bitmap.opaque_to_polygons(rect, 2.0)
			for p_arr in polys_char:
				for v in p_arr:
					char_min_x = mini(char_min_x, int(floorf(v.x)))
					char_max_x = maxi(char_max_x, int(ceilf(v.x)))
					char_min_y = mini(char_min_y, int(floorf(v.y)))
					char_max_y = maxi(char_max_y, int(ceilf(v.y)))
					has_char_px = true
	else:
		# Fallback body capsule for headless contract verification
		bitmap.create(full_sz)
		var fb := Rect2i(stage_sz.x / 4, stage_sz.y / 5, stage_sz.x / 2, (stage_sz.y * 3) / 5)
		bitmap.set_bit_rect(fb, true)
		char_min_x = fb.position.x
		char_max_x = fb.end.x
		char_min_y = fb.position.y
		char_max_y = fb.end.y
		has_char_px = true

	if has_char_px:
		_last_mirror_char_rect = Rect2(
			Vector2(float(char_min_x), float(char_min_y)),
			Vector2(float(maxi(1, char_max_x - char_min_x)), float(maxi(1, char_max_y - char_min_y)))
		)

	# Seamlessly connect visible hover toolbar, chat drawer & right-click mini menu into the single passthrough polygon
	if _toolbar_visible and _toolbar_rect_ui.has_area():
		var tb_phys := Rect2(_toolbar_rect_ui.position * _ui_scale_f, _toolbar_rect_ui.size * _ui_scale_f).grow(2.0 * _ui_scale_f)
		_stamp_connected_rect(bitmap, tb_phys, rect, has_char_px, char_min_x, char_max_x, char_min_y, char_max_y)
	if _has_desktop_confirm() and _confirm_rect_ui.has_area():
		var cf_phys := Rect2(_confirm_rect_ui.position * _ui_scale_f, _confirm_rect_ui.size * _ui_scale_f).grow(2.0 * _ui_scale_f)
		_stamp_connected_rect(bitmap, cf_phys, rect, has_char_px, char_min_x, char_max_x, char_min_y, char_max_y)
	if _chat_open and _chat_rect_ui.has_area():
		var ch_phys := Rect2(_chat_rect_ui.position * _ui_scale_f, _chat_rect_ui.size * _ui_scale_f).grow(2.0 * _ui_scale_f)
		_stamp_connected_rect(bitmap, ch_phys, rect, has_char_px, char_min_x, char_max_x, char_min_y, char_max_y)
	if _menu_open and _menu_rect_ui.has_area():
		var mn_phys := Rect2(_menu_rect_ui.position * _ui_scale_f, _menu_rect_ui.size * _ui_scale_f).grow(2.0 * _ui_scale_f)
		_stamp_connected_rect(bitmap, mn_phys, rect, has_char_px, char_min_x, char_max_x, char_min_y, char_max_y)

	var best_poly := PackedVector2Array()
	var best_area := 0.0
	for poly in bitmap.opaque_to_polygons(rect, 2.0):
		if poly.size() < 3:
			continue
		var b := Rect2(poly[0], Vector2.ZERO)
		for pt in poly:
			b = b.expand(pt)
		var area := b.get_area()
		if area > best_area:
			best_area = area
			best_poly = poly

	last_passthrough_polygon = best_poly
	if _can_manage_native_window() and not _dragging and OS.get_name() != "Windows":
		root_win.mouse_passthrough_polygon = best_poly


static func _stamp_connected_rect(bitmap: BitMap, r_f: Rect2, bounds: Rect2i, has_char: bool, cx0: int, cx1: int, cy0: int, cy1: int) -> void:
	var ri := Rect2i(
		int(floorf(r_f.position.x)),
		int(floorf(r_f.position.y)),
		int(ceilf(r_f.size.x)),
		int(ceilf(r_f.size.y))
	).intersection(bounds)
	if ri.size.x <= 0 or ri.size.y <= 0:
		return
	bitmap.set_bit_rect(ri, true)
	if not has_char:
		return
	# Bridge narrow gap between character silhouette and control bar so opaque_to_polygons returns 1 unified polygon
	var char_cx := (cx0 + cx1) / 2
	var char_cy := (cy0 + cy1) / 2
	var rect_cx := ri.position.x + ri.size.x / 2
	var rect_cy := ri.position.y + ri.size.y / 2
	var bx0 := mini(char_cx, rect_cx) - 4
	var bx1 := maxi(char_cx, rect_cx) + 4
	var by0 := mini(char_cy, rect_cy) - 4
	var by1 := maxi(char_cy, rect_cy) + 4
	var bridge := Rect2i(bx0, by0, maxi(8, bx1 - bx0), maxi(8, by1 - by0)).intersection(bounds)
	if bridge.size.x > 0 and bridge.size.y > 0:
		bitmap.set_bit_rect(bridge, true)


func _resolve_active_bubble_info(pa: ValleyResidentActor) -> Dictionary:
	if pa != null and is_instance_valid(pa) and not pa.active_bubble_info.is_empty():
		return pa.active_bubble_info
	var is_sleeping := pa != null and is_instance_valid(pa) and (bool(pa.get_meta("resting_on_bed", false)) or pa.active_activity_posture == "napping")
	var comp: Variant = _get_companion()
	var comp_live: bool = _is_companion_bound_to_pet() and comp != null and comp.has_method("has_live_agent_connection") and bool(comp.call("has_live_agent_connection"))
	if not is_sleeping and comp_live and bool(comp.get("is_thinking")):
		var cap_v: Variant = comp.get("activity_caption")
		var cap := String(cap_v).strip_edges() if cap_v != null else ""
		return {"emote": "question", "kind": "speech", "text": cap if not cap.is_empty() else "思考中…", "full_text": cap if not cap.is_empty() else "思考中…"}
	if _local_bubble_ttl > 0.0 and not _local_bubble_emote.is_empty():
		return {"emote": _local_bubble_emote, "kind": "speech", "text": "", "full_text": ""}
	return {}


func _emote_icon_and_color(emote_id: String) -> Array:
	var e := emote_id.strip_edges().to_lower()
	match e:
		"heart", "love", "like":
			return ["heart", Color("#D85858"), Color("#FFF7F3")]
		"music", "note", "sing":
			return ["music", Color("#4D8C8A"), Color("#F5FBFA")]
		"tea", "cup", "coffee", "food":
			return ["tea", Color("#B66E38"), Color("#FFFBF2")]
		"book", "read", "study":
			return ["book", Color("#4A6A80"), Color("#F7FAFC")]
		"fish":
			return ["fish", Color("#3C7298"), Color("#F3FAFC")]
		"leaf", "flower", "nature":
			return ["leaf", Color("#4C8A5B"), Color("#F6FBF5")]
		"check", "ok":
			return ["check", Color("#4C8A5B"), Color("#F6FBF5")]
		"question", "think":
			return ["question", Color("#4A6A80"), Color("#F6FAFD")]
		"alert", "exclamation", "tactical":
			return ["alert", Color("#C95B4B"), Color("#FFF7F4")]
		"sweat":
			return ["sweat", Color("#4E88A8"), Color("#F5FAFD")]
		"sleep", "zzz", "nap":
			return ["moon", Color("#4C72A8"), Color("#F6F8FC")]
		"sparkle", "star", "idea", "happy":
			return ["sparkle", Color("#C98A2E"), Color("#FFFDF4")]
		"chat", "greet", "wave":
			return ["chat", Color("#5B785A"), Color("#FBF9F0")]
		"water":
			return ["water", Color("#357BAE"), Color("#F3FAFE")]
		"gift":
			return ["gift", Color("#C8524C"), Color("#FFF7F3")]
		"apple":
			return ["apple", Color("#DC5C4E"), Color("#FFF8F5")]
	if e.is_empty() or e == "none":
		return ["", M.COL_INK_DEEP, M.COL_SCREEN]
	return ["sparkle", Color("#C98A2E"), M.COL_SCREEN]


func _resolve_icon_texture(icon_id: String, col: Color) -> Texture2D:
	if icon_id.is_empty():
		return null
	var dt := M.get_duotone_icon(icon_id, 12, false)
	if dt != null:
		return dt
	return M.get_duotone_icon("sparkle", 12, false, col, col)


func _wrap_pixel_lines(font: Font, text_s: String, fsize: int, max_w: float) -> PackedStringArray:
	var clean := text_s.replace("\r\n", " ").replace("\n", " ").replace("\r", " ").strip_edges()
	if clean.is_empty():
		return PackedStringArray()
	if font.get_string_size(clean, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= max_w:
		return PackedStringArray([clean])
	var lines := PackedStringArray()
	var cur := ""
	var consumed := 0
	var squeeze_limit := max_w + 14.0
	for i in range(clean.length()):
		var ch := clean.substr(i, 1)
		var cand := cur + ch
		if not cur.is_empty() and font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > max_w:
			if ch in KINSOKU_HEAD_FORBIDDEN:
				if font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= squeeze_limit:
					cur = cand
					continue
				if cur.length() >= 2:
					var split_h := cur.length() - 1
					while split_h > 1 and cur.substr(split_h, 1) in KINSOKU_HEAD_FORBIDDEN:
						split_h -= 1
					var head_keep := cur.substr(0, split_h)
					var carry_h := cur.substr(split_h)
					lines.append(head_keep)
					consumed += head_keep.length()
					cur = carry_h + ch
					if lines.size() >= 2:
						break
					continue
			var split_t := cur.length()
			while split_t > 1 and cur.substr(split_t - 1, 1) in KINSOKU_TAIL_FORBIDDEN:
				split_t -= 1
			if split_t < cur.length():
				var head_t := cur.substr(0, split_t)
				var carry_t := cur.substr(split_t)
				lines.append(head_t)
				consumed += head_t.length()
				cur = carry_t + ch
			else:
				lines.append(cur)
				consumed += cur.length()
				cur = ch
			if lines.size() >= 2:
				break
		else:
			cur = cand
	if not cur.is_empty() and lines.size() < 2:
		lines.append(cur)
		consumed += cur.length()
	if lines.size() == 2 and consumed < clean.length():
		var l1 := lines[1]
		while l1.length() > 0 and (
			font.get_string_size(l1 + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > max_w
			or l1.substr(l1.length() - 1, 1) in KINSOKU_TAIL_FORBIDDEN
		):
			l1 = l1.substr(0, l1.length() - 1)
		lines[1] = (l1 + "…") if not l1.is_empty() else "…"
	return lines


func _draw_overlay() -> void:
	if not is_active or _overlay_ctrl == null:
		return
	var ci := _overlay_ctrl
	var f := M.get_body_font()
	if f == null:
		return
	_compute_control_layout()
	_build_context_menu_layout()
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2(_ui_scale_f, _ui_scale_f))

	# 1. Synchronized overhead speech / emote / wish bubble (hidden while dragging)
	_last_bubble_rect_ui = Rect2()
	var pa: ValleyResidentActor = _resolve_pet_source_actor(false)
	var binfo := _resolve_active_bubble_info(pa)
	if not binfo.is_empty() and not _dragging:
		_draw_pet_bubble(ci, f, binfo)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_toolbar_layer() -> void:
	if not is_active or _toolbar_layer == null or _toolbar_vis_t <= 0.02 or not _toolbar_rect_ui.has_area():
		return
	var f := M.get_body_font()
	if f == null:
		return
	var k_pos := IsleMotionScript.ease_out_ui(_toolbar_vis_t)
	var dy := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - k_pos) * 4.0)
	var ci := _toolbar_layer
	ci.draw_set_transform(Vector2(0.0, dy) * _ui_scale_f, 0.0, Vector2(_ui_scale_f, _ui_scale_f))
	# 2. Compact hover control bar ([返回小岛] [-] [+]) right below the protagonist
	M.draw_chassis(ci, _toolbar_rect_ui, true, M.COL_PANEL)
	M.draw_icon_keycap(ci, _btn_return_ui, "home", "返回小岛", "mint", _kstate.is_pressed("return"), _kstate.is_hovered("return"))
	var can_out := zoom_index > 0
	var can_in := zoom_index < BASE_SIZES.size() - 1
	M.draw_icon_keycap(ci, _btn_zoom_out_ui, "", "-", "normal" if can_out else "locked", can_out and _kstate.is_pressed("zoom_out"), can_out and _kstate.is_hovered("zoom_out"))
	M.draw_icon_keycap(ci, _btn_zoom_in_ui, "", "+", "normal" if can_in else "locked", can_in and _kstate.is_pressed("zoom_in"), can_in and _kstate.is_hovered("zoom_in"))
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_chat_layer() -> void:
	if not is_active or _chat_layer == null or _chat_vis_t <= 0.02:
		return
	var f := M.get_body_font()
	if f == null:
		return
	var has_cf := _has_desktop_confirm() and _confirm_rect_ui.has_area()
	var has_ch := (not has_cf) and _chat_rect_ui.has_area()
	if not has_cf and not has_ch:
		return
	var k_pos := IsleMotionScript.ease_out_ui(_chat_vis_t)
	var dx := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - k_pos) * -6.0)
	var ci := _chat_layer
	ci.draw_set_transform(Vector2(dx, 0.0) * _ui_scale_f, 0.0, Vector2(_ui_scale_f, _ui_scale_f))
	# 2b. Lightweight floating desktop chat drawer (same session as island chat)
	if has_cf:
		_draw_desktop_confirm_card(ci, f)
	elif has_ch:
		_draw_desktop_chat_drawer(ci, f)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_menu_layer() -> void:
	if not is_active or _menu_layer == null or _menu_vis_t <= 0.02 or not _menu_rect_ui.has_area():
		return
	var f := M.get_body_font()
	if f == null:
		return
	var k_pos := IsleMotionScript.ease_out_ui(_menu_vis_t)
	var dy := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - k_pos) * 5.0)
	var ci := _menu_layer
	ci.draw_set_transform(Vector2(0.0, dy) * _ui_scale_f, 0.0, Vector2(_ui_scale_f, _ui_scale_f))
	# 3. Right-click mini context menu
	M.draw_chassis(ci, _menu_rect_ui, true, M.COL_PANEL)
	for it in _menu_items_ui:
		var r := it["rect"] as Rect2
		var aid := String(it["id"])
		var en := bool(it.get("enabled", true))
		var tone := String(it.get("tone", "normal")) if en else "locked"
		var mk := "menu_%s" % aid
		M.draw_icon_keycap(ci, r, String(it.get("icon", "")), String(it.get("label", "")), tone, en and _kstate.is_pressed(mk), en and _kstate.is_hovered(mk))
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_pet_bubble(ci: Control, font: Font, info: Dictionary) -> void:
	var vs := _get_pet_stage_ui_size()
	var fsize := 12
	var emote_s := String(info.get("emote", ""))
	var emote_l := emote_s.strip_edges().to_lower()
	var is_wish: bool = (String(info.get("kind", "")) == "wish") or emote_l.begins_with("wish:")
	var wish_icon := emote_l.substr(5) if emote_l.begins_with("wish:") else emote_l
	var text_s := "" if is_wish else String(info.get("full_text", info.get("text", ""))).strip_edges()
	var em_meta := _emote_icon_and_color(wish_icon if is_wish else emote_s)
	var em_icon := wish_icon if is_wish else String(em_meta[0])
	var em_col: Color = em_meta[1]
	var fill_col: Color = em_meta[2]

	var max_wrap_w := maxf(110.0, vs.x - 56.0)
	var lines := PackedStringArray()
	var pad_x := 10.0
	var pad_y := 6.0
	var ic_sz := 12.0
	var line_h := 16.0
	var has_icon := not em_icon.is_empty()
	var box_w := 36.0
	var box_h := 28.0

	if is_wish:
		has_icon = true
		box_w = 36.0
		box_h = 28.0
	else:
		lines = _wrap_pixel_lines(font, text_s, fsize, max_wrap_w)
		var text_w := 0.0
		for ln in lines:
			text_w = maxf(text_w, font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x)
		var icon_span := (ic_sz + 5.0 if not lines.is_empty() else ic_sz) if has_icon else 0.0
		box_w = roundf(clampf(pad_x * 2.0 + icon_span + text_w, 36.0, vs.x - 20.0))
		var content_h := maxf(ic_sz + 2.0, float(maxi(1, lines.size())) * line_h)
		box_h = roundf(pad_y * 2.0 + content_h)

	var anchor_sp := Vector2(vs.x * 0.5, vs.y * 0.24)
	if _pet_cam != null and _mirror_actor != null and _mirror_actor.is_inside_tree():
		var ainfo := _mirror_actor.get_bubble_anchor_info()
		var anc_w: Vector3 = ainfo.get("anchor_world", Vector3(0.0, 2.4, 0.0)) as Vector3
		var proj := _pet_cam.unproject_position(anc_w)
		if proj.is_finite():
			anchor_sp = _pet_vp_to_stage_ui(proj)
		if bool(_mirror_actor.get_meta("resting_on_bed", false)):
			anchor_sp.y -= 18.0

	var tail_h := 10.0 if is_wish else 7.0
	var bx := clampf(roundf(anchor_sp.x - box_w * 0.5), 10.0, maxf(10.0, vs.x - box_w - 10.0))
	var by := clampf(roundf(anchor_sp.y - box_h - tail_h - 4.0), 8.0, maxf(8.0, vs.y * 0.45 - box_h))
	var br := Rect2(bx, by, box_w, box_h)
	_last_bubble_rect_ui = Rect2(bx, by, box_w, box_h + tail_h)

	var ink := M.COL_LINE
	var bg := fill_col
	var drop := Color(0.29, 0.27, 0.23, 0.20)
	if is_wish:
		var w_border := Color("#7A5A43") if wish_icon in ["lamp", "soup", "fire"] else Color("#5A6858")
		var w_cush := Color("#F4E7D4") if wish_icon in ["lamp", "soup", "fire"] else Color("#E4EFE2")
		M._draw_round_box(ci, Rect2(bx + 2.0, by + 2.0, box_w, box_h), drop, Color(0, 0, 0, 0), 0, 10)
		M._draw_round_box(ci, br, M.COL_SCREEN, w_border, 1, 10)
		ci.draw_rect(Rect2(bx + 5.0, by + box_h - 4.0, box_w - 10.0, 2.0), w_cush, true)
		var d_tx := clampf(roundf(anchor_sp.x), bx + 10.0, bx + box_w - 10.0)
		M._draw_round_box(ci, Rect2(d_tx - 3.0, by + box_h + 2.0, 5.0, 5.0), M.COL_SCREEN, w_border, 1, 2)
		M._draw_round_box(ci, Rect2(d_tx - 1.0, by + box_h + 8.0, 3.0, 3.0), w_border, Color(0, 0, 0, 0), 0, 1)
		var w_tex := _resolve_icon_texture(em_icon, em_col)
		if w_tex != null:
			ci.draw_texture_rect(w_tex, Rect2(roundf(bx + (box_w - ic_sz) * 0.5), roundf(by + (box_h - ic_sz) * 0.5), ic_sz, ic_sz), false)
		return

	M._draw_round_box(ci, Rect2(bx + 1.0, by + 2.0, box_w, box_h), drop, Color(0, 0, 0, 0), 0, 6)
	M._draw_round_box(ci, br, bg, ink, 1, 6)
	var tx := clampf(roundf(anchor_sp.x), bx + 12.0, bx + box_w - 12.0)
	var ty := by + box_h
	var pts_bg := PackedVector2Array([Vector2(tx - 4.0, ty - 1.0), Vector2(tx + 4.0, ty - 1.0), Vector2(tx, ty + 5.0)])
	ci.draw_colored_polygon(pts_bg, bg)
	ci.draw_line(Vector2(tx - 4.0, ty), Vector2(tx, ty + 5.0), ink, 1.0)
	ci.draw_line(Vector2(tx + 4.0, ty), Vector2(tx, ty + 5.0), ink, 1.0)

	var content_x := bx + pad_x
	if has_icon:
		var ic_tex := _resolve_icon_texture(em_icon, em_col)
		if ic_tex != null:
			var ic_x := roundf(bx + (box_w - ic_sz) * 0.5) if lines.is_empty() else roundf(content_x)
			ci.draw_texture_rect(ic_tex, Rect2(ic_x, roundf(by + (box_h - ic_sz) * 0.5), ic_sz, ic_sz), false)
		content_x += ic_sz + 5.0

	var asc := font.get_ascent(fsize)
	for li in range(lines.size()):
		var ly := roundf(by + pad_y + float(li) * line_h + asc - 1.0)
		M.draw_text(ci, font, Vector2(roundf(content_x), ly), lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize, M.COL_INK_DEEP)


func _handle_chat_scrollbar_event(ev_ui: InputEvent) -> Dictionary:
	var sres := _chat_sb_drag.handle_event(ev_ui, Vector2.ZERO, _chat_scroll_offset, _chat_max_scroll)
	_chat_sb_dragging = _chat_sb_drag.is_dragging
	if _chat_sb_drag.thumb_rect.has_area():
		_chat_sb_thumb_ui = _chat_sb_drag.thumb_rect
	if bool(sres.get("changed", false)):
		_chat_scroll_offset = clampf(float(sres["scroll"]), 0.0, _chat_max_scroll)
		_chat_stick_to_bottom = (_chat_scroll_offset >= _chat_max_scroll - 2.0)
	if bool(sres.get("consumed", false)) or bool(sres.get("redraw", false)) or bool(sres.get("changed", false)):
		IsleScrollbarDragScript.apply_cursor(_overlay_ctrl, [_chat_sb_drag])
		_queue_overlay_redraw()
	return sres


func _apply_chat_scrollbar_drag_y(ui_y: float) -> void:
	if _chat_max_scroll <= 0.5 or not _chat_sb_track_ui.has_area():
		return
	var travel := maxf(1.0, _chat_sb_track_ui.size.y - _chat_sb_thumb_ui.size.y)
	var thumb_top := clampf(ui_y - _chat_sb_drag_grab_y, _chat_sb_track_ui.position.y, _chat_sb_track_ui.position.y + travel)
	var frac := clampf((thumb_top - _chat_sb_track_ui.position.y) / travel, 0.0, 1.0)
	_chat_scroll_offset = frac * _chat_max_scroll
	_chat_stick_to_bottom = (_chat_scroll_offset >= _chat_max_scroll - 2.0)
	_chat_sb_thumb_ui.position.y = roundf(_chat_sb_track_ui.position.y + travel * frac)


func _compute_chat_blocks_and_scroll(font: Font) -> Dictionary:
	var comp: Variant = _get_companion()
	var inner := Rect2(_chat_log_rect_ui.position + Vector2(7, 7), _chat_log_rect_ui.size - Vector2(22, 14))
	var feedback := _chat_feedback_text.strip_edges()
	if feedback.is_empty() and comp != null:
		feedback = String(comp.get("last_error")).strip_edges()
	if not feedback.is_empty():
		inner.size.y -= 12.0
	_chat_layout.ensure(comp, font, inner.size.x)
	var thinking_now := comp != null and bool(comp.get("is_thinking"))
	var total_h := _chat_layout.total_height + (28.0 if thinking_now else 0.0)
	_chat_max_scroll = maxf(0.0, total_h - inner.size.y)
	if _chat_stick_to_bottom:
		_chat_scroll_offset = _chat_max_scroll
	else:
		_chat_scroll_offset = clampf(_chat_scroll_offset, 0.0, _chat_max_scroll)
	if _chat_max_scroll > 0.5 and _chat_log_rect_ui.has_area():
		_chat_sb_track_ui = Rect2(_chat_log_rect_ui.end.x - 8.0, _chat_log_rect_ui.position.y + 5.0, 5.0, maxf(24.0, _chat_log_rect_ui.size.y - 10.0))
		var sb_content_h := maxf(1.0, inner.size.y + _chat_max_scroll)
		_chat_sb_drag.configure(_chat_sb_track_ui, sb_content_h, inner.size.y, _chat_scroll_offset, _chat_max_scroll, 18.0, 5.0)
		_chat_sb_thumb_ui = _chat_sb_drag.thumb_rect
		_chat_sb_dragging = _chat_sb_drag.is_dragging
	else:
		_chat_sb_track_ui = Rect2()
		_chat_sb_thumb_ui = Rect2()
		_chat_sb_dragging = false
		_chat_sb_drag.clear_geometry()
	var blocks := _chat_layout.visible_blocks(_chat_scroll_offset, inner.size.y)
	if thinking_now and _chat_layout.total_height < _chat_scroll_offset + inner.size.y:
		var caption := String(comp.get("activity_caption"))
		if caption.is_empty():
			caption = "%s正在思考…" % comp.call("get_bound_resident_name")
		caption = M.fit_text_px(caption, inner.size.x - 18.0, ChatLayout.FONT_SIZE)
		blocks.append({
			"who": "thinking", "lines": PackedStringArray([caption]), "y": _chat_layout.total_height,
			"w": M.measure_text_px(caption, ChatLayout.FONT_SIZE) + 18.0, "h": 22.0,
		})
	return {"inner": inner, "blocks": blocks, "feedback": feedback}


func _update_chat_scrollbar_metrics() -> void:
	if not _chat_open or not _chat_log_rect_ui.has_area():
		return
	var f := M.get_body_font()
	if f != null:
		_compute_chat_blocks_and_scroll(f)


func _draw_desktop_chat_drawer(ci: Control, font: Font) -> void:
	_chat_moment_hits_ui.clear()
	M.draw_chassis(ci, _chat_rect_ui, true, M.COL_PANEL)
	var comp: Variant = _get_companion()
	var rname := String(comp.call("get_bound_resident_name")) if (comp != null and comp.has_method("get_bound_resident_name")) else "麦麦"
	var ready_now := comp != null and bool(comp.call("is_ready"))
	var st_lbl := String(comp.call("get_status_label")) if (comp != null and comp.has_method("get_status_label")) else "未连接"

	# Header (hide offline "未连接" status suffix & dot — only display active/connecting/error status)
	var hx := _chat_rect_ui.position.x + 10.0
	var hy := _chat_rect_ui.position.y + 8.0
	var show_status := ready_now or (not st_lbl.is_empty() and st_lbl != "未连接")
	var title_x := hx
	var title_txt := rname
	if show_status:
		var dot_col: Color = M.COL_LED if ready_now else M.COL_HOT_SIDE
		M._draw_round_box(ci, Rect2(hx, hy + 8.0, 7.0, 7.0), dot_col, M.COL_LINE, 1, 3)
		title_x = hx + 12.0
		title_txt = "%s · %s" % [rname, st_lbl]
	var right_lim := _chat_bind_rect_ui.position.x if _chat_bind_rect_ui.has_area() else _chat_settings_rect_ui.position.x
	var max_tw := maxf(40.0, right_lim - title_x - 4.0)
	M.draw_text(ci, font, Vector2(title_x, M.text_baseline_y(hy, 24.0, 12)), M.fit_text_px(title_txt, max_tw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
	if _chat_bind_rect_ui.has_area():
		M.draw_icon_keycap(ci, _chat_bind_rect_ui, "", "切换", "normal", _kstate.is_pressed("chat_bind"), _kstate.is_hovered("chat_bind"))
	M.draw_icon_keycap(ci, _chat_settings_rect_ui, "", "设置", "normal", _kstate.is_pressed("chat_settings"), _kstate.is_hovered("chat_settings"))
	M.draw_icon_keycap(ci, _chat_close_rect_ui, "close", "", "normal", _kstate.is_pressed("chat_close"), _kstate.is_hovered("chat_close"))

	# Log screen well
	M._draw_round_box(ci, _chat_log_rect_ui, M.COL_SCREEN, M.COL_LINE, 1, 8)
	var layout_c := _compute_chat_blocks_and_scroll(font)
	var inner: Rect2 = layout_c["inner"] as Rect2
	var blocks: Array[Dictionary] = layout_c["blocks"] as Array[Dictionary]
	var fsize := ChatLayout.FONT_SIZE
	var line_h := _chat_layout.line_height
	if _chat_sb_track_ui.has_area() and _chat_sb_thumb_ui.has_area():
		M._draw_round_box(ci, _chat_sb_track_ui, Color("#EAE3D3"), Color("#CFC5B1"), 1, 2)
		var sb_col := M.COL_HOT if _chat_sb_dragging else (Color("#8C7D6A") if (_chat_sb_drag.is_hovered or _kstate.is_hovered("chat_sb_thumb")) else Color("#A89A84"))
		M._draw_round_box(ci, _chat_sb_thumb_ui, sb_col, M.COL_LINE, 1, 2)

	if blocks.is_empty():
		var empty_txt := "还没有聊天记录" if ready_now else "未连接麦麦"
		var elines := M.wrap_text_px(empty_txt, inner.size.x - 8.0, fsize)
		var ey := inner.position.y + maxf(14.0, (inner.size.y - float(elines.size()) * line_h) * 0.44)
		for ln in elines:
			M.draw_text(ci, font, Vector2(inner.position.x + 4.0, ey + font.get_ascent(fsize)), ln, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize, M.COL_SCREEN_DIM)
			ey += line_h
	else:
		for b in blocks:
			var y_cur := inner.position.y + float(b["y"]) - _chat_scroll_offset
			var who := String(b["who"])
			var bw := float(b["w"])
			var bh := float(b["h"])
			var bx := inner.position.x
			var fill_c := Color("#FCF9F1")
			var border_c := M.COL_LINE
			if who == "me":
				bx = inner.end.x - bw
				fill_c = Color("#E7F4E8")
				border_c = M.COL_ON_SIDE
			elif who == "moment":
				bw = inner.size.x
				fill_c = Color("#FDF6E7")
				border_c = Color("#D6B682")
			elif who == "thinking":
				fill_c = Color("#EEF4F8")
				border_c = Color("#8EA8BA")
			var br := Rect2(roundf(bx), roundf(y_cur), roundf(bw), roundf(bh))
			M._draw_round_box(ci, br.intersection(inner), fill_c, border_c, 1, 6)
			var lines := b["lines"] as PackedStringArray
			var ly := br.position.y + 5.0
			var visible_lines := _chat_layout.visible_lines(ly, lines.size(), inner)
			for li in range(visible_lines.x, visible_lines.y):
				M.draw_text(ci, font, Vector2(br.position.x + 7.0, M.text_baseline_y(ly + li * line_h, line_h, fsize)), lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize, M.COL_INK_DEEP)
			if who == "moment":
				var cta_w := 42.0
				var cta_r := Rect2(br.end.x - cta_w - 6.0, br.end.y - 19.0, cta_w, 15.0)
				if not inner.encloses(cta_r):
					continue
				var midx := _chat_moment_hits_ui.size()
				_chat_moment_hits_ui.append({"rect": cta_r, "summary": String(b.get("summary", ""))})
				M.draw_icon_keycap(ci, cta_r, "", "聊聊", "mint" if ready_now else "locked", _kstate.is_pressed("chat_moment_%d" % midx), _kstate.is_hovered("chat_moment_%d" % midx))

	var fb_s := String(layout_c["feedback"])
	if not fb_s.is_empty():
		var fb_r := Rect2(_chat_log_rect_ui.position.x + 4.0, _chat_log_rect_ui.end.y - 19.0, _chat_log_rect_ui.size.x - 8.0, 17.0)
		M._draw_round_box(ci, fb_r, Color("#FDF2EC"), Color("#DCA38A"), 1, 4)
		M.draw_text(ci, font, Vector2(fb_r.position.x + 5.0, M.text_baseline_y(fb_r.position.y, fb_r.size.y, 12)), M.fit_text_px(fb_s, fb_r.size.x - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_HOT_SIDE)

	# Footer buttons (compact icon-only duotone keys for camera / app_window)
	if _chat_screen_rect_ui.has_area():
		M.draw_icon_keycap(ci, _chat_screen_rect_ui, "camera", "", "normal", _kstate.is_pressed("chat_screen"), _kstate.is_hovered("chat_screen"))
	if _chat_apps_rect_ui.has_area():
		M.draw_icon_keycap(ci, _chat_apps_rect_ui, "app_window", "", "normal", _kstate.is_pressed("chat_apps"), _kstate.is_hovered("chat_apps"))
	var can_send := ready_now and not (comp != null and bool(comp.get("sending")))
	M.draw_icon_keycap(ci, _chat_send_rect_ui, "", "发送", "mint" if can_send else "locked", can_send and _kstate.is_pressed("chat_send"), can_send and _kstate.is_hovered("chat_send"))


func _draw_desktop_confirm_card(ci: Control, font: Font) -> void:
	var comp: Variant = _get_companion()
	var pending: Dictionary = comp.call("get_pending_desktop_confirm") as Dictionary if (comp != null and comp.has_method("get_pending_desktop_confirm")) else {}
	if pending.is_empty():
		return
	_sync_confirm_texture(pending)
	M.draw_chassis(ci, _confirm_rect_ui, true, M.COL_PANEL)
	var kind := String(pending.get("kind", "screen"))
	var hx := _confirm_rect_ui.position.x + 8.0
	var hy := _confirm_rect_ui.position.y + 8.0
	var title_s := "发送截图确认" if kind == "screen" else "分享应用确认"
	var rem_s := float(pending.get("remaining_sec", -1.0))
	if rem_s >= 0.0:
		title_s += " · %d秒" % maxi(1, int(ceilf(rem_s)))
	var max_tw := maxf(48.0, _confirm_close_rect_ui.position.x - hx - 4.0)
	M.draw_text(ci, font, Vector2(hx, M.text_baseline_y(hy, 24.0, 12)), M.fit_text_px(title_s, max_tw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
	M.draw_icon_keycap(ci, _confirm_close_rect_ui, "close", "", "normal", _kstate.is_pressed("confirm_close"), _kstate.is_hovered("confirm_close"))

	M._draw_round_box(ci, _confirm_preview_rect_ui, M.COL_SCREEN, M.COL_LINE, 1, 8)
	var inner := Rect2(_confirm_preview_rect_ui.position + Vector2(6.0, 6.0), _confirm_preview_rect_ui.size - Vector2(12.0, 12.0))
	if kind == "screen":
		if _confirm_tex != null and _confirm_tex.get_width() > 0 and _confirm_tex.get_height() > 0:
			var tw := float(_confirm_tex.get_width())
			var th := float(_confirm_tex.get_height())
			var sc := minf(inner.size.x / tw, inner.size.y / th)
			var dw := maxf(16.0, roundf(tw * sc))
			var dh := maxf(16.0, roundf(th * sc))
			var dr := Rect2(roundf(inner.position.x + (inner.size.x - dw) * 0.5), roundf(inner.position.y + (inner.size.y - dh) * 0.5), dw, dh)
			ci.draw_texture_rect(_confirm_tex, dr, false)
			ci.draw_rect(dr, M.COL_RULE, false, 1.0)
		var slbl := String(pending.get("screen_label", "主屏"))
		var sw := int(pending.get("width", 0))
		var sh := int(pending.get("height", 0))
		var meta := "%s · %d×%d" % [slbl, sw, sh] if (sw > 0 and sh > 0) else slbl
		M.draw_text(ci, font, Vector2(_confirm_preview_rect_ui.position.x + 2.0, _confirm_preview_rect_ui.end.y + 15.0), M.fit_text_px(meta, _confirm_preview_rect_ui.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_SCREEN_DIM)
	else:
		var entries: Array = pending.get("entries", []) as Array
		var line_h := 16.0
		var ly := inner.position.y + 13.0
		for i in range(entries.size()):
			if ly > inner.end.y:
				break
			var txt := "%d. %s" % [i + 1, String(entries[i])]
			M.draw_text(ci, font, Vector2(inner.position.x + 2.0, ly), M.fit_text_px(txt, inner.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
			ly += line_h
		var meta_a := "共 %d 个进程，仅发摘要" % int(pending.get("total_count", entries.size()))
		M.draw_text(ci, font, Vector2(_confirm_preview_rect_ui.position.x + 2.0, _confirm_preview_rect_ui.end.y + 15.0), M.fit_text_px(meta_a, _confirm_preview_rect_ui.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_SCREEN_DIM)

	M.draw_icon_keycap(ci, _confirm_approve_rect_ui, "", "确认发送", "coral", _kstate.is_pressed("confirm_approve"), _kstate.is_hovered("confirm_approve"))


func get_layout_audit() -> Dictionary:
	_compute_control_layout()
	_build_context_menu_layout()
	var issues: Array[String] = []
	var ov := 0
	var vs := _get_overlay_size()
	var bounds := Rect2(Vector2.ZERO, vs)
	if _menu_open and _menu_rect_ui.has_area():
		if not bounds.grow(0.5).encloses(_menu_rect_ui):
			issues.append("menu_overflow")
		for i in range(_menu_items_ui.size()):
			var ri := _menu_items_ui[i]["rect"] as Rect2
			if not _menu_rect_ui.grow(0.5).encloses(ri):
				issues.append("menu_item_overflow_%d" % i)
			for j in range(i + 1, _menu_items_ui.size()):
				var rj := _menu_items_ui[j]["rect"] as Rect2
				if ri.grow(-0.5).intersects(rj.grow(-0.5)):
					ov += 1
	if _chat_open and _chat_rect_ui.has_area():
		if not bounds.grow(0.5).encloses(_chat_rect_ui):
			issues.append("chat_overflow")
		var crects: Array[Rect2] = [_chat_close_rect_ui, _chat_settings_rect_ui, _chat_log_rect_ui, _chat_composer_rect_ui, _chat_send_rect_ui]
		if _chat_bind_rect_ui.has_area():
			crects.append(_chat_bind_rect_ui)
		if _chat_screen_rect_ui.has_area():
			crects.append(_chat_screen_rect_ui)
		if _chat_apps_rect_ui.has_area():
			crects.append(_chat_apps_rect_ui)
		for i in range(crects.size()):
			var rc := crects[i]
			if not rc.has_area():
				continue
			if not _chat_rect_ui.grow(0.5).encloses(rc):
				issues.append("chat_child_overflow_%d" % i)
			for j in range(i + 1, crects.size()):
				if crects[j].has_area() and rc.grow(-0.5).intersects(crects[j].grow(-0.5)):
					ov += 1
	return {
		"ok": issues.is_empty() and ov == 0,
		"overflow": issues.size(),
		"internal_overlaps": ov,
		"issues": issues,
		"menu_rect": _menu_rect_ui,
		"chat_rect": _chat_rect_ui,
		"chat_bind_rect": _chat_bind_rect_ui,
	}


func get_debug_snapshot() -> Dictionary:
	var root_win := _get_root_window()
	return {
		"is_active": is_active,
		"pet_resident_id": pet_resident_id,
		"pet_resident_name": get_pet_resident_name(),
		"pixelation_enabled": pixelation_enabled,
		"outline_enabled": outline_enabled,
		"pet_pixel_scale": pet_pixel_scale,
		"pet_phys_pixel_scale": pet_phys_pixel_scale,
		"pet_viewport_size": _pet_viewport.size if _pet_viewport != null else Vector2i.ZERO,
		"pet_compact_size": _compact_pet_sz,
		"pet_px_per_m": (float(_pet_viewport.size.y) / maxf(0.001, _pet_cam.size)) if (_pet_viewport != null and _pet_cam != null) else 0.0,
		"pet_post_active": _pet_post_quad != null and _pet_post_quad.visible,
		"pet_upscale_shader_active": _stage_rect != null and _stage_rect.material != null,
		"zoom_index": zoom_index,
		"dragging": _dragging,
		"drag_weight": _drag_weight,
		"toolbar_visible": _toolbar_visible,
		"menu_open": _menu_open,
		"passthrough_points": last_passthrough_polygon.size(),
		"mirror_char_id": _mirror_actor.char_id if _mirror_actor != null else "",
		"mirror_appearance_rev": _mirror_actor._mirrored_appearance_rev if _mirror_actor != null else -1,
		"mirror_equipped_prop": _mirror_actor.equipped_prop_id if _mirror_actor != null else "",
		"mirror_fishing_phase": _mirror_actor.get_fishing_motion_phase() if _mirror_actor != null else "",
		"mirror_posture": _mirror_actor.active_activity_posture if _mirror_actor != null else "",
		"mirror_lying": bool(_mirror_actor.get_meta("resting_on_bed", false)) if _mirror_actor != null else false,
		"mirror_seated": _mirror_actor.is_seated_or_seating() if _mirror_actor != null else false,
		"mirror_tool_action": _mirror_actor.get_tool_action_kind() if _mirror_actor != null else "",
		"last_bubble_sig": _last_bubble_sig,
		"click_feedback_count": last_click_feedback_count,
		"last_click_emote": last_click_emote,
		"window_size": root_win.size if root_win != null else Vector2i.ZERO,
		"window_position": root_win.position if root_win != null else Vector2i.ZERO,
		"window_transparent": root_win.transparent if root_win != null else false,
		"window_transparent_bg": root_win.transparent_bg if root_win != null else false,
		"window_borderless": root_win.borderless if root_win != null else false,
		"window_always_on_top": root_win.always_on_top if root_win != null else false,
		"window_mode": root_win.mode if root_win != null else Window.MODE_WINDOWED,
		"toolbar_rect": _toolbar_rect_ui,
		"return_btn_rect": _btn_return_ui,
		"bubble_rect": _last_bubble_rect_ui,
		"chat_open": _chat_open,
		"chat_rect": _chat_rect_ui,
		"desktop_confirm_open": _has_desktop_confirm(),
		"confirm_rect": _confirm_rect_ui,
		"current_pet_max_fps": current_pet_max_fps,
		"pet_idle_throttled": current_pet_max_fps == PET_IDLE_MAX_FPS,
		"trimmed_modals_count": last_trimmed_modals_count,
		"trimmed_thumbs_count": last_trimmed_thumbs_count,
		"companion_state": String(_get_companion().call("get_status_label")) if (_get_companion() != null and _get_companion().has_method("get_status_label")) else "",
		"companion_message_count": int((_get_companion().call("get_messages") as Array).size()) if (_get_companion() != null and _get_companion().has_method("get_messages")) else 0,
	}
