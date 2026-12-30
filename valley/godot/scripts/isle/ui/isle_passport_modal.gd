extends Control
class_name IslePassportModal
## MaiValley Physical Leather-Bound Resident Passport Booklet (住民护照 · 双生态皮面 × 实时 3D 体素证件照):
## - Biome-Adaptive Hardcover Editions:
##   * 湖区卷 (Lake Valley): Pine-forest green leather (#2F5240), antique brass foil (#E5BE62), mountain-ridge filigree & contour watermark
##   * 海岛卷 (Ocean Island): Maritime harbor navy leather (#2A4A66), champagne-shell gold foil (#EDC878), twin-wave compass filigree & swell watermark
## - True Live 3D Voxel Character Portrait (VoxelActorRig inside dedicated orthographic studio SubViewport w/ 1px ink outline;
##   drag left/right or click to rotate 3D character; zero deprecated 2D character sprites!)
## - Direct Two-Column Unlocked Prefix x Suffix Selector toggled directly from the Gold-Foil Title Plaque (zero blind cycle buttons!).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const VoxelActorRigScript = preload("res://scripts/voxel_character/voxel_actor_rig.gd")
const VoxelPaintBookScript = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const VoxelBridgeScript = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const VoxelPatchScript = preload("res://scripts/voxel_character/voxel_patch_mesh.gd")
const StudioThumbsScript = preload("res://scripts/isle/ui/isle_character_studio_thumbs.gd")
const IsleScrollbarDragScript = preload("res://scripts/isle/ui/isle_scrollbar_drag.gd")

signal title_changed(prefix: String, suffix: String)
signal profile_requested()
signal closed()
signal peer_block_toggled(fp_id: String, blocked: bool)
signal peer_say_to_requested(fp_id: String, display_name: String)

const SNAP_YAWS_DEG: Array[float] = [10.0, 38.0, 74.0, 180.0, -34.0]
const SNAP_YAW_LABELS: Array[String] = ["正面", "右前", "侧面", "背面", "左前"]
const STUDIO_PITCH_DEG := -16.0
const ALL_SKIN_PARTS: Array[String] = ["头部", "躯干", "右臂", "右手", "左臂", "左手", "右腿", "左腿"]

const COL_PAGE_LEFT := Color("#FCF9F0")
const COL_PAGE_RIGHT := Color("#F9F4E6")
const COL_PAGE_EDGE := Color("#DFD6C0")
const COL_PAGE_BORDER := Color("#9A8E79")

const COVER_THEME_LAKE := {
	"id": "lake",
	"cover_dark": Color("#263D30"),
	"cover_lip": Color("#264032"),
	"cover_face": Color("#2F5240"),
	"cover_hi": Color("#48735C"),
	"crest_bg": Color("#264133"),
	"crest_icon": "leaf",
	"crest_accent": Color("#A9E2B2"),
	"foil_gold": Color("#E5BE62"),
	"foil_cream": Color("#FAF3DD"),
	"foil_dim": Color("#DEC890"),
	"pill_bg": Color("#264334"),
	"pill_bd": Color("#6C8F77"),
	"page_stack": Color("#D2C8B0"),
	"spine_thread": Color("#E3C77D"),
	"watermark": Color(0.42, 0.50, 0.39, 0.070),
	"biome_ink": Color("#26754B"),
	"studio_bg": Color("#DFECE0"),
	"studio_plinth": Color("#8EB58E"),
	"port_sub": "湖区栈桥核发",
	"port_icon": "map",
}

const COVER_THEME_ISLAND := {
	"id": "island",
	"cover_dark": Color("#26394D"),
	"cover_lip": Color("#263F56"),
	"cover_face": Color("#2A4A66"),
	"cover_hi": Color("#4A7496"),
	"crest_bg": Color("#263F57"),
	"crest_icon": "lifebuoy",
	"crest_accent": Color("#B4E6EE"),
	"foil_gold": Color("#EDC878"),
	"foil_cream": Color("#FFF7E5"),
	"foil_dim": Color("#E8D3A2"),
	"pill_bg": Color("#26425B"),
	"pill_bd": Color("#6A92B2"),
	"page_stack": Color("#CBD2D6"),
	"spine_thread": Color("#95C3DE"),
	"watermark": Color(0.32, 0.47, 0.58, 0.072),
	"biome_ink": Color("#2B678A"),
	"studio_bg": Color("#DFECF5"),
	"studio_plinth": Color("#8AB2CA"),
	"port_sub": "海岛港口核发",
	"port_icon": "plane",
}

var db: IsleContentDBScript
var onboarding: IsleOnboardingScript
var nook_miles: IsleNookMilesScript
var wallet: IsleWalletScript
var tile_map: Variant = null
var clock: Variant = null
var town_hall: Variant = null
var villagers: Variant = null
var player_actor: Variant = null
var thumb_baker: Variant = null
var player_base_recipe: Dictionary = {}
var live_portrait_tex: Texture2D = null # Preserved for backwards-compatible external checks; UI renders 3D VoxelActorRig!
var biome_override: String = "" # "" = auto from tile_map/runtime_context, "lake" | "island"

var is_open: bool = false
var _word_tray_open: bool = false
var _yaw_step_idx: int = 0
var _yaw_deg: float = SNAP_YAWS_DEG[0]
var _dragging_portrait: bool = false
var _drag_moved: bool = false
var _drag_start_x: float = 0.0
var _drag_last_x: float = 0.0

var _pref_scroll_y: float = 0.0
var _suff_scroll_y: float = 0.0
var _pref_max_scroll: float = 0.0
var _suff_max_scroll: float = 0.0
var _pref_scrollbar: IsleScrollbarDragScript = IsleScrollbarDragScript.new()
var _suff_scrollbar: IsleScrollbarDragScript = IsleScrollbarDragScript.new()
var _title_pop_t: float = 0.0

var _panel_rect: Rect2 = Rect2()
var _spread_rect: Rect2 = Rect2()
var _left_page_rect: Rect2 = Rect2()
var _spine_rect: Rect2 = Rect2()
var _right_page_rect: Rect2 = Rect2()

var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _close_btn: MBtn
var _profile_btn: MBtn
var _say_to_btn: MBtn
var home_visit: Variant
var _tier_cycle_btn: MBtn = null
var _kick_guest_btn: MBtn = null
var _block_btn: MBtn

var _remote_peer_mode: bool = false
var _remote_peer_info: Dictionary = {}
var _remote_peer_book: RefCounted = null
var _remote_plain_book: RefCounted = null

var _left_hdr_rect: Rect2 = Rect2()
var _portrait_rect: Rect2 = Rect2()
var _island_tag_rect: Rect2 = Rect2()
var _arrival_pill_rect: Rect2 = Rect2()
var _hero_card_rect: Rect2 = Rect2()
var _title_plaque_rect: Rect2 = Rect2()
var _info_card_rects: Array[Rect2] = []
var _word_col_rects: Array[Rect2] = []
var _word_list_rects: Array[Rect2] = []
var _remote_origin_card_rect: Rect2 = Rect2()
var _remote_heard_card_rect: Rect2 = Rect2()
var _remote_actions_rect: Rect2 = Rect2()

var _hit_rects: Dictionary = {}
var _chip_hits: Array[Dictionary] = []
var _info_hint_rects: Dictionary = {}
var _hover_info_id: String = ""
var _hover_hint_entries: Dictionary = {}
var _kstate: M.KeycapState

var _flag_cache_pixels: PackedInt32Array = PackedInt32Array()
var _flag_cache_tex: ImageTexture = null
var _default_flag_tex: ImageTexture = null

# Dedicated Live 3D Voxel Studio Portrait Stage
var _voxel_vp: SubViewport = null
var _voxel_cam: Camera3D = null
var _voxel_env: Environment = null
var _voxel_plinth_mat: StandardMaterial3D = null
var _voxel_rig: Node3D = null
var _active_book: RefCounted = null
var _fallback_book: RefCounted = null
var _headless_3d_tex: ImageTexture = null
var _headless_yaw_cached: float = -999.0
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)
var _cached_life_visa: Dictionary = {}
var _life_visa_dirty: bool = true


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()
	_kstate = M.get_keycap_state(self)

	_profile_btn = MBtn.new("book", "个人档案", "gold", Vector2(86, 24), false, "档案")
	_profile_btn.pressed.connect(_on_profile_pressed)
	_profile_btn.mouse_entered.connect(_clear_info_hover)
	add_child(_profile_btn)

	_close_btn = MBtn.new("close", "关闭", "normal", Vector2(32, 30), true, "")
	_close_btn.pressed.connect(func() -> void: close_modal())
	_close_btn.mouse_entered.connect(_clear_info_hover)
	add_child(_close_btn)

	_say_to_btn = MBtn.new("chat", "对这位旅人说话", "mint", Vector2(124, 30), false, "对 Ta 说话")
	_say_to_btn.visible = false
	_say_to_btn.pressed.connect(_on_say_to_pressed)
	_say_to_btn.mouse_entered.connect(_clear_info_hover)
	add_child(_say_to_btn)

	_block_btn = MBtn.new("lock", "屏蔽该旅人的发言与自定义装扮", "coral", Vector2(116, 30), false, "屏蔽此人")
	_block_btn.visible = false
	_block_btn.pressed.connect(_on_block_toggle_pressed)
	_block_btn.mouse_entered.connect(_clear_info_hover)
	add_child(_block_btn)

	_tier_cycle_btn = MBtn.new("cycle", "切换访客协助权限", "normal", Vector2(92, 24), false, "权限·默认")
	_tier_cycle_btn.visible = false
	_tier_cycle_btn.pressed.connect(_cycle_guest_tier)
	_tier_cycle_btn.mouse_entered.connect(_clear_info_hover)
	add_child(_tier_cycle_btn)

	_kick_guest_btn = MBtn.new("logout", "请这位访客离开家园", "danger", Vector2(56, 24), false, "请离")
	_kick_guest_btn.visible = false
	_kick_guest_btn.pressed.connect(_change_tier.bind("kick"))
	_kick_guest_btn.mouse_entered.connect(_clear_info_hover)
	add_child(_kick_guest_btn)

	resized.connect(_on_resized)
	set_process(false)


func _exit_tree() -> void:
	_teardown_voxel_portrait_stage()


func _teardown_voxel_portrait_stage() -> void:
	if _voxel_vp != null:
		_voxel_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if is_instance_valid(_voxel_vp):
			_voxel_vp.queue_free()
		_voxel_vp = null
	_voxel_cam = null
	_voxel_env = null
	_voxel_plinth_mat = null
	_voxel_rig = null
	_active_book = null


func _request_voxel_render() -> void:
	if _voxel_vp != null and is_instance_valid(_voxel_vp):
		_voxel_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _init_voxel_portrait_stage() -> void:
	if DisplayServer.get_name() == "headless" or _voxel_vp != null:
		return
	_voxel_vp = SubViewport.new()
	_voxel_vp.name = "PassportVoxelStudioVP"
	_voxel_vp.size = Vector2i(96, 100)
	_voxel_vp.transparent_bg = false
	_voxel_vp.msaa_3d = Viewport.MSAA_DISABLED
	_voxel_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_voxel_vp.use_taa = false
	_voxel_vp.use_debanding = false
	_voxel_vp.own_world_3d = true
	_voxel_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_voxel_vp)

	_voxel_cam = Camera3D.new()
	_voxel_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_voxel_cam.near = 0.5
	_voxel_cam.far = 80.0
	_voxel_cam.current = true
	_voxel_env = Environment.new()
	_voxel_env.background_mode = Environment.BG_COLOR
	_voxel_env.background_color = Color("#DCEAD9")
	_voxel_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_voxel_env.ambient_light_sky_contribution = 0.0
	_voxel_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_voxel_env.ambient_light_color = Color("#738094")
	_voxel_env.ambient_light_energy = 0.56
	_voxel_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_voxel_cam.environment = _voxel_env
	_voxel_vp.add_child(_voxel_cam)

	var render_method := RenderingServer.get_current_rendering_method()
	if render_method in ["forward_plus", "gl_compatibility", "mobile"]:
		var outline_sh := load("res://shaders/outline_post.gdshader") as Shader
		if outline_sh != null:
			var post := MeshInstance3D.new()
			var quad := QuadMesh.new()
			quad.size = Vector2(2.0, 2.0)
			post.mesh = quad
			post.extra_cull_margin = 16384.0
			post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var ink := ShaderMaterial.new()
			ink.shader = outline_sh
			ink.set_shader_parameter("hd2d_enabled", false)
			ink.set_shader_parameter("turbo_mode", render_method == "gl_compatibility")
			post.material_override = ink
			_voxel_cam.add_child(post)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46.0, -30.0, 0.0)
	sun.light_color = Color("#FFF5EB")
	sun.light_energy = 0.94
	sun.shadow_enabled = false
	_voxel_vp.add_child(sun)

	var plinth := MeshInstance3D.new()
	var floor_plane := PlaneMesh.new()
	floor_plane.size = Vector2(28.0, 28.0)
	plinth.mesh = floor_plane
	plinth.position = Vector3(0.0, 0.0, 0.0)
	plinth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_voxel_plinth_mat = StandardMaterial3D.new()
	_voxel_plinth_mat.albedo_color = Color("#8EB58E")
	_voxel_plinth_mat.roughness = 1.0
	_voxel_plinth_mat.metallic = 0.0
	_voxel_plinth_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	plinth.material_override = _voxel_plinth_mat
	_voxel_vp.add_child(plinth)

	_voxel_rig = VoxelActorRigScript.new()
	_voxel_vp.add_child(_voxel_rig)


func _get_remote_plain_book() -> RefCounted:
	if _remote_plain_book == null:
		_remote_plain_book = VoxelBridgeScript.book_for_builtin("clover")
	return _remote_plain_book


func _resolve_remote_peer_book() -> RefCounted:
	if bool(_remote_peer_info.get("blocked", false)):
		return _get_remote_plain_book()
	var pb_v: Variant = _remote_peer_info.get("paint_book", null)
	if pb_v is RefCounted and (pb_v as RefCounted).has_method("to_voxel_dict"):
		return pb_v as RefCounted
	if pb_v is Dictionary and not (pb_v as Dictionary).is_empty():
		var pb := VoxelPaintBookScript.new(false)
		if pb.from_voxel_dict(pb_v as Dictionary, true):
			return pb
	var rec_v: Variant = _remote_peer_info.get("recipe", {})
	if rec_v is Dictionary and not (rec_v as Dictionary).is_empty():
		return VoxelBridgeScript.book_from_recipe(rec_v as Dictionary, "clover")
	return _get_remote_plain_book()


