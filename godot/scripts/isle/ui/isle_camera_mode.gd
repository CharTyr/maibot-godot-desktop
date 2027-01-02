extends Control
class_name IsleCameraMode
## Upgraded MaiValley Polaroid Camera Studio (rounded Millennium craft):
##   - Rule-of-thirds composition grid, subtle center focus crosshair & crisp #FAF5E8 viewfinder brackets
##   - Strict Integer 3-step Focal Zoom (远 / 中 / 近 -> 3x / 4x / 5x) + Mouse Wheel
##   - Native MaiValley ±18° Left/Right Oblique Peek buttons + live Q/E & Right-Drag composition
##   - Real 3D Lighting Preview Pill (实景 / 晨 / 昼 / 昏 / 夜) emitting lighting_preview_requested(preset_idx)
##   - Curated Film Tone Filters (实景 / 暖金 / 晨雾 / 胶片)
##   - "看镜头" Pose button (hotkey G) emitting pose_requested() & "相册" button emitting open_album_requested()
##   - Indoor void auto-crop + Stage 8 authentic 2-stage Polaroid ejection (-5.0° -> -2.4° & #4B3B32 -> #D8C5AA -> 0)!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const BirdPhoto = preload("res://scripts/isle/pasture/bird_photo.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

signal photo_saved(photo_path: String)
signal polaroid_captured(photo_info: Dictionary)
signal mode_closed()
signal lighting_preview_requested(preset_idx: int)
signal pose_requested()
signal open_album_requested()
signal capture_bubbles_suppressed(suppressed: bool)
signal group_photo_preset_toggled(enabled: bool)
signal harbor_sync_shutter_requested()

const DEFAULT_PHOTOS_DIR := "user://isles/photos"
const PHOTO_SUBJECT_MAX_DIST_M: float = 18.0
const PHOTO_VIEWPORT_MIN_NORM: float = 0.06
const PHOTO_VIEWPORT_MAX_NORM: float = 0.94

const ZOOM_FACTORS: Array[float] = [4.0, 1.34, 1.0, 0.67]
const ZOOM_LABELS: Array[String] = ["最远", "远", "中", "近"]
const LIGHT_PRESETS: Array[Dictionary] = [
	{"idx": -1, "label": "实景", "icon": "sun"},
	{"idx": 0, "label": "晨", "icon": "dawn"},
	{"idx": 1, "label": "昼", "icon": "sun"},
	{"idx": 2, "label": "昏", "icon": "dusk"},
	{"idx": 3, "label": "夜", "icon": "moon"},
]
const FILTER_PRESETS: Array[Dictionary] = [
	{"id": "natural", "label": "原色", "tint": Color(0.2, 0.2, 0.2, 0.0)},
	{"id": "golden", "label": "暖金", "tint": Color(0.96, 0.78, 0.44, 0.14)},
	{"id": "mist", "label": "晨雾", "tint": Color(0.76, 0.88, 0.94, 0.14)},
	{"id": "vintage", "label": "胶片", "tint": Color(0.84, 0.68, 0.48, 0.18)},
]

const POLAROID_TOTAL_DUR: float = 4.20
const POLAROID_EJECT_DUR: float = 0.28
const POLAROID_VEIL_COLOR_DUR: float = 0.42
const POLAROID_DEVELOP_DUR: float = 0.88
const POLAROID_FADE_OUT_DUR: float = 0.24

var camera_rig: Variant = null
var onboarding: Variant = null
var clock: Variant = null
var kernel_ref: Variant = null
var harbor_excursion: Variant = null
var hud_ref: Control = null
var force_fail_for_test: bool = false
var allow_headless_capture_for_test: bool = false
var simulate_async_frame_for_test: bool = false
signal capture_failed()
var bird_click:Callable
var bird_aim:Callable
var bird_preview:Callable
var bird_preview_path=""
var bird_preview_rect=Rect2()
var bird_preview_uv:=Rect2(0,0,1,1)
const PhotoPrint = preload("res://scripts/isle/ui/isle_photo_print.gd")
var print_host: Control
var _print_view: PhotoPrint
var _print_grid: BirdPhoto.TiltedPrint
var bird_preview_transform=Transform2D.IDENTITY
var subject_context_provider: Callable = Callable()
var player_actor_ref: Variant = null
var world_props_ref: Variant = null
var interior_stage_ref: Variant = null

var is_open: bool = false
var _polaroid_only_mode: bool = false
var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _is_capturing: bool = false
var _auto_capture_queued: bool = false
var _capture_token: int = 0
var _auto_capture_saved_cam_snap: Dictionary = {}
var _auto_capture_borrowed_cam: bool = false
var _auto_capture_saved_group_flag: bool = false
var _auto_capture_is_harbor: bool = false
var _zoom_idx: int = 0
var _pre_open_zoom: float = -1.0
var _pre_open_cam_snap: Dictionary = {}
var group_photo_preset_active: bool = false
var harbor_group_photo_available: bool = false
var harbor_on_stage: bool = false
var photo_cue_cooldown_sec: float = 0.0
var photo_cd_active: bool = false
var photo_cd_number: int = 3
var photo_cd_from_name: String = ""
var _light_slot: int = 0
var _filter_idx: int = 0
var _flash_alpha: float = 0.0
var _pose_flash_t: float = 0.0

var _polaroid_visible: bool:
	get: return _print_grid != null
var _polaroid_caption: String = ""
var _polaroid_elapsed: float = 0.0

# Interactive hover & press feedback
var _hover_tag: String = ""
var _pressed_tag: String = ""

# Hitboxes
var _bar_rect: Rect2 = Rect2()
var _btn_left_rect: Rect2 = Rect2()
var _btn_right_rect: Rect2 = Rect2()
var _btn_zoom_rect: Rect2 = Rect2()
var _btn_light_rect: Rect2 = Rect2()
var _btn_filter_rect: Rect2 = Rect2()
var _btn_pose_rect: Rect2 = Rect2()
var _btn_shutter_rect: Rect2 = Rect2()
var _btn_album_rect: Rect2 = Rect2()
var _btn_close_rect: Rect2 = Rect2()
var _btn_group_cam_rect: Rect2 = Rect2()
var _btn_sync_shutter_rect: Rect2 = Rect2()


func _get_ui_pixel_scale() -> float:
	var par := get_parent()
	while par != null:
		if par.get("ui_pixel_scale") != null:
			return maxf(1.0, float(par.get("ui_pixel_scale")))
		par = par.get_parent()
	return 1.0


func _get_native_pixel_subviewport() -> SubViewport:
	if camera_rig != null:
		var gm: Variant = camera_rig.get("game")
		if gm != null:
			var svp: Variant = gm.get("sub_viewport")
			if svp is SubViewport and (svp as SubViewport).get_texture() != null:
				return svp as SubViewport
	return null


func _zoom_preset_steps() -> Array[int]:
	var min_s := 2
	var max_s := 8
	if camera_rig != null:
		if camera_rig.has_method("_min_pixel_scale"):
			min_s = maxi(1, int(camera_rig.call("_min_pixel_scale")))
		if camera_rig.has_method("_max_pixel_scale"):
			max_s = maxi(min_s, int(camera_rig.call("_max_pixel_scale")))
	var out: Array[int] = []
	var span := maxi(0, max_s - min_s)
	for i in range(ZOOM_LABELS.size()):
		var t := float(i) / float(maxi(1, ZOOM_LABELS.size() - 1))
		var s := mini(max_s, min_s + int(roundf(t * float(span))))
		if i > 0 and s <= out[i - 1] and out[i - 1] < max_s:
			s = out[i - 1] + 1
		out.append(s)
	return out


func _zoom_factor_for_idx(idx: int) -> float:
	var ci := clampi(idx, 0, ZOOM_LABELS.size() - 1)
	if camera_rig != null and camera_rig.has_method("_get_base_scale"):
		var base_s := float(maxi(1, int(camera_rig.call("_get_base_scale"))))
		var steps := _zoom_preset_steps()
		return base_s / float(maxi(1, steps[ci]))
	return ZOOM_FACTORS[ci]


func _sync_zoom_idx_from_rig() -> void:
	if camera_rig == null:
		return
	if camera_rig.get("pixel_scale_step") != null:
		var cur_s := int(camera_rig.get("pixel_scale_step"))
		var steps := _zoom_preset_steps()
		var best_si := 0
		var best_sd := 999
		for i in range(steps.size()):
			var d := absi(cur_s - steps[i])
			if d < best_sd:
				best_sd = d
				best_si = i
		_zoom_idx = best_si
		return
	var cur_z: float = float(camera_rig.get("zoom_scale")) if camera_rig.get("zoom_scale") != null else 4.0
	var best_i := 0
	var best_d := 1e9
	for i in range(ZOOM_FACTORS.size()):
		var ref_z := ZOOM_FACTORS[i]
		if i == 0 and camera_rig.has_method("default_outdoor_zoom"):
			ref_z = float(camera_rig.call("default_outdoor_zoom"))
		var d := absf(cur_z - ref_z)
		if d < best_d:
			best_d = d
			best_i = i
	_zoom_idx = best_i


func _get_capture_viewport() -> Viewport:
	if get_tree() != null and get_tree().root != null:
		return get_tree().root
	return get_viewport()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(_on_resized)
	visibility_changed.connect(_sync_print_visibility)
	tree_exiting.connect(_clear_print)


func _on_resized() -> void:
	if is_open or _polaroid_visible:
		_compute_layout()
		queue_redraw()


func setup(p_cam_rig: Variant, p_onboarding: Variant, p_clock: Variant, p_hud: Control) -> void:
	camera_rig = p_cam_rig
	onboarding = p_onboarding
	clock = p_clock
	hud_ref = p_hud


func bind_capture_context(p_provider: Callable) -> void:
	subject_context_provider = p_provider


func bind_scene_refs(p_player_actor: Variant, p_world_props: Variant = null, p_interior_stage: Variant = null) -> void:
	player_actor_ref = p_player_actor
	world_props_ref = p_world_props
	interior_stage_ref = p_interior_stage


func set_harbor_photo_context(on_harbor_outdoors: bool, on_stage: bool, cue_cooldown_s: float = 0.0) -> void:
	harbor_group_photo_available = on_harbor_outdoors
	harbor_on_stage = on_harbor_outdoors and on_stage
	photo_cue_cooldown_sec = maxf(0.0, cue_cooldown_s)
	if not on_harbor_outdoors:
		group_photo_preset_active = false
	if is_open:
		_compute_layout()
		queue_redraw()


func set_harbor_photo_countdown(active: bool, count_num: int = 3, from_name: String = "") -> void:
	photo_cd_active = active
	photo_cd_number = clampi(count_num, 1, 3)
	photo_cd_from_name = from_name.strip_edges()
	if is_open:
		_compute_layout()
		queue_redraw()


func toggle_group_photo_preset(force_state: int = -1) -> void:
	if not harbor_group_photo_available or camera_rig == null:
		return
	var next_on := (not group_photo_preset_active) if force_state < 0 else (force_state > 0)
	if next_on == group_photo_preset_active and force_state >= 0:
		return
	group_photo_preset_active = next_on
	if next_on:
		if _pre_open_cam_snap.is_empty() and camera_rig.has_method("capture_camera_state_snapshot"):
			_pre_open_cam_snap = camera_rig.call("capture_camera_state_snapshot") as Dictionary
		if camera_rig.has_method("apply_harbor_group_photo_preset"):
			camera_rig.call("apply_harbor_group_photo_preset", true)
		_sync_zoom_idx_from_rig()
	elif not _pre_open_cam_snap.is_empty() and camera_rig.has_method("restore_camera_state_snapshot"):
		camera_rig.call("restore_camera_state_snapshot", _pre_open_cam_snap, false)
		_sync_zoom_idx_from_rig()
	ValleyPocketUiTheme.play_sfx("tab", self)
	group_photo_preset_toggled.emit(group_photo_preset_active)
	if is_open:
		_compute_layout()
		queue_redraw()


static func detect_framed_subjects(
	cam: Camera3D,
	residents: Array,
	viewport_size: Vector2,
	focus_pos: Vector3 = Vector3.INF,
	max_dist_m: float = PHOTO_SUBJECT_MAX_DIST_M,
	min_norm: float = PHOTO_VIEWPORT_MIN_NORM,
	max_norm: float = PHOTO_VIEWPORT_MAX_NORM
) -> Dictionary:
	## Projects residents within <= max_dist_m and normalized viewport [min_norm..max_norm] for mai_valley_photo_v2 sidecars.
	## Also extracts structured `remote_peers` records for Public Harbor group photos!
	var framed_set: Dictionary = {}
	var local_non_remote_ids: Array[String] = []
	var remote_peer_map: Dictionary = {}
	var details: Array[Dictionary] = []
	if cam == null or viewport_size.x <= 1.0 or viewport_size.y <= 1.0:
		var empty_subj: Array[String] = []
		var empty_peers: Array[Dictionary] = []
		return {
			"subjects": empty_subj,
			"is_duo_shot": false,
			"is_harbor_group_shot": false,
			"remote_peers": empty_peers,
			"subject_details": details,
		}

	var is_ortho := cam.projection == Camera3D.PROJECTION_ORTHOGONAL
	var cam_pos := cam.global_position
	var cam_fwd := -cam.global_basis.z

	for rv in residents:
		if not (rv is Dictionary):
			continue
		var rd := rv as Dictionary
		if rd.has("visible") and not bool(rd.get("visible", true)):
			continue
		var rid := String(rd.get("id", "")).strip_edges()
		if rid.is_empty():
			continue
		var pos_v: Variant = rd.get("pos", null)
		if not (pos_v is Vector3):
			continue
		var raw_pos := pos_v as Vector3
		var sample_pos := raw_pos if bool(rd.get("already_centered", false)) else (raw_pos + Vector3(0.0, 0.85, 0.0))
		if cam.is_position_behind(sample_pos):
			continue

		var ref_pos := cam_pos
		if focus_pos.is_finite():
			ref_pos = focus_pos
		elif is_ortho:
			# Intersect camera forward ray with resident's horizontal plane when no explicit focus target was given.
			if absf(cam_fwd.y) > 0.05:
				var t_plane := (sample_pos.y - cam_pos.y) / cam_fwd.y
				if t_plane > 0.0:
					ref_pos = cam_pos + cam_fwd * t_plane
		var dist_m := sample_pos.distance_to(ref_pos)
		if not is_ortho and focus_pos.is_finite():
			dist_m = minf(dist_m, sample_pos.distance_to(cam_pos))
		if dist_m > max_dist_m:
			continue

		var sp := cam.unproject_position(sample_pos)
		var nx := sp.x / viewport_size.x
		var ny := sp.y / viewport_size.y
		if nx < min_norm or nx > max_norm or ny < min_norm or ny > max_norm:
			continue
		if not framed_set.has(rid):
			framed_set[rid] = true
			var is_remote := bool(rd.get("is_remote_peer", false))
			if is_remote:
				var fp_s := String(rd.get("fp_id", rid)).strip_edges().to_lower()
				var sfp := String(rd.get("fp_short", fp_s.substr(3, 8) if fp_s.begins_with("hb_") else fp_s.substr(0, 8))).strip_edges().to_lower()
				remote_peer_map[fp_s] = {
					"fp_id": fp_s,
					"fp_short": sfp,
					"name": String(rd.get("name", "旅人")).strip_edges(),
					"home": String(rd.get("home", "")).strip_edges(),
				}
			else:
				local_non_remote_ids.append(rid)
			details.append({
				"id": rid,
				"is_remote_peer": is_remote,
				"dist_m": snappedf(dist_m, 0.01),
				"nx": snappedf(nx, 0.001),
				"ny": snappedf(ny, 0.001),
			})

	var subjects: Array[String] = []
	if framed_set.has("clover"):
		subjects.append("clover")
	if framed_set.has("starter_uchi"):
		subjects.append("starter_uchi")
	var others: Array[String] = []
	for k in framed_set.keys():
		var ks := String(k)
		if ks != "clover" and ks != "starter_uchi":
			others.append(ks)
	others.sort()
	for ok_id in others:
		subjects.append(ok_id)

	var peer_keys: Array[String] = []
	for pk in remote_peer_map.keys():
		peer_keys.append(String(pk))
	peer_keys.sort()
	var remote_peers: Array[Dictionary] = []
	for pk_s in peer_keys:
		remote_peers.append((remote_peer_map[pk_s] as Dictionary).duplicate(true))

	var is_duo := local_non_remote_ids.has("clover") and local_non_remote_ids.size() >= 2
	return {
		"subjects": subjects,
		"is_duo_shot": is_duo,
		"is_harbor_group_shot": not remote_peers.is_empty(),
		"remote_peers": remote_peers,
		"subject_details": details,
	}


func _collect_capture_context(cap_vp: Viewport, native_svp: SubViewport) -> Dictionary:
	var ctx: Dictionary = {}
	if subject_context_provider.is_valid():
		var res_v: Variant = subject_context_provider.call()
		if res_v is Dictionary:
			ctx = (res_v as Dictionary).duplicate(true)

	var cam: Camera3D = ctx.get("camera", null) as Camera3D
	var vp_sz: Vector2 = Vector2.ZERO
	if ctx.get("viewport_size") is Vector2:
		vp_sz = ctx["viewport_size"] as Vector2
	var gm: Variant = camera_rig.get("game") if camera_rig != null else null
	if cam == null and gm != null and gm.get("pixel_cam") is Camera3D:
		cam = gm.get("pixel_cam") as Camera3D
	if cam == null and cap_vp != null:
		cam = cap_vp.get_camera_3d()
	if vp_sz.x <= 1.0 or vp_sz.y <= 1.0:
		if native_svp != null and native_svp.size.x > 1 and native_svp.size.y > 1:
			vp_sz = Vector2(native_svp.size)
		elif cap_vp != null:
			vp_sz = Vector2(cap_vp.get_visible_rect().size)

	var focus_pos: Vector3 = Vector3.INF
	if ctx.get("focus_pos") is Vector3:
		focus_pos = ctx["focus_pos"] as Vector3
	elif camera_rig != null and camera_rig.get("locked_target_pos") is Vector3:
		focus_pos = camera_rig.get("locked_target_pos") as Vector3
	elif gm != null and gm.get("cam_target_pos") is Vector3:
		focus_pos = gm.get("cam_target_pos") as Vector3

	var site := String(ctx.get("site", "")).strip_edges()
	var room := String(ctx.get("room", "")).strip_edges()
	var weather := String(ctx.get("weather", "")).strip_edges()
	var residents: Array = (ctx.get("residents", []) as Array).duplicate(true) if (ctx.get("residents") is Array) else []

	var in_active := false
	if interior_stage_ref != null and is_instance_valid(interior_stage_ref) and bool(interior_stage_ref.get("is_active")):
		in_active = true
		if site.is_empty():
			site = String(interior_stage_ref.get("site_id"))
		if room.is_empty():
			room = String(interior_stage_ref.get("room_id"))
	if site.is_empty():
		site = "outdoor"
	if weather.is_empty() and gm != null:
		var wid_v: Variant = gm.get("_weather_id")
		if wid_v is String and not String(wid_v).is_empty():
			weather = String(wid_v)
	if weather.is_empty():
		weather = "clear"

	if residents.is_empty():
		if player_actor_ref != null and is_instance_valid(player_actor_ref):
			var p_pos: Variant = player_actor_ref.get("current_anchor_pos")
			if not (p_pos is Vector3) and player_actor_ref is Node3D:
				p_pos = (player_actor_ref as Node3D).global_position
			if p_pos is Vector3:
				residents.append({
					"id": "clover",
					"pos": p_pos as Vector3,
					"visible": bool((player_actor_ref as Node3D).visible) if (player_actor_ref is Node3D) else true,
				})
		if in_active and interior_stage_ref != null and interior_stage_ref.get("_indoor_npc_actors") is Dictionary:
			var in_map: Dictionary = interior_stage_ref.get("_indoor_npc_actors") as Dictionary
			for nid_k in in_map.keys():
				var act_v: Variant = in_map[nid_k]
				if act_v is Node3D and is_instance_valid(act_v):
					var n3 := act_v as Node3D
					var np: Variant = act_v.get("current_anchor_pos")
					residents.append({
						"id": String(nid_k),
						"pos": (np as Vector3) if (np is Vector3) else n3.global_position,
						"visible": n3.visible,
					})
		elif not in_active and world_props_ref != null and is_instance_valid(world_props_ref) and world_props_ref.get("_npc_actors") is Dictionary:
			var out_map: Dictionary = world_props_ref.get("_npc_actors") as Dictionary
			for nid_k in out_map.keys():
				var act_v: Variant = out_map[nid_k]
				if act_v is Node3D and is_instance_valid(act_v):
					var n3 := act_v as Node3D
					var np: Variant = act_v.get("current_anchor_pos")
					residents.append({
						"id": String(nid_k),
						"pos": (np as Vector3) if (np is Vector3) else n3.global_position,
						"visible": n3.visible,
					})

	return {
		"camera": cam,
		"viewport_size": vp_sz,
		"focus_pos": focus_pos,
		"residents": residents,
		"site": site,
		"room": room,
		"weather": weather,
		"birds":ctx.get("birds",[]),
		"bird_slot":ctx.get("bird_slot",""),
		"is_harbor": bool(ctx.get("is_harbor", site == "harbor")),
		"is_harbor_nye": bool(ctx.get("is_harbor_nye", false)),
		"max_dist_m": float(ctx.get("max_dist_m", 34.0 if bool(ctx.get("is_harbor", site == "harbor")) else PHOTO_SUBJECT_MAX_DIST_M)),
		"min_norm": float(ctx.get("min_norm", 0.03 if bool(ctx.get("is_harbor", site == "harbor")) else PHOTO_VIEWPORT_MIN_NORM)),
		"max_norm": float(ctx.get("max_norm", 0.97 if bool(ctx.get("is_harbor", site == "harbor")) else PHOTO_VIEWPORT_MAX_NORM)),
	}