func _sync_voxel_studio_actor(force_book: bool = false) -> void:
	var target_book: RefCounted = null
	if _remote_peer_mode:
		if _remote_peer_book == null or force_book:
			_remote_peer_book = _resolve_remote_peer_book()
		target_book = _remote_peer_book
	else:
		if player_actor != null and is_instance_valid(player_actor) and player_actor.get("voxel_book") != null:
			target_book = player_actor.get("voxel_book") as RefCounted
		if target_book == null:
			if _fallback_book == null or force_book:
				var rec := player_base_recipe
				if rec.is_empty() and onboarding != null:
					rec = onboarding.get_effective_player_recipe()
				if not rec.is_empty():
					_fallback_book = VoxelBridgeScript.book_from_recipe(rec, "clover")
				else:
					_fallback_book = VoxelBridgeScript.book_for_builtin("clover")
			target_book = _fallback_book

	if target_book == null:
		return

	var book_changed := (_active_book != target_book) or force_book
	_active_book = target_book

	if _voxel_vp != null and _voxel_rig != null:
		if book_changed:
			if _voxel_rig.get("book") == null:
				_voxel_rig.call("setup", target_book)
			else:
				_voxel_rig.call("apply_book", target_book)
			_voxel_rig.set("painting_mode", false)
			_voxel_rig.set("mode", 0)
			_voxel_rig.call("set_expression", 2)
			_voxel_rig.call("set_pixel_perfect_mode", true, STUDIO_PITCH_DEG)
			_voxel_rig.call("pose", 0.0)
		var prev_yaw := _voxel_rig.rotation_degrees.y
		_voxel_rig.rotation_degrees = Vector3(0.0, _yaw_deg, 0.0)
		_update_voxel_studio_camera()
		if book_changed or not is_equal_approx(prev_yaw, _yaw_deg):
			_request_voxel_render()
	elif DisplayServer.get_name() == "headless":
		if book_changed or _headless_3d_tex == null or absf(_headless_yaw_cached - _yaw_deg) > 0.5:
			_headless_yaw_cached = _yaw_deg
			_headless_3d_tex = StudioThumbsScript._render_rig_thumb(target_book, _yaw_deg, STUDIO_PITCH_DEG, ALL_SKIN_PARTS, 88)


func _update_voxel_studio_camera() -> void:
	if _voxel_vp == null or _voxel_cam == null or _voxel_rig == null:
		return
	var ct := get_cover_theme()
	if _voxel_env != null:
		_voxel_env.background_color = ct["studio_bg"] as Color
	if _voxel_plinth_mat != null:
		_voxel_plinth_mat.albedo_color = ct["studio_plinth"] as Color

	var inner := _inner_photo_rect()
	if inner.size.x >= 24.0 and inner.size.y >= 24.0:
		# Crisp 1:2 pixel density inside photo frame -> authentic 1-uipx pixel outline & zero subpixel shimmer!
		var vp_w := maxi(64, int(roundf(inner.size.x * 0.52)))
		var vp_h := maxi(64, int(roundf(inner.size.y * 0.52)))
		vp_w += vp_w % 2
		vp_h += vp_h % 2
		if _voxel_vp.size != Vector2i(vp_w, vp_h):
			_voxel_vp.size = Vector2i(vp_w, vp_h)

	var body_h := 8.0
	var metrics_v: Variant = _voxel_rig.get("metrics")
	if metrics_v is Dictionary:
		body_h = float((metrics_v as Dictionary).get("body_h", 8.0))
	var dh := body_h - 8.0
	var focus_y := 1.18 + dh * 0.52 * VoxelPatchScript.UNIT_M
	var ortho_h := 2.78 + dh * 0.14
	_voxel_cam.rotation_degrees = Vector3(STUDIO_PITCH_DEG, 0.0, 0.0)
	_voxel_cam.size = ortho_h
	var center := Vector3(0.0, focus_y, 0.0)
	_voxel_cam.position = center + _voxel_cam.basis.z * 24.0
	_request_voxel_render()


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	if _title_pop_t > 0.0:
		_title_pop_t = maxf(0.0, _title_pop_t - delta * 4.5)
		queue_redraw()
		if _title_pop_t <= 0.0:
			set_process(false)
	else:
		set_process(false)


func _trigger_title_pop() -> void:
	_title_pop_t = 1.0
	if is_open and DisplayServer.get_name() != "headless":
		set_process(true)
	queue_redraw()


func _on_resized() -> void:
	if is_open:
		_layout_dirty = true
		_compute_layout()
		_update_voxel_studio_camera()
		queue_redraw()


func _on_thumbs_baked() -> void:
	if is_open:
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_onb: IsleOnboardingScript, p_miles: IsleNookMilesScript, p_wallet: IsleWalletScript) -> void:
	db = p_db
	onboarding = p_onb
	nook_miles = p_miles
	wallet = p_wallet


func setup_extended(
	p_tile_map: Variant = null,
	p_clock: Variant = null,
	p_town_hall: Variant = null,
	p_villagers: Variant = null,
	p_actor: Variant = null,
	p_thumb_baker: Variant = null
) -> void:
	if p_tile_map != null:
		tile_map = p_tile_map
	if p_clock != null:
		clock = p_clock
	if p_town_hall != null:
		town_hall = p_town_hall
	if p_villagers != null:
		villagers = p_villagers
	if p_actor != null:
		player_actor = p_actor
	if p_thumb_baker != null:
		thumb_baker = p_thumb_baker
		if thumb_baker.has_signal("thumbnails_ready") and not thumb_baker.is_connected("thumbnails_ready", _on_thumbs_baked):
			thumb_baker.connect("thumbnails_ready", _on_thumbs_baked)
	if is_open:
		_sync_voxel_studio_actor(true)
		queue_redraw()


func set_live_portrait_texture(tex: Texture2D) -> void:
	live_portrait_tex = tex
	if is_open:
		_sync_voxel_studio_actor(true)
		queue_redraw()


static func _short_fp_suffix(fp_id: String) -> String:
	var clean := fp_id.strip_edges()
	if clean.is_empty():
		return "远行客"
	var body := clean.trim_prefix("hb_")
	if body.is_empty():
		body = clean
	return body.right(6) if body.length() > 6 else body


static func _normalize_heard_lines(raw_v: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (raw_v is Array):
		return out
	for item in (raw_v as Array):
		if item is String:
			var txt := String(item).strip_edges()
			if not txt.is_empty():
				out.append({"text": txt, "time_hm": ""})
		elif item is Dictionary:
			var d := item as Dictionary
			var txt_d := String(d.get("text", "")).strip_edges()
			if not txt_d.is_empty():
				out.append({
					"text": txt_d,
					"time_hm": String(d.get("time_hm", "")).strip_edges(),
				})
	return out


func _normalize_remote_peer_info(peer_info: Dictionary, base: Dictionary = {}) -> Dictionary:
	var fp_s := String(peer_info.get("fp_id", base.get("fp_id", ""))).strip_edges()
	var nm_s := String(peer_info.get("name", base.get("name", ""))).strip_edges()
	if nm_s.is_empty():
		nm_s = "海港旅人"
	var hm_s := String(peer_info.get("home_name", peer_info.get("home", base.get("home_name", "")))).strip_edges()
	if hm_s.is_empty():
		hm_s = "远方家园"
	var biome_s := String(base.get("home_biome", "island")).strip_edges().to_lower()
	if peer_info.has("home_biome") and not String(peer_info.get("home_biome", "")).strip_edges().is_empty():
		var rb := String(peer_info["home_biome"]).strip_edges().to_lower()
		biome_s = "lake" if rb == "lake" else "island"
	elif peer_info.has("is_lake"):
		biome_s = "lake" if bool(peer_info["is_lake"]) else "island"
	var ttl_s := String(peer_info.get("title", base.get("title", ""))).strip_edges()
	if ttl_s.is_empty():
		ttl_s = "吹海风的旅人"
	var pb_v: Variant = peer_info["paint_book"] if peer_info.has("paint_book") else base.get("paint_book", null)
	if pb_v is Dictionary:
		pb_v = (pb_v as Dictionary).duplicate(true)
	var rec_d: Dictionary = {}
	if peer_info.has("recipe") and peer_info["recipe"] is Dictionary:
		rec_d = (peer_info["recipe"] as Dictionary).duplicate(true)
	elif base.get("recipe") is Dictionary:
		rec_d = (base["recipe"] as Dictionary).duplicate(true)
	var blk := bool(peer_info.get("blocked", base.get("blocked", false)))
	var lines: Array[Dictionary] = _normalize_heard_lines(peer_info["heard_lines"]) if peer_info.has("heard_lines") else _normalize_heard_lines(base.get("heard_lines", []))
	return {
		"fp_id": fp_s,
		"name": nm_s,
		"home_name": hm_s,
		"home_biome": biome_s,
		"is_lake": (biome_s == "lake"),
		"title": ttl_s,
		"paint_book": pb_v,
		"recipe": rec_d,
		"blocked": blk,
		"heard_lines": lines,
	}


func _cycle_guest_tier() -> void:
	if not _remote_peer_mode or home_visit == null or home_visit.mode != "HOST_HOME":
		return
	var order := ["default", "assist", "full"]
	var cur := String(home_visit.tiers.get(get_remote_peer_fp(), "default"))
	var idx := order.find(cur)
	var nxt: String = order[(idx + 1) % order.size()]
	if home_visit.set_tier(get_remote_peer_fp(), nxt):
		ValleyPocketUiTheme.play_sfx("tab", self)
		_sync_remote_buttons()
		_compute_layout()
		queue_redraw()


func _change_tier(value: String) -> void:
	if _remote_peer_mode and home_visit != null and home_visit.set_tier(get_remote_peer_fp(), value):
		if value == "kick":
			close_modal()
		else:
			_sync_remote_buttons()
			_compute_layout()
			queue_redraw()


func _sync_remote_buttons() -> void:
	var show_host_controls: bool = _remote_peer_mode and home_visit != null and String(home_visit.mode) == "HOST_HOME"
	if _tier_cycle_btn != null:
		_tier_cycle_btn.visible = show_host_controls
	if _kick_guest_btn != null:
		_kick_guest_btn.visible = show_host_controls
	if show_host_controls and _tier_cycle_btn != null:
		var current := String(home_visit.tiers.get(get_remote_peer_fp(), "default"))
		var tier_zh: String = {"default": "默认", "assist": "协助", "full": "完全"}.get(current, "默认")
		_tier_cycle_btn.display_label = tier_zh if _is_compact else ("权限·%s" % tier_zh)
		_tier_cycle_btn.tone = "mint" if current != "default" else "normal"
		_tier_cycle_btn.queue_redraw()
		if _kick_guest_btn != null:
			_kick_guest_btn.queue_redraw()
	if _profile_btn != null:
		_profile_btn.visible = not _remote_peer_mode
	if _say_to_btn == null or _block_btn == null:
		return
	_say_to_btn.visible = _remote_peer_mode
	_block_btn.visible = _remote_peer_mode
	if not _remote_peer_mode:
		return
	var blk := bool(_remote_peer_info.get("blocked", false))
	_say_to_btn.disabled = blk
	_say_to_btn.tone = "locked" if blk else "mint"
	_say_to_btn.display_label = "对 Ta 说话"
	_say_to_btn.hover_label = "已屏蔽该旅人" if blk else "对这位旅人说话"
	_say_to_btn.queue_redraw()
	_block_btn.disabled = false
	_block_btn.icon_name = "unlock" if blk else "lock"
	_block_btn.tone = "normal" if blk else "coral"
	_block_btn.display_label = "取消屏蔽" if blk else "屏蔽此人"
	_block_btn.hover_label = "恢复展示该旅人的发言与自定义装扮" if blk else "屏蔽该旅人的发言与自定义装扮"
	_block_btn.queue_redraw()


func open_remote_peer_card(peer_info: Dictionary) -> void:
	_remote_peer_mode = true
	_remote_peer_info = _normalize_remote_peer_info(peer_info, {})
	_remote_peer_book = _resolve_remote_peer_book()
	is_open = true
	visible = true
	_yaw_step_idx = 0
	_yaw_deg = SNAP_YAWS_DEG[0]
	_dragging_portrait = false
	_word_tray_open = false
	_pref_scrollbar.reset()
	_suff_scrollbar.reset()
	_layout_dirty = true
	_sync_remote_buttons()
	_init_voxel_portrait_stage()
	_compute_layout()
	_sync_voxel_studio_actor(true)
	_request_voxel_render()
	set_process(false)
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func update_remote_peer_card(peer_info: Dictionary) -> void:
	if not is_open or not _remote_peer_mode or peer_info.is_empty():
		return
	var incoming_fp := String(peer_info.get("fp_id", "")).strip_edges()
	var cur_fp := get_remote_peer_fp()
	if not cur_fp.is_empty() and incoming_fp != cur_fp:
		return
	_remote_peer_info = _normalize_remote_peer_info(peer_info, _remote_peer_info)
	_word_tray_open = false
	_remote_peer_book = _resolve_remote_peer_book()
	_sync_remote_buttons()
	_layout_dirty = true
	_compute_layout()
	_sync_voxel_studio_actor(true)
	_request_voxel_render()
	queue_redraw()


func _reset_remote_peer_state() -> void:
	_remote_peer_mode = false
	_remote_peer_info.clear()
	_remote_peer_book = null
	_sync_remote_buttons()
	_layout_dirty = true


func clear_remote_peer_mode() -> void:
	var was_remote := _remote_peer_mode
	_reset_remote_peer_state()
	if is_open and was_remote:
		_compute_layout()
		_sync_voxel_studio_actor(true)
		_request_voxel_render()
		queue_redraw()


func is_remote_peer_mode() -> bool:
	return _remote_peer_mode


func get_remote_peer_fp() -> String:
	if not _remote_peer_mode:
		return ""
	return String(_remote_peer_info.get("fp_id", ""))


func _on_say_to_pressed() -> void:
	if not _remote_peer_mode or bool(_remote_peer_info.get("blocked", false)):
		return
	var fp := get_remote_peer_fp()
	var disp := String(_remote_peer_info.get("name", "海港旅人"))
	ValleyPocketUiTheme.play_sfx("confirm", self)
	peer_say_to_requested.emit(fp, disp)
	close_modal()


func _on_block_toggle_pressed() -> void:
	if not _remote_peer_mode:
		return
	var new_blocked := not bool(_remote_peer_info.get("blocked", false))
	_remote_peer_info["blocked"] = new_blocked
	_remote_peer_book = _resolve_remote_peer_book()
	_sync_remote_buttons()
	_sync_voxel_studio_actor(true)
	_request_voxel_render()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()
	peer_block_toggled.emit(get_remote_peer_fp(), new_blocked)


func open_modal() -> void:
	_reset_remote_peer_state()
	is_open = true
	visible = true
	_yaw_step_idx = 0
	_yaw_deg = SNAP_YAWS_DEG[0]
	_dragging_portrait = false
	_word_tray_open = false
	_pref_scrollbar.reset()
	_suff_scrollbar.reset()
	_life_visa_dirty = true
	_layout_dirty = true
	_init_voxel_portrait_stage()
	_compute_layout()
	_sync_voxel_studio_actor(true)
	_request_voxel_render()
	_scroll_equipped_words_into_view()
	set_process(false)
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		_reset_remote_peer_state()
		return
	is_open = false
	_dragging_portrait = false
	_pref_scrollbar.reset()
	_suff_scrollbar.reset()
	_reset_remote_peer_state()
	set_process(false)
	_teardown_voxel_portrait_stage()
	_hit_rects.clear()
	_chip_hits.clear()
	_info_hint_rects.clear()
	_hover_hint_entries.clear()
	_hover_info_id = ""
	if _kstate != null:
		_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func _on_profile_pressed() -> void:
	ValleyPocketUiTheme.play_sfx("confirm", self)
	profile_requested.emit()


func _toggle_word_tray() -> void:
	if _remote_peer_mode:
		return
	_word_tray_open = not _word_tray_open
	_pref_scrollbar.reset()
	_suff_scrollbar.reset()
	_compute_layout()
	if _word_tray_open:
		_scroll_equipped_words_into_view()
		_rebuild_interactive_hits()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _step_portrait_yaw() -> void:
	_yaw_step_idx = (_yaw_step_idx + 1) % SNAP_YAWS_DEG.size()
	_yaw_deg = SNAP_YAWS_DEG[_yaw_step_idx]
	_sync_voxel_studio_actor(false)
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _get_yaw_badge_label() -> String:
	for i in range(SNAP_YAWS_DEG.size()):
		if absf(wrapf(_yaw_deg - SNAP_YAWS_DEG[i], -180.0, 180.0)) <= 12.0:
			return SNAP_YAW_LABELS[i]
	var w := wrapf(_yaw_deg, -180.0, 180.0)
	if absf(w) > 135.0:
		return "背面"
	return "右侧" if w > 0.0 else "左侧"


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func get_cover_theme() -> Dictionary:
	return COVER_THEME_LAKE if _is_lake_biome() else COVER_THEME_ISLAND


func _inner_photo_rect() -> Rect2:
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 760.0 and size.y >= 460.0)
	var mat_pad := 6.0 if not is_large else 8.0
	return _portrait_rect.grow(-mat_pad)


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.5 or a.size.y <= 0.5 or b.size.x <= 0.5 or b.size.y <= 0.5:
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var btn_rects: Array[Rect2] = [
		Rect2(_close_btn.position, _close_btn.size),
	]
	if _profile_btn != null and _profile_btn.visible:
		btn_rects.append(Rect2(_profile_btn.position, _profile_btn.size))
	if _say_to_btn != null and _say_to_btn.visible:
		btn_rects.append(Rect2(_say_to_btn.position, _say_to_btn.size))
	if _block_btn != null and _block_btn.visible:
		btn_rects.append(Rect2(_block_btn.position, _block_btn.size))
	if _tier_cycle_btn != null and _tier_cycle_btn.visible:
		btn_rects.append(Rect2(_tier_cycle_btn.position, _tier_cycle_btn.size))
	if _kick_guest_btn != null and _kick_guest_btn.visible:
		btn_rects.append(Rect2(_kick_guest_btn.position, _kick_guest_btn.size))

	var content_rects: Array[Rect2] = [
		_left_hdr_rect,
		_portrait_rect,
		_island_tag_rect,
		_arrival_pill_rect,
		_hero_card_rect,
	]
	if _remote_peer_mode:
		content_rects.append(_remote_origin_card_rect)
		content_rects.append(_remote_heard_card_rect)
	elif _word_tray_open:
		for wc in _word_col_rects:
			content_rects.append(wc)
	else:
		for ic in _info_card_rects:
			content_rects.append(ic)

	var all_rects: Array[Rect2] = [_panel_rect, _spread_rect, _left_page_rect, _spine_rect, _right_page_rect]
	for cr in content_rects:
		all_rects.append(cr)
	for br in btn_rects:
		all_rects.append(br)

	var overflow := 0
	for r in all_rects:
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1

	var internal_overlaps := 0
	var check_cards: Array[Rect2] = []
	for cr in content_rects:
		check_cards.append(cr)
	for br in btn_rects:
		check_cards.append(br)
	for i in range(check_cards.size()):
		for j in range(i + 1, check_cards.size()):
			if _rects_overlap(check_cards[i], check_cards[j]):
				internal_overlaps += 1

	var page_zones: Array[Rect2] = [_left_page_rect, _spine_rect, _right_page_rect]
	for i in range(page_zones.size()):
		for j in range(i + 1, page_zones.size()):
			if _rects_overlap(page_zones[i], page_zones[j]):
				internal_overlaps += 1

	return {
		"compact": _is_compact,
		"biome": "lake" if _is_lake_biome() else "island",
		"remote_peer_mode": _remote_peer_mode,
		"remote_blocked": bool(_remote_peer_info.get("blocked", false)) if _remote_peer_mode else false,
		"word_tray_open": _word_tray_open,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"panel_rect": _panel_rect,
		"portrait_rect": _portrait_rect,
	}


func _select_prefix_direct(word: String, idx: int) -> void:
	if nook_miles == null or word.is_empty():
		return
	if word == nook_miles.equipped_prefix:
		return
	ValleyPocketUiTheme.play_sfx("tab", self)
	_trigger_title_pop()
	title_changed.emit(word, nook_miles.equipped_suffix)
	_scroll_word_into_view(true, idx)
	_rebuild_interactive_hits()
	queue_redraw()


func _select_suffix_direct(word: String, idx: int) -> void:
	if nook_miles == null or word.is_empty():
		return
	if word == nook_miles.equipped_suffix:
		return
	ValleyPocketUiTheme.play_sfx("tab", self)
	_trigger_title_pop()
	title_changed.emit(nook_miles.equipped_prefix, word)
	_scroll_word_into_view(false, idx)
	_rebuild_interactive_hits()
	queue_redraw()


func _word_chip_metrics() -> Vector2:
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 760.0 and size.y >= 460.0)
	var chip_h := 22.0 if _is_compact else (24.0 if not is_large else 26.0)
	var chip_gap := 4.0 if _is_compact else 5.0
	return Vector2(chip_h, chip_gap)


func _scroll_equipped_words_into_view() -> void:
	if nook_miles == null:
		return
	var p_idx := nook_miles.unlocked_prefixes.find(nook_miles.equipped_prefix)
	var s_idx := nook_miles.unlocked_suffixes.find(nook_miles.equipped_suffix)
	if p_idx >= 0:
		_scroll_word_into_view(true, p_idx)
	if s_idx >= 0:
		_scroll_word_into_view(false, s_idx)


func _scroll_word_into_view(is_prefix: bool, idx: int) -> void:
	if _word_list_rects.size() < 2 or idx < 0:
		return
	var lr := _word_list_rects[0 if is_prefix else 1]
	if lr.size.y <= 4.0:
		return
	var m := _word_chip_metrics()
	var step := m.x + m.y
	var top_y := float(idx) * step
	var bot_y := top_y + m.x
	var cur := _pref_scroll_y if is_prefix else _suff_scroll_y
	if top_y < cur:
		cur = top_y
	elif bot_y > cur + lr.size.y:
		cur = bot_y - lr.size.y
	if is_prefix:
		_pref_scroll_y = maxf(0.0, cur)
	else:
		_suff_scroll_y = maxf(0.0, cur)


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier == M.TIER_TINY)
	var is_wide_short := (_tier == M.TIER_WIDE_SHORT)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 760.0 and vs.y >= 460.0)

	var target_w := 518.0 if _is_compact else (608.0 if is_wide_short else (732.0 if is_large else 636.0))
	var target_h := 336.0 if _is_compact else (340.0 if is_wide_short else (452.0 if is_large else 390.0))
	var pw := roundf(minf(vs.x - 16.0, target_w))
	var ph := roundf(minf(vs.y - 16.0, target_h))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var cover_pad := M.SP_8 if (_is_compact or is_wide_short) else M.SP_12
	var header_h := 36.0 if (_is_compact or is_wide_short) else (44.0 if is_large else 40.0)

	# Cover Header Right Controls: Profile Booklet Button + 8/12px separation + Close Button
	var close_w := 24.0 if (_is_compact or is_wide_short) else (32.0 if is_large else 28.0)
	var close_h := M.H_KEY_SM if not is_large else M.H_KEY_MD
	_close_btn.icon_only = true
	_close_btn.set_key_size(Vector2(close_w, close_h))
	_close_btn.position = Vector2(roundf(px + pw - cover_pad - close_w), roundf(py + (header_h - close_h) * 0.5))

	if _kick_guest_btn != null and _tier_cycle_btn != null:
		var q_gap := M.SP_8 if _is_compact else M.SP_12
		var kick_w := 48.0 if _is_compact else 58.0
		_kick_guest_btn.icon_name = "" if _is_compact else "logout"
		_kick_guest_btn.set_key_size(Vector2(kick_w, close_h))
		_kick_guest_btn.position = Vector2(roundf(_close_btn.position.x - q_gap - kick_w), _close_btn.position.y)
		var cur_t := String(home_visit.tiers.get(get_remote_peer_fp(), "default")) if (home_visit != null and _remote_peer_mode) else "default"
		var tier_zh_l: String = {"default": "默认", "assist": "协助", "full": "完全"}.get(cur_t, "默认")
		_tier_cycle_btn.display_label = tier_zh_l if _is_compact else ("权限·%s" % tier_zh_l)
		var tc_w := 64.0 if _is_compact else 98.0
		_tier_cycle_btn.set_key_size(Vector2(tc_w, close_h))
		_tier_cycle_btn.position = Vector2(roundf(_kick_guest_btn.position.x - M.SP_8 - tc_w), _close_btn.position.y)
	var prof_w := 68.0 if _is_compact else (88.0 if not is_large else 96.0)
	_profile_btn.display_label = "档案" if _is_compact else "个人档案"
	_profile_btn.set_key_size(Vector2(prof_w, close_h))
	_profile_btn.position = Vector2(roundf(_close_btn.position.x - (M.SP_8 if _is_compact else M.SP_12) - prof_w), _close_btn.position.y)
	_profile_btn.visible = not _remote_peer_mode

	# Open Two-Page Cotton-Paper Spread inside Leather Cover
	var spread_x := roundf(px + cover_pad)
	var spread_y := roundf(py + header_h)
	var spread_w := roundf(pw - cover_pad * 2.0)
	var spread_h := roundf(ph - header_h - cover_pad)
	_spread_rect = Rect2(spread_x, spread_y, spread_w, spread_h)

	var spine_w := 12.0 if _is_compact else (16.0 if not is_large else 20.0)
	var left_ratio := 0.37 if _is_compact else 0.38
	var left_w := roundf((spread_w - spine_w) * left_ratio)
	var right_w := roundf(spread_w - spine_w - left_w)
	_left_page_rect = Rect2(spread_x, spread_y, left_w, spread_h)
	_spine_rect = Rect2(spread_x + left_w, spread_y, spine_w, spread_h)
	_right_page_rect = Rect2(_spine_rect.end.x, spread_y, right_w, spread_h)

	# Left Page Layout: Micro Header + Tall Live 3D Voxel Studio Portrait + Woven Homeland Flag Plaque + Clean Arrival Pill
	var l_pad := M.SP_8 if _is_compact else (M.SP_16 if is_large else M.SP_12)
	var lx := roundf(_left_page_rect.position.x + l_pad)
	var lw := roundf(_left_page_rect.size.x - l_pad * 2.0)
	var ly_top := roundf(_left_page_rect.position.y + (M.SP_8 if not is_large else M.SP_12))
	var ly_bot := roundf(_left_page_rect.end.y - (M.SP_8 if not is_large else M.SP_12))

	var l_hdr_h := 16.0 if not is_large else 20.0
	_left_hdr_rect = Rect2(lx, ly_top, lw, l_hdr_h)

	var card_gap := M.SP_4 if (_is_compact or is_wide_short) else M.SP_8
	var arr_h := 24.0 if (_is_compact or is_wide_short) else 28.0
	var flag_h := 44.0 if (_is_compact or is_wide_short) else (52.0 if is_large else 48.0)
	_arrival_pill_rect = Rect2(lx, roundf(ly_bot - arr_h), lw, arr_h)
	_island_tag_rect = Rect2(lx, roundf(_arrival_pill_rect.position.y - card_gap - flag_h), lw, flag_h)

	var port_top := roundf(_left_hdr_rect.end.y + card_gap)
	var port_h := maxf(104.0, roundf(_island_tag_rect.position.y - card_gap - port_top))
	_portrait_rect = Rect2(lx, port_top, lw, port_h)

	# Right Page Layout: Hero Identity (top group) + 8/12px inter-group gap + 2x2 Visa Stamp Grid (8px intra-grid gap)
	var r_pad := M.SP_8 if _is_compact else (M.SP_16 if is_large else M.SP_12)
	var rx := roundf(_right_page_rect.position.x + r_pad)
	var rw := roundf(_right_page_rect.size.x - r_pad * 2.0)
	var ry_top := ly_top
	var ry_bot := ly_bot

	var hero_h := 60.0 if (_is_compact or is_wide_short) else (76.0 if is_large else 64.0)
	_hero_card_rect = Rect2(rx, ry_top, rw, hero_h)
	var h_pad := M.SP_8 if not is_large else M.SP_12
	var plaque_h := 24.0 if (_is_compact or is_wide_short) else (28.0 if is_large else 24.0)
	_title_plaque_rect = Rect2(
		roundf(_hero_card_rect.position.x + h_pad),
		roundf(_hero_card_rect.end.y - plaque_h - (M.SP_4 if not is_large else M.SP_8)),
		roundf(_hero_card_rect.size.x - h_pad * 2.0),
		plaque_h
	)

	var mid_gap := M.SP_8 if (_is_compact or is_wide_short) else M.SP_12
	var mid_top := roundf(_hero_card_rect.end.y + mid_gap)
	var mid_h := maxf(96.0, ry_bot - mid_top)

	var g_gap := M.SP_8
	var cw := floorf((rw - g_gap) * 0.5)
	var ch := floorf((mid_h - g_gap) * 0.5)
	_info_card_rects.clear()
	for i in range(4):
		var col_i := i % 2
		var row_i := i / 2
		var cell_w := cw if col_i == 0 else (rw - cw - g_gap)
		var cell_h := ch if row_i == 0 else (mid_h - ch - g_gap)
		_info_card_rects.append(Rect2(
			roundf(rx + float(col_i) * (cw + g_gap)),
			roundf(mid_top + float(row_i) * (ch + g_gap)),
			roundf(cell_w),
			roundf(cell_h)
		))

	_word_col_rects.clear()
	_word_list_rects.clear()
	var col_hdr_h := 22.0 if not is_large else 24.0
	for ci in range(2):
		var col_w := cw if ci == 0 else (rw - cw - g_gap)
		var col_r := Rect2(roundf(rx + float(ci) * (cw + g_gap)), mid_top, roundf(col_w), roundf(mid_h))
		_word_col_rects.append(col_r)
		_word_list_rects.append(Rect2(
			col_r.position.x + 5.0,
			col_r.position.y + col_hdr_h + 2.0,
			col_r.size.x - 10.0,
			maxf(24.0, col_r.size.y - col_hdr_h - 6.0)
		))

	# Remote Traveler Right Page Layout: Origin Plaque + Nearby Heard Chat Card + Action Keycaps
	var r_gap := 6.0 if (_is_compact or is_wide_short) else 8.0
	var origin_h := 44.0 if (_is_compact or is_wide_short) else (56.0 if is_large else 48.0)
	var act_h := M.H_KEY_SM if not is_large else M.H_KEY_MD
	_remote_origin_card_rect = Rect2(rx, mid_top, rw, origin_h)
	_remote_actions_rect = Rect2(rx, roundf(ry_bot - act_h), rw, act_h)
	var heard_top := roundf(_remote_origin_card_rect.end.y + r_gap)
	var heard_h := maxf(54.0, roundf(_remote_actions_rect.position.y - r_gap - heard_top))
	_remote_heard_card_rect = Rect2(rx, heard_top, rw, heard_h)
	if _say_to_btn != null and _block_btn != null:
		var btn_gap := M.SP_8
		var w_say := floorf((rw - btn_gap) * 0.52)
		var w_blk := rw - btn_gap - w_say
		_say_to_btn.set_key_size(Vector2(w_say, act_h))
		_say_to_btn.position = Vector2(rx, _remote_actions_rect.position.y)
		_block_btn.set_key_size(Vector2(w_blk, act_h))
		_block_btn.position = Vector2(roundf(rx + w_say + btn_gap), _remote_actions_rect.position.y)
		_sync_remote_buttons()

	_rebuild_interactive_hits()
	_layout_dirty = false
	_layout_vp_size = vs