func _get_camera_clock_snapshot() -> Dictionary:
	if kernel_ref != null and kernel_ref.has_method("get_display_clock_snapshot"):
		var k_snap: Dictionary = kernel_ref.call("get_display_clock_snapshot") as Dictionary
		if not k_snap.is_empty():
			return k_snap
	if harbor_excursion != null and bool(harbor_excursion.get("is_active")) and harbor_excursion.has_method("get_display_clock_snapshot"):
		var h_snap: Dictionary = harbor_excursion.call("get_display_clock_snapshot") as Dictionary
		if not h_snap.is_empty():
			return h_snap
	return {}


func _request_sync_hud_modal_flags() -> void:
	if kernel_ref != null and is_instance_valid(kernel_ref):
		var uir_k: Variant = kernel_ref.get("ui_root")
		if uir_k != null and is_instance_valid(uir_k) and uir_k.has_method("_sync_hud_modal_flags"):
			uir_k.call("_sync_hud_modal_flags")
			return
	var par := get_parent()
	while par != null:
		if par.has_method("_sync_hud_modal_flags"):
			par.call("_sync_hud_modal_flags")
			return
		par = par.get_parent()


func _is_harbor_outdoors_safe() -> bool:
	if kernel_ref == null or not is_instance_valid(kernel_ref):
		return true
	if kernel_ref.has_method("is_desktop_pet_active") and kernel_ref.call("is_desktop_pet_active"):
		return false
	var on_hb: bool = (not bool(kernel_ref.has_method("is_on_harbor"))) or bool(kernel_ref.call("is_on_harbor"))
	var in_cf: bool = bool(kernel_ref.has_method("is_in_harbor_cafe")) and bool(kernel_ref.call("is_in_harbor_cafe"))
	return on_hb and not in_cf


func cancel_pending_auto_capture(restore_camera: bool = false) -> void:
	## Safely aborts any queued/in-flight silent or auto group photo capture and clears polaroid-only display
	## without overwriting main-island/cafe camera snapshots or clobbering IsleUiRoot HUD ownership.
	_capture_token += 1
	var was_capturing := _is_capturing
	var had_borrowed := _auto_capture_borrowed_cam
	var saved_snap := _auto_capture_saved_cam_snap.duplicate(true)
	var saved_group := _auto_capture_saved_group_flag
	var was_harbor_auto := _auto_capture_is_harbor
	_auto_capture_queued = false
	_is_capturing = false
	_auto_capture_borrowed_cam = false
	_auto_capture_saved_cam_snap.clear()
	_auto_capture_saved_group_flag = false
	_auto_capture_is_harbor = false
	_polaroid_only_mode = false
	if was_capturing:
		capture_bubbles_suppressed.emit(false)
		if restore_camera and had_borrowed and not saved_snap.is_empty() and camera_rig != null and camera_rig.has_method("restore_camera_state_snapshot"):
			if (not was_harbor_auto) or _is_harbor_outdoors_safe():
				camera_rig.call("restore_camera_state_snapshot", saved_snap, true)
				if is_open:
					group_photo_preset_active = saved_group
					_sync_zoom_idx_from_rig()
	if not is_open:
		_clear_print()
		_polaroid_elapsed = 0.0
		_flash_alpha = 0.0
		mouse_filter = Control.MOUSE_FILTER_PASS
		visible = false
		set_process(false)
	else:
		visible = true
		queue_redraw()
	_request_sync_hud_modal_flags()


func open_mode() -> void:
	if is_open:
		return
	var inherited_cam_snap: Dictionary = {}
	var had_inflight_borrow := _is_capturing and _auto_capture_borrowed_cam and not _auto_capture_saved_cam_snap.is_empty()
	if had_inflight_borrow:
		inherited_cam_snap = _auto_capture_saved_cam_snap.duplicate(true)
	var was_capturing := _is_capturing
	_capture_token += 1
	_auto_capture_queued = false
	_is_capturing = false
	_auto_capture_borrowed_cam = false
	_auto_capture_saved_cam_snap.clear()
	_auto_capture_saved_group_flag = false
	_auto_capture_is_harbor = false
	if was_capturing:
		capture_bubbles_suppressed.emit(false)
	if had_inflight_borrow and not (harbor_group_photo_available and harbor_on_stage) and camera_rig != null and camera_rig.has_method("restore_camera_state_snapshot"):
		camera_rig.call("restore_camera_state_snapshot", inherited_cam_snap, true)
	is_open = true
	_polaroid_only_mode = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	visible = true
	_zoom_idx = 0
	_light_slot = 0
	_filter_idx = 0
	_flash_alpha = 0.0
	_pose_flash_t = 0.0
	_clear_print()
	_polaroid_elapsed = 0.0
	_hover_tag = ""
	_pressed_tag = ""
	set_process(false)
	ValleyPocketUiTheme.play_sfx("drawer", self)
	if not inherited_cam_snap.is_empty():
		_pre_open_cam_snap = inherited_cam_snap
		_pre_open_zoom = float(inherited_cam_snap.get("zoom_scale", -1.0))
	else:
		_pre_open_zoom = float(camera_rig.get("zoom_scale")) if (camera_rig != null and camera_rig.get("zoom_scale") != null) else -1.0
		_pre_open_cam_snap = camera_rig.call("capture_camera_state_snapshot") as Dictionary if (camera_rig != null and camera_rig.has_method("capture_camera_state_snapshot")) else {}
	group_photo_preset_active = false
	if harbor_group_photo_available and harbor_on_stage and camera_rig != null and camera_rig.has_method("apply_harbor_group_photo_preset"):
		camera_rig.call("apply_harbor_group_photo_preset", true)
		group_photo_preset_active = true
	elif _pre_open_zoom <= 0.0 and camera_rig != null and camera_rig.has_method("set_zoom_target"):
		# Preserve the player's current zoom (defaulting to farthest view) instead of snapping zoomed-in!
		camera_rig.call("set_zoom_target", _zoom_factor_for_idx(0), false)
	_sync_zoom_idx_from_rig()
	_compute_layout()
	queue_redraw()


func close_camera() -> void:
	close_mode()


func close_mode() -> void:
	if not is_open:
		return
	_capture_token += 1
	var was_capturing := _is_capturing
	var was_group_cam := group_photo_preset_active or _auto_capture_borrowed_cam
	is_open = false
	_polaroid_only_mode = false
	visible = false
	_auto_capture_queued = false
	_is_capturing = false
	_auto_capture_borrowed_cam = false
	_auto_capture_saved_cam_snap.clear()
	_auto_capture_saved_group_flag = false
	_auto_capture_is_harbor = false
	_clear_print()
	_flash_alpha = 0.0
	_pose_flash_t = 0.0
	_light_slot = 0
	_filter_idx = 0
	group_photo_preset_active = false
	_hover_tag = ""
	_pressed_tag = ""
	set_process(false)
	if was_capturing:
		capture_bubbles_suppressed.emit(false)
	if camera_rig != null:
		if camera_rig.has_method("end_mouse_peek"):
			camera_rig.call("end_mouse_peek", false)
		if camera_rig.has_method("end_mouse_pan"):
			camera_rig.call("end_mouse_pan")
		if was_group_cam and not _pre_open_cam_snap.is_empty() and camera_rig.has_method("restore_camera_state_snapshot"):
			camera_rig.call("restore_camera_state_snapshot", _pre_open_cam_snap, false)
		elif camera_rig.has_method("set_zoom_target"):
			var restore_z: float = _pre_open_zoom if _pre_open_zoom > 0.0 else (float(camera_rig.call("default_outdoor_zoom")) if camera_rig.has_method("default_outdoor_zoom") else 4.0)
			camera_rig.call("set_zoom_target", restore_z, false)
	_pre_open_zoom = -1.0
	_pre_open_cam_snap.clear()
	# Always restore real island solar lighting on camera close!
	lighting_preview_requested.emit(-1)
	mode_closed.emit()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _bar_rect


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.5 or a.size.y <= 0.5 or b.size.x <= 0.5 or b.size.y <= 0.5:
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var btns: Array[Rect2] = [
		_btn_left_rect, _btn_right_rect, _btn_zoom_rect, _btn_light_rect,
		_btn_filter_rect, _btn_pose_rect, _btn_shutter_rect, _btn_album_rect, _btn_close_rect,
	]
	if _btn_group_cam_rect.has_area():
		btns.append(_btn_group_cam_rect)
	if _btn_sync_shutter_rect.has_area():
		btns.append(_btn_sync_shutter_rect)
	var rects: Array[Rect2] = [_bar_rect]
	for b in btns:
		rects.append(b)
	var overflow := 0
	for r in rects:
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	var internal_overlaps := 0
	for i in range(btns.size()):
		for j in range(i + 1, btns.size()):
			if _rects_overlap(btns[i], btns[j]):
				internal_overlaps += 1
	return {
		"compact": _is_compact,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"bar_rect": _bar_rect,
	}


func step_zoom(dir_step: int, wrap: bool = true) -> void:
	if not wrap and camera_rig != null and camera_rig.has_method("step_zoom"):
		# Mouse wheel steps across EVERY exact integer pixel scale from farthest (_min_pixel_scale) to closest (_max_pixel_scale)!
		var prev_s: int = int(camera_rig.get("pixel_scale_step")) if camera_rig.get("pixel_scale_step") != null else -1
		camera_rig.call("step_zoom", -dir_step)
		var next_s: int = int(camera_rig.get("pixel_scale_step")) if camera_rig.get("pixel_scale_step") != null else -1
		_sync_zoom_idx_from_rig()
		if next_s != prev_s:
			ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	var nxt := _zoom_idx + dir_step
	if wrap:
		nxt = posmod(nxt, ZOOM_LABELS.size())
	else:
		nxt = clampi(nxt, 0, ZOOM_LABELS.size() - 1)
	if nxt != _zoom_idx:
		_zoom_idx = nxt
		ValleyPocketUiTheme.play_sfx("tab", self)
		if camera_rig != null and camera_rig.has_method("set_zoom_target"):
			camera_rig.call("set_zoom_target", _zoom_factor_for_idx(_zoom_idx), false)
		queue_redraw()


func cycle_lighting_preview() -> void:
	_light_slot = (_light_slot + 1) % LIGHT_PRESETS.size()
	ValleyPocketUiTheme.play_sfx("tab", self)
	lighting_preview_requested.emit(int(LIGHT_PRESETS[_light_slot]["idx"]))
	queue_redraw()