func _clear_info_hover() -> void:
	if not _hover_info_id.is_empty():
		_hover_info_id = ""
		queue_redraw()


static func _pick_fit(candidates: Array[String], max_px: float) -> String:
	for c in candidates:
		if c.is_empty() or M.measure_text_px(c, 12) <= max_px:
			return c
	return candidates[candidates.size() - 1] if not candidates.is_empty() else ""


static func _format_date_variants(arr_raw: String) -> Dictionary:
	var clean := arr_raw.strip_edges()
	var parts := clean.replace(".", "-").replace("/", "-").split("-", false)
	if parts.size() >= 3:
		var y_full := parts[0]
		var y_short := y_full.right(2) if y_full.length() >= 2 else y_full
		var mm := parts[1]
		var dd := parts[2]
		return {
			"dot_full": "%s.%s.%s" % [y_full, mm, dd],
			"dot_short": "%s.%s.%s" % [y_short, mm, dd],
			"md": "%s/%s" % [mm, dd],
		}
	var fallback := clean.replace("-", ".")
	return {"dot_full": fallback, "dot_short": fallback, "md": fallback}


func _update_info_hover(event: InputEvent) -> void:
	var next_id := ""
	var is_touch_emu := (event.device == InputEvent.DEVICE_ID_EMULATION)
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if not (is_touch_emu and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0):
			for k in _info_hint_rects.keys():
				var r: Rect2 = _info_hint_rects[k] as Rect2
				if r.has_area() and r.has_point(mm.position):
					next_id = String(k)
					break
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if not is_touch_emu:
				for k in _info_hint_rects.keys():
					var r: Rect2 = _info_hint_rects[k] as Rect2
					if r.has_area() and r.has_point(mb.position):
						next_id = String(k)
						break
		else:
			return
	else:
		return
	if next_id != _hover_info_id:
		_hover_info_id = next_id
		queue_redraw()


func _rebuild_interactive_hits() -> void:
	_hit_rects.clear()
	_chip_hits.clear()
	_info_hint_rects.clear()
	if not _remote_peer_mode:
		_hit_rects["title_plaque"] = _title_plaque_rect
	_hit_rects["portrait_pose"] = _portrait_rect
	if _island_tag_rect.has_area():
		_info_hint_rects["island_tag"] = _island_tag_rect
	if _arrival_pill_rect.has_area():
		_info_hint_rects["arrival_pill"] = _arrival_pill_rect
	if not _remote_peer_mode and not _word_tray_open:
		for i in range(_info_card_rects.size()):
			if _info_card_rects[i].has_area():
				_info_hint_rects["visa_%d" % i] = _info_card_rects[i]
	if not _remote_peer_mode and _word_tray_open and nook_miles != null and _word_list_rects.size() >= 2:
		var m := _word_chip_metrics()
		var step := m.x + m.y
		for side in range(2):
			var words: Array[String] = nook_miles.unlocked_prefixes if side == 0 else nook_miles.unlocked_suffixes
			var lr := _word_list_rects[side]
			var total_h := maxf(0.0, float(words.size()) * step - m.y)
			var max_sc := maxf(0.0, total_h - lr.size.y)
			if side == 0:
				_pref_max_scroll = max_sc
				_pref_scroll_y = clampf(_pref_scroll_y, 0.0, _pref_max_scroll)
			else:
				_suff_max_scroll = max_sc
				_suff_scroll_y = clampf(_suff_scroll_y, 0.0, _suff_max_scroll)
			var sc := _pref_scroll_y if side == 0 else _suff_scroll_y
			var sb := _pref_scrollbar if side == 0 else _suff_scrollbar
			if max_sc > 0.5:
				var track_r := Rect2(roundf(lr.end.x - 3.0), lr.position.y + 1.0, 3.0, maxf(4.0, lr.size.y - 2.0))
				sb.configure(track_r, total_h, lr.size.y, sc, max_sc, 14.0, 6.0)
			else:
				sb.clear_geometry()
			var chip_w := lr.size.x - (8.0 if max_sc > 0.5 else 0.0)
			for idx in range(words.size()):
				var cy := roundf(lr.position.y + float(idx) * step - sc)
				var cr := Rect2(lr.position.x, cy, chip_w, m.x)
				var vis_r := cr.intersection(lr)
				if vis_r.size.x >= 8.0 and vis_r.size.y >= 14.0:
					var hid := "%s_%d" % ["pref" if side == 0 else "suff", idx]
					_hit_rects[hid] = vis_r
					_chip_hits.append({
						"id": hid,
						"is_prefix": (side == 0),
						"idx": idx,
						"word": words[idx],
						"draw_rect": cr,
						"clip_rect": lr,
					})
	else:
		_pref_scrollbar.clear_geometry()
		_suff_scrollbar.clear_geometry()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var vp := get_viewport()
		if vp != null:
			var fo := vp.gui_get_focus_owner()
			if fo is LineEdit or fo is TextEdit:
				return
		if (event as InputEventKey).keycode == KEY_TAB:
			if not _remote_peer_mode:
				_toggle_word_tray()
			if vp != null:
				vp.set_input_as_handled()


func _handle_word_scrollbars_event(event: InputEvent) -> bool:
	if _remote_peer_mode or not _word_tray_open:
		return false
	var any_consumed := false
	var any_changed := false
	var any_redraw := false
	if not _suff_scrollbar.is_dragging:
		var pres := _pref_scrollbar.handle_event(event, Vector2.ZERO, _pref_scroll_y, _pref_max_scroll)
		if bool(pres.get("changed", false)):
			_pref_scroll_y = clampf(float(pres["scroll"]), 0.0, _pref_max_scroll)
			any_changed = true
		if bool(pres.get("redraw", false)):
			any_redraw = true
		if bool(pres.get("consumed", false)):
			any_consumed = true
	if not any_consumed and not _pref_scrollbar.is_dragging:
		var sres := _suff_scrollbar.handle_event(event, Vector2.ZERO, _suff_scroll_y, _suff_max_scroll)
		if bool(sres.get("changed", false)):
			_suff_scroll_y = clampf(float(sres["scroll"]), 0.0, _suff_max_scroll)
			any_changed = true
		if bool(sres.get("redraw", false)):
			any_redraw = true
		if bool(sres.get("consumed", false)):
			any_consumed = true
	if any_changed:
		_rebuild_interactive_hits()
	if any_changed or any_redraw:
		queue_redraw()
	if any_consumed:
		IsleScrollbarDragScript.apply_cursor(self, [_pref_scrollbar, _suff_scrollbar])
	return any_consumed


func _input(event: InputEvent) -> void:
	if not is_open or (not _pref_scrollbar.is_dragging and not _suff_scrollbar.is_dragging):
		return
	if event is InputEventMouseMotion or event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventScreenDrag:
		var local_ev := make_input_local(event)
		if _handle_word_scrollbars_event(local_ev):
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return

	if _handle_word_scrollbars_event(event):
		accept_event()
		return

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_portrait:
			if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
				_dragging_portrait = false
				_drag_moved = false
			else:
				if not _drag_moved and absf(mm.position.x - _drag_start_x) >= 3.0:
					_drag_moved = true
				if _drag_moved:
					var dx := mm.position.x - _drag_last_x
					_yaw_deg = wrapf(_yaw_deg + dx * 1.15, -180.0, 180.0)
					_drag_last_x = mm.position.x
					_sync_voxel_studio_actor(false)
					queue_redraw()
					accept_event()
					return

	if _kstate != null:
		_kstate.update(self, event, _hit_rects)
	_update_info_hover(event)
	IsleScrollbarDragScript.apply_cursor(self, [_pref_scrollbar, _suff_scrollbar])

	if event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		if _word_tray_open and _word_col_rects.size() >= 2 and absf(pg.delta.y) > 0.0005 and absf(pg.delta.y) >= absf(pg.delta.x) * 0.35:
			var delta_px := pg.delta.y * 28.0
			if _word_col_rects[0].has_point(pg.position):
				var next_p := clampf(_pref_scroll_y + delta_px, 0.0, _pref_max_scroll)
				if not is_equal_approx(next_p, _pref_scroll_y):
					_pref_scroll_y = next_p
					_rebuild_interactive_hits()
					queue_redraw()
			elif _word_col_rects[1].has_point(pg.position):
				var next_s := clampf(_suff_scroll_y + delta_px, 0.0, _suff_max_scroll)
				if not is_equal_approx(next_s, _suff_scroll_y):
					_suff_scroll_y = next_s
					_rebuild_interactive_hits()
					queue_redraw()
		accept_event()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			if _dragging_portrait:
				var was_drag := _drag_moved
				_dragging_portrait = false
				_drag_moved = false
				if not was_drag and _portrait_rect.has_point(mb.position):
					_step_portrait_yaw()
				accept_event()
				return

		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				if _word_tray_open and _word_col_rects.size() >= 2:
					var dir := -1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
					var step_px := 28.0
					if _word_col_rects[0].has_point(mb.position):
						_pref_scroll_y = clampf(_pref_scroll_y + dir * step_px, 0.0, _pref_max_scroll)
						_rebuild_interactive_hits()
						queue_redraw()
						accept_event()
						return
					elif _word_col_rects[1].has_point(mb.position):
						_suff_scroll_y = clampf(_suff_scroll_y + dir * step_px, 0.0, _suff_max_scroll)
						_rebuild_interactive_hits()
						queue_redraw()
						accept_event()
						return
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				close_modal()
				accept_event()
				return
			elif mb.button_index == MOUSE_BUTTON_LEFT:
				if not _panel_rect.has_point(mb.position):
					close_modal()
					accept_event()
					return
				if not _remote_peer_mode and _title_plaque_rect.has_point(mb.position):
					_toggle_word_tray()
					accept_event()
					return
				if _portrait_rect.has_point(mb.position):
					_dragging_portrait = true
					_drag_moved = false
					_drag_start_x = mb.position.x
					_drag_last_x = mb.position.x
					accept_event()
					return
				if not _remote_peer_mode and _word_tray_open:
					for ch in _chip_hits:
						var hid := String(ch["id"])
						var vr: Rect2 = _hit_rects.get(hid, Rect2()) as Rect2
						if vr.has_point(mb.position):
							if bool(ch["is_prefix"]):
								_select_prefix_direct(String(ch["word"]), int(ch["idx"]))
							else:
								_select_suffix_direct(String(ch["word"]), int(ch["idx"]))
							accept_event()
							return


# =============================================================================
# Live World Context Helpers (Biome, Flag, Season, Stamps)
# =============================================================================
func _is_lake_biome() -> bool:
	if _remote_peer_mode:
		return String(_remote_peer_info.get("home_biome", "island")) == "lake"
	if biome_override == "lake":
		return true
	if biome_override == "island":
		return false
	if tile_map != null and tile_map.has_method("is_lake"):
		return bool(tile_map.call("is_lake"))
	if nook_miles != null and nook_miles.runtime_context.has("is_lake"):
		return bool(nook_miles.runtime_context.get("is_lake", false))
	return false


func _get_season_info() -> Dictionary:
	var sid := "spring"
	if clock != null and clock.has_method("get_season_id"):
		sid = String(clock.call("get_season_id"))
	match sid:
		"summer":
			return {"id": "summer", "name": "夏季", "short": "夏", "icon": "sun"}
		"autumn":
			return {"id": "autumn", "name": "秋季", "short": "秋", "icon": "maple"}
		"winter":
			return {"id": "winter", "name": "冬季", "short": "冬", "icon": "snowflake"}
		_:
			return {"id": "spring", "name": "春季", "short": "春", "icon": "sakura"}


func _get_days_settled() -> int:
	if clock != null and clock.get("days_elapsed") != null:
		return maxi(1, int(clock.days_elapsed))
	return 1


func _get_flag_texture() -> Texture2D:
	if town_hall != null and town_hall.has_method("build_flag_image"):
		var fp: PackedInt32Array = town_hall.flag_pixels
		if _flag_cache_tex == null or fp != _flag_cache_pixels:
			_flag_cache_pixels = fp.duplicate()
			var img: Image = town_hall.call("build_flag_image") as Image
			if img != null and not img.is_empty():
				_flag_cache_tex = ImageTexture.create_from_image(img)
		if _flag_cache_tex != null:
			return _flag_cache_tex
	if _default_flag_tex == null:
		var tmp_th := IsleTownHallScript.new()
		var d_img := tmp_th.build_flag_image()
		if d_img != null:
			_default_flag_tex = ImageTexture.create_from_image(d_img)
	return _default_flag_tex


func _get_life_mark_visa_summary() -> Dictionary:
	if not _life_visa_dirty and not _cached_life_visa.is_empty():
		return _cached_life_visa
	_life_visa_dirty = false
	if nook_miles == null:
		_cached_life_visa = {"title": "安家首印", "sub": "生活手帐已开启", "icon": "nook_stamp", "stamped": true, "claimed_count": 0, "words_count": 2}
		return _cached_life_visa
	var total_claimed := 0
	var featured_name := ""
	var featured_icon := "nook_stamp"
	for md in nook_miles.get_sorted_visible_milestones():
		var mid := String(md.get("id", ""))
		var tiers: Array = md.get("tiers", []) as Array
		for ti in range(tiers.size()):
			if nook_miles.is_tier_claimed(mid, ti):
				total_claimed += 1
				if featured_name.is_empty():
					featured_name = String(md.get("name", ""))
					featured_icon = String(md.get("icon", "nook_stamp"))
	var words_n := nook_miles.unlocked_prefixes.size() + nook_miles.unlocked_suffixes.size()
	if total_claimed > 0:
		_cached_life_visa = {
			"title": featured_name if not featured_name.is_empty() else "生活足迹",
			"sub": "已集%d印·%d词" % [total_claimed, words_n],
			"icon": featured_icon,
			"stamped": true,
			"claimed_count": total_claimed,
			"words_count": words_n,
		}
		return _cached_life_visa
	var eff_words := maxi(2, words_n)
	_cached_life_visa = {
		"title": "初抵家园",
		"sub": "已备 %d 枚称号词" % eff_words,
		"icon": "wax_seal",
		"stamped": false,
		"claimed_count": 0,
		"words_count": eff_words,
	}
	return _cached_life_visa


func _draw_pixel_stamp_disc(center: Vector2, radius_px: int, fill_col: Color, ring_col: Color, inner_accent: bool = true) -> void:
	## Binary integer pixel-art circular stamp disc + crisp 1px outer ring (zero vector AA blur).
	var cx := int(roundf(center.x))
	var cy := int(roundf(center.y))
	var r := maxi(5, radius_px)
	var r2 := float(r * r) + 0.25
	var ri := maxi(2, r - 1)
	var ri2 := float(ri * ri) + 0.25
	for dy in range(-r, r + 1):
		var dy2 := float(dy * dy)
		var ox := int(floorf(sqrt(maxf(0.0, r2 - dy2))))
		if fill_col.a > 0.005:
			draw_rect(Rect2(float(cx - ox), float(cy + dy), float(ox * 2 + 1), 1.0), fill_col, true)
		if dy2 >= ri2:
			draw_rect(Rect2(float(cx - ox), float(cy + dy), float(ox * 2 + 1), 1.0), ring_col, true)
		else:
			var ix := int(floorf(sqrt(maxf(0.0, ri2 - dy2))))
			var bw := maxi(1, ox - ix)
			draw_rect(Rect2(float(cx - ox), float(cy + dy), float(bw), 1.0), ring_col, true)
			draw_rect(Rect2(float(cx + ox - bw + 1), float(cy + dy), float(bw), 1.0), ring_col, true)
	if inner_accent and r >= 13:
		var ar := r - 3
		var acc_c := Color(ring_col.r, ring_col.g, ring_col.b, 0.36)
		draw_rect(Rect2(float(cx - 5), float(cy - ar), 11.0, 1.0), acc_c, true)
		draw_rect(Rect2(float(cx - 5), float(cy + ar), 11.0, 1.0), acc_c, true)


# =============================================================================
# Physical Passport Booklet Rendering
# =============================================================================
func _draw() -> void:
	if not is_open:
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 760.0 and size.y >= 460.0)
	var ct := get_cover_theme()
	_hover_hint_entries.clear()

	# 1. Backdrop & Biome-Tailored Leather Passport Cover (Lake Forest Green vs Island Harbor Navy)
	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	_draw_leather_passport_cover(f, is_large, ct)

	# 2. Stacked Cotton-Paper Two-Page Spread + Biome-Stitched Center Spine
	_draw_open_paper_spread(is_large, ct)

	# 3. Left Page: Identity Header + Live 3D Voxel Studio Portrait + Woven Homeland Flag + Arrival Date
	_draw_left_identity_page(f, is_large, ct)

	# 4. Right Page: Hero Resident Name & Interactive Gold-Foil Title Plaque + Visa Stamps OR Direct Word Selector
	_draw_right_title_and_visas(f, is_large, ct)

	# 5. Topmost Shared Hover-Hint Box for Stamp Cards & Shortened/Truncated Pills
	_draw_active_hover_hint()


func _draw_active_hover_hint() -> void:
	if _dragging_portrait:
		return
	if not _hover_info_id.is_empty() and _hover_hint_entries.has(_hover_info_id):
		var entry: Dictionary = _hover_hint_entries[_hover_info_id] as Dictionary
		var lbl := String(entry.get("text", ""))
		var anchor: Rect2 = entry.get("rect", Rect2()) as Rect2
		if not lbl.is_empty() and anchor.has_area():
			M.draw_key_hint(self, anchor, lbl)
			return
	if _kstate != null and not _kstate.hover_id.is_empty() and _hover_hint_entries.has(_kstate.hover_id):
		var entry2: Dictionary = _hover_hint_entries[_kstate.hover_id] as Dictionary
		var lbl2 := String(entry2.get("text", ""))
		var anchor2: Rect2 = entry2.get("rect", Rect2()) as Rect2
		if not lbl2.is_empty() and anchor2.has_area():
			M.draw_key_hint(self, anchor2, lbl2)


func _draw_leather_passport_cover(f: Font, is_large: bool, ct: Dictionary) -> void:
	var x := roundf(_panel_rect.position.x)
	var y := roundf(_panel_rect.position.y)
	var w := roundf(_panel_rect.size.x)
	var h := roundf(_panel_rect.size.y)
	var rad := 14
	var is_lake := (String(ct["id"]) == "lake")

	var col_dark: Color = ct["cover_dark"] as Color
	var col_lip: Color = ct["cover_lip"] as Color
	var col_face: Color = ct["cover_face"] as Color
	var col_hi: Color = ct["cover_hi"] as Color
	var foil_gold: Color = ct["foil_gold"] as Color
	var foil_cream: Color = ct["foil_cream"] as Color
	var foil_dim: Color = ct["foil_dim"] as Color

	M._draw_round_box(self, Rect2(x + 2.0, y + 5.0, w, h), Color(0.18, 0.17, 0.15, 0.18), Color(0, 0, 0, 0), 0, rad)
	M._draw_round_box(self, Rect2(x + 1.0, y + 3.0, w, h), Color(0.18, 0.17, 0.15, 0.28), Color(0, 0, 0, 0), 0, rad)

	M._draw_round_box(self, Rect2(x, y + 2.0, w, h), col_lip, col_dark, 1, rad)
	M._draw_round_box(self, Rect2(x, y, w, h), col_face, col_dark, 1, rad)

	var sp := M.get_speck_texture()
	if sp != null:
		draw_texture_rect(sp, Rect2(x + 6.0, y + 6.0, w - 12.0, h - 12.0), true, Color(1.0, 0.98, 0.92, 0.36))
	draw_rect(Rect2(x + 6.0, y + 1.0, w - 12.0, 1.0), col_hi, true)

	# Foil saddle stitching along all 4 outer leather edges
	var stitch_c := Color(foil_gold.r, foil_gold.g, foil_gold.b, 0.45)
	var sx := x + 14.0
	while sx < x + w - 18.0:
		draw_rect(Rect2(sx, y + 4.0, 4.0, 1.0), stitch_c, true)
		draw_rect(Rect2(sx, y + h - 4.0, 4.0, 1.0), stitch_c, true)
		sx += 8.0
	var sy_st := y + 16.0
	while sy_st < y + h - 18.0:
		draw_rect(Rect2(x + 4.0, sy_st, 1.0, 4.0), stitch_c, true)
		draw_rect(Rect2(x + w - 5.0, sy_st, 1.0, 4.0), stitch_c, true)
		sy_st += 8.0

	# 4 Stamped Metal Corner Protectors (Antique Brass on Lake, Champagne Gold on Island)
	var arm := 10.0 if not is_large else 13.0
	var corners := [
		Vector2(x + 2.0, y + 2.0),
		Vector2(x + w - 2.0 - arm, y + 2.0),
		Vector2(x + 2.0, y + h - 2.0 - arm),
		Vector2(x + w - 2.0 - arm, y + h - 2.0 - arm),
	]
	for idx in range(corners.size()):
		var cp: Vector2 = corners[idx]
		var is_left := (idx % 2 == 0)
		var is_top := (idx < 2)
		var hx := cp.x
		var hy := cp.y if is_top else (cp.y + arm - 2.0)
		var vx := cp.x if is_left else (cp.x + arm - 2.0)
		var vy := cp.y
		draw_rect(Rect2(hx, hy, arm, 2.0), foil_gold, true)
		draw_rect(Rect2(vx, vy, 2.0, arm), foil_gold, true)
		draw_rect(Rect2(vx, hy, 2.0, 2.0), foil_cream, true)

	# Biome-Tailored Foil Cover Header: Crest Medallion + "住民护照" + Edition Pill + Embossed Foil Filigree
	var header_h := _spread_rect.position.y - y - 1.0
	var pad := _spread_rect.position.x - x
	var hx0 := roundf(x + pad)
	var crest_sz := 20.0 if not is_large else 24.0
	var crest_r := Rect2(hx0, roundf(y + (header_h - crest_sz) * 0.5), crest_sz, crest_sz)
	M._draw_round_box(self, crest_r, ct["crest_bg"] as Color, foil_gold, 1, 5)
	var crest_ic := M.get_duotone_icon(String(ct["crest_icon"]), 12, false, foil_gold, ct["crest_accent"] as Color)
	if crest_ic != null:
		draw_texture(crest_ic, Vector2(roundf(crest_r.position.x + (crest_sz - 12.0) * 0.5), roundf(crest_r.position.y + (crest_sz - 12.0) * 0.5)))

	var tx := roundf(crest_r.end.x + 8.0)
	var title_s := "旅人名片" if _remote_peer_mode else "住民护照"
	var ty := M.text_baseline_y(y + 1.0, header_h, 12)
	draw_string(f, Vector2(tx, ty + 1.0), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col_dark)
	M.draw_text(self, f, Vector2(tx, ty), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, foil_cream)
	tx += M.measure_text_px(title_s, 12) + 10.0

	var biome_word := "湖区" if is_lake else "海岛"
	var days_n := _get_days_settled()
	var sub_s := ("%s旅人" if _is_compact else "%s旅人·公开名片") % biome_word if _remote_peer_mode else ("%s卷·定居第 %d 天" % [biome_word, days_n])
	var right_lim := (_close_btn.position.x - 10.0) if _remote_peer_mode else (_profile_btn.position.x - 10.0)
	if _tier_cycle_btn != null and _tier_cycle_btn.visible:
		right_lim = _tier_cycle_btn.position.x - 8.0
	var filigree_start_x := tx
	if right_lim - tx >= 72.0:
		var pill_txt := M.fit_text_px(sub_s, right_lim - tx - 16.0, 12)
		var pw_sub := M.measure_text_px(pill_txt, 12) + 16.0
		var ph_sub := 18.0 if not is_large else 20.0
		var sub_r := Rect2(tx, roundf(y + (header_h - ph_sub) * 0.5), pw_sub, ph_sub)
		M._draw_round_box(self, sub_r, ct["pill_bg"] as Color, ct["pill_bd"] as Color, 1, 5)
		M.draw_text(self, f, Vector2(sub_r.position.x + 8.0, M.text_baseline_y(sub_r.position.y, ph_sub, 12)), pill_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, foil_dim)
		filigree_start_x = sub_r.end.x + 12.0

	var fil_avail := right_lim - filigree_start_x
	if fil_avail >= 44.0:
		_draw_biome_header_filigree(is_lake, Rect2(filigree_start_x, y + 6.0, fil_avail, header_h - 12.0), foil_gold, foil_cream)


func _draw_biome_header_filigree(is_lake: bool, r: Rect2, foil_gold: Color, foil_cream: Color) -> void:
	var cx := roundf(r.position.x + r.size.x * 0.5)
	var cy := roundf(r.position.y + r.size.y * 0.5)
	var c_main := Color(foil_gold.r, foil_gold.g, foil_gold.b, 0.68)
	var c_soft := Color(foil_gold.r, foil_gold.g, foil_gold.b, 0.34)
	var c_star := Color(foil_cream.r, foil_cream.g, foil_cream.b, 0.85)
	var wing := clampf((r.size.x - 42.0) * 0.5, 8.0, 42.0)
	draw_rect(Rect2(cx - 18.0 - wing, cy, wing, 1.0), c_soft, true)
	draw_rect(Rect2(cx + 18.0, cy, wing, 1.0), c_soft, true)
	draw_rect(Rect2(cx - 18.0, cy, 2.0, 1.0), c_main, true)
	draw_rect(Rect2(cx + 16.0, cy, 2.0, 1.0), c_main, true)

	if is_lake:
		# Twin stepped mountain peaks + lake reflection + summit star
		draw_rect(Rect2(cx - 11.0, cy + 1.0, 22.0, 1.0), c_main, true)
		draw_rect(Rect2(cx - 7.0, cy + 3.0, 14.0, 1.0), c_soft, true)
		draw_rect(Rect2(cx - 9.0, cy - 1.0, 8.0, 2.0), c_soft, true)
		draw_rect(Rect2(cx - 7.0, cy - 3.0, 4.0, 2.0), c_main, true)
		draw_rect(Rect2(cx - 1.0, cy - 2.0, 10.0, 3.0), c_soft, true)
		draw_rect(Rect2(cx + 1.0, cy - 4.0, 6.0, 2.0), c_main, true)
		draw_rect(Rect2(cx + 3.0, cy - 6.0, 2.0, 2.0), c_star, true)
	else:
		# Twin nautical wave crests + central compass diamond
		for off_x: float in [-11.0, -5.0, 3.0, 9.0]:
			draw_rect(Rect2(cx + off_x, cy - 2.0, 3.0, 1.0), c_main, true)
			draw_rect(Rect2(cx + off_x + 1.0, cy + 2.0, 3.0, 1.0), c_soft, true)
		draw_rect(Rect2(cx - 1.0, cy - 4.0, 2.0, 9.0), c_main, true)
		draw_rect(Rect2(cx - 3.0, cy, 6.0, 1.0), c_main, true)
		draw_rect(Rect2(cx - 1.0, cy - 1.0, 2.0, 3.0), c_star, true)


func _draw_open_paper_spread(is_large: bool, ct: Dictionary) -> void:
	var is_lake := (String(ct["id"]) == "lake")
	var outer := _spread_rect
	M._draw_round_box(self, Rect2(outer.position.x - 2.0, outer.position.y + 2.0, outer.size.x + 4.0, outer.size.y + 2.0), ct["page_stack"] as Color, ct["cover_dark"] as Color, 1, 8)
	M._draw_round_box(self, Rect2(outer.position.x - 1.0, outer.position.y + 1.0, outer.size.x + 2.0, outer.size.y + 1.0), COL_PAGE_EDGE, Color("#ACA089"), 1, 8)

	M._draw_round_box(self, outer, COL_PAGE_LEFT, COL_PAGE_BORDER, 1, 8)
	var rp_fill := Rect2(_right_page_rect.position.x, _right_page_rect.position.y + 1.0, _right_page_rect.size.x - 1.0, _right_page_rect.size.y - 2.0)
	M._draw_round_box(self, rp_fill, COL_PAGE_RIGHT, Color(0, 0, 0, 0), 0, 7)

	var wave_c: Color = ct["watermark"] as Color
	var step_y := 26.0 if not is_large else 32.0
	for page_r: Rect2 in [_left_page_rect, _right_page_rect]:
		var wy := page_r.position.y + 24.0
		var row_k := 0
		while wy < page_r.end.y - 16.0:
			var wx := page_r.position.x + 10.0
			var wx_end := page_r.end.x - 10.0
			while wx < wx_end:
				var dy := 0.0
				if is_lake:
					var bucket := int(floorf((wx + float(row_k) * 14.0) / 16.0)) % 4
					dy = -2.0 if bucket == 1 else (2.0 if bucket == 3 else 0.0)
				else:
					var phase := (wx * 0.11) + float(row_k) * 1.2
					dy = roundf(sin(phase) * 2.0)
				var seg := minf(4.0, wx_end - wx)
				draw_rect(Rect2(wx, wy + dy, seg, 1.0), wave_c, true)
				wx += 6.0
			wy += step_y
			row_k += 1

	var sx := _spine_rect.position.x
	var sy := _spine_rect.position.y + 1.0
	var sw := _spine_rect.size.x
	var sh := _spine_rect.size.y - 2.0
	var mid_x := roundf(sx + sw * 0.5)
	draw_rect(Rect2(sx, sy, sw, sh), Color("#EDE5D2"), true)
	draw_rect(Rect2(sx + 2.0, sy, sw - 4.0, sh), Color("#E3D9C3"), true)
	draw_rect(Rect2(mid_x - 2.0, sy, 4.0, sh), Color("#D6CBB2"), true)
	draw_rect(Rect2(mid_x - 1.0, sy, 2.0, sh), Color("#B8AC93"), true)

	var thread_acc: Color = ct["spine_thread"] as Color
	var stitch_cnt := 6 if sh < 320.0 else 7
	var s_step := sh / float(stitch_cnt + 1)
	for i in range(stitch_cnt):
		var ty := roundf(sy + float(i + 1) * s_step - 5.0)
		draw_rect(Rect2(mid_x - 1.0, ty - 1.0, 2.0, 2.0), Color("#8B7E68"), true)
		draw_rect(Rect2(mid_x - 1.0, ty + 9.0, 2.0, 2.0), Color("#8B7E68"), true)
		draw_rect(Rect2(mid_x - 1.0, ty + 1.0, 2.0, 8.0), Color("#FFFDF6"), true)
		draw_rect(Rect2(mid_x, ty + 1.0, 1.0, 8.0), thread_acc, true)