func cycle_filter() -> void:
	_filter_idx = (_filter_idx + 1) % FILTER_PRESETS.size()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func trigger_pose() -> void:
	if not is_open or _is_capturing:
		return
	_pose_flash_t = 0.72
	set_process(true)
	ValleyPocketUiTheme.play_sfx("confirm", self)
	pose_requested.emit()
	queue_redraw()


func trigger_shutter() -> void:
	if not is_open or _is_capturing:
		return
	call_deferred("_capture_polaroid_async", {"_expected_token": _capture_token})


func trigger_auto_group_photo(opts: Dictionary = {}) -> void:
	## Captures a native-pixel Harbor group photo either directly from open CameraMode or silently
	## borrowing the unified Group Photo camera preset ("合影机位") while CameraMode is closed!
	if _is_capturing or _auto_capture_queued:
		return
	var packed := opts.duplicate(true)
	packed["_expected_token"] = _capture_token
	_auto_capture_queued = true
	call_deferred("_capture_polaroid_async", packed)


static func _sanitize_near_black_rgba8(img: Image) -> Image:
	var iw := img.get_width()
	var ih := img.get_height()
	var raw := img.get_data()
	var total := iw * ih * 4
	var bi := 0
	var changed := false
	while bi < total:
		var r8 := raw[bi]
		var g8 := raw[bi + 1]
		var b8 := raw[bi + 2]
		if r8 < 38 and g8 < 28 and b8 < 26:
			# Matches Color("#3A2E2A").lerp(c, 0.35) -> (58*0.65 + r*0.35, 46*0.65 + g*0.35, 42*0.65 + b*0.35)
			raw[bi] = int(37.7 + float(r8) * 0.35)
			raw[bi + 1] = int(29.9 + float(g8) * 0.35)
			raw[bi + 2] = int(27.3 + float(b8) * 0.35)
			changed = true
		bi += 4
	if changed:
		return Image.create_from_data(iw, ih, false, Image.FORMAT_RGBA8, raw)
	return img


static func auto_crop_non_void_room_image(raw_img: Image, out_w: int = 280, out_h: int = 176) -> Image:
	## Intelligently crops dark indoor room-shell void borders while keeping outdoor scenes full-frame,
	## and clamps near-black pixels to warm ink (#3A2E2A) so pure_black_px == 0!
	if raw_img == null or raw_img.is_empty():
		return null
	var src := raw_img.duplicate() as Image
	if src.get_format() != Image.FORMAT_RGBA8:
		src.convert(Image.FORMAT_RGBA8)
	var sw := src.get_width()
	var sh := src.get_height()
	if sw < 16 or sh < 16:
		src.resize(out_w, out_h, Image.INTERPOLATE_NEAREST)
		return _sanitize_near_black_rgba8(src)

	var raw_src := src.get_data()
	var corners: Array[Color] = [
		src.get_pixel(2, 2),
		src.get_pixel(sw - 3, 2),
		src.get_pixel(2, sh - 3),
		src.get_pixel(sw - 3, sh - 3),
	]
	var dark_corners := 0
	var bg_r := 0.0
	var bg_g := 0.0
	var bg_b := 0.0
	for cc in corners:
		if maxi(cc.r8, maxi(cc.g8, cc.b8)) <= 62:
			dark_corners += 1
			bg_r += cc.r
			bg_g += cc.g
			bg_b += cc.b

	var crop_rect := Rect2i(0, 0, sw, sh)
	if dark_corners >= 3:
		var inv_dc := 1.0 / float(dark_corners)
		var ref_r8 := int(roundf(bg_r * inv_dc * 255.0))
		var ref_g8 := int(roundf(bg_g * inv_dc * 255.0))
		var ref_b8 := int(roundf(bg_b * inv_dc * 255.0))
		var min_x := sw
		var min_y := sh
		var max_x := -1
		var max_y := -1
		var sum_x := 0.0
		var sum_y := 0.0
		var hit_cnt := 0
		var step := 2 if sw <= 600 else 4
		for py in range(0, sh, step):
			var row_off := py * sw * 4
			for px in range(0, sw, step):
				var bi := row_off + px * 4
				var r8 := raw_src[bi]
				var g8 := raw_src[bi + 1]
				var b8 := raw_src[bi + 2]
				var lum_max := maxi(r8, maxi(g8, b8))
				var diff8 := absi(r8 - ref_r8) + absi(g8 - ref_g8) + absi(b8 - ref_b8)
				if lum_max > 60 or diff8 > 36:
					if px < min_x:
						min_x = px
					if px > max_x:
						max_x = px
					if py < min_y:
						min_y = py
					if py > max_y:
						max_y = py
					sum_x += float(px)
					sum_y += float(py)
					hit_cnt += 1

		if hit_cnt > 40 and max_x > min_x + 32 and max_y > min_y + 24:
			var bw := float(max_x - min_x)
			var bh := float(max_y - min_y)
			var target_aspect := float(out_w) / maxf(float(out_h), 1.0)
			var inner_w := bw * 0.78
			var inner_h := bh * 0.78
			if inner_w / maxf(inner_h, 1.0) > target_aspect:
				inner_w = inner_h * target_aspect
			else:
				inner_h = inner_w / target_aspect
			inner_w = clampf(inner_w, float(sw) * 0.34, float(sw))
			inner_h = clampf(inner_h, float(sh) * 0.34, float(sh))

			var cx := sum_x / float(hit_cnt)
			var cy := (sum_y / float(hit_cnt)) * 0.55 + float(min_y + max_y) * 0.5 * 0.45
			var want_w := clampi(int(roundf(inner_w)), 1, sw)
			var want_h := clampi(int(roundf(inner_h)), 1, sh)
			var rx := clampi(int(roundf(cx - float(want_w) * 0.5)), 0, maxi(0, sw - want_w))
			var ry := clampi(int(roundf(cy - float(want_h) * 0.5)), 0, maxi(0, sh - want_h))
			var rw := clampi(want_w, 1, maxi(1, sw - rx))
			var rh := clampi(want_h, 1, maxi(1, sh - ry))
			crop_rect = Rect2i(rx, ry, rw, rh)

	var cropped := src.get_region(crop_rect)
	var interp := Image.INTERPOLATE_LANCZOS if (cropped.get_width() > out_w or cropped.get_height() > out_h) else Image.INTERPOLATE_NEAREST
	cropped.resize(out_w, out_h, interp)
	return _sanitize_near_black_rgba8(cropped)


static func _build_headless_harbor_fallback_image(w: int = 440, h: int = 276) -> Image:
	## Deterministic warm-night pixel buffer (RGB >= (22, 18, 28), pure_black_px == 0) used strictly when
	## automated headless tests set `allow_headless_capture_for_test = true` without a GPU framebuffer.
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color("#1C1A28"))
	# Warm glowing horizon band & festive gold firework motes (strictly > pure black)
	img.fill_rect(Rect2i(0, int(h * 0.56), w, h - int(h * 0.56)), Color("#2D2630"))
	img.fill_rect(Rect2i(80, 42, 24, 24), Color("#FFD24C"))
	img.fill_rect(Rect2i(210, 34, 26, 26), Color("#FF6848"))
	img.fill_rect(Rect2i(320, 44, 24, 24), Color("#5CB8FF"))
	return img


static func _develop_photo(img: Image, eff_filter_idx: int) -> Image:
	# Bake active film tone filter using 256-entry RGB LUTs (zero per-pixel float math, pure_black_px == 0!)
	var f_tint: Color = FILTER_PRESETS[eff_filter_idx]["tint"] as Color
	if f_tint.a > 0.01:
		var tinted := img.duplicate() as Image
		tinted.convert(Image.FORMAT_RGBA8)
		var iw := tinted.get_width()
		var ih := tinted.get_height()
		var ta := clampf(f_tint.a * 1.15, 0.0, 0.35)
		var inv := 1.0 - ta
		var lut_r := PackedByteArray()
		var lut_g := PackedByteArray()
		var lut_b := PackedByteArray()
		lut_r.resize(256)
		lut_g.resize(256)
		lut_b.resize(256)
		var tr255 := f_tint.r * ta * 255.0
		var tg255 := f_tint.g * ta * 255.0
		var tb255 := f_tint.b * ta * 255.0
		for v in range(256):
			var fv := float(v) * inv
			lut_r[v] = clampi(int(fv + tr255), 35, 255)
			lut_g[v] = clampi(int(fv + tg255), 25, 255)
			lut_b[v] = clampi(int(fv + tb255), 24, 255)
		var raw := tinted.get_data()
		var total_bytes := iw * ih * 4
		var bi := 0
		while bi < total_bytes:
			raw[bi] = lut_r[raw[bi]]
			raw[bi + 1] = lut_g[raw[bi + 1]]
			raw[bi + 2] = lut_b[raw[bi + 2]]
			bi += 4
		img = Image.create_from_data(iw, ih, false, Image.FORMAT_RGBA8, raw)
	else:
		if img.get_format() != Image.FORMAT_RGBA8:
			img = img.duplicate() as Image
			img.convert(Image.FORMAT_RGBA8)
		img = _sanitize_near_black_rgba8(img)
	return img


func _capture_polaroid_async(opts: Dictionary = {}) -> void:
	if opts.has("_expected_token") and int(opts["_expected_token"]) != _capture_token:
		return
	_auto_capture_queued = false
	var silent_auto := not is_open
	if _is_capturing:
		return
	if silent_auto and not bool(opts.get("silent_auto", false)):
		return
	var is_harbor_auto := (silent_auto and not opts.has("bird_uid")) or bool(opts.get("use_group_cam", false)) or String(opts.get("trigger_source", "")) in ["nye_midnight", "photo_cue"]
	if is_harbor_auto and not _is_harbor_outdoors_safe():
		return
	var tree := get_tree()
	if tree == null:
		return
	_capture_token += 1
	var tok := _capture_token
	_is_capturing = true
	ValleyPocketUiTheme.play_sfx("shutter", self)
	# HUD & IsleHarborOverlay visibility is owned exclusively by IsleUiRoot._sync_hud_modal_flags() (zero manual snapshot clobbering!).
	capture_bubbles_suppressed.emit(true)
	var saved_cam_snap: Dictionary = {}
	var saved_group_flag := group_photo_preset_active
	var borrowed_group_cam := false
	var want_group_cam := bool(opts.get("use_group_cam", true)) if silent_auto else (bool(opts.get("use_group_cam", false)) and harbor_group_photo_available)
	if want_group_cam and camera_rig != null and camera_rig.has_method("apply_harbor_group_photo_preset"):
		if camera_rig.has_method("capture_camera_state_snapshot"):
			saved_cam_snap = camera_rig.call("capture_camera_state_snapshot") as Dictionary
		camera_rig.call("apply_harbor_group_photo_preset", true)
		borrowed_group_cam = true
		if not silent_auto:
			group_photo_preset_active = true
			_sync_zoom_idx_from_rig()
		if kernel_ref != null and kernel_ref.has_method("_wake_harbor_peers_for_active_camera"):
			kernel_ref.call("_wake_harbor_peers_for_active_camera")
	_auto_capture_saved_cam_snap = saved_cam_snap.duplicate(true)
	_auto_capture_borrowed_cam = borrowed_group_cam
	_auto_capture_saved_group_flag = saved_group_flag
	_auto_capture_is_harbor = is_harbor_auto
	visible = false
	_request_sync_hud_modal_flags()

	# Strict headless / forced-fail guard: NEVER fake photo capture or increment stats unless test explicitly opts in!
	var cap_vp := _get_capture_viewport()
	var is_headless := DisplayServer.get_name() == "headless"
	if force_fail_for_test or (is_headless and not allow_headless_capture_for_test) or (not is_headless and (cap_vp == null or cap_vp.get_texture() == null)):
		capture_bubbles_suppressed.emit(false)
		if borrowed_group_cam and not saved_cam_snap.is_empty() and camera_rig != null and camera_rig.has_method("restore_camera_state_snapshot"):
			if (not is_harbor_auto) or _is_harbor_outdoors_safe():
				camera_rig.call("restore_camera_state_snapshot", saved_cam_snap, true)
				if not silent_auto:
					group_photo_preset_active = saved_group_flag
					_sync_zoom_idx_from_rig()
		_auto_capture_borrowed_cam = false
		_auto_capture_saved_cam_snap.clear()
		_auto_capture_saved_group_flag = false
		_auto_capture_is_harbor = false
		_is_capturing = false
		if not silent_auto and is_open:
			visible = true
		_request_sync_hud_modal_flags()
		queue_redraw()
		return

	var native_svp := _get_native_pixel_subviewport()
	var cap_ctx := {}
	var detail: Image
	var detail_box := Rect2()
	_compute_layout()
	var print_size := Vector2i(136, 84) if _is_compact else Vector2i(194, 126)
	if not is_headless:
		if not silent_auto and not want_group_cam and not group_photo_preset_active and (_pose_flash_t <= 0.005 or opts.has("bird_uid")) and bird_aim.is_valid():
			bird_aim.call(opts)
		await tree.process_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return
		if tok != _capture_token:
			# Preempted by cancel_pending_auto_capture / open_mode / close_mode: new owner holds state & camera!
			return
		if (not silent_auto and not is_open) or (is_harbor_auto and not _is_harbor_outdoors_safe()):
			capture_bubbles_suppressed.emit(false)
			if borrowed_group_cam and not saved_cam_snap.is_empty() and camera_rig != null and camera_rig.has_method("restore_camera_state_snapshot"):
				if (not is_harbor_auto) or _is_harbor_outdoors_safe():
					camera_rig.call("restore_camera_state_snapshot", saved_cam_snap, true)
					if not silent_auto and is_open:
						group_photo_preset_active = saved_group_flag
						_sync_zoom_idx_from_rig()
			_auto_capture_borrowed_cam = false
			_auto_capture_saved_cam_snap.clear()
			_auto_capture_saved_group_flag = false
			_auto_capture_is_harbor = false
			_is_capturing = false
			_request_sync_hud_modal_flags()
			return
		var detail_view: SubViewport
		if not is_harbor_auto and native_svp != null and native_svp.size.x > 4 and native_svp.size.y > 4:
			# After movement and animation, before either viewport renders this frame.
			await tree.create_timer(0.0).timeout
			if not is_instance_valid(self) or not is_inside_tree() or tok != _capture_token:
				return
			cap_ctx = _collect_capture_context(cap_vp, native_svp)
			var subject := BirdPhoto.subject(cap_ctx.get("birds", []), opts)
			var cam := cap_ctx.get("camera") as Camera3D
			if not subject.is_empty() and cam != null and cam.get_viewport() == native_svp and cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
				var size_px := native_svp.size - Vector2i(2, 2)
				var box := BirdPhoto.print_crop(size_px, subject, print_size)
				var resolution := BirdPhoto.detail_size(box, print_size)
				detail_box = BirdPhoto.detail_crop(size_px, box, resolution)
				if detail_box.has_area():
					detail_view = BirdPhoto.detail_view(cam, detail_box, resolution)
		await RenderingServer.frame_post_draw
		if is_instance_valid(detail_view):
			detail = detail_view.get_texture().get_image()
			detail_view.queue_free()
		if not is_instance_valid(self) or not is_inside_tree():
			return
		if tok != _capture_token:
			return
		if (not silent_auto and not is_open) or (is_harbor_auto and not _is_harbor_outdoors_safe()):
			capture_bubbles_suppressed.emit(false)
			if borrowed_group_cam and not saved_cam_snap.is_empty() and camera_rig != null and camera_rig.has_method("restore_camera_state_snapshot"):
				if (not is_harbor_auto) or _is_harbor_outdoors_safe():
					camera_rig.call("restore_camera_state_snapshot", saved_cam_snap, true)
					if not silent_auto and is_open:
						group_photo_preset_active = saved_group_flag
						_sync_zoom_idx_from_rig()
			_auto_capture_borrowed_cam = false
			_auto_capture_saved_cam_snap.clear()
			_auto_capture_saved_group_flag = false
			_auto_capture_is_harbor = false
			_is_capturing = false
			_request_sync_hud_modal_flags()
			return
	elif simulate_async_frame_for_test:
		await tree.process_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return
		if tok != _capture_token:
			return
		if (not silent_auto and not is_open) or (is_harbor_auto and not _is_harbor_outdoors_safe()):
			capture_bubbles_suppressed.emit(false)
			if borrowed_group_cam and not saved_cam_snap.is_empty() and camera_rig != null and camera_rig.has_method("restore_camera_state_snapshot"):
				if (not is_harbor_auto) or _is_harbor_outdoors_safe():
					camera_rig.call("restore_camera_state_snapshot", saved_cam_snap, true)
					if not silent_auto and is_open:
						group_photo_preset_active = saved_group_flag
						_sync_zoom_idx_from_rig()
			_auto_capture_borrowed_cam = false
			_auto_capture_saved_cam_snap.clear()
			_auto_capture_saved_group_flag = false
			_auto_capture_is_harbor = false
			_is_capturing = false
			_request_sync_hud_modal_flags()
			return

	var img: Image = null
	var captured_native := false
	if not is_headless and native_svp != null and native_svp.render_target_update_mode != SubViewport.UPDATE_DISABLED and native_svp.get_texture() != null:
		var raw_sub := native_svp.get_texture().get_image()
		if raw_sub != null and not raw_sub.is_empty():
			# Trim the 1px subpixel-stabilization border so the saved PNG is 100% pure 1:1 native game pixel art!
			if raw_sub.get_width() > 4 and raw_sub.get_height() > 4:
				img = raw_sub.get_region(Rect2i(1, 1, raw_sub.get_width() - 2, raw_sub.get_height() - 2))
				captured_native = true
	if not is_harbor_auto and not is_headless and (img == null or img.is_empty()) and cap_vp != null and cap_vp.get_texture() != null:
		img = cap_vp.get_texture().get_image()
	if (img == null or img.is_empty()) and is_headless and allow_headless_capture_for_test:
		img = _build_headless_harbor_fallback_image(440, 276)
		captured_native = true
	var saved_ok := false
	var photo_path := ""
	var photo_info: Dictionary = {}
	if cap_ctx.is_empty():
		cap_ctx = _collect_capture_context(cap_vp, native_svp)
	var bird := BirdPhoto.subject(cap_ctx.get("birds",[]),opts) if captured_native and not is_harbor_auto else {}
	if opts.has("bird_uid") and bird.is_empty(): img=null
	var proj := detect_framed_subjects(
		cap_ctx.get("camera", null) as Camera3D,
		cap_ctx.get("residents", []) as Array,
		cap_ctx.get("viewport_size", Vector2.ZERO) as Vector2,
		cap_ctx.get("focus_pos", Vector3.INF) as Vector3,
		float(cap_ctx.get("max_dist_m", PHOTO_SUBJECT_MAX_DIST_M)),
		float(cap_ctx.get("min_norm", PHOTO_VIEWPORT_MIN_NORM)),
		float(cap_ctx.get("max_norm", PHOTO_VIEWPORT_MAX_NORM))
	)
	var framed_subjects: Array[String] = []
	var raw_framed: Variant = proj.get("subjects", [])
	if raw_framed is Array:
		for fs_v in (raw_framed as Array):
			framed_subjects.append(String(fs_v))
	var framed_remote_peers: Array[Dictionary] = []
	var raw_rp: Variant = proj.get("remote_peers", [])
	if raw_rp is Array:
		for rpv in (raw_rp as Array):
			if rpv is Dictionary:
				framed_remote_peers.append((rpv as Dictionary).duplicate(true))
	var cap_site: String = String(cap_ctx.get("site", "outdoor"))
	var cap_room: String = String(cap_ctx.get("room", ""))
	var cap_weather: String = String(cap_ctx.get("weather", "clear"))
	var disp_snap := _get_camera_clock_snapshot()
	var is_harbor_shot := bool(cap_ctx.get("is_harbor", false)) or bool(disp_snap.get("is_harbor", false))
	var trig_src_pre := String(opts.get("trigger_source", "")).strip_edges()
	var is_bird_photo := (trig_src_pre in ["bird_click", "bird_auto"]) or ((not bird.is_empty()) and (not is_harbor_shot) and (not group_photo_preset_active) and not bool(opts.get("use_group_cam", false)))
	var is_duo_shot: bool = (not is_bird_photo) and bool(proj.get("is_duo_shot", false))
	var photo_kind := "bird" if is_bird_photo else ("harbor_group" if (is_harbor_shot and not framed_remote_peers.is_empty()) else (("group" if framed_subjects.size() >= 3 else "duo") if is_duo_shot else "scenic"))
	var is_nye_shot := bool(cap_ctx.get("is_harbor_nye", false)) or String(opts.get("event_tag", "")) == "nye_harbor_group_photo"
	var event_tag := String(opts.get("event_tag", "")).strip_edges()
	var caption_s := ""
	var rp_n := framed_remote_peers.size()
	if is_nye_shot:
		if event_tag.is_empty():
			event_tag = "nye_harbor_group_photo"
		caption_s = ("跨年夜在海港与 %d 人合影" % rp_n) if rp_n >= 1 else "跨年夜在海港留影"
	elif is_harbor_shot and rp_n >= 1:
		if event_tag.is_empty():
			event_tag = "harbor_group_photo"
		caption_s = "在海港与 %d 人合影" % rp_n
	var dt_local: Dictionary = (disp_snap["datetime"] as Dictionary) if (disp_snap.get("datetime") is Dictionary and not (disp_snap["datetime"] as Dictionary).is_empty()) else (clock.call("get_datetime") as Dictionary if (clock != null and clock.has_method("get_datetime")) else Time.get_datetime_dict_from_system(false))
	var yr := int(dt_local.get("year", 2026))
	var mon := int(dt_local.get("month", 1))
	var day := int(dt_local.get("day", 1))
	var hr := int(dt_local.get("hour", 10))
	var mn := int(dt_local.get("minute", 0))
	var hm_str := String(disp_snap.get("hm", ""))
	if hm_str.is_empty():
		hm_str = String(clock.call("get_time_hm_string")) if (clock != null and clock.has_method("get_time_hm_string")) else ("%02d:%02d" % [hr, mn])
	var island_nm := "海港" if is_harbor_shot else (String(onboarding.island_name) if (onboarding != null and not String(onboarding.island_name).is_empty()) else "MaiValley")
	# Silent auto captures ALWAYS use natural filter (idx = 0) so stale filter selection never tints NYE/sync group photos!
	var eff_filter_idx := 0 if silent_auto else clampi(_filter_idx, 0, FILTER_PRESETS.size() - 1)
	if img != null and not img.is_empty():
		img = _develop_photo(img, eff_filter_idx)
		var pdir := ProjectSettings.globalize_path(DEFAULT_PHOTOS_DIR)
		if DirAccess.make_dir_recursive_absolute(pdir) == OK:
			var unix_ts := int(Time.get_unix_time_from_system())
			var usec_ts := Time.get_ticks_usec()
			var stem := "photo_%d_%d" % [unix_ts, usec_ts]
			var fname := "%s.png" % stem
			photo_path = "%s/%s" % [pdir, fname]
			if img.save_png(photo_path) == OK:
				saved_ok = true
				var active_filter_id := String(FILTER_PRESETS[eff_filter_idx]["id"])
				var lighting_idx := int(LIGHT_PRESETS[_light_slot]["idx"])
				var sidecar_meta := {
					"schema": "mai_valley_photo_v2",
					"photo_kind": photo_kind,
					"birds":cap_ctx.get("birds",[]) if captured_native else [],
					"bird_slot":cap_ctx.get("bird_slot",""),
					"bird_uid":opts.get("bird_uid",""),
					"bird_member":opts.get("bird_member",0),
					"png": fname,
					"unix_utc": unix_ts,
					"local_date": "%04d/%02d/%02d" % [yr, mon, day],
					"local_hm": hm_str,
					"island_name": island_nm,
					"filter_id": active_filter_id,
					"lighting_index": lighting_idx,
					"native_pixel_art": captured_native,
					"pixel_w": img.get_width(),
					"pixel_h": img.get_height(),
					"subjects": framed_subjects.duplicate(),
					"is_duo_shot": is_duo_shot,
					"site": cap_site,
					"room": cap_room,
					"weather": cap_weather,
				}
				if not bird.is_empty():
					sidecar_meta["bird_subject"] = {
						"uid": String(bird.get("uid", "")),
						"member": int(bird.get("member", 0)),
						"kind": String(bird.get("kind", "")),
						"action": String(bird.get("action", "")),
					}
				if is_harbor_shot or not framed_remote_peers.is_empty():
					sidecar_meta["remote_peers"] = framed_remote_peers.duplicate(true)
				if not event_tag.is_empty():
					sidecar_meta["event_tag"] = event_tag
				if not caption_s.is_empty():
					sidecar_meta["caption"] = caption_s
				var sidecar_f := FileAccess.open("%s/%s.json" % [pdir, stem], FileAccess.WRITE)
				if sidecar_f != null:
					sidecar_f.store_string(JSON.stringify(sidecar_meta, "\t"))
					sidecar_f.close()
				photo_info = sidecar_meta.duplicate(true)
				photo_info["path"] = photo_path
				photo_info["photo_file"] = "%s/%s" % [DEFAULT_PHOTOS_DIR, fname]
				photo_info["silent_auto"] = silent_auto
				var trig_src := String(opts.get("trigger_source", "")).strip_edges()
				if not trig_src.is_empty():
					photo_info["trigger_source"] = trig_src
				var toast_override := String(opts.get("toast_msg", "")).strip_edges()
				if not toast_override.is_empty():
					photo_info["toast_msg"] = toast_override

	if tok != _capture_token:
		return
	capture_bubbles_suppressed.emit(false)
	if borrowed_group_cam and not saved_cam_snap.is_empty() and camera_rig != null and camera_rig.has_method("restore_camera_state_snapshot"):
		if (not is_harbor_auto) or _is_harbor_outdoors_safe():
			camera_rig.call("restore_camera_state_snapshot", saved_cam_snap, true)
			if not silent_auto and is_open:
				group_photo_preset_active = saved_group_flag
				_sync_zoom_idx_from_rig()
	_auto_capture_borrowed_cam = false
	_auto_capture_saved_cam_snap.clear()
	_auto_capture_saved_group_flag = false
	_auto_capture_is_harbor = false
	_is_capturing = false
	if not silent_auto and is_open:
		visible = true
	_request_sync_hud_modal_flags()

	if not saved_ok:
		if img!=null: capture_failed.emit()
		queue_redraw()
		return

	# Only the developing print is cropped. Its click coordinates must map
	# back into the full photo, including when the bird is at an edge.
	var thumb: Image
	bird_preview_uv=Rect2(0,0,1,1)
	if not bird.is_empty():
		if detail != null and not detail.is_empty():
			thumb = _develop_photo(detail, eff_filter_idx)
		else:
			var box := BirdPhoto.print_crop(img.get_size(), bird, print_size)
			thumb = img.get_region(box)
			detail_box = Rect2(box)
		bird_preview_uv = Rect2(detail_box.position / Vector2(img.get_size()), detail_box.size / Vector2(img.get_size()))
	else:
		thumb=auto_crop_non_void_room_image(img, print_size.x, print_size.y)
	if thumb == null:
		thumb = img.duplicate() as Image
		thumb.resize(print_size.x, print_size.y, Image.INTERPOLATE_NEAREST)
	_print_grid = BirdPhoto.TiltedPrint.new(thumb)
	if not is_instance_valid(_print_view):
		_print_view = PhotoPrint.new()
		var host := print_host if is_instance_valid(print_host) else self
		host.add_child(_print_view)
	bird_preview_path=photo_path
	_polaroid_caption = caption_s if not caption_s.is_empty() else ("%s · %s" % [island_nm, hm_str])
	if not bird.is_empty() and opts.get("trigger_source")=="bird_click":
		_polaroid_caption="%s · %s" % [preload("res://scripts/isle/pasture/almanac.gd").BIRDS[bird.kind][0],hm_str]
	_polaroid_elapsed = 0.0
	_flash_alpha = 0.72
	if silent_auto:
		_polaroid_only_mode = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = true
		_compute_layout()
	_sync_print_visibility()
	_update_print()
	_request_sync_hud_modal_flags()
	set_process(true)
	photo_saved.emit(photo_path)
	polaroid_captured.emit(photo_info)
	queue_redraw()