func _draw_left_identity_page(f: Font, is_large: bool, ct: Dictionary) -> void:
	# 1. Left Top Micro-Header: Page Title + Birthday Pill (or Remote Traveler Tag)
	var left_hdr_title := "旅人留影" if _remote_peer_mode else "身份登记"
	M.draw_text(
		self,
		f,
		Vector2(_left_hdr_rect.position.x + 1.0, M.text_baseline_y(_left_hdr_rect.position.y, _left_hdr_rect.size.y, 12)),
		left_hdr_title,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		M.COL_PRINT
	)
	if _remote_peer_mode:
		var r_blk := bool(_remote_peer_info.get("blocked", false))
		var r_tag := "已屏蔽" if r_blk else ("家园相聚" if home_visit != null and home_visit.mode != "" else "海港偶遇")
		var r_col := Color("#A84E3A") if r_blk else (ct["biome_ink"] as Color)
		var r_tw := M.measure_text_px(r_tag, 12)
		var rx_tag := roundf(_left_hdr_rect.end.x - r_tw)
		M.draw_text(
			self,
			f,
			Vector2(rx_tag, M.text_baseline_y(_left_hdr_rect.position.y, _left_hdr_rect.size.y, 12)),
			r_tag,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			12,
			r_col
		)
	else:
		var b_m := onboarding.birth_month if onboarding != null else 5
		var b_d := onboarding.birth_day if onboarding != null else 1
		var bday_s := "%d月%d日生" % [b_m, b_d]
		var b_ic := M.get_duotone_icon("gift", 12, false)
		var bw_txt := M.measure_text_px(bday_s, 12)
		var bx := roundf(_left_hdr_rect.end.x - bw_txt)
		if b_ic != null and bx - 16.0 >= _left_hdr_rect.position.x + 56.0:
			draw_texture(b_ic, Vector2(bx - 15.0, roundf(_left_hdr_rect.position.y + (_left_hdr_rect.size.y - 12.0) * 0.5)))
		M.draw_text(
			self,
			f,
			Vector2(bx, M.text_baseline_y(_left_hdr_rect.position.y, _left_hdr_rect.size.y, 12)),
			bday_s,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			12,
			Color("#A84E3A")
		)

	# 2. Mounted Archival Live 3D Voxel Studio Portrait Frame
	var pose_hov := (_kstate != null and _kstate.is_hovered("portrait_pose")) or _dragging_portrait
	var mat_bd := Color("#B8964E") if pose_hov else Color("#C8BEA7")
	M.draw_cozy_card(self, _portrait_rect, Color("#FFFDF9"), mat_bd, Color("#E3DAC6"), 4.0)

	var inner_photo := _inner_photo_rect()
	M._draw_round_box(self, inner_photo, ct["studio_bg"] as Color, Color("#C0B8A8"), 1, 5)

	if _voxel_vp != null:
		var vp_tex := _voxel_vp.get_texture()
		if vp_tex != null:
			draw_texture_rect(vp_tex, inner_photo.grow(-1.0), false)
	elif _headless_3d_tex != null:
		M.draw_pixel_thumb(self, _headless_3d_tex, inner_photo.grow(-4.0))

	# Crisp 1px inner photo border after SubViewport blit so rounded corners stay clean
	M._draw_round_box(self, inner_photo, Color(0, 0, 0, 0), Color("#BEB5A2"), 1, 5)

	# 4 Symmetrical Stepped Kraft-Gold Diagonal Photo-Mounting Corner Pockets
	var tab_len := 9 if not is_large else 11
	var tab_col := Color("#C9A255")
	var tab_hi := Color("#F7E6B5")
	var ix0 := int(roundf(inner_photo.position.x))
	var iy0 := int(roundf(inner_photo.position.y))
	var ix1 := int(roundf(inner_photo.end.x)) - 1
	var iy1 := int(roundf(inner_photo.end.y)) - 1
	for d in range(tab_len):
		var span := tab_len - d
		draw_rect(Rect2(float(ix0), float(iy0 + d), float(span), 1.0), tab_col, true)
		draw_rect(Rect2(float(ix1 - span + 1), float(iy0 + d), float(span), 1.0), tab_col, true)
		draw_rect(Rect2(float(ix0), float(iy1 - d), float(span), 1.0), tab_col, true)
		draw_rect(Rect2(float(ix1 - span + 1), float(iy1 - d), float(span), 1.0), tab_col, true)
	draw_rect(Rect2(float(ix0 + 1), float(iy0 + 1), float(tab_len - 3), 1.0), tab_hi, true)
	draw_rect(Rect2(float(ix1 - tab_len + 3), float(iy0 + 1), float(tab_len - 3), 1.0), tab_hi, true)

	# 3D Angle Micro-Tag inset cleanly clear of the Top-Left Gold Corner Tab
	var p_lbl := _get_yaw_badge_label()
	var p_w := M.measure_text_px(p_lbl, 12) + 10.0
	var p_r := Rect2(roundf(inner_photo.position.x + float(tab_len) + 3.0), roundf(inner_photo.position.y + 4.0), p_w, 16.0)
	M._draw_round_box(self, p_r, Color("#FFFDF7") if pose_hov else Color(1.0, 0.99, 0.96, 0.90), Color("#B8964E") if pose_hov else Color("#C8BEA7"), 1, 4)
	M.draw_text(self, f, Vector2(p_r.position.x, M.text_baseline_y(p_r.position.y, 16.0, 12)), p_lbl, HORIZONTAL_ALIGNMENT_CENTER, p_w, 12, M.COL_INK_DEEP)

	# 3. Woven 16x16 Island Flag & Homeland Plaque (_island_tag_rect)
	var flag_sz := 32.0 if _island_tag_rect.size.y >= 40.0 else 16.0
	var flag_box := Rect2(
		roundf(_island_tag_rect.position.x + 7.0),
		roundf(_island_tag_rect.position.y + (_island_tag_rect.size.y - (flag_sz + 4.0)) * 0.5),
		flag_sz + 4.0,
		flag_sz + 4.0
	)
	var is_lake := (String(ct["id"]) == "lake")
	var biome_s := "湖区" if is_lake else "海岛"
	var ftx_pre := roundf(flag_box.end.x + 8.0)
	var ftw_pre := maxf(24.0, _island_tag_rect.end.x - ftx_pre - 6.0)
	var island_has_hint := false
	if _remote_peer_mode:
		var r_home_pre := String(_remote_peer_info.get("home_name", "远方家园"))
		island_has_hint = (M.measure_text_px(r_home_pre, 12) > ftw_pre)
	else:
		var i_name_pre := onboarding.island_name if onboarding != null else "MaiValley"
		var hemi_pre := "南半球" if (onboarding != null and onboarding.hemisphere == "south") else "北半球"
		island_has_hint = (M.measure_text_px(i_name_pre, 12) > ftw_pre) or (M.measure_text_px("%s·%s" % [biome_s, hemi_pre], 12) > ftw_pre)
	var island_hov := (_hover_info_id == "island_tag" and island_has_hint)
	var island_bd := Color("#B8964E") if island_hov else Color("#CFC4AC")
	M.draw_cozy_card(self, _island_tag_rect, Color("#F7F2E3"), island_bd, Color("#E3DAC6"), 3.0)
	M._draw_round_box(self, flag_box, Color("#FFFDF7"), Color("#B99B58"), 1, 4)
	if _remote_peer_mode:
		var rc_center := flag_box.position + flag_box.size * 0.5
		_draw_pixel_stamp_disc(rc_center, int(floorf(flag_sz * 0.44)), ct["studio_bg"] as Color, ct["biome_ink"] as Color, false)
		var rc_ic := M.get_duotone_icon(String(ct["crest_icon"]), 12 if flag_sz < 24.0 else 24, false)
		if rc_ic != null:
			var rsz := rc_ic.get_size()
			draw_texture(rc_ic, Vector2(roundf(rc_center.x - rsz.x * 0.5), roundf(rc_center.y - rsz.y * 0.5)))
		var r_home := String(_remote_peer_info.get("home_name", "远方家园"))
		var ftx_r := roundf(flag_box.end.x + 8.0)
		var ftw_r := maxf(24.0, _island_tag_rect.end.x - ftx_r - 6.0)
		var rr1_y := _island_tag_rect.position.y + (4.0 if _island_tag_rect.size.y < 48.0 else 6.0)
		var rr2_y := _island_tag_rect.end.y - (19.0 if _island_tag_rect.size.y < 48.0 else 22.0)
		var r_home_fit := M.fit_text_px(r_home, ftw_r, 12)
		M.draw_text(self, f, Vector2(ftx_r, M.text_baseline_y(rr1_y, 16.0, 12)), r_home_fit, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
		M.draw_text(self, f, Vector2(ftx_r, M.text_baseline_y(rr2_y, 15.0, 12)), M.fit_text_px("%s家园" % biome_s, ftw_r, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ct["biome_ink"] as Color)
		if r_home_fit != r_home:
			_hover_hint_entries["island_tag"] = {"rect": _island_tag_rect, "text": "%s · %s家园" % [r_home, biome_s]}

		# 4. Short Public Imprint Capsule Pill (last 6 chars of fp_id)
		var fp_s := _short_fp_suffix(String(_remote_peer_info.get("fp_id", "")))
		var full_fp := "印记 · %s" % fp_s
		var shown_fp := _pick_fit([full_fp, "印记:%s" % fp_s, fp_s], maxf(24.0, _arrival_pill_rect.size.x - 32.0))
		M.draw_badge_pill(self, _arrival_pill_rect, "wax_seal", shown_fp, Color("#F5EFE0"), Color("#D2C7B0"), M.COL_SCREEN_DIM)
		if shown_fp != full_fp:
			_hover_hint_entries["arrival_pill"] = {"rect": _arrival_pill_rect, "text": full_fp}
	else:
		var flag_tex := _get_flag_texture()
		if flag_tex != null:
			draw_texture_rect(flag_tex, Rect2(flag_box.position.x + 2.0, flag_box.position.y + 2.0, flag_sz, flag_sz), false)

		var i_name := onboarding.island_name if onboarding != null else "MaiValley"
		var is_south := (onboarding != null and onboarding.hemisphere == "south")
		var hemi_s := "南半球" if is_south else "北半球"
		var hemi_short := "南" if is_south else "北"
		var ftx := roundf(flag_box.end.x + 8.0)
		var ftw := maxf(24.0, _island_tag_rect.end.x - ftx - 6.0)
		var r1_y := _island_tag_rect.position.y + (4.0 if _island_tag_rect.size.y < 48.0 else 6.0)
		var r2_y := _island_tag_rect.end.y - (19.0 if _island_tag_rect.size.y < 48.0 else 22.0)
		var name_fit := M.fit_text_px(i_name, ftw, 12)
		var full_sub := "%s·%s" % [biome_s, hemi_s]
		var shown_sub := _pick_fit([full_sub, "%s·%s" % [biome_s, hemi_short], biome_s], ftw)
		M.draw_text(self, f, Vector2(ftx, M.text_baseline_y(r1_y, 16.0, 12)), name_fit, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
		M.draw_text(self, f, Vector2(ftx, M.text_baseline_y(r2_y, 15.0, 12)), M.fit_text_px(shown_sub, ftw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ct["biome_ink"] as Color)
		if shown_sub != full_sub or name_fit != i_name:
			_hover_hint_entries["island_tag"] = {"rect": _island_tag_rect, "text": "%s · %s" % [i_name, full_sub]}

		# 4. Clean Arrival Date Capsule Pill (_arrival_pill_rect — zero co-living partner box, zero 2D faces!)
		var arr_s := onboarding.arrival_date if onboarding != null else "2026-12-17"
		var dv := _format_date_variants(arr_s)
		var full_arr := "%s 抵达" % arr_s
		var arr_avail := maxf(24.0, _arrival_pill_rect.size.x - 32.0)
		var shown_arr := _pick_fit([
			full_arr,
			"%s 抵达" % String(dv["dot_short"]),
			"%s 抵" % String(dv["dot_short"]),
			"%s 抵" % String(dv["md"]),
		], arr_avail)
		var arr_hov := (_hover_info_id == "arrival_pill" and shown_arr != full_arr)
		M.draw_badge_pill(self, _arrival_pill_rect, "ticket", shown_arr, Color("#F5EFE0"), Color("#B8964E") if arr_hov else Color("#D2C7B0"), M.COL_SCREEN_DIM)
		if shown_arr != full_arr:
			_hover_hint_entries["arrival_pill"] = {"rect": _arrival_pill_rect, "text": full_arr}


func _draw_right_title_and_visas(f: Font, is_large: bool, ct: Dictionary) -> void:
	if _remote_peer_mode:
		_draw_remote_peer_right_page(f, is_large, ct)
		return
	var p_name := onboarding.player_name if onboarding != null else "麦麦"
	var title_s := nook_miles.get_full_title() if nook_miles != null else "初来乍到的住民"
	var bells_s := IsleWalletScript.format_number(wallet.pocket_bells + wallet.abd_bells) if wallet != null else "0"
	var miles_s := IsleWalletScript.format_number(wallet.miles) if wallet != null else "0"

	# 1. Hero Resident Name & Interactive Gold-Foil Title Plaque (_hero_card_rect)
	M.draw_cozy_card(self, _hero_card_rect, Color("#FFFDF7"), Color("#CFC4AC"), Color("#E2D9C5"), 4.0)
	var h_pad := _title_plaque_rect.position.x - _hero_card_rect.position.x
	var top_y := _hero_card_rect.position.y + (4.0 if not is_large else 6.0)
	var top_h := maxf(16.0, _title_plaque_rect.position.y - top_y - 3.0)

	var allow_s := "%s G·%s 印记" % [bells_s, miles_s]
	var allow_max_w := _hero_card_rect.size.x * 0.58
	var allow_pick := _pick_fit([allow_s, "%sG·%s印" % [bells_s, miles_s]], allow_max_w)
	var clean_allow := M.fit_text_px(allow_pick, allow_max_w, 12)
	var allow_w := M.measure_text_px(clean_allow, 12) + 16.0
	var allow_x := roundf(_hero_card_rect.end.x - h_pad - allow_w)
	var coin_ic := M.get_duotone_icon("coin", 12, false)
	if coin_ic != null:
		draw_texture(coin_ic, Vector2(allow_x, roundf(top_y + (top_h - 12.0) * 0.5)))
	M.draw_text(
		self,
		f,
		Vector2(allow_x + 15.0, M.text_baseline_y(top_y, top_h, 12)),
		clean_allow,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		M.COL_PRINT
	)

	var u_ic := M.get_duotone_icon("crown", 12, false)
	var nx := _hero_card_rect.position.x + h_pad
	if u_ic != null:
		draw_texture(u_ic, Vector2(nx, roundf(top_y + (top_h - 12.0) * 0.5)))
		nx += 16.0
	var name_avail := maxf(36.0, allow_x - nx - 8.0)
	M.draw_text(
		self,
		f,
		Vector2(nx, M.text_baseline_y(top_y, top_h, 12)),
		M.fit_text_px(p_name, name_avail, 12),
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		M.COL_INK_DEEP,
		true
	)

	# Interactive Gold-Foil Title Plaque (sole entry point to pick from existing prefixes & suffixes!)
	var plq_hov := (_kstate != null and _kstate.is_hovered("title_plaque"))
	var pop_off := roundf(sin(_title_pop_t * PI) * -1.5) if _title_pop_t > 0.01 else 0.0
	var plq_r := Rect2(_title_plaque_rect.position.x, _title_plaque_rect.position.y + pop_off, _title_plaque_rect.size.x, _title_plaque_rect.size.y)
	var plq_bg := Color("#FFF6D8") if (plq_hov or _word_tray_open) else Color("#FBF0CC")
	var plq_bd := Color("#B8892D") if (plq_hov or _word_tray_open) else Color("#D3AE58")
	M._draw_round_box(self, plq_r, plq_bg, plq_bd, 1, 6)
	draw_rect(Rect2(plq_r.position.x + 4.0, plq_r.position.y + 1.0, plq_r.size.x - 8.0, 1.0), Color("#FFFDF2", 0.9), true)

	for rpt: Vector2 in [
		Vector2(plq_r.position.x + 3.0, plq_r.position.y + 3.0),
		Vector2(plq_r.end.x - 5.0, plq_r.position.y + 3.0),
		Vector2(plq_r.position.x + 3.0, plq_r.end.y - 5.0),
		Vector2(plq_r.end.x - 5.0, plq_r.end.y - 5.0),
	]:
		draw_rect(Rect2(rpt.x, rpt.y, 2.0, 2.0), Color("#C49A42"), true)

	var cue_s := "完成" if _word_tray_open else "更换称号"
	if _is_compact and not _word_tray_open:
		cue_s = "更改"
	var cue_w := M.measure_text_px(cue_s, 12) + 14.0
	var cue_r := Rect2(roundf(plq_r.end.x - cue_w - 6.0), roundf(plq_r.position.y + (plq_r.size.y - 16.0) * 0.5), cue_w, 16.0)
	M._draw_round_box(self, cue_r, Color("#E3F5E8") if _word_tray_open else Color("#F3E3B3"), Color("#529668") if _word_tray_open else Color("#C49D46"), 1, 4)
	M.draw_text(self, f, Vector2(cue_r.position.x, M.text_baseline_y(cue_r.position.y, 16.0, 12)), cue_s, HORIZONTAL_ALIGNMENT_CENTER, cue_w, 12, Color("#1F5432") if _word_tray_open else Color("#6B4E17"))

	var sp_ic := M.get_duotone_icon("sparkle", 12, false)
	var tx_plq := plq_r.position.x + 9.0
	if sp_ic != null:
		draw_texture(sp_ic, Vector2(tx_plq, roundf(plq_r.position.y + (plq_r.size.y - 12.0) * 0.5)))
		tx_plq += 16.0
	var title_avail := maxf(36.0, cue_r.position.x - tx_plq - 6.0)
	var title_fit := M.fit_text_px(title_s, title_avail, 12)
	M.draw_text(
		self,
		f,
		Vector2(tx_plq, M.text_baseline_y(plq_r.position.y, plq_r.size.y, 12)),
		title_fit,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		M.COL_INK_DEEP,
		true
	)
	if title_fit != title_s:
		_hover_hint_entries["title_plaque"] = {"rect": plq_r, "text": title_s}

	# 2. Full-Height Right Page Body: Either 2x2 Hand-Stamped Visas OR 2-Column Direct Word Picker
	if _word_tray_open:
		_draw_word_picker_tray(f, is_large, ct)
	else:
		_draw_visa_stamps_grid(f, is_large, ct)


func _draw_remote_peer_right_page(f: Font, is_large: bool, ct: Dictionary) -> void:
	var r_name := String(_remote_peer_info.get("name", "海港旅人"))
	var r_home := String(_remote_peer_info.get("home_name", "远方家园"))
	var r_title := String(_remote_peer_info.get("title", "吹海风的旅人"))
	var r_fp_short := _short_fp_suffix(String(_remote_peer_info.get("fp_id", "")))
	var r_blocked := bool(_remote_peer_info.get("blocked", false))
	var is_lake := (String(ct["id"]) == "lake")
	var is_wide_short := (_tier == M.TIER_WIDE_SHORT)

	# 1. Hero Traveler Name & Read-Only Gold-Foil Title Plaque (_hero_card_rect)
	M.draw_cozy_card(self, _hero_card_rect, Color("#FFFDF7"), Color("#CFC4AC"), Color("#E2D9C5"), 4.0)
	var h_pad := _title_plaque_rect.position.x - _hero_card_rect.position.x
	var top_y := _hero_card_rect.position.y + (4.0 if not is_large else 6.0)
	var top_h := maxf(16.0, _title_plaque_rect.position.y - top_y - 3.0)

	var status_s := "已屏蔽" if r_blocked else ("家园旅人" if home_visit != null and home_visit.mode != "" else "海港旅人")
	var status_w := M.measure_text_px(status_s, 12) + 16.0
	var status_x := roundf(_hero_card_rect.end.x - h_pad - status_w)
	var st_ic := M.get_duotone_icon("lock" if r_blocked else "users", 12, false)
	if st_ic != null:
		draw_texture(st_ic, Vector2(status_x, roundf(top_y + (top_h - 12.0) * 0.5)))
	M.draw_text(
		self,
		f,
		Vector2(status_x + 15.0, M.text_baseline_y(top_y, top_h, 12)),
		status_s,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		Color("#A84E3A") if r_blocked else (ct["biome_ink"] as Color)
	)

	var u_ic := M.get_duotone_icon("crown", 12, false)
	var nx := _hero_card_rect.position.x + h_pad
	if u_ic != null:
		draw_texture(u_ic, Vector2(nx, roundf(top_y + (top_h - 12.0) * 0.5)))
		nx += 16.0
	var name_avail := maxf(36.0, status_x - nx - 8.0)
	M.draw_text(
		self,
		f,
		Vector2(nx, M.text_baseline_y(top_y, top_h, 12)),
		M.fit_text_px(r_name, name_avail, 12),
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		M.COL_INK_DEEP,
		true
	)

	# Strictly Read-Only Gold-Foil Title Plaque
	var plq_r := _title_plaque_rect
	M._draw_round_box(self, plq_r, Color("#FBF0CC"), Color("#D3AE58"), 1, 6)
	draw_rect(Rect2(plq_r.position.x + 4.0, plq_r.position.y + 1.0, plq_r.size.x - 8.0, 1.0), Color("#FFFDF2", 0.9), true)
	for rpt: Vector2 in [
		Vector2(plq_r.position.x + 3.0, plq_r.position.y + 3.0),
		Vector2(plq_r.end.x - 5.0, plq_r.position.y + 3.0),
		Vector2(plq_r.position.x + 3.0, plq_r.end.y - 5.0),
		Vector2(plq_r.end.x - 5.0, plq_r.end.y - 5.0),
	]:
		draw_rect(Rect2(rpt.x, rpt.y, 2.0, 2.0), Color("#C49A42"), true)

	var ro_lbl := "头衔" if _is_compact else "公开头衔"
	var ro_w := M.measure_text_px(ro_lbl, 12) + 12.0
	var ro_r := Rect2(roundf(plq_r.end.x - ro_w - 6.0), roundf(plq_r.position.y + (plq_r.size.y - 16.0) * 0.5), ro_w, 16.0)
	M._draw_round_box(self, ro_r, Color("#F3E5BE"), Color("#D2B165"), 1, 4)
	M.draw_text(self, f, Vector2(ro_r.position.x, M.text_baseline_y(ro_r.position.y, 16.0, 12)), ro_lbl, HORIZONTAL_ALIGNMENT_CENTER, ro_w, 12, Color("#7A5B20"))

	var sp_ic := M.get_duotone_icon("sparkle", 12, false)
	var tx_plq := plq_r.position.x + 9.0
	if sp_ic != null:
		draw_texture(sp_ic, Vector2(tx_plq, roundf(plq_r.position.y + (plq_r.size.y - 12.0) * 0.5)))
		tx_plq += 16.0
	var title_avail := maxf(36.0, ro_r.position.x - tx_plq - 6.0)
	M.draw_text(
		self,
		f,
		Vector2(tx_plq, M.text_baseline_y(plq_r.position.y, plq_r.size.y, 12)),
		M.fit_text_px(r_title, title_avail, 12),
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		M.COL_INK_DEEP,
		true
	)

	# 2. Traveler Origin Plaque (_remote_origin_card_rect): Home Name + Lake/Island Stamp + Short Imprint
	var org_r := _remote_origin_card_rect
	var ink: Color = ct["biome_ink"] as Color
	var wash := Color("#EFF7F1") if is_lake else Color("#EEF4F9")
	var bd := ink.lerp(Color("#D5CAB4"), 0.56)
	M._draw_round_box(self, org_r, wash, bd, 1, 6)
	var in_bd := Color(ink.r, ink.g, ink.b, 0.22)
	draw_rect(Rect2(org_r.position.x + 6.0, org_r.position.y + 3.0, org_r.size.x - 12.0, 1.0), in_bd, true)
	draw_rect(Rect2(org_r.position.x + 6.0, org_r.end.y - 4.0, org_r.size.x - 12.0, 1.0), in_bd, true)

	var med_sz := 30.0 if (_is_compact or is_wide_short) else (38.0 if is_large else 34.0)
	var med_r := Rect2(roundf(org_r.position.x + 8.0), roundf(org_r.position.y + (org_r.size.y - med_sz) * 0.5), med_sz, med_sz)
	var mc := med_r.position + med_r.size * 0.5
	_draw_pixel_stamp_disc(mc, int(floorf(med_sz * 0.5)), Color(1.0, 0.99, 0.96, 0.88), ink, true)
	var org_ic := M.get_duotone_icon(String(ct["port_icon"]), 24 if med_sz >= 36.0 else 12, false)
	if org_ic != null:
		var osz := org_ic.get_size()
		draw_texture(org_ic, Vector2(roundf(mc.x - osz.x * 0.5), roundf(mc.y - osz.y * 0.5)))

	var imp_s := "印记 · %s" % r_fp_short
	var imp_w := M.measure_text_px(imp_s, 12) + 14.0
	var imp_h := 18.0
	var imp_r := Rect2(roundf(org_r.end.x - imp_w - 8.0), roundf(org_r.position.y + (org_r.size.y - imp_h) * 0.5), imp_w, imp_h)
	M._draw_round_box(self, imp_r, Color("#FFFDF7"), bd, 1, 4)
	M.draw_text(self, f, Vector2(imp_r.position.x, M.text_baseline_y(imp_r.position.y, imp_h, 12)), imp_s, HORIZONTAL_ALIGNMENT_CENTER, imp_w, 12, M.COL_PRINT)

	var otx := roundf(med_r.end.x + 8.0)
	var otw := maxf(24.0, imp_r.position.x - otx - 6.0)
	var oy1 := org_r.position.y + (5.0 if org_r.size.y < 50.0 else 9.0)
	var oy2 := org_r.end.y - (20.0 if org_r.size.y < 50.0 else 23.0)
	var from_s := _pick_fit(["来自 %s" % r_home, r_home], otw)
	M.draw_text(self, f, Vector2(otx, M.text_baseline_y(oy1, 15.0, 12)), M.fit_text_px(from_s, otw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var stamp_sub := _pick_fit(["湖区栈桥签发" if is_lake else "海岛港口签发", "湖区签发" if is_lake else "海岛签发"], otw)
	M.draw_text(self, f, Vector2(otx, M.text_baseline_y(oy2, 15.0, 12)), M.fit_text_px(stamp_sub, otw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)

	# 3. Nearby Heard Dialogue Card (_remote_heard_card_rect)
	var cr := _remote_heard_card_rect
	M._draw_round_box(self, cr, Color("#FCF8EC"), Color("#CFC4AC"), 1, 6)
	var hdr_h := 20.0 if (_is_compact or is_wide_short) else 24.0
	draw_rect(Rect2(cr.position.x + 6.0, cr.position.y + hdr_h, cr.size.x - 12.0, 1.0), Color("#E3DAC6"), true)

	var chat_ic := M.get_duotone_icon("chat", 12, false)
	var htx := cr.position.x + 8.0
	if chat_ic != null:
		draw_texture(chat_ic, Vector2(htx, roundf(cr.position.y + (hdr_h - 12.0) * 0.5)))
		htx += 16.0
	M.draw_text(self, f, Vector2(htx, M.text_baseline_y(cr.position.y + 1.0, hdr_h, 12)), "近处听到的对话", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

	var lines: Array = _remote_peer_info.get("heard_lines", []) as Array
	var cnt_s := "已屏蔽" if r_blocked else ("%d 条" % lines.size())
	var cnt_col := Color("#A84E3A") if r_blocked else ink
	var cnt_w := M.measure_text_px(cnt_s, 12)
	M.draw_text(self, f, Vector2(cr.end.x - cnt_w - 8.0, M.text_baseline_y(cr.position.y + 1.0, hdr_h, 12)), cnt_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, cnt_col)

	var body_r := Rect2(cr.position.x + 8.0, cr.position.y + hdr_h + 5.0, cr.size.x - 16.0, maxf(18.0, cr.size.y - hdr_h - 10.0))
	if r_blocked:
		var msg_h := minf(body_r.size.y, 44.0)
		var msg_r := Rect2(body_r.position.x, roundf(body_r.position.y + (body_r.size.y - msg_h) * 0.5), body_r.size.x, msg_h)
		M._draw_round_box(self, msg_r, Color("#FBF1EE"), Color("#D9A69A"), 1, 5)
		var blk_msg := M.fit_text_px("已屏蔽该旅人的发言与自定义装扮", msg_r.size.x - 16.0, 12)
		M.draw_text(self, f, Vector2(msg_r.position.x + 8.0, M.text_baseline_y(msg_r.position.y, msg_r.size.y, 12)), blk_msg, HORIZONTAL_ALIGNMENT_CENTER, msg_r.size.x - 16.0, 12, Color("#8E3B2B"))
	elif lines.is_empty():
		var empty_s := M.fit_text_px("暂未在近处听到对方说话", body_r.size.x - 8.0, 12)
		M.draw_text(self, f, Vector2(body_r.position.x + 4.0, M.text_baseline_y(body_r.position.y, body_r.size.y, 12)), empty_s, HORIZONTAL_ALIGNMENT_CENTER, body_r.size.x - 8.0, 12, M.COL_SCREEN_DIM)
	else:
		var row_gap := 3.0 if (_is_compact or is_wide_short) else 4.0
		var max_cap := 4 if is_large else 3
		var max_fit := maxi(1, mini(max_cap, int(floorf((body_r.size.y + row_gap) / (18.0 + row_gap)))))
		var start_i := maxi(0, lines.size() - max_fit)
		var shown_n := lines.size() - start_i
		var row_h := minf(30.0 if is_large else 22.0, floorf((body_r.size.y - row_gap * float(maxi(0, shown_n - 1))) / float(maxi(1, shown_n))))
		for idx in range(shown_n):
			var entry: Dictionary = lines[start_i + idx] as Dictionary
			var ltxt := String(entry.get("text", ""))
			var lhm := String(entry.get("time_hm", ""))
			var ry := roundf(body_r.position.y + float(idx) * (row_h + row_gap))
			var rr := Rect2(body_r.position.x, ry, body_r.size.x, row_h)
			M._draw_round_box(self, rr, Color("#FFFDF7"), Color("#E2D9C5"), 1, 4)
			draw_rect(Rect2(rr.position.x + 3.0, rr.position.y + 4.0, 2.0, maxf(4.0, rr.size.y - 8.0)), ink, true)
			var right_pad := 6.0
			if not lhm.is_empty():
				var hmw := M.measure_text_px(lhm, 12)
				M.draw_text(self, f, Vector2(rr.end.x - hmw - 6.0, M.text_baseline_y(rr.position.y, rr.size.y, 12)), lhm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
				right_pad = hmw + 12.0
			var l_avail := maxf(24.0, rr.size.x - 10.0 - right_pad)
			M.draw_text(
				self,
				f,
				Vector2(rr.position.x + 9.0, M.text_baseline_y(rr.position.y, rr.size.y, 12)),
				M.fit_text_px(ltxt, l_avail, 12),
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				12,
				M.COL_INK_DEEP
			)


func _draw_visa_stamps_grid(f: Font, is_large: bool, ct: Dictionary) -> void:
	var is_lake := (String(ct["id"]) == "lake")
	var arr_raw := onboarding.arrival_date if onboarding != null else "2026-12-17"
	var dv := _format_date_variants(arr_raw)
	var arr_dot := String(dv["dot_full"])
	var arr_short_dot := String(dv["dot_short"])
	var arr_md := String(dv["md"])
	var fruit_id := onboarding.native_fruit if onboarding != null else "fruit_apple"
	var fruit_s := db.get_item_name(fruit_id) if (db != null and onboarding != null) else "苹果"
	var fruit_thumb: Texture2D = null
	if thumb_baker != null and thumb_baker.has_method("get_thumb") and not fruit_id.is_empty():
		fruit_thumb = thumb_baker.call("get_thumb", fruit_id) as Texture2D

	var biome_s := "湖区" if is_lake else "海岛"
	var hemi_s := "南半球" if (onboarding != null and onboarding.hemisphere == "south") else "北半球"
	var season_d := _get_season_info()
	var life_d := _get_life_mark_visa_summary()
	var claimed_n := int(life_d.get("claimed_count", 0))
	var words_n := int(life_d.get("words_count", 2))
	var port_sub_full := String(ct["port_sub"])
	var season_main_full := "%s·%s" % [hemi_s, String(season_d["name"])]
	var season_sub_full := "湖畔岁时观测" if is_lake else "海风岁时观测"
	var life_title_full := String(life_d["title"])
	var life_sub_full := String(life_d["sub"])

	var life_main_cands: Array[String] = [life_title_full]
	var life_sub_cands: Array[String] = [life_sub_full]
	if claimed_n > 0:
		life_main_cands.append("已集%d印" % claimed_n)
		life_main_cands.append("%d 印" % claimed_n)
		life_sub_cands.append("集%d印·%d词" % [claimed_n, words_n])
		life_sub_cands.append("%d印·%d词" % [claimed_n, words_n])
	else:
		life_sub_cands.append("称号词 %d 枚" % words_n)
		life_sub_cands.append("已备 %d 词" % words_n)

	var visas: Array[Dictionary] = [
		{
			"shape": "circle",
			"ink": Color("#BF4D3E"),
			"wash": Color("#FBF1EC"),
			"icon": String(ct["port_icon"]),
			"thumb": null,
			"tag": "初抵签证",
			"main_cands": [arr_dot, arr_short_dot, arr_md],
			"sub_cands": [port_sub_full, "湖区核发" if is_lake else "海岛核发"],
			"hint": "初抵签证：%s · %s" % [arr_dot, port_sub_full],
		},
		{
			"shape": "postal",
			"ink": Color("#2E6D49"),
			"wash": Color("#EFF7F1"),
			"icon": "apple",
			"thumb": fruit_thumb,
			"tag": "故土特产",
			"main_cands": [fruit_s],
			"sub_cands": ["%s原生风物" % biome_s, "%s特产" % biome_s],
			"hint": "故土特产：%s · %s原生风物" % [fruit_s, biome_s],
		},
		{
			"shape": "crest",
			"ink": Color("#3A628C"),
			"wash": Color("#EEF4F9"),
			"icon": String(season_d["icon"]),
			"thumb": null,
			"tag": "水土时令",
			"main_cands": [season_main_full, hemi_s],
			"sub_cands": [season_sub_full, "岁时观测"],
			"hint": "水土时令：%s · %s" % [season_main_full, season_sub_full],
		},
		{
			"shape": "seal",
			"ink": Color("#A97122"),
			"wash": Color("#FBF4E3"),
			"icon": String(life_d["icon"]),
			"thumb": null,
			"tag": "生活足迹",
			"main_cands": life_main_cands,
			"sub_cands": life_sub_cands,
			"hint": "生活足迹：%s · %s" % [life_title_full, life_sub_full],
		},
	]

	for i in range(mini(_info_card_rects.size(), visas.size())):
		var cr := _info_card_rects[i]
		var vd := visas[i]
		var ink: Color = vd["ink"] as Color
		var wash: Color = vd["wash"] as Color
		var card_hov := (_hover_info_id == "visa_%d" % i)
		var bd := ink.lerp(Color("#D5CAB4"), 0.25 if card_hov else 0.58)
		_hover_hint_entries["visa_%d" % i] = {"rect": cr, "text": String(vd["hint"])}

		M._draw_round_box(self, cr, wash, bd, 1, 6)
		var in_bd := Color(ink.r, ink.g, ink.b, 0.22)
		draw_rect(Rect2(cr.position.x + 6.0, cr.position.y + 3.0, cr.size.x - 12.0, 1.0), in_bd, true)
		draw_rect(Rect2(cr.position.x + 6.0, cr.end.y - 4.0, cr.size.x - 12.0, 1.0), in_bd, true)

		var narrow_card := (cr.size.x < 126.0)
		var med_sz := 34.0 if narrow_card else (36.0 if _is_compact else (46.0 if is_large else 40.0))
		var pad_x := 6.0 if narrow_card else (8.0 if _is_compact else (12.0 if is_large else 10.0))
		var med_r := Rect2(
			roundf(cr.position.x + pad_x),
			roundf(cr.position.y + (cr.size.y - med_sz) * 0.5),
			med_sz,
			med_sz
		)
		var mc := med_r.position + med_r.size * 0.5
		var rad_i := int(floorf(med_sz * 0.5))
		var shape_s := String(vd["shape"])
		if shape_s == "circle":
			_draw_pixel_stamp_disc(mc, rad_i, Color(1.0, 0.99, 0.96, 0.84), ink, true)
		elif shape_s == "postal":
			M._draw_round_box(self, med_r, Color(1.0, 0.99, 0.96, 0.84), ink, 1, 5)
			M._draw_round_box(self, med_r.grow(-3.0), Color(0, 0, 0, 0), Color(ink.r, ink.g, ink.b, 0.42), 1, 3)
		elif shape_s == "crest":
			_draw_pixel_stamp_disc(mc, rad_i, Color(1.0, 0.99, 0.96, 0.84), ink, false)
			draw_rect(Rect2(med_r.position.x + 4.0, roundf(mc.y), med_sz - 8.0, 1.0), Color(ink.r, ink.g, ink.b, 0.20), true)
		else:
			M._draw_round_box(self, med_r, Color(1.0, 0.98, 0.92, 0.88), ink, 1, 8)
			M._draw_round_box(self, med_r.grow(-3.0), Color(0, 0, 0, 0), Color(ink.r, ink.g, ink.b, 0.36), 1, 5)

		var th: Texture2D = vd["thumb"] as Texture2D
		if th != null:
			var th_inset := -2.0 if med_sz <= 36.0 else -3.0
			M.draw_pixel_thumb(self, th, med_r.grow(th_inset))
		else:
			var want_ic_sz := 24 if med_sz >= 38.0 else 12
			var ic := M.get_duotone_icon(String(vd["icon"]), want_ic_sz, false)
			if ic != null:
				var isz := ic.get_size()
				draw_texture(ic, Vector2(roundf(mc.x - isz.x * 0.5), roundf(mc.y - isz.y * 0.5)))

		var tx := roundf(med_r.end.x + (5.0 if narrow_card else (6.0 if _is_compact else 10.0)))
		var tw := maxf(24.0, cr.end.x - tx - (5.0 if _is_compact else 8.0))
		var compact_two_line := (tw < 80.0 or cr.size.y < 54.0)
		var main_cands: Array[String] = []
		for mc_s in (vd["main_cands"] as Array):
			main_cands.append(String(mc_s))
		var shown_main := _pick_fit(main_cands, tw)

		if compact_two_line:
			var block_h2 := 34.0
			var y0_2 := roundf(cr.position.y + (cr.size.y - block_h2) * 0.5)
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(y0_2, 14.0, 12)), M.fit_text_px(String(vd["tag"]), tw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(y0_2 + 18.0, 16.0, 12)), M.fit_text_px(shown_main, tw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
		else:
			var sub_cands: Array[String] = []
			for sc_s in (vd["sub_cands"] as Array):
				sub_cands.append(String(sc_s))
			var shown_sub := _pick_fit(sub_cands, tw)
			var block_h := 50.0 if not is_large else 56.0
			var y0 := roundf(cr.position.y + (cr.size.y - block_h) * 0.5)
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(y0, 14.0, 12)), M.fit_text_px(String(vd["tag"]), tw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(y0 + (17.0 if not is_large else 19.0), 16.0, 12)), M.fit_text_px(shown_main, tw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(y0 + (35.0 if not is_large else 39.0), 14.0, 12)), M.fit_text_px(shown_sub, tw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)


func _draw_word_picker_tray(f: Font, _is_large: bool, ct: Dictionary) -> void:
	if _word_col_rects.size() < 2 or _word_list_rects.size() < 2:
		return
	var pref_list: Array[String] = nook_miles.unlocked_prefixes if nook_miles != null else ["初来乍到的"]
	var suff_list: Array[String] = nook_miles.unlocked_suffixes if nook_miles != null else ["住民"]
	var eq_p := nook_miles.equipped_prefix if nook_miles != null else (pref_list[0] if not pref_list.is_empty() else "")
	var eq_s := nook_miles.equipped_suffix if nook_miles != null else (suff_list[0] if not suff_list.is_empty() else "")

	var headers := [
		{"title": "前缀词条", "count": "%d 词" % pref_list.size(), "scroll": _pref_scroll_y, "max_sc": _pref_max_scroll},
		{"title": "后缀词条", "count": "%d 词" % suff_list.size(), "scroll": _suff_scroll_y, "max_sc": _suff_max_scroll},
	]
	for side in range(2):
		var col_r := _word_col_rects[side]
		var lr := _word_list_rects[side]
		var hd: Dictionary = headers[side]
		M._draw_round_box(self, col_r, Color("#FCF8EC"), Color("#CFC4AC"), 1, 6)
		var hdr_h := lr.position.y - col_r.position.y - 1.0
		draw_rect(Rect2(col_r.position.x + 6.0, col_r.position.y + hdr_h, col_r.size.x - 12.0, 1.0), Color("#E3DAC6"), true)
		M.draw_text(self, f, Vector2(col_r.position.x + 8.0, M.text_baseline_y(col_r.position.y + 1.0, hdr_h, 12)), String(hd["title"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		var cnt_s := String(hd["count"])
		var cnt_w := M.measure_text_px(cnt_s, 12)
		M.draw_text(self, f, Vector2(col_r.end.x - cnt_w - 8.0, M.text_baseline_y(col_r.position.y + 1.0, hdr_h, 12)), cnt_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ct["biome_ink"] as Color)

		var max_sc := float(hd["max_sc"])
		var sb := _pref_scrollbar if side == 0 else _suff_scrollbar
		if max_sc > 0.5:
			sb.draw(self, Color("#E5DDD0"), Color("#B3A58C"), Color("#8F826A"), ct["biome_ink"] as Color)

	for ch in _chip_hits:
		var hid := String(ch["id"])
		var is_pref := bool(ch["is_prefix"])
		var word := String(ch["word"])
		var dr: Rect2 = ch["draw_rect"] as Rect2
		var lr_clip: Rect2 = ch["clip_rect"] as Rect2
		if dr.position.y < lr_clip.position.y - 1.0 or dr.end.y > lr_clip.end.y + 1.0:
			var clipped := dr.intersection(lr_clip)
			if clipped.size.y < 14.0:
				continue
			dr = clipped

		var active := (word == (eq_p if is_pref else eq_s))
		var hov := (_kstate != null and _kstate.is_hovered(hid))
		var bg := Color("#E6F6EA") if active else (Color("#FFFDF8") if hov else Color("#F5EFE0"))
		var bd := Color("#4C9062") if active else (Color("#B8964E") if hov else Color("#D6CCB7"))
		M._draw_round_box(self, dr, bg, bd, 1, 5)
		if active:
			M.draw_stamp_pip(self, Vector2(dr.position.x + 6.0, roundf(dr.position.y + (dr.size.y - 8.0) * 0.5)), true, M.COL_ON)
		var wx := dr.position.x + (18.0 if active else 8.0)
		var ww := maxf(16.0, dr.end.x - wx - 6.0)
		var word_fit := M.fit_text_px(word, ww, 12)
		M.draw_text(
			self,
			f,
			Vector2(wx, M.text_baseline_y(dr.position.y, dr.size.y, 12)),
			word_fit,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			12,
			Color("#1E4B2E") if active else M.COL_INK_DEEP,
			active
		)
		if word_fit != word:
			_hover_hint_entries[hid] = {"rect": dr, "text": word}