func _process(delta: float) -> void:
	if not is_open and not _polaroid_only_mode:
		set_process(false)
		return
	var dirty := false
	if _flash_alpha > 0.005:
		_flash_alpha = maxf(0.0, _flash_alpha - delta * 6.5)
		dirty = true
	if _pose_flash_t > 0.005:
		_pose_flash_t = maxf(0.0, _pose_flash_t - delta)
		dirty = true
	if _polaroid_visible:
		_polaroid_elapsed += minf(delta, 0.08)
		dirty = true
		if _polaroid_elapsed >= POLAROID_TOTAL_DUR:
			_clear_print()
			if _polaroid_only_mode and not is_open:
				_polaroid_only_mode = false
				visible = false
			_request_sync_hud_modal_flags()
		else:
			_update_print()
	if dirty:
		queue_redraw()
	else:
		set_process(false)


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier == M.TIER_TINY or vs.x < 520.0)
	var is_ultra_compact := (vs.x < 480.0)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 860.0)
	var pad := 4.0 if is_ultra_compact else (6.0 if not is_large else 8.0)
	var gap := 3.0 if is_ultra_compact else (4.0 if not is_large else 6.0)
	var kh := 26.0 if is_ultra_compact else (28.0 if not is_large else 34.0)
	var bh := kh + pad * 2.0

	var w_ang := 24.0 if is_ultra_compact else (26.0 if not is_large else 34.0)
	var w_zm := 54.0 if is_ultra_compact else (54.0 if _is_compact else (56.0 if not is_large else 64.0))
	var w_lt := 56.0 if is_ultra_compact else (58.0 if _is_compact else (62.0 if not is_large else 72.0))
	var w_fl := 56.0 if is_ultra_compact else (58.0 if _is_compact else (62.0 if not is_large else 72.0))
	var w_pose := 56.0 if is_ultra_compact else (60.0 if _is_compact else (80.0 if not is_large else 88.0))
	var w_sh := 62.0 if is_ultra_compact else (62.0 if _is_compact else (66.0 if not is_large else 92.0))
	var w_alb := 28.0 if is_ultra_compact else (58.0 if _is_compact else (62.0 if not is_large else 72.0))
	var w_cl := 24.0 if is_ultra_compact else (26.0 if not is_large else 34.0)

	var bw := pad * 2.0 + w_ang * 2.0 + w_zm + w_lt + w_fl + w_pose + w_sh + w_alb + w_cl + gap * 8.0
	var bx := roundf((vs.x - bw) * 0.5)
	var by := roundf(vs.y - bh - (8.0 if is_ultra_compact else (10.0 if not is_large else 16.0)))
	_bar_rect = Rect2(bx, by, bw, bh)

	var ky := by + pad
	var x := bx + pad
	_btn_left_rect = Rect2(x, ky, w_ang, kh); x += w_ang + gap
	_btn_right_rect = Rect2(x, ky, w_ang, kh); x += w_ang + gap
	_btn_zoom_rect = Rect2(x, ky, w_zm, kh); x += w_zm + gap
	_btn_light_rect = Rect2(x, ky, w_lt, kh); x += w_lt + gap
	_btn_filter_rect = Rect2(x, ky, w_fl, kh); x += w_fl + gap
	_btn_pose_rect = Rect2(x, ky, w_pose, kh); x += w_pose + gap
	_btn_shutter_rect = Rect2(x, ky, w_sh, kh); x += w_sh + gap
	_btn_album_rect = Rect2(x, ky, w_alb, kh); x += w_alb + gap
	_btn_close_rect = Rect2(x, ky, w_cl, kh)

	# Harbor Group Photo top-right viewfinder pills ("合影机位" & optional "3-2-1 合影")
	if harbor_group_photo_available and is_open:
		var m_vf := 16.0 if _tier != M.TIER_DESKTOP else 24.0
		var pill_h := 24.0 if is_ultra_compact else (26.0 if not is_large else 28.0)
		var pill_y := roundf(m_vf + 10.0)
		var rx_edge := roundf(vs.x - m_vf - 14.0)
		var w_gc := 74.0 if is_ultra_compact else (78.0 if not is_large else 88.0)
		_btn_group_cam_rect = Rect2(rx_edge - w_gc, pill_y, w_gc, pill_h)
		if harbor_on_stage and not photo_cd_active:
			var w_sc := 86.0 if is_ultra_compact else (92.0 if not is_large else 104.0)
			_btn_sync_shutter_rect = Rect2(_btn_group_cam_rect.position.x - 6.0 - w_sc, pill_y, w_sc, pill_h)
		else:
			_btn_sync_shutter_rect = Rect2()
	else:
		_btn_group_cam_rect = Rect2()
		_btn_sync_shutter_rect = Rect2()


func _hit_test_tag(p: Vector2) -> String:
	if _btn_left_rect.has_point(p): return "left"
	if _btn_right_rect.has_point(p): return "right"
	if _btn_zoom_rect.has_point(p): return "zoom"
	if _btn_light_rect.has_point(p): return "light"
	if _btn_filter_rect.has_point(p): return "filter"
	if _btn_pose_rect.has_point(p): return "pose"
	if _btn_shutter_rect.has_point(p): return "shutter"
	if _btn_album_rect.has_point(p): return "album"
	if _btn_close_rect.has_point(p): return "close"
	if _btn_group_cam_rect.has_area() and _btn_group_cam_rect.has_point(p): return "group_cam"
	if _btn_sync_shutter_rect.has_area() and _btn_sync_shutter_rect.has_point(p): return "sync_shutter"
	return ""


func preview_bird(p:Vector2)->bool:
	if _polaroid_visible and bird_preview.is_valid():
		var local=bird_preview_transform.affine_inverse()*p
		if bird_preview_rect.has_point(local):
			var uv=(local-bird_preview_rect.position)/bird_preview_rect.size
			if _print_grid.texture != null:
				uv = _print_grid.source_uv(p)
			bird_preview.call(bird_preview_path,bird_preview_uv.position+uv*bird_preview_uv.size)
			return true
	return false

func _gui_input(event: InputEvent) -> void:
	if not is_open or _is_capturing:
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if camera_rig != null and bool(camera_rig.get("is_mouse_panning")):
			if (mm.button_mask & MOUSE_BUTTON_MASK_MIDDLE) == 0:
				if camera_rig.has_method("end_mouse_pan"):
					camera_rig.call("end_mouse_pan")
			else:
				camera_rig.call("update_mouse_pan", mm.relative * _get_ui_pixel_scale())
				accept_event()
				return
		if camera_rig != null and bool(camera_rig.get("is_mouse_peeking")):
			if (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) == 0:
				camera_rig.call("end_mouse_peek", false)
			else:
				camera_rig.call("update_mouse_peek_dx", mm.relative.x * _get_ui_pixel_scale())
				queue_redraw()
				accept_event()
				return
		var nt := _hit_test_tag(mm.position)
		var dirty_m := false
		if not _pressed_tag.is_empty() and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_pressed_tag = ""
			dirty_m = true
		if nt != _hover_tag:
			_hover_tag = nt
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not nt.is_empty() else Control.CURSOR_ARROW
			dirty_m = true
		if dirty_m:
			queue_redraw()
		return
	if event is InputEventMagnifyGesture:
		if camera_rig != null and camera_rig.has_method("apply_magnify_gesture"):
			var delta_steps: int = int(camera_rig.call("apply_magnify_gesture", (event as InputEventMagnifyGesture).factor))
			if delta_steps != 0:
				_sync_zoom_idx_from_rig()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
		accept_event()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			if not _pressed_tag.is_empty():
				_pressed_tag = ""
				queue_redraw()
			if mb.button_index == MOUSE_BUTTON_RIGHT and camera_rig != null:
				camera_rig.call("end_mouse_peek", mb.shift_pressed)
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_MIDDLE and camera_rig != null and camera_rig.has_method("end_mouse_pan"):
				camera_rig.call("end_mouse_pan")
				accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			step_zoom(1, false)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			step_zoom(-1, false)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and camera_rig != null:
			camera_rig.call("begin_mouse_peek", mb.button_index)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE and camera_rig != null and camera_rig.has_method("begin_mouse_pan"):
			camera_rig.call("begin_mouse_pan")
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var p := mb.position
			_pressed_tag = _hit_test_tag(p)
			if preview_bird(p) or (_pressed_tag=="" and not _bar_rect.has_point(p) and bird_click.is_valid() and bird_click.call(p)):
				accept_event()
				return
			if _btn_left_rect.has_point(p):
				if camera_rig != null:
					camera_rig.call("step_peek_yaw", -1, true)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw(); accept_event(); return
			if _btn_right_rect.has_point(p):
				if camera_rig != null:
					camera_rig.call("step_peek_yaw", 1, true)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw(); accept_event(); return
			if _btn_zoom_rect.has_point(p):
				step_zoom(1, true); accept_event(); return
			if _btn_light_rect.has_point(p):
				cycle_lighting_preview(); accept_event(); return
			if _btn_filter_rect.has_point(p):
				cycle_filter(); accept_event(); return
			if _btn_pose_rect.has_point(p):
				trigger_pose(); accept_event(); return
			if _btn_shutter_rect.has_point(p):
				trigger_shutter(); accept_event(); return
			if _btn_album_rect.has_point(p):
				open_album_requested.emit()
				queue_redraw(); accept_event(); return
			if _btn_close_rect.has_point(p):
				close_mode(); accept_event(); return
			if _btn_group_cam_rect.has_area() and _btn_group_cam_rect.has_point(p):
				toggle_group_photo_preset(); accept_event(); return
			if _btn_sync_shutter_rect.has_area() and _btn_sync_shutter_rect.has_point(p):
				if photo_cue_cooldown_sec <= 0.05 and not photo_cd_active:
					harbor_sync_shutter_requested.emit()
				else:
					ValleyPocketUiTheme.play_sfx("deny", self)
				queue_redraw(); accept_event(); return


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or _is_capturing:
		return
	if event is InputEventMagnifyGesture:
		if camera_rig != null and camera_rig.has_method("apply_magnify_gesture"):
			var delta_steps_u: int = int(camera_rig.call("apply_magnify_gesture", (event as InputEventMagnifyGesture).factor))
			if delta_steps_u != 0:
				_sync_zoom_idx_from_rig()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
		var vp_mg := get_viewport()
		if vp_mg != null:
			vp_mg.set_input_as_handled()
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		match kc:
			KEY_C:
				if not event.is_command_or_control_pressed() and not event.alt_pressed and not event.shift_pressed:
					close_mode()
					get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				close_mode(); get_viewport().set_input_as_handled()
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
				trigger_shutter(); get_viewport().set_input_as_handled()
			KEY_G:
				trigger_pose(); get_viewport().set_input_as_handled()
			KEY_F3:
				cycle_lighting_preview()
				var vp_f3 := get_viewport()
				if vp_f3 != null:
					vp_f3.set_input_as_handled()
			KEY_Q, KEY_COMMA:
				if camera_rig != null:
					camera_rig.call("step_peek_yaw", -1, true)
				queue_redraw(); get_viewport().set_input_as_handled()
			KEY_E, KEY_PERIOD:
				if camera_rig != null:
					camera_rig.call("step_peek_yaw", 1, true)
				queue_redraw(); get_viewport().set_input_as_handled()
			KEY_HOME:
				if camera_rig != null:
					camera_rig.call("step_peek_yaw", 0)
				queue_redraw(); get_viewport().set_input_as_handled()
			KEY_V:
				if not (event as InputEventKey).is_command_or_control_pressed() and camera_rig != null:
					camera_rig.call("toggle_overhead_view", false)
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
					get_viewport().set_input_as_handled()
			KEY_U:
				if not (event as InputEventKey).is_command_or_control_pressed():
					var par_cu := get_parent()
					while par_cu != null:
						if par_cu.has_signal("roof_cutaway_requested"):
							par_cu.emit_signal("roof_cutaway_requested")
							break
						par_cu = par_cu.get_parent()
					queue_redraw()
					get_viewport().set_input_as_handled()


static func _ease_out_cubic(t: float) -> float:
	var u := clampf(t, 0.0, 1.0)
	var inv := 1.0 - u
	return 1.0 - inv * inv * inv


func _sync_print_visibility() -> void:
	if is_instance_valid(_print_view):
		_print_view.visible = is_visible_in_tree()


func _clear_print() -> void:
	_print_grid = null
	if is_instance_valid(_print_view):
		_print_view.hide()
		_print_view.queue_free()
	_print_view = null


func _update_print() -> void:
	# Position and hit testing stay in HUD coordinates. Only the paper is drawn
	# outside the low-resolution viewport, at the window's actual pixel density.
	var rm := IsleMotionScript.is_reduced_motion()
	var eject := 1.0 if rm else _ease_out_cubic(_polaroid_elapsed / POLAROID_EJECT_DUR)
	var angle := deg_to_rad(lerpf(-7.5, -2.4, eject))
	var native := Vector2(_print_grid.source.get_size())
	var room := Vector2(136, 84) if _is_compact else Vector2(194, 126)
	var pitch := maxf(1.0, floorf(minf(room.x / native.x, room.y / native.y)))
	var photo_size := native * pitch
	var card := photo_size + Vector2(16, 34)
	var bottom := _bar_rect.position.y if is_open else size.y - (52.0 if _is_compact else 88.0)
	var left := 12.0 if _is_compact else 24.0
	var top := bottom - card.y - (8.0 if _is_compact else 14.0) + (1.0 - eject) * 34.0
	bird_preview_rect = Rect2(-card * 0.5 + Vector2(8, 8), photo_size)
	bird_preview_transform = Transform2D(angle, Vector2(left, top) + card * 0.5)
	var opacity := clampf(minf(_polaroid_elapsed / 0.22, (POLAROID_TOTAL_DUR - _polaroid_elapsed) / POLAROID_FADE_OUT_DUR), 0.0, 1.0)
	var develop := _ease_out_cubic(_polaroid_elapsed / POLAROID_DEVELOP_DUR)
	var tint := Color(1.12, 0.94, 0.80).lerp(Color.WHITE, develop)
	var veil := Color("#4B3B32").lerp(Color("#D8C5AA"), _ease_out_cubic(_polaroid_elapsed / POLAROID_VEIL_COLOR_DUR))
	veil.a = 0.90 * (1.0 - develop)
	var display_scale := _get_ui_pixel_scale() if is_instance_valid(print_host) else 1.0
	_print_view.present(_print_grid, bird_preview_rect, bird_preview_transform, display_scale,
		_polaroid_caption, tint, veil, opacity)


func _draw() -> void:
	if not is_open and not _polaroid_only_mode:
		return
	_compute_layout()
	var f := ValleyPocketUiTheme.get_pixel_font()

	if is_open:
		# 1. Optional subtle Film Tone Wash
		var f_tint: Color = FILTER_PRESETS[_filter_idx]["tint"] as Color
		if f_tint.a > 0.005:
			draw_rect(Rect2(Vector2.ZERO, size), f_tint, true)

		# 2. Rule-of-Thirds Pixel Viewfinder Grid, Center Crosshair & Crisp Corner Brackets
		var m := 16.0 if _tier != M.TIER_DESKTOP else 24.0
		var vf := Rect2(Vector2(m, m), size - Vector2(m * 2.0, m * 2.0 + (_bar_rect.size.y + 16.0)))
		if vf.size.x >= 80.0 and vf.size.y >= 80.0:
			var grid_c := Color(0.98, 0.96, 0.90, 0.20)
			draw_rect(Rect2(roundf(vf.position.x + vf.size.x / 3.0), vf.position.y, 1.0, vf.size.y), grid_c, true)
			draw_rect(Rect2(roundf(vf.position.x + vf.size.x * 2.0 / 3.0), vf.position.y, 1.0, vf.size.y), grid_c, true)
			draw_rect(Rect2(vf.position.x, roundf(vf.position.y + vf.size.y / 3.0), vf.size.x, 1.0), grid_c, true)
			draw_rect(Rect2(vf.position.x, roundf(vf.position.y + vf.size.y * 2.0 / 3.0), vf.size.x, 1.0), grid_c, true)

			# Subtle center viewfinder focus crosshair
			var cc := vf.get_center().round()
			var cross_c := Color(0.98, 0.96, 0.90, 0.36)
			draw_rect(Rect2(cc - Vector2(6.0, 0.0), Vector2(13.0, 1.0)), cross_c, true)
			draw_rect(Rect2(cc - Vector2(0.0, 6.0), Vector2(1.0, 13.0)), cross_c, true)

			var br_c := Color("#FAF5E8")
			var sh_c := Color(0.26, 0.19, 0.18, 0.55)
			var arm := 14.0 if _tier != M.TIER_DESKTOP else 18.0
			var t_br := 2.0
			# Top-left
			draw_rect(Rect2(vf.position.x + 1.0, vf.position.y + 1.0, arm, t_br), sh_c, true)
			draw_rect(Rect2(vf.position.x + 1.0, vf.position.y + 1.0, t_br, arm), sh_c, true)
			draw_rect(Rect2(vf.position.x, vf.position.y, arm, t_br), br_c, true)
			draw_rect(Rect2(vf.position.x, vf.position.y, t_br, arm), br_c, true)
			# Top-right
			draw_rect(Rect2(vf.end.x - arm + 1.0, vf.position.y + 1.0, arm, t_br), sh_c, true)
			draw_rect(Rect2(vf.end.x - t_br + 1.0, vf.position.y + 1.0, t_br, arm), sh_c, true)
			draw_rect(Rect2(vf.end.x - arm, vf.position.y, arm, t_br), br_c, true)
			draw_rect(Rect2(vf.end.x - t_br, vf.position.y, t_br, arm), br_c, true)
			# Bottom-left (hidden while developing polaroid overlaps it)
			if not _polaroid_visible:
				draw_rect(Rect2(vf.position.x + 1.0, vf.end.y - t_br + 1.0, arm, t_br), sh_c, true)
				draw_rect(Rect2(vf.position.x + 1.0, vf.end.y - arm + 1.0, t_br, arm), sh_c, true)
				draw_rect(Rect2(vf.position.x, vf.end.y - t_br, arm, t_br), br_c, true)
				draw_rect(Rect2(vf.position.x, vf.end.y - arm, t_br, arm), br_c, true)
			# Bottom-right
			draw_rect(Rect2(vf.end.x - arm + 1.0, vf.end.y - t_br + 1.0, arm, t_br), sh_c, true)
			draw_rect(Rect2(vf.end.x - t_br + 1.0, vf.end.y - arm + 1.0, t_br, arm), sh_c, true)
			draw_rect(Rect2(vf.end.x - arm, vf.end.y - t_br, arm, t_br), br_c, true)
			draw_rect(Rect2(vf.end.x - t_br, vf.end.y - arm, t_br, arm), br_c, true)

			# Live top-left camera telemetry scope pill
			var yaw_deg := float(camera_rig.call("get_current_yaw_deg")) if (camera_rig != null and camera_rig.has_method("get_current_yaw_deg")) else 0.0
			var yaw_s := "正中" if absf(yaw_deg) < 1.0 else ("左斜" if yaw_deg < 0.0 else "右斜")
			var lt_lbl := String(LIGHT_PRESETS[_light_slot]["label"])
			var fl_lbl := String(FILTER_PRESETS[_filter_idx]["label"])
			var tel := "%s · %s · %s · %s" % [ZOOM_LABELS[_zoom_idx], yaw_s, lt_lbl, fl_lbl]
			if group_photo_preset_active:
				tel = "合影机位 · " + tel
			if _pose_flash_t > 0.01:
				tel = "看镜头！"
			var pill_h := 24.0
			var max_tel_w := maxf(140.0, (_btn_sync_shutter_rect.position.x if _btn_sync_shutter_rect.has_area() else (_btn_group_cam_rect.position.x if _btn_group_cam_rect.has_area() else vf.end.x)) - vf.position.x - 24.0)
			var pill_w := clampf(roundf(M.measure_text_px(tel, 12) + 38.0), 120.0, max_tel_w)
			var pill_r := Rect2(roundf(vf.position.x + 14.0), roundf(vf.position.y + 12.0), pill_w, pill_h)
			M._draw_round_box(self, pill_r, M.COL_SCOPE, Color("#5D574F"), 2, 12)
			M.draw_led(self, Vector2(roundf(pill_r.position.x + 11.0), roundf(pill_r.position.y + (pill_h - 6.0) * 0.5)), true)
			var tel_fit := M.fit_text_px(tel, pill_w - 34.0, 12)
			M.draw_text(self, f, Vector2(roundf(pill_r.position.x + 24.0), M.text_baseline_y(pill_r.position.y, pill_h, 12)), tel_fit, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_ON if (_pose_flash_t > 0.01 or group_photo_preset_active) else M.COL_SCOPE_INK)

			# Harbor Group Photo top-right pills
			if _btn_group_cam_rect.has_area():
				M.draw_icon_keycap(self, _btn_group_cam_rect, "camera", "合影机位", "mint" if group_photo_preset_active else "normal", _pressed_tag == "group_cam", _hover_tag == "group_cam")
			if _btn_sync_shutter_rect.has_area():
				var cd_s := int(ceilf(photo_cue_cooldown_sec))
				var sc_lbl := ("冷却 %ds" % cd_s) if cd_s > 0 else "3-2-1 合影"
				M.draw_icon_keycap(self, _btn_sync_shutter_rect, "sparkle", sc_lbl, "normal" if cd_s > 0 else "coral", _pressed_tag == "sync_shutter", _hover_tag == "sync_shutter")

			# Mirrored top-center 3-2-1 countdown capsule when synced shutter is active
			if photo_cd_active:
				var cd_w := 196.0 if not _is_compact else 168.0
				var cd_h := 32.0
				var cd_r := Rect2(roundf((size.x - cd_w) * 0.5), roundf(vf.position.y + 44.0), cd_w, cd_h)
				M._draw_round_box(self, cd_r, Color("#F7F0DF"), Color("#6E5D4F"), 2, 12)
				var num_r := Rect2(cd_r.position.x + 6.0, cd_r.position.y + 4.0, 24.0, cd_h - 8.0)
				M._draw_round_box(self, num_r, Color("#E5785B"), Color("#422A2D"), 1, 8)
				M.draw_text(self, f, Vector2(num_r.position.x, M.text_baseline_y(num_r.position.y, num_r.size.y, 12)), str(photo_cd_number), HORIZONTAL_ALIGNMENT_CENTER, num_r.size.x, 12, Color("#FFFDF6"), true)
				var cd_msg := "%s 发起合影" % (photo_cd_from_name if not photo_cd_from_name.is_empty() else "旅人")
				M.draw_text(self, f, Vector2(num_r.end.x + 8.0, M.text_baseline_y(cd_r.position.y, cd_r.size.y, 12)), M.fit_text_px(cd_msg, cd_r.size.x - 44.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, Color("#422A2D"), true)

		# 3. Labeled Millennium Camera Control Deck (Single Coral Shutter CTA + Symmetric Angle Chevrons!)
		M.draw_chassis(self, _bar_rect, true, M.COL_PANEL)
		var lt_def := LIGHT_PRESETS[_light_slot]
		M.draw_icon_keycap(self, _btn_left_rect, "chevron_left", "", "normal", _pressed_tag == "left", _hover_tag == "left")
		M.draw_icon_keycap(self, _btn_right_rect, "chevron_right", "", "normal", _pressed_tag == "right", _hover_tag == "right")
		M.draw_icon_keycap(self, _btn_zoom_rect, "zoom_in", ZOOM_LABELS[_zoom_idx], "mint" if _zoom_idx > 0 else "normal", _pressed_tag == "zoom", _hover_tag == "zoom")
		M.draw_icon_keycap(self, _btn_light_rect, String(lt_def["icon"]), String(lt_def["label"]), "mint" if _light_slot > 0 else "normal", _pressed_tag == "light", _hover_tag == "light")
		M.draw_icon_keycap(self, _btn_filter_rect, "palette", String(FILTER_PRESETS[_filter_idx]["label"]), "mint" if _filter_idx > 0 else "normal", _pressed_tag == "filter", _hover_tag == "filter")
		M.draw_icon_keycap(self, _btn_pose_rect, "heart", "镜头" if _is_compact else "看镜头", "mint" if _pose_flash_t > 0.01 else "normal", _pressed_tag == "pose", _hover_tag == "pose")
		M.draw_icon_keycap(self, _btn_shutter_rect, "camera", "快门", "coral", _pressed_tag == "shutter", _hover_tag == "shutter")
		M.draw_icon_keycap(self, _btn_album_rect, "camera_album" if size.x < 480.0 else "book", "" if size.x < 480.0 else "相册", "normal", _pressed_tag == "album", _hover_tag == "album")
		M.draw_icon_keycap(self, _btn_close_rect, "close", "", "normal", _pressed_tag == "close", _hover_tag == "close")
		match _hover_tag:
			"left": M.draw_key_hint(self, _btn_left_rect, "左转镜头")
			"right": M.draw_key_hint(self, _btn_right_rect, "右转镜头")
			"zoom": M.draw_key_hint(self, _btn_zoom_rect, "切换焦距")
			"light": M.draw_key_hint(self, _btn_light_rect, "切换光照")
			"filter": M.draw_key_hint(self, _btn_filter_rect, "切换滤镜")
			"pose": M.draw_key_hint(self, _btn_pose_rect, "看镜头")
			"album": M.draw_key_hint(self, _btn_album_rect, "打开相册")
			"close": M.draw_key_hint(self, _btn_close_rect, "退出拍照")

	var rm := IsleMotionScript.is_reduced_motion()

	# 5. Mechanical Shutter Flash Wash
	if _flash_alpha > 0.005:
		var flash_a := minf(_flash_alpha, 0.18) if rm else _flash_alpha
		draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 0.992, 0.968, flash_a), true)
